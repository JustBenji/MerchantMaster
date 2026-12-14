-- All-Tab Performance & Event-Policy Invariant Suite for MerchantMaster
local testsDir = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local addonDir = testsDir .. "../"

local assertions = 0
local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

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
_G.IsControlKeyDown = function() return false end
_G.IsAltKeyDown = function() return false end
_G.InCombatLockdown = function() return false end
_G.PlaySound = function() end
_G.SOUNDKIT = { IG_MAINMENU_OPEN = 1, IG_MAINMENU_CLOSE = 2 }
_G.UISpecialFrames = {}
_G.SlashCmdList = {}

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
local tickers = {}
_G.C_Timer = {
	After = function(delay, fn)
		timers[#timers + 1] = { due = simNow + (tonumber(delay) or 0), fn = fn, cancelled = false }
	end,
	NewTimer = function(delay, fn)
		local t = { due = simNow + (tonumber(delay) or 0), fn = fn, cancelled = false }
		function t:Cancel() self.cancelled = true end
		function t:IsCancelled() return self.cancelled == true end
		timers[#timers + 1] = t
		return t
	end,
	NewTicker = function(interval, fn, iterations)
		local iv = math.max(0.01, tonumber(interval) or 1.0)
		local tk = {
			interval = iv,
			nextDue = simNow + iv,
			fn = fn,
			remaining = tonumber(iterations),
			cancelled = false,
		}
		function tk:Cancel() self.cancelled = true end
		function tk:IsCancelled() return self.cancelled == true end
		tickers[#tickers + 1] = tk
		return tk
	end,
}

local trackAlloc = false
local stormCounters = {
	frames = 0,
	regions = 0,
	refreshes = 0,
	warms = 0,
}

local createdFrames = {}
local onUpdateFrames = {}
local makeWidget
do
	local ANIM_MT = {
		__index = {
			SetOrder = function(self, o) self._order = o end,
			SetDuration = function(self, d) self._duration = d end,
			SetFromAlpha = function(self, a) self._fromAlpha = a end,
			SetToAlpha = function(self, a) self._toAlpha = a end,
			SetStartDelay = function(self, d) self._startDelay = d end,
			SetOffset = function(self, dx, dy) self._offsetX, self._offsetY = dx or 0, dy or 0 end,
			SetSmoothing = function(self, s) self._smoothing = s end,
		},
	}
	local ANIM_GROUP_MT = {
		__index = {
			CreateAnimation = function(self, kind)
				local an = setmetatable({
					_type = kind, _order = 1, _duration = 0, _startDelay = 0,
					_fromAlpha = 0, _toAlpha = 1, _offsetX = 0, _offsetY = 0, _smoothing = "NONE",
				}, ANIM_MT)
				self._anims[#self._anims + 1] = an
				return an
			end,
			SetToFinalAlpha = function(self, b) self._toFinalAlpha = (b == true) end,
			SetScript = function(self, ev, fn) self._scripts[ev] = fn end,
			GetScript = function(self, ev) return self._scripts[ev] end,
			IsPlaying = function(self) return self._playing == true end,
			Play = function(self)
				self._playing = true
				if self._scripts.OnPlay then self._scripts.OnPlay(self) end
			end,
			Stop = function(self) self._playing = false end,
		},
	}

	makeWidget = function(frameType, name, parent, countAsRegion)
		if trackAlloc then
			if countAsRegion then
				stormCounters.regions = stormCounters.regions + 1
			else
				stormCounters.frames = stormCounters.frames + 1
			end
		end
		local w = {
			_type = frameType or "Frame",
			_name = name,
			_parent = parent,
			_shown = true,
			_scripts = {},
			_events = {},
			_unitEvents = {},
			_text = "",
			_checked = false,
			_enabled = true,
			_scale = 1.0,
			_width = 100,
			_height = 20,
			_regions = {},
			_alpha = 1,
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
		function w:IsVisible()
			local cur = self
			while cur do
				if not cur._shown then return false end
				cur = cur._parent
			end
			return true
		end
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
		function w:SetAllPoints(rel)
			self._points = {
				{ "TOPLEFT", rel or self._parent, "TOPLEFT", 0, 0 },
				{ "BOTTOMRIGHT", rel or self._parent, "BOTTOMRIGHT", 0, 0 },
			}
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
		function w:EnableMouse(v) self._mouseEnabled = (v and true or false) end
		function w:IsMouseEnabled() return self._mouseEnabled == true end
		function w:EnableKeyboard(...) end
		function w:SetPropagateKeyboardInput(...) end
		function w:IsMouseOver() return false end
		function w:RegisterForDrag(...) end
		function w:RegisterForClicks(...) end
		function w:StartMoving() end
		function w:StopMovingOrSizing() end
		function w:SetToplevel(...) end
		function w:Raise() end
		function w:SetFrameStrata(...) end
		function w:SetFixedFrameStrata(...) end
		function w:SetFrameLevel(lvl) self._frameLevel = tonumber(lvl) or 1 end
		function w:SetFixedFrameLevel(...) end
		function w:GetFrameLevel() return self._frameLevel or 1 end
		function w:SetClipsChildren(b) self._clipsChildren = (b == true) end
		function w:DoesClipChildren() return self._clipsChildren == true end
		function w:SetAlpha(a) self._alpha = tonumber(a) or 1 end
		function w:GetAlpha() return self._alpha or 1 end
		function w:SetScale(s) self._scale = tonumber(s) or 1.0 end
		function w:GetScale() return self._scale end
		function w:GetEffectiveScale() return self._scale end
		function w:SetTitle(t) self._title = t end
		function w:SetPortraitToAsset(i) self._portrait = i end
		function w:SetScript(ev, fn)
			self._scripts[ev] = fn
			if ev == "OnUpdate" then
				onUpdateFrames[self] = (type(fn) == "function") and true or nil
			end
		end
		function w:GetScript(ev) return self._scripts[ev] end
		function w:HasScript(ev) return ev == "OnUpdate" or ev == "OnEvent" or ev == "OnShow" or ev == "OnHide" or ev == "OnClick" or ev == "OnEnter" or ev == "OnLeave" or ev == "OnSizeChanged" end
		function w:HookScript(ev, fn)
			local old = self._scripts[ev]
			self._scripts[ev] = function(...)
				if old then old(...) end
				fn(...)
			end
			if ev == "OnUpdate" then
				onUpdateFrames[self] = true
			end
		end
		function w:RegisterEvent(ev) self._events[ev] = true end
		function w:RegisterUnitEvent(ev, unit)
			self._unitEvents[ev] = self._unitEvents[ev] or {}
			self._unitEvents[ev][unit or "player"] = true
		end
		function w:UnregisterEvent(ev)
			self._events[ev] = nil
			self._unitEvents[ev] = nil
		end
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
		function w:SetBackdrop(...) end
		function w:SetBackdropColor(...) end
		function w:SetBackdropBorderColor(...) end
		function w:SetNormalTexture(...) end
		function w:SetPushedTexture(...) end
		function w:SetDisabledTexture(...) end
		function w:SetHighlightTexture(...) end
		function w:GetNormalTexture()
			if not self._normTex then self._normTex = makeWidget("Texture", nil, self, true) end
			return self._normTex
		end
		function w:GetPushedTexture()
			if not self._pushTex then self._pushTex = makeWidget("Texture", nil, self, true) end
			return self._pushTex
		end
		function w:GetDisabledTexture()
			if not self._disTex then self._disTex = makeWidget("Texture", nil, self, true) end
			return self._disTex
		end
		function w:GetCheckedTexture()
			if not self._chkTex then self._chkTex = makeWidget("Texture", nil, self, true) end
			return self._chkTex
		end
		function w:GetDisabledCheckedTexture()
			if not self._disChkTex then self._disChkTex = makeWidget("Texture", nil, self, true) end
			return self._disChkTex
		end
		function w:GetHighlightTexture()
			if not self._hiTex then self._hiTex = makeWidget("Texture", nil, self, true) end
			return self._hiTex
		end
		function w:GetThumbTexture()
			if not self._thumbTex then self._thumbTex = makeWidget("Texture", nil, self, true) end
			return self._thumbTex
		end
		function w:CreateAnimationGroup()
			return setmetatable({
				_owner = self, _playing = false, _toFinalAlpha = false, _scripts = {}, _anims = {},
			}, ANIM_GROUP_MT)
		end
		function w:Click(btn)
			if self._scripts.OnClick then self._scripts.OnClick(self, btn or "LeftButton") end
		end
		function w:CreateTexture(n)
			local t = makeWidget("Texture", n, self, true)
			self._regions[#self._regions + 1] = t
			return t
		end
		function w:CreateFontString(n)
			local fs = makeWidget("FontString", n, self, true)
			self._regions[#self._regions + 1] = fs
			return fs
		end
		function w:CreateMaskTexture(n)
			local m = makeWidget("MaskTexture", n, self, true)
			self._regions[#self._regions + 1] = m
			return m
		end
		function w:AddMaskTexture(...) end
		if frameType == "ScrollFrame" then
			function w:SetScrollChild(child) self._scrollChild = child end
			function w:GetScrollChild() return self._scrollChild end
			function w:SetVerticalScroll(v) self._vScroll = v end
			function w:GetVerticalScroll() return self._vScroll or 0 end
			function w:GetVerticalScrollRange() return 0 end
		elseif frameType == "Slider" then
			function w:SetOrientation(...) end
			function w:SetMinMaxValues(mn, mx)
				if type(self) == "table" then self._minVal, self._maxVal = mn, mx end
			end
			function w:SetValue(v)
				if type(self) == "table" then self._val = v else w._val = self end
			end
			function w:GetValue() return (type(self) == "table" and self._val) or w._val or 0 end
			function w:SetValueStep(...) end
			function w:SetObeyStepOnDrag(...) end
		elseif frameType == "StatusBar" then
			function w:SetStatusBarTexture(...) end
			function w:SetStatusBarColor(...) end
			function w:SetMinMaxValues(mn, mx)
				if type(self) == "table" then self._minVal, self._maxVal = mn, mx end
			end
			function w:SetValue(v)
				if type(self) == "table" then self._val = v else w._val = self end
			end
			function w:GetValue() return (type(self) == "table" and self._val) or w._val or 0 end
		elseif frameType == "GameTooltip" then
			w._lines = {}
			function w:SetOwner(...) self._lines = {} end
			function w:ClearLines() self._lines = {} end
			function w:AddLine(t) self._lines[#self._lines + 1] = tostring(t or "") end
			function w:AddDoubleLine(l, r) self._lines[#self._lines + 1] = tostring(l or "") .. " | " .. tostring(r or "") end
			function w:SetItemByID(id) self._lines[#self._lines + 1] = "Item:" .. tostring(id) end
			function w:SetHyperlink(h) self._lines[#self._lines + 1] = tostring(h) end
			function w:SetBagItem() self._lines = {} end
			function w:NumLines() return #(self._lines or {}) end
		end
		return w
	end
end

_G.UIParent = makeWidget("Frame", "UIParent", nil)
function _G.UIParent:GetWidth() return 1920 end
function _G.UIParent:GetHeight() return 1080 end
_G.GetCursorPosition = function() return 1100, 350 end
_G.Minimap = makeWidget("Frame", "Minimap", _G.UIParent)
function _G.Minimap:GetWidth() return 140 end
function _G.Minimap:GetHeight() return 140 end

_G.CreateFrame = function(frameType, name, parent, template)
	local f = makeWidget(frameType, name, parent, false)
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
					local rowWidget = self._frames[i]
					if not rowWidget then
						rowWidget = makeWidget("Button", nil, self, false)
						self._frames[i] = rowWidget
					end
					rowWidget:Show()
					self._view._initFn(rowWidget, items[i])
				end
				for i = limit + 1, #self._frames do
					self._frames[i]:Hide()
				end
			end
		end
		function f:ForEachFrame(fn)
			for _, fr in ipairs(self._frames or {}) do
				if fr:IsShown() then fn(fr) end
			end
		end
		function f:FullUpdate()
			if self._dp then self:SetDataProvider(self._dp) end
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
_G.GameTooltip = makeWidget("GameTooltip", "GameTooltip", _G.UIParent)
_G.GameTooltip_Hide = function() _G.GameTooltip:Hide() end
_G.Settings = {
	RegisterCanvasLayoutCategory = function(f, n) return { _frame = f, _name = n, GetID = function() return 99 end } end,
	RegisterAddOnCategory = function() end,
	OpenToCategory = function() end,
}

_G.Enum = {
	GameRule = { HardcoreRuleset = 1, RPRuleset = 2, PvPRuleset = 3 },
	AuctionHouseSortOrder = { Price = 0 },
}
_G.C_GameRules = { IsGameRuleActive = function() return false end }
_G.UnitFactionGroup = function() return "Horde" end
_G.GetRealmName = function() return "Normal" end
_G.UnitName = function() return "StandalonePlayer" end
_G.GetMoney = function() return 12345600 end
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

local mockFavorQty = 85
_G.C_CurrencyInfo = {
	GetCurrencyInfo = function(cid)
		if cid == 3402 then
			return { quantity = mockFavorQty, iconFileID = 237281 }
		end
	end,
}
_G.C_TradeSkillUI = { GetRecipeInfo = function() return nil end }

local equippedGear = {
	[1] = "|cff0070dd|Hitem:12640::::::::60:::::|h[Lionheart Helm]|h|r",
	[16] = "|cffa335ee|Hitem:17182::::::::60:::::|h[Sulfuras]|h|r",
}
_G.GetInventoryItemLink = function(unit, slot)
	if unit ~= "player" then return nil end
	return equippedGear[slot]
end
_G.GetInventoryItemID = function(unit, slot)
	local l = _G.GetInventoryItemLink(unit, slot)
	return l and tonumber(l:match("item:(%d+)")) or nil
end

local clientItemCache = {}
_G.C_Item = {
	GetItemInfo = function(id)
		local c = clientItemCache[id]
		if c then
			return c.name, nil, 2, 20, 15, "Trade Goods", "Herb", 20, "", 134400, 250, 7, 0, 0
		end
		return nil
	end,
	GetItemIconByID = function() return 134400 end,
	RequestLoadItemDataByID = function() end,
}

_G.NUM_BAG_SLOTS = 4
local bagData = {}
for b = 0, 4 do
	bagData[b] = {}
	for s = 1, 20 do
		local idx = b * 20 + s
		if idx <= 40 then
			local fakeID = 50000 + idx
			bagData[b][s] = {
				itemID = fakeID,
				stackCount = 5,
				iconFileID = 134400,
				hyperlink = string.format("|cffffffff|Hitem:%d::::::::20:::::|h[Test Item %d]|h|r", fakeID, idx),
			}
		end
	end
end
_G.C_Container = {
	GetContainerNumSlots = function(b) return (b >= 0 and b <= 4) and 20 or 0 end,
	GetContainerItemInfo = function(b, s) return bagData[b] and bagData[b][s] or nil end,
}
_G.C_TooltipInfo = {
	GetBagItem = function() return { lines = { { leftText = "Test Item" } } } end,
	GetItemByID = function() return { lines = { { leftText = "Recipe" } } } end,
}
_G.TSM_APPHELPER_LOAD_DATA = function() end
_G.TradeSkillMasterDB = {}

local ns = {}
local fixture = dofile(testsDir .. "fixture_toc.lua")
fixture.Load(addonDir, "MerchantMaster", ns)
local app = ns.app

-- Seed deterministic synthetic AH prices so every tab renders real rows without external snapshots
_G.MerchantMasterDB = _G.MerchantMasterDB or {}
_G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
local nh = { _scannedAt = wallEpoch - 120 }
for id in pairs(ns.ALL_CATALOG_IDS or {}) do
	nh[id] = { price = math.max(50, ((ns.VENDOR_SELL and ns.VENDOR_SELL[id]) or 100) * 3), qty = 25, at = wallEpoch - 120 }
end
_G.MerchantMasterDB.ahPrices["Normal-Horde"] = nh

local function fireAll(event, ...)
	local a1 = select(1, ...)
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		local fn = f._scripts and f._scripts.OnEvent
		if fn then
			local wantGlobal = f._events and f._events[event]
			local wantUnit = f._unitEvents and f._unitEvents[event] and f._unitEvents[event][a1 or "player"]
			if wantGlobal or wantUnit then
				fn(f, event, ...)
			end
		end
	end
end

local function stepOnUpdateAll(dt)
	local active = {}
	for f in pairs(onUpdateFrames) do
		active[#active + 1] = f
	end
	for i = 1, #active do
		local f = active[i]
		local fn = f._scripts and f._scripts.OnUpdate
		if type(fn) == "function" and f:IsShown() then
			fn(f, dt)
		end
	end
end

local function stepClock(targetTime)
	local stepDt = 0.05
	while simNow < targetTime - 1e-6 do
		local nextTick = math.min(targetTime, simNow + stepDt)
		while true do
			local nextIdx, bestDue, kind = nil, nil, nil
			for i, t in ipairs(timers) do
				if not t.cancelled and t.due <= nextTick then
					if not bestDue or t.due < bestDue then
						bestDue, nextIdx, kind = t.due, i, "timer"
					end
				end
			end
			for i, tk in ipairs(tickers) do
				if not tk.cancelled and tk.nextDue <= nextTick then
					if not bestDue or tk.nextDue < bestDue then
						bestDue, nextIdx, kind = tk.nextDue, i, "ticker"
					end
				end
			end
			if not nextIdx then break end
			local dt = math.max(0, bestDue - simNow)
			simNow = bestDue
			if dt > 0 then stepOnUpdateAll(dt) end
			if kind == "timer" then
				local job = table.remove(timers, nextIdx)
				if not job.cancelled then job.fn() end
			else
				local tk = tickers[nextIdx]
				if not tk.cancelled then
					tk.fn(tk)
					if tk.remaining then
						tk.remaining = tk.remaining - 1
						if tk.remaining <= 0 then tk.cancelled = true end
					end
					if not tk.cancelled then
						tk.nextDue = bestDue + tk.interval
					end
				end
			end
		end
		local remDt = nextTick - simNow
		simNow = nextTick
		if remDt > 0 then stepOnUpdateAll(remDt) end
	end
end

local function hasShortPendingTimer(horizonSec)
	local cutoff = simNow + horizonSec
	for _, t in ipairs(timers) do
		if not t.cancelled and t.due <= cutoff then
			return true
		end
	end
	return false
end

local function isAnyProviderWarming()
	for _, prov in ipairs({ app.superListProvider, app.vendorCrafterProvider, app.disenchantCrafterProvider, app.allItemsProvider }) do
		if prov and type(prov.IsWarming) == "function" and prov.IsWarming() then
			return true
		end
	end
	return false
end

local function settleTabWork(tabLabel)
	stepClock(simNow + 0.6)
	local limit = simNow + 120.0
	while simNow < limit and (isAnyProviderWarming() or hasShortPendingTimer(0.50)) do
		stepClock(simNow + 0.50)
	end
	check(not isAnyProviderWarming() and not hasShortPendingTimer(0.50),
		string.format("Tab %s failed to settle background/chunk timers within 120s virtual time", tostring(tabLabel)))
end

local function countActiveOnUpdates()
	local n = 0
	for f in pairs(onUpdateFrames) do
		if f:IsShown() and f._scripts and type(f._scripts.OnUpdate) == "function" then
			n = n + 1
		end
	end
	return n
end

-- Boot addon & settle login timers
fireAll("ADDON_LOADED", "MerchantMaster")
fireAll("PLAYER_LOGIN")
stepClock(simNow + 6.0)

---------------------------------------------------------------------------------------------------
-- 1. Policy Bijection & Safe-Default Fallback
---------------------------------------------------------------------------------------------------
do
	check(type(ns.VALID_LEAF_TABS) == "table", "ns.VALID_LEAF_TABS must be exposed")
	check(type(ns.TAB_EVENT_POLICY) == "table", "ns.TAB_EVENT_POLICY must be exposed")
	check(type(app.SAFE_DEFAULT_TAB_POLICY) == "table", "app.SAFE_DEFAULT_TAB_POLICY must be exposed")

	local leafCount, polCount = 0, 0
	for k, v in pairs(ns.VALID_LEAF_TABS) do
		if v then
			leafCount = leafCount + 1
			check(type(ns.TAB_EVENT_POLICY[k]) == "table", "Missing TAB_EVENT_POLICY entry for tab " .. tostring(k))
		end
	end
	for k in pairs(ns.TAB_EVENT_POLICY) do
		polCount = polCount + 1
		check(ns.VALID_LEAF_TABS[k] == true, "Extra TAB_EVENT_POLICY entry not in VALID_LEAF_TABS: " .. tostring(k))
	end
	check(leafCount == 47 and polCount == 47,
		string.format("Expected 47:47 tab policy bijection (got leaf=%d pol=%d)", leafCount, polCount))

	local unk = "__future_unlisted_tab__"
	local unkPol = app.getTabPolicy(unk)
	check(unkPol == app.SAFE_DEFAULT_TAB_POLICY, "Unknown tab falls back to SAFE_DEFAULT_TAB_POLICY")
	for _, rsn in ipairs({ "items", "currency", "cooldown", "bags", "ownership", "skills", "rep", "prices", "ah_buy", "auction_cancel" }) do
		check(app.tabAllowsRefresh(unk, rsn) == false, "Unknown tab rejects passive refresh reason " .. rsn)
	end
	for _, cap in ipairs({ "needsWarmers", "needsCooldownScan", "needsItemInfoRefresh", "needsBagCrates", "needsOwnedCounts", "needsShoppingSync" }) do
		check(app.tabWants(unk, cap) == false, "Unknown tab rejects capability " .. cap)
	end
end

---------------------------------------------------------------------------------------------------
-- 2. scanGear() Stability & Capture Wealth Snapshot No-Op on Unchanged Gear
---------------------------------------------------------------------------------------------------
do
	app.scanGear(true)
	local rev0 = app.ownershipRev or 0
	app.scanGear()
	check((app.ownershipRev or 0) == rev0, "Repeated scanGear() with identical gear does not bump ownershipRev")
	if ns.Analytics and ns.Analytics.Capture and ns.Analytics.Capture.QueueWealthSnapshot then
		ns.Analytics.Capture.QueueWealthSnapshot("test_nop")
		stepClock(simNow + 1.0)
		check((app.ownershipRev or 0) == rev0, "QueueWealthSnapshot on unchanged gear does not bump ownershipRev")
	end
	equippedGear[1] = "|cff0070dd|Hitem:12640:999:::::::60:::::|h[Lionheart Helm]|h|r"
	app.scanGear()
	check((app.ownershipRev or 0) == rev0 + 1, "scanGear() with changed enchant bumps ownershipRev by 1")
end

---------------------------------------------------------------------------------------------------
-- 3. Cross-Domain Invalidation Isolation
---------------------------------------------------------------------------------------------------
do
	local counts = { gf = 0, top20 = 0, sb = 0, sbUI = 0, allItems = 0 }
	local origGF = ns.GoblinFinanceModel and ns.GoblinFinanceModel.Invalidate
	local origTop20 = ns.GoblinFinanceTop20 and ns.GoblinFinanceTop20.Invalidate
	local origSB = ns.StockBookModel and ns.StockBookModel.Invalidate
	local origSBUI = ns.StockBook and ns.StockBook.Invalidate
	local origAI = app.allItemsProvider and app.allItemsProvider.Invalidate

	if ns.GoblinFinanceModel then
		ns.GoblinFinanceModel.Invalidate = function(...) counts.gf = counts.gf + 1; if origGF then return origGF(...) end end
	end
	if ns.GoblinFinanceTop20 then
		ns.GoblinFinanceTop20.Invalidate = function(...) counts.top20 = counts.top20 + 1; if origTop20 then return origTop20(...) end end
	end
	if ns.StockBookModel then
		ns.StockBookModel.Invalidate = function(...) counts.sb = counts.sb + 1; if origSB then return origSB(...) end end
	end
	if ns.StockBook then
		ns.StockBook.Invalidate = function(...) counts.sbUI = counts.sbUI + 1; if origSBUI then return origSBUI(...) end end
	end
	if app.allItemsProvider then
		app.allItemsProvider.Invalidate = function(...) counts.allItems = counts.allItems + 1; if origAI then return origAI(...) end end
	end

	app.invalidateRecipeStats("items", { [13468] = true })
	app.invalidateRecipeStats("currency")
	check(counts.gf == 0 and counts.top20 == 0, "items/currency invalidations never wipe Goblin Finance")
	check(counts.sb == 0 and counts.sbUI == 0, "items/currency invalidations never wipe Stock Book")

	counts.gf, counts.top20, counts.allItems = 0, 0, 0
	app.invalidateRecipeStats("cooldown", { [12345] = true })
	check(counts.gf == 0 and counts.top20 == 0 and counts.allItems == 0,
		"cooldown invalidation never wipes Goblin Finance or All Items")

	if ns.GoblinFinanceModel then ns.GoblinFinanceModel.Invalidate = origGF end
	if ns.GoblinFinanceTop20 then ns.GoblinFinanceTop20.Invalidate = origTop20 end
	if ns.StockBookModel then ns.StockBookModel.Invalidate = origSB end
	if ns.StockBook then ns.StockBook.Invalidate = origSBUI end
	if app.allItemsProvider then app.allItemsProvider.Invalidate = origAI end
end

---------------------------------------------------------------------------------------------------
-- 4. All-Tab Open-Window Passive Event Storm Matrix (All 47 Tabs + 3 Dashboard Modes)
---------------------------------------------------------------------------------------------------
local tabNames = {}
for k, v in pairs(ns.VALID_LEAF_TABS) do
	if v then tabNames[#tabNames + 1] = k end
end
table.sort(tabNames)

local testCases = {}
for _, tab in ipairs(tabNames) do
	if tab == "dashboard" then
		testCases[#testCases + 1] = { tab = "dashboard", mode = "classic" }
		testCases[#testCases + 1] = { tab = "dashboard", mode = "brief" }
		testCases[#testCases + 1] = { tab = "dashboard", mode = "bloomberg" }
	else
		testCases[#testCases + 1] = { tab = tab, mode = nil }
	end
end

local origRefresh = app.refresh
app.refresh = function(...)
	if trackAlloc then
		stormCounters.refreshes = stormCounters.refreshes + 1
	end
	return origRefresh(...)
end

local maxMs = 0
local maxKB = 0
local maxMsTab, maxKBTab = "", ""
local warmTracked = { super = 0, vc = 0, dc = 0, ai = 0 }
do
	local function wrapWarm(prov, key)
		if prov and type(prov.WarmInBackground) == "function" then
			local origW = prov.WarmInBackground
			prov.WarmInBackground = function(...)
				if trackAlloc then
					stormCounters.warms = stormCounters.warms + 1
					warmTracked[key] = warmTracked[key] + 1
				end
				return origW(...)
			end
		end
	end
	wrapWarm(app.superListProvider, "super")
	wrapWarm(app.vendorCrafterProvider, "vc")
	wrapWarm(app.disenchantCrafterProvider, "dc")
	wrapWarm(app.allItemsProvider, "ai")
end

local quietNoWarmTabs = {
	dashboard = true, goblin_finance = true, stock_book = true,
	armory = true, equip_flipper = true, an_overview = true, bags = true, console_overview = true,
}

for _, tc in ipairs(testCases) do
	local tab = tc.tab
	local label = tc.mode and (tab .. ":" .. tc.mode) or tab
	if tc.mode then
		MerchantMasterDB.dashboardMode = tc.mode
	end

	app.panel:Show()
	app.setTab(tab)
	settleTabWork(label)

	local idleUpdateScripts = countActiveOnUpdates()
	check(idleUpdateScripts == 0,
		string.format("Tab %s left %d active OnUpdate scripts after 0.6s settle", label, idleUpdateScripts))

	stormCounters.frames = 0
	stormCounters.regions = 0
	stormCounters.refreshes = 0
	stormCounters.warms = 0

	collectgarbage("collect")
	collectgarbage("collect")
	collectgarbage("stop")
	local gc0 = collectgarbage("count")
	local t0 = os.clock()
	trackAlloc = true

	for i = 1, 15 do
		fireAll("GET_ITEM_INFO_RECEIVED", 2589 + i, true)
		fireAll("GET_ITEM_INFO_RECEIVED", 980000 + i, true)
	end
	for _ = 1, 15 do
		fireAll("SPELL_UPDATE_COOLDOWN")
	end
	for i = 1, 5 do
		fireAll("CURRENCY_DISPLAY_UPDATE", 99900 + i)
		fireAll("CURRENCY_DISPLAY_UPDATE", 3402, mockFavorQty)
	end
	for _ = 1, 5 do
		fireAll("BAG_UPDATE_DELAYED")
		fireAll("UNIT_INVENTORY_CHANGED", "target")
		fireAll("UNIT_INVENTORY_CHANGED", "player")
		fireAll("UPDATE_FACTION")
	end

	stepClock(simNow + 3.0)

	trackAlloc = false
	local dtMs = (os.clock() - t0) * 1000
	local allocKB = math.max(0, collectgarbage("count") - gc0)
	collectgarbage("restart")

	if dtMs > maxMs then maxMs = dtMs; maxMsTab = label end
	if allocKB > maxKB then maxKB = allocKB; maxKBTab = label end

	local postUpdateScripts = countActiveOnUpdates()
	check(stormCounters.refreshes == 0,
		string.format("Tab %s triggered %d unexpected refreshes during passive event storm", label, stormCounters.refreshes))
	check(stormCounters.frames == 0 and stormCounters.regions == 0,
		string.format("Tab %s allocated frames=%d regions=%d during passive storm", label, stormCounters.frames, stormCounters.regions))
	check(postUpdateScripts == 0,
		string.format("Tab %s left %d active OnUpdate scripts after storm", label, postUpdateScripts))
	if quietNoWarmTabs[tab] then
		check(stormCounters.warms == 0,
			string.format("Quiet tab %s triggered %d background warmers", label, stormCounters.warms))
	end
	check(dtMs <= 250.0,
		string.format("Tab %s storm exceeded 250ms budget (got %.2fms)", label, dtMs))
	check(allocKB <= 1024.0,
		string.format("Tab %s storm exceeded 1024KB gross alloc budget (got %.1fKB)", label, allocKB))
end

---------------------------------------------------------------------------------------------------
-- 5. Changed-Bag Delta & Auction Cancel Burst Isolation
---------------------------------------------------------------------------------------------------
do
	local bagSilentTabs = { "goblin_finance", "realm_market", "deep_analysis", "armory", "equip_flipper", "sniper_gap", "console_overview" }
	for idx, tab in ipairs(bagSilentTabs) do
		app.panel:Show()
		app.setTab(tab)
		stepClock(simNow + 0.5)
		stormCounters.refreshes = 0
		trackAlloc = true
		bagData[0][1].stackCount = (bagData[0][1].stackCount or 5) + 1
		fireAll("BAG_UPDATE_DELAYED")
		stepClock(simNow + 1.5)
		trackAlloc = false
		check(stormCounters.refreshes == 0,
			string.format("Tab %s refreshed (%d) on changed-bag delta (step %d)", tab, stormCounters.refreshes, idx))
	end

	local cancelSilentTabs = {
		"goblin_finance", "realm_market", "deep_analysis", "armory", "equip_flipper",
		"dashboard", "darkmoon", "recipes", "console_overview", "sniper_gap",
	}
	for _, tab in ipairs(cancelSilentTabs) do
		app.panel:Show()
		app.setTab(tab)
		stepClock(simNow + 0.5)
		stormCounters.refreshes = 0
		trackAlloc = true
		for _ = 1, 3 do
			fireAll("AUCTION_CANCELED")
		end
		stepClock(simNow + 2.5)
		trackAlloc = false
		check(stormCounters.refreshes == 0,
			string.format("Tab %s refreshed (%d) on passive AUCTION_CANCELED burst", tab, stormCounters.refreshes))
	end
end

app.refresh = origRefresh
app.panel:Hide()
stepClock(simNow + 0.5)

print(string.format("PERF_INVARIANTS_OK tabs=%d cases=%d checks=%d max_ms=%.2f (%s) max_kb=%.1f (%s)",
	#tabNames, #testCases, assertions, maxMs, maxMsTab, maxKB, maxKBTab))
