local ADDON, ns = ...
local app = ns.app or {}
ns.app = app

-- Standalone Auction House "MM Cancel" Tab (LibAHTab-1-0 + MM Sell Visual Parity)
local AHCancelTab = {}
ns.AHCancelTab = AHCancelTab

;(function()
	local CANCEL_TAB_ID = "MerchantMaster_Cancel"
	local CANCEL_TAB_LABEL = "MM Cancel"
	local CANCEL_TAB_HEADER = "MerchantMaster - Cancel"
	local CANCEL_NEXT_BTN_NAME = "MerchantMasterCancelNextBtn"

	local LEFT_VISIBLE_ROWS = 12
	local LEFT_ROW_H = 26
	local MARKET_VISIBLE_ROWS = 10
	local MARKET_ROW_H = 22
	local QUEUE_VISIBLE_ROWS = 10
	local QUEUE_ROW_H = 26
	local HISTORY_VISIBLE_ROWS = 8
	local HISTORY_ROW_H = 24

	local FILTER_SPECS = {
		{ key = "all",      label = "All" },
		{ key = "undercut", label = "Undercut" },
		{ key = "own_alt",  label = "Own Alt" },
		{ key = "safe",     label = "Safe" },
		{ key = "has_bid",  label = "Has Bid" },
	}

	local SUBTAB_SPECS = {
		{ key = "market",  label = "Market Overview", w = 126 },
		{ key = "queue",   label = "Undercut Queue",  w = 122 },
		{ key = "history", label = "History",         w = 96 },
	}

	local ST = {
		emptyTbl = {},
		goldBorderL = { 0.45, 0.48, 0.54, 0.65 },
		goldBorderD = { 0.725, 0.541, 0.180, 0.82 },
		subtleBorderL = { 0.00, 0.00, 0.00, 0.14 },
		subtleBorderD = { 0.541, 0.451, 0.251, 0.70 },
		btnInactFillL = { 0.90, 0.92, 0.96, 1.0 },
		btnInactFillD = { 0.062, 0.066, 0.074, 0.92 },
		btnInactTextL = { 0.12, 0.15, 0.19, 1.0 },
		btnInactTextD = { 0.92, 0.91, 0.88, 1.0 },
		btnActFillL = { 0.00, 0.48, 0.22, 1.0 },
		btnActFillD = { 0.09, 0.36, 0.21, 0.98 },
		btnActStrokeL = { 0.00, 0.36, 0.16, 1.0 },
		btnActStrokeD = { 0.24, 0.92, 0.54, 0.95 },
		btnActText = { 1.0, 1.0, 1.0, 1.0 },
		ctaFillL = { 0.74, 0.14, 0.18, 1.0 },
		ctaFillD = { 0.48, 0.09, 0.12, 0.96 },
		ctaStrokeL = { 0.58, 0.10, 0.14, 0.90 },
		ctaStrokeD = { 0.725, 0.541, 0.180, 0.92 },
		ctaText = { 1.0, 0.96, 0.88, 1.0 },
		ctaTint = { 1.0, 0.96, 0.94, 0.92 },
		confirmFill = { 0.46, 0.28, 0.04, 0.98 },
		confirmStroke = { 0.96, 0.76, 0.26, 0.96 },
		confirmText = { 1.0, 0.96, 0.82, 1.0 },
		cancelPillFillL = { 0.82, 0.18, 0.18, 0.94 },
		cancelPillFillD = { 0.42, 0.08, 0.10, 0.94 },
		cancelPillText = { 1.0, 0.94, 0.92, 1.0 },
		summaryBronzeTop = { 0.220, 0.152, 0.060, 0.54 },
		summaryBronzeBot = { 0.105, 0.072, 0.028, 0.50 },
		depthDarkBase = { 0.96, 0.78, 0.34, 1 },
		depthDarkOwn = { 0.24, 0.92, 0.54, 1 },
		depthLightBase = { 0.85, 0.68, 0.26, 1 },
		depthLightOwn = { 0.18, 0.78, 0.42, 1 },
		hoverNormal = { 1.0, 0.95, 0.80, 0.10 },
		hoverOneClick = { 0.92, 0.24, 0.16, 0.26 },
		sparkUp = { 0.19, 0.82, 0.35, 1 },
		sparkDn = { 1.00, 0.27, 0.23, 1 },
		sparkFl = { 0.35, 0.78, 0.98, 1 },
	}

	-- Consolidated UI state & widget table (keeps upvalue count tiny)
	local UI = {
		initialized = false,
		attachedHost = nil,
		attachedLib = nil,
		tabFrame = nil,
		tabBtn = nil,
		activeSubTab = "market",
		lastChromeKey = nil,
		lastTopBarW = -1,
		leftScrollOffset = 0,
		marketScrollOffset = 0,
		queueScrollOffset = 0,
		historyScrollOffset = 0,
		hoverFreezeActive = false,
		frozenRows = nil,
		deferredRender = false,
		lastMarketLayoutKey = nil,
		lastQueueLayoutKey = nil,
		historyCacheKey = nil,
		historyCacheRows = {},
		historyCacheT7 = nil,
		historyCacheT24 = nil,
		chipCounts = {},
		filteredMarketRungs = {},
		didOnShowRefresh = false,
		w = {},
	}

	local function chrome()
		return ns.AHChrome
	end

	local function engine()
		return ns.AHCancelEngine
	end

	local function isLightTheme()
		local c = chrome()
		if c and type(c.IsLightTheme) == "function" then return c.IsLightTheme() end
		return ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() == "light" and true or false
	end

	local function getPal()
		local c = chrome()
		if c and type(c.GetPal) == "function" then return c.GetPal() end
		return (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or ST.emptyTbl
	end

	local function palHex(key, fb)
		local c = chrome()
		if c and type(c.PalHex) == "function" then return c.PalHex(key, fb) end
		return "|cff" .. tostring(fb or "ffffff")
	end

	local function fmtCoin(copper, overrideHex, signed)
		local c = chrome()
		if c and type(c.FormatCoinMoney) == "function" then
			return c.FormatCoinMoney(copper, overrideHex, signed)
		end
		return tostring(copper or 0) .. "c"
	end

	local function applyFont(fs, sz, weight)
		local c = chrome()
		if c and type(c.ApplySafeFont) == "function" then
			c.ApplySafeFont(fs, sz, weight)
		end
	end

	local function getQualRGB(q)
		local c = chrome()
		if c and type(c.GetQualityRGB) == "function" then
			return c.GetQualityRGB(q)
		end
		return 1, 1, 1
	end

	local function resolveIcon(itemID)
		local c = chrome()
		if c and type(c.ResolveIconTex) == "function" then
			return c.ResolveIconTex(itemID)
		end
		return ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark"
	end

	local function getGoblinAsset(name)
		if ns.Theme and type(ns.Theme.GetSkinAsset) == "function" then
			return ns.Theme.GetSkinAsset("goblin", name)
		end
		return "Interface\\AddOns\\MerchantMaster\\Assets\\skins\\goblin\\" .. tostring(name)
	end

	local function isWidgetFrame(f)
		if f == nil then return false end
		return ((f.IsObjectType and f:IsObjectType("Frame")) or (f.GetObjectType and f:GetObjectType() == "Frame")) and true or false
	end

	local function isHostAHFull()
		local ahf = _G.AuctionHouseFrame
		return ahf ~= nil and type(ahf) == "table" and ahf.Tabs ~= nil and #ahf.Tabs > 0 and ahf.SetDisplayMode ~= nil
	end

	local function isAHOpensafe()
		local ahf = _G.AuctionHouseFrame
		return (ahf and ahf.IsShown and ahf:IsShown()) and true or false
	end

	local function makeFramedBtn(parent, w, h, label, fontSize, opts)
		local merged = { pulse = true }
		if type(opts) == "table" then
			for k, v in pairs(opts) do merged[k] = v end
		end
		if ns.Theme and type(ns.Theme.CreateFramedButton) == "function" then
			return ns.Theme.CreateFramedButton(parent, w, h, label, fontSize, merged)
		end
		local b = _G.CreateFrame("Button", merged.name, parent)
		b:SetSize(w, h)
		b._enabled = true
		b._label = tostring(label or "")
		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetAllPoints(b)
		fs:SetText(b._label)
		b.fs = fs
		function b:PaintStyle() end
		function b:PlayPressPulse() end
		function b:SetEnabled(en) self._enabled = (en == true) end
		function b:IsEnabled() return self._enabled ~= false end
		function b:SetText(txt) self._label = tostring(txt or ""); fs:SetText(self._label) end
		function b:GetText() return self._label end
		return b
	end

	local function makeLightScrollbar(parent, onStep, onSetOffset)
		if ns.Theme and type(ns.Theme.CreateLightScrollbar) == "function" then
			return ns.Theme.CreateLightScrollbar(parent, onStep, onSetOffset, {
				width = 6,
				thumbWidth = 4,
				rightOffset = 0,
				padY = 2,
				rowH = 24,
			})
		end
		local track = _G.CreateFrame("Frame", nil, parent)
		track:Hide()
		function track:Update(_, vis, tot)
			local show = (tot or 0) > (vis or 1)
			if show then self:Show() else self:Hide() end
			return show
		end
		return track
	end

	local function addTip(widget, title, bodyFnOrText)
		if not (widget and widget.SetScript) then return end
		if widget.SetMotionScriptsWhileDisabled then
			pcall(widget.SetMotionScriptsWhileDisabled, widget, true)
		end
		local enterFn = function(self)
			if not _G.GameTooltip then return end
			local body = (type(bodyFnOrText) == "function") and bodyFnOrText(self) or bodyFnOrText
			if type(bodyFnOrText) == "function" and (type(body) ~= "string" or body == "") then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:AddLine(title, 1.0, 0.85, 0.35)
			if type(body) == "string" and body ~= "" then
				_G.GameTooltip:AddLine(body, 0.90, 0.92, 0.94, true)
			end
			if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(_G.GameTooltip) end
			_G.GameTooltip:Show()
		end
		local leaveFn = function()
			if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
		end
		if widget.HookScript then
			widget:HookScript("OnEnter", enterFn)
			widget:HookScript("OnLeave", leaveFn)
		else
			widget:SetScript("OnEnter", enterFn)
			widget:SetScript("OnLeave", leaveFn)
		end
	end

	local function formatTimeLeft(sec, band)
		local s = tonumber(sec)
		if s and s > 0 then
			if s < 1800 then return "<30m"
			elseif s < 7200 then return string.format("%dm", math.floor(s / 60))
			elseif s < 86400 then return string.format("%dh", math.floor(s / 3600))
			else return string.format("%dh", math.floor(s / 3600)) end
		end
		local labels = { [0] = "<30m", [1] = "2h", [2] = "8h", [3] = "24h" }
		return labels[band or -1] or "-"
	end

	local function setShownCached(w, show)
		local c = chrome()
		if c and type(c.SetShownCached) == "function" then
			c.SetShownCached(w, show)
			return
		end
		if not w then return end
		if show then w:Show() else w:Hide() end
	end

	local function setTextCached(fs, txt)
		local c = chrome()
		if c and type(c.SetFontTextCached) == "function" then
			c.SetFontTextCached(fs, txt)
			return
		end
		if fs and fs._mmCachedText ~= txt then
			fs._mmCachedText = txt
			fs:SetText(txt)
		end
	end

	local function setBtnTextCached(btn, txt)
		local c = chrome()
		if c and type(c.SetButtonTextCached) == "function" then
			c.SetButtonTextCached(btn, txt)
			return
		end
		if btn and btn._mmCachedText ~= txt then
			btn._mmCachedText = txt
			btn:SetText(txt)
		end
	end

	local function setBtnEnabledCached(btn, en)
		local c = chrome()
		if c and type(c.SetButtonEnabledCached) == "function" then
			c.SetButtonEnabledCached(btn, en)
			return
		end
		local b = (en == true)
		if btn and btn._mmCachedEnabled ~= b then
			btn._mmCachedEnabled = b
			btn:SetEnabled(b)
		end
	end

	local function paintBtnCached(btn, sig, fill, stroke, textCol, opt4, opt5)
		local c = chrome()
		if c and type(c.PaintButtonCached) == "function" then
			c.PaintButtonCached(btn, sig, fill, stroke, textCol, opt4, opt5)
			return
		end
		if btn and btn._mmLastPaintSig ~= sig then
			btn._mmLastPaintSig = sig
			if type(btn.PaintStyle) == "function" then
				btn:PaintStyle(fill, stroke, textCol, opt4, opt5)
			end
		end
	end

	local function syncBtnStateAndPaint(btn, en, sig, fill, stroke, textCol, opt4, opt5)
		local c = chrome()
		if c and type(c.SyncButtonStateAndPaint) == "function" then
			c.SyncButtonStateAndPaint(btn, en, sig, fill, stroke, textCol, opt4, opt5)
			return
		end
		setBtnEnabledCached(btn, en)
		paintBtnCached(btn, sig, fill, stroke, textCol, opt4, opt5)
	end

	local function getSkinKey()
		return (ns.Theme and type(ns.Theme.GetSkin) == "function" and ns.Theme.GetSkin()) or "default"
	end

	local function getQualHex(q, isLight, skinKey)
		local sk = skinKey or getSkinKey()
		local cache = UI.qualHexCache
		if not cache or UI.qualHexLight ~= isLight or UI.qualHexSkin ~= sk then
			cache = cache or {}
			for k in pairs(cache) do cache[k] = nil end
			UI.qualHexCache = cache
			UI.qualHexLight = isLight
			UI.qualHexSkin = sk
		end
		local qi = q or 1
		local hex = cache[qi]
		if not hex then
			local qr, qg, qb = getQualRGB(qi)
			hex = string.format("|cff%02x%02x%02x", math.floor(qr * 255 + 0.5), math.floor(qg * 255 + 0.5), math.floor(qb * 255 + 0.5))
			cache[qi] = hex
		end
		return hex
	end

	local function getVisibleRowCount(area, rowH, maxRows, minRows)
		local h = (area and area.GetHeight and area:GetHeight()) or 0
		local floorMin = minRows or 3
		if h >= (rowH * floorMin) then
			return math.max(floorMin, math.min(maxRows, math.floor(h / rowH)))
		end
		return maxRows
	end

	local function getStatusTagAndHex(row, isLight)
		if not row then return "-", palHex("hexMuted", "98989d") end
		if row.pendingCancel then
			return "...", palHex("hexInfo", "56d4e8")
		end
		local st = row.status
		if st == "undercut" then
			return "UC", palHex("hexDanger", "ff453a")
		elseif st == "cached_undercut" then
			return "~UC", palHex("hexWarning", "ff9230")
		elseif st == "own_alt" or st == "own_alt_est" then
			return "Alt", palHex("hexInfo", isLight and "1064b0" or "56d4e8")
		elseif st == "has_bid" then
			return "Bid", palHex("hexGold", isLight and "8a5a00" or "f7d57c")
		elseif st == "safe" or st == "cached_safe" then
			return "Safe", palHex("hexPositive", "30d158")
		elseif st == "no_results" then
			return "N/A", palHex("hexMuted", "98989d")
		elseif st == "timeout" or st == "error" then
			return "Err", palHex("hexWarning", "ff9230")
		end
		return "?", palHex("hexMuted", "98989d")
	end

	local function handleCancelClick(auctionID)
		local eng = engine()
		if not (eng and auctionID) then return end
		local st = eng.GetState()
		local cc = st and st.cancelConfirm
		if cc and cc.auctionID == auctionID then
			eng.RequestCancel(auctionID, true)
		else
			eng.RequestCancel(auctionID)
		end
	end

	local function isCancelSpaceEligible()
		local eng = engine()
		local st = eng and eng.GetState and eng.GetState() or nil
		local isLegacy = (_G.IsUsingLegacyAuctionClient and _G.IsUsingLegacyAuctionClient() == true)
		local hasTarget = st ~= nil and ((st.undercutQueue and #st.undercutQueue > 0) or st.cancelConfirm ~= nil)
		return (not isLegacy) and isAHOpensafe() and AHCancelTab.IsShown() and hasTarget
	end

	local function flushMarketUndercut()
		if ns.MarketScan and type(ns.MarketScan.FlushUndercutRefresh) == "function" then
			pcall(ns.MarketScan.FlushUndercutRefresh)
		end
	end

	local function makeCheckToggle(parent, label, onToggle)
		local btn = _G.CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
		btn:SetSize(20, 20)
		if ns.Theme and type(ns.Theme.SkinCheckButton) == "function" then
			pcall(ns.Theme.SkinCheckButton, btn)
		end
		local fs = btn.Text or btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", btn, "RIGHT", 3, 0)
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(false)
		applyFont(fs, 9.5, "semibold")
		fs:SetText(label)
		btn.labelFs = fs
		btn:SetScript("OnClick", function(self)
			if onToggle then onToggle(self:GetChecked() and true or false) end
		end)
		return btn
	end

	-- Forward declarations for renderers
	local layoutTopBar
	local renderLeftList
	local renderMarketOverview
	local renderUndercutQueue
	local renderHistoryView

	-----------------------------------------------------------------------------------------------
	-- UI Builders (Modular to stay far below Lua 5.1 local/upvalue caps)
	-----------------------------------------------------------------------------------------------

	local function buildTopBar(tabFrame)
		local W = UI.w
		local c = chrome()

		local topBar = _G.CreateFrame("Frame", nil, tabFrame)
		topBar:SetHeight(176)
		topBar:SetPoint("TOPLEFT", tabFrame, "TOPLEFT", 10, -10)
		topBar:SetPoint("TOPRIGHT", tabFrame, "TOPRIGHT", -10, -10)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			topBar.plate = ns.Theme.NineApple(topBar, "glass_r10",
				{ 0.020, 0.018, 0.016, 0.22 },
				{ 0.725, 0.541, 0.180, 0.72 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		end
		local topAccent = topBar:CreateTexture(nil, "ARTWORK", nil, 2)
		topAccent:SetPoint("TOPLEFT", topBar, "TOPLEFT", 2, -1)
		topAccent:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -2, -1)
		topAccent:SetHeight(2)
		W.topBar = topBar
		W.topBarTopAccent = topAccent
		AHCancelTab.topBar = topBar

		if topBar.HookScript then
			topBar:HookScript("OnSizeChanged", function()
				UI.lastTopBarW = -1
				if layoutTopBar then layoutTopBar() end
			end)
		end

		local div1 = topBar:CreateTexture(nil, "ARTWORK")
		div1:SetWidth(1)
		div1:SetPoint("TOP", topBar, "TOPLEFT", 290, -12)
		div1:SetPoint("BOTTOM", topBar, "BOTTOMLEFT", 290, 12)
		W.topDiv1 = div1

		local div2 = topBar:CreateTexture(nil, "ARTWORK")
		div2:SetWidth(1)
		div2:SetPoint("TOP", topBar, "TOPLEFT", 690, -12)
		div2:SetPoint("BOTTOM", topBar, "BOTTOMLEFT", 690, 12)
		W.topDiv2 = div2

		-- Zone 1: Selected Listing Inspector
		local z1 = _G.CreateFrame("Frame", nil, topBar)
		z1:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -10)
		z1:SetPoint("BOTTOMLEFT", topBar, "BOTTOMLEFT", 12, 10)
		z1:SetWidth(272)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			z1.plate = ns.Theme.NineApple(z1, "glass_r8",
				{ 0.045, 0.045, 0.048, 0.94 },
				{ 0.725, 0.541, 0.180, 0.88 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		end
		if c and c.DecorateObsidianWell then c.DecorateObsidianWell(z1, "glass_r8", 8) end
		W.zone1 = z1

		local eyebrow = z1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		eyebrow:SetPoint("TOPLEFT", z1, "TOPLEFT", 8, -6)
		eyebrow:SetWidth(256)
		eyebrow:SetHeight(14)
		eyebrow:SetJustifyH("LEFT")
		eyebrow:SetWordWrap(false)
		applyFont(eyebrow, 9, "semibold")
		eyebrow:SetText("SELECTED LISTING")
		W.z1Eyebrow = eyebrow

		local iconFrame = _G.CreateFrame("Button", nil, z1)
		iconFrame:SetSize(56, 56)
		iconFrame:SetPoint("TOPLEFT", z1, "TOPLEFT", 8, -26)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			iconFrame.plate = ns.Theme.NineApple(iconFrame, "glass_r8",
				{ 0.045, 0.045, 0.048, 0.98 },
				{ 0.725, 0.541, 0.180, 0.90 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
			iconFrame.qualRing = ns.Theme.NineApple(iconFrame, "glass_r8", false,
				{ 1.0, 1.0, 1.0, 0.0 },
				{ layer = "ARTWORK", strokeLayer = "ARTWORK", sub = 1, inset = 5, cornerSize = 3, noSpecular = true })
			iconFrame.qualRing:SetShown(false)
		end
		local tex = iconFrame:CreateTexture(nil, "ARTWORK", nil, 0)
		tex:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", 5, -5)
		tex:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -5, 5)
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		tex:SetTexture(ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark")
		iconFrame.tex = tex
		local sock = iconFrame:CreateTexture(nil, "ARTWORK", nil, 3)
		sock:SetAllPoints(iconFrame)
		sock:SetTexture(getGoblinAsset("socket"))
		iconFrame.socketTex = sock
		local cntFs = iconFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cntFs:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -5, 4)
		applyFont(cntFs, 10.5, "bold")
		iconFrame.countFs = cntFs
		W.z1Icon = iconFrame

		local titleFs = z1:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		titleFs:SetPoint("TOPLEFT", z1, "TOPLEFT", 72, -26)
		titleFs:SetWidth(190)
		titleFs:SetHeight(40)
		titleFs:SetJustifyH("LEFT")
		titleFs:SetJustifyV("TOP")
		titleFs:SetWordWrap(true)
		applyFont(titleFs, 12.5, "semibold")
		W.z1Title = titleFs

		local subFs = z1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		subFs:SetPoint("TOPLEFT", z1, "TOPLEFT", 8, -92)
		subFs:SetWidth(256)
		subFs:SetHeight(16)
		subFs:SetJustifyH("LEFT")
		subFs:SetWordWrap(false)
		applyFont(subFs, 10, "regular")
		W.z1Sub = subFs

		local metaFs = z1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		metaFs:SetPoint("TOPLEFT", subFs, "BOTTOMLEFT", 0, -4)
		metaFs:SetWidth(256)
		metaFs:SetHeight(16)
		metaFs:SetJustifyH("LEFT")
		metaFs:SetWordWrap(false)
		applyFont(metaFs, 9.5, "semibold")
		W.z1Meta = metaFs

		-- Zone 2: Scan / Cancel Next / Progress / Search / Filter Chips / Toggles
		local z2 = _G.CreateFrame("Frame", nil, topBar)
		z2:SetPoint("TOPLEFT", topBar, "TOPLEFT", 302, -10)
		z2:SetSize(376, 156)
		W.zone2 = z2

		local scanBtn = makeFramedBtn(z2, 126, 28, "Undercut Scan", 10.5)
		scanBtn:SetPoint("TOPLEFT", z2, "TOPLEFT", 0, 0)
		scanBtn:SetScript("OnClick", function()
			local eng = engine()
			if not eng then return end
			local st = eng.GetState()
			if st and st.scanning then
				eng.StopScan()
			else
				eng.StartScan()
			end
		end)
		addTip(scanBtn, "Undercut Scan", "Scan your active auctions prioritized by Gold at Risk. Click again to stop.")
		W.scanBtn = scanBtn
		AHCancelTab.scanBtn = scanBtn

		local cancelNextBtn = makeFramedBtn(z2, 148, 28, "Cancel Next [Space]", 10.5, { name = CANCEL_NEXT_BTN_NAME, useSkinArt = true })
		cancelNextBtn:SetPoint("LEFT", scanBtn, "RIGHT", 6, 0)
		cancelNextBtn:SetScript("OnClick", function()
			local eng = engine()
			if not eng then return end
			local st = eng.GetState()
			if st and st.cancelConfirm then
				eng.RequestCancel(st.cancelConfirm.auctionID, true)
			else
				eng.CancelNext()
			end
		end)
		addTip(cancelNextBtn, "Cancel Next Undercut (Space)", "Cancel the highest Gold-at-Risk undercut auction. Active-bid auctions are excluded from auto-cancel.")
		W.cancelNextBtn = cancelNextBtn
		AHCancelTab.cancelNextBtn = cancelNextBtn

		local refreshBtn = makeFramedBtn(z2, 74, 28, "Refresh", 10)
		refreshBtn:SetPoint("LEFT", cancelNextBtn, "RIGHT", 6, 0)
		refreshBtn:SetScript("OnClick", function()
			local eng = engine()
			if eng and eng.RefreshOwned then eng.RefreshOwned() end
		end)
		addTip(refreshBtn, "Refresh Owned Auctions", "Re-query your active auctions from the server and reset scan state.")
		W.refreshBtn = refreshBtn
		AHCancelTab.refreshBtn = refreshBtn

		-- Row 2: Progress bar
		local progTrack = _G.CreateFrame("Frame", nil, z2)
		progTrack:SetHeight(16)
		progTrack:SetPoint("TOPLEFT", z2, "TOPLEFT", 0, -34)
		progTrack:SetPoint("TOPRIGHT", z2, "TOPRIGHT", 0, -34)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			progTrack.plate = ns.Theme.NineApple(progTrack, "glass_r8",
				{ 0.042, 0.042, 0.046, 0.94 },
				{ 0.541, 0.451, 0.251, 0.74 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 4, noSpecular = true })
		end
		local progFill = progTrack:CreateTexture(nil, "ARTWORK", nil, 0)
		progFill:SetPoint("TOPLEFT", progTrack, "TOPLEFT", 2, -2)
		progFill:SetPoint("BOTTOMLEFT", progTrack, "BOTTOMLEFT", 2, 2)
		progFill:SetWidth(1)
		progFill:SetColorTexture(0.20, 0.72, 0.42, 0.80)
		progFill:Hide()
		local progFs = progTrack:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		progFs:SetAllPoints(progTrack)
		progFs:SetJustifyH("CENTER")
		progFs:SetJustifyV("MIDDLE")
		applyFont(progFs, 9, "semibold")
		progFs:SetText("Ready")
		W.progTrack = progTrack
		W.progFill = progFill
		W.progFs = progFs

		-- Row 3: Search EditBox (HookEditBoxForSpace)
		local searchBox = _G.CreateFrame("EditBox", "MerchantMasterAHCancelSearchBox", z2)
		searchBox:SetHeight(24)
		searchBox:SetPoint("TOPLEFT", z2, "TOPLEFT", 0, -56)
		searchBox:SetPoint("TOPRIGHT", z2, "TOPRIGHT", -52, -56)
		if searchBox.SetAutoFocus then searchBox:SetAutoFocus(false) end
		if searchBox.SetJustifyH then searchBox:SetJustifyH("LEFT") end
		if searchBox.SetTextInsets then searchBox:SetTextInsets(8, 8, 0, 0) end
		applyFont(searchBox, 10.5, "regular")
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			searchBox.plate = ns.Theme.NineApple(searchBox, "glass_r8",
				{ 0.042, 0.042, 0.046, 0.95 },
				{ 0.541, 0.451, 0.251, 0.82 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		end
		if searchBox.SetTextColor then searchBox:SetTextColor(1, 1, 1, 1) end
		searchBox:SetScript("OnEscapePressed", function(self) if self.ClearFocus then self:ClearFocus() end end)
		searchBox:SetScript("OnEnterPressed", function(self) if self.ClearFocus then self:ClearFocus() end end)
		searchBox:SetScript("OnTextChanged", function(self)
			local eng = engine()
			if eng and eng.SetSearchText then
				eng.SetSearchText(self:GetText() or "")
			end
		end)
		if c and type(c.HookEditBoxForSpace) == "function" then
			c.HookEditBoxForSpace(searchBox, AHCancelTab.SyncSpaceBinding)
		end
		W.searchBox = searchBox
		AHCancelTab.searchBox = searchBox

		local clearSearchBtn = makeFramedBtn(z2, 46, 24, "Clear", 9.5)
		clearSearchBtn:SetPoint("LEFT", searchBox, "RIGHT", 6, 0)
		clearSearchBtn:SetScript("OnClick", function()
			searchBox:SetText("")
			if searchBox.ClearFocus then searchBox:ClearFocus() end
			local eng = engine()
			if eng and eng.SetSearchText then eng.SetSearchText("") end
		end)
		W.clearSearchBtn = clearSearchBtn

		-- Row 4: Filter Chips
		local chipRow = _G.CreateFrame("Frame", nil, z2)
		chipRow:SetHeight(24)
		chipRow:SetPoint("TOPLEFT", z2, "TOPLEFT", 0, -88)
		chipRow:SetPoint("TOPRIGHT", z2, "TOPRIGHT", 0, -88)
		W.chipRow = chipRow
		W.filterChips = {}
		for idx = 1, #FILTER_SPECS do
			local spec = FILTER_SPECS[idx]
			local chip = (c and c.BuildSubTabButton) and c.BuildSubTabButton(chipRow, spec.label, 68)
				or makeFramedBtn(chipRow, 68, 22, spec.label, 9)
			chip:SetHeight(22)
			chip._filterKey = spec.key
			if idx == 1 then
				chip:SetPoint("LEFT", chipRow, "LEFT", 0, 0)
			else
				chip:SetPoint("LEFT", W.filterChips[idx - 1], "RIGHT", 4, 0)
			end
			chip:SetScript("OnClick", function()
				if searchBox.ClearFocus then searchBox:ClearFocus() end
				local eng = engine()
				if eng and eng.SetFilter then eng.SetFilter(spec.key) end
			end)
			W.filterChips[idx] = chip
		end
		AHCancelTab.filterChips = W.filterChips

		-- Row 5: Safety & Speed Toggles
		local toggleRow = _G.CreateFrame("Frame", nil, z2)
		toggleRow:SetHeight(24)
		toggleRow:SetPoint("BOTTOMLEFT", z2, "BOTTOMLEFT", 0, 4)
		toggleRow:SetPoint("BOTTOMRIGHT", z2, "BOTTOMRIGHT", 0, 4)
		W.toggleRow = toggleRow

		local skipAltsCheck = makeCheckToggle(toggleRow, "Skip Own Alts", function(checked)
			local eng = engine()
			if eng and eng.SetOption then eng.SetOption("skipOwnAlts", checked) end
		end)
		skipAltsCheck:SetPoint("LEFT", toggleRow, "LEFT", 0, 0)
		addTip(skipAltsCheck, "Skip Own Alts", "Exclude auctions undercut only by your own alts from auto Cancel Next.")
		W.skipAltsCheck = skipAltsCheck
		AHCancelTab.skipAltsCheck = skipAltsCheck

		local oneClickCheck = makeCheckToggle(toggleRow, "1-Click Row Cancel", function(checked)
			local eng = engine()
			if eng and eng.SetOption then eng.SetOption("oneClickRowCancel", checked) end
		end)
		oneClickCheck:SetPoint("LEFT", skipAltsCheck, "RIGHT", 118, 0)
		addTip(oneClickCheck, "1-Click Row Cancel (Session Only)", "Resets OFF when AH closes. Left-Click a row to cancel immediately; Right-Click to inspect. Freezes row scrolling while hovered so safe rows never jump under cursor.")
		W.oneClickCheck = oneClickCheck
		AHCancelTab.oneClickCheck = oneClickCheck

		-- Zone 3: Gold-at-Risk & Portfolio Summary Card
		local z3 = _G.CreateFrame("Frame", nil, topBar)
		z3:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -12, -10)
		z3:SetPoint("BOTTOMRIGHT", topBar, "BOTTOMRIGHT", -12, 10)
		z3:SetWidth(298)
		W.zone3 = z3

		local riskBar = _G.CreateFrame("Frame", nil, z3)
		riskBar:SetPoint("TOPLEFT", z3, "TOPLEFT", 0, 0)
		riskBar:SetPoint("TOPRIGHT", z3, "TOPRIGHT", 0, 0)
		riskBar:SetHeight(24)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			riskBar.plate = ns.Theme.NineApple(riskBar, "glass_r8",
				{ 0.045, 0.045, 0.048, 0.94 },
				{ 0.725, 0.541, 0.180, 0.74 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		end
		if c and c.DecorateObsidianWell then c.DecorateObsidianWell(riskBar, "glass_r8", 6) end
		local riskLbl = riskBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		riskLbl:SetPoint("LEFT", riskBar, "LEFT", 8, 0)
		applyFont(riskLbl, 10, "semibold")
		riskLbl:SetText("Gold at Risk")
		local riskVal = riskBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		riskVal:SetPoint("RIGHT", riskBar, "RIGHT", -8, 0)
		riskVal:SetJustifyH("RIGHT")
		applyFont(riskVal, 10, "bold")
		W.riskBar, W.riskLbl, W.riskVal = riskBar, riskLbl, riskVal

		local onSaleBar = _G.CreateFrame("Frame", nil, z3)
		onSaleBar:SetPoint("TOPLEFT", z3, "TOPLEFT", 0, -28)
		onSaleBar:SetPoint("TOPRIGHT", z3, "TOPRIGHT", 0, -28)
		onSaleBar:SetHeight(24)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			onSaleBar.plate = ns.Theme.NineApple(onSaleBar, "glass_r8",
				{ 0.045, 0.045, 0.048, 0.94 },
				{ 0.541, 0.451, 0.251, 0.74 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		end
		if c and c.DecorateObsidianWell then c.DecorateObsidianWell(onSaleBar, "glass_r8", 6) end
		local onSaleLbl = onSaleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		onSaleLbl:SetPoint("LEFT", onSaleBar, "LEFT", 8, 0)
		applyFont(onSaleLbl, 10, "semibold")
		onSaleLbl:SetText("Total On Sale")
		local onSaleVal = onSaleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		onSaleVal:SetPoint("RIGHT", onSaleBar, "RIGHT", -8, 0)
		onSaleVal:SetJustifyH("RIGHT")
		applyFont(onSaleVal, 10, "semibold")
		W.onSaleBar, W.onSaleLbl, W.onSaleVal = onSaleBar, onSaleLbl, onSaleVal

		local sumCard = _G.CreateFrame("Frame", nil, z3)
		sumCard:SetPoint("TOPLEFT", z3, "TOPLEFT", 0, -56)
		sumCard:SetPoint("BOTTOMRIGHT", z3, "BOTTOMRIGHT", 0, 0)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			sumCard.plate = ns.Theme.NineApple(sumCard, "glass_r8",
				{ 0.120, 0.086, 0.038, 0.96 },
				{ 0.753, 0.565, 0.180, 0.92 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		end
		local kpiBg = sumCard:CreateTexture(nil, "BACKGROUND", nil, 1)
		kpiBg:SetPoint("TOPLEFT", sumCard, "TOPLEFT", 1, -1)
		kpiBg:SetPoint("BOTTOMRIGHT", sumCard, "BOTTOMRIGHT", -1, 1)
		kpiBg:SetTexture(getGoblinAsset("kpi_bg"))
		kpiBg:SetVertexColor(1.0, 0.90, 0.68, 0.92)
		sumCard.kpiBgTex = kpiBg
		local bronzeGrad = sumCard:CreateTexture(nil, "BACKGROUND", nil, 2)
		bronzeGrad:SetPoint("TOPLEFT", sumCard, "TOPLEFT", 1, -4)
		bronzeGrad:SetPoint("BOTTOMRIGHT", sumCard, "BOTTOMRIGHT", -1, 1)
		sumCard.bronzeGrad = bronzeGrad
		W.sumCard = sumCard

		local function mkSumRow(yOff, lblTxt, bold)
			local l = sumCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			l:SetPoint("TOPLEFT", sumCard, "TOPLEFT", 8, yOff)
			l:SetHeight(16)
			l:SetJustifyH("LEFT")
			applyFont(l, bold and 10.5 or 10, bold and "bold" or "semibold")
			l:SetText(lblTxt)
			local v = sumCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			v:SetPoint("TOPRIGHT", sumCard, "TOPRIGHT", -8, yOff)
			v:SetPoint("LEFT", l, "RIGHT", 4, 0)
			v:SetHeight(16)
			v:SetJustifyH("RIGHT")
			applyFont(v, bold and 10.5 or 10, bold and "bold" or "semibold")
			return l, v
		end
		W.sumUcLbl, W.sumUcVal = mkSumRow(-8, "Undercut", false)
		W.sumAltLbl, W.sumAltVal = mkSumRow(-28, "Own Alt / Safe", false)
		W.sumPendLbl, W.sumPendVal = mkSumRow(-48, "Pending Sales", false)
		local sumSep = sumCard:CreateTexture(nil, "ARTWORK")
		sumSep:SetHeight(1)
		sumSep:SetPoint("TOPLEFT", sumCard, "TOPLEFT", 8, -70)
		sumSep:SetPoint("TOPRIGHT", sumCard, "TOPRIGHT", -8, -70)
		W.sumSep = sumSep
		W.sumCanLbl, W.sumCanVal = mkSumRow(-76, "Canceled (Session)", true)
	end

	local function buildLeftListingsPane(tabFrame, noticeBar)
		local W = UI.w
		local c = chrome()

		local pane = _G.CreateFrame("Frame", nil, tabFrame)
		pane:SetWidth(234)
		pane:SetPoint("TOPLEFT", noticeBar, "BOTTOMLEFT", 0, -6)
		pane:SetPoint("BOTTOMLEFT", tabFrame, "BOTTOMLEFT", 10, 10)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			pane.plate = ns.Theme.NineApple(pane, "glass_r10",
				{ 0.045, 0.045, 0.048, 0.94 },
				{ 0.725, 0.541, 0.180, 0.80 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		end
		if c and c.DecorateObsidianWell then c.DecorateObsidianWell(pane, "glass_r10", 8) end
		W.leftPane = pane
		AHCancelTab.leftPane = pane

		local hdrBg = pane:CreateTexture(nil, "BACKGROUND", nil, 3)
		hdrBg:SetPoint("TOPLEFT", pane, "TOPLEFT", 2, -2)
		hdrBg:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -2, -2)
		hdrBg:SetHeight(22)
		W.leftHdrBg = hdrBg

		local hdrSep = pane:CreateTexture(nil, "ARTWORK", nil, 2)
		hdrSep:SetPoint("TOPLEFT", hdrBg, "BOTTOMLEFT", 0, 0)
		hdrSep:SetPoint("TOPRIGHT", hdrBg, "BOTTOMRIGHT", 0, 0)
		hdrSep:SetHeight(1)
		W.leftHdrSep = hdrSep

		local hdrFs = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hdrFs:SetPoint("LEFT", hdrBg, "LEFT", 8, 0)
		applyFont(hdrFs, 10, "semibold")
		hdrFs:SetText("ACTIVE LISTINGS")
		W.leftHdrFs = hdrFs

		local cntFs = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cntFs:SetPoint("RIGHT", hdrBg, "RIGHT", -8, 0)
		applyFont(cntFs, 9.5, "semibold")
		W.leftCntFs = cntFs

		local area = _G.CreateFrame("Frame", nil, pane)
		area:SetPoint("TOPLEFT", pane, "TOPLEFT", 6, -28)
		area:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -6, 6)
		W.leftArea = area
		AHCancelTab.leftArea = area

		local emptyFs = area:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		emptyFs:SetPoint("CENTER", area, "CENTER", 0, 0)
		emptyFs:SetWidth(200)
		emptyFs:SetJustifyH("CENTER")
		emptyFs:SetWordWrap(true)
		applyFont(emptyFs, 10, "regular")
		emptyFs:SetText("No active auctions match filter.")
		emptyFs:Hide()
		W.leftEmptyFs = emptyFs

		local function setLeftScroll(newOff)
			local eng = engine()
			local st = eng and eng.GetState() or ST.emptyTbl
			local rows = (UI.hoverFreezeActive and UI.frozenRows) or st.filteredRows or ST.emptyTbl
			local vis = getVisibleRowCount(area, LEFT_ROW_H, LEFT_VISIBLE_ROWS, 3)
			local maxOff = math.max(0, #rows - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == UI.leftScrollOffset then return end
			UI.leftScrollOffset = clamped
			if renderLeftList then renderLeftList(st, isLightTheme(), true) end
		end
		local function stepLeftScroll(delta)
			setLeftScroll(UI.leftScrollOffset - (delta > 0 and 1 or -1))
		end
		if area.EnableMouseWheel then area:EnableMouseWheel(true) end
		area:SetScript("OnMouseWheel", function(_, delta) stepLeftScroll(delta) end)
		W.leftScroll = makeLightScrollbar(area, stepLeftScroll, setLeftScroll)

		local rows = {}
		for i = 1, LEFT_VISIBLE_ROWS do
			local r = _G.CreateFrame("Button", nil, area)
			r:SetHeight(LEFT_ROW_H)
			r:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -((i - 1) * LEFT_ROW_H))
			r:SetPoint("TOPRIGHT", area, "TOPRIGHT", -8, -((i - 1) * LEFT_ROW_H))
			if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end

			r.bg = r:CreateTexture(nil, "BACKGROUND", nil, 0)
			r.bg:SetAllPoints()

			r.hoverTex = r:CreateTexture(nil, "ARTWORK", nil, 1)
			r.hoverTex:SetAllPoints()
			r.hoverTex:SetColorTexture(ST.hoverNormal[1], ST.hoverNormal[2], ST.hoverNormal[3], ST.hoverNormal[4])
			r.hoverTex:Hide()

			r.icon = r:CreateTexture(nil, "ARTWORK", nil, 0)
			r.icon:SetSize(18, 18)
			r.icon:SetPoint("LEFT", r, "LEFT", 3, 0)
			r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			r.cancelBtn = makeFramedBtn(r, 24, 20, "X", 9)
			r.cancelBtn:SetPoint("RIGHT", r, "RIGHT", -2, 0)
			r.cancelBtn:SetScript("OnClick", function()
				if r._auctionID then
					handleCancelClick(r._auctionID)
				end
			end)

			r.statusFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.statusFs:SetPoint("RIGHT", r.cancelBtn, "LEFT", -4, 0)
			r.statusFs:SetWidth(30)
			r.statusFs:SetJustifyH("RIGHT")
			r.statusFs:SetWordWrap(false)
			applyFont(r.statusFs, 8.5, "bold")

			r.nameFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.nameFs:SetPoint("LEFT", r.icon, "RIGHT", 4, 4)
			r.nameFs:SetPoint("RIGHT", r.statusFs, "LEFT", -3, 4)
			r.nameFs:SetJustifyH("LEFT")
			r.nameFs:SetWordWrap(false)
			applyFont(r.nameFs, 9.5, "semibold")

			r.priceFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.priceFs:SetPoint("LEFT", r.icon, "RIGHT", 4, -6)
			r.priceFs:SetPoint("RIGHT", r.statusFs, "LEFT", -3, -6)
			r.priceFs:SetJustifyH("LEFT")
			r.priceFs:SetWordWrap(false)
			applyFont(r.priceFs, 8.5, "regular")

			r:SetScript("OnClick", function(self, btn)
				local aid = self._auctionID
				if not aid then return end
				if W.searchBox and W.searchBox.ClearFocus then W.searchBox:ClearFocus() end
				local eng = engine()
				local st = eng and eng.GetState() or nil
				local oneClick = st and st.options and st.options.oneClickRowCancel == true
				if oneClick then
					if btn == "RightButton" then
						AHCancelTab.InspectAuction(aid)
					else
						handleCancelClick(aid)
					end
				else
					if (_G.IsShiftKeyDown and _G.IsShiftKeyDown() == true) and btn ~= "RightButton" then
						handleCancelClick(aid)
					else
						AHCancelTab.InspectAuction(aid)
					end
				end
			end)

			r:SetScript("OnEnter", function(self)
				if not self._rowData then return end
				local eng = engine()
				local st = eng and eng.GetState() or nil
				local oneClick = st and st.options and st.options.oneClickRowCancel == true
				local col = oneClick and ST.hoverOneClick or ST.hoverNormal
				self.hoverTex:SetColorTexture(col[1], col[2], col[3], col[4])
				self.hoverTex:Show()
				if oneClick then
					-- Hover-pinned scroll freeze: snapshot current visible order so safe rows never jump under cursor
					if not UI.hoverFreezeActive then
						UI.hoverFreezeActive = true
						local src = (st and st.filteredRows) or ST.emptyTbl
						local snap = {}
						for k = 1, #src do snap[k] = src[k] end
						UI.frozenRows = snap
					end
				end
			end)

			r:SetScript("OnLeave", function(self)
				self.hoverTex:Hide()
				if UI.hoverFreezeActive then
					if W.leftArea and W.leftArea.IsMouseOver and W.leftArea:IsMouseOver() then
						return
					end
					UI.hoverFreezeActive = false
					UI.frozenRows = nil
					if UI.deferredRender then
						UI.deferredRender = false
						AHCancelTab.Render()
					end
				end
			end)

			r:Hide()
			rows[i] = r
		end
		if W.leftArea and W.leftArea.SetScript then
			W.leftArea:SetScript("OnLeave", function(self)
				if UI.hoverFreezeActive and not (self.IsMouseOver and self:IsMouseOver()) then
					UI.hoverFreezeActive = false
					UI.frozenRows = nil
					if UI.deferredRender then
						UI.deferredRender = false
						AHCancelTab.Render()
					end
				end
			end)
		end
		W.leftRows = rows
		AHCancelTab.leftRows = rows
	end

	local function buildRightPane(tabFrame, leftPane)
		local W = UI.w
		local c = chrome()

		local box = _G.CreateFrame("Frame", nil, tabFrame)
		box:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", 10, 0)
		box:SetPoint("BOTTOMRIGHT", tabFrame, "BOTTOMRIGHT", -10, 38)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			box.plate = ns.Theme.NineApple(box, "glass_r10",
				{ 0.045, 0.045, 0.048, 0.95 },
				{ 0.725, 0.541, 0.180, 0.80 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		end
		if c and c.DecorateObsidianWell then c.DecorateObsidianWell(box, "glass_r10", 8) end
		W.rightBox = box
		AHCancelTab.rightBox = box

		local function makeViewHdr(parent, h)
			local bg = parent:CreateTexture(nil, "BACKGROUND", nil, 3)
			bg:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, -2)
			bg:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -2, -2)
			bg:SetHeight(h or 22)
			local sep = parent:CreateTexture(nil, "ARTWORK", nil, 2)
			sep:SetPoint("TOPLEFT", bg, "BOTTOMLEFT", 0, 0)
			sep:SetPoint("TOPRIGHT", bg, "BOTTOMRIGHT", 0, 0)
			sep:SetHeight(1)
			return bg, sep
		end

		-- Sub-tab 1: Market Overview (Zero-Query Order Book from marketByQuerySig)
		local mView = _G.CreateFrame("Frame", nil, box)
		mView:SetAllPoints(box)
		W.marketView = mView
		W.mHdrBg, W.mHdrSep = makeViewHdr(mView, 22)

		local mHdrFs = mView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		mHdrFs:SetPoint("LEFT", W.mHdrBg, "LEFT", 10, 0)
		mHdrFs:SetPoint("RIGHT", W.mHdrBg, "RIGHT", -10, 0)
		mHdrFs:SetJustifyH("LEFT")
		applyFont(mHdrFs, 9.5, "semibold")
		W.mHdrFs = mHdrFs
		AHCancelTab.mHdrFs = mHdrFs

		local mArea = _G.CreateFrame("Frame", nil, mView)
		mArea:SetPoint("TOPLEFT", mView, "TOPLEFT", 10, -28)
		mArea:SetPoint("BOTTOMRIGHT", mView, "BOTTOMRIGHT", -10, 6)
		W.marketArea = mArea

		local mEmptyFs = mArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		mEmptyFs:SetPoint("CENTER", mArea, "CENTER", 0, 0)
		mEmptyFs:SetJustifyH("CENTER")
		applyFont(mEmptyFs, 10.5, "semibold")
		mEmptyFs:Hide()
		W.marketEmptyFs = mEmptyFs

		local function setMarketScroll(newOff)
			local eng = engine()
			local st = eng and eng.GetState() or ST.emptyTbl
			local sel = st.selectedRow
			local rungs = (sel and st.marketByQuerySig and st.marketByQuerySig[sel.queryKeySig]) or ST.emptyTbl
			local vis = getVisibleRowCount(mArea, MARKET_ROW_H, MARKET_VISIBLE_ROWS, 3)
			local maxOff = math.max(0, #rungs - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == UI.marketScrollOffset then return end
			UI.marketScrollOffset = clamped
			if renderMarketOverview then renderMarketOverview(st, isLightTheme()) end
		end
		if mArea.EnableMouseWheel then mArea:EnableMouseWheel(true) end
		mArea:SetScript("OnMouseWheel", function(_, d) setMarketScroll(UI.marketScrollOffset - (d > 0 and 1 or -1)) end)
		W.marketScroll = makeLightScrollbar(mArea, function(d) setMarketScroll(UI.marketScrollOffset - (d > 0 and 1 or -1)) end, setMarketScroll)

		local mRows = {}
		for i = 1, MARKET_VISIBLE_ROWS do
			local mr = _G.CreateFrame("Frame", nil, mArea)
			mr:SetHeight(MARKET_ROW_H)
			mr:SetPoint("TOPLEFT", mArea, "TOPLEFT", 0, -((i - 1) * MARKET_ROW_H))
			mr:SetPoint("TOPRIGHT", mArea, "TOPRIGHT", 0, -((i - 1) * MARKET_ROW_H))
			mr.bg = mr:CreateTexture(nil, "BACKGROUND", nil, 0)
			mr.bg:SetAllPoints()
			mr.depthBar = mr:CreateTexture(nil, "BACKGROUND", nil, 1)
			mr.depthBar:SetPoint("TOPRIGHT", mr, "TOPRIGHT", 0, -1)
			mr.depthBar:SetPoint("BOTTOMRIGHT", mr, "BOTTOMRIGHT", 0, 1)
			mr.depthBar:SetWidth(1)
			mr.depthBar:Hide()

			local function mkCell(x, w, align)
				local fs = mr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				fs:SetPoint("LEFT", mr, "LEFT", x, 0)
				fs:SetWidth(w)
				fs:SetJustifyH(align or "LEFT")
				fs:SetWordWrap(false)
				applyFont(fs, 10, "regular")
				return fs
			end
			mr.cPrice = mkCell(6, 130, "RIGHT")
			mr.cQty = mkCell(148, 72, "RIGHT")
			mr.cOwner = mkCell(232, 136, "LEFT")
			mr.cTag = mkCell(374, 96, "RIGHT")
			mr:Hide()
			mRows[i] = mr
		end
		W.marketRows = mRows
		AHCancelTab.marketRows = mRows

		-- Sub-tab 2: Undercut Queue
		local qView = _G.CreateFrame("Frame", nil, box)
		qView:SetAllPoints(box)
		qView:Hide()
		W.queueView = qView
		W.qHdrBg, W.qHdrSep = makeViewHdr(qView, 22)

		local qHdrFs = qView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qHdrFs:SetPoint("LEFT", W.qHdrBg, "LEFT", 10, 0)
		qHdrFs:SetPoint("RIGHT", W.qHdrBg, "RIGHT", -10, 0)
		qHdrFs:SetJustifyH("LEFT")
		applyFont(qHdrFs, 9.5, "semibold")
		W.qHdrFs = qHdrFs

		local qArea = _G.CreateFrame("Frame", nil, qView)
		qArea:SetPoint("TOPLEFT", qView, "TOPLEFT", 10, -28)
		qArea:SetPoint("BOTTOMRIGHT", qView, "BOTTOMRIGHT", -10, 6)
		W.queueArea = qArea

		local qEmptyFs = qArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qEmptyFs:SetPoint("CENTER", qArea, "CENTER", 0, 0)
		qEmptyFs:SetJustifyH("CENTER")
		applyFont(qEmptyFs, 10.5, "regular")
		qEmptyFs:SetText("No actionable undercuts queued. Run Undercut Scan.")
		qEmptyFs:Hide()
		W.queueEmptyFs = qEmptyFs

		local function setQueueScroll(newOff)
			local eng = engine()
			local st = eng and eng.GetState() or ST.emptyTbl
			local list = st.undercutQueue or ST.emptyTbl
			local vis = getVisibleRowCount(qArea, QUEUE_ROW_H, QUEUE_VISIBLE_ROWS, 3)
			local maxOff = math.max(0, #list - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == UI.queueScrollOffset then return end
			UI.queueScrollOffset = clamped
			if renderUndercutQueue then renderUndercutQueue(st, isLightTheme()) end
		end
		if qArea.EnableMouseWheel then qArea:EnableMouseWheel(true) end
		qArea:SetScript("OnMouseWheel", function(_, d) setQueueScroll(UI.queueScrollOffset - (d > 0 and 1 or -1)) end)
		W.queueScroll = makeLightScrollbar(qArea, function(d) setQueueScroll(UI.queueScrollOffset - (d > 0 and 1 or -1)) end, setQueueScroll)

		local qRows = {}
		for i = 1, QUEUE_VISIBLE_ROWS do
			local qr = _G.CreateFrame("Button", nil, qArea)
			qr:SetHeight(QUEUE_ROW_H)
			qr:SetPoint("TOPLEFT", qArea, "TOPLEFT", 0, -((i - 1) * QUEUE_ROW_H))
			qr:SetPoint("TOPRIGHT", qArea, "TOPRIGHT", 0, -((i - 1) * QUEUE_ROW_H))
			qr.bg = qr:CreateTexture(nil, "BACKGROUND", nil, 0)
			qr.bg:SetAllPoints()

			qr.icon = qr:CreateTexture(nil, "ARTWORK")
			qr.icon:SetSize(20, 20)
			qr.icon:SetPoint("LEFT", qr, "LEFT", 4, 0)
			qr.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			qr.cancelBtn = makeFramedBtn(qr, 68, 20, "Cancel", 9)
			qr.cancelBtn:SetPoint("RIGHT", qr, "RIGHT", -2, 0)
			qr.cancelBtn:SetScript("OnClick", function()
				if qr._auctionID then handleCancelClick(qr._auctionID) end
			end)

			qr.riskFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			qr.riskFs:SetPoint("RIGHT", qr.cancelBtn, "LEFT", -8, 0)
			qr.riskFs:SetWidth(96)
			qr.riskFs:SetJustifyH("RIGHT")
			qr.riskFs:SetWordWrap(false)
			applyFont(qr.riskFs, 9.5, "semibold")

			qr.priceFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			qr.priceFs:SetPoint("RIGHT", qr.riskFs, "LEFT", -8, 0)
			qr.priceFs:SetWidth(120)
			qr.priceFs:SetJustifyH("RIGHT")
			qr.priceFs:SetWordWrap(false)
			applyFont(qr.priceFs, 9.5, "regular")

			qr.nameFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			qr.nameFs:SetPoint("LEFT", qr.icon, "RIGHT", 6, 0)
			qr.nameFs:SetPoint("RIGHT", qr.priceFs, "LEFT", -6, 0)
			qr.nameFs:SetJustifyH("LEFT")
			qr.nameFs:SetWordWrap(false)
			applyFont(qr.nameFs, 10, "semibold")

			qr:SetScript("OnClick", function(self)
				if self._auctionID then AHCancelTab.InspectAuction(self._auctionID) end
			end)
			qr:Hide()
			qRows[i] = qr
		end
		W.queueRows = qRows
		AHCancelTab.queueRows = qRows

		-- Sub-tab 3: History (7d Trend + Mini Sparkline + Daily Sold / Listed)
		local hView = _G.CreateFrame("Frame", nil, box)
		hView:SetAllPoints(box)
		hView:Hide()
		W.historyView = hView
		W.hHdrBg, W.hHdrSep = makeViewHdr(hView, 24)

		local hSpark = _G.CreateFrame("Frame", nil, hView)
		hSpark:SetSize(112, 18)
		hSpark:SetPoint("TOPRIGHT", hView, "TOPRIGHT", -12, -5)
		hSpark.baseline = hSpark:CreateTexture(nil, "BACKGROUND", nil, 0)
		hSpark.baseline:SetPoint("BOTTOMLEFT", hSpark, "BOTTOMLEFT", 0, 0)
		hSpark.baseline:SetPoint("BOTTOMRIGHT", hSpark, "BOTTOMRIGHT", 0, 0)
		hSpark.baseline:SetHeight(1)
		hSpark.baseline:SetColorTexture(1, 1, 1, 0.22)
		hSpark.bars = {}
		for bi = 1, 16 do
			local bar = hSpark:CreateTexture(nil, "ARTWORK", nil, 1)
			bar:SetSize(5, 4)
			bar:Hide()
			hSpark.bars[bi] = bar
		end
		hSpark:Hide()
		W.historySpark = hSpark

		local hSumFs = hView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hSumFs:SetPoint("TOPLEFT", hView, "TOPLEFT", 12, -8)
		hSumFs:SetPoint("RIGHT", hSpark, "LEFT", -10, 0)
		hSumFs:SetJustifyH("LEFT")
		hSumFs:SetWordWrap(false)
		applyFont(hSumFs, 9.5, "semibold")
		W.historySumFs = hSumFs

		local hArea = _G.CreateFrame("Frame", nil, hView)
		hArea:SetPoint("TOPLEFT", hView, "TOPLEFT", 10, -34)
		hArea:SetPoint("BOTTOMRIGHT", hView, "BOTTOMRIGHT", -10, 6)
		W.historyArea = hArea

		local hEmptyFs = hArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hEmptyFs:SetPoint("CENTER", hArea, "CENTER", 0, 0)
		hEmptyFs:SetJustifyH("CENTER")
		applyFont(hEmptyFs, 10.5, "regular")
		hEmptyFs:Hide()
		W.historyEmptyFs = hEmptyFs

		local hRows = {}
		for i = 1, HISTORY_VISIBLE_ROWS do
			local hr = _G.CreateFrame("Frame", nil, hArea)
			hr:SetHeight(HISTORY_ROW_H)
			hr:SetPoint("TOPLEFT", hArea, "TOPLEFT", 0, -((i - 1) * HISTORY_ROW_H))
			hr:SetPoint("TOPRIGHT", hArea, "TOPRIGHT", 0, -((i - 1) * HISTORY_ROW_H))
			hr.bg = hr:CreateTexture(nil, "BACKGROUND")
			hr.bg:SetAllPoints()
			local function mk(x, w, align)
				local fs = hr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				fs:SetPoint("LEFT", hr, "LEFT", x, 0)
				fs:SetWidth(w)
				fs:SetJustifyH(align or "LEFT")
				fs:SetWordWrap(false)
				applyFont(fs, 10, "regular")
				return fs
			end
			hr.c1 = mk(4, 72, "LEFT")
			hr.c2 = mk(82, 134, "RIGHT")
			hr.c3 = mk(224, 72, "RIGHT")
			hr.c4 = mk(304, 96, "RIGHT")
			hr:Hide()
			hRows[i] = hr
		end
		W.historyRows = hRows
		AHCancelTab.historyRows = hRows

		-- Bottom 3 Mini-Tabs beneath Right Panel
		W.subTabBtns = {}
		for idx = 1, #SUBTAB_SPECS do
			local spec = SUBTAB_SPECS[idx]
			local b = (c and c.BuildSubTabButton) and c.BuildSubTabButton(tabFrame, spec.label, spec.w)
				or makeFramedBtn(tabFrame, spec.w, 24, spec.label, 10)
			if idx == 1 then
				b:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 6, -4)
			else
				b:SetPoint("LEFT", W.subTabBtns[SUBTAB_SPECS[idx - 1].key], "RIGHT", 6, 0)
			end
			b:SetScript("OnClick", function()
				if W.searchBox and W.searchBox.ClearFocus then W.searchBox:ClearFocus() end
				AHCancelTab.SetSubTab(spec.key)
			end)
			W.subTabBtns[spec.key] = b
		end
		AHCancelTab.subTabBtns = W.subTabBtns
	end

	local function buildUI()
		if UI.initialized then return end
		UI.initialized = true

		local ahf = _G.AuctionHouseFrame
		local parentFrame = isWidgetFrame(ahf) and ahf or _G.UIParent
		local tabFrame = _G.CreateFrame("Frame", "MerchantMasterAHCancelTabFrame", parentFrame)
		tabFrame:SetSize(784, 486)
		tabFrame:Hide()
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			tabFrame.bgPlate = ns.Theme.NineApple(tabFrame, "glass_r12",
				{ 0.03, 0.08, 0.05, 0.94 },
				{ 0.83, 0.64, 0.24, 0.72 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 10, noSpecular = true })
		end
		UI.tabFrame = tabFrame
		AHCancelTab.frame = tabFrame

		buildTopBar(tabFrame)

		local c = chrome()
		local noticeBar, noticeFs
		if c and type(c.BuildNoticeBanner) == "function" then
			noticeBar, noticeFs = c.BuildNoticeBanner(tabFrame, UI.w.topBar)
		else
			noticeBar = _G.CreateFrame("Frame", nil, tabFrame)
			noticeBar:SetHeight(20)
			noticeBar:SetPoint("TOPLEFT", UI.w.topBar, "BOTTOMLEFT", 0, -4)
			noticeBar:SetPoint("TOPRIGHT", UI.w.topBar, "BOTTOMRIGHT", 0, -4)
			noticeFs = noticeBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			noticeFs:SetAllPoints(noticeBar)
		end
		UI.w.noticeBar = noticeBar
		UI.w.noticeFs = noticeFs
		AHCancelTab.noticeBar = noticeBar
		AHCancelTab.noticeFs = noticeFs

		buildLeftListingsPane(tabFrame, noticeBar)
		buildRightPane(tabFrame, UI.w.leftPane)

		if ns.Theme and ns.Theme.RegisterWidget then
			ns.Theme.RegisterWidget(tabFrame, function()
				UI.lastChromeKey = nil
				if AHCancelTab.IsShown() then
					AHCancelTab.Render()
				elseif tabFrame then
					tabFrame._mmRenderDirty = true
				end
			end)
		end
		if ns.Theme and type(ns.Theme.OnCurrencyChanged) == "function" then
			ns.Theme.OnCurrencyChanged(function()
				if AHCancelTab.IsShown() then
					AHCancelTab.RefreshCurrency()
				elseif tabFrame then
					tabFrame._mmRenderDirty = true
				end
			end)
		end
	end

	-----------------------------------------------------------------------------------------------
	-- Layout & Static Chrome Painting
	-----------------------------------------------------------------------------------------------

	layoutTopBar = function()
		local W = UI.w
		if not (W.topBar and W.zone1 and W.zone2 and W.zone3) then return end
		local rawW = (W.topBar.GetWidth and W.topBar:GetWidth()) or 0
		if rawW < 600 then
			local ahf = _G.AuctionHouseFrame
			local ahfW = (ahf and ahf.GetWidth and ahf:GetWidth()) or 0
			if ahfW >= 640 then
				rawW = ahfW - 32
			else
				local tw = (UI.tabFrame and UI.tabFrame.GetWidth and UI.tabFrame:GetWidth()) or 784
				rawW = math.max(764, tw - 20)
			end
		end
		local w = math.floor(rawW + 0.5)
		if w == UI.lastTopBarW then return end
		UI.lastTopBarW = w

		local c = chrome()
		local m = (c and c.ComputeTopBarWidths) and c.ComputeTopBarWidths(w) or {
			wide = (w >= 1020), pad = 8, gap = 6,
			z1W = 176, z2W = 310, z3W = 244,
			div1X = 190, z2X = 196, div2X = 512,
		}

		W.zone1:ClearAllPoints()
		W.zone1:SetPoint("TOPLEFT", W.topBar, "TOPLEFT", m.pad, -10)
		W.zone1:SetPoint("BOTTOMLEFT", W.topBar, "BOTTOMLEFT", m.pad, 10)
		W.zone1:SetWidth(m.z1W)

		local iconSz = m.wide and 56 or 44
		local z1Pad = m.wide and 8 or 6
		W.z1Icon:SetSize(iconSz, iconSz)
		W.z1Icon:ClearAllPoints()
		W.z1Icon:SetPoint("TOPLEFT", W.zone1, "TOPLEFT", z1Pad, -26)
		W.z1Title:ClearAllPoints()
		W.z1Title:SetPoint("TOPLEFT", W.zone1, "TOPLEFT", z1Pad + iconSz + 8, -26)
		W.z1Title:SetWidth(math.max(92, m.z1W - (z1Pad + iconSz + 8) - z1Pad))
		local fullZ1W = math.max(136, m.z1W - z1Pad * 2)
		W.z1Eyebrow:SetWidth(fullZ1W)
		W.z1Sub:ClearAllPoints()
		W.z1Sub:SetPoint("TOPLEFT", W.zone1, "TOPLEFT", z1Pad, m.wide and -92 or -78)
		W.z1Sub:SetWidth(fullZ1W)
		W.z1Meta:SetWidth(fullZ1W)

		W.topDiv1:ClearAllPoints()
		W.topDiv1:SetPoint("TOP", W.topBar, "TOPLEFT", m.div1X, -12)
		W.topDiv1:SetPoint("BOTTOM", W.topBar, "BOTTOMLEFT", m.div1X, 12)
		W.topDiv2:ClearAllPoints()
		W.topDiv2:SetPoint("TOP", W.topBar, "TOPLEFT", m.div2X, -12)
		W.topDiv2:SetPoint("BOTTOM", W.topBar, "BOTTOMLEFT", m.div2X, 12)

		W.zone2:ClearAllPoints()
		W.zone2:SetPoint("TOPLEFT", W.topBar, "TOPLEFT", m.z2X, -10)
		W.zone2:SetSize(m.z2W, 156)

		-- Size Zone 2 action row cleanly to z2W
		local gap = 6
		local refW = m.wide and 74 or 60
		local scanW = math.floor((m.z2W - refW - gap * 2) * 0.44)
		local canW = math.max(108, m.z2W - refW - scanW - gap * 2)
		W.scanBtn:SetWidth(scanW)
		W.cancelNextBtn:SetWidth(canW)
		W.refreshBtn:SetWidth(refW)

		-- Size filter chips evenly across z2W
		local chipGap = 4
		local nChips = #W.filterChips
		local chipW = math.max(46, math.floor((m.z2W - chipGap * (nChips - 1)) / nChips))
		for i = 1, nChips do
			W.filterChips[i]:SetWidth(chipW)
		end

		W.zone3:ClearAllPoints()
		W.zone3:SetPoint("TOPRIGHT", W.topBar, "TOPRIGHT", -m.pad, -10)
		W.zone3:SetPoint("BOTTOMRIGHT", W.topBar, "BOTTOMRIGHT", -m.pad, 10)
		W.zone3:SetWidth(m.z3W)
	end

	local function paintStaticChrome(isLight)
		local skinKey = (ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin()) or "default"
		local key = (isLight and "L:" or "D:") .. tostring(skinKey)
		if key == UI.lastChromeKey then return end
		UI.lastChromeKey = key

		local W = UI.w
		local c = chrome()
		local tabFrame = UI.tabFrame
		local brass = { 0.725, 0.541, 0.180 }
		local sepCol = isLight and { 0.00, 0.00, 0.00 } or { 0.659, 0.510, 0.212 }

		if tabFrame and tabFrame.bgPlate then
			if isLight then
				tabFrame.bgPlate:SetFill(0.91, 0.93, 0.96, 0.96)
				tabFrame.bgPlate:SetStroke(0.00, 0.00, 0.00, 0.18)
				if tabFrame.bgPlate.SetAlpha then tabFrame.bgPlate:SetAlpha(1.0) end
				if tabFrame.bgPlate.SetShown then tabFrame.bgPlate:SetShown(true) end
			else
				tabFrame.bgPlate:SetFill(0, 0, 0, 0)
				tabFrame.bgPlate:SetStroke(0, 0, 0, 0)
				if tabFrame.bgPlate.SetAlpha then tabFrame.bgPlate:SetAlpha(0) end
				if tabFrame.bgPlate.SetShown then tabFrame.bgPlate:SetShown(false) end
			end
		end

		if W.topBar and W.topBar.plate then
			W.topBar.plate:SetFill(isLight and 0.95 or 0.020, isLight and 0.96 or 0.018, isLight and 0.98 or 0.016, isLight and 1.0 or 0.22)
			W.topBar.plate:SetStroke(isLight and 0.00 or brass[1], isLight and 0.00 or brass[2], isLight and 0.00 or brass[3], isLight and 0.16 or 0.72)
		end
		if W.topBarTopAccent then
			if isLight then
				W.topBarTopAccent:SetColorTexture(0.14, 0.42, 0.78, 0.45)
				W.topBarTopAccent:Show()
			else
				W.topBarTopAccent:Hide()
			end
		end

		for _, d in ipairs({ W.topDiv1, W.topDiv2 }) do
			if d then
				if isLight then d:SetColorTexture(0, 0, 0, 0.18); d:Show() else d:Hide() end
			end
		end

		if W.zone1 and W.zone1.plate then
			W.zone1.plate:SetFill(isLight and 0.92 or 0.045, isLight and 0.94 or 0.045, isLight and 0.97 or 0.048, isLight and 0.86 or 0.94)
			W.zone1.plate:SetStroke(isLight and 0.00 or brass[1], isLight and 0.00 or brass[2], isLight and 0.00 or brass[3], isLight and 0.14 or 0.88)
			if c and c.PaintObsidianWell then c.PaintObsidianWell(W.zone1, isLight, nil, 0.58) end
		end
		if W.z1Icon and W.z1Icon.socketTex then
			if isLight then W.z1Icon.socketTex:Hide() else W.z1Icon.socketTex:Show() end
		end

		for _, p in ipairs({ W.leftPane, W.rightBox }) do
			if p and p.plate then
				p.plate:SetFill(isLight and 0.96 or 0.045, isLight and 0.97 or 0.045, isLight and 0.99 or 0.048, isLight and 1.0 or 0.95)
				p.plate:SetStroke(isLight and 0.00 or brass[1], isLight and 0.00 or brass[2], isLight and 0.00 or brass[3], isLight and 0.16 or 0.80)
				if c and c.PaintObsidianWell then c.PaintObsidianWell(p, isLight, nil, 0.62) end
			end
		end

		if W.searchBox then
			if W.searchBox.plate then
				W.searchBox.plate:SetFill(isLight and 0.98 or 0.042, isLight and 0.99 or 0.042, isLight and 1.00 or 0.046, isLight and 1.0 or 0.95)
				W.searchBox.plate:SetStroke(isLight and 0.60 or 0.541, isLight and 0.65 or 0.451, isLight and 0.74 or 0.251, isLight and 0.90 or 0.82)
			end
			if W.searchBox.SetTextColor then
				W.searchBox:SetTextColor(isLight and 0.07 or 1.0, isLight and 0.09 or 1.0, isLight and 0.13 or 1.0, 1.0)
			end
		end

		local sc = W.sumCard
		if sc then
			if sc.plate then
				sc.plate:SetFill(isLight and 0.91 or 0.120, isLight and 0.93 or 0.086, isLight and 0.96 or 0.038, isLight and 0.95 or 0.96)
				sc.plate:SetStroke(isLight and 0.00 or 0.753, isLight and 0.00 or 0.565, isLight and 0.00 or 0.180, isLight and 0.18 or 0.92)
			end
			if sc.bronzeGrad then
				if isLight then
					sc.bronzeGrad:Hide()
				else
					if c and c.ApplyVerticalGradient then c.ApplyVerticalGradient(sc.bronzeGrad, ST.summaryBronzeTop, ST.summaryBronzeBot) end
					sc.bronzeGrad:Show()
				end
			end
			if sc.kpiBgTex then
				if isLight then sc.kpiBgTex:Hide() else sc.kpiBgTex:Show() end
			end
		end
		if W.sumSep then
			W.sumSep:SetColorTexture(isLight and 0 or 0.753, isLight and 0 or 0.565, isLight and 0 or 0.180, isLight and 0.14 or 0.42)
		end

		local function paintHdr(bg, sep)
			if bg then
				if isLight then
					bg:Hide()
				else
					if c and c.ApplyVerticalGradient then c.ApplyVerticalGradient(bg, c.HDR_METAL_TOP, c.HDR_METAL_BOT) end
					bg:Show()
				end
			end
			if sep then sep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.18 or 0.85) end
		end
		paintHdr(W.leftHdrBg, W.leftHdrSep)
		paintHdr(W.mHdrBg, W.mHdrSep)
		paintHdr(W.qHdrBg, W.qHdrSep)
		paintHdr(W.hHdrBg, W.hHdrSep)

		W.leftHdrFs:SetText((isLight and palHex("hexText", "1c1c1e") or palHex("hexGold", "f7d57c")) .. "ACTIVE LISTINGS|r")
		W.z1Eyebrow:SetText(palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. "SELECTED LISTING|r")
		local lblHex = palHex("hexSecondary", isLight and "222831" or "ebebf5")
		if W.skipAltsCheck and W.skipAltsCheck.labelFs then W.skipAltsCheck.labelFs:SetText(lblHex .. "Skip Own Alts|r") end
		if W.oneClickCheck and W.oneClickCheck.labelFs then W.oneClickCheck.labelFs:SetText(lblHex .. "1-Click Row Cancel|r") end
		W.onSaleLbl:SetText(palHex("hexMuted", "98989d") .. "Total On Sale|r")
		W.sumUcLbl:SetText(palHex("hexMuted", "98989d") .. "Undercut|r")
		W.sumAltLbl:SetText(palHex("hexMuted", "98989d") .. "Own Alt / Safe|r")
		W.sumPendLbl:SetText(palHex("hexMuted", "98989d") .. "Pending Sales|r")
		W.sumCanLbl:SetText(palHex("hexPositive", "30d158") .. "Canceled (Session)|r")
	end

	-----------------------------------------------------------------------------------------------
	-- Sub-Panel Renderers (Zero Runtime Allocations, Pooled Rows, Dirty-Skip)
	-----------------------------------------------------------------------------------------------

	renderLeftList = function(st, isLight, forceScrollRepaint)
		local W = UI.w
		local area = W.leftArea
		if not (area and W.leftRows) then return end

		if UI.hoverFreezeActive and not (st and st.options and st.options.oneClickRowCancel == true) then
			UI.hoverFreezeActive = false
			UI.frozenRows = nil
		end

		if UI.hoverFreezeActive and not forceScrollRepaint then
			UI.deferredRender = true
			return
		end

		local rows = (UI.hoverFreezeActive and UI.frozenRows) or (st and st.filteredRows) or ST.emptyTbl
		local vis = getVisibleRowCount(area, LEFT_ROW_H, LEFT_VISIBLE_ROWS, 3)
		local maxOff = math.max(0, #rows - vis)
		if UI.leftScrollOffset > maxOff then UI.leftScrollOffset = maxOff end
		if UI.leftScrollOffset < 0 then UI.leftScrollOffset = 0 end

		W.leftScroll:Update(UI.leftScrollOffset, vis, #rows, isLight)
		local skinKey = getSkinKey()
		if UI.lastLeftCntN ~= #rows or UI.lastLeftCntLight ~= isLight or UI.lastLeftCntSkin ~= skinKey then
			UI.lastLeftCntN = #rows
			UI.lastLeftCntLight = isLight
			UI.lastLeftCntSkin = skinKey
			setTextCached(W.leftCntFs, palHex("hexMuted", "98989d") .. string.format("%d|r", #rows))
		end

		setShownCached(W.leftEmptyFs, #rows == 0)

		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local ownedGen = st.ownedRefreshGen or 0
		local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
		local goldBorder = isLight and ST.goldBorderL or ST.goldBorderD
		local pillFill = isLight and ST.cancelPillFillL or ST.cancelPillFillD
		local mutedHex = palHex("hexMuted", "98989d")
		local selID = st.selectedAuctionID
		local confID = st.cancelConfirm and st.cancelConfirm.auctionID or nil

		for i = 1, LEFT_VISIBLE_ROWS do
			local rw = W.leftRows[i]
			local rec = (i <= vis) and rows[UI.leftScrollOffset + i] or nil
			if rec then
				local isSel = (selID == rec.auctionID)
				local isConfirm = (confID == rec.auctionID)
				local isPend = (rec.pendingCancel == true)
				local rQual = rec.quality or 1
				local dirty = forceScrollRepaint
					or rw._rAid ~= rec.auctionID
					or rw._rStatus ~= rec.status
					or rw._rPend ~= isPend
					or rw._rPrice ~= rec.unitPrice
					or rw._rQty ~= rec.quantity
					or rw._rSel ~= isSel
					or rw._rConf ~= isConfirm
					or rw._rName ~= rec.name
					or rw._rIcon ~= rec.icon
					or rw._rQual ~= rQual
					or rw._rLight ~= isLight
					or rw._rSkin ~= skinKey
					or rw._rCurRev ~= curRev
					or rw._rOwnedGen ~= ownedGen
				if dirty then
					rw._lastRenderVer = (rw._lastRenderVer or 0) + 1
					rw._rAid = rec.auctionID
					rw._rStatus = rec.status
					rw._rPend = isPend
					rw._rPrice = rec.unitPrice
					rw._rQty = rec.quantity
					rw._rSel = isSel
					rw._rConf = isConfirm
					rw._rName = rec.name
					rw._rIcon = rec.icon
					rw._rQual = rQual
					rw._rLight = isLight
					rw._rSkin = skinKey
					rw._rCurRev = curRev
					rw._rOwnedGen = ownedGen
					rw._auctionID = rec.auctionID
					rw._rowData = rec

					local isUc = (rec.status == "undercut")
					local bgMode = isSel and 1 or (isUc and 2 or (((i % 2) == 0) and 3 or 4))
					if rw._bgMode ~= bgMode or rw._bgLight ~= isLight then
						rw._bgMode = bgMode
						rw._bgLight = isLight
						if bgMode == 1 then
							rw.bg:SetColorTexture(isLight and 0.00 or 0.08, isLight and 0.45 or 0.28, isLight and 0.22 or 0.18, isLight and 0.16 or 0.68)
						elseif bgMode == 2 then
							rw.bg:SetColorTexture(isLight and 0.92 or 0.34, isLight and 0.24 or 0.06, isLight and 0.20 or 0.06, isLight and 0.10 or 0.34)
						elseif bgMode == 3 then
							local sc = isLight and 0 or 1
							rw.bg:SetColorTexture(sc, sc, sc, isLight and 0.04 or 0.03)
						else
							rw.bg:SetColorTexture(0, 0, 0, 0)
						end
					end

					local iconTex = rec.icon or resolveIcon(rec.itemID)
					if rw._lastIconTex ~= iconTex then
						rw._lastIconTex = iconTex
						rw.icon:SetTexture(iconTex)
					end

					if rw._nQual ~= rQual or rw._nName ~= rec.name or rw._nQty ~= rec.quantity or rw._nLight ~= isLight or rw._nSkin ~= skinKey then
						rw._nQual = rQual
						rw._nName = rec.name
						rw._nQty = rec.quantity
						rw._nLight = isLight
						rw._nSkin = skinKey
						local qHex = getQualHex(rQual, isLight, skinKey)
						local qtySuffix = (rec.quantity and rec.quantity > 1) and (" x" .. tostring(rec.quantity)) or ""
						rw.nameFs:SetText(qHex .. tostring(rec.name or "Item") .. "|r" .. mutedHex .. qtySuffix .. "|r")
					end

					if rw._pPrice ~= rec.unitPrice or rw._pLight ~= isLight or rw._pSkin ~= skinKey or rw._pCurRev ~= curRev then
						rw._pPrice = rec.unitPrice
						rw._pLight = isLight
						rw._pSkin = skinKey
						rw._pCurRev = curRev
						rw.priceFs:SetText(fmtCoin(rec.unitPrice))
					end

					local tag, tagHex = getStatusTagAndHex(rec, isLight)
					setTextCached(rw.statusFs, tagHex .. tag .. "|r")

					if isConfirm then
						if rw._lastCancelW ~= 54 then rw._lastCancelW = 54; rw.cancelBtn:SetWidth(54) end
						setBtnTextCached(rw.cancelBtn, "Confirm")
						syncBtnStateAndPaint(rw.cancelBtn, true, "conf:" .. themeSig, ST.confirmFill, ST.confirmStroke, ST.confirmText)
					else
						if rw._lastCancelW ~= 24 then rw._lastCancelW = 24; rw.cancelBtn:SetWidth(24) end
						setBtnTextCached(rw.cancelBtn, "X")
						syncBtnStateAndPaint(rw.cancelBtn, not isPend, "pill:" .. themeSig, pillFill, goldBorder, ST.cancelPillText)
					end
				end
				setShownCached(rw, true)
			else
				rw._rAid = nil
				rw._auctionID = nil
				rw._rowData = nil
				setShownCached(rw.hoverTex, false)
				setShownCached(rw, false)
			end
		end
	end

	renderMarketOverview = function(st, isLight)
		local W = UI.w
		local mArea = W.marketArea
		if not (mArea and W.marketRows) then return end

		local sel = st.selectedRow
		local rawRungs = (sel and st.marketByQuerySig and st.marketByQuerySig[sel.queryKeySig]) or ST.emptyTbl
		local vis = getVisibleRowCount(mArea, MARKET_ROW_H, MARKET_VISIBLE_ROWS, 3)
		local rawW = (mArea.GetWidth and mArea:GetWidth()) or 500
		if rawW < 240 then rawW = 500 end
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = getSkinKey()
		local rungsVer = rawRungs._ver or 0
		local myPrice = sel and sel.unitPrice or nil
		local selName = sel and sel.name or ""

		if UI.lastMktSel == sel
			and UI.lastMktRungs == rawRungs
			and UI.lastMktRungsVer == rungsVer
			and UI.lastMktScroll == UI.marketScrollOffset
			and UI.lastMktVis == vis
			and UI.lastMktRawW == rawW
			and UI.lastMktLight == isLight
			and UI.lastMktSkin == skinKey
			and UI.lastMktCurRev == curRev
			and UI.lastMktMyPrice == myPrice
			and UI.lastMktSelName == selName then
			return
		end

		local rungs = rawRungs
		if sel and (not sel.isCommodity) and #rawRungs > 0 then
			local eng = engine()
			local matchFn = eng and eng.DoesItemVariantMatch
			if type(matchFn) == "function" then
				local filt = UI.filteredMarketRungs
				local n = 0
				for i = 1, #rawRungs do
					if matchFn(sel, rawRungs[i]) then
						n = n + 1
						filt[n] = rawRungs[i]
					end
				end
				for i = n + 1, #filt do
					filt[i] = nil
				end
				rungs = filt
			end
		end

		local maxOff = math.max(0, #rungs - vis)
		if UI.marketScrollOffset > maxOff then UI.marketScrollOffset = maxOff end
		if UI.marketScrollOffset < 0 then UI.marketScrollOffset = 0 end

		UI.lastMktSel = sel
		UI.lastMktRungs = rawRungs
		UI.lastMktRungsVer = rungsVer
		UI.lastMktScroll = UI.marketScrollOffset
		UI.lastMktVis = vis
		UI.lastMktRawW = rawW
		UI.lastMktLight = isLight
		UI.lastMktSkin = skinKey
		UI.lastMktCurRev = curRev
		UI.lastMktMyPrice = myPrice
		UI.lastMktSelName = selName

		local hasScroll = W.marketScroll:Update(UI.marketScrollOffset, vis, #rungs, isLight)
		local rightPad = hasScroll and -9 or 0
		local availW = math.max(300, math.floor(rawW + 0.5) - (hasScroll and 9 or 0))

		if sel then
			setTextCached(W.mHdrFs, palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. "Market Overview:|r "
				.. palHex("hexText", isLight and "1c1c1e" or "ffffff") .. tostring(sel.name or "Item")
				.. string.format(" (%d rungs cached)|r", #rungs))
		else
			setTextCached(W.mHdrFs, palHex("hexMuted", "98989d") .. "Market Overview — Select an active listing|r")
		end

		if #rungs == 0 then
			local msg = sel and "No live order-book rungs cached yet. Run Undercut Scan." or "Select an active listing to inspect its order book."
			setTextCached(W.marketEmptyFs, palHex("hexMuted", "98989d") .. msg .. "|r")
			setShownCached(W.marketEmptyFs, true)
		else
			setShownCached(W.marketEmptyFs, false)
		end

		local totalQty = 0
		for i = 1, #rungs do totalQty = totalQty + math.max(1, tonumber(rungs[i].quantity) or 1) end
		local cumQty = 0
		for i = 1, math.min(UI.marketScrollOffset, #rungs) do
			cumQty = cumQty + math.max(1, tonumber(rungs[i].quantity) or 1)
		end

		local dBase = isLight and ST.depthLightBase or ST.depthDarkBase
		local dOwn = isLight and ST.depthLightOwn or ST.depthDarkOwn

		for i = 1, MARKET_VISIBLE_ROWS do
			local mr = W.marketRows[i]
			local rg = (i <= vis) and rungs[UI.marketScrollOffset + i] or nil
			if rg then
				if mr._lastRightPad ~= rightPad then
					mr._lastRightPad = rightPad
					mr:ClearAllPoints()
					mr:SetPoint("TOPLEFT", mArea, "TOPLEFT", 0, -((i - 1) * MARKET_ROW_H))
					mr:SetPoint("TOPRIGHT", mArea, "TOPRIGHT", rightPad, -((i - 1) * MARKET_ROW_H))
				end

				local qn = math.max(1, tonumber(rg.quantity) or 1)
				cumQty = cumQty + qn
				local frac = (totalQty > 0) and math.max(0.03, math.min(1.0, cumQty / totalQty)) or 0
				local barW = math.max(4, math.floor((availW - 2) * frac + 0.5))
				local isOwn = (rg.ownerKind == "self") or (rg.containsOwnerItem == true)
				local isAlt = (rg.ownerKind == "own_alt" or rg.ownerKind == "own_alt_est")
				local isUndercutter = (myPrice ~= nil and rg.price ~= nil and rg.price < myPrice and not isOwn and not isAlt)
				local firstOwner = (type(rg.owners) == "table" and rg.owners[1]) or ""
				local numOwn = rg.numOwnerItems or 0

				local dirty = mr._mPrice ~= rg.price
					or mr._mQty ~= qn
					or mr._mKind ~= rg.ownerKind
					or mr._mAlt ~= rg.altName
					or mr._mOwn ~= isOwn
					or mr._mNumOwn ~= numOwn
					or mr._mUc ~= isUndercutter
					or mr._mBarW ~= barW
					or mr._mOwner ~= firstOwner
					or mr._mLight ~= isLight
					or mr._mSkin ~= skinKey
					or mr._mCurRev ~= curRev

				if dirty then
					mr._lastRenderVer = (mr._lastRenderVer or 0) + 1
					mr._mPrice = rg.price
					mr._mQty = qn
					mr._mKind = rg.ownerKind
					mr._mAlt = rg.altName
					mr._mOwn = isOwn
					mr._mNumOwn = numOwn
					mr._mUc = isUndercutter
					mr._mBarW = barW
					mr._mOwner = firstOwner
					mr._mLight = isLight
					mr._mSkin = skinKey
					mr._mCurRev = curRev

					local bgMode = isOwn and 1 or (isUndercutter and 2 or (((i % 2) == 0) and 3 or 4))
					if mr._bgMode ~= bgMode or mr._bgLight ~= isLight then
						mr._bgMode = bgMode
						mr._bgLight = isLight
						if bgMode == 1 then
							mr.bg:SetColorTexture(isLight and 0.00 or 0.06, isLight and 0.48 or 0.24, isLight and 0.18 or 0.14, isLight and 0.12 or 0.55)
						elseif bgMode == 2 then
							mr.bg:SetColorTexture(isLight and 0.92 or 0.30, isLight and 0.20 or 0.06, isLight and 0.18 or 0.06, isLight and 0.10 or 0.36)
						elseif bgMode == 3 then
							local sc = isLight and 0 or 1
							mr.bg:SetColorTexture(sc, sc, sc, isLight and 0.03 or 0.04)
						else
							mr.bg:SetColorTexture(0, 0, 0, 0)
						end
					end

					if mr._lastBarW ~= barW then
						mr._lastBarW = barW
						mr.depthBar:SetWidth(barW)
					end
					if mr._dcOwn ~= isOwn or mr._dcLight ~= isLight then
						mr._dcOwn = isOwn
						mr._dcLight = isLight
						local dc = isOwn and dOwn or dBase
						mr.depthBar:SetColorTexture(dc[1], dc[2], dc[3], 0.12)
					end
					setShownCached(mr.depthBar, true)

					setTextCached(mr.cPrice, fmtCoin(rg.price))
					setTextCached(mr.cQty, palHex("hexText", isLight and "1c1c1e" or "ffffff") .. tostring(qn) .. "|r")

					if rg.ownerKind == "self" then
						setTextCached(mr.cOwner, palHex("hexPositive", "30d158") .. "You (Exclusive)|r")
						setTextCached(mr.cTag, palHex("hexPositive", "30d158") .. "Top|r")
					elseif rg.ownerKind == "own_alt" then
						setTextCached(mr.cOwner, palHex("hexInfo", "56d4e8") .. "Own Alt (" .. tostring(rg.altName or "Alt") .. ")|r")
						setTextCached(mr.cTag, palHex("hexInfo", "56d4e8") .. "Own Alt|r")
					elseif rg.ownerKind == "own_alt_est" then
						setTextCached(mr.cOwner, palHex("hexInfo", "56d4e8") .. "Own Alt (Est.)|r")
						setTextCached(mr.cTag, palHex("hexInfo", "56d4e8") .. "Alt Est|r")
					elseif rg.containsOwnerItem then
						setTextCached(mr.cOwner, palHex("hexWarning", "ff9230") .. string.format("Mixed (%d/%d yours)|r", tonumber(rg.numOwnerItems) or 0, qn))
						setTextCached(mr.cTag, palHex("hexDanger", "ff453a") .. "Tied|r")
					else
						local ownerLbl = (firstOwner ~= "" and firstOwner) or "Competitor"
						setTextCached(mr.cOwner, palHex("hexMuted", "98989d") .. tostring(ownerLbl) .. "|r")
						setTextCached(mr.cTag, isUndercutter and (palHex("hexDanger", "ff453a") .. "Undercut|r") or (palHex("hexMuted", "98989d") .. "-|r"))
					end
				end
				setShownCached(mr, true)
			else
				mr._mPrice = nil
				setShownCached(mr.depthBar, false)
				setShownCached(mr, false)
			end
		end
	end

	renderUndercutQueue = function(st, isLight)
		local W = UI.w
		local qArea = W.queueArea
		if not (qArea and W.queueRows) then return end

		local list = st.undercutQueue or ST.emptyTbl
		local vis = getVisibleRowCount(qArea, QUEUE_ROW_H, QUEUE_VISIBLE_ROWS, 3)
		local maxOff = math.max(0, #list - vis)
		if UI.queueScrollOffset > maxOff then UI.queueScrollOffset = maxOff end
		if UI.queueScrollOffset < 0 then UI.queueScrollOffset = 0 end

		local hasScroll = W.queueScroll:Update(UI.queueScrollOffset, vis, #list, isLight)
		local rightPad = hasScroll and -9 or 0
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = getSkinKey()
		local ownedGen = st.ownedRefreshGen or 0
		local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
		local ucRisk = st.totals and st.totals.undercutGoldAtRisk or 0
		if UI.lastQHdrN ~= #list or UI.lastQHdrRisk ~= ucRisk or UI.lastQHdrLight ~= isLight or UI.lastQHdrSkin ~= skinKey or UI.lastQHdrCurRev ~= curRev then
			UI.lastQHdrN = #list
			UI.lastQHdrRisk = ucRisk
			UI.lastQHdrLight = isLight
			UI.lastQHdrSkin = skinKey
			UI.lastQHdrCurRev = curRev
			setTextCached(W.qHdrFs, palHex("hexGold", isLight and "8a5a00" or "f7d57c")
				.. string.format("Undercut Queue: %d actionable (%s at risk)|r", #list, fmtCoin(ucRisk)))
		end

		setShownCached(W.queueEmptyFs, #list == 0)

		local goldBorder = isLight and ST.goldBorderL or ST.goldBorderD
		local pillFill = isLight and ST.cancelPillFillL or ST.cancelPillFillD
		local selID = st.selectedAuctionID
		local confID = st.cancelConfirm and st.cancelConfirm.auctionID or nil

		for i = 1, QUEUE_VISIBLE_ROWS do
			local qr = W.queueRows[i]
			local rec = (i <= vis) and list[UI.queueScrollOffset + i] or nil
			if rec then
				qr._auctionID = rec.auctionID
				if qr._lastRightPad ~= rightPad then
					qr._lastRightPad = rightPad
					qr:ClearAllPoints()
					qr:SetPoint("TOPLEFT", qArea, "TOPLEFT", 0, -((i - 1) * QUEUE_ROW_H))
					qr:SetPoint("TOPRIGHT", qArea, "TOPRIGHT", rightPad, -((i - 1) * QUEUE_ROW_H))
				end
				local isSel = (selID == rec.auctionID)
				local isConfirm = (confID == rec.auctionID)
				local rQual = rec.quality or 1
				local dirty = qr._qAid ~= rec.auctionID
					or qr._qPrice ~= rec.unitPrice
					or qr._qMin ~= rec.minPrice
					or qr._qRisk ~= rec.goldAtRisk
					or qr._qQty ~= rec.quantity
					or qr._qSel ~= isSel
					or qr._qConf ~= isConfirm
					or qr._qName ~= rec.name
					or qr._qQual ~= rQual
					or qr._qIcon ~= rec.icon
					or qr._qLight ~= isLight
					or qr._qSkin ~= skinKey
					or qr._qCurRev ~= curRev
					or qr._qOwnedGen ~= ownedGen
				if dirty then
					qr._lastRenderVer = (qr._lastRenderVer or 0) + 1
					qr._qAid = rec.auctionID
					qr._qPrice = rec.unitPrice
					qr._qMin = rec.minPrice
					qr._qRisk = rec.goldAtRisk
					qr._qQty = rec.quantity
					qr._qSel = isSel
					qr._qConf = isConfirm
					qr._qName = rec.name
					qr._qQual = rQual
					qr._qIcon = rec.icon
					qr._qLight = isLight
					qr._qSkin = skinKey
					qr._qCurRev = curRev
					qr._qOwnedGen = ownedGen
					if isSel then
						qr.bg:SetColorTexture(isLight and 0.00 or 0.08, isLight and 0.45 or 0.28, isLight and 0.22 or 0.18, isLight and 0.14 or 0.65)
					elseif (i % 2) == 0 then
						local sc = isLight and 0 or 1
						qr.bg:SetColorTexture(sc, sc, sc, isLight and 0.04 or 0.03)
					else
						qr.bg:SetColorTexture(0, 0, 0, 0)
					end

					local iconTex = rec.icon or resolveIcon(rec.itemID)
					if qr._lastIconTex ~= iconTex then
						qr._lastIconTex = iconTex
						qr.icon:SetTexture(iconTex)
					end
					local qHex = getQualHex(rQual, isLight, skinKey)
					qr.nameFs:SetText(qHex .. tostring(rec.name or "Item") .. "|r" .. palHex("hexMuted", "98989d") .. " x" .. tostring(rec.quantity or 1) .. "|r")
					qr.priceFs:SetText(fmtCoin(rec.unitPrice) .. " " .. palHex("hexDanger", "ff453a") .. "vs " .. fmtCoin(rec.minPrice) .. "|r")
					qr.riskFs:SetText(fmtCoin(rec.goldAtRisk))

					if isConfirm then
						setBtnTextCached(qr.cancelBtn, "Confirm")
						paintBtnCached(qr.cancelBtn, "qconf:" .. themeSig, ST.confirmFill, ST.confirmStroke, ST.confirmText)
					else
						setBtnTextCached(qr.cancelBtn, "Cancel")
						paintBtnCached(qr.cancelBtn, "qpill:" .. themeSig, pillFill, goldBorder, ST.cancelPillText)
					end
				end
				setShownCached(qr, true)
			else
				qr._auctionID = nil
				qr._qAid = nil
				setShownCached(qr, false)
			end
		end
	end

	renderHistoryView = function(st, isLight)
		local W = UI.w
		local hArea = W.historyArea
		if not (hArea and W.historyRows) then return end

		local sel = st.selectedRow
		local iid = sel and tonumber(sel.itemID) or 0
		local epoch = (ns.GetPriceDataRevision and tonumber(ns.GetPriceDataRevision())) or tonumber(ns.priceCacheEpoch) or 0
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = getSkinKey()
		local cacheKey = tostring(iid) .. ":" .. tostring(epoch)
		local histViewSig = cacheKey .. ":" .. (isLight and "L:" or "D:") .. tostring(skinKey) .. ":" .. tostring(curRev)
		if UI.lastHistViewSig == histViewSig then return end
		UI.lastHistViewSig = histViewSig

		if cacheKey ~= UI.historyCacheKey then
			UI.historyCacheKey = cacheKey
			local rows = {}
			local t7 = (iid > 0 and ns.MarketScan and ns.MarketScan.GetItemTrend7d) and ns.MarketScan.GetItemTrend7d(iid) or nil
			local pts = (type(t7) == "table" and type(t7.points) == "table") and t7.points or ST.emptyTbl
			local nowSec = (_G.time and tonumber(_G.time())) or 0
			local curDay = math.floor(nowSec / 86400)
			for idx = #pts, 1, -1 do
				local pt = pts[idx]
				if type(pt) == "table" and tonumber(pt.price) and tonumber(pt.price) > 0 then
					local d = tonumber(pt.d) and math.floor(tonumber(pt.d)) or curDay
					local diff = curDay - d
					rows[#rows + 1] = {
						when = (diff == 0) and "Today" or (diff > 0 and string.format("-%dd", diff) or ("Day " .. tostring(d))),
						price = tonumber(pt.price),
						qty = math.max(0, math.floor(tonumber(pt.qty) or 0)),
						vel = tonumber(pt.salesPerDay),
					}
				end
			end
			UI.historyCacheRows = rows
			UI.historyCacheT7 = t7
		end

		local dailySold = (iid > 0 and ns.GetDailySold) and ns.GetDailySold(iid) or nil
		local numListed = (iid > 0 and ns.GetNumListed) and ns.GetNumListed(iid) or nil
		local canon = (iid > 0 and ns.GetCanonicalItemPrice) and ns.GetCanonicalItemPrice(iid) or nil
		local soldTxt = dailySold and string.format("%.1f/d", dailySold) or "-"
		local listTxt = numListed and tostring(math.floor(numListed)) or "-"
		local mktTxt = (canon and canon.price and canon.price > 0) and fmtCoin(canon.price) or "-"
		W.historySumFs:SetText(palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. "7d History:|r "
			.. "Mkt " .. mktTxt .. "  |  Sold/d: " .. soldTxt .. "  |  Listed: " .. listTxt)

		-- Mini sparkline (pooled 16 bars)
		local rows = UI.historyCacheRows or ST.emptyTbl
		local spark = W.historySpark
		if spark and #rows >= 2 then
			local minP, maxP = math.huge, 0
			local nBars = math.min(16, #rows)
			for bi = 1, nBars do
				local p = rows[nBars - bi + 1].price
				if p < minP then minP = p end
				if p > maxP then maxP = p end
			end
			local span = math.max(1, maxP - minP)
			local firstP, lastP = rows[nBars].price, rows[1].price
			local col = (lastP > firstP) and ST.sparkUp or ((lastP < firstP) and ST.sparkDn or ST.sparkFl)
			for bi = 1, 16 do
				local bar = spark.bars[bi]
				if bi <= nBars then
					local p = rows[nBars - bi + 1].price
					local bh = math.max(3, math.floor(3 + ((p - minP) / span) * 14 + 0.5))
					bar:ClearAllPoints()
					bar:SetPoint("BOTTOMLEFT", spark, "BOTTOMLEFT", (bi - 1) * 7, 1)
					bar:SetSize(5, bh)
					bar:SetColorTexture(col[1], col[2], col[3], 0.85)
					bar:Show()
				else
					bar:Hide()
				end
			end
			spark:Show()
		elseif spark then
			spark:Hide()
		end

		if #rows == 0 then
			W.historyEmptyFs:SetText(palHex("hexMuted", "98989d") .. "No 7-day price history recorded for selected item.|r")
			W.historyEmptyFs:Show()
		else
			W.historyEmptyFs:Hide()
		end

		for i = 1, HISTORY_VISIBLE_ROWS do
			local hr = W.historyRows[i]
			local rec = rows[i]
			if rec then
				if (i % 2) == 0 then
					local sc = isLight and 0 or 1
					hr.bg:SetColorTexture(sc, sc, sc, isLight and 0.03 or 0.04)
				else
					hr.bg:SetColorTexture(0, 0, 0, 0)
				end
				hr.c1:SetText(palHex("hexMuted", "98989d") .. rec.when .. "|r")
				hr.c2:SetText(fmtCoin(rec.price))
				hr.c3:SetText(palHex("hexText", isLight and "1c1c1e" or "ffffff") .. tostring(rec.qty) .. "|r")
				hr.c4:SetText(rec.vel and string.format("%.1f/d", rec.vel) or "-")
				hr:Show()
			else
				hr:Hide()
			end
		end
	end

	-----------------------------------------------------------------------------------------------
	-- Public API
	-----------------------------------------------------------------------------------------------

	function AHCancelTab.IsShown()
		if not UI.tabFrame then return false end
		if type(UI.tabFrame.IsVisible) == "function" then
			return UI.tabFrame:IsVisible() and true or false
		end
		return UI.tabFrame:IsShown() and true or false
	end

	function AHCancelTab.IsSpacePendingSync()
		local c = chrome()
		if c and type(c.IsSpacePendingSync) == "function" then
			return c.IsSpacePendingSync()
		end
		return false
	end

	function AHCancelTab.SyncSpaceBinding(forceClear)
		local c = chrome()
		if c and type(c.SyncSpaceBinding) == "function" then
			return c.SyncSpaceBinding(
				"ah_cancel",
				CANCEL_NEXT_BTN_NAME,
				forceClear and false or isCancelSpaceEligible
			)
		end
		return false
	end

	function AHCancelTab.SetSubTab(key)
		if key ~= "market" and key ~= "queue" and key ~= "history" then return false end
		UI.activeSubTab = key
		AHCancelTab.activeSubTab = key
		AHCancelTab.Render()
		return true
	end

	function AHCancelTab.InspectAuction(auctionID)
		UI.activeSubTab = "market"
		AHCancelTab.activeSubTab = "market"
		UI.marketScrollOffset = 0
		local eng = engine()
		local selected = false
		if eng and eng.SelectAuction then
			selected = eng.SelectAuction(auctionID, true) and true or false
		end
		if not (selected and AHCancelTab.IsShown()) then
			AHCancelTab.Render()
		end
		return true
	end

	function AHCancelTab.EnsureAttached()
		if not UI.initialized then buildUI() end
		local ahf = _G.AuctionHouseFrame
		local ahIsFrame = isWidgetFrame(ahf)
		local tabFrame = UI.tabFrame
		local c = chrome()

		if isHostAHFull() and c and type(c.EnsureLibAHTab) == "function" then
			local lib = c.EnsureLibAHTab()
			if lib then
				if UI.attachedHost ~= ahf or UI.attachedLib ~= lib or not lib:DoesIDExist(CANCEL_TAB_ID) then
					UI.attachedHost = ahf
					UI.attachedLib = lib
					if ahIsFrame then
						if tabFrame.SetParent then tabFrame:SetParent(ahf) end
						if tabFrame.SetFrameLevel and ahf.GetFrameLevel then
							tabFrame:SetFrameLevel((ahf:GetFrameLevel() or 1) + 5)
						end
					end
					tabFrame:ClearAllPoints()
					tabFrame:SetPoint("TOPLEFT", ahf, "TOPLEFT", 6, -24)
					tabFrame:SetPoint("BOTTOMRIGHT", ahf, "BOTTOMRIGHT", -6, 28)
					if not lib:DoesIDExist(CANCEL_TAB_ID) then
						lib:CreateTab(CANCEL_TAB_ID, tabFrame, CANCEL_TAB_LABEL, CANCEL_TAB_HEADER)
					end
					UI.tabBtn = (lib.GetButton and lib:GetButton(CANCEL_TAB_ID)) or _G["LibAHFrame-1.0-" .. CANCEL_TAB_ID]
					AHCancelTab.tabButton = UI.tabBtn
					if tabFrame.HookScript and not tabFrame._mmCancelHooksInstalled then
						tabFrame._mmCancelHooksInstalled = true
						tabFrame:HookScript("OnShow", function()
							local eng = engine()
							if eng then
								local st = eng.GetState()
								if not (st and (st.ownedLoaded or st.pendingOwnedRefresh)) then
									UI.didOnShowRefresh = true
									eng.RefreshOwned()
								end
							end
							AHCancelTab.Render()
							AHCancelTab.SyncSpaceBinding()
						end)
						tabFrame:HookScript("OnHide", function()
							UI.hoverFreezeActive = false
							UI.frozenRows = nil
							local eng = engine()
							if eng and eng.PauseScan then eng.PauseScan() end
							AHCancelTab.SyncSpaceBinding(true)
						end)
					end
				end
				if ns.app and ns.app.ensureAuctionHouseMMTab then ns.app.ensureAuctionHouseMMTab() end
				return true
			end
		end

		if ahIsFrame then
			if tabFrame.SetParent then tabFrame:SetParent(ahf) end
			if tabFrame.SetFrameLevel and ahf.GetFrameLevel then
				tabFrame:SetFrameLevel((ahf:GetFrameLevel() or 1) + 5)
			end
		end
		if not UI.tabBtn then
			local btnParent = ahIsFrame and ahf or _G.UIParent
			local b = _G.CreateFrame("Button", "LibAHFrame-1.0-" .. CANCEL_TAB_ID, btnParent)
			b:SetSize(84, 28)
			b:SetText(CANCEL_TAB_LABEL)
			b:SetScript("OnClick", function() AHCancelTab.SelectTab() end)
			UI.tabBtn = b
			AHCancelTab.tabButton = b
		end
		if ns.app and ns.app.ensureAuctionHouseMMTab then ns.app.ensureAuctionHouseMMTab() end
		return true
	end

	function AHCancelTab.SelectTab()
		AHCancelTab.EnsureAttached()
		local ahf = _G.AuctionHouseFrame
		UI.didOnShowRefresh = false
		if isHostAHFull() and UI.attachedLib and UI.attachedLib.SetSelected and UI.attachedLib:DoesIDExist(CANCEL_TAB_ID) then
			UI.attachedLib:SetSelected(CANCEL_TAB_ID)
		else
			if ahf and ahf.SetDisplayMode then ahf:SetDisplayMode({}) end
			if UI.tabFrame then UI.tabFrame:Show() end
		end
		if not UI.didOnShowRefresh then
			local eng = engine()
			if eng then
				local st = eng.GetState()
				if not (st and (st.ownedLoaded or st.pendingOwnedRefresh)) then
					eng.RefreshOwned()
				end
			end
		end
		UI.didOnShowRefresh = false
		AHCancelTab.Render()
		AHCancelTab.SyncSpaceBinding()
		return true
	end

	function AHCancelTab.HideTab()
		UI.hoverFreezeActive = false
		UI.frozenRows = nil
		local eng = engine()
		if eng and eng.PauseScan then eng.PauseScan() end
		if UI.tabFrame and UI.tabFrame:IsShown() then
			UI.tabFrame:Hide()
		end
		AHCancelTab.SyncSpaceBinding(true)
	end

	function AHCancelTab.OnAuctionHouseClosed()
		UI.historyCacheKey = nil
		UI.lastHistViewSig = nil
		UI.historyCacheRows = ST.emptyTbl
		UI.hoverFreezeActive = false
		UI.frozenRows = nil
		local eng = engine()
		if eng and eng.SetOption then
			eng.SetOption("oneClickRowCancel", false)
		end
		if UI.w and UI.w.oneClickCheck then
			UI.w.oneClickCheck:SetChecked(false)
		end
		if UI.tabFrame and UI.tabFrame:IsShown() then
			UI.tabFrame:Hide()
		end
		AHCancelTab.SyncSpaceBinding(true)
		flushMarketUndercut()
	end

	function AHCancelTab.RefreshCurrency()
		if not UI.initialized then return end
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		if UI.lastRenderedCurRev == curRev and not (UI.tabFrame and UI.tabFrame._mmRenderDirty) then
			return
		end
		AHCancelTab.Render()
	end

	function AHCancelTab.OnStateUpdated()
		if not UI.initialized then return end
		if AHCancelTab.IsShown() then
			AHCancelTab.Render()
			AHCancelTab.SyncSpaceBinding()
		elseif UI.tabFrame then
			UI.tabFrame._mmRenderDirty = true
		end
	end

	function AHCancelTab.Render()
		if not UI.initialized then buildUI() end
		local tabFrame = UI.tabFrame
		if not tabFrame then return end
		tabFrame._mmRenderDirty = false

		local eng = engine()
		local st = (eng and eng.GetState and eng.GetState()) or ST.emptyTbl
		local counts = st.counts or ST.emptyTbl
		local totals = st.totals or ST.emptyTbl
		local opts = st.options or ST.emptyTbl
		local isLight = isLightTheme()
		local c = chrome()
		local W = UI.w
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = getSkinKey()
		local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
		local fmtSig = themeSig .. ":" .. tostring(curRev)
		UI.lastRenderedCurRev = curRev

		paintStaticChrome(isLight)
		layoutTopBar()

		-- Notice Banner (Zero-Shift)
		if c and c.PaintNoticeBanner then
			c.PaintNoticeBanner(W.noticeBar, W.noticeFs, st.notice, st.noticeKind, isLight)
		end

		-- Zone 1: Selected Listing Inspector
		local sel = st.selectedRow
		local z1Sig
		if sel then
			z1Sig = tostring(sel.auctionID) .. ":" .. tostring(sel.status) .. ":" .. tostring(sel.statusLabel)
				.. ":" .. tostring(sel.unitPrice or 0) .. ":" .. tostring(sel.minPrice or 0)
				.. ":" .. tostring(sel.quantity or 1) .. ":" .. tostring(sel.timeLeftSeconds or 0)
				.. ":" .. tostring(sel.timeLeft or 0) .. ":" .. tostring(sel.quality or 1)
				.. ":" .. tostring(sel.name or "") .. ":" .. tostring(sel.icon or "") .. ":" .. fmtSig
		else
			z1Sig = "none:" .. fmtSig
		end
		if UI.lastZ1Sig ~= z1Sig then
			UI.lastZ1Sig = z1Sig
			if sel then
				W.z1Icon.tex:SetTexture(sel.icon or resolveIcon(sel.itemID))
				local qr, qg, qb = getQualRGB(sel.quality)
				local qHex = getQualHex(sel.quality, isLight, skinKey)
				setTextCached(W.z1Icon.countFs, (sel.quantity and sel.quantity > 1) and tostring(sel.quantity) or "")
				if W.z1Icon.qualRing then
					if (not isLight) and (sel.quality or 1) >= 2 then
						W.z1Icon.qualRing:SetStroke(qr, qg, qb, 0.72)
						W.z1Icon.qualRing:SetShown(true)
					else
						W.z1Icon.qualRing:SetShown(false)
					end
				end
				setTextCached(W.z1Title, qHex .. tostring(sel.name or "Item") .. "|r")
				setTextCached(W.z1Sub, palHex("hexMuted", "98989d") .. string.format("Qty: %d  |  ", sel.quantity or 1)
					.. fmtCoin(sel.unitPrice) .. "  |  " .. formatTimeLeft(sel.timeLeftSeconds, sel.timeLeft) .. "|r")
				local _, sHex = getStatusTagAndHex(sel, isLight)
				local minInfo = (sel.minPrice and sel.minPrice > 0) and ("  |  Min: " .. fmtCoin(sel.minPrice)) or ""
				setTextCached(W.z1Meta, sHex .. tostring(sel.statusLabel or "Unscanned") .. "|r" .. minInfo)
			else
				W.z1Icon.tex:SetTexture(ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark")
				setTextCached(W.z1Icon.countFs, "")
				if W.z1Icon.qualRing then W.z1Icon.qualRing:SetShown(false) end
				setTextCached(W.z1Title, palHex("hexMuted", "98989d") .. "No Listing Selected|r")
				setTextCached(W.z1Sub, palHex("hexMuted", "98989d") .. "Click a row on the left to inspect.|r")
				setTextCached(W.z1Meta, palHex("hexMuted", "98989d") .. "Waiting for owned auctions|r")
			end
		end

		-- Zone 2: Scan / Cancel Next / Progress / Chips / Checkboxes
		local goldBorder = isLight and ST.goldBorderL or ST.goldBorderD
		local btnInactFill = isLight and ST.btnInactFillL or ST.btnInactFillD
		local btnInactText = isLight and ST.btnInactTextL or ST.btnInactTextD
		local isScanning = (st.scanning == true)
		local isPaused = (st.paused == true)

		setBtnTextCached(W.scanBtn, isScanning and "Stop" or (isPaused and "Resume Scan" or "Undercut Scan"))
		syncBtnStateAndPaint(W.scanBtn, true, (isScanning and "scan:" or "idle:") .. themeSig,
			isScanning and ST.confirmFill or btnInactFill,
			isScanning and ST.confirmStroke or goldBorder,
			isScanning and ST.confirmText or btnInactText)

		local queueCount = (st.undercutQueue and #st.undercutQueue) or 0
		local hasConfirm = (st.cancelConfirm ~= nil)
		local canCancelNext = (queueCount > 0) or hasConfirm
		setBtnTextCached(W.cancelNextBtn, hasConfirm and "Confirm Fee [Space]" or (queueCount > 0 and string.format("Cancel Next (%d) [Space]", queueCount) or "Cancel Next [Space]"))
		local ctaSig = (hasConfirm and "cf:" or "cta:") .. themeSig
		local ctaFill = hasConfirm and ST.confirmFill or (isLight and ST.ctaFillL or ST.ctaFillD)
		local ctaStroke = hasConfirm and ST.confirmStroke or (isLight and ST.ctaStrokeL or ST.ctaStrokeD)
		local ctaArt = (not isLight) and getGoblinAsset("cta_bg") or nil
		syncBtnStateAndPaint(W.cancelNextBtn, canCancelNext, ctaSig, ctaFill, ctaStroke, ST.ctaText, ctaArt, ST.ctaTint)

		syncBtnStateAndPaint(W.refreshBtn, not isScanning, "inact:" .. themeSig, btnInactFill, goldBorder, btnInactText)
		paintBtnCached(W.clearSearchBtn, "inact:" .. themeSig, btnInactFill, goldBorder, btnInactText)

		-- Progress Bar
		local prog = math.max(0, math.min(1, tonumber(st.scanProgress) or 0))
		local trackW = math.max(120, (W.progTrack.GetWidth and W.progTrack:GetWidth()) or 300)
		if isScanning or (st.scanTotal and st.scanTotal > 0 and prog > 0) then
			local fillW = math.max(2, math.floor((trackW - 4) * prog + 0.5))
			if UI.lastProgFillW ~= fillW then
				UI.lastProgFillW = fillW
				W.progFill:SetWidth(fillW)
			end
			local fillColKey = isScanning and "scan" or "done"
			if UI.lastProgFillCol ~= fillColKey then
				UI.lastProgFillCol = fillColKey
				W.progFill:SetColorTexture(isScanning and 0.18 or 0.18, isScanning and 0.62 or 0.72, isScanning and 0.88 or 0.38, 0.75)
			end
			setShownCached(W.progFill, true)
		else
			setShownCached(W.progFill, false)
		end
		local progTxt
		if isScanning then
			progTxt = string.format("Scanning %d / %d (%d%%)", st.scanDone or 0, st.scanTotal or 0, math.floor(prog * 100 + 0.5))
		elseif isPaused then
			progTxt = string.format("Paused %d / %d", st.scanDone or 0, st.scanTotal or 0)
		elseif st.scanStatus == "complete" then
			progTxt = string.format("Scan Complete — %d Undercut", queueCount)
		else
			progTxt = string.format("Ready — %d Active Listings", counts.active or 0)
		end
		setTextCached(W.progFs, progTxt)

		-- Filter chips with counts (reuse pre-allocated table; match undercut filter semantics)
		local ucChip = (counts.undercut or 0) + (counts.cachedUndercut or 0)
		if opts.skipOwnAlts == false then
			ucChip = ucChip + (counts.ownAlt or 0)
		end
		if opts.skipEstimatedAlts == false then
			ucChip = ucChip + (counts.ownAltEst or 0)
		end
		local chipCounts = UI.chipCounts
		chipCounts.all = counts.active or 0
		chipCounts.undercut = ucChip
		chipCounts.own_alt = (counts.ownAlt or 0) + (counts.ownAltEst or 0)
		chipCounts.safe = (counts.safe or 0) + (counts.cachedSafe or 0)
		chipCounts.has_bid = counts.hasBid or 0
		for i = 1, #W.filterChips do
			local chip = W.filterChips[i]
			local spec = FILTER_SPECS[i]
			local cnt = chipCounts[spec.key] or 0
			if chip._mmLastCnt ~= cnt then
				chip._mmLastCnt = cnt
				setBtnTextCached(chip, cnt > 0 and string.format("%s (%d)", spec.label, cnt) or spec.label)
			end
			if c and c.PaintSubTabButton then
				c.PaintSubTabButton(chip, st.filter == spec.key, isLight)
			end
		end

		local wantSkip = (opts.skipOwnAlts ~= false)
		if UI.lastSkipAlts ~= wantSkip then
			UI.lastSkipAlts = wantSkip
			W.skipAltsCheck:SetChecked(wantSkip)
		end
		local wantOneClick = (opts.oneClickRowCancel == true)
		if UI.lastOneClick ~= wantOneClick then
			UI.lastOneClick = wantOneClick
			W.oneClickCheck:SetChecked(wantOneClick)
		end

		-- Zone 3: Gold at Risk & Summary Card
		local riskGold = tonumber(totals.goldAtRisk) or 0
		local hasRisk = (riskGold > 0)
		if W.riskBar and W.riskBar.plate then
			local riskBarSig = (hasRisk and "R:" or "0:") .. themeSig
			if UI.lastRiskBarSig ~= riskBarSig then
				UI.lastRiskBarSig = riskBarSig
				if hasRisk then
					if c and c.ClearObsidianWell then c.ClearObsidianWell(W.riskBar) end
					W.riskBar.plate:SetFill(isLight and 0.98 or 0.28, isLight and 0.90 or 0.08, isLight and 0.86 or 0.06, isLight and 1.0 or 0.94)
					W.riskBar.plate:SetStroke(0.94, 0.34, 0.24, 0.90)
					setTextCached(W.riskLbl, palHex("hexDanger", "ff453a") .. "Gold at Risk|r")
				else
					W.riskBar.plate:SetFill(isLight and 0.91 or 0.045, isLight and 0.93 or 0.045, isLight and 0.96 or 0.048, isLight and 0.95 or 0.94)
					W.riskBar.plate:SetStroke(isLight and 0.00 or 0.725, isLight and 0.00 or 0.541, isLight and 0.00 or 0.180, isLight and 0.18 or 0.74)
					if c and c.PaintObsidianWell then c.PaintObsidianWell(W.riskBar, isLight, nil, 0.54) end
					setTextCached(W.riskLbl, palHex("hexMuted", "98989d") .. "Gold at Risk|r")
				end
			end
			local riskValKey = tostring(riskGold) .. ":" .. fmtSig
			if UI.lastRiskValKey ~= riskValKey then
				UI.lastRiskValKey = riskValKey
				setTextCached(W.riskVal, hasRisk and fmtCoin(riskGold, palHex("hexDanger", "ff453a")) or fmtCoin(0))
			end
		end
		if W.onSaleBar and W.onSaleBar.plate then
			if UI.lastOnSaleBarSig ~= themeSig then
				UI.lastOnSaleBarSig = themeSig
				W.onSaleBar.plate:SetFill(isLight and 0.91 or 0.045, isLight and 0.93 or 0.045, isLight and 0.96 or 0.048, isLight and 0.95 or 0.94)
				W.onSaleBar.plate:SetStroke(isLight and 0.00 or 0.541, isLight and 0.00 or 0.451, isLight and 0.00 or 0.251, isLight and 0.18 or 0.74)
				if c and c.PaintObsidianWell then c.PaintObsidianWell(W.onSaleBar, isLight, nil, 0.54) end
			end
		end
		local onSaleAmt = totals.totalOnSale or 0
		local onSaleKey = tostring(onSaleAmt) .. ":" .. fmtSig
		if UI.lastOnSaleValKey ~= onSaleKey then
			UI.lastOnSaleValKey = onSaleKey
			setTextCached(W.onSaleVal, fmtCoin(onSaleAmt))
		end
		local ucSumKey = tostring(counts.undercut or 0) .. ":" .. tostring(counts.cachedUndercut or 0)
		if UI.lastSumUcKey ~= ucSumKey then
			UI.lastSumUcKey = ucSumKey
			setTextCached(W.sumUcVal, string.format("%d (%d ~cached)", counts.undercut or 0, counts.cachedUndercut or 0))
		end
		local altSumKey = tostring((counts.ownAlt or 0) + (counts.ownAltEst or 0)) .. ":" .. tostring((counts.safe or 0) + (counts.cachedSafe or 0))
		if UI.lastSumAltKey ~= altSumKey then
			UI.lastSumAltKey = altSumKey
			setTextCached(W.sumAltVal, string.format("%d / %d", (counts.ownAlt or 0) + (counts.ownAltEst or 0), (counts.safe or 0) + (counts.cachedSafe or 0)))
		end
		local pendAmt = totals.totalPending or 0
		local pendKey = tostring(pendAmt) .. ":" .. fmtSig
		if UI.lastSumPendKey ~= pendKey then
			UI.lastSumPendKey = pendKey
			setTextCached(W.sumPendVal, fmtCoin(pendAmt))
		end
		local canCnt = totals.canceledCountSession or 0
		local canAmt = totals.canceledGoldSession or 0
		local canKey = tostring(canCnt) .. ":" .. tostring(canAmt) .. ":" .. fmtSig
		if UI.lastSumCanKey ~= canKey then
			UI.lastSumCanKey = canKey
			setTextCached(W.sumCanVal, string.format("%d (%s)", canCnt, fmtCoin(canAmt)))
		end

		-- Left Active Listings Pane
		renderLeftList(st, isLight, false)

		-- Right 3-Sub-Tab Panel
		for i = 1, #SUBTAB_SPECS do
			local spec = SUBTAB_SPECS[i]
			local btn = W.subTabBtns[spec.key]
			if spec.key == "queue" then
				if btn._mmLastQCnt ~= queueCount then
					btn._mmLastQCnt = queueCount
					setBtnTextCached(btn, queueCount > 0 and string.format("Undercut Queue (%d)", queueCount) or "Undercut Queue")
				end
			end
			if c and c.PaintSubTabButton then
				c.PaintSubTabButton(btn, UI.activeSubTab == spec.key, isLight)
			end
		end

		setShownCached(W.marketView, UI.activeSubTab == "market")
		setShownCached(W.queueView, UI.activeSubTab == "queue")
		setShownCached(W.historyView, UI.activeSubTab == "history")

		if UI.activeSubTab == "market" then
			renderMarketOverview(st, isLight)
		elseif UI.activeSubTab == "queue" then
			renderUndercutQueue(st, isLight)
		elseif UI.activeSubTab == "history" then
			renderHistoryView(st, isLight)
		end
	end
end)()
