local ADDON, ns = ...
local app = ns.app or {}
ns.app = app

-- Standalone Auction House "MM Sell" Tab (LibAHTab-1-0 + Spacious Auctionator-Parity Layout)
local AHSellTab = {}
ns.AHSellTab = AHSellTab

local SELL_TAB_ID = "MerchantMaster_Sell"
local SELL_TAB_LABEL = "MM Sell"
local SELL_TAB_HEADER = "MerchantMaster - Sell"
local BELOW_VENDOR_POPUP = "MERCHANTMASTER_CONFIRM_BELOW_VENDOR"
local BELOW_VENDOR_POPUP_TEXT_FMT = "Are you sure you want to sell %%s on the Auction House?\n\nAfter the %d%%%% AH cut you receive %%s"
local BELOW_VENDOR_POPUP_TEXT = string.format(BELOW_VENDOR_POPUP_TEXT_FMT, 5)

local SELL_UNDERCUT_LABELS = { match = "Match", ["1c"] = "-1c", ["1s"] = "-1s", pct = "-1%" }
local SELL_UNDERCUT_SPECS = {
	{ key = "match", label = "Match" },
	{ key = "1c",    label = "-1c" },
	{ key = "1s",    label = "-1s" },
	{ key = "pct",   label = "-1%" },
}
local SELL_DUR_LABELS = { [1] = "2h", [2] = "8h", [3] = "24h" }
local SELL_PRICES_VISIBLE_ROWS = 9
local SELL_PRICES_ROW_H = 22
local SELL_QUEUE_VISIBLE_ROWS = 8
local SELL_QUEUE_ROW_H = 26
local SELL_HISTORY_VISIBLE_ROWS = 8
local SELL_HISTORY_ROW_H = 24
local BAG_GRID_COLS = 5
local BAG_TILE_SZ = 38
local BAG_TILE_GAP = 4
local BAG_CAT_HDR_H = 18
local BAG_TILE_ROW_H = BAG_TILE_SZ + BAG_TILE_GAP
local BAG_VIEW_H = 260

local AHChrome = ns.AHChrome
local getPal = AHChrome.GetPal
local isLightTheme = AHChrome.IsLightTheme

local function getGoblinSkinAsset(name)
	if ns.Theme and type(ns.Theme.GetSkinAsset) == "function" then
		return ns.Theme.GetSkinAsset("goblin", name)
	end
	return "Interface\\AddOns\\MerchantMaster\\Assets\\skins\\goblin\\" .. tostring(name)
end

local applyVerticalGradient = AHChrome.ApplyVerticalGradient
local decorateObsidianWell = AHChrome.DecorateObsidianWell
local clearObsidianWell = AHChrome.ClearObsidianWell
local paintObsidianWell = AHChrome.PaintObsidianWell
local palHex = AHChrome.PalHex
local function palTextHex(preferredKey, fallbackKey, fallbackRaw)
	local p = getPal()
	if p and type(p[preferredKey]) == "string" and p[preferredKey] ~= "" then
		return "|cff" .. p[preferredKey]
	end
	return palHex(fallbackKey, fallbackRaw)
end
local formatSellCoinMoney = AHChrome.FormatCoinMoney
AHSellTab.FormatCoinMoney = AHChrome.FormatCoinMoney
local applySafeFont = AHChrome.ApplySafeFont
local resolveIconTex = AHChrome.ResolveIconTex
local getQualityRGB = AHChrome.GetQualityRGB

local SUMMARY_BRONZE_TOP = { 0.220, 0.152, 0.060, 0.54 }
local SUMMARY_BRONZE_BOT = { 0.105, 0.072, 0.028, 0.50 }
local HDR_METAL_TOP = AHChrome.HDR_METAL_TOP
local HDR_METAL_BOT = AHChrome.HDR_METAL_BOT
local DEPTH_DARK_BASE = { 0.96, 0.78, 0.34, 1 }
local DEPTH_DARK_OWN = { 0.24, 0.92, 0.54, 1 }

-- Hoisted constant color/option tables & scratch buffers to avoid per-Render GC churn
local SELL_STATIC = {
	emptyTbl = {},
	emptySellState = { items = {}, activeIndex = 1, duration = 2, undercutMode = "match" },
	emptyPA = { label = "Post", enabled = false },
	subTabKeys = { "prices", "queue", "history" },
	bagSigParts = {},
	sparkPts = {},
	sparkMeta = {},
	goldBorderL = { 0.45, 0.48, 0.54, 0.65 },
	goldBorderD = { 0.725, 0.541, 0.180, 0.82 },
	goldBorderQD = { 0.725, 0.541, 0.180, 0.80 },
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
	postBlockReasons = {
		ah_closed = "Open the Auction House to post.",
		legacy_ah = "Modern Auction House API required.",
		post_in_flight = "A post is already in progress.",
		throttled = "Auction House is busy (throttled). Wait a moment.",
		no_item = "Select an item to post.",
		vendor_channel = "This item is set to sell to a vendor.",
		already_done = "Item is already posted or skipped.",
		not_in_bags = "No sellable units found in your bags.",
		missing_location = "Item bag slot is no longer available.",
		invalid_qty = "Enter a valid quantity within your bag stock.",
		bid_ge_buyout = "Bid price must be lower than Buyout price.",
		invalid_price = "Enter a valid Buyout (or Bid) price above 0.",
		insufficient_money = "Not enough gold to cover the auction deposit.",
	},
	postConfirmFill = { 0.42, 0.28, 0.06, 0.96 },
	postLightFill = { 0.74, 0.14, 0.18, 1.0 },
	postDarkFill = { 0.48, 0.09, 0.12, 0.96 },
	postConfirmStroke = { 0.95, 0.78, 0.34, 0.94 },
	postLightStroke = { 0.58, 0.10, 0.14, 0.90 },
	postDarkStroke = { 0.725, 0.541, 0.180, 0.92 },
	postText = { 1.0, 0.96, 0.88, 1.0 },
	postConfirmTint = { 1.0, 0.80, 0.32, 0.48 },
	postDefTint = { 1.0, 0.96, 0.94, 0.92 },
	removeBtnFill = { 0.38, 0.08, 0.10, 0.92 },
	removeBtnText = { 1, 0.92, 0.92, 1 },
	depthLightBaseFb = { 0.85, 0.68, 0.26, 1 },
	depthLightOwnFb = { 0.18, 0.78, 0.42, 1 },
	bagMutedL = { 0.38, 0.40, 0.46, 1 },
	bagMutedD = { 0.62, 0.64, 0.68, 1 },
	txtL = { 0.08, 0.10, 0.14 },
	txtD = { 1, 1, 1 },
	secL = { 0.28, 0.32, 0.38 },
	secD = { 0.84, 0.86, 0.90 },
	sparkUpFb = { 0.19, 0.82, 0.35, 1 },
	sparkDnFb = { 1.00, 0.27, 0.23, 1 },
	sparkFlFb = { 0.35, 0.78, 0.98, 1 },
	sparkUpL = { 0.000, 0.369, 0.125, 1 },
	sparkDnL = { 0.640, 0.055, 0.080, 1 },
	sparkFlL = { 0.000, 0.302, 0.660, 1 },
	hdrInkLFb = { 0.35, 0.38, 0.44, 1 },
	hdrInkD = { 0.78, 0.80, 0.86, 1 },
	srcTags = {
		custom = {
			tip = "Manual price entered by you (overrides undercut rules). Click to reset back to Live AH auto-pricing.",
			fillL = { 0.98, 0.94, 0.84, 0.96 }, fillD = { 0.24, 0.18, 0.05, 0.90 },
			strokeL = { 0.72, 0.52, 0.12, 0.78 }, strokeD = { 0.88, 0.70, 0.26, 0.75 },
		},
		live_own = {
			tip = "You already hold the lowest live Auction House listing; matching your price.",
			fillL = { 0.88, 0.96, 0.90, 0.96 }, fillD = { 0.05, 0.22, 0.12, 0.90 },
			strokeL = { 0.14, 0.60, 0.28, 0.75 }, strokeD = { 0.24, 0.90, 0.50, 0.72 },
		},
		live_ah = {
			tip = "Calculated from the current lowest live Auction House listing and your undercut rule.",
			fillL = { 0.88, 0.95, 0.99, 0.96 }, fillD = { 0.06, 0.18, 0.24, 0.90 },
			strokeL = { 0.14, 0.50, 0.72, 0.75 }, strokeD = { 0.34, 0.83, 0.91, 0.72 },
		},
		mkt_live = {
			tip = "Suggested from recent live Auction House scan data.",
			fillL = { 0.88, 0.95, 0.99, 0.96 }, fillD = { 0.06, 0.18, 0.24, 0.90 },
			strokeL = { 0.14, 0.50, 0.72, 0.75 }, strokeD = { 0.34, 0.83, 0.91, 0.72 },
		},
		mkt_tsm = {
			tip = "Suggested from TSM market price history.",
			fillL = { 0.98, 0.94, 0.84, 0.96 }, fillD = { 0.22, 0.17, 0.06, 0.88 },
			strokeL = { 0.72, 0.52, 0.12, 0.75 }, strokeD = { 0.83, 0.64, 0.24, 0.68 },
		},
		mkt_snap = {
			tip = "Suggested from cached market snapshot data.",
			fillL = { 0.92, 0.93, 0.95, 0.96 }, fillD = { 0.10, 0.14, 0.16, 0.85 },
			strokeL = { 0.55, 0.60, 0.66, 0.65 }, strokeD = { 0.55, 0.62, 0.68, 0.55 },
		},
		vendor_fallback = {
			tip = "Estimated fallback price (no live AH listings or market history found).",
			fillL = { 0.92, 0.93, 0.95, 0.96 }, fillD = { 0.10, 0.14, 0.16, 0.85 },
			strokeL = { 0.55, 0.60, 0.66, 0.65 }, strokeD = { 0.55, 0.62, 0.68, 0.55 },
		},
		shield_bait = {
			tip = "Lowball Shield skipped a thin bait listing and anchored to a clean market tier. Click to match Ask #1 instead.",
			fillL = { 0.99, 0.93, 0.80, 0.98 }, fillD = { 0.28, 0.16, 0.04, 0.94 },
			strokeL = { 0.72, 0.44, 0.04, 0.86 }, strokeD = { 0.96, 0.64, 0.18, 0.90 },
		},
		shield_spike = {
			tip = "Spike Guard capped an outlier ask against normalized market body. Click to match Ask #1 instead.",
			fillL = { 0.99, 0.93, 0.80, 0.98 }, fillD = { 0.28, 0.16, 0.04, 0.94 },
			strokeL = { 0.72, 0.44, 0.04, 0.86 }, strokeD = { 0.96, 0.64, 0.18, 0.90 },
		},
		shield_wall = {
			tip = "Deep lowball wall detected well below normalized market body. Click to jump to Body price.",
			fillL = { 0.99, 0.91, 0.78, 0.98 }, fillD = { 0.28, 0.13, 0.04, 0.94 },
			strokeL = { 0.72, 0.38, 0.04, 0.88 }, strokeD = { 0.96, 0.56, 0.16, 0.90 },
		},
		shield_bypass = {
			tip = "Lowball Shield ignored: pricing directly off raw Ask #1. Click to re-enable Shield.",
			fillL = { 0.99, 0.96, 0.88, 0.98 }, fillD = { 0.14, 0.11, 0.05, 0.92 },
			strokeL = { 0.72, 0.44, 0.04, 0.86 }, strokeD = { 0.96, 0.64, 0.18, 0.88 },
		},
	},
	shieldBtnFillL = { 0.98, 0.91, 0.76, 1.0 },
	shieldBtnFillD = { 0.30, 0.17, 0.04, 0.96 },
	shieldBtnStrokeL = { 0.72, 0.44, 0.04, 0.90 },
	shieldBtnStrokeD = { 0.96, 0.64, 0.18, 0.92 },
	shieldBtnTextL = { 0.44, 0.24, 0.00, 1.0 },
	shieldBtnTextD = { 1.00, 0.92, 0.74, 1.0 },
	badgeCff = function(riskKey, isLight, fallbackCff)
		local BS = ns.BadgeSpec
		if BS then
			local desc = BS.GetRisk(riskKey)
			local pal = BS.GetPalette((desc and desc.tone) or "warn", isLight)
			if pal and pal.cff then return pal.cff end
		end
		return fallbackCff
	end,
	badgeTip = function(riskKey)
		local BS = ns.BadgeSpec
		if BS then
			local desc = BS.GetRisk(riskKey)
			if desc and desc.tip and desc.tip ~= "" then return desc.tip end
		end
		return nil
	end,
}

local function formatSellTitle(of, item)
	if not item then return "No Item Selected", "Drag an item here or click one from Bags below." end
	local name = (of and of.FormatSellItemTitle and of.FormatSellItemTitle(item)) or tostring(item.name or "Item")
	local q = item.quality or 1
	local r, g, b = getQualityRGB(q)
	local hex = string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
	local inBags = tonumber(item.inBags) or 0
	local rem = tonumber(item.remaining) or 0
	local sub = string.format("In Bags: %d  |  Queue: %d left", inBags, rem)
	return hex .. name .. "|r", sub
end

local function formatUnitSummaryText(effUnit)
	if not effUnit or effUnit <= 0 then
		return palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "-|r"
	end
	return formatSellCoinMoney(effUnit)
end

local function setTileIconInset(tile, px)
	if tile._texInset == px then return end
	tile._texInset = px
	local tex = tile.tex
	if not tex then return end
	tex:ClearAllPoints()
	tex:SetPoint("TOPLEFT", tile, "TOPLEFT", px, -px)
	tex:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -px, px)
end

local function bagTilePlayPressPulse(self)
	self._pressPending = (self._pressPending or 0) + 1
	setTileIconInset(self, 5)
	if self.pressTex then self.pressTex:Show() end
	if _G.C_Timer and type(_G.C_Timer.After) == "function" then
		_G.C_Timer.After(0.09, self._pressRestore)
	else
		self._pressRestore()
	end
end

local function makeFramedBtn(parent, w, h, label, fontSize, opts)
	local merged = { pulse = true }
	if type(opts) == "table" then
		for k, v in pairs(opts) do merged[k] = v end
	end
	if ns.Theme and type(ns.Theme.CreateFramedButton) == "function" then
		return ns.Theme.CreateFramedButton(parent, w, h, label, fontSize, merged)
	end
	-- Minimal fallback only when UI_Theme is stubbed in isolated unit tests
	local b = CreateFrame("Button", merged.name, parent)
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

-- Ultra-light 2-texture scrollbar delegating to shared UI_Theme.CreateLightScrollbar
local function makeLightScrollbar(parent, onStep, onSetOffset, rowH)
	if ns.Theme and type(ns.Theme.CreateLightScrollbar) == "function" then
		return ns.Theme.CreateLightScrollbar(parent, onStep, onSetOffset, {
			width = 6,
			thumbWidth = 4,
			rightOffset = 0,
			padY = 2,
			rowH = rowH or 24,
		})
	end
	local track = CreateFrame("Frame", nil, parent)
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
	local fn = function(self)
		if not GameTooltip then return end
		local body = (type(bodyFnOrText) == "function") and bodyFnOrText(self) or bodyFnOrText
		if type(bodyFnOrText) == "function" and (type(body) ~= "string" or body == "") then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(title, 1.0, 0.85, 0.35)
		if type(body) == "string" and body ~= "" then
			GameTooltip:AddLine(body, 0.90, 0.92, 0.94, true)
		end
		if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(GameTooltip) end
		GameTooltip:Show()
	end
	local leaveFn = function()
		if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
	end
	if widget.HookScript then
		widget:HookScript("OnEnter", fn)
		widget:HookScript("OnLeave", leaveFn)
	else
		widget:SetScript("OnEnter", fn)
		widget:SetScript("OnLeave", leaveFn)
	end
end

-- Build UI cleanly and lazily on first attachment / inspection
local initialized = false
local attachedHost = nil
local attachedLib = nil
local pickupHooked = false
local lastPickedBag, lastPickedSlot = nil, nil

local tabFrame = nil
local tabBtn = nil

local pricesScrollOffset = 0
local queueScrollOffset = 0
local historyScrollOffset = 0
local bagScrollOffset = 0
local bagLayoutCache = {}
local bagScanCache = {}
local bagCacheDirty = true
local lastBagQueueSig = nil
local lastUsedBagHdrs = 0
local lastUsedBagTiles = 0
local lastChromeKey = nil
local lastPricesLayoutKey = nil
local lastQueueLayoutKey = nil
local lastHistoryLayoutKey = nil
local historyCacheKey = nil
local historyCacheRows = {}
local historyCacheT7 = nil
local historyCacheT24 = nil
local activeSubTab = "prices"
local lastAutoScanItemKey = nil
local lastAutoScanAt = 0
local lastTopBarLayoutW = -1
local popupShownKey = nil

local layoutTopBar
local renderBagGrid
local renderPricesList
local renderQueueList
local renderHistoryList

local function getOrderFlow()
	return (ns.MarketScan and ns.MarketScan.OrderFlow) or app.orderFlow
end

local function ensureBelowVendorPopup()
	if type(_G.StaticPopupDialogs) ~= "table" then
		_G.StaticPopupDialogs = {}
	end
	if not _G.StaticPopupDialogs[BELOW_VENDOR_POPUP] then
		_G.StaticPopupDialogs[BELOW_VENDOR_POPUP] = {
			text = BELOW_VENDOR_POPUP_TEXT,
			button1 = "Post on AH",
			button2 = "Cancel",
			OnAccept = function()
				popupShownKey = nil
				local of = getOrderFlow()
				if of and of.ConfirmLowPriceSellPost then
					of.ConfirmLowPriceSellPost()
				end
			end,
			OnCancel = function()
				popupShownKey = nil
				local of = getOrderFlow()
				if of and of.CancelPendingSellPost then
					of.CancelPendingSellPost("clear")
				end
			end,
			timeout = 0,
			whileDead = true,
			hideOnEscape = true,
			preferredIndex = 3,
		}
	end
end
ensureBelowVendorPopup()

local function hideBelowVendorPopup()
	if popupShownKey ~= nil then
		popupShownKey = nil
		if type(_G.StaticPopup_Hide) == "function" then
			pcall(_G.StaticPopup_Hide, BELOW_VENDOR_POPUP)
		end
	end
end

local function showBelowVendorPopup(of)
	ensureBelowVendorPopup()
	local sl = of and of.GetState and of.GetState().stages.sell
	local wc = sl and sl.warningConfirm
	if not (wc and wc.reason == "below_vendor") then return false end
	local cur = sl.items and sl.items[wc.itemIndex or sl.activeIndex]
	if not cur then return false end
	local itemName = tostring(cur.name or "this item")
	local effUnit = (wc.unitPrice and wc.unitPrice > 0) and wc.unitPrice or (wc.bidPrice or 0)
	local cutRate = (AHSellTab._c and AHSellTab._c.getAHCutRate and AHSellTab._c.getAHCutRate(false)) or 0.05
	local mult = math.max(0.01, 1 - cutRate)
	local cutPct = math.floor(cutRate * 100 + 0.5)
	local netUnit = (effUnit > 0) and math.floor(effUnit * mult + 1e-9) or 0
	local vUnit = tonumber(cur.vendorSell) or 0
	if of and of.IsSellItemVendorable then
		local _, vs = of.IsSellItemVendorable(cur)
		if tonumber(vs) and tonumber(vs) > 0 then vUnit = tonumber(vs) end
	end
	local diff = math.max(0, vUnit - netUnit)
	local netStr = formatSellCoinMoney(netUnit)
	local vendStr = formatSellCoinMoney(vUnit)
	local diffStr = formatSellCoinMoney(diff)
	local dlg = _G.StaticPopupDialogs and _G.StaticPopupDialogs[BELOW_VENDOR_POPUP]
	if dlg then
		dlg.text = string.format(BELOW_VENDOR_POPUP_TEXT_FMT, cutPct)
	end
	local key = tostring(wc.itemIndex or 0) .. ":" .. tostring(effUnit) .. ":" .. tostring(vUnit) .. ":" .. tostring(cutPct)
	popupShownKey = key
	if type(_G.StaticPopup_Show) ~= "function" then return false end
	local detailStr = string.format("%s per item, while a vendor pays %s per item (%s more at vendor).", netStr, vendStr, diffStr)
	pcall(_G.StaticPopup_Show, BELOW_VENDOR_POPUP, itemName, detailStr)
	return true
end

function AHSellTab.MarkBagsDirty()
	bagCacheDirty = true
	AHSellTab._bagRev = (AHSellTab._bagRev or 0) + 1
	if AHSellTab._c and AHSellTab._c.clearLiveCaches then
		AHSellTab._c.clearLiveCaches()
	end
end

function AHSellTab.InvalidateHistoryCache()
	historyCacheKey = nil
	historyCacheRows = SELL_STATIC.emptyTbl
	historyCacheT7 = nil
	historyCacheT24 = nil
end

AHSellTab._c = {}
do
	local C = AHSellTab._c
	function C.getSkinKey()
		return (ns.Theme and type(ns.Theme.GetSkin) == "function" and ns.Theme.GetSkin()) or "default"
	end
	function C.getAHCutRate(isVendor)
		if isVendor then return 0 end
		if type(ns.GetDynamicAHCut) == "function" then
			local okCut, rawCut = pcall(ns.GetDynamicAHCut)
			local nCut = okCut and tonumber(rawCut) or nil
			if nCut and nCut == nCut and nCut > 0 and nCut < 0.99 then
				return nCut
			end
		end
		return 0.05
	end
	C.setShown = AHChrome.SetShownCached
	C.setText = AHChrome.SetFontTextCached
	C.setBtnText = AHChrome.SetButtonTextCached
	C.setBtnEnabled = AHChrome.SetButtonEnabledCached
	C.paintBtn = AHChrome.PaintButtonCached
	C.syncBtn = AHChrome.SyncButtonStateAndPaint
	function C.getBagRev()
		local appRev = (app and (app.bagMutationRev or app._bagResyncSeq)) or 0
		return (AHSellTab._bagRev or 0), appRev
	end
	function C.clearLiveCaches()
		AHSellTab._limitCache = nil
		AHSellTab._depositCache = nil
		AHSellTab._btnGateCache = nil
	end
	function C.seedLimit(of, cur, inAH, lim)
		if not (of and cur and cur.itemID) then return end
		local rev, appRev = C.getBagRev()
		local lc = AHSellTab._limitCache
		if not lc then
			lc = {}
			AHSellTab._limitCache = lc
		end
		lc.fn = of.GetSellPostLimit
		lc.itemID = cur.itemID
		lc.itemLink = cur.itemLink or ""
		lc.channel = cur.channel or "ah"
		lc.remaining = tonumber(cur.remaining) or 0
		lc.status = cur.status or ""
		lc.lagCap = tonumber(cur._bagLagCap) or 0
		lc.inBags = tonumber(cur.inBags) or 0
		lc.rev = rev
		lc.appRev = appRev
		lc.inAH = (inAH == true)
		lc.val = tonumber(lim) or 0
	end
	function C.getLimit(of, cur, inAH)
		if not (of and type(of.GetSellPostLimit) == "function" and cur and cur.itemID) then return 0 end
		local rev, appRev = C.getBagRev()
		local lc = AHSellTab._limitCache
		local iLink = cur.itemLink or ""
		local ch = cur.channel or "ah"
		local rem = tonumber(cur.remaining) or 0
		local st = cur.status or ""
		local lag = tonumber(cur._bagLagCap) or 0
		local ib = tonumber(cur.inBags) or 0
		local ahB = (inAH == true)
		if lc and lc.fn == of.GetSellPostLimit
			and lc.itemID == cur.itemID and lc.itemLink == iLink
			and lc.channel == ch and lc.remaining == rem and lc.status == st
			and lc.lagCap == lag and lc.inBags == ib
			and lc.rev == rev and lc.appRev == appRev and lc.inAH == ahB then
			return lc.val
		end
		local rawLim = of.GetSellPostLimit(cur)
		local lim = tonumber(rawLim) or 0
		C.seedLimit(of, cur, ahB, lim)
		return lim
	end
	function C.seedDeposit(of, cur, dur, q, inAH, dep)
		if not (of and cur and cur.itemID) then return end
		local rev, appRev = C.getBagRev()
		local dc = AHSellTab._depositCache
		if not dc then
			dc = {}
			AHSellTab._depositCache = dc
		end
		dc.fn = of.ComputeSellDeposit
		dc.itemID = cur.itemID
		dc.itemLink = cur.itemLink or ""
		dc.dur = tonumber(dur) or 2
		dc.q = tonumber(q) or 0
		dc.vendorSell = tonumber(cur.vendorSell) or 0
		dc.rev = rev
		dc.appRev = appRev
		dc.inAH = (inAH == true)
		dc.val = tonumber(dep) or 0
	end
	function C.getDeposit(of, cur, dur, q, inAH)
		local qty = tonumber(q) or 0
		if not (of and type(of.ComputeSellDeposit) == "function" and cur and cur.itemID and qty > 0) then return 0 end
		local rev, appRev = C.getBagRev()
		local dc = AHSellTab._depositCache
		local iLink = cur.itemLink or ""
		local d = tonumber(dur) or 2
		local vs = tonumber(cur.vendorSell) or 0
		local ahB = (inAH == true)
		if dc and dc.fn == of.ComputeSellDeposit
			and dc.itemID == cur.itemID and dc.itemLink == iLink
			and dc.dur == d and dc.q == qty and dc.vendorSell == vs
			and dc.rev == rev and dc.appRev == appRev and dc.inAH == ahB then
			return dc.val
		end
		local rawDep = of.ComputeSellDeposit(cur, d, qty)
		local dep = tonumber(rawDep) or 0
		C.seedDeposit(of, cur, d, qty, ahB, dep)
		return dep
	end
	function C.seedBtnGate(of, activeIdx, cur, dur, q, inAH, okState, reason)
		if not (of and cur and cur.itemID) then return end
		if reason == "throttled" or reason == "post_in_flight" then return end
		local bagOk = (okState == true)
			or (reason == "invalid_price")
			or (reason == "bid_ge_buyout")
			or (reason == "insufficient_money")
		local rev, appRev = C.getBagRev()
		local bc = AHSellTab._btnGateCache
		if not bc then
			bc = {}
			AHSellTab._btnGateCache = bc
		end
		bc.fn = of.GetSellPostButtonState
		bc.idx = activeIdx
		bc.itemID = cur.itemID
		bc.itemLink = cur.itemLink or ""
		bc.channel = cur.channel or "ah"
		bc.remaining = tonumber(cur.remaining) or 0
		bc.status = cur.status or ""
		bc.lagCap = tonumber(cur._bagLagCap) or 0
		bc.inBags = tonumber(cur.inBags) or 0
		bc.dur = tonumber(dur) or 2
		bc.q = tonumber(q) or 0
		bc.rev = rev
		bc.appRev = appRev
		bc.inAH = (inAH == true)
		bc.bagOk = bagOk
		bc.bagReason = bagOk and nil or reason
	end
	function C.evalLivePostBtnState(of, sl, cur, qty, buyout, bid, dur, isComm, inAH)
		if not (of and type(of.GetSellPostButtonState) == "function") then
			return false, nil, nil
		end
		if _G.IsUsingLegacyAuctionClient and _G.IsUsingLegacyAuctionClient() == true then
			return false, "legacy_ah", nil
		end
		if not inAH then
			return false, "ah_closed", nil
		end
		if sl.pendingPost ~= nil then
			return false, "post_in_flight", nil
		end
		local ah = _G.C_AuctionHouse
		local throttledDown = (type(ah) == "table" and type(ah.IsThrottledMessageSystemReady) == "function"
			and ah.IsThrottledMessageSystemReady() == false)
		if not throttledDown and cur and cur.itemID then
			local rev, appRev = C.getBagRev()
			local bc = AHSellTab._btnGateCache
			local iLink = cur.itemLink or ""
			local ch = cur.channel or "ah"
			local rem = tonumber(cur.remaining) or 0
			local st = cur.status or ""
			local lag = tonumber(cur._bagLagCap) or 0
			local ib = tonumber(cur.inBags) or 0
			local d = tonumber(dur) or 2
			local q = tonumber(qty) or 0
			if bc and bc.fn == of.GetSellPostButtonState
				and bc.idx == sl.activeIndex
				and bc.itemID == cur.itemID and bc.itemLink == iLink
				and bc.channel == ch and bc.remaining == rem and bc.status == st
				and bc.lagCap == lag and bc.inBags == ib
				and bc.dur == d and bc.q == q
				and bc.rev == rev and bc.appRev == appRev and bc.inAH == true then
				if not bc.bagOk then
					return false, bc.bagReason, nil
				end
				if ch == "vendor" then return false, "vendor_channel", nil end
				if rem <= 0 or st == "done" or st == "skipped" then return false, "already_done", nil end
				if q <= 0 then return false, "invalid_qty", nil end
				local priceValid = false
				if buyout > 0 then
					if isComm or bid < buyout then
						priceValid = true
					else
						return false, "bid_ge_buyout", nil
					end
				elseif (not isComm) and buyout == 0 and bid > 0 then
					priceValid = true
				end
				if not priceValid then
					return false, "invalid_price", nil
				end
				local dep = C.getDeposit(of, cur, d, q, true)
				if type(_G.GetMoney) == "function" then
					local okM, rawM = pcall(_G.GetMoney)
					if okM and not (type(_G.issecretvalue) == "function" and _G.issecretvalue(rawM)) then
						local pm = tonumber(rawM)
						if pm ~= nil and dep and pm < dep then
							return false, "insufficient_money", dep
						end
					end
				end
				return true, nil, dep
			end
		end
		local okState, blockReason, depCost = of.GetSellPostButtonState(sl.activeIndex, {
			qty = qty,
			unitPrice = buyout,
			bidPrice = bid,
			duration = dur,
		})
		if depCost ~= nil then
			C.seedDeposit(of, cur, dur, qty, inAH, depCost)
		end
		if not throttledDown then
			C.seedBtnGate(of, sl.activeIndex, cur, dur, qty, inAH, okState, blockReason)
		end
		return okState, blockReason, depCost
	end
end

local function nowAutoScanMono()
	if type(_G.GetTime) == "function" then
		local ok, t = pcall(_G.GetTime)
		if ok and type(t) == "number" then return t end
	end
	if type(_G.time) == "function" then
		local ok, t = pcall(_G.time)
		if ok and type(t) == "number" then return t end
	end
	return 0
end

local function installBagPickupHook()
	if pickupHooked then return end
	if _G.C_Container and type(_G.C_Container.PickupContainerItem) == "function" then
		pickupHooked = true
		if _G.hooksecurefunc then
			_G.hooksecurefunc(_G.C_Container, "PickupContainerItem", function(bag, slot)
				lastPickedBag = bag
				lastPickedSlot = slot
			end)
		else
			local origPickup = _G.C_Container.PickupContainerItem
			_G.C_Container.PickupContainerItem = function(bag, slot, ...)
				lastPickedBag = bag
				lastPickedSlot = slot
				return origPickup(bag, slot, ...)
			end
		end
	end
end

local function isHostAHFull()
	local ahf = _G.AuctionHouseFrame
	return ahf ~= nil and type(ahf) == "table" and ahf.Tabs ~= nil and #ahf.Tabs > 0 and ahf.SetDisplayMode ~= nil
end

local function isAHOpensafe()
	local ahf = _G.AuctionHouseFrame
	if ahf and ahf.IsShown and ahf:IsShown() then return true end
	return false
end

function AHSellTab.IsShown()
	if not tabFrame then return false end
	if type(tabFrame.IsVisible) == "function" then
		return tabFrame:IsVisible() and true or false
	end
	return tabFrame:IsShown() and true or false
end

function AHSellTab.IsSpacePendingSync()
	return AHChrome.IsSpacePendingSync()
end

local function isSellSpaceEligible()
	local of = getOrderFlow()
	local sl = of and of.GetState and of.GetState().stages.sell
	local cur = sl and sl.items and sl.items[sl.activeIndex]
	local isLegacy = (_G.IsUsingLegacyAuctionClient and _G.IsUsingLegacyAuctionClient() == true)
	local hasAHContext = (cur ~= nil and cur.channel ~= "vendor")
		or (sl ~= nil and sl.pendingPost ~= nil)
	if not ((not isLegacy) and isAHOpensafe() and AHSellTab.IsShown() and hasAHContext) then
		return false
	end
	if sl and sl.warningConfirm ~= nil then
		return false
	end
	if cur and (sl == nil or sl.pendingPost == nil) and of and type(of.IsSellItemBelowBreakEven) == "function" then
		if of.IsSellItemBelowBreakEven(cur) == true then
			return false
		end
	end
	return true
end

function AHSellTab.SyncSpaceBinding(forceClear)
	if AHChrome.spaceBindOwner then
		AHSellTab.spaceBindOwner = AHChrome.spaceBindOwner
	end
	return AHChrome.SyncSpaceBinding(
		"ah_sell",
		"MerchantMasterSellPostBtn",
		(not forceClear) and isSellSpaceEligible or false
	) and true or false
end
AHSellTab.spaceBindOwner = AHChrome.spaceBindOwner

local function buildBagCategoryLayout(items)
	local out = {}
	local lastCat = nil
	local row = nil
	for _, rec in ipairs(items or {}) do
		local cat = rec.className or "Miscellaneous"
		if cat ~= lastCat then
			lastCat = cat
			out[#out + 1] = { kind = "header", label = cat, h = BAG_CAT_HDR_H }
			row = nil
		end
		if (not row) or (#row.items >= BAG_GRID_COLS) then
			row = { kind = "row", items = {}, h = BAG_TILE_ROW_H }
			out[#out + 1] = row
		end
		row.items[#row.items + 1] = rec
	end
	return out
end

local function computeBagQueueSig(items)
	if not items or #items == 0 then return "" end
	local parts = SELL_STATIC.bagSigParts
	local n = 0
	for i = 1, #items do
		local it = items[i]
		if it and it.status ~= "done" and it.status ~= "skipped" then
			n = n + 1
			parts[n] = tostring(it.itemID or 0) .. ":" .. tostring(it.itemLink or "")
		end
	end
	if n == 0 then return "" end
	return table.concat(parts, ";", 1, n)
end

local function isWidgetFrame(f)
	if f == nil then return false end
	return ((f.IsObjectType and f:IsObjectType("Frame")) or (f.GetObjectType and f:GetObjectType() == "Frame")) and true or false
end

local function getBagVisibleLayoutCount(startOff)
	local gridH = (AHSellTab.sellBagGrid and AHSellTab.sellBagGrid.GetHeight and AHSellTab.sellBagGrid:GetHeight()) or 0
	if gridH < 120 then gridH = BAG_VIEW_H end
	local totalLay = #bagLayoutCache
	if totalLay > 0 then
		local totalH = 0
		for idx = 1, totalLay do
			totalH = totalH + ((bagLayoutCache[idx] and bagLayoutCache[idx].h) or BAG_TILE_ROW_H)
		end
		if totalH <= gridH then
			return totalLay, gridH
		end
		local firstIdx = math.max(1, math.min(totalLay, (startOff or 0) + 1))
		local usedH = 0
		local fit = 0
		for idx = firstIdx, totalLay do
			local eh = (bagLayoutCache[idx] and bagLayoutCache[idx].h) or BAG_TILE_ROW_H
			if usedH + eh > gridH then break end
			usedH = usedH + eh
			fit = fit + 1
		end
		if fit > 0 then
			return fit, gridH
		end
	end
	return math.max(4, math.floor(gridH / BAG_TILE_ROW_H)), gridH
end

local function getVisibleRowCount(area, rowH, maxRows, minRows)
	local h = (area and area.GetHeight and area:GetHeight()) or 0
	local floorMin = minRows or 3
	if h >= (rowH * floorMin) then
		return math.max(floorMin, math.min(maxRows, math.floor(h / rowH)))
	end
	return maxRows
end

local function getCurrentSellListings()
	local of = getOrderFlow()
	local sl = of and of.GetState and of.GetState().stages.sell
	local cur = sl and sl.items and sl.items[sl.activeIndex]
	if cur and type(cur.currentListings) == "table" then
		return cur.currentListings, cur.listingsScanned == true
	end
	if (not cur) and sl and type(sl.lastItemListings) == "table" then
		return sl.lastItemListings, true
	end
	return SELL_STATIC.emptyTbl, false
end

local function finiteNum(v)
	if type(v) ~= "number" then return nil end
	if v ~= v or v == math.huge or v == -math.huge then return nil end
	return v
end

local function getHistoryRowsData(target)
	local itemID = target and finiteNum(tonumber(target.itemID)) or 0
	if itemID <= 0 or not (ns.MarketScan and ns.MarketScan.GetItemTrend7d) then
		return {}, nil, nil
	end
	local t7 = ns.MarketScan.GetItemTrend7d(itemID)
	local t24 = ns.MarketScan.GetItemTrend24h and ns.MarketScan.GetItemTrend24h(itemID) or nil
	local rows = {}
	local nowSec = (time and finiteNum(time())) or 0
	local curDay = math.floor(nowSec / 86400)
	local pts7 = (type(t7) == "table" and type(t7.points) == "table") and t7.points or {}
	local defSrc7 = (type(t7) == "table" and t7.source == "merged") and "live" or ((type(t7) == "table" and t7.source) or "7d")
	for idx = #pts7, 1, -1 do
		local pt = pts7[idx]
		if type(pt) == "table" then
			local p = finiteNum(pt.price)
			if p and p > 0 then
				local dVal = finiteNum(pt.d)
				local dayNum = dVal and math.floor(dVal) or curDay
				local diff = curDay - dayNum
				local lbl = (diff == 0) and "Today" or (diff > 0 and string.format("-%dd", diff) or string.format("Day %d", dayNum))
				local qVal = finiteNum(pt.qty)
				local vVal = finiteNum(pt.salesPerDay)
				rows[#rows + 1] = {
					when = lbl,
					price = p,
					qty = qVal and math.max(0, math.floor(qVal)) or 0,
					vel = (vVal and vVal >= 0) and vVal or nil,
					source = tostring(pt.source or defSrc7),
					dayNum = dVal and math.floor(dVal) or nil,
				}
			end
		end
	end
	if #rows == 0 and type(t24) == "table" and type(t24.points) == "table" then
		local pts24 = t24.points
		local defSrc24 = (t24.source == "merged") and "live" or (t24.source or "24h")
		local curHourVal = finiteNum(t24.curHour)
		local curHour = curHourVal and math.floor(curHourVal) or math.floor(nowSec / 3600)
		for idx = #pts24, 1, -1 do
			local pt = pts24[idx]
			if type(pt) == "table" then
				local p = finiteNum(pt.price)
				if p and p > 0 then
					local hVal = finiteNum(pt.h)
					local hrNum = hVal and math.floor(hVal) or curHour
					local dh = math.max(0, curHour - hrNum)
					local qVal = finiteNum(pt.qty)
					local vVal = finiteNum(pt.salesPerDay)
					rows[#rows + 1] = {
						when = (dh == 0) and "This hr" or string.format("-%dh", dh),
						price = p,
						qty = qVal and math.max(0, math.floor(qVal)) or 0,
						vel = (vVal and vVal >= 0) and vVal or nil,
						source = tostring(pt.source or defSrc24),
					}
				end
			end
		end
	end
	return rows, t7, t24
end

local function paintNormalVendorRow(row, isLight)
	local pKey = isLight and "N:L" or "N:D"
	if row._vendPlateKey ~= pKey then
		row._vendPlateKey = pKey
		if row.plate then
			row.plate:SetFill(isLight and 0.91 or 0.045, isLight and 0.93 or 0.045, isLight and 0.96 or 0.048, isLight and 0.95 or 0.94)
			row.plate:SetStroke(isLight and 0.00 or 0.541, isLight and 0.00 or 0.451, isLight and 0.00 or 0.251, isLight and 0.18 or 0.74)
		end
		paintObsidianWell(row, isLight, nil, 0.54)
	end
end

local function updateVendorValueReadout(of, cur, effUnit, isLight)
	local row = AHSellTab.sellVendorRow
	local lbl = AHSellTab.sellVendorLbl
	local valFs = AHSellTab.sellVendorValFs
	if not (row and lbl and valFs) then return end
	local C = AHSellTab._c
	if not cur then
		row._isBelowVendor = false
		paintNormalVendorRow(row, isLight)
		C.setText(lbl, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Vendor Value|r")
		C.setText(valFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "-|r")
		return
	end
	local vUnit = tonumber(cur.vendorSell) or 0
	if of and of.IsSellItemVendorable then
		local _, vs = of.IsSellItemVendorable(cur)
		if tonumber(vs) and tonumber(vs) > 0 then vUnit = tonumber(vs) end
	end
	if vUnit <= 0 then
		row._isBelowVendor = false
		paintNormalVendorRow(row, isLight)
		C.setText(lbl, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Vendor Value|r")
		C.setText(valFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "No vendor|r")
		return
	end
	local cutRate = C.getAHCutRate(cur.channel == "vendor")
	local mult = math.max(0.01, 1 - cutRate)
	local eff = tonumber(effUnit) or 0
	local netUnit = (eff > 0) and math.floor(eff * mult + 1e-9) or 0
	local isBelowVendor = (cur.channel ~= "vendor" and eff > 0 and netUnit < vUnit)
	row._isBelowVendor = isBelowVendor
	if isBelowVendor then
		local dKey = isLight and "D:L" or "D:D"
		if row._vendPlateKey ~= dKey then
			row._vendPlateKey = dKey
			clearObsidianWell(row)
			if row.plate then
				if isLight then
					row.plate:SetFill(0.98, 0.90, 0.86, 1.0)
					row.plate:SetStroke(0.86, 0.26, 0.18, 0.88)
				else
					row.plate:SetFill(0.30, 0.09, 0.06, 0.94)
					row.plate:SetStroke(0.96, 0.42, 0.24, 0.92)
				end
			end
		end
		C.setText(lbl, palTextHex("hexDangerText", "hexDanger", "ff7074") .. "Vendor Value|r")
		C.setText(valFs, formatSellCoinMoney(vUnit) .. " " .. palTextHex("hexDangerText", "hexDanger", "ff7074") .. "(> AH Net!)|r")
	else
		paintNormalVendorRow(row, isLight)
		C.setText(lbl, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Vendor Value|r")
		C.setText(valFs, formatSellCoinMoney(vUnit))
	end
end

local function updateSellSummaryReadouts(of, cur, qty, effUnit, curDur, isLight, depOverride)
	local C = AHSellTab._c
	local cutRate = C.getAHCutRate(cur and cur.channel == "vendor")
	local mult = math.max(0.01, 1 - cutRate)
	local cutPct = math.floor(cutRate * 100 + 0.5)
	local netPct = math.max(0, 100 - cutPct)

	local q = math.max(0, tonumber(qty) or 0)
	local unit = math.max(0, tonumber(effUnit) or 0)
	local gross = q * unit
	local netTotal = (gross > 0) and math.floor(gross * mult + 1e-9) or 0
	local cut = math.max(0, gross - netTotal)
	local dur = curDur or 2
	local dep = depOverride
	if dep == nil then
		dep = (cur and q > 0) and C.getDeposit(of, cur, dur, q, isAHOpensafe()) or 0
	end
	local playerMoney = nil
	if type(_G.GetMoney) == "function" then
		local okM, rawM = pcall(_G.GetMoney)
		if okM and not (type(_G.issecretvalue) == "function" and _G.issecretvalue(rawM)) then
			playerMoney = tonumber(rawM)
		end
	end
	local lowMoney = (playerMoney ~= nil and dep > playerMoney)

	if AHSellTab.sellDepRow then
		AHSellTab.sellDepRow._curItem = cur
		AHSellTab.sellDepRow._postQty = q
		AHSellTab.sellDepRow._effUnit = unit
		AHSellTab.sellDepRow._curDur = dur
		AHSellTab.sellDepRow._dep = dep
		AHSellTab.sellDepRow._netTotal = netTotal
		AHSellTab.sellDepRow._cutRate = cutRate
	end
	if AHSellTab.sellDepRow and AHSellTab.sellDepRow.plate then
		local depPlateKey = (lowMoney and "1:" or "0:") .. (isLight and "L" or "D")
		if AHSellTab.sellDepRow._depPlateKey ~= depPlateKey then
			AHSellTab.sellDepRow._depPlateKey = depPlateKey
			if lowMoney then
				clearObsidianWell(AHSellTab.sellDepRow)
				AHSellTab.sellDepRow.plate:SetFill(isLight and 0.98 or 0.30, isLight and 0.90 or 0.09, isLight and 0.86 or 0.06, isLight and 1.0 or 0.94)
				AHSellTab.sellDepRow.plate:SetStroke(0.96, 0.36, 0.24, 0.90)
			else
				AHSellTab.sellDepRow.plate:SetFill(isLight and 0.91 or 0.045, isLight and 0.93 or 0.045, isLight and 0.96 or 0.048, isLight and 0.95 or 0.94)
				AHSellTab.sellDepRow.plate:SetStroke(isLight and 0.00 or 0.725, isLight and 0.00 or 0.541, isLight and 0.00 or 0.180, isLight and 0.18 or 0.74)
				paintObsidianWell(AHSellTab.sellDepRow, isLight, nil, 0.54)
			end
		end
	end

	if AHSellTab.sellUnitSummaryFs then
		C.setText(AHSellTab.sellUnitSummaryFs, cur and formatUnitSummaryText(unit) or (palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "-|r"))
	end
	if AHSellTab.sellTotalValFs then
		C.setText(AHSellTab.sellTotalValFs, formatSellCoinMoney(gross > 0 and gross or 0))
	end
	if AHSellTab.sellCutLbl then
		C.setText(AHSellTab.sellCutLbl, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. string.format("AH Cut (%d%%)|r", cutPct))
	end
	if AHSellTab.sellCutValFs then
		if cut > 0 then
			local cutHex = isLight and "b84234" or "e87c6c"
			C.setText(AHSellTab.sellCutValFs, "|cff" .. cutHex .. "-|r" .. formatSellCoinMoney(cut, cutHex))
		else
			C.setText(AHSellTab.sellCutValFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "-|r")
		end
	end
	if AHSellTab.sellDepLbl then
		local durTag = SELL_DUR_LABELS[dur] or "8h"
		local sref = (AHSellTab.sellSuggestRow and AHSellTab.sellSuggestRow._lastCur == cur) and AHSellTab.sellSuggestRow._suggestRef or nil
		local highDepWarn = (not lowMoney) and (sref ~= nil and sref.depositCaution == true)
		local lblHex = lowMoney and palTextHex("hexDangerText", "hexDanger", "ff7074")
			or (highDepWarn and palHex("hexWarning", "ff9230") or palTextHex("hexMutedText", "hexMuted", "aeaeb2"))
		local depSuffix = highDepWarn and "!" or ""
		C.setText(AHSellTab.sellDepLbl, lblHex .. "Deposit (" .. durTag .. ")" .. depSuffix .. "|r")
		if AHSellTab.sellDepValFs then
			local valHex = lowMoney and palTextHex("hexDangerText", "hexDanger", "ff7074")
				or (highDepWarn and palHex("hexWarning", "ff9230") or nil)
			C.setText(AHSellTab.sellDepValFs, formatSellCoinMoney(dep > 0 and dep or 0, valHex))
		end
	elseif AHSellTab.sellDepValFs then
		C.setText(AHSellTab.sellDepValFs, formatSellCoinMoney(dep > 0 and dep or 0, lowMoney and palTextHex("hexDangerText", "hexDanger", "ff7074") or nil))
	end
	if AHSellTab.sellNetLbl then
		local isBelowCost = (AHSellTab.sellCostRow and AHSellTab.sellCostRow:IsShown() and AHSellTab.sellCostRow._isBelowCost == true)
		C.setText(AHSellTab.sellNetLbl, (isBelowCost and palTextHex("hexDangerText", "hexDanger", "ff7074") or palHex("hexPositive", "30d158")) .. string.format("Net Payout (%d%%)|r", netPct))
	end
	if AHSellTab.sellNetValFs then
		local isBelowCost = (AHSellTab.sellCostRow and AHSellTab.sellCostRow:IsShown() and AHSellTab.sellCostRow._isBelowCost == true)
		local netOv = (netTotal > 0 and isBelowCost) and palTextHex("hexDangerText", "hexDanger", "ff7074") or nil
		C.setText(AHSellTab.sellNetValFs, formatSellCoinMoney(netTotal > 0 and netTotal or 0, netOv))
	end
end

local function paintSellCostRowChrome(row, isLight, stateKind)
	if not (row and row.plate) then return end
	if stateKind == "loss" then
		if isLight then
			row.plate:SetFill(0.98, 0.90, 0.88, 0.96)
			row.plate:SetStroke(0.84, 0.24, 0.18, 0.82)
		else
			row.plate:SetFill(0.24, 0.06, 0.05, 0.92)
			row.plate:SetStroke(0.94, 0.36, 0.26, 0.86)
		end
	elseif stateKind == "profit" then
		if isLight then
			row.plate:SetFill(0.89, 0.96, 0.91, 0.96)
			row.plate:SetStroke(0.14, 0.58, 0.28, 0.72)
		else
			row.plate:SetFill(0.05, 0.16, 0.10, 0.90)
			row.plate:SetStroke(0.22, 0.78, 0.44, 0.68)
		end
	else
		if isLight then
			row.plate:SetFill(0.91, 0.93, 0.96, 0.95)
			row.plate:SetStroke(0.00, 0.00, 0.00, 0.16)
		else
			row.plate:SetFill(0.045, 0.045, 0.048, 0.90)
			row.plate:SetStroke(0.541, 0.451, 0.251, 0.62)
		end
	end
end

local function resolveSellCostRef(cur)
	if not (cur and cur.itemID and cur.itemID > 0 and type(ns.GetItemCostBasis) == "function") then
		return nil
	end
	local econ = ""
	if type(ns.ResolveEconKey) == "function" then
		local okE, ek = pcall(ns.ResolveEconKey)
		if okE and type(ek) == "string" then econ = ek end
	end
	if econ == "" and type(ns.CurrentEconomyInfo) == "function" then
		local okE, info = pcall(ns.CurrentEconomyInfo)
		if okE and type(info) == "table" and type(info.effectiveKey) == "string" then econ = info.effectiveKey end
	end
	local Store = ns.Analytics and ns.Analytics.Store
	local accVer = (Store and (Store.accountingVersion or Store.version)) or 0
	local priceRev = (ns.GetPriceDataRevision and ns.GetPriceDataRevision()) or ns.priceCacheEpoch or 0
	local recRev = ns.recipeStateEpoch or 0
	local spRev = (ns.StockPortfolioModel and ns.StockPortfolioModel._mutationRev) or 0
	local cutRate = AHSellTab._c.getAHCutRate(cur.channel == "vendor")
	local cacheKey = tostring(cur.itemID) .. "|" .. econ .. "|" .. tostring(accVer) .. "|" .. tostring(priceRev)
		.. "|" .. tostring(recRev) .. "|" .. tostring(spRev) .. "|" .. tostring(cur.channel or "ah") .. "|" .. tostring(cutRate)
	local cached = AHSellTab._costRefCache
	if cached and cached.key == cacheKey then
		if cached.none then return nil end
		return cached
	end
	local okC, unitCost, kind, breakEven, meta = pcall(ns.GetItemCostBasis, cur.itemID, econ ~= "" and econ or nil, { channel = cur.channel })
	local numUnit = okC and tonumber(unitCost) or nil
	if not numUnit or numUnit ~= numUnit or numUnit == math.huge or numUnit < 0 then
		AHSellTab._costRefCache = { key = cacheKey, none = true }
		return nil
	end
	local entry = {
		key = cacheKey,
		econKey = (econ ~= "" and econ or nil),
		unitCost = numUnit,
		kind = kind,
		breakEven = tonumber(breakEven) or 0,
		meta = type(meta) == "table" and meta or {},
	}
	AHSellTab._costRefCache = entry
	return entry
end

local function updateSellCostReadout(cur, qty, effUnit, bidUnit, isComm, isLight)
	local row = AHSellTab.sellCostRow
	local fs = AHSellTab.sellCostFs
	if not (row and fs) then return end
	if not cur or cur.status == "done" or (tonumber(cur.remaining) or 0) <= 0 then
		row._liveChannel = cur and cur.channel or nil
		row._isBelowCost = false
		row._costRef = nil
		row._econKey = nil
		row._lastCur = nil
		row._stateKind = "neutral"
		row:Hide()
		if AHSellTab._h and AHSellTab._h.anchorSellSuggestRow then
			AHSellTab._h.anchorSellSuggestRow()
		end
		return
	end
	local ref = resolveSellCostRef(cur)
	if not ref then
		row._liveChannel = cur and cur.channel or nil
		row._isBelowCost = false
		row._costRef = nil
		row._econKey = nil
		row._lastCur = cur
		row._stateKind = "neutral"
		row:Hide()
		if AHSellTab._h and AHSellTab._h.anchorSellSuggestRow then
			AHSellTab._h.anchorSellSuggestRow()
		end
		return
	end
	local meta = ref.meta or {}
	local cut = tonumber(meta.cut)
	if cut == nil then
		cut = AHSellTab._c.getAHCutRate(cur.channel == "vendor")
	end
	local mult = math.max(0.01, 1 - cut)
	local eff = math.max(0, tonumber(effUnit) or 0)
	local netUnit = (eff > 0) and math.floor(eff * mult + 1e-9) or 0
	local isLoot = (ref.kind == "loot")
	local isZeroCost = (ref.unitCost == 0)
	local isBelowCost = (not isLoot and not isZeroCost and eff > 0 and netUnit < ref.unitCost)
	local isProfit = (not isLoot and not isZeroCost and eff > 0 and netUnit >= ref.unitCost)
	local stateKind = isBelowCost and "loss" or ((isProfit or isLoot or isZeroCost) and "profit" or "neutral")

	row._costRef = ref
	row._econKey = ref.econKey
	row._lastCur = cur
	row._lastLight = isLight
	row._isBelowCost = isBelowCost
	row._isLoot = isLoot
	row._isZeroCost = isZeroCost
	row._stateKind = stateKind
	row._liveEffUnit = eff
	row._liveQty = math.max(0, tonumber(qty) or 0)
	row._liveBid = math.max(0, tonumber(bidUnit) or 0)
	row._liveIsComm = isComm == true
	row._liveChannel = cur.channel or "ah"

	local posHex = palHex("hexPositive", "30d158")
	local dangerHex = palTextHex("hexDangerText", "hexDanger", "ff7074")
	local mutedHex = palTextHex("hexMutedText", "hexMuted", "aeaeb2")
	local secHex = palHex("hexSecondary", "d4d0c8")
	local wide = (AHSellTab._isWideTopBar ~= false) and ((row.GetWidth and row:GetWidth() or 260) >= 200)
	local beHex = isBelowCost and dangerHex or (isProfit and posHex or nil)
	local isSharedBasis = (AHSellTab._h and AHSellTab._h.isMultiSuffixBoE and AHSellTab._h.isMultiSuffixBoE(cur)) == true
	row._isSharedBasis = isSharedBasis
	local sbTag = isSharedBasis and (" " .. mutedHex .. "[Shared Basis]|r") or ""

	local C = AHSellTab._c
	if isLoot then
		C.setText(fs, posHex .. "Looted (0c cost)|r" .. sbTag)
	elseif isZeroCost then
		local lbl = tostring(meta.shortLabel or "Cost")
		C.setText(fs, posHex .. lbl .. " (0c cost)|r" .. sbTag)
	elseif wide then
		local lbl = tostring(meta.shortLabel or "Cost")
		C.setText(fs, secHex .. lbl .. " |r" .. formatSellCoinMoney(ref.unitCost)
			.. mutedHex .. " | BE |r" .. formatSellCoinMoney(ref.breakEven, beHex) .. sbTag)
	else
		local tag = isBelowCost and (" " .. dangerHex .. "(Loss)|r") or ""
		C.setText(fs, secHex .. "BE |r" .. formatSellCoinMoney(ref.breakEven, beHex) .. tag .. sbTag)
	end

	local cKey = (isLight and "L:" or "D:") .. tostring(stateKind)
	if row._costChromeKey ~= cKey then
		row._costChromeKey = cKey
		paintSellCostRowChrome(row, isLight, stateKind)
	end
	C.setShown(row, true)
	if AHSellTab._h and AHSellTab._h.anchorSellSuggestRow then
		AHSellTab._h.anchorSellSuggestRow()
	end
end

local function appendSellCostTooltipLines(tt, row, includeHeader)
	local ref = row and row._costRef
	if not (tt and ref) then return end
	local function tipMoney(copper, signed)
		local tp = ns.TooltipPrefs
		if tp and type(tp.FormatMoney) == "function" then
			return tp.FormatMoney(copper, false, signed)
		end
		return formatSellCoinMoney(copper, "f2f2f7", signed)
	end
	local meta = ref.meta or {}
	local cut = tonumber(meta.cut)
	if cut == nil then
		cut = AHSellTab._c.getAHCutRate(row._liveChannel == "vendor")
	end
	local mult = math.max(0.01, 1 - cut)
	local eff = math.max(0, tonumber(row._liveEffUnit) or 0)
	local q = math.max(1, tonumber(row._liveQty) or 1)
	local netUnit = (eff > 0) and math.floor(eff * mult + 1e-9) or 0
	local cutPct = math.floor(cut * 100 + 0.5)
	if includeHeader then
		tt:AddLine(tostring(meta.label or "Your Cost"), 1.0, 0.85, 0.35)
	else
		tt:AddDoubleLine("Cost Source", tostring(meta.label or "Your Cost"), 0.84, 0.86, 0.90, 1.0, 0.85, 0.35)
	end
	if row._isLoot then
		tt:AddDoubleLine("Acquired Cost / Item", "|cff30d1580c (Looted / Free)|r", 0.90, 0.92, 0.95, 0.28, 0.88, 0.45)
	elseif row._isZeroCost then
		tt:AddDoubleLine("Cost / Item", "|cff30d1580c (" .. tostring(meta.shortLabel or "Manual") .. ")|r", 0.90, 0.92, 0.95, 0.28, 0.88, 0.45)
	else
		tt:AddDoubleLine("Cost / Item", tipMoney(ref.unitCost), 0.90, 0.92, 0.95, 0.96, 0.97, 0.99)
		local beLabel = (row._liveChannel == "vendor" or cut <= 0)
			and "Break-Even (0% fee)"
			or string.format("Break-Even (%d%% AH, excl. deposit)", cutPct)
		tt:AddDoubleLine(beLabel, tipMoney(ref.breakEven), 0.90, 0.92, 0.95, 1.0, 0.85, 0.35)
	end
	if eff > 0 then
		local plUnit = netUnit - ref.unitCost
		local plPctStr = (ref.unitCost > 0) and string.format(" (%+.1f%%)", (plUnit / ref.unitCost) * 100) or ""
		local plCol = plUnit >= 0 and { 0.28, 0.88, 0.45 } or { 1.00, 0.38, 0.36 }
		local plHex = plUnit >= 0 and "47e073" or "ff615c"
		local netLabel = (row._liveChannel == "vendor" or cut <= 0) and "Net / Item" or "AH Net / Item"
		tt:AddDoubleLine(netLabel, tipMoney(netUnit), 0.90, 0.92, 0.95, 0.96, 0.97, 0.99)
		local plMoney = formatSellCoinMoney(plUnit, plHex, true)
		tt:AddDoubleLine("Est. Profit / Item", plMoney .. "|cffd4d0c8" .. plPctStr .. "|r",
			0.90, 0.92, 0.95, plCol[1], plCol[2], plCol[3])
		if q > 1 then
			local basisQty = tonumber(meta.basisQty) or 0
			local totalLbl = (basisQty > 0 and basisQty < q)
				and string.format("Est. Total (x%d, ledger %d/%d)", q, math.floor(basisQty + 0.5), q)
				or string.format("Est. Total (x%d)", q)
			local plTotal = math.floor(q * eff * mult + 1e-9) - math.floor(ref.unitCost * q + 0.5)
			local plTotCol = plTotal >= 0 and { 0.28, 0.88, 0.45 } or { 1.00, 0.38, 0.36 }
			local plTotHex = plTotal >= 0 and "47e073" or "ff615c"
			tt:AddDoubleLine(totalLbl, formatSellCoinMoney(plTotal, plTotHex, true), 0.90, 0.92, 0.95, plTotCol[1], plTotCol[2], plTotCol[3])
		end
		if not row._liveIsComm and (row._liveBid or 0) > 0 and (ref.breakEven or 0) > 0
			and row._liveBid < ref.breakEven and eff >= ref.breakEven then
			tt:AddLine("Note: Starting Bid is below Break-Even.", 1.0, 0.68, 0.18, true)
		end
	end
	if meta.isEstimate then
		tt:AddLine("Estimated from current recipe reagent market prices (no ledger basis found).", 0.62, 0.66, 0.72, true)
	end
	local cur = row._lastCur
	local curItemID = cur and tonumber(cur.itemID) or 0
	if curItemID > 0 then
		local inv = (ns.Analytics and ns.Analytics.Inventory)
			or (_G.MerchantMasterAnalytics and _G.MerchantMasterAnalytics.Inventory)
		if inv and type(inv.GetBasisAutoResetPauseReason) == "function" then
			local econKey = row._econKey or (AHSellTab._h and AHSellTab._h.resolveSellEconKey and AHSellTab._h.resolveSellEconKey())
			local okP, pauseReason = pcall(inv.GetBasisAutoResetPauseReason, econKey, curItemID)
			if okP and type(pauseReason) == "string" and pauseReason ~= "" then
				local pauseTxt = (pauseReason:sub(1, 18) == "Auto-reset paused:")
					and pauseReason
					or ("Auto-reset paused: " .. pauseReason)
				tt:AddLine(pauseTxt, 0.72, 0.75, 0.80, true)
			end
		end
		if AHSellTab._h and AHSellTab._h.isMultiSuffixBoE and AHSellTab._h.isMultiSuffixBoE(cur) then
			tt:AddLine("Cost basis shared across suffixes", 0.68, 0.72, 0.78, true)
		end
	end
end

AHSellTab._h = {
	SELL_UNDERCUT_SPECS = SELL_UNDERCUT_SPECS,
	SELL_UNDERCUT_LABELS = SELL_UNDERCUT_LABELS,
	SELL_DUR_LABELS = SELL_DUR_LABELS,
	BAG_TILE_SZ = BAG_TILE_SZ,
	SELL_PRICES_ROW_H = SELL_PRICES_ROW_H,
	SELL_PRICES_VISIBLE_ROWS = SELL_PRICES_VISIBLE_ROWS,
	SELL_QUEUE_ROW_H = SELL_QUEUE_ROW_H,
	SELL_QUEUE_VISIBLE_ROWS = SELL_QUEUE_VISIBLE_ROWS,
	SELL_HISTORY_ROW_H = SELL_HISTORY_ROW_H,
	SELL_HISTORY_VISIBLE_ROWS = SELL_HISTORY_VISIBLE_ROWS,
	ensureBelowVendorPopup = ensureBelowVendorPopup,
	installBagPickupHook = installBagPickupHook,
	hideBelowVendorPopup = hideBelowVendorPopup,
	showBelowVendorPopup = showBelowVendorPopup,
	isWidgetFrame = isWidgetFrame,
	decorateObsidianWell = decorateObsidianWell,
	getGoblinSkinAsset = getGoblinSkinAsset,
	setTileIconInset = setTileIconInset,
	bagTilePlayPressPulse = bagTilePlayPressPulse,
	getQualityRGB = getQualityRGB,
	_suggestFmtUnsigned = { section = "mm_sell", signed = false, modeOverride = "no_copper" },
	_suggestFmtSigned = { section = "mm_sell", signed = true, modeOverride = "no_copper" },
	_suggestOvUnsigned = {},
	_suggestOvSigned = {},
	_suggestOvCount = 0,
	resolveSellEconKey = function()
		if type(ns.ResolveEconKey) == "function" then
			local okE, ek = pcall(ns.ResolveEconKey)
			if okE and type(ek) == "string" and ek ~= "" then return ek end
		end
		if type(ns.CurrentEconomyInfo) == "function" then
			local okE, info = pcall(ns.CurrentEconomyInfo)
			if okE and type(info) == "table" and type(info.effectiveKey) == "string" and info.effectiveKey ~= "" then
				return info.effectiveKey
			end
		end
		return nil
	end,
	isMultiSuffixBoE = function(cur)
		if type(cur) ~= "table" then return false end
		local suf = tonumber(cur.suffixID) or 0
		if suf ~= 0 then return true end
		local ad = ns.ArmoryData
		if type(cur.itemLink) == "string" and cur.itemLink ~= "" then
			if ad and type(ad.ResolveSuffixFromLink) == "function" then
				local okS, _, _, linkSuf = pcall(ad.ResolveSuffixFromLink, cur.itemLink)
				if okS and tonumber(linkSuf) and tonumber(linkSuf) ~= 0 then return true end
			else
				local rawSuf = cur.itemLink:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([%-]?%d+)")
				if rawSuf and tonumber(rawSuf) and tonumber(rawSuf) ~= 0 then return true end
			end
		end
		local itemID = tonumber(cur.itemID) or 0
		if itemID > 0 and ad then
			if type(ad.GetSellPriceIfLoaded) == "function" then
				local okD, _, df = pcall(ad.GetSellPriceIfLoaded, itemID)
				if okD and tonumber(df) and tonumber(df) > 0 then return true end
			end
			if type(ad.GetItem) == "function" and (type(ad.IsLoaded) ~= "function" or ad.IsLoaded() == true) then
				local okI, rec = pcall(ad.GetItem, itemID)
				if okI and type(rec) == "table" and (tonumber(rec.dynFlags) or 0) > 0 then return true end
			end
			if type(ad.GetItemSuffixPool) == "function" then
				local okP, pool = pcall(ad.GetItemSuffixPool, itemID)
				if okP and type(pool) == "table" and next(pool) ~= nil then return true end
			end
		end
		return false
	end,
	formatSuggestMoney = function(copper, overrideHex, signed)
		local num = tonumber(copper)
		if not num or num ~= num or num == math.huge or num == -math.huge then
			return palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "-|r"
		end
		local v = math.floor(math.abs(num) + 0.5)
		if v >= 10000 and (v % 100) == 0 and ns.Theme and type(ns.Theme.FormatCurrency) == "function" then
			local H = AHSellTab._h
			local hasOv = type(overrideHex) == "string" and overrideHex ~= ""
			if hasOv then
				local p = getPal()
				local st = ns.Theme.GetCurrencySectionState and ns.Theme.GetCurrencySectionState("mm_sell")
				local isCurCol = (st and st.colorMode == "currency") and true or false
				local modeKey = (p and p.mode) or ""
				local skinKey = (p and p.skin) or (ns.Theme.GetSkin and ns.Theme.GetSkin()) or ""
				if H._suggestOvPalRef ~= p or H._suggestOvMode ~= modeKey or H._suggestOvSkin ~= skinKey or H._suggestOvCurCol ~= isCurCol then
					for k in pairs(H._suggestOvUnsigned) do H._suggestOvUnsigned[k] = nil end
					for k in pairs(H._suggestOvSigned) do H._suggestOvSigned[k] = nil end
					H._suggestOvCount = 0
					H._suggestOvPalRef = p
					H._suggestOvMode = modeKey
					H._suggestOvSkin = skinKey
					H._suggestOvCurCol = isCurCol
				end
				local bucket = signed and H._suggestOvSigned or H._suggestOvUnsigned
				local fmtOpts = bucket[overrideHex]
				if not fmtOpts then
					if H._suggestOvCount >= 64 then
						for k in pairs(H._suggestOvUnsigned) do H._suggestOvUnsigned[k] = nil end
						for k in pairs(H._suggestOvSigned) do H._suggestOvSigned[k] = nil end
						H._suggestOvCount = 0
					end
					local cleanHex = overrideHex:gsub("^|[cC]%x%x", "")
					local ovPal = {
						hexText = cleanHex,
						hexPositive = cleanHex,
						hexRed = cleanHex,
						hexGold = isCurCol and cleanHex or ((p and p.hexGold) or "ffd60a"),
						hexSilver = isCurCol and cleanHex or ((p and p.hexSilver) or "c7c7cc"),
						hexCopper = isCurCol and cleanHex or ((p and p.hexCopper) or "e08a5e"),
						hexMuted = (p and p.hexMuted) or "98989d",
					}
					fmtOpts = { section = "mm_sell", signed = signed and true or false, modeOverride = "no_copper", paletteOverride = ovPal }
					bucket[overrideHex] = fmtOpts
					H._suggestOvCount = H._suggestOvCount + 1
				end
				return ns.Theme.FormatCurrency(num, fmtOpts)
			end
			return ns.Theme.FormatCurrency(num, signed and H._suggestFmtSigned or H._suggestFmtUnsigned)
		end
		return formatSellCoinMoney(num, overrideHex, signed)
	end,
	paintSellSuggestRowChrome = function(row, isLight, stateKind, hovered)
		if not (row and row.plate) then return end
		if stateKind == "warn" then
			if isLight then
				row.plate:SetFill(0.99, 0.94, 0.84, 0.96)
				if hovered then
					row.plate:SetStroke(0.92, 0.56, 0.10, 1.0)
				else
					row.plate:SetStroke(0.82, 0.48, 0.08, 0.85)
				end
			else
				row.plate:SetFill(0.24, 0.14, 0.04, 0.92)
				if hovered then
					row.plate:SetStroke(1.00, 0.78, 0.30, 1.0)
				else
					row.plate:SetStroke(0.96, 0.64, 0.18, 0.86)
				end
			end
		else
			if isLight then
				row.plate:SetFill(0.89, 0.95, 0.99, 0.96)
				if hovered then
					row.plate:SetStroke(0.10, 0.56, 0.88, 0.98)
				else
					row.plate:SetStroke(0.14, 0.48, 0.72, 0.72)
				end
			else
				row.plate:SetFill(0.05, 0.13, 0.18, 0.90)
				if hovered then
					row.plate:SetStroke(0.52, 0.88, 0.98, 0.98)
				else
					row.plate:SetStroke(0.34, 0.76, 0.88, 0.70)
				end
			end
		end
	end,
	anchorSellSuggestRow = function()
		local row = AHSellTab.sellSuggestRow
		local zone1 = AHSellTab.sellZone1
		if not (row and zone1) then return end
		local z1Pad = (AHSellTab._isWideTopBar ~= false) and 8 or 6
		local costShown = (AHSellTab.sellCostRow ~= nil and AHSellTab.sellCostRow:IsShown() == true)
		local yOff = costShown and 22 or 4
		local fullZ1W = AHSellTab._lastFullZ1W or math.max(140, ((zone1.GetWidth and zone1:GetWidth()) or 274) - z1Pad * 2)
		if row._anchorY ~= yOff or row._anchorPad ~= z1Pad or row._anchorW ~= fullZ1W then
			row._anchorY = yOff
			row._anchorPad = z1Pad
			row._anchorW = fullZ1W
			row:ClearAllPoints()
			row:SetPoint("BOTTOMLEFT", zone1, "BOTTOMLEFT", z1Pad, yOff)
			row:SetPoint("BOTTOMRIGHT", zone1, "BOTTOMRIGHT", -z1Pad, yOff)
			row:SetWidth(fullZ1W)
		end
	end,
	updateSellSuggestReadout = function(of, cur, isLight)
		local row = AHSellTab.sellSuggestRow
		local fs = AHSellTab.sellSuggestFs
		if not (row and fs) then return end
		local H = AHSellTab._h
		local C = AHSellTab._c
		H.anchorSellSuggestRow()
		if not cur or cur.status == "done" or (tonumber(cur.remaining) or 0) <= 0
			or cur.channel == "vendor" or cur.isSoulbound == true
			or not (of and type(of.ResolveSellSuggestRef) == "function") then
			row._suggestRef = nil
			row._lastCur = nil
			row._stateKind = "normal"
			C.setShown(row, false)
			return
		end
		local costRow = AHSellTab.sellCostRow
		local costRef = (costRow and costRow._lastCur == cur) and costRow._costRef or resolveSellCostRef(cur)
		local econKey = (costRef and costRef.econKey) or H.resolveSellEconKey()
		local okS, sref = pcall(of.ResolveSellSuggestRef, cur, costRef, econKey)
		if not okS or type(sref) ~= "table" or not (tonumber(sref.suggestCopper) and sref.suggestCopper > 0) then
			row._suggestRef = nil
			row._lastCur = nil
			row._stateKind = "normal"
			C.setShown(row, false)
			return
		end
		local lightMode = (isLight ~= nil) and (isLight == true) or isLightTheme()
		local efe = ns.EquipFlipperEngine
		local efRow = nil
		if efe and type(efe.GetCachedVariantRow) == "function" and type(cur.itemLink) == "string" and cur.itemLink ~= "" then
			local okEf, r = pcall(efe.GetCachedVariantRow, econKey, cur.itemLink, cur.itemLevel)
			if okEf and type(r) == "table" then efRow = r end
		end
		local safeExitCap = tonumber(sref.safeExitCap)
			or (efRow and (tonumber(efRow.safeExitCap) or tonumber(efRow.compCeilingCap))) or nil
		local fairClearPrice = tonumber(sref.fairClearPrice)
			or (efRow and (tonumber(efRow.fairClearPrice) or tonumber(efRow.avgSellCopper) or tonumber(efRow.targetSellCopper))) or nil
		local sellOddsPct = tonumber(sref.sellOddsPct)
			or (efRow and tonumber(efRow.sellOddsPct)) or nil
		local dmr8h = tonumber(sref.dmr8h)
			or (efRow and tonumber(efRow.dmr8h)) or nil
		local unitDep = math.max(0, tonumber(sref.unitDeposit) or 0)
		local estProfit = tonumber(sref.estProfitPerItem) or 0
		if dmr8h == nil and estProfit > 0 and unitDep > 0 then
			dmr8h = unitDep / estProfit
		end
		local isBasePrior = (sref.isBasePrior == true) or (sref.isSuffixBlind == true)
			or (sref.source == "base_prior")
			or (efRow ~= nil and (efRow.isBasePrior == true or efRow.isSuffixBlind == true or efRow.tier == "T4"))
		local hasM5 = (safeExitCap ~= nil and safeExitCap > 0)
			or (sref.fairClearPrice ~= nil and tonumber(sref.fairClearPrice) and tonumber(sref.fairClearPrice) > 0)
			or (efRow ~= nil and tonumber(efRow.fairClearPrice) and tonumber(efRow.fairClearPrice) > 0)
			or (sellOddsPct ~= nil)
		local isDmr2h = (dmr8h ~= nil and dmr8h > 0.20)
		local isDepWarn = (sref.depositCaution == true) or isDmr2h
		local expFailedRelists = tonumber(sref.expectedFailedRelists)
			or (efRow and tonumber(efRow.expectedFailedRelists))
			or ((sellOddsPct and sellOddsPct > 0 and sellOddsPct < 100) and ((100 - sellOddsPct) / sellOddsPct) or nil)
		if expFailedRelists == nil then
			local md = ns.MarketDefense
			local vel = (cur.itemID and ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocityRaw) == "function")
				and ns.Pricing.GetItemSnapshotVelocityRaw(cur.itemID, econKey) or nil
			if md and type(md.EvalCompetitionAndFill) == "function" and type(vel) == "table"
				and (tonumber(vel.estDailySold) or 0) > 0 then
				local h24 = (ns.Pricing and type(ns.Pricing.GetItemSnapshotHist24) == "function")
					and ns.Pricing.GetItemSnapshotHist24(cur.itemID, econKey) or nil
				local sellersEst = math.max(1, tonumber(cur.shieldCompSellers) or 1)
				local uc24 = (type(md.ComputeUndercutFreq24h) == "function")
					and md.ComputeUndercutFreq24h(h24, sellersEst) or 0.25
				local _, _, _, burnC = md.EvalCompetitionAndFill(
					sellersEst,
					math.max(1, tonumber(cur.shieldTotalCompQty) or 1),
					vel.estDailySold,
					0.15,
					1,
					uc24,
					cur.isCommodity == true,
					8,
					0,
					0
				)
				expFailedRelists = tonumber(burnC) or 0.5
			else
				expFailedRelists = 0.5
			end
		end
		local estGross = math.max(0, (safeExitCap or fairClearPrice or tonumber(sref.suggestCopper) or 0))
		local rawStopBudget = math.floor(unitDep * expFailedRelists + 0.5)
		local maxStopCap = math.floor(estGross * 0.25 + 0.5)
		local stopBudget = (maxStopCap > 0) and math.min(rawStopBudget, maxStopCap) or rawStopBudget

		local stateKind = (sref.belowFloor == true or isDepWarn) and "warn" or "normal"
		row._suggestRef = sref
		row._efRow = efRow
		row._safeExitCap = safeExitCap
		row._fairClearPrice = fairClearPrice
		row._sellOddsPct = sellOddsPct
		row._dmr8h = dmr8h
		row._isBasePrior = isBasePrior
		row._isDmr2h = isDmr2h
		row._expFailedRelists = expFailedRelists
		row._depBudget48h = stopBudget
		row._depBudgetMax25 = maxStopCap
		row._lastCur = cur
		row._lastLight = lightMode
		row._stateKind = stateKind

		local wide = (AHSellTab._isWideTopBar ~= false) and (((row.GetWidth and row:GetWidth()) or 0) >= 200)
		local warnHex = palHex("hexWarning", "ff9230")
		local posHex = palHex("hexPositive", "30d158")
		local mutedHex = palTextHex("hexMutedText", "hexMuted", "aeaeb2")
		local dangerHex = palTextHex("hexDangerText", "hexDanger", "ff7074")
		local infoHex = palHex("hexInfo", "56d4e8")
		local priorPfx = isBasePrior and "~" or ""
		local durBadge = isDmr2h and (warnHex .. "2h!|r") or (mutedHex .. "8h|r")
		local txt
		if sref.belowFloor == true then
			local priceStr = H.formatSuggestMoney(sref.suggestCopper, warnHex, false)
			if wide then
				txt = warnHex .. "Sug: |r" .. priorPfx .. priceStr .. " " .. warnHex .. "(Mkt < BE)|r"
			else
				txt = warnHex .. "Sug: |r" .. priorPfx .. priceStr .. " " .. warnHex .. ((hasM5 and isDmr2h) and "2h!" or "(!)") .. "|r"
			end
		else
			local displayCopper = (safeExitCap and safeExitCap > 0) and safeExitCap or sref.suggestCopper
			local priceStr = H.formatSuggestMoney(displayCopper, nil, false)
			if wide then
				local parts = {}
				if hasM5 then
					parts[#parts + 1] = (safeExitCap and safeExitCap > 0) and "Safe Cap" or "Safe"
				else
					local tagStr = tostring(sref.tag or "")
					if tagStr ~= "" then parts[#parts + 1] = tagStr end
				end
				if sref.hasCost and tonumber(sref.estProfitPerItem) ~= nil then
					local profHex = (sref.estProfitPerItem >= 0) and posHex or dangerHex
					parts[#parts + 1] = H.formatSuggestMoney(sref.estProfitPerItem, profHex, true) .. mutedHex
				end
				if sellOddsPct ~= nil then
					parts[#parts + 1] = string.format("%.0f%%", sellOddsPct)
				end
				if hasM5 or isDmr2h then
					parts[#parts + 1] = isDmr2h and (warnHex .. "2h!|r" .. mutedHex) or "8h"
				end
				local metaStr = table.concat(parts, " | ")
				if metaStr ~= "" then
					txt = infoHex .. "Sug: |r" .. mutedHex .. priorPfx .. "|r" .. priceStr .. mutedHex .. " (" .. metaStr .. ")|r"
				else
					txt = infoHex .. "Sug: |r" .. mutedHex .. priorPfx .. "|r" .. priceStr
				end
				if sref.depositCaution == true and not isDmr2h then
					txt = txt .. " " .. warnHex .. "| High Dep|r"
				end
			else
				local warnSuffix = isDmr2h and (" " .. warnHex .. "2h!|r") or (isDepWarn and (" " .. warnHex .. "(!)|r") or "")
				txt = infoHex .. "Sug: |r" .. mutedHex .. priorPfx .. "|r" .. priceStr .. warnSuffix
			end
		end
		C.setText(fs, txt)
		local cKey = (lightMode and "L:" or "D:") .. stateKind
		if row._suggestChromeKey ~= cKey then
			row._suggestChromeKey = cKey
			H.paintSellSuggestRowChrome(row, lightMode, stateKind, row._hovered == true)
		end
		C.setShown(row, true)
	end,
	onSellSuggestClick = function(self, button, clearFocusFn)
		local of = getOrderFlow()
		local st = of and of.GetState and of.GetState()
		local sl = st and st.stages and st.stages.sell
		local cur = sl and sl.items and sl.items[sl.activeIndex]
		if not (cur and cur.status ~= "done" and (tonumber(cur.remaining) or 0) > 0) then return end
		if sl.pendingPost ~= nil or not of.SetSellItemPrice then return end
		local sref = self and self._suggestRef
		local suggestCopper = sref and tonumber(sref.suggestCopper) or 0
		local isReset = (button == "RightButton") or ((_G.IsShiftKeyDown and _G.IsShiftKeyDown()) == true)
		if (not isReset) and suggestCopper <= 0 then return end
		if type(clearFocusFn) == "function" then
			clearFocusFn()
		elseif AHSellTab.clearSellInputFocus then
			AHSellTab.clearSellInputFocus()
		end
		local isComm = of.IsSellItemCommodity and of.IsSellItemCommodity(cur)
		local curBid = tonumber(cur.bidPrice) or 0
		local prevSerial = AHSellTab._renderSerial or 0
		AHSellTab._forceSyncPriceBoxes = true
		local okCall
		if isReset then
			okCall = pcall(of.SetSellItemPrice, sl.activeIndex, nil, nil)
		else
			local newBid = (not isComm and (cur.bidFromListing or curBid >= suggestCopper)) and 0 or nil
			okCall = pcall(of.SetSellItemPrice, sl.activeIndex, suggestCopper, newBid)
		end
		if okCall and (AHSellTab._renderSerial or 0) == prevSerial then
			pcall(AHSellTab.Render)
		end
		AHSellTab._forceSyncPriceBoxes = false
		AHSellTab.SyncSpaceBinding()
	end,
	onSellSuggestEnter = function(self)
		self._hovered = true
		local H = AHSellTab._h
		H.paintSellSuggestRowChrome(self, isLightTheme(), self._stateKind or "normal", true)
		local tt = _G.GameTooltip
		local sref = self._suggestRef
		if not (tt and type(sref) == "table") then return end
		local function tipMoney(copper, signed)
			local tp = ns.TooltipPrefs
			if tp and type(tp.FormatMoney) == "function" then
				return tp.FormatMoney(copper, false, signed)
			end
			return formatSellCoinMoney(copper, "f2f2f7", signed)
		end
		tt:SetOwner(self, "ANCHOR_TOP")
		tt:AddLine("Suggested Sale Price", 1.0, 0.85, 0.35)
		local postQty = math.max(1, math.floor(tonumber(sref.postQty) or 1))
		local unitValStr = tipMoney(sref.suggestCopper)
		if postQty > 1 then
			tt:AddDoubleLine(string.format("Unit Price (x%d stack)", postQty),
				unitValStr .. " (" .. tipMoney((tonumber(sref.suggestCopper) or 0) * postQty) .. " total)",
				0.90, 0.92, 0.95, 0.96, 0.97, 0.99)
		else
			tt:AddDoubleLine("Unit Price", unitValStr, 0.90, 0.92, 0.95, 0.96, 0.97, 0.99)
		end
		local srcDesc = tostring(sref.sourceLabel or sref.source or "Market")
		if sref.tag and sref.tag ~= "" and not srcDesc:find(tostring(sref.tag), 1, true) then
			srcDesc = srcDesc .. " [" .. tostring(sref.tag) .. "]"
		end
		tt:AddDoubleLine("Source & Formula", srcDesc, 0.84, 0.86, 0.90, 1.0, 0.85, 0.35)
		local estProfit = tonumber(sref.estProfitPerItem) or 0
		local plPos = estProfit >= 0
		local plHex = plPos and "47e073" or "ff615c"
		local plR, plG, plB = plPos and 0.28 or 1.00, plPos and 0.88 or 0.38, plPos and 0.45 or 0.36
		tt:AddDoubleLine("Est. Profit / Item", formatSellCoinMoney(estProfit, plHex, true), 0.90, 0.92, 0.95, plR, plG, plB)
		if sref.hasCost and (tonumber(sref.costPerUnit) or 0) > 0 and tonumber(sref.roiPct) ~= nil then
			tt:AddDoubleLine("ROI (on Cost)", string.format("%+.1f%%", sref.roiPct), 0.90, 0.92, 0.95, plR, plG, plB)
		end
		if tonumber(sref.marginPct) ~= nil then
			tt:AddDoubleLine("Margin (on Sale)", string.format("%+.1f%%", sref.marginPct), 0.90, 0.92, 0.95, plR, plG, plB)
		end
		local depLine = "Upfront Deposit (refunded on sale): "
			.. tipMoney(sref.stackDeposit or 0)
			.. " | 1-Fail BE: "
			.. tipMoney(sref.oneFailBE or 0)
		if sref.depositCaution == true or self._isDmr2h == true then
			tt:AddLine(depLine, 1.0, 0.68, 0.18, true)
			if sref.depositCaution == true then
				tt:AddLine("Caution: 1 failed relist deposit exceeds 35% of est. profit per item.", 1.0, 0.68, 0.18, true)
			end
			if self._isDmr2h == true then
				tt:AddLine(string.format("Duration Advice: Use 2h! (8h DMR %.0f%% > 20%% threshold).", (self._dmr8h or 0) * 100), 1.0, 0.68, 0.18, true)
			end
		else
			tt:AddLine(depLine, 0.76, 0.80, 0.86, true)
		end
		if (self._safeExitCap and self._safeExitCap > 0) or (self._fairClearPrice and self._fairClearPrice > 0) then
			local capTxt = (self._safeExitCap and self._safeExitCap > 0) and tipMoney(self._safeExitCap) or "n/a"
			local fairTxt = (self._fairClearPrice and self._fairClearPrice > 0) and tipMoney(self._fairClearPrice) or "n/a"
			local priorNote = self._isBasePrior and " (~base prior)" or ""
			tt:AddDoubleLine("Safe Exit Cap vs Fair Clear", capTxt .. " vs " .. fairTxt .. priorNote, 0.90, 0.92, 0.95, 0.56, 0.84, 0.96)
		end
		if (self._depBudget48h or 0) > 0 or (self._depBudgetMax25 or 0) > 0 then
			local expF = tonumber(self._expFailedRelists) or 0
			local budTxt = tipMoney(self._depBudget48h or 0)
				.. " (cap " .. tipMoney(self._depBudgetMax25 or 0)
				.. string.format(", %.1f exp fails)", expF)
			tt:AddDoubleLine("48h Stop-Loss Deposit Budget", budTxt, 0.90, 0.92, 0.95, 0.76, 0.80, 0.86)
		end
		local liveMin = tonumber(sref.liveMinCopper)
		if liveMin and liveMin > 0 then
			local diffStr = ""
			if tonumber(sref.netVsLive) ~= nil then
				local dv = tonumber(sref.netVsLive)
				if dv == 0 then
					diffStr = " (match)"
				else
					diffStr = " (" .. formatSellCoinMoney(dv, dv > 0 and "ffb340" or "47e073", true) .. ")"
				end
			end
			local lr, lg, lb = (sref.belowFloor == true) and 1.0 or 0.96, (sref.belowFloor == true) and 0.68 or 0.97, (sref.belowFloor == true) and 0.18 or 0.99
			tt:AddDoubleLine("vs Live Min AH", tipMoney(liveMin) .. diffStr, 0.90, 0.92, 0.95, lr, lg, lb)
		end
		if sref.belowFloor == true then
			tt:AddLine("Warning: Live AH is below Break-Even (" .. tipMoney(sref.floorCopper or 0) .. ").", 1.0, 0.68, 0.18, true)
		end
		tt:AddLine("Left-click: Fill Buyout | Right-click: Reset to Live", 0.56, 0.84, 0.96)
		if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
		tt:Show()
	end,
	onSellSuggestLeave = function(self)
		self._hovered = false
		AHSellTab._h.paintSellSuggestRowChrome(self, isLightTheme(), self._stateKind or "normal", false)
		if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
	end,
	-- Zero-alloc active undercut check against AHCancelEngine.GetState().ownedRows
	hasActiveUndercutForItem = function(cur)
		if type(cur) ~= "table" or not cur.itemID or cur.itemID <= 0 then return false end
		local eng = ns.AHCancelEngine
		if not (eng and type(eng.GetState) == "function") then return false end
		local st = eng.GetState()
		local rows = st and st.ownedRows
		if type(rows) ~= "table" or #rows == 0 then return false end
		local cid = cur.itemID
		local isComm = (cur.isCommodity == true)
		local curSuf = (not isComm) and (tonumber(cur.suffixID) or 0) or 0
		if (not isComm) and curSuf == 0 and type(cur.itemLink) == "string" and cur.itemLink ~= "" then
			if cur._ucSufLink == cur.itemLink then
				curSuf = cur._ucSufID or 0
			else
				local ad = ns.ArmoryData
				if ad and type(ad.ResolveSuffixFromLink) == "function" then
					local okS, _, _, ls = pcall(ad.ResolveSuffixFromLink, cur.itemLink)
					if okS and tonumber(ls) then curSuf = math.floor(tonumber(ls)) end
				end
				cur._ucSufLink = cur.itemLink
				cur._ucSufID = curSuf
			end
		end
		for i = 1, #rows do
			local r = rows[i]
			if r and r.itemID == cid and (not r.isSold) and (not r.isCanceled) and (not r.pendingCancel)
				and r.liveScanned == true and r.status == "undercut" then
				if isComm or curSuf == 0 then
					return true
				end
				local rSuf = (r.compareKey and tonumber(r.compareKey.itemSuffix))
					or (r.itemKey and tonumber(r.itemKey.itemSuffix)) or 0
				if rSuf == 0 or rSuf == curSuf then
					return true
				end
			end
		end
		return false
	end,
	-- Dynamic deposit & Max Relists Before Loss hover tooltip on sellDepRow
	onSellDepEnter = function(self)
		local tt = _G.GameTooltip
		if not (tt and tt.SetOwner) then return end
		tt:SetOwner(self, "ANCHOR_TOP")
		tt:AddLine("Auction Deposit & Relist Burn", 1.0, 0.85, 0.35)
		tt:AddLine("Upfront deposit refunded on sale; forfeited if canceled or expired.", 0.84, 0.86, 0.90, true)
		local cur = self._curItem
		local of = getOrderFlow()
		local q = math.max(1, tonumber(self._postQty) or 1)
		local curDur = tonumber(self._curDur) or 2
		local curDep = math.max(0, tonumber(self._dep) or 0)
		local function tipMoney(copper)
			if ns.FormatMoneyCompact then return ns.FormatMoneyCompact(copper) end
			return formatSellCoinMoney(copper)
		end
		if cur and of and type(of.ComputeSellDeposit) == "function" then
			local r1 = of.ComputeSellDeposit(cur, 1, q)
			local r2 = of.ComputeSellDeposit(cur, 2, q)
			local r3 = of.ComputeSellDeposit(cur, 3, q)
			local d1 = math.max(0, math.floor(tonumber(r1) or 0))
			local d2 = math.max(0, math.floor(tonumber(r2) or 0))
			local d3 = math.max(0, math.floor(tonumber(r3) or 0))
			tt:AddDoubleLine("2h / 8h / 24h Deposit",
				tipMoney(d1) .. "  /  " .. tipMoney(d2) .. "  /  " .. tipMoney(d3),
				0.90, 0.92, 0.95, 0.96, 0.97, 0.99)
		end
		local costRow = AHSellTab.sellCostRow
		local ref = (costRow and costRow._lastCur == cur) and costRow._costRef or nil
		local netTot = tonumber(self._netTotal) or 0
		if ref and (not costRow._isLoot) and (not costRow._isZeroCost) and (tonumber(ref.unitCost) or 0) > 0 and netTot > 0 then
			local estProfitTotal = netTot - math.floor(ref.unitCost * q + 0.5)
			if curDep > 0 then
				if estProfitTotal > 0 then
					local pctOfProfit = (curDep / estProfitTotal) * 100
					local maxRelists = math.floor(estProfitTotal / curDep)
					local lr, lg, lb = (maxRelists <= 2) and 1.0 or 0.30, (maxRelists <= 2) and 0.65 or 0.88, (maxRelists <= 2) and 0.18 or 0.45
					tt:AddDoubleLine("Deposit / Est. Profit", string.format("%.1f%% (%s)", pctOfProfit, SELL_DUR_LABELS[curDur] or "8h"), 0.90, 0.92, 0.95, lr, lg, lb)
					tt:AddDoubleLine("Max Relists Before Loss", tostring(maxRelists), 0.90, 0.92, 0.95, lr, lg, lb)
				else
					tt:AddDoubleLine("Max Relists Before Loss", "0 (Below Break-Even)", 0.90, 0.92, 0.95, 1.0, 0.38, 0.36)
				end
			end
		elseif curDep > 0 then
			tt:AddDoubleLine("Max Relists Before Loss", "N/A (no cost basis)", 0.90, 0.92, 0.95, 0.72, 0.76, 0.82)
		end
		if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
		tt:Show()
	end,
	-- Zero-shift shield notice banner + pooled sellShieldOverrideBtn updater (cached -> 0 alloc steady state)
	updateShieldNotice = function(cur, sl, isLight, themeSig)
		local bar = AHSellTab.noticeBar
		local fs = AHSellTab.noticeFs
		local btn = AHSellTab.sellShieldOverrideBtn
		if not (bar and fs) then return end
		local C = AHSellTab._c
		local hasPriority = (sl ~= nil and (sl.warningConfirm ~= nil or sl.pendingPost ~= nil))
		local shState = (not hasPriority and cur ~= nil) and cur.shieldState or nil
		local isShieldBanner = (shState == "lowball_wick" or shState == "lowball_wick_solo"
			or shState == "upward_spike" or shState == "sandwich_clamped"
			or shState == "deep_lowball_wall" or shState == "self_lowball"
			or shState == "deep_spike_warn" or shState == "thin_spread_info"
			or shState == "bid_only")
		local shBypass = (cur ~= nil and cur.shieldBypassed == true)
		local shSerial = (cur ~= nil and cur.shieldScanSerial) or 0
		local wide = (AHSellTab._isWideTopBar ~= false)
		local rawNotice = sl and sl.notice or nil
		local rawKind = sl and sl.noticeKind or nil

		if bar._snCur == cur and bar._snSerial == shSerial and bar._snBypass == shBypass
			and bar._snState == shState and bar._snPriority == hasPriority
			and bar._snNotice == rawNotice and bar._snKind == rawKind
			and bar._snLight == isLight and bar._snWide == wide and bar._snSkin == themeSig then
			return
		end
		bar._snCur = cur
		bar._snSerial = shSerial
		bar._snBypass = shBypass
		bar._snState = shState
		bar._snPriority = hasPriority
		bar._snNotice = rawNotice
		bar._snKind = rawKind
		bar._snLight = isLight
		bar._snWide = wide
		bar._snSkin = themeSig

		local effNotice = rawNotice
		local effKind = rawKind
		local btnAction, btnLabel = nil, nil

		if isShieldBanner and cur then
			local fmt = ns.FormatMoneyCompact
			local function fm(c)
				return (fmt and c and c > 0) and fmt(c) or "0c"
			end
			effKind = (shState == "thin_spread_info") and "info" or "warning"
			if shBypass then
				if shState == "self_lowball" and (cur.liveUnit or 0) > 0 then
					effNotice = string.format("Shield ignored: matching own listing (%s).", fm(cur.liveUnit))
				else
					effNotice = string.format("Shield ignored: matching Ask #1 (%s).", fm(cur.shieldRawAsk1))
				end
				btnAction = "reenable"
				btnLabel = "Re-enable"
			elseif shState == "lowball_wick" then
				effNotice = string.format("Lowball bait skipped: %du @ %s (%d%% depth) -> Ask #2 (%s, %du).",
					cur.shieldSkippedQty or 1, fm(cur.shieldRawAsk1), cur.shieldAsk1DepthPct or 0,
					fm(cur.shieldAsk2Price or cur.shieldAnchorPrice), cur.shieldAsk2Qty or 0)
				btnAction = "bypass"
				btnLabel = "Match Ask #1"
			elseif shState == "lowball_wick_solo" then
				effNotice = string.format("%du bait @ %s vs %s body -> anchored to %s body.",
					cur.shieldAsk1Qty or 1, fm(cur.shieldRawAsk1), fm(cur.shieldBodyPrice), fm(cur.shieldBodyPrice))
				btnAction = "bypass"
				btnLabel = "Match Ask #1"
			elseif shState == "upward_spike" then
				effNotice = string.format("Spike capped: %du @ %s vs %s body -> anchored to %s.",
					cur.shieldAsk1Qty or 1, fm(cur.shieldRawSpikePrice), fm(cur.shieldBodyPrice), fm(cur.shieldAnchorPrice))
				btnAction = "bypass"
				btnLabel = "Match Ask #1"
			elseif shState == "sandwich_clamped" then
				effNotice = string.format("Bait (%s) & spike (%s) skipped -> anchored to %s.",
					fm(cur.shieldRawAsk1), fm(cur.shieldRawSpikePrice), fm(cur.shieldAnchorPrice))
				btnAction = "bypass"
				btnLabel = "Match Ask #1"
			elseif shState == "deep_lowball_wall" then
				effNotice = string.format("Deep wall: %du (%d%% depth) @ %s vs %s body. Check loss.",
					cur.shieldAsk1Qty or 0, cur.shieldAsk1DepthPct or 0, fm(cur.shieldRawAsk1), fm(cur.shieldBodyPrice))
				if (cur.shieldBodyPrice or 0) > 0 then
					btnAction = "use_body"
					btnLabel = "Use Body"
				end
			elseif shState == "self_lowball" then
				effNotice = string.format("Own 1u lowball skipped -> anchored to rival (%s).", fm(cur.shieldAnchorPrice))
				btnAction = "bypass"
				btnLabel = "Match Own"
			elseif shState == "deep_spike_warn" then
				effNotice = string.format("Market +200%% vs body (%s) - high relist risk.", fm(cur.shieldBodyPrice))
			elseif shState == "thin_spread_info" then
				effNotice = string.format("Wide spread: %s vs %s (no history).", fm(cur.shieldRawAsk1), fm(cur.shieldAsk2Price))
			elseif shState == "bid_only" then
				effNotice = "Bid-only market (no buyouts) - verify Buyout price."
			end
		end

		local showBtn = (btn ~= nil and btnAction ~= nil)
		if btn then
			btn._action = btnAction
			if showBtn then
				local bw = wide and 108 or 92
				if btn._lastW ~= bw then
					btn._lastW = bw
					btn:SetWidth(bw)
				end
				C.setBtnText(btn, btnLabel or "Match Ask #1")
				C.syncBtn(btn, true, "sh:" .. themeSig,
					isLight and SELL_STATIC.shieldBtnFillL or SELL_STATIC.shieldBtnFillD,
					isLight and SELL_STATIC.shieldBtnStrokeL or SELL_STATIC.shieldBtnStrokeD,
					isLight and SELL_STATIC.shieldBtnTextL or SELL_STATIC.shieldBtnTextD)
				C.setShown(btn, true)
			else
				C.setShown(btn, false)
			end
		end

		if bar._snBtnShown ~= showBtn then
			bar._snBtnShown = showBtn
			fs:ClearAllPoints()
			fs:SetPoint("LEFT", bar, "LEFT", 8, 0)
			if showBtn and btn then
				fs:SetPoint("RIGHT", btn, "LEFT", -6, 0)
			else
				fs:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
			end
		end
		AHChrome.PaintNoticeBanner(bar, fs, effNotice, effKind, isLight)
	end,
	onHistorySparkEnter = function(self)
		local tt = _G.GameTooltip
		local cnt = tonumber(self._pointCount) or 0
		local meta = self._pointMeta
		if not (tt and cnt >= 2 and type(meta) == "table") then return end
		tt:SetOwner(self, "ANCHOR_TOP")
		tt:AddLine(tostring(self._tipTitle or "Price History"), 1.0, 0.85, 0.35)
		if self._tipSummary and self._tipSummary ~= "" then
			tt:AddLine(self._tipSummary, 0.90, 0.92, 0.95)
		end
		if self._minP and self._maxP then
			tt:AddDoubleLine("Range", formatSellCoinMoney(self._minP) .. " - " .. formatSellCoinMoney(self._maxP), 0.72, 0.76, 0.82, 0.96, 0.97, 0.99)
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
				local valTxt = formatSellCoinMoney(hm.price) .. ((hm.qty and hm.qty > 0) and (" (" .. tostring(hm.qty) .. ")") or "")
				tt:AddDoubleLine("> " .. tostring(hm.label), valTxt, 1.0, 0.85, 0.35, 1.0, 0.95, 0.70)
			end
		end
		for i = startI, cnt do
			local m = meta[i]
			if m then
				local isHov = (hoverIdx == i)
				local lbl = isHov and ("> " .. tostring(m.label)) or tostring(m.label)
				local valTxt = formatSellCoinMoney(m.price) .. ((m.qty and m.qty > 0) and (" (" .. tostring(m.qty) .. ")") or "")
				if isHov then
					tt:AddDoubleLine(lbl, valTxt, 1.0, 0.85, 0.35, 1.0, 0.95, 0.70)
				else
					tt:AddDoubleLine(lbl, valTxt, 0.82, 0.85, 0.90, 0.96, 0.97, 0.99)
				end
			end
		end
		if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(tt) end
		tt:Show()
	end,
}

local function buildUI()
	if initialized then return end
	initialized = true
	local H = AHSellTab._h
	H.ensureBelowVendorPopup()
	H.installBagPickupHook()

	local ahf = _G.AuctionHouseFrame
	local parentFrame = H.isWidgetFrame(ahf) and ahf or UIParent
	tabFrame = CreateFrame("Frame", "MerchantMasterAHSellTabFrame", parentFrame)
	tabFrame:SetSize(784, 486)
	tabFrame:Hide()
	tabFrame.bgPlate = ns.Theme.NineApple(tabFrame, "glass_r12",
		{ 0.03, 0.08, 0.05, 0.94 },
		{ 0.83, 0.64, 0.24, 0.72 },
		{ layer = "BACKGROUND", sub = 0, cornerSize = 10, noSpecular = true })

	local function syncTabBagEvent(active)
		if not tabFrame then return end
		if active then
			if tabFrame._mmBagEventRegistered then return end
			if tabFrame.RegisterEvent then
				pcall(tabFrame.RegisterEvent, tabFrame, "BAG_UPDATE_DELAYED")
				tabFrame._mmBagEventRegistered = true
			end
		else
			if not tabFrame._mmBagEventRegistered then return end
			tabFrame._mmBagEventRegistered = false
			if tabFrame.UnregisterEvent then
				pcall(tabFrame.UnregisterEvent, tabFrame, "BAG_UPDATE_DELAYED")
			elseif tabFrame.UnregisterAllEvents then
				pcall(tabFrame.UnregisterAllEvents, tabFrame)
			end
		end
	end
	tabFrame._syncBagEvent = syncTabBagEvent
	if tabFrame.SetScript then
		tabFrame:SetScript("OnEvent", function(_, ev)
			if ev == "BAG_UPDATE_DELAYED" then
				bagCacheDirty = true
				AHSellTab._bagRev = (AHSellTab._bagRev or 0) + 1
				AHSellTab._c.clearLiveCaches()
				if AHSellTab.IsShown() and renderBagGrid then
					renderBagGrid(true, isLightTheme())
				end
			end
		end)
	end
	if AHSellTab._installLifecycleHooks then
		AHSellTab._installLifecycleHooks()
	end
	if AHSellTab.IsShown() then
		syncTabBagEvent(true)
	end

	AHSellTab.frame = tabFrame
	app.ui = app.ui or {}

	-- Top Sale Bar (3-Zone Aligned Workstation: Selected Item | Pricing & Rules & Actions | Vendor, Duration & Cost Summary)
	local topBar = CreateFrame("Frame", nil, tabFrame)
	topBar:SetHeight(176)
	topBar:SetPoint("TOPLEFT", tabFrame, "TOPLEFT", 10, -10)
	topBar:SetPoint("TOPRIGHT", tabFrame, "TOPRIGHT", -10, -10)
	topBar.plate = ns.Theme.NineApple(topBar, "glass_r10",
		{ 0.020, 0.018, 0.016, 0.22 },
		{ 0.725, 0.541, 0.180, 0.72 },
		{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
	local topAccent = topBar:CreateTexture(nil, "ARTWORK", nil, 2)
	topAccent:SetPoint("TOPLEFT", topBar, "TOPLEFT", 2, -1)
	topAccent:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -2, -1)
	topAccent:SetHeight(2)
	AHSellTab.topBarTopAccent = topAccent
	AHSellTab.topBar = topBar
	if topBar.HookScript then
		topBar:HookScript("OnSizeChanged", function()
			lastTopBarLayoutW = -1
			layoutTopBar()
		end)
	elseif topBar.SetScript then
		topBar:SetScript("OnSizeChanged", function()
			lastTopBarLayoutW = -1
			layoutTopBar()
		end)
	end

	-- Subtle vertical zone dividers
	local topDiv1 = topBar:CreateTexture(nil, "ARTWORK")
	topDiv1:SetWidth(1)
	topDiv1:SetPoint("TOP", topBar, "TOPLEFT", 306, -12)
	topDiv1:SetPoint("BOTTOM", topBar, "BOTTOMLEFT", 306, 12)
	AHSellTab.topDiv1 = topDiv1

	local topDiv2 = topBar:CreateTexture(nil, "ARTWORK")
	topDiv2:SetWidth(1)
	topDiv2:SetPoint("TOP", topBar, "TOPLEFT", 705, -12)
	topDiv2:SetPoint("BOTTOM", topBar, "BOTTOMLEFT", 705, 12)
	AHSellTab.topDiv2 = topDiv2

	local clearSellInputFocus

	-- Zone 1 (Left): Selected Item header, drag-and-drop icon socket, widened labels
	do
		local zone1 = CreateFrame("Frame", nil, topBar)
		zone1:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -10)
		zone1:SetPoint("BOTTOMLEFT", topBar, "BOTTOMLEFT", 12, 10)
		zone1:SetWidth(282)
		zone1.plate = ns.Theme.NineApple(zone1, "glass_r8",
			{ 0.045, 0.045, 0.048, 0.94 },
			{ 0.725, 0.541, 0.180, 0.88 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		H.decorateObsidianWell(zone1, "glass_r8", 8)
		AHSellTab.sellZone1 = zone1

		local zone1EyebrowFs = zone1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		zone1EyebrowFs:SetPoint("TOPLEFT", zone1, "TOPLEFT", 8, -6)
		zone1EyebrowFs:SetWidth(266)
		zone1EyebrowFs:SetHeight(14)
		zone1EyebrowFs:SetJustifyH("LEFT")
		zone1EyebrowFs:SetJustifyV("MIDDLE")
		zone1EyebrowFs:SetWordWrap(false)
		applySafeFont(zone1EyebrowFs, 9, "semibold")
		zone1EyebrowFs:SetText("SELECTED ITEM")
		AHSellTab.zone1EyebrowFs = zone1EyebrowFs

		local iconDropBtn = CreateFrame("Button", nil, zone1)
		iconDropBtn:SetSize(52, 52)
		iconDropBtn:SetPoint("TOPLEFT", zone1, "TOPLEFT", 8, -22)
		iconDropBtn._hovered = false
		iconDropBtn._pressed = false
		iconDropBtn._pressPending = 0
		iconDropBtn._texInset = 5
		iconDropBtn.plate = ns.Theme.NineApple(iconDropBtn, "glass_r8",
			{ 0.045, 0.045, 0.048, 0.98 },
			{ 0.725, 0.541, 0.180, 0.90 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
		local dropTex = iconDropBtn:CreateTexture(nil, "ARTWORK", nil, 0)
		dropTex:SetPoint("TOPLEFT", iconDropBtn, "TOPLEFT", 5, -5)
		dropTex:SetPoint("BOTTOMRIGHT", iconDropBtn, "BOTTOMRIGHT", -5, 5)
		dropTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		dropTex:SetTexture(ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark")
		iconDropBtn.tex = dropTex
		local qualRing = ns.Theme.NineApple(iconDropBtn, "glass_r8", false,
			{ 1.0, 1.0, 1.0, 0.0 },
			{ layer = "ARTWORK", strokeLayer = "ARTWORK", sub = 1, inset = 5, cornerSize = 3, noSpecular = true })
		qualRing:SetShown(false)
		iconDropBtn.qualRing = qualRing
		local socketTex = iconDropBtn:CreateTexture(nil, "ARTWORK", nil, 3)
		socketTex:SetAllPoints(iconDropBtn)
		socketTex:SetTexture(H.getGoblinSkinAsset("socket"))
		socketTex:SetVertexColor(1.0, 1.0, 1.0, 1.0)
		iconDropBtn.socketTex = socketTex
		local dropHoverTex = iconDropBtn:CreateTexture(nil, "OVERLAY", nil, 1)
		dropHoverTex:SetPoint("TOPLEFT", iconDropBtn, "TOPLEFT", 2, -2)
		dropHoverTex:SetPoint("BOTTOMRIGHT", iconDropBtn, "BOTTOMRIGHT", -2, 2)
		dropHoverTex:SetColorTexture(1.0, 0.96, 0.84, 0.16)
		dropHoverTex:Hide()
		iconDropBtn.hoverTex = dropHoverTex
		local dropPressTex = iconDropBtn:CreateTexture(nil, "OVERLAY", nil, 2)
		dropPressTex:SetPoint("TOPLEFT", iconDropBtn, "TOPLEFT", 2, -2)
		dropPressTex:SetPoint("BOTTOMRIGHT", iconDropBtn, "BOTTOMRIGHT", -2, 2)
		dropPressTex:SetColorTexture(1.0, 1.0, 1.0, 0.24)
		dropPressTex:Hide()
		iconDropBtn.pressTex = dropPressTex
		iconDropBtn._pressRestore = function()
			iconDropBtn._pressPending = math.max(0, (iconDropBtn._pressPending or 1) - 1)
			if iconDropBtn._pressPending > 0 then return end
			if not iconDropBtn._pressed then
				H.setTileIconInset(iconDropBtn, 5)
			end
			dropPressTex:Hide()
		end
		function iconDropBtn:PlayPressPulse()
			self._pressPending = (self._pressPending or 0) + 1
			H.setTileIconInset(self, 7)
			dropPressTex:Show()
			if _G.C_Timer and type(_G.C_Timer.After) == "function" then
				_G.C_Timer.After(0.09, self._pressRestore)
			else
				self._pressRestore()
			end
		end
		local dropCountFs = iconDropBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		dropCountFs:SetPoint("BOTTOMRIGHT", iconDropBtn, "BOTTOMRIGHT", -5, 4)
		applySafeFont(dropCountFs, 10.5, "bold")
		if dropCountFs.SetShadowOffset then dropCountFs:SetShadowOffset(1, -1) end
		if dropCountFs.SetShadowColor then dropCountFs:SetShadowColor(0, 0, 0, 0.95) end
		iconDropBtn.countFs = dropCountFs
		AHSellTab.iconDropBtn = iconDropBtn

		local activeFs = zone1:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		activeFs:SetPoint("TOPLEFT", zone1, "TOPLEFT", 68, -22)
		activeFs:SetWidth(206)
		activeFs:SetHeight(40)
		activeFs:SetJustifyH("LEFT")
		activeFs:SetJustifyV("TOP")
		activeFs:SetWordWrap(true)
		applySafeFont(activeFs, 13, "semibold")
		AHSellTab.activeFs = activeFs

		local spotSubFs = zone1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		spotSubFs:SetPoint("TOPLEFT", zone1, "TOPLEFT", 8, -78)
		spotSubFs:SetWidth(266)
		spotSubFs:SetHeight(15)
		spotSubFs:SetJustifyH("LEFT")
		spotSubFs:SetJustifyV("MIDDLE")
		spotSubFs:SetWordWrap(false)
		applySafeFont(spotSubFs, 10, "regular")
		AHSellTab.spotSubFs = spotSubFs

		local spotMetaFs = zone1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		spotMetaFs:SetPoint("TOPLEFT", spotSubFs, "BOTTOMLEFT", 0, -2)
		spotMetaFs:SetWidth(266)
		spotMetaFs:SetHeight(15)
		spotMetaFs:SetJustifyH("LEFT")
		spotMetaFs:SetJustifyV("MIDDLE")
		spotMetaFs:SetWordWrap(false)
		applySafeFont(spotMetaFs, 9.5, "semibold")
		AHSellTab.spotMetaFs = spotMetaFs

		local suggestRow = CreateFrame("Button", nil, zone1)
		suggestRow:SetPoint("BOTTOMLEFT", zone1, "BOTTOMLEFT", 8, 22)
		suggestRow:SetPoint("BOTTOMRIGHT", zone1, "BOTTOMRIGHT", -8, 22)
		suggestRow:SetHeight(16)
		if suggestRow.EnableMouse then suggestRow:EnableMouse(true) end
		if suggestRow.RegisterForClicks then suggestRow:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
		suggestRow.plate = ns.Theme.NineApple(suggestRow, "glass_r8",
			{ 0.05, 0.13, 0.18, 0.90 },
			{ 0.34, 0.76, 0.88, 0.70 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		local suggestFs = suggestRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		suggestFs:SetPoint("LEFT", suggestRow, "LEFT", 6, 0)
		suggestFs:SetPoint("RIGHT", suggestRow, "RIGHT", -6, 0)
		suggestFs:SetHeight(14)
		suggestFs:SetJustifyH("LEFT")
		suggestFs:SetJustifyV("MIDDLE")
		suggestFs:SetWordWrap(false)
		applySafeFont(suggestFs, 9.5, "semibold")
		if suggestRow.SetScript then
			suggestRow:SetScript("OnClick", function(self, button)
				H.onSellSuggestClick(self, button, clearSellInputFocus)
			end)
			suggestRow:SetScript("OnEnter", H.onSellSuggestEnter)
			suggestRow:SetScript("OnLeave", H.onSellSuggestLeave)
		end
		suggestRow:Hide()
		AHSellTab.sellSuggestRow = suggestRow
		AHSellTab.sellSuggestFs = suggestFs

		local costRow = CreateFrame("Frame", nil, zone1)
		costRow:SetPoint("BOTTOMLEFT", zone1, "BOTTOMLEFT", 8, 4)
		costRow:SetPoint("BOTTOMRIGHT", zone1, "BOTTOMRIGHT", -8, 4)
		costRow:SetHeight(16)
		if costRow.EnableMouse then costRow:EnableMouse(true) end
		costRow.plate = ns.Theme.NineApple(costRow, "glass_r8",
			{ 0.045, 0.045, 0.048, 0.90 },
			{ 0.541, 0.451, 0.251, 0.62 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		local costFs = costRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		costFs:SetPoint("LEFT", costRow, "LEFT", 6, 0)
		costFs:SetPoint("RIGHT", costRow, "RIGHT", -6, 0)
		costFs:SetHeight(14)
		costFs:SetJustifyH("LEFT")
		costFs:SetJustifyV("MIDDLE")
		costFs:SetWordWrap(false)
		applySafeFont(costFs, 9.5, "semibold")
		if costRow.SetScript then
			costRow:SetScript("OnEnter", function(self)
				if not (GameTooltip and self._costRef) then return end
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				appendSellCostTooltipLines(GameTooltip, self, true)
				if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(GameTooltip) end
				GameTooltip:Show()
			end)
			costRow:SetScript("OnLeave", function()
				if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
			end)
		end
		costRow:Hide()
		AHSellTab.sellCostRow = costRow
		AHSellTab.sellCostFs = costFs

		if iconDropBtn.SetScript then
			iconDropBtn:SetScript("OnReceiveDrag", function(self)
				self:PlayPressPulse()
				AHSellTab.HandleBagDrop()
			end)
			iconDropBtn:SetScript("OnClick", function(self)
				self:PlayPressPulse()
				local hasCur = (_G.GetCursorInfo and _G.GetCursorInfo() ~= nil)
					or (_G.C_Cursor and _G.C_Cursor.GetCursorItem and _G.C_Cursor.GetCursorItem() ~= nil)
				if hasCur or lastPickedBag ~= nil then
					AHSellTab.HandleBagDrop()
				end
			end)
			iconDropBtn:SetScript("OnMouseDown", function(self)
				self._pressed = true
				H.setTileIconInset(self, 7)
			end)
			iconDropBtn:SetScript("OnMouseUp", function(self)
				self._pressed = false
				H.setTileIconInset(self, 5)
			end)
			iconDropBtn:SetScript("OnEnter", function(self)
				self._hovered = true
				dropHoverTex:Show()
				if not GameTooltip then return end
				local of = getOrderFlow()
				local sl = of and of.GetState and of.GetState().stages.sell
				local cur = sl and sl.items and sl.items[sl.activeIndex]
				local slotCur = (cur and cur.status ~= "done" and (cur.remaining or 0) > 0) and cur or nil
				local postedCleared = (slotCur == nil and cur ~= nil and cur.itemID ~= nil
					and (cur.status == "done" or (cur.remaining or 0) <= 0))
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				if slotCur and slotCur.itemLink and GameTooltip.SetHyperlink then
					pcall(GameTooltip.SetHyperlink, GameTooltip, slotCur.itemLink)
				elseif slotCur and slotCur.itemID and slotCur.itemID > 0 and GameTooltip.SetItemByID then
					pcall(GameTooltip.SetItemByID, GameTooltip, slotCur.itemID)
				elseif postedCleared then
					local cleanName = (of and of.FormatSellItemTitle and of.FormatSellItemTitle(cur)) or tostring(cur.name or "Item")
					cleanName = tostring(cleanName):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
					GameTooltip:AddLine(cleanName, 0.56, 0.57, 0.60)
					GameTooltip:AddLine("0 left in bags - drag or click an item from Bags to stage.", 0.72, 0.74, 0.78, true)
				else
					GameTooltip:AddLine("MM Sell Item Slot", 1.0, 0.85, 0.35)
					GameTooltip:AddLine("Drag a bag item here to stage it for sale.", 0.90, 0.92, 0.94, true)
				end
				if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(GameTooltip) end
				GameTooltip:Show()
			end)
			iconDropBtn:SetScript("OnLeave", function(self)
				self._hovered = false
				self._pressed = false
				dropHoverTex:Hide()
				H.setTileIconInset(self, 5)
				if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
			end)
		end
	end
	if topBar.SetScript then
		topBar:SetScript("OnReceiveDrag", function()
			AHSellTab.HandleBagDrop()
		end)
	end

	-- EditBox helpers & state guards
	local suppressSellEditCommit = false
	local qtyBox, priceGBox, priceSBox, priceCBox, bidGBox, bidSBox, bidCBox, bidRow

	local function parseEditCopper(gBox, sBox, cBox)
		local g = math.max(0, math.floor(tonumber(gBox and gBox:GetText() or "0") or 0))
		local s = math.max(0, math.min(99, math.floor(tonumber(sBox and sBox:GetText() or "0") or 0)))
		local c = math.max(0, math.min(99, math.floor(tonumber(cBox and cBox:GetText() or "0") or 0)))
		return g * 10000 + s * 100 + c
	end

	local function updateSellLiveReadouts()
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell
		local cur = sl and sl.items and sl.items[sl.activeIndex]
		if not cur then return end
		local C = AHSellTab._c
		local inAH = isAHOpensafe()
		local isComm = (cur.isCommodity ~= nil) and (cur.isCommodity == true)
			or (of.IsSellItemCommodity and of.IsSellItemCommodity(cur) or false)
		local limit = C.getLimit(of, cur, inAH)
		local rawQ = math.max(0, math.floor(tonumber(qtyBox and qtyBox:GetText() or "0") or 0))
		local qty = (limit > 0) and math.min(rawQ, limit) or 0
		local buyout = parseEditCopper(priceGBox, priceSBox, priceCBox)
		local bid = isComm and 0 or parseEditCopper(bidGBox, bidSBox, bidCBox)
		local effUnit = (buyout > 0) and buyout or bid
		local curDur = (of and of.GetEffectiveSellDuration) and of.GetEffectiveSellDuration(cur) or (sl.duration or 2)
		local lightMode = isLightTheme()
		updateSellCostReadout(cur, qty, effUnit, bid, isComm, lightMode)
		local depOverride = nil
		if AHSellTab.postBtn and sl.pendingPost == nil then
			local okState, blockReason, depCost = C.evalLivePostBtnState(of, sl, cur, qty, buyout, bid, curDur, isComm, inAH)
			depOverride = depCost
			C.setBtnEnabled(AHSellTab.postBtn, okState == true)
			AHSellTab.postBtn._disabledReason = (okState ~= true and type(blockReason) == "string" and blockReason ~= "") and blockReason or nil
		end
		updateSellSummaryReadouts(of, cur, qty, effUnit, curDur, lightMode, depOverride)
		updateVendorValueReadout(of, cur, effUnit, lightMode)
		if AHSellTab.sellMaxBtn then
			C.setBtnEnabled(AHSellTab.sellMaxBtn, limit > 0 and rawQ ~= limit)
		end
		if AHSellTab.sellBidHintFs and not isComm then
			if buyout > 0 and bid >= buyout then
				C.setText(AHSellTab.sellBidHintFs, palTextHex("hexDangerText", "hexDanger", "ff7074") .. "Bid >= BO!|r")
			else
				C.setText(AHSellTab.sellBidHintFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Optional|r")
			end
		end
	end

	local function commitQty()
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell
		local cur = sl and sl.items and sl.items[sl.activeIndex]
		if not (cur and of.SetSellItemQty) then return end
		local raw = qtyBox and qtyBox:GetText() or ""
		local parsed = tonumber(raw)
		if parsed == nil then return end
		local q = math.max(0, math.floor(parsed + 0.5))
		local curQ = of.GetSellPostQty and of.GetSellPostQty(cur) or (cur.postQty or 0)
		if q == curQ then return end
		of.SetSellItemQty(sl.activeIndex, q)
	end

	local function commitPrimaryPrice(skipZeroRevert)
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell
		local cur = sl and sl.items and sl.items[sl.activeIndex]
		if not (cur and of.SetSellItemPrice) then return end
		local copper = parseEditCopper(priceGBox, priceSBox, priceCBox)
		local isComm = (cur.isCommodity ~= nil) and (cur.isCommodity == true)
			or (of.IsSellItemCommodity and of.IsSellItemCommodity(cur) or false)
		local curBid = isComm and 0 or math.max(0, math.floor(tonumber(cur.bidPrice) or 0))
		if copper == 0 and (isComm or curBid <= 0) then
			if skipZeroRevert then return end
			AHSellTab._forceSyncPriceBoxes = true
			if cur.customPrice ~= nil then
				pcall(of.SetSellItemPrice, sl.activeIndex, nil, nil)
			else
				pcall(AHSellTab.Render)
			end
			AHSellTab._forceSyncPriceBoxes = false
			return
		end
		local curBuyout = of.ComputeSellUnitPrice and of.ComputeSellUnitPrice(cur) or 0
		if cur.customPrice == nil and copper == curBuyout then return end
		if cur.customPrice ~= nil and copper == cur.customPrice then return end
		of.SetSellItemPrice(sl.activeIndex, copper, nil)
	end

	local function commitBidPrice()
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell
		local cur = sl and sl.items and sl.items[sl.activeIndex]
		if not (cur and of.SetSellItemBidPrice) then return end
		if of.IsSellItemCommodity and of.IsSellItemCommodity(cur) then return end
		local copper = parseEditCopper(bidGBox, bidSBox, bidCBox)
		local curBid = math.max(0, math.floor(tonumber(cur.bidPrice) or 0))
		if copper == curBid then return end
		of.SetSellItemBidPrice(sl.activeIndex, copper)
	end

	clearSellInputFocus = function()
		suppressSellEditCommit = true
		for _, bx in ipairs({ qtyBox, priceGBox, priceSBox, priceCBox, bidGBox, bidSBox, bidCBox }) do
			if bx and bx.ClearFocus then
				bx:ClearFocus()
			end
		end
		suppressSellEditCommit = false
	end

	local function commitPriceInputsAndClearFocus()
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell
		local cur = sl and sl.items and sl.items[sl.activeIndex]
		if cur then
			if bidRow and bidRow:IsShown() and bidGBox then commitBidPrice() end
			if priceGBox and priceGBox:IsShown() then commitPrimaryPrice() end
		end
		clearSellInputFocus()
	end

	local function commitSellInputsAndClearFocus()
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell
		local cur = sl and sl.items and sl.items[sl.activeIndex]
		if cur then
			if qtyBox and qtyBox:IsShown() then commitQty() end
			if bidRow and bidRow:IsShown() and bidGBox then commitBidPrice() end
			if priceGBox and priceGBox:IsShown() then commitPrimaryPrice() end
		end
		clearSellInputFocus()
	end
	AHSellTab.clearSellInputFocus = clearSellInputFocus
	AHSellTab.commitSellInputsAndClearFocus = commitSellInputsAndClearFocus

	local function executePrimaryPostAction()
		local of = getOrderFlow()
		if not of then return end
		local pa = of.GetSellPrimaryAction and of.GetSellPrimaryAction() or nil
		if pa and pa.action == "confirm" then
			of.ConfirmPendingSellPost()
		elseif pa and pa.action == "confirm_warning" then
			H.hideBelowVendorPopup()
			of.ConfirmLowPriceSellPost()
		elseif pa and pa.action == "sell_vendor" then
			if of.SellToVendor then of.SellToVendor() end
		elseif of.PostSellItem then
			local ok, err, why = of.PostSellItem()
			if ok == false and err == "confirm_low_price" and why == "below_vendor" then
				H.showBelowVendorPopup(of)
			end
		end
	end

	local function triggerSellPostFromEnter()
		local of = getOrderFlow()
		if not of then return end
		local st = of.GetState and of.GetState() or nil
		local sl = st and st.stages and st.stages.sell or nil
		if sl and sl.warningConfirm ~= nil then return end
		local pa = of.GetSellPrimaryAction and of.GetSellPrimaryAction() or nil
		if not (pa and pa.enabled) then return end
		if pa.action == "confirm_warning" then return end
		executePrimaryPostAction()
	end

	local function makeSellEditBox(parentFrame, w, maxChars, onCommit, onEnterPost, onTabNext, onTabPrev)
		local box = CreateFrame("EditBox", nil, parentFrame)
		box:SetSize(w, 24)
		if box.SetAutoFocus then box:SetAutoFocus(false) end
		if box.SetNumeric then box:SetNumeric(true) end
		if box.SetMaxLetters then box:SetMaxLetters(maxChars) end
		if box.SetJustifyH then box:SetJustifyH("RIGHT") end
		if box.SetTextInsets then box:SetTextInsets(5, 5, 0, 0) end
		applySafeFont(box, 11, "semibold")
		box.plate = ns.Theme.NineApple(box, "glass_r8",
			{ 0.042, 0.042, 0.046, 0.95 },
			{ 0.541, 0.451, 0.251, 0.82 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 5, noSpecular = true })
		if box.SetTextColor then box:SetTextColor(1, 1, 1, 1) end
		if box.SetScript then
			box:SetScript("OnEscapePressed", function(self)
				suppressSellEditCommit = true
				if self.ClearFocus then self:ClearFocus() end
				suppressSellEditCommit = false
				AHSellTab._forceSyncPriceBoxes = true
				pcall(AHSellTab.Render)
				AHSellTab._forceSyncPriceBoxes = false
			end)
			box:SetScript("OnEnterPressed", function(self)
				if onCommit then onCommit() end
				suppressSellEditCommit = true
				if self.ClearFocus then self:ClearFocus() end
				suppressSellEditCommit = false
				if onEnterPost then onEnterPost() end
			end)
			box:SetScript("OnEditFocusLost", function()
				if (not suppressSellEditCommit) and onCommit then onCommit() end
			end)
			box:SetScript("OnTextChanged", function(_, isUser)
				if isUser then updateSellLiveReadouts() end
			end)
			box:SetScript("OnTabPressed", function(self)
				local shift = (_G.IsShiftKeyDown and _G.IsShiftKeyDown()) == true
				local target = shift and (onTabPrev and onTabPrev()) or (onTabNext and onTabNext())
				local targetVis = target and target.SetFocus and ((target.IsVisible and target:IsVisible()) or (not target.IsVisible and target:IsShown()))
				local isPriceSib = targetVis
					and (self == priceGBox or self == priceSBox or self == priceCBox)
					and (target == priceGBox or target == priceSBox or target == priceCBox)
				if onCommit then
					if isPriceSib then
						onCommit(true)
					else
						onCommit()
					end
				end
				suppressSellEditCommit = true
				if targetVis then
					target:SetFocus()
					if target.HighlightText then target:HighlightText() end
				elseif self.ClearFocus then
					self:ClearFocus()
				end
				suppressSellEditCommit = false
			end)
		end
		if ns.AHChrome and type(ns.AHChrome.HookEditBoxForSpace) == "function" then
			ns.AHChrome.HookEditBoxForSpace(box, AHSellTab.SyncSpaceBinding)
		end
		return box
	end

	-- Zone 2 (Center): Aligned Vertical Stack (Qty, Unit Price, Rule, Starting Bid, Action Row)
	local form = CreateFrame("Frame", nil, topBar)
	form:SetPoint("TOPLEFT", topBar, "TOPLEFT", 318, -10)
	form:SetSize(375, 156)
	AHSellTab.sellForm = form

	do
		local qtyRow = CreateFrame("Frame", nil, form)
		qtyRow:SetHeight(24)
		qtyRow:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -2)
		qtyRow:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -2)

		local qtyLbl = qtyRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qtyLbl:SetPoint("LEFT", qtyRow, "LEFT", 0, 0)
		qtyLbl:SetWidth(82)
		qtyLbl:SetJustifyH("LEFT")
		qtyLbl:SetWordWrap(false)
		applySafeFont(qtyLbl, 10.5, "semibold")
		AHSellTab.sellQtyLbl = qtyLbl

		local qtyMinus = makeFramedBtn(qtyRow, 24, 24, "-", 12)
		qtyMinus:SetPoint("LEFT", qtyLbl, "RIGHT", 8, 0)
		qtyMinus:SetScript("OnClick", function()
			commitSellInputsAndClearFocus()
			local of = getOrderFlow()
			local sl = of and of.GetState and of.GetState().stages.sell
			local cur = sl and sl.items and sl.items[sl.activeIndex]
			if cur and of.SetSellItemQty then
				local q = of.GetSellPostQty(cur)
				of.SetSellItemQty(sl.activeIndex, math.max(1, q - 1))
			end
		end)
		AHSellTab.sellQtyMinus = qtyMinus

		qtyBox = makeSellEditBox(qtyRow, 56, 5, commitQty, triggerSellPostFromEnter,
			function() return priceGBox end,
			function() return (bidRow and bidRow:IsShown()) and bidCBox or priceCBox end)
		qtyBox:SetPoint("LEFT", qtyMinus, "RIGHT", 4, 0)
		AHSellTab.sellQtyBox = qtyBox

		local qtyPlus = makeFramedBtn(qtyRow, 24, 24, "+", 12)
		qtyPlus:SetPoint("LEFT", qtyBox, "RIGHT", 4, 0)
		qtyPlus:SetScript("OnClick", function()
			commitSellInputsAndClearFocus()
			local of = getOrderFlow()
			local sl = of and of.GetState and of.GetState().stages.sell
			local cur = sl and sl.items and sl.items[sl.activeIndex]
			if cur and of.SetSellItemQty then
				local q, lim = of.GetSellPostQty(cur)
				of.SetSellItemQty(sl.activeIndex, math.min(math.max(1, lim), q + 1))
			end
		end)
		AHSellTab.sellQtyPlus = qtyPlus

		local maxBtn = makeFramedBtn(qtyRow, 50, 24, "Max", 10)
		maxBtn:SetPoint("LEFT", qtyPlus, "RIGHT", 8, 0)
		maxBtn:SetScript("OnClick", function()
			commitPriceInputsAndClearFocus()
			local of = getOrderFlow()
			if of and of.SetSellItemMaxQty then of.SetSellItemMaxQty() end
		end)
		addTip(maxBtn, "Max Stack Count", "Set Quantity to maximum available post count for the selected item.")
		AHSellTab.sellMaxBtn = maxBtn

		local maxInfoFs = qtyRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		maxInfoFs:SetPoint("LEFT", maxBtn, "RIGHT", 10, 0)
		maxInfoFs:SetJustifyH("LEFT")
		maxInfoFs:SetWordWrap(false)
		applySafeFont(maxInfoFs, 10, "regular")
		AHSellTab.sellMaxInfoFs = maxInfoFs

		-- Row 2: Buyout / Unit Price row on identical rail
		local priceRow = CreateFrame("Frame", nil, form)
		priceRow:SetHeight(24)
		priceRow:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -32)
		priceRow:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -32)
		AHSellTab.sellPriceRow = priceRow

		local priceLbl = priceRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		priceLbl:SetPoint("LEFT", priceRow, "LEFT", 0, 0)
		priceLbl:SetWidth(82)
		priceLbl:SetJustifyH("LEFT")
		priceLbl:SetWordWrap(false)
		applySafeFont(priceLbl, 10.5, "semibold")
		AHSellTab.sellPriceLbl = priceLbl

		priceGBox = makeSellEditBox(priceRow, 66, 6, commitPrimaryPrice, triggerSellPostFromEnter,
			function() return priceSBox end, function() return qtyBox end)
		priceGBox:SetPoint("LEFT", priceLbl, "RIGHT", 8, 0)
		local pGTag = priceRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		pGTag:SetPoint("LEFT", priceGBox, "RIGHT", 3, 0)
		pGTag:SetWidth(13)
		pGTag:SetJustifyH("CENTER")
		applySafeFont(pGTag, 10, "bold")
		AHSellTab.sellPriceGBox = priceGBox
		AHSellTab.sellPriceGTag = pGTag

		priceSBox = makeSellEditBox(priceRow, 36, 2, commitPrimaryPrice, triggerSellPostFromEnter,
			function() return priceCBox end, function() return priceGBox end)
		priceSBox:SetPoint("LEFT", pGTag, "RIGHT", 6, 0)
		local pSTag = priceRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		pSTag:SetPoint("LEFT", priceSBox, "RIGHT", 3, 0)
		pSTag:SetWidth(13)
		pSTag:SetJustifyH("CENTER")
		applySafeFont(pSTag, 10, "bold")
		AHSellTab.sellPriceSBox = priceSBox
		AHSellTab.sellPriceSTag = pSTag

		priceCBox = makeSellEditBox(priceRow, 36, 2, commitPrimaryPrice, triggerSellPostFromEnter,
			function() return (bidRow and bidRow:IsShown()) and bidGBox or qtyBox end,
			function() return priceSBox end)
		priceCBox:SetPoint("LEFT", pSTag, "RIGHT", 6, 0)
		local pCTag = priceRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		pCTag:SetPoint("LEFT", priceCBox, "RIGHT", 3, 0)
		pCTag:SetWidth(13)
		pCTag:SetJustifyH("CENTER")
		applySafeFont(pCTag, 10, "bold")
		AHSellTab.sellPriceCBox = priceCBox
		AHSellTab.sellPriceCTag = pCTag

		local priceSrcPill = CreateFrame("Button", nil, priceRow)
		priceSrcPill:SetSize(76, 20)
		priceSrcPill:SetPoint("LEFT", pCTag, "RIGHT", 8, 0)
		if priceSrcPill.EnableMouse then priceSrcPill:EnableMouse(true) end
		if priceSrcPill.RegisterForClicks then priceSrcPill:RegisterForClicks("LeftButtonUp") end
		priceSrcPill.plate = ns.Theme.NineApple(priceSrcPill, "pill",
			{ 0.06, 0.17, 0.22, 0.90 },
			{ 0.34, 0.83, 0.91, 0.65 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		priceSrcPill:SetScript("OnClick", function(self)
			local sk = self._srcKey
			if sk ~= "custom" and sk ~= "shield_bait" and sk ~= "shield_spike"
				and sk ~= "shield_wall" and sk ~= "shield_bypass" then
				return
			end
			clearSellInputFocus()
			local of = getOrderFlow()
			local sl = of and of.GetState and of.GetState().stages.sell
			local cur = sl and sl.items and sl.items[sl.activeIndex]
			if not cur then return end
			local prevSerial = AHSellTab._renderSerial or 0
			AHSellTab._forceSyncPriceBoxes = true
			local okCall = false
			if sk == "custom" and of.SetSellItemPrice then
				okCall = pcall(of.SetSellItemPrice, sl.activeIndex, nil, nil)
			elseif (sk == "shield_bait" or sk == "shield_spike") and of.SetSellShieldBypass then
				okCall = pcall(of.SetSellShieldBypass, sl.activeIndex, true)
			elseif sk == "shield_bypass" and of.SetSellShieldBypass then
				okCall = pcall(of.SetSellShieldBypass, sl.activeIndex, false)
			elseif sk == "shield_wall" and of.ApplySellBodyPrice then
				okCall = pcall(of.ApplySellBodyPrice, sl.activeIndex)
			end
			if okCall and (AHSellTab._renderSerial or 0) == prevSerial then
				pcall(AHSellTab.Render)
			end
			AHSellTab._forceSyncPriceBoxes = false
		end)
		priceSrcPill:SetScript("OnEnter", function(self)
			local sk = self._srcKey
			local isInteractive = (sk == "custom" or sk == "shield_bait" or sk == "shield_spike"
				or sk == "shield_wall" or sk == "shield_bypass")
			if isInteractive and self.plate and self.plate.SetStroke then
				self.plate:SetStroke(1.00, 0.84, 0.36, 0.98)
			end
			if not (_G.GameTooltip and _G.GameTooltip.SetOwner) then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			local cur = self._curItem
			local fm = ns.FormatMoneyCompact
			if sk == "custom" then
				_G.GameTooltip:AddLine("Custom Price (Click to Reset)", 1, 0.85, 0.35)
				_G.GameTooltip:AddLine(self._srcTip or "Active pricing source used for the current Unit Price.", 0.86, 0.86, 0.90, true)
			elseif sk == "shield_bait" and cur and fm then
				_G.GameTooltip:AddLine("Lowball Shield Active (Click to Match Ask #1)", 1.0, 0.72, 0.22)
				_G.GameTooltip:AddLine(string.format("Skipped: %du @ %s (%d%% depth)", cur.shieldSkippedQty or 1, fm(cur.shieldRawAsk1 or 0), cur.shieldAsk1DepthPct or 0), 0.92, 0.92, 0.95)
				_G.GameTooltip:AddLine(string.format("Clean Anchor: %s | Body: %s", fm(cur.shieldAnchorPrice or 0), (cur.shieldBodyPrice or 0) > 0 and fm(cur.shieldBodyPrice) or "n/a"), 0.86, 0.88, 0.92)
				local bt = SELL_STATIC.badgeTip("BAIT_1")
				if bt then _G.GameTooltip:AddLine(bt, 1.00, 0.88, 0.45, true) end
			elseif sk == "shield_spike" and cur and fm then
				_G.GameTooltip:AddLine("Upward Spike Guard (Click to Match Ask #1)", 1.0, 0.72, 0.22)
				_G.GameTooltip:AddLine(string.format("Raw Ask: %s vs Body: %s", fm(cur.shieldRawSpikePrice or 0), fm(cur.shieldBodyPrice or 0)), 0.92, 0.92, 0.95)
				_G.GameTooltip:AddLine(string.format("Capped Anchor: %s (1.5x scarcity cap)", fm(cur.shieldAnchorPrice or 0)), 0.86, 0.88, 0.92)
				local st = SELL_STATIC.badgeTip("WICK_UP")
				if st then _G.GameTooltip:AddLine(st, 1.00, 0.88, 0.45, true) end
			elseif sk == "shield_wall" and cur and fm then
				_G.GameTooltip:AddLine("Deep Market Drop (Click to Use Body)", 1.0, 0.65, 0.20)
				_G.GameTooltip:AddLine(string.format("Wall: %du (%d%% depth) @ %s", cur.shieldAsk1Qty or 0, cur.shieldAsk1DepthPct or 0, fm(cur.shieldRawAsk1 or 0)), 0.92, 0.92, 0.95)
				_G.GameTooltip:AddLine(string.format("Normalized Body: %s", fm(cur.shieldBodyPrice or 0)), 0.86, 0.88, 0.92)
				local wt = SELL_STATIC.badgeTip("MKT_DROP")
				if wt then _G.GameTooltip:AddLine(wt, 1.00, 0.88, 0.45, true) end
			elseif sk == "shield_bypass" and cur and fm then
				_G.GameTooltip:AddLine("Shield Ignored (Click to Re-enable)", 1.0, 0.72, 0.22)
				_G.GameTooltip:AddLine(string.format("Using raw Ask #1: %s", fm(cur.shieldRawAsk1 or 0)), 0.92, 0.92, 0.95)
				_G.GameTooltip:AddLine("Click to snap back to shielded clean anchor.", 0.86, 0.88, 0.92)
			else
				_G.GameTooltip:AddLine("Price Source", 1, 0.85, 0.35)
				_G.GameTooltip:AddLine(self._srcTip or "Active pricing source used for the current Unit Price.", 0.86, 0.86, 0.90, true)
			end
			if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(_G.GameTooltip) end
			_G.GameTooltip:Show()
		end)
		priceSrcPill:SetScript("OnLeave", function(self)
			local sk = self._srcKey
			local isInteractive = (sk == "custom" or sk == "shield_bait" or sk == "shield_spike"
				or sk == "shield_wall" or sk == "shield_bypass")
			if isInteractive and self.plate and self.plate.SetStroke and self._baseStroke then
				local s = self._baseStroke
				self.plate:SetStroke(s[1], s[2], s[3], s[4])
			end
			if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
		end)
		AHSellTab.sellPriceSrcPill = priceSrcPill

		local priceSrcFs = priceSrcPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		priceSrcFs:SetPoint("LEFT", priceSrcPill, "LEFT", 4, 0)
		priceSrcFs:SetPoint("RIGHT", priceSrcPill, "RIGHT", -4, 0)
		priceSrcFs:SetJustifyH("CENTER")
		priceSrcFs:SetJustifyV("MIDDLE")
		priceSrcFs:SetWordWrap(false)
		applySafeFont(priceSrcFs, 9, "semibold")
		AHSellTab.sellPriceSrcFs = priceSrcFs

		-- Row 3: Undercut Rule row aligned on identical Zone 2 rail directly under Unit Price
		local ruleRow = CreateFrame("Frame", nil, form)
		ruleRow:SetHeight(24)
		ruleRow:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -62)
		ruleRow:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -62)
		AHSellTab.sellRuleRow = ruleRow

		local ruleLbl = ruleRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		ruleLbl:SetPoint("LEFT", ruleRow, "LEFT", 0, 0)
		ruleLbl:SetWidth(82)
		ruleLbl:SetHeight(22)
		ruleLbl:SetJustifyH("LEFT")
		ruleLbl:SetJustifyV("MIDDLE")
		ruleLbl:SetWordWrap(false)
		applySafeFont(ruleLbl, 10.5, "semibold")
		AHSellTab.sellRuleLbl = ruleLbl

		local ucBtns = {}
		for uIdx, spec in ipairs(H.SELL_UNDERCUT_SPECS) do
			local bw = (uIdx == 1) and 68 or 58
			local ub = makeFramedBtn(ruleRow, bw, 22, spec.label, 9.5)
			ub._ucKey = spec.key
			if uIdx == 1 then
				ub:SetPoint("LEFT", ruleLbl, "RIGHT", 8, 0)
			else
				ub:SetPoint("LEFT", ucBtns[uIdx - 1], "RIGHT", 5, 0)
			end
			ub:SetScript("OnClick", function()
				clearSellInputFocus()
				local of = getOrderFlow()
				if of and of.SetSellUndercutMode then
					local prevSerial = AHSellTab._renderSerial or 0
					AHSellTab._forceSyncPriceBoxes = true
					local okCall = pcall(of.SetSellUndercutMode, spec.key)
					if okCall and (AHSellTab._renderSerial or 0) == prevSerial then
						pcall(AHSellTab.Render)
					end
					AHSellTab._forceSyncPriceBoxes = false
				end
			end)
			addTip(ub, "Undercut Rule: " .. spec.label, "Set pricing rule to " .. spec.label .. " against lowest competitor listing.")
			ucBtns[uIdx] = ub
		end
		AHSellTab.sellUcBtns = ucBtns

		-- Row 4: Optional Starting Bid row (non-commodities only) on identical rail
		bidRow = CreateFrame("Frame", nil, form)
		bidRow:SetHeight(24)
		bidRow:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -92)
		bidRow:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -92)
		AHSellTab.sellBidRow = bidRow

		local bidLbl = bidRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bidLbl:SetPoint("LEFT", bidRow, "LEFT", 0, 0)
		bidLbl:SetWidth(82)
		bidLbl:SetJustifyH("LEFT")
		bidLbl:SetWordWrap(false)
		applySafeFont(bidLbl, 10.5, "semibold")
		AHSellTab.sellBidLbl = bidLbl

		bidGBox = makeSellEditBox(bidRow, 66, 6, commitBidPrice, triggerSellPostFromEnter,
			function() return bidSBox end, function() return priceCBox end)
		bidGBox:SetPoint("LEFT", bidLbl, "RIGHT", 8, 0)
		local bGTag = bidRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bGTag:SetPoint("LEFT", bidGBox, "RIGHT", 3, 0)
		bGTag:SetWidth(13)
		bGTag:SetJustifyH("CENTER")
		applySafeFont(bGTag, 10, "bold")
		AHSellTab.sellBidGBox = bidGBox
		AHSellTab.sellBidGTag = bGTag

		bidSBox = makeSellEditBox(bidRow, 36, 2, commitBidPrice, triggerSellPostFromEnter,
			function() return bidCBox end, function() return bidGBox end)
		bidSBox:SetPoint("LEFT", bGTag, "RIGHT", 6, 0)
		local bSTag = bidRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bSTag:SetPoint("LEFT", bidSBox, "RIGHT", 3, 0)
		bSTag:SetWidth(13)
		bSTag:SetJustifyH("CENTER")
		applySafeFont(bSTag, 10, "bold")
		AHSellTab.sellBidSBox = bidSBox
		AHSellTab.sellBidSTag = bSTag

		bidCBox = makeSellEditBox(bidRow, 36, 2, commitBidPrice, triggerSellPostFromEnter,
			function() return qtyBox end, function() return bidSBox end)
		bidCBox:SetPoint("LEFT", bSTag, "RIGHT", 6, 0)
		local bCTag = bidRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bCTag:SetPoint("LEFT", bidCBox, "RIGHT", 3, 0)
		bCTag:SetWidth(13)
		bCTag:SetJustifyH("CENTER")
		applySafeFont(bCTag, 10, "bold")
		AHSellTab.sellBidCBox = bidCBox
		AHSellTab.sellBidCTag = bCTag

		local bidHintFs = bidRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bidHintFs:SetPoint("LEFT", bCTag, "RIGHT", 10, 0)
		bidHintFs:SetJustifyH("LEFT")
		bidHintFs:SetWordWrap(false)
		applySafeFont(bidHintFs, 9.5, "regular")
		AHSellTab.sellBidHintFs = bidHintFs

		-- Row 5: Clean action bar (Post | Refresh | context-only Cancel) flush with Zone 2 left rail
		local postBtn = makeFramedBtn(topBar, 148, 30, "Post", 11.5, { name = "MerchantMasterSellPostBtn", useSkinArt = true })
		postBtn:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 0, 2)
		postBtn:SetScript("OnClick", function()
			commitSellInputsAndClearFocus()
			executePrimaryPostAction()
		end)
		addTip(postBtn, "Post Auction (Space)", function(self)
			local reason = self._disabledReason
			if type(reason) == "string" and reason ~= "" then
				local msg = SELL_STATIC.postBlockReasons[reason] or reason
				return "Cannot post: " .. msg
			end
			return "Post the selected Quantity at the displayed price. Pressing Spacebar while this tab is open also posts."
		end)
		AHSellTab.postBtn = postBtn

		local refreshBtn = makeFramedBtn(topBar, 110, 30, "Refresh", 10.5)
		refreshBtn:SetPoint("LEFT", postBtn, "RIGHT", 8, 0)
		refreshBtn:SetScript("OnClick", function()
			clearSellInputFocus()
			local of = getOrderFlow()
			if of and of.RefreshSellSearch then
				local prevSerial = AHSellTab._renderSerial or 0
				AHSellTab._forceSyncPriceBoxes = true
				local okCall, ok, err = pcall(of.RefreshSellSearch)
				if okCall and not ok and (err == "throttled" or err == "channel_busy") then
					local st = of.GetState and of.GetState()
					local sl = st and st.stages and st.stages.sell
					if sl then
						sl.notice = "AH busy - retrying scan..."
						sl.noticeKind = "warning"
						pcall(AHSellTab.Render)
					end
				elseif okCall and ok and (AHSellTab._renderSerial or 0) == prevSerial then
					pcall(AHSellTab.Render)
				end
				AHSellTab._forceSyncPriceBoxes = false
			end
		end)
		addTip(refreshBtn, "Refresh Live Prices", "Re-scan live Auction House prices for the selected or last posted item.")
		AHSellTab.sellRefreshBtn = refreshBtn

		local cancelBtn = makeFramedBtn(topBar, 92, 30, "Cancel", 10.5)
		cancelBtn:SetPoint("LEFT", refreshBtn, "RIGHT", 8, 0)
		cancelBtn:SetScript("OnClick", function()
			clearSellInputFocus()
			H.hideBelowVendorPopup()
			local of = getOrderFlow()
			if not of then return end
			local sl = of.GetState and of.GetState().stages.sell
			if sl and sl.warningConfirm and of.CancelPendingSellPost then
				of.CancelPendingSellPost("clear")
			elseif sl and sl.pendingPost ~= nil and of.CancelPendingSellPost then
				of.CancelPendingSellPost("user_cancel")
			end
		end)
		addTip(cancelBtn, "Cancel Pending Post", "Cancel the active post confirmation or low-price warning.")
		cancelBtn:Hide()
		AHSellTab.cancelBtn = cancelBtn
	end

	-- Zone 3 (Right): Vendor Value Bar -> Duration Row -> Standalone Deposit Bar -> 4-Row Cost & Payout Summary Card
	do
		local zone3 = CreateFrame("Frame", nil, topBar)
		zone3:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -12, -10)
		zone3:SetPoint("BOTTOMRIGHT", topBar, "BOTTOMRIGHT", -12, 10)
		zone3:SetWidth(319)
		AHSellTab.sellZone3 = zone3

		local vendorRow = CreateFrame("Frame", nil, zone3)
		vendorRow:SetPoint("TOPLEFT", zone3, "TOPLEFT", 0, 0)
		vendorRow:SetPoint("TOPRIGHT", zone3, "TOPRIGHT", 0, 0)
		vendorRow:SetHeight(22)
		if vendorRow.EnableMouse then vendorRow:EnableMouse(true) end
		vendorRow.plate = ns.Theme.NineApple(vendorRow, "glass_r8",
			{ 0.045, 0.045, 0.048, 0.94 },
			{ 0.541, 0.451, 0.251, 0.74 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		H.decorateObsidianWell(vendorRow, "glass_r8", 6)
		addTip(vendorRow, "Vendor Sell Value", function()
			local cutRate = (AHSellTab._c and AHSellTab._c.getAHCutRate and AHSellTab._c.getAHCutRate(false)) or 0.05
			local cutPct = math.floor(cutRate * 100 + 0.5)
			local netPct = math.max(0, 100 - cutPct)
			return string.format("Per-item NPC vendor price. Highlights red/amber whenever selling to a vendor beats your %d%% AH net after the %d%% AH cut.", netPct, cutPct)
		end)
		AHSellTab.sellVendorRow = vendorRow

		local vendorLbl = vendorRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		vendorLbl:SetPoint("LEFT", vendorRow, "LEFT", 8, 0)
		vendorLbl:SetHeight(16)
		vendorLbl:SetJustifyH("LEFT")
		vendorLbl:SetJustifyV("MIDDLE")
		vendorLbl:SetWordWrap(false)
		applySafeFont(vendorLbl, 10, "semibold")
		vendorLbl:SetText("Vendor Value")
		AHSellTab.sellVendorLbl = vendorLbl

		local vendorValFs = vendorRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		vendorValFs:SetPoint("RIGHT", vendorRow, "RIGHT", -8, 0)
		vendorValFs:SetPoint("LEFT", vendorLbl, "RIGHT", 6, 0)
		vendorValFs:SetHeight(16)
		vendorValFs:SetJustifyH("RIGHT")
		vendorValFs:SetJustifyV("MIDDLE")
		vendorValFs:SetWordWrap(false)
		applySafeFont(vendorValFs, 10, "semibold")
		AHSellTab.sellVendorValFs = vendorValFs

		-- Duration row (2h / 8h / 24h) between Vendor Value and Deposit
		local durRow = CreateFrame("Frame", nil, zone3)
		durRow:SetPoint("TOPLEFT", zone3, "TOPLEFT", 0, -26)
		durRow:SetPoint("TOPRIGHT", zone3, "TOPRIGHT", 0, -26)
		durRow:SetHeight(22)
		AHSellTab.sellDurRow = durRow

		local durLbl = durRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		durLbl:SetPoint("LEFT", durRow, "LEFT", 0, 0)
		durLbl:SetWidth(56)
		durLbl:SetHeight(22)
		durLbl:SetJustifyH("LEFT")
		durLbl:SetJustifyV("MIDDLE")
		durLbl:SetWordWrap(false)
		applySafeFont(durLbl, 10, "semibold")
		AHSellTab.sellDurLbl = durLbl

		local durBtns = {}
		local durTips = {
			"Short duration (2 hours). Lowest deposit cost; ideal for fast-moving items.",
			"Medium duration (8 hours). Balanced deposit cost and visibility.",
			"Long duration (24 hours). Highest deposit cost; best for slow-moving gear.",
		}
		for dIdx = 1, 3 do
			local db = makeFramedBtn(durRow, 82, 22, H.SELL_DUR_LABELS[dIdx], 9.5)
			if dIdx == 1 then
				db:SetPoint("LEFT", durLbl, "RIGHT", 4, 0)
			else
				db:SetPoint("LEFT", durBtns[dIdx - 1], "RIGHT", 5, 0)
			end
			db:SetScript("OnClick", function()
				commitSellInputsAndClearFocus()
				local of = getOrderFlow()
				if of and of.SetSellDuration then of.SetSellDuration(dIdx) end
			end)
			addTip(db, "Auction Duration: " .. tostring(H.SELL_DUR_LABELS[dIdx]), durTips[dIdx])
			durBtns[dIdx] = db
		end
		AHSellTab.sellDurBtns = durBtns

		-- Standalone Deposit Box directly underneath Duration (twin of Vendor Value)
		local depRow = CreateFrame("Frame", nil, zone3)
		depRow:SetPoint("TOPLEFT", zone3, "TOPLEFT", 0, -52)
		depRow:SetPoint("TOPRIGHT", zone3, "TOPRIGHT", 0, -52)
		depRow:SetHeight(22)
		if depRow.EnableMouse then depRow:EnableMouse(true) end
		depRow.plate = ns.Theme.NineApple(depRow, "glass_r8",
			{ 0.045, 0.045, 0.048, 0.94 },
			{ 0.725, 0.541, 0.180, 0.74 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		H.decorateObsidianWell(depRow, "glass_r8", 6)
		if depRow.SetScript then
			depRow:SetScript("OnEnter", function(self)
				if AHSellTab._h and AHSellTab._h.onSellDepEnter then
					AHSellTab._h.onSellDepEnter(self)
				end
			end)
			depRow:SetScript("OnLeave", function()
				if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
			end)
		end
		AHSellTab.sellDepRow = depRow

		local depLbl = depRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		depLbl:SetPoint("LEFT", depRow, "LEFT", 8, 0)
		depLbl:SetHeight(16)
		depLbl:SetJustifyH("LEFT")
		depLbl:SetJustifyV("MIDDLE")
		depLbl:SetWordWrap(false)
		applySafeFont(depLbl, 10, "semibold")
		depLbl:SetText("Deposit")
		AHSellTab.sellDepLbl = depLbl

		local depValFs = depRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		depValFs:SetPoint("RIGHT", depRow, "RIGHT", -8, 0)
		depValFs:SetPoint("LEFT", depLbl, "RIGHT", 6, 0)
		depValFs:SetHeight(16)
		depValFs:SetJustifyH("RIGHT")
		depValFs:SetJustifyV("MIDDLE")
		depValFs:SetWordWrap(false)
		applySafeFont(depValFs, 10, "semibold")
		AHSellTab.sellDepValFs = depValFs

		-- Complete Cost & Payout Summary Card (4 crisp uniform-font rows + 1px hairline before Net Payout)
		local summaryCard = CreateFrame("Frame", nil, zone3)
		summaryCard:SetPoint("TOPLEFT", zone3, "TOPLEFT", 0, -78)
		summaryCard:SetPoint("TOPRIGHT", zone3, "TOPRIGHT", 0, -78)
		summaryCard:SetHeight(78)
		if summaryCard.EnableMouse then summaryCard:EnableMouse(true) end
		summaryCard.plate = ns.Theme.NineApple(summaryCard, "glass_r8",
			{ 0.120, 0.086, 0.038, 0.96 },
			{ 0.753, 0.565, 0.180, 0.92 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		local summaryKpiBg = summaryCard:CreateTexture(nil, "BACKGROUND", nil, 1)
		summaryKpiBg:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 1, -1)
		summaryKpiBg:SetPoint("BOTTOMRIGHT", summaryCard, "BOTTOMRIGHT", -1, 1)
		summaryKpiBg:SetTexture(H.getGoblinSkinAsset("kpi_bg"))
		summaryKpiBg:SetVertexColor(1.0, 0.90, 0.68, 0.92)
		summaryCard.kpiBgTex = summaryKpiBg
		local summaryBronzeGrad = summaryCard:CreateTexture(nil, "BACKGROUND", nil, 2)
		summaryBronzeGrad:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 1, -4)
		summaryBronzeGrad:SetPoint("BOTTOMRIGHT", summaryCard, "BOTTOMRIGHT", -1, 1)
		summaryCard.bronzeGrad = summaryBronzeGrad
		local summaryTopAccent = summaryCard:CreateTexture(nil, "ARTWORK", nil, 2)
		summaryTopAccent:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 2, -1)
		summaryTopAccent:SetPoint("TOPRIGHT", summaryCard, "TOPRIGHT", -2, -1)
		summaryTopAccent:SetHeight(2)
		AHSellTab.sellSummaryTopAccent = summaryTopAccent
		if summaryCard.SetScript then
			summaryCard:SetScript("OnEnter", function(self)
				if not GameTooltip then return end
				local row = AHSellTab.sellCostRow
				local cutRate
				if row and row._liveChannel == "vendor" then
					cutRate = 0
				elseif row and row._costRef and row._costRef.meta and tonumber(row._costRef.meta.cut) ~= nil then
					cutRate = tonumber(row._costRef.meta.cut)
				else
					cutRate = (AHSellTab._c and AHSellTab._c.getAHCutRate and AHSellTab._c.getAHCutRate(false)) or 0.05
				end
				local cutPct = math.floor(cutRate * 100 + 0.5)
				local netPct = math.max(0, 100 - cutPct)
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:AddLine("Cost & Payout Summary", 1.0, 0.85, 0.35)
				GameTooltip:AddLine(
					"Price / Item: Unit buyout price per item.\n"
					.. "Total Price: Gross buyout (Quantity x Price).\n"
					.. string.format("AH Cut (%d%%): Auction House fee deducted when your auction sells.\n", cutPct)
					.. string.format("Net Payout (%d%%): Gold mailed to you after the %d%% AH cut.", netPct, cutPct),
					0.90, 0.92, 0.94, true)
				if row and row._costRef then
					GameTooltip:AddLine(" ")
					appendSellCostTooltipLines(GameTooltip, row, false)
				end
				if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(GameTooltip) end
				GameTooltip:Show()
			end)
			summaryCard:SetScript("OnLeave", function()
				if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
			end)
		end
		AHSellTab.sellSummaryCard = summaryCard

		-- Row 1: Price / Item (uniform 10pt font across all summary rows)
		local unitRow = CreateFrame("Frame", nil, summaryCard)
		unitRow:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 8, -5)
		unitRow:SetPoint("TOPRIGHT", summaryCard, "TOPRIGHT", -8, -5)
		unitRow:SetHeight(16)
		AHSellTab.sellUnitRow = unitRow

		local unitLbl = unitRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		unitLbl:SetPoint("LEFT", unitRow, "LEFT", 0, 0)
		unitLbl:SetHeight(16)
		unitLbl:SetJustifyH("LEFT")
		unitLbl:SetJustifyV("MIDDLE")
		unitLbl:SetWordWrap(false)
		applySafeFont(unitLbl, 10, "semibold")
		AHSellTab.sellUnitLbl = unitLbl

		local unitSummaryFs = unitRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		unitSummaryFs:SetPoint("RIGHT", unitRow, "RIGHT", 0, 0)
		unitSummaryFs:SetPoint("LEFT", unitLbl, "RIGHT", 4, 0)
		unitSummaryFs:SetHeight(16)
		unitSummaryFs:SetJustifyH("RIGHT")
		unitSummaryFs:SetJustifyV("MIDDLE")
		unitSummaryFs:SetWordWrap(false)
		applySafeFont(unitSummaryFs, 10, "semibold")
		AHSellTab.sellUnitSummaryFs = unitSummaryFs

		-- Row 2: Total Price (Gross)
		local totalLbl = summaryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		totalLbl:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 8, -22)
		totalLbl:SetHeight(16)
		totalLbl:SetJustifyH("LEFT")
		totalLbl:SetJustifyV("MIDDLE")
		totalLbl:SetWordWrap(false)
		applySafeFont(totalLbl, 10, "semibold")
		AHSellTab.sellTotalLbl = totalLbl

		local totalValFs = summaryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		totalValFs:SetPoint("TOPRIGHT", summaryCard, "TOPRIGHT", -8, -22)
		totalValFs:SetPoint("LEFT", totalLbl, "RIGHT", 4, 0)
		totalValFs:SetHeight(16)
		totalValFs:SetJustifyH("RIGHT")
		totalValFs:SetJustifyV("MIDDLE")
		totalValFs:SetWordWrap(false)
		applySafeFont(totalValFs, 10, "semibold")
		AHSellTab.sellTotalValFs = totalValFs

		-- Row 3: AH Cut (5%)
		local cutLbl = summaryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cutLbl:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 8, -39)
		cutLbl:SetHeight(16)
		cutLbl:SetJustifyH("LEFT")
		cutLbl:SetJustifyV("MIDDLE")
		cutLbl:SetWordWrap(false)
		applySafeFont(cutLbl, 10, "semibold")
		AHSellTab.sellCutLbl = cutLbl

		local cutValFs = summaryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cutValFs:SetPoint("TOPRIGHT", summaryCard, "TOPRIGHT", -8, -39)
		cutValFs:SetPoint("LEFT", cutLbl, "RIGHT", 4, 0)
		cutValFs:SetHeight(16)
		cutValFs:SetJustifyH("RIGHT")
		cutValFs:SetJustifyV("MIDDLE")
		cutValFs:SetWordWrap(false)
		applySafeFont(cutValFs, 10, "semibold")
		AHSellTab.sellCutValFs = cutValFs

		-- 1px hairline divider before Net Payout
		local summarySep = summaryCard:CreateTexture(nil, "ARTWORK")
		summarySep:SetHeight(1)
		summarySep:SetPoint("TOPLEFT", summaryCard, "TOPLEFT", 8, -56)
		summarySep:SetPoint("TOPRIGHT", summaryCard, "TOPRIGHT", -8, -56)
		AHSellTab.sellSummarySep = summarySep

		-- Row 4 (bottom): Net Payout (95%)
		local netLbl = summaryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		netLbl:SetPoint("BOTTOMLEFT", summaryCard, "BOTTOMLEFT", 8, 3)
		netLbl:SetHeight(18)
		netLbl:SetJustifyH("LEFT")
		netLbl:SetJustifyV("MIDDLE")
		netLbl:SetWordWrap(false)
		applySafeFont(netLbl, 10.5, "bold")
		AHSellTab.sellNetLbl = netLbl

		local netValFs = summaryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		netValFs:SetPoint("BOTTOMRIGHT", summaryCard, "BOTTOMRIGHT", -8, 3)
		netValFs:SetPoint("LEFT", netLbl, "RIGHT", 4, 0)
		netValFs:SetHeight(18)
		netValFs:SetJustifyH("RIGHT")
		netValFs:SetJustifyV("MIDDLE")
		netValFs:SetWordWrap(false)
		applySafeFont(netValFs, 10.5, "bold")
		AHSellTab.sellNetValFs = netValFs
	end

	-- Always-Shown Zero-Shift Notice Banner directly under Top Sale Bar (+ 1 pooled shield override button)
	local noticeBar, noticeFs = AHChrome.BuildNoticeBanner(tabFrame, topBar)
	AHSellTab.noticeBar = noticeBar
	AHSellTab.noticeFs = noticeFs
	local shieldOverrideBtn = makeFramedBtn(noticeBar, 108, 18, "Match Ask #1", 9)
	shieldOverrideBtn:SetPoint("RIGHT", noticeBar, "RIGHT", -4, 0)
	shieldOverrideBtn:SetScript("OnClick", function(self)
		clearSellInputFocus()
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell
		local cur = sl and sl.items and sl.items[sl.activeIndex]
		if not cur then return end
		local act = self._action
		local prevSerial = AHSellTab._renderSerial or 0
		AHSellTab._forceSyncPriceBoxes = true
		local okCall = false
		if act == "bypass" and of.SetSellShieldBypass then
			okCall = pcall(of.SetSellShieldBypass, sl.activeIndex, true)
		elseif act == "reenable" and of.SetSellShieldBypass then
			okCall = pcall(of.SetSellShieldBypass, sl.activeIndex, false)
		elseif act == "use_body" and of.ApplySellBodyPrice then
			okCall = pcall(of.ApplySellBodyPrice, sl.activeIndex)
		end
		if okCall and (AHSellTab._renderSerial or 0) == prevSerial then
			pcall(AHSellTab.Render)
		end
		AHSellTab._forceSyncPriceBoxes = false
	end)
	shieldOverrideBtn:Hide()
	AHSellTab.sellShieldOverrideBtn = shieldOverrideBtn

	-- Bottom-Left Categorized Bag Pane (permanently anchored below noticeBar for zero layout shift)
	local bagPane = CreateFrame("Frame", nil, tabFrame)
	bagPane:SetWidth(234)
	bagPane:SetPoint("TOPLEFT", noticeBar, "BOTTOMLEFT", 0, -6)
	bagPane:SetPoint("BOTTOMLEFT", tabFrame, "BOTTOMLEFT", 10, 10)
	bagPane.plate = ns.Theme.NineApple(bagPane, "glass_r10",
		{ 0.045, 0.045, 0.048, 0.94 },
		{ 0.725, 0.541, 0.180, 0.80 },
		{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
	H.decorateObsidianWell(bagPane, "glass_r10", 8)
	local bagTopAccent = bagPane:CreateTexture(nil, "ARTWORK", nil, 2)
	bagTopAccent:SetPoint("TOPLEFT", bagPane, "TOPLEFT", 2, -1)
	bagTopAccent:SetPoint("TOPRIGHT", bagPane, "TOPRIGHT", -2, -1)
	bagTopAccent:SetHeight(2)
	AHSellTab.sellBagTopAccent = bagTopAccent
	AHSellTab.sellBagPane = bagPane

	local bagHdrBg = bagPane:CreateTexture(nil, "BACKGROUND", nil, 3)
	bagHdrBg:SetPoint("TOPLEFT", bagPane, "TOPLEFT", 2, -2)
	bagHdrBg:SetPoint("TOPRIGHT", bagPane, "TOPRIGHT", -2, -2)
	bagHdrBg:SetHeight(22)
	AHSellTab.sellBagHdrBg = bagHdrBg

	local bagHdrBevel = bagPane:CreateTexture(nil, "ARTWORK", nil, 1)
	bagHdrBevel:SetPoint("TOPLEFT", bagHdrBg, "TOPLEFT", 0, 0)
	bagHdrBevel:SetPoint("TOPRIGHT", bagHdrBg, "TOPRIGHT", 0, 0)
	bagHdrBevel:SetHeight(1)
	bagHdrBevel:SetColorTexture(1.0, 1.0, 1.0, 0.09)
	AHSellTab.sellBagHdrBevel = bagHdrBevel

	local bagHdrSep = bagPane:CreateTexture(nil, "ARTWORK", nil, 2)
	bagHdrSep:SetPoint("TOPLEFT", bagHdrBg, "BOTTOMLEFT", 0, 0)
	bagHdrSep:SetPoint("TOPRIGHT", bagHdrBg, "BOTTOMRIGHT", 0, 0)
	bagHdrSep:SetHeight(1)
	AHSellTab.sellBagHdrSep = bagHdrSep

	local bagHdrFs = bagPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bagHdrFs:SetPoint("LEFT", bagHdrBg, "LEFT", 8, 0)
	applySafeFont(bagHdrFs, 10.5, "semibold")
	bagHdrFs:SetText("BAGS")
	AHSellTab.sellBagHdrFs = bagHdrFs

	local bagCountFs = bagPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bagCountFs:SetPoint("RIGHT", bagHdrBg, "RIGHT", -8, 0)
	applySafeFont(bagCountFs, 9.5, "semibold")
	AHSellTab.sellBagCountFs = bagCountFs

	local bagGrid = CreateFrame("Frame", nil, bagPane)
	bagGrid:SetPoint("TOPLEFT", bagPane, "TOPLEFT", 8, -28)
	bagGrid:SetPoint("BOTTOMRIGHT", bagPane, "BOTTOMRIGHT", -6, 8)
	AHSellTab.sellBagGrid = bagGrid

	local function setBagScroll(newOff)
		local visLayCount = getBagVisibleLayoutCount(bagScrollOffset)
		local maxOff = math.max(0, #bagLayoutCache - visLayCount)
		local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
		if clamped == bagScrollOffset then return end
		bagScrollOffset = clamped
		renderBagGrid(false, isLightTheme())
	end
	local function stepBagScroll(delta)
		setBagScroll(bagScrollOffset - (delta > 0 and 1 or -1))
	end
	if bagGrid.EnableMouseWheel then bagGrid:EnableMouseWheel(true) end
	bagGrid:SetScript("OnMouseWheel", function(_, delta) stepBagScroll(delta) end)
	local bagScroll = makeLightScrollbar(bagGrid, stepBagScroll, setBagScroll, BAG_TILE_ROW_H)
	AHSellTab.sellBagScroll = bagScroll

	local bagCatHdrs = {}
	for i = 1, 10 do
		local h = bagGrid:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		h:SetJustifyH("LEFT")
		h:SetWordWrap(false)
		applySafeFont(h, 9.5, "semibold")
		h:Hide()
		bagCatHdrs[i] = h
	end
	AHSellTab.sellBagCatHdrs = bagCatHdrs

	-- Lightweight bag tiles with pre-allocated hover sheen & tactile click micro-animation
	local bagTiles = {}
	for i = 1, 45 do
		local tile = CreateFrame("Button", nil, bagGrid)
		tile:SetSize(H.BAG_TILE_SZ, H.BAG_TILE_SZ)
		tile._hovered = false
		tile._pressed = false
		tile._pressPending = 0
		tile._texInset = 3
		tile._br, tile._bg, tile._bb, tile._ba = 0.83, 0.64, 0.24, 0.45

		local borderTex = tile:CreateTexture(nil, "BACKGROUND", nil, 0)
		borderTex:SetAllPoints(tile)
		borderTex:SetColorTexture(0.83, 0.64, 0.24, 0.45)
		tile.borderTex = borderTex

		local fillTex = tile:CreateTexture(nil, "BACKGROUND", nil, 1)
		fillTex:SetPoint("TOPLEFT", tile, "TOPLEFT", 1, -1)
		fillTex:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
		fillTex:SetColorTexture(0.04, 0.11, 0.08, 0.94)
		tile.fillTex = fillTex

		local tex = tile:CreateTexture(nil, "ARTWORK")
		tex:SetPoint("TOPLEFT", tile, "TOPLEFT", 3, -3)
		tex:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -3, 3)
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		tile.tex = tex

		local hoverTex = tile:CreateTexture(nil, "OVERLAY", nil, 1)
		hoverTex:SetPoint("TOPLEFT", tile, "TOPLEFT", 1, -1)
		hoverTex:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
		hoverTex:SetColorTexture(1.0, 0.94, 0.72, 0.18)
		hoverTex:Hide()
		tile.hoverTex = hoverTex

		local pressTex = tile:CreateTexture(nil, "OVERLAY", nil, 2)
		pressTex:SetPoint("TOPLEFT", tile, "TOPLEFT", 1, -1)
		pressTex:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
		pressTex:SetColorTexture(1.0, 1.0, 1.0, 0.28)
		pressTex:Hide()
		tile.pressTex = pressTex

		tile._pressRestore = function()
			tile._pressPending = math.max(0, (tile._pressPending or 1) - 1)
			if tile._pressPending > 0 then return end
			if not tile._pressed then
				H.setTileIconInset(tile, 3)
			end
			pressTex:Hide()
		end
		tile.PlayPressPulse = H.bagTilePlayPressPulse

		local cntFs = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cntFs:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -3, 2)
		applySafeFont(cntFs, 9, "bold")
		tile.cntFs = cntFs

		if tile.RegisterForClicks then tile:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
		tile:SetScript("OnMouseDown", function(self)
			if not self._bagRec then return end
			self._pressed = true
			H.setTileIconInset(self, 5)
		end)
		tile:SetScript("OnMouseUp", function(self)
			self._pressed = false
			if (self._pressPending or 0) <= 0 then
				H.setTileIconInset(self, 3)
			end
		end)
		tile:SetScript("OnClick", function(self)
			local rec = self._bagRec
			if not rec then return end
			self:PlayPressPulse()
			clearSellInputFocus()
			local of = getOrderFlow()
			if not (of and of.AddBagItemToSell) then return end
			local prevSerial = AHSellTab._renderSerial or 0
			AHSellTab._forceSyncPriceBoxes = true
			local okCall = pcall(of.AddBagItemToSell, rec.itemID, nil, {
				channel = "ah",
				itemLink = rec.itemLink,
				name = rec.name,
				classID = rec.classID,
				itemLevel = rec.itemLevel,
				quality = rec.quality,
				useDefaultQty = true,
			})
			if okCall and (AHSellTab._renderSerial or 0) == prevSerial then
				pcall(AHSellTab.Render)
			end
			AHSellTab._forceSyncPriceBoxes = false
		end)
		tile:SetScript("OnEnter", function(self)
			self._hovered = true
			hoverTex:Show()
			borderTex:SetColorTexture(self._br or 0.83, self._bg or 0.64, self._bb or 0.24, 1.0)
			local rec = self._bagRec
			if not (rec and GameTooltip) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if rec.itemLink and GameTooltip.SetHyperlink then
				pcall(GameTooltip.SetHyperlink, GameTooltip, rec.itemLink)
			else
				GameTooltip:AddLine(tostring(rec.name or "Item"), H.getQualityRGB(rec.quality))
			end
			GameTooltip:AddLine(" ", 1, 1, 1)
			GameTooltip:AddLine(string.format("In Bags: %dx (%s)", rec.totalCount or 1, rec.className or "Misc"), 0.85, 0.88, 0.92)
			GameTooltip:AddLine("Click: Select / Stage for AH", 0.30, 0.92, 0.56)
			if (rec.vendorSell or 0) > 0 then
				GameTooltip:AddLine("Vendor Value: " .. formatSellCoinMoney(rec.vendorSell) .. " ea", 0.98, 0.82, 0.38)
			end
			if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(GameTooltip) end
			GameTooltip:Show()
		end)
		tile:SetScript("OnLeave", function(self)
			self._hovered = false
			self._pressed = false
			hoverTex:Hide()
			borderTex:SetColorTexture(self._br or 0.83, self._bg or 0.64, self._bb or 0.24, self._ba or 0.72)
			if (self._pressPending or 0) <= 0 then
				H.setTileIconInset(self, 3)
			end
			if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
		end)
		tile:Hide()
		bagTiles[i] = tile
	end
	AHSellTab.sellBagTiles = bagTiles

	-- Bottom-Right Spacious Tabbed Panel (Current Prices / Sell Queue / Price History)
	local pricesBox = CreateFrame("Frame", nil, tabFrame)
	pricesBox:SetPoint("TOPLEFT", bagPane, "TOPRIGHT", 10, 0)
	pricesBox:SetPoint("BOTTOMRIGHT", tabFrame, "BOTTOMRIGHT", -10, 38)
	local pricesPlate = ns.Theme.NineApple(pricesBox, "glass_r10",
		{ 0.045, 0.045, 0.048, 0.95 },
		{ 0.725, 0.541, 0.180, 0.80 },
		{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
	pricesBox.plate = pricesPlate
	H.decorateObsidianWell(pricesBox, "glass_r10", 8)
	local pricesTopAccent = pricesBox:CreateTexture(nil, "ARTWORK", nil, 2)
	pricesTopAccent:SetPoint("TOPLEFT", pricesBox, "TOPLEFT", 2, -1)
	pricesTopAccent:SetPoint("TOPRIGHT", pricesBox, "TOPRIGHT", -2, -1)
	pricesTopAccent:SetHeight(2)
	AHSellTab.sellPricesTopAccent = pricesTopAccent
	AHSellTab.sellPricesBox = pricesBox
	AHSellTab.sellPricesPlate = pricesPlate

	-- Sub-Tab 1: Current Prices (Auctionator-Parity 3-col Commodity / 5-col Equipment + vertical column guide lines)
	local pricesView = CreateFrame("Frame", nil, pricesBox)
	pricesView:SetAllPoints(pricesBox)
	AHSellTab.sellPricesView = pricesView

	local pHdrBg = pricesView:CreateTexture(nil, "BACKGROUND", nil, 3)
	pHdrBg:SetPoint("TOPLEFT", pricesView, "TOPLEFT", 2, -2)
	pHdrBg:SetPoint("TOPRIGHT", pricesView, "TOPRIGHT", -2, -2)
	pHdrBg:SetHeight(22)
	AHSellTab.sellPricesHdrBg = pHdrBg

	local pHdrBevel = pricesView:CreateTexture(nil, "ARTWORK", nil, 1)
	pHdrBevel:SetPoint("TOPLEFT", pHdrBg, "TOPLEFT", 0, 0)
	pHdrBevel:SetPoint("TOPRIGHT", pHdrBg, "TOPRIGHT", 0, 0)
	pHdrBevel:SetHeight(1)
	pHdrBevel:SetColorTexture(1.0, 1.0, 1.0, 0.09)
	AHSellTab.sellPricesHdrBevel = pHdrBevel

	local pHdr = CreateFrame("Frame", nil, pricesView)
	pHdr:SetPoint("TOPLEFT", pricesView, "TOPLEFT", 10, -2)
	pHdr:SetPoint("TOPRIGHT", pricesView, "TOPRIGHT", -10, -2)
	pHdr:SetHeight(22)
	AHSellTab.sellPricesHdr = pHdr

	local pHdrSep = pricesView:CreateTexture(nil, "ARTWORK", nil, 2)
	pHdrSep:SetPoint("TOPLEFT", pHdrBg, "BOTTOMLEFT", 0, 0)
	pHdrSep:SetPoint("TOPRIGHT", pHdrBg, "BOTTOMRIGHT", 0, 0)
	pHdrSep:SetHeight(1)
	AHSellTab.sellPricesHdrSep = pHdrSep

	local function makeColHdr(txt, align)
		local fs = pHdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetJustifyH(align or "LEFT")
		fs:SetJustifyV("MIDDLE")
		fs:SetWordWrap(false)
		applySafeFont(fs, 9.5, "semibold")
		fs:SetText(txt)
		return fs
	end
	local pCol1 = makeColHdr("Unit Price", "RIGHT")
	local pCol2 = makeColHdr("Bid Price", "RIGHT")
	local pCol3 = makeColHdr("Avail", "RIGHT")
	local pCol4 = makeColHdr("iLvl", "RIGHT")
	local pCol5 = makeColHdr("Owned?", "RIGHT")
	AHSellTab.sellPricesCol1 = pCol1
	AHSellTab.sellPricesCol2 = pCol2
	AHSellTab.sellPricesCol3 = pCol3
	AHSellTab.sellPricesCol4 = pCol4
	AHSellTab.sellPricesCol5 = pCol5

	local pListArea = CreateFrame("Frame", nil, pricesView)
	pListArea:SetPoint("TOPLEFT", pHdr, "BOTTOMLEFT", 0, -2)
	pListArea:SetPoint("BOTTOMRIGHT", pricesView, "BOTTOMRIGHT", -10, 6)
	AHSellTab.sellPricesListArea = pListArea
	if pListArea.HookScript then
		pListArea:HookScript("OnSizeChanged", function()
			lastPricesLayoutKey = nil
		end)
	end

	-- 4 vertical column guide lines spanning from pHdr top down to pListArea bottom
	local vDivs = {}
	for i = 1, 4 do
		local d = pricesView:CreateTexture(nil, "ARTWORK")
		d:SetWidth(1)
		d:Hide()
		vDivs[i] = d
	end
	AHSellTab.sellPricesVDivs = vDivs

	local pEmptyFs = pListArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	pEmptyFs:SetPoint("CENTER", pListArea, "CENTER", 0, 0)
	pEmptyFs:SetJustifyH("CENTER")
	applySafeFont(pEmptyFs, 10.5, "semibold")
	pEmptyFs:Hide()
	AHSellTab.sellPricesEmptyFs = pEmptyFs

	local function setPricesScroll(newOff)
		local list = getCurrentSellListings()
		local visRows = getVisibleRowCount(pListArea, H.SELL_PRICES_ROW_H, H.SELL_PRICES_VISIBLE_ROWS, 3)
		local maxOff = math.max(0, #list - visRows)
		local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
		if clamped == pricesScrollOffset then return end
		pricesScrollOffset = clamped
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell or { items = {}, activeIndex = 1 }
		local cur = sl.items and sl.items[sl.activeIndex]
		renderPricesList(of, sl, cur, isLightTheme())
	end
	local function stepPricesScroll(delta)
		setPricesScroll(pricesScrollOffset - (delta > 0 and 1 or -1))
	end
	if pListArea.EnableMouseWheel then pListArea:EnableMouseWheel(true) end
	pListArea:SetScript("OnMouseWheel", function(_, delta) stepPricesScroll(delta) end)
	local pScroll = makeLightScrollbar(pListArea, stepPricesScroll, setPricesScroll, H.SELL_PRICES_ROW_H)
	AHSellTab.sellPricesScroll = pScroll

	local pRows = {}
	for i = 1, H.SELL_PRICES_VISIBLE_ROWS do
		local pr = CreateFrame("Button", nil, pListArea)
		pr:SetHeight(H.SELL_PRICES_ROW_H)
		pr.bg = pr:CreateTexture(nil, "BACKGROUND", nil, 0)
		pr.bg:SetAllPoints()
		-- Pooled cumulative depth bar (alpha 0.12, right-anchored growing left, zero per-render allocations)
		pr.depthBar = pr:CreateTexture(nil, "BACKGROUND", nil, 1)
		pr.depthBar:SetPoint("TOPRIGHT", pr, "TOPRIGHT", 0, -1)
		pr.depthBar:SetPoint("BOTTOMRIGHT", pr, "BOTTOMRIGHT", 0, 1)
		pr.depthBar:SetWidth(1)
		pr.depthBar:SetColorTexture(0.85, 0.68, 0.26, 0.12)
		pr.depthBar:Hide()
		pr._depthAlpha = 0.12
		pr.selBar = pr:CreateTexture(nil, "ARTWORK", nil, 0)
		pr.selBar:SetPoint("TOPLEFT", pr, "TOPLEFT", 0, -1)
		pr.selBar:SetPoint("BOTTOMLEFT", pr, "BOTTOMLEFT", 0, 1)
		pr.selBar:SetWidth(3)
		pr.selBar:SetColorTexture(0.96, 0.78, 0.30, 0.95)
		pr.selBar:Hide()
		pr._isSelected = false
		pr.hoverTex = pr:CreateTexture(nil, "ARTWORK", nil, 1)
		pr.hoverTex:SetAllPoints()
		pr.hoverTex:SetColorTexture(1.0, 0.95, 0.80, 0.10)
		if pr.hoverTex.SetAlpha then pr.hoverTex:SetAlpha(0) end
		pr.hoverTex:Hide()
		local function makeCell(align)
			local fs = pr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetJustifyH(align or "LEFT")
			fs:SetJustifyV("MIDDLE")
			fs:SetWordWrap(false)
			applySafeFont(fs, 10, "regular")
			return fs
		end
		pr.c1 = makeCell("RIGHT")
		pr.c2 = makeCell("RIGHT")
		pr.c3 = makeCell("RIGHT")
		pr.c4 = makeCell("RIGHT")
		pr.c5 = makeCell("RIGHT")
		pr:SetScript("OnClick", function(self)
			if not self._listing then return end
			local of = getOrderFlow()
			local sl = of and of.GetState and of.GetState().stages.sell
			local cur = sl and sl.items and sl.items[sl.activeIndex]
			if not (cur and cur.status ~= "done" and (cur.remaining or 0) > 0) then return end
			clearSellInputFocus()
			if of and of.SelectSellListingPrice then
				local exact = (_G.IsShiftKeyDown and _G.IsShiftKeyDown()) == true
				local prevSerial = AHSellTab._renderSerial or 0
				AHSellTab._forceSyncPriceBoxes = true
				local okCall, okSel = pcall(of.SelectSellListingPrice, self._listing, exact)
				if okCall and okSel and (AHSellTab._renderSerial or 0) == prevSerial then
					pcall(AHSellTab.Render)
				end
				AHSellTab._forceSyncPriceBoxes = false
			end
		end)
		pr:SetScript("OnEnter", function(self)
			if not self._listing then return end
			if self.hoverTex then
				if self.hoverTex.SetAlpha then self.hoverTex:SetAlpha(0.25) end
				self.hoverTex:Show()
				if ns.Theme and type(ns.Theme.FadeAlpha) == "function" then
					ns.Theme.FadeAlpha(self.hoverTex, 1.0, 0.085, false)
				elseif self.hoverTex.SetAlpha then
					self.hoverTex:SetAlpha(1.0)
				end
			end
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			if self._listing.containsOwnerItem then
				GameTooltip:AddLine("Your Auction Listing", 0.30, 0.92, 0.56)
				GameTooltip:AddLine("Click: Match your price", 0.90, 0.92, 0.94)
			else
				GameTooltip:AddLine("Click: Undercut using Rule", 1.0, 0.85, 0.35)
				GameTooltip:AddLine("Shift-Click: Match exact price", 0.72, 0.86, 1.0)
			end
			local rec = self._listing
			local rq = math.max(1, tonumber(rec.quantity) or 1)
			local totD = math.max(rq, tonumber(self._totalDepthQty) or rq)
			local pctD = math.floor(rq * 100 / totD + 0.5)
			local sCnt = tonumber(rec.totalNumberOfOwners) or (type(rec.owners) == "table" and #rec.owners) or tonumber(rec.auctionCount) or 0
			local sTxt = (sCnt > 0) and tostring(math.floor(sCnt)) or "?"
			GameTooltip:AddLine(string.format("Depth: %du (%d%% of %du) | Sellers: %s", rq, pctD, totD, sTxt), 0.78, 0.82, 0.88)
			if self._pBait == true then
				local curIt = self._curItem
				local refP = curIt and (tonumber(curIt.shieldAsk2Price) or tonumber(curIt.shieldBodyPrice) or tonumber(curIt.shieldAnchorPrice)) or 0
				local recP = tonumber(rec.price) or 0
				if refP > 0 and recP > 0 and recP < refP then
					local dropPct = math.floor((1 - (recP / refP)) * 100 + 0.5)
					local refLbl = (curIt and (tonumber(curIt.shieldAsk2Price) or 0) > 0) and "Ask #2" or "body"
					GameTooltip:AddLine(string.format("Skipped by Lowball Shield (-%d%% vs %s)", dropPct, refLbl), 1.0, 0.68, 0.20)
				else
					GameTooltip:AddLine("Skipped by Lowball Shield", 1.0, 0.68, 0.20)
				end
			end
			if ns.Theme and ns.Theme.LiftTooltip then ns.Theme.LiftTooltip(GameTooltip) end
			GameTooltip:Show()
		end)
		pr:SetScript("OnLeave", function(self)
			if self.hoverTex then
				if ns.Theme and type(ns.Theme.StopFade) == "function" then ns.Theme.StopFade(self.hoverTex) end
				if self.hoverTex.SetAlpha then self.hoverTex:SetAlpha(0) end
				self.hoverTex:Hide()
			end
			if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
		end)
		pr:SetScript("OnHide", function(self)
			if self.hoverTex then
				if ns.Theme and type(ns.Theme.StopFade) == "function" then ns.Theme.StopFade(self.hoverTex) end
				if self.hoverTex.SetAlpha then self.hoverTex:SetAlpha(0) end
				self.hoverTex:Hide()
			end
		end)
		pr:Hide()
		pRows[i] = pr
	end
	AHSellTab.sellPricesRows = pRows

	-- Sub-Tab 2: Sell Queue (no per-row channel toggle button)
	local queueView = CreateFrame("Frame", nil, pricesBox)
	queueView:SetAllPoints(pricesBox)
	queueView:Hide()
	AHSellTab.sellQueueView = queueView

	local qHdrBg = queueView:CreateTexture(nil, "BACKGROUND", nil, 3)
	qHdrBg:SetPoint("TOPLEFT", queueView, "TOPLEFT", 2, -2)
	qHdrBg:SetPoint("TOPRIGHT", queueView, "TOPRIGHT", -2, -2)
	qHdrBg:SetHeight(24)
	AHSellTab.sellQueueHdrBg = qHdrBg

	local qHdrBevel = queueView:CreateTexture(nil, "ARTWORK", nil, 1)
	qHdrBevel:SetPoint("TOPLEFT", qHdrBg, "TOPLEFT", 0, 0)
	qHdrBevel:SetPoint("TOPRIGHT", qHdrBg, "TOPRIGHT", 0, 0)
	qHdrBevel:SetHeight(1)
	qHdrBevel:SetColorTexture(1.0, 1.0, 1.0, 0.09)
	AHSellTab.sellQueueHdrBevel = qHdrBevel

	local qHdrSep = queueView:CreateTexture(nil, "ARTWORK", nil, 2)
	qHdrSep:SetPoint("TOPLEFT", qHdrBg, "BOTTOMLEFT", 0, 0)
	qHdrSep:SetPoint("TOPRIGHT", qHdrBg, "BOTTOMRIGHT", 0, 0)
	qHdrSep:SetHeight(1)
	AHSellTab.sellQueueHdrSep = qHdrSep

	local qHdr = CreateFrame("Frame", nil, queueView)
	qHdr:SetPoint("TOPLEFT", queueView, "TOPLEFT", 10, -2)
	qHdr:SetPoint("TOPRIGHT", queueView, "TOPRIGHT", -10, -2)
	qHdr:SetHeight(24)

	local qHdrFs = qHdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	qHdrFs:SetPoint("LEFT", qHdr, "LEFT", 2, 0)
	qHdrFs:SetJustifyH("LEFT")
	applySafeFont(qHdrFs, 10, "semibold")
	AHSellTab.sellQueueHdrFs = qHdrFs

	local qClearBtn = makeFramedBtn(qHdr, 56, 20, "Clear", 9.5)
	qClearBtn:SetPoint("RIGHT", qHdr, "RIGHT", 0, 0)
	qClearBtn:SetScript("OnClick", function()
		clearSellInputFocus()
		local of = getOrderFlow()
		if of and of.ClearSellQueue then
			local prevSerial = AHSellTab._renderSerial or 0
			AHSellTab._forceSyncPriceBoxes = true
			local okCall = pcall(of.ClearSellQueue)
			if okCall and (AHSellTab._renderSerial or 0) == prevSerial then
				pcall(AHSellTab.Render)
			end
			AHSellTab._forceSyncPriceBoxes = false
		end
	end)
	addTip(qClearBtn, "Clear Sell Queue", "Remove all queued items from the Sell Queue.")
	AHSellTab.sellQueueClearBtn = qClearBtn

	local qListArea = CreateFrame("Frame", nil, queueView)
	qListArea:SetPoint("TOPLEFT", qHdr, "BOTTOMLEFT", 0, -4)
	qListArea:SetPoint("BOTTOMRIGHT", queueView, "BOTTOMRIGHT", -10, 6)
	AHSellTab.sellQueueListArea = qListArea

	local qEmptyFs = qListArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	qEmptyFs:SetPoint("CENTER", qListArea, "CENTER", 0, 0)
	qEmptyFs:SetJustifyH("CENTER")
	applySafeFont(qEmptyFs, 10.5, "regular")
	qEmptyFs:SetText(palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Sell Queue is empty. Click items on the left or drag to top.|r")
	qEmptyFs:Hide()
	AHSellTab.sellQueueEmptyFs = qEmptyFs

	local function setQueueScroll(newOff)
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell or { items = {}, activeIndex = 1 }
		local items = sl.items or {}
		local visRows = getVisibleRowCount(qListArea, H.SELL_QUEUE_ROW_H, H.SELL_QUEUE_VISIBLE_ROWS, 3)
		local maxOff = math.max(0, #items - visRows)
		local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
		if clamped == queueScrollOffset then return end
		queueScrollOffset = clamped
		renderQueueList(of, sl, items, isLightTheme())
	end
	local function stepQueueScroll(delta)
		setQueueScroll(queueScrollOffset - (delta > 0 and 1 or -1))
	end
	if qListArea.EnableMouseWheel then qListArea:EnableMouseWheel(true) end
	qListArea:SetScript("OnMouseWheel", function(_, delta) stepQueueScroll(delta) end)
	local qScroll = makeLightScrollbar(qListArea, stepQueueScroll, setQueueScroll, H.SELL_QUEUE_ROW_H)
	AHSellTab.sellQueueScroll = qScroll

	local qRows = {}
	for i = 1, H.SELL_QUEUE_VISIBLE_ROWS do
		local qr = CreateFrame("Button", nil, qListArea)
		qr:SetHeight(H.SELL_QUEUE_ROW_H)
		qr.bg = qr:CreateTexture(nil, "BACKGROUND")
		qr.bg:SetAllPoints()
		qr.hoverTex = qr:CreateTexture(nil, "ARTWORK", nil, 1)
		qr.hoverTex:SetAllPoints()
		qr.hoverTex:SetColorTexture(1.0, 0.95, 0.80, 0.10)
		qr.hoverTex:Hide()

		qr.icon = qr:CreateTexture(nil, "ARTWORK")
		qr.icon:SetSize(20, 20)
		qr.icon:SetPoint("LEFT", qr, "LEFT", 4, 0)
		qr.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

		qr.removeBtn = makeFramedBtn(qr, 20, 20, "X", 9)
		qr.removeBtn:SetPoint("RIGHT", qr, "RIGHT", -2, 0)
		qr.removeBtn:SetScript("OnClick", function()
			if not qr._itemIndex then return end
			clearSellInputFocus()
			local of = getOrderFlow()
			if of and of.RemoveSellItem then
				local prevSerial = AHSellTab._renderSerial or 0
				AHSellTab._forceSyncPriceBoxes = true
				local okCall = pcall(of.RemoveSellItem, qr._itemIndex)
				if okCall and (AHSellTab._renderSerial or 0) == prevSerial then
					pcall(AHSellTab.Render)
				end
				AHSellTab._forceSyncPriceBoxes = false
			end
		end)

		qr.priceFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qr.priceFs:SetPoint("RIGHT", qr.removeBtn, "LEFT", -10, 0)
		qr.priceFs:SetWidth(116)
		qr.priceFs:SetJustifyH("RIGHT")
		qr.priceFs:SetWordWrap(false)
		applySafeFont(qr.priceFs, 9.5, "semibold")

		qr.qtyFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qr.qtyFs:SetPoint("RIGHT", qr.priceFs, "LEFT", -10, 0)
		qr.qtyFs:SetWidth(58)
		qr.qtyFs:SetJustifyH("RIGHT")
		qr.qtyFs:SetWordWrap(false)
		applySafeFont(qr.qtyFs, 9.5, "regular")

		qr.nameFs = qr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qr.nameFs:SetPoint("LEFT", qr.icon, "RIGHT", 6, 0)
		qr.nameFs:SetPoint("RIGHT", qr.qtyFs, "LEFT", -8, 0)
		qr.nameFs:SetJustifyH("LEFT")
		qr.nameFs:SetWordWrap(false)
		applySafeFont(qr.nameFs, 10, "semibold")

		qr:SetScript("OnClick", function(self)
			if not self._itemIndex then return end
			clearSellInputFocus()
			local of = getOrderFlow()
			if of and of.SelectSellItem then
				local prevSerial = AHSellTab._renderSerial or 0
				AHSellTab._forceSyncPriceBoxes = true
				local okCall = pcall(of.SelectSellItem, self._itemIndex)
				if okCall and (AHSellTab._renderSerial or 0) == prevSerial then
					pcall(AHSellTab.Render)
				end
				AHSellTab._forceSyncPriceBoxes = false
			end
		end)
		qr:SetScript("OnEnter", function(self)
			if self._itemIndex and self.hoverTex then
				if self.hoverTex.SetAlpha then self.hoverTex:SetAlpha(0.25) end
				self.hoverTex:Show()
				if ns.Theme and type(ns.Theme.FadeAlpha) == "function" then
					ns.Theme.FadeAlpha(self.hoverTex, 1.0, 0.085, false)
				elseif self.hoverTex.SetAlpha then
					self.hoverTex:SetAlpha(1.0)
				end
			end
		end)
		qr:SetScript("OnLeave", function(self)
			if self.hoverTex then
				if ns.Theme and type(ns.Theme.StopFade) == "function" then ns.Theme.StopFade(self.hoverTex) end
				if self.hoverTex.SetAlpha then self.hoverTex:SetAlpha(0) end
				self.hoverTex:Hide()
			end
		end)
		qr:SetScript("OnHide", function(self)
			if self.hoverTex then
				if ns.Theme and type(ns.Theme.StopFade) == "function" then ns.Theme.StopFade(self.hoverTex) end
				if self.hoverTex.SetAlpha then self.hoverTex:SetAlpha(0) end
				self.hoverTex:Hide()
			end
		end)
		qr:Hide()
		qRows[i] = qr
	end
	AHSellTab.sellQueueRows = qRows

	-- Sub-Tab 3: Price History
	local histView = CreateFrame("Frame", nil, pricesBox)
	histView:SetAllPoints(pricesBox)
	histView:Hide()
	AHSellTab.sellHistoryView = histView

	local hHdrBg = histView:CreateTexture(nil, "BACKGROUND", nil, 3)
	hHdrBg:SetPoint("TOPLEFT", histView, "TOPLEFT", 2, -2)
	hHdrBg:SetPoint("TOPRIGHT", histView, "TOPRIGHT", -2, -2)
	hHdrBg:SetHeight(24)
	AHSellTab.sellHistoryHdrBg = hHdrBg

	local hHdrBevel = histView:CreateTexture(nil, "ARTWORK", nil, 1)
	hHdrBevel:SetPoint("TOPLEFT", hHdrBg, "TOPLEFT", 0, 0)
	hHdrBevel:SetPoint("TOPRIGHT", hHdrBg, "TOPRIGHT", 0, 0)
	hHdrBevel:SetHeight(1)
	hHdrBevel:SetColorTexture(1.0, 1.0, 1.0, 0.09)
	AHSellTab.sellHistoryHdrBevel = hHdrBevel

	local hHdrSep = histView:CreateTexture(nil, "ARTWORK", nil, 2)
	hHdrSep:SetPoint("TOPLEFT", hHdrBg, "BOTTOMLEFT", 0, 0)
	hHdrSep:SetPoint("TOPRIGHT", hHdrBg, "BOTTOMRIGHT", 0, 0)
	hHdrSep:SetHeight(1)
	AHSellTab.sellHistoryHdrSep = hHdrSep

	-- Compact mini trend sparkline header (16 pooled bar textures, zero per-render allocations)
	local hSpark = CreateFrame("Frame", nil, histView)
	hSpark:SetSize(112, 18)
	hSpark:SetPoint("TOPRIGHT", histView, "TOPRIGHT", -12, -5)
	hSpark.baseline = hSpark:CreateTexture(nil, "BACKGROUND", nil, 0)
	hSpark.baseline:SetPoint("BOTTOMLEFT", hSpark, "BOTTOMLEFT", 0, 0)
	hSpark.baseline:SetPoint("BOTTOMRIGHT", hSpark, "BOTTOMRIGHT", 0, 0)
	hSpark.baseline:SetHeight(1)
	hSpark.baseline:SetColorTexture(1, 1, 1, 0.22)
	hSpark.bars = {}
	for bi = 1, 16 do
		local bar = hSpark:CreateTexture(nil, "ARTWORK", nil, 1)
		bar:SetSize(5, 4)
		bar:SetColorTexture(0.30, 0.82, 0.48, 0.75)
		bar:Hide()
		hSpark.bars[bi] = bar
	end
	hSpark._pointCount = 0
	if hSpark.EnableMouse then hSpark:EnableMouse(true) end
	if hSpark.SetScript then
		hSpark:SetScript("OnEnter", H.onHistorySparkEnter)
		hSpark:SetScript("OnLeave", function()
			if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
		end)
	end
	hSpark:Hide()
	AHSellTab.sellHistorySparkline = hSpark

	local hSummaryFs = histView:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hSummaryFs:SetPoint("TOPLEFT", histView, "TOPLEFT", 12, -8)
	hSummaryFs:SetPoint("RIGHT", hSpark, "LEFT", -10, 0)
	hSummaryFs:SetJustifyH("LEFT")
	hSummaryFs:SetWordWrap(false)
	applySafeFont(hSummaryFs, 10, "semibold")
	AHSellTab.sellHistorySummaryFs = hSummaryFs

	local hListArea = CreateFrame("Frame", nil, histView)
	hListArea:SetPoint("TOPLEFT", histView, "TOPLEFT", 10, -48)
	hListArea:SetPoint("BOTTOMRIGHT", histView, "BOTTOMRIGHT", -10, 6)
	AHSellTab.sellHistoryListArea = hListArea

	local hEmptyFs = hListArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hEmptyFs:SetPoint("CENTER", hListArea, "CENTER", 0, 0)
	hEmptyFs:SetJustifyH("CENTER")
	applySafeFont(hEmptyFs, 10.5, "regular")
	hEmptyFs:Hide()
	AHSellTab.sellHistoryEmptyFs = hEmptyFs

	local function setHistoryScroll(newOff)
		local visRows = getVisibleRowCount(hListArea, H.SELL_HISTORY_ROW_H, H.SELL_HISTORY_VISIBLE_ROWS, 3)
		local maxOff = math.max(0, #historyCacheRows - visRows)
		local clamped = math.max(0, math.min(maxOff, math.floor(newOff or 0)))
		if clamped == historyScrollOffset then return end
		historyScrollOffset = clamped
		local of = getOrderFlow()
		local sl = of and of.GetState and of.GetState().stages.sell or { items = {}, activeIndex = 1 }
		local cur = sl.items and sl.items[sl.activeIndex]
		renderHistoryList(true, of, sl, cur, isLightTheme())
	end
	local function stepHistoryScroll(delta)
		setHistoryScroll(historyScrollOffset - (delta > 0 and 1 or -1))
	end
	if hListArea.EnableMouseWheel then hListArea:EnableMouseWheel(true) end
	hListArea:SetScript("OnMouseWheel", function(_, delta) stepHistoryScroll(delta) end)
	local hScroll = makeLightScrollbar(hListArea, stepHistoryScroll, setHistoryScroll, H.SELL_HISTORY_ROW_H)
	AHSellTab.sellHistoryScroll = hScroll

	local hRows = {}
	for i = 1, H.SELL_HISTORY_VISIBLE_ROWS do
		local hr = CreateFrame("Frame", nil, hListArea)
		hr:SetHeight(H.SELL_HISTORY_ROW_H)
		hr.bg = hr:CreateTexture(nil, "BACKGROUND")
		hr.bg:SetAllPoints()
		local function mk(x, w, align)
			local fs = hr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("LEFT", hr, "LEFT", x, 0)
			fs:SetWidth(w)
			fs:SetJustifyH(align or "LEFT")
			fs:SetWordWrap(false)
			applySafeFont(fs, 10, "regular")
			return fs
		end
		hr.c1 = mk(4, 72, "LEFT")
		hr.c2 = mk(82, 134, "RIGHT")
		hr.c3 = mk(226, 76, "RIGHT")
		hr.c4 = mk(312, 96, "RIGHT")
		hr.c5 = mk(414, 72, "RIGHT")
		hr:Hide()
		hRows[i] = hr
	end
	AHSellTab.sellHistoryRows = hRows

	-- Bottom Mini-Tabs beneath Right Panel (Current Prices / Sell Queue / Price History)
	local subTabBtns = {}
	local subSpecs = {
		{ key = "prices", label = "Current Prices", w = 116 },
		{ key = "queue", label = "Sell Queue", w = 110 },
		{ key = "history", label = "Price History", w = 112 },
	}
	for idx, spec in ipairs(subSpecs) do
		local b = AHChrome.BuildSubTabButton(tabFrame, spec.label, spec.w)
		if idx == 1 then
			b:SetPoint("TOPLEFT", pricesBox, "BOTTOMLEFT", 6, -4)
		else
			b:SetPoint("LEFT", subTabBtns[subSpecs[idx - 1].key], "RIGHT", 6, 0)
		end
		b:SetScript("OnClick", function()
			clearSellInputFocus()
			AHSellTab.SetSubTab(spec.key)
		end)
		subTabBtns[spec.key] = b
	end
	AHSellTab.subTabBtns = subTabBtns
	if ns.Theme and ns.Theme.RegisterWidget then
		ns.Theme.RegisterWidget(tabFrame, function()
			lastChromeKey = nil
			if AHSellTab.IsShown() then
				AHSellTab.Render()
			elseif tabFrame then
				tabFrame._mmRenderDirty = true
			end
		end)
	end
	if ns.Theme and type(ns.Theme.OnCurrencyChanged) == "function" then
		ns.Theme.OnCurrencyChanged(function()
			if AHSellTab.IsShown() then
				AHSellTab.Render()
			elseif tabFrame then
				tabFrame._mmRenderDirty = true
			end
		end)
	end
end

function AHSellTab.SetSubTab(key)
	if key ~= "prices" and key ~= "queue" and key ~= "history" then return false end
	activeSubTab = key
	AHSellTab.activeSubTab = key
	AHSellTab.Render()
	return true
end

function AHSellTab.HandleBagDrop(bag, slot)
	if not initialized then buildUI() end
	local of = getOrderFlow()
	if not (of and of.AddCursorItemToSell) then return false, "no_api" end
	local b, s = bag, slot
	local hasCursor = (_G.GetCursorInfo and _G.GetCursorInfo() ~= nil)
		or (_G.C_Cursor and _G.C_Cursor.GetCursorItem and _G.C_Cursor.GetCursorItem() ~= nil)
	if b == nil or s == nil then
		if (_G.C_Cursor and _G.C_Cursor.GetCursorItem) then
			local okC, loc = pcall(_G.C_Cursor.GetCursorItem)
			if okC and type(loc) == "table" and not (_G.issecrettable and _G.issecrettable(loc)) then
				if loc.GetBagAndSlot then
					local okBS, lb, ls = pcall(loc.GetBagAndSlot, loc)
					if okBS and lb ~= nil and ls ~= nil and not (_G.issecretvalue and (_G.issecretvalue(lb) or _G.issecretvalue(ls))) then
						b, s = lb, ls
					end
				elseif loc.bagID ~= nil and loc.slotIndex ~= nil and not (_G.issecretvalue and (_G.issecretvalue(loc.bagID) or _G.issecretvalue(loc.slotIndex))) then
					b, s = loc.bagID, loc.slotIndex
				end
			end
		end
		if (b == nil or s == nil) and hasCursor and lastPickedBag ~= nil and lastPickedSlot ~= nil then
			b, s = lastPickedBag, lastPickedSlot
		end
	end
	lastPickedBag, lastPickedSlot = nil, nil
	bagCacheDirty = true
	if AHSellTab.clearSellInputFocus then AHSellTab.clearSellInputFocus() end
	AHSellTab._forceSyncPriceBoxes = true
	local okCall, ok, res = pcall(of.AddCursorItemToSell, b, s)
	pcall(AHSellTab.Render)
	AHSellTab._forceSyncPriceBoxes = false
	AHSellTab.SyncSpaceBinding()
	if not okCall then return false, ok end
	return ok, res
end

local function triggerOpenSellAutoScan(of)
	if not (of and of.ScanSellItemMarket and isAHOpensafe()) then return false end
	local sl = of.GetState and of.GetState().stages.sell
	if not (sl and sl.items) then return false end
	local cur = sl.items[sl.activeIndex]
	if not (cur and cur.channel == "ah" and (cur.remaining or 0) > 0
		and cur.status ~= "done" and cur.status ~= "skipped") then
		return false
	end
	if sl.pendingSearch and sl.pendingSearch.itemID == cur.itemID then
		return false
	end
	local itemKey = tostring(cur.itemID or 0) .. ":" .. tostring(cur.itemLink or "") .. ":" .. tostring(sl.activeIndex or 1)
	local now = nowAutoScanMono()
	if lastAutoScanItemKey == itemKey and now > 0 and lastAutoScanAt > 0 and (now - lastAutoScanAt) < 2.0 then
		return false
	end
	local ok, err = of.ScanSellItemMarket(sl.activeIndex, "select")
	if ok or err == "throttled" or err == "channel_busy" then
		lastAutoScanItemKey = itemKey
		lastAutoScanAt = now
	end
	return ok, err
end

layoutTopBar = function()
	if not (AHSellTab.topBar and AHSellTab.sellZone1 and AHSellTab.sellForm and AHSellTab.sellZone3) then return end
	local w = (AHSellTab.topBar.GetWidth and AHSellTab.topBar:GetWidth()) or 0
	if w < 600 then
		local ahf = _G.AuctionHouseFrame
		local ahfW = (ahf and ahf.GetWidth and ahf:GetWidth()) or 0
		if ahfW >= 640 then
			w = ahfW - 32
		else
			local tw = (tabFrame and tabFrame.GetWidth and tabFrame:GetWidth()) or 784
			w = math.max(764, tw - 20)
		end
	end
	w = math.floor(w + 0.5)
	if w == lastTopBarLayoutW then return end
	lastTopBarLayoutW = w

	local tb = AHChrome.ComputeTopBarWidths(w)
	local wide, pad, gap = tb.wide, tb.pad, tb.gap
	local z1W, z2W, z3W = tb.z1W, tb.z2W, tb.z3W
	local div1X, z2X, div2X = tb.div1X, tb.z2X, tb.div2X

	AHSellTab.sellZone1:ClearAllPoints()
	AHSellTab.sellZone1:SetPoint("TOPLEFT", AHSellTab.topBar, "TOPLEFT", pad, -10)
	AHSellTab.sellZone1:SetPoint("BOTTOMLEFT", AHSellTab.topBar, "BOTTOMLEFT", pad, 10)
	AHSellTab.sellZone1:SetWidth(z1W)

	local iconSz = wide and 52 or 42
	local z1Pad = wide and 8 or 6
	local txtX = wide and 68 or 58
	local txtW = math.max(96, z1W - txtX - z1Pad)
	local fullZ1W = math.max(140, z1W - z1Pad * 2)
	AHSellTab.iconDropBtn:SetSize(iconSz, iconSz)
	AHSellTab.iconDropBtn:ClearAllPoints()
	AHSellTab.iconDropBtn:SetPoint("TOPLEFT", AHSellTab.sellZone1, "TOPLEFT", z1Pad, -22)
	AHSellTab.zone1EyebrowFs:ClearAllPoints()
	AHSellTab.zone1EyebrowFs:SetPoint("TOPLEFT", AHSellTab.sellZone1, "TOPLEFT", z1Pad, -6)
	AHSellTab.zone1EyebrowFs:SetWidth(fullZ1W)
	AHSellTab.activeFs:ClearAllPoints()
	AHSellTab.activeFs:SetPoint("TOPLEFT", AHSellTab.sellZone1, "TOPLEFT", txtX, -22)
	AHSellTab.activeFs:SetWidth(txtW)
	AHSellTab.spotSubFs:ClearAllPoints()
	AHSellTab.spotSubFs:SetPoint("TOPLEFT", AHSellTab.sellZone1, "TOPLEFT", z1Pad, wide and -78 or -68)
	AHSellTab.spotSubFs:SetWidth(fullZ1W)
	AHSellTab.spotMetaFs:SetWidth(fullZ1W)
	AHSellTab._isWideTopBar = wide
	AHSellTab._lastFullZ1W = fullZ1W
	if AHSellTab.sellCostRow then
		AHSellTab.sellCostRow:ClearAllPoints()
		AHSellTab.sellCostRow:SetPoint("BOTTOMLEFT", AHSellTab.sellZone1, "BOTTOMLEFT", z1Pad, 4)
		AHSellTab.sellCostRow:SetPoint("BOTTOMRIGHT", AHSellTab.sellZone1, "BOTTOMRIGHT", -z1Pad, 4)
		AHSellTab.sellCostRow:SetWidth(fullZ1W)
		if AHSellTab.sellCostRow:IsShown() and AHSellTab.sellCostRow._lastCur then
			updateSellCostReadout(AHSellTab.sellCostRow._lastCur, AHSellTab.sellCostRow._liveQty,
				AHSellTab.sellCostRow._liveEffUnit, AHSellTab.sellCostRow._liveBid,
				AHSellTab.sellCostRow._liveIsComm, AHSellTab.sellCostRow._lastLight)
		end
	end
	if AHSellTab.sellSuggestRow then
		AHSellTab._h.anchorSellSuggestRow()
		if AHSellTab.sellSuggestRow:IsShown() and AHSellTab.sellSuggestRow._lastCur then
			AHSellTab._h.updateSellSuggestReadout(getOrderFlow(), AHSellTab.sellSuggestRow._lastCur,
				AHSellTab.sellSuggestRow._lastLight)
		end
	end

	AHSellTab.topDiv1:ClearAllPoints()
	AHSellTab.topDiv1:SetPoint("TOP", AHSellTab.topBar, "TOPLEFT", div1X, -12)
	AHSellTab.topDiv1:SetPoint("BOTTOM", AHSellTab.topBar, "BOTTOMLEFT", div1X, 12)

	AHSellTab.topDiv2:ClearAllPoints()
	AHSellTab.topDiv2:SetPoint("TOP", AHSellTab.topBar, "TOPLEFT", div2X, -12)
	AHSellTab.topDiv2:SetPoint("BOTTOM", AHSellTab.topBar, "BOTTOMLEFT", div2X, 12)

	AHSellTab.sellForm:ClearAllPoints()
	AHSellTab.sellForm:SetPoint("TOPLEFT", AHSellTab.topBar, "TOPLEFT", z2X, -10)
	AHSellTab.sellForm:SetSize(z2W, 156)

	local lblW = wide and 82 or 68
	local railGap = wide and 8 or 4
	local qtyBtnW = wide and 24 or 22
	local qtyGap = wide and 4 or 3
	local qtyBoxW = wide and 56 or 48
	local maxBtnW = wide and 50 or 42
	local maxGap = wide and 8 or 5
	local maxInfoGap = wide and 10 or 6

	AHSellTab.sellQtyLbl:SetWidth(lblW)
	AHSellTab.sellPriceLbl:SetWidth(lblW)
	AHSellTab.sellRuleLbl:SetWidth(lblW)
	AHSellTab.sellBidLbl:SetWidth(lblW)

	AHSellTab.sellQtyMinus:SetSize(qtyBtnW, 24)
	AHSellTab.sellQtyMinus:ClearAllPoints()
	AHSellTab.sellQtyMinus:SetPoint("LEFT", AHSellTab.sellQtyLbl, "RIGHT", railGap, 0)
	AHSellTab.sellQtyBox:SetWidth(qtyBoxW)
	AHSellTab.sellQtyBox:ClearAllPoints()
	AHSellTab.sellQtyBox:SetPoint("LEFT", AHSellTab.sellQtyMinus, "RIGHT", qtyGap, 0)
	AHSellTab.sellQtyPlus:SetSize(qtyBtnW, 24)
	AHSellTab.sellQtyPlus:ClearAllPoints()
	AHSellTab.sellQtyPlus:SetPoint("LEFT", AHSellTab.sellQtyBox, "RIGHT", qtyGap, 0)
	AHSellTab.sellMaxBtn:SetSize(maxBtnW, 24)
	AHSellTab.sellMaxBtn:ClearAllPoints()
	AHSellTab.sellMaxBtn:SetPoint("LEFT", AHSellTab.sellQtyPlus, "RIGHT", maxGap, 0)
	AHSellTab.sellMaxInfoFs:ClearAllPoints()
	AHSellTab.sellMaxInfoFs:SetPoint("LEFT", AHSellTab.sellMaxBtn, "RIGHT", maxInfoGap, 0)
	AHSellTab.sellMaxInfoFs:SetPoint("RIGHT", AHSellTab.sellForm, "RIGHT", 0, 0)

	local gW = wide and 62 or 50
	local scW = wide and 36 or 30
	local tagGap = wide and 3 or 2
	local segGap = wide and 4 or 4
	local pillGap = wide and 6 or 5

	AHSellTab.sellPriceGBox:SetWidth(gW)
	AHSellTab.sellPriceGBox:ClearAllPoints()
	AHSellTab.sellPriceGBox:SetPoint("LEFT", AHSellTab.sellPriceLbl, "RIGHT", railGap, 0)
	AHSellTab.sellPriceGTag:ClearAllPoints()
	AHSellTab.sellPriceGTag:SetPoint("LEFT", AHSellTab.sellPriceGBox, "RIGHT", tagGap, 0)
	AHSellTab.sellPriceSBox:SetWidth(scW)
	AHSellTab.sellPriceSBox:ClearAllPoints()
	AHSellTab.sellPriceSBox:SetPoint("LEFT", AHSellTab.sellPriceGTag, "RIGHT", segGap, 0)
	AHSellTab.sellPriceSTag:ClearAllPoints()
	AHSellTab.sellPriceSTag:SetPoint("LEFT", AHSellTab.sellPriceSBox, "RIGHT", tagGap, 0)
	AHSellTab.sellPriceCBox:SetWidth(scW)
	AHSellTab.sellPriceCBox:ClearAllPoints()
	AHSellTab.sellPriceCBox:SetPoint("LEFT", AHSellTab.sellPriceSTag, "RIGHT", segGap, 0)
	AHSellTab.sellPriceCTag:ClearAllPoints()
	AHSellTab.sellPriceCTag:SetPoint("LEFT", AHSellTab.sellPriceCBox, "RIGHT", tagGap, 0)
	local priceUsedW = lblW + railGap + gW + tagGap + 13 + segGap + scW + tagGap + 13 + segGap + scW + tagGap + 13 + pillGap
	local maxPillW = math.max(36, z2W - priceUsedW)
	AHSellTab.sellPriceSrcPill:SetWidth(math.min(wide and 76 or 66, maxPillW))
	AHSellTab.sellPriceSrcPill:ClearAllPoints()
	AHSellTab.sellPriceSrcPill:SetPoint("LEFT", AHSellTab.sellPriceCTag, "RIGHT", pillGap, 0)

	-- Zone 2 Row 3: Undercut Rule buttons aligned on identical Zone 2 rail directly under Unit Price
	local ucGap = wide and 5 or 3
	local ruleRailW = math.max(180, math.min(wide and 272 or 234, z2W - lblW - railGap))
	local matchW = wide and 68 or 56
	local otherW = math.floor((ruleRailW - matchW - ucGap * 3) / 3)
	local lastW = ruleRailW - matchW - otherW * 2 - ucGap * 3
	for uIdx = 1, #AHSellTab.sellUcBtns do
		local ub = AHSellTab.sellUcBtns[uIdx]
		local uw = (uIdx == 1) and matchW or ((uIdx == #AHSellTab.sellUcBtns) and lastW or otherW)
		ub:SetWidth(uw)
		ub:ClearAllPoints()
		if uIdx == 1 then
			ub:SetPoint("LEFT", AHSellTab.sellRuleLbl, "RIGHT", railGap, 0)
		else
			ub:SetPoint("LEFT", AHSellTab.sellUcBtns[uIdx - 1], "RIGHT", ucGap, 0)
		end
	end

	-- Zone 2 Row 4: Starting Bid (equipment only)
	AHSellTab.sellBidGBox:SetWidth(gW)
	AHSellTab.sellBidGBox:ClearAllPoints()
	AHSellTab.sellBidGBox:SetPoint("LEFT", AHSellTab.sellBidLbl, "RIGHT", railGap, 0)
	AHSellTab.sellBidGTag:ClearAllPoints()
	AHSellTab.sellBidGTag:SetPoint("LEFT", AHSellTab.sellBidGBox, "RIGHT", tagGap, 0)
	AHSellTab.sellBidSBox:SetWidth(scW)
	AHSellTab.sellBidSBox:ClearAllPoints()
	AHSellTab.sellBidSBox:SetPoint("LEFT", AHSellTab.sellBidGTag, "RIGHT", segGap, 0)
	AHSellTab.sellBidSTag:ClearAllPoints()
	AHSellTab.sellBidSTag:SetPoint("LEFT", AHSellTab.sellBidSBox, "RIGHT", tagGap, 0)
	AHSellTab.sellBidCBox:SetWidth(scW)
	AHSellTab.sellBidCBox:ClearAllPoints()
	AHSellTab.sellBidCBox:SetPoint("LEFT", AHSellTab.sellBidSTag, "RIGHT", segGap, 0)
	AHSellTab.sellBidCTag:ClearAllPoints()
	AHSellTab.sellBidCTag:SetPoint("LEFT", AHSellTab.sellBidCBox, "RIGHT", tagGap, 0)
	AHSellTab.sellBidHintFs:ClearAllPoints()
	AHSellTab.sellBidHintFs:SetPoint("LEFT", AHSellTab.sellBidCTag, "RIGHT", pillGap, 0)
	AHSellTab.sellBidHintFs:SetPoint("RIGHT", AHSellTab.sellForm, "RIGHT", 0, 0)

	-- Zone 2 Row 5: Post | Refresh | context-only Cancel (both wide and compact)
	local actGap = wide and 8 or 6
	local actSpan = math.min(z2W, wide and 366 or 306)
	local pW = wide and 148 or math.floor(actSpan * 0.42)
	local refW = wide and 110 or math.floor(actSpan * 0.30)
	local canW = math.max(66, actSpan - pW - refW - actGap * 2)
	AHSellTab.postBtn:SetSize(pW, 30)
	AHSellTab.postBtn:ClearAllPoints()
	AHSellTab.postBtn:SetPoint("BOTTOMLEFT", AHSellTab.sellForm, "BOTTOMLEFT", 0, 2)
	AHSellTab.sellRefreshBtn:SetSize(refW, 30)
	AHSellTab.sellRefreshBtn:ClearAllPoints()
	AHSellTab.sellRefreshBtn:SetPoint("LEFT", AHSellTab.postBtn, "RIGHT", actGap, 0)
	AHSellTab.cancelBtn:SetSize(canW, 30)
	AHSellTab.cancelBtn:ClearAllPoints()
	AHSellTab.cancelBtn:SetPoint("LEFT", AHSellTab.sellRefreshBtn, "RIGHT", actGap, 0)

	-- Zone 3: Vendor Value -> Duration -> Complete Cost & Payout Summary Card
	AHSellTab.sellZone3:ClearAllPoints()
	AHSellTab.sellZone3:SetPoint("TOPRIGHT", AHSellTab.topBar, "TOPRIGHT", -pad, -10)
	AHSellTab.sellZone3:SetPoint("BOTTOMRIGHT", AHSellTab.topBar, "BOTTOMRIGHT", -pad, 10)
	AHSellTab.sellZone3:SetWidth(z3W)

	local z3LblW = wide and 56 or 48
	local z3Gap = 4
	local z3RailW = z3W - z3LblW - z3Gap
	AHSellTab.sellDurLbl:SetWidth(z3LblW)

	local durGap = wide and 5 or 3
	local durW = math.floor((z3RailW - durGap * 2) / 3)
	local durLastW = z3RailW - durW * 2 - durGap * 2
	for dIdx = 1, 3 do
		local db = AHSellTab.sellDurBtns[dIdx]
		db:SetWidth(dIdx == 3 and durLastW or durW)
		db:ClearAllPoints()
		if dIdx == 1 then
			db:SetPoint("LEFT", AHSellTab.sellDurLbl, "RIGHT", z3Gap, 0)
		else
			db:SetPoint("LEFT", AHSellTab.sellDurBtns[dIdx - 1], "RIGHT", durGap, 0)
		end
	end
end

local function paintStaticChrome(isLight)
	local skinKey = (ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin()) or "default"
	local chromeKey = (isLight and "L:" or "D:") .. tostring(skinKey)
	if chromeKey == lastChromeKey then return end
	lastChromeKey = chromeKey

	local pal = getPal()
	local brassFiligree = { 0.725, 0.541, 0.180 } -- #b98a2e
	local bronzeBrass = { 0.541, 0.451, 0.251 }   -- #8a7340
	local sepCol = isLight and { 0.00, 0.00, 0.00 } or { 0.659, 0.510, 0.212 } -- #a88236
	local boxFill = isLight and { 0.98, 0.99, 1.00, 1.0 } or { 0.042, 0.042, 0.046, 0.95 }
	local boxStroke = isLight and { 0.60, 0.65, 0.74, 0.90 } or { 0.541, 0.451, 0.251, 0.82 }
	local boxInk = isLight and { 0.07, 0.09, 0.13, 1.0 } or { 1.0, 1.0, 1.0, 1.0 }
	local topFill = isLight and { 0.95, 0.96, 0.98, 1.0 } or { 0.020, 0.018, 0.016, 0.22 }
	local topStroke = isLight and { 0.00, 0.00, 0.00, 0.16 } or { brassFiligree[1], brassFiligree[2], brassFiligree[3], 0.72 }
	local bagFill = isLight and { 0.96, 0.97, 0.99, 1.0 } or { 0.045, 0.045, 0.048, 0.94 }
	local bagStroke = isLight and { 0.00, 0.00, 0.00, 0.16 } or { brassFiligree[1], brassFiligree[2], brassFiligree[3], 0.80 }
	local pricesFill = isLight and { 0.96, 0.97, 0.99, 1.0 } or { 0.045, 0.045, 0.048, 0.95 }
	local pricesStroke = isLight and { 0.00, 0.00, 0.00, 0.16 } or { brassFiligree[1], brassFiligree[2], brassFiligree[3], 0.80 }

	-- Concept 4: open Blizzard AuctionHouseFrame warm mottled rock in dark/custom mode; opaque light plate in Light mode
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

	AHSellTab.topBar.plate:SetFill(topFill[1], topFill[2], topFill[3], topFill[4])
	AHSellTab.topBar.plate:SetStroke(topStroke[1], topStroke[2], topStroke[3], topStroke[4])

	AHSellTab.sellBagPane.plate:SetFill(bagFill[1], bagFill[2], bagFill[3], bagFill[4])
	AHSellTab.sellBagPane.plate:SetStroke(bagStroke[1], bagStroke[2], bagStroke[3], bagStroke[4])
	paintObsidianWell(AHSellTab.sellBagPane, isLight, nil, 0.62)

	AHSellTab.sellPricesPlate:SetFill(pricesFill[1], pricesFill[2], pricesFill[3], pricesFill[4])
	AHSellTab.sellPricesPlate:SetStroke(pricesStroke[1], pricesStroke[2], pricesStroke[3], pricesStroke[4])
	paintObsidianWell(AHSellTab.sellPricesBox, isLight, nil, 0.62)

	if AHSellTab.topBarTopAccent then
		if isLight then
			AHSellTab.topBarTopAccent:SetColorTexture(0.14, 0.42, 0.78, 0.45)
			AHSellTab.topBarTopAccent:Show()
		else
			AHSellTab.topBarTopAccent:Hide()
		end
	end
	if AHSellTab.sellBagTopAccent then
		if isLight then
			AHSellTab.sellBagTopAccent:SetColorTexture(0.14, 0.42, 0.78, 0.40)
			AHSellTab.sellBagTopAccent:Show()
		else
			AHSellTab.sellBagTopAccent:Hide()
		end
	end
	if AHSellTab.sellPricesTopAccent then
		if isLight then
			AHSellTab.sellPricesTopAccent:SetColorTexture(0.06, 0.48, 0.88, 0.60)
			AHSellTab.sellPricesTopAccent:Show()
		else
			AHSellTab.sellPricesTopAccent:Hide()
		end
	end

	-- Concept 4 hides vertical topBar zone dividers in Dark mode so Zone 2 sits directly on open Blizzard stone
	if AHSellTab.topDiv1 then
		if isLight then
			AHSellTab.topDiv1:SetColorTexture(0.00, 0.00, 0.00, 0.18)
			AHSellTab.topDiv1:Show()
		else
			AHSellTab.topDiv1:Hide()
		end
	end
	if AHSellTab.topDiv2 then
		if isLight then
			AHSellTab.topDiv2:SetColorTexture(0.00, 0.00, 0.00, 0.18)
			AHSellTab.topDiv2:Show()
		else
			AHSellTab.topDiv2:Hide()
		end
	end

	-- Zone 1: smoky-obsidian well + silver-iron inner rim + brass filigree outer border
	if AHSellTab.sellZone1 and AHSellTab.sellZone1.plate then
		AHSellTab.sellZone1.plate:SetFill(isLight and 0.92 or 0.045, isLight and 0.94 or 0.045, isLight and 0.97 or 0.048, isLight and 0.86 or 0.94)
		AHSellTab.sellZone1.plate:SetStroke(isLight and 0.00 or brassFiligree[1], isLight and 0.00 or brassFiligree[2], isLight and 0.00 or brassFiligree[3], isLight and 0.14 or 0.88)
		paintObsidianWell(AHSellTab.sellZone1, isLight, nil, 0.58)
	end

	-- Zone 1 item drop socket: Goblin Baron socket.blp in dark/custom mode, clean Apple Glass in Light mode
	if AHSellTab.iconDropBtn then
		if AHSellTab.iconDropBtn.plate then
			AHSellTab.iconDropBtn.plate:SetFill(isLight and 0.92 or 0.045, isLight and 0.94 or 0.045, isLight and 0.97 or 0.048, isLight and 1.0 or 0.98)
		end
		if AHSellTab.iconDropBtn.socketTex then
			if isLight then
				AHSellTab.iconDropBtn.socketTex:Hide()
			else
				AHSellTab.iconDropBtn.socketTex:SetTexture(getGoblinSkinAsset("socket"))
				AHSellTab.iconDropBtn.socketTex:SetVertexColor(1.0, 1.0, 1.0, 1.0)
				AHSellTab.iconDropBtn.socketTex:Show()
			end
		end
	end

	-- Zone 3 Summary Card: Goblin Baron dark bronze kpi_bg.blp plaque + #c0902e border in dark mode; clean card in Light mode
	if AHSellTab.sellSummarySep then
		AHSellTab.sellSummarySep:SetColorTexture(isLight and 0.00 or 0.753, isLight and 0.00 or 0.565, isLight and 0.00 or 0.180, isLight and 0.14 or 0.42)
	end
	if AHSellTab.sellSummaryTopAccent then
		if isLight then
			AHSellTab.sellSummaryTopAccent:SetColorTexture(0.06, 0.48, 0.88, 0.55)
			AHSellTab.sellSummaryTopAccent:Show()
		else
			AHSellTab.sellSummaryTopAccent:Hide()
		end
	end
	if AHSellTab.sellSummaryCard then
		local sc = AHSellTab.sellSummaryCard
		if sc.plate then
			sc.plate:SetFill(isLight and 0.91 or 0.120, isLight and 0.93 or 0.086, isLight and 0.96 or 0.038, isLight and 0.95 or 0.96)
			sc.plate:SetStroke(isLight and 0.00 or 0.753, isLight and 0.00 or 0.565, isLight and 0.00 or 0.180, isLight and 0.18 or 0.92)
		end
		if sc.bronzeGrad then
			if isLight then
				sc.bronzeGrad:Hide()
			else
				applyVerticalGradient(sc.bronzeGrad, SUMMARY_BRONZE_TOP, SUMMARY_BRONZE_BOT)
				sc.bronzeGrad:Show()
			end
		end
		if sc.kpiBgTex then
			if isLight then
				sc.kpiBgTex:Hide()
			else
				sc.kpiBgTex:SetTexture(getGoblinSkinAsset("kpi_bg"))
				sc.kpiBgTex:SetVertexColor(1.0, 0.90, 0.68, 0.92)
				sc.kpiBgTex:Show()
			end
		end
	end
	if AHSellTab.sellDepRow and AHSellTab.sellDepRow.plate then
		AHSellTab.sellDepRow.plate:SetFill(isLight and 0.91 or 0.045, isLight and 0.93 or 0.045, isLight and 0.96 or 0.048, isLight and 0.95 or 0.94)
		AHSellTab.sellDepRow.plate:SetStroke(isLight and 0.00 or brassFiligree[1], isLight and 0.00 or brassFiligree[2], isLight and 0.00 or brassFiligree[3], isLight and 0.18 or 0.74)
		paintObsidianWell(AHSellTab.sellDepRow, isLight, nil, 0.54)
	end
	if AHSellTab.sellVendorRow and AHSellTab.sellVendorRow.plate then
		AHSellTab.sellVendorRow.plate:SetFill(isLight and 0.91 or 0.045, isLight and 0.93 or 0.045, isLight and 0.96 or 0.048, isLight and 0.95 or 0.94)
		AHSellTab.sellVendorRow.plate:SetStroke(isLight and 0.00 or bronzeBrass[1], isLight and 0.00 or bronzeBrass[2], isLight and 0.00 or bronzeBrass[3], isLight and 0.18 or 0.74)
		paintObsidianWell(AHSellTab.sellVendorRow, isLight, nil, 0.54)
	end

	-- Blizzard neutral silver-iron metallic gradient/bevel headers (#2a2e36 -> #1b1e24) + #a88236 brass bottom border
	local function paintMetallicHdr(bgTex, bevelTex, sepTex)
		if bgTex then
			if isLight then
				bgTex:Hide()
			else
				applyVerticalGradient(bgTex, HDR_METAL_TOP, HDR_METAL_BOT)
				bgTex:Show()
			end
		end
		if bevelTex then
			if isLight then bevelTex:Hide() else bevelTex:Show() end
		end
		if sepTex then
			sepTex:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.18 or 0.85)
		end
	end
	paintMetallicHdr(AHSellTab.sellBagHdrBg, AHSellTab.sellBagHdrBevel, AHSellTab.sellBagHdrSep)
	paintMetallicHdr(AHSellTab.sellPricesHdrBg, AHSellTab.sellPricesHdrBevel, AHSellTab.sellPricesHdrSep)
	paintMetallicHdr(AHSellTab.sellQueueHdrBg, AHSellTab.sellQueueHdrBevel, AHSellTab.sellQueueHdrSep)
	paintMetallicHdr(AHSellTab.sellHistoryHdrBg, AHSellTab.sellHistoryHdrBevel, AHSellTab.sellHistoryHdrSep)

	if AHSellTab.sellBagHdrFs then
		AHSellTab.sellBagHdrFs:SetText((isLight and palHex("hexText", "1c1c1e") or palHex("hexGold", "f7d57c")) .. "BAGS|r")
	end
	if AHSellTab.sellBagCountFs and bagScanCache then
		AHSellTab.sellBagCountFs:SetText((isLight and palHex("hexMuted", "48484a") or palHex("hexSecondary", "d4d0c8")) .. string.format("%d Items|r", #bagScanCache))
	end
	if AHSellTab.zone1EyebrowFs then
		AHSellTab._c.setText(AHSellTab.zone1EyebrowFs, palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. "SELECTED ITEM|r")
	end

	AHSellTab.sellQtyLbl:SetText(palHex("hexSecondary", "ebebf5") .. "Quantity|r")
	AHSellTab.sellBidLbl:SetText(palHex("hexSecondary", "ebebf5") .. "Starting Bid|r")
	AHSellTab.sellRuleLbl:SetText(palHex("hexSecondary", "ebebf5") .. "Rule|r")
	local coinG = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t"
	local coinS = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t"
	local coinC = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t"
	AHSellTab.sellPriceGTag:SetText(coinG)
	AHSellTab.sellPriceSTag:SetText(coinS)
	AHSellTab.sellPriceCTag:SetText(coinC)
	AHSellTab.sellBidGTag:SetText(coinG)
	AHSellTab.sellBidSTag:SetText(coinS)
	AHSellTab.sellBidCTag:SetText(coinC)
	AHSellTab.sellDurLbl:SetText(palHex("hexSecondary", "ebebf5") .. "Duration|r")
	AHSellTab.sellUnitLbl:SetText(palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Price / Item|r")
	AHSellTab.sellTotalLbl:SetText(palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Total Price|r")
	local staticCut = AHSellTab._c.getAHCutRate(false)
	local staticCutPct = math.floor(staticCut * 100 + 0.5)
	local staticNetPct = math.max(0, 100 - staticCutPct)
	if AHSellTab.sellCutLbl then
		AHSellTab._c.setText(AHSellTab.sellCutLbl, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. string.format("AH Cut (%d%%)|r", staticCutPct))
	end
	AHSellTab._c.setText(AHSellTab.sellDepLbl, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Deposit|r")
	if AHSellTab.sellNetLbl then
		local isBelowCost = (AHSellTab.sellCostRow and AHSellTab.sellCostRow:IsShown() and AHSellTab.sellCostRow._isBelowCost == true)
		AHSellTab._c.setText(AHSellTab.sellNetLbl, (isBelowCost and palTextHex("hexDangerText", "hexDanger", "ff7074") or palHex("hexPositive", "30d158")) .. string.format("Net Payout (%d%%)|r", staticNetPct))
	end
	if AHSellTab.sellCostRow then
		AHSellTab.sellCostRow._costChromeKey = nil
		paintSellCostRowChrome(AHSellTab.sellCostRow, isLight, AHSellTab.sellCostRow._stateKind or "neutral")
	end
	if AHSellTab.sellSuggestRow then
		AHSellTab.sellSuggestRow._suggestChromeKey = nil
		AHSellTab._h.paintSellSuggestRowChrome(AHSellTab.sellSuggestRow, isLight, AHSellTab.sellSuggestRow._stateKind or "normal", AHSellTab.sellSuggestRow._hovered == true)
	end
	if AHSellTab.sellVendorRow then AHSellTab.sellVendorRow._vendPlateKey = nil end
	if AHSellTab.sellDepRow then AHSellTab.sellDepRow._depPlateKey = nil end

	for _, bx in ipairs({ AHSellTab.sellQtyBox, AHSellTab.sellPriceGBox, AHSellTab.sellPriceSBox, AHSellTab.sellPriceCBox, AHSellTab.sellBidGBox, AHSellTab.sellBidSBox, AHSellTab.sellBidCBox }) do
		if bx then
			if bx.plate then
				bx.plate:SetFill(boxFill[1], boxFill[2], boxFill[3], boxFill[4])
				bx.plate:SetStroke(boxStroke[1], boxStroke[2], boxStroke[3], boxStroke[4])
			end
			if bx.SetTextColor then bx:SetTextColor(boxInk[1], boxInk[2], boxInk[3], boxInk[4]) end
		end
	end

	local hdrCol = isLight and (pal.textMuted or { 0.35, 0.38, 0.44, 1 }) or { 0.84, 0.86, 0.90, 1 }
	for _, cHdr in ipairs({ AHSellTab.sellPricesCol1, AHSellTab.sellPricesCol2, AHSellTab.sellPricesCol3, AHSellTab.sellPricesCol4, AHSellTab.sellPricesCol5 }) do
		if cHdr then cHdr:SetTextColor(hdrCol[1], hdrCol[2], hdrCol[3], 1) end
	end
	local vDivCol = isLight and { 0.00, 0.00, 0.00 } or { 0.48, 0.50, 0.56 }
	local vDivAlpha = isLight and 0.12 or 0.10
	for _, vd in ipairs(AHSellTab.sellPricesVDivs or {}) do
		vd:SetColorTexture(vDivCol[1], vDivCol[2], vDivCol[3], vDivAlpha)
	end
	lastPricesLayoutKey = nil
end

renderBagGrid = function(forceRescan, isLight)
	if not (AHSellTab.sellBagGrid and AHSellTab.sellBagTiles) then return end
	if forceRescan then
		local of = getOrderFlow()
		bagScanCache = (of and of.ScanSellableBags and of.ScanSellableBags()) or {}
		bagLayoutCache = buildBagCategoryLayout(bagScanCache)
		bagCacheDirty = false
	end
	if forceRescan or AHSellTab._lastBagCountLight ~= isLight or AHSellTab._lastBagCountN ~= #bagScanCache then
		AHSellTab._lastBagCountLight = isLight
		AHSellTab._lastBagCountN = #bagScanCache
		AHSellTab.sellBagCountFs:SetText((isLight and palHex("hexMuted", "48484a") or palHex("hexSecondary", "d4d0c8")) .. string.format("%d Items|r", #bagScanCache))
	end

	local totalLay = #bagLayoutCache
	local visLayCount, gridH = getBagVisibleLayoutCount(bagScrollOffset)
	local maxBagOff = math.max(0, totalLay - visLayCount)
	if bagScrollOffset > maxBagOff then bagScrollOffset = maxBagOff end
	if bagScrollOffset < 0 then bagScrollOffset = 0 end
	AHSellTab.sellBagScroll:Update(bagScrollOffset, visLayCount, totalLay, isLight)

	local curY = 0
	local hdrIdx = 0
	local tileIdx = 0
	local catHdrs = AHSellTab.sellBagCatHdrs
	local tiles = AHSellTab.sellBagTiles
	local grid = AHSellTab.sellBagGrid

	local bagEmptyFs = AHSellTab.sellBagEmptyFs
	if not bagEmptyFs and grid and grid.CreateFontString then
		bagEmptyFs = grid:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bagEmptyFs:SetPoint("CENTER", grid, "CENTER", 0, 0)
		bagEmptyFs:SetWidth(206)
		bagEmptyFs:SetJustifyH("CENTER")
		if bagEmptyFs.SetWordWrap then bagEmptyFs:SetWordWrap(true) end
		applySafeFont(bagEmptyFs, 10, "regular")
		bagEmptyFs:SetText("No auctionable items in bags\n(Soulbound & quest items are hidden)")
		AHSellTab.sellBagEmptyFs = bagEmptyFs
	end
	if bagEmptyFs then
		local bPal = getPal()
		local mCol = (bPal and bPal.textMuted) or (isLight and SELL_STATIC.bagMutedL or SELL_STATIC.bagMutedD)
		if bagEmptyFs.SetTextColor then bagEmptyFs:SetTextColor(mCol[1], mCol[2], mCol[3], mCol[4] or 1) end
		if bagEmptyFs.SetShown then
			bagEmptyFs:SetShown(#bagScanCache == 0)
		elseif #bagScanCache == 0 then
			bagEmptyFs:Show()
		else
			bagEmptyFs:Hide()
		end
	end

	for lIdx = bagScrollOffset + 1, totalLay do
		local entry = bagLayoutCache[lIdx]
		if not entry or (curY + entry.h) > gridH then break end
		if entry.kind == "header" then
			hdrIdx = hdrIdx + 1
			local hf = catHdrs[hdrIdx]
			if hf then
				if hf._posY ~= curY then
					hf._posY = curY
					hf:ClearAllPoints()
					hf:SetPoint("TOPLEFT", grid, "TOPLEFT", 2, -curY)
				end
				local txt = palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. tostring(entry.label) .. "|r"
				if hf._txt ~= txt then
					hf._txt = txt
					hf:SetText(txt)
				end
				if not hf._shown then
					hf._shown = true
					hf:Show()
				end
			end
		elseif entry.kind == "row" then
			for colIdx, rec in ipairs(entry.items) do
				tileIdx = tileIdx + 1
				local tile = tiles[tileIdx]
				if tile then
					tile._bagRec = rec
					local px = (colIdx - 1) * (BAG_TILE_SZ + BAG_TILE_GAP)
					if tile._posX ~= px or tile._posY ~= curY then
						tile._posX = px
						tile._posY = curY
						tile:ClearAllPoints()
						tile:SetPoint("TOPLEFT", grid, "TOPLEFT", px, -curY)
					end
					local icon = rec.icon or resolveIconTex(rec.itemID)
					if tile._tex ~= icon then
						tile._tex = icon
						tile.tex:SetTexture(icon)
					end
					local inQ = (rec.inQueue == true)
					local q = rec.quality or 1
					if tile._inQ ~= inQ or tile._q ~= q or tile._isLight ~= isLight then
						tile._inQ = inQ
						tile._q = q
						tile._isLight = isLight
						if inQ then
							if isLight then
								tile.fillTex:SetColorTexture(0.84, 0.96, 0.88, 0.98)
								tile._br, tile._bg, tile._bb, tile._ba = 0.14, 0.62, 0.30, 0.95
							else
								tile.fillTex:SetColorTexture(0.06, 0.28, 0.16, 0.96)
								tile._br, tile._bg, tile._bb, tile._ba = 0.24, 0.95, 0.56, 0.95
							end
							tile.borderTex:SetColorTexture(tile._br, tile._bg, tile._bb, tile._hovered and 1.0 or tile._ba)
						else
							local r, g, b = getQualityRGB(q)
							tile.fillTex:SetColorTexture(isLight and 0.92 or 0.045, isLight and 0.94 or 0.045, isLight and 0.97 or 0.048, 0.95)
							tile._br, tile._bg, tile._bb, tile._ba = r, g, b, 0.72
							tile.borderTex:SetColorTexture(r, g, b, tile._hovered and 1.0 or 0.72)
						end
					end
					local cntTxt = (rec.totalCount and rec.totalCount > 1) and tostring(rec.totalCount) or ""
					if tile._cntTxt ~= cntTxt then
						tile._cntTxt = cntTxt
						tile.cntFs:SetText(cntTxt)
					end
					if not tile._shown then
						tile._shown = true
						tile:Show()
					end
				end
			end
		end
		curY = curY + entry.h
	end

	-- Delta-hide only previously visible unused headers and tiles
	for i = hdrIdx + 1, lastUsedBagHdrs do
		local hf = catHdrs[i]
		if hf then
			hf._shown = false
			hf:Hide()
		end
	end
	lastUsedBagHdrs = hdrIdx

	for i = tileIdx + 1, lastUsedBagTiles do
		local tile = tiles[i]
		if tile then
			tile._bagRec = nil
			tile._hovered = false
			tile._pressed = false
			if tile.hoverTex then tile.hoverTex:Hide() end
			if tile.pressTex then tile.pressTex:Hide() end
			setTileIconInset(tile, 3)
			tile._shown = false
			tile:Hide()
		end
	end
	lastUsedBagTiles = tileIdx
end

renderPricesList = function(of, sl, cur, isLight)
	local pListArea = AHSellTab.sellPricesListArea
	if not pListArea then return end

	local listTarget = cur or sl.lastItemInfo
	local listIsComm = false
	if cur ~= nil then
		if cur.isCommodity ~= nil then
			listIsComm = (cur.isCommodity == true)
		elseif of and of.IsSellItemCommodity then
			listIsComm = (of.IsSellItemCommodity(cur) == true)
		end
	elseif listTarget then
		listIsComm = (listTarget.isCommodity == true)
	end

	local listings, scanned = getCurrentSellListings()
	local isScanning = (sl.pendingSearch ~= nil) and true or false
	local visPRows = getVisibleRowCount(pListArea, SELL_PRICES_ROW_H, SELL_PRICES_VISIBLE_ROWS, 3)
	local maxPOff = math.max(0, #listings - visPRows)
	if pricesScrollOffset > maxPOff then pricesScrollOffset = maxPOff end
	if pricesScrollOffset < 0 then pricesScrollOffset = 0 end
	local hasPScroll = AHSellTab.sellPricesScroll:Update(pricesScrollOffset, visPRows, #listings, isLight)
	local pRightPad = hasPScroll and -9 or 0

	local rawW = (pListArea.GetWidth and pListArea:GetWidth()) or 0
	if rawW < 240 then rawW = 520 end
	local areaW = math.floor(rawW + 0.5)
	local availW = math.max(320, areaW - (hasPScroll and 9 or 0))
	local curRev = (ns.Theme and ns.Theme.GetCurrencyRevision and ns.Theme.GetCurrencyRevision()) or 0
	local curColW = (ns.Theme and ns.Theme.GetCurrencyColumnWidth and ns.Theme.GetCurrencyColumnWidth("mm_sell", false)) or 114
	local layoutKey = (listIsComm and "C:" or "I:") .. tostring(areaW) .. ":" .. (hasPScroll and "1:" or "0:") .. tostring(visPRows) .. ":" .. tostring(curRev)

	if layoutKey ~= lastPricesLayoutKey then
		lastPricesLayoutKey = layoutKey
		local pHdr = AHSellTab.sellPricesHdr
		local c1 = AHSellTab.sellPricesCol1
		local c2 = AHSellTab.sellPricesCol2
		local c3 = AHSellTab.sellPricesCol3
		local c4 = AHSellTab.sellPricesCol4
		local c5 = AHSellTab.sellPricesCol5
		local vDivs = AHSellTab.sellPricesVDivs or {}

		c5:SetText("Owned?")
		if listIsComm then
			local w5 = 64
			local x5 = availW - w5 - 4
			local w3 = 96
			local x3 = x5 - w3 - 10
			local w1 = math.min(math.max(136, curColW), math.max(114, x3 - 15))

			c1:ClearAllPoints(); c1:SetPoint("LEFT", pHdr, "LEFT", 8, 0); c1:SetWidth(w1); c1:SetText("Unit Price"); c1:Show()
			c2:Hide()
			c3:ClearAllPoints(); c3:SetPoint("LEFT", pHdr, "LEFT", x3, 0); c3:SetWidth(w3); c3:SetText("Avail"); c3:Show()
			c4:Hide()
			c5:ClearAllPoints(); c5:SetPoint("LEFT", pHdr, "LEFT", x5, 0); c5:SetWidth(w5); c5:Show()

			if vDivs[1] then
				vDivs[1]:ClearAllPoints()
				vDivs[1]:SetPoint("TOP", pListArea, "TOPLEFT", x3 - 5, 0)
				vDivs[1]:SetPoint("BOTTOM", pListArea, "BOTTOMLEFT", x3 - 5, 0)
				vDivs[1]:Show()
			end
			if vDivs[2] then
				vDivs[2]:ClearAllPoints()
				vDivs[2]:SetPoint("TOP", pListArea, "TOPLEFT", x5 - 5, 0)
				vDivs[2]:SetPoint("BOTTOM", pListArea, "BOTTOMLEFT", x5 - 5, 0)
				vDivs[2]:Show()
			end
			if vDivs[3] then vDivs[3]:Hide() end
			if vDivs[4] then vDivs[4]:Hide() end

			for i = 1, SELL_PRICES_VISIBLE_ROWS do
				local pr = AHSellTab.sellPricesRows[i]
				pr:ClearAllPoints()
				pr:SetPoint("TOPLEFT", pListArea, "TOPLEFT", 0, -((i - 1) * SELL_PRICES_ROW_H))
				pr:SetPoint("TOPRIGHT", pListArea, "TOPRIGHT", pRightPad, -((i - 1) * SELL_PRICES_ROW_H))
				pr.c1:ClearAllPoints(); pr.c1:SetPoint("LEFT", pr, "LEFT", 8, 0); pr.c1:SetWidth(w1)
				pr.c2:Hide()
				pr.c3:ClearAllPoints(); pr.c3:SetPoint("LEFT", pr, "LEFT", x3, 0); pr.c3:SetWidth(w3)
				pr.c4:Hide()
				pr.c5:ClearAllPoints(); pr.c5:SetPoint("LEFT", pr, "LEFT", x5, 0); pr.c5:SetWidth(w5)
			end
		else
			local tight = (availW - 190) < (curColW * 2 + 20)
			local gap = tight and 6 or 10
			local w5 = tight and 52 or 62
			local x5 = availW - w5 - 4
			local w4 = tight and 34 or 44
			local x4 = x5 - w4 - gap
			local w3 = tight and 38 or 48
			local x3 = x4 - w3 - gap
			local rem = math.max(150, x3 - (6 + gap))
			local w1 = math.floor(rem * 0.52)
			if w1 < curColW and (rem - curColW - gap) >= 72 then
				w1 = curColW
			end
			local x2 = 6 + w1 + gap
			local w2 = math.max(60, x3 - x2 - gap)

			c1:ClearAllPoints(); c1:SetPoint("LEFT", pHdr, "LEFT", 6, 0); c1:SetWidth(w1); c1:SetText("Buyout Price"); c1:Show()
			c2:ClearAllPoints(); c2:SetPoint("LEFT", pHdr, "LEFT", x2, 0); c2:SetWidth(w2); c2:SetText("Bid Price"); c2:Show()
			c3:ClearAllPoints(); c3:SetPoint("LEFT", pHdr, "LEFT", x3, 0); c3:SetWidth(w3); c3:SetText("Avail"); c3:Show()
			c4:ClearAllPoints(); c4:SetPoint("LEFT", pHdr, "LEFT", x4, 0); c4:SetWidth(w4); c4:SetText("iLvl"); c4:Show()
			c5:ClearAllPoints(); c5:SetPoint("LEFT", pHdr, "LEFT", x5, 0); c5:SetWidth(w5); c5:Show()

			local divXs = { x2 - 5, x3 - 5, x4 - 5, x5 - 5 }
			for dIdx = 1, 4 do
				local vd = vDivs[dIdx]
				if vd then
					vd:ClearAllPoints()
					vd:SetPoint("TOP", pListArea, "TOPLEFT", divXs[dIdx], 0)
					vd:SetPoint("BOTTOM", pListArea, "BOTTOMLEFT", divXs[dIdx], 0)
					vd:Show()
				end
			end

			for i = 1, SELL_PRICES_VISIBLE_ROWS do
				local pr = AHSellTab.sellPricesRows[i]
				pr:ClearAllPoints()
				pr:SetPoint("TOPLEFT", pListArea, "TOPLEFT", 0, -((i - 1) * SELL_PRICES_ROW_H))
				pr:SetPoint("TOPRIGHT", pListArea, "TOPRIGHT", pRightPad, -((i - 1) * SELL_PRICES_ROW_H))
				pr.c1:ClearAllPoints(); pr.c1:SetPoint("LEFT", pr, "LEFT", 6, 0); pr.c1:SetWidth(w1)
				pr.c2:ClearAllPoints(); pr.c2:SetPoint("LEFT", pr, "LEFT", x2, 0); pr.c2:SetWidth(w2); pr.c2:Show()
				pr.c3:ClearAllPoints(); pr.c3:SetPoint("LEFT", pr, "LEFT", x3, 0); pr.c3:SetWidth(w3)
				pr.c4:ClearAllPoints(); pr.c4:SetPoint("LEFT", pr, "LEFT", x4, 0); pr.c4:SetWidth(w4); pr.c4:Show()
				pr.c5:ClearAllPoints(); pr.c5:SetPoint("LEFT", pr, "LEFT", x5, 0); pr.c5:SetWidth(w5)
			end
		end
	end

	local C = AHSellTab._c
	if isScanning and #listings == 0 then
		C.setText(AHSellTab.sellPricesEmptyFs, palHex("hexInfo", "56d4e8") .. "Scanning live AH...|r")
		C.setShown(AHSellTab.sellPricesEmptyFs, true)
	elseif #listings == 0 then
		local emptyMsg = (scanned or listTarget) and "No active AH listings" or "Select an item to view Current Prices"
		C.setText(AHSellTab.sellPricesEmptyFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. emptyMsg .. "|r")
		C.setShown(AHSellTab.sellPricesEmptyFs, true)
	else
		C.setShown(AHSellTab.sellPricesEmptyFs, false)
	end

	local mutedDash = palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "-|r"
	local posHex = palHex("hexPositive", "30d158")
	local txtHex = palHex("hexText", "ffffff")
	local fmtLarge = _G.FormatLargeNumber
	local skinKey = C.getSkinKey()

	-- Memoize totalDepthQty and cumulative prefix depths per listings table ref for O(1) scrolls/repaints
	local dm = AHSellTab._depthMemo
	if not dm then
		dm = { cum = {} }
		AHSellTab._depthMemo = dm
	end
	local nList = #listings
	local fRec = listings[1]
	local lRec = listings[nList]
	local fQ = fRec and tonumber(fRec.quantity) or 0
	local lQ = lRec and tonumber(lRec.quantity) or 0
	local fP = fRec and tonumber(fRec.price) or 0
	local lP = lRec and tonumber(lRec.price) or 0
	if dm.ref ~= listings or dm.len ~= nList or dm.fQ ~= fQ or dm.lQ ~= lQ or dm.fP ~= fP or dm.lP ~= lP then
		dm.ref = listings
		dm.len = nList
		dm.fQ = fQ
		dm.lQ = lQ
		dm.fP = fP
		dm.lP = lP
		local cum = dm.cum
		local oldCumN = #cum
		local run = 0
		for li = 1, nList do
			local qn = tonumber(listings[li] and listings[li].quantity) or 1
			if qn < 1 then qn = 1 end
			run = run + qn
			cum[li] = run
		end
		for li = nList + 1, oldCumN do
			cum[li] = nil
		end
		dm.total = run
	end
	local totalDepthQty = dm.total or 0
	local cumBeforeScroll = (pricesScrollOffset > 0 and nList > 0) and (dm.cum[math.min(pricesScrollOffset, nList)] or 0) or 0
	local runningDepthQty = cumBeforeScroll
	local pal = (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or SELL_STATIC.emptyTbl
	local depthBaseCol = isLight and (pal.accentGold or pal.gold or pal.accentBlue or SELL_STATIC.depthLightBaseFb) or DEPTH_DARK_BASE
	local depthOwnCol = isLight and (pal.accentGreen or SELL_STATIC.depthLightOwnFb) or DEPTH_DARK_OWN

	local selPrice = (cur and cur.customPrice ~= nil) and cur.selectedListingPrice or nil
	local selBidOnly = (cur and cur.customPrice ~= nil and cur.selectedListingIsBidOnly == true)
	local ownAltSet = (ns.AHChrome and type(ns.AHChrome.BuildOwnAltSet) == "function") and ns.AHChrome.BuildOwnAltSet() or nil
	local isOwnAltFn = (ns.AHChrome and type(ns.AHChrome.IsOwnAltOwner) == "function") and ns.AHChrome.IsOwnAltOwner or nil
	local findEstAltFn = (ns.AHChrome and type(ns.AHChrome.FindEstimatedAltLot) == "function") and ns.AHChrome.FindEstimatedAltLot or nil
	local curItemID = cur and tonumber(cur.itemID) or 0
	local nowSecAlt = (time and time()) or 0
	local warnHex = palHex("hexWarning", "ff9230")
	for i = 1, SELL_PRICES_VISIBLE_ROWS do
		local pr = AHSellTab.sellPricesRows[i]
		local rowIdx = pricesScrollOffset + i
		local rec = (i <= visPRows) and listings[rowIdx] or nil
		if rec then
			pr._listing = rec
			pr._rowIdx = rowIdx
			pr._curItem = cur
			pr._totalDepthQty = totalDepthQty
			local recHasBuyout = (rec.price ~= nil and rec.price > 0)
			local recIsBidOnly = (not recHasBuyout) and (rec.bidPrice ~= nil and rec.bidPrice > 0)
			local recPrice = recHasBuyout and rec.price or rec.bidPrice
			local isSelected = (selPrice ~= nil and recPrice ~= nil and recPrice == selPrice and recIsBidOnly == selBidOnly)
			pr._isSelected = isSelected
			local qtyNum = tonumber(rec.quantity) or 1
			local depthQty = math.max(1, qtyNum)
			runningDepthQty = runningDepthQty + depthQty
			local isOwn = (rec.containsOwnerItem == true)
			local ownCnt = tonumber(rec.numOwnerItems) or 0
			local ownAltName = nil
			if not isOwn then
				if rec.ownAltName and rec.ownAltName ~= "" then
					ownAltName = rec.ownAltName
				elseif rec.containsAccountItem == true then
					ownAltName = "Alt"
				elseif isOwnAltFn or findEstAltFn then
					local owners = type(rec.owners) == "table" and rec.owners or nil
					local numListed = owners and #owners or 0
					local totalOwners = tonumber(rec.totalNumberOfOwners) or 0
					if owners and numListed > 0 and isOwnAltFn then
						for oi = 1, numListed do
							local hit = isOwnAltFn(owners[oi], ownAltSet)
							if hit then ownAltName = hit; break end
						end
					end
					if not ownAltName and curItemID > 0 and not (totalOwners > 0 and numListed >= totalOwners) and findEstAltFn then
						ownAltName = findEstAltFn(curItemID, tonumber(rec.price) or 0, qtyNum, ownAltSet, nowSecAlt)
					end
				end
			end
			local isBaitRow = false
			if cur and (not isOwn) and (not ownAltName) and recHasBuyout and (cur.shieldSkippedTiers or 0) > 0 then
				local shSt = cur.shieldState
				if shSt == "lowball_wick" and (cur.shieldAnchorRowIdx or 0) > 0 then
					isBaitRow = (rowIdx < cur.shieldAnchorRowIdx)
				elseif shSt == "lowball_wick_solo" then
					isBaitRow = true
				elseif shSt == "sandwich_clamped" then
					local rawSpk = tonumber(cur.shieldRawSpikePrice) or 0
					isBaitRow = (rawSpk > 0 and rec.price < rawSpk)
				end
			end
			local dirty = pr._pInit ~= true
				or pr._pPrice ~= rec.price
				or pr._pBid ~= rec.bidPrice
				or pr._pQty ~= qtyNum
				or pr._pIlvl ~= rec.itemLevel
				or pr._pOwn ~= isOwn
				or pr._pOwnCnt ~= ownCnt
				or pr._pAlt ~= ownAltName
				or pr._pBait ~= isBaitRow
				or pr._pSel ~= isSelected
				or pr._pRunD ~= runningDepthQty
				or pr._pTotD ~= totalDepthQty
				or pr._pAvailW ~= availW
				or pr._pComm ~= listIsComm
				or pr._pLight ~= isLight
				or pr._pSkin ~= skinKey
				or pr._pCurRev ~= curRev
			if dirty then
				pr._pInit = true
				pr._pPrice = rec.price
				pr._pBid = rec.bidPrice
				pr._pQty = qtyNum
				pr._pIlvl = rec.itemLevel
				pr._pOwn = isOwn
				pr._pOwnCnt = ownCnt
				pr._pAlt = ownAltName
				pr._pBait = isBaitRow
				pr._pSel = isSelected
				pr._pRunD = runningDepthQty
				pr._pTotD = totalDepthQty
				pr._pAvailW = availW
				pr._pComm = listIsComm
				pr._pLight = isLight
				pr._pSkin = skinKey
				pr._pCurRev = curRev
				pr._lastRenderVer = (pr._lastRenderVer or 0) + 1

				local bgMode = isOwn and 1 or (isSelected and 2 or (isBaitRow and 5 or (((i % 2) == 0) and 3 or 4)))
				if pr._bgMode ~= bgMode or pr._bgLight ~= isLight then
					pr._bgMode = bgMode
					pr._bgLight = isLight
					if bgMode == 1 then
						pr.bg:SetColorTexture(isLight and 0.00 or 0.06, isLight and 0.48 or 0.24, isLight and 0.18 or 0.14, isLight and 0.12 or 0.55)
					elseif bgMode == 2 then
						pr.bg:SetColorTexture(isLight and 0.82 or 0.85, isLight and 0.62 or 0.68, isLight and 0.14 or 0.22, isLight and 0.18 or 0.20)
					elseif bgMode == 5 then
						pr.bg:SetColorTexture(isLight and 0.88 or 0.96, isLight and 0.54 or 0.64, isLight and 0.08 or 0.18, isLight and 0.16 or 0.14)
					elseif bgMode == 3 then
						pr.bg:SetColorTexture(isLight and 0.00 or 1.00, isLight and 0.00 or 1.00, isLight and 0.00 or 1.00, isLight and 0.03 or 0.04)
					else
						pr.bg:SetColorTexture(0, 0, 0, 0)
					end
				end
				if pr.selBar then
					if isSelected then
						if pr._selBarLight ~= isLight then
							pr._selBarLight = isLight
							pr.selBar:SetColorTexture(isLight and 0.78 or 0.96, isLight and 0.54 or 0.78, isLight and 0.08 or 0.30, 0.95)
						end
						C.setShown(pr.selBar, true)
					else
						C.setShown(pr.selBar, false)
					end
				end

				if pr.depthBar then
					if listIsComm then
						local frac = (totalDepthQty > 0) and math.max(0.03, math.min(1.0, runningDepthQty / totalDepthQty)) or 0
						local barW = math.max(4, math.floor(math.max(40, availW - 2) * frac + 0.5))
						if pr._lastDepthBarW ~= barW then
							pr._lastDepthBarW = barW
							pr.depthBar:SetWidth(barW)
						end
						if pr._dcOwn ~= isOwn or pr._dcLight ~= isLight or pr._dcSkin ~= skinKey then
							pr._dcOwn = isOwn
							pr._dcLight = isLight
							pr._dcSkin = skinKey
							local dc = isOwn and depthOwnCol or depthBaseCol
							pr.depthBar:SetColorTexture(dc[1], dc[2], dc[3], 0.12)
						end
						C.setShown(pr.depthBar, true)
						pr._depthAlpha = 0.12
						pr._depthFrac = frac
					else
						C.setShown(pr.depthBar, false)
						pr._depthFrac = nil
					end
				end

				C.setText(pr.c1, (rec.price and rec.price > 0) and formatSellCoinMoney(rec.price) or mutedDash)
				local qTxt = fmtLarge and fmtLarge(qtyNum) or tostring(qtyNum)
				C.setText(pr.c3, txtHex .. qTxt .. "|r")

				if not listIsComm then
					C.setText(pr.c2, (rec.bidPrice and rec.bidPrice > 0) and formatSellCoinMoney(rec.bidPrice) or mutedDash)
					local ilvlTxt = (rec.itemLevel and rec.itemLevel > 0) and tostring(rec.itemLevel) or "-"
					C.setText(pr.c4, txtHex .. ilvlTxt .. "|r")
				end

				if isOwn then
					if ownCnt > 1 and ownCnt < qtyNum then
						C.setText(pr.c5, posHex .. string.format("Yes (%d)|r", ownCnt))
					else
						C.setText(pr.c5, posHex .. "Yes|r")
					end
				elseif ownAltName then
					C.setText(pr.c5, warnHex .. "Alt|r")
				elseif isBaitRow then
					C.setText(pr.c5, SELL_STATIC.badgeCff("BAIT_1", isLight, warnHex) .. "Bait|r")
				else
					C.setText(pr.c5, mutedDash)
				end
			end
			C.setShown(pr, true)
		else
			pr._listing = nil
			pr._curItem = nil
			pr._pBait = false
			pr._isSelected = false
			pr._depthFrac = nil
			pr._pInit = nil
			if pr.depthBar then C.setShown(pr.depthBar, false) end
			if pr.selBar then C.setShown(pr.selBar, false) end
			if pr.hoverTex then C.setShown(pr.hoverTex, false) end
			C.setShown(pr, false)
		end
	end
end

renderQueueList = function(of, sl, items, isLight)
	local qListArea = AHSellTab.sellQueueListArea
	if not qListArea then return end
	local C = AHSellTab._c
	local skinKey = C.getSkinKey()
	local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)

	local goldBorder = isLight and SELL_STATIC.goldBorderL or SELL_STATIC.goldBorderQD
	local btnInactFill = isLight and SELL_STATIC.btnInactFillL or SELL_STATIC.btnInactFillD
	local btnInactText = isLight and SELL_STATIC.btnInactTextL or SELL_STATIC.btnInactTextD

	local remTot = 0
	for _, it in ipairs(items) do remTot = remTot + (tonumber(it.remaining) or 0) end
	local qPal = getPal()
	local qTxtCol = (qPal and qPal.text) or (isLight and SELL_STATIC.txtL or SELL_STATIC.txtD)
	local qSecCol = (qPal and qPal.textSecondary) or (isLight and SELL_STATIC.secL or SELL_STATIC.secD)
	if AHSellTab.sellQueueHdrFs._mmLastThemeSig ~= themeSig then
		AHSellTab.sellQueueHdrFs._mmLastThemeSig = themeSig
		if AHSellTab.sellQueueHdrFs.SetTextColor then
			AHSellTab.sellQueueHdrFs:SetTextColor(qTxtCol[1], qTxtCol[2], qTxtCol[3], 1)
		end
	end
	C.setText(AHSellTab.sellQueueHdrFs, string.format("Sell Queue: %d items (%d remaining)", #items, remTot))
	C.syncBtn(AHSellTab.sellQueueClearBtn, #items > 0, "qc:" .. themeSig, btnInactFill, goldBorder, btnInactText)

	local visQRows = getVisibleRowCount(qListArea, SELL_QUEUE_ROW_H, SELL_QUEUE_VISIBLE_ROWS, 3)
	local maxQOff = math.max(0, #items - visQRows)
	if queueScrollOffset > maxQOff then queueScrollOffset = maxQOff end
	if queueScrollOffset < 0 then queueScrollOffset = 0 end
	local hasQScroll = AHSellTab.sellQueueScroll:Update(queueScrollOffset, visQRows, #items, isLight)
	local qRightPad = hasQScroll and -9 or 0
	local qCurRev = (ns.Theme and ns.Theme.GetCurrencyRevision and ns.Theme.GetCurrencyRevision()) or 0
	local qPriceW = math.max(116, math.min(168, (ns.Theme and ns.Theme.GetCurrencyColumnWidth and ns.Theme.GetCurrencyColumnWidth("mm_sell", false)) or 116))

	local qLayoutKey = (hasQScroll and "1:" or "0:") .. tostring(visQRows) .. ":" .. tostring(qCurRev)
	if qLayoutKey ~= lastQueueLayoutKey then
		lastQueueLayoutKey = qLayoutKey
		for i = 1, SELL_QUEUE_VISIBLE_ROWS do
			local qr = AHSellTab.sellQueueRows[i]
			qr:ClearAllPoints()
			qr:SetPoint("TOPLEFT", qListArea, "TOPLEFT", 0, -((i - 1) * SELL_QUEUE_ROW_H))
			qr:SetPoint("TOPRIGHT", qListArea, "TOPRIGHT", qRightPad, -((i - 1) * SELL_QUEUE_ROW_H))
			if qr.priceFs and qr.priceFs.SetWidth then
				qr.priceFs:SetWidth(qPriceW)
			end
		end
	end

	C.setShown(AHSellTab.sellQueueEmptyFs, #items == 0)
	local qStripeC = isLight and 0 or 1
	for i = 1, SELL_QUEUE_VISIBLE_ROWS do
		local qr = AHSellTab.sellQueueRows[i]
		local realIdx = queueScrollOffset + i
		local it = (i <= visQRows) and items[realIdx] or nil
		if it then
			qr._itemIndex = realIdx
			local isSel = (realIdx == (sl.activeIndex or 1))
			local up = (of and of.ComputeSellUnitPrice) and of.ComputeSellUnitPrice(it) or 0
			local soldQ = tonumber(it.soldQty) or 0
			local totQ = tonumber(it.totalQty) or 0
			local dirty = qr._qInit ~= true
				or qr._qId ~= it.itemID
				or qr._qSpell ~= it.spellID
				or qr._qName ~= it.name
				or qr._qQual ~= it.quality
				or qr._qSold ~= soldQ
				or qr._qTot ~= totQ
				or qr._qUp ~= up
				or qr._qSel ~= isSel
				or qr._qLight ~= isLight
				or qr._qSkin ~= skinKey
				or qr._qCurRev ~= qCurRev
			if dirty then
				qr._qInit = true
				qr._qId = it.itemID
				qr._qSpell = it.spellID
				qr._qName = it.name
				qr._qQual = it.quality
				qr._qSold = soldQ
				qr._qTot = totQ
				qr._qUp = up
				qr._qSel = isSel
				qr._qLight = isLight
				qr._qSkin = skinKey
				qr._qCurRev = qCurRev
				local bgMode = isSel and 1 or (((i % 2) == 0) and 2 or 3)
				if qr._bgMode ~= bgMode or qr._bgLight ~= isLight then
					qr._bgMode = bgMode
					qr._bgLight = isLight
					if bgMode == 1 then
						qr.bg:SetColorTexture(isLight and 0.00 or 0.08, isLight and 0.45 or 0.28, isLight and 0.22 or 0.18, isLight and 0.14 or 0.65)
					elseif bgMode == 2 then
						qr.bg:SetColorTexture(qStripeC, qStripeC, qStripeC, isLight and 0.04 or 0.03)
					else
						qr.bg:SetColorTexture(0, 0, 0, 0)
					end
				end
				local iconTex = resolveIconTex(it.itemID, it.spellID)
				if qr._lastIcon ~= iconTex then
					qr._lastIcon = iconTex
					qr.icon:SetTexture(iconTex)
				end
				local r, g, b = getQualityRGB(it.quality)
				local hex = string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
				C.setText(qr.nameFs, hex .. tostring(it.name or "Item") .. "|r")
				if qr.qtyFs._mmThemeSig ~= themeSig then
					qr.qtyFs._mmThemeSig = themeSig
					if qr.qtyFs.SetTextColor then qr.qtyFs:SetTextColor(qSecCol[1], qSecCol[2], qSecCol[3], 1) end
				end
				C.setText(qr.qtyFs, string.format("%d/%d", soldQ, totQ))
				C.setText(qr.priceFs, up > 0 and formatSellCoinMoney(up) or (palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "-|r"))
				C.paintBtn(qr.removeBtn, "rm:" .. themeSig, SELL_STATIC.removeBtnFill, goldBorder, SELL_STATIC.removeBtnText)
			end
			C.setShown(qr, true)
		else
			qr._itemIndex = nil
			qr._qInit = nil
			if qr.hoverTex then C.setShown(qr.hoverTex, false) end
			C.setShown(qr, false)
		end
	end
end

renderHistoryList = function(reuseCache, of, sl, cur, isLight)
	local hListArea = AHSellTab.sellHistoryListArea
	if not hListArea then return end
	local C = AHSellTab._c
	local skinKey = C.getSkinKey()
	local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)

	local target = cur or sl.lastItemInfo
	local targetID = target and tonumber(target.itemID) or 0
	local epoch = (ns.GetPriceDataRevision and tonumber(ns.GetPriceDataRevision())) or tonumber(ns.priceCacheEpoch) or 0
	local econ = (type(ns.DetectActiveEconomy) == "function" and ns.DetectActiveEconomy()) or ""
	local hKey = tostring(targetID) .. ":" .. tostring(epoch) .. ":" .. tostring(econ)

	local rows, t7, t24
	if reuseCache and historyCacheKey == hKey then
		rows, t7, t24 = historyCacheRows, historyCacheT7, historyCacheT24
	else
		rows, t7, t24 = getHistoryRowsData(target)
		historyCacheKey = hKey
		historyCacheRows = rows
		historyCacheT7 = t7
		historyCacheT24 = t24
		if AHSellTab._lastHistoryItemID ~= targetID then
			AHSellTab._lastHistoryItemID = targetID
			historyScrollOffset = 0
		end
	end

	local nameTxt = target and tostring(target.name or "Selected Item") or "Selected Item"
	local t7Cur = (type(t7) == "table") and finiteNum(t7.currentPrice) or nil
	local t24Cur = (type(t24) == "table") and finiteNum(t24.currentPrice) or nil
	local curTxt = (t7Cur and t7Cur > 0) and formatSellCoinMoney(t7Cur)
		or ((t24Cur and t24Cur > 0) and formatSellCoinMoney(t24Cur) or "N/A")
	local trendStr = "Trend: insufficient"
	local displayedTrendPct = nil
	local t7Trend = (type(t7) == "table") and finiteNum(t7.trendPct) or nil
	local t24Trend = (type(t24) == "table") and finiteNum(t24.trendPct) or nil
	if t7Trend ~= nil then
		displayedTrendPct = t7Trend
		local arrow = (t7Trend > 0 and "+") or ""
		trendStr = string.format("7d Trend: %s%.1f%% (%s)", arrow, t7Trend, tostring(t7.direction or ""))
	elseif t24Trend ~= nil then
		displayedTrendPct = t24Trend
		local arrow = (t24Trend > 0 and "+") or ""
		trendStr = string.format("24h Trend: %s%.1f%%", arrow, t24Trend)
	elseif #rows >= 2 then
		local oldestP = finiteNum(rows[#rows] and rows[#rows].price)
		local newestP = finiteNum(rows[1] and rows[1].price)
		if oldestP and oldestP > 0 and newestP and newestP > 0 then
			local pct = ((newestP - oldestP) / oldestP) * 100
			displayedTrendPct = pct
			local arrow = (pct > 0 and "+") or ""
			local spanTag = (rows[1] and rows[1].dayNum ~= nil) and string.format("%d/7d", math.min(7, #rows)) or string.format("%d pts", #rows)
			trendStr = string.format("Trend (%s): %s%.1f%%", spanTag, arrow, pct)
		end
	end
	local hPal = getPal()
	local hTxtCol = (hPal and hPal.text) or (isLight and SELL_STATIC.txtL or SELL_STATIC.txtD)
	local hSecCol = (hPal and hPal.textSecondary) or (isLight and SELL_STATIC.secL or SELL_STATIC.secD)
	if AHSellTab.sellHistorySummaryFs._mmThemeSig ~= themeSig then
		AHSellTab.sellHistorySummaryFs._mmThemeSig = themeSig
		if AHSellTab.sellHistorySummaryFs.SetTextColor then
			AHSellTab.sellHistorySummaryFs:SetTextColor(hTxtCol[1], hTxtCol[2], hTxtCol[3], 1)
		end
	end
	C.setText(AHSellTab.sellHistorySummaryFs, string.format("%s  |  Current: %s  |  %s", nameTxt, curTxt, trendStr))

	-- Paint compact mini trend sparkline header from chronological price points (pooled, zero allocations)
	local hSpark = AHSellTab.sellHistorySparkline
	if hSpark and hSpark.bars then
		local sparkW = (hSpark.GetWidth and hSpark:GetWidth()) or 112
		if sparkW <= 0 then sparkW = 112 end
		local sparkSig = hKey .. ":" .. tostring(math.floor(sparkW + 0.5)) .. ":" .. themeSig .. ":" .. tostring(displayedTrendPct or "nil")
		if hSpark._lastSparkSig ~= sparkSig then
			hSpark._lastSparkSig = sparkSig
			local pts = SELL_STATIC.sparkPts
			local meta = SELL_STATIC.sparkMeta
			local ptCount = 0
			local maxBars = #hSpark.bars
			local startIdx = math.min(#rows, maxBars)
			for ri = startIdx, 1, -1 do
				local rObj = rows[ri]
				local pVal = finiteNum(rObj and rObj.price) or 0
				if pVal > 0 then
					ptCount = ptCount + 1
					pts[ptCount] = pVal
					local m = meta[ptCount]
					if not m then
						m = {}
						meta[ptCount] = m
					end
					m.label = tostring((rObj and rObj.when) or ("#" .. tostring(ptCount)))
					m.price = pVal
					m.qty = (rObj and tonumber(rObj.qty)) or 0
					m.day = (rObj and finiteNum(rObj.dayNum)) or nil
					m.cx = nil
				end
			end
			hSpark._pointCount = ptCount
			if ptCount >= 2 then
				local minP, maxP = pts[1], pts[1]
				for pi = 2, ptCount do
					if pts[pi] < minP then minP = pts[pi] end
					if pts[pi] > maxP then maxP = pts[pi] end
				end
				local span = maxP - minP
				local effSpan = math.max(span, maxP * 0.02)
				local midP = (minP + maxP) * 0.5
				local pal = (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or SELL_STATIC.emptyTbl
				local upCol = isLight and SELL_STATIC.sparkUpL or (pal.accentGreen or SELL_STATIC.sparkUpFb)
				local dnCol = isLight and SELL_STATIC.sparkDnL or (pal.accentRed or SELL_STATIC.sparkDnFb)
				local flCol = isLight and SELL_STATIC.sparkFlL or (pal.accentBlue or pal.gold or SELL_STATIC.sparkFlFb)
				local trendSign = (displayedTrendPct ~= nil) and displayedTrendPct or (pts[ptCount] - pts[1])
				local col = (trendSign > 0 and upCol) or (trendSign < 0 and dnCol) or flCol
				hSpark._trendDir = (trendSign > 0 and "up") or (trendSign < 0 and "down") or "flat"
				hSpark._minP = minP
				hSpark._maxP = maxP
				hSpark._pointMeta = meta
				hSpark._tipTitle = (meta[1] and meta[1].day ~= nil) and "7d Price History" or "24h Price History"
				hSpark._tipSummary = trendStr
				if hSpark.baseline then
					hSpark.baseline:SetColorTexture(isLight and 0 or 1, isLight and 0 or 1, isLight and 0 or 1, isLight and 0.24 or 0.22)
				end
				local useDaySlots = false
				local minSlotDay = nil
				if ptCount <= 7 then
					local maxDay = nil
					local allDays = true
					for pi = 1, ptCount do
						local d = meta[pi].day
						if d == nil then
							allDays = false
							break
						end
						if maxDay == nil or d > maxDay then maxDay = d end
					end
					if allDays and maxDay ~= nil then
						local anchorDay = (type(t7) == "table" and finiteNum(t7.curDay)) and math.floor(t7.curDay) or maxDay
						if anchorDay < maxDay then anchorDay = maxDay end
						minSlotDay = anchorDay - 6
						local okSpan = true
						for pi = 1, ptCount do
							local d = meta[pi].day
							if d < minSlotDay or d > anchorDay or (pi > 1 and d <= meta[pi - 1].day) then
								okSpan = false
								break
							end
						end
						useDaySlots = okSpan
					end
				end
				local gap = 2
				local count = ptCount
				local slotCount = useDaySlots and 7 or count
				local barW = math.min(10, math.max(3, math.floor((sparkW - gap * (slotCount - 1)) / slotCount)))
				local totalW = barW * slotCount + gap * (slotCount - 1)
				local startX = math.max(0, sparkW - totalW)
				for bi = 1, maxBars do
					local bar = hSpark.bars[bi]
					if bi <= count then
						local norm = (effSpan > 0) and math.max(0, math.min(1, 0.5 + (pts[bi] - midP) / effSpan)) or 0.5
						local bh = math.max(3, math.floor(3 + norm * 13 + 0.5))
						local slotIdx = useDaySlots and (meta[bi].day - minSlotDay) or (bi - 1)
						local bx = startX + slotIdx * (barW + gap)
						meta[bi].cx = bx + barW * 0.5
						local bAlpha = (bi == count) and (isLight and 1.0 or 0.95) or (isLight and 0.85 or 0.70)
						bar:ClearAllPoints()
						bar:SetPoint("BOTTOMLEFT", hSpark, "BOTTOMLEFT", bx, 2)
						bar:SetSize(barW, bh)
						bar:SetColorTexture(col[1], col[2], col[3], bAlpha)
						C.setShown(bar, true)
					else
						C.setShown(bar, false)
					end
				end
				C.setShown(hSpark, true)
			else
				hSpark._trendDir = nil
				hSpark._minP = nil
				hSpark._maxP = nil
				hSpark._tipSummary = nil
				for bi = 1, maxBars do
					C.setShown(hSpark.bars[bi], false)
				end
				C.setShown(hSpark, false)
			end
		end
	end

	local visHRows = getVisibleRowCount(hListArea, SELL_HISTORY_ROW_H, SELL_HISTORY_VISIBLE_ROWS, 3)
	local maxHOff = math.max(0, #rows - visHRows)
	if historyScrollOffset > maxHOff then historyScrollOffset = maxHOff end
	if historyScrollOffset < 0 then historyScrollOffset = 0 end
	local hasHScroll = AHSellTab.sellHistoryScroll:Update(historyScrollOffset, visHRows, #rows, isLight)
	local hRightPad = hasHScroll and -9 or 0
	local hRawW = (hListArea.GetWidth and hListArea:GetWidth()) or 0
	if hRawW < 240 then hRawW = 496 end
	local hAreaW = math.floor(hRawW + 0.5)
	local hAvailW = math.max(320, hAreaW - (hasHScroll and 9 or 0))
	local hCurRev = (ns.Theme and ns.Theme.GetCurrencyRevision and ns.Theme.GetCurrencyRevision()) or 0
	local hCurW = math.max(114, math.min(164, (ns.Theme and ns.Theme.GetCurrencyColumnWidth and ns.Theme.GetCurrencyColumnWidth("mm_sell", false)) or 120))

	-- Lazily create 20px Price History column header strip (outside buildUI for zero extra upvalues)
	local hColHdr = AHSellTab.histColHeader
	if not hColHdr and AHSellTab.sellHistoryView then
		local histView = AHSellTab.sellHistoryView
		hColHdr = CreateFrame("Frame", nil, histView)
		hColHdr:SetPoint("TOPLEFT", histView, "TOPLEFT", 10, -27)
		hColHdr:SetPoint("TOPRIGHT", histView, "TOPRIGHT", -10, -27)
		hColHdr:SetHeight(20)
		local sep = hColHdr:CreateTexture(nil, "ARTWORK", nil, 1)
		sep:SetPoint("BOTTOMLEFT", hColHdr, "BOTTOMLEFT", 0, 0)
		sep:SetPoint("BOTTOMRIGHT", hColHdr, "BOTTOMRIGHT", 0, 0)
		sep:SetHeight(1)
		hColHdr.sep = sep
		local function mkHdr(text, align)
			local fs = hColHdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetJustifyH(align or "LEFT")
			fs:SetWordWrap(false)
			applySafeFont(fs, 9.5, "semibold")
			fs:SetText(text)
			return fs
		end
		hColHdr.c1 = mkHdr("When", "LEFT")
		hColHdr.c2 = mkHdr("Unit Price", "RIGHT")
		hColHdr.c3 = mkHdr("Seen Qty", "RIGHT")
		hColHdr.c4 = mkHdr("Sales/Day", "RIGHT")
		hColHdr.c5 = mkHdr("Source", "RIGHT")
		AHSellTab.histColHeader = hColHdr
	end
	if hColHdr and hColHdr._mmThemeSig ~= themeSig then
		hColHdr._mmThemeSig = themeSig
		local hdrInk = isLight and ((hPal and hPal.textMuted) or SELL_STATIC.hdrInkLFb) or SELL_STATIC.hdrInkD
		local r, g, b = hdrInk[1], hdrInk[2], hdrInk[3]
		if hColHdr.c1 and hColHdr.c1.SetTextColor then hColHdr.c1:SetTextColor(r, g, b, 1) end
		if hColHdr.c2 and hColHdr.c2.SetTextColor then hColHdr.c2:SetTextColor(r, g, b, 1) end
		if hColHdr.c3 and hColHdr.c3.SetTextColor then hColHdr.c3:SetTextColor(r, g, b, 1) end
		if hColHdr.c4 and hColHdr.c4.SetTextColor then hColHdr.c4:SetTextColor(r, g, b, 1) end
		if hColHdr.c5 and hColHdr.c5.SetTextColor then hColHdr.c5:SetTextColor(r, g, b, 1) end
		if hColHdr.sep and hColHdr.sep.SetColorTexture then
			hColHdr.sep:SetColorTexture(isLight and 0 or 1, isLight and 0 or 1, isLight and 0 or 1, isLight and 0.12 or 0.10)
		end
	end

	local hLayoutKey = tostring(hAreaW) .. ":" .. (hasHScroll and "1:" or "0:") .. tostring(visHRows) .. ":" .. tostring(hCurRev)
	if hLayoutKey ~= lastHistoryLayoutKey then
		lastHistoryLayoutKey = hLayoutKey
		local hw5 = math.max(52, math.min(72, math.floor(hAvailW * 0.14)))
		local hw4 = math.max(66, math.min(96, math.floor(hAvailW * 0.18)))
		local hw3 = math.max(54, math.min(76, math.floor(hAvailW * 0.15)))
		local hw1 = math.max(58, math.min(76, math.floor(hAvailW * 0.14)))
		local hx5 = hAvailW - hw5 - 4
		local hx4 = hx5 - hw4 - 8
		local hx3 = hx4 - hw3 - 8
		local hx2 = 4 + hw1 + 6
		local hw2 = math.max(96, math.min(hCurW + 16, hx3 - hx2 - 8))
		if hColHdr then
			hColHdr.c1:ClearAllPoints(); hColHdr.c1:SetPoint("LEFT", hColHdr, "LEFT", 4, 0); hColHdr.c1:SetWidth(hw1)
			hColHdr.c2:ClearAllPoints(); hColHdr.c2:SetPoint("LEFT", hColHdr, "LEFT", hx2, 0); hColHdr.c2:SetWidth(hw2)
			hColHdr.c3:ClearAllPoints(); hColHdr.c3:SetPoint("LEFT", hColHdr, "LEFT", hx3, 0); hColHdr.c3:SetWidth(hw3)
			hColHdr.c4:ClearAllPoints(); hColHdr.c4:SetPoint("LEFT", hColHdr, "LEFT", hx4, 0); hColHdr.c4:SetWidth(hw4)
			hColHdr.c5:ClearAllPoints(); hColHdr.c5:SetPoint("LEFT", hColHdr, "LEFT", hx5, 0); hColHdr.c5:SetWidth(hw5)
		end
		for i = 1, SELL_HISTORY_VISIBLE_ROWS do
			local hr = AHSellTab.sellHistoryRows[i]
			hr:ClearAllPoints()
			hr:SetPoint("TOPLEFT", hListArea, "TOPLEFT", 0, -((i - 1) * SELL_HISTORY_ROW_H))
			hr:SetPoint("TOPRIGHT", hListArea, "TOPRIGHT", hRightPad, -((i - 1) * SELL_HISTORY_ROW_H))
			hr.c1:ClearAllPoints(); hr.c1:SetPoint("LEFT", hr, "LEFT", 4, 0); hr.c1:SetWidth(hw1)
			hr.c2:ClearAllPoints(); hr.c2:SetPoint("LEFT", hr, "LEFT", hx2, 0); hr.c2:SetWidth(hw2)
			hr.c3:ClearAllPoints(); hr.c3:SetPoint("LEFT", hr, "LEFT", hx3, 0); hr.c3:SetWidth(hw3)
			hr.c4:ClearAllPoints(); hr.c4:SetPoint("LEFT", hr, "LEFT", hx4, 0); hr.c4:SetWidth(hw4)
			hr.c5:ClearAllPoints(); hr.c5:SetPoint("LEFT", hr, "LEFT", hx5, 0); hr.c5:SetWidth(hw5)
		end
	end

	if #rows == 0 then
		C.setText(AHSellTab.sellHistoryEmptyFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "No price history recorded for this item yet.|r")
		C.setShown(AHSellTab.sellHistoryEmptyFs, true)
	else
		C.setShown(AHSellTab.sellHistoryEmptyFs, false)
	end
	local hStripeC = isLight and 0 or 1
	for i = 1, SELL_HISTORY_VISIBLE_ROWS do
		local hr = AHSellTab.sellHistoryRows[i]
		local rec = (i <= visHRows) and rows[historyScrollOffset + i] or nil
		if rec then
			local rPrice = finiteNum(rec.price) or 0
			local rQty = math.max(0, math.floor(finiteNum(rec.qty) or 0))
			local rVel = finiteNum(rec.vel)
			local dirty = hr._hKey ~= hKey
				or hr._hScroll ~= historyScrollOffset
				or hr._hWhen ~= rec.when
				or hr._hPrice ~= rPrice
				or hr._hQty ~= rQty
				or hr._hVel ~= rVel
				or hr._hSrc ~= rec.source
				or hr._hLight ~= isLight
				or hr._hSkin ~= skinKey
				or hr._hCurRev ~= hCurRev
			if dirty then
				hr._hKey = hKey
				hr._hScroll = historyScrollOffset
				hr._hWhen = rec.when
				hr._hPrice = rPrice
				hr._hQty = rQty
				hr._hVel = rVel
				hr._hSrc = rec.source
				hr._hLight = isLight
				hr._hSkin = skinKey
				hr._hCurRev = hCurRev
				if hr._bgLight ~= isLight then
					hr._bgLight = isLight
					hr.bg:SetColorTexture(hStripeC, hStripeC, hStripeC, (i % 2 == 0) and (isLight and 0.04 or 0.03) or 0.0)
				end
				if hr._txtThemeSig ~= themeSig then
					hr._txtThemeSig = themeSig
					if hr.c1.SetTextColor then hr.c1:SetTextColor(hTxtCol[1], hTxtCol[2], hTxtCol[3], 1) end
					if hr.c3.SetTextColor then hr.c3:SetTextColor(hSecCol[1], hSecCol[2], hSecCol[3], 1) end
					if hr.c4.SetTextColor then hr.c4:SetTextColor(hSecCol[1], hSecCol[2], hSecCol[3], 1) end
				end
				C.setText(hr.c1, tostring(rec.when or ""))
				C.setText(hr.c2, rPrice > 0 and formatSellCoinMoney(rPrice) or "-")
				C.setText(hr.c3, string.format("Qty: %d", rQty))
				C.setText(hr.c4, (rVel and rVel >= 0) and string.format("%.1f / day", rVel) or "-")
				C.setText(hr.c5, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. tostring(rec.source or "") .. "|r")
			end
			C.setShown(hr, true)
		else
			hr._hKey = nil
			C.setShown(hr, false)
		end
	end
end

function AHSellTab._cancelPendingSellSearch()
	if AHSellTab.clearSellInputFocus then
		AHSellTab.clearSellInputFocus()
	end
	local of = getOrderFlow()
	local st = of and of.GetState and of.GetState() or nil
	local sl = st and st.stages and st.stages.sell or nil
	if sl then
		if sl.pendingSearch or sl.pendingKeyPrime then
			sl.pendingSearch = nil
			sl.pendingKeyPrime = nil
			sl.searchSerial = (sl.searchSerial or 0) + 1
		end
		if sl.pendingRetryScan then
			sl.pendingRetryScan = nil
			sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1
		end
		if sl.pendingPost == nil and ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("orderflow_sell")
		end
	elseif ns.AHChannel and ns.AHChannel.Release then
		ns.AHChannel.Release("orderflow_sell")
	end
end

local function activateSellTab()
	if tabFrame and tabFrame._syncBagEvent then
		tabFrame._syncBagEvent(true)
	end
	bagCacheDirty = true
	AHSellTab._bagRev = (AHSellTab._bagRev or 0) + 1
	if AHSellTab._c and AHSellTab._c.clearLiveCaches then
		AHSellTab._c.clearLiveCaches()
	end
	if tabFrame then tabFrame._mmRenderDirty = false end
	AHSellTab._activating = true
	local of = getOrderFlow()
	if of then
		pcall(triggerOpenSellAutoScan, of)
	end
	AHSellTab._activating = false
	AHSellTab.Render()
	AHSellTab.SyncSpaceBinding()
end

local function installSellLifecycleHooks()
	if not tabFrame or tabFrame._mmHooksInstalled then return end
	local hookFn = tabFrame.HookScript or tabFrame.SetScript
	if not hookFn then return end
	tabFrame._mmHooksInstalled = true
	hookFn(tabFrame, "OnShow", function()
		AHSellTab._didOnShowActivate = true
		activateSellTab()
	end)
	hookFn(tabFrame, "OnHide", function()
		AHSellTab._didOnShowActivate = false
		if tabFrame and tabFrame._syncBagEvent then
			tabFrame._syncBagEvent(false)
		end
		bagCacheDirty = true
		AHSellTab._bagRev = (AHSellTab._bagRev or 0) + 1
		lastAutoScanItemKey = nil
		lastAutoScanAt = 0
		hideBelowVendorPopup()
		AHSellTab._cancelPendingSellSearch()
		AHSellTab.SyncSpaceBinding(true)
	end)
end
AHSellTab._installLifecycleHooks = installSellLifecycleHooks

function AHSellTab.AttachEmbedded(containerFrame)
	if not initialized then buildUI() end
	if not (tabFrame and containerFrame) then return tabFrame end
	installSellLifecycleHooks()
	local prevParent = tabFrame.GetParent and tabFrame:GetParent() or nil
	if prevParent ~= containerFrame then
		if tabFrame.SetParent then tabFrame:SetParent(containerFrame) end
		lastTopBarLayoutW = -1
		lastPricesLayoutKey = nil
		lastQueueLayoutKey = nil
		lastHistoryLayoutKey = nil
	end
	if tabFrame.SetFrameLevel and containerFrame.GetFrameLevel then
		tabFrame:SetFrameLevel((containerFrame:GetFrameLevel() or 1) + 2)
	end
	tabFrame:ClearAllPoints()
	tabFrame:SetAllPoints(containerFrame)
	return tabFrame
end

function AHSellTab.ActivateEmbedded()
	if not initialized then buildUI() end
	installSellLifecycleHooks()
	if not AHSellTab._didOnShowActivate then
		activateSellTab()
	end
	AHSellTab._didOnShowActivate = false
	return true
end

function AHSellTab.EnsureAttached()
	if not initialized then buildUI() end
	local ahf = _G.AuctionHouseFrame
	if not ahf then return false end
	local ahIsFrame = isWidgetFrame(ahf)
	if isHostAHFull() then
		local lib = AHChrome.EnsureLibAHTab()
		if lib then
			local prevParent = tabFrame and tabFrame.GetParent and tabFrame:GetParent() or nil
			if (attachedHost ~= ahf or attachedLib ~= lib or not lib:DoesIDExist(SELL_TAB_ID) or prevParent ~= ahf) then
				attachedHost = ahf
				attachedLib = lib
				if ahIsFrame then
					if tabFrame.SetParent then tabFrame:SetParent(ahf) end
					if tabFrame.SetFrameLevel and ahf.GetFrameLevel then
						tabFrame:SetFrameLevel((ahf:GetFrameLevel() or 1) + 5)
					end
				end
				tabFrame:ClearAllPoints()
				tabFrame:SetPoint("TOPLEFT", ahf, "TOPLEFT", 6, -24)
				tabFrame:SetPoint("BOTTOMRIGHT", ahf, "BOTTOMRIGHT", -6, 28)
				lastTopBarLayoutW = -1
				lastPricesLayoutKey = nil
				lastQueueLayoutKey = nil
				lastHistoryLayoutKey = nil
				if not lib:DoesIDExist(SELL_TAB_ID) then
					lib:CreateTab(SELL_TAB_ID, tabFrame, SELL_TAB_LABEL, SELL_TAB_HEADER)
				end
				tabBtn = (lib.GetButton and lib:GetButton(SELL_TAB_ID)) or _G["LibAHFrame-1.0-" .. SELL_TAB_ID]
				AHSellTab.tabButton = tabBtn
			end
			installSellLifecycleHooks()
			if tabBtn and tabBtn.Show then tabBtn:Show() end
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
	tabFrame:SetPoint("TOPLEFT", ahIsFrame and ahf or UIParent, "TOPLEFT", 6, -24)
	tabFrame:SetPoint("BOTTOMRIGHT", ahIsFrame and ahf or UIParent, "BOTTOMRIGHT", -6, 28)
	lastTopBarLayoutW = -1
	lastPricesLayoutKey = nil
	lastQueueLayoutKey = nil
	lastHistoryLayoutKey = nil
	installSellLifecycleHooks()
	if not tabBtn then
		local parentForBtn = ahIsFrame and ahf or UIParent
		tabBtn = CreateFrame("Button", "LibAHFrame-1.0-" .. SELL_TAB_ID, parentForBtn)
		tabBtn:SetSize(84, 28)
		tabBtn:SetText(SELL_TAB_LABEL)
		tabBtn:SetScript("OnClick", function()
			AHSellTab.SelectTab()
		end)
		AHSellTab.tabButton = tabBtn
	end
	if tabBtn and tabBtn.Show then tabBtn:Show() end
	if ns.app and ns.app.ensureAuctionHouseMMTab then ns.app.ensureAuctionHouseMMTab() end
	return true
end

function AHSellTab.SelectTab()
	local mode = (ns.AHChrome and ns.AHChrome.GetAHTabsMode and ns.AHChrome.GetAHTabsMode()) or "full"
	if mode == "short" and ns.AHChrome and ns.AHChrome.OpenHubSubView then
		return ns.AHChrome.OpenHubSubView("sell")
	elseif mode == "none" then
		return false
	end
	AHSellTab.EnsureAttached()
	AHSellTab._didOnShowActivate = false
	local ahf = _G.AuctionHouseFrame
	if isHostAHFull() and attachedLib and attachedLib.SetSelected and attachedLib:DoesIDExist(SELL_TAB_ID) then
		attachedLib:SetSelected(SELL_TAB_ID)
	else
		if ahf and ahf.SetDisplayMode then
			ahf:SetDisplayMode({})
		end
		if tabFrame then tabFrame:Show() end
	end
	if not AHSellTab._didOnShowActivate then
		activateSellTab()
	end
	AHSellTab._didOnShowActivate = false
	return true
end

function AHSellTab.HideTab()
	AHSellTab._didOnShowActivate = false
	lastAutoScanItemKey = nil
	lastAutoScanAt = 0
	hideBelowVendorPopup()
	AHSellTab._cancelPendingSellSearch()
	if tabFrame and tabFrame._syncBagEvent then
		tabFrame._syncBagEvent(false)
	end
	if tabFrame and tabFrame:IsShown() then
		tabFrame:Hide()
	end
	AHSellTab.SyncSpaceBinding(true)
end

function AHSellTab.OnAuctionHouseClosed()
	AHSellTab.InvalidateHistoryCache()
	AHSellTab._bagRev = (AHSellTab._bagRev or 0) + 1
	AHSellTab._c.clearLiveCaches()
	AHSellTab.HideTab()
end

function AHSellTab.OnStateUpdated()
	if not initialized then return end
	if AHSellTab._activating then return end
	if AHSellTab.IsShown() then
		AHSellTab.Render()
		AHSellTab.SyncSpaceBinding()
	elseif tabFrame then
		tabFrame._mmRenderDirty = true
	end
end

function AHSellTab.Render()
	if not initialized then buildUI() end
	if not tabFrame then return end
	tabFrame._mmRenderDirty = false
	AHSellTab._renderSerial = (AHSellTab._renderSerial or 0) + 1

	local of = getOrderFlow()
	local st = of and of.GetState and of.GetState() or SELL_STATIC.emptyTbl
	local sl = st.stages and st.stages.sell or SELL_STATIC.emptySellState
	local items = sl.items or SELL_STATIC.emptyTbl
	local cur = items[sl.activeIndex]
	local inAH = isAHOpensafe()
	local isLight = isLightTheme()

	local goldBorder = isLight and SELL_STATIC.goldBorderL or SELL_STATIC.goldBorderD
	local subtleBorder = isLight and SELL_STATIC.subtleBorderL or SELL_STATIC.subtleBorderD
	local btnInactFill = isLight and SELL_STATIC.btnInactFillL or SELL_STATIC.btnInactFillD
	local btnInactText = isLight and SELL_STATIC.btnInactTextL or SELL_STATIC.btnInactTextD
	local btnActFill = isLight and SELL_STATIC.btnActFillL or SELL_STATIC.btnActFillD
	local btnActStroke = isLight and SELL_STATIC.btnActStrokeL or SELL_STATIC.btnActStrokeD
	local btnActText = SELL_STATIC.btnActText

	paintStaticChrome(isLight)
	layoutTopBar()

	-- Auto-hide below-vendor popup if warning cleared or active item changed
	if popupShownKey ~= nil then
		local wc = sl.warningConfirm
		local stillValid = (wc ~= nil and wc.reason == "below_vendor" and wc.itemIndex == sl.activeIndex and inAH)
		if not stillValid then
			hideBelowVendorPopup()
		end
	end

	local C = AHSellTab._c
	local skinKey = C.getSkinKey()
	local themeSig = (isLight and "L:" or "D:") .. tostring(skinKey)

	-- Always-Shown Zero-Shift Notice Banner + Pooled Shield Override Button
	AHSellTab._h.updateShieldNotice(cur, sl, isLight, themeSig)

	-- Compute active item commodity flag & post qty/limit ONCE per Render
	local isCommItem = false
	local postQty, postLimit = 0, 0
	if cur and of then
		if cur.isCommodity ~= nil then
			isCommItem = (cur.isCommodity == true)
		elseif of.IsSellItemCommodity then
			isCommItem = (of.IsSellItemCommodity(cur) == true)
		end
		if of.GetSellPostQty then
			postQty, postLimit = of.GetSellPostQty(cur)
			postQty = tonumber(postQty) or 0
			postLimit = tonumber(postLimit) or 0
			C.seedLimit(of, cur, inAH, postLimit)
		end
	end

	-- Active Item preview + Drop Slot (muted grayscale last item when 0 left in bags while keeping Current Prices on posted item)
	local slotCur = (cur and cur.status ~= "done" and (cur.remaining or 0) > 0) and cur or nil
	local postedCleared = (slotCur == nil and cur ~= nil and cur.itemID ~= nil
		and (cur.status == "done" or (cur.remaining or 0) <= 0))
	local titleStr, subStr = formatSellTitle(of, slotCur)
	local iconTex = AHSellTab.iconDropBtn.tex
	local sockTex = AHSellTab.iconDropBtn.socketTex
	if slotCur and slotCur.itemID then
		iconTex:SetTexture(resolveIconTex(slotCur.itemID, slotCur.spellID))
		if iconTex.SetDesaturated then iconTex:SetDesaturated(false) end
		if iconTex.SetVertexColor then iconTex:SetVertexColor(1, 1, 1, 1) end
		if sockTex and not isLight then
			if sockTex.SetDesaturated then sockTex:SetDesaturated(false) end
			sockTex:SetVertexColor(1.0, 1.0, 1.0, 1.0)
		end
		local r, g, b = getQualityRGB(slotCur.quality)
		local qNum = tonumber(slotCur.quality) or 1
		if not isLight then
			AHSellTab.iconDropBtn.plate:SetStroke(0.725, 0.541, 0.180, 0.88)
		else
			AHSellTab.iconDropBtn.plate:SetStroke(r, g, b, 0.95)
		end
		if AHSellTab.iconDropBtn.qualRing then
			if (not isLight) and qNum >= 2 then
				AHSellTab.iconDropBtn.qualRing:SetStroke(r, g, b, 0.72)
				AHSellTab.iconDropBtn.qualRing:SetShown(true)
			else
				AHSellTab.iconDropBtn.qualRing:SetShown(false)
			end
		end
		local qDisp = (postQty > 0) and postQty or (slotCur.remaining or 0)
		C.setText(AHSellTab.iconDropBtn.countFs, (qDisp and qDisp > 1) and tostring(qDisp) or "")
		if AHSellTab.zone1EyebrowFs then
			C.setText(AHSellTab.zone1EyebrowFs, palHex("hexGold", "d4b26a") .. "SELECTED ITEM|r")
		end
		C.setText(AHSellTab.activeFs, titleStr)
		C.setText(AHSellTab.spotSubFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. subStr .. "|r")
		if AHSellTab.spotMetaFs then
			local smFs = AHSellTab.spotMetaFs
			local isScanning = (sl.pendingSearch ~= nil and sl.pendingSearch.itemID == slotCur.itemID)
			local isUndercut = (not isScanning) and AHSellTab._h.hasActiveUndercutForItem(slotCur)
			local wideMeta = (AHSellTab._isWideTopBar ~= false)
			local shSer = slotCur.shieldScanSerial or 0
			local scanned = (slotCur.listingsScanned == true)
			if smFs._smCur ~= slotCur or smFs._smSerial ~= shSer or smFs._smScan ~= isScanning
				or smFs._smScanned ~= scanned or smFs._smUc ~= isUndercut
				or smFs._smWide ~= wideMeta or smFs._smLight ~= isLight
				or smFs._smComm ~= isCommItem then
				smFs._smCur = slotCur
				smFs._smSerial = shSer
				smFs._smScan = isScanning
				smFs._smScanned = scanned
				smFs._smUc = isUndercut
				smFs._smWide = wideMeta
				smFs._smLight = isLight
				smFs._smComm = isCommItem
				local kindTag
				if isCommItem then
					kindTag = "Commodity"
				else
					local cid = slotCur.classID
					if not cid and slotCur.itemID and _G.C_Item and _G.C_Item.GetItemInfoInstant then
						local okI, _, _, _, _, _, instCid = pcall(_G.C_Item.GetItemInfoInstant, slotCur.itemLink or slotCur.itemID)
						if okI and type(instCid) == "number" then cid = instCid end
					end
					local isPet = (cid == 17) or (type(slotCur.itemLink) == "string" and slotCur.itemLink:find("battlepet:", 1, true) ~= nil)
					if isPet then
						kindTag = "Battle Pet"
					elseif cid == 2 or cid == 4 or cid == 19 then
						kindTag = "Equipment"
					else
						kindTag = "Item"
					end
				end
				local secHex = palHex("hexSecondary", "c8d0ca")
				local warnHexM = palHex("hexWarning", isLight and "8c4c00" or "ffb340")
				local ucSuffix = isUndercut and (" | " .. warnHexM .. "Undercut|r") or ""
				if isScanning then
					local scanTag = palHex("hexInfo", "56d4e8") .. "Scanning AH...|r"
					C.setText(smFs, secHex .. kindTag .. "  |  |r" .. scanTag)
				elseif scanned and (slotCur.shieldTotalCompQty or 0) > 0 then
					local sellers = tonumber(slotCur.shieldCompSellers) or 0
					local q1 = tonumber(slotCur.shieldAsk1Qty) or 0
					local q2 = tonumber(slotCur.shieldAsk2Qty) or 0
					local sellPart = (sellers > 0) and string.format("%d %s", sellers, sellers == 1 and "seller" or "sellers") or nil
					local ladderPart = (q2 > 0) and string.format("#1: %du -> #2: %du", q1, q2) or string.format("#1: %du", q1)
					if wideMeta then
						if sellPart then
							C.setText(smFs, secHex .. kindTag .. " | " .. sellPart .. " | " .. ladderPart .. "|r" .. ucSuffix)
						else
							C.setText(smFs, secHex .. kindTag .. " | " .. ladderPart .. "|r" .. ucSuffix)
						end
					else
						if sellPart then
							C.setText(smFs, secHex .. sellPart .. " | #1: " .. tostring(q1) .. "u|r" .. ucSuffix)
						else
							C.setText(smFs, secHex .. "#1: " .. tostring(q1) .. "u|r" .. ucSuffix)
						end
					end
				else
					local scanTag = palHex("hexPositive", "30d158") .. "AH Ready|r"
					C.setText(smFs, secHex .. kindTag .. "  |  |r" .. scanTag .. ucSuffix)
				end
			end
		end
	elseif postedCleared then
		local grayHex = isLight and "|cff5e626a" or "|cff8e9299"
		local cleanName = (of and of.FormatSellItemTitle and of.FormatSellItemTitle(cur)) or tostring(cur.name or "Item")
		cleanName = tostring(cleanName):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		iconTex:SetTexture(resolveIconTex(cur.itemID, cur.spellID))
		if iconTex.SetDesaturated then iconTex:SetDesaturated(true) end
		if iconTex.SetVertexColor then iconTex:SetVertexColor(0.62, 0.62, 0.62, 0.72) end
		if sockTex and not isLight then
			if sockTex.SetDesaturated then sockTex:SetDesaturated(true) end
			sockTex:SetVertexColor(0.58, 0.58, 0.62, 0.78)
		end
		AHSellTab.iconDropBtn.plate:SetStroke(0.42, 0.43, 0.46, 0.68)
		if AHSellTab.iconDropBtn.qualRing then
			AHSellTab.iconDropBtn.qualRing:SetShown(false)
		end
		C.setText(AHSellTab.iconDropBtn.countFs, "")
		if AHSellTab.zone1EyebrowFs then
			C.setText(AHSellTab.zone1EyebrowFs, grayHex .. "SELECTED ITEM (EMPTY)|r")
		end
		C.setText(AHSellTab.activeFs, grayHex .. cleanName .. "|r")
		C.setText(AHSellTab.spotSubFs, grayHex .. "In Bags: 0  |  Empty (All Posted)|r")
		if AHSellTab.spotMetaFs then
			local scanTag = (sl.pendingSearch and sl.pendingSearch.itemID == cur.itemID)
				and "Scanning AH..."
				or "Posted  |  AH Ready"
			C.setText(AHSellTab.spotMetaFs, grayHex .. scanTag .. "|r")
		end
	else
		iconTex:SetTexture(ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark")
		if iconTex.SetDesaturated then iconTex:SetDesaturated(false) end
		if iconTex.SetVertexColor then iconTex:SetVertexColor(1, 1, 1, 1) end
		if sockTex and not isLight then
			if sockTex.SetDesaturated then sockTex:SetDesaturated(false) end
			sockTex:SetVertexColor(1.0, 1.0, 1.0, 1.0)
		end
		AHSellTab.iconDropBtn.plate:SetStroke(goldBorder[1], goldBorder[2], goldBorder[3], 0.70)
		if AHSellTab.iconDropBtn.qualRing then
			AHSellTab.iconDropBtn.qualRing:SetShown(false)
		end
		C.setText(AHSellTab.iconDropBtn.countFs, "")
		if AHSellTab.zone1EyebrowFs then
			C.setText(AHSellTab.zone1EyebrowFs, palHex("hexGold", "d4b26a") .. "SELECTED ITEM|r")
		end
		C.setText(AHSellTab.activeFs, titleStr)
		C.setText(AHSellTab.spotSubFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. subStr .. "|r")
		if AHSellTab.spotMetaFs then
			C.setText(AHSellTab.spotMetaFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Waiting for item|r")
		end
	end

	-- Keep AH pricing form & Zone 3 controls always shown cleanly
	C.setShown(AHSellTab.sellForm, true)
	C.setShown(AHSellTab.postBtn, true)
	C.setShown(AHSellTab.sellRefreshBtn, true)
	C.setShown(AHSellTab.sellDurLbl, true)
	C.setShown(AHSellTab.sellRuleLbl, true)

	local curDur = (of and of.GetEffectiveSellDuration) and of.GetEffectiveSellDuration(cur) or (sl.duration or 2)
	for dIdx = 1, 3 do
		local db = AHSellTab.sellDurBtns[dIdx]
		local activeD = (dIdx == curDur)
		C.setShown(db, true)
		C.syncBtn(db, cur ~= nil, (activeD and "A:" or "I:") .. themeSig,
			activeD and btnActFill or btnInactFill,
			activeD and btnActStroke or subtleBorder,
			activeD and btnActText or btnInactText)
	end

	local curRule = sl.undercutMode or "match"
	for _, ub in ipairs(AHSellTab.sellUcBtns or {}) do
		local activeR = (ub._ucKey == curRule)
		C.setShown(ub, true)
		C.syncBtn(ub, cur ~= nil, (activeR and "A:" or "I:") .. themeSig,
			activeR and btnActFill or btnInactFill,
			activeR and btnActStroke or subtleBorder,
			activeR and btnActText or btnInactText)
	end

	local buyoutP, priceSrc, bidP = 0, "none", 0
	if cur and of and of.ComputeSellUnitPrice then
		buyoutP, priceSrc, bidP = of.ComputeSellUnitPrice(cur)
	end
	local effUnit = (buyoutP > 0) and buyoutP or bidP

	C.setText(AHSellTab.sellPriceLbl, palHex("hexSecondary", "ebebf5") .. (isCommItem and "Unit Price|r" or "Buyout Price|r"))

	C.syncBtn(AHSellTab.sellQtyMinus, cur ~= nil and postLimit > 0 and postQty > 1, "qm:" .. themeSig, btnInactFill, goldBorder, btnInactText)
	C.syncBtn(AHSellTab.sellQtyPlus, cur ~= nil and postLimit > 0 and postQty < postLimit, "qp:" .. themeSig, btnInactFill, goldBorder, btnInactText)
	C.syncBtn(AHSellTab.sellMaxBtn, cur ~= nil and postLimit > 0 and postQty ~= postLimit, "qmax:" .. themeSig, btnInactFill, goldBorder, btnInactText)
	C.setText(AHSellTab.sellMaxInfoFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. string.format("(max %d)|r", postLimit))

	local srcKey = priceSrc or "none"
	local widePill = (AHSellTab._isWideTopBar ~= false)
	local srcTag, srcTxt
	if srcKey == "custom" then
		srcTag = SELL_STATIC.srcTags.custom
		srcTxt = palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. "Custom|r"
	elseif srcKey == "shield_bait" then
		srcTag = SELL_STATIC.srcTags.shield_bait
		srcTxt = SELL_STATIC.badgeCff("BAIT_1", isLight, palHex("hexWarning", isLight and "8a4b00" or "ffb340")) .. (widePill and "Bait Skip|r" or "Shield|r")
	elseif srcKey == "shield_spike" then
		srcTag = SELL_STATIC.srcTags.shield_spike
		srcTxt = SELL_STATIC.badgeCff("WICK_UP", isLight, palHex("hexWarning", isLight and "8a4b00" or "ffb340")) .. "Spike Cap|r"
	elseif srcKey == "shield_wall" then
		srcTag = SELL_STATIC.srcTags.shield_wall
		srcTxt = SELL_STATIC.badgeCff("MKT_DROP", isLight, palHex("hexWarning", isLight and "8a4b00" or "ffb340")) .. "Mkt Drop|r"
	elseif srcKey == "shield_bypass" then
		srcTag = SELL_STATIC.srcTags.shield_bypass
		srcTxt = SELL_STATIC.badgeCff("BAIT_1", isLight, palHex("hexWarning", isLight and "8a4b00" or "ffb340")) .. "Ask #1|r"
	elseif srcKey == "live_own" then
		srcTag = SELL_STATIC.srcTags.live_own
		srcTxt = palHex("hexPositive", "30d158") .. "Own Top|r"
	elseif srcKey == "live_ah" then
		srcTag = SELL_STATIC.srcTags.live_ah
		srcTxt = palHex("hexInfo", "56d4e8") .. "Live AH|r"
	elseif srcKey == "market_db" then
		local refKind = cur and cur.marketRefSource or nil
		if not refKind and cur and cur.itemID and ns.GetCanonicalItemPrice then
			local can = ns.GetCanonicalItemPrice(cur.itemID)
			refKind = can and can.kind or nil
		end
		if refKind == "live" then
			srcTag = SELL_STATIC.srcTags.mkt_live
			srcTxt = palHex("hexInfo", "56d4e8") .. "Live AH|r"
		elseif refKind == "tsm" then
			srcTag = SELL_STATIC.srcTags.mkt_tsm
			srcTxt = palHex("hexGold", isLight and "8a5a00" or "f7d57c") .. "TSM|r"
		else
			srcTag = SELL_STATIC.srcTags.mkt_snap
			srcTxt = palHex("hexMuted", "b8c0c8") .. "Snap|r"
		end
	elseif srcKey == "vendor_fallback" then
		srcTag = SELL_STATIC.srcTags.vendor_fallback
		srcTxt = palHex("hexMuted", "b8c0c8") .. "Est|r"
	end
	if srcTag then
		C.setText(AHSellTab.sellPriceSrcFs, srcTxt)
		if AHSellTab.sellPriceSrcPill then
			AHSellTab.sellPriceSrcPill._curItem = cur
			if AHSellTab.sellPriceSrcPill._mmPillKey ~= srcKey
				or AHSellTab.sellPriceSrcPill._mmPillLight ~= isLight
				or AHSellTab.sellPriceSrcPill._mmPillSkin ~= skinKey then
				AHSellTab.sellPriceSrcPill._mmPillKey = srcKey
				AHSellTab.sellPriceSrcPill._mmPillLight = isLight
				AHSellTab.sellPriceSrcPill._mmPillSkin = skinKey
				local sf = isLight and srcTag.fillL or srcTag.fillD
				local ss = isLight and srcTag.strokeL or srcTag.strokeD
				AHSellTab.sellPriceSrcPill._srcKey = srcKey
				AHSellTab.sellPriceSrcPill._srcTip = srcTag.tip
				AHSellTab.sellPriceSrcPill._baseStroke = ss
				AHSellTab.sellPriceSrcPill.plate:SetFill(sf[1], sf[2], sf[3], sf[4])
				AHSellTab.sellPriceSrcPill.plate:SetStroke(ss[1], ss[2], ss[3], ss[4])
			end
			C.setShown(AHSellTab.sellPriceSrcPill, true)
		end
	else
		C.setText(AHSellTab.sellPriceSrcFs, "")
		if AHSellTab.sellPriceSrcPill then
			AHSellTab.sellPriceSrcPill._curItem = nil
			AHSellTab.sellPriceSrcPill._srcKey = nil
			AHSellTab.sellPriceSrcPill._srcTip = nil
			AHSellTab.sellPriceSrcPill._baseStroke = nil
			AHSellTab.sellPriceSrcPill._mmPillKey = nil
			C.setShown(AHSellTab.sellPriceSrcPill, false)
		end
	end

	if AHSellTab.sellUnitRow then
		C.setShown(AHSellTab.sellUnitRow, true)
	end
	if isCommItem or cur == nil then
		C.setShown(AHSellTab.sellBidRow, false)
	else
		C.setShown(AHSellTab.sellBidRow, true)
		if buyoutP > 0 and bidP >= buyoutP then
			C.setText(AHSellTab.sellBidHintFs, palTextHex("hexDangerText", "hexDanger", "ff7074") .. "Bid >= BO!|r")
		else
			C.setText(AHSellTab.sellBidHintFs, palTextHex("hexMutedText", "hexMuted", "aeaeb2") .. "Optional|r")
		end
	end

	-- Per-item Vendor Value alert bar & Complete Cost/Payout Summary Card (Zone 1 Cost/BE + Suggest + Zone 3)
	updateSellCostReadout(cur, postQty, effUnit, bidP, isCommItem, isLight)
	AHSellTab._h.updateSellSuggestReadout(of, cur, isLight)
	updateVendorValueReadout(of, cur, effUnit, isLight)
	updateSellSummaryReadouts(of, cur, postQty, effUnit, curDur, isLight)

	local forcePriceSync = (AHSellTab._forceSyncPriceBoxes == true)
	if forcePriceSync or not (AHSellTab.sellQtyBox.HasFocus and AHSellTab.sellQtyBox:HasFocus()) then
		AHSellTab.sellQtyBox:SetText(tostring(postQty))
	end
	local anyPriceBoxFocused = (AHSellTab.sellPriceGBox.HasFocus and AHSellTab.sellPriceGBox:HasFocus())
		or (AHSellTab.sellPriceSBox.HasFocus and AHSellTab.sellPriceSBox:HasFocus())
		or (AHSellTab.sellPriceCBox.HasFocus and AHSellTab.sellPriceCBox:HasFocus())
	if forcePriceSync or not anyPriceBoxFocused then
		local pg, ps, pc = math.floor(buyoutP / 10000), math.floor((buyoutP % 10000) / 100), math.floor(buyoutP % 100)
		AHSellTab.sellPriceGBox:SetText(tostring(pg))
		AHSellTab.sellPriceSBox:SetText(tostring(ps))
		AHSellTab.sellPriceCBox:SetText(tostring(pc))
	end
	if not isCommItem and cur ~= nil then
		local anyBidBoxFocused = (AHSellTab.sellBidGBox.HasFocus and AHSellTab.sellBidGBox:HasFocus())
			or (AHSellTab.sellBidSBox.HasFocus and AHSellTab.sellBidSBox:HasFocus())
			or (AHSellTab.sellBidCBox.HasFocus and AHSellTab.sellBidCBox:HasFocus())
		if forcePriceSync or not anyBidBoxFocused then
			local bg, bs, bc = math.floor(bidP / 10000), math.floor((bidP % 10000) / 100), math.floor(bidP % 100)
			AHSellTab.sellBidGBox:SetText(tostring(bg))
			AHSellTab.sellBidSBox:SetText(tostring(bs))
			AHSellTab.sellBidCBox:SetText(tostring(bc))
		end
	end

	-- Action row: Post | Refresh | context-only Cancel
	local pa = (of and of.GetSellPrimaryAction) and of.GetSellPrimaryAction() or SELL_STATIC.emptyPA
	if cur and of and pa.state == "ah" then
		C.seedBtnGate(of, sl.activeIndex, cur, curDur, postQty, inAH, pa.enabled == true, pa.reason)
	end
	local isConfirmAction = (pa.action == "confirm" or pa.action == "confirm_warning")
	local postCol = isConfirmAction
		and SELL_STATIC.postConfirmFill
		or (isLight and SELL_STATIC.postLightFill or SELL_STATIC.postDarkFill)
	local postStroke = isConfirmAction
		and SELL_STATIC.postConfirmStroke
		or (isLight and SELL_STATIC.postLightStroke or SELL_STATIC.postDarkStroke)
	local postSkinTex = (not isLight) and getGoblinSkinAsset("cta_bg") or nil
	local postSkinTint = isConfirmAction and SELL_STATIC.postConfirmTint or SELL_STATIC.postDefTint
	C.setBtnText(AHSellTab.postBtn, pa.label or "Post")
	AHSellTab.postBtn._disabledReason = (pa.enabled ~= true and type(pa.reason) == "string" and pa.reason ~= "") and pa.reason or nil
	C.syncBtn(AHSellTab.postBtn, pa.enabled == true,
		(isConfirmAction and "C:" or "P:") .. themeSig .. ":" .. tostring(postSkinTex or ""),
		postCol, postStroke, SELL_STATIC.postText, postSkinTex, postSkinTint)

	C.syncBtn(AHSellTab.sellRefreshBtn, inAH and (cur ~= nil or sl.lastItemInfo ~= nil) and sl.pendingPost == nil,
		"ref:" .. themeSig, btnInactFill, goldBorder, btnInactText)

	local showCancel = (sl.warningConfirm ~= nil or sl.pendingPost ~= nil)
	if showCancel then
		C.syncBtn(AHSellTab.cancelBtn, true, "can:" .. themeSig, btnInactFill, goldBorder, btnInactText)
		C.setShown(AHSellTab.cancelBtn, true)
	else
		C.setShown(AHSellTab.cancelBtn, false)
	end

	-- Categorized Bag Grid (only rescans bags when dirty, bag rev advanced, or queue signature changed)
	local appBagRev = (app and (app.bagMutationRev or app._bagResyncSeq)) or 0
	if appBagRev ~= (AHSellTab._lastAppBagRev or 0) then
		AHSellTab._lastAppBagRev = appBagRev
		bagCacheDirty = true
		AHSellTab._bagRev = (AHSellTab._bagRev or 0) + 1
		C.clearLiveCaches()
	end
	local queueSig = computeBagQueueSig(items)
	local needBagRescan = bagCacheDirty or (queueSig ~= lastBagQueueSig)
	if needBagRescan then
		lastBagQueueSig = queueSig
	end
	renderBagGrid(needBagRescan, isLight)

	-- Bottom-Right Tabbed View (Current Prices / Sell Queue / Price History)
	for _, sKey in ipairs(SELL_STATIC.subTabKeys) do
		local sb = AHSellTab.subTabBtns[sKey]
		local isAct = (activeSubTab == sKey)
		if sKey == "queue" then
			C.setBtnText(sb, #items > 0 and string.format("Sell Queue (%d)", #items) or "Sell Queue")
		end
		AHChrome.PaintSubTabButton(sb, isAct, isLight)
	end

	C.setShown(AHSellTab.sellPricesView, activeSubTab == "prices")
	C.setShown(AHSellTab.sellQueueView, activeSubTab == "queue")
	C.setShown(AHSellTab.sellHistoryView, activeSubTab == "history")

	if activeSubTab == "prices" then
		renderPricesList(of, sl, cur, isLight)
	elseif activeSubTab == "queue" then
		renderQueueList(of, sl, items, isLight)
	elseif activeSubTab == "history" then
		renderHistoryList(true, of, sl, cur, isLight)
	end
end
