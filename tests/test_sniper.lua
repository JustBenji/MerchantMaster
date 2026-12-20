-- Standalone pure Lua 5.1 unit test suite for SniperEngine.lua.
-- Runnable from MerchantMaster/tests/ or MerchantMaster/ repo root:
--   lua tests/test_sniper.lua

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local mmDir = testsDir .. "../"

local assertions = 0
local function check(ok, msg)
	assertions = assertions + 1
	if not ok then
		error("FAIL [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function near(a, b, eps)
	eps = eps or 1e-4
	return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps
end

-------------------------------------------------------------------------------
-- Lightweight Synthetic WoW Forever Environment
-------------------------------------------------------------------------------

local mockNow = 1000
local pendingTimers = {}
local createdFrames = {}
local ahCalls = {}
local ledgerAppendCalls = 0
local mockMoney = 100000000 -- 10,000g
local mockThrottledReady = true
local mockNpcExists = false
local mockNpcFaction = nil
local mockPlayerFaction = "Alliance"
local mockPlayerMapID = 1453 -- Stormwind
local mockCartBuyerPendingExternal = nil
local mockCartBuyerActive = false

local SECRET_SENTINEL = newproxy and newproxy(false) or { __isSecret = true }
local SECRET_TABLE = { __isSecretTable = true, minPrice = 1, unitPrice = 1, quantity = 1 }

_G.issecretvalue = function(v)
	return v == SECRET_SENTINEL
end
_G.issecrettable = function(v)
	return v == SECRET_TABLE
end

_G.GetTime = function() return mockNow end
_G.time = function() return 1760000000 + mockNow end
_G.GetMoney = function() return mockMoney end
_G.UnitExists = function(unit)
	if unit == "npc" then return mockNpcExists end
	return false
end
_G.UnitFactionGroup = function(unit)
	if unit == "npc" then return mockNpcFaction end
	if unit == "player" then return mockPlayerFaction end
	return nil
end

_G.C_Map = {
	GetBestMapForUnit = function()
		return mockPlayerMapID
	end,
}

_G.C_Timer = {
	After = function(delay, fn)
		pendingTimers[#pendingTimers + 1] = { fireAt = mockNow + delay, delay = delay, fn = fn, fired = false }
	end,
}

local function flushTimers(advanceSec)
	mockNow = mockNow + (advanceSec or 0)
	local i = 1
	while i <= #pendingTimers do
		local t = pendingTimers[i]
		if not t.fired and t.fireAt <= mockNow then
			t.fired = true
			t.fn()
		end
		i = i + 1
	end
end

_G.Enum = {
	AuctionHouseSortOrder = { Price = 0 },
}

_G.CreateFrame = function(frameType)
	local f = {
		_type = frameType,
		_events = {},
		_scripts = {},
	}
	function f:RegisterEvent(ev) self._events[ev] = true end
	function f:UnregisterEvent(ev) self._events[ev] = nil end
	function f:SetScript(name, fn) self._scripts[name] = fn end
	function f:GetScript(name) return self._scripts[name] end
	function f:FireEvent(ev, ...)
		if self._scripts.OnEvent then
			self._scripts.OnEvent(self, ev, ...)
		end
	end
	createdFrames[#createdFrames + 1] = f
	return f
end

local mockItemInfo = {
	-- [id or link] = { name, link, quality, sellPrice, maxStack }
	[2447] = { "Peacebloom", "|cff9d9d9d|Hitem:2447|h[Peacebloom]|h|r", 1, 10, 20 },
	[2770] = { "Copper Ore", "|cffffffff|Hitem:2770|h[Copper Ore]|h|r", 1, 500, 20 },
	[13464] = { "Golden Sansam", "|cffffffff|Hitem:13464|h[Golden Sansam]|h|r", 1, 1070, 20 },
	[99001] = { "Poor Grey Junk", "|cff9d9d9d|Hitem:99001|h[Poor Grey Junk]|h|r", 0, 50, 20 },
	[55001] = { "Scaled BoE Blade", "|cff1eff00|Hitem:55001|h[Scaled BoE Blade]|h|r", 2, 50000, 1 },
	["|cff1eff00|Hitem:55001::::::100:0:60|h[Scaled BoE Blade of the Bear]|h|r"] = {
		"Scaled BoE Blade of the Bear",
		"|cff1eff00|Hitem:55001::::::100:0:60|h[Scaled BoE Blade of the Bear]|h|r",
		2,
		60000, -- 6g vendor sell
		1,
	},
	["|cff1eff00|Hitem:55001::::::200:0:20|h[Scaled BoE Blade of the Owl]|h|r"] = {
		"Scaled BoE Blade of the Owl",
		"|cff1eff00|Hitem:55001::::::200:0:20|h[Scaled BoE Blade of the Owl]|h|r",
		2,
		20000, -- 2g vendor sell (lower than base 5g!)
		1,
	},
	[55002] = { "NonCatalog BoE Axe", "|cff0070dd|Hitem:55002|h[NonCatalog BoE Axe]|h|r", 3, 85000, 1 },
	[55003] = { "Uncached Relic", "|cff0070dd|Hitem:55003|h[Uncached Relic]|h|r", 3, 40000, 1 },
	[55004] = { "Fast-Selling Runecloth Bag", "|cffffffff|Hitem:55004|h[Fast-Selling Runecloth Bag]|h|r", 1, 2000, 1 },
	[55005] = { "Underpriced Herb Commodity", "|cffffffff|Hitem:55005|h[Underpriced Herb Commodity]|h|r", 1, 5000, 20 },
}
local hideItemInfo = { [55003] = true }
local requestedLoads = {}
local mockItemInstant = {
	-- [id] = { equipLoc, classID }
	[55001] = { "INVTYPE_WEAPON", 2 },
	[55002] = { "INVTYPE_2HWEAPON", 2 },
	[55003] = { "INVTYPE_TRINKET", 4 },
	[55004] = { "INVTYPE_BAG", 1 },
	[55010] = { "INVTYPE_WEAPON", 2 },
	[55011] = { "INVTYPE_HEAD", 4 },
}
local apiCounts = { getItemInfo = 0, getItemInfoInstant = 0, getItemKeyInfo = 0, demand = 0, refPrice = 0 }

_G.C_Item = {
	GetItemInfo = function(query)
		apiCounts.getItemInfo = apiCounts.getItemInfo + 1
		if hideItemInfo[query] then return nil end
		local rec = mockItemInfo[query]
		if not rec then return nil end
		return rec[1], rec[2], rec[3], 60, 1, "Trade Goods", "Herb", rec[5] or 20, "", 134187, rec[4]
	end,
	GetItemInfoInstant = function(query)
		apiCounts.getItemInfoInstant = apiCounts.getItemInfoInstant + 1
		local id = tonumber(query)
		local inst = id and mockItemInstant[id]
		if inst then
			return id, "Equipment", "Item", inst[1], 134187, inst[2], 0
		end
		return nil
	end,
	RequestLoadItemDataByID = function(id)
		requestedLoads[id] = (requestedLoads[id] or 0) + 1
	end,
}

local mockItemSearchResults = {}
local mockCommoditySearchResults = {}

_G.C_AuctionHouse = {
	IsThrottledMessageSystemReady = function()
		return mockThrottledReady
	end,
	MakeItemKey = function(itemID, itemLevel, itemSuffix, petSpecies)
		return {
			itemID = itemID,
			itemLevel = itemLevel or 0,
			itemSuffix = itemSuffix or 0,
			battlePetSpeciesID = petSpecies or 0,
		}
	end,
	GetItemKeyInfo = function(itemKey)
		apiCounts.getItemKeyInfo = apiCounts.getItemKeyInfo + 1
		local id = itemKey and itemKey.itemID
		if id == 2447 or id == 2770 or id == 13464 or id == 55005 then
			return { isCommodity = true }
		elseif id == 55001 or id == 55002 or id == 55003 then
			return { isCommodity = false }
		end
		return nil -- 55004 returns nil to test GetItemInfoInstant / maxStack == 1 fallback!
	end,
	SendSearchQuery = function(itemKey, sorts, separateOwnerItems)
		ahCalls[#ahCalls + 1] = {
			fn = "SendSearchQuery",
			argc = 3,
			itemKey = itemKey,
			sorts = sorts,
			separateOwnerItems = separateOwnerItems,
		}
		return true
	end,
	GetNumItemSearchResults = function(itemKey)
		local list = itemKey and mockItemSearchResults[itemKey.itemID]
		return list and #list or 0
	end,
	GetItemSearchResultInfo = function(itemKey, idx)
		local list = itemKey and mockItemSearchResults[itemKey.itemID]
		return list and list[idx] or nil
	end,
	GetNumCommoditySearchResults = function(itemID)
		local list = mockCommoditySearchResults[itemID]
		return list and #list or 0
	end,
	GetCommoditySearchResultInfo = function(itemID, idx)
		local list = mockCommoditySearchResults[itemID]
		return list and list[idx] or nil
	end,
	HasFullCommoditySearchResults = function() return true end,
	StartCommoditiesPurchase = function(...)
		local argc = select("#", ...)
		local itemID, qty, extra = ...
		ahCalls[#ahCalls + 1] = {
			fn = "StartCommoditiesPurchase",
			argc = argc,
			itemID = itemID,
			qty = qty,
			extra = extra,
		}
		return true
	end,
	ConfirmCommoditiesPurchase = function(...)
		local argc = select("#", ...)
		local itemID, qty, extra = ...
		ahCalls[#ahCalls + 1] = {
			fn = "ConfirmCommoditiesPurchase",
			argc = argc,
			itemID = itemID,
			qty = qty,
			extra = extra,
		}
		return true
	end,
	CancelCommoditiesPurchase = function()
		ahCalls[#ahCalls + 1] = { fn = "CancelCommoditiesPurchase", argc = 0 }
		return true
	end,
	PlaceBid = function(...)
		local argc = select("#", ...)
		local auctionID, amount = ...
		ahCalls[#ahCalls + 1] = {
			fn = "PlaceBid",
			argc = argc,
			auctionID = auctionID,
			amount = amount,
		}
		return true
	end,
	GetQuoteDurationRemaining = function()
		return 30
	end,
}

_G.MerchantMasterDB = {}

-- Mock MerchantMaster namespace with exact Pricing / Analytics / CartBuyer contracts
local snapshotRawItems = {
	[2447]  = { minBuyout = 500,   marketValue = 800,   historical = 750,   qty = 100 },
	[2770]  = { minBuyout = 8000,  marketValue = 15000, historical = 14000, qty = 200 },
	[13464] = { minBuyout = 10000, marketValue = 25000, historical = 24000, qty = 150 },
	[99001] = { minBuyout = 10,    marketValue = 5000,  historical = 5000,  qty = 50  }, -- Poor grey item
	[55002] = { minBuyout = 40000, marketValue = 90000, historical = 88000, qty = 2   }, -- Vendor deal (4g vs 8.5g vendor)
	[55004] = { minBuyout = 15000, marketValue = 30000, historical = 28000, qty = 5   }, -- Fast-selling non-commodity bag (maxStack=1)
}

local mockDemand = {
	[2447]  = { dailySold = 5,   effectiveDailySold = 5,   demandSource = "Blizz", confidence = 2 },
	[2770]  = { dailySold = 120, effectiveDailySold = 120, demandSource = "Blizz", confidence = 3 },
	[13464] = { dailySold = 40,  effectiveDailySold = 40,  demandSource = "Blizz", confidence = 3 },
	[99001] = { dailySold = 200, effectiveDailySold = 200, demandSource = "Blizz", confidence = 3 },
	[55002] = { dailySold = 0.2, effectiveDailySold = 0.2, demandSource = "TSM",   confidence = 1 },
	[55004] = { dailySold = 50,  effectiveDailySold = 50,  demandSource = "Blizz", confidence = 3 },
}

local mockRegSale = {
	[2447]  = { regionSale = 750,   soldPerDay = 5,   saleRate = 0.25 },
	[2770]  = { regionSale = 14000, soldPerDay = 120, saleRate = 0.50 },
	[13464] = { regionSale = 24000, soldPerDay = 40,  saleRate = 0.45 },
	[99001] = { regionSale = 4000,  soldPerDay = 200, saleRate = 0.10 },
	[55004] = { regionSale = 28000, soldPerDay = 50,  saleRate = 0.40 },
}

local mockDepth = {
	[13464] = {
		{ price = 10000, qty = 10 },
		{ price = 11000, qty = 5 },
		{ price = 22000, qty = 80 },
	},
}

local ns = {
	snapshotParsed = {},
	Pricing = {},
	app = {
		cartBuyer = {
			GetState = function()
				return { pendingExternal = mockCartBuyerPendingExternal, active = mockCartBuyerActive }
			end,
		},
	},
	Analytics = {
		Store = {
			Append = function()
				ledgerAppendCalls = ledgerAppendCalls + 1
			end,
		},
	},
}

function ns.DetectActiveEconomy()
	return "Forever-EU"
end

function ns.GetDB()
	return _G.MerchantMasterDB
end

-- Exact namespace: ns.QueryLocalSnapshot hydrates ns.snapshotParsed[resolvedKey]
function ns.QueryLocalSnapshot(itemID, econ)
	local key = econ or "Forever-EU"
	if not ns.snapshotParsed[key] then
		ns.snapshotParsed[key] = {
			meta = { updatedAt = 1760000500, source = "snapshot", itemCount = 5 },
			items = snapshotRawItems,
		}
	end
	local rec = ns.snapshotParsed[key].items[itemID]
	if not rec then
		local rs = mockRegSale[itemID]
		if rs and rs.regionSale and rs.regionSale > 0 then
			rec = { marketValue = rs.regionSale, historical = rs.regionSale, minBuyout = rs.regionSale, qty = 5 }
		else
			return nil, nil
		end
	end
	return rec.minBuyout or rec.marketValue, rec
end

function ns.Pricing.GetItemSnapshotDepth(itemID)
	return mockDepth[itemID]
end

function ns.Pricing.GetItemSnapshotVelocity(itemID)
	local d = mockDemand[itemID]
	if d then
		return { estDailySold = d.dailySold, obsHours = 12, confidence = d.confidence, raw7d = 50, source = "snapshot" }
	end
	local rs = mockRegSale[itemID]
	if rs and rs.soldPerDay then
		return { estDailySold = rs.soldPerDay, obsHours = 12, confidence = 2, raw7d = 20, source = "snapshot" }
	end
	return nil
end

function ns.Pricing.IsSnapshotFresh()
	return true, 300, { updatedAt = 1760000500 }
end

function ns.GetMultiSourceDemand(itemID)
	apiCounts.demand = apiCounts.demand + 1
	return mockDemand[itemID]
end

function ns.GetConservativeSaleUnitPrice(itemID, rawAHUnit)
	local rs = mockRegSale[itemID]
	if rs and rs.regionSale then
		local cap = math.floor(rs.regionSale * 1.25 + 0.5)
		if rawAHUnit > cap then
			return cap, true, "Region Sale x1.25"
		end
	end
	return rawAHUnit, false, nil
end

function ns.GetVendorSellPrice(itemID)
	if hideItemInfo[itemID] then return nil end
	local rec = mockItemInfo[itemID]
	return rec and rec[4] or nil
end

-- Load SniperEngine.lua directly
local chunk, loadErr = loadfile(mmDir .. "SniperEngine.lua")
check(chunk ~= nil, "SniperEngine.lua compiled cleanly: " .. tostring(loadErr))
local SE = chunk("MerchantMaster", ns)
check(SE == ns.SniperEngine, "ns.SniperEngine exported")
check(ns.GetForeverAuctionDeposit == SE.GetForeverAuctionDeposit, "ns.GetForeverAuctionDeposit exported on ns")
check(ns.GetDynamicAuctionCut == SE.GetDynamicAuctionCut, "ns.GetDynamicAuctionCut exported on ns")

-------------------------------------------------------------------------------
-- 1. Forever Deposit Math & Dynamic 5% / 15% AH Cut
-------------------------------------------------------------------------------

-- Verified WoW Forever ledger examples from GoldCapped/Data/AuctionDeposit.lua:
check(SE.GetForeverAuctionDeposit(1070, 1, 8, false) == 214, "Faction 8h deposit: Northern Shortsword 10s70c -> 2s14c")
check(SE.GetForeverAuctionDeposit(2262, 1, 2, false) == 113, "Faction 2h deposit: Battle Slayer 22s62c -> 1s13c")
check(SE.GetForeverAuctionDeposit(10000, 1, 24, false) == 6000, "Faction 24h deposit: 60% of 1g = 60s")
check(SE.GetForeverAuctionDeposit(50, 1, 2, false) == 100, "Forever 1s (100c) deposit floor enforced")
check(SE.GetForeverAuctionDeposit(0, 10, 8, false) == 100, "Zero vendor sell still enforces 1s (100c) floor")

-- Blackwater (Neutral) 25% / 100% / 300%
check(SE.GetForeverAuctionDeposit(1000, 1, 2, true) == 250, "Blackwater 2h deposit: 25% of 10s = 2s50c")
check(SE.GetForeverAuctionDeposit(1000, 1, 8, true) == 1000, "Blackwater 8h deposit: 100% of 10s = 10s")
check(SE.GetForeverAuctionDeposit(1000, 1, 24, true) == 3000, "Blackwater 24h deposit: 300% of 10s = 30s")
check(SE.GetForeverAuctionDeposit(500, 20, 8, false) == 2000, "Multi-unit quantity deposit scales linearly (20 * 500 * 20% = 2000c)")

-- Dynamic AH cut detection + caching per AH visit
mockNpcExists = true
mockNpcFaction = "Alliance"
mockPlayerFaction = "Alliance"
mockPlayerMapID = 1453
SE.OnEvent("AUCTION_HOUSE_SHOW")
check(SE.IsNeutralAH() == false, "Faction auctioneer detected as non-neutral")
check(near(SE.GetDynamicAuctionCut(), 0.05), "Faction AH cut is 5%")

-- Switching to Neutral NPC without AUCTION_HOUSE_SHOW keeps cached value during visit
mockNpcFaction = "Neutral"
check(SE.IsNeutralAH() == false, "Neutral state cached during single AH visit")

-- Closing & reopening AH resets cache and detects Neutral auctioneer
SE.OnEvent("AUCTION_HOUSE_CLOSED")
SE.OnEvent("AUCTION_HOUSE_SHOW")
check(SE.IsNeutralAH() == true, "Neutral NPC auctioneer detected on new AH visit")
check(near(SE.GetDynamicAuctionCut(), 0.15), "Neutral AH cut is 15%")

-- Opposing faction NPC also treated as Neutral/cross-faction
mockNpcFaction = "Horde"
SE.OnEvent("AUCTION_HOUSE_SHOW")
check(SE.IsNeutralAH() == true and near(SE.GetDynamicAuctionCut(), 0.15), "Opposing faction NPC triggers 15% cut")

-- MapID fallback when NPC unit unavailable (Booty Bay Classic = 1434, Gadgetzan Modern = 71)
mockNpcExists = false
mockNpcFaction = nil
mockPlayerMapID = 1434
SE.OnEvent("AUCTION_HOUSE_SHOW")
check(SE.IsNeutralAH() == true and near(SE.GetDynamicAuctionCut(), 0.15), "Booty Bay mapID 1434 fallback triggers 15% cut")
mockPlayerMapID = 71
SE.OnEvent("AUCTION_HOUSE_SHOW")
check(SE.IsNeutralAH() == true, "Tanaris Modern mapID 71 fallback triggers neutral")
mockPlayerMapID = 1453
SE.OnEvent("AUCTION_HOUSE_SHOW")
check(SE.IsNeutralAH() == false and near(SE.GetDynamicAuctionCut(), 0.05), "Stormwind mapID 1453 returns 5% faction cut")

-------------------------------------------------------------------------------
-- 2. Gap Sniper Shortlist & Evaluator Math
-------------------------------------------------------------------------------

-- Defaults & DB persistence (WoW Forever tuned)
local defs = SE.GetDefaults()
check(defs.gapScope == "all", "Default gapScope is 'all' (All AH items)")
check(defs.minGapPct == 15 and defs.minRoiPct == 15 and defs.minProfitCopper == 10000 and defs.maxShortlistItems == 120,
	"WoW Forever defaults match spec (15% gap, 15% ROI, 1g min profit, 120 shortlist cap)")
check(defs.minQty == 2 and defs.maxBuyShareDailyPct == 50 and defs.buyCeilingPct == 95, "Liquidity & anti-bait defaults match spec")
local settings = SE.GetSettings()
check(_G.MerchantMasterDB.sniper == settings, "Settings persisted in MerchantMasterDB.sniper")

-- BuildGapShortlist hydrates snapshotParsed via QueryLocalSnapshot(2447, econ),
-- filters Poor quality (99001) & low dailySales (55002), sorts Fast Sellers First.
-- Default scope = "all" includes BOTH commodities and non-commodity 55004 (dailySold=50).
-- Pass minProfitCopper=100 so low-value 2447 (max profit 520c) stays in sort test; default 1g prunes 2447!
local shortlistAll = SE.BuildGapShortlist({ econ = "Forever-EU", minDailySales = 1, minProfitCopper = 100, maxItems = 10 })
check(ns.snapshotParsed["Forever-EU"] ~= nil, "BuildGapShortlist hydrated ns.snapshotParsed")
check(#shortlistAll == 4, "Default scope='all' kept 3 commodities + 1 fast non-commodity (55004); got " .. #shortlistAll)
check(shortlistAll[1].itemID == 2770 and shortlistAll[2].itemID == 55004
	and shortlistAll[3].itemID == 13464 and shortlistAll[4].itemID == 2447,
	"Shortlist (scope='all') sorted Fast Sellers First (120 -> 50 -> 40 -> 5 dailySold)")

local shortlistDefaultProfit = SE.BuildGapShortlist({ econ = "Forever-EU", minDailySales = 1, maxItems = 10 })
check(#shortlistDefaultProfit == 3 and shortlistDefaultProfit[1].itemID == 2770
	and shortlistDefaultProfit[2].itemID == 55004 and shortlistDefaultProfit[3].itemID == 13464,
	"B2: Default 1g minProfitCopper pruned impossible-profit Peacebloom 2447 (max 5s20c < 1g)")

local shortlist = SE.BuildGapShortlist({ econ = "Forever-EU", gapScope = "commodities", minDailySales = 1, minProfitCopper = 100, maxItems = 10 })
check(#shortlist == 3, "Scope='commodities' filtered out grey Poor (99001), slow BoE (55002), and non-commodity bag (55004); got " .. #shortlist)
check(shortlist[1].itemID == 2770 and shortlist[2].itemID == 13464 and shortlist[3].itemID == 2447,
	"Shortlist (scope='commodities') sorted Fast Sellers First (120 -> 40 -> 5 dailySold)")

local shortlistItems = SE.BuildGapShortlist({ econ = "Forever-EU", gapScope = "items", minDailySales = 1, maxItems = 10 })
check(#shortlistItems == 1 and shortlistItems[1].itemID == 55004 and shortlistItems[1].isCommodity == false,
	"Scope='items' kept ONLY non-commodity 55004")

local cappedShortlist = SE.BuildGapShortlist({ econ = "Forever-EU", maxItems = 2 })
check(#cappedShortlist == 2 and cappedShortlist[1].itemID == 2770, "maxItems cap enforced")

-- EvaluateCommodityGap: multi-tier walk + ladder + exact math
local tiers = {
	{ unitPrice = 10000, quantity = 10 }, -- 1g x 10 = 10g
	{ unitPrice = 11000, quantity = 10 }, -- 1.1g x 10 = 11g (cumulative: 20 units, 21g, avg 10500c)
	{ unitPrice = 20000, quantity = 50 }, -- 2g wall
	{ unitPrice = 25000, quantity = 40 }, -- above wall
}
local deal = SE.EvaluateCommodityGap(13464, tiers, {
	refPrice = 24000,
	dailySold = 40,          -- 50% cap = 20 units -> exactly covers tiers 1+2!
	vendorSell = 1070,
	isNeutral = false,
	minProfitCopper = 100000,
})
check(deal ~= nil, "Valid multi-tier gap deal found")
check(deal.buyQty == 20, "Bought tiers 1+2 (20 units)")
check(deal.totalCost == 210000, "Total cost = 10*10000 + 10*11000 = 210000c")
check(near(deal.avgBuyPrice, 10500), "Average buy price = 10500c")
check(deal.relistPrice == 19999, "Relist price = nextTier(20000) - 1 = 19999c (below refPrice 24000c)")
check(deal.grossRevenue == 19999 * 20, "Gross revenue = 399980c")
check(deal.ahCut == math.floor(399980 * 0.05 + 0.5), "5% AH cut = 19999c")
check(deal.deposit == SE.GetForeverAuctionDeposit(1070, 20, 8, false), "Exact 8h Forever deposit = 4280c")
check(deal.netProfit == (399980 - 19999 - 210000 - deal.deposit), "Exact netProfit after 5% AH cut and Forever 8h deposit = 165701c")
check(near(deal.estHoursToSell, (20 / 40) * 24), "Est. Hours-to-Sell = (20/40)*24 = 12.0h")
check(near(deal.roiPct, (deal.netProfit / deal.totalCost) * 100), "Exact ROI %")
check(near(deal.gapPct, ((20000 - 10500) / 10500) * 100), "Exact Gap %")
check(#deal.ladder == 4, "Ladder contains bought tiers + wall + context")
check(deal.ladder[1].role == "buy" and deal.ladder[2].role == "buy"
	and deal.ladder[3].role == "wall" and deal.ladder[4].role == "above",
	"Ladder tier roles tagged buy / buy / wall / above")

-- High vendor-sell trap (e.g. Bottled Screams): deposit turns small gross spread negative!
local trapDeal = SE.EvaluateCommodityGap(273131, {
	{ unitPrice = 10000, quantity = 5 },  -- 1.0g x 5 = 5g
	{ unitPrice = 12500, quantity = 10 }, -- 1.25g wall (before dep: +0.94g; 8h dep at 4.8g vendorSell = 4.8g -> NET LOSS!)
}, {
	refPrice = 13000,
	dailySold = 40,
	vendorSell = 48000, -- 4.8g vendor sell -> 9600c/unit 8h faction deposit!
	isNeutral = false,
	minGapPct = 10,
	minRoiPct = 5,
	minProfitCopper = 100,
})
check(trapDeal == nil, "High-vendor-sell trap rejected after Forever 8h deposit deduction")

-- Resale cap at math.min(nextTier - 1, refPrice): fake 500g cliff capped at 12g refPrice!
local fakeCliffDeal = SE.EvaluateCommodityGap(13464, {
	{ unitPrice = 10000, quantity = 10 },
	{ unitPrice = 5000000, quantity = 5 }, -- fake 500g wall!
}, {
	refPrice = 12000,  -- real market is only 1.2g (20% gap, but after 5% cut 11400 vs 10000 -> 14% ROI < 25%)
	dailySold = 40,
	isNeutral = false,
	minRoiPct = 25,
	minProfitCopper = 1000,
})
check(fakeCliffDeal == nil, "Fake 500g cliff capped at 1.2g refPrice fails 25% ROI gate")

local cappedValidDeal = SE.EvaluateCommodityGap(13464, {
	{ unitPrice = 10000, quantity = 10 },
	{ unitPrice = 5000000, quantity = 5 },
}, {
	refPrice = 16000, -- real refPrice 1.6g caps relistPrice at 16000 (not 4999999!)
	dailySold = 40,
	isNeutral = false,
	minRoiPct = 25,
	minProfitCopper = 10000,
})
check(cappedValidDeal ~= nil and cappedValidDeal.relistPrice == 16000,
	"Resale strictly capped at refPrice=16000 when nextTier-1 exceeds refPrice")

-- Flipping Pal liquidity cap (maxBuyShareDailyPct = 50%):
-- Tier 1 has 15 units, dailySold = 20 -> cap = 10 units -> cannot clear tier 1 -> returns nil!
local illiquidDeal = SE.EvaluateCommodityGap(13464, {
	{ unitPrice = 10000, quantity = 15 },
	{ unitPrice = 20000, quantity = 50 },
}, {
	refPrice = 25000,
	dailySold = 20,
	maxBuyShareDailyPct = 50,
	minProfitCopper = 10000,
})
check(illiquidDeal == nil, "Liquidity cap (50% of 20 = 10 < 15 tier qty) prevents partial false gap")

-- Anti-bait minQty = 2: 1-unit cheap bait alone rejected
local baitDeal = SE.EvaluateCommodityGap(13464, {
	{ unitPrice = 10000, quantity = 1 },
	{ unitPrice = 250000, quantity = 50 },
}, {
	refPrice = 260000,
	dailySold = 40,
	minQty = 2,
	minProfitCopper = 1000,
})
check(baitDeal == nil, "Anti-bait minQty=2 rejects 1-unit bait listing")

-- Neutral AH 15% cut disqualifies thin margin that passes at 5% faction cut
-- Buy 10 @ 10000 (100000c), nextTier 13500 (relist 13499, gross 134990):
--   Faction 5%:  netRev = 128240 -> netProfit = 28240 (28.24% ROI >= 25% PASS)
--   Neutral 15%: netRev = 114741 -> netProfit = 14741 (14.74% ROI <  25% FAIL)
local thinTiers = {
	{ unitPrice = 10000, quantity = 10 },
	{ unitPrice = 13500, quantity = 50 },
}
local factionPass = SE.EvaluateCommodityGap(13464, thinTiers, {
	refPrice = 15000, dailySold = 40, isNeutral = false, minRoiPct = 25, minProfitCopper = 10000,
})
local neutralFail = SE.EvaluateCommodityGap(13464, thinTiers, {
	refPrice = 15000, dailySold = 40, isNeutral = true, minRoiPct = 25, minProfitCopper = 10000,
})
check(factionPass ~= nil, "Thin margin qualifies on 5% faction AH")
check(neutralFail == nil, "Same thin margin disqualified on 15% neutral AH")

-- Instant offline Snapshot Gap Preview (uses ns.Pricing.GetItemSnapshotDepth)
local snapGaps = SE.ScanSnapshotForGapDeals("Forever-EU", { minProfitCopper = 50000 })
check(#snapGaps >= 1 and snapGaps[1].itemID == 13464 and snapGaps[1].source == "Snapshot",
	"ScanSnapshotForGapDeals finds offline gap deal from snapshot depth")

-------------------------------------------------------------------------------
-- 3. Vendor Sniper (Browse Batch + Full Snapshot + Live itemLink Verification)
-------------------------------------------------------------------------------

SE.ClearVendorDeals()
local browseFlagged = SE.IngestBrowseBatch({
	{ itemID = 55001, minPrice = 30000, totalQuantity = 1, isCommodity = false }, -- 3g AH vs 5g base vendor -> +2g profit
	{ itemID = 2770,  minPrice = 8000,  totalQuantity = 50, isCommodity = true }, -- 80s AH vs 5s vendor -> NOT vendor deal
	{ itemID = 55003, minPrice = 10000, totalQuantity = 1, isCommodity = false }, -- uncached -> queued for GET_ITEM_INFO_RECEIVED
}, "Forever-EU")
check(browseFlagged == 1, "IngestBrowseBatch flagged 1 profitable vendor deal")
check(SE.browseCache[2770] ~= nil and SE.browseCache[2770].minPrice == 8000, "IngestBrowseBatch updated browseCache for shortlist")
check(requestedLoads[55003] == 1 and SE.unresolvedVendor[55003] ~= nil, "Uncached vendor candidate requested item load")

-- GET_ITEM_INFO_RECEIVED resolves uncached vendor candidate 55003
hideItemInfo[55003] = nil
SE.OnEvent("GET_ITEM_INFO_RECEIVED", 55003, true)
check(SE.unresolvedVendor[55003] == nil and SE.vendorDealsByKey["vendor:55003"] ~= nil,
	"GET_ITEM_INFO_RECEIVED resolved uncached vendor deal 55003 (+3g profit)")

-- ScanSnapshotForVendorDeals catches non-catalog BoE 55002 (4g buyout vs 8.5g vendor = +4.5g profit)
local vDeals = SE.ScanSnapshotForVendorDeals("Forever-EU", { minProfitCopper = 1000, append = true })
check(SE.vendorDealsByKey["vendor:55002"] ~= nil, "ScanSnapshotForVendorDeals caught non-catalog BoE 55002")
check(vDeals[1].itemID == 55002 and vDeals[1].profitPerUnit == 45000,
	"Vendor deals sorted descending by profitPerUnit (55002 +4.5g first)")

-- Live Check: scaled/random-suffix itemLink vendor re-verification!
-- Case A: live listing has "of the Owl" link whose vendor sell is ONLY 2g (20000c) < 3g buyout (30000c)
-- even though base itemID 55001 vendors for 5g -> MUST REJECT!
local boeDeal = SE.vendorDealsByKey["vendor:55001"]
check(boeDeal ~= nil, "BoE deal 55001 present for live verification")
mockItemSearchResults[55001] = {
	{
		auctionID = 7001,
		buyoutAmount = 30000,
		quantity = 1,
		itemLink = "|cff1eff00|Hitem:55001::::::200:0:20|h[Scaled BoE Blade of the Owl]|h|r",
	},
}
local okCheck = SE.HandleVendorAction(boeDeal)
check(okCheck == true and boeDeal.status == "checking", "Click 1 (Check) sent live item search")
SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 55001 })
check(boeDeal.status == "unavailable",
	"Live itemLink vendor check rejected lower-vendor suffix BoE (2g link vendor < 3g buyout)")

-- Case B: live listing has "of the Bear" link whose vendor sell is 6g (60000c) > 3g buyout (30000c) -> ACCEPT!
boeDeal.status = "unverified"
mockItemSearchResults[55001] = {
	{
		auctionID = 7002,
		buyoutAmount = 30000,
		quantity = 1,
		itemLink = "|cff1eff00|Hitem:55001::::::100:0:60|h[Scaled BoE Blade of the Bear]|h|r",
	},
}
check(SE.HandleVendorAction(boeDeal) == true, "Re-check sent for higher-vendor suffix BoE")
SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 55001 })
check(boeDeal.status == "ready_to_buy" and boeDeal.auctionID == 7002
	and boeDeal.vendorSell == 60000 and boeDeal.profitPerUnit == 30000,
	"Live itemLink verified 6g vendor sell and marked ready_to_buy with auctionID=7002")

-------------------------------------------------------------------------------
-- 4. WoW Forever Two-Click Purchase State Machine & Collision Guards
-------------------------------------------------------------------------------

ahCalls = {}

-- 4a. Non-commodity item Click 2 -> PlaceBid(auctionID, buyoutAmount)
local okBid = SE.HandleVendorAction(boeDeal)
check(okBid == true and boeDeal.status == "buying", "Click 2 (Buy) submitted PlaceBid")
check(#ahCalls == 1 and ahCalls[1].fn == "PlaceBid"
	and ahCalls[1].auctionID == 7002 and ahCalls[1].amount == 30000,
	"PlaceBid called with exact auctionID=7002 and buyoutAmount=30000")
SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 7002)
check(boeDeal.status == "bought" and SE.GetPurchaseState() == nil, "Item purchase completed cleanly")
check(SE.GetSessionStats().buys == 1 and SE.GetSessionStats().spent == 30000, "Session stats tracked item buy")

-- 4b. CartBuyer collision guard (B6): refuses purchase while cartBuyer.pendingExternal is non-nil
ahCalls = {}
mockCartBuyerPendingExternal = { itemID = 13464, qty = 5 }
local blocked, blockReason = SE.HandleRowAction(deal)
check(blocked == false and blockReason == "cart_buyer_busy", "B6: CartBuyer pendingExternal blocks sniper buy")
check(#ahCalls == 0, "Zero AH calls made while cartBuyer.pendingExternal is set")
mockCartBuyerPendingExternal = nil

-- 4c. Commodity 2-click happy path:
-- Click 1 -> StartCommoditiesPurchase(itemID, qty) with EXACTLY 2 args!
-- COMMODITY_PRICE_UPDATED within 5% tolerance -> awaiting_confirm
-- Click 2 -> ConfirmCommoditiesPurchase(itemID, qty) -> COMMODITY_PURCHASE_SUCCEEDED
ahCalls = {}
deal.status = "ready"
local okStart = SE.HandleRowAction(deal)
check(okStart == true and SE.GetPurchaseState().state == "quoting", "Click 1 entered quoting state")
check(#ahCalls == 1 and ahCalls[1].fn == "StartCommoditiesPurchase"
	and ahCalls[1].argc == 2 and ahCalls[1].itemID == 13464 and ahCalls[1].qty == 20,
	"StartCommoditiesPurchase called with EXACTLY 2 arguments (itemID, qty)")

-- Quote arrives within 5% tolerance (expected 210000c, maxWithTol 220500c, quoted 215000c)
SE.OnEvent("COMMODITY_PRICE_UPDATED", 10750, 215000)
local ps = SE.GetPurchaseState()
check(ps ~= nil and ps.state == "awaiting_confirm" and ps.verifiedUnitPrice == 10750 and ps.verifiedTotalPrice == 215000,
	"In-tolerance COMMODITY_PRICE_UPDATED transitions to awaiting_confirm")
check(deal.status == "awaiting_confirm", "Deal status updated to awaiting_confirm")

-- Click 2 -> ConfirmCommoditiesPurchase
local okConfirm = SE.HandleRowAction(deal)
check(okConfirm == true and SE.GetPurchaseState().state == "confirming", "Click 2 entered confirming state")
check(#ahCalls == 2 and ahCalls[2].fn == "ConfirmCommoditiesPurchase"
	and ahCalls[2].itemID == 13464 and ahCalls[2].qty == 20,
	"ConfirmCommoditiesPurchase called with exact itemID and qty")

SE.OnEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(deal.status == "bought" and SE.GetPurchaseState() == nil, "Commodity purchase completed cleanly")
check(SE.GetSessionStats().buys == 2 and SE.GetSessionStats().spent == 30000 + 215000, "Session stats tracked commodity buy")

-- 4d. Over-tolerance quote in quoting state cancels purchase cleanly
ahCalls = {}
deal.status = "ready"
check(SE.HandleRowAction(deal) == true, "Started 2nd commodity quote")
SE.OnEvent("COMMODITY_PRICE_UPDATED", 12000, 240000) -- 240000 > 220500 maxWithTol!
check(SE.GetPurchaseState() == nil, "Over-tolerance quote cleared purchase state")
check(#ahCalls == 2 and ahCalls[2].fn == "CancelCommoditiesPurchase",
	"Over-tolerance quote called CancelCommoditiesPurchase")

-- 4e. Late price jump while already in awaiting_confirm cancels purchase cleanly!
ahCalls = {}
deal.status = "ready"
check(SE.HandleRowAction(deal) == true, "Started 3rd commodity quote")
SE.OnEvent("COMMODITY_PRICE_UPDATED", 10500, 210000)
check(SE.GetPurchaseState().state == "awaiting_confirm", "Quote initially accepted")
SE.OnEvent("COMMODITY_PRICE_UPDATED", 13000, 260000) -- late jump!
check(SE.GetPurchaseState() == nil, "Late price jump in awaiting_confirm cancelled purchase")
check(#ahCalls == 2 and ahCalls[2].fn == "CancelCommoditiesPurchase",
	"Late price jump called CancelCommoditiesPurchase")

-- 4f. QUOTE_TIMEOUT (30s) cancels stuck quote
ahCalls = {}
deal.status = "ready"
check(SE.HandleRowAction(deal) == true, "Started 4th commodity quote for timeout test")
flushTimers(29)
check(SE.GetPurchaseState() ~= nil and SE.GetPurchaseState().state == "quoting", "Still quoting at 29s")
flushTimers(2) -- 31s total
check(SE.GetPurchaseState() == nil, "Quote timed out after 30s")
check(#ahCalls == 2 and ahCalls[2].fn == "CancelCommoditiesPurchase", "Timeout called CancelCommoditiesPurchase")

-------------------------------------------------------------------------------
-- 5. Secret-Value Safety, Zero OnUpdate & Zero Double-Ledger Calls
-------------------------------------------------------------------------------

-- Secret values in browse batch, commodity gap tiers, and price update event
local secretOk = pcall(function()
	SE.IngestBrowseBatch({
		SECRET_TABLE,
		{ itemID = SECRET_SENTINEL, minPrice = 100, totalQuantity = 5 },
		{ itemID = 2770, minPrice = SECRET_SENTINEL, totalQuantity = 5 },
	}, "Forever-EU")
	local secretGap = SE.EvaluateCommodityGap(13464, {
		SECRET_TABLE,
		{ unitPrice = SECRET_SENTINEL, quantity = 10 },
		{ unitPrice = 10000, quantity = SECRET_SENTINEL },
	}, { refPrice = 20000, dailySold = 40 })
	check(secretGap == nil, "Secret tiers safely yield nil without throwing")
end)
check(secretOk == true, "Secret values in browse/gap paths handled without Lua error")

-- Secret quote price safely cancels open purchase
ahCalls = {}
deal.status = "ready"
check(SE.HandleRowAction(deal) == true, "Started quote for secret price update test")
SE.OnEvent("COMMODITY_PRICE_UPDATED", SECRET_SENTINEL, SECRET_SENTINEL)
check(SE.GetPurchaseState() == nil and ahCalls[2] and ahCalls[2].fn == "CancelCommoditiesPurchase",
	"Secret COMMODITY_PRICE_UPDATED safely cancels commodity purchase")

-- Dedicated event frame has OnEvent and ZERO OnUpdate scripts
check(SE.eventFrame ~= nil and #createdFrames == 1, "Dedicated event frame created")
check(type(SE.eventFrame:GetScript("OnEvent")) == "function", "Dedicated event frame has OnEvent handler")
check(SE.eventFrame:GetScript("OnUpdate") == nil, "Zero OnUpdate scripts attached to event frame")

-- Double-ledger guard: Analytics.Store.Append must NEVER be called by SniperEngine
check(ledgerAppendCalls == 0, "Analytics.Store.Append called 0 times (no double-ledger)")

-------------------------------------------------------------------------------
-- 6. Review Findings Regressions (#1 MarketScan/Non-Commodity, #2 Watchdogs, #3 Include Commodities)
-------------------------------------------------------------------------------

-- 6a. Finding #1a: BuildGapShortlist skipped non-commodity bag 55004 (maxStack == 1)
local found55004 = false
for i = 1, #shortlist do
	if shortlist[i].itemID == 55004 then found55004 = true end
end
check(not found55004, "BuildGapShortlist skips non-commodity items (55004 with maxStack=1)")

-- 6b. Finding #1b: Direct fallback live Gap Scan advances immediately on ITEM_SEARCH_RESULTS_UPDATED
ahCalls = {}
SE.OnEvent("AUCTION_HOUSE_SHOW")
local okDirectScan = SE.StartGapScan({ econ = "Forever-EU", gapScope = "commodities", minDailySales = 1, maxItems = 2 })
check(okDirectScan == true and SE.scan.active == true, "Direct fallback StartGapScan started")
local firstAwaiting = SE.scan.awaitingItemID
check(firstAwaiting == 2770, "Direct scan awaiting first shortlisted item (2770)")
SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 2770 })
check(SE.scan.scanned == 1 and SE.scan.awaitingItemID == 13464,
	"ITEM_SEARCH_RESULTS_UPDATED immediately advanced live Gap Scan without 10s stall")
SE.StopGapScan("test done")
check(SE.scan.active == false, "Direct fallback StopGapScan stopped scan")

-- 6c. Finding #1c: MarketScan.StartSniperQueue / CancelSniperQueue / CheckItemLive routing + cartBuyer.active guard
local msCalls = { start = 0, cancel = 0, check = 0, lastItems = nil, lastOnResult = nil, lastCheckOnResult = nil }
ns.MarketScan = {
	StartSniperQueue = function(items, onResult, opts)
		msCalls.start = msCalls.start + 1
		msCalls.lastItems = items
		msCalls.lastOnResult = onResult
		msCalls.lastOpts = opts
		return true, #items
	end,
	CancelSniperQueue = function()
		msCalls.cancel = msCalls.cancel + 1
	end,
	CheckItemLive = function(itemKey, onResult)
		msCalls.check = msCalls.check + 1
		msCalls.lastCheckKey = itemKey
		msCalls.lastCheckOnResult = onResult
		return true
	end,
}

-- cartBuyer.active == true blocks StartGapScan and StartVendorCheck
mockCartBuyerActive = true
local cbScanOk, cbScanErr = SE.StartGapScan({ econ = "Forever-EU" })
check(cbScanOk == false and cbScanErr == "cart_buyer_busy" and msCalls.start == 0,
	"cartBuyer.active blocks StartGapScan")
boeDeal.status = "unverified"
local cbCheckOk, cbCheckErr = SE.StartVendorCheck(boeDeal)
check(cbCheckOk == false and cbCheckErr == "cart_buyer_busy" and msCalls.check == 0,
	"cartBuyer.active blocks StartVendorCheck")
mockCartBuyerActive = false

-- StartGapScan routes through ns.MarketScan.StartSniperQueue and consumes onResult
SE.ClearGapDeals()
local okMsScan = SE.StartGapScan({ econ = "Forever-EU", minProfitCopper = 50000 })
check(okMsScan == true and msCalls.start == 1 and SE.scan.usingMarketScan == true,
	"StartGapScan routed through ns.MarketScan.StartSniperQueue")
msCalls.lastOnResult({
	itemID = 13464,
	isCommodity = true,
	whole = false,
	failed = false,
	rawRows = {
		{ unitPrice = 10000, quantity = 10, competitorQty = 10 },
		{ unitPrice = 22000, quantity = 50, competitorQty = 50 },
	},
})
check(SE.scan.scanned == 1 and SE.scan.dealsFound == 1 and SE.gapDealsByKey["gap:13464"] ~= nil,
	"MarketScan onResult callback evaluated commodity gap deal")
SE.StopGapScan("user stop")
check(msCalls.cancel == 1 and SE.scan.active == false, "StopGapScan invoked ns.MarketScan.CancelSniperQueue")

-- StartVendorCheck routes through ns.MarketScan.CheckItemLive and verifies live itemLink
boeDeal.status = "unverified"
local okMsCheck = SE.StartVendorCheck(boeDeal)
check(okMsCheck == true and msCalls.check == 1 and SE.pendingCheck.usingMarketScan == true,
	"StartVendorCheck routed through ns.MarketScan.CheckItemLive")
msCalls.lastCheckOnResult({
	itemID = 55001,
	isCommodity = false,
	whole = true,
	failed = false,
	rawRows = {
		{
			auctionID = 8001,
			buyoutAmount = 30000,
			quantity = 1,
			itemLink = "|cff1eff00|Hitem:55001::::::100:0:60|h[Scaled BoE Blade of the Bear]|h|r",
			containsOwnerItem = false,
		},
	},
})
check(boeDeal.status == "ready_to_buy" and boeDeal.auctionID == 8001 and boeDeal.vendorSell == 60000,
	"MarketScan.CheckItemLive callback verified live itemLink and marked ready_to_buy")
ns.MarketScan = nil

-- 6d. Finding #2: Watchdog timeouts on confirming (30s) and buying/PlaceBid (15s)
ahCalls = {}
deal.status = "ready"
check(SE.HandleRowAction(deal) == true, "Started commodity buy for confirming watchdog test")
SE.OnEvent("COMMODITY_PRICE_UPDATED", 10500, 210000)
check(SE.HandleRowAction(deal) == true and SE.GetPurchaseState().state == "confirming",
	"Entered confirming state for watchdog test")
flushTimers(29)
check(SE.GetPurchaseState() ~= nil and SE.GetPurchaseState().state == "confirming",
	"Still confirming at 29s")
flushTimers(2) -- 31s total (> QUOTE_TIMEOUT 30s)
check(SE.GetPurchaseState() == nil and deal.status == "ready",
	"Confirming watchdog cleared wedged SE.purchase after 30s and reset deal.status")

-- PlaceBid buying watchdog (15s) when auction is sniped and AUCTION_HOUSE_PURCHASE_COMPLETED never fires
ahCalls = {}
boeDeal.verifiedAt = mockNow
boeDeal.status = "ready_to_buy"
check(SE.HandleVendorAction(boeDeal) == true and SE.GetPurchaseState().state == "buying",
	"Entered buying (PlaceBid) state for 15s watchdog test")
flushTimers(14)
check(SE.GetPurchaseState() ~= nil and SE.GetPurchaseState().state == "buying",
	"Still buying at 14s")
flushTimers(2) -- 16s total (> BUY_WATCHDOG_TIMEOUT 15s)
check(SE.GetPurchaseState() == nil and boeDeal.status == "unverified" and boeDeal.verifiedAt == nil,
	"PlaceBid watchdog cleared wedged SE.purchase after 15s and reset deal to unverified")

-- 6e. Finding #3: Vendor Sniper Include Commodities inferred from maxStack on Snapshot & Browse rows
snapshotRawItems[55005] = { minBuyout = 2000, marketValue = 6000, historical = 6000, qty = 10 } -- 20s AH vs 50s vendor, maxStack=20
SE.ClearVendorDeals()
SE.SetOption("vendorIncludeCommodities", false)
SE.ScanSnapshotForVendorDeals("Forever-EU", { minProfitCopper = 1000 })
check(SE.vendorDealsByKey["vendor:55005"] == nil,
	"Snapshot vendor scan excluded stackable commodity (maxStack=20) when vendorIncludeCommodities=false")
check(SE.vendorDealsByKey["vendor:55002"] ~= nil and SE.vendorDealsByKey["vendor:55002"].isCommodity == false,
	"Snapshot vendor scan kept non-commodity BoE (maxStack=1) with boolean isCommodity=false")

-- Browse row without explicit isCommodity field also infers commodity from maxStack
local browseCommExcluded = SE.IngestBrowseBatch({
	{ itemID = 55005, minPrice = 2000, totalQuantity = 10 }, -- no isCommodity field!
}, "Forever-EU")
check(browseCommExcluded == 0 and SE.vendorDealsByKey["vendor:55005"] == nil,
	"Browse vendor scan inferred commodity from maxStack=20 and excluded when vendorIncludeCommodities=false")

SE.SetOption("vendorIncludeCommodities", true)
local browseCommIncluded = SE.IngestBrowseBatch({
	{ itemID = 55005, minPrice = 2000, totalQuantity = 10 },
}, "Forever-EU")
check(browseCommIncluded == 1 and SE.vendorDealsByKey["vendor:55005"] ~= nil
	and SE.vendorDealsByKey["vendor:55005"].isCommodity == true,
	"Browse vendor scan included commodity when vendorIncludeCommodities=true and tagged boolean isCommodity=true")

-------------------------------------------------------------------------------
-- 7. ALL-ITEMS 2-Stage Gap Sniper (Scope, Browse->Drill, Equipment Evaluator & Sequential PlaceBid)
-------------------------------------------------------------------------------

-- 7a. gapScope option validation & persistence
check(SE.SetOption("gapScope", "commodities") == true and SE.GetSettings().gapScope == "commodities",
	"SetOption persists gapScope='commodities'")
check(SE.SetOption("gapScope", "items") == true and SE.GetSettings().gapScope == "items",
	"SetOption persists gapScope='items'")
check(SE.SetOption("gapScope", "invalid_scope") == false and SE.GetSettings().gapScope == "items",
	"SetOption rejects invalid gapScope value")
check(SE.SetOption("gapScope", "all") == true and SE.GetSettings().gapScope == "all",
	"SetOption restores gapScope='all'")

-- Add synthetic BoE epic + overpriced equipment to mock data for All-Items testing
mockItemInfo[55010] = { "Teebu's Blazing Longsword", "|cffa335ee|Hitem:55010|h[Teebu's Blazing Longsword]|h|r", 4, 150000, 1 }
mockItemInfo[55011] = { "Overpriced Epic Helm", "|cffa335ee|Hitem:55011|h[Overpriced Epic Helm]|h|r", 4, 100000, 1 }
mockDemand[55010] = { dailySold = 6, effectiveDailySold = 6, demandSource = "TSM", confidence = 2 }
mockDemand[55011] = { dailySold = 6, effectiveDailySold = 6, demandSource = "TSM", confidence = 2 }
mockRegSale[55010] = { regionSale = 5000000, soldPerDay = 6, saleRate = 0.25 } -- 500g ref
mockRegSale[55011] = { regionSale = 1000000, soldPerDay = 6, saleRate = 0.25 } -- 100g ref

-- 7b. EvaluateItemGap: multi-listing equipment price ladder, owner/secret filtering, exact math
local equipRows = {
	SECRET_TABLE,
	{ auctionID = SECRET_SENTINEL, buyoutAmount = 100000, quantity = 1 },
	{ auctionID = 9000, buyoutAmount = 1000000, quantity = 1, containsOwnerItem = true }, -- own auction skipped!
	-- Unsorted order on purpose to verify ascending unit-price sort:
	{ auctionID = 9004, buyoutAmount = 4500000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- 450g wall
	{ auctionID = 9002, buyoutAmount = 2000000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- 200g (tier 1b)
	{ auctionID = 9005, buyoutAmount = 6000000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- 600g above wall
	{ auctionID = 9003, buyoutAmount = 2400000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- 240g (tier 2)
	{ auctionID = 9001, buyoutAmount = 2000000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- 200g (tier 1a)
}
local equipDeal = SE.EvaluateItemGap(55010, equipRows, {
	refPrice = 5000000,       -- 500g
	dailySold = 6,            -- 50% cap = 3 units -> covers all 3 cheap listings (9001, 9002, 9003)!
	vendorSell = 150000,      -- 15g
	maxSpend = 10000000,      -- 1000g
	isNeutral = false,
	minProfitCopper = 100000,
})
check(equipDeal ~= nil, "EvaluateItemGap found multi-listing equipment deal")
check(equipDeal.kind == "item" and equipDeal.isCommodity == false, "Equipment deal tagged kind='item' and isCommodity=false")
check(equipDeal.buyQty == 3 and equipDeal.listingCount == 3 and equipDeal.remainingListings == 3,
	"Equipment deal covers 3 units across 3 cheap listings")
check(#equipDeal.buyQueue == 3
	and equipDeal.buyQueue[1].auctionID == 9001
	and equipDeal.buyQueue[2].auctionID == 9002
	and equipDeal.buyQueue[3].auctionID == 9003,
	"buyQueue sorted ascending by unit price / auctionID (9001 -> 9002 -> 9003)")
check(equipDeal.totalCost == 6400000, "Total cost = 200g + 200g + 240g = 640g (6400000c)")
check(near(equipDeal.avgBuyPrice, 6400000 / 3), "Exact average buy price across 3 equipment listings")
check(equipDeal.nextTierPrice == 4500000 and equipDeal.relistPrice == 4499999,
	"Relist price = min(nextTier(450g) - 1, refPrice(500g)) = 4499999c")
local eqGross = 4499999 * 3
local eqCut = math.floor(eqGross * 0.05 + 0.5)
local eqDep = SE.GetForeverAuctionDeposit(150000, 3, 8, false)
check(equipDeal.deposit == eqDep, "Exact 8h Forever deposit for 3 equipment units")
check(equipDeal.netProfit == (eqGross - eqCut - 6400000 - eqDep), "Exact netProfit after 5% AH cut and 8h deposit")
check(near(equipDeal.roiPct, ((eqGross - eqCut - 6400000 - eqDep) / 6400000) * 100), "Exact roiPct after 5% AH cut and 8h deposit")
check(near(equipDeal.estHoursToSell, (3 / 6) * 24), "Est. Hours-to-Sell = (3/6)*24 = 12.0h")
check(equipDeal.ladder ~= nil and #equipDeal.ladder == 4, "Equipment ladder has 4 tiers (2 buy + 1 wall + 1 above)")
check(equipDeal.ladder[1].role == "buy" and equipDeal.ladder[1].quantity == 2
	and equipDeal.ladder[2].role == "buy" and equipDeal.ladder[2].quantity == 1
	and equipDeal.ladder[3].role == "wall" and equipDeal.ladder[3].unitPrice == 4500000
	and equipDeal.ladder[4].role == "above",
	"Equipment Price Ladder matches EvaluateCommodityGap shape (buy/buy/wall/above)")

-- Deposit trap test: thin equipment flip whose gross-minus-cut profit is positive
-- MUST be rejected once 8h Forever deposit is deducted.
local itemDepTrap = SE.EvaluateItemGap(55010, {
	{ auctionID = 9051, buyoutAmount = 1000000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- 100g
	{ auctionID = 9052, buyoutAmount = 1250000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- 125g wall
}, {
	refPrice = 1500000,
	dailySold = 4,
	vendorSell = 1000000, -- 100g vendor sell -> 20g 8h faction deposit wipes out ~18.75g pre-deposit gain!
	maxSpend = 5000000,
	isNeutral = false,
	minGapPct = 10,
	minRoiPct = 1,
	minProfitCopper = 10000,
})
check(itemDepTrap == nil, "EvaluateItemGap rejects equipment deposit trap (netProfit < minProfitCopper after 8h deposit)")

-- Single-listing BoE equipment succeeds even though settings.minQty == 2 (anti-bait minQty=2 is commodities-only!)
local singleBoeDeal = SE.EvaluateItemGap(55010, {
	{ auctionID = 9101, buyoutAmount = 2000000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- 1 cheap BoE @ 200g
	{ auctionID = 9102, buyoutAmount = 4500000, quantity = 1, itemLink = mockItemInfo[55010][2] }, -- wall @ 450g
}, {
	refPrice = 5000000,
	dailySold = 1, -- 1/day at 50% allows 1 unit for BoE equipment
	maxSpend = 5000000,
	isNeutral = false,
	minProfitCopper = 100000,
})
check(singleBoeDeal ~= nil and singleBoeDeal.buyQty == 1 and singleBoeDeal.listingCount == 1,
	"Single cheap BoE listing (qty=1) passes EvaluateItemGap even when commodity minQty=2")

-- Neutral 15% cut disqualifies thin equipment flip that passes at 5% faction cut
local thinEquipRows = {
	{ auctionID = 9201, buyoutAmount = 1000000, quantity = 1 }, -- 100g
	{ auctionID = 9202, buyoutAmount = 1350000, quantity = 1 }, -- 135g wall
}
check(SE.EvaluateItemGap(55010, thinEquipRows, {
	refPrice = 1500000, dailySold = 4, isNeutral = false, minRoiPct = 25, minProfitCopper = 50000,
}) ~= nil, "Thin equipment flip passes on 5% faction AH")
check(SE.EvaluateItemGap(55010, thinEquipRows, {
	refPrice = 1500000, dailySold = 4, isNeutral = true, minRoiPct = 25, minProfitCopper = 50000,
}) == nil, "Same thin equipment flip disqualified on 15% neutral AH")

-- 7c. Multi-Listing Equipment Purchase (HandleRowAction -> sequential PlaceBid until buyQueue empty)
ahCalls = {}
SE.OnEvent("AUCTION_HOUSE_SHOW")

-- CartBuyer active guard blocks equipment gap buy
mockCartBuyerActive = true
local eqBlocked, eqBlockReason = SE.HandleRowAction(equipDeal)
check(eqBlocked == false and eqBlockReason == "cart_buyer_busy" and #ahCalls == 0,
	"isCartBuyerActive() blocks equipment gap PlaceBid")
mockCartBuyerActive = false

local buysBefore = SE.GetSessionStats().buys
-- Buy listing #1 (9001 @ 200g)
check(SE.HandleRowAction(equipDeal) == true and equipDeal.status == "buying",
	"Click 1 on equipment deal started PlaceBid for buyQueue[1]")
check(#ahCalls == 1 and ahCalls[1].fn == "PlaceBid"
	and ahCalls[1].auctionID == 9001 and ahCalls[1].amount == 2000000,
	"PlaceBid #1 called with auctionID=9001, buyout=2000000")
SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9001)
check(equipDeal.status == "ready" and #equipDeal.buyQueue == 2
	and equipDeal.listingCount == 2 and equipDeal.remainingListings == 2
	and equipDeal.totalListings == 3 and equipDeal.boughtListings == 1
	and equipDeal.buyQueue[1].auctionID == 9002,
	"Purchase #1 popped buyQueue[1], tracked boughtListings=1 / totalListings=3, kept status='ready'")
-- Verify MEDIUM #4 recalculated remaining economics for 2 remaining lots (200g + 240g = 440g, avg 220g)
local rem2Gross = 4499999 * 2
local rem2Cut = math.floor(rem2Gross * 0.05 + 0.5)
local rem2Dep = SE.GetForeverAuctionDeposit(150000, 2, 8, false)
local rem2Net = rem2Gross - rem2Cut - 4400000 - rem2Dep
check(equipDeal.buyQty == 2 and equipDeal.totalCost == 4400000 and near(equipDeal.avgBuyPrice, 2200000),
	"Purchase #1 recalculated remaining buyQty=2, totalCost=440g, avgBuyPrice=220g")
check(equipDeal.grossRevenue == rem2Gross and equipDeal.ahCut == rem2Cut and equipDeal.netProfit == rem2Net,
	"Purchase #1 recalculated remaining grossRevenue, ahCut, and netProfit")
check(equipDeal.deposit == rem2Dep,
	"Purchase #1 recalculated remaining Forever deposit for 2 lots")
check(near(equipDeal.roiPct, (rem2Net / 4400000) * 100)
	and near(equipDeal.gapPct, ((4500000 - 2200000) / 2200000) * 100)
	and near(equipDeal.estHoursToSell, (2 / 6) * 24),
	"Purchase #1 recalculated remaining roiPct, gapPct, and estHoursToSell")

-- Buy listing #2 (9002 @ 200g)
check(SE.HandleRowAction(equipDeal) == true and equipDeal.status == "buying",
	"Click 2 on equipment deal started PlaceBid for buyQueue[1] (9002)")
check(#ahCalls == 2 and ahCalls[2].fn == "PlaceBid"
	and ahCalls[2].auctionID == 9002 and ahCalls[2].amount == 2000000,
	"PlaceBid #2 called with auctionID=9002, buyout=2000000")
SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9002)
check(equipDeal.status == "ready" and #equipDeal.buyQueue == 1
	and equipDeal.listingCount == 1 and equipDeal.remainingListings == 1
	and equipDeal.totalListings == 3 and equipDeal.boughtListings == 2
	and equipDeal.buyQueue[1].auctionID == 9003,
	"Purchase #2 popped buyQueue[1], tracked boughtListings=2 / totalListings=3, kept status='ready'")
local rem1Gross = 4499999
local rem1Cut = math.floor(rem1Gross * 0.05 + 0.5)
local rem1Dep = SE.GetForeverAuctionDeposit(150000, 1, 8, false)
local rem1Net = rem1Gross - rem1Cut - 2400000 - rem1Dep
check(near(equipDeal.avgBuyPrice, 2400000) and equipDeal.netProfit == rem1Net
	and near(equipDeal.estHoursToSell, (1 / 6) * 24),
	"Purchase #2 recalculated exact single-lot remaining avgBuyPrice=240g, netProfit, estHoursToSell")

-- Buy listing #3 (9003 @ 240g) -> completes and marks status='bought'
check(SE.HandleRowAction(equipDeal) == true and equipDeal.status == "buying",
	"Click 3 started PlaceBid for final listing 9003")
SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9003)
check(equipDeal.status == "bought" and #equipDeal.buyQueue == 0
	and equipDeal.listingCount == 0 and equipDeal.remainingListings == 0,
	"Final purchase emptied buyQueue and transitioned equipment deal to status='bought'")
check(SE.GetSessionStats().buys == buysBefore + 3, "Session stats counted all 3 sequential equipment buys")

-- 7d. True 2-Stage Live Sweep: Stage 1 (Browse ALL AH via EnsureBrowseRunning) -> OnBrowseScanComplete -> Stage 2 (Drill ONLY hits)
local twoStageCalls = { browse = 0, cancelBrowse = 0, startQueue = 0, cancelQueue = 0, queued = nil, onResult = nil }
local mockBrowseActive = false
ns.MarketScan = {
	GetState = function()
		return { active = mockBrowseActive }
	end,
	EnsureBrowseRunning = function()
		twoStageCalls.browse = twoStageCalls.browse + 1
		if mockBrowseActive then
			return true, "already_active"
		end
		mockBrowseActive = true
		return true
	end,
	CancelBrowseScan = function()
		twoStageCalls.cancelBrowse = twoStageCalls.cancelBrowse + 1
		mockBrowseActive = false
	end,
	StartSniperQueue = function(items, onResult, opts)
		twoStageCalls.startQueue = twoStageCalls.startQueue + 1
		twoStageCalls.queued = items
		twoStageCalls.onResult = onResult
		return true, #items
	end,
	CancelSniperQueue = function()
		twoStageCalls.cancelQueue = twoStageCalls.cancelQueue + 1
	end,
}

SE.ClearGapDeals()
SE.scan.lastBrowseAt = nil
mockBrowseActive = false
local okStage1 = SE.StartGapScan({ econ = "Forever-EU", gapScope = "all", maxSpend = 10000000, minProfitCopper = 50000 })
check(okStage1 == true and SE.scan.active == true and SE.scan.phase == "browse" and SE.scan.awaitingBrowse == true,
	"StartGapScan entered Stage 1 (phase='browse', awaitingBrowse=true)")
check(twoStageCalls.browse == 1 and twoStageCalls.startQueue == 0,
	"Stage 1 triggered full AH Browse sweep via MarketScan.EnsureBrowseRunning before Stage 2")

-- Feed fresh Browse rows: cheap epic 55010 (200g vs 500g ref = 40% HIT) + overpriced 55011 (120g vs 100g ref = 120% SKIP)
SE.IngestBrowseBatch({
	{ itemID = 55010, minPrice = 2000000, totalQuantity = 4, quality = 4, isCommodity = false },
	{ itemID = 55011, minPrice = 1200000, totalQuantity = 2, quality = 4, isCommodity = false },
}, "Forever-EU")
check(SE.scan.browseSeen == 2 and SE.GetScanProgress().phase == "browse",
	"IngestBrowseBatch tracked browseSeen during Stage 1")

-- Browse completes -> automatically transitions to Stage 2 drilling ONLY live browse hits from this sweep!
mockBrowseActive = false
SE.OnBrowseScanComplete("Forever-EU", false)
check(SE.scan.awaitingBrowse == false and SE.scan.phase == "drill" and SE.scan.active == true,
	"OnBrowseScanComplete cleared awaitingBrowse and transitioned to Stage 2 (phase='drill')")
check(twoStageCalls.startQueue == 1 and twoStageCalls.queued ~= nil,
	"Stage 2 started MarketScan.StartSniperQueue on browse hits")
check(#twoStageCalls.queued == 1,
	"HIGH #1B: Complete Stage 1 -> Stage 2 drilled ONLY the 1 live browse hit (zero ghost Snapshot/stale items); got " .. #twoStageCalls.queued)

local queued55010, queued55011 = false, false
for i = 1, #twoStageCalls.queued do
	local q = twoStageCalls.queued[i]
	local qid = type(q) == "table" and q.itemID or q
	if qid == 55010 then queued55010 = true end
	if qid == 55011 then queued55011 = true end
end
check(queued55010 == true and queued55011 == false,
	"Stage 2 queued cheap epic hit 55010 and excluded overpriced 55011")

-- Deliver non-commodity rawRows via MarketScan queue callback -> evaluates via EvaluateItemGap!
twoStageCalls.onResult({
	itemID = 55010,
	isCommodity = false,
	whole = true,
	failed = false,
	rawRows = {
		{ auctionID = 9501, buyoutAmount = 2000000, quantity = 1, itemLink = mockItemInfo[55010][2] },
		{ auctionID = 9502, buyoutAmount = 4600000, quantity = 1, itemLink = mockItemInfo[55010][2] },
	},
})
check(SE.gapDealsByKey["gap:55010"] ~= nil and SE.gapDealsByKey["gap:55010"].kind == "item"
	and SE.gapDealsByKey["gap:55010"].listingCount == 1,
	"MarketScan queue callback evaluated non-commodity rawRows via EvaluateItemGap")

SE.StopGapScan("done stage2")
check(SE.scan.active == false and SE.scan.phase == "idle" and SE.scan.awaitingBrowse == false,
	"StopGapScan cleanly cleared phase='idle' and awaitingBrowse=false")

-- Fresh browse (< 60s ago) jumps straight to Stage 2 without re-running Stage 1 Browse (forceRedrill=true to bypass M2 cache)
mockNow = mockNow + 20 -- only 20s since lastBrowseAt (< 60s TTL)
local okFreshJump = SE.StartGapScan({ econ = "Forever-EU", gapScope = "items", forceRedrill = true })
check(okFreshJump == true and SE.scan.phase == "drill" and SE.scan.awaitingBrowse == false
	and twoStageCalls.browse == 1 and twoStageCalls.startQueue == 2 and #twoStageCalls.queued == 1,
	"StartGapScan skipped Stage 1 when browse swept < 60s ago and drilled only fresh browse hits")
SE.StopGapScan("done fresh")

-- forceBrowse=true forces Stage 1 even when < 60s ago; StopGapScan calls MarketScan.CancelBrowseScan
local okForceBrowse = SE.StartGapScan({ econ = "Forever-EU", forceBrowse = true })
check(okForceBrowse == true and SE.scan.phase == "browse" and SE.scan.awaitingBrowse == true
	and twoStageCalls.browse == 2,
	"forceBrowse=true ran Stage 1 even when browse was < 60s old")
SE.StopGapScan("cancel browse")
check(SE.scan.active == false and SE.scan.phase == "idle" and SE.scan.awaitingBrowse == false
	and twoStageCalls.cancelBrowse == 1,
	"StopGapScan during Stage 1 cleared awaitingBrowse, phase='idle', and called MarketScan.CancelBrowseScan")

-- HIGH #1C: AUCTION_HOUSE_BROWSE_FAILURE and AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED unwedge Stage 1 cleanly
check(SE.StartGapScan({ econ = "Forever-EU", forceBrowse = true }) == true and SE.scan.awaitingBrowse == true,
	"Started Stage 1 for AUCTION_HOUSE_BROWSE_FAILURE test")
SE.OnEvent("AUCTION_HOUSE_BROWSE_FAILURE")
check(SE.scan.active == false and SE.scan.phase == "idle" and SE.scan.awaitingBrowse == false,
	"HIGH #1C: AUCTION_HOUSE_BROWSE_FAILURE cleanly stopped Stage 1 without wedging")

check(SE.StartGapScan({ econ = "Forever-EU", forceBrowse = true }) == true and SE.scan.awaitingBrowse == true,
	"Started Stage 1 for AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED test")
SE.OnEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
check(SE.scan.active == false and SE.scan.phase == "idle" and SE.scan.awaitingBrowse == false,
	"HIGH #1C: AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED cleanly stopped Stage 1 without wedging")

-- skipBrowse=true jumps straight to Stage 2 even after browse becomes stale (> 60s)
mockNow = mockNow + 120
local okSkipBrowse = SE.StartGapScan({ econ = "Forever-EU", skipBrowse = true, gapScope = "items" })
check(okSkipBrowse == true and SE.scan.phase == "drill" and SE.scan.awaitingBrowse == false
	and twoStageCalls.browse == 4 and twoStageCalls.startQueue == 3,
	"skipBrowse=true jumped straight to Stage 2 even when browse was stale (> 60s)")
SE.StopGapScan("done skip")

-- 7e. Direct ITEM_SEARCH_RESULTS_UPDATED fallback evaluates equipment rawRows via EvaluateItemGap
ns.MarketScan = nil
SE.ClearGapDeals()
SE.IngestBrowseBatch({
	{ itemID = 55010, minPrice = 2100000, totalQuantity = 3, quality = 4, isCommodity = false },
}, "Forever-EU")
mockItemSearchResults[55010] = {
	{ auctionID = 9601, buyoutAmount = 2100000, quantity = 1, itemLink = mockItemInfo[55010][2] },
	{ auctionID = 9602, buyoutAmount = 4800000, quantity = 1, itemLink = mockItemInfo[55010][2] },
}
local okDirectItem = SE.StartGapScan({ econ = "Forever-EU", gapScope = "items", maxSpend = 10000000, minProfitCopper = 50000 })
check(okDirectItem == true and SE.scan.phase == "drill", "Direct fallback started Stage 2 for scope='items'")
-- Step until awaitingItemID == 55010
local guardStep = 0
while SE.scan.active and SE.scan.awaitingItemID ~= 55010 and guardStep < 10 do
	guardStep = guardStep + 1
	SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", SE.scan.awaitingItemKey or { itemID = SE.scan.awaitingItemID })
end
check(SE.scan.awaitingItemID == 55010, "Direct fallback awaiting item 55010")
SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 55010 })
check(SE.gapDealsByKey["gap:55010"] ~= nil and SE.gapDealsByKey["gap:55010"].kind == "item"
	and SE.gapDealsByKey["gap:55010"].buyQueue[1].auctionID == 9601,
	"Direct ITEM_SEARCH_RESULTS_UPDATED fallback evaluated equipment via EvaluateItemGap")
SE.StopGapScan("done direct item")

-------------------------------------------------------------------------------
-- 8. Review v2 & Forever Speed Regressions (HIGH #1-#3, MEDIUM #4, Pre-Filter & Priority Sort)
-------------------------------------------------------------------------------

-- 8a. HIGH #1A: Multi-variant itemKey BoEs never overwrite each other in SE.browseCache / shortlist
mockDemand[55001] = { dailySold = 4, effectiveDailySold = 4, demandSource = "TSM", confidence = 2 }
mockRegSale[55001] = { regionSale = 1000000, soldPerDay = 4, saleRate = 0.25 } -- 100g ref
local keyBear = { itemID = 55001, itemLevel = 60, itemSuffix = 100, battlePetSpeciesID = 0 }
local keyOwl = { itemID = 55001, itemLevel = 60, itemSuffix = 200, battlePetSpeciesID = 0 }
local variantStart = mockNow + 50
mockNow = variantStart
SE.IngestBrowseBatch({
	{ itemID = 55001, itemKey = keyBear, minPrice = 200000, totalQuantity = 2, quality = 2, isCommodity = false },  -- 20g cheap Bear (qty=2 cliff possible)!
	{ itemID = 55001, itemKey = keyOwl,  minPrice = 1500000, totalQuantity = 2, quality = 2, isCommodity = false }, -- 150g overpriced Owl!
}, "Forever-EU")
check(SE.browseCache["55001:60:100:0"] ~= nil and SE.browseCache["55001:60:100:0"].minPrice == 200000,
	"HIGH #1A: Bear variant preserved at key '55001:60:100:0' (20g)")
check(SE.browseCache["55001:60:200:0"] ~= nil and SE.browseCache["55001:60:200:0"].minPrice == 1500000,
	"HIGH #1A: Owl variant stored separately at key '55001:60:200:0' (150g)")
local variantList = SE.BuildGapShortlist({
	econ = "Forever-EU", gapScope = "items", browseOnly = true, minUpdatedAt = variantStart,
})
check(#variantList == 1 and variantList[1].itemID == 55001
	and variantList[1].itemKey and variantList[1].itemKey.itemSuffix == 100,
	"HIGH #1A: Shortlist preserved cheap Bear variant (suffix=100) despite expensive Owl variant (suffix=200)")

-- 8b. HIGH #2: Equipment liquidity cap (<1/day rare BoE & odd dailySold=3) + opts.minQty isolation
local rareBoeDeal = SE.EvaluateItemGap(55010, {
	{ auctionID = 9701, buyoutAmount = 2000000, quantity = 1, itemLink = mockItemInfo[55010][2] },
	{ auctionID = 9702, buyoutAmount = 4500000, quantity = 1, itemLink = mockItemInfo[55010][2] },
}, {
	refPrice = 5000000,
	dailySold = 0.2, -- rare <1/day BoE at 50% -> max(1, floor(0.1+0.5)) = 1 lot allowed!
	minQty = 2,      -- commodity minQty=2 must NOT leak into EvaluateItemGap!
	maxSpend = 5000000,
	isNeutral = false,
	minProfitCopper = 10000,
})
check(rareBoeDeal ~= nil and rareBoeDeal.buyQty == 1,
	"HIGH #2: <1/day rare BoE allowed (liqCap >= 1) and commodity opts.minQty=2 ignored by EvaluateItemGap")

local oddDailyDeal = SE.EvaluateItemGap(55010, {
	{ auctionID = 9711, buyoutAmount = 1800000, quantity = 1, itemLink = mockItemInfo[55010][2] },
	{ auctionID = 9712, buyoutAmount = 1900000, quantity = 1, itemLink = mockItemInfo[55010][2] },
	{ auctionID = 9713, buyoutAmount = 4500000, quantity = 1, itemLink = mockItemInfo[55010][2] },
}, {
	refPrice = 5000000,
	dailySold = 3, -- 50% of 3 = 1.5 -> max(1, floor(1.5+0.5)) = 2 lots (matches UI_Sniper!)
	maxBuyShareDailyPct = 50,
	maxSpend = 5000000,
	isNeutral = false,
	minProfitCopper = 10000,
})
check(oddDailyDeal ~= nil and oddDailyDeal.buyQty == 2 and oddDailyDeal.listingCount == 2,
	"HIGH #2: dailySold=3 at 50% allows 2 equipment lots matching UI_Sniper")

local itemMinQtyReject = SE.EvaluateItemGap(55010, {
	{ auctionID = 9721, buyoutAmount = 2000000, quantity = 1 },
	{ auctionID = 9722, buyoutAmount = 4500000, quantity = 1 },
}, {
	refPrice = 5000000, dailySold = 6, itemMinQty = 2, maxSpend = 5000000, minProfitCopper = 10000,
})
check(itemMinQtyReject == nil, "HIGH #2: Explicit opts.itemMinQty=2 still enforced when requested")

-- 8c. HIGH #3: Snapshot equipment deal 2-step Check -> Buy (N) (via MarketScan.CheckItemLive & direct fallback)
mockDepth[55004] = {
	{ price = 15000, qty = 2 },
	{ price = 28000, qty = 10 },
}
SE.ClearGapDeals()
SE.ScanSnapshotForGapDeals("Forever-EU", { gapScope = "items", minProfitCopper = 5000 })
local snapEq = SE.gapDealsByKey["gap:55004"]
check(snapEq ~= nil and snapEq.kind == "item" and snapEq.needsLiveScan == true and snapEq.buyQueue == nil,
	"HIGH #3: ScanSnapshotForGapDeals produced equipment preview with needsLiveScan=true, buyQueue=nil")

local checkMsCalls = { count = 0, cb = nil }
ns.MarketScan = {
	CheckItemLive = function(key, cb)
		checkMsCalls.count = checkMsCalls.count + 1
		checkMsCalls.cb = cb
		return true
	end,
}
ahCalls = {}
-- Click 1 -> CheckItemGapLive via MarketScan.CheckItemLive
local okChk1 = SE.HandleRowAction(snapEq)
check(okChk1 == true and snapEq.status == "checking" and checkMsCalls.count == 1 and #ahCalls == 0,
	"HIGH #3: Click 1 on Snapshot equipment deal dispatched CheckItemGapLive (status='checking')")
checkMsCalls.cb({
	itemID = 55004,
	isCommodity = false,
	whole = true,
	failed = false,
	rawRows = {
		{ auctionID = 9801, buyoutAmount = 15000, quantity = 1, itemLink = mockItemInfo[55004][2] },
		{ auctionID = 9802, buyoutAmount = 15000, quantity = 1, itemLink = mockItemInfo[55004][2] },
		{ auctionID = 9803, buyoutAmount = 28000, quantity = 1, itemLink = mockItemInfo[55004][2] },
	},
})
check(snapEq.status == "ready" and snapEq.needsLiveScan == false
	and snapEq.buyQueue ~= nil and #snapEq.buyQueue == 2 and snapEq.totalListings == 2,
	"HIGH #3: Live check populated buyQueue (2 lots), cleared needsLiveScan, set status='ready'")

-- Click 2 -> synchronous PlaceBid on buyQueue[1]
local okChkBuy = SE.HandleRowAction(snapEq)
check(okChkBuy == true and #ahCalls == 1 and ahCalls[1].fn == "PlaceBid"
	and ahCalls[1].auctionID == 9801 and ahCalls[1].amount == 15000,
	"HIGH #3: Click 2 synchronously called PlaceBid(9801, 15000) after live check")
SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9801)
check(snapEq.status == "ready" and snapEq.remainingListings == 1 and snapEq.boughtListings == 1 and snapEq.totalListings == 2,
	"HIGH #3 + #4: First PlaceBid succeeded, 1/2 lots left")

-- Case when live check finds listings gone -> status='unavailable'
snapEq.needsLiveScan = true
snapEq.buyQueue = nil
check(SE.HandleRowAction(snapEq) == true and snapEq.status == "checking", "Re-check started for gone listing test")
checkMsCalls.cb({
	itemID = 55004,
	isCommodity = false,
	whole = true,
	failed = false,
	rawRows = {
		{ auctionID = 9899, buyoutAmount = 29000, quantity = 1 },
	},
})
check(snapEq.status == "unavailable" and snapEq.buyQueue == nil,
	"HIGH #3: Gone equipment listings set status='unavailable'")
ns.MarketScan = nil

-- 8d. Speed & Pre-Filter Tuning: Stage 1 pre-filter skips <7% tiny discounts & priority sorts by discount % x velocity
mockItemInfo[55012] = { "Tiny Discount Herb", "|cffffffff|Hitem:55012|h[Tiny Discount Herb]|h|r", 1, 100, 20 }
mockItemInfo[55013] = { "Huge Snipe Herb", "|cffffffff|Hitem:55013|h[Huge Snipe Herb]|h|r", 1, 100, 20 }
mockDemand[55012] = { dailySold = 500, effectiveDailySold = 500, demandSource = "Blizz", confidence = 3 }
mockDemand[55013] = { dailySold = 50, effectiveDailySold = 50, demandSource = "Blizz", confidence = 3 }
mockRegSale[55012] = { regionSale = 10000, soldPerDay = 500, saleRate = 0.5 }
mockRegSale[55013] = { regionSale = 10000, soldPerDay = 50, saleRate = 0.5 }
local tuneStart = mockNow + 100
mockNow = tuneStart
SE.IngestBrowseBatch({
	{ itemID = 55012, minPrice = 8500, totalQuantity = 50, quality = 1, isCommodity = true }, -- 85% (> 82% exact faction ceiling at 15%/15%) -> SKIP!
	{ itemID = 55013, minPrice = 2500, totalQuantity = 50, quality = 1, isCommodity = true }, -- 75% discount x 50 = 3750 score -> #1!
	{ itemID = 2447,  minPrice = 600,  totalQuantity = 50, quality = 1, isCommodity = true }, -- 25% discount x 5 = 125 score -> #2 (with low minProfit)!
}, "Forever-EU")
local tunedList = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = tuneStart, minGapPct = 15, minRoiPct = 15, buyCeilingPct = 95, minProfitCopper = 100,
})
check(#tunedList == 2 and tunedList[1].itemID == 55013 and tunedList[2].itemID == 2447,
	"Pre-filter excluded 15%-off item (55012 @ 85% > 82% exact faction ceiling) and sorted by discount% x velocity (55013 before 2447)")

-- 8e. High #29: SavedVariables one-time Wave 1 -> Forever defaults migration + non-zero ceiling at minGapPct=250
local prevSniperDB = _G.MerchantMasterDB.sniper
_G.MerchantMasterDB.sniper = {
	minGapPct = 20,
	minRoiPct = 25,
	minProfitCopper = 100000,
	maxShortlistItems = 250,
}
local migrated = SE.GetSettings()
check(migrated._foreverDefaultsV2 == true
	and migrated.minGapPct == 15 and migrated.minRoiPct == 15
	and migrated.minProfitCopper == 10000 and migrated.maxShortlistItems == 120,
	"SavedVariables one-time migration updated legacy Wave 1 defaults (20/25/10g/250 -> 15/15/1g/120)")
-- Once migrated, explicit user choices (e.g. setting minGapPct back to 20) are NOT overwritten on subsequent GetSettings()
SE.SetOption("minGapPct", 20)
check(SE.GetSettings().minGapPct == 20, "One-time migration does not overwrite post-migration user settings")
_G.MerchantMasterDB.sniper = prevSniperDB

-- Non-zero exact ceiling at extreme minGapPct=250: floor(100 / (1 + 2.5)) = 28% -> keeps 25%-of-ref snipe 55013 (2500 vs 10000)!
local highGapList = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = tuneStart, minGapPct = 250, minRoiPct = 15, buyCeilingPct = 95,
})
check(#highGapList == 1 and highGapList[1].itemID == 55013,
	"High minGapPct=250 keeps positive 28% exact ceiling (never zeros out) and retains 75%-off snipe 55013")

-------------------------------------------------------------------------------
-- 9. EGM Consolidated Review Regressions (B2, B3, B5, B6, B7, M2, M3, M4)
-------------------------------------------------------------------------------

-- 9a. B2: Exact Branch-and-Bound Stage 1 Pruning (zero false negatives, prunes mathematically impossible items)
mockItemInfo[56001] = { "Neutral Fail Herb", "|cffffffff|Hitem:56001|h[Neutral Fail Herb]|h|r", 1, 100, 20 }
mockItemInfo[56002] = { "Single Qty Item", "|cff1eff00|Hitem:56002|h[Single Qty Item]|h|r", 2, 10000, 1 }
mockItemInfo[56003] = { "Two Qty Comm", "|cffffffff|Hitem:56003|h[Two Qty Comm]|h|r", 1, 100, 20 }
mockItemInfo[56004] = { "Expensive Unafford BoE", "|cffa335ee|Hitem:56004|h[Expensive Unafford BoE]|h|r", 4, 50000, 1 }
mockItemInfo[56005] = { "Low Liq Comm", "|cffffffff|Hitem:56005|h[Low Liq Comm]|h|r", 1, 100, 20 }
mockItemInfo[56006] = { "Low Profit Comm", "|cffffffff|Hitem:56006|h[Low Profit Comm]|h|r", 1, 100, 20 }
mockItemInfo[56007] = { "Valid B2 Comm", "|cffffffff|Hitem:56007|h[Valid B2 Comm]|h|r", 1, 100, 20 }
mockDemand[56001] = { dailySold = 50, effectiveDailySold = 50 }
mockDemand[56002] = { dailySold = 10, effectiveDailySold = 10 }
mockDemand[56003] = { dailySold = 50, effectiveDailySold = 50 }
mockDemand[56004] = { dailySold = 10, effectiveDailySold = 10 }
mockDemand[56005] = { dailySold = 3,  effectiveDailySold = 3 }  -- 50% of 3 = floor(1.5) = 1 < minQty(2) -> PRUNE!
mockDemand[56006] = { dailySold = 10, effectiveDailySold = 10 } -- 50% of 10 = 5 units; 5*(950-500)=2250c < 10000c -> PRUNE!
mockDemand[56007] = { dailySold = 50, effectiveDailySold = 50 }
mockRegSale[56001] = { regionSale = 100000, soldPerDay = 50 }   -- 10g ref
mockRegSale[56002] = { regionSale = 500000, soldPerDay = 10 }   -- 50g ref
mockRegSale[56003] = { regionSale = 100000, soldPerDay = 50 }   -- 10g ref
mockRegSale[56004] = { regionSale = 2000000, soldPerDay = 10 }  -- 200g ref
mockRegSale[56005] = { regionSale = 100000, soldPerDay = 3 }    -- 10g ref
mockRegSale[56006] = { regionSale = 1000, soldPerDay = 10 }     -- 10s ref
mockRegSale[56007] = { regionSale = 100000, soldPerDay = 50 }   -- 10g ref

local b2Start = mockNow + 200
mockNow = b2Start
SE.IngestBrowseBatch({
	{ itemID = 56001, minPrice = 78000,  totalQuantity = 20, quality = 1, isCommodity = true },  -- 78% of 10g: passes 82% faction, fails 73% neutral!
	{ itemID = 56002, minPrice = 100000, totalQuantity = 1,  quality = 2, isCommodity = false }, -- totalQty=1 -> impossible cliff!
	{ itemID = 56003, minPrice = 50000,  totalQuantity = 2,  quality = 1, isCommodity = true },  -- totalQty=2 < minQty(2)+1 -> impossible cliff!
	{ itemID = 56004, minPrice = 600000, totalQuantity = 5,  quality = 4, isCommodity = false }, -- 60g > 50g maxSpend -> unaffordable!
	{ itemID = 56005, minPrice = 50000,  totalQuantity = 20, quality = 1, isCommodity = true },  -- dailySold=3 -> liqCap=1 < minQty(2)!
	{ itemID = 56006, minPrice = 500,    totalQuantity = 20, quality = 1, isCommodity = true },  -- max profit 5*450=2250c < 1g minProfit!
	{ itemID = 56007, minPrice = 50000,  totalQuantity = 20, quality = 1, isCommodity = true },  -- valid: 50% off, qty=20, maxProfit=20*45000=90g!
}, "Forever-EU")

local b2Faction = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000,
	minQty = 2, maxBuyShareDailyPct = 50, isNeutral = false,
})
local b2FIds = {}
for i = 1, #b2Faction do b2FIds[b2Faction[i].itemID] = true end
check(#b2Faction == 2 and b2FIds[56001] == true and b2FIds[56007] == true,
	"B2 (Faction): kept 56001 (78% <= 82%) & 56007; pruned qty=1 (56002), comm qty=2 (56003), unafford (56004), low liq (56005), low profit (56006)")

local b2Neutral = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000,
	minQty = 2, maxBuyShareDailyPct = 50, isNeutral = true,
})
check(#b2Neutral == 1 and b2Neutral[1].itemID == 56007,
	"B2 (Neutral 15% cut): tightened 73% ceiling also pruned 78%-of-ref item 56001, leaving only 56007")

-- 9b. B3: OnBrowseScanCancelled, EnsureBrowseRunning(already_active), StartSniperQueue added count, res.cancelled
local b3Calls = { ensure = 0, cancelBrowse = 0, cancelQueue = 0, onResult = nil }
local b3BrowseAlreadyRunning = true
ns.MarketScan = {
	GetState = function() return { active = b3BrowseAlreadyRunning } end,
	EnsureBrowseRunning = function()
		b3Calls.ensure = b3Calls.ensure + 1
		if b3BrowseAlreadyRunning then
			return true, "already_active"
		end
		b3BrowseAlreadyRunning = true
		return true
	end,
	CancelBrowseScan = function()
		b3Calls.cancelBrowse = b3Calls.cancelBrowse + 1
		b3BrowseAlreadyRunning = false
	end,
	StartSniperQueue = function(items, onResult)
		b3Calls.onResult = onResult
		-- Simulate deduplication returning added = 1 even though #items == 2
		return true, 1
	end,
	CancelSniperQueue = function()
		b3Calls.cancelQueue = b3Calls.cancelQueue + 1
	end,
}
SE.OnEvent("AUCTION_HOUSE_SHOW")
SE.scan.lastBrowseAt = nil
check(SE.StartGapScan({ econ = "Forever-EU", forceBrowse = true }) == true
	and SE.scan.awaitingBrowse == true and SE.scan.startedBrowse == false and b3Calls.ensure == 1,
	"B3: EnsureBrowseRunning() returning 'already_active' attached without setting startedBrowse=true")
SE.OnBrowseScanCancelled("Forever-EU", false)
check(SE.scan.active == false and SE.scan.phase == "idle" and SE.scan.awaitingBrowse == false
	and b3Calls.cancelBrowse == 0,
	"B3: OnBrowseScanCancelled cleanly stopped Stage 1 without deadlocking or re-cancelling browse")

-- StartSniperQueue added < #shortlist updates SE.scan.total = added so scan completes cleanly
b3BrowseAlreadyRunning = false
local okB3Drill = SE.StartGapScan({
	econ = "Forever-EU", skipBrowse = true, browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000,
	isNeutral = false, forceRedrill = true,
})
check(okB3Drill == true and SE.scan.total == 1,
	"B3: startGapDrillStage set SE.scan.total = added (1) from StartSniperQueue 2nd return value")
-- Cancel from MarketScan via res.cancelled == true stops cleanly without incrementing scanned
b3Calls.onResult({ cancelled = true, itemID = 56007 })
check(SE.scan.active == false and SE.scan.phase == "idle" and SE.scan.scanned == 0,
	"B3: res.cancelled == true cleanly stopped Stage 2 without incrementing scanned")

-- 9c. M2: Differential Browse Delta-Memoization (skip unchanged within 120s; redrill on change, >120s, or forceRedrill)
SE.ClearDrillCache()
local m2DrillStart = SE.StartGapScan({
	econ = "Forever-EU", skipBrowse = true, browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000,
	isNeutral = true,
})
check(m2DrillStart == true and SE.scan.active == true, "M2: Started Stage 2 drill on 56007")
-- Failed drill must NOT cache
b3Calls.onResult({ itemID = 56007, isCommodity = true, failed = true })
check(SE.drillCache[56007] == nil, "M2: Failed drill did NOT populate SE.drillCache")

-- Successful drill populates SE.drillCache[56007]
SE.StartGapScan({
	econ = "Forever-EU", skipBrowse = true, browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000,
	isNeutral = true,
})
b3Calls.onResult({
	itemID = 56007, isCommodity = true, whole = false, failed = false,
	rawRows = { { unitPrice = 50000, quantity = 10 }, { unitPrice = 51000, quantity = 10 } },
})
check(SE.drillCache[56007] ~= nil and SE.drillCache[56007].minPrice == 50000 and SE.drillCache[56007].totalQuantity == 20,
	"M2: Completed Stage 2 drill recorded (minPrice, totalQuantity, drilledAt) in SE.drillCache")

mockNow = mockNow + 60 -- 60s < 120s TTL
local m2Skipped = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000, isNeutral = true,
})
check(#m2Skipped == 0, "M2: Unchanged (minPrice=50000, totalQuantity=20) skipped within 120s TTL")

local m2Forced = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000, isNeutral = true,
	forceRedrill = true,
})
check(#m2Forced == 1 and m2Forced[1].itemID == 56007, "M2: opts.forceRedrill=true overrides drillCache")

-- Price change breaks delta cache immediately
SE.browseCache[56007].minPrice = 49000
local m2PriceChanged = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000, isNeutral = true,
})
check(#m2PriceChanged == 1 and m2PriceChanged[1].itemID == 56007, "M2: Changed minPrice re-includes item immediately")

-- Restore price and verify TTL expiry after 120s
SE.browseCache[56007].minPrice = 50000
mockNow = mockNow + 65 -- 125s >= 120s TTL
local m2Expired = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = b2Start,
	minGapPct = 15, minRoiPct = 15, minProfitCopper = 10000, maxSpend = 500000, isNeutral = true,
})
check(#m2Expired == 1 and m2Expired[1].itemID == 56007, "M2: Expired drillCache (>= 120s) re-includes item")
ns.MarketScan = nil

-- 9d. B5 & M3: Skip RequestLoadItemDataByID > 50g, deferred vendor_deals notify, browseCache pruning, memoization & GetItemInfoInstant
SE.ClearVendorDeals()
local listenerEvents = {}
SE.SetListener(function(ev)
	listenerEvents[ev] = (listenerEvents[ev] or 0) + 1
end)
hideItemInfo[56099] = true -- uncached expensive item
requestedLoads[56099] = nil
local b5Flagged1 = SE.IngestBrowseBatch({
	{ itemID = 56099, minPrice = 600000, totalQuantity = 1, isCommodity = false }, -- 60g (> 50g) uncached -> NO load!
	{ itemID = 55001, minPrice = 30000,  totalQuantity = 1, isCommodity = false }, -- 3g vs 5g vendor -> flagged!
}, "Forever-EU")
local b5Flagged2 = SE.IngestBrowseBatch({
	{ itemID = 55002, minPrice = 40000, totalQuantity = 1, isCommodity = false }, -- 4g vs 8.5g vendor -> flagged!
}, "Forever-EU")
check(b5Flagged1 == 1 and b5Flagged2 == 1, "B5: IngestBrowseBatch flagged deals across 2 pages")
check(requestedLoads[56099] == nil and SE.unresolvedVendor[56099] == nil,
	"B5: Skipped RequestLoadItemDataByID and unresolvedVendor for >50g uncached item (56099)")
check((listenerEvents["vendor_deals"] or 0) == 0,
	"B5: Deferred notify('vendor_deals') during Browse pages (0 fires before OnBrowseScanComplete)")
SE.OnBrowseScanComplete("Forever-EU", false)
check((listenerEvents["vendor_deals"] or 0) == 1,
	"B5: Flushed sorted notify('vendor_deals') exactly ONCE on OnBrowseScanComplete")
check(SE.vendorDeals[1].itemID == 55002 and SE.vendorDeals[2].itemID == 55001,
	"B5: Flushed vendorDeals sorted descending by profitPerUnit (55002 +4.5g before 55001 +2g)")
SE.SetListener(nil)

-- M3: PruneBrowseCache clears active economy while preserving other economies
SE.browseCache["other_econ_item"] = { sig = "other_econ_item", itemID = 2447, minPrice = 500, totalQuantity = 5, economy = "Forever-US", updatedAt = mockNow }
SE.PruneBrowseCache("Forever-EU")
check(SE.browseCache[56007] == nil and SE.browseCache["other_econ_item"] ~= nil,
	"M3: PruneBrowseCache cleared active economy ('Forever-EU') while preserving other economies ('Forever-US')")
SE.browseCache["other_econ_item"] = nil

-- M3: Demand memoization across multiple itemKey variants + pure-Lua filter skips GetItemKeyInfo on pruned items
local m3Start = mockNow + 10
mockNow = m3Start
local kVar1 = { itemID = 55001, itemLevel = 60, itemSuffix = 100, battlePetSpeciesID = 0 }
local kVar2 = { itemID = 55001, itemLevel = 60, itemSuffix = 200, battlePetSpeciesID = 0 }
mockDemand[56010] = { dailySold = 0, effectiveDailySold = 0 } -- fails pure-Lua demand gate!
SE.IngestBrowseBatch({
	{ itemID = 55001, itemKey = kVar1, minPrice = 200000, totalQuantity = 3, quality = 2 }, -- no isCommodity -> uses GetItemInfoInstant!
	{ itemID = 55001, itemKey = kVar2, minPrice = 250000, totalQuantity = 3, quality = 2 },
	{ itemID = 56010, minPrice = 100,   totalQuantity = 10, quality = 1 }, -- fails demand=0 BEFORE GetItemKeyInfo/GetItemInfo!
}, "Forever-EU")
apiCounts.demand = 0
apiCounts.getItemKeyInfo = 0
apiCounts.getItemInfoInstant = 0
local m3List = SE.BuildGapShortlist({
	econ = "Forever-EU", browseOnly = true, minUpdatedAt = m3Start, minDailySales = 1,
})
check(#m3List == 2, "M3: Both 55001 variants shortlisted and 0-demand 56010 pruned")
check(apiCounts.demand == 2,
	"M3: GetItemDemand memoized by itemID (2 calls for 2 unique IDs across 3 rows; got " .. apiCounts.demand .. ")")
check(apiCounts.getItemInfoInstant >= 2 and apiCounts.getItemKeyInfo == 0,
	"M3: GetItemInfoInstant classified 55001 and pure-Lua demand gate skipped GetItemKeyInfo completely (calls=" .. apiCounts.getItemKeyInfo .. ")")

-- 9e. B6: Real CartBuyer.GetState().pendingExternal guard on ConfirmCommodityBuy & COMMODITY_PURCHASE_SUCCEEDED
ahCalls = {}
deal.status = "ready"
mockCartBuyerPendingExternal = nil
mockCartBuyerActive = false
check(SE.HandleRowAction(deal) == true, "B6: Started commodity quote")
SE.OnEvent("COMMODITY_PRICE_UPDATED", 10500, 210000)
mockCartBuyerPendingExternal = { itemID = 9999, qty = 1 }
local b6ConfirmOk, b6ConfirmErr = SE.HandleRowAction(deal)
check(b6ConfirmOk == false and b6ConfirmErr == "cart_buyer_busy",
	"B6: ConfirmCommodityBuy blocked when CartBuyer.pendingExternal ~= nil")
mockCartBuyerPendingExternal = nil
check(SE.HandleRowAction(deal) == true and SE.GetPurchaseState().state == "confirming", "B6: Confirmed after pendingExternal cleared")
-- While confirming, if CartBuyer sets pendingExternal, COMMODITY_PURCHASE_SUCCEEDED must not be stolen
mockCartBuyerPendingExternal = { itemID = 9999, qty = 1 }
SE.OnEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(SE.GetPurchaseState() ~= nil and SE.GetPurchaseState().state == "confirming",
	"B6: COMMODITY_PURCHASE_SUCCEEDED ignored while CartBuyer.pendingExternal is active")
mockCartBuyerPendingExternal = nil
SE.OnEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(SE.GetPurchaseState() == nil and deal.status == "bought", "B6: Purchase completed cleanly once pendingExternal cleared")

-- 9f. B7: Negative Classic itemSuffix vendor keys + cacheKey unresolvedVendor + stacked non-commodity vendor + <2/day snapshot equipment
SE.ClearVendorDeals()
local negSufKeyA = { itemID = 55003, itemLevel = 45, itemSuffix = -18, battlePetSpeciesID = 0 }
local negSufKeyB = { itemID = 55003, itemLevel = 45, itemSuffix = -40, battlePetSpeciesID = 0 }
hideItemInfo[55003] = true
SE.IngestBrowseBatch({
	{ itemID = 55003, itemKey = negSufKeyA, minPrice = 10000, totalQuantity = 1, isCommodity = false },
	{ itemID = 55003, itemKey = negSufKeyB, minPrice = 12000, totalQuantity = 1, isCommodity = false },
}, "Forever-EU")
check(SE.unresolvedVendor["55003:45:-18:0"] ~= nil and SE.unresolvedVendor["55003:45:-40:0"] ~= nil,
	"B7: Negative Classic itemSuffix variants stored separately in SE.unresolvedVendor by cacheKey")
hideItemInfo[55003] = nil
SE.OnEvent("GET_ITEM_INFO_RECEIVED", 55003, true)
check(SE.vendorDealsByKey["vendor:55003:45:-18:0"] ~= nil and SE.vendorDealsByKey["vendor:55003:45:-40:0"] ~= nil,
	"B7: Negative Classic itemSuffix vendor deals got distinct keys and both resolved on GET_ITEM_INFO_RECEIVED")
check(SE.unresolvedVendor["55003:45:-18:0"] == nil and SE.unresolvedVendor["55003:45:-40:0"] == nil,
	"B7: Resolved negative-suffix unresolvedVendor entries cleaned up")

-- Stacked non-commodity vendor listing (qty=5, buyout=5000c, vendorSell=2000c -> 10000c vendor > 5000c buyout = +5000c profit!)
mockItemInfo[56020] = { "Stacked NonComm Scrolls", "|cffffffff|Hitem:56020|h[Stacked NonComm Scrolls]|h|r", 1, 2000, 5 }
mockItemInfo[mockItemInfo[56020][2]] = mockItemInfo[56020]
local stackVendorDeal = {
	idKey = "vendor:56020",
	kind = "item",
	mode = "vendor",
	itemID = 56020,
	itemName = "Stacked NonComm Scrolls",
	isCommodity = false,
	vendorSell = 2000,
	status = "unverified",
}
mockItemSearchResults[56020] = {
	{ auctionID = 8801, buyoutAmount = 5000, quantity = 5, itemLink = mockItemInfo[56020][2] },
}
check(SE.HandleVendorAction(stackVendorDeal) == true and stackVendorDeal.status == "checking",
	"B7: Started live check on stacked non-commodity vendor deal")
SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 56020 })
check(stackVendorDeal.status == "ready_to_buy" and stackVendorDeal.quantity == 5 and stackVendorDeal.buyQty == 5
	and stackVendorDeal.totalCost == 5000 and stackVendorDeal.totalProfit == 5000 and stackVendorDeal.profitPerUnit == 1000,
	"B7: applyVendorItemRows supported stacked non-commodity listing (5x @ 20s vendor vs 50s stack buyout = +50s total, +10s/unit)")
