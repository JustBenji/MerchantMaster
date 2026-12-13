-- Standalone Auction House "MM Buy" Tab (LibAHTab-1-0 + MM Sell Visual Parity)
local ADDON, ns = ...
if type(ns) ~= "table" then
	ADDON = ADDON or "MerchantMaster"
	ns = (type(_G.MerchantMasterNS) == "table" and _G.MerchantMasterNS) or {}
end
local app = ns.app or {}
ns.app = app

local AHBuyTab = {}
ns.AHBuyTab = AHBuyTab

;(function()
	local BUY_TAB_ID = "MerchantMaster_Buy"
	local BUY_TAB_LABEL = "MM Buy"
	local BUY_TAB_HEADER = "MerchantMaster - Buy"
	local PRIMARY_BTN_NAME = "MerchantMasterBuyPrimaryBtn"

	local SOURCE_VISIBLE_ROWS = 12
	local SOURCE_ROW_H = 22
	local LISTING_VISIBLE_ROWS = 12
	local LISTING_ROW_H = 22
	local CART_VISIBLE_ROWS = 10
	local CART_ROW_H = 24
	local HISTORY_VISIBLE_ROWS = 10
	local HISTORY_ROW_H = 22

	local QUICK_QTY_SPECS = {
		{ key = "1",         label = "1",         w = 34 },
		{ key = "5",         label = "5",         w = 34 },
		{ key = "20",        label = "20",        w = 38 },
		{ key = "stack",     label = "Stack",     w = 54 },
		{ key = "all_cheap", label = "All Cheap", w = 78 },
	}

	local SOURCE_SPECS = {
		{ key = "search",    label = "Search" },
		{ key = "cart",      label = "Cart" },
		{ key = "watchlist", label = "Watch" },
		{ key = "recent",    label = "Recent" },
	}

	local SUBTAB_SPECS = {
		{ key = "listings", label = "Live Listings", w = 114 },
		{ key = "cart",     label = "Buy Cart",      w = 104 },
		{ key = "history",  label = "History",       w = 96 },
	}

	local BUY_STATIC = {
		emptyTbl = {},
		sparkPts = {},
		sparkMeta = {},
		goldBorderL = { 0.45, 0.48, 0.54, 0.65 },
		goldBorderD = { 0.725, 0.541, 0.180, 0.82 },
		btnInactFillL = { 0.90, 0.92, 0.96, 1.0 },
		btnInactFillD = { 0.062, 0.066, 0.074, 0.92 },
		btnInactTextL = { 0.12, 0.15, 0.19, 1.0 },
		btnInactTextD = { 0.92, 0.91, 0.88, 1.0 },
		btnActFillL = { 0.00, 0.48, 0.22, 1.0 },
		btnActFillD = { 0.09, 0.36, 0.21, 0.98 },
		btnActStrokeL = { 0.00, 0.36, 0.16, 1.0 },
		btnActStrokeD = { 0.24, 0.92, 0.54, 0.95 },
		btnActText = { 1.0, 1.0, 1.0, 1.0 },
		buyFillL = { 0.04, 0.52, 0.26, 1.0 },
		buyFillD = { 0.08, 0.40, 0.22, 0.96 },
		buyStrokeL = { 0.02, 0.38, 0.18, 0.92 },
		buyStrokeD = { 0.24, 0.92, 0.54, 0.92 },
		confirmFill = { 0.46, 0.30, 0.06, 0.96 },
		confirmStroke = { 0.96, 0.78, 0.34, 0.95 },
		warnFill = { 0.54, 0.16, 0.06, 0.96 },
		warnStroke = { 0.96, 0.48, 0.20, 0.95 },
		disFillL = { 0.86, 0.88, 0.91, 0.95 },
		disFillD = { 0.12, 0.12, 0.14, 0.88 },
		disTextL = { 0.45, 0.48, 0.54, 1.0 },
		disTextD = { 0.56, 0.58, 0.62, 1.0 },
		ctaText = { 1.0, 0.98, 0.92, 1.0 },
		summaryBronzeTop = { 0.220, 0.152, 0.060, 0.54 },
		summaryBronzeBot = { 0.105, 0.072, 0.028, 0.50 },
		depthDarkBase = { 0.96, 0.78, 0.34, 1 },
		depthDarkSel = { 0.24, 0.92, 0.54, 1 },
		depthLightBase = { 0.85, 0.68, 0.26, 1 },
		depthLightSel = { 0.12, 0.68, 0.36, 1 },
		sparkUp = { 0.19, 0.82, 0.35, 1 },
		sparkDn = { 1.00, 0.38, 0.40, 1 },
		sparkFl = { 0.35, 0.78, 0.98, 1 },
		sparkUpL = { 0.000, 0.369, 0.125, 1 },
		sparkDnL = { 0.640, 0.055, 0.080, 1 },
		sparkFlL = { 0.000, 0.302, 0.660, 1 },
	}

	local U = {
		initialized = false,
		attachedHost = nil,
		attachedLib = nil,
		tabFrame = nil,
		tabBtn = nil,
		activeSubTab = "listings",
		sourceScroll = 0,
		listingScroll = 0,
		cartScroll = 0,
		historyScroll = 0,
		lastChromeKey = nil,
		lastTopBarW = -1,
		lastListingLayoutKey = nil,
		lastHistoryKey = nil,
		historyRows = {},
		spaceBound = false,
		spacePending = false,
		suppressQtyCommit = false,
	}

	local function chrome()
		return ns.AHChrome
	end

	local function engine()
		return ns.AHBuyEngine
	end

	local function getPal()
		local ch = chrome()
		if ch and type(ch.GetPal) == "function" then return ch.GetPal() end
		return (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or BUY_STATIC.emptyTbl
	end

	local function isLightTheme()
		local ch = chrome()
		if ch and type(ch.IsLightTheme) == "function" then return ch.IsLightTheme() end
		return ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() == "light" and true or false
	end

	local function palHex(key, fb)
		local ch = chrome()
		if ch and type(ch.PalHex) == "function" then return ch.PalHex(key, fb) end
		local p = getPal()
		return "|cff" .. tostring((p and p[key]) or fb or "ffffff")
	end

	local function fmtMoney(copper, overrideHex, signed)
		local ch = chrome()
		if ch and type(ch.FormatCoinMoney) == "function" then
			return ch.FormatCoinMoney(copper, overrideHex, signed)
		end
		if copper == nil then return palHex("hexMuted", "98989d") .. "-|r" end
		return tostring(math.floor(tonumber(copper) or 0)) .. "c"
	end

	local function applyFont(fs, size, weight)
		local ch = chrome()
		if ch and type(ch.ApplySafeFont) == "function" then
			ch.ApplySafeFont(fs, size, weight)
		elseif ns.Theme and ns.Theme.ApplyFont then
			ns.Theme.ApplyFont(fs, size, weight)
		end
	end

	local function getQualityRGB(q)
		local ch = chrome()
		if ch and type(ch.GetQualityRGB) == "function" then return ch.GetQualityRGB(q) end
		return 1, 1, 1
	end

	local function resolveIcon(itemID, spellID)
		local ch = chrome()
		if ch and type(ch.ResolveIconTex) == "function" then return ch.ResolveIconTex(itemID, spellID) end
		return ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark"
	end

	local function getGoblinAsset(name)
		if ns.Theme and type(ns.Theme.GetSkinAsset) == "function" then
			return ns.Theme.GetSkinAsset("goblin", name)
		end
		return "Interface\\AddOns\\MerchantMaster\\Assets\\skins\\goblin\\" .. tostring(name)
	end

	local function decorateWell(frame, kind, cornerSize)
		local ch = chrome()
		if ch and type(ch.DecorateObsidianWell) == "function" then
			ch.DecorateObsidianWell(frame, kind, cornerSize)
		end
	end

	local function paintWell(frame, isLight, outerStroke, rimAlpha)
		local ch = chrome()
		if ch and type(ch.PaintObsidianWell) == "function" then
			ch.PaintObsidianWell(frame, isLight, outerStroke, rimAlpha)
		end
	end

	local function applyVGrad(tex, topCol, botCol)
		local ch = chrome()
		if ch and type(ch.ApplyVerticalGradient) == "function" then
			ch.ApplyVerticalGradient(tex, topCol, botCol)
		elseif tex and tex.SetColorTexture and topCol and botCol then
			tex:SetColorTexture(
				(topCol[1] + botCol[1]) * 0.5,
				(topCol[2] + botCol[2]) * 0.5,
				(topCol[3] + botCol[3]) * 0.5,
				((topCol[4] or 1) + (botCol[4] or 1)) * 0.5
			)
		end
	end

	local function makeNine(frame, kind, fill, stroke, opts)
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			return ns.Theme.NineApple(frame, kind, fill, stroke, opts)
		end
		local stub = {}
		function stub:SetFill() end
		function stub:SetStroke() end
		function stub:SetShown() end
		function stub:SetAlpha() end
		return stub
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

	local function makeScrollbar(parent, onStep, onSetOffset, rowH)
		if ns.Theme and type(ns.Theme.CreateLightScrollbar) == "function" then
			return ns.Theme.CreateLightScrollbar(parent, onStep, onSetOffset, {
				width = 6,
				thumbWidth = 4,
				rightOffset = 0,
				padY = 2,
				rowH = rowH or 22,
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

	local function hideBuyTooltip()
		local tt = _G.GameTooltip
		if tt and type(tt.Hide) == "function" then tt:Hide() end
	end

	local function attachHoverTex(row)
		if not (row and row.CreateTexture) then return nil end
		local tex = row:CreateTexture(nil, "BACKGROUND", nil, 2)
		tex:SetAllPoints(row)
		tex:SetColorTexture(1, 1, 1, 0.08)
		tex:Hide()
		row.hoverTex = tex
		return tex
	end

	local function setRowHover(row, on)
		if not (row and row.hoverTex) then return end
		if on then
			if isLightTheme() then
				row.hoverTex:SetColorTexture(0.08, 0.24, 0.52, 0.09)
			else
				row.hoverTex:SetColorTexture(1.0, 0.88, 0.55, 0.09)
			end
			row.hoverTex:Show()
		else
			row.hoverTex:Hide()
		end
	end

	local function showItemTooltip(owner, link, itemID, fallbackTitle)
		local tt = _G.GameTooltip
		if not (tt and owner) then return false end
		tt:SetOwner(owner, "ANCHOR_RIGHT")
		local shown = false
		if type(link) == "string" and link ~= "" and type(tt.SetHyperlink) == "function" then
			local ok = pcall(tt.SetHyperlink, tt, link)
			if ok then shown = true end
		end
		if (not shown) and type(itemID) == "number" and itemID > 0 and type(tt.SetItemByID) == "function" then
			local ok = pcall(tt.SetItemByID, tt, itemID)
			if ok then shown = true end
		end
		if (not shown) and type(fallbackTitle) == "string" and fallbackTitle ~= "" then
			tt:SetText(fallbackTitle, 1.0, 0.85, 0.35)
			shown = true
		end
		if shown then
			if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
			tt:Show()
		end
		return shown
	end

	local function isWidgetFrame(f)
		if f == nil then return false end
		return ((f.IsObjectType and f:IsObjectType("Frame")) or (f.GetObjectType and f:GetObjectType() == "Frame")) and true or false
	end

	local function isHostAHFull()
		local ahf = _G.AuctionHouseFrame
		return ahf ~= nil and type(ahf) == "table" and ahf.Tabs ~= nil and #ahf.Tabs > 0 and ahf.SetDisplayMode ~= nil
	end

	local function isAHOpenSafe()
		local ahf = _G.AuctionHouseFrame
		if ahf and ahf.IsShown and ahf:IsShown() then return true end
		return false
	end

	local function setShownCached(w, show)
		local ch = chrome()
		if ch and type(ch.SetShownCached) == "function" then
			ch.SetShownCached(w, show)
			return
		end
		if not w then return end
		if show then w:Show() else w:Hide() end
	end

	local function setTextCached(fs, txt)
		local ch = chrome()
		if ch and type(ch.SetFontTextCached) == "function" then
			ch.SetFontTextCached(fs, txt)
			return
		end
		if fs and fs._mmCachedText ~= txt then
			fs._mmCachedText = txt
			fs:SetText(txt)
		end
	end

	local function setBtnTextCached(btn, txt)
		local ch = chrome()
		if ch and type(ch.SetButtonTextCached) == "function" then
			ch.SetButtonTextCached(btn, txt)
			return
		end
		if btn and btn._mmCachedText ~= txt then
			btn._mmCachedText = txt
			btn:SetText(txt)
		end
	end

	local function setBtnEnabledCached(btn, en)
		local ch = chrome()
		if ch and type(ch.SetButtonEnabledCached) == "function" then
			ch.SetButtonEnabledCached(btn, en)
			return
		end
		local b = (en == true)
		if btn and btn._mmCachedEnabled ~= b then
			btn._mmCachedEnabled = b
			btn:SetEnabled(b)
		end
	end

	local function paintBtnCached(btn, sig, fill, stroke, textCol, opt4, opt5)
		local ch = chrome()
		if ch and type(ch.PaintButtonCached) == "function" then
			ch.PaintButtonCached(btn, sig, fill, stroke, textCol, opt4, opt5)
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
		local ch = chrome()
		if ch and type(ch.SyncButtonStateAndPaint) == "function" then
			ch.SyncButtonStateAndPaint(btn, en, sig, fill, stroke, textCol, opt4, opt5)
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
		local cache = U.qualHexCache
		if not cache or U.qualHexLight ~= isLight or U.qualHexSkin ~= sk then
			cache = cache or {}
			for k in pairs(cache) do cache[k] = nil end
			U.qualHexCache = cache
			U.qualHexLight = isLight
			U.qualHexSkin = sk
		end
		local qi = q or 1
		local hex = cache[qi]
		if not hex then
			local r, g, b = getQualityRGB(qi)
			hex = string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
			cache[qi] = hex
		end
		return hex
	end

	local function getVisibleRows(area, rowH, maxRows)
		local h = (area and area.GetHeight and area:GetHeight()) or 0
		if h >= (rowH * 3) then
			return math.max(3, math.min(maxRows, math.floor(h / rowH)))
		end
		return maxRows
	end

	local function clearInputFocus()
		U.suppressQtyCommit = true
		if AHBuyTab.searchBox and AHBuyTab.searchBox.ClearFocus then AHBuyTab.searchBox:ClearFocus() end
		if AHBuyTab.qtyBox and AHBuyTab.qtyBox.ClearFocus then AHBuyTab.qtyBox:ClearFocus() end
		U.suppressQtyCommit = false
	end

	-----------------------------------------------------------------------------------------------
	-- SPACE Binding Coordinator Integration
	-----------------------------------------------------------------------------------------------
	function AHBuyTab.IsShown()
		if not U.tabFrame then return false end
		if type(U.tabFrame.IsVisible) == "function" then
			return U.tabFrame:IsVisible() and true or false
		end
		return U.tabFrame:IsShown() and true or false
	end

	function AHBuyTab.IsSpacePendingSync()
		local ch = chrome()
		if ch and type(ch.IsSpacePendingSync) == "function" then
			return ch.IsSpacePendingSync()
		end
		return U.spacePending
	end

	local function isBuySpaceEligible()
		if not (isAHOpenSafe() and AHBuyTab.IsShown()) then return false end
		local eng = engine()
		if not (eng and type(eng.GetPrimaryAction) == "function") then return false end
		local pa = eng.GetPrimaryAction()
		return (pa ~= nil and pa.enabled == true and pa.style ~= "warning")
	end

	function AHBuyTab.SyncSpaceBinding(forceClear)
		local ch = chrome()
		if ch and type(ch.SyncSpaceBinding) == "function" then
			U.spaceBound = ch.SyncSpaceBinding(
				"ah_buy",
				PRIMARY_BTN_NAME,
				(not forceClear) and isBuySpaceEligible or false
			) and true or false
			U.spacePending = ch.IsSpacePendingSync and ch.IsSpacePendingSync() or false
			return U.spaceBound
		end
		return false
	end

	-----------------------------------------------------------------------------------------------
	-- Forward Declarations for Sub-Renderers
	-----------------------------------------------------------------------------------------------
	local layoutTopBar
	local paintStaticChrome
	local renderSourceList
	local renderListingsList
	local renderCartList
	local renderHistoryList
	local renderSparkline

	-----------------------------------------------------------------------------------------------
	-- Build UI (Pre-Allocated Pooled Widgets, Zero Runtime Allocations on Redraw)
	-----------------------------------------------------------------------------------------------
	local function buildTopBar(tabFrame)
		local topBar = _G.CreateFrame("Frame", nil, tabFrame)
		topBar:SetHeight(176)
		topBar:SetPoint("TOPLEFT", tabFrame, "TOPLEFT", 10, -10)
		topBar:SetPoint("TOPRIGHT", tabFrame, "TOPRIGHT", -10, -10)
		topBar.plate = makeNine(topBar, "glass_r10",
			{ 0.020, 0.018, 0.016, 0.22 },
			{ 0.725, 0.541, 0.180, 0.72 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		local topAccent = topBar:CreateTexture(nil, "ARTWORK", nil, 2)
		topAccent:SetPoint("TOPLEFT", topBar, "TOPLEFT", 2, -1)
		topAccent:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -2, -1)
		topAccent:SetHeight(2)
		AHBuyTab.topBarTopAccent = topAccent
		AHBuyTab.topBar = topBar

		if topBar.HookScript then
			topBar:HookScript("OnSizeChanged", function()
				U.lastTopBarW = -1
				layoutTopBar()
			end)
		elseif topBar.SetScript then
			topBar:SetScript("OnSizeChanged", function()
				U.lastTopBarW = -1
				layoutTopBar()
			end)
		end

		local div1 = topBar:CreateTexture(nil, "ARTWORK")
		div1:SetWidth(1)
		div1:SetPoint("TOP", topBar, "TOPLEFT", 306, -12)
		div1:SetPoint("BOTTOM", topBar, "BOTTOMLEFT", 306, 12)
		AHBuyTab.topDiv1 = div1

		local div2 = topBar:CreateTexture(nil, "ARTWORK")
		div2:SetWidth(1)
		div2:SetPoint("TOP", topBar, "TOPLEFT", 705, -12)
		div2:SetPoint("BOTTOM", topBar, "BOTTOMLEFT", 705, 12)
		AHBuyTab.topDiv2 = div2

		-- Zone 1 (282px): 56x56 socket, colored name, % of Market badge, bag+alt stock, Vendor Cheaper pill, Open in MM Sell
		local zone1 = _G.CreateFrame("Frame", nil, topBar)
		zone1:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -10)
		zone1:SetPoint("BOTTOMLEFT", topBar, "BOTTOMLEFT", 12, 10)
		zone1:SetWidth(282)
		zone1.plate = makeNine(zone1, "glass_r8",
			{ 0.045, 0.045, 0.048, 0.94 },
			{ 0.725, 0.541, 0.180, 0.88 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		decorateWell(zone1, "glass_r8", 8)
		AHBuyTab.buyZone1 = zone1

		local eyebrow = zone1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		eyebrow:SetPoint("TOPLEFT", zone1, "TOPLEFT", 8, -6)
		eyebrow:SetHeight(14)
		eyebrow:SetJustifyH("LEFT")
		eyebrow:SetWordWrap(false)
		applyFont(eyebrow, 9, "semibold")
		eyebrow:SetText("SELECTED ITEM")
		AHBuyTab.zone1EyebrowFs = eyebrow

		local mktPctPill = _G.CreateFrame("Frame", nil, zone1)
		mktPctPill:SetSize(74, 16)
		mktPctPill:SetPoint("TOPRIGHT", zone1, "TOPRIGHT", -8, -5)
		eyebrow:SetPoint("RIGHT", mktPctPill, "LEFT", -6, 0)
		mktPctPill.plate = makeNine(mktPctPill, "pill",
			{ 0.06, 0.18, 0.24, 0.90 },
			{ 0.34, 0.83, 0.91, 0.72 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		local mktPctFs = mktPctPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		mktPctFs:SetAllPoints(mktPctPill)
		mktPctFs:SetJustifyH("CENTER")
		mktPctFs:SetWordWrap(false)
		applyFont(mktPctFs, 8.5, "semibold")
		mktPctPill:Hide()
		AHBuyTab.mktPctPill = mktPctPill
		AHBuyTab.mktPctFs = mktPctFs

		local iconBtn = _G.CreateFrame("Button", nil, zone1)
		iconBtn:SetSize(56, 56)
		iconBtn:SetPoint("TOPLEFT", zone1, "TOPLEFT", 8, -24)
		iconBtn.plate = makeNine(iconBtn, "glass_r8",
			{ 0.045, 0.045, 0.048, 0.98 },
			{ 0.725, 0.541, 0.180, 0.90 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		local tex = iconBtn:CreateTexture(nil, "ARTWORK", nil, 0)
		tex:SetPoint("TOPLEFT", iconBtn, "TOPLEFT", 5, -5)
		tex:SetPoint("BOTTOMRIGHT", iconBtn, "BOTTOMRIGHT", -5, 5)
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		tex:SetTexture(resolveIcon(nil))
		iconBtn.tex = tex
		local qualRing = makeNine(iconBtn, "glass_r8", false,
			{ 1.0, 1.0, 1.0, 0.0 },
			{ layer = "ARTWORK", strokeLayer = "ARTWORK", sub = 1, inset = 5, cornerSize = 3, noSpecular = true })
		qualRing:SetShown(false)
		iconBtn.qualRing = qualRing
		local socketTex = iconBtn:CreateTexture(nil, "ARTWORK", nil, 3)
		socketTex:SetAllPoints(iconBtn)
		socketTex:SetTexture(getGoblinAsset("socket"))
		iconBtn.socketTex = socketTex
		attachHoverTex(iconBtn)
		iconBtn:SetScript("OnEnter", function(self)
			setRowHover(self, true)
			local eng = engine()
			local st = eng and eng.GetState and eng.GetState()
			local sel = st and st.selectedItem
			if sel then
				showItemTooltip(self, sel.itemLink, tonumber(sel.itemID), sel.name)
			end
		end)
		iconBtn:SetScript("OnLeave", function(self)
			setRowHover(self, false)
			hideBuyTooltip()
		end)
		AHBuyTab.iconBtn = iconBtn

		local nameFs = zone1:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		nameFs:SetPoint("TOPLEFT", zone1, "TOPLEFT", 72, -24)
		nameFs:SetWidth(202)
		nameFs:SetHeight(36)
		nameFs:SetJustifyH("LEFT")
		nameFs:SetJustifyV("TOP")
		nameFs:SetWordWrap(true)
		applyFont(nameFs, 12.5, "semibold")
		AHBuyTab.itemNameFs = nameFs

		local vendorPill = _G.CreateFrame("Frame", nil, zone1)
		vendorPill:SetSize(112, 18)
		vendorPill:SetPoint("TOPLEFT", zone1, "TOPLEFT", 72, -62)
		vendorPill.plate = makeNine(vendorPill, "pill",
			{ 0.34, 0.08, 0.06, 0.95 },
			{ 0.96, 0.36, 0.24, 0.92 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		local vendorPillFs = vendorPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		vendorPillFs:SetAllPoints(vendorPill)
		vendorPillFs:SetJustifyH("CENTER")
		vendorPillFs:SetWordWrap(false)
		applyFont(vendorPillFs, 9, "bold")
		vendorPillFs:SetText("|cffffd60aVendor Cheaper!|r")
		vendorPill:Hide()
		if vendorPill.EnableMouse then vendorPill:EnableMouse(true) end
		vendorPill:SetScript("OnEnter", function(self)
			local tt = _G.GameTooltip
			local eng = engine()
			local st = eng and eng.GetState and eng.GetState()
			local va = st and st.vendorAlert
			if not tt then return end
			tt:SetOwner(self, "ANCHOR_TOP")
			tt:AddLine("Vendor Cheaper Than AH", 1.0, 0.84, 0.25)
			if type(va) == "table" then
				if tonumber(va.vendorUnit) and tonumber(va.vendorUnit) > 0 then
					tt:AddDoubleLine("Vendor Price", fmtMoney(va.vendorUnit), 0.78, 0.82, 0.88, 0.25, 0.90, 0.45)
				end
				if tonumber(va.ahUnit) and tonumber(va.ahUnit) > 0 then
					tt:AddDoubleLine("AH Price", fmtMoney(va.ahUnit), 0.78, 0.82, 0.88, 1.0, 0.45, 0.35)
				end
			else
				tt:AddLine("This item can be purchased cheaper from a vendor.", 0.88, 0.90, 0.94, true)
			end
			if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
			tt:Show()
		end)
		vendorPill:SetScript("OnLeave", hideBuyTooltip)
		AHBuyTab.vendorPill = vendorPill
		AHBuyTab.vendorPillFs = vendorPillFs

		local stockFs = zone1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		stockFs:SetPoint("TOPLEFT", zone1, "TOPLEFT", 8, -88)
		stockFs:SetWidth(266)
		stockFs:SetHeight(16)
		stockFs:SetJustifyH("LEFT")
		stockFs:SetWordWrap(false)
		applyFont(stockFs, 9.5, "regular")
		AHBuyTab.stockFs = stockFs

		local stockHit = _G.CreateFrame("Frame", nil, zone1)
		stockHit:SetAllPoints(stockFs)
		if stockHit.EnableMouse then stockHit:EnableMouse(true) end
		stockHit:SetScript("OnEnter", function(self)
			local tt = _G.GameTooltip
			local eng = engine()
			local st = eng and eng.GetState and eng.GetState()
			local sel = st and st.selectedItem
			local stk = st and st.stock
			if not (tt and sel and type(stk) == "table") then return end
			tt:SetOwner(self, "ANCHOR_TOP")
			tt:AddLine("Cross-Alt Stock Breakdown", 1.0, 0.85, 0.35)
			tt:AddDoubleLine("Bags", tostring(tonumber(stk.bags) or 0), 0.78, 0.82, 0.88, 0.96, 0.97, 0.99)
			tt:AddDoubleLine("Bank", tostring(tonumber(stk.bank) or 0), 0.78, 0.82, 0.88, 0.96, 0.97, 0.99)
			tt:AddDoubleLine("Mail", tostring(tonumber(stk.mail) or 0), 0.78, 0.82, 0.88, 0.96, 0.97, 0.99)
			tt:AddDoubleLine("Alts", tostring(tonumber(stk.altsTotal) or 0), 0.78, 0.82, 0.88, 0.96, 0.97, 0.99)
			tt:AddDoubleLine("Total Owned", tostring(tonumber(stk.total) or 0), 1.0, 0.85, 0.35, 1.0, 0.95, 0.70)
			if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
			tt:Show()
		end)
		stockHit:SetScript("OnLeave", hideBuyTooltip)
		AHBuyTab.stockHit = stockHit

		local openSellBtn = makeFramedBtn(zone1, 118, 22, "Open in MM Sell", 9.5)
		openSellBtn:SetPoint("BOTTOMLEFT", zone1, "BOTTOMLEFT", 8, 8)
		if openSellBtn.SetMotionScriptsWhileDisabled then openSellBtn:SetMotionScriptsWhileDisabled(true) end
		openSellBtn:SetScript("OnClick", function(self)
			if self.IsEnabled and not self:IsEnabled() then return end
			clearInputFocus()
			local eng = engine()
			local st = eng and eng.GetState and eng.GetState()
			local sel = st and st.selectedItem
			local addedOk = true
			if sel and sel.itemID and ns.MarketScan and ns.MarketScan.OrderFlow and ns.MarketScan.OrderFlow.AddBagItemToSell then
				local okCall, res = pcall(ns.MarketScan.OrderFlow.AddBagItemToSell, sel.itemID, nil, {
					channel = "ah",
					itemLink = sel.itemLink,
					name = sel.name,
					quality = sel.quality,
					useDefaultQty = true,
					requireInBags = true,
				})
				if (not okCall) or res == false then
					addedOk = false
				end
			end
			if addedOk and ns.AHSellTab and type(ns.AHSellTab.SelectTab) == "function" then
				ns.AHSellTab.SelectTab()
			end
		end)
		openSellBtn:SetScript("OnEnter", function(self)
			local tt = _G.GameTooltip
			if not tt then return end
			local reason = self._disabledReason
			if reason and reason ~= "" then
				tt:SetOwner(self, "ANCHOR_TOP")
				tt:AddLine("Open in MM Sell", 1.0, 0.85, 0.35)
				tt:AddLine(reason, 0.95, 0.45, 0.40, true)
				if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
				tt:Show()
			end
		end)
		openSellBtn:SetScript("OnLeave", hideBuyTooltip)
		AHBuyTab.openSellBtn = openSellBtn

		local metaFs = zone1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		metaFs:SetPoint("LEFT", openSellBtn, "RIGHT", 6, 0)
		metaFs:SetPoint("RIGHT", zone1, "RIGHT", -8, 0)
		metaFs:SetJustifyH("RIGHT")
		metaFs:SetWordWrap(false)
		applyFont(metaFs, 9, "semibold")
		AHBuyTab.itemMetaFs = metaFs

		-- Zone 2 (Center Flex): Search EditBox + Search btn | Qty EditBox | Quick-Qty Pills | Intel Strip | Primary Action Row
		local form = _G.CreateFrame("Frame", nil, topBar)
		form:SetPoint("TOPLEFT", topBar, "TOPLEFT", 318, -10)
		form:SetSize(375, 156)
		AHBuyTab.buyForm = form

		local searchRow = _G.CreateFrame("Frame", nil, form)
		searchRow:SetHeight(26)
		searchRow:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -2)
		searchRow:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -2)
		AHBuyTab.searchRow = searchRow

		local searchBtn = makeFramedBtn(searchRow, 74, 24, "Search", 10)
		searchBtn:SetPoint("RIGHT", searchRow, "RIGHT", 0, 0)
		AHBuyTab.searchBtn = searchBtn

		local searchBox = _G.CreateFrame("EditBox", "MerchantMasterBuySearchBox", searchRow)
		searchBox:SetHeight(24)
		searchBox:SetPoint("LEFT", searchRow, "LEFT", 0, 0)
		searchBox:SetPoint("RIGHT", searchBtn, "LEFT", -6, 0)
		if searchBox.SetAutoFocus then searchBox:SetAutoFocus(false) end
		if searchBox.SetTextInsets then searchBox:SetTextInsets(6, 6, 0, 0) end
		if searchBox.SetJustifyH then searchBox:SetJustifyH("LEFT") end
		applyFont(searchBox, 10.5, "regular")
		searchBox.plate = makeNine(searchBox, "glass_r8",
			{ 0.042, 0.042, 0.046, 0.95 },
			{ 0.541, 0.451, 0.251, 0.82 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		if searchBox.SetTextColor then searchBox:SetTextColor(1, 1, 1, 1) end
		AHBuyTab.searchBox = searchBox

		local function triggerSearchFromBox()
			local txt = searchBox:GetText() or ""
			if searchBox.ClearFocus then searchBox:ClearFocus() end
			local eng = engine()
			if eng and eng.SearchBrowse then
				eng.SearchBrowse(txt)
			end
		end
		searchBtn:SetScript("OnClick", triggerSearchFromBox)
		if searchBox.SetScript then
			searchBox:SetScript("OnEnterPressed", triggerSearchFromBox)
			searchBox:SetScript("OnEscapePressed", function(self) if self.ClearFocus then self:ClearFocus() end end)
		end
		if chrome() and type(chrome().HookEditBoxForSpace) == "function" then
			chrome().HookEditBoxForSpace(searchBox, AHBuyTab.SyncSpaceBinding)
		end

		-- Row 2: Quantity EditBox + buyable cap
		local qtyRow = _G.CreateFrame("Frame", nil, form)
		qtyRow:SetHeight(24)
		qtyRow:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -34)
		qtyRow:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -34)
		AHBuyTab.qtyRow = qtyRow

		local qtyLbl = qtyRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qtyLbl:SetPoint("LEFT", qtyRow, "LEFT", 0, 0)
		qtyLbl:SetWidth(64)
		qtyLbl:SetJustifyH("LEFT")
		qtyLbl:SetWordWrap(false)
		applyFont(qtyLbl, 10.5, "semibold")
		qtyLbl:SetText("Quantity")
		AHBuyTab.qtyLbl = qtyLbl

		local qtyBox = _G.CreateFrame("EditBox", "MerchantMasterBuyQtyBox", qtyRow)
		qtyBox:SetSize(74, 24)
		qtyBox:SetPoint("LEFT", qtyLbl, "RIGHT", 6, 0)
		if qtyBox.SetAutoFocus then qtyBox:SetAutoFocus(false) end
		if qtyBox.SetNumeric then qtyBox:SetNumeric(true) end
		if qtyBox.SetMaxLetters then qtyBox:SetMaxLetters(6) end
		if qtyBox.SetJustifyH then qtyBox:SetJustifyH("RIGHT") end
		if qtyBox.SetTextInsets then qtyBox:SetTextInsets(5, 5, 0, 0) end
		applyFont(qtyBox, 11, "semibold")
		qtyBox.plate = makeNine(qtyBox, "glass_r8",
			{ 0.042, 0.042, 0.046, 0.95 },
			{ 0.541, 0.451, 0.251, 0.82 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		if qtyBox.SetTextColor then qtyBox:SetTextColor(1, 1, 1, 1) end
		AHBuyTab.qtyBox = qtyBox

		local function syncQtyBoxText()
			local eng = engine()
			local st = eng and eng.GetState and eng.GetState()
			if st and qtyBox and qtyBox.SetText then
				local want = tostring(st.selectedQty or 0)
				if (qtyBox:GetText() or "") ~= want then
					U.suppressQtyCommit = true
					qtyBox:SetText(want)
					U.suppressQtyCommit = false
				end
			end
		end
		local function commitQtyBox()
			if U.suppressQtyCommit then return end
			local eng = engine()
			if not (eng and eng.SetQuantity) then return end
			local raw = tonumber(qtyBox:GetText() or "0")
			if raw ~= nil then
				eng.SetQuantity(math.max(0, math.floor(raw)))
			end
		end
		if qtyBox.SetScript then
			qtyBox:SetScript("OnEnterPressed", function(self)
				commitQtyBox()
				syncQtyBoxText()
				if self.ClearFocus then self:ClearFocus() end
			end)
			qtyBox:SetScript("OnEscapePressed", function(self)
				syncQtyBoxText()
				if self.ClearFocus then self:ClearFocus() end
			end)
			qtyBox:SetScript("OnEditFocusLost", function()
				commitQtyBox()
				syncQtyBoxText()
			end)
			qtyBox:SetScript("OnTextChanged", function(_, isUser)
				if isUser then commitQtyBox() end
			end)
		end
		if chrome() and type(chrome().HookEditBoxForSpace) == "function" then
			chrome().HookEditBoxForSpace(qtyBox, AHBuyTab.SyncSpaceBinding)
		end

		local maxQtyFs = qtyRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		maxQtyFs:SetPoint("LEFT", qtyBox, "RIGHT", 10, 0)
		maxQtyFs:SetPoint("RIGHT", qtyRow, "RIGHT", 0, 0)
		maxQtyFs:SetJustifyH("LEFT")
		maxQtyFs:SetWordWrap(false)
		applyFont(maxQtyFs, 9.5, "regular")
		AHBuyTab.maxQtyFs = maxQtyFs

		-- Row 3: Quick-qty pills (1, 5, 20, Stack, All Cheap)
		local pillRow = _G.CreateFrame("Frame", nil, form)
		pillRow:SetHeight(24)
		pillRow:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -64)
		pillRow:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -64)
		AHBuyTab.quickQtyRow = pillRow

		local quickBtns = {}
		for i = 1, #QUICK_QTY_SPECS do
			local spec = QUICK_QTY_SPECS[i]
			local qb = makeFramedBtn(pillRow, spec.w, 22, spec.label, 9.5)
			qb._preset = spec.key
			if i == 1 then
				qb:SetPoint("LEFT", pillRow, "LEFT", 0, 0)
			else
				qb:SetPoint("LEFT", quickBtns[i - 1], "RIGHT", 5, 0)
			end
			qb:SetScript("OnClick", function()
				clearInputFocus()
				local eng = engine()
				if eng and eng.SetQuickQuantity then
					eng.SetQuickQuantity(spec.key)
				end
			end)
			quickBtns[i] = qb
		end
		AHBuyTab.quickQtyBtns = quickBtns

		-- Row 4: Market velocity & listing strip
		local intelFs = form:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		intelFs:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -94)
		intelFs:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -94)
		intelFs:SetHeight(18)
		intelFs:SetJustifyH("LEFT")
		intelFs:SetWordWrap(false)
		applyFont(intelFs, 9.5, "regular")
		AHBuyTab.intelFs = intelFs

		-- Row 5: Primary Buy / Confirm Buy [Space] + Refresh + context-only Cancel
		local primaryBtn = makeFramedBtn(topBar, 174, 30, "Buy", 11, { name = PRIMARY_BTN_NAME })
		primaryBtn:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 0, 2)
		if primaryBtn.SetMotionScriptsWhileDisabled then primaryBtn:SetMotionScriptsWhileDisabled(true) end
		primaryBtn:SetScript("OnClick", function()
			clearInputFocus()
			local eng = engine()
			if eng and eng.ExecutePrimaryAction then
				eng.ExecutePrimaryAction()
			end
		end)
		primaryBtn:SetScript("OnEnter", function(self)
			local tt = _G.GameTooltip
			local reason = self._disabledReason
			if not (tt and reason and reason ~= "") then return end
			tt:SetOwner(self, "ANCHOR_TOP")
			tt:AddLine(tostring(self:GetText() or "Buy"), 1.0, 0.85, 0.35)
			tt:AddLine(reason, 0.95, 0.45, 0.40, true)
			if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
			tt:Show()
		end)
		primaryBtn:SetScript("OnLeave", hideBuyTooltip)
		AHBuyTab.primaryBtn = primaryBtn

		local refreshBtn = makeFramedBtn(topBar, 92, 30, "Refresh", 10)
		refreshBtn:SetPoint("LEFT", primaryBtn, "RIGHT", 8, 0)
		refreshBtn:SetScript("OnClick", function()
			clearInputFocus()
			local eng = engine()
			if eng and eng.RefreshSelected then
				eng.RefreshSelected()
			end
		end)
		AHBuyTab.refreshBtn = refreshBtn

		local cancelBtn = makeFramedBtn(topBar, 82, 30, "Cancel", 10)
		cancelBtn:SetPoint("LEFT", refreshBtn, "RIGHT", 8, 0)
		cancelBtn:SetScript("OnClick", function()
			clearInputFocus()
			local eng = engine()
			if eng and eng.CancelPending then
				eng.CancelPending("user_cancel")
			end
		end)
		cancelBtn:Hide()
		AHBuyTab.cancelBtn = cancelBtn

		-- Zone 3 (319px responsive): Compact 7d Sparkline Header + Summary Card (Unit Price, Total Cost, vs Market %, Your Gold)
		local zone3 = _G.CreateFrame("Frame", nil, topBar)
		zone3:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -12, -10)
		zone3:SetPoint("BOTTOMRIGHT", topBar, "BOTTOMRIGHT", -12, 10)
		zone3:SetWidth(319)
		AHBuyTab.buyZone3 = zone3

		local sparkCard = _G.CreateFrame("Frame", nil, zone3)
		sparkCard:SetPoint("TOPLEFT", zone3, "TOPLEFT", 0, 0)
		sparkCard:SetPoint("TOPRIGHT", zone3, "TOPRIGHT", 0, 0)
		sparkCard:SetHeight(42)
		sparkCard.plate = makeNine(sparkCard, "glass_r8",
			{ 0.045, 0.045, 0.048, 0.94 },
			{ 0.541, 0.451, 0.251, 0.74 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		decorateWell(sparkCard, "glass_r8", 6)
		AHBuyTab.sparkCard = sparkCard

		local sparkLbl = sparkCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sparkLbl:SetPoint("TOPLEFT", sparkCard, "TOPLEFT", 8, -4)
		sparkLbl:SetHeight(14)
		sparkLbl:SetJustifyH("LEFT")
		sparkLbl:SetWordWrap(false)
		applyFont(sparkLbl, 9, "semibold")
		sparkLbl:SetText("7d Trend")
		AHBuyTab.sparkLbl = sparkLbl

		local sparkTrendFs = sparkCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sparkTrendFs:SetPoint("BOTTOMLEFT", sparkCard, "BOTTOMLEFT", 8, 5)
		sparkTrendFs:SetHeight(14)
		sparkTrendFs:SetJustifyH("LEFT")
		sparkTrendFs:SetWordWrap(false)
		applyFont(sparkTrendFs, 9.5, "semibold")
		AHBuyTab.sparkTrendFs = sparkTrendFs

		local sparkHost = _G.CreateFrame("Frame", nil, sparkCard)
		sparkHost:SetSize(136, 28)
		sparkHost:SetPoint("RIGHT", sparkCard, "RIGHT", -8, 0)
		sparkLbl:SetPoint("RIGHT", sparkHost, "LEFT", -6, 0)
		sparkTrendFs:SetPoint("RIGHT", sparkHost, "LEFT", -6, 0)
		sparkHost.baseline = sparkHost:CreateTexture(nil, "BACKGROUND", nil, 0)
		sparkHost.baseline:SetPoint("BOTTOMLEFT", sparkHost, "BOTTOMLEFT", 0, 0)
		sparkHost.baseline:SetPoint("BOTTOMRIGHT", sparkHost, "BOTTOMRIGHT", 0, 0)
		sparkHost.baseline:SetHeight(1)
		sparkHost.baseline:SetColorTexture(1, 1, 1, 0.20)
		sparkHost.bars = {}
		for bi = 1, 16 do
			local bar = sparkHost:CreateTexture(nil, "ARTWORK", nil, 1)
			bar:SetSize(6, 4)
			bar:Hide()
			sparkHost.bars[bi] = bar
		end
		sparkHost._pointCount = 0
		if sparkHost.EnableMouse then sparkHost:EnableMouse(true) end
		if sparkHost.SetScript then
			sparkHost:SetScript("OnEnter", function(self)
				local tt = _G.GameTooltip
				local cnt = tonumber(self._pointCount) or 0
				local meta = self._pointMeta
				if not (tt and cnt >= 2 and type(meta) == "table") then return end
				tt:SetOwner(self, "ANCHOR_TOP")
				tt:AddLine(tostring(self._tipTitle or "7d Price Trend"), 1.0, 0.85, 0.35)
				if self._tipSummary and self._tipSummary ~= "" then
					tt:AddLine(self._tipSummary, 0.90, 0.92, 0.95)
				end
				if self._minP and self._maxP then
					tt:AddDoubleLine("Range", fmtMoney(self._minP) .. " - " .. fmtMoney(self._maxP), 0.72, 0.76, 0.82, 0.96, 0.97, 0.99)
				end
				local hoverIdx = nil
				if type(_G.GetCursorPosition) == "function" and type(self.GetLeft) == "function" then
					local okC, cx = pcall(_G.GetCursorPosition)
					local okL, left = pcall(self.GetLeft, self)
					local scale = (type(self.GetEffectiveScale) == "function" and self:GetEffectiveScale()) or 1
					if okC and okL and type(cx) == "number" and type(left) == "number" and scale and scale > 0 then
						local relX = (cx / scale) - left
						local bestD = nil
						for i = 1, cnt do
							local m = meta[i]
							if m and m.cx then
								local d = math.abs(relX - m.cx)
								if bestD == nil or d < bestD then
									bestD = d
									hoverIdx = i
								end
							end
						end
					end
				end
				local maxLines = 8
				local startI = (cnt > maxLines) and (cnt - maxLines + 1) or 1
				if hoverIdx and hoverIdx < startI then
					local hm = meta[hoverIdx]
					if hm then
						local valTxt = fmtMoney(hm.price) .. ((hm.qty and hm.qty > 0) and (" (" .. tostring(hm.qty) .. ")") or "")
						tt:AddDoubleLine("> " .. tostring(hm.label), valTxt, 1.0, 0.85, 0.35, 1.0, 0.95, 0.70)
					end
				end
				for i = startI, cnt do
					local m = meta[i]
					if m then
						local isHov = (hoverIdx == i)
						local lbl = isHov and ("> " .. tostring(m.label)) or tostring(m.label)
						local valTxt = fmtMoney(m.price) .. ((m.qty and m.qty > 0) and (" (" .. tostring(m.qty) .. ")") or "")
						if isHov then
							tt:AddDoubleLine(lbl, valTxt, 1.0, 0.85, 0.35, 1.0, 0.95, 0.70)
						else
							tt:AddDoubleLine(lbl, valTxt, 0.82, 0.85, 0.90, 0.96, 0.97, 0.99)
						end
					end
				end
				if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
				tt:Show()
			end)
			sparkHost:SetScript("OnLeave", function()
				if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
			end)
		end
		sparkHost:Hide()
		AHBuyTab.sparkline = sparkHost
		if sparkCard.EnableMouse then sparkCard:EnableMouse(true) end
		if sparkCard.SetScript then
			sparkCard:SetScript("OnEnter", function(self)
				local sh = AHBuyTab.sparkline
				if sh and (tonumber(sh._pointCount) or 0) >= 2 and sh.GetScript then
					local fn = sh:GetScript("OnEnter")
					if type(fn) == "function" then
						fn(sh)
						return
					end
				end
				local tt = _G.GameTooltip
				if not tt then return end
				tt:SetOwner(self, "ANCHOR_TOP")
				tt:AddLine("7d Price Trend", 1.0, 0.85, 0.35)
				tt:AddLine("Not enough price history points recorded yet.", 0.84, 0.86, 0.90, true)
				if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
				tt:Show()
			end)
			sparkCard:SetScript("OnLeave", hideBuyTooltip)
		end

		local summaryCard = _G.CreateFrame("Frame", nil, zone3)
		summaryCard:SetPoint("TOPLEFT", zone3, "TOPLEFT", 0, -48)
		summaryCard:SetPoint("BOTTOMRIGHT", zone3, "BOTTOMRIGHT", 0, 0)
		summaryCard.plate = makeNine(summaryCard, "glass_r8",
			{ 0.120, 0.086, 0.038, 0.96 },
			{ 0.753, 0.565, 0.180, 0.92 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		local kpiBg = summaryCard:CreateTexture(nil, "BACKGROUND", nil, 1)
		kpiBg:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 1, -1)
		kpiBg:SetPoint("BOTTOMRIGHT", summaryCard, "BOTTOMRIGHT", -1, 1)
		kpiBg:SetTexture(getGoblinAsset("kpi_bg"))
		kpiBg:SetVertexColor(1.0, 0.90, 0.68, 0.92)
		summaryCard.kpiBgTex = kpiBg
		local bronzeGrad = summaryCard:CreateTexture(nil, "BACKGROUND", nil, 2)
		bronzeGrad:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 1, -4)
		bronzeGrad:SetPoint("BOTTOMRIGHT", summaryCard, "BOTTOMRIGHT", -1, 1)
		summaryCard.bronzeGrad = bronzeGrad
		AHBuyTab.summaryCard = summaryCard

		local function makeSummaryRow(yOff, labelText, isBold)
			local lbl = summaryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			lbl:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 8, yOff)
			lbl:SetHeight(18)
			lbl:SetJustifyH("LEFT")
			lbl:SetWordWrap(false)
			applyFont(lbl, isBold and 10.5 or 10, isBold and "bold" or "semibold")
			lbl:SetText(labelText)
			local val = summaryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			val:SetPoint("TOPRIGHT", summaryCard, "TOPRIGHT", -8, yOff)
			val:SetPoint("LEFT", lbl, "RIGHT", 6, 0)
			val:SetHeight(18)
			val:SetJustifyH("RIGHT")
			val:SetWordWrap(false)
			applyFont(val, isBold and 10.5 or 10, isBold and "bold" or "semibold")
			return lbl, val
		end

		AHBuyTab.sumUnitLbl, AHBuyTab.sumUnitVal = makeSummaryRow(-8, "Unit Price", false)
		AHBuyTab.sumTotalLbl, AHBuyTab.sumTotalVal = makeSummaryRow(-30, "Total Cost", false)
		AHBuyTab.sumMktLbl, AHBuyTab.sumMktVal = makeSummaryRow(-52, "vs Market %", false)

		local sumSep = summaryCard:CreateTexture(nil, "ARTWORK")
		sumSep:SetHeight(1)
		sumSep:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 8, -74)
		sumSep:SetPoint("TOPRIGHT", summaryCard, "TOPRIGHT", -8, -74)
		AHBuyTab.summarySep = sumSep

		AHBuyTab.sumGoldLbl, AHBuyTab.sumGoldVal = makeSummaryRow(-80, "Your Gold", true)

		return topBar
	end

	local function buildLeftSourcePane(tabFrame, noticeBar)
		local pane = _G.CreateFrame("Frame", nil, tabFrame)
		pane:SetWidth(234)
		pane:SetPoint("TOPLEFT", noticeBar, "BOTTOMLEFT", 0, -6)
		pane:SetPoint("BOTTOMLEFT", tabFrame, "BOTTOMLEFT", 10, 10)
		pane.plate = makeNine(pane, "glass_r10",
			{ 0.045, 0.045, 0.048, 0.94 },
			{ 0.725, 0.541, 0.180, 0.80 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		decorateWell(pane, "glass_r10", 8)
		AHBuyTab.sourcePane = pane

		local hdrBg = pane:CreateTexture(nil, "BACKGROUND", nil, 3)
		hdrBg:SetPoint("TOPLEFT", pane, "TOPLEFT", 2, -2)
		hdrBg:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -2, -2)
		hdrBg:SetHeight(26)
		AHBuyTab.sourceHdrBg = hdrBg

		local hdrSep = pane:CreateTexture(nil, "ARTWORK", nil, 2)
		hdrSep:SetPoint("TOPLEFT", hdrBg, "BOTTOMLEFT", 0, 0)
		hdrSep:SetPoint("TOPRIGHT", hdrBg, "BOTTOMRIGHT", 0, 0)
		hdrSep:SetHeight(1)
		AHBuyTab.sourceHdrSep = hdrSep

		local srcBtns = {}
		local bw = 53
		for i = 1, #SOURCE_SPECS do
			local spec = SOURCE_SPECS[i]
			local b = makeFramedBtn(pane, bw, 20, spec.label, 9)
			b._srcKey = spec.key
			if i == 1 then
				b:SetPoint("TOPLEFT", pane, "TOPLEFT", 6, -5)
			else
				b:SetPoint("LEFT", srcBtns[i - 1], "RIGHT", 3, 0)
			end
			b:SetScript("OnClick", function()
				clearInputFocus()
				U.sourceScroll = 0
				local eng = engine()
				if eng and eng.SetSource then eng.SetSource(spec.key) end
			end)
			srcBtns[i] = b
		end
		AHBuyTab.sourceBtns = srcBtns

		local loadMoreBtn = makeFramedBtn(pane, 218, 22, "Load More Results...", 9.5)
		loadMoreBtn:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", 8, 6)
		loadMoreBtn:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -8, 6)
		loadMoreBtn:SetScript("OnClick", function()
			clearInputFocus()
			local eng = engine()
			if eng and eng.LoadMoreBrowseResults then
				eng.LoadMoreBrowseResults()
			end
		end)
		loadMoreBtn:Hide()
		AHBuyTab.loadMoreBtn = loadMoreBtn

		local listArea = _G.CreateFrame("Frame", nil, pane)
		listArea:SetPoint("TOPLEFT", pane, "TOPLEFT", 6, -32)
		listArea:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -6, 30)
		AHBuyTab.sourceListArea = listArea

		local emptyFs = listArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		emptyFs:SetPoint("CENTER", listArea, "CENTER", 0, 0)
		emptyFs:SetWidth(206)
		emptyFs:SetJustifyH("CENTER")
		emptyFs:SetWordWrap(true)
		applyFont(emptyFs, 9.5, "regular")
		emptyFs:Hide()
		AHBuyTab.sourceEmptyFs = emptyFs

		local function setSrcScroll(newOff)
			local eng = engine()
			local items = eng and eng.GetSourceItems and eng.GetSourceItems() or BUY_STATIC.emptyTbl
			local vis = getVisibleRows(listArea, SOURCE_ROW_H, SOURCE_VISIBLE_ROWS)
			local maxOff = math.max(0, #items - vis)
			local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
			if clamped == U.sourceScroll then return end
			U.sourceScroll = clamped
			renderSourceList(eng and eng.GetState(), isLightTheme(), items)
		end
		local function stepSrcScroll(delta)
			setSrcScroll(U.sourceScroll - (delta > 0 and 1 or -1))
		end
		if listArea.EnableMouseWheel then listArea:EnableMouseWheel(true) end
		listArea:SetScript("OnMouseWheel", function(_, d) stepSrcScroll(d) end)
		AHBuyTab.sourceScrollBar = makeScrollbar(listArea, stepSrcScroll, setSrcScroll, SOURCE_ROW_H)

		local rows = {}
		for i = 1, SOURCE_VISIBLE_ROWS do
			local r = _G.CreateFrame("Button", nil, listArea)
			r:SetHeight(SOURCE_ROW_H)
			r:SetPoint("TOPLEFT", listArea, "TOPLEFT", 0, -((i - 1) * SOURCE_ROW_H))
			r:SetPoint("TOPRIGHT", listArea, "TOPRIGHT", -8, -((i - 1) * SOURCE_ROW_H))
			r.bg = r:CreateTexture(nil, "BACKGROUND")
			r.bg:SetAllPoints()
			attachHoverTex(r)
			r.icon = r:CreateTexture(nil, "ARTWORK")
			r.icon:SetSize(16, 16)
			r.icon:SetPoint("LEFT", r, "LEFT", 4, 0)
			r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			r.priceFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.priceFs:SetPoint("RIGHT", r, "RIGHT", -4, 0)
			r.priceFs:SetWidth(68)
			r.priceFs:SetJustifyH("RIGHT")
			r.priceFs:SetWordWrap(false)
			applyFont(r.priceFs, 9, "semibold")
			r.nameFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.nameFs:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
			r.nameFs:SetPoint("RIGHT", r.priceFs, "LEFT", -4, 0)
			r.nameFs:SetJustifyH("LEFT")
			r.nameFs:SetWordWrap(false)
			applyFont(r.nameFs, 9.5, "semibold")
			r:SetScript("OnClick", function(self)
				if not self._entry then return end
				clearInputFocus()
				local eng = engine()
				if eng and eng.SelectItem then
					eng.SelectItem(self._entry)
				end
			end)
			r:SetScript("OnEnter", function(self)
				setRowHover(self, true)
				local e = self._entry
				if type(e) == "table" then
					showItemTooltip(self, e.itemLink, tonumber(e.itemID), e.name)
				end
			end)
			r:SetScript("OnLeave", function(self)
				setRowHover(self, false)
				hideBuyTooltip()
			end)
			r:Hide()
			rows[i] = r
		end
		AHBuyTab.sourceRows = rows
		return pane
	end

	local function buildRightSubTabs(tabFrame, sourcePane)
		local box = _G.CreateFrame("Frame", nil, tabFrame)
		box:SetPoint("TOPLEFT", sourcePane, "TOPRIGHT", 10, 0)
		box:SetPoint("BOTTOMRIGHT", tabFrame, "BOTTOMRIGHT", -10, 38)
		box.plate = makeNine(box, "glass_r10",
			{ 0.045, 0.045, 0.048, 0.95 },
			{ 0.725, 0.541, 0.180, 0.80 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		decorateWell(box, "glass_r10", 8)
		AHBuyTab.rightBox = box

		-- Sub-tab 1: Live Listings (pooled <= 12 rows)
		local listView = _G.CreateFrame("Frame", nil, box)
		listView:SetAllPoints(box)
		AHBuyTab.listingsView = listView

		local lHdrBg = listView:CreateTexture(nil, "BACKGROUND", nil, 3)
		lHdrBg:SetPoint("TOPLEFT", listView, "TOPLEFT", 2, -2)
		lHdrBg:SetPoint("TOPRIGHT", listView, "TOPRIGHT", -2, -2)
		lHdrBg:SetHeight(22)
		AHBuyTab.listingsHdrBg = lHdrBg

		local lHdrSep = listView:CreateTexture(nil, "ARTWORK", nil, 2)
		lHdrSep:SetPoint("TOPLEFT", lHdrBg, "BOTTOMLEFT", 0, 0)
		lHdrSep:SetPoint("TOPRIGHT", lHdrBg, "BOTTOMRIGHT", 0, 0)
		lHdrSep:SetHeight(1)
		AHBuyTab.listingsHdrSep = lHdrSep

		local lHdr = _G.CreateFrame("Frame", nil, listView)
		lHdr:SetPoint("TOPLEFT", listView, "TOPLEFT", 10, -2)
		lHdr:SetPoint("TOPRIGHT", listView, "TOPRIGHT", -10, -2)
		lHdr:SetHeight(22)
		AHBuyTab.listingsHdr = lHdr

		local function mkHdr(txt, align)
			local fs = lHdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetJustifyH(align or "RIGHT")
			fs:SetWordWrap(false)
			applyFont(fs, 9.5, "semibold")
			fs:SetText(txt)
			return fs
		end
		AHBuyTab.listCol1 = mkHdr("Unit Price", "RIGHT")
		AHBuyTab.listCol2 = mkHdr("Avail", "RIGHT")
		AHBuyTab.listCol3 = mkHdr("% Market", "RIGHT")
		AHBuyTab.listCol4 = mkHdr("Seller", "LEFT")
		AHBuyTab.listCol5 = mkHdr("Status", "RIGHT")

		local lArea = _G.CreateFrame("Frame", nil, listView)
		lArea:SetPoint("TOPLEFT", lHdr, "BOTTOMLEFT", 0, -2)
		lArea:SetPoint("BOTTOMRIGHT", listView, "BOTTOMRIGHT", -10, 6)
		AHBuyTab.listingsArea = lArea

		local lEmpty = lArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lEmpty:SetPoint("CENTER", lArea, "CENTER", 0, 0)
		lEmpty:SetJustifyH("CENTER")
		applyFont(lEmpty, 10.5, "semibold")
		lEmpty:Hide()
		AHBuyTab.listingsEmptyFs = lEmpty

		local function setListScroll(newOff)
			local eng = engine()
			local st = eng and eng.GetState()
			local arr = (st and st.selectedItem and st.selectedItem.isCommodity) and st.commodityListings or (st and st.itemListings) or BUY_STATIC.emptyTbl
			local vis = getVisibleRows(lArea, LISTING_ROW_H, LISTING_VISIBLE_ROWS)
			local clamped = math.max(0, math.min(math.max(0, #arr - vis), math.floor(newOff or 0)))
			if clamped == U.listingScroll then return end
			U.listingScroll = clamped
			renderListingsList(st, isLightTheme())
		end
		local function stepListScroll(delta)
			setListScroll(U.listingScroll - (delta > 0 and 1 or -1))
		end
		if lArea.EnableMouseWheel then lArea:EnableMouseWheel(true) end
		lArea:SetScript("OnMouseWheel", function(_, d) stepListScroll(d) end)
		AHBuyTab.listingsScrollBar = makeScrollbar(lArea, stepListScroll, setListScroll, LISTING_ROW_H)

		local lRows = {}
		for i = 1, LISTING_VISIBLE_ROWS do
			local lr = _G.CreateFrame("Button", nil, lArea)
			lr:SetHeight(LISTING_ROW_H)
			lr.bg = lr:CreateTexture(nil, "BACKGROUND", nil, 0)
			lr.bg:SetAllPoints()
			lr.depthBar = lr:CreateTexture(nil, "BACKGROUND", nil, 1)
			lr.depthBar:SetPoint("TOPRIGHT", lr, "TOPRIGHT", 0, -1)
			lr.depthBar:SetPoint("BOTTOMRIGHT", lr, "BOTTOMRIGHT", 0, 1)
			lr.depthBar:SetWidth(1)
			lr.depthBar:Hide()
			attachHoverTex(lr)
			local function mkCell(align)
				local fs = lr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				fs:SetJustifyH(align or "RIGHT")
				fs:SetWordWrap(false)
				applyFont(fs, 10, "regular")
				return fs
			end
			lr.c1 = mkCell("RIGHT")
			lr.c2 = mkCell("RIGHT")
			lr.c3 = mkCell("RIGHT")
			lr.c4 = mkCell("LEFT")
			lr.c5 = mkCell("RIGHT")
			lr:SetScript("OnClick", function(self)
				clearInputFocus()
				local eng = engine()
				if not eng then return end
				if self._tierIndex then
					eng.SelectCommodityTier(self._tierIndex)
				elseif self._auctionID then
					eng.SelectItemAuction(self._auctionID)
				end
			end)
			lr:SetScript("OnEnter", function(self)
				setRowHover(self, true)
				local rec = self._rec
				local eng = engine()
				local st = eng and eng.GetState and eng.GetState()
				local sel = st and st.selectedItem
				local link = (type(rec) == "table" and rec.itemLink) or (sel and sel.itemLink) or nil
				local itemID = (sel and tonumber(sel.itemID)) or nil
				local title = (sel and sel.name) or nil
				if link or itemID or title then
					showItemTooltip(self, link, itemID, title)
				end
			end)
			lr:SetScript("OnLeave", function(self)
				setRowHover(self, false)
				hideBuyTooltip()
			end)
			lr:Hide()
			lRows[i] = lr
		end
		AHBuyTab.listingRows = lRows

		-- Sub-tab 2: Buy Cart (read-only view of Shopping Cart, pooled <= 10 rows)
		local cartView = _G.CreateFrame("Frame", nil, box)
		cartView:SetAllPoints(box)
		cartView:Hide()
		AHBuyTab.cartView = cartView

		local cHdrBg = cartView:CreateTexture(nil, "BACKGROUND", nil, 3)
		cHdrBg:SetPoint("TOPLEFT", cartView, "TOPLEFT", 2, -2)
		cHdrBg:SetPoint("TOPRIGHT", cartView, "TOPRIGHT", -2, -2)
		cHdrBg:SetHeight(24)
		AHBuyTab.cartHdrBg = cHdrBg

		local cHdrSep = cartView:CreateTexture(nil, "ARTWORK", nil, 2)
		cHdrSep:SetPoint("TOPLEFT", cHdrBg, "BOTTOMLEFT", 0, 0)
		cHdrSep:SetPoint("TOPRIGHT", cHdrBg, "BOTTOMRIGHT", 0, 0)
		cHdrSep:SetHeight(1)
		AHBuyTab.cartHdrSep = cHdrSep

		local cHdrFs = cartView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cHdrFs:SetPoint("TOPLEFT", cartView, "TOPLEFT", 10, -7)
		cHdrFs:SetJustifyH("LEFT")
		applyFont(cHdrFs, 10, "semibold")
		AHBuyTab.cartHdrFs = cHdrFs

		local cArea = _G.CreateFrame("Frame", nil, cartView)
		cArea:SetPoint("TOPLEFT", cartView, "TOPLEFT", 10, -30)
		cArea:SetPoint("BOTTOMRIGHT", cartView, "BOTTOMRIGHT", -10, 6)
		AHBuyTab.cartArea = cArea

		local cEmpty = cArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cEmpty:SetPoint("CENTER", cArea, "CENTER", 0, 0)
		cEmpty:SetJustifyH("CENTER")
		applyFont(cEmpty, 10, "regular")
		cEmpty:SetText(palHex("hexMuted", "98989d") .. "Shopping Cart is empty (read-only view).|r")
		cEmpty:Hide()
		AHBuyTab.cartEmptyFs = cEmpty

		local function setCartScroll(newOff)
			local eng = engine()
			local st = eng and eng.GetState and eng.GetState()
			local items = (eng and eng.GetSourceItems) and eng.GetSourceItems("cart") or BUY_STATIC.emptyTbl
			local vis = getVisibleRows(cArea, CART_ROW_H, CART_VISIBLE_ROWS)
			local clamped = math.max(0, math.min(math.max(0, #items - vis), math.floor(newOff or 0)))
			if clamped == U.cartScroll then return end
			U.cartScroll = clamped
			renderCartList(st, isLightTheme(), items)
		end
		local function stepCartScroll(delta)
			setCartScroll(U.cartScroll - (delta > 0 and 1 or -1))
		end
		if cArea.EnableMouseWheel then cArea:EnableMouseWheel(true) end
		cArea:SetScript("OnMouseWheel", function(_, d) stepCartScroll(d) end)
		AHBuyTab.cartScrollBar = makeScrollbar(cArea, stepCartScroll, setCartScroll, CART_ROW_H)

		local cRows = {}
		for i = 1, CART_VISIBLE_ROWS do
			local cr = _G.CreateFrame("Button", nil, cArea)
			cr:SetHeight(CART_ROW_H)
			cr:SetPoint("TOPLEFT", cArea, "TOPLEFT", 0, -((i - 1) * CART_ROW_H))
			cr:SetPoint("TOPRIGHT", cArea, "TOPRIGHT", -8, -((i - 1) * CART_ROW_H))
			cr.bg = cr:CreateTexture(nil, "BACKGROUND")
			cr.bg:SetAllPoints()
			attachHoverTex(cr)
			cr.icon = cr:CreateTexture(nil, "ARTWORK")
			cr.icon:SetSize(18, 18)
			cr.icon:SetPoint("LEFT", cr, "LEFT", 4, 0)
			cr.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			cr.priceFs = cr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			cr.priceFs:SetPoint("RIGHT", cr, "RIGHT", -6, 0)
			cr.priceFs:SetWidth(112)
			cr.priceFs:SetJustifyH("RIGHT")
			applyFont(cr.priceFs, 9.5, "semibold")
			cr.qtyFs = cr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			cr.qtyFs:SetPoint("RIGHT", cr.priceFs, "LEFT", -8, 0)
			cr.qtyFs:SetWidth(64)
			cr.qtyFs:SetJustifyH("RIGHT")
			applyFont(cr.qtyFs, 9.5, "regular")
			cr.nameFs = cr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			cr.nameFs:SetPoint("LEFT", cr.icon, "RIGHT", 6, 0)
			cr.nameFs:SetPoint("RIGHT", cr.qtyFs, "LEFT", -8, 0)
			cr.nameFs:SetJustifyH("LEFT")
			cr.nameFs:SetWordWrap(false)
			applyFont(cr.nameFs, 10, "semibold")
			cr:SetScript("OnClick", function(self)
				if not self._entry then return end
				clearInputFocus()
				local eng = engine()
				if eng and eng.SelectItem then
					eng.SelectItem(self._entry)
					AHBuyTab.SetSubTab("listings")
				end
			end)
			cr:SetScript("OnEnter", function(self)
				setRowHover(self, true)
				local e = self._entry
				if type(e) == "table" then
					showItemTooltip(self, e.itemLink, tonumber(e.itemID), e.name)
				end
			end)
			cr:SetScript("OnLeave", function(self)
				setRowHover(self, false)
				hideBuyTooltip()
			end)
			cr:Hide()
			cRows[i] = cr
		end
		AHBuyTab.cartRows = cRows

		-- Sub-tab 3: Price History (pooled <= 10 rows)
		local histView = _G.CreateFrame("Frame", nil, box)
		histView:SetAllPoints(box)
		histView:Hide()
		AHBuyTab.historyView = histView

		local hHdrBg = histView:CreateTexture(nil, "BACKGROUND", nil, 3)
		hHdrBg:SetPoint("TOPLEFT", histView, "TOPLEFT", 2, -2)
		hHdrBg:SetPoint("TOPRIGHT", histView, "TOPRIGHT", -2, -2)
		hHdrBg:SetHeight(24)
		AHBuyTab.historyHdrBg = hHdrBg

		local hHdrSep = histView:CreateTexture(nil, "ARTWORK", nil, 2)
		hHdrSep:SetPoint("TOPLEFT", hHdrBg, "BOTTOMLEFT", 0, 0)
		hHdrSep:SetPoint("TOPRIGHT", hHdrBg, "BOTTOMRIGHT", 0, 0)
		hHdrSep:SetHeight(1)
		AHBuyTab.historyHdrSep = hHdrSep

		local hSummaryFs = histView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hSummaryFs:SetPoint("TOPLEFT", histView, "TOPLEFT", 10, -7)
		hSummaryFs:SetPoint("TOPRIGHT", histView, "TOPRIGHT", -10, -7)
		hSummaryFs:SetJustifyH("LEFT")
		hSummaryFs:SetWordWrap(false)
		applyFont(hSummaryFs, 10, "semibold")
		AHBuyTab.historySummaryFs = hSummaryFs

		local hColHdr = _G.CreateFrame("Frame", nil, histView)
		hColHdr:SetPoint("TOPLEFT", histView, "TOPLEFT", 10, -27)
		hColHdr:SetPoint("TOPRIGHT", histView, "TOPRIGHT", -10, -27)
		hColHdr:SetHeight(18)
		AHBuyTab.historyHdr = hColHdr

		local hColSep = histView:CreateTexture(nil, "ARTWORK", nil, 2)
		hColSep:SetPoint("TOPLEFT", hColHdr, "BOTTOMLEFT", -8, 0)
		hColSep:SetPoint("TOPRIGHT", hColHdr, "BOTTOMRIGHT", 8, 0)
		hColSep:SetHeight(1)
		AHBuyTab.historyColSep = hColSep

		local function mkHistHdr(txt, align)
			local fs = hColHdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetJustifyH(align or "LEFT")
			fs:SetWordWrap(false)
			applyFont(fs, 9, "semibold")
			fs:SetText(txt)
			return fs
		end
		AHBuyTab.histCol1 = mkHistHdr("When", "LEFT")
		AHBuyTab.histCol2 = mkHistHdr("Price", "RIGHT")
		AHBuyTab.histCol3 = mkHistHdr("Qty", "RIGHT")
		AHBuyTab.histCol4 = mkHistHdr("Sales/d", "RIGHT")
		AHBuyTab.histCol5 = mkHistHdr("Source", "RIGHT")

		local hArea = _G.CreateFrame("Frame", nil, histView)
		hArea:SetPoint("TOPLEFT", histView, "TOPLEFT", 10, -47)
		hArea:SetPoint("BOTTOMRIGHT", histView, "BOTTOMRIGHT", -10, 6)
		AHBuyTab.historyArea = hArea

		local hEmpty = hArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hEmpty:SetPoint("CENTER", hArea, "CENTER", 0, 0)
		hEmpty:SetJustifyH("CENTER")
		applyFont(hEmpty, 10, "regular")
		hEmpty:Hide()
		AHBuyTab.historyEmptyFs = hEmpty

		local function setHistoryScroll(newOff)
			local eng = engine()
			local st = eng and eng.GetState and eng.GetState()
			local vis = getVisibleRows(hArea, HISTORY_ROW_H, HISTORY_VISIBLE_ROWS)
			local clamped = math.max(0, math.min(math.max(0, #U.historyRows - vis), math.floor(newOff or 0)))
			if clamped == U.historyScroll then return end
			U.historyScroll = clamped
			renderHistoryList(st, isLightTheme())
		end
		local function stepHistoryScroll(delta)
			setHistoryScroll(U.historyScroll - (delta > 0 and 1 or -1))
		end
		if hArea.EnableMouseWheel then hArea:EnableMouseWheel(true) end
		hArea:SetScript("OnMouseWheel", function(_, d) stepHistoryScroll(d) end)
		AHBuyTab.historyScrollBar = makeScrollbar(hArea, stepHistoryScroll, setHistoryScroll, HISTORY_ROW_H)

		local hRows = {}
		for i = 1, HISTORY_VISIBLE_ROWS do
			local hr = _G.CreateFrame("Frame", nil, hArea)
			hr:SetHeight(HISTORY_ROW_H)
			hr:SetPoint("TOPLEFT", hArea, "TOPLEFT", 0, -((i - 1) * HISTORY_ROW_H))
			hr:SetPoint("TOPRIGHT", hArea, "TOPRIGHT", -8, -((i - 1) * HISTORY_ROW_H))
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
			hr.c3 = mk(224, 76, "RIGHT")
			hr.c4 = mk(308, 94, "RIGHT")
			hr.c5 = mk(408, 72, "RIGHT")
			hr:Hide()
			hRows[i] = hr
		end
		AHBuyTab.historyRows = hRows

		-- Bottom Sub-Tab Buttons (Live Listings / Buy Cart / History)
		local subBtns = {}
		local ch = chrome()
		for i = 1, #SUBTAB_SPECS do
			local spec = SUBTAB_SPECS[i]
			local b = (ch and type(ch.BuildSubTabButton) == "function")
				and ch.BuildSubTabButton(tabFrame, spec.label, spec.w)
				or makeFramedBtn(tabFrame, spec.w, 24, spec.label, 10)
			if i == 1 then
				b:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 6, -4)
			else
				b:SetPoint("LEFT", subBtns[SUBTAB_SPECS[i - 1].key], "RIGHT", 6, 0)
			end
			b:SetScript("OnClick", function()
				clearInputFocus()
				AHBuyTab.SetSubTab(spec.key)
			end)
			subBtns[spec.key] = b
		end
		AHBuyTab.subTabBtns = subBtns
		return box
	end

	local function buildUI()
		if U.initialized then return end
		U.initialized = true

		local ahf = _G.AuctionHouseFrame
		local parentFrame = isWidgetFrame(ahf) and ahf or _G.UIParent
		local tabFrame = _G.CreateFrame("Frame", "MerchantMasterAHBuyTabFrame", parentFrame)
		tabFrame:SetSize(784, 486)
		tabFrame:Hide()
		tabFrame.bgPlate = makeNine(tabFrame, "glass_r12",
			{ 0.03, 0.08, 0.05, 0.94 },
			{ 0.83, 0.64, 0.24, 0.72 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 10, noSpecular = true })
		U.tabFrame = tabFrame
		AHBuyTab.frame = tabFrame

		local topBar = buildTopBar(tabFrame)

		local ch = chrome()
		local noticeBar, noticeFs
		if ch and type(ch.BuildNoticeBanner) == "function" then
			noticeBar, noticeFs = ch.BuildNoticeBanner(tabFrame, topBar)
		else
			noticeBar = _G.CreateFrame("Frame", nil, tabFrame)
			noticeBar:SetHeight(20)
			noticeBar:SetPoint("TOPLEFT", topBar, "BOTTOMLEFT", 0, -4)
			noticeBar:SetPoint("TOPRIGHT", topBar, "BOTTOMRIGHT", 0, -4)
			noticeFs = noticeBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			noticeFs:SetPoint("LEFT", noticeBar, "LEFT", 8, 0)
			noticeFs:SetPoint("RIGHT", noticeBar, "RIGHT", -8, 0)
		end
		AHBuyTab.noticeBar = noticeBar
		AHBuyTab.noticeFs = noticeFs

		local sourcePane = buildLeftSourcePane(tabFrame, noticeBar)
		buildRightSubTabs(tabFrame, sourcePane)

		if ns.Theme and type(ns.Theme.RegisterWidget) == "function" then
			ns.Theme.RegisterWidget(tabFrame, function()
				U.lastChromeKey = nil
				if AHBuyTab.IsShown() then
					AHBuyTab.Render()
				elseif tabFrame then
					tabFrame._mmRenderDirty = true
				end
			end)
		end
		if ns.Theme and type(ns.Theme.OnCurrencyChanged) == "function" then
			ns.Theme.OnCurrencyChanged(function()
				if AHBuyTab.IsShown() then
					AHBuyTab.RefreshCurrency()
				elseif tabFrame then
					tabFrame._mmRenderDirty = true
				end
			end)
		end
	end

	-----------------------------------------------------------------------------------------------
	-- Responsive Layout & Static Chrome Painting
	-----------------------------------------------------------------------------------------------
	layoutTopBar = function()
		if not (AHBuyTab.topBar and AHBuyTab.buyZone1 and AHBuyTab.buyForm and AHBuyTab.buyZone3) then return end
		local w = (AHBuyTab.topBar.GetWidth and AHBuyTab.topBar:GetWidth()) or 0
		if w < 600 then
			local ahf = _G.AuctionHouseFrame
			local ahfW = (ahf and ahf.GetWidth and ahf:GetWidth()) or 0
			w = (ahfW >= 640) and (ahfW - 32) or 764
		end
		w = math.floor(w + 0.5)
		if w == U.lastTopBarW then return end
		U.lastTopBarW = w

		local ch = chrome()
		local m = (ch and type(ch.ComputeTopBarWidths) == "function")
			and ch.ComputeTopBarWidths(w)
			or { wide = w >= 1020, pad = 10, gap = 8, z1W = 282, z2W = 340, z3W = 319, div1X = 300, z2X = 308, div2X = 656 }

		AHBuyTab.buyZone1:ClearAllPoints()
		AHBuyTab.buyZone1:SetPoint("TOPLEFT", AHBuyTab.topBar, "TOPLEFT", m.pad, -10)
		AHBuyTab.buyZone1:SetPoint("BOTTOMLEFT", AHBuyTab.topBar, "BOTTOMLEFT", m.pad, 10)
		AHBuyTab.buyZone1:SetWidth(m.z1W)

		local iconSz = m.wide and 56 or 46
		AHBuyTab.iconBtn:SetSize(iconSz, iconSz)
		local txtX = 8 + iconSz + 8
		AHBuyTab.itemNameFs:ClearAllPoints()
		AHBuyTab.itemNameFs:SetPoint("TOPLEFT", AHBuyTab.buyZone1, "TOPLEFT", txtX, -24)
		AHBuyTab.itemNameFs:SetWidth(math.max(92, m.z1W - txtX - 8))
		AHBuyTab.itemNameFs:SetHeight(m.wide and 36 or 30)

		local pillW = math.min(112, math.max(92, m.z1W - txtX - 6))
		AHBuyTab.vendorPill:ClearAllPoints()
		AHBuyTab.vendorPill:SetPoint("TOPLEFT", AHBuyTab.buyZone1, "TOPLEFT", txtX, m.wide and -62 or -56)
		AHBuyTab.vendorPill:SetSize(pillW, 18)

		local fullZ1W = math.max(140, m.z1W - 16)
		AHBuyTab.stockFs:ClearAllPoints()
		AHBuyTab.stockFs:SetPoint("TOPLEFT", AHBuyTab.buyZone1, "TOPLEFT", 8, m.wide and -88 or -80)
		AHBuyTab.stockFs:SetWidth(fullZ1W)

		AHBuyTab.itemMetaFs:ClearAllPoints()
		if m.z1W < 220 then
			AHBuyTab.itemMetaFs:SetPoint("TOPLEFT", AHBuyTab.buyZone1, "TOPLEFT", 8, -98)
			AHBuyTab.itemMetaFs:SetPoint("TOPRIGHT", AHBuyTab.buyZone1, "TOPRIGHT", -8, -98)
			AHBuyTab.itemMetaFs:SetJustifyH("LEFT")
		else
			AHBuyTab.itemMetaFs:SetPoint("LEFT", AHBuyTab.openSellBtn, "RIGHT", 6, 0)
			AHBuyTab.itemMetaFs:SetPoint("RIGHT", AHBuyTab.buyZone1, "RIGHT", -8, 0)
			AHBuyTab.itemMetaFs:SetJustifyH("RIGHT")
		end

		AHBuyTab.topDiv1:ClearAllPoints()
		AHBuyTab.topDiv1:SetPoint("TOP", AHBuyTab.topBar, "TOPLEFT", m.div1X, -12)
		AHBuyTab.topDiv1:SetPoint("BOTTOM", AHBuyTab.topBar, "BOTTOMLEFT", m.div1X, 12)
		AHBuyTab.topDiv2:ClearAllPoints()
		AHBuyTab.topDiv2:SetPoint("TOP", AHBuyTab.topBar, "TOPLEFT", m.div2X, -12)
		AHBuyTab.topDiv2:SetPoint("BOTTOM", AHBuyTab.topBar, "BOTTOMLEFT", m.div2X, 12)

		AHBuyTab.buyForm:ClearAllPoints()
		AHBuyTab.buyForm:SetPoint("TOPLEFT", AHBuyTab.topBar, "TOPLEFT", m.z2X, -10)
		AHBuyTab.buyForm:SetSize(m.z2W, 156)

		local btnGap = 8
		local refW = m.wide and math.min(88, math.floor(m.z2W * 0.24)) or 72
		local canW = m.wide and math.min(78, math.floor(m.z2W * 0.21)) or 66
		local pW = math.max(120, math.min(200, m.z2W - refW - canW - btnGap * 2))
		AHBuyTab.primaryBtn:SetSize(pW, 30)
		AHBuyTab.refreshBtn:SetSize(refW, 30)
		AHBuyTab.cancelBtn:SetSize(canW, 30)

		AHBuyTab.buyZone3:ClearAllPoints()
		AHBuyTab.buyZone3:SetPoint("TOPRIGHT", AHBuyTab.topBar, "TOPRIGHT", -m.pad, -10)
		AHBuyTab.buyZone3:SetPoint("BOTTOMRIGHT", AHBuyTab.topBar, "BOTTOMRIGHT", -m.pad, 10)
		AHBuyTab.buyZone3:SetWidth(m.z3W)

		if AHBuyTab.sparkline then
			local sparkW = (m.z3W < 250) and math.max(76, math.floor(m.z3W * 0.44)) or 136
			AHBuyTab.sparkline:SetSize(sparkW, 28)
		end
	end

	paintStaticChrome = function(isLight)
		local skinKey = (ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin()) or "default"
		local key = (isLight and "L:" or "D:") .. tostring(skinKey)
		if key == U.lastChromeKey then return end
		U.lastChromeKey = key

		local ch = chrome()
		local brass = { 0.725, 0.541, 0.180 }
		local hdrTop = (ch and ch.HDR_METAL_TOP) or { 0.165, 0.180, 0.212, 0.96 }
		local hdrBot = (ch and ch.HDR_METAL_BOT) or { 0.106, 0.118, 0.141, 0.96 }

		if isLight then
			U.tabFrame.bgPlate:SetFill(0.91, 0.93, 0.96, 0.96)
			U.tabFrame.bgPlate:SetStroke(0, 0, 0, 0.18)
			U.tabFrame.bgPlate:SetAlpha(1.0)
			U.tabFrame.bgPlate:SetShown(true)
		else
			U.tabFrame.bgPlate:SetFill(0, 0, 0, 0)
			U.tabFrame.bgPlate:SetStroke(0, 0, 0, 0)
			U.tabFrame.bgPlate:SetAlpha(0)
			U.tabFrame.bgPlate:SetShown(false)
		end

		AHBuyTab.topBar.plate:SetFill(isLight and 0.95 or 0.020, isLight and 0.96 or 0.018, isLight and 0.98 or 0.016, isLight and 1.0 or 0.22)
		AHBuyTab.topBar.plate:SetStroke(isLight and 0 or brass[1], isLight and 0 or brass[2], isLight and 0 or brass[3], isLight and 0.16 or 0.72)

		if AHBuyTab.topBarTopAccent then
			if isLight then
				AHBuyTab.topBarTopAccent:SetColorTexture(0.14, 0.42, 0.78, 0.45)
				AHBuyTab.topBarTopAccent:Show()
			else
				AHBuyTab.topBarTopAccent:Hide()
			end
		end
		for _, dv in ipairs({ AHBuyTab.topDiv1, AHBuyTab.topDiv2 }) do
			if isLight then
				dv:SetColorTexture(0, 0, 0, 0.18)
				dv:Show()
			else
				dv:Hide()
			end
		end

		AHBuyTab.buyZone1.plate:SetFill(isLight and 0.92 or 0.045, isLight and 0.94 or 0.045, isLight and 0.97 or 0.048, isLight and 0.86 or 0.94)
		AHBuyTab.buyZone1.plate:SetStroke(isLight and 0 or brass[1], isLight and 0 or brass[2], isLight and 0 or brass[3], isLight and 0.14 or 0.88)
		paintWell(AHBuyTab.buyZone1, isLight, nil, 0.58)

		if AHBuyTab.iconBtn.socketTex then
			if isLight then
				AHBuyTab.iconBtn.socketTex:Hide()
			else
				AHBuyTab.iconBtn.socketTex:SetTexture(getGoblinAsset("socket"))
				AHBuyTab.iconBtn.socketTex:Show()
			end
		end

		AHBuyTab.sparkCard.plate:SetFill(isLight and 0.91 or 0.045, isLight and 0.93 or 0.045, isLight and 0.96 or 0.048, isLight and 0.95 or 0.94)
		AHBuyTab.sparkCard.plate:SetStroke(isLight and 0 or 0.541, isLight and 0 or 0.451, isLight and 0 or 0.251, isLight and 0.16 or 0.74)
		paintWell(AHBuyTab.sparkCard, isLight, nil, 0.54)

		local sc = AHBuyTab.summaryCard
		sc.plate:SetFill(isLight and 0.91 or 0.120, isLight and 0.93 or 0.086, isLight and 0.96 or 0.038, isLight and 0.95 or 0.96)
		sc.plate:SetStroke(isLight and 0 or 0.753, isLight and 0 or 0.565, isLight and 0 or 0.180, isLight and 0.18 or 0.92)
		if isLight then
			sc.kpiBgTex:Hide()
			sc.bronzeGrad:Hide()
		else
			sc.kpiBgTex:SetTexture(getGoblinAsset("kpi_bg"))
			sc.kpiBgTex:Show()
			applyVGrad(sc.bronzeGrad, BUY_STATIC.summaryBronzeTop, BUY_STATIC.summaryBronzeBot)
			sc.bronzeGrad:Show()
		end
		AHBuyTab.summarySep:SetColorTexture(isLight and 0 or 0.753, isLight and 0 or 0.565, isLight and 0 or 0.180, isLight and 0.14 or 0.42)

		AHBuyTab.sourcePane.plate:SetFill(isLight and 0.96 or 0.045, isLight and 0.97 or 0.045, isLight and 0.99 or 0.048, isLight and 1.0 or 0.94)
		AHBuyTab.sourcePane.plate:SetStroke(isLight and 0 or brass[1], isLight and 0 or brass[2], isLight and 0 or brass[3], isLight and 0.16 or 0.80)
		paintWell(AHBuyTab.sourcePane, isLight, nil, 0.62)

		AHBuyTab.rightBox.plate:SetFill(isLight and 0.96 or 0.045, isLight and 0.97 or 0.045, isLight and 0.99 or 0.048, isLight and 1.0 or 0.95)
		AHBuyTab.rightBox.plate:SetStroke(isLight and 0 or brass[1], isLight and 0 or brass[2], isLight and 0 or brass[3], isLight and 0.16 or 0.80)
		paintWell(AHBuyTab.rightBox, isLight, nil, 0.62)

		for _, bg in ipairs({ AHBuyTab.sourceHdrBg, AHBuyTab.listingsHdrBg, AHBuyTab.cartHdrBg, AHBuyTab.historyHdrBg }) do
			if isLight then
				bg:Hide()
			else
				applyVGrad(bg, hdrTop, hdrBot)
				bg:Show()
			end
		end
		for _, sep in ipairs({ AHBuyTab.sourceHdrSep, AHBuyTab.listingsHdrSep, AHBuyTab.cartHdrSep, AHBuyTab.historyHdrSep, AHBuyTab.historyColSep }) do
			if sep then
				sep:SetColorTexture(isLight and 0 or 0.659, isLight and 0 or 0.510, isLight and 0 or 0.212, isLight and 0.18 or 0.85)
			end
		end

		local boxFill = isLight and { 0.98, 0.99, 1.00, 1.0 } or { 0.042, 0.042, 0.046, 0.95 }
		local boxStroke = isLight and { 0.60, 0.65, 0.74, 0.90 } or { 0.541, 0.451, 0.251, 0.82 }
		local boxInk = isLight and { 0.07, 0.09, 0.13, 1.0 } or { 1.0, 1.0, 1.0, 1.0 }
		for _, bx in ipairs({ AHBuyTab.searchBox, AHBuyTab.qtyBox }) do
			bx.plate:SetFill(boxFill[1], boxFill[2], boxFill[3], boxFill[4])
			bx.plate:SetStroke(boxStroke[1], boxStroke[2], boxStroke[3], boxStroke[4])
			if bx.SetTextColor then bx:SetTextColor(boxInk[1], boxInk[2], boxInk[3], boxInk[4]) end
		end

		AHBuyTab.zone1EyebrowFs:SetText(palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. "SELECTED ITEM|r")
		AHBuyTab.qtyLbl:SetText(palHex("hexSecondary", "ebebf5") .. "Quantity|r")
		AHBuyTab.sparkLbl:SetText(palHex("hexMuted", "98989d") .. "7d Price Trend|r")
		AHBuyTab.sumUnitLbl:SetText(palHex("hexMuted", "98989d") .. "Unit Price|r")
		AHBuyTab.sumTotalLbl:SetText(palHex("hexMuted", "98989d") .. "Total Cost|r")
		AHBuyTab.sumMktLbl:SetText(palHex("hexMuted", "98989d") .. "vs Market %|r")
		AHBuyTab.sumGoldLbl:SetText(palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. "Your Gold|r")
	end

	-----------------------------------------------------------------------------------------------
	-- Sub-Renderers (Pooled Rows + _lastRenderVer Dirty Skip)
	-----------------------------------------------------------------------------------------------
	renderSparkline = function(st, isLight)
		local spark = AHBuyTab.sparkline
		if not (spark and spark.bars) then return end
		local t7 = st and st.trend7d
		local selID = (st and st.selectedItem and st.selectedItem.itemID) or 0
		local srcPts = (type(t7) == "table" and type(t7.points) == "table") and t7.points or nil
		local srcLen = srcPts and #srcPts or 0
		local trendPct = (type(t7) == "table" and type(t7.trendPct) == "number") and t7.trendPct or nil
		local skinKey = getSkinKey()
		local sw = (spark.GetWidth and spark:GetWidth()) or 136
		if sw <= 0 then sw = 136 end
		local swRound = math.floor(sw + 0.5)
		if U.lastSparkSelID == selID and U.lastSparkT7 == t7 and U.lastSparkLen == srcLen
			and U.lastSparkPct == trendPct and U.lastSparkLight == isLight
			and U.lastSparkSkin == skinKey and U.lastSparkW == swRound then
			return
		end
		U.lastSparkSelID = selID
		U.lastSparkT7 = t7
		U.lastSparkLen = srcLen
		U.lastSparkPct = trendPct
		U.lastSparkLight = isLight
		U.lastSparkSkin = skinKey
		U.lastSparkW = swRound

		local pts = BUY_STATIC.sparkPts
		local meta = BUY_STATIC.sparkMeta
		local ptCount = 0
		local curDay = (type(t7) == "table" and tonumber(t7.curDay)) or ((_G.time and tonumber(_G.time())) and math.floor(_G.time() / 86400)) or nil
		if srcPts then
			local maxBars = #spark.bars
			local startIdx = math.max(1, srcLen - maxBars + 1)
			for i = startIdx, srcLen do
				local ptObj = srcPts[i]
				local p = tonumber(ptObj and ptObj.price)
				if p and p == p and p > 0 then
					ptCount = ptCount + 1
					pts[ptCount] = p
					local m = meta[ptCount]
					if not m then
						m = {}
						meta[ptCount] = m
					end
					local dVal = tonumber(ptObj and ptObj.d)
					local dInt = (dVal and dVal == dVal and dVal % 1 == 0) and math.floor(dVal) or nil
					m.day = dInt
					m.price = p
					m.qty = tonumber(ptObj and ptObj.qty) or 0
					m.cx = nil
					if dInt ~= nil then
						local refDay = curDay or dInt
						local diff = refDay - dInt
						m.label = (diff == 0) and "Today" or (diff > 0 and string.format("-%dd", diff) or string.format("Day %d", dInt))
					else
						m.label = "#" .. tostring(ptCount)
					end
				end
			end
		end
		spark._pointCount = ptCount

		local effPct = trendPct
		if effPct == nil and ptCount >= 2 and pts[1] and pts[1] > 0 then
			effPct = ((pts[ptCount] - pts[1]) / pts[1]) * 100
		end
		local hasPartialSpan = (ptCount >= 2 and ptCount < 7 and (trendPct == nil or (type(t7) == "table" and t7.hasFullWeek == false)))
		if effPct ~= nil then
			local arrow = (effPct > 0 and "+") or ""
			local hex = (effPct > 0 and palHex("hexPositive", "30d158"))
				or (effPct < 0 and palHex("hexDanger", "ff453a"))
				or palHex("hexInfo", "56d4e8")
			local txt = hasPartialSpan
				and string.format("%s%.1f%% (%d/7d)", arrow, effPct, ptCount)
				or string.format("%s%.1f%%", arrow, effPct)
			setTextCached(AHBuyTab.sparkTrendFs, hex .. txt .. "|r")
			spark._tipSummary = txt
		elseif ptCount >= 2 then
			local txt = string.format("%d/7d", math.min(7, ptCount))
			setTextCached(AHBuyTab.sparkTrendFs, palHex("hexMuted", "98989d") .. txt .. "|r")
			spark._tipSummary = txt
		else
			setTextCached(AHBuyTab.sparkTrendFs, palHex("hexMuted", "98989d") .. "No 7d data|r")
			spark._tipSummary = nil
		end

		if ptCount >= 2 then
			local minP, maxP = pts[1], pts[1]
			for i = 2, ptCount do
				if pts[i] < minP then minP = pts[i] end
				if pts[i] > maxP then maxP = pts[i] end
			end
			local span = maxP - minP
			local effSpan = math.max(span, maxP * 0.02)
			local midP = (minP + maxP) * 0.5
			local trendSign = (effPct ~= nil) and effPct or (pts[ptCount] - pts[1])
			local upCol = isLight and BUY_STATIC.sparkUpL or BUY_STATIC.sparkUp
			local dnCol = isLight and BUY_STATIC.sparkDnL or BUY_STATIC.sparkDn
			local flCol = isLight and BUY_STATIC.sparkFlL or BUY_STATIC.sparkFl
			local col = (trendSign > 0 and upCol) or (trendSign < 0 and dnCol) or flCol
			spark._trendDir = (trendSign > 0 and "up") or (trendSign < 0 and "down") or "flat"
			spark._minP = minP
			spark._maxP = maxP
			spark._pointMeta = meta
			spark._tipTitle = hasPartialSpan and string.format("Price Trend (%d/7d)", ptCount) or "7d Price Trend"
			spark.baseline:SetColorTexture(isLight and 0 or 1, isLight and 0 or 1, isLight and 0 or 1, isLight and 0.24 or 0.22)

			local useDaySlots = false
			local minSlotDay = nil
			if ptCount <= 7 then
				local maxDay = nil
				local allDays = true
				for i = 1, ptCount do
					local d = meta[i].day
					if d == nil then
						allDays = false
						break
					end
					if maxDay == nil or d > maxDay then maxDay = d end
				end
				if allDays and maxDay ~= nil then
					local anchorDay = (curDay and curDay >= maxDay) and curDay or maxDay
					minSlotDay = anchorDay - 6
					local okSpan = true
					for i = 1, ptCount do
						local d = meta[i].day
						if d < minSlotDay or d > anchorDay or (i > 1 and d <= meta[i - 1].day) then
							okSpan = false
							break
						end
					end
					useDaySlots = okSpan
				end
			end

			local gap = 2
			local slotCount = useDaySlots and 7 or ptCount
			local barW = math.min(10, math.max(3, math.floor((sw - gap * (slotCount - 1)) / slotCount)))
			local totalW = barW * slotCount + gap * (slotCount - 1)
			local startX = math.max(0, sw - totalW)
			for bi = 1, #spark.bars do
				local bar = spark.bars[bi]
				if bi <= ptCount then
					local norm = (effSpan > 0) and math.max(0, math.min(1, 0.5 + (pts[bi] - midP) / effSpan)) or 0.5
					local bh = math.max(3, math.floor(3 + norm * 22 + 0.5))
					local slotIdx = useDaySlots and (meta[bi].day - minSlotDay) or (bi - 1)
					local bx = startX + slotIdx * (barW + gap)
					meta[bi].cx = bx + barW * 0.5
					local bAlpha = (bi == ptCount) and (isLight and 1.0 or 0.95) or (isLight and 0.85 or 0.70)
					bar:ClearAllPoints()
					bar:SetPoint("BOTTOMLEFT", spark, "BOTTOMLEFT", bx, 2)
					bar:SetSize(barW, bh)
					bar:SetColorTexture(col[1], col[2], col[3], bAlpha)
					setShownCached(bar, true)
				else
					setShownCached(bar, false)
				end
			end
			setShownCached(spark, true)
		else
			spark._trendDir = nil
			spark._minP = nil
			spark._maxP = nil
			for bi = 1, #spark.bars do
				setShownCached(spark.bars[bi], false)
			end
			setShownCached(spark, false)
		end
	end

	renderSourceList = function(st, isLight, prefetchedItems)
		local eng = engine()
		if not (eng and AHBuyTab.sourceRows) then return end
		local items = prefetchedItems or eng.GetSourceItems() or BUY_STATIC.emptyTbl
		local vis = getVisibleRows(AHBuyTab.sourceListArea, SOURCE_ROW_H, SOURCE_VISIBLE_ROWS)
		local maxOff = math.max(0, #items - vis)
		if U.sourceScroll > maxOff then U.sourceScroll = maxOff end
		if U.sourceScroll < 0 then U.sourceScroll = 0 end
		AHBuyTab.sourceScrollBar:Update(U.sourceScroll, vis, #items, isLight)

		local skinKey = getSkinKey()
		local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
		local goldBorder = isLight and BUY_STATIC.goldBorderL or BUY_STATIC.goldBorderD
		local btnInactFill = isLight and BUY_STATIC.btnInactFillL or BUY_STATIC.btnInactFillD
		local btnInactText = isLight and BUY_STATIC.btnInactTextL or BUY_STATIC.btnInactTextD
		local btnActFill = isLight and BUY_STATIC.btnActFillL or BUY_STATIC.btnActFillD
		local btnActStroke = isLight and BUY_STATIC.btnActStrokeL or BUY_STATIC.btnActStrokeD
		for i = 1, #AHBuyTab.sourceBtns do
			local b = AHBuyTab.sourceBtns[i]
			local act = (st and st.source == b._srcKey)
			paintBtnCached(b, (act and "A:" or "I:") .. themeSig,
				act and btnActFill or btnInactFill,
				act and btnActStroke or goldBorder,
				act and BUY_STATIC.btnActText or btnInactText)
		end

		if st and st.source == "search" and eng.HasMoreBrowseResults and eng.HasMoreBrowseResults() then
			syncBtnStateAndPaint(AHBuyTab.loadMoreBtn, not st.browseLoadingMore, "lm:" .. themeSig, btnInactFill, goldBorder, btnInactText)
			setBtnTextCached(AHBuyTab.loadMoreBtn, st.browseLoadingMore and "Loading..." or "Load More Results...")
			setShownCached(AHBuyTab.loadMoreBtn, true)
		else
			setShownCached(AHBuyTab.loadMoreBtn, false)
		end

		if #items == 0 then
			local emptyTxt = (st and st.browsePending) and (palHex("hexInfo", "56d4e8") .. "Searching AH...|r")
				or (st and st.source == "cart" and (palHex("hexMuted", "98989d") .. "No Shopping Cart items.|r"))
				or (st and st.source == "watchlist" and (palHex("hexMuted", "98989d") .. "Watchlist is empty.|r"))
				or (st and st.source == "recent" and (palHex("hexMuted", "98989d") .. "No recent items yet.|r"))
				or (palHex("hexMuted", "98989d") .. "Search above to browse AH.|r")
			setTextCached(AHBuyTab.sourceEmptyFs, emptyTxt)
			setShownCached(AHBuyTab.sourceEmptyFs, true)
		else
			setShownCached(AHBuyTab.sourceEmptyFs, false)
		end

		local curRev = (ns.Theme and ns.Theme.GetCurrencyRevision and ns.Theme.GetCurrencyRevision()) or 0
		local selSig = st and st.selectedItemKeySig or ""
		local ensureMeta = eng.EnsureRowMeta

		for i = 1, SOURCE_VISIBLE_ROWS do
			local row = AHBuyTab.sourceRows[i]
			local entry = (i <= vis) and items[U.sourceScroll + i] or nil
			if entry then
				if not entry._metaResolved and type(ensureMeta) == "function" then
					ensureMeta(entry)
				end
				local isSel = (selSig ~= "" and entry.sig == selSig)
				local eSig = entry.sig or entry.itemID
				local eQual = entry.quality or 1
				row._entry = entry
				local dirty = row._sSig ~= eSig
					or row._sPrice ~= entry.minPrice
					or row._sName ~= entry.name
					or row._sQual ~= eQual
					or row._sIcon ~= entry.icon
					or row._sSel ~= isSel
					or row._sLight ~= isLight
					or row._sSkin ~= skinKey
					or row._sCurRev ~= curRev
				if dirty then
					row._lastRenderVer = (row._lastRenderVer or 0) + 1
					row._sSig = eSig
					row._sPrice = entry.minPrice
					row._sName = entry.name
					row._sQual = eQual
					row._sIcon = entry.icon
					row._sSel = isSel
					row._sLight = isLight
					row._sSkin = skinKey
					row._sCurRev = curRev
					local bgMode = isSel and 1 or (((i % 2) == 0) and 2 or 3)
					if row._bgMode ~= bgMode or row._bgLight ~= isLight then
						row._bgMode = bgMode
						row._bgLight = isLight
						if bgMode == 1 then
							row.bg:SetColorTexture(isLight and 0.00 or 0.08, isLight and 0.45 or 0.28, isLight and 0.22 or 0.18, isLight and 0.14 or 0.62)
						elseif bgMode == 2 then
							row.bg:SetColorTexture(isLight and 0 or 1, isLight and 0 or 1, isLight and 0 or 1, isLight and 0.03 or 0.03)
						else
							row.bg:SetColorTexture(0, 0, 0, 0)
						end
					end
					local iconTex = entry.icon or resolveIcon(entry.itemID)
					if row._lastIconTex ~= iconTex then
						row._lastIconTex = iconTex
						row.icon:SetTexture(iconTex)
					end
					local hex = getQualHex(eQual, isLight, skinKey)
					setTextCached(row.nameFs, hex .. tostring(entry.name or "Item") .. "|r")
					setTextCached(row.priceFs, (entry.minPrice and entry.minPrice > 0) and fmtMoney(entry.minPrice) or (palHex("hexMuted", "98989d") .. "-|r"))
				end
				setShownCached(row, true)
			else
				row._entry = nil
				row._sSig = nil
				setShownCached(row, false)
			end
		end
	end

	renderListingsList = function(st, isLight)
		local lArea = AHBuyTab.listingsArea
		if not lArea then return end
		local sel = st and st.selectedItem
		local isComm = (sel and sel.isCommodity == true) or false
		local arr = isComm and (st and st.commodityListings or BUY_STATIC.emptyTbl) or (st and st.itemListings or BUY_STATIC.emptyTbl)
		local vis = getVisibleRows(lArea, LISTING_ROW_H, LISTING_VISIBLE_ROWS)
		local maxOff = math.max(0, #arr - vis)
		if U.listingScroll > maxOff then U.listingScroll = maxOff end
		if U.listingScroll < 0 then U.listingScroll = 0 end
		local hasScroll = AHBuyTab.listingsScrollBar:Update(U.listingScroll, vis, #arr, isLight)
		local rPad = hasScroll and -9 or 0

		local rawW = (lArea.GetWidth and lArea:GetWidth()) or 0
		if rawW < 240 then rawW = 520 end
		local availW = math.max(320, math.floor(rawW + 0.5) - (hasScroll and 9 or 0))
		local lKey = (isComm and "C:" or "I:") .. tostring(availW) .. ":" .. tostring(vis)
		if lKey ~= U.lastListingLayoutKey then
			U.lastListingLayoutKey = lKey
			local hdr = AHBuyTab.listingsHdr
			if isComm then
				local w5, w3, w2 = 76, 72, 92
				local x5 = availW - w5 - 4
				local x3 = x5 - w3 - 8
				local x2 = x3 - w2 - 8
				local w1 = math.max(110, x2 - 14)
				AHBuyTab.listCol1:ClearAllPoints(); AHBuyTab.listCol1:SetPoint("LEFT", hdr, "LEFT", 6, 0); AHBuyTab.listCol1:SetWidth(w1); AHBuyTab.listCol1:SetText("Unit Price"); AHBuyTab.listCol1:Show()
				AHBuyTab.listCol2:ClearAllPoints(); AHBuyTab.listCol2:SetPoint("LEFT", hdr, "LEFT", x2, 0); AHBuyTab.listCol2:SetWidth(w2); AHBuyTab.listCol2:SetText("Avail (Buy)"); AHBuyTab.listCol2:Show()
				AHBuyTab.listCol3:ClearAllPoints(); AHBuyTab.listCol3:SetPoint("LEFT", hdr, "LEFT", x3, 0); AHBuyTab.listCol3:SetWidth(w3); AHBuyTab.listCol3:SetText("% Market"); AHBuyTab.listCol3:Show()
				AHBuyTab.listCol4:Hide()
				AHBuyTab.listCol5:ClearAllPoints(); AHBuyTab.listCol5:SetPoint("LEFT", hdr, "LEFT", x5, 0); AHBuyTab.listCol5:SetWidth(w5); AHBuyTab.listCol5:SetText("Tier"); AHBuyTab.listCol5:Show()
				for i = 1, LISTING_VISIBLE_ROWS do
					local lr = AHBuyTab.listingRows[i]
					lr._rIsComm = nil
					lr:ClearAllPoints()
					lr:SetPoint("TOPLEFT", lArea, "TOPLEFT", 0, -((i - 1) * LISTING_ROW_H))
					lr:SetPoint("TOPRIGHT", lArea, "TOPRIGHT", rPad, -((i - 1) * LISTING_ROW_H))
					lr.c1:ClearAllPoints(); lr.c1:SetPoint("LEFT", lr, "LEFT", 6, 0); lr.c1:SetWidth(w1)
					lr.c2:ClearAllPoints(); lr.c2:SetPoint("LEFT", lr, "LEFT", x2, 0); lr.c2:SetWidth(w2)
					lr.c3:ClearAllPoints(); lr.c3:SetPoint("LEFT", lr, "LEFT", x3, 0); lr.c3:SetWidth(w3)
					lr.c4:Hide()
					lr.c5:ClearAllPoints(); lr.c5:SetPoint("LEFT", lr, "LEFT", x5, 0); lr.c5:SetWidth(w5)
				end
			else
				local gap = (availW < 420) and 4 or 6
				local padL, padR = 6, 4
				local innerW = math.max(280, availW - padL - padR - gap * 4)
				local w5 = math.min(58, math.max(40, math.floor(innerW * 0.125)))
				local w4 = math.min(118, math.max(58, math.floor(innerW * 0.24)))
				local w3 = math.min(90, math.max(54, math.floor(innerW * 0.19)))
				local w2 = math.min(96, math.max(54, math.floor(innerW * 0.20)))
				local w1 = math.max(66, innerW - (w2 + w3 + w4 + w5))
				local x2 = padL + w1 + gap
				local x3 = x2 + w2 + gap
				local x4 = x3 + w3 + gap
				local x5 = x4 + w4 + gap
				AHBuyTab.listCol1:ClearAllPoints(); AHBuyTab.listCol1:SetPoint("LEFT", hdr, "LEFT", padL, 0); AHBuyTab.listCol1:SetWidth(w1); AHBuyTab.listCol1:SetText("Buyout"); AHBuyTab.listCol1:Show()
				AHBuyTab.listCol2:ClearAllPoints(); AHBuyTab.listCol2:SetPoint("LEFT", hdr, "LEFT", x2, 0); AHBuyTab.listCol2:SetWidth(w2); AHBuyTab.listCol2:SetText("Bid"); AHBuyTab.listCol2:Show()
				AHBuyTab.listCol3:ClearAllPoints(); AHBuyTab.listCol3:SetPoint("LEFT", hdr, "LEFT", x3, 0); AHBuyTab.listCol3:SetWidth(w3); AHBuyTab.listCol3:SetText("iLvl / Suffix"); AHBuyTab.listCol3:Show()
				AHBuyTab.listCol4:ClearAllPoints(); AHBuyTab.listCol4:SetPoint("LEFT", hdr, "LEFT", x4, 0); AHBuyTab.listCol4:SetWidth(w4); AHBuyTab.listCol4:SetText("Seller"); AHBuyTab.listCol4:Show()
				AHBuyTab.listCol5:ClearAllPoints(); AHBuyTab.listCol5:SetPoint("LEFT", hdr, "LEFT", x5, 0); AHBuyTab.listCol5:SetWidth(w5); AHBuyTab.listCol5:SetText("% Mkt"); AHBuyTab.listCol5:Show()
				for i = 1, LISTING_VISIBLE_ROWS do
					local lr = AHBuyTab.listingRows[i]
					lr._rIsComm = nil
					lr:ClearAllPoints()
					lr:SetPoint("TOPLEFT", lArea, "TOPLEFT", 0, -((i - 1) * LISTING_ROW_H))
					lr:SetPoint("TOPRIGHT", lArea, "TOPRIGHT", rPad, -((i - 1) * LISTING_ROW_H))
					lr.c1:ClearAllPoints(); lr.c1:SetPoint("LEFT", lr, "LEFT", padL, 0); lr.c1:SetWidth(w1)
					lr.c2:ClearAllPoints(); lr.c2:SetPoint("LEFT", lr, "LEFT", x2, 0); lr.c2:SetWidth(w2)
					lr.c3:ClearAllPoints(); lr.c3:SetPoint("LEFT", lr, "LEFT", x3, 0); lr.c3:SetWidth(w3)
					lr.c4:ClearAllPoints(); lr.c4:SetPoint("LEFT", lr, "LEFT", x4, 0); lr.c4:SetWidth(w4); lr.c4:Show()
					lr.c5:ClearAllPoints(); lr.c5:SetPoint("LEFT", lr, "LEFT", x5, 0); lr.c5:SetWidth(w5)
				end
			end
		end

		if st and st.pendingSearch and #arr == 0 then
			setTextCached(AHBuyTab.listingsEmptyFs, palHex("hexInfo", "56d4e8") .. "Scanning live AH...|r")
			setShownCached(AHBuyTab.listingsEmptyFs, true)
		elseif #arr == 0 then
			local msg = sel and "No live AH listings for this item" or "Search or select an item on the left"
			setTextCached(AHBuyTab.listingsEmptyFs, palHex("hexMuted", "98989d") .. msg .. "|r")
			setShownCached(AHBuyTab.listingsEmptyFs, true)
		else
			setShownCached(AHBuyTab.listingsEmptyFs, false)
		end

		local curRev = (ns.Theme and ns.Theme.GetCurrencyRevision and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = getSkinKey()
		local totalDepth = 0
		if isComm and #arr > 0 then
			totalDepth = arr[#arr].cumBuyableQty or 0
		end
		local depthBase = isLight and BUY_STATIC.depthLightBase or BUY_STATIC.depthDarkBase
		local depthSel = isLight and BUY_STATIC.depthLightSel or BUY_STATIC.depthDarkSel
		local mutedDash = palHex("hexMuted", "98989d") .. "-|r"
		local posHex = palHex("hexPositive", "30d158")
		local warnHex = palHex("hexWarning", "ff9230")
		local dangerHex = palHex("hexDanger", "ff453a")
		local txtHex = palHex("hexText", isLight and "1c1c1e" or "ffffff")
		local selAid = st and st.selectedAuctionID or 0

		for i = 1, LISTING_VISIBLE_ROWS do
			local lr = AHBuyTab.listingRows[i]
			local rec = (i <= vis) and arr[U.listingScroll + i] or nil
			if rec then
				lr._rec = rec
				local isSel, dirty
				if isComm then
					lr._tierIndex = rec.rowIndex
					lr._auctionID = nil
					isSel = (rec.selected == true)
					local isOwn = (rec.containsOwnerItem == true)
					dirty = lr._rIsComm ~= true
						or lr._rIdx ~= rec.rowIndex
						or lr._rPrice ~= rec.unitPrice
						or lr._rQty ~= rec.quantity
						or lr._rBuyQ ~= rec.buyableQty
						or lr._rNumOwn ~= rec.numOwnerItems
						or lr._rPct ~= rec.marketPct
						or lr._rOwn ~= isOwn
						or lr._rAlt ~= rec.ownAltName
						or lr._rSel ~= isSel
						or lr._rCum ~= (rec.cumBuyableQty or 0)
						or lr._rTotD ~= totalDepth
						or lr._rAvailW ~= availW
						or lr._rLight ~= isLight
						or lr._rSkin ~= skinKey
						or lr._rCurRev ~= curRev
					if dirty then
						lr._rIsComm = true
						lr._rIdx = rec.rowIndex
						lr._rPrice = rec.unitPrice
						lr._rQty = rec.quantity
						lr._rBuyQ = rec.buyableQty
						lr._rNumOwn = rec.numOwnerItems
						lr._rPct = rec.marketPct
						lr._rOwn = isOwn
						lr._rAlt = rec.ownAltName
						lr._rSel = isSel
						lr._rCum = rec.cumBuyableQty or 0
						lr._rTotD = totalDepth
						lr._rAvailW = availW
						lr._rLight = isLight
						lr._rSkin = skinKey
						lr._rCurRev = curRev
					end
				else
					lr._tierIndex = nil
					lr._auctionID = rec.auctionID
					isSel = (selAid == rec.auctionID)
					local isOwn = (rec.containsOwnerItem == true)
					local lotQty = math.max(1, math.floor(tonumber(rec.lotQty or rec.quantity) or 1))
					local bucketCount = math.max(1, math.floor(tonumber(rec.bucketCount) or 1))
					dirty = lr._rIsComm ~= false
						or lr._rAid ~= rec.auctionID
						or lr._rBuyout ~= rec.buyoutAmount
						or lr._rBid ~= rec.bidAmount
						or lr._rIlvl ~= rec.itemLevel
						or lr._rSuf ~= rec.suffix
						or lr._rLotQty ~= lotQty
						or lr._rBucketCount ~= bucketCount
						or lr._rSeller ~= rec.sellerText
						or lr._rPct ~= rec.marketPct
						or lr._rOwn ~= isOwn
						or lr._rAlt ~= rec.ownAltName
						or lr._rSel ~= isSel
						or lr._rLight ~= isLight
						or lr._rSkin ~= skinKey
						or lr._rCurRev ~= curRev
					if dirty then
						lr._rIsComm = false
						lr._rAid = rec.auctionID
						lr._rBuyout = rec.buyoutAmount
						lr._rBid = rec.bidAmount
						lr._rIlvl = rec.itemLevel
						lr._rSuf = rec.suffix
						lr._rLotQty = lotQty
						lr._rBucketCount = bucketCount
						lr._rSeller = rec.sellerText
						lr._rPct = rec.marketPct
						lr._rOwn = isOwn
						lr._rAlt = rec.ownAltName
						lr._rSel = isSel
						lr._rLight = isLight
						lr._rSkin = skinKey
						lr._rCurRev = curRev
					end
				end
				if dirty then
					lr._lastRenderVer = (lr._lastRenderVer or 0) + 1
					local bgMode = isSel and 1 or (((i % 2) == 0) and 2 or 3)
					if lr._bgMode ~= bgMode or lr._bgLight ~= isLight then
						lr._bgMode = bgMode
						lr._bgLight = isLight
						if bgMode == 1 then
							lr.bg:SetColorTexture(isLight and 0.00 or 0.06, isLight and 0.48 or 0.24, isLight and 0.18 or 0.14, isLight and 0.12 or 0.55)
						elseif bgMode == 2 then
							lr.bg:SetColorTexture(isLight and 0 or 1, isLight and 0 or 1, isLight and 0 or 1, isLight and 0.03 or 0.04)
						else
							lr.bg:SetColorTexture(0, 0, 0, 0)
						end
					end

					if isComm then
						local cumBuy = rec.cumBuyableQty or 0
						if totalDepth > 0 and cumBuy > 0 then
							local frac = math.max(0.03, math.min(1.0, cumBuy / totalDepth))
							local barW = math.max(4, math.floor(math.max(40, availW - 2) * frac + 0.5))
							if lr._lastBarW ~= barW then
								lr._lastBarW = barW
								lr.depthBar:SetWidth(barW)
							end
							if lr._dcSel ~= isSel or lr._dcLight ~= isLight then
								lr._dcSel = isSel
								lr._dcLight = isLight
								local dc = isSel and depthSel or depthBase
								lr.depthBar:SetColorTexture(dc[1], dc[2], dc[3], 0.12)
							end
							setShownCached(lr.depthBar, true)
							lr._depthFrac = frac
						else
							setShownCached(lr.depthBar, false)
							lr._depthFrac = nil
						end

						if lr._pPrice ~= rec.unitPrice or lr._pLight ~= isLight or lr._pSkin ~= skinKey or lr._pCurRev ~= curRev then
							lr._pPrice = rec.unitPrice
							lr._pLight = isLight
							lr._pSkin = skinKey
							lr._pCurRev = curRev
							lr.c1:SetText(fmtMoney(rec.unitPrice))
						end
						if (rec.numOwnerItems or 0) > 0 then
							setTextCached(lr.c2, txtHex .. tostring(rec.buyableQty) .. "/" .. tostring(rec.quantity) .. "|r")
						else
							setTextCached(lr.c2, txtHex .. tostring(rec.quantity) .. "|r")
						end
						if rec.marketPct then
							local pHex = (rec.marketPct <= 95 and posHex) or (rec.marketPct <= 110 and txtHex) or (rec.marketPct <= 135 and warnHex) or dangerHex
							setTextCached(lr.c3, pHex .. tostring(rec.marketPct) .. "%|r")
						else
							setTextCached(lr.c3, mutedDash)
						end
						if rec.containsOwnerItem and rec.buyableQty == 0 then
							setTextCached(lr.c5, posHex .. "Own|r")
						elseif rec.ownAltName then
							setTextCached(lr.c5, warnHex .. "Alt|r")
						elseif isSel then
							setTextCached(lr.c5, posHex .. "Selected|r")
						else
							setTextCached(lr.c5, mutedDash)
						end
					else
						setShownCached(lr.depthBar, false)
						lr._depthFrac = nil
						lr._pPrice = nil
						setTextCached(lr.c1, (rec.buyoutAmount and rec.buyoutAmount > 0) and fmtMoney(rec.buyoutAmount) or mutedDash)
						setTextCached(lr.c2, (rec.bidAmount and rec.bidAmount > 0) and fmtMoney(rec.bidAmount) or mutedDash)
						local lotQty = math.max(1, math.floor(tonumber(rec.lotQty or rec.quantity) or 1))
						local bucketCount = math.max(1, math.floor(tonumber(rec.bucketCount) or 1))
						local lvlStr = (rec.itemLevel and rec.itemLevel > 0) and ("i" .. tostring(rec.itemLevel)) or "-"
						if rec.suffix and rec.suffix ~= "" then
							lvlStr = lvlStr .. " " .. rec.suffix
						end
						if lotQty > 1 then
							lvlStr = (lvlStr == "-") and ("x" .. tostring(lotQty)) or (lvlStr .. " x" .. tostring(lotQty))
						end
						if bucketCount > 1 then
							lvlStr = (lvlStr == "-") and string.format("(%d avail)", bucketCount) or (lvlStr .. string.format(" (%d avail)", bucketCount))
						end
						setTextCached(lr.c3, txtHex .. lvlStr .. "|r")
						local sTag = tostring(rec.sellerText or "-")
						if rec.containsOwnerItem then
							setTextCached(lr.c4, posHex .. sTag .. " (Own)|r")
						elseif rec.ownAltName then
							setTextCached(lr.c4, warnHex .. sTag .. " (Alt)|r")
						else
							setTextCached(lr.c4, txtHex .. sTag .. "|r")
						end
						if rec.marketPct then
							local pHex = (rec.marketPct <= 95 and posHex) or (rec.marketPct <= 110 and txtHex) or (rec.marketPct <= 135 and warnHex) or dangerHex
							setTextCached(lr.c5, pHex .. tostring(rec.marketPct) .. "%|r")
						else
							setTextCached(lr.c5, mutedDash)
						end
					end
				end
				setShownCached(lr, true)
			else
				lr._rec = nil
				lr._tierIndex = nil
				lr._auctionID = nil
				lr._rIsComm = nil
				lr._depthFrac = nil
				setShownCached(lr.depthBar, false)
				setShownCached(lr, false)
			end
		end
	end

	renderCartList = function(st, isLight, prefetchedItems)
		local eng = engine()
		local items = prefetchedItems or ((eng and eng.GetSourceItems) and eng.GetSourceItems("cart") or BUY_STATIC.emptyTbl)
		setTextCached(AHBuyTab.cartHdrFs, palHex("hexText", isLight and "1c1c1e" or "ffffff") .. string.format("Shopping Cart (Read-Only): %d items|r", #items))
		local vis = getVisibleRows(AHBuyTab.cartArea, CART_ROW_H, CART_VISIBLE_ROWS)
		local maxOff = math.max(0, #items - vis)
		if U.cartScroll > maxOff then U.cartScroll = maxOff end
		if U.cartScroll < 0 then U.cartScroll = 0 end
		if AHBuyTab.cartScrollBar then
			AHBuyTab.cartScrollBar:Update(U.cartScroll, vis, #items, isLight)
		end
		setShownCached(AHBuyTab.cartEmptyFs, #items == 0)
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = getSkinKey()
		local ensureMeta = eng and eng.EnsureRowMeta
		for i = 1, CART_VISIBLE_ROWS do
			local cr = AHBuyTab.cartRows[i]
			local entry = (i <= vis) and items[U.cartScroll + i] or nil
			if entry then
				if not entry._metaResolved and type(ensureMeta) == "function" then
					ensureMeta(entry)
				end
				local cQual = entry.quality or 1
				local cRem = entry.remaining or entry.needed or 1
				cr._entry = entry
				local dirty = cr._cId ~= entry.itemID
					or cr._cRem ~= cRem
					or cr._cTarget ~= entry.targetUnit
					or cr._cName ~= entry.name
					or cr._cQual ~= cQual
					or cr._cIcon ~= entry.icon
					or cr._cLight ~= isLight
					or cr._cSkin ~= skinKey
					or cr._cCurRev ~= curRev
				if dirty then
					cr._lastRenderVer = (cr._lastRenderVer or 0) + 1
					cr._cId = entry.itemID
					cr._cRem = cRem
					cr._cTarget = entry.targetUnit
					cr._cName = entry.name
					cr._cQual = cQual
					cr._cIcon = entry.icon
					cr._cLight = isLight
					cr._cSkin = skinKey
					cr._cCurRev = curRev
					cr.bg:SetColorTexture(isLight and 0 or 1, isLight and 0 or 1, isLight and 0 or 1, (i % 2 == 0) and (isLight and 0.04 or 0.03) or 0)
					cr.icon:SetTexture(entry.icon or resolveIcon(entry.itemID))
					local hex = getQualHex(cQual, isLight, skinKey)
					cr.nameFs:SetText(hex .. tostring(entry.name or "Item") .. "|r")
					cr.qtyFs:SetText(palHex("hexSecondary", "d4d0c8") .. string.format("Need %d|r", cRem))
					cr.priceFs:SetText((entry.targetUnit and entry.targetUnit > 0) and fmtMoney(entry.targetUnit) or (palHex("hexMuted", "98989d") .. "-|r"))
				end
				setShownCached(cr, true)
			else
				cr._entry = nil
				cr._cId = nil
				setShownCached(cr, false)
			end
		end
	end

	renderHistoryList = function(st, isLight)
		local sel = st and st.selectedItem
		local id = sel and tonumber(sel.itemID) or 0
		local epoch = (ns.GetPriceDataRevision and tonumber(ns.GetPriceDataRevision())) or tonumber(ns.priceCacheEpoch) or 0
		local hKey = tostring(id) .. ":" .. tostring(epoch)
		if hKey ~= U.lastHistoryKey then
			U.lastHistoryKey = hKey
			U.historyScroll = 0
			local rows = {}
			local t7 = (id > 0 and ns.MarketScan and ns.MarketScan.GetItemTrend7d) and ns.MarketScan.GetItemTrend7d(id) or nil
			local nowSec = (type(_G.time) == "function" and _G.time()) or 0
			local curDay = math.floor(nowSec / 86400)
			if type(t7) == "table" and type(t7.points) == "table" then
				local defSrc = (t7.source == "merged") and "live" or (t7.source or "7d")
				for idx = #t7.points, 1, -1 do
					local pt = t7.points[idx]
					if type(pt) == "table" and tonumber(pt.price) and tonumber(pt.price) > 0 then
						local dNum = tonumber(pt.d) and math.floor(pt.d) or curDay
						local diff = curDay - dNum
						rows[#rows + 1] = {
							when = (diff == 0) and "Today" or (diff > 0 and string.format("-%dd", diff) or ("Day " .. tostring(dNum))),
							price = tonumber(pt.price),
							qty = math.max(0, math.floor(tonumber(pt.qty) or 0)),
							vel = tonumber(pt.salesPerDay),
							source = tostring(pt.source or defSrc),
						}
					end
				end
			end
			if #rows == 0 and id > 0 and ns.MarketScan and type(ns.MarketScan.GetItemTrend24h) == "function" then
				local t24 = ns.MarketScan.GetItemTrend24h(id)
				if type(t24) == "table" and type(t24.points) == "table" then
					local defSrc24 = (t24.source == "merged") and "live" or (t24.source or "24h")
					local curHour = tonumber(t24.curHour) and math.floor(t24.curHour) or math.floor(nowSec / 3600)
					for idx = #t24.points, 1, -1 do
						local pt = t24.points[idx]
						if type(pt) == "table" and tonumber(pt.price) and tonumber(pt.price) > 0 then
							local hNum = tonumber(pt.h) and math.floor(pt.h) or curHour
							local diffH = curHour - hNum
							rows[#rows + 1] = {
								when = (diffH == 0) and "Now" or (diffH > 0 and string.format("-%dh", diffH) or string.format("H%d", hNum)),
								price = tonumber(pt.price),
								qty = math.max(0, math.floor(tonumber(pt.qty) or 0)),
								vel = tonumber(pt.salesPerDay),
								source = tostring(pt.source or defSrc24),
							}
						end
					end
				end
			end
			U.historyRows = rows
		end

		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = getSkinKey()
		local nameTxt = sel and tostring(sel.name or "Selected Item") or "Selected Item"
		local mktRef = st and st.marketRef or nil
		local dailySold = st and st.dailySold or nil
		if U.lastHistSumName ~= nameTxt or U.lastHistSumMkt ~= mktRef or U.lastHistSumVel ~= dailySold
			or U.lastHistSumLight ~= isLight or U.lastHistSumSkin ~= skinKey or U.lastHistSumCurRev ~= curRev then
			U.lastHistSumName = nameTxt
			U.lastHistSumMkt = mktRef
			U.lastHistSumVel = dailySold
			U.lastHistSumLight = isLight
			U.lastHistSumSkin = skinKey
			U.lastHistSumCurRev = curRev
			local curTxt = (mktRef and mktRef > 0) and fmtMoney(mktRef) or "N/A"
			local velTxt = dailySold and string.format("%.1f/d", dailySold) or "-"
			setTextCached(AHBuyTab.historySummaryFs, palHex("hexText", isLight and "1c1c1e" or "ffffff") .. string.format("%s  |  Market: %s  |  Sales: %s|r", nameTxt, curTxt, velTxt))
		end

		local rows = U.historyRows
		local vis = getVisibleRows(AHBuyTab.historyArea, HISTORY_ROW_H, HISTORY_VISIBLE_ROWS)
		local maxOff = math.max(0, #rows - vis)
		if U.historyScroll > maxOff then U.historyScroll = maxOff end
		if U.historyScroll < 0 then U.historyScroll = 0 end
		local hasHScroll = false
		if AHBuyTab.historyScrollBar then
			hasHScroll = AHBuyTab.historyScrollBar:Update(U.historyScroll, vis, #rows, isLight) == true
		end
		local hArea = AHBuyTab.historyArea
		local rawHW = (hArea and hArea.GetWidth and hArea:GetWidth()) or 0
		if rawHW < 240 then rawHW = 500 end
		local availHW = math.max(300, math.floor(rawHW + 0.5) - (hasHScroll and 9 or 0))
		local hLayoutKey = tostring(availHW) .. ":" .. tostring(hasHScroll)
		if hLayoutKey ~= U.lastHistoryLayoutKey then
			U.lastHistoryLayoutKey = hLayoutKey
			local gap = (availHW < 420) and 4 or 6
			local padL, padR = 4, 4
			local innerW = math.max(260, availHW - padL - padR - gap * 4)
			local w1 = math.min(72, math.max(46, math.floor(innerW * 0.14)))
			local w3 = math.min(76, math.max(48, math.floor(innerW * 0.16)))
			local w4 = math.min(94, math.max(54, math.floor(innerW * 0.19)))
			local w5 = math.min(72, math.max(46, math.floor(innerW * 0.15)))
			local w2 = math.max(66, innerW - (w1 + w3 + w4 + w5))
			local x1 = padL
			local x2 = x1 + w1 + gap
			local x3 = x2 + w2 + gap
			local x4 = x3 + w3 + gap
			local x5 = x4 + w4 + gap
			local hdr = AHBuyTab.historyHdr
			if hdr and AHBuyTab.histCol1 then
				AHBuyTab.histCol1:ClearAllPoints(); AHBuyTab.histCol1:SetPoint("LEFT", hdr, "LEFT", x1, 0); AHBuyTab.histCol1:SetWidth(w1)
				AHBuyTab.histCol2:ClearAllPoints(); AHBuyTab.histCol2:SetPoint("LEFT", hdr, "LEFT", x2, 0); AHBuyTab.histCol2:SetWidth(w2)
				AHBuyTab.histCol3:ClearAllPoints(); AHBuyTab.histCol3:SetPoint("LEFT", hdr, "LEFT", x3, 0); AHBuyTab.histCol3:SetWidth(w3)
				AHBuyTab.histCol4:ClearAllPoints(); AHBuyTab.histCol4:SetPoint("LEFT", hdr, "LEFT", x4, 0); AHBuyTab.histCol4:SetWidth(w4)
				AHBuyTab.histCol5:ClearAllPoints(); AHBuyTab.histCol5:SetPoint("LEFT", hdr, "LEFT", x5, 0); AHBuyTab.histCol5:SetWidth(w5)
			end
			for i = 1, HISTORY_VISIBLE_ROWS do
				local hr = AHBuyTab.historyRows[i]
				if hr then
					hr.c1:ClearAllPoints(); hr.c1:SetPoint("LEFT", hr, "LEFT", x1, 0); hr.c1:SetWidth(w1)
					hr.c2:ClearAllPoints(); hr.c2:SetPoint("LEFT", hr, "LEFT", x2, 0); hr.c2:SetWidth(w2)
					hr.c3:ClearAllPoints(); hr.c3:SetPoint("LEFT", hr, "LEFT", x3, 0); hr.c3:SetWidth(w3)
					hr.c4:ClearAllPoints(); hr.c4:SetPoint("LEFT", hr, "LEFT", x4, 0); hr.c4:SetWidth(w4)
					hr.c5:ClearAllPoints(); hr.c5:SetPoint("LEFT", hr, "LEFT", x5, 0); hr.c5:SetWidth(w5)
				end
			end
		end
		if #rows == 0 then
			setTextCached(AHBuyTab.historyEmptyFs, palHex("hexMuted", "98989d") .. "No price history recorded for this item yet.|r")
			setShownCached(AHBuyTab.historyEmptyFs, true)
		else
			setShownCached(AHBuyTab.historyEmptyFs, false)
		end
		for i = 1, HISTORY_VISIBLE_ROWS do
			local hr = AHBuyTab.historyRows[i]
			local rec = (i <= vis) and rows[U.historyScroll + i] or nil
			if rec then
				local dirty = hr._hKey ~= hKey
					or hr._hScroll ~= U.historyScroll
					or hr._hPrice ~= rec.price
					or hr._hLight ~= isLight
					or hr._hSkin ~= skinKey
					or hr._hCurRev ~= curRev
				if dirty then
					hr._lastRenderVer = (hr._lastRenderVer or 0) + 1
					hr._hKey = hKey
					hr._hScroll = U.historyScroll
					hr._hPrice = rec.price
					hr._hLight = isLight
					hr._hSkin = skinKey
					hr._hCurRev = curRev
					hr.bg:SetColorTexture(isLight and 0 or 1, isLight and 0 or 1, isLight and 0 or 1, (i % 2 == 0) and (isLight and 0.04 or 0.03) or 0)
					hr.c1:SetText(palHex("hexText", isLight and "1c1c1e" or "ffffff") .. tostring(rec.when) .. "|r")
					hr.c2:SetText(fmtMoney(rec.price))
					hr.c3:SetText(palHex("hexSecondary", "d4d0c8") .. string.format("Qty: %d|r", rec.qty or 0))
					hr.c4:SetText(palHex("hexSecondary", "d4d0c8") .. ((rec.vel and rec.vel >= 0) and string.format("%.1f / d|r", rec.vel) or "-|r"))
					hr.c5:SetText(palHex("hexMuted", "98989d") .. tostring(rec.source or "") .. "|r")
				end
				setShownCached(hr, true)
			else
				hr._hKey = nil
				setShownCached(hr, false)
			end
		end
	end

	-----------------------------------------------------------------------------------------------
	-- Public Tab Lifecycle & Navigation API
	-----------------------------------------------------------------------------------------------
	function AHBuyTab.SetSubTab(key)
		if key ~= "listings" and key ~= "cart" and key ~= "history" then return false end
		U.activeSubTab = key
		AHBuyTab.activeSubTab = key
		AHBuyTab.Render()
		return true
	end

	local function installBuyLifecycleHooks(tabFrame)
		if not (tabFrame and tabFrame.HookScript) or tabFrame._mmBuyHooksInstalled then return end
		tabFrame._mmBuyHooksInstalled = true
		tabFrame:HookScript("OnShow", function()
			U.didOnShowActivate = true
			local eng = engine()
			if eng and eng.Activate then
				eng.Activate(true)
			else
				AHBuyTab.Render()
				AHBuyTab.SyncSpaceBinding()
			end
		end)
		tabFrame:HookScript("OnHide", function()
			clearInputFocus()
			local eng = engine()
			if eng and eng.Deactivate then eng.Deactivate() end
			AHBuyTab.SyncSpaceBinding(true)
		end)
	end

	function AHBuyTab.AttachEmbedded(containerFrame)
		if not U.initialized then buildUI() end
		local tabFrame = U.tabFrame
		if not (tabFrame and containerFrame) then return tabFrame end
		installBuyLifecycleHooks(tabFrame)
		local prevParent = tabFrame.GetParent and tabFrame:GetParent() or nil
		if prevParent ~= containerFrame then
			if tabFrame.SetParent then tabFrame:SetParent(containerFrame) end
			U.lastTopBarW = -1
			U.lastListingLayoutKey = nil
		end
		if tabFrame.SetFrameLevel and containerFrame.GetFrameLevel then
			tabFrame:SetFrameLevel((containerFrame:GetFrameLevel() or 1) + 2)
		end
		tabFrame:ClearAllPoints()
		tabFrame:SetAllPoints(containerFrame)
		return tabFrame
	end

	function AHBuyTab.ActivateEmbedded()
		if not U.initialized then buildUI() end
		if not U.didOnShowActivate then
			local eng = engine()
			if eng and eng.Activate then
				eng.Activate(true)
				if not AHBuyTab.IsShown() then
					AHBuyTab.Render()
					AHBuyTab.SyncSpaceBinding()
				end
			else
				AHBuyTab.Render()
				AHBuyTab.SyncSpaceBinding()
			end
		end
		U.didOnShowActivate = false
		return true
	end

	function AHBuyTab.EnsureAttached()
		if not U.initialized then buildUI() end
		local ahf = _G.AuctionHouseFrame
		if not ahf then return false end
		local ahIsFrame = isWidgetFrame(ahf)
		local tabFrame = U.tabFrame
		if isHostAHFull() then
			local ch = chrome()
			local lib = ch and type(ch.EnsureLibAHTab) == "function" and ch.EnsureLibAHTab() or nil
			if lib then
				local prevParent = tabFrame and tabFrame.GetParent and tabFrame:GetParent() or nil
				if U.attachedHost ~= ahf or U.attachedLib ~= lib or not lib:DoesIDExist(BUY_TAB_ID) or prevParent ~= ahf then
					U.attachedHost = ahf
					U.attachedLib = lib
					if ahIsFrame then
						if tabFrame.SetParent then tabFrame:SetParent(ahf) end
						if tabFrame.SetFrameLevel and ahf.GetFrameLevel then
							tabFrame:SetFrameLevel((ahf:GetFrameLevel() or 1) + 5)
						end
					end
					tabFrame:ClearAllPoints()
					tabFrame:SetPoint("TOPLEFT", ahf, "TOPLEFT", 6, -24)
					tabFrame:SetPoint("BOTTOMRIGHT", ahf, "BOTTOMRIGHT", -6, 28)
					U.lastTopBarW = -1
					U.lastListingLayoutKey = nil
					if not lib:DoesIDExist(BUY_TAB_ID) then
						lib:CreateTab(BUY_TAB_ID, tabFrame, BUY_TAB_LABEL, BUY_TAB_HEADER)
					end
					U.tabBtn = (lib.GetButton and lib:GetButton(BUY_TAB_ID)) or _G["LibAHFrame-1.0-" .. BUY_TAB_ID]
					AHBuyTab.tabButton = U.tabBtn
					installBuyLifecycleHooks(tabFrame)
				end
				if U.tabBtn and U.tabBtn.Show then U.tabBtn:Show() end
				if ns.app and ns.app.ensureAuctionHouseMMTab then ns.app.ensureAuctionHouseMMTab() end
				return true
			end
		end
		-- Lightweight mock / non-Tabs AuctionHouseFrame fallback
		if ahIsFrame then
			if tabFrame.SetParent then tabFrame:SetParent(ahf) end
			if tabFrame.SetFrameLevel and ahf.GetFrameLevel then
				tabFrame:SetFrameLevel((ahf:GetFrameLevel() or 1) + 5)
			end
		end
		tabFrame:ClearAllPoints()
		tabFrame:SetPoint("TOPLEFT", ahIsFrame and ahf or _G.UIParent, "TOPLEFT", 6, -24)
		tabFrame:SetPoint("BOTTOMRIGHT", ahIsFrame and ahf or _G.UIParent, "BOTTOMRIGHT", -6, 28)
		U.lastTopBarW = -1
		U.lastListingLayoutKey = nil
		if not U.tabBtn then
			local btnParent = ahIsFrame and ahf or _G.UIParent
			U.tabBtn = _G.CreateFrame("Button", "LibAHFrame-1.0-" .. BUY_TAB_ID, btnParent)
			U.tabBtn:SetSize(80, 28)
			U.tabBtn:SetText(BUY_TAB_LABEL)
			U.tabBtn:SetScript("OnClick", function()
				AHBuyTab.SelectTab()
			end)
			AHBuyTab.tabButton = U.tabBtn
		end
		if U.tabBtn and U.tabBtn.Show then U.tabBtn:Show() end
		if ns.app and ns.app.ensureAuctionHouseMMTab then ns.app.ensureAuctionHouseMMTab() end
		return true
	end

	function AHBuyTab.SelectTab()
		local ch = chrome()
		local mode = (ch and ch.GetAHTabsMode and ch.GetAHTabsMode()) or "full"
		if mode == "short" and ch and ch.OpenHubSubView then
			return ch.OpenHubSubView("buy")
		elseif mode == "none" then
			return false
		end
		AHBuyTab.EnsureAttached()
		local ahf = _G.AuctionHouseFrame
		U.didOnShowActivate = false
		if isHostAHFull() and U.attachedLib and U.attachedLib.SetSelected and U.attachedLib:DoesIDExist(BUY_TAB_ID) then
			U.attachedLib:SetSelected(BUY_TAB_ID)
		else
			if ahf and ahf.SetDisplayMode then ahf:SetDisplayMode({}) end
			if U.tabFrame then U.tabFrame:Show() end
		end
		if not U.didOnShowActivate then
			local eng = engine()
			if eng and eng.Activate then
				eng.Activate(true)
				if not AHBuyTab.IsShown() then
					AHBuyTab.Render()
					AHBuyTab.SyncSpaceBinding()
				end
			else
				AHBuyTab.Render()
				AHBuyTab.SyncSpaceBinding()
			end
		end
		U.didOnShowActivate = false
		return true
	end

	function AHBuyTab.HideTab()
		clearInputFocus()
		local eng = engine()
		if eng and eng.Deactivate then eng.Deactivate() end
		if U.tabFrame and U.tabFrame:IsShown() then
			U.tabFrame:Hide()
		end
		AHBuyTab.SyncSpaceBinding(true)
	end

	function AHBuyTab.OnAuctionHouseClosed()
		U.lastHistoryKey = nil
		U.historyRows = BUY_STATIC.emptyTbl
		local eng = engine()
		if eng and eng.OnAuctionHouseClosed then eng.OnAuctionHouseClosed() end
		AHBuyTab.HideTab()
	end

	local IMMEDIATE_OPTS = { immediate = true }

	function AHBuyTab.SearchItem(itemIDOrName)
		if not U.initialized then buildUI() end
		if isAHOpenSafe() and not AHBuyTab.IsShown() then
			AHBuyTab.SelectTab()
		end
		local eng = engine()
		if not eng then return false end
		if type(itemIDOrName) == "number" and itemIDOrName > 0 then
			local ok = eng.SelectItem(itemIDOrName, IMMEDIATE_OPTS)
			local st = eng.GetState()
			if AHBuyTab.searchBox and st and st.selectedItem and st.selectedItem.name then
				AHBuyTab.searchBox:SetText(st.selectedItem.name)
			end
			if not AHBuyTab.IsShown() then
				AHBuyTab.Render()
				AHBuyTab.SyncSpaceBinding()
			end
			return ok
		elseif type(itemIDOrName) == "string" and itemIDOrName ~= "" then
			if AHBuyTab.searchBox then AHBuyTab.searchBox:SetText(itemIDOrName) end
			local ok = eng.SearchBrowse(itemIDOrName, IMMEDIATE_OPTS)
			if not AHBuyTab.IsShown() then
				AHBuyTab.Render()
				AHBuyTab.SyncSpaceBinding()
			end
			return ok
		end
		return false
	end

	function AHBuyTab.RefreshCurrency()
		if not U.initialized then return end
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		if U.lastRenderedCurRev == curRev and not (U.tabFrame and U.tabFrame._mmRenderDirty) then
			return
		end
		AHBuyTab.Render()
	end

	function AHBuyTab.OnStateUpdated()
		if not U.initialized then return end
		if AHBuyTab.IsShown() then
			AHBuyTab.Render()
			AHBuyTab.SyncSpaceBinding()
		elseif U.tabFrame then
			U.tabFrame._mmRenderDirty = true
		end
	end

	-----------------------------------------------------------------------------------------------
	-- Main Render Pass (Zero Runtime Frame Allocations)
	-----------------------------------------------------------------------------------------------
	function AHBuyTab.Render()
		if not U.initialized then buildUI() end
		if not U.tabFrame then return end
		U.tabFrame._mmRenderDirty = false

		local eng = engine()
		local st = eng and eng.GetState and eng.GetState() or BUY_STATIC.emptyTbl
		local sel = st.selectedItem
		local isComm = (sel and sel.isCommodity == true) or false
		local isLight = isLightTheme()
		local ch = chrome()
		local curRev = (ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" and ns.Theme.GetCurrencyRevision()) or 0
		local skinKey = getSkinKey()
		local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)
		local fmtSig = themeSig .. ":" .. tostring(curRev)
		U.lastRenderedCurRev = curRev

		local goldBorder = isLight and BUY_STATIC.goldBorderL or BUY_STATIC.goldBorderD
		local btnInactFill = isLight and BUY_STATIC.btnInactFillL or BUY_STATIC.btnInactFillD
		local btnInactText = isLight and BUY_STATIC.btnInactTextL or BUY_STATIC.btnInactTextD

		paintStaticChrome(isLight)
		layoutTopBar()

		-- Always-shown zero-shift notice banner
		if ch and type(ch.PaintNoticeBanner) == "function" then
			ch.PaintNoticeBanner(AHBuyTab.noticeBar, AHBuyTab.noticeFs, st.notice, st.noticeKind, isLight)
		elseif AHBuyTab.noticeFs then
			setTextCached(AHBuyTab.noticeFs, tostring(st.notice or "Waiting for first action..."))
		end

		-- Compute current unit/total cost & vs market % ONCE and reuse in GetPrimaryAction
		local unitCost, totalCost, commCost = nil, nil, nil
		if sel then
			if isComm then
				if st.quote and st.quote.quotedTotal and st.quote.quotedTotal > 0 then
					totalCost = st.quote.quotedTotal
					local qQty = math.max(1, math.floor(tonumber(st.quote.qty) or 1))
					if qQty > 1 then
						unitCost = math.ceil(totalCost / qQty)
					else
						unitCost = st.quote.quotedAvgUnit or st.quote.quotedUnit or totalCost
					end
				elseif st.quote and st.quote.quotedUnit and st.quote.quotedTotal then
					unitCost = st.quote.quotedUnit
					totalCost = st.quote.quotedTotal
				else
					commCost = eng and eng.GetCommodityCost and eng.GetCommodityCost()
					if commCost and commCost.filledQty > 0 then
						unitCost = commCost.unitPrice
						totalCost = commCost.totalPrice
					end
				end
			else
				local a = eng and eng.GetSelectedItemAuction and eng.GetSelectedItemAuction()
				if a and a.buyoutAmount and a.buyoutAmount > 0 then
					local lotQty = math.max(1, math.floor(tonumber(a.lotQty) or tonumber(a.quantity) or 1))
					unitCost = (a.unitPrice and a.unitPrice > 0) and a.unitPrice or math.ceil(a.buyoutAmount / lotQty)
					totalCost = a.buyoutAmount
				end
			end
		end
		local vsMktPct = (unitCost and unitCost > 0 and st.marketRef and st.marketRef > 0)
			and math.floor((unitCost / st.marketRef) * 100 + 0.5) or nil

		-- Zone 1: Selected Item Card
		local stk = st.stock or BUY_STATIC.emptyTbl
		local vendCheaper = (st.vendorAlert and st.vendorAlert.isCheaper == true) or false
		local z1Sig
		if sel then
			z1Sig = tostring(sel.sig or sel.itemID) .. ":" .. tostring(sel.name or "")
				.. ":" .. tostring(sel.icon or "") .. ":" .. tostring(sel.quality or 1)
				.. ":" .. tostring(vsMktPct or -1) .. ":" .. (vendCheaper and "1" or "0")
				.. ":" .. tostring(stk.bags or 0) .. ":" .. tostring(stk.altsTotal or 0) .. ":" .. tostring(stk.total or 0)
				.. ":" .. (isComm and "C" or "I") .. ":" .. themeSig
		else
			z1Sig = "none:" .. themeSig
		end
		if U.lastZ1Sig ~= z1Sig then
			U.lastZ1Sig = z1Sig
			if sel then
				local iconTex = sel.icon or resolveIcon(sel.itemID)
				if U.lastZ1Icon ~= iconTex then
					U.lastZ1Icon = iconTex
					AHBuyTab.iconBtn.tex:SetTexture(iconTex)
				end
				local r, g, b = getQualityRGB(sel.quality)
				local hex = getQualHex(sel.quality, isLight, skinKey)
				setTextCached(AHBuyTab.itemNameFs, hex .. tostring(sel.name or "Item") .. "|r")
				if AHBuyTab.iconBtn.qualRing then
					if (not isLight) and (sel.quality or 1) >= 2 then
						AHBuyTab.iconBtn.qualRing:SetStroke(r, g, b, 0.72)
						AHBuyTab.iconBtn.qualRing:SetShown(true)
					else
						AHBuyTab.iconBtn.qualRing:SetShown(false)
					end
				end
				if vsMktPct then
					local pHex = (vsMktPct <= 95 and palHex("hexPositive", "30d158"))
						or (vsMktPct <= 110 and palHex("hexInfo", "56d4e8"))
						or (vsMktPct <= 135 and palHex("hexWarning", "ff9230"))
						or palHex("hexDanger", "ff453a")
					setTextCached(AHBuyTab.mktPctFs, pHex .. tostring(vsMktPct) .. "% Mkt|r")
					setShownCached(AHBuyTab.mktPctPill, true)
				else
					setShownCached(AHBuyTab.mktPctPill, false)
				end
				setShownCached(AHBuyTab.vendorPill, vendCheaper)
				setTextCached(AHBuyTab.stockFs, palHex("hexSecondary", "d4d0c8") .. string.format(
					"Bags: %d  |  Alts: %d  |  Total: %d|r",
					tonumber(stk.bags) or 0,
					tonumber(stk.altsTotal) or 0,
					tonumber(stk.total) or 0
				))
				local buyKindTag
				if isComm then
					buyKindTag = "Commodity"
				else
					local cid = sel.classID
					if not cid and sel.itemID and _G.C_Item and _G.C_Item.GetItemInfoInstant then
						local okI, _, _, _, _, _, instCid = pcall(_G.C_Item.GetItemInfoInstant, sel.itemLink or sel.itemID)
						if okI and type(instCid) == "number" then cid = instCid end
					end
					local isPet = (cid == 17) or (type(sel.itemLink) == "string" and sel.itemLink:find("battlepet:", 1, true) ~= nil)
					if isPet then
						buyKindTag = "Battle Pet"
					elseif cid == 2 or cid == 4 then
						buyKindTag = "Equipment"
					else
						buyKindTag = "Item"
					end
				end
				setTextCached(AHBuyTab.itemMetaFs, palHex("hexMuted", "98989d") .. buyKindTag .. "|r")
			else
				local qIcon = resolveIcon(nil)
				if U.lastZ1Icon ~= qIcon then
					U.lastZ1Icon = qIcon
					AHBuyTab.iconBtn.tex:SetTexture(qIcon)
				end
				if AHBuyTab.iconBtn.qualRing then AHBuyTab.iconBtn.qualRing:SetShown(false) end
				setTextCached(AHBuyTab.itemNameFs, palHex("hexMuted", "98989d") .. "No Item Selected|r")
				setShownCached(AHBuyTab.mktPctPill, false)
				setShownCached(AHBuyTab.vendorPill, false)
				setTextCached(AHBuyTab.stockFs, palHex("hexMuted", "98989d") .. "Search or pick an item from the left.|r")
				setTextCached(AHBuyTab.itemMetaFs, "")
			end
		end
		local chMode = (chrome() and type(chrome().GetAHTabsMode) == "function" and chrome().GetAHTabsMode())
			or (_G.MerchantMasterDB and _G.MerchantMasterDB.ahTabsMode)
			or "full"
		local inBagsCount = tonumber(stk.bags) or 0
		local openSellEn = (sel ~= nil and inBagsCount > 0 and chMode ~= "none")
		if not sel then
			AHBuyTab.openSellBtn._disabledReason = "Select an item first."
		elseif chMode == "none" then
			AHBuyTab.openSellBtn._disabledReason = "MM Sell tab is disabled in Settings (AH Tabs Mode: None)."
		elseif inBagsCount <= 0 then
			AHBuyTab.openSellBtn._disabledReason = "You have 0 of this item in your bags to sell."
		else
			AHBuyTab.openSellBtn._disabledReason = nil
		end
		syncBtnStateAndPaint(AHBuyTab.openSellBtn, openSellEn, "inact:" .. themeSig, btnInactFill, goldBorder, btnInactText)

		-- Zone 2: Search, Qty, Quick-Qty Pills, Intel, Primary CTA
		paintBtnCached(AHBuyTab.searchBtn, "inact:" .. themeSig, btnInactFill, goldBorder, btnInactText)
		if isComm then
			setShownCached(AHBuyTab.qtyRow, true)
			setShownCached(AHBuyTab.quickQtyRow, true)
			if not (AHBuyTab.qtyBox.HasFocus and AHBuyTab.qtyBox:HasFocus()) then
				local wantQty = tostring(st.selectedQty or 0)
				if (AHBuyTab.qtyBox:GetText() or "") ~= wantQty then
					U.suppressQtyCommit = true
					AHBuyTab.qtyBox:SetText(wantQty)
					U.suppressQtyCommit = false
				end
			end
			local maxBuyQty = tonumber(st.totalBuyableQty) or 0
			if U.lastMaxQtyVal ~= maxBuyQty or U.lastMaxQtyLight ~= isLight or U.lastMaxQtySkin ~= skinKey then
				U.lastMaxQtyVal = maxBuyQty
				U.lastMaxQtyLight = isLight
				U.lastMaxQtySkin = skinKey
				setTextCached(AHBuyTab.maxQtyFs, palHex("hexMuted", "98989d") .. string.format("(max %d buyable)|r", maxBuyQty))
			end
			local hasBuyable = (st.totalBuyableQty or 0) > 0
			local qbPaintSig = "inact:" .. themeSig
			for i = 1, #AHBuyTab.quickQtyBtns do
				local qb = AHBuyTab.quickQtyBtns[i]
				syncBtnStateAndPaint(qb, hasBuyable, qbPaintSig, btnInactFill, goldBorder, btnInactText)
			end
		else
			setShownCached(AHBuyTab.qtyRow, false)
			setShownCached(AHBuyTab.quickQtyRow, false)
		end

		local intelKey = sel and (tostring(st.marketRef or 0) .. ":" .. tostring(st.dailySold or -1) .. ":" .. tostring(st.numListed or -1) .. ":" .. fmtSig)
			or ("none:" .. themeSig)
		if U.lastIntelKey ~= intelKey then
			U.lastIntelKey = intelKey
			if sel then
				local mktStr = (st.marketRef and st.marketRef > 0) and fmtMoney(st.marketRef) or "-"
				local velStr = st.dailySold and string.format("%.1f/d", st.dailySold) or "-"
				local lstStr = st.numListed and tostring(st.numListed) or "-"
				setTextCached(AHBuyTab.intelFs, palHex("hexMuted", "98989d") .. string.format("Market: %s  |  Sold: %s  |  Listed: %s|r", mktStr, velStr, lstStr))
			else
				setTextCached(AHBuyTab.intelFs, palHex("hexMuted", "98989d") .. "Tip: Press Space to confirm active buy.|r")
			end
		end

		local pa = (eng and eng.GetPrimaryAction) and eng.GetPrimaryAction(commCost) or BUY_STATIC.emptyTbl
		local paEn = (pa.enabled == true)
		local paStyleKey = (not paEn and "dis" or (pa.style or "buy")) .. ":" .. themeSig
		setBtnTextCached(AHBuyTab.primaryBtn, pa.label or "Buy")
		local pFill, pStroke, pText
		if not paEn then
			pFill = isLight and BUY_STATIC.disFillL or BUY_STATIC.disFillD
			pStroke = goldBorder
			pText = isLight and BUY_STATIC.disTextL or BUY_STATIC.disTextD
		elseif pa.style == "warning" then
			pFill = BUY_STATIC.warnFill
			pStroke = BUY_STATIC.warnStroke
			pText = BUY_STATIC.ctaText
		elseif pa.style == "confirm" then
			pFill = BUY_STATIC.confirmFill
			pStroke = BUY_STATIC.confirmStroke
			pText = BUY_STATIC.ctaText
		else
			pFill = isLight and BUY_STATIC.buyFillL or BUY_STATIC.buyFillD
			pStroke = isLight and BUY_STATIC.buyStrokeL or BUY_STATIC.buyStrokeD
			pText = BUY_STATIC.ctaText
		end
		AHBuyTab.primaryBtn._disabledReason = (not paEn) and (pa.reason or "Action currently unavailable.") or nil
		syncBtnStateAndPaint(AHBuyTab.primaryBtn, paEn, paStyleKey, pFill, pStroke, pText)

		syncBtnStateAndPaint(AHBuyTab.refreshBtn, isAHOpenSafe() and sel ~= nil and st.quote == nil and st.pendingItemBuy == nil,
			"inact:" .. themeSig, btnInactFill, goldBorder, btnInactText)

		local nowT = (type(_G.GetTime) == "function" and _G.GetTime()) or 0
		local hasActiveSpike = (st.spikeConfirm ~= nil and nowT <= (st.spikeConfirm.expiresAt or 0))
		local hasActiveAlt = (st.ownAltConfirm ~= nil and nowT <= (st.ownAltConfirm.expiresAt or 0))
		local showCancel = (st.quote ~= nil or hasActiveSpike or hasActiveAlt)
		if showCancel then
			syncBtnStateAndPaint(AHBuyTab.cancelBtn, true, "inact:" .. themeSig, btnInactFill, goldBorder, btnInactText)
			setShownCached(AHBuyTab.cancelBtn, true)
		else
			setShownCached(AHBuyTab.cancelBtn, false)
		end

		-- Zone 3: Sparkline + Summary Card
		renderSparkline(st, isLight)
		local playerGold = eng and eng.GetPlayerMoney and eng.GetPlayerMoney() or nil
		local overGold = (playerGold ~= nil and totalCost ~= nil and totalCost > playerGold)
		local sumUnitKey = tostring(unitCost or -1) .. ":" .. fmtSig
		if U.lastSumUnitKey ~= sumUnitKey then
			U.lastSumUnitKey = sumUnitKey
			setTextCached(AHBuyTab.sumUnitVal, unitCost and fmtMoney(unitCost) or (palHex("hexMuted", "98989d") .. "-|r"))
		end
		local sumTotKey = tostring(totalCost or -1) .. ":" .. (overGold and "1:" or "0:") .. fmtSig
		if U.lastSumTotKey ~= sumTotKey then
			U.lastSumTotKey = sumTotKey
			setTextCached(AHBuyTab.sumTotalVal, totalCost and fmtMoney(totalCost, overGold and palHex("hexDanger", "ff453a") or nil) or (palHex("hexMuted", "98989d") .. "-|r"))
		end
		local sumMktVal = vsMktPct or -1
		if U.lastSumMktVal ~= sumMktVal or U.lastSumMktLight ~= isLight or U.lastSumMktSkin ~= skinKey then
			U.lastSumMktVal = sumMktVal
			U.lastSumMktLight = isLight
			U.lastSumMktSkin = skinKey
			if vsMktPct then
				local mHex = (vsMktPct <= 95 and palHex("hexPositive", "30d158"))
					or (vsMktPct <= 110 and palHex("hexText", isLight and "1c1c1e" or "ffffff"))
					or (vsMktPct <= 135 and palHex("hexWarning", "ff9230"))
					or palHex("hexDanger", "ff453a")
				setTextCached(AHBuyTab.sumMktVal, mHex .. tostring(vsMktPct) .. "%|r")
			else
				setTextCached(AHBuyTab.sumMktVal, palHex("hexMuted", "98989d") .. "-|r")
			end
		end
		local sumGoldKey = tostring(playerGold or -1) .. ":" .. fmtSig
		if U.lastSumGoldKey ~= sumGoldKey then
			U.lastSumGoldKey = sumGoldKey
			setTextCached(AHBuyTab.sumGoldVal, playerGold ~= nil and fmtMoney(playerGold) or (palHex("hexMuted", "98989d") .. "-|r"))
		end

		-- Left Source Pane
		renderSourceList(st, isLight)

		-- Bottom-Right Sub-Tab Buttons & Views
		for i = 1, #SUBTAB_SPECS do
			local spec = SUBTAB_SPECS[i]
			local sb = AHBuyTab.subTabBtns[spec.key]
			local act = (U.activeSubTab == spec.key)
			if ch and type(ch.PaintSubTabButton) == "function" then
				ch.PaintSubTabButton(sb, act, isLight)
			end
		end

		setShownCached(AHBuyTab.listingsView, U.activeSubTab == "listings")
		setShownCached(AHBuyTab.cartView, U.activeSubTab == "cart")
		setShownCached(AHBuyTab.historyView, U.activeSubTab == "history")
		if U.activeSubTab == "listings" then
			renderListingsList(st, isLight)
		elseif U.activeSubTab == "cart" then
			renderCartList(st, isLight)
		elseif U.activeSubTab == "history" then
			renderHistoryList(st, isLight)
		end
	end
end)()
