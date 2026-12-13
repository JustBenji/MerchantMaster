-- Cross-View Single Canonical Latest-Scan-Wins Price Sync Suite (Pure ASCII)
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, _, hostEnv = dofile(testsDir .. "host_fixture.lua")

local assertions = 0
local function check(ok, msg)
	assertions = assertions + 1
	if not ok then
		error("PRICE SYNC UNIFIED FAIL [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function plain(s)
	return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local b32Alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
local function encodeB32(num)
	num = math.floor(tonumber(num) or 0)
	if num <= 0 then return "0" end
	local digits = {}
	while num > 0 do
		local rem = num % 32
		digits[#digits + 1] = string.sub(b32Alphabet, rem + 1, rem + 1)
		num = math.floor(num / 32)
	end
	local out = {}
	for i = #digits, 1, -1 do out[#out + 1] = digits[i] end
	return table.concat(out)
end

local app = assert(ns.app, "ns.app exists")
local db = assert(_G.MerchantMasterDB, "MerchantMasterDB exists")
local Store = assert(ns.Analytics and ns.Analytics.Store, "Analytics.Store exists")
local Capture = assert(ns.Analytics and ns.Analytics.Capture, "Analytics.Capture exists")
local Model = assert(ns.Analytics and ns.Analytics.Model, "Analytics.Model exists")
local DA = assert(ns.DeepAnalysis, "DeepAnalysis exists")
local BModel = assert(ns.DashboardBloombergModel, "DashboardBloombergModel exists")
local W = assert(ns.Watchlist, "Watchlist exists")

local WATER_ID = 7070      -- Elemental Water (reagent & market item)
local LENS_ID = 10504      -- Green Lens (crafted recipe output)
local LENS_SPELL = 12622
local NON_CATALOG_ID = 19019

local ECON = ns.CurrentEconomyInfo().effectiveKey
local OTHER_ECON = (ECON == "Normal-Horde") and "Normal-Alliance" or "Normal-Horde"

local glRecipe
for _, r in ipairs(ns.RECIPES or {}) do
	if r.spellID == LENS_SPELL and r.outputItemID == LENS_ID then
		glRecipe = r
		break
	end
end
check(glRecipe ~= nil, "Located Green Lens recipe (spellID=12622, itemID=10504)")

-- Save environment state so nothing leaks across suites
local origTime = _G.time
local origTSM = rawget(_G, "TSM_API")
local origLedger = _G.MerchantMasterLedgerDB
local origMockVendor = hostEnv.mockVendorSell and hostEnv.mockVendorSell[WATER_ID]
local origMockVendorLens = hostEnv.mockVendorSell and hostEnv.mockVendorSell[LENS_ID]
local origSnapRaw = ns.snapshotRaw
local origSnapParsed = ns.snapshotParsed
local origSnapHeat = ns.snapshotHeatmapCache
local origAhPrices = db.ahPrices
local origAhLots = db.ahLots
local origPriceSource = db.priceSource
local origBgMode = db.backgroundPriceMode
local origUseTsm = db.useTSMPrices
local origLastRefresh = db.lastRefreshAt
local origCharBags = app.char and app.char.bags
local origCharBank = app.char and app.char.bank
local origCharMail = app.char and app.char.mail
local origCharGear = app.char and app.char.gear
local origCharBought = app.char and app.char.bought
local origCharBoundBags = app.char and app.char.boundBags
local origTtEnabled = db.ttMarketEnabled
local origTtMin = db.ttMinBuyout
local origTtListed = db.ttListedCount
local origTtFmt = db.ttPriceFormat
local origTtMod = db.ttModifier

local baseNow = 1796000000
local currentNow = baseNow
_G.time = function() return currentNow end

local tsmUpdateTs = 0
local tsmPrices = {}
local tsmMockAPI = {
	GetCustomPriceValue = function(expr, itemStr)
		local id = tonumber(tostring(itemStr):match("^i:(%d+)$"))
		local rec = id and tsmPrices[id]
		return rec and rec[expr] or nil
	end,
	GetAuctionDBLastUpdate = function()
		return tsmUpdateTs
	end,
}
rawset(_G, "TSM_API", nil)

_G.MerchantMasterLedgerDB = {}
Store.Init()
db.itemIDs = db.itemIDs or {}
db.itemIDs["Elemental Water"] = WATER_ID
db.itemIDs["Green Lens"] = LENS_ID
app.itemIDs["Elemental Water"] = WATER_ID
app.itemIDs["Green Lens"] = LENS_ID
if hostEnv.mockVendorSell then
	hostEnv.mockVendorSell[WATER_ID] = 400
	hostEnv.mockVendorSell[LENS_ID] = 1000
end
db.economy = "auto"
db.priceSource = "auto"
db.backgroundPriceMode = "local"
db.useTSMPrices = false
db.ahPrices = { [ECON] = {} }
db.ahLots = { [ECON] = {} }
db.lastRefreshAt = nil
db.ttMarketEnabled = true
db.ttMinBuyout = true
db.ttListedCount = true
db.ttPriceFormat = "text"
db.ttModifier = "none"

app.char.bags = { ["Elemental Water"] = 2 }
app.char.bank = {}
app.char.mail = {}
app.char.gear = {}
app.char.bought = {}
app.char.boundBags = {}

-- Seed historical accounting ledger rows (must NEVER be mutated by market price scans)
local histSell = Store.Append({
	time = baseNow - 86400,
	type = "AH_SELL",
	char = app.charKey or "TestChar",
	econ = ECON,
	itemID = WATER_ID,
	qty = 2,
	unit = 99999,
	total = 199998,
	extra = { name = "Elemental Water" },
})
local histBuy = Store.Append({
	time = baseNow - 7200,
	type = "AH_BUY",
	char = app.charKey or "TestChar",
	econ = ECON,
	itemID = WATER_ID,
	qty = 2,
	unit = 100,
	total = -200,
	extra = { name = "Elemental Water" },
})
check(histSell ~= nil and histBuy ~= nil, "Seeded immutable historical AH_SELL and AH_BUY ledger rows")

if W.Clear then W.Clear() end
W.Add(WATER_ID)
W.Add({ kind = "recipe", spellID = LENS_SPELL, outputItemID = LENS_ID })

local function seedSnapshot(snapTs, waterPrice, waterQty, lensPrice, lensQty)
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", ECON,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,heatmapCount=0}]], snapTs))
	local rows = {}
	rows[#rows + 1] = string.format("%d:%s,%s,%s,%s,%s,%s",
		WATER_ID, encodeB32(waterPrice), encodeB32(waterPrice), encodeB32(0), encodeB32(waterQty), encodeB32(1), encodeB32(0))
	rows[#rows + 1] = string.format("%d:%s,%s,%s,%s,%s,%s",
		LENS_ID, encodeB32(lensPrice), encodeB32(lensPrice), encodeB32(0), encodeB32(lensQty), encodeB32(1), encodeB32(0))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", ECON, table.concat(rows, ";"))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", OTHER_ECON,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0}]], snapTs))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", OTHER_ECON,
		string.format("%d:%s,%s,%s,%s,%s,%s",
			WATER_ID, encodeB32(77700), encodeB32(77700), encodeB32(0), encodeB32(15), encodeB32(1), encodeB32(0)))
	ns.InvalidatePriceCache({ reason = "snapshot" })
end

local probeTip = CreateFrame("GameTooltip", "MMPriceSyncProbeTip", UIParent)
local function findOverviewRow(ovRows, key)
	for _, r in ipairs(ovRows or {}) do
		if r.key == key then return r end
	end
	return nil
end