ahCalls = {}
check(SE.HandleVendorAction(stackVendorDeal) == true and ahCalls[1] and ahCalls[1].fn == "PlaceBid"
	and ahCalls[1].auctionID == 8801 and ahCalls[1].amount == 5000,
	"B7: ExecuteVendorBuy accepted stacked non-commodity vendor deal (buyout 5000 < vendorSell*qty 10000)")
SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 8801)
check(stackVendorDeal.status == "bought", "B7: Stacked non-commodity vendor purchase completed cleanly")

-- < 2/day snapshot equipment in ScanSnapshotForGapDeals
mockItemInfo[56030] = { "Slow Rare Snapshot BoE", "|cff0070dd|Hitem:56030|h[Slow Rare Snapshot BoE]|h|r", 3, 20000, 1 }
mockItemInstant[56030] = { "INVTYPE_CHEST", 4 }
snapshotRawItems[56030] = { minBuyout = 100000, marketValue = 300000, historical = 290000, qty = 3 }
mockDemand[56030] = { dailySold = 1, effectiveDailySold = 1, demandSource = "TSM", confidence = 2 } -- <2/day: floor(1*0.5)=0 for comm, 1 for equipment!
mockRegSale[56030] = { regionSale = 300000, soldPerDay = 1, saleRate = 0.2 }
mockDepth[56030] = {
	{ price = 100000, qty = 1 },
	{ price = 280000, qty = 2 },
}
SE.ClearGapDeals()
SE.ScanSnapshotForGapDeals("Forever-EU", { gapScope = "items", minDailySales = 1, maxBuyShareDailyPct = 50, minProfitCopper = 10000 })
check(SE.gapDealsByKey["gap:56030"] ~= nil and SE.gapDealsByKey["gap:56030"].kind == "item"
	and SE.gapDealsByKey["gap:56030"].buyQty == 1,
	"B7: ScanSnapshotForGapDeals kept <2/day snapshot equipment (dailySold=1 at 50% -> 1 unit allowed)")
