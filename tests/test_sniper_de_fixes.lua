-- Deterministic Pure-ASCII Regression & Micro-Benchmark Suite for:
--   1. Button label/icon drift (CSimpleButton PushedTextOffset +1.6,-1.6 + 25 rapid click/disable/SetText/scroll cycles)
--   2. DE Sniper End-to-End Check -> Multi-lot Buy (23), 0ms UI_ERROR_MESSAGE recovery, LIVE_CHECK_TTL refresh,
--      AUCTION_HOUSE_PURCHASE_COMPLETED resilience, and blocked error surfacing
--   3. Throughput & repaint micro-benchmarks (IngestBrowseBatch, applyDEItemRows uniqueID dedup, UI_Sniper sort/scroll)
--
-- Synthetic item/character names ONLY. Pure ASCII only.

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local addonDir = testsDir .. "../"

local count = 0
local function check(ok, msg)
	count = count + 1
	if not ok then
		error("SNIPER_DE_FIXES FAIL [" .. count .. "]: " .. tostring(msg), 2)
	end
end

local function nearZero(v, label)
	check(type(v) == "number" and math.abs(v) == 0,
		string.format("%s expected 0.0px drift, got %.4f", tostring(label), tonumber(v) or -999))
end

local function stripColors(s)
	return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function readFirstPoint(region)
	if not region or not region.GetPoint then return nil end
	return region:GetPoint(1)
end