local function assertAllSurfaces(label, expWater, expWaterListed, expLens)
	-- 1. Core canonical API + GetItemMarketPrice + GetNumListed
	local canW = ns.GetCanonicalItemPrice(WATER_ID)
	local canL = ns.GetCanonicalItemPrice(LENS_ID)
	local mktW = ns.GetItemMarketPrice(WATER_ID)
	local mktL = ns.GetItemMarketPrice(LENS_ID)
	local qtyW = ns.GetNumListed(WATER_ID)
	if expWater == nil then
		check(canW and canW.isAbsent == true and canW.price == nil and mktW == nil and qtyW == 0,
			label .. ": canonical & GetItemMarketPrice report Elemental Water absent (qty=0)")
	else
		check(canW and canW.price == expWater and mktW == expWater and qtyW == expWaterListed,
			string.format("%s: canonical Elemental Water == %s (qty %s), got price=%s mkt=%s qty=%s",
				label, tostring(expWater), tostring(expWaterListed),
				tostring(canW and canW.price), tostring(mktW), tostring(qtyW)))
	end
	check(canL and canL.price == expLens and mktL == expLens,
		string.format("%s: canonical Green Lens == %s, got %s", label, tostring(expLens), tostring(mktL)))

	-- 2. All Auction Houses [HOME]
	local allAH = ns.Pricing.GetAllAuctionHousesForItem(WATER_ID, ECON)
	if ns.IsLocalSnapshotSuppressed() then
		check(allAH == nil, label .. ": All Auction Houses returns nil when local snapshot is suppressed")
	else
		local homeRow
		for _, hr in ipairs(allAH and allAH.rows or {}) do
			if hr.isHome or hr.economy == ECON then homeRow = hr; break end
		end
		check(homeRow ~= nil, label .. ": All Auction Houses includes [HOME] row")
		if expWater == nil then
			check(homeRow.listed == false and homeRow.minBuyout == nil and homeRow.qty == 0,
				label .. ": All AH [HOME] reports unlisted/nil when absent")
		else
			check(homeRow.minBuyout == expWater,
				string.format("%s: All AH [HOME] minBuyout == %s, got %s", label, tostring(expWater), tostring(homeRow.minBuyout)))
		end
	end

	-- 3. Portfolio Capture & Portfolio Model (Wealth Breakdown)
	local valUnit = Capture.ValueWealthItem({
		GetVendorSellPrice = ns.GetVendorSellPrice,
		IsItemSellable = ns.IsItemSellable,
		CurrentEconomyInfo = ns.CurrentEconomyInfo,
		GetItemMarketPrice = ns.GetItemMarketPrice,
		GetNumListed = ns.GetNumListed,
		GetCanonicalItemPrice = ns.GetCanonicalItemPrice,
	}, db, ECON, ECON, WATER_ID, false, "bags")
	Capture.QueueWealthSnapshot({ sync = true })
	Model.Invalidate()
	local port = Model.Compute("portfolio")
	local bagsCat
	for _, cat in ipairs(port and port.categories or {}) do
		if cat.catKey == "bags" then bagsCat = cat; break end
	end
	local portWater
	for _, it in ipairs(bagsCat and bagsCat.items or {}) do
		if it.itemID == WATER_ID then portWater = it; break end
	end
	local expPortUnit = expWater or 400
	check(valUnit == expPortUnit and portWater ~= nil and portWater.unit == expPortUnit and portWater.total == 2 * expPortUnit,
		string.format("%s: Portfolio unit == %s (total %s), got val=%s portUnit=%s",
			label, tostring(expPortUnit), tostring(2 * expPortUnit),
			tostring(valUnit), tostring(portWater and portWater.unit)))

	-- 4. Deep Analysis
	app.panel:Show()
	app.openDeepAnalysis({ kind = "item", itemID = WATER_ID, name = "Elemental Water" })
	local daState = DA.GetState()
	local sellRow = findOverviewRow(daState and daState.data and daState.data.overviewRows, "sellPrice")
	local qtyRow = findOverviewRow(daState and daState.data and daState.data.overviewRows, "ahListed")
	if expWater == nil then
		check(sellRow and sellRow.liveValue == nil and qtyRow and qtyRow.liveValue == 0,
			label .. ": Deep Analysis clears liveValue and shows 0 listed when absent")
	else
		check(sellRow and sellRow.liveValue == expWater and qtyRow and qtyRow.liveValue == expWaterListed,
			string.format("%s: Deep Analysis sellPrice == %s, got %s",
				label, tostring(expWater), tostring(sellRow and sellRow.liveValue)))
	end

	-- 5. GoblinTV (DashboardBloombergModel)
	BModel.InvalidateCache()
	local bSnap = BModel.BuildSnapshot(ECON, "7d", "all", nil, currentNow)
	local bWater = bSnap and bSnap.stocksByKey and bSnap.stocksByKey["item:" .. tostring(WATER_ID)]
	local bLens = bSnap and bSnap.stocksByKey and bSnap.stocksByKey["recipe:" .. tostring(LENS_SPELL)]
	check(bWater ~= nil and bLens ~= nil, label .. ": GoblinTV includes Elemental Water & Green Lens")
	if expWater == nil then
		check(bWater.ahPrice == nil and bWater.primaryPrice == 0,
			label .. ": GoblinTV Elemental Water clears ahPrice when absent")
	else
		check(bWater.ahPrice == expWater and bWater.primaryPrice == expWater,
			string.format("%s: GoblinTV Elemental Water == %s, got %s", label, tostring(expWater), tostring(bWater.ahPrice)))
	end
	check(bLens.ahPrice == expLens,
		string.format("%s: GoblinTV Green Lens == %s, got %s", label, tostring(expLens), tostring(bLens.ahPrice)))

	-- 6. Watchlist
	local wRows = W.EvaluateRows({ db = db, economy = ECON, now = currentNow })
	local wWater, wLens
	for _, r in ipairs(wRows or {}) do
		if r.key == ("item:" .. tostring(WATER_ID)) then wWater = r end
		if r.key == ("recipe:" .. tostring(LENS_SPELL)) then wLens = r end
	end
	check(wWater ~= nil and wLens ~= nil, label .. ": Watchlist evaluates Elemental Water & Green Lens")
	if expWater == nil then
		check(wWater.unitAH == nil and wWater.listed == 0,
			label .. ": Watchlist clears stale snapshot price when absent")
	else
		check(wWater.unitAH == expWater and wWater.listed == expWaterListed,
			string.format("%s: Watchlist Elemental Water == %s, got %s", label, tostring(expWater), tostring(wWater.unitAH)))
	end
	check(wLens.unitAH == expLens,
		string.format("%s: Watchlist Green Lens == %s, got %s", label, tostring(expLens), tostring(wLens.unitAH)))

	-- 7. SuperList (RecipeStats) & All Items
	local rsLens = ns.RecipeStats.Get(glRecipe, app.getRecipeStatsContext())
	check(rsLens and rsLens.unitAH == expLens,
		string.format("%s: RecipeStats Green Lens == %s, got %s", label, tostring(expLens), tostring(rsLens and rsLens.unitAH)))
	local aiWater = ns.AllItemsModel.EvaluateItem(
		{ itemID = WATER_ID, name = "Elemental Water", sell = 400, usedInCount = 0 },
		{ db = db, economy = ECON, counts = {} },
		{}
	)
	if expWater == nil then
		check(aiWater and aiWater.unitAH == nil and aiWater.listed == 0,
			label .. ": AllItems clears unitAH and zeroes listed when absent")
	else
		check(aiWater and aiWater.unitAH == expWater and aiWater.listed == expWaterListed,
			string.format("%s: AllItems Elemental Water == %s, got %s", label, tostring(expWater), tostring(aiWater and aiWater.unitAH)))
	end

	-- 8. Item Tooltip (AppendMarketTooltip)
	probeTip:ClearLines()
	ns.AppendMarketTooltip(probeTip, WATER_ID)
	local minLine, listedLine
	for _, ln in ipairs(probeTip._lines or {}) do
		local p = plain(ln)
		if p:find("Min Buyout", 1, true) then minLine = p end
		if p:find("Listed Supply", 1, true) then listedLine = p end
	end
	if expWater == nil then
		check(minLine == nil and listedLine ~= nil and listedLine:find("0 auctions", 1, true) ~= nil,
			label .. ": Tooltip omits Min Buyout and shows 0 auctions when absent (got min=" .. tostring(minLine) .. ", listed=" .. tostring(listedLine) .. ")")
	else
		local expSilver = tostring(math.floor(expWater / 100) % 100) .. "s"
		check(minLine ~= nil and minLine:find(expSilver, 1, true) ~= nil,
			string.format("%s: Tooltip Min Buyout includes %s (got %s)", label, expSilver, tostring(minLine)))
	end

	-- 9. MM Sell (OrderFlow.ComputeSellUnitPrice)
	local sellP, sellSrc = ns.MarketScan.OrderFlow.ComputeSellUnitPrice({
		itemID = WATER_ID,
		name = "Elemental Water",
		qty = 1,
		vendorSell = 400,
	})
	if expWater == nil then
		check(sellP == 800 and sellSrc == "vendor_fallback",
			label .. ": MM Sell uses vendor_fallback (800c) and never resurrects stale snapshot when absent, got " .. tostring(sellP) .. "/" .. tostring(sellSrc))
	else
		check(sellP == expWater and sellSrc == "market_db",
			string.format("%s: MM Sell == %s (market_db), got %s/%s", label, tostring(expWater), tostring(sellP), tostring(sellSrc)))
	end
