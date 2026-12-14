-- Offline Lua 5.1 Verification Suite for MM Cancel (AHCancelEngine + UI_AHCancelTab)
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local addonDir = hostEnv.addonDir
local check = hostEnv.check

-- Explicitly load UI_AHChrome.lua, AHCancelEngine.lua, UI_AHCancelTab.lua if not already on ns
local function loadAddonFile(relPath)
	local chunk, err = loadfile(addonDir .. relPath)
	check(chunk ~= nil, "loadfile failed for " .. relPath .. ": " .. tostring(err))
	chunk("MerchantMaster", ns)
end

if not ns.AHChrome then loadAddonFile("UI_AHChrome.lua") end
if not ns.AHCancelEngine then loadAddonFile("AHCancelEngine.lua") end
if not ns.AHCancelTab then loadAddonFile("UI_AHCancelTab.lua") end

local Chrome = ns.AHChrome
local Engine = ns.AHCancelEngine
local Tab = ns.AHCancelTab

check(type(Chrome) == "table", "ns.AHChrome loaded")
check(type(Engine) == "table", "ns.AHCancelEngine loaded")
check(type(Tab) == "table", "ns.AHCancelTab loaded")

---------------------------------------------------------------------------------------------------
-- Deterministic Test Harness (Clock, Timers, AH Frame, C_AuctionHouse, SPACE Override Mocks)
---------------------------------------------------------------------------------------------------
local simMono = 5000.0
local simWall = 1794500000
_G.GetTime = function() return simMono end
_G.time = function() return simWall end