snapshotRawItems[56030] = nil
mockDepth[56030] = nil

-- 9g. M4: abortPurchase calls CancelCommoditiesPurchase during confirming + StartItemGapBuy 15s watchdog pops dead buyQueue[1]
ahCalls = {}
deal.status = "ready"
check(SE.HandleRowAction(deal) == true, "M4: Started commodity buy for confirming failure test")
SE.OnEvent("COMMODITY_PRICE_UPDATED", 10500, 210000)
check(SE.HandleRowAction(deal) == true and SE.GetPurchaseState().state == "confirming", "M4: Entered confirming state")
SE.OnEvent("COMMODITY_PURCHASE_FAILED")
check(SE.GetPurchaseState() == nil and ahCalls[3] and ahCalls[3].fn == "CancelCommoditiesPurchase",
	"M4: COMMODITY_PURCHASE_FAILED during confirming called CancelCommoditiesPurchase()")

-- StartItemGapBuy 15s watchdog: pops dead buyQueue[1] so next click tries lot #2, then marks needsLiveScan when queue empties
local m4EquipDeal = SE.EvaluateItemGap(55010, {
	{ auctionID = 9901, buyoutAmount = 2000000, quantity = 1, itemLink = mockItemInfo[55010][2] },
	{ auctionID = 9902, buyoutAmount = 2200000, quantity = 1, itemLink = mockItemInfo[55010][2] },
	{ auctionID = 9903, buyoutAmount = 4500000, quantity = 1, itemLink = mockItemInfo[55010][2] },
}, { refPrice = 5000000, dailySold = 6, maxSpend = 10000000, minProfitCopper = 100000 })
check(m4EquipDeal ~= nil and #m4EquipDeal.buyQueue == 2, "M4: Built 2-lot equipment deal [9901, 9902]")
ahCalls = {}
check(SE.HandleRowAction(m4EquipDeal) == true and ahCalls[1].auctionID == 9901, "M4: Placed bid on lot #1 (9901)")
flushTimers(16) -- 9901 sniped -> watchdog pops 9901!
check(SE.GetPurchaseState() == nil and m4EquipDeal.status == "ready"
	and m4EquipDeal.buyQueue ~= nil and #m4EquipDeal.buyQueue == 1
	and m4EquipDeal.buyQueue[1].auctionID == 9902 and m4EquipDeal.totalCost == 2200000,
	"M4: 15s watchdog popped dead sniped 9901 and advanced buyQueue[1] to 9902 with recalculated economics")
check(SE.HandleRowAction(m4EquipDeal) == true and ahCalls[2] and ahCalls[2].fn == "PlaceBid" and ahCalls[2].auctionID == 9902,
	"M4: Next click immediately tried lot #2 (9902) instead of retrying dead 9901")
flushTimers(16) -- 9902 also sniped -> queue empty -> needsLiveScan = true!
check(SE.GetPurchaseState() == nil and m4EquipDeal.status == "ready"
	and m4EquipDeal.buyQueue == nil and m4EquipDeal.needsLiveScan == true,
	"M4: 15s watchdog on last lot cleared buyQueue and set needsLiveScan=true, status='ready' for live re-check")

-- 9h. Fresh scan clearing & Snapshot/Live deduplication (no stale/duplicate rows across repeated scans)
SE.ClearGapDeals()
SE.ClearVendorDeals()
-- Seed stale gap deal + stale Snapshot base deal for 55001
SE.gapDeals[1] = { idKey = "gap:999999", itemID = 999999, netProfit = 50000, roiPct = 50, source = "Live" }
SE.gapDealsByKey["gap:999999"] = SE.gapDeals[1]
SE.ScanSnapshotForGapDeals("Forever-EU", { minProfitCopper = 10000 })
check(SE.gapDealsByKey["gap:999999"] == nil, "ScanSnapshotForGapDeals clears stale deals from prior scan")

-- Seed stale vendor deal, verify fresh ScanSnapshotForVendorDeals replaces list cleanly
SE.vendorDeals[1] = { idKey = "vendor:999998", itemID = 999998, profitPerUnit = 99999, totalProfit = 99999, source = "Browse" }
SE.vendorDealsByKey["vendor:999998"] = SE.vendorDeals[1]
SE.ScanSnapshotForVendorDeals("Forever-EU", { minProfitCopper = 1000 })
check(SE.vendorDealsByKey["vendor:999998"] == nil and SE.vendorDealsByKey["vendor:55002"] ~= nil,
	"ScanSnapshotForVendorDeals clears stale deals and keeps only fresh matches")

-- Verify repeated ScanSnapshotForGapDeals produces zero duplicates
local countFirst = #SE.ScanSnapshotForGapDeals("Forever-EU", { minProfitCopper = 10000 })
local countSecond = #SE.ScanSnapshotForGapDeals("Forever-EU", { minProfitCopper = 10000 })
check(countFirst == countSecond, "Repeated ScanSnapshotForGapDeals produces identical count (zero duplicates)")

-------------------------------------------------------------------------------
-- 10. Disenchant Sniper (Browse Ingestion, Snapshot Scan, AS +20%, Live Check & Buy)
-------------------------------------------------------------------------------
do
	SE.ClearDEDeals()
	local origGetDEBreakdown = ns.GetItemDEBreakdown
	local origDENonDE = ns.DE_NON_DISENCHANTABLE
	local mockDEBreakdowns = {
		[57001] = {
			quality = 2, ilvl = 58, className = "Armor",
			netCopper = 35000, asNetCopper = 42000, grossCopper = 36842, asGrossCopper = 44211,
			minNetCopper = 18000, maxNetCopper = 52000, primarySummary = "75% Illusion Dust",
			outcomes = { { matID = 16204, name = "Illusion Dust", matRate = 0.75, amountOfMats = 1.1, evNetRounded = 26250 } },
		},
		[57002] = {
			quality = 3, ilvl = 55, className = "Weapon",
			netCopper = 22000, asNetCopper = 26400, grossCopper = 23158, asGrossCopper = 27789,
			minNetCopper = 20000, maxNetCopper = 24000, primarySummary = "100% Large Brilliant Shard",
			outcomes = { { matID = 14344, name = "Large Brilliant Shard", matRate = 1.0, amountOfMats = 1.0, evNetRounded = 22000 } },
		},
		["|cff0070dd|Hitem:57002::::::99:0:60|h[Scaled Rare Axe]|h|r"] = {
			quality = 3, ilvl = 62, className = "Weapon",
			netCopper = 48000, asNetCopper = 57600, grossCopper = 50526, asGrossCopper = 60632,
			minNetCopper = 45000, maxNetCopper = 50000, primarySummary = "99% Large Brilliant Shard",
			outcomes = { { matID = 14344, name = "Large Brilliant Shard", matRate = 0.99, amountOfMats = 0.99, evNetRounded = 47520 } },
		},
	}
	ns.DE_NON_DISENCHANTABLE = { [57009] = true }
	ns.GetItemDEBreakdown = function(itemID, itemLink, applyAHCut)
		if hideItemInfo[itemID] then return nil, "uncached" end
		local bd = (itemLink and mockDEBreakdowns[itemLink]) or mockDEBreakdowns[itemID]
		if bd then return bd, nil end
		return nil, "ineligible"
	end

	mockItemInfo[57001] = { "Emerald Vanguard Pauldrons", "|cff1eff00|Hitem:57001|h[Emerald Vanguard Pauldrons]|h|r", 2, 8000, 1 }
	mockItemInfo[57002] = { "Runed Rare Cleaver", "|cff0070dd|Hitem:57002|h[Runed Rare Cleaver]|h|r", 3, 9000, 1 }
	mockItemInfo[57003] = { "Uncached Green Bracers", "|cff1eff00|Hitem:57003|h[Uncached Green Bracers]|h|r", 2, 4000, 1 }
	mockDEBreakdowns[57003] = {
		quality = 2, ilvl = 48, className = "Armor",
		netCopper = 15000, asNetCopper = 18000, grossCopper = 15789,
		primarySummary = "75% Dream Dust",
		outcomes = {},
	}
	mockItemInstant[57001] = { "INVTYPE_SHOULDER", 4 }
	mockItemInstant[57002] = { "INVTYPE_WEAPON", 2 }
	mockItemInstant[57003] = { "INVTYPE_WRIST", 4 }

	-- 10a. Browse batch ingestion populates profitable gear while skipping commodities, non-gear, and blacklisted wands
	SE.SetOption("deMinProfitCopper", 1000)
	SE.SetOption("deUseArcaneSalvager", false)
	hideItemInfo[57003] = true
	local _, deFlagged = SE.IngestBrowseBatch({
		{ itemID = 57001, minPrice = 15000, totalQuantity = 1, quality = 2, isCommodity = false, itemLink = mockItemInfo[57001][2] },
		{ itemID = 57002, minPrice = 24000, totalQuantity = 1, quality = 3, isCommodity = false, itemLink = mockItemInfo[57002][2] }, -- unprofitable without AS (22k < 24k)
		{ itemID = 57003, minPrice = 6000,  totalQuantity = 1, quality = 2, isCommodity = false }, -- uncached initially
		{ itemID = 57009, minPrice = 500,   totalQuantity = 1, quality = 2, isCommodity = false }, -- blacklisted
		{ itemID = 2447,  minPrice = 1,     totalQuantity = 20, quality = 1, isCommodity = true }, -- commodity skipped
	}, "Forever-EU")
	SE.OnBrowseScanComplete("Forever-EU", false)
	check(deFlagged == 1 and SE.deDealsByKey["de:57001"] ~= nil
		and SE.deDealsByKey["de:57001"].profitPerUnit == 20000
		and SE.deDealsByKey["de:57002"] == nil
		and SE.deDealsByKey["de:57009"] == nil,
		"DE Sniper IngestBrowseBatch flags profitable gear (35k DE - 15k AH = 20k) and filters unprofitable/blacklisted/commodities")
	check(SE.unresolvedDE[57003] ~= nil, "DE Sniper queues uncached gear into SE.unresolvedDE")

	-- 10b. GET_ITEM_INFO_RECEIVED resolves uncached DE item automatically
	hideItemInfo[57003] = nil
	SE.OnEvent("GET_ITEM_INFO_RECEIVED", 57003, true)
	check(SE.deDealsByKey["de:57003"] ~= nil and SE.deDealsByKey["de:57003"].profitPerUnit == 9000
		and SE.unresolvedDE[57003] == nil,
		"DE Sniper resolves uncached gear on GET_ITEM_INFO_RECEIVED")

	-- 10c. Toggle AS +20% and RefreshDEDealsFromCache promotes 57002 (26.4k AS DE - 24k AH = +2.4k) and updates 57001
	SE.SetOption("deUseArcaneSalvager", true)
	SE.RefreshDEDealsFromCache("Forever-EU")
	check(SE.deDealsByKey["de:57001"].deValue == 42000 and SE.deDealsByKey["de:57001"].profitPerUnit == 27000
		and SE.deDealsByKey["de:57002"] ~= nil and SE.deDealsByKey["de:57002"].profitPerUnit == 2400,
		"AS +20% RefreshDEDealsFromCache recalculates existing deals and promotes marginal gear")
	SE.SetOption("deUseArcaneSalvager", false)
	SE.RefreshDEDealsFromCache("Forever-EU")
	check(SE.deDealsByKey["de:57001"].deValue == 35000 and SE.deDealsByKey["de:57002"] == nil,
		"Turning AS +20% off updates existing DE values back to baseline net and prunes unprofitable AS-only rows")

	-- 10d. Live Check + scaled itemLink ilvl + PlaceBid buyout completion
	local deDeal = {
		idKey = "de:57002",
		mode = "de",
		kind = "item",
		itemID = 57002,
		ahPrice = 24000,
		deNet = 22000,
		deAsNet = 26400,
		deValue = 22000,
		status = "unverified",
	}
	mockItemSearchResults[57002] = {
		{ auctionID = 9101, buyoutAmount = 10000, quantity = 1, containsOwnerItem = true, itemLink = "|cff0070dd|Hitem:57002::::::99:0:60|h[Scaled Rare Axe]|h|r" },
		{ auctionID = 9102, buyoutAmount = 30000, quantity = 1, containsOwnerItem = false, itemLink = "|cff0070dd|Hitem:57002::::::99:0:60|h[Scaled Rare Axe]|h|r" },
	}
	SE.atAH = true
	check(SE.HandleDEAction(deDeal) == true and deDeal.status == "checking",
		"StartDECheck initiates live AH check on DE deal")
	SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57002 })
	check(deDeal.status == "ready_to_buy" and deDeal.auctionID == 9102
		and deDeal.deValue == 48000 and deDeal.profitPerUnit == 18000,
		"applyDEItemRows skips owner listing, evaluates scaled itemLink DE value (48k vs 30k = +18k), and marks ready_to_buy")
	ahCalls = {}
	check(SE.HandleDEAction(deDeal) == true and ahCalls[1] and ahCalls[1].fn == "PlaceBid"
		and ahCalls[1].auctionID == 9102 and ahCalls[1].amount == 30000,
		"ExecuteDEBuy submits synchronous PlaceBid on verified DE listing")
	SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9102)
	check(deDeal.status == "bought", "AUCTION_HOUSE_PURCHASE_COMPLETED sets DE deal status to bought")

	-- 10e. Snapshot scan & DismissDeal & ClearDEDeals & ResetSessionStats
	snapshotRawItems[57001] = { minBuyout = 12000, marketValue = 18000, qty = 2 }
	SE.ScanSnapshotForDEDeals("Forever-EU", { deMinProfitCopper = 1000 })
	check(SE.deDealsByKey["de:57001"] ~= nil and SE.deDealsByKey["de:57001"].source == "Snapshot"
		and SE.deDealsByKey["de:57001"].profitPerUnit == 23000,
		"ScanSnapshotForDEDeals evaluates snapshot buyouts against expected DE value")
	check(SE.DismissDeal(SE.deDealsByKey["de:57001"]) == true and SE.deDealsByKey["de:57001"] == nil,
		"DismissDeal removes DE deal")
	SE.ClearDEDeals()
	check(#SE.GetDEDeals() == 0, "ClearDEDeals empties all DE deals")
	SE.ResetSessionStats()
	check(SE.GetSessionStats().deDealsFound == 0, "ResetSessionStats clears deDealsFound counter")

	-- 10f. Disenchant Sniper Buy Moat (Snapshot Depth / ahLots / multi-listing Live Check queue)
	local origSnapDepth = ns.Pricing.GetItemSnapshotDepth
	local origSnapMeta = ns.Pricing.GetSnapshotMeta
	local origAhLots = MerchantMasterDB.ahLots
	ns.Pricing.GetItemSnapshotDepth = function(itemID)
		if itemID == 57001 then
			return {
				{ price = 15000, qty = 2 },
				{ price = 25000, qty = 2 },
				{ price = 40000, qty = 5 }, -- above 35000 DE net -> wall
			}
		end
		return nil
	end
	ns.Pricing.GetSnapshotMeta = function() return { updatedAt = 1000 } end
	snapshotRawItems[57001] = { minBuyout = 15000, marketValue = 25000, qty = 9 }
	SE.ClearDEDeals()
	SE.ScanSnapshotForDEDeals("Forever-EU", { deMinProfitCopper = 1000 })
	local moatDeal = SE.deDealsByKey["de:57001"]
	check(moatDeal ~= nil and moatDeal.depthVerified == true
		and moatDeal.profitableQty == 4 and moatDeal.listedQty == 9
		and moatDeal.totalCost == 80000 and moatDeal.totalRevenue == 140000
		and moatDeal.totalProfit == 60000 and moatDeal.wallPrice == 40000,
		"Snapshot Depth computes exact DE Buy Moat (4/9 qty, 80k cost, 140k rev, 60k profit, 40k wall)")

	-- Fresh ahLots overrides older Snapshot Depth when AS +20% enables higher tier (40k < 42k AS DE)
	MerchantMasterDB.ahLots = {
		["Forever-EU"] = {
			[57001] = {
				at = 2000,
				lots = {
					{ price = 15000, qty = 1 },
					{ price = 38000, qty = 3 },
					{ price = 50000, qty = 2 },
				},
			},
		},
	}
	SE.SetOption("deUseArcaneSalvager", true)
	SE.RefreshDEDealsFromCache("Forever-EU")
	moatDeal = SE.deDealsByKey["de:57001"]
	check(moatDeal.profitableQty == 4 and moatDeal.listedQty == 9
		and moatDeal.totalCost == 129000 and moatDeal.totalRevenue == 168000
		and moatDeal.totalProfit == 39000 and moatDeal.wallPrice == 50000,
		"Newer ahLots + AS +20% recalculates DE Buy Moat dynamically in RefreshDEDealsFromCache")
	MerchantMasterDB.ahLots = origAhLots
	ns.Pricing.GetItemSnapshotDepth = origSnapDepth
	ns.Pricing.GetSnapshotMeta = origSnapMeta
	SE.SetOption("deUseArcaneSalvager", false)

	-- Live Check populates sequential multi-listing buyQueue & pops one per PlaceBid completion
	mockItemSearchResults[57001] = {
		{ auctionID = 9201, buyoutAmount = 15000, quantity = 1, containsOwnerItem = false, itemLink = mockItemInfo[57001][2] },
		{ auctionID = 9202, buyoutAmount = 25000, quantity = 1, containsOwnerItem = false, itemLink = mockItemInfo[57001][2] },
		{ auctionID = 9203, buyoutAmount = 40000, quantity = 1, containsOwnerItem = false, itemLink = mockItemInfo[57001][2] }, -- wall
	}
	check(SE.HandleDEAction(moatDeal) == true and moatDeal.status == "checking",
		"Live Check initiates on multi-listing DE moat deal")
	SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 57001 })
	check(moatDeal.status == "ready_to_buy" and type(moatDeal.buyQueue) == "table" and #moatDeal.buyQueue == 2
		and moatDeal.profitableQty == 2 and moatDeal.listedQty == 3
		and moatDeal.totalCost == 40000 and moatDeal.totalRevenue == 70000 and moatDeal.totalProfit == 30000,
		"applyDEItemRows builds sorted multi-listing buyQueue (2 profitable / 3 listed, 30k total profit)")
	ahCalls = {}
	check(SE.HandleDEAction(moatDeal) == true and ahCalls[1].auctionID == 9201 and ahCalls[1].amount == 15000,
		"First ExecuteDEBuy bids on cheapest listing in buyQueue (9201)")
	SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9201)
	check(moatDeal.status == "ready_to_buy" and #moatDeal.buyQueue == 1
		and moatDeal.auctionID == 9202 and moatDeal.profitableQty == 1 and moatDeal.totalProfit == 10000,
		"Completing first DE queue buy advances to second profitable listing cleanly")
	ahCalls = {}
	check(SE.HandleDEAction(moatDeal) == true and ahCalls[1].auctionID == 9202 and ahCalls[1].amount == 25000,
		"Second ExecuteDEBuy bids on next listing in buyQueue (9202)")
	SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9202)
	check(moatDeal.status == "bought" and #moatDeal.buyQueue == 0,
		"Completing final DE queue listing transitions deal status to bought")
	mockItemSearchResults[57001] = nil
	SE.ClearDEDeals()

	snapshotRawItems[57001] = nil
	mockItemSearchResults[57002] = nil
	ns.GetItemDEBreakdown = origGetDEBreakdown
	ns.DE_NON_DISENCHANTABLE = origDENonDE
