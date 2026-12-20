local ADDON, ns = ...
local app = ns.app or {}
ns.app = app

-- Standalone Auction House "MM Cancel" Tab (Blizzard Auctions + Auctionator Cancelling Parity)
local AHCancelTab = {}
ns.AHCancelTab = AHCancelTab

;(function()
	local CANCEL_TAB_ID = "MerchantMaster_Cancel"
	local CANCEL_TAB_LABEL = "MM Cancel"
	local CANCEL_TAB_HEADER = "MerchantMaster - Cancel"
	local CANCEL_NEXT_BTN_NAME = "MerchantMasterCancelNextBtn"

	local LEFT_VISIBLE_ROWS = 20
	local LEFT_ROW_H = 22
	local AUCTIONS_VISIBLE_ROWS = 20
	local AUCTIONS_ROW_H = 24
	local MARKET_VISIBLE_ROWS = 14
	local MARKET_ROW_H = 22
	local QUEUE_VISIBLE_ROWS = 12
	local QUEUE_ROW_H = 24
	local HISTORY_VISIBLE_ROWS = 8
	local HISTORY_ROW_H = 24

	local FILTER_SPECS = {
		{ key = "all",      label = "All",      wWide = 66, wComp = 60 },
		{ key = "undercut", label = "Undercut", wWide = 94, wComp = 86 },
		{ key = "open",     label = "Open",     wWide = 72, wComp = 62 },
		{ key = "sold",     label = "Sold",     wWide = 68, wComp = 58 },
		{ key = "canceled", label = "Canceled", wWide = 88, wComp = 82 },
	}

	local ST = {
		emptyTbl = {},
		timeBandLabels = { [0] = "<30m", [1] = "2h", [2] = "8h", [3] = "24h" },
		-- Native WoW Auctions / Auctionator charcoal & subtle bronze surfaces
		wellFillD = { 0.055, 0.056, 0.062, 0.96 },
		wellFillL = { 0.970, 0.975, 0.990, 1.00 },
		wellStrokeD = { 0.300, 0.270, 0.220, 0.78 },
		wellStrokeL = { 0.000, 0.000, 0.000, 0.14 },
		hdrFillD = { 0.105, 0.106, 0.114, 0.98 },
		hdrFillL = { 0.910, 0.925, 0.950, 1.00 },
		hdrSepD = { 0.280, 0.260, 0.220, 0.85 },
		hdrSepL = { 0.000, 0.000, 0.000, 0.14 },
		colDivD = { 1.000, 1.000, 1.000, 0.20 },
		colDivL = { 0.000, 0.000, 0.000, 0.16 },
		-- Native WoW recessed dark-bordered checkboxes
		chkBgOffD = { 0.050, 0.055, 0.060, 0.96 },
		chkBgOnD = { 0.160, 0.125, 0.055, 0.96 },
		chkBdOffD = { 0.540, 0.440, 0.220, 0.80 },
		chkBdOnD = { 0.880, 0.700, 0.280, 0.96 },
		chkBdHovD = { 0.960, 0.800, 0.400, 1.00 },
		chkTickD = { 0.960, 0.840, 0.480, 1.00 },
		chkBgOffL = { 0.990, 0.992, 1.000, 1.00 },
		chkBgOnL = { 0.140, 0.420, 0.780, 1.00 },
		chkBdOffL = { 0.550, 0.600, 0.680, 0.90 },
		chkBdOnL = { 0.100, 0.300, 0.580, 1.00 },
		chkTickL = { 1.000, 1.000, 1.000, 1.00 },
		-- Active bid caution pill
		rowBidFillD = { 0.340, 0.220, 0.050, 0.94 },
		rowBidStrokeD = { 0.820, 0.600, 0.180, 0.88 },
		rowBidTextD = { 1.000, 0.900, 0.640, 1.00 },
		rowBidFillL = { 0.950, 0.860, 0.640, 1.00 },
		rowBidStrokeL = { 0.740, 0.500, 0.100, 0.90 },
		rowBidTextL = { 0.360, 0.220, 0.020, 1.00 },
		searchFillD = { 0.045, 0.045, 0.050, 0.96 },
		searchFillL = { 0.990, 0.992, 1.000, 1.00 },
		searchStrokeD = { 0.340, 0.310, 0.250, 0.85 },
		searchStrokeL = { 0.600, 0.650, 0.740, 0.90 },
		-- Filter chips (quiet native charcoal + Blizzard gold active)
		chipInactFillD = { 0.085, 0.088, 0.096, 0.94 },
		chipInactStrokeD = { 0.300, 0.280, 0.240, 0.65 },
		chipInactTextD = { 0.780, 0.760, 0.720, 1.00 },
		chipActFillD = { 0.240, 0.180, 0.070, 0.96 },
		chipActStrokeD = { 0.840, 0.650, 0.240, 0.94 },
		chipActTextD = { 1.000, 0.940, 0.740, 1.00 },
		chipInactFillL = { 0.920, 0.930, 0.955, 1.00 },
		chipInactStrokeL = { 0.000, 0.000, 0.000, 0.14 },
		chipInactTextL = { 0.220, 0.250, 0.300, 1.00 },
		chipActFillL = { 0.140, 0.380, 0.680, 1.00 },
		chipActStrokeL = { 0.100, 0.280, 0.520, 1.00 },
		chipActTextL = { 1.000, 1.000, 1.000, 1.00 },
		-- Footer / Action buttons (vibrant gold-rimmed crimson CTA, neutral Blizzard Cancel Auction)
		ctaFillD = { 0.680, 0.125, 0.135, 0.98 },
		ctaStrokeD = { 0.940, 0.700, 0.260, 0.94 },
		ctaTextD = { 1.000, 0.980, 0.940, 1.00 },
		ctaFillL = { 0.780, 0.140, 0.160, 1.00 },
		ctaStrokeL = { 0.600, 0.100, 0.120, 0.94 },
		ctaTextL = { 1.000, 1.000, 1.000, 1.00 },
		neutralFillD = { 0.115, 0.118, 0.130, 0.96 },
		neutralStrokeD = { 0.520, 0.420, 0.220, 0.82 },
		neutralTextD = { 0.920, 0.900, 0.860, 1.00 },
		neutralFillL = { 0.900, 0.920, 0.955, 1.00 },
		neutralStrokeL = { 0.460, 0.500, 0.580, 0.72 },
		neutralTextL = { 0.140, 0.170, 0.220, 1.00 },
		confirmFill = { 0.500, 0.300, 0.040, 0.98 },
		confirmStroke = { 0.960, 0.760, 0.260, 0.96 },
		confirmText = { 1.000, 0.960, 0.820, 1.00 },
		-- Inline row Cancel pills (calm charcoal for safe, crisp crimson for undercut)
		rowPillFillD = { 0.130, 0.135, 0.148, 0.92 },
		rowPillStrokeD = { 0.350, 0.320, 0.270, 0.72 },
		rowPillTextD = { 0.860, 0.840, 0.800, 1.00 },
		rowPillFillL = { 0.910, 0.925, 0.955, 1.00 },
		rowPillStrokeL = { 0.500, 0.540, 0.620, 0.68 },
		rowPillTextL = { 0.160, 0.190, 0.240, 1.00 },
		rowUcFillD = { 0.540, 0.105, 0.115, 0.94 },
		rowUcStrokeD = { 0.780, 0.280, 0.260, 0.82 },
		rowUcTextD = { 1.000, 0.940, 0.900, 1.00 },
		rowUcFillL = { 0.800, 0.160, 0.180, 0.96 },
		rowUcStrokeL = { 0.620, 0.110, 0.130, 0.90 },
		rowUcTextL = { 1.000, 0.980, 0.960, 1.00 },
		-- Hover & accents
		hoverNormalD = { 1.000, 0.960, 0.860, 0.07 },
		hoverNormalL = { 0.000, 0.000, 0.000, 0.05 },
		hoverOneClick = { 0.920, 0.240, 0.160, 0.24 },
		depthDarkBase = { 0.960, 0.780, 0.340, 1.00 },
		depthDarkOwn = { 0.240, 0.920, 0.540, 1.00 },
		depthLightBase = { 0.850, 0.680, 0.260, 1.00 },
		depthLightOwn = { 0.180, 0.780, 0.420, 1.00 },
		sparkUp = { 0.190, 0.820, 0.350, 1.00 },
		sparkDn = { 1.000, 0.270, 0.230, 1.00 },
		sparkFl = { 0.350, 0.780, 0.980, 1.00 },
	}

	-- Consolidated UI state & widget table (keeps Lua 5.1 upvalues minimal)
	local UI = {
		initialized = false,
		attachedHost = nil,
		attachedLib = nil,
		tabFrame = nil,
		tabBtn = nil,
		activeSubTab = "auctions",
		lastChromeKey = nil,
		lastLayoutW = -1,
		isWide = true,
		isWideTop = true,
		lastAuctionsColKey = nil,
		lastMarketColKey = nil,
		lastHistoryColKey = nil,
		lastAHdrGrp = nil,
		lastAHdrGrpLabel = nil,
		leftScrollOffset = 0,
		auctionsScrollOffset = 0,
		marketScrollOffset = 0,
		queueScrollOffset = 0,
		historyScrollOffset = 0,
		hoverFreezeActive = false,
		frozenRows = nil,
		deferredRender = false,
		historyCacheKey = nil,
		historyCacheRows = {},
		chipCounts = {},
		filteredMarketRungs = {},
		didOnShowRefresh = false,
		searchFocused = false,
		w = {},
	}
	AHCancelTab.activeSubTab = UI.activeSubTab
	AHCancelTab.w = UI.w

	-- Consolidated internal helpers table (keeps per-function upvalues tiny)
	local H = {}

	function H.clearHoverFreeze()
		UI.hoverFreezeActive = false
		UI.frozenRows = nil
		UI.deferredRender = false
	end

	function H.isLightTheme()
		local c = ns.AHChrome
		if c and type(c.IsLightTheme) == "function" then return c.IsLightTheme() end
		return ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() == "light" and true or false
	end

	function H.getSkinKey()
		return (ns.Theme and type(ns.Theme.GetSkin) == "function" and ns.Theme.GetSkin()) or "default"
	end

	function H.palHex(key, fb)
		local c = ns.AHChrome
		if c and type(c.PalHex) == "function" then return c.PalHex(key, fb) end
		return "|cff" .. tostring(fb or "ffffff")
	end

	function H.fmtCoin(copper, overrideHex, signed)
		if copper ~= nil and overrideHex == nil and not signed then
			local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
			local isL = H.isLightTheme()
			local sk = H.getSkinKey()
			local cache = UI.coinCache
			if not cache or UI.coinCacheRev ~= curRev or UI.coinCacheLight ~= isL or UI.coinCacheSkin ~= sk or (UI.coinCacheN or 0) >= 256 then
				cache = cache or {}
				for k in pairs(cache) do cache[k] = nil end
				UI.coinCache = cache
				UI.coinCacheRev = curRev
				UI.coinCacheLight = isL
				UI.coinCacheSkin = sk
				UI.coinCacheN = 0
			end
			local hit = cache[copper]
			if hit ~= nil then return hit end
			local c = ns.AHChrome
			local out = (c and type(c.FormatCoinMoney) == "function") and c.FormatCoinMoney(copper, nil, nil) or (tostring(copper) .. "c")
			cache[copper] = out
			UI.coinCacheN = (UI.coinCacheN or 0) + 1
			return out
		end
		local c = ns.AHChrome
		if c and type(c.FormatCoinMoney) == "function" then
			return c.FormatCoinMoney(copper, overrideHex, signed)
		end
		return tostring(copper or 0) .. "c"
	end

	function H.applyFont(fs, sz, weight)
		local c = ns.AHChrome
		if c and type(c.ApplySafeFont) == "function" then
			c.ApplySafeFont(fs, sz, weight)
		end
	end

	function H.getQualRGB(q)
		local c = ns.AHChrome
		if c and type(c.GetQualityRGB) == "function" then
			return c.GetQualityRGB(q)
		end
		return 1, 1, 1
	end

	function H.getQualHex(q, isLight, skinKey)
		local sk = skinKey or H.getSkinKey()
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
			local qr, qg, qb = H.getQualRGB(qi)
			hex = string.format("|cff%02x%02x%02x", math.floor(qr * 255 + 0.5), math.floor(qg * 255 + 0.5), math.floor(qb * 255 + 0.5))
			cache[qi] = hex
		end
		return hex
	end

	function H.resolveIcon(itemID)
		local c = ns.AHChrome
		if c and type(c.ResolveIconTex) == "function" then
			return c.ResolveIconTex(itemID)
		end
		return ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark"
	end

	function H.isWidgetFrame(f)
		if f == nil then return false end
		return ((f.IsObjectType and f:IsObjectType("Frame")) or (f.GetObjectType and f:GetObjectType() == "Frame")) and true or false
	end

	function H.isHostAHFull()
		local ahf = _G.AuctionHouseFrame
		return ahf ~= nil and type(ahf) == "table" and ahf.Tabs ~= nil and #ahf.Tabs > 0 and ahf.SetDisplayMode ~= nil
	end

	function H.isAHOpensafe()
		local ahf = _G.AuctionHouseFrame
		return (ahf and ahf.IsShown and ahf:IsShown()) and true or false
	end

	function H.getTabFrameWidth()
		local tw = (UI.tabFrame and UI.tabFrame.GetWidth and UI.tabFrame:GetWidth()) or 0
		if tw >= 500 then return math.floor(tw + 0.5) end
		local ahf = _G.AuctionHouseFrame
		local ahW = (ahf and ahf.GetWidth and ahf:GetWidth()) or 0
		if ahW >= 520 then return math.floor(ahW - 12 + 0.5) end
		return 784
	end

	function H.getVisibleRowCount(area, rowH, maxRows, minRows)
		local h = (area and area.GetHeight and area:GetHeight()) or 0
		local floorMin = minRows or 3
		if h >= (rowH * floorMin) then
			return math.max(floorMin, math.min(maxRows, math.floor(h / rowH)))
		end
		local tfH = (UI.tabFrame and UI.tabFrame.GetHeight and UI.tabFrame:GetHeight()) or 0
		if tfH < 300 then
			local ahf = _G.AuctionHouseFrame
			local ahH = (ahf and ahf.GetHeight and ahf:GetHeight()) or 0
			if ahH >= 360 then tfH = ahH - 52 end
		end
		if tfH >= 300 then
			local estH = math.max(rowH * floorMin, tfH - 70 - 42 - 26)
			return math.max(floorMin, math.min(maxRows, math.floor(estH / rowH)))
		end
		return maxRows
	end

	function H.makeFramedBtn(parent, w, h, label, fontSize, opts)
		local merged = { pulse = true, cornerSize = 5 }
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

	function H.makeLightScrollbar(parent, onStep, onSetOffset)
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

	function H.addTip(widget, title, bodyFnOrText)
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

	function H.makeCheckToggle(parent, label, onToggle)
		local btn = _G.CreateFrame("CheckButton", nil, parent)
		btn:SetSize(14, 14)
		btn._checked = false
		btn._hovered = false
		btn.IsChecked = function(self) return self:GetChecked() and true or false end

		local bg = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
		bg:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
		bg:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
		btn._bg = bg

		local bTop = btn:CreateTexture(nil, "BORDER", nil, 0)
		bTop:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
		bTop:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
		bTop:SetHeight(1)
		local bBot = btn:CreateTexture(nil, "BORDER", nil, 0)
		bBot:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
		bBot:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
		bBot:SetHeight(1)
		local bLeft = btn:CreateTexture(nil, "BORDER", nil, 0)
		bLeft:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, -1)
		bLeft:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 1)
		bLeft:SetWidth(1)
		local bRight = btn:CreateTexture(nil, "BORDER", nil, 0)
		bRight:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, -1)
		bRight:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 1)
		bRight:SetWidth(1)
		btn._borders = { bTop, bBot, bLeft, bRight }

		local tick = btn:CreateTexture(nil, "OVERLAY", nil, 2)
		tick:SetSize(10, 10)
		tick:SetPoint("CENTER", btn, "CENTER", 0, 0)
		local tickTex = (ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.icon_check)
			or "Interface\\AddOns\\MerchantMaster\\Assets\\apple\\icon_check"
		if tick.SetTexture then tick:SetTexture(tickTex) end
		tick:Hide()
		btn._tick = tick

		local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint("LEFT", btn, "RIGHT", 6, 0)
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(false)
		H.applyFont(fs, 9.5, "semibold")
		fs:SetText(label)
		btn.Text = fs
		btn.label = fs
		btn.labelFs = fs

		local function updateHitRect()
			if not btn.SetHitRectInsets then return end
			local sw = (fs.GetStringWidth and fs:GetStringWidth()) or 0
			if sw <= 0 then sw = #tostring(label or "") * 6 end
			local rightExtent = math.min(82, math.max(24, math.ceil(sw) + 8))
			btn:SetHitRectInsets(0, -rightExtent, -4, -4)
		end
		updateHitRect()
		btn.UpdateHitRect = updateHitRect

		function btn:PaintCheck(isLight)
			local light = (isLight ~= nil) and isLight or H.isLightTheme()
			local on = self:GetChecked() and true or false
			local hov = self._hovered == true
			local fill = light
				and (on and ST.chkBgOnL or ST.chkBgOffL)
				or (on and ST.chkBgOnD or ST.chkBgOffD)
			local bd = light
				and (on and ST.chkBdOnL or ST.chkBdOffL)
				or (hov and ST.chkBdHovD or (on and ST.chkBdOnD or ST.chkBdOffD))
			local tc = light and ST.chkTickL or ST.chkTickD
			self._bg:SetColorTexture(fill[1], fill[2], fill[3], fill[4])
			for i = 1, 4 do
				self._borders[i]:SetColorTexture(bd[1], bd[2], bd[3], bd[4])
			end
			if self._tick.SetVertexColor then
				self._tick:SetVertexColor(tc[1], tc[2], tc[3], tc[4])
			end
			H.setShownCached(self._tick, on)
		end

		local origSetChecked = btn.SetChecked
		function btn:SetChecked(val)
			local b = (val and true or false)
			self._checked = b
			if origSetChecked then origSetChecked(self, b) end
			self:PaintCheck()
		end
		if not btn.GetChecked then
			function btn:GetChecked() return self._checked == true end
		end

		btn:SetScript("OnEnter", function(self)
			self._hovered = true
			self:PaintCheck()
		end)
		btn:SetScript("OnLeave", function(self)
			self._hovered = false
			self:PaintCheck()
		end)
		btn:SetScript("OnClick", function(self)
			local on = self:GetChecked() and true or false
			self._checked = on
			self:PaintCheck()
			if onToggle then onToggle(on) end
		end)
		btn:PaintCheck()
		return btn
	end

	function H.setShownCached(w, show)
		local c = ns.AHChrome
		if c and type(c.SetShownCached) == "function" then
			c.SetShownCached(w, show)
			return
		end
		if not w then return end
		if show then w:Show() else w:Hide() end
	end

	function H.setTextCached(fs, txt)
		local c = ns.AHChrome
		if c and type(c.SetFontTextCached) == "function" then
			c.SetFontTextCached(fs, txt)
			return
		end
		if fs and fs._mmCachedText ~= txt then
			fs._mmCachedText = txt
			fs:SetText(txt)
		end
	end

	function H.setBtnTextCached(btn, txt)
		local c = ns.AHChrome
		if c and type(c.SetButtonTextCached) == "function" then
			c.SetButtonTextCached(btn, txt)
			return
		end
		if btn and btn._mmCachedText ~= txt then
			btn._mmCachedText = txt
			btn:SetText(txt)
		end
	end

	function H.paintBtnCached(btn, sig, fill, stroke, textCol)
		local c = ns.AHChrome
		if c and type(c.PaintButtonCached) == "function" then
			c.PaintButtonCached(btn, sig, fill, stroke, textCol)
			return
		end
		if btn and btn._mmLastPaintSig ~= sig then
			btn._mmLastPaintSig = sig
			if type(btn.PaintStyle) == "function" then
				btn:PaintStyle(fill, stroke, textCol)
			end
		end
	end

	function H.syncBtnStateAndPaint(btn, en, sig, fill, stroke, textCol)
		local c = ns.AHChrome
		if c and type(c.SyncButtonStateAndPaint) == "function" then
			c.SyncButtonStateAndPaint(btn, en, sig, fill, stroke, textCol)
			return
		end
		local b = (en == true)
		if btn and btn._mmCachedEnabled ~= b then
			btn._mmCachedEnabled = b
			btn:SetEnabled(b)
		end
		H.paintBtnCached(btn, sig, fill, stroke, textCol)
	end

	function H.paintChip(btn, active, isLight, skinKey)
		if not btn then return end
		local sig = (active and "1:" or "0:") .. (isLight and "L:" or "D:") .. tostring(skinKey)
		local fill = active
			and (isLight and ST.chipActFillL or ST.chipActFillD)
			or (isLight and ST.chipInactFillL or ST.chipInactFillD)
		local stroke = active
			and (isLight and ST.chipActStrokeL or ST.chipActStrokeD)
			or (isLight and ST.chipInactStrokeL or ST.chipInactStrokeD)
		local txt = active
			and (isLight and ST.chipActTextL or ST.chipActTextD)
			or (isLight and ST.chipInactTextL or ST.chipInactTextD)
		H.paintBtnCached(btn, sig, fill, stroke, txt)
	end

	function H.formatInt(n)
		local v = math.floor(tonumber(n) or 0)
		if v < 1000 and v > -1000 then return tostring(v) end
		local s = tostring(v)
		local out, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
		while k > 0 do
			out, k = out:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
		end
		return out
	end

	function H.formatTimeLeft(sec, band)
		local s = tonumber(sec)
		if s and s > 0 then
			if s < 1800 then return "<30m"
			elseif s < 3600 then return string.format("%dm", math.floor(s / 60))
			elseif s < 7200 then
				local hrs = math.floor(s / 3600)
				local mins = math.floor((s % 3600) / 60)
				return mins > 0 and string.format("%dh %dm", hrs, mins) or string.format("%dh", hrs)
			else
				return string.format("%dh", math.floor(s / 3600))
			end
		end
		return ST.timeBandLabels[band or -1] or "-"
	end

	function H.formatSoldEta(sec)
		local s = tonumber(sec)
		if s and s > 0 then
			if s < 60 then return "<1m"
			elseif s <= 3600 then return string.format("%dm", math.floor(s / 60))
			elseif s < 7200 then
				local hrs = math.floor(s / 3600)
				local mins = math.floor((s % 3600) / 60)
				return mins > 0 and string.format("%dh %dm", hrs, mins) or string.format("%dh", hrs)
			else
				return string.format("%dh", math.floor(s / 3600))
			end
		end
		return "Mail"
	end

	function H.formatRelativeAge(wallTs)
		local ts = tonumber(wallTs)
		if not ts or ts <= 0 then return "Just now" end
		local nowSec = (_G.time and tonumber(_G.time())) or ts
		local diff = math.max(0, math.floor(nowSec - ts))
		if diff < 60 then return "Just now"
		elseif diff < 3600 then return string.format("%dm ago", math.floor(diff / 60))
		else return string.format("%dh ago", math.floor(diff / 3600)) end
	end

	function H.getOverviewUndercutTag(row, isLight)
		if not row then return "-", H.palHex("hexMuted", "98989d") end
		if row.isCanceled then
			return "Canceled", H.palHex("hexMuted", "98989d")
		end
		if row.isSold then
			return "Sold", H.palHex("hexPositive", "30d158")
		end
		if row.pendingCancel then
			return "...", H.palHex("hexInfo", "56d4e8")
		end
		local st = row.status
		if st == "undercut" then
			return "Undercut", H.palHex("hexDanger", "ff4d45")
		elseif st == "cached_undercut" then
			return "~Undercut", H.palHex("hexWarning", "ff9230")
		elseif st == "own_alt" or st == "own_alt_est" then
			return "Own Alt", H.palHex("hexInfo", isLight and "1064b0" or "56d4e8")
		elseif st == "has_bid" then
			return "Bid", H.palHex("hexGold", isLight and "8a5a00" or "f5cc5c")
		elseif st == "safe" then
			return "Safe", H.palHex("hexPositive", "30d158")
		elseif st == "hold_micro_grief" or st == "hold_below_cost" or st == "hold_deposit_roi" then
			return "Hold", H.palHex("hexWarning", "ff9230")
		elseif st == "cached_safe" then
			return "~Safe", isLight and "|cff2e7d52" or "|cff6bbf84"
		elseif st == "no_results" then
			return "N/A", H.palHex("hexMuted", "98989d")
		elseif st == "ambiguous" then
			return "Ambiguous", H.palHex("hexWarning", "ff9230")
		elseif st == "timeout" or st == "error" then
			return "Error", H.palHex("hexWarning", "ff9230")
		end
		return "?", H.palHex("hexMuted", "98989d")
	end

	function H.getGroupBadgeAndHex(grp, isLight)
		if not grp then
			return "", H.palHex("hexMuted", "98989d")
		end
		if (grp.undercutCount or 0) > 0 then
			return tostring(grp.undercutCount), H.palHex("hexDanger", "ff4d45")
		elseif (grp.cachedUndercutCount or 0) > 0 then
			return "~" .. tostring(grp.cachedUndercutCount), H.palHex("hexWarning", "ff9230")
		elseif (grp.pendingCount or 0) > 0 then
			return "...", H.palHex("hexInfo", isLight and "1064b0" or "56d4e8")
		elseif (grp.ownAltCount or 0) > 0 then
			return "Alt", H.palHex("hexInfo", isLight and "1064b0" or "56d4e8")
		elseif (grp.hasBidCount or 0) > 0 then
			return "Bid", H.palHex("hexGold", isLight and "8a5a00" or "f5cc5c")
		elseif (grp.openCount or 0) > 0 and (grp.safeCount or 0) > 0 then
			return "Safe", H.palHex("hexPositive", "30d158")
		elseif (grp.openCount or 0) == 0 and (grp.soldCount or 0) > 0 then
			return "Sold", H.palHex("hexPositive", "30d158")
		elseif (grp.openCount or 0) > 0 then
			return tostring(grp.openCount), H.palHex("hexMuted", "98989d")
		elseif (grp.canceledCount or 0) > 0 then
			return "-", H.palHex("hexMuted", "8a8880")
		end
		return "-", H.palHex("hexMuted", "8a8880")
	end

	function H.syncCancelNextLabelAnchor(btn, hasKeycap)
		if not (btn and btn.fs) then return end
		btn._hasKeycap = (hasKeycap == true)
		btn.fs:ClearAllPoints()
		if hasKeycap and btn.keycap then
			btn.fs:SetPoint("LEFT", btn, "LEFT", 8, 0)
			btn.fs:SetPoint("RIGHT", btn.keycap, "LEFT", -4, 0)
		else
			btn.fs:SetPoint("LEFT", btn, "LEFT", 4, 0)
			btn.fs:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
		end
	end

	function H.handleCancelClick(auctionID)
		local eng = ns.AHCancelEngine
		if not (eng and auctionID) then return end
		local st = eng.GetState()
		local cc = st and st.cancelConfirm
		if cc and cc.auctionID == auctionID then
			eng.RequestCancel(auctionID, true)
		else
			eng.RequestCancel(auctionID)
		end
	end

	function H.isCancelSpaceEligible()
		local eng = ns.AHCancelEngine
		local st = eng and eng.GetState and eng.GetState() or nil
		local isLegacy = (_G.IsUsingLegacyAuctionClient and _G.IsUsingLegacyAuctionClient() == true)
		local hasTarget = st ~= nil and ((st.undercutQueue and #st.undercutQueue > 0) or st.cancelConfirm ~= nil)
		return (not isLegacy) and H.isAHOpensafe() and AHCancelTab.IsShown() and hasTarget
	end

	function H.flushMarketUndercut()
		if ns.MarketScan and type(ns.MarketScan.FlushUndercutRefresh) == "function" then
			pcall(ns.MarketScan.FlushUndercutRefresh)
		end
	end

	function H.syncSearchChrome()
		local W = UI.w
		if not W.searchBox then return end
		local txt = W.searchBox:GetText() or ""
		local hasTxt = (txt ~= "")
		H.setShownCached(W.searchPlaceholder, (not hasTxt) and (not UI.searchFocused))
		H.setShownCached(W.clearSearchBtn, hasTxt)
	end

	-----------------------------------------------------------------------------------------------
	-- Modular UI Builders
	-----------------------------------------------------------------------------------------------

	function H.buildTopStrip(tabFrame)
		local W = UI.w
		local c = ns.AHChrome

		local topStrip = _G.CreateFrame("Frame", nil, tabFrame)
		topStrip:SetHeight(58)
		topStrip:SetPoint("TOPLEFT", tabFrame, "TOPLEFT", 10, -6)
		topStrip:SetPoint("TOPRIGHT", tabFrame, "TOPRIGHT", -10, -6)
		W.topStrip = topStrip
		AHCancelTab.topStrip = topStrip
		AHCancelTab.topBar = topStrip

		-- Row 1 (26px): Search Box (left) | Plain Summary Text (center) | Refresh Icon Button (right)
		local row1 = _G.CreateFrame("Frame", nil, topStrip)
		row1:SetHeight(26)
		row1:SetPoint("TOPLEFT", topStrip, "TOPLEFT", 0, 0)
		row1:SetPoint("TOPRIGHT", topStrip, "TOPRIGHT", 0, 0)
		W.topRow1 = row1

		local searchBox = _G.CreateFrame("EditBox", "MerchantMasterAHCancelSearchBox", row1)
		searchBox:SetSize(196, 24)
		searchBox:SetPoint("LEFT", row1, "LEFT", 0, 0)
		if searchBox.SetAutoFocus then searchBox:SetAutoFocus(false) end
		if searchBox.SetJustifyH then searchBox:SetJustifyH("LEFT") end
		if searchBox.SetTextInsets then searchBox:SetTextInsets(23, 20, 0, 0) end
		H.applyFont(searchBox, 10, "regular")
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			searchBox.plate = ns.Theme.NineApple(searchBox, "glass_r8",
				ST.searchFillD, ST.searchStrokeD,
				{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		end
		if searchBox.SetTextColor then searchBox:SetTextColor(0.95, 0.94, 0.90, 1) end

		local sIcon = searchBox:CreateTexture(nil, "ARTWORK", nil, 1)
		sIcon:SetSize(12, 12)
		sIcon:SetPoint("LEFT", searchBox, "LEFT", 7, 0)
		local sTex = (ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.icon_search)
			or "Interface\\AddOns\\MerchantMaster\\Assets\\apple\\icon_search"
		if sIcon.SetTexture then sIcon:SetTexture(sTex) end
		W.searchIcon = sIcon

		local ph = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		ph:SetPoint("LEFT", searchBox, "LEFT", 23, 0)
		ph:SetPoint("RIGHT", searchBox, "RIGHT", -20, 0)
		ph:SetJustifyH("LEFT")
		ph:SetWordWrap(false)
		H.applyFont(ph, 10, "regular")
		ph:SetText("Search")
		W.searchPlaceholder = ph

		local clearBtn = _G.CreateFrame("Button", nil, searchBox)
		clearBtn:SetSize(16, 16)
		clearBtn:SetPoint("RIGHT", searchBox, "RIGHT", -4, 0)
		local clearFs = clearBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		clearFs:SetAllPoints(clearBtn)
		clearFs:SetJustifyH("CENTER")
		if clearFs.SetJustifyV then clearFs:SetJustifyV("MIDDLE") end
		H.applyFont(clearFs, 10, "bold")
		clearFs:SetText("x")
		clearBtn.fs = clearFs
		clearBtn:SetScript("OnClick", function()
			H.clearHoverFreeze()
			searchBox:SetText("")
			if searchBox.ClearFocus then searchBox:ClearFocus() end
			UI.searchFocused = false
			UI.auctionsScrollOffset = 0
			H.syncSearchChrome()
			local eng = ns.AHCancelEngine
			if eng and eng.SetSearchText then eng.SetSearchText("") end
		end)
		clearBtn:Hide()
		W.clearSearchBtn = clearBtn

		searchBox:SetScript("OnEscapePressed", function(self) if self.ClearFocus then self:ClearFocus() end end)
		searchBox:SetScript("OnEnterPressed", function(self) if self.ClearFocus then self:ClearFocus() end end)
		searchBox:SetScript("OnEditFocusGained", function()
			UI.searchFocused = true
			H.syncSearchChrome()
		end)
		searchBox:SetScript("OnEditFocusLost", function()
			UI.searchFocused = false
			H.syncSearchChrome()
		end)
		searchBox:SetScript("OnTextChanged", function(self)
			H.clearHoverFreeze()
			UI.auctionsScrollOffset = 0
			H.syncSearchChrome()
			local eng = ns.AHCancelEngine
			if eng and eng.SetSearchText then
				eng.SetSearchText(self:GetText() or "")
			end
		end)
		if c and type(c.HookEditBoxForSpace) == "function" then
			c.HookEditBoxForSpace(searchBox, AHCancelTab.SyncSpaceBinding)
		end
		W.searchBox = searchBox
		AHCancelTab.searchBox = searchBox

		-- Top-right square Refresh Icon Button (Blizzard Auctions & Auctionator style)
		local refreshBtn = H.makeFramedBtn(row1, 24, 24, "", 10, { cornerSize = 4 })
		refreshBtn:SetPoint("RIGHT", row1, "RIGHT", 0, 0)
		local rIcon = refreshBtn:CreateTexture(nil, "OVERLAY", nil, 1)
		rIcon:SetSize(13, 13)
		rIcon:SetPoint("CENTER", refreshBtn, "CENTER", 0, 0)
		local rTex = (ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.icon_refresh)
			or "Interface\\AddOns\\MerchantMaster\\Assets\\apple\\icon_refresh"
		if rIcon.SetTexture then rIcon:SetTexture(rTex) end
		refreshBtn.icon = rIcon
		refreshBtn:SetScript("OnClick", function()
			local eng = ns.AHCancelEngine
			if eng and eng.RefreshOwned then eng.RefreshOwned(false) end
		end)
		H.addTip(refreshBtn, "Refresh Auctions", "Listings auto-refresh when opening MM Cancel. Click to force a hard refresh and clear cached undercut verdicts.")
		W.refreshBtn = refreshBtn
		AHCancelTab.refreshBtn = refreshBtn

		-- Center: Plain Auctionator-style text summary (zero cards, zero borders, zero slabs)
		local summaryFs = row1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		summaryFs:SetPoint("LEFT", searchBox, "RIGHT", 14, 0)
		summaryFs:SetPoint("RIGHT", refreshBtn, "LEFT", -12, 0)
		summaryFs:SetHeight(24)
		summaryFs:SetJustifyH("LEFT")
		if summaryFs.SetJustifyV then summaryFs:SetJustifyV("MIDDLE") end
		summaryFs:SetWordWrap(false)
		H.applyFont(summaryFs, 10.5, "semibold")
		W.summaryFs = summaryFs
		AHCancelTab.summaryFs = summaryFs

		-- Row 2 (22px): 5 Compact Filter Chips (left) | Live Status Text + Skip Own Alts (right)
		local row2 = _G.CreateFrame("Frame", nil, topStrip)
		row2:SetHeight(22)
		row2:SetPoint("TOPLEFT", topStrip, "TOPLEFT", 0, -31)
		row2:SetPoint("TOPRIGHT", topStrip, "TOPRIGHT", 0, -31)
		W.topRow2 = row2

		W.filterChips = {}
		for idx = 1, #FILTER_SPECS do
			local spec = FILTER_SPECS[idx]
			local chip = H.makeFramedBtn(row2, spec.wWide, 20, spec.label, 9, { cornerSize = 4 })
			chip._filterKey = spec.key
			if idx == 1 then
				chip:SetPoint("LEFT", row2, "LEFT", 0, 0)
			else
				chip:SetPoint("LEFT", W.filterChips[idx - 1], "RIGHT", 4, 0)
			end
			chip:SetScript("OnClick", function()
				H.clearHoverFreeze()
				if searchBox.ClearFocus then searchBox:ClearFocus() end
				UI.auctionsScrollOffset = 0
				local eng = ns.AHCancelEngine
				if eng and eng.SetFilter then eng.SetFilter(spec.key) end
			end)
			W.filterChips[idx] = chip
		end
		AHCancelTab.filterChips = W.filterChips

		local skipAltsCheck = H.makeCheckToggle(row2, "Skip Own Alts", function(checked)
			local eng = ns.AHCancelEngine
			if eng and eng.SetOption then
				eng.SetOption("skipOwnAlts", checked)
				eng.SetOption("skipEstimatedAlts", checked)
			end
		end)
		skipAltsCheck:SetPoint("RIGHT", row2, "RIGHT", -82, 0)
		if skipAltsCheck.labelFs then
			skipAltsCheck.labelFs:SetPoint("RIGHT", row2, "RIGHT", -2, 0)
		end
		local initEng = ns.AHCancelEngine
		local initSt = initEng and initEng.GetState and initEng.GetState() or nil
		local initSkip = not (initSt and initSt.options and (initSt.options.skipOwnAlts == false or initSt.options.skipEstimatedAlts == false))
		skipAltsCheck:SetChecked(initSkip)
		UI.lastSkipAlts = initSkip
		H.addTip(skipAltsCheck, "Skip Own Alts", "Exclude auctions undercut only by your own alts (verified or estimated) from Cancel Next.")
		W.skipAltsCheck = skipAltsCheck
		AHCancelTab.skipAltsCheck = skipAltsCheck

		local statusFs = row2:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		statusFs:SetPoint("LEFT", W.filterChips[#W.filterChips], "RIGHT", 8, 0)
		statusFs:SetPoint("RIGHT", skipAltsCheck, "LEFT", -8, 0)
		statusFs:SetHeight(20)
		statusFs:SetJustifyH("RIGHT")
		if statusFs.SetJustifyV then statusFs:SetJustifyV("MIDDLE") end
		statusFs:SetWordWrap(false)
		H.applyFont(statusFs, 9.5, "regular")
		W.statusFs = statusFs
		W.noticeFs = statusFs
		AHCancelTab.statusFs = statusFs
		AHCancelTab.noticeFs = statusFs

		-- Hairline 2px scan progress bar along bottom edge of topStrip (shown ONLY while scanning)
		local progTrack = _G.CreateFrame("Frame", nil, topStrip)
		progTrack:SetHeight(2)
		progTrack:SetPoint("BOTTOMLEFT", topStrip, "BOTTOMLEFT", 0, 0)
		progTrack:SetPoint("BOTTOMRIGHT", topStrip, "BOTTOMRIGHT", 0, 0)
		local progBg = progTrack:CreateTexture(nil, "BACKGROUND", nil, 0)
		progBg:SetAllPoints()
		progBg:SetColorTexture(1, 1, 1, 0.08)
		progTrack.bg = progBg
		local progFill = progTrack:CreateTexture(nil, "ARTWORK", nil, 0)
		progFill:SetPoint("TOPLEFT", progTrack, "TOPLEFT", 0, 0)
		progFill:SetPoint("BOTTOMLEFT", progTrack, "BOTTOMLEFT", 0, 0)
		progFill:SetWidth(2)
		progFill:SetColorTexture(0.92, 0.72, 0.24, 0.95)
		progTrack:Hide()
		W.progTrack = progTrack
		W.progBg = progBg
		W.progFill = progFill
	end

	function H.buildLeftPane(tabFrame)
		local W = UI.w
		local pane = _G.CreateFrame("Frame", nil, tabFrame)
		pane:SetWidth(184)
		pane:SetPoint("TOPLEFT", W.topStrip, "BOTTOMLEFT", 0, -6)
		pane:SetPoint("BOTTOMLEFT", tabFrame, "BOTTOMLEFT", 10, 42)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			pane.plate = ns.Theme.NineApple(pane, "glass_r8",
				ST.wellFillD, ST.wellStrokeD,
				{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		end
		W.leftPane = pane
		AHCancelTab.leftPane = pane

		local hdrBg = pane:CreateTexture(nil, "BACKGROUND", nil, 2)
		hdrBg:SetPoint("TOPLEFT", pane, "TOPLEFT", 1, -1)
		hdrBg:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -1, -1)
		hdrBg:SetHeight(22)
		W.leftHdrBg = hdrBg

		local hdrSep = pane:CreateTexture(nil, "ARTWORK", nil, 1)
		hdrSep:SetPoint("TOPLEFT", hdrBg, "BOTTOMLEFT", 0, 0)
		hdrSep:SetPoint("TOPRIGHT", hdrBg, "BOTTOMRIGHT", 0, 0)
		hdrSep:SetHeight(1)
		W.leftHdrSep = hdrSep

		local hdrFs = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hdrFs:SetPoint("LEFT", hdrBg, "LEFT", 8, 0)
		hdrFs:SetPoint("RIGHT", hdrBg, "RIGHT", -8, 0)
		hdrFs:SetJustifyH("LEFT")
		hdrFs:SetWordWrap(false)
		H.applyFont(hdrFs, 9, "semibold")
		hdrFs:SetText("Items")
		W.leftHdrFs = hdrFs

		local area = _G.CreateFrame("Frame", nil, pane)
		area:SetPoint("TOPLEFT", pane, "TOPLEFT", 1, -24)
		area:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -1, 2)
		W.leftArea = area
		AHCancelTab.leftArea = area

		local emptyFs = area:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		emptyFs:SetPoint("CENTER", area, "CENTER", 0, 0)
		emptyFs:SetWidth(144)
		emptyFs:SetJustifyH("CENTER")
		emptyFs:SetWordWrap(true)
		H.applyFont(emptyFs, 9.5, "regular")
		emptyFs:SetText("No auctions loaded.")
		emptyFs:Hide()
		W.leftEmptyFs = emptyFs

		local function setLeftScroll(newOff)
			local eng = ns.AHCancelEngine
			local st = eng and eng.GetState() or ST.emptyTbl
			local groups = st.itemGroups or ST.emptyTbl
			local totalEntries = (#groups > 0 or st.ownedLoaded) and (#groups + 1) or 0
			local vis = H.getVisibleRowCount(area, LEFT_ROW_H, LEFT_VISIBLE_ROWS, 3)
			local maxOff = math.max(0, totalEntries - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == UI.leftScrollOffset then return end
			UI.leftScrollOffset = clamped
			H.renderLeftList(st, H.isLightTheme(), true)
		end
		local function stepLeftScroll(delta)
			setLeftScroll(UI.leftScrollOffset - (delta > 0 and 1 or -1))
		end
		if area.EnableMouseWheel then area:EnableMouseWheel(true) end
		area:SetScript("OnMouseWheel", function(_, delta) stepLeftScroll(delta) end)
		W.leftScroll = H.makeLightScrollbar(area, stepLeftScroll, setLeftScroll)

		local rows = {}
		for i = 1, LEFT_VISIBLE_ROWS do
			local r = _G.CreateFrame("Button", nil, area)
			r:SetHeight(LEFT_ROW_H)
			r:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -((i - 1) * LEFT_ROW_H))
			r:SetPoint("TOPRIGHT", area, "TOPRIGHT", 0, -((i - 1) * LEFT_ROW_H))
			if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end

			r.bg = r:CreateTexture(nil, "BACKGROUND", nil, 0)
			r.bg:SetAllPoints()

			r.selBar = r:CreateTexture(nil, "ARTWORK", nil, 2)
			r.selBar:SetWidth(2)
			r.selBar:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
			r.selBar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 1)
			r.selBar:Hide()

			r.sep = r:CreateTexture(nil, "ARTWORK", nil, 0)
			r.sep:SetHeight(1)
			r.sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 4, 0)
			r.sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 0)

			r.hoverTex = r:CreateTexture(nil, "ARTWORK", nil, 1)
			r.hoverTex:SetAllPoints()
			r.hoverTex:Hide()

			r.icon = r:CreateTexture(nil, "ARTWORK", nil, 1)
			r.icon:SetSize(16, 16)
			r.icon:SetPoint("LEFT", r, "LEFT", 6, 0)
			r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			r.statusFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.statusFs:SetPoint("RIGHT", r, "RIGHT", -6, 0)
			r.statusFs:SetWidth(30)
			r.statusFs:SetJustifyH("RIGHT")
			r.statusFs:SetWordWrap(false)
			H.applyFont(r.statusFs, 8.5, "semibold")

			r.nameFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.nameFs:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
			r.nameFs:SetPoint("RIGHT", r.statusFs, "LEFT", -4, 0)
			r.nameFs:SetJustifyH("LEFT")
			r.nameFs:SetWordWrap(false)
			H.applyFont(r.nameFs, 9.5, "regular")

			-- Left rail strictly filters the overview table (Left-Click) or inspects Market Depth (Right-Click)
			r:SetScript("OnClick", function(self, btn)
				H.clearHoverFreeze()
				if W.searchBox and W.searchBox.ClearFocus then W.searchBox:ClearFocus() end
				UI.auctionsScrollOffset = 0
				local eng = ns.AHCancelEngine
				if not eng then return end
				if self._isAllEntry then
					if eng.SelectItemGroup then eng.SelectItemGroup(nil, true) end
					return
				end
				if self._groupKey and eng.SelectItemGroup then
					eng.SelectItemGroup(self._groupKey, true)
				end
				if btn == "RightButton" and self._primaryAuctionID then
					AHCancelTab.InspectAuction(self._primaryAuctionID)
				end
			end)

			r:SetScript("OnEnter", function(self)
				if not (self._isAllEntry or self._groupData) then return end
				local hc = H.isLightTheme() and ST.hoverNormalL or ST.hoverNormalD
				self.hoverTex:SetColorTexture(hc[1], hc[2], hc[3], hc[4])
				self.hoverTex:Show()
				if _G.GameTooltip and _G.GameTooltip.SetOwner then
					_G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					if self._isAllEntry then
						_G.GameTooltip:AddLine("All Auctions", 1.0, 0.85, 0.35)
						_G.GameTooltip:AddLine("Click to show all open, sold, and canceled auctions.", 0.90, 0.92, 0.94, true)
					else
						local g = self._groupData
						_G.GameTooltip:AddLine(tostring(g.name or "Item"), 1.0, 0.85, 0.35)
						if (g.openCount or 0) > 0 then
							_G.GameTooltip:AddLine(string.format("Open: %d (%s)", g.openCount, H.fmtCoin(g.totalOnSale)), 0.90, 0.92, 0.94)
						end
						if (g.soldCount or 0) > 0 then
							_G.GameTooltip:AddLine(string.format("Sold: %d (Incoming %s)", g.soldCount, H.fmtCoin(g.totalPending)), 0.19, 0.82, 0.35)
						end
						if (g.canceledCount or 0) > 0 then
							_G.GameTooltip:AddLine(string.format("Canceled (Session): %d", g.canceledCount), 0.65, 0.65, 0.68)
						end
						_G.GameTooltip:AddLine("Left-Click: Filter table | Right-Click: Market Depth", 0.68, 0.72, 0.78)
					end
					if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(_G.GameTooltip) end
					_G.GameTooltip:Show()
				end
			end)

			r:SetScript("OnLeave", function(self)
				self.hoverTex:Hide()
				if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
			end)

			r:Hide()
			rows[i] = r
		end
		W.leftRows = rows
		AHCancelTab.leftRows = rows
	end

	function H.buildAuctionsView(box)
		local W = UI.w
		local aView = _G.CreateFrame("Frame", nil, box)
		aView:SetAllPoints(box)
		W.auctionsView = aView

		local colBar = _G.CreateFrame("Frame", nil, aView)
		colBar:SetHeight(22)
		colBar:SetPoint("TOPLEFT", aView, "TOPLEFT", 1, -1)
		colBar:SetPoint("TOPRIGHT", aView, "TOPRIGHT", -1, -1)
		colBar.bg = colBar:CreateTexture(nil, "BACKGROUND", nil, 2)
		colBar.bg:SetAllPoints()
		W.aColBar = colBar

		local aHdrSep = aView:CreateTexture(nil, "ARTWORK", nil, 1)
		aHdrSep:SetPoint("TOPLEFT", colBar, "BOTTOMLEFT", 0, 0)
		aHdrSep:SetPoint("TOPRIGHT", colBar, "BOTTOMRIGHT", 0, 0)
		aHdrSep:SetHeight(1)
		W.aHdrSep = aHdrSep

		local divs = {}
		for d = 1, 6 do
			local dv = colBar:CreateTexture(nil, "ARTWORK", nil, 2)
			dv:SetWidth(1)
			dv:SetHeight(14)
			divs[d] = dv
		end
		W.aColDivs = divs

		local function mkColHdr(label, align)
			local fs = colBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetHeight(20)
			fs:SetJustifyH(align or "LEFT")
			if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
			fs:SetWordWrap(false)
			H.applyFont(fs, 9, "semibold")
			fs:SetText(label)
			return fs
		end
		W.aColName  = mkColHdr("Name", "LEFT")
		W.aColQty   = mkColHdr("Qty", "RIGHT")
		W.aColPrice = mkColHdr("Price / Net", "RIGHT")
		W.aColTime  = mkColHdr("Time Left", "RIGHT")
		W.aColUc    = mkColHdr("Status", "CENTER")
		W.aColInfo  = mkColHdr("Ahead / Info", "LEFT")
		W.aColAct   = mkColHdr("Cancel", "CENTER")
		-- Subtle active sort underline on the default Status sort column
		local sortAccent = colBar:CreateTexture(nil, "ARTWORK", nil, 3)
		sortAccent:SetHeight(2)
		sortAccent:SetColorTexture(0.92, 0.74, 0.28, 0.85)
		W.aSortAccent = sortAccent
		-- Alias aHdrFs to Name column header so group filter text updates cleanly without an extra bar
		W.aHdrFs = W.aColName
		AHCancelTab.aHdrFs = W.aColName

		local aArea = _G.CreateFrame("Frame", nil, aView)
		aArea:SetPoint("TOPLEFT", aView, "TOPLEFT", 1, -24)
		aArea:SetPoint("BOTTOMRIGHT", aView, "BOTTOMRIGHT", -1, 2)
		if aArea.HookScript then
			aArea:HookScript("OnSizeChanged", function()
				UI.lastAuctionsColKey = nil
				if AHCancelTab.IsShown() then
					local eng = ns.AHCancelEngine
					local st = (eng and eng.GetState and eng.GetState()) or ST.emptyTbl
					H.renderAuctionsOverview(st, H.isLightTheme(), true)
				end
			end)
		end
		W.auctionsArea = aArea
		AHCancelTab.auctionsArea = aArea

		local aEmptyFs = aArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		aEmptyFs:SetPoint("CENTER", aArea, "CENTER", 0, 0)
		aEmptyFs:SetWidth(280)
		aEmptyFs:SetJustifyH("CENTER")
		aEmptyFs:SetWordWrap(true)
		H.applyFont(aEmptyFs, 10, "regular")
		aEmptyFs:SetText("No auctions match the current filter.")
		aEmptyFs:Hide()
		W.auctionsEmptyFs = aEmptyFs

		local function setAuctionsScroll(newOff)
			local eng = ns.AHCancelEngine
			local st = eng and eng.GetState() or ST.emptyTbl
			local rows = (UI.hoverFreezeActive and UI.frozenRows) or st.filteredRows or ST.emptyTbl
			local vis = H.getVisibleRowCount(aArea, AUCTIONS_ROW_H, AUCTIONS_VISIBLE_ROWS, 3)
			local maxOff = math.max(0, #rows - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == UI.auctionsScrollOffset then return end
			UI.auctionsScrollOffset = clamped
			H.renderAuctionsOverview(st, H.isLightTheme(), true)
		end
		local function stepAuctionsScroll(d)
			setAuctionsScroll(UI.auctionsScrollOffset - (d > 0 and 1 or -1))
		end
		if aArea.EnableMouse then aArea:EnableMouse(true) end
		if aArea.EnableMouseWheel then aArea:EnableMouseWheel(true) end
		aArea:SetScript("OnMouseWheel", function(_, d) stepAuctionsScroll(d) end)
		W.auctionsScroll = H.makeLightScrollbar(aArea, stepAuctionsScroll, setAuctionsScroll)

		local aRows = {}
		for i = 1, AUCTIONS_VISIBLE_ROWS do
			local ar = _G.CreateFrame("Button", nil, aArea)
			ar:SetHeight(AUCTIONS_ROW_H)
			ar:SetPoint("TOPLEFT", aArea, "TOPLEFT", 0, -((i - 1) * AUCTIONS_ROW_H))
			ar:SetPoint("TOPRIGHT", aArea, "TOPRIGHT", 0, -((i - 1) * AUCTIONS_ROW_H))
			if ar.RegisterForClicks then ar:RegisterForClicks("LeftButtonUp", "RightButtonUp") end

			ar.bg = ar:CreateTexture(nil, "BACKGROUND", nil, 0)
			ar.bg:SetAllPoints()

			ar.accentBar = ar:CreateTexture(nil, "ARTWORK", nil, 2)
			ar.accentBar:SetWidth(3)
			ar.accentBar:SetPoint("TOPLEFT", ar, "TOPLEFT", 0, 0)
			ar.accentBar:SetPoint("BOTTOMLEFT", ar, "BOTTOMLEFT", 0, 1)
			ar.accentBar:Hide()

			ar.selTop = ar:CreateTexture(nil, "ARTWORK", nil, 2)
			ar.selTop:SetHeight(1)
			ar.selTop:SetPoint("TOPLEFT", ar, "TOPLEFT", 3, 0)
			ar.selTop:SetPoint("TOPRIGHT", ar, "TOPRIGHT", 0, 0)
			ar.selTop:Hide()

			ar.selBot = ar:CreateTexture(nil, "ARTWORK", nil, 2)
			ar.selBot:SetHeight(1)
			ar.selBot:SetPoint("BOTTOMLEFT", ar, "BOTTOMLEFT", 3, 0)
			ar.selBot:SetPoint("BOTTOMRIGHT", ar, "BOTTOMRIGHT", 0, 0)
			ar.selBot:Hide()

			ar.sep = ar:CreateTexture(nil, "ARTWORK", nil, 0)
			ar.sep:SetHeight(1)
			ar.sep:SetPoint("BOTTOMLEFT", ar, "BOTTOMLEFT", 4, 0)
			ar.sep:SetPoint("BOTTOMRIGHT", ar, "BOTTOMRIGHT", -4, 0)

			ar.hoverTex = ar:CreateTexture(nil, "ARTWORK", nil, 1)
			ar.hoverTex:SetAllPoints()
			ar.hoverTex:Hide()

			ar.icon = ar:CreateTexture(nil, "ARTWORK", nil, 1)
			ar.icon:SetSize(16, 16)
			ar.icon:SetPoint("LEFT", ar, "LEFT", 7, 0)
			ar.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			ar.cancelBtn = H.makeFramedBtn(ar, 56, 18, "Cancel", 8.5, { cornerSize = 4 })
			ar.cancelBtn:SetPoint("RIGHT", ar, "RIGHT", -8, 0)
			ar.cancelBtn:SetScript("OnClick", function()
				if ar._auctionID and ar._isCancelable then
					H.handleCancelClick(ar._auctionID)
				end
			end)

			local function mkCell(align, fSz, weight)
				local fs = ar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				fs:SetHeight(AUCTIONS_ROW_H)
				fs:SetJustifyH(align or "LEFT")
				if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
				fs:SetWordWrap(false)
				H.applyFont(fs, fSz or 9.5, weight or "regular")
				return fs
			end
			ar.cName  = mkCell("LEFT", 9.5, "semibold")
			ar.cQty   = mkCell("RIGHT", 9.5, "regular")
			ar.cPrice = mkCell("RIGHT", 9.5, "regular")
			ar.cTime  = mkCell("RIGHT", 9.0, "regular")
			ar.cUc    = mkCell("CENTER", 9.0, "bold")
			ar.cInfo  = mkCell("LEFT", 9.0, "regular")

			ar:SetScript("OnClick", function(self, btn)
				local aid = self._auctionID
				local rec = self._rowData
				if not (aid and rec) then return end
				if W.searchBox and W.searchBox.ClearFocus then W.searchBox:ClearFocus() end
				if btn == "RightButton" then
					AHCancelTab.InspectAuction(aid)
					return
				end
				local eng = ns.AHCancelEngine
				local st = eng and eng.GetState() or nil
				local oneClick = st and st.options and st.options.oneClickRowCancel == true
				local canAct = (not rec.isSold) and (not rec.isCanceled)
				if canAct and (oneClick or (_G.IsShiftKeyDown and _G.IsShiftKeyDown() == true)) then
					H.handleCancelClick(aid)
				elseif eng and eng.SelectAuction then
					eng.SelectAuction(aid, true)
				end
			end)

			ar:SetScript("OnEnter", function(self)
				local rec = self._rowData
				if not rec then return end
				local eng = ns.AHCancelEngine
				local st = eng and eng.GetState() or nil
				local oneClick = st and st.options and st.options.oneClickRowCancel == true
				local canAct = (not rec.isSold) and (not rec.isCanceled)
				local col = (oneClick and canAct) and ST.hoverOneClick or (H.isLightTheme() and ST.hoverNormalL or ST.hoverNormalD)
				self.hoverTex:SetColorTexture(col[1], col[2], col[3], col[4])
				self.hoverTex:Show()
				if oneClick and canAct and not UI.hoverFreezeActive then
					UI.hoverFreezeActive = true
					local src = (st and st.filteredRows) or ST.emptyTbl
					local snap = {}
					for k = 1, #src do snap[k] = src[k] end
					UI.frozenRows = snap
				end
				if _G.GameTooltip and _G.GameTooltip.SetOwner then
					_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
					_G.GameTooltip:AddLine(tostring(rec.name or "Item"), 1.0, 0.85, 0.35)
					if rec.isSold then
						_G.GameTooltip:AddLine("Status: Sold", 0.19, 0.82, 0.35)
						_G.GameTooltip:AddLine("Unit Price: " .. H.fmtCoin(rec.unitPrice or 0), 0.90, 0.92, 0.94)
						_G.GameTooltip:AddLine("Total Incoming (Net): " .. H.fmtCoin(rec.totalValue or 0), 0.90, 0.92, 0.94)
						_G.GameTooltip:AddLine("Buyer: " .. tostring(rec.buyer or "Pending mail"), 0.90, 0.92, 0.94)
						_G.GameTooltip:AddLine("Delivery: " .. H.formatSoldEta(rec.timeLeftSeconds), 0.68, 0.72, 0.78)
					elseif rec.isCanceled then
						_G.GameTooltip:AddLine("Status: Canceled (Session)", 0.65, 0.65, 0.68)
						_G.GameTooltip:AddLine("Listed Unit Price: " .. H.fmtCoin(rec.unitPrice or 0), 0.90, 0.92, 0.94)
						_G.GameTooltip:AddLine("Canceled: " .. H.formatRelativeAge(rec.canceledAt), 0.68, 0.72, 0.78)
					else
						_G.GameTooltip:AddLine("Status: " .. tostring(rec.statusLabel or "Unscanned"), 0.90, 0.92, 0.94)
						_G.GameTooltip:AddLine("Unit Price: " .. H.fmtCoin(rec.unitPrice or 0) .. "  |  Qty: " .. tostring(rec.quantity or 1), 0.90, 0.92, 0.94)
						if rec.minPrice and rec.minPrice > 0 then
							_G.GameTooltip:AddLine("Lowest Market: " .. H.fmtCoin(rec.minPrice), 0.90, 0.92, 0.94)
						end
						if rec.hasBid then
							if rec.bidder then
								_G.GameTooltip:AddLine("High Bidder: " .. tostring(rec.bidder), 0.97, 0.84, 0.49)
							end
							_G.GameTooltip:AddLine("Caution: Canceling an active-bid auction incurs a 5% fee.", 0.96, 0.68, 0.24, true)
						elseif rec.itemsAhead ~= nil then
							_G.GameTooltip:AddLine("Items Ahead: " .. H.formatInt(rec.itemsAhead), 0.90, 0.92, 0.94)
						end
						_G.GameTooltip:AddLine(oneClick and "Left-Click: Cancel | Right-Click: Market Depth" or "Shift+Click or Cancel btn: Cancel | Right-Click: Market Depth", 0.68, 0.72, 0.78)
					end
					if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(_G.GameTooltip) end
					_G.GameTooltip:Show()
				end
			end)

			ar:SetScript("OnLeave", function(self)
				self.hoverTex:Hide()
				if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
				if UI.hoverFreezeActive then
					if W.auctionsArea and W.auctionsArea.IsMouseOver and W.auctionsArea:IsMouseOver() then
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

			ar:Hide()
			aRows[i] = ar
		end
		if W.auctionsArea and W.auctionsArea.SetScript then
			W.auctionsArea:SetScript("OnLeave", function(self)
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
		W.auctionsRows = aRows
		AHCancelTab.auctionsRows = aRows
	end

	function H.buildMarketView(box)
		local W = UI.w
		local mView = _G.CreateFrame("Frame", nil, box)
		mView:SetAllPoints(box)
		mView:Hide()
		W.marketView = mView

		local mHdrBg = mView:CreateTexture(nil, "BACKGROUND", nil, 2)
		mHdrBg:SetPoint("TOPLEFT", mView, "TOPLEFT", 1, -1)
		mHdrBg:SetPoint("TOPRIGHT", mView, "TOPRIGHT", -1, -1)
		mHdrBg:SetHeight(24)
		W.mHdrBg = mHdrBg

		local mHdrSep = mView:CreateTexture(nil, "ARTWORK", nil, 1)
		mHdrSep:SetPoint("TOPLEFT", mHdrBg, "BOTTOMLEFT", 0, 0)
		mHdrSep:SetPoint("TOPRIGHT", mHdrBg, "BOTTOMRIGHT", 0, 0)
		mHdrSep:SetHeight(1)
		W.mHdrSep = mHdrSep

		local backBtn = H.makeFramedBtn(mView, 114, 18, "< Back to Auctions", 8.5, { cornerSize = 4 })
		backBtn:SetPoint("LEFT", mHdrBg, "LEFT", 6, 0)
		backBtn:SetScript("OnClick", function()
			AHCancelTab.SetSubTab("auctions")
		end)
		W.mBackBtn = backBtn

		local mCancelBtn = H.makeFramedBtn(mView, 68, 18, "Cancel", 8.5, { cornerSize = 4 })
		mCancelBtn:SetPoint("RIGHT", mHdrBg, "RIGHT", -6, 0)
		mCancelBtn:SetScript("OnClick", function()
			local eng = ns.AHCancelEngine
			local st = eng and eng.GetState() or nil
			local sel = st and st.selectedRow
			if sel and not sel.isSold and not sel.isCanceled then
				H.handleCancelClick(sel.auctionID)
			end
		end)
		mCancelBtn:Hide()
		W.mCancelBtn = mCancelBtn
		AHCancelTab.mCancelBtn = mCancelBtn

		local mHdrFs = mView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		mHdrFs:SetPoint("LEFT", backBtn, "RIGHT", 10, 0)
		mHdrFs:SetPoint("RIGHT", mCancelBtn, "LEFT", -8, 0)
		mHdrFs:SetJustifyH("LEFT")
		mHdrFs:SetWordWrap(false)
		H.applyFont(mHdrFs, 9.5, "semibold")
		W.mHdrFs = mHdrFs
		AHCancelTab.mHdrFs = mHdrFs

		local mColBar = _G.CreateFrame("Frame", nil, mView)
		mColBar:SetPoint("TOPLEFT", mView, "TOPLEFT", 1, -26)
		mColBar:SetPoint("TOPRIGHT", mView, "TOPRIGHT", -1, -26)
		mColBar:SetHeight(20)
		mColBar.bg = mColBar:CreateTexture(nil, "BACKGROUND", nil, 2)
		mColBar.bg:SetAllPoints()
		W.mColBar = mColBar

		local mColSep = mView:CreateTexture(nil, "ARTWORK", nil, 1)
		mColSep:SetPoint("TOPLEFT", mColBar, "BOTTOMLEFT", 0, 0)
		mColSep:SetPoint("TOPRIGHT", mColBar, "BOTTOMRIGHT", 0, 0)
		mColSep:SetHeight(1)
		W.mColSep = mColSep

		local function mkMColHdr(align, label)
			local fs = mColBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetHeight(20)
			fs:SetJustifyH(align or "LEFT")
			if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
			fs:SetWordWrap(false)
			H.applyFont(fs, 8.5, "semibold")
			fs:SetText(label)
			return fs
		end
		W.mColPrice = mkMColHdr("RIGHT", "Price")
		W.mColQty = mkMColHdr("RIGHT", "Qty")
		W.mColOwner = mkMColHdr("LEFT", "Seller")
		W.mColTag = mkMColHdr("RIGHT", "Status")

		local mArea = _G.CreateFrame("Frame", nil, mView)
		mArea:SetPoint("TOPLEFT", mView, "TOPLEFT", 6, -48)
		mArea:SetPoint("BOTTOMRIGHT", mView, "BOTTOMRIGHT", -6, 4)
		W.marketArea = mArea
		AHCancelTab.marketArea = mArea
		mArea:SetScript("OnSizeChanged", function()
			if UI.activeSubTab == "market" and AHCancelTab.IsShown() then
				local eng = ns.AHCancelEngine
				if eng and eng.GetState then
					H.renderMarketOverview(eng.GetState(), H.isLightTheme())
				end
			end
		end)

		local mEmptyFs = mArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		mEmptyFs:SetPoint("CENTER", mArea, "CENTER", 0, 0)
		mEmptyFs:SetJustifyH("CENTER")
		H.applyFont(mEmptyFs, 10, "regular")
		mEmptyFs:Hide()
		W.marketEmptyFs = mEmptyFs

		local function setMarketScroll(newOff)
			local eng = ns.AHCancelEngine
			local st = eng and eng.GetState() or ST.emptyTbl
			local sel = st.selectedRow
			local rawRungs = (sel and st.marketByQuerySig and st.marketByQuerySig[sel.queryKeySig]) or ST.emptyTbl
			local rungs = rawRungs
			if sel and (not sel.isCommodity) and #rawRungs > 0 then
				if UI.lastMktSel == sel and UI.lastMktRungs == rawRungs and UI.lastMktRungsVer == (rawRungs._ver or 0) then
					rungs = UI.filteredMarketRungs
				else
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
						for i = n + 1, #filt do filt[i] = nil end
						rungs = filt
					end
				end
			end
			local vis = H.getVisibleRowCount(mArea, MARKET_ROW_H, MARKET_VISIBLE_ROWS, 3)
			local maxOff = math.max(0, #rungs - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == UI.marketScrollOffset then return end
			UI.marketScrollOffset = clamped
			H.renderMarketOverview(st, H.isLightTheme())
		end
		if mArea.EnableMouseWheel then mArea:EnableMouseWheel(true) end
		mArea:SetScript("OnMouseWheel", function(_, d) setMarketScroll(UI.marketScrollOffset - (d > 0 and 1 or -1)) end)
		W.marketScroll = H.makeLightScrollbar(mArea, function(d) setMarketScroll(UI.marketScrollOffset - (d > 0 and 1 or -1)) end, setMarketScroll)

		local mRows = {}
		for i = 1, MARKET_VISIBLE_ROWS do
			local mr = _G.CreateFrame("Frame", nil, mArea)
			mr:SetHeight(MARKET_ROW_H)
			mr:SetPoint("TOPLEFT", mArea, "TOPLEFT", 0, -((i - 1) * MARKET_ROW_H))
			mr:SetPoint("TOPRIGHT", mArea, "TOPRIGHT", 0, -((i - 1) * MARKET_ROW_H))
			if mr.EnableMouse then mr:EnableMouse(true) end
			mr.bg = mr:CreateTexture(nil, "BACKGROUND", nil, 0)
			mr.bg:SetAllPoints()
			mr.depthBar = mr:CreateTexture(nil, "BACKGROUND", nil, 1)
			mr.depthBar:SetPoint("TOPRIGHT", mr, "TOPRIGHT", 0, -1)
			mr.depthBar:SetPoint("BOTTOMRIGHT", mr, "BOTTOMRIGHT", 0, 1)
			mr.depthBar:SetWidth(1)
			mr.depthBar:Hide()

			local function mkCell(align)
				local fs = mr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				fs:SetHeight(MARKET_ROW_H)
				fs:SetJustifyH(align or "LEFT")
				if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
				fs:SetWordWrap(false)
				H.applyFont(fs, 9.5, "regular")
				return fs
			end
			mr.cPrice = mkCell("RIGHT")
			mr.cQty = mkCell("RIGHT")
			mr.cOwner = mkCell("LEFT")
			mr.cTag = mkCell("RIGHT")
			mr:SetScript("OnEnter", function(self)
				local tt = _G.GameTooltip
				if not (tt and self._mPrice) then return end
				tt:SetOwner(self, "ANCHOR_RIGHT")
				tt:ClearLines()
				tt:AddDoubleLine("Order Book Tier", H.fmtCoin(self._mPrice), 1, 0.85, 0.35, 1, 1, 1)
				tt:AddDoubleLine("Tier Quantity", tostring(self._mQty or 0), 0.78, 0.78, 0.82, 1, 1, 1)
				local cumQ = tonumber(self._mCumQty) or 0
				local totQ = tonumber(self._mTotalQty) or 0
				local pct = (totQ > 0) and ((cumQ / totQ) * 100) or 0
				tt:AddDoubleLine("Cumulative Depth", string.format("%d / %d (%.1f%%)", cumQ, totQ, pct), 0.78, 0.78, 0.82, 0.96, 0.82, 0.42)
				tt:AddDoubleLine("Seller", tostring(self._mOwnerLabel or "Competitor"), 0.78, 0.78, 0.82, 0.85, 0.90, 0.98)
				if self._mMyPrice and self._mMyPrice > 0 then
					local diff = self._mPrice - self._mMyPrice
					if diff < 0 then
						tt:AddDoubleLine("vs Your Price", "-" .. H.fmtCoin(-diff) .. " (cheaper)", 0.78, 0.78, 0.82, 1, 0.35, 0.32)
					elseif diff == 0 then
						tt:AddDoubleLine("vs Your Price", "Tied", 0.78, 0.78, 0.82, 1, 0.72, 0.25)
					else
						tt:AddDoubleLine("vs Your Price", "+" .. H.fmtCoin(diff) .. " (higher)", 0.78, 0.78, 0.82, 0.35, 0.88, 0.48)
					end
				end
				tt:Show()
			end)
			mr:SetScript("OnLeave", function()
				if _G.GameTooltip then _G.GameTooltip:Hide() end
			end)
			mr:Hide()
			mRows[i] = mr
		end
		W.marketRows = mRows
		AHCancelTab.marketRows = mRows
		H.layoutMarketColumns(500, false)
	end

	function H.buildAuxViews(box)
		local W = UI.w

		-- Hidden API-only Undercut Queue view (no bottom sub-tab strip clutter)
		local qView = _G.CreateFrame("Frame", nil, box)
		qView:SetAllPoints(box)
		qView:Hide()
		W.queueView = qView

		local qHdrBg = qView:CreateTexture(nil, "BACKGROUND", nil, 2)
		qHdrBg:SetPoint("TOPLEFT", qView, "TOPLEFT", 1, -1)
		qHdrBg:SetPoint("TOPRIGHT", qView, "TOPRIGHT", -1, -1)
		qHdrBg:SetHeight(24)
		W.qHdrBg = qHdrBg

		local qHdrSep = qView:CreateTexture(nil, "ARTWORK", nil, 1)
		qHdrSep:SetPoint("TOPLEFT", qHdrBg, "BOTTOMLEFT", 0, 0)
		qHdrSep:SetPoint("TOPRIGHT", qHdrBg, "BOTTOMRIGHT", 0, 0)
		qHdrSep:SetHeight(1)
		W.qHdrSep = qHdrSep

		local qBack = H.makeFramedBtn(qView, 68, 18, "< Back", 8.5, { cornerSize = 4 })
		qBack:SetPoint("LEFT", qHdrBg, "LEFT", 6, 0)
		qBack:SetScript("OnClick", function() AHCancelTab.SetSubTab("auctions") end)
		W.qBackBtn = qBack

		local qHdrFs = qView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qHdrFs:SetPoint("LEFT", qBack, "RIGHT", 10, 0)
		qHdrFs:SetPoint("RIGHT", qHdrBg, "RIGHT", -8, 0)
		qHdrFs:SetJustifyH("LEFT")
		H.applyFont(qHdrFs, 9.5, "semibold")
		W.qHdrFs = qHdrFs

		local qArea = _G.CreateFrame("Frame", nil, qView)
		qArea:SetPoint("TOPLEFT", qView, "TOPLEFT", 6, -29)
		qArea:SetPoint("BOTTOMRIGHT", qView, "BOTTOMRIGHT", -6, 4)
		W.queueArea = qArea

		local qEmptyFs = qArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qEmptyFs:SetPoint("CENTER", qArea, "CENTER", 0, 0)
		qEmptyFs:SetJustifyH("CENTER")
		H.applyFont(qEmptyFs, 10, "regular")
		qEmptyFs:SetText("No actionable undercuts queued. Run Undercut Scan.")
		qEmptyFs:Hide()
		W.queueEmptyFs = qEmptyFs

		local function setQueueScroll(newOff)
			local eng = ns.AHCancelEngine
			local st = eng and eng.GetState() or ST.emptyTbl
			local list = st.undercutQueue or ST.emptyTbl
			local vis = H.getVisibleRowCount(qArea, QUEUE_ROW_H, QUEUE_VISIBLE_ROWS, 3)
			local maxOff = math.max(0, #list - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == UI.queueScrollOffset then return end
			UI.queueScrollOffset = clamped
			H.renderUndercutQueue(st, H.isLightTheme())
		end
		if qArea.EnableMouseWheel then qArea:EnableMouseWheel(true) end
		qArea:SetScript("OnMouseWheel", function(_, d) setQueueScroll(UI.queueScrollOffset - (d > 0 and 1 or -1)) end)
		W.queueScroll = H.makeLightScrollbar(qArea, function(d) setQueueScroll(UI.queueScrollOffset - (d > 0 and 1 or -1)) end, setQueueScroll)

		local qRows = {}
		for i = 1, QUEUE_VISIBLE_ROWS do
			local qr = _G.CreateFrame("Button", nil, qArea)
			qr:SetHeight(QUEUE_ROW_H)
			qr:SetPoint("TOPLEFT", qArea, "TOPLEFT", 0, -((i - 1) * QUEUE_ROW_H))
			qr:SetPoint("TOPRIGHT", qArea, "TOPRIGHT", 0, -((i - 1) * QUEUE_ROW_H))
			qr.bg = qr:CreateTexture(nil, "BACKGROUND", nil, 0)
			qr.bg:SetAllPoints()

			qr.icon = qr:CreateTexture(nil, "ARTWORK")
			qr.icon:SetSize(16, 16)
			qr.icon:SetPoint("LEFT", qr, "LEFT", 6, 0)
			qr.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			qr.cancelBtn = H.makeFramedBtn(qr, 56, 18, "Cancel", 8.5, { cornerSize = 4 })
			qr.cancelBtn:SetPoint("RIGHT", qr, "RIGHT", -4, 0)
			qr.cancelBtn:SetScript("OnClick", function()
				if qr._auctionID then H.handleCancelClick(qr._auctionID) end
			end)

			qr.riskFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			qr.riskFs:SetPoint("RIGHT", qr.cancelBtn, "LEFT", -8, 0)
			qr.riskFs:SetWidth(92)
			qr.riskFs:SetJustifyH("RIGHT")
			qr.riskFs:SetWordWrap(false)
			H.applyFont(qr.riskFs, 9.5, "semibold")

			qr.priceFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			qr.priceFs:SetPoint("RIGHT", qr.riskFs, "LEFT", -8, 0)
			qr.priceFs:SetWidth(120)
			qr.priceFs:SetJustifyH("RIGHT")
			qr.priceFs:SetWordWrap(false)
			H.applyFont(qr.priceFs, 9.5, "regular")

			qr.nameFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			qr.nameFs:SetPoint("LEFT", qr.icon, "RIGHT", 6, 0)
			qr.nameFs:SetPoint("RIGHT", qr.priceFs, "LEFT", -6, 0)
			qr.nameFs:SetJustifyH("LEFT")
			qr.nameFs:SetWordWrap(false)
			H.applyFont(qr.nameFs, 9.5, "semibold")

			qr:SetScript("OnClick", function(self)
				if self._auctionID then AHCancelTab.InspectAuction(self._auctionID) end
			end)
			qr:Hide()
			qRows[i] = qr
		end
		W.queueRows = qRows
		AHCancelTab.queueRows = qRows

		-- Hidden API-only 7d History view
		local hView = _G.CreateFrame("Frame", nil, box)
		hView:SetAllPoints(box)
		hView:Hide()
		W.historyView = hView

		local hHdrBg = hView:CreateTexture(nil, "BACKGROUND", nil, 2)
		hHdrBg:SetPoint("TOPLEFT", hView, "TOPLEFT", 1, -1)
		hHdrBg:SetPoint("TOPRIGHT", hView, "TOPRIGHT", -1, -1)
		hHdrBg:SetHeight(24)
		W.hHdrBg = hHdrBg

		local hHdrSep = hView:CreateTexture(nil, "ARTWORK", nil, 1)
		hHdrSep:SetPoint("TOPLEFT", hHdrBg, "BOTTOMLEFT", 0, 0)
		hHdrSep:SetPoint("TOPRIGHT", hHdrBg, "BOTTOMRIGHT", 0, 0)
		hHdrSep:SetHeight(1)
		W.hHdrSep = hHdrSep

		local hBack = H.makeFramedBtn(hView, 68, 18, "< Back", 8.5, { cornerSize = 4 })
		hBack:SetPoint("LEFT", hHdrBg, "LEFT", 6, 0)
		hBack:SetScript("OnClick", function() AHCancelTab.SetSubTab("auctions") end)
		W.hBackBtn = hBack

		local hSpark = _G.CreateFrame("Frame", nil, hView)
		hSpark:SetSize(112, 18)
		hSpark:SetPoint("RIGHT", hHdrBg, "RIGHT", -8, 0)
		if hSpark.EnableMouse then hSpark:EnableMouse(true) end
		hSpark.baseline = hSpark:CreateTexture(nil, "BACKGROUND", nil, 0)
		hSpark.baseline:SetPoint("BOTTOMLEFT", hSpark, "BOTTOMLEFT", 0, 0)
		hSpark.baseline:SetPoint("BOTTOMRIGHT", hSpark, "BOTTOMRIGHT", 0, 0)
		hSpark.baseline:SetHeight(1)
		hSpark.baseline:SetColorTexture(1, 1, 1, 0.22)
		hSpark.bars = {}
		hSpark.barHits = {}
		local function showSparkPointTooltip(owner, pt, minP, maxP)
			local tt = _G.GameTooltip
			if not (tt and type(pt) == "table") then return end
			tt:SetOwner(owner, "ANCHOR_TOP")
			tt:ClearLines()
			tt:AddDoubleLine("7d Price Point", tostring(pt.when or ""), 1, 0.85, 0.35, 0.85, 0.90, 0.98)
			tt:AddDoubleLine("Price", H.fmtCoin(pt.price), 0.78, 0.78, 0.82, 1, 1, 1)
			tt:AddDoubleLine("Listed", tostring(pt.qty or 0), 0.78, 0.78, 0.82, 1, 1, 1)
			tt:AddDoubleLine("Sold/d", pt.vel and string.format("%.1f/d", pt.vel) or "-", 0.78, 0.78, 0.82, 0.85, 0.90, 0.98)
			if minP and maxP and minP > 0 and maxP > 0 then
				tt:AddDoubleLine("7d Range", H.fmtCoin(minP) .. " - " .. H.fmtCoin(maxP), 0.78, 0.78, 0.82, 0.96, 0.82, 0.42)
			end
			tt:Show()
		end
		for bi = 1, 16 do
			local bar = hSpark:CreateTexture(nil, "ARTWORK", nil, 1)
			bar:SetSize(5, 4)
			bar:Hide()
			hSpark.bars[bi] = bar
			local hit = _G.CreateFrame("Frame", nil, hSpark)
			if hit.EnableMouse then hit:EnableMouse(true) end
			hit:SetSize(7, 18)
			hit:SetScript("OnEnter", function(self)
				showSparkPointTooltip(self, self._pt, hSpark._minP, hSpark._maxP)
			end)
			hit:SetScript("OnLeave", function()
				if _G.GameTooltip then _G.GameTooltip:Hide() end
			end)
			hit:Hide()
			hSpark.barHits[bi] = hit
		end
		hSpark:SetScript("OnEnter", function(self)
			if self._latestPt then
				showSparkPointTooltip(self, self._latestPt, self._minP, self._maxP)
			end
		end)
		hSpark:SetScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
		hSpark:Hide()
		W.historySpark = hSpark
		AHCancelTab.historySpark = hSpark

		local hSumFs = hView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hSumFs:SetPoint("LEFT", hBack, "RIGHT", 10, 0)
		hSumFs:SetPoint("RIGHT", hSpark, "LEFT", -8, 0)
		hSumFs:SetJustifyH("LEFT")
		hSumFs:SetWordWrap(false)
		H.applyFont(hSumFs, 9.5, "semibold")
		W.historySumFs = hSumFs

		local hColBar = _G.CreateFrame("Frame", nil, hView)
		hColBar:SetPoint("TOPLEFT", hView, "TOPLEFT", 1, -26)
		hColBar:SetPoint("TOPRIGHT", hView, "TOPRIGHT", -1, -26)
		hColBar:SetHeight(20)
		hColBar.bg = hColBar:CreateTexture(nil, "BACKGROUND", nil, 2)
		hColBar.bg:SetAllPoints()
		W.hColBar = hColBar

		local hColSep = hView:CreateTexture(nil, "ARTWORK", nil, 1)
		hColSep:SetPoint("TOPLEFT", hColBar, "BOTTOMLEFT", 0, 0)
		hColSep:SetPoint("TOPRIGHT", hColBar, "BOTTOMRIGHT", 0, 0)
		hColSep:SetHeight(1)
		W.hColSep = hColSep

		local function mkHColHdr(align, label)
			local fs = hColBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetHeight(20)
			fs:SetJustifyH(align or "LEFT")
			if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
			fs:SetWordWrap(false)
			H.applyFont(fs, 8.5, "semibold")
			fs:SetText(label)
			return fs
		end
		W.hColWhen = mkHColHdr("LEFT", "Day")
		W.hColPrice = mkHColHdr("RIGHT", "Price")
		W.hColQty = mkHColHdr("RIGHT", "Listed")
		W.hColVel = mkHColHdr("RIGHT", "Sold/d")
		W.hColRange = mkHColHdr("RIGHT", "")

		local hArea = _G.CreateFrame("Frame", nil, hView)
		hArea:SetPoint("TOPLEFT", hView, "TOPLEFT", 6, -48)
		hArea:SetPoint("BOTTOMRIGHT", hView, "BOTTOMRIGHT", -6, 4)
		W.historyArea = hArea
		AHCancelTab.historyArea = hArea

		local hEmptyFs = hArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hEmptyFs:SetPoint("CENTER", hArea, "CENTER", 0, 0)
		hEmptyFs:SetJustifyH("CENTER")
		H.applyFont(hEmptyFs, 10, "regular")
		hEmptyFs:Hide()
		W.historyEmptyFs = hEmptyFs

		local function setHistoryScroll(newOff)
			local eng = ns.AHCancelEngine
			local st = eng and eng.GetState() or ST.emptyTbl
			local rows = UI.historyCacheRows or ST.emptyTbl
			local vis = H.getVisibleRowCount(hArea, HISTORY_ROW_H, HISTORY_VISIBLE_ROWS, 3)
			local maxOff = math.max(0, #rows - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == UI.historyScrollOffset then return end
			UI.historyScrollOffset = clamped
			H.renderHistoryView(st, H.isLightTheme())
		end
		if hArea.EnableMouseWheel then hArea:EnableMouseWheel(true) end
		hArea:SetScript("OnMouseWheel", function(_, d) setHistoryScroll(UI.historyScrollOffset - (d > 0 and 1 or -1)) end)
		hArea:SetScript("OnSizeChanged", function()
			if UI.activeSubTab == "history" and AHCancelTab.IsShown() then
				local eng = ns.AHCancelEngine
				if eng and eng.GetState then
					H.renderHistoryView(eng.GetState(), H.isLightTheme())
				end
			end
		end)
		W.historyScroll = H.makeLightScrollbar(hArea, function(d) setHistoryScroll(UI.historyScrollOffset - (d > 0 and 1 or -1)) end, setHistoryScroll)

		local hRows = {}
		for i = 1, HISTORY_VISIBLE_ROWS do
			local hr = _G.CreateFrame("Frame", nil, hArea)
			hr:SetHeight(HISTORY_ROW_H)
			hr:SetPoint("TOPLEFT", hArea, "TOPLEFT", 0, -((i - 1) * HISTORY_ROW_H))
			hr:SetPoint("TOPRIGHT", hArea, "TOPRIGHT", 0, -((i - 1) * HISTORY_ROW_H))
			hr.bg = hr:CreateTexture(nil, "BACKGROUND")
			hr.bg:SetAllPoints()
			local function mk(align)
				local fs = hr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				fs:SetHeight(HISTORY_ROW_H)
				fs:SetJustifyH(align or "LEFT")
				if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
				fs:SetWordWrap(false)
				H.applyFont(fs, 9.5, "regular")
				return fs
			end
			hr.c1 = mk("LEFT")
			hr.c2 = mk("RIGHT")
			hr.c3 = mk("RIGHT")
			hr.c4 = mk("RIGHT")
			hr:Hide()
			hRows[i] = hr
		end
		W.historyRows = hRows
		AHCancelTab.historyRows = hRows
		H.layoutHistoryColumns(500, false)
	end

	function H.buildRightPane(tabFrame)
		local W = UI.w
		local box = _G.CreateFrame("Frame", nil, tabFrame)
		box:SetPoint("TOPLEFT", W.leftPane, "TOPRIGHT", 8, 0)
		box:SetPoint("BOTTOMRIGHT", tabFrame, "BOTTOMRIGHT", -10, 42)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			box.plate = ns.Theme.NineApple(box, "glass_r8",
				ST.wellFillD, ST.wellStrokeD,
				{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		end
		W.rightBox = box
		AHCancelTab.rightBox = box

		H.buildAuctionsView(box)
		H.buildMarketView(box)
		H.buildAuxViews(box)
	end

	function H.buildFooterBar(tabFrame)
		local W = UI.w
		local footer = _G.CreateFrame("Frame", nil, tabFrame)
		footer:SetHeight(32)
		footer:SetPoint("BOTTOMLEFT", tabFrame, "BOTTOMLEFT", 10, 6)
		footer:SetPoint("BOTTOMRIGHT", tabFrame, "BOTTOMRIGHT", -10, 6)
		W.footerBar = footer
		AHCancelTab.footerBar = footer

		-- Left: 1-Click Cancel toggle + subtle hint
		local oneClickCheck = H.makeCheckToggle(footer, "1-Click Cancel", function(checked)
			local eng = ns.AHCancelEngine
			if eng and eng.SetOption then eng.SetOption("oneClickRowCancel", checked) end
		end)
		oneClickCheck:SetPoint("LEFT", footer, "LEFT", 0, 0)
		oneClickCheck:SetChecked(false)
		UI.lastOneClick = false
		H.addTip(oneClickCheck, "1-Click Cancel (Session Only)", "Resets OFF when AH closes. Left-Click any open row to cancel immediately; Right-Click for Market Depth. Freezes row order while hovered.")
		W.oneClickCheck = oneClickCheck
		AHCancelTab.oneClickCheck = oneClickCheck

		-- Right: Blizzard Auctions + Auctionator Cancelling 3-button action group
		local cancelAuctionBtn = H.makeFramedBtn(footer, 122, 26, "Cancel Auction", 10, { cornerSize = 5 })
		cancelAuctionBtn:SetPoint("RIGHT", footer, "RIGHT", 0, 0)
		cancelAuctionBtn:SetScript("OnClick", function()
			H.clearHoverFreeze()
			local eng = ns.AHCancelEngine
			local st = eng and eng.GetState() or nil
			local sel = st and st.selectedRow
			if sel and (not sel.isSold) and (not sel.isCanceled) and (not sel.pendingCancel) then
				H.handleCancelClick(sel.auctionID)
			end
		end)
		H.addTip(cancelAuctionBtn, "Cancel Auction", "Cancel the currently selected open auction in the table.")
		W.cancelAuctionBtn = cancelAuctionBtn
		AHCancelTab.cancelAuctionBtn = cancelAuctionBtn

		local cancelNextBtn = H.makeFramedBtn(footer, 174, 26, "Cancel Undercut", 10, { name = CANCEL_NEXT_BTN_NAME, cornerSize = 5 })
		cancelNextBtn:SetPoint("RIGHT", cancelAuctionBtn, "LEFT", -6, 0)
		-- Subtle recessed Space keycap badge on the right edge of Cancel Next CTA
		local kc = _G.CreateFrame("Frame", nil, cancelNextBtn)
		kc:SetSize(38, 16)
		kc:SetPoint("RIGHT", cancelNextBtn, "RIGHT", -6, 0)
		local kcBg = kc:CreateTexture(nil, "BACKGROUND", nil, 0)
		kcBg:SetAllPoints()
		kcBg:SetColorTexture(0.06, 0.04, 0.04, 0.48)
		local kcBd = kc:CreateTexture(nil, "BORDER", nil, 0)
		kcBd:SetPoint("TOPLEFT", kc, "TOPLEFT", 0, 0)
		kcBd:SetPoint("TOPRIGHT", kc, "TOPRIGHT", 0, 0)
		kcBd:SetHeight(1)
		kcBd:SetColorTexture(1.0, 0.92, 0.74, 0.28)
		local kcBot = kc:CreateTexture(nil, "BORDER", nil, 0)
		kcBot:SetPoint("BOTTOMLEFT", kc, "BOTTOMLEFT", 0, 0)
		kcBot:SetPoint("BOTTOMRIGHT", kc, "BOTTOMRIGHT", 0, 0)
		kcBot:SetHeight(1)
		kcBot:SetColorTexture(1.0, 0.92, 0.74, 0.22)
		local kcFs = kc:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		kcFs:SetAllPoints(kc)
		kcFs:SetJustifyH("CENTER")
		if kcFs.SetJustifyV then kcFs:SetJustifyV("MIDDLE") end
		H.applyFont(kcFs, 8, "semibold")
		kcFs:SetText("|cfff5e6c8Space|r")
		kc:Hide()
		cancelNextBtn.keycap = kc
		if cancelNextBtn.HookScript then
			local function onCnMouse()
				H.syncCancelNextLabelAnchor(cancelNextBtn, cancelNextBtn._hasKeycap)
			end
			cancelNextBtn:HookScript("OnMouseDown", onCnMouse)
			cancelNextBtn:HookScript("OnMouseUp", onCnMouse)
		end
		if type(cancelNextBtn._pulseRestore) == "function" then
			local origRestore = cancelNextBtn._pulseRestore
			cancelNextBtn._pulseRestore = function(...)
				origRestore(...)
				H.syncCancelNextLabelAnchor(cancelNextBtn, cancelNextBtn._hasKeycap)
			end
		end
		if type(cancelNextBtn.PlayPressPulse) == "function" then
			local origPulse = cancelNextBtn.PlayPressPulse
			cancelNextBtn.PlayPressPulse = function(self, ...)
				origPulse(self, ...)
				H.syncCancelNextLabelAnchor(self, self._hasKeycap)
			end
		end
		cancelNextBtn:SetScript("OnClick", function()
			H.clearHoverFreeze()
			local eng = ns.AHCancelEngine
			if not eng then return end
			local st = eng.GetState()
			local okRun
			if st and st.cancelConfirm then
				okRun = eng.RequestCancel(st.cancelConfirm.auctionID, true)
			else
				okRun = eng.CancelNext()
			end
			if okRun and UI.activeSubTab == "auctions" and W.auctionsArea then
				local fRows = st and st.filteredRows or ST.emptyTbl
				local selID = st and st.selectedAuctionID or nil
				if selID and #fRows > 0 then
					local vis = H.getVisibleRowCount(W.auctionsArea, AUCTIONS_ROW_H, AUCTIONS_VISIBLE_ROWS, 3)
					local selIdx = nil
					for fi = 1, #fRows do
						if fRows[fi].auctionID == selID then
							selIdx = fi
							break
						end
					end
					if selIdx and (selIdx <= UI.auctionsScrollOffset or selIdx > (UI.auctionsScrollOffset + vis)) then
						UI.auctionsScrollOffset = math.max(0, math.min(math.max(0, #fRows - vis), selIdx - 1))
					end
				end
				AHCancelTab.Render()
			end
		end)
		H.addTip(cancelNextBtn, "Cancel Next Undercut (Space)", "Cancel the highest Gold-at-Risk undercut auction. Active-bid auctions are excluded from auto-cancel. Blizzard requires one hardware press per cancel.")
		W.cancelNextBtn = cancelNextBtn
		AHCancelTab.cancelNextBtn = cancelNextBtn

		local scanBtn = H.makeFramedBtn(footer, 124, 26, "Undercut Scan", 10, { cornerSize = 5 })
		scanBtn:SetPoint("RIGHT", cancelNextBtn, "LEFT", -6, 0)
		scanBtn:SetScript("OnClick", function()
			local eng = ns.AHCancelEngine
			if not eng then return end
			local st = eng.GetState()
			if st and st.scanning then
				eng.StopScan()
			else
				eng.StartScan()
			end
		end)
		H.addTip(scanBtn, "Undercut Scan", "Scan your open auctions prioritized by Gold at Risk. Click again to stop.")
		W.scanBtn = scanBtn
		AHCancelTab.scanBtn = scanBtn

		local hintFs = footer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hintFs:SetPoint("LEFT", oneClickCheck.labelFs or oneClickCheck, "RIGHT", 14, 0)
		hintFs:SetPoint("RIGHT", scanBtn, "LEFT", -10, 0)
		hintFs:SetHeight(24)
		hintFs:SetJustifyH("LEFT")
		if hintFs.SetJustifyV then hintFs:SetJustifyV("MIDDLE") end
		hintFs:SetWordWrap(false)
		H.applyFont(hintFs, 9, "regular")
		W.footerHintFs = hintFs
	end

	function H.buildUI()
		if UI.initialized then return end
		UI.initialized = true

		local ahf = _G.AuctionHouseFrame
		local parentFrame = H.isWidgetFrame(ahf) and ahf or _G.UIParent
		local tabFrame = _G.CreateFrame("Frame", "MerchantMasterAHCancelTabFrame", parentFrame)
		tabFrame:SetSize(784, 486)
		tabFrame:Hide()
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			tabFrame.bgPlate = ns.Theme.NineApple(tabFrame, "glass_r12",
				{ 0.03, 0.08, 0.05, 0.94 },
				{ 0.83, 0.64, 0.24, 0.72 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 10, noSpecular = true })
		end
		if tabFrame.HookScript then
			tabFrame:HookScript("OnSizeChanged", function()
				UI.lastLayoutW = -1
				UI.lastAuctionsColKey = nil
				if AHCancelTab.IsShown() then
					H.layoutResponsive()
				end
			end)
		end
		UI.tabFrame = tabFrame
		UI.w.tabFrame = tabFrame
		AHCancelTab.frame = tabFrame

		H.buildTopStrip(tabFrame)
		H.buildLeftPane(tabFrame)
		H.buildRightPane(tabFrame)
		H.buildFooterBar(tabFrame)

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
	-- Responsive Layout & Static Chrome Painting
	-----------------------------------------------------------------------------------------------

	function H.layoutResponsive()
		local W = UI.w
		if not (W.topStrip and W.leftPane and W.footerBar) then return end
		local w = H.getTabFrameWidth()
		if w == UI.lastLayoutW then return end
		UI.lastLayoutW = w

		local wide = (w >= 960)
		local wideTop = (w >= 900)
		UI.isWide = wide
		UI.isWideTop = wideTop
		UI._sumSale = nil
		UI.lastAuctionsColKey = nil

		-- Align Search right edge cleanly with Left Rail right border, and summary flush with Main Table left edge
		local leftW = wide and 184 or 160
		W.leftPane:SetWidth(leftW)
		W.searchBox:SetWidth(leftW)
		W.summaryFs:ClearAllPoints()
		W.summaryFs:SetPoint("LEFT", W.searchBox, "RIGHT", 8, 0)
		W.summaryFs:SetPoint("RIGHT", W.refreshBtn, "LEFT", wideTop and -12 or -8, 0)
		H.applyFont(W.summaryFs, wideTop and 10.5 or 9.5, "semibold")
		if W.statusFs then
			H.applyFont(W.statusFs, wideTop and 9.5 or 9, "regular")
		end

		-- Filter chips
		local chipGap = wideTop and 4 or 3
		for i = 1, #W.filterChips do
			local chip = W.filterChips[i]
			local spec = FILTER_SPECS[i]
			chip:SetWidth(wideTop and spec.wWide or spec.wComp)
			if i > 1 then
				chip:ClearAllPoints()
				chip:SetPoint("LEFT", W.filterChips[i - 1], "RIGHT", chipGap, 0)
			end
			local cfs = chip.fs or (chip.GetFontString and chip:GetFontString())
			if cfs then H.applyFont(cfs, wideTop and 9 or 8.5, "semibold") end
		end

		-- Footer buttons & hint
		W.cancelAuctionBtn:SetWidth(wide and 122 or 106)
		W.cancelNextBtn:SetWidth(wide and 174 or 156)
		W.scanBtn:SetWidth(wide and 124 or 110)
		local btnFontSz = wide and 10 or 9.5
		for _, btn in ipairs({ W.scanBtn, W.cancelNextBtn, W.cancelAuctionBtn }) do
			local bfs = btn.fs or (btn.GetFontString and btn:GetFontString())
			if bfs then H.applyFont(bfs, btnFontSz, "semibold") end
		end
		if W.footerHintFs then
			local mutedHex = H.palHex("hexMuted", "8a8880")
			H.setTextCached(W.footerHintFs, mutedHex .. (wide and "Right-click row for Market Depth|r" or "Right-click: Market Depth|r"))
		end
	end

	function H.paintStaticChrome(isLight)
		local skinKey = H.getSkinKey()
		local key = (isLight and "L:" or "D:") .. tostring(skinKey)
		if key == UI.lastChromeKey then return end
		UI.lastChromeKey = key

		local W = UI.w
		local tabFrame = UI.tabFrame
		if tabFrame and tabFrame.bgPlate then
			if isLight then
				tabFrame.bgPlate:SetFill(0.92, 0.94, 0.965, 0.98)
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

		local wf = isLight and ST.wellFillL or ST.wellFillD
		local ws = isLight and ST.wellStrokeL or ST.wellStrokeD
		for _, p in ipairs({ W.leftPane, W.rightBox }) do
			if p and p.plate then
				p.plate:SetFill(wf[1], wf[2], wf[3], wf[4])
				p.plate:SetStroke(ws[1], ws[2], ws[3], ws[4])
			end
		end

		local hf = isLight and ST.hdrFillL or ST.hdrFillD
		local hs = isLight and ST.hdrSepL or ST.hdrSepD
		local function paintHdr(bg, sep)
			if bg and bg.SetColorTexture then bg:SetColorTexture(hf[1], hf[2], hf[3], hf[4]) end
			if sep and sep.SetColorTexture then sep:SetColorTexture(hs[1], hs[2], hs[3], hs[4]) end
		end
		paintHdr(W.leftHdrBg, W.leftHdrSep)
		paintHdr(W.aColBar and W.aColBar.bg, W.aHdrSep)
		paintHdr(W.mHdrBg, W.mHdrSep)
		paintHdr(W.mColBar and W.mColBar.bg, W.mColSep)
		paintHdr(W.qHdrBg, W.qHdrSep)
		paintHdr(W.hHdrBg, W.hHdrSep)
		paintHdr(W.hColBar and W.hColBar.bg, W.hColSep)

		local dv = isLight and ST.colDivL or ST.colDivD
		if W.aColDivs then
			for i = 1, #W.aColDivs do
				W.aColDivs[i]:SetColorTexture(dv[1], dv[2], dv[3], dv[4])
			end
		end

		local hdrHex = isLight and "|cff2c323b" or "|cffd8d2c5"
		if W.aColQty then
			W.aColQty:SetText(hdrHex .. "Qty|r")
			W.aColPrice:SetText(hdrHex .. "Price / Net|r")
			W.aColTime:SetText(hdrHex .. "Time Left|r")
			W.aColUc:SetText(hdrHex .. "Status|r")
			W.aColInfo:SetText(hdrHex .. "Ahead / Info|r")
			W.aColAct:SetText(hdrHex .. "Cancel|r")
		end
		if W.mColPrice then
			W.mColPrice:SetText(hdrHex .. "Price|r")
			W.mColQty:SetText(hdrHex .. "Qty|r")
			W.mColOwner:SetText(hdrHex .. "Seller|r")
			W.mColTag:SetText(hdrHex .. "Status|r")
		end
		if W.hColWhen then
			W.hColWhen:SetText(hdrHex .. "Day|r")
			W.hColPrice:SetText(hdrHex .. "Price|r")
			W.hColQty:SetText(hdrHex .. "Listed|r")
			W.hColVel:SetText(hdrHex .. "Sold/d|r")
		end
		if W.aSortAccent then
			if isLight then W.aSortAccent:SetColorTexture(0.14, 0.42, 0.78, 0.85)
			else W.aSortAccent:SetColorTexture(0.92, 0.74, 0.28, 0.82) end
		end
		-- Force Left header and Name column header repaint with new theme hex
		UI.lastLeftCntLight = nil
		UI.lastAHdrLight = nil

		if W.searchBox then
			local sf = isLight and ST.searchFillL or ST.searchFillD
			local ss = isLight and ST.searchStrokeL or ST.searchStrokeD
			if W.searchBox.plate then
				W.searchBox.plate:SetFill(sf[1], sf[2], sf[3], sf[4])
				W.searchBox.plate:SetStroke(ss[1], ss[2], ss[3], ss[4])
			end
			if W.searchBox.SetTextColor then
				W.searchBox:SetTextColor(isLight and 0.08 or 0.95, isLight and 0.10 or 0.94, isLight and 0.14 or 0.90, 1.0)
			end
		end
		if W.searchIcon and W.searchIcon.SetVertexColor then
			if isLight then W.searchIcon:SetVertexColor(0.42, 0.46, 0.54, 0.90)
			else W.searchIcon:SetVertexColor(0.64, 0.62, 0.56, 0.88) end
		end
		if W.searchPlaceholder then
			W.searchPlaceholder:SetText((isLight and "|cff78808e" or "|cff84817a") .. "Search|r")
		end
		if W.clearSearchBtn and W.clearSearchBtn.fs then
			W.clearSearchBtn.fs:SetText((isLight and "|cff5c6472" or "|cff9c9890") .. "x|r")
		end

		if W.refreshBtn and W.refreshBtn.icon and W.refreshBtn.icon.SetVertexColor then
			if isLight then
				W.refreshBtn.icon:SetVertexColor(0.16, 0.20, 0.26, 0.94)
			else
				W.refreshBtn.icon:SetVertexColor(0.96, 0.82, 0.36, 0.98)
			end
		end

		local lblHex = isLight and "|cff242a34" or "|cffd6d3cb"
		if W.skipAltsCheck then
			if W.skipAltsCheck.PaintCheck then W.skipAltsCheck:PaintCheck(isLight) end
			if W.skipAltsCheck.labelFs then W.skipAltsCheck.labelFs:SetText(lblHex .. "Skip Own Alts|r") end
			if W.skipAltsCheck.UpdateHitRect then W.skipAltsCheck:UpdateHitRect() end
		end
		if W.oneClickCheck then
			if W.oneClickCheck.PaintCheck then W.oneClickCheck:PaintCheck(isLight) end
			if W.oneClickCheck.labelFs then W.oneClickCheck.labelFs:SetText(lblHex .. "1-Click Cancel|r") end
		end
		if W.footerHintFs then
			local mutedHex = H.palHex("hexMuted", "8a8880")
			H.setTextCached(W.footerHintFs, mutedHex .. (UI.isWide and "Right-click row for Market Depth|r" or "Right-click: Market Depth|r"))
		end

		local emptyHex = H.palHex("hexMuted", isLight and "525864" or "8a8880")
		if W.leftEmptyFs then W.leftEmptyFs:SetText(emptyHex .. "No auctions loaded.|r") end
		if W.auctionsEmptyFs then W.auctionsEmptyFs:SetText(emptyHex .. "No auctions match the current filter.|r") end
		if W.queueEmptyFs then W.queueEmptyFs:SetText(emptyHex .. "No actionable undercuts queued. Run Undercut Scan.|r") end

		if W.progBg and W.progBg.SetColorTexture then
			local tc = isLight and 0 or 1
			W.progBg:SetColorTexture(tc, tc, tc, isLight and 0.12 or 0.08)
		end
		if W.progFill and W.progFill.SetColorTexture then
			if isLight then W.progFill:SetColorTexture(0.14, 0.42, 0.78, 0.95)
			else W.progFill:SetColorTexture(0.92, 0.72, 0.24, 0.95) end
		end
		if W.historySpark and W.historySpark.baseline and W.historySpark.baseline.SetColorTexture then
			local bc = isLight and 0 or 1
			W.historySpark.baseline:SetColorTexture(bc, bc, bc, isLight and 0.18 or 0.22)
		end

		local backFill = isLight and ST.neutralFillL or ST.neutralFillD
		local backStroke = isLight and ST.neutralStrokeL or ST.neutralStrokeD
		local backText = isLight and ST.neutralTextL or ST.neutralTextD
		for _, bb in ipairs({ W.mBackBtn, W.qBackBtn, W.hBackBtn }) do
			if bb then H.paintBtnCached(bb, "back:" .. key, backFill, backStroke, backText) end
		end

		local sepA = isLight and 0.05 or 0.04
		local sepC = isLight and 0 or 1
		if W.leftRows then
			for i = 1, #W.leftRows do
				if W.leftRows[i].sep then W.leftRows[i].sep:SetColorTexture(sepC, sepC, sepC, sepA) end
			end
		end
		if W.auctionsRows then
			for i = 1, #W.auctionsRows do
				if W.auctionsRows[i].sep then W.auctionsRows[i].sep:SetColorTexture(sepC, sepC, sepC, sepA) end
			end
		end
	end

	function H.layoutAuctionsColumns(availW, hasScroll)
		local W = UI.w
		if not (W.aColBar and W.auctionsRows) then return end
		local key = tostring(availW) .. ":" .. (hasScroll and "1" or "0")
		if UI.lastAuctionsColKey == key then return end
		UI.lastAuctionsColKey = key

		local wide = (availW >= 680)
		-- Always reserve clean right scrollbar gutter so Cancel buttons never crowd or shift when scrollbar appears
		local gutter = wide and 12 or 10
		local gap = wide and 12 or 8
		local halfGap = math.floor(gap * 0.5)

		local actW = wide and 60 or 50
		local btnW = wide and 54 or 46
		local infoW = wide and 122 or 90
		local ucW = wide and 74 or 60
		local timeW = wide and 64 or 58
		local priceW = wide and 110 or 90
		local qtyW = wide and 36 or 26

		local xAct = -gutter
		local xInfo = xAct - actW - gap
		local xUc = xInfo - infoW - gap
		local xTime = xUc - ucW - gap
		local xPrice = xTime - timeW - gap
		local xQty = xPrice - priceW - gap
		local xNameRight = xQty - qtyW - gap
		local btnRightOff = xAct - math.floor((actW - btnW) * 0.5)

		local hdrFont = wide and 9 or 8.5
		local function anchorHdr(fs, xOff, width)
			fs:ClearAllPoints()
			fs:SetPoint("RIGHT", W.aColBar, "RIGHT", xOff, 0)
			fs:SetWidth(width)
			H.applyFont(fs, hdrFont, "semibold")
		end
		anchorHdr(W.aColAct, xAct, actW)
		anchorHdr(W.aColInfo, xInfo, infoW)
		anchorHdr(W.aColUc, xUc, ucW)
		anchorHdr(W.aColTime, xTime, timeW)
		anchorHdr(W.aColPrice, xPrice, priceW)
		anchorHdr(W.aColQty, xQty, qtyW)

		if W.aSortAccent then
			W.aSortAccent:ClearAllPoints()
			W.aSortAccent:SetPoint("BOTTOMLEFT", W.aColBar, "BOTTOMRIGHT", xUc - ucW + 6, 0)
			W.aSortAccent:SetPoint("BOTTOMRIGHT", W.aColBar, "BOTTOMRIGHT", xUc - 6, 0)
		end

		W.aColName:ClearAllPoints()
		W.aColName:SetPoint("LEFT", W.aColBar, "LEFT", wide and 8 or 6, 0)
		W.aColName:SetPoint("RIGHT", W.aColBar, "RIGHT", xNameRight, 0)
		H.applyFont(W.aColName, hdrFont, "semibold")

		-- Position crisp vertical header dividers between columns
		local divs = W.aColDivs
		if divs then
			local divXs = {
				xQty - qtyW - halfGap,
				xPrice - priceW - halfGap,
				xTime - timeW - halfGap,
				xUc - ucW - halfGap,
				xInfo - infoW - halfGap,
				xAct - actW - halfGap,
			}
			for d = 1, 6 do
				divs[d]:ClearAllPoints()
				divs[d]:SetPoint("CENTER", W.aColBar, "RIGHT", divXs[d], 0)
			end
		end

		local area = W.auctionsArea
		local subFont = wide and 9.0 or 8.5
		for i = 1, AUCTIONS_VISIBLE_ROWS do
			local ar = W.auctionsRows[i]
			ar:ClearAllPoints()
			ar:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -((i - 1) * AUCTIONS_ROW_H))
			ar:SetPoint("TOPRIGHT", area, "TOPRIGHT", 0, -((i - 1) * AUCTIONS_ROW_H))

			ar.cancelBtn:SetWidth(btnW)
			ar.cancelBtn:ClearAllPoints()
			ar.cancelBtn:SetPoint("RIGHT", ar, "RIGHT", btnRightOff, 0)

			ar.cInfo:ClearAllPoints()
			ar.cInfo:SetPoint("RIGHT", ar, "RIGHT", xInfo, 0)
			ar.cInfo:SetWidth(infoW)
			H.applyFont(ar.cInfo, subFont, "regular")

			ar.cUc:ClearAllPoints()
			ar.cUc:SetPoint("RIGHT", ar, "RIGHT", xUc, 0)
			ar.cUc:SetWidth(ucW)
			H.applyFont(ar.cUc, subFont, "bold")

			ar.cTime:ClearAllPoints()
			ar.cTime:SetPoint("RIGHT", ar, "RIGHT", xTime, 0)
			ar.cTime:SetWidth(timeW)
			H.applyFont(ar.cTime, subFont, "regular")

			ar.cPrice:ClearAllPoints()
			ar.cPrice:SetPoint("RIGHT", ar, "RIGHT", xPrice, 0)
			ar.cPrice:SetWidth(priceW)

			ar.cQty:ClearAllPoints()
			ar.cQty:SetPoint("RIGHT", ar, "RIGHT", xQty, 0)
			ar.cQty:SetWidth(qtyW)

			ar.cName:ClearAllPoints()
			ar.cName:SetPoint("LEFT", ar.icon, "RIGHT", 6, 0)
			ar.cName:SetPoint("RIGHT", ar, "RIGHT", xNameRight, 0)
		end
	end

	-----------------------------------------------------------------------------------------------
	-- Sub-Panel Renderers (Zero Runtime Allocations, Pooled Rows, Heavy Dirty-Skip)
	-----------------------------------------------------------------------------------------------

	function H.renderTopAndFooter(st, isLight, skinKey, curRev)
		local W = UI.w
		local counts = st.counts or ST.emptyTbl
		local totals = st.totals or ST.emptyTbl
		local opts = st.options or ST.emptyTbl
		local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
		local isScanning = (st.scanning == true)
		local isPaused = (st.paused == true)

		local ucChip = (counts.undercut or 0) + (counts.cachedUndercut or 0)
		if opts.skipOwnAlts == false then
			ucChip = ucChip + (counts.ownAlt or 0)
		end
		if opts.skipEstimatedAlts == false then
			ucChip = ucChip + (counts.ownAltEst or 0)
		end

		-- Row 1 Center: Auctionator-style plain text summary with true WoW gold/silver/copper coin colors
		local onSaleAmt = tonumber(totals.totalOnSale) or 0
		local pendAmt = tonumber(totals.totalPending) or 0
		local riskGold = tonumber(totals.goldAtRisk) or 0
		if UI._sumSale ~= onSaleAmt or UI._sumPend ~= pendAmt or UI._sumRisk ~= riskGold
			or UI._sumUc ~= ucChip or UI._sumWide ~= UI.isWideTop
			or UI._sumLight ~= isLight or UI._sumSkin ~= skinKey or UI._sumCur ~= curRev then
			UI._sumSale = onSaleAmt
			UI._sumPend = pendAmt
			UI._sumRisk = riskGold
			UI._sumUc = ucChip
			UI._sumWide = UI.isWideTop
			UI._sumLight = isLight
			UI._sumSkin = skinKey
			UI._sumCur = curRev
			local lblHex = isLight and "|cff444c58" or "|cffb6b2a8"
			local mutedHex = H.palHex("hexMuted", "8a8880")
			local posHex = H.palHex("hexPositive", "30d158")
			local dangerHex = H.palHex("hexDanger", "ff5a52")
			local sepTxt = UI.isWideTop and "   |   " or "  |  "
			local parts = lblHex .. "Total on sale: |r" .. H.fmtCoin(onSaleAmt)
			if pendAmt > 0 then
				parts = parts .. mutedHex .. " (|r" .. H.fmtCoin(pendAmt) .. posHex .. " pending|r" .. mutedHex .. ")|r"
			end
			parts = parts .. mutedHex .. sepTxt .. "|r"
			if ucChip > 0 or riskGold > 0 then
				parts = parts .. dangerHex .. "Undercut: |r" .. H.fmtCoin(riskGold) .. dangerHex .. string.format(" (%d)|r", ucChip)
			else
				parts = parts .. lblHex .. "Undercut: |r" .. H.fmtCoin(0) .. mutedHex .. " (0)|r"
			end
			H.setTextCached(W.summaryFs, parts)
		end

		-- Refresh button
		local refFill = isLight and ST.neutralFillL or ST.neutralFillD
		local refStroke = isLight and ST.neutralStrokeL or ST.neutralStrokeD
		local refText = isLight and ST.neutralTextL or ST.neutralTextD
		H.syncBtnStateAndPaint(W.refreshBtn, not isScanning, "ref:" .. themeSig, refFill, refStroke, refText)

		-- Row 2 Left: 5 compact filter chips
		local chipCounts = UI.chipCounts
		chipCounts.all = (counts.active or 0) + (counts.sold or 0) + (counts.canceled or 0)
		chipCounts.undercut = ucChip
		chipCounts.open = counts.active or 0
		chipCounts.sold = counts.sold or 0
		chipCounts.canceled = counts.canceled or 0
		for i = 1, #W.filterChips do
			local chip = W.filterChips[i]
			local spec = FILTER_SPECS[i]
			local cnt = chipCounts[spec.key] or 0
			if chip._mmLastCnt ~= cnt then
				chip._mmLastCnt = cnt
				H.setBtnTextCached(chip, cnt > 0 and string.format("%s (%d)", spec.label, cnt) or spec.label)
			end
			H.paintChip(chip, st.filter == spec.key, isLight, skinKey)
		end

		-- Row 2 Right: inline Skip Own Alts + 1-line live scan/notice status text
		local wantSkip = (opts.skipOwnAlts ~= false) and (opts.skipEstimatedAlts ~= false)
		if UI.lastSkipAlts ~= wantSkip then
			UI.lastSkipAlts = wantSkip
			W.skipAltsCheck:SetChecked(wantSkip)
		end

		local prog = math.max(0, math.min(1, tonumber(st.scanProgress) or 0))
		local statusRaw = ""
		local statusKind = "muted"
		if isScanning then
			local nStr = (type(st.notice) == "string") and st.notice or ""
			if nStr:sub(1, 10) == "Canceling " or nStr:sub(1, 9) == "Canceled " or st.noticeKind == "danger" or st.noticeKind == "warning" then
				statusRaw = string.format("Scan %d/%d | %s", st.scanDone or 0, st.scanTotal or 0, nStr)
				statusKind = st.noticeKind or "info"
			else
				statusRaw = string.format("Scanning %d/%d (%d%%)", st.scanDone or 0, st.scanTotal or 0, math.floor(prog * 100 + 0.5))
				statusKind = "info"
			end
		elseif isPaused then
			statusRaw = string.format("Paused (%d/%d)", st.scanDone or 0, st.scanTotal or 0)
			statusKind = "warning"
		elseif st.cancelConfirm and (tonumber(st.cancelConfirm.cancelCost) or 0) > 0 then
			statusRaw = string.format("Active bid: confirm cancel (%s fee)", H.fmtCoin(st.cancelConfirm.cancelCost))
			statusKind = "warning"
		elseif type(st.notice) == "string" and st.notice ~= "" then
			local nUc = st.notice:match("^Scan complete:%s*(%d+)%s+undercut")
			if nUc then
				local cntN = tonumber(nUc) or 0
				statusRaw = (cntN > 0) and string.format("%d undercut ready", cntN) or "All top"
				statusKind = (cntN > 0) and "warm" or "positive"
			elseif st.notice:match("^Scan complete:%s*all active auctions") then
				statusRaw = "All top"
				statusKind = "positive"
			else
				statusRaw = st.notice
				statusKind = st.noticeKind or "info"
			end
		end
		if UI._statRaw ~= statusRaw or UI._statKind ~= statusKind or UI._statLight ~= isLight or UI._statSkin ~= skinKey then
			UI._statRaw = statusRaw
			UI._statKind = statusKind
			UI._statLight = isLight
			UI._statSkin = skinKey
			if statusRaw ~= "" then
				local sHex = (statusKind == "danger" and H.palHex("hexDanger", "ff4d45"))
					or (statusKind == "warning" and H.palHex("hexWarning", "ff9f38"))
					or (statusKind == "positive" and H.palHex("hexPositive", "30d158"))
					or (statusKind == "warm" and (isLight and "|cff7a5610" or "|cffd4b46a"))
					or (statusKind == "info" and H.palHex("hexInfo", isLight and "1064b0" or "72c8e8"))
					or H.palHex("hexMuted", "8a8880")
				H.setTextCached(W.statusFs, sHex .. statusRaw .. "|r")
			else
				H.setTextCached(W.statusFs, "")
			end
		end

		-- Hairline 2px progress bar ONLY while actively scanning
		if isScanning then
			local trackW = math.max(120, (W.progTrack.GetWidth and W.progTrack:GetWidth()) or H.getTabFrameWidth() - 20)
			local fillW = math.max(4, math.floor(trackW * prog + 0.5))
			if UI.lastProgFillW ~= fillW then
				UI.lastProgFillW = fillW
				W.progFill:SetWidth(fillW)
			end
			H.setShownCached(W.progTrack, true)
		else
			H.setShownCached(W.progTrack, false)
		end

		-- Footer Left: 1-Click Cancel toggle
		local wantOneClick = (opts.oneClickRowCancel == true)
		if UI.lastOneClick ~= wantOneClick then
			UI.lastOneClick = wantOneClick
			W.oneClickCheck:SetChecked(wantOneClick)
		end

		-- Footer Right: Single Primary CTA hierarchy (no dual-red collision!)
		local queueCount = (st.undercutQueue and #st.undercutQueue) or 0
		local hasConfirm = (st.cancelConfirm ~= nil)
		local canCancelNext = (queueCount > 0) or hasConfirm

		H.setBtnTextCached(W.scanBtn, isScanning and "Stop" or (isPaused and "Resume Scan" or "Undercut Scan"))
		local scanIsPrimary = (not isScanning) and (not canCancelNext)
		local sFill = isScanning and ST.confirmFill
			or (scanIsPrimary and (isLight and ST.ctaFillL or ST.ctaFillD) or refFill)
		local sStroke = isScanning and ST.confirmStroke
			or (scanIsPrimary and (isLight and ST.ctaStrokeL or ST.ctaStrokeD) or refStroke)
		local sText = isScanning and ST.confirmText
			or (scanIsPrimary and (isLight and ST.ctaTextL or ST.ctaTextD) or refText)
		local sMode = isScanning and "scA:" or (scanIsPrimary and "scP:" or "scS:")
		H.syncBtnStateAndPaint(W.scanBtn, true, sMode .. themeSig, sFill, sStroke, sText)

		local confirmFeeTxt = (hasConfirm and (tonumber(st.cancelConfirm.cancelCost) or 0) > 0)
			and ("Confirm (" .. H.fmtCoin(st.cancelConfirm.cancelCost) .. ")")
			or "Confirm Fee"
		H.setBtnTextCached(W.cancelNextBtn,
			hasConfirm and confirmFeeTxt
			or (queueCount > 0 and string.format("Cancel Next (%d)", queueCount) or "Cancel Undercut"))
		local cnSig = (hasConfirm and "cf:" or (canCancelNext and "cta:" or "dis:")) .. themeSig
		local cnFill = hasConfirm and ST.confirmFill
			or (canCancelNext and (isLight and ST.ctaFillL or ST.ctaFillD) or refFill)
		local cnStroke = hasConfirm and ST.confirmStroke
			or (canCancelNext and (isLight and ST.ctaStrokeL or ST.ctaStrokeD) or refStroke)
		local cnText = hasConfirm and ST.confirmText
			or (canCancelNext and (isLight and ST.ctaTextL or ST.ctaTextD) or refText)
		H.syncBtnStateAndPaint(W.cancelNextBtn, canCancelNext, cnSig, cnFill, cnStroke, cnText)
		if W.cancelNextBtn.keycap then
			H.setShownCached(W.cancelNextBtn.keycap, canCancelNext)
			W.cancelNextBtn._hasKeycap = canCancelNext
			if UI._cnKeycapOn ~= canCancelNext then
				UI._cnKeycapOn = canCancelNext
				H.syncCancelNextLabelAnchor(W.cancelNextBtn, canCancelNext)
			end
		end

		local sel = st.selectedRow
		local canCancelSel = (sel ~= nil) and (not sel.isSold) and (not sel.isCanceled) and (not sel.pendingCancel)
		local selConfirm = canCancelSel and (st.cancelConfirm ~= nil) and (st.cancelConfirm.auctionID == sel.auctionID)
		H.setBtnTextCached(W.cancelAuctionBtn, selConfirm and "Confirm Cancel" or "Cancel Auction")
		local caSig = (selConfirm and "cacf:" or "can:") .. themeSig
		H.syncBtnStateAndPaint(W.cancelAuctionBtn, canCancelSel, caSig,
			selConfirm and ST.confirmFill or refFill,
			selConfirm and ST.confirmStroke or refStroke,
			selConfirm and ST.confirmText or refText)
		if W.cancelAuctionBtn.SetAlpha then
			local caAlpha = canCancelSel and 1.0 or 0.42
			if UI._caAlpha ~= caAlpha then
				UI._caAlpha = caAlpha
				W.cancelAuctionBtn:SetAlpha(caAlpha)
			end
		end
	end

	function H.renderLeftList(st, isLight, forceScrollRepaint)
		local W = UI.w
		local area = W.leftArea
		if not (area and W.leftRows) then return end

		local eng = ns.AHCancelEngine
		local counts = (st and st.counts) or ST.emptyTbl
		local groups = (eng and eng.GetItemGroups and eng.GetItemGroups()) or (st and st.itemGroups) or ST.emptyTbl
		local totalEntries = (#groups > 0 or (st and st.ownedLoaded)) and (#groups + 1) or 0
		local vis = H.getVisibleRowCount(area, LEFT_ROW_H, LEFT_VISIBLE_ROWS, 3)
		local maxOff = math.max(0, totalEntries - vis)
		if UI.leftScrollOffset > maxOff then UI.leftScrollOffset = maxOff end
		if UI.leftScrollOffset < 0 then UI.leftScrollOffset = 0 end

		local hasScroll = W.leftScroll:Update(UI.leftScrollOffset, vis, totalEntries, isLight)
		local rightPad = hasScroll and -8 or 0
		local skinKey = H.getSkinKey()
		if UI.lastLeftCntN ~= #groups or UI.lastLeftCntLight ~= isLight or UI.lastLeftCntSkin ~= skinKey then
			UI.lastLeftCntN = #groups
			UI.lastLeftCntLight = isLight
			UI.lastLeftCntSkin = skinKey
			local hdrHex = isLight and "|cff2c323b" or "|cffd8d2c5"
			H.setTextCached(W.leftHdrFs, hdrHex .. string.format("Items (%d)|r", #groups))
		end

		H.setShownCached(W.leftEmptyFs, totalEntries == 0)

		local ownedGen = (st and st.ownedRefreshGen) or 0
		local mutedHex = H.palHex("hexMuted", "8a8880")
		local selGroup = st and st.selectedItemGroupKey or nil
		local totalAllCount = (counts.active or 0) + (counts.sold or 0) + (counts.canceled or 0)

		for i = 1, LEFT_VISIBLE_ROWS do
			local rw = W.leftRows[i]
			local entryIdx = UI.leftScrollOffset + i
			if i <= vis and entryIdx <= totalEntries then
				if rw._lastRightPad ~= rightPad then
					rw._lastRightPad = rightPad
					rw:ClearAllPoints()
					rw:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -((i - 1) * LEFT_ROW_H))
					rw:SetPoint("TOPRIGHT", area, "TOPRIGHT", rightPad, -((i - 1) * LEFT_ROW_H))
				end

				local isAll = (entryIdx == 1)
				local grp = (not isAll) and groups[entryIdx - 1] or nil
				local gKey = isAll and "__ALL__" or (grp and grp.groupKey) or nil
				local isSel = (isAll and selGroup == nil) or ((not isAll) and grp ~= nil and selGroup == grp.groupKey)
				local dirty = forceScrollRepaint
					or rw._gKey ~= gKey
					or rw._gSel ~= isSel
					or rw._gLight ~= isLight
					or rw._gSkin ~= skinKey
					or rw._gOwnedGen ~= ownedGen
					or (isAll and rw._gTot ~= totalAllCount)
					or (grp and (rw._gVer ~= grp._ver or rw._gName ~= grp.name or rw._gIcon ~= grp.icon or rw._gQual ~= (grp.quality or 1)))

				if dirty then
					rw._lastRenderVer = (rw._lastRenderVer or 0) + 1
					rw._gKey = gKey
					rw._gSel = isSel
					rw._gLight = isLight
					rw._gSkin = skinKey
					rw._gOwnedGen = ownedGen
					rw._isAllEntry = isAll
					rw._groupKey = grp and grp.groupKey or nil
					rw._groupData = grp
					rw._primaryAuctionID = grp and grp.primaryAuctionID or nil

					local bgMode = isSel and 1 or (((i % 2) == 0) and 2 or 3)
					if rw._bgMode ~= bgMode or rw._bgLight ~= isLight then
						rw._bgMode = bgMode
						rw._bgLight = isLight
						if bgMode == 1 then
							if isLight then
								rw.bg:SetColorTexture(0.14, 0.42, 0.78, 0.14)
								rw.selBar:SetColorTexture(0.14, 0.42, 0.78, 0.90)
							else
								rw.bg:SetColorTexture(0.78, 0.58, 0.18, 0.18)
								rw.selBar:SetColorTexture(0.94, 0.76, 0.30, 0.95)
							end
							H.setShownCached(rw.selBar, true)
						else
							H.setShownCached(rw.selBar, false)
							if bgMode == 2 then
								local sc = isLight and 0 or 1
								rw.bg:SetColorTexture(sc, sc, sc, isLight and 0.025 or 0.022)
							else
								rw.bg:SetColorTexture(0, 0, 0, 0)
							end
						end
					end

					if isAll then
						rw._gTot = totalAllCount
						local coinIcon = (ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.icon_coins)
							or "Interface\\Icons\\INV_Misc_Coin_01"
						if rw._lastIconTex ~= coinIcon then
							rw._lastIconTex = coinIcon
							rw.icon:SetTexture(coinIcon)
							if rw.icon.SetTexCoord then rw.icon:SetTexCoord(0, 1, 0, 1) end
						end
						if rw.icon.SetVertexColor then
							if isLight then rw.icon:SetVertexColor(0.62, 0.42, 0.04, 0.96)
							else rw.icon:SetVertexColor(0.96, 0.80, 0.34, 0.96) end
						end
						if rw.icon.SetAlpha then rw.icon:SetAlpha(1.0) end
						H.setTextCached(rw.nameFs, H.palHex("hexGold", isLight and "8a5a00" or "f5cc5c") .. "All Auctions|r")
						H.setTextCached(rw.statusFs, mutedHex .. tostring(totalAllCount) .. "|r")
					elseif grp then
						rw._gVer = grp._ver
						rw._gName = grp.name
						rw._gIcon = grp.icon
						rw._gQual = grp.quality or 1
						local iconTex = grp.icon or H.resolveIcon(grp.itemID)
						if rw._lastIconTex ~= iconTex then
							rw._lastIconTex = iconTex
							rw.icon:SetTexture(iconTex)
							if rw.icon.SetTexCoord then rw.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
						end
						if rw.icon.SetVertexColor then rw.icon:SetVertexColor(1, 1, 1, 1) end
						local isCanceledOnly = ((grp.openCount or 0) == 0) and ((grp.soldCount or 0) == 0) and ((grp.canceledCount or 0) > 0)
						if rw.icon.SetAlpha then rw.icon:SetAlpha(isCanceledOnly and 0.55 or 1.0) end
						if isCanceledOnly then
							H.setTextCached(rw.nameFs, mutedHex .. tostring(grp.name or "Item") .. "|r")
						else
							local qHex = H.getQualHex(grp.quality or 1, isLight, skinKey)
							H.setTextCached(rw.nameFs, qHex .. tostring(grp.name or "Item") .. "|r")
						end
						local tag, tagHex = H.getGroupBadgeAndHex(grp, isLight)
						H.setTextCached(rw.statusFs, tagHex .. tag .. "|r")
					end
				end
				H.setShownCached(rw, true)
			else
				rw._gKey = nil
				rw._isAllEntry = nil
				rw._groupKey = nil
				rw._groupData = nil
				rw._primaryAuctionID = nil
				H.setShownCached(rw.hoverTex, false)
				H.setShownCached(rw.selBar, false)
				H.setShownCached(rw, false)
			end
		end
	end

	function H.paintAuctionRow(ar, idx, rec, isSel, isConfirm, isLight, skinKey, themeSig, curRev, ownedGen)
		local isPend = (rec.pendingCancel == true)
		local cancMin = rec.isCanceled and math.floor(((_G.time and tonumber(_G.time())) or 0) / 60) or 0
		local dirty = ar._aForce
			or ar._aAid ~= rec.auctionID
			or ar._aStatus ~= rec.status
			or ar._aPend ~= isPend
			or ar._aPrice ~= rec.unitPrice
			or ar._aVal ~= rec.totalValue
			or ar._aQty ~= rec.quantity
			or ar._aTime ~= rec.timeLeftSeconds
			or ar._aCancAt ~= rec.canceledAt
			or ar._aCancMin ~= cancMin
			or ar._aBuyer ~= rec.buyer
			or ar._aBidder ~= rec.bidder
			or ar._aAhead ~= rec.itemsAhead
			or ar._aSel ~= isSel
			or ar._aConf ~= isConfirm
			or ar._aName ~= rec.name
			or ar._aIcon ~= rec.icon
			or ar._aQual ~= (rec.quality or 1)
			or ar._aLight ~= isLight
			or ar._aSkin ~= skinKey
			or ar._aCurRev ~= curRev
			or ar._aOwnedGen ~= ownedGen
		if not dirty then return end

		ar._aForce = nil
		ar._lastRenderVer = (ar._lastRenderVer or 0) + 1
		ar._aAid = rec.auctionID
		ar._aStatus = rec.status
		ar._aPend = isPend
		ar._aPrice = rec.unitPrice
		ar._aVal = rec.totalValue
		ar._aQty = rec.quantity
		ar._aTime = rec.timeLeftSeconds
		ar._aCancAt = rec.canceledAt
		ar._aCancMin = cancMin
		ar._aBuyer = rec.buyer
		ar._aBidder = rec.bidder
		ar._aAhead = rec.itemsAhead
		ar._aSel = isSel
		ar._aConf = isConfirm
		ar._aName = rec.name
		ar._aIcon = rec.icon
		ar._aQual = rec.quality or 1
		ar._aLight = isLight
		ar._aSkin = skinKey
		ar._aCurRev = curRev
		ar._aOwnedGen = ownedGen
		ar._auctionID = rec.auctionID
		ar._rowData = rec
		ar._isCancelable = (not rec.isSold) and (not rec.isCanceled)

		local isUc = (rec.status == "undercut" or rec.status == "cached_undercut")
		local isBid = (not rec.isSold) and (not rec.isCanceled) and (rec.hasBid == true or rec.status == "has_bid")
		local bgMode = isSel and 1 or (rec.isSold and 5 or (rec.isCanceled and 6 or (isUc and 2 or (isBid and 7 or (((idx % 2) == 0) and 3 or 4)))))
		if ar._bgMode ~= bgMode or ar._bgLight ~= isLight then
			ar._bgMode = bgMode
			ar._bgLight = isLight
			-- Reserve crisp 3px gold left accent bar + subtle top/bottom gold hairlines strictly for selected row (isSel)
			if bgMode == 1 then
				if isLight then
					ar.bg:SetColorTexture(0.14, 0.42, 0.78, 0.14)
					ar.accentBar:SetColorTexture(0.14, 0.42, 0.78, 0.96)
					ar.selTop:SetColorTexture(0.14, 0.42, 0.78, 0.36)
					ar.selBot:SetColorTexture(0.14, 0.42, 0.78, 0.36)
				else
					ar.bg:SetColorTexture(0.78, 0.58, 0.18, 0.20)
					ar.accentBar:SetColorTexture(1.00, 0.82, 0.32, 1.00)
					ar.selTop:SetColorTexture(0.96, 0.78, 0.32, 0.42)
					ar.selBot:SetColorTexture(0.96, 0.78, 0.32, 0.42)
				end
				H.setShownCached(ar.accentBar, true)
				H.setShownCached(ar.selTop, true)
				H.setShownCached(ar.selBot, true)
			else
				H.setShownCached(ar.accentBar, false)
				H.setShownCached(ar.selTop, false)
				H.setShownCached(ar.selBot, false)
				if bgMode == 2 then
					if isLight then ar.bg:SetColorTexture(0.90, 0.18, 0.18, 0.08)
					else ar.bg:SetColorTexture(0.55, 0.08, 0.08, 0.14) end
				elseif bgMode == 5 then
					if isLight then ar.bg:SetColorTexture(0.10, 0.58, 0.24, 0.08)
					else ar.bg:SetColorTexture(0.04, 0.16, 0.08, 0.30) end
				elseif bgMode == 7 then
					if isLight then ar.bg:SetColorTexture(0.95, 0.72, 0.14, 0.09)
					else ar.bg:SetColorTexture(0.46, 0.30, 0.06, 0.14) end
				elseif bgMode == 6 then
					local sc = isLight and 0.25 or 0.50
					ar.bg:SetColorTexture(sc, sc, sc, isLight and 0.05 or 0.06)
				elseif bgMode == 3 then
					local sc = isLight and 0 or 1
					ar.bg:SetColorTexture(sc, sc, sc, isLight and 0.03 or 0.025)
				else
					ar.bg:SetColorTexture(0, 0, 0, 0)
				end
			end
		end

		local iconTex = rec.icon or H.resolveIcon(rec.itemID)
		if ar._lastIconTex ~= iconTex then
			ar._lastIconTex = iconTex
			ar.icon:SetTexture(iconTex)
		end
		if (rec.isSold or rec.isCanceled or isPend) and ar.hoverTex and ar.hoverTex.IsShown and ar.hoverTex:IsShown() then
			ar.hoverTex:Hide()
		end
		local rowAlpha = rec.isCanceled and 0.55 or 1.0
		if ar.icon.SetAlpha then ar.icon:SetAlpha(rowAlpha) end
		if ar.cPrice.SetAlpha then ar.cPrice:SetAlpha(rowAlpha) end
		if ar.cQty.SetAlpha then ar.cQty:SetAlpha(rowAlpha) end

		local mutedHex = H.palHex("hexMuted", "8a8880")
		local posHex = H.palHex("hexPositive", "30d158")
		local txtHex = H.palHex("hexText", isLight and "1c1c1e" or "e6e4de")
		if rec.isSold then
			-- Blizzard Ref 1 style: green "Sold: " + muted item name (avoids green-on-green clash on Uncommon items)
			H.setTextCached(ar.cName, posHex .. "Sold: |r" .. mutedHex .. tostring(rec.name or "Item") .. "|r")
			H.setTextCached(ar.cPrice, mutedHex .. "Net |r" .. H.fmtCoin(rec.totalValue or rec.unitPrice))
			H.setTextCached(ar.cTime, mutedHex .. H.formatSoldEta(rec.timeLeftSeconds) .. "|r")
		elseif rec.isCanceled then
			H.setTextCached(ar.cName, mutedHex .. "Canceled: " .. tostring(rec.name or "Item") .. "|r")
			H.setTextCached(ar.cPrice, H.fmtCoin(rec.unitPrice))
			H.setTextCached(ar.cTime, mutedHex .. "-|r")
		else
			H.setTextCached(ar.cName, H.getQualHex(rec.quality or 1, isLight, skinKey) .. tostring(rec.name or "Item") .. "|r")
			H.setTextCached(ar.cPrice, H.fmtCoin(rec.unitPrice))
			H.setTextCached(ar.cTime, mutedHex .. H.formatTimeLeft(rec.timeLeftSeconds, rec.timeLeft) .. "|r")
		end
		H.setTextCached(ar.cQty, txtHex .. tostring(rec.quantity or 1) .. "|r")

		local ucTag, ucHex = H.getOverviewUndercutTag(rec, isLight)
		H.setTextCached(ar.cUc, ucHex .. ucTag .. "|r")

		if rec.isSold then
			if rec.buyer and rec.buyer ~= "" then
				H.setTextCached(ar.cInfo, mutedHex .. "Buyer: |r" .. txtHex .. tostring(rec.buyer) .. "|r")
			else
				H.setTextCached(ar.cInfo, mutedHex .. "Pending mail|r")
			end
		elseif rec.isCanceled then
			H.setTextCached(ar.cInfo, mutedHex .. H.formatRelativeAge(rec.canceledAt) .. "|r")
		elseif rec.hasBid then
			local gHex = H.palHex("hexGold", isLight and "8a5a00" or "f5cc5c")
			if rec.bidder and rec.bidder ~= "" then
				H.setTextCached(ar.cInfo, mutedHex .. "Bidder: |r" .. gHex .. tostring(rec.bidder) .. "|r")
			else
				H.setTextCached(ar.cInfo, mutedHex .. "Active bid|r")
			end
		elseif rec.itemsAhead ~= nil then
			local ahead = tonumber(rec.itemsAhead) or 0
			local aHex = (rec.status == "undercut" and ahead > 0) and H.palHex("hexDanger", "ff4d45")
				or ((rec.status == "own_alt" or rec.status == "own_alt_est") and H.palHex("hexInfo", isLight and "1064b0" or "56d4e8"))
				or (ahead == 0 and posHex) or mutedHex
			local aTxt = (ahead == 0) and "0 (top)" or (H.formatInt(ahead) .. " ahead")
			H.setTextCached(ar.cInfo, aHex .. aTxt .. "|r")
		else
			H.setTextCached(ar.cInfo, mutedHex .. "-|r")
		end

		if rec.isSold or rec.isCanceled then
			H.setShownCached(ar.cancelBtn, false)
		else
			if isConfirm then
				H.setBtnTextCached(ar.cancelBtn, "Confirm")
				H.syncBtnStateAndPaint(ar.cancelBtn, true, "aconf:" .. themeSig, ST.confirmFill, ST.confirmStroke, ST.confirmText)
			elseif isUc then
				H.setBtnTextCached(ar.cancelBtn, isPend and "..." or "Cancel")
				H.syncBtnStateAndPaint(ar.cancelBtn, not isPend, "auc:" .. themeSig,
					isLight and ST.rowUcFillL or ST.rowUcFillD,
					isLight and ST.rowUcStrokeL or ST.rowUcStrokeD,
					isLight and ST.rowUcTextL or ST.rowUcTextD)
			elseif isBid then
				H.setBtnTextCached(ar.cancelBtn, isPend and "..." or "Cancel")
				H.syncBtnStateAndPaint(ar.cancelBtn, not isPend, "abid:" .. themeSig,
					isLight and ST.rowBidFillL or ST.rowBidFillD,
					isLight and ST.rowBidStrokeL or ST.rowBidStrokeD,
					isLight and ST.rowBidTextL or ST.rowBidTextD)
			else
				H.setBtnTextCached(ar.cancelBtn, isPend and "..." or "Cancel")
				H.syncBtnStateAndPaint(ar.cancelBtn, not isPend, "apill:" .. themeSig,
					isLight and ST.rowPillFillL or ST.rowPillFillD,
					isLight and ST.rowPillStrokeL or ST.rowPillStrokeD,
					isLight and ST.rowPillTextL or ST.rowPillTextD)
			end
			H.setShownCached(ar.cancelBtn, true)
		end
	end

	function H.renderAuctionsOverview(st, isLight, forceScrollRepaint)
		local W = UI.w
		local aArea = W.auctionsArea
		if not (aArea and W.auctionsRows) then return end

		if UI.hoverFreezeActive and not (st and st.options and st.options.oneClickRowCancel == true) then
			H.clearHoverFreeze()
		end
		if UI.hoverFreezeActive and not forceScrollRepaint then
			UI.deferredRender = true
			local fRows = UI.frozenRows
			if fRows then
				local visF = H.getVisibleRowCount(aArea, AUCTIONS_ROW_H, AUCTIONS_VISIBLE_ROWS, 3)
				local curRevF = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
				local skinKeyF = H.getSkinKey()
				local themeSigF = (isLight and "L:" or "D:") .. tostring(skinKeyF)
				local selIDF = st and st.selectedAuctionID or nil
				local confIDF = st and st.cancelConfirm and st.cancelConfirm.auctionID or nil
				for i = 1, math.min(visF, AUCTIONS_VISIBLE_ROWS) do
					local slot = UI.auctionsScrollOffset + i
					local rec = fRows[slot]
					local ar = W.auctionsRows[i]
					if rec and ar then
						local aid = rec.auctionID
						local swapped = false
						local cancRec = st and st.canceledByAuctionID and st.canceledByAuctionID[aid] or nil
						if cancRec and cancRec ~= rec then
							rec = cancRec
							fRows[slot] = rec
							swapped = true
						elseif (not rec.isCanceled) and st and st.rowsByAuctionID and st.rowsByAuctionID[aid] then
							local liveRec = st.rowsByAuctionID[aid]
							if liveRec ~= rec or (liveRec.pendingCancel == true) ~= (rec.pendingCancel == true)
								or liveRec.status ~= rec.status or liveRec.isSold ~= rec.isSold or liveRec.hasBid ~= rec.hasBid then
								rec = liveRec
								fRows[slot] = rec
								swapped = true
							end
						end
						local isConf = (confIDF == aid)
						local isPend = (rec.pendingCancel == true)
						if swapped or (ar._aSel == true) ~= (selIDF == aid) or (ar._aConf == true) ~= isConf or (ar._aPend == true) ~= isPend then
							H.paintAuctionRow(ar, i, rec, selIDF == aid, isConf, isLight, skinKeyF, themeSigF, curRevF, ar._aOwnedGen or 0)
						end
					end
				end
			end
			return
		end

		local rows = (UI.hoverFreezeActive and UI.frozenRows) or (st and st.filteredRows) or ST.emptyTbl
		local vis = H.getVisibleRowCount(aArea, AUCTIONS_ROW_H, AUCTIONS_VISIBLE_ROWS, 3)
		local maxOff = math.max(0, #rows - vis)
		if UI.auctionsScrollOffset > maxOff then UI.auctionsScrollOffset = maxOff end
		if UI.auctionsScrollOffset < 0 then UI.auctionsScrollOffset = 0 end

		local hasScroll = W.auctionsScroll:Update(UI.auctionsScrollOffset, vis, #rows, isLight)
		local rawW = (aArea.GetWidth and aArea:GetWidth()) or 0
		if rawW < 240 then
			local tfW = H.getTabFrameWidth()
			local lpW = (W.leftPane and W.leftPane.GetWidth and W.leftPane:GetWidth()) or ((tfW >= 960) and 184 or 160)
			rawW = math.max(360, tfW - 10 - lpW - 8 - 10 - 2)
		end
		H.layoutAuctionsColumns(math.floor(rawW + 0.5), hasScroll)

		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = H.getSkinKey()
		local ownedGen = (st and st.ownedRefreshGen) or 0
		local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
		local selID = st and st.selectedAuctionID or nil
		local confID = st and st.cancelConfirm and st.cancelConfirm.auctionID or nil

		-- Update Name column header cleanly (plain "Name" for All Auctions; "Name - <Item> (N)" when filtered to a group)
		local eng = ns.AHCancelEngine
		local groups = (eng and eng.GetItemGroups and eng.GetItemGroups()) or (st and st.itemGroups)
		local selGroupKey = st and st.selectedItemGroupKey or nil
		local grpLabel = nil
		if selGroupKey and groups then
			for gi = 1, #groups do
				if groups[gi].groupKey == selGroupKey then
					grpLabel = tostring(groups[gi].name or "")
					break
				end
			end
		end
		if UI.lastAHdrGrp ~= selGroupKey or UI.lastAHdrGrpLabel ~= grpLabel or UI.lastAHdrN ~= #rows
			or UI.lastAHdrLight ~= isLight or UI.lastAHdrSkin ~= skinKey then
			UI.lastAHdrGrp = selGroupKey
			UI.lastAHdrGrpLabel = grpLabel
			UI.lastAHdrN = #rows
			UI.lastAHdrLight = isLight
			UI.lastAHdrSkin = skinKey
			local hdrHex = isLight and "|cff2c323b" or "|cffd8d2c5"
			if grpLabel and grpLabel ~= "" then
				local gHex = H.palHex("hexGold", isLight and "8a5a00" or "f5cc5c")
				H.setTextCached(W.aColName, hdrHex .. "Name  -  |r" .. gHex .. grpLabel .. string.format(" (%d)|r", #rows))
			else
				H.setTextCached(W.aColName, hdrHex .. "Name|r")
			end
		end

		H.setShownCached(W.auctionsEmptyFs, #rows == 0)

		for i = 1, AUCTIONS_VISIBLE_ROWS do
			local ar = W.auctionsRows[i]
			local slot = UI.auctionsScrollOffset + i
			local rec = (i <= vis) and rows[slot] or nil
			if rec then
				if UI.hoverFreezeActive and UI.frozenRows == rows then
					local cancRec = st and st.canceledByAuctionID and st.canceledByAuctionID[rec.auctionID] or nil
					if cancRec and cancRec ~= rec then
						rec = cancRec
						rows[slot] = rec
					elseif (not rec.isCanceled) and st and st.rowsByAuctionID and st.rowsByAuctionID[rec.auctionID] then
						local liveRec = st.rowsByAuctionID[rec.auctionID]
						if liveRec ~= rec or (liveRec.pendingCancel == true) ~= (rec.pendingCancel == true)
							or liveRec.status ~= rec.status or liveRec.isSold ~= rec.isSold or liveRec.hasBid ~= rec.hasBid then
							rec = liveRec
							rows[slot] = rec
						end
					end
				end
				ar._aForce = forceScrollRepaint and true or nil
				H.paintAuctionRow(ar, i, rec, selID == rec.auctionID, confID == rec.auctionID, isLight, skinKey, themeSig, curRev, ownedGen)
				H.setShownCached(ar, true)
			else
				ar._aAid = nil
				ar._auctionID = nil
				ar._rowData = nil
				ar._isCancelable = false
				H.setShownCached(ar.hoverTex, false)
				H.setShownCached(ar.accentBar, false)
				H.setShownCached(ar.selTop, false)
				H.setShownCached(ar.selBot, false)
				H.setShownCached(ar, false)
			end
		end
	end

	function H.layoutMarketColumns(availW, hasScroll)
		local W = UI.w
		if not (W.mColBar and W.marketRows) then return end
		local scrollFlag = hasScroll and 1 or 0
		if UI.lastMarketColW == availW and UI.lastMarketColScroll == scrollFlag then return end
		UI.lastMarketColW = availW
		UI.lastMarketColScroll = scrollFlag

		local wide = (availW >= 460)
		local priceW = wide and 126 or 104
		local qtyW = wide and 64 or 48
		local tagW = wide and 84 or 68
		local gap1 = wide and 10 or 6
		local gap2 = wide and 12 or 8
		local gap3 = wide and 8 or 6
		local hdrPadL = 11
		local hdrPadR = hasScroll and -17 or -8
		local rowPadL = 6
		local rowPadR = -6

		W.mColPrice:ClearAllPoints()
		W.mColPrice:SetPoint("LEFT", W.mColBar, "LEFT", hdrPadL, 0)
		W.mColPrice:SetWidth(priceW)

		W.mColQty:ClearAllPoints()
		W.mColQty:SetPoint("LEFT", W.mColPrice, "RIGHT", gap1, 0)
		W.mColQty:SetWidth(qtyW)

		W.mColTag:ClearAllPoints()
		W.mColTag:SetPoint("RIGHT", W.mColBar, "RIGHT", hdrPadR, 0)
		W.mColTag:SetWidth(tagW)

		W.mColOwner:ClearAllPoints()
		W.mColOwner:SetPoint("LEFT", W.mColQty, "RIGHT", gap2, 0)
		W.mColOwner:SetPoint("RIGHT", W.mColTag, "LEFT", -gap3, 0)

		for i = 1, MARKET_VISIBLE_ROWS do
			local mr = W.marketRows[i]
			if mr then
				mr.cPrice:ClearAllPoints()
				mr.cPrice:SetPoint("LEFT", mr, "LEFT", rowPadL, 0)
				mr.cPrice:SetWidth(priceW)

				mr.cQty:ClearAllPoints()
				mr.cQty:SetPoint("LEFT", mr.cPrice, "RIGHT", gap1, 0)
				mr.cQty:SetWidth(qtyW)

				mr.cTag:ClearAllPoints()
				mr.cTag:SetPoint("RIGHT", mr, "RIGHT", rowPadR, 0)
				mr.cTag:SetWidth(tagW)

				mr.cOwner:ClearAllPoints()
				mr.cOwner:SetPoint("LEFT", mr.cQty, "RIGHT", gap2, 0)
				mr.cOwner:SetPoint("RIGHT", mr.cTag, "LEFT", -gap3, 0)
			end
		end
	end

	function H.layoutHistoryColumns(availW, hasScroll)
		local W = UI.w
		if not (W.hColBar and W.historyRows) then return end
		local scrollFlag = hasScroll and 1 or 0
		if UI.lastHistoryColW == availW and UI.lastHistoryColScroll == scrollFlag then return end
		UI.lastHistoryColW = availW
		UI.lastHistoryColScroll = scrollFlag

		local wide = (availW >= 460)
		local whenW = wide and 70 or 54
		local priceW = wide and 130 or 106
		local qtyW = wide and 68 or 52
		local velW = wide and 82 or 66
		local gap = wide and 10 or 6
		local hdrPadL = 11
		local hdrPadR = hasScroll and -17 or -8
		local rowPadL = 6

		W.hColWhen:ClearAllPoints()
		W.hColWhen:SetPoint("LEFT", W.hColBar, "LEFT", hdrPadL, 0)
		W.hColWhen:SetWidth(whenW)

		W.hColPrice:ClearAllPoints()
		W.hColPrice:SetPoint("LEFT", W.hColWhen, "RIGHT", gap, 0)
		W.hColPrice:SetWidth(priceW)

		W.hColQty:ClearAllPoints()
		W.hColQty:SetPoint("LEFT", W.hColPrice, "RIGHT", gap, 0)
		W.hColQty:SetWidth(qtyW)

		W.hColVel:ClearAllPoints()
		W.hColVel:SetPoint("LEFT", W.hColQty, "RIGHT", gap, 0)
		W.hColVel:SetWidth(velW)

		if W.hColRange then
			W.hColRange:ClearAllPoints()
			W.hColRange:SetPoint("LEFT", W.hColVel, "RIGHT", gap, 0)
			W.hColRange:SetPoint("RIGHT", W.hColBar, "RIGHT", hdrPadR, 0)
		end

		for i = 1, HISTORY_VISIBLE_ROWS do
			local hr = W.historyRows[i]
			if hr then
				hr.c1:ClearAllPoints()
				hr.c1:SetPoint("LEFT", hr, "LEFT", rowPadL, 0)
				hr.c1:SetWidth(whenW)

				hr.c2:ClearAllPoints()
				hr.c2:SetPoint("LEFT", hr.c1, "RIGHT", gap, 0)
				hr.c2:SetWidth(priceW)

				hr.c3:ClearAllPoints()
				hr.c3:SetPoint("LEFT", hr.c2, "RIGHT", gap, 0)
				hr.c3:SetWidth(qtyW)

				hr.c4:ClearAllPoints()
				hr.c4:SetPoint("LEFT", hr.c3, "RIGHT", gap, 0)
				hr.c4:SetWidth(velW)
			end
		end
	end

	function H.renderMarketOverview(st, isLight)
		local W = UI.w
		local mArea = W.marketArea
		if not (mArea and W.marketRows) then return end

		local sel = st.selectedRow
		local skinKey = H.getSkinKey()
		if W.mCancelBtn then
			local canM = sel ~= nil and (not sel.isSold) and (not sel.isCanceled)
			local isConf = canM and st.cancelConfirm ~= nil and st.cancelConfirm.auctionID == sel.auctionID
			local isPend = canM and (sel.pendingCancel == true)
			local hasBid = canM and (sel.hasBid == true)
			local selSt = canM and (sel.status or "") or ""
			if UI._mBtnCan ~= canM or UI._mBtnConf ~= isConf or UI._mBtnPend ~= isPend
				or UI._mBtnBid ~= hasBid or UI._mBtnSt ~= selSt
				or UI._mBtnLight ~= isLight or UI._mBtnSkin ~= skinKey then
				UI._mBtnCan = canM
				UI._mBtnConf = isConf
				UI._mBtnPend = isPend
				UI._mBtnBid = hasBid
				UI._mBtnSt = selSt
				UI._mBtnLight = isLight
				UI._mBtnSkin = skinKey
				local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
				local isUc = canM and (selSt == "undercut" or selSt == "cached_undercut")
				if canM then
					if isConf then
						H.setBtnTextCached(W.mCancelBtn, "Confirm")
						H.syncBtnStateAndPaint(W.mCancelBtn, true, "mconf:" .. themeSig, ST.confirmFill, ST.confirmStroke, ST.confirmText)
					elseif hasBid then
						H.setBtnTextCached(W.mCancelBtn, isPend and "..." or "Cancel")
						H.syncBtnStateAndPaint(W.mCancelBtn, not isPend, "mbid:" .. themeSig,
							isLight and ST.rowBidFillL or ST.rowBidFillD,
							isLight and ST.rowBidStrokeL or ST.rowBidStrokeD,
							isLight and ST.rowBidTextL or ST.rowBidTextD)
					elseif isUc then
						H.setBtnTextCached(W.mCancelBtn, isPend and "..." or "Cancel")
						H.syncBtnStateAndPaint(W.mCancelBtn, not isPend, "muc:" .. themeSig,
							isLight and ST.rowUcFillL or ST.rowUcFillD,
							isLight and ST.rowUcStrokeL or ST.rowUcStrokeD,
							isLight and ST.rowUcTextL or ST.rowUcTextD)
					else
						H.setBtnTextCached(W.mCancelBtn, isPend and "..." or "Cancel")
						H.syncBtnStateAndPaint(W.mCancelBtn, not isPend, "mpill:" .. themeSig,
							isLight and ST.rowPillFillL or ST.rowPillFillD,
							isLight and ST.rowPillStrokeL or ST.rowPillStrokeD,
							isLight and ST.rowPillTextL or ST.rowPillTextD)
					end
					H.setShownCached(W.mCancelBtn, true)
				else
					H.setShownCached(W.mCancelBtn, false)
				end
			end
		end

		local rawRungs = (sel and st.marketByQuerySig and st.marketByQuerySig[sel.queryKeySig]) or ST.emptyTbl
		local vis = H.getVisibleRowCount(mArea, MARKET_ROW_H, MARKET_VISIBLE_ROWS, 3)
		local rawW = (mArea.GetWidth and mArea:GetWidth()) or 500
		if rawW < 240 then rawW = 500 end
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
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
			local eng = ns.AHCancelEngine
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
				for i = n + 1, #filt do filt[i] = nil end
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
		H.layoutMarketColumns(availW, hasScroll)

		if sel then
			H.setTextCached(W.mHdrFs, H.palHex("hexGold", isLight and "8a5a00" or "f5cc5c") .. "Market Depth:|r "
				.. H.palHex("hexText", isLight and "1c1c1e" or "ffffff") .. tostring(sel.name or "Item")
				.. string.format(" (%d rungs cached)|r", #rungs))
		else
			H.setTextCached(W.mHdrFs, H.palHex("hexMuted", "98989d") .. "Market Depth - Select an active listing|r")
		end

		if #rungs == 0 then
			local msg = sel and "No live order-book rungs cached yet. Run Undercut Scan." or "Select an active listing to inspect its order book."
			H.setTextCached(W.marketEmptyFs, H.palHex("hexMuted", "98989d") .. msg .. "|r")
			H.setShownCached(W.marketEmptyFs, true)
		else
			H.setShownCached(W.marketEmptyFs, false)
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
				mr._mCumQty = cumQty
				mr._mTotalQty = totalQty
				mr._mMyPrice = myPrice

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
							mr.bg:SetColorTexture(isLight and 0.00 or 0.06, isLight and 0.48 or 0.24, isLight and 0.18 or 0.14, isLight and 0.10 or 0.32)
						elseif bgMode == 2 then
							mr.bg:SetColorTexture(isLight and 0.90 or 0.50, isLight and 0.18 or 0.08, isLight and 0.18 or 0.08, isLight and 0.08 or 0.16)
						elseif bgMode == 3 then
							local sc = isLight and 0 or 1
							mr.bg:SetColorTexture(sc, sc, sc, isLight and 0.03 or 0.025)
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
						local dAlpha = isOwn and (isLight and 0.24 or 0.26) or (isLight and 0.20 or 0.22)
						mr.depthBar:SetColorTexture(dc[1], dc[2], dc[3], dAlpha)
					end
					H.setShownCached(mr.depthBar, true)

					H.setTextCached(mr.cPrice, H.fmtCoin(rg.price))
					H.setTextCached(mr.cQty, H.palHex("hexText", isLight and "1c1c1e" or "ffffff") .. tostring(qn) .. "|r")

					if rg.ownerKind == "self" then
						mr._mOwnerLabel = "You (Exclusive)"
						H.setTextCached(mr.cOwner, H.palHex("hexPositive", "30d158") .. "You (Exclusive)|r")
						H.setTextCached(mr.cTag, H.palHex("hexPositive", "30d158") .. "Top|r")
					elseif rg.ownerKind == "own_alt" then
						mr._mOwnerLabel = "Own Alt (" .. tostring(rg.altName or "Alt") .. ")"
						H.setTextCached(mr.cOwner, H.palHex("hexInfo", "56d4e8") .. mr._mOwnerLabel .. "|r")
						H.setTextCached(mr.cTag, H.palHex("hexInfo", "56d4e8") .. "Own Alt|r")
					elseif rg.ownerKind == "own_alt_est" then
						mr._mOwnerLabel = "Own Alt (Est.)"
						H.setTextCached(mr.cOwner, H.palHex("hexInfo", "56d4e8") .. "Own Alt (Est.)|r")
						H.setTextCached(mr.cTag, H.palHex("hexInfo", "56d4e8") .. "Alt Est|r")
					elseif rg.containsOwnerItem then
						mr._mOwnerLabel = string.format("Mixed (%d/%d yours)", tonumber(rg.numOwnerItems) or 0, qn)
						H.setTextCached(mr.cOwner, H.palHex("hexWarning", "ff9230") .. mr._mOwnerLabel .. "|r")
						H.setTextCached(mr.cTag, H.palHex("hexDanger", "ff453a") .. "Tied|r")
					else
						local ownerLbl = (firstOwner ~= "" and firstOwner) or "Competitor"
						mr._mOwnerLabel = tostring(ownerLbl)
						H.setTextCached(mr.cOwner, H.palHex("hexMuted", "98989d") .. mr._mOwnerLabel .. "|r")
						H.setTextCached(mr.cTag, isUndercutter and (H.palHex("hexDanger", "ff453a") .. "Undercut|r") or (H.palHex("hexMuted", "98989d") .. "-|r"))
					end
				end
				H.setShownCached(mr, true)
			else
				mr._mPrice = nil
				mr._mCumQty = nil
				mr._mTotalQty = nil
				mr._mOwnerLabel = nil
				H.setShownCached(mr.depthBar, false)
				H.setShownCached(mr, false)
			end
		end
	end

	function H.renderUndercutQueue(st, isLight)
		local W = UI.w
		local qArea = W.queueArea
		if not (qArea and W.queueRows) then return end

		local list = st.undercutQueue or ST.emptyTbl
		local vis = H.getVisibleRowCount(qArea, QUEUE_ROW_H, QUEUE_VISIBLE_ROWS, 3)
		local maxOff = math.max(0, #list - vis)
		if UI.queueScrollOffset > maxOff then UI.queueScrollOffset = maxOff end
		if UI.queueScrollOffset < 0 then UI.queueScrollOffset = 0 end

		local hasScroll = W.queueScroll:Update(UI.queueScrollOffset, vis, #list, isLight)
		local rightPad = hasScroll and -9 or 0
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = H.getSkinKey()
		local ownedGen = st.ownedRefreshGen or 0
		local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
		local ucRisk = st.totals and st.totals.undercutGoldAtRisk or 0
		if UI.lastQHdrN ~= #list or UI.lastQHdrRisk ~= ucRisk or UI.lastQHdrLight ~= isLight or UI.lastQHdrSkin ~= skinKey or UI.lastQHdrCurRev ~= curRev then
			UI.lastQHdrN = #list
			UI.lastQHdrRisk = ucRisk
			UI.lastQHdrLight = isLight
			UI.lastQHdrSkin = skinKey
			UI.lastQHdrCurRev = curRev
			H.setTextCached(W.qHdrFs, H.palHex("hexGold", isLight and "8a5a00" or "f5cc5c")
				.. string.format("Undercut Queue: %d actionable (%s at risk)|r", #list, H.fmtCoin(ucRisk)))
		end

		H.setShownCached(W.queueEmptyFs, #list == 0)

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
						qr.bg:SetColorTexture(isLight and 0.14 or 0.78, isLight and 0.42 or 0.58, isLight and 0.78 or 0.18, isLight and 0.13 or 0.18)
					elseif (i % 2) == 0 then
						local sc = isLight and 0 or 1
						qr.bg:SetColorTexture(sc, sc, sc, isLight and 0.03 or 0.025)
					else
						qr.bg:SetColorTexture(0, 0, 0, 0)
					end
					local iconTex = rec.icon or H.resolveIcon(rec.itemID)
					if qr._lastIconTex ~= iconTex then
						qr._lastIconTex = iconTex
						qr.icon:SetTexture(iconTex)
					end
					local qHex = H.getQualHex(rQual, isLight, skinKey)
					qr.nameFs:SetText(qHex .. tostring(rec.name or "Item") .. "|r" .. H.palHex("hexMuted", "98989d") .. " x" .. tostring(rec.quantity or 1) .. "|r")
					qr.priceFs:SetText(H.fmtCoin(rec.unitPrice) .. " " .. H.palHex("hexDanger", "ff453a") .. "vs |r" .. H.fmtCoin(rec.minPrice))
					qr.riskFs:SetText(H.fmtCoin(rec.goldAtRisk))

					if isConfirm then
						H.setBtnTextCached(qr.cancelBtn, "Confirm")
						H.paintBtnCached(qr.cancelBtn, "qconf:" .. themeSig, ST.confirmFill, ST.confirmStroke, ST.confirmText)
					else
						H.setBtnTextCached(qr.cancelBtn, "Cancel")
						H.paintBtnCached(qr.cancelBtn, "qpill:" .. themeSig,
							isLight and ST.rowUcFillL or ST.rowUcFillD,
							isLight and ST.rowUcStrokeL or ST.rowUcStrokeD,
							isLight and ST.rowUcTextL or ST.rowUcTextD)
					end
				end
				H.setShownCached(qr, true)
			else
				qr._auctionID = nil
				qr._qAid = nil
				H.setShownCached(qr, false)
			end
		end
	end

	function H.renderHistoryView(st, isLight)
		local W = UI.w
		local hArea = W.historyArea
		if not (hArea and W.historyRows) then return end

		local sel = st.selectedRow
		local iid = sel and tonumber(sel.itemID) or 0
		local epoch = (ns.GetPriceDataRevision and tonumber(ns.GetPriceDataRevision())) or tonumber(ns.priceCacheEpoch) or 0
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = H.getSkinKey()
		local vis = H.getVisibleRowCount(hArea, HISTORY_ROW_H, HISTORY_VISIBLE_ROWS, 3)
		local rawW = (hArea.GetWidth and hArea:GetWidth()) or 500
		if rawW < 240 then rawW = 500 end
		local cacheKey = tostring(iid) .. ":" .. tostring(epoch)

		if cacheKey ~= UI.historyCacheKey then
			UI.historyCacheKey = cacheKey
			UI.historyScrollOffset = 0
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
		end

		local rows = UI.historyCacheRows or ST.emptyTbl
		local maxOff = math.max(0, #rows - vis)
		if UI.historyScrollOffset > maxOff then UI.historyScrollOffset = maxOff end
		if UI.historyScrollOffset < 0 then UI.historyScrollOffset = 0 end

		local histViewSig = cacheKey .. ":" .. (isLight and "L:" or "D:") .. tostring(skinKey) .. ":" .. tostring(curRev)
			.. ":" .. tostring(UI.historyScrollOffset) .. ":" .. tostring(vis) .. ":" .. tostring(math.floor(rawW + 0.5))
		if UI.lastHistViewSig == histViewSig then return end
		UI.lastHistViewSig = histViewSig

		local hasScroll = W.historyScroll and W.historyScroll:Update(UI.historyScrollOffset, vis, #rows, isLight) or false
		local rightPad = hasScroll and -9 or 0
		local availW = math.max(300, math.floor(rawW + 0.5) - (hasScroll and 9 or 0))
		H.layoutHistoryColumns(availW, hasScroll)

		local dailySold = (iid > 0 and ns.GetDailySold) and ns.GetDailySold(iid) or nil
		local numListed = (iid > 0 and ns.GetNumListed) and ns.GetNumListed(iid) or nil
		local canon = (iid > 0 and ns.GetCanonicalItemPrice) and ns.GetCanonicalItemPrice(iid) or nil
		local soldTxt = dailySold and string.format("%.1f/d", dailySold) or "-"
		local listTxt = numListed and tostring(math.floor(numListed)) or "-"
		local mutedHex = H.palHex("hexMuted", "98989d")
		local txtHex = H.palHex("hexText", isLight and "1c1c1e" or "ffffff")
		local mktTxt = (canon and canon.price and canon.price > 0) and H.fmtCoin(canon.price) or (mutedHex .. "-|r")
		W.historySumFs:SetText(H.palHex("hexGold", isLight and "8a5a00" or "f5cc5c") .. "7d History:|r "
			.. mutedHex .. "Mkt |r" .. mktTxt
			.. mutedHex .. "  |  Sold/d: |r" .. txtHex .. soldTxt .. "|r"
			.. mutedHex .. "  |  Listed: |r" .. txtHex .. listTxt .. "|r")

		local spark = W.historySpark
		if spark and #rows >= 2 then
			local minP, maxP = math.huge, 0
			local nBars = math.min(16, #rows)
			for bi = 1, nBars do
				local p = rows[nBars - bi + 1].price
				if p < minP then minP = p end
				if p > maxP then maxP = p end
			end
			local isFlat = (maxP <= minP)
			local span = math.max(1, maxP - minP)
			local firstP, lastP = rows[nBars].price, rows[1].price
			local col = (lastP > firstP) and ST.sparkUp or ((lastP < firstP) and ST.sparkDn or ST.sparkFl)
			local sparkW = (spark.GetWidth and spark:GetWidth()) or 112
			if sparkW < 32 then sparkW = 112 end
			local barW = math.min(10, math.max(4, math.floor((sparkW - math.max(0, nBars - 1) * 2) / nBars)))
			local stepW = (nBars > 1) and ((sparkW - barW) / (nBars - 1)) or 0
			spark._minP = minP
			spark._maxP = maxP
			spark._latestPt = rows[1]
			for bi = 1, 16 do
				local bar = spark.bars[bi]
				local hit = spark.barHits and spark.barHits[bi]
				if bi <= nBars then
					local ptRec = rows[nBars - bi + 1]
					local p = ptRec.price
					local bh = isFlat and 9 or math.max(3, math.floor(3 + ((p - minP) / span) * 14 + 0.5))
					local x = (nBars > 1) and math.floor((bi - 1) * stepW + 0.5) or math.floor((sparkW - barW) * 0.5)
					bar:ClearAllPoints()
					bar:SetPoint("BOTTOMLEFT", spark, "BOTTOMLEFT", x, 1)
					bar:SetSize(barW, bh)
					bar:SetColorTexture(col[1], col[2], col[3], 0.85)
					bar:Show()
					if hit then
						hit._pt = ptRec
						hit:ClearAllPoints()
						hit:SetPoint("BOTTOMLEFT", spark, "BOTTOMLEFT", x, 0)
						hit:SetSize(math.max(barW, math.floor(stepW + 0.5)), 18)
						hit:Show()
					end
				else
					bar:Hide()
					if hit then
						hit._pt = nil
						hit:Hide()
					end
				end
			end
			spark:Show()
			if W.hColRange then
				if availW >= 460 then
					W.hColRange:SetText(mutedHex .. H.fmtCoin(minP) .. " - " .. H.fmtCoin(maxP) .. "|r")
					W.hColRange:Show()
				else
					W.hColRange:SetText("")
					W.hColRange:Hide()
				end
			end
		elseif spark then
			spark._minP = nil
			spark._maxP = nil
			spark._latestPt = nil
			for bi = 1, 16 do
				if spark.bars[bi] then spark.bars[bi]:Hide() end
				if spark.barHits and spark.barHits[bi] then
					spark.barHits[bi]._pt = nil
					spark.barHits[bi]:Hide()
				end
			end
			spark:Hide()
			if W.hColRange then
				W.hColRange:SetText("")
				W.hColRange:Hide()
			end
		end

		if #rows == 0 then
			W.historyEmptyFs:SetText(mutedHex .. "No 7-day price history recorded for selected item.|r")
			W.historyEmptyFs:Show()
		else
			W.historyEmptyFs:Hide()
		end

		for i = 1, HISTORY_VISIBLE_ROWS do
			local hr = W.historyRows[i]
			local rec = (i <= vis) and rows[UI.historyScrollOffset + i] or nil
			if rec then
				if hr._lastRightPad ~= rightPad then
					hr._lastRightPad = rightPad
					hr:ClearAllPoints()
					hr:SetPoint("TOPLEFT", hArea, "TOPLEFT", 0, -((i - 1) * HISTORY_ROW_H))
					hr:SetPoint("TOPRIGHT", hArea, "TOPRIGHT", rightPad, -((i - 1) * HISTORY_ROW_H))
				end
				if (i % 2) == 0 then
					local sc = isLight and 0 or 1
					hr.bg:SetColorTexture(sc, sc, sc, isLight and 0.03 or 0.025)
				else
					hr.bg:SetColorTexture(0, 0, 0, 0)
				end
				hr.c1:SetText(mutedHex .. rec.when .. "|r")
				hr.c2:SetText(H.fmtCoin(rec.price))
				hr.c3:SetText(txtHex .. tostring(rec.qty) .. "|r")
				hr.c4:SetText(txtHex .. (rec.vel and string.format("%.1f/d", rec.vel) or "-") .. "|r")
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
		local c = ns.AHChrome
		if c and type(c.IsSpacePendingSync) == "function" then
			return c.IsSpacePendingSync()
		end
		return false
	end

	function AHCancelTab.SyncSpaceBinding(forceClear)
		local c = ns.AHChrome
		if c and type(c.SyncSpaceBinding) == "function" then
			return c.SyncSpaceBinding(
				"ah_cancel",
				CANCEL_NEXT_BTN_NAME,
				(not forceClear) and H.isCancelSpaceEligible or false
			)
		end
		return false
	end

	function AHCancelTab.SetSubTab(key)
		if key ~= "auctions" and key ~= "market" and key ~= "queue" and key ~= "history" then return false end
		H.clearHoverFreeze()
		UI.activeSubTab = key
		AHCancelTab.activeSubTab = key
		AHCancelTab.Render()
		return true
	end

	function AHCancelTab.InspectAuction(auctionID)
		H.clearHoverFreeze()
		UI.activeSubTab = "market"
		AHCancelTab.activeSubTab = "market"
		UI.marketScrollOffset = 0
		local eng = ns.AHCancelEngine
		local selected = false
		if eng and eng.SelectAuction then
			selected = eng.SelectAuction(auctionID, true) and true or false
		end
		if not (selected and AHCancelTab.IsShown()) then
			AHCancelTab.Render()
		end
		return true
	end

	local function installCancelLifecycleHooks(tabFrame)
		if not (tabFrame and tabFrame.HookScript) or tabFrame._mmCancelHooksInstalled then return end
		tabFrame._mmCancelHooksInstalled = true
		tabFrame:HookScript("OnShow", function()
			local eng = ns.AHCancelEngine
			if eng and eng.RefreshOwned then
				UI.didOnShowRefresh = true
				eng.RefreshOwned(true)
			end
			AHCancelTab.Render()
			AHCancelTab.SyncSpaceBinding()
		end)
		tabFrame:HookScript("OnHide", function()
			H.clearHoverFreeze()
			local eng = ns.AHCancelEngine
			if eng and eng.PauseScan then eng.PauseScan() end
			AHCancelTab.SyncSpaceBinding(true)
		end)
	end

	function AHCancelTab.AttachEmbedded(containerFrame)
		if not UI.initialized then H.buildUI() end
		local tabFrame = UI.tabFrame
		if not (tabFrame and containerFrame) then return tabFrame end
		installCancelLifecycleHooks(tabFrame)
		local prevParent = tabFrame.GetParent and tabFrame:GetParent() or nil
		if prevParent ~= containerFrame then
			if tabFrame.SetParent then tabFrame:SetParent(containerFrame) end
			UI.lastLayoutW = -1
			UI.lastAuctionsColKey = nil
		end
		if tabFrame.SetFrameLevel and containerFrame.GetFrameLevel then
			tabFrame:SetFrameLevel((containerFrame:GetFrameLevel() or 1) + 2)
		end
		tabFrame:ClearAllPoints()
		tabFrame:SetAllPoints(containerFrame)
		return tabFrame
	end

	function AHCancelTab.ActivateEmbedded()
		if not UI.initialized then H.buildUI() end
		if not UI.didOnShowRefresh then
			local eng = ns.AHCancelEngine
			if eng and eng.RefreshOwned then
				eng.RefreshOwned(true)
			end
		end
		UI.didOnShowRefresh = false
		AHCancelTab.Render()
		AHCancelTab.SyncSpaceBinding()
		return true
	end

	function AHCancelTab.EnsureAttached()
		if not UI.initialized then H.buildUI() end
		local ahf = _G.AuctionHouseFrame
		local ahIsFrame = H.isWidgetFrame(ahf)
		local tabFrame = UI.tabFrame
		local c = ns.AHChrome

		if H.isHostAHFull() and c and type(c.EnsureLibAHTab) == "function" then
			local lib = c.EnsureLibAHTab()
			if lib then
				local prevParent = tabFrame and tabFrame.GetParent and tabFrame:GetParent() or nil
				if UI.attachedHost ~= ahf or UI.attachedLib ~= lib or not lib:DoesIDExist(CANCEL_TAB_ID) or prevParent ~= ahf then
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
					UI.lastLayoutW = -1
					UI.lastAuctionsColKey = nil
					if not lib:DoesIDExist(CANCEL_TAB_ID) then
						lib:CreateTab(CANCEL_TAB_ID, tabFrame, CANCEL_TAB_LABEL, CANCEL_TAB_HEADER)
					end
					UI.tabBtn = (lib.GetButton and lib:GetButton(CANCEL_TAB_ID)) or _G["LibAHFrame-1.0-" .. CANCEL_TAB_ID]
					AHCancelTab.tabButton = UI.tabBtn
					installCancelLifecycleHooks(tabFrame)
				end
				if UI.tabBtn and UI.tabBtn.Show then UI.tabBtn:Show() end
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
		tabFrame:ClearAllPoints()
		tabFrame:SetPoint("TOPLEFT", ahIsFrame and ahf or _G.UIParent, "TOPLEFT", 6, -24)
		tabFrame:SetPoint("BOTTOMRIGHT", ahIsFrame and ahf or _G.UIParent, "BOTTOMRIGHT", -6, 28)
		UI.lastLayoutW = -1
		UI.lastAuctionsColKey = nil
		if not UI.tabBtn then
			local btnParent = ahIsFrame and ahf or _G.UIParent
			local b = _G.CreateFrame("Button", "LibAHFrame-1.0-" .. CANCEL_TAB_ID, btnParent)
			b:SetSize(84, 28)
			b:SetText(CANCEL_TAB_LABEL)
			b:SetScript("OnClick", function() AHCancelTab.SelectTab() end)
			UI.tabBtn = b
			AHCancelTab.tabButton = b
		end
		if UI.tabBtn and UI.tabBtn.Show then UI.tabBtn:Show() end
		installCancelLifecycleHooks(tabFrame)
		if ns.app and ns.app.ensureAuctionHouseMMTab then ns.app.ensureAuctionHouseMMTab() end
		return true
	end

	function AHCancelTab.SelectTab()
		local c = ns.AHChrome
		local mode = (c and c.GetAHTabsMode and c.GetAHTabsMode()) or "full"
		if mode == "short" and c and c.OpenHubSubView then
			return c.OpenHubSubView("cancel")
		elseif mode == "none" then
			return false
		end
		AHCancelTab.EnsureAttached()
		local ahf = _G.AuctionHouseFrame
		UI.didOnShowRefresh = false
		if H.isHostAHFull() and UI.attachedLib and UI.attachedLib.SetSelected and UI.attachedLib:DoesIDExist(CANCEL_TAB_ID) then
			UI.attachedLib:SetSelected(CANCEL_TAB_ID)
		else
			if ahf and ahf.SetDisplayMode then ahf:SetDisplayMode({}) end
			if UI.tabFrame then UI.tabFrame:Show() end
		end
		if not UI.didOnShowRefresh then
			local eng = ns.AHCancelEngine
			if eng and eng.RefreshOwned then
				eng.RefreshOwned(true)
			end
		end
		UI.didOnShowRefresh = false
		AHCancelTab.Render()
		AHCancelTab.SyncSpaceBinding()
		return true
	end

	function AHCancelTab.HideTab()
		H.clearHoverFreeze()
		local eng = ns.AHCancelEngine
		if eng and eng.PauseScan then eng.PauseScan() end
		if UI.tabFrame and UI.tabFrame:IsShown() then
			UI.tabFrame:Hide()
		end
		AHCancelTab.SyncSpaceBinding(true)
	end

	function AHCancelTab.OnAuctionHouseClosed()
		UI.activeSubTab = "auctions"
		AHCancelTab.activeSubTab = "auctions"
		UI.historyCacheKey = nil
		UI.lastHistViewSig = nil
		UI.historyCacheRows = ST.emptyTbl
		H.clearHoverFreeze()
		UI._sumSale = nil
		UI._statRaw = nil
		UI.lastMCancelSig = nil
		UI._mBtnCan = nil
		UI.lastAHdrGrp = nil
		UI.lastAHdrGrpLabel = nil
		UI.lastAHdrN = nil
		UI.searchFocused = false
		UI.leftScrollOffset = 0
		UI.auctionsScrollOffset = 0
		UI.marketScrollOffset = 0
		UI.queueScrollOffset = 0
		UI.historyScrollOffset = 0
		local eng = ns.AHCancelEngine
		if eng and eng.SetOption then
			eng.SetOption("oneClickRowCancel", false)
		end
		if UI.w and UI.w.oneClickCheck then
			UI.w.oneClickCheck:SetChecked(false)
		end
		if UI.w and UI.w.searchBox then
			UI.w.searchBox:SetText("")
			H.syncSearchChrome()
		end
		if UI.tabFrame and UI.tabFrame:IsShown() then
			UI.tabFrame:Hide()
		end
		AHCancelTab.SyncSpaceBinding(true)
		H.flushMarketUndercut()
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
		if not UI.initialized then H.buildUI() end
		local tabFrame = UI.tabFrame
		if not tabFrame then return end
		tabFrame._mmRenderDirty = false

		local eng = ns.AHCancelEngine
		local st = (eng and eng.GetState and eng.GetState()) or ST.emptyTbl
		local isLight = H.isLightTheme()
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = H.getSkinKey()
		UI.lastRenderedCurRev = curRev

		H.paintStaticChrome(isLight)
		H.layoutResponsive()
		H.syncSearchChrome()
		H.renderTopAndFooter(st, isLight, skinKey, curRev)
		H.renderLeftList(st, isLight, false)

		local W = UI.w
		H.setShownCached(W.auctionsView, UI.activeSubTab == "auctions")
		H.setShownCached(W.marketView, UI.activeSubTab == "market")
		H.setShownCached(W.queueView, UI.activeSubTab == "queue")
		H.setShownCached(W.historyView, UI.activeSubTab == "history")

		if UI.activeSubTab == "auctions" then
			H.renderAuctionsOverview(st, isLight, false)
		elseif UI.activeSubTab == "market" then
			H.renderMarketOverview(st, isLight)
		elseif UI.activeSubTab == "queue" then
			H.renderUndercutQueue(st, isLight)
		elseif UI.activeSubTab == "history" then
			H.renderHistoryView(st, isLight)
		end
	end
end)()