local scheduledTimers = {}
_G.C_Timer.NewTimer = function(delay, cb)
	local rec = { delay = delay, due = simMono + (delay or 0), cb = cb, canceled = false }
	function rec:Cancel() self.canceled = true end
	scheduledTimers[#scheduledTimers + 1] = rec
	return rec
end

local function fireDueTimers(targetMono)
	simMono = targetMono
	local fired = 0
	for i = 1, #scheduledTimers do
		local t = scheduledTimers[i]
		if (not t.canceled) and t.due <= simMono then
			t.canceled = true
			fired = fired + 1
			if type(t.cb) == "function" then t.cb() end
		end
	end
	return fired
end

local function clearTimers()
	scheduledTimers = {}
end

-- Override binding + combat + keyboard focus harness
local overrideBindings = {}
local combatActive = false
local keyboardFocus = nil
_G.InCombatLockdown = function() return combatActive end
_G.GetCurrentKeyBoardFocus = function() return keyboardFocus end
_G.SetOverrideBindingClick = function(owner, isPriority, key, btnName, mouseBtn)
	overrideBindings[key] = { owner = owner, btnName = btnName, mouseBtn = mouseBtn }
end
_G.ClearOverrideBindings = function(owner)
	for k, v in pairs(overrideBindings) do
		if v.owner == owner then overrideBindings[k] = nil end
	end
end

-- Full modern AuctionHouseFrame mock with Tabs + SetDisplayMode
local ahf = _G.AuctionHouseFrame
ahf:SetSize(1080, 620)
ahf.Tabs = {
	_G.CreateFrame("Button", "AuctionHouseFrameTab1", ahf),
	_G.CreateFrame("Button", "AuctionHouseFrameTab2", ahf),
	_G.CreateFrame("Button", "AuctionHouseFrameTab3", ahf),
}
ahf.SetDisplayMode = function(self, mode) self._displayMode = mode end
ahf:Show()

-- Mock C_AuctionHouse state
local mockOwned = {}
local mockItemKeyInfo = {}
local mockCommResults = {}
local mockItemResults = {}
local mockHasSearchResults = {}
local mockCanCancel = {}
local mockCancelCost = {}
local mockThrottleReady = true
local sentQueries = {}
local canceledAuctionIDs = {}
local ownedQueryCalls = 0
local flushCalls = 0

local origFlush = ns.MarketScan and ns.MarketScan.FlushUndercutRefresh
if ns.MarketScan then
	ns.MarketScan.FlushUndercutRefresh = function(...)
		flushCalls = flushCalls + 1
		if origFlush then return origFlush(...) end
	end
end

local function makeKeySig(k)
	if type(k) ~= "table" then return "" end
	return tostring(k.itemID or 0) .. ":" .. tostring(k.itemLevel or 0) .. ":" .. tostring(k.itemSuffix or 0) .. ":" .. tostring(k.battlePetSpeciesID or 0)
end

local ah = _G.C_AuctionHouse
ah.IsThrottledMessageSystemReady = function() return mockThrottleReady end
ah.QueryOwnedAuctions = function(sorts) ownedQueryCalls = ownedQueryCalls + 1 end
ah.GetNumOwnedAuctions = function() return #mockOwned end
ah.GetOwnedAuctionInfo = function(idx) return mockOwned[idx] end
ah.GetItemKeyInfo = function(k)
	local iid = type(k) == "table" and k.itemID or nil
	return mockItemKeyInfo[iid] or { itemName = "Item #" .. tostring(iid), isCommodity = true, quality = 1, iconFileID = 134400 }
end
ah.GetItemCommodityStatus = function(k)
	local iid = type(k) == "table" and k.itemID or nil
	local info = mockItemKeyInfo[iid]
	if info and info.isCommodity == false then return _G.Enum.ItemCommodityStatus.Item end
	return _G.Enum.ItemCommodityStatus.Commodity
end
ah.SendSearchQuery = function(key, sorts, splitOwned)
	sentQueries[#sentQueries + 1] = { fn = "SendSearchQuery", key = key, sorts = sorts, splitOwned = splitOwned, sig = makeKeySig(key) }
end
ah.SendSellSearchQuery = function(key, sorts, splitOwned)
	sentQueries[#sentQueries + 1] = { fn = "SendSellSearchQuery", key = key, sorts = sorts, splitOwned = splitOwned, sig = makeKeySig(key) }
end
ah.GetNumCommoditySearchResults = function(itemID)
	local list = mockCommResults[itemID]
	return list and #list or 0
end
ah.GetCommoditySearchResultInfo = function(itemID, idx)
	local list = mockCommResults[itemID]
	return list and list[idx] or nil
end
ah.GetNumItemSearchResults = function(key)
	local list = mockItemResults[makeKeySig(key)]
	return list and #list or 0
end
ah.GetItemSearchResultInfo = function(key, idx)
	local list = mockItemResults[makeKeySig(key)]
	return list and list[idx] or nil
end
ah.HasSearchResults = function(key)
	return mockHasSearchResults[makeKeySig(key)] == true
end
ah.CanCancelAuction = function(aid)
	if mockCanCancel[aid] ~= nil then return mockCanCancel[aid] end
	return true
end
ah.GetCancelCost = function(aid)
	return mockCancelCost[aid] or 0
end
ah.CancelAuction = function(aid)
	canceledAuctionIDs[#canceledAuctionIDs + 1] = aid
end

-- Mock C_Item.GetItemInfoInstant for equipment vs commodity detection
local mockClassIDs = {}
_G.C_Item.GetItemInfoInstant = function(idOrLink)
	local iid = type(idOrLink) == "number" and idOrLink or tonumber(tostring(idOrLink):match("item:(%d+)")) or 0
	local cid = mockClassIDs[iid] or 7 -- 7 = Trade Goods default
	return iid, "Type", "SubType", "", 134400, cid, 0
end

local function resetMocks()
	Engine.OnAuctionHouseClosed()
	clearTimers()
	mockOwned = {}
	mockItemKeyInfo = {}
	mockCommResults = {}
	mockItemResults = {}
	mockHasSearchResults = {}
	mockCanCancel = {}
	mockCancelCost = {}
	mockClassIDs = {}
	mockThrottleReady = true
	sentQueries = {}
	canceledAuctionIDs = {}
	ownedQueryCalls = 0
	flushCalls = 0
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
	_G.MerchantMasterDB = _G.MerchantMasterDB or {}
	_G.MerchantMasterDB.ahPrices = {}
	_G.MerchantMasterDB.ahCancel = { skipOwnAlts = true, skipEstimatedAlts = true }
	_G.MerchantMasterDB.chars = {
		["Normal-Horde-Forever-AltBanker"] = { name = "AltBanker", economy = "Normal-Horde" },
		["Normal-Horde-Forever-AltAlch"] = { name = "AltAlch", economy = "Normal-Horde" },
	}
	_G.MerchantMasterLedgerDB = { lots = {}, wealth = {}, inventory = {} }
	Engine.SetOption("skipOwnAlts", true)
	Engine.SetOption("skipEstimatedAlts", true)
	Engine.SetOption("oneClickRowCancel", false)
	Engine.SetFilter("all")
	Engine.SetSearchText("")
end

---------------------------------------------------------------------------------------------------
-- Test 1: OWNED_AUCTIONS_UPDATED Parsing + <1ms Pre-Triage + Gold-at-Risk Priority + PromoteItemKey
---------------------------------------------------------------------------------------------------
resetMocks()
do
	local econ = ns.DetectActiveEconomy and ns.DetectActiveEconomy() or "Normal-Horde"
	_G.MerchantMasterDB.ahPrices[econ] = {
		[1001] = { price = 8000, qty = 50 },   -- cached cheaper than our 10000 -> ~Undercut (risk = 10000*10 = 100000)
		[1002] = { price = 15000, qty = 20 },  -- cached cheaper than our 20000 -> ~Undercut (risk = 20000*20 = 400000, HIGHER!)
		[1003] = { price = 50000, qty = 10 },  -- cached >= our 40000 -> Cached Safe
		-- 1004 has no cached price -> Unscanned (value = 300000)
		[1005] = { price = 9000, qty = 10 },   -- cached cheaper than our 12000, but matched by AltAlch lot -> Cached Safe
	}
	_G.MerchantMasterLedgerDB.lots["Normal-Horde-Forever-AltAlch"] = {
		[1005] = { { itemID = 1005, postedAt = simWall - 600, qty = 5, unit = 9000 } },
	}

	mockItemKeyInfo[1001] = { itemName = "Peacebloom", isCommodity = true, quality = 1 }
	mockItemKeyInfo[1002] = { itemName = "Black Lotus", isCommodity = true, quality = 2 }
	mockItemKeyInfo[1003] = { itemName = "Arcanite Bar", isCommodity = true, quality = 2 }
	mockItemKeyInfo[1004] = { itemName = "Flask of the Titans", isCommodity = true, quality = 2 }
	mockItemKeyInfo[1005] = { itemName = "Dreamfoil", isCommodity = true, quality = 1 }
	mockItemKeyInfo[1006] = { itemName = "Bidded Ring", isCommodity = false, isEquipment = true, quality = 3 }
	mockClassIDs[1006] = 4

	mockOwned = {
		{ auctionID = 11, itemKey = { itemID = 1001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 10, buyoutAmount = 10000, status = 0, timeLeftSeconds = 7200 },
		{ auctionID = 12, itemKey = { itemID = 1002, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 20, buyoutAmount = 20000, status = 0, timeLeftSeconds = 7200 },
		{ auctionID = 13, itemKey = { itemID = 1003, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 5, buyoutAmount = 40000, status = 0, timeLeftSeconds = 7200 },
		{ auctionID = 14, itemKey = { itemID = 1004, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 6, buyoutAmount = 50000, status = 0, timeLeftSeconds = 7200 },
		{ auctionID = 15, itemKey = { itemID = 1005, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 4, buyoutAmount = 12000, status = 0, timeLeftSeconds = 7200 },
		{ auctionID = 16, itemKey = { itemID = 1006, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 1, buyoutAmount = 80000, bidAmount = 50000, bidder = "SomeBuyer", status = 0 },
		{ auctionID = 17, itemKey = { itemID = 1001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 2, buyoutAmount = 10000, status = 1 }, -- sold
	}

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	local st = Engine.GetState()
	check(#st.ownedRows == 7, "Ingested 7 owned rows")
	check(st.counts.active == 6 and st.counts.sold == 1, "6 active, 1 sold")
	check(st.rowsByAuctionID[11].status == "cached_undercut" and st.rowsByAuctionID[11].statusLabel == "~Undercut", "1001 pre-triaged as ~Undercut")
	check(st.rowsByAuctionID[12].status == "cached_undercut", "1002 pre-triaged as ~Undercut")
	check(st.rowsByAuctionID[13].status == "cached_safe" and st.rowsByAuctionID[13].statusLabel == "Cached Safe", "1003 pre-triaged as Cached Safe")
	check(st.rowsByAuctionID[14].status == "unknown", "1004 pre-triaged as unknown")
	check(st.rowsByAuctionID[15].status == "cached_safe", "1005 matched alt lot -> Cached Safe")
	check(st.rowsByAuctionID[16].status == "has_bid" and st.rowsByAuctionID[16].hasBid == true, "1006 flagged has_bid")
	check(st.totals.goldAtRisk == (100000 + 400000), "Gold at Risk = 500000 before Query #1")
	check(st.totals.totalPending == 10000, "Pending sales total = 10000 (Sold buyoutAmount is total stack payout, not per-unit)")
	check(st.rowsByAuctionID[17].totalValue == 10000 and st.rowsByAuctionID[17].unitPrice == 5000,
		"Sold row 17 keeps totalValue=10000 and derives unitPrice=5000 for quantity=2")
	check(#sentQueries == 0, "Zero queries sent during pre-triage")

	-- Select row 11 so we verify tier 1 (selected) -> tier 2 (warm undercut 1002) -> tier 3 (unscanned 1004) -> tier 4 (tail 1003, 1005)
	Engine.SelectAuction(11)
	local okScan = Engine.StartScan()
	check(okScan == true, "StartScan succeeded")
	check(ns.AHChannel.GetOwner() == "ah_undercut", "AHChannel acquired as ah_undercut")
	check(#sentQueries == 1 and sentQueries[1].key.itemID == 1001, "Query #1 is selected item 1001")
	check(sentQueries[1].splitOwned == true, "splitOwnedItems=true passed")
	check(sentQueries[1].sorts[1].sortOrder == _G.Enum.AuctionHouseSortOrder.Price, "Commodity sortOrder = Price")

	-- Verify remaining queue order: 1002 (warm undercut 400k) -> 1004 (unscanned 300k) -> 1003 (safe 200k) -> 1005 (safe 48k)
	local qh = st.scanQueueHead or 1
	check(st.scanQueue[qh].itemID == 1002, "Queue[head+0] is highest warm-cache Gold at Risk (1002)")
	check(st.scanQueue[qh + 1].itemID == 1004, "Queue[head+1] is high-value unscanned (1004)")
	check(st.scanQueue[qh + 2].itemID == 1003, "Queue[head+2] is higher-value tail (1003)")
	check(st.scanQueue[qh + 3].itemID == 1005, "Queue[head+3] is lower-value tail (1005)")

	-- PromoteItemKey moves 1005 from index head+3 to front of queue!
	local promoted = Engine.PromoteItemKey(st.rowsByAuctionID[15].queryKeySig)
	check(promoted == true and st.scanQueue[st.scanQueueHead or 1].itemID == 1005, "PromoteItemKey moved 1005 to front of queue")
end

---------------------------------------------------------------------------------------------------
-- Test 2: Commodity Tied-Price (Exclusive vs Partial), Verified Own Alt, Mixed Tier, Estimated Alt
---------------------------------------------------------------------------------------------------
resetMocks()
do
	mockItemKeyInfo[2001] = { itemName = "Silverleaf", isCommodity = true, quality = 1 }
	mockItemKeyInfo[2002] = { itemName = "Earthroot", isCommodity = true, quality = 1 }
	mockItemKeyInfo[2003] = { itemName = "Mageroyal", isCommodity = true, quality = 1 }
	mockItemKeyInfo[2004] = { itemName = "Briarthorn", isCommodity = true, quality = 1 }
	mockItemKeyInfo[2005] = { itemName = "Stranglekelp", isCommodity = true, quality = 1 }

	-- Unexpired alt lot for 2005 (truncated owners test)
	_G.MerchantMasterLedgerDB.lots["Normal-Horde-Forever-AltBanker"] = {
		[2005] = { { itemID = 2005, postedAt = simWall - 1200, qty = 15, unit = 900 } },
	}

	mockOwned = {
		{ auctionID = 21, itemKey = { itemID = 2001 }, quantity = 10, buyoutAmount = 1000, status = 0 }, -- Exclusive own tier -> Safe
		{ auctionID = 22, itemKey = { itemID = 2002 }, quantity = 10, buyoutAmount = 1000, status = 0 }, -- Partial tied tier (10 of 25) -> Undercut (15 ahead)
		{ auctionID = 23, itemKey = { itemID = 2003 }, quantity = 10, buyoutAmount = 1000, status = 0 }, -- Verified Own Alt (AltBanker) -> own_alt
		{ auctionID = 24, itemKey = { itemID = 2004 }, quantity = 10, buyoutAmount = 1000, status = 0 }, -- Mixed tier (AltBanker + Stranger) -> Undercut
		{ auctionID = 25, itemKey = { itemID = 2005 }, quantity = 10, buyoutAmount = 1000, status = 0 }, -- Truncated owners + matching alt lot -> own_alt_est
	}

	mockCommResults[2001] = {
		{ unitPrice = 1000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 1200, quantity = 50, containsOwnerItem = false, numOwnerItems = 0, owners = { "Other" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[2002] = {
		{ unitPrice = 1000, quantity = 25, containsOwnerItem = true, numOwnerItems = 10, owners = {}, totalNumberOfOwners = 2 },
	}
	mockCommResults[2003] = {
		{ unitPrice = 950, quantity = 20, containsOwnerItem = false, numOwnerItems = 0, owners = { "AltBanker" }, totalNumberOfOwners = 1 },
		{ unitPrice = 1000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[2004] = {
		{ unitPrice = 950, quantity = 20, containsOwnerItem = false, numOwnerItems = 0, owners = { "AltBanker", "CompetitorX" }, totalNumberOfOwners = 2 },
		{ unitPrice = 1000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[2005] = {
		-- Truncated owners (#owners == 0 < totalNumberOfOwners == 1) -> triggers FindEstimatedAltLot
		{ unitPrice = 900, quantity = 15, containsOwnerItem = false, numOwnerItems = 0, owners = {}, totalNumberOfOwners = 1 },
		{ unitPrice = 1000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	-- Drain all 5 queries in dispatched order
	local guard = 0
	while Engine.GetState().scanning and guard < 10 do
		guard = guard + 1
		local q = Engine.GetState().activeQuery
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", q.itemID)
	end

	local st = Engine.GetState()
	check(st.scanning == false and st.scanStatus == "complete", "All 5 commodity queries completed")
	check(ns.AHChannel.GetOwner() == nil, "AHChannel released on scan complete")
	check(flushCalls >= 1, "MarketScan.FlushUndercutRefresh called on scan complete")

	check(st.rowsByAuctionID[21].status == "safe" and st.rowsByAuctionID[21].itemsAhead == 0, "2001 exclusive tier -> Safe (0 ahead)")
	check(st.rowsByAuctionID[22].status == "undercut" and st.rowsByAuctionID[22].itemsAhead == 15, "2002 partial tied tier -> Undercut (15 external ahead)")
	check(st.rowsByAuctionID[23].status == "own_alt" and st.rowsByAuctionID[23].statusLabel == "Own Alt (AltBanker)", "2003 verified own alt -> Own Alt (AltBanker)")
	check(st.rowsByAuctionID[24].status == "undercut", "2004 mixed alt+external tier -> Undercut")
	check(st.rowsByAuctionID[25].status == "own_alt_est" and st.rowsByAuctionID[25].statusLabel == "Own Alt (Est.)", "2005 truncated owners + alt lot -> Own Alt (Est.)")

	-- With skipOwnAlts=true & skipEstimatedAlts=true, only 22 and 24 are in undercutQueue
	check(#st.undercutQueue == 2, "Only external undercuts (22, 24) in undercutQueue when skipOwnAlts & skipEstimatedAlts enabled")

	-- Toggle skipOwnAlts = false -> 23 enters undercutQueue
	Engine.SetOption("skipOwnAlts", false)
	check(#Engine.GetState().undercutQueue == 3, "Disabling skipOwnAlts adds verified own_alt (23) to undercutQueue")
	check(_G.MerchantMasterDB.ahCancel.skipOwnAlts == false, "skipOwnAlts persisted to MerchantMasterDB.ahCancel")

	-- Toggle skipEstimatedAlts = false -> 25 enters undercutQueue
	Engine.SetOption("skipEstimatedAlts", false)
	check(#Engine.GetState().undercutQueue == 4, "Disabling skipEstimatedAlts adds own_alt_est (25) to undercutQueue")

	-- Market Overview rungs cached (zero-query)
	local rungs2003 = st.marketByQuerySig[st.rowsByAuctionID[23].queryKeySig]
	check(type(rungs2003) == "table" and #rungs2003 == 2 and rungs2003[1].ownerKind == "own_alt", "Market Overview rungs retained for zero-query view")
end

---------------------------------------------------------------------------------------------------
-- Test 3: Deadlock Fix (resultCount == 0), Wrong-Item Rejection, Stale Gen, Watchdog & Throttle
---------------------------------------------------------------------------------------------------
resetMocks()
do
	mockItemKeyInfo[3001] = { itemName = "EmptyHerb", isCommodity = true }
	mockItemKeyInfo[3002] = { itemName = "WatchdogOre", isCommodity = true }
	mockItemKeyInfo[3003] = { itemName = "ThrottledGem", isCommodity = true }

	mockOwned = {
		{ auctionID = 31, itemKey = { itemID = 3001 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 32, itemKey = { itemID = 3002 }, quantity = 4, buyoutAmount = 4000, status = 0 },
		{ auctionID = 33, itemKey = { itemID = 3003 }, quantity = 3, buyoutAmount = 3000, status = 0 },
	}
	mockCommResults[3001] = {} -- 0 results!
	mockCommResults[3003] = {
		{ unitPrice = 2500, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
	}

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.SelectAuction(31)
	Engine.StartScan()
	local st = Engine.GetState()
	check(st.activeQuery.itemID == 3001, "Active query is 3001")

	-- Wrong-item payload MUST be ignored!
	local handledWrong = Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 9999)
	check(handledWrong == false and st.activeQuery.itemID == 3001, "Wrong itemID payload rejected without state mutation")

	-- First 0-result event with HasSearchResults=false -> retries ONCE
	local qBefore = #sentQueries
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 3001)
	check(#sentQueries == qBefore + 1 and st.activeQuery.itemID == 3001 and st.activeQuery.zeroRetried == true, "resultCount==0 retried once when not HasSearchResults")

	-- Second 0-result event -> marks no_results and advances (NO deadlock!)
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 3001)
	check(st.rowsByAuctionID[31].status == "no_results", "3001 marked no_results after single retry")
	check(st.activeQuery ~= nil and st.activeQuery.itemID == 3002, "Advanced past 0-result item to 3002")

	-- 10s Watchdog fires on 3002 -> marks timeout and advances to 3003
	fireDueTimers(simMono + 10.5)
	check(st.rowsByAuctionID[32].status == "timeout", "3002 timed out via 10s watchdog")
	check(st.activeQuery ~= nil and st.activeQuery.itemID == 3003, "Watchdog advanced scan to 3003")

	-- Throttled message dropped -> pauses until AUCTION_HOUSE_THROTTLED_SYSTEM_READY then re-dispatches
	local qBeforeDrop = #sentQueries
	Engine.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
	check(st.waitingThrottleReady == true, "THROTTLED_MESSAGE_DROPPED armed waitingThrottleReady")
	Engine.HandleEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
	check(#sentQueries == qBeforeDrop + 1 and st.waitingThrottleReady == false, "THROTTLED_SYSTEM_READY re-dispatched 3003")

	-- Complete 3003
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 3003)
	check(st.rowsByAuctionID[33].status == "undercut", "3003 recovered and evaluated as undercut")
	check(st.scanning == false, "Scan finished cleanly after all recovery paths")
end

---------------------------------------------------------------------------------------------------
-- Test 3B: PauseScan / Resume + Stale Generation Rejection + Channel Busy + Browse Failure
---------------------------------------------------------------------------------------------------
resetMocks()
do
	mockItemKeyInfo[3101] = { itemName = "PauseHerbA", isCommodity = true }
	mockItemKeyInfo[3102] = { itemName = "PauseHerbB", isCommodity = true }
	mockOwned = {
		{ auctionID = 311, itemKey = { itemID = 3101 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 312, itemKey = { itemID = 3102 }, quantity = 5, buyoutAmount = 4000, status = 0 },
	}
	mockCommResults[3101] = {
		{ unitPrice = 4500, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[3102] = {
		{ unitPrice = 4000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	-- Channel busy blocks StartScan cleanly
	ns.AHChannel.TryAcquire("cart_buyer", "commodity")
	local okBusy, errBusy = Engine.StartScan()
	check(okBusy == false and errBusy == "busy:cart_buyer", "StartScan respects busy AHChannel")
	ns.AHChannel.Release("cart_buyer")

	-- Start, complete first item (3101), then PauseScan on second item (3102)
	Engine.SelectAuction(311)
	check(Engine.StartScan() == true, "StartScan acquires channel once free")
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 3101)
	local st = Engine.GetState()
	check(st.rowsByAuctionID[311].status == "undercut" and st.activeQuery.itemID == 3102, "3101 completed, 3102 in flight")

	local genBeforePause = st.scanGeneration
	check(Engine.PauseScan() == true, "PauseScan succeeded")
	check(st.paused == true and st.scanning == false and ns.AHChannel.GetOwner() == nil, "PauseScan released channel and preserved queue")
	check(st.scanGeneration > genBeforePause, "PauseScan bumped monotonic scanGeneration")

	-- Late response to 3102 while paused MUST be ignored
	local handledLate = Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 3102)
	check(handledLate == false and st.rowsByAuctionID[312].liveScanned == false, "Stale payload after PauseScan ignored")

	-- Resume via StartScan: scans ONLY remaining item (3102), not 3101 again
	local qBeforeResume = #sentQueries
	check(Engine.StartScan() == true, "StartScan resumed paused queue")
	check(#sentQueries == qBeforeResume + 1 and sentQueries[#sentQueries].key.itemID == 3102, "Resumed scan dispatched only remaining item 3102")

	-- AUCTION_HOUSE_BROWSE_FAILURE retries once then marks error and finishes
	Engine.HandleEvent("AUCTION_HOUSE_BROWSE_FAILURE")
	check(st.waitingThrottleReady == true, "First BROWSE_FAILURE arms retry")
	Engine.HandleEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
	Engine.HandleEvent("AUCTION_HOUSE_BROWSE_FAILURE")
	check(st.rowsByAuctionID[312].status == "error" and st.scanning == false, "Second BROWSE_FAILURE marks error and completes cleanly")
end

---------------------------------------------------------------------------------------------------
-- Test 4: Base-Key Equipment Coalescing & Truncation Fallback + Wrong Variant Rejection
---------------------------------------------------------------------------------------------------
resetMocks()
do
	mockClassIDs[4001] = 2 -- Weapon (Equipment!)
	mockItemKeyInfo[4001] = { itemName = "Phantom Blade", isCommodity = false, isEquipment = true, quality = 3 }

	local keyBear = { itemID = 4001, itemLevel = 45, itemSuffix = 101, battlePetSpeciesID = 0 }
	local keyTiger = { itemID = 4001, itemLevel = 45, itemSuffix = 202, battlePetSpeciesID = 0 }
	local keyHigh = { itemID = 4001, itemLevel = 55, itemSuffix = 101, battlePetSpeciesID = 0 }

	mockOwned = {
		{ auctionID = 41, itemKey = keyBear,  quantity = 1, buyoutAmount = 50000, status = 0 },
		{ auctionID = 42, itemKey = keyTiger, quantity = 1, buyoutAmount = 60000, status = 0 },
		{ auctionID = 43, itemKey = keyHigh,  quantity = 1, buyoutAmount = 90000, status = 0 },
	}

	local baseKey = { itemID = 4001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	mockItemResults[makeKeySig(baseKey)] = {
		-- Bear variant: we are cheapest (41)
		{ auctionID = 41, itemKey = keyBear, buyoutAmount = 50000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
		{ auctionID = 901, itemKey = keyBear, buyoutAmount = 55000, quantity = 1, containsOwnerItem = false, owners = { "Rival1" }, totalNumberOfOwners = 1 },
		-- Tiger variant: rival cheaper (58000 < 60000) before our auction 42
		{ auctionID = 902, itemKey = keyTiger, buyoutAmount = 58000, quantity = 1, containsOwnerItem = false, owners = { "Rival2" }, totalNumberOfOwners = 1 },
		{ auctionID = 42, itemKey = keyTiger, buyoutAmount = 60000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
		-- High variant (iLvl 55): own auction 43 ABSENT on page 1 (truncated!), rival at 70000 < 90000 -> truncation fallback!
		{ auctionID = 903, itemKey = keyHigh, buyoutAmount = 70000, quantity = 1, containsOwnerItem = false, owners = { "Rival3" }, totalNumberOfOwners = 1 },
	}

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	local st = Engine.GetState()

	-- All 3 equipment variants MUST coalesce into ONE base-key query (itemLevel=0, itemSuffix=0)
	check(st.scanTotal == 1 and #sentQueries == 1, "3 equipment variants coalesced into 1 base-key query")
	check(sentQueries[1].fn == "SendSellSearchQuery", "Equipment query uses SendSellSearchQuery")
	check(sentQueries[1].key.itemLevel == 0 and sentQueries[1].key.itemSuffix == 0, "Base-key query has itemLevel=0, itemSuffix=0")
	check(sentQueries[1].sorts[1].sortOrder == _G.Enum.AuctionHouseSortOrder.Buyout, "Item sortOrder = Buyout")

	-- Wrong variant payload MUST be rejected!
	local wrongVar = Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", keyBear)
	check(wrongVar == false and st.scanning == true, "Non-matching variant payload rejected")

	-- Exact base-key payload updates all 3 variants locally!
	Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", baseKey)
	check(st.scanning == false, "Equipment coalesced scan completed in 1 query")
	check(st.rowsByAuctionID[41].status == "safe", "Bear variant (41) is Safe")
	check(st.rowsByAuctionID[42].status == "undercut" and st.rowsByAuctionID[42].minPrice == 58000, "Tiger variant (42) is Undercut at 58000")
	check(st.rowsByAuctionID[43].status == "undercut" and st.rowsByAuctionID[43].truncatedFallback == true and st.rowsByAuctionID[43].minPrice == 70000,
		"High variant (43) absent on page 1 caught by truncation fallback (minPrice < buyoutAmount)")
end

---------------------------------------------------------------------------------------------------
-- Test 5: Optimistic 0ms Cancel, Cursor Advance, Sibling Recalc, Rollback, CancelCost Confirm, Has Bid, recentlyCanceledIDs
---------------------------------------------------------------------------------------------------
resetMocks()
do
	mockItemKeyInfo[5001] = { itemName = "Fadeleaf", isCommodity = true }
	mockItemKeyInfo[5002] = { itemName = "Khadgar's Whisker", isCommodity = true }
	mockItemKeyInfo[5003] = { itemName = "Bidded Helm", isCommodity = false, isEquipment = true }
	mockClassIDs[5003] = 4

	mockOwned = {
		{ auctionID = 51, itemKey = { itemID = 5001 }, quantity = 20, buyoutAmount = 5000, status = 0 }, -- high risk 100k
		{ auctionID = 52, itemKey = { itemID = 5001 }, quantity = 10, buyoutAmount = 4800, status = 0 }, -- sibling stack at 4800
		{ auctionID = 53, itemKey = { itemID = 5002 }, quantity = 10, buyoutAmount = 4000, status = 0 }, -- 40k risk
		{ auctionID = 54, itemKey = { itemID = 5003, itemLevel = 40 }, quantity = 1, buyoutAmount = 90000, bidAmount = 50000, bidder = "Bidder1", status = 0 },
	}
	mockCancelCost[54] = 2500

	mockCommResults[5001] = {
		{ unitPrice = 4500, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 4800, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 5000, quantity = 20, containsOwnerItem = true, numOwnerItems = 20, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[5002] = {
		{ unitPrice = 3500, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 4000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	while Engine.GetState().scanning do
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", Engine.GetState().activeQuery.itemID)
	end

	local st = Engine.GetState()
	-- Active bid (54) is visible & filterable under has_bid, but EXCLUDED from undercutQueue!
	check(#st.undercutQueue == 3, "51, 52, 53 in undercutQueue; has_bid 54 excluded")
	check(st.undercutQueue[1].auctionID == 51, "Cancel Next targets highest Gold-at-Risk row 51 first")

	Engine.SetFilter("has_bid")
	check(#Engine.GetState().filteredRows == 1 and Engine.GetState().filteredRows[1].auctionID == 54, "has_bid filter shows bidded row 54")
	Engine.SetFilter("all")

	-- Manual cancel on bidded row with GetCancelCost > 0 triggers inline 4s confirmation morph
	local okCost, errCost, fee = Engine.RequestCancel(54)
	check(okCost == false and errCost == "confirm_cancel_cost" and fee == 2500, "GetCancelCost > 0 arms inline confirmation")
	check(st.cancelConfirm ~= nil and st.cancelConfirm.auctionID == 54 and st.cancelConfirm.cancelCost == 2500, "cancelConfirm armed for 54")
	-- 4s confirmation expires cleanly if not confirmed
	fireDueTimers(simMono + 4.5)
	check(Engine.GetState().cancelConfirm == nil, "Inline cancel confirmation expires after 4s")
	-- Re-arm and confirm
	Engine.RequestCancel(54)
	local okConfirmed = Engine.RequestCancel(54, true)
	check(okConfirmed == true and canceledAuctionIDs[#canceledAuctionIDs] == 54, "Confirmed cancelCost calls C_AuctionHouse.CancelAuction(54)")
	-- Simulate UI_ERROR_MESSAGE rollback on 54!
	Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "Not enough gold for cancel fee")
	check(Engine.GetState().pendingCancel[54] == nil and Engine.GetState().rowsByAuctionID[54].pendingCancel == false, "UI_ERROR_MESSAGE rolls back pendingCancel cleanly")

	-- Optimistic 0ms CancelNext(): marks 51 pendingCancel & advances Cancel Next cursor to 52 immediately!
	local okC1 = Engine.CancelNext()
	check(okC1 == true, "CancelNext() succeeded for 51")
	check(st.pendingCancel[51] ~= nil and st.rowsByAuctionID[51].pendingCancel == true, "51 marked pendingCancel optimistically")
	check(st.undercutQueue[1].auctionID == 52, "Cancel Next cursor advanced immediately to 52")

	-- AUCTION_CANCELED removes 51, updates cached rungs & recalculates sibling 52
	local rungsBefore = #st.marketByQuerySig[st.rowsByAuctionID[51].queryKeySig]
	Engine.HandleEvent("AUCTION_CANCELED", 51)
	check(st.rowsByAuctionID[51] == nil, "51 removed on AUCTION_CANCELED")
	check(st.recentlyCanceledIDs[51] ~= nil, "51 recorded in recentlyCanceledIDs")
	check(st.totals.canceledCountSession == 1 and st.totals.canceledGoldSession == 100000, "Session canceled counters updated")
	local rungsAfter = #st.marketByQuerySig[st.rowsByAuctionID[52].queryKeySig]
	check(rungsAfter == rungsBefore - 1, "Cached market rungs updated and sibling stack 52 recalculated")

	-- Out-of-order OWNED_AUCTIONS_UPDATED still containing 51 MUST NOT resurrect 51!
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(Engine.GetState().rowsByAuctionID[51] == nil, "recentlyCanceledIDs prevented out-of-order OWNED_AUCTIONS_UPDATED resurrection of 51")

	-- 8s timeout retries RefreshOwned(true) once + extends 3.0s, then rolls back on 52 if unconfirmed
	local okC2 = Engine.CancelNext()
	check(okC2 == true and Engine.GetState().pendingCancel[52] ~= nil, "52 marked pendingCancel")
	local qBeforeTimeout = ownedQueryCalls
	fireDueTimers(simMono + 8.5)
	check(ownedQueryCalls > qBeforeTimeout, "8s timeout triggers retry RefreshOwned(true)")
	check(Engine.GetState().pendingCancel[52] ~= nil and Engine.GetState().pendingCancel[52].retriedRefresh == true,
		"8s timeout extends pendingCancel 52 once by 3.0s after retry refresh")
	fireDueTimers(simMono + 3.5)
	check(Engine.GetState().pendingCancel[52] == nil and Engine.GetState().rowsByAuctionID[52].pendingCancel == false,
		"Extended 3.0s timeout rolled back unconfirmed pendingCancel 52")
end

---------------------------------------------------------------------------------------------------
-- Test 6: UI Tab Layout, Visual Parity, Pooled Zero-Alloc, 1-Click Hover Freeze, SPACE EditBox/Combat
---------------------------------------------------------------------------------------------------
resetMocks()
do
	mockItemKeyInfo[6001] = { itemName = "Plaguebloom", isCommodity = true, quality = 1 }
	mockItemKeyInfo[6002] = { itemName = "Mountain Silversage", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 61, itemKey = { itemID = 6001 }, quantity = 20, buyoutAmount = 3000, status = 0 },
		{ auctionID = 62, itemKey = { itemID = 6002 }, quantity = 10, buyoutAmount = 4000, status = 0 },
	}
	mockCommResults[6001] = {
		{ unitPrice = 2800, quantity = 15, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 3000, quantity = 20, containsOwnerItem = true, numOwnerItems = 20, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[6002] = {
		{ unitPrice = 4000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}

	local function stripWoWColors(s)
		return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	end

	Tab.EnsureAttached()
	check(Tab.frame ~= nil, "Tab.frame created")
	check(Tab.tabButton ~= nil, "Tab.tabButton registered via LibAHTab")
	check(Tab.tabButton:GetName() == "LibAHFrame-1.0-MerchantMaster_Cancel", "Registered exact LibAHFrame-1.0-MerchantMaster_Cancel button")
	check(Tab.topStrip ~= nil and Tab.topStrip:GetHeight() <= 66,
		"Slim topStrip height <= 66px (NOT 176px; got " .. tostring(Tab.topStrip and Tab.topStrip:GetHeight()) .. ")")
	check(Tab.w.sumCard == nil and Tab.noticeBar == nil, "No bloated bronze sumCard or separate noticeBar")
	check(Tab.leftPane ~= nil and Tab.leftPane:GetWidth() <= 190,
		"Left item rail width <= 190px (got " .. tostring(Tab.leftPane and Tab.leftPane:GetWidth()) .. ")")
	check(#Tab.leftRows == 20, "LEFT_VISIBLE_ROWS == 20 (got " .. tostring(#Tab.leftRows) .. ")")
	for li = 1, #Tab.leftRows do
		check(Tab.leftRows[li].cancelBtn == nil, "Left rail row " .. li .. " has no cancelBtn")
	end
	check(Tab.rightBox ~= nil, "Tab.rightBox created")
	check(#Tab.auctionsRows == 20, "AUCTIONS_VISIBLE_ROWS == 20 (got " .. tostring(#Tab.auctionsRows) .. ")")
	check(#Tab.marketRows == 14 and #Tab.queueRows == 12 and #Tab.historyRows == 8,
		"Auxiliary pooled row counts (market=14, queue=12, history=8)")
	local footerBar = Tab.footerBar
	check(footerBar ~= nil and footerBar:GetHeight() == 32, "Footer bar exposed on Tab.footerBar (32px height)")
	check(Tab.scanBtn ~= nil and Tab.cancelNextBtn ~= nil and Tab.cancelAuctionBtn ~= nil,
		"Footer buttons exposed (scanBtn, cancelNextBtn, cancelAuctionBtn)")

	Tab.SelectTab()
	check(Tab.IsShown() == true, "SelectTab shows MM Cancel frame")

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Tab.Render()
	check(stripWoWColors(Tab.w.aColName:GetText()) == "Name", "Overview col 1 header is 'Name'")
	check(stripWoWColors(Tab.w.aColQty:GetText()) == "Qty", "Overview col 2 header is 'Qty'")
	check(stripWoWColors(Tab.w.aColPrice:GetText()) == "Price / Net", "Overview col 3 header is 'Price / Net'")
	check(stripWoWColors(Tab.w.aColTime:GetText()) == "Time Left", "Overview col 4 header is 'Time Left'")
	check(stripWoWColors(Tab.w.aColUc:GetText()) == "Status", "Overview col 5 header is 'Status'")
	check(stripWoWColors(Tab.w.aColInfo:GetText()) == "Ahead / Info", "Overview col 6 header is 'Ahead / Info'")
	check(stripWoWColors(Tab.w.aColAct:GetText()) == "Cancel", "Overview col 7 header is 'Cancel'")

	-- Cancel Auction footer button enabled on open cancelable selected row and dispatches CancelAuction(selected)
	Engine.SelectAuction(62, true)
	Tab.Render()
	check(Tab.cancelAuctionBtn:IsEnabled() == true and Tab.cancelAuctionBtn:GetText() == "Cancel Auction",
		"Cancel Auction button enabled for open cancelable selected row 62")
	local cBeforeFooter = #canceledAuctionIDs
	Tab.cancelAuctionBtn:Click("LeftButton")
	check(#canceledAuctionIDs == cBeforeFooter + 1 and canceledAuctionIDs[#canceledAuctionIDs] == 62,
		"Clicking Cancel Auction button cancels selected open row 62")
	Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "Failed to cancel auction 62 for scan test")
	canceledAuctionIDs = {}
	Engine.SelectAuction(61, true)

	Engine.StartScan()
	-- First undercut hit (6001) enables Cancel Next [Space] immediately even while scan is still running!
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", Engine.GetState().activeQuery.itemID)
	Tab.Render()
	check(Tab.cancelNextBtn:IsEnabled() == true, "Cancel Next [Space] enabled immediately on first undercut hit")
	-- Finish scan
	if Engine.GetState().scanning then
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", Engine.GetState().activeQuery.itemID)
	end
	Tab.Render()
	Tab.SyncSpaceBinding()
	check(overrideBindings["SPACE"] ~= nil and overrideBindings["SPACE"].btnName == "MerchantMasterCancelNextBtn",
		"SPACE bound to MerchantMasterCancelNextBtn when tab shown with undercut target")

	-- EditBox keyboard focus suspends SPACE binding cleanly!
	keyboardFocus = Tab.searchBox
	local focusGain = Tab.searchBox:GetScript("OnEditFocusGained")
	if focusGain then focusGain(Tab.searchBox) end
	check(overrideBindings["SPACE"] == nil, "SPACE unbound while Search EditBox has keyboard focus")

	keyboardFocus = nil
	local focusLost = Tab.searchBox:GetScript("OnEditFocusLost")
	if focusLost then focusLost(Tab.searchBox) end
	check(overrideBindings["SPACE"] ~= nil and overrideBindings["SPACE"].btnName == "MerchantMasterCancelNextBtn",
		"SPACE restored when Search EditBox loses focus")

	-- Combat lockdown deferral
	combatActive = true
	Tab.SyncSpaceBinding(true)
	check(Tab.IsSpacePendingSync() == true, "Combat lockdown sets IsSpacePendingSync() == true")
	combatActive = false
	Tab.SyncSpaceBinding()
	check(Tab.IsSpacePendingSync() == false and overrideBindings["SPACE"] ~= nil, "Post-combat SyncSpaceBinding clears pending flag and re-applies SPACE")

	-- Zero runtime frame allocations on repeated Render() across all 4 sub-tabs & both Light/Dark themes
	Tab.SetSubTab("auctions")
	Tab.Render()
	local framesBefore = #createdFrames
	for _, sub in ipairs({ "auctions", "market", "queue", "history", "auctions" }) do
		Tab.SetSubTab(sub)
		Tab.Render()
	end
	if ns.Theme and ns.Theme.SetMode then
		ns.Theme.SetMode("light", true)
		Tab.Render()
		ns.Theme.SetMode("dark", true)
		Tab.Render()
	end
	check(#createdFrames == framesBefore, "Zero runtime frame allocations on Render() across sub-tabs and themes (delta=" .. tostring(#createdFrames - framesBefore) .. ")")

	-- Search text filtering (substring + exact quoted match)
	Engine.SetSearchText("plague")
	check(#Engine.GetState().filteredRows == 1 and Engine.GetState().filteredRows[1].auctionID == 61, "Substring search matches Plaguebloom")
	Engine.SetSearchText('"mountain silversage"')
	check(#Engine.GetState().filteredRows == 1 and Engine.GetState().filteredRows[1].auctionID == 62, "Exact quoted search matches Mountain Silversage")
	Engine.SetSearchText("")

	-- Left corner shows All Auctions + grouped items; clicking item filters without canceling; Auctions Overview handles row clicks & Confirm morph
	mockCancelCost[62] = 500
	Tab.SetSubTab("auctions")
	Tab.Render()
	local leftAll = Tab.leftRows[1]
	local leftGroup1 = Tab.leftRows[2]
	local leftGroup2 = Tab.leftRows[3]
	check(leftAll and leftAll._isAllEntry == true, "Left row 1 is All Auctions entry")
	check(leftGroup1 and leftGroup2 and leftGroup1._groupKey ~= nil and leftGroup2._groupKey ~= nil, "Left rows 2..3 are grouped item entries")

	-- Clicking left group 2 (Mountain Silversage) filters Auctions Overview to auction 62
	local cancelsBefore = #canceledAuctionIDs
	leftGroup2:Click("LeftButton")
	Tab.Render()
	check(#Engine.GetState().filteredRows == 1 and Engine.GetState().filteredRows[1].auctionID == 62 and #canceledAuctionIDs == cancelsBefore,
		"Left-corner group click filters Auctions Overview without canceling")
	leftAll:Click("LeftButton")
	Tab.Render()
	check(#Engine.GetState().filteredRows == 2, "Clicking All Auctions clears item group filter")

	local ovRow1 = Tab.auctionsRows[1]
	local ovRow2 = Tab.auctionsRows[2]
	-- Normal mode Left-Click body selects & inspects without canceling
	ovRow2:Click("LeftButton")
	check(Engine.GetState().selectedAuctionID == 62 and #canceledAuctionIDs == cancelsBefore, "Normal Left-Click on Auctions Overview selects row without canceling")
	-- Clicking ovRow2 cancelBtn morphs to Confirm because GetCancelCost(62) == 500
	ovRow2.cancelBtn:Click("LeftButton")
	Tab.Render()
	check(ovRow2.cancelBtn:GetText() == "Confirm" and #canceledAuctionIDs == cancelsBefore, "GetCancelCost > 0 morphs overview row Cancel btn to Confirm")
	-- Clicking morphed Confirm btn executes CancelAuction(62)
	ovRow2.cancelBtn:Click("LeftButton")
	check(canceledAuctionIDs[#canceledAuctionIDs] == 62, "Clicking morphed Confirm pill dispatches CancelAuction(62)")
	Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "Failed to cancel auction 62 for next check")
	mockCancelCost[62] = 0

	-- 1-Click Row Cancel swaps Left-Click = immediate cancel in Auctions Overview, Right-Click = Market Depth; Left corner stays safe!
	Engine.SetOption("oneClickRowCancel", true)
	Tab.Render()
	leftGroup1:Click("LeftButton")
	check(#canceledAuctionIDs == 1, "Left-corner click NEVER cancels even when 1-Click Row Cancel is enabled")
	leftAll:Click("LeftButton")
	Tab.Render()

	ovRow1 = Tab.auctionsRows[1]
	check(ovRow1 and ovRow1:IsShown(), "Auctions Overview row 1 shown")
	ovRow1:Click("RightButton")
	check(Engine.GetState().selectedAuctionID == ovRow1._auctionID and Tab.activeSubTab == "market",
		"1-Click mode Right-Click inspects in Market Depth")
	Tab.SetSubTab("auctions")
	Tab.Render()
	ovRow1 = Tab.auctionsRows[1]
	local onEnter = ovRow1:GetScript("OnEnter")
	local onLeave = ovRow1:GetScript("OnLeave")
	onEnter(ovRow1)
	check(ovRow1.hoverTex._colorTexture[1] > 0.8 and ovRow1.hoverTex._colorTexture[2] < 0.35, "1-Click mode arms red/amber hover highlight on Auctions Overview row")
	-- Mutating filter/list while hovered freezes row list until OnLeave
	local aidWhileHover = ovRow1._auctionID
	Engine.SetFilter("safe")
	check(ovRow1._auctionID == aidWhileHover, "Hover-pinned scroll freeze keeps Auctions Overview row stable under cursor while hovered")
	onLeave(ovRow1)
	check(Tab.auctionsRows[1]._auctionID == 62, "OnLeave releases hover freeze and flushes deferred Render()")
	Engine.SetFilter("all")

	-- HideTab pauses scan without wiping rows; OnAuctionHouseClosed resets oneClickRowCancel OFF & flushes
	Tab.HideTab()
	check(Tab.IsShown() == false, "HideTab hides MM Cancel tab")
	check(#Engine.GetState().ownedRows == 2, "HideTab preserves ownedRows (no reset on tab switch)")

	local flushBeforeClose = flushCalls
	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
	check(Engine.GetState().options.oneClickRowCancel == false, "1-Click Row Cancel resets OFF on AH close")
	check(flushCalls > flushBeforeClose, "MarketScan.FlushUndercutRefresh called on AH close")
end

---------------------------------------------------------------------------------------------------
-- Test 6B: Wave 4 Review Fix Regressions (#1446 P1 #1-#3 & P2 #1-#7)
---------------------------------------------------------------------------------------------------
resetMocks()
do
	-- P1 #1: BROWSE_FAILURE while isThrottledReady() == true auto-retries via short timer;
	-- UI_ERROR_MESSAGE while waitingThrottleReady == true keeps watchdog armed so scan never deadlocks
	mockItemKeyInfo[9001] = { itemName = "Retry Herb", isCommodity = true }
	mockOwned = {
		{ auctionID = 901, itemKey = { itemID = 9001 }, quantity = 5, buyoutAmount = 5000, status = 0 },
	}
	mockThrottleReady = true
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	local st = Engine.GetState()
	local qBefore = #sentQueries
	Engine.HandleEvent("AUCTION_HOUSE_BROWSE_FAILURE")
	check(st.waitingThrottleReady == true and st.activeQuery and st.activeQuery.watchdogTimer ~= nil,
		"P1#1: BROWSE_FAILURE keeps watchdog armed while waitingThrottleReady")
	check(st.activeQuery.retryTimer ~= nil, "P1#1: BROWSE_FAILURE while throttle ready schedules short retry timer")
	fireDueTimers(simMono + 0.3)
	check(#sentQueries == qBefore + 1 and st.waitingThrottleReady == false,
		"P1#1: Short retry timer automatically re-dispatches query without THROTTLED_SYSTEM_READY")

	-- Watchdog fires even when waitingThrottleReady == true and THROTTLED_SYSTEM_READY never arrives
	mockItemKeyInfo[9002] = { itemName = "Stall Herb", isCommodity = true }
	mockOwned = {
		{ auctionID = 902, itemKey = { itemID = 9002 }, quantity = 5, buyoutAmount = 5000, status = 0 },
	}
	Engine.OnAuctionHouseClosed()
	mockThrottleReady = true
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	mockThrottleReady = false
	Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "Auction house is busy")
	check(st.waitingThrottleReady == true and st.activeQuery and st.activeQuery.watchdogTimer ~= nil,
		"P1#1: UI_ERROR_MESSAGE while throttled keeps watchdog armed")
	fireDueTimers(simMono + 10.5)
	check(st.scanning == false and st.rowsByAuctionID[902].status == "timeout" and ns.AHChannel.GetOwner() == nil,
		"P1#1: Watchdog breaks stuck waitingThrottleReady and releases ah_undercut channel")
	mockThrottleReady = true

	-- P1 #2: No false self-undercut in evaluateItemRungsForRow when own higher listing is absent on page 1
	-- and only our own cheaper sibling appears on page 1
	resetMocks()
	mockClassIDs[9010] = 2
	mockItemKeyInfo[9010] = { itemName = "Self Sibling Blade", isCommodity = false, isEquipment = true }
	local sibKey = { itemID = 9010, itemLevel = 55, itemSuffix = 101, battlePetSpeciesID = 0 }
	local sibBase = { itemID = 9010, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	mockOwned = {
		{ auctionID = 911, itemKey = sibKey, quantity = 1, buyoutAmount = 50000, status = 0 },
		{ auctionID = 912, itemKey = sibKey, quantity = 1, buyoutAmount = 90000, status = 0 },
	}
	mockItemResults[makeKeySig(sibBase)] = {
		-- Only our own cheaper auction 911 appears on page 1; 912 is truncated off page 1
		{ auctionID = 911, itemKey = sibKey, buyoutAmount = 50000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", sibBase)
	check(Engine.GetState().rowsByAuctionID[912].status == "safe",
		"P1#2: Truncated higher sibling listing is NOT falsely marked undercut by own cheaper listing")

	-- P1 #3: Cross-economy alt filter + ignore top-level string keys in mailPresets + Forever 2-word surname isolation
	local origUnitName = _G.UnitName
	local origRegUnique = _G.RegionalUniqueNamesEnabled
	local origDetectEcon = ns.DetectActiveEconomy
	local origGetFullName = ns.GetPlayerFullName
	local origDB = _G.MerchantMasterDB
	local origLedger = _G.MerchantMasterLedgerDB
	_G.RegionalUniqueNamesEnabled = function() return true end
	_G.UnitName = function(u) if u == "player" then return "John", "Main" end end
	ns.GetPlayerFullName = function() return "John Main" end
	ns.DetectActiveEconomy = function() return "EU-Silvermoon" end
	_G.MerchantMasterDB = {
		chars = {
			["EU-Silvermoon-Horde-John Main"] = { name = "John Main", firstName = "John", economy = "EU-Silvermoon" },
			["EU-Silvermoon-Horde-John Banker"] = { name = "John Banker", firstName = "John", economy = "EU-Silvermoon" },
			["EU-Draenor-Horde-CrossAlt"] = { name = "CrossAlt", firstName = "CrossAlt", economy = "EU-Draenor" },
		},
		mailPresets = {
			version = "RivalTopString",
			byEcon = {
				["EU-Silvermoon"] = { ore = "LocalMailAlt" },
				["EU-Draenor"] = { ore = "ForeignMailAlt" },
			},
		},
	}
	_G.MerchantMasterLedgerDB = {
		wealth = {
			["EU-Draenor-Horde-LedgerCrossAlt"] = { copper = 100 },
		},
		inventory = {},
	}
	local altSet = Chrome.BuildOwnAltSet()
	check(Chrome.IsOwnAltOwner("John Banker", altSet) == "John Banker", "P1#3: Same-econ Forever alt matches full name")
	check(Chrome.IsOwnAltOwner("John Rival", altSet) == nil, "P1#3: Forever competitor sharing first name NEVER matches own alt")
	check(Chrome.IsOwnAltOwner("CrossAlt", altSet) == nil, "P1#3: Cross-economy db.chars alt excluded")
	check(Chrome.IsOwnAltOwner("LocalMailAlt", altSet) == "LocalMailAlt", "P1#3: Same-economy mailPresets.byEcon alt included")
	check(Chrome.IsOwnAltOwner("ForeignMailAlt", altSet) == nil, "P1#3: Cross-economy mailPresets.byEcon alt excluded")
	check(Chrome.IsOwnAltOwner("RivalTopString", altSet) == nil, "P1#3: Arbitrary top-level string in mailPresets ignored")
	check(Chrome.IsOwnAltOwner("LedgerCrossAlt", altSet) == nil, "P1#3: Cross-economy ledger.wealth alt excluded")
	_G.UnitName = origUnitName
	_G.RegionalUniqueNamesEnabled = origRegUnique
	ns.DetectActiveEconomy = origDetectEcon
	ns.GetPlayerFullName = origGetFullName
	_G.MerchantMasterDB = origDB
	_G.MerchantMasterLedgerDB = origLedger

	-- P2 #1: ITEM_KEY_ITEM_INFO_RECEIVED handled while idle (ownedLoaded == true, not scanning)
	resetMocks()
	mockOwned = {
		{ auctionID = 921, itemKey = { itemID = 9101 }, quantity = 5, buyoutAmount = 2000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(Engine.GetState().rowsByAuctionID[921].name == "Item #9101", "P2#1: Uncached commodity starts with Item #id fallback")
	check(Engine.GetState().itemInfoRegistered == true and Engine.GetState().scanning == false,
		"P2#1: ITEM_KEY_ITEM_INFO_RECEIVED stays registered while idle with owned rows loaded")
	mockItemKeyInfo[9101] = { itemName = "Uncached Herb", isCommodity = true, quality = 2, iconFileID = 134411 }
	if Engine.eventFrame and Engine.eventFrame:GetScript("OnEvent") then
		Engine.eventFrame:GetScript("OnEvent")(Engine.eventFrame, "ITEM_KEY_ITEM_INFO_RECEIVED", 9101)
	else
		Engine.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 9101)
	end
	check(Engine.GetState().rowsByAuctionID[921].name == "Uncached Herb", "P2#1: Idle ITEM_KEY_ITEM_INFO_RECEIVED updates cached row name")

	-- P2 #2: Truncated tier checks visible owners[] BEFORE FindEstimatedAltLot
	resetMocks()
	mockItemKeyInfo[9201] = { itemName = "Truncated Ore", isCommodity = true }
	_G.MerchantMasterLedgerDB = _G.MerchantMasterLedgerDB or {}
	_G.MerchantMasterLedgerDB.lots = {
		["EU-Silvermoon-Horde-AltLedger"] = {
			[9201] = { { itemID = 9201, unit = 1000, qty = 5, postedAt = simWall - 60 } },
		},
	}
	mockOwned = {
		{ auctionID = 931, itemKey = { itemID = 9201 }, quantity = 5, buyoutAmount = 1500, status = 0 },
	}
	mockCommResults[9201] = {
		-- Truncated list (totalNumberOfOwners=3 > #owners=1), but visible owners[1] is a known external competitor!
		{ unitPrice = 1000, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "KnownCompetitor" }, totalNumberOfOwners = 3 },
		{ unitPrice = 1500, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 9201)
	check(Engine.GetState().rowsByAuctionID[931].status == "undercut",
		"P2#2: Visible external seller on truncated tier overrides estimated alt lot -> external undercut")

	-- P2 #3: ClearAllSpaceBindings(true) preserves pending restore when InCombatLockdown() == false (PLAYER_REGEN_DISABLED)
	combatActive = false
	Tab.SelectTab()
	Tab.SyncSpaceBinding()
	check(overrideBindings["SPACE"] ~= nil, "P2#3: SPACE bound before combat")
	Chrome.ClearAllSpaceBindings(true)
	check(overrideBindings["SPACE"] == nil and Chrome.IsSpacePendingSync() == true,
		"P2#3: ClearAllSpaceBindings(true) clears SPACE while out of lockdown AND marks spacePendingSync=true")
	Chrome.SyncSpaceBinding()
	check(overrideBindings["SPACE"] ~= nil and Chrome.IsSpacePendingSync() == false,
		"P2#3: SyncSpaceBinding() on PLAYER_REGEN_ENABLED restores SPACE cleanly")

	-- P2 #4: First SelectTab() only triggers RefreshOwned() ONCE (no duplicate synchronous QueryOwnedAuctions)
	resetMocks()
	Tab.HideTab()
	local qOwnedBefore = ownedQueryCalls
	Tab.SelectTab()
	check(ownedQueryCalls == qOwnedBefore + 1,
		"P2#4: First SelectTab() calls QueryOwnedAuctions exactly once (got " .. tostring(ownedQueryCalls - qOwnedBefore) .. ")")

	-- P2 #5: Currency revision & skin key changes repaint Auctions Overview & grouped leftRows
	mockItemKeyInfo[9301] = { itemName = "Currency Herb", isCommodity = true }
	mockOwned = {
		{ auctionID = 941, itemKey = { itemID = 9301 }, quantity = 5, buyoutAmount = 12345, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Tab.SetSubTab("auctions")
	Tab.Render()
	local row1 = Tab.auctionsRows[1]
	local priceRepaints = 0
	local origSetPriceText = row1.cPrice.SetText
	row1.cPrice.SetText = function(self, t)
		priceRepaints = priceRepaints + 1
		return origSetPriceText(self, t)
	end
	Tab.Render()
	check(priceRepaints == 0, "P2#5: Identical render skips Auctions Overview repaint")
	if ns.Theme and ns.Theme.SetCurrencyFormat then
		local curFmt = ns.Theme.GetCurrencyFormat and ns.Theme.GetCurrencyFormat() or "icons"
		ns.Theme.SetCurrencyFormat(curFmt == "icons" and "letters" or "icons")
		Tab.Render()
		check(priceRepaints >= 1, "P2#5: Currency format change repaints Auctions Overview via currency revision")
		ns.Theme.SetCurrencyFormat(curFmt)
	end
	row1.cPrice.SetText = origSetPriceText

	-- P2 #6: Hover freeze stays active across adjacent rows while auctionsArea:IsMouseOver() == true
	Engine.SetOption("oneClickRowCancel", true)
	Tab.Render()
	local aa = Tab.auctionsArea
	local origIsMouseOver = aa.IsMouseOver
	aa.IsMouseOver = function() return true end
	row1:GetScript("OnEnter")(row1)
	row1:GetScript("OnLeave")(row1)
	-- Trigger state update while cursor still inside auctionsArea -> should stay deferred
	local origVer = row1._lastRenderVer
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Tab.Render()
	check(row1._lastRenderVer == origVer, "P2#6: Moving between adjacent Auctions rows keeps 1-Click hover freeze active")
	aa.IsMouseOver = function() return false end
	if aa:GetScript("OnLeave") then aa:GetScript("OnLeave")(aa) end
	check(row1._lastRenderVer ~= origVer, "P2#6: Leaving auctionsArea releases 1-Click hover freeze and flushes deferred render")
	aa.IsMouseOver = origIsMouseOver

	-- P2 #7: Bid-only item rows skipped before 50-rung cap, loop stops at cap, equipment Market Overview filters variants, Undercut chip includes own-alt when skipOwnAlts==false
	resetMocks()
	mockClassIDs[9401] = 2
	mockItemKeyInfo[9401] = { itemName = "Cap Sword", isCommodity = false, isEquipment = true }
	local kA = { itemID = 9401, itemLevel = 50, itemSuffix = 1, battlePetSpeciesID = 0 }
	local kB = { itemID = 9401, itemLevel = 60, itemSuffix = 2, battlePetSpeciesID = 0 }
	local kBase = { itemID = 9401, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	mockOwned = {
		{ auctionID = 951, itemKey = kA, quantity = 1, buyoutAmount = 80000, status = 0 },
	}
	local bigList = {}
	-- 5 bid-only rows first (buyoutAmount = nil)
	for i = 1, 5 do
		bigList[#bigList + 1] = { auctionID = 9500 + i, itemKey = kA, bidAmount = 10000, buyoutAmount = nil, quantity = 1, containsOwnerItem = false, owners = { "Bidder" }, totalNumberOfOwners = 1 }
	end
	-- 10 variant B rows + 50 variant A rows (total 60 buyout rows)
	for i = 1, 10 do
		bigList[#bigList + 1] = { auctionID = 9600 + i, itemKey = kB, buyoutAmount = 20000 + i * 100, quantity = 1, containsOwnerItem = false, owners = { "VarB" }, totalNumberOfOwners = 1 }
	end
	for i = 1, 50 do
		bigList[#bigList + 1] = { auctionID = 9700 + i, itemKey = kA, buyoutAmount = 40000 + i * 100, quantity = 1, containsOwnerItem = false, owners = { "VarA" }, totalNumberOfOwners = 1 }
	end
	for i = 1, 10 do
		bigList[#bigList + 1] = { auctionID = 9800 + i, itemKey = kA, buyoutAmount = 90000 + i * 100, quantity = 1, containsOwnerItem = false, owners = { "VarAHigh" }, totalNumberOfOwners = 1 }
	end
	mockItemResults[makeKeySig(kBase)] = bigList
	local getItemInfoCalls = 0
	local origGetItemRes = ah.GetItemSearchResultInfo
	ah.GetItemSearchResultInfo = function(k, idx)
		getItemInfoCalls = getItemInfoCalls + 1
		return origGetItemRes(k, idx)
	end
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", kBase)
	ah.GetItemSearchResultInfo = origGetItemRes
	local cachedRungs = Engine.GetState().marketByQuerySig[Engine.GetState().rowsByAuctionID[951].queryKeySig]
	check(#cachedRungs == 50, "P2#7/AH-040: Retains all 50 matching kA buyout rows <= maxOwnBuyout (bid-only & kB excluded)")
	check(cachedRungs[1].price ~= nil and cachedRungs[1].price > 0, "P2#7: Bid-only rows excluded from cached buyout rungs")
	check(getItemInfoCalls == 66, "P2#7/AH-040: Scanned past 50 non-matching/cheaper rows and stopped on first buyout > maxOwnBuyout (got " .. getItemInfoCalls .. " calls)")
	-- Market Overview shows all 50 matching kA rungs (zero kB pollution)
	Tab.SelectTab()
	Tab.InspectAuction(951)
	local hdrTxt = Tab.mHdrFs and Tab.mHdrFs:GetText() or ""
	check(hdrTxt:find("(50 rungs cached)", 1, true) ~= nil,
		"P2#7/AH-040: Market Overview retains all 50 matching kA rungs without kB truncation (got " .. tostring(hdrTxt) .. ")")

	-- Undercut chip count includes own-alt rows when skipOwnAlts == false
	resetMocks()
	_G.MerchantMasterDB = _G.MerchantMasterDB or {}
	_G.MerchantMasterDB.chars = { ["EU-Silvermoon-Horde-MyBankAlt"] = { name = "MyBankAlt", economy = ns.DetectActiveEconomy and ns.DetectActiveEconomy() or nil } }
	mockItemKeyInfo[9501] = { itemName = "Alt Chip Herb", isCommodity = true }
	mockOwned = {
		{ auctionID = 961, itemKey = { itemID = 9501 }, quantity = 5, buyoutAmount = 5000, status = 0 },
	}
	mockCommResults[9501] = {
		{ unitPrice = 4500, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "MyBankAlt" }, totalNumberOfOwners = 1 },
		{ unitPrice = 5000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 9501)
	Engine.SetOption("skipOwnAlts", false)
	Tab.Render()
	local ucChipTxt = Tab.filterChips and Tab.filterChips[2] and Tab.filterChips[2]:GetText() or ""
	check(ucChipTxt == "Undercut (1)", "P2#7: Undercut chip badge includes own-alt rows when skipOwnAlts == false (got " .. tostring(ucChipTxt) .. ")")
	Engine.SetOption("skipOwnAlts", true)
	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

local r2PerfMs = -1

---------------------------------------------------------------------------------------------------
-- Test 6B: Round 2 P1 Correctness & Performance Regression Contracts
---------------------------------------------------------------------------------------------------
do
	-- R2-P1#2: Out-of-order OWNED_AUCTIONS_UPDATED before AUCTION_CANCELED must NOT double-decrement counts/totals
	resetMocks()
	mockItemKeyInfo[9601] = { itemName = "OutOfOrder Herb A", isCommodity = true }
	mockItemKeyInfo[9602] = { itemName = "OutOfOrder Herb B", isCommodity = true }
	mockOwned = {
		{ auctionID = 96001, itemKey = { itemID = 9601 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 96002, itemKey = { itemID = 9602 }, quantity = 4, buyoutAmount = 8000, status = 0 },
	}
	mockCommResults[9601] = {
		{ unitPrice = 4000, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 5000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[9602] = {
		{ unitPrice = 7000, quantity = 4, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 8000, quantity = 4, containsOwnerItem = true, numOwnerItems = 4, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	while Engine.GetState().activeQuery do
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", Engine.GetState().activeQuery.itemID)
	end
	local st = Engine.GetState()
	check(st.counts.active == 2 and st.counts.undercut == 2 and st.totals.totalOnSale == (25000 + 32000),
		"R2-P1#2 setup: 2 active undercut auctions totaling 57000")
	local okReq = Engine.RequestCancel(96001)
	check(okReq == true and st.pendingCancel[96001] ~= nil, "R2-P1#2 setup: RequestCancel sets pendingCancel[96001]")
	-- Simulate Blizzard dropping 96001 in OWNED_AUCTIONS_UPDATED BEFORE AUCTION_CANCELED(96001) fires
	mockOwned = {
		{ auctionID = 96002, itemKey = { itemID = 9602 }, quantity = 4, buyoutAmount = 8000, status = 0 },
	}
	local prevCanceledCnt = st.totals.canceledCountSession or 0
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.counts.active == 1 and st.counts.total == 1 and st.totals.totalOnSale == 32000,
		"R2-P1#2 mid: OWNED_AUCTIONS_UPDATED leaves 1 active auction (32000)")
	check(st.pendingCancel[96001] == nil and st.totals.canceledCountSession == prevCanceledCnt + 1,
		"R2-P1#2 mid: OWNED_AUCTIONS_UPDATED reconciles missing pendingCancel 96001 once")
	Engine.HandleEvent("AUCTION_CANCELED", 96001)
	check(st.counts.active == 1 and st.counts.total == 1 and st.counts.undercut == 1
		and st.totals.totalOnSale == 32000 and st.totals.goldAtRisk == 32000
		and st.totals.undercutGoldAtRisk == 32000,
		"R2-P1#2: Out-of-order AUCTION_CANCELED does NOT double-decrement counts/totals (active="
		.. tostring(st.counts.active) .. ", onSale=" .. tostring(st.totals.totalOnSale) .. ")")
	check(st.totals.canceledCountSession == prevCanceledCnt + 1,
		"R2-P1#2: Session canceledCount still increments once")

	-- R2-P1#3: Skin switch (standard dark <-> baron dark, both isLight=false) invalidates CancelTab caches
	if ns.Theme and ns.Theme.SetMode and ns.Theme.SetSkin then
		local origTrendFn3 = ns.MarketScan and ns.MarketScan.GetItemTrend7d
		local curDay3 = math.floor(((type(_G.time) == "function" and _G.time()) or 1700000000) / 86400)
		if ns.MarketScan then
			ns.MarketScan.GetItemTrend7d = function(iid)
				if iid == 9602 then
					return {
						source = "7d",
						trendPct = 5.0,
						points = {
							{ d = curDay3 - 1, price = 7800, qty = 12 },
							{ d = curDay3, price = 8000, qty = 14 },
						},
					}
				end
				return origTrendFn3 and origTrendFn3(iid) or nil
			end
		end
		ns.Theme.SetMode("dark", true)
		ns.Theme.SetSkin("standard", true)
		Tab.SelectTab()
		Tab.InspectAuction(96002)
		local row1 = Tab.leftRows[1]
		local mktRow1 = Tab.marketRows[1]
		local beforeLeftVer = row1._lastRenderVer
		local beforeMktVer = mktRow1._lastRenderVer
		Tab.SetSubTab("history")
		local histRepaints = 0
		local hRow1 = Tab.historyRows[1]
		local origHistSetText = hRow1.c1.SetText
		hRow1.c1.SetText = function(self, t)
			histRepaints = histRepaints + 1
			return origHistSetText(self, t)
		end
		Tab.Render()
		check(histRepaints == 0, "R2-P1#3: Identical history render skips repaint")
		ns.Theme.SetSkin("baron", true)
		Tab.Render()
		check(histRepaints >= 1, "R2-P1#3: Skin switch (standard->baron dark) invalidates renderHistoryView")
		check(row1._lastRenderVer ~= beforeLeftVer, "R2-P1#3: Skin switch (standard->baron dark) invalidates leftRows")
		Tab.SetSubTab("market")
		check(mktRow1._lastRenderVer ~= beforeMktVer, "R2-P1#3: Skin switch (standard->baron dark) invalidates marketOverview")
		hRow1.c1.SetText = origHistSetText
		ns.Theme.SetSkin("standard", true)
		if ns.MarketScan then ns.MarketScan.GetItemTrend7d = origTrendFn3 end
	end

	-- R2-P1#4: UI.lastHistViewSig cleared on OnAuctionHouseClosed so reopening AH repopulates history rows
	if ns.MarketScan then
		local origTrendFn = ns.MarketScan.GetItemTrend7d
		local curDay = math.floor(((type(_G.time) == "function" and _G.time()) or 1700000000) / 86400)
		ns.MarketScan.GetItemTrend7d = function(iid)
			if iid == 9602 then
				return {
					source = "7d",
					trendPct = 5.0,
					points = {
						{ d = curDay - 2, price = 7500, qty = 10 },
						{ d = curDay - 1, price = 7800, qty = 12 },
						{ d = curDay, price = 8000, qty = 14 },
					},
				}
			end
			return origTrendFn and origTrendFn(iid) or nil
		end
		Tab.SetSubTab("history")
		Tab.Render()
		check(Tab.historyRows[1]:IsShown() == true, "R2-P1#4 setup: History row 1 shown before AH close")
		Tab.OnAuctionHouseClosed()
		Engine.OnAuctionHouseClosed()
		-- Reopen AH with same itemID 9602 and identical price epoch
		Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
		Tab.SelectTab()
		Tab.SetSubTab("history")
		Tab.Render()
		check(Tab.historyRows[1]:IsShown() == true, "R2-P1#4: Reopening AH repopulates history rows (lastHistViewSig cleared on close)")
		ns.MarketScan.GetItemTrend7d = origTrendFn
	end

	-- R2-Perf Contracts: 0 runtime frame/region allocs, invActive == 0 during scan, 100-item scan+filter <= 25ms
	resetMocks()
	mockOwned = {}
	for i = 1, 100 do
		local iid = 98000 + i
		mockItemKeyInfo[iid] = { itemName = "Perf Herb " .. tostring(i), isCommodity = true }
		mockOwned[i] = { auctionID = 980000 + i, itemKey = { itemID = iid }, quantity = 10, buyoutAmount = 10000 + i * 10, status = 0 }
		mockCommResults[iid] = {
			{ unitPrice = (i % 2 == 0) and (9500 + i * 10) or (10000 + i * 10), quantity = 10, containsOwnerItem = (i % 2 ~= 0), numOwnerItems = (i % 2 ~= 0) and 10 or 0, owners = { (i % 2 == 0) and "Comp" or "player" }, totalNumberOfOwners = 1 },
			{ unitPrice = 10000 + i * 10, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
		}
	end
	Tab.SelectTab()
	Tab.SetSubTab("market")
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Tab.Render()

	local runtimeFrames = 0
	local origCreateFrame = _G.CreateFrame
	_G.CreateFrame = function(...)
		runtimeFrames = runtimeFrames + 1
		return origCreateFrame(...)
	end
	local invActive = 0
	local origInvItems = ns.InvalidateItemPrices
	local origInvCache = ns.InvalidatePriceCache
	ns.InvalidateItemPrices = function(...)
		if Engine.GetState().scanning then invActive = invActive + 1 end
		if origInvItems then return origInvItems(...) end
	end
	ns.InvalidatePriceCache = function(...)
		if Engine.GetState().scanning then invActive = invActive + 1 end
		if origInvCache then return origInvCache(...) end
	end

	local t0 = os.clock()
	Engine.StartScan()
	for i = 1, 100 do
		local q = Engine.GetState().activeQuery
		if not q then break end
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", q.itemID)
		if (i % 10) == 0 then Tab.Render() end
	end
	Engine.SetFilter("undercut")
	Tab.Render()
	Engine.SetSearchText("Perf Herb 5")
	Tab.Render()
	Engine.SetSearchText("")
	Engine.SetFilter("all")
	Tab.Render()
	if Tab.leftArea and Tab.leftArea:GetScript("OnMouseWheel") then
		local wh = Tab.leftArea:GetScript("OnMouseWheel")
		for _ = 1, 10 do wh(Tab.leftArea, -1) end
		for _ = 1, 10 do wh(Tab.leftArea, 1) end
	end
	Tab.InspectAuction(980002)
	local elapsedMs = (os.clock() - t0) * 1000
	r2PerfMs = elapsedMs

	_G.CreateFrame = origCreateFrame
	ns.InvalidateItemPrices = origInvItems
	ns.InvalidatePriceCache = origInvCache

	check(runtimeFrames == 0, "R2-Perf: Zero runtime frame allocations during 100-item scan/filter/scroll/overview (got " .. runtimeFrames .. ")")
	check(invActive == 0, "R2-Perf: Zero price-cache invalidations during active 100-item scan (got " .. invActive .. ")")
	check(elapsedMs <= 25.0, string.format("R2-Perf: 100-item scan+filter+scroll+overview budget <= 25ms (got %.2f ms)", elapsedMs))

	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6C: Merged Blizzard Auctions + Auctionator Overview, Sold Buyers, Canceled, Auto-Refresh
---------------------------------------------------------------------------------------------------
do
	resetMocks()
	simMono = 6000.0

	mockClassIDs[9901] = 7
	mockItemKeyInfo[9901] = { itemName = "Goblin Jumper Cables XL", isCommodity = false, isEquipment = false, quality = 2 }
	mockItemKeyInfo[9902] = { itemName = "Mana Potion", isCommodity = true, quality = 1 }
	mockItemKeyInfo[9903] = { itemName = "Arcane Crystal", isCommodity = true, quality = 2 }

	-- Ledger fallback sale for sold commodity 9903 without bidder field
	_G.MerchantMasterLedgerDB.days = {
		[os.date("%Y-%m-%d", simWall)] = {
			r = {
				{ type = "AH_SELL", itemID = 9903, qty = 2, unit = 35000, extra = { buyer = "LedgerBuyer", auctionID = 99004 } },
			},
		},
	}

	local bidderReqCalls = 0
	ah.RequestOwnedAuctionBidderInfo = function(aid)
		bidderReqCalls = bidderReqCalls + 1
		if aid == 99002 then return "GoblinBuyer" end
		return nil
	end

	mockOwned = {
		{ auctionID = 99001, itemKey = { itemID = 9901 }, quantity = 1, buyoutAmount = 105000, status = 0, timeLeftSeconds = 28800 }, -- open item
		{ auctionID = 99002, itemKey = { itemID = 9901 }, quantity = 1, buyoutAmount = 100000, status = 1, timeLeftSeconds = 3600 },  -- sold item via RequestOwnedAuctionBidderInfo
		{ auctionID = 99003, itemKey = { itemID = 9902 }, quantity = 5, buyoutAmount = 2000,   status = 1, timeLeftSeconds = 1800 },  -- sold commodity, buyer via async event
		{ auctionID = 99004, itemKey = { itemID = 9903 }, quantity = 2, buyoutAmount = 35000,  status = 1, timeLeftSeconds = 900 },   -- sold via ledger fallback
		{ auctionID = 99005, itemKey = { itemID = 9902 }, quantity = 3, buyoutAmount = 2200,   status = 1, timeLeftSeconds = 1200 },  -- sold commodity without buyer ("Pending mail")
	}
	mockItemResults[makeKeySig({ itemID = 9901, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })] = {
		{ auctionID = 88801, itemKey = { itemID = 9901 }, buyoutAmount = 99000, quantity = 1, containsOwnerItem = false, owners = { "UnderGuy" }, totalNumberOfOwners = 1 },
		{ auctionID = 99001, itemKey = { itemID = 9901 }, buyoutAmount = 105000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[9902] = {
		{ unitPrice = 2000, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "PotGuy" }, totalNumberOfOwners = 1 },
	}

	-- Tab default sub-tab is "auctions" and SelectTab triggers initial RefreshOwned(true)
	local qBeforeOpen = ownedQueryCalls
	Tab.SelectTab()
	check(Tab.activeSubTab == "auctions", "6C: Default MM Cancel sub-tab is 'auctions'")
	check(ownedQueryCalls == qBeforeOpen + 1, "6C: SelectTab triggers auto-refresh when unloaded")

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	local st = Engine.GetState()
	check(st.counts.active == 1 and st.counts.sold == 4 and st.counts.cancelable == 1,
		"6C: 1 active (cancelable), 4 sold counted cleanly")
	check(st.totals.totalOnSale == 105000 and st.totals.totalCancelable == 105000 and st.totals.totalPending == (100000 + 2000 + 35000 + 2200),
		"6C: Total On Sale (105000), Total Cancelable (105000), Total Incoming (139200 = sum of sold buyoutAmount) computed accurately")
	check(st.rowsByAuctionID[99002].hasBid == false and st.rowsByAuctionID[99002].buyer == "GoblinBuyer",
		"6C: Sold row 99002 resolves buyer='GoblinBuyer' without marking hasBid=true")
	check(st.rowsByAuctionID[99004].buyer == "LedgerBuyer",
		"6C: Sold row 99004 falls back to recent Ledger buyer")
	check(bidderReqCalls > 0 and st.bidderInfoRegistered == true,
		"6C: RequestOwnedAuctionBidderInfo queried and OWNED_AUCTION_BIDDER_INFO_RECEIVED registered")

	-- Async OWNED_AUCTION_BIDDER_INFO_RECEIVED updates buyer name on 99003
	Engine.HandleEvent("OWNED_AUCTION_BIDDER_INFO_RECEIVED", 99003, "PotionBuyer")
	check(st.rowsByAuctionID[99003].buyer == "PotionBuyer", "6C: Async OWNED_AUCTION_BIDDER_INFO_RECEIVED populates buyer name")

	-- Search filters by buyer name too
	Engine.SetSearchText("potionbuyer")
	check(#st.filteredRows == 1 and st.filteredRows[1].auctionID == 99003, "6C: Search matches sold auction by buyer name")
	Engine.SetSearchText("")

	-- Scan undercut on open item 99001, then verify preserved verdicts survive auto-refresh on reopen!
	Engine.StartScan()
	Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9901, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
	check(st.rowsByAuctionID[99001].status == "undercut" and st.rowsByAuctionID[99001].itemsAhead == 1,
		"6C: Live scan evaluates open 99001 as undercut with 1 ahead")

	-- Reopening MM Cancel after AUCTION_HOUSE_AUCTION_CREATED auto-refreshes while keeping preserved scan verdicts
	Tab.HideTab()
	Engine.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 99999)
	local qBeforeReopen = ownedQueryCalls
	Tab.SelectTab()
	check(ownedQueryCalls == qBeforeReopen + 1, "6C: Reopening tab after auction post auto-refreshes owned auctions")
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[99001].status == "undercut" and st.marketByQuerySig[st.rowsByAuctionID[99001].queryKeySig] ~= nil,
		"6C: Soft auto-refresh preserves scan verdicts & cached Market Depth")

	-- Left corner merges open + sold into Goblin Jumper Cables XL group
	Tab.Render()
	local gFound = false
	for _, g in ipairs(st.itemGroups) do
		if g.itemID == 9901 and g.openCount == 1 and g.soldCount == 1 then
			gFound = true
		end
	end
	check(gFound == true, "6C: Left-corner item group merges 1 open + 1 sold Goblin Jumper Cables XL")

	-- Sold row in Auctions Overview shows Sold prefix, buyer name, and hides Cancel button; unpopulated sold shows Pending mail
	Engine.SetFilter("sold")
	Tab.Render()
	check(#st.filteredRows == 4, "6C: Sold filter shows all 4 sold auctions")
	local anyPendingMail = false
	local anyBuyerShown = false
	for i = 1, 4 do
		local ar = Tab.auctionsRows[i]
		check(ar:IsShown() and not ar.cancelBtn:IsShown(), "6C: Sold overview row hides Cancel button (row " .. i .. ")")
		local infoTxt = ar.cInfo:GetText() or ""
		if infoTxt:find("GoblinBuyer", 1, true) then anyBuyerShown = true end
		if infoTxt:find("Pending mail", 1, true) then anyPendingMail = true end
	end
	check(anyBuyerShown and anyPendingMail, "6C: Sold overview rows display resolved buyer name & 'Pending mail' fallback")

	-- Cancel Auction footer button MUST be disabled when a Sold row is selected
	Engine.SelectAuction(99002, true)
	Tab.Render()
	check(Tab.cancelAuctionBtn:IsEnabled() == false, "6C: Cancel Auction footer button disabled on Sold selected row")
	local cBeforeSoldClick = #canceledAuctionIDs
	Tab.cancelAuctionBtn:Click("LeftButton")
	check(#canceledAuctionIDs == cBeforeSoldClick, "6C: Clicking Cancel Auction on Sold row does NOT dispatch CancelAuction")

	-- Cancel open auction 99001 via Market Depth header Cancel button -> enters session canceledRows
	Engine.SetFilter("all")
	Tab.InspectAuction(99001)
	check(Tab.cancelAuctionBtn:IsEnabled() == true, "6C: Cancel Auction footer button enabled on open selected row 99001")
	check(Tab.mCancelBtn:IsShown() == true, "6C: Market Depth header Cancel button shown for open auction 99001")
	Tab.mCancelBtn:Click("LeftButton")
	check(canceledAuctionIDs[#canceledAuctionIDs] == 99001, "6C: Market Depth Cancel button calls CancelAuction(99001)")
	check(st.counts.cancelable == 0 and st.totals.totalCancelable == 0, "6C: Pending cancel decrements cancelable total immediately")
	Engine.HandleEvent("AUCTION_CANCELED", 99001)
	check(#st.canceledRows == 1 and st.canceledRows[1].auctionID == 99001 and st.counts.canceled == 1,
		"6C: AUCTION_CANCELED records 99001 in session canceledRows")
	Engine.SetFilter("canceled")
	Engine.SelectAuction(99001, true)
	Tab.SetSubTab("auctions")
	Tab.Render()
	check(#st.filteredRows == 1 and st.filteredRows[1].auctionID == 99001 and not Tab.auctionsRows[1].cancelBtn:IsShown(),
		"6C: Canceled filter shows 99001 in Auctions Overview with Cancel button hidden")
	check(Tab.cancelAuctionBtn:IsEnabled() == false, "6C: Cancel Auction footer button disabled on Canceled selected row")

	ah.RequestOwnedAuctionBidderInfo = nil
	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6C-2: Pristine Hide Sold x50 Payout Semantics + Overview Net Display + Ledger bySig Match
---------------------------------------------------------------------------------------------------
do
	resetMocks()
	simMono = 6200.0
	local function stripColors(s)
		return tostring(s or "")
			:gsub("|c%x%x%x%x%x%x%x%x", "")
			:gsub("|r", "")
			:gsub("|T[^|]*GoldIcon[^|]*|t", "g")
			:gsub("|T[^|]*SilverIcon[^|]*|t", "s")
			:gsub("|T[^|]*CopperIcon[^|]*|t", "c")
	end

	mockItemKeyInfo[9910] = { itemName = "Pristine Hide", isCommodity = true, quality = 1, iconFileID = 134366 }
	-- Ledger AH_SELL with NO auctionID and NO total: forces multi-unit bySig lookup ("9910:50:344")
	_G.MerchantMasterLedgerDB.days = {
		[os.date("%Y-%m-%d", simWall)] = {
			r = {
				{ type = "AH_SELL", itemID = 9910, qty = 50, unit = 344, time = simWall - 120, extra = { buyer = "HideBuyer" } },
			},
		},
	}
	mockOwned = {
		{ auctionID = 99101, itemKey = { itemID = 9910 }, quantity = 50, buyoutAmount = 17200, status = 1, timeLeftSeconds = 1800 },
	}

	Tab.SelectTab()
	Tab.SetSubTab("auctions")
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Tab.Render()

	local st = Engine.GetState()
	local row = st.rowsByAuctionID[99101]
	check(row ~= nil and row.isSold == true, "6C-2: Pristine Hide Sold x50 row ingested")
	check(row.totalValue == 17200, "6C-2: Pristine Hide Sold x50 row.totalValue == 17200 (got " .. tostring(row.totalValue) .. ")")
	check(row.unitPrice == 344, "6C-2: Pristine Hide Sold x50 row.unitPrice == 344 (got " .. tostring(row.unitPrice) .. ")")
	check(st.totals.totalPending == 17200, "6C-2: totals.totalPending == 17200 (NEVER 860000; got " .. tostring(st.totals.totalPending) .. ")")
	local grp = st.itemGroupByID[9910]
	check(grp ~= nil and grp.totalPending == 17200, "6C-2: group.totalPending == 17200 (got " .. tostring(grp and grp.totalPending) .. ")")
	check(row.buyer == "HideBuyer" and row.buyerSource == "ledger",
		"6C-2: Ledger bySig matches multi-unit sold stack via ev.unit == 344 (got " .. tostring(row.buyer) .. ")")

	local ar = Tab.auctionsRows[1]
	local pricePlain = stripColors(ar and ar.cPrice and ar.cPrice:GetText() or "")
	local infoPlain = stripColors(ar and ar.cInfo and ar.cInfo:GetText() or "")
	local sumPlain = stripColors(Tab.summaryFs and Tab.summaryFs:GetText() or "")
	check(pricePlain:find("Net ", 1, true) ~= nil and pricePlain:find("1g 72s", 1, true) ~= nil and pricePlain:find("86g", 1, true) == nil,
		"6C-2: Overview row shows 'Net ' + '1g 72s' and NEVER '86g' (got '" .. pricePlain .. "')")
	check(sumPlain:find("1g 72s", 1, true) ~= nil and sumPlain:find("86g", 1, true) == nil,
		"6C-2: Top summary shows '1g 72s' pending and NEVER '86g' (got '" .. sumPlain .. "')")
	check(infoPlain:find("HideBuyer", 1, true) ~= nil,
		"6C-2: Overview row displays Ledger bySig buyer 'HideBuyer' (got '" .. infoPlain .. "')")
	check(Tab.cancelAuctionBtn:IsEnabled() == false, "6C-2: Cancel Auction button disabled on Sold Pristine Hide row")

	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6D: Dual-Review P1 & P2 Regression Contracts
---------------------------------------------------------------------------------------------------
do
	resetMocks()
	local st = Engine.GetState()

	-- P1-1: auctionsArea has mouse enabled so leaving via empty space releases 1-Click hover freeze
	Tab.SelectTab()
	Tab.SetSubTab("auctions")
	Tab.Render()
	check(Tab.auctionsArea:IsMouseEnabled() == true, "6D-P1-1: auctionsArea:IsMouseEnabled() == true")

	-- P1-2 & P2-5: leftRows + aHdrFs update on live scan and ITEM_KEY_ITEM_INFO_RECEIVED, and itemGroups re-sorts mid-scan
	mockItemKeyInfo[7001] = { itemName = "Item Alpha", isCommodity = true, quality = 1, iconFileID = 134401 }
	-- Keep 7002 uncached initially (no entry in mockItemKeyInfo)
	mockOwned = {
		{ auctionID = 71001, itemKey = { itemID = 7001 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 71002, itemKey = { itemID = 7002 }, quantity = 5, buyoutAmount = 8000, status = 0 },
	}
	mockCommResults[7001] = {
		{ unitPrice = 5000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[7002] = {
		{ unitPrice = 7000, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 8000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	-- P2-1: RefreshOwned -> OWNED_AUCTIONS_UPDATED clears stale Refreshing notice
	Engine.RefreshOwned(true)
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(tostring(st.notice or ""):find("Loaded 2 open", 1, true) ~= nil,
		"6D-P2-1: OWNED_AUCTIONS_UPDATED replaces 'Refreshing...' notice (got " .. tostring(st.notice) .. ")")
	Tab.Render()

	-- Select item 7002 before ITEM_KEY_ITEM_INFO_RECEIVED resolves its name
	Engine.SelectItemGroup("7002", true)
	Tab.Render()
	local hdrBefore = Tab.aHdrFs:GetText() or ""
	check(hdrBefore:find("Item #7002", 1, true) ~= nil, "6D-P2-5: aHdrFs initially shows Item #7002")

	local leftRow7002 = nil
	for ri = 1, #Tab.leftRows do
		local rw = Tab.leftRows[ri]
		if rw:IsShown() and rw._groupKey == "7002" then leftRow7002 = rw; break end
	end
	check(leftRow7002 ~= nil and (leftRow7002.nameFs:GetText() or ""):find("Item #7002", 1, true) ~= nil,
		"6D-P1-2: Left group row starts as Item #7002")

	mockItemKeyInfo[7002] = { itemName = "Resolved Cobalt Ore", isCommodity = true, quality = 2, iconFileID = 134402 }
	Engine.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 7002)
	Tab.Render()
	check((leftRow7002.nameFs:GetText() or ""):find("Resolved Cobalt Ore", 1, true) ~= nil,
		"6D-P1-2: Left row name updates immediately after ITEM_KEY_ITEM_INFO_RECEIVED")
	check((Tab.aHdrFs:GetText() or ""):find("Resolved Cobalt Ore", 1, true) ~= nil,
		"6D-P2-5: aHdrFs updates group label after ITEM_KEY_ITEM_INFO_RECEIVED")

	-- Scan 7001 -> safe, then 7002 -> undercut (should bubble 7002 above 7001 mid-scan!)
	Engine.SelectItemGroup(nil, true)
	Engine.SelectAuction(71001, true)
	Engine.StartScan()
	check(st.activeQuery and st.activeQuery.itemID == 7001, "6D-P1-2 setup: activeQuery starts on selected 7001")
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 7001)
	Tab.Render()
	local row7001Tag = ""
	for ri = 1, #Tab.leftRows do
		if Tab.leftRows[ri]._groupKey == "7001" then row7001Tag = Tab.leftRows[ri].statusFs:GetText() or ""; break end
	end
	check(row7001Tag:find("Safe", 1, true) ~= nil, "6D-P1-2: Left row status updates to Safe immediately after scan (got " .. tostring(row7001Tag) .. ")")
	-- Now scan 7002 (undercut) -> mid-scan group sort puts 7002 first
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 7002)
	check(st.itemGroups[1] and st.itemGroups[1].itemID == 7002,
		"6D-P1-2: Undercut item 7002 bubbles to rank 1 ahead of safe 7001")

	-- P1-3: hoverFreezeActive allows Confirm morph + pending/canceled updates while keeping sibling rows frozen
	Engine.SetOption("oneClickRowCancel", true)
	Tab.SetSubTab("auctions")
	Engine.SetFilter("all")
	mockOwned = {
		{ auctionID = 71001, itemKey = { itemID = 7001 }, quantity = 5, buyoutAmount = 5000, status = 0, bidder = "HighBidder" },
		{ auctionID = 71002, itemKey = { itemID = 7002 }, quantity = 5, buyoutAmount = 8000, status = 0 },
	}
	mockCancelCost[71001] = 250
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Tab.Render()
	-- Find which row holds 71001 (bidded) and which holds 71002 (free undercut)
	local biddedRow, freeRow
	for ri = 1, 2 do
		local ar = Tab.auctionsRows[ri]
		if ar._auctionID == 71001 then biddedRow = ar
		elseif ar._auctionID == 71002 then freeRow = ar end
	end
	check(biddedRow ~= nil and freeRow ~= nil, "6D-P1-3 setup: found bidded and free overview rows")
	local origIsMouseOver = Tab.auctionsArea.IsMouseOver
	Tab.auctionsArea.IsMouseOver = function() return true end
	freeRow:GetScript("OnEnter")(freeRow)
	local siblingVerBefore = freeRow._lastRenderVer
	-- Click bidded row under 1-Click -> Confirm morph updates in place while hovered!
	biddedRow:GetScript("OnClick")(biddedRow, "LeftButton")
	Tab.Render()
	check((biddedRow.cancelBtn:GetText() or "") == "Confirm",
		"6D-P1-3: Bidded row morphs to Confirm even while hoverFreezeActive == true (got " .. tostring(biddedRow.cancelBtn:GetText()) .. ")")
	check(freeRow._lastRenderVer == siblingVerBefore,
		"6D-P1-3: Sibling frozen row does NOT repaint unnecessarily during Confirm morph")
	-- Click free row -> RequestCancel + AUCTION_CANCELED updates row in-place to Canceled without unfreezing
	freeRow:GetScript("OnClick")(freeRow, "LeftButton")
	Engine.HandleEvent("AUCTION_CANCELED", 71002)
	Tab.Render()
	check(freeRow._rowData and freeRow._rowData.isCanceled == true and not freeRow.cancelBtn:IsShown(),
		"6D-P1-3: Canceled row updates in-place & hides Cancel btn while hoverFreezeActive == true")
	-- SetSubTab clears hover freeze
	Tab.SetSubTab("market")
	Tab.SetSubTab("auctions")
	Tab.auctionsArea.IsMouseOver = origIsMouseOver

	-- P1-4: Light mode simple-table topStrip, column headers, rail & footer never emit uncolored white-on-light text
	if ns.Theme and ns.Theme.SetMode and ns.Theme.SetSkin then
		local prevMode = ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
		local prevSkin = ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
		ns.Theme.SetSkin("standard")
		ns.Theme.SetMode("light")
		Tab.Render()
		check(Tab.w.sumCard == nil, "6D-P1-4: No bloated bronze sumCard in simple-table layout")
		local sumTxt = Tab.summaryFs:GetText() or ""
		local leftHdrTxt = Tab.w.leftHdrFs:GetText() or ""
		local skipLblTxt = Tab.w.skipAltsCheck.labelFs:GetText() or ""
		local oneClickLblTxt = Tab.w.oneClickCheck.labelFs:GetText() or ""
		local hintTxt = Tab.w.footerHintFs:GetText() or ""
		check(sumTxt:match("^|cff") ~= nil and sumTxt:sub(-2) == "|r",
			"6D-P1-4: Light mode summaryFs is explicitly color-wrapped (got " .. tostring(sumTxt) .. ")")
		check(leftHdrTxt:match("^|cff") ~= nil and leftHdrTxt:sub(-2) == "|r",
			"6D-P1-4: Light mode leftHdrFs keeps dark ink wrapping (got " .. tostring(leftHdrTxt) .. ")")
		check(skipLblTxt:match("^|cff") ~= nil and skipLblTxt:sub(-2) == "|r",
			"6D-P1-4: Light mode skipAltsCheck label keeps dark ink wrapping")
		check(oneClickLblTxt:match("^|cff") ~= nil and oneClickLblTxt:sub(-2) == "|r",
			"6D-P1-4: Light mode oneClickCheck label keeps dark ink wrapping")
		check(hintTxt:match("^|cff") ~= nil and hintTxt:sub(-2) == "|r",
			"6D-P1-4: Light mode footerHintFs keeps dark ink wrapping")
		for _, colFs in ipairs({ Tab.w.aColName, Tab.w.aColQty, Tab.w.aColPrice, Tab.w.aColTime, Tab.w.aColUc, Tab.w.aColInfo, Tab.w.aColAct }) do
			local ct = colFs:GetText() or ""
			check(ct:match("^|cff") ~= nil and ct:sub(-2) == "|r",
				"6D-P1-4: Light mode overview column header explicitly color-wrapped (got " .. tostring(ct) .. ")")
		end
		local sr, sg, sb = Tab.w.searchBox:GetTextColor()
		check(sr < 0.2 and sg < 0.2 and sb < 0.2,
			string.format("6D-P1-4: Light mode searchBox uses dark ink text color (got %.2f,%.2f,%.2f)", sr, sg, sb))
		ns.Theme.SetMode(prevMode)
		ns.Theme.SetSkin(prevSkin)
		Tab.Render()
		if prevMode == "dark" then
			local dr = Tab.w.searchBox:GetTextColor()
			check(dr > 0.8, "6D-P1-4: Dark mode restores light ink on searchBox")
		end
	end

	-- P1-4B: Responsive compact 784x486 geometry check (no overlapping headers or row cells)
	do
		local prevAhW, prevAhH = ahf:GetWidth(), ahf:GetHeight()
		local prevTfW, prevTfH = Tab.frame:GetWidth(), Tab.frame:GetHeight()
		ahf:SetSize(784, 486)
		Tab.frame:SetSize(784, 486)
		local szFn = Tab.frame:GetScript("OnSizeChanged")
		if szFn then szFn(Tab.frame, 784, 486) end
		Tab.SetSubTab("auctions")
		Tab.Render()

		check(Tab.topStrip:GetHeight() <= 66, "6D-Compact: topStrip height <= 66px at 784x486")
		check(Tab.leftPane:GetWidth() == 160 and Tab.leftPane:GetWidth() <= 190,
			"6D-Compact: leftPane compacts to 160px at 784x486 (got " .. tostring(Tab.leftPane:GetWidth()) .. ")")

		local availW = 784 - 10 - Tab.leftPane:GetWidth() - 8 - 10 - 2
		local function rightColSpan(w)
			local anchor, _, relAnchor, xOff = w:GetPoint(1)
			check(anchor == "RIGHT" and relAnchor == "RIGHT", "6D-Compact: expected RIGHT anchor")
			local rightX = availW + (xOff or 0)
			local leftX = rightX - (w:GetWidth() or 0)
			return leftX, rightX
		end
		local function nameSpan(w, leftStart)
			local _, _, _, rOff = w:GetPoint(2)
			return leftStart, availW + (rOff or 0)
		end

		local _, _, _, hdrNameL = Tab.w.aColName:GetPoint(1)
		local hSpans = {
			{ "Name", nameSpan(Tab.w.aColName, hdrNameL or 6) },
			{ "Qty", rightColSpan(Tab.w.aColQty) },
			{ "Price / Net", rightColSpan(Tab.w.aColPrice) },
			{ "Time Left", rightColSpan(Tab.w.aColTime) },
			{ "Status", rightColSpan(Tab.w.aColUc) },
			{ "Ahead / Info", rightColSpan(Tab.w.aColInfo) },
			{ "Cancel", rightColSpan(Tab.w.aColAct) },
		}
		for hi = 1, #hSpans do
			local lbl, lx, rx = hSpans[hi][1], hSpans[hi][2], hSpans[hi][3]
			check(lx >= 0 and rx > lx and rx <= availW,
				string.format("6D-Compact: header '%s' inside [0,%d] with positive width ([%d,%d])", lbl, availW, lx, rx))
			if hi > 1 then
				local prevRx = hSpans[hi - 1][3]
				check(prevRx <= lx,
					string.format("6D-Compact: header '%s' [%d,%d] does not overlap '%s' right=%d", lbl, lx, rx, hSpans[hi - 1][1], prevRx))
			end
		end
		check((hSpans[1][3] - hSpans[1][2]) >= 100,
			"6D-Compact: Name header keeps >= 100px width at 784x486 (got " .. tostring(hSpans[1][3] - hSpans[1][2]) .. ")")

		local ar1 = Tab.auctionsRows[1]
		local cSpans = {
			{ "cName", nameSpan(ar1.cName, 7 + 16 + 6) },
			{ "cQty", rightColSpan(ar1.cQty) },
			{ "cPrice", rightColSpan(ar1.cPrice) },
			{ "cTime", rightColSpan(ar1.cTime) },
			{ "cUc", rightColSpan(ar1.cUc) },
			{ "cInfo", rightColSpan(ar1.cInfo) },
			{ "cancelBtn", rightColSpan(ar1.cancelBtn) },
		}
		for ci = 1, #cSpans do
			local lbl, lx, rx = cSpans[ci][1], cSpans[ci][2], cSpans[ci][3]
			check(lx >= 0 and rx > lx and rx <= availW,
				string.format("6D-Compact: cell '%s' inside [0,%d] with positive width ([%d,%d])", lbl, availW, lx, rx))
			if ci > 1 then
				local prevRx = cSpans[ci - 1][3]
				check(prevRx <= lx,
					string.format("6D-Compact: cell '%s' [%d,%d] does not overlap '%s' right=%d", lbl, lx, rx, cSpans[ci - 1][1], prevRx))
			end
		end
		check((cSpans[1][3] - cSpans[1][2]) >= 100,
			"6D-Compact: Name cell keeps >= 100px width at 784x486 (got " .. tostring(cSpans[1][3] - cSpans[1][2]) .. ")")

		ahf:SetSize(prevAhW, prevAhH)
		Tab.frame:SetSize(prevTfW, prevTfH)
		if szFn then szFn(Tab.frame, prevTfW, prevTfH) end
		Tab.Render()
	end

	-- P1-5: Cross-economy and stale-date ledger AH_SELL rows rejected for buyer attribution
	local origEconFn = ns.DetectActiveEconomy
	ns.DetectActiveEconomy = function() return "EU-Silvermoon" end
	_G.MerchantMasterLedgerDB.days = {
		["2020-01-01"] = {
			r = { { type = "AH_SELL", econ = "EU-Silvermoon", itemID = 7003, qty = 1, unit = 9900, time = 1577836800, extra = { buyer = "OldDateBuyer" } } },
		},
		[os.date("%Y-%m-%d", simWall)] = {
			r = { { type = "AH_SELL", econ = "EU-Draenor", itemID = 7003, qty = 1, unit = 9900, time = simWall - 60, extra = { buyer = "ForeignEconBuyer" } } },
		},
	}
	mockItemKeyInfo[7003] = { itemName = "CrossRealm Cloth", isCommodity = true }
	mockOwned = {
		{ auctionID = 71003, itemKey = { itemID = 7003 }, quantity = 1, buyoutAmount = 9900, status = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[71003].buyer == nil,
		"6D-P1-5: Old-date and cross-economy AH_SELL ledger entries are rejected (got " .. tostring(st.rowsByAuctionID[71003].buyer) .. ")")
	ns.DetectActiveEconomy = origEconFn

	-- P1-6: Sync OWNED_AUCTION_BIDDER_INFO_RECEIVED inside RequestOwnedAuctionBidderInfo on first refresh captured
	resetMocks()
	ah.RequestOwnedAuctionBidderInfo = function(aid)
		if Engine.eventFrame and Engine.eventFrame:GetScript("OnEvent") then
			Engine.eventFrame:GetScript("OnEvent")(Engine.eventFrame, "OWNED_AUCTION_BIDDER_INFO_RECEIVED", aid, "SyncBuyer")
		end
	end
	mockItemKeyInfo[7004] = { itemName = "Sync Bidder Flask", isCommodity = true }
	mockOwned = {
		{ auctionID = 71004, itemKey = { itemID = 7004 }, quantity = 1, buyoutAmount = 15000, status = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[71004].buyer == "SyncBuyer",
		"6D-P1-6: Synchronous OWNED_AUCTION_BIDDER_INFO_RECEIVED captured on first OWNED_AUCTIONS_UPDATED")
	ah.RequestOwnedAuctionBidderInfo = nil

	-- P2-1/P2-2: Soft refresh while paused rebuilds queue on resume; RequestCancel preserves sync notice
	resetMocks()
	mockItemKeyInfo[7005] = { itemName = "Paused Gem", isCommodity = true }
	mockItemKeyInfo[7006] = { itemName = "Post-Pause Gem", isCommodity = true }
	mockOwned = {
		{ auctionID = 71005, itemKey = { itemID = 7005 }, quantity = 1, buyoutAmount = 10000, status = 0 },
	}
	mockCommResults[7005] = { { unitPrice = 10000, quantity = 1, containsOwnerItem = true, numOwnerItems = 1, owners = { "player" }, totalNumberOfOwners = 1 } }
	mockCommResults[7006] = { { unitPrice = 9000, quantity = 1, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 }, { unitPrice = 12000, quantity = 1, containsOwnerItem = true, numOwnerItems = 1, owners = { "player" }, totalNumberOfOwners = 1 } }
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.PauseScan()
	-- New item 7006 arrives via soft refresh while paused
	mockOwned = {
		{ auctionID = 71005, itemKey = { itemID = 7005 }, quantity = 1, buyoutAmount = 10000, status = 0 },
		{ auctionID = 71006, itemKey = { itemID = 7006 }, quantity = 1, buyoutAmount = 12000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	while Engine.GetState().activeQuery do
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", Engine.GetState().activeQuery.itemID)
	end
	check(st.rowsByAuctionID[71006].liveScanned == true and st.rowsByAuctionID[71006].status == "undercut",
		"6D-P2-1: Resuming paused scan after soft refresh scans newly added auctions")

	-- AUCTION_HOUSE_AUCTION_CREATED while Tab shown triggers RefreshOwned(true) when past cooldown
	Tab.SelectTab()
	simMono = simMono + 10.0
	local qBeforeCreated = ownedQueryCalls
	Engine.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 77777)
	check(ownedQueryCalls == qBeforeCreated + 1,
		"6D-P2-2: AUCTION_HOUSE_AUCTION_CREATED while shown triggers live RefreshOwned")

	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6E: Review Regressions (cancelNext Keycap, Light Empty, Stale Confirm, Bid-Only, Uncached Bidder, 3-Day Ledger)
---------------------------------------------------------------------------------------------------
do
	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
	resetMocks()

	local twoDaysAgo = simWall - (40 * 3600)
	mockItemKeyInfo[7010] = { itemName = "Bid Item Sword", isCommodity = false, isEquipment = true, quality = 3, iconFileID = 135324 }
	mockItemKeyInfo[7011] = { itemName = "Undercut Dust", isCommodity = true, quality = 1, iconFileID = 132857 }
	mockItemKeyInfo[7012] = { itemName = "Third Day Potion", isCommodity = true, quality = 1, iconFileID = 134830 }

	-- Gross unit differs from net payout (5% fee); only ev.total matches totalValue; 2 days ago
	_G.MerchantMasterLedgerDB.days = {
		[os.date("%Y-%m-%d", simWall)] = { r = {} },
		[os.date("%Y-%m-%d", simWall - 86400)] = { r = {} },
		[os.date("%Y-%m-%d", twoDaysAgo)] = {
			r = {
				{ type = "AH_SELL", itemID = 7012, qty = 20, unit = 1000, total = 19000, time = twoDaysAgo, extra = { buyer = "OldDayBuyer" } },
			},
		},
	}

	local uncachedBidderReq = 0
	ah.RequestOwnedAuctionBidderInfo = function(aid)
		uncachedBidderReq = uncachedBidderReq + 1
		return nil
	end

	mockOwned = {
		-- Active bid with empty uncached bidder string
		{ auctionID = 82001, itemKey = { itemID = 7010 }, quantity = 1, buyoutAmount = 80000, bidAmount = 50000, bidder = "", status = 0 },
		-- Bid-only open item sharing queryKey (buyoutAmount = nil)
		{ auctionID = 82002, itemKey = { itemID = 7010 }, quantity = 1, buyoutAmount = nil, bidAmount = 50000, status = 0 },
		-- Two undercut commodity stacks to test Cancel Next keycap anchor across multiple clicks
		{ auctionID = 82003, itemKey = { itemID = 7011 }, quantity = 5, buyoutAmount = 2000, status = 0 },
		{ auctionID = 82004, itemKey = { itemID = 7011 }, quantity = 5, buyoutAmount = 2100, status = 0 },
		-- Sold stack matching 3-day-old Ledger byTotal
		{ auctionID = 82005, itemKey = { itemID = 7012 }, quantity = 20, buyoutAmount = 19000, status = 1, timeLeftSeconds = 1800 },
	}
	mockCommResults[7011] = {
		{ unitPrice = 1500, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "RivalDust" }, totalNumberOfOwners = 1 },
		{ unitPrice = 2000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 2100, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockItemResults[makeKeySig({ itemID = 7010, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })] = {
		{ auctionID = 89999, itemKey = { itemID = 7010 }, buyoutAmount = 40000, quantity = 1, containsOwnerItem = false, owners = { "CheapRival" }, totalNumberOfOwners = 1 },
	}

	Tab.SelectTab()
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	while Engine.GetState().activeQuery do
		local q = Engine.GetState().activeQuery
		if q.isCommodity then
			Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", q.itemID)
		else
			Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED")
		end
	end
	Tab.Render()

	local st = Engine.GetState()
	check(st.rowsByAuctionID[82001].hasBid == true and uncachedBidderReq > 0,
		"6E-1: Uncached empty bidder='' marks hasBid=true and queries RequestOwnedAuctionBidderInfo")
	check(st.rowsByAuctionID[82002].status ~= "undercut" and st.rowsByAuctionID[82002].status ~= "cached_undercut",
		"6E-2: Bid-only open item (buyoutAmount=nil) not falsely marked undercut (status=" .. tostring(st.rowsByAuctionID[82002].status) .. ")")
	check(st.rowsByAuctionID[82005].buyer == "OldDayBuyer",
		"6E-3: 3-day-old Ledger byTotal resolves sold buyer='OldDayBuyer' (got " .. tostring(st.rowsByAuctionID[82005].buyer) .. ")")

	-- Async bidder info arrives cleanly
	Engine.HandleEvent("OWNED_AUCTION_BIDDER_INFO_RECEIVED", 82001, "StreamedBidder")
	check(st.rowsByAuctionID[82001].bidder == "StreamedBidder",
		"6E-4: Async OWNED_AUCTION_BIDDER_INFO_RECEIVED populates bidder name")

	-- Arm confirm on bidded row 82001, then cancel normal row 82003 -> stale confirm must clear
	mockCancelCost[82001] = 2500
	local okFee, errFee = Engine.RequestCancel(82001, false)
	check(not okFee and errFee == "confirm_cancel_cost" and st.cancelConfirm ~= nil and st.cancelConfirm.auctionID == 82001,
		"6E-5a: RequestCancel arms confirm on bidded auction 82001")
	Engine.RequestCancel(82003, false)
	check(st.cancelConfirm == nil, "6E-5b: Dispatching another cancel clears stale S.cancelConfirm on 82001")

	-- Click Cancel Next while queue has >= 1 left: fs must remain right-anchored to keycap LEFT
	Tab.Render()
	if Tab.cancelNextBtn:GetScript("OnMouseDown") then
		Tab.cancelNextBtn:GetScript("OnMouseDown")(Tab.cancelNextBtn, "LeftButton")
	end
	if Tab.cancelNextBtn:GetScript("OnMouseUp") then
		Tab.cancelNextBtn:GetScript("OnMouseUp")(Tab.cancelNextBtn, "LeftButton")
	end
	if Tab.cancelNextBtn.PlayPressPulse then
		Tab.cancelNextBtn:PlayPressPulse()
	end
	local _, p2Rel, p2Side = Tab.cancelNextBtn.fs:GetPoint(2)
	check(p2Rel == Tab.cancelNextBtn.keycap and p2Side == "LEFT",
		"6E-6: cancelNextBtn.fs stays anchored to keycap LEFT across press/release and PlayPressPulse")

	-- Light mode empty strings must use dark/muted color hex (not white default)
	_G.MerchantMasterDB.uiTheme = "light"
	Tab.Render()
	check(tostring(Tab.w.auctionsEmptyFs:GetText() or ""):find("|cff", 1, true) ~= nil
		and tostring(Tab.w.leftEmptyFs:GetText() or ""):find("|cff", 1, true) ~= nil
		and tostring(Tab.w.queueEmptyFs:GetText() or ""):find("|cff", 1, true) ~= nil,
		"6E-7: Empty state FontStrings carry explicit themed color escape in Light mode")
	_G.MerchantMasterDB.uiTheme = "dark"

	ah.RequestOwnedAuctionBidderInfo = nil
	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6F: WoW: Forever 1.60.1 Cancel Reconciliation, Nil AUCTION_CANCELED, Stale StartScan & Idempotency
---------------------------------------------------------------------------------------------------
do
	-- Scenario 1: Missing AUCTION_CANCELED -> debounced 1.5s post-cancel refresh + OWNED_AUCTIONS_UPDATED reconciliation
	resetMocks()
	simMono = 7000.0
	mockItemKeyInfo[7201] = { itemName = "Forever Peacebloom", isCommodity = true, quality = 1 }
	mockItemKeyInfo[7202] = { itemName = "Forever Silverleaf", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 72001, itemKey = { itemID = 7201 }, quantity = 10, buyoutAmount = 5000, status = 0 },
		{ auctionID = 72002, itemKey = { itemID = 7201 }, quantity = 5, buyoutAmount = 4800, status = 0 },
		{ auctionID = 72003, itemKey = { itemID = 7202 }, quantity = 8, buyoutAmount = 3000, status = 0 },
	}
	mockCommResults[7201] = {
		{ unitPrice = 4500, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 4800, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 5000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[7202] = {
		{ unitPrice = 2500, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 3000, quantity = 8, containsOwnerItem = true, numOwnerItems = 8, owners = { "player" }, totalNumberOfOwners = 1 },
	}

	Engine.RefreshOwned(false)
	check(Engine.eventFrame and Engine.eventFrame._events["OWNED_AUCTIONS_UPDATED"] == true
		and Engine.eventFrame._events["AUCTION_CANCELED"] == true,
		"6F-1a: eventFrame registers OWNED_AUCTIONS_UPDATED and AUCTION_CANCELED on RefreshOwned")

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	while Engine.GetState().scanning do
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", Engine.GetState().activeQuery.itemID)
	end
	local st = Engine.GetState()
	local rungsBefore = #st.marketByQuerySig[st.rowsByAuctionID[72001].queryKeySig]

	-- Rapid Shift-click 72001 then 72003 within 0.5s -> debounces into ONE post-cancel refresh (bypasses cooldown!)
	local qBeforeRapid = ownedQueryCalls
	check(Engine.RequestCancel(72001) == true, "6F-1b: First rapid cancel (72001) dispatched")
	check(st.ownedStale == true and st.postCancelRefreshTimer ~= nil, "6F-1c: RequestCancel sets ownedStale and arms 1.5s postCancelRefreshTimer")
	fireDueTimers(simMono + 0.5)
	check(ownedQueryCalls == qBeforeRapid, "6F-1d: Refresh does not fire early at 0.5s")
	check(Engine.RequestCancel(72003) == true, "6F-1e: Second rapid cancel (72003) resets debounce timer")
	fireDueTimers(simMono + 1.1)
	check(ownedQueryCalls == qBeforeRapid, "6F-1f: Original 1.5s timer canceled by debounce (still 0 queries at +1.6s from first click)")
	fireDueTimers(simMono + 0.5)
	check(ownedQueryCalls == qBeforeRapid + 1, "6F-1g: Debounced post-cancel refresh fires ONCE at 1.5s after last cancel (got " .. tostring(ownedQueryCalls - qBeforeRapid) .. ")")

	-- Server drops 72001 & 72003 in OWNED_AUCTIONS_UPDATED WITHOUT ever sending AUCTION_CANCELED!
	mockOwned = {
		{ auctionID = 72002, itemKey = { itemID = 7201 }, quantity = 5, buyoutAmount = 4800, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[72001] == nil and st.rowsByAuctionID[72003] == nil and st.rowsByAuctionID[72002] ~= nil,
		"6F-1h: Server-confirmed canceled rows 72001 & 72003 removed from active list without AUCTION_CANCELED")
	check(st.pendingCancel[72001] == nil and st.pendingCancel[72003] == nil,
		"6F-1i: pendingCancel cleared for both reconciled auctions")
	check(st.recentlyCanceledIDs[72001] ~= nil and st.recentlyCanceledIDs[72003] ~= nil,
		"6F-1j: recentlyCanceledIDs recorded for both reconciled auctions")
	check(st.totals.canceledCountSession == 2 and st.totals.canceledGoldSession == (50000 + 24000),
		"6F-1k: Session canceled count (2) and gold (74000) updated by reconciliation (got "
		.. tostring(st.totals.canceledCountSession) .. ", " .. tostring(st.totals.canceledGoldSession) .. ")")
	check(#st.canceledRows == 2 and st.canceledByAuctionID[72001] ~= nil and st.canceledByAuctionID[72003] ~= nil,
		"6F-1l: Both reconciled cancels recorded in canceledRows")
	check(#st.marketByQuerySig[st.rowsByAuctionID[72002].queryKeySig] == rungsBefore - 1,
		"6F-1m: Sibling market rungs recalculated after reconciled cancel")
	check(tostring(st.notice or ""):match("^Canceled 2 auctions%.") ~= nil,
		"6F-1n: Positive batch Canceled notice set on 2-row reconciliation (got '" .. tostring(st.notice) .. "')")

	-- Double-delivery idempotency: duplicate OWNED_AUCTIONS_UPDATED + duplicate late AUCTION_CANCELED never double-count
	Engine.eventFrame:GetScript("OnEvent")(Engine.eventFrame, "OWNED_AUCTIONS_UPDATED")
	Engine.HandleEvent("AUCTION_CANCELED", 72001)
	Engine.eventFrame:GetScript("OnEvent")(Engine.eventFrame, "AUCTION_CANCELED", 72001)
	check(st.totals.canceledCountSession == 2 and st.totals.canceledGoldSession == 74000 and #st.canceledRows == 2
		and st.counts.active == 1 and st.totals.totalOnSale == 24000,
		"6F-1o: Double-delivered OWNED_AUCTIONS_UPDATED and late AUCTION_CANCELED are cleanly idempotent")

	-- Still-present auction after >= 2.0s in OWNED_AUCTIONS_UPDATED clears stuck pendingCancel
	check(Engine.RequestCancel(72002) == true and st.pendingCancel[72002] ~= nil, "6F-1p: 72002 marked pendingCancel")
	simMono = simMono + 2.5
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.pendingCancel[72002] == nil and st.rowsByAuctionID[72002].pendingCancel == false,
		"6F-1q: Still-present auction after >= 2.0s clears stuck pendingCancel on OWNED_AUCTIONS_UPDATED")

	-- 8s timeout retry refresh succeeds when OWNED_AUCTIONS_UPDATED drops row during 3.0s grace period
	check(Engine.RequestCancel(72002) == true and st.pendingCancel[72002] ~= nil, "6F-1r: Re-cancel 72002 for 8s retry recovery")
	local qBefore8s = ownedQueryCalls
	fireDueTimers(simMono + 8.2)
	check(ownedQueryCalls > qBefore8s and st.pendingCancel[72002] ~= nil and st.pendingCancel[72002].retriedRefresh == true,
		"6F-1s: 8s timeout fires retry RefreshOwned(true) and keeps row pending during 3.0s grace window")
	mockOwned = {}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.pendingCancel[72002] == nil and st.rowsByAuctionID[72002] == nil and st.totals.canceledCountSession == 3,
		"6F-1t: OWNED_AUCTIONS_UPDATED during 3.0s grace window confirms cancel instead of rolling back")

	-- Scenario 2: AUCTION_CANCELED with nil/unreadable arg1 (1 pending vs multiple pending)
	resetMocks()
	simMono = 7500.0
	mockItemKeyInfo[7210] = { itemName = "NilArg Herb A", isCommodity = true }
	mockItemKeyInfo[7211] = { itemName = "NilArg Herb B", isCommodity = true }
	mockItemKeyInfo[7212] = { itemName = "NilArg Herb C", isCommodity = true }
	mockOwned = {
		{ auctionID = 72101, itemKey = { itemID = 7210 }, quantity = 4, buyoutAmount = 2000, status = 0 },
		{ auctionID = 72102, itemKey = { itemID = 7211 }, quantity = 5, buyoutAmount = 3000, status = 0 },
		{ auctionID = 72103, itemKey = { itemID = 7212 }, quantity = 6, buyoutAmount = 4000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	st = Engine.GetState()

	-- Exactly 1 pending -> AUCTION_CANCELED(nil) resolves that exact auction immediately!
	check(Engine.RequestCancel(72101) == true, "6F-2a: Single pending cancel 72101")
	check(Engine.HandleEvent("AUCTION_CANCELED", nil) == true, "6F-2b: AUCTION_CANCELED(nil) handled with 1 pending cancel")
	check(st.rowsByAuctionID[72101] == nil and st.pendingCancel[72101] == nil and st.canceledByAuctionID[72101] ~= nil
		and st.totals.canceledCountSession == 1,
		"6F-2c: AUCTION_CANCELED(nil) immediately removed sole pending auction 72101")
	-- Duplicate nil AUCTION_CANCELED (e.g. dual eventFrame delivery) is a safe no-op
	check(Engine.HandleEvent("AUCTION_CANCELED", nil) == false and st.totals.canceledCountSession == 1,
		"6F-2d: Duplicate AUCTION_CANCELED(nil) with 0 pending is a safe no-op")

	-- Secret/unreadable arg1 with 1 pending also resolves that exact pending auction
	check(Engine.RequestCancel(72102) == true, "6F-2d2: Single pending cancel 72102 for unreadable arg1 test")
	local origSecretFn = _G.issecretvalue
	local secretArg = 999999
	_G.issecretvalue = function(v) return v == secretArg end
	check(Engine.HandleEvent("AUCTION_CANCELED", secretArg) == true, "6F-2d3: Unreadable AUCTION_CANCELED arg1 handled with 1 pending")
	_G.issecretvalue = origSecretFn
	check(st.rowsByAuctionID[72102] == nil and st.pendingCancel[72102] == nil and st.totals.canceledCountSession == 2,
		"6F-2d4: Unreadable AUCTION_CANCELED arg1 resolved sole pending auction 72102")

	-- Re-seed 72102 + 72103 to test multiple pending (2+) -> AUCTION_CANCELED(nil) does NOT guess; schedules 0.35s post-cancel refresh!
	mockOwned = {
		{ auctionID = 72102, itemKey = { itemID = 7211 }, quantity = 5, buyoutAmount = 3000, status = 0 },
		{ auctionID = 72103, itemKey = { itemID = 7212 }, quantity = 6, buyoutAmount = 4000, status = 0 },
	}
	simMono = simMono + 15.0
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(Engine.RequestCancel(72102) == true and Engine.RequestCancel(72103) == true, "6F-2e: Two pending cancels (72102, 72103)")
	local qBeforeNilMulti = ownedQueryCalls
	check(Engine.HandleEvent("AUCTION_CANCELED", nil) == true, "6F-2f: AUCTION_CANCELED(nil) handled with 2 pending cancels")
	check(st.pendingCancel[72102] ~= nil and st.pendingCancel[72103] ~= nil and st.ownedStale == true,
		"6F-2g: Multiple pending cancels are not guessed on nil arg1; ownedStale set")
	fireDueTimers(simMono + 0.4)
	check(ownedQueryCalls == qBeforeNilMulti + 1,
		"6F-2h: AUCTION_CANCELED(nil) with multiple pending fires fast 0.35s RefreshOwned(true)")

	-- Scenario 3: StartScan() ("Undercut Scan") after Shift-click cancel refreshes owned auctions FIRST!
	resetMocks()
	simMono = 8000.0
	mockItemKeyInfo[7220] = { itemName = "ScanFresh Herb A", isCommodity = true }
	mockItemKeyInfo[7221] = { itemName = "ScanFresh Herb B", isCommodity = true }
	mockOwned = {
		{ auctionID = 72201, itemKey = { itemID = 7220 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 72202, itemKey = { itemID = 7221 }, quantity = 5, buyoutAmount = 6000, status = 0 },
	}
	mockCommResults[7220] = {
		{ unitPrice = 4000, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 5000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[7221] = {
		{ unitPrice = 6000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	st = Engine.GetState()
	check(Engine.RequestCancel(72201) == true, "6F-3a: Shift-click cancel 72201 sets ownedStale + pendingCancel")

	-- Immediately click Undercut Scan (within cooldown!) -> MUST refresh owned auctions before scanning!
	local qOwnedBeforeScan = ownedQueryCalls
	local sentBeforeScan = #sentQueries
	local okStart = Engine.StartScan()
	check(okStart == true and st.startScanAfterOwned == true and st.scanning == false,
		"6F-3b: StartScan defers scan and sets startScanAfterOwned=true when ownedStale/pendingCancel")
	check(ownedQueryCalls == qOwnedBeforeScan + 1 and #sentQueries == sentBeforeScan,
		"6F-3c: StartScan calls RefreshOwned(true) bypassing cooldown and sends 0 search queries until OWNED_AUCTIONS_UPDATED")

	-- Server returns fresh owned list WITHOUT 72201 -> reconciles 72201 and auto-starts scan ONLY on 7221!
	mockOwned = {
		{ auctionID = 72202, itemKey = { itemID = 7221 }, quantity = 5, buyoutAmount = 6000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[72201] == nil and st.pendingCancel[72201] == nil and st.totals.canceledCountSession == 1,
		"6F-3d: OWNED_AUCTIONS_UPDATED reconciles 72201 before starting scan")
	check(st.startScanAfterOwned == false and st.scanning == true and st.activeQuery and st.activeQuery.itemID == 7221,
		"6F-3e: Undercut Scan auto-starts on fresh owned auctions (7221 only, never canceled 7220)")
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 7221)
	check(st.scanning == false and st.scanStatus == "complete", "6F-3f: Fresh scan completes cleanly")

	-- Also verify StartScan -> OWNED_AUCTIONS_UPDATED with <2s still-present pending row does NOT loop QueryOwnedAuctions!
	check(Engine.RequestCancel(72202) == true, "6F-3g: Cancel 72202")
	local qBeforeLoopTest = ownedQueryCalls
	Engine.StartScan()
	check(ownedQueryCalls == qBeforeLoopTest + 1, "6F-3h: StartScan triggers single RefreshOwned(true)")
	-- Server still lists 72202 at <2.0s elapsed
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(ownedQueryCalls == qBeforeLoopTest + 1 and st.startScanAfterOwned == false,
		"6F-3i: OWNED_AUCTIONS_UPDATED with <2s pending row does not re-loop QueryOwnedAuctions")

	-- OnAuctionHouseClosed cancels postCancelRefreshTimer and unregisters owned events cleanly
	Engine.OnAuctionHouseClosed()
	check(st.postCancelRefreshTimer == nil and st.ownedEventsRegistered == false
		and Engine.eventFrame._events["OWNED_AUCTIONS_UPDATED"] == nil
		and Engine.eventFrame._events["AUCTION_CANCELED"] == nil,
		"6F-3j: OnAuctionHouseClosed cancels postCancelRefreshTimer and unregisters owned/cancel events")
end

---------------------------------------------------------------------------------------------------
-- Test 6G: Round 3 Regressions (Out-of-Combat Space Clear, Single-Delivery Events, Live Bugs #1 & #2)
---------------------------------------------------------------------------------------------------
resetMocks()
do
	-- 6G-1: Out-of-combat SyncSpaceBinding(true) MUST clear SPACE binding (Lua 5.1 'and false or' fix)
	simMono = 9000.0
	mockItemKeyInfo[8001] = { itemName = "Space Clear Lotus", isCommodity = true, quality = 2 }
	mockOwned = {
		{ auctionID = 80001, itemKey = { itemID = 8001 }, quantity = 5, buyoutAmount = 10000, status = 0 },
	}
	mockCommResults[8001] = {
		{ unitPrice = 9000, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 10000, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Tab.SelectTab()
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	while Engine.GetState().scanning do
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", Engine.GetState().activeQuery.itemID)
	end
	Tab.Render()
	combatActive = false
	keyboardFocus = nil
	Tab.SyncSpaceBinding()
	check(overrideBindings["SPACE"] ~= nil and overrideBindings["SPACE"].btnName == "MerchantMasterCancelNextBtn",
		"6G-1a: SPACE bound out-of-combat when undercut target ready")
	Tab.SyncSpaceBinding(true)
	check(overrideBindings["SPACE"] == nil and Tab.IsSpacePendingSync() == false,
		"6G-1b: Out-of-combat SyncSpaceBinding(true) clears SPACE binding cleanly (not deferred)")
	Tab.SyncSpaceBinding()
	check(overrideBindings["SPACE"] ~= nil and overrideBindings["SPACE"].btnName == "MerchantMasterCancelNextBtn",
		"6G-1c: SyncSpaceBinding() re-binds SPACE cleanly after out-of-combat forceClear")

	-- 6G-2: Single-delivery OWNED_AUCTIONS_UPDATED / AUCTION_CANCELED (zero duplicate dispatch from MerchantMaster.lua)
	local mmFh = io.open(addonDir .. "MerchantMaster.lua", "rb")
	check(mmFh ~= nil, "6G-2a: MerchantMaster.lua readable for single-delivery check")
	local mmSrc = mmFh:read("*a")
	mmFh:close()
	check(not mmSrc:find("OWNED_AUCTIONS_UPDATED", 1, true) and not mmSrc:find("AUCTION_CANCELED", 1, true),
		"6G-2b: MerchantMaster.lua does NOT register or forward OWNED_AUCTIONS_UPDATED / AUCTION_CANCELED")
	-- Broadcast OWNED_AUCTIONS_UPDATED and AUCTION_CANCELED to EVERY registered frame in createdFrames (simulating WoW):
	-- Engine.HandleEvent MUST be invoked strictly ONCE per event (0 duplicate dispatch from MerchantMaster.lua or elsewhere).
	local origHandleEv = Engine.HandleEvent
	local ownedCalls, cancelCalls = 0, 0
	Engine.HandleEvent = function(ev, a1, a2)
		if ev == "OWNED_AUCTIONS_UPDATED" then ownedCalls = ownedCalls + 1
		elseif ev == "AUCTION_CANCELED" then cancelCalls = cancelCalls + 1 end
		return origHandleEv(ev, a1, a2)
	end
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and type(f._events) == "table" and f.GetScript then
			local fn = f:GetScript("OnEvent")
			if type(fn) == "function" then
				if f._events["OWNED_AUCTIONS_UPDATED"] then pcall(fn, f, "OWNED_AUCTIONS_UPDATED") end
				if f._events["AUCTION_CANCELED"] then pcall(fn, f, "AUCTION_CANCELED", 80999) end
			end
		end
	end
	Engine.HandleEvent = origHandleEv
	check(ownedCalls == 1 and cancelCalls == 1,
		string.format("6G-2c: Single-delivery broadcast invokes AHCancelEngine.HandleEvent once for OWNED_AUCTIONS_UPDATED (%d) & AUCTION_CANCELED (%d)",
			ownedCalls, cancelCalls))

	-- 6G-3: Live Bug #1 - Unsolicited AUCTION_CANCELED never marks Sold as Canceled; liveRow.isSold reconciles & reclaims cleanly
	resetMocks()
	simMono = 9200.0
	local st = Engine.GetState()
	-- Ensure external CancelAuction secure hook wraps the test mock ah.CancelAuction cleanly
	st.cancelHookInstalled = false
	Engine.RefreshOwned(false)
	check(st.cancelHookInstalled == true, "6G-3a: External C_AuctionHouse.CancelAuction secure hook installed")

	mockItemKeyInfo[8101] = { itemName = "Sold Lotus", isCommodity = true, quality = 2 }
	mockItemKeyInfo[8102] = { itemName = "Race Herb", isCommodity = true, quality = 1 }
	mockItemKeyInfo[8103] = { itemName = "External Reclaim Ore", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 81001, itemKey = { itemID = 8101 }, quantity = 5, buyoutAmount = 2000, status = 0 },
		{ auctionID = 81002, itemKey = { itemID = 8102 }, quantity = 10, buyoutAmount = 3000, status = 0 },
		{ auctionID = 81003, itemKey = { itemID = 8103 }, quantity = 4, buyoutAmount = 4000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	local qBeforeUnsol = ownedQueryCalls

	-- 1) Unsolicited AUCTION_CANCELED (buyer purchase / expiry: NOT in pendingCancel, NO CancelAuction hook intent)
	Engine.HandleEvent("AUCTION_CANCELED", 81001)
	check(#st.canceledRows == 0 and st.canceledByAuctionID[81001] == nil and st.recentlyCanceledIDs[81001] == nil
		and st.totals.canceledCountSession == 0 and st.totals.canceledGoldSession == 0,
		"6G-3b: Unsolicited AUCTION_CANCELED(81001) does NOT populate canceledRows, recentlyCanceledIDs, or session cancel totals")
	check(ownedQueryCalls > qBeforeUnsol or st.ownedStale == true,
		"6G-3c: Unsolicited AUCTION_CANCELED triggers authoritative owned refresh")

	-- Subsequent OWNED_AUCTIONS_UPDATED reports 81001 as status == 1 (Sold!) -> MUST display as Sold, never suppressed!
	mockOwned = {
		{ auctionID = 81001, itemKey = { itemID = 8101 }, quantity = 5, buyoutAmount = 10000, status = 1, bidder = "BuyerOne" },
		{ auctionID = 81002, itemKey = { itemID = 8102 }, quantity = 10, buyoutAmount = 3000, status = 0 },
		{ auctionID = 81003, itemKey = { itemID = 8103 }, quantity = 4, buyoutAmount = 4000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[81001] ~= nil and st.rowsByAuctionID[81001].isSold == true
		and st.rowsByAuctionID[81001].status == "sold" and st.counts.sold == 1 and st.counts.canceled == 0,
		"6G-3d: Subsequent OWNED_AUCTIONS_UPDATED status==1 displays 81001 as Sold (never suppressed as canceled)")

	-- 2) Pending cancel race: player clicks Cancel on 81002, but server returns 81002 with status == 1 (Sold!)
	check(Engine.RequestCancel(81002) == true and st.pendingCancel[81002] ~= nil, "6G-3e: 81002 enters pendingCancel")
	mockOwned = {
		{ auctionID = 81001, itemKey = { itemID = 8101 }, quantity = 5, buyoutAmount = 10000, status = 1, bidder = "BuyerOne" },
		{ auctionID = 81002, itemKey = { itemID = 8102 }, quantity = 10, buyoutAmount = 30000, status = 1, bidder = "BuyerTwo" },
		{ auctionID = 81003, itemKey = { itemID = 8103 }, quantity = 4, buyoutAmount = 4000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.pendingCancel[81002] == nil and st.rowsByAuctionID[81002] ~= nil
		and st.rowsByAuctionID[81002].isSold == true and st.rowsByAuctionID[81002].pendingCancel == false
		and st.canceledByAuctionID[81002] == nil and st.totals.canceledCountSession == 0 and st.counts.sold == 2,
		"6G-3f: liveRow.isSold clears pendingCancel without miscounting sale as canceled")
	check(tostring(st.notice or ""):find("sold before cancel completed", 1, true) ~= nil,
		"6G-3g: Sold-before-cancel notice shown (got '" .. tostring(st.notice) .. "')")

	-- 3) External C_AuctionHouse.CancelAuction hook intent accepts AUCTION_CANCELED, and subsequent status==1 reclaims cleanly
	_G.C_AuctionHouse.CancelAuction(81003)
	check(st.externalCancelIntent[81003] ~= nil, "6G-3h: Direct C_AuctionHouse.CancelAuction records externalCancelIntent")
	Engine.HandleEvent("AUCTION_CANCELED", 81003)
	check(st.canceledByAuctionID[81003] ~= nil and st.totals.canceledCountSession == 1 and #st.canceledRows == 1,
		"6G-3i: AUCTION_CANCELED with fresh externalCancelIntent records canceled row cleanly")
	mockOwned = {
		{ auctionID = 81001, itemKey = { itemID = 8101 }, quantity = 5, buyoutAmount = 10000, status = 1, bidder = "BuyerOne" },
		{ auctionID = 81002, itemKey = { itemID = 8102 }, quantity = 10, buyoutAmount = 30000, status = 1, bidder = "BuyerTwo" },
		{ auctionID = 81003, itemKey = { itemID = 8103 }, quantity = 4, buyoutAmount = 16000, status = 1, bidder = "BuyerThree" },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[81003] ~= nil and st.rowsByAuctionID[81003].isSold == true
		and st.canceledByAuctionID[81003] == nil and #st.canceledRows == 0
		and st.totals.canceledCountSession == 0 and st.totals.canceledGoldSession == 0
		and st.recentlyCanceledIDs[81003] == nil,
		"6G-3j: Authoritative status==1 reclaims prior canceled entry and restores canceledCountSession/Gold to 0")

	-- 6G-4: Live Bug #2 - CancelNext prioritizes visible/selected group, pendingCancel excluded from group counts, hoverFreeze cleared + synchronous repaint
	resetMocks()
	simMono = 9500.0
	st = Engine.GetState()
	mockItemKeyInfo[8201] = { itemName = "High Risk Lotus", isCommodity = true, quality = 2 }
	mockItemKeyInfo[8202] = { itemName = "Selected Group Herb", isCommodity = true, quality = 1 }
	mockItemKeyInfo[8203] = { itemName = "Safe Open Ore", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 82001, itemKey = { itemID = 8201 }, quantity = 20, buyoutAmount = 50000, status = 0 }, -- 100g risk
		{ auctionID = 82002, itemKey = { itemID = 8201 }, quantity = 10, buyoutAmount = 49000, status = 0 }, -- 49g risk
		{ auctionID = 82003, itemKey = { itemID = 8202 }, quantity = 5,  buyoutAmount = 2000,  status = 0 }, -- 1g risk
		{ auctionID = 82004, itemKey = { itemID = 8203 }, quantity = 5,  buyoutAmount = 1500,  status = 0 }, -- safe
	}
	mockCommResults[8201] = {
		{ unitPrice = 40000, quantity = 5,  containsOwnerItem = false, numOwnerItems = 0, owners = { "RivalA" }, totalNumberOfOwners = 1 },
		{ unitPrice = 49000, quantity = 10, containsOwnerItem = true,  numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 50000, quantity = 20, containsOwnerItem = true,  numOwnerItems = 20, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[8202] = {
		{ unitPrice = 1800, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "RivalB" }, totalNumberOfOwners = 1 },
		{ unitPrice = 2000, quantity = 5, containsOwnerItem = true,  numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[8203] = {
		{ unitPrice = 1500, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Tab.SelectTab()
	Tab.SetSubTab("auctions")
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	while Engine.GetState().scanning do
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", Engine.GetState().activeQuery.itemID)
	end
	Tab.Render()
	local function findGroup(itemID)
		for i = 1, #st.itemGroups do
			if st.itemGroups[i].itemID == itemID then return st.itemGroups[i] end
		end
		return nil
	end
	check(st.undercutQueue[1] and st.undercutQueue[1].auctionID == 82001,
		"6G-4a: Global undercutQueue[1] is highest risk 82001 (100g)")
	local gA = findGroup(8201)
	local gB = findGroup(8202)
	check(gA and gA.undercutCount == 2 and gA.pendingCount == 0 and gB and gB.undercutCount == 1,
		"6G-4b: Initial group counts exact (Group A uc=2, Group B uc=1)")

	-- Select Group B (8202) -> CancelNext MUST prioritize visible Group B undercut (82003) over off-screen global 82001!
	Engine.SelectItemGroup("8202")
	Tab.Render()
	check(#st.filteredRows == 1 and st.filteredRows[1].auctionID == 82003, "6G-4c: Filtered to visible Group B (82003)")
	check(Engine.CancelNext() == true and canceledAuctionIDs[#canceledAuctionIDs] == 82003,
		"6G-4d: CancelNext prioritizes visible selected group undercut (82003) over off-screen global queue (82001)")
	gB = findGroup(8202)
	check(gB.undercutCount == 0 and gB.pendingCount == 1 and gB.goldAtRisk == 0,
		"6G-4e: applyRowToGroup excludes pendingCancel from undercutCount/goldAtRisk and increments pendingCount at 0ms")
	check(tostring(st.notice or ""):find("Canceling Selected Group Herb x5", 1, true) ~= nil,
		"6G-4f: Immediate Canceling status feedback shown (got '" .. tostring(st.notice) .. "')")

	-- Next CancelNext (0 visible undercuts left in Group B) falls back to global queue (82001) and clears group filter so target is visible
	check(Engine.CancelNext() == true and canceledAuctionIDs[#canceledAuctionIDs] == 82001,
		"6G-4g: CancelNext falls back to global queue (82001) when selected group has 0 visible undercuts")
	check(st.selectedItemGroupKey == nil and #st.filteredRows == 4,
		"6G-4h: Global fallback clears selectedItemGroupKey so canceled auction is visible in overview")
	gA = findGroup(8201)
	check(gA.undercutCount == 1 and gA.pendingCount == 1 and gA.goldAtRisk == 490000,
		"6G-4i: Group A decrements undercutCount (2->1) and goldAtRisk (149g->49g) immediately while 82001 is pendingCancel")

	-- Non-AH UI_ERROR_MESSAGE (e.g. "rollback 62 ...") is intentionally ignored and does NOT roll back pendingCancel
	check(Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "rollback 82001 unrelated error") == false,
		"6G-4i2: Non-AH UI_ERROR_MESSAGE is ignored by isAuctionCancelErrorMessage filter")
	check(st.pendingCancel[82001] ~= nil and st.rowsByAuctionID[82001].pendingCancel == true,
		"6G-4i3: Ignored non-AH UI_ERROR_MESSAGE preserves pendingCancel state on 82001")

	-- Confirm 82003 & 82001 -> verify feedback with remaining undercut count
	Engine.HandleEvent("AUCTION_CANCELED", 82003)
	Engine.HandleEvent("AUCTION_CANCELED", 82001)
	check(tostring(st.notice or ""):find("Canceled High Risk Lotus x20", 1, true) ~= nil
		and tostring(st.notice or ""):find("1 undercut left", 1, true) ~= nil,
		"6G-4j: AUCTION_CANCELED feedback displays canceled item + remaining undercut count (got '" .. tostring(st.notice) .. "')")

	-- Arm hoverFreezeActive in 1-Click mode, then click footer Cancel Undercut -> MUST clear hoverFreezeActive and repaint synchronously!
	Engine.SetOption("oneClickRowCancel", true)
	Tab.Render()
	local hovRow = Tab.auctionsRows[1]
	check(hovRow and hovRow:IsShown() and hovRow._auctionID == 82002, "6G-4k: Auctions Overview row 1 is remaining undercut 82002")
	hovRow:GetScript("OnEnter")(hovRow)
	Tab.cancelNextBtn:Click("LeftButton")
	check(canceledAuctionIDs[#canceledAuctionIDs] == 82002, "6G-4l: Footer cancelNextBtn dispatches cancel for 82002")
	local function stripColors(s)
		return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	end
	check(stripColors(Tab.w.statusFs:GetText()):find("Canceling High Risk Lotus x10", 1, true) ~= nil,
		"6G-4m: Footer cancelNextBtn updates statusFs synchronously (got '" .. stripColors(Tab.w.statusFs:GetText()) .. "')")
	-- Confirm 82002 while mouse has NOT fired OnLeave: because cancelNextBtn cleared hoverFreezeActive, overview repaints synchronously!
	Engine.HandleEvent("AUCTION_CANCELED", 82002)
	check(Tab.auctionsRows[1]._auctionID == 82004,
		"6G-4n: Clearing hoverFreezeActive allows Auctions Overview to repaint synchronously without waiting for OnLeave (got "
		.. tostring(Tab.auctionsRows[1]._auctionID) .. ")")
	check(stripColors(Tab.w.statusFs:GetText()):find("Canceled High Risk Lotus x10", 1, true) ~= nil
		and stripColors(Tab.w.statusFs:GetText()):find("0 undercut left", 1, true) ~= nil,
		"6G-4o: statusFs reflects final '0 undercut left' synchronously (got '" .. stripColors(Tab.w.statusFs:GetText()) .. "')")

	-- Footer cancelAuctionBtn also clears hoverFreezeActive & cancels selected open row 82004 synchronously
	Engine.SelectAuction(82004, true)
	Tab.Render()
	Tab.auctionsRows[1]:GetScript("OnEnter")(Tab.auctionsRows[1])
	Tab.cancelAuctionBtn:Click("LeftButton")
	check(canceledAuctionIDs[#canceledAuctionIDs] == 82004, "6G-4p: Footer cancelAuctionBtn cancels selected open row 82004")
	Engine.HandleEvent("AUCTION_CANCELED", 82004)
	check(st.counts.active == 0 and st.counts.canceled == 4
		and Tab.auctionsRows[1]._rowData and Tab.auctionsRows[1]._rowData.isCanceled == true,
		"6G-4q: cancelAuctionBtn cleared hoverFreezeActive so row repaints synchronously to Canceled (canceled=4)")
	Engine.SetFilter("open")
	Tab.Render()
	check(not Tab.auctionsRows[1]:IsShown(), "6G-4r: Open filter shows 0 rows after final cancel with hoverFreeze cleared")

	-- Verify applyRowToGroup also excludes pendingCancel from cachedUndercutCount at 0ms
	resetMocks()
	simMono = 9700.0
	local econC = ns.DetectActiveEconomy and ns.DetectActiveEconomy() or "Normal-Horde"
	_G.MerchantMasterDB.ahPrices[econC] = { [8205] = { price = 1000, qty = 20 } }
	mockItemKeyInfo[8205] = { itemName = "Cached Undercut Herb", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 82051, itemKey = { itemID = 8205 }, quantity = 5, buyoutAmount = 2000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	st = Engine.GetState()
	local gC = st.itemGroups[1]
	check(gC and gC.cachedUndercutCount == 1 and gC.pendingCount == 0,
		"6G-4s: Warm cached_undercut row initializes cachedUndercutCount=1, pendingCount=0")
	check(Engine.RequestCancel(82051) == true, "6G-4t: RequestCancel on cached_undercut row 82051")
	gC = st.itemGroups[1]
	check(gC and gC.cachedUndercutCount == 0 and gC.pendingCount == 1 and gC.goldAtRisk == 0,
		"6G-4u: applyRowToGroup excludes pendingCancel from cachedUndercutCount & goldAtRisk at 0ms")

	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6H: Phase C Regressions (externalCancelIntent Leak on Rollback/Still-Live & Sync RefreshOwned)
---------------------------------------------------------------------------------------------------
resetMocks()
do
	-- 6H-1: Rolled-back & still-live (>=2.0s) RequestCancel clears externalCancelIntent so buyer sale within 15s is NEVER Canceled
	simMono = 9900.0
	local st = Engine.GetState()
	st.cancelHookInstalled = false
	Engine.RefreshOwned(false)
	check(st.cancelHookInstalled == true, "6H-1a: External CancelAuction hook active for Phase C leak test")

	mockItemKeyInfo[8301] = { itemName = "Rollback Leak Herb", isCommodity = true, quality = 1 }
	mockItemKeyInfo[8302] = { itemName = "StillLive Leak Ore", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 83001, itemKey = { itemID = 8301 }, quantity = 5, buyoutAmount = 2000, status = 0 },
		{ auctionID = 83002, itemKey = { itemID = 8302 }, quantity = 4, buyoutAmount = 3000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")

	-- Path A: RequestCancel(83001) never sets externalCancelIntent; UI_ERROR_MESSAGE rollback clears any residual intent
	check(Engine.RequestCancel(83001) == true, "6H-1b: RequestCancel(83001) dispatched")
	check(st.externalCancelIntent[83001] == nil,
		"6H-1c: Internal RequestCancel does NOT arm externalCancelIntent[83001]")
	st.externalCancelIntent[83001] = simMono -- simulate pre-existing intent before rollback
	Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "Failed to cancel auction 83001")
	check(st.pendingCancel[83001] == nil and st.externalCancelIntent[83001] == nil,
		"6H-1d: rollbackPendingCancel clears both pendingCancel and externalCancelIntent[83001]")
	-- Buyer purchases 83001 5s later (<15s TTL) -> unsolicited AUCTION_CANCELED must NOT mark as Canceled!
	simMono = simMono + 5.0
	Engine.HandleEvent("AUCTION_CANCELED", 83001)
	check(#st.canceledRows == 0 and st.canceledByAuctionID[83001] == nil and st.recentlyCanceledIDs[83001] == nil
		and st.totals.canceledCountSession == 0,
		"6H-1e: Subsequent buyer-sale AUCTION_CANCELED within 15s after rollback does NOT misclassify 83001 as Canceled")
	mockOwned = {
		{ auctionID = 83001, itemKey = { itemID = 8301 }, quantity = 5, buyoutAmount = 10000, status = 1, bidder = "LateBuyerA" },
		{ auctionID = 83002, itemKey = { itemID = 8302 }, quantity = 4, buyoutAmount = 3000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[83001] ~= nil and st.rowsByAuctionID[83001].isSold == true and st.counts.sold == 1 and st.counts.canceled == 0,
		"6H-1f: 83001 displays cleanly as Sold on subsequent OWNED_AUCTIONS_UPDATED")

	-- Path B: Still-live >=2.0s pendingCancel reconciliation clears externalCancelIntent[83002]
	check(Engine.RequestCancel(83002) == true, "6H-1g: RequestCancel(83002) dispatched")
	st.externalCancelIntent[83002] = simMono
	simMono = simMono + 2.5
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.pendingCancel[83002] == nil and st.externalCancelIntent[83002] == nil,
		"6H-1h: Still-live (>=2.0s) OWNED_AUCTIONS_UPDATED clears pendingCancel and externalCancelIntent[83002]")
	-- Buyer purchases 83002 5s later -> unsolicited AUCTION_CANCELED must NOT mark as Canceled!
	simMono = simMono + 5.0
	Engine.HandleEvent("AUCTION_CANCELED", 83002)
	check(#st.canceledRows == 0 and st.canceledByAuctionID[83002] == nil and st.recentlyCanceledIDs[83002] == nil
		and st.totals.canceledCountSession == 0,
		"6H-1i: Subsequent buyer-sale AUCTION_CANCELED within 15s after still-live clear does NOT misclassify 83002 as Canceled")
	mockOwned = {
		{ auctionID = 83001, itemKey = { itemID = 8301 }, quantity = 5, buyoutAmount = 10000, status = 1, bidder = "LateBuyerA" },
		{ auctionID = 83002, itemKey = { itemID = 8302 }, quantity = 4, buyoutAmount = 12000, status = 1, bidder = "LateBuyerB" },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.rowsByAuctionID[83002] ~= nil and st.rowsByAuctionID[83002].isSold == true and st.counts.sold == 2 and st.counts.canceled == 0,
		"6H-1j: 83002 displays cleanly as Sold on subsequent OWNED_AUCTIONS_UPDATED")

	-- 6H-2: Synchronous OWNED_AUCTIONS_UPDATED inside RefreshOwned is captured and preserves 'Loaded ...' notice
	resetMocks()
	simMono = 10100.0
	st = Engine.GetState()
	mockItemKeyInfo[8305] = { itemName = "Sync Refresh Herb", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 83051, itemKey = { itemID = 8305 }, quantity = 3, buyoutAmount = 4000, status = 0 },
		{ auctionID = 83052, itemKey = { itemID = 8305 }, quantity = 2, buyoutAmount = 4500, status = 0 },
	}
	local origQueryOwned = ah.QueryOwnedAuctions
	ah.QueryOwnedAuctions = function(sorts)
		origQueryOwned(sorts)
		-- Simulate WoW firing OWNED_AUCTIONS_UPDATED synchronously before QueryOwnedAuctions returns!
		if Engine.eventFrame and Engine.eventFrame._events["OWNED_AUCTIONS_UPDATED"] then
			Engine.eventFrame:GetScript("OnEvent")(Engine.eventFrame, "OWNED_AUCTIONS_UPDATED")
		end
	end
	local okRef = Engine.RefreshOwned(false)
	ah.QueryOwnedAuctions = origQueryOwned
	check(okRef == true and st.ownedLoaded == true and #st.ownedRows == 2,
		"6H-2a: Synchronous OWNED_AUCTIONS_UPDATED inside RefreshOwned captured via pre-call syncEventRegistration()")
	check(tostring(st.notice or ""):find("Loaded ", 1, true) ~= nil
		and tostring(st.notice or "") ~= "Refreshing owned auctions...",
		"6H-2b: Synchronous OWNED_AUCTIONS_UPDATED preserves 'Loaded ...' notice (got '" .. tostring(st.notice) .. "')")

	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6I: Per-Lot LIFO Commodity Undercut Accuracy & Exact Queue Depth (>50 lots, Auctionator parity)
---------------------------------------------------------------------------------------------------
do
	resetMocks()
	simMono = 10500.0
	local st = Engine.GetState()
	mockItemKeyInfo[8310] = { itemName = "Small Radiant Shard", isCommodity = true, quality = 3 }
	mockItemKeyInfo[8311] = { itemName = "Frontline Dust", isCommodity = true, quality = 1 }
	mockItemKeyInfo[8312] = { itemName = "OwnersOnly Essence", isCommodity = true, quality = 2 }
	mockItemKeyInfo[8313] = { itemName = "AltMixed Herb", isCommodity = true, quality = 1 }

	local comm8310 = {}
	local own8310Expected = {}
	local cum8310 = 0
	local lotCounter = 0
	local function addComp(qty, price)
		lotCounter = lotCounter + 1
		comm8310[#comm8310 + 1] = {
			auctionID = 900000 + lotCounter,
			unitPrice = price or 8194,
			quantity = qty,
			containsOwnerItem = false,
			numOwnerItems = 0,
			owners = { "Competitor" },
			totalNumberOfOwners = 1,
		}
		cum8310 = cum8310 + qty
	end
	local function addOwn(aid, qty)
		mockOwned[#mockOwned + 1] = { auctionID = aid, itemKey = { itemID = 8310 }, quantity = qty, buyoutAmount = 8194, status = 0 }
		own8310Expected[aid] = cum8310
		comm8310[#comm8310 + 1] = {
			auctionID = aid,
			unitPrice = 8194,
			quantity = qty,
			containsOwnerItem = true,
			numOwnerItems = qty,
			owners = { "player" },
			totalNumberOfOwners = 1,
		}
		cum8310 = cum8310 + qty
	end

	-- Interleave competitors + 15 own lots across >60 total lots (well beyond MAX_MARKET_RUNGS = 50)
	addComp(10); addComp(4)                                -- 14 ahead
	addOwn(83101, 1)                                       -- expected 14
	addOwn(83102, 3)                                       -- expected 15
	for _ = 1, 14 do addComp(2) end                        -- +28 -> 46 ahead (many competitor lots)
	addOwn(83103, 1)                                       -- expected 46
	for _ = 1, 13 do addComp(1) end                        -- +13 -> 60 ahead
	addOwn(83104, 3)                                       -- expected 60
	addOwn(83105, 3)                                       -- expected 63
	addOwn(83106, 3)                                       -- expected 66
	addOwn(83107, 3)                                       -- expected 69
	for _ = 1, 15 do addComp(1) end                        -- +15 -> 87 ahead
	addOwn(83108, 3)                                       -- expected 87
	addComp(1); addOwn(83109, 3)                           -- expected 91
	addOwn(83110, 3)                                       -- expected 94
	addComp(6); addOwn(83111, 3)                           -- expected 103
	addComp(4); addOwn(83112, 3)                           -- expected 110
	addComp(1); addOwn(83113, 3)                           -- expected 114
	addOwn(83114, 3)                                       -- expected 117
	addOwn(83115, 3)                                       -- expected 120 (>60 lots deep!)
	addComp(25, 8194)                                      -- trailing competitor at same price

	-- 2) Frontline own lot safe even with trailing same-price competitor; second own lot behind competitor is undercut
	mockOwned[#mockOwned + 1] = { auctionID = 83121, itemKey = { itemID = 8311 }, quantity = 2, buyoutAmount = 8194, status = 0 }
	mockOwned[#mockOwned + 1] = { auctionID = 83122, itemKey = { itemID = 8311 }, quantity = 3, buyoutAmount = 8194, status = 0 }
	mockCommResults[8311] = {
		{ auctionID = 83121, unitPrice = 8194, quantity = 2, containsOwnerItem = true, numOwnerItems = 2, owners = { "player" }, totalNumberOfOwners = 1 },
		{ auctionID = 950001, unitPrice = 8194, quantity = 20, containsOwnerItem = false, numOwnerItems = 0, owners = { "RivalBack" }, totalNumberOfOwners = 1 },
		{ auctionID = 83122, unitPrice = 8194, quantity = 3, containsOwnerItem = true, numOwnerItems = 3, owners = { "player" }, totalNumberOfOwners = 1 },
	}

	-- 3) owners={"player"} fallback when containsOwnerItem=false and numOwnerItems=0
	mockOwned[#mockOwned + 1] = { auctionID = 83131, itemKey = { itemID = 8312 }, quantity = 3, buyoutAmount = 5000, status = 0 }
	mockCommResults[8312] = {
		{ auctionID = 960001, unitPrice = 5000, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "RivalFront" }, totalNumberOfOwners = 1 },
		{ auctionID = 83131, unitPrice = 5000, quantity = 3, containsOwnerItem = false, numOwnerItems = 0, owners = { "player" }, totalNumberOfOwners = 1 },
		{ auctionID = 960002, unitPrice = 5000, quantity = 40, containsOwnerItem = false, numOwnerItems = 0, owners = { "RivalTail" }, totalNumberOfOwners = 1 },
	}

	-- 4) Own alt ahead of own lot in per-lot mode respects skipOwnAlts
	mockOwned[#mockOwned + 1] = { auctionID = 83142, itemKey = { itemID = 8313 }, quantity = 3, buyoutAmount = 2000, status = 0 }
	mockCommResults[8313] = {
		{ auctionID = 970001, unitPrice = 2000, quantity = 6, containsOwnerItem = false, numOwnerItems = 0, owners = { "AltBanker" }, totalNumberOfOwners = 1 },
		{ auctionID = 83142, unitPrice = 2000, quantity = 3, containsOwnerItem = true, numOwnerItems = 3, owners = { "player" }, totalNumberOfOwners = 1 },
	}

	mockCommResults[8310] = comm8310
	check(#comm8310 > 60, "6I setup has >60 commodity lots (got " .. tostring(#comm8310) .. ")")

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	local guard = 0
	while Engine.GetState().scanning and guard < 20 do
		guard = guard + 1
		local q = Engine.GetState().activeQuery
		Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", q.itemID)
	end

	check(st.scanning == false and st.scanStatus == "complete", "6I: Scan finished across all 4 items")
	for aid = 83101, 83115 do
		local r = st.rowsByAuctionID[aid]
		check(r ~= nil and r.status == "undercut" and r.itemsAhead == own8310Expected[aid],
			string.format("6I: Small Radiant Shard #%d expected itemsAhead=%d (got %s)",
				aid, own8310Expected[aid], tostring(r and r.itemsAhead)))
	end

	local rFront = st.rowsByAuctionID[83121]
	local rBack = st.rowsByAuctionID[83122]
	check(rFront.status == "safe" and rFront.itemsAhead == 0,
		"6I: Frontline own lot ahead of same-price competitor stays Safe with 0 ahead (got " .. tostring(rFront.status) .. "/" .. tostring(rFront.itemsAhead) .. ")")
	check(rBack.status == "undercut" and rBack.itemsAhead == 22,
		"6I: Trailing own lot behind own(2)+competitor(20) gets exact 22 ahead (got " .. tostring(rBack.itemsAhead) .. ")")

	local rOwnersOnly = st.rowsByAuctionID[83131]
	check(rOwnersOnly.status == "undercut" and rOwnersOnly.itemsAhead == 5,
		"6I: owners={'player'} lot stops at auctionID and reports 5 ahead ignoring trailing 40 (got " .. tostring(rOwnersOnly.itemsAhead) .. ")")

	local rAltMixed = st.rowsByAuctionID[83142]
	check(rAltMixed.status == "own_alt" and rAltMixed.itemsAhead == 6,
		"6I: Per-lot AltBanker ahead of player gives own_alt with 6 ahead")
	check(not rAltMixed.isActionable, "6I: skipOwnAlts=true keeps 83142 out of undercutQueue")
	Engine.SetOption("skipOwnAlts", false)
	check(rAltMixed.isActionable == true and rAltMixed.itemsAhead == 6,
		"6I: skipOwnAlts=false activates 83142 with exact 6 ahead")

	-- 5) Canceling 83101 (qty 1) updates downstream siblings deterministically by exact auctionID
	mockCanCancel[83101] = true
	check(Engine.RequestCancel(83101) == true, "6I: RequestCancel(83101) succeeds")
	Engine.HandleEvent("AUCTION_CANCELED", 83101)
	check(st.rowsByAuctionID[83102].itemsAhead == 14 and st.rowsByAuctionID[83115].itemsAhead == 119,
		string.format("6I: Canceling 83101 (qty 1) shifts 83102->14 (got %s) and 83115->119 (got %s)",
			tostring(st.rowsByAuctionID[83102].itemsAhead), tostring(st.rowsByAuctionID[83115].itemsAhead)))
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6J: Rapid Cancel Burst Debounce, Throttle Priority & Zero-Refresh Confirmed Cancels
---------------------------------------------------------------------------------------------------
do
	-- 1) >6s continuous rapid cancel burst (no AUCTION_CANCELED): 0 QueryOwnedAuctions during burst, 1 refresh 1.5s after last click
	resetMocks()
	simMono = 11000.0
	local st = Engine.GetState()
	mockItemKeyInfo[8401] = { itemName = "Burst Shard", isCommodity = true, quality = 3 }
	local comm8401 = {
		{ auctionID = 980001, unitPrice = 5000, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
	}
	for i = 1, 10 do
		local aid = 84100 + i
		mockOwned[i] = { auctionID = aid, itemKey = { itemID = 8401 }, quantity = 1, buyoutAmount = 5500, status = 0 }
		comm8401[#comm8401 + 1] = { auctionID = aid, unitPrice = 5500, quantity = 1, containsOwnerItem = true, numOwnerItems = 1, owners = { "player" }, totalNumberOfOwners = 1 }
		mockCanCancel[aid] = true
	end
	mockCommResults[8401] = comm8401
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 8401)
	check(st.scanning == false and #st.undercutQueue == 10, "6J-1a: 10 undercut auctions queued")

	local qBeforeBurst = ownedQueryCalls
	for i = 1, 10 do
		check(Engine.RequestCancel(84100 + i) == true, "6J-1b: Cancel click #" .. i .. " dispatched")
		if i < 10 then
			fireDueTimers(simMono + 0.7) -- 9 * 0.7 = 6.3s total burst (> 4.0s old cap, < 8.0s rollback)
		end
	end
	check(ownedQueryCalls == qBeforeBurst,
		"6J-1c: Zero QueryOwnedAuctions fired during 6.3s rapid cancel burst (got " .. tostring(ownedQueryCalls - qBeforeBurst) .. ")")
	fireDueTimers(simMono + 1.4)
	check(ownedQueryCalls == qBeforeBurst, "6J-1d: Refresh still waiting before 1.5s trailing idle completes")
	fireDueTimers(simMono + 0.15)
	check(ownedQueryCalls == qBeforeBurst + 1,
		"6J-1e: Single debounced QueryOwnedAuctions fires 1.5s after 10th click (got " .. tostring(ownedQueryCalls - qBeforeBurst) .. ")")

	-- 2) Confirmed cancels (AUCTION_CANCELED fires for each) -> 0 unnecessary post-cancel refreshes
	resetMocks()
	simMono = 11200.0
	st = Engine.GetState()
	mockItemKeyInfo[8402] = { itemName = "Fast Dust", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 84201, itemKey = { itemID = 8402 }, quantity = 2, buyoutAmount = 4000, status = 0 },
		{ auctionID = 84202, itemKey = { itemID = 8402 }, quantity = 2, buyoutAmount = 4000, status = 0 },
		{ auctionID = 84203, itemKey = { itemID = 8402 }, quantity = 2, buyoutAmount = 4000, status = 0 },
	}
	for i = 1, 3 do mockCanCancel[84200 + i] = true end
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	local qBeforeConf = ownedQueryCalls
	for i = 1, 3 do
		local aid = 84200 + i
		check(Engine.RequestCancel(aid) == true, "6J-2a: Confirmed cancel request " .. i)
		Engine.HandleEvent("AUCTION_CANCELED", aid)
	end
	check(st.postCancelRefreshTimer == nil, "6J-2b: Confirmed cancels cleared postCancelRefreshTimer")
	check(st.ownedStale == true, "6J-2c: ownedStale kept true for explicit StartScan")
	fireDueTimers(simMono + 3.0)
	check(ownedQueryCalls == qBeforeConf,
		"6J-2d: Zero QueryOwnedAuctions fired after confirmed cancels (got " .. tostring(ownedQueryCalls - qBeforeConf) .. ")")

	-- 3) Throttled click clears queued background RefreshOwned so cancel gets next throttle slot
	resetMocks()
	simMono = 11300.0
	st = Engine.GetState()
	mockItemKeyInfo[8403] = { itemName = "Throttle Bar", isCommodity = true, quality = 2 }
	mockOwned = {
		{ auctionID = 84301, itemKey = { itemID = 8403 }, quantity = 1, buyoutAmount = 6000, status = 0 },
		{ auctionID = 84302, itemKey = { itemID = 8403 }, quantity = 1, buyoutAmount = 6000, status = 0 },
	}
	mockCanCancel[84301] = true
	mockCanCancel[84302] = true
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(Engine.RequestCancel(84301) == true, "6J-3a: First cancel sets postCancelRefreshTimer")
	mockThrottleReady = false
	Engine.RefreshOwned(true)
	check(st.pendingOwnedRefresh == true and st.pendingPreserveScan == true, "6J-3b: Background RefreshOwned queued on throttle")
	local qBeforeThr = ownedQueryCalls
	local okThr, errThr = Engine.RequestCancel(84302)
	check(okThr == false and errThr == "throttled", "6J-3c: Cancel click while throttled returns throttled")
	check(st.pendingOwnedRefresh == false, "6J-3d: Cancel click cleared queued background RefreshOwned")
	mockThrottleReady = true
	Engine.HandleEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
	check(ownedQueryCalls == qBeforeThr, "6J-3e: THROTTLED_SYSTEM_READY did NOT steal slot for background refresh")
	check(Engine.RequestCancel(84302) == true, "6J-3f: Immediate retry of RequestCancel succeeds cleanly")

	-- 4) Unsolicited buyer-sale AUCTION_CANCELED mid-burst is deferred instead of querying immediately
	local qBeforeUnsolMid = ownedQueryCalls
	Engine.HandleEvent("AUCTION_CANCELED", 999999)
	check(ownedQueryCalls == qBeforeUnsolMid and st.postCancelRefreshTimer ~= nil,
		"6J-4: Unsolicited AUCTION_CANCELED mid-burst defers refresh instead of interrupting cancelling")

	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 6K: MM Open During Cancel Burst Coalesces UI Refreshes & Deduplicates Capture Scans
---------------------------------------------------------------------------------------------------
do
	local origLedgerDB = _G.MerchantMasterLedgerDB
	resetMocks()
	simMono = 12000.0
	local app = ns.app
	local Capture = ns.Analytics and ns.Analytics.Capture
	local Store = ns.Analytics and ns.Analytics.Store
	local Inv = ns.Analytics and ns.Analytics.Inventory
	local UI = ns.Analytics and ns.Analytics.UI
	Store.Init()
	check(app ~= nil and Capture ~= nil and Store ~= nil and Inv ~= nil and UI ~= nil,
		"6K-0: Host, Capture, Store, Inventory, and Analytics UI loaded")

	-- Track C_Timer.After delays via simMono clock during this block
	local origAfter = _G.C_Timer.After
	local afterQueue = {}
	_G.C_Timer.After = function(delay, cb)
		if type(cb) == "function" then
			afterQueue[#afterQueue + 1] = { delay = delay or 0, due = simMono + (delay or 0), cb = cb }
		end
	end
	local function advanceAfter(targetMono)
		simMono = targetMono
		local ran = 0
		local progressing = true
		while progressing do
			progressing = false
			for i = 1, #afterQueue do
				local t = afterQueue[i]
				if not t.done and t.due <= simMono then
					t.done = true
					ran = ran + 1
					progressing = true
					t.cb()
				end
			end
		end
		return ran
	end

	-- Re-hook Capture onto mocked ah.CancelAuction, and spy GetOwnedAuctionInfo / GetItemKeyInfo
	Capture.InstallHooks()
	local origGetOwnedInfo = ah.GetOwnedAuctionInfo
	local origGetKeyInfo = ah.GetItemKeyInfo
	local ownedInfoCalls, keyInfoCalls = 0, 0
	ah.GetOwnedAuctionInfo = function(idx)
		ownedInfoCalls = ownedInfoCalls + 1
		return origGetOwnedInfo(idx)
	end
	ah.GetItemKeyInfo = function(k)
		keyInfoCalls = keyInfoCalls + 1
		return origGetKeyInfo(k)
	end

	-- 1) OWNED_AUCTIONS_UPDATED scans GetOwnedAuctionInfo once per item (N, not 3*N) and skips repeat GetItemKeyInfo
	mockItemKeyInfo[8501] = { itemName = "Burst Elixir", isCommodity = true, quality = 2 }
	mockItemKeyInfo[8502] = { itemName = "Burst Potion", isCommodity = true, quality = 2 }
	mockOwned = {
		{ auctionID = 85101, itemKey = { itemID = 8501 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 85102, itemKey = { itemID = 8501 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 85103, itemKey = { itemID = 8501 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 85104, itemKey = { itemID = 8502 }, quantity = 2, buyoutAmount = 9000, status = 0 },
		{ auctionID = 85105, itemKey = { itemID = 8502 }, quantity = 2, buyoutAmount = 9000, status = 0 },
	}
	for i = 1, 5 do mockCanCancel[85100 + i] = true end
	Capture.OnEvent(Capture.frame, "OWNED_AUCTIONS_UPDATED")
	check(ownedInfoCalls == #mockOwned,
		"6K-1a: OWNED_AUCTIONS_UPDATED reads GetOwnedAuctionInfo once per row (expected " .. #mockOwned .. ", got " .. tostring(ownedInfoCalls) .. ")")
	check(keyInfoCalls == 2,
		"6K-1b: First OWNED_AUCTIONS_UPDATED calls GetItemKeyInfo only once per unique itemID (expected 2, got " .. tostring(keyInfoCalls) .. ")")

	ownedInfoCalls, keyInfoCalls = 0, 0
	Capture.OnEvent(Capture.frame, "OWNED_AUCTIONS_UPDATED")
	check(ownedInfoCalls == #mockOwned,
		"6K-1c: Second OWNED_AUCTIONS_UPDATED reads GetOwnedAuctionInfo once per row (got " .. tostring(ownedInfoCalls) .. ")")
	check(keyInfoCalls == 0,
		"6K-1d: Repeat OWNED_AUCTIONS_UPDATED skips GetItemKeyInfo for already-indexed itemIDs (expected 0, got " .. tostring(keyInfoCalls) .. ")")

	-- 2) Store.PruneMissingLots writes 0 DB.basisEvents when pruned == 0
	local char = Store.CurrentCharAndEcon()
	local ldb = _G.MerchantMasterLedgerDB
	local basisBefore = #(ldb.basisEvents or {})
	local pruned = Store.PruneMissingLots(char, { [85101] = true }, { [8501] = 5 })
	check(pruned == 0 and #(ldb.basisEvents or {}) == basisBefore,
		"6K-2: Store.PruneMissingLots appends 0 basisEvents on no-op prune (pruned=" .. tostring(pruned) .. ")")

	-- 3) 5-cancel burst with MM open on stock_book: 0 refreshes during burst, 1 coalesced after 1.5s settle
	local origRefresh = app.refresh
	local origTab = app.activeTab
	local origMinimized = app._minimized
	local wasShown = app.panel:IsShown()
	local refreshCount = 0
	app.refresh = function(...)
		refreshCount = refreshCount + 1
	end
	app._minimized = false
	app.panel:Show()
	app.activeTab = "stock_book"
	app.refreshScheduled = false
	app._cancelRefreshSeq = 0
	afterQueue = {}
	refreshCount = 0

	local daysBefore = 0
	local dayKey = Store.DayKey()
	local dayBucket = ldb.days and ldb.days[dayKey]
	for _, r in ipairs((dayBucket and dayBucket.r) or {}) do
		if r.type == "AH_CANCEL" then daysBefore = daysBefore + 1 end
	end

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	for i = 1, 5 do
		local aid = 85100 + i
		simMono = simMono + 0.1
		local ok = Engine.RequestCancel(aid)
		check(ok == true, "6K-3a: Burst RequestCancel #" .. i .. " succeeds")
		-- Simulated server confirmation
		table.remove(mockOwned, 1)
		Engine.HandleEvent("AUCTION_CANCELED", aid)
		Capture.OnEvent(Capture.frame, "AUCTION_CANCELED", aid)
	end
	check(refreshCount == 0,
		"6K-3b: MM open on stock_book performs 0 full refreshes mid-burst (got " .. tostring(refreshCount) .. ")")
	local snapCheck = ldb and ldb.ownedAuctions and ldb.ownedAuctions[char] or nil
	check(snapCheck and (not snapCheck.active or (snapCheck.active[8501] or 0) == 0),
		"6K-3c: Inventory ownedAuctions active stock decremented immediately during cancel burst")
	local daysAfter = 0
	dayBucket = ldb.days and ldb.days[dayKey]
	for _, r in ipairs((dayBucket and dayBucket.r) or {}) do
		if r.type == "AH_CANCEL" then daysAfter = daysAfter + 1 end
	end
	check(daysAfter == daysBefore + 5,
		"6K-3d: All 5 AH_CANCEL ledger rows recorded synchronously (delta=" .. tostring(daysAfter - daysBefore) .. ")")

	-- Before 1.5s settles (~1.0s), refreshCount is still 0; after 1.5s quiet, exactly 1 refresh runs
	advanceAfter(simMono + 0.8)
	check(refreshCount == 0,
		"6K-3e: Still 0 refreshes before 1.5s cancel quiet window elapses (got " .. tostring(refreshCount) .. ")")
	advanceAfter(simMono + 1.6)
	check(refreshCount == 1,
		"6K-3f: Exactly 1 coalesced MM refresh runs once cancel burst settles (got " .. tostring(refreshCount) .. ")")

	-- 4) Analytics tab open during cancel schedules UI.ScheduleRefresh with 1.5s delay (not 0.5s)
	afterQueue = {}
	app.activeTab = "an_overview"
	app.noteAuctionCancelActivity()
	UI.ScheduleRefresh()
	local maxDelay = 0
	for _, t in ipairs(afterQueue) do
		if t.delay > maxDelay then maxDelay = t.delay end
	end
	check(maxDelay >= 1.5,
		"6K-4: Analytics UI.ScheduleRefresh uses >= 1.5s delay while cancelling (got " .. tostring(maxDelay) .. ")")

	-- Restore Test 6K state cleanly
	ah.GetOwnedAuctionInfo = origGetOwnedInfo
	ah.GetItemKeyInfo = origGetKeyInfo
	_G.C_Timer.After = origAfter
	app.refresh = origRefresh
	app.activeTab = origTab
	app._minimized = origMinimized
	app._lastAuctionCancelAt = nil
	app._cancelRefreshSeq = 0
	app.refreshScheduled = false
	if not wasShown then app.panel:Hide() end
	Engine.OnAuctionHouseClosed()
	_G.MerchantMasterLedgerDB = origLedgerDB
	Store.Init()
end

---------------------------------------------------------------------------------------------------
-- Test 7: Lua 5.1 Bytecode Local (<= 180/200) & Upvalue (<= 52/60) Audit
---------------------------------------------------------------------------------------------------
local function inspectLua51Bytecode(path)
	local fn, err = loadfile(path)
	check(fn ~= nil, "loadfile for bytecode check failed: " .. tostring(err))
	local bin = string.dump(fn)
	check(bin:sub(1, 4) == "\27Lua" and bin:byte(5) == 0x51, "Expected Lua 5.1 bytecode dump")

	local endian = bin:byte(7) -- 1 = little endian
	local intSize = bin:byte(8)
	local sizeTSize = bin:byte(9)
	local instrSize = bin:byte(10)
	local numSize = bin:byte(11)
	local pos = 13

	local function readUInt(nBytes)
		local val = 0
		if endian == 1 then
			for i = nBytes - 1, 0, -1 do
				val = val * 256 + bin:byte(pos + i)
			end
		else
			for i = 0, nBytes - 1 do
				val = val * 256 + bin:byte(pos + i)
			end
		end
		pos = pos + nBytes
		return val
	end

	local function skipString()
		local len = readUInt(sizeTSize)
		if len > 0 then pos = pos + len end
	end

	local maxLocals = 0
	local maxStack = 0
	local maxUpvalues = 0
	local protoCount = 0
	local setGlobalCount = 0

	local function walkProto()
		protoCount = protoCount + 1
		skipString() -- source
		readUInt(intSize) -- linedefined
		readUInt(intSize) -- lastlinedefined
		local nups = bin:byte(pos); pos = pos + 1
		local numparams = bin:byte(pos); pos = pos + 1
		local isVararg = bin:byte(pos); pos = pos + 1
		local maxstacksize = bin:byte(pos); pos = pos + 1
		if nups > maxUpvalues then maxUpvalues = nups end
		if maxstacksize > maxStack then maxStack = maxstacksize end

		-- code
		local nCode = readUInt(intSize)
		for _ = 1, nCode do
			local ins = readUInt(instrSize)
			if (ins % 64) == 7 then -- OP_SETGLOBAL
				setGlobalCount = setGlobalCount + 1
			end
		end

		-- constants
		local nConst = readUInt(intSize)
		for _ = 1, nConst do
			local t = bin:byte(pos); pos = pos + 1
			if t == 1 then
				pos = pos + 1
			elseif t == 3 then
				pos = pos + numSize
			elseif t == 4 then
				skipString()
			end
		end

		-- nested protos
		local nProtos = readUInt(intSize)
		for _ = 1, nProtos do
			walkProto()
		end

		-- lineinfo
		local nLines = readUInt(intSize)
		pos = pos + nLines * intSize

		-- locvars: compute exact peak simultaneous active locals across bytecode PCs
		local nLocs = readUInt(intSize)
		local intervals = {}
		for i = 1, nLocs do
			skipString()
			local spc = readUInt(intSize)
			local epc = readUInt(intSize)
			intervals[i] = { spc, epc }
		end
		local peakHere = numparams
		for i = 1, nLocs do
			local pc = intervals[i][1]
			local active = 0
			for j = 1, nLocs do
				if intervals[j][1] <= pc and pc < intervals[j][2] then
					active = active + 1
				end
			end
			if active > peakHere then peakHere = active end
		end
		if peakHere > maxLocals then maxLocals = peakHere end

		-- upvalue names
		local nUpsNames = readUInt(intSize)
		for _ = 1, nUpsNames do
			skipString()
		end
	end

	walkProto()
	return maxLocals, maxUpvalues, maxStack, protoCount, setGlobalCount
end

---------------------------------------------------------------------------------------------------
-- Test 6L: Phase-1 P0 Regression Contracts (AH-011, AH-013)
---------------------------------------------------------------------------------------------------
do
	resetMocks()
	simMono = 13000.0
	local st = Engine.GetState()
	mockItemKeyInfo[8501] = { itemName = "P0 Cancel Herb", isCommodity = true, quality = 1 }
	mockOwned = {
		{ auctionID = 85001, itemKey = { itemID = 8501 }, quantity = 5, buyoutAmount = 4000, status = 0 },
		{ auctionID = 85002, itemKey = { itemID = 8501 }, quantity = 5, buyoutAmount = 4200, status = 0 },
	}
	mockCanCancel[85001] = true
	mockCanCancel[85002] = true
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")

	-- AH-011b: eventFrame registers AUCTION_HOUSE_CLOSED & AUCTION_HOUSE_AUCTION_CREATED while active
	check(Engine.eventFrame._events["AUCTION_HOUSE_CLOSED"] == true
		and Engine.eventFrame._events["AUCTION_HOUSE_AUCTION_CREATED"] == true,
		"AH-011: eventFrame registers AUCTION_HOUSE_CLOSED and AUCTION_HOUSE_AUCTION_CREATED while active")

	-- AH-011a: Broad non-cancel UI errors and >1.5s late errors do NOT roll back pendingCancel
	check(Engine.RequestCancel(85001) == true and st.pendingCancel[85001] ~= nil, "AH-011: 85001 pendingCancel armed")
	check(Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "You don't have enough gold for repairs.") == false
		and st.pendingCancel[85001] ~= nil,
		"AH-011: Broad 'gold' non-cancel error does NOT roll back pendingCancel")
	check(Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "Cannot cancel buff while mounted.") == false
		and st.pendingCancel[85001] ~= nil,
		"AH-011: Broad 'cancel' non-auction error does NOT roll back pendingCancel")
	simMono = simMono + 2.0 -- past 1.5s cancel error window
	check(Engine.HandleEvent("UI_ERROR_MESSAGE", 1, "Failed to cancel auction 85001") == false
		and st.pendingCancel[85001] ~= nil,
		"AH-011: Cancel error arriving >1.5s after lastCancelAttemptAt does NOT roll back pendingCancel")

	-- AH-011c: 1.5s POST_CANCEL_REFRESH_SEC resolves stillLiveRow in ONE roundtrip (>= 1.4s threshold)
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.pendingCancel[85001] == nil and st.rowsByAuctionID[85001].pendingCancel == false,
		"AH-011: Still-live auction clears pendingCancel at >=1.4s on first 1.5s post-cancel refresh")

	-- AH-011d: Immediate THROTTLED_MESSAGE_DROPPED (<=0.75s) outside scans rolls back pendingCancel; late (>0.75s) preserves it
	check(Engine.RequestCancel(85001) == true and st.pendingCancel[85001] ~= nil, "AH-011: Re-cancel 85001 for throttle-drop test")
	simMono = simMono + 0.25
	check(Engine.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") == true
		and st.pendingCancel[85001] == nil,
		"AH-011: Immediate THROTTLED_MESSAGE_DROPPED (<=0.75s) outside scans rolls back pendingCancel")
	check(Engine.RequestCancel(85001) == true and st.pendingCancel[85001] ~= nil, "AH-011: Cancel 85001 for late throttle-drop test")
	simMono = simMono + 1.0
	check(Engine.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") == false
		and st.pendingCancel[85001] ~= nil,
		"AH-011: Late THROTTLED_MESSAGE_DROPPED (>0.75s) preserves pendingCancel")
	Engine.HandleEvent("AUCTION_CANCELED", 85001)

	-- AH-011e: Throttled RequestCancel does not bump lastCancelAttemptAt
	local prevAttemptAt = st.lastCancelAttemptAt
	simMono = simMono + 5.0
	mockThrottleReady = false
	local okThrP0, errThrP0 = Engine.RequestCancel(85002)
	check(okThrP0 == false and errThrP0 == "throttled" and st.lastCancelAttemptAt == prevAttemptAt,
		"AH-011: Throttled RequestCancel does not falsely bump lastCancelAttemptAt")
	mockThrottleReady = true

	-- AH-013: Editing searchBox / filter chip clears hoverFreezeActive in 1-Click mode
	Engine.SetOption("oneClickRowCancel", true)
	Tab.SelectTab()
	Tab.SetSubTab("auctions")
	Tab.Render()
	local r1 = Tab.auctionsRows[1]
	check(r1 and r1:IsShown(), "AH-013 setup: overview row 1 shown")
	local origMO = Tab.auctionsArea.IsMouseOver
	Tab.auctionsArea.IsMouseOver = function() return true end
	r1:GetScript("OnEnter")(r1)
	Tab.searchBox:SetText("P0")
	local onTxt = Tab.searchBox:GetScript("OnTextChanged")
	if onTxt then onTxt(Tab.searchBox) end
	check(Tab.auctionsRows[1] ~= nil, "AH-013: searchBox OnTextChanged clears hoverFreezeActive cleanly")
	-- Re-arm freeze and click filter chip -> must clear hoverFreezeActive so filtered empty/non-empty list paints live
	r1:GetScript("OnEnter")(r1)
	local soldChip = nil
	for _, fc in ipairs(Tab.filterChips or {}) do
		if fc._filterKey == "sold" then soldChip = fc break end
	end
	if soldChip then soldChip:Click("LeftButton") end
	Tab.Render()
	check(not Tab.auctionsRows[1]:IsShown(), "AH-013: Clicking Sold filter chip while hovered clears hoverFreezeActive and updates rows")
	Tab.auctionsArea.IsMouseOver = origMO
	Tab.searchBox:SetText("")
	if onTxt then onTxt(Tab.searchBox) end
	Engine.SetFilter("all")

	Engine.OnAuctionHouseClosed()
	check(Engine.eventFrame._events["AUCTION_HOUSE_CLOSED"] == true
		and Engine.eventFrame._events["AUCTION_HOUSE_AUCTION_CREATED"] == nil,
		"AH-011: OnAuctionHouseClosed keeps AUCTION_HOUSE_CLOSED permanently registered and unregisters AUCTION_HOUSE_AUCTION_CREATED")
end

---------------------------------------------------------------------------------------------------
-- Test 8: Phase-2 AH-027 (Async Info Coalescing, Metadata Cache, Incremental Cancel, Cursor Queue)
---------------------------------------------------------------------------------------------------
resetMocks()
do
	simMono = 12000.0
	local st = Engine.GetState()
	mockOwned = {
		{ auctionID = 86101, itemKey = { itemID = 86001 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 86102, itemKey = { itemID = 86001 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 86103, itemKey = { itemID = 86001 }, quantity = 5, buyoutAmount = 5000, status = 0 },
		{ auctionID = 86104, itemKey = { itemID = 86002 }, quantity = 2, buyoutAmount = 8000, status = 0 },
		{ auctionID = 86105, itemKey = { itemID = 86003 }, quantity = 1, buyoutAmount = 9000, status = 0 },
		{ auctionID = 86106, itemKey = { itemID = 86004 }, quantity = 1, buyoutAmount = 4000, status = 0 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	-- Cancel 86101 so 86001 has rows in BOTH ownedRows and canceledRows (and canceledByItemID)
	check(Engine.RequestCancel(86101) == true, "AH-027 setup: cancel 86101")
	Engine.HandleEvent("AUCTION_CANCELED", 86101)
	check(#st.canceledRows == 1 and st.canceledRows[1].auctionID == 86101, "AH-027 setup: 86101 in canceledRows")

	-- Defer C_Timer.After so we can verify burst coalescing across ITEM_KEY_ITEM_INFO_RECEIVED + OWNED_AUCTION_BIDDER_INFO_RECEIVED
	local deferredAfter = {}
	local origAfter = _G.C_Timer.After
	_G.C_Timer.After = function(_, cb) deferredAfter[#deferredAfter + 1] = cb end
	local origGetKeyInfo = ah.GetItemKeyInfo
	local keyInfoCalls = {}
	ah.GetItemKeyInfo = function(k)
		local iid = type(k) == "table" and k.itemID or 0
		keyInfoCalls[iid] = (keyInfoCalls[iid] or 0) + 1
		return origGetKeyInfo(k)
	end
	local listenerCalls = 0
	local function countListener() listenerCalls = listenerCalls + 1 end
	Engine.RegisterListener(countListener)

	-- Unrelated itemID must reject in O(1) without touching GetItemKeyInfo or scheduling notifications
	check(Engine.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 99999) == false,
		"AH-027: Unrelated ITEM_KEY_ITEM_INFO_RECEIVED rejects cleanly")
	check((keyInfoCalls[99999] or 0) == 0 and #deferredAfter == 0 and listenerCalls == 0,
		"AH-027: Unrelated ITEM_KEY_ITEM_INFO_RECEIVED performs 0 metadata lookups and 0 notifies")

	-- Burst of 3 item-info events + 1 bidder-info event in the same frame coalesces to 1 deferred rebuild/notify
	mockItemKeyInfo[86001] = { itemName = "Coalesced Herb", isCommodity = true, quality = 2, iconFileID = 134410 }
	mockItemKeyInfo[86002] = { itemName = "Coalesced Ore", isCommodity = true, quality = 2, iconFileID = 134411 }
	mockItemKeyInfo[86003] = { itemName = "Coalesced Gem", isCommodity = true, quality = 3, iconFileID = 134412 }
	check(Engine.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 86001) == true, "AH-027: 86001 resolved")
	check(Engine.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 86002) == true, "AH-027: 86002 resolved")
	check(Engine.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 86003) == true, "AH-027: 86003 resolved")
	check(Engine.HandleEvent("OWNED_AUCTION_BIDDER_INFO_RECEIVED", 86105, "BurstBidder") == true,
		"AH-027: 86105 bidder info received")
	check(keyInfoCalls[86001] == 1,
		"AH-027: Duplicate owned+canceled rows for 86001 resolve metadata ONCE (got " .. tostring(keyInfoCalls[86001]) .. ")")
	check(st.viewsDirty == true and #deferredAfter == 1 and listenerCalls == 0,
		"AH-027: 4 async events in one frame coalesce into 1 scheduled flushNotify (scheduled=" .. tostring(#deferredAfter) .. ")")

	-- Drain the single coalesced flushNotify timer
	for i = 1, #deferredAfter do deferredAfter[i]() end
	deferredAfter = {}
	check(st.viewsDirty == false and listenerCalls == 1,
		"AH-027: Single flushNotify clears viewsDirty and notifies once (calls=" .. tostring(listenerCalls) .. ")")
	check(st.rowsByAuctionID[86102].name == "Coalesced Herb"
		and st.rowsByAuctionID[86103].name == "Coalesced Herb"
		and st.canceledByAuctionID[86101].name == "Coalesced Herb",
		"AH-027: Coalesced item info updates all owned + canceled rows for 86001")
	check(st.rowsByAuctionID[86105].hasBid == true and st.counts.hasBid == 1,
		"AH-027: Coalesced bidder info updates hasBid counts in single rebuildDerivedViews")

	Engine.UnregisterListener(countListener)
	ah.GetItemKeyInfo = origGetKeyInfo
	_G.C_Timer.After = origAfter

	-- AH-027b: Tail-append canceledRows + reverse-read ordering + incremental group/filter updates during cancel burst
	check(Engine.RequestCancel(86102) == true, "AH-027: Cancel 86102")
	Engine.HandleEvent("AUCTION_CANCELED", 86102)
	check(Engine.RequestCancel(86103) == true, "AH-027: Cancel 86103 (last open row for 86001)")
	Engine.HandleEvent("AUCTION_CANCELED", 86103)
	check(#st.canceledRows == 3 and st.canceledRows[1].auctionID == 86101 and st.canceledRows[3].auctionID == 86103,
		"AH-027: canceledRows uses O(1) tail-append (oldest at [1], newest at [#])")
	Engine.SetFilter("canceled")
	check(#st.filteredRows == 3 and st.filteredRows[1].auctionID == 86103 and st.filteredRows[3].auctionID == 86101,
		"AH-027: filteredRows reads canceledRows in reverse (newest-first)")
	-- Verify incremental group update moved 86001 to canceled-only group (openCount=0, canceledCount=3, sortRank=5)
	local grp86001 = st.itemGroupByID[86001]
	check(grp86001 ~= nil and grp86001.openCount == 0 and grp86001.canceledCount == 3 and grp86001.sortRank == 5
		and grp86001.primaryAuctionID == 86103,
		"AH-027: Incremental updateSingleItemGroup tracks canceled-only group with newest primaryAuctionID")
	-- Cancel one more row while filter=='canceled' -> incrementally inserted at index 1 of filteredRows!
	check(Engine.RequestCancel(86104) == true, "AH-027: Cancel 86104 while filtered to canceled")
	Engine.HandleEvent("AUCTION_CANCELED", 86104)
	check(#st.filteredRows == 4 and st.filteredRows[1].auctionID == 86104 and st.filteredRows[4].auctionID == 86101,
		"AH-027: Incremental cancel-burst insert places newest canceled row at filteredRows[1]")

	-- AH-027c: scanQueue O(1) head cursor across dispatch, PromoteItemKey, PauseScan, resume, and full drain
	Engine.SetFilter("all")
	mockItemKeyInfo[86011] = { itemName = "Cursor A", isCommodity = true }
	mockItemKeyInfo[86012] = { itemName = "Cursor B", isCommodity = true }
	mockItemKeyInfo[86013] = { itemName = "Cursor C", isCommodity = true }
	mockItemKeyInfo[86014] = { itemName = "Cursor D", isCommodity = true }
	mockOwned = {
		{ auctionID = 86201, itemKey = { itemID = 86011 }, quantity = 1, buyoutAmount = 40000, status = 0 },
		{ auctionID = 86202, itemKey = { itemID = 86012 }, quantity = 1, buyoutAmount = 30000, status = 0 },
		{ auctionID = 86203, itemKey = { itemID = 86013 }, quantity = 1, buyoutAmount = 20000, status = 0 },
		{ auctionID = 86204, itemKey = { itemID = 86014 }, quantity = 1, buyoutAmount = 10000, status = 0 },
	}
	for _, id in ipairs({ 86011, 86012, 86013, 86014 }) do
		mockCommResults[id] = { { unitPrice = 10000, quantity = 1, containsOwnerItem = true, numOwnerItems = 1, owners = { "player" }, totalNumberOfOwners = 1 } }
	end
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.SelectAuction(86201)
	check(Engine.StartScan() == true, "AH-027: StartScan with 4 queued items")
	check(st.scanQueueHead == 2 and st.scanQueueTail == 4 and st.scanQueue[1] == nil,
		"AH-027: First dispatch advances scanQueueHead=2 without shifting array")
	local tailSig = st.rowsByAuctionID[86204].queryKeySig
	check(Engine.PromoteItemKey(tailSig) == true and st.scanQueue[st.scanQueueHead].itemID == 86014,
		"AH-027: PromoteItemKey moves item to scanQueue[scanQueueHead]")
	check(Engine.PauseScan() == true and st.scanQueueHead == 1 and st.scanQueue[1].itemID == 86011,
		"AH-027: PauseScan re-queues active query at scanQueueHead=1 in O(1)")
	check(Engine.StartScan() == true and st.activeQuery.itemID == 86011 and st.scanQueueHead == 2,
		"AH-027: Resume StartScan pops paused query first")
	-- Drain remaining 4 queries
	for _ = 1, 4 do
		if st.activeQuery then
			Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", st.activeQuery.itemID)
		end
	end
	check(st.scanning == false and st.scanQueueHead == 1 and st.scanQueueTail == 0,
		"AH-027: Completed scan resets scanQueueHead=1 and scanQueueTail=0 cleanly")
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 15: Phase 3 AH-040 & AH-047 Regressions
---------------------------------------------------------------------------------------------------
do
	-- AH-040a: >50 cheaper non-matching variants do NOT falsely mark equipment 'safe';
	-- not-foundOwn <= myBuyout catches tied-price competitor; truncated 0-match marks 'ambiguous'.
	resetMocks()
	mockClassIDs[87001] = 2
	mockItemKeyInfo[87001] = { itemName = "Phase3 Variant Blade", isCommodity = false, isEquipment = true }
	local kVarA = { itemID = 87001, itemLevel = 55, itemSuffix = 10, battlePetSpeciesID = 0 }
	local kVarB = { itemID = 87001, itemLevel = 45, itemSuffix = 20, battlePetSpeciesID = 0 }
	local kVarC = { itemID = 87001, itemLevel = 60, itemSuffix = 30, battlePetSpeciesID = 0 }
	local kBase87 = { itemID = 87001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	mockOwned = {
		{ auctionID = 87101, itemKey = kVarA, quantity = 1, buyoutAmount = 70000, status = 0 }, -- undercut behind 60 kVarB rows
		{ auctionID = 87102, itemKey = kVarC, quantity = 1, buyoutAmount = 80000, status = 0 }, -- not foundOwn, tied-price external at 80000
	}
	local list87 = {}
	for i = 1, 60 do
		list87[#list87 + 1] = { auctionID = 87500 + i, itemKey = kVarB, buyoutAmount = 10000 + i * 100, quantity = 1, containsOwnerItem = false, owners = { "OtherVar" }, totalNumberOfOwners = 1 }
	end
	list87[#list87 + 1] = { auctionID = 87601, itemKey = kVarA, buyoutAmount = 65000, quantity = 1, containsOwnerItem = false, owners = { "RivalA" }, totalNumberOfOwners = 1 }
	list87[#list87 + 1] = { auctionID = 87101, itemKey = kVarA, buyoutAmount = 70000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 }
	list87[#list87 + 1] = { auctionID = 87602, itemKey = kVarC, buyoutAmount = 80000, quantity = 1, containsOwnerItem = false, owners = { "RivalC" }, totalNumberOfOwners = 1 }
	mockItemResults[makeKeySig(kBase87)] = list87
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", kBase87)
	local st87 = Engine.GetState()
	check(st87.rowsByAuctionID[87101].status == "undercut" and st87.rowsByAuctionID[87101].minPrice == 65000,
		"AH-040a: Equipment undercut behind 60 cheaper non-matching variants is caught (not falsely safe)")
	check(st87.rowsByAuctionID[87102].status == "undercut" and st87.rowsByAuctionID[87102].truncatedFallback == true and st87.rowsByAuctionID[87102].minPrice == 80000,
		"AH-040a: not-foundOwn truncation with external minPrice == myBuyout marks undercut")

	-- Truncated with 0 matching rungs -> 'ambiguous' (not 'safe')
	resetMocks()
	mockClassIDs[87002] = 2
	mockItemKeyInfo[87002] = { itemName = "Truncated Blade", isCommodity = false, isEquipment = true }
	local kNeed = { itemID = 87002, itemLevel = 60, itemSuffix = 77, battlePetSpeciesID = 0 }
	local kJunk = { itemID = 87002, itemLevel = 40, itemSuffix = 11, battlePetSpeciesID = 0 }
	local kBase872 = { itemID = 87002, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	mockOwned = { { auctionID = 87201, itemKey = kNeed, quantity = 1, buyoutAmount = 90000, status = 0 } }
	local junkList = {}
	for i = 1, 50 do
		junkList[i] = { auctionID = 87700 + i, itemKey = kJunk, buyoutAmount = 10000 + i * 100, quantity = 1, containsOwnerItem = false, owners = { "Junk" }, totalNumberOfOwners = 1 }
	end
	mockItemResults[makeKeySig(kBase872)] = junkList
	local origHasFullItem = ah.HasFullItemSearchResults
	ah.HasFullItemSearchResults = function() return false end
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", kBase872)
	ah.HasFullItemSearchResults = origHasFullItem
	local rowAmb = Engine.GetState().rowsByAuctionID[87201]
	check(rowAmb.status == "ambiguous" and rowAmb.statusLabel == "Ambiguous" and rowAmb.truncatedFallback == true,
		"AH-040a: Truncated non-commodity query with 0 matching variant rungs marks 'ambiguous' (got " .. tostring(rowAmb.status) .. ")")

	-- AH-040b: evaluateCommodityRungsForRow itemsAhead when not foundOwn (both hasLotIDs=false and truncated hasLotIDs=true)
	resetMocks()
	mockItemKeyInfo[87003] = { itemName = "Aggregated Herb", isCommodity = true }
	mockItemKeyInfo[87004] = { itemName = "Truncated Lot Herb", isCommodity = true }
	mockOwned = {
		{ auctionID = 87301, itemKey = { itemID = 87003 }, quantity = 10, buyoutAmount = 1000, status = 0 },
		{ auctionID = 87302, itemKey = { itemID = 87004 }, quantity = 10, buyoutAmount = 1000, status = 0 },
	}
	-- Aggregated tiers (no auctionIDs): cheaper self (5) + cheaper own_alt (7) + tied partial external (25 total, 10 self -> 15 non-self) => 5+7+15 = 27
	mockCommResults[87003] = {
		{ unitPrice = 900, quantity = 5, containsOwnerItem = true, numOwnerItems = 5, owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 950, quantity = 7, containsOwnerItem = false, numOwnerItems = 0, owners = { "AltBanker" }, totalNumberOfOwners = 1 },
		{ unitPrice = 1000, quantity = 25, containsOwnerItem = true, numOwnerItems = 10, owners = {}, totalNumberOfOwners = 2 },
	}
	-- Truncated lot-ID list (hasLotIDs=true, own auctionID 87302 NOT found): cheaper self (4) + tied self lot (10) + tied external lot (6) => 4+6 = 10 (NOT 20!)
	mockCommResults[87004] = {
		{ auctionID = 87901, unitPrice = 950, quantity = 4, containsOwnerItem = true, numOwnerItems = 4, owners = { "player" }, totalNumberOfOwners = 1 },
		{ auctionID = 87902, unitPrice = 1000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
		{ auctionID = 87903, unitPrice = 1000, quantity = 6, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	for _ = 1, 2 do
		local q = Engine.GetState().activeQuery
		if q then Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", q.itemID) end
	end
	local stB = Engine.GetState()
	check(stB.rowsByAuctionID[87301].status == "undercut" and stB.rowsByAuctionID[87301].itemsAhead == 27,
		"AH-040b: hasLotIDs=false sums cheaper self/alt + tied non-self (expected 27, got " .. tostring(stB.rowsByAuctionID[87301].itemsAhead) .. ")")
	check(stB.rowsByAuctionID[87302].status == "undercut" and stB.rowsByAuctionID[87302].itemsAhead == 10 and stB.rowsByAuctionID[87302].truncatedFallback == true,
		"AH-040b: truncated hasLotIDs=true excludes tied self numOwnerItems (expected 10, got " .. tostring(stB.rowsByAuctionID[87302].itemsAhead) .. ")")

	-- AH-040c + UI-048 lockstep: multi-seller truncated tier cannot hide competitor as own_alt_est unless alts cover totalOwners & nonSelfQty
	resetMocks()
	mockItemKeyInfo[87005] = { itemName = "MultiSeller Dust", isCommodity = true }
	mockItemKeyInfo[87006] = { itemName = "CoveredAlts Dust", isCommodity = true }
	_G.MerchantMasterLedgerDB.lots["Normal-Horde-Forever-AltBanker"] = {
		[87005] = { { itemID = 87005, postedAt = simWall - 60, qty = 5, unit = 900 } },
		[87006] = { { itemID = 87006, postedAt = simWall - 60, qty = 10, unit = 900 } },
	}
	_G.MerchantMasterLedgerDB.lots["Normal-Horde-Forever-AltCrafter"] = {
		[87006] = { { itemID = 87006, postedAt = simWall - 60, qty = 20, unit = 900 } },
	}
	mockOwned = {
		{ auctionID = 87401, itemKey = { itemID = 87005 }, quantity = 10, buyoutAmount = 1000, status = 0 },
		{ auctionID = 87402, itemKey = { itemID = 87006 }, quantity = 10, buyoutAmount = 1000, status = 0 },
	}
	mockCommResults[87005] = {
		{ unitPrice = 900, quantity = 500, containsOwnerItem = false, numOwnerItems = 0, owners = {}, totalNumberOfOwners = 5 },
		{ unitPrice = 1000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	mockCommResults[87006] = {
		{ unitPrice = 900, quantity = 30, containsOwnerItem = false, numOwnerItems = 0, owners = {}, totalNumberOfOwners = 2 },
		{ unitPrice = 1000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	for _ = 1, 2 do
		local q = Engine.GetState().activeQuery
		if q then Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", q.itemID) end
	end
	local stC = Engine.GetState()
	check(stC.rowsByAuctionID[87401].status == "undercut",
		"AH-040c/UI-048: Truncated 5-seller tier (qty=500, 1 alt has 5) is external undercut, NOT own_alt_est")
	check(stC.rowsByAuctionID[87402].status == "own_alt_est",
		"AH-040c/UI-048: Truncated 2-seller tier covered by 2 alts (10+20=30) classifies as own_alt_est")

	-- AH-040d: getCachedPricesBucket never falls back to root flat db.ahPrices when active economy bucket is missing
	resetMocks()
	local origDet87 = ns.DetectActiveEconomy
	ns.DetectActiveEconomy = function() return "Missing-Econ" end
	_G.MerchantMasterDB.ahPrices = { [87007] = 500 } -- flat root leak
	mockItemKeyInfo[87007] = { itemName = "CrossEcon Herb", isCommodity = true }
	mockOwned = { { auctionID = 87501, itemKey = { itemID = 87007 }, quantity = 5, buyoutAmount = 2000, status = 0 } }
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	ns.DetectActiveEconomy = origDet87
	local rowEcon = Engine.GetState().rowsByAuctionID[87501]
	check(rowEcon.cachedMinPrice == nil and rowEcon.triageStatus == "unknown",
		"AH-040d: Missing economy bucket in db.ahPrices does NOT leak flat root prices")

	-- AH-047: Market Depth headers, OnSizeChanged resize, raised depthBar alpha, tooltips, mCancelBtn caution styling,
	-- and 7d History flat-bar mid-height (9px), distributed bar spacing, tooltips, headers, and historyScrollOffset
	resetMocks()
	mockItemKeyInfo[87008] = { itemName = "Chart Test Herb", isCommodity = true }
	mockOwned = {
		{ auctionID = 87601, itemKey = { itemID = 87008 }, quantity = 10, buyoutAmount = 2000, status = 0 },
		{ auctionID = 87602, itemKey = { itemID = 87008 }, quantity = 5, buyoutAmount = 2000, bidAmount = 1500, bidder = "BidderX", status = 0 },
	}
	mockCommResults[87008] = {
		{ unitPrice = 1800, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ unitPrice = 2000, quantity = 10, containsOwnerItem = true, numOwnerItems = 10, owners = { "player" }, totalNumberOfOwners = 1 },
	}
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	Engine.StartScan()
	Engine.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 87008)
	Tab.SelectTab()
	Tab.InspectAuction(87601)
	check(Tab.w.mColBar ~= nil and Tab.w.mColPrice ~= nil and Tab.w.mColOwner ~= nil,
		"AH-047: Market Depth column header bar created")
	local mr1 = Tab.marketRows[1]
	local mr2 = Tab.marketRows[2]
	local dAlpha1 = mr1.depthBar._colorTexture and mr1.depthBar._colorTexture[4] or 0
	local dAlpha2 = mr2.depthBar._colorTexture and mr2.depthBar._colorTexture[4] or 0
	check(dAlpha1 >= 0.20 and dAlpha1 <= 0.26 and dAlpha2 >= 0.20 and dAlpha2 <= 0.26,
		string.format("AH-047: Market depthBar alpha raised to 0.20-0.26 (got %.2f / %.2f)", dAlpha1, dAlpha2))
	local wBefore = mr1.depthBar:GetWidth()
	Tab.marketArea:SetWidth(760)
	local mOnSize = Tab.marketArea:GetScript("OnSizeChanged")
	check(type(mOnSize) == "function", "AH-047: mArea has OnSizeChanged handler")
	mOnSize(Tab.marketArea, 760, 300)
	check(mr1.depthBar:GetWidth() > wBefore, "AH-047: mArea OnSizeChanged recomputes depthBar width")
	-- Market row tooltip
	local ttLines = {}
	local origTT = _G.GameTooltip
	_G.GameTooltip = {
		SetOwner = function() end,
		ClearLines = function() ttLines = {} end,
		AddDoubleLine = function(_, l, r) ttLines[#ttLines + 1] = tostring(l) .. "=" .. tostring(r) end,
		AddLine = function(_, l) ttLines[#ttLines + 1] = tostring(l) end,
		Show = function() end,
		Hide = function() end,
	}
	mr1:GetScript("OnEnter")(mr1)
	local hasCumLine = false
	for _, ln in ipairs(ttLines) do
		if ln:find("Cumulative Depth", 1, true) then hasCumLine = true end
	end
	check(hasCumLine, "AH-047: Market Depth row tooltip reports Cumulative Depth")
	-- mCancelBtn switches styling for undercut vs hasBid
	local ucPaintKey = tostring(Tab.mCancelBtn._mmLastPaintSig or "")
	Tab.InspectAuction(87602) -- hasBid = true
	local bidPaintKey = tostring(Tab.mCancelBtn._mmLastPaintSig or "")
	check(ucPaintKey:find("^muc:") ~= nil and bidPaintKey:find("^mbid:") ~= nil,
		"AH-047: mCancelBtn updates styling for hasBid caution vs undercut crimson (got " .. ucPaintKey .. " -> " .. bidPaintKey .. ")")

	-- 7d History: flat-price series (9px bars), distributed spacing across 4 bars, point tooltip, headers, and scrolling >8 rows
	local origTrend7d = ns.MarketScan and ns.MarketScan.GetItemTrend7d
	ns.MarketScan = ns.MarketScan or {}
	local flatPts = {}
	local baseDay = math.floor(simWall / 86400)
	for di = 1, 4 do
		flatPts[di] = { d = baseDay - (4 - di), price = 5000, qty = 10 + di, salesPerDay = 2.5 }
	end
	ns.MarketScan.GetItemTrend7d = function() return { points = flatPts } end
	ns.priceCacheEpoch = (ns.priceCacheEpoch or 0) + 1
	Tab.SetSubTab("history")
	check(Tab.w.hColBar ~= nil and Tab.w.hColWhen ~= nil and Tab.w.hColPrice ~= nil,
		"AH-047: 7d History column headers created")
	local sp = Tab.historySpark
	check(sp ~= nil and sp:IsShown() == true and sp.bars[1]:GetHeight() == 9 and sp.bars[4]:GetHeight() == 9,
		"AH-047: Flat-price history sparkline renders mid-height 9px bars (got " .. tostring(sp and sp.bars[1]:GetHeight()) .. ")")
	local bar4Pt = sp.bars[4]._points and sp.bars[4]._points[1]
	local bar4Right = (bar4Pt and bar4Pt[4] or 0) + (sp.bars[4]:GetWidth() or 0)
	check(bar4Right >= 110, "AH-047: Sparse 4-bar history sparkline distributes across full 112px width (right=" .. tostring(bar4Right) .. ")")
	ttLines = {}
	sp.barHits[1]:GetScript("OnEnter")(sp.barHits[1])
	local has7dRange = false
	for _, ln in ipairs(ttLines) do
		if ln:find("7d Range", 1, true) then has7dRange = true end
	end
	check(has7dRange, "AH-047: History sparkline bar hit frame shows point + 7d Range tooltip")

	-- >8 history rows scroll via OnMouseWheel (historyScrollOffset wired)
	local longPts = {}
	for di = 1, 12 do
		longPts[di] = { d = baseDay - (12 - di), price = 4000 + di * 100, qty = di, salesPerDay = 1.0 }
	end
	ns.MarketScan.GetItemTrend7d = function() return { points = longPts } end
	ns.priceCacheEpoch = (ns.priceCacheEpoch or 0) + 1
	Tab.Render()
	local firstBefore = Tab.historyRows[1].c1:GetText()
	Tab.historyArea:GetScript("OnMouseWheel")(Tab.historyArea, -1)
	Tab.historyArea:GetScript("OnMouseWheel")(Tab.historyArea, -1)
	local firstAfter = Tab.historyRows[1].c1:GetText()
	check(firstAfter ~= firstBefore and firstAfter:find("-2d", 1, true) ~= nil,
		"AH-047: 7d History OnMouseWheel scrolls past 8 rows using UI.historyScrollOffset (got " .. tostring(firstAfter) .. ")")

	ns.MarketScan.GetItemTrend7d = origTrend7d
	_G.GameTooltip = origTT
	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 8: Phase 5 Polish Regressions (AH-060: checkbox hit-rect, dual alt sync, cancelCost fee)
---------------------------------------------------------------------------------------------------
do
	resetMocks()
	simMono = 9000.0
	mockItemKeyInfo[7801] = { itemName = "Bid Fee Silk", isCommodity = false, quality = 2 }
	mockOwned = {
		{ auctionID = 78001, itemKey = { itemID = 7801 }, quantity = 1, buyoutAmount = 50000, bidAmount = 25000, status = 0 },
	}
	ah.GetCancelCost = function(aid)
		return (aid == 78001) and 12500 or 0
	end
	Tab.SelectTab()
	Engine.RefreshOwned(false)
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")

	-- Dynamic hit-rect must not exceed 82px right extent (never overflows row2 by 8px)
	check(Tab.skipAltsCheck ~= nil and type(Tab.skipAltsCheck.UpdateHitRect) == "function",
		"AH-060: makeCheckToggle exposes UpdateHitRect for dynamic hit-rect sizing")

	-- skipAltsCheck syncs with BOTH skipOwnAlts and skipEstimatedAlts
	Engine.SetOption("skipOwnAlts", true)
	Engine.SetOption("skipEstimatedAlts", false)
	Tab.Render()
	check(Tab.skipAltsCheck:GetChecked() == false,
		"AH-060: skipAltsCheck unchecks when skipEstimatedAlts == false even if skipOwnAlts == true")
	Engine.SetOption("skipEstimatedAlts", true)
	Tab.Render()
	check(Tab.skipAltsCheck:GetChecked() == true,
		"AH-060: skipAltsCheck checks when both skipOwnAlts and skipEstimatedAlts are true")

	-- Active-bid cancel confirmation includes formatted cancelCost fee in engine notice & UI status/button
	local okC, errC, feeC = Engine.RequestCancel(78001, false)
	check(okC == false and errC == "confirm_cancel_cost" and feeC == 12500,
		"AH-060: RequestCancel arms cancelConfirm with cancelCost=12500")
	check(tostring(Engine.GetState().notice or ""):find("1g 25s", 1, true) ~= nil,
		"AH-060: AHCancelEngine cancel confirmation notice includes exact fee (got '" .. tostring(Engine.GetState().notice) .. "')")
	Tab.Render()
	check(tostring(Tab.statusFs:GetText() or ""):find("fee", 1, true) ~= nil
		and tostring(Tab.cancelNextBtn:GetText() or ""):find("Confirm (", 1, true) ~= nil,
		"AH-060: UI_AHCancelTab shows fmtCoin(cancelCost) on active-bid confirmation status & button")

	ah.GetCancelCost = nil
	Tab.OnAuctionHouseClosed()
	Engine.OnAuctionHouseClosed()
end

---------------------------------------------------------------------------------------------------
-- Test 10: Permanent AUCTION_HOUSE_CLOSED reset & RefreshOwned failed-pcall lastOwnedQueryAt rollback
---------------------------------------------------------------------------------------------------
resetMocks()
do
	simMono = 15000.0
	local st = Engine.GetState()
	check(Engine.eventFrame._events["AUCTION_HOUSE_CLOSED"] == true,
		"Empty-AH: AUCTION_HOUSE_CLOSED is permanently registered on AHCancelEngine.eventFrame")

	-- Failed pcall(ah.QueryOwnedAuctions, sorts) must roll back S.lastOwnedQueryAt to prevLastQueryAt
	local origQueryOwned = ah.QueryOwnedAuctions
	st.lastOwnedQueryAt = 0
	ah.QueryOwnedAuctions = function() error("simulated_ah_query_failure") end
	local okFail, errFail = Engine.RefreshOwned(false)
	ah.QueryOwnedAuctions = origQueryOwned
	check(okFail == false and errFail == "query_failed" and st.lastOwnedQueryAt == 0,
		"Empty-AH: RefreshOwned rolls back lastOwnedQueryAt to 0 on failed pcall (got " .. tostring(st.lastOwnedQueryAt) .. ")")

	-- Successful RefreshOwned + OWNED_AUCTIONS_UPDATED followed by AUCTION_HOUSE_CLOSED event via eventFrame resets both flags
	mockOwned = {
		{ auctionID = 91001, itemKey = { itemID = 86001 }, quantity = 1, buyoutAmount = 5000, status = 0 },
	}
	local okRef = Engine.RefreshOwned(false)
	check(okRef == true and (st.lastOwnedQueryAt or 0) > 0, "Empty-AH: RefreshOwned sets lastOwnedQueryAt on success")
	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	check(st.ownedLoaded == true, "Empty-AH: OWNED_AUCTIONS_UPDATED marks ownedLoaded=true")
	local onEv = Engine.eventFrame:GetScript("OnEvent")
	check(type(onEv) == "function", "Empty-AH: eventFrame OnEvent script present")
	onEv(Engine.eventFrame, "AUCTION_HOUSE_CLOSED")
	check(st.ownedLoaded == false and st.lastOwnedQueryAt == 0 and Engine.eventFrame._events["AUCTION_HOUSE_CLOSED"] == true,
		"Empty-AH: AUCTION_HOUSE_CLOSED event resets ownedLoaded=false, lastOwnedQueryAt=0 and remains permanently registered")
end

---------------------------------------------------------------------------------------------------
-- Test 11: Spec B F22 - Variant-Exact GetVariantUndercutMap() + Bonus-ID Suffix + Listener Lifecycle
---------------------------------------------------------------------------------------------------
resetMocks()
do
	if not ns.ArmoryData then loadAddonFile("ArmoryData.lua") end
	local ad = ns.ArmoryData
	check(type(ad) == "table" and type(ad.ResolveSuffixFromLink) == "function",
		"F22: ArmoryData loaded for bonus-ID suffix resolution")

	local econ = ns.DetectActiveEconomy and ns.DetectActiveEconomy() or "Normal-Horde"

	-- 1. Closed AH returns {}
	local closedMap = Engine.GetVariantUndercutMap()
	check(type(closedMap) == "table" and next(closedMap) == nil,
		"F22: GetVariantUndercutMap returns {} when AH is closed")

	-- Build real Forever bonus-ID links for Green Lens (10504): 14340=of Shadow Wrath, 14301=of the Whale
	local shadowLink = "|cff1eff00|H" .. ad.BuildLink(10504, 0, 14340) .. "|h[Green Lens of Shadow Wrath]|h|r"
	local whaleLink = "|cff1eff00|H" .. ad.BuildLink(10504, 0, 14301) .. "|h[Green Lens of the Whale]|h|r"

	-- Seed cached cheaper base price on 10504 to prove cached_undercut NEVER leaks into GetVariantUndercutMap()
	_G.MerchantMasterDB.ahPrices[econ] = {
		[10504] = { price = 100000, qty = 3 },
	}
	mockClassIDs[10504] = 4 -- Armor
	mockClassIDs[873] = 2   -- Weapon
	mockItemKeyInfo[10504] = { itemName = "Green Lens", isCommodity = false, isEquipment = true, quality = 2 }
	mockItemKeyInfo[873] = { itemName = "Staff of Jordan", isCommodity = false, isEquipment = true, quality = 4 }

	-- Owned auctions:
	-- 92001: 10504 of Shadow Wrath (itemSuffix=0 on itemKey, suffix resolved via bonus-ID itemLink!) @ 200000
	-- 92002: 10504 of the Whale    (itemSuffix=0 on itemKey, suffix resolved via bonus-ID itemLink!) @ 150000
	-- 92003: 10504 of Shadow Wrath (itemLink=nil, fallback to rawKey.itemSuffix=14340!)              @ 220000
	-- 92004: 873 Staff of Jordan   (unsuffixed base name containing ' of ')                          @ 500000
	mockOwned = {
		{ auctionID = 92001, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = shadowLink, quantity = 1, buyoutAmount = 200000, status = 0 },
		{ auctionID = 92002, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = whaleLink, quantity = 1, buyoutAmount = 150000, status = 0 },
		{ auctionID = 92003, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340, battlePetSpeciesID = 0 }, quantity = 1, buyoutAmount = 220000, status = 0 },
		{ auctionID = 92004, itemKey = { itemID = 873, itemLevel = 40, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 1, buyoutAmount = 500000, status = 0 },
	}

	local base10504 = { itemID = 10504, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	mockItemResults[makeKeySig(base10504)] = {
		-- Competitor Shadow Wrath (bonus-ID link, itemKey.itemSuffix=0) undercuts 92001 (200k) and 92003 (220k)!
		{ auctionID = 99001, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = shadowLink, buyoutAmount = 180000, quantity = 1, containsOwnerItem = false, owners = { "RivalLock" }, totalNumberOfOwners = 1 },
		{ auctionID = 92001, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = shadowLink, buyoutAmount = 200000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
		{ auctionID = 92003, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340, battlePetSpeciesID = 0 }, buyoutAmount = 220000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
		-- Whale variant: our 92002 (150k) is cheapest; rival Whale is at 190k -> SAFE!
		{ auctionID = 92002, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = whaleLink, buyoutAmount = 150000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
		{ auctionID = 99002, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = whaleLink, buyoutAmount = 190000, quantity = 1, containsOwnerItem = false, owners = { "RivalDruid" }, totalNumberOfOwners = 1 },
	}
	local base873 = { itemID = 873, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	mockItemResults[makeKeySig(base873)] = {
		{ auctionID = 99003, itemKey = { itemID = 873, itemLevel = 40, itemSuffix = 0, battlePetSpeciesID = 0 }, buyoutAmount = 450000, quantity = 1, containsOwnerItem = false, owners = { "RivalMage" }, totalNumberOfOwners = 1 },
		{ auctionID = 92004, itemKey = { itemID = 873, itemLevel = 40, itemSuffix = 0, battlePetSpeciesID = 0 }, buyoutAmount = 500000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
	}

	Engine.HandleEvent("OWNED_AUCTIONS_UPDATED")
	local st = Engine.GetState()
	check(st.rowsByAuctionID[92001].status == "cached_undercut" and st.rowsByAuctionID[92002].status == "cached_undercut",
		"F22: Pre-scan owned rows start as cached_undercut")
	check(next(Engine.GetVariantUndercutMap()) == nil,
		"F22: cached_undercut rows NEVER enter GetVariantUndercutMap before live scan")
	check(st.rowsByAuctionID[92001].compareKey.itemSuffix == 14340
		and st.rowsByAuctionID[92002].compareKey.itemSuffix == 14301,
		"F22: buildRowKeys resolves bonus-ID suffixes onto compareKey (14340 & 14301)")

	-- Subscribe listener under deferred C_Timer.After to verify immediate firing on scan completion & AH close
	local origAfter = _G.C_Timer.After
	local deferredTimers = {}
	_G.C_Timer.After = function(_, cb) deferredTimers[#deferredTimers + 1] = cb end

	local listenerSnapshots = {}
	local function f22Listener(engState)
		local m = Engine.GetVariantUndercutMap()
		listenerSnapshots[#listenerSnapshots + 1] = {
			scanStatus = engState and engState.scanStatus,
			ownedLoaded = engState and engState.ownedLoaded,
			hasShadow = m["10504|of Shadow Wrath"] ~= nil,
			hasWhale = m["10504|of the Whale"] ~= nil,
			isEmpty = next(m) == nil,
		}
	end
	check(Engine.RegisterListener(f22Listener) == true, "F22: RegisterListener succeeded")

	-- Run live scan across 10504 and 873
	Engine.StartScan()
	local guard = 0
	while Engine.GetState().scanning and guard < 10 do
		guard = guard + 1
		local q = Engine.GetState().activeQuery
		Engine.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", q.queryKey)
	end
	check(st.scanning == false and st.scanStatus == "complete", "F22: Live scan completed")

	-- Listener fired synchronously on scan completion (without draining deferredTimers)
	check(#listenerSnapshots >= 1
		and listenerSnapshots[#listenerSnapshots].scanStatus == "complete"
		and listenerSnapshots[#listenerSnapshots].hasShadow == true
		and listenerSnapshots[#listenerSnapshots].hasWhale == false,
		"F22: RegisterListener fired immediately on scan completion with variant-exact undercut map")

	-- Verify variant-exact GetVariantUndercutMap() with local fallback (EquipFlipperEngine absent)
	local origEFE = ns.EquipFlipperEngine
	ns.EquipFlipperEngine = nil
	local ucMapFallback = Engine.GetVariantUndercutMap()
	local sw = ucMapFallback["10504|of Shadow Wrath"]
	check(type(sw) == "table", "F22: '10504|of Shadow Wrath' present in GetVariantUndercutMap (fallback)")
	check(sw.itemID == 10504 and sw.suffixID == 14340 and sw.canonicalSuffixName == "of Shadow Wrath",
		"F22: Shadow Wrath entry carries exact itemID=10504, suffixID=14340, canonicalSuffixName")
	check(sw.myBuyout == 220000 and sw.marketMin == 180000 and sw.undercutBy == 40000 and sw.count == 2,
		"F22: Shadow Wrath entry aggregates 2 undercut copies (myBuyout=220k, marketMin=180k, undercutBy=40k)")
	check(sw.econKey == econ and type(sw.itemLink) == "string" and sw.itemLink == shadowLink,
		"F22: Shadow Wrath entry includes econKey and itemLink metadata")
	check(ucMapFallback["10504|of the Whale"] == nil,
		"F22: Shadow Wrath undercut does NOT leak onto '10504|of the Whale'")
	check(ucMapFallback["10504|"] == nil,
		"F22: Shadow Wrath undercut does NOT leak onto unsuffixed base key '10504|'")
	local soj = ucMapFallback["873|"]
	check(type(soj) == "table" and soj.itemID == 873 and soj.suffixID == 0
		and soj.myBuyout == 500000 and soj.marketMin == 450000 and soj.undercutBy == 50000,
		"F22: Staff of Jordan stays unsuffixed key '873|' (not misclassified as 'of Jordan')")

	-- Verify EFE.MakePersonalKey delegation produces identical keys when EquipFlipperEngine is loaded
	local efeCalls = 0
	ns.EquipFlipperEngine = {
		GetCanonicalSuffixName = function(sid) return ad.GetSuffixName(sid) end,
		MakePersonalKey = function(iid, canonSuf)
			efeCalls = efeCalls + 1
			return tostring(math.floor(iid)) .. "|" .. (canonSuf or "")
		end,
	}
	local ucMapEFE = Engine.GetVariantUndercutMap(econ)
	check(efeCalls >= 2 and ucMapEFE["10504|of Shadow Wrath"] ~= nil
		and ucMapEFE["10504|of the Whale"] == nil and ucMapEFE["873|"] ~= nil,
		"F22: GetVariantUndercutMap delegates to EquipFlipperEngine.MakePersonalKey with identical key format")

	-- Economy mismatch returns {}
	local wrongEconMap = Engine.GetVariantUndercutMap("Normal-Alliance")
	check(type(wrongEconMap) == "table" and next(wrongEconMap) == nil,
		"F22: GetVariantUndercutMap returns {} when econKey mismatches active economy")

	-- AUCTION_HOUSE_CLOSED clears ownedRows and notifies listener immediately with {}
	local snapsBeforeClose = #listenerSnapshots
	Engine.eventFrame:GetScript("OnEvent")(Engine.eventFrame, "AUCTION_HOUSE_CLOSED")
	check(#listenerSnapshots == snapsBeforeClose + 1,
		"F22: RegisterListener fired synchronously on AUCTION_HOUSE_CLOSED")
	check(listenerSnapshots[#listenerSnapshots].ownedLoaded == false
		and listenerSnapshots[#listenerSnapshots].isEmpty == true,
		"F22: Inside AUCTION_HOUSE_CLOSED listener, GetVariantUndercutMap() is already {}")
	check(next(Engine.GetVariantUndercutMap()) == nil,
		"F22: GetVariantUndercutMap() remains {} after AUCTION_HOUSE_CLOSED")

	ns.EquipFlipperEngine = origEFE
	Engine.UnregisterListener(f22Listener)
	_G.C_Timer.After = origAfter
end

local engLoc, engUps, engStack, engProtos, engSetGlobals = inspectLua51Bytecode(addonDir .. "AHCancelEngine.lua")
local uiLoc, uiUps, uiStack, uiProtos, uiSetGlobals = inspectLua51Bytecode(addonDir .. "UI_AHCancelTab.lua")

local engNonAscii = 0
do
	local fh = io.open(addonDir .. "AHCancelEngine.lua", "rb")
	check(fh ~= nil, "AHCancelEngine.lua readable for pure-ASCII check")
	local src = fh:read("*a") or ""
	fh:close()
	for i = 1, #src do
		if src:byte(i) > 127 then
			engNonAscii = engNonAscii + 1
		end
	end
end

check(engLoc <= 180, string.format("AHCancelEngine.lua peak locals %d exceeds 180", engLoc))
check(engUps <= 52, string.format("AHCancelEngine.lua peak upvalues %d exceeds 52", engUps))
check(engSetGlobals == 0, string.format("AHCancelEngine.lua OP_SETGLOBAL %d exceeds 0", engSetGlobals))
check(engNonAscii == 0, string.format("AHCancelEngine.lua non-ASCII byte count %d exceeds 0", engNonAscii))
check(uiLoc <= 180, string.format("UI_AHCancelTab.lua peak locals %d exceeds 180", uiLoc))
check(uiUps <= 52, string.format("UI_AHCancelTab.lua peak upvalues %d exceeds 52", uiUps))
check(uiSetGlobals == 0, string.format("UI_AHCancelTab.lua OP_SETGLOBAL %d exceeds 0", uiSetGlobals))

print(string.format(
	"PASS: test_ah_cancel (%d assertions) | R2-Perf=%.2fms | AHCancelEngine locals=%d/180 upvalues=%d/52 stack=%d protos=%d setglobals=%d nonAscii=%d | UI_AHCancelTab locals=%d/180 upvalues=%d/52 stack=%d protos=%d setglobals=%d",
	hostEnv.assertions(), r2PerfMs, engLoc, engUps, engStack, engProtos, engSetGlobals, engNonAscii, uiLoc, uiUps, uiStack, uiProtos, uiSetGlobals
))
