-- SniperEngine.lua
-- All-Items 2-Stage Gap Sniper & Vendor Sniper engine for MerchantMaster (WoW Forever).
-- Supports commodities, equipment, recipes, and all Auction House items.
-- Self-contained math, snapshot/live valuation, browse ingestion, and WoW Forever
-- protected two-click commodity / sequential PlaceBid purchase state machine.
--
-- IMPORTANT:
-- * NEVER calls Analytics.Store.Append (Analytics/Capture.lua already hooks
--   StartCommoditiesPurchase, ConfirmCommoditiesPurchase, and PlaceBid).
-- * Protected purchase APIs (StartCommoditiesPurchase, ConfirmCommoditiesPurchase,
--   PlaceBid) are invoked strictly synchronously from user button OnClick handlers.
-- * Pure ASCII only (passes tools/check_glyphs.py with 0 violations).

local ADDON, ns = ...
ns = ns or {}

local SE = {}
ns.SniperEngine = SE

-------------------------------------------------------------------------------
-- Constants
-------------------------------------------------------------------------------

SE.FOREVER_MIN_DEPOSIT = 100          -- 1s floor (100c) on WoW Forever
SE.FOREVER_FACTION_DEPOSIT_RATE = 5   -- 5% per 2h (5% / 20% / 60% for 2h / 8h / 24h)
SE.FOREVER_NEUTRAL_DEPOSIT_RATE = 25  -- 25% per 2h (25% / 100% / 300% for 2h / 8h / 24h)
SE.FACTION_AH_CUT = 0.05
SE.NEUTRAL_AH_CUT = 0.15
SE.QUOTE_TIMEOUT = 30                 -- WoW Forever slow-house commodity quote timeout (s)
SE.BUY_WATCHDOG_TIMEOUT = 15          -- Watchdog timeout for PlaceBid buyouts (s)
SE.LIVE_CHECK_TTL = 60                -- Verified live check lifetime (s), refreshed per lot buy
SE.SEARCH_TIMEOUT = 10                -- Live item/commodity search timeout (s)
SE.WEDGE_VALVE_SECONDS = 10           -- Release IsThrottledMessageSystemReady wedge after 10s
SE.MAX_COMMODITY_PAGES = 1            -- Page 1 already holds cheapest 50-100 tiers/listings
SE.BROWSE_FRESH_TTL = 60              -- Skip Stage 1 browse sweep if swept < 60s ago
SE.DRILL_CACHE_TTL = 120              -- Skip re-drilling unchanged (minPrice, totalQty) within 120s
SE.MAX_VENDOR_LOAD_PRICE = 500000     -- 50g ceiling above any Classic vendor sell price (skip load flood)
SE.MAX_DE_LOAD_PRICE = 5000000        -- 500g ceiling for uncached gear load requests
SE.MAX_BROWSE_CACHE = 4000            -- Hard cap on passive browseCache entries (evicts oldest updatedAt)
SE.MAX_UNRESOLVED = 1000              -- Hard cap per unresolved Vendor/DE pending map
SE.MAX_DEALS = 1000                   -- Hard cap per active deal list (gapDeals / vendorDeals / deDeals)
SE.MAX_DRILL_CACHE = 2000             -- Hard cap on live drillCache entries during long AH sessions

local VALID_GAP_SCOPES = {
	all = true,
	commodities = true,
	items = true,
}

local VALID_DE_QUALITIES = {
	all = true,
	green = true,
	blue = true,
	epic = true,
}

local VALID_RELIST_DURATIONS = {
	[2] = true,
	[8] = true,
	[24] = true,
}

-- Neutral (Blackwater / Goblin) Auction House uiMapIDs (Classic + Modern IDs).
local NEUTRAL_AH_MAP_IDS = {
	[1413] = true, -- The Barrens (Ratchet) Classic
	[1434] = true, -- Stranglethorn Vale (Booty Bay) Classic
	[1446] = true, -- Tanaris (Gadgetzan) Classic
	[1452] = true, -- Winterspring (Everlook) Classic
	[10]   = true, -- Northern Barrens (Ratchet) Modern
	[50]   = true, -- Cape of Stranglethorn (Booty Bay) Modern
	[210]  = true, -- Cape of Stranglethorn (Booty Bay alt)
	[71]   = true, -- Tanaris (Gadgetzan) Modern
	[83]   = true, -- Winterspring (Everlook) Modern
}

local DEFAULTS = {
	-- Gap Sniper (WoW Forever tuned)
	gapScope = "all",                 -- "all" | "commodities" | "items"
	minGapPct = 15,
	minRoiPct = 15,
	minProfitCopper = 10000,          -- 1g
	maxSpendCopper = 5000000,         -- 500g (0 = character available gold)
	maxBuyShareDailyPct = 50,         -- Flipping Pal liquidity cap (% of dailySold)
	minDailySales = 1,                -- Minimum units sold/day
	minQty = 2,                       -- Anti-bait unit floor (commodities only; items default to 1)
	maxQty = 200,                     -- Per-snipe unit cap (0 = unlimited)
	buyCeilingPct = 95,               -- Max buy % of conservative reference price
	minQuality = 1,                   -- 1 = Common+ (skip grey Poor vendor trash)
	fastSellersFirst = true,          -- Sort shortlist descending by discount % x velocity
	maxShortlistItems = 120,          -- Max items queued for live gap scan
	tolerancePct = 5,                 -- Quote slippage tolerance %
	relistDurationHours = 8,          -- Default Forever listing duration (2 / 8 / 24)
	guardCraftFeeder = true,          -- Cap buy/relist on elastic crafted items (M0/M1/M2) at normalized craft ceiling
	-- Vendor Sniper
	vendorMinProfitCopper = 1000,     -- 10s default min profit per unit
	vendorIncludeCommodities = true,
	vendorAutoFromBrowse = true,
	vendorMaxSpendCopper = 0,         -- 0 = character available gold
	vendorMaxQty = 0,                 -- 0 = all profitable units
	-- Disenchant Sniper
	deMinProfitCopper = 1000,         -- 10s default min expected DE profit per unit
	deMinRoiPct = 10,                 -- 10% minimum DE expected ROI margin guard (Track D)
	deAutoFromBrowse = true,
	deUseArcaneSalvager = false,      -- +20% Arcane Salvager yield toggle
	deApplyAHCut = true,              -- Deduct 5% AH cut from DE material value in profit math
	deQualityFilter = "all",          -- "all" | "green" | "blue" | "epic"
	deMaxSpendCopper = 0,             -- 0 = character available gold
}

-------------------------------------------------------------------------------
-- Runtime State
-------------------------------------------------------------------------------

SE.atAH = false
SE.browseCache = {}       -- [keySig] = { sig, itemID, itemKey, minPrice, totalQuantity, itemLink, quality, isCommodity, economy, updatedAt }
SE.drillCache = {}        -- [keySig] = { minPrice, totalQuantity, drilledAt }
SE.gapDeals = {}          -- array of evaluated gap deal tables
SE.gapDealsByKey = {}     -- [idKey] = deal
SE.vendorDeals = {}       -- array of vendor deal tables
SE.vendorDealsByKey = {}  -- [idKey] = deal
SE.unresolvedVendor = {}  -- [cacheKey] = pending row awaiting GET_ITEM_INFO_RECEIVED
SE.deDeals = {}           -- array of disenchant deal tables
SE.deDealsByKey = {}      -- [idKey] = deal
SE.unresolvedDE = {}      -- [cacheKey] = pending DE row awaiting GET_ITEM_INFO_RECEIVED
SE.deScanStats = {
	source = nil,
	totalSeen = 0,
	equipScanned = 0,
	estimated = 0,
	uncachedPending = 0,
	profitable = 0,
	lastAt = nil,
}
SE.purchase = nil         -- active protected purchase state machine
SE.pendingCheck = nil     -- active live Check search (vendor, de, or snapshot gap item)
SE.scan = {
	active = false,
	phase = "idle",         -- "idle" | "browse" | "drill"
	awaitingBrowse = false,
	startedBrowse = false,
	browseSeen = 0,
	browseStartMono = nil,
	lastBrowseAt = nil,
	lastBrowseEcon = nil,
	lastCompleteBrowseStart = nil,
	shortlist = {},
	shortlistByID = {},
	shortlistByKey = {},
	index = 0,
	total = 0,
	scanned = 0,
	dealsFound = 0,
	awaitingItemID = nil,
	awaitingKeySig = nil,
	awaitingItemKey = nil,
	awaitingPages = 0,
	lastEmptyReason = nil,
	statusText = "Idle",
}
SE.session = {
	buys = 0,
	spent = 0,
	estProfit = 0,
	gapDealsFound = 0,
	vendorDealsFound = 0,
	deDealsFound = 0,
}

local neutralCache = nil
local notReadySince = nil
local fallbackSettings = nil
local uiListener = nil
local eventFrame = nil
local syncSniperEvents = nil
local checkSeq = 0
local scanSeq = 0
local unresolvedVendorByID = {}
local vendorDealsDirty = false
local unresolvedDEByID = {}
local unresolvedDECount = 0
local deDealsDirty = false
local cacheTrack = {
	browseCount = 0,
	drillCount = 0,
	unresVendorCount = 0,
	unresSeq = 0,
	lastIngestEcon = nil,
	ahEventsRegistered = false,
	itemInfoRegistered = false,
}

-------------------------------------------------------------------------------
-- Secret-Value Safety & Utility Helpers
-------------------------------------------------------------------------------

local function isReadable(v)
	if _G.issecretvalue and _G.issecretvalue(v) then
		return false
	end
	if type(v) == "table" and _G.issecrettable and _G.issecrettable(v) then
		return false
	end
	return true
end

local function safeNumber(v)
	if not isReadable(v) then return nil end
	local t = type(v)
	if t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then return nil end
		return v
	end
	if t == "string" then
		local n = tonumber(v)
		if n and n == n and n ~= math.huge and n ~= -math.huge then
			return n
		end
	end
	return nil
end

local function safeString(v)
	if not isReadable(v) then return nil end
	if type(v) == "string" then return v end
	return nil
end

local function safeBool(v)
	if not isReadable(v) then return nil end
	if type(v) == "boolean" then return v end
	return nil
end

local function safeTable(v)
	if not isReadable(v) then return nil end
	if type(v) == "table" then return v end
	return nil
end

local function nowMono()
	if type(_G.GetTime) == "function" then
		local ok, t = pcall(_G.GetTime)
		local n = ok and safeNumber(t) or nil
		if n then return n end
	end
	if type(_G.time) == "function" then
		local ok, t = pcall(_G.time)
		local n = ok and safeNumber(t) or nil
		if n then return n end
	end
	return 0
end

local function formatCopperPlain(copper)
	local n = math.max(0, math.floor((safeNumber(copper) or 0) + 0.5))
	local g = math.floor(n / 10000)
	local s = math.floor((n % 10000) / 100)
	local c = n % 100
	if g > 0 then
		if s > 0 and c > 0 then
			return string.format("%dg %02ds %02dc", g, s, c)
		elseif s > 0 then
			return string.format("%dg %02ds", g, s)
		elseif c > 0 then
			return string.format("%dg 00s %02dc", g, c)
		end
		return string.format("%dg", g)
	elseif s > 0 then
		if c > 0 then
			return string.format("%ds %02dc", s, c)
		end
		return string.format("%ds", s)
	end
	return string.format("%dc", c)
end

local function afterDelay(seconds, fn)
	if _G.C_Timer and type(_G.C_Timer.After) == "function" then
		pcall(_G.C_Timer.After, seconds, fn)
		return true
	end
	return false
end

local function notify(eventName, payload)
	if type(uiListener) == "function" then
		pcall(uiListener, eventName, payload)
	end
end

local function setStatusText(text)
	SE.scan.statusText = text or ""
	notify("status", SE.scan.statusText)
end

local function getPlayerMoney()
	if type(_G.GetMoney) ~= "function" then return nil end
	local ok, m = pcall(_G.GetMoney)
	if not ok then return nil end
	return safeNumber(m)
end

local function activeEconomy(econOverride)
	local s = safeString(econOverride)
	if s and s ~= "" then return s end
	if type(ns.DetectActiveEconomy) == "function" then
		local ok, econ = pcall(ns.DetectActiveEconomy)
		local es = ok and safeString(econ) or nil
		if es and es ~= "" then return es end
	end
	return "Forever-EU"
end

local function beginSniperEval()
	if type(ns.BeginEval) ~= "function" or type(ns.EndEval) ~= "function" then
		return false
	end
	local app = safeTable(ns.app)
	local bank = nil
	if app then
		if type(app.getUIPriceBank) == "function" then
			local ok, b = pcall(app.getUIPriceBank)
			if ok and type(b) == "table" then bank = b end
		elseif type(app.uiPriceBank) == "table" then
			bank = app.uiPriceBank
		end
	end
	ns.BeginEval(bank)
	return true
end

local function endSniperEval(active)
	if active and type(ns.EndEval) == "function" then
		ns.EndEval()
	end
end

local function isAHOpen()
	if SE.atAH then
		if not cacheTrack.ahEventsRegistered and syncSniperEvents then syncSniperEvents() end
		return true
	end
	local f = _G.AuctionHouseFrame or _G.AuctionFrame
	if safeTable(f) and type(f.IsShown) == "function" then
		local ok, shown = pcall(f.IsShown, f)
		if ok and safeBool(shown) == true then
			SE.atAH = true
			if not cacheTrack.ahEventsRegistered and syncSniperEvents then syncSniperEvents() end
			return true
		end
	end
	return false
end

local function isAHBusyForSniper(allowMarketScan)
	local ch = safeTable(ns.AHChannel)
	if ch and type(ch.IsBusy) == "function" then
		local ok, busy = pcall(ch.IsBusy, "sniper")
		if ok and safeBool(busy) == true then
			if allowMarketScan and type(ch.GetOwner) == "function" then
				local okO, own = pcall(ch.GetOwner)
				if okO and safeString(own) == "market_scan" then
					return false
				end
			end
			return true
		end
	end
	return false
end