end

-------------------------------------------------------------------------------
-- 11. DE 2-Stage Pre-Filter, Coverage Telemetry & StartDEEquipmentBrowseScan
-------------------------------------------------------------------------------
do
	local origGetDEBreakdown = ns.GetItemDEBreakdown
	local origDefaultDEBreakdown = ns._defaultGetItemDEBreakdown
	local origIsDE = ns.IsItemDisenchantable
	local origFastEV = ns.GetFastDEExpectedValue
	local origHasObs = ns.HasDEObservations
	local origEquipPacked = ns.DE_EQUIP_PACKED
	local origSnapDepth = ns.Pricing.GetItemSnapshotDepth
	local origMarketScan = ns.MarketScan

	local breakdownCalls = {}
	local depthCalls = {}
	local hintSeen = {}

	mockItemInstant[58001] = { "INVTYPE_CHEST", 4 }
	mockItemInstant[58002] = { "INVTYPE_WEAPON", 2 }
	mockItemInstant[58003] = { "INVTYPE_HAND", 4 }
	mockItemInstant[58004] = { "INVTYPE_FEET", 4 }
	mockItemInstant[58005] = { "INVTYPE_WRIST", 4 }
	mockItemInstant[58006] = { "INVTYPE_LEGS", 4 }
	mockItemInfo[58001] = { "Cheap DE Chest", "|cff1eff00|Hitem:58001|h[Cheap DE Chest]|h|r", 2, 5000, 1 }
	mockItemInfo[58002] = { "Overpriced DE Blade", "|cff0070dd|Hitem:58002|h[Overpriced DE Blade]|h|r", 3, 9000, 1 }
	mockItemInfo[58003] = { "Observed DE Gloves", "|cff1eff00|Hitem:58003|h[Observed DE Gloves]|h|r", 2, 4000, 1 }
	mockItemInfo[58004] = { "Uncached Stage1 Boots", "|cff1eff00|Hitem:58004|h[Uncached Stage1 Boots]|h|r", 2, 3000, 1 }
	mockItemInfo[58005] = { "Packed High-Price Bracers", "|cffa335ee|Hitem:58005|h[Packed High-Price Bracers]|h|r", 4, 25000, 1 }
	mockItemInfo[58006] = { "Hint High-Price Greaves", "|cffa335ee|Hitem:58006|h[Hint High-Price Greaves]|h|r", 4, 25000, 1 }

	local stage1Meta = {
		[58001] = { classID = 4, className = "Armor", quality = 2, ilvl = 52 },
		[58002] = { classID = 2, className = "Weapon", quality = 3, ilvl = 55 },
		[58003] = { classID = 4, className = "Armor", quality = 2, ilvl = 44 },
		[58004] = { classID = 4, className = "Armor", quality = 2, ilvl = 48 },
		[58005] = { classID = 4, className = "Armor", quality = 4, ilvl = 65 },
		[58006] = { classID = 4, className = "Armor", quality = 4, ilvl = 66 },
	}
	ns.DE_EQUIP_PACKED = { [58005] = 12345 }

	ns.IsItemDisenchantable = function(itemID, itemLink, hintMeta)
		if hintMeta then
			hintSeen[itemID] = { quality = hintMeta.quality, ilvl = hintMeta.ilvl }
		end
		if hideItemInfo[itemID] and not (ns.DE_EQUIP_PACKED and ns.DE_EQUIP_PACKED[itemID])
			and not (hintMeta and hintMeta.quality and hintMeta.ilvl and hintMeta.ilvl > 0) then
			return nil, "uncached", nil
		end
		local m = stage1Meta[itemID]
		if not m then return false, "ineligible", nil end
		return true, nil, m
	end
	ns.HasDEObservations = function(itemID)
		return itemID == 58003
	end
	ns.GetFastDEExpectedValue = function(classID, quality, ilvl, useAS, applyCut)
		if ilvl == 52 then return 30000, false end      -- 58001: profitable vs 10k
		if ilvl == 55 then return 20000, true end       -- 58002: unprofitable vs 50k, estimated!
		if ilvl == 44 then return 5000, false end       -- 58003: would look unprofitable, but hasObs=true forces Stage 2!
		if ilvl == 48 then return 25000, true end       -- 58004: profitable once resolved, estimated!
		if ilvl == 65 then return 7000000, false end    -- 58005: >500g packed bypass, profitable vs 600g!
		if ilvl == 66 then return 7000000, false end    -- 58006: >500g hintMeta bypass, profitable vs 600g!
		return nil, false
	end
	local defaultBreakdownFn = function(itemID, itemLink, applyAHCut, hintMeta)
		breakdownCalls[itemID] = (breakdownCalls[itemID] or 0) + 1
		if hideItemInfo[itemID] and not (ns.DE_EQUIP_PACKED and ns.DE_EQUIP_PACKED[itemID])
			and not (hintMeta and hintMeta.quality and hintMeta.ilvl and hintMeta.ilvl > 0) then
			return nil, "uncached"
		end
		if itemID == 58001 then
			return { quality = 2, ilvl = 52, className = "Armor", netCopper = 30000, asNetCopper = 36000, primarySummary = "75% Dream Dust", isEstimated = false, outcomes = {} }, nil
		elseif itemID == 58002 then
			return { quality = 3, ilvl = 55, className = "Weapon", netCopper = 20000, asNetCopper = 24000, primarySummary = "100% Large Brilliant Shard", isEstimated = true, estimateReason = "clamped_ilvl", outcomes = {} }, nil
		elseif itemID == 58003 then
			return { quality = 2, ilvl = 44, className = "Armor", netCopper = 28000, asNetCopper = 33600, primarySummary = "80% Vision Dust", isEstimated = false, outcomes = {} }, nil
		elseif itemID == 58004 then
			return { quality = 2, ilvl = 48, className = "Armor", netCopper = 25000, asNetCopper = 30000, primarySummary = "75% Dream Dust", isEstimated = true, estimateReason = "fallback_bracket", outcomes = {} }, nil
		elseif itemID == 58005 then
			return { quality = 4, ilvl = 65, className = "Armor", netCopper = 7000000, asNetCopper = 8400000, primarySummary = "100% Nexus Crystal", isEstimated = false, outcomes = {} }, nil
		elseif itemID == 58006 then
			return { quality = 4, ilvl = 66, className = "Armor", netCopper = 7000000, asNetCopper = 8400000, primarySummary = "100% Nexus Crystal", isEstimated = false, outcomes = {} }, nil
		end
		return nil, "ineligible"
	end
	ns._defaultGetItemDEBreakdown = defaultBreakdownFn
	ns.GetItemDEBreakdown = defaultBreakdownFn
	ns.Pricing.GetItemSnapshotDepth = function(itemID)
		depthCalls[itemID] = (depthCalls[itemID] or 0) + 1
		return nil
	end

	-- 11a. Stage 1 skips GetItemDEBreakdown & Buy Moat on unprofitable 58002; runs Stage 2 on profitable 58001, observed 58003,
	--      packed >500g 58005, and hintMeta >500g 58006; queues uncached 58004 and tracks deScanStats accurately.
	SE.ClearDEDeals()
	SE.SetOption("deMinProfitCopper", 1000)
	SE.SetOption("deUseArcaneSalvager", false)
	hideItemInfo[58004] = true
	hideItemInfo[58005] = true
	hideItemInfo[58006] = true
	SE.IngestBrowseBatch({
		{ itemID = 58001, minPrice = 10000,   totalQuantity = 1, quality = 2, isCommodity = false, itemKey = { itemID = 58001, itemLevel = 52, itemSuffix = 0, battlePetSpeciesID = 0 } },
		{ itemID = 58002, minPrice = 50000,   totalQuantity = 1, quality = 3, isCommodity = false, itemKey = { itemID = 58002, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 } },
		{ itemID = 58003, minPrice = 12000,   totalQuantity = 1, quality = 2, isCommodity = false, itemKey = { itemID = 58003, itemLevel = 44, itemSuffix = 0, battlePetSpeciesID = 0 } },
		{ itemID = 58004, minPrice = 8000,    totalQuantity = 1, quality = 2, isCommodity = false },
		{ itemID = 58005, minPrice = 6000000, totalQuantity = 1, quality = 4, isCommodity = false }, -- >500g uncached, kept via DE_EQUIP_PACKED
		{ itemID = 58006, minPrice = 6000000, totalQuantity = 1, quality = 4, isCommodity = false, itemKey = { itemID = 58006, itemLevel = 66, itemSuffix = 0, battlePetSpeciesID = 0 } }, -- >500g uncached, kept via hintMeta
	}, "Forever-EU")
	SE.OnBrowseScanComplete("Forever-EU", false)

	check((breakdownCalls[58002] or 0) == 0 and (depthCalls[58002] or 0) == 0,
		"Stage 1 fast EV pre-filter skipped GetItemDEBreakdown and Buy Moat on unprofitable 58002")
	check((breakdownCalls[58001] or 0) == 1 and (breakdownCalls[58003] or 0) == 1,
		"Stage 2 ran GetItemDEBreakdown on profitable 58001 and observed 58003")
	check((breakdownCalls[58005] or 0) == 1 and (breakdownCalls[58006] or 0) == 1,
		"MAX_DE_LOAD_PRICE bypassed cleanly for DE_EQUIP_PACKED (58005) and full hintMeta (58006)")
	check(hintSeen[58001] and hintSeen[58001].quality == 2 and hintSeen[58001].ilvl == 52,
		"hintMeta populated from browse row quality and itemKey.itemLevel")
	local st1 = SE.GetDEScanStats()
	check(st1.totalSeen == 6 and st1.equipScanned == 5 and st1.estimated == 1
		and st1.uncachedPending == 1 and st1.profitable == 4,
		"SE.deScanStats accurately counted totalSeen=6, equipScanned=5, estimated=1, uncachedPending=1, profitable=4 (got "
			.. tostring(st1.totalSeen) .. "/" .. tostring(st1.equipScanned) .. "/" .. tostring(st1.estimated)
			.. "/" .. tostring(st1.uncachedPending) .. "/" .. tostring(st1.profitable) .. ")")

	-- 11b. Resolving uncached 58004 increments equipScanned & estimated once, clears uncachedPending, stamps deal.isEstimated
	hideItemInfo[58004] = nil
	SE.OnEvent("GET_ITEM_INFO_RECEIVED", 58004, true)
	local resolvedDeal = SE.deDealsByKey["de:58004"]
	check(resolvedDeal ~= nil and resolvedDeal.isEstimated == true and resolvedDeal.estimateReason == "fallback_bracket",
		"Resolved DE deal stamped isEstimated=true and estimateReason='fallback_bracket'")
	local st2 = SE.GetDEScanStats()
	check(st2.equipScanned == 6 and st2.estimated == 2 and st2.uncachedPending == 0 and st2.profitable == 5,
		"GET_ITEM_INFO_RECEIVED updated deScanStats to equipScanned=6, estimated=2, uncachedPending=0, profitable=5")

	-- 11c. Monkey-patched ns.GetItemDEBreakdown bypasses Stage 1 fast pre-filter seamlessly
	local mockOverrideCalls = 0
	ns.GetItemDEBreakdown = function(itemID)
		mockOverrideCalls = mockOverrideCalls + 1
		if itemID == 58002 then
			return { quality = 3, ilvl = 55, className = "Weapon", netCopper = 90000, asNetCopper = 108000, primarySummary = "Mocked Shard", outcomes = {} }, nil
		end
		return nil, "ineligible"
	end
	SE.ClearDEDeals()
	SE.IngestBrowseBatch({
		{ itemID = 58002, minPrice = 50000, totalQuantity = 1, quality = 3, isCommodity = false },
	}, "Forever-EU")
	SE.OnBrowseScanComplete("Forever-EU", false)
	check(mockOverrideCalls == 1 and SE.deDealsByKey["de:58002"] ~= nil and SE.deDealsByKey["de:58002"].profitPerUnit == 40000,
		"Monkey-patched ns.GetItemDEBreakdown bypassed Stage 1 and evaluated deal identically")
	ns.GetItemDEBreakdown = defaultBreakdownFn

	-- 11d. SE.StartDEEquipmentBrowseScan guards ah_closed & cart_buyer_busy, prefers StartEquipmentBrowseScan, falls back to EnsureBrowseRunning
	local equipCalls = 0
	local fallbackCalls = 0
	local lastDEStatus = nil
	SE.SetListener(function(ev, payload)
		if ev == "de_status" then lastDEStatus = payload end
	end)
	ns.MarketScan = {
		StartEquipmentBrowseScan = function()
			equipCalls = equipCalls + 1
			return true
		end,
		EnsureBrowseRunning = function()
			fallbackCalls = fallbackCalls + 1
			return true
		end,
	}

	SE.atAH = false
	local okClosed, errClosed = SE.StartDEEquipmentBrowseScan()
	check(okClosed == false and errClosed == "ah_closed" and equipCalls == 0,
		"StartDEEquipmentBrowseScan guards ah_closed when AH is closed")

	SE.atAH = true
	mockCartBuyerActive = true
	local okBusy, errBusy = SE.StartDEEquipmentBrowseScan()
	check(okBusy == false and errBusy == "cart_buyer_busy" and equipCalls == 0,
		"StartDEEquipmentBrowseScan guards cart_buyer_busy when Cart Buyer is active")
	mockCartBuyerActive = false

	-- Seed a stale DE deal to verify clearStaleDEDeals + stats reset
	SE.deDeals[1] = { idKey = "de:999991", itemID = 999991, profitPerUnit = 5000, totalProfit = 5000 }
	SE.deDealsByKey["de:999991"] = SE.deDeals[1]
	local okEquip, modeEquip = SE.StartDEEquipmentBrowseScan()
	check(okEquip == true and modeEquip == "equipment_browse" and equipCalls == 1 and fallbackCalls == 0,
		"StartDEEquipmentBrowseScan preferred ns.MarketScan.StartEquipmentBrowseScan()")
	check(SE.deDealsByKey["de:999991"] == nil, "StartDEEquipmentBrowseScan cleared stale DE deals")
	local stEquip = SE.GetDEScanStats()
	check(stEquip.source == "Equipment Browse" and stEquip.totalSeen == 0 and stEquip.equipScanned == 0
		and stEquip.profitable == 0 and stEquip.uncachedPending == 0 and stEquip.lastAt ~= nil,
		"StartDEEquipmentBrowseScan reset SE.deScanStats with source='Equipment Browse'")
	check(type(lastDEStatus) == "table" and lastDEStatus.message == "Scanning all AH equipment for disenchant deals...",
		"StartDEEquipmentBrowseScan emitted de_status notification")

	-- Fallback to EnsureBrowseRunning when StartEquipmentBrowseScan is absent
	ns.MarketScan.StartEquipmentBrowseScan = nil
	local okFallback, modeFallback = SE.StartDEEquipmentBrowseScan()
	check(okFallback == true and modeFallback == "full_browse" and fallbackCalls == 1,
		"StartDEEquipmentBrowseScan fell back to ns.MarketScan.EnsureBrowseRunning() cleanly")

	-- 11e. applyDEItemRows forwards rowHint (ilvl + quality) from info.itemKey/info.quality (with deal fallback)
	ns.MarketScan = nil
	local capturedRowHints = {}
	ns.GetItemDEBreakdown = function(itemID, itemLink, applyAHCut, hintMeta)
		capturedRowHints[#capturedRowHints + 1] = {
			itemID = itemID,
			ilvl = hintMeta and hintMeta.ilvl or nil,
			quality = hintMeta and hintMeta.quality or nil,
		}
		return {
			quality = (hintMeta and hintMeta.quality) or 3,
			ilvl = (hintMeta and hintMeta.ilvl) or 55,
			className = "Weapon",
			netCopper = 45000,
			asNetCopper = 54000,
			primarySummary = "100% Large Brilliant Shard",
			outcomes = {},
		}, nil
	end
	local hintCheckDeal = {
		idKey = "de:58002:55:0:0",
		mode = "de",
		kind = "item",
		itemID = 58002,
		itemKey = { itemID = 58002, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 },
		quality = 3,
		ahPrice = 20000,
		deNet = 45000,
		deAsNet = 54000,
		deValue = 45000,
		status = "unverified",
	}
	mockItemSearchResults[58002] = {
		{
			auctionID = 9301,
			buyoutAmount = 20000,
			quantity = 1,
			containsOwnerItem = false,
			quality = 4,
			itemKey = { itemID = 58002, itemLevel = 62, itemSuffix = 0, battlePetSpeciesID = 0 },
			itemLink = "|cffa335ee|Hitem:58002::::::99:0:62|h[Scaled Epic Blade]|h|r",
		},
		{
			auctionID = 9302,
			buyoutAmount = 22000,
			quantity = 1,
			containsOwnerItem = false,
			itemLink = "|cff0070dd|Hitem:58002|h[Base Rare Blade]|h|r",
		},
	}
	SE.atAH = true
	check(SE.HandleDEAction(hintCheckDeal) == true and hintCheckDeal.status == "checking",
		"StartDECheck initiated for scaled rowHint forwarding regression test")
	SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 58002, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 })
	check(#capturedRowHints == 2
		and capturedRowHints[1].ilvl == 62 and capturedRowHints[1].quality == 4
		and capturedRowHints[2].ilvl == 55 and capturedRowHints[2].quality == 3,
		"applyDEItemRows forwarded rowHint.ilvl & rowHint.quality from info.itemKey/info.quality and fell back to deal.itemKey/deal.quality")
	mockItemSearchResults[58002] = nil

	-- 11f. hydrateSnapshotItems honors ns.IsLocalSnapshotSuppressed() even when ns.snapshotParsed is already hydrated
	local origSuppressed = ns.IsLocalSnapshotSuppressed
	SE.ClearVendorDeals()
	SE.ClearDEDeals()
	SE.PruneBrowseCache("Forever-EU")
	snapshotRawItems[58001] = { minBuyout = 10000, marketValue = 25000, qty = 2 }
	ns.IsLocalSnapshotSuppressed = function() return true end
	local supShortlist = SE.BuildGapShortlist({ econ = "Forever-EU", minDailySales = 1, minProfitCopper = 100 })
	local supVendor = SE.ScanSnapshotForVendorDeals("Forever-EU", { minProfitCopper = 100 })
	local supDE = SE.ScanSnapshotForDEDeals("Forever-EU", { deMinProfitCopper = 100 })
	check(#supShortlist == 0 and #supVendor == 0 and #supDE == 0,
		"hydrateSnapshotItems returns nil when ns.IsLocalSnapshotSuppressed() is true (0 snapshot deals leaked)")
	snapshotRawItems[58001] = nil
	ns.IsLocalSnapshotSuppressed = origSuppressed

	SE.SetListener(nil)
	SE.ClearDEDeals()
	hideItemInfo[58004] = nil
	hideItemInfo[58005] = nil
	hideItemInfo[58006] = nil
	ns.GetItemDEBreakdown = origGetDEBreakdown
	ns._defaultGetItemDEBreakdown = origDefaultDEBreakdown
	ns.IsItemDisenchantable = origIsDE
	ns.GetFastDEExpectedValue = origFastEV
	ns.HasDEObservations = origHasObs
	ns.DE_EQUIP_PACKED = origEquipPacked
	ns.Pricing.GetItemSnapshotDepth = origSnapDepth
	ns.MarketScan = origMarketScan
