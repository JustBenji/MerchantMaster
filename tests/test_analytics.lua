-- Analytics integration tests; widget mocks follow test_merchantmaster.lua.
-- Offline Lua 5.1 End-to-End Verification Suite for MerchantMaster v2.2.0
local _srcInfo = debug and debug.getinfo(1, "S").source or ""
local testsDir = (_srcInfo:sub(1, 1) == "@" and _srcInfo:sub(2):match("^(.*[/\\])")) or "./"
local addonDir = testsDir .. "../"

local assertions = 0
local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function approxEq(a, b, eps, msg)
	eps = eps or 0.01
	check(type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps,
		string.format("%s (got %s, expected %s)", msg or "approxEq", tostring(a), tostring(b)))
end

---------------------------------------------------------------------------------------------------
-- Minimal WoW 16001 Client API Mock
---------------------------------------------------------------------------------------------------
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
_G.time = function() return 1794360000 end
_G.GetTime = function() return 1000.0 end
_G.GetLocale = function() return "enUS" end
_G.SecondsToTime = function(s) return tostring(s) .. "s" end
_G.IsShiftKeyDown = function() return false end
_G.PlaySound = function() end
_G.SOUNDKIT = { IG_MAINMENU_OPEN = 1, IG_MAINMENU_CLOSE = 2 }
_G.UISpecialFrames = {}
_G.SlashCmdList = {}

_G.hooksecurefunc = function(tblOrName, nameOrFn, maybeFn)
	if type(tblOrName) == "string" then
		local orig = _G[tblOrName]
		local hook = nameOrFn
		_G[tblOrName] = function(...)
			local r1, r2, r3, r4 = nil, nil, nil, nil
			if orig then r1, r2, r3, r4 = orig(...) end
			hook(...)
			return r1, r2, r3, r4
		end
	elseif type(tblOrName) == "table" and type(nameOrFn) == "string" and type(maybeFn) == "function" then
		local orig = tblOrName[nameOrFn]
		tblOrName[nameOrFn] = function(...)
			local r1, r2, r3, r4 = nil, nil, nil, nil
			if orig then r1, r2, r3, r4 = orig(...) end
			maybeFn(...)
			return r1, r2, r3, r4
		end
	end
end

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
	}
	function w:GetName() return self._name end
	function w:GetObjectType() return self._type end
	function w:GetParent() return self._parent end
	function w:SetParent(p) self._parent = p end
	w._regions = {}
	function w:GetRegions() return unpack(self._regions or {}) end
	function w:Show()
		self._shown = true
		if self._scripts.OnShow then self._scripts.OnShow(self) end
	end
	function w:Hide()
		self._shown = false
		if self._scripts.OnHide then self._scripts.OnHide(self) end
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
	function w:GetFont() return self._fontPath or "Fonts\\FRIZQT__.TTF", self._fontSize or 12, self._fontFlags or "" end
	function w:SetFont(fp, fs, ff) self._fontPath, self._fontSize, self._fontFlags = fp, fs, ff or "" end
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
	function w:SetColorTexture(...) self._color = {...} end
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
		local ag = {}
		function ag:CreateAnimation()
			local an = {}
			function an:SetOrder(...) end
			function an:SetDuration(...) end
			function an:SetFromAlpha(...) end
			function an:SetToAlpha(...) end
			function an:SetStartDelay(...) end
			return an
		end
		function ag:SetToFinalAlpha(...) end
		function ag:Play() end
		function ag:Stop() end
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
	function w:CreateLine(n) return makeWidget("Line", n, self) end
	function w:SetThickness(n) self._thickness = n end
	function w:SetStartPoint(...) self._start = {...} end
	function w:SetEndPoint(...) self._end = {...} end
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
			local data = _G.C_TooltipInfo and _G.C_TooltipInfo.GetBagItem and _G.C_TooltipInfo.GetBagItem(bag, slot)
			self._lines = {}
			if data and data.lines then
				for i, ln in ipairs(data.lines) do
					self._lines[i] = ln.leftText or ""
					if self._name then
						local fs = makeWidget("FontString", self._name .. "TextLeft" .. i, self)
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