local function resolveItemAuctionLotQty(itemID, info, auctionIDOverride)
	local ms = safeTable(ns.MarketScan)
	local cb = (ms and safeTable(ms.CartBuyer)) or safeTable(ns.CartBuyer)
	local fn = (cb and type(cb._ResolveItemAuctionLotQty) == "function" and cb._ResolveItemAuctionLotQty)
		or (ms and type(ms._ResolveItemAuctionLotQty) == "function" and ms._ResolveItemAuctionLotQty)
		or nil
	if fn then
		local ok, lotQty, bucketQty = pcall(fn, itemID, info, auctionIDOverride)
		local lq = ok and safeNumber(lotQty) or nil
		if lq and lq >= 1 then
			lq = math.floor(lq)
			local bq = safeNumber(bucketQty) or (safeTable(info) and safeNumber(info.quantity)) or lq
			bq = math.max(lq, math.floor(bq))
			return lq, bq
		end
	end
	local tbl = safeTable(info)
	local rawQty = math.max(1, math.floor((tbl and safeNumber(tbl.quantity)) or 1))
	local lotQty = rawQty
	local resolvedByAid = false
	local aid = safeNumber(auctionIDOverride or (tbl and tbl.auctionID))
	local ah = safeTable(_G.C_AuctionHouse)
	if lotQty > 1 and aid and aid > 0 and ah and type(ah.GetAuctionInfoByID) == "function" then
		local okA, aInfo = pcall(ah.GetAuctionInfoByID, aid)
		local aTbl = okA and safeTable(aInfo) or nil
		local aQty = aTbl and safeNumber(aTbl.quantity) or nil
		if aQty and aQty >= 1 then
			lotQty = math.min(lotQty, math.floor(aQty))
			resolvedByAid = true
		end
	end
	if lotQty > 1 then
		local id = safeNumber(itemID)
		if (not id or id <= 0) and tbl then
			local ik = safeTable(tbl.itemKey)
			id = (ik and safeNumber(ik.itemID)) or safeNumber(tbl.itemID)
		end
		local maxStack = nil
		local cItem = safeTable(_G.C_Item)
		if id and id > 0 and cItem and type(cItem.GetItemMaxStackSizeByID) == "function" then
			local okMS, msVal = pcall(cItem.GetItemMaxStackSizeByID, id)
			local msNum = okMS and safeNumber(msVal) or nil
			if msNum and msNum >= 1 then maxStack = math.floor(msNum) end
		end
		if not maxStack then
			local getInfo = (cItem and type(cItem.GetItemInfo) == "function" and cItem.GetItemInfo) or _G.GetItemInfo
			local query = (tbl and safeString(tbl.itemLink)) or id
			if type(getInfo) == "function" and query then
				local okGI, _, _, _, _, _, _, _, msVal = pcall(getInfo, query)
				local msNum = okGI and safeNumber(msVal) or nil
				if msNum and msNum >= 1 then maxStack = math.floor(msNum) end
			end
		end
		local totalOwners = tbl and (safeNumber(tbl.totalNumberOfOwners) or 0) or 0
		local ownersTbl = tbl and safeTable(tbl.owners) or nil
		local ownerCount = math.max(totalOwners, ownersTbl and #ownersTbl or 0)
		if maxStack then
			lotQty = math.min(lotQty, maxStack)
			if not resolvedByAid and lotQty > 1 and ownerCount > 1 then
				lotQty = math.max(1, math.min(lotQty, math.floor(rawQty / ownerCount)))
			end
		elseif ownerCount > 1 then
			lotQty = 1
		end
	end
	return math.max(1, lotQty), rawQty
end

local function seedCaptureAuctionInfo(auctionID, itemID, itemKey, itemLink, buyout, lotQty, rawInfo)
	local an = safeTable(ns.Analytics)
	local cap = an and safeTable(an.Capture)
	if not (cap and type(cap.CacheAuctionInfo) == "function") then return end
	local aid = safeNumber(auctionID)
	if not aid or aid <= 0 then return end
	local seedInfo = {}
	local rawTbl = safeTable(rawInfo)
	if rawTbl then
		for k, v in pairs(rawTbl) do
			seedInfo[k] = v
		end
	end
	seedInfo.auctionID = math.floor(aid)
	local id = safeNumber(itemID)
	if id and id > 0 then
		seedInfo.itemID = math.floor(id)
	end
	local fallbackKey = safeTable(itemKey) or safeTable(seedInfo.itemKey)
	if not fallbackKey and id and id > 0 then
		fallbackKey = { itemID = math.floor(id), itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	end
	seedInfo.itemKey = fallbackKey
	local lnk = safeString(itemLink)
	if lnk and lnk ~= "" and seedInfo.itemLink == nil then
		seedInfo.itemLink = lnk
	end
	local bo = safeNumber(buyout)
	if bo and bo > 0 then
		seedInfo.buyoutAmount = math.floor(bo)
	end
	seedInfo.quantity = math.max(1, math.floor(safeNumber(lotQty) or 1))
	pcall(cap.CacheAuctionInfo, seedInfo, fallbackKey)
end

local function releaseSniperChannelIfIdle()
	if SE.purchase ~= nil then return end
	if SE.pendingCheck ~= nil and not SE.pendingCheck.usingMarketScan then return end
	if SE.scan.active and not SE.scan.usingMarketScan and SE.scan.phase == "drill" then return end
	local ch = safeTable(ns.AHChannel)
	if ch and type(ch.Release) == "function" then
		pcall(ch.Release, "sniper")
	end
end

local function isCartBuyerConfirming()
	local ch = safeTable(ns.AHChannel)
	if ch and type(ch.GetOwner) == "function" then
		local okO, owner = pcall(ch.GetOwner)
		local ownStr = okO and safeString(owner) or nil
		if ownStr == "cart_buyer" or ownStr == "ah_buy" then
			return true
		end
	end
	local buyEng = safeTable(ns.AHBuyEngine)
	if buyEng and type(buyEng.GetState) == "function" then
		local okB, bSt = pcall(buyEng.GetState)
		local bTbl = okB and safeTable(bSt) or nil
		if bTbl and (bTbl.quote ~= nil or bTbl.pendingItemBuy ~= nil) then
			return true
		end
	end
	local app = safeTable(ns.app)
	local cb = app and safeTable(app.cartBuyer)
	if cb and type(cb.IsPurchaseInFlight) == "function" then
		local okF, inFlight = pcall(cb.IsPurchaseInFlight)
		if okF and safeBool(inFlight) == true then
			return true
		end
	end
	if cb and type(cb.GetState) == "function" then
		local ok, st = pcall(cb.GetState)
		if ok then
			local stTbl = safeTable(st)
			if stTbl and (stTbl.pendingExternal ~= nil
				or stTbl.directBuy ~= nil
				or safeString(stTbl.step) == "awaiting_confirm") then
				return true
			end
		end
	end
	return false
end

local function isCartBuyerActive()
	if isCartBuyerConfirming() then
		return true
	end
	local app = safeTable(ns.app)
	local cb = app and safeTable(app.cartBuyer)
	if cb and type(cb.GetState) == "function" then
		local ok, st = pcall(cb.GetState)
		if ok then
			local stTbl = safeTable(st)
			if stTbl and (stTbl.pendingExternal ~= nil
				or stTbl.directBuy ~= nil
				or safeString(stTbl.step) == "awaiting_confirm") then
				return true
			end
			if stTbl and safeBool(stTbl.active) == true then
				local of = safeTable(app.orderFlow)
				if of then
					local ui = safeTable(app.ui)
					local modal = ui and safeTable(ui.cartBuyerModal)
					local modalVisible = true
					if modal and type(modal.IsShown) == "function" then
						local okShown, shown = pcall(modal.IsShown, modal)
						modalVisible = (safeBool(app._ahBuyingMode) == true) or (okShown and safeBool(shown) == true)
					end
					if not modalVisible then
						return false
					end
					if type(of.GetState) == "function" then
						local okOf, ofSt = pcall(of.GetState)
						local ofTbl = okOf and safeTable(ofSt) or nil
						local stage = ofTbl and safeString(ofTbl.activeStage) or nil
						if stage ~= nil and stage ~= "ah" then
							return false
						end
					end
				end
				return true
			end
		end
	end
	return false
end

local function acquireSniperChannel(kind)
	local ch = safeTable(ns.AHChannel)
	if ch and type(ch.TryAcquire) == "function" then
		local ok, acquired, err = pcall(ch.TryAcquire, "sniper", { kind = kind, preemptScan = true })
		if not ok then
			return false, "channel_error"
		end
		if acquired ~= true then
			if type(ch.GetOwner) == "function" then
				local okO, own = pcall(ch.GetOwner)
				if okO and safeString(own) == "cart_buyer" then
					return false, "cart_buyer_busy"
				end
			end
			return false, safeString(err) or "ah_busy"
		end
	end
	return true, nil
end

local function releaseSniperChannel()
	local ch = safeTable(ns.AHChannel)
	if ch and type(ch.Release) == "function" then
		pcall(ch.Release, "sniper")
	end
end

local function isThrottledReady()
	local ah = _G.C_AuctionHouse
	if not (safeTable(ah) and type(ah.IsThrottledMessageSystemReady) == "function") then
		notReadySince = nil
		return true
	end
	local ok, ready = pcall(ah.IsThrottledMessageSystemReady)
	local b = ok and safeBool(ready)
	if b ~= false then
		notReadySince = nil
		return true
	end
	local now = nowMono()
	if not notReadySince then
		notReadySince = now
		return false
	end
	if (now - notReadySince) >= SE.WEDGE_VALVE_SECONDS then
		notReadySince = nil
		return true
	end
	return false
end

local function priceSortSpec()
	local enum = _G.Enum
	if safeTable(enum) and safeTable(enum.AuctionHouseSortOrder)
		and enum.AuctionHouseSortOrder.Price ~= nil then
		return { { sortOrder = enum.AuctionHouseSortOrder.Price, reverseSort = false } }
	end
	return {}
end

local function readItemInfoSafe(query)
	if query == nil then return nil end
	local fn = (safeTable(_G.C_Item) and _G.C_Item.GetItemInfo) or _G.GetItemInfo
	if type(fn) ~= "function" then return nil end
	local ok, name, link, quality, _, _, _, _, maxStack, _, icon, sellPrice = pcall(fn, query)
	if not ok then return nil end
	local sName = safeString(name)
	if not sName then return nil end
	local sSell = safeNumber(sellPrice)
	local sStack = safeNumber(maxStack)
	return {
		name = sName,
		link = safeString(link),
		quality = safeNumber(quality),
		maxStack = sStack and math.max(1, math.floor(sStack)) or nil,
		icon = isReadable(icon) and icon or nil,
		sellPrice = sSell and math.max(0, math.floor(sSell)) or nil,
	}
end

local function isKnownNonCommodity(itemID, itemKey, cachedIsComm)
	if cachedIsComm == false then return true end
	if cachedIsComm == true then return false end
	-- Fast zero-miss local lookup via C_Item.GetItemInfoInstant before AH/GetItemInfo calls
	local cItem = safeTable(_G.C_Item)
	local instantFn = (cItem and cItem.GetItemInfoInstant) or _G.GetItemInfoInstant
	if type(instantFn) == "function" then
		local okInst, _, _, _, equipLoc, _, classID = pcall(instantFn, itemID)
		if okInst then
			local cid = safeNumber(classID)
			local eloc = safeString(equipLoc)
			if (eloc and eloc ~= "" and eloc ~= "INVTYPE_NON_EQUIP" and eloc ~= "INVTYPE_NON_EQUIP_IGNORE")
				or cid == 1 or cid == 2 or cid == 4 or cid == 11 or cid == 17 then
				return true
			end
		end
	end
	local ah = safeTable(_G.C_AuctionHouse)
	if ah and type(ah.GetItemKeyInfo) == "function" then
		local key = safeTable(itemKey)
		if not key then
			if type(ah.MakeItemKey) == "function" then
				local okK, k = pcall(ah.MakeItemKey, itemID, 0, 0, 0)
				if okK then key = safeTable(k) end
			end
			if not key then
				key = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
			end
		end
		local okI, info = pcall(ah.GetItemKeyInfo, key, true)
		local it = okI and safeTable(info) or nil
		if it then
			local ic = safeBool(it.isCommodity)
			if ic == false then return true end
			if ic == true then return false end
		end
	end
	local info = readItemInfoSafe(itemID)
	if info and info.maxStack ~= nil and info.maxStack == 1 then
		return true
	end
	return false
end

local function requestItemLoad(itemID)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return end
	if safeTable(_G.C_Item) and type(_G.C_Item.RequestLoadItemDataByID) == "function" then
		pcall(_G.C_Item.RequestLoadItemDataByID, id)
	elseif type(ns.RequestItemDataLoad) == "function" then
		pcall(ns.RequestItemDataLoad, id)
	end
end

local function getItemDisplayMeta(itemID, itemLink)
	local info = (itemLink and readItemInfoSafe(itemLink)) or readItemInfoSafe(itemID)
	if info then
		return info.name, info.icon, info.quality, info.link, info.sellPrice
	end
	local fallbackName = nil
	if type(ns.ItemName) == "function" then
		local ok, n = pcall(ns.ItemName, itemID)
		fallbackName = ok and safeString(n) or nil
	end
	return fallbackName or ("Item " .. tostring(itemID)), nil, nil, itemLink, nil
end

local function getBaseVendorSell(itemID)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil end
	if type(ns.GetVendorSellPrice) == "function" then
		local ok, v = pcall(ns.GetVendorSellPrice, id)
		local n = ok and safeNumber(v) or nil
		if n and n >= 0 then return math.floor(n) end
	end
	local info = readItemInfoSafe(id)
	if info and info.sellPrice ~= nil then
		return info.sellPrice
	end
	return nil
end

-- Verifies live vendor sell price for an itemLink first so scaled / random-suffix
-- BoEs are never mispriced by their base itemID. Falls back to base itemID only
-- when no itemLink is provided.
local function getLinkVerifiedVendorSell(itemID, itemLink, allowRequestLoad)
	local link = safeString(itemLink)
	if link and link ~= "" then
		local info = readItemInfoSafe(link)
		if info and info.sellPrice ~= nil then
			return info.sellPrice, true, false
		end
		-- Link exists but is not cached yet -> request load only when allowed; do NOT trust base ID.
		if allowRequestLoad ~= false then
			requestItemLoad(itemID)
			return nil, false, true
		end
		return nil, false, false
	end
	local base = getBaseVendorSell(itemID)
	if base ~= nil then
		return base, false, false
	end
	if allowRequestLoad ~= false then
		requestItemLoad(itemID)
		return nil, false, true
	end
	return nil, false, false
end

SE.GetLinkVerifiedVendorSell = getLinkVerifiedVendorSell
ns.GetLinkVerifiedVendorSell = getLinkVerifiedVendorSell

-- Track D helpers attached on SE (zero top-level locals added; SniperEngine stays at 143 topLoc).
SE._cdOut = {}
SE._UNLIMITED_NPC_CAPS = {
	[2686] = 50, -- Thunder Ale (50c unlimited innkeeper NPC vs 12.5s AH)
}

function SE._getLiveClientVendorSell(itemID)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil end
	if type(ns.SyncLiveVendorSell) == "function" then
		local ok, v = pcall(ns.SyncLiveVendorSell, id)
		local n = ok and safeNumber(v) or nil
		if n ~= nil and n >= 0 then
			return math.floor(n)
		end
		return nil
	end
	local info = readItemInfoSafe(id)
	if info and info.sellPrice ~= nil then
		return math.floor(info.sellPrice)
	end
	return nil
end

function SE._resolveVendorBuyCap(itemID)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil end
	local capC = nil
	if type(ns.FOREVER_VENDOR_CAP_C) == "table" then
		local fc = safeNumber(ns.FOREVER_VENDOR_CAP_C[id])
		if fc and fc > 0 then capC = math.floor(fc) end
	end
	local staticV = (type(ns.VENDOR_REAGENTS) == "table") and safeNumber(ns.VENDOR_REAGENTS[id]) or nil
	if type(ns.GetVendorBuyPrice) == "function" then
		local ok, vp = pcall(ns.GetVendorBuyPrice, id, staticV, false)
		local n = ok and safeNumber(vp) or nil
		if n and n > 0 then
			n = math.floor(n)
			if not capC or n < capC then capC = n end
		end
	elseif staticV and staticV > 0 then
		local n = math.floor(staticV)
		if not capC or n < capC then capC = n end
	end
	local extraCap = SE._UNLIMITED_NPC_CAPS[id]
	if extraCap and extraCap > 0 and (not capC or extraCap < capC) then
		capC = extraCap
	end
	return capC
end

function SE._resolveGapCraftGuard(itemID, econ, numAuctions)
	local cd = ns.CraftDefense
	if not cd or type(cd.GetItemMoatTier) ~= "function" then
		return false, nil, nil, 0, nil, false, nil
	end
	if type(ns.DE_MAT_INFO) == "table" and ns.DE_MAT_INFO[itemID] ~= nil then
		return false, nil, nil, 0, nil, false, nil
	end
	local mt, mm = cd.GetItemMoatTier(itemID)
	if mt == nil then
		return false, nil, nil, 0, nil, false, nil
	end
	local isLvl, lvlReason = false, nil
	if type(cd.ClassifyLevelingByproduct) == "function" then
		isLvl, lvlReason = cd.ClassifyLevelingByproduct(itemID, econ)
	end
	if lvlReason == "STRUCTURAL_RAW_UPCYCLE" then
		return false, nil, nil, 0, nil, false, nil
	end
	local isSkillDump = (mt < 3) and (isLvl == true) and (lvlReason ~= "HYBRID_MOAT_OVERRIDE")
	local normCraftC = nil
	local elasticCeilC = nil
	if type(cd.GetNormalizedCraftCost) == "function" then
		local ncc = cd.GetNormalizedCraftCost(itemID, econ, {
			role = "mid",
			allowSubCraft = true,
			out = SE._cdOut,
		})
		if type(ncc) == "number" and ncc > 0 then
			normCraftC = math.floor(ncc + 0.5)
			local mult = (type(cd.GetElasticCeilingMult) == "function")
				and cd.GetElasticCeilingMult(mt, mm or 0, numAuctions)
				or 0
			if mult and mult > 0 then
				elasticCeilC = math.floor(normCraftC * mult + 0.5)
			end
		end
	end
	local moatLabel = (cd.MOAT_TIER_LABELS and cd.MOAT_TIER_LABELS[mt]) or ("M" .. tostring(mt))
	return true, normCraftC, mt, mm or 0, moatLabel, isSkillDump, elasticCeilC
end

function SE._deEffMinProfit(unitPrice, minProfit, minRoiPct)
	local base = math.max(0, safeNumber(minProfit) or 0)
	local roi = safeNumber(minRoiPct) or 0
	if roi > 0 and unitPrice and unitPrice > 0 then
		local roiFloor = math.floor(unitPrice * (roi / 100) + 0.5)
		if roiFloor > base then return roiFloor end
	end
	return base
end

-------------------------------------------------------------------------------
-- Settings / Defaults (MerchantMasterDB.sniper)
-------------------------------------------------------------------------------

local function normalizeGapScope(value)
	local s = safeString(value)
	if s and VALID_GAP_SCOPES[s] then
		return s
	end
	return "all"
end

function SE.GetDefaults()
	local copy = {}
	for k, v in pairs(DEFAULTS) do
		copy[k] = v
	end
	return copy
end

function SE.GetSettings()
	local db = nil
	if type(ns.GetDB) == "function" then
		local ok, d = pcall(ns.GetDB)
		if ok then db = safeTable(d) end
	end
	if not db then
		db = safeTable(_G.MerchantMasterDB)
	end
	local tbl
	if db then
		if type(db.sniper) ~= "table" then
			db.sniper = {}
		end
		tbl = db.sniper
	else
		if not fallbackSettings then
			fallbackSettings = {}
		end
		tbl = fallbackSettings
	end
	if not tbl._foreverDefaultsV2 then
		if tbl.minGapPct == 20 then tbl.minGapPct = 15 end
		if tbl.minRoiPct == 25 then tbl.minRoiPct = 15 end
		if tbl.minProfitCopper == 100000 then tbl.minProfitCopper = 10000 end
		if tbl.maxShortlistItems == 250 then tbl.maxShortlistItems = 120 end
		tbl._foreverDefaultsV2 = true
	end
	for k, v in pairs(DEFAULTS) do
		local cur = tbl[k]
		local defType = type(v)
		if defType == "boolean" then
			if type(cur) ~= "boolean" then
				tbl[k] = v
			end
		elseif defType == "string" then
			local s = safeString(cur)
			if not s or s == "" then
				tbl[k] = v
			else
				tbl[k] = s
			end
		elseif defType == "number" then
			local n = safeNumber(cur)
			if not n or n < 0 then
				tbl[k] = v
			else
				tbl[k] = n
			end
		elseif cur == nil then
			tbl[k] = v
		end
	end
	if not VALID_GAP_SCOPES[safeString(tbl.gapScope) or ""] then
		tbl.gapScope = "all"
	end
	if not VALID_DE_QUALITIES[safeString(tbl.deQualityFilter) or ""] then
		tbl.deQualityFilter = "all"
	end
	if not VALID_RELIST_DURATIONS[tbl.relistDurationHours] then
		tbl.relistDurationHours = DEFAULTS.relistDurationHours
	end
	return tbl
end

function SE.SetOption(key, value)
	if DEFAULTS[key] == nil then return false end
	local settings = SE.GetSettings()
	if type(DEFAULTS[key]) == "boolean" then
		settings[key] = (value == true)
	elseif type(DEFAULTS[key]) == "string" then
		local s = safeString(value)
		if not s then return false end
		if key == "gapScope" and not VALID_GAP_SCOPES[s] then
			return false
		end
		if key == "deQualityFilter" and not VALID_DE_QUALITIES[s] then
			return false
		end
		settings[key] = s
	else
		local n = safeNumber(value)
		if not n or n < 0 then return false end
		if key == "relistDurationHours" and not VALID_RELIST_DURATIONS[n] then
			return false
		end
		settings[key] = n
	end
	SE.ClearDrillCache()
	notify("settings", { key = key, value = settings[key] })
	return true
end

function SE.SetListener(fn)
	uiListener = (type(fn) == "function") and fn or nil
end

-------------------------------------------------------------------------------
-- WoW Forever Exact Deposit & Dynamic Neutral AH Detection
-------------------------------------------------------------------------------

function SE.ResetNeutralCache()
	neutralCache = nil
end

local function detectNeutralAHRaw()
	-- 1. Live NPC auctioneer faction check while interacting at the AH
	if type(_G.UnitExists) == "function" and type(_G.UnitFactionGroup) == "function" then
		local okEx, exists = pcall(_G.UnitExists, "npc")
		if okEx and safeBool(exists) == true then
			local okNpc, npcFaction = pcall(_G.UnitFactionGroup, "npc")
			local okPlr, playerFaction = pcall(_G.UnitFactionGroup, "player")
			local nf = okNpc and safeString(npcFaction) or nil
			local pf = okPlr and safeString(playerFaction) or nil
			if nf == "Neutral" then
				return true
			elseif nf and pf and nf ~= "" and pf ~= "" then
				return nf ~= pf
			end
		end
	end
	-- 2. Fallback uiMapID check for Blackwater / Goblin hubs
	if safeTable(_G.C_Map) and type(_G.C_Map.GetBestMapForUnit) == "function" then
		local okMap, mapID = pcall(_G.C_Map.GetBestMapForUnit, "player")
		local mid = okMap and safeNumber(mapID) or nil
		if mid and NEUTRAL_AH_MAP_IDS[mid] then
			return true
		end
	end
	return false
end

function SE.IsNeutralAH(forceRefresh)
	if not forceRefresh and neutralCache ~= nil then
		return neutralCache
	end
	local detected = detectNeutralAHRaw()
	if isAHOpen() then
		neutralCache = detected
	end
	return detected
end

function SE.GetDynamicAuctionCut(forceRefresh)
	return SE.IsNeutralAH(forceRefresh) and SE.NEUTRAL_AH_CUT or SE.FACTION_AH_CUT
end

-- Exact WoW Forever deposit formula:
--   deposit = max(100, floor(vendorSell * qty * rate * hours / 200))
--   rate = 25 (Blackwater neutral: 25%/100%/300%) or 5 (faction: 5%/20%/60%)
--   hours = 2, 8, or 24 (defaults to 8)
function SE.GetForeverAuctionDeposit(vendorSellCopper, qty, durationHours, isNeutral)
	local sell = math.max(0, math.floor(safeNumber(vendorSellCopper) or 0))
	local count = math.max(1, math.floor(safeNumber(qty) or 1))
	local hours = safeNumber(durationHours)
	if not hours or not VALID_RELIST_DURATIONS[hours] then hours = 8 end
	local neutral
	if isNeutral ~= nil then
		neutral = (isNeutral == true)
	else
		neutral = SE.IsNeutralAH()
	end
	local rate = neutral and SE.FOREVER_NEUTRAL_DEPOSIT_RATE or SE.FOREVER_FACTION_DEPOSIT_RATE
	local raw = math.floor(sell * count * rate * hours / 200)
	return math.max(SE.FOREVER_MIN_DEPOSIT, raw)
end

ns.GetForeverAuctionDeposit = SE.GetForeverAuctionDeposit
ns.GetDynamicAuctionCut = SE.GetDynamicAuctionCut

-------------------------------------------------------------------------------
-- Snapshot Hydration & Multi-Source Valuation Helpers
-------------------------------------------------------------------------------

local function hydrateSnapshotItems(econOverride)
	local econ = activeEconomy(econOverride)
	if type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() then
		return nil, econ, nil
	end
	if type(ns.QueryLocalSnapshot) == "function" then
		-- Trigger Pricing.lua lazy chunk parse into ns.snapshotParsed[resolvedKey]
		pcall(ns.QueryLocalSnapshot, 2447, econ)
	end
	local parsedMap = safeTable(ns.snapshotParsed)
	if not parsedMap then return nil, econ, nil end

	local bucket = safeTable(parsedMap[econ])
	local resolvedKey = econ
	if not bucket then
		local lowerEcon = econ:lower()
		for k, v in pairs(parsedMap) do
			if type(k) == "string" and k:lower() == lowerEcon and safeTable(v) then
				bucket = v
				resolvedKey = k
				break
			end
		end
	end
	if not bucket then
		-- Fallback: if Pricing normalized econ to a single hydrated bucket, pick the first with items
		for k, v in pairs(parsedMap) do
			local vt = safeTable(v)
			if vt and safeTable(vt.items) then
				bucket = vt
				resolvedKey = k
				break
			end
		end
	end
	if not bucket or not safeTable(bucket.items) then
		return nil, resolvedKey, nil
	end
	return bucket.items, resolvedKey, safeTable(bucket.meta)
end

function SE.GetItemDemand(itemID, econOverride)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return 0, nil, nil, 0 end
	local econ = activeEconomy(econOverride)

	-- 1. Unified multi-source demand (on ns)
	if type(ns.GetMultiSourceDemand) == "function" then
		local ok, d = pcall(ns.GetMultiSourceDemand, id, econ)
		local dt = ok and safeTable(d) or nil
		if dt then
			local daily = safeNumber(dt.effectiveDailySold) or safeNumber(dt.dailySold)
			if daily and daily >= 0 then
				local confNum = safeNumber(dt.confidence)
				if confNum == nil then
					local confStr = safeString(dt.confidence)
					if confStr == "High" then
						confNum = 3
					elseif confStr == "Med" or confStr == "Medium" then
						confNum = 2
					elseif confStr == "Low" or confStr == "Emerging" or confStr == "Day 1" or confStr == "Building" then
						confNum = 1
					elseif confStr == "Collecting" or confStr == "None" then
						confNum = 0
					else
						confNum = safeNumber(dt.snapConfidence) or 0
					end
				end
				local srcStr = safeString(dt.displayScopeLabel) or safeString(dt.scopeLabel) or safeString(dt.demandSource)
				return daily, safeNumber(dt.saleRate), srcStr, confNum
			end
		end
	end

	-- 2. Snapshot hourly velocity (on ns.Pricing, obsHours >= 1 and confidence > 0 gate)
	local pricing = safeTable(ns.Pricing)
	if pricing and type(pricing.GetItemSnapshotVelocity) == "function" then
		local ok, vel = pcall(pricing.GetItemSnapshotVelocity, id, econ)
		local vt = ok and safeTable(vel) or nil
		if vt then
			local obs = safeNumber(vt.obsHours) or 0
			local conf = safeNumber(vt.confidence)
			local est = safeNumber(vt.estDailySold)
			if obs >= 1 and (conf == nil or conf > 0) and est and est >= 0 then
				return est, nil, safeString(vt.source) or "snapshot_vel", conf or 0
			end
		end
	end

	-- 3. Live AH local scan velocity fallback (requires >= 2 scan pairs, >= 15m span)
	local ms = safeTable(ns.MarketScan)
	if ms and type(ms.GetLocalVelocity) == "function" then
		local ok, vel = pcall(ms.GetLocalVelocity, id, econ)
		local vt = ok and safeTable(vel) or nil
		if vt then
			local pairsCount = safeNumber(vt.scanPairs) or 0
			local est = safeNumber(vt.clearsPerDay)
			if pairsCount >= 2 and est and est >= 0 then
				local confStr = safeString(vt.confidence)
				local confNum = (confStr == "High" and 3) or (confStr == "Med" and 2) or 1
				return est, nil, "Local", confNum
			end
		end
	end

	return 0, nil, nil, 0
end

local function resolveCurrentScanExcludeTs(itemID, econ, opts)
	local ot = safeTable(opts)
	if ot then
		local explicit = safeNumber(ot.currentScanAt) or safeNumber(ot.excludeTimestamp)
		if explicit and explicit > 0 then
			return explicit
		end
	end
	local db = safeTable(_G.MerchantMasterDB)
	local ahRoot = db and safeTable(db.ahPrices)
	local ahEcon = ahRoot and safeTable(ahRoot[econ])
	if not ahEcon then return nil end
	local scannedAt = safeNumber(ahEcon._scannedAt)
	local itemRec = safeTable(ahEcon[itemID])
	local itemAt = itemRec and safeNumber(itemRec.at) or nil
	if scannedAt and scannedAt > 0 and itemAt and itemAt > 0 then
		return math.max(scannedAt, itemAt)
	end
	if itemAt and itemAt > 0 then return itemAt end
	if scannedAt and scannedAt > 0 then return scannedAt end
	return nil
end

local function collectPriorLiveHistoryPrices(itemID, econ, excludeTs)
	local db = safeTable(_G.MerchantMasterDB)
	if not db then return nil end
	local ms = safeTable(ns.MarketScan)
	local prices = {}
	local seenTs = {}
	local seenDays = {}

	local histRoot = safeTable(db.ahHistory)
	local histEcon = histRoot and safeTable(histRoot[econ])
	local rawHist = histEcon and histEcon[itemID]
	local ring = nil
	if rawHist ~= nil then
		if ms and type(ms.ReadHistory) == "function" then
			local ok, decoded = pcall(ms.ReadHistory, rawHist)
			if ok then ring = safeTable(decoded) end
		else
			ring = safeTable(rawHist)
		end
	end
	if ring then
		for i = 1, #ring do
			local e = safeTable(ring[i])
			if e then
				local t = safeNumber(e.t)
				local p = safeNumber(e.p)
				if t and t > 0 and p and p > 0 then
					if (not excludeTs or t < excludeTs) and not seenTs[t] then
						seenTs[t] = true
						seenDays[math.floor(t / 86400)] = true
						prices[#prices + 1] = p
					end
				end
			end
		end
	end

	local dailyRoot = safeTable(db.ahDaily)
	local dailyEcon = dailyRoot and safeTable(dailyRoot[econ])
	local rawDaily = dailyEcon and dailyEcon[itemID]
	local buckets = nil
	if rawDaily ~= nil then
		if ms and type(ms.ReadDaily) == "function" then
			local ok, decoded = pcall(ms.ReadDaily, rawDaily)
			if ok then buckets = safeTable(decoded) end
		else
			buckets = safeTable(rawDaily)
		end
	end
	if buckets then
		for i = 1, #buckets do
			local b = safeTable(buckets[i])
			if b then
				local bDay = safeNumber(b.d)
				local bt = safeNumber(b.at) or (bDay and bDay * 86400 or nil)
				local bp = safeNumber(b.lastP) or safeNumber(b.minP) or safeNumber(b.obsP)
				local dayKey = bDay or (bt and math.floor(bt / 86400) or nil)
				if bp and bp > 0 then
					local excluded = (excludeTs ~= nil and bt ~= nil and bt >= excludeTs)
					local dupTs = (bt ~= nil and seenTs[bt] == true)
					local dupDay = (dayKey ~= nil and seenDays[dayKey] == true)
					if not excluded and not dupTs and not dupDay then
						if bt then seenTs[bt] = true end
						if dayKey then seenDays[dayKey] = true end
						prices[#prices + 1] = bp
					end
				end
			end
		end
	end

	return prices
end

local function computeLiveHistoryReference(itemID, econ, opts)
	local excludeTs = resolveCurrentScanExcludeTs(itemID, econ, opts)
	local prices = collectPriorLiveHistoryPrices(itemID, econ, excludeTs)
	if not prices or #prices < 2 then
		return nil, nil
	end
	table.sort(prices)
	local n = #prices
	local medianUnit
	if (n % 2) == 1 then
		medianUnit = prices[(n + 1) / 2]
	else
		medianUnit = (prices[n / 2] + prices[(n / 2) + 1]) / 2
	end
	if not medianUnit or medianUnit <= 0 then
		return nil, nil
	end
	return math.floor(medianUnit + 0.5), "live_history"
end

local function hasSufficientLocalHistory(econ)
	local db = safeTable(_G.MerchantMasterDB)
	if not db or type(econ) ~= "string" or econ == "" then return false end
	local seenIDs = nil
	local histRoot = safeTable(db.ahHistory)
	local histEcon = histRoot and safeTable(histRoot[econ])
	if histEcon then
		seenIDs = {}
		for idKey in pairs(histEcon) do
			local id = safeNumber(idKey)
			if id and id > 0 then
				id = math.floor(id)
				if not seenIDs[id] then
					seenIDs[id] = true
					local excludeTs = resolveCurrentScanExcludeTs(id, econ, nil)
					local prices = collectPriorLiveHistoryPrices(id, econ, excludeTs)
					if prices and #prices >= 2 then
						return true
					end
				end
			end
		end
	end
	local dailyRoot = safeTable(db.ahDaily)
	local dailyEcon = dailyRoot and safeTable(dailyRoot[econ])
	if dailyEcon then
		for idKey in pairs(dailyEcon) do
			local id = safeNumber(idKey)
			if id and id > 0 then
				id = math.floor(id)
				if not (seenIDs and seenIDs[id]) then
					if seenIDs then seenIDs[id] = true end
					local excludeTs = resolveCurrentScanExcludeTs(id, econ, nil)
					local prices = collectPriorLiveHistoryPrices(id, econ, excludeTs)
					if prices and #prices >= 2 then
						return true
					end
				end
			end
		end
	end
	return false
end

function SE.GetReferencePrice(itemID, econOverride, opts)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil, nil end
	if safeTable(opts) then
		local ov = safeNumber(opts.refPrice)
		if ov and ov > 0 then
			return math.floor(ov), "override"
		end
	end

	local econ = activeEconomy(econOverride)

	local snapMV, snapHist, snapMin = nil, nil, nil
	if type(ns.QueryLocalSnapshot) == "function" then
		local ok, price, rec = pcall(ns.QueryLocalSnapshot, id, econ)
		if ok then
			local rt = safeTable(rec)
			if rt then
				snapMV = safeNumber(rt.marketValue)
				snapHist = safeNumber(rt.historical)
				snapMin = safeNumber(rt.minBuyout)
			end
			if not snapMin then
				snapMin = safeNumber(price)
			end
		end
	end

	local rawAnchor = nil
	local rawSource = nil
	if snapMV and snapMV > 0 then
		if snapHist and snapHist > 0 then
			local histCap = math.floor(snapHist * 1.25 + 0.5)
			if snapMV <= histCap then
				rawAnchor = math.floor(snapMV)
				rawSource = "snapshot_mv"
			else
				rawAnchor = histCap
				rawSource = "snapshot_hist_cap"
			end
		else
			rawAnchor = math.floor(snapMV)
			rawSource = "snapshot_mv"
		end
	elseif snapHist and snapHist > 0 then
		rawAnchor = math.floor(snapHist)
		rawSource = "snapshot_hist"
	elseif snapMin and snapMin > 0 then
		rawAnchor = math.floor(snapMin)
		rawSource = "snapshot_min"
	end

	if not rawAnchor or rawAnchor <= 0 then
		if type(ns.GetItemMarketValue7d) == "function" then
			local v7 = ns.GetItemMarketValue7d(id, econ)
			if safeNumber(v7) and v7 > 0 then
				rawAnchor = math.floor(v7)
				rawSource = "market_value_7d"
			end
		end
		if not rawAnchor or rawAnchor <= 0 then
			rawAnchor, rawSource = computeLiveHistoryReference(id, econ, opts)
		end
	end

	if not rawAnchor or rawAnchor <= 0 then
		return nil, nil
	end

	if type(ns.GetConservativeSaleUnitPrice) == "function" then
		local ok, capped, wasCapped, capSrc = pcall(ns.GetConservativeSaleUnitPrice, id, rawAnchor, econ)
		local cn = ok and safeNumber(capped) or nil
		if cn and cn > 0 then
			if safeBool(wasCapped) == true then
				return math.floor(cn), safeString(capSrc) or "conservative_cap"
			end
			return math.floor(cn), rawSource
		end
	end

	return rawAnchor, rawSource
end

-------------------------------------------------------------------------------
-- Gap Sniper Shortlist Builder (Fast Sellers First)
-------------------------------------------------------------------------------

-- Returns canonical signature for an itemKey:
--   "id:ilvl:suf:pet" when any variant field is non-zero (supports negative Classic suffixes),
--   or integer itemID for base 0:0:0 keys (preserves SE.browseCache[itemID] compatibility).
local function buildGapDrillFilterSig(econ, opts)
	local o = safeTable(opts) or {}
	local settings = SE.GetSettings()
	local effEcon = activeEconomy(econ or o.econ)
	local isNeutral = (o.isNeutral ~= nil) and (o.isNeutral == true) or (o.isNeutral == nil and SE.IsNeutralAH())
	local minDailySales = safeNumber(o.minDailySales)
	if minDailySales == nil then minDailySales = settings.minDailySales or 0 end
	local minQuality = safeNumber(o.minQuality)
	if minQuality == nil then minQuality = settings.minQuality or 0 end
	local sig = tostring(effEcon) .. "|" .. (isNeutral and "N" or "F")
		.. "|" .. tostring(o.gapScope or settings.gapScope or "all")
		.. "|" .. tostring(safeNumber(o.minGapPct) or settings.minGapPct or 0)
		.. "|" .. tostring(safeNumber(o.minRoiPct) or settings.minRoiPct or 0)
		.. "|" .. tostring(safeNumber(o.minProfitCopper) or settings.minProfitCopper or 0)
		.. "|" .. tostring(safeNumber(o.minQty) or settings.minQty or 0)
		.. "|" .. tostring(safeNumber(o.itemMinQty) or 1)
		.. "|" .. tostring(safeNumber(o.maxQty) or settings.maxQty or 0)
		.. "|" .. tostring(safeNumber(o.maxSpend) or safeNumber(o.maxSpendCopper) or settings.maxSpendCopper or 0)
		.. "|" .. tostring(minDailySales)
		.. "|" .. tostring(minQuality)
		.. "|" .. tostring(safeNumber(o.relistDurationHours) or settings.relistDurationHours or 24)
		.. "|" .. tostring(safeNumber(o.depositCapPct) or settings.depositCapPct or 0)
		.. "|" .. ((((o.guardCraftFeeder ~= nil) and (o.guardCraftFeeder == true)) or (o.guardCraftFeeder == nil and settings.guardCraftFeeder ~= false)) and "CG1" or "CG0")
	return effEcon, isNeutral, sig
end

local function makeItemKeySignature(itemID, itemKey)
	local kt = safeTable(itemKey)
	local id = safeNumber(itemID) or (kt and safeNumber(kt.itemID))
	if not id or id <= 0 then return nil end
	id = math.floor(id)
	if kt then
		local ilvl = math.floor(safeNumber(kt.itemLevel) or 0)
		local suf = math.floor(safeNumber(kt.itemSuffix) or 0)
		local pet = math.floor(safeNumber(kt.battlePetSpeciesID) or 0)
		if ilvl ~= 0 or suf ~= 0 or pet ~= 0 then
			return string.format("%d:%d:%d:%d", id, ilvl, suf, pet)
		end
	end
	return id
end

function SE.BuildGapShortlist(opts)
	opts = safeTable(opts) or {}
	local settings = SE.GetSettings()
	local econ = activeEconomy(opts.econ)
	local now = nowMono()

	local minDailySales = safeNumber(opts.minDailySales)
	if minDailySales == nil then minDailySales = settings.minDailySales end
	local buyCeilingPct = safeNumber(opts.buyCeilingPct)
	if buyCeilingPct == nil then buyCeilingPct = settings.buyCeilingPct end
	local minGapPct = safeNumber(opts.minGapPct)
	if minGapPct == nil then minGapPct = settings.minGapPct end
	local minRoiPct = safeNumber(opts.minRoiPct)
	if minRoiPct == nil then minRoiPct = settings.minRoiPct end
	local minProfitCopper = safeNumber(opts.minProfitCopper)
	if minProfitCopper == nil then minProfitCopper = safeNumber(opts.minProfit) end
	if minProfitCopper == nil then minProfitCopper = settings.minProfitCopper end
	minProfitCopper = math.max(0, math.floor(minProfitCopper or 0))
	local minQty = safeNumber(opts.minQty)
	if minQty == nil then minQty = settings.minQty end
	minQty = math.max(1, math.floor(minQty or 2))
	local itemMinQty = safeNumber(opts.itemMinQty)
	itemMinQty = math.max(1, math.floor(itemMinQty or 1))
	local maxQty = safeNumber(opts.maxQty)
	if maxQty == nil then maxQty = settings.maxQty end
	maxQty = math.max(0, math.floor(maxQty or 0))
	local maxBuyShareDailyPct = safeNumber(opts.maxBuyShareDailyPct)
	if maxBuyShareDailyPct == nil then maxBuyShareDailyPct = settings.maxBuyShareDailyPct end
	local minQuality = safeNumber(opts.minQuality)
	if minQuality == nil then minQuality = settings.minQuality end
	local maxItems = safeNumber(opts.maxItems)
	if maxItems == nil then maxItems = settings.maxShortlistItems or 120 end
	local scope = normalizeGapScope(opts.gapScope or opts.scope or settings.gapScope)
	local browseOnly = (opts.browseOnly == true)
	local forceRedrill = (opts.forceRedrill == true)
	local minUpdatedAt = safeNumber(opts.minUpdatedAt)

	local isNeutral
	if opts.isNeutral ~= nil then
		isNeutral = (opts.isNeutral == true)
	else
		isNeutral = SE.IsNeutralAH()
	end
	local ahCutRate = safeNumber(opts.ahCut)
	if ahCutRate == nil then
		ahCutRate = isNeutral and SE.NEUTRAL_AH_CUT or SE.FACTION_AH_CUT
	end

	-- Spend budget (matching EvaluateCommodityGap / EvaluateItemGap)
	local maxSpend = safeNumber(opts.maxSpend)
	if maxSpend == nil then maxSpend = safeNumber(opts.maxSpendCopper) end
	if maxSpend == nil then maxSpend = settings.maxSpendCopper end
	local effMaxSpend = (maxSpend and maxSpend > 0) and math.floor(maxSpend) or math.huge
	if opts.ignorePlayerGold ~= true then
		local playerMoney = getPlayerMoney()
		if playerMoney ~= nil then
			effMaxSpend = math.min(effMaxSpend, math.max(0, math.floor(playerMoney)))
		end
	end
	if effMaxSpend <= 0 then
		return {}
	end

	local evalActive = beginSniperEval()

	-- Exact mathematical Stage 1 ceiling in floating point (avoid premature whole-% floor pruning)
	local gapCeilRatio = 1 / (1 + math.max(0, minGapPct or 0) / 100)
	local roiCeilRatio = (1 - ahCutRate) / (1 + math.max(0, minRoiPct or 0) / 100)
	local effCeilingRatio = math.max(0.01, math.min((buyCeilingPct or 100) / 100, gapCeilRatio, roiCeilRatio))

	local fastFirst
	if opts.fastSellersFirst ~= nil then
		fastFirst = (opts.fastSellersFirst == true)
	else
		fastFirst = (settings.fastSellersFirst ~= false)
	end

	local merged = {}
	local snapItems = nil

	-- 1. Seed from hydrated snapshot items (skipped when browseOnly=true after a full live sweep)
	if not browseOnly then
		snapItems = hydrateSnapshotItems(econ)
		if snapItems then
			for idKey, rec in pairs(snapItems) do
				local id = safeNumber(idKey)
				local rt = safeTable(rec)
				if id and id > 0 and rt then
					local minP = safeNumber(rt.minBuyout)
					local snapQty = safeNumber(rt.qty) or 0
					if minP and minP > 0 and snapQty > 0 then
						local sig = math.floor(id)
						merged[sig] = {
							sig = sig,
							itemID = sig,
							minPrice = math.floor(minP),
							totalQuantity = snapQty,
							updatedAt = safeNumber(rt.updatedAt) or 0,
							source = "Snapshot",
						}
					end
				end
			end
		end
		local db = safeTable(_G.MerchantMasterDB)
		local ahRoot = db and safeTable(db.ahPrices)
		local ahEcon = ahRoot and safeTable(ahRoot[econ])
		if ahEcon then
			for idKey, rawRec in pairs(ahEcon) do
				local id = type(idKey) == "number" and safeNumber(idKey) or nil
				local ahRec = id and id > 0 and safeTable(rawRec) or nil
				if ahRec then
					local ahAt = safeNumber(ahRec.at) or 0
					local cur = merged[id]
					local snapAt = cur and (cur.updatedAt or 0) or 0
					if cur == nil or ahAt > snapAt then
						if ahRec.absent == true or not safeNumber(ahRec.price) or ahRec.price <= 0 or (safeNumber(ahRec.qty) or 0) <= 0 then
							if cur ~= nil and ahAt > snapAt then
								merged[id] = nil
							end
						else
							merged[id] = {
								sig = id,
								itemID = id,
								minPrice = math.floor(ahRec.price),
								totalQuantity = safeNumber(ahRec.qty) or 1,
								updatedAt = ahAt,
								source = "Live AH",
							}
						end
					end
				end
			end
		end
	end

	-- 2. Overlay live Browse rows for the active economy (keyed by full itemKey signature)
	for _, brow in pairs(SE.browseCache) do
		local bt = safeTable(brow)
		if bt then
			local bEcon = safeString(bt.economy)
			local econMatch = (bEcon == nil) or (bEcon == econ)
			local updatedAt = safeNumber(bt.updatedAt)
			local freshMatch = (minUpdatedAt == nil) or (updatedAt ~= nil and updatedAt >= minUpdatedAt)
			local id = safeNumber(bt.itemID)
			local minP = safeNumber(bt.minPrice)
			if econMatch and freshMatch and id and id > 0 and minP and minP > 0 then
				local sig = makeItemKeySignature(id, bt.itemKey)
				if sig ~= nil then
					merged[sig] = {
						sig = sig,
						itemID = math.floor(id),
						minPrice = math.floor(minP),
						totalQuantity = safeNumber(bt.totalQuantity) or 0,
						quality = safeNumber(bt.quality),
						isCommodity = safeBool(bt.isCommodity),
						itemKey = bt.itemKey,
						itemLink = bt.itemLink,
						source = "Browse",
					}
				end
			end
		end
	end

	-- Memoize demand & reference price by itemID within this pass (M3)
	local demandCache = {}
	local refCache = {}
	local shortlist = {}
	local reusedDeals = {}
	local totalCandidates = 0
	local passedPreGates = 0
	local demandChecked = 0
	local demandDataCount = 0
	local refChecked = 0
	local refFound = 0
	local hasSnapshots = (snapItems ~= nil)
		or (type(ns.HasSnapshots) == "function" and ns.HasSnapshots(econ) == true)
		or (browseOnly and hydrateSnapshotItems(econ) ~= nil)
	local refOpts = (opts.currentScanAt or opts.excludeTimestamp)
		and { currentScanAt = opts.currentScanAt, excludeTimestamp = opts.excludeTimestamp }
		or nil
	local drillEcon, drillIsNeutral, drillFilterSig = buildGapDrillFilterSig(econ, opts)

	for sig, cand in pairs(merged) do
		totalCandidates = totalCandidates + 1
		local id = cand.itemID
		local totalQty = cand.totalQuantity or 0
		local keep = true

		-- Pure-Lua O(1) gates BEFORE any WoW C-API calls (B2, M2, M3):
		-- 1) Unaffordable single unit
		if effMaxSpend < math.huge and cand.minPrice > effMaxSpend then
			keep = false
		end

		-- 2) Universal impossible-cliff gate (a 2-tier cliff requires at least 2 total units)
		if keep and totalQty > 0 and totalQty < 2 then
			keep = false
		end

		-- 3) Known quality below minQuality
		if keep and cand.quality ~= nil and minQuality > 0 and cand.quality < minQuality then
			keep = false
		end

		-- 4) M2 Differential Browse delta-memoization (skip unchanged order book drilled < 120s ago under same econ/neutral/filters)
		if keep and not forceRedrill then
			local dc = SE.drillCache[sig]
			if dc and dc.minPrice == cand.minPrice and dc.totalQuantity == totalQty
				and dc.econ == drillEcon and dc.isNeutral == drillIsNeutral and dc.filterSig == drillFilterSig
				and (now - dc.drilledAt) < SE.DRILL_CACHE_TTL then
				if dc.deal then
					reusedDeals[#reusedDeals + 1] = dc.deal
				end
				keep = false
			end
		end

		if keep then
			passedPreGates = passedPreGates + 1
		end

		-- 5) Memoized demand gate (pure Lua)
		local dailySold, saleRate, demandSrc
		if keep then
			demandChecked = demandChecked + 1
			local dRec = demandCache[id]
			if dRec == nil then
				local ds, sr, dsrc = SE.GetItemDemand(id, econ)
				dRec = { ds, sr, dsrc }
				demandCache[id] = dRec
			end
			dailySold, saleRate, demandSrc = dRec[1], dRec[2], dRec[3]
			if demandSrc ~= nil or (dailySold and dailySold > 0) then
				demandDataCount = demandDataCount + 1
			end
			if dailySold < minDailySales then
				keep = false
			end
		end

		-- 6) Memoized reference price & exact tightened ceiling gate (pure Lua)
		local refPrice, refSrc, maxNetUnit
		if keep then
			refChecked = refChecked + 1
			local rRec = refCache[id]
			if rRec == nil then
				local rp, rsrc = SE.GetReferencePrice(id, econ, refOpts)
				if rp and rp > 0 then
					rRec = { rp, rsrc }
				else
					rRec = false
				end
				refCache[id] = rRec
			end
			if not rRec then
				keep = false
			else
				refFound = refFound + 1
				refPrice, refSrc = rRec[1], rRec[2]
				local effRef = refPrice
				local vendorCapC = SE._resolveVendorBuyCap(id)
				if vendorCapC and vendorCapC > 0 then
					if cand.minPrice >= math.floor(vendorCapC * 0.90 + 0.5) then
						keep = false
					else
						effRef = math.min(effRef, math.floor(vendorCapC * 0.95 + 0.5))
					end
				end
				local guardCraft = (opts.guardCraftFeeder ~= nil) and (opts.guardCraftFeeder == true)
					or (opts.guardCraftFeeder == nil and settings.guardCraftFeeder ~= false)
				if keep and guardCraft then
					local isCrafted, _, _, _, _, isLvl, elasticCeilC = SE._resolveGapCraftGuard(id, econ, totalQty)
					if isCrafted then
						if isLvl then
							keep = false
						elseif elasticCeilC and elasticCeilC > 0 then
							effRef = math.min(effRef, elasticCeilC)
							if cand.minPrice >= elasticCeilC then
								keep = false
							end
						end
					end
				end
				if keep then
					local ceiling = math.floor(effRef * effCeilingRatio + 1e-9)
					maxNetUnit = math.floor(effRef * (1 - ahCutRate))
					if cand.minPrice > ceiling or maxNetUnit <= cand.minPrice then
						keep = false
					end
				end
			end
		end

		-- 7) Classification, scope, quality, liquidity & exact upper-bound total profit (B2, M3)
		if keep then
			local nonComm = isKnownNonCommodity(id, cand.itemKey, cand.isCommodity)
			local isComm = not nonComm
			local scopeOk
			if scope == "commodities" then
				scopeOk = isComm
			elseif scope == "items" then
				scopeOk = nonComm
			else
				scopeOk = true
			end

			local quality = cand.quality
			if scopeOk and quality == nil and minQuality > 0 then
				local info = readItemInfoSafe(cand.itemLink or id)
				if info then quality = info.quality end
			end
			local qualityOk = scopeOk and ((minQuality <= 0) or (quality == nil) or (quality >= minQuality))

			if qualityOk then
				local reqMinQty = isComm and minQty or itemMinQty
				local cliffOk = (totalQty <= 0) or (totalQty >= (isComm and (minQty + 1) or math.max(2, itemMinQty + 1)))

				local effMaxQty = (maxQty > 0) and maxQty or math.huge
				local liqOk = true
				if cliffOk and maxBuyShareDailyPct and maxBuyShareDailyPct > 0 and dailySold and dailySold > 0 then
					if isComm then
						local liqCap = math.floor(dailySold * (maxBuyShareDailyPct / 100))
						if liqCap < minQty then
							liqOk = false
						else
							effMaxQty = math.min(effMaxQty, liqCap)
						end
					else
						local liqCap = math.max(1, math.floor(dailySold * (maxBuyShareDailyPct / 100) + 0.5))
						effMaxQty = math.min(effMaxQty, liqCap)
					end
				end

				if cliffOk and liqOk then
					local maxAvail = (totalQty > 0) and (totalQty - 1) or effMaxQty
					local maxAfford = (effMaxSpend < math.huge) and math.floor(effMaxSpend / cand.minPrice) or maxAvail
					local maxBuyable = math.min(maxAvail, effMaxQty, maxAfford)
					local profitOk = (maxBuyable > 0) and (maxBuyable >= reqMinQty)
					if profitOk and maxBuyable < math.huge then
						if (maxBuyable * (maxNetUnit - cand.minPrice)) < minProfitCopper then
							profitOk = false
						end
					end

					if profitOk then
						local ratioPct = (cand.minPrice / refPrice) * 100
						local discountPct = math.max(0, 100 - ratioPct)
						local priorityScore = discountPct * math.max(0.1, dailySold)
						shortlist[#shortlist + 1] = {
							sig = sig,
							itemID = id,
							minPrice = cand.minPrice,
							refPrice = refPrice,
							refSource = refSrc,
							ratioPct = ratioPct,
							discountPct = discountPct,
							priorityScore = priorityScore,
							dailySold = dailySold,
							saleRate = saleRate,
							demandSource = demandSrc,
							totalQuantity = totalQty,
							quality = quality,
							isCommodity = isComm,
							itemKey = cand.itemKey,
							itemLink = cand.itemLink,
							source = cand.source,
						}
					end
				end
			end
		end
	end

	table.sort(shortlist, function(a, b)
		if fastFirst then
			if a.priorityScore ~= b.priorityScore then return a.priorityScore > b.priorityScore end
			if a.discountPct ~= b.discountPct then return a.discountPct > b.discountPct end
			if a.dailySold ~= b.dailySold then return a.dailySold > b.dailySold end
		else
			if a.discountPct ~= b.discountPct then return a.discountPct > b.discountPct end
			if a.dailySold ~= b.dailySold then return a.dailySold > b.dailySold end
		end
		if a.itemID ~= b.itemID then return a.itemID < b.itemID end
		return tostring(a.sig) < tostring(b.sig)
	end)

	if maxItems and maxItems > 0 and #shortlist > maxItems then
		for i = #shortlist, maxItems + 1, -1 do
			shortlist[i] = nil
		end
	end

	if #shortlist == 0 and #reusedDeals == 0 and not hasSnapshots then
		local coldDemand = (minDailySales > 0 and demandChecked > 0 and demandDataCount == 0)
		local coldRefs = (refChecked > 0 and refFound == 0)
		local coldStart = coldDemand or coldRefs or ((passedPreGates == 0) and not hasSufficientLocalHistory(econ))
		if coldStart then
			shortlist.rows = {}
			shortlist.reason = "insufficient_live_history"
			shortlist.scannedCandidates = totalCandidates
			shortlist.refFound = refFound
			shortlist.demandDataCount = demandDataCount
			endSniperEval(evalActive)
			return shortlist, reusedDeals, {
				rows = shortlist.rows,
				reason = "insufficient_live_history",
				scannedCandidates = totalCandidates,
				refFound = refFound,
				demandDataCount = demandDataCount,
			}
		end
	end

	endSniperEval(evalActive)
	return shortlist, reusedDeals
end

-------------------------------------------------------------------------------
-- Gap Sniper Evaluator (Multi-Tier Cliff, Resale Cap, Liquidity Cap & Ladder)
-------------------------------------------------------------------------------

