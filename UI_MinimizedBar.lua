-- MerchantMaster UI_MinimizedBar.lua
-- Dual Minimized HUD concepts:
--   "strip" (Concept 3): 792x46 Slim 3-Zone Telemetry Strip with inline 24h sparkline
--   "pill"  (Concept 5): 512x48 Minimal Ticker Pill + Pop-Down Tool Drawer
-- Works across all 6 skins (goblin, human, night_elf, orc, undead, standard) and dark/light modes.

local _, ns = ...
ns = ns or {}

local MinimizedBar = {}
ns.MinimizedBar = MinimizedBar

local STRIP_W, STRIP_H = 792, 46
local PILL_W, PILL_H = 512, 48
local DRAWER_W, DRAWER_H = 512, 206
local SPARK_SEGMENTS = 23

MinimizedBar.STRIP_W = STRIP_W
MinimizedBar.STRIP_H = STRIP_H
MinimizedBar.PILL_W = PILL_W
MinimizedBar.PILL_H = PILL_H
MinimizedBar.DRAWER_W = DRAWER_W
MinimizedBar.DRAWER_H = DRAWER_H

local floor = math.floor
local abs = math.abs
local max = math.max
local min = math.min
local sqrt = math.sqrt
local atan2 = math.atan2
local format = string.format

local state = {
	built = false,
	panel = nil,
	app = nil,
	root = nil,
	strip = nil,
	pill = nil,
	drawer = nil,
	mouseWatcher = nil,
	drawerOpen = false,
	pendingKeyboardDisable = false,
	dirty = false,
	lastThemeSig = nil,
	lastAppliedStyle = nil,
	lastAHChromeSig = nil,
	lastFullTelemetryAt = 0,
	lastFullDrawerOpen = nil,
	lastTelemetry = nil,
	telemetryCache = nil,
	_themeApplyGen = 0,
}

local C = {
	WHITE = { 1, 1, 1, 1 },
	DARK_INK = { 0.04, 0.08, 0.06, 1 },
	WELL_LIGHT = { 1, 1, 1, 0.92 },
	WELL_DARK = { 0.14, 0.14, 0.16, 0.94 },
	GREEN_LIGHT = { 0.0, 0.478, 0.169, 1 },
	GREEN_DARK = { 0.19, 0.82, 0.35, 1 },
	GREEN_CUSTOM = { 0.16, 0.62, 0.34, 1 },
	BLUE_ACC = { 0.14, 0.58, 1.0, 1.0 },
	BOOST_HI = { 1, 1, 1, 1 },
	BOOST_LO = { 0.95, 0.95, 0.95, 1 },
	BLACK = { 0, 0, 0, 1 },
	RIM_LIGHT = { 0.28, 0.22, 0.14, 1 },
	RIM_DARK = { 0.16, 0.12, 0.08, 1 },
	INNER_RIM = { 0.05, 0.04, 0.03, 1 },
	RING_FALLBACK = { 0.78, 0.58, 0.22, 1 },
	BADGE_LIGHT = { 0.78, 0.12, 0.16, 1 },
	BADGE_DARK = { 0.88, 0.24, 0.28, 1 },
	BADGE_CUSTOM_INK = { 0.08, 0.05, 0.02, 1 },
	RL_L_LIGHT = { 0.855, 0.922, 0.996, 0.96 },
	RL_R_LIGHT = { 0.765, 0.875, 0.996, 0.96 },
	RL_L_DARK = { 0.09, 0.24, 0.44, 0.94 },
	RL_R_DARK = { 0.14, 0.38, 0.68, 0.94 },
	RL_TXT_LIGHT = { 0.00, 0.22, 0.56, 1 },
	RL_TXT_DARK = { 0.96, 0.98, 1.0, 1 },
	SCRATCH_L = { 0, 0, 0, 1 },
	SCRATCH_R = { 0, 0, 0, 1 },
}

local repaint = {}

---------------------------------------------------------------------------------------------------
-- Safe Helpers
---------------------------------------------------------------------------------------------------
local function isSecret(v)
	if _G.issecretvalue and _G.issecretvalue(v) then return true end
	if type(v) == "table" and _G.issecrettable and _G.issecrettable(v) then return true end
	return false
end

local function safeNum(v, fallback)
	if isSecret(v) then return fallback end
	local n = tonumber(v)
	if not n or n ~= n or n == math.huge or n == -math.huge then return fallback end
	return n
end

local function inCombat()
	if type(_G.InCombatLockdown) ~= "function" then return false end
	local ok, val = pcall(_G.InCombatLockdown)
	return ok and not isSecret(val) and val == true
end

local function isShiftDown()
	if type(_G.IsShiftKeyDown) ~= "function" then return false end
	local ok, val = pcall(_G.IsShiftKeyDown)
	return ok and not isSecret(val) and val == true
end

local function getTheme()
	return ns.Theme
end

local function getPalette()
	local T = getTheme()
	if T and type(T.GetActivePalette) == "function" then
		local ok, p = pcall(T.GetActivePalette)
		if ok and type(p) == "table" then return p end
	end
	return T and type(T.GetPalette) == "function" and T.GetPalette() or {}
end

local function isCustomSkin()
	local T = getTheme()
	return (T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin()) and true or false
end

local function getAsset(key)
	local T = getTheme()
	if T and type(T.ASSETS) == "table" then
		return T.ASSETS[key]
	end
	return nil
end

local function applyFont(fs, size, weight)
	if not fs then return end
	local T = getTheme()
	if T and type(T.ApplyFont) == "function" then
		pcall(T.ApplyFont, fs, size, weight)
	elseif fs.SetFont then
		pcall(fs.SetFont, fs, "Fonts\\FRIZQT__.TTF", size or 11, "")
	end
end

local function setColor(fs, col, alphaOverride)
	if not (fs and fs.SetTextColor) then return end
	col = col or { 1, 1, 1, 1 }
	fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, alphaOverride or col[4] or 1)
end

local function setTexCol(tex, col, alphaOverride)
	if not (tex and tex.SetColorTexture) then return end
	col = col or { 1, 1, 1, 1 }
	tex:SetColorTexture(col[1] or 1, col[2] or 1, col[3] or 1, alphaOverride or col[4] or 1)
end

local function setVertCol(tex, col, alphaOverride)
	if not (tex and tex.SetVertexColor) then return end
	col = col or { 1, 1, 1, 1 }
	tex:SetVertexColor(col[1] or 1, col[2] or 1, col[3] or 1, alphaOverride or col[4] or 1)
end

local function liftTooltip()
	local T = getTheme()
	if T and type(T.LiftTooltip) == "function" and _G.GameTooltip then
		pcall(T.LiftTooltip, _G.GameTooltip)
	end
end

local function hideTooltip()
	if type(_G.GameTooltip_Hide) == "function" then
		_G.GameTooltip_Hide()
	elseif _G.GameTooltip and _G.GameTooltip.Hide then
		_G.GameTooltip:Hide()
	end
end

local function formatMoney(copper, signed, section)
	local n = safeNum(copper, 0) or 0
	if type(ns.FormatMoneyCompact) == "function" then
		local ok, txt = pcall(ns.FormatMoneyCompact, n, signed == true, section or "overview_today")
		if ok and type(txt) == "string" and txt ~= "" then
			return txt
		end
	end
	local T = getTheme()
	if T and type(T.FormatCurrency) == "function" then
		local ok, txt = pcall(T.FormatCurrency, n, { signed = signed == true, section = section or "overview_today" })
		if ok and type(txt) == "string" and txt ~= "" then
			return txt
		end
	end
	return "0c"
end

local function formatPct24h(pct)
	local v = safeNum(pct, nil)
	if v == nil then return nil end
	if abs(v) < 0.05 then return "0.0%" end
	return format("%+.1f%%", v)
end

local function isAHOpen()
	if ns.MarketScan and type(ns.MarketScan.IsAHOpen) == "function" then
		local ok, open, hasModern = pcall(ns.MarketScan.IsAHOpen)
		if ok then
			local rawOpen = (not isSecret(open) and open == true) and true or false
			local modern = (not isSecret(hasModern) and hasModern == true) and true or false
			return rawOpen and modern, rawOpen, modern
		end
	end
	return false, false, false
end

local function isDraggingPanel()
	return (ns.Window and ns.Window.IsDragging and state.panel and ns.Window.IsDragging(state.panel)) and true or false
end

local function smartTooltipAnchor(owner)
	if not owner then return "ANCHOR_BOTTOM" end
	local dr = state.drawer
	if state.drawerOpen and dr and not dr._flippedUp then
		local p = state.pill
		if p and owner ~= dr and owner.GetParent then
			local par = owner:GetParent()
			if par == p or (par and par.GetParent and par:GetParent() == p) then
				return "ANCHOR_TOP"
			end
		end
	end
	local bottom = (owner.GetBottom and safeNum(owner:GetBottom(), nil)) or nil
	if bottom ~= nil then
		local scale = (owner.GetEffectiveScale and safeNum(owner:GetEffectiveScale(), nil))
			or (owner.GetScale and safeNum(owner:GetScale(), 1)) or 1
		local uiScale = (_G.UIParent and _G.UIParent.GetEffectiveScale and safeNum(_G.UIParent:GetEffectiveScale(), 1)) or 1
		if scale <= 0 then scale = 1 end
		if uiScale <= 0 then uiScale = 1 end
		local relScale = scale / uiScale
		if (bottom * relScale) < 180 then
			return "ANCHOR_TOP"
		end
	end
	return "ANCHOR_BOTTOM"
end

local function utf8Len(s)
	local n = 0
	local i, len = 1, #s
	while i <= len do
		local b = string.byte(s, i)
		if b >= 240 then
			i = i + 4
		elseif b >= 224 then
			i = i + 3
		elseif b >= 192 then
			i = i + 2
		else
			i = i + 1
		end
		n = n + 1
	end
	return n
end

local function utf8Truncate(s, maxChars)
	if type(s) ~= "string" or maxChars <= 0 then return "" end
	local n = 0
	local i, len = 1, #s
	while i <= len do
		if n >= maxChars then
			return s:sub(1, i - 1)
		end
		local b = string.byte(s, i)
		if b >= 240 then
			i = i + 4
		elseif b >= 224 then
			i = i + 3
		elseif b >= 192 then
			i = i + 2
		else
			i = i + 1
		end
		n = n + 1
	end
	return s
end