end

-- Phase 1: Initial Snapshot (t = baseNow - 600)
seedSnapshot(baseNow - 600, 1000, 14, 250000, 2)
assertAllSurfaces("Phase 1 (Initial Snapshot 10s)", 1000, 14, 250000)

-- Phase 2: Newer Live AH via RecordLiveItemPrice (t = baseNow - 300) + non-catalog item
check(ns.MarketScan.RecordLiveItemPrice(WATER_ID, 1900, 11, { stamp = baseNow - 300, itemWide = true }) ~= false,
	"RecordLiveItemPrice accepts catalog item 7070")
check(ns.MarketScan.RecordLiveItemPrice(LENS_ID, 310000, 3, { stamp = baseNow - 300, itemWide = true }) ~= false,
	"RecordLiveItemPrice accepts crafted item 10504")
check(ns.MarketScan.RecordLiveItemPrice(NON_CATALOG_ID, 44444, 1, { stamp = baseNow - 300, itemWide = true }) ~= false,
	"RecordLiveItemPrice accepts arbitrary non-catalog itemID")
assertAllSurfaces("Phase 2 (Newer Live AH 19s)", 1900, 11, 310000)
local ncCan = ns.GetCanonicalItemPrice(NON_CATALOG_ID)
check(ncCan and ncCan.price == 44444 and ns.GetItemMarketPrice(NON_CATALOG_ID) == 44444,
	"Non-catalog item 19019 resolves to 44444c through canonical pricing")

-- Phase 3: Even Newer Snapshot (t = baseNow - 120) overrides older Live AH (t = baseNow - 300)
seedSnapshot(baseNow - 120, 1200, 18, 275000, 4)
assertAllSurfaces("Phase 3 (Newer Snapshot 12s)", 1200, 18, 275000)

-- Phase 4: Opt-in TSM Light newer (t = baseNow - 60) wins; older TSM (t = baseNow - 1000) loses to Live AH (t = baseNow - 300)
rawset(_G, "TSM_API", tsmMockAPI)
ns.SetBackgroundPriceMode("tsm")
tsmPrices[WATER_ID] = { DBMinBuyout = 1550, DBMarket = 1600, DBNumAuctions = 9 }
tsmPrices[LENS_ID] = { DBMinBuyout = 288000, DBMarket = 290000, DBNumAuctions = 5 }
tsmUpdateTs = baseNow - 60
ns.InvalidatePriceCache({ reason = "tsm" })
assertAllSurfaces("Phase 4A (Newer TSM Light 15s50c)", 1550, 9, 288000)

tsmUpdateTs = baseNow - 1000 -- older than Live AH (baseNow - 300); no 30m cutoff in Pricing!
currentNow = baseNow + 3600    -- simulate 1h passing (>30m after Live AH at baseNow - 300!)
ns.InvalidatePriceCache({ reason = "tsm" })
assertAllSurfaces("Phase 4B (Live AH >1h old still beats older TSM)", 1900, 11, 310000)

-- Phase 5: Recent Live AH 'absent' (t = currentNow) zeros listed & clears spot price everywhere
currentNow = baseNow + 3660
rawset(_G, "TSM_API", nil)
ns.SetBackgroundPriceMode("local")
seedSnapshot(currentNow - 120, 1200, 18, 275000, 4)
ns.MarketScan.RecordLiveItemPrice(WATER_ID, nil, 0, { stamp = currentNow, itemWide = true })
assertAllSurfaces("Phase 5 (Recent Live AH absent beats older Snapshot)", nil, 0, 275000)

-- Phase 6: Historical ledger immutability check
local qRes = Model.QueryLedger({ period = "30d" }, 0, 500)
local ledgerRows = (qRes and qRes.rows) or {}
local foundSell, foundBuy = false, false
for _, lr in ipairs(ledgerRows) do
	if lr.itemID == WATER_ID and lr.type == "AH_SELL" and lr.time == baseNow - 86400 then
		check(lr.unit == 99999 and lr.total == 199998, "Historical AH_SELL ledger row stayed completely immutable")
		foundSell = true
	elseif lr.itemID == WATER_ID and lr.type == "AH_BUY" and lr.time == baseNow - 7200 then
		check(lr.unit == 100 and lr.total == -200, "Historical AH_BUY ledger row stayed completely immutable")
		foundBuy = true
	end
end
check(foundSell and foundBuy, "Both seeded historical ledger rows verified untouched")