local function normalizeTiers(tiers)
	local tTbl = safeTable(tiers)
	if not tTbl then return {} end
	local out = {}
	local needsSort = false
	local prevPrice = 0
	for i = 1, #tTbl do
		local row = safeTable(tTbl[i])
		if row then
			local up = safeNumber(row.unitPrice) or safeNumber(row.price)
			local qty = safeNumber(row.quantity) or safeNumber(row.qty)
			local ownerQty = safeNumber(row.numOwnerItems) or 0
			if up and up > 0 and qty and qty > 0 then
				local avail = math.floor(qty) - math.max(0, math.floor(ownerQty))
				if avail > 0 then
					local p = math.floor(up)
					if p < prevPrice then needsSort = true end
					prevPrice = p
					out[#out + 1] = {
						unitPrice = p,
						quantity = avail,
					}
				end
			end
		end
	end
	if needsSort then
		table.sort(out, function(a, b) return a.unitPrice < b.unitPrice end)
	end
	-- Coalesce adjacent identical prices so cliff detection never treats same-price splits as a gap
	local merged = {}
	for i = 1, #out do
		local cur = out[i]
		local last = merged[#merged]
		if last and last.unitPrice == cur.unitPrice then
			last.quantity = last.quantity + cur.quantity
		else
			merged[#merged + 1] = { unitPrice = cur.unitPrice, quantity = cur.quantity }
		end
	end
	return merged
end

function SE.EvaluateCommodityGap(itemID, tiers, opts)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil end

	local norm = normalizeTiers(tiers)
	if #norm < 2 then
		-- Need at least 2 distinct price tiers to prove an observable price cliff
		return nil
	end

	opts = safeTable(opts) or {}
	local settings = SE.GetSettings()
	local econ = activeEconomy(opts.econ)

	local minQty = safeNumber(opts.minQty)
	if minQty == nil then minQty = settings.minQty end
	minQty = math.max(1, math.floor(minQty or 2))

	local maxQty = safeNumber(opts.maxQty)
	if maxQty == nil then maxQty = settings.maxQty end
	maxQty = math.max(0, math.floor(maxQty or 0))

	local minGapPct = safeNumber(opts.minGapPct)
	if minGapPct == nil then minGapPct = settings.minGapPct end

	local minRoiPct = safeNumber(opts.minRoiPct)
	if minRoiPct == nil then minRoiPct = settings.minRoiPct end

	local minProfitCopper = safeNumber(opts.minProfitCopper)
	if minProfitCopper == nil then minProfitCopper = safeNumber(opts.minProfit) end
	if minProfitCopper == nil then minProfitCopper = settings.minProfitCopper end

	local maxBuyShareDailyPct = safeNumber(opts.maxBuyShareDailyPct)
	if maxBuyShareDailyPct == nil then maxBuyShareDailyPct = settings.maxBuyShareDailyPct end

	local buyCeilingPct = safeNumber(opts.buyCeilingPct)
	if buyCeilingPct == nil then buyCeilingPct = settings.buyCeilingPct end

	local durationHours = safeNumber(opts.relistDurationHours) or safeNumber(opts.durationHours) or settings.relistDurationHours or 8

	local isNeutral
	if opts.isNeutral ~= nil then
		isNeutral = (opts.isNeutral == true)
	else
		isNeutral = SE.IsNeutralAH()
	end
	local ahCutRate = safeNumber(opts.ahCut)
	if ahCutRate == nil then
		ahCutRate = isNeutral and SE.NEUTRAL_AH_CUT or SE.FACTION_AH_CUT
	end

	-- Spend budget
	local maxSpend = safeNumber(opts.maxSpend)
	if maxSpend == nil then maxSpend = safeNumber(opts.maxSpendCopper) end
	if maxSpend == nil then maxSpend = settings.maxSpendCopper end
	local effMaxSpend = (maxSpend and maxSpend > 0) and math.floor(maxSpend) or math.huge
	if opts.ignorePlayerGold ~= true then
		local playerMoney = getPlayerMoney()
		if playerMoney ~= nil then
			effMaxSpend = math.min(effMaxSpend, math.max(0, math.floor(playerMoney)))
		end
	end
	if effMaxSpend <= 0 then return nil end

	-- Reference valuation & demand
	local refPrice, refSource = SE.GetReferencePrice(id, econ, opts)
	local dailySold = safeNumber(opts.dailySold)
	if dailySold == nil then
		dailySold = SE.GetItemDemand(id, econ)
	end

	-- Flipping Pal liquidity cap: buyQty <= dailySold * (maxBuyShareDailyPct / 100) when dailySold > 0
	-- When evaluating snapshot equipment (opts.isEquipment == true), match EvaluateItemGap's >= 1 floor.
	local effMaxQty = (maxQty > 0) and maxQty or math.huge
	if maxBuyShareDailyPct and maxBuyShareDailyPct > 0 and dailySold and dailySold > 0 then
		local liqCap
		if opts.isEquipment == true then
			liqCap = math.max(1, math.floor(dailySold * (maxBuyShareDailyPct / 100) + 0.5))
		else
			liqCap = math.floor(dailySold * (maxBuyShareDailyPct / 100))
			if liqCap <= 0 then return nil end
		end
		effMaxQty = math.min(effMaxQty, liqCap)
	end

	-- Track D: Craft supply elasticity ceiling + vendor-buy cap + leveling-byproduct exclusion
	local guardCraft = (opts.guardCraftFeeder ~= nil) and (opts.guardCraftFeeder == true)
		or (opts.guardCraftFeeder == nil and settings.guardCraftFeeder ~= false)
	local vendorCapC = SE._resolveVendorBuyCap(id)
	local snapNA = 0
	if ns.Pricing then
		local st = (type(ns.Pricing.GetItemSnapshotStats) == "function" and ns.Pricing.GetItemSnapshotStats(id, econ))
			or (type(ns.Pricing.GetItemSnapshotLatest) == "function" and ns.Pricing.GetItemSnapshotLatest(id, econ))
			or nil
		if type(st) == "table" then
			snapNA = safeNumber(st.numAuctions) or 0
		end
	end
	local isCrafted, normCraftC, moatTier, moatMask, moatLabel, isLvl, elasticCeilC =
		SE._resolveGapCraftGuard(id, econ, math.max(#norm, snapNA))
	if guardCraft and isLvl then
		return nil
	end

	-- Per-unit buy ceiling relative to effective reference price (capped by vendor buy & elastic craft ceiling)
	local effectiveRef = refPrice
	local maxUnitPrice = math.huge
	if effectiveRef and effectiveRef > 0 and buyCeilingPct and buyCeilingPct > 0 then
		maxUnitPrice = math.floor(effectiveRef * (buyCeilingPct / 100))
		if maxUnitPrice <= 0 then return nil end
	end
	if vendorCapC and vendorCapC > 0 then
		local vRef = math.floor(vendorCapC * 0.95 + 0.5)
		local vBuy = math.floor(vendorCapC * 0.90 + 0.5)
		effectiveRef = (effectiveRef and effectiveRef > 0) and math.min(effectiveRef, vRef) or vRef
		maxUnitPrice = math.min(maxUnitPrice, vBuy - 1)
		if maxUnitPrice <= 0 then return nil end
	end
	if guardCraft and elasticCeilC and elasticCeilC > 0 then
		effectiveRef = (effectiveRef and effectiveRef > 0) and math.min(effectiveRef, elasticCeilC) or elasticCeilC
		local craftBuyCeil = math.min(elasticCeilC - 1, math.floor(elasticCeilC * ((buyCeilingPct or 95) / 100)))
		maxUnitPrice = math.min(maxUnitPrice, craftBuyCeil)
		if maxUnitPrice <= 0 then return nil end
	end

	local vendorSell = safeNumber(opts.vendorSell)
	if vendorSell == nil then
		vendorSell = getBaseVendorSell(id) or 0
	end

	local runningQty = 0
	local runningSpend = 0
	local best = nil

	for i = 1, #norm - 1 do
		local tier = norm[i]
		if tier.unitPrice > maxUnitPrice then
			break
		end

		local avail = tier.quantity
		local take = avail
		if runningQty + take > effMaxQty then
			take = effMaxQty - runningQty
		end
		if take <= 0 then
			break
		end
		local maxAfford = math.floor((effMaxSpend - runningSpend) / tier.unitPrice)
		if take > maxAfford then
			take = maxAfford
		end
		if take <= 0 then
			break
		end

		runningQty = runningQty + take
		runningSpend = runningSpend + (take * tier.unitPrice)

		local clearedTier = (take == avail)
		if clearedTier then
			local nextTier = norm[i + 1]
			local nextTierPrice = nextTier.unitPrice
			local nextTierQty = nextTier.quantity
			if nextTierPrice > tier.unitPrice and runningQty >= minQty then
				local avgBuyPrice = runningSpend / runningQty
				local rawRelist = nextTierPrice - 1
				local relistPrice
				if effectiveRef and effectiveRef > 0 then
					relistPrice = math.min(rawRelist, math.floor(effectiveRef))
				else
					relistPrice = rawRelist
				end
				-- Effective wall capped at effectiveRef so fake cliffs & elastic craft ceilings never inflate gapPct
				local effectiveWall = (effectiveRef and effectiveRef > 0) and math.min(nextTierPrice, effectiveRef) or nextTierPrice
				local gapPct = avgBuyPrice > 0 and (((effectiveWall - avgBuyPrice) / avgBuyPrice) * 100) or 0

				if relistPrice > avgBuyPrice then
					local grossRevenue = relistPrice * runningQty
					local ahCut = math.floor(grossRevenue * ahCutRate + 0.5)
					local netRevenue = grossRevenue - ahCut
					local deposit = SE.GetForeverAuctionDeposit(vendorSell, runningQty, durationHours, isNeutral)
					local netProfit = netRevenue - runningSpend - deposit
					local roiPct = runningSpend > 0 and ((netProfit / runningSpend) * 100) or 0

					if gapPct >= minGapPct and roiPct >= minRoiPct and netProfit >= minProfitCopper then
						local better = false
						if not best then
							better = true
						elseif netProfit > best.netProfit then
							better = true
						elseif netProfit == best.netProfit and roiPct > best.roiPct then
							better = true
						end
						if better then
							best = {
								endTier = i,
								wallTier = i + 1,
								buyQty = runningQty,
								totalCost = runningSpend,
								avgBuyPrice = avgBuyPrice,
								nextTierPrice = nextTierPrice,
								nextTierQty = nextTierQty,
								relistPrice = relistPrice,
								grossRevenue = grossRevenue,
								ahCut = ahCut,
								deposit = deposit,
								netProfit = netProfit,
								roiPct = roiPct,
								gapPct = gapPct,
							}
						end
					end
				end
			end
		else
			-- Partial tier leaves competitor stock at tier.unitPrice -> no cliff past here
			break
		end

		if runningQty >= effMaxQty or runningSpend >= effMaxSpend then
			break
		end
	end

	if not best then
		return nil
	end

	-- Build clean Price Ladder breakdown for UI preview (bought tiers + wall + up to 2 context tiers)
	local ladder = {}
	local ladderLimit = math.min(#norm, best.wallTier + 2)
	for i = 1, ladderLimit do
		local t = norm[i]
		local role
		local bQty = 0
		if i <= best.endTier then
			role = "buy"
			bQty = t.quantity
		elseif i == best.wallTier then
			role = "wall"
		else
			role = "above"
		end
		ladder[#ladder + 1] = {
			tierIndex = i,
			unitPrice = t.unitPrice,
			quantity = t.quantity,
			buyQty = bQty,
			role = role,
			subtotal = bQty * t.unitPrice,
		}
	end

	local itemName, itemIcon, itemQuality, itemLink = getItemDisplayMeta(id, opts.itemLink)
	local estHoursToSell = (dailySold and dailySold > 0) and ((best.buyQty / dailySold) * 24) or nil
	local belowMatVerified, belowMatReason, belowMatDisc = false, nil, nil
	if isCrafted and ns.CraftDefense and type(ns.CraftDefense.IsVerifiedBelowMatBargain) == "function" then
		local okBM, bmR, bmD = ns.CraftDefense.IsVerifiedBelowMatBargain(id, math.floor(best.avgBuyPrice + 0.5), econ, {
			ahCutRate = ahCutRate,
			ds7d = dailySold,
			vendorSell = vendorSell,
		})
		belowMatVerified = (okBM == true)
		belowMatReason = bmR
		belowMatDisc = bmD
	end
	local craftCapApplied = (elasticCeilC ~= nil and refPrice ~= nil and elasticCeilC < refPrice)
		or (vendorCapC ~= nil and refPrice ~= nil and vendorCapC < refPrice)
	local riskCode = isLvl and "LVL_DUMP"
		or ((isCrafted and elasticCeilC and best.avgBuyPrice >= elasticCeilC) and "FEEDER" or nil)

	return {
		idKey = "gap:" .. tostring(id),
		kind = "commodity",
		isCommodity = true,
		mode = "gap",
		itemID = id,
		itemName = itemName,
		icon = itemIcon,
		quality = itemQuality,
		itemLink = itemLink,
		buyQty = best.buyQty,
		quantity = best.buyQty,
		avgBuyPrice = best.avgBuyPrice,
		totalCost = best.totalCost,
		nextTierPrice = best.nextTierPrice,
		nextTierQty = best.nextTierQty,
		relistPrice = best.relistPrice,
		refPrice = refPrice,
		effectiveRefPrice = effectiveRef,
		refSource = refSource,
		grossRevenue = best.grossRevenue,
		ahCutRate = ahCutRate,
		ahCut = best.ahCut,
		isNeutral = isNeutral,
		deposit = best.deposit,
		depositHours = durationHours,
		netProfit = best.netProfit,
		roiPct = best.roiPct,
		gapPct = best.gapPct,
		dailySold = dailySold,
		estHoursToSell = estHoursToSell,
		ladder = ladder,
		tiersBought = best.endTier,
		source = safeString(opts.source) or "Live",
		foundAt = nowMono(),
		status = "ready",
		isCrafted = isCrafted,
		normCraftCost = normCraftC,
		elasticCeilC = elasticCeilC,
		vendorCapC = vendorCapC,
		moatTier = moatTier,
		moatMask = moatMask,
		moatLabel = moatLabel,
		isLevelingRisk = isLvl,
		craftCapApplied = craftCapApplied,
		isBelowMatBargain = belowMatVerified,
		belowMatVerified = belowMatVerified,
		belowMatReason = belowMatReason,
		belowMatDiscountPct = belowMatDisc,
		actionChip = belowMatVerified and "BUY_MAT" or "FLIP",
		riskCode = riskCode,
	}
end

local function makeGapDealKey(itemID, itemKey)
	local sig = makeItemKeySignature(itemID, itemKey)
	return "gap:" .. tostring(sig or itemID)
end

-- Equipment / Non-Commodity Gap Sniper Evaluator:
-- Takes raw item search rows { { auctionID, buyoutAmount, quantity, itemLink }, ... },
-- groups them into price tiers, finds the best cliff cutoff up to nextTierPrice - 1
-- (capped at refPrice), and returns a deal with a sequential buyQueue + identical
-- Price Ladder shape to EvaluateCommodityGap.
function SE.EvaluateItemGap(itemID, rawRows, opts)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil end

	local rowsTbl = safeTable(rawRows)
	if not rowsTbl or #rowsTbl < 2 then return nil end

	local listings = {}
	for i = 1, #rowsTbl do
		local row = safeTable(rowsTbl[i])
		if row then
			local ownerReadable = isReadable(row.containsOwnerItem) and isReadable(row.containsAccountItem)
				and isReadable(row.numOwnerItems)
			local owned = (not ownerReadable)
				or (safeBool(row.containsOwnerItem) == true)
				or (safeBool(row.containsAccountItem) == true)
				or ((safeNumber(row.numOwnerItems) or 0) > 0)
			if not owned then
				local aid = safeNumber(row.auctionID)
				local buyout = safeNumber(row.buyoutAmount)
				if aid and aid > 0 and buyout and buyout > 0 then
					buyout = math.floor(buyout)
					local lotQty, bucketQty = resolveItemAuctionLotQty(id, row, aid)
					local exactUnit = buyout / lotQty
					local unitPrice = math.floor(exactUnit)
					if unitPrice > 0 then
						listings[#listings + 1] = {
							auctionID = math.floor(aid),
							buyoutAmount = buyout,
							quantity = lotQty,
							lotQty = lotQty,
							bucketQty = bucketQty,
							unitPrice = unitPrice,
							exactUnitPrice = exactUnit,
							itemLink = safeString(row.itemLink),
							rawInfo = row,
						}
					end
				end
			end
		end
	end

	if #listings < 2 then return nil end

	table.sort(listings, function(a, b)
		if a.exactUnitPrice ~= b.exactUnitPrice then return a.exactUnitPrice < b.exactUnitPrice end
		if a.buyoutAmount ~= b.buyoutAmount then return a.buyoutAmount < b.buyoutAmount end
		return a.auctionID < b.auctionID
	end)

	-- Group sorted listings into distinct price tiers
	local tiers = {}
	for i = 1, #listings do
		local l = listings[i]
		local last = tiers[#tiers]
		if last and last.unitPrice == l.unitPrice then
			last.quantity = last.quantity + l.quantity
			last.totalCost = last.totalCost + l.buyoutAmount
			last.listingCount = last.listingCount + 1
			last.listings[#last.listings + 1] = l
		else
			tiers[#tiers + 1] = {
				unitPrice = l.unitPrice,
				quantity = l.quantity,
				totalCost = l.buyoutAmount,
				listingCount = 1,
				listings = { l },
			}
		end
	end

	if #tiers < 2 then
		-- Need at least 2 distinct price tiers to prove an observable price cliff
		return nil
	end

	opts = safeTable(opts) or {}
	local settings = SE.GetSettings()
	local econ = activeEconomy(opts.econ)

	-- Equipment/non-commodity anti-bait floor reads ONLY opts.itemMinQty (default 1);
	-- never fall back to commodity opts.minQty or settings.minQty.
	local minQty = safeNumber(opts.itemMinQty)
	minQty = math.max(1, math.floor(minQty or 1))

	local maxQty = safeNumber(opts.maxQty)
	if maxQty == nil then maxQty = settings.maxQty end
	maxQty = math.max(0, math.floor(maxQty or 0))

	local minGapPct = safeNumber(opts.minGapPct)
	if minGapPct == nil then minGapPct = settings.minGapPct end

	local minRoiPct = safeNumber(opts.minRoiPct)
	if minRoiPct == nil then minRoiPct = settings.minRoiPct end

	local minProfitCopper = safeNumber(opts.minProfitCopper)
	if minProfitCopper == nil then minProfitCopper = safeNumber(opts.minProfit) end
	if minProfitCopper == nil then minProfitCopper = settings.minProfitCopper end

	local maxBuyShareDailyPct = safeNumber(opts.maxBuyShareDailyPct)
	if maxBuyShareDailyPct == nil then maxBuyShareDailyPct = settings.maxBuyShareDailyPct end

	local buyCeilingPct = safeNumber(opts.buyCeilingPct)
	if buyCeilingPct == nil then buyCeilingPct = settings.buyCeilingPct end

	local durationHours = safeNumber(opts.relistDurationHours) or safeNumber(opts.durationHours) or settings.relistDurationHours or 8

	local isNeutral
	if opts.isNeutral ~= nil then
		isNeutral = (opts.isNeutral == true)
	else
		isNeutral = SE.IsNeutralAH()
	end
	local ahCutRate = safeNumber(opts.ahCut)
	if ahCutRate == nil then
		ahCutRate = isNeutral and SE.NEUTRAL_AH_CUT or SE.FACTION_AH_CUT
	end

	-- Spend budget
	local maxSpend = safeNumber(opts.maxSpend)
	if maxSpend == nil then maxSpend = safeNumber(opts.maxSpendCopper) end
	if maxSpend == nil then maxSpend = settings.maxSpendCopper end
	local effMaxSpend = (maxSpend and maxSpend > 0) and math.floor(maxSpend) or math.huge
	if opts.ignorePlayerGold ~= true then
		local playerMoney = getPlayerMoney()
		if playerMoney ~= nil then
			effMaxSpend = math.min(effMaxSpend, math.max(0, math.floor(playerMoney)))
		end
	end
	if effMaxSpend <= 0 then return nil end

	-- Reference valuation & demand
	local refPrice, refSource = SE.GetReferencePrice(id, econ, opts)
	local dailySold = safeNumber(opts.dailySold)
	if dailySold == nil then
		dailySold = SE.GetItemDemand(id, econ)
	end

	-- Liquidity cap when dailySold > 0 (min 1 unit so <1/day rare BoEs stay buyable;
	-- matches UI_Sniper.collectGapDeals exactly).
	local effMaxQty = (maxQty > 0) and maxQty or math.huge
	if maxBuyShareDailyPct and maxBuyShareDailyPct > 0 and dailySold and dailySold > 0 then
		local liqCap = math.max(1, math.floor(dailySold * (maxBuyShareDailyPct / 100) + 0.5))
		effMaxQty = math.min(effMaxQty, liqCap)
	end

	-- Track D: Craft supply elasticity ceiling + vendor-buy cap + leveling-byproduct exclusion
	local guardCraft = (opts.guardCraftFeeder ~= nil) and (opts.guardCraftFeeder == true)
		or (opts.guardCraftFeeder == nil and settings.guardCraftFeeder ~= false)
	local vendorCapC = SE._resolveVendorBuyCap(id)
	local isCrafted, normCraftC, moatTier, moatMask, moatLabel, isLvl, elasticCeilC =
		SE._resolveGapCraftGuard(id, econ, #listings)
	if guardCraft and isLvl then
		return nil
	end

	-- Per-unit buy ceiling relative to effective reference price (capped by vendor buy & elastic craft ceiling)
	local effectiveRef = refPrice
	local maxUnitPrice = math.huge
	if effectiveRef and effectiveRef > 0 and buyCeilingPct and buyCeilingPct > 0 then
		maxUnitPrice = math.floor(effectiveRef * (buyCeilingPct / 100))
		if maxUnitPrice <= 0 then return nil end
	end
	if vendorCapC and vendorCapC > 0 then
		local vRef = math.floor(vendorCapC * 0.95 + 0.5)
		local vBuy = math.floor(vendorCapC * 0.90 + 0.5)
		effectiveRef = (effectiveRef and effectiveRef > 0) and math.min(effectiveRef, vRef) or vRef
		maxUnitPrice = math.min(maxUnitPrice, vBuy - 1)
		if maxUnitPrice <= 0 then return nil end
	end
	if guardCraft and elasticCeilC and elasticCeilC > 0 then
		effectiveRef = (effectiveRef and effectiveRef > 0) and math.min(effectiveRef, elasticCeilC) or elasticCeilC
		local craftBuyCeil = math.min(elasticCeilC - 1, math.floor(elasticCeilC * ((buyCeilingPct or 95) / 100)))
		maxUnitPrice = math.min(maxUnitPrice, craftBuyCeil)
		if maxUnitPrice <= 0 then return nil end
	end

	local firstLink = listings[1].itemLink or safeString(opts.itemLink)
	local vendorSell = safeNumber(opts.vendorSell)
	if vendorSell == nil then
		local lv = getLinkVerifiedVendorSell(id, firstLink)
		vendorSell = lv or getBaseVendorSell(id) or 0
	end

	local runningQty = 0
	local runningSpend = 0
	local best = nil

	for i = 1, #tiers - 1 do
		local tier = tiers[i]
		if tier.unitPrice > maxUnitPrice then
			break
		end
		-- Must clear the entire price tier to establish the cliff up to tiers[i + 1]
		if runningQty + tier.quantity > effMaxQty then
			break
		end
		if runningSpend + tier.totalCost > effMaxSpend then
			break
		end

		runningQty = runningQty + tier.quantity
		runningSpend = runningSpend + tier.totalCost

		local nextTier = tiers[i + 1]
		local nextTierPrice = nextTier.unitPrice
		local nextTierQty = nextTier.quantity
		if nextTierPrice > tier.unitPrice and runningQty >= minQty then
			local avgBuyPrice = runningSpend / runningQty
			local rawRelist = nextTierPrice - 1
			local relistPrice
			if effectiveRef and effectiveRef > 0 then
				relistPrice = math.min(rawRelist, math.floor(effectiveRef))
			else
				relistPrice = rawRelist
			end
			local effectiveWall = (effectiveRef and effectiveRef > 0) and math.min(nextTierPrice, effectiveRef) or nextTierPrice
			local gapPct = avgBuyPrice > 0 and (((effectiveWall - avgBuyPrice) / avgBuyPrice) * 100) or 0

			if relistPrice > avgBuyPrice then
				local grossRevenue = relistPrice * runningQty
				local ahCut = math.floor(grossRevenue * ahCutRate + 0.5)
				local netRevenue = grossRevenue - ahCut
				local deposit = SE.GetForeverAuctionDeposit(vendorSell, runningQty, durationHours, isNeutral)
				local netProfit = netRevenue - runningSpend - deposit
				local roiPct = runningSpend > 0 and ((netProfit / runningSpend) * 100) or 0

				if gapPct >= minGapPct and roiPct >= minRoiPct and netProfit >= minProfitCopper then
					local better = false
					if not best then
						better = true
					elseif netProfit > best.netProfit then
						better = true
					elseif netProfit == best.netProfit and roiPct > best.roiPct then
						better = true
					end
					if better then
						best = {
							endTier = i,
							wallTier = i + 1,
							buyQty = runningQty,
							totalCost = runningSpend,
							avgBuyPrice = avgBuyPrice,
							nextTierPrice = nextTierPrice,
							nextTierQty = nextTierQty,
							relistPrice = relistPrice,
							grossRevenue = grossRevenue,
							ahCut = ahCut,
							deposit = deposit,
							netProfit = netProfit,
							roiPct = roiPct,
							gapPct = gapPct,
						}
					end
				end
			end
		end

		if runningQty >= effMaxQty or runningSpend >= effMaxSpend then
			break
		end
	end

	if not best then
		return nil
	end

	-- Sequential buyQueue across all cheap listings in tiers 1..best.endTier
	local buyQueue = {}
	for i = 1, best.endTier do
		local t = tiers[i]
		for j = 1, #t.listings do
			local l = t.listings[j]
			buyQueue[#buyQueue + 1] = {
				auctionID = l.auctionID,
				buyoutAmount = l.buyoutAmount,
				quantity = l.quantity,
				lotQty = l.lotQty,
				bucketQty = l.bucketQty,
				unitPrice = l.unitPrice,
				itemLink = l.itemLink,
				rawInfo = l.rawInfo,
			}
		end
	end

	-- Price Ladder with identical shape to EvaluateCommodityGap
	local ladder = {}
	local ladderLimit = math.min(#tiers, best.wallTier + 2)
	for i = 1, ladderLimit do
		local t = tiers[i]
		local role
		local bQty = 0
		local subtotal = 0
		if i <= best.endTier then
			role = "buy"
			bQty = t.quantity
			subtotal = t.totalCost
		elseif i == best.wallTier then
			role = "wall"
		else
			role = "above"
		end
		ladder[#ladder + 1] = {
			tierIndex = i,
			unitPrice = t.unitPrice,
			quantity = t.quantity,
			listingCount = t.listingCount,
			buyQty = bQty,
			role = role,
			subtotal = subtotal,
		}
	end

	local itemName, itemIcon, itemQuality, resolvedLink = getItemDisplayMeta(id, firstLink)
	local estHoursToSell = (dailySold and dailySold > 0) and ((best.buyQty / dailySold) * 24) or nil
	local belowMatVerified, belowMatReason, belowMatDisc = false, nil, nil
	if isCrafted and ns.CraftDefense and type(ns.CraftDefense.IsVerifiedBelowMatBargain) == "function" then
		local okBM, bmR, bmD = ns.CraftDefense.IsVerifiedBelowMatBargain(id, math.floor(best.avgBuyPrice + 0.5), econ, {
			ahCutRate = ahCutRate,
			ds7d = dailySold,
			vendorSell = vendorSell,
		})
		belowMatVerified = (okBM == true)
		belowMatReason = bmR
		belowMatDisc = bmD
	end
	local craftCapApplied = (elasticCeilC ~= nil and refPrice ~= nil and elasticCeilC < refPrice)
		or (vendorCapC ~= nil and refPrice ~= nil and vendorCapC < refPrice)
	local riskCode = isLvl and "LVL_DUMP"
		or ((isCrafted and elasticCeilC and best.avgBuyPrice >= elasticCeilC) and "FEEDER" or nil)

	return {
		idKey = makeGapDealKey(id, opts.itemKey),
		kind = "item",
		isCommodity = false,
		mode = "gap",
		itemID = id,
		itemKey = safeTable(opts.itemKey),
		itemName = itemName,
		icon = itemIcon,
		quality = itemQuality,
		itemLink = firstLink or resolvedLink,
		buyQty = best.buyQty,
		quantity = best.buyQty,
		listingCount = #buyQueue,
		remainingListings = #buyQueue,
		totalListings = #buyQueue,
		boughtListings = 0,
		buyQueue = buyQueue,
		vendorSell = vendorSell,
		avgBuyPrice = best.avgBuyPrice,
		totalCost = best.totalCost,
		nextTierPrice = best.nextTierPrice,
		nextTierQty = best.nextTierQty,
		relistPrice = best.relistPrice,
		refPrice = refPrice,
		effectiveRefPrice = effectiveRef,
		refSource = refSource,
		grossRevenue = best.grossRevenue,
		ahCutRate = ahCutRate,
		ahCut = best.ahCut,
		isNeutral = isNeutral,
		deposit = best.deposit,
		depositHours = durationHours,
		netProfit = best.netProfit,
		roiPct = best.roiPct,
		gapPct = best.gapPct,
		dailySold = dailySold,
		estHoursToSell = estHoursToSell,
		ladder = ladder,
		tiersBought = best.endTier,
		source = safeString(opts.source) or "Live",
		foundAt = nowMono(),
		status = "ready",
		isCrafted = isCrafted,
		normCraftCost = normCraftC,
		elasticCeilC = elasticCeilC,
		vendorCapC = vendorCapC,
		moatTier = moatTier,
		moatMask = moatMask,
		moatLabel = moatLabel,
		isLevelingRisk = isLvl,
		craftCapApplied = craftCapApplied,
		isBelowMatBargain = belowMatVerified,
		belowMatVerified = belowMatVerified,
		belowMatReason = belowMatReason,
		belowMatDiscountPct = belowMatDisc,
		actionChip = belowMatVerified and "BUY_MAT" or "FLIP",
		riskCode = riskCode,
	}
end

-------------------------------------------------------------------------------
-- Gap Deals List Management & Instant Snapshot Gap Preview
-------------------------------------------------------------------------------

local function sortGapDeals()
	table.sort(SE.gapDeals, function(a, b)
		if a.netProfit ~= b.netProfit then return a.netProfit > b.netProfit end
		if a.roiPct ~= b.roiPct then return a.roiPct > b.roiPct end
		return a.itemID < b.itemID
	end)
end

local function removeGapDealByKey(idKey)
	local old = idKey and SE.gapDealsByKey[idKey] or nil
	if not old then return end
	if SE.purchase and SE.purchase.deal == old then return end
	SE.gapDealsByKey[idKey] = nil
	for i = #SE.gapDeals, 1, -1 do
		if SE.gapDeals[i] == old then
			table.remove(SE.gapDeals, i)
			break
		end
	end
end

local function isProtectedDeal(deal)
	if not deal then return false end
	if SE.purchase and SE.purchase.deal == deal then return true end
	if SE.pendingCheck and SE.pendingCheck.deal == deal then return true end
	return false
end

local function trimDealsList(list, byKey, prefix)
	local cap = math.max(1, math.floor(safeNumber(SE.MAX_DEALS) or 1000))
	while #list > cap do
		local worstIdx = nil
		local worstPrimary, worstSecondary = nil, nil
		for i = 1, #list do
			local d = list[i]
			if d and not isProtectedDeal(d) then
				local p, s
				if prefix == "gap" then
					p = safeNumber(d.netProfit) or 0
					s = safeNumber(d.roiPct) or 0
				elseif prefix == "vendor" then
					p = safeNumber(d.profitPerUnit) or 0
					s = safeNumber(d.totalProfit) or 0
				else
					p = safeNumber(d.totalProfit) or 0
					s = safeNumber(d.profitPerUnit) or 0
				end
				if worstIdx == nil or p < worstPrimary or (p == worstPrimary and s < worstSecondary) then
					worstIdx = i
					worstPrimary = p
					worstSecondary = s
				end
			end
		end
		if not worstIdx then break end
		local n = #list
		local victim = list[worstIdx]
		list[worstIdx] = list[n]
		list[n] = nil
		if victim and victim.idKey ~= nil and byKey[victim.idKey] == victim then
			byKey[victim.idKey] = nil
		end
	end
end

local function clearStaleGapDeals()
	local kept = {}
	local keptByKey = {}
	local activeDeal = (SE.purchase and SE.purchase.mode == "gap") and SE.purchase.deal or nil
	if activeDeal and activeDeal.idKey then
		kept[1] = activeDeal
		keptByKey[activeDeal.idKey] = activeDeal
	end
	SE.gapDeals = kept
	SE.gapDealsByKey = keptByKey
	notify("gap_deals", SE.gapDeals)
end

local function upsertGapDeal(deal, deferSort)
	if not deal or not deal.idKey then return end
	-- When inserting a live variant key (e.g. gap:55001:45:-12:0), remove any stale
	-- base Snapshot placeholder (gap:55001) so Snapshot + Live never duplicate.
	if deal.itemID then
		local baseKey = "gap:" .. tostring(deal.itemID)
		if deal.idKey ~= baseKey then
			local baseOld = SE.gapDealsByKey[baseKey]
			if baseOld and baseOld.source == "Snapshot" then
				removeGapDealByKey(baseKey)
			end
		end
	end
	local existing = SE.gapDealsByKey[deal.idKey]
	if existing then
		-- Do not clobber a deal currently mid-purchase
		if SE.purchase and SE.purchase.deal == existing then
			return
		end
		for i = 1, #SE.gapDeals do
			if SE.gapDeals[i] == existing then
				SE.gapDeals[i] = deal
				break
			end
		end
		SE.gapDealsByKey[deal.idKey] = deal
	else
		SE.gapDeals[#SE.gapDeals + 1] = deal
		SE.gapDealsByKey[deal.idKey] = deal
		local cap = math.max(1, math.floor(safeNumber(SE.MAX_DEALS) or 1000))
		if #SE.gapDeals > cap then
			trimDealsList(SE.gapDeals, SE.gapDealsByKey, "gap")
		end
		if SE.gapDealsByKey[deal.idKey] ~= deal then
			return
		end
		SE.session.gapDealsFound = SE.session.gapDealsFound + 1
	end
	if not deferSort then
		sortGapDeals()
	end
end

function SE.GetGapDeals()
	return SE.gapDeals
end

function SE.ClearDrillCache()
	SE.drillCache = {}
	cacheTrack.drillCount = 0
end

function SE.ClearGapDeals()
	if SE.purchase and SE.purchase.mode == "gap" then
		SE.CancelActivePurchase("Cleared deals")
	end
	SE.gapDeals = {}
	SE.gapDealsByKey = {}
	SE.drillCache = {}
	cacheTrack.drillCount = 0
	notify("gap_deals", SE.gapDeals)
end

local startGapDrillStage
local stepGapScan

function SE.ScanSnapshotForGapDeals(econOverride, opts)
	opts = safeTable(opts) or {}
	local econ = activeEconomy(econOverride or opts.econ)
	local pricing = safeTable(ns.Pricing)
	if not (pricing and type(pricing.GetItemSnapshotDepth) == "function") then
		setStatusText("Snapshot depth data unavailable.")
		return SE.gapDeals
	end

	if opts.append ~= true then
		clearStaleGapDeals()
	end

	local evalActive = beginSniperEval()
	local shortlist = SE.BuildGapShortlist({
		econ = econ,
		gapScope = opts.gapScope or opts.scope,
		minDailySales = opts.minDailySales,
		buyCeilingPct = opts.buyCeilingPct,
		minGapPct = opts.minGapPct,
		minRoiPct = opts.minRoiPct,
		minProfitCopper = opts.minProfitCopper or opts.minProfit,
		maxSpend = opts.maxSpend or opts.maxSpendCopper,
		minQty = opts.minQty,
		itemMinQty = opts.itemMinQty,
		maxQty = opts.maxQty,
		maxBuyShareDailyPct = opts.maxBuyShareDailyPct,
		isNeutral = opts.isNeutral,
		ahCut = opts.ahCut,
		minQuality = opts.minQuality,
		maxItems = opts.maxItems,
		fastSellersFirst = opts.fastSellersFirst,
		forceRedrill = true,
	})

	local found = 0
	for i = 1, #shortlist do
		local entry = shortlist[i]
		local ok, depth = pcall(pricing.GetItemSnapshotDepth, entry.itemID, econ, true)
		local dt = ok and safeTable(depth) or nil
		if dt and #dt >= 2 then
			local evalOpts = {}
			for k, v in pairs(opts) do evalOpts[k] = v end
			evalOpts.econ = econ
			evalOpts.refPrice = entry.refPrice
			evalOpts.dailySold = entry.dailySold
			evalOpts.source = "Snapshot"
			local isItem = (entry.isCommodity == false)
			if isItem then
				evalOpts.minQty = safeNumber(opts.itemMinQty) or 1
				evalOpts.isEquipment = true
			end
			local deal = SE.EvaluateCommodityGap(entry.itemID, dt, evalOpts)
			if deal then
				if isItem then
					deal.idKey = makeGapDealKey(entry.itemID, entry.itemKey)
					deal.itemKey = safeTable(entry.itemKey)
					deal.kind = "item"
					deal.isCommodity = false
					deal.buyQueue = nil
					deal.listingCount = deal.buyQty
					deal.remainingListings = deal.buyQty
					deal.totalListings = deal.buyQty
					deal.boughtListings = 0
					deal.needsLiveScan = true
					deal._checkOpts = {
						econ = econ,
						minGapPct = opts.minGapPct,
						minRoiPct = opts.minRoiPct,
						minProfitCopper = opts.minProfitCopper or opts.minProfit,
						maxSpend = opts.maxSpend or opts.maxSpendCopper,
						maxQty = opts.maxQty,
						maxBuyShareDailyPct = opts.maxBuyShareDailyPct,
						buyCeilingPct = opts.buyCeilingPct,
						itemMinQty = opts.itemMinQty,
						isNeutral = opts.isNeutral,
						ahCut = opts.ahCut,
					}
				end
				upsertGapDeal(deal, true)
				found = found + 1
			end
		end
	end

	if found > 0 then
		sortGapDeals()
	end
	endSniperEval(evalActive)
	setStatusText(string.format("Snapshot gap scan: %d deals from %d candidates.", found, #shortlist))
	notify("gap_deals", SE.gapDeals)
	return SE.gapDeals
end

-------------------------------------------------------------------------------
-- Vendor & Disenchant Sniper Evaluators (Browse Ingestion & Snapshot Scan)
-------------------------------------------------------------------------------

local function sortProfitUnitDeals(list)
	table.sort(list, function(a, b)
		if a.profitPerUnit ~= b.profitPerUnit then return a.profitPerUnit > b.profitPerUnit end
		if a.totalProfit ~= b.totalProfit then return a.totalProfit > b.totalProfit end
		return a.itemID < b.itemID
	end)
end

local function sortVendorDeals()
	sortProfitUnitDeals(SE.vendorDeals)
end

local function sortDEDeals()
	table.sort(SE.deDeals, function(a, b)
		local tpA = a.totalProfit or 0
		local tpB = b.totalProfit or 0
		if tpA ~= tpB then return tpA > tpB end
		local pA = a.profitPerUnit or 0
		local pB = b.profitPerUnit or 0
		if pA ~= pB then return pA > pB end
		return (a.itemID or 0) < (b.itemID or 0)
	end)
end

local function makeTypedDealKey(prefix, itemID, itemKey)
	local kt = safeTable(itemKey)
	if kt then
		local ilvl = math.floor(safeNumber(kt.itemLevel) or 0)
		local suf = math.floor(safeNumber(kt.itemSuffix) or 0)
		local pet = math.floor(safeNumber(kt.battlePetSpeciesID) or 0)
		if ilvl ~= 0 or suf ~= 0 or pet ~= 0 then
			return string.format("%s:%d:%d:%d:%d", prefix, itemID, ilvl, suf, pet)
		end
	end
	return prefix .. ":" .. tostring(itemID)
end

local function makeVendorDealKey(itemID, itemKey)
	return makeTypedDealKey("vendor", itemID, itemKey)
end

local function makeDEDealKey(itemID, itemKey)
	return makeTypedDealKey("de", itemID, itemKey)
end

local function trimUnresolvedMap(mapTbl, byID, maxEntries)
	local cap = math.max(1, math.floor(safeNumber(maxEntries) or SE.MAX_UNRESOLVED or 1000))
	local arr = {}
	for k, v in pairs(mapTbl) do
		local vt = safeTable(v)
		arr[#arr + 1] = {
			k = k,
			seq = (vt and safeNumber(vt._seq)) or 0,
			id = (vt and safeNumber(vt.itemID)) or nil,
		}
	end
	local total = #arr
	if total <= cap then
		return total
	end
	table.sort(arr, function(a, b) return a.seq < b.seq end)
	local target = math.max(1, math.floor(cap * 0.80))
	local toDrop = total - target
	for i = 1, toDrop do
		local item = arr[i]
		mapTbl[item.k] = nil
		local id = item.id and math.floor(item.id) or nil
		if id and byID[id] then
			byID[id][item.k] = nil
			if next(byID[id]) == nil then
				byID[id] = nil
			end
		end
	end
	return target
end

local function trimBrowseCache(maxEntries)
	local cap = math.max(1, math.floor(safeNumber(maxEntries) or SE.MAX_BROWSE_CACHE or 4000))
	local arr = {}
	for k, v in pairs(SE.browseCache) do
		local bt = safeTable(v)
		if not bt then
			SE.browseCache[k] = nil
		else
			arr[#arr + 1] = {
				k = k,
				ts = safeNumber(bt.updatedAt) or 0,
			}
		end
	end
	local total = #arr
	if total <= cap then
		cacheTrack.browseCount = total
		return total
	end
	table.sort(arr, function(a, b) return a.ts < b.ts end)
	local target = math.max(1, math.floor(cap * 0.85))
	local toDrop = total - target
	for i = 1, toDrop do
		SE.browseCache[arr[i].k] = nil
	end
	cacheTrack.browseCount = target
	return target
end

local function trimDrillCache(maxEntries)
	local cap = math.max(1, math.floor(safeNumber(maxEntries) or SE.MAX_DRILL_CACHE or 2000))
	local ttl = safeNumber(SE.DRILL_CACHE_TTL) or 120
	local now = nowMono()
	local arr = {}
	for k, v in pairs(SE.drillCache) do
		local dt = safeTable(v)
		local ts = dt and safeNumber(dt.drilledAt) or nil
		if (not dt) or (not ts) or ((now - ts) >= ttl) then
			SE.drillCache[k] = nil
		else
			arr[#arr + 1] = { k = k, ts = ts }
		end
	end
	local total = #arr
	if total <= cap then
		cacheTrack.drillCount = total
		return total
	end
	table.sort(arr, function(a, b) return a.ts < b.ts end)
	local target = math.max(1, math.floor(cap * 0.80))
	local toDrop = total - target
	for i = 1, toDrop do
		SE.drillCache[arr[i].k] = nil
	end
	cacheTrack.drillCount = target
	return target
end

local function queueUnresolvedEntry(mapTbl, byID, cacheKey, itemID, entry)
	local id = math.floor(itemID)
	local isNew = (mapTbl[cacheKey] == nil)
	cacheTrack.unresSeq = cacheTrack.unresSeq + 1
	if type(entry) == "table" then
		entry._seq = cacheTrack.unresSeq
	end
	mapTbl[cacheKey] = entry
	local bucket = byID[id]
	if not bucket then
		bucket = {}
		byID[id] = bucket
	end
	bucket[cacheKey] = true
	return isNew
end

local function queueUnresolvedVendor(cacheKey, itemID, entry)
	if queueUnresolvedEntry(SE.unresolvedVendor, unresolvedVendorByID, cacheKey, itemID, entry) then
		cacheTrack.unresVendorCount = cacheTrack.unresVendorCount + 1
		local cap = SE.MAX_UNRESOLVED or 1000
		if cacheTrack.unresVendorCount > cap then
			cacheTrack.unresVendorCount = trimUnresolvedMap(SE.unresolvedVendor, unresolvedVendorByID, cap)
		end
		if not cacheTrack.itemInfoRegistered and syncSniperEvents then
			syncSniperEvents()
		end
	end
end

local function queueUnresolvedDE(cacheKey, itemID, entry)
	if queueUnresolvedEntry(SE.unresolvedDE, unresolvedDEByID, cacheKey, itemID, entry) then
		unresolvedDECount = unresolvedDECount + 1
		local cap = SE.MAX_UNRESOLVED or 1000
		if unresolvedDECount > cap then
			unresolvedDECount = trimUnresolvedMap(SE.unresolvedDE, unresolvedDEByID, cap)
		end
		if not cacheTrack.itemInfoRegistered and syncSniperEvents then
			syncSniperEvents()
		end
	end
end

local function countPendingDE()
	if unresolvedDECount < 0 then
		unresolvedDECount = 0
	end
	return unresolvedDECount
end

local function resetDEScanStats(source, setTimestamp)
	SE.deScanStats.source = source
	SE.deScanStats.totalSeen = 0
	SE.deScanStats.equipScanned = 0
	SE.deScanStats.estimated = 0
	SE.deScanStats.uncachedPending = 0
	SE.deScanStats.profitable = 0
	SE.deScanStats.lastAt = setTimestamp and nowMono() or nil
end

function SE.GetDEScanStats()
	SE.deScanStats.uncachedPending = countPendingDE()
	SE.deScanStats.profitable = #SE.deDeals
	return SE.deScanStats
end

function SE.PruneBrowseCache(econOverride, olderThanMono)
	local filterEcon = (econOverride ~= nil or olderThanMono == nil) and activeEconomy(econOverride) or nil
	local kept = 0
	for k, v in pairs(SE.browseCache) do
		local bt = safeTable(v)
		if not bt then
			SE.browseCache[k] = nil
		else
			local bEcon = safeString(bt.economy)
			local econMatch = (filterEcon == nil) or (bEcon == nil) or (bEcon == filterEcon)
			if econMatch and (olderThanMono == nil or (safeNumber(bt.updatedAt) or 0) < olderThanMono) then
				SE.browseCache[k] = nil
			else
				kept = kept + 1
			end
		end
	end
	cacheTrack.browseCount = kept
end

local function flushDeferredVendorDeals()
	if vendorDealsDirty then
		vendorDealsDirty = false
		sortVendorDeals()
		notify("vendor_deals", SE.vendorDeals)
	end
end

local function flushDeferredDEDeals()
	if deDealsDirty then
		deDealsDirty = false
		sortDEDeals()
		notify("de_deals", SE.deDeals)
	end
end

local function removeModeDealByKey(list, byKey, idKey)
	local old = idKey and byKey[idKey] or nil
	if not old then return end
	if (SE.purchase and SE.purchase.deal == old)
		or (SE.pendingCheck and SE.pendingCheck.deal == old) then
		return
	end
	byKey[idKey] = nil
	for i = #list, 1, -1 do
		if list[i] == old then
			table.remove(list, i)
			break
		end
	end
end

local function clearStaleModeDeals(modeKey)
	local isDE = (modeKey == "de")
	local kept = {}
	local keptByKey = {}
	local activePurchase = (SE.purchase and SE.purchase.mode == modeKey) and SE.purchase.deal or nil
	local activeCheck = (SE.pendingCheck and SE.pendingCheck.mode == modeKey) and SE.pendingCheck.deal or nil
	if activePurchase and activePurchase.idKey then
		kept[#kept + 1] = activePurchase
		keptByKey[activePurchase.idKey] = activePurchase
	end
	if activeCheck and activeCheck.idKey and not keptByKey[activeCheck.idKey] then
		kept[#kept + 1] = activeCheck
		keptByKey[activeCheck.idKey] = activeCheck
	end
	if isDE then
		SE.deDeals = kept
		SE.deDealsByKey = keptByKey
		SE.unresolvedDE = {}
		unresolvedDEByID = {}
		unresolvedDECount = 0
		deDealsDirty = false
		resetDEScanStats(nil, false)
		SE.deScanStats.profitable = #SE.deDeals
		if syncSniperEvents then syncSniperEvents() end
		notify("de_deals", SE.deDeals)
	else
		SE.vendorDeals = kept
		SE.vendorDealsByKey = keptByKey
		SE.unresolvedVendor = {}
		unresolvedVendorByID = {}
		cacheTrack.unresVendorCount = 0
		vendorDealsDirty = false
		if syncSniperEvents then syncSniperEvents() end
		notify("vendor_deals", SE.vendorDeals)
	end
end

local function clearStaleVendorDeals()
	clearStaleModeDeals("vendor")
end

local function clearStaleDEDeals()
	clearStaleModeDeals("de")
end

local function upsertModeDeal(list, byKey, prefix, counterKey, deal)
	if deal and deal.itemID and deal.idKey and deal.itemKey ~= nil and deal.source ~= "Snapshot" then
		local baseKey = prefix .. ":" .. tostring(deal.itemID)
		if deal.idKey ~= baseKey then
			local baseOld = byKey[baseKey]
			if baseOld and baseOld.source == "Snapshot" then
				removeModeDealByKey(list, byKey, baseKey)
			end
		end
	end
	local existing = byKey[deal.idKey]
	if existing then
		if (SE.purchase and SE.purchase.deal == existing)
			or (SE.pendingCheck and SE.pendingCheck.deal == existing) then
			return false
		end
		for k in pairs(existing) do
			if deal[k] == nil then
				existing[k] = nil
			end
		end
		for k, v in pairs(deal) do
			existing[k] = v
		end
		return true
	else
		list[#list + 1] = deal
		byKey[deal.idKey] = deal
		local cap = math.max(1, math.floor(safeNumber(SE.MAX_DEALS) or 1000))
		if #list > cap then
			trimDealsList(list, byKey, prefix)
		end
		if byKey[deal.idKey] ~= deal then
			return false
		end
		SE.session[counterKey] = (SE.session[counterKey] or 0) + 1
	end
	return true
end

local function upsertVendorDeal(deal)
	return upsertModeDeal(SE.vendorDeals, SE.vendorDealsByKey, "vendor", "vendorDealsFound", deal)
end

local function upsertDEDeal(deal)
	return upsertModeDeal(SE.deDeals, SE.deDealsByKey, "de", "deDealsFound", deal)
end

local function evaluateVendorCandidate(itemID, minPrice, qty, source, extra)
	if minPrice <= 0 then return nil, false end
	local settings = (extra and extra.settings) or SE.GetSettings()
	local maxSpend = math.floor(safeNumber(extra and (extra.vendorMaxSpendCopper or extra.maxSpendCopper)) or settings.vendorMaxSpendCopper or 0)
	if maxSpend > 0 and minPrice > maxSpend then
		return nil, false
	end
	local minProfit = (extra and safeNumber(extra.minProfitCopper)) or settings.vendorMinProfitCopper or 0

	local includeComm
	if extra and extra.includeCommodities ~= nil then
		includeComm = (extra.includeCommodities == true)
	else
		includeComm = settings.vendorIncludeCommodities ~= false
	end
	local itemLink = extra and safeString(extra.itemLink) or nil
	local isComm = extra and safeBool(extra.isCommodity)
	if isComm == nil then
		local info = (itemLink and readItemInfoSafe(itemLink)) or readItemInfoSafe(itemID)
		if info and info.maxStack ~= nil then
			isComm = (info.maxStack > 1)
		end
	end
	if isComm == true and not includeComm then
		return nil, false
	end

	-- Skip RequestLoadItemDataByID flood for items above any Classic vendor sell price (> 50g)
	local allowLoad = (minPrice <= SE.MAX_VENDOR_LOAD_PRICE)
	local vendorSell, linkVerified, uncached = getLinkVerifiedVendorSell(itemID, itemLink, allowLoad)
	if uncached then
		return nil, true
	end
	if not vendorSell or vendorSell <= minPrice then
		return nil, false
	end
	-- Track D Vendor Sniper live hotfix guard: require live client vendor sell confirmation on
	-- uncached commodities & high-supply hotfixed static items (e.g. Camp Blueprints 273125..273131).
	local liveClientSell = SE._getLiveClientVendorSell(itemID)
	local liveVendorVerified = (linkVerified == true) or (liveClientSell ~= nil)
	if liveClientSell ~= nil and not linkVerified then
		vendorSell = liveClientSell
		if vendorSell <= minPrice then
			return nil, false
		end
	elseif not liveVendorVerified then
		local econTmp = activeEconomy(extra and extra.econ)
		local countTmp = math.max(1, math.floor(safeNumber(qty) or 1))
		local staleHotfix = false
		if isComm == true then
			staleHotfix = true
		elseif countTmp >= 20 then
			local snapRef = SE.GetReferencePrice(itemID, econTmp)
			if snapRef and snapRef > 0 and snapRef < math.floor(vendorSell * 0.50 + 0.5) then
				staleHotfix = true
			end
		end
		if staleHotfix then
			if allowLoad then requestItemLoad(itemID) end
			return nil, true
		end
	end
	local profitPerUnit = vendorSell - minPrice
	if profitPerUnit < minProfit then
		return nil, false
	end

	local count = math.max(1, math.floor(safeNumber(qty) or 1))
	local totalCost = minPrice * count
	local totalProfit = profitPerUnit * count
	local roiPct = (profitPerUnit / minPrice) * 100
	local itemName, itemIcon, itemQuality, resolvedLink = getItemDisplayMeta(itemID, itemLink)
	local itemKey = extra and safeTable(extra.itemKey) or nil
	local idKey = makeVendorDealKey(itemID, itemKey)
	local isCommBool = (isComm == true)
	local econ = activeEconomy(extra and extra.econ)

	return {
		idKey = idKey,
		kind = isCommBool and "commodity" or "item",
		mode = "vendor",
		economy = econ,
		itemID = itemID,
		itemKey = itemKey,
		itemName = itemName,
		icon = itemIcon,
		quality = itemQuality,
		itemLink = itemLink or resolvedLink,
		isCommodity = isCommBool,
		ahPrice = minPrice,
		buyUnit = minPrice,
		vendorSell = vendorSell,
		linkVerified = linkVerified,
		liveVendorVerified = liveVendorVerified,
		profitPerUnit = profitPerUnit,
		quantity = count,
		buyQty = count,
		totalCost = totalCost,
		totalProfit = totalProfit,
		roiPct = roiPct,
		source = source or "Snapshot",
		status = "unverified",
		actionChip = "VENDOR",
		foundAt = nowMono(),
	}, false
end

local DE_EXCLUDED_LOCS = {
	INVTYPE_NON_EQUIP = true,
	INVTYPE_NON_EQUIP_IGNORE = true,
	INVTYPE_BAG = true,
	INVTYPE_TRINKET = true,
	INVTYPE_BODY = true,
	INVTYPE_TABARD = true,
	INVTYPE_THROWN = true,
	INVTYPE_AMMO = true,
	INVTYPE_QUIVER = true,
}

local function normalizeLadderEntries(rawList, wholePrice)
	if not safeTable(rawList) then return nil end
	local sorted = {}
	for i = 1, #rawList do
		local t = safeTable(rawList[i])
		if t then
			local rawP = safeNumber(t.price) or safeNumber(t.unitPrice)
			local q = safeNumber(t.qty) or safeNumber(t.quantity) or safeNumber(t.n)
			if rawP and rawP > 0 and q and q > 0 then
				local qi = math.floor(q)
				if qi > 0 then
					local unitP = wholePrice and math.max(1, math.floor(rawP / qi + 0.5)) or math.floor(rawP)
					if unitP > 0 then
						sorted[#sorted + 1] = { price = unitP, qty = qi }
					end
				end
			end
		end
	end
	if #sorted == 0 then return nil end
	table.sort(sorted, function(a, b) return a.price < b.price end)
	local merged = {}
	for i = 1, #sorted do
		local cur = sorted[i]
		local last = merged[#merged]
		if last and last.price == cur.price then
			last.qty = last.qty + cur.qty
		else
			merged[#merged + 1] = { price = cur.price, qty = cur.qty }
		end
	end
	return merged
end

local function getItemPriceLadder(itemID, econ)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil, nil end
	local effEcon = activeEconomy(econ)

	local db = safeTable(_G.MerchantMasterDB)
	local ahRoot = db and safeTable(db.ahLots)
	local econLots = ahRoot and safeTable(ahRoot[effEcon])
	local lotsRec = econLots and safeTable(econLots[id])
	local rawLots = lotsRec and lotsRec.lots or nil
	local lotsAt = (lotsRec and safeNumber(lotsRec.at)) or 0

	local pricing = safeTable(ns.Pricing)
	local hasDepthFn = (pricing ~= nil and type(pricing.GetItemSnapshotDepth) == "function")

	if rawLots and hasDepthFn then
		local depthAt = 0
		if type(pricing.GetSnapshotMeta) == "function" then
			local okM, meta = pcall(pricing.GetSnapshotMeta, effEcon, true)
			if okM and safeTable(meta) then
				depthAt = safeNumber(meta.updatedAt) or 0
			end
		end
		if lotsAt >= depthAt then
			local lotsLadder = normalizeLadderEntries(rawLots, false)
			if lotsLadder then
				return lotsLadder, "Browse"
			end
			local okD, rawD = pcall(pricing.GetItemSnapshotDepth, id, effEcon, true)
			if okD and safeTable(rawD) then
				local depthLadder = normalizeLadderEntries(rawD, false)
				if depthLadder then return depthLadder, "Snapshot" end
			end
			return nil, nil
		else
			local okD, rawD = pcall(pricing.GetItemSnapshotDepth, id, effEcon, true)
			if okD and safeTable(rawD) then
				local depthLadder = normalizeLadderEntries(rawD, false)
				if depthLadder then return depthLadder, "Snapshot" end
			end
			local lotsLadder = normalizeLadderEntries(rawLots, false)
			if lotsLadder then
				return lotsLadder, "Browse"
			end
			return nil, nil
		end
	elseif rawLots then
		local lotsLadder = normalizeLadderEntries(rawLots, false)
		if lotsLadder then
			return lotsLadder, "Browse"
		end
	elseif hasDepthFn then
		local okD, rawD = pcall(pricing.GetItemSnapshotDepth, id, effEcon, true)
		if okD and safeTable(rawD) then
			local depthLadder = normalizeLadderEntries(rawD, false)
			if depthLadder then return depthLadder, "Snapshot" end
		end
	end
	return nil, nil
end

local function computeDEMoatFromLadder(ladder, deValue, minProfitPerUnit, maxSpendCopper, minRoiPct)
	if not safeTable(ladder) or not deValue or deValue <= 0 then return nil end
	local minP = math.max(0, safeNumber(minProfitPerUnit) or 0)
	local roiPctMin = math.max(0, safeNumber(minRoiPct) or 0)
	local cap = math.floor(safeNumber(maxSpendCopper) or 0)
	local profitableQty, listedQty, totalCost = 0, 0, 0
	local moatTiers = {}
	local wallPrice = nil
	for i = 1, #ladder do
		local t = ladder[i]
		if t and t.price and t.price > 0 and t.qty and t.qty > 0 then
			listedQty = listedQty + t.qty
			local unitProfit = deValue - t.price
			local effMinP = SE._deEffMinProfit(t.price, minP, roiPctMin)
			if unitProfit > 0 and unitProfit >= effMinP then
				local take = t.qty
				if cap > 0 then
					take = math.min(take, math.floor((cap - totalCost) / t.price))
				end
				if take > 0 then
					profitableQty = profitableQty + take
					totalCost = totalCost + (t.price * take)
					if #moatTiers < 5 then
						moatTiers[#moatTiers + 1] = {
							price = t.price,
							qty = take,
							profitPerUnit = unitProfit,
						}
					end
				end
			elseif not wallPrice then
				wallPrice = t.price
			end
		end
	end
	if profitableQty <= 0 then
		return nil, listedQty, wallPrice
	end
	local totalRevenue = deValue * profitableQty
	local totalProfit = totalRevenue - totalCost
	local avgBuyPrice = totalCost / profitableQty
	return {
		profitableQty = profitableQty,
		listedQty = listedQty,
		totalCost = totalCost,
		totalRevenue = totalRevenue,
		totalProfit = totalProfit,
		avgBuyPrice = avgBuyPrice,
		roiPct = totalCost > 0 and ((totalProfit / totalCost) * 100) or 0,
		moatTiers = moatTiers,
		wallPrice = wallPrice,
	}, listedQty, wallPrice
end

local function applyDEMoatFields(deal, moat, fallbackMinPrice, fallbackQty, deValue, profitPerUnit)
	if moat then
		deal.profitableQty = moat.profitableQty
		deal.listedQty = math.max(moat.listedQty or 0, safeNumber(fallbackQty) or 0, moat.profitableQty)
		deal.quantity = moat.profitableQty
		deal.buyQty = moat.profitableQty
		deal.totalCost = moat.totalCost
		deal.totalRevenue = moat.totalRevenue
		deal.totalProfit = moat.totalProfit
		deal.avgBuyPrice = moat.avgBuyPrice
		deal.roiPct = moat.roiPct
		deal.depthVerified = true
		deal.moatTiers = moat.moatTiers
		deal.wallPrice = moat.wallPrice
		return
	end
	local count = math.max(1, math.floor(safeNumber(fallbackQty) or 1))
	local minP = math.max(0, math.floor(safeNumber(fallbackMinPrice) or 0))
	local rev = math.floor((safeNumber(deValue) or 0) * count + 0.5)
	local cost = minP * count
	deal.listedQty = count
	deal.profitableQty = count
	deal.quantity = count
	deal.buyQty = count
	deal.totalCost = cost
	deal.totalRevenue = rev
	deal.totalProfit = (safeNumber(profitPerUnit) or 0) * count
	deal.avgBuyPrice = minP
	deal.roiPct = (minP > 0) and (((safeNumber(profitPerUnit) or 0) / minP) * 100) or 0
	deal.depthVerified = (count <= 1)
	deal.moatTiers = nil
	deal.wallPrice = nil
end

local function resolveDECutRate(econOverride, ahCutOverride)
	local explicit = safeNumber(ahCutOverride)
	if explicit ~= nil and explicit >= 0 and explicit < 0.99 then
		return explicit
	end
	if type(ns.GetDynamicAHCut) == "function" then
		local ok, c = pcall(ns.GetDynamicAHCut, econOverride)
		local cn = ok and safeNumber(c) or nil
		if cn ~= nil and cn >= 0 and cn < 0.99 then
			return cn
		end
	end
	return SE.GetDynamicAuctionCut()
end

local function resolveDEEffectiveValues(rawNet, rawAsNet, rawGross, rawAsGross, useAS, applyAHCut, hasSalvagerBonus, ahCutOverride)
	local asMult = 1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20)
	local allowAS = (hasSalvagerBonus ~= false)
	local cutRate = resolveDECutRate(nil, ahCutOverride)
	local netMult = math.max(0.01, 1 - cutRate)
	local deNet = safeNumber(rawNet)
	local deGross = safeNumber(rawGross)
	if deNet == nil and deGross ~= nil then
		deNet = math.floor(deGross * netMult + 0.5)
	end
	if deNet == nil then return nil end
	deNet = math.floor(deNet)
	if deGross == nil then
		deGross = math.floor((deNet / netMult) + 0.5)
	else
		deGross = math.floor(deGross + 0.5)
	end
	local deAsNet = safeNumber(rawAsNet)
	if deAsNet ~= nil then
		deAsNet = math.floor(deAsNet)
	elseif allowAS and safeNumber(rawAsGross) ~= nil then
		deAsNet = math.floor(safeNumber(rawAsGross) * netMult + 0.5)
	else
		deAsNet = allowAS and math.floor(deNet * asMult + 0.5) or deNet
	end
	local deAsGross = safeNumber(rawAsGross)
	if deAsGross ~= nil then
		deAsGross = math.floor(deAsGross + 0.5)
	else
		deAsGross = allowAS and math.floor(deGross * asMult + 0.5) or deGross
	end
	local cutOn = (applyAHCut ~= false)
	local deDisplayValue = useAS and deAsGross or deGross
	local deValue
	if cutOn then
		deValue = useAS and deAsNet or deNet
	else
		deValue = deDisplayValue
	end
	return deValue, deDisplayValue, deNet, deAsNet, deGross, deAsGross
end

local function recalcDEDealMoatFromQueue(deal, useAS, minProfit, applyAHCut, maxSpendCopper)
	local rawQueue = safeTable(deal._rawBuyQueue)
	if not rawQueue then
		local existing = safeTable(deal.buyQueue)
		if not existing then return 0 end
		rawQueue = {}
		for i = 1, #existing do
			rawQueue[i] = existing[i]
		end
		deal._rawBuyQueue = rawQueue
	end
	local minP = math.max(0, safeNumber(minProfit) or 0)
	local settings = SE.GetSettings()
	local minRoiPct = math.max(0, safeNumber(settings.deMinRoiPct) or 0)
	local cap = math.floor(safeNumber(maxSpendCopper) or settings.deMaxSpendCopper or 0)
	local useASBool = (useAS == true)
	local cutOn
	if applyAHCut ~= nil then
		cutOn = (applyAHCut == true)
	else
		cutOn = (settings.deApplyAHCut ~= false)
	end
	local econ = activeEconomy(deal.economy)
	local cutRate = resolveDECutRate(econ)
	local sameCut = (deal.ahCutRate == nil) or (math.abs(deal.ahCutRate - cutRate) < 1e-6)
	local sameSettings = (deal.usedArcaneSalvager ~= nil and deal.usedAHCut ~= nil)
		and ((deal.usedArcaneSalvager == true) == useASBool)
		and ((deal.usedAHCut ~= false) == cutOn)
		and sameCut
	local n = #rawQueue
	local outQueue = {}
	local writeIdx = 0
	local spentSoFar = 0
	local dealBd = nil
	if not sameSettings then
		dealBd = safeTable(deal.deBreakdown)
	end
	for i = 1, n do
		local e = safeTable(rawQueue[i])
		if e then
			local buyAmt = math.floor(safeNumber(e.buyoutAmount) or 0)
			local fitsCap = (cap <= 0) or (buyAmt > 0 and (spentSoFar + buyAmt) <= cap)
			local eQty = math.max(1, math.floor(safeNumber(e.lotQty) or safeNumber(e.quantity) or 1))
			local eEffMinP = SE._deEffMinProfit(e.unitBuyout, minP, minRoiPct)
			local eBdCheck = safeTable(e.deBreakdown)
			local eHasMissing = (eBdCheck and (safeNumber(eBdCheck.missingPriceCount) or 0) > 0) or false
			if (not eHasMissing) and sameSettings and e.deValue ~= nil and e.profitPerUnit ~= nil and e.totalProfit ~= nil then
				if fitsCap and e.totalProfit > 0 and e.profitPerUnit >= eEffMinP then
					writeIdx = writeIdx + 1
					spentSoFar = spentSoFar + buyAmt
					outQueue[writeIdx] = e
				end
			elseif not eHasMissing then
				local eHasOwnNet = (safeNumber(e.deNet) ~= nil)
				local eBd = safeTable(e.deBreakdown)
				local rawNet = eHasOwnNet and e.deNet or deal.deNet
				local rawAsNet = e.deAsNet ~= nil and e.deAsNet or ((not eHasOwnNet) and deal.deAsNet or nil)
				local rawGross = (eBd and eBd.grossCopper) or e.deGross or ((not eHasOwnNet) and ((dealBd and dealBd.grossCopper) or deal.deGross) or nil)
				local rawAsGross = (eBd and eBd.asGrossCopper) or e.deAsGross or ((not eHasOwnNet) and ((dealBd and dealBd.asGrossCopper) or deal.deAsGross) or nil)
				local eCut = safeNumber(e.ahCutRate) or safeNumber(eBd and eBd.ahCutRate) or safeNumber(deal.ahCutRate)
				if eCut ~= nil and math.abs(eCut - cutRate) > 1e-6 and rawGross ~= nil then
					rawNet = nil
					rawAsNet = nil
				end
				local eHasSB = e.hasSalvagerBonus
				if eHasSB == nil and eBd then eHasSB = eBd.hasSalvagerBonus end
				if eHasSB == nil then eHasSB = deal.hasSalvagerBonus end
				if eHasSB == nil and dealBd then eHasSB = dealBd.hasSalvagerBonus end
				local eDeVal, eDispVal, eNet, eAsNet, eGross, eAsGross = resolveDEEffectiveValues(rawNet, rawAsNet, rawGross, rawAsGross, useASBool, cutOn, eHasSB, cutRate)
				if eDeVal then
					e.deNet = eNet
					e.deAsNet = eAsNet
					e.deGross = eGross
					e.deAsGross = eAsGross
					e.deDisplayValue = eDispVal
					e.deValue = eDeVal
					e.ahCutRate = cutRate
					e.hasSalvagerBonus = eHasSB
					e.profitPerUnit = math.floor(eDeVal - e.unitBuyout + 0.5)
					e.totalProfit = math.floor(eDeVal * eQty + 0.5) - e.buyoutAmount
					if fitsCap and e.totalProfit > 0 and e.profitPerUnit >= eEffMinP then
						writeIdx = writeIdx + 1
						spentSoFar = spentSoFar + buyAmt
						outQueue[writeIdx] = e
					end
				end
			end
		end
	end
	deal.buyQueue = outQueue
	deal.usedArcaneSalvager = useASBool
	deal.usedAHCut = cutOn
	deal.ahCutRate = cutRate
	deal.listingCount = writeIdx
	deal.remainingListings = writeIdx
	if writeIdx <= 0 then
		deal.auctionID = nil
		deal.buyoutAmount = nil
		deal.nextBuyQty = 0
		deal.profitableQty = 0
		deal.quantity = 0
		deal.buyQty = 0
		deal.totalCost = 0
		deal.totalRevenue = 0
		deal.totalProfit = 0
		deal.profitPerUnit = 0
		deal.roiPct = 0
		deal.moatTiers = {}
		return 0
	end
	local queue = outQueue
	local profQty, totCost, totRev = 0, 0, 0
	local tiersOrder = {}
	local tierCount = 0
	for i = 1, writeIdx do
		local e = queue[i]
		profQty = profQty + e.quantity
		totCost = totCost + e.buyoutAmount
		totRev = totRev + math.floor((e.deValue or 0) * e.quantity + 0.5)
		local pKey = e.unitBuyout
		local tm = nil
		for ti = 1, tierCount do
			if tiersOrder[ti].price == pKey then
				tm = tiersOrder[ti]
				break
			end
		end
		if not tm and tierCount < 5 then
			tm = { price = pKey, qty = 0, profitPerUnit = e.profitPerUnit or 0 }
			tierCount = tierCount + 1
			tiersOrder[tierCount] = tm
		end
		if tm then
			tm.qty = tm.qty + e.quantity
		end
	end
	local first = queue[1]
	deal.auctionID = first.auctionID
	deal.buyoutAmount = first.buyoutAmount
	deal.nextBuyQty = first.quantity
	deal.ahPrice = first.unitBuyout
	deal.buyUnit = first.unitBuyout
	deal.itemLink = first.itemLink or deal.itemLink
	deal.quality = first.quality or deal.quality
	deal.ilvl = first.ilvl or deal.ilvl
	deal.deValue = first.deValue
	deal.deDisplayValue = first.deDisplayValue or deal.deDisplayValue
	deal.deNet = first.deNet or deal.deNet
	deal.deAsNet = first.deAsNet or deal.deAsNet
	deal.deGross = first.deGross or deal.deGross
	deal.deAsGross = first.deAsGross or deal.deAsGross
	deal.deMinNet = first.deMinNet or deal.deMinNet
	deal.deMaxNet = first.deMaxNet or deal.deMaxNet
	deal.dePrimarySummary = first.dePrimarySummary or deal.dePrimarySummary
	deal.deBreakdown = first.deBreakdown or deal.deBreakdown
	if first.isEstimated ~= nil then
		deal.isEstimated = (first.isEstimated == true)
		deal.estimateReason = first.estimateReason
	end
	deal.linkVerified = (first.itemLink ~= nil)
	deal.profitPerUnit = first.profitPerUnit
	deal.profitableQty = profQty
	deal.quantity = profQty
	deal.buyQty = profQty
	deal.listedQty = math.max(safeNumber(deal.listedQty) or 0, profQty)
	deal.totalCost = totCost
	deal.totalRevenue = totRev
	deal.totalProfit = totRev - totCost
	deal.avgBuyPrice = profQty > 0 and (totCost / profQty) or first.unitBuyout
	deal.roiPct = totCost > 0 and (((totRev - totCost) / totCost) * 100) or 0
	deal.depthVerified = true
	deal.moatTiers = tiersOrder
	deal.highSingleCastVariance = (profQty < 5)
		and (safeNumber(deal.deMinNet) ~= nil and deal.deMinNet < math.floor((first.unitBuyout or 0) * 0.50))
	deal.actionChip = "DE"
	return writeIdx
end

local function evaluateDECandidate(itemID, minPrice, qty, source, extra)
	if minPrice <= 0 then return nil, false end
	if type(ns.GetItemDEBreakdown) ~= "function" then return nil, false end
	if extra and extra.isCommodity == true then return nil, false end
	if type(ns.DE_NON_DISENCHANTABLE) == "table" and ns.DE_NON_DISENCHANTABLE[itemID] then
		return nil, false
	end
	local preQual = extra and safeNumber(extra.quality) or nil
	if preQual ~= nil and (preQual < 2 or preQual > 4) then
		return nil, false
	end

	local itemLink = extra and safeString(extra.itemLink) or nil
	local instCid, instSid, instEloc = nil, nil, nil
	local instantFn = extra and extra._instantFn
	if instantFn == nil then
		local cItem = safeTable(_G.C_Item)
		instantFn = (cItem and cItem.GetItemInfoInstant) or _G.GetItemInfoInstant
	end
	if type(instantFn) == "function" then
		local okInst, _, _, _, equipLoc, _, classID, subclassID = pcall(instantFn, itemLink or itemID)
		if okInst then
			instCid = safeNumber(classID)
			instEloc = safeString(equipLoc)
			instSid = safeNumber(subclassID)
			if instCid ~= nil and instCid ~= 2 and instCid ~= 4 then
				return nil, false
			end
			if instEloc and DE_EXCLUDED_LOCS[instEloc] then
				return nil, false
			end
			if instCid == 2 and (instSid == 20 or instSid == 16) then return nil, false end
			if instCid == 4 and instSid == 5 then return nil, false end
		end
	end

	local itemKey = extra and safeTable(extra.itemKey) or nil
	local hintIlvl = itemKey and safeNumber(itemKey.itemLevel) or nil
	if hintIlvl and hintIlvl <= 0 then hintIlvl = nil end
	local hintMeta = nil
	if extra and safeTable(extra.hintMeta) then
		hintMeta = extra.hintMeta
	elseif preQual ~= nil or hintIlvl ~= nil then
		local scratch = extra and safeTable(extra._hintScratch)
		if scratch then
			scratch.quality = preQual
			scratch.ilvl = hintIlvl
			scratch.classID = instCid
			scratch.subclassID = instSid
			scratch.equipLoc = instEloc
			hintMeta = scratch
		else
			hintMeta = {
				quality = preQual,
				ilvl = hintIlvl,
				classID = instCid,
				subclassID = instSid,
				equipLoc = instEloc,
			}
		end
	end

	if minPrice > SE.MAX_DE_LOAD_PRICE then
		local hasPacked = type(ns.DE_EQUIP_PACKED) == "table" and ns.DE_EQUIP_PACKED[itemID] ~= nil
		local hasHintFull = hintMeta ~= nil
			and safeNumber(hintMeta.quality) ~= nil
			and safeNumber(hintMeta.ilvl) ~= nil
			and hintMeta.ilvl > 0
		if not hasPacked and not hasHintFull then
			local hasStatic = type(ns.DE_ITEM_META) == "table" and ns.DE_ITEM_META[itemID] ~= nil
			local db = safeTable(_G.MerchantMasterDB)
			local mc = db and safeTable(db.deItemMetaCache)
			local hasDbMeta = mc and mc[itemID] ~= nil
			if not hasStatic and not hasDbMeta then
				local hasCachedInfo = (itemLink and readItemInfoSafe(itemLink) ~= nil) or (readItemInfoSafe(itemID) ~= nil)
				if not hasCachedInfo then
					return nil, false
				end
			end
		end
	end

	local settings = (extra and extra.settings) or SE.GetSettings()
	local maxSpend = math.floor(safeNumber(extra and (extra.deMaxSpendCopper or extra.maxSpendCopper)) or settings.deMaxSpendCopper or 0)
	if maxSpend > 0 and minPrice > maxSpend then
		return nil, false
	end
	local minProfit = (extra and safeNumber(extra.minProfitCopper))
	if minProfit == nil then minProfit = settings.deMinProfitCopper or 0 end
	local minRoiPct = (extra and safeNumber(extra.deMinRoiPct))
	if minRoiPct == nil then minRoiPct = settings.deMinRoiPct or 0 end
	local effMinProfit = SE._deEffMinProfit(minPrice, minProfit, minRoiPct)
	local useAS
	if extra and extra.useArcaneSalvager ~= nil then
		useAS = (extra.useArcaneSalvager == true)
	else
		useAS = (settings.deUseArcaneSalvager == true)
	end
	local applyAHCut
	if extra and extra.applyAHCut ~= nil then
		applyAHCut = (extra.applyAHCut == true)
	else
		applyAHCut = (settings.deApplyAHCut ~= false)
	end
	local statsBucket = extra and safeTable(extra.statsBucket) or nil
	local econ = activeEconomy(extra and extra.econ)
	local cutRate = resolveDECutRate(econ, extra and extra.ahCutRate)

	-- Stage 1 (Ultra-Light Check): O(1) fast bucket EV pre-filter (zero breakdown/moat work on unprofitable gear)
	local usedStage1 = false
	local countedEstimated = false
	if ns.GetItemDEBreakdown == ns._defaultGetItemDEBreakdown
		and type(ns.GetFastDEExpectedValue) == "function"
		and type(ns.IsItemDisenchantable) == "function" then
		local okDE, errDE, meta = ns.IsItemDisenchantable(itemID, itemLink, hintMeta)
		if errDE == "uncached" then
			return nil, true
		end
		if not okDE or not safeTable(meta) then
			return nil, false
		end
		usedStage1 = true
		if statsBucket then
			statsBucket.equipScanned = (statsBucket.equipScanned or 0) + 1
		end
		local hasObs = (type(ns.HasDEObservations) == "function")
			and (ns.HasDEObservations(itemID, meta.classID, meta.quality, meta.ilvl) == true)
		if not hasObs then
			local fastFn = (type(ns.GetFastNormalizedDEValue) == "function")
				and ns.GetFastNormalizedDEValue or ns.GetFastDEExpectedValue
			local fastVal, fastEst, fastMiss = fastFn(meta.classID, meta.quality, meta.ilvl, useAS, applyAHCut, econ, cutRate, true)
			local fv = safeNumber(fastVal)
			if fv == nil or (safeNumber(fastMiss) or 0) > 0 then
				return nil, false
			end
			if fastEst == true and statsBucket then
				statsBucket.estimated = (statsBucket.estimated or 0) + 1
				countedEstimated = true
			end
			if fv <= minPrice or (fv - minPrice) < effMinProfit then
				return nil, false
			end
		end
	end

	-- Stage 2 (Full Breakdown + Display Meta + Buy Moat): profitable hits or mocked/fallback breakdown path
	local bd, err = ns.GetItemDEBreakdown(itemID, itemLink, true, hintMeta, econ, cutRate)
	if err == "uncached" then
		return nil, true
	end
	if not bd or bd.netCopper == nil or (safeNumber(bd.missingPriceCount) or 0) > 0 then
		return nil, false
	end

	if not usedStage1 and statsBucket then
		statsBucket.equipScanned = (statsBucket.equipScanned or 0) + 1
	end
	if bd.isEstimated == true and not countedEstimated and statsBucket then
		statsBucket.estimated = (statsBucket.estimated or 0) + 1
	end

	local bdNet = bd.netCopper
	local bdAsNet = bd.asNetCopper
	if bd.ahCutRate ~= nil and math.abs(bd.ahCutRate - cutRate) > 1e-6 and bd.grossCopper ~= nil then
		bdNet = nil
		bdAsNet = nil
	end
	local deValue, deDisplayValue, deNet, deAsNet, deGross, deAsGross = resolveDEEffectiveValues(
		bdNet, bdAsNet, bd.grossCopper, bd.asGrossCopper, useAS, applyAHCut, bd.hasSalvagerBonus, cutRate
	)
	if not deValue or deValue <= minPrice then
		return nil, false
	end
	local profitPerUnit = deValue - minPrice
	if profitPerUnit < effMinProfit then
		return nil, false
	end

	local count = math.max(1, math.floor(safeNumber(qty) or 1))
	local itemName, itemIcon, itemQuality, resolvedLink = getItemDisplayMeta(itemID, itemLink)
	local idKey = makeDEDealKey(itemID, itemKey)
	local isScaledVariant = itemKey ~= nil and ((safeNumber(itemKey.itemLevel) or 0) ~= 0 or (safeNumber(itemKey.itemSuffix) or 0) ~= 0)
	local moat = nil
	if not isScaledVariant then
		local ladder = getItemPriceLadder(itemID, econ)
		if ladder and (not ladder[1] or ladder[1].price >= minPrice) then
			moat = computeDEMoatFromLadder(ladder, deValue, minProfit, maxSpend, minRoiPct)
		end
	end

	local deal = {
		idKey = idKey,
		kind = "item",
		mode = "de",
		economy = econ,
		itemID = itemID,
		itemKey = itemKey,
		itemName = itemName,
		icon = itemIcon,
		quality = itemQuality or bd.quality or preQual,
		ilvl = bd.ilvl,
		className = bd.className,
		itemLink = itemLink or resolvedLink,
		isCommodity = false,
		ahPrice = minPrice,
		buyUnit = minPrice,
		deValue = deValue,
		deDisplayValue = deDisplayValue,
		deNet = deNet,
		deAsNet = deAsNet,
		deGross = deGross,
		deAsGross = deAsGross,
		deMinNet = bd.minNetCopper,
		deMaxNet = bd.maxNetCopper,
		dePrimarySummary = bd.primarySummary or "",
		deBreakdown = bd,
		isNormalizedDE = (bd.isNormalized ~= false),
		missingPriceCount = safeNumber(bd.missingPriceCount) or 0,
		isEstimated = (bd.isEstimated == true),
		estimateReason = bd.estimateReason,
		usedArcaneSalvager = useAS,
		usedAHCut = applyAHCut,
		ahCutRate = cutRate,
		hasSalvagerBonus = bd.hasSalvagerBonus,
		linkVerified = (itemLink ~= nil),
		profitPerUnit = profitPerUnit,
		source = source or "Snapshot",
		status = "unverified",
		actionChip = "DE",
		foundAt = nowMono(),
	}
	applyDEMoatFields(deal, moat, minPrice, count, deValue, profitPerUnit)
	deal.highSingleCastVariance = ((deal.profitableQty or count) < 5)
		and (safeNumber(deal.deMinNet) ~= nil and deal.deMinNet < math.floor(minPrice * 0.50))
	return deal, false
end

function SE.IngestBrowseBatch(rows, econOverride, opts)
	local list = safeTable(rows)
	if not list then return 0 end

	-- Hoist settings, thresholds, economy, and scratch table outside the per-row loop (B5)
	local optsTbl = safeTable(opts)
	local settings = SE.GetSettings()
	local econ = activeEconomy(econOverride)
	local now = nowMono()
	if cacheTrack.lastIngestEcon ~= econ then
		for i = #SE.deDeals, 1, -1 do
			local d = SE.deDeals[i]
			if d and d.economy ~= nil and d.economy ~= econ then
				removeModeDealByKey(SE.deDeals, SE.deDealsByKey, d.idKey)
				deDealsDirty = true
			end
		end
		for i = #SE.vendorDeals, 1, -1 do
			local d = SE.vendorDeals[i]
			if d and d.economy ~= nil and d.economy ~= econ then
				removeModeDealByKey(SE.vendorDeals, SE.vendorDealsByKey, d.idKey)
				vendorDealsDirty = true
			end
		end
	end
	cacheTrack.lastIngestEcon = econ
	local autoVendor = settings.vendorAutoFromBrowse ~= false
	if optsTbl and optsTbl.autoVendor ~= nil then
		autoVendor = (optsTbl.autoVendor == true)
	end
	local autoDE = settings.deAutoFromBrowse ~= false
	if optsTbl and optsTbl.autoDE ~= nil then
		autoDE = (optsTbl.autoDE == true)
	end
	local minProfit = (optsTbl and safeNumber(optsTbl.minProfitCopper)) or settings.vendorMinProfitCopper or 0
	local includeComm = settings.vendorIncludeCommodities ~= false
	if optsTbl and optsTbl.includeCommodities ~= nil then
		includeComm = (optsTbl.includeCommodities == true)
	end
	local vendorExtra = {
		settings = settings,
		econ = econ,
		minProfitCopper = minProfit,
		includeCommodities = includeComm,
		itemKey = nil,
		itemLink = nil,
		isCommodity = nil,
	}
	local deUseAS = (settings.deUseArcaneSalvager == true)
	if optsTbl and optsTbl.deUseArcaneSalvager ~= nil then
		deUseAS = (optsTbl.deUseArcaneSalvager == true)
	elseif optsTbl and optsTbl.useArcaneSalvager ~= nil then
		deUseAS = (optsTbl.useArcaneSalvager == true)
	end
	local deApplyCut = (settings.deApplyAHCut ~= false)
	if optsTbl and optsTbl.deApplyAHCut ~= nil then
		deApplyCut = (optsTbl.deApplyAHCut == true)
	elseif optsTbl and optsTbl.applyAHCut ~= nil then
		deApplyCut = (optsTbl.applyAHCut == true)
	end
	local cItem = safeTable(_G.C_Item)
	local instantFn = (cItem and cItem.GetItemInfoInstant) or _G.GetItemInfoInstant
	local deExtra = {
		settings = settings,
		econ = econ,
		minProfitCopper = (optsTbl and safeNumber(optsTbl.deMinProfitCopper)) or settings.deMinProfitCopper or 0,
		useArcaneSalvager = deUseAS,
		applyAHCut = deApplyCut,
		itemKey = nil,
		itemLink = nil,
		quality = nil,
		isCommodity = nil,
		statsBucket = autoDE and SE.deScanStats or nil,
		_hintScratch = {},
		_instantFn = instantFn,
	}
	if autoDE and (SE.deScanStats.source == nil or SE.deScanStats.source == "Snapshot") then
		SE.deScanStats.source = "Browse"
	end

	local flagged = 0
	local deFlagged = 0
	local validSeen = 0
	local evalActive = (#list > 0) and beginSniperEval() or false
	for i = 1, #list do
		local row = safeTable(list[i])
		if row then
			local itemKey = safeTable(row.itemKey)
			local itemID = safeNumber(row.itemID) or (itemKey and safeNumber(itemKey.itemID))
			local minPrice = safeNumber(row.minPrice)
			local totalQty = math.max(1, math.floor(safeNumber(row.totalQuantity) or 1))
			local itemLink = safeString(row.itemLink)
			local quality = safeNumber(row.quality)
			local isComm = safeBool(row.isCommodity)

			if itemID and itemID > 0 and minPrice and minPrice > 0 then
				validSeen = validSeen + 1
				if autoDE then
					SE.deScanStats.totalSeen = (SE.deScanStats.totalSeen or 0) + 1
				end
				local id = math.floor(itemID)
				local p = math.floor(minPrice)
				local cacheKey = makeItemKeySignature(id, itemKey) or id
				local cachedRow = SE.browseCache[cacheKey]
				if type(cachedRow) == "table" then
					cachedRow.sig = cacheKey
					cachedRow.itemID = id
					cachedRow.itemKey = itemKey
					cachedRow.minPrice = p
					cachedRow.totalQuantity = totalQty
					cachedRow.itemLink = itemLink
					cachedRow.quality = quality
					cachedRow.isCommodity = isComm
					cachedRow.economy = econ
					cachedRow.updatedAt = now
					if isComm ~= true then
						cachedRow.deKey = cachedRow.deKey or makeDEDealKey(id, itemKey)
					else
						cachedRow.deKey = nil
					end
				else
					SE.browseCache[cacheKey] = {
						sig = cacheKey,
						itemID = id,
						itemKey = itemKey,
						minPrice = p,
						totalQuantity = totalQty,
						itemLink = itemLink,
						quality = quality,
						isCommodity = isComm,
						economy = econ,
						updatedAt = now,
						deKey = (isComm ~= true) and makeDEDealKey(id, itemKey) or nil,
					}
					cacheTrack.browseCount = cacheTrack.browseCount + 1
				end
				if autoVendor then
					vendorExtra.itemKey = itemKey
					vendorExtra.itemLink = itemLink
					vendorExtra.isCommodity = isComm
					local deal, uncached = evaluateVendorCandidate(id, p, totalQty, "Browse", vendorExtra)
					if deal then
						upsertVendorDeal(deal)
						flagged = flagged + 1
					elseif uncached then
						queueUnresolvedVendor(cacheKey, id, {
							itemID = id,
							itemKey = itemKey,
							minPrice = p,
							totalQuantity = totalQty,
							itemLink = itemLink,
							isCommodity = isComm,
							economy = econ,
							source = "Browse",
						})
					end
				end
				if autoDE and isComm ~= true then
					deExtra.itemKey = itemKey
					deExtra.itemLink = itemLink
					deExtra.quality = quality
					deExtra.isCommodity = isComm
					local deDeal, deUncached = evaluateDECandidate(id, p, totalQty, "Browse", deExtra)
					if deDeal then
						upsertDEDeal(deDeal)
						deFlagged = deFlagged + 1
					elseif deUncached then
						queueUnresolvedDE(cacheKey, id, {
							itemID = id,
							itemKey = itemKey,
							minPrice = p,
							totalQuantity = totalQty,
							itemLink = itemLink,
							quality = quality,
							isCommodity = isComm,
							economy = econ,
							source = "Browse",
						})
					end
				end
			end
		end
	end
	endSniperEval(evalActive)

	if cacheTrack.browseCount > (SE.MAX_BROWSE_CACHE or 4000) then
		trimBrowseCache(SE.MAX_BROWSE_CACHE)
	end

	if autoDE and validSeen > 0 then
		SE.deScanStats.uncachedPending = countPendingDE()
		SE.deScanStats.profitable = #SE.deDeals
		SE.deScanStats.lastAt = now
	end

	if SE.scan.active and SE.scan.awaitingBrowse and validSeen > 0 then
		SE.scan.browseSeen = (SE.scan.browseSeen or 0) + validSeen
		setStatusText(string.format("Stage 1/2: Sweeping all AH lowest prices (%d seen)...", SE.scan.browseSeen))
		notify("scan_progress", SE.GetScanProgress())
	end

	if flagged > 0 then
		-- Defer sortVendorDeals() + notify("vendor_deals") until OnBrowseScanComplete (B5)
		vendorDealsDirty = true
	end
	if deFlagged > 0 then
		deDealsDirty = true
	end
	return flagged, deFlagged
end

-- Alias matching MarketScan Wave B hook signature
SE.OnBrowseBatch = SE.IngestBrowseBatch

function SE.OnBrowseScanComplete(econOverride, partial)
	local econ = activeEconomy(econOverride)
	local isPartial = (partial == true)
	local completeAt = nowMono()
	if not isPartial then
		SE.scan.lastBrowseAt = completeAt
		SE.scan.lastBrowseEcon = econ
		SE.scan.lastCompleteBrowseStart = SE.scan.browseStartMono or (completeAt - SE.BROWSE_FRESH_TTL)
	end
	SE.scan.browseStartMono = nil
	flushDeferredVendorDeals()
	flushDeferredDEDeals()
	SE.deScanStats.uncachedPending = countPendingDE()
	SE.deScanStats.profitable = #SE.deDeals
	if (SE.deScanStats.totalSeen or 0) > 0 or (SE.deScanStats.equipScanned or 0) > 0 or #SE.deDeals > 0 then
		SE.deScanStats.lastAt = completeAt
	end
	notify("browse_complete", {
		economy = econ,
		partial = isPartial,
		vendorCount = #SE.vendorDeals,
		deCount = #SE.deDeals,
	})
	-- Stage 1 -> Stage 2 automatic transition: drill ONLY live browse hits from this sweep
	if SE.scan.active and SE.scan.awaitingBrowse then
		SE.scan.awaitingBrowse = false
		SE.scan.startedBrowse = false
		if not isAHOpen() then
			SE.StopGapScan("Auction House closed.")
			return
		end
		if type(startGapDrillStage) == "function" then
			local drillOpts = {}
			for k, v in pairs(SE.scan.opts or {}) do drillOpts[k] = v end
			if not isPartial then
				drillOpts.browseOnly = true
				drillOpts.minUpdatedAt = SE.scan.lastCompleteBrowseStart
			else
				drillOpts.browseOnly = false
				drillOpts.minUpdatedAt = nil
			end
			startGapDrillStage(drillOpts, econ, true)
		end
	end
end

function SE.OnBrowseScanCancelled(econOverride, partial)
	SE.scan.browseStartMono = nil
	flushDeferredVendorDeals()
	flushDeferredDEDeals()
	if SE.scan.active and SE.scan.awaitingBrowse then
		SE.scan.awaitingBrowse = false
		SE.scan.startedBrowse = false
		SE.StopGapScan("Browse scan cancelled.")
	end
end

function SE.ScanSnapshotForVendorDeals(econOverride, opts)
	opts = safeTable(opts) or {}
	local econ = activeEconomy(econOverride or opts.econ)
	local snapItems = hydrateSnapshotItems(econ)
	if not snapItems then
		setStatusText("No snapshot data available for vendor scan.")
		return SE.vendorDeals
	end

	if opts.append ~= true then
		clearStaleVendorDeals()
	end

	local settings = SE.GetSettings()
	local minProfit = safeNumber(opts.vendorMinProfitCopper)
	if minProfit == nil then minProfit = safeNumber(opts.minProfitCopper) end
	if minProfit == nil then minProfit = safeNumber(opts.minProfit) end
	if minProfit == nil then minProfit = settings.vendorMinProfitCopper or 0 end
	local includeComm = settings.vendorIncludeCommodities ~= false
	if opts.vendorIncludeCommodities ~= nil then
		includeComm = (opts.vendorIncludeCommodities == true)
	elseif opts.includeCommodities ~= nil then
		includeComm = (opts.includeCommodities == true)
	end
	local vendorExtra = {
		settings = settings,
		econ = econ,
		minProfitCopper = minProfit,
		includeCommodities = includeComm,
	}

	local found = 0
	local seenIDs = {}
	local db = safeTable(_G.MerchantMasterDB)
	local ahRoot = db and safeTable(db.ahPrices)
	local ahEcon = ahRoot and safeTable(ahRoot[econ])
	local evalActive = beginSniperEval()
	for idKey, rec in pairs(snapItems) do
		local id = safeNumber(idKey)
		local rt = safeTable(rec)
		if id and id > 0 and rt then
			local intId = math.floor(id)
			seenIDs[intId] = true
			local minP = safeNumber(rt.minBuyout)
			local snapQty = safeNumber(rt.qty) or 0
			local snapAt = safeNumber(rt.updatedAt) or 0
			local srcLabel = "Snapshot"
			local ahRec = ahEcon and safeTable(ahEcon[intId]) or nil
			if ahRec and (safeNumber(ahRec.at) or 0) > snapAt then
				if ahRec.absent == true or not safeNumber(ahRec.price) or ahRec.price <= 0 or (safeNumber(ahRec.qty) or 0) <= 0 then
					minP, snapQty = nil, 0
				else
					minP, snapQty, srcLabel = ahRec.price, ahRec.qty, "Live AH"
				end
			end
			if minP and minP > 0 and snapQty > 0 then
				local p = math.floor(minP)
				local qty = math.max(1, math.floor(snapQty))
				local deal, uncached = evaluateVendorCandidate(intId, p, qty, srcLabel, vendorExtra)
				if deal then
					upsertVendorDeal(deal)
					found = found + 1
				elseif uncached then
					queueUnresolvedVendor(intId, intId, {
						itemID = intId,
						minPrice = p,
						totalQuantity = qty,
						source = srcLabel,
					})
				end
			end
		end
	end
	if ahEcon then
		for idKey, rawRec in pairs(ahEcon) do
			local id = type(idKey) == "number" and safeNumber(idKey) or nil
			local intId = id and id > 0 and math.floor(id) or nil
			local ahRec = intId and not seenIDs[intId] and safeTable(rawRec) or nil
			if ahRec and not ahRec.absent and safeNumber(ahRec.price) and ahRec.price > 0 and (safeNumber(ahRec.qty) or 0) > 0 then
				local p = math.floor(ahRec.price)
				local qty = math.max(1, math.floor(ahRec.qty))
				local deal, uncached = evaluateVendorCandidate(intId, p, qty, "Live AH", vendorExtra)
				if deal then
					upsertVendorDeal(deal)
					found = found + 1
				elseif uncached then
					queueUnresolvedVendor(intId, intId, {
						itemID = intId,
						minPrice = p,
						totalQuantity = qty,
						source = "Live AH",
					})
				end
			end
		end
	end

	vendorDealsDirty = false
	sortVendorDeals()
	endSniperEval(evalActive)
	setStatusText(string.format("Vendor snapshot scan: %d profitable items found.", found))
	notify("vendor_deals", SE.vendorDeals)
	return SE.vendorDeals
end

function SE.GetVendorDeals()
	return SE.vendorDeals
end

local function wipeModeDeals(modeKey)
	if SE.purchase and SE.purchase.mode == modeKey then
		SE.CancelActivePurchase(modeKey == "de" and "Cleared disenchant deals" or "Cleared vendor deals")
	end
	if SE.pendingCheck and SE.pendingCheck.mode == modeKey then
		SE.pendingCheck = nil
	end
	if modeKey == "de" then
		SE.deDeals = {}
		SE.deDealsByKey = {}
		SE.unresolvedDE = {}
		unresolvedDEByID = {}
		unresolvedDECount = 0
		deDealsDirty = false
		resetDEScanStats(nil, false)
		if syncSniperEvents then syncSniperEvents() end
		notify("de_deals", SE.deDeals)
	else
		SE.vendorDeals = {}
		SE.vendorDealsByKey = {}
		SE.unresolvedVendor = {}
		unresolvedVendorByID = {}
		cacheTrack.unresVendorCount = 0
		vendorDealsDirty = false
		if syncSniperEvents then syncSniperEvents() end
		notify("vendor_deals", SE.vendorDeals)
	end
end

function SE.ClearVendorDeals()
	wipeModeDeals("vendor")
end

function SE.ScanSnapshotForDEDeals(econOverride, opts)
	opts = safeTable(opts) or {}
	local econ = activeEconomy(econOverride or opts.econ)
	local snapItems = hydrateSnapshotItems(econ)
	if not snapItems then
		setStatusText("No snapshot data available for disenchant scan.")
		notify("de_status", { scope = "de", message = "No snapshot data available for disenchant scan." })
		return SE.deDeals
	end

	if opts.append ~= true then
		clearStaleDEDeals()
		resetDEScanStats("Snapshot", true)
	elseif SE.deScanStats.source == nil then
		SE.deScanStats.source = "Snapshot"
	end

	local settings = SE.GetSettings()
	local minProfit = safeNumber(opts.deMinProfitCopper)
	if minProfit == nil then minProfit = safeNumber(opts.minProfitCopper) end
	if minProfit == nil then minProfit = safeNumber(opts.minProfit) end
	if minProfit == nil then minProfit = settings.deMinProfitCopper or 0 end
	local useAS = settings.deUseArcaneSalvager == true
	if opts.deUseArcaneSalvager ~= nil then
		useAS = (opts.deUseArcaneSalvager == true)
	elseif opts.useArcaneSalvager ~= nil then
		useAS = (opts.useArcaneSalvager == true)
	end
	local applyAHCut = (settings.deApplyAHCut ~= false)
	if opts.deApplyAHCut ~= nil then
		applyAHCut = (opts.deApplyAHCut == true)
	elseif opts.applyAHCut ~= nil then
		applyAHCut = (opts.applyAHCut == true)
	end
	local cItem = safeTable(_G.C_Item)
	local deExtra = {
		settings = settings,
		econ = econ,
		minProfitCopper = minProfit,
		useArcaneSalvager = useAS,
		applyAHCut = applyAHCut,
		statsBucket = SE.deScanStats,
		_hintScratch = {},
		_instantFn = (cItem and cItem.GetItemInfoInstant) or _G.GetItemInfoInstant,
	}

	local found = 0
	local seenIDs = {}
	local db = safeTable(_G.MerchantMasterDB)
	local ahRoot = db and safeTable(db.ahPrices)
	local ahEcon = ahRoot and safeTable(ahRoot[econ])
	local evalActive = beginSniperEval()
	for idKey, rec in pairs(snapItems) do
		local id = safeNumber(idKey)
		local rt = safeTable(rec)
		if id and id > 0 and rt then
			local intId = math.floor(id)
			seenIDs[intId] = true
			local minP = safeNumber(rt.minBuyout)
			local snapQty = safeNumber(rt.qty) or 0
			local snapAt = safeNumber(rt.updatedAt) or 0
			local srcLabel = "Snapshot"
			local ahRec = ahEcon and safeTable(ahEcon[intId]) or nil
			if ahRec and (safeNumber(ahRec.at) or 0) > snapAt then
				if ahRec.absent == true or not safeNumber(ahRec.price) or ahRec.price <= 0 or (safeNumber(ahRec.qty) or 0) <= 0 then
					minP, snapQty = nil, 0
				else
					minP, snapQty, srcLabel = ahRec.price, ahRec.qty, "Live AH"
				end
			end
			if minP and minP > 0 and snapQty > 0 then
				SE.deScanStats.totalSeen = (SE.deScanStats.totalSeen or 0) + 1
				local p = math.floor(minP)
				local qty = math.max(1, math.floor(snapQty))
				local deal, uncached = evaluateDECandidate(intId, p, qty, srcLabel, deExtra)
				if deal then
					upsertDEDeal(deal)
					found = found + 1
				elseif uncached then
					queueUnresolvedDE(intId, intId, {
						itemID = intId,
						minPrice = p,
						totalQuantity = qty,
						source = srcLabel,
					})
				end
			end
		end
	end
	if ahEcon then
		for idKey, rawRec in pairs(ahEcon) do
			local id = type(idKey) == "number" and safeNumber(idKey) or nil
			local intId = id and id > 0 and math.floor(id) or nil
			local ahRec = intId and not seenIDs[intId] and safeTable(rawRec) or nil
			if ahRec and not ahRec.absent and safeNumber(ahRec.price) and ahRec.price > 0 and (safeNumber(ahRec.qty) or 0) > 0 then
				SE.deScanStats.totalSeen = (SE.deScanStats.totalSeen or 0) + 1
				local p = math.floor(ahRec.price)
				local qty = math.max(1, math.floor(ahRec.qty))
				local deal, uncached = evaluateDECandidate(intId, p, qty, "Live AH", deExtra)
				if deal then
					upsertDEDeal(deal)
					found = found + 1
				elseif uncached then
					queueUnresolvedDE(intId, intId, {
						itemID = intId,
						minPrice = p,
						totalQuantity = qty,
						source = "Live AH",
					})
				end
			end
		end
	end

	deDealsDirty = false
	sortDEDeals()
	endSniperEval(evalActive)
	SE.deScanStats.uncachedPending = countPendingDE()
	SE.deScanStats.profitable = #SE.deDeals
	SE.deScanStats.lastAt = nowMono()
	local msg = string.format("Disenchant snapshot scan: %d profitable items found.", found)
	setStatusText(msg)
	notify("de_status", { scope = "de", message = msg })
	notify("de_deals", SE.deDeals)
	return SE.deDeals
end

function SE.StartDEEquipmentBrowseScan(opts)
	if not isAHOpen() then
		local msg = "Open the Auction House before scanning equipment."
		setStatusText(msg)
		notify("de_status", { scope = "de", message = msg, code = "ah_closed" })
		return false, "ah_closed"
	end
	if isCartBuyerActive() then
		local msg = "Finish or pause Cart Buyer before scanning equipment."
		setStatusText(msg)
		notify("de_status", { scope = "de", message = msg, code = "cart_buyer_busy" })
		return false, "cart_buyer_busy"
	end
	if isAHBusyForSniper(true) then
		local msg = "Auction House channel busy. Try again in a moment."
		setStatusText(msg)
		notify("de_status", { scope = "de", message = msg, code = "ah_busy" })
		return false, "ah_busy"
	end

	local ms = safeTable(ns.MarketScan)
	local starter = nil
	local usedEquipmentScan = false
	if ms and type(ms.StartEquipmentBrowseScan) == "function" then
		starter = ms.StartEquipmentBrowseScan
		usedEquipmentScan = true
	elseif ms and type(ms.EnsureBrowseRunning) == "function" then
		starter = ms.EnsureBrowseRunning
	end
	if not starter then
		local msg = "MarketScan browse scanner is unavailable."
		setStatusText(msg)
		notify("de_status", { scope = "de", message = msg, code = "no_scanner" })
		return false, "no_scanner"
	end

	local alreadyEquipRunning = false
	if ms and type(ms.GetState) == "function" then
		local okS, st = pcall(ms.GetState)
		local stTbl = okS and safeTable(st) or nil
		if stTbl and safeBool(stTbl.active) == true
			and (safeBool(stTbl.equipmentOnly) == true or SE.deScanStats.source == "Equipment Browse") then
			alreadyEquipRunning = true
		end
	end
	local okCall, started, err
	if usedEquipmentScan then
		okCall, started, err = pcall(starter, opts)
	else
		okCall, started, err = pcall(starter)
	end
	if not okCall or started == false then
		local errCode = safeString(err) or "browse_failed"
		local failMsg = "Could not start AH equipment scan."
		setStatusText(failMsg)
		notify("de_status", { scope = "de", message = failMsg, code = errCode })
		return false, errCode
	end
	if safeString(err) == "already_active" then
		return true, "already_active"
	end
	if not alreadyEquipRunning then
		clearStaleDEDeals()
		resetDEScanStats("Equipment Browse", true)
	end
	local startMsg = "Scanning all AH equipment for disenchant deals..."
	setStatusText(startMsg)
	notify("de_status", { scope = "de", message = startMsg })
	return true, usedEquipmentScan and "equipment_browse" or "full_browse"
end

function SE.RefreshDEDealsFromCache(econOverride, opts)
	opts = safeTable(opts) or {}
	local econ = activeEconomy(econOverride or opts.econ)
	local settings = SE.GetSettings()
	local useAS = (settings.deUseArcaneSalvager == true)
	if opts.deUseArcaneSalvager ~= nil then
		useAS = (opts.deUseArcaneSalvager == true)
	elseif opts.useArcaneSalvager ~= nil then
		useAS = (opts.useArcaneSalvager == true)
	end
	local applyAHCut = (settings.deApplyAHCut ~= false)
	if opts.deApplyAHCut ~= nil then
		applyAHCut = (opts.deApplyAHCut == true)
	elseif opts.applyAHCut ~= nil then
		applyAHCut = (opts.applyAHCut == true)
	end
	local minProfit = safeNumber(opts.minProfitCopper)
	if minProfit == nil then minProfit = safeNumber(opts.deMinProfitCopper) end
	if minProfit == nil then minProfit = settings.deMinProfitCopper or 0 end
	local maxSpend = math.floor(safeNumber(opts.deMaxSpendCopper or opts.maxSpendCopper) or settings.deMaxSpendCopper or 0)
	local evalActive = beginSniperEval()

	-- Recompute DE values and Buy Moat cleanly on existing deals first (preserving Snapshot / verified rows)
	for i = #SE.deDeals, 1, -1 do
		local d = SE.deDeals[i]
		local inFlight = (SE.purchase and SE.purchase.deal == d) or (SE.pendingCheck and SE.pendingCheck.deal == d)
		if d and not inFlight and d.status ~= "bought" then
			if d.economy ~= nil and d.economy ~= econ then
				removeModeDealByKey(SE.deDeals, SE.deDealsByKey, d.idKey)
			elseif (safeTable(d._rawBuyQueue) and #d._rawBuyQueue > 0) or (safeTable(d.buyQueue) and #d.buyQueue > 0) then
				local left = recalcDEDealMoatFromQueue(d, useAS, minProfit, applyAHCut, maxSpend)
				if left <= 0 then
					if d.verifiedAt == nil then
						removeModeDealByKey(SE.deDeals, SE.deDealsByKey, d.idKey)
					else
						d.status = "not_profitable"
					end
				elseif d.verifiedAt ~= nil and d.status == "not_profitable" then
					d.status = "ready_to_buy"
				end
			else
				local bd = safeTable(d.deBreakdown)
				local cutRate = resolveDECutRate(econ)
				local rawNet = d.deNet
				local rawAsNet = d.deAsNet
				local rawGross = (bd and bd.grossCopper) or d.deGross
				local rawAsGross = (bd and bd.asGrossCopper) or d.deAsGross
				local prevCut = safeNumber(d.ahCutRate) or safeNumber(bd and bd.ahCutRate)
				if prevCut ~= nil and math.abs(prevCut - cutRate) > 1e-6 and rawGross ~= nil then
					rawNet = nil
					rawAsNet = nil
				end
				local hasSB = d.hasSalvagerBonus
				if hasSB == nil and bd then hasSB = bd.hasSalvagerBonus end
				local deValue, deDisplayValue, deNet, deAsNet, deGross, deAsGross = resolveDEEffectiveValues(
					rawNet, rawAsNet,
					rawGross, rawAsGross,
					useAS, applyAHCut, hasSB, cutRate
				)
				if deValue then
					local qty = math.max(1, math.floor(safeNumber(d.listedQty) or safeNumber(d.quantity) or 1))
					local ahP = safeNumber(d.buyUnit) or safeNumber(d.ahPrice) or 0
					d.deNet = deNet
					d.deAsNet = deAsNet
					d.deGross = deGross
					d.deAsGross = deAsGross
					d.deDisplayValue = deDisplayValue
					d.deValue = deValue
					d.usedArcaneSalvager = useAS
					d.usedAHCut = applyAHCut
					d.ahCutRate = cutRate
					d.hasSalvagerBonus = hasSB
					d.profitPerUnit = deValue - ahP
					local ik = safeTable(d.itemKey)
					local isScaled = ik ~= nil and ((safeNumber(ik.itemLevel) or 0) ~= 0 or (safeNumber(ik.itemSuffix) or 0) ~= 0)
					local moat = nil
					if not isScaled then
						local ladder = getItemPriceLadder(d.itemID, econ)
						if ladder and (not ladder[1] or ladder[1].price >= ahP) then
							moat = computeDEMoatFromLadder(ladder, deValue, minProfit, maxSpend)
						end
					end
					applyDEMoatFields(d, moat, ahP, qty, deValue, d.profitPerUnit)
					if d.profitPerUnit <= 0 or d.profitPerUnit < minProfit or (maxSpend > 0 and ahP > maxSpend) then
						if d.verifiedAt == nil then
							removeModeDealByKey(SE.deDeals, SE.deDealsByKey, d.idKey)
						else
							d.status = "not_profitable"
						end
					elseif d.verifiedAt ~= nil and d.status == "not_profitable" then
						d.status = "ready_to_buy"
					end
				end
			end
		end
	end

	-- Also promote any browseCache items that became profitable with the updated threshold / AS bonus / AH cut
	local cItem = safeTable(_G.C_Item)
	local deExtra = {
		settings = settings,
		econ = econ,
		minProfitCopper = minProfit,
		useArcaneSalvager = useAS,
		applyAHCut = applyAHCut,
		itemKey = nil,
		itemLink = nil,
		quality = nil,
		isCommodity = nil,
		_hintScratch = {},
		_instantFn = (cItem and cItem.GetItemInfoInstant) or _G.GetItemInfoInstant,
	}
	for ck, cached in pairs(SE.browseCache) do
		local bt = safeTable(cached)
		if bt and bt.isCommodity ~= true and (bt.economy == nil or bt.economy == econ)
			and safeNumber(bt.itemID) and safeNumber(bt.minPrice) and bt.minPrice > 0 then
			local existingKey = bt.deKey
			if not existingKey then
				existingKey = makeDEDealKey(bt.itemID, bt.itemKey)
				bt.deKey = existingKey
			end
			if not SE.deDealsByKey[existingKey] then
				deExtra.itemKey = bt.itemKey
				deExtra.itemLink = bt.itemLink
				deExtra.quality = bt.quality
				deExtra.isCommodity = bt.isCommodity
				local deal = evaluateDECandidate(bt.itemID, bt.minPrice, bt.totalQuantity or 1, "Browse", deExtra)
				if deal then
					upsertDEDeal(deal)
				end
			end
		end
	end

	deDealsDirty = false
	sortDEDeals()
	endSniperEval(evalActive)
	SE.deScanStats.uncachedPending = countPendingDE()
	SE.deScanStats.profitable = #SE.deDeals
	notify("de_deals", SE.deDeals)
	return SE.deDeals
end

function SE.GetDEDeals()
	return SE.deDeals
end

function SE.ClearDEDeals()
	wipeModeDeals("de")
end

function SE.DismissDeal(deal)
	if not safeTable(deal) or not deal.idKey then return false end
	if SE.purchase and SE.purchase.deal == deal then return false end
	if SE.pendingCheck and SE.pendingCheck.deal == deal then return false end
	if deal.mode == "vendor" then
		SE.vendorDealsByKey[deal.idKey] = nil
		for i = #SE.vendorDeals, 1, -1 do
			if SE.vendorDeals[i] == deal or SE.vendorDeals[i].idKey == deal.idKey then
				table.remove(SE.vendorDeals, i)
				break
			end
		end
		notify("vendor_deals", SE.vendorDeals)
		return true
	elseif deal.mode == "de" then
		SE.deDealsByKey[deal.idKey] = nil
		for i = #SE.deDeals, 1, -1 do
			if SE.deDeals[i] == deal or SE.deDeals[i].idKey == deal.idKey then
				table.remove(SE.deDeals, i)
				break
			end
		end
		SE.deScanStats.profitable = #SE.deDeals
		notify("de_deals", SE.deDeals)
		return true
	else
		SE.gapDealsByKey[deal.idKey] = nil
		for i = #SE.gapDeals, 1, -1 do
			if SE.gapDeals[i] == deal or SE.gapDeals[i].idKey == deal.idKey then
				table.remove(SE.gapDeals, i)
				break
			end
		end
		notify("gap_deals", SE.gapDeals)
		return true
	end
end

-------------------------------------------------------------------------------
-- Protected Purchase State Machine (WoW Forever 2-Click Commodity & Item)
-------------------------------------------------------------------------------

local function resumeFallbackGapDrill()
	if SE.scan.active and not SE.scan.usingMarketScan and SE.scan.phase == "drill"
		and not SE.scan.awaitingItemID and stepGapScan then
		stepGapScan()
	end
end

local function cancelPendingCheckMS(pc)
	if pc and pc.usingMarketScan then
		local ms = safeTable(ns.MarketScan)
		if ms and type(ms.CancelSniperCheck) == "function" then
			pcall(ms.CancelSniperCheck)
		end
	end
end

local function abortPurchase(reason, cancelServer)
	local p = SE.purchase
	if not p then return end
	if cancelServer and p.kind == "commodity"
		and (p.state == "quoting" or p.state == "awaiting_confirm" or p.state == "confirming") then
		if safeTable(_G.C_AuctionHouse) and type(_G.C_AuctionHouse.CancelCommoditiesPurchase) == "function" then
			pcall(_G.C_AuctionHouse.CancelCommoditiesPurchase)
		end
	end
	SE.purchase = nil
	releaseSniperChannel()
	if syncSniperEvents then syncSniperEvents() end
	if p.deal then
		if (p.deal.mode == "vendor" or p.deal.mode == "de") and p.deal.status ~= "bought" then
			p.deal.status = (p.deal.verifiedAt and "ready_to_buy") or "unverified"
		elseif p.deal.status ~= "bought" then
			p.deal.status = "ready"
		end
		p.deal.lastError = reason
	end
	setStatusText(reason or "Purchase cancelled.")
	notify("purchase_cancelled", { purchase = p, reason = reason, scope = p.mode })
	resumeFallbackGapDrill()
end

function SE.CancelActivePurchase(reason)
	if not SE.purchase then return false end
	abortPurchase(reason or "Purchase cancelled by user.", true)
	return true
end

function SE.GetPurchaseState()
	return SE.purchase
end

-- Click 1 for Commodity Buy (strictly synchronous inside button OnClick):
-- Calls C_AuctionHouse.StartCommoditiesPurchase(itemID, qty) with EXACTLY 2 args.
function SE.StartCommodityBuy(deal)
	if not safeTable(deal) then return false, "no_deal" end
	if not isAHOpen() then
		setStatusText("Open the Auction House before buying.")
		return false, "ah_closed"
	end
	if isCartBuyerConfirming() then
		setStatusText("Finish Cart Buyer confirmation before starting a sniper purchase.")
		return false, "cart_buyer_busy"
	end
	if SE.purchase then
		return false, "purchase_in_flight"
	end
	local ah = safeTable(_G.C_AuctionHouse)
	if not (ah and type(ah.StartCommoditiesPurchase) == "function") then
		return false, "api_unavailable"
	end

	local itemID = safeNumber(deal.itemID)
	local qty = math.floor(safeNumber(deal.buyQty) or safeNumber(deal.quantity) or 0)
	local expectedTotal = math.floor(safeNumber(deal.totalCost) or safeNumber(deal.totalPrice) or 0)
	if not itemID or itemID <= 0 or qty <= 0 or expectedTotal <= 0 then
		return false, "invalid_deal"
	end

	local playerMoney = getPlayerMoney()
	if playerMoney ~= nil and expectedTotal > playerMoney then
		setStatusText("Not enough gold for this purchase.")
		return false, "insufficient_gold"
	end

	local settings = SE.GetSettings()
	local tolPct = math.max(0, safeNumber(settings.tolerancePct) or 5)
	local maxTotalWithTol = math.floor(expectedTotal * (1 + tolPct / 100))

	-- Vendor commodity buys must require live client vendor sell confirmation and never exceed guaranteed proceeds minus minProfit * qty
	local vMinP = 0
	if deal.mode == "vendor" then
		local liveVS = SE._getLiveClientVendorSell(itemID)
		if liveVS == nil then
			requestItemLoad(itemID)
			deal.status = "verifying_vendor"
			deal.verifiedAt = nil
			setStatusText("Waiting for live WoW client vendor sell confirmation before buying.")
			return false, "unverified_vendor"
		end
		deal.vendorSell = liveVS
		deal.liveVendorVerified = true
		local vSell = liveVS
		vMinP = math.max(0, safeNumber(settings.vendorMinProfitCopper) or 0)
		local vendorCeiling = (vMinP > 0) and ((vSell - vMinP) * qty) or ((vSell * qty) - 1)
		if vendorCeiling <= 0 or expectedTotal > vendorCeiling then
			return false, "unprofitable"
		end
		maxTotalWithTol = math.min(maxTotalWithTol, vendorCeiling)
	end

	local okCh, errCh = acquireSniperChannel("commodity")
	if not okCh then
		setStatusText("Auction House channel busy (" .. tostring(errCh or "busy") .. ").")
		return false, errCh or "ah_busy"
	end

	local initProfit = safeNumber(deal.netProfit) or safeNumber(deal.totalProfit) or 0
	local p = {
		idKey = deal.idKey,
		kind = "commodity",
		mode = deal.mode or "gap",
		deal = deal,
		itemID = itemID,
		qty = qty,
		expectedTotal = expectedTotal,
		maxTotalWithTolerance = maxTotalWithTol,
		vendorSell = safeNumber(deal.vendorSell),
		vendorMinProfit = (deal.mode == "vendor") and vMinP or nil,
		relistPrice = safeNumber(deal.relistPrice),
		ahCutRate = safeNumber(deal.ahCutRate),
		initialEstProfit = initProfit,
		estProfit = initProfit,
		state = "quoting",
		quoteSerial = 0,
		startedAt = nowMono(),
	}
	SE.purchase = p
	deal.status = "quoting"
	deal.lastError = nil

	-- EXACTLY 2 arguments (WoW Forever blocks a 3rd unitPrice argument!)
	local ok, accepted = pcall(ah.StartCommoditiesPurchase, itemID, qty)
	if SE.purchase ~= p then
		return p._completed == true, (not p._completed) and "aborted_during_call" or nil
	end
	if not ok or accepted == false then
		abortPurchase("Could not start commodity purchase.", false)
		return false, "start_failed"
	end

	setStatusText(string.format("Quoting %dx %s...", qty, deal.itemName or ("Item " .. tostring(itemID))))
	notify("purchase_started", p)

	afterDelay(SE.QUOTE_TIMEOUT, function()
		if SE.purchase == p and p.state == "quoting" then
			abortPurchase("Commodity price quote timed out (30s).", true)
		end
	end)
	return true
end

-- Click 2 for Commodity Buy (strictly synchronous inside button OnClick):
-- Calls C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, qty) after quote passed.
function SE.ConfirmCommodityBuy(deal)
	local p = SE.purchase
	if not p or p.kind ~= "commodity" or p.state ~= "awaiting_confirm" then
		return false, "not_awaiting_confirm"
	end
	if deal and p.deal ~= deal and deal.idKey ~= p.idKey then
		return false, "deal_mismatch"
	end
	if not isAHOpen() then
		abortPurchase("Auction House closed before confirm.", false)
		return false, "ah_closed"
	end
	if isCartBuyerConfirming() then
		return false, "cart_buyer_busy"
	end
	local ah = safeTable(_G.C_AuctionHouse)
	if not (ah and type(ah.ConfirmCommoditiesPurchase) == "function") then
		abortPurchase("ConfirmCommoditiesPurchase unavailable.", true)
		return false, "api_unavailable"
	end

	local playerMoney = getPlayerMoney()
	if playerMoney ~= nil and p.verifiedTotalPrice and p.verifiedTotalPrice > playerMoney then
		abortPurchase("Not enough gold for Blizzard's quote.", true)
		return false, "insufficient_gold"
	end

	p.state = "confirming"
	p.confirmStartedAt = nowMono()
	if p.deal then p.deal.status = "confirming" end
	setStatusText("Confirming commodity purchase...")
	notify("purchase_confirming", p)

	-- Blizzard / WoW Forever ConfirmCommoditiesPurchase takes (itemID, quantity)
	local ok, accepted = pcall(ah.ConfirmCommoditiesPurchase, p.itemID, p.qty)
	if SE.purchase ~= p then
		return p._completed == true, (not p._completed) and "aborted_during_call" or nil
	end
	if not ok or accepted == false then
		abortPurchase("Commodity purchase confirmation failed.", true)
		return false, "confirm_failed"
	end

	-- Watchdog: never leave SE.purchase permanently wedged if Blizzard drops completion
	afterDelay(SE.QUOTE_TIMEOUT, function()
		if SE.purchase == p and p.state == "confirming" then
			abortPurchase("Commodity purchase confirmation timed out (30s).", false)
		end
	end)
	return true
end

local function extractTiersFromMarketScanResult(res)
	local tiers = {}
	local raw = safeTable(res.rawRows)
	if raw and #raw > 0 then
		for i = 1, #raw do
			local r = safeTable(raw[i])
			if r then
				local up = safeNumber(r.unitPrice)
				local q = safeNumber(r.competitorQty)
				if q == nil then q = safeNumber(r.quantity) end
				if up and up > 0 and q and q > 0 then
					tiers[#tiers + 1] = { unitPrice = math.floor(up), quantity = math.floor(q) }
				end
			end
		end
		return tiers
	end
	local lots = safeTable(res.lots)
	if lots then
		for i = 1, #lots do
			local l = safeTable(lots[i])
			if l then
				local up = safeNumber(l.price)
				local q = safeNumber(l.n)
				if up and up > 0 and q and q > 0 then
					tiers[#tiers + 1] = { unitPrice = math.floor(up), quantity = math.floor(q) }
				end
			end
		end
	end
	return tiers
end

local function recalcVendorItemQueue(deal)
	local queue = safeTable(deal.buyQueue)
	local left = queue and #queue or 0
	deal.listingCount = left
	deal.remainingListings = left
	if left <= 0 then
		deal.auctionID = nil
		deal.buyoutAmount = nil
		deal.nextBuyQty = 0
		deal.quantity = 0
		deal.buyQty = 0
		deal.totalCost = 0
		deal.totalProfit = 0
		deal.profitPerUnit = 0
		deal.roiPct = 0
		return 0
	end
	local sumQty, sumCost, sumProfit = 0, 0, 0
	for i = 1, left do
		local e = queue[i]
		sumQty = sumQty + (e.lotQty or e.quantity or 1)
		sumCost = sumCost + (e.buyoutAmount or 0)
		sumProfit = sumProfit + (e.totalProfit or 0)
	end
	local first = queue[1]
	deal.auctionID = first.auctionID
	deal.buyoutAmount = first.buyoutAmount
	deal.ahPrice = first.unitBuyout
	deal.buyUnit = first.unitBuyout
	deal.itemLink = first.itemLink or deal.itemLink
	deal.vendorSell = first.vendorSell
	deal.linkVerified = (first.itemLink ~= nil)
	deal.profitPerUnit = first.profitPerUnit
	deal.quantity = sumQty
	deal.buyQty = sumQty
	deal.nextBuyQty = first.lotQty
	deal._rawInfo = first.rawInfo
	deal.totalCost = sumCost
	deal.totalProfit = sumProfit
	deal.roiPct = (sumCost > 0) and ((sumProfit / sumCost) * 100) or 0
	return left
end

local function applyVendorItemRows(deal, rows)
	local settings = SE.GetSettings()
	local minProfit = math.max(0, safeNumber(settings.vendorMinProfitCopper) or 0)
	local queue = {}
	local listedQtySum = 0
	local list = safeTable(rows) or {}

	for i = 1, #list do
		local info = safeTable(list[i])
		if info then
			local ownerReadable = isReadable(info.containsOwnerItem) and isReadable(info.containsAccountItem)
				and isReadable(info.numOwnerItems)
			local owned = (not ownerReadable)
				or (safeBool(info.containsOwnerItem) == true)
				or (safeBool(info.containsAccountItem) == true)
				or ((safeNumber(info.numOwnerItems) or 0) > 0)
			local buyout = safeNumber(info.buyoutAmount)
			local auctionID = safeNumber(info.auctionID)
			if not owned and buyout and buyout > 0 and auctionID then
				buyout = math.floor(buyout)
				auctionID = math.floor(auctionID)
				local lotQty, bucketQty = resolveItemAuctionLotQty(deal.itemID, info, auctionID)
				listedQtySum = listedQtySum + bucketQty
				local liveLink = safeString(info.itemLink)
				local liveVendor = getLinkVerifiedVendorSell(deal.itemID, liveLink)
				if liveVendor and (liveVendor * lotQty) > buyout then
					local totalProfit = (liveVendor * lotQty) - buyout
					local unitBuyout = math.ceil(buyout / lotQty)
					local profitPerUnit = liveVendor - unitBuyout
					if totalProfit > 0 and profitPerUnit >= minProfit then
						queue[#queue + 1] = {
							auctionID = auctionID,
							buyoutAmount = buyout,
							quantity = lotQty,
							lotQty = lotQty,
							bucketQty = bucketQty,
							unitBuyout = unitBuyout,
							itemLink = liveLink,
							vendorSell = liveVendor,
							profitPerUnit = profitPerUnit,
							totalProfit = totalProfit,
							rawInfo = info,
						}
					end
				end
			end
		end
	end

	table.sort(queue, function(a, b)
		if a.profitPerUnit ~= b.profitPerUnit then return a.profitPerUnit > b.profitPerUnit end
		if a.unitBuyout ~= b.unitBuyout then return a.unitBuyout < b.unitBuyout end
		if a.totalProfit ~= b.totalProfit then return a.totalProfit > b.totalProfit end
		return (a.auctionID or 0) < (b.auctionID or 0)
	end)

	SE.pendingCheck = nil
	if #queue > 0 then
		deal.kind = "item"
		deal.isCommodity = false
		deal.buyQueue = queue
		deal.totalListings = #queue
		deal.boughtListings = 0
		recalcVendorItemQueue(deal)
		deal.listedQty = math.max(listedQtySum, deal.buyQty or 1)
		deal.verifiedAt = nowMono()
		deal.status = "ready_to_buy"
		if #queue > 1 then
			setStatusText(string.format("Verified %d vendor-profitable listings. Click Buy to purchase.", #queue))
		else
			setStatusText("Live item verified below vendor value. Click Buy to purchase.")
		end
		notify("vendor_checked", deal)
	else
		deal.buyQueue = nil
		deal.listingCount = 0
		deal.remainingListings = 0
		deal.status = "unavailable"
		deal.verifiedAt = nil
		setStatusText("Live check: no listing currently profitable below vendor value.")
		notify("vendor_unavailable", deal)
	end
end

local function applyVendorCommodityTiers(deal, tiers)
	local settings = SE.GetSettings()
	local liveVendorSell = SE._getLiveClientVendorSell(deal.itemID)
	if liveVendorSell == nil then
		requestItemLoad(deal.itemID)
		SE.pendingCheck = nil
		deal.status = "verifying_vendor"
		deal.verifiedAt = nil
		deal.liveVendorVerified = false
		setStatusText("Verifying live vendor sell price from WoW client...")
		notify("vendor_unavailable", deal)
		return
	end
	local vendorSell = liveVendorSell
	local minProfit = math.max(0, safeNumber(settings.vendorMinProfitCopper) or 0)
	local maxUnitBuy = vendorSell - math.max(1, minProfit)
	local maxQty = math.floor(settings.vendorMaxQty or 0)
	local maxSpend = math.floor(settings.vendorMaxSpendCopper or 0)
	local spendCap = (maxSpend > 0) and maxSpend or math.huge
	local playerMoney = getPlayerMoney()
	if playerMoney ~= nil then
		spendCap = math.min(spendCap, math.max(0, math.floor(playerMoney)))
	end

	local totalQty, totalCost = 0, 0
	local list = safeTable(tiers) or {}
	for i = 1, #list do
		local t = list[i]
		if t.unitPrice > maxUnitBuy then break end
		local take = t.quantity
		if maxQty > 0 then take = math.min(take, maxQty - totalQty) end
		if spendCap < math.huge then
			take = math.min(take, math.floor((spendCap - totalCost) / t.unitPrice))
		end
		if take <= 0 then break end
		totalQty = totalQty + take
		totalCost = totalCost + (take * t.unitPrice)
	end

	SE.pendingCheck = nil
	local proceeds = vendorSell * totalQty
	local profit = proceeds - totalCost
	local profitPerUnit = (totalQty > 0) and math.floor(profit / totalQty) or 0
	if totalQty > 0 and profit > 0 and profitPerUnit >= minProfit then
		deal.kind = "commodity"
		deal.isCommodity = true
		deal.vendorSell = vendorSell
		deal.liveVendorVerified = true
		deal.actionChip = "VENDOR"
		deal.buyQty = totalQty
		deal.quantity = totalQty
		deal.totalCost = totalCost
		deal.ahPrice = math.ceil(totalCost / totalQty)
		deal.buyUnit = deal.ahPrice
		deal.profitPerUnit = profitPerUnit
		deal.totalProfit = profit
		deal.roiPct = totalCost > 0 and ((profit / totalCost) * 100) or 0
		deal.verifiedAt = nowMono()
		deal.status = "ready_to_buy"
		setStatusText("Live commodity verified below vendor value. Click Buy to quote.")
		notify("vendor_checked", deal)
	else
		deal.status = "unavailable"
		deal.verifiedAt = nil
		setStatusText("Live check: no commodity units currently profitable below vendor value.")
		notify("vendor_unavailable", deal)
	end
end

local function applyDEItemRows(deal, rows)
	local settings = SE.GetSettings()
	local minProfit = settings.deMinProfitCopper or 0
	local minRoiPct = math.max(0, safeNumber(settings.deMinRoiPct) or 0)
	local useAS = (settings.deUseArcaneSalvager == true)
	local applyAHCut = (settings.deApplyAHCut ~= false)
	local queue = {}
	local listedQty = 0
	local wallPrice = nil
	local list = safeTable(rows) or {}
	local rowHintScratch = {}
	local rowBdMemo = {}
	local getDEBD = ns.GetItemDEBreakdown
	local hasDEBD = (type(getDEBD) == "function")
	local isDefaultDEBD = hasDEBD and (getDEBD == ns._defaultGetItemDEBreakdown)
	local dealKey = safeTable(deal.itemKey)
	local dealKeyIlvl = dealKey and safeNumber(dealKey.itemLevel) or nil
	if dealKeyIlvl and dealKeyIlvl <= 0 then dealKeyIlvl = nil end
	local dealQual = safeNumber(deal.quality)
	local econ = activeEconomy(deal.economy)
	local cutRate = resolveDECutRate(econ)

	for i = 1, #list do
		local info = safeTable(list[i])
		if info then
			local ownerReadable = isReadable(info.containsOwnerItem) and isReadable(info.containsAccountItem)
				and isReadable(info.numOwnerItems)
			local owned = (not ownerReadable)
				or (safeBool(info.containsOwnerItem) == true)
				or (safeBool(info.containsAccountItem) == true)
				or ((safeNumber(info.numOwnerItems) or 0) > 0)
			local buyout = safeNumber(info.buyoutAmount)
			local auctionID = safeNumber(info.auctionID)
			if not owned and buyout and buyout > 0 and auctionID then
				buyout = math.floor(buyout)
				auctionID = math.floor(auctionID)
				local lotQty, bucketQty = resolveItemAuctionLotQty(deal.itemID, info, auctionID)
				local unitBuyout = math.ceil(buyout / lotQty)
				listedQty = listedQty + bucketQty
				local liveLink = safeString(info.itemLink)
				local evalLink = liveLink or deal.itemLink
				local rowKey = safeTable(info.itemKey)
				local rowIlvl = rowKey and safeNumber(rowKey.itemLevel) or nil
				if rowIlvl and rowIlvl <= 0 then rowIlvl = nil end
				rowIlvl = rowIlvl or dealKeyIlvl
				local rowQual = safeNumber(info.quality) or dealQual
				local rowHint = nil
				if rowQual ~= nil or rowIlvl ~= nil then
					rowHintScratch.quality = rowQual
					rowHintScratch.ilvl = rowIlvl
					rowHint = rowHintScratch
				end
				local bd, bdErr = nil, nil
				if hasDEBD then
					if isDefaultDEBD then
						local lookupLink = evalLink
						if type(evalLink) == "string" then
							lookupLink = evalLink:gsub("(|Hitem:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:)%-?%d+([:|])", "%10%2")
						end
						local memoKey = (lookupLink or "") .. "|" .. tostring(rowIlvl or "") .. "|" .. tostring(rowQual or "")
						local cached = rowBdMemo[memoKey]
						if cached then
							bd = cached.bd
							bdErr = cached.err
						else
							bd, bdErr = getDEBD(deal.itemID, lookupLink, true, rowHint, econ, cutRate)
							rowBdMemo[memoKey] = { bd = bd, err = bdErr }
						end
					else
						bd, bdErr = getDEBD(deal.itemID, evalLink, true, rowHint, econ, cutRate)
					end
				end
				local liveDE, deDisplayValue, deNet, deAsNet, deGross, deAsGross, deMinNet, deMaxNet, deSummary
				local deQuality, deIlvl, rowHasSB
				if bd and bd.netCopper ~= nil and (safeNumber(bd.missingPriceCount) or 0) == 0 then
					local bdNet = bd.netCopper
					local bdAsNet = bd.asNetCopper
					if bd.ahCutRate ~= nil and math.abs(bd.ahCutRate - cutRate) > 1e-6 and bd.grossCopper ~= nil then
						bdNet = nil
						bdAsNet = nil
					end
					rowHasSB = bd.hasSalvagerBonus
					liveDE, deDisplayValue, deNet, deAsNet, deGross, deAsGross = resolveDEEffectiveValues(
						bdNet, bdAsNet, bd.grossCopper, bd.asGrossCopper, useAS, applyAHCut, rowHasSB, cutRate
					)
					deMinNet = bd.minNetCopper
					deMaxNet = bd.maxNetCopper
					deSummary = bd.primarySummary or deal.dePrimarySummary or ""
					deQuality = bd.quality
					deIlvl = bd.ilvl
				elseif (bdErr == "uncached" or bdErr == nil) and safeNumber(deal.deNet) then
					local dealBd = safeTable(deal.deBreakdown)
					local dRawNet = deal.deNet
					local dRawAsNet = deal.deAsNet
					local dRawGross = (dealBd and dealBd.grossCopper) or deal.deGross
					local dRawAsGross = (dealBd and dealBd.asGrossCopper) or deal.deAsGross
					local dCut = safeNumber(deal.ahCutRate) or safeNumber(dealBd and dealBd.ahCutRate)
					if dCut ~= nil and math.abs(dCut - cutRate) > 1e-6 and dRawGross ~= nil then
						dRawNet = nil
						dRawAsNet = nil
					end
					rowHasSB = deal.hasSalvagerBonus
					if rowHasSB == nil and dealBd then rowHasSB = dealBd.hasSalvagerBonus end
					liveDE, deDisplayValue, deNet, deAsNet, deGross, deAsGross = resolveDEEffectiveValues(
						dRawNet, dRawAsNet,
						dRawGross, dRawAsGross,
						useAS, applyAHCut, rowHasSB, cutRate
					)
					deMinNet = deal.deMinNet
					deMaxNet = deal.deMaxNet
					deSummary = deal.dePrimarySummary or ""
					bd = deal.deBreakdown
				end
				local totalProceeds = liveDE and math.floor(liveDE * lotQty + 0.5) or 0
				local totalProfit = liveDE and (totalProceeds - buyout) or -1
				local profitPerUnit = liveDE and math.floor(liveDE - unitBuyout + 0.5) or -1
				local rowEffMinP = SE._deEffMinProfit(unitBuyout, minProfit, minRoiPct)
				local rowHasMissing = (bd and (safeNumber(bd.missingPriceCount) or 0) > 0) or false
				if liveDE and (not rowHasMissing) and totalProceeds > buyout and totalProfit >= (rowEffMinP * lotQty) and profitPerUnit >= rowEffMinP then
					queue[#queue + 1] = {
						auctionID = auctionID,
						buyoutAmount = buyout,
						quantity = lotQty,
						lotQty = lotQty,
						bucketQty = bucketQty,
						unitBuyout = unitBuyout,
						itemLink = liveLink,
						rawInfo = info,
						deValue = liveDE,
						deDisplayValue = deDisplayValue,
						deNet = deNet,
						deAsNet = deAsNet,
						deGross = deGross,
						deAsGross = deAsGross,
						ahCutRate = cutRate,
						hasSalvagerBonus = rowHasSB,
						deMinNet = deMinNet,
						deMaxNet = deMaxNet,
						dePrimarySummary = deSummary,
						deBreakdown = bd,
						isEstimated = (bd and bd.isEstimated == true) or false,
						estimateReason = bd and bd.estimateReason or nil,
						quality = deQuality,
						ilvl = deIlvl,
						profitPerUnit = profitPerUnit,
						totalProfit = totalProfit,
					}
				elseif not wallPrice or unitBuyout < wallPrice then
					wallPrice = unitBuyout
				end
			end
		end
	end

	table.sort(queue, function(a, b)
		if a.unitBuyout ~= b.unitBuyout then return a.unitBuyout < b.unitBuyout end
		if a.buyoutAmount ~= b.buyoutAmount then return a.buyoutAmount < b.buyoutAmount end
		return (a.auctionID or 0) < (b.auctionID or 0)
	end)

	SE.pendingCheck = nil
	if #queue > 0 then
		deal.kind = "item"
		deal.isCommodity = false
		deal._rawBuyQueue = queue
		deal.buyQueue = queue
		deal.totalListings = #queue
		deal.boughtListings = 0
		deal.listedQty = math.max(listedQty, 1)
		deal.wallPrice = wallPrice
		deal.usedArcaneSalvager = useAS
		deal.usedAHCut = applyAHCut
		deal.ahCutRate = cutRate
		local left = recalcDEDealMoatFromQueue(deal, useAS, minProfit, applyAHCut)
		if left <= 0 then
			deal.buyQueue = nil
			deal._rawBuyQueue = nil
			deal.listingCount = 0
			deal.remainingListings = 0
			deal.status = "unavailable"
			deal.verifiedAt = nil
			setStatusText("Live check: listings exceed max spend or no longer profitable.")
			notify("de_unavailable", deal)
			return
		end
		deal.verifiedAt = nowMono()
		deal.status = "ready_to_buy"
		if #(deal.buyQueue or {}) > 1 then
			setStatusText(string.format("Verified %d profitable listings (%dx moat). Click Buy to purchase.", #deal.buyQueue, deal.profitableQty or 1))
		else
			setStatusText("Live item verified below disenchant value. Click Buy to purchase.")
		end
		notify("de_checked", deal)
	else
		deal.buyQueue = nil
		deal._rawBuyQueue = nil
		deal.listingCount = 0
		deal.remainingListings = 0
		deal.wallPrice = wallPrice
		deal.status = "unavailable"
		deal.verifiedAt = nil
		setStatusText("Live check: no listing currently profitable below disenchant value.")
		notify("de_unavailable", deal)
	end
end

local function popAuctionFromQueue(queue, auctionID)
	if not safeTable(queue) or #queue == 0 then return false end
	local removeIdx = 1
	for i = 1, #queue do
		local e = safeTable(queue[i])
		if e and safeNumber(e.auctionID) == auctionID then
			removeIdx = i
			break
		end
	end
	if #queue >= removeIdx then
		table.remove(queue, removeIdx)
		return true
	end
	return false
end

local function restorePreviousPendingCheck(nextDeal)
	local prev = SE.pendingCheck
	if prev and prev.deal and prev.deal ~= nextDeal and prev.deal.status == "checking" then
		local prevDeal = prev.deal
		local prevMode = prev.mode or prevDeal.mode
		prevDeal.status = (prevMode == "gap" and "ready") or (prevDeal.verifiedAt and "ready_to_buy") or "unverified"
	end
end

local function startLiveModeCheck(deal, modeKey, forceItem)
	if not safeTable(deal) then return false, "no_deal" end
	local dealItemID = safeNumber(deal.itemID)
	if not dealItemID or dealItemID <= 0 then return false, "invalid_deal" end
	dealItemID = math.floor(dealItemID)
	if not isAHOpen() then
		setStatusText("Open the Auction House before checking live auctions.")
		return false, "ah_closed"
	end
	if isCartBuyerActive() then
		setStatusText("Finish or pause Cart Buyer before checking live auctions.")
		return false, "cart_buyer_busy"
	end
	if isAHBusyForSniper(true) then
		local busyMsg = "Auction House channel busy. Try again in a moment."
		setStatusText(busyMsg)
		if modeKey == "de" then
			notify("de_status", { scope = "de", message = busyMsg, code = "ah_busy" })
		end
		return false, "ah_busy"
	end
	if SE.purchase then
		return false, "purchase_in_flight"
	end

	local ah = safeTable(_G.C_AuctionHouse)
	local itemKey = safeTable(deal.itemKey)
	if not itemKey and ah and type(ah.MakeItemKey) == "function" then
		local okKey, k = pcall(ah.MakeItemKey, dealItemID, 0, 0, 0)
		if okKey then itemKey = safeTable(k) end
	end
	if not itemKey then
		itemKey = { itemID = dealItemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	end

	local isCommodity
	if forceItem then
		isCommodity = false
	else
		isCommodity = deal.isCommodity
	end
	if isCommodity == nil and ah and type(ah.GetItemKeyInfo) == "function" then
		local okInfo, info = pcall(ah.GetItemKeyInfo, itemKey, true)
		local it = okInfo and safeTable(info) or nil
		if it then
			isCommodity = safeBool(it.isCommodity)
		end
	end

	local ms = safeTable(ns.MarketScan)
	local useMarketScan = ms and type(ms.CheckItemLive) == "function"

	if not useMarketScan then
		if not (ah and type(ah.SendSearchQuery) == "function") then
			return false, "api_unavailable"
		end
		if not isThrottledReady() then
			setStatusText("Auction House busy. Click Check again in a moment.")
			return false, "throttled"
		end
	end

	local isDE = (modeKey == "de")
	local checkingEv = isDE and "de_checking" or "vendor_checking"
	local unavailEv = isDE and "de_unavailable" or "vendor_unavailable"
	local failedEv = isDE and "de_check_failed" or "vendor_check_failed"

	restorePreviousPendingCheck(deal)
	local now = nowMono()
	if deal.verifiedAt and (now - deal.verifiedAt) > SE.LIVE_CHECK_TTL then
		deal.verifiedAt = nil
		if isDE then
			deal.buyQueue = nil
			deal._rawBuyQueue = nil
			deal.listingCount = 0
			deal.remainingListings = 0
		end
	end
	if not useMarketScan then
		local okCh, errCh = acquireSniperChannel("check")
		if not okCh then
			local busyMsg = "Auction House channel busy (" .. tostring(errCh or "busy") .. ")."
			setStatusText(busyMsg)
			if isDE then
				notify("de_status", { scope = "de", message = busyMsg, code = errCh or "ah_busy" })
			end
			return false, errCh or "ah_busy"
		end
	end
	checkSeq = checkSeq + 1
	local seq = checkSeq
	SE.pendingCheck = {
		seq = seq,
		mode = modeKey,
		deal = deal,
		itemID = deal.itemID,
		itemKey = itemKey,
		keySig = makeItemKeySignature(deal.itemID, itemKey),
		kind = (isCommodity == true and "commodity") or (isCommodity == false and "item") or nil,
		usingMarketScan = useMarketScan == true,
		startedAt = now,
	}
	deal.status = "checking"
	deal.lastError = nil
	setStatusText("Checking live Auction House listing...")
	notify(checkingEv, deal)

	if useMarketScan then
		local okCall, started, err = pcall(ms.CheckItemLive, itemKey, function(res)
			if not SE.pendingCheck or SE.pendingCheck.seq ~= seq then return end
			local rt = safeTable(res)
			if rt and rt.cancelled == true then
				SE.pendingCheck = nil
				deal.status = (deal.verifiedAt and "ready_to_buy") or "unverified"
				setStatusText("Live check cancelled. Click Check again.")
				notify(failedEv, deal)
				return
			end
			if not rt or rt.failed then
				SE.pendingCheck = nil
				deal.status = "unavailable"
				deal.verifiedAt = nil
				setStatusText("Live check failed or timed out. Click Check again.")
				notify(unavailEv, deal)
				return
			end
			if isDE then
				applyDEItemRows(deal, rt.rawRows)
			elseif rt.isCommodity == true or rt.whole == false then
				applyVendorCommodityTiers(deal, extractTiersFromMarketScanResult(rt))
			else
				applyVendorItemRows(deal, rt.rawRows)
			end
		end)
		if not okCall or started == false then
			SE.pendingCheck = nil
			deal.status = "unverified"
			setStatusText("Live check could not start. Try again.")
			notify(failedEv, deal)
			return false, err or "search_failed"
		end
	else
		local ok, accepted = pcall(ah.SendSearchQuery, itemKey, priceSortSpec(), true)
		if not ok or accepted == false then
			SE.pendingCheck = nil
			releaseSniperChannelIfIdle()
			deal.status = "unverified"
			setStatusText("Live search rejected. Try again.")
			notify(failedEv, deal)
			return false, "search_failed"
		end
	end

	afterDelay(SE.SEARCH_TIMEOUT, function()
		if SE.pendingCheck and SE.pendingCheck.seq == seq then
			local pc = SE.pendingCheck
			SE.pendingCheck = nil
			cancelPendingCheckMS(pc)
			releaseSniperChannelIfIdle()
			deal.verifiedAt = nil
			if isDE then
				deal.buyQueue = nil
				deal._rawBuyQueue = nil
				deal.listingCount = 0
				deal.remainingListings = 0
			end
			deal.status = "unverified"
			setStatusText("Live check timed out. Click Check again.")
			notify(failedEv, deal)
		end
	end)
	return true
end

-- Click 1 for Vendor Sniper: live exact search to fetch fresh auctionID + itemLink + buyout
function SE.StartVendorCheck(deal)
	return startLiveModeCheck(deal, "vendor", false)
end

-- Click 1 for Disenchant Sniper: live exact search to fetch fresh auctionID + itemLink + buyout
function SE.StartDECheck(deal)
	return startLiveModeCheck(deal, "de", true)
end

local function executeSingleItemBuy(deal, modeKey, proceedsPerUnit, unprofitableMsg)
	if not safeTable(deal) then return false, "no_deal" end
	if deal.status ~= "ready_to_buy" then
		return false, "not_verified"
	end
	if not isAHOpen() then
		setStatusText("Open the Auction House before buying.")
		return false, "ah_closed"
	end
	if isCartBuyerConfirming() then
		setStatusText("Finish Cart Buyer confirmation before buying.")
		return false, "cart_buyer_busy"
	end
	if SE.purchase then
		return false, "purchase_in_flight"
	end
	if deal.verifiedAt and (nowMono() - deal.verifiedAt) > SE.LIVE_CHECK_TTL then
		if modeKey == "de" or modeKey == "vendor" then
			deal.buyQueue = nil
			deal._rawBuyQueue = nil
			deal.listingCount = 0
			deal.remainingListings = 0
		end
		deal.status = "unverified"
		deal.verifiedAt = nil
		local expMsg = "Live check expired. Click Check again."
		setStatusText(expMsg)
		notify(modeKey == "de" and "de_status" or "vendor_status", {
			scope = modeKey,
			code = "expired",
			message = expMsg,
			error = expMsg,
		})
		notify(modeKey == "de" and "de_deals" or "vendor_deals", modeKey == "de" and SE.deDeals or SE.vendorDeals)
		return false, "expired"
	end

	if modeKey == "vendor" and deal.kind == "commodity" then
		return SE.StartCommodityBuy(deal)
	end

	local ah = safeTable(_G.C_AuctionHouse)
	if not (ah and type(ah.PlaceBid) == "function") then
		return false, "api_unavailable"
	end

	local auctionID = safeNumber(deal.auctionID)
	auctionID = auctionID and math.floor(auctionID) or nil
	local buyout = math.floor(safeNumber(deal.buyoutAmount) or 0)
	local qHead = ((modeKey == "de" or modeKey == "vendor") and safeTable(deal.buyQueue) and safeTable(deal.buyQueue[1])) or nil
	local rawLotInfo = (qHead and safeTable(qHead.rawInfo)) or safeTable(deal._rawInfo)
	local rawQtyHint = (qHead and (safeNumber(qHead.lotQty) or safeNumber(qHead.quantity)))
		or ((modeKey == "de" or modeKey == "vendor") and safeNumber(deal.nextBuyQty))
		or safeNumber(deal.nextBuyQty) or safeNumber(deal.buyQty) or safeNumber(deal.quantity) or 1
	local lotQty = resolveItemAuctionLotQty(
		deal.itemID,
		rawLotInfo or { auctionID = auctionID, quantity = rawQtyHint, itemLink = (qHead and qHead.itemLink) or deal.itemLink, itemKey = deal.itemKey },
		auctionID
	)
	local perUnit = safeNumber(proceedsPerUnit) or 0
	local totalProceeds = math.floor(perUnit * lotQty + 0.5)
	local settings = SE.GetSettings()
	local vMinRequired = (modeKey == "vendor") and (math.max(0, safeNumber(settings.vendorMinProfitCopper) or 0) * lotQty) or 0
	if not auctionID or auctionID <= 0 or buyout <= 0 or buyout >= totalProceeds or (totalProceeds - buyout) < vMinRequired then
		deal.status = "unverified"
		deal.verifiedAt = nil
		setStatusText(unprofitableMsg)
		notify(modeKey == "de" and "de_deals" or "vendor_deals", modeKey == "de" and SE.deDeals or SE.vendorDeals)
		return false, "unprofitable"
	end

	local maxSpend = math.floor(safeNumber(modeKey == "de" and settings.deMaxSpendCopper or settings.vendorMaxSpendCopper) or 0)
	if maxSpend > 0 and buyout > maxSpend then
		setStatusText("Auction buyout exceeds max spend limit.")
		return false, "exceeds_max_spend"
	end

	local playerMoney = getPlayerMoney()
	if playerMoney ~= nil and buyout > playerMoney then
		setStatusText("Not enough gold for this auction.")
		return false, "insufficient_gold"
	end

	local okCh, errCh = acquireSniperChannel("item")
	if not okCh then
		setStatusText("Auction House channel busy (" .. tostring(errCh or "busy") .. ").")
		return false, errCh or "ah_busy"
	end

	local p = {
		idKey = deal.idKey,
		kind = "item",
		mode = modeKey,
		deal = deal,
		itemID = deal.itemID,
		auctionID = auctionID,
		buyoutAmount = buyout,
		qty = lotQty,
		vendorSell = (modeKey == "vendor") and perUnit or nil,
		deValue = (modeKey == "de") and perUnit or nil,
		estProfit = totalProceeds - buyout,
		state = "buying",
		startedAt = nowMono(),
	}
	SE.purchase = p
	deal.status = "buying"
	deal.lastError = nil

	-- Defensively seed Analytics.Capture cache with resolved lotQty BEFORE PlaceBid
	seedCaptureAuctionInfo(auctionID, deal.itemID, deal.itemKey, (qHead and qHead.itemLink) or deal.itemLink, buyout, lotQty, rawLotInfo)

	-- Dispatch PlaceBid synchronously FIRST with zero UI refresh work in between!
	local ok, accepted = pcall(ah.PlaceBid, auctionID, buyout)
	if SE.purchase ~= p then
		return p._completed == true, (not p._completed) and "aborted_during_call" or nil
	end
	if not ok or accepted == false then
		abortPurchase("PlaceBid failed.", false)
		return false, "bid_failed"
	end

	setStatusText("Submitting buyout...")
	notify("purchase_started", p)

	-- Fallback watchdog (15s) in case neither AUCTION_HOUSE_PURCHASE_COMPLETED nor UI_ERROR_MESSAGE fires.
	afterDelay(SE.BUY_WATCHDOG_TIMEOUT, function()
		if SE.purchase == p and p.state == "buying" then
			local d = p.deal
			if d and d.mode == "de" and ((safeTable(d.buyQueue) and #d.buyQueue > 0) or (safeTable(d._rawBuyQueue) and #d._rawBuyQueue > 0)) then
				popAuctionFromQueue(d.buyQueue, p.auctionID)
				popAuctionFromQueue(d._rawBuyQueue, p.auctionID)
				local st = SE.GetSettings()
				local left = recalcDEDealMoatFromQueue(d, st.deUseArcaneSalvager == true, st.deMinProfitCopper or 0, st.deApplyAHCut ~= false)
				if left > 0 then
					SE.purchase = nil
					releaseSniperChannel()
					d.status = "ready_to_buy"
					d.verifiedAt = nowMono()
					local timeoutMsg = string.format("Buyout timed out (15s) - lot sniped, %d listing(s) left. Click Buy!", left)
					d.lastError = timeoutMsg
					if #SE.deDeals > 1 then sortDEDeals() end
					setStatusText(timeoutMsg)
					notify("de_status", { scope = "de", message = timeoutMsg, variant = "warning" })
					notify("de_deals", SE.deDeals)
					notify("purchase_cancelled", { purchase = p, reason = timeoutMsg, scope = "de", snipedAdvance = true })
					resumeFallbackGapDrill()
					return
				end
				d.buyQueue = nil
				d.listingCount = 0
				d.remainingListings = 0
				d.verifiedAt = nil
				abortPurchase("Auction buyout timed out (15s) - listing may have been sniped.", false)
				notify("de_deals", SE.deDeals)
				return
			elseif d and d.mode == "vendor" and safeTable(d.buyQueue) and #d.buyQueue > 0 then
				popAuctionFromQueue(d.buyQueue, p.auctionID)
				local left = recalcVendorItemQueue(d)
				if left > 0 then
					SE.purchase = nil
					releaseSniperChannel()
					d.status = "ready_to_buy"
					d.verifiedAt = nowMono()
					local timeoutMsg = string.format("Buyout timed out (15s) - lot sniped, %d listing(s) left. Click Buy!", left)
					d.lastError = timeoutMsg
					setStatusText(timeoutMsg)
					notify("vendor_status", { scope = "vendor", message = timeoutMsg, variant = "warning" })
					notify("vendor_deals", SE.vendorDeals)
					notify("purchase_cancelled", { purchase = p, reason = timeoutMsg, scope = "vendor", snipedAdvance = true })
					resumeFallbackGapDrill()
					return
				end
				d.buyQueue = nil
				d.listingCount = 0
				d.remainingListings = 0
				d.verifiedAt = nil
				abortPurchase("Auction buyout timed out (15s) - listing may have been sniped.", false)
				notify("vendor_deals", SE.vendorDeals)
				return
			end
			if d then d.verifiedAt = nil end
			abortPurchase("Auction buyout timed out (15s) - listing may have been sniped.", false)
		end
	end)
	return true
end

-- Click 2 for Vendor Item Buy (strictly synchronous inside button OnClick):
-- Calls C_AuctionHouse.PlaceBid(auctionID, buyoutAmount).
function SE.ExecuteVendorBuy(deal)
	if not safeTable(deal) then return false, "no_deal" end
	local vendorSell = safeNumber(deal.vendorSell) or 0
	local queue = safeTable(deal.buyQueue)
	if queue and #queue > 0 then
		local head = safeTable(queue[1])
		if head then
			deal.auctionID = head.auctionID
			deal.buyoutAmount = head.buyoutAmount
			deal.nextBuyQty = head.lotQty or head.quantity
			vendorSell = safeNumber(head.vendorSell) or vendorSell
		end
	end
	return executeSingleItemBuy(deal, "vendor", vendorSell, "Listing no longer profitable below vendor value.")
end

-- Click 2 for Disenchant Item Buy (strictly synchronous inside button OnClick):
-- Calls C_AuctionHouse.PlaceBid(auctionID, buyoutAmount).
function SE.ExecuteDEBuy(deal)
	if not safeTable(deal) then return false, "no_deal" end
	local settings = SE.GetSettings()
	local useAS = (settings.deUseArcaneSalvager == true)
	local applyAHCut = (settings.deApplyAHCut ~= false)
	local econ = activeEconomy(deal.economy)
	local cutRate = resolveDECutRate(econ)
	local sameCut = (deal.ahCutRate == nil) or (math.abs(deal.ahCutRate - cutRate) < 1e-6)
	local sameSettings = (deal.usedArcaneSalvager ~= nil and deal.usedAHCut ~= nil)
		and ((deal.usedArcaneSalvager == true) == useAS)
		and ((deal.usedAHCut ~= false) == applyAHCut)
		and sameCut
	local deVal = nil
	local rawQ = safeTable(deal._rawBuyQueue)
	local queue = safeTable(deal.buyQueue)
	if (rawQ and #rawQ > 0) or (queue and #queue > 0) then
		if not sameSettings then
			local left = recalcDEDealMoatFromQueue(deal, useAS, settings.deMinProfitCopper or 0, applyAHCut)
			if left <= 0 then
				deal.status = "not_profitable"
				setStatusText("Listing no longer profitable below disenchant value.")
				notify("de_deals", SE.deDeals)
				return false, "unprofitable"
			end
			sameSettings = true
			queue = safeTable(deal.buyQueue)
		end
		local head = queue and safeTable(queue[1]) or nil
		if head then
			deal.auctionID = head.auctionID
			deal.buyoutAmount = head.buyoutAmount
			deal.nextBuyQty = head.quantity
			if sameSettings and safeNumber(head.deValue) then
				deVal = head.deValue
			else
				local headBd = safeTable(head.deBreakdown)
				local hNet, hAsNet = head.deNet, head.deAsNet
				local hGross = (headBd and headBd.grossCopper) or head.deGross
				local hAsGross = (headBd and headBd.asGrossCopper) or head.deAsGross
				local hCut = safeNumber(head.ahCutRate) or safeNumber(headBd and headBd.ahCutRate) or safeNumber(deal.ahCutRate)
				if hCut ~= nil and math.abs(hCut - cutRate) > 1e-6 and hGross ~= nil then
					hNet, hAsNet = nil, nil
				end
				local hSB = head.hasSalvagerBonus
				if hSB == nil and headBd then hSB = headBd.hasSalvagerBonus end
				if hSB == nil then hSB = deal.hasSalvagerBonus end
				deVal = resolveDEEffectiveValues(
					hNet, hAsNet, hGross, hAsGross,
					useAS, applyAHCut, hSB, cutRate
				) or safeNumber(head.deValue)
			end
		end
	else
		if sameSettings and safeNumber(deal.deValue) then
			deVal = deal.deValue
		else
			local dealBd = safeTable(deal.deBreakdown)
			local dNet, dAsNet = deal.deNet, deal.deAsNet
			local dGross = (dealBd and dealBd.grossCopper) or deal.deGross
			local dAsGross = (dealBd and dealBd.asGrossCopper) or deal.deAsGross
			local dCut = safeNumber(deal.ahCutRate) or safeNumber(dealBd and dealBd.ahCutRate)
			if dCut ~= nil and math.abs(dCut - cutRate) > 1e-6 and dGross ~= nil then
				dNet, dAsNet = nil, nil
			end
			local dSB = deal.hasSalvagerBonus
			if dSB == nil and dealBd then dSB = dealBd.hasSalvagerBonus end
			deVal = resolveDEEffectiveValues(
				dNet, dAsNet, dGross, dAsGross,
				useAS, applyAHCut, dSB, cutRate
			) or safeNumber(deal.deValue)
		end
	end
	return executeSingleItemBuy(deal, "de", deVal or 0, "Listing no longer profitable below disenchant value.")
end

local function recalcItemGapDealRemaining(deal)
	local queue = safeTable(deal.buyQueue)
	local left = queue and #queue or 0
	deal.listingCount = left
	deal.remainingListings = left
	if left <= 0 then
		return 0
	end
	local remQty, remCost = 0, 0
	for i = 1, left do
		local e = safeTable(queue[i])
		if e then
			remQty = remQty + math.max(1, math.floor(safeNumber(e.quantity) or 1))
			remCost = remCost + math.max(0, math.floor(safeNumber(e.buyoutAmount) or 0))
		end
	end
	local avgBuy = remQty > 0 and (remCost / remQty) or 0
	local relist = safeNumber(deal.relistPrice) or 0
	local nextTier = safeNumber(deal.nextTierPrice) or relist
	local refPrice = safeNumber(deal.refPrice)
	local cutRate = safeNumber(deal.ahCutRate) or SE.GetDynamicAuctionCut()
	local isNeutral = (deal.isNeutral == true)
	local depHours = safeNumber(deal.depositHours) or SE.GetSettings().relistDurationHours or 8
	local vendorSell = safeNumber(deal.vendorSell)
	if vendorSell == nil then
		local firstLink = safeTable(queue[1]) and safeString(queue[1].itemLink) or deal.itemLink
		vendorSell = getLinkVerifiedVendorSell(deal.itemID, firstLink) or getBaseVendorSell(deal.itemID) or 0
	end
	local gross = relist * remQty
	local ahCut = math.floor(gross * cutRate + 0.5)
	local deposit = SE.GetForeverAuctionDeposit(vendorSell, remQty, depHours, isNeutral)
	local netProfit = (gross - ahCut) - remCost - deposit
	local roiPct = remCost > 0 and ((netProfit / remCost) * 100) or 0
	local effWall = (refPrice and refPrice > 0) and math.min(nextTier, refPrice) or nextTier
	local gapPct = avgBuy > 0 and (((effWall - avgBuy) / avgBuy) * 100) or 0
	local dailySold = safeNumber(deal.dailySold)
	local estHours = (dailySold and dailySold > 0) and ((remQty / dailySold) * 24) or nil

	deal.buyQty = remQty
	deal.quantity = remQty
	deal.totalCost = remCost
	deal.avgBuyPrice = avgBuy
	deal.grossRevenue = gross
	deal.ahCut = ahCut
	deal.netProfit = netProfit
	deal.deposit = deposit
	deal.roiPct = roiPct
	deal.gapPct = gapPct
	deal.estHoursToSell = estHours
	return left
end

-- Click for Equipment / Non-Commodity Gap Sniper Buy (strictly synchronous inside OnClick):
-- Calls C_AuctionHouse.PlaceBid(entry.auctionID, entry.buyoutAmount) for deal.buyQueue[1].
function SE.StartItemGapBuy(deal)
	if not safeTable(deal) then return false, "no_deal" end
	if not isAHOpen() then
		setStatusText("Open the Auction House before buying.")
		return false, "ah_closed"
	end
	if isCartBuyerActive() then
		setStatusText("Finish or pause Cart Buyer before starting a sniper purchase.")
		return false, "cart_buyer_busy"
	end
	if SE.purchase then
		return false, "purchase_in_flight"
	end
	local checkAt = safeNumber(deal.verifiedAt) or safeNumber(deal.foundAt)
	if checkAt and (nowMono() - checkAt) > SE.LIVE_CHECK_TTL then
		deal.buyQueue = nil
		deal.listingCount = 0
		deal.remainingListings = 0
		deal.needsLiveScan = true
		deal.status = "expired"
		setStatusText("Gap live check expired. Re-scan before buying.")
		notify("gap_deals", SE.gapDeals)
		return false, "expired"
	end
	local queue = safeTable(deal.buyQueue)
	if not queue or #queue == 0 then
		if deal.needsLiveScan then
			setStatusText("Run a live Gap Scan to fetch live auction IDs before buying this item.")
			return false, "needs_live_scan"
		end
		setStatusText("No live listings remaining in buy queue.")
		return false, "empty_queue"
	end
	local ah = safeTable(_G.C_AuctionHouse)
	if not (ah and type(ah.PlaceBid) == "function") then
		return false, "api_unavailable"
	end

	local entry = safeTable(queue[1])
	local auctionID = entry and safeNumber(entry.auctionID)
	local buyout = entry and math.floor(safeNumber(entry.buyoutAmount) or 0)
	local rawEntryQty = entry and math.max(1, math.floor(safeNumber(entry.lotQty) or safeNumber(entry.quantity) or 1)) or 1
	local qty = entry and resolveItemAuctionLotQty(
		deal.itemID,
		safeTable(entry.rawInfo) or { auctionID = auctionID, quantity = rawEntryQty, itemLink = entry.itemLink or deal.itemLink, itemKey = deal.itemKey },
		auctionID
	) or 1
	if not auctionID or auctionID <= 0 or not buyout or buyout <= 0 then
		return false, "invalid_listing"
	end

	local settings = SE.GetSettings()
	local maxSpend = math.floor(safeNumber(settings.maxSpendCopper) or 0)
	if maxSpend > 0 and buyout > maxSpend then
		setStatusText("Auction buyout exceeds max spend limit.")
		return false, "exceeds_max_spend"
	end

	local playerMoney = getPlayerMoney()
	if playerMoney ~= nil and buyout > playerMoney then
		setStatusText("Not enough gold for this auction.")
		return false, "insufficient_gold"
	end

	local relist = safeNumber(deal.relistPrice) or 0
	local cut = safeNumber(deal.ahCutRate) or SE.GetDynamicAuctionCut()
	local gross = relist * qty
	local estProfit = (relist > 0) and (gross - math.floor(gross * cut + 0.5) - buyout) or 0
	if (relist > 0 and estProfit <= 0) or (safeNumber(deal.netProfit) ~= nil and deal.netProfit <= 0) then
		deal.status = "not_profitable"
		setStatusText("Remaining listing is no longer profitable.")
		notify("gap_deals", SE.gapDeals)
		return false, "unprofitable"
	end

	local okCh, errCh = acquireSniperChannel("item")
	if not okCh then
		setStatusText("Auction House channel busy (" .. tostring(errCh or "busy") .. ").")
		return false, errCh or "ah_busy"
	end

	local p = {
		idKey = deal.idKey,
		kind = "item",
		mode = deal.mode or "gap",
		deal = deal,
		itemID = deal.itemID,
		auctionID = math.floor(auctionID),
		buyoutAmount = buyout,
		qty = qty,
		estProfit = estProfit,
		state = "buying",
		startedAt = nowMono(),
	}
	SE.purchase = p
	deal.status = "buying"
	deal.lastError = nil

	-- Defensively seed Analytics.Capture cache with resolved lotQty BEFORE PlaceBid
	seedCaptureAuctionInfo(p.auctionID, deal.itemID, deal.itemKey, entry.itemLink or deal.itemLink, buyout, qty, entry.rawInfo)

	-- Dispatch PlaceBid synchronously FIRST with zero UI refresh work in between!
	local ok, accepted = pcall(ah.PlaceBid, p.auctionID, buyout)
	if SE.purchase ~= p then
		return p._completed == true, (not p._completed) and "aborted_during_call" or nil
	end
	if not ok or accepted == false then
		abortPurchase("PlaceBid failed.", false)
		return false, "bid_failed"
	end

	setStatusText(string.format("Buying %s (%d listings left)...",
		deal.itemName or ("Item " .. tostring(deal.itemID)), #queue))
	notify("purchase_started", p)

	-- Watchdog: release SE.purchase after 15s if listing was sniped and no completion fires.
	-- Pop the dead sniped auctionID from buyQueue so the next click tries lot #2 (or re-checks live).
	afterDelay(SE.BUY_WATCHDOG_TIMEOUT, function()
		if SE.purchase == p and p.state == "buying" then
			local d = p.deal
			if d and safeTable(d.buyQueue) then
				popAuctionFromQueue(d.buyQueue, p.auctionID)
				local left = recalcItemGapDealRemaining(d)
				if left == 0 or (safeNumber(d.netProfit) or 0) <= 0 then
					d.buyQueue = nil
					d.listingCount = 0
					d.remainingListings = 0
					d.needsLiveScan = true
				end
			end
			abortPurchase("Auction buyout timed out (15s) - listing may have been sniped.", false)
			notify("gap_deals", SE.gapDeals)
		end
	end)
	return true
end

local function applyGapItemCheckRows(deal, rows, itemKey)
	SE.pendingCheck = nil
	if not safeTable(deal) then return end

	local evalOpts = {}
	if safeTable(deal._checkOpts) then
		for k, v in pairs(deal._checkOpts) do
			evalOpts[k] = v
		end
	end
	if evalOpts.refPrice == nil and deal.refPrice then evalOpts.refPrice = deal.refPrice end
	if evalOpts.dailySold == nil and deal.dailySold then evalOpts.dailySold = deal.dailySold end
	evalOpts.itemKey = safeTable(itemKey) or safeTable(deal.itemKey)
	evalOpts.itemLink = deal.itemLink
	evalOpts.source = "Live"

	local fresh = SE.EvaluateItemGap(deal.itemID, rows, evalOpts)
	if fresh then
		deal.kind = "item"
		deal.isCommodity = false
		deal.itemKey = fresh.itemKey or deal.itemKey
		deal.itemName = fresh.itemName or deal.itemName
		deal.icon = fresh.icon or deal.icon
		deal.quality = fresh.quality or deal.quality
		deal.itemLink = fresh.itemLink or deal.itemLink
		deal.buyQty = fresh.buyQty
		deal.quantity = fresh.quantity
		deal.listingCount = fresh.listingCount
		deal.remainingListings = fresh.remainingListings
		deal.totalListings = fresh.totalListings
		deal.boughtListings = 0
		deal.buyQueue = fresh.buyQueue
		deal.vendorSell = fresh.vendorSell
		deal.avgBuyPrice = fresh.avgBuyPrice
		deal.totalCost = fresh.totalCost
		deal.nextTierPrice = fresh.nextTierPrice
		deal.nextTierQty = fresh.nextTierQty
		deal.relistPrice = fresh.relistPrice
		deal.refPrice = fresh.refPrice
		deal.refSource = fresh.refSource
		deal.grossRevenue = fresh.grossRevenue
		deal.ahCutRate = fresh.ahCutRate
		deal.ahCut = fresh.ahCut
		deal.isNeutral = fresh.isNeutral
		deal.deposit = fresh.deposit
		deal.depositHours = fresh.depositHours
		deal.netProfit = fresh.netProfit
		deal.roiPct = fresh.roiPct
		deal.gapPct = fresh.gapPct
		deal.dailySold = fresh.dailySold
		deal.estHoursToSell = fresh.estHoursToSell
		deal.ladder = fresh.ladder
		deal.tiersBought = fresh.tiersBought
		deal.source = "Live"
		deal.foundAt = nowMono()
		deal.needsLiveScan = false
		deal.status = "ready"
		deal.lastError = nil
		sortGapDeals()
		setStatusText(string.format("Live listings verified (%d lots). Click Buy to purchase.", #fresh.buyQueue))
		notify("gap_checked", deal)
		notify("gap_deals", SE.gapDeals)
	else
		deal.status = "unavailable"
		deal.needsLiveScan = false
		deal.buyQueue = nil
		deal.listingCount = 0
		deal.remainingListings = 0
		setStatusText("Live check: no qualifying equipment gap listings currently on AH.")
		notify("gap_unavailable", deal)
		notify("gap_deals", SE.gapDeals)
	end
end

-- Click 1 for Snapshot Equipment Gap Deal: fetch live auctionIDs & build buyQueue
-- so Click 2 can execute PlaceBid synchronously inside OnClick.
function SE.CheckItemGapLive(deal)
	if not safeTable(deal) then return false, "no_deal" end
	local dealItemID = safeNumber(deal.itemID)
	if not dealItemID or dealItemID <= 0 then return false, "invalid_deal" end
	dealItemID = math.floor(dealItemID)
	if not isAHOpen() then
		setStatusText("Open the Auction House before checking live auctions.")
		return false, "ah_closed"
	end
	if isCartBuyerActive() then
		setStatusText("Finish or pause Cart Buyer before checking live auctions.")
		return false, "cart_buyer_busy"
	end
	if isAHBusyForSniper(true) then
		setStatusText("Auction House channel busy. Try again in a moment.")
		return false, "ah_busy"
	end
	if SE.purchase then
		return false, "purchase_in_flight"
	end

	local ah = safeTable(_G.C_AuctionHouse)
	local itemKey = safeTable(deal.itemKey)
	if not itemKey and ah and type(ah.MakeItemKey) == "function" then
		local okKey, k = pcall(ah.MakeItemKey, dealItemID, 0, 0, 0)
		if okKey then itemKey = safeTable(k) end
	end
	if not itemKey then
		itemKey = { itemID = dealItemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	end

	local ms = safeTable(ns.MarketScan)
	local useMarketScan = ms and type(ms.CheckItemLive) == "function"
	if not useMarketScan then
		if not (ah and type(ah.SendSearchQuery) == "function") then
			return false, "api_unavailable"
		end
		if not isThrottledReady() then
			setStatusText("Auction House busy. Click Check again in a moment.")
			return false, "throttled"
		end
		local okCh, errCh = acquireSniperChannel("check")
		if not okCh then
			setStatusText("Auction House channel busy (" .. tostring(errCh or "busy") .. ").")
			return false, errCh or "ah_busy"
		end
	end

	restorePreviousPendingCheck(deal)
	checkSeq = checkSeq + 1
	local seq = checkSeq
	SE.pendingCheck = {
		seq = seq,
		mode = "gap",
		deal = deal,
		itemID = deal.itemID,
		itemKey = itemKey,
		keySig = makeItemKeySignature(deal.itemID, itemKey),
		kind = "item",
		usingMarketScan = useMarketScan == true,
		startedAt = nowMono(),
	}
	deal.status = "checking"
	deal.lastError = nil
	setStatusText("Checking live Auction House listings...")
	notify("gap_checking", deal)
	notify("gap_deals", SE.gapDeals)

	if useMarketScan then
		local okCall, started, err = pcall(ms.CheckItemLive, itemKey, function(res)
			if not SE.pendingCheck or SE.pendingCheck.seq ~= seq then return end
			local rt = safeTable(res)
			if rt and rt.cancelled == true then
				SE.pendingCheck = nil
				deal.status = "ready"
				setStatusText("Live check cancelled. Click Check again.")
				notify("gap_check_failed", deal)
				notify("gap_deals", SE.gapDeals)
				return
			end
			if not rt or rt.failed then
				SE.pendingCheck = nil
				deal.status = "unavailable"
				deal.needsLiveScan = false
				deal.buyQueue = nil
				deal.listingCount = 0
				deal.remainingListings = 0
				setStatusText("Live check failed or timed out. Click Check again.")
				notify("gap_unavailable", deal)
				notify("gap_deals", SE.gapDeals)
				return
			end
			applyGapItemCheckRows(deal, rt.rawRows, rt.itemKey or itemKey)
		end)
		if not okCall or started == false then
			SE.pendingCheck = nil
			deal.status = "ready"
			setStatusText("Live check could not start. Try again.")
			notify("gap_check_failed", deal)
			notify("gap_deals", SE.gapDeals)
			return false, err or "search_failed"
		end
	else
		local ok, accepted = pcall(ah.SendSearchQuery, itemKey, priceSortSpec(), true)
		if not ok or accepted == false then
			SE.pendingCheck = nil
			releaseSniperChannelIfIdle()
			deal.status = "ready"
			setStatusText("Live search rejected. Try again.")
			notify("gap_check_failed", deal)
			notify("gap_deals", SE.gapDeals)
			return false, "search_failed"
		end
	end

	afterDelay(SE.SEARCH_TIMEOUT, function()
		if SE.pendingCheck and SE.pendingCheck.seq == seq then
			local pc = SE.pendingCheck
			SE.pendingCheck = nil
			cancelPendingCheckMS(pc)
			releaseSniperChannelIfIdle()
			deal.status = "ready"
			setStatusText("Live check timed out. Click Check again.")
			notify("gap_check_failed", deal)
			notify("gap_deals", SE.gapDeals)
		end
	end)
	return true
end

-- Unified synchronous OnClick handlers for UI_Sniper.lua
function SE.HandleRowAction(deal, action)
	if action == "cancel" then
		if SE.purchase and (not deal or SE.purchase.deal == deal) then
			return SE.CancelActivePurchase("Purchase cancelled by user.")
		end
		if SE.pendingCheck and SE.pendingCheck.mode == "gap" and (not deal or SE.pendingCheck.deal == deal) then
			local pc = SE.pendingCheck
			local d = pc.deal
			SE.pendingCheck = nil
			cancelPendingCheckMS(pc)
			releaseSniperChannelIfIdle()
			if d and d.status == "checking" then
				d.status = "ready"
			end
			setStatusText("Check cancelled by user.")
			notify("gap_deals", SE.gapDeals)
			return true
		end
		return false, "no_purchase"
	end
	if not safeTable(deal) then return false, "no_deal" end
	if deal.kind == "item" then
		if deal.needsLiveScan or not safeTable(deal.buyQueue) then
			return SE.CheckItemGapLive(deal)
		end
		return SE.StartItemGapBuy(deal)
	end
	if SE.purchase and SE.purchase.deal == deal
		and SE.purchase.kind == "commodity" and SE.purchase.state == "awaiting_confirm" then
		return SE.ConfirmCommodityBuy(deal)
	end
	return SE.StartCommodityBuy(deal)
end

function SE.HandleVendorAction(deal, action)
	if action == "cancel" then
		if SE.purchase and (not deal or SE.purchase.deal == deal) then
			return SE.CancelActivePurchase("Purchase cancelled by user.")
		end
		if SE.pendingCheck and (not deal or SE.pendingCheck.deal == deal) then
			local pc = SE.pendingCheck
			local d = pc.deal
			SE.pendingCheck = nil
			cancelPendingCheckMS(pc)
			releaseSniperChannelIfIdle()
			if d then
				if d.verifiedAt and (nowMono() - d.verifiedAt) > SE.LIVE_CHECK_TTL then
					d.verifiedAt = nil
				end
				d.status = (d.verifiedAt and "ready_to_buy") or "unverified"
			end
			setStatusText("Check cancelled by user.")
			notify("vendor_status", { scope = "vendor", message = "Check cancelled by user." })
			return true
		end
		return false, "no_purchase"
	end
	if not safeTable(deal) then return false, "no_deal" end
	if action == "check" then
		return SE.StartVendorCheck(deal)
	end
	if SE.purchase and SE.purchase.deal == deal
		and SE.purchase.kind == "commodity" and SE.purchase.state == "awaiting_confirm" then
		return SE.ConfirmCommodityBuy(deal)
	end
	if deal.status == "ready_to_buy" then
		return SE.ExecuteVendorBuy(deal)
	end
	return SE.StartVendorCheck(deal)
end

function SE.HandleDEAction(deal, action)
	if action == "cancel" then
		if SE.purchase and (not deal or SE.purchase.deal == deal) then
			return SE.CancelActivePurchase("Purchase cancelled by user.")
		end
		if SE.pendingCheck and (not deal or SE.pendingCheck.deal == deal) then
			local pc = SE.pendingCheck
			local d = pc.deal
			SE.pendingCheck = nil
			cancelPendingCheckMS(pc)
			releaseSniperChannelIfIdle()
			if d then
				if d.verifiedAt and (nowMono() - d.verifiedAt) > SE.LIVE_CHECK_TTL then
					d.verifiedAt = nil
					d.buyQueue = nil
					d._rawBuyQueue = nil
					d.listingCount = 0
					d.remainingListings = 0
				end
				d.status = (d.verifiedAt and "ready_to_buy") or "unverified"
			end
			setStatusText("Check cancelled by user.")
			notify("de_status", { scope = "de", message = "Check cancelled by user." })
			return true
		end
		return false, "no_purchase"
	end
	if not safeTable(deal) then return false, "no_deal" end
	if action == "check" then
		return SE.StartDECheck(deal)
	end
	if deal.status == "ready_to_buy" then
		return SE.ExecuteDEBuy(deal)
	end
	return SE.StartDECheck(deal)
end

-------------------------------------------------------------------------------
-- Live Gap Sniper 2-Stage Sweep & Rotation (Event-Driven, Zero OnUpdate)
-------------------------------------------------------------------------------

local function evaluateLiveGapResult(itemID, isItem, rawRows, tiers, itemKey)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil end

	local evalOpts = {}
	for k, v in pairs(SE.scan.opts or {}) do
		evalOpts[k] = v
	end
	local keySig = makeItemKeySignature(id, itemKey)
	local meta = (keySig and SE.scan.shortlistByKey and SE.scan.shortlistByKey[keySig])
		or (SE.scan.shortlistByID and SE.scan.shortlistByID[id])
		or nil
	if meta then
		if evalOpts.refPrice == nil and meta.refPrice then evalOpts.refPrice = meta.refPrice end
		if evalOpts.dailySold == nil and meta.dailySold then evalOpts.dailySold = meta.dailySold end
		if evalOpts.itemKey == nil and meta.itemKey then evalOpts.itemKey = meta.itemKey end
		if evalOpts.itemLink == nil and meta.itemLink then evalOpts.itemLink = meta.itemLink end
	end
	if safeTable(itemKey) then
		evalOpts.itemKey = itemKey
	end
	evalOpts.source = "Live"

	local deal
	if isItem then
		deal = SE.EvaluateItemGap(id, rawRows, evalOpts)
	else
		if safeTable(tiers) and #tiers >= 2 then
			deal = SE.EvaluateCommodityGap(id, tiers, evalOpts)
		end
	end

	if deal then
		upsertGapDeal(deal)
		SE.scan.dealsFound = SE.scan.dealsFound + 1
		notify("gap_deals", SE.gapDeals)
	end
	return deal
end

stepGapScan = function()
	if not SE.scan.active or SE.scan.phase ~= "drill" then return end
	if not isAHOpen() then
		SE.StopGapScan("Auction House closed.")
		return
	end
	if SE.purchase then
		-- Pause stepping while a purchase is in flight; resumes after completion/abort
		return
	end
	local ah = safeTable(_G.C_AuctionHouse)
	if not (ah and type(ah.SendSearchQuery) == "function") then
		SE.StopGapScan("Auction House search API unavailable.")
		return
	end

	local nextIdx = SE.scan.index + 1
	if nextIdx > SE.scan.total then
		SE.StopGapScan(string.format("Gap scan complete: %d deals from %d hits.",
			SE.scan.dealsFound, SE.scan.scanned))
		return
	end

	if not isThrottledReady() then
		local seq = scanSeq
		afterDelay(0.25, function()
			if SE.scan.active and SE.scan.phase == "drill" and scanSeq == seq then
				stepGapScan()
			end
		end)
		return
	end

	local okCh = acquireSniperChannel("drill")
	if not okCh then
		local seq = scanSeq
		afterDelay(0.5, function()
			if SE.scan.active and SE.scan.phase == "drill" and scanSeq == seq then
				stepGapScan()
			end
		end)
		return
	end

	local cand = SE.scan.shortlist[nextIdx]
	local itemKey = cand.itemKey
	if not itemKey and type(ah.MakeItemKey) == "function" then
		local okK, k = pcall(ah.MakeItemKey, cand.itemID, 0, 0, 0)
		if okK then itemKey = safeTable(k) end
	end
	if not itemKey then
		itemKey = { itemID = cand.itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	end
	local watchSig = cand.sig or makeItemKeySignature(cand.itemID, itemKey)

	SE.scan.index = nextIdx
	SE.scan.awaitingItemID = cand.itemID
	SE.scan.awaitingKeySig = watchSig
	SE.scan.awaitingItemKey = itemKey
	SE.scan.awaitingPages = 0

	notify("scan_progress", SE.GetScanProgress())
	local ok, accepted = pcall(ah.SendSearchQuery, itemKey, priceSortSpec(), true)
	if not ok or accepted == false then
		SE.scan.awaitingItemID = nil
		SE.scan.awaitingKeySig = nil
		SE.scan.awaitingItemKey = nil
		local seq = scanSeq
		afterDelay(0.5, function()
			if SE.scan.active and SE.scan.phase == "drill" and scanSeq == seq then
				stepGapScan()
			end
		end)
		return
	end

	local seq = scanSeq
	afterDelay(SE.SEARCH_TIMEOUT, function()
		if SE.scan.active and SE.scan.phase == "drill" and scanSeq == seq and SE.scan.awaitingKeySig == watchSig then
			SE.scan.awaitingItemID = nil
			SE.scan.awaitingKeySig = nil
			SE.scan.awaitingItemKey = nil
			SE.scan.scanned = SE.scan.scanned + 1
			stepGapScan()
		end
	end)
end

local function recordDrillCompletion(itemID, itemKey, deal)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return end
	local rSig = makeItemKeySignature(id, itemKey)
	local meta = (rSig and SE.scan.shortlistByKey and SE.scan.shortlistByKey[rSig])
		or (SE.scan.shortlistByID and SE.scan.shortlistByID[id])
		or nil
	local cacheSig = (meta and meta.sig) or rSig
	if meta and cacheSig ~= nil then
		local drillEcon, drillIsNeutral, drillFilterSig = buildGapDrillFilterSig(SE.scan.opts and SE.scan.opts.econ, SE.scan.opts)
		local isNew = (SE.drillCache[cacheSig] == nil)
		SE.drillCache[cacheSig] = {
			minPrice = meta.minPrice,
			totalQuantity = meta.totalQuantity or 0,
			drilledAt = nowMono(),
			deal = deal,
			econ = drillEcon,
			isNeutral = drillIsNeutral,
			filterSig = drillFilterSig,
		}
		if isNew then
			cacheTrack.drillCount = cacheTrack.drillCount + 1
			if cacheTrack.drillCount > (SE.MAX_DRILL_CACHE or 2000) then
				trimDrillCache(SE.MAX_DRILL_CACHE)
			end
		end
	end
end

local function findBrowseStarter()
	local ms = safeTable(ns.MarketScan)
	if ms and type(ms.EnsureBrowseRunning) == "function" then
		return ms.EnsureBrowseRunning, false, true
	end
	local app = safeTable(ns.app)
	-- Fallback if EnsureBrowseRunning is absent: attach if already active rather than toggling off
	if ms and type(ms.GetState) == "function" then
		local okS, st = pcall(ms.GetState)
		local stTbl = okS and safeTable(st) or nil
		if stTbl and safeBool(stTbl.active) == true then
			return nil, true, false
		end
	end
	if app and type(app.refreshAllMarketValues) == "function" then
		return app.refreshAllMarketValues, false, false
	end
	return nil, false, false
end

startGapDrillStage = function(scanOpts, econ, fromBrowse)
	local opts = safeTable(scanOpts) or {}
	local buildOpts = {}
	for k, v in pairs(opts) do buildOpts[k] = v end
	buildOpts.econ = activeEconomy(econ or opts.econ)

	local shortlist, reusedDeals = SE.BuildGapShortlist(buildOpts)
	local emptyReason = (safeTable(shortlist) and safeString(shortlist.reason)) or nil
	local shouldClearStale = (not fromBrowse) and (opts.append ~= true) and (opts.keepExisting ~= true)
	local function applyReusedDeals()
		local cnt = 0
		if safeTable(reusedDeals) and #reusedDeals > 0 then
			for i = 1, #reusedDeals do
				if reusedDeals[i] then
					upsertGapDeal(reusedDeals[i], true)
					cnt = cnt + 1
				end
			end
			if cnt > 0 then
				sortGapDeals()
			end
			notify("gap_deals", SE.gapDeals)
		end
		return cnt
	end
	if #shortlist == 0 then
		if shouldClearStale then
			clearStaleGapDeals()
		end
		local reusedCount = applyReusedDeals()
		SE.scan.active = false
		SE.scan.phase = "idle"
		SE.scan.awaitingBrowse = false
		SE.scan.startedBrowse = false
		SE.scan.browseStartMono = nil
		SE.scan.usingMarketScan = false
		SE.scan.shortlist = {}
		SE.scan.shortlistByID = {}
		SE.scan.shortlistByKey = {}
		SE.scan.total = 0
		SE.scan.scanned = 0
		SE.scan.dealsFound = reusedCount
		SE.scan.lastEmptyReason = (reusedCount == 0) and emptyReason or nil
		if reusedCount > 0 then
			setStatusText(string.format("Gap scan complete: %d cached deals (market unchanged).", reusedCount))
		elseif emptyReason == "insufficient_live_history" then
			setStatusText("Scan the AH at least twice (15+ minutes apart) to build local baseline prices for Gap Sniper.")
		else
			setStatusText("No items matched your shortlist filters.")
		end
		notify("scan_stopped", SE.GetScanProgress())
		return reusedCount > 0, reusedCount > 0 and "cached" or (emptyReason or "empty_shortlist")
	end
	SE.scan.lastEmptyReason = nil

	scanSeq = scanSeq + 1
	local seq = scanSeq
	local byID = {}
	local byKey = {}
	for i = 1, #shortlist do
		local entry = shortlist[i]
		local sig = entry.sig or makeItemKeySignature(entry.itemID, entry.itemKey)
		if sig ~= nil then
			byKey[sig] = entry
		end
		if byID[entry.itemID] == nil then
			byID[entry.itemID] = entry
		end
	end

	SE.scan.active = true
	SE.scan.phase = "drill"
	SE.scan.awaitingBrowse = false
	SE.scan.startedBrowse = false
	SE.scan.shortlist = shortlist
	SE.scan.shortlistByID = byID
	SE.scan.shortlistByKey = byKey
	SE.scan.index = 0
	SE.scan.total = #shortlist
	SE.scan.scanned = 0
	SE.scan.dealsFound = 0
	SE.scan.awaitingItemID = nil
	SE.scan.awaitingKeySig = nil
	SE.scan.awaitingItemKey = nil
	SE.scan.awaitingPages = 0
	SE.scan.opts = opts
	SE.scan.usingMarketScan = false

	local ms = safeTable(ns.MarketScan)
	if ms and type(ms.StartSniperQueue) == "function" then
		local queueItems = {}
		for i = 1, #shortlist do
			queueItems[i] = shortlist[i].itemKey or shortlist[i].itemID
		end
		SE.scan.usingMarketScan = true
		setStatusText(string.format("Stage 2/2: Drilling 0 / %d hits | Deals: 0", #shortlist))
		notify(fromBrowse and "scan_progress" or "scan_started", SE.GetScanProgress())

		local okCall, started, addedOrErr = pcall(ms.StartSniperQueue, queueItems, function(res)
			if not SE.scan.active or scanSeq ~= seq then return end
			local rt = safeTable(res)
			if rt and rt.cancelled == true then
				SE.scan.active = false
				SE.scan.phase = "idle"
				SE.scan.usingMarketScan = false
				setStatusText("Gap scan cancelled.")
				notify("scan_stopped", SE.GetScanProgress())
				return
			end
			SE.scan.scanned = SE.scan.scanned + 1
			if rt and not rt.failed then
				local isItem = (rt.whole == true) or (rt.isCommodity == false)
				local deal
				if isItem then
					deal = evaluateLiveGapResult(rt.itemID, true, rt.rawRows, nil, rt.itemKey)
				else
					local tiers = extractTiersFromMarketScanResult(rt)
					deal = evaluateLiveGapResult(rt.itemID, false, nil, tiers, rt.itemKey)
				end
				recordDrillCompletion(rt.itemID, rt.itemKey, deal)
			end
			setStatusText(string.format("Stage 2/2: Drilling %d / %d hits | Deals: %d",
				SE.scan.scanned, SE.scan.total, SE.scan.dealsFound))
			notify("scan_progress", SE.GetScanProgress())
			if SE.scan.scanned >= SE.scan.total then
				SE.scan.active = false
				SE.scan.phase = "idle"
				SE.scan.usingMarketScan = false
				setStatusText(string.format("Gap scan complete: %d deals from %d hits.",
					SE.scan.dealsFound, SE.scan.scanned))
				notify("scan_stopped", SE.GetScanProgress())
			end
		end, { maxPages = SE.MAX_COMMODITY_PAGES })

		if not okCall or started == false then
			SE.scan.active = false
			SE.scan.phase = "idle"
			SE.scan.usingMarketScan = false
			setStatusText("Could not start live Gap Scan.")
			notify("scan_stopped", SE.GetScanProgress())
			return false, addedOrErr or "queue_failed"
		end
		if shouldClearStale and SE.scan.dealsFound == 0 then
			clearStaleGapDeals()
		end
		applyReusedDeals()

		local added = safeNumber(addedOrErr)
		if added and added >= 0 then
			SE.scan.total = math.floor(added)
			if SE.scan.active and scanSeq == seq then
				if SE.scan.total == 0 or SE.scan.scanned >= SE.scan.total then
					SE.scan.active = false
					SE.scan.phase = "idle"
					SE.scan.usingMarketScan = false
					setStatusText(string.format("Gap scan complete: %d deals from %d hits.",
						SE.scan.dealsFound, SE.scan.scanned))
					notify("scan_stopped", SE.GetScanProgress())
				else
					setStatusText(string.format("Stage 2/2: Drilling %d / %d hits | Deals: %d",
						SE.scan.scanned, SE.scan.total, SE.scan.dealsFound))
					notify("scan_progress", SE.GetScanProgress())
				end
			end
		end
		return true
	end

	if shouldClearStale then
		clearStaleGapDeals()
	end
	applyReusedDeals()
	setStatusText(string.format("Stage 2/2: Drilling 0 / %d hits | Deals: 0", #shortlist))
	notify(fromBrowse and "scan_progress" or "scan_started", SE.GetScanProgress())
	stepGapScan()
	return true
end

function SE.StartGapScan(opts)
	if not isAHOpen() then
		setStatusText("Open the Auction House to run a live Gap Scan.")
		return false, "ah_closed"
	end
	if isCartBuyerActive() then
		setStatusText("Finish or pause Cart Buyer before starting a live Gap Scan.")
		return false, "cart_buyer_busy"
	end
	if isAHBusyForSniper(true) then
		setStatusText("Auction House channel busy. Try again in a moment.")
		return false, "ah_busy"
	end

	local scanOpts = {}
	if safeTable(opts) then
		for k, v in pairs(opts) do scanOpts[k] = v end
	end
	local econ = activeEconomy(scanOpts.econ)
	scanOpts.econ = econ

	local browseFresh = false
	if SE.scan.lastBrowseAt and SE.scan.lastBrowseEcon == econ then
		local age = nowMono() - SE.scan.lastBrowseAt
		if age >= 0 and age < SE.BROWSE_FRESH_TTL then
			browseFresh = true
		end
	end

	local browseStarter, browseAlreadyActive, isEnsure = findBrowseStarter()
	local canBrowse = (browseStarter ~= nil) or browseAlreadyActive
	local wantBrowse = (scanOpts.fullHouseSweep ~= false)
		and (scanOpts.skipBrowse ~= true)
		and canBrowse
		and ((scanOpts.forceBrowse == true) or (not browseFresh))

	if wantBrowse then
		local ms = safeTable(ns.MarketScan)
		if SE.scan.usingMarketScan then
			if ms and type(ms.CancelSniperQueue) == "function" then
				pcall(ms.CancelSniperQueue)
			end
		end
		local alreadyActive = browseAlreadyActive
		if not alreadyActive and isEnsure and ms and type(ms.GetState) == "function" then
			local okS, st = pcall(ms.GetState)
			local stTbl = okS and safeTable(st) or nil
			if stTbl and safeBool(stTbl.active) == true then
				alreadyActive = true
			end
		end

		scanSeq = scanSeq + 1
		local seq = scanSeq
		SE.scan.active = true
		SE.scan.phase = "browse"
		SE.scan.awaitingBrowse = true
		SE.scan.startedBrowse = false
		SE.scan.browseSeen = 0
		SE.scan.browseStartMono = alreadyActive and (nowMono() - SE.BROWSE_FRESH_TTL) or nowMono()
		SE.scan.shortlist = {}
		SE.scan.shortlistByID = {}
		SE.scan.shortlistByKey = {}
		SE.scan.index = 0
		SE.scan.total = 0
		SE.scan.scanned = 0
		SE.scan.dealsFound = 0
		SE.scan.awaitingItemID = nil
		SE.scan.awaitingKeySig = nil
		SE.scan.awaitingItemKey = nil
		SE.scan.awaitingPages = 0
		SE.scan.lastEmptyReason = nil
		SE.scan.opts = scanOpts
		SE.scan.usingMarketScan = false
		setStatusText("Stage 1/2: Sweeping all AH lowest prices...")
		notify("scan_started", SE.GetScanProgress())

		if not browseAlreadyActive then
			local okCall, started, ensureStatus = pcall(browseStarter)
			-- Handle synchronous OnBrowseScanComplete / OnBrowseScanCancelled inside starter gracefully
			if scanSeq ~= seq or not SE.scan.awaitingBrowse then
				return true
			end
			if not okCall or started == false then
				SE.scan.active = false
				SE.scan.phase = "idle"
				SE.scan.awaitingBrowse = false
				SE.scan.startedBrowse = false
				SE.scan.browseStartMono = nil
				setStatusText("Could not start full AH Browse sweep.")
				notify("scan_stopped", SE.GetScanProgress())
				return false, "browse_failed"
			end
			if scanOpts.append ~= true and scanOpts.keepExisting ~= true then
				clearStaleGapDeals()
			end
			if isEnsure and ensureStatus == "already_active" then
				SE.scan.startedBrowse = false
				SE.scan.browseStartMono = nowMono() - SE.BROWSE_FRESH_TTL
			else
				if not alreadyActive then
					SE.PruneBrowseCache(econ)
					clearStaleVendorDeals()
					clearStaleDEDeals()
				end
				SE.scan.startedBrowse = true
			end
		elseif scanOpts.append ~= true and scanOpts.keepExisting ~= true then
			clearStaleGapDeals()
		end
		return true
	end

	-- When jumping directly to Stage 2 from a <60s complete browse (not skipBrowse),
	-- drill ONLY live browse hits from that sweep for the active economy.
	if browseFresh and canBrowse and scanOpts.skipBrowse ~= true and scanOpts.fullHouseSweep ~= false
		and scanOpts.browseOnly == nil and SE.scan.lastCompleteBrowseStart ~= nil then
		scanOpts.browseOnly = true
		scanOpts.minUpdatedAt = SE.scan.lastCompleteBrowseStart
	end

	return startGapDrillStage(scanOpts, econ, false)
end

function SE.StopGapScan(reason)
	scanSeq = scanSeq + 1
	local ms = safeTable(ns.MarketScan)
	local wasUsingMS = SE.scan.usingMarketScan
	local wasAwaitingBrowse = SE.scan.awaitingBrowse
	local wasStartedBrowse = SE.scan.startedBrowse

	-- Clear scan state BEFORE calling MarketScan cancel hooks to prevent re-entrancy
	SE.scan.active = false
	SE.scan.phase = "idle"
	SE.scan.awaitingBrowse = false
	SE.scan.startedBrowse = false
	SE.scan.browseStartMono = nil
	SE.scan.usingMarketScan = false
	SE.scan.awaitingItemID = nil
	SE.scan.awaitingKeySig = nil
	SE.scan.awaitingItemKey = nil
	SE.scan.awaitingPages = 0

	if wasUsingMS then
		if ms and type(ms.CancelSniperQueue) == "function" then
			pcall(ms.CancelSniperQueue)
		end
	end
	if wasAwaitingBrowse and wasStartedBrowse then
		if ms and type(ms.CancelBrowseScan) == "function" then
			pcall(ms.CancelBrowseScan)
		elseif safeTable(ns.app) and type(ns.app.cancelMarketScan) == "function" then
			pcall(ns.app.cancelMarketScan, false)
		end
	end
	releaseSniperChannelIfIdle()
	if syncSniperEvents then syncSniperEvents() end
	setStatusText(reason or "Gap scan stopped.")
	notify("scan_stopped", SE.GetScanProgress())
end

function SE.GetScanProgress()
	local neutral = SE.IsNeutralAH()
	return {
		active = SE.scan.active,
		phase = SE.scan.phase or "idle",
		awaitingBrowse = SE.scan.awaitingBrowse == true,
		browseSeen = SE.scan.browseSeen or 0,
		scanned = SE.scan.scanned,
		total = SE.scan.total,
		dealsFound = SE.scan.dealsFound,
		isNeutral = neutral,
		ahCutRate = neutral and SE.NEUTRAL_AH_CUT or SE.FACTION_AH_CUT,
		reason = SE.scan.lastEmptyReason,
		statusText = SE.scan.statusText,
	}
end

function SE.GetSessionStats()
	return SE.session
end

function SE.ResetSessionStats()
	SE.session.buys = 0
	SE.session.spent = 0
	SE.session.estProfit = 0
	SE.session.gapDealsFound = 0
	SE.session.vendorDealsFound = 0
	SE.session.deDealsFound = 0
	notify("session", SE.session)
end

-------------------------------------------------------------------------------
-- Event Handlers (Dedicated Event Frame - Never Swallowed by MarketScan)
-------------------------------------------------------------------------------

local function handleCommodityPriceUpdated(newUnitPrice, newTotalPrice)
	local p = SE.purchase
	if not p or p.kind ~= "commodity"
		or (p.state ~= "quoting" and p.state ~= "awaiting_confirm") then
		return
	end

	local unit = safeNumber(newUnitPrice)
	local total = safeNumber(newTotalPrice)
	if not unit or unit <= 0 or not total or total <= 0 then
		abortPurchase("Invalid or secret commodity quote received.", true)
		return
	end

	unit = math.floor(unit)
	total = math.floor(total)

	local playerMoney = getPlayerMoney()
	if playerMoney ~= nil and total > playerMoney then
		abortPurchase("Quote exceeds available gold.", true)
		return
	end

	if total > p.maxTotalWithTolerance then
		abortPurchase("Price moved above tolerance ceiling. Cancelled.", true)
		return
	end

	if p.mode == "vendor" and p.vendorSell then
		local settings = SE.GetSettings()
		local vMinP = math.max(0, safeNumber(p.vendorMinProfit) or safeNumber(settings.vendorMinProfitCopper) or 0)
		local vendorCeiling = (vMinP > 0) and ((p.vendorSell - vMinP) * p.qty) or ((p.vendorSell * p.qty) - 1)
		if total > vendorCeiling then
			abortPurchase("Commodity quote no longer meets vendor profit floor.", true)
			return
		end
		p.estProfit = (p.vendorSell * p.qty) - total
	elseif p.mode == "gap" then
		local settings = SE.GetSettings()
		local minP = math.max(0, safeNumber(settings.minProfitCopper) or 0)
		local liveNetProfit = nil
		if p.relistPrice and p.relistPrice > 0 then
			local cutRate = safeNumber(p.ahCutRate) or SE.GetDynamicAuctionCut()
			local gross = p.relistPrice * p.qty
			local ahCut = math.floor(gross * cutRate + 0.5)
			liveNetProfit = (gross - ahCut) - total
		elseif p.initialEstProfit ~= nil and p.expectedTotal and p.expectedTotal > 0 then
			liveNetProfit = p.initialEstProfit - (total - p.expectedTotal)
		end
		if liveNetProfit ~= nil then
			if liveNetProfit <= 0 or (minP > 0 and liveNetProfit < minP) then
				abortPurchase("Commodity quote slippage eroded Gap profit below floor. Cancelled.", true)
				return
			end
			p.estProfit = liveNetProfit
		end
	end

	p.verifiedUnitPrice = unit
	p.verifiedTotalPrice = total
	p.state = "awaiting_confirm"
	p.quoteSerial = (p.quoteSerial or 0) + 1
	if p.deal then
		p.deal.status = "awaiting_confirm"
	end

	setStatusText(string.format("Quote locked: %dx at %s total. Click Confirm to buy.", p.qty, formatCopperPlain(total)))
	notify("purchase_quoted", p)

	local window = SE.QUOTE_TIMEOUT
	local ah = safeTable(_G.C_AuctionHouse)
	if ah and type(ah.GetQuoteDurationRemaining) == "function" then
		local okQ, left = pcall(ah.GetQuoteDurationRemaining)
		local ln = okQ and safeNumber(left) or nil
		if ln and ln > 0 then
			window = math.max(5, math.min(120, ln))
		end
	end

	local serial = p.quoteSerial
	afterDelay(window, function()
		if SE.purchase == p and p.state == "awaiting_confirm" and p.quoteSerial == serial then
			abortPurchase("Commodity price quote expired before Confirm.", true)
		end
	end)
end

local function handleCommodityPurchaseSucceeded()
	local p = SE.purchase
	if not p or p.kind ~= "commodity" or p.state ~= "confirming" then
		return
	end
	if isCartBuyerConfirming() then
		return
	end
	p._completed = true
	SE.purchase = nil
	releaseSniperChannel()
	if syncSniperEvents then syncSniperEvents() end
	local spent = p.verifiedTotalPrice or p.expectedTotal or 0
	SE.session.buys = SE.session.buys + 1
	SE.session.spent = SE.session.spent + spent
	SE.session.estProfit = SE.session.estProfit + (p.estProfit or 0)
	if p.deal then
		p.deal.status = "bought"
	end
	local msg = string.format("Bought %dx %s.", p.qty, (p.deal and p.deal.itemName) or ("Item " .. tostring(p.itemID)))
	p.statusText = msg
	setStatusText(msg)
	notify("purchase_succeeded", p)
	if SE.scan.active and not SE.scan.usingMarketScan then
		stepGapScan()
	end
end

local function handleItemPurchaseCompleted(auctionID)
	local p = SE.purchase
	if not p or p.kind ~= "item" or p.state ~= "buying" then
		return
	end
	if isCartBuyerConfirming() then
		local ch = safeTable(ns.AHChannel)
		local owner = nil
		if ch and type(ch.GetOwner) == "function" then
			local okO, own = pcall(ch.GetOwner)
			if okO then owner = safeString(own) end
		end
		if owner ~= "sniper" then
			return
		end
	end
	local aid = safeNumber(auctionID)
	if aid and aid > 0 and aid ~= p.auctionID then
		return
	end
	p._completed = true
	SE.purchase = nil
	releaseSniperChannel()
	if syncSniperEvents then syncSniperEvents() end
	local spent = p.buyoutAmount or 0
	SE.session.buys = SE.session.buys + 1
	SE.session.spent = SE.session.spent + spent
	SE.session.estProfit = SE.session.estProfit + (p.estProfit or 0)

	local deal = p.deal
	if deal then
		if deal.mode == "gap" and safeTable(deal.buyQueue) then
			popAuctionFromQueue(deal.buyQueue, p.auctionID)
			local left = recalcItemGapDealRemaining(deal)
			deal.boughtListings = (safeNumber(deal.boughtListings) or 0) + 1
			deal.totalListings = safeNumber(deal.totalListings) or (left + deal.boughtListings)
			local keepMore = (left > 0 and (safeNumber(deal.netProfit) or 0) > 0)
			if keepMore then
				local head = safeTable(deal.buyQueue[1])
				local relist = safeNumber(deal.relistPrice) or 0
				if head and relist > 0 then
					local hQty = math.max(1, math.floor(safeNumber(head.lotQty) or safeNumber(head.quantity) or 1))
					local hBuy = math.floor(safeNumber(head.buyoutAmount) or 0)
					local cut = safeNumber(deal.ahCutRate) or SE.GetDynamicAuctionCut()
					local hGross = relist * hQty
					if (hGross - math.floor(hGross * cut + 0.5) - hBuy) <= 0 then
						keepMore = false
					end
				end
			end
			if keepMore then
				deal.status = "ready"
				deal.foundAt = nowMono()
				setStatusText(string.format("Bought %s (%d cheap listings left - click Buy).",
					deal.itemName or ("Item " .. tostring(p.itemID)), left))
			else
				for qi = #deal.buyQueue, 1, -1 do
					deal.buyQueue[qi] = nil
				end
				deal.listingCount = 0
				deal.remainingListings = 0
				deal.status = "bought"
				setStatusText(string.format("Bought all cheap listings for %s.",
					deal.itemName or ("Item " .. tostring(p.itemID))))
			end
			notify("gap_deals", SE.gapDeals)
		elseif deal.mode == "vendor" and safeTable(deal.buyQueue) then
			popAuctionFromQueue(deal.buyQueue, p.auctionID)
			local left = recalcVendorItemQueue(deal)
			deal.boughtListings = (safeNumber(deal.boughtListings) or 0) + 1
			deal.totalListings = safeNumber(deal.totalListings) or (left + deal.boughtListings)
			if left > 0 then
				deal.status = "ready_to_buy"
				deal.verifiedAt = nowMono()
				setStatusText(string.format("Bought %s (%d listings left - click Buy).",
					deal.itemName or ("Item " .. tostring(p.itemID)), left))
			else
				for qi = #deal.buyQueue, 1, -1 do
					deal.buyQueue[qi] = nil
				end
				deal.status = "bought"
				setStatusText(string.format("Bought %s for %s.",
					deal.itemName or ("Item " .. tostring(p.itemID)), formatCopperPlain(spent)))
			end
			notify("vendor_deals", SE.vendorDeals)
		elseif deal.mode == "de" and (safeTable(deal.buyQueue) or safeTable(deal._rawBuyQueue)) then
			popAuctionFromQueue(deal.buyQueue, p.auctionID)
			popAuctionFromQueue(deal._rawBuyQueue, p.auctionID)
			local settings = SE.GetSettings()
			local left = recalcDEDealMoatFromQueue(deal, settings.deUseArcaneSalvager == true, settings.deMinProfitCopper or 0, settings.deApplyAHCut ~= false)
			deal.boughtListings = (safeNumber(deal.boughtListings) or 0) + 1
			deal.totalListings = safeNumber(deal.totalListings) or (left + deal.boughtListings)
			if left > 0 then
				deal.status = "ready_to_buy"
				deal.verifiedAt = nowMono()
				setStatusText(string.format("Bought %s (%d listings left - click Buy).",
					deal.itemName or ("Item " .. tostring(p.itemID)), left))
			else
				deal.status = "bought"
				setStatusText(string.format("Bought all profitable %s listings.",
					deal.itemName or ("Item " .. tostring(p.itemID))))
			end
			if #SE.deDeals > 1 then
				sortDEDeals()
			end
		else
			deal.status = "bought"
			setStatusText(string.format("Bought %s for %s.",
				deal.itemName or ("Item " .. tostring(p.itemID)), formatCopperPlain(spent)))
		end
	else
		setStatusText(string.format("Bought Item %s for %s.", tostring(p.itemID), formatCopperPlain(spent)))
	end
	p.statusText = SE.scan.statusText
	notify("purchase_succeeded", p)
	if SE.scan.active and not SE.scan.usingMarketScan and SE.scan.phase == "drill" then
		stepGapScan()
	end
end

local function readLiveItemRows(searchKey)
	local ah = safeTable(_G.C_AuctionHouse)
	if not (ah and type(ah.GetNumItemSearchResults) == "function"
		and type(ah.GetItemSearchResultInfo) == "function") then
		return {}
	end
	local okN, rawN = pcall(ah.GetNumItemSearchResults, searchKey)
	local count = okN and math.floor(safeNumber(rawN) or 0) or 0
	local rows = {}
	for i = 1, count do
		local okR, rawInfo = pcall(ah.GetItemSearchResultInfo, searchKey, i)
		local info = okR and safeTable(rawInfo) or nil
		if info then
			rows[#rows + 1] = info
		end
	end
	return rows
end

local function readLiveCommodityTiers(itemID)
	local ah = safeTable(_G.C_AuctionHouse)
	if not (ah and type(ah.GetNumCommoditySearchResults) == "function"
		and type(ah.GetCommoditySearchResultInfo) == "function") then
		return {}
	end
	local okN, rawN = pcall(ah.GetNumCommoditySearchResults, itemID)
	local n = okN and safeNumber(rawN) or 0
	local tiers = {}
	for i = 1, math.floor(n) do
		local okR, info = pcall(ah.GetCommoditySearchResultInfo, itemID, i)
		local rt = okR and safeTable(info) or nil
		if rt then
			local up = safeNumber(rt.unitPrice)
			local qty = safeNumber(rt.quantity)
			local own = safeNumber(rt.numOwnerItems) or 0
			if up and up > 0 and qty and qty > 0 then
				local avail = math.floor(qty) - math.max(0, math.floor(own))
				if avail > 0 then
					tiers[#tiers + 1] = { unitPrice = math.floor(up), quantity = avail }
				end
			end
		end
	end
	return tiers
end

local function recordSniperLiveRows(itemID, rows, tiers)
	local ms = safeTable(ns.MarketScan)
	if not (ms and type(ms.RecordLiveItemPrice) == "function") then return end
	local id = safeNumber(itemID)
	if not id or id <= 0 then return end
	if safeTable(tiers) then
		local minP, totQ = nil, 0
		for i = 1, #tiers do
			local t = safeTable(tiers[i])
			if t and safeNumber(t.unitPrice) and t.unitPrice > 0 and safeNumber(t.quantity) and t.quantity > 0 then
				minP = minP and math.min(minP, t.unitPrice) or t.unitPrice
				totQ = totQ + t.quantity
			end
		end
		if minP and totQ > 0 then
			pcall(ms.RecordLiveItemPrice, id, minP, totQ, { itemWide = false })
		end
		return
	end
	if safeTable(rows) then
		local minP, totQ = nil, 0
		for i = 1, #rows do
			local r = safeTable(rows[i])
			if r then
				local bo = safeNumber(r.buyoutAmount)
				if bo and bo > 0 then
					local lotQty, bucketQty = resolveItemAuctionLotQty(id, r, safeNumber(r.auctionID))
					local unitP = math.max(1, math.floor(bo / lotQty + 0.5))
					minP = minP and math.min(minP, unitP) or unitP
					totQ = totQ + bucketQty
				end
			end
		end
		if minP and totQ > 0 then
			pcall(ms.RecordLiveItemPrice, id, minP, totQ, { itemWide = false })
		end
	end
end

local function handleVendorItemResults(itemKey)
	local pc = SE.pendingCheck
	if not pc or pc.usingMarketScan or (pc.kind ~= "item" and pc.kind ~= nil) then return end
	local kt = safeTable(itemKey)
	local keyID = kt and safeNumber(kt.itemID)
	if keyID and keyID ~= pc.itemID then return end
	if kt and pc.keySig ~= nil then
		local gotSig = makeItemKeySignature(keyID or pc.itemID, kt)
		if gotSig ~= nil and gotSig ~= pc.keySig then return end
	end

	local searchKey = kt or pc.itemKey
	local rows = readLiveItemRows(searchKey)
	recordSniperLiveRows(pc.itemID, rows, nil)
	if pc.mode == "gap" then
		applyGapItemCheckRows(pc.deal, rows, searchKey)
	elseif pc.mode == "de" then
		applyDEItemRows(pc.deal, rows)
	else
		applyVendorItemRows(pc.deal, rows)
	end
	releaseSniperChannelIfIdle()
end

local function handleVendorCommodityResults(itemID)
	local pc = SE.pendingCheck
	if not pc or pc.usingMarketScan or (pc.kind ~= "commodity" and pc.kind ~= nil) or pc.itemID ~= itemID then return end
	if pc.mode == "de" then return end
	local tiers = readLiveCommodityTiers(itemID)
	recordSniperLiveRows(itemID, nil, tiers)
	applyVendorCommodityTiers(pc.deal, tiers)
	releaseSniperChannelIfIdle()
end

local function handleGapScanCommodityResults(itemID)
	if not SE.scan.active or SE.scan.phase ~= "drill" or SE.scan.awaitingItemID ~= itemID then return end
	local ah = safeTable(_G.C_AuctionHouse)
	if ah and type(ah.HasFullCommoditySearchResults) == "function"
		and type(ah.RequestMoreCommoditySearchResults) == "function"
		and SE.scan.awaitingPages < SE.MAX_COMMODITY_PAGES then
		local okF, full = pcall(ah.HasFullCommoditySearchResults, itemID)
		if okF and safeBool(full) == false then
			SE.scan.awaitingPages = SE.scan.awaitingPages + 1
			local seq = scanSeq
			local function requestMoreWhenReady()
				if not SE.scan.active or SE.scan.phase ~= "drill" or scanSeq ~= seq or SE.scan.awaitingItemID ~= itemID then
					return
				end
				if isThrottledReady() then
					pcall(ah.RequestMoreCommoditySearchResults, itemID)
				else
					afterDelay(0.25, requestMoreWhenReady)
				end
			end
			requestMoreWhenReady()
			return
		end
	end

	local tiers = readLiveCommodityTiers(itemID)
	recordSniperLiveRows(itemID, nil, tiers)
	SE.scan.awaitingItemID = nil
	SE.scan.awaitingKeySig = nil
	SE.scan.awaitingItemKey = nil
	SE.scan.scanned = SE.scan.scanned + 1
	local deal = evaluateLiveGapResult(itemID, false, nil, tiers, nil)
	recordDrillCompletion(itemID, nil, deal)
	setStatusText(string.format("Stage 2/2: Drilling %d / %d hits | Deals: %d",
		SE.scan.scanned, SE.scan.total, SE.scan.dealsFound))
	notify("scan_progress", SE.GetScanProgress())
	stepGapScan()
end

local function handleGapScanItemResults(itemKey)
	if not SE.scan.active or SE.scan.usingMarketScan or SE.scan.phase ~= "drill" or not SE.scan.awaitingItemID then
		return
	end
	local kt = safeTable(itemKey)
	local keyID = kt and safeNumber(kt.itemID)
	if not keyID or keyID ~= SE.scan.awaitingItemID then
		return
	end
	local gotSig = makeItemKeySignature(keyID, kt)
	if SE.scan.awaitingKeySig ~= nil and gotSig ~= SE.scan.awaitingKeySig then
		return
	end
	local rows = readLiveItemRows(kt)
	recordSniperLiveRows(keyID, rows, nil)
	SE.scan.awaitingItemID = nil
	SE.scan.awaitingKeySig = nil
	SE.scan.awaitingItemKey = nil
	SE.scan.scanned = SE.scan.scanned + 1
	local deal = evaluateLiveGapResult(keyID, true, rows, nil, kt)
	recordDrillCompletion(keyID, kt, deal)
	setStatusText(string.format("Stage 2/2: Drilling %d / %d hits | Deals: %d",
		SE.scan.scanned, SE.scan.total, SE.scan.dealsFound))
	notify("scan_progress", SE.GetScanProgress())
	stepGapScan()
end

local function resolveUnresolvedForItem(id, mapTbl, byID, evalFn, upsertFn, statsBucket)
	local keysToCheck = nil
	local bucket = byID[id]
	if bucket then
		keysToCheck = {}
		for ck in pairs(bucket) do
			keysToCheck[#keysToCheck + 1] = ck
		end
	elseif mapTbl[id] then
		keysToCheck = { id }
	end
	if not keysToCheck or #keysToCheck == 0 then return false, false end

	local anyAdded = false
	local anyResolved = false
	local isDEMap = (mapTbl == SE.unresolvedDE)
	local cItem = safeTable(_G.C_Item)
	local extra = {
		itemKey = nil,
		itemLink = nil,
		quality = nil,
		isCommodity = nil,
		statsBucket = statsBucket,
		_hintScratch = {},
		_instantFn = (cItem and cItem.GetItemInfoInstant) or _G.GetItemInfoInstant,
	}
	for i = 1, #keysToCheck do
		local ck = keysToCheck[i]
		local pending = mapTbl[ck]
		if pending then
			extra.econ = pending.economy
			extra.itemKey = pending.itemKey
			extra.itemLink = pending.itemLink
			extra.quality = pending.quality
			extra.isCommodity = pending.isCommodity
			local deal, stillUncached = evalFn(id, pending.minPrice, pending.totalQuantity, pending.source, extra)
			if not stillUncached then
				mapTbl[ck] = nil
				if isDEMap then
					if unresolvedDECount > 0 then
						unresolvedDECount = unresolvedDECount - 1
					end
				elseif cacheTrack.unresVendorCount > 0 then
					cacheTrack.unresVendorCount = cacheTrack.unresVendorCount - 1
				end
				if bucket then bucket[ck] = nil end
				anyResolved = true
			end
			if deal then
				upsertFn(deal)
				anyAdded = true
			end
		elseif bucket then
			bucket[ck] = nil
		end
	end
	if bucket and next(bucket) == nil then
		byID[id] = nil
	end
	return anyAdded, anyResolved
end

local SNIPER_AH_UI_ERROR_GLOBALS = {
	"ERR_AUCTION_HIGHER_BID",
	"ERR_AUCTION_REMOVED",
	"ERR_ITEM_NOT_FOUND",
	"ERR_NOT_ENOUGH_MONEY",
	"ERR_AUCTION_BID_OWN",
	"ERR_AUCTION_DATABASE_ERROR",
	"ERR_AUCTION_HOUSE_BUSY",
	"ERR_AUCTION_HOUSE_UNAVAILABLE",
	"ERR_AUCTION_MIN_BID",
}

local SNIPER_TRANSIENT_UI_ERROR_GLOBALS = {
	"ERR_NOT_ENOUGH_MONEY",
	"ERR_AUCTION_HOUSE_BUSY",
	"ERR_AUCTION_HOUSE_UNAVAILABLE",
	"ERR_AUCTION_DATABASE_ERROR",
}

local function isSniperAHUIError(msg)
	if type(msg) ~= "string" or msg == "" then return false end
	for i = 1, #SNIPER_AH_UI_ERROR_GLOBALS do
		local val = _G[SNIPER_AH_UI_ERROR_GLOBALS[i]]
		if safeString(val) and val ~= "" and msg == val then
			return true
		end
	end
	local lower = msg:lower()
	return lower:find("auction", 1, true) ~= nil
		or lower:find("no longer available", 1, true) ~= nil
		or lower:find("higher bid", 1, true) ~= nil
		or lower:find("item not found", 1, true) ~= nil
		or lower:find("not enough money", 1, true) ~= nil
		or lower:find("enough money", 1, true) ~= nil
		or lower:find("already been sold", 1, true) ~= nil
		or lower:find("cannot bid", 1, true) ~= nil
end

local function isTransientSniperAHUIError(msg)
	if type(msg) ~= "string" or msg == "" then return false end
	for i = 1, #SNIPER_TRANSIENT_UI_ERROR_GLOBALS do
		local val = _G[SNIPER_TRANSIENT_UI_ERROR_GLOBALS[i]]
		if safeString(val) and val ~= "" and msg == val then
			return true
		end
	end
	local lower = msg:lower()
	return lower:find("not enough money", 1, true) ~= nil
		or lower:find("enough money", 1, true) ~= nil
		or lower:find("busy", 1, true) ~= nil
		or lower:find("unavailable", 1, true) ~= nil
		or lower:find("database", 1, true) ~= nil
end

local function handleSniperUIError(arg1, arg2)
	local p = SE.purchase
	if not p then return end
	local msg = safeString(arg2) or safeString(arg1) or ""
	if not isSniperAHUIError(msg) then
		return
	end
	if p.kind == "commodity" then
		abortPurchase(msg, true)
		return
	end
	if p.kind ~= "item" or p.state ~= "buying" then
		return
	end

	-- 0ms recovery: immediately release SE.purchase and AHChannel
	SE.purchase = nil
	releaseSniperChannel()
	if syncSniperEvents then syncSniperEvents() end

	local deal = p.deal
	if isTransientSniperAHUIError(msg) then
		if deal then
			if deal.verifiedAt then
				deal.verifiedAt = nowMono()
			end
			if deal.status ~= "bought" then
				if deal.mode == "vendor" or deal.mode == "de" then
					deal.status = (deal.verifiedAt and "ready_to_buy") or "unverified"
				else
					deal.status = "ready"
				end
			end
			deal.lastError = msg
		end
		setStatusText(msg)
		if p.mode == "de" then
			notify("de_status", { scope = "de", message = msg, error = msg, variant = "warning" })
		elseif p.mode == "vendor" then
			notify("vendor_status", { scope = "vendor", message = msg, error = msg, variant = "warning" })
		end
		notify("purchase_cancelled", { purchase = p, reason = msg, scope = p.mode, error = true })
		resumeFallbackGapDrill()
		return
	end

	-- Sniped / removed / higher bid / item not found: pop dead lot from buyQueue immediately
	if deal and ((safeTable(deal.buyQueue) and #deal.buyQueue > 0) or (safeTable(deal._rawBuyQueue) and #deal._rawBuyQueue > 0))
		and (p.mode == "de" or p.mode == "gap" or p.mode == "vendor") then
		popAuctionFromQueue(deal.buyQueue, p.auctionID)
		if p.mode == "de" then
			popAuctionFromQueue(deal._rawBuyQueue, p.auctionID)
			local settings = SE.GetSettings()
			local left = recalcDEDealMoatFromQueue(
				deal,
				settings.deUseArcaneSalvager == true,
				settings.deMinProfitCopper or 0,
				settings.deApplyAHCut ~= false
			)
			if left > 0 then
				deal.status = "ready_to_buy"
				deal.verifiedAt = nowMono()
				deal.lastError = msg
				local first = deal.buyQueue[1]
				if first then
					deal.auctionID = first.auctionID
					deal.buyoutAmount = first.buyoutAmount
					deal.nextBuyQty = first.quantity
				end
				if #SE.deDeals > 1 then
					sortDEDeals()
				end
				local statusMsg = string.format("Lot sniped - %d profitable listing(s) left. Click Buy!", left)
				setStatusText(statusMsg)
				notify("de_status", { scope = "de", message = statusMsg, variant = "warning" })
				notify("de_deals", SE.deDeals)
				notify("purchase_cancelled", { purchase = p, reason = statusMsg, scope = "de", snipedAdvance = true })
				resumeFallbackGapDrill()
				return
			end
		elseif p.mode == "vendor" then
			local left = recalcVendorItemQueue(deal)
			if left > 0 then
				deal.status = "ready_to_buy"
				deal.verifiedAt = nowMono()
				deal.lastError = msg
				local statusMsg = string.format("Lot sniped - %d vendor-profitable listing(s) left. Click Buy!", left)
				setStatusText(statusMsg)
				notify("vendor_status", { scope = "vendor", message = statusMsg, variant = "warning" })
				notify("vendor_deals", SE.vendorDeals)
				notify("purchase_cancelled", { purchase = p, reason = statusMsg, scope = "vendor", snipedAdvance = true })
				resumeFallbackGapDrill()
				return
			end
		else
			local left = recalcItemGapDealRemaining(deal)
			if left > 0 and (safeNumber(deal.netProfit) or 0) > 0 then
				local head = deal.buyQueue and safeTable(deal.buyQueue[1])
				local relist = safeNumber(deal.relistPrice) or 0
				local headOk = true
				if head and relist > 0 then
					local hQty = math.max(1, math.floor(safeNumber(head.lotQty) or safeNumber(head.quantity) or 1))
					local hBuy = math.floor(safeNumber(head.buyoutAmount) or 0)
					local cut = safeNumber(deal.ahCutRate) or SE.GetDynamicAuctionCut()
					local hGross = relist * hQty
					if (hGross - math.floor(hGross * cut + 0.5) - hBuy) <= 0 then
						headOk = false
					end
				end
				if headOk then
					deal.status = "ready"
					deal.lastError = msg
					local statusMsg = string.format("Lot sniped - %d cheap listing(s) left. Click Buy!", left)
					setStatusText(statusMsg)
					notify("gap_deals", SE.gapDeals)
					notify("purchase_cancelled", { purchase = p, reason = statusMsg, scope = "gap", snipedAdvance = true })
					resumeFallbackGapDrill()
					return
				end
			end
		end
	end

	-- 0 lots remaining (or single-lot deal without buyQueue)
	local emptyMsg = "Listing sniped - no profitable lots remaining."
	if deal then
		deal.buyQueue = nil
		deal._rawBuyQueue = nil
		deal.listingCount = 0
		deal.remainingListings = 0
		deal.verifiedAt = nil
		deal.status = "unavailable"
		deal.lastError = msg
		if p.mode == "gap" then
			deal.needsLiveScan = true
		end
	end
	setStatusText(emptyMsg)
	if p.mode == "de" then
		notify("de_status", { scope = "de", message = emptyMsg, error = emptyMsg, variant = "warning" })
		notify("de_deals", SE.deDeals)
	elseif p.mode == "vendor" then
		notify("vendor_status", { scope = "vendor", message = emptyMsg, error = emptyMsg, variant = "warning" })
		notify("vendor_deals", SE.vendorDeals)
	else
		notify("gap_deals", SE.gapDeals)
	end
	notify("purchase_cancelled", { purchase = p, reason = emptyMsg, scope = p.mode, error = true })
	resumeFallbackGapDrill()
end

local function flushItemInfoBatch()
	cacheTrack.itemInfoFlushScheduled = false
	local vDeals = cacheTrack.itemInfoVendorDealsDirty
	local vStatus = cacheTrack.itemInfoVendorStatusDirty
	local dDeals = cacheTrack.itemInfoDEDealsDirty
	local dStatus = cacheTrack.itemInfoDEStatusDirty
	cacheTrack.itemInfoVendorDealsDirty = false
	cacheTrack.itemInfoVendorStatusDirty = false
	cacheTrack.itemInfoDEDealsDirty = false
	cacheTrack.itemInfoDEStatusDirty = false
	if vDeals then
		sortVendorDeals()
		notify("vendor_deals", SE.vendorDeals)
	elseif vStatus then
		notify("vendor_status", { scope = "vendor" })
	end
	if dDeals then
		sortDEDeals()
		notify("de_deals", SE.deDeals)
	elseif dStatus then
		notify("de_status", { scope = "de" })
	end
end

local function handleItemInfoReceived(itemID, success)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return end
	id = math.floor(id)
	if safeBool(success) == false then return end

	local vAdded, vResolved = resolveUnresolvedForItem(id, SE.unresolvedVendor, unresolvedVendorByID, evaluateVendorCandidate, upsertVendorDeal)
	if vAdded then
		cacheTrack.itemInfoVendorDealsDirty = true
	elseif vResolved then
		cacheTrack.itemInfoVendorStatusDirty = true
	end
	local deAdded, deResolved = resolveUnresolvedForItem(id, SE.unresolvedDE, unresolvedDEByID, evaluateDECandidate, upsertDEDeal, SE.deScanStats)
	if deAdded or deResolved then
		SE.deScanStats.uncachedPending = countPendingDE()
		SE.deScanStats.profitable = #SE.deDeals
		SE.deScanStats.lastAt = nowMono()
	end
	if deAdded then
		cacheTrack.itemInfoDEDealsDirty = true
	elseif deResolved then
		cacheTrack.itemInfoDEStatusDirty = true
	end
	if (vResolved or deResolved) and cacheTrack.itemInfoRegistered and syncSniperEvents then
		syncSniperEvents()
	end
	if (vAdded or vResolved or deAdded or deResolved) and not cacheTrack.itemInfoFlushScheduled then
		local t = safeTable(_G.C_Timer)
		if t and type(t.After) == "function" then
			cacheTrack.itemInfoFlushScheduled = true
			afterDelay(0.1, flushItemInfoBatch)
		else
			flushItemInfoBatch()
		end
	end
end

function SE.OnEvent(event, arg1, arg2)
	if event == "AUCTION_HOUSE_SHOW" then
		SE.atAH = true
		neutralCache = nil
		SE.IsNeutralAH(true)
		if syncSniperEvents then syncSniperEvents() end
		notify("ah_show", { isNeutral = SE.IsNeutralAH(), ahCutRate = SE.GetDynamicAuctionCut() })
	elseif event == "AUCTION_HOUSE_CLOSED" then
		SE.atAH = false
		neutralCache = nil
		notReadySince = nil
		SE.drillCache = {}
		cacheTrack.drillCount = 0
		SE.unresolvedVendor = {}
		unresolvedVendorByID = {}
		cacheTrack.unresVendorCount = 0
		SE.unresolvedDE = {}
		unresolvedDEByID = {}
		unresolvedDECount = 0
		SE.deScanStats.uncachedPending = 0
		cacheTrack.itemInfoVendorDealsDirty = false
		cacheTrack.itemInfoVendorStatusDirty = false
		cacheTrack.itemInfoDEDealsDirty = false
		cacheTrack.itemInfoDEStatusDirty = false
		SE.PruneBrowseCache(nil, nowMono() - 1800)
		if SE.scan.active then
			SE.StopGapScan("Auction House closed.")
		end
		if SE.pendingCheck then
			local pc = SE.pendingCheck
			if pc.deal then
				pc.deal.status = (pc.mode == "gap") and "ready" or "unverified"
			end
			SE.pendingCheck = nil
			cancelPendingCheckMS(pc)
		end
		if SE.purchase then
			abortPurchase("Auction House closed.", false)
		end
		releaseSniperChannel()
		if syncSniperEvents then syncSniperEvents() end
		notify("ah_closed")
	elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
		if SE.scan.active and SE.scan.awaitingBrowse then
			SE.StopGapScan("Browse scan interrupted.")
		end
		if SE.pendingCheck and not SE.pendingCheck.usingMarketScan then
			local pc = SE.pendingCheck
			SE.pendingCheck = nil
			releaseSniperChannelIfIdle()
			local d = pc.deal
			if d then
				if pc.mode == "gap" then
					d.status = "ready"
				else
					if d.verifiedAt and (nowMono() - d.verifiedAt) > SE.LIVE_CHECK_TTL then
						d.verifiedAt = nil
					end
					d.status = (d.verifiedAt and "ready_to_buy") or "unverified"
				end
			end
			local failMsg = (event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
				and "Auction House throttled - click Check again."
				or "Live AH search failed - click Check again."
			setStatusText(failMsg)
			local failEv = (pc.mode == "de" and "de_check_failed")
				or (pc.mode == "gap" and "gap_check_failed")
				or "vendor_check_failed"
			notify(failEv, d)
			if pc.mode == "gap" then
				notify("gap_deals", SE.gapDeals)
			end
		end
		if SE.scan.active and not SE.scan.usingMarketScan and SE.scan.phase == "drill" and SE.scan.awaitingItemID ~= nil then
			SE.scan.awaitingItemID = nil
			SE.scan.awaitingKeySig = nil
			SE.scan.awaitingItemKey = nil
			SE.scan.awaitingPages = 0
			if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" and SE.scan.index > 0 then
				SE.scan.index = SE.scan.index - 1
			else
				SE.scan.scanned = SE.scan.scanned + 1
			end
			local seq = scanSeq
			afterDelay(0.35, function()
				if SE.scan.active and not SE.scan.usingMarketScan and SE.scan.phase == "drill" and scanSeq == seq then
					stepGapScan()
				end
			end)
		end
		if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" and SE.purchase then
			local p = SE.purchase
			local now = nowMono()
			if p.state == "quoting" then
				if p.deal and p.deal.verifiedAt then
					p.deal.verifiedAt = now
				end
				abortPurchase("Auction House throttled - click Buy again.", p.kind == "commodity")
			elseif p.state == "confirming" or p.state == "buying" then
				local dispatchedAt = (p.state == "confirming" and p.confirmStartedAt) or p.startedAt or 0
				local elapsed = now - dispatchedAt
				if elapsed >= 0 and elapsed <= 0.75 then
					if p.deal and p.deal.verifiedAt then
						p.deal.verifiedAt = now
					end
					abortPurchase("Auction House throttled - click Buy again.", false)
				end
			end
		end
	elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY"
		or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED" then
		notReadySince = nil
		if SE.scan.active and not SE.scan.usingMarketScan
			and SE.scan.phase == "drill" and not SE.scan.awaitingItemID then
			stepGapScan()
		end
	elseif event == "UI_ERROR_MESSAGE" then
		handleSniperUIError(arg1, arg2)
	elseif event == "COMMODITY_PRICE_UPDATED" then
		handleCommodityPriceUpdated(arg1, arg2)
	elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
		if SE.purchase and SE.purchase.kind == "commodity" then
			abortPurchase("Commodity price unavailable.", true)
		end
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
		handleCommodityPurchaseSucceeded()
	elseif event == "COMMODITY_PURCHASE_FAILED" then
		if SE.purchase and SE.purchase.kind == "commodity" then
			abortPurchase("Commodity purchase failed.", true)
		end
	elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
		handleItemPurchaseCompleted(arg1)
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		handleVendorItemResults(arg1)
		handleGapScanItemResults(arg1)
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
		local id = safeNumber(arg1)
		if id and id > 0 then
			if SE.pendingCheck and not SE.pendingCheck.usingMarketScan
				and (SE.pendingCheck.kind == "commodity" or SE.pendingCheck.kind == nil)
				and SE.pendingCheck.itemID == id then
				handleVendorCommodityResults(id)
			elseif SE.scan.active and not SE.scan.usingMarketScan and SE.scan.awaitingItemID == id then
				handleGapScanCommodityResults(id)
			end
		end
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		handleItemInfoReceived(arg1, arg2)
	end
end

local ALWAYS_EVENTS = {
	"AUCTION_HOUSE_SHOW",
	"AUCTION_HOUSE_CLOSED",
}

local AH_ACTIVE_EVENTS = {
	"COMMODITY_PRICE_UPDATED",
	"COMMODITY_PRICE_UNAVAILABLE",
	"COMMODITY_PURCHASE_SUCCEEDED",
	"COMMODITY_PURCHASE_FAILED",
	"AUCTION_HOUSE_PURCHASE_COMPLETED",
	"AUCTION_HOUSE_BROWSE_FAILURE",
	"AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
	"AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
	"AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED",
	"COMMODITY_SEARCH_RESULTS_UPDATED",
	"COMMODITY_SEARCH_RESULTS_RECEIVED",
	"ITEM_SEARCH_RESULTS_UPDATED",
	"UI_ERROR_MESSAGE",
}

syncSniperEvents = function()
	if not eventFrame then return end
	local needAH = (SE.atAH == true) or (SE.scan.active == true) or (SE.pendingCheck ~= nil) or (SE.purchase ~= nil)
	if needAH and not cacheTrack.ahEventsRegistered then
		cacheTrack.ahEventsRegistered = true
		if type(eventFrame.RegisterEvent) == "function" then
			for i = 1, #AH_ACTIVE_EVENTS do
				pcall(eventFrame.RegisterEvent, eventFrame, AH_ACTIVE_EVENTS[i])
			end
		end
	elseif (not needAH) and cacheTrack.ahEventsRegistered then
		cacheTrack.ahEventsRegistered = false
		if type(eventFrame.UnregisterEvent) == "function" then
			for i = 1, #AH_ACTIVE_EVENTS do
				pcall(eventFrame.UnregisterEvent, eventFrame, AH_ACTIVE_EVENTS[i])
			end
		end
	end

	local needItemInfo = (next(SE.unresolvedVendor) ~= nil) or (next(SE.unresolvedDE) ~= nil)
	if needItemInfo and not cacheTrack.itemInfoRegistered then
		cacheTrack.itemInfoRegistered = true
		if type(eventFrame.RegisterEvent) == "function" then
			pcall(eventFrame.RegisterEvent, eventFrame, "GET_ITEM_INFO_RECEIVED")
		end
	elseif (not needItemInfo) and cacheTrack.itemInfoRegistered then
		cacheTrack.itemInfoRegistered = false
		if type(eventFrame.UnregisterEvent) == "function" then
			pcall(eventFrame.UnregisterEvent, eventFrame, "GET_ITEM_INFO_RECEIVED")
		end
	end
end

-- Dedicated frame so MarketScan.HandleEvent can never swallow Sniper events.
-- Zero OnUpdate scripts attached! AH/error/item-load events register dynamically only while active.
function SE.InitEventFrame()
	if eventFrame then return eventFrame end
	if type(_G.CreateFrame) ~= "function" then return nil end
	local ok, f = pcall(_G.CreateFrame, "Frame")
	if not ok or not f then return nil end
	if type(f.RegisterEvent) == "function" then
		for i = 1, #ALWAYS_EVENTS do
			pcall(f.RegisterEvent, f, ALWAYS_EVENTS[i])
		end
	end
	if type(f.SetScript) == "function" then
		f:SetScript("OnEvent", function(_, event, arg1, arg2)
			SE.OnEvent(event, arg1, arg2)
		end)
	end
	eventFrame = f
	SE.eventFrame = f
	cacheTrack.ahEventsRegistered = false
	cacheTrack.itemInfoRegistered = false
	syncSniperEvents()
	return f
end

SE.InitEventFrame()

return SE