local function visibleTextLen(txt)
	local s = tostring(txt or "")
	s = s:gsub("|[cC]%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "  ")
	return utf8Len(s)
end

local function applyAdaptiveFont(fs, baseSize, weight, txt, mode)
	if not fs then return end
	local s = tostring(txt or "")
	local hasIcons = (s:find("|T", 1, true) ~= nil)
	local visLen = visibleTextLen(s)
	local targetSize = baseSize
	if mode == "pill_wealth" then
		if visLen > 15 or (hasIcons and visLen > 12) then
			targetSize = math.max(9, baseSize - 2)
		elseif hasIcons or visLen > 11 then
			targetSize = baseSize - 1
		end
	elseif mode == "pill_pct" then
		if visLen > 13 then
			targetSize = math.max(8, baseSize - 2)
		elseif visLen > 10 then
			targetSize = baseSize - 1
		end
	elseif mode == "strip_cart" then
		if visLen > 12 or (hasIcons and visLen > 9) then
			targetSize = math.max(8, baseSize - 2)
		elseif hasIcons or visLen > 9 then
			targetSize = baseSize - 1
		end
	elseif mode == "drawer_metric" then
		if visLen > 20 or (hasIcons and visLen > 16) then
			targetSize = baseSize - 2
		elseif hasIcons or visLen > 16 then
			targetSize = baseSize - 1
		end
	else
		if hasIcons or visLen > 16 then
			targetSize = baseSize - 1
		end
	end
	if fs._mmAdaptiveSize ~= targetSize then
		fs._mmAdaptiveSize = targetSize
		applyFont(fs, targetSize, weight)
	end
end

local function clearHoveredStates(repaintCleared)
	local s = state.strip
	if s then
		if s.deBtn and s.deBtn._hovered then
			s.deBtn._hovered = false
			if repaintCleared and repaint.toolBtn then repaint.toolBtn(s.deBtn) end
		elseif s.deBtn then
			s.deBtn._hovered = false
		end
		if s.buyerBtn and s.buyerBtn._hovered then
			s.buyerBtn._hovered = false
			if repaintCleared and repaint.toolBtn then repaint.toolBtn(s.buyerBtn) end
		elseif s.buyerBtn then
			s.buyerBtn._hovered = false
		end
		if s.taskBtn and s.taskBtn._hovered then
			s.taskBtn._hovered = false
			if repaintCleared and repaint.toolBtn then repaint.toolBtn(s.taskBtn) end
		elseif s.taskBtn then
			s.taskBtn._hovered = false
		end
		if s.cartBtn and s.cartBtn._hovered then
			s.cartBtn._hovered = false
			if repaintCleared and repaint.cartBtn then repaint.cartBtn(s.cartBtn, true) end
		elseif s.cartBtn then
			s.cartBtn._hovered = false
		end
		local sAhWasHov = (s.ahBox and s.ahBox._hovered) or (s.refreshBtn and s.refreshBtn._hovered)
		if s.ahBox then s.ahBox._hovered = false end
		if s.refreshBtn then s.refreshBtn._hovered = false end
		if sAhWasHov and repaintCleared and repaint.ahBox then
			repaint.ahBox(s.ahBox, s.refreshBtn)
		end
		if s.pinBtn and s.pinBtn._hovered then
			s.pinBtn._hovered = false
			if repaintCleared and repaint.pinBtn then repaint.pinBtn(s.pinBtn) end
		elseif s.pinBtn then
			s.pinBtn._hovered = false
		end
	end
	local p = state.pill
	if p then
		if p.cartBtn and p.cartBtn._hovered then
			p.cartBtn._hovered = false
			if repaintCleared and repaint.cartBtn then repaint.cartBtn(p.cartBtn, false) end
		elseif p.cartBtn then
			p.cartBtn._hovered = false
		end
		local pAhWasHov = (p.ahBox and p.ahBox._hovered) or (p.refreshBtn and p.refreshBtn._hovered)
		if p.ahBox then p.ahBox._hovered = false end
		if p.refreshBtn then p.refreshBtn._hovered = false end
		if pAhWasHov and repaintCleared and repaint.ahBox then
			repaint.ahBox(p.ahBox, p.refreshBtn)
		end
		if p.toolsBtn then p.toolsBtn._hovered = false end
		if p.pinBtn and p.pinBtn._hovered then
			p.pinBtn._hovered = false
			if repaintCleared and repaint.pinBtn then repaint.pinBtn(p.pinBtn) end
		elseif p.pinBtn then
			p.pinBtn._hovered = false
		end
	end
	local dr = state.drawer
	if dr then
		if dr.deBtn then dr.deBtn._hovered = false end
		if dr.buyerBtn then dr.buyerBtn._hovered = false end
		if dr.taskBtn then dr.taskBtn._hovered = false end
		if dr.sniperBtn then dr.sniperBtn._hovered = false end
		if dr.quickRefreshCartBtn then dr.quickRefreshCartBtn._hovered = false end
	end
end

local function isBarVisible()
	local root = state.root
	if not root then return false end
	if root.IsShown and not root:IsShown() then return false end
	if root.IsVisible and not root:IsVisible() then return false end
	local panel = state.panel
	if panel then
		if panel.IsShown and not panel:IsShown() then return false end
		if panel.IsVisible and not panel:IsVisible() then return false end
	end
	return true
end

local function isMouseOverFrame(frame)
	if not (frame and frame.IsShown and frame:IsShown()) then return false end
	if type(frame.IsMouseOver) == "function" then
		local ok, over = pcall(frame.IsMouseOver, frame)
		if ok and not isSecret(over) and over == true then
			return true
		end
	end
	return false
end

local function makeSurface(frame, kind, fill, stroke, opts)
	local T = getTheme()
	if T and type(T.NineApple) == "function" then
		local ok, plate = pcall(T.NineApple, frame, kind, fill, stroke, opts)
		if ok and plate then return plate end
	end
	local bg = frame:CreateTexture(nil, (opts and opts.layer) or "BACKGROUND", nil, (opts and opts.sub) or 0)
	bg:SetAllPoints(frame)
	setTexCol(bg, type(fill) == "table" and fill or { 0.14, 0.14, 0.16, 0.96 })
	local fallback = { _bg = bg }
	function fallback:SetFill(r, g, b, a) bg:SetColorTexture(r or 0, g or 0, b or 0, a or 1) end
	function fallback:SetStroke() end
	function fallback:UpdateTheme(f)
		if type(f) == "table" then bg:SetColorTexture(f[1] or 0, f[2] or 0, f[3] or 0, f[4] or 1) end
	end
	function fallback:SetShown(b) bg:SetShown(b and true or false) end
	return fallback
end

local function paintPlate(plate, fill, stroke)
	if not plate then return end
	if type(plate.SetFill) == "function" and type(fill) == "table" then
		plate:SetFill(fill[1] or 0, fill[2] or 0, fill[3] or 0, fill[4] or 1)
	elseif type(plate.UpdateTheme) == "function" then
		plate:UpdateTheme(fill, stroke)
		return
	end
	if type(plate.SetStroke) == "function" then
		if type(stroke) == "table" then
			plate:SetStroke(stroke[1] or 1, stroke[2] or 1, stroke[3] or 1, stroke[4] or 1)
		elseif stroke == false then
			plate:SetStroke(0, 0, 0, 0)
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Public Style API
---------------------------------------------------------------------------------------------------
function MinimizedBar.NormalizeStyle(styleKey)
	if not isSecret(styleKey) and styleKey == "pill" then
		return "pill"
	end
	return "strip"
end

function MinimizedBar.GetStyle()
	local db = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or nil
	return MinimizedBar.NormalizeStyle(db and db.minimizedStyle)
end

function MinimizedBar.GetDimensions(styleKey)
	local s = MinimizedBar.NormalizeStyle(styleKey or MinimizedBar.GetStyle())
	if s == "pill" then
		return PILL_W, PILL_H
	end
	return STRIP_W, STRIP_H
end

---------------------------------------------------------------------------------------------------
-- Telemetry Collector
---------------------------------------------------------------------------------------------------
local function nowClock()
	if type(_G.GetTime) == "function" then
		local ok, t = pcall(_G.GetTime)
		if ok and not isSecret(t) and type(t) == "number" and t == t then
			return t
		end
	end
	return nil
end

local function wallNowSec()
	local Store = ns.Analytics and ns.Analytics.Store
	if Store and type(Store.Now) == "function" then
		local ok, t = pcall(Store.Now)
		local n = ok and safeNum(t, nil) or nil
		if n and n > 0 then return n end
	end
	if type(_G.time) == "function" then
		local ok, t = pcall(_G.time)
		local n = ok and safeNum(t, nil) or nil
		if n and n > 0 then return n end
	end
	if os and os.time then
		return safeNum(os.time(), 0) or 0
	end
	return 0
end

local AH_SCAN_TELEMETRY_THROTTLE = 0.25

function MinimizedBar.InvalidateTelemetryCache()
	state.telemetryCache = nil
end

function MinimizedBar.CollectAHStatus(appRef)
	local app = appRef or state.app or ns.app
	local ui = app and app.ui or {}
	local marketState = (ns.MarketScan and type(ns.MarketScan.GetState) == "function")
		and ns.MarketScan.GetState() or {}
	local cartQR = (ns.MarketScan and type(ns.MarketScan.GetQuickRefreshState) == "function")
		and ns.MarketScan.GetQuickRefreshState("cart") or nil
	local rawSync = (type(ui._statusSyncStr) == "string" and ui._statusSyncStr ~= "") and ui._statusSyncStr or "AH Ready"
	local shortSync = rawSync
	if shortSync == "No AH Scan Yet" then
		shortSync = "AH --"
	elseif utf8Len(shortSync) > 12 then
		shortSync = utf8Truncate(shortSync, 12)
	end
	local refreshCtrl = (ui.winChrome and ui.winChrome.ahRefresh) or ui.ahRefresh
	local staleForReload = (refreshCtrl and type(refreshCtrl.state) == "table" and refreshCtrl.state.staleForReload == true) or false
	local snapAgeMin = (refreshCtrl and type(refreshCtrl.state) == "table" and refreshCtrl.state.snapAgeMin) or nil
	local lotScanTotal = (type(app) == "table" and safeNum(app.lotScanTotal, 0)) or 0
	local isScanning = ((marketState and marketState.active == true) or (lotScanTotal > 0)) and true or false
	local ahStatus = "green"
	if isScanning then
		ahStatus = "blue"
		shortSync = "Scanning"
	elseif ui._statusNoScanYet then
		ahStatus = "orange"
	elseif refreshCtrl and type(refreshCtrl.state) == "table" and type(refreshCtrl.state.status) == "string" then
		ahStatus = refreshCtrl.state.status
	end
	if staleForReload and not isScanning then
		ahStatus = "blue"
		shortSync = "Reload"
	end
	local ahOpen, ahRawOpen, ahModern = isAHOpen()
	return {
		ahOpen = ahOpen,
		ahRawOpen = ahRawOpen,
		ahModern = ahModern,
		ahScanning = isScanning,
		ahStatus = ahStatus,
		ahText = shortSync,
		ahFullText = rawSync,
		staleForReload = staleForReload,
		snapAgeMin = snapAgeMin,
		cartQR = cartQR,
	}
end

function MinimizedBar.CollectTelemetry(appRef)
	local app = appRef or state.app or ns.app
	local econInfo = (type(ns.CurrentEconomyInfo) == "function") and ns.CurrentEconomyInfo() or nil
	local econKey = (type(econInfo) == "table" and econInfo.effectiveKey) or nil

	local Store = ns.Analytics and ns.Analytics.Store
	local storeVer = (Store and Store.version) or 0
	local ahVer = (Store and Store.ahSalesVersion) or 0
	local accVer = (Store and Store.accountingVersion) or 0
	local invVer = (ns.Inventory and ns.Inventory.version) or 0
	local priceRev = (type(ns.GetPriceDataRevision) == "function" and ns.GetPriceDataRevision()) or ns.priceCacheEpoch or 0
	local gold = 0
	if type(_G.GetMoney) == "function" then
		local okM, money = pcall(_G.GetMoney)
		if okM then gold = safeNum(money, 0) or 0 end
	end
	local hourFloor = floor(wallNowSec() / 3600)

	local Model = ns.Analytics and ns.Analytics.Model
	local pfFn = Model and ((type(Model.PortfolioSeries) == "function" and Model.PortfolioSeries)
		or (type(Model.Compute) == "function" and Model.Compute)) or nil
	local Brief = ns.DashboardBrief
	local wealthFn = Brief and type(Brief.BuildWealthChartSeries) == "function" and Brief.BuildWealthChartSeries or nil
	local salesFn = Brief and type(Brief.ComputeAHSalesSummary) == "function" and Brief.ComputeAHSalesSummary or nil

	local telSig = format("%s|%s|%s|%s|%s|%s|%s|%d",
		tostring(econKey or ""), tostring(storeVer), tostring(ahVer), tostring(accVer),
		tostring(invVer), tostring(priceRev), tostring(gold), hourFloor)

	local wealthTotal, change24h, pct24h
	local wealthPoints
	local latestGold, latestItems, latestListed
	local sessionPnL

	local tc = state.telemetryCache
	if tc and tc.sig == telSig and tc.pfFn == pfFn and tc.wealthFn == wealthFn and tc.salesFn == salesFn then
		wealthTotal = tc.wealthTotal
		change24h = tc.change24h
		pct24h = tc.pct24h
		wealthPoints = tc.wealthPoints
		latestGold = tc.latestGold
		latestItems = tc.latestItems
		latestListed = tc.latestListed
		sessionPnL = tc.sessionPnL
	else
		wealthTotal = 0
		change24h = 0
		wealthPoints = {}
		latestGold, latestItems, latestListed = 0, 0, 0
		sessionPnL = 0

		local pf = nil
		if Model and type(Model.PortfolioSeries) == "function" then
			local okP, resP = pcall(Model.PortfolioSeries, { char = "all", econ = econKey, period = "7d", skipIntraday = true })
			if okP and type(resP) == "table" then
				pf = resP
				latestGold = safeNum(pf.latestGold, 0) or 0
				latestItems = safeNum(pf.latestItems, 0) or 0
				latestListed = safeNum(pf.latestListed, 0) or 0
			end
		elseif Model and type(Model.Compute) == "function" then
			local okP, resP = pcall(Model.Compute, "portfolio", { char = "all", econ = econKey, period = "7d" })
			if okP and type(resP) == "table" then
				pf = resP
				latestGold = safeNum(pf.latestGold, 0) or 0
				latestItems = safeNum(pf.latestItems, 0) or 0
				latestListed = safeNum(pf.latestListed, 0) or 0
			end
		end

		if wealthFn then
			local ok, series = pcall(wealthFn, "hourly", "24h", econKey, pf)
			if ok and type(series) == "table" then
				wealthTotal = safeNum(series.latestTotal, 0) or 0
				change24h = safeNum(series.change24h, 0) or 0
				if type(series.points) == "table" then
					wealthPoints = series.points
				end
			end
		end
		local seriesWealthTotal = wealthTotal
		local hasSeriesBaseline = (seriesWealthTotal > 0 or change24h ~= 0)
		local origBase24h = seriesWealthTotal - change24h
		if wealthTotal == 0 and type(pf) == "table" then
			wealthTotal = safeNum(pf.latestTotal, 0) or 0
		end
		if latestGold == 0 and latestItems == 0 and latestListed == 0 then
			latestGold = gold
		end
		local componentTotal = latestGold + latestItems + latestListed
		if componentTotal > wealthTotal then
			wealthTotal = componentTotal
		end
		if hasSeriesBaseline and wealthTotal ~= seriesWealthTotal then
			change24h = wealthTotal - origBase24h
		end

		if salesFn then
			local okS, sum = pcall(salesFn, econKey, "24h")
			if okS and type(sum) == "table" then
				sessionPnL = safeNum(sum.todayProfit, 0) or 0
			end
		end

		local base24h = wealthTotal - change24h
		if base24h > 0 then
			pct24h = (change24h / base24h) * 100
		else
			pct24h = nil
		end

		state.telemetryCache = {
			sig = telSig,
			pfFn = pfFn,
			wealthFn = wealthFn,
			salesFn = salesFn,
			wealthTotal = wealthTotal,
			change24h = change24h,
			pct24h = pct24h,
			wealthPoints = wealthPoints,
			latestGold = latestGold,
			latestItems = latestItems,
			latestListed = latestListed,
			sessionPnL = sessionPnL,
		}
	end

	local ui = app and app.ui or {}
	local style = MinimizedBar.GetStyle()
	local basket = (type(ui._basketSummary) == "table") and ui._basketSummary or { count = 0, spend = 0, unpriced = 0 }
	local cartCount = safeNum(basket.count, 0) or 0
	local cartSpend = safeNum(basket.spend, 0) or 0
	local cartRefreshCount = 0
	if style == "pill" and state.drawerOpen and app and type(app.collectCartQuickRefreshItems) == "function" then
		local cartRefreshIDs = app.collectCartQuickRefreshItems()
		cartRefreshCount = type(cartRefreshIDs) == "table" and #cartRefreshIDs or 0
	end

	local taskCount = 0
	if type(ui._updateTopTaskListBadge) == "function" then
		local okT, tc = pcall(ui._updateTopTaskListBadge)
		if okT and safeNum(tc, nil) ~= nil then
			taskCount = safeNum(tc, 0) or 0
		end
	elseif app and app.orderFlow and type(app.orderFlow.GetTaskListBadgeCount) == "function" then
		local okT, tc = pcall(app.orderFlow.GetTaskListBadgeCount)
		if okT then taskCount = safeNum(tc, 0) or 0 end
	elseif ui.topTaskListBtn and safeNum(ui.topTaskListBtn._badgeCount, nil) ~= nil then
		taskCount = safeNum(ui.topTaskListBtn._badgeCount, 0) or 0
	end

	local ah = MinimizedBar.CollectAHStatus(app)

	return {
		wealthTotal = wealthTotal,
		change24h = change24h,
		pct24h = pct24h,
		wealthPoints = wealthPoints,
		latestGold = latestGold,
		latestItems = latestItems,
		latestListed = latestListed,
		sessionPnL = sessionPnL,
		cartCount = cartCount,
		cartSpend = cartSpend,
		cartRefreshCount = cartRefreshCount,
		taskCount = taskCount,
		ahOpen = ah.ahOpen,
		ahRawOpen = ah.ahRawOpen,
		ahModern = ah.ahModern,
		ahScanning = ah.ahScanning,
		ahStatus = ah.ahStatus,
		ahText = ah.ahText,
		ahFullText = ah.ahFullText,
		staleForReload = ah.staleForReload,
		snapAgeMin = ah.snapAgeMin,
		cartQR = ah.cartQR,
	}
end

---------------------------------------------------------------------------------------------------
-- Shared Action Callbacks
---------------------------------------------------------------------------------------------------
local function triggerDisenchant()
	MinimizedBar.CloseDrawer()
	if ns.DisenchantHelper and type(ns.DisenchantHelper.Toggle) == "function" then
		ns.DisenchantHelper.Toggle()
	end
end

local function triggerSendToBuyer()
	MinimizedBar.CloseDrawer()
	local app = state.app or ns.app
	if not app then return end
	if app.hasUnifiedShoppingItems and app.hasUnifiedShoppingItems() and app.syncUnifiedShoppingList then
		app.syncUnifiedShoppingList()
	end
	if app.sendShoppingRowsToBuyer then
		app.sendShoppingRowsToBuyer(app.rawUnifiedShoppingRows or app.activeShoppingRows, "Shopping List")
	end
end

local function triggerMailTasks()
	MinimizedBar.CloseDrawer()
	local app = state.app or ns.app
	if not app then return end
	if app.openCraftingTaskStrip then
		app.openCraftingTaskStrip(true)
	elseif app.enterOrderFlowMode then
		app.enterOrderFlowMode("craft")
	end
end

local function triggerGapSniper()
	MinimizedBar.CloseDrawer()
	local app = state.app or ns.app
	if not app then return end
	if app.setMinimized then app.setMinimized(false, true) end
	if state.panel and state.panel.Show and not (state.panel.IsShown and state.panel:IsShown()) then
		state.panel:Show()
	end
	if app.setTab then
		app.setTab("sniper_gap")
	elseif app.refresh then
		app.refresh()
	end
end

local function triggerToggleCart()
	MinimizedBar.CloseDrawer()
	local app = state.app or ns.app
	if app and app.toggleShoppingWindow then
		app.toggleShoppingWindow()
	end
end

local function triggerAHRefresh()
	local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
	if isShiftDown() or (d and d.staleForReload and not d.ahScanning and not d.ahOpen) then
		if type(ns.TrySafeReload) == "function" then
			ns.TrySafeReload()
		end
		return
	end
	if inCombat() then return end
	local app = state.app or ns.app
	if app and type(app.toggleScanOrPrompt) == "function" then
		app.toggleScanOrPrompt()
	elseif app and app.ui and app.ui.winChrome and app.ui.winChrome.ahRefresh and app.ui.winChrome.ahRefresh.button
		and app.ui.winChrome.ahRefresh.button.Click then
		app.ui.winChrome.ahRefresh.button:Click("LeftButton")
	elseif _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RefreshMarket) == "function" then
		_G.MerchantMasterAPI.RefreshMarket()
	end
	MinimizedBar.Refresh()
end

local function triggerCartQuickRefresh()
	local app = state.app or ns.app
	if app and type(app.refreshCartQuickPrices) == "function" then
		app.refreshCartQuickPrices()
	end
	MinimizedBar.Refresh()
end

local function triggerOpacity(anchorBtn)
	MinimizedBar.CloseDrawer()
	local app = state.app or ns.app
	local op = app and app.ui and app.ui.opacityControl
	if op then
		if op.SetAnchor and anchorBtn then op:SetAnchor(anchorBtn) end
		if op.Toggle then op:Toggle() end
	end
end

local function triggerRestore()
	MinimizedBar.CloseDrawer()
	local app = state.app or ns.app
	if app and app.setMinimized then
		app.setMinimized(false)
	end
end

local function isPinned()
	local app = state.app or ns.app
	if app and type(app.getMinimizedAlwaysOnTop) == "function" then
		return app.getMinimizedAlwaysOnTop() == true
	end
	return (type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB.minimizedAlwaysOnTop == true) and true or false
end

local function showPinTooltip(owner)
	if not _G.GameTooltip then return end
	local pinned = isPinned()
	_G.GameTooltip:SetOwner(owner, smartTooltipAnchor(owner))
	if pinned then
		_G.GameTooltip:AddLine("Pinned in Foreground (Esc-Proof)", 0.35, 0.96, 0.65)
		_G.GameTooltip:AddLine("Minimized bar stays on top (HIGH strata), ignores Escape, and auto-opens on login.", 0.82, 0.86, 0.90, true)
		_G.GameTooltip:AddLine("Click to unpin.", 0.65, 0.85, 1)
	else
		_G.GameTooltip:AddLine("Pin in Foreground (Ignore Esc)", 1, 1, 1)
		_G.GameTooltip:AddLine("Keep the minimized bar on top of other windows, ignore Escape, and auto-show on login.", 0.82, 0.86, 0.90, true)
		_G.GameTooltip:AddLine("Click to pin in foreground.", 0.65, 0.85, 1)
	end
	liftTooltip()
	_G.GameTooltip:Show()
end

local function triggerTogglePin(owner)
	local nextVal = not isPinned()
	local app = state.app or ns.app
	if app and type(app.setMinimizedAlwaysOnTop) == "function" then
		app.setMinimizedAlwaysOnTop(nextVal)
	else
		if type(_G.MerchantMasterDB) == "table" then
			_G.MerchantMasterDB.minimizedAlwaysOnTop = nextVal
		end
		if repaint.pinBtns then repaint.pinBtns() end
	end
	if owner and _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(owner) then
		showPinTooltip(owner)
	end
end

local function createPinControlButton(parent, size)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	b.plate = makeSurface(b, "glass_r8", "pillTrack", "borderStrong", { cornerSize = 6, noSpecular = true })
	b.icon = b:CreateTexture(nil, "OVERLAY", nil, 2)
	local iconSz = (size <= 22) and 11 or 12
	b.icon:SetSize(iconSz, iconSz)
	b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
	local lockTex = getAsset("icon_lock")
	if lockTex then b.icon:SetTexture(lockTex) end
	b._iconPath = lockTex
	b:SetScript("OnClick", function(self)
		triggerTogglePin(self)
	end)
	b:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.pinBtn then repaint.pinBtn(self) end
		showPinTooltip(self)
	end)
	b:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.pinBtn then repaint.pinBtn(self) end
		hideTooltip()
	end)
	return b
end

local function triggerClose()
	MinimizedBar.CloseDrawer()
	if state.panel and state.panel.Hide then
		state.panel:Hide()
	end
end

local function toggleStyleRightClick()
	local cur = MinimizedBar.GetStyle()
	local nextKey = (cur == "strip") and "pill" or "strip"
	local app = state.app or ns.app
	if app and type(app.setMinimizedStyle) == "function" then
		app.setMinimizedStyle(nextKey)
	else
		MinimizedBar.SetStyle(nextKey, app)
	end
end

