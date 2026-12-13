-- Realistic WoW 16001 Performance & Event-Storm Benchmark for MerchantMaster
local addonDir = (((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../")
local snapshotsDir = addonDir .. "../MerchantMaster_Snapshots/"

_G.strmatch = string.match
_G.strfind = string.find
_G.strsub = string.sub
_G.strlower = string.lower
_G.strupper = string.upper
_G.format = string.format
_G.tinsert = table.insert
_G.tremove = table.remove
_G.tContains = function(tbl, item)
	for _, v in pairs(tbl or {}) do
		if v == item then return true end
	end
	return false
end
_G.wipe = function(t)
	if type(t) == "table" then
		for k in pairs(t) do t[k] = nil end
	end
	return t
end

local simNow = 1000.0
local wallEpoch = 1794360000
_G.time = function() return wallEpoch + math.floor(simNow - 1000.0) end
_G.GetTime = function() return simNow end
_G.GetLocale = function() return "enUS" end
_G.SecondsToTime = function(s) return tostring(s) .. "s" end
_G.IsShiftKeyDown = function() return false end
_G.PlaySound = function() end
_G.SOUNDKIT = { IG_MAINMENU_OPEN = 1, IG_MAINMENU_CLOSE = 2 }
_G.UISpecialFrames = {}
_G.SlashCmdList = {}

local counters = {
	tsmCustomPrice = 0,
	tsmToItemString = 0,
	detectGameRule = 0,
	setBagItem = 0,
	getBagSlot = 0,
	requestLoadItem = 0,
	getRecipeInfo = 0,
	tooltipGetItemByID = 0,
	appRefresh = 0,
	uiRefresh = 0,
}

local function resetCounters()
	for k in pairs(counters) do counters[k] = 0 end
end

_G.hooksecurefunc = function(tblOrName, nameOrFn, maybeFn)
	if type(tblOrName) == "string" then
		local orig = _G[tblOrName]
		local hook = nameOrFn
		_G[tblOrName] = function(...)
			local r1, r2, r3, r4
			if orig then r1, r2, r3, r4 = orig(...) end
			hook(...)
			return r1, r2, r3, r4
		end
	elseif type(tblOrName) == "table" and type(nameOrFn) == "string" and type(maybeFn) == "function" then
		local orig = tblOrName[nameOrFn]
		tblOrName[nameOrFn] = function(...)
			local r1, r2, r3, r4
			if orig then r1, r2, r3, r4 = orig(...) end
			maybeFn(...)
			return r1, r2, r3, r4
		end
	end
end

local timers = {}
_G.C_Timer = {
	After = function(delay, fn)
		timers[#timers + 1] = { due = simNow + (tonumber(delay) or 0), fn = fn, cancelled = false }
	end,
	NewTimer = function(delay, fn)
		local t = { due = simNow + (tonumber(delay) or 0), fn = fn, cancelled = false }
		function t:Cancel() self.cancelled = true end
		timers[#timers + 1] = t
		return t
	end,
}

local function stepTimersTo(targetTime)
	while true do
		local nextIdx, bestDue = nil, nil
		for i, t in ipairs(timers) do
			if not t.cancelled and t.due <= targetTime then
				if not bestDue or t.due < bestDue then
					bestDue, nextIdx = t.due, i
				end
			end
		end
		if not nextIdx then break end
		local job = table.remove(timers, nextIdx)
		simNow = job.due
		if not job.cancelled then job.fn() end
	end
	simNow = targetTime
end

local createdFrames = {}
local function makeWidget(frameType, name, parent)
	local w = {
		_type = frameType or "Frame",
		_name = name,
		_parent = parent,
		_shown = true,
		_scripts = {},
		_events = {},
		_text = "",
		_checked = false,
		_enabled = true,
		_scale = 1.0,
		_width = 100,
		_height = 20,
		_regions = {},
	}
	function w:GetName() return self._name end
	function w:GetObjectType() return self._type end
	function w:GetParent() return self._parent end
	function w:SetParent(p) self._parent = p end
	function w:GetRegions() return unpack(self._regions or {}) end
	function w:Show()
		local wasShown = self._shown
		self._shown = true
		if not wasShown and self._scripts.OnShow then self._scripts.OnShow(self) end
	end
	function w:Hide()
		local wasShown = self._shown
		self._shown = false
		if wasShown and self._scripts.OnHide then self._scripts.OnHide(self) end
	end
	function w:SetShown(b) if b then self:Show() else self:Hide() end end
	function w:IsShown() return self._shown and true or false end
	function w:IsVisible() return self._shown and true or false end
	function w:SetSize(x, y) self._width, self._height = x, y end
	function w:SetWidth(x) self._width = x end
	function w:SetHeight(y) self._height = y end
	function w:GetWidth() return self._width end
	function w:GetHeight() return self._height end
	function w:GetLeft() return 200 end
	function w:GetTop() return 900 end
	function w:SetPoint(...)
		self._points = self._points or {}
		local entry = { ... }
		for i, point in ipairs(self._points) do
			if point[1] == entry[1] then self._points[i] = entry; return end
		end
		self._points[#self._points + 1] = entry
	end
	function w:SetAllPoints(relative)
		self._points = { { "TOPLEFT", relative or self._parent, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", relative or self._parent, "BOTTOMRIGHT", 0, 0 } }
	end
	function w:ClearAllPoints() self._points = {} end
	function w:GetNumPoints() return #(self._points or {}) end
	function w:GetPoint(index)
		local p = (self._points or {})[index or 1]
		if not p then return end
		local anchor, relative, relativeAnchor, x, y = p[1], p[2], p[3], p[4], p[5]
		if type(relative) == "number" then
			x, y, relative, relativeAnchor = relative, relativeAnchor, self._parent, anchor
		else
			relative = relative or self._parent
			if type(relative) == "string" then relative = _G[relative] or relative end
			if type(relativeAnchor) == "number" then x, y, relativeAnchor = relativeAnchor, x, anchor end
		end
		return anchor, relative, relativeAnchor or anchor, x or 0, y or 0
	end
	function w:SetMovable(...) end
	function w:SetClampedToScreen(...) end
	function w:EnableMouse(...) end
	function w:RegisterForDrag(...) end
	function w:RegisterForClicks(...) end
	function w:StartMoving() end
	function w:StopMovingOrSizing() end
	function w:SetToplevel(...) end
	function w:Raise() end
	function w:SetFrameStrata(...) end
	function w:SetFixedFrameStrata(...) end
	function w:SetFrameLevel(...) end
	function w:SetFixedFrameLevel(...) end
	function w:GetFrameLevel() return 1 end
	function w:SetAlpha(...) end
	function w:SetScale(s) self._scale = tonumber(s) or 1.0 end
	function w:GetScale() return self._scale end
	function w:GetEffectiveScale() return self._scale end
	function w:SetTitle(t) self._title = t end
	function w:SetPortraitToAsset(i) self._portrait = i end
	function w:SetScript(ev, fn) self._scripts[ev] = fn end
	function w:GetScript(ev) return self._scripts[ev] end
	function w:HookScript(ev, fn)
		local old = self._scripts[ev]
		self._scripts[ev] = function(...)
			if old then old(...) end
			fn(...)
		end
	end
	function w:RegisterEvent(ev) self._events[ev] = true end
	function w:UnregisterEvent(ev) self._events[ev] = nil end
	function w:SetText(t)
		self._text = tostring(t or "")
		if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, false) end
	end
	function w:GetText() return self._text end
	function w:GetStringWidth() return #(self._text or "") * 6 end
	function w:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
	function w:SetFont(...) end
	function w:SetTextColor(...) end
	function w:SetTextInsets(...) end
	function w:SetFontString(fs) self._fs = fs end
	function w:GetFontString() return self._fs end
	function w:SetChecked(b) self._checked = b and true or false end
	function w:GetChecked() return self._checked end
	function w:SetEnabled(b) self._enabled = b and true or false end
	function w:IsEnabled() return self._enabled and true or false end
	function w:Enable() self._enabled = true end
	function w:Disable() self._enabled = false end
	function w:SetAutoFocus(...) end
	function w:SetNumeric(...) end
	function w:SetMaxLetters(...) end
	function w:HasFocus() return false end
	function w:ClearFocus() end
	function w:SetJustifyH(...) end
	function w:SetJustifyV(...) end
	function w:SetWordWrap(...) end
	function w:SetNonSpaceWrap(...) end
	function w:SetTexture(...) end
	function w:SetColorTexture(...) end
	function w:SetTexCoord(...) end
	function w:SetAtlas(...) end
	function w:SetBlendMode(...) end
	function w:SetHorizTile(...) end
	function w:SetVertTile(...) end
	function w:SetVertexColor(...) end
	function w:GetVertexColor() return 1, 1, 1, 1 end
	function w:SetDesaturated(...) end
	function w:SetDrawLayer(...) end
	function w:SetNormalTexture(...) end
	function w:SetPushedTexture(...) end
	function w:SetDisabledTexture(...) end
	function w:SetHighlightTexture(...) end
	function w:GetNormalTexture() return makeWidget("Texture", nil, self) end
	function w:GetPushedTexture() return makeWidget("Texture", nil, self) end
	function w:GetDisabledTexture() return makeWidget("Texture", nil, self) end
	function w:GetCheckedTexture() return makeWidget("Texture", nil, self) end
	function w:GetDisabledCheckedTexture() return makeWidget("Texture", nil, self) end
	function w:GetHighlightTexture() return makeWidget("Texture", nil, self) end
	function w:GetThumbTexture() return makeWidget("Texture", nil, self) end
	function w:CreateAnimationGroup()
		local ag = { Play = function() end, Stop = function() end, SetToFinalAlpha = function() end }
		function ag:CreateAnimation()
			return { SetOrder = function() end, SetDuration = function() end, SetFromAlpha = function() end, SetToAlpha = function() end, SetStartDelay = function() end }
		end
		return ag
	end
	function w:Click(btn)
		if self._scripts.OnClick then self._scripts.OnClick(self, btn or "LeftButton") end
	end
	function w:CreateTexture(n)
		local t = makeWidget("Texture", n, self)
		self._regions[#self._regions + 1] = t
		return t
	end
	function w:CreateFontString(n)
		local fs = makeWidget("FontString", n, self)
		self._regions[#self._regions + 1] = fs
		return fs
	end
	function w:CreateMaskTexture(n) return makeWidget("MaskTexture", n, self) end
	function w:AddMaskTexture(...) end
	if frameType == "GameTooltip" then
		w._lines = {}
		function w:SetOwner(...) self._lines = {} end
		function w:ClearLines() self._lines = {} end
		function w:AddLine(t) self._lines[#self._lines + 1] = tostring(t or "") end
		function w:AddDoubleLine(l, r) self._lines[#self._lines + 1] = tostring(l or "") .. " | " .. tostring(r or "") end
		function w:SetItemByID(id) self._lines[#self._lines + 1] = "Item:" .. tostring(id) end
		function w:SetHyperlink(h) self._lines[#self._lines + 1] = tostring(h) end
		function w:SetBagItem(bag, slot)
			counters.setBagItem = counters.setBagItem + 1
			local data = _G.C_TooltipInfo.GetBagItem(bag, slot)
			self._lines = {}
			if data and data.lines then
				for i, ln in ipairs(data.lines) do
					self._lines[i] = ln.leftText or ""
					if self._name then
						local fs = _G[self._name .. "TextLeft" .. i] or makeWidget("FontString", self._name .. "TextLeft" .. i, self)
						fs._text = self._lines[i]
						_G[self._name .. "TextLeft" .. i] = fs
					end
				end
			end
		end
		function w:NumLines() return #(self._lines or {}) end
	end
	return w
end

_G.UIParent = makeWidget("Frame", "UIParent", nil)
function _G.UIParent:GetWidth() return 1920 end
function _G.UIParent:GetHeight() return 1080 end
_G.GetCursorPosition = function() return 1100, 350 end
_G.Minimap = makeWidget("Frame", "Minimap", UIParent)
function _G.Minimap:GetWidth() return 140 end
function _G.Minimap:GetHeight() return 140 end

_G.CreateFrame = function(frameType, name, parent, template)
	local f = makeWidget(frameType, name, parent)
	if name then _G[name] = f end
	if template == "UICheckButtonTemplate" then
		f.Text = f:CreateFontString(name and (name .. "Text") or nil)
		f.Text:SetText("CheckButton")
	end
	if template == "WowScrollBoxList" then
		f._frames = {}
		function f:SetDataProvider(dp)
			self._dp = dp
			if self._view and self._view._initFn then
				local items = dp:GetCollection()
				local limit = math.min(#items, 20)
				for i = 1, limit do
					local rowWidget = self._frames[i] or makeWidget("Button", nil, self)
					self._view._initFn(rowWidget, items[i])
					self._frames[i] = rowWidget
				end
			end
		end
		function f:ForEachFrame(fn)
			for _, fr in ipairs(self._frames or {}) do fn(fr) end
		end
	end
	createdFrames[#createdFrames + 1] = f
	return f
end

_G.CreateScrollBoxListLinearView = function()
	local v = {}
	function v:SetElementExtent(h) self._h = h end
	function v:SetElementExtentCalculator(fn) self._calc = fn end
	function v:SetElementInitializer(_, fn) self._initFn = fn end
	function v:SetPadding(...) end
	return v
end
_G.ScrollUtil = { InitScrollBoxListWithScrollBar = function(sb, bar, view) sb._view = view; sb._bar = bar end }
_G.CreateDataProvider = function(list)
	local items = list or {}
	return { GetCollection = function() return items end, Enumerate = function() return ipairs(items) end }
end
_G.GameTooltip = makeWidget("GameTooltip", "GameTooltip", UIParent)
_G.GameTooltip_Hide = function() GameTooltip:Hide() end
_G.Settings = {
	RegisterCanvasLayoutCategory = function(f, n) return { _frame = f, _name = n, GetID = function() return 99 end } end,
	RegisterAddOnCategory = function() end,
	OpenToCategory = function() end,
}

_G.Enum = {
	GameRule = { HardcoreRuleset = 1, RPRuleset = 2, PvPRuleset = 3 },
	AuctionHouseSortOrder = { Price = 0 },
}
_G.C_GameRules = {
	IsGameRuleActive = function()
		counters.detectGameRule = counters.detectGameRule + 1
		return false
	end,
}
_G.UnitFactionGroup = function() return "Horde" end
_G.GetRealmName = function() return "Normal" end
_G.UnitName = function() return "StandalonePlayer" end
_G.GetCVar = function(k) if k == "Portal" then return "EU" end return "" end

_G.GetProfessions = function() return 1, 2, nil, nil, 3, nil end
_G.GetProfessionInfo = function(idx)
	if idx == 1 then return "Alchemy", 136240, 225, 300, 0, 0, 171 end
	if idx == 2 then return "Leatherworking", 133611, 250, 300, 0, 0, 165 end
	if idx == 3 then return "Cooking", 133971, 210, 300, 0, 0, 185 end
end
_G.C_Reputation = {
	GetFactionDataByID = function(fid)
		return {
			factionID = fid,
			name = "Durotar Supply and Logistics",
			reaction = 5,
			currentReactionThreshold = 3000,
			nextReactionThreshold = 9000,
			currentStanding = 4500,
		}
	end,
}
_G.C_CurrencyInfo = {
	GetCurrencyInfo = function(cid)
		if cid == 3402 then
			counters.uiRefresh = (counters.uiRefresh or 0) + 1
			return { quantity = 85, iconFileID = 237281 }
		end
	end,
}
_G.C_TradeSkillUI = {
	GetRecipeInfo = function()
		counters.getRecipeInfo = counters.getRecipeInfo + 1
		return nil
	end,
}

-- Simulate realistic WoW item cache: 15% cached initially, 85% require async server load!
local clientItemCache = {}
local pendingServerItemQueue = {}
_G.C_Item = {
	GetItemInfo = function(id)
		local c = clientItemCache[id]
		if c then
			return c.name, nil, 2, 20, 15, "Trade Goods", "Herb", 20, "", 134400, 250, 7, 0, 0
		end
		return nil
	end,
	GetItemIconByID = function() return 134400 end,
	RequestLoadItemDataByID = function(id)
		counters.requestLoadItem = counters.requestLoadItem + 1
		if not clientItemCache[id] then
			pendingServerItemQueue[#pendingServerItemQueue + 1] = id
		end
	end,
}

-- Realistic 5x20 = 100 bag slots with 75 distinct items (1 Waylaid Crate + 74 regular items)
_G.NUM_BAG_SLOTS = 4
local bagData = {}
for b = 0, 4 do
	bagData[b] = {}
	for s = 1, 20 do
		local idx = b * 20 + s
		if idx == 1 then
			bagData[b][s] = { itemID = 248682, stackCount = 1, iconFileID = 236994, hyperlink = "|cff1eff00|Hitem:248682::::::::20:::::|h[Waylaid Crate: Apprentice Herbs]|h|r" }
		elseif idx <= 75 then
			local fakeID = 50000 + idx
			bagData[b][s] = { itemID = fakeID, stackCount = 5, iconFileID = 134400, hyperlink = string.format("|cffffffff|Hitem:%d::::::::20:::::|h[Adventurer Bag Item %d]|h|r", fakeID, idx) }
		end
	end
end

_G.C_Container = {
	GetContainerNumSlots = function(b) return (b >= 0 and b <= 4) and 20 or 0 end,
	GetContainerItemInfo = function(b, s)
		counters.getBagSlot = counters.getBagSlot + 1
		return bagData[b] and bagData[b][s] or nil
	end,
}

_G.C_TooltipInfo = {
	GetBagItem = function(b, s)
		if b == 0 and s == 1 then
			return {
				lines = {
					{ leftText = "Waylaid Crate: Apprentice Herbs" },
					{ leftText = "Use: Fill the crate with any bundle from the following list:\n- 20 Peacebloom\n- 20 Silverleaf\n- 10 Earthroot" },
				},
			}
		end
		return {
			lines = {
				{ leftText = "Adventurer Bag Item" },
				{ leftText = "Binds when equipped" },
				{ leftText = "+12 Stamina" },
				{ leftText = "Requires Level 45" },
				{ leftText = "Sell Price: 45s 20c" },
			},
		}
	end,
	GetItemByID = function()
		counters.tooltipGetItemByID = counters.tooltipGetItemByID + 1
		return { lines = { { leftText = "Recipe" }, { leftText = "Requires Skill 150" } } }
	end,
}

_G.TSM_APPHELPER_LOAD_DATA = function() end
_G.TradeSkillMasterDB = { ["g@ @coreOptions"] = { auctionDBAltRealm = "PvP-Alliance" } }

-- Parse .toc & load MerchantMaster
local tocFh = assert(io.open(addonDir .. "MerchantMaster.toc", "r"))
local tocFiles = {}
for line in tocFh:lines() do
	local clean = line:gsub("\r", ""):match("^%s*([^#%s].-)%s*$")
	if clean and clean ~= "" then tocFiles[#tocFiles + 1] = clean end
end
tocFh:close()

local ns = {}
local mailboxTakeItem,mailboxTakeMoney,mailboxAutoLoot
_G.TakeInboxItem=function(...) if mailboxTakeItem then return mailboxTakeItem(...) end end
_G.TakeInboxMoney=function(...) if mailboxTakeMoney then return mailboxTakeMoney(...) end end
_G.AutoLootMailItem=function(...) if mailboxAutoLoot then return mailboxAutoLoot(...) end end
local fixture = dofile(((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "fixture_toc.lua")
local analytics = fixture.Load(addonDir, "MerchantMaster", ns)
assert(analytics == _G.MerchantMasterAnalytics, "unified Analytics namespace")

-- Optional Blizzard Snapshot companion payload; fall back to synthetic Live AH prices standalone
local snapNS = {}
local snapLoader = loadfile(snapshotsDir .. "MerchantMaster_Snapshots.lua")
local snapData = loadfile(snapshotsDir .. "SnapshotData.lua")
if snapLoader and snapData then
	snapLoader("MerchantMaster_Snapshots", snapNS)
	snapData("MerchantMaster_Snapshots", snapNS)
end
_G.MerchantMasterDB = _G.MerchantMasterDB or {}
local snapMeta = ns.Pricing and ns.Pricing.GetSnapshotMeta and ns.Pricing.GetSnapshotMeta("Normal-Horde")
if snapMeta and snapMeta.updatedAt and snapMeta.updatedAt + 3600 > wallEpoch then
	wallEpoch = snapMeta.updatedAt + 3600
elseif not (ns.HasSnapshots and ns.HasSnapshots()) then
	_G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
	local nh = { _scannedAt = wallEpoch - 120 }
	for id in pairs(ns.ALL_CATALOG_IDS or {}) do
		nh[id] = { price = math.max(50, ((ns.VENDOR_SELL and ns.VENDOR_SELL[id]) or 100) * 3), qty = 25, at = wallEpoch - 120 }
	end
	_G.MerchantMasterDB.ahPrices["Normal-Horde"] = nh
end

-- Locate MerchantMaster eventFrame and wrap app.refresh to count calls
local eventFrame
for _, f in ipairs(createdFrames) do
	if f._events and f._events.ADDON_LOADED and f._scripts.OnEvent then
		eventFrame = f
		break
	end
end

_G.MerchantMasterAPI.RegisterRefreshListener(function()
	counters.appRefresh = counters.appRefresh + 1
end)

-- Boot addon & step past login timers (0 -> 6s with panel closed)
eventFrame._scripts.OnEvent(eventFrame, "ADDON_LOADED", "MerchantMaster")
eventFrame._scripts.OnEvent(eventFrame, "PLAYER_LOGIN")
stepTimersTo(1006.0)
pendingServerItemQueue = {}

---------------------------------------------------------------------------------------------------
-- BENCHMARK 1: Open /mm (Dashboard) + stand idle for 5.0 seconds while server streams item info
--              + random nearby player/tooltip GET_ITEM_INFO_RECEIVED events fire!
---------------------------------------------------------------------------------------------------
resetCounters()
local t0 = os.clock()
_G.MerchantMasterAPI.TogglePanel() -- user types /mm
local tOpen = os.clock() - t0
local openRefreshes = counters.uiRefresh
local openTSM = counters.tsmCustomPrice
local openSetBag = counters.setBagItem
local openReqLoad = counters.requestLoadItem
local openGameRule = counters.detectGameRule

-- Simulate 5.0 seconds (100 ticks of 50ms = 20 FPS/server ticks):
-- Server streams back up to 2 queued items per 50ms (40 items/sec) + 1 unrelated world item per 100ms
local tIdle0 = os.clock()
for step = 1, 100 do
	local nextTime = 1006.0 + step * 0.05
	for _ = 1, 2 do
		local loadedID = table.remove(pendingServerItemQueue, 1)
		if loadedID then
			clientItemCache[loadedID] = { name = ns.ITEM_NAMES_BY_ID[loadedID] or ("Item " .. loadedID) }
			if eventFrame._events.GET_ITEM_INFO_RECEIVED then
				eventFrame._scripts.OnEvent(eventFrame, "GET_ITEM_INFO_RECEIVED", loadedID, true)
			end
		end
	end
	if step % 2 == 0 and eventFrame._events.GET_ITEM_INFO_RECEIVED then
		-- Unrelated world item loaded by another player's gear / nameplate / tooltip
		eventFrame._scripts.OnEvent(eventFrame, "GET_ITEM_INFO_RECEIVED", 990000 + step, true)
	end
	stepTimersTo(nextTime)
end
local tIdle5s = os.clock() - tIdle0
local total5s = os.clock() - t0

local idleRefreshes = counters.uiRefresh - openRefreshes
local totalRefreshes5s = counters.uiRefresh
local totalTSM5s = counters.tsmCustomPrice
local totalSetBag5s = counters.setBagItem
local totalGameRule5s = counters.detectGameRule
local totalRecipeInfo5s = counters.getRecipeInfo
local totalTooltipItem5s = counters.tooltipGetItemByID

---------------------------------------------------------------------------------------------------
-- BENCHMARK 2: Tab-Switch Tour Across All Major Views
---------------------------------------------------------------------------------------------------
resetCounters()
local tabs = { "profit_spread", "outliers", "recipes", "crates", "writs", "rep", "calc_favor", "calc_rep", "prof_path", "prof_shop", "prof_browse", "an_overview", "bags", "armory", "dashboard" }
local tTabs0 = os.clock()
for _, tb in ipairs(tabs) do
	_G.MerchantMasterAPI.SetTab(tb)
end
local tTabs = os.clock() - tTabs0

print(string.format("OPEN_MS=%.2f | OPEN_REFRESHES=%d | OPEN_TSM=%d | OPEN_SETBAG=%d | OPEN_REQLOAD=%d | OPEN_GAMERULE=%d",
	tOpen * 1000, openRefreshes, openTSM, openSetBag, openReqLoad, openGameRule))
print(string.format("IDLE_5S_MS=%.2f | IDLE_REFRESHES=%d | TOTAL_5S_MS=%.2f | TOTAL_5S_REFRESHES=%d | TOTAL_5S_TSM=%d | TOTAL_5S_SETBAG=%d | TOTAL_5S_GAMERULE=%d | TOTAL_5S_RECINFO=%d | TOTAL_5S_TTITEM=%d",
	tIdle5s * 1000, idleRefreshes, total5s * 1000, totalRefreshes5s, totalTSM5s, totalSetBag5s, totalGameRule5s, totalRecipeInfo5s, totalTooltipItem5s))
print(string.format("TAB_TOUR_14_MS=%.2f | TAB_TOUR_TABS=%d | TAB_TOUR_REFRESHES=%d | TAB_TOUR_TSM=%d | TAB_TOUR_SETBAG=%d",
	tTabs * 1000, #tabs, counters.uiRefresh, counters.tsmCustomPrice, counters.setBagItem))

assert(idleRefreshes == 0, "Dashboard idle 5s item-info stream must trigger 0 full UI refreshes, got " .. tostring(idleRefreshes))
assert((tIdle5s * 1000) < 600, string.format("Dashboard idle 5s CPU burn must stay under 600ms (got %.2fms)", tIdle5s * 1000))

-- Regression checks: item-info selective cache eviction, SPELL_UPDATE_COOLDOWN throttle,
-- background slice delay/combat deferral, and non-matching tab reconcile guard.
do
	local appRef = ns.app
	-- 1. SPELL_UPDATE_COOLDOWN skipped on Dashboard, flushed on switch to Recipes, throttled <=1/2.0s
	local cdScans = 0
	local origScanCD = appRef.scanPlayerCooldowns
	appRef.scanPlayerCooldowns = function() cdScans = cdScans + 1 end
	appRef._lastCooldownScanAt = -999
	appRef._cooldownsDirty = nil
	_G.MerchantMasterAPI.SetTab("dashboard")
	stepTimersTo(simNow + 0.5)
	cdScans = 0
	for _ = 1, 5 do
		eventFrame._scripts.OnEvent(eventFrame, "SPELL_UPDATE_COOLDOWN")
		stepTimersTo(simNow + 0.3)
	end
	assert(cdScans == 0 and appRef._cooldownsDirty == true,
		"SPELL_UPDATE_COOLDOWN on Dashboard must skip scans and mark _cooldownsDirty (got " .. tostring(cdScans) .. ")")
	_G.MerchantMasterAPI.SetTab("recipes")
	assert(cdScans == 1 and not appRef._cooldownsDirty,
		"Switching to Recipes flushes dirty cooldown scan once (got " .. tostring(cdScans) .. ")")
	-- Storm within 2.0s window on Recipes -> 0 extra scans inside window, then trailing 2.0s flush fires automatically once
	for _ = 1, 4 do
		stepTimersTo(simNow + 0.3)
		eventFrame._scripts.OnEvent(eventFrame, "SPELL_UPDATE_COOLDOWN")
	end
	stepTimersTo(simNow + 0.3)
	assert(cdScans == 1 and appRef._cooldownsDirty == true and appRef._cooldownFlushPending == true,
		"SPELL_UPDATE_COOLDOWN storm within 2.0s on Recipes stays throttled with one trailing flush pending (got " .. tostring(cdScans) .. ")")
	stepTimersTo(simNow + 2.1)
	assert(cdScans == 2 and not appRef._cooldownsDirty and not appRef._cooldownFlushPending,
		"Trailing 2.0s coalesced cooldown flush fires once automatically without needing another event (got " .. tostring(cdScans) .. ")")
	eventFrame._scripts.OnEvent(eventFrame, "SPELL_UPDATE_COOLDOWN")
	stepTimersTo(simNow + 0.3)
	assert(cdScans == 2, "Event inside new 2.0s window after trailing flush remains throttled (got " .. tostring(cdScans) .. ")")
	stepTimersTo(simNow + 2.5)
	assert(cdScans == 3, "Second trailing flush fires once after 2.0s (got " .. tostring(cdScans) .. ")")

	-- 1b. Newly ignored tabs (all_items, calc_favor, rep, crates, writs, forged, deep_analysis) skip cooldown scans
	for _, ignTab in ipairs({ "all_items", "calc_favor", "rep", "crates", "writs", "forged", "deep_analysis" }) do
		_G.MerchantMasterAPI.SetTab(ignTab)
		stepTimersTo(simNow + 2.5)
		local beforeIgn = cdScans
		appRef._cooldownsDirty = nil
		eventFrame._scripts.OnEvent(eventFrame, "SPELL_UPDATE_COOLDOWN")
		stepTimersTo(simNow + 0.5)
		assert(cdScans == beforeIgn and appRef._cooldownsDirty == true,
			"SPELL_UPDATE_COOLDOWN on ignored tab " .. ignTab .. " must skip scan and mark _cooldownsDirty")
	end

	-- 1c. SPELL_UPDATE_COOLDOWN while minimized -> app.setMinimized(false) flushes _cooldownsDirty cleanly without double-refresh
	_G.MerchantMasterAPI.SetTab("recipes")
	stepTimersTo(simNow + 2.5)
	appRef.setMinimized(true)
	appRef._cooldownsDirty = nil
	local beforeMinCD = cdScans
	eventFrame._scripts.OnEvent(eventFrame, "SPELL_UPDATE_COOLDOWN")
	stepTimersTo(simNow + 0.5)
	assert(cdScans == beforeMinCD and appRef._cooldownsDirty == true,
		"SPELL_UPDATE_COOLDOWN while minimized marks _cooldownsDirty without scanning")
	local unminRefreshes = 0
	local origUnminRefresh = appRef.refresh
	appRef.refresh = function(...)
		unminRefreshes = unminRefreshes + 1
		return origUnminRefresh(...)
	end
	appRef.setMinimized(false)
	appRef.refresh = origUnminRefresh
	assert(cdScans == beforeMinCD + 1 and not appRef._cooldownsDirty and unminRefreshes == 1,
		"Un-minimizing onto recipes flushes _cooldownsDirty once before a single app.refresh() (scans=" .. tostring(cdScans - beforeMinCD) .. ", refreshes=" .. tostring(unminRefreshes) .. ")")

	-- 1d. GetTime == nil (or frozen 0) must not lock _lastCooldownScanAt at 0 forever
	local origGetTimeCD = _G.GetTime
	_G.GetTime = nil
	appRef._lastCooldownScanAt = nil
	appRef._cooldownsDirty = nil
	local beforeNilTime = cdScans
	eventFrame._scripts.OnEvent(eventFrame, "SPELL_UPDATE_COOLDOWN")
	stepTimersTo(simNow + 0.3)
	eventFrame._scripts.OnEvent(eventFrame, "SPELL_UPDATE_COOLDOWN")
	stepTimersTo(simNow + 0.3)
	_G.GetTime = origGetTimeCD
	assert(cdScans == beforeNilTime + 2 and appRef._lastCooldownScanAt == nil,
		"GetTime == nil must not lock _lastCooldownScanAt at 0 forever (scans=" .. tostring(cdScans - beforeNilTime) .. ")")
	appRef.scanPlayerCooldowns = origScanCD

	-- 2a. GET_ITEM_INFO_RECEIVED on watchlist and stock_portfolio: 0 full app.refresh() calls, 0 StockPortfolioModel wipes,
	--     and selective itemNames[id] eviction still works on ignored tabs.
	for _, quietTab in ipairs({ "watchlist", "stock_portfolio", "dashboard" }) do
		_G.MerchantMasterAPI.SetTab(quietTab)
		stepTimersTo(simNow + 0.5)
		local bankQ = appRef.getUIPriceBank()
		bankQ.itemNames[888010] = "Keep Quiet Name"
		bankQ.itemNames[888011] = "Stale Quiet Name"
		local quietRefreshes = 0
		local origQuietRefresh = appRef.refresh
		appRef.refresh = function(...)
			quietRefreshes = quietRefreshes + 1
			return origQuietRefresh(...)
		end
		local spInvCalls = 0
		local origSpInv = appRef.stockPortfolioProvider and appRef.stockPortfolioProvider.Invalidate
		if appRef.stockPortfolioProvider then
			appRef.stockPortfolioProvider.Invalidate = function(...)
				spInvCalls = spInvCalls + 1
				if origSpInv then return origSpInv(...) end
			end
		end
		ns.pendingItemLoads = ns.pendingItemLoads or {}
		ns.pendingItemLoads[888011] = true
		clientItemCache[888011] = { name = "Fresh Quiet Name" }
		eventFrame._scripts.OnEvent(eventFrame, "GET_ITEM_INFO_RECEIVED", 888011, true)
		stepTimersTo(simNow + 3.0)
		appRef.refresh = origQuietRefresh
		if appRef.stockPortfolioProvider then
			appRef.stockPortfolioProvider.Invalidate = origSpInv
		end
		assert(quietRefreshes == 0, "GET_ITEM_INFO_RECEIVED on " .. quietTab .. " must trigger 0 app.refresh() calls (got " .. tostring(quietRefreshes) .. ")")
		assert(spInvCalls == 0, "GET_ITEM_INFO_RECEIVED on " .. quietTab .. " must trigger 0 StockPortfolioModel wipes (got " .. tostring(spInvCalls) .. ")")
		assert(bankQ.itemNames[888011] == nil and bankQ.itemNames[888010] == "Keep Quiet Name",
			"GET_ITEM_INFO_RECEIVED on " .. quietTab .. " must selectively evict only loaded itemNames[id]")
	end

	-- 2b. Plain GET_ITEM_INFO_RECEIVED on crafting tab (profit_spread) never wipes unrelated itemNames, vendorSell, or MP solve cache
	_G.MerchantMasterAPI.SetTab("profit_spread")
	stepTimersTo(simNow + 0.5)
	local bankCheck = appRef.getUIPriceBank()
	bankCheck.itemNames[888001] = "Keep Me Name"
	bankCheck.itemNames[888002] = "Stale Target Name"
	bankCheck.vendorSell[888001] = 1234
	local solveInvCalls = 0
	local origInvSolve = ns.MP and ns.MP.InvalidateSolveCache
	if ns.MP then
		ns.MP.InvalidateSolveCache = function()
			solveInvCalls = solveInvCalls + 1
			if origInvSolve then return origInvSolve() end
		end
	end
	ns.pendingItemLoads = ns.pendingItemLoads or {}
	ns.pendingItemLoads[888002] = true
	clientItemCache[888002] = { name = "Fresh Target Name" }
	eventFrame._scripts.OnEvent(eventFrame, "GET_ITEM_INFO_RECEIVED", 888002, true)
	stepTimersTo(simNow + 3.0)
	assert(bankCheck.itemNames[888001] == "Keep Me Name", "Plain item-info arrival must not wipe unrelated itemNames")
	assert(bankCheck.vendorSell[888001] == 1234, "Plain item-info arrival must not wipe vendorSell cache")
	assert(solveInvCalls == 0, "Plain item-info arrival must not invalidate MP solve cache (got " .. tostring(solveInvCalls) .. ")")
	if ns.MP then ns.MP.InvalidateSolveCache = origInvSolve end

	-- 3. SuperListModel background slice yields 0.05s and 0.5s in combat
	local bgDelays = {}
	local origAfterBg = C_Timer.After
	local origCombatBg = _G.InCombatLockdown
	local inCombatFlag = false
	_G.InCombatLockdown = function() return inCombatFlag end
	C_Timer.After = function(d, fn)
		bgDelays[#bgDelays + 1] = { d = d, fn = fn }
	end
	local cancelBg = ns.SuperListModel.Start({ dataset = "bg_pace_test", background = true })
	assert(#bgDelays == 1 and bgDelays[1].d == 0.05,
		"Background SuperListModel.Start initial yield must be 0.05s, got " .. tostring(bgDelays[1] and bgDelays[1].d))
	inCombatFlag = true
	simNow = simNow + 1.0
	local firstCb = table.remove(bgDelays, 1)
	firstCb.fn()
	assert(#bgDelays == 1 and bgDelays[1].d == 0.5,
		"Background SuperListModel step in combat must defer by 0.5s, got " .. tostring(bgDelays[1] and bgDelays[1].d))
	cancelBg()
	_G.InCombatLockdown = origCombatBg
	C_Timer.After = origAfterBg
	_G.MerchantMasterAPI.SetTab("dashboard")
	stepTimersTo(simNow + 0.5)
end


-- Slice A: exercise the real host and Accounting dispatch together.
local app=ns.app
local function fireAll(event,...)
    for _,frame in ipairs(createdFrames) do
        if frame._events and frame._events[event] and frame._scripts.OnEvent then frame._scripts.OnEvent(frame,event,...) end
    end
end
analytics.Capture.OnEvent(nil,"ADDON_LOADED","MerchantMaster")
analytics.Capture.OnEvent(nil,"PLAYER_LOGIN")
stepTimersTo(simNow+10)
local fullScans,commits,ownershipChanges,valuations=0,0,0,0
local originalScan=analytics.Capture.ScanMailboxSnapshot
analytics.Capture.ScanMailboxSnapshot=function(...) fullScans=fullScans+1; return originalScan(...) end
local originalCommit=app.CommitMailboxSnapshot
app.CommitMailboxSnapshot=function(...) commits=commits+1; return originalCommit(...) end
local originalInvalidate=app.invalidateRecipeStats
app.invalidateRecipeStats=function(reason,...) if reason=="ownership" then ownershipChanges=ownershipChanges+1 end; return originalInvalidate(reason,...) end
local originalValue=analytics.Capture.ValueWealthItem
analytics.Capture.ValueWealthItem=function(...) valuations=valuations+1; return originalValue(...) end
local quantity,mailReady=3,true
local attachments=0
_G.GetInboxNumItems=function() return 1,1 end
_G.GetInboxHeaderInfo=function() if mailReady then return 1,1,"Synthetic","Synthetic parcel",0,0,30,quantity>0 and 1 or 0,false,false end end
_G.GetInboxInvoiceInfo=function() end
_G.ATTACHMENTS_MAX_RECEIVE=12
_G.GetInboxItem=function(_,slot) attachments=attachments+1; if slot==1 and quantity>0 then return "Perf Parcel",900001,nil,quantity end end
_G.GetInboxItemLink=function(_,slot) if slot==1 and quantity>0 then return "item:900001" end end
mailboxTakeItem=function() quantity=math.max(0,quantity-1) end
mailboxTakeMoney=function() end
mailboxAutoLoot=function() quantity=0 end
analytics.Capture.InstallHooks()
local mailboxStart=os.clock()
fireAll("MAIL_SHOW")
for i=1,100 do fireAll("MAIL_INBOX_UPDATE") end
stepTimersTo(simNow+0.99)
assert(fullScans==0,"open scan must coalesce for a full second")
stepTimersTo(simNow+0.02)
assert(fullScans==1 and commits==1,"one shared open snapshot")
assert(app.char.mail["Perf Parcel"]==3,"host consumes shared named totals")
assert(analytics.Inventory.GetItemBreakdown(900001).mail==3,"inventory consumes shared ID totals")
local ownershipAfterOpen=ownershipChanges
stepTimersTo(simNow+5)
local beforeIdleAttachments,beforeIdleValues=attachments,valuations
for i=1,1200 do fireAll("MAIL_INBOX_UPDATE"); stepTimersTo(simNow+0.05) end
assert(fullScans==1 and attachments==beforeIdleAttachments,"idle inbox storm never scans attachments")
assert(ownershipChanges==ownershipAfterOpen and valuations==beforeIdleValues,"idle inbox storms never invalidate ownership or value wealth")
local idleAttachmentReads,idleValuations=attachments-beforeIdleAttachments,valuations-beforeIdleValues
_G.TakeInboxItem(1,1); _G.TakeInboxItem(1,1); _G.TakeInboxMoney(1)
fireAll("MAIL_INBOX_UPDATE")
fireAll("CLOSE_INBOX_ITEM",1,1)
stepTimersTo(simNow+1.1)
assert(fullScans==2 and commits==2 and app.char.mail["Perf Parcel"]==1,"take actions share one reconciliation")
local ownershipAfterTake=ownershipChanges
_G.TakeInboxMoney(1); fireAll("MAIL_INBOX_UPDATE"); fireAll("CLOSE_INBOX_ITEM",1)
stepTimersTo(simNow+1.1)
assert(fullScans==3 and ownershipChanges==ownershipAfterTake,"failed/no-op retrieval preserves ownership version")
_G.AutoLootMailItem(1); fireAll("MAIL_CLOSED")
stepTimersTo(simNow+2)
assert(fullScans==3 and app.char.mail["Perf Parcel"]==1,"close cancels pending action and retains accepted snapshot")
mailReady=false; fireAll("MAIL_SHOW"); stepTimersTo(simNow+1.1)
assert(fullScans==4 and commits==3 and app.char.mail["Perf Parcel"]==1,"unreadable open preserves valid quantities")
mailReady=true; stepTimersTo(simNow+1.1)
assert(fullScans==5 and commits==4 and not app.char.mail["Perf Parcel"],"bounded readiness retry accepts settled inbox")
fireAll("MAIL_CLOSED")
stepTimersTo(simNow+5)
print(string.format("MEASURE MAILBOX_STORM_MS=%.3f SCANS=%d COMMITS=%d IDLE_ATTACHMENT_READS=%d IDLE_VALUATIONS=%d",(os.clock()-mailboxStart)*1000,fullScans,commits,idleAttachmentReads,idleValuations))

-- Frame registration order cannot introduce an independent Accounting open scan.
local scansBeforeReverse=fullScans
analytics.Capture.OnEvent(nil,"MAIL_SHOW")
eventFrame._scripts.OnEvent(eventFrame,"MAIL_SHOW")
assert(fullScans==scansBeforeReverse,"Accounting-first MAIL_SHOW still defers to the shared coordinator")
stepTimersTo(simNow+1.1)
assert(fullScans==scansBeforeReverse+1,"reversed event order produces exactly one open scan")
fireAll("MAIL_CLOSED")

-- Time alone must preserve the UI bank; freshness and explicit dependencies still expire it.
local bank=app.getUIPriceBank()
stepTimersTo(simNow+65)
assert(app.getUIPriceBank()==bank,"elapsed idle time does not discard the UI price bank")
ns.InvalidatePriceCache(); assert(app.getUIPriceBank()~=bank,"accepted price epoch expires bank")
local econ=ns.CurrentEconomyInfo().effectiveKey
MerchantMasterDB.ahPrices=MerchantMasterDB.ahPrices or {}; MerchantMasterDB.ahPrices[econ]=MerchantMasterDB.ahPrices[econ] or {}
MerchantMasterDB.ahPrices[econ][900002]={price=100,qty=1,at=time()-1800,absent=false}
ns.InvalidatePriceCache(); bank=app.getUIPriceBank()
stepTimersTo(simNow+2)
assert(app.getUIPriceBank()==bank,"Standalone mode does not spuriously expire UI price bank on legacy 30m boundary")

-- Warm the real accounting model with synthetic history, then use the host's item hook.
local char=app.charKey
for i=1,600 do analytics.Store.Append({char=char,type="AH_SELL",itemID=900000+i%8,qty=1,total=95,unit=100,time=time(),extra={gross=100,fee=5}}) end
stepTimersTo(simNow+2)
local traversals,inventoryReads=0,0
local iter=analytics.Store.IterDays
analytics.Store.IterDays=function(...) traversals=traversals+1; return iter(...) end
local breakdown=analytics.Inventory.GetItemBreakdown
analytics.Inventory.GetItemBreakdown=function(...) inventoryReads=inventoryReads+1; return breakdown(...) end
local merchantReads=0
_G.GetMerchantNumItems=function() merchantReads=merchantReads+1; return 8 end
_G.GetMerchantItemLink=function(slot) merchantReads=merchantReads+1; return "item:"..(900000+slot-1) end
analytics.Tooltips.Invalidate()
local preloadStart=os.clock()
local preloadMaxCallback=0
local oldAfter=C_Timer.After
C_Timer.After=function(delay,fn)
    oldAfter(delay,function() local started=os.clock(); fn(); preloadMaxCallback=math.max(preloadMaxCallback,(os.clock()-started)*1000) end)
end
fireAll("MERCHANT_SHOW"); stepTimersTo(simNow+3)
local preloadMS=(os.clock()-preloadStart)*1000
C_Timer.After=oldAfter
assert(traversals==2,"merchant preload builds all-time/recent indexes once each")
local builds,reads,merchantBefore=traversals,inventoryReads,merchantReads
local hoverID=900001
GameTooltip.GetItem=function() return "Perf Item","item:"..hoverID end
GameTooltip.GetTooltipData=function() return {itemID=hoverID,stackCount=1} end
local tooltipOwner={}
GameTooltip.GetOwner=function() return tooltipOwner end
local hook=assert(GameTooltip._scripts.OnTooltipSetItem,"host tooltip hook")
local function clearTooltip()
    GameTooltip:ClearLines()
    if GameTooltip._scripts.OnTooltipCleared then GameTooltip._scripts.OnTooltipCleared(GameTooltip) end
end
local hoverStart=os.clock()
for i=1,1000 do
    hoverID=900000+i%8; clearTooltip(); hook(GameTooltip)
    assert(table.concat(GameTooltip._lines," "):find("MerchantMaster Accounting",1,true),"primed host hover renders Accounting")
end
local hoverMS=(os.clock()-hoverStart)*1000
assert(traversals==builds and inventoryReads==reads and merchantReads==merchantBefore,"warm host/vendor/spread tooltip performs no history, inventory, or shop enumeration")
local hotTraversals,hotInventoryReads,hotMerchantReads=traversals-builds,inventoryReads-reads,merchantReads-merchantBefore
-- A cleared or repurposed tooltip must not receive an old deferred result.
analytics.Tooltips.Invalidate(); hoverID=910001; clearTooltip(); hook(GameTooltip)
assert(#GameTooltip._lines==0,"cold host hover queues work")
hoverID=910002; tooltipOwner={}; clearTooltip(); stepTimersTo(simNow+3)
assert(#GameTooltip._lines==0,"delayed tooltip cannot append to a different item/owner")
print(string.format("MEASURE PRELOAD_MS=%.3f PRELOAD_MAX_CALLBACK_MS=%.3f HOVER_1000_MS=%.3f HOT_LEDGER_TRAVERSALS=%d HOT_INVENTORY_READS=%d HOT_MERCHANT_READS=%d",preloadMS,preloadMaxCallback,hoverMS,hotTraversals,hotInventoryReads,hotMerchantReads))
print("PASS: Slice A real host mailbox, preload, hover and price-cache performance contracts")

-- Open-window passive event lag-spike guards (v3.7.2): Goblin Finance, Stock Book, and Darkmoon Tickets
do
	local gfInvalCalls, sbInvalCalls = 0, 0
	local origGFTopInv = ns.GoblinFinanceTop20 and ns.GoblinFinanceTop20.Invalidate
	local origSBInv = ns.StockBookModel and ns.StockBookModel.Invalidate
	if ns.GoblinFinanceTop20 then
		ns.GoblinFinanceTop20.Invalidate = function(...)
			gfInvalCalls = gfInvalCalls + 1
			if origGFTopInv then return origGFTopInv(...) end
		end
	end
	if ns.StockBookModel then
		ns.StockBookModel.Invalidate = function(...)
			sbInvalCalls = sbInvalCalls + 1
			if origSBInv then return origSBInv(...) end
		end
	end

	local origRefreshHost = app.refresh
	local hostRefreshCount = 0
	app.refresh = function(...)
		hostRefreshCount = hostRefreshCount + 1
		return origRefreshHost(...)
	end

	app.panel:Show()
	app.setTab("goblin_finance")
	stepTimersTo(simNow + 1)
	hostRefreshCount, gfInvalCalls, sbInvalCalls = 0, 0, 0
	fireAll("CURRENCY_DISPLAY_UPDATE")
	fireAll("SPELL_UPDATE_COOLDOWN")
	fireAll("BAG_UPDATE_DELAYED")
	app.invalidateRecipeStats("items", { [13468] = true })
	stepTimersTo(simNow + 3)
	assert(hostRefreshCount == 0 and gfInvalCalls == 0 and sbInvalCalls == 0,
		string.format("goblin_finance open ignores passive currency/cooldown/bag/item events (ref=%d gf=%d sb=%d)",
			hostRefreshCount, gfInvalCalls, sbInvalCalls))

	app.setTab("stock_book")
	stepTimersTo(simNow + 1)
	hostRefreshCount, sbInvalCalls = 0, 0
	app.invalidateRecipeStats("items", { [13468] = true })
	fireAll("CURRENCY_DISPLAY_UPDATE")
	fireAll("SPELL_UPDATE_COOLDOWN")
	stepTimersTo(simNow + 3)
	assert(hostRefreshCount == 0 and sbInvalCalls == 0,
		string.format("stock_book open ignores item/currency/cooldown events (ref=%d sb=%d)",
			hostRefreshCount, sbInvalCalls))

	app.setTab("darkmoon")
	stepTimersTo(simNow + 1)
	hostRefreshCount = 0
	fireAll("CURRENCY_DISPLAY_UPDATE")
	fireAll("SPELL_UPDATE_COOLDOWN")
	stepTimersTo(simNow + 3)
	assert(hostRefreshCount == 0,
		"darkmoon open ignores passive currency/cooldown events, got ref=" .. tostring(hostRefreshCount))

	app.refresh = origRefreshHost
	if ns.GoblinFinanceTop20 then ns.GoblinFinanceTop20.Invalidate = origGFTopInv end
	if ns.StockBookModel then ns.StockBookModel.Invalidate = origSBInv end
	app.panel:Hide()
	stepTimersTo(simNow + 0.5)
	print("PASS: Open-window passive event lag-spike guards (goblin_finance / stock_book / darkmoon)")
end

-- Crafting batch & MM Sell dirty-on-busy deferral guarantees (v3.7.20)
do
	local origRefreshBusy = app.refresh
	local busyRefreshes = 0
	app.refresh = function(...)
		busyRefreshes = busyRefreshes + 1
		return origRefreshBusy(...)
	end

	app.panel:Show()
	app.setTab("recipes")
	stepTimersTo(simNow + 1.0)
	busyRefreshes = 0

	-- 1. Multi-craft batch with inter-craft gaps (< 2.2s): 0 UI rebuilds during batch, 1 coalesced flush after idle
	for craftStep = 1, 5 do
		eventFrame._scripts.OnEvent(eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-" .. craftStep, 11478)
		bagData[0][2].stackCount = (bagData[0][2].stackCount or 5) + 1
		fireAll("BAG_UPDATE_DELAYED")
		stepTimersTo(simNow + 0.8)
	end
	assert(busyRefreshes == 0,
		"Crafting batch inter-craft gaps must trigger 0 app.refresh() calls while busy (got " .. tostring(busyRefreshes) .. ")")
	stepTimersTo(simNow + 3.5)
	assert(busyRefreshes == 1,
		"Settling after crafting batch must run exactly 1 coalesced app.refresh() (got " .. tostring(busyRefreshes) .. ")")

	-- 2. MM Sell active window on Goblin Finance: 0 synchronous refreshes during click/result window, 1 after settle
	app.setTab("goblin_finance")
	stepTimersTo(simNow + 0.5)
	busyRefreshes = 0
	app.noteAHSellActivity(2.5)
	ns.InvalidateItemPrices({ [13468] = true })
	stepTimersTo(simNow + 0.6)
	assert(busyRefreshes == 0,
		"MM Sell active window must defer goblin_finance rebuilds until settle (got " .. tostring(busyRefreshes) .. ")")
	stepTimersTo(simNow + 3.0)
	assert(busyRefreshes == 1,
		"MM Sell settle window must flush exactly 1 coalesced goblin_finance refresh (got " .. tostring(busyRefreshes) .. ")")

	-- 3. Switching tabs while busy renders new tab immediately once AND cancels stale deferred timer
	app.setTab("profit_spread")
	stepTimersTo(simNow + 0.5)
	busyRefreshes = 0
	app.noteAHSellActivity(2.5)
	app.scheduleRefresh("prices")
	assert(busyRefreshes == 0, "scheduleRefresh('prices') during MM Sell defers instead of firing immediately")
	app.setTab("dashboard")
	assert(busyRefreshes == 1, "Tab switch while busy immediately refreshes destination tab once (got " .. tostring(busyRefreshes) .. ")")
	stepTimersTo(simNow + 4.0)
	assert(busyRefreshes == 1, "Cancelled stale busy timer fires 0 extra refreshes after tab switch (got " .. tostring(busyRefreshes) .. ")")

	app.refresh = origRefreshBusy
	app.panel:Hide()
	stepTimersTo(simNow + 0.5)
	print("PASS: Crafting batch & MM Sell dirty-on-busy deferral contracts")
end

-- Shell-first Frame-0 open/restore hydration & unchanged reopen view-stamp cache contracts
do
	-- 1. Bloomberg: Frame-0 shell returns immediately with 0 sync BuildSnapshot, Frame 1..2 hydrate with 0 app.refresh()
	app.setTab("dashboard")
	if app.setDashboardMode then app.setDashboardMode("bloomberg") end
	app.panel:Hide()
	stepTimersTo(simNow + 0.5)

	local bloomView = app.ui and app.ui.dashBloombergView
	local origBuildSnap = ns.DashboardBloombergModel and ns.DashboardBloombergModel.BuildSnapshot
	local buildSnapCalls = 0
	if ns.DashboardBloombergModel and origBuildSnap then
		ns.DashboardBloombergModel.BuildSnapshot = function(...)
			buildSnapCalls = buildSnapCalls + 1
			return origBuildSnap(...)
		end
	end

	-- Force dirty reopen to exercise Frame-0 shell -> Frame-1 hydration
	if bloomView and bloomView.Invalidate then bloomView:Invalidate(false) end
	local origRefreshHyd = app.refresh
	local hydRefreshes = 0
	app.refresh = function(...)
		hydRefreshes = hydRefreshes + 1
		return origRefreshHyd(...)
	end

	_G.MerchantMasterAPI.TogglePanel()
	assert(hydRefreshes == 1, "Bloomberg dirty reopen runs exactly 1 synchronous app.refresh() on Frame 0 (got " .. tostring(hydRefreshes) .. ")")
	assert(bloomView and bloomView.banner and bloomView.modeSeg and bloomView.bloomBadge,
		"Bloomberg shell chrome (banner, modeSeg, bloomBadge) exists synchronously on Frame 0")
	assert(buildSnapCalls == 0,
		"Bloomberg dirty reopen defers BuildSnapshot off Frame 0 (got " .. tostring(buildSnapCalls) .. ")")

	stepTimersTo(simNow + 0.2)
	assert(buildSnapCalls == 1,
		"Bloomberg queued C_Timer.After(0) hydrates BuildSnapshot once on Frame 1 (got " .. tostring(buildSnapCalls) .. ")")
	assert(hydRefreshes == 1,
		"Bloomberg deferred hydration triggers 0 extra app.refresh() calls (got " .. tostring(hydRefreshes - 1) .. ")")

	-- 2. Unchanged reopen hits version-stamped view cache with 0 BuildSnapshot calls
	buildSnapCalls = 0
	hydRefreshes = 0
	app.panel:Hide()
	_G.MerchantMasterAPI.TogglePanel()
	stepTimersTo(simNow + 0.2)
	assert(hydRefreshes == 1 and app._viewStampCacheHit == true and buildSnapCalls == 0,
		string.format("Unchanged Bloomberg reopen hits view-stamp cache with 0 BuildSnapshot calls (ref=%d hit=%s snap=%d)",
			hydRefreshes, tostring(app._viewStampCacheHit), buildSnapCalls))

	-- 3. Immediate Hide() before Frame 1 cancels pending Bloomberg hydration cleanly
	buildSnapCalls = 0
	app.panel:Hide()
	if bloomView and bloomView.Invalidate then bloomView:Invalidate(false) end
	_G.MerchantMasterAPI.TogglePanel()
	app.panel:Hide()
	stepTimersTo(simNow + 0.5)
	assert(buildSnapCalls == 0,
		"Immediate Hide() before Frame 1 cancels pending Bloomberg hydration cleanly (got " .. tostring(buildSnapCalls) .. ")")

	-- 4. Immediate setMinimized(true) after dirty un-minimize cancels pending Bloomberg hydration cleanly
	_G.MerchantMasterAPI.TogglePanel()
	stepTimersTo(simNow + 0.2)
	app.setMinimized(true)
	if bloomView and bloomView.Invalidate then bloomView:Invalidate(false) end
	buildSnapCalls = 0
	app.setMinimized(false)
	app.setMinimized(true)
	stepTimersTo(simNow + 0.5)
	assert(buildSnapCalls == 0,
		"Immediate setMinimized(true) cancels pending Bloomberg restore hydration cleanly (got " .. tostring(buildSnapCalls) .. ")")
	app.setMinimized(false)
	stepTimersTo(simNow + 0.2)

	if ns.DashboardBloombergModel and origBuildSnap then
		ns.DashboardBloombergModel.BuildSnapshot = origBuildSnap
	end

	-- 5. Brief: Frame-0 shell -> Frame-1 hydration with 0 extra app.refresh() + cancel on Hide()
	if app.setDashboardMode and ns.DashboardBrief then
		app.setDashboardMode("brief")
		stepTimersTo(simNow + 0.2)
		local briefView = app.ui and app.ui.dashBriefView
		local origBriefCompute = ns.DashboardBrief.ComputeAHSalesSummary
		local briefCalls = 0
		ns.DashboardBrief.ComputeAHSalesSummary = function(...)
			briefCalls = briefCalls + 1
			return origBriefCompute(...)
		end
		app.panel:Hide()
		if briefView and briefView.Invalidate then briefView:Invalidate("test") end
		hydRefreshes = 0
		_G.MerchantMasterAPI.TogglePanel()
		assert(hydRefreshes == 1 and briefCalls == 0,
			string.format("Brief dirty reopen pops shell on Frame 0 with 0 sync compute (ref=%d calls=%d)", hydRefreshes, briefCalls))
		stepTimersTo(simNow + 0.2)
		assert(briefCalls == 1 and hydRefreshes == 1,
			string.format("Brief Frame-1 hydration computes once with 0 extra app.refresh() (calls=%d ref=%d)", briefCalls, hydRefreshes))

		-- Immediate Hide cancels Brief hydration
		briefCalls = 0
		app.panel:Hide()
		if briefView and briefView.Invalidate then briefView:Invalidate("test") end
		_G.MerchantMasterAPI.TogglePanel()
		app.panel:Hide()
		stepTimersTo(simNow + 0.5)
		assert(briefCalls == 0, "Immediate Hide() cancels pending Brief hydration cleanly (got " .. tostring(briefCalls) .. ")")

		ns.DashboardBrief.ComputeAHSalesSummary = origBriefCompute
		app.setDashboardMode("bloomberg")
	end

	-- 6. Goblin Finance: Frame-0 shell -> Frame-1 hydration with 0 extra app.refresh() + cancel on Hide()
	_G.MerchantMasterAPI.TogglePanel()
	app.setTab("goblin_finance")
	stepTimersTo(simNow + 0.2)
	local gfView = app.ui and app.ui.goblinFinanceView
	local gfChild = gfView and gfView._views and gfView._views[gfView._activeView or "view1"]
	if gfView and gfChild and type(gfChild.SetData) == "function" then
		local origSetData = gfChild.SetData
		local gfSetDataCalls = 0
		gfChild.SetData = function(...)
			gfSetDataCalls = gfSetDataCalls + 1
			return origSetData(...)
		end
		app.panel:Hide()
		gfView:Invalidate()
		hydRefreshes = 0
		_G.MerchantMasterAPI.TogglePanel()
		assert(hydRefreshes == 1 and gfView._brandBadge and gfView._brandBadge:IsShown() and gfSetDataCalls == 0,
			string.format("GoblinFinance dirty reopen shows header shell on Frame 0 with 0 sync SetData (ref=%d calls=%d)", hydRefreshes, gfSetDataCalls))
		stepTimersTo(simNow + 0.2)
		assert(gfSetDataCalls == 1 and hydRefreshes == 1,
			string.format("GoblinFinance Frame-1 hydration runs SetData once with 0 extra app.refresh() (calls=%d ref=%d)", gfSetDataCalls, hydRefreshes))

		-- Immediate Hide cancels GoblinFinance hydration
		gfSetDataCalls = 0
		app.panel:Hide()
		gfView:Invalidate()
		_G.MerchantMasterAPI.TogglePanel()
		app.panel:Hide()
		stepTimersTo(simNow + 0.5)
		assert(gfSetDataCalls == 0, "Immediate Hide() cancels pending GoblinFinance hydration cleanly (got " .. tostring(gfSetDataCalls) .. ")")

		gfChild.SetData = origSetData
	end

	app.refresh = origRefreshHyd
	app.panel:Hide()
	stepTimersTo(simNow + 0.5)
	print("PASS: Shell-first Frame-0 hydration & version-stamped reopen cache contracts")
end

-- Review #2707 regression contracts (Findings 1, 2, 3):
--   1. _computeViewStamp busts on profSolveRev, Favor currency, _shoppingListRev, orderFlow badge; console_* always refreshes
--   2. Mid-flight filter/sort cancellation on SuperList/recipes triggers NeedsRefresh() and re-filters on reopen
--   3. Realm Market IsDirty() catches hidden dirtySelection/dirtyDeck and refreshes on reopen
do
	-- Finding 1a: Favor / profSolveRev / _shoppingListRev bust _computeViewStamp on reopen
	_G.MerchantMasterAPI.TogglePanel()
	app.setTab("crates")
	stepTimersTo(simNow + 0.5)
	local s0 = app._computeViewStamp("crates")
	app.panel:Hide()
	app.invalidateRecipeStats("skills")
	local sSkill = app._computeViewStamp("crates")
	assert(sSkill ~= s0, "Finding 1: invalidateRecipeStats('skills') / profSolveRev must bust _computeViewStamp")
	_G.MerchantMasterAPI.TogglePanel()
	assert(app._viewStampCacheHit == false, "Finding 1: crates reopen after profSolveRev bump must not stale-hit view cache")

	local origFavorFn = ns.GetFavorBalance
	local fakeFavor = 185
	ns.GetFavorBalance = function() return fakeFavor, 133784 end
	app.refresh()
	app.panel:Hide()
	fakeFavor = 250
	eventFrame._scripts.OnEvent(eventFrame, "CURRENCY_DISPLAY_UPDATE", ns.FAVOR_CURRENCY_ID)
	_G.MerchantMasterAPI.TogglePanel()
	assert(app._viewStampCacheHit == false, "Finding 1: crates reopen after Favor balance change (185 -> 250) must not stale-hit view cache")
	ns.GetFavorBalance = origFavorFn

	app.panel:Hide()
	app._shoppingListRev = (app._shoppingListRev or 0) + 1
	_G.MerchantMasterAPI.TogglePanel()
	assert(app._viewStampCacheHit == false, "Finding 1: reopen after _shoppingListRev bump must not stale-hit view cache")

	-- Finding 1b: console_* diagnostic tabs always stay dirty on reopen
	app.setTab("console_overview")
	stepTimersTo(simNow + 0.2)
	app.panel:Hide()
	assert(app._isActiveTabDirty("console_overview") == true, "Finding 1: console_overview must report dirty for live diagnostics")
	_G.MerchantMasterAPI.TogglePanel()
	assert(app._viewStampCacheHit == false, "Finding 1: console_overview reopen must refresh live diagnostics")

	-- Finding 2: Closing mid-filter on warm recipes must re-filter cleanly on reopen
	app.setTab("recipes")
	stepTimersTo(simNow + 2.0)
	local slp = app.superListProvider
	if slp and slp.HasWarmData and slp.HasWarmData() and slp.GetFilteredRows then
		local fullCount = #(slp.GetFilteredRows() or {})
		assert(fullCount > 20, "Finding 2 precondition: warm recipes catalog populated (" .. tostring(fullCount) .. ")")
		app.ui.searchBox:SetText("elixir")
		app.refresh()
		-- Close immediately BEFORE Frame-1 async present settles
		app.panel:Hide()
		assert(slp.NeedsRefresh and slp.NeedsRefresh() == true,
			"Finding 2: SuperList.NeedsRefresh() must return true after mid-flight filter cancel")
		_G.MerchantMasterAPI.TogglePanel()
		assert(app._viewStampCacheHit == false,
			"Finding 2: Reopening recipes after mid-flight filter cancel must not hit stale view-stamp cache")
		stepTimersTo(simNow + 1.0)
		local filteredCount = #(slp.GetFilteredRows() or {})
		assert(filteredCount < fullCount,
			string.format("Finding 2: Reopened recipes must apply 'elixir' filter (%d < %d)", filteredCount, fullCount))
		app.ui.searchBox:SetText("")
		app.refresh()
		stepTimersTo(simNow + 1.0)
	end

	-- Finding 3: Realm Market IsDirty() triggers refresh on reopen when mutated while hidden
	app.setTab("realm_market")
	stepTimersTo(simNow + 0.5)
	local rmv = app.ui and app.ui.realmMarketView
	if rmv and rmv.IsDirty and rmv.SelectSegment then
		app.panel:Hide()
		rmv:Hide()
		local stRM = rmv.GetState and rmv:GetState() or {}
		local nextSeg = (stRM.segKey == "consumables") and "herbs" or "consumables"
		rmv:SelectSegment(nextSeg)
		assert(rmv:IsDirty() == true and app._isActiveTabDirty("realm_market") == true,
			"Finding 3: hidden RealmMarket SelectSegment must mark rmv:IsDirty() == true")
		local rmRefreshes = 0
		local origRmRef = rmv.Refresh
		rmv.Refresh = function(self, ...)
			rmRefreshes = rmRefreshes + 1
			return origRmRef(self, ...)
		end
		_G.MerchantMasterAPI.TogglePanel()
		rmv.Refresh = origRmRef
		assert(app._viewStampCacheHit == false and rmRefreshes >= 1 and rmv:IsDirty() == false,
			string.format("Finding 3: RealmMarket reopen with dirtySelection must refresh cleanly (hit=%s ref=%d dirty=%s)",
				tostring(app._viewStampCacheHit), rmRefreshes, tostring(rmv:IsDirty())))
	end

	app.setTab("dashboard")
	app.panel:Hide()
	stepTimersTo(simNow + 0.5)
	print("PASS: Review #2707 regression contracts (view-stamp revs, SuperList mid-flight cancel, RealmMarket IsDirty)")
end