---------------------------------------------------------------------------------------------------
-- 1. C++ CSimpleButton PushedTextOffset (+1.6, -1.6) + 25-Cycle Drift Stress Test
---------------------------------------------------------------------------------------------------
do
	local savedGlobals = {
		CreateFrame = _G.CreateFrame,
		UIParent = _G.UIParent,
		AuctionHouseFrame = _G.AuctionHouseFrame,
		GameTooltip = _G.GameTooltip,
		GetTime = _G.GetTime,
		C_Timer = _G.C_Timer,
		C_Item = _G.C_Item,
		C_AuctionHouse = _G.C_AuctionHouse,
		IsShiftKeyDown = _G.IsShiftKeyDown,
		PlaySound = _G.PlaySound,
		SOUNDKIT = _G.SOUNDKIT,
		MerchantMasterDB = _G.MerchantMasterDB,
		Enum = _G.Enum,
	}

	local nowSec = 1000
	_G.GetTime = function() return nowSec end
	_G.C_Timer = {
		After = function(_, fn) if type(fn) == "function" then fn() end end,
		NewTimer = function() return { Cancel = function() end } end,
	}
	_G.IsShiftKeyDown = function() return false end
	_G.PlaySound = function() end
	_G.SOUNDKIT = { IG_MAINMENU_OPEN = 1 }
	_G.MerchantMasterDB = {}
	_G.Enum = { AuctionHouseSortOrder = { Price = 0 } }
	_G.C_Item = {
		GetItemInfo = function(id)
			return "Synthetic Plate " .. tostring(id), "|cff1eff00|Hitem:" .. tostring(id) .. "|h[Synthetic Plate]|h|r", 2, 52, 1, "Armor", "Plate", 1, "", 134400, 5000
		end,
		GetItemInfoInstant = function(id) return tonumber(id), "Armor", "Plate", "INVTYPE_CHEST", 134400, 4, 0 end,
	}
	_G.C_AuctionHouse = { IsThrottledMessageSystemReady = function() return true end }

	-- C++-faithful widget factory simulating CSimpleButton native PushedTextOffset (+1.6, -1.6)
	local function makeCppWidget(frameType, name, parent)
		local w = {
			_type = frameType or "Frame",
			_name = name,
			_parent = parent,
			_shown = true,
			_enabled = true,
			_checked = false,
			_text = "",
			_width = (parent == nil) and 980 or 160,
			_height = (parent == nil) and 620 or ((frameType == "Frame") and 480 or 24),
			_scripts = {},
			_events = {},
			_points = {},
			_regions = {},
			_pushedOffX = (frameType == "Button") and 1.6 or 0,
			_pushedOffY = (frameType == "Button") and -1.6 or 0,
			_cppPushed = false,
		}
		function w:GetName() return self._name end
		function w:GetObjectType() return self._type end
		function w:GetParent() return self._parent end
		function w:SetParent(p) self._parent = p end
		function w:GetRegions() return unpack(self._regions) end
		function w:Show() self._shown = true end
		function w:Hide()
			local wasShown = self._shown
			self._shown = false
			if wasShown and self._scripts.OnHide then self._scripts.OnHide(self) end
		end
		function w:SetShown(b) if b then self:Show() else self:Hide() end end
		function w:IsShown() return self._shown == true end
		function w:IsVisible() return self._shown == true end
		function w:SetSize(x, y) self._width, self._height = x, y end
		function w:SetWidth(x) self._width = x end
		function w:SetHeight(y) self._height = y end
		function w:GetWidth() return self._width end
		function w:GetHeight() return self._height end
		function w:SetPoint(...)
			local entry = { ... }
			for i, pt in ipairs(self._points) do
				if pt[1] == entry[1] then self._points[i] = entry; return end
			end
			self._points[#self._points + 1] = entry
		end
		function w:SetAllPoints(rel)
			self._points = { { "TOPLEFT", rel or self._parent, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", rel or self._parent, "BOTTOMRIGHT", 0, 0 } }
		end
		function w:ClearAllPoints() self._points = {} end
		function w:GetNumPoints() return #self._points end
		function w:GetPoint(i)
			local p = self._points[i or 1]
			if not p then return end
			local a, rel, relA, x, y = p[1], p[2], p[3], p[4], p[5]
			if type(rel) == "number" then x, y, rel, relA = rel, relA, self._parent, a
			else
				rel = rel or self._parent
				if type(relA) == "number" then x, y, relA = relA, x, a end
			end
			return a, rel, relA or a, x or 0, y or 0
		end
		function w:SetScript(k, fn) self._scripts[k] = fn end
		function w:GetScript(k) return self._scripts[k] end
		function w:HookScript(k, fn)
			local prev = self._scripts[k]
			self._scripts[k] = prev and function(...) prev(...); return fn(...) end or fn
		end
		function w:RegisterEvent(ev) self._events[ev] = true end
		function w:UnregisterEvent(ev) self._events[ev] = nil end
		function w:EnableMouse() end
		function w:EnableMouseWheel() end
		function w:RegisterForClicks() end
		function w:SetFrameStrata() end
		function w:SetFrameLevel(l) self._level = l end
		function w:GetFrameLevel() return self._level or 1 end
		function w:SetAlpha(a) self._alpha = a end
		function w:SetPushedTextOffset(x, y)
			self._pushedOffX = tonumber(x) or 0
			self._pushedOffY = tonumber(y) or 0
		end
		function w:SetFontString(fs) self._fs = fs end
		function w:GetFontString() return self._fs end
		function w:SetText(t) self._text = tostring(t or "") end
		function w:GetText() return self._text end
		function w:GetStringWidth() return #(self._text or "") * 6 end
		function w:GetFont() return self._fp or "Fonts\\FRIZQT__.TTF", self._fsz or 11, "" end
		function w:SetFont(fp, sz) self._fp, self._fsz = fp, sz; return true end
		function w:SetTextColor(r, g, b, a) self._tc = { r, g, b, a } end
		function w:SetColorTexture(r, g, b, a) self._ct = { r, g, b, a } end
		function w:SetTexture(t) self._tex = t end
		function w:GetTexture() return self._tex end
		function w:SetTexCoord() end
		function w:SetVertexColor(r, g, b, a) self._vertexColor = { r, g, b, a } end
		function w:SetJustifyH() end
		function w:SetJustifyV() end
		function w:SetWordWrap() end
		function w:SetMaxLines() end
		function w:SetShadowOffset() end
		function w:SetShadowColor() end
		function w:SetAutoFocus() end
		function w:SetMaxLetters() end
		function w:SetOrientation() end
		function w:SetMinMaxValues(lo, hi) self._minV, self._maxV = lo, hi end
		function w:SetValueStep() end
		function w:SetObeyStepOnDrag() end
		function w:SetValue(v)
			self._val = v
			if self._scripts.OnValueChanged then self._scripts.OnValueChanged(self, v) end
		end
		function w:GetValue() return self._val or 0 end
		function w:SetThumbTexture() end
		function w:SetChecked(b) self._checked = (b == true) end
		function w:GetChecked() return self._checked == true end
		function w:SetEnabled(b)
			local en = (b == true)
			self._enabled = en
			if not en and self._scripts.OnDisable then self._scripts.OnDisable(self) end
			if not en and self._cppPushed and self._fs and self._fs:GetNumPoints() > 0 then
				self._cppPushed = false
				local pt, rel, relPt, x, y = self._fs:GetPoint(1)
				self._fs:SetPoint(pt, rel, relPt, x - self._pushedOffX, y - self._pushedOffY)
			end
		end
		function w:Disable() self:SetEnabled(false) end
		function w:Enable() self._enabled = true end
		function w:IsEnabled() return self._enabled ~= false end
		function w:Click(mb)
			if self._scripts.OnClick then self._scripts.OnClick(self, mb or "LeftButton") end
		end
		function w:CreateTexture(n)
			local t = makeCppWidget("Texture", n, self)
			self._regions[#self._regions + 1] = t
			return t
		end
		function w:CreateFontString(n)
			local fs = makeCppWidget("FontString", n, self)
			self._regions[#self._regions + 1] = fs
			return fs
		end
		return w
	end

	local function shiftFirstPoint(region, dx, dy)
		if not region or region:GetNumPoints() == 0 then return end
		local pt, rel, relPt, x, y = region:GetPoint(1)
		region:SetPoint(pt, rel, relPt, x + dx, y + dy)
	end

	local function simCppMouseDown(btn)
		if btn:IsEnabled() and btn._fs and not btn._cppPushed then
			btn._cppPushed = true
			shiftFirstPoint(btn._fs, btn._pushedOffX, btn._pushedOffY)
		end
		if btn:GetScript("OnMouseDown") then btn:GetScript("OnMouseDown")(btn, "LeftButton") end
	end

	local function simCppMouseUp(btn)
		if btn:GetScript("OnMouseUp") then btn:GetScript("OnMouseUp")(btn, "LeftButton") end
		if btn._cppPushed and btn._fs then
			btn._cppPushed = false
			shiftFirstPoint(btn._fs, -btn._pushedOffX, -btn._pushedOffY)
		end
	end

	_G.CreateFrame = function(ft, nm, par) return makeCppWidget(ft, nm, par) end
	_G.UIParent = makeCppWidget("Frame", "UIParent", nil)
	_G.AuctionHouseFrame = makeCppWidget("Frame", "MockAHFrame", _G.UIParent)
	_G.GameTooltip = makeCppWidget("GameTooltip", "GameTooltip", _G.UIParent)
	_G.GameTooltip.SetOwner = function() end
	_G.GameTooltip.ClearLines = function() end
	_G.GameTooltip.AddLine = function() end
	_G.GameTooltip.AddDoubleLine = function() end

	-- Synthetic DE deals + minimal SniperEngine stub for UI_Sniper mounting
	local stressDeals = {}
	for i = 1, 30 do
		local q = {}
		local nLots = (i == 1) and 23 or ((i % 4) + 1)
		for k = 1, nLots do
			q[k] = { auctionID = 60000 + i * 100 + k, buyoutAmount = 15000, quantity = 1 }
		end
		stressDeals[i] = {
			idKey = "de:" .. tostring(57500 + i),
			mode = "de",
			kind = "item",
			itemID = 57500 + i,
			itemName = "Synthetic Plate " .. tostring(i),
			quality = 2,
			ahPrice = 15000,
			deNet = 32000,
			deAsNet = 38400,
			deValue = 32000,
			deDisplayValue = 33684,
			profitPerUnit = 17000 + (30 - i) * 100,
			totalProfit = (17000 + (30 - i) * 100) * nLots,
			profitableQty = nLots,
			listedQty = nLots,
			buyQueue = q,
			verifiedAt = nowSec,
			status = "ready_to_buy",
			source = "Browse",
		}
	end

	local isoNs = {
		SniperEngine = {
			LIVE_CHECK_TTL = 60,
			GetDefaults = function()
				return { deMinProfitCopper = 1000, deUseArcaneSalvager = false, deApplyAHCut = true, deQualityFilter = "all", deAutoFromBrowse = true }
			end,
			GetSettings = function()
				return { deMinProfitCopper = 1000, deUseArcaneSalvager = false, deApplyAHCut = true, deQualityFilter = "all", deAutoFromBrowse = true }
			end,
			GetDEDeals = function() return stressDeals end,
			GetVendorDeals = function() return {} end,
			GetGapDeals = function() return {} end,
			GetScanProgress = function() return { active = false, phase = "idle" } end,
			GetDEScanStats = function() return { equipScanned = 30, profitable = 30, uncachedPending = 0 } end,
			GetPurchaseState = function() return nil end,
			SetListener = function() end,
			HandleDEAction = function() return true end,
		},
	}

	assert(loadfile(addonDir .. "UI_Theme.lua"))("MerchantMaster", isoNs)
	assert(loadfile(addonDir .. "UI_Sniper.lua"))("MerchantMaster", isoNs)
	local Theme = isoNs.Theme
	local UIS = isoNs.UISniper
	Theme.SetSkin("goblin", true)

	-- 1a. Theme.CreatePlateButton text-only 25-cycle CSimpleButton stress test
	local host = makeCppWidget("Frame", "DriftHost", _G.UIParent)
	local txtBtn = Theme.CreatePlateButton(host, "Buy (23)", 92, 24, { variant = "primary", fontSize = 11, weight = "semibold" })
	check(txtBtn._pushedOffX == 0 and txtBtn._pushedOffY == 0,
		"Theme.CreatePlateButton calls SetPushedTextOffset(0, 0)")
	local _, _, _, baseTxtX, baseTxtY = readFirstPoint(txtBtn._mmLabel)
	for cyc = 1, 25 do
		simCppMouseDown(txtBtn)
		txtBtn:SetText("Buy (" .. tostring(23 - (cyc % 5)) .. ")")
		txtBtn:SetVariant("secondary")
		if cyc % 2 == 0 then
			txtBtn:Disable()
		else
			simCppMouseUp(txtBtn)
			if txtBtn:GetScript("OnLeave") then txtBtn:GetScript("OnLeave")(txtBtn) end
		end
		if cyc % 5 == 0 and txtBtn:GetScript("OnHide") then
			txtBtn:GetScript("OnHide")(txtBtn)
		end
		txtBtn:SetEnabled(true)
		txtBtn:SetVariant("primary")
		txtBtn:SetText("Buy (23)")
		if txtBtn._mmResetPressFeedback then txtBtn._mmResetPressFeedback(txtBtn) end
		local _, _, _, cx, cy = readFirstPoint(txtBtn._mmLabel)
		nearZero(cx - baseTxtX, "CreatePlateButton text-only X cycle " .. cyc)
		nearZero(cy - baseTxtY, "CreatePlateButton text-only Y cycle " .. cyc)
	end

	-- 1b. Theme.CreatePlateButton icon+text dynamic label-width toggle (20 cycles)
	local icoBtn = Theme.CreatePlateButton(host, "Start Gap Scan", 138, 26, { variant = "primary", icon = "search", iconSize = 12 })
	check(icoBtn._pushedOffX == 0 and icoBtn._pushedOffY == 0,
		"Theme.CreatePlateButton(icon) calls SetPushedTextOffset(0, 0)")
	local _, _, _, baseIcoX, baseIcoY = readFirstPoint(icoBtn._mmIcon)
	local _, _, _, baseIcoLblX, baseIcoLblY = readFirstPoint(icoBtn._mmLabel)
	for cyc = 1, 20 do
		simCppMouseDown(icoBtn)
		icoBtn:SetText("Stop")
		simCppMouseUp(icoBtn)
		if icoBtn:GetScript("OnLeave") then icoBtn:GetScript("OnLeave")(icoBtn) end
		icoBtn:SetText("Start Gap Scan")
		if icoBtn._mmResetPressFeedback then icoBtn._mmResetPressFeedback(icoBtn) end
		local _, _, _, ix, iy = readFirstPoint(icoBtn._mmIcon)
		local _, _, _, lx, ly = readFirstPoint(icoBtn._mmLabel)
		nearZero(ix - baseIcoX, "CreatePlateButton icon X cycle " .. cyc)
		nearZero(iy - baseIcoY, "CreatePlateButton icon Y cycle " .. cyc)
		nearZero(lx - baseIcoLblX, "CreatePlateButton icon label X cycle " .. cyc)
		nearZero(ly - baseIcoLblY, "CreatePlateButton icon label Y cycle " .. cyc)
	end

	-- 1c. Mounted UI_Sniper DE action button 25-cycle click + disable + SetText + scroll/recycle stress test
	local mountRoot = makeCppWidget("Frame", "DriftSniperRoot", _G.UIParent)
	mountRoot:SetSize(980, 620)
	UIS.Mount(mountRoot)
	UIS.Show("sniper_de")
	local deView = UIS.GetViews().de
	check(deView ~= nil and deView.table ~= nil, "Mounted UI_Sniper deView created")

	-- Verify CreatePlateButton header & row buttons are NOT double-hooked and enforce SetPushedTextOffset(0, 0)
	for _, hBtn in ipairs({ deView.snapBtn, deView.browseBtn, deView.clearBtn }) do
		check(hBtn._pushedOffX == 0 and hBtn._pushedOffY == 0, "DE top bar button enforces SetPushedTextOffset(0, 0)")
		check(hBtn._microAttached ~= true, "CreatePlateButton is NOT double-hooked by state._micro.attachButton")
	end

	local row1 = deView.table.rows[1]
	local actBtn1 = row1.actionBtn
	check(actBtn1 ~= nil and actBtn1._pushedOffX == 0 and actBtn1._pushedOffY == 0,
		"DE row actionBtn enforces SetPushedTextOffset(0, 0)")
	check(actBtn1:GetText() == "Buy (23)", "First DE row shows 'Buy (23)', got " .. tostring(actBtn1:GetText()))
	local _, _, _, r1BaseX, r1BaseY = readFirstPoint(actBtn1._mmLabel)
	local wheelFn = deView.table.body:GetScript("OnMouseWheel")
	check(type(wheelFn) == "function", "DE table body exposes OnMouseWheel handler")

	for cyc = 1, 25 do
		-- Press button while on row 1, then change text/disable/scroll-recycle while pressed!
		simCppMouseDown(actBtn1)
		actBtn1:SetText("Buying...")
		actBtn1:SetEnabled(false)
		wheelFn(deView.table.body, -1) -- scroll down 3 rows -> row 1 recycles to a different deal!
		deView.table:RenderRows(false)
		local _, _, _, midX, midY = readFirstPoint(actBtn1._mmLabel)
		nearZero(midX - r1BaseX, "DE row actionBtn X after mid-press scroll recycle " .. cyc)
		nearZero(midY - r1BaseY, "DE row actionBtn Y after mid-press scroll recycle " .. cyc)
		simCppMouseUp(actBtn1)
		wheelFn(deView.table.body, 1) -- scroll back to top
		deView.table:RenderRows(false)
		local _, _, _, restX, restY = readFirstPoint(actBtn1._mmLabel)
		nearZero(restX - r1BaseX, "DE row actionBtn X after scroll-back cycle " .. cyc)
		nearZero(restY - r1BaseY, "DE row actionBtn Y after scroll-back cycle " .. cyc)
	end

	-- Restore globals before loading full host_fixture.lua
	for k, v in pairs(savedGlobals) do
		_G[k] = v
	end
end

---------------------------------------------------------------------------------------------------
-- 2. End-to-End DE Sniper (Real MarketScan + SniperEngine + UI_Sniper + Disenchant via host_fixture)
---------------------------------------------------------------------------------------------------
local ns, frames, host = dofile(testsDir .. "host_fixture.lua")
local SE = ns.SniperEngine
local MS = ns.MarketScan
local UIS = ns.UISniper
local app = ns.app

-- Save & install deterministic mock clock, timers, items, and AH state
local mockNow = 5000
local pendingTimers = {}
_G.GetTime = function() return mockNow end
_G.time = function() return 1794360000 + math.floor(mockNow) end

_G.C_Timer.After = function(delay, fn)
	if type(fn) ~= "function" then return end
	pendingTimers[#pendingTimers + 1] = { at = mockNow + (tonumber(delay) or 0), fn = fn, fired = false }
end
_G.C_Timer.NewTimer = function(delay, fn)
	local t = { at = mockNow + (tonumber(delay) or 0), fn = fn, fired = false, cancelled = false }
	function t:Cancel() self.cancelled = true end
	pendingTimers[#pendingTimers + 1] = t
	return t
end

local function flushTimers(advanceSec)
	mockNow = mockNow + (advanceSec or 0)
	local prog = true
	while prog do
		prog = false
		for i = 1, #pendingTimers do
			local t = pendingTimers[i]
			if t and not t.fired and not t.cancelled and t.at <= mockNow then
				t.fired = true
				t.fn()
				prog = true
			end
		end
	end
end

local function fireEvent(ev, ...)
	for _, f in ipairs(frames) do
		if f._events and f._events[ev] and f._scripts and f._scripts.OnEvent then
			f._scripts.OnEvent(f, ev, ...)
		end
	end
	if MS and type(MS.HandleEvent) == "function" then
		local me = host.eventFrame
		if not (me and me._events and me._events[ev]) then
			MS.HandleEvent(ev, ...)
		end
	end
end

local SECRET_SENTINEL = newproxy and newproxy(false) or { __isSecret = true }
local origIsSecret = _G.issecretvalue
_G.issecretvalue = function(v)
	if v == SECRET_SENTINEL then return true end
	return origIsSecret and origIsSecret(v) or false
end

local mockMoney = 500000000 -- 50,000g
_G.GetMoney = function() return mockMoney end
local mockThrottledReady = true
local mockItemSearch = {}
local mockBrowseRows = {}
local ahTrace = {}
local hookRefreshCount = 0

local synthItems = {
	[57101] = { name = "Synthetic Arcanite Bracers", quality = 3, ilvl = 58, sell = 12000, equipLoc = "INVTYPE_WRIST", classID = 4, subID = 4 },
	[57102] = { name = "Synthetic Valor Gauntlets", quality = 3, ilvl = 56, sell = 10000, equipLoc = "INVTYPE_HAND", classID = 4, subID = 4 },
	[57201] = { name = "Synthetic Unique Seed Helm", quality = 2, ilvl = 54, sell = 8000, equipLoc = "INVTYPE_HEAD", classID = 4, subID = 3 },
}
local hiddenCache = {}

local origGetItemInfo = _G.GetItemInfo
_G.GetItemInfo = function(q)
	local id = tonumber(q) or (type(q) == "string" and tonumber(q:match("item:(%d+)")))
	if id and hiddenCache[id] then return nil end
	local rec = id and synthItems[id]
	if rec then
		local lnk = (type(q) == "string" and q:find("|H", 1, true)) and q
			or string.format("|cff0070dd|Hitem:%d::::::::60:::::::|h[%s]|h|r", id, rec.name)
		return rec.name, lnk, rec.quality, rec.ilvl, 55, "Armor", "Plate", 1, rec.equipLoc, 134400, rec.sell, rec.classID, rec.subID, 0
	end
	if id and id >= 70000 and id < 75000 then
		return "Synthetic Bench Gear " .. id,
			string.format("|cff1eff00|Hitem:%d::::::::55:::::::|h[Synthetic Bench Gear %d]|h|r", id, id),
			2, 50, 45, "Armor", "Mail", 1, "INVTYPE_CHEST", 134400, 5000, 4, 3, 0
	end
	return origGetItemInfo and origGetItemInfo(q) or nil
end

_G.C_Item.GetItemInfo = _G.GetItemInfo
_G.C_Item.GetItemInfoInstant = function(q)
	local id = tonumber(q) or (type(q) == "string" and tonumber(q:match("item:(%d+)")))
	local rec = id and synthItems[id]
	if rec then
		return id, "Armor", "Plate", rec.equipLoc, 134400, rec.classID, rec.subID
	end
	if id and id >= 70000 and id < 75000 then
		return id, "Armor", "Mail", "INVTYPE_CHEST", 134400, 4, 3
	end
	return nil
end

_G.C_AuctionHouse.IsThrottledMessageSystemReady = function() return mockThrottledReady end
_G.C_AuctionHouse.SendBrowseQuery = function(params)
	ahTrace[#ahTrace + 1] = { fn = "SendBrowseQuery", params = params }
	return true
end
_G.C_AuctionHouse.GetBrowseResults = function() return mockBrowseRows end
_G.C_AuctionHouse.HasFullBrowseResults = function() return true end
_G.C_AuctionHouse.SendSearchQuery = function(itemKey)
	ahTrace[#ahTrace + 1] = { fn = "SendSearchQuery", itemID = itemKey and itemKey.itemID, at = mockNow }
	return true
end
_G.C_AuctionHouse.GetNumItemSearchResults = function(itemKey)
	local id = type(itemKey) == "table" and itemKey.itemID or itemKey
	local list = mockItemSearch[id]
	return list and #list or 0
end
_G.C_AuctionHouse.GetItemSearchResultInfo = function(itemKey, idx)
	local id = type(itemKey) == "table" and itemKey.itemID or itemKey
	local list = mockItemSearch[id]
	return list and list[idx] or nil
end
_G.C_AuctionHouse.HasFullItemSearchResults = function() return true end
_G.C_AuctionHouse.GetItemKeyInfo = function(itemKey)
	local id = type(itemKey) == "table" and itemKey.itemID or nil
	return { itemID = id, itemName = (id and synthItems[id] and synthItems[id].name) or "Gear", isCommodity = false }
end
_G.C_AuctionHouse.PlaceBid = function(auctionID, amount)
	ahTrace[#ahTrace + 1] = { fn = "PlaceBid", auctionID = auctionID, amount = amount, at = mockNow }
	return true
end

local origDefaultDE = ns._defaultGetItemDEBreakdown
local origGetDE = ns.GetItemDEBreakdown
local origIsDE = ns.IsItemDisenchantable
local origFastEV = ns.GetFastDEExpectedValue
local origHasObs = ns.HasDEObservations

local function installSynthDEModel()
	local customFn = function(itemID, itemLink)
		if hiddenCache[itemID] then return nil, "uncached" end
		if itemID == 57101 or itemID == 57102 then
			return {
				quality = 3, ilvl = 58, className = "Armor",
				grossCopper = 47368, netCopper = 45000, asGrossCopper = 56842, asNetCopper = 54000,
				minNetCopper = 45000, maxNetCopper = 45000, primarySummary = "100% Large Brilliant Shard",
				outcomes = { { matID = 14344, name = "Large Brilliant Shard", matRate = 1.0, amountOfMats = 1.0, evGross = 47368, evNet = 45000, evNetRounded = 45000 } },
			}, nil
		elseif itemID == 57201 then
			return {
				quality = 2, ilvl = 54, className = "Armor",
				grossCopper = 36842, netCopper = 35000, asGrossCopper = 44211, asNetCopper = 42000,
				minNetCopper = 35000, maxNetCopper = 35000, primarySummary = "80% Illusion Dust",
				outcomes = {},
			}, nil
		elseif itemID and itemID >= 70000 and itemID < 75000 then
			local profitable = ((itemID - 70000) % 10 == 0)
			local net = profitable and 40000 or 5000
			return {
				quality = 2, ilvl = 50, className = "Armor",
				grossCopper = math.floor(net / 0.95 + 0.5), netCopper = net,
				asGrossCopper = math.floor((net * 1.2) / 0.95 + 0.5), asNetCopper = math.floor(net * 1.2 + 0.5),
				primarySummary = "75% Dream Dust", outcomes = {},
			}, nil
		end
		return nil, "ineligible"
	end
	ns._defaultGetItemDEBreakdown = customFn
	ns.GetItemDEBreakdown = customFn
	ns.IsItemDisenchantable = function(id)
		if hiddenCache[id] then return nil, "uncached", nil end
		if synthItems[id] or (id and id >= 70000 and id < 75000) then
			return true, nil, { classID = 4, className = "Armor", quality = 2, ilvl = 50 }
		end
		return false, "ineligible", nil
	end
	ns.GetFastDEExpectedValue = function(_, _, ilvl, useAS, applyCut)
		local base = (ilvl == 58) and 45000 or 35000
		if useAS then base = math.floor(base * 1.2 + 0.5) end
		if applyCut == false then base = math.floor(base / 0.95 + 0.5) end
		return base, false
	end
	ns.HasDEObservations = function() return false end
end
installSynthDEModel()

-- Open Auction House and Sniper DE tab via real host window
_G.AuctionHouseFrame:Show()
fireEvent("AUCTION_HOUSE_SHOW")
app.panel:Show()
_G.MerchantMasterAPI.SetTab("sniper_de")
local deView = UIS.GetViews().de
check(deView ~= nil and UIS.IsShown() == true and UIS.GetActiveSubTab() == "sniper_de",
	"Real host mounted and displayed Disenchant Sniper tab")

local function findVisibleDERow(itemID)
	for _, r in ipairs(deView.table.rows) do
		if r:IsShown() and r._deal and r._deal.itemID == itemID then
			return r
		end
	end
	return nil
end

-- 2a. Preemption of active Scan All Equipment + Hidden OrderFlow resilience + 0ms CheckItemLive
SE.ClearDEDeals()
SE.SetOption("deMinProfitCopper", 1000)
SE.SetOption("deUseArcaneSalvager", false)
SE.SetOption("deApplyAHCut", true)

-- Simulate restored OrderFlow in "sell" stage while cartBuyerModal is hidden -> must NOT block Sniper!
local ofState = app.orderFlow.GetState()
ofState.active = true
ofState.activeStage = "sell"
if app.ui.cartBuyerModal then app.ui.cartBuyerModal:Hide() end
app._ahBuyingMode = false

-- Start Scan All Equipment so marketScan.active == true and AHChannel == "market_scan"
deView.browseBtn:Click("LeftButton")
check(MS.GetState().active == true, "Scan All Equipment activated marketScan.active == true")

-- Inject unverified 57101 deal via browse batch
SE.IngestBrowseBatch({
	{ itemID = 57101, minPrice = 20000, totalQuantity = 24, quality = 3, isCommodity = false,
		itemKey = { itemID = 57101, itemLevel = 58, itemSuffix = 0, battlePetSpeciesID = 0 } },
}, ns.DetectActiveEconomy())
UIS.Refresh("test_seed_57101")

-- Set bagScan.lastSent = mockNow (0.0s ago!) and verify CheckItemLive still fires in 0ms without SNIPER_QUERY_GAP delay
local row57101 = findVisibleDERow(57101)
check(row57101 ~= nil and row57101.actionBtn:GetText() == "Check", "57101 row mounted with 'Check' CTA")
ahTrace = {}
local checkStartedAt = mockNow
row57101.actionBtn:Click("LeftButton")
check(MS.GetState().active == false, "Check preempted active Scan All Equipment immediately")
check(row57101._deal.status == "checking" and row57101.actionBtn:GetText() == "Checking...",
	"Check transitioned 57101 to 'checking' and 'Checking...' despite active marketScan & OrderFlow sell stage")
check(#ahTrace == 1 and ahTrace[1].fn == "SendSearchQuery" and ahTrace[1].itemID == 57101 and ahTrace[1].at == checkStartedAt,
	"CheckItemLive dispatched SendSearchQuery synchronously at 0ms without SNIPER_QUERY_GAP stall")
check(deView.statusFs:GetText():find("Checking", 1, true) ~= nil,
	"deView.statusFs preserves 'Checking...' message during active Check (not wiped by onActionClick)")

-- Deliver 23 cheap listings @ 20,000c + 1 wall listing @ 60,000c
local search57101 = {}
for k = 1, 23 do
	search57101[k] = {
		auctionID = 71000 + k,
		buyoutAmount = 20000,
		quantity = 1,
		containsOwnerItem = false,
		quality = 3,
		itemKey = { itemID = 57101, itemLevel = 58, itemSuffix = 0, battlePetSpeciesID = 0 },
		itemLink = "|cff0070dd|Hitem:57101::::::::58:::::::|h[Synthetic Arcanite Bracers]|h|r",
	}
end
search57101[24] = {
	auctionID = 71999,
	buyoutAmount = 60000,
	quantity = 1,
	containsOwnerItem = false,
	quality = 3,
	itemKey = { itemID = 57101, itemLevel = 58, itemSuffix = 0, battlePetSpeciesID = 0 },
	itemLink = "|cff0070dd|Hitem:57101::::::::58:::::::|h[Synthetic Arcanite Bracers]|h|r",
}
mockItemSearch[57101] = search57101
fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57101, itemLevel = 58, itemSuffix = 0, battlePetSpeciesID = 0 })

local d57101 = SE.deDealsByKey["de:57101"] or row57101._deal
check(d57101.status == "ready_to_buy" and type(d57101.buyQueue) == "table" and #d57101.buyQueue == 23,
	"applyDEItemRows populated 23-lot buyQueue and marked ready_to_buy")
row57101 = findVisibleDERow(57101)
check(row57101.actionBtn:GetText() == "Buy (23)" and stripColors(row57101.cells[9]:GetText()) == "Verified",
	"Row CTA updated to 'Buy (23)' and Status cell to 'Verified'")

-- 2b. Full 23-lot Buy sweep advancing 5s per lot (115s > 60s LIVE_CHECK_TTL!) + PlaceBid-before-Refresh order + arg1 resilience
check(SE.LIVE_CHECK_TTL == 60, "SE.LIVE_CHECK_TTL raised to 60s")
local origRefresh = UIS.Refresh
local origPlaceBid = _G.C_AuctionHouse.PlaceBid
local orderLog = {}
UIS.Refresh = function(reason)
	hookRefreshCount = hookRefreshCount + 1
	orderLog[#orderLog + 1] = "Refresh:" .. tostring(reason)
	return origRefresh(reason)
end
_G.C_AuctionHouse.PlaceBid = function(aid, amt)
	orderLog[#orderLog + 1] = "PlaceBid:" .. tostring(aid)
	return origPlaceBid(aid, amt)
end

for stepIdx = 1, 23 do
	local expectedLeft = 24 - stepIdx
	local expectedLabel = (expectedLeft > 1) and ("Buy (" .. expectedLeft .. ")") or "Buy"
	check(row57101.actionBtn:GetText() == expectedLabel,
		string.format("Lot %d/23 pre-click label '%s', got '%s'", stepIdx, expectedLabel, tostring(row57101.actionBtn:GetText())))

	orderLog = {}
	local refBefore = hookRefreshCount
	row57101.actionBtn:Click("LeftButton")
	check(orderLog[1] == ("PlaceBid:" .. tostring(71000 + stepIdx)),
		"Lot " .. stepIdx .. ": PlaceBid executed FIRST before any UI.Refresh (got " .. tostring(orderLog[1]) .. ")")
	local refDelta = hookRefreshCount - refBefore
	check(refDelta <= 1, "Lot " .. stepIdx .. ": UI.Refresh executed at most 1 time on Buy click (got " .. refDelta .. ")")

	mockNow = mockNow + 5 -- 5s per lot -> 115s total (> 60s LIVE_CHECK_TTL)!
	local completedAt = mockNow
	local compArg = 71000 + stepIdx
	if stepIdx == 20 then compArg = nil
	elseif stepIdx == 21 then compArg = 0
	elseif stepIdx == 22 then compArg = SECRET_SENTINEL
	end
	fireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", compArg)
	flushTimers(0.2) -- drain coalesced refresh

	if stepIdx < 23 then
		check(d57101.status == "ready_to_buy" and #d57101.buyQueue == (23 - stepIdx),
			"Lot " .. stepIdx .. " completed cleanly across LIVE_CHECK_TTL boundary; remaining=" .. tostring(23 - stepIdx))
		check(d57101.verifiedAt == completedAt,
			"Lot " .. stepIdx .. " refreshed deal.verifiedAt to " .. tostring(completedAt))
	else
		check(d57101.status == "bought" and #d57101.buyQueue == 0,
			"Final lot 23/23 completed cleanly and transitioned deal to 'bought'")
		check(row57101.actionBtn:GetText() == "Bought" and not row57101.actionBtn:IsEnabled(),
			"Final lot updated button to disabled 'Bought'")
	end
end

UIS.Refresh = origRefresh
_G.C_AuctionHouse.PlaceBid = origPlaceBid

-- 2c. Competing Sniper UI_ERROR_MESSAGE 0ms Recovery (Buy (4) -> sniped lot #1 -> immediate Buy (3) lot #2) + Throttle resilience
SE.ClearDEDeals()
SE.IngestBrowseBatch({
	{ itemID = 57102, minPrice = 20000, totalQuantity = 4, quality = 3, isCommodity = false,
		itemKey = { itemID = 57102, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0 } },
}, ns.DetectActiveEconomy())
UIS.Refresh("seed_57102")
mockItemSearch[57102] = {
	{ auctionID = 72001, buyoutAmount = 20000, quantity = 1, quality = 3, itemKey = { itemID = 57102, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = "|cff0070dd|Hitem:57102::::::::56:::::::|h[Synthetic Valor Gauntlets]|h|r" },
	{ auctionID = 72002, buyoutAmount = 20000, quantity = 1, quality = 3, itemKey = { itemID = 57102, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = "|cff0070dd|Hitem:57102::::::::56:::::::|h[Synthetic Valor Gauntlets]|h|r" },
	{ auctionID = 72003, buyoutAmount = 20000, quantity = 1, quality = 3, itemKey = { itemID = 57102, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = "|cff0070dd|Hitem:57102::::::::56:::::::|h[Synthetic Valor Gauntlets]|h|r" },
	{ auctionID = 72004, buyoutAmount = 20000, quantity = 1, quality = 3, itemKey = { itemID = 57102, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = "|cff0070dd|Hitem:57102::::::::56:::::::|h[Synthetic Valor Gauntlets]|h|r" },
}
local row57102 = findVisibleDERow(57102)
row57102.actionBtn:Click("LeftButton")
fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57102, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0 })
flushTimers(0.2)
row57102 = findVisibleDERow(57102)
check(row57102.actionBtn:GetText() == "Buy (4)", "57102 verified with 'Buy (4)'")

-- Click Buy (4) even while IsThrottledMessageSystemReady() == false -> must still dispatch PlaceBid!
mockThrottledReady = false
ahTrace = {}
row57102.actionBtn:Click("LeftButton")
check(#ahTrace == 1 and ahTrace[1].fn == "PlaceBid" and ahTrace[1].auctionID == 72001,
	"Buy (4) dispatches PlaceBid synchronously even when IsThrottledMessageSystemReady() == false")
mockThrottledReady = true

-- Unrelated UI_ERROR_MESSAGE ("Out of range.") must be ignored
fireEvent("UI_ERROR_MESSAGE", 1, "Out of range.")
check(SE.GetPurchaseState() ~= nil and SE.GetPurchaseState().auctionID == 72001,
	"Unrelated UI_ERROR_MESSAGE ('Out of range.') does not abort active Sniper purchase")

-- Competing sniper took 72001 -> UI_ERROR_MESSAGE pops 72001 in 0ms (0s elapsed!) and frees AHChannel
local errTime = mockNow
fireEvent("UI_ERROR_MESSAGE", 1, "That item is no longer available.")
check(mockNow == errTime and SE.GetPurchaseState() == nil and ns.AHChannel.GetOwner() == nil,
	"Sniped UI_ERROR_MESSAGE cleared SE.purchase and AHChannel in 0ms")
local d57102 = row57102._deal
check(d57102.status == "ready_to_buy" and #d57102.buyQueue == 3 and d57102.buyQueue[1].auctionID == 72002,
	"Sniped UI_ERROR_MESSAGE popped dead 72001 and promoted lot #2 (72002) with 3 remaining")
flushTimers(0.2)
row57102 = findVisibleDERow(57102)
check(row57102.actionBtn:GetText() == "Buy (3)", "Button immediately updated to 'Buy (3)' after snipe")
check(deView.statusFs:GetText():lower():find("sniped", 1, true) ~= nil,
	"deView.statusFs displays actionable sniped-lot warning: " .. tostring(deView.statusFs:GetText()))

-- Next click at +0s wait immediately bids lot #2 (72002)!
ahTrace = {}
row57102.actionBtn:Click("LeftButton")
check(#ahTrace == 1 and ahTrace[1].fn == "PlaceBid" and ahTrace[1].auctionID == 72002,
	"Next click after snipe immediately dispatched PlaceBid on lot #2 (72002) with 0s wait")
fireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 72002)
flushTimers(0.2)

-- AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED preserves remaining buyQueue and refreshes verifiedAt
row57102.actionBtn:Click("LeftButton") -- bids 72003
fireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
check(SE.GetPurchaseState() == nil and #d57102.buyQueue == 2 and d57102.status == "ready_to_buy",
	"AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED aborts cleanly while preserving remaining 2 lots")

-- #435: LIVE_CHECK_TTL (>60s) expiry: stale Buy returns "expired", while refreshed Expired [Check] starts live check on Click 1
mockNow = mockNow + 65
local okExpBuy, errExpBuy = SE.ExecuteDEBuy(d57102)
check(okExpBuy == false and errExpBuy == "expired",
	"Expired SE.ExecuteDEBuy past LIVE_CHECK_TTL returns (false, 'expired')")
-- Restore verified state temporarily to verify UI Expired -> Click 1 [Check] -> SendSearchQuery
d57102.status = "ready_to_buy"
d57102.verifiedAt = mockNow - 65
d57102.buyQueue = {
	{ auctionID = 72003, buyoutAmount = 20000, quantity = 1 },
	{ auctionID = 72004, buyoutAmount = 20000, quantity = 1 },
}
UIS.Refresh("ttl_expired")
row57102 = findVisibleDERow(57102)
check(row57102.actionBtn:GetText() == "Check" and stripColors(row57102.cells[9]:GetText()) == "Expired",
	"Expired LIVE_CHECK_TTL (>60s) transitions button back to 'Check' and Status to 'Expired'")
ahTrace = {}
row57102.actionBtn:Click("LeftButton")
check(d57102.status == "checking" and #ahTrace == 1 and ahTrace[1].fn == "SendSearchQuery" and ahTrace[1].itemID == 57102,
	"#435: Clicking Expired [Check] dispatches SendSearchQuery on Click 1 without wasted dead click")
-- Complete check cleanly before next block
fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57102, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0 })
flushTimers(0.2)

-- Blocked error surfacing in deView.statusFs (even while marketScan.active == true!) & matWarn omitted on errors
deView.browseBtn:Click("LeftButton") -- starts Scan All Equipment (marketScan.active = true)
SE.IngestBrowseBatch({
	{ itemID = 57102, minPrice = 20000, totalQuantity = 2, quality = 3, isCommodity = false,
		itemKey = { itemID = 57102, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0 } },
}, (ns.DetectActiveEconomy()))
UIS.Refresh("reseed_while_browsing")
row57102 = findVisibleDERow(57102)
check(row57102 ~= nil and MS.GetState().active == true, "57102 visible while marketScan.active == true")
local prevAT = SE.atAH
SE.atAH = false
_G.AuctionHouseFrame:Hide()
row57102.actionBtn:Click("LeftButton")
local errStatusTxt = deView.statusFs:GetText()
check(errStatusTxt:lower():find("auction house", 1, true) ~= nil,
	"Blocked click surfaces clear error in deView.statusFs even when ms.active was true: " .. tostring(errStatusTxt))
check(errStatusTxt:find("DE mats unpriced", 1, true) == nil,
	"#435: Urgent error status omits trailing DE matWarn suffix: " .. tostring(errStatusTxt))
_G.AuctionHouseFrame:Show()
SE.atAH = prevAT
if MS.GetState().active then app.cancelMarketScan(true) end

---------------------------------------------------------------------------------------------------
-- 3. Performance Micro-Benchmarks (IngestBrowseBatch, applyDEItemRows Dedup, Sort & Scroll)
---------------------------------------------------------------------------------------------------
-- 3a. 2,000-row IngestBrowseBatch (85% unprofitable, 10% profitable, 5% uncached) + re-ingest cache reuse + O(1) count
SE.ClearDEDeals()
SE.PruneBrowseCache()
local benchBatch = {}
for i = 1, 2000 do
	local id = 70000 + i
	if i % 20 == 0 then
		hiddenCache[id] = true -- 5% uncached (100 items)
	end
	local minP = (i % 10 == 0) and 15000 or 25000 -- 10% profitable vs 40k net, 85% unprofitable vs 5k net
	benchBatch[i] = {
		itemID = id,
		minPrice = minP,
		totalQuantity = 1,
		quality = 2,
		isCommodity = false,
		itemKey = { itemID = id, itemLevel = 50, itemSuffix = 0, battlePetSpeciesID = 0 },
	}
end

local tIng1 = os.clock()
SE.IngestBrowseBatch(benchBatch, ns.DetectActiveEconomy())
local ingest1Ms = (os.clock() - tIng1) * 1000.0
local sampleCacheKey = "70010:50:0:0"
local cachedTblBefore = SE.browseCache[sampleCacheKey]
check(cachedTblBefore ~= nil, "Browse batch populated SE.browseCache")
check(SE.GetDEScanStats().uncachedPending == 100,
	"O(1) unresolvedDECount tracked 100 uncached items (got " .. tostring(SE.GetDEScanStats().uncachedPending) .. ")")

local tIng2 = os.clock()
SE.IngestBrowseBatch(benchBatch, ns.DetectActiveEconomy())
local ingest2Ms = (os.clock() - tIng2) * 1000.0
check(SE.browseCache[sampleCacheKey] == cachedTblBefore,
	"Re-ingest reused existing SE.browseCache entry tables in place (zero per-item re-alloc)")

for i = 1, 2000 do hiddenCache[70000 + i] = nil end

-- 3b. Unique-Seed BoE applyDEItemRows dedup (50 listings with 50 unique field-8 IDs -> 1 breakdown build)
local bdCalls57201 = 0
local origModelFn = ns._defaultGetItemDEBreakdown
local countedModelFn = function(itemID, itemLink, applyCut, hintMeta)
	if itemID == 57201 then bdCalls57201 = bdCalls57201 + 1 end
	return origModelFn(itemID, itemLink, applyCut, hintMeta)
end
ns._defaultGetItemDEBreakdown = countedModelFn
ns.GetItemDEBreakdown = countedModelFn

SE.ClearDEDeals()
SE.IngestBrowseBatch({
	{ itemID = 57201, minPrice = 12000, totalQuantity = 50, quality = 2, isCommodity = false,
		itemKey = { itemID = 57201, itemLevel = 54, itemSuffix = 0, battlePetSpeciesID = 0 } },
}, (ns.DetectActiveEconomy()))
local seedRows = {}
for k = 1, 50 do
	seedRows[k] = {
		auctionID = 85000 + k,
		buyoutAmount = 12000 + k * 10,
		quantity = 1,
		containsOwnerItem = false,
		quality = 2,
		itemKey = { itemID = 57201, itemLevel = 54, itemSuffix = 0, battlePetSpeciesID = 0 },
		itemLink = string.format("|cff1eff00|Hitem:57201:0:0:0:0:0:0:%d:54:::::::|h[Synthetic Unique Seed Helm]|h|r", 900000 + k),
	}
end
mockItemSearch[57201] = seedRows
local seedDeal = SE.deDealsByKey["de:57201:54:0:0"] or SE.deDealsByKey["de:57201"] or SE.deDeals[1]
check(seedDeal ~= nil, "Seeded 57201 DE deal for uniqueID dedup benchmark")
bdCalls57201 = 0
local tApply0 = os.clock()
SE.HandleDEAction(seedDeal)
fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57201, itemLevel = 54, itemSuffix = 0, battlePetSpeciesID = 0 })
local apply50Ms = (os.clock() - tApply0) * 1000.0
check(bdCalls57201 == 1,
	"applyDEItemRows canonicalized 50 unique-seed BoE itemLinks to 1 GetItemDEBreakdown build (got " .. bdCalls57201 .. ")")
check(seedDeal.buyQueue and #seedDeal.buyQueue == 50 and seedDeal.buyQueue[50].itemLink:find(":900050:", 1, true) ~= nil,
	"applyDEItemRows preserved raw per-row auctionID and unique itemLink on all 50 buyQueue entries")

-- 3c. 200-Deal UI_Sniper Sort & 50-Tick Scroll Repaint Benchmark
SE.ClearDEDeals()
local benchDeals = {}
for i = 1, 200 do
	benchDeals[i] = {
		idKey = "de:bench:" .. i,
		mode = "de",
		kind = "item",
		itemID = 70000 + (i * 10),
		itemName = string.format("Synthetic Bench Item %03d", 201 - i),
		quality = 2,
		ahPrice = 15000,
		deNet = 40000,
		deAsNet = 48000,
		deValue = 40000,
		deDisplayValue = 42105,
		profitPerUnit = 25000 + (i % 50) * 100,
		totalProfit = 25000 + (i % 50) * 100,
		profitableQty = 1,
		listedQty = 1,
		status = "unverified",
		source = "Browse",
	}
end
local origGetDEDeals = SE.GetDEDeals
SE.GetDEDeals = function() return benchDeals end

local getDefCalls = 0
local origGetDefs = SE.GetDefaults
SE.GetDefaults = function()
	getDefCalls = getDefCalls + 1
	return origGetDefs()
end

-- Prime UI once so mergedDefaults cache is warm, then measure sort refresh + 50 scroll ticks
UIS.Refresh("prime_200")
getDefCalls = 0
local tSort0 = os.clock()
UIS.Refresh("bench_200_sort")
local sort200Ms = (os.clock() - tSort0) * 1000.0
check(getDefCalls == 0,
	"200-deal sort/refresh made 0 SE.GetDefaults calls (got " .. getDefCalls .. ")")

-- Spy on tbl.Layout, tbl.PaintHeaders, and unchanged row actionBtn.SetVariant during 50 rapid scroll ticks
local deTbl = deView.table
local layoutCalls, hdrCalls, varCalls = 0, 0, 0
local origLayout = deTbl.Layout
local origHdrs = deTbl.PaintHeaders
deTbl.Layout = function(...) layoutCalls = layoutCalls + 1; return origLayout(...) end
deTbl.PaintHeaders = function(...) hdrCalls = hdrCalls + 1; return origHdrs(...) end
for _, r in ipairs(deTbl.rows) do
	if r.actionBtn and r.actionBtn.SetVariant then
		local origSV = r.actionBtn.SetVariant
		r.actionBtn.SetVariant = function(...) varCalls = varCalls + 1; return origSV(...) end
	end
end

local wheelHandler = deTbl.body:GetScript("OnMouseWheel")
local tScroll0 = os.clock()
for tick = 1, 50 do
	wheelHandler(deTbl.body, (tick <= 25) and -1 or 1)
end
local scroll50Ms = (os.clock() - tScroll0) * 1000.0
check(layoutCalls == 0 and hdrCalls == 0,
	string.format("50 scroll ticks triggered 0 Layout (%d) and 0 PaintHeaders (%d)", layoutCalls, hdrCalls))
check(varCalls == 0,
	"50 scroll ticks across uniform 'Check' rows triggered 0 redundant SetVariant calls (got " .. varCalls .. ")")

deTbl.Layout = origLayout
deTbl.PaintHeaders = origHdrs
SE.GetDefaults = origGetDefs
SE.GetDEDeals = origGetDEDeals

-------------------------------------------------------------------------------
-- 4. Cycle 2 UI_Sniper Regressions: UIUX-29 (narrow filterCard + scrollBar wheel) & #565
-------------------------------------------------------------------------------
do
	-- scrollBar forwards OnMouseWheel to table scroll
	local sbWheel = deTbl.scrollBar and deTbl.scrollBar:GetScript("OnMouseWheel")
	check(type(sbWheel) == "function", "UIUX-29: createPooledTable wires OnMouseWheel on scrollBar")
	if type(sbWheel) == "function" then
		deTbl.scrollOffset = 0
		deTbl.data = benchDeals
		deTbl.visibleCount = 10
		sbWheel(deTbl.scrollBar, -1)
		check(deTbl.scrollOffset > 0, "UIUX-29: scrollBar OnMouseWheel advances table scrollOffset")
		deTbl.scrollOffset = 0
	end

	-- Narrow gapView.filterCard (< 806px) drops Scope to Row 3 (height 88px) and restores 62px when wide
	UIS.Show("sniper_gap")
	local views = UIS.GetViews()
	local gv = views and views.gap
	check(gv ~= nil and gv.filterCard ~= nil and gv.filters and gv.filters.scopeBtn ~= nil,
		"UIUX-29: gapView exposes filterCard and filters.scopeBtn")
	if gv and gv.filterCard then
		local origW = gv.filterCard:GetWidth()
		gv.filterCard:SetWidth(716)
		UIS.Layout()
		check(gv.filterCard:GetHeight() == 88,
			"UIUX-29: gapView.filterCard expands to 88px at 716px width (got " .. tostring(gv.filterCard:GetHeight()) .. ")")
		local pt = gv.filters.scopeBtn.GetPoint and gv.filters.scopeBtn:GetPoint(1)
		check(pt == "TOPLEFT", "UIUX-29: scopeBtn anchors TOPLEFT on Row 3 when filterCard < 806px")
		gv.filterCard:SetWidth(860)
		UIS.Layout()
		check(gv.filterCard:GetHeight() == 62,
			"UIUX-29: gapView.filterCard restores 62px at 860px width (got " .. tostring(gv.filterCard:GetHeight()) .. ")")
		local ptWide = gv.filters.scopeBtn.GetPoint and gv.filters.scopeBtn:GetPoint(1)
		check(ptWide == "TOPRIGHT", "UIUX-29: scopeBtn restores TOPRIGHT anchor when filterCard >= 806px")
		if origW and origW > 0 then gv.filterCard:SetWidth(origW) end
	end
	UIS.Show("sniper_de")
end

-------------------------------------------------------------------------------
-- 5. Wave 1 Regressions: MarketScan Throttle/Wedge/Prune, UI_Sniper Coalesce/Curve, UI_AHSellTab
-------------------------------------------------------------------------------
do
	-- 5a. MarketScan.GetState() drops dead `total` field
	local st0 = MS.GetState()
	check(st0.total == nil, "Wave 1: MarketScan.GetState() omits dead total field")

	-- 5b. MarketScan THROTTLED_MESSAGE_DROPPED retries isSniper check cleanly instead of stalling 4s
	local dropRes = nil
	ahTrace = {}
	mockThrottledReady = true
	AuctionHouseFrame:Show()
	local okChk = MS.CheckItemLive(57101, function(res) dropRes = res end)
	check(okChk == true and #ahTrace == 1 and ahTrace[1].fn == "SendSearchQuery",
		"Wave 1: CheckItemLive sends initial SendSearchQuery")
	mockThrottledReady = false
	fireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
	check(dropRes == nil, "Wave 1: Single THROTTLED_MESSAGE_DROPPED retries instead of immediately failing")
	mockThrottledReady = true
	flushTimers(0.5)
	check(#ahTrace == 2 and ahTrace[2].fn == "SendSearchQuery",
		"Wave 1: THROTTLED_MESSAGE_DROPPED cleanly retried SendSearchQuery without 4s stall (calls=" .. #ahTrace .. ")")
	MS.CancelSniperCheck()
	local activeJob = MS.GetBagStatus()
	check(activeJob == nil, "Wave 1: MarketScan.CancelSniperCheck() clears active sniper check job")

	-- 5c. MarketScan WEDGE_VALVE_SECONDS pre-send timeout breaks wedged IsThrottledMessageSystemReady()==false
	ahTrace = {}
	mockThrottledReady = false
	local origWedge = MS.WEDGE_VALVE_SECONDS
	MS.WEDGE_VALVE_SECONDS = 2
	MS.CheckItemLive(57102, function() end)
	check(#ahTrace == 0, "Wave 1: CheckItemLive defers while IsThrottledMessageSystemReady() is false")
	flushTimers(1.0)
	check(#ahTrace == 0, "Wave 1: CheckItemLive still waits before WEDGE_VALVE_SECONDS elapsed")
	flushTimers(1.5)
	check(#ahTrace == 1 and ahTrace[1].fn == "SendSearchQuery",
		"Wave 1: WEDGE_VALVE_SECONDS opens wedge valve and dispatches CheckItemLive")
	MS.CancelSniperCheck()
	MS.WEDGE_VALVE_SECONDS = origWedge
	mockThrottledReady = true

	-- 5d. MarketScan finishMarketScan gates ahDaily pruning behind shouldPrune
	local econ = ns.DetectActiveEconomy()
	MerchantMasterDB.ahHistory = MerchantMasterDB.ahHistory or {}
	MerchantMasterDB.ahHistory[econ] = MerchantMasterDB.ahHistory[econ] or {}
	MerchantMasterDB.ahHistory[econ]._prunedAt = time()
	MerchantMasterDB.ahDaily = MerchantMasterDB.ahDaily or {}
	MerchantMasterDB.ahDaily[econ] = MerchantMasterDB.ahDaily[econ] or {}
	MerchantMasterDB.ahDaily[econ][999888] = { { d = 1, lo = 100, hi = 200, n = 1 } }
	mockBrowseRows = {}
	app.refreshAllMarketValues()
	fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	flushTimers(0.1)
	check(MerchantMasterDB.ahDaily[econ][999888] ~= nil,
		"Wave 1: ahDaily stale entry skipped when shouldPrune is false (pruned within 24h)")
	MerchantMasterDB.ahHistory[econ]._prunedAt = time() - 90000
	app.refreshAllMarketValues()
	fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	flushTimers(0.1)
	check(MerchantMasterDB.ahDaily[econ][999888] == nil,
		"Wave 1: ahDaily stale entry pruned cleanly once 24h shouldPrune window elapses")

	-- 5e. #16 Lazy sub-tab construction: vendorView stays nil until sniper_vendor is actually visited
	do
		local viewsBeforeVendor = UIS.GetViews()
		check(viewsBeforeVendor.de ~= nil and viewsBeforeVendor.gap ~= nil and viewsBeforeVendor.vendor == nil,
			"C3 #16: UI_Sniper builds sub-tabs lazily (vendorView remains nil until first Show('sniper_vendor'))")
		UIS.Show("sniper_vendor")
		local viewsAfterVendor = UIS.GetViews()
		check(viewsAfterVendor.vendor ~= nil and viewsAfterVendor.vendor.frame:IsShown() == true,
			"C3 #16: UI_Sniper constructs vendorView on first Show('sniper_vendor')")
		UIS.Hide()
		check(UIS.IsShown() == false, "C3 #15: UI_Sniper Hide() marks sniper hidden")
		UIS.ApplyTheme()
		UIS.Show("sniper_gap")
		check(UIS.IsShown() == true, "C3 #15: UI_Sniper Show() restores visibility and syncs pending theme/dirty state")
	end

	-- 5e2. UI_Sniper Stage 1 progress curve monotonic (no % 6 sawtooth) + page display + cold-start copy
	UIS.Show("sniper_gap")
	local gv = UIS.GetViews().gap
	local lastBarVal = nil
	local origSetVal = gv.progressBar.SetValue
	gv.progressBar.SetValue = function(self, v, col)
		lastBarVal = v
		return origSetVal(self, v, col)
	end
	local origGetProg = SE.GetScanProgress
	local prevFrac = 0
	local monotonicOK = true
	for pg = 1, 14 do
		SE.GetScanProgress = function()
			return { active = true, phase = "browse", browsePage = pg, browseSeen = pg * 500, scanned = 0, total = 0, dealsFound = 0 }
		end
		UIS.Refresh("scan_progress")
		if not lastBarVal or lastBarVal <= prevFrac or lastBarVal > 0.9201 then
			monotonicOK = false
		end
		prevFrac = lastBarVal or prevFrac
	end
	check(monotonicOK, "Wave 1: Stage 1 browse progress bar increases monotonically across pages 1..14 and caps <= 0.92")
	local progTxt = ""
	for _, r in ipairs(gv.topCard._regions or {}) do
		if r.GetText and type(r:GetText()) == "string" and r:GetText():find("Stage 1/2", 1, true) then
			progTxt = r:GetText()
			break
		end
	end
	check(progTxt:find("page 14", 1, true) ~= nil,
		"Wave 1: Stage 1 browse progress text displays page number alongside seen count (got '" .. tostring(progTxt) .. "')")

	-- Cold-start copy matches "at least twice"
	SE.GetScanProgress = origGetProg
	gv.progressBar.SetValue = origSetVal
	SE.ClearGapDeals()
	SE.scan.lastEmptyReason = "insufficient_live_history"
	UIS.Refresh("test_cold_start_copy")
	local emptyFsTxt = ""
	for _, r in ipairs(gv.table.body._regions or {}) do
		if r.GetText and type(r:GetText()) == "string" and r:GetText():find("baseline prices", 1, true) then
			emptyFsTxt = r:GetText()
			break
		end
	end
	check(emptyFsTxt:find("at least twice", 1, true) ~= nil,
		"Wave 1: Cold-start empty copy says 'at least twice' (got '" .. tostring(emptyFsTxt) .. "')")
	SE.scan.lastEmptyReason = nil

	-- 5f. UI_Sniper coalesces non-error de_status events (without side-effect app.refresh from MarketScan)
	UIS.Show("sniper_de")
	local refreshCalls = 0
	local origRefresh = UIS.Refresh
	local origStartEq = MS.StartEquipmentBrowseScan
	MS.StartEquipmentBrowseScan = function() return true end
	UIS.Refresh = function(reason)
		refreshCalls = refreshCalls + 1
		return origRefresh(reason)
	end
	local okEq = SE.StartDEEquipmentBrowseScan()
	check(okEq == true and refreshCalls == 0,
		"Wave 1: Non-error de_status is coalesced via 0.1s timer (immediate refreshes=" .. refreshCalls .. ")")
	flushTimers(0.15)
	check(refreshCalls == 1,
		"Wave 1: Coalesced de_status flushes once after 0.1s (got " .. refreshCalls .. ")")
	MS.StartEquipmentBrowseScan = origStartEq
	UIS.Refresh = origRefresh

	-- 5g. UI_AHSellTab: warning notice amber/orange styling, throttled Refresh notice, disabled postBtn tooltip reason
	local sellTab = ns.AHSellTab
	if sellTab and type(sellTab.Render) == "function" then
		sellTab.SelectTab()
		local of = app.orderFlow
		local st = of.GetState()
		local sl = st.stages.sell
		sl.notice = "Below vendor value!"
		sl.noticeKind = "warning"
		sellTab.Render()
		local noticeText = sellTab.noticeFs and sellTab.noticeFs:GetText() or ""
		local expWarnHex = (ns.Theme and ns.Theme.PalHex and ns.Theme.PalHex("hexWarning", "ff9230")) or "|cffff9230"
		local infoHex = (ns.Theme and ns.Theme.PalHex and ns.Theme.PalHex("hexInfo", "56d4e8")) or "|cff56d4e8"
		check(noticeText:find(expWarnHex, 1, true) == 1,
			"Wave 1: AHSellTab warning notice renders active theme hexWarning (" .. expWarnHex .. "), got '" .. tostring(noticeText) .. "'")
		check(noticeText:find(infoHex, 1, true) == nil,
			"Wave 1: AHSellTab warning notice does not fall through to cyan hexInfo")

		-- Throttled Refresh shows "AH busy - retrying scan..." warning notice
		local origRefreshSell = of.RefreshSellSearch
		of.RefreshSellSearch = function() return false, "throttled" end
		sl.notice = nil
		sl.noticeKind = nil
		sellTab.sellRefreshBtn:Click("LeftButton")
		check(sl.notice == "AH busy - retrying scan..." and sl.noticeKind == "warning",
			"Wave 1: Throttled Refresh surfaces 'AH busy - retrying scan...' warning notice")
		of.RefreshSellSearch = origRefreshSell

		-- Disabled postBtn stores _disabledReason and shows it in tooltip
		local origGetPA = of.GetSellPrimaryAction
		of.GetSellPrimaryAction = function()
			return { label = "Post", enabled = false, state = "ah", action = "post_ah", reason = "insufficient_money" }
		end
		sellTab.Render()
		check(sellTab.postBtn._disabledReason == "insufficient_money",
			"Wave 1: Disabled postBtn stores pa.reason in _disabledReason")
		local tipLines = {}
		local origAddLine = GameTooltip.AddLine
		GameTooltip.AddLine = function(self, txt, ...)
			tipLines[#tipLines + 1] = tostring(txt or "")
			if origAddLine then return origAddLine(self, txt, ...) end
		end
		if sellTab.postBtn._scripts and sellTab.postBtn._scripts.OnEnter then
			sellTab.postBtn._scripts.OnEnter(sellTab.postBtn)
		end
		GameTooltip.AddLine = origAddLine
		local joinedSellTip = table.concat(tipLines, "\n")
		check(joinedSellTip:find("Cannot post:", 1, true) ~= nil and joinedSellTip:find("deposit", 1, true) ~= nil,
			"Wave 1: Disabled postBtn tooltip surfaces human-readable deposit reason (got '" .. joinedSellTip .. "')")
		of.GetSellPrimaryAction = origGetPA

		-- R2: layoutTopBar wide threshold raised 960 -> 1020 (compact at 980px so sellPriceSrcPill never overflows Zone 3, wide at 1040px)
		if sellTab.topBar and sellTab.sellPriceSrcPill then
			local origTBW = sellTab.topBar.GetWidth and sellTab.topBar:GetWidth() or 900
			sellTab.topBar:SetWidth(980)
			if sellTab.topBar._scripts and sellTab.topBar._scripts.OnSizeChanged then
				sellTab.topBar._scripts.OnSizeChanged(sellTab.topBar, 980, 176)
			end
			sellTab.Render()
			check(sellTab.sellPriceSrcPill:GetWidth() == 66,
				"R2: AHSellTab topBar at 980px uses compact layout (sellPriceSrcPill=66px, no Zone 3 overflow)")
			sellTab.topBar:SetWidth(1040)
			if sellTab.topBar._scripts and sellTab.topBar._scripts.OnSizeChanged then
				sellTab.topBar._scripts.OnSizeChanged(sellTab.topBar, 1040, 176)
			end
			sellTab.Render()
			check(sellTab.sellPriceSrcPill:GetWidth() == 76,
				"R2: AHSellTab topBar at 1040px uses wide layout (sellPriceSrcPill=76px)")
			sellTab.topBar:SetWidth(origTBW)
		end

		-- R2: updateSellLiveReadouts updates postBtn._disabledReason on live edit changes
		if sellTab.sellQtyBox and sellTab.sellQtyBox._scripts and sellTab.sellQtyBox._scripts.OnTextChanged then
			local savedItems = sl.items
			local savedIdx = sl.activeIndex
			local savedPending = sl.pendingPost
			local origGetState = of.GetSellPostButtonState
			local origGetLimit = of.GetSellPostLimit
			sl.items = { { itemID = 57101, name = "Test Herb", isCommodity = true, remaining = 5, postQty = 5 } }
			sl.activeIndex = 1
			sl.pendingPost = nil
			of.GetSellPostLimit = function() return 5 end
			of.GetSellPostButtonState = function(_, opts)
				if opts and opts.qty == 0 then return false, "invalid_qty" end
				return true, nil
			end
			sellTab.sellQtyBox:SetText("0")
			sellTab.sellQtyBox._scripts.OnTextChanged(sellTab.sellQtyBox, true)
			check(sellTab.postBtn._disabledReason == "invalid_qty",
				"R2: updateSellLiveReadouts stores blockReason in postBtn._disabledReason (got " .. tostring(sellTab.postBtn._disabledReason) .. ")")
			sellTab.sellQtyBox:SetText("2")
			sellTab.sellQtyBox._scripts.OnTextChanged(sellTab.sellQtyBox, true)
			check(sellTab.postBtn._disabledReason == nil,
				"R2: updateSellLiveReadouts clears postBtn._disabledReason when valid")
			of.GetSellPostButtonState = origGetState
			of.GetSellPostLimit = origGetLimit
			sl.items = savedItems
			sl.activeIndex = savedIdx
			sl.pendingPost = savedPending
		end

		sellTab.HideTab()
	end

	-- R2: MarketScan.HasActiveBagScan(), already-absent catalog skip, chunked post-scan history + nil ahHistory._prunedAt fix
	check(type(MS.HasActiveBagScan) == "function" and MS.HasActiveBagScan() == false,
		"R2: MarketScan.HasActiveBagScan() returns false when idle")
	MS.CheckItemLive(57109, function() end)
	check(MS.HasActiveBagScan() == true,
		"R2: MarketScan.HasActiveBagScan() returns true while sniper check job is active")
	MS.CancelSniperCheck()
	check(MS.HasActiveBagScan() == false,
		"R2: MarketScan.HasActiveBagScan() returns false after CancelSniperCheck()")

	do
		local econR2 = ns.DetectActiveEconomy()
		local savedCat = ns.ALL_CATALOG_IDS
		ns.ALL_CATALOG_IDS = { [991001] = true, [991002] = true }
		MerchantMasterDB.ahPrices[econR2] = {
			[991001] = { price = nil, qty = 0, absent = true, at = time() - 3600, itemWide = true },
			[991002] = { price = 500, qty = 4, absent = false, at = time() - 3600, itemWide = true },
		}
		-- Nil ahHistory[econR2] + stale packed ahSnapshots & ahDaily
		MerchantMasterDB.ahHistory[econR2] = nil
		MerchantMasterDB.ahSnapshots = MerchantMasterDB.ahSnapshots or {}
		MerchantMasterDB.ahSnapshots[econR2] = {
			[999777] = "v1:100,50,1;" .. tostring(time() - 60) .. ",60,2",
		}
		MerchantMasterDB.ahDaily[econR2] = {
			[999778] = "v1:1,100,200,150,150,2,2,100,,,;" .. tostring(math.floor(time() / 86400)) .. ",300,300,300,300,1,1," .. tostring(time()) .. ",,,",
			[999779] = { { d = 1, minP = 10, maxP = 10, lastP = 10 } },
		}
		-- 310 matched non-catalog items -> chunk 1 (250) sync, remaining (60) deferred via C_Timer.After(0)
		local bigRows = {}
		for i = 1, 310 do
			bigRows[i] = { itemKey = { itemID = 980000 + i, itemLevel = 0, itemSuffix = 0 }, totalQuantity = 2, minPrice = 1000 + i }
		end
		mockBrowseRows = bigRows
		app.refreshAllMarketValues()
		fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		-- Already-absent catalog item 991001 skipped; previously-present 991002 recorded; ahHistory._prunedAt stamped even though it started nil
		check(MerchantMasterDB.ahHistory[econR2] ~= nil and type(MerchantMasterDB.ahHistory[econR2]._prunedAt) == "number",
			"R2: finishMarketScan stamps ahHistory[econ]._prunedAt even when ahHistory[econ] started nil")
		check(MerchantMasterDB.ahHistory[econR2][991001] == nil,
			"R2: finishMarketScan skips recordHistorySnapshot for already-absent catalog item 991001")
		-- Count how many of the 310 items were written synchronously (must be <= 250 due to chunking!)
		local syncWritten = 0
		for i = 1, 310 do
			if MerchantMasterDB.ahHistory[econR2][980000 + i] ~= nil then syncWritten = syncWritten + 1 end
		end
		check(syncWritten > 0 and syncWritten <= 250,
			"R2: finishMarketScan chunks post-scan history writes to <=250 on frame 0 (syncWritten=" .. syncWritten .. ")")
		-- Flush C_Timer.After(0) chunks and verify all 310 + 991002 + packed snapshot/daily prune completed
		flushTimers(0)
		local totalWritten = 0
		for i = 1, 310 do
			if MerchantMasterDB.ahHistory[econR2][980000 + i] ~= nil then totalWritten = totalWritten + 1 end
		end
		check(totalWritten == 310 and MerchantMasterDB.ahHistory[econR2][991002] ~= nil,
			"R2: All 310 matched items + transitioned catalog item 991002 finish writing after C_Timer.After(0) chunks (total=" .. totalWritten .. ")")
		local snapAfter = MS.ReadSnapshots(MerchantMasterDB.ahSnapshots[econR2][999777])
		check(snapAfter and #snapAfter == 3 and snapAfter[2] == 60,
			"R2: Packed ahSnapshots stale prefix pruned cleanly without double-decode")
		local dailyAfter = MS.ReadDaily(MerchantMasterDB.ahDaily[econR2][999778])
		check(dailyAfter and #dailyAfter == 1 and dailyAfter[1].minP == 300 and MerchantMasterDB.ahDaily[econR2][999779] == nil,
			"R2: Packed ahDaily stale day pruned cleanly without double-decode")
		-- Clean up
		for i = 1, 310 do
			MerchantMasterDB.ahPrices[econR2][980000 + i] = nil
			MerchantMasterDB.ahHistory[econR2][980000 + i] = nil
			MerchantMasterDB.ahDaily[econR2][980000 + i] = nil
			MerchantMasterDB.ahSnapshots[econR2][980000 + i] = nil
		end
		MerchantMasterDB.ahSnapshots[econR2][999777] = nil
		MerchantMasterDB.ahDaily[econR2][999778] = nil
		ns.ALL_CATALOG_IDS = savedCat
		mockBrowseRows = {}
	end

	-- R2: SniperEngine DE 15s watchdog with left > 0 resumes fallback gap drill
	do
		local savedUsingMS = SE.scan.usingMarketScan
		local savedScanActive = SE.scan.active
		local savedPhase = SE.scan.phase
		local savedShortlist = SE.scan.shortlist
		local savedIndex = SE.scan.index
		local savedTotal = SE.scan.total
		local savedAwaitID = SE.scan.awaitingItemID
		local savedOrigPlaceBid = _G.C_AuctionHouse.PlaceBid
		local savedOrigSendSearch = _G.C_AuctionHouse.SendSearchQuery
		local savedOrigWedgeSE = SE.WEDGE_VALVE_SECONDS
		local savedOrigWatchdog = SE.BUY_WATCHDOG_TIMEOUT

		local resumedSearch = 0
		_G.C_AuctionHouse.PlaceBid = function() return true end
		_G.C_AuctionHouse.SendSearchQuery = function() resumedSearch = resumedSearch + 1 end
		SE.BUY_WATCHDOG_TIMEOUT = 1
		local testDE = {
			mode = "de",
			itemID = 57120,
			itemKey = { itemID = 57120, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
			status = "ready_to_buy",
			verifiedAt = mockNow,
			auctionID = 88001,
			buyoutPrice = 10000,
			deValue = 50000,
			usedArcaneSalvager = false,
			usedAHCut = true,
			buyQueue = {
				{ auctionID = 88001, buyoutAmount = 10000, unitBuyout = 10000, quantity = 1, deValue = 50000, profitPerUnit = 40000, totalProfit = 40000 },
				{ auctionID = 88002, buyoutAmount = 12000, unitBuyout = 12000, quantity = 1, deValue = 50000, profitPerUnit = 38000, totalProfit = 38000 },
			},
		}
		SE.scan.active = true
		SE.scan.usingMarketScan = false
		SE.scan.phase = "drill"
		SE.scan.shortlist = { { itemID = 57121, itemKey = { itemID = 57121, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } } }
		SE.scan.index = 0
		SE.scan.total = 1
		SE.scan.awaitingItemID = nil

		local okBuy = SE.ExecuteDEBuy(testDE)
		check(okBuy == true and SE.purchase ~= nil, "R2: DE buyout starts cleanly for watchdog resume test")
		flushTimers(1.2)
		check(SE.purchase == nil and testDE.status == "ready_to_buy" and resumedSearch >= 1,
			"R2: DE 15s buyout watchdog with left > 0 resumes fallback gap drill (resumedSearch=" .. resumedSearch .. ")")

		-- R2: SniperEngine WEDGE_VALVE_SECONDS resets notReadySince so subsequent wedged checks wait again
		mockThrottledReady = false
		SE.WEDGE_VALVE_SECONDS = 2
		resumedSearch = 0
		SE.scan.active = true
		SE.scan.usingMarketScan = false
		SE.scan.phase = "drill"
		SE.scan.shortlist = {
			{ itemID = 57122, itemKey = { itemID = 57122, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } },
			{ itemID = 57123, itemKey = { itemID = 57123, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } },
		}
		SE.scan.index = 0
		SE.scan.total = 2
		SE.scan.awaitingItemID = nil
		-- Trigger first wedged drill step via StartGapScan fallback (hide StartSniperQueue temporarily)
		local origStartQ = MS.StartSniperQueue
		local origEnsure = MS.EnsureBrowseRunning
		local origBuild = SE.BuildGapShortlist
		MS.StartSniperQueue = nil
		MS.EnsureBrowseRunning = nil
		SE.BuildGapShortlist = function()
			return {
				{ itemID = 57122, itemKey = { itemID = 57122, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } },
				{ itemID = 57123, itemKey = { itemID = 57123, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } },
			}, {}
		end
		SE.StartGapScan({ skipBrowse = true })
		check(resumedSearch == 0, "R2: SniperEngine fallback drill defers while IsThrottledMessageSystemReady() is false")
		flushTimers(2.2)
		check(resumedSearch == 1, "R2: SniperEngine WEDGE_VALVE_SECONDS opens once after 2s (sent=" .. resumedSearch .. ")")
		-- Complete item 1 so stepGapScan tries item 2 immediately while still wedged: must NOT fire immediately!
		SE.scan.awaitingItemID = nil
		SE.scan.index = 1
		SE.StartGapScan({ skipBrowse = true })
		check(resumedSearch == 1, "R2: Clearing notReadySince on valve fire forces next wedged call to wait WEDGE_VALVE_SECONDS again")
		SE.StopGapScan()
		MS.StartSniperQueue = origStartQ
		MS.EnsureBrowseRunning = origEnsure
		SE.BuildGapShortlist = origBuild
		mockThrottledReady = true

		SE.BUY_WATCHDOG_TIMEOUT = savedOrigWatchdog
		SE.WEDGE_VALVE_SECONDS = savedOrigWedgeSE
		_G.C_AuctionHouse.PlaceBid = savedOrigPlaceBid
		_G.C_AuctionHouse.SendSearchQuery = savedOrigSendSearch
		SE.scan.usingMarketScan = savedUsingMS
		SE.scan.active = savedScanActive
		SE.scan.phase = savedPhase
		SE.scan.shortlist = savedShortlist
		SE.scan.index = savedIndex
		SE.scan.total = savedTotal
		SE.scan.awaitingItemID = savedAwaitID
	end

	-- Phase-1 P0 DE Regression Contracts (AH-002, AH-007, AH-012)
	do
		-- AH-002: Bucketed non-commodity BoE (buyout=100000, quantity=5, totalNumberOfOwners=5, liveDE=45000)
		-- MUST resolve lotQty=1 -> rejected (never creates fake 1/5 = 20000 ready_to_buy snipe!)
		local origMaxStackDE = _G.C_Item and _G.C_Item.GetItemMaxStackSizeByID
		if _G.C_Item then
			_G.C_Item.GetItemMaxStackSizeByID = function(id)
				if id == 57102 then return 1 end
				return origMaxStackDE and origMaxStackDE(id) or 1
			end
		end
		local savedSearch57102 = mockItemSearch[57102]
		mockItemSearch[57102] = {
			{ auctionID = 79901, itemKey = { itemID = 57102, itemLevel = 58, itemSuffix = 0 }, itemLink = "|cff0070dd|Hitem:57102::::::::60:::::|h[Bucketed DE Blade]|h|r", buyoutAmount = 100000, quantity = 5, totalNumberOfOwners = 5, containsOwnerItem = false },
		}
		local bktDeDeal = { idKey = "de:57102:p0", mode = "de", kind = "item", itemID = 57102, isCommodity = false, deNet = 45000, deValue = 45000, status = "unverified", itemKey = { itemID = 57102, itemLevel = 58, itemSuffix = 0 } }
		SE.deDeals = { bktDeDeal }
		SE.deDealsByKey = { [bktDeDeal.idKey] = bktDeDeal }
		SE.OnEvent("AUCTION_HOUSE_SHOW")
		SE.StartDECheck(bktDeDeal)
		fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57102, itemLevel = 58, itemSuffix = 0, battlePetSpeciesID = 0 })
		check(bktDeDeal.status == "unavailable",
			"AH-002: applyDEItemRows resolves lotQty=1 on 5-unit BoE bucket (rejects fake 1/5 DE snipe)")

		-- AH-012a: Non-destructive DE _rawBuyQueue across setting toggles + status="not_profitable" when 0 qualify
		mockItemSearch[57102] = {
			{ auctionID = 79911, itemKey = { itemID = 57102, itemLevel = 58, itemSuffix = 0 }, itemLink = "|cff0070dd|Hitem:57102::::::::60:::::|h[Bucketed DE Blade]|h|r", buyoutAmount = 35000, quantity = 1, totalNumberOfOwners = 1, containsOwnerItem = false },
			{ auctionID = 79912, itemKey = { itemID = 57102, itemLevel = 58, itemSuffix = 0 }, itemLink = "|cff0070dd|Hitem:57102::::::::60:::::|h[Bucketed DE Blade]|h|r", buyoutAmount = 38000, quantity = 1, totalNumberOfOwners = 1, containsOwnerItem = false },
		}
		SE.SetOption("deMinProfitCopper", 1000)
		SE.SetOption("deUseArcaneSalvager", false)
		SE.SetOption("deApplyAHCut", true)
		SE.StartDECheck(bktDeDeal)
		fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57102, itemLevel = 58, itemSuffix = 0, battlePetSpeciesID = 0 })
		check(bktDeDeal.status == "ready_to_buy" and #bktDeDeal.buyQueue == 2 and #bktDeDeal._rawBuyQueue == 2,
			"AH-012: applyDEItemRows populates immutable _rawBuyQueue (2) alongside buyQueue (2)")
		-- Raise minProfit above all lots (net=45000, profits=10000 & 7000) -> 0 qualify, status="not_profitable", auctionID=nil, _rawBuyQueue preserved!
		SE.SetOption("deMinProfitCopper", 20000)
		SE.RefreshDEDealsFromCache()
		check(bktDeDeal.status == "not_profitable" and bktDeDeal.auctionID == nil and #bktDeDeal.buyQueue == 0 and #bktDeDeal._rawBuyQueue == 2,
			"AH-012: High deMinProfit sets status='not_profitable', clears auctionID, preserves _rawBuyQueue (2)")
		-- Lower minProfit back -> all 2 lots restored non-destructively!
		SE.SetOption("deMinProfitCopper", 1000)
		SE.RefreshDEDealsFromCache()
		check(bktDeDeal.status == "ready_to_buy" and #bktDeDeal.buyQueue == 2 and bktDeDeal.auctionID == 79911,
			"AH-012: Lowering deMinProfit restores all 2 lots from _rawBuyQueue and status='ready_to_buy'")

		-- AH-012c: Secret containsOwnerItem fails CLOSED in applyDEItemRows
		local deSecret = {}
		local savedSecFn = _G.issecretvalue
		_G.issecretvalue = function(v) return v == deSecret end
		mockItemSearch[57102] = {
			{ auctionID = 79921, itemKey = { itemID = 57102, itemLevel = 58, itemSuffix = 0 }, itemLink = "|cff0070dd|Hitem:57102::::::::60:::::|h[Bucketed DE Blade]|h|r", buyoutAmount = 10000, quantity = 1, containsOwnerItem = deSecret },
		}
		SE.StartDECheck(bktDeDeal)
		fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57102, itemLevel = 58, itemSuffix = 0, battlePetSpeciesID = 0 })
		check(bktDeDeal.status == "unavailable", "AH-012: applyDEItemRows fails CLOSED on secret containsOwnerItem")
		_G.issecretvalue = savedSecFn

		-- AH-007: Failed StartDEEquipmentBrowseScan preserves existing SE.deDeals
		local keepDe = { idKey = "de:keep57102", mode = "de", itemID = 57102, status = "unverified" }
		SE.deDeals = { keepDe }
		SE.deDealsByKey = { [keepDe.idKey] = keepDe }
		local origStartEquip = MS.StartEquipmentBrowseScan
		MS.StartEquipmentBrowseScan = function() return false, "channel_busy" end
		local okFailDE, errFailDE = SE.StartDEEquipmentBrowseScan()
		check(okFailDE == false and errFailDE == "channel_busy" and #SE.deDeals == 1 and SE.deDeals[1].idKey == "de:keep57102",
			"AH-007: Failed StartDEEquipmentBrowseScan starter does NOT wipe existing SE.deDeals")
		MS.StartEquipmentBrowseScan = origStartEquip

		mockItemSearch[57102] = savedSearch57102
		if _G.C_Item then _G.C_Item.GetItemMaxStackSizeByID = origMaxStackDE end
	end
end

-------------------------------------------------------------------------------
-- 10. Phase 3 UI_Sniper Regressions: AH-038, AH-039, AH-048
-------------------------------------------------------------------------------
do
	local SUI = ns.UISniper
	if SUI and SUI.Show and not (SUI.GetViews and SUI.GetViews().gap) then
		SUI.Show("sniper_gap")
	end
	local views = SUI and SUI.GetViews and SUI.GetViews()
	local gv = views and views.gap
	local vv = views and views.vendor
	local dv = views and views.de
	check(gv ~= nil and vv ~= nil and dv ~= nil, "Phase 3 UI_Sniper views available")

	-- AH-038 (UI_Sniper): Neutral 15% cut reflected in DE effective value, toggle label, tooltip, & coverage econ
	local origDynCutUI = ns.GetDynamicAHCut
	local origDetectEconUI = ns.DetectActiveEconomy
	local origCovUI = ns.GetDEMaterialPriceCoverage
	local covEconArg = nil
	ns.GetDynamicAHCut = function() return 0.15 end
	ns.DetectActiveEconomy = function() return "Forever-Neutral" end
	ns.GetDEMaterialPriceCoverage = function(econArg)
		covEconArg = econArg
		return { missing = 0, total = 24 }
	end
	local origGetDEDealsUI = SE.GetDEDeals
	local deNeutralDeal = {
		idKey = "de:59001", mode = "de", itemID = 59001, itemName = "Neutral UI Helm",
		economy = "Forever-Neutral", ahPrice = 7000, deGross = 10000,
		buyQty = 1, profitableQty = 1, listedQty = 1, status = "unverified",
	}
	local deGoneDeal = {
		idKey = "de:59002", mode = "de", itemID = 59002, itemName = "Gone DE Helm",
		economy = "Forever-Neutral", ahPrice = 5000, deGross = 20000, deNet = 17000, totalProfit = 12000,
		buyQty = 1, profitableQty = 1, listedQty = 1, status = "unavailable",
	}
	local deNotProfDeal = {
		idKey = "de:59003", mode = "de", itemID = 59003, itemName = "Unprof DE Helm",
		economy = "Forever-Neutral", ahPrice = 5000, deGross = 20000, deNet = 17000, totalProfit = 12000,
		buyQty = 1, profitableQty = 1, listedQty = 1, status = "not_profitable",
	}
	SE.GetDEDeals = function() return { deNeutralDeal, deGoneDeal, deNotProfDeal } end
	SE.SetOption("deApplyAHCut", true)
	SE.SetOption("deUseArcaneSalvager", false)
	SE.SetOption("deMinProfitCopper", 0)
	SUI.Show("sniper_de")
	check(dv.filters.applyAHCut.label:GetText() == "15% AH Cut",
		"AH-038 UI: Neutral AH updates DE cut toggle label to '15% AH Cut' (got " .. tostring(dv.filters.applyAHCut.label:GetText()) .. ")")
	check(covEconArg == "Forever-Neutral", "AH-038 UI: refreshDEView forwards active economy to GetDEMaterialPriceCoverage")
	-- KPI pill must exclude unavailable + not_profitable deals: only deNeutralDeal (+1500c = 15s, 1 item) counted!
	local deKpiTxt = (dv.kpiPill.label and dv.kpiPill.label:GetText()) or (dv.kpiPill.fs and dv.kpiPill.fs:GetText()) or tostring(dv.kpiPill._uiLastText or "")
	check(deKpiTxt:find("(1 items, 1 units)", 1, true) ~= nil,
		"AH-039 UI: refreshDEView KPI excludes unavailable & not_profitable deals (got " .. tostring(deKpiTxt) .. ")")
	-- DE row tooltip shows "-15% AH"
	local ttLines = {}
	local origTT = _G.GameTooltip
	_G.GameTooltip = {
		SetOwner = function() end,
		ClearLines = function() ttLines = {} end,
		SetHyperlink = function() end,
		SetItemByID = function() end,
		AddLine = function(_, l) ttLines[#ttLines + 1] = tostring(l) end,
		AddDoubleLine = function(_, l, r) ttLines[#ttLines + 1] = tostring(l) .. "=" .. tostring(r) end,
		Show = function() end,
		Hide = function() end,
	}
	if dv.table and dv.table.rows and dv.table.rows[1] and dv.table.rows[1]:GetScript("OnEnter") then
		dv.table.rows[1]:GetScript("OnEnter")(dv.table.rows[1])
	end
	local has15Line = false
	for _, ln in ipairs(ttLines) do
		if ln:find("-15% AH", 1, true) then has15Line = true end
	end
	check(has15Line, "AH-038 UI: DE row tooltip shows dynamic '-15% AH' on Neutral AH")
	_G.GameTooltip = origTT
	SE.GetDEDeals = origGetDEDealsUI
	ns.GetDynamicAHCut = origDynCutUI
	ns.DetectActiveEconomy = origDetectEconUI
	ns.GetDEMaterialPriceCoverage = origCovUI

	-- AH-039 UI: refreshVendorView KPI excludes unavailable / overpriced / not_profitable / purchased / done
	local origGetVendorDealsUI = SE.GetVendorDeals
	SE.GetVendorDeals = function()
		return {
			{ idKey = "vendor:59010", mode = "vendor", itemID = 59010, itemName = "Active Vendor", ahPrice = 1000, vendorSell = 3000, profitPerUnit = 2000, totalProfit = 2000, quantity = 1, status = "ready_to_buy" },
			{ idKey = "vendor:59011", mode = "vendor", itemID = 59011, itemName = "Gone Vendor", ahPrice = 1000, vendorSell = 9000, profitPerUnit = 8000, totalProfit = 8000, quantity = 1, status = "unavailable" },
			{ idKey = "vendor:59012", mode = "vendor", itemID = 59012, itemName = "Overpriced Vendor", ahPrice = 1000, vendorSell = 9000, profitPerUnit = 8000, totalProfit = 8000, quantity = 1, status = "overpriced" },
			{ idKey = "vendor:59013", mode = "vendor", itemID = 59013, itemName = "Purchased Vendor", ahPrice = 1000, vendorSell = 9000, profitPerUnit = 8000, totalProfit = 8000, quantity = 1, status = "purchased" },
		}
	end
	SE.SetOption("vendorMinProfitCopper", 0)
	SUI.Show("sniper_vendor")
	local vKpiTxt = (vv.kpiPill.label and vv.kpiPill.label:GetText()) or (vv.kpiPill.fs and vv.kpiPill.fs:GetText()) or tostring(vv.kpiPill._uiLastText or "")
	check(vKpiTxt:find("(1)", 1, true) ~= nil,
		"AH-039 UI: refreshVendorView KPI excludes unavailable/overpriced/purchased deals (got " .. tostring(vKpiTxt) .. ")")
	SE.GetVendorDeals = origGetVendorDealsUI

	-- AH-039 UI: collectGapDeals drops > 0 bypass guards (rejects zero qty / <=0 roi / zero dailySold under positive filters)
	local origGetGapDealsUI = SE.GetGapDeals
	SE.GetGapDeals = function()
		return {
			{ idKey = "gap:59020", kind = "commodity", mode = "gap", itemID = 59020, itemName = "Good Gap", buyQty = 10, avgBuyPrice = 1000, nextTierPrice = 2000, relistPrice = 1999, gapPct = 90, roiPct = 80, netProfit = 8000, totalCost = 10000, dailySold = 40, status = "ready" },
			{ idKey = "gap:59021", kind = "commodity", mode = "gap", itemID = 59021, itemName = "Zero Qty", buyQty = 0, avgBuyPrice = 1000, nextTierPrice = 2000, relistPrice = 1999, gapPct = 90, roiPct = 80, netProfit = 8000, totalCost = 10000, dailySold = 40, status = "ready" },
			{ idKey = "gap:59022", kind = "commodity", mode = "gap", itemID = 59022, itemName = "Neg ROI", buyQty = 10, avgBuyPrice = 1000, nextTierPrice = 2000, relistPrice = 1999, gapPct = 90, roiPct = -5, netProfit = 8000, totalCost = 10000, dailySold = 40, status = "ready" },
			{ idKey = "gap:59023", kind = "commodity", mode = "gap", itemID = 59023, itemName = "Zero Sales", buyQty = 10, avgBuyPrice = 1000, nextTierPrice = 2000, relistPrice = 1999, gapPct = 90, roiPct = 80, netProfit = 8000, totalCost = 10000, dailySold = 0, status = "ready" },
		}
	end
	SE.SetOption("minQty", 5)
	SE.SetOption("minRoiPct", 20)
	SE.SetOption("minDailySales", 2)
	SE.SetOption("minGapPct", 10)
	SE.SetOption("minProfitCopper", 100)
	SUI.Show("sniper_gap")
	local gapRenderedCount = gv.table and gv.table.data and #gv.table.data or 0
	check(gapRenderedCount == 1 and gv.table.data[1].itemID == 59020,
		"AH-039 UI: collectGapDeals rejects qty=0, roi<=0, dailySold=0 when positive filters are set (got " .. tostring(gapRenderedCount) .. ")")
	SE.GetGapDeals = origGetGapDealsUI

	-- AH-048 UI: Gap Price Ladder avoids 60px collapse on initial GetWidth()==0, updates on resize/Layout, and preserves [WALL] + post-wall tier
	local lad = gv.ladder or (gv.ensureLadder and gv.ensureLadder())
	check(lad ~= nil and lad.frame ~= nil and gv.ladder == lad, "AH-048: Gap ladder panel built")
	-- Simulate initial collapsed width = 0 on frame and barTrack (before layout)
	lad.frame:SetWidth(0)
	gv.frame:SetWidth(760)
	lad.tierRows[1].barTrack:SetWidth(0)
	local deepLadderDeal = {
		idKey = "gap:59030", kind = "commodity", mode = "gap", itemID = 59030, itemName = "Deep Ladder Ore",
		buyQty = 70, avgBuyPrice = 1300, totalCost = 91000, nextTierPrice = 3000, relistPrice = 2999,
		ahCut = 10497, netProfit = 108433, roiPct = 119, estHoursToSell = 4, dailySold = 40, status = "ready",
		ladder = {
			{ unitPrice = 1000, quantity = 10, isBuy = true },
			{ unitPrice = 1100, quantity = 10, isBuy = true },
			{ unitPrice = 1200, quantity = 10, isBuy = true },
			{ unitPrice = 1300, quantity = 10, isBuy = true },
			{ unitPrice = 1400, quantity = 10, isBuy = true },
			{ unitPrice = 1500, quantity = 10, isBuy = true },
			{ unitPrice = 1600, quantity = 10, isBuy = true }, -- 7 [BUY] tiers!
			{ unitPrice = 3000, quantity = 50, isWall = true }, -- [WALL]!
			{ unitPrice = 3500, quantity = 40, role = "above" }, -- post-wall context!
		},
	}
	lad:Render(deepLadderDeal)
	check(lad.frame:IsShown() == true, "AH-048: ladder:Render shows frame")
	check(lad._lastTrackW ~= nil and lad._lastTrackW > 60,
		"AH-048: ladder avoids 60px collapse when frame:GetWidth()==0 (got trackW=" .. tostring(lad._lastTrackW) .. ")")
	-- Verify collapsed summary row + [WALL] + post-wall tier are all preserved in the 6 rows!
	check(lad.tierRows[3].noteFs:GetText() == "+4 tiers",
		"AH-048: Intermediate [BUY] tiers collapsed into summary row (got '" .. tostring(lad.tierRows[3].noteFs:GetText()) .. "')")
	check(lad.tierRows[5].tagFs:GetText() == "[WALL]" and lad.tierRows[6].tagFs:GetText() == "TIER",
		"AH-048: [WALL] cliff tier (row 5) and post-wall context tier (row 6) preserved on >=6 [BUY] tiers")
	-- Resize via OnSizeChanged & UI.Layout updates barFill widths
	local wallFillBefore = lad.tierRows[5].barFill:GetWidth()
	lad.frame:SetWidth(980)
	local onLadSize = lad.frame:GetScript("OnSizeChanged")
	check(type(onLadSize) == "function", "AH-048: ladder frame has OnSizeChanged hook")
	onLadSize(lad.frame, 980, 178)
	check(lad.tierRows[5].barFill:GetWidth() > wallFillBefore,
		"AH-048: ladder OnSizeChanged updates barFill widths dynamically")
	local wallFillMid = lad.tierRows[5].barFill:GetWidth()
	lad.frame:SetWidth(1120)
	SUI.Layout()
	check(lad.tierRows[5].barFill:GetWidth() > wallFillMid,
		"AH-048: UI.Layout() triggers ladder:Layout() to resize barFill widths")
	lad.frame:Hide()
end

-------------------------------------------------------------------------------
-- 7. Phase 5 Polish Regressions (AH-060: DE filter wrap, 0g/decimal gold, preserveInProgress)
-------------------------------------------------------------------------------
do
	local SUI = ns.UISniper
	SUI.Show("sniper_de")
	local views = SUI.GetViews()
	local dv = views and views.de
	local gv = views and views.gap
	local vv = views and views.vendor

	-- 7a. DE filterCard wraps to 2 rows (64px) below 740px and stays 38px at >= 740px; topCard compacts
	dv.filterCard:SetWidth(680)
	dv.topCard:SetWidth(680)
	dv.refresh()
	check(dv.filterCard:GetHeight() == 64 and dv.topCard:GetHeight() == 64,
		"AH-060: deView filterCard & topCard wrap/compact below 740px (got fcH=" .. tostring(dv.filterCard:GetHeight()) .. " topH=" .. tostring(dv.topCard:GetHeight()) .. ")")
	dv.filterCard:SetWidth(860)
	dv.topCard:SetWidth(860)
	dv.refresh()
	check(dv.filterCard:GetHeight() == 38 and dv.topCard:GetHeight() == 52,
		"AH-060: deView filterCard & topCard return to single-row heights at >=740px")

	-- 7b. Max Spend (g) allows 0 and fractional gold is preserved in syncFilterInputs + unchanged blur skips SetOption
	SUI.Show("sniper_gap")
	SE.SetOption("minProfitCopper", 5000) -- 0.5g
	SE.SetOption("maxSpendCopper", 0)
	gv.refresh()
	check(gv.filters.minProfitGold.box:GetText() == "0.5",
		"AH-060: syncFilterInputs preserves fractional gold '0.5' (got '" .. tostring(gv.filters.minProfitGold.box:GetText()) .. "')")
	check(gv.filters.maxSpendGold.box:GetText() == "0",
		"AH-060: syncFilterInputs displays '0' for maxSpendCopper=0")
	local setOptCalls = 0
	local origSetOpt = SE.SetOption
	SE.SetOption = function(k, v)
		setOptCalls = setOptCalls + 1
		return origSetOpt(k, v)
	end
	local onFocusGain = gv.filters.minProfitGold.box:GetScript("OnEditFocusGained")
	local onFocusLost = gv.filters.minProfitGold.box:GetScript("OnEditFocusLost")
	if onFocusGain then onFocusGain(gv.filters.minProfitGold.box) end
	if onFocusLost then onFocusLost(gv.filters.minProfitGold.box) end
	check(setOptCalls == 0,
		"AH-060: unchanged blur on numeric filter box skips SetOption (got calls=" .. tostring(setOptCalls) .. ")")
	SE.SetOption = origSetOpt
	-- Typing "0" into Max Spend (g) clamps from 0 (not 1)
	gv.filters.maxSpendGold.box:SetText("0")
	local onEnterMax = gv.filters.maxSpendGold.box:GetScript("OnEnterPressed")
	if onEnterMax then onEnterMax(gv.filters.maxSpendGold.box) end
	check(_G.MerchantMasterDB and _G.MerchantMasterDB.sniper and _G.MerchantMasterDB.sniper.maxSpendCopper == 0,
		"AH-060: Max Spend (g) clamps from 0 instead of 1 (got " .. tostring(_G.MerchantMasterDB and _G.MerchantMasterDB.sniper and _G.MerchantMasterDB.sniper.maxSpendCopper) .. ")")

	-- 7c. preserveInProgress strictly matches active states (excludes terminal 'bought'/'unavailable'/'expired')
	local origGetDE = SE.GetDEDeals
	local origGetVend = SE.GetVendorDeals
	SE.SetOption("deMinProfitCopper", 50000)
	SE.SetOption("vendorMinProfitCopper", 50000)
	SE.GetDEDeals = function()
		return {
			{ idKey = "de:active", mode = "de", itemID = 61001, quality = 2, ahPrice = 10000, deNet = 10500, profitPerUnit = 500, status = "buying" },
			{ idKey = "de:gone", mode = "de", itemID = 61002, quality = 2, ahPrice = 10000, deNet = 10500, profitPerUnit = 500, status = "unavailable" },
			{ idKey = "de:bought", mode = "de", itemID = 61003, quality = 2, ahPrice = 10000, deNet = 10500, profitPerUnit = 500, status = "bought" },
		}
	end
	SE.GetVendorDeals = function()
		return {
			{ idKey = "v:active", mode = "vendor", itemID = 61004, buyoutAmount = 10000, vendorSell = 10500, profitPerUnit = 500, status = "confirming" },
			{ idKey = "v:gone", mode = "vendor", itemID = 61005, buyoutAmount = 10000, vendorSell = 10500, profitPerUnit = 500, status = "expired" },
		}
	end
	SUI.Show("sniper_de")
	dv.refresh()
	check(dv.table.rows[1]:IsShown() and not dv.table.rows[2]:IsShown()
		and dv.table.rows[1]._deal and dv.table.rows[1]._deal.idKey == "de:active",
		"AH-060: collectDEDeals preserves active 'buying' deal and filters terminal 'unavailable'/'bought'")
	SUI.Show("sniper_vendor")
	vv = SUI.GetViews().vendor
	vv.refresh()
	check(vv.table.rows[1]:IsShown() and not vv.table.rows[2]:IsShown()
		and vv.table.rows[1]._deal and vv.table.rows[1]._deal.idKey == "v:active",
		"AH-060: collectVendorDeals preserves active 'confirming' deal and filters terminal 'expired'")
	SE.GetDEDeals = origGetDE
	SE.GetVendorDeals = origGetVend
	SE.SetOption("deMinProfitCopper", 0)
	SE.SetOption("vendorMinProfitCopper", 0)
end

SE.ClearDEDeals()
ns._defaultGetItemDEBreakdown = origDefaultDE
ns.GetItemDEBreakdown = origGetDE
ns.IsItemDisenchantable = origIsDE
ns.GetFastDEExpectedValue = origFastEV
ns.HasDEObservations = origHasObs
_G.issecretvalue = origIsSecret

print(string.format("MEASURE SNIPER_DE_BENCH INGEST1_2K_MS=%.3f INGEST2_2K_MS=%.3f APPLY_50_SEED_MS=%.3f SORT_200_MS=%.3f SCROLL_50_MS=%.3f",
	ingest1Ms, ingest2Ms, apply50Ms, sort200Ms, scroll50Ms))
print(string.format("PASS: test_sniper_de_fixes (%d assertions)", count))