local function showWealthTooltip(owner)
	if not _G.GameTooltip then return end
	local data = state.lastTelemetry or MinimizedBar.CollectTelemetry()
	_G.GameTooltip:SetOwner(owner, smartTooltipAnchor(owner))
	_G.GameTooltip:AddLine("MerchantMaster \194\183 24h Wealth", 1, 0.88, 0.45)
	_G.GameTooltip:AddDoubleLine("Total Wealth:", formatMoney(data.wealthTotal, false), 0.82, 0.86, 0.90, 1, 1, 1)
	local chg24 = data.change24h or 0
	local signCol = (chg24 > 0) and { 0.30, 0.92, 0.56 }
		or ((chg24 < 0) and { 1.0, 0.42, 0.45 } or { 0.85, 0.88, 0.92 })
	local tipPctStr = formatPct24h(data.pct24h)
	local gainTipStr = tipPctStr and format("%s (%s)", formatMoney(chg24, true), tipPctStr) or formatMoney(chg24, true)
	_G.GameTooltip:AddDoubleLine(
		"24h Gain:",
		gainTipStr,
		0.82, 0.86, 0.90,
		signCol[1], signCol[2], signCol[3]
	)
	local pnlVal = data.sessionPnL or 0
	local pnlCol = (pnlVal > 0) and { 0.30, 0.92, 0.56 }
		or ((pnlVal < 0) and { 1.0, 0.42, 0.45 } or { 0.85, 0.88, 0.92 })
	_G.GameTooltip:AddDoubleLine("Today's Profit:", formatMoney(pnlVal, true), 0.82, 0.86, 0.90, pnlCol[1], pnlCol[2], pnlCol[3])
	_G.GameTooltip:AddDoubleLine("Liquid Gold:", formatMoney(data.latestGold, false), 0.72, 0.76, 0.82, 1, 0.92, 0.65)
	_G.GameTooltip:AddDoubleLine("Inventory + Listed:", formatMoney((data.latestItems or 0) + (data.latestListed or 0), false), 0.72, 0.76, 0.82, 0.88, 0.92, 0.98)
	_G.GameTooltip:AddLine("Right-click to switch UI style", 0.60, 0.78, 0.95, true)
	liftTooltip()
	_G.GameTooltip:Show()
end

local function showAHStatusTooltip(owner)
	if not _G.GameTooltip then return end
	local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
	_G.GameTooltip:SetOwner(owner, smartTooltipAnchor(owner))
	_G.GameTooltip:AddLine("Auction House Price Status", 1, 0.88, 0.45)
	_G.GameTooltip:AddDoubleLine("Latest Data:", d.ahFullText or "AH Ready", 0.82, 0.86, 0.90, 1, 1, 1)
	_G.GameTooltip:AddLine("Snap <age> = automated SnapshotData export \194\183 AH <age> = live in-game AH scan.", 0.82, 0.86, 0.90, true)
	if d.staleForReload and not d.ahScanning then
		_G.GameTooltip:AddLine("Fresh snapshot ready (" .. tostring(d.snapAgeMin or "65+") .. "m old)", 0.35, 0.76, 1.0)
		_G.GameTooltip:AddLine("Left-click to reload UI and load fresh data (out of combat), or run /mm reload.", 0.82, 0.92, 1.0, true)
	end
	_G.GameTooltip:AddLine("Click the refresh icon to scan live AH prices.", 0.65, 0.85, 1, true)
	liftTooltip()
	_G.GameTooltip:Show()
end

local function showDrawerCartQRTooltip(owner)
	if not _G.GameTooltip then return end
	local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
	local n = d.cartRefreshCount or 0
	_G.GameTooltip:SetOwner(owner, smartTooltipAnchor(owner))
	if d.cartQR and d.cartQR.active then
		_G.GameTooltip:AddLine("Quick Refresh Shopping List", 0.35, 0.80, 1.0)
		_G.GameTooltip:AddLine(format("Scanning %d/%d... (click to cancel)", d.cartQR.done or 0, d.cartQR.total or n), 1, 1, 1)
	elseif not d.ahOpen then
		_G.GameTooltip:AddLine("Quick Refresh Shopping List", 1, 0.82, 0)
		if d.ahRawOpen and not d.ahModern then
			_G.GameTooltip:AddLine("Quick Refresh requires the modern Auction House.", 0.9, 0.9, 0.92, true)
		else
			_G.GameTooltip:AddLine(format("Open the Auction House to scan these %d Shopping List items (including reagents).", n), 0.9, 0.9, 0.92, true)
		end
	elseif n <= 0 then
		_G.GameTooltip:AddLine("Quick Refresh Shopping List (0 items)", 0.85, 0.88, 0.92)
		_G.GameTooltip:AddLine("Add items to your Shopping Cart to quick refresh their live AH prices.", 0.82, 0.86, 0.90, true)
	else
		_G.GameTooltip:AddLine(format("Quick Refresh Shopping List (%d items + reagents)", n), 0.35, 0.96, 0.65)
		_G.GameTooltip:AddLine("Click to scan live AH prices for all active Shopping Cart items and reagents.", 0.85, 0.88, 0.92, true)
	end
	_G.GameTooltip:AddDoubleLine(
		"Active Cart / Latest Scan:",
		format("%d %s \194\183 %s", n, n == 1 and "item" or "items", d.ahFullText or d.ahText or "AH Ready"),
		0.72, 0.76, 0.82, 0.92, 0.94, 0.98
	)
	liftTooltip()
	_G.GameTooltip:Show()
end

local function hookOrSet(frame, scriptName, fn)
	if not (frame and fn) then return end
	if type(frame.HookScript) == "function" then
		local ok = pcall(frame.HookScript, frame, scriptName, fn)
		if ok then return end
	end
	if type(frame.SetScript) == "function" then
		frame:SetScript(scriptName, fn)
	end
end

local function makeWindowControl(parent, kind, size, onClick, tooltip)
	local hostAnim = ns._mmHostAnim
	local b = hostAnim.CreateWindowControlButton(parent, kind, onClick, {
		size = size,
		tooltip = false,
	})
	b:SetSize(size, size)
	if tooltip and tooltip ~= "" then
		hookOrSet(b, "OnEnter", function(self)
			if _G.GameTooltip then
				_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
				_G.GameTooltip:AddLine(tooltip, 1, 1, 1)
				liftTooltip()
				_G.GameTooltip:Show()
			end
		end)
		hookOrSet(b, "OnLeave", hideTooltip)
	end
	return b
end

local function createIconToolButton(parent, size, iconPath, skinAssetKey, onClick, tooltipTitle, tooltipDesc)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(size, size)
	btn.plate = makeSurface(btn, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 6, noSpecular = true })
	if btn.plate and btn.plate.SetShown then btn.plate:SetShown(false) end
	local ic = btn:CreateTexture(nil, "ARTWORK", nil, 2)
	ic:SetSize(size - 6, size - 6)
	ic:SetPoint("CENTER", btn, "CENTER", 0, 0)
	if iconPath then ic:SetTexture(iconPath) end
	btn.icon = ic
	btn._iconPath = iconPath
	btn._skinAssetKey = skinAssetKey
	local skinHover = btn:CreateTexture(nil, "HIGHLIGHT", nil, 4)
	skinHover:SetAllPoints(ic)
	if skinHover.SetBlendMode then skinHover:SetBlendMode("ADD") end
	skinHover:SetAlpha(0.24)
	skinHover:Hide()
	btn.skinHover = skinHover
	btn:SetScript("OnClick", onClick)
	btn:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.toolBtn then
			repaint.toolBtn(self)
		end
		if _G.GameTooltip then
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine(tooltipTitle or "", 1, 1, 1)
			if tooltipDesc then
				_G.GameTooltip:AddLine(tooltipDesc, 0.82, 0.86, 0.90, true)
			end
			liftTooltip()
			_G.GameTooltip:Show()
		end
	end)
	btn:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.toolBtn then
			repaint.toolBtn(self)
		end
		hideTooltip()
	end)
	return btn
end

local function createCountBadge(parent, size)
	local badge = CreateFrame("Frame", nil, parent)
	badge:SetSize(size or 16, size or 16)
	if parent.GetFrameLevel and badge.SetFrameLevel then
		badge:SetFrameLevel((parent:GetFrameLevel() or 1) + 4)
	end
	badge:EnableMouse(false)
	local bg = badge:CreateTexture(nil, "BACKGROUND", nil, 2)
	bg:SetAllPoints(badge)
	local cTex = getAsset("circle_fill")
	if cTex then
		bg:SetTexture(cTex)
	else
		bg:SetColorTexture(0.92, 0.28, 0.30, 1)
	end
	badge.bg = bg
	local fs = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetAllPoints(badge)
	fs:SetJustifyH("CENTER")
	fs:SetJustifyV("MIDDLE")
	fs:SetWordWrap(false)
	applyFont(fs, 9, "semibold")
	badge.fs = fs
	badge:Hide()
	return badge
end