end

-------------------------------------------------------------------------------
-- 12. Disenchant Sniper 5% AH Cut Toggle (`deApplyAHCut`) & UI_Sniper Verification
-------------------------------------------------------------------------------
do
	local origGetDEBD = ns.GetItemDEBreakdown
	local origDefaultDEBD = ns._defaultGetItemDEBreakdown
	local origIsDE = ns.IsItemDisenchantable
	local origFastEV = ns.GetFastDEExpectedValue
	local origHasObs = ns.HasDEObservations
	local origCreateFrame = _G.CreateFrame
	local origGameTooltip = _G.GameTooltip
	local origUIParent = _G.UIParent
	local origAHF = _G.AuctionHouseFrame
	local origUISniper = ns.UISniper
	local origSniperProvider = ns.sniperProvider

	-- 12a. Engine default & exact formula: profitPerUnit == floor(deGross * 0.95 + 0.5) - ahPrice (ON) vs deGross - ahPrice (OFF)
	SE.ClearDEDeals()
	SE.PruneBrowseCache("Forever-EU")
	SE.SetOption("deMinProfitCopper", 100)
	SE.SetOption("deMinRoiPct", 0)
	SE.SetOption("deUseArcaneSalvager", false)
	SE.SetOption("deQualityFilter", "all")

	check(SE.GetSettings().deApplyAHCut == true, "deApplyAHCut must default to true (ON)")

	mockItemInfo[59001] = { "AH Cut Blade", "|cff1eff00|Hitem:59001|h[AH Cut Blade]|h|r", 2, 1000, 1 }
	mockItemInfo[59002] = { "Marginal DE Helm", "|cff1eff00|Hitem:59002|h[Marginal DE Helm]|h|r", 2, 1000, 1 }
	mockItemInstant[59001] = { "INVTYPE_WEAPON", 2 }
	mockItemInstant[59002] = { "INVTYPE_HEAD", 4 }

	ns._defaultGetItemDEBreakdown = nil
	ns.IsItemDisenchantable = nil
	ns.GetFastDEExpectedValue = nil
	ns.HasDEObservations = nil
	ns.GetItemDEBreakdown = function(itemID)
		if itemID == 59001 or itemID == 59002 then
			return {
				quality = 2,
				ilvl = 40,
				className = (itemID == 59001) and "Weapon" or "Armor",
				grossCopper = 10000,
				asGrossCopper = 12000,
				netCopper = 9500,
				asNetCopper = 11400,
				minNetCopper = 9500,
				maxNetCopper = 9500,
				primarySummary = "100% Vision Dust",
				outcomes = {
					{ matID = 11137, name = "Vision Dust", matRate = 1.0, amountOfMats = 1.0, evGross = 10000, evNet = 9500, evNetRounded = 9500, evAsNetRounded = 11400, evAsGrossRounded = 12000 },
				},
			}, nil
		end
		return nil, "ineligible"
	end

	-- 59001: ahPrice=8000, deGross=10000 -> ON profit = 9500-8000 = 1500 (NOT 1900!); OFF profit = 10000-8000 = 2000
	-- 59002: ahPrice=9700, deGross=10000 -> suppressed when ON (9500 <= 9700), promoted when OFF (10000-9700 = 300 >= 100)
	SE.IngestBrowseBatch({
		{ itemID = 59001, minPrice = 8000, totalQuantity = 2, quality = 2, isCommodity = false,
			itemLink = "|cff1eff00|Hitem:59001|h[AH Cut Blade]|h|r" },
		{ itemID = 59002, minPrice = 9700, totalQuantity = 1, quality = 2, isCommodity = false,
			itemLink = "|cff1eff00|Hitem:59002|h[Marginal DE Helm]|h|r" },
	}, "Forever-EU")
	SE.OnBrowseScanComplete("Forever-EU", false)

	local d1 = SE.deDealsByKey["de:59001"]
	check(d1 ~= nil, "59001 profitable with 5% AH cut ON")
	check(SE.deDealsByKey["de:59002"] == nil, "Marginal 59002 (ah=9700, net=9500, gross=10000) suppressed while deApplyAHCut=true")
	check(d1.ahPrice == 8000 and d1.deDisplayValue == 10000 and d1.deGross == 10000
		and d1.profitPerUnit == math.floor(10000 * 0.95 + 0.5) - 8000 and d1.profitPerUnit == 1500,
		"With deApplyAHCut=true: ahPrice=8000, deDisplayValue=10000, profitPerUnit=1500 (5% cut on DE mat value, not profit)")

	-- Toggle OFF -> 59001 keeps ahPrice=8000 & deDisplayValue=10000, profit becomes 2000; marginal 59002 appears!
	SE.SetOption("deApplyAHCut", false)
	SE.RefreshDEDealsFromCache("Forever-EU")
	d1 = SE.deDealsByKey["de:59001"]
	local d2 = SE.deDealsByKey["de:59002"]
	check(d1 ~= nil and d1.ahPrice == 8000 and d1.deDisplayValue == 10000
		and d1.profitPerUnit == 10000 - 8000 and d1.profitPerUnit == 2000,
		"With deApplyAHCut=false: ahPrice & DE Value stay identical (8000 / 10000), profitPerUnit becomes 2000")
	check(d2 ~= nil and d2.ahPrice == 9700 and d2.deDisplayValue == 10000 and d2.profitPerUnit == 300,
		"Turning deApplyAHCut OFF promotes marginal 59002 from browseCache (profitPerUnit=300)")

	-- With AS +20% ON: deDisplayValue=12000 (deAsGross) in both states, profit = floor(12000*0.95+0.5)-8000 = 3400 (ON) vs 4000 (OFF)
	SE.SetOption("deUseArcaneSalvager", true)
	SE.RefreshDEDealsFromCache("Forever-EU")
	d1 = SE.deDealsByKey["de:59001"]
	check(d1.deDisplayValue == 12000 and d1.profitPerUnit == 4000,
		"AS +20% with deApplyAHCut=false uses deAsGross=12000 and profit=4000")
	SE.SetOption("deApplyAHCut", true)
	SE.RefreshDEDealsFromCache("Forever-EU")
	d1 = SE.deDealsByKey["de:59001"]
	check(d1.deDisplayValue == 12000 and d1.profitPerUnit == math.floor(12000 * 0.95 + 0.5) - 8000 and d1.profitPerUnit == 3400,
		"AS +20% with deApplyAHCut=true keeps deDisplayValue=12000 and sets profit=3400")

	-- Toggle AS back OFF -> marginal 59002 prunes cleanly!
	SE.SetOption("deUseArcaneSalvager", false)
	SE.RefreshDEDealsFromCache("Forever-EU")
	check(SE.deDealsByKey["de:59002"] == nil and SE.deDealsByKey["de:59001"].profitPerUnit == 1500,
		"Turning deApplyAHCut back ON prunes marginal 59002 and restores 59001 profit=1500")

	-- 12b. UI_Sniper verification: deView.filters.applyAHCut exists, defaults checked, toggles math & onRowTooltip
	local uiFrames = {}
	local function makeUIWidget(frameType, name, parent)
		local w = {
			_type = frameType,
			_name = name,
			_parent = parent,
			_shown = true,
			_enabled = true,
			_checked = false,
			_text = "",
			_width = (parent == nil) and 980 or 160,
			_height = (parent == nil) and 620 or ((frameType == "Frame") and 500 or 26),
			_scripts = {},
			_events = {},
			_points = {},
			_children = {},
		}
		if parent and parent._children then parent._children[#parent._children + 1] = w end
		local methods = {
			SetSize = function(self, x, y) self._width = x; self._height = y end,
			SetWidth = function(self, x) self._width = x end,
			SetHeight = function(self, y) self._height = y end,
			GetWidth = function(self) return self._width end,
			GetHeight = function(self) return self._height end,
			GetStringWidth = function(self) return #(self._text or "") * 6 end,
			SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end,
			SetAllPoints = function(self, rel)
				if rel and rel._width then self._width = rel._width; self._height = rel._height end
			end,
			ClearAllPoints = function(self) self._points = {} end,
			GetPoint = function(self, i) return unpack(self._points[i or 1] or {}) end,
			Show = function(self) self._shown = true end,
			Hide = function(self) self._shown = false end,
			IsShown = function(self) return self._shown == true end,
			SetShown = function(self, v) self._shown = (v == true) end,
			SetEnabled = function(self, v) self._enabled = (v == true) end,
			IsEnabled = function(self) return self._enabled ~= false end,
			Enable = function(self) self._enabled = true end,
			Disable = function(self) self._enabled = false end,
			SetChecked = function(self, v) self._checked = (v == true) end,
			GetChecked = function(self) return self._checked == true end,
			SetText = function(self, t) self._text = tostring(t or "") end,
			GetText = function(self) return self._text end,
			SetTextColor = function() end,
			SetColorTexture = function() end,
			SetTexture = function() end,
			SetTexCoord = function() end,
			SetFont = function() return true end,
			SetFontString = function(self, fs) self.fs = fs end,
			SetJustifyH = function() end,
			SetJustifyV = function() end,
			SetWordWrap = function() end,
			SetMaxLines = function() end,
			SetShadowOffset = function() end,
			SetShadowColor = function() end,
			SetAutoFocus = function() end,
			SetMaxLetters = function() end,
			SetOrientation = function() end,
			SetMinMaxValues = function() end,
			SetValueStep = function() end,
			SetValue = function() end,
			GetValue = function() return 0 end,
			SetThumbTexture = function() end,
			EnableMouse = function() end,
			EnableMouseWheel = function() end,
			RegisterForClicks = function() end,
			RegisterEvent = function(self, ev) self._events[ev] = true end,
			SetParent = function(self, p) self._parent = p end,
			SetScript = function(self, k, fn) self._scripts[k] = fn end,
			GetScript = function(self, k) return self._scripts[k] end,
			HookScript = function(self, k, fn)
				local prev = self._scripts[k]
				self._scripts[k] = prev and function(...) prev(...) return fn(...) end or fn
			end,
			Click = function(self, btn)
				if self._type == "CheckButton" then
					self._checked = not self._checked
				end
				if self._scripts.OnClick then self._scripts.OnClick(self, btn or "LeftButton") end
			end,
			CreateTexture = function(self) return makeUIWidget("Texture", nil, self) end,
			CreateFontString = function(self) return makeUIWidget("FontString", nil, self) end,
		}
		for k, fn in pairs(methods) do w[k] = fn end
		uiFrames[#uiFrames + 1] = w
		return w
	end

	_G.CreateFrame = function(ft, nm, par) return makeUIWidget(ft, nm, par) end
	_G.UIParent = makeUIWidget("Frame", "UIParent", nil)
	_G.AuctionHouseFrame = makeUIWidget("Frame", "MockAuctionHouseFrame", nil)
	_G.AuctionHouseFrame:Show()
	local tipLines = {}
	_G.GameTooltip = {
		_lines = tipLines,
		SetOwner = function() end,
		ClearLines = function() for i = #tipLines, 1, -1 do tipLines[i] = nil end end,
		AddLine = function(_, l) tipLines[#tipLines + 1] = tostring(l or "") end,
		AddDoubleLine = function(_, l, r) tipLines[#tipLines + 1] = tostring(l or "") .. " | " .. tostring(r or "") end,
		SetHyperlink = function(_, link) tipLines[#tipLines + 1] = tostring(link or "") end,
		SetItemByID = function(_, id) tipLines[#tipLines + 1] = "item:" .. tostring(id) end,
		Show = function() end,
		Hide = function() end,
	}

	ns.UISniper = nil
	ns.sniperProvider = nil
	local uiChunk, uiErr = loadfile(mmDir .. "UI_Sniper.lua")
	check(uiChunk ~= nil, "UI_Sniper.lua compiled cleanly: " .. tostring(uiErr))
	uiChunk("MerchantMaster", ns)
	local UIS = ns.UISniper
	check(UIS ~= nil, "ns.UISniper mounted in Section 12")
	local hostRoot = makeUIWidget("Frame", "SniperHostRoot", _G.UIParent)
	hostRoot:SetSize(980, 620)
	UIS.Mount(hostRoot)
	UIS.Show("sniper_de")

	local ahCutCheck, ahCutRow = nil, nil
	for _, f in ipairs(uiFrames) do
		if f._type == "CheckButton" and f.label and f.label._text == "5% AH Cut" then
			ahCutCheck = f
		elseif f._deal and f._deal.idKey == "de:59001" and f:IsShown() then
			ahCutRow = f
		end
	end
	check(ahCutCheck ~= nil and ahCutCheck:GetChecked() == true,
		"UI_Sniper deView exposes '5% AH Cut' filter checkbox defaulted checked")
	check(ahCutRow ~= nil and ahCutRow.cells[4]:GetText() == "1g" and ahCutRow.cells[5]:GetText() == "+15s",
		"UI_Sniper DE row shows gross DE Value (1g) and 5%-cut Profit/Unit (+15s) when ON")

	-- Tooltip with 5% AH Cut ON shows Gross and -5% AH lines
	_G.GameTooltip:ClearLines()
	ahCutRow:GetScript("OnEnter")(ahCutRow)
	local tipOn = table.concat(tipLines, "\n")
	check(tipOn:find("Expected DE Value (Gross):", 1, true) ~= nil
		and tipOn:find("Expected DE Revenue (-5% AH):", 1, true) ~= nil,
		"UI_Sniper DE onRowTooltip shows Gross and -5% AH lines when ON")

	-- Click '5% AH Cut' OFF -> DE Value stays 1g, Profit/Unit updates to +20s, marginal 59002 appears, tooltip shows AH Cut: Off
	ahCutCheck:Click("LeftButton")
	check(SE.GetSettings().deApplyAHCut == false, "Clicking '5% AH Cut' OFF sets deApplyAHCut=false")
	local row59001Off, row59002Off = nil, nil
	for _, f in ipairs(uiFrames) do
		if f._deal and f:IsShown() then
			if f._deal.idKey == "de:59001" then row59001Off = f end
			if f._deal.idKey == "de:59002" then row59002Off = f end
		end
	end
	check(row59001Off ~= nil and row59001Off.cells[4]:GetText() == "1g" and row59001Off.cells[5]:GetText() == "+20s",
		"UI_Sniper DE row keeps DE Value 1g and updates Profit/Unit to +20s when OFF")
	check(row59002Off ~= nil, "UI_Sniper DE table renders marginal 59002 when '5% AH Cut' is turned OFF")

	_G.GameTooltip:ClearLines()
	row59001Off:GetScript("OnEnter")(row59001Off)
	local tipOff = table.concat(tipLines, "\n")
	check(tipOff:find("Expected DE Value (Gross):", 1, true) ~= nil
		and tipOff:find("Off (using gross mats)", 1, true) ~= nil
		and tipOff:find("-5% AH", 1, true) == nil,
		"UI_Sniper DE onRowTooltip shows Gross and 'Off (using gross mats)' when OFF")

	-- Click '5% AH Cut' back ON -> marginal 59002 prunes and 59001 reverts to +15s
	ahCutCheck:Click("LeftButton")
	check(SE.GetSettings().deApplyAHCut == true and SE.deDealsByKey["de:59002"] == nil,
		"Clicking '5% AH Cut' back ON sets deApplyAHCut=true and prunes marginal 59002")

	UIS.Hide()
	SE.ClearDEDeals()
	SE.SetOption("deMinRoiPct", 10)
	SE.PruneBrowseCache("Forever-EU")
	mockItemInfo[59001] = nil
	mockItemInfo[59002] = nil
	mockItemInstant[59001] = nil
	mockItemInstant[59002] = nil
	ns.GetItemDEBreakdown = origGetDEBD
	ns._defaultGetItemDEBreakdown = origDefaultDEBD
	ns.IsItemDisenchantable = origIsDE
	ns.GetFastDEExpectedValue = origFastEV
	ns.HasDEObservations = origHasObs
	_G.CreateFrame = origCreateFrame
	_G.GameTooltip = origGameTooltip
	_G.UIParent = origUIParent
	_G.AuctionHouseFrame = origAHF
	ns.UISniper = origUISniper
	ns.sniperProvider = origSniperProvider
end

-------------------------------------------------------------------------------
-- 10. Cycle 2 Regressions: H-WF-22/24/25 & H-PERF-13
-------------------------------------------------------------------------------
do
	-- H-WF-22 & H-WF-24: relistDurationHours allowlist + GetSettings type/finite validation
	local origSniperDB = _G.MerchantMasterDB.sniper
	_G.MerchantMasterDB.sniper = {
		minProfitCopper = "bad_num",
		minGapPct = "bad_pct",
		deMinProfitCopper = "bad_de_profit",
		maxQty = 0 / 0,
		relistDurationHours = 0 / 0,
		fastSellersFirst = "yes",
		gapScope = "bogus_scope",
		deQualityFilter = "legendary",
	}
	local sanitized = SE.GetSettings()
	check(type(sanitized.minProfitCopper) == "number" and sanitized.minProfitCopper == 10000,
		"H-WF-24: GetSettings resets string minProfitCopper to default 10000")
	check(type(sanitized.minGapPct) == "number" and sanitized.minGapPct == 15,
		"H-WF-24: GetSettings resets string minGapPct to default 15")
	check(type(sanitized.deMinProfitCopper) == "number" and sanitized.deMinProfitCopper == 1000,
		"H-WF-24: GetSettings resets string deMinProfitCopper to default 1000")
	check(sanitized.maxQty == sanitized.maxQty and sanitized.maxQty == 200,
		"H-WF-24: GetSettings resets NaN maxQty to default 200")
	check(sanitized.relistDurationHours == 8,
		"H-WF-24: GetSettings resets NaN relistDurationHours to default 8")
	check(sanitized.fastSellersFirst == true,
		"H-WF-24: GetSettings resets non-boolean fastSellersFirst to default true")
	check(SE.SetOption("relistDurationHours", 0) == false and SE.SetOption("relistDurationHours", 99) == false,
		"H-WF-22: SetOption rejects invalid relistDurationHours (0 and 99)")
	check(SE.SetOption("relistDurationHours", 24) == true and SE.GetSettings().relistDurationHours == 24,
		"H-WF-22: SetOption accepts valid relistDurationHours (24)")
	check(SE.GetForeverAuctionDeposit(1000, 1, 99, false) == 200 and SE.GetForeverAuctionDeposit(1000, 1, 0, false) == 200,
		"H-WF-22: GetForeverAuctionDeposit normalizes invalid durationHours (99/0) to 8h (200c)")
	local okEval = pcall(SE.EvaluateCommodityGap, 2447, { { unitPrice = 100, quantity = 10 }, { unitPrice = 500, quantity = 50 } }, { econ = "Forever-EU" })
	local okSnap = pcall(SE.ScanSnapshotForGapDeals, "Forever-EU")
	local okDE = pcall(SE.RefreshDEDealsFromCache, "Forever-EU")
	check(okEval and okSnap and okDE, "H-WF-24: Evaluators succeed cleanly after corrupt DB sanitization")

	-- H-WF-25: Economy tagging and cross-economy deal eviction
	SE.ClearDEDeals()
	SE.ClearVendorDeals()
	SE.PruneBrowseCache("Normal-Horde")
	SE.PruneBrowseCache("Hardcore-Alliance")
	local origGetDE = ns.GetItemDEBreakdown
	local origFastDE = ns.GetFastDEExpectedValue
	local origIsDE = ns.IsItemDisenchantable
	ns.IsItemDisenchantable = function(id) return id == 58901 end
	ns.GetFastDEExpectedValue = function(id) if id == 58901 then return 40000, 48000, 42105, 50526 end end
	ns.GetItemDEBreakdown = function(id)
		if id == 58901 then
			return {
				itemID = 58901, quality = 2, ilvl = 60, className = "Armor",
				grossCopper = 42105, netCopper = 40000, asGrossCopper = 50526, asNetCopper = 48000,
				primarySummary = "100% Test Dust", outcomes = {},
			}
		end
		return origGetDE and origGetDE(id) or nil
	end
	mockItemInfo[58901] = { "Horde Test Helm", "|cff1eff00|Hitem:58901|h[Horde Test Helm]|h|r", 2, 25000, 1 }
	mockItemInstant[58901] = { "INVTYPE_HEAD", 4 }

	SE.IngestBrowseBatch({
		{ itemID = 58901, itemKey = { itemID = 58901, itemLevel = 60 }, minPrice = 5000, totalQuantity = 1, quality = 2, isCommodity = false },
	}, "Normal-Horde")
	check(#SE.deDeals == 1 and SE.deDeals[1].economy == "Normal-Horde",
		"H-WF-25: DE deal tagged with economy 'Normal-Horde'")
	check(#SE.vendorDeals == 1 and SE.vendorDeals[1].economy == "Normal-Horde",
		"H-WF-25: Vendor deal tagged with economy 'Normal-Horde'")

	SE.IngestBrowseBatch({}, "Hardcore-Alliance")
	SE.RefreshDEDealsFromCache("Hardcore-Alliance")
	check(#SE.deDeals == 0 and #SE.vendorDeals == 0,
		"H-WF-25: Switching to 'Hardcore-Alliance' evicts stale 'Normal-Horde' DE & vendor deals")

	-- H-PERF-13: Bounded unresolved maps (<= MAX_UNRESOLVED) + AUCTION_HOUSE_CLOSED cleanup
	local bigBatch = {}
	for i = 1, 1200 do
		local id = 880000 + i
		hideItemInfo[id] = true
		bigBatch[i] = { itemID = id, itemKey = { itemID = id, itemLevel = 45 }, minPrice = 1000, totalQuantity = 1, quality = 2, isCommodity = false }
	end
	SE.IngestBrowseBatch(bigBatch, "Forever-EU")
	local unresVCount, unresDECount = 0, 0
	for _ in pairs(SE.unresolvedVendor) do unresVCount = unresVCount + 1 end
	for _ in pairs(SE.unresolvedDE) do unresDECount = unresDECount + 1 end
	check(unresVCount <= (SE.MAX_UNRESOLVED or 1000) and unresDECount <= (SE.MAX_UNRESOLVED or 1000),
		string.format("H-PERF-13: Unresolved maps bounded <= %d after 1,200 uncached items (v=%d, de=%d)",
			SE.MAX_UNRESOLVED or 1000, unresVCount, unresDECount))

	SE.browseCache["stale_old_item"] = { sig = "stale_old_item", itemID = 2447, minPrice = 100, totalQuantity = 1, economy = "Forever-EU", updatedAt = mockNow - 3600 }
	SE.browseCache["fresh_recent_item"] = { sig = "fresh_recent_item", itemID = 2447, minPrice = 100, totalQuantity = 1, economy = "Forever-EU", updatedAt = mockNow }
	SE.OnEvent("AUCTION_HOUSE_CLOSED")
	check(next(SE.unresolvedVendor) == nil and next(SE.unresolvedDE) == nil and SE.GetDEScanStats().uncachedPending == 0,
		"H-PERF-13: AUCTION_HOUSE_CLOSED clears pending unresolvedVendor/unresolvedDE maps")
	check(SE.browseCache["stale_old_item"] == nil and SE.browseCache["fresh_recent_item"] ~= nil,
		"H-PERF-13: AUCTION_HOUSE_CLOSED prunes stale (>30m) browseCache entries while keeping fresh entries")

	for i = 1, 1200 do hideItemInfo[880000 + i] = nil end
	SE.browseCache["fresh_recent_item"] = nil
	SE.PruneBrowseCache("Forever-EU")
	SE.PruneBrowseCache("Normal-Horde")
	SE.ClearDEDeals()
	SE.ClearVendorDeals()
	mockItemInfo[58901] = nil
	mockItemInstant[58901] = nil
	ns.GetItemDEBreakdown = origGetDE
	ns.GetFastDEExpectedValue = origFastDE
	ns.IsItemDisenchantable = origIsDE
	_G.MerchantMasterDB.sniper = origSniperDB
end

-- Cycle 4 Regression Tests: H-WF-27 (SE.MAX_DEALS=1000 cap) & SE.MAX_DRILL_CACHE=2000 bound
do
	check(SE.MAX_DEALS == 1000, "H-WF-27: SE.MAX_DEALS defaults to 1000")
	check(SE.MAX_DRILL_CACHE == 2000, "Cycle 4: SE.MAX_DRILL_CACHE defaults to 2000")

	local origSniperDB = _G.MerchantMasterDB.sniper
	local origGetDE = ns.GetItemDEBreakdown
	local origFastDE = ns.GetFastDEExpectedValue
	local origIsDE = ns.IsItemDisenchantable
	local origMaxDeals = SE.MAX_DEALS
	local origPurchase = SE.purchase
	local origPending = SE.pendingCheck

	_G.MerchantMasterDB.sniper = {
		vendorMinProfitCopper = 100,
		vendorIncludeCommodities = true,
		vendorAutoFromBrowse = true,
		deMinProfitCopper = 100,
		deMinRoiPct = 1,
		deAutoFromBrowse = true,
		deApplyAHCut = false,
		deIncludeArcaneShatter = false,
		deQualityFilter = "all",
	}
	ns.IsItemDisenchantable = function() return true end
	ns.GetFastDEExpectedValue = function(id)
		local idx = id - 910000
		if idx >= 1 and idx <= 2000 then
			local ev = 5000 + idx * 10
			return ev, ev, ev, ev
		end
		return nil
	end
	ns.GetItemDEBreakdown = function(id)
		local idx = id - 910000
		if idx >= 1 and idx <= 2000 then
			local ev = 5000 + idx * 10
			return {
				itemID = id, quality = 2, ilvl = 45, className = "Armor",
				grossCopper = ev, netCopper = ev, asGrossCopper = ev, asNetCopper = ev,
				primarySummary = "100% Strange Dust", outcomes = {},
			}
		end
		return nil
	end

	SE.ClearDEDeals()
	SE.ClearVendorDeals()
	SE.PruneBrowseCache("Forever-EU")

	-- Seed 1 low-profit DE deal + 1 low-profit Vendor deal as protected in-flight transactions
	local protID = 910001
	mockItemInfo[protID] = { "Protected Low Helm", "|cff1eff00|Hitem:910001|h[Protected Low Helm]|h|r", 2, 3000, 1 }
	mockItemInstant[protID] = { "INVTYPE_HEAD", 4 }
	SE.IngestBrowseBatch({
		{ itemID = protID, itemKey = { itemID = protID, itemLevel = 45 }, minPrice = 2000, totalQuantity = 1, quality = 2, isCommodity = false },
	}, "Forever-EU")
	local protDE = SE.deDeals[1]
	local protVendor = SE.vendorDeals[1]
	check(protDE ~= nil and protVendor ~= nil, "H-WF-27: Protected seed DE & Vendor deals created")
	SE.purchase = { mode = "de", deal = protDE, state = "buying" }
	SE.pendingCheck = { mode = "vendor", deal = protVendor }

	-- Ingest 40 batches x 50 profitable items (2,000 total)
	for b = 0, 39 do
		local batch = {}
		for j = 1, 50 do
			local idx = b * 50 + j
			local id = 910000 + idx
			if id ~= protID then
				mockItemInfo[id] = { "Cap Helm " .. idx, "|cff1eff00|Hitem:" .. id .. "|h[Cap Helm " .. idx .. "]|h|r", 2, 3000 + idx * 10, 1 }
				mockItemInstant[id] = { "INVTYPE_HEAD", 4 }
				batch[#batch + 1] = {
					itemID = id,
					itemKey = { itemID = id, itemLevel = 45 },
					minPrice = 2000,
					totalQuantity = 1,
					quality = 2,
					isCommodity = false,
				}
			end
		end
		SE.IngestBrowseBatch(batch, "Forever-EU")
	end
	SE.OnBrowseScanComplete("Forever-EU")

	local deKeyCount, vendorKeyCount = 0, 0
	for _ in pairs(SE.deDealsByKey) do deKeyCount = deKeyCount + 1 end
	for _ in pairs(SE.vendorDealsByKey) do vendorKeyCount = vendorKeyCount + 1 end
	check(#SE.deDeals == 1000 and deKeyCount == 1000,
		string.format("H-WF-27: 40x50 profitable batches cap SE.deDeals & deDealsByKey at 1000 (got %d / %d)", #SE.deDeals, deKeyCount))
	check(#SE.vendorDeals == 1000 and vendorKeyCount == 1000,
		string.format("H-WF-27: 40x50 profitable batches cap SE.vendorDeals & vendorDealsByKey at 1000 (got %d / %d)", #SE.vendorDeals, vendorKeyCount))
	check(SE.deDealsByKey[protDE.idKey] == protDE,
		"H-WF-27: Protected in-flight SE.purchase.deal survives DE cap eviction despite lowest profit")
	check(SE.vendorDealsByKey[protVendor.idKey] == protVendor,
		"H-WF-27: Protected SE.pendingCheck.deal survives Vendor cap eviction despite lowest profit")
	check(SE.deDeals[1] and SE.deDeals[1].itemID == 912000,
		"H-WF-27: Highest-profit DE deal (id=912000) retained at top after cap eviction (got " .. tostring(SE.deDeals[1] and SE.deDeals[1].itemID) .. ")")
	check(SE.deDealsByKey["de:910002:45:0:0"] == nil,
		"H-WF-27: Lowest-profit idle DE deal (id=910002) evicted cleanly from deDealsByKey")

	-- Verify SE.gapDeals cap & protected purchase survival via small cap override
	SE.purchase = nil
	SE.pendingCheck = nil
	SE.ClearGapDeals()
	SE.MAX_DEALS = 3
	local gapIds = { 920001, 920002, 920003, 920004, 920005 }
	for k, gid in ipairs(gapIds) do
		local highP = 25000 + k * 20000
		mockItemInfo[gid] = { "Gap Herb " .. k, "|cffffffff|Hitem:" .. gid .. "|h[Gap Herb " .. k .. "]|h|r", 1, 100, 20 }
		mockItemInstant[gid] = { "", 7 }
		snapshotRawItems[gid] = { minBuyout = 10000, marketValue = highP, historical = highP, qty = 20 }
		mockDemand[gid] = { dailySold = 50, effectiveDailySold = 50, demandSource = "Blizz", confidence = 3 }
		mockRegSale[gid] = { regionSale = highP, soldPerDay = 50, saleRate = 0.50 }
		mockDepth[gid] = {
			{ price = 10000, qty = 5 },
			{ price = highP, qty = 50 },
		}
	end
	SE.ScanSnapshotForGapDeals("Forever-EU", { minGapPct = 10, minProfitCopper = 100, minDailySales = 1, maxSpendCopper = 0, gapScope = "all" })
	local gapKeyCount = 0
	for _ in pairs(SE.gapDealsByKey) do gapKeyCount = gapKeyCount + 1 end
	check(#SE.gapDeals == 3 and gapKeyCount == 3,
		string.format("H-WF-27: SE.gapDeals & gapDealsByKey bounded by SE.MAX_DEALS=3 (got %d / %d)", #SE.gapDeals, gapKeyCount))
	check(SE.gapDeals[1] and SE.gapDeals[1].itemID == 920005,
		"H-WF-27: Top-profit gap deal retained after eviction (got " .. tostring(SE.gapDeals[1] and SE.gapDeals[1].itemID) .. ")")

	-- Cleanup
	SE.MAX_DEALS = origMaxDeals
	SE.purchase = origPurchase
	SE.pendingCheck = origPending
	for idx = 1, 2000 do
		mockItemInfo[910000 + idx] = nil
		mockItemInstant[910000 + idx] = nil
	end
	for _, gid in ipairs(gapIds) do
		mockItemInfo[gid] = nil
		mockItemInstant[gid] = nil
		snapshotRawItems[gid] = nil
		mockDemand[gid] = nil
		mockRegSale[gid] = nil
		mockDepth[gid] = nil
	end
	SE.ClearGapDeals()
	SE.ClearDEDeals()
	SE.ClearVendorDeals()
	SE.PruneBrowseCache("Forever-EU")
	ns.GetItemDEBreakdown = origGetDE
	ns.GetFastDEExpectedValue = origFastDE
	ns.IsItemDisenchantable = origIsDE
	_G.MerchantMasterDB.sniper = origSniperDB
end

-------------------------------------------------------------------------------
-- 17. Wave 1 Fixes: Fallback Drill Resume, PendingCheck Cancel, Throttle Guard & ItemInfo Debounce
-------------------------------------------------------------------------------
do
	local origMS = ns.MarketScan
	local origHasFull = _G.C_AuctionHouse.HasFullCommoditySearchResults
	local origReqMore = _G.C_AuctionHouse.RequestMoreCommoditySearchResults
	local origListener = nil
	ns.MarketScan = nil
	SE.atAH = true
	mockThrottledReady = true

	-- 17a. abortPurchase() resumes active non-MarketScan drill scan
	SE.ClearGapDeals()
	SE.ClearDrillCache()
	local beforeCalls = #ahCalls
	SE.scan.active = true
	SE.scan.usingMarketScan = false
	SE.scan.phase = "drill"
	SE.scan.shortlist = {
		{ itemID = 2770, sig = "2770:0:0:0", minPrice = 1000, totalQuantity = 5, refPrice = 5000, dailySold = 50 },
		{ itemID = 13464, sig = "13464:0:0:0", minPrice = 2000, totalQuantity = 5, refPrice = 8000, dailySold = 50 },
	}
	SE.scan.total = 2
	SE.scan.index = 1
	SE.scan.scanned = 1
	SE.scan.awaitingItemID = nil
	SE.scan.awaitingKeySig = nil
	SE.scan.awaitingItemKey = nil
	SE.purchase = {
		kind = "commodity",
		mode = "gap",
		itemID = 2770,
		qty = 2,
		state = "awaiting_confirm",
		deal = { idKey = "gap:2770", mode = "gap", status = "confirm" },
	}
	SE.CancelActivePurchase("test abort")
	check(SE.purchase == nil and SE.scan.awaitingItemID == 13464 and #ahCalls > beforeCalls and ahCalls[#ahCalls].fn == "SendSearchQuery",
		"Wave 1: abortPurchase() resumes active non-MarketScan drill scan immediately")
	SE.StopGapScan("cleanup")

	-- 17b. handleSniperUIError() resumes active non-MarketScan drill scan on item purchase error
	local beforeErrCalls = #ahCalls
	SE.scan.active = true
	SE.scan.usingMarketScan = false
	SE.scan.phase = "drill"
	SE.scan.shortlist = {
		{ itemID = 2770, sig = "2770:0:0:0", minPrice = 1000, totalQuantity = 5, refPrice = 5000, dailySold = 50 },
		{ itemID = 13464, sig = "13464:0:0:0", minPrice = 2000, totalQuantity = 5, refPrice = 8000, dailySold = 50 },
	}
	SE.scan.total = 2
	SE.scan.index = 1
	SE.scan.scanned = 1
	SE.scan.awaitingItemID = nil
	SE.scan.awaitingKeySig = nil
	SE.scan.awaitingItemKey = nil
	SE.purchase = {
		kind = "item",
		mode = "gap",
		itemID = 55001,
		auctionID = 7777,
		state = "buying",
		deal = { idKey = "gap:55001", mode = "gap", status = "buying" },
	}
	SE.OnEvent("UI_ERROR_MESSAGE", 1, "Item not found")
	check(SE.purchase == nil and SE.scan.awaitingItemID == 13464 and #ahCalls > beforeErrCalls and ahCalls[#ahCalls].fn == "SendSearchQuery",
		"Wave 1: handleSniperUIError() resumes active non-MarketScan drill scan immediately")
	SE.StopGapScan("cleanup")

	-- 17c. RequestMoreCommoditySearchResults guarded by isThrottledReady()
	local reqMoreCalls = 0
	_G.C_AuctionHouse.HasFullCommoditySearchResults = function() return false end
	_G.C_AuctionHouse.RequestMoreCommoditySearchResults = function() reqMoreCalls = reqMoreCalls + 1 end
	mockThrottledReady = false
	SE.scan.active = true
	SE.scan.usingMarketScan = false
	SE.scan.phase = "drill"
	SE.scan.shortlist = { { itemID = 2770, sig = "2770:0:0:0", minPrice = 1000, totalQuantity = 5, refPrice = 5000, dailySold = 50 } }
	SE.scan.total = 1
	SE.scan.index = 1
	SE.scan.scanned = 0
	SE.scan.awaitingItemID = 2770
	SE.scan.awaitingPages = 0
	SE.OnEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
	check(reqMoreCalls == 0, "Wave 1: RequestMoreCommoditySearchResults deferred while throttled")
	mockThrottledReady = true
	flushTimers(0.3)
	check(reqMoreCalls == 1, "Wave 1: RequestMoreCommoditySearchResults fires once throttle clears")
	SE.StopGapScan("cleanup")
	_G.C_AuctionHouse.HasFullCommoditySearchResults = origHasFull
	_G.C_AuctionHouse.RequestMoreCommoditySearchResults = origReqMore

	-- 17d. Cancelling and timing out SE.pendingCheck cancels in-flight MarketScan check job
	local cancelCheckCalls = 0
	ns.MarketScan = {
		CheckItemLive = function() return true end,
		CancelSniperCheck = function() cancelCheckCalls = cancelCheckCalls + 1; return true end,
	}
	local chkGapDeal = { idKey = "gap:55001", mode = "gap", kind = "item", itemID = 55001, needsLiveScan = true, status = "ready" }
	check(SE.HandleRowAction(chkGapDeal) == true and SE.pendingCheck ~= nil, "Wave 1: Gap CheckItemLive starts pendingCheck")
	check(SE.HandleRowAction(chkGapDeal, "cancel") == true and SE.pendingCheck == nil and cancelCheckCalls == 1,
		"Wave 1: HandleRowAction cancel invokes MarketScan.CancelSniperCheck()")

	local chkVendDeal = { idKey = "vendor:55001", mode = "vendor", kind = "item", itemID = 55001, status = "unverified" }
	check(SE.HandleVendorAction(chkVendDeal, "check") == true and SE.pendingCheck ~= nil, "Wave 1: Vendor check starts pendingCheck")
	check(SE.HandleVendorAction(chkVendDeal, "cancel") == true and SE.pendingCheck == nil and cancelCheckCalls == 2,
		"Wave 1: HandleVendorAction cancel invokes MarketScan.CancelSniperCheck()")

	local chkDEDeal = { idKey = "de:55001", mode = "de", kind = "item", itemID = 55001, status = "unverified" }
	check(SE.HandleDEAction(chkDEDeal, "check") == true and SE.pendingCheck ~= nil, "Wave 1: DE check starts pendingCheck")
	flushTimers(SE.SEARCH_TIMEOUT + 0.5)
	check(SE.pendingCheck == nil and cancelCheckCalls == 3,
		"Wave 1: pendingCheck timeout invokes MarketScan.CancelSniperCheck()")

	-- 17e. handleItemInfoReceived debounces vendor/DE sorts and status/deals notifications via 0.1s timer
	ns.MarketScan = nil
	SE.ClearVendorDeals()
	SE.ClearDEDeals()
	local notifyCounts = { vendor_deals = 0, vendor_status = 0, de_deals = 0, de_status = 0 }
	SE.SetListener(function(ev)
		if notifyCounts[ev] ~= nil then notifyCounts[ev] = notifyCounts[ev] + 1 end
	end)
	local dbIds = { 930001, 930002, 930003 }
	for idx, id in ipairs(dbIds) do
		mockItemInfo[id] = { "Debounce Item " .. idx, "|cff1eff00|Hitem:" .. id .. "|h[Debounce Item " .. idx .. "]|h|r", 2, 50000 + idx * 1000, 1 }
		mockItemInstant[id] = { "INVTYPE_CHEST", 4 }
		hideItemInfo[id] = true
	end
	SE.IngestBrowseBatch({
		{ itemID = 930001, minPrice = 10000, totalQuantity = 1, quality = 2, isCommodity = false },
		{ itemID = 930002, minPrice = 10000, totalQuantity = 1, quality = 2, isCommodity = false },
		{ itemID = 930003, minPrice = 10000, totalQuantity = 1, quality = 2, isCommodity = false },
	}, "Forever-EU")
	notifyCounts.vendor_deals, notifyCounts.vendor_status, notifyCounts.de_deals, notifyCounts.de_status = 0, 0, 0, 0
	for _, id in ipairs(dbIds) do
		hideItemInfo[id] = nil
		SE.OnEvent("GET_ITEM_INFO_RECEIVED", id, true)
	end
	check(notifyCounts.vendor_deals == 0 and notifyCounts.de_deals == 0 and notifyCounts.de_status == 0,
		"Wave 1: Burst of 3 GET_ITEM_INFO_RECEIVED events emits 0 immediate notifications before 0.1s flush")
	flushTimers(0.15)
	check(notifyCounts.vendor_deals == 1,
		"Wave 1: 0.1s debounce flushes exactly 1 vendor_deals notification for 3 resolved items (got " .. notifyCounts.vendor_deals .. ")")
	check(SE.vendorDeals[1] and SE.vendorDeals[1].itemID == 930003,
		"Wave 1: Debounced vendorDeals sorted highest profit first after flush")

	for _, id in ipairs(dbIds) do
		mockItemInfo[id] = nil
		mockItemInstant[id] = nil
		hideItemInfo[id] = nil
	end
	SE.SetListener(origListener)
	SE.ClearVendorDeals()
	SE.ClearDEDeals()
	ns.MarketScan = origMS
	mockThrottledReady = true
end

-------------------------------------------------------------------------------
-- 18. Phase-1 P0 Regression Contracts (AH-002, AH-007, AH-012)
-------------------------------------------------------------------------------
do
	SE.OnEvent("AUCTION_HOUSE_SHOW")
	local origMS18 = ns.MarketScan
	local origCap18 = ns.Analytics and ns.Analytics.Capture
	local origIsSecret18 = _G.issecretvalue
	local origAHCh18 = ns.AHChannel
	local mockChOwner = nil
	ns.AHChannel = {
		GetOwner = function() return mockChOwner end,
		IsBusy = function(exceptOwner)
			if mockChOwner == nil then return false end
			if exceptOwner ~= nil and mockChOwner == exceptOwner then return false end
			return true
		end,
		TryAcquire = function(owner, opts)
			if mockChOwner ~= nil and mockChOwner ~= owner then
				if mockChOwner == "market_scan" and type(opts) == "table" and opts.preemptScan then
					mockChOwner = nil
				else
					return false, "busy:" .. tostring(mockChOwner)
				end
			end
			mockChOwner = owner
			return true, nil
		end,
		Release = function(owner)
			if owner == nil or mockChOwner == owner then
				mockChOwner = nil
				return true
			end
			return false
		end,
	}
	ns.MarketScan = nil

	-- AH-002a: Bucketed non-commodity BoE (quantity=5, totalNumberOfOwners=5, buyout=50000, vendorSell=20000)
	-- MUST resolve lotQty=1 so unitPrice=50000 (NOT 10000!), rejecting fake 1/5 vendor & gap snipes!
	local boeBucketID = 940001
	mockItemInfo[boeBucketID] = { "Bucketed BoE Blade", "|cff0070dd|Hitem:940001::::::::60:::::|h[Bucketed BoE Blade]|h|r", 3, 20000, 1 }
	mockItemInstant[boeBucketID] = { "INVTYPE_WEAPON", 2 }
	local fakeGap = SE.EvaluateItemGap(boeBucketID, {
		{ auctionID = 94101, buyoutAmount = 50000, quantity = 5, totalNumberOfOwners = 5, containsOwnerItem = false, itemLink = mockItemInfo[boeBucketID][2] },
		{ auctionID = 94102, buyoutAmount = 55000, quantity = 1, totalNumberOfOwners = 1, containsOwnerItem = false, itemLink = mockItemInfo[boeBucketID][2] },
	}, { econ = "Forever-EU", refPrice = 55000, dailySold = 5, minGapPct = 30, minRoiPct = 20, minProfitCopper = 1000 })
	check(fakeGap == nil, "AH-002: EvaluateItemGap resolves lotQty=1 on 5-unit BoE bucket (no fake 1/5 gap snipe)")

	-- Vendor live check with 5-unit BoE bucket at 50000c vs vendorSell=20000c MUST reject (unavailable)
	mockItemSearchResults[boeBucketID] = {
		{ auctionID = 94101, buyoutAmount = 50000, quantity = 5, totalNumberOfOwners = 5, containsOwnerItem = false, itemLink = mockItemInfo[boeBucketID][2] },
	}
	local vBucketDeal = { idKey = "v:940001", mode = "vendor", kind = "item", itemID = boeBucketID, isCommodity = false, vendorSell = 20000, status = "unverified" }
	check(SE.StartVendorCheck(vBucketDeal) == true, "AH-002: StartVendorCheck on bucketed BoE starts fallback query")
	check(ns.AHChannel.GetOwner() == "sniper", "AH-007: Fallback StartVendorCheck acquired AHChannel('sniper')")
	SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = boeBucketID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
	check(vBucketDeal.status == "unavailable" and ns.AHChannel.GetOwner() == nil,
		"AH-002/007: Vendor live check rejects 5-unit 50000c BoE bucket (lotQty=1 < vendorSell=20000) and releases AHChannel")

	-- AH-002b: executeSingleItemBuy safety guard rejects inflated buyQty=5 on 1-stack BoE + seeds Capture.CacheAuctionInfo before PlaceBid
	local badBuyDeal = {
		idKey = "v:940001b", mode = "vendor", kind = "item", itemID = boeBucketID, isCommodity = false,
		auctionID = 94101, buyoutAmount = 50000, buyQty = 5, quantity = 5, vendorSell = 20000,
		status = "ready_to_buy", verifiedAt = mockNow,
	}
	local okLossBuy, errLossBuy = SE.ExecuteVendorBuy(badBuyDeal)
	check(okLossBuy == false and errLossBuy == "unprofitable",
		"AH-002: executeSingleItemBuy blocks guaranteed-loss PlaceBid when buyQty=5 exceeds resolved lotQty=1")

	-- Profitable item buy seeds Capture.CacheAuctionInfo BEFORE PlaceBid with resolved lotQty=1
	local seedOrder = {}
	ns.Analytics = ns.Analytics or {}
	ns.Analytics.Capture = {
		CacheAuctionInfo = function(info)
			seedOrder[#seedOrder + 1] = "seed:" .. tostring(info and info.auctionID) .. ":" .. tostring(info and info.quantity)
			return true
		end,
	}
	local origPB18 = _G.C_AuctionHouse.PlaceBid
	_G.C_AuctionHouse.PlaceBid = function(aid, amt)
		seedOrder[#seedOrder + 1] = "bid:" .. tostring(aid) .. ":" .. tostring(amt)
		return origPB18(aid, amt)
	end
	local goodBuyDeal = {
		idKey = "v:940001c", mode = "vendor", kind = "item", itemID = boeBucketID, isCommodity = false,
		auctionID = 94109, buyoutAmount = 10000, buyQty = 1, quantity = 1, vendorSell = 20000,
		status = "ready_to_buy", verifiedAt = mockNow,
	}
	check(SE.ExecuteVendorBuy(goodBuyDeal) == true, "AH-002: Profitable vendor buyout dispatches PlaceBid")
	check(seedOrder[1] == "seed:94109:1" and seedOrder[2] == "bid:94109:10000",
		"AH-002: Capture.CacheAuctionInfo seeded with resolved lotQty=1 strictly BEFORE PlaceBid (got " .. tostring(seedOrder[1]) .. ", " .. tostring(seedOrder[2]) .. ")")
	SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 94109)
	_G.C_AuctionHouse.PlaceBid = origPB18
	ns.Analytics.Capture = origCap18

	-- AH-007: AHChannel owner == "ah_buy" blocks Sniper StartCommodityBuy / StartVendorCheck / StartGapScan
	ns.AHChannel.TryAcquire("ah_buy", { kind = "ah_buy", preemptScan = true })
	local okBusyBuy, errBusyBuy = SE.StartCommodityBuy({ idKey = "g:2770", mode = "gap", itemID = 2770, buyQty = 5, totalCost = 500 })
	check(okBusyBuy == false and errBusyBuy == "cart_buyer_busy",
		"AH-007: AHChannel owner 'ah_buy' blocks Sniper StartCommodityBuy")
	local okBusyScan, errBusyScan = SE.StartGapScan({ econ = "Forever-EU" })
	check(okBusyScan == false and errBusyScan == "cart_buyer_busy",
		"AH-007: AHChannel owner 'ah_buy' blocks Sniper StartGapScan")
	ns.AHChannel.Release("ah_buy")

	-- AH-007: Failed StartGapScan browse starter preserves existing SE.gapDeals
	SE.gapDeals = { { idKey = "gap:keep1", itemID = 2770, status = "ready" } }
	SE.gapDealsByKey = { ["gap:keep1"] = SE.gapDeals[1] }
	ns.MarketScan = {
		GetState = function() return { active = false } end,
		EnsureBrowseRunning = function() return false, "busy" end,
	}
	local okFailBrowse, errFailBrowse = SE.StartGapScan({ econ = "Forever-EU", forceBrowse = true })
	check(okFailBrowse == false and errFailBrowse == "browse_failed" and #SE.gapDeals == 1 and SE.gapDeals[1].idKey == "gap:keep1",
		"AH-007: Failed StartGapScan browse starter does NOT wipe existing SE.gapDeals")
	ns.MarketScan = nil

	-- AH-012b: SE.SetOption clears SE.drillCache; drillCache misses when econ/isNeutral/filters change
	SE.drillCache[56007] = { minPrice = 50000, totalQuantity = 20, drilledAt = mockNow, econ = "Forever-EU", isNeutral = false, filterSig = "old" }
	SE.SetOption("minGapPct", 25)
	check(SE.drillCache[56007] == nil, "AH-012: SE.SetOption clears SE.drillCache")

	-- AH-012c: applyVendorItemRows fails CLOSED on secret containsOwnerItem
	local secretToken = {}
	_G.issecretvalue = function(v) return v == secretToken end
	mockItemSearchResults[boeBucketID] = {
		{ auctionID = 94115, buyoutAmount = 5000, quantity = 1, containsOwnerItem = secretToken, itemLink = mockItemInfo[boeBucketID][2] },
	}
	local vSecretDeal = { idKey = "v:940001s", mode = "vendor", kind = "item", itemID = boeBucketID, isCommodity = false, vendorSell = 20000, status = "unverified" }
	SE.StartVendorCheck(vSecretDeal)
	SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = boeBucketID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
	check(vSecretDeal.status == "unavailable", "AH-012: applyVendorItemRows fails CLOSED on secret containsOwnerItem")
	_G.issecretvalue = origIsSecret18

	-- AH-012d: Late (>0.75s) throttle-drop during 'buying' or 'confirming' does NOT abort SE.purchase or call CancelCommoditiesPurchase
	local lateBuyDeal = {
		idKey = "v:940001late", mode = "vendor", kind = "item", itemID = boeBucketID, isCommodity = false,
		auctionID = 94120, buyoutAmount = 10000, buyQty = 1, quantity = 1, vendorSell = 20000,
		status = "ready_to_buy", verifiedAt = mockNow,
	}
	check(SE.ExecuteVendorBuy(lateBuyDeal) == true and SE.GetPurchaseState() ~= nil, "AH-012: Buy in flight for late throttle-drop check")
	mockNow = mockNow + 1.2 -- > 0.75s post-dispatch
	SE.OnEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
	check(SE.GetPurchaseState() ~= nil and SE.GetPurchaseState().state == "buying",
		"AH-012: Late (>0.75s) THROTTLED_MESSAGE_DROPPED does NOT abort in-flight 'buying' purchase")
	SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 94120)

	-- AH-012e: Fallback pendingCheck with isCommodity==nil handles COMMODITY_SEARCH_RESULTS_RECEIVED; timeout clears verifiedAt
	local unkCommID = 940002
	mockItemInfo[unkCommID] = { "Unknown Comm Herb", "|cffffffff|Hitem:940002|h[Unknown Comm Herb]|h|r", 1, 5000, 20 }
	mockCommoditySearchResults[unkCommID] = { { unitPrice = 2000, quantity = 10, numOwnerItems = 0, containsOwnerItem = false } }
	local unkDeal = { idKey = "v:940002", mode = "vendor", itemID = unkCommID, isCommodity = nil, vendorSell = 5000, status = "unverified" }
	check(SE.StartVendorCheck(unkDeal) == true and SE.pendingCheck ~= nil and SE.pendingCheck.kind == nil,
		"AH-012: Fallback pendingCheck keeps kind=nil when isCommodity==nil")
	SE.OnEvent("COMMODITY_SEARCH_RESULTS_RECEIVED", unkCommID)
	check(SE.pendingCheck == nil and unkDeal.status == "ready_to_buy" and unkDeal.kind == "commodity",
		"AH-012: Fallback pendingCheck with kind=nil resolved cleanly on COMMODITY_SEARCH_RESULTS_RECEIVED")
	-- Timeout clears deal.verifiedAt = nil
	local tOutDeal = { idKey = "v:940002t", mode = "vendor", itemID = unkCommID, isCommodity = nil, vendorSell = 5000, status = "ready_to_buy", verifiedAt = mockNow }
	check(SE.StartVendorCheck(tOutDeal) == true, "AH-012: Start check for timeout verifiedAt clear test")
	flushTimers(SE.SEARCH_TIMEOUT + 0.5)
	check(SE.pendingCheck == nil and tOutDeal.verifiedAt == nil and tOutDeal.status == "unverified" and ns.AHChannel.GetOwner() == nil,
		"AH-012: pendingCheck timeout clears deal.verifiedAt=nil and releases AHChannel")

	-- Non-MarketScan pendingCheck resets immediately on AUCTION_HOUSE_BROWSE_FAILURE
	local bfDeal = { idKey = "v:940002bf", mode = "vendor", itemID = unkCommID, isCommodity = nil, vendorSell = 5000, status = "unverified" }
	check(SE.StartVendorCheck(bfDeal) == true and SE.pendingCheck ~= nil, "AH-012: Start check for BROWSE_FAILURE test")
	SE.OnEvent("AUCTION_HOUSE_BROWSE_FAILURE")
	check(SE.pendingCheck == nil and bfDeal.status == "unverified" and ns.AHChannel.GetOwner() == nil,
		"AH-012: AUCTION_HOUSE_BROWSE_FAILURE immediately clears non-MarketScan SE.pendingCheck and releases AHChannel")

	mockItemInfo[boeBucketID] = nil
	mockItemInstant[boeBucketID] = nil
	mockItemSearchResults[boeBucketID] = nil
	mockItemInfo[unkCommID] = nil
	mockCommoditySearchResults[unkCommID] = nil
	SE.ClearGapDeals()
	SE.ClearVendorDeals()
	ns.AHChannel = origAHCh18
	ns.MarketScan = origMS18
end

-------------------------------------------------------------------------------
-- 19. Phase-2 AH-028 (BeginEval wrapping, single hydrate, ladder/history dedupe, dynamic events)
-------------------------------------------------------------------------------
do
	-- AH-028a: Dynamic event registration (only AUCTION_HOUSE_SHOW/CLOSED while idle outside AH)
	SE.OnEvent("AUCTION_HOUSE_CLOSED")
	local ef = SE.eventFrame
	check(ef._events["AUCTION_HOUSE_SHOW"] == true and ef._events["AUCTION_HOUSE_CLOSED"] == true,
		"AH-028: Lifecycle events AUCTION_HOUSE_SHOW and AUCTION_HOUSE_CLOSED remain registered")
	check(ef._events["UI_ERROR_MESSAGE"] == nil
		and ef._events["GET_ITEM_INFO_RECEIVED"] == nil
		and ef._events["ITEM_SEARCH_RESULTS_UPDATED"] == nil
		and ef._events["COMMODITY_PRICE_UPDATED"] == nil
		and ef._events["AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED"] == nil,
		"AH-028: AH, error, and item-load events are unregistered when idle outside AH")

	-- Uncached item outside AH dynamically registers GET_ITEM_INFO_RECEIVED, then unregisters once resolved
	local dynItemID = 941001
	mockItemInfo[dynItemID] = nil
	SE.IngestBrowseBatch({
		{ itemID = dynItemID, minPrice = 5000, totalQuantity = 1, isCommodity = false },
	}, "Forever-EU", { autoVendor = true, autoDE = false })
	check(ef._events["GET_ITEM_INFO_RECEIVED"] == true and ef._events["UI_ERROR_MESSAGE"] == nil,
		"AH-028: Uncached candidate dynamically registers GET_ITEM_INFO_RECEIVED without registering AH/UI_ERROR events")
	mockItemInfo[dynItemID] = { "Dyn Resolve Sword", "|cff1eff00|Hitem:941001|h[Dyn Resolve Sword]|h|r", 2, 15000, 1 }
	SE.OnEvent("GET_ITEM_INFO_RECEIVED", dynItemID, true)
	check(ef._events["GET_ITEM_INFO_RECEIVED"] == nil,
		"AH-028: Resolving final pending item unregisters GET_ITEM_INFO_RECEIVED automatically")
	mockItemInfo[dynItemID] = nil
	SE.ClearVendorDeals()

	-- Opening AH registers active AH/error events; closing AH unregisters them
	SE.OnEvent("AUCTION_HOUSE_SHOW")
	check(ef._events["UI_ERROR_MESSAGE"] == true
		and ef._events["ITEM_SEARCH_RESULTS_UPDATED"] == true
		and ef._events["COMMODITY_PRICE_UPDATED"] == true
		and ef._events["AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED"] == true,
		"AH-028: AUCTION_HOUSE_SHOW registers AH search, purchase, throttle, and UI_ERROR events")
	SE.OnEvent("AUCTION_HOUSE_CLOSED")
	check(ef._events["UI_ERROR_MESSAGE"] == nil and ef._events["ITEM_SEARCH_RESULTS_UPDATED"] == nil,
		"AH-028: AUCTION_HOUSE_CLOSED unregisters all AH and UI_ERROR events")

	-- AH-028b: BeginEval/EndEval balanced wrapping + uiPriceBank forwarding + single hydrate + econOverride on conservative cap
	local evalDepth, beginCalls, endCalls = 0, 0, 0
	local lastBank = nil
	local mockBank = { canonicalPrice = {} }
	local origApp = ns.app
	local origBegin, origEnd = ns.BeginEval, ns.EndEval
	local origCons = ns.GetConservativeSaleUnitPrice
	local origQuerySnap = ns.QueryLocalSnapshot
	local origHasSnap = ns.HasSnapshots
	ns.app = { uiPriceBank = mockBank }
	ns.BeginEval = function(bank)
		evalDepth = evalDepth + 1
		beginCalls = beginCalls + 1
		lastBank = bank
	end
	ns.EndEval = function()
		evalDepth = evalDepth - 1
		endCalls = endCalls + 1
	end
	local seenConsEcon = nil
	ns.GetConservativeSaleUnitPrice = function(itemID, rawAHUnit, econOv)
		seenConsEcon = econOv
		return origCons(itemID, rawAHUnit)
	end
	local refVal = SE.GetReferencePrice(2770, "Test-Custom-Econ")
	check(refVal ~= nil and seenConsEcon == "Test-Custom-Econ",
		"AH-028: SE.GetReferencePrice forwards econ to GetConservativeSaleUnitPrice")

	-- Verify BuildGapShortlist calls hydrateSnapshotItems ONCE (not twice) when browseOnly=false and HasSnapshots is nil
	local hydrateProbes = 0
	local origParsedProbe = ns.snapshotParsed
	ns.snapshotParsed = {
		["Forever-EU"] = {
			items = { [2770] = { minBuyout = 500, qty = 20, updatedAt = mockNow } },
		},
	}
	ns.HasSnapshots = nil
	ns.QueryLocalSnapshot = function(id, econ)
		if id == 2447 then hydrateProbes = hydrateProbes + 1 end
		return origQuerySnap(id, econ)
	end
	beginCalls, endCalls, evalDepth, lastBank = 0, 0, 0, nil
	SE.BuildGapShortlist({ econ = "Forever-EU", browseOnly = false, forceRedrill = true })
	ns.snapshotParsed = origParsedProbe
	check(beginCalls == 1 and endCalls == 1 and evalDepth == 0 and lastBank == mockBank,
		"AH-028: BuildGapShortlist balances BeginEval(uiPriceBank)/EndEval (beg=" .. beginCalls .. ", end=" .. endCalls .. ")")
	check(hydrateProbes == 1,
		"AH-028: BuildGapShortlist calls hydrateSnapshotItems once instead of twice (probes=" .. hydrateProbes .. ")")

	-- Verify ScanSnapshotForGapDeals, ScanSnapshotForVendorDeals, ScanSnapshotForDEDeals, RefreshDEDealsFromCache balance BeginEval/EndEval
	beginCalls, endCalls, evalDepth = 0, 0, 0
	SE.ScanSnapshotForGapDeals("Forever-EU")
	check(beginCalls >= 2 and beginCalls == endCalls and evalDepth == 0,
		"AH-028: ScanSnapshotForGapDeals nests and balances BeginEval/EndEval")

	beginCalls, endCalls, evalDepth = 0, 0, 0
	SE.ScanSnapshotForVendorDeals("Forever-EU")
	check(beginCalls == 1 and endCalls == 1 and evalDepth == 0,
		"AH-028: ScanSnapshotForVendorDeals balances BeginEval/EndEval")

	beginCalls, endCalls, evalDepth = 0, 0, 0
	SE.ScanSnapshotForDEDeals("Forever-EU")
	check(beginCalls == 1 and endCalls == 1 and evalDepth == 0,
		"AH-028: ScanSnapshotForDEDeals balances BeginEval/EndEval")

	beginCalls, endCalls, evalDepth = 0, 0, 0
	SE.RefreshDEDealsFromCache("Forever-EU")
	check(beginCalls == 1 and endCalls == 1 and evalDepth == 0,
		"AH-028: RefreshDEDealsFromCache balances BeginEval/EndEval")

	-- AH-028c: getItemPriceLadder skips GetItemSnapshotDepth when lotsAt >= depthAt, and uses Snapshot when depthAt > lotsAt
	local ladderItemID = 57001
	local origDepthFn = ns.Pricing.GetItemSnapshotDepth
	local origMetaFn = ns.Pricing.GetSnapshotMeta
	local origAhLots28 = MerchantMasterDB.ahLots
	local depthCalls = 0
	ns.Pricing.GetItemSnapshotDepth = function(id, econ)
		if id == ladderItemID then
			depthCalls = depthCalls + 1
			return { { price = 15000, qty = 4 }, { price = 25000, qty = 2 } }
		end
		return origDepthFn(id, econ)
	end
	ns.Pricing.GetSnapshotMeta = function() return { updatedAt = 1000 } end
	MerchantMasterDB.ahLots = {
		["Forever-EU"] = {
			[ladderItemID] = { at = 2000, lots = { { price = 15000, qty = 2 }, { price = 18000, qty = 3 } } },
		},
	}
	SE.ClearDEDeals()
	SE.deDeals = {
		{
			idKey = "de:" .. tostring(ladderItemID),
			mode = "de",
			itemID = ladderItemID,
			economy = "Forever-EU",
			buyUnit = 15000,
			ahPrice = 15000,
			listedQty = 5,
			quantity = 5,
			deNet = 35000,
			deAsNet = 42000,
			deGross = 36842,
			deAsGross = 44211,
			deValue = 35000,
			status = "unverified",
		},
	}
	SE.deDealsByKey = { [SE.deDeals[1].idKey] = SE.deDeals[1] }
	depthCalls = 0
	SE.RefreshDEDealsFromCache("Forever-EU")
	check(depthCalls == 0 and SE.deDeals[1].buyQty == 5,
		"AH-028: getItemPriceLadder skips GetItemSnapshotDepth completely when ahLots.at >= snapshot.updatedAt (calls=" .. depthCalls .. ")")

	-- Now make Snapshot newer than ahLots (lotsAt=500 < depthAt=1000) -> decodes Snapshot depth (4 @ 15000 + 2 @ 25000 = 6)
	MerchantMasterDB.ahLots["Forever-EU"][ladderItemID].at = 500
	depthCalls = 0
	SE.RefreshDEDealsFromCache("Forever-EU")
	check(depthCalls == 1 and SE.deDeals[1].buyQty == 6,
		"AH-028: getItemPriceLadder uses newer Snapshot depth when snapshot.updatedAt > ahLots.at (calls=" .. depthCalls .. ", qty=" .. tostring(SE.deDeals[1].buyQty) .. ")")

	-- AH-028d: hasSufficientLocalHistory skips overlapping itemIDs already checked in ahHistory
	local origHist28, origDaily28 = MerchantMasterDB.ahHistory, MerchantMasterDB.ahDaily
	local origParsed28 = ns.snapshotParsed
	-- Put key 942001 in BOTH ahHistory and ahDaily and count ahPrices probes inside resolveCurrentScanExcludeTs
	MerchantMasterDB.ahHistory = { ["Cold-Overlap-Econ"] = { [942001] = { { t = mockNow - 3600, p = 1000, q = 1 } } } }
	MerchantMasterDB.ahDaily = { ["Cold-Overlap-Econ"] = { [942001] = {} } }
	local origPrices28 = MerchantMasterDB.ahPrices
	local priceProbes942001 = 0
	MerchantMasterDB.ahPrices = {
		["Cold-Overlap-Econ"] = setmetatable({}, {
			__index = function(_, k)
				if k == 942001 then priceProbes942001 = priceProbes942001 + 1 end
				return nil
			end,
		}),
	}
	ns.snapshotParsed = {}
	ns.QueryLocalSnapshot = function() return nil, nil end
	local coldList, _, coldMeta = SE.BuildGapShortlist({ econ = "Cold-Overlap-Econ", browseOnly = true, forceRedrill = true })
	check(coldMeta and coldMeta.reason == "insufficient_live_history",
		"AH-028: Cold overlap economy still detects insufficient_live_history")
	check(priceProbes942001 == 1,
		"AH-028: hasSufficientLocalHistory evaluates overlapping ahHistory+ahDaily itemID ONCE (probes=" .. priceProbes942001 .. ")")

	-- Restore all AH-028 mocks cleanly
	MerchantMasterDB.ahPrices = origPrices28
	MerchantMasterDB.ahHistory = origHist28
	MerchantMasterDB.ahDaily = origDaily28
	MerchantMasterDB.ahLots = origAhLots28
	ns.snapshotParsed = origParsed28
	ns.Pricing.GetItemSnapshotDepth = origDepthFn
	ns.Pricing.GetSnapshotMeta = origMetaFn
	ns.QueryLocalSnapshot = origQuerySnap
	ns.HasSnapshots = origHasSnap
	ns.GetConservativeSaleUnitPrice = origCons
	ns.BeginEval, ns.EndEval = origBegin, origEnd
	ns.app = origApp
	SE.ClearDEDeals()
	SE.ClearGapDeals()
end

-------------------------------------------------------------------------------
-- 20. Phase 3 AH-038-Sniper & AH-039 Regressions
-------------------------------------------------------------------------------
do
	-- AH-038: Neutral AH 15% cut & hasSalvagerBonus==false fallback guard in SniperEngine
	local origDynCut = ns.GetDynamicAHCut
	local origGetDE = ns.GetItemDEBreakdown
	local origFastDE = ns.GetFastDEExpectedValue
	local origDefaultDE = ns._defaultGetItemDEBreakdown
	local origIsDE = ns.IsItemDisenchantable
	local origHasObs = ns.HasDEObservations
	local savedCutArgs = {}

	ns.GetDynamicAHCut = function(econ)
		if econ == "Forever-Neutral" then return 0.15 end
		return 0.05
	end
	ns.IsItemDisenchantable = function(id)
		return true, nil, { classID = 4, quality = 3, ilvl = 55 }
	end
	ns.HasDEObservations = function() return false end
	ns.GetFastDEExpectedValue = function(cid, q, ilvl, useAS, applyCut, econ, cutRate)
		savedCutArgs.fastEcon = econ
		savedCutArgs.fastCut = cutRate
		local gross = 10000
		local c = cutRate or 0.05
		return applyCut and math.floor(gross * (1 - c) + 0.5) or gross, false
	end
	local customDE = function(id, link, applyCut, hint, econ, cutRate)
		savedCutArgs.bdEcon = econ
		savedCutArgs.bdCut = cutRate
		local gross = 10000
		local c = cutRate or 0.05
		return {
			itemID = id, quality = 3, ilvl = 55, className = "Armor",
			grossCopper = gross,
			netCopper = math.floor(gross * (1 - c) + 0.5),
			asGrossCopper = nil,
			asNetCopper = nil,
			hasSalvagerBonus = false,
			ahCutRate = c,
			primarySummary = "100% Large Brilliant Shard",
			outcomes = {},
		}
	end
	ns._defaultGetItemDEBreakdown = customDE
	ns.GetItemDEBreakdown = customDE

	mockItemInfo[58001] = { "Neutral DE Ring", "|cff0070dd|Hitem:58001|h[Neutral DE Ring]|h|r", 3, 5000, 1 }
	mockItemInstant[58001] = { "INVTYPE_FINGER", 4 }
	SE.ClearDEDeals()
	SE.SetOption("deApplyAHCut", true)
	SE.SetOption("deUseArcaneSalvager", true)
	SE.SetOption("deMinProfitCopper", 100)
	SE.SetOption("deMinRoiPct", 0)
	-- Price = 9000: profitable under 5% cut (net 9500), UNPROFITABLE under 15% Neutral cut (net 8500)!
	SE.IngestBrowseBatch({
		{ itemID = 58001, itemKey = { itemID = 58001, itemLevel = 55 }, minPrice = 9000, totalQuantity = 1, quality = 3, isCommodity = false },
	}, "Forever-Neutral")
	check(#SE.deDeals == 0 and savedCutArgs.fastEcon == "Forever-Neutral" and near(savedCutArgs.fastCut, 0.15),
		"AH-038: Neutral AH 15% cut rejects DE item at 9000c (net 8500c) and forwards econ/cutRate to GetFastDEExpectedValue")

	-- Price = 8000: profitable under 15% Neutral cut (net 8500c), and hasSalvagerBonus==false must NOT multiply by 1.20!
	SE.IngestBrowseBatch({
		{ itemID = 58001, itemKey = { itemID = 58001, itemLevel = 55 }, minPrice = 8000, totalQuantity = 1, quality = 3, isCommodity = false },
	}, "Forever-Neutral")
	check(#SE.deDeals == 1 and SE.deDeals[1].deValue == 8500 and SE.deDeals[1].deAsNet == 8500 and SE.deDeals[1].deAsGross == 10000
		and near(SE.deDeals[1].ahCutRate, 0.15) and savedCutArgs.bdEcon == "Forever-Neutral" and near(savedCutArgs.bdCut, 0.15),
		"AH-038: Neutral DE uses 15% cut (net=8500) and hasSalvagerBonus==false skips 1.20x fallback (got deValue=" .. tostring(SE.deDeals[1] and SE.deDeals[1].deValue) .. ", deAsNet=" .. tostring(SE.deDeals[1] and SE.deDeals[1].deAsNet) .. ")")

	ns.GetDynamicAHCut = origDynCut
	ns.GetItemDEBreakdown = origGetDE
	ns._defaultGetItemDEBreakdown = origDefaultDE
	ns.GetFastDEExpectedValue = origFastDE
	ns.IsItemDisenchantable = origIsDE
	ns.HasDEObservations = origHasObs
	SE.ClearDEDeals()
	SE.SetOption("deUseArcaneSalvager", false)
	SE.SetOption("deMinRoiPct", 10)

	-- AH-039a1: applyVendorCommodityTiers stops at unitPrice > vendorSell - minProfit
	SE.OnEvent("AUCTION_HOUSE_SHOW")
	SE.SetOption("vendorMinProfitCopper", 500)
	SE.SetOption("vendorMaxQty", 0)
	SE.SetOption("vendorMaxSpendCopper", 0)
	mockItemInfo[58002] = { "Vendor Herb 58002", "|cffffffff|Hitem:58002|h[Vendor Herb 58002]|h|r", 1, 2000, 20 }
	local vCommDeal = { idKey = "vendor:58002", kind = "commodity", mode = "vendor", itemID = 58002, isCommodity = true, vendorSell = 2000, status = "unverified" }
	mockCommoditySearchResults[58002] = {
		{ unitPrice = 1000, quantity = 5, numOwnerItems = 0 },  -- profit 1000/u >= 500 -> TAKE
		{ unitPrice = 1800, quantity = 10, numOwnerItems = 0 }, -- profit 200/u < 500 -> STOP!
	}
	SE.StartVendorCheck(vCommDeal)
	SE.OnEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 58002)
	check(vCommDeal.status == "ready_to_buy" and vCommDeal.buyQty == 5 and vCommDeal.totalCost == 5000 and vCommDeal.profitPerUnit == 1000,
		"AH-039a1: applyVendorCommodityTiers stops before tiers with profitPerUnit < vendorMinProfitCopper (got qty=" .. tostring(vCommDeal.buyQty) .. ")")

	-- AH-039a3: StartCommodityBuy & handleCommodityPriceUpdated enforce total <= (vSell - vMinP) * qty
	ahCalls = {}
	SE.SetOption("tolerancePct", 50)
	local okVStart = SE.StartCommodityBuy(vCommDeal)
	check(okVStart == true, "AH-039a3: Started vendor commodity buy")
	-- vSell=2000, vMinP=500, qty=5 => ceiling = 1500 * 5 = 7500; quote at 7600 (still < 10000 vendor proceeds) must abort!
	SE.OnEvent("COMMODITY_PRICE_UPDATED", 1520, 7600)
	check(SE.GetPurchaseState() == nil and ahCalls[#ahCalls] and ahCalls[#ahCalls].fn == "CancelCommoditiesPurchase",
		"AH-039a3: Vendor commodity quote above (vSell - vMinP) * qty ceiling aborts cleanly")
	SE.SetOption("tolerancePct", 5)

	-- AH-039a2: applyVendorItemRows checks profitPerUnit >= minProfit AND builds sorted multi-lot buyQueue
	mockItemInfo[58003] = { "Vendor Stack 58003", "|cffffffff|Hitem:58003|h[Vendor Stack 58003]|h|r", 1, 2000, 5 }
	mockItemInfo[mockItemInfo[58003][2]] = mockItemInfo[58003]
	local vItemDeal = { idKey = "vendor:58003", kind = "item", mode = "vendor", itemID = 58003, isCommodity = false, vendorSell = 2000, status = "unverified" }
	mockItemSearchResults[58003] = {
		-- Lot 1: 5x @ 9000c (unit 1800c, profit 200c/u < minProfit 500c, even though totalProfit 1000c >= 500c!) -> REJECT!
		{ auctionID = 88101, buyoutAmount = 9000, quantity = 5, itemLink = mockItemInfo[58003][2] },
		-- Lot 2: 2x @ 2600c (unit 1300c, profit 700c/u >= 500c) -> KEEP (#2)
		{ auctionID = 88102, buyoutAmount = 2600, quantity = 2, itemLink = mockItemInfo[58003][2] },
		-- Lot 3: 1x @ 1000c (unit 1000c, profit 1000c/u >= 500c) -> KEEP (#1 best profitPerUnit)
		{ auctionID = 88103, buyoutAmount = 1000, quantity = 1, itemLink = mockItemInfo[58003][2] },
	}
	SE.StartVendorCheck(vItemDeal)
	SE.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 58003 })
	check(vItemDeal.status == "ready_to_buy" and type(vItemDeal.buyQueue) == "table" and #vItemDeal.buyQueue == 2
		and vItemDeal.buyQueue[1].auctionID == 88103 and vItemDeal.buyQueue[2].auctionID == 88102
		and vItemDeal.auctionID == 88103 and vItemDeal.buyQty == 3 and vItemDeal.totalProfit == 2400,
		"AH-039a2: applyVendorItemRows enforces profitPerUnit >= minProfit and builds sorted multi-lot buyQueue")
	-- Buying lot #1 advances vendor item buyQueue to lot #2!
	ahCalls = {}
	check(SE.ExecuteVendorBuy(vItemDeal) == true and ahCalls[1].auctionID == 88103, "AH-039a2: Buy vendor lot #1 (88103)")
	SE.OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 88103)
	check(vItemDeal.status == "ready_to_buy" and #vItemDeal.buyQueue == 1 and vItemDeal.auctionID == 88102,
		"AH-039a2: Vendor item purchase #1 advances buyQueue to lot #2 (88102)")
	-- Sniping lot #2 empties queue cleanly
	check(SE.ExecuteVendorBuy(vItemDeal) == true and ahCalls[2].auctionID == 88102, "AH-039a2: Buy vendor lot #2 (88102)")
	SE.OnEvent("UI_ERROR_MESSAGE", 1, "That auction is no longer available.")
	check(vItemDeal.status == "unavailable" and SE.GetPurchaseState() == nil,
		"AH-039a2: Sniping last vendor queue lot marks deal unavailable")
	SE.SetOption("vendorMinProfitCopper", 0)

	-- AH-039b1: Gap commodity quote slippage aborts when netProfit <= 0 or < minProfitCopper, and recomputes p.estProfit on accept
	SE.SetOption("tolerancePct", 20)
	SE.SetOption("minProfitCopper", 5000)
	local slipDeal = {
		idKey = "gap:58004", kind = "commodity", mode = "gap", itemID = 58004,
		itemName = "Slippage Herb", buyQty = 10, totalCost = 80000, relistPrice = 10000,
		ahCutRate = 0.05, netProfit = 15000, status = "ready",
	}
	-- Gross = 100000, after 5% cut = 95000. At quoted total = 92000 (within 20% tol 96000), netProfit = 3000 < minProfit 5000 -> ABORT!
	ahCalls = {}
	check(SE.StartCommodityBuy(slipDeal) == true, "AH-039b1: Started Gap commodity buy")
	SE.OnEvent("COMMODITY_PRICE_UPDATED", 9200, 92000)
	check(SE.GetPurchaseState() == nil and ahCalls[#ahCalls].fn == "CancelCommoditiesPurchase",
		"AH-039b1: Gap commodity quote eroding netProfit below minProfitCopper aborts even within tolerancePct")
	-- At quoted total = 86000, netProfit = 95000 - 86000 = 9000 (>= 5000) -> ACCEPTED with live p.estProfit = 9000 (not stale 15000)!
	local prevEstProfit = SE.GetSessionStats().estProfit
	slipDeal.status = "ready"
	check(SE.StartCommodityBuy(slipDeal) == true, "AH-039b1: Started 2nd Gap commodity buy")
	SE.OnEvent("COMMODITY_PRICE_UPDATED", 8600, 86000)
	local psLive = SE.GetPurchaseState()
	check(psLive ~= nil and psLive.state == "awaiting_confirm" and psLive.estProfit == 9000,
		"AH-039b1: Gap commodity quote updates p.estProfit from verifiedTotalPrice (expected 9000, got " .. tostring(psLive and psLive.estProfit) .. ")")
	SE.ConfirmCommodityBuy(slipDeal)
	SE.OnEvent("COMMODITY_PURCHASE_SUCCEEDED")
	check(SE.GetSessionStats().estProfit == prevEstProfit + 9000,
		"AH-039b1: Session estProfit logs recomputed post-quote profit (9000), not stale pre-quote (15000)")
	SE.SetOption("tolerancePct", 5)

	-- AH-039b2: StartItemGapBuy & handleSniperUIError reject netProfit <= 0 Tier 2 lots AND enforce LIVE_CHECK_TTL on foundAt
	local lossyTier2Deal = {
		idKey = "gap:58005", kind = "item", mode = "gap", itemID = 58005,
		itemName = "Lossy Tier2 Sword", relistPrice = 100000, ahCutRate = 0.05,
		netProfit = 40000, status = "ready", foundAt = mockNow,
		buyQueue = {
			{ auctionID = 88201, buyoutAmount = 50000, quantity = 1 },  -- profit +45000
			{ auctionID = 88202, buyoutAmount = 100000, quantity = 1 }, -- profit -5000 (LOSS!)
		},
	}
	ahCalls = {}
	check(SE.StartItemGapBuy(lossyTier2Deal) == true and ahCalls[1].auctionID == 88201, "AH-039b2: Started lot #1 (88201)")
	SE.OnEvent("UI_ERROR_MESSAGE", 1, "That auction is no longer available.")
	check(lossyTier2Deal.status == "unavailable" and lossyTier2Deal.needsLiveScan == true and lossyTier2Deal.buyQueue == nil,
		"AH-039b2: handleSniperUIError rejects money-losing post-snipe Tier 2 lot instead of keeping ready")
	-- Direct StartItemGapBuy on money-losing head lot -> rejected ("unprofitable")
	local directLossDeal = {
		idKey = "gap:58006", kind = "item", mode = "gap", itemID = 58006,
		itemName = "Direct Loss Blade", relistPrice = 100000, ahCutRate = 0.05,
		netProfit = -5000, status = "ready", foundAt = mockNow,
		buyQueue = { { auctionID = 88203, buyoutAmount = 100000, quantity = 1 } },
	}
	local okLoss, errLoss = SE.StartItemGapBuy(directLossDeal)
	check(okLoss == false and errLoss == "unprofitable" and directLossDeal.status == "not_profitable",
		"AH-039b2: StartItemGapBuy refuses money-losing lot (netProfit <= 0 / estProfit <= 0)")
	-- Stale foundAt past LIVE_CHECK_TTL (60s) -> rejected ("expired")
	local staleGapDeal = {
		idKey = "gap:58007", kind = "item", mode = "gap", itemID = 58007,
		itemName = "Stale Gap Blade", relistPrice = 100000, ahCutRate = 0.05,
		netProfit = 40000, status = "ready", foundAt = mockNow - (SE.LIVE_CHECK_TTL + 5),
		buyQueue = { { auctionID = 88204, buyoutAmount = 50000, quantity = 1 } },
	}
	local okStale, errStale = SE.StartItemGapBuy(staleGapDeal)
	check(okStale == false and errStale == "expired" and staleGapDeal.needsLiveScan == true and staleGapDeal.buyQueue == nil,
		"AH-039b2: StartItemGapBuy enforces LIVE_CHECK_TTL on deal.foundAt")

	-- AH-039b3: BuildGapShortlist floating-point effCeilingRatio does not prematurely prune at 1/(1+0.35)=74.074%
	-- With minGapPct=35, old floor(100/1.35)=74% pruned minPrice=7405 vs refPrice=10000; float 0.74074*10000=7407 keeps it!
	local origBrowseCache39 = SE.browseCache
	local origDemand39 = SE.GetItemDemand
	local origRef39 = SE.GetReferencePrice
	SE.browseCache = {
		[58008] = { itemID = 58008, economy = "Forever-EU", minPrice = 7405, totalQuantity = 50, isCommodity = true, updatedAt = mockNow },
	}
	SE.GetItemDemand = function(id)
		if id == 58008 then return 100, 0.5, "mock" end
		return origDemand39(id)
	end
	SE.GetReferencePrice = function(id)
		if id == 58008 then return 10000, "mock" end
		return origRef39(id)
	end
	local fpShort = SE.BuildGapShortlist({
		econ = "Forever-EU", browseOnly = true, forceRedrill = true,
		buyCeilingPct = 90, minGapPct = 35, minRoiPct = 10, minDailySales = 1, minQty = 1, minProfitCopper = 100,
	})
	local found58008 = false
	for _, entry in ipairs(fpShort) do
		if entry.itemID == 58008 then found58008 = true end
	end
	check(found58008 == true, "AH-039b3: BuildGapShortlist floating-point effCeilingRatio keeps valid 74.05% deal at minGapPct=35 (not pruned by 74% floor)")
	SE.browseCache = origBrowseCache39
	SE.GetItemDemand = origDemand39
	SE.GetReferencePrice = origRef39
	SE.ClearVendorDeals()
	SE.ClearGapDeals()
end

check(ledgerAppendCalls == 0, "Analytics.Store.Append still called 0 times across all regression & All-Items paths")

print("PASS: test_sniper (" .. assertions .. " assertions)")