-- Phase 7: Bounded MarketScan.PruneStaleData (item #12 retention + packed strings + ahLots tier cap + maxItems cap)
do
	local MS = assert(ns.MarketScan, "ns.MarketScan exists")
	check(type(MS.PruneStaleData) == "function", "MarketScan.PruneStaleData is exposed")

	local nowTs = baseNow + 40 * 86400
	local oldTs = nowTs - 35 * 86400
	local freshTs = nowTs - 2 * 3600
	local oldDay = math.floor(oldTs / 86400)
	local freshDay = math.floor(freshTs / 86400)
	local oldLotTs = nowTs - 5 * 86400
	local freshLotTs = nowTs - 1800

	local staleID = 980001
	local packedStaleID = 980002
	local freshID = 980003
	local mixedID = 980004
	local bigLots = {}
	for i = 1, 30 do
		bigLots[i] = { price = 100 * i, qty = 2 }
	end

	local testDB = {
		ahPrices = {
			[ECON] = {
				_scannedAt = freshTs,
				[staleID] = { price = 500, lastPrice = 500, lastAt = oldTs, qty = 1, absent = false, at = oldTs },
				[packedStaleID] = { price = 600, lastPrice = 600, lastAt = oldTs, qty = 2, absent = false, at = oldTs },
				[freshID] = { price = 900, lastPrice = 900, lastAt = freshTs, qty = 5, absent = false, at = freshTs },
			},
		},
		ahHistory = {
			[ECON] = {
				_prunedAt = freshTs,
				[staleID] = { { t = oldTs, p = 500, q = 1 } },
				[packedStaleID] = MS.PackHistoryRing({ { t = oldTs, p = 600, q = 2 } }),
				[freshID] = MS.PackHistoryRing({ { t = freshTs, p = 900, q = 5 } }),
				[mixedID] = MS.PackHistoryRing({ { t = oldTs, p = 100, q = 1 }, { t = freshTs, p = 200, q = 3 } }),
			},
		},
		ahDaily = {
			[ECON] = {
				[staleID] = { { d = oldDay, minP = 500, maxP = 500, lastP = 500, lastQ = 1, maxQ = 1, at = oldTs } },
				[packedStaleID] = MS.PackDailyBuckets({ { d = oldDay, minP = 600, maxP = 600, lastP = 600, lastQ = 2, maxQ = 2, at = oldTs } }),
				[freshID] = MS.PackDailyBuckets({ { d = freshDay, minP = 900, maxP = 900, lastP = 900, lastQ = 5, maxQ = 5, at = freshTs } }),
				[mixedID] = MS.PackDailyBuckets({
					{ d = oldDay, minP = 100, maxP = 100, lastP = 100, lastQ = 1, maxQ = 1, at = oldTs },
					{ d = freshDay, minP = 200, maxP = 200, lastP = 200, lastQ = 3, maxQ = 3, at = freshTs },
				}),
			},
		},
		ahSnapshots = {
			[ECON] = {
				[staleID] = { oldTs, 500, 1 },
				[packedStaleID] = MS.PackSnapshots({ oldTs, 600, 2 }),
				[freshID] = MS.PackSnapshots({ freshTs, 900, 5 }),
				[mixedID] = MS.PackSnapshots({ oldTs, 100, 1, freshTs, 200, 3 }),
			},
		},
		ahLots = {
			[ECON] = {
				[staleID] = { at = oldLotTs, lots = { { price = 500, qty = 1 } } },
				[freshID] = { at = freshLotTs, lots = bigLots },
			},
		},
		ahLotPrev = {
			[ECON] = {
				[staleID] = { t = oldTs, p = 500, q = 1 },
				[freshID] = { t = freshTs, p = 900, q = 5 },
			},
		},
	}

	local removed, stats = MS.PruneStaleData({
		db = testDB,
		now = nowTs,
		maxAgeDays = 30,
		maxLotsDays = 3,
		maxItems = 10000,
		maxLotTiers = 20,
		deferInvalidate = true,
	})
	check(removed >= 10, "PruneStaleData removes stale entries across all stores (removed=" .. tostring(removed) .. ")")
	check(stats.prices == 2, "PruneStaleData pruned 2 stale ahPrices entries (got " .. tostring(stats.prices) .. ")")
	check(stats.history == 2, "PruneStaleData pruned 2 stale ahHistory entries (got " .. tostring(stats.history) .. ")")
	check(stats.daily == 2, "PruneStaleData pruned 2 stale ahDaily entries (got " .. tostring(stats.daily) .. ")")
	check(stats.snapshots == 2, "PruneStaleData pruned 2 stale ahSnapshots entries (got " .. tostring(stats.snapshots) .. ")")
	check(stats.lots == 1, "PruneStaleData pruned 1 stale ahLots entry (got " .. tostring(stats.lots) .. ")")
	check(stats.lotPrev == 1, "PruneStaleData pruned 1 stale ahLotPrev entry (got " .. tostring(stats.lotPrev) .. ")")
	check(stats.trimmedLotTiers == 10, "PruneStaleData trimmed 30 ahLots tiers down to 20 (trimmed=" .. tostring(stats.trimmedLotTiers) .. ")")

	-- Metadata & fresh entries preserved; mixed packed entries compacted
	check(testDB.ahPrices[ECON]._scannedAt == freshTs, "PruneStaleData preserves ahPrices._scannedAt metadata")
	check(testDB.ahHistory[ECON]._prunedAt == freshTs, "PruneStaleData preserves ahHistory._prunedAt metadata")
	check(testDB.ahPrices[ECON][staleID] == nil and testDB.ahPrices[ECON][packedStaleID] == nil, "Stale ahPrices keys deleted")
	check(testDB.ahPrices[ECON][freshID] ~= nil, "Fresh ahPrices key preserved")
	check(testDB.ahLots[ECON][staleID] == nil and #testDB.ahLots[ECON][freshID].lots == 20, "Expired ahLots deleted and fresh ahLots capped at 20 tiers")
	local mixedHist = MS.ReadHistory(testDB.ahHistory[ECON][mixedID])
	check(mixedHist and #mixedHist == 1 and mixedHist[1].t == freshTs, "Mixed packed ahHistory trimmed old points and kept fresh point")
	local mixedDaily = MS.ReadDaily(testDB.ahDaily[ECON][mixedID])
	check(mixedDaily and #mixedDaily == 1 and mixedDaily[1].d == freshDay, "Mixed packed ahDaily trimmed old day and kept fresh day")
	local mixedSnap = MS.ReadSnapshots(testDB.ahSnapshots[ECON][mixedID])
	check(mixedSnap and #mixedSnap == 3 and mixedSnap[1] == freshTs, "Mixed packed ahSnapshots trimmed old triplet and kept fresh triplet")
	check(testDB._ahStalePrunedAt == nowTs, "PruneStaleData records _ahStalePrunedAt stamp")

	-- Enforce maxItems cap (evicting oldest non-catalog items first and cascading across sibling tables)
	local capDB = {
		ahPrices = { [ECON] = {} },
		ahHistory = { [ECON] = {} },
		ahDaily = { [ECON] = {} },
		ahSnapshots = { [ECON] = {} },
		ahLots = { [ECON] = {} },
	}
	for i = 1, 10 do
		local id = 990000 + i
		local ts = nowTs - (100 - i) * 60
		capDB.ahPrices[ECON][id] = { price = 100 + i, qty = 1, at = ts, lastAt = ts }
		capDB.ahHistory[ECON][id] = { { t = ts, p = 100 + i, q = 1 } }
		capDB.ahDaily[ECON][id] = { { d = freshDay, minP = 100, maxP = 100, lastP = 100, lastQ = 1, maxQ = 1, at = ts } }
		capDB.ahSnapshots[ECON][id] = { ts, 100 + i, 1 }
		capDB.ahLots[ECON][id] = { at = ts, lots = { { price = 100 + i, qty = 1 } } }
	end
	local capRemoved, capStats = MS.PruneStaleData({
		db = capDB,
		now = nowTs,
		maxAgeDays = 30,
		maxLotsDays = 3,
		maxItems = 4,
		deferInvalidate = true,
	})
	check(capStats.prices == 6 and capRemoved == 30,
		"PruneStaleData maxItems=4 evicts 6 oldest items and cascades across all 5 tables (prices=" .. tostring(capStats.prices) .. ", total=" .. tostring(capRemoved) .. ")")
	check(capDB.ahPrices[ECON][990001] == nil and capDB.ahPrices[ECON][990006] == nil, "Oldest 6 items evicted by maxItems cap")
	check(capDB.ahPrices[ECON][990007] ~= nil and capDB.ahPrices[ECON][990010] ~= nil, "Newest 4 items retained under maxItems cap")
	check(capDB.ahLots[ECON][990001] == nil and capDB.ahLots[ECON][990010] ~= nil, "ahLots cascaded eviction matches ahPrices")

	-- CORE-001, CORE-002, CORE-010, CORE-028 Phase-1 Regressions
	-- 1) CORE-001: hoisted _ResolveItemAuctionLotQty & bucketed non-commodity item search uses lotQty (never 1/N unit price)
	check(type(MS._ResolveItemAuctionLotQty) == "function" and MS._ResolveItemAuctionLotQty == MS.CartBuyer._ResolveItemAuctionLotQty,
		"CORE-001: MarketScan._ResolveItemAuctionLotQty is hoisted and aliased on CartBuyer")
	local origCAH10 = _G.C_AuctionHouse
	local origCItem10 = _G.C_Item
	local origAHF10 = _G.AuctionHouseFrame
	local origSec10 = _G.issecretvalue
	local testItem001 = 985001
	_G.C_Item = {
		GetItemMaxStackSizeByID = function(id) return id == testItem001 and 1 or nil end,
		GetItemInfo = function() return nil end,
	}
	local bucketedItemKey = { itemID = testItem001, itemLevel = 0, itemSuffix = 0 }
	_G.C_AuctionHouse = {
		HasFullItemSearchResults = function() return true end,
		GetNumItemSearchResults = function() return 1 end,
		GetItemSearchResultInfo = function()
			return { auctionID = 77001, itemKey = bucketedItemKey, buyoutAmount = 50000, quantity = 5, containsOwnerItem = false, totalNumberOfOwners = 5 }
		end,
		GetAuctionInfoByID = function(aid) return aid == 77001 and { auctionID = 77001, quantity = 1 } or nil end,
	}
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
	MS.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", bucketedItemKey)
	local rec001 = db.ahPrices[ECON] and db.ahPrices[ECON][testItem001]
	check(rec001 and rec001.price == 50000 and rec001.qty == 5 and rec001.absent == false,
		"CORE-001: Bucketed 5x non-commodity item at 50000c/lot records unit price 50000 (not 10000) and supply qty=5")

	-- 2) CORE-010: RecordLiveItemPrice explicit itemWide=false preserved, bid-only q>0 absent=false, non-itemWide 0-qty refuses to wipe positive quote or write false absent on unseen item
	local testItem010 = 985010
	MS.RecordLiveItemPrice(testItem010, 40000, 3, { itemWide = true, deferInvalidate = true })
	check(db.ahPrices[ECON][testItem010].itemWide == true, "CORE-010: itemWide=true recorded")
	MS.RecordLiveItemPrice(testItem010, 38000, 2, { itemWide = false, deferInvalidate = true })
	check(db.ahPrices[ECON][testItem010].itemWide == false and db.ahPrices[ECON][testItem010].price == 38000,
		"CORE-010: explicit itemWide=false overrides previous itemWide=true")
	local wiped010 = MS.RecordLiveItemPrice(testItem010, nil, 0, { itemWide = false, deferInvalidate = true })
	check(wiped010 == false and db.ahPrices[ECON][testItem010].absent == false and db.ahPrices[ECON][testItem010].price == 38000,
		"CORE-010: non-itemWide 0-qty scan refuses to overwrite positive quote with absent=true")
	MS.RecordLiveItemPrice(testItem010, nil, 4, { itemWide = true, deferInvalidate = true })
	check(db.ahPrices[ECON][testItem010].absent == false and db.ahPrices[ECON][testItem010].qty == 4 and db.ahPrices[ECON][testItem010].price == nil,
		"CORE-010: bid-only q=4 price=nil sets absent=false while preserving lastPrice")

	-- CORE-010 Rework #2: unseen non-itemWide 0-qty never writes false absent; itemWide false->true upgrade marks changed=true;
	-- recordOrderBookLots blocks non-itemWide 0-result prev==nil AND allows non-itemWide sole-seller/bid-only (totalQty==0, mQty>0)
	local unseenItem010 = 985110
	db.ahPrices[ECON][unseenItem010] = nil
	local wroteUnseen010 = MS.RecordLiveItemPrice(unseenItem010, nil, 0, { itemWide = false, deferInvalidate = true })
	check(wroteUnseen010 == false and db.ahPrices[ECON][unseenItem010] == nil,
		"CORE-010 rework: RecordLiveItemPrice refuses to create absent=true on unseen item when itemWide=false")
	local upgradeItem010 = 985111
	MS.RecordLiveItemPrice(upgradeItem010, 5000, 2, { itemWide = false, deferInvalidate = true })
	local upgraded010 = MS.RecordLiveItemPrice(upgradeItem010, 5000, 2, { itemWide = true, deferInvalidate = true })
	check(upgraded010 == true and db.ahPrices[ECON][upgradeItem010].itemWide == true,
		"CORE-010 rework: RecordLiveItemPrice treats itemWide false->true transition at same stamp as changed=true")

	local origAhVariants10 = db.ahVariants
	db.ahVariants = { [ECON] = { [985112] = true, [985113] = true } }
	db.ahPrices[ECON][985112] = nil
	local zeroVarKey = { itemID = 985112, itemLevel = 0, itemSuffix = 0 }
	_G.C_AuctionHouse = {
		HasFullItemSearchResults = function() return true end,
		GetNumItemSearchResults = function() return 0 end,
		GetItemSearchResultInfo = function() return nil end,
	}
	MS.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", zeroVarKey)
	check(db.ahPrices[ECON][985112] == nil,
		"CORE-010 rework: recordOrderBookLots ignores non-itemWide 0-result scan when prev==nil")

	db.ahPrices[ECON][985113] = { price = 10000, lastPrice = 10000, lastAt = freshTs - 60, qty = 5, absent = false, at = freshTs - 60, itemWide = false }
	db.ahLots[ECON][985113] = { at = freshTs - 60, lots = { { price = 10000, qty = 5 } } }
	local soleSellerKey = { itemID = 985113, itemLevel = 0, itemSuffix = 0 }
	_G.C_Item = {
		GetItemMaxStackSizeByID = function(id) return id == 985113 and 1 or nil end,
		GetItemInfo = function() return nil end,
	}
	_G.C_AuctionHouse = {
		HasFullItemSearchResults = function() return true end,
		GetNumItemSearchResults = function() return 1 end,
		GetItemSearchResultInfo = function()
			return { auctionID = 77113, itemKey = soleSellerKey, buyoutAmount = 25000, quantity = 2, containsOwnerItem = true, totalNumberOfOwners = 1 }
		end,
		GetAuctionInfoByID = function(aid) return aid == 77113 and { auctionID = 77113, quantity = 1 } or nil end,
	}
	MS.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", soleSellerKey)
	local recSole = db.ahPrices[ECON][985113]
	local lotsSole = db.ahLots[ECON][985113]
	check(recSole and recSole.absent == false and recSole.price == 25000 and recSole.qty == 2 and recSole.itemWide == false
		and lotsSole and type(lotsSole.lots) == "table" and #lotsSole.lots == 0,
		"CORE-010 rework: recordOrderBookLots updates sole-seller (totalQty==0, mQty>0) and clears stale competitor lots even when itemWide=false")

	-- CORE-010 Rework #1: finishMarketScan protects incomplete non-catalog entries, preserves bid-only non-catalog tracked entries, and marks truly missing tracked items absent
	local origCTimer10 = _G.C_Timer
	local origAhDaily10 = db.ahDaily
	local origAhHistory10 = db.ahHistory
	local origAhSnaps10 = db.ahSnapshots
	db.ahDaily = { [ECON] = {} }
	db.ahHistory = { [ECON] = {} }
	db.ahSnapshots = { [ECON] = {} }
	local incNonCatID = 985101
	local bidNonCatID = 985102
	local missNonCatID = 985103
	local posNonCatID = 985104
	db.ahPrices[ECON][incNonCatID] = { price = 12345, lastPrice = 12345, lastAt = freshTs - 300, qty = 6, absent = false, at = freshTs - 300, itemWide = true }
	db.ahPrices[ECON][bidNonCatID] = { price = 22222, lastPrice = 22222, lastAt = freshTs - 300, qty = 2, absent = false, at = freshTs - 300, itemWide = true }
	db.ahPrices[ECON][missNonCatID] = { price = 33333, lastPrice = 33333, lastAt = freshTs - 300, qty = 3, absent = false, at = freshTs - 300, itemWide = true }
	db.ahPrices[ECON][posNonCatID] = { price = 9999, lastPrice = 9999, lastAt = freshTs - 300, qty = 1, absent = false, at = freshTs - 300, itemWide = true }
	local secretPriceSentinel = {}
	_G.issecretvalue = function(v) return v == secretPriceSentinel end
	_G.C_Timer = {
		NewTimer = function() return { Cancel = function() end } end,
	}
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	local browseRows10 = {
		{ itemKey = { itemID = incNonCatID, itemLevel = 0, itemSuffix = 0 }, totalQuantity = 5, minPrice = secretPriceSentinel },
		{ itemKey = { itemID = bidNonCatID, itemLevel = 0, itemSuffix = 0 }, totalQuantity = 4, minPrice = 0 },
		{ itemKey = { itemID = posNonCatID, itemLevel = 0, itemSuffix = 0 }, totalQuantity = 3, minPrice = 7700 },
	}
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		SendBrowseQuery = function() end,
		GetBrowseResults = function() return browseRows10 end,
		HasFullBrowseResults = function() return true end,
	}
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
	local startedScan10 = app.refreshAllMarketValues()
	check(startedScan10 == true, "CORE-010 rework: full browse scan starts for non-catalog finishMarketScan verification")
	MS.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	local recInc10 = db.ahPrices[ECON][incNonCatID]
	local recBid10 = db.ahPrices[ECON][bidNonCatID]
	local recMiss10 = db.ahPrices[ECON][missNonCatID]
	local recPos10 = db.ahPrices[ECON][posNonCatID]
	local bidDaily10 = MS.ReadDaily(db.ahDaily[ECON][bidNonCatID])
	check(recInc10 and recInc10.price == 12345 and recInc10.qty == 6 and recInc10.absent == false,
		"CORE-010 rework: finishMarketScan leaves incomplete non-catalog entry untouched instead of wiping to absent")
	check(recBid10 and recBid10.price == nil and recBid10.lastPrice == 22222 and recBid10.qty == 4 and recBid10.absent == false and recBid10.itemWide == true,
		"CORE-010 rework: finishMarketScan records bid-only tracked non-catalog entry with price=nil, qty=4, absent=false, preserving lastPrice")
	check(bidDaily10 and #bidDaily10 >= 1 and bidDaily10[#bidDaily10].lastQ == 4 and bidDaily10[#bidDaily10].maxQ == 4,
		"CORE-010 rework: finishMarketScan records (0, 4) history/daily for bid-only tracked non-catalog entry")
	check(recMiss10 and recMiss10.absent == true and recMiss10.qty == 0 and recMiss10.itemWide == true and recMiss10.lastPrice == 33333,
		"CORE-010 rework: finishMarketScan marks truly absent non-catalog tracked item absent=true, qty=0, itemWide=true")
	check(recPos10 and recPos10.price == 7700 and recPos10.qty == 3 and recPos10.absent == false and recPos10.itemWide == true,
		"CORE-010 rework: finishMarketScan updates positive non-catalog tracked entry")
	_G.C_Timer = origCTimer10
	db.ahDaily = origAhDaily10
	db.ahHistory = origAhHistory10
	db.ahSnapshots = origAhSnaps10
	db.ahVariants = origAhVariants10

	-- 3) CORE-028: BuildLiveMacroFallback("auto") resolves sentinel, respects IsLocalSnapshotSuppressed, PruneStaleData prunes root numeric keys
	local rootPruneDB = {
		ahPrices = {
			[991234] = { price = 100, lastPrice = 100, lastAt = oldTs, qty = 1, absent = false, at = oldTs },
			[ECON] = { [freshID] = { price = 900, lastPrice = 900, lastAt = freshTs, qty = 5, absent = false, at = freshTs } },
		},
	}
	local rootRemoved, rootStats = MS.PruneStaleData({ db = rootPruneDB, now = nowTs, maxAgeDays = 30, deferInvalidate = true })
	check(rootRemoved == 1 and rootStats.prices == 1 and rootPruneDB.ahPrices[991234] == nil and rootPruneDB.ahPrices[ECON][freshID] ~= nil,
		"CORE-028: PruneStaleData prunes root-level numeric legacy keys without disturbing economy tables")
	local macroAuto = MS.BuildLiveMacroFallback("auto")
	check(type(macroAuto) == "table" and macroAuto.d and macroAuto.d.all and (macroAuto.d.all.cur.itemCount or 0) > 0,
		"CORE-028: BuildLiveMacroFallback('auto') resolves sentinel to active economy instead of indexing ahPrices['auto']")
	local origSuppressFn = ns.IsLocalSnapshotSuppressed
	local origSnapParsed28 = ns.snapshotParsed
	local origAhPrices28 = db.ahPrices
	db.ahPrices = { [ECON] = {} }
	ns.snapshotParsed = { [ECON] = { [995555] = { minBuyout = 1234, qty = 5, updatedAt = freshTs } } }
	ns.IsLocalSnapshotSuppressed = function() return true end
	local macroSuppressed = MS.BuildLiveMacroFallback(ECON)
	check(macroSuppressed and macroSuppressed.d and macroSuppressed.d.all and macroSuppressed.d.all.cur.itemCount == 0,
		"CORE-028: BuildLiveMacroFallback respects IsLocalSnapshotSuppressed() and skips snapshotParsed")
	ns.IsLocalSnapshotSuppressed = origSuppressFn
	ns.snapshotParsed = origSnapParsed28
	db.ahPrices = origAhPrices28
	_G.C_AuctionHouse = origCAH10
	_G.C_Item = origCItem10
	_G.AuctionHouseFrame = origAHF10
	_G.issecretvalue = origSec10
end

-- Phase-2 P1 Performance regression tests: CORE-036 & CORE-038 (MarketScan side)
do
	local MS = assert(ns.MarketScan, "ns.MarketScan exists")
	local origCTimerP2 = _G.C_Timer
	local origCAHP2 = _G.C_AuctionHouse
	local origAHFP2 = _G.AuctionHouseFrame
	local origTimeP2 = _G.time
	local origAhPricesP2 = db.ahPrices
	local origAhDailyP2 = db.ahDaily
	local origAhHistoryP2 = db.ahHistory
	local origAhSnapsP2 = db.ahSnapshots
	local origAhLotsP2 = db.ahLots
	local origAhLotPrevP2 = db.ahLotPrev
	local origSnapRawP2 = ns.snapshotRaw
	local origRefreshP2 = app.refresh

	-- 1) CORE-036: stepPostScanWork CHUNK_SIZE=50 + trend-overlay invalidation without wiping SuperListCache
	local p2Now = (type(origTimeP2) == "function" and origTimeP2()) or 1775000000
	_G.time = function() return p2Now end
	db.ahPrices = { [ECON] = {} }
	db.ahDaily = { [ECON] = {} }
	db.ahHistory = { [ECON] = { _prunedAt = p2Now } }
	db.ahSnapshots = { [ECON] = {} }
	db.ahLots = { [ECON] = {} }
	db.ahLotPrev = { [ECON] = {} }
	ns.snapshotRaw = { [ECON] = { heat7x24OverlayCache = { stale = 1 }, heat24OverlayCache = { stale = 1 } } }
	local queuedTimers36 = {}
	_G.C_Timer = {
		After = function(delay, fn)
			queuedTimers36[#queuedTimers36 + 1] = { delay = delay, fn = fn }
		end,
		NewTimer = function() return { Cancel = function() end } end,
	}
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	local browseRows36 = {}
	local trackIDs36 = {}
	for cid in pairs(ns.ALL_CATALOG_IDS or {}) do
		db.ahPrices[ECON][cid] = { price = nil, qty = 0, absent = true, at = p2Now - 600, itemWide = true }
	end
	for i = 1, 115 do
		local id = 986000 + i
		trackIDs36[i] = id
		db.ahPrices[ECON][id] = { price = 1000, lastPrice = 1000, lastAt = p2Now - 600, qty = 2, absent = false, at = p2Now - 600, itemWide = true }
		browseRows36[i] = { itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0 }, totalQuantity = 5, minPrice = 1500 + i }
	end
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		SendBrowseQuery = function() end,
		GetBrowseResults = function() return browseRows36 end,
		HasFullBrowseResults = function() return true end,
	}
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
	check(app.refreshAllMarketValues() == true, "CORE-036: full browse scan starts for 50-item post-scan chunk test")
	MS.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	local syncWritten36 = 0
	for i = 1, #trackIDs36 do
		if db.ahDaily[ECON][trackIDs36[i]] ~= nil then
			syncWritten36 = syncWritten36 + 1
		end
	end
	check(syncWritten36 > 0 and syncWritten36 <= 50 and #queuedTimers36 >= 1,
		"CORE-036: stepPostScanWork writes <=50 items synchronously on frame 0 and defers remainder (sync=" .. tostring(syncWritten36) .. ")")
	local epochAfterSync36 = ns.priceCacheEpoch
	local itemRevAfterSync36 = ns.priceItemRevision
	local trendRevBefore36 = MS.trendRevision or 0
	ns.snapshotRaw[ECON].heat7x24OverlayCache = { warm = 1 }
	ns.snapshotRaw[ECON].heat24OverlayCache = { warm = 1 }
	local safety36 = 0
	while #queuedTimers36 > 0 and safety36 < 20 do
		safety36 = safety36 + 1
		local batch = queuedTimers36
		queuedTimers36 = {}
		for i = 1, #batch do
			if batch[i].delay == 0 then batch[i].fn() end
		end
	end
	local finalWritten36 = 0
	for i = 1, #trackIDs36 do
		if db.ahDaily[ECON][trackIDs36[i]] ~= nil then
			finalWritten36 = finalWritten36 + 1
		end
	end
	check(finalWritten36 == #trackIDs36,
		"CORE-036: all 115 post-scan history items complete across deferred chunks (got " .. tostring(finalWritten36) .. ")")
	check(ns.priceCacheEpoch == epochAfterSync36 and ns.priceItemRevision == itemRevAfterSync36,
		"CORE-036: async stepPostScanWork completion does NOT bump priceCacheEpoch/priceItemRevision (preserves SuperListCache)")
	check((MS.trendRevision or 0) > trendRevBefore36
		and ns.snapshotRaw[ECON].heat7x24OverlayCache == nil
		and ns.snapshotRaw[ECON].heat24OverlayCache == nil,
		"CORE-036: async stepPostScanWork completion invalidates trend overlays and bumps MarketScan.trendRevision")

	-- 2) CORE-036: recordHistorySnapshot skips table.sort on monotonic newer dayIndex and still sorts out-of-order inserts
	local sortCalls36 = 0
	local origTableSort36 = table.sort
	table.sort = function(...)
		sortCalls36 = sortCalls36 + 1
		return origTableSort36(...)
	end
	local monoID = 986901
	local baseDayTs = math.floor(p2Now / 86400) * 86400 + 3600
	_G.time = function() return baseDayTs - 2 * 86400 end
	MS.RecordLiveItemPrice(monoID, 5000, 10, { itemWide = true, recordHistory = true, deferInvalidate = true })
	_G.time = function() return baseDayTs - 1 * 86400 end
	MS.RecordLiveItemPrice(monoID, 5100, 12, { itemWide = true, recordHistory = true, deferInvalidate = true })
	_G.time = function() return baseDayTs end
	MS.RecordLiveItemPrice(monoID, 5200, 14, { itemWide = true, recordHistory = true, deferInvalidate = true })
	check(sortCalls36 == 0,
		"CORE-036: recordHistorySnapshot performs 0 table.sort calls for chronological dayIndex inserts (got " .. tostring(sortCalls36) .. ")")
	local oooID = 986902
	local baseDayIdx = math.floor(baseDayTs / 86400)
	db.ahDaily[ECON][oooID] = {
		{ d = baseDayIdx - 3, minP = 4800, maxP = 4800, lastP = 4800, maxQ = 5, lastQ = 5, at = baseDayTs - 3 * 86400 },
		{ d = baseDayIdx, minP = 5200, maxP = 5200, lastP = 5200, maxQ = 10, lastQ = 10, at = baseDayTs },
	}
	_G.time = function() return baseDayTs - 1 * 86400 end
	MS.RecordLiveItemPrice(oooID, 4900, 8, { itemWide = true, recordHistory = true, deferInvalidate = true })
	table.sort = origTableSort36
	local oooBuckets = MS.ReadDaily(db.ahDaily[ECON][oooID])
	check(sortCalls36 == 1 and oooBuckets and #oooBuckets == 3
		and oooBuckets[1].d == baseDayIdx - 3 and oooBuckets[2].d == baseDayIdx - 1 and oooBuckets[3].d == baseDayIdx,
		"CORE-036: recordHistorySnapshot sorts out-of-order older dayIndex inserts cleanly (sorts=" .. tostring(sortCalls36) .. ")")
	_G.time = function() return p2Now end

	-- 3) CORE-036: PruneStaleData zero-decode packed fast path, cap-skip, chunked execution, and runIdlePrune bagScan guard
	local staleTs36 = p2Now - 40 * 86400
	local freshTs36 = p2Now - 600
	local staleDay36 = math.floor(staleTs36 / 86400)
	local freshDay36 = math.floor(freshTs36 / 86400)
	local fastDB36 = {
		ahHistory = { [ECON] = {} },
		ahDaily = { [ECON] = {} },
		ahSnapshots = { [ECON] = {} },
	}
	for i = 1, 10 do
		local id = 987000 + i
		fastDB36.ahHistory[ECON][id] = MS.PackHistoryRing({ { t = freshTs36, p = 1000, q = 3 } })
		fastDB36.ahDaily[ECON][id] = MS.PackDailyBuckets({ { d = freshDay36, minP = 1000, maxP = 1000, lastP = 1000, maxQ = 3, lastQ = 3, at = freshTs36 } })
		fastDB36.ahSnapshots[ECON][id] = MS.PackSnapshots({ freshTs36, 1000, 3 })
	end
	for i = 11, 15 do
		local id = 987000 + i
		fastDB36.ahHistory[ECON][id] = MS.PackHistoryRing({ { t = staleTs36, p = 500, q = 1 } })
		fastDB36.ahDaily[ECON][id] = MS.PackDailyBuckets({ { d = staleDay36, minP = 500, maxP = 500, lastP = 500, maxQ = 1, lastQ = 1, at = staleTs36 } })
		fastDB36.ahSnapshots[ECON][id] = MS.PackSnapshots({ staleTs36, 500, 1 })
	end
	local origGmatch36 = string.gmatch
	local gmatchCalls36 = 0
	string.gmatch = function(...)
		gmatchCalls36 = gmatchCalls36 + 1
		return origGmatch36(...)
	end
	local remFast36, stFast36 = MS.PruneStaleData({ db = fastDB36, econKey = ECON, now = p2Now, deferInvalidate = true })
	string.gmatch = origGmatch36
	check(gmatchCalls36 == 0 and remFast36 == 15 and stFast36.history == 5 and stFast36.daily == 5 and stFast36.snapshots == 5
		and fastDB36.ahHistory[ECON][987001] ~= nil and fastDB36.ahHistory[ECON][987011] == nil,
		"CORE-036: PruneStaleData uses zero-gmatch fast path on all-fresh/all-stale packed entries (gmatch=" .. tostring(gmatchCalls36) .. ", rem=" .. tostring(remFast36) .. ")")

	-- Mixed stale+fresh packed entry repacks cleanly keeping only fresh points
	local mixDB36 = {
		ahHistory = { [ECON] = { [987100] = MS.PackHistoryRing({ { t = staleTs36, p = 100, q = 1 }, { t = freshTs36, p = 900, q = 4 } }) } },
		ahDaily = { [ECON] = { [987100] = MS.PackDailyBuckets({ { d = staleDay36, minP = 100, maxP = 100, lastP = 100, maxQ = 1, lastQ = 1, at = staleTs36 }, { d = freshDay36, minP = 900, maxP = 900, lastP = 900, maxQ = 4, lastQ = 4, at = freshTs36 } }) } },
		ahSnapshots = { [ECON] = { [987100] = MS.PackSnapshots({ staleTs36, 100, 1, freshTs36, 900, 4 }) } },
	}
	MS.PruneStaleData({ db = mixDB36, econKey = ECON, now = p2Now, deferInvalidate = true })
	local mixH = MS.ReadHistory(mixDB36.ahHistory[ECON][987100])
	local mixD = MS.ReadDaily(mixDB36.ahDaily[ECON][987100])
	local mixS = MS.ReadSnapshots(mixDB36.ahSnapshots[ECON][987100])
	check(type(mixDB36.ahHistory[ECON][987100]) == "string" and #mixH == 1 and mixH[1].p == 900
		and type(mixDB36.ahDaily[ECON][987100]) == "string" and #mixD == 1 and mixD[1].d == freshDay36
		and type(mixDB36.ahSnapshots[ECON][987100]) == "string" and #mixS == 3 and mixS[2] == 900,
		"CORE-036: PruneStaleData repacks mixed stale+fresh packed entries preserving only fresh records")

	-- Chunked PruneStaleData splits work across C_Timer.After(0) frames and fires onComplete
	local chunkDB36 = { ahPrices = { [ECON] = {} } }
	for i = 1, 70 do
		chunkDB36.ahPrices[ECON][988000 + i] = { price = 100, lastPrice = 100, lastAt = staleTs36, qty = 1, absent = false, at = staleTs36 }
	end
	queuedTimers36 = {}
	local chunkDoneRem, chunkDoneAsync = nil, nil
	local _, _, isAsync36 = MS.PruneStaleData({
		db = chunkDB36,
		econKey = ECON,
		now = p2Now,
		chunked = true,
		chunkSize = 25,
		deferInvalidate = true,
		onComplete = function(rem, _, ranAsync)
			chunkDoneRem = rem
			chunkDoneAsync = ranAsync
		end,
	})
	check(isAsync36 == true and #queuedTimers36 == 1 and chunkDoneRem == nil,
		"CORE-036: chunked PruneStaleData yields after chunkSize=25 and queues continuation timer")
	local safetyP = 0
	while #queuedTimers36 > 0 and safetyP < 10 do
		safetyP = safetyP + 1
		local batch = queuedTimers36
		queuedTimers36 = {}
		for i = 1, #batch do batch[i].fn() end
	end
	check(chunkDoneRem == 70 and chunkDoneAsync == true and next(chunkDB36.ahPrices[ECON]) == nil,
		"CORE-036: chunked PruneStaleData completes all 70 stale removals and invokes onComplete(70, stats, true)")

	-- runIdlePrune defers when HasActiveBagScan() is true
	local origHasBagScan36 = MS.HasActiveBagScan
	MS.HasActiveBagScan = function() return true end
	db._ahStalePrunedAt = 0
	queuedTimers36 = {}
	if type(MS._RunIdlePrune) == "function" then
		MS._RunIdlePrune()
	end
	check(#queuedTimers36 == 1 and queuedTimers36[1].delay == 15.0 and db._ahStalePrunedAt == 0,
		"CORE-036: runIdlePrune defers by 15s when MarketScan.HasActiveBagScan() is true")
	MS.HasActiveBagScan = origHasBagScan36

	-- 4) CORE-038: GetLocalVelocity shared empty constant + GetState / GetQuickRefreshState table reuse
	local vCold1 = MS.GetLocalVelocity(989111, "nonexistent:economy")
	local vCold2 = MS.GetLocalVelocity(989112, "nonexistent:economy")
	check(vCold1 == vCold2 and vCold1.scanPairs == 0 and vCold1.confidence == "None",
		"CORE-038: GetLocalVelocity returns shared read-only empty constant when ahHistory[econ] is missing")
	local stView1 = MS.GetState()
	local stView2 = MS.GetState()
	check(stView1 == stView2, "CORE-038: MarketScan.GetState reuses cached view table across calls")

	-- 5) CORE-038: GetQuickRefreshState table reuse + AUCTION_HOUSE_CLOSED coalesces multiple scan/refresh cancellations into 1 app.refresh()
	local refreshCalls38 = 0
	app.refresh = function() refreshCalls38 = refreshCalls38 + 1 end
	queuedTimers36 = {}
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
	_G.C_AuctionHouse.SendSearchQuery = function() end
	_G.C_AuctionHouse.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
	app.refreshAllMarketValues()
	local qrStarted38 = MS.StartScopedQuickRefresh({ 986001 }, { scopeKey = "cart", label = "Cart" })
	local qrView1 = MS.GetQuickRefreshState("cart")
	local qrView2 = MS.GetQuickRefreshState("cart")
	check(qrStarted38 == true and qrView1 ~= nil and qrView1 == qrView2,
		"CORE-038: MarketScan.GetQuickRefreshState reuses cached per-scope view table while active")
	refreshCalls38 = 0
	queuedTimers36 = {}
	MS.HandleEvent("AUCTION_HOUSE_CLOSED")
	check(refreshCalls38 == 0 and #queuedTimers36 >= 1,
		"CORE-038: AUCTION_HOUSE_CLOSED defers scan/quick-refresh app.refresh() into coalesced timer (sync=" .. tostring(refreshCalls38) .. ")")
	for i = 1, #queuedTimers36 do
		if queuedTimers36[i].delay == 0 then queuedTimers36[i].fn() end
	end
	check(refreshCalls38 == 1,
		"CORE-038: AUCTION_HOUSE_CLOSED coalesces multiple scan cancellations into exactly 1 app.refresh() (got " .. tostring(refreshCalls38) .. ")")

	-- Restore Phase-2 test globals and DB
	app.refresh = origRefreshP2
	ns.snapshotRaw = origSnapRawP2
	db.ahPrices = origAhPricesP2
	db.ahDaily = origAhDailyP2
	db.ahHistory = origAhHistoryP2
	db.ahSnapshots = origAhSnapsP2
	db.ahLots = origAhLotsP2
	db.ahLotPrev = origAhLotPrevP2
	_G.time = origTimeP2
	_G.C_Timer = origCTimerP2
	_G.C_AuctionHouse = origCAHP2
	_G.AuctionHouseFrame = origAHFP2
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
end