local function updateSparkline(sparkHost, points, col, neutralCol)
	if not sparkHost then return end
	local w = (sparkHost.GetWidth and sparkHost:GetWidth()) or 78
	local h = (sparkHost.GetHeight and sparkHost:GetHeight()) or 22
	if w <= 2 then w = 78 end
	if h <= 2 then h = 22 end
	local vals = {}
	for i = 1, #(points or {}) do
		local pt = points[i]
		local v = type(pt) == "table" and safeNum(pt.value, nil) or safeNum(pt, nil)
		if v ~= nil then
			vals[#vals + 1] = v
		end
	end
	local rawCount = #vals
	if rawCount < 2 then
		local base = vals[1] or 0
		vals = { base, base }
	end
	local maxPts = SPARK_SEGMENTS + 1
	if #vals > maxPts then
		local sampled = { vals[1] }
		local nRaw = #vals
		local interior = nRaw - 2
		local buckets = floor((maxPts - 2) / 2)
		for b = 1, buckets do
			local bStart = 2 + floor(((b - 1) * interior) / buckets)
			local bEnd = 1 + floor((b * interior) / buckets)
			if bEnd < bStart then bEnd = bStart end
			if bEnd > nRaw - 1 then bEnd = nRaw - 1 end
			if bStart <= nRaw - 1 then
				local minIdx, maxIdx = bStart, bStart
				local minV, maxV = vals[bStart], vals[bStart]
				for j = bStart + 1, bEnd do
					local vj = vals[j]
					if vj < minV then minV, minIdx = vj, j end
					if vj > maxV then maxV, maxIdx = vj, j end
				end
				if minIdx == maxIdx then
					sampled[#sampled + 1] = vals[minIdx]
				elseif minIdx < maxIdx then
					sampled[#sampled + 1] = minV
					sampled[#sampled + 1] = maxV
				else
					sampled[#sampled + 1] = maxV
					sampled[#sampled + 1] = minV
				end
			end
		end
		sampled[#sampled + 1] = vals[nRaw]
		vals = sampled
	end
	local lo, hi = vals[1], vals[1]
	for i = 2, #vals do
		if vals[i] < lo then lo = vals[i] end
		if vals[i] > hi then hi = vals[i] end
	end
	local span = hi - lo
	local drawCol = (rawCount < 2 or span == 0) and (neutralCol or col) or col
	local padX, padY = 2, 3
	local plotW = max(4, w - padX * 2)
	local plotH = max(4, h - padY * 2)
	local n = #vals
	local segs = sparkHost.segments or {}
	local segCount = min(SPARK_SEGMENTS, n - 1)
	local lastX, lastY = padX, padY + plotH * 0.5
	for i = 1, #segs do
		local seg = segs[i]
		if i <= segCount then
			local x1 = padX + ((i - 1) / segCount) * plotW
			local x2 = padX + (i / segCount) * plotW
			local f1 = (span > 0) and ((vals[i] - lo) / span) or 0.5
			local f2 = (span > 0) and ((vals[i + 1] - lo) / span) or 0.5
			local y1 = padY + f1 * plotH
			local y2 = padY + f2 * plotH
			lastX, lastY = x2, y2
			if seg._isLine and seg.SetStartPoint and seg.SetEndPoint then
				seg:SetStartPoint("BOTTOMLEFT", sparkHost, x1, y1)
				seg:SetEndPoint("BOTTOMLEFT", sparkHost, x2, y2)
				if seg.SetColorTexture then
					seg:SetColorTexture(drawCol[1], drawCol[2], drawCol[3], drawCol[4] or 0.95)
				elseif seg.SetVertexColor then
					seg:SetVertexColor(drawCol[1], drawCol[2], drawCol[3], drawCol[4] or 0.95)
				end
			else
				local dx, dy = x2 - x1, y2 - y1
				local len = sqrt(dx * dx + dy * dy)
				seg:ClearAllPoints()
				if seg.SetRotation then
					seg:SetPoint("CENTER", sparkHost, "BOTTOMLEFT", (x1 + x2) * 0.5, (y1 + y2) * 0.5)
					seg:SetSize(max(1.6, len), 1.6)
					seg:SetRotation(atan2(dy, dx))
				else
					seg:SetPoint("BOTTOMLEFT", sparkHost, "BOTTOMLEFT", x1, min(y1, y2))
					seg:SetSize(max(2, abs(dx)), max(1.6, abs(dy)))
				end
				setTexCol(seg, drawCol, 0.95)
			end
			seg:Show()
		else
			seg:Hide()
		end
	end
	if sparkHost.endDot then
		sparkHost.endDot:ClearAllPoints()
		sparkHost.endDot:SetPoint("CENTER", sparkHost, "BOTTOMLEFT", lastX, lastY)
		setVertCol(sparkHost.endDot, drawCol, 1)
		sparkHost.endDot:Show()
	end
end

---------------------------------------------------------------------------------------------------
-- Shared Unit-Frame Medallion Portrait (Strip & Pill)
---------------------------------------------------------------------------------------------------
local function createUnitMedallion(parent, size)
	local crest = CreateFrame("Frame", nil, parent)
	crest:SetSize(size, size)
	crest:SetPoint("LEFT", parent, "LEFT", -2, 0)
	local lvlHost = state.root or parent
	if lvlHost and lvlHost.GetFrameLevel and crest.SetFrameLevel then
		crest:SetFrameLevel((lvlHost:GetFrameLevel() or 1) + 8)
	end
	if crest.EnableMouse then crest:EnableMouse(true) end
	local cFill = getAsset("circle_fill")

	crest.shadow = crest:CreateTexture(nil, "BACKGROUND", nil, 0)
	crest.shadow:SetSize(size + 4, size + 4)
	crest.shadow:SetPoint("CENTER", crest, "CENTER", 0, -1)
	if cFill then crest.shadow:SetTexture(cFill) end

	crest.outerRim = crest:CreateTexture(nil, "BACKGROUND", nil, 1)
	crest.outerRim:SetSize(size, size)
	crest.outerRim:SetPoint("CENTER", crest, "CENTER", 0, 0)
	if cFill then crest.outerRim:SetTexture(cFill) end

	crest.ring = crest:CreateTexture(nil, "BACKGROUND", nil, 2)
	crest.ring:SetSize(size - 3, size - 3)
	crest.ring:SetPoint("CENTER", crest, "CENTER", 0, 0)
	if cFill then crest.ring:SetTexture(cFill) end

	crest.innerRim = crest:CreateTexture(nil, "ARTWORK", nil, 0)
	crest.innerRim:SetSize(size - 8, size - 8)
	crest.innerRim:SetPoint("CENTER", crest, "CENTER", 0, 0)
	if cFill then crest.innerRim:SetTexture(cFill) end

	crest.icon = crest:CreateTexture(nil, "ARTWORK", nil, 2)
	crest.icon:SetSize(size - 10, size - 10)
	crest.icon:SetPoint("CENTER", crest, "CENTER", 0, 0)
	crest.icon:SetTexture(ns.ADDON_ICON or ns.ADDON_ICON_SMALL or ns.CRATE_ICON)

	if ns.Window and ns.Window.MakeDragHandle and state.panel then
		ns.Window.MakeDragHandle(crest, state.panel, function()
			if state.onMinDragStop then state.onMinDragStop() end
		end)
	end
	crest:SetScript("OnMouseUp", function(_, btn)
		if btn == "RightButton" then toggleStyleRightClick() end
	end)
	return crest
end

---------------------------------------------------------------------------------------------------
-- Concept 3 Builder: Slim 3-Zone Telemetry Strip (792x46px)
---------------------------------------------------------------------------------------------------
local function buildStripView(root)
	local s = CreateFrame("Frame", nil, root)
	s:SetAllPoints(root)
	s:Hide()

	local cFill = getAsset("circle_fill")

	-- Unit-frame circular medallion portrait (56x56 overhanging left edge of 46px strip)
	s.crest = createUnitMedallion(s, 56)

	-- Zone 1: Wealth + 24h Delta + Inline Sparkline (60..310 -> 250px)
	local wealthBox = CreateFrame("Button", nil, s)
	wealthBox:SetSize(250, 34)
	wealthBox:SetPoint("LEFT", s, "LEFT", 60, 0)
	wealthBox.plate = makeSurface(wealthBox, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 8, noSpecular = true })
	wealthBox:RegisterForClicks("RightButtonUp")
	wealthBox:SetScript("OnClick", function(_, btn)
		if btn == "RightButton" then toggleStyleRightClick() end
	end)
	wealthBox:SetScript("OnEnter", function(self) showWealthTooltip(self) end)
	wealthBox:SetScript("OnLeave", hideTooltip)
	if ns.Window and ns.Window.MakeDragHandle and state.panel then
		ns.Window.MakeDragHandle(wealthBox, state.panel, function()
			if state.onMinDragStop then state.onMinDragStop() end
		end)
	end
	s.wealthBox = wealthBox

	local wealthFs = wealthBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	wealthFs:SetPoint("TOPLEFT", wealthBox, "TOPLEFT", 8, -4)
	wealthFs:SetWidth(144)
	wealthFs:SetJustifyH("LEFT")
	wealthFs:SetWordWrap(false)
	if wealthFs.SetNonSpaceWrap then wealthFs:SetNonSpaceWrap(false) end
	if wealthFs.SetMaxLines then wealthFs:SetMaxLines(1) end
	applyFont(wealthFs, 12, "semibold")
	s.wealthFs = wealthFs

	local deltaFs = wealthBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	deltaFs:SetPoint("BOTTOMLEFT", wealthBox, "BOTTOMLEFT", 8, 4)
	deltaFs:SetWidth(144)
	deltaFs:SetJustifyH("LEFT")
	deltaFs:SetWordWrap(false)
	if deltaFs.SetNonSpaceWrap then deltaFs:SetNonSpaceWrap(false) end
	if deltaFs.SetMaxLines then deltaFs:SetMaxLines(1) end
	applyFont(deltaFs, 10, "semibold")
	s.deltaFs = deltaFs

	local sparkTag = wealthBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sparkTag:SetPoint("TOPLEFT", wealthBox, "TOPLEFT", 154, -4)
	sparkTag:SetWidth(22)
	sparkTag:SetJustifyH("LEFT")
	sparkTag:SetWordWrap(false)
	applyFont(sparkTag, 8, "semibold")
	sparkTag:SetText("24H")
	s.sparkTag = sparkTag

	local sparkHost = CreateFrame("Frame", nil, wealthBox)
	sparkHost:SetSize(66, 24)
	sparkHost:SetPoint("RIGHT", wealthBox, "RIGHT", -6, 0)
	sparkHost:EnableMouse(false)
	sparkHost.segments = {}
	for i = 1, SPARK_SEGMENTS do
		local seg
		if type(sparkHost.CreateLine) == "function" then
			seg = sparkHost:CreateLine(nil, "ARTWORK")
			seg._isLine = true
			if seg.SetThickness then seg:SetThickness(1.6) end
		else
			seg = sparkHost:CreateTexture(nil, "ARTWORK")
			seg._isLine = false
		end
		seg:Hide()
		sparkHost.segments[i] = seg
	end
	local endDot = sparkHost:CreateTexture(nil, "OVERLAY", nil, 3)
	endDot:SetSize(4, 4)
	if cFill then endDot:SetTexture(cFill) else endDot:SetColorTexture(0.3, 0.9, 0.5, 1) end
	endDot:Hide()
	sparkHost.endDot = endDot
	s.sparkHost = sparkHost

	-- Divider 1 (x = 315)
	local div1 = s:CreateTexture(nil, "ARTWORK", nil, 2)
	div1:SetSize(1, 26)
	div1:SetPoint("LEFT", s, "LEFT", 315, 0)
	s.div1 = div1

	-- Zone 2: Tools & Cart (322..558 -> 236px)
	s.deBtn = createIconToolButton(s, 30, getAsset("icon_flask"), "de_btn", triggerDisenchant,
		"Disenchant Helper", "Select bag gear and keep clicking DISENCHANT without navigating menus.")
	s.deBtn:SetPoint("LEFT", s, "LEFT", 322, 0)

	s.buyerBtn = createIconToolButton(s, 30, getAsset("icon_send"), "send_btn", triggerSendToBuyer,
		"Buy Shopping List on AH", "Send Shopping List to the built-in AH Buyer.")
	s.buyerBtn:SetPoint("LEFT", s, "LEFT", 358, 0)

	s.taskBtn = createIconToolButton(s, 30, getAsset("icon_doc"), "task_btn", triggerMailTasks,
		"Crafting Task List", "Open Crafting Task List and order workflow.")
	s.taskBtn:SetPoint("LEFT", s, "LEFT", 394, 0)
	s.taskBadge = createCountBadge(s.taskBtn, 15)
	s.taskBadge:SetPoint("TOPRIGHT", s.taskBtn, "TOPRIGHT", 2, 2)

	-- Cart Pill (130x28 at 427..557)
	local cartBtn = CreateFrame("Button", nil, s)
	cartBtn:SetSize(130, 28)
	cartBtn:SetPoint("LEFT", s, "LEFT", 427, 0)
	cartBtn.plate = makeSurface(cartBtn, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 8, noSpecular = true })
	cartBtn.icon = cartBtn:CreateTexture(nil, "ARTWORK", nil, 2)
	cartBtn.icon:SetSize(13, 13)
	cartBtn.icon:SetPoint("LEFT", cartBtn, "LEFT", 7, 0)
	local bTex = getAsset("icon_basket")
	if bTex then cartBtn.icon:SetTexture(bTex) end
	cartBtn._iconPath = bTex

	local cntPill = CreateFrame("Frame", nil, cartBtn)
	cntPill:SetSize(18, 16)
	cntPill:SetPoint("LEFT", cartBtn.icon, "RIGHT", 5, 0)
	cntPill:EnableMouse(false)
	cntPill.plate = makeSurface(cntPill, "glass_r8", "pillBuyBg", false, { cornerSize = 4, noSpecular = true })
	cntPill.fs = cntPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cntPill.fs:SetAllPoints(cntPill)
	cntPill.fs:SetJustifyH("CENTER")
	cntPill.fs:SetWordWrap(false)
	applyFont(cntPill.fs, 10, "semibold")
	cartBtn.cntPill = cntPill

	cartBtn.costFs = cartBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cartBtn.costFs:SetPoint("LEFT", cntPill, "RIGHT", 4, 0)
	cartBtn.costFs:SetPoint("RIGHT", cartBtn, "RIGHT", -6, 0)
	cartBtn.costFs:SetJustifyH("LEFT")
	cartBtn.costFs:SetWordWrap(false)
	applyFont(cartBtn.costFs, 10, "semibold")
	cartBtn:SetScript("OnClick", triggerToggleCart)
	cartBtn:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.cartBtn then repaint.cartBtn(self, true) end
		if _G.GameTooltip then
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Shopping Cart", 1, 1, 1)
			_G.GameTooltip:AddDoubleLine("Items:", tostring(d.cartCount or 0), 0.82, 0.86, 0.90, 1, 1, 1)
			_G.GameTooltip:AddDoubleLine("Est. Spend:", formatMoney(d.cartSpend or 0, false, "mm_merchant"), 0.82, 0.86, 0.90, 1, 0.86, 0.45)
			_G.GameTooltip:AddLine("Click to toggle Shopping Cart", 0.65, 0.85, 1)
			liftTooltip()
			_G.GameTooltip:Show()
		end
	end)
	cartBtn:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.cartBtn then repaint.cartBtn(self, true) end
		hideTooltip()
	end)
	s.cartBtn = cartBtn

	-- Divider 2 (x = 562)
	local div2 = s:CreateTexture(nil, "ARTWORK", nil, 2)
	div2:SetSize(1, 26)
	div2:SetPoint("LEFT", s, "LEFT", 562, 0)
	s.div2 = div2

	-- Zone 3: AH Status + Quick Refresh + Window Controls (568..781 -> 11px right padding to 792)
	local ahBox = CreateFrame("Button", nil, s)
	ahBox:SetSize(100, 28)
	ahBox:SetPoint("LEFT", s, "LEFT", 568, 0)
	if ahBox.EnableMouse then ahBox:EnableMouse(true) end
	if ahBox.RegisterForClicks then ahBox:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	ahBox:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.ahBox then repaint.ahBox(s.ahBox, s.refreshBtn) end
		showAHStatusTooltip(self)
	end)
	ahBox:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.ahBox then repaint.ahBox(s.ahBox, s.refreshBtn) end
		hideTooltip()
	end)
	ahBox:SetScript("OnClick", function(_, button)
		if isDraggingPanel() then return end
		if button == "LeftButton" then
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			if isShiftDown() or (d and d.staleForReload and not d.ahScanning) then
				if type(ns.TrySafeReload) == "function" then ns.TrySafeReload() end
			end
		elseif button == "RightButton" then
			toggleStyleRightClick()
		end
	end)
	ahBox.plate = makeSurface(ahBox, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 8, noSpecular = true })
	ahBox.reloadGrad = ahBox:CreateTexture(nil, "BACKGROUND", nil, 2)
	ahBox.reloadGrad:SetPoint("TOPLEFT", ahBox, "TOPLEFT", 2, -2)
	ahBox.reloadGrad:SetPoint("BOTTOMRIGHT", ahBox, "BOTTOMRIGHT", -2, 2)
	ahBox.reloadGrad:Hide()
	ahBox.dot = ahBox:CreateTexture(nil, "ARTWORK", nil, 2)
	ahBox.dot:SetSize(6, 6)
	ahBox.dot:SetPoint("LEFT", ahBox, "LEFT", 7, 0)
	if cFill then ahBox.dot:SetTexture(cFill) end
	ahBox.fs = ahBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ahBox.fs:SetPoint("LEFT", ahBox.dot, "RIGHT", 4, 0)
	ahBox.fs:SetPoint("RIGHT", ahBox, "RIGHT", -27, 0)
	ahBox.fs:SetJustifyH("LEFT")
	ahBox.fs:SetWordWrap(false)
	applyFont(ahBox.fs, 10, "semibold")
	s.ahBox = ahBox

	local refBtn = CreateFrame("Button", nil, ahBox)
	refBtn:SetSize(22, 22)
	refBtn:SetPoint("RIGHT", ahBox, "RIGHT", -3, 0)
	refBtn.plate = makeSurface(refBtn, "glass_r8", "cardBg", "border", { cornerSize = 6, noSpecular = true })
	refBtn.icon = refBtn:CreateTexture(nil, "ARTWORK", nil, 3)
	refBtn.icon:SetSize(13, 13)
	refBtn.icon:SetPoint("CENTER", refBtn, "CENTER", 0, 0)
	local rTex = getAsset("icon_refresh")
	if rTex then refBtn.icon:SetTexture(rTex) end
	refBtn:SetScript("OnClick", triggerAHRefresh)
	refBtn:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.ahBox then repaint.ahBox(s.ahBox, s.refreshBtn) end
		if _G.GameTooltip then
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Refresh Auction House", 1, 1, 1)
			_G.GameTooltip:AddLine(d.ahFullText or "AH Ready", 0.85, 0.88, 0.92)
			if d.staleForReload and not d.ahScanning then
				_G.GameTooltip:AddLine("Fresh snapshot ready (" .. tostring(d.snapAgeMin or "65+") .. "m old)", 0.35, 0.76, 1.0)
				if not d.ahOpen then
					_G.GameTooltip:AddLine("Left-click to reload UI and load fresh data (out of combat), or run /mm reload.", 0.82, 0.92, 1.0, true)
				end
			end
			_G.GameTooltip:AddLine(d.ahScanning and "Click to stop scan." or (d.staleForReload and d.ahOpen and "Click icon to scan live AH." or "Click to refresh AH prices."), 0.65, 0.85, 1)
			liftTooltip()
			_G.GameTooltip:Show()
		end
	end)
	refBtn:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.ahBox then repaint.ahBox(s.ahBox, s.refreshBtn) end
		hideTooltip()
	end)
	s.refreshBtn = refBtn

	s.pinBtn = createPinControlButton(s, 24)
	s.pinBtn:ClearAllPoints()
	s.pinBtn:SetPoint("LEFT", s, "LEFT", 673, 0)

	s.opacityBtn = makeWindowControl(s, "opacity", 24, function(self) triggerOpacity(self) end, "Window Opacity")
	s.opacityBtn:ClearAllPoints()
	s.opacityBtn:SetPoint("LEFT", s, "LEFT", 701, 0)

	s.restoreBtn = makeWindowControl(s, "maximize", 24, triggerRestore, "Restore Full Window")
	s.restoreBtn:ClearAllPoints()
	s.restoreBtn:SetPoint("LEFT", s, "LEFT", 729, 0)

	s.closeBtn = makeWindowControl(s, "close", 24, triggerClose, "Close")
	s.closeBtn:ClearAllPoints()
	s.closeBtn:SetPoint("LEFT", s, "LEFT", 757, 0)

	return s
end

---------------------------------------------------------------------------------------------------
-- Concept 5 Builder: Minimal Ticker Pill (512x48px) + Pop-Down Tool Drawer (512x206px)
---------------------------------------------------------------------------------------------------
local function buildDrawerActionBtn(parent, w, h, iconPath, skinAssetKey, label, hasBadge, onClick, tooltipFn, accentKey)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(w, h)
	btn.plate = makeSurface(btn, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 8, noSpecular = true })
	btn.icon = btn:CreateTexture(nil, "ARTWORK", nil, 2)
	btn.icon:SetSize(14, 14)
	btn.icon:SetPoint("LEFT", btn, "LEFT", 10, 0)
	if iconPath then btn.icon:SetTexture(iconPath) end
	btn._iconPath = iconPath
	btn._skinAssetKey = skinAssetKey
	btn._accentKey = accentKey
	btn.fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	btn.fs:SetPoint("LEFT", btn.icon, "RIGHT", 8, 0)
	btn.fs:SetPoint("RIGHT", btn, "RIGHT", hasBadge and -40 or -18, 0)
	btn.fs:SetJustifyH("LEFT")
	btn.fs:SetWordWrap(false)
	applyFont(btn.fs, 11, "semibold")
	btn.fs:SetText(label or "")
	if hasBadge then
		btn.badge = createCountBadge(btn, 16)
		btn.badge:SetPoint("RIGHT", btn, "RIGHT", -20, 0)
	end
	btn.arrowFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	btn.arrowFs:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
	applyFont(btn.arrowFs, 10, "semibold")
	btn.arrowFs:SetText(">")
	btn:SetScript("OnClick", onClick)
	btn:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.drawerActionBtn then repaint.drawerActionBtn(self) end
		if type(tooltipFn) == "function" then
			tooltipFn(self)
		end
	end)
	btn:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.drawerActionBtn then repaint.drawerActionBtn(self) end
		hideTooltip()
	end)
	return btn
end

