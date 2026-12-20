-- MerchantMaster: Unified Local Snapshot & Live AH Pricing,
-- Crafting & Gathering Profitability, Unlock Logic & Reputation Progression Engine

local _, ns = ...
local function readable(v)
	return not (issecretvalue and issecretvalue(v))
		and not (type(v) == "table" and issecrettable and issecrettable(v))
end
local function demandNumber(v)
	if readable(v) and type(v) == "number" and v == v and v >= 0 and v < math.huge then return v end
end
local function validItemID(v)
	if not readable(v) then return nil end
	local n = (type(v) == "number") and v or (type(v) == "string" and tonumber(v) or nil)
	if n and n == n and n > 0 and n < math.huge and n == math.floor(n) then return n end
end
local function finiteNumber(v, signed)
	if readable(v) and type(v) == "number" and v == v and v < math.huge and v > -math.huge and (signed or v >= 0) then
		return v
	end
end

-- WoW Forever (16001) Regional Unique Names helper: returns (fullName, firstName).
-- Captures UnitName("player")'s 2nd surname return value when RegionalUniqueNamesEnabled() is active.
function ns.GetPlayerFullName()
	local first, second
	if _G.UnitName then
		first, second = _G.UnitName("player")
	end
	if not readable(first) or type(first) ~= "string" or first == "" then
		first = "Player"
	end
	local player = first
	local firstName = first
	if _G.RegionalUniqueNamesEnabled and _G.RegionalUniqueNamesEnabled()
		and readable(second) and type(second) == "string" and second ~= "" then
		local sep = (_G.Constants and _G.Constants.CharacterNameSeparatorConsts
			and _G.Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR) or " "
		player = first .. sep .. second
	end
	local splitFirst = player:match("^([^%s]+)%s+")
	if type(splitFirst) == "string" and splitFirst ~= "" then
		firstName = splitFirst
	end
	return player, firstName
end

-- Accounting prices are copper; SaleRate is 0..100 and NumExpires is a count.
-- Resolve the merged module at call time because Pricing loads before Analytics.
ns.Pricing = ns.Pricing or {}
function ns.Pricing.GetAccountingPrice(sourceKey, itemID, filters)
	if (_G.issecretvalue and (_G.issecretvalue(sourceKey) or _G.issecretvalue(itemID))) then return nil end
	if type(sourceKey) ~= "string" or (type(itemID) ~= "number" and type(itemID) ~= "string") then return nil end
	local analytics = ns.Analytics
	if not analytics then return nil end
	local model = analytics.Model
	if model and type(model.GetPriceSource) == "function" then return model.GetPriceSource(sourceKey, itemID, filters) end
end
do
	for _, key in ipairs({ "AvgBuy", "SmartAvgBuy", "CurBasis", "AvgSell", "MinBuy", "MaxBuy", "MinSell", "MaxSell", "SaleRate", "NumExpires" }) do
		local source = key
		ns.Pricing[source] = function(itemID, filters) return ns.Pricing.GetAccountingPrice(source, itemID, filters) end
	end
end

local RECENT_LIVE_AH_SECONDS = 1800 -- 30 minutes: labels recent Live AH scans as "Live AH" vs older "Saved AH Scan"
local SNAPSHOT_FRESH_SECONDS = 5400 -- 90 minutes: local snapshot freshness threshold
local QUESTION_ICON = 134400
local CRATE_ICON = 236994

local COIN_GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11:1:0|t"
local COIN_SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11:1:0|t"
local COIN_COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:11:11:1:0|t"

ns.COIN_GOLD = COIN_GOLD
ns.COIN_SILVER = COIN_SILVER
ns.COIN_COPPER = COIN_COPPER
ns.QUESTION_ICON = QUESTION_ICON
ns.CRATE_ICON = CRATE_ICON
ns.ADDON_ICON = "Interface\\AddOns\\MerchantMaster\\Textures\\MerchantMasterLogo"
ns.ADDON_ICON_SMALL = "Interface\\AddOns\\MerchantMaster\\Textures\\MerchantMasterLogo64"

ns.PRICE_SOURCES = {
	{ key = "auto",        label = "Auto (Best)",    short = "Auto" },
	{ key = "snapshot",    label = "Local Snapshot", short = "Snapshot" },
	{ key = "live_ah",     label = "Live AH",        short = "Saved AH" },
	{ key = "tsm",         label = "TSM (Light)",    short = "TSM" },
}

local LEGACY_PRICE_SOURCES = {
	tsm_min = true,
	tsm_market = true,
	auctionator = true,
	auctioneer = true,
}

function ns.GetDB()
	local db = _G.MerchantMasterDB
	return (readable(db) and type(db) == "table") and db or nil
end

function ns.IsLocalSnapshotSuppressed()
	local db = ns.GetDB()
	return (type(db) == "table" and (db.backgroundPriceMode == "tsm" or db.backgroundPriceMode == "none")) and true or false
end

function ns.IsTSMOptInEnabled()
	local db = ns.GetDB()
	if type(db) ~= "table" then return false end
	if db.backgroundPriceMode == "tsm" then return true end
	if db.backgroundPriceMode == "local" or db.backgroundPriceMode == "none" then return false end
	return (db.useTSMPrices == true or db.priceSource == "tsm") and true or false
end

function ns.GetBackgroundPriceMode()
	local db = ns.GetDB()
	if type(db) == "table" then
		local m = db.backgroundPriceMode
		if m == "local" or m == "tsm" or m == "none" then
			return m
		end
		if db.useTSMPrices == true or db.priceSource == "tsm" then
			return "tsm"
		end
	end
	if type(ns.HasRawSnapshots) == "function" and ns.HasRawSnapshots() then
		return "local"
	end
	return "none"
end

function ns.SetBackgroundPriceMode(mode)
	if mode ~= "local" and mode ~= "tsm" and mode ~= "none" then
		return false
	end
	local db = ns.GetDB()
	if type(db) ~= "table" then
		_G.MerchantMasterDB = {}
		db = _G.MerchantMasterDB
	end
	db.backgroundPriceMode = mode
	db.useTSMPrices = (mode == "tsm")
	if mode == "tsm" then
		if db.priceSource == nil or db.priceSource == "snapshot" or db.priceSource == "tsm" then
			db.priceSource = "auto"
		end
	elseif mode == "local" then
		if db.priceSource == "tsm" then
			db.priceSource = "auto"
		end
	elseif mode == "none" then
		if db.priceSource == "tsm" or db.priceSource == "snapshot" then
			db.priceSource = "auto"
		end
	end
	if type(ns.InvalidatePriceCache) == "function" then
		ns.InvalidatePriceCache()
	end
	return true
end

function ns.IsTSMAddonLoaded()
	if _G.C_AddOns and type(_G.C_AddOns.IsAddOnLoaded) == "function" then
		local ok, loaded = pcall(_G.C_AddOns.IsAddOnLoaded, "TradeSkillMaster")
		if ok then return loaded == true end
	end
	if type(_G.IsAddOnLoaded) == "function" then
		local ok, loaded = pcall(_G.IsAddOnLoaded, "TradeSkillMaster")
		if ok then return loaded == true end
	end
	return false
end

function ns.IsTSMAvailable()
	if not ns.IsTSMOptInEnabled() then return false end
	local api = rawget(_G, "TSM_API")
	local avail = type(api) == "table" and type(api.GetCustomPriceValue) == "function"
	if avail and not ns._tsmSessionLoadedAt then
		local now = (type(time) == "function" and time()) or 0
		if type(now) == "number" and now > 0 then
			ns._tsmSessionLoadedAt = math.floor(now)
			ns._tsmLastSeenAt = ns._tsmLastSeenAt or ns._tsmSessionLoadedAt
		end
	end
	return avail
end

function ns.GetTSMRealUpdateTime()
	if not ns.IsTSMAvailable() then return nil end
	local now = (type(time) == "function" and time()) or 0
	local api = rawget(_G, "TSM_API")
	if type(api) == "table" then
		for _, fnName in ipairs({ "GetAuctionDBLastUpdate", "GetLastUpdate" }) do
			local fn = api[fnName]
			if type(fn) == "function" then
				local ok, ts = pcall(fn)
				if ok and readable(ts) and type(ts) == "number" and ts == ts and ts > 0 and ts < math.huge then
					ts = math.floor(ts)
					if now <= 0 or ts <= now then
						return ts
					end
				end
			end
		end
	end
	return nil
end

function ns.GetTSMLastUpdateTime()
	if not ns.IsTSMAvailable() then return nil end
	local realTs = ns.GetTSMRealUpdateTime()
	if realTs then
		return realTs
	end
	local now = (type(time) == "function" and time()) or 0
	local fallback = ns._tsmLastSeenAt or ns._tsmSessionLoadedAt
	if type(fallback) == "number" and fallback == fallback and fallback > 0 and fallback < math.huge then
		fallback = math.floor(fallback)
		if now <= 0 or fallback <= now then
			return fallback
		end
	end
	if type(now) == "number" and now > 0 then
		ns._tsmSessionLoadedAt = math.floor(now)
		ns._tsmLastSeenAt = ns._tsmSessionLoadedAt
		return ns._tsmLastSeenAt
	end
	return nil
end
ns.Pricing.GetTSMLastUpdateTime = ns.GetTSMLastUpdateTime

function ns.NormalizePriceSourceKey(key)
	if key == "live" then return "live_ah" end
	if type(key) ~= "string" or LEGACY_PRICE_SOURCES[key] then
		return "auto"
	end
	for _, s in ipairs(ns.PRICE_SOURCES) do
		if s.key == key then return key end
	end
	return "auto"
end

function ns.GetEffectivePriceSource()
	local db = ns.GetDB()
	local raw = (db and db.priceSource) or "auto"
	local key = ns.NormalizePriceSourceKey(raw)
	if db and LEGACY_PRICE_SOURCES[raw] then
		db.priceSource = key
	end
	if key == "snapshot" and not (ns.HasSnapshots and ns.HasSnapshots()) then
		return "auto"
	end
	if key == "tsm" and not ns.IsTSMAvailable() then
		return "auto"
	end
	return key
end
ns.Pricing.GetEffectivePriceSource = ns.GetEffectivePriceSource

function ns.GetAvailablePriceSources()
	local includeSnap = (not ns.IsLocalSnapshotSuppressed()) and (
		(ns.HasSnapshots and ns.HasSnapshots())
		or (ns.HasSnapshotExtension and ns.HasSnapshotExtension())
		or (ns.app and ns.app.snapshotExtension ~= nil)
	)
	local includeTSM = ns.IsTSMOptInEnabled()
	if includeSnap and includeTSM then
		return ns.PRICE_SOURCES
	end
	local out = {}
	for _, s in ipairs(ns.PRICE_SOURCES) do
		if (s.key ~= "snapshot" or includeSnap) and (s.key ~= "tsm" or includeTSM) then
			out[#out + 1] = s
		end
	end
	return out
end

function ns.CurrentSourceInfo()
	local key = ns.GetEffectivePriceSource()
	for i, s in ipairs(ns.PRICE_SOURCES) do
		if s.key == key then return s, i end
	end
	return ns.PRICE_SOURCES[1], 1
end

local requestedItemIDs = {}
local requestedItemCount = 0
local MAX_REQUESTED_ITEM_IDS = 4096
ns.pendingItemLoads = {}
ns.priceCacheEpoch = 1
ns.priceItemRevision = ns.priceItemRevision or 1
ns.recipeStateEpoch = ns.recipeStateEpoch or 1
ns.repStateEpoch = ns.repStateEpoch or 1
ns.liveVendorSellEpoch = ns.liveVendorSellEpoch or 1
ns._evalCache = nil
local evalDepth = 0
local crateTooltipMemo = {}
local tooltipCraftMemo = {}
local cachedBarteringRank = nil
local cachedHonoredDiscount = nil
local priceChangeListeners = {}
local firingPriceListeners = false
local pendingSnapshotNotify = false

function ns.RegisterPriceChangeListener(fn)
	if type(fn) ~= "function" then return false end
	for i = 1, #priceChangeListeners do
		if priceChangeListeners[i] == fn then return false end
	end
	priceChangeListeners[#priceChangeListeners + 1] = fn
	return true
end

local function notifyPriceChange(reason, itemIDs)
	if firingPriceListeners then return end
	firingPriceListeners = true
	for i = 1, #priceChangeListeners do
		local fn = priceChangeListeners[i]
		if type(fn) == "function" then
			pcall(fn, reason, itemIDs)
		end
	end
	firingPriceListeners = false
end

function ns.GetPriceDataRevision()
	return (ns.priceCacheEpoch or 1) * 1000000 + (ns.priceItemRevision or 1)
end

ns.CRATE_BY_ID = ns.CRATE_BY_ID or {}
if ns.CRATES then
	for _, crate in ipairs(ns.CRATES) do
		if crate and crate.itemID then
			ns.CRATE_BY_ID[crate.itemID] = crate
		end
	end
end

ns.SEALED_CRATE_BY_ID = ns.SEALED_CRATE_BY_ID or {}
if ns.DEFAULT_REWARDS then
	for tier, byQuality in pairs(ns.DEFAULT_REWARDS) do
		if type(byQuality) == "table" then
			for quality, rw in pairs(byQuality) do
				if type(rw) == "table" and rw.sealedID then
					ns.SEALED_CRATE_BY_ID[rw.sealedID] = {
						itemID = rw.sealedID,
						sealed = true,
						tier = tier,
						quality = quality,
						tokens = rw.tokens,
						copper = rw.copper,
						questID = rw.questID,
						unconfirmed = rw.unconfirmed,
					}
				end
			end
		end
	end
end

function ns.InvalidateCrateTooltipCache()
	crateTooltipMemo = {}
end

function ns.InvalidateTooltipEconCache(itemIDs)
	if itemIDs == nil then
		if ns.ClearDECache then ns.ClearDECache() end
	else
		local deMats = ns.DE_MAT_INFO
		local clearAllDE = (type(deMats) ~= "table")
		if not clearAllDE then
			if type(itemIDs) == "number" then
				if deMats[itemIDs] then clearAllDE = true end
			elseif type(itemIDs) == "table" then
				for k, v in pairs(itemIDs) do
					local id = (type(v) == "number" and v > 0) and v
						or ((type(k) == "number" and k > 0 and v) and k or nil)
					if id and deMats[id] then
						clearAllDE = true
						break
					end
				end
			end
		end
		if clearAllDE and ns.ClearDECache then
			ns.ClearDECache()
		end
	end
	tooltipCraftMemo = {}
end

function ns.InvalidateVendorDiscountCache()
	cachedBarteringRank = nil
	cachedHonoredDiscount = nil
	tooltipCraftMemo = {}
	crateTooltipMemo = {}
	ns.recipeStateEpoch = (ns.recipeStateEpoch or 1) + 1
	local ec = ns._evalCache
	if ec then
		ec.vendorDiscount = nil
		ec.vendorBuy = {}
		ec.reagentCost = {}
		ec.reagentCostByEcon = {}
		ec.craftOpt = {}
		ec.smartCraft = {}
		ec.candidates = {}
	end
	local uiBank = ns.app and ns.app.uiPriceBank
	if type(uiBank) == "table" and uiBank ~= ec then
		uiBank.vendorDiscount = nil
		uiBank.vendorBuy = {}
		uiBank.reagentCost = {}
		uiBank.reagentCostByEcon = {}
		uiBank.craftOpt = {}
		uiBank.smartCraft = {}
		uiBank.candidates = {}
	end
	ns.InvalidateReputationOverviewCache()
	if type(ns.InvalidateProfitSpreadCache) == "function" then
		ns.InvalidateProfitSpreadCache()
	end
	if ns.MP and ns.MP.InvalidateSolveCache then
		ns.MP.InvalidateSolveCache()
	end
	notifyPriceChange("vendor_discount", nil)
end

local function clearSnapshotOverlayCaches(itemIDs)
	if type(ns.snapshotRaw) ~= "table" then return end
	if itemIDs == nil then
		for _, raw in pairs(ns.snapshotRaw) do
			if type(raw) == "table" then
				raw.heat7x24OverlayCache = nil
				raw.heat24OverlayCache = nil
			end
		end
	else
		for _, raw in pairs(ns.snapshotRaw) do
			if type(raw) == "table" then
				local oCache = raw.heat7x24OverlayCache
				if type(oCache) == "table" then
					for id in pairs(itemIDs) do
						oCache[id] = nil
					end
				end
				local oCache24 = raw.heat24OverlayCache
				if type(oCache24) == "table" then
					for id in pairs(itemIDs) do
						oCache24[id] = nil
					end
				end
			end
		end
	end
end

local allAuctionHousesCache = { epoch = nil, rev = nil, rawRef = nil, entries = {}, count = 0 }
local multiDemandCache = { epoch = -1, byEcon = {}, count = 0, head = nil, tail = nil, cap = 8192 }
local macroItemSegState = { map = {}, prev = {}, next = {}, head = nil, tail = nil, count = 0, cap = 4096 }
local repOverviewMemo = { epochStamp = nil, entries = {}, order = {}, maxEntries = 8, hits = 0, misses = 0, lastLiveRepSig = nil }

local function resetMultiDemandCache(epoch)
	local cleared = multiDemandCache.count or 0
	multiDemandCache.epoch = (epoch ~= nil) and epoch or -1
	multiDemandCache.byEcon = {}
	multiDemandCache.count = 0
	multiDemandCache.head = nil
	multiDemandCache.tail = nil
	return cleared
end

local function unlinkMultiDemandNode(node)
	if not node then return end
	local prev = node._prev
	local nxt = node._next
	if prev then
		prev._next = nxt
	elseif multiDemandCache.head == node then
		multiDemandCache.head = nxt
	end
	if nxt then
		nxt._prev = prev
	elseif multiDemandCache.tail == node then
		multiDemandCache.tail = prev
	end
	node._prev = nil
	node._next = nil
	if node._linked then
		node._linked = nil
		if multiDemandCache.count > 0 then
			multiDemandCache.count = multiDemandCache.count - 1
		end
	end
end

local function touchMultiDemandNode(node)
	if not node or multiDemandCache.head == node then return end
	if node._linked then
		local prev = node._prev
		local nxt = node._next
		if prev then prev._next = nxt end
		if nxt then
			nxt._prev = prev
		elseif multiDemandCache.tail == node then
			multiDemandCache.tail = prev
		end
	else
		node._linked = true
		multiDemandCache.count = (multiDemandCache.count or 0) + 1
	end
	local oldHead = multiDemandCache.head
	node._prev = nil
	node._next = oldHead
	if oldHead then
		oldHead._prev = node
	else
		multiDemandCache.tail = node
	end
	multiDemandCache.head = node
end

local function putMultiDemandNode(econKey, itemID, node)
	local byItem = multiDemandCache.byEcon[econKey]
	if not byItem then
		byItem = {}
		multiDemandCache.byEcon[econKey] = byItem
	end
	local prevNode = byItem[itemID]
	if prevNode then
		unlinkMultiDemandNode(prevNode)
	end
	node._econ = econKey
	node._id = itemID
	byItem[itemID] = node
	touchMultiDemandNode(node)
	local cap = multiDemandCache.cap or 4096
	while (multiDemandCache.count or 0) > cap do
		local victim = multiDemandCache.tail
		if not victim then break end
		unlinkMultiDemandNode(victim)
		local vMap = victim._econ and multiDemandCache.byEcon[victim._econ] or nil
		if vMap and victim._id ~= nil and vMap[victim._id] == victim then
			vMap[victim._id] = nil
		end
	end
end

local function resetMacroItemSegCache()
	local cleared = macroItemSegState.count or 0
	macroItemSegState.map = {}
	macroItemSegState.prev = {}
	macroItemSegState.next = {}
	macroItemSegState.head = nil
	macroItemSegState.tail = nil
	macroItemSegState.count = 0
	return cleared
end

local function touchMacroItemSeg(id)
	if not id or macroItemSegState.head == id then return end
	local prevMap = macroItemSegState.prev
	local nextMap = macroItemSegState.next
	if macroItemSegState.map[id] ~= nil then
		local p = prevMap[id]
		local n = nextMap[id]
		if p ~= nil then nextMap[p] = n end
		if n ~= nil then
			prevMap[n] = p
		elseif macroItemSegState.tail == id then
			macroItemSegState.tail = p
		end
	end
	local oldHead = macroItemSegState.head
	prevMap[id] = nil
	nextMap[id] = oldHead
	if oldHead ~= nil then
		prevMap[oldHead] = id
	else
		macroItemSegState.tail = id
	end
	macroItemSegState.head = id
end

local function putMacroItemSeg(id, seg)
	if not id or not seg then return end
	local existed = (macroItemSegState.map[id] ~= nil)
	macroItemSegState.map[id] = seg
	if not existed then
		macroItemSegState.count = (macroItemSegState.count or 0) + 1
	end
	touchMacroItemSeg(id)
	local cap = macroItemSegState.cap or 4096
	while (macroItemSegState.count or 0) > cap do
		local victim = macroItemSegState.tail
		if victim == nil then break end
		local p = macroItemSegState.prev[victim]
		if p ~= nil then
			macroItemSegState.next[p] = nil
		else
			macroItemSegState.head = nil
		end
		macroItemSegState.tail = p
		macroItemSegState.prev[victim] = nil
		macroItemSegState.next[victim] = nil
		macroItemSegState.map[victim] = nil
		macroItemSegState.count = macroItemSegState.count - 1
	end
end

function ns.InvalidateReputationOverviewCache()
	repOverviewMemo.epochStamp = nil
	repOverviewMemo.entries = {}
	repOverviewMemo.order = {}
end

function ns.InvalidateRecipeStateCache()
	tooltipCraftMemo = {}
	ns.recipeStateEpoch = (ns.recipeStateEpoch or 1) + 1
	ns.InvalidateReputationOverviewCache()
	if type(ns.InvalidateProfitSpreadCache) == "function" then
		ns.InvalidateProfitSpreadCache()
	end
end

function ns.InvalidateReputationCache()
	cachedHonoredDiscount = nil
	repOverviewMemo.liveFactionCache = nil
	ns.repStateEpoch = (ns.repStateEpoch or 1) + 1
	ns.InvalidateReputationOverviewCache()
	if type(ns.InvalidateProfitSpreadCache) == "function" then
		ns.InvalidateProfitSpreadCache()
	end
end

local function clearAllAuctionHousesCache()
	allAuctionHousesCache.epoch = nil
	allAuctionHousesCache.rev = nil
	allAuctionHousesCache.rawRef = nil
	allAuctionHousesCache.entries = {}
	allAuctionHousesCache.count = 0
end

function ns.InvalidatePriceCache(opts)
	ns.priceCacheEpoch = (ns.priceCacheEpoch or 1) + 1
	ns.priceItemRevision = (ns.priceItemRevision or 1) + 1
	ns.recipeStateEpoch = (ns.recipeStateEpoch or 1) + 1
	ns.repStateEpoch = (ns.repStateEpoch or 1) + 1
	ns._evalCache = nil
	resetMultiDemandCache(ns.priceCacheEpoch)
	clearSnapshotOverlayCaches(nil)
	clearAllAuctionHousesCache()
	if type(ns._clearTSMBundleCache) == "function" then
		ns._clearTSMBundleCache()
	end
	if ns.IsTSMAvailable() then
		if not ns._tsmSessionLoadedAt then
			local now = (type(time) == "function" and time()) or 0
			ns._tsmSessionLoadedAt = (type(now) == "number" and now > 0) and math.floor(now) or nil
		end
		ns._tsmLastSeenAt = ns._tsmLastSeenAt or ns._tsmSessionLoadedAt
	else
		ns._tsmSessionLoadedAt = nil
		ns._tsmLastSeenAt = nil
	end
	ns.InvalidateCrateTooltipCache()
	ns.InvalidateTooltipEconCache(nil)
	ns.InvalidateReputationOverviewCache()
	if type(ns.InvalidateProfitSpreadCache) == "function" then
		ns.InvalidateProfitSpreadCache()
	end
	if ns.MP and ns.MP.InvalidateSolveCache then ns.MP.InvalidateSolveCache() end
	local suppressNotify = type(opts) == "table" and opts.suppressNotify == true
	if not suppressNotify then
		notifyPriceChange((type(opts) == "table" and opts.reason) or "all", nil)
	end
end

-- Surgical invalidation when sub-craft routing or live recipe reagents change:
-- preserves raw AH/Snapshot/vendor price caches while clearing derived craft-route memos.
function ns.InvalidateCraftDecisionCache(bank)
	ns.recipeStateEpoch = (ns.recipeStateEpoch or 1) + 1
	if type(bank) == "table" then
		bank.craftOpt = {}
		bank.smartCraft = {}
		bank.candidates = {}
	end
	local ec = ns._evalCache
	if ec then
		ec.craftOpt = (type(bank) == "table" and bank.craftOpt) or {}
		ec.smartCraft = (type(bank) == "table" and bank.smartCraft) or {}
		ec.candidates = (type(bank) == "table" and bank.candidates) or {}
	end
	local uiBank = ns.app and ns.app.uiPriceBank
	if type(uiBank) == "table" and uiBank ~= bank and uiBank ~= ec then
		uiBank.craftOpt = {}
		uiBank.smartCraft = {}
		uiBank.candidates = {}
	end
	ns.InvalidateCrateTooltipCache()
	tooltipCraftMemo = {}
	ns.InvalidateReputationOverviewCache()
	if type(ns.InvalidateProfitSpreadCache) == "function" then
		ns.InvalidateProfitSpreadCache()
	end
	if ns.MP and ns.MP.InvalidateSolveCache then ns.MP.InvalidateSolveCache() end
end

-- Surgical per-item price invalidation: clears ONLY affected item slots in active eval/UI price
-- caches plus derived craft-route/tooltip/solve memos WITHOUT bumping ns.priceCacheEpoch.
function ns.InvalidateItemPrices(itemIDs)
	local ids = {}
	if type(itemIDs) == "number" then
		if itemIDs > 0 then ids[itemIDs] = true end
	elseif type(itemIDs) == "table" then
		for k, v in pairs(itemIDs) do
			if type(v) == "number" and v > 0 then
				ids[v] = true
			elseif type(k) == "number" and k > 0 and v then
				ids[k] = true
			end
		end
	end
	if not next(ids) then return false end
	ns.priceItemRevision = (ns.priceItemRevision or 1) + 1
	clearSnapshotOverlayCaches(ids)
	clearAllAuctionHousesCache()
	local ec = ns._evalCache
	local uiBank = ns.app and ns.app.uiPriceBank
	for id in pairs(ids) do
		if ec then
			ns.InvalidateEvalItem(ec, id)
		end
		if uiBank and uiBank ~= ec then
			ns.InvalidateEvalItem(uiBank, id)
		elseif not ec then
			ns.InvalidateEvalItem(nil, id)
		end
	end
	if uiBank and ec and ec.mktPrice ~= uiBank.mktPrice then
		uiBank.craftOpt = {}
		uiBank.smartCraft = {}
		uiBank.candidates = {}
		ns.InvalidateCraftDecisionCache()
	else
		ns.InvalidateCraftDecisionCache(uiBank)
	end
	ns.InvalidateTooltipEconCache(ids)
	notifyPriceChange("item_prices", ids)
	return true
end

function ns.GetEffectivePriceVersion()
	return ns.priceCacheEpoch
end

local evalOptStack = {}

function ns.PushEvalOpts(opts)
	if readable(opts) and type(opts) == "table" and (opts.craftableAllChars ~= nil or opts.knownRecipesOnly ~= nil or opts.unlockFilter ~= nil or opts.currentCharOnly ~= nil) then
		evalOptStack[#evalOptStack + 1] = opts
		return #evalOptStack
	end
	return nil
end

function ns.PopEvalOpts(token)
	if token then
		for i = #evalOptStack, token, -1 do
			evalOptStack[i] = nil
		end
	end
end

function ns.IsAllCharsCraftableActive(opts)
	if readable(opts) and type(opts) == "table" then
		if opts.currentCharOnly == true then return false end
		if opts.craftableAllChars ~= nil then
			return opts.craftableAllChars == true
		end
	end
	local top = evalOptStack[#evalOptStack]
	if readable(top) and type(top) == "table" then
		if top.currentCharOnly == true then return false end
		if top.craftableAllChars ~= nil then
			return top.craftableAllChars == true
		end
	end
	local db = ns.GetDB()
	if not db or db.craftableAllChars ~= true then return false end
	-- Falls back to Craftable Now DB state unless opts sets craftableAllChars or currentCharOnly.
	local knownOnly = (type(opts) == "table" and (opts.knownRecipesOnly == true or opts.unlockFilter == "known"))
		or (top and (top.knownRecipesOnly == true or top.unlockFilter == "known"))
		or (db.knownRecipesOnly == true) or (db.unlockFilter == "known")
	return knownOnly == true
end

function ns.BeginEval(bank)
	evalDepth = evalDepth + 1
	if evalDepth == 1 or not ns._evalCache or ns._evalCache.epoch ~= ns.priceCacheEpoch then
		if bank then
			if not bank.canonicalPrice then bank.canonicalPrice = {} end
			if not bank.canonicalByEcon then bank.canonicalByEcon = {} end
			if not bank.wealthAnchor then bank.wealthAnchor = {} end
			if not bank.wealthAnchorByEcon then bank.wealthAnchorByEcon = {} end
			if not bank.mktPriceByEcon then bank.mktPriceByEcon = {} end
			if not bank.reagentCostByEcon then bank.reagentCostByEcon = {} end
			if not bank.lastKnownAHByEcon then bank.lastKnownAHByEcon = {} end
			if not bank.numListedByEcon then bank.numListedByEcon = {} end
			if not bank.dailySoldByEcon then bank.dailySoldByEcon = {} end
			if not bank.conservativeAnchor then bank.conservativeAnchor = {} end
			if not bank.conservativeAnchorByEcon then bank.conservativeAnchorByEcon = {} end
			if not bank.realmDailySold then bank.realmDailySold = {} end
			if not bank.realmDailySoldByEcon then bank.realmDailySoldByEcon = {} end
			if not bank.maxStack then bank.maxStack = {} end
		end
		ns._evalCache = {
			epoch = ns.priceCacheEpoch,
			canonicalPrice = (bank and bank.canonicalPrice) or {},
			canonicalByEcon = (bank and bank.canonicalByEcon) or {},
			wealthAnchor = (bank and bank.wealthAnchor) or {},
			wealthAnchorByEcon = (bank and bank.wealthAnchorByEcon) or {},
			mktPrice = (bank and bank.mktPrice) or {},
			mktPriceByEcon = (bank and bank.mktPriceByEcon) or {},
			reagentCost = (bank and bank.reagentCost) or {},
			reagentCostByEcon = (bank and bank.reagentCostByEcon) or {},
			numListed = (bank and bank.numListed) or {},
			numListedByEcon = (bank and bank.numListedByEcon) or {},
			dailySold = (bank and bank.dailySold) or {},
			dailySoldByEcon = (bank and bank.dailySoldByEcon) or {},
			vendorSell = (bank and bank.vendorSell) or {},
			lastKnownAH = (bank and bank.lastKnownAH) or {},
			lastKnownAHByEcon = (bank and bank.lastKnownAHByEcon) or {},
			conservativeAnchor = (bank and bank.conservativeAnchor) or {},
			conservativeAnchorByEcon = (bank and bank.conservativeAnchorByEcon) or {},
			realmDailySold = (bank and bank.realmDailySold) or {},
			realmDailySoldByEcon = (bank and bank.realmDailySoldByEcon) or {},
			maxStack = (bank and bank.maxStack) or {},
			craftOpt = (bank and bank.craftOpt) or {},
			smartCraft = (bank and bank.smartCraft) or {},
			candidates = (bank and bank.candidates) or {},
			itemNames = (bank and bank.itemNames) or {},
			itemIcons = (bank and bank.itemIcons) or {},
			activeEcon = nil,
			econInfo = nil,
			sellable = {},
			liveProfMap = nil,
			profMapByMode = {},
			charProfs = {},
			repState = nil,
			favorBalance = nil,
			knownRecByMode = { self = {}, all = {} },
			knownInfoByMode = { self = {}, all = {} },
			knownSpell = {},
			writCdByMode = { self = {}, all = {} },
			econChars = {},
			vendorDiscount = nil,
			vendorCharKey = nil,
			vendorBuy = {},
		}
	end
	return ns._evalCache
end

function ns.EndEval()
	if evalDepth > 0 then
		evalDepth = evalDepth - 1
	end
	if evalDepth <= 0 then
		evalDepth = 0
		ns._evalCache = nil
		evalOptStack = {}
	end
end

function ns.ResetEval()
	evalDepth = 0
	ns._evalCache = nil
	evalOptStack = {}
end

function ns.RequestItemDataLoad(itemID)
	if not validItemID(itemID) then return false end
	if not requestedItemIDs[itemID] and C_Item and C_Item.RequestLoadItemDataByID then
		-- H-CORE-29: bound the never-resolving ID set (re-requests are idempotent)
		requestedItemCount = requestedItemCount + 1
		if requestedItemCount > MAX_REQUESTED_ITEM_IDS then
			requestedItemIDs = {}
			for k in pairs(ns.pendingItemLoads) do ns.pendingItemLoads[k] = nil end
			requestedItemCount = 1
		end
		requestedItemIDs[itemID] = true
		ns.pendingItemLoads[itemID] = true
		pcall(C_Item.RequestLoadItemDataByID, itemID)
		return true
	end
	return false
end

function ns.ItemName(itemID, fallback)
	if not readable(fallback) then fallback = nil end
	if not validItemID(itemID) then
		return fallback or "Unknown"
	end
	local ec = ns._evalCache
	if ec and ec.itemNames[itemID] then
		return ec.itemNames[itemID]
	end
	local name
	if C_Item and C_Item.GetItemInfo then
		name = C_Item.GetItemInfo(itemID)
	elseif GetItemInfo then
		name = GetItemInfo(itemID)
	end
	if readable(name) and type(name) == "string" and name ~= "" then
		ns.ITEM_NAMES_BY_ID[itemID] = name
		ns.ITEM_IDS_BY_NAME[name] = itemID
		ns.pendingItemLoads[itemID] = nil
		if ec then ec.itemNames[itemID] = name end
		return name
	end
	local known = fallback or ns.ITEM_NAMES_BY_ID[itemID]
	if known and known ~= "" then
		if ec and (fallback == nil or known == ns.ITEM_NAMES_BY_ID[itemID]) then ec.itemNames[itemID] = known end
		return known
	end
	ns.RequestItemDataLoad(itemID)
	return "Item #" .. tostring(itemID)
end

function ns.GetRecipeDisplayName(recipe)
	if not readable(recipe) or type(recipe) ~= "table" then return "Unknown" end
	local rname = readable(recipe.name) and recipe.name or nil
	if type(rname) ~= "string" then rname = readable(recipe.n) and recipe.n or nil end
	if type(rname) == "string" and rname:find("^Transmute:") then return rname end
	return ns.ItemName(recipe.outputItemID, rname)
end

function ns.ItemIcon(itemID, defaultIcon)
	if validItemID(itemID) then
		local ec = ns._evalCache
		if ec and ec.itemIcons[itemID] then
			return ec.itemIcons[itemID]
		end
		if C_Item and C_Item.GetItemIconByID then
			local icon = C_Item.GetItemIconByID(itemID)
			if icon then
				if ec then ec.itemIcons[itemID] = icon end
				return icon
			end
		end
		if GetItemIcon then
			local icon = GetItemIcon(itemID)
			if icon then
				if ec then ec.itemIcons[itemID] = icon end
				return icon
			end
		end
	end
	return defaultIcon or QUESTION_ICON
end

function ns.FormatMoneyCompact(copper, colorizeSign, sectionKey, marketDir)
	-- Themed golden g / silver s / copper c suffixes whenever the theme is loaded;
	-- the Blizzard coin-texture path below only serves bare (theme-less) hosts.
	local theme = ns.Theme
	local validCopper = finiteNumber(copper, true)
	if theme and theme.FormatMoneyParts then
		if validCopper == nil then
			return "|cff" .. ((theme.PALETTE and theme.PALETTE.hexMuted) or "777777") .. "—|r"
		end
		if theme.FormatMoneyText then -- FormatMoneyParts(...).text without the per-call table
			return theme.FormatMoneyText(validCopper, colorizeSign and true or "cost", false, nil, sectionKey, marketDir)
		end
		return theme.FormatMoneyParts(validCopper, colorizeSign and true or "cost", false, nil, sectionKey, marketDir).text
	end
	if validCopper == nil then
		return "|cff777777—|r"
	end
	copper = validCopper
	local val = math.floor(math.abs(copper) + 0.5)
	local sign = (copper < 0 and val > 0) and "-" or ""
	local gold = math.floor(val / 10000)
	local silver = math.floor((val % 10000) / 100)
	local cop = val % 100
	local parts = {}
	if gold > 0 then
		parts[#parts + 1] = string.format("%d%s", gold, COIN_GOLD)
		if silver > 0 or cop > 0 then
			parts[#parts + 1] = string.format("%02d%s", silver, COIN_SILVER)
		end
		if cop > 0 then
			parts[#parts + 1] = string.format("%02d%s", cop, COIN_COPPER)
		end
	elseif silver > 0 then
		parts[#parts + 1] = string.format("%d%s", silver, COIN_SILVER)
		if cop > 0 then
			parts[#parts + 1] = string.format("%02d%s", cop, COIN_COPPER)
		end
	else
		parts[#parts + 1] = string.format("%d%s", cop, COIN_COPPER)
	end
	local text = sign .. table.concat(parts, " ")
	if colorizeSign then
		if val > 0 and copper > 0 then
			return "|cff33ff33+" .. text .. "|r"
		elseif val > 0 and copper < 0 then
			return "|cffff5555" .. text .. "|r"
		end
	elseif val > 0 and copper < 0 then
		return "|cff33ff33" .. text .. "|r"
	end
	return text
end

---------------------------------------------------------------------------------------------------
-- Base32 Compact Integer Decoder (used by MerchantMaster_Snapshots companion addon)

local decodeBase32
do
	local sbyte = string.byte
	local BASE32_BYTE = {}
	for b = 0, 255 do
		BASE32_BYTE[b] = -1
	end
	for b = 48, 57 do -- '0'..'9'
		BASE32_BYTE[b] = b - 48
	end
	for b = 65, 86 do -- 'A'..'V'
		BASE32_BYTE[b] = b - 55
	end
	for b = 97, 118 do -- 'a'..'v'
		BASE32_BYTE[b] = b - 87
	end

	decodeBase32 = function(val)
		if type(val) ~= "string" then return 0 end
		local len = #val
		if len == 0 then return 0 end
		local acc = 0
		for i = 1, len do
			local d = BASE32_BYTE[sbyte(val, i)]
			if d < 0 then return 0 end
			acc = acc * 32 + d
		end
		return acc
	end
end

---------------------------------------------------------------------------------------------------
-- Local Snapshot & 7x24 Heatmap Data Ingestion (MerchantMaster_Snapshots companion addon)

ns.snapshotRaw = ns.snapshotRaw or {}
ns.snapshotParsed = ns.snapshotParsed or {}
ns.snapshotHeatmapCache = ns.snapshotHeatmapCache or {}
ns.snapshotSystem = ns.snapshotSystem or nil
ns.snapshotCleared = ns.snapshotCleared or false

local function evalSnapshotLuaTable(rawData, opts)
	if not readable(rawData) or type(rawData) ~= "string" or rawData == "" then
		return nil
	end
	local MAX_BYTES = 262144
	local MAX_ENTRIES = 4096
	local MAX_DEPTH = 8
	if readable(opts) and type(opts) == "table" then
		local mb = finiteNumber(opts.maxBytes)
		if mb and mb > 0 then MAX_BYTES = math.min(4194304, math.floor(mb)) end
		local me = finiteNumber(opts.maxEntries)
		if me and me > 0 then MAX_ENTRIES = math.min(500000, math.floor(me)) end
		local md = finiteNumber(opts.maxDepth)
		if md and md > 0 then MAX_DEPTH = math.min(32, math.floor(md)) end
	end
	if #rawData > MAX_BYTES or string.byte(rawData, 1) == 27 then
		return nil
	end
	local s = rawData
	local n = #s
	local i = 1
	local entries = 0

	local function skipWS()
		while i <= n do
			local b = string.byte(s, i)
			if b == 32 or b == 9 or b == 10 or b == 13 then
				i = i + 1
			elseif b == 45 and string.byte(s, i + 1) == 45 then
				i = i + 2
				while i <= n do
					local nb = string.byte(s, i)
					if nb == 10 or nb == 13 then break end
					i = i + 1
				end
			else
				break
			end
		end
	end

	local parseValue

	local function parseString()
		local quote = string.byte(s, i)
		if quote ~= 34 and quote ~= 39 then return false, nil end
		i = i + 1
		local start = i
		local parts = nil
		while i <= n do
			local b = string.byte(s, i)
			if b == quote then
				local str
				if parts then
					if i > start then parts[#parts + 1] = string.sub(s, start, i - 1) end
					str = table.concat(parts)
				else
					str = string.sub(s, start, i - 1)
				end
				i = i + 1
				return true, str
			elseif b == 92 then
				if not parts then parts = {} end
				if i > start then parts[#parts + 1] = string.sub(s, start, i - 1) end
				i = i + 1
				if i > n then return false, nil end
				local esc = string.byte(s, i)
				i = i + 1
				if esc == 110 then parts[#parts + 1] = "\n"
				elseif esc == 114 then parts[#parts + 1] = "\r"
				elseif esc == 116 then parts[#parts + 1] = "\t"
				elseif esc == 92 then parts[#parts + 1] = "\\"
				elseif esc == 34 then parts[#parts + 1] = '"'
				elseif esc == 39 then parts[#parts + 1] = "'"
				elseif esc == 97 then parts[#parts + 1] = "\a"
				elseif esc == 98 then parts[#parts + 1] = "\b"
				elseif esc == 102 then parts[#parts + 1] = "\f"
				elseif esc == 118 then parts[#parts + 1] = "\v"
				elseif esc == 10 then parts[#parts + 1] = "\n"
				elseif esc >= 48 and esc <= 57 then
					local d1 = esc - 48
					local code = d1
					for _ = 1, 2 do
						local nb = string.byte(s, i)
						if nb and nb >= 48 and nb <= 57 then
							code = code * 10 + (nb - 48)
							i = i + 1
						else
							break
						end
					end
					if code > 255 then return false, nil end
					parts[#parts + 1] = string.char(code)
				else
					return false, nil
				end
				start = i
			else
				if b == 10 or b == 13 then return false, nil end
				i = i + 1
			end
		end
		return false, nil
	end

	local function parseNumber()
		local sub = s:match("^%-?0[xX][%da-fA-F]+", i)
		if not sub then
			sub = s:match("^%-?%d+%.?%d*[eE][%+%-]?%d+", i)
				or s:match("^%-?%d+%.%d+", i)
				or s:match("^%-?%.%d+[eE][%+%-]?%d+", i)
				or s:match("^%-?%.%d+", i)
				or s:match("^%-?%d+", i)
		end
		if not sub then return false, nil end
		local num = finiteNumber(tonumber(sub), true)
		if not num then return false, nil end
		i = i + #sub
		return true, num
	end

	local function parseTable(depth)
		if depth > MAX_DEPTH then return false, nil end
		if string.byte(s, i) ~= 123 then return false, nil end
		i = i + 1
		local out = {}
		local arrIdx = 0
		while true do
			skipWS()
			if i > n then return false, nil end
			if string.byte(s, i) == 125 then
				i = i + 1
				return true, out
			end
			entries = entries + 1
			if entries > MAX_ENTRIES then return false, nil end
			local b = string.byte(s, i)
			if b == 91 then
				i = i + 1
				skipWS()
				local okK, keyVal
				local kb = string.byte(s, i)
				if kb == 34 or kb == 39 then
					okK, keyVal = parseString()
				elseif (kb and ((kb >= 48 and kb <= 57) or kb == 45 or kb == 46)) then
					okK, keyVal = parseNumber()
				end
				if not okK or keyVal == nil then return false, nil end
				skipWS()
				if string.byte(s, i) ~= 93 then return false, nil end
				i = i + 1
				skipWS()
				if string.byte(s, i) ~= 61 then return false, nil end
				i = i + 1
				skipWS()
				local okV, val = parseValue(depth + 1)
				if not okV then return false, nil end
				out[keyVal] = val
			else
				local ident, afterIdent = s:match("^([%a_][%w_]*)%s*=()", i)
				if ident and ident ~= "true" and ident ~= "false" and ident ~= "nil" then
					i = afterIdent
					skipWS()
					local okV, val = parseValue(depth + 1)
					if not okV then return false, nil end
					out[ident] = val
				else
					local okV, val = parseValue(depth + 1)
					if not okV then return false, nil end
					arrIdx = arrIdx + 1
					out[arrIdx] = val
				end
			end
			skipWS()
			local sep = string.byte(s, i)
			if sep == 44 or sep == 59 then
				i = i + 1
			elseif sep == 125 then
				i = i + 1
				return true, out
			else
				return false, nil
			end
		end
	end

	parseValue = function(depth)
		skipWS()
		if i > n then return false, nil end
		local b = string.byte(s, i)
		if b == 123 then
			return parseTable(depth)
		elseif b == 34 or b == 39 then
			return parseString()
		elseif (b >= 48 and b <= 57) or b == 45 or b == 46 then
			return parseNumber()
		elseif s:sub(i, i + 3) == "true" and not s:sub(i + 4, i + 4):match("[%w_]") then
			i = i + 4
			return true, true
		elseif s:sub(i, i + 4) == "false" and not s:sub(i + 5, i + 5):match("[%w_]") then
			i = i + 5
			return true, false
		elseif s:sub(i, i + 2) == "nil" and not s:sub(i + 3, i + 3):match("[%w_]") then
			i = i + 3
			return true, nil
		end
		return false, nil
	end

	skipWS()
	local retAfter = s:match("^return()", i)
	if retAfter then
		local nxt = s:sub(retAfter, retAfter)
		if nxt == "" or not nxt:match("[%w_]") then
			i = retAfter
			skipWS()
		end
	end
	local ok, tbl = parseTable(1)
	if not ok or type(tbl) ~= "table" then return nil end
	skipWS()
	if i <= n then return nil end
	return tbl
end
ns.Pricing.EvalSnapshotLuaTable = evalSnapshotLuaTable

local function parseSnapshotMeta(rawData)
	local tbl = evalSnapshotLuaTable(rawData)
	if not tbl then return nil end
	local tzRaw = type(tbl.tz) == "string" and tbl.tz:lower() or nil
	if tzRaw == "" then tzRaw = nil end
	local velTotalX10 = finiteNumber(tonumber(tbl.velocityTotalHoursX10)) or 0
	return {
		v = finiteNumber(tonumber(tbl.v)) or 1,
		updatedAt = finiteNumber(tonumber(tbl.updatedAt)) or 0,
		source = type(tbl.source) == "string" and tbl.source or "",
		windowDays = finiteNumber(tonumber(tbl.windowDays)) or 30,
		itemCount = finiteNumber(tonumber(tbl.itemCount)) or 0,
		heatmapCount = finiteNumber(tonumber(tbl.heatmapCount)) or 0,
		hist24Count = finiteNumber(tonumber(tbl.hist24Count)) or 0,
		hist7dCount = finiteNumber(tonumber(tbl.hist7dCount)) or 0,
		qty24Count = finiteNumber(tonumber(tbl.qty24Count)) or 0,
		qty7dCount = finiteNumber(tonumber(tbl.qty7dCount)) or 0,
		depthCount = finiteNumber(tonumber(tbl.depthCount)) or 0,
		velocityCount = finiteNumber(tonumber(tbl.velocityCount)) or 0,
		velocityObsHours = finiteNumber(tonumber(tbl.velocityObsHours)) or 0,
		velocityTotalHoursX10 = velTotalX10,
		velocityTotalHours = (velTotalX10 > 0) and (velTotalX10 / 10) or nil,
		velocityTruncated = (tbl.velocityTruncated == true),
		tz = tzRaw,
		tzOffsetMin = finiteNumber(tonumber(tbl.tzOffsetMin), true),
	}
end

local function parseSnapshotSystem(rawData)
	local tbl = evalSnapshotLuaTable(rawData)
	if not tbl then return nil end
	local tables = {}
	if type(tbl.tables) == "table" then
		for _, entry in ipairs(tbl.tables) do
			if #tables >= 256 then break end
			if type(entry) == "table" and type(entry.n) == "string" then
				tables[#tables + 1] = {
					n = entry.n,
					r = finiteNumber(tonumber(entry.r)) or 0,
					c = finiteNumber(tonumber(entry.c)) or 0,
					f = type(entry.f) == "string" and entry.f or "",
				}
			end
		end
	end
	return {
		v = finiteNumber(tonumber(tbl.v)) or 1,
		apiVersion = tbl.apiVersion ~= nil and finiteNumber(tonumber(tbl.apiVersion)) or nil,
		exportedAt = finiteNumber(tonumber(tbl.exportedAt)) or 0,
		exportBytes = finiteNumber(tonumber(tbl.exportBytes)) or 0,
		exportCapBytes = finiteNumber(tonumber(tbl.exportCapBytes)) or 0,
		truncated = tbl.truncated == true,
		retentionDays = finiteNumber(tonumber(tbl.retentionDays)) or 30,
		dbPath = type(tbl.dbPath) == "string" and tbl.dbPath or "",
		outDir = type(tbl.outDir) == "string" and tbl.outDir or "",
		dbBytes = finiteNumber(tonumber(tbl.dbBytes)) or 0,
		walBytes = finiteNumber(tonumber(tbl.walBytes)) or 0,
		shmBytes = finiteNumber(tonumber(tbl.shmBytes)) or 0,
		pageSize = finiteNumber(tonumber(tbl.pageSize)) or 0,
		pageCount = finiteNumber(tonumber(tbl.pageCount)) or 0,
		freelist = finiteNumber(tonumber(tbl.freelist)) or 0,
		journalMode = type(tbl.journalMode) == "string" and tbl.journalMode or "",
		localDataDirBytes = finiteNumber(tonumber(tbl.localDataDirBytes)) or 0,
		logBytes = finiteNumber(tonumber(tbl.logBytes)) or 0,
		logPolls = finiteNumber(tonumber(tbl.logPolls)) or 0,
		log304 = finiteNumber(tonumber(tbl.log304)) or 0,
		logExports = finiteNumber(tonumber(tbl.logExports)) or 0,
		logErrors = finiteNumber(tonumber(tbl.logErrors)) or 0,
		taskInstalled = tbl.taskInstalled == true,
		taskEnabled = tbl.taskEnabled == true,
		taskStatus = type(tbl.taskStatus) == "string" and tbl.taskStatus or "",
		taskRepeat = type(tbl.taskRepeat) == "string" and tbl.taskRepeat or "",
		taskNextRun = type(tbl.taskNextRun) == "string" and tbl.taskNextRun or "",
		region = type(tbl.region) == "string" and tbl.region or "",
		credsSet = tbl.credsSet == true,
		houseMap = type(tbl.houseMap) == "string" and tbl.houseMap or "",
		sourceMode = type(tbl.sourceMode) == "string" and tbl.sourceMode or "",
		intervalMin = finiteNumber(tonumber(tbl.intervalMin)) or 15,
		totalRuns = finiteNumber(tonumber(tbl.totalRuns)) or 0,
		blizzRuns = finiteNumber(tonumber(tbl.blizzRuns)) or 0,
		errRuns = finiteNumber(tonumber(tbl.errRuns)) or 0,
		lastError = type(tbl.lastError) == "string" and tbl.lastError or "",
		lastErrorAt = finiteNumber(tonumber(tbl.lastErrorAt)) or 0,
		tables = tables,
	}
end

local function isPlaceholderEconKey(k)
	if not readable(k) or type(k) ~= "string" or k == "" then return true end
	if k == "auto" or k == "tsm_alt" or k == "region" then return true end
	if ns.ECONOMY_BY_KEY and ns.ECONOMY_BY_KEY[k] then return false end
	if type(ns.snapshotRaw) == "table" and ns.snapshotRaw[k] ~= nil then return false end
	local low = k:lower()
	return low == "auto" or low == "tsm_alt" or low == "region"
end

local function canonicalizeSnapshotEconKey(econKey)
	if not readable(econKey) or type(econKey) ~= "string" or econKey == "" then return econKey end
	if ns.ECONOMY_BY_KEY and ns.ECONOMY_BY_KEY[econKey] then
		return econKey
	end
	if type(ns.snapshotRaw) == "table" and ns.snapshotRaw[econKey] ~= nil then
		return econKey
	end
	local lower = econKey:lower()
	if type(ns.ECONOMIES) == "table" then
		for i = 1, #ns.ECONOMIES do
			local e = ns.ECONOMIES[i]
			if e and type(e.key) == "string" and e.key:lower() == lower then
				return e.key
			end
		end
	end
	if type(ns.snapshotRaw) == "table" then
		for k in pairs(ns.snapshotRaw) do
			if type(k) == "string" and k:lower() == lower then
				return k
			end
		end
	end
	local db = ns.GetDB and ns.GetDB()
	local ahPrices = db and readable(db.ahPrices) and type(db.ahPrices) == "table" and db.ahPrices or nil
	if ahPrices then
		if ahPrices[econKey] ~= nil then return econKey end
		for k in pairs(ahPrices) do
			if type(k) == "string" and k:lower() == lower then
				return k
			end
		end
	end
	return econKey
end

-- Canonical economy key resolver shared across Pricing, Calculators, and callers.
local function resolveEconKeyCore(econOrCtx)
	if econOrCtx ~= nil and readable(econOrCtx) then
		local t = type(econOrCtx)
		if t == "string" then
			if not isPlaceholderEconKey(econOrCtx) then
				return canonicalizeSnapshotEconKey(econOrCtx)
			end
		elseif t == "table" then
			local ek = readable(econOrCtx.effectiveKey) and econOrCtx.effectiveKey or nil
			if not isPlaceholderEconKey(ek) then return canonicalizeSnapshotEconKey(ek) end
			local ck = readable(econOrCtx.econKey) and econOrCtx.econKey or nil
			if not isPlaceholderEconKey(ck) then return canonicalizeSnapshotEconKey(ck) end
			local info = readable(econOrCtx.econInfo) and type(econOrCtx.econInfo) == "table" and econOrCtx.econInfo or nil
			if info then
				local iek = readable(info.effectiveKey) and info.effectiveKey or nil
				if not isPlaceholderEconKey(iek) then return canonicalizeSnapshotEconKey(iek) end
				local ik = readable(info.key) and info.key or nil
				if not isPlaceholderEconKey(ik) then return canonicalizeSnapshotEconKey(ik) end
			end
			local sk = readable(econOrCtx.selectedKey) and econOrCtx.selectedKey or nil
			if not isPlaceholderEconKey(sk) then return canonicalizeSnapshotEconKey(sk) end
			local k = readable(econOrCtx.key) and econOrCtx.key or nil
			if not isPlaceholderEconKey(k) then return canonicalizeSnapshotEconKey(k) end
		end
	end
	local ec = ns._evalCache
	local db = ns.GetDB and ns.GetDB()
	local rawSelKey = (db and db.economy) or "auto"
	if isPlaceholderEconKey(rawSelKey) then
		rawSelKey = "auto"
	end
	if ec and ec.econInfo and ec.econInfo._rawSelKey == rawSelKey then
		local ek = ec.econInfo.effectiveKey
		if not isPlaceholderEconKey(ek) then return canonicalizeSnapshotEconKey(ek) end
		return nil
	end
	if rawSelKey == "auto" and ns.DetectActiveEconomy then
		local activeEcon = ns.DetectActiveEconomy()
		if not isPlaceholderEconKey(activeEcon) then return canonicalizeSnapshotEconKey(activeEcon) end
	end
	local econ = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo()
	if econ and readable(econ) and type(econ) == "table" then
		local ek = readable(econ.effectiveKey) and econ.effectiveKey or nil
		if not isPlaceholderEconKey(ek) then return canonicalizeSnapshotEconKey(ek) end
		local sk = readable(econ.selectedKey) and econ.selectedKey or nil
		if not isPlaceholderEconKey(sk) then return canonicalizeSnapshotEconKey(sk) end
		local k = readable(econ.key) and econ.key or nil
		if not isPlaceholderEconKey(k) then return canonicalizeSnapshotEconKey(k) end
	end
	return nil
end
ns.ResolveEconKey = resolveEconKeyCore
ns.Pricing.ResolveEconKey = ns.ResolveEconKey

local function resolveSnapshotEconomyKey(econOverride)
	return (ns.ResolveEconKey or resolveEconKeyCore)(econOverride)
end

local snapshotsProbeAttempted = false
local snapshotApiMismatchWarned = false

local function getExpectedSnapshotApiVersion()
	local api = _G.MerchantMasterAPI
	if readable(api) and type(api) == "table" then
		local v = tonumber(api.API_VERSION)
		if v and v > 0 then return v end
	end
	return 1
end

local function recordSnapshotApiMismatch(actualVer, expectedVer, contextTag)
	local msg = string.format(
		"Snapshot data schema mismatch (%s): got apiVersion=%s, expected %d.",
		tostring(contextTag or "ingest"), tostring(actualVer), expectedVer
	)
	if snapshotApiMismatchWarned then return end
	snapshotApiMismatchWarned = true
	if ns.ConsoleEngine and type(ns.ConsoleEngine.RecordWarning) == "function" then
		pcall(ns.ConsoleEngine.RecordWarning, "snapshot_api_version", msg)
	elseif _G.MerchantMasterLedgerDB and type(_G.MerchantMasterLedgerDB.probe) == "table"
		and type(_G.MerchantMasterLedgerDB.probe.log) == "table" then
		local log = _G.MerchantMasterLedgerDB.probe.log
		log[#log + 1] = {
			at = (type(time) == "function" and time()) or 0,
			tag = "SnapshotAPI",
			msg = msg,
		}
		while #log > 200 do table.remove(log, 1) end
	end
end

function ns.EnsureSnapshotsLoaded(force)
	if next(ns.snapshotRaw) ~= nil then return true end
	if not force and snapshotsProbeAttempted then return false end
	snapshotsProbeAttempted = true
	local loader = (_G.C_AddOns and _G.C_AddOns.LoadAddOn) or _G.LoadAddOn
	if type(loader) == "function" then
		pcall(loader, "MerchantMaster_Snapshots")
	end
	return next(ns.snapshotRaw) ~= nil
end

function ns.ResetSnapshotsLoadAttempt()
	snapshotsProbeAttempted = false
end

local function bucketHasSnapshotItems(raw)
	if not readable(raw) or type(raw) ~= "table" then return false end
	if type(raw.latestChunks) == "table" and #raw.latestChunks > 0 then return true end
	if type(raw.hist24Chunks) == "table" and #raw.hist24Chunks > 0 then return true end
	if type(raw.hist7dChunks) == "table" and #raw.hist7dChunks > 0 then return true end
	if type(raw.qty24Chunks) == "table" and #raw.qty24Chunks > 0 then return true end
	if type(raw.qty7dChunks) == "table" and #raw.qty7dChunks > 0 then return true end
	if type(raw.heat24Chunks) == "table" and #raw.heat24Chunks > 0 then return true end
	if type(raw.heat7x24Chunks) == "table" and #raw.heat7x24Chunks > 0 then return true end
	if type(raw.depthChunks) == "table" and #raw.depthChunks > 0 then return true end
	if type(raw.velocityChunks) == "table" and #raw.velocityChunks > 0 then return true end
	if type(raw.macroChunks) == "table" and #raw.macroChunks > 0 then return true end
	local meta = raw.meta
	if readable(meta) and type(meta) == "table" then
		if (tonumber(meta.itemCount) or 0) > 0
			or (tonumber(meta.heatmapCount) or 0) > 0
			or (tonumber(meta.hist24Count) or 0) > 0
			or (tonumber(meta.hist7dCount) or 0) > 0
			or (tonumber(meta.qty24Count) or 0) > 0
			or (tonumber(meta.qty7dCount) or 0) > 0
			or (tonumber(meta.depthCount) or 0) > 0
			or (tonumber(meta.velocityCount) or 0) > 0 then
			return true
		end
	end
	return false
end

local function parsedHasSnapshotItems(parsed)
	if not readable(parsed) or type(parsed) ~= "table" then return false end
	if type(parsed.items) == "table" and next(parsed.items) ~= nil then return true end
	local meta = parsed.meta
	if readable(meta) and type(meta) == "table" then
		if (tonumber(meta.itemCount) or 0) > 0
			or (tonumber(meta.heatmapCount) or 0) > 0
			or (tonumber(meta.hist24Count) or 0) > 0
			or (tonumber(meta.hist7dCount) or 0) > 0
			or (tonumber(meta.qty24Count) or 0) > 0
			or (tonumber(meta.qty7dCount) or 0) > 0
			or (tonumber(meta.depthCount) or 0) > 0
			or (tonumber(meta.velocityCount) or 0) > 0 then
			return true
		end
	end
	return false
end

local function isSnapshotsAddonLoaded()
	if _G.C_AddOns and type(_G.C_AddOns.IsAddOnLoaded) == "function" then
		local ok, loadedOrLoading, loaded = pcall(_G.C_AddOns.IsAddOnLoaded, "MerchantMaster_Snapshots")
		if ok and ((readable(loadedOrLoading) and loadedOrLoading == true) or (readable(loaded) and loaded == true)) then
			return true
		end
	elseif type(_G.IsAddOnLoaded) == "function" then
		local ok, loadedOrLoading, loaded = pcall(_G.IsAddOnLoaded, "MerchantMaster_Snapshots")
		if ok and ((readable(loadedOrLoading) and loadedOrLoading == true) or (readable(loaded) and loaded == true)) then
			return true
		end
	end
	return false
end

local function findSnapshotRaw(econKey)
	if type(econKey) ~= "string" or econKey == "" then return nil, nil end
	if next(ns.snapshotRaw) == nil then
		ns.EnsureSnapshotsLoaded()
	end
	local raw = ns.snapshotRaw[econKey]
	if raw then return raw, econKey end
	local lower = econKey:lower()
	for k, v in pairs(ns.snapshotRaw) do
		if type(k) == "string" and k:lower() == lower then
			return v, k
		end
	end
	return nil, nil
end

local snapshotCacheCtl = {
	HEATMAP_CACHE_MAX = 256,
	HEATMAP_MISS_MAX = 512,
	SNAPSHOT_PARSED_MAX_ECONS = 2,
	heatmapState = setmetatable({}, { __mode = "k" }),
	parsedOrder = {},
	heatmapEconOrder = {},
}

function snapshotCacheCtl.clearRawDerived(raw, includeHot)
	if type(raw) ~= "table" then return end
	raw.heat7x24Index = nil
	raw.heat7x24OverlayCache = nil
	raw.heat24OverlayCache = nil
	raw.depthDecoded = nil
	if includeHot then
		raw.heat24Index = nil
		raw.heat24Decoded = nil
		raw.hist24Index = nil
		raw.hist24Decoded = nil
		raw.hist7dIndex = nil
		raw.hist7dDecoded = nil
		raw.qty24Index = nil
		raw.qty24Decoded = nil
		raw.qty7dIndex = nil
		raw.qty7dDecoded = nil
		raw.depthIndex = nil
		raw.velocityParsed = nil
		raw.macroParsed = nil
	end
end

function snapshotCacheCtl.touchOrder(orderList, econKey)
	if type(econKey) ~= "string" or econKey == "" then return end
	for i = 1, #orderList do
		if orderList[i] == econKey then
			if i < #orderList then
				table.remove(orderList, i)
				orderList[#orderList + 1] = econKey
			end
			return
		end
	end
	orderList[#orderList + 1] = econKey
end

function snapshotCacheCtl.removeOrder(orderList, econKey)
	for i = #orderList, 1, -1 do
		if orderList[i] == econKey then
			table.remove(orderList, i)
		end
	end
end

function snapshotCacheCtl.resolveActiveKey(overrideEcon)
	local activeKey = resolveSnapshotEconomyKey(overrideEcon)
	if activeKey then
		local _, resolved = findSnapshotRaw(activeKey)
		if resolved then activeKey = resolved end
	end
	return activeKey
end

function snapshotCacheCtl.evictColdEconomies(keepKey)
	local maxEcons = snapshotCacheCtl.SNAPSHOT_PARSED_MAX_ECONS
	local activeKey = snapshotCacheCtl.resolveActiveKey(nil)

	if type(ns.snapshotParsed) == "table" then
		local order = snapshotCacheCtl.parsedOrder
		local inOrder = {}
		for i = #order, 1, -1 do
			local ek = order[i]
			if ns.snapshotParsed[ek] == nil then
				table.remove(order, i)
			else
				inOrder[ek] = true
			end
		end
		for ek in pairs(ns.snapshotParsed) do
			if not inOrder[ek] then
				order[#order + 1] = ek
				inOrder[ek] = true
			end
		end
		if keepKey and ns.snapshotParsed[keepKey] ~= nil then
			snapshotCacheCtl.touchOrder(order, keepKey)
		end
		while #order > maxEcons do
			local evictIdx = nil
			for i = 1, #order do
				local ek = order[i]
				if ek ~= keepKey and ek ~= activeKey then
					evictIdx = i
					break
				end
			end
			if not evictIdx then
				evictIdx = (order[1] ~= keepKey) and 1 or 2
			end
			local coldKey = table.remove(order, evictIdx)
			if coldKey then
				ns.snapshotParsed[coldKey] = nil
				if type(ns.snapshotHeatmapCache) == "table" then
					ns.snapshotHeatmapCache[coldKey] = nil
				end
				snapshotCacheCtl.removeOrder(snapshotCacheCtl.heatmapEconOrder, coldKey)
				snapshotCacheCtl.clearRawDerived(ns.snapshotRaw and ns.snapshotRaw[coldKey], true)
			else
				break
			end
		end
	end

	if type(ns.snapshotHeatmapCache) == "table" then
		local hOrder = snapshotCacheCtl.heatmapEconOrder
		local inH = {}
		for i = #hOrder, 1, -1 do
			local ek = hOrder[i]
			if ns.snapshotHeatmapCache[ek] == nil then
				table.remove(hOrder, i)
			else
				inH[ek] = true
			end
		end
		for ek in pairs(ns.snapshotHeatmapCache) do
			if not inH[ek] then
				hOrder[#hOrder + 1] = ek
				inH[ek] = true
			end
		end
		if keepKey and ns.snapshotHeatmapCache[keepKey] ~= nil then
			snapshotCacheCtl.touchOrder(hOrder, keepKey)
		end
		while #hOrder > maxEcons do
			local evictIdx = nil
			for i = 1, #hOrder do
				local ek = hOrder[i]
				if ek ~= keepKey and ek ~= activeKey then
					evictIdx = i
					break
				end
			end
			if not evictIdx then
				evictIdx = (hOrder[1] ~= keepKey) and 1 or 2
			end
			local coldKey = table.remove(hOrder, evictIdx)
			if coldKey then
				ns.snapshotHeatmapCache[coldKey] = nil
				local coldRaw = ns.snapshotRaw and ns.snapshotRaw[coldKey]
				if type(coldRaw) == "table" then
					coldRaw.heat7x24Index = nil
					coldRaw.heat7x24OverlayCache = nil
					coldRaw.heat24OverlayCache = nil
				end
			else
				break
			end
		end
	end
end

function snapshotCacheCtl.getHeatmapState(econCache)
	local st = snapshotCacheCtl.heatmapState[econCache]
	if not st or ((st.hitCount > 0 or st.missCount > 0) and next(econCache) == nil) then
		st = {
			hitPrev = {},
			hitNext = {},
			hitHead = nil,
			hitTail = nil,
			hitCount = 0,
			missQueue = {},
			missHead = 1,
			missTail = 0,
			missCount = 0,
		}
		snapshotCacheCtl.heatmapState[econCache] = st
	end
	return st
end

function snapshotCacheCtl.hitRemove(st, id)
	local p = st.hitPrev[id]
	local n = st.hitNext[id]
	if p ~= nil then
		st.hitNext[p] = n
	elseif st.hitHead == id then
		st.hitHead = n
	end
	if n ~= nil then
		st.hitPrev[n] = p
	elseif st.hitTail == id then
		st.hitTail = p
	end
	st.hitPrev[id] = nil
	st.hitNext[id] = nil
end

function snapshotCacheCtl.hitAppend(st, id)
	st.hitPrev[id] = st.hitTail
	st.hitNext[id] = nil
	if st.hitTail ~= nil then
		st.hitNext[st.hitTail] = id
	else
		st.hitHead = id
	end
	st.hitTail = id
end

function snapshotCacheCtl.touchHeatmapHit(econCache, id)
	local st = snapshotCacheCtl.getHeatmapState(econCache)
	if st.hitTail == id then return end
	if st.hitHead == id or st.hitPrev[id] ~= nil or st.hitNext[id] ~= nil then
		snapshotCacheCtl.hitRemove(st, id)
		snapshotCacheCtl.hitAppend(st, id)
	else
		snapshotCacheCtl.hitAppend(st, id)
		st.hitCount = st.hitCount + 1
	end
end

function snapshotCacheCtl.storeHeatmapHit(econCache, id, base, raw)
	local st = snapshotCacheCtl.getHeatmapState(econCache)
	local prev = econCache[id]
	econCache[id] = base
	if prev ~= nil and prev ~= false then
		snapshotCacheCtl.touchHeatmapHit(econCache, id)
		return
	end
	snapshotCacheCtl.hitAppend(st, id)
	st.hitCount = st.hitCount + 1
	local maxHits = snapshotCacheCtl.HEATMAP_CACHE_MAX
	while st.hitCount > maxHits and st.hitHead ~= nil do
		local oldId = st.hitHead
		snapshotCacheCtl.hitRemove(st, oldId)
		st.hitCount = st.hitCount - 1
		if econCache[oldId] ~= false then
			econCache[oldId] = nil
		end
		if type(raw) == "table" then
			if raw.heat7x24OverlayCache then raw.heat7x24OverlayCache[oldId] = nil end
			if raw.heat24OverlayCache then raw.heat24OverlayCache[oldId] = nil end
		end
	end
end

function snapshotCacheCtl.storeHeatmapMiss(econCache, id)
	local st = snapshotCacheCtl.getHeatmapState(econCache)
	if econCache[id] == false then return end
	if econCache[id] ~= nil then
		if st.hitHead == id or st.hitPrev[id] ~= nil or st.hitNext[id] ~= nil then
			snapshotCacheCtl.hitRemove(st, id)
			st.hitCount = st.hitCount - 1
		end
	end
	econCache[id] = false
	local tail = st.missTail + 1
	st.missTail = tail
	st.missQueue[tail] = id
	st.missCount = st.missCount + 1
	local maxMiss = snapshotCacheCtl.HEATMAP_MISS_MAX
	while st.missCount > maxMiss and st.missHead <= st.missTail do
		local oldId = st.missQueue[st.missHead]
		st.missQueue[st.missHead] = nil
		st.missHead = st.missHead + 1
		if oldId ~= nil then
			if econCache[oldId] == false then
				econCache[oldId] = nil
			end
			st.missCount = st.missCount - 1
		end
	end
	if st.missHead > st.missTail then
		st.missHead = 1
		st.missTail = 0
		st.missCount = 0
	elseif st.missHead > (maxMiss * 4) then
		local newQ = {}
		local n = 0
		for i = st.missHead, st.missTail do
			local k = st.missQueue[i]
			if k ~= nil then
				n = n + 1
				newQ[n] = k
			end
		end
		st.missQueue = newQ
		st.missHead = 1
		st.missTail = n
	end
end

function ns.HasRawSnapshots(econOverride)
	if next(ns.snapshotRaw) == nil then
		ns.EnsureSnapshotsLoaded()
	end
	if type(econOverride) == "string" and econOverride ~= "" and readable(econOverride) then
		local raw = findSnapshotRaw(econOverride)
		if bucketHasSnapshotItems(raw) then return true end
		local parsed = ns.snapshotParsed and ns.snapshotParsed[econOverride]
		if parsedHasSnapshotItems(parsed) then return true end
		return false
	end
	if type(ns.snapshotRaw) == "table" then
		for _, raw in pairs(ns.snapshotRaw) do
			if bucketHasSnapshotItems(raw) then return true end
		end
	end
	if type(ns.snapshotParsed) == "table" then
		for _, parsed in pairs(ns.snapshotParsed) do
			if parsedHasSnapshotItems(parsed) then return true end
		end
	end
	return false
end

function ns.HasSnapshots(econOverride)
	if ns.IsLocalSnapshotSuppressed() then return false end
	return ns.HasRawSnapshots(econOverride)
end
ns.Pricing.HasSnapshots = ns.HasSnapshots
ns.Pricing.HasRawSnapshots = ns.HasRawSnapshots

function ns.Pricing.GetSnapshotStatus(econOverride)
	if ns.HasSnapshots(econOverride) then
		return "active"
	end
	if (ns.HasSnapshotExtension and ns.HasSnapshotExtension())
		or (ns.app and ns.app.snapshotExtension ~= nil)
		or isSnapshotsAddonLoaded()
		or ns.snapshotSystem ~= nil
		or (type(ns.snapshotRaw) == "table" and next(ns.snapshotRaw) ~= nil) then
		return "installed_empty"
	end
	return "absent"
end

local lastSnapshotIngestEpoch = nil

function ns.IngestSnapshotData(tag, econKey, rawData, apiVersion)
	if not readable(tag) or not readable(econKey) or not readable(rawData) then return end
	if type(apiVersion) ~= "nil" then
		local expectedVer = getExpectedSnapshotApiVersion()
		local parsedVer = readable(apiVersion) and tonumber(apiVersion) or nil
		if not parsedVer or parsedVer ~= expectedVer then
			recordSnapshotApiMismatch(readable(apiVersion) and apiVersion or "secret", expectedVer, tag)
			return false
		end
	end
	if type(tag) ~= "string" or type(econKey) ~= "string" or econKey == "" or type(rawData) ~= "string" then
		return
	end
	if tag == "CLEARED" then
		local lowerKey = econKey:lower()
		if lowerKey == "_global" or lowerKey == "*" or lowerKey == "all" then
			ns.snapshotRaw = {}
			ns.snapshotParsed = {}
			ns.snapshotHeatmapCache = {}
			snapshotCacheCtl.parsedOrder = {}
			snapshotCacheCtl.heatmapEconOrder = {}
			ns._snapshotLoadedAt = nil
			ns._snapshotLoadedAtByEcon = {}
		else
			local _, resolvedKey = findSnapshotRaw(econKey)
			local targetKey = resolvedKey or canonicalizeSnapshotEconKey(econKey)
			ns.snapshotRaw[targetKey] = nil
			ns.snapshotParsed[targetKey] = nil
			ns.snapshotHeatmapCache[targetKey] = nil
			if type(ns._snapshotLoadedAtByEcon) == "table" then
				ns._snapshotLoadedAtByEcon[targetKey] = nil
				if econKey ~= targetKey then ns._snapshotLoadedAtByEcon[econKey] = nil end
				local lowerT = type(targetKey) == "string" and targetKey:lower() or nil
				if lowerT then
					for k in pairs(ns._snapshotLoadedAtByEcon) do
						if type(k) == "string" and k:lower() == lowerT then
							ns._snapshotLoadedAtByEcon[k] = nil
						end
					end
				end
			end
			snapshotCacheCtl.removeOrder(snapshotCacheCtl.parsedOrder, targetKey)
			snapshotCacheCtl.removeOrder(snapshotCacheCtl.heatmapEconOrder, targetKey)
		end
		ns.snapshotCleared = (next(ns.snapshotRaw) == nil)
		if ns.snapshotCleared then
			ns._snapshotLoadedAt = nil
			ns._snapshotLoadedAtByEcon = {}
		end
		if ns.InvalidatePriceCache then
			ns.InvalidatePriceCache({ reason = "snapshot" })
		end
		return true
	end
	if tag == "SYSTEM" then
		local sys = parseSnapshotSystem(rawData)
		if sys then
			if type(sys.apiVersion) ~= "nil" then
				local expectedVer = getExpectedSnapshotApiVersion()
				if sys.apiVersion ~= expectedVer then
					recordSnapshotApiMismatch(sys.apiVersion, expectedVer, "SYSTEM")
					return false
				end
			end
			ns.snapshotSystem = sys
		end
		return
	end
	if tag ~= "META" and tag ~= "LATEST" and tag ~= "HEAT24" and tag ~= "HEAT7X24"
		and tag ~= "HIST24" and tag ~= "HIST7D"
		and tag ~= "QTY24" and tag ~= "QTY7D"
		and tag ~= "DEPTH" and tag ~= "VELOCITY" and tag ~= "MACRO" then
		return
	end
	ns.snapshotCleared = false

	econKey = canonicalizeSnapshotEconKey(econKey)
	local bucket = ns.snapshotRaw[econKey]
	local hadBucketCache = bucket ~= nil and (
		bucket.heat24Index ~= nil
		or bucket.heat24Decoded ~= nil
		or bucket.heat24OverlayCache ~= nil
		or bucket.heat7x24Index ~= nil
		or bucket.heat7x24OverlayCache ~= nil
		or bucket.hist24Index ~= nil
		or bucket.hist24Decoded ~= nil
		or bucket.hist7dIndex ~= nil
		or bucket.hist7dDecoded ~= nil
		or bucket.qty24Index ~= nil
		or bucket.qty24Decoded ~= nil
		or bucket.qty7dIndex ~= nil
		or bucket.qty7dDecoded ~= nil
		or bucket.depthIndex ~= nil
		or bucket.depthDecoded ~= nil
		or bucket.velocityParsed ~= nil
		or bucket.macroParsed ~= nil
	)
	if tag == "META" then
		local meta = parseSnapshotMeta(rawData)
		if not meta then return end
		local loadTs = (type(_G.time) == "function") and _G.time() or nil
		if readable(loadTs) and type(loadTs) == "number" and loadTs == loadTs and loadTs > 0 and loadTs < math.huge then
			ns._snapshotLoadedAt = loadTs
			ns._snapshotLoadedAtByEcon = ns._snapshotLoadedAtByEcon or {}
			ns._snapshotLoadedAtByEcon[econKey] = loadTs
		end
		if not bucket or bucket.meta ~= nil then
			bucket = {
				meta = meta,
				latestChunks = {},
				hist24Chunks = {},
				hist24Index = nil,
				hist24Decoded = nil,
				hist7dChunks = {},
				hist7dIndex = nil,
				hist7dDecoded = nil,
				qty24Chunks = {},
				qty24Index = nil,
				qty24Decoded = nil,
				qty7dChunks = {},
				qty7dIndex = nil,
				qty7dDecoded = nil,
				heat24Chunks = {},
				heat24Index = nil,
				heat24Decoded = nil,
				heat24OverlayCache = nil,
				heat7x24Chunks = {},
				heat7x24Index = nil,
				heat7x24OverlayCache = nil,
				depthChunks = {},
				depthIndex = nil,
				depthDecoded = nil,
				velocityChunks = {},
				velocityParsed = nil,
				macroChunks = {},
				macroParsed = nil,
			}
			ns.snapshotRaw[econKey] = bucket
		else
			bucket.meta = meta
			bucket.hist24Decoded = nil
			bucket.hist7dDecoded = nil
			bucket.qty24Decoded = nil
			bucket.qty7dDecoded = nil
			bucket.heat24Decoded = nil
			bucket.heat24OverlayCache = nil
			bucket.heat7x24OverlayCache = nil
			bucket.velocityParsed = nil
			bucket.macroParsed = nil
		end
	else
		if not bucket then
			bucket = {
				meta = nil,
				latestChunks = {},
				hist24Chunks = {},
				hist24Index = nil,
				hist24Decoded = nil,
				hist7dChunks = {},
				hist7dIndex = nil,
				hist7dDecoded = nil,
				qty24Chunks = {},
				qty24Index = nil,
				qty24Decoded = nil,
				qty7dChunks = {},
				qty7dIndex = nil,
				qty7dDecoded = nil,
				heat24Chunks = {},
				heat24Index = nil,
				heat24Decoded = nil,
				heat24OverlayCache = nil,
				heat7x24Chunks = {},
				heat7x24Index = nil,
				heat7x24OverlayCache = nil,
				depthChunks = {},
				depthIndex = nil,
				depthDecoded = nil,
				velocityChunks = {},
				velocityParsed = nil,
				macroChunks = {},
				macroParsed = nil,
			}
			ns.snapshotRaw[econKey] = bucket
		end
		if tag == "LATEST" then
			bucket.latestChunks[#bucket.latestChunks + 1] = rawData
		elseif tag == "HIST24" then
			bucket.hist24Chunks = bucket.hist24Chunks or {}
			bucket.hist24Chunks[#bucket.hist24Chunks + 1] = rawData
			bucket.hist24Index = nil
			bucket.hist24Decoded = nil
		elseif tag == "HIST7D" then
			bucket.hist7dChunks = bucket.hist7dChunks or {}
			bucket.hist7dChunks[#bucket.hist7dChunks + 1] = rawData
			bucket.hist7dIndex = nil
			bucket.hist7dDecoded = nil
		elseif tag == "QTY24" then
			bucket.qty24Chunks = bucket.qty24Chunks or {}
			bucket.qty24Chunks[#bucket.qty24Chunks + 1] = rawData
			bucket.qty24Index = nil
			bucket.qty24Decoded = nil
		elseif tag == "QTY7D" then
			bucket.qty7dChunks = bucket.qty7dChunks or {}
			bucket.qty7dChunks[#bucket.qty7dChunks + 1] = rawData
			bucket.qty7dIndex = nil
			bucket.qty7dDecoded = nil
		elseif tag == "HEAT24" then
			bucket.heat24Chunks[#bucket.heat24Chunks + 1] = rawData
			bucket.heat24Index = nil
			bucket.heat24Decoded = nil
			bucket.heat24OverlayCache = nil
			bucket.heat7x24OverlayCache = nil
		elseif tag == "HEAT7X24" then
			bucket.heat7x24Chunks[#bucket.heat7x24Chunks + 1] = rawData
			bucket.heat7x24Index = nil
			bucket.heat7x24OverlayCache = nil
		elseif tag == "DEPTH" then
			bucket.depthChunks = bucket.depthChunks or {}
			bucket.depthChunks[#bucket.depthChunks + 1] = rawData
			bucket.depthIndex = nil
			bucket.depthDecoded = nil
		elseif tag == "VELOCITY" then
			bucket.velocityChunks = bucket.velocityChunks or {}
			bucket.velocityChunks[#bucket.velocityChunks + 1] = rawData
			bucket.velocityParsed = nil
		elseif tag == "MACRO" then
			bucket.macroChunks = bucket.macroChunks or {}
			bucket.macroChunks[#bucket.macroChunks + 1] = rawData
			bucket.macroParsed = nil
		end
	end

	local hadParsed = ns.snapshotParsed[econKey] ~= nil
	local hadHeatmap = ns.snapshotHeatmapCache[econKey] ~= nil
	if tag == "META" or tag == "LATEST" then
		ns.snapshotParsed[econKey] = nil
		snapshotCacheCtl.removeOrder(snapshotCacheCtl.parsedOrder, econKey)
		clearAllAuctionHousesCache()
	end
	if tag == "META" or tag == "HEAT7X24" or tag == "HEAT24" then
		ns.snapshotHeatmapCache[econKey] = nil
		snapshotCacheCtl.removeOrder(snapshotCacheCtl.heatmapEconOrder, econKey)
	end
	if (tag == "META" or hadParsed or hadHeatmap or hadBucketCache or ns._evalCache ~= nil or lastSnapshotIngestEpoch ~= ns.priceCacheEpoch)
		and ns.InvalidatePriceCache then
		ns.InvalidatePriceCache({ suppressNotify = true, reason = "snapshot" })
		lastSnapshotIngestEpoch = ns.priceCacheEpoch
	end
	if not pendingSnapshotNotify then
		pendingSnapshotNotify = true
		if C_Timer and C_Timer.After then
			C_Timer.After(0, function()
				pendingSnapshotNotify = false
				notifyPriceChange("snapshot", nil)
			end)
		else
			pendingSnapshotNotify = false
			notifyPriceChange("snapshot", nil)
		end
	end
end

function ns.GetSnapshotLoadedAt(econ)
	if readable(econ) and type(econ) == "string" and econ ~= "" and type(ns._snapshotLoadedAtByEcon) == "table" then
		local direct = ns._snapshotLoadedAtByEcon[econ]
		if readable(direct) and type(direct) == "number" and direct == direct and direct > 0 and direct < math.huge then
			return direct
		end
		local canon = canonicalizeSnapshotEconKey(econ)
		local byCanon = canon and ns._snapshotLoadedAtByEcon[canon] or nil
		if readable(byCanon) and type(byCanon) == "number" and byCanon == byCanon and byCanon > 0 and byCanon < math.huge then
			return byCanon
		end
		local lower = econ:lower()
		for k, v in pairs(ns._snapshotLoadedAtByEcon) do
			if type(k) == "string" and k:lower() == lower
				and readable(v) and type(v) == "number" and v == v and v > 0 and v < math.huge then
				return v
			end
		end
	end
	return ns._snapshotLoadedAt
end

_G.MERCHANTMASTER_LOAD_SNAPSHOTS = ns.IngestSnapshotData
ns.Pricing.IngestSnapshotData = ns.IngestSnapshotData

local MACRO_ORE_IDS = { [18562] = true, [248820] = true }
local MACRO_ENCHANT_RODS = { [6217] = true, [6338] = true, [11128] = true, [11144] = true, [16206] = true }

function ns.Pricing.GetMacroChunks(econOverride)
	if ns.IsLocalSnapshotSuppressed and ns.IsLocalSnapshotSuppressed() then return nil, nil end
	local activeKey = resolveSnapshotEconomyKey(econOverride)
	if not activeKey then return nil, nil end
	local raw, resolvedKey = findSnapshotRaw(activeKey)
	local outKey = resolvedKey or activeKey
	if raw and type(raw.macroChunks) == "table" and #raw.macroChunks > 0 then
		return raw.macroChunks, outKey, raw
	end
	return nil, outKey, raw
end

function ns.Pricing.GetItemSegmentKey(itemID, classID, subClassID)
	local id = tonumber(itemID)
	local cls = tonumber(classID)
	local sub = tonumber(subClassID)
	if id and not cls and not sub then
		local cachedSeg = macroItemSegState.map[id]
		if cachedSeg then
			touchMacroItemSeg(id)
			return cachedSeg
		end
	end
	if (not cls or not sub) and id and id > 0 then
		local instFn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
		if type(instFn) == "function" then
			local _, _, _, _, _, infoCls, infoSub = instFn(id)
			cls = cls or tonumber(infoCls)
			sub = sub or tonumber(infoSub)
		end
		if (not cls or not sub) and type(_G.GetItemInfo) == "function" then
			local _, _, _, _, _, _, _, _, _, _, _, infoCls, infoSub = _G.GetItemInfo(id)
			cls = cls or tonumber(infoCls)
			sub = sub or tonumber(infoSub)
		end
	end
	local seg = "all"
	if id and MACRO_ORE_IDS[id] then
		seg = "ores"
	elseif cls == 2 or cls == 4 then
		seg = "equipment"
	elseif cls == 0 then
		seg = "consumables"
	elseif cls == 1 or cls == 11 then
		seg = "bags"
	elseif cls == 7 then
		if sub == 9 then
			seg = "herbs"
		elseif sub == 7 then
			seg = "ores"
		elseif sub == 12 and not (id and MACRO_ENCHANT_RODS[id]) then
			seg = "enchanting"
		end
	end
	if id and cls then
		putMacroItemSeg(id, seg)
	end
	return seg
end

local function decodeLatestEntry(rest, metaUpdatedAt, metaSource)
	local f1, f2, f3, f4, f5, f6 = string.match(rest, "^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,%s]*)")
	if f1 == nil then return nil end
	local minB = decodeBase32(f1)
	local mkt = decodeBase32(f2)
	local hist = decodeBase32(f3)
	local qty = decodeBase32(f4)
	local numA = decodeBase32(f5)
	local tsDelta = decodeBase32(f6)
	local baseAt = finiteNumber(metaUpdatedAt) or 0
	return {
		minBuyout = (minB > 0 and qty > 0) and minB or nil,
		marketValue = mkt > 0 and mkt or nil,
		historical = hist > 0 and hist or nil,
		qty = qty,
		numAuctions = numA,
		updatedAt = (baseAt > 0) and math.max(0, baseAt - tsDelta) or 0,
		source = metaSource,
	}
end

local parseSnapshotLatestChunk, queryRawSnapshotLatestItem
do
	local sbyte = string.byte
	local sfind = string.find
	local smatch = string.match
	local sgmatch = string.gmatch
	local ssub = string.sub
	local mmax = math.max

	local function hasLatestBoundary(chunk, pos)
		if pos == 1 then return true end
		local prev = sbyte(chunk, pos - 1)
		if prev == 59 or prev == 10 or prev == 13 then -- ';', '\n', '\r'
			return true
		end
		if prev == 32 or prev == 9 then -- ' ', '\t'
			local p = pos - 2
			while p >= 1 do
				local ch = sbyte(chunk, p)
				if ch == 59 or ch == 10 or ch == 13 then
					return true
				end
				if ch ~= 32 and ch ~= 9 then
					return false
				end
				p = p - 1
			end
			return true
		end
		return false
	end

	parseSnapshotLatestChunk = function(chunk, items, metaUpdatedAt, metaSource)
		if type(chunk) ~= "string" or chunk == "" then return end
		local baseAt = finiteNumber(metaUpdatedAt) or 0
		for pos, idStr, f1, f2, f3, f4, f5, f6 in sgmatch(
			chunk,
			"()(%d+):([^,;\r\n]*),([^,;\r\n]*),([^,;\r\n]*),([^,;\r\n]*),([^,;\r\n]*),([^,;\r\n%s]*)"
		) do
			if hasLatestBoundary(chunk, pos) then
				local id = tonumber(idStr)
				if id and id > 0 then
					local minB = decodeBase32(f1)
					local mkt = decodeBase32(f2)
					local hist = decodeBase32(f3)
					local qty = decodeBase32(f4)
					local numA = decodeBase32(f5)
					local tsDelta = decodeBase32(f6)
					items[id] = {
						minBuyout = (minB > 0 and qty > 0) and minB or nil,
						marketValue = mkt > 0 and mkt or nil,
						historical = hist > 0 and hist or nil,
						qty = qty,
						numAuctions = numA,
						updatedAt = (baseAt > 0) and mmax(0, baseAt - tsDelta) or 0,
						source = metaSource,
					}
				end
			end
		end
	end

	queryRawSnapshotLatestItem = function(raw, id)
		local chunks = raw and raw.latestChunks
		if not chunks or #chunks == 0 then return nil, nil end
		local idStr = tostring(id)
		local headToken = idStr .. ":"
		local headLen = #headToken
		local semiToken = ";" .. headToken
		local matchedRest = nil
		for i = #chunks, 1, -1 do
			local chunk = chunks[i]
			if type(chunk) == "string" and chunk ~= "" then
				local lastEnd = nil
				-- 1. Exact start-of-chunk match (with optional leading whitespace)
				local firstNonWS = 1
				local b1 = sbyte(chunk, 1)
				if b1 == 32 or b1 == 9 or b1 == 10 or b1 == 13 then
					local _, wsEnd = sfind(chunk, "^[%s]+")
					if wsEnd then firstNonWS = wsEnd + 1 end
				end
				if ssub(chunk, firstNonWS, firstNonWS + headLen - 1) == headToken then
					lastEnd = firstNonWS + headLen - 1
				end
				-- 2. Exact ";<id>:" plain C scan (never false-matches trailing digits like 12345 vs 45)
				local pos = 1
				while true do
					local _, e = sfind(chunk, semiToken, pos, true)
					if not e then break end
					lastEnd = e
					pos = e + 1
				end
				-- 3. Fallback for newline- or whitespace-padded chunks
				if sfind(chunk, "\n", 1, true) ~= nil
					or sfind(chunk, "\r", 1, true) ~= nil
					or sfind(chunk, "; ", 1, true) ~= nil
					or sfind(chunk, ";\t", 1, true) ~= nil then
					local altPos = 1
					while true do
						local s, e = sfind(chunk, headToken, altPos, true)
						if not s then break end
						if s > 1 and (not lastEnd or e > lastEnd) and hasLatestBoundary(chunk, s) then
							lastEnd = e
						end
						altPos = e + 1
					end
				end
				if lastEnd then
					matchedRest = smatch(chunk, "^([^;\r\n]*)", lastEnd + 1)
					break
				end
			end
		end
		if not matchedRest then return nil, nil end
		local meta = raw.meta
		local metaUpdatedAt = (meta and meta.updatedAt) or 0
		local metaSource = (meta and meta.source ~= "" and meta.source) or "snapshot"
		local rec = decodeLatestEntry(matchedRest, metaUpdatedAt, metaSource)
		if not rec then return nil, nil end
		local isListed = (rec.qty == nil or rec.qty > 0)
		local liveMin = (isListed and rec.minBuyout and rec.minBuyout > 0) and rec.minBuyout or nil
		return liveMin, rec
	end
end

local function ensureHeat24Index(raw)
	if raw.heat24Index then return raw.heat24Index end
	local idx = {}
	local chunks = raw.heat24Chunks
	if chunks then
		for i = 1, #chunks do
			local chunk = chunks[i]
			if type(chunk) == "string" and chunk ~= "" then
				for entry in string.gmatch(chunk, "([^;\r\n]+)") do
					local idStr, rest = string.match(entry, "^%s*(%d+):(.*)$")
					local id = idStr and tonumber(idStr)
					if id and id > 0 and rest and rest ~= "" then
						idx[id] = rest
					end
				end
			end
		end
	end
	raw.heat24Index = idx
	return idx
end

local function parseHeat24Entry(rest, metaUpdatedAt, metaSource)
	local pipePos = string.find(rest, "|", 1, true)
	local headStr = pipePos and string.sub(rest, 1, pipePos - 1) or rest
	local hoursStr = pipePos and string.sub(rest, pipePos + 1) or ""
	local medS, avgS, avgQtyS, cvS, sampS, bbSlotS, bbPS, bsSlotS, bsPS, avgAucS =
		string.match(headStr, "^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,%s]*)")
	if medS == nil then
		medS, avgS, avgQtyS, cvS, sampS, bbSlotS, bbPS, bsSlotS, bsPS =
			string.match(headStr, "^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,%s]*)")
	end
	if medS == nil then return nil end
	local bbSlot = finiteNumber(tonumber(bbSlotS))
	local bestBuy = nil
	if bbSlot and bbSlot >= 0 and bbSlot <= 167 and bbSlot == math.floor(bbSlot) then
		local bbPrice = decodeBase32(bbPS)
		if bbPrice > 0 then
			bestBuy = {
				dow = math.floor(bbSlot / 24) + 1,
				hour = bbSlot % 24,
				price = bbPrice,
				isHeaderSlot = true,
				isSyntheticDow = false,
				hasDow = true,
			}
		end
	end
	local bsSlot = finiteNumber(tonumber(bsSlotS))
	local bestSell = nil
	if bsSlot and bsSlot >= 0 and bsSlot <= 167 and bsSlot == math.floor(bsSlot) then
		local bsPrice = decodeBase32(bsPS)
		if bsPrice > 0 then
			bestSell = {
				dow = math.floor(bsSlot / 24) + 1,
				hour = bsSlot % 24,
				price = bsPrice,
				isHeaderSlot = true,
				isSyntheticDow = false,
				hasDow = true,
			}
		end
	end
	local hourly = {}
	if hoursStr ~= "" then
		local idx = 0
		local pos = 1
		local len = #hoursStr
		while idx <= 23 do
			local comma = string.find(hoursStr, ",", pos, true)
			local tok
			if comma then
				tok = string.sub(hoursStr, pos, comma - 1)
				pos = comma + 1
			else
				tok = string.sub(hoursStr, pos, len)
			end
			if tok ~= "" then
				local v = decodeBase32(tok)
				if v > 0 then
					hourly[idx] = v
				end
			end
			if not comma then break end
			idx = idx + 1
		end
	end
	local avgQ = decodeBase32(avgQtyS)
	local avgA = (avgAucS and avgAucS ~= "") and decodeBase32(avgAucS) or avgQ
	return {
		hourly = hourly,
		medianPrice = decodeBase32(medS),
		avgPrice = decodeBase32(avgS),
		avgQty = avgQ,
		avgAuctions = avgA,
		cvPct = decodeBase32(cvS),
		totalSamples = decodeBase32(sampS),
		bestBuy = bestBuy,
		bestSell = bestSell,
		updatedAt = metaUpdatedAt,
		source = metaSource,
	}
end

local function getDecodedHeat24(raw, id)
	if not raw or not raw.heat24Chunks or #raw.heat24Chunks == 0 then return nil end
	local decoded = raw.heat24Decoded
	if not decoded then
		decoded = {}
		raw.heat24Decoded = decoded
	end
	local base = decoded[id]
	if base ~= nil then
		return base ~= false and base or nil
	end
	local idx = ensureHeat24Index(raw)
	local rest = idx[id]
	if not rest or rest == "" then
		decoded[id] = false
		return nil
	end
	local meta = raw.meta
	local metaUpdatedAt = (meta and meta.updatedAt) or 0
	local metaSource = (meta and meta.source ~= "" and meta.source) or "snapshot"
	base = parseHeat24Entry(rest, metaUpdatedAt, metaSource)
	if base and meta then
		if meta.tz then base.tz = meta.tz end
		if type(meta.tzOffsetMin) == "number" then base.tzOffsetMin = meta.tzOffsetMin end
	end
	decoded[id] = base or false
	return base
end

do
	local function ensureHistIndex(raw, chunksKey, indexKey)
		if raw[indexKey] then return raw[indexKey] end
		local idx = {}
		local chunks = raw[chunksKey]
		if chunks then
			for i = 1, #chunks do
				local chunk = chunks[i]
				if type(chunk) == "string" and chunk ~= "" then
					for entry in string.gmatch(chunk, "([^;\r\n]+)") do
						local idStr, rest = string.match(entry, "^%s*(%d+):(.*)$")
						local id = idStr and tonumber(idStr)
						if id and id > 0 and rest and rest ~= "" then
							idx[id] = rest
						end
					end
				end
			end
		end
		raw[indexKey] = idx
		return idx
	end

	local function parseHistSeriesEntry(rest, maxSlots, startKey, metaUpdatedAt, allowZero)
		local comma = string.find(rest, ",", 1, true)
		if not comma then return nil end
		local startTok = string.sub(rest, 1, comma - 1)
		if startTok == "" then return nil end
		local startBucket = decodeBase32(startTok)
		if not startBucket or startBucket <= 0 then return nil end
		local prices = {}
		local count = 0
		local pos = comma + 1
		local len = #rest
		local idx = 0
		while idx < maxSlots do
			local nextComma = string.find(rest, ",", pos, true)
			local tok
			if nextComma then
				tok = string.sub(rest, pos, nextComma - 1)
				pos = nextComma + 1
			else
				tok = string.sub(rest, pos, len)
			end
			if tok ~= "" then
				local v = decodeBase32(tok)
				if (allowZero and v >= 0) or (not allowZero and v > 0) then
					prices[startBucket + idx] = v
					count = count + 1
				end
			end
			if not nextComma then break end
			idx = idx + 1
		end
		if count == 0 then return nil end
		return {
			[startKey] = startBucket,
			prices = prices,
			qtys = allowZero and prices or nil,
			updatedAt = metaUpdatedAt,
		}
	end

	local function getDecodedHistSeries(itemID, econOverride, chunksKey, indexKey, decodedKey, maxSlots, startKey, allowZero)
		if ns.IsLocalSnapshotSuppressed() then return nil end
		local id = validItemID(itemID)
		if not id then return nil end
		local econKey = resolveSnapshotEconomyKey(econOverride)
		if not econKey then return nil end
		local raw = findSnapshotRaw(econKey)
		local chunks = raw and raw[chunksKey]
		if not raw or not chunks or #chunks == 0 then return nil end

		local decoded = raw[decodedKey]
		if not decoded then
			decoded = {}
			raw[decodedKey] = decoded
		end
		local cached = decoded[id]
		if cached ~= nil then
			return cached ~= false and cached or nil
		end
		local idx = ensureHistIndex(raw, chunksKey, indexKey)
		local rest = idx[id]
		if not rest or rest == "" then
			decoded[id] = false
			return nil
		end
		local meta = raw.meta
		local metaUpdatedAt = (meta and meta.updatedAt) or 0
		local parsed = parseHistSeriesEntry(rest, maxSlots, startKey, metaUpdatedAt, allowZero)
		decoded[id] = parsed or false
		return parsed
	end

	local function hasSnapshotHistKind(econOverride, chunksKey, countField)
		if ns.IsLocalSnapshotSuppressed() then return false end
		local econKey = resolveSnapshotEconomyKey(econOverride)
		if not econKey then return false end
		local raw = findSnapshotRaw(econKey)
		if not raw then return false end
		local chunks = raw[chunksKey]
		if type(chunks) == "table" and #chunks > 0 then return true end
		local meta = raw.meta
		if type(meta) == "table" and (tonumber(meta[countField]) or 0) > 0 then return true end
		return false
	end

	function ns.Pricing.HasSnapshotHist24(econOverride)
		return hasSnapshotHistKind(econOverride, "hist24Chunks", "hist24Count")
	end

	function ns.Pricing.HasSnapshotHist7d(econOverride)
		return hasSnapshotHistKind(econOverride, "hist7dChunks", "hist7dCount")
	end

	function ns.Pricing.GetItemSnapshotHist24(itemID, econOverride)
		return getDecodedHistSeries(itemID, econOverride, "hist24Chunks", "hist24Index", "hist24Decoded", 24, "startHour", false)
	end

	function ns.Pricing.GetItemSnapshotHist7d(itemID, econOverride)
		return getDecodedHistSeries(itemID, econOverride, "hist7dChunks", "hist7dIndex", "hist7dDecoded", 8, "startDay", false)
	end

	function ns.Pricing.GetItemSnapshotQty24(itemID, econOverride)
		return getDecodedHistSeries(itemID, econOverride, "qty24Chunks", "qty24Index", "qty24Decoded", 24, "startHour", true)
	end

	function ns.Pricing.GetItemSnapshotQty7d(itemID, econOverride)
		return getDecodedHistSeries(itemID, econOverride, "qty7dChunks", "qty7dIndex", "qty7dDecoded", 8, "startDay", true)
	end

	function ns.Pricing.GetItemHistoricalPriceAt(itemID, epochSec, econOverride)
		if ns.IsLocalSnapshotSuppressed() then return nil, nil end
		local id = validItemID(itemID)
		if not id then return nil, nil end
		local ts = finiteNumber(epochSec)
		if not ts or ts <= 0 then return nil, nil end
		local epochHour = math.floor(ts / 3600)
		local h24 = ns.Pricing.GetItemSnapshotHist24(id, econOverride)
		if h24 and type(h24.prices) == "table" then
			local p24 = h24.prices[epochHour]
			if type(p24) == "number" and p24 > 0 then
				return p24, "hist24"
			end
		end
		local h7 = ns.Pricing.GetItemSnapshotHist7d(id, econOverride)
		if h7 and type(h7.prices) == "table" then
			local refTs = finiteNumber(h7.updatedAt)
			if not refTs or refTs <= 0 then
				refTs = h24 and finiteNumber(h24.updatedAt) or nil
			end
			if not refTs or refTs <= 0 then
				refTs = (time and finiteNumber(time())) or (os and os.time and finiteNumber(os.time())) or 0
			end
			local refDay = math.floor(refTs / 86400)
			local epochDay = math.floor(ts / 86400)
			local inHist24Window = (h24 ~= nil and type(h24.startHour) == "number"
				and epochHour >= h24.startHour and epochHour <= h24.startHour + 23)
			-- Only return hist7d for strictly completed prior UTC days (< refDay) so today's
			-- MAX(ts) / LATEST never leaks into earlier hours, and never leak a prior day's
			-- closing price backward into an earlier gap hour covered by hist24.
			if epochDay < refDay and (not inHist24Window or (epochHour % 24) == 23) then
				local p7 = h7.prices[epochDay]
				if type(p7) == "number" and p7 > 0 then
					return p7, "hist7d"
				end
			end
		end
		return nil, nil
	end
end

local function getParsedSnapshotLatest(econKey)
	local raw, resolvedKey = findSnapshotRaw(econKey)
	if not raw then return nil, nil end
	local cached = ns.snapshotParsed[resolvedKey]
	if cached then
		snapshotCacheCtl.touchOrder(snapshotCacheCtl.parsedOrder, resolvedKey)
		return cached, resolvedKey
	end

	local meta = raw.meta
	local metaUpdatedAt = (meta and meta.updatedAt) or 0
	local metaSource = (meta and meta.source ~= "" and meta.source) or "snapshot"

	local items = {}
	local chunks = raw.latestChunks
	if chunks then
		for i = 1, #chunks do
			parseSnapshotLatestChunk(chunks[i], items, metaUpdatedAt, metaSource)
		end
	end

	local parsed = {
		meta = meta,
		items = items,
	}
	ns.snapshotParsed[resolvedKey] = parsed
	snapshotCacheCtl.touchOrder(snapshotCacheCtl.parsedOrder, resolvedKey)
	snapshotCacheCtl.evictColdEconomies(resolvedKey)
	return parsed, resolvedKey
end

function ns.QueryLocalSnapshot(itemID, econOverride, field)
	if ns.IsLocalSnapshotSuppressed() then return nil, nil end
	if not readable(itemID) then return nil, nil end
	local id = tonumber(itemID)
	if not id or id <= 0 then return nil, nil end
	local econKey = resolveSnapshotEconomyKey(econOverride)
	if not econKey then return nil, nil end
	local parsed = getParsedSnapshotLatest(econKey)
	local rec = parsed and parsed.items and parsed.items[id]
	if not rec then return nil, nil end
	local isListed = (rec.qty == nil or rec.qty > 0)
	local liveMin = (isListed and rec.minBuyout and rec.minBuyout > 0) and rec.minBuyout or nil
	if field == "minBuyout" then
		return liveMin, rec
	end
	local price = liveMin
		or ((rec.marketValue and rec.marketValue > 0) and rec.marketValue
		or ((rec.historical and rec.historical > 0) and rec.historical or nil))
	return price, rec
end

function ns.Pricing.GetItemSnapshotLatest(itemID, econOverride, field)
	local val, rec = ns.QueryLocalSnapshot(itemID, econOverride, field)
	if field == "minBuyout" then
		return val, rec
	end
	return rec, val
end

local RULESET_META = {
	normal = { label = "Normal", rank = 1 },
	pvp = { label = "PvP", rank = 2 },
	rp = { label = "RP", rank = 3 },
	roleplay = { label = "RP", rank = 3 },
	rppvp = { label = "RPPvP", rank = 4 },
	["rp-pvp"] = { label = "RPPvP", rank = 4 },
	["roleplay pvp"] = { label = "RPPvP", rank = 4 },
	hardcore = { label = "Hardcore", rank = 5 },
	hc = { label = "Hardcore", rank = 5 },
}

local FACTION_META = {
	horde = { label = "Horde", rank = 1 },
	alliance = { label = "Alliance", rank = 2 },
	blackwater = { label = "Blackwater", rank = 3 },
}

local function parseEconomyHouseInfo(econKey)
	local rsPart, facPart = string.match(tostring(econKey or ""), "^(.-)%-([^%-]+)$")
	if not rsPart then
		return tostring(econKey or ""), "Other", 99, 9
	end
	local rsInfo = RULESET_META[rsPart:lower()]
	local facInfo = FACTION_META[facPart:lower()]
	return (rsInfo and rsInfo.label) or rsPart,
		(facInfo and facInfo.label) or facPart,
		(rsInfo and rsInfo.rank) or 99,
		(facInfo and facInfo.rank) or 9
end

function ns.Pricing.GetAllAuctionHousesForItem(itemID, homeEconOverride)
	if ns.IsLocalSnapshotSuppressed() then return nil end
	local id = validItemID(itemID)
	if not id then return nil end
	ns.EnsureSnapshotsLoaded()

	local homeEcon = resolveSnapshotEconomyKey(homeEconOverride)
	local homeLower = homeEcon and homeEcon:lower() or nil
	local curEpoch = ns.priceCacheEpoch or 0
	local curRev = ns.priceItemRevision or 0
	if allAuctionHousesCache.epoch ~= curEpoch
		or allAuctionHousesCache.rev ~= curRev
		or allAuctionHousesCache.rawRef ~= ns.snapshotRaw then
		allAuctionHousesCache.epoch = curEpoch
		allAuctionHousesCache.rev = curRev
		allAuctionHousesCache.rawRef = ns.snapshotRaw
		allAuctionHousesCache.entries = {}
		allAuctionHousesCache.count = 0
	end
	local cacheKey = tostring(id) .. ":" .. (homeLower or "")
	local cachedRes = allAuctionHousesCache.entries[cacheKey]
	if cachedRes ~= nil then
		return cachedRes
	end

	local rows = {}
	local rowByLower = {}
	local homeMin = nil
	local homeRow = nil

	for ek, raw in pairs(ns.snapshotRaw) do
		if type(ek) == "string" and ek ~= "" and type(raw) == "table"
			and ((raw.latestChunks and #raw.latestChunks > 0) or raw.meta ~= nil) then
			local ekLower = ek:lower()
			local isHome = (homeLower ~= nil and ekLower == homeLower)
			local liveMin, rec
			if isHome or (ns.snapshotParsed and ns.snapshotParsed[ek]) then
				liveMin, rec = ns.QueryLocalSnapshot(id, ek, "minBuyout")
			else
				liveMin, rec = queryRawSnapshotLatestItem(raw, id)
			end
			local qty = (rec and tonumber(rec.qty)) or 0
			local isListed = (qty > 0 and liveMin ~= nil and liveMin > 0)
			local minB = isListed and liveMin or nil
			local mktV = (isListed and rec and rec.marketValue and rec.marketValue > 0) and rec.marketValue or nil
			local numA = (isListed and rec and tonumber(rec.numAuctions)) or 0
			local updatedAt = (rec and rec.updatedAt) or (raw.meta and raw.meta.updatedAt) or nil
			local rsLabel, facLabel, rsRank, facRank = parseEconomyHouseInfo(ek)
			local candidate = {
				economy = ek,
				ruleset = rsLabel,
				faction = facLabel,
				rulesetRank = rsRank,
				factionRank = facRank,
				isHome = isHome,
				listed = isListed,
				minBuyout = minB,
				marketValue = mktV,
				qty = isListed and qty or 0,
				numAuctions = numA,
				updatedAt = updatedAt,
				diffPct = nil,
			}
			local prevIdx = rowByLower[ekLower]
			if not prevIdx then
				local idx = #rows + 1
				rows[idx] = candidate
				rowByLower[ekLower] = idx
			else
				local prev = rows[prevIdx]
				local replace = false
				if candidate.listed ~= prev.listed then
					replace = candidate.listed
				elseif (candidate.updatedAt or 0) ~= (prev.updatedAt or 0) then
					replace = (candidate.updatedAt or 0) > (prev.updatedAt or 0)
				else
					local candCanon = (ns.ECONOMY_BY_KEY and ns.ECONOMY_BY_KEY[ek] ~= nil) and true or false
					local prevCanon = (ns.ECONOMY_BY_KEY and ns.ECONOMY_BY_KEY[prev.economy] ~= nil) and true or false
					if candCanon ~= prevCanon then
						replace = candCanon
					else
						replace = ek < prev.economy
					end
				end
				if replace then
					rows[prevIdx] = candidate
				end
			end
		end
	end

	for i = 1, #rows do
		if rows[i].isHome then
			homeRow = rows[i]
			homeMin = homeRow.minBuyout
			break
		end
	end

	local canHome = ns.GetCanonicalItemPrice and ns.GetCanonicalItemPrice(id, homeEcon) or nil
	if canHome and homeRow then
		if canHome.isAbsent or (canHome.listed ~= nil and canHome.listed <= 0) then
			homeRow.listed = false
			homeRow.minBuyout = nil
			homeRow.qty = 0
			if canHome.timestamp and canHome.timestamp > 0 then
				homeRow.updatedAt = canHome.timestamp
			end
			homeMin = nil
		elseif canHome.price and canHome.price > 0 and (canHome.listed == nil or canHome.listed > 0) then
			homeRow.listed = true
			homeRow.minBuyout = canHome.price
			if canHome.listed ~= nil then
				homeRow.qty = canHome.listed
			end
			if canHome.timestamp and canHome.timestamp > 0 then
				homeRow.updatedAt = canHome.timestamp
			end
			homeMin = canHome.price
		end
	end

	table.sort(rows, function(a, b)
		if a.rulesetRank ~= b.rulesetRank then return a.rulesetRank < b.rulesetRank end
		if a.factionRank ~= b.factionRank then return a.factionRank < b.factionRank end
		return a.economy < b.economy
	end)

	local listedHouses, totalQty = 0, 0
	local lowest, highest = nil, nil
	for i = 1, #rows do
		local row = rows[i]
		if row.listed and row.minBuyout and row.minBuyout > 0 then
			listedHouses = listedHouses + 1
			totalQty = totalQty + row.qty
			if homeMin and homeMin > 0 then
				row.diffPct = ((row.minBuyout - homeMin) / homeMin) * 100
			end
			if not lowest or row.minBuyout < lowest.minBuyout then
				lowest = row
			end
			if not highest or row.minBuyout > highest.minBuyout then
				highest = row
			end
		end
	end

	local result = {
		homeEcon = homeEcon,
		homeMin = homeMin,
		totalHouses = #rows,
		listedHouses = listedHouses,
		totalQty = totalQty,
		lowest = lowest,
		highest = highest,
		rows = rows,
	}
	if allAuctionHousesCache.count >= 256 then
		allAuctionHousesCache.entries = {}
		allAuctionHousesCache.count = 0
	end
	allAuctionHousesCache.entries[cacheKey] = result
	allAuctionHousesCache.count = allAuctionHousesCache.count + 1
	return result
end

local function extractTimestamps(liveRec, snapRec, poolScanAt)
	local liveAt = 0
	if readable(liveRec) and type(liveRec) == "table" then
		local rAt = finiteNumber(liveRec.at)
		if rAt and rAt > 0 then
			liveAt = rAt
		else
			local rUp = finiteNumber(liveRec.updatedAt)
			if rUp and rUp > 0 then
				liveAt = rUp
			else
				local pAt = finiteNumber(poolScanAt)
				if pAt and pAt > 0 then
					liveAt = pAt
				end
			end
		end
	end
	local now = (type(time) == "function" and time()) or 0
	local liveIsRecent = (liveAt > 0 and now > 0 and (now - liveAt) <= RECENT_LIVE_AH_SECONDS)
	local snapAt = (readable(snapRec) and type(snapRec) == "table" and finiteNumber(snapRec.updatedAt)) or 0
	return liveAt, liveIsRecent, snapAt
end

function ns.Pricing.GetItemLiveSupply(itemID, econOverride)
	local id = validItemID(itemID)
	if not id then return nil end
	local econKey = resolveSnapshotEconomyKey(econOverride)
	if not econKey then return nil end
	local liveVal, liveRec, livePoolAt = nil, nil, nil
	if type(ns.QueryLiveAH) == "function" then
		liveVal, liveRec, livePoolAt = ns.QueryLiveAH(id, econKey)
	end
	local snapVal, snapRec = ns.QueryLocalSnapshot(id, econKey)
	local liveAt, liveIsRecent, snapAt = extractTimestamps(liveRec, snapRec, livePoolAt)
	if liveRec and liveRec.absent and liveIsRecent then
		if snapRec and snapAt > liveAt then
			local q = finiteNumber(snapRec.qty) or 0
			return {
				qty = q,
				posts = finiteNumber(snapRec.numAuctions),
				source = "Snapshot",
				updatedAt = snapAt,
				isAbsent = (q <= 0),
			}
		end
		return {
			qty = 0,
			posts = 0,
			source = "Not listed",
			updatedAt = liveAt,
			isAbsent = true,
		}
	end
	if snapRec and (not liveVal or snapAt > liveAt) then
		local q = finiteNumber(snapRec.qty) or 0
		return {
			qty = q,
			posts = finiteNumber(snapRec.numAuctions),
			source = "Snapshot",
			updatedAt = snapAt,
			isAbsent = (q <= 0),
		}
	end
	if liveVal or (liveRec and finiteNumber(liveRec.qty) ~= nil) then
		local q = finiteNumber(liveRec and liveRec.qty) or 0
		return {
			qty = q,
			posts = nil,
			source = liveIsRecent and "Live AH" or "Saved AH",
			updatedAt = liveAt,
			isAbsent = (q <= 0),
		}
	end
	return nil
end

ns.GetAllAuctionHousesForItem = ns.Pricing.GetAllAuctionHousesForItem

local function getSnapshotMetaRaw(econOverride)
	if ns.IsLocalSnapshotSuppressed() then return nil end
	local econKey = resolveSnapshotEconomyKey(econOverride)
	if not econKey then return nil end
	local raw = findSnapshotRaw(econKey)
	return raw and raw.meta or nil
end

ns.Pricing.GetSnapshotMetaRaw = getSnapshotMetaRaw

function ns.Pricing.GetSnapshotSystemMeta()
	if ns.snapshotSystem == nil then
		ns.EnsureSnapshotsLoaded()
	end
	return ns.snapshotSystem
end

function ns.Pricing.GetSnapshotMeta(econOverride, readOnly)
	if ns.IsLocalSnapshotSuppressed() then return nil end
	local m = getSnapshotMetaRaw(econOverride)
	if not m then return nil end
	if readOnly == true then return m end
	return {
		updatedAt = m.updatedAt,
		source = m.source,
		windowDays = m.windowDays,
		itemCount = m.itemCount,
		heatmapCount = m.heatmapCount,
		hist24Count = m.hist24Count or 0,
		hist7dCount = m.hist7dCount or 0,
		qty24Count = m.qty24Count or 0,
		qty7dCount = m.qty7dCount or 0,
		depthCount = m.depthCount or 0,
		velocityCount = m.velocityCount or 0,
		velocityObsHours = m.velocityObsHours or 0,
		velocityTotalHours = (type(m.velocityTotalHoursX10) == "number" and m.velocityTotalHoursX10 > 0)
			and (m.velocityTotalHoursX10 / 10) or nil,
		velocityTruncated = (m.velocityTruncated == true),
	}
end

function ns.Pricing.IsSnapshotFresh(econOverride, maxAgeSec)
	if ns.IsLocalSnapshotSuppressed() then return false, nil, nil end
	local econKey = resolveSnapshotEconomyKey(econOverride)
	if not econKey then return false, nil, nil end
	local meta = getSnapshotMetaRaw(econKey)
	if not meta or type(meta.updatedAt) ~= "number" or meta.updatedAt <= 0 then
		return false, nil, meta
	end
	local now = (type(time) == "function" and time()) or 0
	if now <= 0 then
		return false, nil, meta
	end
	local ageSec = math.max(0, now - meta.updatedAt)
	local limit = (type(maxAgeSec) == "number" and maxAgeSec > 0) and maxAgeSec or SNAPSHOT_FRESH_SECONDS
	return ageSec <= limit, ageSec, meta
end

local function ensureDepthIndex(raw)
	if raw.depthIndex then return raw.depthIndex end
	local idx = {}
	local chunks = raw.depthChunks
	if chunks then
		for i = 1, #chunks do
			local chunk = chunks[i]
			if type(chunk) == "string" and chunk ~= "" then
				for entry in string.gmatch(chunk, "([^;\r\n]+)") do
					local idStr, payload = string.match(entry, "^%s*(%d+):(.*)$")
					local id = idStr and tonumber(idStr)
					if id and id > 0 and payload and payload ~= "" then
						idx[id] = payload
					end
				end
			end
		end
	end
	raw.depthIndex = idx
	return idx
end

do
	local function getItemSnapshotDepthRaw(itemID, econOverride)
		if ns.IsLocalSnapshotSuppressed() then return nil end
		local id = validItemID(itemID)
		if not id then return nil end
		local econKey = resolveSnapshotEconomyKey(econOverride)
		if not econKey then return nil end
		local raw = findSnapshotRaw(econKey)
		if not raw or not raw.depthChunks or #raw.depthChunks == 0 then return nil end

		local decoded = raw.depthDecoded
		if not decoded then
			decoded = {}
			raw.depthDecoded = decoded
		end
		local tiers = decoded[id]
		if tiers == nil then
			local idx = ensureDepthIndex(raw)
			local payload = idx[id]
			if not payload or payload == "" then
				decoded[id] = false
				return nil
			end
			local parsedTiers = {}
			local needsSort = false
			local prevPrice = 0
			for seg in string.gmatch(payload, "([^|]+)") do
				local pS, qS = string.match(seg, "^%s*([^,]+),([^,%s]+)")
				if pS and qS then
					local p = decodeBase32(pS)
					local q = decodeBase32(qS)
					if p > 0 and q > 0 then
						if p < prevPrice then needsSort = true end
						prevPrice = p
						parsedTiers[#parsedTiers + 1] = { price = p, qty = q }
					end
				end
			end
			if #parsedTiers == 0 then
				decoded[id] = false
				return nil
			end
			if needsSort then
				table.sort(parsedTiers, function(a, b) return a.price < b.price end)
			end
			decoded[id] = parsedTiers
			tiers = parsedTiers
		end
		if tiers == false then return nil end
		return tiers
	end

	ns.Pricing.GetItemSnapshotDepthRaw = getItemSnapshotDepthRaw

	function ns.Pricing.GetItemSnapshotDepth(itemID, econOverride, readOnly)
		local tiers = getItemSnapshotDepthRaw(itemID, econOverride)
		if not tiers then return nil end
		if readOnly == true then return tiers end
		local out = {}
		for i = 1, #tiers do
			out[i] = { price = tiers[i].price, qty = tiers[i].qty }
		end
		return out
	end
end

local function ensureVelocityParsed(raw)
	if raw.velocityParsed then return raw.velocityParsed end
	local parsed = {}
	local chunks = raw.velocityChunks
	local meta = raw.meta
	local metaUpdatedAt = (meta and meta.updatedAt) or 0
	local metaSource = (meta and meta.source ~= "" and meta.source) or "snapshot"
	if chunks then
		for i = 1, #chunks do
			local chunk = chunks[i]
			if type(chunk) == "string" and chunk ~= "" then
				for entry in string.gmatch(chunk, "([^;\r\n]+)") do
					local idStr, rest = string.match(entry, "^%s*(%d+):(.*)$")
					local id = idStr and tonumber(idStr)
					if id and id > 0 and rest then
						local f1, f2, f3, f4, tail = string.match(rest, "^([^,]*),([^,]*),([^,]*),([^,%s]*)(.*)$")
						if f1 ~= nil and f1 ~= "" then
							local estX1000 = decodeBase32(f1)
							local obsHours = decodeBase32(f2)
							local conf = decodeBase32(f3)
							local raw7d = decodeBase32(f4)
							local f5, f6, f7
							if tail and tail ~= "" then
								f5, f6, f7 = string.match(tail, "^,([^,]*),([^,]*),([^,%s]*)")
							end
							local flags = (f7 and f7 ~= "") and decodeBase32(f7) or 0
							local isCommodity = (flags % 2) == 1
							local isNewItem = (math.floor(flags / 2) % 2) == 1
							local has24h = (math.floor(flags / 4) % 2) == 1
							local est24hSold = (has24h and f5 and f5 ~= "") and (decodeBase32(f5) / 1000) or nil
							local denomHours = (f6 and f6 ~= "") and (decodeBase32(f6) / 10) or nil
							if denomHours and denomHours <= 0 then denomHours = nil end
							local estDailySold = estX1000 / 1000
							local estSold = denomHours and ((estDailySold * denomHours) / 24) or nil
							parsed[id] = {
								estDailySold = estDailySold,
								obsHours = obsHours,
								confidence = conf,
								raw7d = raw7d,
								est24hSold = est24hSold,
								denomHours = denomHours,
								estSold = estSold,
								flags = flags,
								isCommodity = isCommodity,
								isNewItem = isNewItem,
								has24h = has24h,
								updatedAt = metaUpdatedAt,
								source = metaSource,
							}
						end
					end
				end
			end
		end
	end
	raw.velocityParsed = parsed
	return parsed
end

local function getItemSnapshotVelocityRaw(itemID, econOverride)
	if ns.IsLocalSnapshotSuppressed() then return nil end
	local id = validItemID(itemID)
	if not id then return nil end
	local econKey = resolveSnapshotEconomyKey(econOverride)
	if not econKey then return nil end
	local raw = findSnapshotRaw(econKey)
	if not raw or not raw.velocityChunks or #raw.velocityChunks == 0 then return nil end
	local parsed = ensureVelocityParsed(raw)
	return parsed[id]
end

ns.Pricing.GetItemSnapshotVelocityRaw = getItemSnapshotVelocityRaw

function ns.Pricing.GetItemSnapshotVelocity(itemID, econOverride, readOnly)
	if ns.IsLocalSnapshotSuppressed() then return nil end
	local rec = getItemSnapshotVelocityRaw(itemID, econOverride)
	if not rec then return nil end
	if readOnly == true then return rec end
	return {
		estDailySold = rec.estDailySold,
		obsHours = rec.obsHours,
		confidence = rec.confidence,
		raw7d = rec.raw7d,
		est24hSold = rec.est24hSold,
		denomHours = rec.denomHours,
		estSold = rec.estSold,
		flags = rec.flags,
		isCommodity = rec.isCommodity,
		isNewItem = rec.isNewItem,
		has24h = rec.has24h,
		updatedAt = rec.updatedAt,
		source = rec.source,
	}
end
ns.Pricing._defaultGetItemSnapshotVelocity = ns.Pricing.GetItemSnapshotVelocity

local function resolveClockSpec(tzSpec)
	if type(tzSpec) == "string" then
		local low = tzSpec:lower()
		if low == "utc" or low == "gmt" then return true, 0 end
		return false, nil
	elseif type(tzSpec) == "table" then
		if type(tzSpec.tzOffsetMin) == "number" then
			return true, tzSpec.tzOffsetMin
		end
		if type(tzSpec.tz) == "string" then
			local low = tzSpec.tz:lower()
			if low == "utc" or low == "gmt" then return true, 0 end
		end
	end
	return false, nil
end

local function localDowHour(ts, tzSpec)
	local useUtc, offsetMin = resolveClockSpec(tzSpec)
	local fn = date or (os and os.date)
	if useUtc then
		local effTs = ts
		if effTs == nil then
			effTs = (type(time) == "function" and time()) or (os and os.time and os.time()) or nil
		end
		if type(effTs) == "number" then
			local shifted = effTs + ((offsetMin or 0) * 60)
			if type(fn) == "function" then
				local ok, t = pcall(fn, "!*t", shifted)
				if ok and type(t) == "table" and type(t.wday) == "number" and type(t.hour) == "number" then
					return ((t.wday + 5) % 7) + 1, t.hour
				end
			end
			local day = math.floor(shifted / 86400)
			return ((day + 3) % 7) + 1, math.floor((shifted % 86400) / 3600)
		end
		if type(fn) == "function" then
			local ok, t = pcall(fn, "!*t")
			if ok and type(t) == "table" and type(t.wday) == "number" and type(t.hour) == "number" then
				return ((t.wday + 5) % 7) + 1, t.hour
			end
		end
		return 1, 12
	end
	if type(fn) == "function" then
		local ok, t
		if ts ~= nil then
			ok, t = pcall(fn, "*t", ts)
		else
			ok, t = pcall(fn, "*t")
		end
		if ok and type(t) == "table" and type(t.wday) == "number" and type(t.hour) == "number" then
			-- Lua wday: Sun=1, Mon=2..Sat=7 -> ISO Mon=1..Sun=7
			return ((t.wday + 5) % 7) + 1, t.hour
		end
	end
	if type(ts) == "number" then
		local day = math.floor(ts / 86400)
		return ((day + 3) % 7) + 1, math.floor((ts % 86400) / 3600)
	end
	return 1, 12
end

function ns.Pricing.ResolveDowHour(ts, tzSpec)
	return localDowHour(ts, tzSpec)
end

local function collectLiveScanOverlay(itemID, econKey, minTs, tzSpec, snapshotsOnly, preReadSnapArr)
	local db = ns.GetDB and ns.GetDB()
	if not readable(db) or type(db) ~= "table" then return nil, 0, 0 end
	local bySlot, byHour, seenTs = nil, nil, nil
	local maxTs, count = 0, 0
	local function addSample(ts, price, qty)
		ts = demandNumber(ts)
		price = demandNumber(price)
		if not ts or ts <= minTs or not price or price <= 0 then return end
		if seenTs and seenTs[ts] then return end
		if not seenTs then seenTs = {} end
		seenTs[ts] = true
		qty = demandNumber(qty) or 0
		local dow, hour = localDowHour(ts, tzSpec)
		local slot = (dow - 1) * 24 + hour
		if not bySlot then
			bySlot = {}
			byHour = {}
		end
		local s = bySlot[slot]
		if not s then
			bySlot[slot] = { dow = dow, hour = hour, sumP = price, sumQ = qty, minP = price, n = 1 }
		else
			s.sumP = s.sumP + price
			s.sumQ = s.sumQ + qty
			if price < s.minP then s.minP = price end
			s.n = s.n + 1
		end
		local h = byHour[hour]
		if not h then
			byHour[hour] = { sumP = price, n = 1, latestAt = ts, latestDow = dow }
		else
			h.sumP = h.sumP + price
			h.n = h.n + 1
			if ts >= h.latestAt then h.latestAt = ts; h.latestDow = dow end
		end
		if ts > maxTs then maxTs = ts end
		count = count + 1
	end

	local snapArr = nil
	if preReadSnapArr ~= false then
		if preReadSnapArr ~= nil then
			snapArr = preReadSnapArr
		else
			local snapsRoot = readable(db.ahSnapshots) and type(db.ahSnapshots) == "table" and db.ahSnapshots
			local econSnaps = snapsRoot and readable(snapsRoot[econKey]) and type(snapsRoot[econKey]) == "table" and snapsRoot[econKey]
			local snapRaw = econSnaps and econSnaps[itemID]
			snapArr = (ns.MarketScan and ns.MarketScan.ReadSnapshots and ns.MarketScan.ReadSnapshots(snapRaw))
				or (readable(snapRaw) and type(snapRaw) == "table" and snapRaw or nil)
		end
	end
	if snapArr then
		for i = 1, #snapArr - 2, 3 do
			addSample(snapArr[i], snapArr[i + 1], snapArr[i + 2])
		end
	end

	if not snapshotsOnly then
		local pricesRoot = readable(db.ahPrices) and type(db.ahPrices) == "table" and db.ahPrices
		local econPrices = pricesRoot and readable(pricesRoot[econKey]) and type(pricesRoot[econKey]) == "table" and pricesRoot[econKey]
		local priceRec = econPrices and readable(econPrices[itemID]) and type(econPrices[itemID]) == "table" and econPrices[itemID]
		if priceRec and readable(priceRec.absent) and not priceRec.absent then
			addSample(priceRec.at, priceRec.price, priceRec.qty)
		end
	end

	if not bySlot then return nil, 0, 0 end
	return { bySlot = bySlot, byHour = byHour }, maxTs, count
end

function ns.Pricing.GetItemHeatStrip24h(itemID, econOverride)
	if ns.IsLocalSnapshotSuppressed() then return nil end
	local id = validItemID(itemID)
	if not id then return nil end
	local econKey = resolveSnapshotEconomyKey(econOverride)
	if not econKey then return nil end
	local raw, resolvedKey = findSnapshotRaw(econKey)
	if not raw then return nil end
	local base = getDecodedHeat24(raw, id)
	if not base then return nil end

	local db = ns.GetDB and ns.GetDB()
	if type(db) ~= "table" or not readable(db) then
		return base
	end
	local liveEcon = resolvedKey or econKey
	local snapsRoot = db.ahSnapshots
	local econSnaps = (type(snapsRoot) == "table" and readable(snapsRoot)) and snapsRoot[liveEcon] or nil
	local snapRaw = (type(econSnaps) == "table" and readable(econSnaps)) and econSnaps[id] or nil
	local packedSnap = (type(snapRaw) == "string" and readable(snapRaw) and snapRaw:sub(1, 3) == "v1:") and snapRaw or nil

	local baseUpdatedAt = base.updatedAt or 0
	local pricesRoot = db.ahPrices
	local econPrices = (type(pricesRoot) == "table" and readable(pricesRoot)) and pricesRoot[liveEcon] or nil
	local priceRec = (type(econPrices) == "table" and readable(econPrices)) and econPrices[id] or nil
	local priceRecAt, priceRecVal = nil, nil
	if type(priceRec) == "table" and readable(priceRec) and readable(priceRec.absent) and not priceRec.absent then
		local at = priceRec.at
		if type(at) == "number" and at > baseUpdatedAt and readable(at) and at == at and at < math.huge then
			local pv = demandNumber(priceRec.price)
			if pv and pv > 0 then
				priceRecAt = at
				priceRecVal = pv
			end
		end
	end

	local oCache = raw.heat24OverlayCache
	local cached = oCache and oCache[id]
	local snapArr, snapLen = nil, 0
	local firstSnapTs, lastSnapTs, lastSnapVal = nil, nil, nil
	if packedSnap then
		if cached
			and cached.baseUpdatedAt == baseUpdatedAt
			and cached.snapRaw == packedSnap
			and cached.priceRecAt == priceRecAt
			and cached.priceRecVal == priceRecVal then
			return cached.result
		end
	else
		if type(snapRaw) == "table" and readable(snapRaw) then
			snapArr = snapRaw
			snapLen = #snapArr
		end
		if snapLen < 3 and not priceRecAt then
			return base
		end
		if snapLen >= 3 then
			local lastIdx = math.floor((snapLen - 3) / 3) * 3 + 1
			firstSnapTs = demandNumber(snapArr[1])
			lastSnapTs = demandNumber(snapArr[lastIdx])
			lastSnapVal = demandNumber(snapArr[lastIdx + 1])
		end
		if cached
			and cached.baseUpdatedAt == baseUpdatedAt
			and cached.snapRaw == nil
			and cached.snapArr == snapArr
			and cached.snapLen == snapLen
			and cached.firstSnapTs == firstSnapTs
			and cached.lastSnapTs == lastSnapTs
			and cached.lastSnapVal == lastSnapVal
			and cached.priceRecAt == priceRecAt
			and cached.priceRecVal == priceRecVal then
			return cached.result
		end
	end

	local preReadSnap = nil
	if not packedSnap then
		preReadSnap = snapArr or false
	end
	local overlay, maxTs, liveCount = collectLiveScanOverlay(
		id, liveEcon, baseUpdatedAt, raw.meta, false, preReadSnap)
	local result
	if not overlay then
		result = base
	else
		local hourlyCopy = {}
		if type(base.hourly) == "table" then
			for h = 0, 23 do
				if base.hourly[h] ~= nil then
					hourlyCopy[h] = base.hourly[h]
				end
			end
		end
		for hr, rec in pairs(overlay.byHour) do
			local liveP = math.floor((rec.sumP / rec.n) + 0.5)
			hourlyCopy[hr] = liveP
		end
		local vals = {}
		local sumP = 0
		local minH, minP = nil, nil
		local maxH, maxP = nil, nil
		for h = 0, 23 do
			local v = hourlyCopy[h]
			if type(v) == "number" and v > 0 then
				vals[#vals + 1] = v
				sumP = sumP + v
				if minP == nil or v < minP then
					minH, minP = h, v
				end
				if maxP == nil or v > maxP then
					maxH, maxP = h, v
				end
			end
		end
		local avgP = (#vals > 0) and math.floor((sumP / #vals) + 0.5) or base.avgPrice
		local medP = base.medianPrice
		local mdStrip = ns.MarketDefense
		local stripNorm = nil
		if #vals > 0 and mdStrip and type(mdStrip.NormalizeSeriesInto) == "function" then
			stripNorm = ns.Pricing._heatNormOut
			if not stripNorm then
				stripNorm = {}
				ns.Pricing._heatNormOut = stripNorm
			end
			mdStrip.NormalizeSeriesInto(stripNorm, vals, #vals, false, false)
			if stripNorm.bodyMid and stripNorm.bodyMid > 0 then
				medP = stripNorm.bodyMid
			end
			if (stripNorm.upperWicks or 0) > 0 or (stripNorm.lowerWicks or 0) > 0 then
				local loF = stripNorm.lowerFence or 1
				local hiF = stripNorm.upperFence or math.huge
				local winSum = 0
				for i = 1, #vals do
					local vi = vals[i]
					if vi < loF then vi = loF elseif vi > hiF then vi = hiF end
					winSum = winSum + vi
				end
				avgP = math.floor((winSum / #vals) + 0.5)
			end
		elseif #vals > 0 then
			table.sort(vals)
			if #vals % 2 == 1 then
				medP = vals[(#vals + 1) / 2]
			else
				local mid = #vals / 2
				medP = math.floor(math.sqrt(vals[mid] * vals[mid + 1]) + 0.5)
			end
		end
		local cvPct = 0
		if #vals > 1 and avgP and avgP > 0 then
			local loF = (stripNorm and ((stripNorm.upperWicks or 0) > 0 or (stripNorm.lowerWicks or 0) > 0)) and (stripNorm.lowerFence or 1) or nil
			local hiF = (stripNorm and ((stripNorm.upperWicks or 0) > 0 or (stripNorm.lowerWicks or 0) > 0)) and (stripNorm.upperFence or math.huge) or nil
			local sumSq = 0
			for i = 1, #vals do
				local vi = vals[i]
				if loF and vi < loF then vi = loF elseif hiF and vi > hiF then vi = hiF end
				local d = vi - avgP
				sumSq = sumSq + d * d
			end
			local stdDev = math.sqrt(sumSq / #vals)
			cvPct = math.floor((stdDev / avgP) * 100 + 0.5)
		elseif #vals == 0 then
			cvPct = base.cvPct or 0
		end
		local bestBuy = nil
		if minH ~= nil then
			local ov = overlay.byHour[minH]
			if ov then
				bestBuy = { dow = ov.latestDow, hour = minH, price = minP, isSyntheticDow = false, hasDow = true }
			elseif type(base.bestBuy) == "table" and base.bestBuy.hour == minH
				and not overlay.byHour[base.bestBuy.hour] and base.bestBuy.dow then
				bestBuy = { dow = base.bestBuy.dow, hour = minH, price = minP, isHeaderSlot = true, isSyntheticDow = false, hasDow = true }
			else
				bestBuy = { dow = 1, hour = minH, price = minP, isSyntheticDow = true, is24hFallback = true, hasDow = false }
			end
		end
		if type(base.bestBuy) == "table" and base.bestBuy.dow and base.bestBuy.hour ~= nil
			and type(base.bestBuy.price) == "number" and base.bestBuy.price > 0
			and not overlay.byHour[base.bestBuy.hour]
			and (not bestBuy or base.bestBuy.price < bestBuy.price) then
			bestBuy = { dow = base.bestBuy.dow, hour = base.bestBuy.hour, price = base.bestBuy.price, isHeaderSlot = true, isSyntheticDow = false, hasDow = true }
		end
		local bestSell = nil
		if maxH ~= nil then
			local ov = overlay.byHour[maxH]
			if ov then
				bestSell = { dow = ov.latestDow, hour = maxH, price = maxP, isSyntheticDow = false, hasDow = true }
			elseif type(base.bestSell) == "table" and base.bestSell.hour == maxH
				and not overlay.byHour[base.bestSell.hour] and base.bestSell.dow then
				bestSell = { dow = base.bestSell.dow, hour = maxH, price = maxP, isHeaderSlot = true, isSyntheticDow = false, hasDow = true }
			else
				bestSell = { dow = 1, hour = maxH, price = maxP, isSyntheticDow = true, is24hFallback = true, hasDow = false }
			end
		end
		if type(base.bestSell) == "table" and base.bestSell.dow and base.bestSell.hour ~= nil
			and type(base.bestSell.price) == "number" and base.bestSell.price > 0
			and not overlay.byHour[base.bestSell.hour]
			and (not bestSell or base.bestSell.price > bestSell.price) then
			bestSell = { dow = base.bestSell.dow, hour = base.bestSell.hour, price = base.bestSell.price, isHeaderSlot = true, isSyntheticDow = false, hasDow = true }
		end
		result = {
			hourly = hourlyCopy,
			medianPrice = medP,
			avgPrice = avgP,
			avgQty = base.avgQty,
			avgAuctions = base.avgAuctions,
			cvPct = cvPct,
			totalSamples = (base.totalSamples or 0) + liveCount,
			bestBuy = bestBuy,
			bestSell = bestSell,
			updatedAt = math.max(baseUpdatedAt, maxTs),
			source = base.source,
			tz = base.tz,
			tzOffsetMin = base.tzOffsetMin,
			hasLiveOverlay = true,
			liveUpdatedAt = maxTs,
		}
	end

	if not oCache then
		oCache = {}
		raw.heat24OverlayCache = oCache
	end
	oCache[id] = {
		baseUpdatedAt = baseUpdatedAt,
		snapRaw = packedSnap,
		snapArr = snapArr,
		snapLen = snapLen,
		firstSnapTs = firstSnapTs,
		lastSnapTs = lastSnapTs,
		lastSnapVal = lastSnapVal,
		priceRecAt = priceRecAt,
		priceRecVal = priceRecVal,
		result = result,
	}
	return result
end


local function round1Decimal(x)
	if type(x) ~= "number" or x ~= x then return 0 end
	local r
	if x >= 0 then
		r = math.floor(x * 10 + 0.5) / 10
	else
		r = math.ceil(x * 10 - 0.5) / 10
	end
	if r == 0 then return 0 end
	return r
end

local function ensureHeat7x24Index(raw)
	if raw.heat7x24Index then return raw.heat7x24Index end
	local idx = {}
	local chunks = raw.heat7x24Chunks
	if chunks then
		for i = 1, #chunks do
			local chunk = chunks[i]
			if type(chunk) == "string" and chunk ~= "" then
				for entry in string.gmatch(chunk, "([^;\r\n]+)") do
					local idStr, payload = string.match(entry, "^%s*(%d+):(.*)$")
					local id = idStr and tonumber(idStr)
					if id and id > 0 and payload and payload ~= "" then
						idx[id] = payload
					end
				end
			end
		end
	end
	raw.heat7x24Index = idx
	return idx
end

local function finalizeHeatmapGrid(cells, meta, id, resolvedKey, liveUpdatedAt)
	local dailyAcc = {}
	local hourlyAcc = {}
	local allPrices = {}
	local allWeights = {}
	local totalW = 0
	local totalSamples = 0
	local sumPriceW = 0
	local sumQtyW = 0
	local sumAucW = 0
	local anyStacked = false
	local overallMin = nil
	local overallMax = nil
	local populatedCount = 0

	for dow = 1, 7 do
		local row = cells[dow]
		for hour = 0, 23 do
			local cell = row[hour]
			if cell and cell.avgPrice and cell.avgPrice > 0 then
				local avgP = cell.avgPrice
				local minP = (cell.minPrice and cell.minPrice > 0) and cell.minPrice or avgP
				local avgQ = cell.avgQty or 0
				local avgA = (cell.avgAuctions ~= nil) and cell.avgAuctions or avgQ
				if avgA ~= avgQ then anyStacked = true end
				local samples = cell.samples or 0
				local w = (samples > 0) and samples or 1

				populatedCount = populatedCount + 1
				allPrices[populatedCount] = avgP
				allWeights[populatedCount] = w
				totalW = totalW + w
				totalSamples = totalSamples + samples
				sumPriceW = sumPriceW + avgP * w
				sumQtyW = sumQtyW + avgQ * w
				sumAucW = sumAucW + avgA * w
				if not overallMin or minP < overallMin then overallMin = minP end
				if not overallMax or avgP > overallMax then overallMax = avgP end

				local da = dailyAcc[dow]
				if not da then
					dailyAcc[dow] = { sumP = avgP * w, sumQ = avgQ * w, sumA = avgA * w, w = w, minP = minP, samples = samples }
				else
					da.sumP = da.sumP + avgP * w
					da.sumQ = da.sumQ + avgQ * w
					da.sumA = da.sumA + avgA * w
					da.w = da.w + w
					if minP < da.minP then da.minP = minP end
					da.samples = da.samples + samples
				end

				local ha = hourlyAcc[hour]
				if not ha then
					hourlyAcc[hour] = { sumP = avgP * w, sumQ = avgQ * w, sumA = avgA * w, w = w, minP = minP, samples = samples }
				else
					ha.sumP = ha.sumP + avgP * w
					ha.sumQ = ha.sumQ + avgQ * w
					ha.sumA = ha.sumA + avgA * w
					ha.w = ha.w + w
					if minP < ha.minP then ha.minP = minP end
					ha.samples = ha.samples + samples
				end
			end
		end
	end

	if populatedCount == 0 then return nil end

	local overallAvg = math.floor((sumPriceW / totalW) + 0.5)
	local overallQty = math.floor((sumQtyW / totalW) + 0.5)
	local overallAuc = math.floor((sumAucW / totalW) + 0.5)
	if overallAuc ~= overallQty then anyStacked = true end

	local mdHeat = ns.MarketDefense
	local hmNorm = nil
	local medianPrice
	if mdHeat and type(mdHeat.NormalizeSeriesInto) == "function" then
		hmNorm = ns.Pricing._heatNormOut
		if not hmNorm then
			hmNorm = {}
			ns.Pricing._heatNormOut = hmNorm
		end
		mdHeat.NormalizeSeriesInto(hmNorm, allPrices, populatedCount, false, false)
		medianPrice = hmNorm.bodyMid or allPrices[1]
		if ((hmNorm.upperWicks or 0) > 0 or (hmNorm.lowerWicks or 0) > 0) and totalW > 0 then
			local loF = hmNorm.lowerFence or 1
			local hiF = hmNorm.upperFence or math.huge
			local winSumW = 0
			for i = 1, populatedCount do
				local pi = allPrices[i]
				if pi < loF then pi = loF elseif pi > hiF then pi = hiF end
				winSumW = winSumW + pi * allWeights[i]
			end
			overallAvg = math.floor((winSumW / totalW) + 0.5)
		end
	else
		table.sort(allPrices)
		if populatedCount % 2 == 1 then
			medianPrice = allPrices[(populatedCount + 1) / 2]
		else
			local mid = populatedCount / 2
			medianPrice = math.floor(math.sqrt(allPrices[mid] * allPrices[mid + 1]) + 0.5)
		end
	end

	local cvPct = 0
	if populatedCount > 1 and overallAvg > 0 and totalW > 0 then
		local hasWicks = (hmNorm ~= nil and ((hmNorm.upperWicks or 0) > 0 or (hmNorm.lowerWicks or 0) > 0))
		local loF = hasWicks and (hmNorm.lowerFence or 1) or nil
		local hiF = hasWicks and (hmNorm.upperFence or math.huge) or nil
		local sumSqW = 0
		for i = 1, populatedCount do
			local pi = allPrices[i]
			if loF and pi < loF then pi = loF elseif hiF and pi > hiF then pi = hiF end
			local d = pi - overallAvg
			sumSqW = sumSqW + allWeights[i] * d * d
		end
		local stdDev = math.sqrt(sumSqW / totalW)
		cvPct = math.floor((stdDev / overallAvg) * 100 + 0.5)
	end

	local bestBuy = nil
	local bestSell = nil
	for dow = 1, 7 do
		local row = cells[dow]
		for hour = 0, 23 do
			local cell = row[hour]
			if cell then
				cell.pctVsAvg = (overallAvg > 0) and round1Decimal(((cell.avgPrice - overallAvg) / overallAvg) * 100) or 0
				if not bestBuy
					or cell.avgPrice < bestBuy.avgPrice
					or (cell.avgPrice == bestBuy.avgPrice and cell.minPrice < bestBuy.minPrice) then
					bestBuy = {
						dow = dow,
						hour = hour,
						avgPrice = cell.avgPrice,
						minPrice = cell.minPrice,
						pctVsAvg = cell.pctVsAvg,
					}
				end
				if not bestSell
					or cell.avgPrice > bestSell.avgPrice
					or (cell.avgPrice == bestSell.avgPrice and cell.minPrice > bestSell.minPrice) then
					bestSell = {
						dow = dow,
						hour = hour,
						avgPrice = cell.avgPrice,
						minPrice = cell.minPrice,
						pctVsAvg = cell.pctVsAvg,
					}
				end
			end
		end
	end

	local daily = {}
	for dow = 1, 7 do
		local da = dailyAcc[dow]
		if da then
			daily[dow] = {
				avgPrice = math.floor((da.sumP / da.w) + 0.5),
				minPrice = da.minP,
				avgQty = math.floor((da.sumQ / da.w) + 0.5),
				avgAuctions = math.floor((da.sumA / da.w) + 0.5),
				samples = da.samples,
			}
		end
	end

	local hourly = {}
	for hour = 0, 23 do
		local ha = hourlyAcc[hour]
		if ha then
			hourly[hour] = {
				avgPrice = math.floor((ha.sumP / ha.w) + 0.5),
				minPrice = ha.minP,
				avgQty = math.floor((ha.sumQ / ha.w) + 0.5),
				avgAuctions = math.floor((ha.sumA / ha.w) + 0.5),
				samples = ha.samples,
			}
		end
	end

	local baseUpdatedAt = (meta and meta.updatedAt) or 0
	local res = {
		itemID = id,
		economy = resolvedKey,
		updatedAt = (liveUpdatedAt and liveUpdatedAt > baseUpdatedAt) and liveUpdatedAt or baseUpdatedAt,
		source = (meta and meta.source ~= "" and meta.source) or "snapshot",
		windowDays = (meta and meta.windowDays) or 30,
		tz = meta and meta.tz or nil,
		tzOffsetMin = (meta and type(meta.tzOffsetMin) == "number") and meta.tzOffsetMin or nil,
		cells = cells,
		daily = daily,
		hourly = hourly,
		overall = {
			avgPrice = overallAvg,
			medianPrice = medianPrice,
			minPrice = overallMin,
			maxPrice = overallMax,
			avgQty = overallQty,
			avgAuctions = overallAuc,
			isStacked = anyStacked,
			totalSamples = totalSamples,
			cvPct = cvPct,
		},
		bestBuy = bestBuy,
		bestSell = bestSell,
	}
	if liveUpdatedAt and liveUpdatedAt > 0 then
		res.hasLiveOverlay = true
		res.liveUpdatedAt = liveUpdatedAt
	end
	return res
end

local function buildHeat24FallbackGrid(strip, meta, id, resolvedKey)
	if type(strip) ~= "table" or type(strip.hourly) ~= "table" then return nil end
	local cells = { {}, {}, {}, {}, {}, {}, {} }
	local populatedHours = 0
	local avgQty = strip.avgQty or 0
	local avgAuctions = (strip.avgAuctions ~= nil) and strip.avgAuctions or avgQty
	for hour = 0, 23 do
		local p = strip.hourly[hour]
		if type(p) == "number" and p > 0 then
			populatedHours = populatedHours + 1
			for dow = 1, 7 do
				cells[dow][hour] = {
					avgPrice = p,
					minPrice = p,
					avgQty = avgQty,
					avgAuctions = avgAuctions,
					samples = 1,
					pctVsAvg = 0,
					is24hFallback = true,
				}
			end
		end
	end
	if populatedHours == 0 then return nil end

	local res = finalizeHeatmapGrid(cells, meta, id, resolvedKey, nil)
	if not res then return nil end
	res.is24hFallback = true
	res.fallbackKind = "heat24"
	if strip.source and strip.source ~= "" then
		res.source = strip.source
	end
	if strip.updatedAt and strip.updatedAt > (res.updatedAt or 0) then
		res.updatedAt = strip.updatedAt
	end
	if strip.totalSamples and strip.totalSamples > 0 then
		res.overall.totalSamples = strip.totalSamples
	end
	if strip.cvPct ~= nil then
		res.overall.cvPct = strip.cvPct
	end
	local overallAvg = res.overall.avgPrice or 0
	if type(strip.bestBuy) == "table" and strip.bestBuy.dow and strip.bestBuy.hour ~= nil
		and type(strip.bestBuy.price) == "number" and strip.bestBuy.price > 0 then
		res.bestBuy = {
			dow = strip.bestBuy.dow,
			hour = strip.bestBuy.hour,
			avgPrice = strip.bestBuy.price,
			minPrice = strip.bestBuy.price,
			pctVsAvg = (overallAvg > 0) and round1Decimal(((strip.bestBuy.price - overallAvg) / overallAvg) * 100) or 0,
			isHeaderSlot = true,
			isSyntheticDow = false,
			hasDow = true,
		}
	elseif res.bestBuy then
		res.bestBuy.isSyntheticDow = true
		res.bestBuy.is24hFallback = true
		res.bestBuy.hasDow = false
	end
	if type(strip.bestSell) == "table" and strip.bestSell.dow and strip.bestSell.hour ~= nil
		and type(strip.bestSell.price) == "number" and strip.bestSell.price > 0 then
		res.bestSell = {
			dow = strip.bestSell.dow,
			hour = strip.bestSell.hour,
			avgPrice = strip.bestSell.price,
			minPrice = strip.bestSell.price,
			pctVsAvg = (overallAvg > 0) and round1Decimal(((strip.bestSell.price - overallAvg) / overallAvg) * 100) or 0,
			isHeaderSlot = true,
			isSyntheticDow = false,
			hasDow = true,
		}
	elseif res.bestSell then
		res.bestSell.isSyntheticDow = true
		res.bestSell.is24hFallback = true
		res.bestSell.hasDow = false
	end
	return res
end

function ns.Pricing.GetItemHeatmap(itemID, econOverride)
	if ns.IsLocalSnapshotSuppressed() then return nil end
	local id = validItemID(itemID)
	if not id then return nil end
	local econKey = resolveSnapshotEconomyKey(econOverride)
	if not econKey then return nil end
	local raw, resolvedKey = findSnapshotRaw(econKey)
	local activeKey = resolvedKey or econKey

	local base = nil
	if raw then
		local econCache = ns.snapshotHeatmapCache[resolvedKey]
		local cachedMiss = false
		if econCache then
			snapshotCacheCtl.touchOrder(snapshotCacheCtl.heatmapEconOrder, resolvedKey)
			local hit = econCache[id]
			if hit ~= nil then
				if hit == false then
					cachedMiss = true
				else
					base = hit
					snapshotCacheCtl.touchHeatmapHit(econCache, id)
				end
			end
		else
			econCache = {}
			ns.snapshotHeatmapCache[resolvedKey] = econCache
			snapshotCacheCtl.touchOrder(snapshotCacheCtl.heatmapEconOrder, resolvedKey)
			snapshotCacheCtl.evictColdEconomies(resolvedKey)
		end

		if not base and not cachedMiss then
			local idx = ensureHeat7x24Index(raw)
			local payload = idx[id]
			if payload and payload ~= "" then
				local cells = { {}, {}, {}, {}, {}, {}, {} }
				for seg in string.gmatch(payload, "([^|]+)") do
					local slotStr, avgS, minS, qtyS, nS, aucS = string.match(seg, "^%s*(%d+)=([^,]*),([^,]*),([^,]*),([^,]*),([^,%s]*)")
					if slotStr == nil then
						slotStr, avgS, minS, qtyS, nS = string.match(seg, "^%s*(%d+)=([^,]*),([^,]*),([^,]*),([^,%s]*)")
					end
					local slot = slotStr and tonumber(slotStr)
					if slot and slot >= 0 and slot <= 167 then
						local avgP = decodeBase32(avgS)
						if avgP > 0 then
							local minP = (minS ~= "" and decodeBase32(minS)) or avgP
							if minP <= 0 then minP = avgP end
							local avgQ = decodeBase32(qtyS)
							local avgA = (aucS and aucS ~= "") and decodeBase32(aucS) or avgQ
							local samples = decodeBase32(nS)
							local dow = math.floor(slot / 24) + 1
							local hour = slot % 24
							cells[dow][hour] = {
								avgPrice = avgP,
								minPrice = minP,
								avgQty = avgQ,
								avgAuctions = avgA,
								samples = samples,
								pctVsAvg = 0,
							}
						end
					end
				end
				base = finalizeHeatmapGrid(cells, raw.meta, id, resolvedKey, nil)
			end
			if not base then
				local strip = getDecodedHeat24(raw, id)
				if strip then
					base = buildHeat24FallbackGrid(strip, raw.meta, id, resolvedKey)
				end
			end
			if base then
				snapshotCacheCtl.storeHeatmapHit(econCache, id, base, raw)
			else
				snapshotCacheCtl.storeHeatmapMiss(econCache, id)
			end
		end
	end

	if not base then
		local liveOnly, maxTs = collectLiveScanOverlay(id, activeKey, 0, raw and raw.meta or nil, true)
		if not liveOnly then return nil end
		local cellsLive = { {}, {}, {}, {}, {}, {}, {} }
		for _, obs in pairs(liveOnly.bySlot) do
			cellsLive[obs.dow][obs.hour] = {
				avgPrice = math.floor((obs.sumP / obs.n) + 0.5),
				minPrice = obs.minP,
				avgQty = math.floor((obs.sumQ / obs.n) + 0.5),
				samples = obs.n,
				pctVsAvg = 0,
				liveOverlay = true,
			}
		end
		local liveRes = finalizeHeatmapGrid(cellsLive, raw and raw.meta or nil, id, activeKey, maxTs)
		if liveRes then
			liveRes.source = "live_scan"
			liveRes.fallbackKind = "live_snapshots"
		end
		return liveRes
	end

	local db = ns.GetDB and ns.GetDB()
	if type(db) ~= "table" or not readable(db) then
		return base
	end
	local liveEcon = resolvedKey or econKey
	local snapsRoot = db.ahSnapshots
	local econSnaps = (type(snapsRoot) == "table" and readable(snapsRoot)) and snapsRoot[liveEcon] or nil
	local snapRaw = (type(econSnaps) == "table" and readable(econSnaps)) and econSnaps[id] or nil
	local packedSnap = (type(snapRaw) == "string" and readable(snapRaw) and snapRaw:sub(1, 3) == "v1:") and snapRaw or nil

	local baseUpdatedAt = base.updatedAt or 0
	local pricesRoot = db.ahPrices
	local econPrices = (type(pricesRoot) == "table" and readable(pricesRoot)) and pricesRoot[liveEcon] or nil
	local priceRec = (type(econPrices) == "table" and readable(econPrices)) and econPrices[id] or nil
	local priceRecAt, priceRecVal, priceRecQty = nil, nil, nil
	if type(priceRec) == "table" and readable(priceRec) and readable(priceRec.absent) and not priceRec.absent then
		local at = priceRec.at
		if type(at) == "number" and at > baseUpdatedAt and readable(at) and at == at and at < math.huge then
			local pv = demandNumber(priceRec.price)
			if pv and pv > 0 then
				priceRecAt = at
				priceRecVal = pv
				priceRecQty = demandNumber(priceRec.qty) or 0
			end
		end
	end

	local oCache = raw and raw.heat7x24OverlayCache
	local cached = oCache and oCache[id]
	local snapArr, snapLen = nil, 0
	local firstSnapTs, lastSnapTs, lastSnapVal, lastSnapQty = nil, nil, nil, nil
	if packedSnap then
		if cached
			and cached.base == base
			and cached.baseUpdatedAt == baseUpdatedAt
			and cached.snapRaw == packedSnap
			and cached.priceRecAt == priceRecAt
			and cached.priceRecVal == priceRecVal
			and cached.priceRecQty == priceRecQty then
			return cached.result
		end
	else
		if type(snapRaw) == "table" and readable(snapRaw) then
			snapArr = snapRaw
			snapLen = #snapArr
		end
		if snapLen < 3 and not priceRecAt then
			return base
		end
		if snapLen >= 3 then
			local lastIdx = math.floor((snapLen - 3) / 3) * 3 + 1
			firstSnapTs = demandNumber(snapArr[1])
			lastSnapTs = demandNumber(snapArr[lastIdx])
			lastSnapVal = demandNumber(snapArr[lastIdx + 1])
			lastSnapQty = demandNumber(snapArr[lastIdx + 2])
		end
		if cached
			and cached.base == base
			and cached.baseUpdatedAt == baseUpdatedAt
			and cached.snapRaw == nil
			and cached.snapArr == snapArr
			and cached.snapLen == snapLen
			and cached.firstSnapTs == firstSnapTs
			and cached.lastSnapTs == lastSnapTs
			and cached.lastSnapVal == lastSnapVal
			and cached.lastSnapQty == lastSnapQty
			and cached.priceRecAt == priceRecAt
			and cached.priceRecVal == priceRecVal
			and cached.priceRecQty == priceRecQty then
			return cached.result
		end
	end

	local preReadSnap = nil
	if not packedSnap then
		preReadSnap = snapArr or false
	end
	local overlay, maxTs, liveCount = collectLiveScanOverlay(
		id, liveEcon, baseUpdatedAt, raw and raw.meta or nil, false, preReadSnap)
	local result
	if not overlay then
		result = base
	else
		-- Non-destructive shallow copy of cells (copying every cell so pctVsAvg recalc never mutates cached base)
		local cellsCopy = { {}, {}, {}, {}, {}, {}, {} }
		for dow = 1, 7 do
			local srcRow = base.cells[dow]
			local dstRow = cellsCopy[dow]
			for hour = 0, 23 do
				local c = srcRow[hour]
				if c then
					dstRow[hour] = {
						avgPrice = c.avgPrice,
						minPrice = c.minPrice,
						avgQty = c.avgQty,
						avgAuctions = c.avgAuctions,
						samples = c.samples,
						pctVsAvg = c.pctVsAvg,
						is24hFallback = c.is24hFallback,
					}
				end
			end
		end

		for _, obs in pairs(overlay.bySlot) do
			local dstRow = cellsCopy[obs.dow]
			local cur = dstRow[obs.hour]
			if cur then
				local oldW = (cur.samples and cur.samples > 0) and cur.samples or 1
				local newW = oldW + obs.n
				local oldQty = cur.avgQty or 0
				local oldAuc = cur.avgAuctions
				local newQty = math.floor((oldQty * oldW + obs.sumQ) / newW + 0.5)
				cur.avgPrice = math.floor((cur.avgPrice * oldW + obs.sumP) / newW + 0.5)
				cur.minPrice = math.min(cur.minPrice or cur.avgPrice, obs.minP)
				cur.avgQty = newQty
				if oldAuc ~= nil then
					if newQty == 0 then
						cur.avgAuctions = 0
					elseif oldQty > 0 and oldAuc ~= oldQty then
						cur.avgAuctions = math.max(1, math.floor((oldAuc * (newQty / oldQty)) + 0.5))
					else
						cur.avgAuctions = newQty
					end
				end
				cur.samples = (cur.samples or 0) + obs.n
				cur.liveOverlay = true
			else
				local liveQty = math.floor((obs.sumQ / obs.n) + 0.5)
				dstRow[obs.hour] = {
					avgPrice = math.floor((obs.sumP / obs.n) + 0.5),
					minPrice = obs.minP,
					avgQty = liveQty,
					avgAuctions = liveQty,
					samples = obs.n,
					pctVsAvg = 0,
					liveOverlay = true,
				}
			end
		end

		local merged = finalizeHeatmapGrid(cellsCopy, raw.meta, id, resolvedKey, maxTs)
		if merged and base.is24hFallback then
			merged.is24hFallback = true
			merged.fallbackKind = base.fallbackKind
			if merged.overall then
				local baseSamples = (base.overall and base.overall.totalSamples) or 0
				if baseSamples > 0 then
					merged.overall.totalSamples = baseSamples + (liveCount or 0)
				end
			end
			local mAvg = (merged.overall and merged.overall.avgPrice) or 0
			local bb = merged.bestBuy
			local bbLiveWins = bb ~= nil and cellsCopy[bb.dow] and cellsCopy[bb.dow][bb.hour] and cellsCopy[bb.dow][bb.hour].liveOverlay == true
			if bb then
				if bbLiveWins then
					bb.isSyntheticDow = false
					bb.hasDow = true
				else
					bb.isSyntheticDow = true
					bb.is24hFallback = true
					bb.hasDow = false
				end
			end
			local baseBB = base.bestBuy
			if type(baseBB) == "table" and baseBB.dow and baseBB.hour ~= nil and (baseBB.isHeaderSlot == true or baseBB.isSyntheticDow == false)
				and not overlay.bySlot[(baseBB.dow - 1) * 24 + baseBB.hour] then
				local basePrice = baseBB.avgPrice or baseBB.minPrice or 0
				if basePrice > 0 and (not bb or (not bbLiveWins and basePrice <= bb.avgPrice) or (bbLiveWins and basePrice < bb.avgPrice)) then
					merged.bestBuy = {
						dow = baseBB.dow,
						hour = baseBB.hour,
						avgPrice = basePrice,
						minPrice = baseBB.minPrice or basePrice,
						pctVsAvg = (mAvg > 0) and round1Decimal(((basePrice - mAvg) / mAvg) * 100) or 0,
						isHeaderSlot = true,
						isSyntheticDow = false,
						hasDow = true,
					}
				end
			end
			local bs = merged.bestSell
			local bsLiveWins = bs ~= nil and cellsCopy[bs.dow] and cellsCopy[bs.dow][bs.hour] and cellsCopy[bs.dow][bs.hour].liveOverlay == true
			if bs then
				if bsLiveWins then
					bs.isSyntheticDow = false
					bs.hasDow = true
				else
					bs.isSyntheticDow = true
					bs.is24hFallback = true
					bs.hasDow = false
				end
			end
			local baseBS = base.bestSell
			if type(baseBS) == "table" and baseBS.dow and baseBS.hour ~= nil and (baseBS.isHeaderSlot == true or baseBS.isSyntheticDow == false)
				and not overlay.bySlot[(baseBS.dow - 1) * 24 + baseBS.hour] then
				local basePrice = baseBS.avgPrice or baseBS.minPrice or 0
				if basePrice > 0 and (not bs or (not bsLiveWins and basePrice >= bs.avgPrice) or (bsLiveWins and basePrice > bs.avgPrice)) then
					merged.bestSell = {
						dow = baseBS.dow,
						hour = baseBS.hour,
						avgPrice = basePrice,
						minPrice = baseBS.minPrice or basePrice,
						pctVsAvg = (mAvg > 0) and round1Decimal(((basePrice - mAvg) / mAvg) * 100) or 0,
						isHeaderSlot = true,
						isSyntheticDow = false,
						hasDow = true,
					}
				end
			end
		end
		result = merged
	end

	if raw then
		if not oCache then
			oCache = {}
			raw.heat7x24OverlayCache = oCache
		end
		oCache[id] = {
			base = base,
			baseUpdatedAt = baseUpdatedAt,
			snapRaw = packedSnap,
			snapArr = snapArr,
			snapLen = snapLen,
			firstSnapTs = firstSnapTs,
			lastSnapTs = lastSnapTs,
			lastSnapVal = lastSnapVal,
			lastSnapQty = lastSnapQty,
			priceRecAt = priceRecAt,
			priceRecVal = priceRecVal,
			priceRecQty = priceRecQty,
			result = result,
		}
	end
	return result
end


-- Release cold parsed snapshot caches (7x24 heatmap grids + non-active parsed economies)
-- while keeping compact raw snapshot strings intact for instant on-demand re-parse.
function ns.Pricing.TrimMemory(opts)
	local includeActive = type(opts) == "table" and opts.includeActive == true
	local aggressive = type(opts) == "table" and opts.aggressive == true
	local activeEcon = type(opts) == "table" and opts.activeEconomy or nil
	local activeKey = snapshotCacheCtl.resolveActiveKey(activeEcon)

	local clearedHeatmaps = 0
	if type(ns.snapshotHeatmapCache) == "table" then
		for ek in pairs(ns.snapshotHeatmapCache) do
			ns.snapshotHeatmapCache[ek] = nil
			clearedHeatmaps = clearedHeatmaps + 1
		end
	end
	for i = #snapshotCacheCtl.heatmapEconOrder, 1, -1 do
		snapshotCacheCtl.heatmapEconOrder[i] = nil
	end

	local evictedParsed = 0
	if type(ns.snapshotParsed) == "table" then
		for ek in pairs(ns.snapshotParsed) do
			if includeActive or ek ~= activeKey then
				ns.snapshotParsed[ek] = nil
				snapshotCacheCtl.removeOrder(snapshotCacheCtl.parsedOrder, ek)
				evictedParsed = evictedParsed + 1
			end
		end
	end

	if type(ns.snapshotRaw) == "table" then
		for ek, raw in pairs(ns.snapshotRaw) do
			local isActive = (not includeActive) and (activeKey ~= nil and ek == activeKey)
			snapshotCacheCtl.clearRawDerived(raw, (not isActive) or aggressive)
		end
	end

	crateTooltipMemo = {}
	tooltipCraftMemo = {}
	if includeActive or aggressive or not activeKey then
		resetMultiDemandCache(-1)
		resetMacroItemSegCache()
		clearAllAuctionHousesCache()
		ns.InvalidateReputationOverviewCache()
		if type(ns.InvalidateProfitSpreadCache) == "function" then
			ns.InvalidateProfitSpreadCache()
		end
	else
		for ek, byItem in pairs(multiDemandCache.byEcon) do
			if ek ~= activeKey then
				if type(byItem) == "table" then
					for _, node in pairs(byItem) do
						unlinkMultiDemandNode(node)
					end
				end
				multiDemandCache.byEcon[ek] = nil
			end
		end
	end
	if type(ns.EnforceLiveVendorSellCap) == "function" then
		ns.EnforceLiveVendorSellCap()
	end

	local sellerCompacted = 0
	if aggressive and ns.SellerStats and type(ns.SellerStats.CompactAll) == "function" then
		local ok, n = pcall(ns.SellerStats.CompactAll)
		if ok and type(n) == "number" then
			sellerCompacted = n
		end
	end

	return {
		clearedHeatmaps = clearedHeatmaps,
		evictedParsed = evictedParsed,
		sellerCompacted = sellerCompacted,
		activeEconomy = activeKey,
	}
end

-- Release pricing/segmentation caches populated while Equipment (~13,000 items) was enabled.
function ns.ClearEquipmentPricingCaches()
	local prunedLiveVendorSell = 0
	if type(ns.PruneEquipmentLiveVendorSell) == "function" then
		prunedLiveVendorSell = ns.PruneEquipmentLiveVendorSell() or 0
	end
	local clearedMultiDemand = resetMultiDemandCache(ns.priceCacheEpoch)
	local clearedMacroSeg = resetMacroItemSegCache()
	crateTooltipMemo = {}
	tooltipCraftMemo = {}
	clearAllAuctionHousesCache()
	if type(ns._clearTSMBundleCache) == "function" then
		ns._clearTSMBundleCache()
	end
	ns.InvalidateReputationOverviewCache()
	if type(ns.InvalidateProfitSpreadCache) == "function" then
		ns.InvalidateProfitSpreadCache()
	end
	return {
		clearedMultiDemand = clearedMultiDemand,
		clearedMacroSeg = clearedMacroSeg,
		prunedLiveVendorSell = prunedLiveVendorSell,
	}
end
ns.Pricing.ClearEquipmentPricingCaches = ns.ClearEquipmentPricingCaches

function ns.Pricing.GetPricingCacheStats()
	local lvsCount, lvsCap = 0, 4096
	if type(ns.GetLiveVendorSellCacheStats) == "function" then
		lvsCount, lvsCap = ns.GetLiveVendorSellCacheStats()
	end
	return {
		multiDemandCount = multiDemandCache.count or 0,
		multiDemandCap = multiDemandCache.cap or 4096,
		macroItemSegCount = macroItemSegState.count or 0,
		macroItemSegCap = macroItemSegState.cap or 4096,
		liveVendorSellCount = lvsCount or 0,
		liveVendorSellCap = lvsCap or 4096,
		repOverviewMemoEntries = #(repOverviewMemo.order or {}),
		repOverviewMemoHits = repOverviewMemo.hits or 0,
		repOverviewMemoMisses = repOverviewMemo.misses or 0,
	}
end

local cachedDetectEcon = nil
local cachedDetectFnRefs = nil

function ns.InvalidateEconomyDetectCache()
	cachedDetectEcon = nil
	cachedDetectFnRefs = nil
end

function ns.DetectActiveEconomy()
	local ec = ns._evalCache
	if ec and ec.activeEcon then
		local ae = ec.activeEcon
		return ae[1], ae[2], ae[3], ae[4]
	end
	local ruleFn = C_GameRules and C_GameRules.IsGameRuleActive or nil
	if cachedDetectEcon and cachedDetectFnRefs
		and cachedDetectFnRefs[1] == UnitFactionGroup
		and cachedDetectFnRefs[2] == ruleFn
		and cachedDetectFnRefs[3] == GetRealmName
		and cachedDetectFnRefs[4] == GetCVar then
		if ec then ec.activeEcon = cachedDetectEcon end
		return cachedDetectEcon[1], cachedDetectEcon[2], cachedDetectEcon[3], cachedDetectEcon[4]
	end
	local faction = (UnitFactionGroup and UnitFactionGroup("player")) or "Horde"
	if faction ~= "Alliance" and faction ~= "Horde" then faction = "Horde" end
	local ruleset = nil
	local isHC = false
	if C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule then
		local okHC, hc = pcall(C_GameRules.IsGameRuleActive, Enum.GameRule.HardcoreRuleset)
		local okRP, rp = pcall(C_GameRules.IsGameRuleActive, Enum.GameRule.RPRuleset)
		local okPvP, pvp = pcall(C_GameRules.IsGameRuleActive, Enum.GameRule.PvPRuleset)
		if okHC and hc then
			ruleset = "Hardcore"
			isHC = true
		elseif (okRP and rp) and (okPvP and pvp) then
			ruleset = "Roleplay PvP"
		elseif okRP and rp then
			ruleset = "Roleplay"
		elseif okPvP and pvp then
			ruleset = "PvP"
		else
			ruleset = "Normal"
		end
	end
	local econKey
	if ruleset then
		econKey = ruleset .. "-" .. faction
	else
		local realm = (GetRealmName and GetRealmName()) or "Normal"
		if realm:find("%-Horde$") or realm:find("%-Alliance$") then
			econKey = realm
		else
			econKey = realm .. "-" .. faction
		end
	end
	local portal = (GetCVar and GetCVar("Portal")) or ""
	if portal == "" and GetCurrentRegionName then
		local okR, regName = pcall(GetCurrentRegionName)
		if okR and type(regName) == "string" and regName ~= "" then portal = regName end
	end
	if portal == "" then portal = "EU" end
	if portal == "public-test" then portal = "PTR" end
	portal = portal:upper()
	local regionKey = isHC and ("Forever-HC-" .. portal) or ("Forever-" .. portal)
	local res = { econKey, regionKey, isHC, portal }
	if ec then
		ec.activeEcon = res
	end
	cachedDetectEcon = res
	cachedDetectFnRefs = { UnitFactionGroup, ruleFn, GetRealmName, GetCVar }
	return econKey, regionKey, isHC, portal
end

function ns.NormalizeEconomyKey(key)
	if isPlaceholderEconKey(key) then
		return "auto"
	end
	local canon = canonicalizeSnapshotEconKey(key)
	if ns.ECONOMY_BY_KEY and ns.ECONOMY_BY_KEY[canon] then
		return canon
	end
	return "auto"
end

function ns.CurrentEconomyInfo()
	local ec = ns._evalCache
	local db = ns.GetDB()
	local dbRawKey = db and db.economy
	local rawSelKey = ns.NormalizeEconomyKey(dbRawKey or "auto")
	if db and (dbRawKey == "tsm_alt" or dbRawKey == "region") then
		db.economy = "auto"
	end
	if ec and ec.econInfo and ec.econInfo._rawSelKey == rawSelKey then
		return ec.econInfo
	end
	local selKey = rawSelKey
	local activeEcon, activeRegion, activeHC, portal = ns.DetectActiveEconomy()
	local found, idx = ns.ECONOMIES[1], 1
	for i, e in ipairs(ns.ECONOMIES) do
		if e.key == selKey then
			found, idx = e, i
			break
		end
	end
	selKey = found.key

	local info
	if selKey == "auto" then
		info = {
			_rawSelKey = rawSelKey,
			selectedKey = "auto",
			effectiveKey = activeEcon,
			regionKey = activeRegion,
			isHC = activeHC,
			isActive = true,
			isRegionOnly = false,
			label = activeEcon,
			buttonLabel = "Auto (" .. activeEcon .. ")",
			index = idx,
		}
	else
		local isHC = found.hc and true or false
		local regKey = isHC and ("Forever-HC-" .. portal) or ("Forever-" .. portal)
		info = {
			_rawSelKey = rawSelKey,
			selectedKey = selKey,
			effectiveKey = selKey,
			regionKey = regKey,
			isHC = isHC,
			isActive = (selKey:lower() == activeEcon:lower()),
			isRegionOnly = false,
			label = found.label,
			buttonLabel = found.label,
			index = idx,
		}
	end
	if ec then
		ec.econInfo = info
	end
	return info
end

local function poolScannedAt(ahTable)
	if not readable(ahTable) or type(ahTable) ~= "table" then return 0 end
	local a = finiteNumber(ahTable._scannedAt)
	local b = finiteNumber(ahTable.scannedAt)
	if a and a > 0 and b and b > 0 then return math.max(a, b) end
	if a and a > 0 then return a end
	if b and b > 0 then return b end
	return 0
end

local function normalizeEconOverrideArg(econOverride)
	if econOverride == nil or not readable(econOverride) then return nil end
	local t = type(econOverride)
	if t == "string" then
		if isPlaceholderEconKey(econOverride) then return nil end
		return econOverride
	elseif t == "table" then
		local resolved = resolveEconKeyCore(econOverride)
		if isPlaceholderEconKey(resolved) then return nil end
		return resolved
	end
	return nil
end

local function resolveEconomyForPricing(econOverride)
	local ov = normalizeEconOverrideArg(econOverride)
	if not ov then
		return ns.CurrentEconomyInfo()
	end
	local activeEcon = ns.DetectActiveEconomy()
	local targetKey = canonicalizeSnapshotEconKey(ov)
	local found = ns.ECONOMY_BY_KEY and ns.ECONOMY_BY_KEY[targetKey]
	if not found and type(ns.ECONOMIES) == "table" then
		local lower = targetKey:lower()
		for i = 1, #ns.ECONOMIES do
			local e = ns.ECONOMIES[i]
			if e and e.key and e.key:lower() == lower then
				found = e
				targetKey = e.key
				break
			end
		end
	end
	local isActive = (type(activeEcon) == "string" and activeEcon ~= "" and targetKey:lower() == activeEcon:lower()) or false
	return {
		selectedKey = targetKey,
		effectiveKey = targetKey,
		isActive = isActive,
		label = (found and found.label) or targetKey,
	}
end

local function findLiveAHPool(ahPrices, econKey)
	if not ahPrices or type(econKey) ~= "string" or econKey == "" then return nil end
	local t = ahPrices[econKey]
	if readable(t) and type(t) == "table" then return t end
	local lower = econKey:lower()
	for k, v in pairs(ahPrices) do
		if type(k) == "string" and k:lower() == lower and readable(v) and type(v) == "table" then
			return v
		end
	end
	return nil
end

function ns.QueryLiveAH(itemID, econOverride)
	if not readable(itemID) then return nil, nil, 0 end
	if econOverride ~= nil and not readable(econOverride) then return nil, nil, 0 end
	local db = ns.GetDB()
	local ahPrices = (readable(db) and type(db) == "table" and readable(db.ahPrices) and type(db.ahPrices) == "table") and db.ahPrices or nil
	local econ = resolveEconomyForPricing(econOverride)
	local econKey = econ and readable(econ.effectiveKey) and econ.effectiveKey or nil
	local ahTable = findLiveAHPool(ahPrices, econKey)
	if not ahTable and econ and econ.isActive and readable(ns.ahPrices) and type(ns.ahPrices) == "table" then
		ahTable = ns.ahPrices
	end
	local scanAt = poolScannedAt(ahTable)
	local rec = ahTable and ahTable[itemID]
	if not readable(rec) or type(rec) ~= "table" then return nil, nil, scanAt end
	if readable(rec.absent) and rec.absent == true then return nil, rec, scanAt end
	local p = finiteNumber(rec.price)
	if p and p > 0 then
		return p, rec, scanAt
	end
	return nil, rec, scanAt
end

local tsmBundleCache = { epoch = 0, items = {} }

function ns._clearTSMBundleCache()
	tsmBundleCache.epoch = 0
	tsmBundleCache.items = {}
end

function ns.QueryTSMMarketBundle(itemID)
	if not ns.IsTSMOptInEnabled() then return nil end
	local id = tonumber(itemID)
	if not id or id ~= id or id <= 0 or id == math.huge then return nil end
	id = math.floor(id)
	local epoch = ns.priceCacheEpoch or 0
	if tsmBundleCache.epoch ~= epoch then
		tsmBundleCache.epoch = epoch
		tsmBundleCache.items = {}
	end
	local hit = tsmBundleCache.items[id]
	if hit ~= nil then
		return hit ~= false and hit or nil
	end
	if not ns.IsTSMAvailable() then return nil end
	local api = rawget(_G, "TSM_API")
	if type(api) ~= "table" or type(api.GetCustomPriceValue) ~= "function" then
		tsmBundleCache.items[id] = false
		return nil
	end
	local itemStr = "i:" .. tostring(id)
	local function readVal(expr, roundInt)
		local ok, v = pcall(api.GetCustomPriceValue, expr, itemStr)
		if ok and readable(v) and type(v) == "number" and v == v and v > 0 and v < math.huge then
			return roundInt and math.floor(v + 0.5) or v
		end
		return nil
	end
	local minBuyout = readVal("DBMinBuyout", true)
	local marketValue = readVal("DBMarket", true)
	local historical = readVal("DBHistorical", true)
	local numAuctions = readVal("DBNumAuctions", true)
	local regionSoldPerDay = readVal("DBRegionSoldPerDay", false)
	if not minBuyout and not marketValue and not historical and not numAuctions and not regionSoldPerDay then
		tsmBundleCache.items[id] = false
		return nil
	end
	local bundle = {
		minBuyout = minBuyout,
		marketValue = marketValue,
		historical = historical,
		numAuctions = numAuctions,
		regionSoldPerDay = regionSoldPerDay,
	}
	tsmBundleCache.items[id] = bundle
	return bundle
end

function ns.QueryTSMPrice(itemID)
	local bundle = ns.QueryTSMMarketBundle(itemID)
	if not bundle then return nil, nil, nil end
	if bundle.minBuyout and bundle.minBuyout > 0 then
		return bundle.minBuyout, "TSM (Light)", bundle.numAuctions
	end
	if bundle.marketValue and bundle.marketValue > 0 then
		return bundle.marketValue, "TSM Market", bundle.numAuctions
	end
	return nil, nil, nil
end

local EMPTY_CANONICAL = {}

local function extractSnapListed(snapRec)
	if not snapRec or (snapRec.qty == nil and snapRec.numAuctions == nil) then return nil end
	if snapRec.qty and snapRec.qty > 0 then
		return snapRec.qty
	elseif snapRec.numAuctions and snapRec.numAuctions > 0 then
		return snapRec.numAuctions
	elseif snapRec.qty ~= nil then
		return snapRec.qty
	end
	return nil
end

local function computeCanonicalItemPrice(itemID, econ)
	local mode = ns.GetEffectivePriceSource()
	if not econ or not econ.effectiveKey then
		return EMPTY_CANONICAL
	end

	if not econ.isActive then
		if mode == "tsm" then
			return EMPTY_CANONICAL
		end
		local liveVal, liveRec, livePoolAt = ns.QueryLiveAH(itemID, econ.effectiveKey)
		if mode == "live_ah" then
			local liveAt, liveIsRecent = extractTimestamps(liveRec, nil, livePoolAt)
			local isAbsent = (liveRec and liveRec.absent == true) or false
			local src = liveVal and ((liveIsRecent and "Live AH (" or "Saved AH (") .. econ.label .. ")")
				or (isAbsent and ("Not listed (" .. econ.label .. ")") or nil)
			return {
				price = liveVal,
				source = src,
				listed = isAbsent and 0 or (liveRec and liveRec.qty),
				timestamp = liveAt,
				kind = liveVal and "live" or (isAbsent and "absent" or nil),
				isAbsent = isAbsent,
			}
		elseif mode == "snapshot" then
			local sv, srec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
			local snapAt = (srec and type(srec.updatedAt) == "number" and srec.updatedAt > 0) and srec.updatedAt or 0
			local listed = extractSnapListed(srec)
			return {
				price = sv,
				source = sv and ("Snapshot (" .. econ.label .. ")") or nil,
				listed = listed,
				timestamp = snapAt,
				kind = sv and "snap" or nil,
				isAbsent = false,
			}
		end
		local snapVal, snapRec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
		local liveAt, liveIsRecent, snapAt = extractTimestamps(liveRec, snapRec, livePoolAt)
		local snapLabel = "Snapshot (" .. econ.label .. ")"
		local liveLabel = liveIsRecent and ("Live AH (" .. econ.label .. ")") or ("Saved AH (" .. econ.label .. ")")
		if liveIsRecent and liveRec and liveRec.absent then
			if snapVal and snapAt > liveAt then
				return {
					price = snapVal,
					source = snapLabel,
					listed = extractSnapListed(snapRec),
					timestamp = snapAt,
					kind = "snap",
					isAbsent = false,
				}
			end
			return {
				price = nil,
				source = "Not listed (" .. econ.label .. ")",
				listed = 0,
				timestamp = liveAt,
				kind = "absent",
				isAbsent = true,
			}
		end
		if snapVal and (not liveVal or snapAt > liveAt) then
			return {
				price = snapVal,
				source = snapLabel,
				listed = extractSnapListed(snapRec),
				timestamp = snapAt,
				kind = "snap",
				isAbsent = false,
			}
		end
		if liveVal then
			return {
				price = liveVal,
				source = liveLabel,
				listed = liveRec and liveRec.qty,
				timestamp = liveAt,
				kind = "live",
				isAbsent = false,
			}
		end
		return EMPTY_CANONICAL
	end

	-- Active character economy
	if mode == "tsm" then
		local tsmVal, tsmSrc, tsmQty = ns.QueryTSMPrice(itemID)
		local tsmAt = tsmVal and (ns.GetTSMRealUpdateTime() or ns._tsmLastSeenAt or 0) or 0
		return {
			price = tsmVal,
			source = tsmSrc,
			listed = tsmQty,
			timestamp = tsmAt,
			kind = tsmVal and "tsm" or nil,
			isAbsent = false,
		}
	elseif mode == "snapshot" then
		local sv, srec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
		local snapAt = (srec and type(srec.updatedAt) == "number" and srec.updatedAt > 0) and srec.updatedAt or 0
		return {
			price = sv,
			source = sv and "Snapshot" or nil,
			listed = extractSnapListed(srec),
			timestamp = snapAt,
			kind = sv and "snap" or nil,
			isAbsent = false,
		}
	elseif mode == "live_ah" then
		local v, rec, livePoolAt = ns.QueryLiveAH(itemID, econ.effectiveKey)
		local liveAt, liveIsRecent = extractTimestamps(rec, nil, livePoolAt)
		local isAbsent = (rec and rec.absent == true) or false
		local src = v and (liveIsRecent and "Live AH" or "Saved AH Scan") or (isAbsent and "Not listed (Live AH)" or nil)
		return {
			price = v,
			source = src,
			listed = isAbsent and 0 or (rec and rec.qty),
			timestamp = liveAt,
			kind = v and "live" or (isAbsent and "absent" or nil),
			isAbsent = isAbsent,
		}
	end

	-- Auto (Best): strictly newest wins between Manual Live AH, Local Snapshot, and opt-in TSM Light
	local liveVal, liveRec, livePoolAt = ns.QueryLiveAH(itemID, econ.effectiveKey)
	local snapVal, snapRec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
	local liveAt, liveIsRecent, snapAt = extractTimestamps(liveRec, snapRec, livePoolAt)
	local tsmVal, tsmSrc, tsmQty, tsmRealAt = nil, nil, nil, nil
	if ns.IsTSMAvailable() then
		tsmRealAt = ns.GetTSMRealUpdateTime()
		tsmVal, tsmSrc, tsmQty = ns.QueryTSMPrice(itemID)
	end

	if liveIsRecent and liveRec and liveRec.absent then
		local snapWins = snapVal and snapAt > liveAt
		local tsmWins = tsmVal and tsmRealAt and tsmRealAt > liveAt and (not snapWins or tsmRealAt > snapAt)
		if tsmWins then
			return {
				price = tsmVal,
				source = tsmSrc,
				listed = tsmQty,
				timestamp = tsmRealAt,
				kind = "tsm",
				isAbsent = false,
			}
		end
		if snapWins then
			return {
				price = snapVal,
				source = "Snapshot",
				listed = extractSnapListed(snapRec),
				timestamp = snapAt,
				kind = "snap",
				isAbsent = false,
			}
		end
		return {
			price = nil,
			source = "Not listed (Live AH)",
			listed = 0,
			timestamp = liveAt,
			kind = "absent",
			isAbsent = true,
		}
	end

	local best = nil
	if liveVal then
		best = {
			price = liveVal,
			source = liveIsRecent and "Live AH" or "Saved AH Scan",
			listed = liveRec and liveRec.qty,
			timestamp = liveAt,
			kind = "live",
			isAbsent = false,
		}
	end
	if snapVal and (not best or snapAt > best.timestamp) then
		best = {
			price = snapVal,
			source = "Snapshot",
			listed = extractSnapListed(snapRec),
			timestamp = snapAt,
			kind = "snap",
			isAbsent = false,
		}
	end
	if tsmVal then
		local tsmWins = false
		local tsmTs = tsmRealAt or ns._tsmLastSeenAt or 0
		if not best then
			tsmWins = true
		elseif tsmRealAt then
			tsmWins = (tsmRealAt > best.timestamp)
		elseif best.kind == "live" then
			tsmWins = (not liveIsRecent) and (tsmTs > best.timestamp)
		elseif best.kind == "snap" then
			tsmWins = (best.timestamp == 0)
		end
		if tsmWins then
			best = {
				price = tsmVal,
				source = tsmSrc,
				listed = tsmQty,
				timestamp = tsmTs,
				kind = "tsm",
				isAbsent = false,
			}
		end
	end
	return best or EMPTY_CANONICAL
end

function ns.GetCanonicalItemPrice(itemID, econOverride)
	if not validItemID(itemID) then return nil end
	local ec = ns._evalCache
	local ov = normalizeEconOverrideArg(econOverride)
	if not ov then
		if ec and ec.canonicalPrice then
			local hit = ec.canonicalPrice[itemID]
			if hit ~= nil then return hit end
		end
		local res = computeCanonicalItemPrice(itemID, ns.CurrentEconomyInfo())
		if ec and ec.canonicalPrice then
			ec.canonicalPrice[itemID] = res
		end
		return res
	end
	local econ = resolveEconomyForPricing(ov)
	local ek = econ.effectiveKey
	if ec and ec.canonicalByEcon and ek then
		local byItem = ec.canonicalByEcon[ek]
		if byItem and byItem[itemID] ~= nil then
			return byItem[itemID]
		end
	end
	local res = computeCanonicalItemPrice(itemID, econ)
	if ec and ek then
		ec.canonicalByEcon = ec.canonicalByEcon or {}
		ec.canonicalByEcon[ek] = ec.canonicalByEcon[ek] or {}
		ec.canonicalByEcon[ek][itemID] = res
	end
	return res
end

function ns.GetItemMarketValue7d(itemID, econOverride)
	if not validItemID(itemID) then return nil, nil end
	local econ = resolveEconomyForPricing(econOverride)
	if not econ or not econ.effectiveKey then return nil, nil end
	local _, snapRec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
	if snapRec then
		if snapRec.marketValue and snapRec.marketValue > 0 then
			return snapRec.marketValue, econ.isActive and "7d Market Value" or ("7d Market (" .. econ.label .. ")")
		end
		if snapRec.historical and snapRec.historical > 0 then
			return snapRec.historical, econ.isActive and "Historical Value" or ("Historical (" .. econ.label .. ")")
		end
	end
	if econ.isActive and ns.IsTSMAvailable() then
		local bundle = ns.QueryTSMMarketBundle(itemID)
		if bundle then
			if bundle.marketValue and bundle.marketValue > 0 then
				return bundle.marketValue, "TSM Market"
			end
			if bundle.historical and bundle.historical > 0 then
				return bundle.historical, "TSM Historical"
			end
		end
	end
	return nil, nil
end

do
	local PRIOR_DAILY_BUF = {}
	local PRIOR_DAILY_OUT = {}

	local function computePriorDailyMedianAnchor(itemID, ek)
		local db = ns.GetDB()
		local dailyRoot = readable(db) and type(db) == "table" and readable(db.ahDaily) and type(db.ahDaily) == "table" and db.ahDaily or nil
		local econDaily = dailyRoot and readable(dailyRoot[ek]) and type(dailyRoot[ek]) == "table" and dailyRoot[ek] or nil
		local raw = econDaily and econDaily[itemID]
		if raw == nil then return nil, nil end
		local buckets = nil
		if ns.MarketScan and type(ns.MarketScan.ReadDaily) == "function" then
			local okR, read = pcall(ns.MarketScan.ReadDaily, raw)
			if okR and type(read) == "table" then buckets = read end
		elseif readable(raw) and type(raw) == "table" then
			buckets = raw
		end
		if not buckets or #buckets == 0 then return nil, nil end
		local nowTs = (type(time) == "function" and time()) or (type(os) == "table" and type(os.time) == "function" and os.time()) or 0
		local curDay = (type(nowTs) == "number" and nowTs > 0) and math.floor(nowTs / 86400) or 0
		if curDay <= 0 then return nil, nil end
		local n = 0
		for i = 1, #buckets do
			local b = buckets[i]
			if type(b) == "table" and type(b.d) == "number" and b.d < curDay then
				local p = finiteNumber(b.medP)
				if not p or p <= 0 then p = finiteNumber(b.lastP) end
				if not p or p <= 0 then p = finiteNumber(b.price) end
				if not p or p <= 0 then p = finiteNumber(b.obsP) end
				if p and p > 0 then
					n = n + 1
					PRIOR_DAILY_BUF[n] = math.floor(p + 0.5)
				end
			end
		end
		if n == 0 then return nil, nil end
		local md = ns.MarketDefense
		if md and type(md.NormalizeSeriesInto) == "function" then
			local norm = md.NormalizeSeriesInto(PRIOR_DAILY_OUT, PRIOR_DAILY_BUF, n, false, true)
			if norm and norm > 0 then
				return norm, "Local AH History"
			end
		end
		-- Fallback insertion sort + conservative lower-median on even n
		for i = 2, n do
			local key = PRIOR_DAILY_BUF[i]
			local j = i - 1
			while j >= 1 and PRIOR_DAILY_BUF[j] > key do
				PRIOR_DAILY_BUF[j + 1] = PRIOR_DAILY_BUF[j]
				j = j - 1
			end
			PRIOR_DAILY_BUF[j + 1] = key
		end
		local med = ((n % 2) == 1)
			and PRIOR_DAILY_BUF[(n + 1) / 2]
			or ((PRIOR_DAILY_BUF[n / 2 + 1] > PRIOR_DAILY_BUF[n / 2] * 2.5)
				and PRIOR_DAILY_BUF[n / 2]
				or math.floor(math.sqrt(PRIOR_DAILY_BUF[n / 2] * PRIOR_DAILY_BUF[n / 2 + 1]) + 0.5))
		return med, "Local AH History"
	end

	-- Per-economy historical market anchor for conservative Portfolio wealth valuation:
	-- 7D/30D Snapshot/TSM via GetItemMarketValue7d -> strictly prior-day ahDaily median (never today's live post).
	function ns.GetWealthMarketAnchor(itemID, econOverride)
		if not validItemID(itemID) then return nil, nil end
		local ov = normalizeEconOverrideArg(econOverride)
		local econ = resolveEconomyForPricing(ov)
		local ek = econ and econ.effectiveKey or nil
		if not ek or ek == "" then return nil, nil end
		local ec = ns._evalCache
		if not ov then
			if ec and ec.wealthAnchor then
				local hit = ec.wealthAnchor[itemID]
				if hit then
					return hit[1] ~= false and hit[1] or nil, hit[2] ~= false and hit[2] or nil
				end
			end
		elseif ec and ec.wealthAnchorByEcon and ec.wealthAnchorByEcon[ek] then
			local hit = ec.wealthAnchorByEcon[ek][itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil, hit[2] ~= false and hit[2] or nil
			end
		end

		local val, src = ns.GetItemMarketValue7d(itemID, ov)
		local numVal = finiteNumber(val)
		if not numVal or numVal <= 0 then
			numVal, src = computePriorDailyMedianAnchor(itemID, ek)
		else
			numVal = math.floor(numVal + 0.5)
		end

		if ec then
			local packed = { (numVal and numVal > 0) and numVal or false, src ~= nil and src or false }
			if not ov then
				ec.wealthAnchor = ec.wealthAnchor or {}
				ec.wealthAnchor[itemID] = packed
			else
				ec.wealthAnchorByEcon = ec.wealthAnchorByEcon or {}
				ec.wealthAnchorByEcon[ek] = ec.wealthAnchorByEcon[ek] or {}
				ec.wealthAnchorByEcon[ek][itemID] = packed
			end
		end
		return (numVal and numVal > 0) and numVal or nil, src
	end
end

function ns.GetItemMarketPrice(itemID, econOverride)
	if not validItemID(itemID) then return nil, nil, nil end
	local ec = ns._evalCache
	local ov = normalizeEconOverrideArg(econOverride)
	local ek = nil
	if not ov then
		if ec then
			local hit = ec.mktPrice[itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil,
					hit[2] ~= false and hit[2] or nil,
					hit[3] ~= false and hit[3] or nil
			end
		end
	else
		local econ = resolveEconomyForPricing(ov)
		ek = econ and econ.effectiveKey or nil
		if ec and ek and ec.mktPriceByEcon and ec.mktPriceByEcon[ek] then
			local hit = ec.mktPriceByEcon[ek][itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil,
					hit[2] ~= false and hit[2] or nil,
					hit[3] ~= false and hit[3] or nil
			end
		end
	end
	local can = ns.GetCanonicalItemPrice(itemID, ov)
	local p = can and can.price or nil
	local src = can and can.source or nil
	local stk = can and can.listed or nil
	if ec then
		local packed = { p ~= nil and p or false, src ~= nil and src or false, stk ~= nil and stk or false }
		if not ov then
			ec.mktPrice[itemID] = packed
		elseif ek then
			ec.mktPriceByEcon = ec.mktPriceByEcon or {}
			ec.mktPriceByEcon[ek] = ec.mktPriceByEcon[ek] or {}
			ec.mktPriceByEcon[ek][itemID] = packed
		end
	end
	return p, src, stk
end

-- Fallback price lookup skipping fresh Live AH 'absent' short-circuit (for leveling solver stability)
function ns.GetFallbackMarketPrice(itemID, econOverride)
	if not validItemID(itemID) then return nil, nil end
	local ov = normalizeEconOverrideArg(econOverride)
	local can = ns.GetCanonicalItemPrice(itemID, ov)
	if can and can.price and can.price > 0 then
		return can.price, can.source
	end
	local mode = ns.GetEffectivePriceSource()
	local econ = resolveEconomyForPricing(ov)
	if not econ or not econ.effectiveKey then return nil, nil end
	local liveVal, liveRec, livePoolAt = ns.QueryLiveAH(itemID, econ.effectiveKey)
	if mode == "tsm" or mode == "snapshot" then
		return nil, nil
	end
	if mode == "live_ah" then
		local lp = (readable(liveRec) and type(liveRec) == "table") and finiteNumber(liveRec.lastPrice) or nil
		if lp and lp > 0 then
			return math.floor(lp + 0.5), "Last Seen AH"
		end
		return nil, nil
	end
	local snapVal, snapRec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
	local tsmVal, tsmSrc, _, tsmRealAt = nil, nil, nil, nil
	if econ and econ.isActive and ns.IsTSMAvailable() then
		tsmRealAt = ns.GetTSMRealUpdateTime()
		tsmVal, tsmSrc = ns.QueryTSMPrice(itemID)
	end
	local snapAt = (readable(snapRec) and type(snapRec) == "table" and finiteNumber(snapRec.updatedAt)) or 0
	if tsmVal and (not snapVal or (tsmRealAt and tsmRealAt > snapAt) or snapAt == 0) then
		return tsmVal, tsmSrc
	end
	if snapVal then
		return snapVal, econ.isActive and "Snapshot" or ("Snapshot (" .. econ.label .. ")")
	end
	local lp2 = (readable(liveRec) and type(liveRec) == "table") and finiteNumber(liveRec.lastPrice) or nil
	if lp2 and lp2 > 0 then
		return math.floor(lp2 + 0.5), "Last Seen AH"
	end
	return nil, nil
end

local function computeLastKnownAHPrice(itemID, econOverride)
	local mode = ns.GetEffectivePriceSource()
	local econ = resolveEconomyForPricing(econOverride)
	if not econ or not econ.effectiveKey then return nil, nil end

	local bestP, bestSrc, bestAt = nil, nil, -1
	local function consider(p, src, ts)
		local fp = finiteNumber(p)
		if fp and fp > 0 then
			local cmpAt = finiteNumber(ts) or 0
			if bestP == nil or cmpAt > bestAt then
				bestP, bestSrc, bestAt = math.floor(fp + 0.5), src, cmpAt
			end
		end
	end

	if mode == "auto" or mode == "live_ah" then
		local db = ns.GetDB()
		local ahPrices = (db and readable(db.ahPrices) and type(db.ahPrices) == "table") and db.ahPrices or nil
		local pool = findLiveAHPool(ahPrices, econ.effectiveKey)
		if not pool and econ.isActive and readable(ns.ahPrices) and type(ns.ahPrices) == "table" then
			pool = ns.ahPrices
		end
		local poolAt = poolScannedAt(pool)
		local rec = nil
		if pool then
			rec = pool[itemID]
		elseif econ.isActive and ahPrices then
			rec = ahPrices[itemID]
		end
		if readable(rec) and type(rec) == "table" then
			local isAbs = readable(rec.absent) and rec.absent == true
			local rp = finiteNumber(rec.price)
			if not isAbs and rp and rp > 0 then
				consider(rp, econ.isActive and "Live AH Scan" or ("Live AH (" .. econ.label .. ")"), finiteNumber(rec.at) or poolAt)
			else
				local rlp = finiteNumber(rec.lastPrice)
				if rlp and rlp > 0 then
					local scanAt = finiteNumber(rec.at) or poolAt
					local lastAt = finiteNumber(rec.lastAt) or 0
					consider(rlp, "Last Seen AH", math.max(lastAt, scanAt))
				end
			end
		end
	end

	if mode == "auto" or mode == "snapshot" then
		local sv, srec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
		if not sv and readable(srec) and type(srec) == "table" then
			local sh = finiteNumber(srec.historical)
			if sh and sh > 0 then sv = sh end
		end
		local fsv = finiteNumber(sv)
		if fsv and fsv > 0 then
			local snapAt = (readable(srec) and type(srec) == "table" and finiteNumber(srec.updatedAt)) or 0
			consider(fsv, econ.isActive and "Snapshot" or ("Snapshot (" .. econ.label .. ")"), snapAt)
		end
	end

	if (mode == "auto" or mode == "tsm") and econ.isActive and ns.IsTSMAvailable() then
		local tsmRealAt = ns.GetTSMRealUpdateTime()
		local tv, tsrc = ns.QueryTSMPrice(itemID)
		if not tv then
			local bundle = ns.QueryTSMMarketBundle(itemID)
			if readable(bundle) and type(bundle) == "table" then
				local bh = finiteNumber(bundle.historical)
				if bh and bh > 0 then
					tv, tsrc = bh, "TSM Historical"
				end
			end
		end
		local ftv = finiteNumber(tv)
		if ftv and ftv > 0 then
			if mode == "tsm" or bestP == nil or (tsmRealAt and tsmRealAt > bestAt) then
				consider(ftv, tsrc, tsmRealAt or 0)
			end
		end
	end

	return bestP, bestSrc
end

function ns.GetLastKnownAHPrice(itemID, econOverride)
	if not validItemID(itemID) then return nil, nil end
	local ec = ns._evalCache
	local ov = normalizeEconOverrideArg(econOverride)
	local ek = nil
	if not ov then
		if ec and ec.lastKnownAH then
			local hit = ec.lastKnownAH[itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil, hit[2] ~= false and hit[2] or nil
			end
		end
	else
		local econ = resolveEconomyForPricing(ov)
		ek = econ and econ.effectiveKey or nil
		if ec and ek and ec.lastKnownAHByEcon and ec.lastKnownAHByEcon[ek] then
			local hit = ec.lastKnownAHByEcon[ek][itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil, hit[2] ~= false and hit[2] or nil
			end
		end
	end
	local p, src = computeLastKnownAHPrice(itemID, ov)
	if ec then
		local packed = { p ~= nil and p or false, src ~= nil and src or false }
		if not ov then
			if ec.lastKnownAH then ec.lastKnownAH[itemID] = packed end
		elseif ek then
			ec.lastKnownAHByEcon = ec.lastKnownAHByEcon or {}
			ec.lastKnownAHByEcon[ek] = ec.lastKnownAHByEcon[ek] or {}
			ec.lastKnownAHByEcon[ek][itemID] = packed
		end
	end
	return p, src
end

-- Zero-alloc normalized body reference price (Track C / Conflict M3 compliant).
-- Uses Hist7d prior completed UTC days + snapRec.historical + prior-day ahDaily via ns.MarketDefense.
-- NEVER uses raw ahPrices / minBuyout, and NEVER uses snapRec.marketValue alone as an upward spike cap.
-- Excludes base-ID snapshots for random-suffix BoEs (isRandomSuffixBoE).
do
	local BODY_H7_BUF = {}
	local BODY_DAILY_BUF = {}
	local BODY_ANCHOR_BUF = {}
	local BODY_NORM_OUT = {}

	local function resolveBodyEconKey(econOverride)
		local ov = normalizeEconOverrideArg(econOverride)
		local activeEcon = (type(ns.DetectActiveEconomy) == "function") and ns.DetectActiveEconomy() or nil
		if ov then
			local targetKey = canonicalizeSnapshotEconKey(ov)
			local isActive = false
			if type(activeEcon) == "string" and activeEcon ~= "" then
				isActive = (targetKey == activeEcon) or (targetKey:lower() == activeEcon:lower())
			end
			return targetKey, isActive
		end
		local ec = ns._evalCache
		local db = ns.GetDB and ns.GetDB()
		local rawSelKey = (db and db.economy) or "auto"
		if isPlaceholderEconKey(rawSelKey) then
			rawSelKey = "auto"
		end
		if ec and ec.econInfo and ec.econInfo._rawSelKey == rawSelKey then
			local ek = ec.econInfo.effectiveKey
			if not isPlaceholderEconKey(ek) then
				return canonicalizeSnapshotEconKey(ek), ec.econInfo.isActive == true
			end
		end
		if rawSelKey == "auto" then
			if not isPlaceholderEconKey(activeEcon) then
				return canonicalizeSnapshotEconKey(activeEcon), true
			end
		else
			local targetKey = canonicalizeSnapshotEconKey(rawSelKey)
			if not isPlaceholderEconKey(targetKey) then
				local isActive = (type(activeEcon) == "string" and activeEcon ~= "")
					and ((targetKey == activeEcon) or (targetKey:lower() == activeEcon:lower())) or false
				return targetKey, isActive
			end
		end
		local fallback = (type(ns.ResolveEconKey) == "function" and ns.ResolveEconKey()) or resolveEconKeyCore()
		return fallback, true
	end

	local function extractLinkItemAndSuffix(link)
		if not readable(link) or type(link) ~= "string" or link == "" then return nil, 0 end
		local idStr = link:match("item:(%d+)")
		local id = idStr and validItemID(tonumber(idStr)) or nil
		local suf = 0
		local ad = ns.ArmoryData
		if type(ad) == "table" and type(ad.ResolveSuffixFromLink) == "function" then
			local okS, _, _, linkSuf = pcall(ad.ResolveSuffixFromLink, link)
			local nsuf = okS and finiteNumber(linkSuf) or nil
			if nsuf and nsuf ~= 0 then suf = math.floor(nsuf) end
		else
			local rawSuf = link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([%-]?%d+)")
			if rawSuf then
				local nsuf = tonumber(rawSuf)
				if nsuf and nsuf ~= 0 then suf = math.floor(nsuf) end
			end
		end
		return id, suf
	end

	-- Supports both:
	--   ns.Pricing.GetNormalizedBodyPrice(itemKeyOrID, opts)
	--   ns.Pricing.GetNormalizedBodyPrice(itemID, econKey, opts)
	-- Returns 5 flat scalars (0 table allocs): bodyCopper, lowerFence, upperFence, source, sampleCount
	function ns.Pricing.GetNormalizedBodyPrice(itemKeyOrID, econOrOpts, maybeOpts)
		if not readable(itemKeyOrID) then return nil, nil, nil, nil, 0 end
		local itemID, itemLink, itemLevel, suffixID = nil, nil, 0, 0
		local keyRandSuf = false
		local tArg = type(itemKeyOrID)
		if tArg == "number" then
			itemID = validItemID(itemKeyOrID)
		elseif tArg == "table" then
			itemID = validItemID(itemKeyOrID.itemID)
			if readable(itemKeyOrID.itemLink) and type(itemKeyOrID.itemLink) == "string" then
				itemLink = itemKeyOrID.itemLink
			end
			itemLevel = finiteNumber(itemKeyOrID.itemLevel) or 0
			suffixID = finiteNumber(itemKeyOrID.itemSuffix) or finiteNumber(itemKeyOrID.suffixID) or 0
			if itemKeyOrID.isRandomSuffixBoE == true then keyRandSuf = true end
		elseif tArg == "string" then
			itemLink = itemKeyOrID
			itemID, suffixID = extractLinkItemAndSuffix(itemLink)
		end

		local econOverride, opts = nil, nil
		if readable(econOrOpts) and type(econOrOpts) == "table" then
			opts = econOrOpts
			econOverride = opts.econKey or opts.econOverride
		else
			econOverride = econOrOpts
			opts = (readable(maybeOpts) and type(maybeOpts) == "table") and maybeOpts or nil
		end

		if opts then
			if (not itemLink or itemLink == "") and readable(opts.itemLink) and type(opts.itemLink) == "string" then
				itemLink = opts.itemLink
			end
			if itemLevel <= 0 and finiteNumber(opts.itemLevel) then
				itemLevel = opts.itemLevel
			end
			if suffixID == 0 then
				local osuf = finiteNumber(opts.suffixID) or finiteNumber(opts.itemSuffix)
				if osuf and osuf ~= 0 then suffixID = math.floor(osuf) end
			end
		end
		if suffixID == 0 and itemLink and itemLink ~= "" then
			local lID, lSuf = extractLinkItemAndSuffix(itemLink)
			if not itemID then itemID = lID end
			if lSuf ~= 0 then suffixID = lSuf end
		end
		if not itemID then return nil, nil, nil, nil, 0 end

		local isRandomSuffixBoE = keyRandSuf
			or (opts ~= nil and opts.isRandomSuffixBoE == true)
			or (suffixID ~= 0)
		local ek, isActiveEcon = resolveBodyEconKey(econOverride)
		if not ek or ek == "" then return nil, nil, nil, nil, 0 end

		-- Random-suffix BoEs MUST NEVER fall back to base-itemID pooled snapshots or ahDaily
		if isRandomSuffixBoE then
			local efe = ns.EquipFlipperEngine
			if type(efe) == "table" then
				if type(efe.GetCachedVariantRow) == "function" and itemLink and itemLink ~= "" then
					local okR, row = pcall(efe.GetCachedVariantRow, ek, itemLink, itemLevel)
					if okR and readable(row) and type(row) == "table"
						and row.isBasePrior ~= true and row.isSuffixBlind ~= true
						and row.tier ~= "T4" and row.priceTier ~= 4 then
						local cand = finiteNumber(row.fairClearPrice)
						if not cand or cand <= 0 then cand = finiteNumber(row.targetEvalPrice) end
						if cand and cand > 0 then
							local p = math.max(1, math.floor(cand + 0.5))
							local sc = math.max(1, math.floor(finiteNumber(row.histDays) or finiteNumber(row.sampleCount) or 1))
							return p, math.max(1, math.floor(p * 0.75 + 0.5)), math.floor(p * 2.0 + 0.5), "ef_variant", sc
						end
					end
				end
				if type(efe.GetCachedPersonalRecord) == "function" and suffixID ~= 0 then
					local okP, pRec = pcall(efe.GetCachedPersonalRecord, ek, itemID, suffixID)
					if okP and readable(pRec) and type(pRec) == "table" then
						local sc = finiteNumber(pRec.soldCount) or 0
						local mg = finiteNumber(pRec.medianGross)
						if sc >= 2 and mg and mg > 0 then
							local p = math.max(1, math.floor(mg + 0.5))
							return p, math.max(1, math.floor(p * 0.75 + 0.5)), math.floor(p * 2.0 + 0.5), "ef_personal", math.floor(sc)
						end
					end
				end
			end
			return nil, nil, nil, nil, 0
		end

		local md = ns.MarketDefense
		local isEquip = (opts ~= nil and opts.isEquip == true)
		local consAsk = (opts ~= nil and opts.conservativeAsk == true)
		local nAnc = 0
		local srcTag = nil
		local totalSamples = 0
		local fenceLo, fenceHi = nil, nil
		local h7Count = 0

		local nowTs = (type(time) == "function" and finiteNumber(time()))
			or (type(os) == "table" and type(os.time) == "function" and finiteNumber(os.time()))
			or 0
		local curDay = (nowTs > 0) and math.floor(nowTs / 86400) or 0

		-- Anchor 1: Snapshot Hist7d strictly prior completed UTC days (< refDay)
		if type(ns.Pricing.GetItemSnapshotHist7d) == "function" then
			local h7 = ns.Pricing.GetItemSnapshotHist7d(itemID, ek)
			if readable(h7) and type(h7) == "table" and readable(h7.prices) and type(h7.prices) == "table" then
				local startDay = finiteNumber(h7.startDay)
				if startDay then
					local refTs = finiteNumber(h7.updatedAt)
					if not refTs or refTs <= 0 then refTs = nowTs end
					local refDay = (refTs > 0) and math.floor(refTs / 86400) or 0
					local sd = math.floor(startDay)
					local prices = h7.prices
					local nH7 = 0
					for d = sd, sd + 7 do
						if refDay <= 0 or d < refDay then
							local pv = finiteNumber(prices[d])
							if pv and pv > 0 then
								nH7 = nH7 + 1
								BODY_H7_BUF[nH7] = math.floor(pv + 0.5)
							end
						end
					end
					if nH7 > 0 and md and type(md.NormalizeSeriesInto) == "function" then
						local normH7 = md.NormalizeSeriesInto(BODY_NORM_OUT, BODY_H7_BUF, nH7, isEquip, consAsk)
						if normH7 and normH7 > 0 then
							nAnc = nAnc + 1
							BODY_ANCHOR_BUF[nAnc] = normH7
							srcTag = "hist7d"
							h7Count = nH7
							totalSamples = totalSamples + nH7
							if nH7 >= 3 then
								fenceLo = BODY_NORM_OUT.lowerFence
								fenceHi = BODY_NORM_OUT.upperFence
							end
						end
					end
				end
			end
		end

		-- Anchor 2: snapRec.historical (NEVER snapRec.minBuyout, NEVER snapRec.marketValue here!)
		local snapRec = nil
		if type(ns.QueryLocalSnapshot) == "function" then
			local _, sr = ns.QueryLocalSnapshot(itemID, ek)
			if readable(sr) and type(sr) == "table" then
				snapRec = sr
			end
		end
		local snapHist = snapRec and finiteNumber(snapRec.historical) or nil
		if snapHist and snapHist > 0 then
			nAnc = nAnc + 1
			BODY_ANCHOR_BUF[nAnc] = math.max(1, math.floor(snapHist + 0.5))
			srcTag = srcTag and "multi" or "snap_hist"
			totalSamples = totalSamples + 1
		elseif isActiveEcon and type(ns.IsTSMAvailable) == "function" and ns.IsTSMAvailable()
			and type(ns.QueryTSMMarketBundle) == "function" then
			local bundle = ns.QueryTSMMarketBundle(itemID)
			local tsmHist = (readable(bundle) and type(bundle) == "table") and finiteNumber(bundle.historical) or nil
			if tsmHist and tsmHist > 0 then
				nAnc = nAnc + 1
				BODY_ANCHOR_BUF[nAnc] = math.max(1, math.floor(tsmHist + 0.5))
				srcTag = srcTag and "multi" or "tsm_hist"
				totalSamples = totalSamples + 1
			end
		end

		-- Anchor 3: Prior-day local ahDaily (strictly d < curDay) normalized via MarketDefense
		local db = ns.GetDB()
		local dailyRoot = readable(db) and type(db) == "table" and readable(db.ahDaily) and type(db.ahDaily) == "table" and db.ahDaily or nil
		local econDaily = dailyRoot and readable(dailyRoot[ek]) and type(dailyRoot[ek]) == "table" and dailyRoot[ek] or nil
		local rawDaily = econDaily and econDaily[itemID]
		if rawDaily ~= nil and curDay > 0 then
			local buckets = nil
			if readable(rawDaily) and type(rawDaily) == "table" then
				buckets = rawDaily
			elseif ns.MarketScan and type(ns.MarketScan.ReadDaily) == "function" then
				local okR, read = pcall(ns.MarketScan.ReadDaily, rawDaily)
				if okR and readable(read) and type(read) == "table" then buckets = read end
			end
			if buckets and #buckets > 0 then
				local nD = 0
				for i = 1, #buckets do
					local b = buckets[i]
					if readable(b) and type(b) == "table" then
						local bd = finiteNumber(b.d)
						if bd and bd < curDay then
							local p = finiteNumber(b.medP)
							if not p or p <= 0 then p = finiteNumber(b.lastP) end
							if not p or p <= 0 then p = finiteNumber(b.price) end
							if not p or p <= 0 then p = finiteNumber(b.obsP) end
							if p and p > 0 then
								nD = nD + 1
								BODY_DAILY_BUF[nD] = math.floor(p + 0.5)
							end
						end
					end
				end
				if (nD >= 2 or (nD == 1 and nAnc == 0)) and md and type(md.NormalizeSeriesInto) == "function" then
					local normD = md.NormalizeSeriesInto(BODY_NORM_OUT, BODY_DAILY_BUF, nD, isEquip, consAsk)
					if normD and normD > 0 then
						nAnc = nAnc + 1
						BODY_ANCHOR_BUF[nAnc] = normD
						srcTag = srcTag and "multi" or "ah_daily"
						totalSamples = totalSamples + nD
						if h7Count < 3 and nD >= 3 then
							fenceLo = BODY_NORM_OUT.lowerFence
							fenceHi = BODY_NORM_OUT.upperFence
						end
					end
				end
			end
		end

		if nAnc >= 1 then
			local body
			if nAnc == 1 then
				body = BODY_ANCHOR_BUF[1]
			elseif md and type(md.NormalizeSeriesInto) == "function" then
				-- conservativeAsk=true resists single poisoned source when combining 2..3 anchors
				body = md.NormalizeSeriesInto(BODY_NORM_OUT, BODY_ANCHOR_BUF, nAnc, isEquip, true)
			else
				body = BODY_ANCHOR_BUF[1]
			end
			if body and body > 0 then
				local loF = (fenceLo and fenceLo > 0 and fenceLo <= body) and fenceLo or math.max(1, math.floor(body * 0.75 + 0.5))
				local hiF = (fenceHi and fenceHi >= body) and fenceHi or math.max(body, math.floor(body * 2.0 + 0.5))
				return body, loF, hiF, srcTag, totalSamples
			end
		end

		-- Fallback 4: DEPTH Q_eff body floor (zero-alloc read-only raw tiers)
		local hasDepth = false
		if type(ns.Pricing.GetItemSnapshotDepthRaw) == "function" then
			local tiers = ns.Pricing.GetItemSnapshotDepthRaw(itemID, ek)
			if readable(tiers) and type(tiers) == "table" and #tiers > 0 then
				hasDepth = true
				if md and type(md.EvalDepthBodyFloor) == "function" then
					local bf, qEff = md.EvalDepthBodyFloor(tiers, #tiers)
					if bf and bf > 0 and (qEff or 0) >= 2 then
						local p = math.max(1, math.floor(bf + 0.5))
						return p, math.max(1, math.floor(p * 0.75 + 0.5)), math.floor(p * 2.0 + 0.5), "depth_floor", #tiers
					end
				end
			end
		end

		-- Fallback 5: 30d personal AH_SELL realized average (totSold >= 2)
		local store = (type(ns.Analytics) == "table" and type(ns.Analytics.Store) == "table" and ns.Analytics.Store)
			or (type(_G.MerchantMasterAnalytics) == "table" and type(_G.MerchantMasterAnalytics.Store) == "table" and _G.MerchantMasterAnalytics.Store)
			or (type(ns.AnalyticsStore) == "table" and ns.AnalyticsStore)
			or nil
		if store and type(store.GetRecentAHSellAvg) == "function" then
			local okA, avgC, totSold = pcall(store.GetRecentAHSellAvg, ek, itemID, 30)
			local nAvg = okA and finiteNumber(avgC) or nil
			local nSold = okA and (finiteNumber(totSold) or 0) or 0
			if nAvg and nAvg > 0 and nSold >= 2 then
				local p = math.max(1, math.floor(nAvg + 0.5))
				return p, math.max(1, math.floor(p * 0.75 + 0.5)), math.floor(p * 2.0 + 0.5), "personal_avg", math.floor(nSold)
			end
		end

		-- Fallback 6 (Conflict M3): Secondary downward-lowball floor ONLY when DEPTH is absent
		-- and caller explicitly opts in via allowMarketValueFloor=true (upperFence=nil -> never an upward cap!).
		if (not hasDepth) and opts ~= nil and opts.allowMarketValueFloor == true and snapRec then
			local mv = finiteNumber(snapRec.marketValue)
			if mv and mv > 0 then
				local p = math.max(1, math.floor(mv + 0.5))
				return p, math.max(1, math.floor(p * 0.75 + 0.5)), nil, "snap_mv_floor", 1
			end
		end

		return nil, nil, nil, nil, 0
	end
end

function ns.ResolveOutputSaleValuation(itemID, listed, sellable, craftCost, applyAHCut, outlierPrices, econOverride)
	if not sellable or not validItemID(itemID) then
		return {
			isUnlisted = false,
			unitAH = nil,
			ahValue = nil,
			ahSource = nil,
			profit = nil,
			marginPct = nil,
			lastKnownPrice = nil,
			lastKnownSource = nil,
			vendorSell = 0,
			isCustomPrice = false,
			usedVendorFloor = false,
		}
	end
	local ov = normalizeEconOverrideArg(econOverride)
	local econKey = nil
	if ov then
		local econ = resolveEconomyForPricing(ov)
		econKey = econ and econ.effectiveKey or ov
	else
		econKey = (ns.ResolveEconKey or resolveEconKeyCore)()
	end
	local ahCut = (type(ns.GetDynamicAHCut) == "function" and ns.GetDynamicAHCut(econKey)) or 0.05
	if not finiteNumber(ahCut) or ahCut < 0 or ahCut >= 1 then ahCut = 0.05 end
	local ahNetMult = 1 - ahCut

	local lastKnownPrice, lastKnownSource = ns.GetLastKnownAHPrice(itemID, ov)
	local vendorSell = ns.GetVendorSellPrice(itemID) or 0
	local rawAH, rawSrc = ns.GetItemMarketPrice(itemID, ov)
	local isUnlisted = (listed == 0) or (rawAH == nil and listed == nil)
	local db = ns.GetDB()
	local ovMap = outlierPrices or (db and db.outlierPrices) or nil
	local rawCustom = (readable(ovMap) and type(ovMap) == "table") and ovMap[itemID] or nil
	local customPrice = readable(rawCustom) and finiteNumber(tonumber(rawCustom)) or nil
	if customPrice and customPrice <= 0 then customPrice = nil end

	local unitAH, ahValue, ahSource = nil, nil, nil
	local profit, marginPct = nil, nil
	local isCustomPrice, usedVendorFloor = false, false

	if isUnlisted then
		if customPrice then
			unitAH = customPrice
			local netSale = applyAHCut and math.floor(customPrice * ahNetMult + 0.5) or customPrice
			if vendorSell > 0 and netSale < vendorSell then
				ahValue = vendorSell
				ahSource = "Vendor"
				usedVendorFloor = true
				if craftCost ~= nil then
					profit = vendorSell - craftCost
					if craftCost > 0 then marginPct = (profit / craftCost) * 100 end
				end
			else
				ahValue = customPrice
				ahSource = "Custom Price"
				isCustomPrice = true
				if craftCost ~= nil then
					profit = netSale - craftCost
					if craftCost > 0 then marginPct = (profit / craftCost) * 100 end
				end
			end
		end
	elseif rawAH and rawAH > 0 then
		local effAH = rawAH
		local effSrc = rawSrc
		if ns.Pricing and type(ns.Pricing.GetNormalizedBodyPrice) == "function" then
			local bodyP = ns.Pricing.GetNormalizedBodyPrice(itemID, econKey)
			if bodyP and bodyP > 0 then
				if listed ~= nil and listed > 0 and listed <= 2 and effAH <= bodyP * 0.75
					and ns.MarketDefense and type(ns.MarketDefense.EvalDepthBodyFloor) == "function"
					and type(ns.Pricing.GetItemSnapshotDepthRaw) == "function" then
					local tiers = ns.Pricing.GetItemSnapshotDepthRaw(itemID, econKey)
					if tiers and #tiers >= 2 then
						local bf, _, isLow = ns.MarketDefense.EvalDepthBodyFloor(tiers, #tiers)
						if isLow and bf and bf > effAH then
							effAH = bf
						end
					end
				end
				if (listed == nil or (listed > 0 and listed <= 3)) and effAH > bodyP * 1.5 then
					local capP = math.max(1, math.floor(bodyP * 1.5 + 0.5))
					if capP < effAH then
						effAH = capP
					end
				end
			end
		end
		unitAH = effAH
		local netSale = applyAHCut and math.floor(effAH * ahNetMult + 0.5) or effAH
		if vendorSell > 0 and netSale < vendorSell then
			ahValue = vendorSell
			ahSource = "Vendor"
			usedVendorFloor = true
			if craftCost ~= nil then
				profit = vendorSell - craftCost
				if craftCost > 0 then marginPct = (profit / craftCost) * 100 end
			end
		else
			ahValue = effAH
			ahSource = effSrc
			if craftCost ~= nil then
				profit = netSale - craftCost
				if craftCost > 0 then marginPct = (profit / craftCost) * 100 end
			end
		end
	end

	return {
		isUnlisted = isUnlisted,
		unitAH = unitAH,
		ahValue = ahValue,
		ahSource = ahSource,
		profit = profit,
		marginPct = marginPct,
		lastKnownPrice = lastKnownPrice,
		lastKnownSource = lastKnownSource,
		vendorSell = vendorSell,
		isCustomPrice = isCustomPrice,
		usedVendorFloor = usedVendorFloor,
	}
end

local function currentVendorCharKey()
	local ec = ns._evalCache
	if ec and ec.vendorCharKey ~= nil then
		return ec.vendorCharKey ~= false and ec.vendorCharKey or nil
	end
	local key = nil
	if ns.app and type(ns.app.charKey) == "string" and ns.app.charKey ~= "" then
		key = ns.app.charKey
	else
		local rawFirst = UnitName and UnitName("player")
		if readable(rawFirst) and type(rawFirst) == "string" and rawFirst ~= "" then
			local name = (ns.GetPlayerFullName and ns.GetPlayerFullName()) or rawFirst
			local realm = GetRealmName and GetRealmName()
			key = name .. "-" .. ((readable(realm) and type(realm) == "string" and realm ~= "") and realm or "Forever")
		end
	end
	if ec then
		ec.vendorCharKey = key or false
	end
	return key
end

local BARTERING_TREE_ID = 1187
local BARTERING_SPELL_ID = 1225459

-- Single-owner reader for WoW: Forever Legacy Profession trait Bartering (spell 1225459, 0..2 ranks).
function ns.GetBarteringRank()
	if cachedBarteringRank ~= nil then
		return cachedBarteringRank
	end
	local rank, sawAPI, found = 0, false, false
	if C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo then
		local okCfg, configID = pcall(C_Traits.GetConfigIDByTreeID, BARTERING_TREE_ID)
		if okCfg and readable(configID) then
			sawAPI = true
			if type(configID) == "number" and configID > 0 then
				local okNodes, nodes = pcall(C_Traits.GetTreeNodes, BARTERING_TREE_ID)
				if okNodes and readable(nodes) and type(nodes) == "table" then
					for _, nodeID in ipairs(nodes) do
						local okN, node = pcall(C_Traits.GetNodeInfo, configID, nodeID)
						if okN and readable(node) and type(node) == "table" and readable(node.entryIDs) and type(node.entryIDs) == "table" then
							for _, entryID in ipairs(node.entryIDs) do
								local okE, entry = pcall(C_Traits.GetEntryInfo, configID, entryID)
								local defID = okE and readable(entry) and type(entry) == "table" and readable(entry.definitionID) and entry.definitionID
								if defID and C_Traits.GetDefinitionInfo then
									local okD, def = pcall(C_Traits.GetDefinitionInfo, defID)
									local sid = nil
									if okD and readable(def) and type(def) == "table" then
										if readable(def.spellID) and def.spellID ~= nil then
											sid = def.spellID
										elseif readable(def.overriddenSpellID) and def.overriddenSpellID ~= nil then
											sid = def.overriddenSpellID
										end
									end
									if sid == BARTERING_SPELL_ID then
										local rawR = (readable(node.activeRank) and node.activeRank)
											or (readable(node.ranksPurchased) and node.ranksPurchased)
											or (readable(node.currentRank) and node.currentRank)
										local r = finiteNumber(tonumber(rawR)) or 0
										rank = math.max(0, math.min(2, math.floor(r)))
										found = true
										break
									end
								end
							end
						end
						if found then break end
					end
				else
					sawAPI = false
				end
			end
		end
	end
	if found or sawAPI then
		cachedBarteringRank = rank
	end
	return rank
end

do
	local CAPITAL_FACTION_IDS = {
		Alliance = { 72, 47, 69, 54 },
		Horde = { 76, 81, 68, 530 },
	}

	function ns.HasCapitalHonoredDiscount()
		local db = ns.GetDB and ns.GetDB()
		if db and type(db.vendorHonoredDiscount) == "boolean" then
			return db.vendorHonoredDiscount
		end
		if cachedHonoredDiscount ~= nil then
			return cachedHonoredDiscount
		end
		local fac = nil
		if type(_G.UnitFactionGroup) == "function" then
			local okF, f = pcall(_G.UnitFactionGroup, "player")
			if okF and readable(f) and type(f) == "string" and CAPITAL_FACTION_IDS[f] then
				fac = f
			end
		end
		if not fac then
			return false
		end
		local list = CAPITAL_FACTION_IDS[fac]
		local found = false
		local sawAPI = false
		for _, fid in ipairs(list) do
			local standing = nil
			if _G.C_Reputation and type(_G.C_Reputation.GetFactionDataByID) == "function" then
				sawAPI = true
				local ok, data = pcall(_G.C_Reputation.GetFactionDataByID, fid)
				if ok and readable(data) and type(data) == "table" and readable(data.reaction) then
					standing = tonumber(data.reaction)
				end
			end
			if not standing and type(_G.GetFactionInfoByID) == "function" then
				sawAPI = true
				local ok, _, _, sid = pcall(_G.GetFactionInfoByID, fid)
				if ok and readable(sid) then
					standing = tonumber(sid)
				end
			end
			if standing and standing >= 6 then
				found = true
				break
			end
		end
		if sawAPI then
			cachedHonoredDiscount = found
		end
		return found
	end
end

do
	local DISCOUNT_LABELS = {
		[false] = { [0] = "Base", [1] = "Barter 1/2 (-5%)", [2] = "Barter 2/2 (-10%)" },
		[true]  = { [0] = "Honored -10%", [1] = "Honored -10% + Barter 1/2", [2] = "Honored -10% + Barter 2/2" },
	}
	function ns.GetEffectiveVendorDiscount(barteringOverride, honoredOverride)
		local db = ns.GetDB and ns.GetDB()
		local barteringRank
		if barteringOverride == false then
			barteringRank = 0
		elseif finiteNumber(barteringOverride, true) then
			barteringRank = math.max(0, math.min(2, math.floor(barteringOverride)))
		elseif db and finiteNumber(db.barteringOverride, true) then
			barteringRank = math.max(0, math.min(2, math.floor(db.barteringOverride)))
		else
			barteringRank = ns.GetBarteringRank()
		end

		local hasHonored
		if honoredOverride ~= nil then
			hasHonored = (honoredOverride == true)
		else
			hasHonored = ns.HasCapitalHonoredDiscount()
		end

		local combinedMult = (1 - 0.05 * barteringRank) * (hasHonored and 0.90 or 1.0)
		local label = DISCOUNT_LABELS[hasHonored][barteringRank] or "Base"
		return barteringRank, hasHonored, combinedMult, label
	end
end

local function readSavedVendorBuyEntry(entry, allowLimited, isKnownVendorReagent, expectedBartering, expectedRepDisc)
	if type(entry) == "number" then
		if entry > 0 and (expectedBartering == nil or expectedBartering == 0)
			and (expectedRepDisc == nil or expectedRepDisc == false) then
			return math.floor(entry + 0.5)
		end
		return nil
	end
	if type(entry) == "table" and type(entry.price) == "number" and entry.price > 0 then
		if entry.limited and not allowLimited then
			return nil
		end
		if expectedBartering ~= nil then
			local entryBarter = (type(entry.bartering) == "number") and entry.bartering or 0
			if entryBarter ~= expectedBartering then
				return nil
			end
		end
		if expectedRepDisc ~= nil then
			local wantRepDisc = expectedRepDisc and (entry.repEligible ~= false)
			if (entry.repDisc == true) ~= wantRepDisc then
				return nil
			end
		end
		return math.floor(entry.price + 0.5)
	end
	return nil
end

local function readGlobalVendorBuyEntry(entry, allowLimited, isKnownVendorReagent, combinedMult, effBarter, expectedRepDisc)
	if type(entry) == "table" then
		if entry.limited and not allowLimited then
			return nil
		end
		if type(entry.faction) == "string" and entry.faction ~= "" and type(_G.UnitFactionGroup) == "function" then
			local okF, myFac = pcall(_G.UnitFactionGroup, "player")
			if okF and readable(myFac) and type(myFac) == "string" and myFac ~= "" and entry.faction ~= myFac then
				return nil
			end
		end
		if type(entry.basePrice) == "number" and entry.basePrice > 0 then
			local mult = combinedMult
			if entry.repEligible == false and expectedRepDisc == true then
				mult = 1 - 0.05 * (effBarter or 0)
			end
			return math.max(1, math.floor(entry.basePrice * mult + 0.5))
		end
		if type(entry.price) == "number" and entry.price > 0 and effBarter == 0
			and (expectedRepDisc ~= true or entry.repEligible == false) then
			return math.floor(entry.price + 0.5)
		end
		return nil
	end
	if type(entry) == "number" and entry > 0 and effBarter == 0 and expectedRepDisc ~= true then
		return math.floor(entry + 0.5)
	end
	return nil
end

-- Captures live WoW: Forever NPC merchant buy prices whenever a vendor window opens/updates.
-- Skips currency/extended-cost items (e.g. Merchant's Favor tokens) and tags limited-stock items
-- so rare limited-stock goods never spoof infinite reagent supply.
function ns.CaptureMerchantVendorPrices()
	if not GetMerchantNumItems then return 0 end
	local count = GetMerchantNumItems()
	if not readable(count) or type(count) ~= "number" or count <= 0 then return 0 end
	local db = ns.GetDB and ns.GetDB()
	if not db then return 0 end
	local charKey = currentVendorCharKey()
	db.liveVendorBuy = db.liveVendorBuy or {}
	db.liveVendorBuyGlobal = db.liveVendorBuyGlobal or {}
	local charMap = charKey and (db.liveVendorBuy[charKey] or {}) or nil
	if charKey then db.liveVendorBuy[charKey] = charMap end

	local barteringRank = ns.GetBarteringRank()
	local npcReaction = UnitReaction and UnitReaction("npc", "player")
	local hasNpcReaction = readable(npcReaction) and type(npcReaction) == "number"
	local repDisc = (hasNpcReaction and npcReaction >= 6) and true or false
	local hasCapitalHonored = ns.HasCapitalHonoredDiscount and ns.HasCapitalHonoredDiscount() or false
	local repEligible = nil
	if repDisc then
		repEligible = true
	elseif (hasNpcReaction and npcReaction <= 4) or (hasCapitalHonored and not repDisc) then
		repEligible = false
	end
	local combinedMult = (1 - 0.05 * barteringRank) * (repDisc and 0.90 or 1.0)
	local vendorName = nil
	if type(_G.UnitName) == "function" then
		local okV, vn = pcall(_G.UnitName, "npc")
		if okV and readable(vn) and type(vn) == "string" and vn ~= "" then
			vendorName = vn
		end
	end
	local npcID = nil
	if type(_G.UnitGUID) == "function" then
		local okG, guid = pcall(_G.UnitGUID, "npc")
		if okG and readable(guid) and type(guid) == "string" then
			local idStr = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
			if idStr then npcID = tonumber(idStr) end
		end
	end
	local playerFaction = nil
	if type(_G.UnitFactionGroup) == "function" then
		local okF, pf = pcall(_G.UnitFactionGroup, "player")
		if okF and readable(pf) and (pf == "Horde" or pf == "Alliance") then
			playerFaction = pf
		end
	end

	local merchantAPI = _G.C_MerchantFrame
	local infoFn = merchantAPI and (merchantAPI.GetItemInfo or merchantAPI.GetMerchantItemInfo)
	local captured, changed = 0, false

	for slot = 1, count do
		local info = infoFn and infoFn(slot)
		local price, stack, numAvail, extended, itemID
		if readable(info) and type(info) == "table" then
			price = info.price or info.buyPrice
			stack = info.stackCount or info.quantity or info.stackSize
			numAvail = info.numAvailable
			extended = info.hasExtendedCost
			itemID = info.itemID
		end
		if _G.GetMerchantItemInfo and (price == nil or stack == nil or numAvail == nil or extended == nil) then
			local _, _, p, s, na, _, _, e = _G.GetMerchantItemInfo(slot)
			if price == nil then price = p end
			if stack == nil then stack = s end
			if numAvail == nil then numAvail = na end
			if extended == nil then extended = e end
		end
		if not (readable(itemID) and type(itemID) == "number" and itemID > 0) then
			local link = _G.GetMerchantItemLink and _G.GetMerchantItemLink(slot)
			if readable(link) and type(link) == "string" then
				itemID = tonumber(link:match("item:(%d+)"))
			end
		end
		if readable(itemID) and readable(price) and readable(stack) and readable(numAvail) and readable(extended)
			and type(itemID) == "number" and itemID > 0
			and not extended
			and type(price) == "number" and price > 0 then
			local st = (type(stack) == "number" and stack > 0) and stack or 1
			local exactUnit = price / st
			local unitCopper = math.max(1, math.floor(exactUnit + 0.5))
			local limited = (type(numAvail) == "number" and numAvail >= 0) or false
			local prevChar = charMap and charMap[itemID]
			if charMap then
				if type(prevChar) ~= "table" or prevChar.price ~= unitCopper
					or (prevChar.limited == true) ~= limited
					or prevChar.bartering ~= barteringRank
					or (prevChar.repDisc == true) ~= repDisc
					or prevChar.repEligible ~= repEligible then
					charMap[itemID] = {
						price = unitCopper,
						limited = limited,
						bartering = barteringRank,
						repDisc = repDisc,
						repEligible = repEligible,
					}
					changed = true
				end
			end
			if not limited then
				local basePrice = (combinedMult > 0) and math.max(1, math.floor((exactUnit / combinedMult) + 0.5)) or unitCopper
				local prevGlob = db.liveVendorBuyGlobal[itemID]
				local finalRepEligible = repEligible
				if type(prevGlob) == "table" and prevGlob.repEligible == true and finalRepEligible == false
					and prevGlob.basePrice == basePrice then
					finalRepEligible = true
				end
				local priceChanged = type(prevGlob) ~= "table"
					or prevGlob.basePrice ~= basePrice
					or prevGlob.limited == true
					or prevGlob.repEligible ~= finalRepEligible
				if priceChanged
					or (vendorName and (type(prevGlob) ~= "table" or prevGlob.vendorName ~= vendorName))
					or (npcID and (type(prevGlob) ~= "table" or prevGlob.npcID ~= npcID)) then
					db.liveVendorBuyGlobal[itemID] = {
						basePrice = basePrice,
						limited = false,
						repEligible = finalRepEligible,
						faction = playerFaction or (type(prevGlob) == "table" and prevGlob.faction or nil),
						seasonal = (type(prevGlob) == "table" and prevGlob.seasonal) or nil,
						repGated = (type(prevGlob) == "table" and prevGlob.repGated) or nil,
						vendorName = vendorName or (type(prevGlob) == "table" and prevGlob.vendorName or nil),
						npcID = npcID or (type(prevGlob) == "table" and prevGlob.npcID or nil),
					}
					if priceChanged then
						changed = true
					end
				end
			end
			captured = captured + 1
		end
	end

	if changed and ns.InvalidatePriceCache then
		ns.InvalidatePriceCache()
	end
	return captured
end

-- Returns unitCopper (or nil), isLiveObserved (boolean: true when already observed on live WoW: Forever vendor).
-- Optional barteringRankOverride: number (0..2) for simulation, false for undiscounted base, nil for live rank.
-- Optional honoredDiscountOverride: boolean (true=Honored 10% rep discount, false=none), nil for existing behavior.
function ns.GetVendorBuyPrice(itemID, staticCopper, allowLimited, barteringRankOverride, honoredDiscountOverride)
	local ec = ns._evalCache
	local db = ns.GetDB and ns.GetDB()
	local isDefaultOverrides = (barteringRankOverride == nil and honoredDiscountOverride == nil)
	local effBarter, autoHonored, expectedRepDisc, combinedMult
	if ec and isDefaultOverrides then
		local vd = ec.vendorDiscount
		local dbBarterOv = db and db.barteringOverride
		local dbHonoredOv = db and db.vendorHonoredDiscount
		if vd and vd.db == db and vd.barterOv == dbBarterOv and vd.honoredOv == dbHonoredOv then
			effBarter, autoHonored, expectedRepDisc, combinedMult = vd[1], vd[2], vd[3], vd[4]
		else
			if vd then
				ec.vendorBuy = {}
			end
			effBarter, autoHonored = ns.GetEffectiveVendorDiscount(nil, nil)
			local barterMult = 1 - 0.05 * effBarter
			local repMult = 1.0
			if type(dbHonoredOv) == "boolean" then
				expectedRepDisc = (autoHonored == true)
				repMult = expectedRepDisc and 0.90 or 1.0
			elseif autoHonored == true then
				expectedRepDisc = true
				repMult = 0.90
			end
			combinedMult = barterMult * repMult
			ec.vendorDiscount = {
				effBarter, autoHonored, expectedRepDisc, combinedMult,
				db = db, barterOv = dbBarterOv, honoredOv = dbHonoredOv,
			}
		end
	else
		effBarter, autoHonored = ns.GetEffectiveVendorDiscount(barteringRankOverride, honoredDiscountOverride)
		local barterMult = 1 - 0.05 * effBarter
		local repMult = 1.0
		if honoredDiscountOverride ~= nil then
			expectedRepDisc = (honoredDiscountOverride == true)
			repMult = expectedRepDisc and 0.90 or 1.0
		elseif db and type(db.vendorHonoredDiscount) == "boolean" then
			expectedRepDisc = (autoHonored == true)
			repMult = expectedRepDisc and 0.90 or 1.0
		elseif autoHonored == true then
			expectedRepDisc = true
			repMult = 0.90
		end
		combinedMult = barterMult * repMult
	end

	if not validItemID(itemID) then
		local sc = finiteNumber(staticCopper)
		if sc and sc > 0 then
			return math.max(1, math.floor(sc * combinedMult + 0.5)), false
		end
		return nil, false
	end

	local staticReagent = ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[itemID]
	local canMemoItem = ec ~= nil and isDefaultOverrides and not allowLimited
		and (staticCopper == nil or staticCopper == staticReagent)
	if canMemoItem then
		local vCache = ec.vendorBuy
		if vCache then
			local hit = vCache[itemID]
			if hit ~= nil then
				if hit == false then return nil, false end
				return hit[1], hit[2]
			end
		end
	end

	local isKnownVendorReagent = (staticReagent ~= nil)
	local explicitlyLimited = false
	local outPrice, outLive = nil, false
	if db then
		local charKey = currentVendorCharKey()
		local charEntry = charKey and db.liveVendorBuy and db.liveVendorBuy[charKey] and db.liveVendorBuy[charKey][itemID]
		if type(charEntry) == "table" and charEntry.limited == true then
			explicitlyLimited = true
		end
		local charPrice = readSavedVendorBuyEntry(charEntry, allowLimited == true, isKnownVendorReagent, effBarter, expectedRepDisc)
		if charPrice then
			outPrice, outLive = charPrice, true
		else
			local globEntry = db.liveVendorBuyGlobal and db.liveVendorBuyGlobal[itemID]
			if type(globEntry) == "table" and globEntry.limited == true then
				explicitlyLimited = true
			end
			local globPrice = readGlobalVendorBuyEntry(globEntry, allowLimited == true, isKnownVendorReagent, combinedMult, effBarter, expectedRepDisc)
			if globPrice then
				outPrice, outLive = globPrice, true
			end
		end
	end
	if not outPrice and (allowLimited == true or not explicitlyLimited) then
		local fallback = staticCopper
		if fallback == nil then
			fallback = staticReagent
		end
		if type(fallback) == "number" and fallback > 0 then
			outPrice, outLive = math.max(1, math.floor(fallback * combinedMult + 0.5)), false
		end
	end

	if canMemoItem then
		local vCache = ec.vendorBuy
		if not vCache then
			vCache = {}
			ec.vendorBuy = vCache
		end
		vCache[itemID] = outPrice and { outPrice, outLive } or false
	end
	return outPrice, outLive
end

function ns.GetVendorVsAHChoice(itemID, opts)
	opts = type(opts) == "table" and opts or {}
	local barteringRank, hasHonored, combinedMult, discountLabel = ns.GetEffectiveVendorDiscount(opts.barteringOverride, opts.honoredOverride)
	local staticCopper = finiteNumber(opts.staticCopper) or (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[itemID]) or nil
	local vendorUnit, vendorIsLive = ns.GetVendorBuyPrice(itemID, staticCopper, opts.allowLimited == true, barteringRank, hasHonored)
	local ahUnit = finiteNumber(opts.liveAHUnit)
	local ahSource = nil
	if ahUnit and ahUnit > 0 then
		ahUnit = math.floor(ahUnit + 0.5)
		ahSource = "Live AH"
	else
		ahUnit = nil
		if validItemID(itemID) and type(ns.GetItemMarketPrice) == "function" then
			local econOv = opts.econOverride or opts.economy or opts.econKey
			local mkt, src = ns.GetItemMarketPrice(itemID, econOv)
			mkt = finiteNumber(mkt)
			if mkt and mkt > 0 then
				ahUnit = math.floor(mkt + 0.5)
				ahSource = src or "AH"
			end
		end
	end
	local isVendorItem = (vendorUnit ~= nil and vendorUnit > 0) and true or false
	local route = "ah"
	local savingsPerUnit, overpayPerUnit = 0, 0
	if isVendorItem then
		if ahUnit and ahUnit > 0 and ahUnit < vendorUnit then
			route = "ah"
			savingsPerUnit = vendorUnit - ahUnit
		else
			route = "vendor"
			if ahUnit and ahUnit > vendorUnit then
				savingsPerUnit = ahUnit - vendorUnit
				overpayPerUnit = ahUnit - vendorUnit
			end
		end
	end
	return {
		route = route,
		isVendorItem = isVendorItem,
		vendorUnit = vendorUnit,
		vendorIsLive = vendorIsLive == true,
		ahUnit = ahUnit,
		ahSource = ahSource,
		savingsPerUnit = savingsPerUnit,
		overpayPerUnit = overpayPerUnit,
		barteringRank = barteringRank,
		hasHonored = hasHonored,
		combinedMult = combinedMult,
		discountLabel = discountLabel,
	}
end

---------------------------------------------------------------------------------------------------
-- Tooltip Craft Cost (Disenchant rules & EV live in Disenchant.lua)

-- Tooltip helper delegating to Calculators.lua (ns.GetItemCraftOption) with persistent epoch-cleared memo.
function ns.GetTooltipCraftCost(itemID)
	local id = validItemID(itemID)
	if not id then return nil end
	local hit = tooltipCraftMemo[id]
	if hit ~= nil then
		return hit ~= false and hit or nil
	end
	if not (ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[id] and ns.GetItemCraftOption) then
		return nil
	end
	ns.BeginEval()
	local okOpt, opt = pcall(ns.GetItemCraftOption, id, {})
	ns.EndEval()
	if not okOpt then opt = nil end
	local rawUnit = nil
	if type(opt) == "table" then
		local uc = finiteNumber(opt.unitCraftCost)
		if uc and uc > 0 then
			rawUnit = uc
		else
			local fb = finiteNumber(opt.unitCost)
			if fb and fb > 0 then rawUnit = fb end
		end
	end
	local unit = rawUnit and math.floor(rawUnit + 0.5) or nil
	tooltipCraftMemo[id] = unit or false
	return unit
end

-- Returns unitCost (copper or nil), sourceLabel, isVendor (bool)
function ns.GetReagentUnitCost(itemID, econOverride)
	if not validItemID(itemID) then return nil, nil, false end
	local ec = ns._evalCache
	local ov = normalizeEconOverrideArg(econOverride)
	local ek = nil
	if not ov then
		if ec then
			local hit = ec.reagentCost[itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil,
					hit[2] ~= false and hit[2] or nil,
					hit[3]
			end
		end
	else
		local econ = resolveEconomyForPricing(ov)
		ek = econ and econ.effectiveKey or nil
		if ec and ek and ec.reagentCostByEcon and ec.reagentCostByEcon[ek] then
			local hit = ec.reagentCostByEcon[ek][itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil,
					hit[2] ~= false and hit[2] or nil,
					hit[3]
			end
		end
	end
	local vendorPrice = ns.GetVendorBuyPrice(itemID, ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[itemID], false)
	local ahPrice, ahSource = ns.GetItemMarketPrice(itemID, ov)
	local uCost, uSrc, isVend
	if vendorPrice and ahPrice then
		if vendorPrice <= ahPrice then
			uCost, uSrc, isVend = vendorPrice, "Vendor", true
		else
			uCost, uSrc, isVend = ahPrice, ahSource, false
		end
	elseif vendorPrice then
		uCost, uSrc, isVend = vendorPrice, "Vendor", true
	else
		uCost, uSrc, isVend = ahPrice, ahSource, false
	end
	if ec then
		local packed = { uCost ~= nil and uCost or false, uSrc ~= nil and uSrc or false, isVend }
		if not ov then
			ec.reagentCost[itemID] = packed
		elseif ek then
			ec.reagentCostByEcon = ec.reagentCostByEcon or {}
			ec.reagentCostByEcon[ek] = ec.reagentCostByEcon[ek] or {}
			ec.reagentCostByEcon[ek][itemID] = packed
		end
	end
	return uCost, uSrc, isVend
end

-- Number of listings / units on the Auction House (most recent wins between Live AH and Local Snapshot)
local function computeNumListed(itemID, econOverride)
	local econ = resolveEconomyForPricing(econOverride)
	if not econ or not econ.effectiveKey then return nil end
	local _, liveRec, livePoolAt = ns.QueryLiveAH(itemID, econ.effectiveKey)
	local _, snapRec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
	local snapNum = extractSnapListed(snapRec)
	local liveAt, liveIsRecent, snapAt = extractTimestamps(liveRec, snapRec, livePoolAt)
	local liveQty = (liveRec and not liveRec.absent and liveRec.qty ~= nil) and liveRec.qty or nil

	if liveIsRecent and liveRec and liveRec.absent then
		if snapNum ~= nil and snapAt > liveAt then
			return snapNum
		end
		return 0
	end

	if snapNum ~= nil and (liveQty == nil or snapAt > liveAt) then
		return snapNum
	end
	if liveQty ~= nil then
		return liveQty
	end
	if liveRec and liveRec.absent then
		return 0
	end
	return nil
end

function ns.GetNumListed(itemID, econOverride)
	if not validItemID(itemID) then return nil end
	local ec = ns._evalCache
	local ov = normalizeEconOverrideArg(econOverride)
	local ek = nil
	if not ov then
		if ec then
			local hit = ec.numListed[itemID]
			if hit ~= nil then
				return hit ~= false and hit or nil
			end
		end
	else
		local econ = resolveEconomyForPricing(ov)
		ek = econ and econ.effectiveKey or nil
		if ec and ek and ec.numListedByEcon and ec.numListedByEcon[ek] then
			local hit = ec.numListedByEcon[ek][itemID]
			if hit ~= nil then
				return hit ~= false and hit or nil
			end
		end
	end
	local can = ns.GetCanonicalItemPrice and ns.GetCanonicalItemPrice(itemID, ov)
	local val
	if can and can.listed ~= nil then
		val = can.listed
	else
		val = computeNumListed(itemID, ov)
	end
	if ec then
		local packed = (val ~= nil) and val or false
		if not ov then
			ec.numListed[itemID] = packed
		elseif ek then
			ec.numListedByEcon = ec.numListedByEcon or {}
			ec.numListedByEcon[ek] = ec.numListedByEcon[ek] or {}
			ec.numListedByEcon[ek][itemID] = packed
		end
	end
	return val
end

-- Daily sales rate from hourly AH snapshots (<=48h fresh, obsHours >= 1, confidence > 0),
-- falling back cleanly to Live AH MarketScan.GetLocalVelocity (>= 2 scan pairs, >= 15m span)
-- and stale snapshot velocity when no local scan velocity is available.
local function computeDailySold(itemID, economy)
	local econKey = (ns.ResolveEconKey or resolveEconKeyCore)(economy)
	if not econKey or econKey == "" then return nil end
	local suppressed = ns.IsLocalSnapshotSuppressed()
	local snapVel = nil
	if not suppressed then
		if ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocity) == "function"
			and ns.Pricing.GetItemSnapshotVelocity ~= ns.Pricing._defaultGetItemSnapshotVelocity then
			snapVel = ns.Pricing.GetItemSnapshotVelocity(itemID, econKey)
		else
			snapVel = getItemSnapshotVelocityRaw(itemID, econKey)
		end
	end
	local hasValidSnap = snapVel and type(snapVel.obsHours) == "number" and snapVel.obsHours >= 1
		and (snapVel.confidence == nil or snapVel.confidence > 0)
	local snapMeta = (not suppressed) and getSnapshotMetaRaw(econKey) or nil
	local now = (type(time) == "function" and tonumber(time())) or 0
	local snapUpdatedAt = (snapMeta and tonumber(snapMeta.updatedAt))
		or (snapVel and tonumber(snapVel.updatedAt)) or 0
	local snapFresh = (not suppressed)
		and ((snapUpdatedAt > 0 and now > 0 and (now - snapUpdatedAt) <= 172800)
			or (snapUpdatedAt == 0 and snapVel ~= nil))
	if snapFresh then
		if hasValidSnap then
			local snapEst = demandNumber(snapVel.estDailySold)
			if snapEst ~= nil then
				return snapEst
			end
		elseif snapVel == nil and snapMeta and snapMeta.velocityTruncated ~= true
			and (tonumber(snapMeta.velocityObsHours) or 0) >= 12 then
			local _, snapRec = ns.QueryLocalSnapshot(itemID, econKey)
			if snapRec and (tonumber(snapRec.qty) or 0) > 0 then
				return 0
			end
		end
	end
	local ms = ns.MarketScan
	if ms and type(ms.GetLocalVelocity) == "function" then
		local ok, vel = pcall(ms.GetLocalVelocity, itemID, econKey)
		if ok and readable(vel) and type(vel) == "table" then
			local pairsCount = tonumber(vel.scanPairs) or 0
			local localEst = demandNumber(vel.clearsPerDay)
			if pairsCount >= 2 and localEst ~= nil then
				return localEst
			end
		end
	end
	if (not snapFresh) and (not suppressed) and hasValidSnap then
		return demandNumber(snapVel.estDailySold)
	end
	return nil
end

function ns.GetDailySold(itemID, econOverride)
	if not validItemID(itemID) then return nil end
	local ec = ns._evalCache
	local ov = normalizeEconOverrideArg(econOverride)
	local ek = nil
	if not ov then
		if ec then
			local hit = ec.dailySold[itemID]
			if hit ~= nil then
				return hit ~= false and hit or nil
			end
		end
	else
		local econ = resolveEconomyForPricing(ov)
		ek = econ and econ.effectiveKey or nil
		if ec and ek and ec.dailySoldByEcon and ec.dailySoldByEcon[ek] then
			local hit = ec.dailySoldByEcon[ek][itemID]
			if hit ~= nil then
				return hit ~= false and hit or nil
			end
		end
	end
	local val = computeDailySold(itemID, ov)
	if ec then
		local packed = (val ~= nil) and val or false
		if not ov then
			ec.dailySold[itemID] = packed
		elseif ek then
			ec.dailySoldByEcon = ec.dailySoldByEcon or {}
			ec.dailySoldByEcon[ek] = ec.dailySoldByEcon[ek] or {}
			ec.dailySoldByEcon[ek][itemID] = packed
		end
	end
	return val
end
ns.Pricing._defaultGetDailySold = ns.GetDailySold

-- Single-realm daily sales rate from Blizzard Local Snapshot hourly velocity (share = 1.0)
function ns.GetRealmAdjustedDailySold(itemID, econOverride)
	if not validItemID(itemID) then return nil, nil, 1.0 end
	local ec = ns._evalCache
	local ov = normalizeEconOverrideArg(econOverride)
	local ek = nil
	if not ov then
		if ec and ec.realmDailySold then
			local hit = ec.realmDailySold[itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil,
					hit[2] ~= false and hit[2] or nil,
					hit[3]
			end
		end
	else
		local econ = resolveEconomyForPricing(ov)
		ek = econ and econ.effectiveKey or nil
		if ec and ek and ec.realmDailySoldByEcon and ec.realmDailySoldByEcon[ek] then
			local hit = ec.realmDailySoldByEcon[ek][itemID]
			if hit then
				return hit[1] ~= false and hit[1] or nil,
					hit[2] ~= false and hit[2] or nil,
					hit[3]
			end
		end
	end
	local est = ns.GetDailySold(itemID, ov)
	if ec then
		local packed = { est ~= nil and est or false, est ~= nil and est or false, 1.0 }
		if not ov then
			if ec.realmDailySold then ec.realmDailySold[itemID] = packed end
		elseif ek then
			ec.realmDailySoldByEcon = ec.realmDailySoldByEcon or {}
			ec.realmDailySoldByEcon[ek] = ec.realmDailySoldByEcon[ek] or {}
			ec.realmDailySoldByEcon[ek][itemID] = packed
		end
	end
	return est, est, 1.0
end

local function computeConservativeAnchor(itemID, econOverride)
	local econ = resolveEconomyForPricing(econOverride)
	if not econ or not econ.effectiveKey then return nil, nil end
	local bodyP, _, _, bodySrc = nil, nil, nil, nil
	if ns.Pricing and type(ns.Pricing.GetNormalizedBodyPrice) == "function" then
		bodyP, _, _, bodySrc = ns.Pricing.GetNormalizedBodyPrice(itemID, econ.effectiveKey)
	end
	local _, snapRec = ns.QueryLocalSnapshot(itemID, econ.effectiveKey)
	if snapRec then
		if type(snapRec.marketValue) == "number" and snapRec.marketValue > 0 then
			-- Conflict M3: reject snapRec.marketValue when co-poisoned >= 2x normalized body
			if bodyP and bodyP > 0 and snapRec.marketValue >= bodyP * 2.0 then
				return bodyP, (bodySrc == "snap_hist" and "Snapshot Historical" or "Normalized Body")
			end
			return math.floor(snapRec.marketValue + 0.5), "Snapshot Market"
		elseif type(snapRec.historical) == "number" and snapRec.historical > 0 then
			if bodyP and bodyP > 0 and bodyP < snapRec.historical then
				return bodyP, (bodySrc == "snap_hist" and "Snapshot Historical" or "Normalized Body")
			end
			return math.floor(snapRec.historical + 0.5), "Snapshot Historical"
		end
	end
	if bodyP and bodyP > 0 then
		return bodyP, "Normalized Body"
	end
	return nil, nil
end

-- Caps spot AH buyout spikes against Local Snapshot market / historical value
function ns.GetConservativeSaleUnitPrice(itemID, rawAHUnit, econOverride)
	if not itemID or itemID <= 0 or type(rawAHUnit) ~= "number" or rawAHUnit <= 0 then
		return rawAHUnit, false, nil
	end
	local spot = math.floor(rawAHUnit + 0.5)
	local ec = ns._evalCache
	local ov = normalizeEconOverrideArg(econOverride)
	local ek = nil
	local cap, capSrc = nil, nil
	local hit = nil
	if not ov then
		hit = ec and ec.conservativeAnchor and ec.conservativeAnchor[itemID]
	else
		local econ = resolveEconomyForPricing(ov)
		ek = econ and econ.effectiveKey or nil
		hit = ec and ek and ec.conservativeAnchorByEcon and ec.conservativeAnchorByEcon[ek] and ec.conservativeAnchorByEcon[ek][itemID]
	end
	if hit then
		cap = hit[1] ~= false and hit[1] or nil
		capSrc = hit[2] ~= false and hit[2] or nil
	else
		cap, capSrc = computeConservativeAnchor(itemID, ov)
		if ec then
			local packed = { cap ~= nil and cap or false, capSrc ~= nil and capSrc or false }
			if not ov then
				if ec.conservativeAnchor then ec.conservativeAnchor[itemID] = packed end
			elseif ek then
				ec.conservativeAnchorByEcon = ec.conservativeAnchorByEcon or {}
				ec.conservativeAnchorByEcon[ek] = ec.conservativeAnchorByEcon[ek] or {}
				ec.conservativeAnchorByEcon[ek][itemID] = packed
			end
		end
	end
	if cap and cap > 0 and cap < spot then
		return cap, true, capSrc
	end
	return spot, false, nil
end

local itemEvalFields = {"canonicalPrice", "mktPrice", "reagentCost", "lastKnownAH", "vendorSell",
	"vendorBuy", "numListed", "dailySold", "itemNames", "itemIcons",
	"conservativeAnchor", "wealthAnchor", "realmDailySold", "maxStack"}

local itemEvalByEconFields = {"canonicalByEcon", "wealthAnchorByEcon", "mktPriceByEcon", "reagentCostByEcon",
	"lastKnownAHByEcon", "numListedByEcon", "dailySoldByEcon", "conservativeAnchorByEcon", "realmDailySoldByEcon"}

function ns.InvalidateEvalItem(bank, itemID)
	if bank then
		for _, field in ipairs(itemEvalFields) do
			local cache = bank[field]
			if cache then cache[itemID] = nil end
		end
		for _, field in ipairs(itemEvalByEconFields) do
			local byEcon = bank[field]
			if type(byEcon) == "table" then
				for _, byItem in pairs(byEcon) do
					if type(byItem) == "table" then byItem[itemID] = nil end
				end
			end
		end
	end
	for _, items in pairs(multiDemandCache.byEcon) do
		local node = items[itemID]
		if node then
			unlinkMultiDemandNode(node)
			items[itemID] = nil
		end
	end
end

function ns.InvalidateEvalCrafts(bank)
	-- These caches use composite or reagent-table keys, and can include nested crafts.
	if bank then bank.craftOpt, bank.smartCraft, bank.candidates = {}, {}, {} end
end
local function localScanStamp(itemID, econKey)
	local db = ns.GetDB()
	local ahHist = (readable(db) and type(db) == "table" and readable(db.ahHistory) and type(db.ahHistory) == "table") and db.ahHistory or nil
	local ahLotPrev = (readable(db) and type(db) == "table" and readable(db.ahLotPrev) and type(db.ahLotPrev) == "table") and db.ahLotPrev or nil
	local history = (ahHist and readable(ahHist[econKey]) and type(ahHist[econKey]) == "table") and ahHist[econKey] or nil
	local lots = (ahLotPrev and readable(ahLotPrev[econKey]) and type(ahLotPrev[econKey]) == "table") and ahLotPrev[econKey] or nil
	local ringRaw = history and history[itemID]
	local ring = (ns.MarketScan and ns.MarketScan.ReadHistory and ns.MarketScan.ReadHistory(ringRaw))
		or (type(ringRaw) == "table" and ringRaw or nil)
	local last = ring and ring[#ring]
	local lot = lots and lots[itemID]
	local hasLocal = (ring and #ring > 0) or (lot and type(lot.t) == "number") or false
	return last and last.t or 0, last and last.p, last and last.q,
		lot and lot.t or 0, lot and lot.p, lot and lot.q, ring, hasLocal
end

local function localScanExpiry(ring, now)
	if not ring then return nil end
	local expiry
	for _, sample in ipairs(ring) do
		local stamp = sample and sample.t
		if type(stamp) == "number" and stamp <= now and stamp >= now - 72*3600 then
			local boundary = stamp + 72*3600 + 1
			if not expiry or boundary < expiry then expiry = boundary end
		end
	end
	return expiry
end

local personal7dCache = { model = nil, version = nil, storeDB = nil, modelGen = nil, day = nil, byEcon = {} }

local function getAnalyticsLedgerStamp()
	local day = (type(time) == "function" and math.floor(time() / 86400)) or 0
	local analytics = ns.Analytics
	if not readable(analytics) or type(analytics) ~= "table" then return nil, nil, nil, nil, day end
	local model = analytics.Model
	if not readable(model) or type(model) ~= "table" then return nil, nil, nil, nil, day end
	local store = analytics.Store
	if readable(store) and type(store) == "table" and store.readOnly == true then
		return nil, nil, nil, nil, day
	end
	local ver, storeDB = 0, nil
	if readable(store) and type(store) == "table" then
		if store.ahSalesVersion ~= nil and (store._trackedAccountingVersion == nil or store.accountingVersion == store._trackedAccountingVersion) then
			ver = store.ahSalesVersion
		else
			ver = store.accountingVersion or store.version or 0
		end
		storeDB = readable(store.db) and store.db or nil
	end
	local modelGen = readable(model.generation) and model.generation or 0
	return model, ver, storeDB, modelGen, day
end

local function getPersonal7dByID(econKey, model, ver, storeDB, modelGen, day)
	if not model or type(model.GetItemStats) ~= "function" or type(model.Compute) ~= "function" then
		return nil
	end
	if personal7dCache.model ~= model or personal7dCache.version ~= ver
		or personal7dCache.storeDB ~= storeDB or personal7dCache.modelGen ~= modelGen
		or personal7dCache.day ~= day then
		personal7dCache.model = model
		personal7dCache.version = ver
		personal7dCache.storeDB = storeDB
		personal7dCache.modelGen = modelGen
		personal7dCache.day = day
		personal7dCache.byEcon = {}
	end
	local byID = personal7dCache.byEcon[econKey]
	if byID ~= nil then
		return byID
	end
	local ok, res = pcall(model.Compute, "items", {
		char = "all", econ = econKey, period = "7d", source = "AH", knownCostOnly = false,
	})
	byID = {}
	if ok and readable(res) and type(res) == "table" then
		if type(res.byItemID) == "table" then
			byID = res.byItemID
		elseif type(res.rows) == "table" then
			for _, r in ipairs(res.rows) do
				if readable(r) and type(r) == "table" then
					local rid = demandNumber(r.itemID)
					if rid then byID[rid] = r end
				end
			end
		end
	end
	personal7dCache.byEcon[econKey] = byID
	return byID
end

local function queryPersonalDailySold(itemID, econKey, model, ver, storeDB, modelGen, day)
	if not model then return 0, nil end
	-- O(1) per-economy cached 7d AH table when full Analytics.Model (with GetItemStats + Compute) is loaded.
	local byID = getPersonal7dByID(econKey, model, ver, storeDB, modelGen, day)
	if byID ~= nil then
		local rec = byID[itemID]
		if readable(rec) and type(rec) == "table" then
			local ahSold = demandNumber(rec.ahSold) or demandNumber(rec.sold)
			if ahSold and ahSold > 0 then
				return ahSold / 7, ver
			end
			local vel = demandNumber(rec.ahVelocity) or demandNumber(rec.velocity)
			if vel and vel > 0 then
				return vel, ver
			end
		end
		return 0, ver
	end
	-- Direct GetItemDetail fallback when only GetItemDetail is exposed/mocked.
	if type(model.GetItemDetail) == "function" then
		local ok, det = pcall(model.GetItemDetail, itemID, {
			char = "all", econ = econKey, period = "7d", source = "AH",
		})
		if ok and readable(det) and type(det) == "table" then
			local d7 = readable(det.windows) and type(det.windows) == "table" and det.windows.d7
			local ahSold = demandNumber(det.ahSold)
				or (readable(d7) and type(d7) == "table" and (demandNumber(d7.ahSold) or demandNumber(d7.sold)))
			if ahSold and ahSold > 0 then
				return ahSold / 7, ver
			end
		end
	end
	return 0, ver
end

do
	local SOURCE_LABELS = {
		snapshot       = { full = "AH Snapshots (Est.)",       short = "AH Snap Est." },
		snapshot_zero  = { full = "AH Snapshots (0 sold)",     short = "AH Snap 0" },
		snapshot_stale = { full = "AH Snapshots (Stale)",      short = "AH Snap Stale" },
		local_scan     = { full = "Local AH Scans (Est.)",     short = "Local Scan" },
		personal_floor = { full = "Your AH Sales (Floor)",     short = "Your Sales Floor" },
		tsm            = { full = "TSM Region (Opt-In)",       short = "TSM Region" },
		collecting     = { full = "AH Snapshots (Collecting)", short = "Collecting" },
		none           = { full = "No data",                   short = "No data" },
	}

	local function resolveScopePair(key)
		local entry = SOURCE_LABELS[key] or SOURCE_LABELS.none
		return entry.full, entry.short
	end

	local function formatWindowTags(sourceKey, isNewItem, itemObsHours, localScanPairs, localSpanHours)
		local obsH = (type(itemObsHours) == "number" and itemObsHours > 0) and itemObsHours or 0
		local roundedH = math.max(1, math.floor(obsH + 0.5))
		if sourceKey == "snapshot" or sourceKey == "snapshot_zero" or sourceKey == "snapshot_stale" then
			if obsH > 0 and obsH < 24 then
				local lbl = string.format("Last 24h (%dh collected)", roundedH)
				local shortLbl = string.format("%dh / 24h", roundedH)
				return lbl, shortLbl
			end
			if isNewItem then
				local dStr = string.format("%.1fd", obsH / 24)
				return "New item - " .. dStr .. " avg", "New " .. dStr
			end
			if obsH >= 144 then
				return "7d avg", "7d avg"
			elseif obsH >= 24 then
				local dStr = string.format("%.1fd", obsH / 24)
				return dStr .. " avg", dStr
			end
			return "7d avg", "7d avg"
		elseif sourceKey == "local_scan" then
			local pairsN = math.max(0, math.floor((tonumber(localScanPairs) or 0) + 0.5))
			local spanH = (type(localSpanHours) == "number" and localSpanHours > 0) and localSpanHours or nil
			if spanH then
				return string.format("%d scan pairs, %.1fh", pairsN, spanH), string.format("%d scan pairs", pairsN)
			end
			return string.format("%d scan pairs", pairsN), string.format("%d scan pairs", pairsN)
		elseif sourceKey == "personal_floor" then
			return "7d personal min", "7d personal"
		elseif sourceKey == "tsm" then
			return "Regional avg", "Regional"
		elseif sourceKey == "collecting" then
			return string.format("Last 24h (%dh collected)", roundedH), string.format("%dh / 24h", roundedH)
		end
		return "No data", "No data"
	end

	-- Read-only shared singleton for items with no scan/snapshot/personal demand signal.
	local EMPTY_MULTI_DEMAND = {
		dailySold = nil,
		effectiveDailySold = nil,
		marketDailySold = nil,
		localClearsPerDay = nil,
		localScanPairs = 0,
		localConfidence = "None",
		localSpanHours = nil,
		personalDailySold = 0,
		snapVel = nil,
		snapDailySold = nil,
		snapObsHours = 0,
		velocityObsHours = 0,
		snapConfidence = 0,
		snapRaw7d = 0,
		snapSource = nil,
		demandSource = nil,
		confidence = "None",
		liquidityScore = 0,
		sourceKey = "none",
		displaySourceKey = "none",
		scopeLabel = "No data",
		displayScopeLabel = "No data",
		shortScopeLabel = "No data",
		displayShortScopeLabel = "No data",
		isCollecting = false,
		isPersonalFloored = false,
		itemObsHours = 0,
		econTotalHours = nil,
		snapUpdatedAt = 0,
		est24hSold = nil,
		estSold = nil,
		denomHours = nil,
		isNewItem = false,
		isCommodity = false,
		has24h = false,
	}
	local lastEmptyObsHours = 0
	local lastEmptyMultiDemand = EMPTY_MULTI_DEMAND

	function ns.GetMultiSourceDemand(itemID, econKey)
		if not demandNumber(itemID) or itemID <= 0 or not readable(econKey) then return nil end
		if isPlaceholderEconKey(econKey) then
			econKey = (ns.ResolveEconKey or resolveEconKeyCore)()
		else
			econKey = canonicalizeSnapshotEconKey(econKey)
		end
		if type(econKey) ~= "string" or econKey == "" then return nil end
		local epoch = ns.priceCacheEpoch
		if multiDemandCache.epoch ~= epoch then
			resetMultiDemandCache(epoch)
		end
		local scanAt, scanPrice, scanQty, lotAt, lotPrice, lotQty, ring, hasLocal = localScanStamp(itemID, econKey)
		local analyticsModel, ledgerVer, ledgerDB, modelGen, ledgerDay = getAnalyticsLedgerStamp()
		local byItem = multiDemandCache.byEcon[econKey]
		local cached = byItem and byItem[itemID]
		local now = (type(time) == "function" and tonumber(time())) or 0
		local tsmActive = ns.IsTSMAvailable()
		local suppressed = ns.IsLocalSnapshotSuppressed()
		local customDailyFn = (type(ns.GetDailySold) == "function" and ns.Pricing
			and ns.GetDailySold ~= ns.Pricing._defaultGetDailySold) and ns.GetDailySold or nil
		if (not customDailyFn) and cached and cached.scanAt == scanAt and cached.scanPrice == scanPrice and cached.scanQty == scanQty
			and cached.lotAt == lotAt and cached.lotPrice == lotPrice and cached.lotQty == lotQty
			and cached.analyticsModel == analyticsModel and cached.ledgerVer == ledgerVer
			and cached.ledgerDB == ledgerDB and cached.modelGen == modelGen and cached.ledgerDay == ledgerDay
			and cached.tsmActive == tsmActive
			and cached.suppressed == suppressed
			and (not cached.scanExpiry or (now > 0 and now < cached.scanExpiry))
			and (not cached.snapStaleAt or (now > 0 and now <= cached.snapStaleAt)) then
			touchMultiDemandNode(cached)
			return cached.result ~= false and cached.result or nil
		end
		local velocity = hasLocal and ns.MarketScan and ns.MarketScan.GetLocalVelocity
			and ns.MarketScan.GetLocalVelocity(itemID, econKey) or nil

		local rawSnapVel = nil
		if not suppressed then
			if ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocity) == "function"
				and ns.Pricing.GetItemSnapshotVelocity ~= ns.Pricing._defaultGetItemSnapshotVelocity then
				rawSnapVel = ns.Pricing.GetItemSnapshotVelocity(itemID, econKey, true)
			else
				rawSnapVel = getItemSnapshotVelocityRaw(itemID, econKey)
			end
		end
		local snapMeta = (not suppressed) and getSnapshotMetaRaw(econKey) or nil
		local velocityObsHours = (snapMeta and demandNumber(snapMeta.velocityObsHours)) or 0
		local econTotalHours = (snapMeta and type(snapMeta.velocityTotalHoursX10) == "number" and snapMeta.velocityTotalHoursX10 > 0)
			and (snapMeta.velocityTotalHoursX10 / 10) or nil
		local econRoundedHours = (econTotalHours and econTotalHours > 0)
			and math.max(1, math.floor(econTotalHours + 0.5)) or velocityObsHours
		local velTruncated = (snapMeta and snapMeta.velocityTruncated == true) or false
		local snapUpdatedAt = (snapMeta and tonumber(snapMeta.updatedAt))
			or (rawSnapVel and tonumber(rawSnapVel.updatedAt)) or 0
		local snapFresh = (not suppressed)
			and ((snapUpdatedAt > 0 and now > 0 and (now - snapUpdatedAt) <= 172800)
				or (snapUpdatedAt == 0 and rawSnapVel ~= nil))

		if rawSnapVel == nil and customDailyFn ~= nil then
			local okOv, ovRaw = pcall(customDailyFn, itemID)
			local ov = okOv and demandNumber(ovRaw) or nil
			if ov ~= nil then
				rawSnapVel = {
					estDailySold = ov,
					obsHours = math.max(24, velocityObsHours),
					confidence = 3,
					raw7d = 0,
					updatedAt = now,
					source = "override",
				}
				snapUpdatedAt = now
				snapFresh = true
			end
		end

		local snapRec = nil
		if not suppressed then
			local _, rec = ns.QueryLocalSnapshot(itemID, econKey)
			snapRec = rec
		end
		local snapQty = snapRec and demandNumber(snapRec.qty) or nil
		local rawObsH = rawSnapVel and demandNumber(rawSnapVel.obsHours) or 0
		local rawConf = rawSnapVel and demandNumber(rawSnapVel.confidence) or nil
		local isCollecting = (rawSnapVel ~= nil) and (rawConf == 0) and ((demandNumber(rawSnapVel.estDailySold) or 0) <= 0)
		local snapVel, snapDaily = nil, nil
		if rawSnapVel ~= nil and not isCollecting then
			snapDaily = demandNumber(rawSnapVel.estDailySold)
			if snapDaily ~= nil then
				snapVel = rawSnapVel
			end
		end
		local snapObsHours = snapVel and demandNumber(snapVel.obsHours) or 0
		local snapConfidence = snapVel and (demandNumber(snapVel.confidence) or 0) or 0
		local localDaily = velocity and demandNumber(velocity.clearsPerDay) or nil
		local localConf = velocity and velocity.confidence or "None"
		local personalDaily = queryPersonalDailySold(itemID, econKey, analyticsModel, ledgerVer, ledgerDB, modelGen, ledgerDay)
		local observedZero = snapFresh and (not velTruncated) and (rawSnapVel == nil)
			and (velocityObsHours >= 12) and (snapQty ~= nil and snapQty > 0)

		-- Strict single-realm market precedence (no local-scan dilution on fresh <=48h snapshots).
		local marketEst, marketSrc, sourceKey = nil, nil, "none"
		if snapFresh and snapDaily ~= nil then
			marketEst = snapDaily
			marketSrc = "Blizz"
			sourceKey = (snapDaily == 0 and (snapVel.raw7d or 0) == 0) and "snapshot_zero" or "snapshot"
		elseif observedZero then
			snapDaily = 0
			snapObsHours = econRoundedHours
			marketEst = 0
			marketSrc = "Blizz"
			sourceKey = "snapshot_zero"
		elseif localDaily ~= nil then
			marketEst = localDaily
			marketSrc = "Local"
			sourceKey = "local_scan"
		elseif (not snapFresh) and snapDaily ~= nil then
			marketEst = snapDaily
			marketSrc = "Blizz"
			sourceKey = "snapshot_stale"
		elseif tsmActive then
			local curEcon = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo() or nil
			local activeEconKey = ns.DetectActiveEconomy and ns.DetectActiveEconomy()
			local ekLow = econKey:lower()
			local isActiveEcon = (curEcon and curEcon.isActive and type(curEcon.effectiveKey) == "string" and curEcon.effectiveKey:lower() == ekLow)
				or (type(activeEconKey) == "string" and activeEconKey:lower() == ekLow)
			if isActiveEcon then
				local bundle = ns.QueryTSMMarketBundle(itemID)
				if bundle and type(bundle.regionSoldPerDay) == "number" and bundle.regionSoldPerDay > 0 then
					marketEst = bundle.regionSoldPerDay
					marketSrc = "TSM"
					sourceKey = "tsm"
				end
			end
		end
		if sourceKey == "none" and isCollecting and snapFresh then
			sourceKey = "collecting"
		end

		-- One-way upward personal 7d AH sales floor (never lowers realm volume).
		local effectiveDailySold, demandSource
		if personalDaily > 0 then
			effectiveDailySold = math.max(marketEst or 0, personalDaily)
			if marketSrc == "Blizz" and ((snapDaily or 0) > 0 or (marketEst or 0) > 0) then
				demandSource = "Blizz+You"
			elseif marketSrc == "Local" and (localDaily or 0) > 0 then
				demandSource = "Local+You"
			elseif marketSrc == "TSM" and (marketEst or 0) > 0 then
				demandSource = "TSM+You"
			else
				demandSource = "Personal"
			end
		else
			effectiveDailySold = marketEst
			if effectiveDailySold ~= nil and effectiveDailySold > 0 then
				demandSource = marketSrc
			elseif snapVel or (observedZero and marketSrc == "Blizz") then
				demandSource = "Blizz"
			end
		end

		local isPersonalFloored = (personalDaily > 0) and (marketEst == nil or personalDaily > marketEst)
		local displaySourceKey = isPersonalFloored and "personal_floor" or sourceKey
		local scopeLabel, shortScopeLabel = resolveScopePair(sourceKey)
		local displayScopeLabel, displayShortScopeLabel = resolveScopePair(displaySourceKey)
		local itemObsHours = (snapObsHours > 0 and snapObsHours) or (isCollecting and rawObsH) or 0

		local confidence
		if sourceKey == "snapshot_stale" and personalDaily <= 0 then
			confidence = "Low"
		elseif personalDaily > 0
			or (snapVel and snapConfidence >= 3 and snapObsHours >= 24)
			or localConf == "High" then
			confidence = "High"
		elseif (snapVel and snapObsHours >= 12)
			or (observedZero and marketSrc == "Blizz" and velocityObsHours >= 48)
			or localConf == "Med" then
			confidence = "Med"
		elseif snapVel ~= nil or (observedZero and marketSrc == "Blizz") or localConf == "Low" or marketSrc == "TSM" then
			confidence = "Low"
		else
			confidence = "None"
		end

		local localScanPairs = velocity and velocity.scanPairs or 0
		local result
		if confidence == "None"
			and effectiveDailySold == nil
			and localDaily == nil
			and localScanPairs == 0
			and localConf == "None"
			and personalDaily == 0
			and snapVel == nil
			and snapDaily == nil
			and snapObsHours == 0
			and snapConfidence == 0
			and demandSource == nil
			and not isCollecting then
			if velocityObsHours == 0 then
				result = EMPTY_MULTI_DEMAND
			elseif velocityObsHours == lastEmptyObsHours then
				result = lastEmptyMultiDemand
			else
				result = {
					dailySold = nil,
					effectiveDailySold = nil,
					marketDailySold = nil,
					localClearsPerDay = nil,
					localScanPairs = 0,
					localConfidence = "None",
					localSpanHours = nil,
					personalDailySold = 0,
					snapVel = nil,
					snapDailySold = nil,
					snapObsHours = 0,
					velocityObsHours = velocityObsHours,
					snapConfidence = 0,
					snapRaw7d = 0,
					snapSource = nil,
					demandSource = nil,
					confidence = "None",
					liquidityScore = 0,
					sourceKey = "none",
					displaySourceKey = "none",
					scopeLabel = "No data",
					displayScopeLabel = "No data",
					shortScopeLabel = "No data",
					displayShortScopeLabel = "No data",
					isCollecting = false,
					isPersonalFloored = false,
					itemObsHours = 0,
					econTotalHours = nil,
					snapUpdatedAt = 0,
					est24hSold = nil,
					estSold = nil,
					denomHours = nil,
					isNewItem = false,
					isCommodity = false,
					has24h = false,
				}
				lastEmptyObsHours = velocityObsHours
				lastEmptyMultiDemand = result
			end
		else
			result = {
				dailySold = effectiveDailySold,
				effectiveDailySold = effectiveDailySold,
				marketDailySold = marketEst,
				localClearsPerDay = localDaily,
				localScanPairs = localScanPairs,
				localConfidence = localConf,
				localSpanHours = velocity and demandNumber(velocity.spanHours) or nil,
				personalDailySold = personalDaily,
				snapVel = snapVel,
				snapDailySold = snapDaily,
				snapObsHours = snapObsHours,
				velocityObsHours = velocityObsHours,
				snapConfidence = snapConfidence,
				snapRaw7d = snapVel and snapVel.raw7d or 0,
				snapSource = snapVel and "Blizz" or nil,
				demandSource = demandSource,
				confidence = confidence,
				sourceKey = sourceKey,
				displaySourceKey = displaySourceKey,
				scopeLabel = scopeLabel,
				displayScopeLabel = displayScopeLabel,
				shortScopeLabel = shortScopeLabel,
				displayShortScopeLabel = displayShortScopeLabel,
				isCollecting = isCollecting,
				isPersonalFloored = isPersonalFloored,
				itemObsHours = itemObsHours,
				econTotalHours = econTotalHours,
				snapUpdatedAt = snapUpdatedAt,
				est24hSold = snapVel and snapVel.est24hSold or nil,
				estSold = snapVel and snapVel.estSold or nil,
				denomHours = snapVel and snapVel.denomHours or nil,
				isNewItem = (rawSnapVel and rawSnapVel.isNewItem == true) or false,
				isCommodity = (rawSnapVel and rawSnapVel.isCommodity == true) or false,
				has24h = (snapVel and snapVel.has24h == true) or false,
			}
			local demand = effectiveDailySold or 0
			local supply = snapQty
			if supply == nil then
				supply = demandNumber(scanQty)
			end
			local score = math.min(80, math.log(1 + demand) * (80 / 3))
			if supply ~= nil then
				if supply > 0 then
					score = score + math.min(20, (demand / supply) * 20)
				elseif demand > 0 then
					score = score + 20
				end
			end
			result.liquidityScore = math.max(0, math.min(100, score))
		end

		if not customDailyFn then
			putMultiDemandNode(econKey, itemID, {
				result = result,
				scanAt = scanAt, scanPrice = scanPrice, scanQty = scanQty,
				lotAt = lotAt, lotPrice = lotPrice, lotQty = lotQty,
				analyticsModel = analyticsModel, ledgerVer = ledgerVer,
				ledgerDB = ledgerDB, modelGen = modelGen, ledgerDay = ledgerDay,
				tsmActive = tsmActive,
				suppressed = suppressed,
				scanExpiry = localScanExpiry(ring, now),
				snapStaleAt = (snapFresh and snapUpdatedAt > 0) and (snapUpdatedAt + 172800) or nil,
			})
		end
		return result
	end

	local EMPTY_SALES_DISPLAY_INFO = {
		itemID = nil,
		econKey = nil,
		salesPerDay = nil,
		marketDailySold = nil,
		personalDailySold = 0,
		sourceKey = "none",
		marketSourceKey = "none",
		scopeLabel = "No data",
		shortScopeLabel = "No data",
		marketScopeLabel = "No data",
		marketShortScopeLabel = "No data",
		confidenceLabel = "None",
		windowTag = "No data",
		shortWindowTag = "No data",
		isCollecting = false,
		isPersonalFloored = false,
		isStale = false,
		isNewItem = false,
		isCommodity = false,
		has24h = false,
		itemObsHours = 0,
		econTotalHours = nil,
		velocityObsHours = 0,
		snapUpdatedAt = 0,
		snapAgeSec = nil,
		snapConfidence = 0,
		snapRaw7d = 0,
		est24hSold = nil,
		estSold = nil,
		denomHours = nil,
		localScanPairs = 0,
		localSpanHours = nil,
		localConfidence = "None",
		personalSold7d = 0,
		personalExpired7d = 0,
		personalSellThrough = nil,
		personalCancelChurn = nil,
	}

	function ns.GetSalesDisplayInfo(itemID, econKey, precomputedMd)
		if not demandNumber(itemID) or itemID <= 0 or not readable(econKey) then return nil end
		if isPlaceholderEconKey(econKey) then
			econKey = (ns.ResolveEconKey or resolveEconKeyCore)()
		else
			econKey = canonicalizeSnapshotEconKey(econKey)
		end
		if type(econKey) ~= "string" or econKey == "" then return nil end
		local md = (type(precomputedMd) == "table") and precomputedMd or ns.GetMultiSourceDemand(itemID, econKey)
		if not md then return nil end

		local analyticsModel, ledgerVer, ledgerDB, modelGen, ledgerDay = getAnalyticsLedgerStamp()
		local pByID = getPersonal7dByID(econKey, analyticsModel, ledgerVer, ledgerDB, modelGen, ledgerDay)

		local srcKey = md.displaySourceKey or md.sourceKey or "none"
		local snapUpdatedAt = tonumber(md.snapUpdatedAt) or 0
		if srcKey == "none" and not md.isCollecting and snapUpdatedAt == 0 and (md.personalDailySold or 0) == 0 then
			local hasCachedPersonal = (type(pByID) == "table" and pByID[itemID] ~= nil)
			if not hasCachedPersonal then
				return EMPTY_SALES_DISPLAY_INFO
			end
		end

		local now = (type(time) == "function" and tonumber(time())) or 0
		local snapAgeSec = (snapUpdatedAt > 0 and now >= snapUpdatedAt) and (now - snapUpdatedAt) or nil
		local isSnapBacked = (srcKey == "snapshot" or srcKey == "snapshot_zero" or srcKey == "snapshot_stale" or srcKey == "collecting")
		local isStale = (srcKey == "snapshot_stale") or (isSnapBacked and snapAgeSec ~= nil and snapAgeSec > 172800)

		local pSold, pExp, pST, pChurn = 0, 0, nil, nil
		if type(pByID) == "table" then
			local rec = pByID[itemID]
			if readable(rec) and type(rec) == "table" then
				pSold = demandNumber(rec.ahSold) or demandNumber(rec.sold) or 0
				pExp = demandNumber(rec.expired) or 0
				pST = demandNumber(rec.ahSellThrough) or demandNumber(rec.saleRate)
				pChurn = demandNumber(rec.cancelChurn)
			end
		end
		if pSold == 0 and (md.personalDailySold or 0) > 0 then
			pSold = math.floor(md.personalDailySold * 7 + 0.5)
		end

		local obsH = md.itemObsHours or 0
		local confLabel
		if srcKey == "snapshot" then
			local sc = md.snapConfidence or 0
			confLabel = (sc >= 3 and "High") or (sc == 2 and "Medium") or "Day 1"
		elseif srcKey == "snapshot_zero" then
			confLabel = (obsH >= 72 and "High") or (obsH >= 24 and "Medium") or "Day 1"
		elseif srcKey == "snapshot_stale" then
			confLabel = "Low"
		elseif srcKey == "local_scan" then
			confLabel = (md.localConfidence == "High") and "Medium" or "Low"
		elseif srcKey == "personal_floor" then
			confLabel = (pSold >= 5) and "High" or "Medium"
		elseif srcKey == "tsm" then
			confLabel = "Low"
		elseif srcKey == "collecting" then
			confLabel = "Collecting"
		else
			confLabel = "None"
		end

		local windowTag, shortWindowTag = formatWindowTags(
			srcKey, md.isNewItem == true, obsH, md.localScanPairs, md.localSpanHours
		)
		local displayObsHours = obsH
		if srcKey == "personal_floor" and displayObsHours <= 0 then
			displayObsHours = 168
		elseif srcKey == "local_scan" then
			displayObsHours = md.localSpanHours or 72
		end

		return {
			itemID = itemID,
			econKey = econKey,
			salesPerDay = md.effectiveDailySold,
			marketDailySold = md.marketDailySold,
			personalDailySold = md.personalDailySold or 0,
			sourceKey = srcKey,
			marketSourceKey = md.sourceKey or "none",
			scopeLabel = md.displayScopeLabel or md.scopeLabel or "No data",
			shortScopeLabel = md.displayShortScopeLabel or md.shortScopeLabel or "No data",
			marketScopeLabel = md.scopeLabel or "No data",
			marketShortScopeLabel = md.shortScopeLabel or "No data",
			confidenceLabel = confLabel,
			windowTag = windowTag,
			shortWindowTag = shortWindowTag,
			isCollecting = (srcKey == "collecting"),
			isPersonalFloored = (md.isPersonalFloored == true),
			isStale = isStale,
			isNewItem = (md.isNewItem == true),
			isCommodity = (md.isCommodity == true),
			has24h = (md.has24h == true),
			itemObsHours = displayObsHours,
			econTotalHours = md.econTotalHours,
			velocityObsHours = md.velocityObsHours or 0,
			snapUpdatedAt = snapUpdatedAt,
			snapAgeSec = snapAgeSec,
			snapConfidence = md.snapConfidence or 0,
			snapRaw7d = md.snapRaw7d or 0,
			est24hSold = md.est24hSold,
			estSold = md.estSold,
			denomHours = md.denomHours,
			localScanPairs = md.localScanPairs or 0,
			localSpanHours = md.localSpanHours,
			localConfidence = md.localConfidence or "None",
			personalSold7d = pSold,
			personalExpired7d = pExp,
			personalSellThrough = pST,
			personalCancelChurn = pChurn,
		}
	end
end

---------------------------------------------------------------------------------------------------
-- Dynamic BoP / Sellable Detection & Live Client Recipe Reagent Learner

-- Returns isSellable (boolean), bindReason (string)
function ns.IsItemSellable(outputItemID, staticSellable, isEnchant)
	if isEnchant or not validItemID(outputItemID) then
		return false, "Direct Enchant (Cannot list directly on AH)"
	end
	local ec = ns._evalCache
	local sKey
	if ec then
		sKey = outputItemID * 4 + (staticSellable == false and 1 or (staticSellable == true and 2 or 0))
		local hit = ec.sellable[sKey]
		if hit then
			return hit[1], hit[2]
		end
	end
	local bindType
	if C_Item and C_Item.GetItemInfo then
		bindType = select(14, C_Item.GetItemInfo(outputItemID))
	elseif GetItemInfo then
		bindType = select(14, GetItemInfo(outputItemID))
	end
	if not readable(bindType) then bindType = nil end
	local sellable, reason
	if type(bindType) == "number" then
		-- 0 = None, 1 = Bind on Pickup (Soulbound), 2 = Bind on Equip, 3 = Bind on Use, 4 = Quest
		if bindType == 1 or bindType == 4 then
			sellable, reason = false, "Bind on Pickup (Soulbound)"
		else
			sellable, reason = true, bindType == 2 and "Bind on Equip (Sellable on AH)" or "Tradeable Item (Sellable on AH)"
		end
	else
		if staticSellable == nil then
			ns.RequestItemDataLoad(outputItemID)
		end
		if ns.ITEM_BOP and ns.ITEM_BOP[outputItemID] then
			sellable, reason = false, "Bind on Pickup (Soulbound)"
		elseif staticSellable == false then
			sellable, reason = false, "Bind on Pickup (Soulbound)"
		else
			sellable, reason = true, "Sellable on AH"
		end
	end
	if ec and sKey then
		ec.sellable[sKey] = { sellable, reason }
	end
	return sellable, reason
end

local function sameReagentList(a, b)
	if not readable(a) or not readable(b) or type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
	local mapA = {}
	for i = 1, #a do
		local pair = a[i]
		if not readable(pair) or type(pair) ~= "table" then return false end
		local id, qty = validItemID(pair[1]), finiteNumber(pair[2])
		if not id or not qty or qty <= 0 then return false end
		mapA[id] = (mapA[id] or 0) + qty
	end
	local mapB = {}
	for i = 1, #b do
		local pair = b[i]
		if not readable(pair) or type(pair) ~= "table" then return false end
		local id, qty = validItemID(pair[1]), finiteNumber(pair[2])
		if not id or not qty or qty <= 0 then return false end
		mapB[id] = (mapB[id] or 0) + qty
	end
	for id, qty in pairs(mapA) do
		if mapB[id] ~= qty then return false end
	end
	for id, qty in pairs(mapB) do
		if mapA[id] ~= qty then return false end
	end
	return true
end

local function ensureRecipesBySpellIndex()
	if not ns._recipesBySpell then
		local idx = {}
		for _, rec in ipairs(ns.RECIPES or {}) do
			if rec.spellID and rec.spellID > 0 then
				idx[rec.spellID] = rec
			end
		end
		ns._recipesBySpell = idx
	end
	return ns._recipesBySpell
end

-- Applies live server reagents captured from an open profession window when they differ from catalog data.
function ns.SyncLiveRecipeReagents(spellID, liveReagents, bank)
	spellID = validItemID(spellID)
	if not spellID or not readable(liveReagents) or type(liveReagents) ~= "table" or #liveReagents == 0 then
		return false
	end
	local clean = {}
	for i = 1, #liveReagents do
		local pair = liveReagents[i]
		if not readable(pair) or type(pair) ~= "table" then
			return false
		end
		local id = validItemID(pair[1])
		local qty = finiteNumber(pair[2])
		if not id or not qty or qty <= 0 then
			return false
		end
		clean[i] = { id, qty }
	end
	local bySpell = ensureRecipesBySpellIndex()
	local rec = bySpell[spellID]
	local mpRec = ns.MP and ns.MP.RECIPES_BY_SPELL and ns.MP.RECIPES_BY_SPELL[spellID]
	if not rec and not mpRec then return false end
	local changed = false
	if rec and not sameReagentList(rec.reagents, clean) then
		rec.reagents = clean
		rec._reagentsChecked = true
		changed = true
	end
	if mpRec and not sameReagentList(mpRec.r, clean) then
		local mpCopy = {}
		for i = 1, #clean do mpCopy[i] = { clean[i][1], clean[i][2] } end
		mpRec.r = mpCopy
		changed = true
	end
	if changed then
		for i = 1, #clean do
			ns.ALL_CATALOG_IDS[clean[i][1]] = true
		end
		local db = ns.GetDB()
		if type(db) == "table" then
			if type(db.liveRecipeReagents) ~= "table" then db.liveRecipeReagents = {} end
			db.liveRecipeReagents[spellID] = clean
		end
		if ns.InvalidateCraftDecisionCache then
			ns.InvalidateCraftDecisionCache(bank)
		end
	end
	return changed
end

function ns.RecordRecipeYieldRange(spellID, minMade, maxMade)
	spellID = validItemID(spellID)
	local lo = finiteNumber(minMade)
	local hi = (maxMade ~= nil) and finiteNumber(maxMade) or lo
	if not spellID or not lo or lo <= 0 then return false end
	if maxMade ~= nil and (not hi or hi <= 0) then return false end
	if not hi or hi <= 0 then hi = lo end
	lo = math.floor(lo + 0.5)
	hi = math.floor(hi + 0.5)
	if lo <= 0 or hi <= 0 then return false end
	if lo > hi then lo, hi = hi, lo end
	local bySpell = ensureRecipesBySpellIndex()
	local rec = bySpell[spellID]
	local updated = false
	if rec then
		if rec.minMade ~= lo or rec.maxMade ~= hi then
			rec.minMade, rec.maxMade = lo, hi
			updated = true
		end
	end
	local db = ns.GetDB()
	local baseNum = (rec and finiteNumber(rec.numMade)) or 1
	if type(db) == "table" and (lo ~= hi or lo ~= baseNum) then
		if type(db.learnedRecipeYields) ~= "table" then db.learnedRecipeYields = {} end
		local prev = db.learnedRecipeYields[spellID]
		if type(prev) ~= "table" or prev.min ~= lo or prev.max ~= hi then
			db.learnedRecipeYields[spellID] = { min = lo, max = hi }
			updated = true
		end
	end
	if updated and ns.InvalidateCraftDecisionCache then
		ns.InvalidateCraftDecisionCache(ns.app and ns.app.uiPriceBank or nil)
	end
	return updated
end

function ns.ResolveRecipeYieldRange(recipe)
	if type(recipe) ~= "table" then return 1, 1 end
	local lo = tonumber(recipe.minMade)
	local hi = tonumber(recipe.maxMade)
	local spellID = tonumber(recipe.spellID)
	if (not lo or not hi) and spellID and spellID > 0 then
		local db = ns.GetDB()
		local saved = db and db.learnedRecipeYields and db.learnedRecipeYields[spellID]
		if type(saved) == "table" and tonumber(saved.min) and tonumber(saved.min) > 0 then
			lo = math.floor(tonumber(saved.min) + 0.5)
			hi = math.floor(tonumber(saved.max or saved.min) + 0.5)
			if lo > hi then lo, hi = hi, lo end
			recipe.minMade, recipe.maxMade = lo, hi
		end
	end
	if (not lo or not hi) and not recipe._yieldChecked and spellID and spellID > 0 and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		recipe._yieldChecked = true
		local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, spellID, false)
		if ok and type(schematic) == "table" then
			local qMin = tonumber(schematic.quantityMin)
			local qMax = tonumber(schematic.quantityMax or qMin)
			if qMin and qMin > 0 then
				lo = math.floor(qMin + 0.5)
				hi = math.max(lo, math.floor((qMax or lo) + 0.5))
				recipe.minMade, recipe.maxMade = lo, hi
				ns.RecordRecipeYieldRange(spellID, lo, hi)
			end
		end
	end
	local base = (tonumber(recipe.numMade) and tonumber(recipe.numMade) > 0) and math.floor(tonumber(recipe.numMade) + 0.5) or 1
	lo = (lo and lo > 0) and lo or base
	hi = (hi and hi >= lo) and hi or lo
	return lo, hi
end

-- Resolves recipe reagents, learning dynamically from WoW's client schematic or tooltip if uncached
function ns.ResolveRecipeReagents(recipe)
	local db = ns.GetDB()
	local liveOverride = db and db.liveRecipeReagents and recipe.spellID and db.liveRecipeReagents[recipe.spellID]
	if type(liveOverride) == "table" and #liveOverride > 0 then
		if not sameReagentList(recipe.reagents, liveOverride) then
			recipe.reagents = liveOverride
			recipe._reagentsChecked = true
			for i = 1, #liveOverride do
				if liveOverride[i] and liveOverride[i][1] then
					ns.ALL_CATALOG_IDS[liveOverride[i][1]] = true
				end
			end
		end
		return recipe.reagents
	end
	if recipe.reagents and #recipe.reagents > 0 then
		return recipe.reagents
	end
	if recipe._reagentsChecked then
		return recipe.reagents or {}
	end
	local cacheKey = recipe.recipeItemID or recipe.spellID
	if db and db.learnedSchematics and cacheKey and db.learnedSchematics[cacheKey] then
		local cached = db.learnedSchematics[cacheKey]
		if #cached > 0 then
			recipe.reagents = cached
			recipe._reagentsChecked = true
			return cached
		end
	end

	-- 1. Try C_Item.GetItemSpell + C_TradeSkillUI.GetRecipeSchematic
	local spellID = recipe.spellID
	if (not spellID or spellID <= 0) and recipe.recipeItemID and C_Item and C_Item.GetItemSpell then
		local ok, first, second = pcall(C_Item.GetItemSpell, recipe.recipeItemID)
		if ok then
			spellID = type(first) == "table" and first.spellID or second
			if type(spellID) == "number" and spellID > 0 then
				recipe.spellID = spellID
			end
		end
	end
	if spellID and spellID > 0 and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, spellID, false)
		if ok and type(schematic) == "table" and type(schematic.reagentSlotSchematics) == "table" then
			local learned = {}
			for _, slot in ipairs(schematic.reagentSlotSchematics) do
				local rg = slot.reagents and slot.reagents[1]
				if rg and rg.itemID and slot.quantityRequired and slot.quantityRequired > 0 then
					learned[#learned + 1] = { rg.itemID, slot.quantityRequired }
					ns.ALL_CATALOG_IDS[rg.itemID] = true
				end
			end
			if #learned > 0 then
				recipe.reagents = learned
				recipe._reagentsChecked = true
				if schematic.quantityMin and schematic.quantityMin > 0 then
					recipe.numMade = schematic.quantityMin
					local qMax = math.max(schematic.quantityMin, tonumber(schematic.quantityMax) or schematic.quantityMin)
					recipe.minMade = schematic.quantityMin
					recipe.maxMade = qMax
					ns.RecordRecipeYieldRange(spellID, schematic.quantityMin, qMax)
				end
				if db and cacheKey then
					db.learnedSchematics = db.learnedSchematics or {}
					db.learnedSchematics[cacheKey] = learned
				end
				return learned
			end
		end
	end

	-- 2. Try C_TooltipInfo.GetItemByID on the recipe item ("Requires Reagent (2), Reagent")
	local hasTooltipAPI = (recipe.recipeItemID and C_TooltipInfo and C_TooltipInfo.GetItemByID) and true or false
	local tooltipLoaded = false
	local sawUnresolvedReagentLine = false
	if hasTooltipAPI then
		local ok, data = pcall(C_TooltipInfo.GetItemByID, recipe.recipeItemID)
		if ok and readable(data) and type(data) == "table" and readable(data.lines) and type(data.lines) == "table" and #data.lines > 0 then
			tooltipLoaded = true
			local rawPrefix = (readable(_G.SPELL_REAGENTS) and type(_G.SPELL_REAGENTS) == "string") and _G.SPELL_REAGENTS or nil
			local reqPrefix = nil
			if rawPrefix and rawPrefix ~= "" then
				reqPrefix = rawPrefix:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", ""):gsub("\194\160", " "):match("^%s*(.-)%s*$")
				if reqPrefix == "" then reqPrefix = nil end
			end
			for _, line in ipairs(data.lines) do
				local txt = line and line.leftText
				if readable(txt) and type(txt) == "string" then
					local clean = txt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\194\160", " "):match("^%s*(.-)%s*$")
					local body = nil
					local isExplicitReagents = false
					if reqPrefix and #clean > #reqPrefix and clean:sub(1, #reqPrefix) == reqPrefix then
						local after = clean:sub(#reqPrefix + 1)
						local lastChar = reqPrefix:sub(-1)
						if lastChar == ":" or after:sub(1, 1) == " " or after:sub(1, 1) == ":" then
							body = after:gsub("^[:%s]+", "")
							if reqPrefix:lower() ~= "requires" then
								isExplicitReagents = true
							end
						end
					end
					if not body or body == "" then
						local mReag = clean:match("^Reagents:%s*(.+)$")
						if mReag then
							body = mReag
							isExplicitReagents = true
						else
							body = clean:match("^Requires%s+(.+)$")
						end
					end
					local skipLine = false
					if not isExplicitReagents and body and body ~= "" then
						if body:find("^Level%s+%d") then
							skipLine = true
						elseif not body:find(",", 1, true) then
							local profCand = body:match("^(.-)%s*%(%d+%)$")
							if profCand and profCand ~= "" and type(ns.PROFESSIONS) == "table" then
								local candLow = profCand:lower()
								for _, p in ipairs(ns.PROFESSIONS) do
									if (p.full and p.full:lower() == candLow) or (p.label and p.label:lower() == candLow) then
										skipLine = true
										break
									end
								end
							end
						end
					end
					if body and body ~= "" and not skipLine then
						local learned = {}
						local totalTokens, resolvedTokens = 0, 0
						for part in body:gmatch("([^,]+)") do
							part = part:match("^%s*(.-)%s*$")
							if part ~= "" then
								totalTokens = totalTokens + 1
								local rname, rqty = part:match("^(.-)%s*%((%d+)%)$")
								if not rname then rname, rqty = part, "1" end
								rname = rname:match("^%s*(.-)%s*$")
								local rid = ns.ITEM_IDS_BY_NAME and ns.ITEM_IDS_BY_NAME[rname]
								if not rid and C_Item and C_Item.GetItemInfoInstant then
									local okI, rawId = pcall(C_Item.GetItemInfoInstant, rname)
									if okI and readable(rawId) then rid = rawId end
								end
								if readable(rid) and type(rid) == "number" and rid > 0 then
									resolvedTokens = resolvedTokens + 1
									learned[#learned + 1] = { rid, tonumber(rqty) or 1 }
								end
							end
						end
						if totalTokens > 0 and resolvedTokens == totalTokens then
							for i = 1, #learned do
								ns.ALL_CATALOG_IDS[learned[i][1]] = true
							end
							recipe.reagents = learned
							recipe._reagentsChecked = true
							if db and cacheKey then
								db.learnedSchematics = db.learnedSchematics or {}
								db.learnedSchematics[cacheKey] = learned
							end
							return learned
						elseif resolvedTokens > 0 or isExplicitReagents then
							sawUnresolvedReagentLine = true
						end
					end
				end
			end
		end
	end

	if not sawUnresolvedReagentLine and (tooltipLoaded or not hasTooltipAPI) then
		recipe._reagentsChecked = true
	end
	return recipe.reagents or {}
end

-- Computes total per-unit crafting cost for a recipe or writ
function ns.ComputeCraftCost(reagents, numMade, fallbackOutputID, econOverride)
	numMade = (finiteNumber(numMade) and numMade > 0) and numMade or 1
	if reagents and #reagents > 0 then
		local sum = 0
		local breakdown = {}
		local complete = true
		for _, pair in ipairs(reagents) do
			local rid, rqty = pair[1], pair[2]
			local unitCost, src, isVendor = ns.GetReagentUnitCost(rid, econOverride)
			local lineCost = unitCost and (unitCost * rqty) or nil
			if lineCost then
				sum = sum + lineCost
			else
				complete = false
			end
			breakdown[#breakdown + 1] = {
				itemID = rid,
				name = ns.ItemName(rid),
				qty = rqty,
				unitCost = unitCost,
				lineCost = lineCost,
				source = src,
				isVendor = isVendor,
			}
		end
		if complete then
			return math.floor((sum / numMade) + 0.5), breakdown, "Reagents"
		end
		return nil, breakdown, nil
	end
	return nil, {}, nil
end

---------------------------------------------------------------------------------------------------
-- Player Profession, Skill Rank, Known Spell & Merchant Reputation Detection

local spellProfSkillCache = nil
local function getSpellProfSkillMap()
	if spellProfSkillCache then return spellProfSkillCache end
	local map = {}
	for _, list in ipairs({ ns.RECIPES or {}, ns.WRITS or {} }) do
		for _, entry in ipairs(list) do
			local sid = tonumber(entry.spellID)
			local pk = entry.prof
			if sid and sid > 0 and pk then
				local sk = tonumber(entry.skill) or 1
				local cur = map[sid]
				if not cur then
					map[sid] = { prof = pk, skill = sk }
				elseif sk > cur.skill then
					cur.skill = sk
				end
			end
		end
	end
	spellProfSkillCache = map
	return map
end

local function scanLivePlayerProfessionsUncached()
	local map = {} -- map[profKey] = currentSkillRank

	local function record(profKey, rank)
		if not profKey then return end
		rank = tonumber(rank) or 1
		if not map[profKey] or rank > map[profKey] then
			map[profKey] = rank
		end
	end

	-- 1. Retail / Forever 16001 GetProfessions()
	if GetProfessions and GetProfessionInfo then
		local ok, p1, p2, arch, fish, cook, fa = pcall(GetProfessions)
		if ok then
			for _, idx in pairs({ p1, p2, arch, fish, cook, fa }) do
				if idx then
					local iok, name, _, rank, _, _, _, skillLine = pcall(GetProfessionInfo, idx)
					if iok then
						if type(name) == "table" then
							skillLine = name.skillLine or name.professionID
							rank = name.skillLevel or name.rank
							name = name.name
						end
						local pkey = skillLine and ns.PROF_BY_SKILLLINE[skillLine]
						if not pkey and type(name) == "string" then
							local low = name:lower()
							for _, p in ipairs(ns.PROFESSIONS) do
								if p.full and p.full:lower() == low then pkey = p.key; break end
							end
						end
						record(pkey, rank)
					end
				end
			end
		end
	end

	-- 2. Classic GetNumSkillLines / GetSkillLineInfo
	if GetNumSkillLines and GetSkillLineInfo then
		local ok, num = pcall(GetNumSkillLines)
		if ok and type(num) == "number" then
			for i = 1, num do
				local iok, sName, isHeader, _, sRank = pcall(GetSkillLineInfo, i)
				if iok and not isHeader and type(sName) == "string" then
					local low = sName:lower()
					for _, p in ipairs(ns.PROFESSIONS) do
						if p.full and p.full:lower() == low then
							record(p.key, sRank)
							break
						end
					end
				end
			end
		end
	end

	-- 3. Fallback spellbook check on Apprentice spells if skill table hasn't populated yet
	for _, p in ipairs(ns.PROFESSIONS) do
		if p.spell and not map[p.key] then
			if (IsPlayerSpell and IsPlayerSpell(p.spell)) or (IsSpellKnown and IsSpellKnown(p.spell)) then
				record(p.key, 1)
			end
		end
	end

	return map
end

local baseGetPlayerProfessions

function ns.GetLivePlayerProfessions()
	if ns.GetPlayerProfessions ~= baseGetPlayerProfessions then
		return ns.GetPlayerProfessions()
	end
	local ec = ns._evalCache
	if ec and ec.liveProfMap then
		return ec.liveProfMap
	end
	local map = scanLivePlayerProfessionsUncached()
	if ec then
		ec.liveProfMap = map
	end
	return map
end

function ns.GetCharProfessions(ch)
	if type(ch) ~= "table" then return {} end
	local ec = ns._evalCache
	local canCache = ec ~= nil and not (ch == ns.activeChar and ns.GetPlayerProfessions ~= baseGetPlayerProfessions)
	if canCache then
		local charProfs = ec.charProfs
		if charProfs and charProfs[ch] then
			return charProfs[ch]
		end
	end
	local out = {}
	if ch == ns.activeChar then
		for pk, rank in pairs(ns.GetLivePlayerProfessions() or {}) do
			if type(rank) == "number" then out[pk] = rank end
		end
	end
	if type(ch.profs) == "table" then
		for pk, rank in pairs(ch.profs) do
			if type(rank) == "number" and rank > (out[pk] or 0) then
				out[pk] = rank
			end
		end
	end
	if type(ch.scannedProfs) == "table" then
		for pk, flag in pairs(ch.scannedProfs) do
			if flag == true and ns.PROF_BY_KEY[pk] and not out[pk] then
				out[pk] = 1
			end
		end
	end
	local spellMap = getSpellProfSkillMap()
	local function inferFromSpells(spellTable)
		if type(spellTable) ~= "table" then return end
		for spID, flag in pairs(spellTable) do
			if flag == true then
				local info = spellMap[tonumber(spID)]
				if info and info.prof and ns.PROF_BY_KEY[info.prof] then
					local cur = out[info.prof] or 0
					local inferred = info.skill or 1
					if inferred > cur then out[info.prof] = math.max(1, inferred) end
				end
			end
		end
	end
	inferFromSpells(ch.knownSpells)
	local mpDB = ns.GetProfessorDB and ns.GetProfessorDB() or _G.MerchantProfessorDB
	local mpKey = (type(ch.name) == "string" and ch.name ~= "" and type(ch.realm) == "string" and ch.realm ~= "")
		and (ch.name .. "-" .. ch.realm) or nil
	if mpDB and type(mpDB.knownSpells) == "table" and mpKey and mpDB.knownSpells[mpKey] then
		inferFromSpells(mpDB.knownSpells[mpKey])
	end
	if canCache then
		ec.charProfs = ec.charProfs or {}
		ec.charProfs[ch] = out
	end
	return out
end

function ns.GetEconomyCharacters(econKey)
	local targetEcon = (ns.ResolveEconKey or resolveEconKeyCore)(econKey)
		or (ns.activeChar and ns.activeChar.economy)
	local cacheKey = targetEcon or "_default"
	local ec = ns._evalCache
	if ec and ec.econChars and ec.econChars[cacheKey] then
		return ec.econChars[cacheKey]
	end
	local list, seen = {}, {}
	local activeCh = ns.activeChar
	if type(activeCh) == "table" and (not targetEcon or not activeCh.economy or activeCh.economy == targetEcon) then
		list[#list + 1] = activeCh
		seen[activeCh] = true
	end
	local db = ns.GetDB()
	local chars = db and db.chars
	if type(chars) == "table" then
		local keys = {}
		for k, c in pairs(chars) do
			if type(c) == "table" and not seen[c] then
				keys[#keys + 1] = tostring(k)
			end
		end
		table.sort(keys)
		for _, k in ipairs(keys) do
			local c = chars[k]
			if type(c) == "table" and not seen[c] then
				local match = false
				if type(c.economy) == "string" and c.economy ~= "" then
					match = (not targetEcon) or (c.economy == targetEcon)
				elseif type(activeCh) == "table" and c.realm ~= nil and c.realm == activeCh.realm
					and c.faction ~= nil and c.faction == activeCh.faction then
					match = (not targetEcon) or (targetEcon:sub(-(#c.faction + 1)) == ("-" .. c.faction))
				end
				if match then
					seen[c] = true
					list[#list + 1] = c
				end
			end
		end
	end
	if ec and ec.econChars then
		ec.econChars[cacheKey] = list
	end
	return list
end

baseGetPlayerProfessions = function(opts)
	local allChars = ns.IsAllCharsCraftableActive(opts)
	local slot = allChars and "all" or "self"
	local ec = ns._evalCache
	if ec and ec.profMapByMode and ec.profMapByMode[slot] then
		return ec.profMapByMode[slot]
	end
	local map = {}
	for pk, rank in pairs(ns.GetLivePlayerProfessions() or {}) do
		if type(rank) == "number" then map[pk] = rank end
	end
	if allChars then
		for _, ch in ipairs(ns.GetEconomyCharacters()) do
			if ch ~= ns.activeChar then
				for pk, rank in pairs(ns.GetCharProfessions(ch)) do
					if type(rank) == "number" and rank > (map[pk] or 0) then
						map[pk] = rank
					end
				end
			end
		end
	end
	if ec and ec.profMapByMode then
		ec.profMapByMode[slot] = map
	end
	return map
end

ns.GetPlayerProfessions = baseGetPlayerProfessions

local function readableTradeVal(v)
	return not ((_G.issecretvalue and _G.issecretvalue(v)) or (type(v) == "table" and _G.issecrettable and _G.issecrettable(v)))
end

local function safeCallBool(fn)
	if type(fn) ~= "function" then return false end
	local ok, val = pcall(fn)
	if not ok or not readableTradeVal(val) then return false end
	return val == true or val == 1
end

function ns.IsForeignTradeSkill()
	local T = _G.C_TradeSkillUI
	if T then
		if safeCallBool(T.IsTradeSkillLinked)
			or safeCallBool(T.IsTradeSkillGuild)
			or safeCallBool(T.IsTradeSkillGuildMember)
			or safeCallBool(T.IsNPCCrafting) then
			return true
		end
	end
	if safeCallBool(_G.IsTradeSkillLinked) or safeCallBool(_G.IsTradeSkillGuild) then
		return true
	end
	return false
end

local function resolveOpenTradeSkillProf(pinfo)
	if not readableTradeVal(pinfo) or type(pinfo) ~= "table" then return nil, nil end
	local pkey = readableTradeVal(pinfo.professionID) and pinfo.professionID and ns.PROF_BY_SKILLLINE[pinfo.professionID] or nil
	if not pkey and readableTradeVal(pinfo.professionName) and type(pinfo.professionName) == "string" then
		local low = pinfo.professionName:lower()
		for _, p in ipairs(ns.PROFESSIONS) do
			if p.full and p.full:lower() == low then pkey = p.key; break end
		end
	end
	local winRank = (readableTradeVal(pinfo.skillLevel) and type(pinfo.skillLevel) == "number" and pinfo.skillLevel > 0) and pinfo.skillLevel or nil
	return pkey, winRank
end

local function getOpenOwnTradeSkillState(pm)
	local ec = ns._evalCache
	if ec and ec.openTS ~= nil then
		return ec.openTS
	end
	local state = false
	local T = _G.C_TradeSkillUI
	if T and T.GetRecipeInfo and not ns.IsForeignTradeSkill()
		and (not T.IsTradeSkillReady or safeCallBool(T.IsTradeSkillReady)) then
		local openProf, winRank = nil, nil
		if T.GetBaseProfessionInfo then
			local pok, pinfo = pcall(T.GetBaseProfessionInfo)
			if pok then openProf, winRank = resolveOpenTradeSkillProf(pinfo) end
		end
		local hasAnyProf = pm and next(pm) ~= nil
		local ownRank = openProf and pm and pm[openProf] or nil
		local foreignRank = hasAnyProf and openProf and (not ownRank or (winRank and winRank > ownRank + 15))
		if not foreignRank then
			local idSet = nil
			if openProf and T.GetAllRecipeIDs then
				local iok, ids = pcall(T.GetAllRecipeIDs)
				if iok and readableTradeVal(ids) and type(ids) == "table" and #ids > 0 then
					idSet = {}
					for _, id in ipairs(ids) do
						if readableTradeVal(id) and type(id) == "number" then
							idSet[id] = true
						end
					end
				end
			end
			state = { prof = openProf, ids = idSet }
		end
	end
	if ec then
		ec.openTS = state
	end
	return state
end

local function canUseLegacyGlobalKnownSpells(db, ch, hasAnyProf)
	return db ~= nil and type(db.knownSpells) == "table" and next(db.knownSpells) ~= nil and ch ~= nil and hasAnyProf == true
end

local function charOwnsToolItem(toolID, ch, isActive)
	if not toolID or toolID <= 0 then return false end
	local tName = ns.ItemName and ns.ItemName(toolID) or nil
	if type(tName) ~= "string" or tName == "" then tName = nil end
	local toolIDStr = tostring(toolID)
	local function bagMapHasTool(tbl)
		if not readable(tbl) or type(tbl) ~= "table" then return false end
		local vNum = tbl[toolID]
		if vNum ~= nil and readableTradeVal(vNum) and (vNum == true or (tonumber(vNum) or 0) > 0) then
			return true
		end
		local vStr = tbl[toolIDStr]
		if vStr ~= nil and readableTradeVal(vStr) and (vStr == true or (tonumber(vStr) or 0) > 0) then
			return true
		end
		if tName then
			local vName = tbl[tName]
			if vName ~= nil and readableTradeVal(vName) and (vName == true or (tonumber(vName) or 0) > 0) then
				return true
			end
		end
		return false
	end
	local containers = { "bags", "boundBags", "bank", "boundBank", "mail", "gear" }
	if type(ch) == "table" then
		for _, k in ipairs(containers) do
			if bagMapHasTool(ch[k]) then
				return true
			end
		end
	end
	local ldb = _G.MerchantMasterLedgerDB
	local inv = (readable(ldb) and type(ldb) == "table" and readable(ldb.inventory) and type(ldb.inventory) == "table") and ldb.inventory or nil
	if inv then
		local snap = nil
		if isActive and ns.app and readable(ns.app.charKey) and type(ns.app.charKey) == "string" and ns.app.charKey ~= "" then
			snap = inv[ns.app.charKey]
		end
		if not snap and type(ch) == "table" and type(ch.name) == "string" and ch.name ~= "" and type(ch.realm) == "string" and ch.realm ~= "" then
			snap = inv[ch.name .. "-" .. ch.realm]
		end
		if not snap and type(ch) == "table" then
			local db = ns.GetDB()
			local chars = db and type(db.chars) == "table" and db.chars or nil
			if chars then
				for ck, rec in pairs(chars) do
					if rec == ch and type(ck) == "string" and inv[ck] then
						snap = inv[ck]
						break
					end
				end
			end
		end
		if readable(snap) and type(snap) == "table" then
			for _, k in ipairs(containers) do
				if bagMapHasTool(snap[k]) then
					return true
				end
			end
		end
	end
	if isActive then
		local fn = (_G.C_Item and type(_G.C_Item.GetItemCount) == "function" and _G.C_Item.GetItemCount)
			or (type(_G.GetItemCount) == "function" and _G.GetItemCount)
			or nil
		if fn then
			local ok, cnt = pcall(fn, toolID, true)
			if ok and readableTradeVal(cnt) and (tonumber(cnt) or 0) > 0 then
				return true
			end
		end
		if type(_G.IsEquippedItem) == "function" then
			local okE, eq = pcall(_G.IsEquippedItem, toolID)
			if okE and readableTradeVal(eq) and eq == true then
				return true
			end
		end
	end
	return false
end

local function checkRecipeKnownOnChar(recipe, ch, pm, isActive)
	if not recipe then return false end
	if recipe.anyChar then return true end
	local hasAnyProf = pm and next(pm) ~= nil
	if hasAnyProf and recipe.prof and ns.PROF_BY_KEY[recipe.prof] and not pm[recipe.prof] then
		return false
	end
	local rawSpellID = (readableTradeVal(recipe.spellID) and recipe.spellID) or (readableTradeVal(recipe.s) and recipe.s) or nil
	local spellID = rawSpellID and tonumber(rawSpellID) or nil
	local toolID = readableTradeVal(recipe.toolItemID) and tonumber(recipe.toolItemID) or nil
	if toolID and toolID > 0 then
		if recipe.prof and ns.PROF_BY_KEY[recipe.prof] then
			local skill = pm and tonumber(pm[recipe.prof]) or nil
			if not skill or skill < (tonumber(recipe.skill) or 1) then
				return false
			end
		end
		if ch and type(ch.knownSpells) == "table" and spellID and ch.knownSpells[spellID] then
			return true
		end
		return charOwnsToolItem(toolID, ch, isActive)
	end
	if recipe.acqType == "start" and recipe.prof and pm and pm[recipe.prof] then
		return true
	end
	local ec = ns._evalCache
	local mpDB = ns.GetProfessorDB and ns.GetProfessorDB() or _G.MerchantProfessorDB
	if isActive then
		if spellID and spellID > 0 then
			if IsPlayerSpell then
				local okS, knownS = pcall(IsPlayerSpell, spellID)
				if okS and readableTradeVal(knownS) and knownS == true then return true end
			end
			if IsSpellKnown then
				local okS, knownS = pcall(IsSpellKnown, spellID)
				if okS and readableTradeVal(knownS) and knownS == true then return true end
			end
			local openTS = getOpenOwnTradeSkillState(pm)
			if openTS and (not openTS.prof or recipe.prof == openTS.prof) then
				local live
				if ec and ec.knownSpell[spellID] ~= nil then
					local cached = ec.knownSpell[spellID]
					if cached ~= "nil" then live = cached end
				else
					local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spellID)
					if ok and readableTradeVal(info) and type(info) == "table" and readableTradeVal(info.learned) and info.learned ~= nil then
						live = (info.learned == true)
						if ec then ec.knownSpell[spellID] = live end
					elseif ec then
						ec.knownSpell[spellID] = "nil"
					end
				end
				if live == true then
					return true
				elseif live == false and openTS.prof and recipe.prof == openTS.prof and openTS.ids and openTS.ids[spellID] then
					return false
				end
			end
			if mpDB and mpDB.knownSpells and ns.MP and ns.MP.GetCharKey then
				local ck = ns.MP.GetCharKey()
				if ck and mpDB.knownSpells[ck] and mpDB.knownSpells[ck][spellID] then
					return true
				end
			end
		end
	else
		if not ch then return false end
		if mpDB and type(mpDB.knownSpells) == "table" and spellID and spellID > 0 then
			local mpKey = (type(ch.name) == "string" and ch.name ~= "" and type(ch.realm) == "string" and ch.realm ~= "")
				and (ch.name .. "-" .. ch.realm) or nil
			if mpKey and mpDB.knownSpells[mpKey] and mpDB.knownSpells[mpKey][spellID] then
				return true
			end
		end
	end
	if ch and (ch.knownSpells or ch.knownOutputs or ch.knownNames) then
		if spellID and spellID > 0 and ch.knownSpells and ch.knownSpells[spellID] then
			return true
		end
		local hasSpellMap = ch.knownSpells and next(ch.knownSpells) ~= nil
		if not spellID or spellID <= 0 or not hasSpellMap then
			local outID = recipe.outputItemID or recipe.requiredItemID
			if outID and outID > 0 and ch.knownOutputs and ch.knownOutputs[outID] then
				return true
			end
			local nm = (recipe.requiredItemName or recipe.name or ""):lower()
			if nm ~= "" and ch.knownNames and ch.knownNames[nm] then
				return true
			end
		end
		if (ch.scannedProfs and next(ch.scannedProfs) ~= nil) or hasSpellMap or not isActive then
			return false
		end
	end
	if isActive then
		local db = ns.GetDB()
		if canUseLegacyGlobalKnownSpells(db, ch, hasAnyProf) and spellID and db.knownSpells[spellID] then
			if hasAnyProf and recipe.prof and pm[recipe.prof] and recipe.skill and recipe.skill > (pm[recipe.prof] + 15) then
				return false
			end
			local fac = (ch and ch.faction) or (UnitFactionGroup and UnitFactionGroup("player")) or nil
			local facCode = (fac == "Alliance" or fac == "A") and "A" or ((fac == "Horde" or fac == "H") and "H" or nil)
			if recipe.fac and recipe.fac ~= "AH" and facCode and recipe.fac ~= facCode then
				return false
			end
			return true
		end
	end
	return false
end

local function formatAltKnownTag(knownInfo)
	if type(knownInfo) ~= "table" or knownInfo.knownOnActive or #(knownInfo.altNames or {}) == 0 then
		return nil
	end
	local alts = knownInfo.altNames
	if #alts > 1 then
		return alts[1] .. " +" .. tostring(#alts - 1)
	end
	return alts[1]
end

do
	local function recipeKnownCacheKey(recipe)
		if not readableTradeVal(recipe) or type(recipe) ~= "table" then
			return recipe
		end
		if recipe.anyChar == true or recipe.acqType == "start"
			or (readableTradeVal(recipe.toolItemID) and tonumber(recipe.toolItemID) ~= nil) then
			return recipe
		end
		local rawSpell = (readableTradeVal(recipe.spellID) and recipe.spellID)
			or (readableTradeVal(recipe.s) and recipe.s)
			or nil
		local sid = rawSpell and tonumber(rawSpell) or nil
		if sid and sid > 0 then
			return sid
		end
		local rawOut = readableTradeVal(recipe.outputItemID) and tonumber(recipe.outputItemID) or nil
		if rawOut and rawOut > 0 then
			local prof = readableTradeVal(recipe.prof) and type(recipe.prof) == "string" and recipe.prof or ""
			if prof ~= "" then
				return "out:" .. tostring(rawOut) .. ":" .. prof
			end
			return "out:" .. tostring(rawOut)
		end
		return recipe
	end

	function ns.GetRecipeKnownInfo(recipe, opts)
		if not recipe then return { known = false, knownOnActive = false, altNames = {} } end
		local allChars = ns.IsAllCharsCraftableActive(opts)
		local slot = allChars and "all" or "self"
		local ec = ns._evalCache
		local cacheBucket = ec and ec.knownInfoByMode and ec.knownInfoByMode[slot]
		local cacheKey = ec and recipeKnownCacheKey(recipe) or nil
		if cacheBucket and cacheKey ~= nil and cacheBucket[cacheKey] then
			return cacheBucket[cacheKey]
		end
		local activeKnown = checkRecipeKnownOnChar(recipe, ns.activeChar, ns.GetLivePlayerProfessions(), true)
		local altNames = {}
		if allChars then
			local seen = {}
			local activeCh = ns.activeChar
			for _, ch in ipairs(ns.GetEconomyCharacters()) do
				if ch ~= activeCh and checkRecipeKnownOnChar(recipe, ch, ns.GetCharProfessions(ch), false) then
					local label = (type(ch.name) == "string" and ch.name ~= "") and ch.name or "Alt"
					if not seen[label] then
						seen[label] = true
						altNames[#altNames + 1] = label
					end
				end
			end
		end
		local info = {
			known = activeKnown or (#altNames > 0),
			knownOnActive = activeKnown,
			altNames = altNames,
		}
		if cacheBucket and cacheKey ~= nil then cacheBucket[cacheKey] = info end
		if ec and ec.knownRecByMode and ec.knownRecByMode[slot] and cacheKey ~= nil then
			ec.knownRecByMode[slot][cacheKey] = info.known
		end
		return info
	end

	function ns.IsRecipeKnown(recipe, opts)
		if not recipe then return false end
		local allChars = ns.IsAllCharsCraftableActive(opts)
		local slot = allChars and "all" or "self"
		local ec = ns._evalCache
		local recBucket = ec and ec.knownRecByMode and ec.knownRecByMode[slot]
		if recBucket then
			local cacheKey = recipeKnownCacheKey(recipe)
			if cacheKey ~= nil then
				local hit = recBucket[cacheKey]
				if hit ~= nil then
					return hit
				end
			end
		end
		return ns.GetRecipeKnownInfo(recipe, opts).known
	end
end
ns._baseIsRecipeKnown = ns.IsRecipeKnown

local COOLDOWN_WINDOW_MAP = {
	[82800]  = { 86400,  "24h" },
	[169200] = { 172800, "48h" },
	[255600] = { 259200, "72h" },
	[259200] = { 259200, "72h" },
	[342000] = { 345600, "4d"  },
}

local SHARED_TRANSMUTE_LIST = {
	17187,   -- Transmute: Arcanite (48h)
	1317279, -- Transmute: Legionite (48h)
	17559,   -- Transmute: Air to Fire (24h)
	17560,   -- Transmute: Fire to Earth (24h)
	17561,   -- Transmute: Earth to Water (24h)
	17562,   -- Transmute: Water to Air (24h)
	17563,   -- Transmute: Undeath to Water (24h)
	17564,   -- Transmute: Water to Undeath (24h)
	17565,   -- Transmute: Life to Earth (24h)
	17566,   -- Transmute: Earth to Life (24h)
}
local INDEPENDENT_TRANSMUTE_SPELLS = { [11479] = true, [11480] = true, [25146] = true }
local SHARED_TRANSMUTE_SPELLS = {}
for _, sid in ipairs(SHARED_TRANSMUTE_LIST) do
	SHARED_TRANSMUTE_SPELLS[sid] = true
end

function ns.GetRecipeBaseCooldown(recipe)
	if type(recipe) ~= "table" then return nil end
	local raw = recipe.cd or recipe.cooldown
	local cd = readableTradeVal(raw) and tonumber(raw) or nil
	local sid = readableTradeVal(recipe.spellID) and recipe.spellID or (readableTradeVal(recipe.s) and recipe.s or nil)
	if (not cd or cd < 60) and ns.MP and ns.MP.RECIPES_BY_SPELL and sid then
		local mpRec = ns.MP.RECIPES_BY_SPELL[sid]
		local mpRaw = mpRec and mpRec.cd
		if readableTradeVal(mpRaw) then
			cd = tonumber(mpRaw)
		end
	end
	if cd and cd >= 60 then return cd end
	return nil
end

function ns.NormalizeCooldownWindow(baseSec)
	baseSec = tonumber(baseSec) or 0
	local hit = COOLDOWN_WINDOW_MAP[baseSec]
	if hit then return hit[1], hit[2] end
	if baseSec >= 3600 then
		return baseSec, string.format("%dh", math.floor(baseSec / 3600 + 0.5))
	end
	return baseSec, string.format("%dm", math.max(1, math.floor(baseSec / 60 + 0.5)))
end

function ns.FormatCooldownRemaining(remSec)
	local s = math.max(0, math.floor((tonumber(remSec) or 0) + 0.5))
	if s >= 3600 then
		local h = math.floor(s / 3600)
		local m = math.floor((s % 3600) / 60)
		if m > 0 then
			return string.format("%dh %dm", h, m)
		end
		return string.format("%dh", h)
	elseif s >= 60 then
		return string.format("%dm", math.floor(s / 60))
	end
	return string.format("%ds", s)
end

function ns.GetRecipeCooldownGroup(recipe)
	if type(recipe) ~= "table" then return nil, nil end
	local rawID = readableTradeVal(recipe.spellID) and recipe.spellID or (readableTradeVal(recipe.s) and recipe.s or nil)
	local spellID = rawID and tonumber(rawID) or nil
	if spellID and INDEPENDENT_TRANSMUTE_SPELLS[spellID] then return nil, nil end
	if spellID and SHARED_TRANSMUTE_SPELLS[spellID] then
		return "alchemy_transmute", "Shared Transmute CD"
	end
	local rname = recipe.name or recipe.n
	if recipe.prof == "alchemy" and type(rname) == "string" and rname:find("^Transmute:")
		and (ns.GetRecipeBaseCooldown(recipe) or 0) >= 82800 then
		return "alchemy_transmute", "Shared Transmute CD"
	end
	return nil, nil
end

local function ensureActiveCharCooldowns()
	local ch = ns.activeChar
	if type(ch) == "table" then
		if type(ch.cooldowns) ~= "table" then ch.cooldowns = {} end
		if type(ch.cooldownGroups) ~= "table" then ch.cooldownGroups = {} end
		return ch.cooldowns, ch.cooldownGroups
	end
	return nil, nil
end

local function rebuildSharedTransmuteCooldownGroup(ch, nowEpoch)
	if type(ch) ~= "table" then return nil end
	if type(ch.cooldowns) ~= "table" then ch.cooldowns = {} end
	if type(ch.cooldownGroups) ~= "table" then ch.cooldownGroups = {} end
	local cds, groups = ch.cooldowns, ch.cooldownGroups
	local now = readableTradeVal(nowEpoch) and tonumber(nowEpoch) or (time and time()) or 0
	local latest
	for _, spellID in ipairs(SHARED_TRANSMUTE_LIST) do
		local raw = cds and cds[spellID]
		local exp = readableTradeVal(raw) and tonumber(raw) or nil
		if exp and exp > now and (not latest or exp > latest) then latest = exp end
	end
	local prevLatest = groups and groups.alchemy_transmute
	if groups then groups.alchemy_transmute = latest end
	if prevLatest ~= latest then
		ns.recipeStateEpoch = (ns.recipeStateEpoch or 1) + 1
	end
	return latest
end

ns.RebuildSharedTransmuteCooldownGroup = rebuildSharedTransmuteCooldownGroup

local function computeLiveStartDurationRem(startTime, duration)
	if not readableTradeVal(startTime) or not readableTradeVal(duration) then return nil, false end
	startTime = tonumber(startTime)
	duration = tonumber(duration)
	if not startTime or not duration then return nil, false end
	if duration == 0 then
		return 0, true
	end
	if duration <= 1.5 or startTime <= 0 then
		return nil, false
	end
	local gt = GetTime and GetTime() or nil
	if not readableTradeVal(gt) or type(gt) ~= "number" then return nil, false end
	local elapsed = gt - startTime
	if elapsed < 0 then
		if startTime > 4000000 and gt < 500000 then
			elapsed = (4294967.296 - startTime) + gt
		else
			elapsed = 0
		end
	end
	local rem = math.max(0, math.min(duration + 60, duration - elapsed))
	return rem, true
end

local function probeLiveSpellCooldown(spellID)
	local sawZero = false
	if _G.C_TradeSkillUI and type(_G.C_TradeSkillUI.GetRecipeCooldown) == "function" then
		local ok, rem = pcall(_G.C_TradeSkillUI.GetRecipeCooldown, spellID)
		if ok and readableTradeVal(rem) and type(rem) == "number" then
			if rem > 1.5 then return rem, true end
			if rem == 0 then sawZero = true end
		end
	end
	if _G.C_Spell and type(_G.C_Spell.GetSpellCooldown) == "function" then
		local ok, info = pcall(_G.C_Spell.GetSpellCooldown, spellID)
		if ok and readableTradeVal(info) and type(info) == "table" then
			local rem, valid = computeLiveStartDurationRem(info.startTime, info.duration)
			if valid then
				if rem > 1.5 then return rem, true end
				sawZero = true
			end
		end
	end
	if type(_G.GetSpellCooldown) == "function" then
		local ok, startTime, duration = pcall(_G.GetSpellCooldown, spellID)
		if ok then
			local rem, valid = computeLiveStartDurationRem(startTime, duration)
			if valid then
				if rem > 1.5 then return rem, true end
				sawZero = true
			end
		end
	end
	if sawZero then return 0, true end
	return nil, false
end

local function probeLiveItemCooldown(itemID)
	local fn = (_G.C_Container and type(_G.C_Container.GetItemCooldown) == "function" and _G.C_Container.GetItemCooldown)
		or (type(_G.GetItemCooldown) == "function" and _G.GetItemCooldown)
		or nil
	if not fn then return nil end
	local ok, startTime, duration = pcall(fn, itemID)
	if not ok or not readableTradeVal(duration) then return nil end
	local dur = tonumber(duration)
	if not dur or dur <= 1.5 then return nil end
	local rem, valid = computeLiveStartDurationRem(startTime, dur)
	if valid and rem and rem > 1.5 then
		return rem
	end
	return nil
end

local function isSiblingTransmuteKnown(sibID)
	if not sibID or sibID <= 0 then return false end
	if IsPlayerSpell then
		local okS, knownS = pcall(IsPlayerSpell, sibID)
		if okS and readableTradeVal(knownS) and knownS == true then return true end
	end
	if IsSpellKnown then
		local okS, knownS = pcall(IsSpellKnown, sibID)
		if okS and readableTradeVal(knownS) and knownS == true then return true end
	end
	local ch = ns.activeChar
	if ch and type(ch.knownSpells) == "table" and ch.knownSpells[sibID] then
		return true
	end
	local rec = ns.MP and ns.MP.RECIPES_BY_SPELL and ns.MP.RECIPES_BY_SPELL[sibID]
	if rec and ns.IsRecipeKnown and ns.IsRecipeKnown(rec, { currentCharOnly = true }) then
		return true
	end
	local db = ns.GetDB and ns.GetDB()
	local livePm = ns.GetLivePlayerProfessions and ns.GetLivePlayerProfessions() or nil
	if canUseLegacyGlobalKnownSpells(db, ch, livePm ~= nil and livePm.alchemy ~= nil) and db.knownSpells[sibID] then
		return true
	end
	return false
end

local function getSavedCharRecipeCooldownRem(ch, spellID, grp, now)
	if type(ch) ~= "table" then return 0 end
	local cds = type(ch.cooldowns) == "table" and ch.cooldowns or nil
	local sharedExp
	if grp == "alchemy_transmute" then sharedExp = rebuildSharedTransmuteCooldownGroup(ch, now) end
	local exp = cds and readableTradeVal(cds[spellID]) and tonumber(cds[spellID]) or nil
	if exp then
		if exp > now then
			return exp - now
		else
			cds[spellID] = nil
		end
	end
	if grp then
		local cdGroups = type(ch.cooldownGroups) == "table" and ch.cooldownGroups or nil
		local gExp
		if grp == "alchemy_transmute" then
			gExp = sharedExp
		elseif cdGroups and readableTradeVal(cdGroups[grp]) then
			gExp = tonumber(cdGroups[grp])
		end
		if gExp then
			if gExp > now then
				return gExp - now
			elseif cdGroups then
				cdGroups[grp] = nil
			end
		end
	end
	return 0
end

local function computeActiveCharCooldownRemaining(recipe, nowEpoch)
	local rawID = recipe and (readableTradeVal(recipe.spellID) and recipe.spellID or (readableTradeVal(recipe.s) and recipe.s)) or nil
	local spellID = rawID and tonumber(rawID) or nil
	if not spellID or spellID <= 0 then return 0, "none" end
	local now = readableTradeVal(nowEpoch) and tonumber(nowEpoch) or (time and time()) or 0
	local isKnown = ns.IsRecipeKnown and ns.IsRecipeKnown(recipe, { currentCharOnly = true }) or false
	local grp = ns.GetRecipeCooldownGroup(recipe)

	local liveRem, liveValid = probeLiveSpellCooldown(spellID)
	if liveValid and liveRem > 1.5 then
		local cds, cdGroups = ensureActiveCharCooldowns()
		local exp = now + math.ceil(liveRem)
		if cds then cds[spellID] = exp end
		if grp == "alchemy_transmute" then
			rebuildSharedTransmuteCooldownGroup(ns.activeChar, now)
		elseif grp and cdGroups then
			cdGroups[grp] = math.max(tonumber(cdGroups[grp]) or 0, exp)
		end
		return liveRem, "live"
	end

	-- Tool-activated cooldowns (e.g. Salt Shaker 15846 -> Refined Deeprock Salt 19566).
	local toolID = readableTradeVal(recipe.toolItemID) and tonumber(recipe.toolItemID) or nil
	if toolID and toolID > 0 then
		local itemRem = probeLiveItemCooldown(toolID)
		if itemRem and itemRem > 1.5 then
			local cds = ensureActiveCharCooldowns()
			if cds then cds[spellID] = now + math.ceil(itemRem) end
			return itemRem, "live"
		end
	end

	-- Shared Alchemy Transmute fallback: probe learned sibling transmutes before concluding ready/expired.
	local siblingConfirmedReady = false
	if grp == "alchemy_transmute" then
		for _, sibID in ipairs(SHARED_TRANSMUTE_LIST) do
			if sibID ~= spellID and isSiblingTransmuteKnown(sibID) then
				local sibRem, sibValid = probeLiveSpellCooldown(sibID)
				if sibValid then
					if sibRem > 1.5 then
						local cds = ensureActiveCharCooldowns()
						local exp = now + math.ceil(sibRem)
						if cds then cds[sibID] = exp end
						rebuildSharedTransmuteCooldownGroup(ns.activeChar, now)
						return sibRem, "shared_live"
					elseif sibRem == 0 then
						siblingConfirmedReady = true
					end
				end
			end
		end
	end

	local directConfirmedReady = (liveValid and liveRem == 0 and isKnown) or false
	if directConfirmedReady or siblingConfirmedReady then
		local cds, cdGroups = ensureActiveCharCooldowns()
		if directConfirmedReady and cds then cds[spellID] = nil end
		if grp then
			if grp == "alchemy_transmute" then
				if cds then
					for _, sibID in ipairs(SHARED_TRANSMUTE_LIST) do
						cds[sibID] = nil
					end
				end
				rebuildSharedTransmuteCooldownGroup(ns.activeChar, now)
			elseif cdGroups then
				cdGroups[grp] = nil
			end
		end
		return 0, directConfirmedReady and "live" or "shared_live"
	end

	local rem = getSavedCharRecipeCooldownRem(ns.activeChar, spellID, grp, now)
	if rem > 0 then
		local ch = ns.activeChar
		local cds = ch and type(ch.cooldowns) == "table" and ch.cooldowns or nil
		local directExp = cds and readableTradeVal(cds[spellID]) and tonumber(cds[spellID]) or nil
		if directExp and directExp > now then
			return rem, "saved"
		end
		return rem, "shared_saved"
	end

	return 0, isKnown and "ready" or "unknown"
end

function ns.GetPlayerRecipeCooldownRemaining(recipe, nowEpoch)
	if not ns.IsAllCharsCraftableActive() then
		return computeActiveCharCooldownRemaining(recipe, nowEpoch)
	end
	local rawID = recipe and (readableTradeVal(recipe.spellID) and recipe.spellID or (readableTradeVal(recipe.s) and recipe.s)) or nil
	local spellID = rawID and tonumber(rawID) or nil
	if not spellID or spellID <= 0 then return 0, "none" end
	local info = ns.GetRecipeKnownInfo(recipe)
	if not info or not info.known then
		return computeActiveCharCooldownRemaining(recipe, nowEpoch)
	end
	local now = readableTradeVal(nowEpoch) and tonumber(nowEpoch) or (time and time()) or 0
	local grp = ns.GetRecipeCooldownGroup(recipe)
	local minRem, minSrc
	if info.knownOnActive then
		local activeRem, activeSrc = computeActiveCharCooldownRemaining(recipe, nowEpoch)
		if activeRem <= 0 then return 0, activeSrc end
		minRem, minSrc = activeRem, activeSrc
	end
	local activeCh = ns.activeChar
	for _, ch in ipairs(ns.GetEconomyCharacters()) do
		if ch ~= activeCh and checkRecipeKnownOnChar(recipe, ch, ns.GetCharProfessions(ch), false) then
			local rem = getSavedCharRecipeCooldownRem(ch, spellID, grp, now)
			if rem <= 0 then
				return 0, "alt_ready"
			elseif not minRem or rem < minRem then
				minRem, minSrc = rem, "saved"
			end
		end
	end
	return minRem or 0, minSrc or "ready"
end

function ns.GetRecipeCooldownInfo(recipe, nowEpoch)
	local baseCD = ns.GetRecipeBaseCooldown(recipe)
	if not baseCD then return nil end
	local nominalSec, winLbl = ns.NormalizeCooldownWindow(baseCD)
	local grp, grpLabel = ns.GetRecipeCooldownGroup(recipe)
	local isKnown = ns.IsRecipeKnown and ns.IsRecipeKnown(recipe) or false
	local rem = ns.GetPlayerRecipeCooldownRemaining(recipe, nowEpoch)
	local onCD = (rem and rem > 0) and true or false
	local available, availableLabel
	if onCD then
		available = false
		availableLabel = "No"
	elseif isKnown then
		available = true
		availableLabel = "Yes"
	else
		available = nil
		availableLabel = nil
	end
	local rname = recipe.name or recipe.n
	return {
		hasCooldown = true,
		isTransmute = (type(rname) == "string" and rname:find("^Transmute:") ~= nil) or false,
		sharedGroup = grp,
		sharedLabel = grpLabel,
		isShared = (grp ~= nil),
		baseSeconds = baseCD,
		nominalSeconds = nominalSec,
		windowLabel = winLbl,
		rateLabel = "1 / " .. winLbl,
		maxPerDay = 86400 / nominalSec,
		maxBatch = 1,
		known = isKnown,
		onCooldown = onCD,
		available = available,
		availableLabel = availableLabel,
		remainingSeconds = rem,
		remainingLabel = onCD and ns.FormatCooldownRemaining(rem) or nil,
	}
end

---------------------------------------------------------------------------------------------------
-- Craft Ability + How-to-Get Engine, Market Demand / Heat Engine & Best-in-Class Evaluator (v2.3.0)

ns.RECIPE_SOURCE_OPTIONS = {
	{ key = "all",        label = "All Sources",                 short = "All" },
	{ key = "merchant",   label = "Merchant Recipes (Favor)",    short = "Merchant" },
	{ key = "vendor",     label = "Vendor Recipes (NPC)",        short = "Vendor" },
	{ key = "trainer",    label = "Trainer Recipes",             short = "Trainer" },
	{ key = "ah",         label = "AH / World Drop Recipes",     short = "AH Drops" },
	{ key = "quest_drop", label = "Quest & BoP Drop Recipes",    short = "Quest/BoP" },
	{ key = "gather",     label = "Gathering Nodes",             short = "Gathering" },
}

local NON_ALL_RECIPE_SOURCE_KEYS = { "merchant", "vendor", "trainer", "ah", "quest_drop", "gather" }

function ns.GetRecipeSourceBucket(recipe)
	if not recipe then return "trainer" end
	local acq = recipe.acqType
	if recipe.source == "gather" or acq == "gather" then
		return "gather"
	elseif recipe.source == "camp" or acq == "camp" then
		return "merchant"
	elseif acq == "vendor" or acq == "vendor_ah" then
		return "vendor"
	elseif acq == "ah" then
		return "ah"
	elseif acq == "quest" or acq == "drop_bop" then
		return "quest_drop"
	end
	return "trainer"
end

function ns.HasActiveRecipeSourceFilter(selectedMap)
	if type(selectedMap) ~= "table" or selectedMap.all == true then
		return false
	end
	local count = 0
	for _, k in ipairs(NON_ALL_RECIPE_SOURCE_KEYS) do
		if selectedMap[k] == true then
			count = count + 1
		end
	end
	return count > 0 and count < #NON_ALL_RECIPE_SOURCE_KEYS
end

function ns.MatchesRecipeSourceFilter(recipe, selectedMap, legacyMerchantOnly, legacySourceFilter)
	if ns.HasActiveRecipeSourceFilter(selectedMap) then
		return selectedMap[ns.GetRecipeSourceBucket(recipe)] == true
	end
	if legacyMerchantOnly == true or legacySourceFilter == "camp" then
		return ns.GetRecipeSourceBucket(recipe) == "merchant"
	elseif legacySourceFilter == "gather" then
		return ns.GetRecipeSourceBucket(recipe) == "gather"
	elseif legacySourceFilter == "classic" then
		local b = ns.GetRecipeSourceBucket(recipe)
		return b ~= "merchant" and b ~= "gather"
	end
	return true
end

function ns.FormatRecipeSourcesLabel(selectedMap)
	if not ns.HasActiveRecipeSourceFilter(selectedMap) then
		return "Sources: All"
	end
	local shorts = {}
	for _, opt in ipairs(ns.RECIPE_SOURCE_OPTIONS) do
		if opt.key ~= "all" and selectedMap[opt.key] == true then
			shorts[#shorts + 1] = opt.short
		end
	end
	if #shorts == 0 then
		return "Sources: All"
	elseif #shorts == 1 then
		return "Sources: " .. shorts[1]
	elseif #shorts == 2 then
		return "Src: " .. shorts[1] .. " + " .. shorts[2]
	end
	return string.format("Sources: %d Selected", #shorts)
end

ns.CRAFTABLE_FILTERS = {
	{ key = "all",     label = "Craft: All" },
	{ key = "known",   label = "Craft: Known Recipes" },
	{ key = "yes",     label = "Craft: Able Now" },
	{ key = "no",      label = "Craft: Need Recipe/Skill" },
	{ key = "trainer", label = "Get: From Trainer" },
	{ key = "vendor",  label = "Get: Recipe Vendor" },
	{ key = "ah",      label = "Get: Auction House" },
}

ns.DEMAND_FILTERS = {
	{ key = "all",       label = "Demand: All" },
	{ key = "monopoly",  label = "Demand: Monopoly" },
	{ key = "high_turn", label = "Demand: High Turn (>=1x)" },
	{ key = "hot",       label = "Demand: Hot/Fav (>=0.15x)" },
	{ key = "unlisted",  label = "Demand: Unlisted (0)" },
	{ key = "listed",    label = "Demand: Listed (Yes)" },
	{ key = "cold",      label = "Demand: Cold (<0.05x)" },
}

function ns.GetRecipeVendorBuyPrice(recipeItemID, staticCopper, barteringRankOverride)
	if ns.GetVendorBuyPrice then
		return ns.GetVendorBuyPrice(recipeItemID, staticCopper, true, barteringRankOverride)
	end
	if type(staticCopper) == "number" and staticCopper > 0 then
		return math.floor(staticCopper + 0.5), false
	end
	return nil, false
end

function ns.GetRecipeWowheadURL(obj)
	if not obj or obj.acqType == "gather" or obj.source == "gather" then
		return nil, nil, nil
	end
	local recipeItemID = tonumber(obj.recipeItemID)
	if recipeItemID and recipeItemID > 0 then
		local rLabel = (obj.recipeName and obj.recipeName ~= "") and obj.recipeName or obj.name or obj.requiredItemName or ("Item #" .. tostring(recipeItemID))
		return "https://www.wowhead.com/forever/item=" .. tostring(recipeItemID), rLabel, "item"
	end
	local spellID = tonumber(obj.spellID)
	if spellID and spellID > 0 then
		local sLabel = (obj.recipeName and obj.recipeName ~= "") and obj.recipeName or obj.name or obj.requiredItemName or ("Spell #" .. tostring(spellID))
		return "https://www.wowhead.com/forever/spell=" .. tostring(spellID), sLabel, "spell"
	end
	local fallbackID = tonumber(obj.outputItemID) or tonumber(obj.requiredItemID) or tonumber(obj.itemID)
	if fallbackID and fallbackID > 0 then
		local fLabel = obj.name or obj.requiredItemName or ("Item #" .. tostring(fallbackID))
		return "https://www.wowhead.com/forever/item=" .. tostring(fallbackID), fLabel, "item"
	end
	return nil, nil, nil
end

local evaluatingToolCraftCost = false

function ns.EvaluateCraftAbility(obj, profMap, repState)
	if not readable(obj) or type(obj) ~= "table" then
		return {
			ableToCraft = false,
			sortScore = 0,
			acqType = "trainer",
			howCategory = "trainer",
			howShort = "Trainer",
			howDetail = "Profession Trainer",
			cellText = "|cff777777—|r",
		}
	end
	local profKey = obj.prof or "alchemy"
	local reqSkill = tonumber(obj.skill) or 1
	local _, reqRep, meetsRep, repFactionName = ns.GetRecipeStanding(obj, repState)
	local repFactionID = (reqRep > 0 and ((readable(obj.repFactionID) and tonumber(obj.repFactionID)) or (readable(obj.repFacID) and tonumber(obj.repFacID)))) or nil
	local favorCost = tonumber(obj.favorCost) or 0
	local pObj = ns.PROF_BY_KEY[profKey]
	local profFull = pObj and pObj.full or profKey
	local profAbbr = pObj and pObj.label or profKey

	local playerSkill = profMap and profMap[profKey]
	local hasProf = (playerSkill ~= nil)
	local anyProfLearned = profMap and (next(profMap) ~= nil) or false
	local meetsSkill = hasProf and (playerSkill >= reqSkill) or false
	local knownInfo = (obj.source ~= "gather" and ns.GetRecipeKnownInfo) and ns.GetRecipeKnownInfo(obj) or nil
	local known
	if obj.source == "gather" then
		known = false
	elseif ns.IsRecipeKnown and ns.IsRecipeKnown ~= ns._baseIsRecipeKnown then
		known = (ns.IsRecipeKnown(obj) == true)
	elseif knownInfo ~= nil then
		known = (knownInfo.known == true)
	else
		known = (ns.IsRecipeKnown and ns.IsRecipeKnown(obj) == true) or false
	end
	local altTag = formatAltKnownTag(knownInfo)

	local acqType = obj.acqType or (obj.source == "camp" and "camp" or (obj.source == "gather" and "gather" or "trainer"))
	local playerFaction = (repState and repState.playerFaction) or (UnitFactionGroup and UnitFactionGroup("player")) or "Horde"
	local myVendor = (playerFaction == "Alliance") and obj.vendorA or obj.vendorH
	local oppVendor = (playerFaction == "Alliance") and obj.vendorH or obj.vendorA
	local recipeItemID = (obj.recipeItemID and obj.recipeItemID > 0) and obj.recipeItemID or nil
	local toolID = readableTradeVal(obj.toolItemID) and tonumber(obj.toolItemID) or nil
	if toolID and toolID <= 0 then toolID = nil end
	local toolName = nil
	if toolID then
		local resolvedName = ns.ItemName and ns.ItemName(toolID, obj.recipeName) or nil
		toolName = (readable(resolvedName) and type(resolvedName) == "string" and resolvedName ~= "")
			and resolvedName
			or ((readable(obj.recipeName) and type(obj.recipeName) == "string" and obj.recipeName ~= "") and obj.recipeName)
			or ("Item #" .. tostring(toolID))
	end

	local howShort, howCategory, howDetail
	local vendorCopperCost, vendorFavorCost, vendorCostText
	if acqType == "gather" then
		howShort = "Gather"
		howCategory = "gather"
		howDetail = string.format("Gathered via %s (%d)", profFull, reqSkill)
	elseif acqType == "camp" then
		local repName = (reqRep > 0 and ns.STANDING_NAMES[reqRep]) or "Neutral"
		vendorFavorCost = (favorCost and favorCost > 0) and favorCost or nil
		vendorCostText = vendorFavorCost and (tostring(vendorFavorCost) .. " Favor") or nil
		howShort = vendorCostText and ("Vendor (" .. vendorCostText .. ")") or "Camp Vendor"
		howCategory = "vendor"
		howDetail = vendorFavorCost
			and string.format("Merchant Camp Vendor (%s · %d Favor Tokens)", repName, vendorFavorCost)
			or string.format("Merchant Camp Vendor (%s)", repName)
	elseif acqType == "vendor" or acqType == "vendor_ah" then
		if not (myVendor and myVendor ~= "") and (oppVendor and oppVendor ~= "") and acqType == "vendor_ah" then
			howShort = "Auction House"
			howCategory = "ah"
			howDetail = "Buy on Auction House (Opposite-faction vendor: " .. (obj.vendorAll or oppVendor) .. ")"
		else
			vendorCopperCost = ns.GetRecipeVendorBuyPrice(recipeItemID, obj.recipeVendorPrice)
			vendorCostText = vendorCopperCost and ns.FormatMoneyCompact(vendorCopperCost) or nil
			howCategory = "vendor"
			if acqType == "vendor_ah" then
				howShort = vendorCostText and ("Vendor " .. vendorCostText .. " / AH") or "Vendor / AH"
			else
				howShort = vendorCostText and ("Vendor (" .. vendorCostText .. ")") or "Recipe Vendor"
			end
			local vName = (myVendor and myVendor ~= "" and myVendor)
				or (obj.vendorAll and obj.vendorAll ~= "" and obj.vendorAll)
				or oppVendor
			local costPart = vendorCostText and (" — Cost: " .. vendorCostText) or ""
			local repPart = (reqRep > 0) and (" · Requires " .. (repFactionName and (repFactionName .. " ") or "") .. (ns.STANDING_NAMES[reqRep] or "")) or ""
			if vName and vName ~= "" then
				howDetail = "Recipe Vendor: " .. vName .. costPart .. repPart .. ((acqType == "vendor_ah") and " (also sold on AH)" or "")
			else
				howDetail = "NPC Recipe Vendor" .. costPart .. repPart .. ((acqType == "vendor_ah") and " or Auction House" or "")
			end
		end
	elseif acqType == "ah" then
		howShort = "Auction House"
		howCategory = "ah"
		local rName = obj.recipeName
		howDetail = (rName and rName ~= "" and rName ~= obj.name and rName ~= obj.requiredItemName)
			and ("Buy on Auction House: " .. rName)
			or "Buy Recipe on Auction House (World Drop)"
	elseif acqType == "quest" then
		howShort = "Quest"
		howCategory = "quest"
		local qNote = (myVendor and myVendor ~= "" and myVendor) or obj.vendorAll
		howDetail = (qNote and qNote ~= "") and qNote
			or ((obj.recipeName and obj.recipeName ~= "") and ("Quest Reward: " .. obj.recipeName) or "Quest / Special NPC")
		if reqRep > 0 then
			howDetail = howDetail .. " · Requires " .. (repFactionName and (repFactionName .. " ") or "") .. (ns.STANDING_NAMES[reqRep] or "")
		end
	elseif acqType == "drop_bop" then
		howShort = "Drop (BoP)"
		howCategory = "quest"
		howDetail = (obj.recipeName and obj.recipeName ~= "" and obj.recipeName ~= obj.name)
			and ("World / Dungeon BoP Drop: " .. obj.recipeName)
			or "World / Dungeon Drop (Bind on Pickup)"
		if reqRep > 0 then
			howDetail = howDetail .. " · Requires " .. (repFactionName and (repFactionName .. " ") or "") .. (ns.STANDING_NAMES[reqRep] or "")
		end
	elseif acqType == "start" then
		howShort = "Starter"
		howCategory = "trainer"
		howDetail = obj.anyChar and "Right-click item in bags to combine"
			or string.format("Starter %s Skill (Learned at Skill 1)", profFull)
	else
		howShort = "Trainer"
		howCategory = "trainer"
		howDetail = string.format("%s Trainer (Requires Skill %d)", profFull, reqSkill)
	end

	if toolID then
		howDetail = (toolID == 15846)
			and ("Requires Reusable Tool: " .. toolName .. " (AH / Engineering 250)")
			or ("Requires Reusable Tool: " .. toolName)
	end

	local recipeAHPrice, recipeAHSource, recipeAHStock = nil, nil, nil
	if recipeItemID and acqType ~= "camp" then
		recipeAHPrice, recipeAHSource = ns.GetItemMarketPrice(recipeItemID)
		recipeAHStock = ns.GetNumListed(recipeItemID)
	end
	if toolID then
		if recipeAHPrice == nil and recipeItemID ~= toolID and ns.GetItemMarketPrice then
			recipeAHPrice, recipeAHSource = ns.GetItemMarketPrice(toolID)
		end
		if recipeAHStock == nil and ns.GetNumListed then
			recipeAHStock = ns.GetNumListed(toolID)
		end
		if recipeAHPrice == nil and not evaluatingToolCraftCost and ns.RECIPES_BY_OUTPUT and ns.ComputeCraftCost then
			local toolRecs = ns.RECIPES_BY_OUTPUT[toolID]
			if type(toolRecs) == "table" then
				local list = (type(toolRecs.reagents) == "table" or toolRecs.spellID ~= nil) and { toolRecs } or toolRecs
				local bestCraftCost = nil
				evaluatingToolCraftCost = true
				local okToolLoop = pcall(function()
					for i = 1, #list do
						local toolRec = list[i]
						if type(toolRec) == "table" and toolRec ~= obj then
							local toolReags = (ns.ResolveRecipeReagents and ns.ResolveRecipeReagents(toolRec)) or toolRec.reagents
							if type(toolReags) == "table" and #toolReags > 0 then
								local ok, craftCost = pcall(ns.ComputeCraftCost, toolReags, toolRec.numMade or 1, toolID)
								if ok and finiteNumber(craftCost) and craftCost > 0 then
									if not bestCraftCost or craftCost < bestCraftCost then
										bestCraftCost = craftCost
									end
								end
							end
						end
					end
				end)
				evaluatingToolCraftCost = false
				if okToolLoop and bestCraftCost then
					recipeAHPrice = bestCraftCost
					recipeAHSource = "Craft"
				end
			end
		end
	end

	local ableToCraft = false
	local cellText, reasonText, sortScore
	if acqType == "gather" then
		if hasProf and meetsSkill then
			ableToCraft = true
			sortScore = 100
			cellText = "|cff33ff33Yes (Gather)|r"
			reasonText = string.format("Able to gather now (%s %d/%d).", profFull, playerSkill or reqSkill, reqSkill)
		else
			ableToCraft = false
			sortScore = hasProf and 50 or 10
			cellText = string.format("|cffaaaaaaNo · %s %d|r", profAbbr, reqSkill)
			reasonText = hasProf
				and string.format("Need %s skill %d (currently %d).", profFull, reqSkill, playerSkill or 0)
				or string.format("Requires %s (%d).", profFull, reqSkill)
		end
	elseif known then
		ableToCraft = true
		sortScore = 100
		if altTag then
			cellText = "|cff33ff33Yes (" .. altTag .. ")|r"
			reasonText = "Able to Craft on alt: " .. table.concat(knownInfo.altNames, ", ") .. "."
		else
			cellText = "|cff33ff33Yes|r"
			reasonText = "Able to Craft — recipe learned on this character."
		end
	elseif hasProf and meetsSkill and meetsRep then
		ableToCraft = false
		if howCategory == "trainer" then
			sortScore = 85
			cellText = "|cffffd244No · Trainer|r"
			reasonText = string.format("Skill %d met — learn from %s Trainer (or open profession window once to sync).", reqSkill, profFull)
		elseif howCategory == "vendor" then
			sortScore = 75
			cellText = (acqType == "camp")
				and ("|cff44ddaaNo · " .. howShort .. "|r")
				or ("|cff66ccffNo · " .. howShort .. "|r")
			reasonText = "Skill met — buy recipe from " .. howDetail
		elseif howCategory == "ah" then
			sortScore = 65
			cellText = "|cffff9944No · Buy AH|r"
			reasonText = "Skill met — " .. howDetail
		else
			sortScore = 60
			cellText = "|cffcc88ffNo · Quest|r"
			reasonText = "Skill met — obtain via " .. howDetail
		end
	elseif hasProf and not meetsSkill then
		ableToCraft = false
		sortScore = 40
		local repName = ns.STANDING_NAMES[reqRep] or ("Rep " .. tostring(reqRep))
		if howCategory == "vendor" then
			if vendorCostText then
				cellText = not meetsRep and string.format("|cffff7744No · Vendor %s · %s (%d)|r", vendorCostText, repName, reqSkill)
					or string.format("|cffff7744No · Vendor %s (%d)|r", vendorCostText, reqSkill)
			else
				cellText = not meetsRep and string.format("|cffff7744No · Vendor · %s (%d)|r", repName, reqSkill)
					or string.format("|cffff7744No · Vendor (%d)|r", reqSkill)
			end
		else
			local tag = (howCategory == "trainer") and "Trainer" or ((howCategory == "ah") and "AH" or "Quest")
			cellText = not meetsRep and string.format("|cffff7744No · %s · %s (%d)|r", tag, repName, reqSkill)
				or string.format("|cffff7744No · %s (%d)|r", tag, reqSkill)
		end
		reasonText = string.format("Need %s %d (you have %d) · Get from: %s", profFull, reqSkill, playerSkill or 0, howDetail)
	elseif hasProf and not meetsRep then
		ableToCraft = false
		sortScore = 35
		local repName = ns.STANDING_NAMES[reqRep] or ("Rep " .. tostring(reqRep))
		local reqLabel = (repFactionName and (repFactionName .. " ") or "") .. repName
		if vendorCostText then
			cellText = string.format("|cffff6666No · %s (%s)|r", repName, vendorCostText)
		else
			cellText = "|cffff6666No · " .. repName .. "|r"
		end
		reasonText = string.format("Need %s reputation · Get from: %s", reqLabel, howDetail)
	elseif anyProfLearned and not hasProf then
		ableToCraft = false
		sortScore = 15
		local repSuffix = not meetsRep and (" · " .. (ns.STANDING_NAMES[reqRep] or ("Rep " .. tostring(reqRep)))) or ""
		if howCategory == "vendor" then
			cellText = "|cff999999No · " .. howShort .. repSuffix .. "|r"
		else
			local tag = (howCategory == "trainer") and "Trainer" or ((howCategory == "ah") and "Auction House" or "Quest")
			cellText = string.format("|cff999999No · %s%s|r", tag, repSuffix)
		end
		reasonText = string.format("Character does not have %s (%d) · Recipe source: %s", profFull, reqSkill, howDetail)
	else
		-- No professions detected on character yet: still display exact recipe source & vendor cost cleanly
		ableToCraft = false
		sortScore = 25
		local srcCol = (howCategory == "trainer" and "|cffffd244")
			or (acqType == "camp" and "|cff44ddaa")
			or (howCategory == "vendor" and "|cff66ccff")
			or (howCategory == "ah" and "|cffff9944")
			or "|cffcc88ff"
		local repSuffix = not meetsRep and (" · " .. (ns.STANDING_NAMES[reqRep] or ("Rep " .. tostring(reqRep)))) or ""
		cellText = srcCol .. "No · " .. howShort .. repSuffix .. "|r"
		reasonText = string.format("Requires %s (%d) · Get from: %s", profFull, reqSkill, howDetail)
	end

	local wowheadURL, wowheadLabel, wowheadKind = ns.GetRecipeWowheadURL(obj)
	local toolOwned = nil
	if toolID then
		toolOwned = (known == true)
	end

	return {
		ableToCraft = ableToCraft,
		known = known,
		knownOnActive = knownInfo and knownInfo.knownOnActive or false,
		knownAltNames = knownInfo and knownInfo.altNames or nil,
		hasProf = hasProf,
		meetsSkill = meetsSkill,
		meetsRep = meetsRep,
		reqRep = reqRep,
		repFactionID = repFactionID,
		repFactionName = repFactionName,
		playerSkill = playerSkill,
		reqSkill = reqSkill,
		profKey = profKey,
		profFull = profFull,
		acqType = acqType,
		howCategory = howCategory,
		howShort = howShort,
		howDetail = howDetail,
		vendorCopperCost = vendorCopperCost,
		vendorFavorCost = vendorFavorCost,
		vendorCostText = vendorCostText,
		recipeItemID = recipeItemID,
		spellID = tonumber(obj.spellID),
		recipeName = obj.recipeName,
		recipeAHPrice = recipeAHPrice,
		recipeAHSource = recipeAHSource,
		recipeAHStock = recipeAHStock,
		requiredToolID = toolID,
		requiredToolName = toolName,
		toolOwned = toolOwned,
		toolCostCopper = toolID and recipeAHPrice or nil,
		wowheadURL = wowheadURL,
		wowheadLabel = wowheadLabel,
		wowheadKind = wowheadKind,
		cellText = cellText,
		reasonText = reasonText,
		sortScore = sortScore,
	}
end

function ns.MatchesCraftableFilter(craftAbility, filterKey)
	filterKey = filterKey or "all"
	if filterKey == "all" then return true end
	if not craftAbility then return false end
	if filterKey == "known" then
		return craftAbility.known == true or (craftAbility.acqType == "gather" and craftAbility.ableToCraft == true)
	elseif filterKey == "yes" then
		return craftAbility.ableToCraft == true
	elseif filterKey == "no" then
		return craftAbility.ableToCraft ~= true
	elseif filterKey == "trainer" then
		return craftAbility.howCategory == "trainer"
	elseif filterKey == "vendor" then
		return craftAbility.howCategory == "vendor"
	elseif filterKey == "ah" then
		return craftAbility.howCategory == "ah" or craftAbility.acqType == "vendor_ah"
	end
	return true
end

-- Evaluates Market Demand, Sales Ratio (Sales/Day / Listed), Listed Yes/No, Monopoly & Hot/Cold status
do
	-- Read-only shared singletons for constant market-demand states (never mutated by callers).
	local DEMAND_BOP = {
		sellable = false,
		isListed = false,
		isUnlisted = false,
		listedYesNo = "|cff777777BoP|r",
		listedSort = -1,
		salesRatio = nil,
		daysOfSupply = nil,
		tierKey = "bop",
		isHot = false,
		isMonopoly = false,
		heatBadge = "|cff777777Soulbound|r",
		heatShort = "|cff777777BoP|r",
		ratioText = "|cff777777—|r",
		stateLabel = "|cff777777Bind on Pickup / Not Tradeable|r",
		demandScore = -100,
	}
	local DEMAND_UNLISTED_ZERO = {
		sellable = true,
		isListed = false,
		isUnlisted = true,
		listedYesNo = "|cffffffffUNLISTED (0)|r",
		listedSort = 0,
		salesRatio = nil,
		daysOfSupply = 0,
		tierKey = "unlisted",
		isHot = false,
		isMonopoly = false,
		heatBadge = "|cffffffffUNLISTED|r",
		heatShort = "|cffffffffUNLISTED|r",
		ratioText = "|cffffffffUNLISTED (0)|r",
		stateLabel = "|cffffffffUNLISTED — No AH Listings (Set Market Price)|r",
		demandScore = 1500,
	}
	local DEMAND_UNKNOWN_NONE = {
		sellable = true,
		isListed = nil,
		listedYesNo = "|cff777777—|r",
		listedSort = nil,
		salesRatio = nil,
		daysOfSupply = nil,
		tierKey = "unknown",
		isHot = false,
		isMonopoly = false,
		heatBadge = "|cff777777—|r",
		heatShort = "|cff777777—|r",
		ratioText = "|cff777777—|r",
		stateLabel = "|cff777777No market data — click Refresh AH|r",
		demandScore = -1,
	}

	function ns.EvaluateMarketDemand(listed, dailySold, sellable, itemID)
		if sellable == false then
			return DEMAND_BOP
		end

		listed = demandNumber(listed)
		dailySold = demandNumber(dailySold)

		local elasticOpenCraft = false
		local craftMoatTier = nil
		if itemID ~= nil and type(itemID) == "number" and itemID > 0
			and ns.CraftDefense and type(ns.CraftDefense.GetItemMoatTier) == "function" then
			local mt = ns.CraftDefense.GetItemMoatTier(itemID)
			if mt ~= nil then
				craftMoatTier = mt
				if mt <= 1 then
					elasticOpenCraft = true
				end
			end
		end

		local hasSales = (dailySold ~= nil and dailySold > 0)
		local hasListed = (listed ~= nil)
		local isListed = hasListed and (listed > 0) or nil
		local listedYesNo, listedSort
		if hasListed then
			listedSort = listed
			if listed == 0 then
				if elasticOpenCraft then
					listedYesNo = "|cffffaa44UNLISTED (0)|r"
				else
					listedYesNo = hasSales and "|cffffffffUNLISTED (0) *|r" or "|cffffffffUNLISTED (0)|r"
				end
			elseif listed == 1 and hasSales and dailySold >= 0.25 then
				listedYesNo = elasticOpenCraft and "|cffffaa44Yes (1)|r" or "|cffffb833Yes (1) *|r"
			else
				listedYesNo = "|cff66ee66Yes (" .. tostring(listed) .. ")|r"
			end
		else
			listedSort = nil
			listedYesNo = "|cff777777--|r"
		end

		-- 1. Empty-Market Monopoly (0 listed on AH while buyers purchase daily!)
		-- Downgraded to thin_elastic for open M0/M1 crafted items (rivals can print).
		if hasListed and listed == 0 and hasSales then
			if elasticOpenCraft then
				return {
					sellable = true,
					isListed = false,
					isUnlisted = true,
					listedYesNo = listedYesNo,
					listedSort = 0,
					salesRatio = 999,
					daysOfSupply = 0,
					tierKey = "thin_elastic",
					isHot = false,
					isMonopoly = false,
					isFragileElastic = true,
					moatTier = craftMoatTier,
					heatBadge = "|cffffaa44Thin (Open Craft)|r",
					heatShort = "|cffffaa44Open (0)|r",
					ratioText = "|cffffaa44UNLISTED (0)|r",
					stateLabel = "|cffffaa44Thin Stock -- Open Craft (Rivals Can Print)|r",
					demandScore = 4500 + dailySold,
				}
			end
			return {
				sellable = true,
				isListed = false,
				isUnlisted = true,
				listedYesNo = listedYesNo,
				listedSort = 0,
				salesRatio = 999,
				daysOfSupply = 0,
				tierKey = "monopoly",
				isHot = true,
				isMonopoly = true,
				moatTier = craftMoatTier,
				heatBadge = "|cffffffffUNLISTED *|r",
				heatShort = "|cffffffffUNLISTED|r",
				ratioText = "|cffffffffUNLISTED (0)|r",
				stateLabel = "|cffffffffUNLISTED -- Empty AH (Set Market Price!)|r",
				demandScore = 10000 + dailySold,
			}
		end

		-- 2. Sole-Seller Monopoly (only 1 unit listed on AH with active daily sales!)
		-- Downgraded to thin_elastic for open M0/M1 crafted items (rivals can print).
		if hasListed and listed == 1 and hasSales and dailySold >= 0.25 then
			local ratio = dailySold / 1
			if elasticOpenCraft then
				return {
					sellable = true,
					isListed = true,
					listedYesNo = listedYesNo,
					listedSort = 1,
					salesRatio = ratio,
					daysOfSupply = 1 / dailySold,
					tierKey = "thin_elastic",
					isHot = false,
					isMonopoly = false,
					isFragileElastic = true,
					moatTier = craftMoatTier,
					heatBadge = "|cffffaa44Thin (Open Craft)|r",
					heatShort = "|cffffaa44Open (1)|r",
					ratioText = string.format("|cffffaa44%.2fx|r", ratio),
					stateLabel = string.format("|cffffaa44Thin Stock -- Open Craft (%.2fx/day, Rivals Can Print)|r", ratio),
					demandScore = 4500 + ratio,
				}
			end
			return {
				sellable = true,
				isListed = true,
				listedYesNo = listedYesNo,
				listedSort = 1,
				salesRatio = ratio,
				daysOfSupply = 1 / dailySold,
				tierKey = "monopoly",
				isHot = true,
				isMonopoly = true,
				moatTier = craftMoatTier,
				heatBadge = "|cffffb833* Monopoly (1)|r",
				heatShort = "|cffffb833* Sole (1)|r",
				ratioText = string.format("|cffffb833%.2fx|r", ratio),
				stateLabel = string.format("|cffffb833Monopoly -- Only 1 Listed (%.2fx/day)|r", ratio),
				demandScore = 9000 + ratio,
			}
		end

		-- 3. Both Listed (>0) and DailySold (>=0) known -> exact Sales Ratio (dailySold / listed)
		if hasListed and listed > 0 and type(dailySold) == "number" then
			local ratio = dailySold / listed
			local days = (dailySold > 0) and (listed / dailySold) or 9999
			local fmtR = ratio >= 10 and string.format("%.1fx", ratio) or string.format("%.2fx", ratio)
			if ratio >= 1.0 then
				return {
					sellable = true,
					isListed = true,
					listedYesNo = listedYesNo,
					listedSort = listed,
					salesRatio = ratio,
					daysOfSupply = days,
					tierKey = "high_turn",
					isHot = true,
					isMonopoly = false,
					heatBadge = "|cffff5533Hot " .. fmtR .. "|r",
					heatShort = "|cffff5533Hot (High Turn)|r",
					ratioText = "|cffff6644" .. fmtR .. "|r",
					stateLabel = string.format("|cffff6644Hot — High Turnaround (%.1fd supply)|r", days),
					demandScore = 5000 + ratio,
				}
			elseif ratio >= 0.35 then
				return {
					sellable = true,
					isListed = true,
					listedYesNo = listedYesNo,
					listedSort = listed,
					salesRatio = ratio,
					daysOfSupply = days,
					tierKey = "favorable",
					isHot = true,
					isMonopoly = false,
					heatBadge = "|cffff9933Hot " .. fmtR .. "|r",
					heatShort = "|cffff9933Hot|r",
					ratioText = "|cffffaa44" .. fmtR .. "|r",
					stateLabel = string.format("|cffffaa44Hot Demand (%.1fd supply)|r", days),
					demandScore = 3000 + ratio * 100,
				}
			elseif ratio >= 0.15 then
				-- Includes 200 sales/day / 1,000 listed = 0.20x Favorable Ratio!
				return {
					sellable = true,
					isListed = true,
					listedYesNo = listedYesNo,
					listedSort = listed,
					salesRatio = ratio,
					daysOfSupply = days,
					tierKey = "favorable",
					isHot = true,
					isMonopoly = false,
					heatBadge = "|cff44ee66Fav " .. fmtR .. "|r",
					heatShort = "|cff44ee66Favorable|r",
					ratioText = "|cff66ee66" .. fmtR .. "|r",
					stateLabel = string.format("|cff44ee66Favorable Ratio (%.1fd supply)|r", days),
					demandScore = 2000 + ratio * 100,
				}
			elseif ratio >= 0.05 then
				return {
					sellable = true,
					isListed = true,
					listedYesNo = listedYesNo,
					listedSort = listed,
					salesRatio = ratio,
					daysOfSupply = days,
					tierKey = "steady",
					isHot = false,
					isMonopoly = false,
					heatBadge = "|cffeecc55Steady " .. fmtR .. "|r",
					heatShort = "|cffeecc55Steady|r",
					ratioText = "|cffeecc55" .. fmtR .. "|r",
					stateLabel = string.format("|cffeecc55Steady Turnover (%.0fd supply)|r", days),
					demandScore = 500 + ratio * 100,
				}
			else
				return {
					sellable = true,
					isListed = true,
					listedYesNo = listedYesNo,
					listedSort = listed,
					salesRatio = ratio,
					daysOfSupply = days,
					tierKey = "cold",
					isHot = false,
					isMonopoly = false,
					heatBadge = "|cff66aaffCold " .. fmtR .. "|r",
					heatShort = "|cff66aaffCold|r",
					ratioText = "|cff66aaff" .. fmtR .. "|r",
					stateLabel = dailySold > 0
						and string.format("|cff66aaffCold — Oversupplied (%.0fd supply)|r", math.min(999, days))
						or "|cff66aaffCold — Low Demand|r",
					demandScore = ratio * 100,
				}
			end
		end

		-- 4. Unlisted (0 listed) with 0 / unknown regional sales
		if hasListed and listed == 0 then
			return DEMAND_UNLISTED_ZERO
		end

		-- 5. Only Snapshot dailySold known (server listings N/A)
		if hasSales then
			local hotReg = dailySold >= 15
			return {
				sellable = true,
				isListed = nil,
				listedYesNo = listedYesNo,
				listedSort = nil,
				salesRatio = nil,
				daysOfSupply = nil,
				tierKey = hotReg and "favorable" or (dailySold >= 2 and "steady" or "cold"),
				isHot = hotReg,
				isMonopoly = false,
				heatBadge = hotReg and "|cff44ee66Active|r" or (dailySold >= 2 and "|cffeecc55Steady|r" or "|cff66aaffCold|r"),
				heatShort = hotReg and "|cff44ee66Active|r" or (dailySold >= 2 and "|cffeecc55Steady|r" or "|cff66aaffCold|r"),
				ratioText = "|cff777777—|r",
				stateLabel = string.format("|cffbbbbbbSnapshot %.1f sold/day (scan AH for server stock)|r", dailySold),
				demandScore = dailySold,
			}
		end

		if not hasListed then
			return DEMAND_UNKNOWN_NONE
		end
		return {
			sellable = true,
			isListed = isListed,
			listedYesNo = listedYesNo,
			listedSort = listedSort,
			salesRatio = nil,
			daysOfSupply = nil,
			tierKey = "unknown",
			isHot = false,
			isMonopoly = false,
			heatBadge = "|cff777777—|r",
			heatShort = "|cff777777—|r",
			ratioText = "|cff777777—|r",
			stateLabel = "|cff777777No market data — click Refresh AH|r",
			demandScore = -1,
		}
	end
end

function ns.MatchesDemandFilter(demand, filterKey)
	filterKey = filterKey or "all"
	if filterKey == "all" then return true end
	if not demand or demand.sellable == false then return false end
	if filterKey == "monopoly" then
		return demand.tierKey == "monopoly"
	elseif filterKey == "high_turn" then
		return demand.tierKey == "monopoly" or demand.tierKey == "high_turn"
	elseif filterKey == "hot" then
		return demand.isHot == true
	elseif filterKey == "unlisted" then
		return demand.isListed == false
	elseif filterKey == "listed" then
		return demand.isListed == true
	elseif filterKey == "cold" then
		return demand.tierKey == "cold"
	end
	return true
end

function ns.EvaluateBestInClass(recipe)
	if not recipe or not recipe.bisClass then
		return {
			hasEval = false,
			isBiS = false,
			cellText = "|cff555555—|r",
			sortScore = 0,
		}
	end
	local isBiS = (recipe.isBiS == true)
	local rank = tonumber(recipe.bisRank) or (isBiS and 1 or 2)
	local total = tonumber(recipe.bisTotal) or 1
	return {
		hasEval = true,
		isBiS = isBiS,
		classLabel = recipe.bisClass,
		valText = recipe.bisVal,
		rank = rank,
		total = total,
		bestName = recipe.bisBestName,
		bestVal = recipe.bisBestVal,
		effectText = recipe.effectText,
		cellText = isBiS and "|cffffd200Best|r" or string.format("|cff999999#%d/%d|r", rank, total),
		sortScore = isBiS and (10000 + total * 10 + (recipe.skill or 0) * 0.01) or (1000 - rank * 10 + (recipe.skill or 0) * 0.01),
	}
end

function ns.GetFavorBalance()
	local ec = ns._evalCache
	if ec and ec.favorBalance ~= nil then
		local fb = ec.favorBalance
		return fb[1], fb[2]
	end
	local qty, icon = nil, nil
	if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
		local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, ns.FAVOR_CURRENCY_ID)
		if ok and type(info) == "table" and type(info.quantity) == "number" then
			qty, icon = info.quantity, info.iconFileID
		end
	end
	if qty == nil and GetCurrencyInfo then
		local ok, _, amount, legacyIcon = pcall(GetCurrencyInfo, ns.FAVOR_CURRENCY_ID)
		if ok and type(amount) == "number" then
			qty, icon = amount, legacyIcon
		end
	end
	if ec then
		ec.favorBalance = { qty, icon }
	end
	return qty, icon
end

local CATALOG_REP_FACTIONS = {
	{ id = 59, name = "Thorium Brotherhood" },
	{ id = 270, name = "Zandalar Tribe" },
	{ id = 529, name = "Argent Dawn" },
	{ id = 576, name = "Timbermaw Hold" },
	{ id = 609, name = "Cenarion Circle" },
	{ id = 2740, name = "Kirin Tor" },
	{ id = 2758, name = "Nightclaw Druids" },
	{ id = 2787, name = "Earthen Ring" },
}

local function scanLiveFactionMap()
	local curEpoch = ns.repStateEpoch or 1
	local cRep = _G.C_Reputation
	local cNumFn = cRep and cRep.GetNumFactions or nil
	local cDataFn = cRep and cRep.GetFactionDataByIndex or nil
	local gNumFn = _G.GetNumFactions
	local gInfoFn = _G.GetFactionInfo
	local cache = repOverviewMemo.liveFactionCache
	if cache and cache.epoch == curEpoch
		and cache.cRep == cRep
		and cache.cNumFn == cNumFn
		and cache.cDataFn == cDataFn
		and cache.gNumFn == gNumFn
		and cache.gInfoFn == gInfoFn
		and cache.byID ~= nil then
		return cache.byID, cache.byName
	end
	local byID, byName = {}, {}
	if cRep and cNumFn and cDataFn then
		local okN, numF = pcall(cNumFn)
		if okN and readable(numF) and type(numF) == "number" then
			for i = 1, numF do
				local okD, data = pcall(cDataFn, i)
				if okD and readable(data) and type(data) == "table" and readable(data.reaction) then
					local s = tonumber(data.reaction)
					if s then
						if readable(data.factionID) and tonumber(data.factionID) then
							byID[tonumber(data.factionID)] = s
						end
						if readable(data.name) and type(data.name) == "string" and data.name ~= "" then
							byName[data.name:lower()] = s
						end
					end
				end
			end
		end
	elseif gNumFn and gInfoFn then
		local okN, numF = pcall(gNumFn)
		if okN and readable(numF) and type(numF) == "number" then
			for i = 1, numF do
				local okI, fname, _, sid, _, _, _, _, _, _, _, _, _, _, fid = pcall(gInfoFn, i)
				if okI and readable(sid) then
					local s = tonumber(sid)
					if s then
						if readable(fid) and tonumber(fid) then
							byID[tonumber(fid)] = s
						end
						if readable(fname) and type(fname) == "string" and fname ~= "" then
							byName[fname:lower()] = s
						end
					end
				end
			end
		end
	end
	repOverviewMemo.liveFactionCache = {
		epoch = curEpoch,
		cRep = cRep,
		cNumFn = cNumFn,
		cDataFn = cDataFn,
		gNumFn = gNumFn,
		gInfoFn = gInfoFn,
		byID = byID,
		byName = byName,
	}
	return byID, byName
end

local function lookupLiveFactionStanding(fid, fname, liveByID, liveByName)
	local s
	if fid and C_Reputation and C_Reputation.GetFactionDataByID then
		local ok, data = pcall(C_Reputation.GetFactionDataByID, fid)
		if ok and readable(data) and type(data) == "table" and readable(data.reaction) then
			s = tonumber(data.reaction)
		end
	end
	if not s and fid and GetFactionInfoByID then
		local ok, _, _, sid = pcall(GetFactionInfoByID, fid)
		if ok and readable(sid) then
			s = tonumber(sid)
		end
	end
	if not s and fid and liveByID then s = liveByID[fid] end
	if not s and fname then
		local low = fname:lower()
		if liveByName and liveByName[low] then
			s = liveByName[low]
		elseif not liveByID and not liveByName then
			local byID, byName = scanLiveFactionMap()
			s = (fid and byID[fid]) or byName[low]
		end
	end
	if not s then
		s = (fid == 576 or (fname and fname:lower() == "timbermaw hold")) and 2 or 4
	end
	return s
end

function ns.GetRecipeStanding(obj, repState)
	local reqRep = (type(obj) == "table" and readable(obj.rep) and tonumber(obj.rep)) or 0
	if reqRep <= 0 then
		return nil, 0, true, nil
	end
	local isCamp = (obj.source == "camp" or obj.acqType == "camp")
	local fid = (not isCamp and readable(obj.repFactionID) and tonumber(obj.repFactionID))
		or (not isCamp and readable(obj.repFacID) and tonumber(obj.repFacID))
		or nil
	local fname = (not isCamp and readable(obj.repFaction) and type(obj.repFaction) == "string" and obj.repFaction ~= "" and obj.repFaction)
		or (not isCamp and readable(obj.repFac) and type(obj.repFac) == "string" and obj.repFac ~= "" and obj.repFac)
		or nil
	if isCamp or (not fid and not fname) then
		local s = (type(repState) == "table" and readable(repState.standing) and tonumber(repState.standing)) or 4
		local campName = (type(repState) == "table" and readable(repState.factionName) and type(repState.factionName) == "string" and repState.factionName ~= "" and repState.factionName)
			or "Merchant's Camp"
		return s, reqRep, (s >= reqRep), campName
	end

	local facs = type(repState) == "table" and readable(repState.factions) and type(repState.factions) == "table" and repState.factions or nil
	local s = facs and ((fid and readable(facs[fid]) and tonumber(facs[fid])) or (fname and readable(facs[fname]) and tonumber(facs[fname]))) or nil
	if not s then
		local ec = ns._evalCache
		local ck = fid or fname
		if ec and ck then
			ec.factionStandings = ec.factionStandings or {}
			s = ec.factionStandings[ck]
		end
		if not s then
			s = lookupLiveFactionStanding(fid, fname)
			if ec and ck then ec.factionStandings[ck] = s end
		end
	end
	return s, reqRep, (s >= reqRep), fname
end

function ns.BuildRecipeRepFields(recipe, repState, unlock)
	local rawRep = (readable(recipe) and type(recipe) == "table" and readable(recipe.rep) and tonumber(recipe.rep)) or 0
	if rawRep > 0 then
		local _, effReqRep, meetsRep, repFactionName = ns.GetRecipeStanding(recipe, repState)
		local reqRep = effReqRep or rawRep
		local repLabel = (ns.STANDING_NAMES and ns.STANDING_NAMES[reqRep]) or ("Rep " .. tostring(reqRep))
		local isCamp = (recipe.source == "camp" or recipe.acqType == "camp")
		repFactionName = isCamp and "Merchant" or repFactionName
		local repMet = meetsRep == true
		if unlock and unlock.meetsRep ~= nil then repMet = unlock.meetsRep == true end
		return reqRep, reqRep, repLabel, repFactionName, repMet
	end
	return 0, nil, nil, nil, true
end

-- Returns { factionID, factionName, playerFaction, standing, barMin, barMax, barValue, totalFromNeutral, factions, factionsDigest }
function ns.GetMerchantReputation()
	local ec = ns._evalCache
	if ec and ec.repState then
		return ec.repState
	end
	local playerFaction = UnitFactionGroup and UnitFactionGroup("player") or "Horde"
	local factionID = (playerFaction == "Alliance") and ns.FACTION_ALLIANCE or ns.FACTION_HORDE
	local defaultName = (playerFaction == "Alliance") and "Azeroth Commerce Authority" or "Durotar Supply and Logistics"
	local name, standing, bmin, bmax, bval

	if C_Reputation and C_Reputation.GetFactionDataByID then
		local ok, data = pcall(C_Reputation.GetFactionDataByID, factionID)
		if ok and readable(data) and type(data) == "table" and readable(data.reaction) and data.reaction then
			name = readable(data.name) and data.name or nil
			standing = data.reaction
			bmin = readable(data.currentReactionThreshold) and data.currentReactionThreshold or nil
			bmax = readable(data.nextReactionThreshold) and data.nextReactionThreshold or nil
			bval = readable(data.currentStanding) and data.currentStanding or nil
		end
	end
	if not standing and GetFactionInfoByID then
		local ok, fname, _, sid, low, high, val = pcall(GetFactionInfoByID, factionID)
		if ok and readable(sid) and sid then
			name = readable(fname) and fname or nil
			standing = sid
			bmin = readable(low) and low or nil
			bmax = readable(high) and high or nil
			bval = readable(val) and val or nil
		end
	end

	standing = tonumber(standing) or 4
	bmin = tonumber(bmin) or 0
	bmax = tonumber(bmax) or 3000
	bval = tonumber(bval) or 0

	local tierOffsets = { [4] = 0, [5] = 3000, [6] = 9000, [7] = 21000, [8] = 42000 }
	local totalFromNeutral
	if standing > 4 and bmin == 0 and tierOffsets[standing] then
		totalFromNeutral = tierOffsets[standing] + math.max(0, bval)
	else
		totalFromNeutral = math.max(0, bval)
	end

	local liveByID, liveByName = scanLiveFactionMap()
	local factions, digestParts = {}, {}
	for _, entry in ipairs(CATALOG_REP_FACTIONS) do
		local s = lookupLiveFactionStanding(entry.id, entry.name, liveByID, liveByName)
		factions[entry.id] = s
		factions[entry.name] = s
		digestParts[#digestParts + 1] = tostring(entry.id) .. ":" .. tostring(s)
		if ec then
			ec.factionStandings = ec.factionStandings or {}
			ec.factionStandings[entry.id] = s
		end
	end

	local repRes = {
		factionID = factionID,
		factionName = (name and name ~= "") and name or defaultName,
		playerFaction = playerFaction,
		standing = standing,
		standingName = ns.STANDING_NAMES[standing] or "Neutral",
		barMin = bmin,
		barMax = bmax,
		barValue = bval,
		inTierCurrent = math.max(0, bval - bmin),
		inTierMax = math.max(1, bmax - bmin),
		totalFromNeutral = totalFromNeutral,
		factions = factions,
		factionsDigest = table.concat(digestParts, "|"),
	}
	local liveRepSig = tostring(standing) .. ":" .. tostring(totalFromNeutral) .. ":" .. tostring(playerFaction) .. ":" .. tostring(repRes.factionsDigest)
	if repOverviewMemo.lastLiveRepSig ~= nil and repOverviewMemo.lastLiveRepSig ~= liveRepSig then
		ns.repStateEpoch = (ns.repStateEpoch or 1) + 1
		if repOverviewMemo.liveFactionCache then
			repOverviewMemo.liveFactionCache.epoch = ns.repStateEpoch
		end
	end
	repOverviewMemo.lastLiveRepSig = liveRepSig
	if ec then
		ec.repState = repRes
	end
	return repRes
end

function ns.IsOtherExceptionRecipe(recipe)
	if not readable(recipe) or type(recipe) ~= "table" then return false end
	if recipe.prof == "others" or recipe.anyChar == true then return true end
	local toolID = readableTradeVal(recipe.toolItemID) and tonumber(recipe.toolItemID) or nil
	return toolID ~= nil and toolID > 0
end

function ns.EvaluateUnlock(profKey, reqSkill, reqRep, favorCost, recipe, profMap, repState)
	reqSkill = tonumber(reqSkill) or 1
	reqRep = tonumber(reqRep) or (recipe and readable(recipe.rep) and tonumber(recipe.rep)) or 0
	favorCost = tonumber(favorCost) or 0
	local isAnyChar = recipe and recipe.anyChar == true
	local playerSkill = profMap and profMap[profKey]
	local hasProf = isAnyChar or (playerSkill ~= nil)
	local anyProfLearned = profMap and next(profMap) ~= nil or false
	local meetsSkill = isAnyChar or (hasProf and (playerSkill >= reqSkill)) or false
	local meetsRep = true
	local repFactionName = nil
	if reqRep > 0 then
		local standingObj = recipe
		if not standingObj or ((tonumber(standingObj.rep) or 0) <= 0) then
			standingObj = {
				rep = reqRep,
				source = recipe and recipe.source,
				acqType = recipe and recipe.acqType,
				repFactionID = recipe and recipe.repFactionID,
				repFaction = recipe and recipe.repFaction,
			}
		end
		local _
		_, reqRep, meetsRep, repFactionName = ns.GetRecipeStanding(standingObj, repState)
	end
	local knownInfo = (recipe and recipe.source ~= "gather" and ns.GetRecipeKnownInfo)
		and ns.GetRecipeKnownInfo(recipe) or nil
	local known
	if recipe and recipe.source == "gather" then
		known = (hasProf and meetsSkill) and true or false
	elseif recipe and ns.IsRecipeKnown and ns.IsRecipeKnown ~= ns._baseIsRecipeKnown then
		known = (ns.IsRecipeKnown(recipe) == true)
	elseif knownInfo ~= nil then
		known = (knownInfo.known == true)
	else
		known = (recipe and ns.IsRecipeKnown and ns.IsRecipeKnown(recipe) == true) or false
	end
	local altTag = formatAltKnownTag(knownInfo)
	local unlockedNow = known or ((not anyProfLearned or meetsSkill) and meetsRep)
	local bracket, minCharLevel = ns.SkillRankBracket(reqSkill)

	local parts = { tostring(reqSkill) }
	if reqRep and reqRep > 0 then
		parts[#parts + 1] = ns.STANDING_NAMES[reqRep] or ("Rep " .. reqRep)
	end
	if favorCost > 0 then
		parts[#parts + 1] = tostring(favorCost) .. "F"
	elseif recipe and recipe.source == "gather" then
		parts[#parts + 1] = "Gather"
	elseif recipe and recipe.acqType == "ah" then
		parts[#parts + 1] = "AH"
	elseif recipe and (recipe.acqType == "vendor" or recipe.acqType == "vendor_ah") then
		parts[#parts + 1] = "Vendor"
	elseif recipe and recipe.acqType == "quest" then
		parts[#parts + 1] = "Quest"
	elseif recipe and recipe.acqType == "drop_bop" then
		parts[#parts + 1] = "Drop"
	elseif recipe and recipe.acqType == "start" then
		parts[#parts + 1] = "Starter"
	elseif recipe and (recipe.acqType == "trainer" or recipe.source == "trainer") then
		parts[#parts + 1] = "Trainer"
	end
	local label = table.concat(parts, " · ")

	local color
	if known then
		color = "|cff33ff33"
		label = label .. (altTag and (" (" .. altTag .. ")") or " (Known)")
	elseif hasProf and meetsSkill and meetsRep then
		color = "|cff66ee66"
	elseif not meetsRep then
		color = "|cffff6666"
	elseif hasProf and not meetsSkill then
		color = "|cffffaa44"
	else
		color = "|cffcccccc"
	end

	return {
		known = known,
		knownOnActive = knownInfo and knownInfo.knownOnActive or false,
		knownAltNames = knownInfo and knownInfo.altNames or nil,
		hasProf = hasProf,
		anyProfLearned = anyProfLearned,
		playerSkill = playerSkill,
		meetsSkill = meetsSkill,
		meetsRep = meetsRep,
		repFactionName = repFactionName,
		unlockedNow = unlockedNow,
		bracket = bracket,
		minCharLevel = minCharLevel,
		label = label,
		coloredLabel = color .. label .. "|r",
		sortScore = reqSkill + (reqRep * 1000),
		isSmeltedBar = (profKey == "mining" and recipe ~= nil and recipe.source ~= "gather"),
		isOtherException = ns.IsOtherExceptionRecipe(recipe),
	}
end

function ns.MatchesGlobalFilters(profKey, unlockInfo, profFilter, unlockFilter)
	profFilter = profFilter or "all"
	unlockFilter = unlockFilter or "all"

	if profFilter == "mine_profs" then
		if unlockInfo.anyProfLearned and not unlockInfo.hasProf then
			return false
		end
	elseif profFilter == "others" then
		if profKey ~= "others" and not (unlockInfo and unlockInfo.isOtherException) then
			return false
		end
	elseif profFilter ~= "all" then
		-- Allow Blacksmithing filter to also match smelted bar bundles tagged under Mining
		if profKey ~= profFilter and not (profFilter == "blacksmithing" and unlockInfo and unlockInfo.isSmeltedBar) then
			return false
		end
	end

	if unlockFilter == "applies" or unlockFilter == "mine_profs" then
		if unlockInfo.anyProfLearned and not unlockInfo.hasProf then
			return false
		end
	elseif unlockFilter == "unlocked" then
		if not unlockInfo.unlockedNow then
			return false
		end
	elseif unlockFilter == "known" then
		if not unlockInfo.known then
			return false
		end
	elseif unlockFilter == "locked" then
		if unlockInfo.known or (unlockInfo.hasProf and unlockInfo.meetsSkill and unlockInfo.meetsRep) then
			return false
		end
	end

	return true
end

---------------------------------------------------------------------------------------------------
-- Generic Multi-Column Sorter (nil values always sorted last regardless of direction)

do
	local function sortSafeStr(v)
		if not readable(v) or v == nil then return "" end
		if type(v) == "string" then return v end
		return tostring(v)
	end

	local function sortNormVal(v)
		if not readable(v) or v == nil then return nil, nil end
		local tv = type(v)
		if tv == "number" then
			if v ~= v or v == math.huge or v == -math.huge then return nil, nil end
			return 1, v
		elseif tv == "string" then
			return 2, v
		elseif tv == "boolean" then
			return 3, v and 1 or 0
		end
		return nil, nil
	end

	local function sortCmpNormalized(ka, va, kb, vb, asc)
		if ka == nil and kb == nil then return nil end
		if ka == nil then return false end
		if kb == nil then return true end
		if ka ~= kb then return ka < kb end
		if va ~= vb then
			if asc then return va < vb else return va > vb end
		end
		return nil
	end

	local sortStateCol, sortStateAsc, sortStateTieCol, sortStateIsString, sortStateLowerKeys
	local sortLowerCache = {}

	local function sortRowComparator(a, b)
		if not readable(a) or type(a) ~= "table" then return false end
		if not readable(b) or type(b) ~= "table" then return true end
		if sortStateCol ~= nil then
			local ka, va, kb, vb
			if sortStateIsString then
				va = sortStateLowerKeys[a]
				vb = sortStateLowerKeys[b]
				ka = (va ~= nil) and 2 or nil
				kb = (vb ~= nil) and 2 or nil
			else
				ka, va = sortNormVal(a[sortStateCol])
				kb, vb = sortNormVal(b[sortStateCol])
			end
			local res = sortCmpNormalized(ka, va, kb, vb, sortStateAsc)
			if res ~= nil then return res end
		end
		if sortStateTieCol ~= nil then
			local ta, tva = sortNormVal(a[sortStateTieCol])
			local tb, tvb = sortNormVal(b[sortStateTieCol])
			local res = sortCmpNormalized(ta, tva, tb, tvb, true)
			if res ~= nil then return res end
		end
		local na = sortSafeStr(a.name or a.crateName or a.writName)
		local nb = sortSafeStr(b.name or b.crateName or b.writName)
		if na ~= nb then return na < nb end
		return sortSafeStr(a.reagentName or a.idx) < sortSafeStr(b.reagentName or b.idx)
	end

	function ns.SortRows(rows, sortCol, sortAsc, tieCol, stringCols)
		if not readable(rows) or type(rows) ~= "table" or #rows <= 1 then return end
		local hasSortCol = readable(sortCol) and sortCol ~= nil
		local isString = (hasSortCol and readable(stringCols) and type(stringCols) == "table") and (stringCols[sortCol] and true or false) or false
		local hasTieCol = readable(tieCol) and tieCol ~= nil
		local lowerKeys = nil
		if hasSortCol and isString then
			lowerKeys = sortLowerCache
			for i = 1, #rows do
				local r = rows[i]
				if readable(r) and type(r) == "table" then
					local v = r[sortCol]
					if readable(v) and v ~= nil then
						lowerKeys[r] = string.lower(type(v) == "string" and v or tostring(v))
					end
				end
			end
		end
		sortStateCol = hasSortCol and sortCol or nil
		sortStateAsc = sortAsc
		sortStateTieCol = hasTieCol and tieCol or nil
		sortStateIsString = isString
		sortStateLowerKeys = lowerKeys
		local ok, err = pcall(table.sort, rows, sortRowComparator)
		sortStateCol = nil
		sortStateTieCol = nil
		sortStateIsString = false
		sortStateLowerKeys = nil
		if lowerKeys then
			for k in pairs(lowerKeys) do
				lowerKeys[k] = nil
			end
		end
		if not ok then error(err, 0) end
	end
end

---------------------------------------------------------------------------------------------------
-- 1. Waylaid Crates Row Builder (Merchant's Favor Optimizer)

function ns.GetCrateReward(crate)
	local db = ns.GetDB()
	local custom = db and db.rewards and db.rewards[crate.tier] and db.rewards[crate.tier][crate.quality]
	local def = ns.DEFAULT_REWARDS[crate.tier] and ns.DEFAULT_REWARDS[crate.tier][crate.quality]
	local tokens = (custom and custom.tokens) or (def and def.tokens) or 0
	local copper = (custom and custom.copper ~= nil) and custom.copper or (def and def.copper or 0)
	return tokens, copper, def and def.unconfirmed and not (custom and custom.tokens)
end

local function buildCrateRowsImpl(opts, evalState)
	local yieldBudget = type(opts.yieldBudget) == "function" and opts.yieldBudget or nil
	local minimalBest = opts.minimalBest == true
	local rawSearch = (readable(opts.search) and type(opts.search) == "string") and opts.search or ""
	local needle = rawSearch:lower():match("^%s*(.-)%s*$")
	local bestOnly = opts.bestOnly and true or false
	local crateMode = opts.crateMode or "cheapest" -- "cheapest" | "craft" | "buy"
	local subCraftMode = opts.subCraftMode or "smart"
	local subCraftOverrides = opts.subCraftOverrides
	local profFilter = opts.profFilter or "all"
	local unlockFilter = opts.unlockFilter or "all"
	local counts = opts.ownedCounts or {}
	local profMap = opts.profMap or ns.GetPlayerProfessions()
	local repState = opts.repState or ns.GetMerchantReputation()
	local econOverride = normalizeEconOverrideArg(opts.econOverride or opts.economy or opts.econKey)

	if minimalBest then
		local firstIdx = opts.startIndex or 1
		local lastIdx = math.min(opts.endIndex or #ns.CRATES, #ns.CRATES)
		local bestToken = opts.bestPricePerToken
		local craftOptions = {profMap=profMap, subCraftMode=subCraftMode, subCraftOverrides=subCraftOverrides, econOverride=econOverride}
		opts.outNextIndex, opts.outDone = nil, nil
		for crateIdx = firstIdx, lastIdx do
			local crate = ns.CRATES[crateIdx]
			local cratePrice = ns.GetItemMarketPrice(crate.itemID, econOverride)
			local tokens, rewardCopper = ns.GetCrateReward(crate)
			if tokens and tokens > 0 and cratePrice ~= nil then
				for _, bundle in ipairs(crate.bundles) do
					craftOptions.parentProf = bundle.prof
					local craftOpt = ns.GetItemCraftOption and ns.GetItemCraftOption(bundle.itemID, craftOptions) or nil
					if crateMode ~= "craft" or craftOpt ~= nil then
						local unlock = ns.EvaluateUnlock(bundle.prof, bundle.skill, 0, 0, craftOpt and craftOpt.recipe or nil, profMap, repState)
						if ns.MatchesGlobalFilters(bundle.prof, unlock, profFilter, unlockFilter) then
							local buyEach = ns.GetItemMarketPrice(bundle.itemID, econOverride)
							local buyTotal = buyEach and (buyEach * bundle.qty) or nil
							local craftEach = craftOpt and craftOpt.unitCraftCost or nil
							local craftTotal = craftEach and (craftEach * bundle.qty) or nil
							local reagentTotal
							if crateMode == "buy" then
								reagentTotal = buyTotal
							elseif crateMode == "craft" then
								reagentTotal = craftTotal
							else
								local ov = subCraftOverrides and subCraftOverrides[bundle.itemID]
								if ov == "craft" and craftTotal then
									reagentTotal = craftTotal
								elseif ov == "buy" and buyTotal then
									reagentTotal = buyTotal
								elseif craftTotal and buyTotal then
									reagentTotal = math.min(craftTotal, buyTotal)
								else
									reagentTotal = craftTotal or buyTotal
								end
							end
							if reagentTotal ~= nil then
								local totalPrice = cratePrice + reagentTotal - (rewardCopper or 0)
								local pricePerToken = totalPrice / tokens
								if bestToken == nil or pricePerToken < bestToken then bestToken = pricePerToken end
							end
						end
					end
				end
			end
			if yieldBudget and yieldBudget() then
				lastIdx = crateIdx
				break
			end
		end
		if lastIdx < #ns.CRATES then opts.outNextIndex = lastIdx + 1 else opts.outDone = true end
		local best = bestToken and {pricePerToken=bestToken} or nil
		if opts.outNextIndex then return nil, best end
		return {}, best
	end

	local allRows = {}
	local pricedCount, totalCombos, matchedFilterCombos = 0, 0, 0
	local bestOverallRow = nil
	local craftOptions = {profMap=profMap, subCraftMode=subCraftMode, subCraftOverrides=subCraftOverrides, econOverride=econOverride}

	for _, crate in ipairs(ns.CRATES) do
		local crateDisplay = ns.ItemName(crate.itemID, crate.name)
		local crateShort = crateDisplay:gsub("^Waylaid Crate:%s*", "")
		local crateDisplayLow = (needle ~= "") and crateDisplay:lower() or nil
		local crateShortLow = (needle ~= "") and crateShort:lower() or nil
		local crateTierLow = (needle ~= "") and crate.tier:lower() or nil
		local cratePrice, crateSource, crateStock = ns.GetItemMarketPrice(crate.itemID, econOverride)
		local tokens, rewardCopper, unconfirmed = ns.GetCrateReward(crate)
		local bestForThisCrate = nil

		for _, bundle in ipairs(crate.bundles) do
			craftOptions.parentProf = bundle.prof
			local craftOpt = ns.GetItemCraftOption and ns.GetItemCraftOption(bundle.itemID, craftOptions) or nil
			local hasCraft = (craftOpt ~= nil)

			if crateMode ~= "craft" or hasCraft then
				local fakeRec = hasCraft and craftOpt.recipe or nil
				local unlock = ns.EvaluateUnlock(bundle.prof, bundle.skill, 0, 0, fakeRec, profMap, repState)
				if ns.MatchesGlobalFilters(bundle.prof, unlock, profFilter, unlockFilter) then
					matchedFilterCombos = matchedFilterCombos + 1
					local reagentDisplay = ns.ItemName(bundle.itemID, bundle.name)
					local matchesSearch = (needle == "")
						or crateDisplayLow:find(needle, 1, true)
						or crateShortLow:find(needle, 1, true)
						or reagentDisplay:lower():find(needle, 1, true)
						or crateTierLow:find(needle, 1, true)
						or bundle.prof:lower():find(needle, 1, true)
					if matchesSearch then
					totalCombos = totalCombos + 1
					local qty = bundle.qty

					local buyEach, buySource, reagentStock = ns.GetItemMarketPrice(bundle.itemID, econOverride)
					local buyTotal = buyEach and (buyEach * qty) or nil

					local craftEach = craftOpt and craftOpt.unitCraftCost or nil
					local craftTotal = craftEach and (craftEach * qty) or nil
					local craftSource = craftOpt and ("Craft (" .. craftOpt.profLabel .. ")") or nil

					local reagentEach, reagentTotal, reagentSource, chosenMode
					if crateMode == "buy" then
						reagentEach, reagentTotal, reagentSource = buyEach, buyTotal, buySource
						chosenMode = buyTotal and "Buy" or "—"
					elseif crateMode == "craft" then
						reagentEach, reagentTotal, reagentSource = craftEach, craftTotal, craftSource
						chosenMode = craftTotal and "Craft" or "—"
					else
						local ov = subCraftOverrides and subCraftOverrides[bundle.itemID]
						if ov == "craft" and craftTotal then
							reagentEach, reagentTotal, reagentSource, chosenMode = craftEach, craftTotal, craftSource, "Craft"
						elseif ov == "buy" and buyTotal then
							reagentEach, reagentTotal, reagentSource, chosenMode = buyEach, buyTotal, buySource, "Buy"
						elseif craftTotal and buyTotal then
							if craftTotal <= buyTotal then
								reagentEach, reagentTotal, reagentSource, chosenMode = craftEach, craftTotal, craftSource, "Craft"
							else
								reagentEach, reagentTotal, reagentSource, chosenMode = buyEach, buyTotal, buySource, "Buy"
							end
						elseif craftTotal then
							reagentEach, reagentTotal, reagentSource, chosenMode = craftEach, craftTotal, craftSource, "Craft"
						elseif buyTotal then
							reagentEach, reagentTotal, reagentSource, chosenMode = buyEach, buyTotal, buySource, "Buy"
						else
							reagentEach, reagentTotal, reagentSource, chosenMode = nil, nil, nil, "—"
						end
					end

					local grossTotal = (cratePrice and reagentTotal) and (cratePrice + reagentTotal) or nil
					local totalPrice = grossTotal and (grossTotal - rewardCopper) or nil
					local pricePerToken = (totalPrice and tokens and tokens > 0) and (totalPrice / tokens) or nil

					if pricePerToken ~= nil then
						pricedCount = pricedCount + 1
					end
			local replacesBest = not bestForThisCrate
				or (pricePerToken ~= nil and (bestForThisCrate.pricePerToken == nil or pricePerToken < bestForThisCrate.pricePerToken))
				or (bestForThisCrate.pricePerToken == nil and reagentTotal ~= nil
					and (bestForThisCrate.reagentTotal == nil or reagentTotal < bestForThisCrate.reagentTotal))

			if not bestOnly or replacesBest then
					local profObj = ns.PROF_BY_KEY[bundle.prof]
					local crateDailySold = ns.GetDailySold(crate.itemID, econOverride)
					local reagentDailySold = ns.GetDailySold(bundle.itemID, econOverride)
					local row = {
						crate = crate,
						crateID = crate.itemID,
						crateFullName = crateDisplay,
						crateName = crateShort,
						crateQuality = crate.quality,
						crateIcon = ns.ItemIcon(crate.itemID, CRATE_ICON),
						cratePrice = cratePrice,
						crateSource = crateSource,
						crateStock = crateStock,
						crateDailySold = crateDailySold,
						reagentID = bundle.itemID,
						reagentEnglishName = bundle.name,
						reagentName = reagentDisplay,
						reagentIcon = ns.ItemIcon(bundle.itemID, QUESTION_ICON),
						reagentEach = reagentEach,
						reagentSource = reagentSource,
						reagentStock = reagentStock,
						reagentDailySold = reagentDailySold,
						dailySold = (reagentDailySold ~= nil) and reagentDailySold or crateDailySold,
						reagentQty = qty,
						reagentOwned = counts[reagentDisplay] or counts[bundle.name] or 0,
						reagentTotal = reagentTotal,
						buyEach = buyEach,
						buyTotal = buyTotal,
						buySource = buySource,
						craftEach = craftEach,
						craftTotal = craftTotal,
						craftOpt = craftOpt,
						hasCraft = hasCraft,
						mode = chosenMode,
						prof = bundle.prof,
						profLabel = profObj and profObj.label or "",
						skill = bundle.skill,
						unlock = unlock,
						tokens = tokens,
						reward = rewardCopper,
						grossTotal = grossTotal,
						totalPrice = totalPrice,
						pricePerToken = pricePerToken,
						unconfirmed = unconfirmed,
					}

					if row.pricePerToken ~= nil and (not bestOverallRow or row.pricePerToken < bestOverallRow.pricePerToken) then
						bestOverallRow = row
					end

					if not bestForThisCrate or (row.pricePerToken ~= nil and (bestForThisCrate.pricePerToken == nil or row.pricePerToken < bestForThisCrate.pricePerToken)) then
						bestForThisCrate = row
					elseif bestForThisCrate.pricePerToken == nil and row.reagentTotal ~= nil and (bestForThisCrate.reagentTotal == nil or row.reagentTotal < bestForThisCrate.reagentTotal) then
						bestForThisCrate = row
					end

					if not bestOnly then
						allRows[#allRows + 1] = row
					end
			end
					end
				end
			end
			if yieldBudget and not opts._isFallback and coroutine.running()
				and yieldBudget() then
				ns.PopEvalOpts(evalState.tok)
				ns.EndEval()
				coroutine.yield()
				ns.BeginEval()
				evalState.tok = ns.PushEvalOpts(opts)
			end
		end

		if bestOnly and bestForThisCrate then
			allRows[#allRows + 1] = bestForThisCrate
		end
	end

	-- If a non-crate profession filter (e.g. Alchemy, Cooking, First Aid, Enchanting) hid all 96 crate rows,
	-- automatically fall back to showing all crates so Favor buyers never face a blank table.
	if matchedFilterCombos == 0 and (profFilter ~= "all" or unlockFilter ~= "all") and not opts._isFallback then
		local fbOpts = {}
		for k, v in pairs(opts) do fbOpts[k] = v end
		fbOpts.profFilter = "all"
		fbOpts.unlockFilter = "all"
		fbOpts._isFallback = true
		local fbRows, fbBest, fbPriced, fbTotal = ns.BuildCrateRows(fbOpts)
		return fbRows, fbBest, fbPriced, fbTotal, profFilter
	end

	return allRows, bestOverallRow, pricedCount, totalCombos, nil
end

function ns.BuildCrateRows(opts)
	opts = (readable(opts) and type(opts) == "table") and opts or {}
	local parentDepth = evalDepth
	ns.BeginEval()
	local evalState = { tok = ns.PushEvalOpts(opts) }
	if type(opts.yieldBudget) == "function" and not opts._isFallback and coroutine.running() then
		local r1, r2, r3, r4, r5 = buildCrateRowsImpl(opts, evalState)
		ns.PopEvalOpts(evalState.tok)
		while evalDepth > parentDepth do ns.EndEval() end
		return r1, r2, r3, r4, r5
	end
	local ok, r1, r2, r3, r4, r5 = pcall(buildCrateRowsImpl, opts, evalState)
	ns.PopEvalOpts(evalState.tok)
	while evalDepth > parentDepth do ns.EndEval() end
	if not ok then error(r1, 0) end
	return r1, r2, r3, r4, r5
end

---------------------------------------------------------------------------------------------------
-- 2. Craftsman's Writs Row Builder (Merchant Reputation Optimizer: Craft vs Buy + Tiered Writ Coin Pouch + Area)

function ns.GetWritPouchInfo(writ)
	if type(writ) == "table" then
		local byRep = ns.WRIT_POUCH_BY_REP and writ.rep and ns.WRIT_POUCH_BY_REP[tonumber(writ.rep)]
		if byRep then
			return tonumber(writ.pouchCopper) or tonumber(byRep.avgMoneyCopper) or 18750,
				writ.pouchItemID or byRep.id,
				writ.tier or byRep.tier,
				tonumber(writ.pouchMaxCopper) or tonumber(byRep.maxMoneyCopper)
		end
		if tonumber(writ.pouchCopper) then
			return tonumber(writ.pouchCopper), writ.pouchItemID, writ.tier, tonumber(writ.pouchMaxCopper)
		end
		local r = tonumber(writ.rep) or 0
		if r > 0 and r <= 175 then
			return 7500, 284584, "Journeyman", 10000
		elseif r > 175 and r <= 225 then
			return 18750, 284585, "Expert", 25000
		elseif r > 225 then
			return 45000, 284586, "Artisan", 60000
		end
	end
	local def = (ns.WRIT_POUCH_INFO and tonumber(ns.WRIT_POUCH_INFO.defaultCopper))
		or tonumber(ns.DEFAULT_WRIT_POUCH_COPPER)
		or 18750
	return def, 284585, "Expert", 25000
end

function ns.GetWritPouchRefund(writ, opts)
	local safeOpts = (readable(opts) and type(opts) == "table") and opts or nil
	if safeOpts and safeOpts.includeWritPouch == false then
		return 0
	end
	local db = ns.GetDB()
	local safeDB = (readable(db) and type(db) == "table") and db or nil
	if (not safeOpts or safeOpts.includeWritPouch == nil) and safeDB and safeDB.includeWritPouch == false then
		return 0
	end
	local rawOptPouch = safeOpts and readable(safeOpts.writPouchCopper) and safeOpts.writPouchCopper or nil
	local rawDBPouch = safeDB and readable(safeDB.customWritPouchCopper) and safeDB.customWritPouchCopper or nil
	local custom = tonumber(rawOptPouch) or tonumber(rawDBPouch)
	if custom and custom == custom and custom >= 0 and custom < math.huge then
		return math.floor(custom + 0.5)
	end
	local copper = ns.GetWritPouchInfo(writ)
	return math.floor((copper or (ns.DEFAULT_WRIT_POUCH_COPPER or 18750)) + 0.5)
end

function ns.GetWritZoneInfo(writ)
	if type(writ) ~= "table" or not readable(writ) then return "Unmapped", "unmapped", nil, nil, nil end
	local z = type(writ.zone) == "string" and readable(writ.zone) and writ.zone:match("^%s*(.-)%s*$")
	if z == "" or z == "Unknown" or z == "Unmapped" then z = nil end
	local npc, x, y = writ.npc, writ.x, writ.y
	if z and npc and x and y then return z, "static", npc, x, y end

	local db, id = _G.MerchantMasterDB, writ.itemID
	local zones = type(db) == "table" and readable(db) and db.learnedWritZones
	id = readable(id) and id or nil
	local learned = id and type(zones) == "table" and readable(zones) and zones[id]
	if type(learned) == "table" and readable(learned) and readable(learned.source)
		and learned.source ~= "quest_accept" and learned.source ~= "bettermaps"
		and type(learned.zone) == "string" and readable(learned.zone) then
		local lz = learned.zone:match("^%s*(.-)%s*$")
		if lz ~= "" and lz ~= "Unknown" and lz ~= "Unmapped" then
			local lnpc = readable(learned.npc) and learned.npc or nil
			local lx = readable(learned.x) and learned.x or nil
			local ly = readable(learned.y) and learned.y or nil
			if not z then return lz, "learned", lnpc or npc, lx or x, ly or y end
			if lz == z then npc, x, y = npc or lnpc, x or lx, y or ly end
		end
	end
	if z then return z, "static", npc, x, y end
	local hint = id and ns.WRIT_ZONE_HINTS and ns.WRIT_ZONE_HINTS[id]
	if type(hint) == "string" then
		local hz = hint:match("^%s*(.-)%s*$")
		if hz ~= "" then
			return hz, "hint", writ.npc, writ.x, writ.y
		end
	end
	return "Unmapped", "unmapped", nil, nil, nil
end

function ns.GetWritZoneLabel(writ)
	local z, src = ns.GetWritZoneInfo(writ)
	if src == "hint" or src == "unmapped" then return "Unmapped" end
	return z
end

function ns.GetWritZones()
	local counts = {}
	local reps = {}
	local order = {}
	local unmappedCount, unmappedRep = 0, 0
	local mappedCount = 0

	for _, writ in ipairs(ns.WRITS or {}) do
		local z = ns.GetWritZoneLabel(writ)
		local r = tonumber(writ.rep) or 0
		if z == "Unmapped" then
			unmappedCount = unmappedCount + 1
			unmappedRep = unmappedRep + r
		else
			mappedCount = mappedCount + 1
			if not counts[z] then
				counts[z] = 0
				reps[z] = 0
				order[#order + 1] = z
			end
			counts[z] = counts[z] + 1
			reps[z] = reps[z] + r
		end
	end

	table.sort(order, function(a, b)
		if counts[a] ~= counts[b] then
			return counts[a] > counts[b]
		end
		return a < b
	end)

	local list = {
		{ key = "all", label = "Area: All Zones" },
		{ key = "mapped", label = string.format("Area: Known Areas (%d)", mappedCount), count = mappedCount },
	}
	for _, z in ipairs(order) do
		list[#list + 1] = {
			key = z,
			label = string.format("%s (%d · +%d Rep)", z, counts[z], reps[z]),
			count = counts[z],
			totalRep = reps[z],
		}
	end
	if unmappedCount > 0 then
		list[#list + 1] = {
			key = "unmapped",
			label = string.format("Unmapped (%d · +%d Rep)", unmappedCount, unmappedRep),
			count = unmappedCount,
			totalRep = unmappedRep,
		}
	end
	return list
end

function ns.MatchesWritZoneFilter(writ, zoneFilter)
	zoneFilter = zoneFilter or "all"
	if zoneFilter == "" or zoneFilter == "all" then
		return true
	end
	local z = ns.GetWritZoneLabel(writ)
	if zoneFilter == "mapped" then
		return z ~= "Unmapped"
	elseif zoneFilter == "unmapped" then
		return z == "Unmapped"
	end
	if z == zoneFilter then
		return true
	end
	return z:lower():find( tostring(zoneFilter):lower(), 1, true ) ~= nil
end

local function resolveQuestFlagFn()
	local questLog = _G.C_QuestLog
	if readable(questLog) and type(questLog) == "table" and type(questLog.IsQuestFlaggedCompleted) == "function" then
		return questLog.IsQuestFlaggedCompleted
	elseif type(_G.IsQuestFlaggedCompleted) == "function" then
		return _G.IsQuestFlaggedCompleted
	end
	return nil
end

local function isWritCompletedInternal(qid, charTable, defaultChar, liveFn)
	if not qid then return false end
	if readable(charTable) and type(charTable) == "table" then
		local doneMap = readable(charTable.completedWrits) and type(charTable.completedWrits) == "table"
			and charTable.completedWrits or nil
		if doneMap and doneMap[qid] == true then
			return true
		end
		if liveFn and charTable == defaultChar then
			local ok, value = pcall(liveFn, qid)
			if ok and readable(value) and type(value) == "boolean" and value == true then
				charTable.completedWrits = type(charTable.completedWrits) == "table" and charTable.completedWrits or {}
				charTable.completedWrits[qid] = true
				return true
			end
		end
	end
	return false
end

function ns.SyncActiveCharCompletedWrits()
	local char = ns.activeChar or (ns.app and ns.app.char)
	local liveFn = resolveQuestFlagFn()
	if not readable(char) or type(char) ~= "table" or not liveFn or type(ns.WRITS) ~= "table" then
		return 0
	end
	char.completedWrits = readable(char.completedWrits) and type(char.completedWrits) == "table"
		and char.completedWrits or {}
	local newlySynced = 0
	for _, w in ipairs(ns.WRITS) do
		local qid = validItemID(w.questID)
		if qid and char.completedWrits[qid] ~= true then
			local ok, value = pcall(liveFn, qid)
			if ok and readable(value) and value == true then
				char.completedWrits[qid] = true
				newlySynced = newlySynced + 1
			end
		end
	end
	return newlySynced
end

function ns.GetWritCompletionSummary(writ, cachedEconChars)
	local qid = (readable(writ) and type(writ) == "table")
		and validItemID(writ.questID) or validItemID(writ)
	local defaultChar = ns.activeChar or (ns.app and ns.app.char)
	local liveFn = resolveQuestFlagFn()
	local doneOnActive = isWritCompletedInternal(qid, defaultChar, defaultChar, liveFn)
	local chars = cachedEconChars or (ns._evalCache and ns._evalCache.writEconChars)
	if not chars then
		chars = ns.GetEconomyCharacters()
		if ns._evalCache then ns._evalCache.writEconChars = chars end
	end
	local doneCount, totalChars = 0, 0
	local doneChars, openChars = {}, {}
	local sawActive = false
	for _, ch in ipairs(chars or {}) do
		if type(ch) == "table" then
			totalChars = totalChars + 1
			if ch == defaultChar then sawActive = true end
			local short = ch.firstName or ch.name or "?"
			if isWritCompletedInternal(qid, ch, defaultChar, liveFn) then
				doneCount = doneCount + 1
				doneChars[#doneChars + 1] = short
			else
				openChars[#openChars + 1] = short
			end
		end
	end
	if totalChars == 0 and type(defaultChar) == "table" then
		totalChars = 1
		local short = defaultChar.firstName or defaultChar.name or "Active"
		if doneOnActive then
			doneCount = 1
			doneChars[1] = short
		else
			openChars[1] = short
		end
	elseif not sawActive and type(defaultChar) == "table" and doneOnActive then
		doneCount = doneCount + 1
		totalChars = totalChars + 1
		doneChars[#doneChars + 1] = defaultChar.firstName or defaultChar.name or "Active"
	end
	return {
		doneOnActive = doneOnActive,
		doneCount = doneCount,
		totalChars = totalChars,
		doneChars = doneChars,
		openChars = openChars,
	}
end

-- Dec 8, 2026: Craftsman's Writs are one-time completion quests per character (were daily).
-- Preserves RecordWritTurnInCooldown name for existing event handlers/tests while recording permanent completion.
function ns.RecordWritTurnInCooldown(questID, nowEpoch)
	local qid = validItemID(questID)
	if not qid then return false end
	if nowEpoch ~= nil and not finiteNumber(nowEpoch, true) then return false end
	local char = ns.activeChar or (ns.app and ns.app.char)
	if not readable(char) or type(char) ~= "table" then return false end
	char.completedWrits = readable(char.completedWrits) and type(char.completedWrits) == "table"
		and char.completedWrits or {}
	char.completedWrits[qid] = true
	if readable(char.writCooldowns) and type(char.writCooldowns) == "table" then
		char.writCooldowns[qid] = nil
	end
	return true
end

function ns.GetWritCooldownInfo(writ, opts)
	opts = (readable(opts) and type(opts) == "table") and opts or {}
	local qid
	if readable(writ) and type(writ) == "table" then
		qid = validItemID(writ.questID)
	else
		qid = validItemID(writ)
	end
	if not qid then
		return { hasCooldown = false, isOneTime = false, completed = false, available = false, onCooldown = false, remainingSeconds = 0, shortText = "-", sortValue = 999999 }
	end
	local allChars = (opts.char == nil and opts.currentCharOnly ~= true) and ns.IsAllCharsCraftableActive(opts) or false
	local ec = ns._evalCache
	local cdBucket = ec and ec.writCdByMode and (allChars and ec.writCdByMode.all or ec.writCdByMode.self)
	if cdBucket and opts.now == nil and opts.char == nil and cdBucket[qid] then
		return cdBucket[qid]
	end
	if allChars and type(writ) == "table" then
		local activeCh = ns.activeChar or (ns.app and ns.app.char)
		local knowingChars = {}
		for _, ch in ipairs(ns.GetEconomyCharacters()) do
			local isAct = (ch == activeCh)
			local pm = isAct and ns.GetLivePlayerProfessions() or ns.GetCharProfessions(ch)
			if checkRecipeKnownOnChar(writ, ch, pm, isAct) then
				knowingChars[#knowingChars + 1] = ch
			end
		end
		if #knowingChars > 0 then
			local bestCD
			for _, ch in ipairs(knowingChars) do
				local cInfo = ns.GetWritCooldownInfo(writ, { char = ch, now = opts.now, currentCharOnly = true })
				if cInfo and not cInfo.completed then
					bestCD = cInfo
					break
				end
				bestCD = bestCD or cInfo
			end
			if bestCD then
				if cdBucket and opts.now == nil then cdBucket[qid] = bestCD end
				return bestCD
			end
		end
	end
	local defaultChar = ns.activeChar or (ns.app and ns.app.char)
	local char = (readable(opts.char) and opts.char) or defaultChar
	local completed = isWritCompletedInternal(qid, char, defaultChar, resolveQuestFlagFn())
	local result
	if completed then
		result = { hasCooldown = false, isOneTime = true, isDaily = false, completed = true, available = false, onCooldown = true, remainingSeconds = 0, resetAt = nil, shortText = "Done", sortValue = 1 }
	else
		result = { hasCooldown = false, isOneTime = true, isDaily = false, completed = false, available = true, onCooldown = false, remainingSeconds = 0, resetAt = nil, shortText = "Open", sortValue = 0 }
	end
	if qid and cdBucket and opts.now == nil and opts.char == nil then
		cdBucket[qid] = result
	end
	return result
end


local function buildWritRowsImpl(opts)
	opts = (readable(opts) and type(opts) == "table") and opts or {}
	local db = ns.GetDB()
	local safeDB = (readable(db) and type(db) == "table") and db or nil
	local rawSearch = (readable(opts.search) and type(opts.search) == "string") and opts.search or ""
	local needle = rawSearch:lower():match("^%s*(.-)%s*$")
	local writMode = opts.writMode or "cheapest" -- "cheapest" | "craft" | "buy"
	local profFilter = opts.profFilter or "all"
	local unlockFilter = opts.unlockFilter or "all"
	local zoneFilter = opts.zoneFilter or (safeDB and readable(safeDB.writZoneFilter) and safeDB.writZoneFilter) or "all"
	local statusFilter = opts.statusFilter or (safeDB and readable(safeDB.writStatusFilter) and safeDB.writStatusFilter) or "all" -- "all" | "open" | "done"
	local ownedOnly
	if opts.ownedOnly ~= nil then
		ownedOnly = (opts.ownedOnly == true)
	else
		ownedOnly = (safeDB and readable(safeDB.writOwnedOnly) and safeDB.writOwnedOnly == true) or false
	end
	local writTurnInQueue = opts.writTurnInQueue or (safeDB and readable(safeDB.writTurnInQueue) and safeDB.writTurnInQueue) or nil
	local counts = opts.ownedCounts or {}
	local profMap = opts.profMap or ns.GetPlayerProfessions()
	local repState = opts.repState or ns.GetMerchantReputation()

	local inv = ns.Analytics and ns.Analytics.Inventory
	local invCtx = (inv and inv.PrepareBreakdownContext and inv.GetItemBreakdown) and inv.PrepareBreakdownContext() or nil
	local econChars = ns.GetEconomyCharacters and ns.GetEconomyCharacters() or nil

	local rows = {}
	local pricedCount, totalWrits, nearZeroCount = 0, 0, 0
	local ownedWritTypes, ownedWritQty, doneOnActiveCount, openOnActiveCount = 0, 0, 0, 0
	local bestWritRow = nil

	for _, writ in ipairs(ns.WRITS) do
		local writOwned = 0
		local writBreakdown = invCtx and inv.GetItemBreakdown(writ.itemID, nil, invCtx) or nil
		if writBreakdown and tonumber(writBreakdown.total) then
			writOwned = tonumber(writBreakdown.total) or 0
		elseif opts.writOwnedCounts and tonumber(opts.writOwnedCounts[writ.itemID]) then
			writOwned = tonumber(opts.writOwnedCounts[writ.itemID]) or 0
		elseif ns.app and type(ns.app.getBagCountByID) == "function" then
			writOwned = tonumber(ns.app.getBagCountByID(writ.itemID)) or 0
		elseif _G.C_Item and type(_G.C_Item.GetItemCount) == "function" then
			local okCnt, cnt = pcall(_G.C_Item.GetItemCount, writ.itemID, true)
			writOwned = (okCnt and readable(cnt) and tonumber(cnt)) or 0
		elseif type(_G.GetItemCount) == "function" then
			local okCnt, cnt = pcall(_G.GetItemCount, writ.itemID, true)
			writOwned = (okCnt and readable(cnt) and tonumber(cnt)) or 0
		end
		if writOwned > 0 then
			ownedWritTypes = ownedWritTypes + 1
			ownedWritQty = ownedWritQty + writOwned
		end

		local completionSummary = ns.GetWritCompletionSummary(writ, econChars)
		if completionSummary.doneOnActive then
			doneOnActiveCount = doneOnActiveCount + 1
		else
			openOnActiveCount = openOnActiveCount + 1
		end

		local cdInfo = ns.GetWritCooldownInfo(writ, opts)
		local isDone = completionSummary.doneOnActive
		local statusOk = (statusFilter == "all")
			or (statusFilter == "open" and not isDone)
			or (statusFilter == "done" and isDone)
		local ownedOk = (not ownedOnly) or (writOwned > 0)

		local unlock = ns.EvaluateUnlock(writ.prof, writ.skill, 0, 0, writ, profMap, repState)
		if statusOk and ownedOk
			and ns.MatchesGlobalFilters(writ.prof, unlock, profFilter, unlockFilter)
			and ns.MatchesWritZoneFilter(writ, zoneFilter) then
			local writFull = ns.ItemName(writ.itemID, writ.name)
			local writShort = writFull:gsub("^Craftsman's Writ:%s*", "")
			local reqName = ns.ItemName(writ.requiredItemID, writ.requiredItemName)
			local infoZone, zoneSrc, infoNpc, infoX, infoY = ns.GetWritZoneInfo(writ)
			local zoneLabel = ns.GetWritZoneLabel(writ)
			local npcName = (infoNpc and infoNpc ~= "") and infoNpc or nil
			local matchesSearch = (needle == "")
				or writFull:lower():find(needle, 1, true)
				or writShort:lower():find(needle, 1, true)
				or reqName:lower():find(needle, 1, true)
				or writ.prof:lower():find(needle, 1, true)
				or zoneLabel:lower():find(needle, 1, true)
				or (npcName and npcName:lower():find(needle, 1, true))
			if matchesSearch then
			totalWrits = totalWrits + 1

			local writPrice, writSource = ns.GetItemMarketPrice(writ.itemID)
			local buyUnit, buySource = ns.GetItemMarketPrice(writ.requiredItemID)
			local buyCost = buyUnit and (buyUnit * writ.qty) or nil

			local writReagents = ns.ResolveRecipeReagents(writ)
			local unitCraft, breakdown, craftSrc
			if ns.ComputeSmartCraftCost then
				unitCraft, breakdown, craftSrc = ns.ComputeSmartCraftCost(writReagents, writ.numMade, writ.requiredItemID, {
					parentProf = writ.prof,
					profMap = profMap,
					subCraftMode = opts.subCraftMode or "smart",
					subCraftOverrides = opts.subCraftOverrides,
				})
			else
				unitCraft, breakdown, craftSrc = ns.ComputeCraftCost(writReagents, writ.numMade, writ.requiredItemID)
			end
			local numMade = math.max(1, writ.numMade or 1)
			local batches = math.ceil((writ.qty or 1) / numMade)
			local batchCraft = nil
			if unitCraft ~= nil then
				if type(breakdown) == "table" and #breakdown > 0 then
					local bSum = 0
					local allLines = true
					for bi = 1, #breakdown do
						local lc = breakdown[bi] and finiteNumber(breakdown[bi].lineCost)
						if lc ~= nil then
							bSum = bSum + lc
						else
							allLines = false
							break
						end
					end
					if allLines then
						batchCraft = bSum
					end
				end
				if batchCraft == nil then
					batchCraft = unitCraft * numMade
				end
			end
			local craftCost = batchCraft and math.floor(batchCraft * batches + 0.5) or nil

			local chosenCost, chosenMode
			local override = opts.subCraftOverrides and opts.subCraftOverrides[writ.requiredItemID]
			if writMode == "buy" then
				chosenCost, chosenMode = buyCost, buyCost and "Buy" or "—"
			elseif writMode == "craft" then
				chosenCost, chosenMode = craftCost, craftCost and "Craft" or "—"
			elseif override == "craft" and craftCost ~= nil then
				chosenCost, chosenMode = craftCost, "Craft"
			elseif override == "buy" and buyCost ~= nil then
				chosenCost, chosenMode = buyCost, "Buy"
			else
				if craftCost and buyCost then
					if craftCost <= buyCost then
						chosenCost, chosenMode = craftCost, "Craft"
					else
						chosenCost, chosenMode = buyCost, "Buy"
					end
				elseif craftCost then
					chosenCost, chosenMode = craftCost, "Craft"
				elseif buyCost then
					chosenCost, chosenMode = buyCost, "Buy"
				else
					chosenCost, chosenMode = nil, "—"
				end
			end

			local grossTotal = (writPrice and chosenCost) and (writPrice + chosenCost) or nil
			local _, pouchItemID, pouchTier, pouchMaxCopper = ns.GetWritPouchInfo(writ)
			local pouchRefund = ns.GetWritPouchRefund(writ, opts)
			local totalPrice = grossTotal and (grossTotal - pouchRefund) or nil
			local pricePerRep = (totalPrice ~= nil and writ.rep > 0) and (totalPrice / writ.rep) or nil
			local grossPricePerRep = (grossTotal and writ.rep > 0) and (grossTotal / writ.rep) or nil
			local isNearZero = (totalPrice ~= nil and totalPrice <= 500)
			if pricePerRep ~= nil then
				pricedCount = pricedCount + 1
			end

			local coordText = (infoX and infoY and ((tonumber(infoX) or 0) > 0 or (tonumber(infoY) or 0) > 0))
				and string.format("%.1f, %.1f", tonumber(infoX) or 0, tonumber(infoY) or 0) or nil
			local shortInfoZone = (infoZone or "Unmapped"):gsub("^Stormwind City$", "Stormwind"):gsub("^Hillsbrad Foothills$", "Hillsbrad")
			local areaDisplay
			if zoneSrc == "hint" then
				areaDisplay = "|cff888888" .. shortInfoZone .. " (likely)|r"
			elseif zoneSrc == "learned" then
				areaDisplay = "|cff66ee88" .. shortInfoZone .. "|r"
			elseif zoneLabel == "Unmapped" then
				areaDisplay = "|cff777777Unmapped|r"
			else
				areaDisplay = "|cff88ddff" .. shortInfoZone .. "|r"
			end

			local profObj = ns.PROF_BY_KEY[writ.prof]
			local profLabel = (profObj and profObj.label or writ.prof) .. " " .. tostring(writ.skill)
			local writDailySold = ns.GetDailySold(writ.itemID)
			local reqDailySold = ns.GetDailySold(writ.requiredItemID)
			local reqListed = ns.GetNumListed(writ.requiredItemID)
			local craftAbility = ns.EvaluateCraftAbility(writ, profMap, repState)
			local demand = ns.EvaluateMarketDemand(reqListed, reqDailySold, true)
			local queuedCount = (writTurnInQueue and tonumber(writTurnInQueue[writ.itemID])) or 0

			local row = {
				writ = writ,
				questID = writ.questID,
				cdInfo = cdInfo,
				completed = isDone,
				completionSummary = completionSummary,
				onCooldown = isDone,
				cdAvailable = not isDone,
				cdRemaining = 0,
				cdText = isDone and "Done" or "Open",
				cdSort = isDone and 1 or 0,
				writOwned = writOwned,
				writOwnedBreakdown = writBreakdown,
				reqLevel = writ.reqLevel,
				pouchMaxCopper = pouchMaxCopper,
				writID = writ.itemID,
				writFullName = writFull,
				writName = writShort,
				writIcon = ns.ItemIcon(writ.itemID, 134939),
				writPrice = writPrice,
				writSource = writSource,
				writDailySold = writDailySold,
				reqItemID = writ.requiredItemID,
				reqItemName = reqName,
				reqItemIcon = ns.ItemIcon(writ.requiredItemID, QUESTION_ICON),
				reqQty = writ.qty,
				reqOwned = counts[reqName] or counts[writ.requiredItemName] or 0,
				reqDailySold = reqDailySold,
				reqListed = reqListed,
				dailySold = (reqDailySold ~= nil) and reqDailySold or writDailySold,
				prof = writ.prof,
				skill = writ.skill,
				profSkillLabel = profLabel,
				profSkillSort = (profObj and profObj.label or writ.prof) .. string.format("%03d", writ.skill),
				unlock = unlock,
				craftAbility = craftAbility,
				demand = demand,
				rep = writ.rep,
				zone = zoneLabel,
				zoneSource = zoneSrc,
				zoneHint = (zoneSrc == "hint") and infoZone or nil,
				npc = npcName,
				coordText = coordText,
				areaDisplay = areaDisplay,
				buyUnit = buyUnit,
				buyCost = buyCost,
				buySource = buySource,
				craftCost = craftCost,
				craftBreakdown = breakdown,
				craftSource = craftSrc,
				mode = chosenMode,
				grossTotal = grossTotal,
				pouchRefund = pouchRefund,
				pouchTier = pouchTier,
				pouchItemID = pouchItemID,
				totalPrice = totalPrice,
				pricePerRep = pricePerRep,
				grossPricePerRep = grossPricePerRep,
				nearZero = isNearZero,
				queuedCount = queuedCount,
			}

			if row.pricePerRep ~= nil and (not bestWritRow or row.pricePerRep < bestWritRow.pricePerRep) then
				bestWritRow = row
			end
			if isNearZero then
				nearZeroCount = nearZeroCount + 1
			end
			rows[#rows + 1] = row
			end
		end
	end

	rows.nearZeroCount = nearZeroCount
	rows.ownedWritTypes = ownedWritTypes
	rows.ownedWritQty = ownedWritQty
	rows.doneOnActiveCount = doneOnActiveCount
	rows.openOnActiveCount = openOnActiveCount
	return rows, bestWritRow, pricedCount, totalWrits, nearZeroCount
end

function ns.BuildWritRows(opts)
	local safeOpts = (readable(opts) and type(opts) == "table") and opts or {}
	local parentDepth = evalDepth
	local evalTok = nil
	local ok, r1, r2, r3, r4, r5 = pcall(function()
		ns.BeginEval()
		evalTok = ns.PushEvalOpts(safeOpts)
		return buildWritRowsImpl(safeOpts)
	end)
	ns.PopEvalOpts(evalTok)
	while evalDepth > parentDepth do
		ns.EndEval()
	end
	if not ok then error(r1, 0) end
	return r1, r2, r3, r4, r5
end

---------------------------------------------------------------------------------------------------
-- 3. All Recipes & Gathering Profitability Explorer Row Builder

-- The third argument reuses the legacy builder's already evaluated filter inputs.
local buildRecipeRowImpl
do
	local EMPTY_RO = {}
	buildRecipeRowImpl = function(recipe, opts, evaluated)
		opts = opts or EMPTY_RO
		evaluated = evaluated or EMPTY_RO
		local profMap = evaluated.profMap or opts.profMap or ns.GetPlayerProfessions()
		local repState = evaluated.repState or opts.repState or ns.GetMerchantReputation()
		local counts = opts.ownedCounts or EMPTY_RO
	local applyAHCut = opts.applyAHCut ~= false
	local unlock = evaluated.unlock or ns.EvaluateUnlock(recipe.prof, recipe.skill, recipe.rep, recipe.favorCost, recipe, profMap, repState)
	local sellable, bindReason = evaluated.sellable, evaluated.bindReason
	if sellable == nil then sellable, bindReason = ns.IsItemSellable(recipe.outputItemID, recipe.sellable, recipe.isEnchant) end
	local bisInfo = evaluated.bisInfo or ns.EvaluateBestInClass(recipe)
	local craftAbility = evaluated.craftAbility or ns.EvaluateCraftAbility(recipe, profMap, repState)
	local listed, dailySold = evaluated.listed, evaluated.dailySold
	if not evaluated.demand and sellable and recipe.outputItemID then
		listed = ns.GetNumListed(recipe.outputItemID)
		dailySold = ns.GetDailySold(recipe.outputItemID)
		if issecretvalue and issecretvalue(listed) then listed = nil end
		if issecretvalue and issecretvalue(dailySold) then dailySold = nil end
	end
	local demand = evaluated.demand or ns.EvaluateMarketDemand(listed, dailySold, sellable)
	local displayName = evaluated.displayName or ns.GetRecipeDisplayName(recipe)
	local reagents = ns.ResolveRecipeReagents(recipe)
	local numMade = (recipe.numMade and recipe.numMade > 0) and recipe.numMade or 1
	local craftCost, breakdown, craftSrc
	if ns.ComputeSmartCraftCost then
		craftCost, breakdown, craftSrc = ns.ComputeSmartCraftCost(reagents, numMade, recipe.outputItemID, {
			parentProf = recipe.prof,
			profMap = profMap,
			subCraftMode = opts.subCraftMode or "smart",
			subCraftOverrides = opts.subCraftOverrides,
		})
	else
		craftCost, breakdown, craftSrc = ns.ComputeCraftCost(reagents, numMade, recipe.outputItemID)
	end

	local val = ns.ResolveOutputSaleValuation(
		recipe.outputItemID,
		listed,
		sellable,
		craftCost,
		applyAHCut,
		opts.outlierPrices
	)
	local unitAH, ahSource = val.unitAH, val.ahSource
	local ahValue, profit, marginPct = val.ahValue, val.profit, val.marginPct
	local profObj = ns.PROF_BY_KEY[recipe.prof]
	local iconID = recipe.outputItemID or recipe.recipeItemID
	local row = {
		idx = recipe.idx,
		recipe = recipe,
		isGather = false,
		itemID = recipe.outputItemID,
		recipeItemID = recipe.recipeItemID,
		name = displayName,
		icon = ns.ItemIcon(iconID, 134939),
		prof = recipe.prof,
		profLabel = profObj and profObj.label or recipe.prof,
		skill = recipe.skill,
		rep = recipe.rep,
		favorCost = recipe.favorCost,
		source = recipe.source,
		numMade = numMade,
		unlock = unlock,
		unlockSort = unlock.sortScore,
		craftAbility = craftAbility,
		canCraftSort = craftAbility.sortScore,
		bisInfo = bisInfo,
		bisSort = bisInfo.sortScore,
		demand = demand,
		demandSort = demand.demandScore,
		listedSort = demand.listedSort,
		sellable = sellable,
		sellableSort = sellable and 1 or 0,
		bindReason = bindReason,
		craftCost = craftCost,
		craftBreakdown = breakdown,
		craftSource = craftSrc,
		unitAH = unitAH,
		ahValue = ahValue,
		ahSource = ahSource,
		isUnlisted = val.isUnlisted,
		isCustomPrice = val.isCustomPrice,
		usedVendorFloor = val.usedVendorFloor,
		lastKnownPrice = val.lastKnownPrice,
		lastKnownSource = val.lastKnownSource,
		vendorSell = val.vendorSell,
		profit = profit,
		marginPct = marginPct,
		listed = listed,
		dailySold = dailySold,
		ownedCount = (recipe.outputItemID and counts[ns.ItemName(recipe.outputItemID)]) or counts[displayName] or 0,
	}
	return row
	end
end

function ns.BuildRecipeRow(recipe, opts, evaluated)
	local safeOpts = (readable(opts) and type(opts) == "table") and opts or nil
	local safeEval = (readable(evaluated) and type(evaluated) == "table") and evaluated or nil
	local ec = ns._evalCache
	if evalDepth > 0 and ec and ec.epoch == ns.priceCacheEpoch then
		local needsOptPush = safeOpts ~= nil
			and evalOptStack[#evalOptStack] ~= safeOpts
			and (safeOpts.craftableAllChars ~= nil or safeOpts.knownRecipesOnly ~= nil or safeOpts.unlockFilter ~= nil)
		if not needsOptPush then
			return buildRecipeRowImpl(recipe, safeOpts, safeEval)
		end
		local evalTok = ns.PushEvalOpts(safeOpts)
		local ok, row = pcall(buildRecipeRowImpl, recipe, safeOpts, safeEval)
		ns.PopEvalOpts(evalTok)
		if not ok then error(row, 0) end
		return row
	end
	safeOpts = safeOpts or {}
	local parentDepth = evalDepth
	local evalTok = nil
	local ok, row = pcall(function()
		local pb = (readable(safeOpts.priceBank) and type(safeOpts.priceBank) == "table") and safeOpts.priceBank or nil
		ns.BeginEval(pb)
		evalTok = ns.PushEvalOpts(safeOpts)
		return buildRecipeRowImpl(recipe, safeOpts, safeEval)
	end)
	ns.PopEvalOpts(evalTok)
	while evalDepth > parentDepth do
		ns.EndEval()
	end
	if not ok then error(row, 0) end
	return row
end

---------------------------------------------------------------------------------------------------
-- 4. Reputation Progression Cost Calculator & Rank Unlocks Explorer

function ns.GetRacialRepMultiplier(humanDiplomacy)
	local forgedMeta = ns.FORGED_RECEIPT
	local multipliers = forgedMeta and forgedMeta.racialMultipliers
	if humanDiplomacy == true then
		return (multipliers and tonumber(multipliers.Human)) or 1.1
	end
	if humanDiplomacy == nil and type(_G.UnitRace) == "function" then
		local ok, _, raceFile = pcall(_G.UnitRace, "player")
		if ok and readable(raceFile) then
			local mult = multipliers and tonumber(multipliers[raceFile])
			if mult then return mult end
			if raceFile == "Human" then return 1.1 end
		end
	end
	return 1.0
end

function ns.EvalEfficiency(netCost, rep)
	if not finiteNumber(netCost, true) or not finiteNumber(rep) or rep <= 0 then return nil end

	local cpr = netCost / rep
	local tier, label, hex
	if netCost <= 0 then
		tier, label, hex = "free", "Profit / Free", "30d158"
	elseif cpr <= 50 then
		tier, label, hex = "great", "Great", "30d158"
	elseif cpr <= 150 then
		tier, label, hex = "good", "Good", "66ee66"
	elseif cpr <= 400 then
		tier, label, hex = "fair", "Fair", "ffd60a"
	else
		tier, label, hex = "costly", "Costly", "ff9230"
	end
	return {
		costPerRep = cpr,
		repPerGold = (netCost > 0) and (rep * 10000 / netCost) or nil,
		isProfit = netCost < 0,
		isFree = netCost <= 0,
		tier = tier,
		label = label,
		coloredLabel = "|cff" .. hex .. label .. "|r",
	}
end

local function getForgedFavorCrate(opts)
	local crateRows, bestCrate = ns.BuildCrateRows({
		subCraftMode = opts.subCraftMode,
		subCraftOverrides = opts.subCraftOverrides,
		crateMode = opts.crateMode or "cheapest",
		profFilter = opts.profFilter or "all",
		unlockFilter = opts.unlockFilter or "all",
		ownedCounts = opts.ownedCounts,
		profMap = opts.profMap,
		repState = opts.repState,
		bestOnly = false,
	})

	local key = opts.favorCrateKey ~= nil and tostring(opts.favorCrateKey) or nil
	local crateID = tonumber(opts.favorCrateID)
	local fc = bestCrate
	if key or crateID then
		local matched
		for _, cr in ipairs(crateRows) do
			if (key and (key == tostring(cr.crateID) .. ":" .. tostring(cr.reagentID)
					or key == tostring(cr.crateID) or key == cr.crateName or key == cr.crateFullName))
				or (crateID and tonumber(cr.crateID) == crateID) then
				if not matched or (cr.pricePerToken ~= nil
					and (matched.pricePerToken == nil or cr.pricePerToken < matched.pricePerToken)) then
					matched = cr
				end
			end
		end
		fc = matched or bestCrate
	end
	if not fc or not fc.tokens or fc.tokens <= 0 then return nil end

	local reward = fc.reward or 0
	local costPerFavor = fc.pricePerToken or (fc.totalPrice and fc.totalPrice / fc.tokens)
	local grossCostPerFavor = fc.grossTotal and fc.grossTotal / fc.tokens
	local cashbackPerFavor = reward / fc.tokens
	return {
		crateID = fc.crateID,
		itemID = fc.crateID,
		key = tostring(fc.crateID) .. ":" .. tostring(fc.reagentID),
		name = fc.crateName,
		crateName = fc.crateName,
		crateFullName = fc.crateFullName,
		tier = fc.crate and fc.crate.tier,
		quality = fc.crateQuality,
		icon = fc.crateIcon,
		tokens = fc.tokens,
		cratePrice = fc.cratePrice,
		emptyPriceSource = fc.crateSource,
		reagentTotal = fc.reagentTotal,
		grossTotal = fc.grossTotal,
		reward = reward,
		totalPrice = fc.totalPrice,
		costPerFavor = costPerFavor,
		pricePerToken = costPerFavor,
		favorGrossCostPerFavor = grossCostPerFavor,
		favorCashbackPerFavor = cashbackPerFavor,
		mode = fc.mode,
		prof = fc.prof,
		profLabel = fc.profLabel,
		reagentID = fc.reagentID,
		reagentName = fc.reagentName,
		reagentQty = fc.reagentQty,
		reagentEach = fc.reagentEach,
		reagentSource = fc.reagentSource,
		craftOpt = fc.craftOpt,
		breakdown = fc.craftOpt and fc.craftOpt.breakdown or nil,
		matDetails = {{
			itemID = fc.reagentID,
			name = fc.reagentName,
			qty = fc.reagentQty,
			unitPrice = fc.reagentEach,
			totalPrice = fc.reagentTotal,
			source = fc.reagentSource,
			mode = fc.mode,
			prof = fc.prof,
			craftOpt = fc.craftOpt,
		}},
	}
end

local function forgedCostLess(a, b, field)
	local aCost, bCost = a[field], b[field]
	if aCost == bCost then return a.crateID < b.crateID end
	return aCost ~= nil and (bCost == nil or aCost < bCost)
end

local function buildForgedDeliveryRowsImpl(opts)
	opts = opts or {}
	local forgedMode = opts.forgedMode == "banked" and "banked" or "self_funded"
	local isBanked = forgedMode == "banked"
	local forgedTurnInQueue = opts.forgedTurnInQueue

	local forgedMeta = ns.FORGED_RECEIPT or {}
	local favorRequired = tonumber(forgedMeta.favorCost) or 15
	local baseRep = tonumber(forgedMeta.baseRep) or 50
	local forgedRefund = tonumber(forgedMeta.refundCopper) or 100
	local repMult = ns.GetRacialRepMultiplier(opts.humanDiplomacy)
	local effectiveRep = math.floor(baseRep * repMult + 0.5)
	local questID = tonumber(forgedMeta.questID) or 93862
	local receiptItemID = tonumber(forgedMeta.receiptItemID) or 262902
	local containerItemID = tonumber(forgedMeta.containerItemID) or 262917

	local bestFavorCrate = getForgedFavorCrate(opts)
	local favorCostPerFavor = bestFavorCrate and bestFavorCrate.costPerFavor
	local favorGrossCostPerFavor = bestFavorCrate and bestFavorCrate.favorGrossCostPerFavor
	local favorCashbackPerFavor = bestFavorCrate and bestFavorCrate.favorCashbackPerFavor
	local sfFavorCost = favorCostPerFavor and favorRequired * favorCostPerFavor
	local favorCost = isBanked and 0 or sfFavorCost
	local favorGrossCost = isBanked and 0 or (favorGrossCostPerFavor and favorRequired * favorGrossCostPerFavor)
	local favorCashback = isBanked and 0 or (favorCashbackPerFavor and favorRequired * favorCashbackPerFavor)
	local totalRefund = isBanked and forgedRefund or (forgedRefund + (favorCashback or 0))
	local queuedByID = {}
	if type(forgedTurnInQueue) == "table" then
		for k, v in pairs(forgedTurnInQueue) do
			if type(v) == "table" then
				local id = tonumber(v.crateID or k)
				local qty = tonumber(v.count or v.qty) or 0
				if id and qty > 0 then queuedByID[id] = (queuedByID[id] or 0) + qty end
			else
				local id = tonumber(k)
				local qty = tonumber(v) or 0
				if id and qty > 0 then queuedByID[id] = (queuedByID[id] or 0) + qty end
			end
		end
	end

	local allRows = {}
	for _, crate in ipairs(ns.CRATES) do
		local crateID = crate.itemID
		local crateDisplay = ns.ItemName(crateID, crate.name)
		local crateShort = crateDisplay:gsub("^Waylaid Crate:%s*", "")
		local emptyPrice, emptyPriceSource, emptyStock = ns.GetItemMarketPrice(crateID)
		local numListed = ns.GetNumListed(crateID)
		local liveEmptySource = type(emptyPriceSource) == "string" and emptyPriceSource:find("Live AH", 1, true) ~= nil
		local emptyAhQty = numListed or emptyStock
		if emptyStock ~= nil and (liveEmptySource
			or (type(emptyPriceSource) == "string" and emptyPriceSource:find("Saved AH", 1, true))) then
			emptyAhQty = emptyStock
		end

		local forgedCrateNet = emptyPrice and (emptyPrice - forgedRefund)
		local selfFundedNetCost = (forgedCrateNet ~= nil and sfFavorCost ~= nil) and (forgedCrateNet + sfFavorCost) or nil
		local netCost = isBanked and forgedCrateNet or selfFundedNetCost
		local selfFundedCostPerRep = (selfFundedNetCost ~= nil and effectiveRep > 0) and (selfFundedNetCost / effectiveRep) or nil
		local bankedCostPerRep = (forgedCrateNet ~= nil and effectiveRep > 0) and (forgedCrateNet / effectiveRep) or nil
		local costPerRep = isBanked and bankedCostPerRep or selfFundedCostPerRep

		allRows[#allRows + 1] = {
			forged = true,
			rowKey = "forged:" .. tostring(crateID),
			itemID = crateID,
			crateID = crateID,
			name = crateDisplay,
			shortName = crateShort,
			crateName = crateShort,
			crateFullName = crateDisplay,
			icon = ns.ItemIcon(crateID, CRATE_ICON),
			tier = crate.tier,
			quality = crate.quality,
			emptyPrice = emptyPrice,
			emptyAhQty = emptyAhQty,
			emptyPriceSource = emptyPriceSource,
			isLiveEmpty = emptyPrice ~= nil and liveEmptySource,
			favorRequired = favorRequired,
			bestFavorCrate = bestFavorCrate,
			favorCrateName = bestFavorCrate and bestFavorCrate.name or nil,
			favorCostPerFavor = favorCostPerFavor,
			favorCost = favorCost,
			favorGrossCost = favorGrossCost,
			favorCashback = favorCashback,
			forgedRefund = forgedRefund,
			totalRefund = totalRefund,
			forgedCrateNet = forgedCrateNet,
			netCost = netCost,
			selfFundedNetCost = selfFundedNetCost,
			bankedNetCost = forgedCrateNet,
			baseRep = baseRep,
			repMult = repMult,
			rep = effectiveRep,
			costPerRep = costPerRep,
			selfFundedCostPerRep = selfFundedCostPerRep,
			bankedCostPerRep = bankedCostPerRep,
			forgedMode = forgedMode,
			available = netCost ~= nil,
			source = isBanked and "Banked Favor" or "Self-Funded",
			canBuy = emptyPrice ~= nil,
			efficiency = ns.EvalEfficiency(netCost, effectiveRep),
			ahListed = emptyAhQty,
			dailySold = ns.GetDailySold(crateID),
			questID = questID,
			receiptItemID = receiptItemID,
			containerItemID = containerItemID,
			queuedCount = queuedByID[crateID] or 0,
		}
	end

	local rows = {}
	local bestSelfFunded, bestBanked
	local selfFundedAvailableCount, bankedAvailableCount = 0, 0
	local rawSearch = (readable(opts.search) and type(opts.search) == "string") and opts.search or ""
	local needle = rawSearch:lower():match("^%s*(.-)%s*$") or ""
	local tierFilter = opts.tierFilter or "all"
	local qualityFilter = opts.qualityFilter or "all"
	local quality = tonumber(qualityFilter)
	for _, row in ipairs(allRows) do
		if row.selfFundedCostPerRep ~= nil
			and (not bestSelfFunded or forgedCostLess(row, bestSelfFunded, "selfFundedCostPerRep")) then
			bestSelfFunded = row
		end
		if row.bankedCostPerRep ~= nil and (not bestBanked or forgedCostLess(row, bestBanked, "bankedCostPerRep")) then
			bestBanked = row
		end

		if (tierFilter == "all" or row.tier == tierFilter)
			and (qualityFilter == "all" or row.quality == quality)
			and (not opts.availableOnly or row.available)
			and (needle == ""
				or (type(row.crateFullName) == "string" and row.crateFullName:lower():find(needle, 1, true))
				or (type(row.crateName) == "string" and row.crateName:lower():find(needle, 1, true))
				or (type(row.tier) == "string" and row.tier:lower():find(needle, 1, true))) then
			rows[#rows + 1] = row
			if row.selfFundedNetCost ~= nil then selfFundedAvailableCount = selfFundedAvailableCount + 1 end
			if row.bankedNetCost ~= nil then bankedAvailableCount = bankedAvailableCount + 1 end
		end
	end
	table.sort(rows, function(a, b)
		if a.available ~= b.available then return a.available end
		return forgedCostLess(a, b, "costPerRep")
	end)

	return {
		rows = rows,
		bestSelfFunded = bestSelfFunded,
		bestBanked = bestBanked,
		bestFavorCrate = bestFavorCrate,
		repMult = repMult,
		baseRep = baseRep,
		effectiveRep = effectiveRep,
		forgedMode = forgedMode,
		favorRequired = favorRequired,
		forgedRefund = forgedRefund,
		favorCost = favorCost,
		favorGrossCost = favorGrossCost,
		favorCashback = favorCashback,
		favorCostPerFavor = favorCostPerFavor,
		meta = {
			totalCrates = #rows,
			allCrates = #allRows,
			availableCount = isBanked and bankedAvailableCount or selfFundedAvailableCount,
			selfFundedAvailableCount = selfFundedAvailableCount,
			bankedAvailableCount = bankedAvailableCount,
		},
	}
end

function ns.BuildForgedDeliveryRows(opts)
	opts = (readable(opts) and type(opts) == "table") and opts or {}
	local priceSource = readable(opts.priceSource) and opts.priceSource or nil
	local db = priceSource ~= nil and ns.GetDB() or nil
	local previousSource = db and db.priceSource
	local sourceChanged = db and priceSource ~= previousSource
	local parentDepth, parentCache = evalDepth, ns._evalCache
	local evalTok = nil

	local ok, result = pcall(function()
		local priceBank = opts and opts.priceBank
		if sourceChanged then
			db.priceSource = priceSource
			ns._evalCache = nil
			if priceBank and parentCache then
				-- A supplied bank can share tables with the parent evaluation.
				local isolatedBank = {}
				for field, value in pairs(priceBank) do
					if value ~= parentCache[field] then isolatedBank[field] = value end
				end
				priceBank = isolatedBank
			end
		end
		ns.BeginEval(priceBank)
		evalTok = ns.PushEvalOpts(opts)
		return buildForgedDeliveryRowsImpl(opts)
	end)

	ns.PopEvalOpts(evalTok)
	-- BuildCrateRows can fail before closing its own evaluation.
	while evalDepth > parentDepth do ns.EndEval() end
	if sourceChanged then
		db.priceSource = previousSource
		ns._evalCache = parentCache
	end
	if not ok then error(result, 0) end
	return result
end


local function buildReputationOverviewImpl(opts)
	local repState = opts.repState or ns.GetMerchantReputation()
	local profMap = opts.profMap or ns.GetPlayerProfessions()
	local profFilter = opts.profFilter or "all"
	local unlockFilter = opts.unlockFilter or "all"
	local rankFilter = finiteNumber(opts.rankFilter) or 0 -- 0=All, 4=Neutral, 5=Friendly, 6=Honored, 7=Revered, 8=Exalted
	local rawSearch = (readable(opts.search) and type(opts.search) == "string") and opts.search or ""
	local needle = rawSearch:lower():match("^%s*(.-)%s*$")
	local simStartRep = finiteNumber(opts.simStartRep, true) -- nil = live standing, or integer total rep from Neutral 0
	local includeShippingLabel = opts.includeShippingLabel and true or false

	local currentTotalRep = (simStartRep ~= nil) and simStartRep or repState.totalFromNeutral
	local shippingBonus = includeShippingLabel and 2000 or 0

	-- Best writ (for rep cost, including tiered Coin Pouch refund & optional zone filter) and best crate (for Favor token gold cost)
	local _, bestWrit, _, _, nearZeroWrits = ns.BuildWritRows({
		writMode = "cheapest",
		statusFilter = "all",
		ownedOnly = false,
		includeWritPouch = opts.includeWritPouch,
		writPouchCopper = opts.writPouchCopper,
		zoneFilter = opts.zoneFilter,
		subCraftMode = opts.subCraftMode,
		subCraftOverrides = opts.subCraftOverrides,
		profMap = profMap,
		repState = repState,
	})
	if not bestWrit and opts.zoneFilter and opts.zoneFilter ~= "all" then
		_, bestWrit = ns.BuildWritRows({
			writMode = "cheapest",
			statusFilter = "all",
			ownedOnly = false,
			includeWritPouch = opts.includeWritPouch,
			writPouchCopper = opts.writPouchCopper,
			zoneFilter = "all",
			subCraftMode = opts.subCraftMode,
			subCraftOverrides = opts.subCraftOverrides,
			profMap = profMap,
			repState = repState,
		})
	end
	local _, bestCrate = ns.BuildCrateRows({
		bestOnly = true,
		crateMode = opts.crateMode,
		subCraftMode = opts.subCraftMode,
		subCraftOverrides = opts.subCraftOverrides,
		profMap = profMap,
		repState = repState,
	})

	local bestPricePerRep = bestWrit and bestWrit.pricePerRep or nil
	local bestGrossPricePerRep = bestWrit and bestWrit.grossPricePerRep or bestPricePerRep
	local bestWritRep = bestWrit and bestWrit.rep or 125
	local bestWritPouch = bestWrit and bestWrit.pouchRefund or ns.GetWritPouchRefund({ rep = bestWritRep }, opts)
	local bestPricePerFavor = bestCrate and bestCrate.pricePerToken or nil

	-- Count camp recipes per standing rank
	local recipeCountsByRank = { [4] = #(ns.CAMP_RECIPES_BY_REP[0] or {}), [5] = #(ns.CAMP_RECIPES_BY_REP[5] or {}), [6] = #(ns.CAMP_RECIPES_BY_REP[6] or {}), [7] = 0, [8] = 0 }

	local tierSummaries = {
		[4] = string.format("%d Base Camp Recipes (30–45F) + +2,000 Rep Shipping Label", recipeCountsByRank[4]),
		[5] = string.format("%d Mid-Tier Camp Recipes (60–120F, Reagent Bags, Greater Elixirs)", recipeCountsByRank[5]),
		[6] = string.format("%d High-Tier Camp Recipes (90–360F) + Advertising Signpost Toy (1,200F)", recipeCountsByRank[6]),
		[7] = "Packmule Treat Companion Pet (1,500 Favor)",
		[8] = "Reins of the Pack Kodo Epic Mount (6,000F) + Faction Tabard (200F)",
	}

	local milestones = {}
	for _, tier in ipairs(ns.REP_TIERS) do
		local rawNeeded = math.max(0, tier.totalRep - currentTotalRep)
		local netRepNeeded = math.max(0, rawNeeded - (rawNeeded > 0 and shippingBonus or 0))
		local writsBest = (netRepNeeded > 0) and math.ceil(netRepNeeded / bestWritRep) or 0
		local writs75 = (netRepNeeded > 0) and math.ceil(netRepNeeded / 75) or 0
		local writs125 = (netRepNeeded > 0) and math.ceil(netRepNeeded / 125) or 0
		local writs200 = (netRepNeeded > 0) and math.ceil(netRepNeeded / 200) or 0
		local estGoldCost, estGrossCost, estPouchRefund = nil, nil, 0
		if netRepNeeded == 0 then
			estGoldCost, estGrossCost, estPouchRefund = 0, 0, 0
		elseif bestPricePerRep ~= nil then
			estGoldCost = math.floor(netRepNeeded * bestPricePerRep + 0.5)
			estGrossCost = bestGrossPricePerRep and math.floor(netRepNeeded * bestGrossPricePerRep + 0.5) or estGoldCost
			estPouchRefund = writsBest * (bestWritPouch or 0)
		end
		milestones[#milestones + 1] = {
			standing = tier.standing,
			rankName = tier.name,
			totalRep = tier.totalRep,
			reached = currentTotalRep >= tier.totalRep,
			rawRepNeeded = rawNeeded,
			repNeeded = netRepNeeded,
			writsBest = writsBest,
			writs75 = writs75,
			writs125 = writs125,
			writs200 = writs200,
			estGoldCost = estGoldCost,
			estGrossCost = estGrossCost,
			estPouchRefund = estPouchRefund,
			unlockSummary = tierSummaries[tier.standing] or "",
		}
	end

	-- Build filterable Unlocks list (Special Cosmetics/Mounts + Camp Recipes + Tradeable Favor Recipe Scrolls across all professions)
	local unlocks = {}
	local rankCounts = { [0] = 0, [4] = 0, [5] = 0, [6] = 0, [7] = 0, [8] = 0 }
	local db = ns.GetDB and ns.GetDB()
	local repEconKey = (ns.ResolveEconKey or resolveEconKeyCore)()
	local repAhCut = (type(ns.GetDynamicAHCut) == "function" and ns.GetDynamicAHCut(repEconKey)) or 0.05
	if not finiteNumber(repAhCut) or repAhCut < 0 or repAhCut >= 1 then repAhCut = 0.05 end
	local ahMult = (db and db.applyAHCut == false) and 1 or (1 - repAhCut)

	if profFilter == "all" then
		for _, sp in ipairs(ns.SPECIAL_REP_UNLOCKS) do
			if not sp.faction or sp.faction == repState.playerFaction then
				local unlockedNow = repState.standing >= sp.rep
				local ufPass = (unlockFilter == "all" or unlockFilter == "applies" or unlockFilter == "mine_profs")
					or (unlockFilter == "unlocked" and unlockedNow)
					or (unlockFilter == "locked" and not unlockedNow)
				if ufPass then
					local disp = ns.ItemName(sp.itemID, sp.name)
					if needle == ""
						or (type(disp) == "string" and disp:lower():find(needle, 1, true))
						or (type(sp.category) == "string" and sp.category:lower():find(needle, 1, true))
						or (type(sp.note) == "string" and sp.note:lower():find(needle, 1, true)) then
						rankCounts[0] = (rankCounts[0] or 0) + 1
						rankCounts[sp.rep] = (rankCounts[sp.rep] or 0) + 1
						if rankFilter == 0 or sp.rep == rankFilter then
							local favorGold = (sp.favorCost > 0 and bestPricePerFavor) and math.floor(sp.favorCost * bestPricePerFavor + 0.5) or (sp.favorCost == 0 and 0 or nil)
							local spSellable = ns.IsItemSellable(sp.itemID, false, false)
							local spAH = spSellable and ns.GetItemMarketPrice(sp.itemID) or nil
							local spProfit = (spSellable and spAH and favorGold ~= nil) and (math.floor(spAH * ahMult + 0.5) - favorGold) or nil
							unlocks[#unlocks + 1] = {
								isSpecial = true,
								isRecipeItem = false,
								itemID = sp.itemID,
								name = disp,
								icon = ns.ItemIcon(sp.itemID, CRATE_ICON),
								category = sp.category,
								prof = "all",
								rep = sp.rep,
								repName = ns.STANDING_NAMES[sp.rep] or "Neutral",
								repSort = sp.rep * 1000,
								skill = nil,
								sellable = spSellable,
								sellableSort = spSellable and 1 or 0,
								favorCost = sp.favorCost,
								favorGoldCost = favorGold,
								ahValue = spAH,
								craftProfit = spProfit,
								dailySold = spSellable and ns.GetDailySold(sp.itemID) or nil,
								note = sp.note,
								unlockedNow = unlockedNow,
								statusText = unlockedNow and "|cff33ff33Unlocked|r" or ("|cffff6666Need " .. (ns.STANDING_NAMES[sp.rep] or "") .. "|r"),
								statusSort = unlockedNow and 1 or 2,
							}
						end
					end
				end
			end
		end
	end

	for _, recipe in ipairs(ns.RECIPES) do
		if recipe.source == "camp" then
			local effRep = (recipe.rep == 0) and 4 or recipe.rep
			local unlock = ns.EvaluateUnlock(recipe.prof, recipe.skill, recipe.rep, recipe.favorCost, recipe, profMap, repState)
			local favorGold = (recipe.favorCost > 0 and bestPricePerFavor) and math.floor(recipe.favorCost * bestPricePerFavor + 0.5) or nil
			local pObj = ns.PROF_BY_KEY[recipe.prof]

			-- 1. Crafted output / recipe unlock row
			if ns.MatchesGlobalFilters(recipe.prof, unlock, profFilter, unlockFilter) then
				local disp = recipe.outputItemID and ns.ItemName(recipe.outputItemID, recipe.name) or recipe.name
				if needle == ""
					or (type(disp) == "string" and disp:lower():find(needle, 1, true))
					or (type(recipe.recipeName) == "string" and recipe.recipeName:lower():find(needle, 1, true))
					or (type(recipe.prof) == "string" and recipe.prof:lower():find(needle, 1, true)) then
					rankCounts[0] = (rankCounts[0] or 0) + 1
					rankCounts[effRep] = (rankCounts[effRep] or 0) + 1
					if rankFilter == 0 or effRep == rankFilter then
						local sellable = ns.IsItemSellable(recipe.outputItemID, recipe.sellable, recipe.isEnchant)
						local uAH = (sellable and recipe.outputItemID) and ns.GetItemMarketPrice(recipe.outputItemID) or nil
						local craftProfit = nil
						local dailySold = nil
						if sellable and recipe.outputItemID then
							local reagents = ns.ResolveRecipeReagents(recipe)
							local cCost
							if ns.ComputeSmartCraftCost then
								cCost = ns.ComputeSmartCraftCost(reagents, recipe.numMade or 1, recipe.outputItemID, {
									parentProf = recipe.prof,
									profMap = profMap,
									subCraftMode = opts.subCraftMode or "smart",
									subCraftOverrides = opts.subCraftOverrides,
								})
							else
								cCost = ns.ComputeCraftCost(reagents, recipe.numMade or 1, recipe.outputItemID)
							end
							if cCost and uAH then
								craftProfit = math.floor(uAH * ahMult + 0.5) - cCost
							end
							dailySold = ns.GetDailySold(recipe.outputItemID)
						elseif recipe.outputItemID then
							dailySold = ns.GetDailySold(recipe.outputItemID)
						end
						local statusText, statusSort
						if unlock.known then
							statusText, statusSort = "|cff33ff33Learned|r", 0
						elseif unlock.meetsRep and (not unlock.anyProfLearned or unlock.meetsSkill) then
							statusText, statusSort = "|cff66ee66Available Now|r", 1
						elseif not unlock.meetsRep then
							statusText, statusSort = "|cffff6666Need " .. (ns.STANDING_NAMES[effRep] or "") .. "|r", 3
						else
							statusText, statusSort = "|cffffaa44Need Skill " .. tostring(recipe.skill) .. "|r", 2
						end
						unlocks[#unlocks + 1] = {
							isSpecial = false,
							isRecipeItem = false,
							recipe = recipe,
							bisInfo = ns.EvaluateBestInClass(recipe),
							craftAbility = ns.EvaluateCraftAbility(recipe, profMap, repState),
							itemID = recipe.outputItemID or recipe.recipeItemID,
							recipeItemID = recipe.recipeItemID,
							name = disp,
							icon = ns.ItemIcon(recipe.outputItemID or recipe.recipeItemID, 134939),
							category = pObj and pObj.full or recipe.prof,
							prof = recipe.prof,
							rep = effRep,
							repName = ns.STANDING_NAMES[effRep] or "Neutral",
							repSort = effRep * 1000 + (recipe.skill or 0),
							skill = recipe.skill,
							sellable = sellable,
							sellableSort = sellable and 1 or 0,
							favorCost = recipe.favorCost,
							favorGoldCost = favorGold,
							ahValue = uAH,
							craftProfit = craftProfit,
							dailySold = dailySold,
							unlock = unlock,
							unlockedNow = unlock.unlockedNow,
							statusText = statusText,
							statusSort = statusSort,
						}
					end
				end
			end

			-- 2. Tradeable Merchant's Favor Recipe Scroll row (evaluated dynamically across all professions)
			local recipeSellable = (recipe.recipeItemID ~= nil) and ns.IsItemSellable(recipe.recipeItemID, nil, false) or false
			if recipeSellable then
				local hasMineProf = (not unlock.anyProfLearned) or (unlock.hasProf == true)
				local profMatch = (profFilter == "all")
					or (profFilter == "mine_profs" and hasMineProf)
					or (profFilter == recipe.prof)
				local ufPass = (unlockFilter == "all" or unlockFilter == "applies")
					or (unlockFilter == "mine_profs" and hasMineProf)
					or (unlockFilter == "unlocked" and unlock.meetsRep)
					or (unlockFilter == "locked" and not unlock.meetsRep)
					or (unlockFilter == "known" and unlock.known)
				if profMatch and ufPass then
					local rDisp = ns.ItemName(recipe.recipeItemID, recipe.recipeName or recipe.name)
					if needle == ""
						or (type(rDisp) == "string" and rDisp:lower():find(needle, 1, true))
						or (type(recipe.name) == "string" and recipe.name:lower():find(needle, 1, true))
						or (type(recipe.prof) == "string" and recipe.prof:lower():find(needle, 1, true))
						or ("recipe"):find(needle, 1, true) then
						rankCounts[0] = (rankCounts[0] or 0) + 1
						rankCounts[effRep] = (rankCounts[effRep] or 0) + 1
						if rankFilter == 0 or effRep == rankFilter then
							local rAH = ns.GetItemMarketPrice(recipe.recipeItemID)
							local flipProfit = (rAH and favorGold ~= nil) and (math.floor(rAH * ahMult + 0.5) - favorGold) or nil
							local rDailySold = ns.GetDailySold(recipe.recipeItemID)
							local rStatusText = unlock.meetsRep
								and "|cff66ee66Can Buy & Sell|r"
								or ("|cffff6666Need " .. (ns.STANDING_NAMES[effRep] or "") .. "|r")
							local rStatusSort = unlock.meetsRep and 1 or 3
							unlocks[#unlocks + 1] = {
								isSpecial = false,
								isRecipeItem = true,
								recipe = recipe,
								itemID = recipe.recipeItemID,
								recipeItemID = recipe.recipeItemID,
								name = rDisp,
								icon = ns.ItemIcon(recipe.recipeItemID, 134939),
								category = (pObj and pObj.full or recipe.prof) .. " (Recipe)",
								prof = recipe.prof,
								rep = effRep,
								repName = ns.STANDING_NAMES[effRep] or "Neutral",
								repSort = effRep * 1000 + (recipe.skill or 0) + 0.5,
								skill = recipe.skill,
								sellable = true,
								sellableSort = 1,
								favorCost = recipe.favorCost,
								favorGoldCost = favorGold,
								ahValue = rAH,
								craftProfit = flipProfit,
								dailySold = rDailySold,
								note = "Tradeable Merchant's Favor recipe scroll. Buy with Favor at camp vendor and sell on the Auction House.",
								unlock = unlock,
								unlockedNow = unlock.meetsRep,
								statusText = rStatusText,
								statusSort = rStatusSort,
							}
						end
					end
				end
			end
		end
	end

	local repOut = {
		repState = repState,
		favorBalance = ns.GetFavorBalance(),
		currentTotalRep = currentTotalRep,
		includeShippingLabel = includeShippingLabel,
		includeWritPouch = (bestWritPouch and bestWritPouch > 0) or false,
		writPouchCopper = bestWritPouch or 0,
		nearZeroWrits = nearZeroWrits or 0,
		bestWrit = bestWrit,
		bestCrate = bestCrate,
		milestones = milestones,
		unlocks = unlocks,
		rankCounts = rankCounts,
	}
	local forgedRes = ns.BuildForgedDeliveryRows({
		forgedMode = opts.forgedMode,
		humanDiplomacy = opts.humanDiplomacy,
		favorCrateKey = opts.favorCrateKey,
		favorCrateID = opts.favorCrateID,
		priceSource = opts.priceSource,
		subCraftMode = opts.subCraftMode,
		subCraftOverrides = opts.subCraftOverrides,
		crateMode = opts.crateMode,
		profFilter = "all",
		unlockFilter = "all",
		profMap = profMap,
		repState = repState,
	})
	repOut.forgedSummary = {
		bestSelfFundedRow = forgedRes.bestSelfFunded,
		bestBankedRow = forgedRes.bestBanked,
		bestSelfFunded = forgedRes.bestSelfFunded,
		bestBanked = forgedRes.bestBanked,
		bestFavorCrate = forgedRes.bestFavorCrate,
		repMult = forgedRes.repMult,
		baseRep = forgedRes.baseRep,
		effectiveRep = forgedRes.effectiveRep,
		favorRequired = forgedRes.favorRequired,
		forgedRefund = forgedRes.forgedRefund,
		forgedMode = forgedRes.forgedMode,
		favorCost = forgedRes.favorCost,
		favorGrossCost = forgedRes.favorGrossCost,
		favorCashback = forgedRes.favorCashback,
		favorCostPerFavor = forgedRes.favorCostPerFavor,
		availableCount = forgedRes.meta and forgedRes.meta.availableCount or 0,
		totalCrates = forgedRes.meta and forgedRes.meta.totalCrates or 0,
		rows = forgedRes.rows,
	}
	return repOut
end

local function serializeMemoMap(tbl)
	if not readable(tbl) or type(tbl) ~= "table" or next(tbl) == nil then return "" end
	local keys = {}
	for k in pairs(tbl) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for i = 1, #keys do
		local k = keys[i]
		local v = tbl[k]
		if type(v) == "table" then
			parts[i] = tostring(k) .. "={" .. serializeMemoMap(v) .. "}"
		else
			parts[i] = tostring(k) .. "=" .. tostring(v)
		end
	end
	return table.concat(parts, ",")
end

local function cloneRepOverviewResult(src)
	if type(src) ~= "table" then return src end
	local out = {}
	for k, v in pairs(src) do out[k] = v end
	if type(src.milestones) == "table" then
		local ms = {}
		for i = 1, #src.milestones do ms[i] = src.milestones[i] end
		out.milestones = ms
	end
	if type(src.unlocks) == "table" then
		local ul = {}
		for i = 1, #src.unlocks do ul[i] = src.unlocks[i] end
		out.unlocks = ul
	end
	if type(src.rankCounts) == "table" then
		local rc = {}
		for k, v in pairs(src.rankCounts) do rc[k] = v end
		out.rankCounts = rc
	end
	if type(src.forgedSummary) == "table" then
		local fs = {}
		for k, v in pairs(src.forgedSummary) do fs[k] = v end
		if type(src.forgedSummary.rows) == "table" then
			local fr = {}
			for i = 1, #src.forgedSummary.rows do fr[i] = src.forgedSummary.rows[i] end
			fs.rows = fr
		end
		out.forgedSummary = fs
	end
	return out
end

do
	local function buildRepOverviewEpochStamp(db, econKey)
		db = db or (ns.GetDB and ns.GetDB())
		econKey = econKey or (ns.ResolveEconKey or resolveEconKeyCore)() or ""
		local ahTbl = db and type(db.ahPrices) == "table" and econKey ~= "" and db.ahPrices[econKey] or nil
		local ahScanAt = poolScannedAt(ahTbl)
		return table.concat({
			tostring(ns.priceCacheEpoch or 1),
			tostring(ns.priceItemRevision or 1),
			tostring(ns.recipeStateEpoch or 1),
			tostring(ns.repStateEpoch or 1),
			tostring(ns.liveVendorSellEpoch or 1),
			econKey,
			tostring(ns.GetEffectivePriceSource and ns.GetEffectivePriceSource() or ""),
			tostring(ns.GetBackgroundPriceMode and ns.GetBackgroundPriceMode() or ""),
			ns.IsTSMAvailable() and "1" or "0",
			(ns.HasSnapshots and ns.HasSnapshots()) and "1" or "0",
			tostring(db),
			tostring(ns.RECIPES),
			tostring(ns.RECIPES and #ns.RECIPES or 0),
			tostring(ns.activeChar),
			tostring(_G.C_QuestLog),
			tostring(ns.GetDailySold),
			tostring(ahScanAt),
		}, "|")
	end

	local function buildRepOverviewMemoKeys(opts)
		local db = ns.GetDB and ns.GetDB()
		local econKey = (ns.ResolveEconKey or resolveEconKeyCore)() or ""
		local repState = (readable(opts.repState) and type(opts.repState) == "table") and opts.repState or ns.GetMerchantReputation()
		local profMap = (readable(opts.profMap) and type(opts.profMap) == "table") and opts.profMap or ns.GetPlayerProfessions()
		local favorBal = ns.GetFavorBalance and ns.GetFavorBalance() or nil
		local raceToken = ""
		if opts.humanDiplomacy == nil and type(_G.UnitRace) == "function" then
			local okR, _, rFile = pcall(_G.UnitRace, "player")
			if okR and type(rFile) == "string" then raceToken = rFile end
		end
		local epochStamp = buildRepOverviewEpochStamp(db, econKey)
		local repFacSig = (repState and type(repState.factionsDigest) == "string" and repState.factionsDigest ~= "")
			and repState.factionsDigest
			or (repState and serializeMemoMap(repState.factions) or "")
		local rawSearch = (readable(opts.search) and type(opts.search) == "string") and opts.search or ""
		local needle = rawSearch:lower():match("^%s*(.-)%s*$") or ""
		local sig = table.concat({
			tostring(opts.profFilter or "all"),
			tostring(opts.unlockFilter or "all"),
			tostring(finiteNumber(opts.rankFilter) or 0),
			needle,
			tostring(finiteNumber(opts.simStartRep, true) or ""),
			(opts.includeShippingLabel and "1" or "0"),
			tostring(opts.includeWritPouch == nil and (db and db.includeWritPouch) or opts.includeWritPouch),
			tostring(opts.writPouchCopper ~= nil and opts.writPouchCopper or (db and db.customWritPouchCopper or "")),
			tostring(opts.zoneFilter or (db and db.writZoneFilter) or "all"),
			((opts.zoneFilter or (db and db.writZoneFilter) or "all") ~= "all" and serializeMemoMap(db and db.learnedWritZones) or ""),
			tostring(opts.forgedMode or (db and db.forgedMode) or ""),
			tostring(opts.humanDiplomacy == nil and (db and db.forgedHumanDiplomacy) or opts.humanDiplomacy),
			raceToken,
			tostring(opts.favorCrateKey or ""),
			tostring(opts.favorCrateID or ""),
			tostring(opts.priceSource or ""),
			tostring(opts.subCraftMode or ""),
			serializeMemoMap(opts.subCraftOverrides),
			tostring(opts.crateMode or ""),
			(db and db.applyAHCut == false) and "0" or "1",
			tostring((type(ns.GetDynamicAHCut) == "function" and ns.GetDynamicAHCut(econKey)) or 0.05),
			tostring(favorBal or ""),
			serializeMemoMap(profMap),
			tostring(repState and repState.standing or 4),
			tostring(repState and repState.totalFromNeutral or 0),
			tostring(repState and repState.playerFaction or ""),
			tostring(repState and repState.factionName or ""),
			tostring(repState and repState.inTierCurrent or 0),
			tostring(repState and repState.inTierMax or 0),
			repFacSig,
			(ns.IsAllCharsCraftableActive and ns.IsAllCharsCraftableActive(opts)) and "1" or "0",
			serializeMemoMap(db and db.rewards),
		}, "\31")
		return epochStamp, sig
	end

	function ns.BuildReputationOverview(opts)
		opts = (readable(opts) and type(opts) == "table") and opts or {}
		local parentDepth = evalDepth
		ns.BeginEval()
		local evalTok = ns.PushEvalOpts(opts)
		local okKey, epochStamp, sig = pcall(buildRepOverviewMemoKeys, opts)
		if okKey and epochStamp and sig then
			if repOverviewMemo.epochStamp ~= epochStamp then
				repOverviewMemo.epochStamp = epochStamp
				repOverviewMemo.entries = {}
				repOverviewMemo.order = {}
			end
			local cached = repOverviewMemo.entries[sig]
			if cached then
				repOverviewMemo.hits = (repOverviewMemo.hits or 0) + 1
				ns.PopEvalOpts(evalTok)
				while evalDepth > parentDepth do ns.EndEval() end
				return cloneRepOverviewResult(cached)
			end
		end

		local ok, repOut = pcall(buildReputationOverviewImpl, opts)
		local postEpochStamp = epochStamp
		if ok and okKey and epochStamp and sig then
			local okPost, pStamp = pcall(buildRepOverviewEpochStamp)
			if okPost and pStamp then postEpochStamp = pStamp end
		end
		ns.PopEvalOpts(evalTok)
		while evalDepth > parentDepth do ns.EndEval() end
		if not ok then error(repOut, 0) end

		if okKey and epochStamp and sig then
			repOverviewMemo.misses = (repOverviewMemo.misses or 0) + 1
			if repOverviewMemo.epochStamp ~= postEpochStamp then
				repOverviewMemo.epochStamp = postEpochStamp
				repOverviewMemo.entries = {}
				repOverviewMemo.order = {}
			end
			if repOverviewMemo.entries[sig] == nil then
				local order = repOverviewMemo.order
				order[#order + 1] = sig
				local maxEntries = repOverviewMemo.maxEntries or 8
				while #order > maxEntries do
					local evictSig = table.remove(order, 1)
					if evictSig ~= nil then
						repOverviewMemo.entries[evictSig] = nil
					end
				end
			end
			repOverviewMemo.entries[sig] = repOut
		end
		return cloneRepOverviewResult(repOut)
	end
end

---------------------------------------------------------------------------------------------------
-- 5. Waylaid Crate Hover Tooltip Data Builder (O(1) Memoized)

local function serializeOverridesSig(overrides)
	if type(overrides) ~= "table" then return "" end
	local keys = {}
	for k in pairs(overrides) do
		keys[#keys + 1] = k
	end
	if #keys == 0 then return "" end
	table.sort(keys, function(a, b)
		if type(a) == type(b) then return a < b end
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for i = 1, #keys do
		local k = keys[i]
		parts[i] = tostring(k) .. "=" .. tostring(overrides[k])
	end
	return table.concat(parts, ",")
end

local function buildDynamicBundlesSig(bundles)
	local parts = {}
	for i, b in ipairs(bundles) do
		local qty = tonumber(b.qty or b.count) or 1
		parts[i] = tostring(b.itemID or "") .. ":" .. tostring(b.name or "") .. "x" .. tostring(qty)
	end
	return table.concat(parts, ";")
end

local function sortCrateTooltipBundles(a, b)
	local aPriced = a.bundleTotal ~= nil
	local bPriced = b.bundleTotal ~= nil
	if aPriced ~= bPriced then
		return aPriced
	end
	if aPriced then
		local am = a.missingCost
		local bm = b.missingCost
		if am ~= nil and bm ~= nil and am ~= bm then
			return am < bm
		end
		if a.bundleTotal ~= b.bundleTotal then
			return a.bundleTotal < b.bundleTotal
		end
		return (a.name or "") < (b.name or "")
	end
	local aRatio = (a.qty and a.qty > 0) and (a.missing / a.qty) or 1
	local bRatio = (b.qty and b.qty > 0) and (b.missing / b.qty) or 1
	if aRatio ~= bRatio then
		return aRatio < bRatio
	end
	return (a.name or "") < (b.name or "")
end

function ns.BuildCrateTooltipData(target, opts)
	if not readable(target) then return nil end
	local crate, sealed, dynamic
	if type(target) == "number" then
		if not validItemID(target) then return nil end
		crate = ns.CRATE_BY_ID[target]
		if not crate then
			sealed = ns.SEALED_CRATE_BY_ID[target]
		end
		if not crate and not sealed then
			return nil
		end
	elseif type(target) == "table" then
		local tID = validItemID(target.itemID)
		local tBundles = readable(target.bundles) and type(target.bundles) == "table" and target.bundles or nil
		if readable(target.sealed) and target.sealed and tID and ns.SEALED_CRATE_BY_ID[tID] then
			sealed = ns.SEALED_CRATE_BY_ID[tID]
		elseif readable(target.sealed) and target.sealed and readable(target.tier) and target.tier then
			sealed = target
		elseif tID and ns.CRATE_BY_ID[tID]
			and (target == ns.CRATE_BY_ID[tID] or not tBundles) then
			crate = ns.CRATE_BY_ID[tID]
		elseif tBundles and #tBundles > 0 then
			dynamic = target
		elseif tID and ns.SEALED_CRATE_BY_ID[tID] then
			sealed = ns.SEALED_CRATE_BY_ID[tID]
		else
			return nil
		end
	else
		return nil
	end

	opts = (readable(opts) and type(opts) == "table") and opts or {}
	local db = ns.GetDB()
	local crateMode = opts.crateMode or "cheapest"
	local subCraftMode = opts.subCraftMode or "smart"
	local subCraftOverrides = opts.subCraftOverrides
	local forgedMode = (opts.forgedMode == "banked") and "banked" or "self_funded"
	local humanDiplomacy = opts.humanDiplomacy
	local priceVersion = (ns.GetPriceDataRevision and ns.GetPriceDataRevision())
		or ((ns.GetEffectivePriceVersion and ns.GetEffectivePriceVersion()) or ns.priceCacheEpoch or 1)
	local priceSource = (ns.GetEffectivePriceSource and ns.GetEffectivePriceSource()) or (db and db.priceSource) or "auto"
	local rawEconOpt = opts.economy
	local econInfo = ns.CurrentEconomyInfo()
	local economyKey = (ns.ResolveEconKey or resolveEconKeyCore)(rawEconOpt)
		or (econInfo and (econInfo.effectiveKey or econInfo.selectedKey))
		or "auto"

	local targetKey
	local dynamicSig = ""
	if crate then
		targetKey = "c:" .. tostring(crate.itemID)
	elseif sealed then
		targetKey = "s:" .. tostring(sealed.itemID)
	else
		targetKey = "d:" .. tostring(dynamic.itemID or dynamic.name or "dynamic")
		dynamicSig = buildDynamicBundlesSig(dynamic.bundles)
	end

	local countsByID = (readable(opts.ownedCountsByID) and type(opts.ownedCountsByID) == "table") and opts.ownedCountsByID or nil
	local ownershipSig
	if opts.ownershipRev ~= nil then
		ownershipSig = tostring(opts.ownershipRev)
	elseif not sealed and ((countsByID and next(countsByID) ~= nil) or (type(opts.ownedCounts) == "table" and next(opts.ownedCounts) ~= nil)) then
		local srcBundles = (crate and crate.bundles) or (dynamic and dynamic.bundles)
		local ownParts = {}
		local nameCounts = type(opts.ownedCounts) == "table" and opts.ownedCounts or nil
		for i, b in ipairs(srcBundles) do
			local bID = b.itemID or (b.name and ns.ITEM_IDS_BY_NAME and ns.ITEM_IDS_BY_NAME[b.name])
			local dispName = bID and ns.ItemName(bID, b.name) or b.name
			local cnt = (bID and countsByID and tonumber(countsByID[bID]))
				or (nameCounts and dispName and tonumber(nameCounts[dispName]))
				or (nameCounts and b.name and tonumber(nameCounts[b.name]))
				or 0
			ownParts[i] = tostring(cnt)
		end
		ownershipSig = table.concat(ownParts, ",")
	else
		ownershipSig = "0"
	end

	local sigRest = table.concat({
		dynamicSig,
		tostring(priceVersion),
		tostring(ns.priceItemRevision or 1),
		tostring(ns.recipeStateEpoch or 1),
		tostring(ns.repStateEpoch or 1),
		tostring(priceSource),
		ownershipSig,
		tostring(crateMode),
		tostring(subCraftMode),
		serializeOverridesSig(subCraftOverrides),
		tostring(forgedMode),
		tostring(humanDiplomacy),
		tostring(economyKey),
		tostring(opts.favorCrateKey or ""),
		tostring(opts.favorCrateID or ""),
		tostring(opts.craftableAllChars or ""),
		tostring(opts.knownRecipesOnly or ""),
		tostring(opts.unlockFilter or "all"),
		tostring(opts.profFilter or "all"),
		tostring(opts.currentCharOnly or ""),
		serializeMemoMap(db and db.rewards),
	}, "\031")

	local cached = crateTooltipMemo[targetKey]
	if cached and cached.sig == sigRest then
		return cached.result
	end

	local prevEcon = db and db.economy
	local econChanged = rawEconOpt ~= nil and db ~= nil and rawEconOpt ~= prevEcon
		and ns.ECONOMY_BY_KEY ~= nil and ns.ECONOMY_BY_KEY[rawEconOpt] ~= nil
	local parentDepth, parentCache = evalDepth, ns._evalCache
	local evalTok = nil

	local ok, result = pcall(function()
		if econChanged then
			db.economy = rawEconOpt
			ns._evalCache = nil
		end
		ns.BeginEval()

		local evalOpts = {
			crateMode = crateMode,
			subCraftMode = subCraftMode,
			subCraftOverrides = subCraftOverrides,
			ownedCounts = opts.ownedCounts,
			forgedMode = forgedMode,
			humanDiplomacy = humanDiplomacy,
			favorCrateKey = opts.favorCrateKey,
			favorCrateID = opts.favorCrateID,
			craftableAllChars = opts.craftableAllChars,
			knownRecipesOnly = opts.knownRecipesOnly,
			unlockFilter = opts.unlockFilter or "all",
			profFilter = opts.profFilter or "all",
			currentCharOnly = opts.currentCharOnly,
		}
		evalTok = ns.PushEvalOpts(evalOpts)
		local profMap = opts.profMap or ns.GetPlayerProfessions()
		local repState = opts.repState or ns.GetMerchantReputation()
		evalOpts.profMap = profMap
		evalOpts.repState = repState

		local activeEcon = ns.CurrentEconomyInfo()
		local economyLabel = activeEcon and (activeEcon.label or activeEcon.effectiveKey) or ""

		local crateID, name, shortName, tier, quality
		if crate then
			crateID = crate.itemID
			name = ns.ItemName(crateID, crate.name)
			shortName = name:gsub("^Waylaid Crate:%s*", "")
			tier = crate.tier
			quality = crate.quality
		elseif sealed then
			crateID = sealed.itemID
			name = ns.ItemName(crateID, (type(target) == "table" and target.name) or "Sealed Waylaid Crate")
			shortName = name:gsub("^Sealed Waylaid Crate:%s*", "")
			tier = sealed.tier
			quality = sealed.quality
		else
			crateID = dynamic.itemID
			name = (crateID and ns.ItemName(crateID, dynamic.name)) or dynamic.name or "Waylaid Crate"
			shortName = name:gsub("^Waylaid Crate:%s*", "")
			tier = dynamic.tier or name:match("Apprentice") or name:match("Journeyman")
				or name:match("Expert") or name:match("Artisan")
			quality = dynamic.quality
		end

		local bundles = {}
		if not sealed then
			local srcBundles = (crate and crate.bundles) or (dynamic and dynamic.bundles) or {}
			local counts = opts.ownedCounts or {}
			local craftOptions = {
				profMap = profMap,
				subCraftMode = subCraftMode,
				subCraftOverrides = subCraftOverrides,
				craftableAllChars = opts.craftableAllChars,
				knownRecipesOnly = opts.knownRecipesOnly,
				unlockFilter = opts.unlockFilter,
				currentCharOnly = opts.currentCharOnly,
			}

			for _, b in ipairs(srcBundles) do
				local qty = tonumber(b.qty or b.count) or 1
				local bItemID = b.itemID or (b.name and ns.ITEM_IDS_BY_NAME and ns.ITEM_IDS_BY_NAME[b.name]) or nil
				local displayName = bItemID and ns.ItemName(bItemID, b.name) or (b.name or "Unknown")

				local buyEach, buySource
				if bItemID and bItemID > 0 then
					buyEach, buySource = ns.GetItemMarketPrice(bItemID)
				end
				local buyTotal = buyEach and (buyEach * qty) or nil

				craftOptions.parentProf = b.prof
				local craftOpt = (bItemID and ns.GetItemCraftOption) and ns.GetItemCraftOption(bItemID, craftOptions) or nil
				local craftEach = craftOpt and craftOpt.unitCraftCost or nil
				local craftTotal = craftEach and (craftEach * qty) or nil
				local craftSource = craftOpt and ("Craft (" .. craftOpt.profLabel .. ")") or nil

				local unitCost, bundleTotal, mode, source
				if crateMode == "buy" then
					unitCost, bundleTotal, source = buyEach, buyTotal, buySource
					mode = buyTotal and "Buy" or "—"
				elseif crateMode == "craft" then
					unitCost, bundleTotal, source = craftEach, craftTotal, craftSource
					mode = craftTotal and "Craft" or "—"
				else
					local ov = bItemID and subCraftOverrides and subCraftOverrides[bItemID] or nil
					if ov == "craft" and craftTotal then
						unitCost, bundleTotal, source, mode = craftEach, craftTotal, craftSource, "Craft"
					elseif ov == "buy" and buyTotal then
						unitCost, bundleTotal, source, mode = buyEach, buyTotal, buySource, "Buy"
					elseif craftTotal and buyTotal then
						if craftTotal <= buyTotal then
							unitCost, bundleTotal, source, mode = craftEach, craftTotal, craftSource, "Craft"
						else
							unitCost, bundleTotal, source, mode = buyEach, buyTotal, buySource, "Buy"
						end
					elseif craftTotal then
						unitCost, bundleTotal, source, mode = craftEach, craftTotal, craftSource, "Craft"
					elseif buyTotal then
						unitCost, bundleTotal, source, mode = buyEach, buyTotal, buySource, "Buy"
					else
						unitCost, bundleTotal, source, mode = nil, nil, nil, "—"
					end
				end

				local owned = (bItemID and countsByID and tonumber(countsByID[bItemID]))
					or counts[displayName]
					or (b.name and counts[b.name])
					or 0
				local missing = math.max(0, qty - owned)
				local missingCost = unitCost and (unitCost * missing) or nil

				bundles[#bundles + 1] = {
					itemID = bItemID,
					name = displayName,
					englishName = b.name,
					qty = qty,
					prof = b.prof,
					skill = b.skill,
					buyEach = buyEach,
					buyTotal = buyTotal,
					buySource = buySource,
					craftEach = craftEach,
					craftTotal = craftTotal,
					craftOpt = craftOpt,
					unitCost = unitCost,
					bundleTotal = bundleTotal,
					mode = mode,
					source = source,
					owned = owned,
					missing = missing,
					missingCost = missingCost,
					isBest = false,
				}
			end

			table.sort(bundles, sortCrateTooltipBundles)
			if bundles[1] then
				bundles[1].isBest = (bundles[1].bundleTotal ~= nil) or false
			end
		end

		local tokens, rewardCopper, unconfirmed
		if crate then
			tokens, rewardCopper, unconfirmed = ns.GetCrateReward(crate)
		elseif sealed then
			tokens, rewardCopper, unconfirmed = ns.GetCrateReward({ tier = sealed.tier, quality = sealed.quality })
			if (not tokens or tokens == 0) and sealed.tokens then
				tokens = sealed.tokens
			end
			if (rewardCopper == nil or rewardCopper == 0) and sealed.copper ~= nil then
				rewardCopper = sealed.copper
			end
			if unconfirmed == nil then
				unconfirmed = sealed.unconfirmed
			end
		elseif tier and quality then
			tokens, rewardCopper, unconfirmed = ns.GetCrateReward({ tier = tier, quality = quality })
		else
			tokens = dynamic.tokens or 0
			rewardCopper = dynamic.copper or 0
			unconfirmed = dynamic.unconfirmed
		end

		local emptyPrice, emptySource
		if crateID and not sealed then
			emptyPrice, emptySource = ns.GetItemMarketPrice(crateID)
		end

		local bestBundle = bundles[1]
		local fillCost = (sealed and 0) or (bestBundle and bestBundle.bundleTotal or nil)
		local missingFillCost = (sealed and 0) or (bestBundle and bestBundle.missingCost or nil)
		local grossFilledCost = (emptyPrice ~= nil and fillCost ~= nil) and (emptyPrice + fillCost) or nil
		local netFilledCost = (grossFilledCost ~= nil) and (grossFilledCost - (rewardCopper or 0)) or nil
		local fillOnlyNetCost = (fillCost ~= nil) and (fillCost - (rewardCopper or 0)) or nil
		local pricePerToken = (netFilledCost ~= nil and tokens and tokens > 0) and (netFilledCost / tokens) or nil

		local receipt = ns.FORGED_RECEIPT or {}
		local favorRequired = tonumber(receipt.favorCost) or 15
		local forgedRefund = tonumber(receipt.refundCopper) or 100
		local baseRep = tonumber(receipt.baseRep) or 50
		local repMult = ns.GetRacialRepMultiplier(humanDiplomacy)
		local forgedRep = math.floor(baseRep * repMult + 0.5)
		local isHuman = repMult > 1.0
		local receiptsFromFavor = (tokens and tokens > 0) and (tokens / favorRequired) or 0
		local equivRepFromFavor = (tokens and tokens > 0) and (tokens * forgedRep / favorRequired) or 0

		local bestFavorCrate = (not sealed) and getForgedFavorCrate(evalOpts) or nil
		local favorCostPerFavor = bestFavorCrate and bestFavorCrate.costPerFavor or nil
		local feederName = bestFavorCrate and bestFavorCrate.crateName or nil
		local sfFavorCost = favorCostPerFavor and (favorRequired * favorCostPerFavor) or nil

		local bankedNetCost = (emptyPrice ~= nil) and (emptyPrice - forgedRefund) or nil
		local bankedCostPerRep = (bankedNetCost ~= nil and forgedRep > 0) and (bankedNetCost / forgedRep) or nil
		local selfFundedNetCost = (bankedNetCost ~= nil and sfFavorCost ~= nil) and (bankedNetCost + sfFavorCost) or nil
		local selfFundedCostPerRep = (selfFundedNetCost ~= nil and forgedRep > 0)
			and (selfFundedNetCost / forgedRep) or nil
		local activeNetTurnIn = (forgedMode == "banked") and bankedNetCost or selfFundedNetCost
		local activeCostPerRep = (forgedMode == "banked") and bankedCostPerRep or selfFundedCostPerRep

		local bankedNetCostExCrate = -forgedRefund
		local bankedCostPerRepExCrate = (forgedRep > 0) and (bankedNetCostExCrate / forgedRep) or nil
		local selfFundedNetCostExCrate = (sfFavorCost ~= nil) and (sfFavorCost - forgedRefund) or nil
		local selfFundedCostPerRepExCrate = (selfFundedNetCostExCrate ~= nil and forgedRep > 0)
			and (selfFundedNetCostExCrate / forgedRep) or nil
		local activeNetTurnInExCrate = (forgedMode == "banked") and bankedNetCostExCrate or selfFundedNetCostExCrate
		local activeCostPerRepExCrate = (forgedMode == "banked") and bankedCostPerRepExCrate or selfFundedCostPerRepExCrate

		return {
			kind = sealed and "sealed" or (crate and "crate" or "dynamic"),
			crateID = crateID,
			name = name,
			shortName = shortName,
			tier = tier,
			quality = quality,
			economyLabel = economyLabel,
			tokens = tokens,
			rewardCopper = rewardCopper,
			unconfirmed = unconfirmed,
			emptyPrice = emptyPrice,
			emptySource = emptySource,
			bundles = bundles,
			bestBundle = bestBundle,
			fillCost = fillCost,
			missingFillCost = missingFillCost,
			grossFilledCost = grossFilledCost,
			netFilledCost = netFilledCost,
			fillOnlyNetCost = fillOnlyNetCost,
			pricePerToken = pricePerToken,
			favorRequired = favorRequired,
			forgedRefund = forgedRefund,
			baseRep = baseRep,
			repMult = repMult,
			isHuman = isHuman,
			forgedRep = forgedRep,
			receiptsFromFavor = receiptsFromFavor,
			equivRepFromFavor = equivRepFromFavor,
			forgedMode = forgedMode,
			feederName = feederName,
			favorCostPerFavor = favorCostPerFavor,
			sfFavorCost = sfFavorCost,
			selfFundedNetCost = selfFundedNetCost,
			selfFundedCostPerRep = selfFundedCostPerRep,
			bankedNetCost = bankedNetCost,
			bankedCostPerRep = bankedCostPerRep,
			activeNetTurnIn = activeNetTurnIn,
			activeCostPerRep = activeCostPerRep,
			selfFundedNetCostExCrate = selfFundedNetCostExCrate,
			selfFundedCostPerRepExCrate = selfFundedCostPerRepExCrate,
			bankedNetCostExCrate = bankedNetCostExCrate,
			bankedCostPerRepExCrate = bankedCostPerRepExCrate,
			activeNetTurnInExCrate = activeNetTurnInExCrate,
			activeCostPerRepExCrate = activeCostPerRepExCrate,
		}
	end)

	ns.PopEvalOpts(evalTok)
	while evalDepth > parentDepth do
		ns.EndEval()
	end
	if econChanged then
		db.economy = prevEcon
		ns._evalCache = parentCache
	end
	if not ok then
		error(result, 0)
	end

	crateTooltipMemo[targetKey] = {
		sig = sigRest,
		result = result,
	}
	return result
end