-- Cleanup restored state
app.panel:Hide()
_G.time = origTime
rawset(_G, "TSM_API", origTSM)
_G.MerchantMasterLedgerDB = origLedger
Store.Init()
if hostEnv.mockVendorSell then
	hostEnv.mockVendorSell[WATER_ID] = origMockVendor
	hostEnv.mockVendorSell[LENS_ID] = origMockVendorLens
end
ns.snapshotRaw = origSnapRaw
ns.snapshotParsed = origSnapParsed
ns.snapshotHeatmapCache = origSnapHeat
db.ahPrices = origAhPrices
db.ahLots = origAhLots
db.priceSource = origPriceSource
db.backgroundPriceMode = origBgMode
db.useTSMPrices = origUseTsm
db.lastRefreshAt = origLastRefresh
db.ttMarketEnabled = origTtEnabled
db.ttMinBuyout = origTtMin
db.ttListedCount = origTtListed
db.ttPriceFormat = origTtFmt
db.ttModifier = origTtMod
app.char.bags = origCharBags
app.char.bank = origCharBank
app.char.mail = origCharMail
app.char.gear = origCharGear
app.char.bought = origCharBought
app.char.boundBags = origCharBoundBags
if W.Clear then W.Clear() end
ns.InvalidatePriceCache()

print(string.format("PASS: price_sync_unified (%d assertions, 0 failures)", assertions))