local function buildPillDrawer()
	local drawer = CreateFrame("Frame", nil, _G.UIParent)
	drawer:SetSize(DRAWER_W, DRAWER_H)
	if drawer.SetFrameStrata then drawer:SetFrameStrata("FULLSCREEN_DIALOG") end
	if drawer.SetFrameLevel then drawer:SetFrameLevel(60) end
	if drawer.SetClampedToScreen then drawer:SetClampedToScreen(true) end
	if drawer.EnableMouse then drawer:EnableMouse(true) end
	drawer:Hide()

	drawer.plate = makeSurface(drawer, "glass_r12", "winBg", "frameBorder", { cornerSize = 12, noSpecular = true })

	drawer:SetScript("OnKeyDown", function(self, key)
		if isSecret(key) or type(key) ~= "string" then return end
		if not inCombat() and type(self.SetPropagateKeyboardInput) == "function" then
			pcall(self.SetPropagateKeyboardInput, self, key ~= "ESCAPE")
		end
		if key == "ESCAPE" then
			MinimizedBar.CloseDrawer(true)
		end
	end)

	-- Top Telemetry Card (3 columns: TOTAL WEALTH | 24H GAIN | TODAY'S PROFIT)
	local telCard = CreateFrame("Frame", nil, drawer)
	telCard:SetSize(488, 54)
	telCard:SetPoint("TOPLEFT", drawer, "TOPLEFT", 12, -12)
	telCard.plate = makeSurface(telCard, "glass_r10", "cardAltBg", "frameBorder", { cornerSize = 10, noSpecular = true })
	drawer.telCard = telCard

	local colDefs = {
		{ key = "wealth", title = "TOTAL WEALTH" },
		{ key = "gain24h", title = "24H GAIN" },
		{ key = "sessionPnL", title = "TODAY'S PROFIT" },
	}
	drawer.metrics = {}
	for i, cd in ipairs(colDefs) do
		local x0 = (i - 1) * 162
		if i > 1 then
			local sep = telCard:CreateTexture(nil, "ARTWORK", nil, 2)
			sep:SetSize(1, 34)
			sep:SetPoint("LEFT", telCard, "LEFT", x0, 0)
			drawer.metrics["sep" .. i] = sep
		end
		local lbl = telCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lbl:SetPoint("TOPLEFT", telCard, "TOPLEFT", x0 + 12, -10)
		lbl:SetWidth(140)
		lbl:SetJustifyH("LEFT")
		lbl:SetWordWrap(false)
		applyFont(lbl, 9, "semibold")
		lbl:SetText(cd.title)

		local val = telCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		val:SetPoint("BOTTOMLEFT", telCard, "BOTTOMLEFT", x0 + 12, 10)
		val:SetWidth(142)
		val:SetJustifyH("LEFT")
		val:SetWordWrap(false)
		if val.SetNonSpaceWrap then val:SetNonSpaceWrap(false) end
		if val.SetMaxLines then val:SetMaxLines(1) end
		applyFont(val, 12, "semibold")
		val:SetText("--")
		drawer.metrics[cd.key] = { labelFs = lbl, valueFs = val }
	end

	-- Section Header
	local secLbl = drawer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	secLbl:SetPoint("TOPLEFT", drawer, "TOPLEFT", 14, -74)
	applyFont(secLbl, 9, "semibold")
	secLbl:SetText("QUICK-LAUNCH TOOLS")
	drawer.secLbl = secLbl

	local secHint = drawer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	secHint:SetPoint("TOPRIGHT", drawer, "TOPRIGHT", -14, -74)
	applyFont(secHint, 9, "regular")
	secHint:SetText("1-click actions")
	drawer.secHint = secHint

	-- 2x2 Action Grid (239x30 buttons: 12..251 + 10px gap + 261..500 + 12px right pad = 512)
	local gridW, gridH = 239, 30
	drawer.deBtn = buildDrawerActionBtn(drawer, gridW, gridH, getAsset("icon_flask"), "de_btn",
		"Disenchant Helper", false, triggerDisenchant, function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Disenchant Helper", 1, 1, 1)
			_G.GameTooltip:AddLine("Select bag gear and keep clicking DISENCHANT without navigating menus.", 0.85, 0.85, 0.88, true)
			_G.GameTooltip:AddLine("Click to toggle Disenchant Helper", 0.78, 0.62, 1)
			liftTooltip()
			_G.GameTooltip:Show()
		end, "accentPurple")
	drawer.deBtn:SetPoint("TOPLEFT", drawer, "TOPLEFT", 12, -92)

	drawer.buyerBtn = buildDrawerActionBtn(drawer, gridW, gridH, getAsset("icon_send"), "send_btn",
		"Buy Shopping List", false, triggerSendToBuyer, function(self)
			if not _G.GameTooltip then return end
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			local cnt = d.cartCount or 0
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Buy Shopping List on AH", 1, 1, 1)
			if cnt > 0 then
				_G.GameTooltip:AddLine(format("%d item%s ready in Shopping List", cnt, cnt == 1 and "" or "s"), 0.85, 0.85, 0.88)
			else
				_G.GameTooltip:AddLine("Queue crafts, crates, or writs to buy reagents on the AH.", 0.85, 0.85, 0.88, true)
			end
			liftTooltip()
			_G.GameTooltip:Show()
		end, "accentGreen")
	drawer.buyerBtn:SetPoint("TOPLEFT", drawer, "TOPLEFT", 261, -92)

	drawer.taskBtn = buildDrawerActionBtn(drawer, gridW, gridH, getAsset("icon_doc"), "task_btn",
		"Crafting Task List", true, triggerMailTasks, function(self)
			if not _G.GameTooltip then return end
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			local cnt = d.taskCount or 0
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Crafting Task List", 1, 1, 1)
			if cnt > 0 then
				_G.GameTooltip:AddLine(format("%d pending craft task%s", cnt, cnt == 1 and "" or "s"), 0.97, 0.84, 0.49)
			else
				_G.GameTooltip:AddLine("No pending craft tasks queued.", 0.85, 0.85, 0.88)
			end
			_G.GameTooltip:AddLine("Click to open Crafting Task List", 0.65, 0.85, 1)
			liftTooltip()
			_G.GameTooltip:Show()
		end, "gold")
	drawer.taskBtn:SetPoint("TOPLEFT", drawer, "TOPLEFT", 12, -128)

	drawer.sniperBtn = buildDrawerActionBtn(drawer, gridW, gridH, getAsset("icon_bolt"), nil,
		"Gap Sniper", false, triggerGapSniper, function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Gap Sniper (opens main window)", 1, 1, 1)
			_G.GameTooltip:AddLine("Restores the full MerchantMaster window and opens Gap Sniper.", 0.85, 0.85, 0.88, true)
			liftTooltip()
			_G.GameTooltip:Show()
		end, "accentBlue")
	drawer.sniperBtn:SetPoint("TOPLEFT", drawer, "TOPLEFT", 261, -128)

	-- Full-Width Bottom CTA: Quick Refresh Shopping List (488x30)
	local qrBtn = CreateFrame("Button", nil, drawer)
	qrBtn:SetSize(488, 30)
	qrBtn:SetPoint("TOPLEFT", drawer, "TOPLEFT", 12, -166)
	qrBtn.plate = makeSurface(qrBtn, "glass_r8", "pillBuyBg", "pillBuyBorder", { cornerSize = 8, noSpecular = true })
	qrBtn.icon = qrBtn:CreateTexture(nil, "ARTWORK", nil, 2)
	qrBtn.icon:SetSize(14, 14)
	qrBtn.icon:SetPoint("LEFT", qrBtn, "LEFT", 10, 0)
	local bTex = getAsset("icon_basket")
	if bTex then qrBtn.icon:SetTexture(bTex) end
	qrBtn._iconPath = bTex

	qrBtn.refIcon = qrBtn:CreateTexture(nil, "ARTWORK", nil, 2)
	qrBtn.refIcon:SetSize(13, 13)
	qrBtn.refIcon:SetPoint("RIGHT", qrBtn, "RIGHT", -10, 0)
	local rTex = getAsset("icon_refresh")
	if rTex then qrBtn.refIcon:SetTexture(rTex) end

	qrBtn.metaFs = qrBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	qrBtn.metaFs:SetPoint("RIGHT", qrBtn.refIcon, "LEFT", -6, 0)
	qrBtn.metaFs:SetWidth(160)
	qrBtn.metaFs:SetJustifyH("RIGHT")
	qrBtn.metaFs:SetWordWrap(false)
	applyFont(qrBtn.metaFs, 10, "regular")
	qrBtn.metaFs:SetText("0 items \194\183 AH --")

	qrBtn.fs = qrBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	qrBtn.fs:SetPoint("LEFT", qrBtn.icon, "RIGHT", 8, 0)
	qrBtn.fs:SetPoint("RIGHT", qrBtn.metaFs, "LEFT", -8, 0)
	qrBtn.fs:SetJustifyH("LEFT")
	qrBtn.fs:SetWordWrap(false)
	applyFont(qrBtn.fs, 11, "semibold")
	qrBtn.fs:SetText("Quick Refresh Shopping List")

	qrBtn:SetScript("OnClick", triggerCartQuickRefresh)
	qrBtn:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.drawerQRBtn then repaint.drawerQRBtn(drawer) end
		showDrawerCartQRTooltip(self)
	end)
	qrBtn:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.drawerQRBtn then repaint.drawerQRBtn(drawer) end
		hideTooltip()
	end)
	drawer.quickRefreshCartBtn = qrBtn

	return drawer
end

local function buildPillView(root)
	local p = CreateFrame("Frame", nil, root)
	p:SetAllPoints(root)
	p:Hide()

	local cFill = getAsset("circle_fill")

	-- Unit-frame circular medallion portrait (58x58 overhanging left edge of 48px pill)
	p.crest = createUnitMedallion(p, 58)

	-- Wealth Ticker Block (LEFT 60..154 -> 94px)
	local wealthHit = CreateFrame("Button", nil, p)
	wealthHit:SetSize(94, 36)
	wealthHit:SetPoint("LEFT", p, "LEFT", 60, 0)
	wealthHit:RegisterForClicks("RightButtonUp")
	wealthHit:SetScript("OnClick", function(_, btn)
		if btn == "RightButton" then toggleStyleRightClick() end
	end)
	wealthHit:SetScript("OnEnter", function(self) showWealthTooltip(self) end)
	wealthHit:SetScript("OnLeave", hideTooltip)
	if ns.Window and ns.Window.MakeDragHandle and state.panel then
		ns.Window.MakeDragHandle(wealthHit, state.panel, function()
			if state.onMinDragStop then state.onMinDragStop() end
		end)
	end
	p.wealthHit = wealthHit

	local wealthFs = wealthHit:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	wealthFs:SetPoint("TOPLEFT", wealthHit, "TOPLEFT", 0, -4)
	wealthFs:SetWidth(94)
	wealthFs:SetJustifyH("LEFT")
	wealthFs:SetWordWrap(false)
	if wealthFs.SetNonSpaceWrap then wealthFs:SetNonSpaceWrap(false) end
	if wealthFs.SetMaxLines then wealthFs:SetMaxLines(1) end
	applyFont(wealthFs, 11, "semibold")
	p.wealthFs = wealthFs

	local pctFs = wealthHit:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	pctFs:SetPoint("BOTTOMLEFT", wealthHit, "BOTTOMLEFT", 0, 4)
	pctFs:SetWidth(94)
	pctFs:SetJustifyH("LEFT")
	pctFs:SetWordWrap(false)
	if pctFs.SetNonSpaceWrap then pctFs:SetNonSpaceWrap(false) end
	if pctFs.SetMaxLines then pctFs:SetMaxLines(1) end
	applyFont(pctFs, 10, "semibold")
	p.pctFs = pctFs

	-- Divider (LEFT 157)
	local div1 = p:CreateTexture(nil, "ARTWORK", nil, 2)
	div1:SetSize(1, 26)
	div1:SetPoint("LEFT", p, "LEFT", 157, 0)
	p.div1 = div1

	-- Compact Cart Badge (54x28 at LEFT 161..215)
	local cartBtn = CreateFrame("Button", nil, p)
	cartBtn:SetSize(54, 28)
	cartBtn:SetPoint("LEFT", p, "LEFT", 161, 0)
	cartBtn.plate = makeSurface(cartBtn, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 8, noSpecular = true })
	cartBtn.icon = cartBtn:CreateTexture(nil, "ARTWORK", nil, 2)
	cartBtn.icon:SetSize(12, 12)
	cartBtn.icon:SetPoint("LEFT", cartBtn, "LEFT", 6, 0)
	local bTex = getAsset("icon_basket")
	if bTex then cartBtn.icon:SetTexture(bTex) end
	cartBtn._iconPath = bTex
	local cntPill = CreateFrame("Frame", nil, cartBtn)
	cntPill:SetSize(18, 16)
	cntPill:SetPoint("RIGHT", cartBtn, "RIGHT", -5, 0)
	cntPill:EnableMouse(false)
	cntPill.plate = makeSurface(cntPill, "glass_r8", "pillBuyBg", false, { cornerSize = 4, noSpecular = true })
	cntPill.fs = cntPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cntPill.fs:SetAllPoints(cntPill)
	cntPill.fs:SetJustifyH("CENTER")
	cntPill.fs:SetWordWrap(false)
	applyFont(cntPill.fs, 9, "semibold")
	cartBtn.cntPill = cntPill
	cartBtn:SetScript("OnClick", triggerToggleCart)
	cartBtn:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.cartBtn then repaint.cartBtn(self, false) end
		if _G.GameTooltip then
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Shopping Cart", 1, 1, 1)
			_G.GameTooltip:AddDoubleLine("Items:", tostring(d.cartCount or 0), 0.82, 0.86, 0.90, 1, 1, 1)
			_G.GameTooltip:AddDoubleLine("Est. Spend:", formatMoney(d.cartSpend or 0, false, "mm_merchant"), 0.82, 0.86, 0.90, 1, 0.86, 0.45)
			liftTooltip()
			_G.GameTooltip:Show()
		end
	end)
	cartBtn:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.cartBtn then repaint.cartBtn(self, false) end
		hideTooltip()
	end)
	p.cartBtn = cartBtn

	-- AH Status + Refresh Pill (96x28 at LEFT 218..314)
	local ahBox = CreateFrame("Button", nil, p)
	ahBox:SetSize(96, 28)
	ahBox:SetPoint("LEFT", p, "LEFT", 218, 0)
	if ahBox.EnableMouse then ahBox:EnableMouse(true) end
	if ahBox.RegisterForClicks then ahBox:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	ahBox:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.ahBox then repaint.ahBox(p.ahBox, p.refreshBtn) end
		showAHStatusTooltip(self)
	end)
	ahBox:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.ahBox then repaint.ahBox(p.ahBox, p.refreshBtn) end
		hideTooltip()
	end)
	ahBox:SetScript("OnClick", function(_, button)
		if isDraggingPanel() then return end
		if button == "LeftButton" then
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			if isShiftDown() or (d and d.staleForReload and not d.ahScanning) then
				if type(ns.TrySafeReload) == "function" then ns.TrySafeReload() end
			end
		elseif button == "RightButton" then
			toggleStyleRightClick()
		end
	end)
	ahBox.plate = makeSurface(ahBox, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 8, noSpecular = true })
	ahBox.reloadGrad = ahBox:CreateTexture(nil, "BACKGROUND", nil, 2)
	ahBox.reloadGrad:SetPoint("TOPLEFT", ahBox, "TOPLEFT", 2, -2)
	ahBox.reloadGrad:SetPoint("BOTTOMRIGHT", ahBox, "BOTTOMRIGHT", -2, 2)
	ahBox.reloadGrad:Hide()
	ahBox.dot = ahBox:CreateTexture(nil, "ARTWORK", nil, 2)
	ahBox.dot:SetSize(5, 5)
	ahBox.dot:SetPoint("LEFT", ahBox, "LEFT", 6, 0)
	if cFill then ahBox.dot:SetTexture(cFill) end
	ahBox.fs = ahBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ahBox.fs:SetPoint("LEFT", ahBox.dot, "RIGHT", 4, 0)
	ahBox.fs:SetPoint("RIGHT", ahBox, "RIGHT", -25, 0)
	ahBox.fs:SetJustifyH("LEFT")
	ahBox.fs:SetWordWrap(false)
	applyFont(ahBox.fs, 9, "semibold")
	p.ahBox = ahBox

	local refBtn = CreateFrame("Button", nil, ahBox)
	refBtn:SetSize(20, 20)
	refBtn:SetPoint("RIGHT", ahBox, "RIGHT", -3, 0)
	refBtn.plate = makeSurface(refBtn, "glass_r8", "cardBg", "border", { cornerSize = 6, noSpecular = true })
	refBtn.icon = refBtn:CreateTexture(nil, "ARTWORK", nil, 3)
	refBtn.icon:SetSize(12, 12)
	refBtn.icon:SetPoint("CENTER", refBtn, "CENTER", 0, 0)
	local rTex = getAsset("icon_refresh")
	if rTex then refBtn.icon:SetTexture(rTex) end
	refBtn:SetScript("OnClick", triggerAHRefresh)
	refBtn:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.ahBox then repaint.ahBox(p.ahBox, p.refreshBtn) end
		if _G.GameTooltip then
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Refresh Auction House", 1, 1, 1)
			_G.GameTooltip:AddLine(d.ahFullText or "AH Ready", 0.85, 0.88, 0.92)
			if d.staleForReload and not d.ahScanning then
				_G.GameTooltip:AddLine("Fresh snapshot ready (" .. tostring(d.snapAgeMin or "65+") .. "m old)", 0.35, 0.76, 1.0)
				if not d.ahOpen then
					_G.GameTooltip:AddLine("Left-click to reload UI and load fresh data (out of combat), or run /mm reload.", 0.82, 0.92, 1.0, true)
				end
			end
			_G.GameTooltip:AddLine(d.ahScanning and "Click to stop scan." or (d.staleForReload and d.ahOpen and "Click icon to scan live AH." or "Click to refresh AH prices."), 0.65, 0.85, 1)
			liftTooltip()
			_G.GameTooltip:Show()
		end
	end)
	refBtn:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.ahBox then repaint.ahBox(p.ahBox, p.refreshBtn) end
		hideTooltip()
	end)
	p.refreshBtn = refBtn

	-- Tools [N] Toggle Button (82x28 at LEFT 317..399)
	local toolsBtn = CreateFrame("Button", nil, p)
	toolsBtn:SetSize(82, 28)
	toolsBtn:SetPoint("LEFT", p, "LEFT", 317, 0)
	toolsBtn.plate = makeSurface(toolsBtn, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 8, noSpecular = true })
	toolsBtn.fs = toolsBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	toolsBtn.fs:SetPoint("LEFT", toolsBtn, "LEFT", 6, 0)
	toolsBtn.fs:SetJustifyH("LEFT")
	toolsBtn.fs:SetWordWrap(false)
	applyFont(toolsBtn.fs, 10, "semibold")
	toolsBtn.fs:SetText("Tools")
	toolsBtn.badge = createCountBadge(toolsBtn, 15)
	toolsBtn.badge:SetPoint("LEFT", toolsBtn.fs, "RIGHT", 3, 0)
	toolsBtn.chevron = toolsBtn:CreateTexture(nil, "ARTWORK", nil, 3)
	toolsBtn.chevron:SetSize(10, 10)
	toolsBtn.chevron:SetPoint("RIGHT", toolsBtn, "RIGHT", -4, 0)
	local chTex = getAsset("icon_chevron_down")
	if chTex then toolsBtn.chevron:SetTexture(chTex) end
	toolsBtn:SetScript("OnClick", function()
		MinimizedBar.ToggleDrawer()
	end)
	toolsBtn:SetScript("OnEnter", function(self)
		self._hovered = true
		if not isDraggingPanel() and repaint.toolsBtn then repaint.toolsBtn(self) end
		if _G.GameTooltip then
			local d = state.lastTelemetry or MinimizedBar.CollectTelemetry()
			local tc = d.taskCount or 0
			_G.GameTooltip:SetOwner(self, smartTooltipAnchor(self))
			_G.GameTooltip:AddLine("Tools & Telemetry Drawer", 1, 1, 1)
			_G.GameTooltip:AddLine("Click to expand 24h Gain, Today's Profit, and 1-click trade helpers.", 0.82, 0.86, 0.90, true)
			if tc > 0 then
				_G.GameTooltip:AddLine(format("Badge (%d): %d pending Crafting Task%s queued.", tc, tc, tc == 1 and "" or "s"), 0.97, 0.84, 0.49, true)
			else
				_G.GameTooltip:AddLine("Badge shows pending Crafting Tasks when orders are queued.", 0.72, 0.76, 0.82, true)
			end
			liftTooltip()
			_G.GameTooltip:Show()
		end
	end)
	toolsBtn:SetScript("OnLeave", function(self)
		self._hovered = false
		if not isDraggingPanel() and repaint.toolsBtn then repaint.toolsBtn(self) end
		hideTooltip()
	end)
	p.toolsBtn = toolsBtn

	-- Window Controls (22x22 at 404, 429, 454, 479 -> ends at 501 -> 11px right padding to 512)
	p.pinBtn = createPinControlButton(p, 22)
	p.pinBtn:ClearAllPoints()
	p.pinBtn:SetPoint("LEFT", p, "LEFT", 404, 0)

	p.opacityBtn = makeWindowControl(p, "opacity", 22, function(self) triggerOpacity(self) end, "Window Opacity")
	p.opacityBtn:ClearAllPoints()
	p.opacityBtn:SetPoint("LEFT", p, "LEFT", 429, 0)

	p.restoreBtn = makeWindowControl(p, "maximize", 22, triggerRestore, "Restore Full Window")
	p.restoreBtn:ClearAllPoints()
	p.restoreBtn:SetPoint("LEFT", p, "LEFT", 454, 0)

	p.closeBtn = makeWindowControl(p, "close", 22, triggerClose, "Close")
	p.closeBtn:ClearAllPoints()
	p.closeBtn:SetPoint("LEFT", p, "LEFT", 479, 0)

	return p