local createdFrames = {}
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
			self._frames = {}
			if self._view and self._view._initFn then
				local items = dp:GetCollection()
				local limit = math.min(#items, 15)
				for i = 1, limit do
					local rowWidget = makeWidget("Button", nil, self)
					self._view._initFn(rowWidget, items[i])
					self._frames[#self._frames + 1] = rowWidget
				end
				if #items > limit then
					local lastWidget = makeWidget("Button", nil, self)
					self._view._initFn(lastWidget, items[#items])
					self._frames[#self._frames + 1] = lastWidget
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
	function v:SetElementInitializer(frameType, fn) self._initFn = fn end
	function v:SetPadding(...) end
	return v
end

_G.ScrollUtil = {
	InitScrollBoxListWithScrollBar = function(scrollBox, scrollBar, view)
		scrollBox._view = view
		scrollBox._bar = scrollBar
	end,
}

_G.CreateDataProvider = function(list)
	local items = list or {}
	return {
		GetCollection = function() return items end,
		Enumerate = function() return ipairs(items) end,
	}
end

_G.GameTooltip = makeWidget("GameTooltip", "GameTooltip", UIParent)
_G.GameTooltip_Hide = function() GameTooltip:Hide() end

_G.C_Timer = {
	After = function(_, fn) fn() end,
	NewTimer = function(_, _) return { Cancel = function() end } end,
}

_G.Settings = {
	RegisterCanvasLayoutCategory = function(frame, name)
		return { _frame = frame, _name = name, GetID = function() return 99 end }
	end,
	RegisterAddOnCategory = function() end,
	OpenToCategory = function() end,
}

local activeGameRules = { hc = false, rp = false, pvp = false }
local activeFaction = "Horde"
_G.Enum = {
	GameRule = { HardcoreRuleset = 1, RPRuleset = 2, PvPRuleset = 3 },
	AuctionHouseSortOrder = { Price = 0 },
}
_G.C_GameRules = {
	IsGameRuleActive = function(rule)
		if rule == 1 then return activeGameRules.hc end
		if rule == 2 then return activeGameRules.rp end
		if rule == 3 then return activeGameRules.pvp end
		return false
	end,
}
_G.UnitFactionGroup = function() return activeFaction end
_G.GetRealmName = function() return "Forever" end
_G.UnitName = function() return "StandalonePlayer" end
_G.GetCVar = function(k) if k == "Portal" then return "EU" end return "" end

-- Mock professions: Leatherworking 250, Tailoring 225, Herbalism 250
_G.GetProfessions = function() return 1, 2, nil, nil, 3, nil end
_G.GetProfessionInfo = function(idx)
	if idx == 1 then return "Leatherworking", 133611, 250, 300, 0, 0, 165 end
	if idx == 2 then return "Tailoring", 136249, 225, 300, 0, 0, 197 end
	if idx == 3 then return "Herbalism", 136065, 250, 300, 0, 0, 182 end
end

-- Mock Merchant Reputation: Friendly 1,500 / 6,000 -> totalFromNeutral = 4,500
local mockRep = { reaction = 5, currentReactionThreshold = 3000, nextReactionThreshold = 9000, currentStanding = 4500 }
_G.C_Reputation = {
	GetFactionDataByID = function(fid)
		return {
			factionID = fid,
			name = fid == 2586 and "Azeroth Commerce Authority" or "Durotar Supply and Logistics",
			reaction = mockRep.reaction,
			currentReactionThreshold = mockRep.currentReactionThreshold,
			nextReactionThreshold = mockRep.nextReactionThreshold,
			currentStanding = mockRep.currentStanding,
		}
	end,
}
_G.C_CurrencyInfo = {
	GetCurrencyInfo = function(cid)
		if cid == 3402 then return { quantity = 85, iconFileID = 237281 } end
	end,
}

local mockItemBindTypes = {}
local mockVendorSell = {}
_G.C_Item = {
	GetItemInfo = function(id)
		local bt = mockItemBindTypes[id]
		local vs = mockVendorSell[id]
		if bt ~= nil or vs ~= nil then
			return nil, nil, 2, 20, 15, "Armor", "Leather", 1, "", 134400, vs or 1200, 4, 2, bt or 2
		end
		return nil
	end,
	GetItemIconByID = function() return 134400 end,
	RequestLoadItemDataByID = function() end,
}

_G.NUM_BAG_SLOTS = 4
_G.C_Container = {
	GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end,
	GetContainerItemInfo = function(b, s)
		if b == 0 and s == 1 then
			return { itemID = 248682, stackCount = 1, iconFileID = 236994, hyperlink = "|cff1eff00|Hitem:248682::::::::20:::::|h[Waylaid Crate: Apprentice Herbs]|h|r" }
		elseif b == 0 and s == 2 then
			return { itemID = 2447, stackCount = 8, iconFileID = 134187, hyperlink = "|cffffffff|Hitem:2447::::::::20:::::|h[Peacebloom]|h|r" }
		end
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
	end,
}

local mockTSMPrices = {
	dbminbuyout = {},
	dbmarket = {},
	dbnumauctions = {},
	dbregionsoldperday = {},
	dbregionmarketavg = {},
	dbaltminbuyout = {},
	dbaltmarket = {},
	dbaltnumauctions = {},
	vendorbuy = {},
	vendorsell = {},
}

_G.TSM_API = {
	GetCustomPriceValue = function(key, itemStr)
		local id = tonumber(tostring(itemStr):match("i:(%d+)"))
		if not id then return nil end
		if key == "dbregionsoldperday * 1000" then
			local v = mockTSMPrices.dbregionsoldperday[id]
			return v and (v * 1000) or nil
		end
		local tbl = mockTSMPrices[key]
		return tbl and tbl[id] or nil
	end,
}

local tsmAppHelperCalls = 0
_G.TSM_APPHELPER_LOAD_DATA = function() tsmAppHelperCalls = tsmAppHelperCalls + 1 end

_G.WaylaidCratesDB = {
	minimap = { minimapPos = 215 },
	chars = { ["OldChar"] = { bags = { ["Peacebloom"] = 5 } } },
}
_G.TradeSkillMasterDB = {
	["g@ @coreOptions"] = { auctionDBAltRealm = "PvP-Alliance" },
}

-- All capture-facing APIs exist before either TOC is loaded.
local realOS = os
local ciScale = (realOS and realOS.getenv and (realOS.getenv("CI") == "true" or realOS.getenv("GITHUB_ACTIONS") == "true")) and 2.5 or 1.0
local mockNow, mockGetTime = 1794484800, 1000
local timers, timerID = {}, 0
_G.time = function(t) return t and realOS.time(t) or mockNow end
_G.date = realOS.date
_G.GetTime = function() return mockGetTime end
_G.debugprofilestop = function() return realOS.clock() * 1000 end
_G.C_Timer = {
    After = function(sec, fn)
        timerID = timerID + 1
        timers[#timers + 1] = { at = mockGetTime + sec, fn = fn, id = timerID }
    end,
    NewTimer = function(sec, fn)
        local cancelled = false
        C_Timer.After(sec, function() if not cancelled then fn() end end)
        return { Cancel = function() cancelled = true end }
    end,
}
local function advanceTime(seconds)
    local target, steps = mockGetTime + seconds, 0
    while true do
        local nextIndex
        for i, timer in ipairs(timers) do
            if timer.at <= target and (not nextIndex or timer.at < timers[nextIndex].at or
                (timer.at == timers[nextIndex].at and timer.id < timers[nextIndex].id)) then nextIndex = i end
        end
        if not nextIndex then break end
        local timer = table.remove(timers, nextIndex)
        mockNow = mockNow + timer.at - mockGetTime; mockGetTime = timer.at
        timer.fn(); steps = steps + 1
        check(steps < 10000, "timer queue must terminate")
    end
    mockNow = mockNow + target - mockGetTime; mockGetTime = target
end
local function fire(event, ...)
    local frames = {}; for i, f in ipairs(createdFrames) do frames[i] = f end
    for _, f in ipairs(frames) do
        if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
    end
end
local function link(id) return "|cffffffff|Hitem:" .. id .. ":::::::::|h[Item " .. id .. "]|h|r" end
local mockChar, mockMoney, mockFavor = "AnalyticsA", 10000000, 100
local bag, mail, lootSlots, merchant = {}, {}, {}, {}
local mockFishing, mockQuest, mockZone = false, 0, "Test Marsh"
local mockAuctionItem, mockDeposit, mockPrice = 2447, 60, 50
_G.UnitName = function() return mockChar end
_G.UnitGUID = function() return "Player-TEST-0001" end
_G.GetMoney = function() return mockMoney end
_G.GetRealZoneText = function() return mockZone end
_G.GetSubZoneText = function() return "Test Camp" end
_G.C_Map = { GetBestMapForUnit = function() return 1413 end,
    GetMapInfo = function() return { name = mockZone, mapID = 1413 } end,
    GetPlayerMapPosition = function() return { x = 0.5, y = 0.5, GetXY = function() return 0.5, 0.5 end } end }
_G.C_CurrencyInfo.GetCurrencyInfo = function() return { quantity = mockFavor, name = "Merchant Favor", iconFileID = 237281 } end
_G.C_Item.GetItemCount = function(id) return bag[id] or 0 end
_G.GetItemCount = _G.C_Item.GetItemCount
_G.GetItemInfoInstant = function(id)
    id = tonumber(id) or tonumber(tostring(id):match("item:(%d+)"))
    return id, "Trade Goods", "Other", "", 134400, 7, 0
end
_G.C_Item.GetItemInfoInstant = _G.GetItemInfoInstant
local originalItemInfo = C_Item.GetItemInfo
_G.C_Item.GetItemInfo = function(id)
    local known = originalItemInfo(id)
    if known then return originalItemInfo(id) end
    local n = tonumber(id) or tonumber(tostring(id):match("item:(%d+)")) or 0
    return "Item " .. n, link(n), 1, 1, 1, "Trade Goods", "Other", 200, "", 134400, 1, 7, 0, 0
end
_G.GetItemInfo = _G.C_Item.GetItemInfo
_G.C_Container.GetContainerNumSlots = function(b) return b == 0 and 100 or 0 end
local function bagID(slot)
    local ids = {}; for id, qty in pairs(bag) do if qty > 0 then ids[#ids + 1] = id end end; table.sort(ids)
    return ids[slot]
end
_G.C_Container.GetContainerItemInfo = function(b, s)
    local id = b == 0 and bagID(s)
    if id then return { itemID = id, stackCount = bag[id], iconFileID = 134400, hyperlink = link(id), isLocked = false } end
end
_G.C_Container.GetContainerItemID = function(b, s) local info = C_Container.GetContainerItemInfo(b, s); return info and info.itemID end
_G.C_Container.GetContainerItemLink = function(b, s) local id = C_Container.GetContainerItemID(b, s); return id and link(id) end
_G.C_Container.UseContainerItem = function() end
_G.C_Container.PickupContainerItem = function() end
_G.ItemLocation = { CreateFromBagAndSlot = function(_, b, s)
    return { bagID = b, slotIndex = s, GetBagAndSlot = function() return b, s end,
        IsBagAndSlot = function() return true end, IsValid = function() return true end }
end }
_G.C_AuctionHouse = {
    StartCommoditiesPurchase = function() end, ConfirmCommoditiesPurchase = function() end,
    CancelCommoditiesPurchase = function() end, PostCommodity = function() end, ConfirmPostCommodity = function() end,
    PostItem = function() end, PlaceBid = function() end, CancelAuction = function() end,
    CalculateCommodityDeposit = function() return mockDeposit end, CalculateItemDeposit = function() return mockDeposit end,
    GetCommoditySearchResultInfo = function() return { unitPrice = mockPrice, quantity = 1000 } end,
    GetOwnedAuctionInfo = function() return { auctionID = 1, itemKey = { itemID = mockAuctionItem },
        itemID = mockAuctionItem, quantity = 20, buyoutAmount = 2000, unitPrice = 100 } end,
    GetNumOwnedAuctions = function() return 1 end, GetAuctionItemSubClasses = function() return {} end,
    GetAuctionItemInfoByKey = function(key) return { itemID = key.itemID } end,
    IsThrottledMessageSystemReady = function() return true end, RequestOwnedAuctions = function() end,
    GetItemKeyFromItem = function() return { itemID = mockAuctionItem } end,
    GetReplicateItemInfo = function() end, GetNumReplicateItems = function() return 0 end,
}
_G.C_Item.GetItemID = function(location) return location and C_Container.GetContainerItemID(location.bagID, location.slotIndex) or mockAuctionItem end
_G.C_MerchantFrame = { GetBuybackItemInfo = function() end, GetMerchantItemInfo = function(i) return merchant[i] end }
_G.GetMerchantNumItems = function() return #merchant end
_G.GetMerchantItemInfo = function(i)
    local m = merchant[i]; if not m then return end
    return m.name or ("Item " .. m.id), 134400, m.price or 0, m.stack or 1, -1, true, true, m.favor ~= nil
end
_G.GetMerchantItemLink = function(i) return merchant[i] and link(merchant[i].id) end
_G.GetMerchantItemID = function(i) return merchant[i] and merchant[i].id end
_G.GetMerchantItemCostInfo = function(i) return merchant[i] and merchant[i].favor and 1 or 0 end
_G.GetMerchantItemCostItem = function(i)
    return 237281, merchant[i] and merchant[i].favor or 0, "|Hcurrency:3402|h[Merchant Favor]|h|r", "Merchant Favor"
end
_G.BuyMerchantItem = function() end
_G.SellCursorItem = function() end
_G.BuybackItem = function() end
_G.GetInboxNumItems = function() return #mail, #mail end
_G.GetInboxHeaderInfo = function(i)
    local m = mail[i]; if not m then return end
    return 134400, 0, m.sender or "Auction House", m.subject or "Auction successful", m.money or 0,
        0, m.days or 29, m.returned and 1 or 0, false, false, false, true, false
end
_G.GetInboxInvoiceInfo = function(i)
    local m = mail[i]; if not m then return end
    return m.invoice or "seller", m.name or ("Item " .. m.id), "SyntheticBuyer", m.gross or 1000,
        m.gross or 1000, m.deposit or 0, m.fee or 0, 0, 0, 0, m.qty or 20, true
end
_G.GetInboxItem = function(i)
    local m = mail[i]; if m and m.returned then return m.name or ("Item " .. m.id), m.id, 134400, m.qty or 20, 1, false end
end
_G.GetInboxItemLink = function(i) return mail[i] and mail[i].returned and link(mail[i].id) end
local collectedMail=setmetatable({},{__mode="k"})
local function collectMailMoney(i)
    local m=mail[i]
    if m and not collectedMail[m] then mockMoney=mockMoney+(m.money or 0); collectedMail[m]=true end
end
_G.TakeInboxMoney = collectMailMoney
_G.AutoLootMailItem = collectMailMoney
_G.TakeInboxItem = function() end
_G.DeleteInboxItem = function() end
_G.GetNumLootItems = function() return #lootSlots end
_G.IsFishingLoot = function() return mockFishing end
_G.LOOT_SLOT_ITEM, _G.LOOT_SLOT_MONEY, _G.LOOT_SLOT_CURRENCY = 1, 2, 3
_G.GetLootSlotType = function(i) return lootSlots[i].coin and 2 or 1 end
_G.GetLootSlotInfo = function(i)
    local l = lootSlots[i]; return 134400, l.coin and "12 Copper" or ("Item " .. l.id), l.qty or 1, nil, 1, false, false, nil, false
end
_G.GetLootSlotLink = function(i) return lootSlots[i].id and link(lootSlots[i].id) end
_G.GetLootSourceInfo = function() return 1, "Creature-0-0-0-0-12345-00001", 1 end
_G.LootSlot = function() end
_G.GetQuestID = function() return mockQuest end
_G.GetQuestReward = function() end
_G.GetQuestLogRewardMoney = function() return 0 end
_G.GetQuestMoneyToGet = function() return 0 end
_G.C_QuestLog = { GetQuestInfo = function() return "Synthetic Quest" end, IsQuestFlaggedCompleted = function() return false end }
_G.issecretvalue = function() return false end

local analyticsDir = addonDir .. "Analytics/"
local fixture = dofile(testsDir .. "fixture_toc.lua")
local host, analytics = {}, nil
-- Remember original hook targets so a simulated reload can retire old hooks.
local hookTargets, captureFrames = {}, {}
local secureHook = _G.hooksecurefunc
_G.hooksecurefunc = function(target, key, callback)
    local owner, field = type(target) == "string" and _G or target, type(target) == "string" and target or key
    hookTargets[owner] = hookTargets[owner] or {}
    if not hookTargets[owner][field] then hookTargets[owner][field] = owner[field] end
    return secureHook(target, key, callback)
end
-- Unified modules must operate with WoW's os-free sandbox.
_G.os = nil
analytics = fixture.Load(addonDir, "MerchantMaster", host, check)
fire("ADDON_LOADED", "MerchantMaster")
check(host.UseLegacyPriceAddons == nil, "UseLegacyPriceAddons removed in pure standalone mode")
if host.InvalidatePriceCache then host.InvalidatePriceCache() end
check(host.app.charKey == nil, "host character is unavailable before login")
C_AuctionHouse.StartCommoditiesPurchase(2447, 20)
fire("COMMODITY_PRICE_UPDATED", 50, 1000); fire("COMMODITY_PURCHASE_SUCCEEDED", 2447, 20)
check(next(MerchantMasterLedgerDB.days) == nil, "capture before host login is ignored")
fire("PLAYER_LOGIN")
advanceTime(31)
local Store, Model, Capture, UI, Chart = analytics.Store, analytics.Model, analytics.Capture, analytics.UI, analytics.Chart
captureFrames[Capture.frame] = true
check(Store and Model and Capture and UI and Chart, "one TOC booted all modules")
check(UI.Register() or UI.registered, "analytics provider registered")
local function compute(view, opts)
    local f = { char = "all", period = "all", type = "all", zone = "all", knownCostOnly = false }
    for k, v in pairs(opts or {}) do f[k] = v end
    Model.Invalidate(); return Model.Compute(view, f)
end
local function rawRows(kind)
    local result = {}
    Store.IterDays("0000-00-00", "9999-99-99", function(_, rows)
        for _, row in ipairs(rows) do if not kind or row.type == kind then result[#result + 1] = row end end
    end)
    return result
end
local function exactly(kind, expected)
    local rows = rawRows(kind); check(#rows == expected, kind .. " count: got " .. #rows .. ", expected " .. expected); return rows[1]
end
local function itemRow(id, opts)
    for _, r in ipairs(compute("items", opts).rows or {}) do if r.itemID == id then return r end end
    error("missing item performance row " .. tostring(id), 2)
end
local function current() return Store.CurrentCharAndEcon() end
local function append(kind, id, qty, total, extra, at)
    return Store.Append({ type = kind, itemID = id, qty = qty, total = total, unit = qty > 0 and math.abs(total) / qty or 0,
        time = at or mockNow, where = mockZone, extra = extra or {} })
end
local function reloadCapture(login)
    for frame in pairs(captureFrames) do frame._events = {} end
    for owner, fields in pairs(hookTargets) do for field, original in pairs(fields) do owner[field] = original end end
    assert(loadfile(analyticsDir .. "Capture.lua"))("MerchantMaster", host)
    Capture = analytics.Capture; captureFrames[Capture.frame] = true
    Capture.frame._scripts.OnEvent(Capture.frame, "ADDON_LOADED", "MerchantMaster")
    -- These reloads occur inside an already logged-in host; restore its hooks.
    if host.app.charKey then Capture.InstallHooks() end
    if login then Capture.frame._scripts.OnEvent(Capture.frame, "PLAYER_LOGIN") end
end
local function reset()
    timers = {}; bag, mail, lootSlots, merchant = {}, {}, {}, {}
    mockFishing, mockQuest, mockMoney, mockFavor = false, 0, 10000000, 100
    mockChar = "AnalyticsA"; mockAuctionItem, mockDeposit, mockPrice = 2447, 60, 50
    host.app.charKey = "Normal-Horde-Forever-AnalyticsA"
    host.app.panel:Hide()
    host.app.char.bags, host.app.char.bank, host.app.char.mail = {}, {}, {}
    host.app.char.boundBags, host.app.char.boundBank, host.app.char.bought, host.app.char.gear = {}, {}, {}, {}
    _G.MerchantMasterLedgerDB = {}; Store.Init(); Model.Invalidate()
    Store.onChange = function() Model.Invalidate(); UI.ScheduleRefresh() end
    MerchantMasterDB.anChar, MerchantMasterDB.anPeriod, MerchantMasterDB.anType, MerchantMasterDB.anZone = "all", "30d", "all", "all"
    MerchantMasterDB.anKnownCostOnly, MerchantMasterDB.anItemMode = false, "profit"
    issecretvalue = function() return false end
    reloadCapture(false)
    Store.InitRecon(Store.CurrentCharAndEcon(), mockMoney)
end
local function buy(id, qty, unit, outcome)
    mockPrice = unit
    C_AuctionHouse.StartCommoditiesPurchase(id, qty)
    fire("COMMODITY_PRICE_UPDATED", unit, qty * unit)
    C_AuctionHouse.ConfirmCommoditiesPurchase(id, qty)
    fire(outcome or "COMMODITY_PURCHASE_SUCCEEDED", id, qty)
end
local function post(id, qty, unit)
    mockAuctionItem = id; bag[id] = math.max(bag[id] or 0, qty)
    local location = ItemLocation:CreateFromBagAndSlot(0, 1)
    C_AuctionHouse.PostCommodity(location, 1, qty, unit)
    C_AuctionHouse.ConfirmPostCommodity(location, 1, qty, unit)
    fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
end
local function sale(id, qty, gross, deposit, fee)
    mail = { { id = id, qty = qty, gross = gross, deposit = deposit, fee = fee,
        money = gross - fee + deposit, name = "Item " .. id } }
    fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE"); TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    advanceTime(0.6)
end
local failures, cases = {}, 0
local function test(name, fn)
    cases = cases + 1
    local ok, err = xpcall(function() reset(); fn() end, debug.traceback)
    if ok then print("PASS " .. name) else failures[#failures + 1] = name .. ": " .. tostring(err); print("FAIL " .. name .. ": " .. tostring(err)) end
end

test("T1 confirmed commodity purchase and basis", function()
    buy(2447, 20, 50)
    local r = exactly("AH_BUY", 1); check(r.total == -1000 and r.qty == 20, "confirmed purchase cash and quantity")
    local _, econ = current(); local qty, avg = Store.Basis(econ, 2447)
    check(qty == 20 and avg == 50, "20 units at 50c basis")
end)
test("T2 failed and abandoned commodity purchase", function()
    buy(2447, 20, 50, "COMMODITY_PURCHASE_FAILED"); advanceTime(31); exactly("AH_BUY", 0)
    C_AuctionHouse.StartCommoditiesPurchase(2447, 20); fire("COMMODITY_PRICE_UPDATED", 50, 1000)
    C_AuctionHouse.ConfirmCommoditiesPurchase(2447, 20); fire("AUCTION_HOUSE_CLOSED"); advanceTime(31)
    exactly("AH_BUY", 0)
end)
test("T3 posting confirmation is deduplicated", function()
    post(2447, 20, 100); advanceTime(1)
    local r = exactly("AH_POST", 1); check(r.total == -60, "posting books one deposit")
    local char = current(); local lots = Store.Lots(char, 2447)
    check(#lots == 1 and lots[1].qty == 20, "one open lot")
end)
test("T4 sale invoice dedupe survives relog", function()
    buy(2447, 20, 20); post(2447, 20, 50); sale(2447, 20, 1000, 60, 50)
    local r = exactly("AH_SELL", 1); check(r.total == 1010 and r.cogs == 400, "mail cash includes returned deposit, COGS uses basis")
    check(itemRow(2447).profit == 550, "realized profit excludes returned deposit")
    -- Recreate the capture module and its hooks while retaining only persisted DB.
    fire("MAIL_CLOSED")
    local saved = MerchantMasterLedgerDB
    reloadCapture(true)
    check(MerchantMasterLedgerDB == saved, "relog retains ledger DB")
    fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE"); TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1); advanceTime(1)
    exactly("AH_SELL", 1)
end)
test("T5 expire mail closes lot and loses deposit", function()
    post(2447, 20, 50)
    mail = { { id = 2447, qty = 20, returned = true, invoice = "", subject = "Auction expired: Item 2447", deposit = 60, money = 0 } }
    fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE"); TakeInboxItem(1, 1); fire("CLOSE_INBOX_ITEM", 1); advanceTime(1)
    local r = exactly("AH_EXPIRE", 1)
    check(r.total == 0 and r.extra.depLost == 60, "expiry loses deposit with zero cash flow")
    local char = current(); check(#Store.Lots(char, 2447) == 0, "expired lot closed")
end)
test("T6 one-hour reprices, two-hour relists and sale duration", function()
    append("AH_BUY", 2447, 60, -600)
    append("AH_POST", 2447, 20, -60); append("AH_CANCEL", 2447, 20, 0)
    advanceTime(1800); append("AH_POST", 2447, 20, -60)
    local r = itemRow(2447); check(r.relists == 0 and r.reprices == 20, "within one hour is repricing")
    append("AH_CANCEL", 2447, 20, 0); advanceTime(7200)
    local postedAt = mockNow; append("AH_POST", 2447, 20, -60)
    r = itemRow(2447); check(r.relists == 20 and r.reprices == 20, "after two hours is relisting")
    advanceTime(86400); append("AH_SELL", 2447, 20, 1900, { gross = 2000, fee = 100, saleAt = mockNow })
    approxEq(itemRow(2447).daysToSell, (mockNow - postedAt) / 86400, 0.000001, "sale duration uses latest lot")
end)
test("T7 vendor buy confirmed by money delta", function()
    merchant = { { id = 2447, price = 100, stack = 1 } }; fire("MERCHANT_SHOW")
    BuyMerchantItem(1, 5); mockMoney = mockMoney - 500; fire("PLAYER_MONEY"); advanceTime(1)
    local r = exactly("VENDOR_BUY", 1); check(r.total == -500 and r.unit == 100 and r.qty == 5, "vendor stack accounting")
end)
test("T8 unconfirmed vendor timeout uses controllable clock", function()
    merchant = { { id = 2447, price = 100, stack = 1 } }; fire("MERCHANT_SHOW")
    BuyMerchantItem(1, 5); advanceTime(9); exactly("VENDOR_BUY", 0)
    advanceTime(2); local r = exactly("VENDOR_BUY", 1)
    check(r.unconfirmed or r.extra.unconfirmed, "10-second timeout marks unconfirmed")
end)
test("T9 loot item and copper are daily aggregates", function()
    lootSlots = { { id = 2447, qty = 3 }, { coin = true, qty = 12 } }
    fire("LOOT_READY"); fire("LOOT_OPENED"); bag[2447] = 3
    mockMoney = mockMoney + 12; fire("BAG_UPDATE_DELAYED"); fire("PLAYER_MONEY"); fire("LOOT_SLOT_CLEARED", 1); fire("LOOT_SLOT_CLEARED", 2)
    fire("LOOT_CLOSED"); advanceTime(2)
    local char, econ = current(); local counters = MerchantMasterLedgerDB.loot[Store.DayKey()][char]
    check(counters["2447|Mob|" .. mockZone] == 3, "mob loot quantity aggregated")
    check(counters["0|Money|" .. mockZone] == 12, "loot money aggregated")
    check(#rawRows("LOOT") == 0, "loot does not spam raw rows")
    local qty, avg = Store.Basis(econ, 2447); check(qty == 3 and avg == 0, "loot adds zero-cost basis")
    for _, kind in ipairs({ "all", "loot" }) do
        local found = false; for _, r in ipairs(compute("ledger", { type = kind }).rows) do if r.itemID == 2447 then found = true end end
        check(found, "aggregate appears in " .. kind .. " ledger")
    end
end)
test("T10 fishing source survives loot aggregation", function()
    mockFishing = true; lootSlots = { { id = 6291, qty = 2 } }
    fire("LOOT_READY"); fire("LOOT_OPENED"); bag[6291] = 2; fire("BAG_UPDATE_DELAYED"); fire("LOOT_CLOSED"); advanceTime(2)
    local char = current(); local counters = MerchantMasterLedgerDB.loot[Store.DayKey()][char]
    check(counters["6291|Fishing|" .. mockZone] == 2, "fishing tagged correctly")
end)
test("T11 craft consumes reagent basis and prices output", function()
    local rec = host.RECIPES[1]
    check(rec and rec.spellID and rec.reagents and #rec.reagents > 0, "real recipe fixture exists")
    local output = rec.outputItemID or rec.itemID; local made, totalCost = rec.numMade or 1, 0
    local _, econ = current()
    for _, reagent in ipairs(rec.reagents) do
        local id, qty = reagent.itemID or reagent[1], reagent.qty or reagent[2]
        bag[id] = qty; Store.AddBasis(econ, id, qty, qty * 25); totalCost = totalCost + qty * 25
    end
    fire("BAG_UPDATE_DELAYED"); advanceTime(1)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-Test", rec.spellID)
    bag[output] = made
    for _, reagent in ipairs(rec.reagents) do bag[reagent.itemID or reagent[1]] = 0 end
    fire("BAG_UPDATE_DELAYED"); advanceTime(2)
    exactly("CRAFT", 1)
    local qty, avg = Store.Basis(econ, output); check(qty == made, "crafted output basis quantity")
    approxEq(avg, totalCost / made, 0.001, "output uses consumed reagent cost")
    for _, reagent in ipairs(rec.reagents) do check(Store.Basis(econ, reagent.itemID or reagent[1]) == 0, "reagent consumed") end
end)
test("T12 writ cost, learned zone, FIFO pouches and Waylaid favor", function()
    local w
    for _, candidate in ipairs(host.WRITS) do if candidate.pouchItemID == 284584 or candidate.pouchItemID == 284585 then w = candidate; break end end
    check(w ~= nil, "real Journeyman or Expert writ exists")
    local _, econ = current()
    Store.AddBasis(econ, w.itemID, 1, 100); Store.AddBasis(econ, w.requiredItemID, w.qty, w.qty * 30)
    bag[w.itemID], bag[w.requiredItemID] = 1, w.qty
    mockQuest = w.questID; fire("QUEST_COMPLETE"); GetQuestReward(1)
    fire("QUEST_TURNED_IN", w.questID, 0, 0); advanceTime(1)
    local r = exactly("WRIT_TURNIN", 1); check(r.cogs == 100 + w.qty * 30, "writ freezes consumed cost")
    local learned = MerchantMasterDB.learnedWritZones and MerchantMasterDB.learnedWritZones[w.itemID]
    check(learned ~= nil, "writ zone learned")
    local learnedQuery = { itemID = w.itemID }
    local zone, source = host.GetWritZoneInfo(learnedQuery); check(zone == mockZone and source == "learned", "learned zone returned when no static zone overrides it")
    check(host.GetWritZoneLabel(learnedQuery):find(mockZone, 1, true) ~= nil, "learned zone label")
    -- Different writ IDs in the same pouch tier make FIFO attribution observable.
    local w2
    for _, candidate in ipairs(host.WRITS) do if candidate.itemID ~= w.itemID and candidate.pouchItemID == w.pouchItemID then w2 = candidate; break end end
    check(w2 ~= nil, "second writ in same pouch tier exists")
    Store.AddBasis(econ, w2.itemID, 1, 100); Store.AddBasis(econ, w2.requiredItemID, w2.qty, w2.qty * 30)
    advanceTime(31); mockQuest = w2.questID; GetQuestReward(1); fire("QUEST_TURNED_IN", w2.questID, 0, 0); advanceTime(1)
    local pouch = w.pouchItemID or 284584; check(pouch == 284584 or pouch == 284585, "supported coin pouch fixture")
    bag = { [pouch] = 2 }; fire("BAG_UPDATE_DELAYED"); advanceTime(1)
    C_Container.UseContainerItem(0, 1); mockMoney = mockMoney + 75; fire("PLAYER_MONEY"); advanceTime(1)
    local p = exactly("POUCH_MONEY", 1); check(p.total == 75 and p.extra.writItemID == w.itemID, "pouch FIFO attribution")
    C_Container.UseContainerItem(0, 1); mockMoney = mockMoney + 125; fire("PLAYER_MONEY"); advanceTime(1)
    local pouches = rawRows("POUCH_MONEY"); check(#pouches == 2 and pouches[2].extra.writItemID == w2.itemID, "second pouch goes to second writ in FIFO")
    local before = compute("writs"); approxEq(before.perRep, (200 + (w.qty + w2.qty) * 30 - 200) / (w.rep + w2.rep), 0.001, "writ actual running average")
    local tier, reward
    for t, rewards in pairs(host.DEFAULT_REWARDS) do if rewards[1] and rewards[1].sealedID then tier, reward = t, rewards[1]; break end end
    check(reward and tier, "real Waylaid reward exists")
    Store.AddBasis(econ, reward.sealedID, 1, 1000); bag[reward.sealedID] = 1
    mockQuest = reward.questID; GetQuestReward(1); fire("QUEST_TURNED_IN", mockQuest, 0, reward.copper or 0); advanceTime(1)
    exactly("CRATE_TURNIN", 1)
    approxEq(compute("writs").favorPrice, math.max(0, 1000 - (reward.copper or 0)) / reward.tokens, 0.001, "favor running average")
end)
test("T13 favor recipe purchase and payback avoid double booking", function()
    local rec
    for _, candidate in ipairs(host.RECIPES) do if candidate.recipeItemID and (candidate.favorCost or 0) > 0 then rec = candidate; break end end
    check(rec ~= nil, "real favor recipe exists")
    append("CRATE_TURNIN", 248765, 1, 0, { favor = 10, reagentCost = 1000, bundleCost = 1000 })
    local price = Store.GetRunningFavorPrice(); check(price > 0, "favor has nonzero frozen price")
    merchant = { { id = rec.recipeItemID, price = 0, stack = 1, favor = rec.favorCost } }
    fire("MERCHANT_SHOW"); BuyMerchantItem(1, 1); mockFavor = mockFavor - rec.favorCost; fire("CURRENCY_DISPLAY_UPDATE", 3402, mockFavor)
    advanceTime(11)
    local r = exactly("FAVOR_SPEND", 1); exactly("VENDOR_BUY", 0)
    check(r.itemID == rec.recipeItemID, "recipe scroll identity recorded")
    approxEq(r.extra.favorCopperValue, math.floor(rec.favorCost * price + 0.5), 0.001, "favor cost frozen in whole copper at purchase")
    local output = rec.outputItemID or rec.itemID
    append("AH_BUY", output, 10, -100)
    append("AH_SELL", output, 10, r.extra.favorCopperValue + 5000, { gross = r.extra.favorCopperValue + 5000, fee = 0 })
    local found
    for _, investment in ipairs(compute("invest").recipes) do if investment.itemID == rec.recipeItemID then found = investment end end
    check(found and found.unitsSold == 10 and found.isPaidBack, "crafted output sales pay back recipe investment")
    approxEq(found.investCost, r.extra.favorCopperValue, 0.001, "investment cost booked once")
end)
test("T14 missing basis estimated and same-economy alt basis retained", function()
    local _, econ = current(); Store.AddBasis(econ, 2447, 2, 100)
    host.app.charKey = "Normal-Horde-Forever-AnalyticsB"; mockChar = "AnalyticsB"
    check(Store.Basis(econ, 2447) == 2, "switching alt preserves economy basis")
    local oldCost, oldRecipes = host.ComputeCraftCost, host.RECIPES_BY_OUTPUT[2447]
    host.RECIPES_BY_OUTPUT[2447] = { reagents = {}, numMade = 1 }
    host.ComputeCraftCost = function() return 80 end
    local ok, err = pcall(function()
        local r = append("AH_SELL", 2447, 5, 1000, { gross = 1000, fee = 0 })
        check(r.cogs == 340 and r.extra.est, "known plus estimated missing basis cost")
        check(itemRow(2447).est == true, "performance marks estimate")
        check(#compute("items", { knownCostOnly = true }).rows == 0, "known-cost filter excludes estimate")
    end)
    host.ComputeCraftCost, host.RECIPES_BY_OUTPUT[2447] = oldCost, oldRecipes
    check(ok, tostring(err))
end)
test("T15 slowing boundary, minimum evidence and 7/14-day windows", function()
    for _, fixture in ipairs({ { 2447, 5, 3, false }, { 2448, 2, 1, false }, { 2449, 5, 2, true } }) do
        local id, previous, recent = fixture[1], fixture[2], fixture[3]
        append("AH_BUY", id, 100, -100, {}, mockNow - 13 * 86400)
        append("AH_SELL", id, previous, 500, { gross = 500, fee = 0 }, mockNow - 8 * 86400)
        append("AH_SELL", id, recent, 300, { gross = 300, fee = 0 }, mockNow - 86400)
        local r = itemRow(id)
        approxEq(r.slowRatio, recent / previous, 0.000001, "exact slowing ratio")
        check(r.isSlowing == fixture[4], "strict below 0.6 with at least 3 earlier sales")
        approxEq(r.velocity, recent / 7, 0.000001, "recent seven-day velocity")
        approxEq(r.prevVelocity, previous / 7, 0.000001, "previous seven-day velocity")
    end
    advanceTime(7 * 86400)
    check(itemRow(2449).velocity == 0, "time advancement rolls seven-day window")
    check(#compute("ledger", { period = "7d" }).rows == 0, "old sales leave current seven-day ledger")
end)
test("T16 500-row lossless packed day within 5ms", function()
    local day = Store.DayKey(); local tricky = "comma, semi; equal= pipe| percent% newline\nreturn\r%2C%25"
    for i = 1, 500 do
        Store.Append({ time = mockNow + i / 10000, char = "Synthetic-Char", econ = "Normal-Horde", type = "ADJUST",
            where = tricky .. i, itemID = 0, qty = i, unit = 0.125, total = -i, cogs = i / 4, ref = tricky,
            extra = { [tricky] = tricky, n = i / 8, yes = true, no = false, empty = "" } })
    end
    local before = rawRows(); check(#before == 500, "fixture has exactly 500 raw rows")
    collectgarbage("collect") -- Exclude fixture allocation debt, as in the overview benchmark.
    local elapsed, after = math.huge, nil
    for _ = 1, 5 do
        local copy = {}; for idx, rw in ipairs(before) do copy[idx] = rw end
        MerchantMasterLedgerDB.days[day] = { r = copy }
        collectgarbage("stop")
        local t0 = realOS.clock() * 1000
        local packed = Store.PackDay(day); after = Store.UnpackDayString(packed)
        local dt = realOS.clock() * 1000 - t0
        collectgarbage("restart")
        if dt < elapsed then elapsed = dt end
    end
    check(#after == #before, "pack row count")
    local function equal(a, b, path)
        check(type(a) == type(b), path .. " type")
        if type(a) == "table" then
            for k, v in pairs(a) do equal(v, b[k], path .. "." .. tostring(k)) end
            for k in pairs(b) do check(a[k] ~= nil, path .. " unexpected field " .. tostring(k)) end
        else check(a == b, path .. " value") end
    end
    for i = 1, #before do equal(before[i], after[i], "packed row " .. i) end
    print(string.format("MEASURE T16 pack+decode %.3f ms", elapsed)); check(elapsed <= 5 * ciScale, "500-row pack/decode exceeds 5ms: " .. elapsed)
end)
test("R3 packed day compatibility and mixed scalar columns", function()
    local legacy = "123,Char,Normal-Horde,ADJUST,Some%2Cwhere,0,1,0.125,-5,2.5,ref%25,x=n:1.25;no=b:false;yes=b:true;empty=s:;escaped=s:%252C%0A%7C"
    local old = Store.UnpackDayString(legacy)[1]
    check(old.time == 123 and old.where == "Some,where" and old.ref == "ref%", "legacy row fields decode")
    check(old.extra.x == 1.25 and old.extra.no == false and old.extra.yes == true, "legacy numeric and boolean metadata")
    check(old.extra.empty == "" and old.extra.escaped == "%2C\n|", "legacy escapes decode once")
    local day = Store.DayKey()
    check(#Store.UnpackDayString(Store.PackDay(day)) == 0, "missing day decodes empty")
    local a = Store.Append({ type = "ADJUST", ref = "", extra = { mixed = false, sparse = "a:\n,b", [7] = true, time = 1 } })
    local b = Store.Append({ type = "ADJUST", extra = { mixed = 0, [7] = false, time = "two" } })
    local c = Store.Append({ type = "ADJUST", cogs = 0, extra = { mixed = "", sparse = true } })
    local packed = Store.PackDay(day); local rows = Store.UnpackDayString(packed)
    check(Store.PackDay(day) == packed and #rows == 3, "packing is idempotent")
    check(rows[1].ref == "" and rows[2].ref == nil, "empty and absent references stay distinct")
    check(rows[1].extra.mixed == false and rows[2].extra.mixed == 0 and rows[3].extra.mixed == "", "mixed scalar types survive")
    check(rows[1].extra.sparse == "a:\n,b" and rows[2].extra.sparse == nil and rows[3].extra.sparse == true, "sparse metadata survives")
    check(rows[1].extra[7] == true and rows[2].extra[7] == false and rows[3].extra[7] == nil, "numeric metadata keys survive")
    check(rows[1].extra.time == 1 and rows[2].extra.time == "two", "metadata keys may also name row fields")
    check(rows[1].cogs == nil and rows[3].cogs == 0, "absent and zero cost stay distinct")
    Store.Append({ type = "ADJUST", total = 9 })
    check(#rawRows() == 4 and rawRows()[1].ref == "", "append reopens packed day losslessly")
    MerchantMasterLedgerDB.days[day] = { r = {} }
    check(#Store.UnpackDayString(Store.PackDay(day)) == 0, "empty stored day round trips")
end)
test("T17 legacy TSM importer removed while passive historical tsm rows load and display", function()
    check(Store.SeedTSM == nil and Store.ReconcileTSMSales == nil, "SeedTSM and ReconcileTSMSales removed")
    local char = current(); local old = math.floor(mockNow - 86400)
    Store.Append({ char = char, econ = "Normal-Horde", type = "AH_BUY", itemID = 2447, qty = 5, unit = 20, total = -100, time = old, where = "Auction House", extra = { tsm = 1, seller = "OldSeller" } })
    Store.Append({ char = char, econ = "Normal-Horde", type = "AH_SELL", itemID = 2447, qty = 2, unit = 100, total = 190, time = old + 60, where = "Auction House", extra = { tsm = 1, gross = 200, fee = 10, buyer = "OldBuyer" } })
    Store.Rebuild()
    local list = rawRows()
    check(#list == 2 and list[1].extra.tsm == 1 and list[2].extra.tsm == 1, "passive historical extra.tsm rows load cleanly")
    check(list[2].cogs == 40, "passive historical tsm sale computes FIFO COGS cleanly")
    local res = Model.Compute("ledger", { char = "all", type = "all", zone = "all", period = "all" })
    check(res and #(res.rows or {}) == 2, "Model computes ledger with passive extra.tsm rows")
end)
test("T18 five hook failures trip breaker and reset re-enables", function()
    local original = Store.Append
    Store.Append = function() error("synthetic capture error") end
    local ok, err = pcall(function()
        for _ = 1, 6 do buy(2447, 20, 50); advanceTime(0.1) end
    end)
    Store.Append = original
    check(ok, "capture errors do not escape host: " .. tostring(err))
    local disabled
    for kind, value in pairs(MerchantMasterLedgerDB.stats.disabled) do if value then disabled = kind end end
    check(disabled ~= nil and Store.IsDisabled(disabled), "five capture errors disable kind")
    check(MerchantMasterLedgerDB.stats.errors[disabled] == 5, "disabled hook stops recording errors")
    Store.ResetErrors(); check(not Store.IsDisabled(disabled), "reset re-enables capture")
    buy(2447, 20, 50); exactly("AH_BUY", 1)
end)
test("T19 secret event payload ignored without errors", function()
    local secret = setmetatable({}, { __tostring = function() error("secret string coercion") end })
    issecretvalue = function(v) return v == secret end
    local before = #rawRows()
    local ok = pcall(function() fire("COMMODITY_PRICE_UPDATED", secret, secret); fire("COMMODITY_PURCHASE_SUCCEEDED", secret, secret) end)
    check(ok and #rawRows() == before, "secret payload ignored safely")
    check(next(MerchantMasterLedgerDB.stats.errors) == nil, "secret payload does not trip breaker")
end)

test("T20a 365 days x 300 items overview within 30ms", function()
    local char, econ = current()
    for dayIndex = 0, 364 do
        local day, items = Store.DayKey(mockNow - dayIndex * 86400), {}
        for i = 1, 300 do
            local r = {}; for _, field in ipairs(Store.ROLL_FIELDS) do r[field] = 0 end
            r.sold, r.gross, r.fee, r.cogs, r.posted = 1, 100, 5, 40, 2
            items[10000 + i] = r
        end
        MerchantMasterLedgerDB.roll[day] = { [econ] = items }
        MerchantMasterLedgerDB.dayStats[day] = { [char] = { profitDelta = 16500, salesGross = 30000, adjustTotal = 0 } }
    end
    local elapsed, result = math.huge, nil
    for _ = 1, 5 do
        Model.Invalidate(); collectgarbage("collect"); collectgarbage("stop")
        local t0 = realOS.clock() * 1000
        result = Model.Compute("overview", { char = "all", type = "all", zone = "all", period = "all", knownCostOnly = false })
        local dt = realOS.clock() * 1000 - t0
        collectgarbage("restart")
        if dt < elapsed then elapsed = dt end
    end
    check(result.kpis.profit == 365 * 300 * 55, "entire rollup contributes to profit")
    check(#result.profitByDay == 365, "all days charted")
    print(string.format("MEASURE T20 overview %.3f ms", elapsed)); check(elapsed <= 30 * ciScale, "overview exceeds 30ms: " .. elapsed)
end)
test("T20b all views, width budgets, sub-tabs and actual averages", function()
    append("AH_BUY", 2447, 20, -1000); append("AH_POST", 2447, 20, -60)
    append("AH_SELL", 2447, 4, 400, { gross = 420, fee = 20 })
    local char, econ = current()
    MerchantMasterLedgerDB.dayStats[Store.DayKey()] = { [char] = {
        writCost = 1000, writQuestCash = 100, pouchCash = 100, writRep = 100, writsDone = 1,
        crateCost = 2000, crateCash = 1000, favorGained = 10, cratesDone = 1,
        tiers = { Journeyman = { cost = 1000, cash = 100, refund = 100, rep = 100, writs = 1 } },
    } }
    Store.SaveSnapshot(char, Store.DayKey(), { gold = mockMoney, items = 1234, listed = 5678, econ = econ })
    Model.Invalidate()
    local tabs = { "an_overview", "an_ledger", "an_items", "an_portfolio", "an_invest", "an_writs" }
    host.app.panel:Show()
    for _, tab in ipairs(tabs) do
        MerchantMasterAPI.SetTab(tab); host.app.refresh()
        check(host.app.analyticsProvider ~= nil, tab .. " refresh did not break provider")
        check(UI.views[tab] and UI.views[tab]:IsShown(), tab .. " visible")
        check(#UI.GetSidebarControls(tab) <= 6, tab .. " sidebar fits")
        for key, view in pairs(UI.views) do if key ~= tab then check(not view:IsShown(), "inactive view hidden") end end
    end
    local count = 0
    for key, tbl in pairs(UI.tables) do
        local width = 4 + (#tbl.columns - 1) * 5
        for _, col in ipairs(tbl.columns) do width = width + col.width end
        check(width <= 1048, key .. " header width " .. width); count = count + 1
    end
    check(count == 8, "all eight analytics tables built (including expandable an_wealth)")
    local total = 0
    for _, button in pairs(host.app.ui.analyticsSubBar.buttons) do total = total + button:GetWidth() end
    check(total <= 528 and host.app.ui.analyticsSubBar:GetWidth() <= 528, "Analytics sub-tab layout fits 528px")
    local econ = host.CurrentEconomyInfo and host.CurrentEconomyInfo().effectiveKey or "Normal-Horde"
    MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
    MerchantMasterDB.ahPrices[econ] = MerchantMasterDB.ahPrices[econ] or { _scannedAt = time() }
    for id in pairs(host.ALL_CATALOG_IDS) do
        MerchantMasterDB.ahPrices[econ][id] = { price = 1000, qty = 100000, at = time() }
    end
    MerchantMasterDB.calcDeductFavor, MerchantMasterDB.calcUseOwned, MerchantMasterDB.calcRespectStock = false, false, false
    MerchantMasterDB.calcFavorTarget, MerchantMasterDB.calcRepTarget = 25, 6
    host.app.uiPriceBank = nil
    if host.InvalidatePriceCache then host.InvalidatePriceCache() end
    MerchantMasterAPI.SetTab("calc_favor"); host.app.refresh()
    check(host.app.ui.favorSummaryFs:GetText():find("My Avg:", 1, true) ~= nil, "Favor calculator displays read-only actual average")
    MerchantMasterAPI.SetTab("calc_rep"); host.app.refresh()
    check(host.app.ui.repSummaryFs:GetText():find("My Avg:", 1, true) ~= nil, "Rep calculator displays read-only actual average")
end)
test("T20c strict font allowlist and no repeating render work", function()
    local allowedUTF8 = { [string.char(194, 183)] = true, [string.char(226, 128, 148)] = true,
        [string.char(226, 128, 147)] = true, [string.char(226, 128, 166)] = true, [string.char(195, 151)] = true }
    local BAD_GLYPHS = 0
    for _, name in ipairs({ "Store.lua", "Model.lua", "Capture.lua", "Chart.lua", "UI.lua" }) do
        local file = assert(io.open(analyticsDir .. name, "rb")); local source = file:read("*a"); file:close()
        local i = 1
        while i <= #source do
            local b = source:byte(i)
            if b < 128 then i = i + 1
            else
                local len = b >= 240 and 4 or (b >= 224 and 3 or 2)
                if not allowedUTF8[source:sub(i, i + len - 1)] then BAD_GLYPHS = BAD_GLYPHS + 1 end
                i = i + len
            end
        end
        check(not source:match('SetScript%s*%(%s*["\']On' .. 'Update["\']'), name .. " uses no render-loop refresh")
        check(not source:find("C_Timer." .. "NewTicker", 1, true), name .. " uses no repeating ticker")
    end
    print("BAD_GLYPHS=" .. BAD_GLYPHS); check(BAD_GLYPHS == 0, "all companion files use only supported font glyphs")
end)

test("R2 charts handle empty, singleton, spikes, signs, pooling and fallback", function()
    local chart = Chart.CreateLineChart(UIParent, 528, 195, { title = "Test line", formatY = tostring })
    chart:SetData({}); check(chart._pointCount == 0 and chart.empty:IsShown(), "empty line state")
    chart:SetData({ { name = "One", points = { { day = "2026-01-01", value = 0 } } } })
    check(chart._pointCount == 1 and not chart.empty:IsShown(), "singleton line state")
    local points = {}
    for i = 1, 365 do points[i] = { day = string.format("D%03d", i), label = tostring(i), value = i % 9 - 4 } end
    points[123].value, points[124].value = 100000, -100000
    local input = { { name = "Total", points = points }, { name = "Gold", points = points, color = { 0, 1, 0, 1 } } }
    chart:SetData(input)
    check(chart._pointCount <= 60, "line rendering capped at 60 points per series")
    local sampled = chart._lastSeries[1].points
    check(sampled[1] == points[1] and sampled[#sampled] == points[#points], "sample retains endpoints")
    local high, low = false, false
    for _, p in ipairs(sampled) do high = high or p.value == 100000; low = low or p.value == -100000 end
    check(high and low, "sample retains bucket extrema")
    local lineCount, hitCount = #chart._lines, #chart._hits
    for _ = 1, 4 do chart:SetData(input) end
    check(#chart._lines == lineCount and #chart._hits == hitCount, "line and hover objects reused")
    local hit = chart._hits[1]; hit:GetScript("OnEnter")(hit)
    check(GameTooltip:NumLines() == 3, "tooltip has date and both exact series values")
    hit:GetScript("OnLeave")(hit); check(not GameTooltip:IsShown(), "hover leave hides tooltip")
    chart:Clear(); check(chart._pointCount == 0 and chart.empty:IsShown(), "line clear resets state")
    for _, line in ipairs(chart._lines) do check(not line:IsShown(), "unused line hidden") end
    chart.plot.CreateLine = nil
    chart:SetData({ { name = "Fallback", points = points } })
    check(#chart._dots > 0 and #chart._dots <= 60, "minimal mock falls back to pooled dots")
    chart:SetTitle("Renamed"); check(chart.title:GetText() == "Renamed", "line title updates")
    local bars = Chart.CreateBarChart(UIParent, 528, 195, { title = "Test bars", formatY = tostring })
    bars:SetData({ { day = "A", value = -10 }, { day = "B", value = 0 }, { day = "C", value = 10 } })
    check(bars._barCount == 3 and bars._bars[2]:GetHeight() == 1, "zero bar is one-pixel tick")
    check(bars._bars[1]:GetHeight() > 0 and bars._bars[3]:GetHeight() > 0, "both bar signs render")
    check(bars._bars[1]._color[1] == 0.88 and bars._bars[3]._color[2] == 0.80, "negative coral and positive emerald colors")
    bars:SetData(points); check(bars._barCount <= 45, "bars capped at 45 buckets")
    local total, expected = 0, 0
    for _, b in ipairs(bars._lastBars) do total = total + b.value end
    for _, p in ipairs(points) do expected = expected + p.value end
    check(total == expected, "bar buckets preserve total profit")
    local pool = #bars._bars; bars:SetData(points); check(#bars._bars == pool, "bar textures pooled")
    bars:Clear(); check(bars._barCount == 0 and bars.empty:IsShown(), "bar clear resets state")
    for _, bar in ipairs(bars._bars) do check(not bar:IsShown(), "cleared bar hidden") end
end)
test("R2 sidebar modes, resets, conditional import and table sorting", function()
    append("AH_BUY", 2447, 10, -100); append("AH_SELL", 2447, 2, 100, { gross = 100, fee = 0 })
    append("AH_BUY", 2448, 10, -100); append("AH_SELL", 2448, 3, 500, { gross = 500, fee = 0 })
    local savedDropdown, options, pick = host.Theme.OpenDropDown
    host.Theme.OpenDropDown = function(_, list, _, callback) options, pick = list, callback end
    local ok, err = pcall(function()
        UI.itemModeBtn:Click()
        for _, option in ipairs(options) do
            pick(option.key)
            check(MerchantMasterDB.anItemMode == option.key, "item mode persists")
            check(host.app.sortState.an_items.col == option.col and host.app.sortState.an_items.asc == (option.asc == true), "item mode updates sort state")
        end
        UI.charBtn:Click("RightButton"); UI.periodBtn:Click("RightButton"); UI.typeBtn:Click("RightButton"); UI.zoneBtn:Click("RightButton")
        check(MerchantMasterDB.anChar == "all" and MerchantMasterDB.anPeriod == "30d" and MerchantMasterDB.anType == "all" and MerchantMasterDB.anZone == "all", "right-click defaults")
        UI.knownCostCheck:SetChecked(true); UI.knownCostCheck:Click()
        check(MerchantMasterDB.anKnownCostOnly == true, "known-cost switch persists checked state")
        UI.knownCostCheck:SetChecked(false); UI.knownCostCheck:Click()
        check(MerchantMasterDB.anKnownCostOnly == false, "known-cost switch persists unchecked state")
        MerchantMasterDB.anItemMode = "profit"
        host.app.sortState.an_items = { col = "profit", asc = false }
        host.app.panel:Show(); MerchantMasterAPI.SetTab("an_items"); host.app.refresh()
        local tbl = UI.tables.an_items
        tbl.headerBtns[2]:Click(); local first = tbl.scrollBox._dp:GetCollection()[1]
        check(first and first.itemID == 2447, "clickable profit header sorts ascending")
        tbl.headerBtns[2]:Click(); first = tbl.scrollBox._dp:GetCollection()[1]
        check(first.itemID == 2448, "clickable profit header sorts descending")
        check(UI.seedTsmBtn == nil, "Legacy TSM import button removed from Analytics UI")
        _G.TradeSkillMasterDB = {}; MerchantMasterLedgerDB.seed.tsm = nil
        check(#UI.GetSidebarControls("an_ledger") == 5, "Standalone an_ledger sidebar always has 5 controls")
        _G.TradeSkillMasterDB = nil
    end)
    host.Theme.OpenDropDown = savedDropdown
    check(ok, tostring(err))
end)
test("R2 trailing debounce refreshes only visible analytics", function()
    local original, calls = host.app.refresh, 0
    host.app.refresh = function() calls = calls + 1 end
    local ok, err = pcall(function()
        timers = {}; host.app.panel:Show(); host.app.activeTab = "an_ledger"; calls = 0
        Store.onChange(); advanceTime(0.3); Store.onChange(); advanceTime(0.3)
        check(calls == 0, "new change postpones trailing refresh")
        advanceTime(0.2); check(calls == 1, "one trailing refresh at 0.5 seconds after last change")
        Store.onChange(); host.app.activeTab = "calc_rep"; advanceTime(1)
        check(calls == 1, "non-analytics tabs do not refresh")
        host.app.activeTab = "an_items"; Store.onChange(); host.app.panel:Hide(); advanceTime(1)
        check(calls == 1, "hidden panel does not refresh")
        host.app.panel:Show(); check(calls == 2, "host refreshes once when panel opens")
        advanceTime(1); check(calls == 2, "show alone does not repeat old timer")
    end)
    host.app.refresh = original; check(ok, tostring(err))
end)
test("R2 paused capture banner, reset click and ledger size warning", function()
    host.app.panel:Show(); MerchantMasterAPI.SetTab("an_ledger")
    for _ = 1, 5 do Store.RecordError("AH_BUY", "synthetic breaker") end
    host.app.refresh()
    check(UI.banner:IsShown() and UI.banner.label:GetText():find("Capture paused:", 1, true), "breaker warning shown")
    check(UI.banner:GetHeight() == 22, "warning height is 22 pixels")
    UI.banner:Click(); check(not Store.IsDisabled("AH_BUY"), "banner resets disabled capture")
    local original = Store.EstimateBytes; Store.EstimateBytes = function() return 3 * 1024 * 1024 end
    local ok, err = pcall(function()
        host.app.refresh(); check(UI.banner:IsShown() and UI.banner.label:GetText() == "Ledger size > 3 MB", "size threshold notice")
    end)
    Store.EstimateBytes = original; check(ok, tostring(err))
end)
test("R2 slash commands route and expose probe status safely", function()
    local api = MerchantMasterAPI
    local toggle, snapshot, resetFn, printer = api.TogglePanel, Capture.QueueWealthSnapshot, Store.ResetErrors, print
    local tab, snapshots, resets, messages = nil, 0, 0, {}
    api.TogglePanel = function(value) tab = value end
    Capture.QueueWealthSnapshot = function() snapshots = snapshots + 1 end
    Store.ResetErrors = function() resets = resets + 1 end
    _G.print = function(value) messages[#messages + 1] = tostring(value) end
    local ok, err = pcall(function()
        SlashCmdList.MERCHANTMASTERANALYTICS(""); check(tab == "analytics", "mma opens analytics")
        SlashCmdList.MERCHANTMASTERANALYTICS("ledger"); check(tab == "an_ledger", "mma ledger opens ledger")
        SlashCmdList.MERCHANTMASTERANALYTICS("probe"); check(MerchantMasterLedgerDB.probe.enabled == true, "probe enabled")
        SlashCmdList.MERCHANTMASTERANALYTICS("probe"); check(MerchantMasterLedgerDB.probe.enabled == false, "probe disabled")
        SlashCmdList.MERCHANTMASTERANALYTICS("snapshot"); check(snapshots == 1, "manual wealth snapshot")
        SlashCmdList.MERCHANTMASTERANALYTICS("reseterrors"); check(resets == 1, "manual breaker reset")
        SlashCmdList.MERCHANTMASTERANALYTICS("status"); check(#messages >= 3 and messages[#messages]:find("writ / rep", 1, true), "status includes actual averages")
    end)
    api.TogglePanel, Capture.QueueWealthSnapshot, Store.ResetErrors, _G.print = toggle, snapshot, resetFn, printer
    check(ok, tostring(err))
end)

test("R2 30-second post timeout and 5-second craft expiry", function()
    bag[2447] = 20
    local loc = ItemLocation:CreateFromBagAndSlot(0, 1)
    C_AuctionHouse.PostCommodity(loc, 1, 20, 50)
    advanceTime(29); exactly("AH_POST", 0)
    -- Anti-phantom-lot contract: unconfirmed PostCommodity without ConfirmPostCommodity/AUCTION_HOUSE_AUCTION_CREATED discards on 30s timeout
    advanceTime(2); exactly("AH_POST", 0)
    -- Confirmed post (ConfirmPostCommodity + AUCTION_HOUSE_AUCTION_CREATED) logs exactly 1 AH_POST
    C_AuctionHouse.PostCommodity(loc, 1, 20, 50)
    C_AuctionHouse.ConfirmPostCommodity(loc, 1, 20, 50)
    fire("AUCTION_HOUSE_AUCTION_CREATED", 1); exactly("AH_POST", 1)
    local rec = host.RECIPES[1]; local id = rec.outputItemID or rec.itemID
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-Expired", rec.spellID)
    advanceTime(6); bag[id] = rec.numMade or 1; fire("BAG_UPDATE_DELAYED")
    exactly("CRAFT", 0)
end)
test("R2 no loot or craft without a bag rise and retrieving mail ignored", function()
    lootSlots = { { id = 2447, qty = 2 } }; fire("LOOT_OPENED"); fire("BAG_UPDATE_DELAYED"); fire("LOOT_CLOSED"); advanceTime(2)
    local char, econ = current()
    check(not (MerchantMasterLedgerDB.loot[Store.DayKey()] or {})[char], "no bag rise produces no loot")
    check(Store.Basis(econ, 2447) == 0, "no phantom loot basis")
    local rec = host.RECIPES[1]
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-No-Output", rec.spellID); fire("BAG_UPDATE_DELAYED"); advanceTime(6)
    exactly("CRAFT", 0)
    _G.RETRIEVING_DATA = "Retrieving data"
    mail = { { id = 2447, qty = 1, subject = RETRIEVING_DATA, money = 100 } }
    fire("MAIL_SHOW"); TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1); exactly("AH_SELL", 0)
end)
test("R2 ADJUST reconciles unexplained money once", function()
    local char = current()
    append("AH_BUY", 2447, 5, -500)
    local row = Store.ReconcileGold(char, mockMoney - 525, "Test Reconciliation")
    check(row and row.type == "ADJUST" and row.total == -25, "reconciliation subtracts explained cash")
    Store.ReconcileGold(char, mockMoney - 525, "Test Reconciliation"); exactly("ADJUST", 1)
    check(compute("overview").kpis.unexplained == -25, "overview exposes unexplained money")
end)
test("R2 reputation push closes on standing boundary", function()
    local w = host.WRITS[1]
    local first = mockNow - 100
    Store.Append({ type = "WRIT_TURNIN", itemID = w.itemID, qty = 1, total = 100, cogs = 1000,
        time = first, extra = { rep = w.rep } })
    append("STANDING", 0, 0, 0, { from = 5, to = 6, name = "Honored" }, first + 10)
    Store.Append({ type = "WRIT_TURNIN", itemID = w.itemID, qty = 1, total = 50, cogs = 500,
        time = first + 20, extra = { rep = w.rep } })
    local pushes = compute("invest").pushes
    check(#pushes == 2, "completed and active reputation pushes separated")
    local closed, active
    for _, p in ipairs(pushes) do
        if p.active == false or p.endedAt or p.endTime then closed = p else active = p end
    end
    check(closed and active and closed.writsDone == 1 and active.writsDone == 1, "writs assigned to correct push")
    check(closed.netCost == 900 and active.netCost == 450, "push net costs frozen independently")
end)
test("R2 snapshot maps inventory names, listed lots and carries alts forward", function()
    local char, econ = current()
    host.app.char.bags, host.app.char.bank, host.app.char.mail = { ["Synthetic Herb"] = 2 }, { ["Synthetic Herb"] = 3 }, { ["Unknown inventory"] = 9 }
    MerchantMasterDB.itemIDs["Synthetic Herb"] = 2447
    Store.Append({ type = "AH_POST", itemID = 2447, qty = 2, unit = 200, total = -60 })
    local oldMarket, oldVendor = host.GetItemMarketPrice, host.GetVendorSellPrice
    host.GetItemMarketPrice, host.GetVendorSellPrice = function() return 100 end, function() return 1 end
    local ok, err = pcall(function()
        Capture.QueueWealthSnapshot(); advanceTime(2)
        local snap = MerchantMasterLedgerDB.snaps[char][Store.DayKey()]
        check(snap.gold == mockMoney and snap.items == 500 and snap.listed == 200, "snapshot maps known names and values listed at market price")
        check(snap.econ == econ, "snapshot retains valuation economy")
        local yesterday = Store.DayKey(mockNow - 86400)
        Store.SaveSnapshot("Normal-Horde-Forever-AnalyticsB", yesterday, { gold = 1000, items = 100, listed = 0, econ = econ })
        local portfolio = compute("portfolio")
        check(portfolio.latestTotal == mockMoney + 500 + 200 + 1100, "unchanged alt wealth carried forward")
        check(#portfolio.byChar == 2, "wealth breakdown includes both characters")
    end)
    host.GetItemMarketPrice, host.GetVendorSellPrice = oldMarket, oldVendor
    check(ok, tostring(err))
end)
test("R2 zero-sale ratios and 500-row ledger window", function()
    append("AH_POST", 2447, 5, -60)
    local r = itemRow(2447)
    check(r.daysToSell == nil and r.sellThrough == nil and r.slowRatio == nil, "undefined ratios stay nil without sales")
    check(r.velocity == 0 and not r.isSlowing, "zero sales are not slowing evidence")
    for i = 1, 510 do append("ADJUST", 0, 0, i, {}, mockNow - i) end
    local rows = compute("ledger").rows
    check(#rows == 500, "ledger returns at most 500 newest rows")
    check(rows[1].time >= rows[#rows].time, "ledger window is newest first")
    local filtered = compute("ledger", { type = "buys" }).rows; check(#filtered == 0, "type filtering does not leak unrelated rows")
end)
test("R2 host placeholder survives provider absence", function()
    local provider = host.app.analyticsProvider; host.app.analyticsProvider = nil
    local ok, err = pcall(function()
        host.app.panel:Show(); MerchantMasterAPI.SetTab("an_overview"); host.app.refresh()
        local empty = host.app.ui.analyticsView.emptyFs
        check(empty:IsShown() and empty:GetText():find("Analytics is unavailable", 1, true), "host shows integrated Analytics load-error prompt")
    end)
    host.app.analyticsProvider = provider; check(ok, tostring(err))
end)
test("R2 future schema is read-only and unsupported auction API is safe", function()
    local saved = MerchantMasterLedgerDB
    _G.MerchantMasterLedgerDB = { schema = 99, marker = "preserve" }; Store.Init()
    local result = Store.Append({ type = "AH_BUY", itemID = 2447, qty = 1, total = -50 })
    check(result == nil and MerchantMasterLedgerDB.marker == "preserve" and MerchantMasterLedgerDB.days == nil, "future schema is not rewritten")
    _G.MerchantMasterLedgerDB = saved; Store.Init()
    local auction = C_AuctionHouse; _G.C_AuctionHouse = nil
    local ok, err = pcall(Capture.InstallHooks); _G.C_AuctionHouse = auction
    check(ok, "legacy client without auction API: " .. tostring(err))
end)

test("R4 two identical sale invoices in inbox both record while same-slot hooks dedupe", function()
    buy(2447, 40, 20); post(2447, 20, 50); post(2447, 20, 50)
    mail = {
        { id = 2447, qty = 20, gross = 1000, deposit = 60, fee = 50, money = 1010, name = "Item 2447" },
        { id = 2447, qty = 20, gross = 1000, deposit = 60, fee = 50, money = 1010, name = "Item 2447" },
    }
    fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
    -- Loot first mail: repeated hooks on slot 1 (even across MAIL_INBOX_UPDATE and >10s delay before inbox shrinks) must only record once
    TakeInboxMoney(1); AutoLootMailItem(1); fire("CLOSE_INBOX_ITEM", 1)
    fire("MAIL_INBOX_UPDATE"); advanceTime(15); DeleteInboxItem(1); fire("CLOSE_INBOX_ITEM", 1)
    exactly("AH_SELL", 1)
    -- Empty shell case: money becomes 0 on slot 1 while second mail still has money=1010, then relog!
    mail[1].money = 0
    fire("MAIL_CLOSED"); reloadCapture(true); fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
    DeleteInboxItem(1); fire("CLOSE_INBOX_ITEM", 1)
    exactly("AH_SELL", 1)
    -- Now remove empty shell 1; slot 1 becomes the second uncollected identical mail (money=1010) -> must record #2!
    table.remove(mail, 1); fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1); advanceTime(1)
    local sales = rawRows("AH_SELL")
    check(#sales == 2, "both identical sale mails recorded without shell double-count: got " .. #sales)
    -- Also test rapid looting of slots 1 and 2 BEFORE MAIL_INBOX_UPDATE fires (first remove the looted mail #2)!
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2447, qty = 20, gross = 1000, deposit = 60, fee = 50, money = 1010, name = "Item 2447" },
        { id = 2447, qty = 20, gross = 1000, deposit = 60, fee = 50, money = 1010, name = "Item 2447" },
    }
    fire("MAIL_INBOX_UPDATE")
    AutoLootMailItem(1); AutoLootMailItem(2)
    sales = rawRows("AH_SELL")
    check(#sales == 4, "rapid batch AutoLootMailItem(1) + AutoLootMailItem(2) before MAIL_INBOX_UPDATE records both: got " .. #sales)
    -- Also test removing first identical mail while an unrelated new mail arrives (keeping total inbox count == 2)!
    mail = {
        { id = 2447, qty = 20, gross = 1000, deposit = 60, fee = 50, money = 1010, name = "Item 2447" },
        { id = 2448, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2448" },
    }
    -- Wait: simulate fresh pair first:
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2449, qty = 10, gross = 800, deposit = 30, fee = 40, money = 790, name = "Item 2449" },
        { id = 2449, qty = 10, gross = 800, deposit = 30, fee = 40, money = 790, name = "Item 2449" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 5, "first 2449 sale recorded")
    -- Remove first 2449 AND add unrelated 2448 at end so inbox count stays 2!
    table.remove(mail, 1)
    mail[#mail + 1] = { id = 2448, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2448" }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 6, "second 2449 sale recorded even when unrelated arrival kept inbox count == 2")
    -- Also test partial settlement: collect BOTH identical mails (1 and 2), settle ONLY mail 1, then repeat hook on remaining slot 1 -> NO duplicate!
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2450, qty = 5, gross = 600, deposit = 20, fee = 30, money = 590, name = "Item 2450" },
        { id = 2450, qty = 5, gross = 600, deposit = 20, fee = 30, money = 590, name = "Item 2450" },
    }
    fire("MAIL_INBOX_UPDATE")
    AutoLootMailItem(1); AutoLootMailItem(2)
    check(#rawRows("AH_SELL") == 8, "both 2450 mails recorded on rapid batch loot")
    table.remove(mail, 1); fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 8, "partial settlement of first 2450 mail preserves second mail consumed identity without duplicating")
    -- Also test reverse order: collect slot 2 FIRST, refresh unchanged inbox before money disappears -> slot 2 stays consumed (no dup) AND slot 1 still records!
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2451, qty = 5, gross = 700, deposit = 20, fee = 35, money = 685, name = "Item 2451" },
        { id = 2451, qty = 5, gross = 700, deposit = 20, fee = 35, money = 685, name = "Item 2451" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(2); fire("CLOSE_INBOX_ITEM", 2)
    check(#rawRows("AH_SELL") == 9, "collecting slot 2 first records one 2451 sale")
    fire("MAIL_INBOX_UPDATE") -- unchanged refresh before slot 2 money disappears!
    TakeInboxMoney(2); fire("CLOSE_INBOX_ITEM", 2)
    check(#rawRows("AH_SELL") == 9, "repeating slot 2 after unchanged refresh does NOT duplicate")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 10, "collecting slot 1 after slot 2 + unchanged refresh records the remaining 2451 sale")
    -- Also test 3 identical mails: collect slots 1 and 3, then settle slot 3 ONLY -> repeating slot 1 does NOT duplicate AND slot 2 still records!
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2452, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, days = 29.9, name = "Item 2452" },
        { id = 2452, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, days = 29.8, name = "Item 2452" },
        { id = 2452, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, days = 29.7, name = "Item 2452" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); TakeInboxMoney(3)
    check(#rawRows("AH_SELL") == 12, "collecting slots 1 and 3 of 2452 records 2 sales")
    table.remove(mail, 3); fire("MAIL_INBOX_UPDATE") -- settle slot 3 ONLY!
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 12, "repeating slot 1 after slot 3 settled does NOT duplicate")
    TakeInboxMoney(2); fire("CLOSE_INBOX_ITEM", 2)
    check(#rawRows("AH_SELL") == 13, "collecting slot 2 after slot 3 settled records the 3rd 2452 sale")
    -- Also test 3 identical mails: collect slots 1 and 3, then remove slot 1 -> untouched slot 2 shifts to slot 1 and MUST record, while old slot 3 (now slot 2) stays consumed!
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2453, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2453" },
        { id = 2453, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2453" },
        { id = 2453, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2453" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); TakeInboxMoney(3)
    check(#rawRows("AH_SELL") == 15, "collecting slots 1 and 3 of 2453 records 2 sales")
    table.remove(mail, 1); fire("MAIL_INBOX_UPDATE") -- remove slot 1 (FIFO settlement)!
    TakeInboxMoney(2); fire("CLOSE_INBOX_ITEM", 2) -- old slot 3 is now slot 2 -> must NOT duplicate!
    check(#rawRows("AH_SELL") == 15, "repeating shifted slot 2 (was slot 3) does NOT duplicate")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1) -- old untouched slot 2 is now slot 1 -> MUST record!
    check(#rawRows("AH_SELL") == 16, "collecting shifted untouched slot 1 (was slot 2) records the 3rd 2453 sale")
    -- Also test repeated MAIL_INBOX_UPDATE + MAIL_CLOSED + MAIL_SHOW after partial removal does NOT retire remaining pending entry!
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2454, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2454" },
        { id = 2454, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2454" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); TakeInboxMoney(2)
    check(#rawRows("AH_SELL") == 18, "collecting both 2454 mails records 2 sales")
    table.remove(mail, 1)
    fire("MAIL_INBOX_UPDATE"); fire("MAIL_INBOX_UPDATE"); fire("MAIL_INBOX_UPDATE")
    fire("MAIL_CLOSED"); fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 18, "reopening mailbox after repeated inbox updates does NOT re-record unremoved 2nd mail")
    -- Also test: loot an invoice leaving its empty shell (money=0) while a brand-new identical invoice arrives (money=555) -> new invoice MUST record (both live and after relog)!
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2455, qty = 5, gross = 600, deposit = 10, fee = 30, money = 580, name = "Item 2455" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1)
    check(#rawRows("AH_SELL") == 19, "first 2455 sale recorded")
    -- Slot 1 turns into empty shell (money=0) AND a new identical 2455 arrives at slot 2!
    mail[1].money = 0
    mail[2] = { id = 2455, qty = 5, gross = 600, deposit = 10, fee = 30, money = 580, name = "Item 2455" }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(2)
    check(#rawRows("AH_SELL") == 20, "new identical 2455 invoice arriving alongside empty shell records properly")
    -- Also test: two identical invoices present, collect slot 1, then MAIL_CLOSED + MAIL_SHOW BEFORE slot 1 money disappears -> repeating slot 1 does NOT duplicate!
    mail = {}
    fire("MAIL_INBOX_UPDATE")
    mail = {
        { id = 2456, qty = 5, gross = 600, deposit = 10, fee = 30, money = 580, name = "Item 2456" },
        { id = 2456, qty = 5, gross = 600, deposit = 10, fee = 30, money = 580, name = "Item 2456" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1)
    check(#rawRows("AH_SELL") == 21, "first 2456 sale recorded")
    fire("MAIL_CLOSED"); fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 21, "closing/reopening mailbox before money disappears preserves slot 1 consumed identity")
    TakeInboxMoney(2)
    check(#rawRows("AH_SELL") == 22, "slot 2 of 2456 still records after close/reopen")
    -- Also test temporarily unreadable mail (`RETRIEVING_DATA`): preserves consumed state and does NOT retire seenMail!
    _G.RETRIEVING_DATA = "Retrieving data"
    mail = { { id = 2457, qty = 5, gross = 600, deposit = 10, fee = 30, money = 580, name = "Item 2457" } }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1)
    check(#rawRows("AH_SELL") == 23, "2457 sale recorded once")
    mail[1].subject = RETRIEVING_DATA
    fire("MAIL_INBOX_UPDATE")
    mail[1].subject = "Auction successful"
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 23, "temporarily unreadable mail does NOT duplicate on restore")
    -- Also test > 50 identical invoices (55 identical sales + relog): NO 50-occurrence cap!
    mail = {}; fire("MAIL_INBOX_UPDATE")
    for k = 1, 55 do
        mail = { { id = 2458, qty = 1, gross = 200, deposit = 10, fee = 10, money = 200, name = "Item 2458" } }
        fire("MAIL_INBOX_UPDATE")
        TakeInboxMoney(1)
        if k < 55 then mail = {}; fire("MAIL_INBOX_UPDATE") end
    end
    check(#rawRows("AH_SELL") == 23 + 55, "all 55 identical sales recorded: got " .. (#rawRows("AH_SELL") - 23))
    reloadCapture(true); fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == 23 + 55, "55th identical sale stays deduplicated after relog without 50-cap")
    -- Astra probe 1: fully loot/remove identical pair, then repeat with a second identical pair where one settles first -> remaining mail MUST record!
    local baseCount = #rawRows("AH_SELL")
    mail = {
        { id = 2459, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2459" },
        { id = 2459, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2459" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); TakeInboxMoney(2)
    mail = {}; fire("MAIL_INBOX_UPDATE") -- both fully removed (`gone = true` x 2)
    check(#rawRows("AH_SELL") == baseCount + 2, "first pair of 2459 recorded 2 sales")
    mail = {
        { id = 2459, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2459" },
        { id = 2459, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2459" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1)
    check(#rawRows("AH_SELL") == baseCount + 3, "first mail of second 2459 pair recorded")
    table.remove(mail, 1); fire("MAIL_INBOX_UPDATE") -- slot 1 settles, untouched slot 2 shifts to slot 1!
    TakeInboxMoney(1)
    check(#rawRows("AH_SELL") == baseCount + 4, "second mail of second 2459 pair recorded despite historical gone entries")
    -- Astra probe 2: with two identical invoices + unrelated slot 3, loot slot 1, make slot 3 unreadable (`RETRIEVING_DATA`), refresh, repeat hook on slot 1 -> NO duplicate, and slot 2 still records!
    mail = {
        { id = 2460, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2460" },
        { id = 2460, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2460" },
        { id = 2461, qty = 1, gross = 100, deposit = 5, fee = 5, money = 100, name = "Item 2461" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1)
    check(#rawRows("AH_SELL") == baseCount + 5, "first 2460 recorded")
    mail[3].subject = RETRIEVING_DATA
    fire("MAIL_INBOX_UPDATE") -- unrelated slot 3 temporarily unreadable!
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == baseCount + 5, "repeating slot 1 while unrelated slot 3 is unreadable does NOT duplicate")
    mail[3].subject = "Auction successful"
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == baseCount + 5, "repeating slot 1 after slot 3 restores still does NOT duplicate")
    TakeInboxMoney(2)
    check(#rawRows("AH_SELL") == baseCount + 6, "slot 2 of 2460 records cleanly")
    -- Also test rapid batch looting of second pair (TakeInboxMoney(1) + TakeInboxMoney(2) before update) followed by partial settlement (`raw = 2 -> 1`)!
    mail = {
        { id = 2459, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2459" },
        { id = 2459, qty = 5, gross = 500, deposit = 20, fee = 25, money = 495, name = "Item 2459" },
    }
    fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); TakeInboxMoney(2)
    check(#rawRows("AH_SELL") == baseCount + 8, "third pair of 2459 rapid batch looted")
    table.remove(mail, 1); fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == baseCount + 8, "remaining unremoved slot of third pair stays deduplicated")
    reloadCapture(true); fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
    TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
    check(#rawRows("AH_SELL") == baseCount + 8, "remaining unremoved slot of third pair stays deduplicated across relog")
end)

test("R4 historical tsm-flagged rows do not close live open lots or pollute return pool", function()
    local char, econ = current()
    post(2447, 20, 100); advanceTime(1)
    check(#Store.Lots(char, 2447) == 1 and Store.Lots(char, 2447)[1].qty == 20, "live open lot present before historical replay")
    local cutoff = MerchantMasterLedgerDB.stats.firstLive[char]
    Store.Append({ char = char, econ = econ, type = "AH_BUY", itemID = 2447, qty = 20, unit = 15, total = -300, time = cutoff - 86400, where = "Auction House", extra = { tsm = 1 } })
    Store.Append({ char = char, econ = econ, type = "AH_SELL", itemID = 2447, qty = 10, unit = 80, total = 760, time = cutoff - 43200, where = "Auction House", extra = { tsm = 1, gross = 800, fee = 40 } })
    Store.Rebuild()
    local lots = Store.Lots(char, 2447)
    check(#lots == 1 and lots[1].qty == 20 and lots[1].deposit == 60, "live open lot untouched by historical tsm-flagged rows")
    local retPool = MerchantMasterLedgerDB.ret[char] and MerchantMasterLedgerDB.ret[char][2447] or {}
    check(#retPool == 0, "historical rows did not enter live relist pool")
    local sellRows = rawRows("AH_SELL")
    check(#sellRows == 1 and sellRows[1].cogs == 150, "historical sale used chronological buy basis (10 * 15c = 150c)")
end)

test("R4 cancelling specific auctionID closes matching lot deposit instead of oldest FIFO", function()
    local char = current()
    -- Lot 1: auctionID 101, deposit 20c, unit 50c; Lot 2: auctionID 202, deposit 90c, unit 120c
    Store.Append({ type = "AH_POST", itemID = 2447, qty = 10, unit = 50, total = -20, extra = { auctionID = 101, name = "Item 2447" } })
    Store.Append({ type = "AH_POST", itemID = 2447, qty = 10, unit = 120, total = -90, extra = { auctionID = 202, name = "Item 2447" } })
    local oldOwned = C_AuctionHouse.GetOwnedAuctionInfo
    C_AuctionHouse.GetOwnedAuctionInfo = function(idx)
        if idx == 1 then return { auctionID = 202, itemID = 2447, quantity = 10, unitPrice = 120, buyoutAmount = 1200 } end
    end
    C_AuctionHouse.CancelAuction(202)
    fire("AUCTION_CANCELED", 202)
    C_AuctionHouse.GetOwnedAuctionInfo = oldOwned
    local c = exactly("AH_CANCEL", 1)
    check(c.extra.depLost == 90, "cancelling auction 202 loses 90c deposit, not 20c oldest lot (got " .. tostring(c.extra.depLost) .. ")")
    local lots = Store.Lots(char, 2447)
    check(#lots == 1 and lots[1].auctionID == 101 and lots[1].deposit == 20, "lot 101 remains open intact")
    -- Cancelling an untracked pre-install auction (auctionID 999, unitPrice 300) must NOT close lot 101!
    C_AuctionHouse.GetOwnedAuctionInfo = function(idx)
        if idx == 1 then return { auctionID = 999, itemID = 2447, quantity = 10, unitPrice = 300, buyoutAmount = 3000 } end
    end
    C_AuctionHouse.CancelAuction(999)
    fire("AUCTION_CANCELED", 999)
    C_AuctionHouse.GetOwnedAuctionInfo = oldOwned
    lots = Store.Lots(char, 2447)
    check(#lots == 1 and lots[1].auctionID == 101 and lots[1].deposit == 20, "untracked cancel leaves tracked lot 101 intact")
    -- Also when both a priced unassigned lot (unit=50) and a zero-price unassigned lot (unit=0) exist, unmatched cancel at unit=300 closes ONLY the zero-price lot!
    Store.Append({ type = "AH_POST", itemID = 2448, qty = 5, unit = 50, total = -40, extra = { name = "Item 2448" } })
    Store.Append({ type = "AH_POST", itemID = 2448, qty = 5, unit = 0, total = -10, extra = { name = "Item 2448" } })
    Store.Append({ type = "AH_CANCEL", itemID = 2448, qty = 5, unit = 300, total = 0, extra = { auctionID = 888, unitPrice = 300 } })
    local lots48 = Store.Lots(char, 2448)
    check(#lots48 == 1 and lots48[1].unit == 50 and lots48[1].deposit == 40, "unmatched cancel closes only zero-unit fallback lot, preserving priced lot")
    -- Also test live post confirmed by PLAYER_MONEY BEFORE AUCTION_HOUSE_AUCTION_CREATED(id): auctionID still attaches so cancelling older same-price auction closes older deposit!
    mockAuctionItem = 2449; bag[2449] = 40
    local loc = ItemLocation:CreateFromBagAndSlot(0, 1)
    mockDeposit = 25; C_AuctionHouse.PostCommodity(loc, 1, 10, 80); mockMoney = mockMoney - 25; fire("PLAYER_MONEY"); fire("AUCTION_HOUSE_AUCTION_CREATED", 501)
    mockDeposit = 95; C_AuctionHouse.PostCommodity(loc, 1, 10, 80); mockMoney = mockMoney - 95; fire("PLAYER_MONEY"); fire("AUCTION_HOUSE_AUCTION_CREATED", 502)
    C_AuctionHouse.GetOwnedAuctionInfo = function(idx)
        if idx == 1 then return { auctionID = 501, itemID = 2449, quantity = 10, unitPrice = 80, buyoutAmount = 800 } end
    end
    C_AuctionHouse.CancelAuction(501); fire("AUCTION_CANCELED", 501)
    C_AuctionHouse.GetOwnedAuctionInfo = oldOwned
    local lots49 = Store.Lots(char, 2449)
    check(#lots49 == 1 and lots49[1].auctionID == 502 and lots49[1].deposit == 95, "PLAYER_MONEY confirmation still bound auctionID 501/502 so cancelling 501 left 502 intact")
end)

test("R4 character filter isolates Char A vs Char B in same economy on Items and Overview", function()
    local charA = "Normal-Horde-Forever-AnalyticsA"
    local charB = "Normal-Horde-Forever-AnalyticsB"
    Store.Append({ char = charA, econ = "Normal-Horde", type = "AH_BUY", itemID = 2447, qty = 10, total = -100 })
    Store.Append({ char = charA, econ = "Normal-Horde", type = "AH_SELL", itemID = 2447, qty = 10, total = 500, extra = { gross = 500, fee = 0 } })
    Store.Append({ char = charB, econ = "Normal-Horde", type = "AH_BUY", itemID = 2448, qty = 10, total = -200 })
    Store.Append({ char = charB, econ = "Normal-Horde", type = "AH_SELL", itemID = 2448, qty = 10, total = 900, extra = { gross = 900, fee = 0 } })
    local itemsA = compute("items", { char = charA }).rows
    local itemsB = compute("items", { char = charB }).rows
    check(#itemsA == 1 and itemsA[1].itemID == 2447 and itemsA[1].profit == 400, "Items filtered to Char A excludes Char B")
    check(#itemsB == 1 and itemsB[1].itemID == 2448 and itemsB[1].profit == 700, "Items filtered to Char B excludes Char A")
    local ovA = compute("overview", { char = charA })
    local ovB = compute("overview", { char = charB })
    check(ovA.kpis.profit == 400 and #ovA.top == 1 and ovA.top[1].itemID == 2447, "Overview filtered to Char A")
    check(ovB.kpis.profit == 700 and #ovB.top == 1 and ovB.top[1].itemID == 2448, "Overview filtered to Char B")
end)

test("R4 recipe array craft-cost fallback, paidBackPct percentage, totalMatched and EstimateBytes perf", function()
    -- 1. RECIPES_BY_OUTPUT array shape ({ rec1 })
    local oldCost, oldRecipes = host.ComputeCraftCost, host.RECIPES_BY_OUTPUT[2447]
    host.RECIPES_BY_OUTPUT[2447] = { { reagents = { { 1, 1 } }, numMade = 1 } }
    host.ComputeCraftCost = function(reagents) return reagents and 75 or nil end
    local cost = Store.EstimateCraftOrMarketCost(2447)
    host.ComputeCraftCost, host.RECIPES_BY_OUTPUT[2447] = oldCost, oldRecipes
    check(cost == 75, "RECIPES_BY_OUTPUT array shape unwraps first recipe")
    -- 2. Recipe paidBackPct renders 50.0% not 0.5%
    local rec = host.RECIPES[1]
    if rec and rec.recipeItemID then
        local out = rec.outputItemID or rec.itemID
        Store.Append({ type = "VENDOR_BUY", itemID = rec.recipeItemID, qty = 1, total = -1000 })
        Store.Append({ type = "AH_BUY", itemID = out, qty = 5, total = -100 })
        Store.Append({ type = "AH_SELL", itemID = out, qty = 5, total = 600, extra = { gross = 600, fee = 0 } })
        local inv = compute("invest").recipes[1]
        check(inv and math.abs(inv.paidBackPct - 0.5) < 0.001, "paidBackPct model ratio is 0.5")
        local rendered = UI.Columns.an_recipes[8].render(inv)
        check(rendered == "50.0%", "paidBackPct renders 50.0%, got " .. tostring(rendered))
    end
    -- 3. Ledger totalMatched > 500 while rows capped at 500
    for i = 1, 520 do append("ADJUST", 0, 0, 1, {}, mockNow - i) end
    local led = compute("ledger")
    check(#led.rows == 500 and led.totalMatched >= 520, "ledger exposes full totalMatched count")
    -- 4. EstimateBytes speed on 365d x 300 items (< 5ms uncached, 0ms cached)
    local char = current()
    for d = 0, 364 do
        local day, items = Store.DayKey(mockNow - d * 86400), {}
        for i = 1, 300 do items[10000 + i] = { sold = 1 } end
        MerchantMasterLedgerDB.roll[day] = { [char] = items }
    end
    Store.version = Store.version + 1
    local t0 = realOS.clock() * 1000
    local bytes1 = Store.EstimateBytes()
    local dt1 = realOS.clock() * 1000 - t0
    local t1 = realOS.clock() * 1000
    local bytes2 = Store.EstimateBytes()
    local dt2 = realOS.clock() * 1000 - t1
    print(string.format("MEASURE EstimateBytes uncached=%.3f ms cached=%.3f ms bytes=%d", dt1, dt2, bytes1))
    check(bytes1 == bytes2 and bytes1 > 100000 and dt1 <= 15 * ciScale and dt2 <= 1 * ciScale, "EstimateBytes fast & cached")
end)

test("R5 expandable wealth breakdown categories, bound/gear valuation, offline alt fallback and UI expand/collapse", function()
    local charA = current()
    local charB = "Normal-Horde-Forever-AltThe"
    -- Set up market prices + vendor prices + bound/gear/mail/bank items on active char + offline alt
    mockTSMPrices.dbminbuyout[2447], mockTSMPrices.dbmarket[2447], mockTSMPrices.dbnumauctions[2447] = 500, 500, 12 -- Peacebloom: 5s AH
    mockTSMPrices.dbminbuyout[9991], mockTSMPrices.dbmarket[9991], mockTSMPrices.dbnumauctions[9991] = 25000, 25000, 0 -- Unlisted w/ region avg
    local oldGetVendor, oldMarket, oldListed, oldSellable = host.GetVendorSellPrice, host.GetItemMarketPrice, host.GetNumListed, host.IsItemSellable
    host.GetVendorSellPrice = function(id)
        if id == 2447 then return 25 end
        if id == 7001 then return 420 end -- Equipped Leather Vest (vendor 4s 20c)
        if id == 7002 then return 180 end -- Bound Bag Item (vendor 1s 80c)
        if id == 9991 then return 60 end -- Unlisted item (vendor 60c)
        return 0
    end
    host.GetItemMarketPrice = function(id)
        if id == 2447 then return 500, "Live AH" end
        if id == 7001 then return 80000, "Live AH" end -- even if AH has price, gear must be vendor!
        if id == 7002 then return 50000, "Live AH" end -- bound bag item must be vendor!
        if id == 9991 then return nil, nil end -- unlisted item falls back to vendor!
        if id == 8001 then return 3700, "Saved AH" end -- Shadow Protection Writ
        return nil, nil
    end
    host.GetNumListed = function(id)
        if id == 9991 then return 0 end
        return 5
    end
    host.IsItemSellable = function(id) return id ~= 6948 end -- Hearthstone unsellable
    MerchantMasterDB.itemIDs = MerchantMasterDB.itemIDs or {}
    MerchantMasterDB.itemIDs["Peacebloom"] = 2447
    MerchantMasterDB.itemIDs["Explorer Tunic"] = 7001
    MerchantMasterDB.itemIDs["Soulbound Trophy"] = 7002
    MerchantMasterDB.itemIDs["Unlisted Relic"] = 9991
    MerchantMasterDB.itemIDs["Journeyman Pouch"] = 284584
    MerchantMasterDB.itemIDs["Hearthstone"] = 6948
    MerchantMasterDB.itemIDs["Writ: Shadow Prot"] = 8001
    host.app.char.bags = { ["Peacebloom"] = 10, ["Soulbound Trophy"] = 2, ["Unlisted Relic"] = 1, ["Hearthstone"] = 1 }
    host.app.char.boundBags = { ["Soulbound Trophy"] = 2 }
    host.app.char.bank = { ["Journeyman Pouch"] = 2 }
    host.app.char.boundBank = {}
    host.app.char.mail = { ["Peacebloom"] = 4 }
    host.app.char.bought = {}
    host.app.char.gear = { ["Explorer Tunic"] = 1 }
    local oldScanGear = host.app.scanGear
    host.app.scanGear = nil -- preserve mock gear table above
    Store.Append({ char = charA, econ = "Normal-Horde", type = "AH_POST", itemID = 2447, qty = 5, unit = 600, total = -20 })
    mockMoney = 27076
    Capture.QueueWealthSnapshot({ sync = true })

    -- Offline alt in MerchantMasterDB.chars with legacy snapshot (no DB.wealth[charB] yet!)
    MerchantMasterDB.chars = MerchantMasterDB.chars or {}
    MerchantMasterDB.chars[charB] = {
        name = "The",
        economy = "Normal-Horde",
        bags = { ["Writ: Shadow Prot"] = 7, ["Hearthstone"] = 1 },
        mail = { ["Peacebloom"] = 3 },
    }
    Store.SaveSnapshot(charB, Store.DayKey(), { gold = 0, items = 7 * 3700 + 3 * 500, listed = 0, econ = "Normal-Horde" })
    Model.Invalidate()

    local ok, err = pcall(function()
        local p = compute("portfolio")
        check(p.categories and #p.categories == 6, "portfolio returns 6 wealth categories")
        local byKey = {}
        for _, cat in ipairs(p.categories) do byKey[cat.catKey] = cat end
        -- Verify charA item valuations:
        -- Bags on charA: 10*500 (5000) + 2*180 bound (360) + 1*60 unlisted (60) + 0 hearthstone = 5420
        -- Bags on charB (offline fallback): 7*3700 (25900) + 0 = 25900 -> total bags = 31320
        check(byKey.gold.total == 27076, "Liquid Gold category matches 27076c, got " .. tostring(byKey.gold.total))
        check(byKey.bags.total == 31320, "Bags category values tradeable at market, bound at vendor, unlisted TSM avg at vendor, plus offline alt, got " .. tostring(byKey.bags.total))
        check(byKey.bank.total == 2 * 7500, "Bank category values 2x Journeyman Coin Pouch at Dec 8 Pouch Avg (15000c), got " .. tostring(byKey.bank.total))
        check(byKey.mail.total == (4 + 3) * 500, "Mail category combines charA (4) + offline alt charB (3) mail items (3500c), got " .. tostring(byKey.mail.total))
        check(byKey.gear.total == 420, "Equipped Gear strictly valued at vendor sell price (420c, never 80000c AH), got " .. tostring(byKey.gear.total))
        check(byKey.listed.total == 5 * 500, "Listed on AH category values open lot at conservative market price (2500c vs 3000c ask), got " .. tostring(byKey.listed.total))
        check(byKey.listed.items[1] and byKey.listed.items[1].listedUnit == 600 and byKey.listed.items[1].listedTotal == 3000,
            "Listed on AH item preserves raw listedUnit/listedTotal alongside conservative valuation")

        -- Verify CharShort reads MerchantMasterDB.chars[charB].name
        check(Model.CharShort(charB) == "The (Normal/Horde)", "CharShort formats offline alt cleanly")

        -- Verify UI rendering, [+] / [-] expand/collapse, and View switcher
        MerchantMasterDB.anPortfolioView = "breakdown"
        UI.expandedWealth = { bags = true, gear = false }
        host.app.panel:Show(); MerchantMasterAPI.SetTab("an_portfolio"); host.app.refresh()
        local view = UI.views.an_portfolio
        check(view.breakdownPane:IsShown() and not view.charsPane:IsShown(), "Wealth Breakdown pane visible by default")
        local rows = view.breakdownTable.scrollBox._dp:GetCollection()
        -- 6 categories + bags children (Peacebloom charA, Writ charB, Soulbound Trophy charA, Unlisted Relic charA, Hearthstone x2)
        check(#rows > 6, "Expanded Bags category renders child item rows below Bags header")
        local gearCatIdx
        for idx, r in ipairs(rows) do
            if r.isCategory and r.catKey == "gear" then gearCatIdx = idx end
        end
        check(gearCatIdx ~= nil and rows[gearCatIdx].expanded == false, "Equipped Gear starts collapsed")
        local renderedCollapsed = UI.Columns.an_wealth[1].render(rows[gearCatIdx])
        check(renderedCollapsed:find("[+]", 1, true) ~= nil and renderedCollapsed:find("Equipped Gear", 1, true) ~= nil, "Collapsed category renders [+] Equipped Gear")

        -- Simulate clicking the Equipped Gear row to expand it
        UI.expandedWealth.gear = true; host.app.refresh()
        local rows2 = view.breakdownTable.scrollBox._dp:GetCollection()
        check(#rows2 == #rows + 1, "Expanding Equipped Gear adds Explorer Tunic child row")
        local gearAfter
        for idx, r in ipairs(rows2) do
            if r.isCategory and r.catKey == "gear" then gearAfter = idx end
        end
        check(rows2[gearAfter].expanded == true and rows2[gearAfter + 1].name == "Explorer Tunic" and rows2[gearAfter + 1].basis == "Vendor (Gear)",
            "Child item appears directly under [-] Equipped Gear with Vendor (Gear) basis")

        -- Switch to By Character view
        MerchantMasterDB.anPortfolioView = "chars"; host.app.refresh()
        check(not view.breakdownPane:IsShown() and view.charsPane:IsShown(), "Switching anPortfolioView to chars shows character table")
        MerchantMasterDB.anPortfolioView = "breakdown"

        -- Verify cross-economy UI selection isolation + synthetic alt reconciliation + cold-cache item load resnapshot
        host.GetItemMarketPrice = function(id)
            local econ = MerchantMasterDB.economy or "Normal-Horde"
            if id == 2447 then return (econ == "PvP-Alliance") and 99999 or 500, "Saved AH" end
            if id == 8001 then return 3700, "Saved AH" end
            return nil, nil
        end
        MerchantMasterDB.economy = "PvP-Alliance"
        Capture.QueueWealthSnapshot({ sync = true })
        check(MerchantMasterDB.economy == "PvP-Alliance", "QueueWealthSnapshot restores selected UI economy")
        check(MerchantMasterLedgerDB.wealth[charA].cats.bags[1].unit == 500, "CharA bag item valued at Normal-Horde 500c despite UI viewing PvP-Alliance")
        MerchantMasterDB.economy = "Normal-Horde"

        -- Synthetic offline alt with stale s.items reconciles latestTotal and byChar
        Store.SaveSnapshot(charB, Store.DayKey(), { gold = 0, items = 999999, listed = 0, econ = "Normal-Horde" })
        Model.Invalidate()
        local pSync = compute("portfolio")
        local sumChars = 0
        for _, bc in ipairs(pSync.byChar) do sumChars = sumChars + bc.total end
        check(pSync.latestTotal == sumChars and pSync.latestTotal < 200000, "Synthetic offline alt reconciles stale legacy snapshot total with itemized total")

        -- Cold-cache nil vendor price queues GET_ITEM_INFO_RECEIVED resnapshot
        local coldLoaded = false
        host.GetVendorSellPrice = function(id)
            if id == 7001 then return coldLoaded and 420 or nil end
            if id == 7002 then return 180 end
            if id == 9991 then return 60 end
            return 0
        end
        Capture.QueueWealthSnapshot({ sync = true })
        check(Capture._pendingItemIDs and Capture._pendingItemIDs[7001] == true, "Cold-cache gear item registered in _pendingItemIDs")
        coldLoaded = true
        Capture.frame:GetScript("OnEvent")(Capture.frame, "GET_ITEM_INFO_RECEIVED", 7001, true)
        advanceTime(3.0)
        check(MerchantMasterLedgerDB.wealth[charA].cats.gear[1].total == 420, "GET_ITEM_INFO_RECEIVED resnapshots cold-cache gear at 420c vendor value")
    end)

    host.GetVendorSellPrice, host.GetItemMarketPrice, host.GetNumListed, host.IsItemSellable = oldGetVendor, oldMarket, oldListed, oldSellable
    host.app.scanGear = oldScanGear
    MerchantMasterDB.chars[charB] = nil
    MerchantMasterLedgerDB.snaps[charB] = nil
    MerchantMasterLedgerDB.wealth[charB] = nil
    if MerchantMasterLedgerDB.inventory then MerchantMasterLedgerDB.inventory[charB] = nil end
    if MerchantMasterLedgerDB.stats and MerchantMasterLedgerDB.stats.chars then
        MerchantMasterLedgerDB.stats.chars[charB] = nil
    end
    Model.Invalidate()
    check(ok, tostring(err))
end)

test("R6 mailbox pre-hook, shifted slot rapid loot, live listed sync, AH owned sync, TSM catch-up and confirmed Writ turn-ins", function()
    local char, econ = current()
    local oldGetInvoice = _G.GetInboxInvoiceInfo
    local oldTakeMoney = _G.TakeInboxMoney
    local oldGetMapInfo = _G.C_Map.GetMapInfo
    local oldGetNextWp = _G.C_QuestLog.GetNextWaypoint
    local oldGetQuestsOnMap = _G.C_QuestLog.GetQuestsOnMap
    local oldNumOwned = _G.C_AuctionHouse.GetNumOwnedAuctions
    local oldOwnedInfo = _G.C_AuctionHouse.GetOwnedAuctionInfo

    local oldMarketFn = host.GetItemMarketPrice
    host.GetItemMarketPrice = function(id)
        if id == 7374 then return 8990, "Live AH" end
        if id == 6371 then return 500, "Live AH" end
        return oldMarketFn and oldMarketFn(id) or nil
    end
    local ok, err = pcall(function()
        -- 1. Post 2x Dusky Leather Armor (7374) and 1x Fire Oil (6371), verify live Listed on AH = 3 items
        Store.AddBasis(econ, 7374, 2, 6544)
        Store.AddBasis(econ, 6371, 1, 200)
        Store.Append({ type = "AH_POST", char = char, econ = econ, itemID = 7374, qty = 1, unit = 8990, total = -140, where = "Auction House", extra = { deposit = 140, unitPrice = 8990, auctionID = 63662330 } })
        Store.Append({ type = "AH_POST", char = char, econ = econ, itemID = 7374, qty = 1, unit = 8990, total = -140, where = "Auction House", extra = { deposit = 140, unitPrice = 8990, auctionID = 63663546 } })
        Store.Append({ type = "AH_POST", char = char, econ = econ, itemID = 6371, qty = 1, unit = 500, total = -20, where = "Auction House", extra = { deposit = 20, unitPrice = 500, auctionID = 63669999 } })
        Model.Invalidate()
        local pBefore = compute("portfolio")
        check(pBefore.latestListed == (8990 + 8990 + 500), "Portfolio Listed on AH immediately reflects 3 live open lots")

        -- 2. Simulate Blizzard C TakeInboxMoney clearing money=0 inside C AND rapid Open-All shifting Slot 2 -> Slot 1 without MAIL_INBOX_UPDATE
        -- Also simulate empty player="" at MAIL_SHOW streaming to "BuyerOne" / "BuyerTwo" at TakeInboxMoney!
        mail = {
            { id = 6371, name = "Fire Oil", qty = 1, gross = 500, deposit = 20, fee = 25, money = 495, invoice = "seller", buyer = "", subject = "Auction successful: Fire Oil" },
            { id = 7374, name = "Dusky Leather Armor", qty = 1, gross = 8990, deposit = 140, fee = 449, money = 8681, invoice = "seller", buyer = "", subject = "Auction successful: Dusky Leather Armor" },
            { id = 0, name = "", qty = 0, money = 0, invoice = "", sender = "Guildie", subject = "" }, -- empty subject player mail must NOT poison cacheMail!
        }
        _G.GetInboxInvoiceInfo = function(i)
            local m = mail[i]; if not m or m.invoice == "" then return end
            return m.invoice or "seller", m.name, m.buyer or "", m.gross, m.gross, m.deposit or 0, m.fee or 0, 0, 0, 0, m.qty or 1, true
        end
        -- Reinstall pre-hook around simulated C TakeInboxMoney that strips money immediately
        _G.__MMAnalyticsMailPreHooked = nil
        _G.TakeInboxMoney = function(i)
            if mail[i] then mockMoney=mockMoney+(mail[i].money or 0); mail[i].money = 0 end
        end
        Capture.InstallHooks()

        fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
        -- Async buyer name arrives before click
        mail[1].buyer = "BuyerOne"
        mail[2].buyer = "BuyerTwo"
        -- Loot Slot 1 (Fire Oil); C strips money=0; mail shifts Slot 2 -> Slot 1 immediately (Open All Mail behavior)
        _G.TakeInboxMoney(1)
        table.remove(mail, 1)
        -- Loot shifted Slot 1 (Dusky Leather Armor) BEFORE any MAIL_INBOX_UPDATE!
        _G.TakeInboxMoney(1)
        fire("CLOSE_INBOX_ITEM", 1)
        advanceTime(0.5)

        local sellRows = rawRows("AH_SELL")
        check(#sellRows == 2, "Both shifted rapid-looted mailbox sales recorded via pre-hook despite C clearing money")
        check(sellRows[1].itemID == 6371 and sellRows[2].itemID == 7374, "Fire Oil and Dusky Leather Armor both captured with exact itemIDs")
        check(sellRows[2].extra.buyer == "BuyerTwo", "Async streamed buyer name preserved without breaking dedupe fingerprint")
        check(#Store.Lots(char, 7374) == 1, "Dusky Leather Armor open lots dropped from 2 to 1 immediately")
        Model.Invalidate()
        local pAfter = compute("portfolio")
        check(pAfter.latestListed == 8990, "Portfolio Listed on AH immediately updates from 2x to 1x Dusky Leather Armor (8990c)")

        -- 3. Verify Store.ReconcileTSMSales is removed in standalone mode
        check(Store.ReconcileTSMSales == nil, "Legacy Store.ReconcileTSMSales removed in pure standalone mode")

        -- 4. Verify Capture.SyncOwnedAuctions prunes phantom open lots when AH is open and mailbox has no pending AH mail
        Store.Append({ type = "AH_POST", char = char, econ = econ, itemID = 2447, qty = 5, unit = 100, total = -15, where = "Auction House", time = mockNow - 120, extra = { deposit = 15, unitPrice = 100, auctionID = 888001 } })
        check(#Store.Lots(char, 2447) == 1, "Phantom lot staged before AH sync")
        mail = {}
        _G.AuctionHouseFrame = { IsShown = function() return true end }
        _G.HasNewMail = function() return false end
        _G.C_AuctionHouse.GetNumOwnedAuctions = function() return 0 end
        _G.C_AuctionHouse.GetOwnedAuctionInfo = function() return nil end
        Capture.visitedMailboxThisSession = true
        local pruned = Capture.SyncOwnedAuctions()
        check(pruned == 5 and #Store.Lots(char, 2447) == 0, "SyncOwnedAuctions prunes missing lot when AH owned list is empty and mailbox is clear")
        _G.AuctionHouseFrame = nil

        -- 5. Only a completed turn-in may persist a learned destination.
        MerchantMasterDB.learnedWritZones = {}
        local mapCalls = 0
        _G.C_QuestLog.GetNextWaypoint = function() mapCalls = mapCalls + 1; return 1428, 0.652, 0.241 end
        _G.C_QuestLog.GetQuestsOnMap = function() mapCalls = mapCalls + 1; return { { questID = 94330, x = 0.409, y = 0.28 } } end
        check(not Capture.frame._events.QUEST_ACCEPTED, "Capture does not register QUEST_ACCEPTED")
        check(Capture.LearnWritZoneFromQuest == nil, "Quest-accept location learner is removed")
        fire("QUEST_ACCEPTED", 1, 94330)
        advanceTime(1)
        check(MerchantMasterDB.learnedWritZones[264130] == nil and mapCalls == 0,
            "Accepting Darkrune Gauntlets does not persist or query waypoint locations")

        mockZone = "Burning Steppes"
        _G.UnitName = function(u) return u == "npc" and "Tinkee Steamboil" or playerShort end
        mockQuest = 94330
        GetQuestReward(1)
        fire("QUEST_TURNED_IN", 94330, 0, 0)
        _G.UnitName = oldUnitName
        local lwTurnin = MerchantMasterDB.learnedWritZones[264130]
        check(lwTurnin and lwTurnin.zone == "Burning Steppes" and lwTurnin.subzone == "Test Camp"
            and lwTurnin.npc == "Tinkee Steamboil" and lwTurnin.x == 50 and lwTurnin.y == 50
            and lwTurnin.source == "turnin" and lwTurnin.at == mockNow,
            "Completed turn-in persists exact zone, subzone, NPC, coordinates and timestamp")
        local writ
        for _, entry in ipairs(host.WRITS) do if entry.itemID == 264130 then writ = entry; break end end
        local learnedZone, learnedSource = host.GetWritZoneInfo(writ)
        check(learnedZone == "Burning Steppes" and learnedSource == "learned", "Confirmed turn-in resolves as learned")

        local synthetic = { zone = "Synthetic Vale", npc = "Fixture", source = "synthetic" }
        local zones = { [264130] = lwTurnin, [900001] = { zone = "Badlands", source = "quest_accept" },
            [900002] = { zone = "Dustwallow Marsh", source = "bettermaps" },
            [900003] = { zone = "Mulgore", source = "quest_accept" },
            [900004] = synthetic, [900005] = { source = "bettermaps" } }
        MerchantMasterDB.learnedWritZones = zones
        check(host.SanitizeLearnedWritZones == Capture.SanitizeLearnedWritZones, "Sanitizer is exported on the host namespace")
        check(Capture.SanitizeLearnedWritZones(zones), "Sanitizer removes unconfirmed sources in every zone and unknown IDs")
        check(zones[900001] == nil and zones[900002] == nil and zones[900003] == nil and zones[900005] == nil,
            "Both stale source types are removed even without a zone")
        check(zones[264130] == lwTurnin and zones[900004] == synthetic, "Sanitizer preserves completed turn-ins and synthetic entries")
        check(not Capture.SanitizeLearnedWritZones(zones), "Sanitizer is idempotent")
        zones[900006] = { source = "quest_accept", zone = "Feralas" }
        check(Capture.SyncActiveWritQuests() == 0 and zones[900006] == nil and mapCalls == 0,
            "Compatibility sync only sanitizes and never queries quests")
        zones[264130] = { zone = "Dustwallow Marsh", source = "bettermaps" }
        local staleZone, staleSource = host.GetWritZoneInfo(writ)
        check(staleZone == "Mount Hyjal" and staleSource == "hint", "Zone lookup ignores stale sources before login sanitization")
        zones[900007] = { zone = "Badlands", source = "quest_accept" }
        reloadCapture(true)
        check(zones[264130] == nil and zones[900007] == nil and zones[900004] == synthetic,
            "PLAYER_LOGIN immediately sanitizes stale sources and preserves synthetic data")

    end)

    _G.GetInboxInvoiceInfo = oldGetInvoice
    _G.__MMAnalyticsMailPreHooked = nil
    _G.TakeInboxMoney = oldTakeMoney
    Capture.InstallHooks()
    _G.C_Map.GetMapInfo = oldGetMapInfo
    _G.C_QuestLog.GetNextWaypoint = oldGetNextWp
    _G.C_QuestLog.GetQuestsOnMap = oldGetQuestsOnMap
    _G.C_AuctionHouse.GetNumOwnedAuctions = oldNumOwned
    _G.C_AuctionHouse.GetOwnedAuctionInfo = oldOwnedInfo
    host.GetItemMarketPrice = oldMarketFn
    check(ok, tostring(err))
end)

test("R7 analytics resets only the active route and restores wealth series", function()
	local app = host.app
	local oldTab = app.activeTab
	MerchantMasterDB.anProf, MerchantMasterDB.anGroup, MerchantMasterDB.anMinRarity = "items-prof", "items-prof", 3
	MerchantMasterDB.anLedgerGroup, MerchantMasterDB.anLedgerMinRarity = "alchemy", 4
	app.activeTab = "an_ledger"
	local ledgerFilters = UI.Filters()
	check(ledgerFilters.group == "alchemy" and ledgerFilters.minRarity == 4 and ledgerFilters.prof == nil,
		"Ledger reads its own category and rarity filters")
	UI.ResetFilters()
	ledgerFilters = UI.Filters()
	check(ledgerFilters.group == nil and ledgerFilters.minRarity == nil and MerchantMasterDB.anLedgerGroup == nil
		and MerchantMasterDB.anLedgerMinRarity == nil, "Ledger reset clears stored and effective category and rarity filters")
	check(UI.views.an_ledger.prof:GetText() == "Prof" and UI.views.an_ledger.rarity:GetText() == "Rarity",
		"Ledger reset restores the category and rarity controls")
	check(MerchantMasterDB.anProf == "items-prof" and MerchantMasterDB.anGroup == "items-prof"
		and MerchantMasterDB.anMinRarity == 3, "Ledger reset preserves Items category and rarity selections")
	app.activeTab = "an_items"
	local itemFilters = UI.Filters()
	check(itemFilters.group == "items-prof" and itemFilters.minRarity == 3 and itemFilters.prof == "items-prof",
		"Items continues to use its independent category and rarity filters")
	MerchantMasterDB.anLedgerPreset = "other"
	MerchantMasterDB.anLedgerOffset = 125
	MerchantMasterDB.anPortfolioView = "characters"
	MerchantMasterDB.anInvPriceSource = "basis"
	MerchantMasterDB.anChar, MerchantMasterDB.anPeriod, MerchantMasterDB.anProf = "Mage-Realm", "7d", "alchemy"
	app.activeTab = "an_writs"
	UI.ResetFilters()
	check(MerchantMasterDB.anChar == "all" and MerchantMasterDB.anPeriod == "30d" and MerchantMasterDB.anProf == nil,
		"writ reset clears shared analytics bar filters")
	check(MerchantMasterDB.anLedgerPreset == "other" and MerchantMasterDB.anLedgerOffset == 125,
		"writ reset preserves ledger preferences")
	check(MerchantMasterDB.anPortfolioView == "characters" and MerchantMasterDB.anInvPriceSource == "basis",
		"writ reset preserves portfolio preferences")
	MerchantMasterDB.anWealthSeries = { total = false, gold = false, items = false, listed = false }
	app.activeTab = "an_overview"
	UI.ShowWealthSeriesMenu()
	UI.ResetFilters()
	check(UI.seriesMenu and not UI.seriesMenu:IsShown(), "overview reset closes the open wealth-series picker")
	local series = MerchantMasterDB.anWealthSeries
	check(series.total and series.gold and series.items and series.listed, "overview reset enables every wealth series")
	app.activeTab = oldTab
end)

test("R8 Items source and faction selections do not filter other analytics routes", function()
	local oldTab, oldSource, oldFaction = host.app.activeTab, MerchantMasterDB.anSource, MerchantMasterDB.anFaction
	local oldQuery, queriedFilters = Model.QueryLedger
	host.app.activeTab = "an_items"
	MerchantMasterDB.anSource, MerchantMasterDB.anFaction = "Craft", "Horde"
	local itemFilters = UI.Filters()
	check(itemFilters.source == "Craft" and itemFilters.faction == "Horde", "Items applies its selected source and faction")
	Model.QueryLedger = function(filters, ...)
		queriedFilters = filters
		return oldQuery(filters, ...)
	end
	host.app.activeTab = "an_ledger"
	local ok, err = pcall(UI.Refresh, "an_ledger", host.app.ui.analyticsView)
	Model.QueryLedger = oldQuery
	local ledgerUnfiltered = queriedFilters and queriedFilters.source == nil and queriedFilters.faction == "all"
	local storedSelections = MerchantMasterDB.anSource == "Craft" and MerchantMasterDB.anFaction == "Horde"
	local otherRoutesUnfiltered = true
	for _, tab in ipairs({ "an_overview", "an_portfolio", "an_wealth", "an_invest", "an_recipes", "an_writs", "an_pushes" }) do
		host.app.activeTab = tab
		local filters = UI.Filters()
		otherRoutesUnfiltered = otherRoutesUnfiltered and filters.source == nil and filters.faction == "all"
	end
	host.app.activeTab = "an_items"
	itemFilters = UI.Filters()
	host.app.activeTab, MerchantMasterDB.anSource, MerchantMasterDB.anFaction = oldTab, oldSource, oldFaction
	check(ok, "Ledger refresh completes: " .. tostring(err))
	check(ledgerUnfiltered, "Ledger query ignores hidden Items source and faction selections")
	check(otherRoutesUnfiltered, "Routes without source and faction controls query all sources and factions")
	check(storedSelections and itemFilters.source == "Craft" and itemFilters.faction == "Horde",
		"Returning to Items restores the stored Craft and Horde selections")
end)

test("R7 Overview passes exact copper amounts to the money formatter", function()
	local oldTab, oldCompute = host.app.activeTab, Model.Compute
	local oldPriceDisplayMode = MerchantMasterDB.priceDisplayMode
	local oldMoneyFormatter = host.Theme.FormatMoneyFable
	local captured, fractionalPassedThrough = {}, false
	MerchantMasterDB.priceDisplayMode = "full_fixed"
	local metrics = { profit = -10000, avgDailyProfit = 12345 }
	Model.Compute = function()
		return { kpis = metrics, top = {}, profitByDay = {}, wealth = {},
			topSingleSale = {}, topSingleBuy = {} }
	end
	host.Theme.FormatMoneyFable = function(value, signed)
		captured[#captured + 1] = value
		if value == 49.6 then fractionalPassedThrough = true end
		return oldMoneyFormatter(value, signed)
	end
	host.app.activeTab = "an_overview"
	local ok, err = pcall(UI.Refresh, "an_overview", host.app.ui.analyticsView)
	local rendered = UI.views.an_overview.kpis[1].value:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	MerchantMasterDB.priceDisplayMode = "no_copper"
	metrics.profit, metrics.avgDailyProfit = 0, 49.6
	local fractionalOk, fractionalErr = pcall(UI.Refresh, "an_overview", host.app.ui.analyticsView)
	local fractionalText = UI.views.an_overview.kpis[1].value:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	Model.Compute = oldCompute
	host.Theme.FormatMoneyFable = oldMoneyFormatter
	MerchantMasterDB.priceDisplayMode = oldPriceDisplayMode
	host.app.activeTab = oldTab
	check(ok, "Overview refresh completes with full-fixed money formatting: " .. tostring(err))
	check(captured[1] == -10000 and captured[2] == 12345,
		"Overview formatter receives -10000c and 12345c without pre-rounding")
	check(rendered:find("-01g 00s 00c", 1, true) ~= nil and rendered:find("01g 23s 45c", 1, true) ~= nil,
		"Overview displays -10000c and 12345c with exact full-fixed silver and copper buckets")
	check(fractionalOk, "Overview refresh completes with fractional no-copper average: " .. tostring(fractionalErr))
	check(fractionalPassedThrough and fractionalText:find("Avg/Day 0s", 1, true) ~= nil,
		"49.6c reaches the shared formatter and rounds to 0s in no-copper mode")
end)

test("VC-T1 Ledger craft yield telemetry captures variable rolls without double reagent consumption", function()
	local rec
	for _, r in ipairs(host.RECIPES or {}) do
		if r.spellID == 3946 then rec = r; break end
	end
	check(rec and rec.outputItemID == 4378, "Heavy Dynamite (3946 -> 4378) recipe fixture exists")
	local _, econ = current()
	bag[4377] = 10; bag[2592] = 5
	Store.AddBasis(econ, 4377, 10, 100)
	Store.AddBasis(econ, 2592, 5, 50)
	fire("BAG_UPDATE_DELAYED"); advanceTime(1)

	fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-HD-1", 3946)
	fire("CHAT_MSG_LOOT", "You create: |cffffffff|Hitem:4378:0:0:0:0:0:0:0|h[Heavy Dynamite]|h|r x5.")
	bag[4378] = 5; bag[4377] = 8; bag[2592] = 4
	fire("BAG_UPDATE_DELAYED"); advanceTime(2)

	local craftRow = exactly("CRAFT", 1)
	check(craftRow.qty == 5, "High-roll Heavy Dynamite records qty == 5")
	check(craftRow.extra and craftRow.extra.casts == 1 and craftRow.extra.spellID == 3946,
		"CRAFT extra preserves casts == 1 and spellID == 3946")
	check(Store.Basis(econ, 4377) == 8 and Store.Basis(econ, 2592) == 4,
		"Single cast with roll=5 consumes 1x reagents (2x Powder, 1x Cloth), not 2x")

	local ys = Store.GetCraftYieldStats(3946)
	check(ys and ys.casts == 1 and ys.totalOutput == 5 and ys.minSeen == 5 and ys.maxSeen == 5
		and ys.hist and ys.hist[5] == 1, "CraftYieldStats tracks casts, totalOutput, minSeen, maxSeen, and hist")
	approxEq(ys.avg, 5.0, 0.001, "Single 5x roll gives measured avg 5.0")
end)

test("VC-T2 Ledger craft yield histogram survives Rebuild and ignores zero-bag-rise loot chat", function()
	local _, econ = current()
	local rolls = { 1, 2, 2, 3, 3, 3, 4, 4, 5, 2 }
	local powderQty, clothQty, dynamiteQty = 20, 10, 0
	bag[4377] = powderQty; bag[2592] = clothQty; bag[4378] = 0
	Store.AddBasis(econ, 4377, powderQty, powderQty * 10)
	Store.AddBasis(econ, 2592, clothQty, clothQty * 5)
	fire("BAG_UPDATE_DELAYED"); advanceTime(1)

	for idx, roll in ipairs(rolls) do
		fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-HD-V-" .. idx, 3946)
		local suffix = (roll > 1) and (" x" .. roll .. ".") or "."
		fire("CHAT_MSG_LOOT", "You create: |cffffffff|Hitem:4378:0:0:0:0:0:0:0|h[Heavy Dynamite]|h|r" .. suffix)
		powderQty = powderQty - 2
		clothQty = clothQty - 1
		dynamiteQty = dynamiteQty + roll
		bag[4377] = powderQty; bag[2592] = clothQty; bag[4378] = dynamiteQty
		fire("BAG_UPDATE_DELAYED"); advanceTime(2)
	end

	-- CHAT_MSG_LOOT + spellcast WITHOUT bag rise must NOT log craft yield or craft row
	fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-HD-Ghost", 3946)
	fire("CHAT_MSG_LOOT", "You create: |cffffffff|Hitem:4378:0:0:0:0:0:0:0|h[Heavy Dynamite]|h|r x4.")
	fire("BAG_UPDATE_DELAYED"); advanceTime(6)

	local rawCrafts = rawRows("CRAFT")
	check(#rawCrafts == 10, "10 real crafts logged and zero-bag-rise loot ignored (got " .. #rawCrafts .. ")")

	local ys = Store.GetCraftYieldStats(3946)
	check(ys and ys.casts == 10 and ys.totalOutput == 29 and ys.minSeen == 1 and ys.maxSeen == 5,
		"10 casts aggregate to totalOutput=29, minSeen=1, maxSeen=5")
	approxEq(ys.avg, 2.9, 0.001, "10 casts yield measured avg 2.9")
	check(ys.hist[1] == 1 and ys.hist[2] == 3 and ys.hist[3] == 3 and ys.hist[4] == 2 and ys.hist[5] == 1,
		"Histogram matches exact roll counts [1]=1,[2]=3,[3]=3,[4]=2,[5]=1")

	Store.Rebuild()
	local ysAfter = Store.GetCraftYieldStats(3946)
	check(ysAfter and ysAfter.casts == 10 and ysAfter.totalOutput == 29 and ysAfter.minSeen == 1
		and ysAfter.maxSeen == 5 and ysAfter.hist[2] == 3 and ysAfter.hist[5] == 1,
		"CraftYieldStats persists intact across Store.Rebuild()")
	approxEq(ysAfter.avg, 2.9, 0.001, "Measured avg persists across Store.Rebuild()")
end)

test("Portfolio CollectCharEntries merges duplicate keys and labels mixed bound/unbound splits clearly", function()
	MerchantMasterDB.itemIDs = MerchantMasterDB.itemIDs or {}
	MerchantMasterDB.itemIDs["Peacebloom"] = 2447
	MerchantMasterDB.itemIDs["Soulbound Trophy"] = 7002
	local charTbl = {
		bags = { ["Peacebloom"] = 6, [2447] = 4, ["Soulbound Trophy"] = 2 },
		boundBags = { ["Peacebloom"] = 2, ["Soulbound Trophy"] = 2 },
		bank = {}, boundBank = {}, mail = {}, bought = {}, gear = {},
	}
	local entries = Capture.CollectCharEntries(host, MerchantMasterDB, charTbl)
	local pbTrade, pbBound, trophy = nil, nil, nil
	local pbCount = 0
	for _, e in ipairs(entries) do
		if e.id == 2447 then
			pbCount = pbCount + 1
			if e.bound then pbBound = e else pbTrade = e end
		elseif e.id == 7002 then
			trophy = e
		end
	end
	check(pbCount == 2 and pbTrade and pbTrade.qty == 8 and pbTrade.name == "Peacebloom",
		"Duplicate name+numeric keys for Peacebloom merge into one tradeable entry (qty=8)")
	check(pbBound and pbBound.qty == 2 and pbBound.name == "Peacebloom (Bound)",
		"Mixed tradeable+bound item labels bound split as 'Peacebloom (Bound)'")
	check(trophy and trophy.qty == 2 and trophy.bound and trophy.name == "Soulbound Trophy",
		"Pure-bound item keeps its clean name without redundant suffix")
end)

test("Portfolio Item Inventory collapses alias charKeys and QueueWealthSnapshot avoids ghost placeholder", function()
	local oldCharKey = host.app.charKey
	local oldChar = host.app.char
	local canonKey = "Normal-Horde-ExampleRealm PvE-AliasAlt"
	local aliasKey = "Normal-Horde-Forever-AliasAlt"
	local ghostKey = "Normal-Horde-Forever-Player"
	MerchantMasterDB.chars = MerchantMasterDB.chars or {}
	MerchantMasterDB.itemIDs = MerchantMasterDB.itemIDs or {}
	MerchantMasterDB.itemIDs["Explorer Tunic"] = 7001
	MerchantMasterDB.chars[canonKey] = { name = "AliasAlt", economy = "Normal-Horde", bags = {}, bank = {}, mail = {}, gear = { ["Explorer Tunic"] = 1 } }
	MerchantMasterDB.chars[aliasKey] = { name = "AliasAlt", economy = "Normal-Horde", bags = {}, bank = {}, mail = {}, gear = { ["Explorer Tunic"] = 1 } }
	MerchantMasterLedgerDB.inventory = MerchantMasterLedgerDB.inventory or {}
	MerchantMasterLedgerDB.inventory[canonKey] = { updatedAt = mockNow, econ = "Normal-Horde", bags = {}, bank = {}, mail = {}, gear = { [7001] = 1 } }
	MerchantMasterLedgerDB.inventory[aliasKey] = { updatedAt = mockNow - 60, econ = "Normal-Horde", bags = {}, bank = {}, mail = {}, gear = { [7001] = 1 } }
	MerchantMasterLedgerDB.inventory[ghostKey] = { updatedAt = mockNow - 60, econ = "Normal-Horde", bags = {}, bank = {}, mail = {}, gear = { [7001] = 1 } }

	host.app.charKey = canonKey
	local bd = analytics.Inventory.GetItemBreakdown(7001, "Normal-Horde")
	local altGearCount = 0
	for _, entry in ipairs(bd.byChar or {}) do
		if entry.shortName == "AliasAlt" then altGearCount = altGearCount + (entry.gear or 0) end
		check(entry.char ~= aliasKey and entry.char ~= ghostKey, "GetItemBreakdown excludes alias and placeholder keys")
	end
	check(altGearCount == 1, "GetItemBreakdown counts AliasAlt equipped gear once (not 2x), got " .. tostring(altGearCount))

	local matrix = Model.GetInventoryMatrix({ econ = "Normal-Horde" })
	local tunicRow
	for _, r in ipairs(matrix.rows or {}) do if r.itemID == 7001 then tunicRow = r; break end end
	check(tunicRow and tunicRow.gear == 1, "Model.GetInventoryMatrix aggregates equipped gear without alias duplication")

	-- Pre-login / missing charKey alongside existing real chars must not create ghost Normal-Horde-Forever-Player snapshot
	host.app.charKey = nil
	host.app.char = { bags = { ["Peacebloom"] = 5 }, bank = {}, mail = {}, bought = {}, gear = { ["Explorer Tunic"] = 1 } }
	Capture._snapshotSignature = nil
	Capture.QueueWealthSnapshot({ sync = true, force = true })
	check(MerchantMasterLedgerDB.wealth[ghostKey] == nil and (not MerchantMasterLedgerDB.snaps[ghostKey]),
		"QueueWealthSnapshot skips creating ghost Normal-Horde-Forever-Player alongside real characters")

	-- Cleanup
	MerchantMasterDB.chars[canonKey] = nil
	MerchantMasterDB.chars[aliasKey] = nil
	MerchantMasterLedgerDB.inventory[canonKey] = nil
	MerchantMasterLedgerDB.inventory[aliasKey] = nil
	MerchantMasterLedgerDB.inventory[ghostKey] = nil
	host.app.charKey = oldCharKey
	host.app.char = oldChar
end)

test("Forever Surname Migration consolidates Aldric -> Aldric Stone & The -> The Endboss without doubling wealth", function()
	local oldCharKey = host.app.charKey
	local oldAnChar = MerchantMasterDB.anChar
	local pfx = "Normal-Horde-Forever"
	local oldAldric = pfx .. "-Aldric"
	local newAldric = pfx .. "-Aldric Stone"
	local oldThe = pfx .. "-The"
	local newThe = pfx .. "-The Endboss"
	local day1, day2 = "2026-11-18", "2026-11-19"

	-- Seed live/current-state tables with BOTH old & new keys (old has stale data, new has authoritative live data)
	MerchantMasterLedgerDB.wealth[oldAldric] = { econ = "Normal-Horde", at = mockNow - 500, cats = { bags = { { id = 2447, name = "Peacebloom", qty = 99, unit = 100, total = 9900 } } } }
	MerchantMasterLedgerDB.wealth[newAldric] = { econ = "Normal-Horde", at = mockNow, cats = { bags = { { id = 2447, name = "Peacebloom", qty = 5, unit = 100, total = 500 } } } }
	MerchantMasterLedgerDB.wealth[oldThe] = { econ = "Normal-Horde", at = mockNow - 400, cats = { bags = { { id = 765, name = "Silverleaf", qty = 40, unit = 200, total = 8000 } } } }
	MerchantMasterLedgerDB.wealth[newThe] = { econ = "Normal-Horde", at = mockNow - 10, cats = { bags = { { id = 765, name = "Silverleaf", qty = 10, unit = 200, total = 2000 } } } }

	MerchantMasterLedgerDB.inventory = MerchantMasterLedgerDB.inventory or {}
	MerchantMasterLedgerDB.inventory[oldAldric] = { updatedAt = mockNow - 500, econ = "Normal-Horde", bags = { [2447] = 99 }, bank = {}, mail = {}, gear = {} }
	MerchantMasterLedgerDB.inventory[newAldric] = { updatedAt = mockNow, econ = "Normal-Horde", bags = { [2447] = 5 }, bank = {}, mail = {}, gear = {} }
	MerchantMasterLedgerDB.inventory[oldThe] = { updatedAt = mockNow - 400, econ = "Normal-Horde", bags = { [765] = 40 }, bank = { [765] = 2 }, mail = {}, gear = {} }
	MerchantMasterLedgerDB.inventory[newThe] = { updatedAt = mockNow - 10, econ = "Normal-Horde", bags = { [765] = 10 }, bank = {}, mail = {}, gear = {} }

	MerchantMasterLedgerDB.snaps[oldAldric] = { [day1] = { gold = 1000, items = 9900, listed = 0, econ = "Normal-Horde" }, [day2] = { gold = 2000, items = 9900, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[newAldric] = { [day2] = { gold = 3500, items = 500, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[oldThe] = { [day1] = { gold = 500, items = 8000, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[newThe] = { [day2] = { gold = 700, items = 2000, listed = 0, econ = "Normal-Horde" } }

	-- Historical days (day1 packed string, day2 unpacked rows)
	MerchantMasterLedgerDB.days[day1] = {
		s = Store.PackRows({
			{ time = mockNow - 86400, char = oldAldric, econ = "Normal-Horde", type = "AH_SELL", where = "Auction House", itemID = 2447, qty = 10, unit = 100, total = 950, cogs = 400, extra = { gross = 1000, fee = 50 } },
			{ time = mockNow - 86300, char = oldThe, econ = "Normal-Horde", type = "AH_BUY", where = "Auction House", itemID = 765, qty = 5, unit = 200, total = -1000, extra = {} },
		}),
	}
	MerchantMasterLedgerDB.days[day2] = {
		r = {
			{ time = mockNow - 100, char = oldAldric, econ = "Normal-Horde", type = "VENDOR_SELL", where = "Orgrimmar", itemID = 2447, qty = 2, unit = 50, total = 100, extra = {} },
			{ time = mockNow - 50, char = newAldric, econ = "Normal-Horde", type = "AH_SELL", where = "Auction House", itemID = 2447, qty = 3, unit = 100, total = 285, extra = { gross = 300, fee = 15 } },
		},
	}

	-- Roll, archivedRoll, loot, archivedLoot, dayStats, basis, basisEvents, stats
	MerchantMasterLedgerDB.roll[day1] = {
		[oldAldric] = { [2447] = { sold = 10, gross = 1000, fee = 50, ahSold = 10 } },
		[newAldric] = { [2447] = { sold = 2, gross = 200, fee = 10, ahSold = 2 } },
	}
	MerchantMasterLedgerDB.archivedRoll[oldThe] = { [765] = { bought = 5, spent = 1000 } }
	MerchantMasterLedgerDB.loot[day1] = {
		[oldAldric] = { ["2447|Mob|Durotar"] = 7 },
		[newAldric] = { ["2447|Mob|Durotar"] = 3 },
	}
	MerchantMasterLedgerDB.archivedLoot[oldThe] = { ["765|Gather|Barrens"] = 12 }
	MerchantMasterLedgerDB.dayStats[day1] = {
		[oldAldric] = { salesGross = 1000, profitDelta = 550, tiers = { T1 = { writs = 1, cost = 100 } } },
		[newAldric] = { salesGross = 200, profitDelta = 100, tiers = { T1 = { writs = 2, cost = 200 } } },
	}
	MerchantMasterLedgerDB.basis[oldAldric] = { [2447] = { qty = 10, avg = 50 } }
	MerchantMasterLedgerDB.basis[newAldric] = { [2447] = { qty = 10, avg = 150 } }
	MerchantMasterLedgerDB.basisEvents[#MerchantMasterLedgerDB.basisEvents + 1] = { time = mockNow - 500, char = oldThe, cash = 250, order = 99999 }
	MerchantMasterLedgerDB.stats.chars[oldAldric] = true
	MerchantMasterLedgerDB.stats.chars[newAldric] = true
	MerchantMasterLedgerDB.stats.chars[oldThe] = true
	MerchantMasterLedgerDB.stats.chars[newThe] = true
	MerchantMasterLedgerDB.stats.firstLive[oldAldric] = mockNow - 90000
	MerchantMasterLedgerDB.stats.firstLive[newAldric] = mockNow - 1000
	MerchantMasterLedgerDB.stats.firstLive[oldThe] = mockNow - 80000
	MerchantMasterLedgerDB.stats.lastStanding[oldThe] = 5

	-- Host MerchantMasterDB.chars + anChar filter
	MerchantMasterDB.chars = MerchantMasterDB.chars or {}
	MerchantMasterDB.chars[oldAldric] = { name = "Aldric", economy = "Normal-Horde", bags = { ["Peacebloom"] = 99 }, bank = { ["Silverleaf"] = 4 }, mail = {}, knownSpells = { [2329] = true } }
	MerchantMasterDB.chars[newAldric] = { name = "Aldric Stone", firstName = "Aldric", economy = "Normal-Horde", bags = { ["Peacebloom"] = 5 }, bank = {}, mail = {}, knownSpells = {} }
	MerchantMasterDB.chars[oldThe] = { name = "The", economy = "Normal-Horde", bags = { ["Silverleaf"] = 40 }, bank = { ["Peacebloom"] = 6 }, mail = {} }
	MerchantMasterDB.chars[newThe] = { name = "The Endboss", firstName = "The", economy = "Normal-Horde", bags = { ["Silverleaf"] = 10 }, bank = {}, mail = {} }
	MerchantMasterDB.anChar = oldAldric

	local count, map = Store.MigrateForeverSurnames(MerchantMasterDB.chars, newAldric)
	check(count == 2 and map[oldAldric] == newAldric and map[oldThe] == newThe,
		"MigrateForeverSurnames migrates both Aldric -> Aldric Stone and The -> The Endboss, got count=" .. tostring(count))

	-- Live tables keep newKey authoritative data and remove oldKey
	check(MerchantMasterLedgerDB.wealth[oldAldric] == nil and MerchantMasterLedgerDB.wealth[oldThe] == nil,
		"Old single-word wealth keys removed")
	check(MerchantMasterLedgerDB.wealth[newAldric].cats.bags[1].qty == 5
		and MerchantMasterLedgerDB.wealth[newThe].cats.bags[1].qty == 10,
		"Live wealth data on full-name keys NOT overwritten by stale old data")
	check(MerchantMasterLedgerDB.inventory[oldAldric] == nil and MerchantMasterLedgerDB.inventory[oldThe] == nil
		and MerchantMasterLedgerDB.inventory[newAldric].bags[2447] == 5
		and MerchantMasterLedgerDB.inventory[newThe].bags[765] == 10,
		"Live inventory removes old keys and preserves authoritative full-name bags")

	-- Historical snaps preserve missing days without overwriting existing days
	check(MerchantMasterLedgerDB.snaps[oldAldric] == nil and MerchantMasterLedgerDB.snaps[oldThe] == nil,
		"Old single-word snaps removed")
	check(MerchantMasterLedgerDB.snaps[newAldric][day1] and MerchantMasterLedgerDB.snaps[newAldric][day1].gold == 1000
		and MerchantMasterLedgerDB.snaps[newAldric][day2].gold == 3500
		and MerchantMasterLedgerDB.snaps[newThe][day1] and MerchantMasterLedgerDB.snaps[newThe][day1].gold == 500,
		"Snaps backfill missing historical days without overwriting newer full-name day snaps")

	-- Packed day1 & unpacked day2 rows rewritten to full names
	local rowsDay1 = Store.UnpackDayString(MerchantMasterLedgerDB.days[day1].s)
	check(#rowsDay1 == 2 and rowsDay1[1].char == newAldric and rowsDay1[2].char == newThe,
		"Packed day1 rows rewritten to full Forever names")
	check(MerchantMasterLedgerDB.days[day2].r[1].char == newAldric and MerchantMasterLedgerDB.days[day2].r[2].char == newAldric,
		"Unpacked day2 rows rewritten to full Forever names")

	-- Roll, archivedRoll, loot, archivedLoot, dayStats, basis, basisEvents, stats merged cleanly
	check(MerchantMasterLedgerDB.roll[day1][oldAldric] == nil
		and MerchantMasterLedgerDB.roll[day1][newAldric][2447].sold == 12
		and MerchantMasterLedgerDB.roll[day1][newAldric][2447].gross == 1200,
		"Daily roll sums numeric fields into full-name key")
	check(MerchantMasterLedgerDB.archivedRoll[oldThe] == nil
		and MerchantMasterLedgerDB.archivedRoll[newThe][765].bought == 5,
		"archivedRoll migrated to full-name key")
	check(MerchantMasterLedgerDB.loot[day1][oldAldric] == nil
		and MerchantMasterLedgerDB.loot[day1][newAldric]["2447|Mob|Durotar"] == 10,
		"Daily loot counters summed into full-name key")
	check(MerchantMasterLedgerDB.archivedLoot[oldThe] == nil
		and MerchantMasterLedgerDB.archivedLoot[newThe]["765|Gather|Barrens"] == 12,
		"archivedLoot migrated to full-name key")
	check(MerchantMasterLedgerDB.dayStats[day1][oldAldric] == nil
		and MerchantMasterLedgerDB.dayStats[day1][newAldric].salesGross == 1200
		and MerchantMasterLedgerDB.dayStats[day1][newAldric].tiers.T1.writs == 3,
		"dayStats & nested tier stats summed into full-name key")
	check(MerchantMasterLedgerDB.basis[oldAldric] == nil
		and MerchantMasterLedgerDB.basis[newAldric][2447].qty == 20
		and MerchantMasterLedgerDB.basis[newAldric][2447].avg == 100,
		"Char-keyed basis merged with weighted average")
	check(MerchantMasterLedgerDB.basisEvents[#MerchantMasterLedgerDB.basisEvents].char == newThe,
		"basisEvents char rewritten to full-name key")
	check(MerchantMasterLedgerDB.stats.chars[oldAldric] == nil and MerchantMasterLedgerDB.stats.chars[oldThe] == nil
		and MerchantMasterLedgerDB.stats.firstLive[newAldric] == mockNow - 90000
		and MerchantMasterLedgerDB.stats.firstLive[oldAldric] == nil
		and MerchantMasterLedgerDB.stats.lastStanding[newThe] == 5
		and MerchantMasterLedgerDB.stats.lastStanding[oldThe] == nil,
		"stats.chars, firstLive (min timestamp), and lastStanding migrated cleanly")

	-- Host MerchantMasterDB.chars cleaned without copying stale bags; anChar rewritten
	check(MerchantMasterDB.chars[oldAldric] == nil and MerchantMasterDB.chars[oldThe] == nil,
		"Host MerchantMasterDB.chars stale single-word entries removed")
	check(MerchantMasterDB.chars[newAldric].bags["Peacebloom"] == 5
		and MerchantMasterDB.chars[newAldric].bank["Silverleaf"] == 4
		and MerchantMasterDB.chars[newAldric].knownSpells[2329] == true
		and MerchantMasterDB.chars[newThe].bags["Silverleaf"] == 10
		and MerchantMasterDB.chars[newThe].bank["Peacebloom"] == 6,
		"Host chars preserve live bags and merge non-bag fields (bank, knownSpells)")
	check(MerchantMasterDB.anChar == newAldric, "MerchantMasterDB.anChar rewritten to full-name key")

	-- Idempotent second run is a zero-op
	local count2 = Store.MigrateForeverSurnames(MerchantMasterDB.chars, newAldric)
	check(count2 == 0, "Second MigrateForeverSurnames run is an idempotent no-op")

	-- Cleanup
	for _, k in ipairs({ oldAldric, newAldric, oldThe, newThe }) do
		MerchantMasterLedgerDB.wealth[k] = nil
		MerchantMasterLedgerDB.inventory[k] = nil
		MerchantMasterLedgerDB.snaps[k] = nil
		MerchantMasterLedgerDB.archivedRoll[k] = nil
		MerchantMasterLedgerDB.archivedLoot[k] = nil
		MerchantMasterLedgerDB.basis[k] = nil
		MerchantMasterLedgerDB.stats.chars[k] = nil
		MerchantMasterLedgerDB.stats.firstLive[k] = nil
		MerchantMasterLedgerDB.stats.lastStanding[k] = nil
		MerchantMasterDB.chars[k] = nil
	end
	MerchantMasterLedgerDB.days[day1] = nil
	MerchantMasterLedgerDB.days[day2] = nil
	MerchantMasterLedgerDB.roll[day1] = nil
	MerchantMasterLedgerDB.loot[day1] = nil
	MerchantMasterLedgerDB.dayStats[day1] = nil
	table.remove(MerchantMasterLedgerDB.basisEvents)
	MerchantMasterDB.anChar = oldAnChar
	host.app.charKey = oldCharKey
end)

test("Ambiguity guard prevents merging 'The' when both 'The Endboss' and 'The Banker' exist + Model/Audit alias guard", function()
	local pfx = "Normal-Horde-Forever"
	local kOld = pfx .. "-The"
	local kAlt1 = pfx .. "-The Endboss"
	local kAlt2 = pfx .. "-The Banker"
	local kSoloOld = pfx .. "-Solo"
	local kSoloNew = pfx .. "-Solo Trader"
	local day = Store.DayKey()

	-- Ambiguous case: TWO two-word alts share first word "The" and old key has no GUID
	MerchantMasterLedgerDB.wealth[kOld] = { econ = "Normal-Horde", at = mockNow - 200, cats = { bags = {} } }
	MerchantMasterLedgerDB.wealth[kAlt1] = { econ = "Normal-Horde", at = mockNow, cats = { bags = {} } }
	MerchantMasterLedgerDB.wealth[kAlt2] = { econ = "Normal-Horde", at = mockNow, cats = { bags = {} } }
	MerchantMasterLedgerDB.snaps[kOld] = { [day] = { gold = 100, items = 0, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[kAlt1] = { [day] = { gold = 200, items = 0, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[kAlt2] = { [day] = { gold = 300, items = 0, listed = 0, econ = "Normal-Horde" } }

	local countAmb, mapAmb = Store.MigrateForeverSurnames(MerchantMasterDB.chars, kAlt1)
	check(countAmb == 0 and mapAmb[kOld] == nil and MerchantMasterLedgerDB.wealth[kOld] ~= nil,
		"Ambiguity guard refuses to merge 'The' when both 'The Endboss' and 'The Banker' exist without matching GUID")

	-- Canonical alias guard in Model.GetPortfolio & Inventory.Audit when unmigrated unambiguous pair exists
	MerchantMasterLedgerDB.wealth[kSoloOld] = { econ = "Normal-Horde", at = mockNow - 100, cats = { bags = { { id = 2447, name = "Peacebloom", qty = 10, unit = 100, total = 1000 } } } }
	MerchantMasterLedgerDB.wealth[kSoloNew] = { econ = "Normal-Horde", at = mockNow, cats = { bags = { { id = 2447, name = "Peacebloom", qty = 10, unit = 100, total = 1000 } } } }
	MerchantMasterLedgerDB.snaps[kSoloOld] = { [day] = { gold = 500, items = 1000, listed = 0, bags = 1000, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[kSoloNew] = { [day] = { gold = 500, items = 1000, listed = 0, bags = 1000, econ = "Normal-Horde" } }
	Model.Invalidate()
	local port = Model.Compute("portfolio", { econ = "Normal-Horde", period = "30d" })
	local soloCount = 0
	for _, cRow in ipairs(port.byChar or {}) do
		if cRow.char == kSoloOld or cRow.char == kSoloNew then
			soloCount = soloCount + 1
			check(cRow.char == kSoloNew, "Portfolio prefers two-word Forever key 'Solo Trader' over 'Solo'")
		end
	end
	check(soloCount == 1, "Portfolio collapses unambiguous single-word/two-word pair into 1 row, got " .. tostring(soloCount))

	local audit = analytics.Inventory.AnalyzePortfolio({ char = kSoloNew, econ = "Normal-Horde" })
	local sawAlias = false
	for _, fnd in ipairs(audit.issues or audit.findings or {}) do
		if fnd.code == "ALIAS" and tostring(fnd.reason):find("Solo", 1, true) then sawAlias = true; break end
	end
	check(sawAlias, "Inventory.AnalyzePortfolio flags [ALIAS] for unambiguous single-word 'Solo' vs 'Solo Trader'")

	-- Cleanup
	for _, k in ipairs({ kOld, kAlt1, kAlt2, kSoloOld, kSoloNew }) do
		MerchantMasterLedgerDB.wealth[k] = nil
		MerchantMasterLedgerDB.snaps[k] = nil
	end
	Model.Invalidate()
end)

test("Pushback #89 Regressions: DB.lots ghost-auction guard, GUID-matched PLAYER_LOGIN order, anChars/inTransitMail, and ALIAS GUID conflict", function()
	local pfx = "Normal-Horde-Forever"
	local oldAldric = pfx .. "-Aldric"
	local newAldric = pfx .. "-Aldric Stone"
	local oldSolo = pfx .. "-Ghost"
	local newSolo = pfx .. "-Ghost Rider"

	-- Fix #1: Existing DB.lots[newAldric] must NEVER be polluted by stale DB.lots[oldAldric] ghost auctions
	MerchantMasterLedgerDB.lots[oldAldric] = { [9999] = { { qty = 50, unit = 1000, postedAt = mockNow - 9000 } } }
	MerchantMasterLedgerDB.lots[newAldric] = { [2447] = { { qty = 3, unit = 500, postedAt = mockNow } } }
	-- Also test empty {} existing lots on newSolo (all auctions sold/expired -> must NOT resurrect oldSolo ghost lots!)
	MerchantMasterLedgerDB.lots[oldSolo] = { [8888] = { { qty = 20, unit = 500, postedAt = mockNow - 5000 } } }
	MerchantMasterLedgerDB.lots[newSolo] = {}

	-- Fix #3: MerchantMasterDB.anChars multi-select & DB.inTransitMail toChar/fromChar
	local origAnChars = MerchantMasterDB.anChars
	MerchantMasterDB.anChars = { [oldAldric] = true, [newAldric] = nil }
	MerchantMasterLedgerDB.inTransitMail = MerchantMasterLedgerDB.inTransitMail or {}
	local transitIdx = #MerchantMasterLedgerDB.inTransitMail + 1
	MerchantMasterLedgerDB.inTransitMail[transitIdx] = {
		toChar = oldAldric, fromChar = oldSolo, econ = "Normal-Horde",
		items = { [2447] = 4 }, money = 0, expiresAt = mockNow + 3600,
	}

	local c1 = Store.MigrateForeverSurnames(MerchantMasterDB.chars, newAldric)
	check(c1 == 2, "Fix #1/#3: migrated Aldric and Ghost cleanly, got " .. tostring(c1))
	check(MerchantMasterLedgerDB.lots[oldAldric] == nil
		and MerchantMasterLedgerDB.lots[newAldric][9999] == nil
		and MerchantMasterLedgerDB.lots[newAldric][2447] ~= nil
		and MerchantMasterLedgerDB.lots[newAldric][2447][1].qty == 3,
		"Fix #1: Existing DB.lots[newAldric] keeps live lot 2447 and does NOT resurrect stale ghost lot 9999")
	check(MerchantMasterLedgerDB.lots[oldSolo] == nil
		and MerchantMasterLedgerDB.lots[newSolo] ~= nil
		and MerchantMasterLedgerDB.lots[newSolo][8888] == nil,
		"Fix #1: Existing empty DB.lots[newSolo] does NOT resurrect stale ghost lot 8888")
	check(MerchantMasterDB.anChars[oldAldric] == nil and MerchantMasterDB.anChars[newAldric] == true,
		"Fix #3: MerchantMasterDB.anChars multi-select filter rewritten to full-name key")
	check(MerchantMasterLedgerDB.inTransitMail[transitIdx].toChar == newAldric
		and MerchantMasterLedgerDB.inTransitMail[transitIdx].fromChar == newSolo,
		"Fix #3: DB.inTransitMail toChar and fromChar rewritten to full-name keys")

	-- Fix #2: GUID-disambiguated migration on real app.resyncBags when TWO same-first-word alts exist!
	local oldThe = pfx .. "-The"
	local endboss = pfx .. "-The Endboss"
	local banker = pfx .. "-The Banker"
	local origCharKey, origChar = host.app.charKey, host.app.char
	local origUnitName, origReg, origConsts, origUnitGUID, origRealm = _G.UnitName, _G.RegionalUniqueNamesEnabled, _G.Constants, _G.UnitGUID, _G.GetRealmName
	MerchantMasterDB.chars = MerchantMasterDB.chars or {}
	MerchantMasterDB.chars[oldThe] = { name = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", guid = "Player-16001-AAA", bags = { ["Peacebloom"] = 88 } }
	MerchantMasterDB.chars[endboss] = { name = "The Endboss", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", guid = "Player-16001-AAA", bags = {} }
	MerchantMasterDB.chars[banker] = { name = "The Banker", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", guid = "Player-16001-BBB", bags = {} }
	MerchantMasterLedgerDB.wealth[oldThe] = { econ = "Normal-Horde", at = mockNow - 300, cats = { bags = {} } }
	MerchantMasterLedgerDB.snaps[oldThe] = { ["2026-11-15"] = { gold = 777, items = 0, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[endboss] = { ["2026-11-19"] = { gold = 999, items = 0, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[banker] = { ["2026-11-19"] = { gold = 111, items = 0, listed = 0, econ = "Normal-Horde" } }
	host.app.charKey = endboss
	host.app.char = MerchantMasterDB.chars[endboss]
	_G.RegionalUniqueNamesEnabled = function() return true end
	_G.Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
	_G.UnitName = function(u) if u == "player" then return "The", "Endboss" end end
	_G.UnitGUID = function(u) if u == "player" then return "Player-16001-AAA" end end
	_G.GetRealmName = function() return "Forever" end
	if host.app.resyncBags then
		host.app.resyncBags(false)
	else
		Store.MigrateForeverSurnames(MerchantMasterDB.chars, endboss)
	end
	check(MerchantMasterLedgerDB.wealth[oldThe] == nil and MerchantMasterLedgerDB.snaps[oldThe] == nil
		and MerchantMasterLedgerDB.snaps[endboss]["2026-11-15"]
		and MerchantMasterLedgerDB.snaps[endboss]["2026-11-15"].gold == 777
		and MerchantMasterLedgerDB.snaps[banker]["2026-11-15"] == nil,
		"Fix #2: GUID-matched activeKey migrates 'The' -> 'The Endboss' BEFORE host purge even when 'The Banker' exists")

	-- Fix #4: Inventory.AnalyzePortfolio [ALIAS] does NOT flag distinct GUIDs as a false positive
	local kDistOld = pfx .. "-Unique"
	local kDistNew = pfx .. "-Unique Smith"
	MerchantMasterDB.chars[kDistOld] = { name = "Unique", economy = "Normal-Horde", guid = "Player-16001-OLD" }
	MerchantMasterDB.chars[kDistNew] = { name = "Unique Smith", economy = "Normal-Horde", guid = "Player-16001-NEW" }
	MerchantMasterLedgerDB.wealth[kDistOld] = { econ = "Normal-Horde", at = mockNow, cats = { bags = {} } }
	MerchantMasterLedgerDB.wealth[kDistNew] = { econ = "Normal-Horde", at = mockNow, cats = { bags = {} } }
	local auditDist = analytics.Inventory.AnalyzePortfolio({ char = kDistNew, econ = "Normal-Horde" })
	local falseAlias = false
	for _, fnd in ipairs(auditDist.issues or {}) do
		if fnd.code == "ALIAS" and tostring(fnd.reason):find("Unique", 1, true) then falseAlias = true; break end
	end
	check(not falseAlias, "Fix #4: AnalyzePortfolio [ALIAS] does NOT emit false positive when GUIDs explicitly differ")

	-- Cleanup
	_G.UnitName, _G.RegionalUniqueNamesEnabled, _G.Constants, _G.UnitGUID, _G.GetRealmName = origUnitName, origReg, origConsts, origUnitGUID, origRealm
	host.app.charKey, host.app.char = origCharKey, origChar
	MerchantMasterDB.anChars = origAnChars
	table.remove(MerchantMasterLedgerDB.inTransitMail, transitIdx)
	for _, k in ipairs({ oldAldric, newAldric, oldSolo, newSolo, oldThe, endboss, banker, kDistOld, kDistNew }) do
		MerchantMasterLedgerDB.lots[k] = nil
		MerchantMasterLedgerDB.wealth[k] = nil
		MerchantMasterLedgerDB.snaps[k] = nil
		MerchantMasterLedgerDB.stats.chars[k] = nil
		if MerchantMasterDB.chars then MerchantMasterDB.chars[k] = nil end
	end
	Model.Invalidate()
end)

test("ns.GetPlayerFullName resolves WoW Forever surnames cleanly across modules", function()
	check(type(host.GetPlayerFullName) == "function", "ns.GetPlayerFullName is exposed early on addon namespace")
	local origUnitName = _G.UnitName
	local origReg = _G.RegionalUniqueNamesEnabled
	local origConsts = _G.Constants

	_G.RegionalUniqueNamesEnabled = function() return true end
	_G.Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
	_G.UnitName = function(u) if u == "player" then return "Aldric", "Stone" end end
	local full, first = host.GetPlayerFullName()
	check(full == "Aldric Stone" and first == "Aldric",
		"GetPlayerFullName joins Forever 2nd return surname: got " .. tostring(full) .. " / " .. tostring(first))

	-- Embedded space in 1st return without RegionalUniqueNamesEnabled
	_G.RegionalUniqueNamesEnabled = function() return false end
	_G.UnitName = function(u) if u == "player" then return "The Endboss", nil end end
	local full2, first2 = host.GetPlayerFullName()
	check(full2 == "The Endboss" and first2 == "The",
		"GetPlayerFullName splits embedded space cleanly: got " .. tostring(full2) .. " / " .. tostring(first2))

	-- Classic single-word name
	_G.UnitName = function(u) if u == "player" then return "Thrall", "Forever" end end
	local full3, first3 = host.GetPlayerFullName()
	check(full3 == "Thrall" and first3 == "Thrall",
		"GetPlayerFullName ignores realm-style 2nd return when RegionalUniqueNamesEnabled is false")

	-- Verify Professor_Engine.GetCharKey uses full Forever surname
	_G.RegionalUniqueNamesEnabled = function() return true end
	_G.UnitName = function(u) if u == "player" then return "Aldric", "Stone" end end
	if host.MP and host.MP.GetCharKey then
		local pk = host.MP.GetCharKey()
		check(pk:find("^Aldric Stone%-") ~= nil, "Professor_Engine MP.GetCharKey uses full Forever name, got " .. tostring(pk))
	end

	_G.UnitName = origUnitName
	_G.RegionalUniqueNamesEnabled = origReg
	_G.Constants = origConsts
end)

test("WoW Forever 1.60.1 16-slot Retrieving data item mail succeeds while cash/unloaded RETRIEVING_DATA preserves seenMail", function()
	local origAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
	local origRetrieving = _G.RETRIEVING_DATA
	local origHeader = _G.GetInboxHeaderInfo
	local origInvoice = _G.GetInboxInvoiceInfo
	local origItem = _G.GetInboxItem
	local origLink = _G.GetInboxItemLink
	local origInst = _G.GetItemInfoInstant
	local origCItem = _G.C_Item

	local ok, err = pcall(function()
		buy(2462, 10, 20)
		post(2462, 5, 100)
		post(2462, 5, 100)

		_G.ATTACHMENTS_MAX_RECEIVE = 16
		_G.RETRIEVING_DATA = "Retrieving data"
		_G.C_Item = _G.C_Item or {}
		local origCInst = _G.C_Item.GetItemInfoInstant
		_G.C_Item.GetItemInfoInstant = function(spec)
			if spec == "Wildvine" or spec == 8153 then return 8153, "Trade Goods", "Herb", "", 134410, 7, 0 end
			if type(origCInst) == "function" then return origCInst(spec) end
			return nil
		end
		_G.GetItemInfoInstant = _G.C_Item.GetItemInfoInstant

		_G.GetInboxHeaderInfo = function(i)
			local m = mail[i]; if not m then return end
			local hasVal = m.hasItem
			if hasVal == nil then hasVal = m.returned and 1 or 0 end
			return 134400, 0, m.sender or "Auction House", m.subject or "Auction successful",
				m.money or 0, m.cod or 0, m.days or 29, hasVal, false, false, false, true, false
		end
		_G.GetInboxInvoiceInfo = function(i)
			local m = mail[i]; if not m or m.slots then return end
			return m.invoice or "seller", m.name or ("Item " .. tostring(m.id)), "SyntheticBuyer",
				m.gross or 1000, m.gross or 1000, m.deposit or 0, m.fee or 0, 0, 0, 0, m.qty or 20, true
		end
		_G.GetInboxItem = function(i, slot)
			local m = mail[i]; if not m then return end
			if m.slots then
				local a = m.slots[slot]
				if not a then return nil end
				-- 7-return WoW Forever 1.60.1: name, itemID, texture, count, quality, canUse, isBound
				return a.name, a.id, a.tex or 134410, a.count, a.quality or 1, a.canUse == true, a.isBound == true
			end
			if m.returned and slot == 1 then
				return m.name or ("Item " .. tostring(m.id)), m.id, 134400, m.qty or 20, 1, false, false
			end
		end
		_G.GetInboxItemLink = function(i, slot)
			local m = mail[i]; if not m then return end
			if m.slots then
				local a = m.slots[slot]
				return a and a.id and link(a.id) or nil
			end
			return m.returned and slot == 1 and link(m.id) or nil
		end

		local slots16 = {}
		for s = 1, 16 do
			slots16[s] = { name = "Wildvine", id = 8153, tex = 134410, count = 20, quality = 1, canUse = true, isBound = false }
		end
		mail = {
			{ id = 2462, qty = 5, gross = 600, deposit = 10, fee = 30, money = 580, name = "Item 2462" },
			{ id = 2462, qty = 5, gross = 600, deposit = 10, fee = 30, money = 580, name = "Item 2462" },
			{ subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, slots = slots16 },
		}
		fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
		TakeInboxMoney(1)
		check(#rawRows("AH_SELL") == 1, "First 2462 sale recorded with 16-slot Retrieving data mail present")

		local capOk = Capture.ScanMailboxSnapshot(true)
		local invOk = analytics.Inventory.ScanMailbox()
		check(capOk ~= nil and capOk.items[8153] == 320,
			"Capture.ScanMailboxSnapshot succeeds on 16-slot Retrieving data non-COD mail (320 Wildvine)")
		check(invOk ~= nil and invOk.mail[8153] == 320,
			"Inventory.ScanMailbox succeeds on 16-slot Retrieving data non-COD mail (320 Wildvine)")

		-- Repeating slot 1 hook does not duplicate; seenMail holds slot 1 consumed
		TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
		check(#rawRows("AH_SELL") == 1, "Slot 1 stays deduplicated after 16-slot scan")

		-- 1) Unloaded attachment name = RETRIEVING_DATA fails closed and preserves seenMail + prior 320 Wildvine
		slots16[16].name = _G.RETRIEVING_DATA
		fire("MAIL_INBOX_UPDATE")
		check(Capture.ScanMailboxSnapshot(true) == nil and analytics.Inventory.ScanMailbox() == nil,
			"Unloaded slot 16 name=RETRIEVING_DATA fails closed across Capture and Inventory")
		check(analytics.Inventory.GetItemBreakdown(8153).mail == 320,
			"Unloaded slot 16 preserves prior 320 Wildvine snapshot")
		slots16[16].name = "Wildvine"
		fire("MAIL_INBOX_UPDATE")
		TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
		check(#rawRows("AH_SELL") == 1, "seenMail preserved across unloaded attachment RETRIEVING_DATA (no duplicate on restore)")

		-- 2) Real cash-invoice money > 0 with subject = RETRIEVING_DATA fails closed and preserves seenMail
		mail[2].subject = _G.RETRIEVING_DATA
		fire("MAIL_INBOX_UPDATE")
		check(Capture.ScanMailboxSnapshot(true) == nil and analytics.Inventory.ScanMailbox() == nil,
			"Cash-invoice RETRIEVING_DATA (money > 0) fails closed across Capture and Inventory")
		mail[2].subject = "Auction successful"
		fire("MAIL_INBOX_UPDATE")
		TakeInboxMoney(1); fire("CLOSE_INBOX_ITEM", 1)
		check(#rawRows("AH_SELL") == 1, "seenMail preserved across cash-invoice RETRIEVING_DATA (slot 1 still deduplicated)")
		TakeInboxMoney(2); fire("CLOSE_INBOX_ITEM", 2)
		check(#rawRows("AH_SELL") == 2, "Second identical 2462 cash invoice still records cleanly after restore")
		_G.C_Item.GetItemInfoInstant = origCInst
	end)

	_G.ATTACHMENTS_MAX_RECEIVE = origAttachMax
	_G.RETRIEVING_DATA = origRetrieving
	_G.GetInboxHeaderInfo = origHeader
	_G.GetInboxInvoiceInfo = origInvoice
	_G.GetInboxItem = origItem
	_G.GetInboxItemLink = origLink
	_G.GetItemInfoInstant = origInst
	_G.C_Item = origCItem
	check(ok, tostring(err))
end)

test("Store.ListAmbiguousCharKeys & Store.MergeCharKey('The', 'The Endboss') resolve ambiguous Forever keys across Model and Audit", function()
	local oldCharKey = host.app.charKey
	local pfx = "Normal-Horde-Forever"
	local oldThe = pfx .. "-The"
	local newEndboss = pfx .. "-The Endboss"
	local newBanker = pfx .. "-The Banker"
	local day = Store.DayKey()

	MerchantMasterDB.chars = MerchantMasterDB.chars or {}
	MerchantMasterDB.chars[oldThe] = { name = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", mail = { ["Wildvine"] = 6 } }
	MerchantMasterDB.chars[newEndboss] = { name = "The Endboss", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", guid = "Player-16001-END", mail = {} }
	MerchantMasterDB.chars[newBanker] = { name = "The Banker", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", guid = "Player-16001-BNK" }
	MerchantMasterLedgerDB.wealth[oldThe] = { econ = "Normal-Horde", at = mockNow - 300, cats = { bags = {}, mail = { { id = 8153, name = "Wildvine", qty = 6, unit = 100, total = 600 } } } }
	MerchantMasterLedgerDB.wealth[newEndboss] = { econ = "Normal-Horde", at = mockNow, cats = { bags = { { id = 2447, name = "Peacebloom", qty = 10, unit = 50, total = 500 } } } }
	MerchantMasterLedgerDB.wealth[newBanker] = { econ = "Normal-Horde", at = mockNow, cats = { bags = { { id = 765, name = "Silverleaf", qty = 5, unit = 40, total = 200 } } } }
	MerchantMasterLedgerDB.snaps[oldThe] = { [day] = { gold = 100, items = 600, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[newEndboss] = { [day] = { gold = 200, items = 500, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[newBanker] = { [day] = { gold = 300, items = 200, listed = 0, econ = "Normal-Horde" } }
	host.app.charKey = newEndboss
	Model.Invalidate()

	local autoCount = Store.MigrateForeverSurnames(MerchantMasterDB.chars, newEndboss)
	check(autoCount == 0 and MerchantMasterLedgerDB.wealth[oldThe] ~= nil,
		"MigrateForeverSurnames blind ambiguity guard (#cands > 1) keeps 'The' unmerged")

	local amb = Store.ListAmbiguousCharKeys(MerchantMasterDB.chars)
	local foundThe = false
	for _, entry in ipairs(amb) do
		if entry.oldKey == oldThe and #entry.candidates == 2 then foundThe = true; break end
	end
	check(foundThe, "Store.ListAmbiguousCharKeys reports 'The' with 2 Forever candidates")

	local auditBefore = analytics.Inventory.AnalyzePortfolio({ char = newEndboss, econ = "Normal-Horde" })
	local sawHint = false
	for _, f in ipairs(auditBefore.findings or {}) do
		if f.code == "ALIAS" and type(f.reason) == "string" and f.reason:find('/mm mergechar The "The Endboss"', 1, true) then
			sawHint = true; break
		end
	end
	check(sawHint, "AnalyzePortfolio suggests /mm mergechar The \"The Endboss\" before manual merge")

	local portBefore = compute("portfolio")
	local hasOldBefore = false
	for _, cRow in ipairs(portBefore.byChar or {}) do
		if cRow.char == oldThe then hasOldBefore = true; break end
	end
	check(hasOldBefore, "Model.Compute portfolio includes unmerged 'The' row before MergeCharKey")

	local okMerge, mergeInfo = Store.MergeCharKey("The", "The Endboss", MerchantMasterDB.chars)
	check(okMerge == true and mergeInfo and mergeInfo.oldKey == oldThe and mergeInfo.newKey == newEndboss,
		"Store.MergeCharKey('The', 'The Endboss') succeeds")

	local portAfter = compute("portfolio")
	local hasOldAfter, hasEndbossAfter = false, false
	for _, cRow in ipairs(portAfter.byChar or {}) do
		if cRow.char == oldThe then hasOldAfter = true end
		if cRow.char == newEndboss then hasEndbossAfter = true end
	end
	check(not hasOldAfter and hasEndbossAfter,
		"Model.Compute portfolio removes 'The' and retains 'The Endboss' after MergeCharKey")
	check(MerchantMasterDB.chars[oldThe] == nil and MerchantMasterDB.chars[newEndboss].mail["Wildvine"] == 6,
		"hostChars removes 'The' and backfills missing mail onto 'The Endboss'")

	local auditAfter = analytics.Inventory.AnalyzePortfolio({ char = newEndboss, econ = "Normal-Horde" })
	local stillAlias = false
	for _, f in ipairs(auditAfter.findings or {}) do
		if f.code == "ALIAS" and type(f.reason) == "string" and f.reason:find("The", 1, true) then stillAlias = true; break end
	end
	check(not stillAlias, "AnalyzePortfolio clears ambiguous 'The' [ALIAS] finding after MergeCharKey")

	for _, k in ipairs({ oldThe, newEndboss, newBanker }) do
		MerchantMasterLedgerDB.wealth[k] = nil
		MerchantMasterLedgerDB.snaps[k] = nil
		MerchantMasterDB.chars[k] = nil
	end
	host.app.charKey = oldCharKey
	Model.Invalidate()
end)

test("v3.4.1 Mail Transit End-to-End Portfolio & Wealth Conservation (existing alt + preset-only alt + mailbox settlement)", function()
	local oldLedger = _G.MerchantMasterLedgerDB
	local oldHostDB = _G.MerchantMasterDB
	local oldCharKey = host.app.charKey
	local oldAppChar = host.app.char
	local oldScanGear = host.app.scanGear
	local oldMoney = _G.GetMoney
	local oldRealm = _G.GetRealmName
	local oldGetMarket = host.GetItemMarketPrice
	local oldGetVendor = host.GetVendorSellPrice
	local oldIsSellable = host.IsItemSellable
	local oldSendMoney = _G.GetSendMailMoney
	local oldSendCOD = _G.GetSendMailCOD
	local oldSendPrice = _G.GetSendMailPrice
	local oldSendItem = _G.GetSendMailItem
	local oldSendLink = _G.GetSendMailItemLink
	local oldSendMail = _G.SendMail
	local oldInboxNum = _G.GetInboxNumItems
	local oldInboxHeader = _G.GetInboxHeaderInfo
	local oldInboxInvoice = _G.GetInboxInvoiceInfo
	local oldInboxItem = _G.GetInboxItem
	local oldInboxLink = _G.GetInboxItemLink
	local oldAttachSend = _G.ATTACHMENTS_MAX_SEND
	local oldAttachRecv = _G.ATTACHMENTS_MAX_RECEIVE

	local charA = "Normal-Horde-Forever-Orin Vale"
	local charB = "Normal-Horde-Forever-Aldric Stone"
	local charC = "Normal-Horde-Forever-Mira Frost"
	local yday = Store.DayKey(mockNow - 86400)
	local today = Store.DayKey(mockNow)

	local curMoney = 100000
	_G.GetMoney = function() return curMoney end
	_G.GetRealmName = function() return "" end
	_G.ATTACHMENTS_MAX_SEND = 12
	_G.ATTACHMENTS_MAX_RECEIVE = 16
	host.app.scanGear = nil

	host.GetItemMarketPrice = function(id)
		if id == 2447 then return 500, "Saved AH" end
		return nil, nil
	end
	host.GetVendorSellPrice = function(id)
		if id == 2447 then return 10 end
		return 0
	end
	host.IsItemSellable = function() return true end

	_G.MerchantMasterLedgerDB = { schema = 1 }
	_G.MerchantMasterDB = {
		economy = "Normal-Horde",
		itemIDs = { ["Peacebloom"] = 2447 },
		chars = {
			[charA] = { name = "Orin Vale", economy = "Normal-Horde", faction = "Horde", bags = { ["Peacebloom"] = 10 }, bank = {}, mail = {}, gear = {} },
			[charB] = { name = "Aldric Stone", economy = "Normal-Horde", faction = "Horde", bags = { ["Peacebloom"] = 2 }, bank = {}, mail = {}, gear = {} },
		},
		mailPresets = {
			byEcon = {
				["Normal-Horde"] = { bank = "Mira Frost" },
			},
		},
	}
	Store.Init()

	-- Seed yesterday + today baseline snaps: A = 100000g + 5000 items = 105000; B = 20000g + 1000 items = 21000 -> Total 126000
	host.app.charKey = charA
	host.app.char = _G.MerchantMasterDB.chars[charA]
	host.app.cachedBagCounts = { ["Peacebloom"] = 10 }
	host.app.cachedBagCountsByID = { [2447] = 10 }
	Store.SaveSnapshot(charA, yday, { gold = 100000, items = 5000, bags = 5000, bank = 0, mail = 0, gear = 0, listed = 0, econ = "Normal-Horde" })
	Store.SaveSnapshot(charB, yday, { gold = 20000, items = 1000, bags = 1000, bank = 0, mail = 0, gear = 0, listed = 0, econ = "Normal-Horde" }, {
		at = mockNow - 86400,
		econ = "Normal-Horde",
		cats = {
			bags = { { id = 2447, name = "Peacebloom", qty = 2, unit = 500, total = 1000, basis = "Saved AH" } },
			bank = {}, mail = {}, gear = {}, listed = {},
		},
	})
	Capture._snapshotSignature = nil
	Capture.QueueWealthSnapshot({ sync = true, force = true })

	-- Also seed a <1h Auction House purchase that must NEVER inflate Portfolio or Overview
	analytics.Inventory.RecordInTransitMail(charB, { { itemID = 2447, qty = 99 } }, 0, mockNow - 600, "Auction House", "Normal-Horde")

	local ok, err = pcall(function()
		Model.Invalidate()
		local basePort = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		local baseOver = Model.Compute("overview", { char = "all", econ = "Normal-Horde", period = "7d" })
		check(basePort.latestTotal == 126000, "baseline portfolio excludes <1h AH transit and totals 126000c, got " .. tostring(basePort.latestTotal))
		check(baseOver.kpis.wealthChange == 0, "baseline overview wealthChange == 0, got " .. tostring(baseOver.kpis.wealthChange))

		-- Setup SendMail compose mocks
		local sMoney, sCOD, sPrice, sSlots = 0, 0, 30, {}
		_G.GetSendMailMoney = function() return sMoney end
		_G.GetSendMailCOD = function() return sCOD end
		_G.GetSendMailPrice = function() return sPrice end
		_G.GetSendMailItem = function(slot)
			local s = sSlots[slot]
			if not s then return nil end
			return s.name, s.id, 134400, s.qty
		end
		_G.GetSendMailItemLink = function(slot)
			local s = sSlots[slot]
			if not s then return nil end
			return "|Hitem:" .. tostring(s.id) .. "|h[" .. s.name .. "]|h"
		end
		_G.SendMail = function()
			sMoney, sCOD, sPrice, sSlots = 0, 0, 0, {}
		end
		Capture.InstallHooks()

		-- Step 1: Orin Vale sends 4x Peacebloom (2000c) + 30000c gold (postage 30c) to existing alt Aldric Stone
		sMoney, sCOD, sPrice = 30000, 0, 30
		sSlots = { [1] = { name = "Peacebloom", id = 2447, qty = 4 } }
		Capture._SnapshotCompose()
		curMoney = curMoney - 30000 - 30 -- 69970
		_G.SendMail("Aldric Stone")
		fire("MAIL_SEND_SUCCESS")

		local p1 = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		local o1 = Model.Compute("overview", { char = "all", econ = "Normal-Horde", period = "7d" })
		local byChar1, cat1 = {}, {}
		for _, bc in ipairs(p1.byChar) do byChar1[bc.char] = bc end
		for _, c in ipairs(p1.categories) do cat1[c.catKey] = c end
		check(byChar1[charA].gold == 69970 and byChar1[charA].bags == 3000,
			"Orin Vale gold=69970 and bags=3000 after send to Aldric Stone, got gold=" .. tostring(byChar1[charA] and byChar1[charA].gold) .. " bags=" .. tostring(byChar1[charA] and byChar1[charA].bags) .. " transitCount=" .. tostring(#(_G.MerchantMasterLedgerDB.inTransitMail or {})))
		check(byChar1[charB].gold == 50000 and byChar1[charB].mail == 2000 and byChar1[charB].total == 53000,
			"Aldric Stone gains 30000c gold + 2000c mail in transit (total=53000), got gold=" .. tostring(byChar1[charB].gold) .. " mail=" .. tostring(byChar1[charB].mail))
		local foundBGoldRow, foundBMailRow = false, false
		for _, r in ipairs(cat1.gold.items) do
			if r.char == charB and r.basis == "In-Transit Mail" and r.isGoldRow and r.total == 30000 and r.name:find("(In Mail)", 1, true) then
				foundBGoldRow = true
			end
		end
		for _, r in ipairs(cat1.mail.items) do
			if r.char == charB and r.itemID == 2447 and r.basis == "In-Transit Mail" and r.inTransit == true and r.total == 2000 then
				foundBMailRow = true
			end
		end
		check(foundBGoldRow, "Liquid Gold shows Aldric Stone (In Mail) child row with In-Transit Mail basis")
		check(foundBMailRow, "Mail shows Aldric Stone 4x Peacebloom with In-Transit Mail basis and inTransit=true")
		check(p1.latestTotal == 125970 and p1.series[#p1.series].total == 125970,
			"Portfolio total conserved to exact copper (-30c postage): got " .. tostring(p1.latestTotal))
		check(o1.kpis.wealthChange == -30,
			"Overview wealthChange conserved to exact -30c postage: got " .. tostring(o1.kpis.wealthChange))

		-- Step 2: Orin Vale sends 2x Peacebloom (1000c) + 10000c gold (postage 30c) to preset-only never-logged-in Mira Frost
		sMoney, sCOD, sPrice = 10000, 0, 30
		sSlots = { [1] = { name = "Peacebloom", id = 2447, qty = 2 } }
		Capture._SnapshotCompose()
		curMoney = curMoney - 10000 - 30 -- 59940
		_G.SendMail("Mira Frost")
		fire("MAIL_SEND_SUCCESS")

		local p2 = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		local o2 = Model.Compute("overview", { char = "all", econ = "Normal-Horde", period = "7d" })
		local byChar2, cat2 = {}, {}
		for _, bc in ipairs(p2.byChar) do byChar2[bc.char] = bc end
		for _, c in ipairs(p2.categories) do cat2[c.catKey] = c end
		check(byChar2[charC] ~= nil and byChar2[charC].gold == 10000 and byChar2[charC].mail == 1000 and byChar2[charC].total == 11000,
			"preset-only never-logged-in Mira Frost appears in Portfolio with gold=10000, mail=1000, total=11000")
		local foundCGoldRow, foundCMailRow = false, false
		for _, r in ipairs(cat2.gold.items) do
			if r.char == charC and r.basis == "In-Transit Mail" and r.isGoldRow and r.total == 10000 and r.name:find("(In Mail)", 1, true) then
				foundCGoldRow = true
			end
		end
		for _, r in ipairs(cat2.mail.items) do
			if r.char == charC and r.itemID == 2447 and r.basis == "In-Transit Mail" and r.inTransit == true and r.total == 1000 then
				foundCMailRow = true
			end
		end
		check(foundCGoldRow and foundCMailRow, "Mira Frost shows both (In Mail) gold row and In-Transit Mail item row")
		check(p2.latestTotal == 125940 and p2.series[#p2.series].total == 125940,
			"Portfolio total conserved after preset-only alt send (-60c total postage): got " .. tostring(p2.latestTotal))
		check(o2.kpis.wealthChange == -60,
			"Overview wealthChange conserved to exact -60c postage: got " .. tostring(o2.kpis.wealthChange))

		-- Verify isRevalued == false path (Capture.ValueWealthItem unavailable) also preserves transitMailVal & transitGold
		local savedValFn = Capture.ValueWealthItem
		Capture.ValueWealthItem = nil
		Model.Invalidate()
		local pNoReval = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		Capture.ValueWealthItem = savedValFn
		Model.Invalidate()
		check(pNoReval.latestMail == 3000 and pNoReval.latestTotal == 125940 and pNoReval.series[#pNoReval.series].total == 125940,
			"isRevalued==false path preserves latestMail=3000 and latestTotal=125940, got mail=" .. tostring(pNoReval.latestMail) .. " total=" .. tostring(pNoReval.latestTotal))

		-- Step 3: Aldric Stone logs in and opens mailbox (4x Peacebloom + 30000c player mail + 5000c AH seller invoice)
		advanceTime(5)
		host.app.charKey = charB
		host.app.char = _G.MerchantMasterDB.chars[charB]
		curMoney = 20000
		local bInbox = {
			[1] = { sender = "Orin Vale", subject = "Supplies", money = 30000, cod = 0, hasItem = 1, invoice = nil, itemName = "Peacebloom", itemID = 2447, qty = 4 },
			[2] = { sender = "Auction House", subject = "Auction successful: Peacebloom (10)", money = 5000, cod = 0, hasItem = 0, invoice = "seller" },
		}
		_G.GetInboxNumItems = function() return #bInbox, #bInbox end
		_G.GetInboxHeaderInfo = function(idx)
			local m = bInbox[idx]
			if not m then return nil end
			return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function(idx)
			local m = bInbox[idx]
			if not m or not m.invoice then return nil end
			return m.invoice, "Peacebloom", "BuyerOne", 5000, 5000, 0, 250, 0, 0, 0, 10
		end
		_G.GetInboxItem = function(idx, slot)
			local m = bInbox[idx]
			if not m or not m.itemID or slot ~= 1 then return nil end
			return m.itemName, m.itemID, 134400, m.qty, 1, true
		end
		_G.GetInboxItemLink = function(idx, slot)
			local m = bInbox[idx]
			if not m or not m.itemID or slot ~= 1 then return nil end
			return "|Hitem:" .. tostring(m.itemID) .. "|h[" .. m.itemName .. "]|h"
		end

		local mailSnap = host.app.readMailboxOwnership(true, false)
		check(mailSnap ~= nil and mailSnap.inboxPlayerMoney == 30000 and mailSnap.inboxAHSellerMoney == 5000,
			"readMailboxOwnership computes inboxPlayerMoney=30000 excluding 5000c AH seller invoice (captured separately in inboxAHSellerMoney=5000)")
		host.app.CommitMailboxSnapshot(mailSnap)
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })

		local p3 = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		local o3 = Model.Compute("overview", { char = "all", econ = "Normal-Horde", period = "7d" })
		local byChar3 = {}
		for _, bc in ipairs(p3.byChar) do byChar3[bc.char] = bc end
		check(byChar3[charB].mail == 2000, "Aldric Stone opening mailbox has zero item double-count (mail==2000), got " .. tostring(byChar3[charB].mail))
		check(byChar3[charB].gold == 55000 and byChar3[charB].ahMailGold == 5000,
			"Aldric Stone retains 30000c unlooted alt gold + 5000c AH Sales in Mail until looted (gold==55000), got " .. tostring(byChar3[charB].gold))
		check(p3.latestTotal == 130940 and o3.kpis.wealthChange == 4940,
			"Total wealth conserved including 5000c unlooted AH sale when Aldric Stone opens mailbox before looting gold")

		-- Step 4: Aldric Stone loots the 30000c gold from Orin Vale -> inTransitMail settles cleanly
		advanceTime(2)
		Capture._preTakeMail(1)
		bInbox[1].money = 0
		curMoney = 50000
		fire("PLAYER_MONEY")
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })

		local bTransitLeft = 0
		for _, e in ipairs(_G.MerchantMasterLedgerDB.inTransitMail or {}) do
			if e.toChar == charB and e.fromChar ~= "Auction House" then bTransitLeft = bTransitLeft + 1 end
		end
		check(bTransitLeft == 0, "Aldric Stone non-AH inTransitMail settles completely after gold loot")

		local p4 = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		local o4 = Model.Compute("overview", { char = "all", econ = "Normal-Horde", period = "7d" })
		local byChar4, cat4 = {}, {}
		for _, bc in ipairs(p4.byChar) do byChar4[bc.char] = bc end
		for _, c in ipairs(p4.categories) do cat4[c.catKey] = c end
		local bHasInMailGold = false
		for _, r in ipairs(cat4.gold.items) do
			if r.char == charB and r.basis == "In-Transit Mail" then bHasInMailGold = true end
		end
		check(not bHasInMailGold, "Aldric Stone (In Mail) gold row disappears once gold is looted")
		check(byChar4[charB].gold == 55000 and byChar4[charB].mail == 2000 and byChar4[charB].total == 58000,
			"Aldric Stone post-loot totals stay exact (gold=55000 incl 5000c AH Sales in Mail, mail=2000, total=58000)")
		check(p4.latestTotal == 130940 and o4.kpis.wealthChange == 4940,
			"Final total wealth and Overview wealthChange remain strictly conserved (-60c postage + 5000c AH sale)")

		-- Step 5 (Review #387 P1 #1 & P2 #3): ReturnInboxItem + MAIL_SUCCESS with extra cash mail + AH_OUTBID/invType==''
		advanceTime(5)
		host.app.charKey = charA
		host.app.char = _G.MerchantMasterDB.chars[charA]
		curMoney = 59940
		sMoney, sCOD, sPrice = 12000, 0, 30
		sSlots = { [1] = { name = "Peacebloom", id = 2447, qty = 2 } }
		Capture._SnapshotCompose()
		curMoney = curMoney - 12000 - 30 -- 47910
		_G.SendMail("Aldric Stone")
		fire("MAIL_SEND_SUCCESS")
		-- Total now 125940 - 30 = 125910

		advanceTime(3)
		host.app.charKey = charB
		host.app.char = _G.MerchantMasterDB.chars[charB]
		curMoney = 50000
		local retInbox = {
			[1] = { sender = "Orin Vale", subject = "Return Test", money = 12000, cod = 0, hasItem = 1, invoice = "", itemName = "Peacebloom", itemID = 2447, qty = 2 },
			[2] = { sender = "Aldric Friend", subject = "Extra Cash", money = 15000, cod = 0, hasItem = 0, invoice = "" },
			[3] = { sender = "Auction House", subject = "Outbid on Peacebloom", money = 7000, cod = 0, hasItem = 0, invoice = nil },
			[4] = { sender = "Auction House", subject = "Auction successful: Peacebloom (4)", money = 4000, cod = 0, hasItem = 0, invoice = "" },
			[5] = { sender = "Orin Vale", subject = "Earlier Supplies", money = 0, cod = 0, hasItem = 1, invoice = nil, itemName = "Peacebloom", itemID = 2447, qty = 4 },
		}
		_G.GetInboxNumItems = function() return #retInbox, #retInbox end
		_G.GetInboxHeaderInfo = function(idx)
			local m = retInbox[idx]
			if not m then return nil end
			return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function(idx)
			local m = retInbox[idx]
			return m and m.invoice or nil
		end
		_G.GetInboxItem = function(idx, slot)
			local m = retInbox[idx]
			if not m or not m.itemID or slot ~= 1 then return nil end
			return m.itemName, m.itemID, 134400, m.qty, 1, true
		end
		_G.GetInboxItemLink = function(idx, slot)
			local m = retInbox[idx]
			if not m or not m.itemID or slot ~= 1 then return nil end
			return "|Hitem:" .. tostring(m.itemID) .. "|h[" .. m.itemName .. "]|h"
		end

		local snapRetCheck = host.app.readMailboxOwnership(true, false)
		check(snapRetCheck ~= nil and snapRetCheck.inboxPlayerMoney == 27000,
			"readMailboxOwnership counts invType=='' player mails (12000+15000=27000) and excludes AH_OUTBID + sold-subject, got " .. tostring(snapRetCheck and snapRetCheck.inboxPlayerMoney))
		host.app.CommitMailboxSnapshot(snapRetCheck)
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		local pBeforeRet = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		check(pBeforeRet.latestTotal == 140910, "pre-return portfolio includes unlooted 15000c player mail gold (125910 + 15000 = 140910c), got " .. tostring(pBeforeRet.latestTotal))

		-- Return slot 1 (Orin's 2x Peacebloom + 12000c) and fire MAIL_SUCCESS BEFORE delayed mailbox rescan
		Capture.ScanMailboxSnapshot(true)
		Capture._preReturnMail(1)
		fire("MAIL_SUCCESS")
		check(host.app.char.mail["Peacebloom"] == 4,
			"ReturnInboxItem + MAIL_SUCCESS decrements returned 2x Peacebloom from app.char.mail (6 -> 4), got " .. tostring(host.app.char.mail["Peacebloom"]))
		local pAfterRetImm = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		check(pAfterRetImm.latestTotal == 140910,
			"ReturnInboxItem + MAIL_SUCCESS immediately preserves 140910c with zero double-count before rescan, got " .. tostring(pAfterRetImm.latestTotal))

		-- Now remove slot 1 and commit full mailbox rescan (15000c extra cash mail still in inbox)
		table.remove(retInbox, 1)
		local snapPostRet = host.app.readMailboxOwnership(true, false)
		check(snapPostRet ~= nil and snapPostRet.inboxPlayerMoney == 15000,
			"post-return readMailboxOwnership inboxPlayerMoney==15000, got " .. tostring(snapPostRet and snapPostRet.inboxPlayerMoney))
		host.app.CommitMailboxSnapshot(snapPostRet)
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		local pAfterRetScan = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		check(pAfterRetScan.latestTotal == 140910,
			"ReturnInboxItem + MAIL_SUCCESS stays strictly 140910c after full rescan with extra 15000c cash mail in inbox, got " .. tostring(pAfterRetScan.latestTotal))

		-- Now loot the 15000c Aldric Friend cash mail (now at slot 1): DeductMailGold keeps total conserved at 140910c
		advanceTime(2)
		Capture._preTakeMail(1)
		retInbox[1].money = 0
		curMoney = curMoney + 15000
		fire("PLAYER_MONEY")
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		local pAfterCashLoot = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		check(pAfterCashLoot.latestTotal == 140910,
			"TakeInboxMoney of 15000c player mail via DeductMailGold preserves 140910c without double-counting, got " .. tostring(pAfterCashLoot.latestTotal))

		-- Step 6 (Review #387 P1 #2): Live Forever empty-realm '' Mira Frost single-char portfolio + inTransitItemsForTarget
		local emptyMira = "Normal-Horde--Mira Frost"
		_G.MerchantMasterDB.chars[emptyMira] = { name = "Mira Frost", economy = "Normal-Horde", faction = "Horde", realm = "", bags = {}, bank = {}, mail = {}, gear = {} }
		Store.SaveSnapshot(emptyMira, today, { gold = 5000, items = 0, bags = 0, bank = 0, mail = 0, gear = 0, listed = 0, econ = "Normal-Horde" }, {
			at = mockNow, econ = "Normal-Horde", cats = { bags = {}, bank = {}, mail = {}, gear = {}, listed = {} },
		})
		host.app.charKey = emptyMira
		host.app.char = _G.MerchantMasterDB.chars[emptyMira]
		Model.Invalidate()
		-- Mira Frost already has 2x Peacebloom (1000c) + 10000c gold in transit recorded under Normal-Horde-Forever-Mira Frost!
		local pMiraSingle = Model.Compute("portfolio", { char = emptyMira, econ = "Normal-Horde", period = "7d" })
		check(#pMiraSingle.byChar == 1 and pMiraSingle.byChar[1].char == emptyMira and pMiraSingle.latestTotal == 16000,
			"Single-char portfolio({ char = Normal-Horde--Mira Frost }) includes alias transit (5000+10000+1000=16000), got total=" .. tostring(pMiraSingle.latestTotal) .. " rows=" .. tostring(#pMiraSingle.byChar))
		local ownBreak = host.app.getItemOwnershipBreakdown and host.app.getItemOwnershipBreakdown(2447, "Peacebloom")
		check(ownBreak ~= nil and ownBreak.inTransit == 2,
			"app.getItemOwnershipBreakdown(2447) via inTransitItemsForTarget sees 2x alias transit on Normal-Horde--Mira Frost, got " .. tostring(ownBreak and ownBreak.inTransit))
	end)

	_G.MerchantMasterLedgerDB = oldLedger
	_G.MerchantMasterDB = oldHostDB
	host.app.charKey = oldCharKey
	host.app.char = oldAppChar
	host.app.scanGear = oldScanGear
	_G.GetMoney = oldMoney
	_G.GetRealmName = oldRealm
	host.GetItemMarketPrice = oldGetMarket
	host.GetVendorSellPrice = oldGetVendor
	host.IsItemSellable = oldIsSellable
	_G.GetSendMailMoney = oldSendMoney
	_G.GetSendMailCOD = oldSendCOD
	_G.GetSendMailPrice = oldSendPrice
	_G.GetSendMailItem = oldSendItem
	_G.GetSendMailItemLink = oldSendLink
	_G.SendMail = oldSendMail
	_G.GetInboxNumItems = oldInboxNum
	_G.GetInboxHeaderInfo = oldInboxHeader
	_G.GetInboxInvoiceInfo = oldInboxInvoice
	_G.GetInboxItem = oldInboxItem
	_G.GetInboxItemLink = oldInboxLink
	_G.ATTACHMENTS_MAX_SEND = oldAttachSend
	_G.ATTACHMENTS_MAX_RECEIVE = oldAttachRecv
	Store.Init()
	Model.Invalidate()
	check(ok, tostring(err))
end)

test("Round 1 DB.ownedAuctions Live AH Snapshot, Status 0/1 Split, Alias Merge & Wealth Conservation", function()
	local oldLedger = _G.MerchantMasterLedgerDB
	local oldHostDB = _G.MerchantMasterDB
	local oldCharKey = host.app.charKey
	local oldAppChar = host.app.char
	local oldMoney = _G.GetMoney
	local oldGetMarket = host.GetItemMarketPrice
	local oldGetVendor = host.GetVendorSellPrice
	local oldIsSellable = host.IsItemSellable
	local oldAHFrame = _G.AuctionHouseFrame
	local oldGetNumOwned = _G.C_AuctionHouse.GetNumOwnedAuctions
	local oldGetOwnedInfo = _G.C_AuctionHouse.GetOwnedAuctionInfo
	local oldQueryOwned = _G.C_AuctionHouse.QueryOwnedAuctions
	local oldThrottleReady = _G.C_AuctionHouse.IsThrottledMessageSystemReady
	local oldHasNewMail = _G.HasNewMail
	local oldBagInfo = _G.C_Container.GetContainerItemInfo
	local oldBagSlots = _G.C_Container.GetContainerNumSlots
	local oldVisited = Capture.visitedMailboxThisSession
	local oldBestMap = _G.C_Map and _G.C_Map.GetBestMapForUnit

	local charMain = "Normal-Horde-Forever-Tinker Spark"
	local charAlias = "Normal-Horde-Forever-Tinker"
	local yday = Store.DayKey(mockNow - 86400)
	local today = Store.DayKey(mockNow)

	local ok, err = pcall(function()
		if _G.C_Map then _G.C_Map.GetBestMapForUnit = function() return 1454 end end -- Orgrimmar (5% faction AH cut)
		if host.SniperEngine and host.SniperEngine.ResetNeutralCache then host.SniperEngine.ResetNeutralCache() end
		_G.GetMoney = function() return 500000 end
		_G.HasNewMail = function() return true end
		_G.C_Container.GetContainerNumSlots = function() return 0 end
		_G.C_Container.GetContainerItemInfo = function() return nil end
		host.GetItemMarketPrice = function(id)
			if id == 7506 then return 10000, "Saved AH" end
			return nil, nil
		end
		host.GetVendorSellPrice = function(id)
			if id == 7506 then return 500 end
			return 0
		end
		host.IsItemSellable = function() return true end

		_G.MerchantMasterLedgerDB = { schema = 1 }
		_G.MerchantMasterDB = {
			economy = "Normal-Horde",
			itemIDs = { ["Gnomish Universal Remote"] = 7506 },
			chars = {
				[charMain] = { name = "Tinker Spark", economy = "Normal-Horde", faction = "Horde", bags = {}, bank = {}, mail = {}, gear = {} },
				[charAlias] = { name = "Tinker", economy = "Normal-Horde", faction = "Horde", bags = {}, bank = {}, mail = {}, gear = {} },
			},
		}
		Store.Init()
		host.app.charKey = charMain
		host.app.char = _G.MerchantMasterDB.chars[charMain]
		host.app.cachedBagCounts = {}
		host.app.cachedBagCountsByID = {}
		Capture.visitedMailboxThisSession = false

		-- Seed 4 tracked DB.lots (valued at 40000c) and cost basis for 23 units (20 active + 3 soldPending)
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[7506] = {
				{ qty = 4, unit = 10000, auctionID = 9001, postedAt = mockNow - 600 },
			},
		}
		_G.MerchantMasterLedgerDB.basis["Normal-Horde"] = {
			[7506] = { qty = 23, avg = 6000 },
		}
		Store.SaveSnapshot(charMain, yday, { gold = 500000, items = 0, bags = 0, bank = 0, mail = 0, gear = 0, listed = 40000, econ = "Normal-Horde" })

		-- Fire OWNED_AUCTIONS_UPDATED with 20x active (status==0) + 3x Sold: (status==1) while HasNewMail()==true
		local ownedRows = {}
		for i = 1, 20 do
			ownedRows[#ownedRows + 1] = {
				auctionID = 9000 + i,
				itemKey = { itemID = 7506 },
				itemID = 7506,
				quantity = 1,
				status = 0,
				buyoutAmount = 10000,
			}
		end
		for i = 1, 3 do
			ownedRows[#ownedRows + 1] = {
				auctionID = 9100 + i,
				itemKey = { itemID = 7506 },
				itemID = 7506,
				quantity = 1,
				status = 1,
				buyoutAmount = 10000,
			}
		end
		_G.AuctionHouseFrame = makeWidget("Frame", "AuctionHouseFrame", _G.UIParent)
		_G.AuctionHouseFrame:Show()
		_G.C_AuctionHouse.GetNumOwnedAuctions = function() return #ownedRows end
		_G.C_AuctionHouse.GetOwnedAuctionInfo = function(idx) return ownedRows[idx] end

		fire("OWNED_AUCTIONS_UPDATED")

		local oa = _G.MerchantMasterLedgerDB.ownedAuctions and _G.MerchantMasterLedgerDB.ownedAuctions[charMain]
		check(type(oa) == "table" and oa.active[7506] == 20 and oa.soldPending[7506] == 3,
			"OWNED_AUCTIONS_UPDATED writes DB.ownedAuctions[char] with 20 active & 3 soldPending while HasNewMail()==true")

		-- Store.Rebuild() must NOT erase DB.ownedAuctions (outside ledger replay)
		Store.Rebuild()
		local oaAfterRebuild = _G.MerchantMasterLedgerDB.ownedAuctions and _G.MerchantMasterLedgerDB.ownedAuctions[charMain]
		check(type(oaAfterRebuild) == "table" and oaAfterRebuild.active[7506] == 20 and oaAfterRebuild.soldPending[7506] == 3,
			"Store.Rebuild preserves DB.ownedAuctions intact")
		-- Re-seed basis=23 (since synthetic basis had no ledger events) and verify AnalyzePortfolio includes ahSoldPending in phys (no false BASIS_EXCESS!)
		_G.MerchantMasterLedgerDB.basis["Normal-Horde"] = { [7506] = { qty = 23, avg = 6000 } }
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[7506] = { { qty = 4, unit = 10000, auctionID = 9001, postedAt = mockNow - 600 } },
		}

		local bd = analytics.Inventory.GetItemBreakdown(7506, "Normal-Horde")
		check(bd ~= nil and bd.ah == 20 and bd.ahActive == 20 and bd.ahSoldPending == 3,
			string.format("Inventory.GetItemBreakdown returns ah=20, ahActive=20, ahSoldPending=3 (got %s/%s/%s)",
				tostring(bd and bd.ah), tostring(bd and bd.ahActive), tostring(bd and bd.ahSoldPending)))

		-- Post-snapshot DB.lots delta adds newer uncaptured auctionID cleanly without double-counting existing byAuctionID
		_G.MerchantMasterLedgerDB.lots[charMain][7506][2] = { qty = 2, unit = 10000, auctionID = 9999, postedAt = mockNow + 10 }
		local bdDelta = analytics.Inventory.GetItemBreakdown(7506, "Normal-Horde")
		check(bdDelta.ah == 22 and bdDelta.ahActive == 22,
			"Post-snapshot DB.lots delta adds newer auctionID cleanly (expected 22, got " .. tostring(bdDelta.ah) .. ")")
		table.remove(_G.MerchantMasterLedgerDB.lots[charMain][7506], 2)

		-- AnalyzePortfolio must include ahSoldPending (20 + 3 = 23 == basis 23) and NOT emit false BASIS_EXCESS
		local audit = analytics.Inventory.AnalyzePortfolio({ char = charMain, econ = "Normal-Horde" })
		local sawBasisExcess = false
		for _, f in ipairs(audit.findings or {}) do
			if f.code == "BASIS_EXCESS" and f.itemID == 7506 then sawBasisExcess = true end
		end
		check(not sawBasisExcess, "AnalyzePortfolio counts ahSoldPending in phys so 20 active + 3 soldPending == 23 basis emits 0 false BASIS_EXCESS")

		-- Unified Portfolio valuation: oa.active (20 * 10000 = 200000) + oa.soldPendingGold (3 * 9500 = 28500) + gold (500000) = 728500
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		Model.Invalidate()
		local port = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		local over = Model.Compute("overview", { char = "all", econ = "Normal-Horde", period = "7d" })
		check(port.latestTotal == 728500 and port.latestListed == 200000 and port.latestGold == 528500 and over.kpis.wealthChange == 188500,
			string.format("Unified Portfolio reflects oa.active (200000) + oa.soldPendingGold (28500) + gold (500000) = 728500 (total=%s listed=%s gold=%s delta=%s)",
				tostring(port.latestTotal), tostring(port.latestListed), tostring(port.latestGold), tostring(over.kpis.wealthChange)))

		-- Empty-AH truth with unread mail: clearing AH to 0 sets Listed on AH = 0 immediately while preserving open DB.lots (4x) in Mail ("Pending / Overflow AH Mail")
		_G.C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
		_G.C_AuctionHouse.QueryOwnedAuctions = function() end
		_G.C_AuctionHouse.GetNumOwnedAuctions = function() return 0 end
		_G.C_AuctionHouse.GetOwnedAuctionInfo = function() return nil end
		Capture.ResetOwnedAuctionsSession()
		Capture.PrimeOwnedAuctionsQuery()
		advanceTime(0.30)
		fire("OWNED_AUCTIONS_UPDATED")
		Model.Invalidate()
		local portEmpty = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
		check(portEmpty.latestListed == 0 and portEmpty.latestMail == 40000 and portEmpty.latestTotal == 540000,
			string.format("Empty AH with unread mail sets Listed=0 and bridges 4x open DB.lots into Mail=40000 (total=540000), got listed=%s mail=%s total=%s",
				tostring(portEmpty.latestListed), tostring(portEmpty.latestMail), tostring(portEmpty.latestTotal)))
		local bdEmpty = analytics.Inventory.GetItemBreakdown(7506, "Normal-Horde")
		check(bdEmpty.ah == 0 and bdEmpty.inTransit == 0,
			"Unseen AH mail stays strictly excluded from GetItemBreakdown.ah and .inTransit")

		-- Store.MergeCharKey migrates DB.ownedAuctions from Forever single-word alias cleanly
		_G.MerchantMasterLedgerDB.ownedAuctions[charMain] = nil
		_G.MerchantMasterLedgerDB.ownedAuctions[charAlias] = {
			updatedAt = mockNow, econ = "Normal-Horde",
			active = { [7506] = 12 }, soldPending = { [7506] = 2 },
			byAuctionID = { [9501] = { itemID = 7506, qty = 12, status = 0 } },
		}
		local okMerge = Store.MergeCharKey(charAlias, charMain, _G.MerchantMasterDB.chars)
		check(okMerge == true
			and _G.MerchantMasterLedgerDB.ownedAuctions[charAlias] == nil
			and _G.MerchantMasterLedgerDB.ownedAuctions[charMain] ~= nil
			and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 12
			and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].soldPending[7506] == 2,
			"Store.MergeCharKey migrates DB.ownedAuctions from single-word alias to canonical Forever char cleanly")
	end)

	_G.MerchantMasterLedgerDB = oldLedger
	_G.MerchantMasterDB = oldHostDB
	host.app.charKey = oldCharKey
	host.app.char = oldAppChar
	_G.GetMoney = oldMoney
	host.GetItemMarketPrice = oldGetMarket
	host.GetVendorSellPrice = oldGetVendor
	host.IsItemSellable = oldIsSellable
	_G.AuctionHouseFrame = oldAHFrame
	_G.C_AuctionHouse.GetNumOwnedAuctions = oldGetNumOwned
	_G.C_AuctionHouse.GetOwnedAuctionInfo = oldGetOwnedInfo
	_G.C_AuctionHouse.QueryOwnedAuctions = oldQueryOwned
	_G.C_AuctionHouse.IsThrottledMessageSystemReady = oldThrottleReady
	_G.HasNewMail = oldHasNewMail
	_G.C_Container.GetContainerItemInfo = oldBagInfo
	_G.C_Container.GetContainerNumSlots = oldBagSlots
	Capture.visitedMailboxThisSession = oldVisited
	if _G.C_Map then _G.C_Map.GetBestMapForUnit = oldBestMap end
	if host.SniperEngine and host.SniperEngine.ResetNeutralCache then host.SniperEngine.ResetNeutralCache() end
	Store.Init()
	Model.Invalidate()
	check(ok, tostring(err))
end)

test("Round 2 Owned Auctions Settlement, 52h TTL, Snapshot Guards, Multisell PostItem & PrimeOwnedAuctionsQuery", function()
	local oldLedger = _G.MerchantMasterLedgerDB
	local oldHostDB = _G.MerchantMasterDB
	local oldCharKey = host.app.charKey
	local oldAppChar = host.app.char
	local oldBagCounts = host.app.cachedBagCounts
	local oldBagCountsByID = host.app.cachedBagCountsByID
	local oldBuyingMode = host.app._ahBuyingMode
	local oldGetMarket = host.GetItemMarketPrice
	local oldGetVendor = host.GetVendorSellPrice
	local oldIsSellable = host.IsItemSellable
	local oldMarketScan = host.MarketScan
	local oldAHChannel = host.AHChannel
	local oldAHCancelEngine = host.AHCancelEngine
	local oldAHFrame = _G.AuctionHouseFrame
	local oldRemovedSubj = _G.AUCTION_REMOVED_MAIL_SUBJECT
	local oldHasNewMail = _G.HasNewMail
	local oldGetNumOwned = _G.C_AuctionHouse.GetNumOwnedAuctions
	local oldGetOwnedInfo = _G.C_AuctionHouse.GetOwnedAuctionInfo
	local oldQueryOwned = _G.C_AuctionHouse.QueryOwnedAuctions
	local oldThrottleReady = _G.C_AuctionHouse.IsThrottledMessageSystemReady
	local oldQueryOwned = _G.C_AuctionHouse.QueryOwnedAuctions
	local oldIsThrottledReady = _G.C_AuctionHouse.IsThrottledMessageSystemReady
	local oldGetInboxItem = _G.GetInboxItem
	local oldVisited = Capture.visitedMailboxThisSession
	local oldNow, oldGetTime = mockNow, mockGetTime

	local charMain = "Normal-Horde-Forever-R2Goblin"

	local ok, err = pcall(function()
		_G.HasNewMail = function() return false end
		host.GetItemMarketPrice = function(id)
			if id == 7506 then return 10000, "Saved AH" end
			if id == 2447 then return 500, "Saved AH" end
			return nil, nil
		end
		host.GetVendorSellPrice = function(id)
			if id == 7506 then return 500 end
			return 10
		end
		host.IsItemSellable = function() return true end

		_G.MerchantMasterLedgerDB = { schema = 1 }
		_G.MerchantMasterDB = {
			economy = "Normal-Horde",
			itemIDs = { ["Gnomish Universal Remote"] = 7506, ["Peacebloom"] = 2447 },
			chars = {
				[charMain] = { name = "R2Goblin", economy = "Normal-Horde", faction = "Horde", bags = {}, bank = {}, mail = {}, gear = {} },
			},
		}
		Store.Init()
		host.app.charKey = charMain
		host.app.char = _G.MerchantMasterDB.chars[charMain]
		host.app.cachedBagCounts = {}
		host.app.cachedBagCountsByID = {}
		Capture.visitedMailboxThisSession = true
		if Store.IndexItemName then
			Store.IndexItemName("Gnomish Universal Remote", 7506)
			Store.IndexItemName("Peacebloom", 2447)
		end

		-- Ensure GetInboxItem respects slot == 1 during full mailCache scans
		_G.GetInboxItem = function(i, slot)
			if slot ~= nil and slot ~= 1 then return nil end
			local m = mail[i]
			if m and m.returned then return m.name or ("Item " .. m.id), m.id, 134400, m.qty or 20, 1, false end
		end

		-------------------------------------------------------------------------------------------
		-- [P0-1] Inventory.OnAuctionSettled (AH_SELL, AH_EXPIRE, unmatched external AH_CANCEL +
		--        live OnAuctionCanceled canceledQty absorption) & >52h STALE_OWNED_AH expiry
		-------------------------------------------------------------------------------------------
		local snapTime = mockNow
		analytics.Inventory.AcceptOwnedAuctionsSnapshot(
			charMain,
			"Normal-Horde",
			{ [7506] = 5 },
			{ [7506] = 3 },
			{
				[9601] = { itemID = 7506, qty = 5, status = 0 },
				[9602] = { itemID = 7506, qty = 3, status = 1 },
			},
			snapTime
		)
		-- Basis = 8 matches 5 active + 3 soldPending
		_G.MerchantMasterLedgerDB.basis["Normal-Horde"] = { [7506] = { qty = 8, avg = 6000 } }
		_G.MerchantMasterLedgerDB.inventory = _G.MerchantMasterLedgerDB.inventory or {}
		_G.MerchantMasterLedgerDB.inventory[charMain] = {
			econ = "Normal-Horde", updatedAt = snapTime, bankAt = snapTime, mailAt = snapTime,
			bags = {}, bank = {}, mail = {}, gear = {},
		}

		-- Guard: settledAt < oa.updatedAt must be ignored
		local chgOld, handOld = analytics.Inventory.OnAuctionSettled(charMain, 7506, 2, "AH_SELL", snapTime - 10)
		check(chgOld == false and handOld == false and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].soldPending[7506] == 3,
			"[P0-1] OnAuctionSettled ignores settledAt < oa.updatedAt")

		-- Real AH_SELL mail for 4x #7506: decrements soldPending (3 -> nil) FIRST, then active (5 -> 4),
		-- keeping phys (4) == basis (4) so AnalyzePortfolio emits ZERO false BASIS_DEFICIT!
		advanceTime(5)
		mail = { {
			id = 7506, qty = 4, days = 30, gross = 40000, deposit = 200, fee = 2000,
			money = 38200, name = "Gnomish Universal Remote", subject = "Auction successful: Gnomish Universal Remote (4)",
		} }
		fire("MAIL_SHOW")
		fire("MAIL_INBOX_UPDATE")
		TakeInboxMoney(1)
		fire("CLOSE_INBOX_ITEM", 1)
		advanceTime(0.6)
		fire("MAIL_CLOSED")

		local oaAfterSell = _G.MerchantMasterLedgerDB.ownedAuctions[charMain]
		check(oaAfterSell.soldPending[7506] == nil and oaAfterSell.active[7506] == 4,
			string.format("[P0-1] AH_SELL decrements soldPending first then active (soldPending=%s active=%s)",
				tostring(oaAfterSell.soldPending[7506]), tostring(oaAfterSell.active[7506])))
		local bdSell = analytics.Inventory.GetItemBreakdown(7506, "Normal-Horde")
		check(bdSell.ah == 4 and bdSell.ahActive == 4 and bdSell.ahSoldPending == 0,
			"[P0-1] Breakdown after AH_SELL reflects ahActive=4, ahSoldPending=0")
		local basisQtyAfterSell = _G.MerchantMasterLedgerDB.basis["Normal-Horde"][7506] and _G.MerchantMasterLedgerDB.basis["Normal-Horde"][7506].qty or 0
		check(basisQtyAfterSell == 4, "[P0-1] Basis dropped from 8 to 4 on 4x AH_SELL (got " .. tostring(basisQtyAfterSell) .. ")")
		local auditAfterSell = analytics.Inventory.AnalyzePortfolio({ char = charMain, econ = "Normal-Horde" })
		local sawBasisDeficit, sawBasisExcess = false, false
		for _, f in ipairs(auditAfterSell.findings or {}) do
			if f.itemID == 7506 and f.code == "BASIS_DEFICIT" then sawBasisDeficit = true end
			if f.itemID == 7506 and f.code == "BASIS_EXCESS" then sawBasisExcess = true end
		end
		check(not sawBasisDeficit and not sawBasisExcess,
			"[P0-1] OnAuctionSettled prevents false BASIS_DEFICIT/BASIS_EXCESS in AnalyzePortfolio after AH_SELL")

		-- Real AH_EXPIRE mail for 2x #7506: decrements active (4 -> 2)
		advanceTime(5)
		mail = { {
			id = 7506, qty = 2, days = 30, returned = true, invoice = "", money = 0,
			name = "Gnomish Universal Remote", subject = "Auction expired: Gnomish Universal Remote",
		} }
		fire("MAIL_SHOW")
		fire("MAIL_INBOX_UPDATE")
		TakeInboxItem(1, 1)
		fire("CLOSE_INBOX_ITEM", 1)
		advanceTime(0.6)
		fire("MAIL_CLOSED")

		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 2,
			"[P0-1] AH_EXPIRE mail decrements ownedAuctions.active cleanly (4 -> 2, got "
				.. tostring(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506]) .. ")")

		-- Unmatched external mail AH_CANCEL (ZERO DB.lots rows!) + repeated inspection idempotency +
		-- live OnAuctionCanceled canceledQty absorption (zero double-decrement!)
		_G.MerchantMasterLedgerDB.lots[charMain] = nil
		advanceTime(5)
		analytics.Inventory.AcceptOwnedAuctionsSnapshot(
			charMain,
			"Normal-Horde",
			{ [7506] = 6 },
			{},
			{
				[9701] = { itemID = 7506, qty = 2, status = 0 },
				[9702] = { itemID = 7506, qty = 4, status = 0 },
			},
			mockNow
		)
		-- External cancel mail (no DB.lots row, no live AUCTION_CANCELED): decrements 6 -> 4 cleanly
		advanceTime(2)
		mail = { {
			id = 7506, qty = 2, days = 30, returned = true, invoice = "", money = 0,
			name = "Gnomish Universal Remote", subject = "Auction cancelled: Gnomish Universal Remote",
		} }
		fire("MAIL_SHOW")
		fire("MAIL_INBOX_UPDATE")
		TakeInboxItem(1, 1)
		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 4,
			"[P0-1] Unmatched external AH_CANCEL mail decrements ownedAuctions.active (6 -> 4) eliminating 2Q double-count")
		-- Repeated inspection of same mail slot must NOT double-decrement!
		TakeInboxItem(1, 1)
		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 4,
			"[P0-1] Repeated inspection of unmatched AH_CANCEL mail does NOT double-decrement")
		fire("MAIL_CLOSED")

		-- Live AUCTION_CANCELED (auctionID 9701, qty 2) decrements active 4 -> 2 and records canceledQty=2;
		-- subsequent cancel return mail (using localized AUCTION_REMOVED_MAIL_SUBJECT) absorbs canceledQty without double-decrementing!
		fire("AUCTION_CANCELED", 9701)
		local oaAfterLiveCancel = _G.MerchantMasterLedgerDB.ownedAuctions[charMain]
		check(oaAfterLiveCancel.active[7506] == 2
			and oaAfterLiveCancel.canceledQty and oaAfterLiveCancel.canceledQty[7506] == 2,
			"[P0-1] Live OnAuctionCanceled decrements active (4 -> 2) and records canceledQty=2")

		advanceTime(2)
		_G.AUCTION_REMOVED_MAIL_SUBJECT = "Auction removed: %s"
		mail = { {
			id = 7506, qty = 2, days = 30, returned = true, invoice = "", money = 0,
			name = "Gnomish Universal Remote", subject = "Auction removed: Gnomish Universal Remote",
		} }
		fire("MAIL_SHOW")
		fire("MAIL_INBOX_UPDATE")
		TakeInboxItem(1, 1)
		fire("MAIL_CLOSED")
		check(oaAfterLiveCancel.active[7506] == 2 and (oaAfterLiveCancel.canceledQty[7506] == nil),
			"[P0-1] Cancel return mail absorbs live canceledQty=2 cleanly without double-decrementing active (active="
				.. tostring(oaAfterLiveCancel.active[7506]) .. ")")

		-- >52h stale ownedAuctions expiry: ignored in GetItemBreakdown, emits STALE_OWNED_AH in AnalyzePortfolio, pruned in SyncPortfolio
		_G.MerchantMasterLedgerDB.ownedAuctions[charMain] = {
			updatedAt = mockNow - (53 * 3600),
			econ = "Normal-Horde",
			active = { [7506] = 15 },
			soldPending = { [7506] = 2 },
			byAuctionID = { [9750] = { itemID = 7506, qty = 15, status = 0 } },
		}
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[7506] = { { qty = 9, unit = 10000, auctionID = 9751, postedAt = mockNow - (53 * 3600) } },
		}
		analytics.Inventory.version = (analytics.Inventory.version or 1) + 1
		local bdStale = analytics.Inventory.GetItemBreakdown(7506, "Normal-Horde")
		check(bdStale.hasOwnedSnap == false and bdStale.hasCurCharOwnedSnap == false
			and bdStale.ah == 0 and bdStale.ahActive == 0 and bdStale.ahSoldPending == 0,
			string.format("[P0-1] >52h stale ownedAuctions & expired lots ignored in GetItemBreakdown (hasOwned=%s ah=%s sold=%s)",
				tostring(bdStale.hasOwnedSnap), tostring(bdStale.ah), tostring(bdStale.ahSoldPending)))
		local auditStale = analytics.Inventory.AnalyzePortfolio({ char = charMain, econ = "Normal-Horde" })
		local sawStaleOwned = false
		for _, f in ipairs(auditStale.findings or {}) do
			if f.code == "STALE_OWNED_AH" and f.char == charMain and f.storedQty == 17 then
				sawStaleOwned = true
			end
		end
		check(sawStaleOwned and auditStale.summary and (auditStale.summary.stale or 0) >= 1,
			"[P0-1] AnalyzePortfolio emits STALE_OWNED_AH (storedQty=17) under summary.stale for >52h ownedAuctions")
		analytics.Inventory.SyncPortfolio({ char = charMain, econ = "Normal-Horde", pruneStaleOwnedAuctions = true })
		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain] == nil,
			"[P0-1] SyncPortfolio prunes >52h expired DB.ownedAuctions entry cleanly")

		-------------------------------------------------------------------------------------------
		-- [P1-1] captureOwnedAuctionsSnapshot: unresolved streaming rows rejected, allowEmpty=false
		--        default when unqueried/unclosed, empty allowed when queried or canceled to 0
		-------------------------------------------------------------------------------------------
		_G.AuctionHouseFrame = makeWidget("Frame", "AuctionHouseFrame", _G.UIParent)
		_G.AuctionHouseFrame:Show()
		local queryOwnedCalls = 0
		_G.C_AuctionHouse.QueryOwnedAuctions = function()
			queryOwnedCalls = queryOwnedCalls + 1
		end
		_G.C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
		Capture.InstallHooks()

		-- Seed baseline valid snapshot (10x #7506)
		analytics.Inventory.AcceptOwnedAuctionsSnapshot(
			charMain, "Normal-Horde",
			{ [7506] = 10 }, {},
			{ [9800] = { itemID = 7506, qty = 10, status = 0 } },
			mockNow
		)

		-- Unresolved streaming row (resolvedRows=1 < n=2) -> MUST reject & keep 10x
		local streamRows = {
			{ auctionID = 9801, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 5, status = 0 },
			{ auctionID = 9802, quantity = 1, status = 0 }, -- missing itemKey/itemID/itemLink
		}
		_G.C_AuctionHouse.GetNumOwnedAuctions = function() return #streamRows end
		_G.C_AuctionHouse.GetOwnedAuctionInfo = function(idx) return streamRows[idx] end
		fire("OWNED_AUCTIONS_UPDATED")
		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 10,
			"[P1-1] captureOwnedAuctionsSnapshot rejects partial streaming snapshot when resolvedRows < n")

		-- Direct AcceptOwnedAuctionsSnapshot default allowEmpty == false rejects empty snapshot
		local _, chgEmptyDirect = analytics.Inventory.AcceptOwnedAuctionsSnapshot(charMain, "Normal-Horde", {}, {}, {}, mockNow)
		check(chgEmptyDirect == false and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 10,
			"[P1-1] Inventory.AcceptOwnedAuctionsSnapshot defaults to allowEmpty=false and rejects empty snapshot")

		-- Unqueried & uncanceled empty OWNED_AUCTIONS_UPDATED while AH open -> rejected (allowEmpty == false)
		Capture.ResetOwnedAuctionsSession()
		streamRows = {}
		fire("OWNED_AUCTIONS_UPDATED")
		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 10,
			"[P1-1] captureOwnedAuctionsSnapshot rejects empty OWNED_AUCTIONS_UPDATED when unqueried and uncanceled")

		-- AH closed while queried -> n == 0 still rejected (not ahShown and n == 0)
		Capture.ResetOwnedAuctionsSession()
		_G.C_AuctionHouse.QueryOwnedAuctions({})
		_G.AuctionHouseFrame:Hide()
		fire("OWNED_AUCTIONS_UPDATED")
		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 10,
			"[P1-1] captureOwnedAuctionsSnapshot rejects empty snapshot when AH frame is closed")

		-- AH open + QueryOwnedAuctions called -> empty snapshot ACCEPTED
		_G.AuctionHouseFrame:Show()
		Capture.ResetOwnedAuctionsSession()
		_G.C_AuctionHouse.QueryOwnedAuctions({})
		fire("OWNED_AUCTIONS_UPDATED")
		check(next(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active) == nil,
			"[P1-1] captureOwnedAuctionsSnapshot accepts empty snapshot when queried in open AH session")

		-- AH open + canceled to 0 (AUCTION_CANCELED) -> empty snapshot ACCEPTED
		analytics.Inventory.AcceptOwnedAuctionsSnapshot(
			charMain, "Normal-Horde",
			{ [7506] = 1 }, {},
			{ [9810] = { itemID = 7506, qty = 1, status = 0 } },
			mockNow
		)
		Capture.ResetOwnedAuctionsSession()
		fire("AUCTION_CANCELED", 9810)
		fire("OWNED_AUCTIONS_UPDATED")
		check(next(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active) == nil,
			"[P1-1] captureOwnedAuctionsSnapshot accepts empty snapshot when canceled to 0 in session")

		-------------------------------------------------------------------------------------------
		-- [P1-2] Multisell PostItem(qty=3) does NOT over-confirm unverified/waiting unrelated p2
		-------------------------------------------------------------------------------------------
		_G.MerchantMasterLedgerDB.days = {}
		_G.MerchantMasterLedgerDB.lots = {}
		Store.Rebuild()
		for i = #Capture._pendingPostQueue, 1, -1 do table.remove(Capture._pendingPostQueue, i) end

		bag = { [2447] = 1, [7506] = 3 } -- sorted slots: slot 1 = #2447, slot 2 = #7506
		local loc2447 = ItemLocation:CreateFromBagAndSlot(0, 1)
		local loc7506 = ItemLocation:CreateFromBagAndSlot(0, 2)
		streamRows = {}
		_G.C_AuctionHouse.GetNumOwnedAuctions = function() return #streamRows end
		_G.C_AuctionHouse.GetOwnedAuctionInfo = function(idx) return streamRows[idx] end

		-- PostItem multisell qty=3 for #7506 (p1), then unverified waiting PostItem qty=1 for unrelated #2447 (p2)
		_G.C_AuctionHouse.PostItem(loc7506, 1, 3, 10000, 10000)
		_G.C_AuctionHouse.PostItem(loc2447, 1, 1, 5000, 5000)
		check(#Capture._pendingPostQueue == 2
			and Capture._pendingPostQueue[1].itemID == 7506 and Capture._pendingPostQueue[1].isMultisell == true
			and Capture._pendingPostQueue[2].itemID == 2447 and Capture._pendingPostQueue[2].unverified == true,
			"[P1-2] Pending post queue holds multisell p1 (#7506 qty=3) and unverified p2 (#2447 qty=1)")

		-- AH reports the 3 multisell #7506 auctions ONLY (0 #2447 auctions)
		streamRows = {
			{ auctionID = 9901, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 1, status = 0 },
			{ auctionID = 9902, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 1, status = 0 },
			{ auctionID = 9903, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 1, status = 0 },
		}
		fire("OWNED_AUCTIONS_UPDATED")

		local postsAfterMulti = rawRows("AH_POST")
		check(#postsAfterMulti == 1 and postsAfterMulti[1].itemID == 7506 and postsAfterMulti[1].qty == 3,
			"[P1-2] Multisell PostItem(qty=3) confirms ONLY #7506 (got " .. tostring(#postsAfterMulti) .. " AH_POST rows)")
		check(#Capture._pendingPostQueue == 1 and Capture._pendingPostQueue[1].itemID == 2447,
			"[P1-2] Unverified waiting unrelated p2 (#2447) stays unconfirmed after multisell OWNED_AUCTIONS_UPDATED")

		-- Even if a 4th unrelated external auction (#10561) appears (curCount > p2.ownedCount), unverified/needsConfirmation p2 is STILL not falsely confirmed
		Capture._pendingPostQueue[1].needsConfirmation = true
		streamRows[4] = { auctionID = 9904, itemKey = { itemID = 10561 }, itemID = 10561, quantity = 1, status = 0 }
		fire("OWNED_AUCTIONS_UPDATED")
		local postsAfterExtra = rawRows("AH_POST")
		check(#postsAfterExtra == 1 and #Capture._pendingPostQueue == 1 and Capture._pendingPostQueue[1].itemID == 2447,
			"[P1-2] Fallback loop honors isPendingPostAwaitingConfirm and never over-confirms waiting p2 on unrelated count increase")
		for i = #Capture._pendingPostQueue, 1, -1 do table.remove(Capture._pendingPostQueue, i) end

		-------------------------------------------------------------------------------------------
		-- [P1-3] PrimeOwnedAuctionsQuery aborts when MarketScan.GetState().active, AHChannel.IsBusy,
		--        or AHCancelEngine.lastOwnedQueryAt > 0, and succeeds when all clear
		-------------------------------------------------------------------------------------------
		_G.AuctionHouseFrame:Show()
		host.app._ahBuyingMode = false
		local msActive, msBagScan, chBusy, cancelLastQ = false, false, false, 0
		host.MarketScan = {
			GetState = function() return { active = msActive } end,
			HasActiveBagScan = function() return msBagScan end,
		}
		host.AHChannel = {
			IsBusy = function() return chBusy end,
		}
		host.AHCancelEngine = {
			GetState = function()
				return { pendingOwnedRefresh = false, ownedLoaded = false, scanning = false, lastOwnedQueryAt = cancelLastQ }
			end,
		}

		local function runPrime()
			Capture.ResetOwnedAuctionsSession()
			queryOwnedCalls = 0
			local scheduled = Capture.PrimeOwnedAuctionsQuery()
			advanceTime(0.35)
			return scheduled, queryOwnedCalls
		end

		-- Abort 1: MarketScan.GetState().active == true
		msActive, msBagScan, chBusy, cancelLastQ = true, false, false, 0
		local _, q1 = runPrime()
		check(q1 == 0, "[P1-3] PrimeOwnedAuctionsQuery aborts when MarketScan.GetState().active == true")

		-- Abort 2: MarketScan.HasActiveBagScan() == true
		msActive, msBagScan, chBusy, cancelLastQ = false, true, false, 0
		local _, q2 = runPrime()
		check(q2 == 0, "[P1-3] PrimeOwnedAuctionsQuery aborts when MarketScan.HasActiveBagScan() == true")

		-- Abort 3: AHChannel.IsBusy() == true
		msActive, msBagScan, chBusy, cancelLastQ = false, false, true, 0
		local _, q3 = runPrime()
		check(q3 == 0, "[P1-3] PrimeOwnedAuctionsQuery aborts when AHChannel.IsBusy() == true")

		-- Abort 4: AHCancelEngine.lastOwnedQueryAt > 0
		msActive, msBagScan, chBusy, cancelLastQ = false, false, false, mockNow - 10
		local _, q4 = runPrime()
		check(q4 == 0, "[P1-3] PrimeOwnedAuctionsQuery aborts when AHCancelEngine.lastOwnedQueryAt > 0")

		-- Success: all clear
		msActive, msBagScan, chBusy, cancelLastQ = false, false, false, 0
		local schedOk, q5 = runPrime()
		check(schedOk == true and q5 == 1,
			"[P1-3] PrimeOwnedAuctionsQuery fires QueryOwnedAuctions once when MarketScan/AHChannel/AHCancelEngine are all clear (got " .. tostring(q5) .. ")")

		-- Idempotent within same AH session (already queried -> returns false and does not re-query)
		local schedDup = Capture.PrimeOwnedAuctionsQuery()
		advanceTime(0.35)
		check(schedDup == false and queryOwnedCalls == 1,
			"[P1-3] PrimeOwnedAuctionsQuery does not re-query within the same AH session")

		-- Restore real AH host modules before Round 3 event-driven regression checks
		host.MarketScan = oldMarketScan
		host.AHChannel = oldAHChannel
		host.AHCancelEngine = oldAHCancelEngine

		-------------------------------------------------------------------------------------------
		-- [R3 P1-1] Pre-snapshot AH_SELL / AH_EXPIRE / AH_CANCEL mailArrival guard &
		--           live OnAuctionCanceled -> OWNED_AUCTIONS_UPDATED canceledQty preservation
		-------------------------------------------------------------------------------------------
		do
			_G.MerchantMasterLedgerDB.seenMail = {}
			_G.MerchantMasterLedgerDB.lots[charMain] = nil
			_G.MerchantMasterLedgerDB.ownedAuctions[charMain] = nil
			advanceTime(120)
			local r3SnapAt = mockNow
			analytics.Inventory.AcceptOwnedAuctionsSnapshot(
				charMain,
				"Normal-Horde",
				{ [7506] = 5 },
				{},
				{ [9950] = { itemID = 7506, qty = 5, status = 0 } },
				r3SnapAt
			)

			-- 1. Pre-snapshot AH_SELL mail (days=29.9 -> mailArrivedAt < oa.updatedAt) looted 20s after snapshot
			--    must record the sale row WITHOUT decrementing remaining oa.active (stays 5, not 1)
			advanceTime(20)
			local sellBefore = #rawRows("AH_SELL")
			mail = { {
				id = 7506, qty = 4, days = 29.9, gross = 40000, deposit = 200, fee = 2000,
				money = 38200, name = "Gnomish Universal Remote", subject = "Auction successful: Gnomish Universal Remote (4)",
			} }
			fire("MAIL_SHOW")
			fire("MAIL_INBOX_UPDATE")
			TakeInboxMoney(1)
			fire("CLOSE_INBOX_ITEM", 1)
			advanceTime(0.6)
			fire("MAIL_CLOSED")
			check(#rawRows("AH_SELL") == sellBefore + 1
				and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 5,
				"[R3 P1-1] Pre-snapshot AH_SELL mail (days=29.9) records sale without decrementing remaining oa.active (got "
					.. tostring(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506]) .. ")")

			-- 2. Pre-snapshot AH_EXPIRE mail (days=29.9) looted after snapshot keeps oa.active == 5 (not 2)
			advanceTime(5)
			local expBefore = #rawRows("AH_EXPIRE")
			mail = { {
				id = 7506, qty = 3, days = 29.9, returned = true, invoice = "", money = 0,
				name = "Gnomish Universal Remote", subject = "Auction expired: Gnomish Universal Remote",
			} }
			fire("MAIL_SHOW")
			fire("MAIL_INBOX_UPDATE")
			TakeInboxItem(1, 1)
			fire("CLOSE_INBOX_ITEM", 1)
			advanceTime(0.6)
			fire("MAIL_CLOSED")
			check(#rawRows("AH_EXPIRE") == expBefore + 1
				and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 5,
				"[R3 P1-1] Pre-snapshot AH_EXPIRE mail (days=29.9) records expiry without decrementing remaining oa.active (got "
					.. tostring(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506]) .. ")")

			-- 3. Pre-snapshot AH_CANCEL mail (days=29.9) leaves oa.active == 5 both unmatched (no DB.lots) and matched (open DB.lots)
			advanceTime(5)
			mail = { {
				id = 7506, qty = 2, days = 29.9, returned = true, invoice = "", money = 0,
				name = "Gnomish Universal Remote", subject = "Auction cancelled: Gnomish Universal Remote",
			} }
			fire("MAIL_SHOW")
			fire("MAIL_INBOX_UPDATE")
			TakeInboxItem(1, 1)
			fire("CLOSE_INBOX_ITEM", 1)
			advanceTime(0.6)
			fire("MAIL_CLOSED")
			check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 5,
				"[R3 P1-1] Pre-snapshot unmatched AH_CANCEL mail (days=29.9) does not decrement remaining oa.active (got "
					.. tostring(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506]) .. ")")

			_G.MerchantMasterLedgerDB.lots[charMain] = {
				[7506] = { { qty = 1, unit = 10000, auctionID = 9951, postedAt = r3SnapAt - 7200 } },
			}
			local cancelBefore = #rawRows("AH_CANCEL")
			advanceTime(5)
			mail = { {
				id = 7506, qty = 1, days = 29.9, returned = true, invoice = "", money = 0,
				name = "Gnomish Universal Remote", subject = "Auction cancelled: Gnomish Universal Remote",
			} }
			fire("MAIL_SHOW")
			fire("MAIL_INBOX_UPDATE")
			TakeInboxItem(1, 1)
			fire("CLOSE_INBOX_ITEM", 1)
			advanceTime(0.6)
			fire("MAIL_CLOSED")
			check(#rawRows("AH_CANCEL") == cancelBefore + 1
				and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 5,
				"[R3 P1-1] Pre-snapshot matched AH_CANCEL mail (days=29.9) records cancel without decrementing remaining oa.active (got "
					.. tostring(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506]) .. ")")
			_G.MerchantMasterLedgerDB.lots[charMain] = nil

			-- 4. Live OnAuctionCanceled -> immediate OWNED_AUCTIONS_UPDATED (AcceptOwnedAuctionsSnapshot) preserves canceledQty
			--    so looting cancel return mail shortly afterwards absorbs canceledQty cleanly without double-decrementing oa.active
			_G.MerchantMasterLedgerDB.seenMail = {}
			_G.AuctionHouseFrame:Show()
			advanceTime(30)
			analytics.Inventory.AcceptOwnedAuctionsSnapshot(
				charMain,
				"Normal-Horde",
				{ [7506] = 7 },
				{},
				{
					[9961] = { itemID = 7506, qty = 2, status = 0 },
					[9962] = { itemID = 7506, qty = 5, status = 0 },
				},
				mockNow
			)
			-- Live cancel 2 of 7 (#9961) -> active 7 -> 5, canceledQty = 2
			fire("AUCTION_CANCELED", 9961)
			local oaLiveR3 = _G.MerchantMasterLedgerDB.ownedAuctions[charMain]
			check(oaLiveR3 and oaLiveR3.active[7506] == 5
				and oaLiveR3.canceledQty
				and oaLiveR3.canceledQty[7506] == 2,
				string.format("[R3 P1-1] Live AUCTION_CANCELED drops active 7 -> 5 and seeds canceledQty=2 (active=%s canceledQty=%s)",
					tostring(oaLiveR3 and oaLiveR3.active[7506]),
					tostring(oaLiveR3 and oaLiveR3.canceledQty and oaLiveR3.canceledQty[7506])))

			-- Immediate OWNED_AUCTIONS_UPDATED reports remaining 5 active (#9962) -> MUST preserve canceledQty=2
			advanceTime(1)
			streamRows = {
				{ auctionID = 9962, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 5, status = 0 },
			}
			_G.C_AuctionHouse.GetNumOwnedAuctions = function() return #streamRows end
			_G.C_AuctionHouse.GetOwnedAuctionInfo = function(idx) return streamRows[idx] end
			fire("OWNED_AUCTIONS_UPDATED")
			local oaPreserved = _G.MerchantMasterLedgerDB.ownedAuctions[charMain]
			check(oaPreserved.active[7506] == 5
				and oaPreserved.canceledQty and oaPreserved.canceledQty[7506] == 2,
				"[R3 P1-1] Immediate OWNED_AUCTIONS_UPDATED preserves unabsorbed canceledQty=2 across AcceptOwnedAuctionsSnapshot")

			-- Stale pre-snapshot cancel mail (days=29.9, older than firstAt - 120s) must NOT steal the fresh live canceledQty!
			advanceTime(2)
			mail = { {
				id = 7506, qty = 2, days = 29.9, returned = true, invoice = "", money = 0,
				name = "Gnomish Universal Remote", subject = "Auction cancelled: Gnomish Universal Remote",
			} }
			fire("MAIL_SHOW")
			fire("MAIL_INBOX_UPDATE")
			TakeInboxItem(1, 1)
			fire("MAIL_CLOSED")
			check(oaPreserved.active[7506] == 5
				and oaPreserved.canceledQty and oaPreserved.canceledQty[7506] == 2,
				"[R3 P1-1] Stale pre-snapshot cancel mail (days=29.9) does not steal fresh live canceledQty=2")

			-- Looting live cancel return mail shortly after OWNED_AUCTIONS_UPDATED (days=30, mailArrivedAt >= snapAt):
			-- absorbs preserved canceledQty=2 cleanly without deducting a 2nd time from remaining active (stays 5, not 3)!
			advanceTime(7)
			mail = { {
				id = 7506, qty = 2, days = 30, returned = true, invoice = "", money = 0,
				name = "Gnomish Universal Remote", subject = "Auction cancelled: Gnomish Universal Remote",
			} }
			fire("MAIL_SHOW")
			fire("MAIL_INBOX_UPDATE")
			TakeInboxItem(1, 1)
			mail = {}
			fire("MAIL_INBOX_UPDATE")
			fire("MAIL_CLOSED")
			check(oaPreserved.active[7506] == 5
				and (oaPreserved.canceledQty == nil or oaPreserved.canceledQty[7506] == nil),
				"[R3 P1-1] Cancel return mail (days=30) absorbs preserved canceledQty=2 without double-decrementing active (got "
					.. tostring(oaPreserved.active[7506]) .. ")")

			-- Also cover return mail with slight arrival lag (days = 30 - 10/86400 -> mailArrivedAt == cancelTs < snapAt):
			-- absorbs preserved canceledQty cleanly BEFORE the sat < snapAt guard while keeping remaining active untouched
			_G.MerchantMasterLedgerDB.seenMail = {}
			advanceTime(30)
			analytics.Inventory.AcceptOwnedAuctionsSnapshot(
				charMain,
				"Normal-Horde",
				{ [7506] = 7 },
				{},
				{
					[9971] = { itemID = 7506, qty = 2, status = 0 },
					[9972] = { itemID = 7506, qty = 5, status = 0 },
				},
				mockNow
			)
			fire("AUCTION_CANCELED", 9971)
			advanceTime(1)
			streamRows = {
				{ auctionID = 9972, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 5, status = 0 },
			}
			fire("OWNED_AUCTIONS_UPDATED")
			local oaSkew = _G.MerchantMasterLedgerDB.ownedAuctions[charMain]
			advanceTime(9)
			mail = { {
				id = 7506, qty = 2, days = 30 - (10 / 86400), returned = true, invoice = "", money = 0,
				name = "Gnomish Universal Remote", subject = "Auction cancelled: Gnomish Universal Remote",
			} }
			fire("MAIL_SHOW")
			fire("MAIL_INBOX_UPDATE")
			TakeInboxItem(1, 1)
			mail = {}
			fire("MAIL_INBOX_UPDATE")
			fire("MAIL_CLOSED")
			check(oaSkew.active[7506] == 5
				and (oaSkew.canceledQty == nil or oaSkew.canceledQty[7506] == nil),
				"[R3 P1-1] Cancel return mail (days=30-10/86400) absorbs preserved canceledQty cleanly even when mailArrivedAt < snapAt (got "
					.. tostring(oaSkew.active[7506]) .. ")")
		end

		-------------------------------------------------------------------------------------------
		-- [R3 P2-1] Forever alias consolidation (Store.MergeCharKey & Inventory.SyncPortfolio)
		--           keeps the fresher ownedAuctions.updatedAt snapshot
		-------------------------------------------------------------------------------------------
		do
			local p2Alias = "Normal-Horde-Forever-R3Merge"
			local p2AliasOlder = "Normal-Horde-R3Merge"
			local p2Canon = "Normal-Horde-Forever-R3Merge Stone"
			_G.MerchantMasterDB.chars[p2Alias] = { name = "R3Merge", economy = "Normal-Horde", faction = "Horde", bags = {} }
			_G.MerchantMasterDB.chars[p2AliasOlder] = { name = "R3Merge", economy = "Normal-Horde", faction = "Horde", bags = {} }
			_G.MerchantMasterDB.chars[p2Canon] = { name = "R3Merge Stone", economy = "Normal-Horde", faction = "Horde", bags = {} }

			-- 1. Store.MergeCharKey: fresher srcOwned.updatedAt overwrites older non-zero dstOwned.updatedAt
			_G.MerchantMasterLedgerDB.ownedAuctions[p2Canon] = {
				updatedAt = mockNow - 600, econ = "Normal-Horde",
				active = { [7506] = 4 }, soldPending = {},
				byAuctionID = { [9980] = { itemID = 7506, qty = 4, status = 0 } },
			}
			_G.MerchantMasterLedgerDB.ownedAuctions[p2Alias] = {
				updatedAt = mockNow, econ = "Normal-Horde",
				active = { [7506] = 14 }, soldPending = { [7506] = 1 },
				byAuctionID = { [9981] = { itemID = 7506, qty = 14, status = 0 } },
			}
			local okFresh = Store.MergeCharKey(p2Alias, p2Canon, _G.MerchantMasterDB.chars)
			check(okFresh == true
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2Alias] == nil
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2Canon] ~= nil
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2Canon].updatedAt == mockNow
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2Canon].active[7506] == 14
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2Canon].soldPending[7506] == 1,
				"[R3 P2-1] Store.MergeCharKey keeps fresher src ownedAuctions snapshot over older non-zero dst snapshot")

			-- 2. Store.MergeCharKey: stale srcOwned.updatedAt does NOT overwrite fresher dstOwned.updatedAt
			_G.MerchantMasterLedgerDB.ownedAuctions[p2AliasOlder] = {
				updatedAt = mockNow - 1200, econ = "Normal-Horde",
				active = { [7506] = 1 }, soldPending = {},
				byAuctionID = { [9982] = { itemID = 7506, qty = 1, status = 0 } },
			}
			local okStale = Store.MergeCharKey(p2AliasOlder, p2Canon, _G.MerchantMasterDB.chars)
			check(okStale == true
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2AliasOlder] == nil
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2Canon].updatedAt == mockNow
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2Canon].active[7506] == 14,
				"[R3 P2-1] Store.MergeCharKey preserves fresher dst ownedAuctions snapshot over older src snapshot")

			-- 3. Inventory.SyncPortfolio (Forever surname migration + cleanupAliasChars fallback path):
			--    both keep the fresher ownedAuctions.updatedAt snapshot
			local p2SyncOld = "Normal-Horde-Forever-R3Sync"
			local p2SyncNew = "Normal-Horde-Forever-R3Sync Stone"
			_G.MerchantMasterDB.chars[p2SyncOld] = { name = "R3Sync", economy = "Normal-Horde", faction = "Horde", bags = {} }
			_G.MerchantMasterDB.chars[p2SyncNew] = { name = "R3Sync Stone", economy = "Normal-Horde", faction = "Horde", bags = {} }
			_G.MerchantMasterLedgerDB.ownedAuctions[p2SyncNew] = {
				updatedAt = mockNow - 400, econ = "Normal-Horde",
				active = { [7506] = 2 }, soldPending = {},
				byAuctionID = { [9983] = { itemID = 7506, qty = 2, status = 0 } },
			}
			_G.MerchantMasterLedgerDB.ownedAuctions[p2SyncOld] = {
				updatedAt = mockNow, econ = "Normal-Horde",
				active = { [7506] = 9 }, soldPending = {},
				byAuctionID = { [9984] = { itemID = 7506, qty = 9, status = 0 } },
			}
			analytics.Inventory.SyncPortfolio({ char = charMain, econ = "Normal-Horde", now = mockNow })
			check(_G.MerchantMasterLedgerDB.ownedAuctions[p2SyncOld] == nil
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2SyncNew] ~= nil
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2SyncNew].updatedAt == mockNow
				and _G.MerchantMasterLedgerDB.ownedAuctions[p2SyncNew].active[7506] == 9,
				"[R3 P2-1] SyncPortfolio Forever alias consolidation keeps fresher ownedAuctions snapshot")

			-- Direct coverage of Inventory.lua cleanupAliasChars fallback merge when Store.MergeCharKey is absent
			local p2FallbackAlias = "Normal-Horde-R2Goblin"
			local savedMerge = Store.MergeCharKey
			local fbOk, fbErr = pcall(function()
				Store.MergeCharKey = nil
				_G.MerchantMasterLedgerDB.ownedAuctions[charMain] = {
					updatedAt = mockNow - 500, econ = "Normal-Horde",
					active = { [7506] = 3 }, soldPending = {},
					byAuctionID = { [9985] = { itemID = 7506, qty = 3, status = 0 } },
				}
				_G.MerchantMasterLedgerDB.ownedAuctions[p2FallbackAlias] = {
					updatedAt = mockNow, econ = "Normal-Horde",
					active = { [7506] = 11 }, soldPending = {},
					byAuctionID = { [9986] = { itemID = 7506, qty = 11, status = 0 } },
				}
				analytics.Inventory.SyncPortfolio({ char = charMain, econ = "Normal-Horde", now = mockNow })
				check(_G.MerchantMasterLedgerDB.ownedAuctions[p2FallbackAlias] == nil
					and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].updatedAt == mockNow
					and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 11,
					"[R3 P2-1] SyncPortfolio cleanupAliasChars fallback copies fresher alias ownedAuctions over older dst")

				_G.MerchantMasterLedgerDB.ownedAuctions[p2FallbackAlias] = {
					updatedAt = mockNow - 900, econ = "Normal-Horde",
					active = { [7506] = 2 }, soldPending = {},
					byAuctionID = { [9987] = { itemID = 7506, qty = 2, status = 0 } },
				}
				analytics.Inventory.SyncPortfolio({ char = charMain, econ = "Normal-Horde", now = mockNow })
				check(_G.MerchantMasterLedgerDB.ownedAuctions[p2FallbackAlias] == nil
					and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].updatedAt == mockNow
					and _G.MerchantMasterLedgerDB.ownedAuctions[charMain].active[7506] == 11,
					"[R3 P2-1] SyncPortfolio cleanupAliasChars fallback preserves fresher dst ownedAuctions over stale alias")
			end)
			Store.MergeCharKey = savedMerge
			check(fbOk, "[R3 P2-1] SyncPortfolio fallback check failed: " .. tostring(fbErr))
		end
	end)

	_G.MerchantMasterLedgerDB = oldLedger
	_G.MerchantMasterDB = oldHostDB
	host.app.charKey = oldCharKey
	host.app.char = oldAppChar
	host.app.cachedBagCounts = oldBagCounts
	host.app.cachedBagCountsByID = oldBagCountsByID
	host.app._ahBuyingMode = oldBuyingMode
	host.GetItemMarketPrice = oldGetMarket
	host.GetVendorSellPrice = oldGetVendor
	host.IsItemSellable = oldIsSellable
	host.MarketScan = oldMarketScan
	host.AHChannel = oldAHChannel
	host.AHCancelEngine = oldAHCancelEngine
	_G.AuctionHouseFrame = oldAHFrame
	_G.AUCTION_REMOVED_MAIL_SUBJECT = oldRemovedSubj
	_G.HasNewMail = oldHasNewMail
	_G.C_AuctionHouse.GetNumOwnedAuctions = oldGetNumOwned
	_G.C_AuctionHouse.GetOwnedAuctionInfo = oldGetOwnedInfo
	_G.C_AuctionHouse.QueryOwnedAuctions = oldQueryOwned
	_G.C_AuctionHouse.IsThrottledMessageSystemReady = oldThrottleReady
	_G.C_AuctionHouse.QueryOwnedAuctions = oldQueryOwned
	if oldQueryOwned == nil and hookTargets[_G.C_AuctionHouse] then
		hookTargets[_G.C_AuctionHouse].QueryOwnedAuctions = nil
	end
	_G.C_AuctionHouse.IsThrottledMessageSystemReady = oldIsThrottledReady
	_G.GetInboxItem = oldGetInboxItem
	Capture.visitedMailboxThisSession = oldVisited
	if _G.C_Map then _G.C_Map.GetBestMapForUnit = oldBestMap end
	if host.SniperEngine and host.SniperEngine.ResetNeutralCache then host.SniperEngine.ResetNeutralCache() end
	mockNow, mockGetTime = oldNow, oldGetTime
	Capture.ResetOwnedAuctionsSession()
	Store.Init()
	Model.Invalidate()
	check(ok, tostring(err))
end)

test("R8 anti-fake conservative AH wealth valuation, self-echo block, tooltip fields, seriesOnly/matrix parity & replay guard", function()
	local char, econ = current()
	local oldMarket, oldVendor, oldCan, oldAnchor, oldSellable = host.GetItemMarketPrice, host.GetVendorSellPrice, host.GetCanonicalItemPrice, host.GetWealthMarketAnchor, host.IsItemSellable
	host.IsItemSellable = function() return true end
	host.GetVendorSellPrice = function(id)
		if id == 12808 then return 2000 end -- Essence of Undeath 20s vendor
		if id == 19991 then return 500 end  -- Sole-seller synthetic item 5s vendor
		if id == 14470 then return 50000 end -- Rare BoE 5g vendor
		return 100
	end
	host.GetCanonicalItemPrice = function(id)
		if id == 12808 then return { price = 5000000, source = "Live AH", listed = 10, kind = "live", isAbsent = false } end -- 500g fake wall as live spot!
		if id == 19991 then return { price = 5000000, source = "Live AH", listed = 5, kind = "live", isAbsent = false } end  -- Sole seller self-echo!
		if id == 14470 then return { price = nil, source = "Not listed (Live AH)", listed = 0, kind = "absent", isAbsent = true } end -- Rare BoE absent!
		if id == 14471 then return { price = 5000000, source = "Live AH", listed = 8, kind = "live", isAbsent = false } end -- Bid-only item!
		return { price = 7500, source = "Live AH", listed = 12, kind = "live", isAbsent = false }
	end
	host.GetItemMarketPrice = function(id)
		local can = host.GetCanonicalItemPrice(id)
		return can and can.price or nil, can and can.source or nil, can and can.listed or nil
	end
	host.GetWealthMarketAnchor = function(id)
		if id == 12808 then return 10000, "7d Market Value" end     -- 1g anchor caps 500g fake wall!
		if id == 19991 then return nil, nil end                     -- No anchor: self-echo guard must fire!
		if id == 14470 then return 30000000, "7d Market Value" end  -- Rare BoE 3000g anchor!
		if id == 14471 then return 5000000, "7d Market Value" end   -- 500g market anchor on bid-only item!
		return 10000, "7d Market Value"
	end

	local ok, err = pcall(function()
		-- 1. Fake 500g buyout wall when live spot is ALSO 500g (vs 1g 7D anchor): BOTH Listed and Bags cap to 1g ("Market (Capped)")
		local uList, bList = Capture.ValueWealthItem(host, MerchantMasterDB, econ, econ, 12808, false, "listed")
		local uBag, bBag = Capture.ValueWealthItem(host, MerchantMasterDB, econ, econ, 12808, false, "bags")
		check(uList == 10000 and bList == "Market (Capped)", "Fake 500g wall capped to 1g anchor on Listed (got " .. tostring(uList) .. ", " .. tostring(bList) .. ")")
		check(uBag == 10000 and bBag == "Market (Capped)", "Extreme >2.5x wall capped to 1g anchor in Bags (got " .. tostring(uBag) .. ", " .. tostring(bBag) .. ")")

		-- 2. Genuine 1.9x price move (within 2.5x) still uses live spot on Bags (preserving price sync parity), while Listed stays strict <= 1x anchor
		local oldCanFn = host.GetCanonicalItemPrice
		host.GetCanonicalItemPrice = function(id)
			if id == 12808 then return { price = 19000, source = "Live AH", listed = 10, kind = "live", isAbsent = false } end
			return oldCanFn(id)
		end
		local uBag19 = Capture.ValueWealthItem(host, MerchantMasterDB, econ, econ, 12808, false, "bags")
		local uList19 = Capture.ValueWealthItem(host, MerchantMasterDB, econ, econ, 12808, false, "listed")
		check(uBag19 == 19000 and uList19 == 10000, "1.9x move preserves live spot 1.9g in Bags while keeping Listed strictly capped at 1g")
		host.GetCanonicalItemPrice = oldCanFn

		-- 3. Post fake 500g wall + sole-seller item + absent Rare BoE + bid-only auction (`unit = 100` bid) and verify Portfolio/seriesOnly/InventoryMatrix/UI
		host.app.char.bags = {}
		Store.PostLot(char, econ, 12808, 4, 5000000, 50, mockNow - 60, "Essence of Undeath", 70001)
		Store.PostLot(char, econ, 19991, 5, 5000000, 10, mockNow - 60, "Sole Self Item", 70002)
		Store.PostLot(char, econ, 14470, 1, 50000000, 100, mockNow - 60, "Rare Absent BoE", 70003)
		Store.PostLot(char, econ, 14471, 1, 100, 20, mockNow - 60, "Bid Only Epic", 70004)
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		Model.Invalidate()

		local pf = Model.Compute("portfolio", { char = char, econ = econ, period = "30d" })
		local pfSer = Model.PortfolioSeries({ char = char, econ = econ, period = "30d" })
		local expectedListed = 4 * 10000 + 5 * 500 + 1 * 30000000 + 1 * 5000000
		local expectedAsk = 4 * 5000000 + 5 * 5000000 + 1 * 50000000 + 1 * 100
		check(pf.latestListed == expectedListed,
			string.format("Portfolio Listed values fake wall=1g, self-echo=5s vendor, rare absent BoE=3000g, bid-only=500g (got %s, exp %s)",
				tostring(pf.latestListed), tostring(expectedListed)))
		check(pfSer.latestListed == pf.latestListed and pfSer.latestTotal == pf.latestTotal and pfSer.latestListedAsk == pf.latestListedAsk,
			"Model.PortfolioSeries and Portfolio view agree identically on conservative Listed wealth and raw latestListedAsk")
		check(pf.latestListedAsk == expectedAsk,
			string.format("Portfolio preserves raw latestListedAsk (%s == %s)", tostring(pf.latestListedAsk), tostring(expectedAsk)))

		-- True bid-only lot (lot.unit == 0) must set buyoutQty == 0 and listedTotal == 0 while still applying conservative anchor
		local bidOnlyVal, bidOnlyAsk, bidOnlyRows = Capture.ValueListedLots(host, MerchantMasterDB, econ, econ, {
			[14471] = { { qty = 2, unit = 0 } },
		})
		check(bidOnlyVal == 2 * 5000000 and bidOnlyAsk == 0 and bidOnlyRows and bidOnlyRows[1]
			and bidOnlyRows[1].buyoutQty == 0 and bidOnlyRows[1].listedTotal == 0 and bidOnlyRows[1].listedUnit == 0,
			"True bid-only lot (unit=0) keeps buyoutQty=0/listedTotal=0 while preserving conservative market valuation")

		-- Cross-alt sole-seller self-echo on the same economy (2 on char + 3 on alt == 5 listed on live AH)
		local altEcho = "Normal-Horde-Forever-AltEcho"
		MerchantMasterLedgerDB.lots = MerchantMasterLedgerDB.lots or {}
		MerchantMasterLedgerDB.lots[char][19991] = { { qty = 2, unit = 5000000, deposit = 5, postedAt = mockNow - 60, name = "Sole Self Item", auctionID = 70011 } }
		MerchantMasterLedgerDB.lots[altEcho] = {
			[19991] = { { qty = 3, unit = 6000000, deposit = 5, postedAt = mockNow - 60, name = "Sole Self Item", auctionID = 70012 } },
		}
		local echoAVal, _, echoARows = Capture.ValueListedLots(host, MerchantMasterDB, econ, econ, MerchantMasterLedgerDB.lots[char])
		local echoBVal, _, echoBRows = Capture.ValueListedLots(host, MerchantMasterDB, econ, econ, MerchantMasterLedgerDB.lots[altEcho])
		local rowEchoA, rowEchoB
		for _, r in ipairs(echoARows or {}) do if r.id == 19991 then rowEchoA = r end end
		for _, r in ipairs(echoBRows or {}) do if r.id == 19991 then rowEchoB = r end end
		check(rowEchoA and rowEchoA.unit == 500 and rowEchoA.basis == "Vendor (Self-Listed)"
			and rowEchoB and rowEchoB.unit == 500 and rowEchoB.basis == "Vendor (Self-Listed)",
			"Cross-alt sole-seller self-echo on same economy blocks fake spot on BOTH alts (2 + 3 == 5 live)")
		MerchantMasterLedgerDB.lots[altEcho] = nil
		MerchantMasterLedgerDB.lots[char][19991] = { { qty = 5, unit = 5000000, deposit = 10, postedAt = mockNow - 60, name = "Sole Self Item", auctionID = 70002 } }

		-- Verify UI breakdown category/item fields, tooltips & Inventory Matrix parity
		local listedCat
		for _, cat in ipairs(pf.categories or {}) do
			if cat.catKey == "listed" then listedCat = cat end
		end
		check(listedCat ~= nil and listedCat.rawAskTotal == expectedAsk, "Listed category carries rawAskTotal for tooltip display")
		local byID = {}
		for _, it in ipairs(listedCat.items or {}) do byID[it.itemID] = it end
		check(byID[12808] and byID[12808].basis == "Market (Capped)" and byID[12808].listedUnit == 5000000,
			"Listed row 12808 exposes Market (Capped) basis and raw listedUnit=500g")
		check(byID[19991] and byID[19991].basis == "Vendor (Self-Listed)" and byID[19991].unit == 500,
			"Sole-seller live spot self-echo falls back to 5s vendor with 'Vendor (Self-Listed)'")
		check(byID[14470] and byID[14470].unit == 30000000,
			"Rare BoE with isAbsent=true preserves 3000g historical anchor instead of dropping to 5g vendor")

		-- Inventory Matrix View 3 uses conservative capping too (1x Listed + 1.9x Bags on mixed qty)
		host.app.panel:Show()
		MerchantMasterAPI.SetTab("an_portfolio")
		local view = UI.views.an_portfolio
		check(view.kpis[1].tip ~= nil and view.kpis[4].tip ~= nil and view.kpis[4].tip:find("Your Listed Ask", 1, true) ~= nil,
			"Portfolio KPI #1 and KPI #4 expose plain-English tooltips including Your Listed Ask")
		local matrix = Model.GetInventoryMatrix({ econ = econ, valSource = "market" })
		local mat12808
		for _, r in ipairs(matrix.rows or {}) do
			if r.itemID == 12808 then mat12808 = r end
		end
		check(mat12808 ~= nil and mat12808.unitValue == 10000,
			"Portfolio Item Inventory Matrix caps 500g fake spike to 1g anchor (got " .. tostring(mat12808 and mat12808.unitValue) .. ")")

		-- Mixed Bags + AH in Inventory Matrix during 1.9x move: AH capped at 1x anchor (10000), Bags priced at 1.9x spot (19000)
		MerchantMasterLedgerDB.inventory = MerchantMasterLedgerDB.inventory or {}
		local prevInvChar = MerchantMasterLedgerDB.inventory[char]
		MerchantMasterLedgerDB.inventory[char] = { updatedAt = mockNow, econ = econ, bags = { [12808] = 2 }, bank = {}, mail = {}, gear = {} }
		local oldCanMix = host.GetCanonicalItemPrice
		host.GetCanonicalItemPrice = function(id)
			if id == 12808 then return { price = 19000, source = "Live AH", listed = 10, kind = "live", isAbsent = false } end
			return oldCanMix(id)
		end
		Model.Invalidate()
		local matMix = Model.GetInventoryMatrix({ char = char, econ = econ, valSource = "market" })
		local mixRow
		for _, r in ipairs(matMix.rows or {}) do if r.itemID == 12808 then mixRow = r end end
		check(mixRow ~= nil and mixRow.ah == 4 and mixRow.bags == 2 and mixRow.totalValue == (2 * 19000 + 4 * 10000),
			string.format("Inventory Matrix prices AH at 1x anchor (10000) and Bags at 1.9x spot (19000) without 2.5x AH inflation (got ah=%s bags=%s total=%s)",
				tostring(mixRow and mixRow.ah), tostring(mixRow and mixRow.bags), tostring(mixRow and mixRow.totalValue)))
		host.GetCanonicalItemPrice = oldCanMix
		MerchantMasterLedgerDB.inventory[char] = prevInvChar
		Model.Invalidate()

		-- Store._replaying skips UpdateTodayListedSnap pricing work
		Store._replaying = true
		local snapBeforeReplay = MerchantMasterLedgerDB.snaps[char][Store.DayKey()].listed
		MerchantMasterLedgerDB.snaps[char][Store.DayKey()].listed = 123456
		Store.UpdateTodayListedSnap(char)
		check(MerchantMasterLedgerDB.snaps[char][Store.DayKey()].listed == 123456,
			"Store.UpdateTodayListedSnap short-circuits when Store._replaying == true")
		Store._replaying = nil
		Store.UpdateTodayListedSnap(char)
		check(MerchantMasterLedgerDB.snaps[char][Store.DayKey()].listed == expectedListed and snapBeforeReplay == expectedListed,
			"Store.UpdateTodayListedSnap recomputes conservative value cleanly when not replaying")

		-- Multi-economy WithCharEconomy inside outer BeginEval(uiPriceBank) must NOT poison uiPriceBank across economies
		host.GetItemMarketPrice, host.GetVendorSellPrice, host.GetCanonicalItemPrice, host.GetWealthMarketAnchor, host.IsItemSellable =
			oldMarket, oldVendor, oldCan, oldAnchor, oldSellable
		local otherEcon = (econ == "Normal-Horde") and "Normal-Alliance" or "Normal-Horde"
		local isoItem = 19992
		local oldAhA = MerchantMasterDB.ahPrices and MerchantMasterDB.ahPrices[econ] and MerchantMasterDB.ahPrices[econ][isoItem]
		local oldAhB = MerchantMasterDB.ahPrices and MerchantMasterDB.ahPrices[otherEcon] and MerchantMasterDB.ahPrices[otherEcon][isoItem]
		local oldBankFn = host.app.getUIPriceBank
		MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
		MerchantMasterDB.ahPrices[econ] = MerchantMasterDB.ahPrices[econ] or { _scannedAt = mockNow }
		MerchantMasterDB.ahPrices[otherEcon] = MerchantMasterDB.ahPrices[otherEcon] or { _scannedAt = mockNow }
		MerchantMasterDB.ahPrices[econ][isoItem] = { price = 11100, qty = 5, at = mockNow }
		MerchantMasterDB.ahPrices[otherEcon][isoItem] = { price = 88800, qty = 5, at = mockNow }
		if host.InvalidatePriceCache then host.InvalidatePriceCache() end
		local uiBank = {}
		host.app.getUIPriceBank = function() return uiBank end
		host.BeginEval(uiBank)
		local vActive = Capture.ValueWealthItem(host, MerchantMasterDB, econ, econ, isoItem, false, "listed")
		local vOther = nil
		local okIso, errIso = Capture.WithCharEconomy(host, MerchantMasterDB, otherEcon, function()
			vOther = Capture.ValueWealthItem(host, MerchantMasterDB, otherEcon, econ, isoItem, false, "listed")
		end)
		local vActiveAfter = Capture.ValueWealthItem(host, MerchantMasterDB, econ, econ, isoItem, false, "listed")
		host.EndEval()
		check(okIso and vActive == 11100 and vOther == 88800 and vActiveAfter == 11100,
			string.format("WithCharEconomy isolates alt economy inside outer BeginEval(uiPriceBank) (active=%s other=%s after=%s)",
				tostring(vActive), tostring(vOther), tostring(vActiveAfter)))
		host.app.getUIPriceBank = oldBankFn
		MerchantMasterDB.ahPrices[econ][isoItem] = oldAhA
		MerchantMasterDB.ahPrices[otherEcon][isoItem] = oldAhB
		if host.InvalidatePriceCache then host.InvalidatePriceCache() end
	end)

	host.GetItemMarketPrice, host.GetVendorSellPrice, host.GetCanonicalItemPrice, host.GetWealthMarketAnchor, host.IsItemSellable =
		oldMarket, oldVendor, oldCan, oldAnchor, oldSellable
	if host.app and host.app.panel then host.app.panel:Hide() end
	Model.Invalidate()
	check(ok, tostring(err))
end)

test("Empty-AH Truth + Paginated Mailbox + 1h-Delivery Wealth & Inventory Conservation", function()
	local oldLedger = _G.MerchantMasterLedgerDB
	local oldHostDB = _G.MerchantMasterDB
	local oldCharKey = host.app.charKey
	local oldAppChar = host.app.char
	local oldMoney = _G.GetMoney
	local oldHasNewMail = _G.HasNewMail
	local oldAHFrame = _G.AuctionHouseFrame
	local oldCAH = _G.C_AuctionHouse
	local oldCTimer = _G.C_Timer
	local oldCTimerAfter = _G.C_Timer and _G.C_Timer.After
	local oldGetTime = _G.GetTime
	local oldBestMap = _G.C_Map and _G.C_Map.GetBestMapForUnit
	local oldMarket = host.GetItemMarketPrice
	local oldVendor = host.GetVendorSellPrice
	local oldIsSellable = host.IsItemSellable
	local oldMarketScan = host.MarketScan
	local oldAHChannel = host.AHChannel
	local oldAHCancelEngine = host.AHCancelEngine
	local oldInboxNum = _G.GetInboxNumItems
	local oldInboxHeader = _G.GetInboxHeaderInfo
	local oldInboxInvoice = _G.GetInboxInvoiceInfo
	local oldInboxItem = _G.GetInboxItem
	local oldInboxLink = _G.GetInboxItemLink
	local oldBagSlots = _G.C_Container and _G.C_Container.GetContainerNumSlots
	local oldBagInfo = _G.C_Container and _G.C_Container.GetContainerItemInfo
	local oldVisited = Capture.visitedMailboxThisSession

	local charMain = "Normal-Horde-Forever-Valen Gold"
	local econ = "Normal-Horde"
	local ok, err = pcall(function()
		if _G.C_Map then _G.C_Map.GetBestMapForUnit = function() return 1454 end end -- Orgrimmar 5% cut
		if host.SniperEngine and host.SniperEngine.ResetNeutralCache then host.SniperEngine.ResetNeutralCache() end
		local curGold = 100000
		_G.GetMoney = function() return curGold end
		_G.HasNewMail = function() return false end
		if _G.C_Container then
			_G.C_Container.GetContainerNumSlots = function() return 0 end
			_G.C_Container.GetContainerItemInfo = function() return nil end
		end
		host.GetItemMarketPrice = function(id)
			if id == 7506 then return 10000, "Saved AH" end
			if id == 2447 then return 2000, "Saved AH" end
			return nil, nil
		end
		host.GetVendorSellPrice = function(id)
			if id == 7506 then return 500 end
			if id == 2447 then return 100 end
			return 0
		end
		host.IsItemSellable = function() return true end

		_G.MerchantMasterLedgerDB = { schema = 1 }
		_G.MerchantMasterDB = {
			economy = econ,
			itemIDs = { ["Gnomish Universal Remote"] = 7506, ["Peacebloom"] = 2447 },
			chars = {
				[charMain] = { name = "Valen Gold", economy = econ, faction = "Horde", bags = {}, bank = {}, mail = {}, gear = {} },
			},
		}
		Store.Init()
		host.app.charKey = charMain
		host.app.char = _G.MerchantMasterDB.chars[charMain]
		host.app.cachedBagCounts = {}
		host.app.cachedBagCountsByID = {}
		Capture.visitedMailboxThisSession = false
		for k in pairs(Capture.liveSoldNoticeTime) do Capture.liveSoldNoticeTime[k] = nil end

		-- 1) Throttle/busy retry + AUCTION_HOUSE_THROTTLED_SYSTEM_READY wakeup + failed pcall rollback + sync-timer safety
		local ahFrame = makeWidget("Frame", "AuctionHouseFrame", _G.UIParent)
		ahFrame:Show()
		_G.AuctionHouseFrame = ahFrame
		local throttleReady = false
		local failNextQuery = false
		local queryCalls = 0
		local ownedRows = {}
		_G.C_AuctionHouse = {
			IsThrottledMessageSystemReady = function() return throttleReady end,
			QueryOwnedAuctions = function()
				queryCalls = queryCalls + 1
				if failNextQuery then failNextQuery = false; error("simulated_query_fail") end
			end,
			GetNumOwnedAuctions = function() return #ownedRows end,
			GetOwnedAuctionInfo = function(idx) return ownedRows[idx] end,
		}
		local msActive = false
		host.MarketScan = setmetatable({ GetState = function() return { active = msActive, matchedCount = 0, page = 0 } end, HasActiveBagScan = function() return false end }, { __index = oldMarketScan })
		host.AHChannel = setmetatable({ IsBusy = function() return false end }, { __index = oldAHChannel })
		local cancelResetCalls = 0
		local cancelLoaded = true
		host.AHCancelEngine = setmetatable({
			GetState = function() return { ownedLoaded = cancelLoaded, lastOwnedQueryAt = cancelLoaded and 100 or 0, scanning = false, pendingOwnedRefresh = false } end,
			OnAuctionHouseClosed = function() cancelResetCalls = cancelResetCalls + 1; cancelLoaded = false end,
			HandleEvent = function() end,
		}, { __index = oldAHCancelEngine })
		-- AUCTION_HOUSE_CLOSED idempotently resets AHCancelEngine when ownedLoaded==true
		fire("AUCTION_HOUSE_CLOSED")
		check(cancelResetCalls == 1 and cancelLoaded == false,
			"Capture AUCTION_HOUSE_CLOSED idempotently resets AHCancelEngine when ownedLoaded/lastOwnedQueryAt > 0")

		-- Throttle not ready -> AUCTION_HOUSE_THROTTLED_SYSTEM_READY wakes with 0.15s debounce
		throttleReady = false
		queryCalls = 0
		fire("AUCTION_HOUSE_SHOW")
		advanceTime(0.30)
		check(queryCalls == 0, "Prime defers while IsThrottledMessageSystemReady()==false")
		throttleReady = true
		fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
		advanceTime(0.20)
		check(queryCalls == 1, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY wakes prime after 0.15s debounce (got " .. tostring(queryCalls) .. ")")

		-- Busy backoff retry (1.5s) succeeds once MarketScan finishes
		fire("AUCTION_HOUSE_CLOSED")
		queryCalls = 0
		msActive = true
		fire("AUCTION_HOUSE_SHOW")
		advanceTime(0.30)
		check(queryCalls == 0, "Prime defers while MarketScan.GetState().active==true")
		msActive = false
		advanceTime(1.60)
		check(queryCalls == 1, "Prime retries after 1.5s busy backoff and queries once busy clears (got " .. tostring(queryCalls) .. ")")

		-- Failed pcall(QueryOwnedAuctions) rolls back ownedQueriedInSession so retry/re-prime can succeed
		fire("AUCTION_HOUSE_CLOSED")
		queryCalls = 0
		failNextQuery = true
		fire("AUCTION_HOUSE_SHOW")
		advanceTime(0.30)
		check(queryCalls == 1, "Failed QueryOwnedAuctions attempt counted once")
		local canReprime = Capture.PrimeOwnedAuctionsQuery()
		advanceTime(0.30)
		check(canReprime == true and queryCalls == 2,
			"Failed pcall rolls back ownedQueriedInSession so subsequent prime succeeds (got " .. tostring(queryCalls) .. ")")

		-- Synchronous C_Timer.After mock with throttleReady==false must NEVER infinite-loop on same tick
		Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		local savedAfter = _G.C_Timer.After
		local syncTicks = 0
		_G.C_Timer.After = function(_, fn)
			syncTicks = syncTicks + 1
			if syncTicks > 20 then error("infinite_sync_timer_loop") end
			fn()
		end
		throttleReady = false
		queryCalls = 0
		Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
		check(syncTicks <= 3 and queryCalls == 0,
			"Synchronous C_Timer.After mock never infinite-loops when throttled (ticks=" .. tostring(syncTicks) .. ")")
		-- Explicit throttle-ready event still wakes even without GetTime advance
		throttleReady = true
		Capture.OnEvent(nil, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
		check(queryCalls == 1, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY fires query cleanly under sync timer mock")
		_G.C_Timer.After = savedAfter

		-- 2) Forever 1.60.1 <65m liveSoldNoticeTime guard & mailPaginated guard in SyncOwnedAuctions
		_G.HasNewMail = function() return false end
		Capture.visitedMailboxThisSession = true
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[7506] = { { qty = 3, unit = 10000, auctionID = 88001, postedAt = mockNow - 300, name = "Gnomish Universal Remote" } },
		}
		fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Gnomish Universal Remote.")
		ownedRows = {}
		local prunedDuringNotice = Capture.SyncOwnedAuctions(ownedRows, 0)
		check(prunedDuringNotice == 0 and #Store.Lots(charMain, 7506) == 1,
			"SyncOwnedAuctions refuses pruning open DB.lots while <65m liveSoldNoticeTime matches")

		-- Paginated mailbox also blocks SyncOwnedAuctions pruning even after 65m elapses
		advanceTime(4000) -- >3900s (65m)
		analytics.Inventory.AcceptMailboxSnapshot({
			items = {}, visibleInbox = 50, totalInbox = 60, paginated = true, inboxPlayerMoney = 0, inboxAHSellerMoney = 0,
		})
		local prunedWhilePaginated = Capture.SyncOwnedAuctions(ownedRows, 0)
		check(prunedWhilePaginated == 0 and #Store.Lots(charMain, 7506) == 1,
			"SyncOwnedAuctions refuses pruning open DB.lots while inv[char].mailPaginated==true")

		-- 3) AH -> Mail reverse-order phantom-lot prune on clean non-paginated mailbox commit
		_G.HasNewMail = function() return true end
		fire("AUCTION_HOUSE_CLOSED")
		fire("AUCTION_HOUSE_SHOW")
		advanceTime(0.30) -- primes QueryOwnedAuctions
		ownedRows = {}
		fire("OWNED_AUCTIONS_UPDATED") -- captures empty AH with hadNewMail==true
		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].hadNewMail == true and #Store.Lots(charMain, 7506) == 1,
			"AH visit with HasNewMail()==true preserves DB.lots and persists oa.hadNewMail=true")
		fire("AUCTION_HOUSE_CLOSED") -- walks from AH to Mailbox
		advanceTime(10)
		_G.GetInboxNumItems = function() return 0, 0 end
		_G.GetInboxHeaderInfo = function() return nil end
		_G.GetInboxInvoiceInfo = function() return nil end
		_G.GetInboxItem = function() return nil end
		_G.GetInboxItemLink = function() return nil end
		local cleanEmptySnap = host.app.readMailboxOwnership(true, false)
		host.app.CommitMailboxSnapshot(cleanEmptySnap)
		check(_G.MerchantMasterLedgerDB.ownedAuctions[charMain].hadNewMail == nil and #Store.Lots(charMain, 7506) == 0,
			"Clean non-paginated mailbox commit clears oa.hadNewMail and reverse-prunes phantom DB.lots without a second AH visit")

		-- 4a) Zero-double-count sale transition: active -> status==1 soldPendingGold -> Page-1 ahMailGold -> GetMoney()
		for k in pairs(Capture.liveSoldNoticeTime) do Capture.liveSoldNoticeTime[k] = nil end
		_G.HasNewMail = function() return false end
		curGold = 100000
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[7506] = { { qty = 3, unit = 10000, auctionID = 92001, postedAt = mockNow - 120, name = "Gnomish Universal Remote" } },
		}
		-- Step A: Active on AH (3x @ 10000 = 30000 listed, 100000 gold -> 130000 total)
		ownedRows = {
			{ auctionID = 92001, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 3, status = 0, buyoutAmount = 30000 },
		}
		fire("AUCTION_HOUSE_SHOW")
		fire("OWNED_AUCTIONS_UPDATED")
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		Model.Invalidate()
		local pA = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pA.latestGold == 100000 and pA.latestListed == 30000 and pA.latestTotal == 130000,
			string.format("Sale transition A (active): gold=100000 listed=30000 total=130000 (got %s/%s/%s)",
				tostring(pA.latestGold), tostring(pA.latestListed), tostring(pA.latestTotal)))

		-- Step B: Sold status==1 awaiting 1h mail (28500 net in soldPendingGold, Listed=0 -> 128500 total)
		advanceTime(60)
		ownedRows = {
			{ auctionID = 92001, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 3, status = 1, buyoutAmount = 30000 },
		}
		fire("OWNED_AUCTIONS_UPDATED")
		Model.Invalidate()
		local pB = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pB.latestGold == 128500 and pB.latestListed == 0 and pB.latestMail == 0 and pB.latestTotal == 128500,
			string.format("Sale transition B (status==1): gold=128500 listed=0 mail=0 total=128500 (got %s/%s/%s/%s)",
				tostring(pB.latestGold), tostring(pB.latestListed), tostring(pB.latestMail), tostring(pB.latestTotal)))

		-- Step C: 1h later, seller invoice arrives on Page 1 WITHOUT revisiting AH -> ahMailGold=28500, zero overlap with soldPendingGold -> still 128500!
		fire("AUCTION_HOUSE_CLOSED")
		advanceTime(3600)
		local sellInbox = {
			[1] = { sender = "Auction House", subject = "Auction successful: Gnomish Universal Remote (3)", money = 28500, cod = 0, hasItem = 0, invoice = "seller", itemName = "Gnomish Universal Remote", bid = 30000, buyout = 30000, deposit = 0, fee = 1500, count = 3 },
		}
		_G.GetInboxNumItems = function() return #sellInbox, #sellInbox end
		_G.GetInboxHeaderInfo = function(idx)
			local m = sellInbox[idx]; if not m then return nil end
			return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function(idx)
			local m = sellInbox[idx]; if not m or not m.invoice then return nil end
			return m.invoice, m.itemName, "BuyerBob", m.bid, m.buyout, m.deposit, m.fee, 0, 0, 0, m.count
		end
		local snapC = host.app.readMailboxOwnership(true, false)
		host.app.CommitMailboxSnapshot(snapC)
		Model.Invalidate()
		local pC = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pC.latestGold == 128500 and pC.latestMail == 0 and pC.latestTotal == 128500,
			string.format("Sale transition C (Page-1 ahMailGold without AH revisit): zero double-count gold=128500 total=128500 (got %s/%s)",
				tostring(pC.latestGold), tostring(pC.latestTotal)))

		-- Step D: Loot seller invoice -> GetMoney() rises to 128500, DeductAHMailGold + OnAuctionSettled zero pending gold -> still 128500!
		Capture.InspectAndRecordMail(1)
		sellInbox[1].money = 0
		curGold = 128500
		fire("PLAYER_MONEY")
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		Model.Invalidate()
		local pD = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		local oaAfterD = _G.MerchantMasterLedgerDB.ownedAuctions[charMain]
		local invAfterD = _G.MerchantMasterLedgerDB.inventory[charMain]
		check(pD.latestGold == 128500 and pD.latestTotal == 128500
			and (oaAfterD.soldPendingGold or 0) == 0 and (invAfterD.ahMailGold or 0) == 0,
			string.format("Sale transition D (looted to GetMoney): total=128500 soldPendingGold=%s ahMailGold=%s",
				tostring(oaAfterD.soldPendingGold), tostring(invAfterD.ahMailGold)))

		-- 4b) Zero-double-count return transition: active -> Page-2 overflow unseenAHMailQty -> Page-1 inv.mail -> bags + chart cliff guard + UI warnings
		advanceTime(120)
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[2447] = { { qty = 10, unit = 2000, auctionID = 93001, postedAt = mockNow - 60, name = "Peacebloom" } },
		}
		_G.MerchantMasterLedgerDB.basis[econ] = { [2447] = { qty = 10, avg = 1500 } }
		ownedRows = {
			{ auctionID = 93001, itemKey = { itemID = 2447 }, itemID = 2447, quantity = 10, status = 0, buyoutAmount = 20000 },
		}
		fire("AUCTION_HOUSE_SHOW")
		fire("OWNED_AUCTIONS_UPDATED")
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		local snapBeforeCliff = _G.MerchantMasterLedgerDB.snaps[charMain][Store.DayKey()]
		check(snapBeforeCliff.listed == 20000 and (snapBeforeCliff.gold + snapBeforeCliff.items + snapBeforeCliff.listed) == 148500,
			"Return transition baseline snapshot = 148500 (128500 gold + 20000 listed)")

		-- Expire all 10x: mailbox is already paginated (1/65 shown, 4x Peacebloom on Page 1, 6x hidden on Page 2) and AH clears to 0
		advanceTime(10)
		local pagInbox = {
			[1] = { sender = "Auction House", subject = "Auction expired: Peacebloom (4)", money = 0, cod = 0, hasItem = 1, itemID = 2447, itemName = "Peacebloom", qty = 4 },
		}
		_G.GetInboxNumItems = function() return 1, 65 end -- paginated: 1 shown of 65 total (simulates overflow)
		_G.GetInboxHeaderInfo = function(idx)
			local m = pagInbox[idx]; if not m then return nil end
			return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function() return nil end
		_G.GetInboxItem = function(idx, slot)
			local m = pagInbox[idx]; if not m or slot ~= 1 then return nil end
			return m.itemName, m.itemID, 134400, m.qty, 1, true
		end
		_G.GetInboxItemLink = function(idx, slot)
			local m = pagInbox[idx]; if not m or slot ~= 1 then return nil end
			return "|Hitem:" .. tostring(m.itemID) .. "|h[" .. m.itemName .. "]|h"
		end
		local snapPag = host.app.readMailboxOwnership(true, false)
		host.app.CommitMailboxSnapshot(snapPag)
		host.app.char.mail = snapPag.names
		ownedRows = {}
		fire("AUCTION_HOUSE_CLOSED")
		fire("AUCTION_HOUSE_SHOW")
		advanceTime(0.30)
		fire("OWNED_AUCTIONS_UPDATED")
		-- SaveSnapshot downward cliff guard under mailPaginated: raw snap (128500 gold + 8000 Page-1 mail + 0 listed = 136500 < 148500) must NOT overwrite DB.snaps or DB.intradaySnaps downward!
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		local snapDuringPag = _G.MerchantMasterLedgerDB.snaps[charMain][Store.DayKey()]
		check((snapDuringPag.gold + snapDuringPag.items + snapDuringPag.listed) == 148500,
			"Store.SaveSnapshot guards DB.snaps[char][today] against downward cliff while mailPaginated==true")
		local intraDay = _G.MerchantMasterLedgerDB.intradaySnaps and _G.MerchantMasterLedgerDB.intradaySnaps[Store.DayKey()]
		local intraPt = intraDay and Store.FindIntradayPoint(intraDay, mockNow)
		local intraChar = intraPt and intraPt.chars and intraPt.chars[charMain]
		check(intraChar ~= nil and ((intraChar.gold or 0) + (intraChar.items or 0) + (intraChar.listed or 0)) == 148500,
			"Store.SaveSnapshot guards DB.intradaySnaps against downward cliff while mailPaginated==true")

		-- Live Portfolio shows Listed=0, Mail=20000 (4x Page-1 inv.mail + 6x Pending/Overflow AH Mail), Total=148500!
		Model.Invalidate()
		local pPag = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pPag.latestListed == 0 and pPag.latestMail == 20000 and pPag.latestTotal == 148500,
			string.format("Paginated overflow Portfolio conserves 148500: listed=0 mail=20000 (4x visible + 6x unseen) got %s/%s/%s",
				tostring(pPag.latestListed), tostring(pPag.latestMail), tostring(pPag.latestTotal)))
		local bdPag = analytics.Inventory.GetItemBreakdown(2447, econ)
		check(bdPag.ah == 0 and bdPag.inTransit == 0 and bdPag.mail == 4,
			"Paginated unseenQty stays strictly excluded from GetItemBreakdown.ah (0) and .inTransit (0)")
		-- AnalyzePortfolio includes unseenQty (4 + 6 == 10 basis) -> 0 false BASIS_EXCESS + emits [MAILBOX_OVERFLOW]
		local auditPag = analytics.Inventory.AnalyzePortfolio({ char = charMain, econ = econ })
		local sawExcessPag, sawOvPag = false, false
		for _, f in ipairs(auditPag.findings or {}) do
			if f.code == "BASIS_EXCESS" and f.itemID == 2447 then sawExcessPag = true end
			if f.code == "MAILBOX_OVERFLOW" then sawOvPag = true end
		end
		check(not sawExcessPag and sawOvPag,
			"AnalyzePortfolio includes unseenQty in phys (0 false BASIS_EXCESS) and emits [MAILBOX_OVERFLOW]")

		-- UI.Refresh("an_portfolio") surfaces "Mailbox overflow (1/65 shown)" in banner, status, Mail category tooltip, and char tooltip
		if host.app and host.app.panel then host.app.panel:Show() end
		local statusFs = makeWidget("FontString", nil, host.app.panel)
		local container = makeWidget("Frame", nil, host.app.panel)
		container:SetSize(1100, 620)
		_G.MerchantMasterDB.anChar = charMain
		_G.MerchantMasterDB.anPeriod = "7d"
		_G.MerchantMasterDB.anPortfolioView = "breakdown"
		analytics.UI.Refresh("an_portfolio", container, statusFs)
		local bannerTxt = tostring(analytics.UI.banner and analytics.UI.banner.label and analytics.UI.banner.label:GetText() or "")
		local statusTxt = tostring(statusFs:GetText() or "")
		check(bannerTxt:find("Mailbox overflow (1/65 shown)", 1, true) ~= nil and statusTxt:find("Mailbox overflow (1/65 shown)", 1, true) ~= nil,
			"UI.Refresh(an_portfolio) surfaces 'Mailbox overflow (1/65 shown)' in banner and status (got '" .. bannerTxt .. "')")

		-- Collect remaining mail -> non-paginated empty inbox, 10x Peacebloom in bags -> Total stays 148500 with 0 unseenQty!
		_G.GetInboxNumItems = function() return 0, 0 end
		_G.MerchantMasterLedgerDB.lots[charMain] = {}
		host.app.char.mail = {}
		host.app.char.bags = { ["Peacebloom"] = 10 }
		analytics.Inventory.AcceptMailboxSnapshot({ items = {}, visibleInbox = 0, totalInbox = 0, paginated = false, inboxPlayerMoney = 0, inboxAHSellerMoney = 0 })
		analytics.Inventory.ScanCurrentChar({ char = charMain, econ = econ, bags = { [2447] = 10 }, boundBags = {}, skipGear = true })
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		Model.Invalidate()
		local pBags = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pBags.latestListed == 0 and pBags.latestMail == 0 and pBags.latestBags == 20000 and pBags.latestTotal == 148500,
			string.format("Post-loot to bags: listed=0 mail=0 bags=20000 total=148500 (got %s/%s/%s/%s)",
				tostring(pBags.latestListed), tostring(pBags.latestMail), tostring(pBags.latestBags), tostring(pBags.latestTotal)))

		-- 5) Review Finding #1: Mixed old unlooted AH mail + new 1h-pending sales (zero under-count & zero double-count)
		advanceTime(120)
		curGold = 100000
		host.app.char.bags = {}
		host.app.char.mail = {}
		_G.MerchantMasterLedgerDB.lots[charMain] = {}
		_G.MerchantMasterLedgerDB.basis[econ] = {}
		_G.MerchantMasterLedgerDB.ownedAuctions[charMain] = nil
		_G.MerchantMasterLedgerDB.wealth[charMain] = nil
		_G.MerchantMasterLedgerDB.snaps[charMain] = nil
		analytics.Inventory.ScanCurrentChar({ char = charMain, econ = econ, bags = {}, boundBags = {}, skipGear = true })
		-- 5a) Old 50,000c seller invoice (#2447) scanned at t0 -> AH scanned at t0+100 with new status==1 3x #7506 (28,500c) -> mailbox reopened at t0+110
		local mixInbox = {
			[1] = { sender = "Auction House", subject = "Auction successful: Peacebloom (10)", money = 50000, cod = 0, daysLeft = 30, hasItem = 0, invoice = "seller", itemName = "Peacebloom", bid = 52632, buyout = 52632, deposit = 0, fee = 2632, count = 10 },
		}
		_G.GetInboxNumItems = function() return #mixInbox, #mixInbox end
		_G.GetInboxHeaderInfo = function(idx)
			local m = mixInbox[idx]; if not m then return nil end
			return nil, nil, m.sender, m.subject, m.money, m.cod, m.daysLeft or 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function(idx)
			local m = mixInbox[idx]; if not m or not m.invoice then return nil end
			return m.invoice, m.itemName, "BuyerOld", m.bid, m.buyout, m.deposit, m.fee, 0, 0, 0, m.count
		end
		local snapMix1 = host.app.readMailboxOwnership(true, false)
		host.app.CommitMailboxSnapshot(snapMix1)
		advanceTime(100)
		ownedRows = {
			{ auctionID = 94001, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 3, status = 1, buyoutAmount = 30000 },
		}
		fire("AUCTION_HOUSE_CLOSED")
		fire("AUCTION_HOUSE_SHOW")
		fire("OWNED_AUCTIONS_UPDATED")
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		local pMixBeforeReopen = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pMixBeforeReopen.latestGold == 178500,
			"Finding 1a setup: 100000 cash + 50000 old mail + 28500 new 1h pending = 178500 (got " .. tostring(pMixBeforeReopen.latestGold) .. ")")
		advanceTime(10)
		local snapMix2 = host.app.readMailboxOwnership(true, false)
		host.app.CommitMailboxSnapshot(snapMix2)
		local pMixAfterReopen = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pMixAfterReopen.latestGold == 178500,
			"Finding 1a: Reopening mailbox (inv.mailAt >= oa.updatedAt) with old #2447 mail + new #7506 1h pending keeps 178500 (got " .. tostring(pMixAfterReopen.latestGold) .. ")")

		-- 5b) Same-item older invoice (daysLeft=29.5 -> arrivedAt < oa.updatedAt - 60) + AH visited first with new #7506 1h pending -> mailbox opened
		_G.MerchantMasterLedgerDB.inventory[charMain].mailAt = nil
		_G.MerchantMasterLedgerDB.inventory[charMain].ahMailGold = 0
		_G.MerchantMasterLedgerDB.inventory[charMain].ahSellerGoldByItem = nil
		_G.MerchantMasterLedgerDB.inventory[charMain].ahSellerMailEntries = nil
		advanceTime(60)
		fire("OWNED_AUCTIONS_UPDATED")
		advanceTime(10)
		mixInbox = {
			[1] = { sender = "Auction House", subject = "Auction successful: Gnomish Universal Remote (5)", money = 50000, cod = 0, daysLeft = 29.5, hasItem = 0, invoice = "seller", itemName = "Gnomish Universal Remote", bid = 52632, buyout = 52632, deposit = 0, fee = 2632, count = 5 },
		}
		local snapMixOldSame = host.app.readMailboxOwnership(true, false)
		host.app.CommitMailboxSnapshot(snapMixOldSame)
		local pMixOldSame = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pMixOldSame.latestGold == 178500,
			"Finding 1b: Older daysLeft=29.5 same-item invoice does not cancel new 1h pending gold (expected 178500, got " .. tostring(pMixOldSame.latestGold) .. ")")
		-- Now new 28,500c invoice arrives alongside old 50,000c invoice -> zero double-count (still 178,500)
		advanceTime(3600)
		mixInbox[2] = { sender = "Auction House", subject = "Auction successful: Gnomish Universal Remote (3)", money = 28500, cod = 0, daysLeft = 30, hasItem = 0, invoice = "seller", itemName = "Gnomish Universal Remote", bid = 30000, buyout = 30000, deposit = 0, fee = 1500, count = 3 }
		local snapMixBoth = host.app.readMailboxOwnership(true, false)
		host.app.CommitMailboxSnapshot(snapMixBoth)
		local pMixBoth = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pMixBoth.latestGold == 178500,
			"Finding 1c: New 28500c invoice arriving alongside old 50000c same-item invoice overlaps cleanly (expected 178500, got " .. tostring(pMixBoth.latestGold) .. ")")

		-- 6) Review Finding #2: AH-closed cancel + paginated expire (2A) & friend mail / >53h old mail exclusion (2B)
		advanceTime(120)
		curGold = 100000
		host.app.char.bags = {}
		host.app.char.mail = {}
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[2447] = {
				{ qty = 4, unit = 2000, auctionID = 95001, postedAt = mockNow - 120, name = "Peacebloom" },
				{ qty = 6, unit = 2000, auctionID = 95002, postedAt = mockNow - 120, name = "Peacebloom" },
			},
		}
		_G.MerchantMasterLedgerDB.basis[econ] = { [2447] = { qty = 10, avg = 1500 } }
		_G.MerchantMasterLedgerDB.ownedAuctions[charMain] = nil
		_G.MerchantMasterLedgerDB.wealth[charMain] = nil
		_G.MerchantMasterLedgerDB.snaps[charMain] = nil
		analytics.Inventory.ScanCurrentChar({ char = charMain, econ = econ, bags = {}, boundBags = {}, skipGear = true })
		ownedRows = {
			{ auctionID = 95001, itemKey = { itemID = 2447 }, itemID = 2447, quantity = 4, status = 0, buyoutAmount = 8000 },
			{ auctionID = 95002, itemKey = { itemID = 2447 }, itemID = 2447, quantity = 6, status = 0, buyoutAmount = 12000 },
		}
		fire("AUCTION_HOUSE_CLOSED")
		fire("AUCTION_HOUSE_SHOW")
		fire("OWNED_AUCTIONS_UPDATED")
		-- Cancel 4x (95001) at AH -> closes 4x lot (leaving totalOpen=6) & records closedCancelMailQty[2447]=4
		Capture.pendingCancels[95001] = { auctionID = 95001, itemID = 2447, qty = 4, unitPrice = 2000, cost = 0, at = mockNow }
		fire("AUCTION_CANCELED", 95001)
		check(_G.MerchantMasterLedgerDB.inventory[charMain].closedCancelMailQty
			and _G.MerchantMasterLedgerDB.inventory[charMain].closedCancelMailQty[2447] == 4,
			"Finding 2A: Live AH_CANCEL increments inv.closedCancelMailQty[2447]=4")
		-- Now 6x expires onto Page 2 (1/65 paginated), while 4x 'Auction cancelled: Peacebloom' sits on Page 1
		-- PLUS a non-AH friend mail ('Had to cancel raid, take herbs') and a >53h old AH expired mail (daysLeft=27.0)
		_G.HasNewMail = function() return true end
		ownedRows = {}
		fire("OWNED_AUCTIONS_UPDATED")
		local f2Inbox = {
			[1] = { sender = "Auction House", subject = "Auction cancelled: Peacebloom (4)", money = 0, cod = 0, daysLeft = 30, hasItem = 1, itemID = 2447, itemName = "Peacebloom", qty = 4 },
			[2] = { sender = "FriendBob", subject = "Had to cancel raid, take herbs", money = 0, cod = 0, daysLeft = 30, hasItem = 1, itemID = 2447, itemName = "Peacebloom", qty = 4 },
			[3] = { sender = "Auction House", subject = "Auction expired: Peacebloom (4)", money = 0, cod = 0, daysLeft = 27.0, hasItem = 1, itemID = 2447, itemName = "Peacebloom", qty = 4 },
		}
		_G.GetInboxNumItems = function() return #f2Inbox, 65 end
		_G.GetInboxHeaderInfo = function(idx)
			local m = f2Inbox[idx]; if not m then return nil end
			return nil, nil, m.sender, m.subject, m.money, m.cod, m.daysLeft, m.hasItem, false, false, false, (m.sender ~= "Auction House")
		end
		_G.GetInboxInvoiceInfo = function() return nil end
		_G.GetInboxItem = function(idx, slot)
			local m = f2Inbox[idx]; if not m or slot ~= 1 then return nil end
			return m.itemName, m.itemID, 134400, m.qty, 1, true
		end
		_G.GetInboxItemLink = function(idx, slot)
			local m = f2Inbox[idx]; if not m or slot ~= 1 then return nil end
			return "|Hitem:" .. tostring(m.itemID) .. "|h[" .. m.itemName .. "]|h"
		end
		local snapF2 = host.app.readMailboxOwnership(true, false)
		check((snapF2.ahCanceledMail and snapF2.ahCanceledMail[2447]) == 4
			and (snapF2.ahExpiredMail and snapF2.ahExpiredMail[2447]) == nil,
			"Finding 2B: FriendBob 'cancel' mail and >53h old expired mail excluded from ahCanceledMail/ahExpiredMail")
		host.app.CommitMailboxSnapshot(snapF2)
		local unseenF2 = analytics.Inventory.GetUnseenAHMailLots(charMain)
		check(unseenF2[2447] == 6,
			"Finding 2A+2B: GetUnseenAHMailLots returns full 6x unseen (got " .. tostring(unseenF2[2447]) .. ")")

		-- 7) Review Finding #3: DB.wealth[char] cliff guard under mailPaginated == true (pre-ledger mail behind slot 50)
		advanceTime(120)
		curGold = 100000
		_G.MerchantMasterLedgerDB.lots[charMain] = {}
		_G.MerchantMasterLedgerDB.ownedAuctions[charMain] = nil
		_G.MerchantMasterLedgerDB.wealth[charMain] = nil
		_G.MerchantMasterLedgerDB.snaps[charMain] = nil
		host.app.char.bags = {}
		host.app.char.mail = { ["Peacebloom"] = 10 }
		analytics.Inventory.AcceptMailboxSnapshot({ items = { [2447] = 10 }, visibleInbox = 10, totalInbox = 10, paginated = false, inboxPlayerMoney = 0, inboxAHSellerMoney = 0 })
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		local pF3Base = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pF3Base.latestTotal == 120000, "Finding 3 baseline: 100000 gold + 20000 pre-ledger mail = 120000 (got " .. tostring(pF3Base.latestTotal) .. ")")
		-- Pagination pushes 6x behind slot 50 (Page 1 now shows only 4x = 8,000c)
		host.app.char.mail = { ["Peacebloom"] = 4 }
		analytics.Inventory.AcceptMailboxSnapshot({ items = { [2447] = 4 }, visibleInbox = 50, totalInbox = 65, paginated = true, inboxPlayerMoney = 0, inboxAHSellerMoney = 0 })
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		local pF3After = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		local serF3 = Model.PortfolioSeries({ char = charMain, econ = econ, period = "7d" })
		check(pF3After.latestTotal == 120000 and serF3.latestTotal == 120000,
			string.format("Finding 3: Store.SaveSnapshot preserves DB.wealth[char] under mailPaginated downward cliff (port=%s series=%s)",
				tostring(pF3After.latestTotal), tostring(serF3.latestTotal)))

		-- 8) Review Finding #4: Model.Compute cache invalidation without manual Model.Invalidate() across mailAt crossing, hadNewMail clear, and liveSoldNoticeTime
		advanceTime(120)
		curGold = 100000
		host.app.char.bags = {}
		host.app.char.mail = {}
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[7506] = { { qty = 4, unit = 10000, auctionID = 96001, postedAt = mockNow - 30, name = "Gnomish Universal Remote" } },
		}
		_G.MerchantMasterLedgerDB.ownedAuctions[charMain] = nil
		_G.MerchantMasterLedgerDB.wealth[charMain] = nil
		_G.MerchantMasterLedgerDB.snaps[charMain] = nil
		analytics.Inventory.AcceptMailboxSnapshot({ items = {}, visibleInbox = 0, totalInbox = 0, paginated = false, inboxPlayerMoney = 0, inboxAHSellerMoney = 0 })
		Capture._snapshotSignature = nil
		Capture.QueueWealthSnapshot({ sync = true, force = true })
		-- t0+50: empty AH with HasNewMail()==true -> caches latestMail=40000 & mailUnreadHints=1
		advanceTime(50)
		_G.HasNewMail = function() return true end
		ownedRows = {}
		fire("AUCTION_HOUSE_CLOSED")
		fire("AUCTION_HOUSE_SHOW")
		advanceTime(0.30)
		fire("OWNED_AUCTIONS_UPDATED")
		local pF4Cached = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pF4Cached.latestMail == 40000 and type(pF4Cached.mailUnreadHints) == "table" and #pF4Cached.mailUnreadHints == 1,
			"Finding 4 setup: cached portfolio shows 40000 unseen mail + 1 unread hint")
		-- t0+60: clean 0/0 mailbox commit (NO manual Model.Invalidate()!) -> must invalidate cache immediately!
		advanceTime(10)
		_G.HasNewMail = function() return false end
		_G.GetInboxNumItems = function() return 0, 0 end
		_G.GetInboxHeaderInfo = function() return nil end
		local snapF4Clean = host.app.readMailboxOwnership(true, false)
		host.app.CommitMailboxSnapshot(snapF4Clean)
		local pF4AfterClean = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pF4AfterClean.latestMail == 0 and pF4AfterClean.mailUnreadHints == nil,
			string.format("Finding 4a: clean 0/0 mailbox commit invalidates Model.Compute cache without manual Invalidate (mail=%s hints=%s)",
				tostring(pF4AfterClean.latestMail), tostring(pF4AfterClean.mailUnreadHints)))
		-- Re-seed open lot after empty AH + clean mailbox, then fire CHAT_MSG_SYSTEM sale notice -> must invalidate Model.Compute cache immediately!
		_G.MerchantMasterLedgerDB.lots[charMain] = {
			[7506] = { { qty = 2, unit = 10000, auctionID = 96002, postedAt = mockNow - 10, name = "Gnomish Universal Remote" } },
		}
		for k in pairs(Capture.liveSoldNoticeTime) do Capture.liveSoldNoticeTime[k] = nil end
		local pF4PreNotice = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pF4PreNotice.latestMail == 0, "Finding 4b setup: cached portfolio shows 0 mail before CHAT_MSG_SYSTEM")
		fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Gnomish Universal Remote.")
		local pF4PostNotice = Model.Compute("portfolio", { char = charMain, econ = econ, period = "7d" })
		check(pF4PostNotice.latestMail == 20000,
			"Finding 4b: CHAT_MSG_SYSTEM liveSoldNoticeTime invalidates Model.Compute cache immediately (expected 20000, got " .. tostring(pF4PostNotice.latestMail) .. ")")
	end)

	_G.MerchantMasterLedgerDB = oldLedger
	_G.MerchantMasterDB = oldHostDB
	host.app.charKey = oldCharKey
	host.app.char = oldAppChar
	_G.GetMoney = oldMoney
	_G.HasNewMail = oldHasNewMail
	_G.AuctionHouseFrame = oldAHFrame
	_G.C_AuctionHouse = oldCAH
	_G.C_Timer = oldCTimer
	if _G.C_Timer and oldCTimerAfter then _G.C_Timer.After = oldCTimerAfter end
	_G.GetTime = oldGetTime
	if _G.C_Map then _G.C_Map.GetBestMapForUnit = oldBestMap end
	if host.SniperEngine and host.SniperEngine.ResetNeutralCache then host.SniperEngine.ResetNeutralCache() end
	host.GetItemMarketPrice = oldMarket
	host.GetVendorSellPrice = oldVendor
	host.IsItemSellable = oldIsSellable
	host.MarketScan = oldMarketScan
	host.AHChannel = oldAHChannel
	host.AHCancelEngine = oldAHCancelEngine
	_G.GetInboxNumItems = oldInboxNum
	_G.GetInboxHeaderInfo = oldInboxHeader
	_G.GetInboxInvoiceInfo = oldInboxInvoice
	_G.GetInboxItem = oldInboxItem
	_G.GetInboxItemLink = oldInboxLink
	if _G.C_Container then
		_G.C_Container.GetContainerNumSlots = oldBagSlots
		_G.C_Container.GetContainerItemInfo = oldBagInfo
	end
	Capture.visitedMailboxThisSession = oldVisited
	if host.app and host.app.panel then host.app.panel:Hide() end
	Store.Init()
	Model.Invalidate()
	check(ok, tostring(err))
end)

_G._MM_TEST_HOST = host
print(string.format("Analytics suite: %d cases, %d assertions, %d failures", cases, assertions, #failures))
if #failures > 0 then error(table.concat(failures, "\n\n"), 0) end

---------------------------------------------------------------------------------------------------