end

---------------------------------------------------------------------------------------------------
-- Drawer Positioning & Dismissal (GLOBAL_MOUSE_DOWN + Esc + Auto-Flip)
---------------------------------------------------------------------------------------------------
local function positionDrawer()
	local drawer = state.drawer
	local panel = state.panel
	if not (drawer and panel) then return end
	local bottom = (panel.GetBottom and safeNum(panel:GetBottom(), nil)) or nil
	local scale = (panel.GetEffectiveScale and safeNum(panel:GetEffectiveScale(), nil))
		or (panel.GetScale and safeNum(panel:GetScale(), 1)) or 1
	local uiScale = (_G.UIParent and _G.UIParent.GetEffectiveScale and safeNum(_G.UIParent:GetEffectiveScale(), 1)) or 1
	if scale <= 0 then scale = 1 end
	if uiScale <= 0 then uiScale = 1 end
	local relScale = scale / uiScale
	if drawer.SetScale then
		drawer:SetScale(relScale)
	end
	local flipUp = false
	if bottom ~= nil then
		local uiBottom = bottom * relScale
		if (uiBottom - (DRAWER_H + 12) * relScale) < 8 then
			flipUp = true
		end
	end
	drawer:ClearAllPoints()
	if flipUp then
		drawer:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 0, 10)
	else
		drawer:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 0, -10)
	end
	drawer._flippedUp = flipUp
end

function MinimizedBar.SyncOpacity(alphaOrPct, forPanel)
	if not state.drawer or type(state.drawer.SetAlpha) ~= "function" then return end
	if forPanel ~= nil and state.panel ~= nil and forPanel ~= state.panel then return end
	local alpha = nil
	if alphaOrPct ~= nil then
		local n = safeNum(alphaOrPct, nil)
		if n ~= nil then
			alpha = (n > 1) and (n / 100) or n
		end
	end
	if alpha == nil and state.panel and type(state.panel.GetAlpha) == "function" then
		alpha = safeNum(state.panel:GetAlpha(), 1)
	end
	if alpha ~= nil then
		alpha = max(0.05, min(1, alpha))
		state.drawer:SetAlpha(alpha)
	end
end

local function enableDrawerEscape(drawer)
	if not drawer or inCombat() then return end
	state.pendingKeyboardDisable = false
	if type(drawer.SetPropagateKeyboardInput) == "function" then
		pcall(drawer.SetPropagateKeyboardInput, drawer, true)
	end
	if type(drawer.EnableKeyboard) == "function" then
		pcall(drawer.EnableKeyboard, drawer, true)
	end
end

local function disableDrawerEscape(drawer, resetPropagate)
	if not drawer then return end
	if inCombat() then
		state.pendingKeyboardDisable = true
		if state.mouseWatcher and state.mouseWatcher.RegisterEvent then
			state.mouseWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
		end
		return
	end
	state.pendingKeyboardDisable = false
	if type(drawer.EnableKeyboard) == "function" then
		pcall(drawer.EnableKeyboard, drawer, false)
	end
	if resetPropagate ~= false and type(drawer.SetPropagateKeyboardInput) == "function" then
		pcall(drawer.SetPropagateKeyboardInput, drawer, true)
	elseif resetPropagate == false and C_Timer and C_Timer.After then
		C_Timer.After(0, function()
			if not state.drawerOpen and not inCombat() and drawer and type(drawer.SetPropagateKeyboardInput) == "function" then
				pcall(drawer.SetPropagateKeyboardInput, drawer, true)
			end
		end)
	end
end

function MinimizedBar.CloseDrawer(preserveEscConsume)
	local wasOpen = (state.drawerOpen == true)
	state.drawerOpen = false
	hideTooltip()
	clearHoveredStates(true)
	if state.drawer then
		disableDrawerEscape(state.drawer, preserveEscConsume ~= true)
		if state.drawer.Hide then
			state.drawer:Hide()
		end
	end
	if state.mouseWatcher and state.mouseWatcher.UnregisterEvent then
		state.mouseWatcher:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		state.mouseWatcher:UnregisterEvent("PLAYER_REGEN_DISABLED")
		if not state.pendingKeyboardDisable then
			state.mouseWatcher:UnregisterEvent("PLAYER_REGEN_ENABLED")
		end
	end
	if state.pill and state.pill.toolsBtn and state.pill.toolsBtn.chevron and state.pill.toolsBtn.chevron.SetTexCoord then
		state.pill.toolsBtn.chevron:SetTexCoord(0, 1, 0, 1)
	end
	if state.built then
		if wasOpen and state.pill and state.pill.toolsBtn and repaint.toolsBtn then
			repaint.toolsBtn(state.pill.toolsBtn)
		end
		if state.lastTelemetry and repaint.syncAHChromeSig then
			repaint.syncAHChromeSig()
		end
	end
end

function MinimizedBar.OpenDrawer()
	if not state.built or MinimizedBar.GetStyle() ~= "pill" then return false end
	if not isBarVisible() then return false end
	if state.app and state.app.ui and state.app.ui.opacityControl and state.app.ui.opacityControl.Hide then
		state.app.ui.opacityControl:Hide()
	end
	state.drawerOpen = true
	local beforeThemeGen = state._themeApplyGen or 0
	MinimizedBar.Refresh()
	positionDrawer()
	MinimizedBar.SyncOpacity()
	state.drawer:Show()
	if state.drawer.Raise then state.drawer:Raise() end
	enableDrawerEscape(state.drawer)
	if state.mouseWatcher and state.mouseWatcher.RegisterEvent then
		state.mouseWatcher:RegisterEvent("GLOBAL_MOUSE_DOWN")
		state.mouseWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
		state.mouseWatcher:RegisterEvent("PLAYER_REGEN_DISABLED")
	end
	if state.pill and state.pill.toolsBtn and state.pill.toolsBtn.chevron and state.pill.toolsBtn.chevron.SetTexCoord then
		state.pill.toolsBtn.chevron:SetTexCoord(0, 1, 1, 0)
	end
	if (state._themeApplyGen or 0) == beforeThemeGen and repaint.openDrawer then
		repaint.openDrawer()
	end
	return true
end

function MinimizedBar.ToggleDrawer(forceShow)
	if forceShow == true then
		return MinimizedBar.OpenDrawer()
	elseif forceShow == false then
		MinimizedBar.CloseDrawer()
		return false
	end
	if state.drawerOpen then
		MinimizedBar.CloseDrawer()
		return false
	end
	return MinimizedBar.OpenDrawer()
end

function MinimizedBar.IsDrawerShown()
	return (state.drawerOpen == true and state.drawer and state.drawer:IsShown()) and true or false
end

---------------------------------------------------------------------------------------------------
-- Theme Painting (All 6 Skins + Dark & Light Modes)
---------------------------------------------------------------------------------------------------
local function getPaintContext()
	local pal = getPalette()
	local custom = isCustomSkin()
	local isLight = (pal.mode == "light")
	local wellFill = custom and (pal.cardAltBg or pal.winBg) or (isLight and C.WELL_LIGHT or C.WELL_DARK)
	local wellStroke = custom and (pal.frameBorder or pal.borderStrong) or (pal.borderStrong or pal.border)
	local badgeBgCol = isLight and C.BADGE_LIGHT or C.BADGE_DARK
	local badgeTxtCol = C.WHITE
	if custom and pal.gold then
		badgeBgCol = pal.gold
		badgeTxtCol = C.BADGE_CUSTOM_INK
	end
	local T = getTheme()
	local activeSkin = (T and type(T.GetSkin) == "function") and T.GetSkin() or "standard"
	return pal, custom, isLight, wellFill, wellStroke, badgeBgCol, badgeTxtCol, T, activeSkin
end

local function paintControlBtn(btn, pal, custom)
	if not btn then return end
	local fill = custom and (pal.toolbarBg or pal.cardAltBg or pal.winBg) or (pal.pillTrack or pal.cardAltBg or pal.toolbarBg)
	local edge = custom and (pal.frameBorder or pal.borderStrong) or (pal.borderStrong or pal.border)
	if btn.PaintControl then
		btn:PaintControl(fill, edge, pal.text)
	elseif btn.UpdateTheme then
		btn:UpdateTheme()
	end
end

local function paintPinBtn(btn, pal, custom, isLight)
	if not btn then return end
	local pinned = isPinned()
	btn._pinned = pinned
	local fill, edge, iconCol
	if pinned then
		if custom then
			fill = pal.pillThumb or pal.accentGreen or pal.gold or C.GREEN_CUSTOM
			edge = pal.gold or pal.frameBorder or pal.accentGreen
			iconCol = C.WHITE
		elseif isLight then
			fill = pal.accentGreen or C.GREEN_LIGHT
			edge = pal.accentGreen or pal.borderStrong
			iconCol = C.WHITE
		else
			fill = pal.accentGreen or C.GREEN_DARK
			edge = pal.accentGreen or pal.borderStrong
			iconCol = C.DARK_INK
		end
	else
		if btn._hovered then
			fill = pal.cardHover or pal.cardBg or pal.toolbarBg
			edge = custom and (pal.gold or pal.frameBorder) or (pal.gold or pal.borderStrong or pal.border)
			iconCol = pal.text or C.WHITE
		else
			fill = custom and (pal.toolbarBg or pal.cardAltBg or pal.winBg)
				or (pal.pillTrack or pal.cardAltBg or pal.toolbarBg)
			edge = custom and (pal.frameBorder or pal.borderStrong) or (pal.borderStrong or pal.border)
			iconCol = isLight and (pal.text or C.BLACK) or (pal.textSecondary or pal.text or C.WHITE)
		end
	end
	paintPlate(btn.plate, fill, edge)
	if btn.icon then
		if btn._iconPath and btn.icon.SetTexture then btn.icon:SetTexture(btn._iconPath) end
		setVertCol(btn.icon, iconCol, 1)
	end
end

local function paintToolBtn(btn, pal, custom, isLight)
	if not btn then return end
	local T = getTheme()
	if custom and btn._skinAssetKey and T and type(T.GetSkinAsset) == "function" then
		local texPath = T.GetSkinAsset(T.GetSkin(), btn._skinAssetKey)
		if texPath then
			if btn.plate and btn.plate.SetShown then btn.plate:SetShown(false) end
			btn.icon:SetSize(28, 28)
			btn.icon:SetTexture(texPath)
			setVertCol(btn.icon, btn._hovered and C.BOOST_HI or C.BOOST_LO, 1)
			if btn.skinHover then
				btn.skinHover:SetTexture(texPath)
				btn.skinHover:Show()
			end
			return
		end
	end
	if btn.skinHover then btn.skinHover:Hide() end
	if btn.plate and btn.plate.SetShown then btn.plate:SetShown(btn._hovered == true) end
	if btn._hovered then
		paintPlate(btn.plate, pal.cardHover or pal.cardBg, pal.gold or pal.borderStrong or pal.border)
	end
	btn.icon:SetSize(18, 18)
	if btn._iconPath then btn.icon:SetTexture(btn._iconPath) end
	local icCol = btn._hovered and pal.text or (isLight and pal.text or pal.textSecondary)
	setVertCol(btn.icon, icCol, 1)
end

local function paintCartBtnPlate(btn, pal, wellFill, wellStroke, withGreenHover)
	if not btn then return end
	local cFill = btn._hovered and (pal.cardHover or wellFill) or wellFill
	local cStroke = btn._hovered and (pal.gold or (withGreenHover and pal.accentGreen) or wellStroke) or wellStroke
	paintPlate(btn.plate, cFill, cStroke)
end

local function paintToolsBtn(btn, pal, custom, isLight, wellFill, wellStroke, badgeBgCol, badgeTxtCol)
	if not btn then return end
	local toolsActive = (state.drawerOpen == true)
	local toolsFill, toolsInk
	if toolsActive then
		if custom then
			toolsFill = pal.pillThumb or pal.accentGreen or pal.accentBlue
			toolsInk = C.WHITE
		elseif isLight then
			toolsFill = pal.accentGreen or C.GREEN_LIGHT
			toolsInk = C.WHITE
		else
			toolsFill = pal.accentGreen or C.GREEN_DARK
			toolsInk = C.DARK_INK
		end
	else
		toolsFill = btn._hovered and (pal.cardHover or wellFill) or wellFill
		toolsInk = pal.text
	end
	local toolsStroke = toolsActive and (pal.accentGreen or pal.gold or wellStroke) or wellStroke
	paintPlate(btn.plate, toolsFill, toolsStroke)
	setColor(btn.fs, toolsInk)
	setVertCol(btn.chevron, toolsInk, 1)
	if btn.badge then
		setVertCol(btn.badge.bg, badgeBgCol, 1)
		setColor(btn.badge.fs, badgeTxtCol)
	end
end

local function paintDrawerActionBtn(b, pal, custom, wellFill, wellStroke, T, activeSkin, badgeBgCol, badgeTxtCol)
	if not b then return end
	local af = b._hovered and (pal.cardHover or pal.cardBg) or wellFill
	local as = b._hovered and (pal.gold or pal.accentGreen or wellStroke) or wellStroke
	paintPlate(b.plate, af, as)
	local skinIcon = (custom and b._skinAssetKey and T and type(T.GetSkinAsset) == "function")
		and T.GetSkinAsset(activeSkin, b._skinAssetKey) or nil
	if skinIcon then
		b.icon:SetSize(18, 18)
		b.icon:SetTexture(skinIcon)
		setVertCol(b.icon, b._hovered and C.BOOST_HI or C.BOOST_LO, 1)
	else
		b.icon:SetSize(14, 14)
		if b._iconPath then b.icon:SetTexture(b._iconPath) end
		local ak = b._accentKey
		local icCol = (ak == "gold" and (pal.gold or pal.accentOrange or pal.text))
			or (ak and pal[ak]) or pal.text
		setVertCol(b.icon, icCol, 1)
	end
	setColor(b.fs, pal.text)
	setColor(b.arrowFs, pal.textMuted)
	if b.badge then
		setVertCol(b.badge.bg, badgeBgCol, 1)
		setColor(b.badge.fs, badgeTxtCol)
	end
end

local function paintUnitMedallion(crest, pal, custom, isLight)
	if not crest then return end
	if crest.shadow then
		setVertCol(crest.shadow, C.BLACK, isLight and 0.30 or 0.55)
	end
	if crest.outerRim then
		setVertCol(crest.outerRim, isLight and C.RIM_LIGHT or C.RIM_DARK, 0.96)
	end
	if crest.ring then
		local ringCol = custom and (pal.frameBorder or pal.gold)
			or (pal.gold or pal.borderStrong or pal.frameBorder or C.RING_FALLBACK)
		setVertCol(crest.ring, ringCol, 0.96)
	end
	if crest.innerRim then
		setVertCol(crest.innerRim, C.INNER_RIM, 1)
	end
end

local function liftReloadStop(base, hovered, isLight, out)
	if not hovered then return base end
	if isLight then
		out[1] = max(0, (base[1] or 0) - 0.05)
		out[2] = max(0, (base[2] or 0) - 0.04)
		out[3] = min(1, (base[3] or 1))
		out[4] = min(1, (base[4] or 0.96) + 0.04)
	else
		out[1] = min(1, (base[1] or 0) + 0.04)
		out[2] = min(1, (base[2] or 0) + 0.05)
		out[3] = min(1, (base[3] or 0) + 0.06)
		out[4] = min(1, (base[4] or 0.94) + 0.04)
	end
	return out
end

local function paintAHBoxReload(ahBox, refBtn, pal, isLight, wellFill, wellStroke)
	if not (ahBox and refBtn) then return end
	local d = state.lastTelemetry
	local staleReady = (d and d.staleForReload == true and not d.ahScanning) and true or false
	local hov = (ahBox._hovered == true)
	local blueAcc = pal.accentBlue or C.BLUE_ACC
	local boxStroke = staleReady and blueAcc or wellStroke
	paintPlate(ahBox.plate, wellFill, boxStroke)
	if ahBox.reloadGrad then
		if staleReady then
			local baseL = pal.reloadPlateLeft or (isLight and C.RL_L_LIGHT or C.RL_L_DARK)
			local baseR = pal.reloadPlateRight or (isLight and C.RL_R_LIGHT or C.RL_R_DARK)
			local lCol = liftReloadStop(baseL, hov, isLight, C.SCRATCH_L)
			local rCol = liftReloadStop(baseR, hov, isLight, C.SCRATCH_R)
			local T = getTheme()
			if not (T and T.SetGradientFill and pcall(T.SetGradientFill, ahBox.reloadGrad, "HORIZONTAL", lCol, rCol))
				and ahBox.reloadGrad.SetColorTexture then
				ahBox.reloadGrad:SetColorTexture(rCol[1], rCol[2], rCol[3], rCol[4])
			end
			if ahBox.reloadGrad.Show then ahBox.reloadGrad:Show() end
		elseif ahBox.reloadGrad.Hide then
			ahBox.reloadGrad:Hide()
		end
	end
	if staleReady then
		setColor(ahBox.fs, pal.reloadPlateText or (isLight and C.RL_TXT_LIGHT or C.RL_TXT_DARK))
	else
		setColor(ahBox.fs, pal.text)
	end
	paintPlate(refBtn.plate, refBtn._hovered and (pal.cardHover or pal.cardBg) or (pal.cardBg or wellFill),
		refBtn._hovered and ((staleReady and blueAcc) or pal.accentGreen or wellStroke) or (staleReady and blueAcc or pal.border or wellStroke))
	local refIdle = staleReady and blueAcc or (isLight and pal.text or (pal.textSecondary or pal.text))
	setVertCol(refBtn.icon, refBtn._hovered and ((staleReady and blueAcc) or pal.accentGreen or pal.text) or refIdle, 1)
end

local function paintDrawerQRBtn(dr, pal, custom, wellFill, wellStroke, cartSkinTex)
	if not (dr and dr.quickRefreshCartBtn) then return end
	local qr = dr.quickRefreshCartBtn
	local d = state.lastTelemetry
	local qrDim = d and (not d.ahOpen) and not (d.cartQR and d.cartQR.active)
	qr._qrDim = (qrDim == true)
	local qrFill = qrDim and wellFill
		or (qr._hovered and (pal.cardHover or pal.pillBuyBg or wellFill) or (pal.pillBuyBg or wellFill))
	local qrStroke = qrDim and (pal.border or wellStroke)
		or (pal.pillBuyBorder or pal.accentGreen or wellStroke)
	paintPlate(qr.plate, qrFill, qrStroke)
	local qrIconAlpha = qrDim and 0.65 or 1.0
	if cartSkinTex then
		qr.icon:SetSize(18, 18)
		qr.icon:SetTexture(cartSkinTex)
		setVertCol(qr.icon, C.WHITE, qrIconAlpha)
	else
		qr.icon:SetSize(14, 14)
		if qr._iconPath then qr.icon:SetTexture(qr._iconPath) end
		setVertCol(qr.icon, pal.accentGreen or pal.text, qrIconAlpha)
	end
	if qr.icon and qr.icon.SetDesaturated then
		qr.icon:SetDesaturated(qrDim == true)
	end
	setVertCol(qr.refIcon, pal.accentGreen or pal.text, qrIconAlpha)
	if qr.refIcon and qr.refIcon.SetDesaturated then
		qr.refIcon:SetDesaturated(qrDim == true)
	end
	setColor(qr.fs, qrDim and pal.textMuted or pal.text, 1.0)
	setColor(qr.metaFs, qrDim and pal.textMuted or (pal.textSecondary or pal.text), 1.0)
end

local function paintDrawerTheme(dr, pal, custom, isLight, wellFill, wellStroke, hairlineCol, hairlineAlpha, badgeBgCol, badgeTxtCol, T, activeSkin, cartSkinTex)
	if not dr then return end
	paintPlate(dr.plate, pal.winBg or pal.cardBg, custom and (pal.frameBorder or pal.gold) or (pal.borderStrong or pal.border))
	paintPlate(dr.telCard.plate, wellFill, wellStroke)
	setTexCol(dr.metrics.sep2, hairlineCol, hairlineAlpha)
	setTexCol(dr.metrics.sep3, hairlineCol, hairlineAlpha)
	setColor(dr.metrics.wealth.labelFs, pal.textMuted)
	setColor(dr.metrics.wealth.valueFs, pal.text)
	setColor(dr.metrics.gain24h.labelFs, pal.textMuted)
	setColor(dr.metrics.sessionPnL.labelFs, pal.textMuted)
	setColor(dr.secLbl, pal.textMuted)
	setColor(dr.secHint, pal.textMuted)

	paintDrawerActionBtn(dr.deBtn, pal, custom, wellFill, wellStroke, T, activeSkin, badgeBgCol, badgeTxtCol)
	paintDrawerActionBtn(dr.buyerBtn, pal, custom, wellFill, wellStroke, T, activeSkin, badgeBgCol, badgeTxtCol)
	paintDrawerActionBtn(dr.taskBtn, pal, custom, wellFill, wellStroke, T, activeSkin, badgeBgCol, badgeTxtCol)
	paintDrawerActionBtn(dr.sniperBtn, pal, custom, wellFill, wellStroke, T, activeSkin, badgeBgCol, badgeTxtCol)

	paintDrawerQRBtn(dr, pal, custom, wellFill, wellStroke, cartSkinTex)
end

local function computeAHChromeSig(d, style)
	if type(d) ~= "table" then return "" end
	local qrAct = (d.cartQR and d.cartQR.active == true) and "1" or "0"
	return table.concat({
		tostring(style or ""),
		(d.staleForReload == true) and "1" or "0",
		(d.ahScanning == true) and "1" or "0",
		(d.ahOpen == true) and "1" or "0",
		qrAct,
		(state.drawerOpen == true) and "1" or "0",
	}, "|")
end

function repaint.pinBtn(btn)
	if not (state.built and btn) then return end
	local pal, custom, isLight = getPaintContext()
	paintPinBtn(btn, pal, custom, isLight)
end

function repaint.pinBtns()
	if not state.built then return end
	local pal, custom, isLight = getPaintContext()
	if state.strip and state.strip.pinBtn then paintPinBtn(state.strip.pinBtn, pal, custom, isLight) end
	if state.pill and state.pill.pinBtn then paintPinBtn(state.pill.pinBtn, pal, custom, isLight) end
end

function repaint.toolBtn(btn)
	if not (state.built and btn) then return end
	local pal, custom, isLight = getPaintContext()
	paintToolBtn(btn, pal, custom, isLight)
end

function repaint.cartBtn(btn, withGreenHover)
	if not (state.built and btn) then return end
	local pal, _, _, wellFill, wellStroke = getPaintContext()
	paintCartBtnPlate(btn, pal, wellFill, wellStroke, withGreenHover)
end

function repaint.ahBox(ahBox, refBtn)
	if not (state.built and ahBox and refBtn) then return end
	local pal, _, isLight, wellFill, wellStroke = getPaintContext()
	paintAHBoxReload(ahBox, refBtn, pal, isLight, wellFill, wellStroke)
end

function repaint.toolsBtn(btn)
	if not (state.built and btn) then return end
	local pal, custom, isLight, wellFill, wellStroke, badgeBgCol, badgeTxtCol = getPaintContext()
	paintToolsBtn(btn, pal, custom, isLight, wellFill, wellStroke, badgeBgCol, badgeTxtCol)
end

function repaint.drawerActionBtn(btn)
	if not (state.built and btn) then return end
	local pal, custom, _, wellFill, wellStroke, badgeBgCol, badgeTxtCol, T, activeSkin = getPaintContext()
	paintDrawerActionBtn(btn, pal, custom, wellFill, wellStroke, T, activeSkin, badgeBgCol, badgeTxtCol)
end

function repaint.drawerQRBtn(dr)
	if not (state.built and dr) then return end
	local pal, custom, _, wellFill, wellStroke, _, _, T, activeSkin = getPaintContext()
	local cartSkinTex = (custom and T and type(T.GetSkinAsset) == "function")
		and T.GetSkinAsset(activeSkin, "cart_medallion") or nil
	paintDrawerQRBtn(dr, pal, custom, wellFill, wellStroke, cartSkinTex)
end

function repaint.openDrawer()
	if not state.built then return end
	local pal, custom, isLight, wellFill, wellStroke, badgeBgCol, badgeTxtCol, T, activeSkin = getPaintContext()
	local hairlineCol = custom and (pal.frameBorder or pal.gold) or (pal.glassSep or pal.separator or pal.borderStrong)
	local hairlineAlpha = custom and 0.65 or (isLight and 0.30 or 0.28)
	local cartSkinTex = (custom and T and type(T.GetSkinAsset) == "function")
		and T.GetSkinAsset(activeSkin, "cart_medallion") or nil
	if state.pill and state.pill.toolsBtn then
		paintToolsBtn(state.pill.toolsBtn, pal, custom, isLight, wellFill, wellStroke, badgeBgCol, badgeTxtCol)
	end
	if state.drawer then
		paintDrawerTheme(state.drawer, pal, custom, isLight, wellFill, wellStroke, hairlineCol, hairlineAlpha, badgeBgCol, badgeTxtCol, T, activeSkin, cartSkinTex)
	end
end

function repaint.syncAHChromeSig()
	if state.lastTelemetry then
		state.lastAHChromeSig = computeAHChromeSig(state.lastTelemetry, MinimizedBar.GetStyle())
	end
end

local function applyTelemetryChrome(d, style)
	if not state.built then return end
	local pal, custom, isLight, wellFill, wellStroke, _, _, T, activeSkin = getPaintContext()
	if style == "strip" and state.strip then
		paintAHBoxReload(state.strip.ahBox, state.strip.refreshBtn, pal, isLight, wellFill, wellStroke)
	elseif style == "pill" and state.pill then
		paintAHBoxReload(state.pill.ahBox, state.pill.refreshBtn, pal, isLight, wellFill, wellStroke)
		if state.drawer and state.drawerOpen then
			local cartSkinTex = (custom and T and type(T.GetSkinAsset) == "function")
				and T.GetSkinAsset(activeSkin, "cart_medallion") or nil
			paintDrawerQRBtn(state.drawer, pal, custom, wellFill, wellStroke, cartSkinTex)
		end
	end
	state.lastAHChromeSig = computeAHChromeSig(d, style)
end

function MinimizedBar.ApplyTheme()
	if not state.built then return end
	state._themeApplyGen = (state._themeApplyGen or 0) + 1
	local pal, custom, isLight, wellFill, wellStroke, badgeBgCol, badgeTxtCol, T, activeSkin = getPaintContext()
	local root = state.root
	local s = state.strip
	local p = state.pill
	local dr = state.drawer
	local style = MinimizedBar.GetStyle()
	local skinSig = tostring(activeSkin) .. ":" .. tostring(pal.mode or "dark")
	local skinChanged = (state.lastThemeSig ~= skinSig)
	state.lastThemeSig = skinSig
	state.lastAppliedStyle = style
	if state.lastTelemetry then
		state.lastAHChromeSig = computeAHChromeSig(state.lastTelemetry, style)
	end
	local cartSkinTex = (custom and T and type(T.GetSkinAsset) == "function")
		and T.GetSkinAsset(activeSkin, "cart_medallion") or nil

	if state.panel and state.panel._mmWindowFrameRing and state.panel._mmWindowFrameRing.SyncShown then
		state.panel._mmWindowFrameRing:SyncShown()
	end

	local barFill = pal.toolbarBg or pal.winBg
	local barStroke = custom and (pal.frameBorder or pal.gold or pal.borderStrong)
		or (pal.borderStrong or pal.glassBorder or pal.border)
	if style == "pill" then
		root.stripPlate:SetShown(false)
		root.pillPlate:SetShown(true)
		paintPlate(root.pillPlate, barFill, barStroke)
	else
		root.pillPlate:SetShown(false)
		root.stripPlate:SetShown(true)
		paintPlate(root.stripPlate, barFill, barStroke)
	end

	local hairlineCol = custom and (pal.frameBorder or pal.gold) or (pal.glassSep or pal.separator or pal.borderStrong)
	local hairlineAlpha = custom and 0.65 or (isLight and 0.30 or 0.28)

	-- Concept 3 Strip Theme
	if s and (skinChanged or style == "strip") then
		paintUnitMedallion(s.crest, pal, custom, isLight)
		paintPlate(s.wealthBox.plate, wellFill, wellStroke)
		setColor(s.wealthFs, pal.text)
		setColor(s.sparkTag, pal.textMuted)
		setTexCol(s.div1, hairlineCol, hairlineAlpha)
		setTexCol(s.div2, hairlineCol, hairlineAlpha)

		paintToolBtn(s.deBtn, pal, custom, isLight)
		paintToolBtn(s.buyerBtn, pal, custom, isLight)
		paintToolBtn(s.taskBtn, pal, custom, isLight)
		setVertCol(s.taskBadge.bg, badgeBgCol, 1)
		setColor(s.taskBadge.fs, badgeTxtCol)

		paintCartBtnPlate(s.cartBtn, pal, wellFill, wellStroke, true)
		if cartSkinTex then
			s.cartBtn.icon:SetSize(16, 16)
			s.cartBtn.icon:SetTexture(cartSkinTex)
			setVertCol(s.cartBtn.icon, C.WHITE, 1)
		else
			s.cartBtn.icon:SetSize(13, 13)
			if s.cartBtn._iconPath then s.cartBtn.icon:SetTexture(s.cartBtn._iconPath) end
			setVertCol(s.cartBtn.icon, pal.textSecondary, 1)
		end
		local cntBg = custom and (pal.pillThumb or pal.accentGreen) or (pal.accentGreen or C.GREEN_DARK)
		paintPlate(s.cartBtn.cntPill.plate, cntBg, false)
		setColor(s.cartBtn.cntPill.fs, (isLight or custom) and C.WHITE or C.DARK_INK)
		setColor(s.cartBtn.costFs, pal.text)

		paintAHBoxReload(s.ahBox, s.refreshBtn, pal, isLight, wellFill, wellStroke)

		paintPinBtn(s.pinBtn, pal, custom, isLight)
		paintControlBtn(s.opacityBtn, pal, custom)
		paintControlBtn(s.restoreBtn, pal, custom)
		paintControlBtn(s.closeBtn, pal, custom)
	end

	-- Concept 5 Pill Theme
	if p and (skinChanged or style == "pill") then
		paintUnitMedallion(p.crest, pal, custom, isLight)
		setColor(p.wealthFs, pal.text)
		setTexCol(p.div1, hairlineCol, hairlineAlpha)

		paintCartBtnPlate(p.cartBtn, pal, wellFill, wellStroke, false)
		if cartSkinTex then
			p.cartBtn.icon:SetSize(16, 16)
			p.cartBtn.icon:SetTexture(cartSkinTex)
			setVertCol(p.cartBtn.icon, C.WHITE, 1)
		else
			p.cartBtn.icon:SetSize(12, 12)
			if p.cartBtn._iconPath then p.cartBtn.icon:SetTexture(p.cartBtn._iconPath) end
			setVertCol(p.cartBtn.icon, pal.textSecondary, 1)
		end
		local cntBg = custom and (pal.pillThumb or pal.accentGreen) or (pal.accentGreen or C.GREEN_DARK)
		paintPlate(p.cartBtn.cntPill.plate, cntBg, false)
		setColor(p.cartBtn.cntPill.fs, (isLight or custom) and C.WHITE or C.DARK_INK)

		paintAHBoxReload(p.ahBox, p.refreshBtn, pal, isLight, wellFill, wellStroke)

		paintToolsBtn(p.toolsBtn, pal, custom, isLight, wellFill, wellStroke, badgeBgCol, badgeTxtCol)

		paintPinBtn(p.pinBtn, pal, custom, isLight)
		paintControlBtn(p.opacityBtn, pal, custom)
		paintControlBtn(p.restoreBtn, pal, custom)
		paintControlBtn(p.closeBtn, pal, custom)
	end

	-- Concept 5 Drawer Theme
	if dr and (skinChanged or (style == "pill" and state.drawerOpen)) then
		paintDrawerTheme(dr, pal, custom, isLight, wellFill, wellStroke, hairlineCol, hairlineAlpha, badgeBgCol, badgeTxtCol, T, activeSkin, cartSkinTex)
	end
end

---------------------------------------------------------------------------------------------------
-- Live Data Refresh (Split AH Telemetry & Targeted Chrome Sync)
---------------------------------------------------------------------------------------------------
local function paintAHLabels(d, pal, style)
	local dotCol = (d.ahStatus == "blue" and (pal.accentBlue or { 0, 0.57, 1, 1 }))
		or (d.ahStatus == "red" and (pal.accentRed or { 1, 0.38, 0.4, 1 }))
		or (d.ahStatus == "orange" and (pal.accentOrange or { 1, 0.57, 0.19, 1 }))
		or (pal.accentGreen or { 0.19, 0.82, 0.35, 1 })
	local s = state.strip
	if s and style == "strip" then
		setVertCol(s.ahBox.dot, dotCol, 1)
		s.ahBox.fs:SetText(d.ahText)
	end
	local p = state.pill
	if p and style == "pill" then
		setVertCol(p.ahBox.dot, dotCol, 1)
		p.ahBox.fs:SetText(d.ahText)
	end
	local dr = state.drawer
	if dr and style == "pill" and state.drawerOpen then
		local qr = dr.quickRefreshCartBtn
		local qn = d.cartRefreshCount or 0
		if d.cartQR and d.cartQR.active then
			qr.fs:SetText(format("Scanning %d/%d... (cancel)", d.cartQR.done or 0, d.cartQR.total or qn))
			qr.metaFs:SetText("Live AH Scan")
		else
			qr.fs:SetText("Quick Refresh Shopping List")
			qr.metaFs:SetText(format("%d %s \194\183 %s", qn, qn == 1 and "item" or "items", d.ahText))
		end
		if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(qr) then
			showDrawerCartQRTooltip(qr)
		end
	end
end

local function syncThemeAfterRefresh(d, pal, style)
	local T = getTheme()
	local activeSkin = (T and type(T.GetSkin) == "function") and T.GetSkin() or "standard"
	local skinSig = tostring(activeSkin) .. ":" .. tostring(pal.mode or "dark")
	if state.lastThemeSig ~= skinSig or state.lastAppliedStyle ~= style then
		MinimizedBar.ApplyTheme()
	else
		local ahSig = computeAHChromeSig(d, style)
		if state.lastAHChromeSig ~= ahSig then
			applyTelemetryChrome(d, style)
		end
	end
end

function MinimizedBar.MarkDirty()
	state.dirty = true
end

function MinimizedBar.RefreshAHStatus()
	if not state.built then return end
	if not isBarVisible() then
		state.dirty = true
		return
	end
	local pal = getPalette()
	local style = MinimizedBar.GetStyle()
	local ah = MinimizedBar.CollectAHStatus(state.app)
	local d = state.lastTelemetry
	if type(d) ~= "table" then
		return MinimizedBar.Refresh()
	end
	d.ahOpen = ah.ahOpen
	d.ahRawOpen = ah.ahRawOpen
	d.ahModern = ah.ahModern
	d.ahScanning = ah.ahScanning
	d.ahStatus = ah.ahStatus
	d.ahText = ah.ahText
	d.ahFullText = ah.ahFullText
	d.staleForReload = ah.staleForReload
	d.snapAgeMin = ah.snapAgeMin
	d.cartQR = ah.cartQR
	paintAHLabels(d, pal, style)
	syncThemeAfterRefresh(d, pal, style)
end

function MinimizedBar.Refresh()
	if not state.built then return end
	if not isBarVisible() then
		state.dirty = true
		return
	end
	state.dirty = false
	local pal = getPalette()
	local style = MinimizedBar.GetStyle()

	-- Throttle per-page AH scan bursts (including Cart Quick Refresh while drawer is open):
	-- within 250ms of the last full refresh in the same style & drawer state, update AH/cartQR
	-- progress labels only and skip portfolio analytics, reagent-tree walks, and full ApplyTheme().
	local prev = state.lastTelemetry
	local now = nowClock()
	local elapsedSinceFull = now ~= nil and (now - (state.lastFullTelemetryAt or 0)) or nil
	if type(prev) == "table" and state.lastFullDrawerOpen == state.drawerOpen and state.lastAppliedStyle == style
		and elapsedSinceFull ~= nil and elapsedSinceFull >= 0 and elapsedSinceFull < AH_SCAN_TELEMETRY_THROTTLE then
		local prevBusy = (prev.ahScanning == true) or (prev.cartQR and prev.cartQR.active == true)
		if prevBusy then
			local ah = MinimizedBar.CollectAHStatus(state.app)
			local curBusy = (ah.ahScanning == true) or (ah.cartQR and ah.cartQR.active == true)
			if curBusy then
				prev.ahOpen = ah.ahOpen
				prev.ahRawOpen = ah.ahRawOpen
				prev.ahModern = ah.ahModern
				prev.ahScanning = ah.ahScanning
				prev.ahStatus = ah.ahStatus
				prev.ahText = ah.ahText
				prev.ahFullText = ah.ahFullText
				prev.staleForReload = ah.staleForReload
				prev.snapAgeMin = ah.snapAgeMin
				prev.cartQR = ah.cartQR
				paintAHLabels(prev, pal, style)
				syncThemeAfterRefresh(prev, pal, style)
				return
			end
		end
	end

	local d = MinimizedBar.CollectTelemetry(state.app)
	state.lastTelemetry = d
	state.lastFullDrawerOpen = state.drawerOpen
	if now ~= nil then
		state.lastFullTelemetryAt = now
	end

	local wealthStr = formatMoney(d.wealthTotal, false, "overview_today")
	local chg24 = d.change24h or 0
	local pnlVal = d.sessionPnL or 0
	local gainStr = formatMoney(chg24, true, "overview_today")
	local pnlStr = formatMoney(pnlVal, true, "overview_today")
	local pctStr = formatPct24h(d.pct24h)
	local neutralSubCol = pal.textMuted or pal.textSecondary or pal.text or { 0.72, 0.74, 0.78, 1 }
	local neutralValCol = pal.text or { 1, 1, 1, 1 }
	local posCol = pal.accentGreen or { 0.19, 0.82, 0.35, 1 }
	local negCol = pal.accentRed or { 1, 0.38, 0.4, 1 }
	local gainCol = (chg24 > 0) and posCol or ((chg24 < 0) and negCol or neutralSubCol)
	local gainValCol = (chg24 > 0) and posCol or ((chg24 < 0) and negCol or neutralValCol)
	local pnlCol = (pnlVal > 0) and posCol or ((pnlVal < 0) and negCol or neutralValCol)
	local taskCount = d.taskCount or 0
	local taskBadgeText = (taskCount > 99) and "99+" or tostring(taskCount)
	local cartCount = d.cartCount or 0
	local cartCountText = (cartCount > 99) and "99+" or tostring(cartCount)
	local cartCostStr = formatMoney(d.cartSpend or 0, false, "mm_merchant")

	-- Strip updates
	local s = state.strip
	if s and style == "strip" then
		local deltaStr = pctStr and format("%s (%s)", gainStr, pctStr) or gainStr
		applyAdaptiveFont(s.wealthFs, 12, "semibold", wealthStr)
		applyAdaptiveFont(s.deltaFs, 10, "semibold", deltaStr)
		s.wealthFs:SetText(wealthStr)
		s.deltaFs:SetText(deltaStr)
		setColor(s.deltaFs, gainCol)
		updateSparkline(s.sparkHost, d.wealthPoints, gainCol, neutralSubCol)

		if taskCount > 0 then
			s.taskBadge.fs:SetText(taskBadgeText)
			s.taskBadge:SetSize((taskCount >= 100) and 22 or ((taskCount >= 10) and 20 or 15), 15)
			s.taskBadge:Show()
		else
			s.taskBadge:Hide()
		end
		s.cartBtn.cntPill.fs:SetText(cartCountText)
		s.cartBtn.cntPill:SetWidth((cartCount >= 100) and 22 or ((cartCount >= 10) and 20 or 18))
		local cartCostLabel = "\194\183 " .. cartCostStr
		applyAdaptiveFont(s.cartBtn.costFs, 10, "semibold", cartCostLabel, "strip_cart")
		s.cartBtn.costFs:SetText(cartCostLabel)
	end

	-- Pill updates
	local p = state.pill
	if p and style == "pill" then
		applyAdaptiveFont(p.wealthFs, 11, "semibold", wealthStr, "pill_wealth")
		p.wealthFs:SetText(wealthStr)
		local pctLabel = pctStr and format("%s 24h", pctStr) or "-- 24h"
		applyAdaptiveFont(p.pctFs, 10, "semibold", pctLabel, "pill_pct")
		p.pctFs:SetText(pctLabel)
		setColor(p.pctFs, gainCol)
		p.cartBtn.cntPill.fs:SetText(cartCountText)
		p.cartBtn.cntPill:SetWidth((cartCount >= 100) and 22 or ((cartCount >= 10) and 20 or 18))
		if taskCount > 0 then
			p.toolsBtn.badge.fs:SetText(taskBadgeText)
			p.toolsBtn.badge:SetSize((taskCount >= 100) and 22 or ((taskCount >= 10) and 19 or 15), 15)
			p.toolsBtn.badge:Show()
		else
			p.toolsBtn.badge:Hide()
		end
	end

	-- Drawer updates
	local dr = state.drawer
	if dr and style == "pill" and state.drawerOpen then
		applyAdaptiveFont(dr.metrics.wealth.valueFs, 12, "semibold", wealthStr, "drawer_metric")
		dr.metrics.wealth.valueFs:SetText(wealthStr)
		dr.metrics.gain24h.labelFs:SetText("24H GAIN")
		applyAdaptiveFont(dr.metrics.gain24h.valueFs, 12, "semibold", gainStr, "drawer_metric")
		dr.metrics.gain24h.valueFs:SetText(gainStr)
		setColor(dr.metrics.gain24h.valueFs, gainValCol)
		dr.metrics.sessionPnL.labelFs:SetText("TODAY'S PROFIT")
		applyAdaptiveFont(dr.metrics.sessionPnL.valueFs, 12, "semibold", pnlStr, "drawer_metric")
		dr.metrics.sessionPnL.valueFs:SetText(pnlStr)
		setColor(dr.metrics.sessionPnL.valueFs, pnlCol)

		dr.taskBtn.fs:SetText("Crafting Task List")
		if taskCount > 0 then
			dr.taskBtn.badge.fs:SetText(taskBadgeText)
			dr.taskBtn.badge:SetSize((taskCount >= 100) and 22 or ((taskCount >= 10) and 20 or 16), 16)
			dr.taskBtn.badge:Show()
		else
			dr.taskBtn.badge:Hide()
		end
	end

	paintAHLabels(d, pal, style)
	syncThemeAfterRefresh(d, pal, style)
end

---------------------------------------------------------------------------------------------------
-- Lifecycle: Ensure / Show / Hide / Sync / SetStyle
---------------------------------------------------------------------------------------------------
function MinimizedBar.Ensure(panel, appRef)
	if state.built then
		if panel and panel ~= state.panel then
			state.panel = panel
			if state.root then
				state.root:ClearAllPoints()
				state.root:SetAllPoints(panel)
			end
		end
		if appRef then state.app = appRef end
		return state
	end
	panel = panel or (ns.app and ns.app.panel)
	appRef = appRef or ns.app
	if not panel then return nil end
	state.panel = panel
	state.app = appRef

	local root = CreateFrame("Frame", nil, panel)
	root:SetAllPoints(panel)
	if panel.GetFrameLevel and root.SetFrameLevel then
		root:SetFrameLevel((panel:GetFrameLevel() or 1) + 24)
	end
	if root.EnableMouse then root:EnableMouse(true) end
	root:Hide()
	if root.HookScript then
		root:HookScript("OnShow", function()
			if state.dirty and state.built and isBarVisible() then
				MinimizedBar.Refresh()
			end
		end)
	elseif root.SetScript then
		root:SetScript("OnShow", function()
			if state.dirty and state.built and isBarVisible() then
				MinimizedBar.Refresh()
			end
		end)
	end
	state.root = root

	local barBg = CreateFrame("Frame", nil, root)
	barBg:SetPoint("TOPLEFT", root, "TOPLEFT", 26, 0)
	barBg:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)
	if panel.GetFrameLevel and barBg.SetFrameLevel then
		barBg:SetFrameLevel(root:GetFrameLevel())
	end
	if barBg.EnableMouse then barBg:EnableMouse(false) end
	root.barBg = barBg

	root.stripPlate = makeSurface(barBg, "glass_r12", "toolbarBg", "borderStrong", { cornerSize = 12, noSpecular = true, layer = "BACKGROUND", sub = 0 })
	root.pillPlate = makeSurface(barBg, "pill", "toolbarBg", "borderStrong", { cornerSize = 18, noSpecular = true, layer = "BACKGROUND", sub = 0 })

	state.onMinDragStop = function()
		if state.panel and state.panel.StopMovingOrSizing then
			state.panel:StopMovingOrSizing()
		end
		if state.panel and state.panel.SetUserPlaced then
			state.panel:SetUserPlaced(false)
		end
		if ns.Window and ns.Window.ClampToScreen and state.panel then
			ns.Window.ClampToScreen(state.panel)
		end
		if ns.Window and ns.Window.SavePosition and state.panel then
			ns.Window.SavePosition(state.panel, "minimized")
		end
	end

	if ns.Window and ns.Window.MakeDragHandle then
		ns.Window.MakeDragHandle(root, panel, state.onMinDragStop)
	end
	root:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then
			toggleStyleRightClick()
		end
	end)

	state.strip = buildStripView(root)
	state.pill = buildPillView(root)
	state.drawer = buildPillDrawer()

	local watcher = CreateFrame("Frame", nil, _G.UIParent)
	watcher:SetScript("OnEvent", function(_, ev)
		if ev == "PLAYER_REGEN_DISABLED" then
			if state.drawerOpen then
				MinimizedBar.CloseDrawer()
			end
		elseif ev == "PLAYER_REGEN_ENABLED" then
			if state.drawerOpen then
				enableDrawerEscape(state.drawer)
			elseif state.pendingKeyboardDisable then
				disableDrawerEscape(state.drawer)
				if watcher.UnregisterEvent then
					watcher:UnregisterEvent("PLAYER_REGEN_ENABLED")
				end
			end
		elseif ev == "GLOBAL_MOUSE_DOWN" and state.drawerOpen then
			local T = getTheme()
			if T and T.IsMouseOverDropDown and T.IsMouseOverDropDown() then return end
			if not isMouseOverFrame(state.drawer)
				and not isMouseOverFrame(state.pill and state.pill.toolsBtn) then
				MinimizedBar.CloseDrawer()
			end
		end
	end)
	state.mouseWatcher = watcher

	if panel.HookScript then
		panel:HookScript("OnHide", function()
			MinimizedBar.CloseDrawer()
		end)
	end

	local T = getTheme()
	if T and type(T.RegisterWidget) == "function" then
		T.RegisterWidget(root, function()
			if state.built then MinimizedBar.ApplyTheme() end
		end)
	end

	state.built = true
	return state
end

function MinimizedBar.GetActiveOpacityButton()
	if not state.built then return nil end
	local style = MinimizedBar.GetStyle()
	if style == "pill" then
		return state.pill and state.pill.opacityBtn or nil
	end
	return state.strip and state.strip.opacityBtn or nil
end

function MinimizedBar.Sync(panel, appRef)
	local st = MinimizedBar.Ensure(panel, appRef)
	if not st then return nil end
	local style = MinimizedBar.GetStyle()
	local w, h = MinimizedBar.GetDimensions(style)
	if style ~= "pill" and state.drawerOpen then
		MinimizedBar.CloseDrawer()
	end
	if state.strip then state.strip:SetShown(style == "strip") end
	if state.pill then state.pill:SetShown(style == "pill") end
	local appSync = state.app or ns.app
	if state.panel then
		state.panel._mmMinimized = true
	end
	local winCtrl = appSync and appSync.ui and appSync.ui.winChrome and appSync.ui.winChrome.window
	if winCtrl and type(winCtrl.SetCompact) == "function" then
		winCtrl:SetCompact(true)
	end
	if state.panel and state.panel.SetScale then
		local sw = safeNum(_G.UIParent and _G.UIParent.GetWidth and _G.UIParent:GetWidth(), 1920)
		local sh = safeNum(_G.UIParent and _G.UIParent.GetHeight and _G.UIParent:GetHeight(), 1080)
		local wdb = type(_G.MerchantMasterDB) == "table" and type(_G.MerchantMasterDB.window) == "table" and _G.MerchantMasterDB.window or nil
		local pref = max(0.65, min(1.35, safeNum(wdb and wdb.scale, 1)))
		local minScale = max(0.1, min(pref, (sw - 24) / max(1, w), (sh - 24) / max(1, h)))
		local oldScale = state.panel.GetScale and safeNum(state.panel:GetScale(), minScale) or minScale
		local left = state.panel.GetLeft and safeNum(state.panel:GetLeft(), nil) or nil
		local top = state.panel.GetTop and safeNum(state.panel:GetTop(), nil) or nil
		state.panel:SetScale(minScale)
		if oldScale > 0 and abs(oldScale - minScale) > 0.0001 and left and top and state.panel.ClearAllPoints and state.panel.SetPoint then
			state.panel:ClearAllPoints()
			state.panel:SetPoint("TOPLEFT", _G.UIParent, "BOTTOMLEFT", left * oldScale / minScale, top * oldScale / minScale)
		end
	end
	if state.panel and state.panel.SetSize then
		state.panel._mmSuppressResizeLayout = true
		state.panel:SetSize(w, h)
		state.panel._mmSuppressResizeLayout = false
	end
	if state.panel and state.panel.SetClampedToScreen then
		state.panel:SetClampedToScreen(true)
	end
	if state.panel and state.panel.SetClampRectInsets then
		state.panel:SetClampRectInsets(-4, 0, 6, -8)
	end
	if ns.Window and ns.Window.ClampToScreen and state.panel then
		ns.Window.ClampToScreen(state.panel)
	end
	if state.panel and state.panel.warcraftChrome and state.panel.warcraftChrome.Layout and isCustomSkin() then
		state.panel.warcraftChrome:Layout()
	end
	if state.panel and state.panel._mmWindowFrameRing and state.panel._mmWindowFrameRing.SyncShown then
		state.panel._mmWindowFrameRing:SyncShown()
	end
	if isBarVisible() then
		MinimizedBar.Refresh()
	else
		state.dirty = true
	end
	MinimizedBar.SyncOpacity()
	if state.drawerOpen then
		positionDrawer()
	end
	local app = state.app or ns.app
	local op = app and app.ui and app.ui.opacityControl
	local opBtn = MinimizedBar.GetActiveOpacityButton()
	if op and op.SetAnchor and opBtn then
		op:SetAnchor(opBtn)
	end
	return st
end

function MinimizedBar.Show(panel, appRef)
	local st = MinimizedBar.Ensure(panel, appRef)
	if not st then return nil end
	state.dirty = false
	state.root:Show()
	return MinimizedBar.Sync(panel, appRef)
end

function MinimizedBar.Hide()
	local wasOpen = (state.drawerOpen == true)
	local wasShown = (state.root and state.root.IsShown and state.root:IsShown()) and true or false
	hideTooltip()
	clearHoveredStates()
	if wasOpen then
		MinimizedBar.CloseDrawer()
	end
	if state.root and state.root.Hide then
		state.root:Hide()
	end
	if state.panel and state.panel.SetClampRectInsets then
		state.panel:SetClampRectInsets(0, 0, 0, 0)
	end
	if wasShown or wasOpen then
		if state.panel and state.panel._mmWindowFrameRing and state.panel._mmWindowFrameRing.SyncShown then
			state.panel._mmWindowFrameRing:SyncShown()
		end
		if state.panel and state.panel.warcraftChrome and state.panel.warcraftChrome.Layout and isCustomSkin() then
			state.panel.warcraftChrome:Layout()
		end
	end
end

function MinimizedBar.SetStyle(styleKey, appRef)
	local normalized = MinimizedBar.NormalizeStyle(styleKey)
	if type(_G.MerchantMasterDB) == "table" then
		_G.MerchantMasterDB.minimizedStyle = normalized
	end
	local app = appRef or state.app or ns.app
	if app and app._minimized and app.activeTab ~= "bags" then
		MinimizedBar.Show(app.panel or state.panel, app)
		if app.refreshSkinLayout then
			app.refreshSkinLayout(true)
		end
	elseif state.built then
		MinimizedBar.CloseDrawer()
		if state.strip then state.strip:SetShown(normalized == "strip") end
		if state.pill then state.pill:SetShown(normalized == "pill") end
		MinimizedBar.ApplyTheme()
	end
	if app and app.consoleProvider and app.consoleProvider.SyncSettings then
		app.consoleProvider.SyncSettings()
	end
	return normalized
end

function MinimizedBar.GetFrame()
	return state.root
end

function MinimizedBar.GetState()
	return state
end
