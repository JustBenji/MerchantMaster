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

-- Phase-3 P2/P3 Math & Chart regression tests: CORE-049-MS, CORE-051-MS, CORE-053, CORE-054, CORE-064
do
	local MS = assert(ns.MarketScan, "ns.MarketScan exists")
	local OF = assert(MS.OrderFlow, "MarketScan.OrderFlow exists")
	local CB = assert(MS.CartBuyer, "MarketScan.CartBuyer exists")
	local origTimeP3 = _G.time
	local origAhPricesP3 = db.ahPrices
	local origAhDailyP3 = db.ahDaily
	local origAhHistoryP3 = db.ahHistory
	local origAhSnapsP3 = db.ahSnapshots
	local origAhLotsP3 = db.ahLots
	local origLiveGlobP3 = db.liveVendorBuyGlobal
	local origLiveVendP3 = db.liveVendorBuy
	local origSnapParsedP3 = ns.snapshotParsed
	local origSnapSupP3 = ns.IsLocalSnapshotSuppressed
	local origQuerySnapP3 = ns.QueryLocalSnapshot
	local origGetHeatStripP3 = ns.Pricing.GetItemHeatStrip24h
	local origGetHeatmapP3 = ns.Pricing.GetItemHeatmap
	local origGetHist24P3 = ns.Pricing.GetItemSnapshotHist24
	local origGetHist7dP3 = ns.Pricing.GetItemSnapshotHist7d
	local origHasHist24P3 = ns.Pricing.HasSnapshotHist24
	local origHasHist7dP3 = ns.Pricing.HasSnapshotHist7d
	local origGetMetaP3 = ns.Pricing.GetSnapshotMeta
	local origGetBagCountP3 = app.getBagCountByID
	local origCAHP3 = _G.C_AuctionHouse
	local origAHFP3 = _G.AuctionHouseFrame
	local origMerchP3 = _G.MerchantFrame
	local origGetMoneyP3 = _G.GetMoney
	local origVendorChoiceP3 = ns.GetVendorVsAHChoice
	local origSecP3 = _G.issecretvalue
	local origVendorReagP3 = ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[989401]
	local origMockVendSellP3 = hostEnv.mockVendorSell and hostEnv.mockVendorSell[989049]

	local p3Now = 1797000000
	_G.time = function() return p3Now end

	-- 1) CORE-049-MS: Dynamic Neutral AH cut in GetSellConfirmationWarning + totalListedCopper vs totalEarnedCopper
	if hostEnv.mockVendorSell then hostEnv.mockVendorSell[989049] = 200 end
	local sellItem49 = { itemID = 989049, name = "Test Cut Item", channel = "ah", vendorSell = 200, qty = 1, totalQty = 2, remaining = 2, isCommodity = true }
	local wrFaction, wmFaction = OF.GetSellConfirmationWarning(sellItem49, { qty = 1, unitPrice = 230, econKey = "Normal-Horde" })
	check(wrFaction == nil, "CORE-049-MS: Faction 5% AH cut allows 230c vs 200c vendor (net=218c)")
	local wrNeutral, wmNeutral = OF.GetSellConfirmationWarning(sellItem49, { qty = 1, unitPrice = 230, econKey = "Normal-Horde:neutral" })
	check(wrNeutral == "below_vendor" and type(wmNeutral) == "string" and wmNeutral:find("15% AH cut", 1, true) ~= nil,
		"CORE-049-MS: Neutral 15% AH cut warns below_vendor at 230c vs 200c vendor (got " .. tostring(wrNeutral) .. " / " .. tostring(wmNeutral) .. ")")
	local wrNeutralExact = OF.GetSellConfirmationWarning(sellItem49, { qty = 1, unitPrice = 236, econKey = "Normal-Horde:neutral" })
	check(wrNeutralExact == nil, "CORE-049-MS: Neutral 15% AH cut allows floor(236*0.85)=200 >= 200")
	if hostEnv.mockVendorSell then hostEnv.mockVendorSell[989049] = 85 end
	local wrNeutralFloat = OF.GetSellConfirmationWarning({ itemID = 989049, name = "Float Check", channel = "ah", vendorSell = 85, qty = 1, isCommodity = true }, { qty = 1, unitPrice = 100, econKey = "Normal-Horde:neutral" })
	check(wrNeutralFloat == nil, "CORE-049-MS: Neutral 15% AH cut avoids float drift on 100c*0.85=85c == 85c vendor")

	OF.ClearSavedState()
	local sl49 = OF.GetState().stages.sell
	sl49.items = { { itemID = 989049, name = "Test Cut Item", channel = "ah", totalQty = 5, soldQty = 0, remaining = 5, unitPrice = 500, isCommodity = true, status = "pending" } }
	sl49.pendingPost = { itemIndex = 1, itemID = 989049, name = "Test Cut Item", qty = 2, unitPrice = 500, isCommodity = true, state = "posting", multisellCreated = 2, beforeBags = 5 }
	MS.HandleEvent("AUCTION_MULTISELL_FAILURE")
	local stSell49 = OF.GetStageStats("sell")
	check(stSell49.earnedCopper == 0 and stSell49.listedCopper == 1000 and sl49.totalEarnedCopper == 0 and sl49.totalListedCopper == 1000,
		"CORE-049-MS: AH multisell post tracks listedCopper=1000 separately from realized vendor earnedCopper=0")

	-- 2) CORE-051-MS: OrderFlow.LookupVendorHint reads db.liveVendorBuyGlobal[itemID]
	db.liveVendorBuy = { [989051] = { vendorName = "Wrong Dead Table", npcID = 111 } }
	db.liveVendorBuyGlobal = { [989051] = { basePrice = 50, limited = false, repEligible = false, vendorName = "Global Vendor NPC", npcID = 4242 } }
	local hint51, npc51 = OF.LookupVendorHint(989051)
	check(hint51 == "Global Vendor NPC" and npc51 == 4242,
		"CORE-051-MS: LookupVendorHint reads db.liveVendorBuyGlobal[itemID] (got " .. tostring(hint51) .. ", " .. tostring(npc51) .. ")")

	-- 3) CORE-053(1): buildLiveMacroFallback uses real daily/snapshot ref, skips absent, derives lots from ahLots/qty, flags empty segments
	local curDay53 = math.floor(p3Now / 86400)
	local secretVal53 = {}
	_G.issecretvalue = function(v) return v == secretVal53 end
	ns.IsLocalSnapshotSuppressed = function() return true end
	db.ahPrices = {
		[ECON] = {
			[22786] = { price = 15000, qty = 25, at = p3Now, absent = false },
			[22787] = { price = 99999, lastPrice = 99999, qty = 0, at = p3Now, absent = true },
			[22788] = { price = secretVal53, qty = 5, at = p3Now, absent = false },
		},
	}
	db.ahDaily = {
		[ECON] = {
			[22786] = { { d = curDay53 - 2, lastP = 8000, lastQ = 10 }, { d = curDay53 - 1, lastP = 12000, lastQ = 12 } },
		},
	}
	db.ahLots = {
		[ECON] = {
			[22786] = { at = p3Now, lots = { { price = 15000, qty = 10 }, { price = 16000, qty = 8 }, { price = 17000, qty = 7 } } },
		},
	}
	local fb53 = MS.BuildLiveMacroFallback(ECON)
	check(fb53 and fb53.d and fb53.d.all and fb53.d.all.cur.itemCount == 1
		and fb53.d.all.cur.idx10 == 1500 and fb53.d.all.cur.lots == 3 and fb53.d.all.isEmpty == false,
		"CORE-053(1): BuildLiveMacroFallback skips absent/secret, computes idx10=1500 from prior-day mean 10000, and derives lots=3 from ahLots (got idx10="
			.. tostring(fb53 and fb53.d and fb53.d.all and fb53.d.all.cur.idx10) .. ", lots=" .. tostring(fb53 and fb53.d and fb53.d.all and fb53.d.all.cur.lots) .. ")")
	check(fb53.d.ores and fb53.d.ores.isEmpty == true and fb53.d.ores.cur.itemCount == 0 and #fb53.d.ores.idx10 == 0,
		"CORE-053(1): Empty fallback segment flags isEmpty=true and emits empty idx10={} instead of {1000}")
	_G.issecretvalue = origSecP3

	-- 4) CORE-053(2): GetItemTrend24h hourly velocity prorates cross-hour dt/drops & bridges snapshot hours
	local hBase = math.floor(p3Now / 3600) - 5
	local t0 = hBase * 3600 + 900          -- hBase + 15m (45m = 2700s in hBase)
	local t2 = (hBase + 2) * 3600 + 1800   -- hBase+2 + 30m (30m = 1800s in hBase+2); dt = 8100s (2.25h)
	db.ahSnapshots = { [ECON] = { [989053] = { t0, 1000, 50, t2, 1100, 32 } } } -- drop=18, w=1.0 -> 192/day
	db.ahHistory = { [ECON] = {} }
	db.ahDaily = { [ECON] = {} }
	ns.IsLocalSnapshotSuppressed = function() return false end
	ns.Pricing.GetItemSnapshotHist24 = function(id)
		if id == 989053 then return { prices = { [hBase + 1] = 1050 } } end
		return nil
	end
	local tr24Bridge = MS.GetItemTrend24h(989053, ECON, (hBase + 2) * 3600 + 2400)
	local byH53 = {}
	for _, pt in ipairs(tr24Bridge.points or {}) do byH53[pt.h] = pt end
	check(byH53[hBase] and byH53[hBase].salesPerDay and math.abs(byH53[hBase].salesPerDay - 192.0) < 1e-6
		and byH53[hBase + 1] and byH53[hBase + 1].source == "snapshot" and byH53[hBase + 1].salesPerDay == nil
		and byH53[hBase + 2] and byH53[hBase + 2].salesPerDay and math.abs(byH53[hBase + 2].salesPerDay - 192.0) < 1e-6,
		"CORE-053(2): GetItemTrend24h tracks lastLiveObs across snapshot hour and prorates cross-hour velocity to 192/day on both live hours")
	ns.Pricing.GetItemSnapshotHist24 = origGetHist24P3

	-- 5) CORE-053(3): trendResult computes trendPct on 2..6 live days while preserving hasFullWeek=false
	ns.IsLocalSnapshotSuppressed = function() return true end
	db.ahDaily[ECON][989054] = {
		{ d = curDay53 - 1, minP = 300, maxP = 300, lastP = 300, maxQ = 4, lastQ = 4, at = p3Now - 86400 },
		{ d = curDay53, minP = 200, maxP = 200, lastP = 200, maxQ = 5, lastQ = 5, at = p3Now },
	}
	local tr7Partial = MS.GetItemTrend7d(989054, ECON, p3Now)
	check(tr7Partial.daysCollected == 2 and tr7Partial.hasFullWeek == false
		and tr7Partial.direction == "down" and tr7Partial.trendPct and math.abs(tr7Partial.trendPct + (100 / 3)) < 1e-6,
		"CORE-053(3): GetItemTrend7d computes trendPct=-33.33% and direction='down' on 2 live days while keeping hasFullWeek=false")

	-- 6) CORE-053(4): GetLocalVelocity honors explicit nowOverride 3rd parameter
	local oldBase53 = p3Now - 10 * 86400
	db.ahHistory[ECON][989055] = {
		{ t = oldBase53 - 7200, p = 1000, q = 30 },
		{ t = oldBase53 - 3600, p = 1100, q = 20 },
		{ t = oldBase53 - 600,  p = 1200, q = 10 },
	}
	local velWall = MS.GetLocalVelocity(989055, ECON)
	local velOv = MS.GetLocalVelocity(989055, ECON, oldBase53)
	check(velWall.scanPairs == 0 and velOv.scanPairs == 2 and velOv.clearsPerDay and velOv.clearsPerDay > 0,
		"CORE-053(4): GetLocalVelocity honors 3rd param nowOverride when wall-clock time() is >72h ahead")

	-- 7) CORE-053(5): app.searchAH & openWanted handle signed negative suffixID and block itemWide overwrite when suffixID~=0
	db.ahPrices[ECON][989056] = { price = 50000, lastPrice = 50000, lastAt = p3Now - 60, qty = 4, absent = false, at = p3Now - 60, itemWide = true }
	_G.AuctionHouseFrame = {
		IsShown = function() return true end,
		SearchBar = { SetSearchText = function() end, StartSearch = function() end },
		SelectBrowseResult = function() end,
	}
	local browseRows53 = {
		{ itemKey = { itemID = 989056, itemLevel = 70, itemSuffix = -18 }, totalQuantity = 0, minPrice = 0 },
	}
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		GetBrowseResults = function() return browseRows53 end,
		HasFullBrowseResults = function() return true end,
	}
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
	app.searchAH("Suffixed TBC Item", 1, 989056, { fromArmory = true, suffixID = -18 })
	check(app.wanted and app.wanted.suffixID == -18,
		"CORE-053(5): app.searchAH preserves signed negative TBC suffixID (-18)")
	app.wanted.open = true
	app.wanted.unrestricted = true
	MS.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(db.ahPrices[ECON][989056].price == 50000 and db.ahPrices[ECON][989056].absent == false,
		"CORE-053(5): openWanted with suffixID~=-0 sets unrestricted=false and never wipes item-wide ahPrices to absent")

	-- 8) CORE-053(6): doesSellItemMatchFromKey checks targetKey.itemLevel for battle pets without battlepet: link & signed itemSuffix
	local petOrigLink = "|cff0070dd|Hbattlepet:123:25:3:1500:300:250:0|h[Test Pet]|h|r"
	check(OF.DoesSellItemMatchFromKey(nil, petOrigLink, { battlePetSpeciesID = 123, itemLevel = 1 }, nil) == false,
		"CORE-053(6): battle pet level 25 rejects targetKey.itemLevel=1 when targetLink is nil")
	check(OF.DoesSellItemMatchFromKey(nil, petOrigLink, { battlePetSpeciesID = 123, itemLevel = 25 }, nil) == true,
		"CORE-053(6): battle pet level 25 matches targetKey.itemLevel=25 when targetLink is nil")
	check(OF.DoesSellItemMatchFromKey({ itemLevel = 70, itemSuffix = -18 }, nil, { itemLevel = 70, itemSuffix = -5 }, nil) == false,
		"CORE-053(6): non-pet equipment distinguishes signed negative itemSuffix (-18 vs -5)")

	-- 9) CORE-054(1)+(2)+(3)+(4)+(5)+(6): OrderFlow/CartBuyer math & attribution fixes
	local mockBags54 = {}
	app.getBagCountByID = function(id) return mockBags54[id] or 0 end
	-- 54(1): RefreshCollectForCurrentChar stamps bags rows for looted AH buys + stays idempotent across 2 refreshes
	OF.ClearSavedState()
	OF.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "g54", name = "Goal54", itemID = 989400, qty = 1, sourceKind = "craft_order", sourceLabel = "Craft Order" },
		{ indent = 1, mainGroupKey = "g54", name = "Mat54", itemID = 989402, qty = 50, ownedUsed = 10, ahUnitPrice = 100, categoryName = "Goal54", sourceKind = "craft_order", sourceLabel = "Craft Order" },
	}, {
		title = "Test54",
		ownershipProvider = function(id)
			if id == 989402 then return { bags = 0, bank = 0, mail = 10, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	CB.MarkBought(1) -- 50 AH added onto 10 owned mail -> 60 mail (_ahAddedQty=50)
	mockBags54[989402] = 25 -- player loots 25 into bags (10 owned + 15 AH), 35 AH left in mail
	local prov54 = function(id)
		if id == 989402 then return { bags = 25, bank = 0, mail = 35, alts = {} } end
		return { bags = 0, bank = 0, mail = 0, alts = {} }
	end
	OF.RefreshCollectForCurrentChar({ silent = true, skipLiveScan = true, ownershipProvider = prov54 })
	local dest54a = OF.GetAllDestinations()
	OF.RefreshCollectForCurrentChar({ silent = true, skipLiveScan = true, ownershipProvider = prov54 })
	local dest54b = OF.GetAllDestinations()
	local bagsRow54, mailRow54
	for _, it in ipairs(OF.GetState().stages.collect.items) do
		if it.source == "bags" then bagsRow54 = it elseif it.source == "mail" then mailRow54 = it end
	end
	check(bagsRow54 and bagsRow54.purchasedFromAH == true and bagsRow54._ahAddedQty == 15
		and mailRow54 and mailRow54._ahAddedQty == 35
		and #dest54a == 1 and dest54a[1].totalUnits == 61
		and #dest54b == 1 and dest54b[1].totalUnits == 61,
		"CORE-054(1): RefreshCollectForCurrentChar stamps bags _ahAddedQty=15, prevents double-count (50+10+1=61 not 76), and is idempotent across 2 refreshes (got "
			.. tostring(dest54b[1] and dest54b[1].totalUnits) .. ")")

	-- 54(2): GetAllDestinations scales craft by outputsPerCraft, decrements doneCount across provList, excludes skipped from boughtUnits
	OF.ClearSavedState()
	local st54 = OF.GetState().stages
	st54.craft.tasks = {
		{
			taskKey = "t54", itemID = 989410, name = "MultiPotion", outputsPerCraft = 2,
			neededOutputs = 6, neededCrafts = 3, completedCrafts = 1, remainingCrafts = 2, status = "pending",
			provenance = {
				{ qty = 3, targetName = "DestA", sourceKind = "craft_order", sourceLabel = "Craft" },
				{ qty = 3, targetName = "DestB", sourceKind = "craft_order", sourceLabel = "Craft" },
			},
		},
	}
	st54.ah.items = {
		{
			itemID = 989411, name = "SkippedMat", needed = 5, bought = 0, remaining = 5, unitPrice = 100, status = "skipped",
			provenance = { { qty = 5, targetName = "DestA", sourceKind = "craft_order", sourceLabel = "Craft" } },
		},
	}
	OF.GetState().destCache = nil
	local d54_2 = OF.GetAllDestinations()
	local byName54 = {}
	for _, d in ipairs(d54_2) do byName54[d.targetName] = d end
	check(byName54.DestA and byName54.DestB
		and byName54.DestA.boughtUnits == 2 and byName54.DestB.boughtUnits == 0
		and byName54.DestA.boughtItems == 1,
		"CORE-054(2): GetAllDestinations scales craft doneCount*outputsPerCraft (2), decrements across provList (2+0), and excludes skipped units from boughtUnits while keeping boughtItems resolved")

	-- 54(3): MoveAHItemToVendor scales moved & retained provenance, uses totalPrice=unitPrice*remaining, and shifts directBuy/pendingExternalBid indices
	OF.ClearSavedState()
	local ah54 = OF.GetState().stages.ah
	local v54 = OF.GetState().stages.vendor
	ns.GetVendorVsAHChoice = function() return { isVendorItem = true, route = "vendor", vendorUnit = 40, ahUnit = 100 } end
	ah54.items = {
		{ itemID = 989420, name = "RemoveMe", needed = 4, bought = 0, remaining = 4, unitPrice = 100, totalPrice = 400, status = "pending",
			provenance = { { qty = 4, targetName = "MoveGoal", sourceKind = "shopping", sourceLabel = "Shopping" } } },
		{ itemID = 989421, name = "PartialMove", needed = 10, bought = 4, remaining = 6, unitPrice = 100, totalPrice = 600, status = "pending",
			provenance = { { qty = 10, targetName = "MoveGoal", sourceKind = "shopping", sourceLabel = "Shopping" } } },
	}
	ah54.directBuy = { index = 2, itemID = 989421, state = "quoting" }
	ah54.pendingExternalBid = { index = 2, itemID = 989421 }
	OF.MoveAHItemToVendor(1)
	check(ah54.directBuy and ah54.directBuy.index == 1 and ah54.pendingExternalBid and ah54.pendingExternalBid.index == 1,
		"CORE-054(3): MoveAHItemToVendor shifts directBuy.index and pendingExternalBid.index when removing earlier AH item")
	ah54.directBuy = nil
	ah54.pendingExternalBid = nil
	OF.MoveAHItemToVendor(1) -- partial move: bought=4 stays in AH (totalPrice=0), remaining=6 moves to Vendor
	local dest54_3 = OF.GetAllDestinations()
	check(ah54.items[1].needed == 4 and ah54.items[1].remaining == 0 and ah54.items[1].totalPrice == 0
		and ah54.items[1].provenance[1].qty == 4
		and v54.items[#v54.items].needed == 6 and v54.items[#v54.items].totalPrice == 240
		and v54.items[#v54.items].provenance[1].qty == 6
		and #dest54_3 == 1 and dest54_3[1].totalUnits == 14,
		"CORE-054(3): Partial MoveAHItemToVendor scales moved (6) & retained (4) provenance and sets totalPrice=unitPrice*remaining")
	ns.GetVendorVsAHChoice = origVendorChoiceP3

	-- 54(4): LoadFromShoppingRows routes VENDOR_REAGENTS owned-deficits to vItems and merges provenance case-insensitively
	ns.VENDOR_REAGENTS = ns.VENDOR_REAGENTS or {}
	ns.VENDOR_REAGENTS[989401] = 25
	OF.ClearSavedState()
	OF.LoadFromShoppingRows({
		{ name = "AH Mat", itemID = 989403, qty = 2, ahUnitPrice = 50, categoryName = "GoalOne" },
		{ name = "ah mat", itemID = 989403, qty = 0, ownedUsed = 5, categoryName = "GoalTwo" },
		{ name = "Vendor Flux", itemID = 989401, qty = 0, ownedUsed = 5, categoryName = "GoalTwo" },
	}, {
		title = "Deficit Routing",
		ownershipProvider = function(id)
			if id == 989403 or id == 989401 then return { bags = 2, bank = 0, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	local stDef54 = OF.GetState().stages
	check(#stDef54.vendor.items == 1 and stDef54.vendor.items[1].itemID == 989401 and stDef54.vendor.items[1].needed == 3
		and #stDef54.ah.items == 1 and stDef54.ah.items[1].needed == 5 and #stDef54.ah.items[1].provenance == 2,
		"CORE-054(4): LoadFromShoppingRows routes VENDOR_REAGENTS deficit (3) to vItems and merges AH deficit provenance case-insensitively")
	ns.VENDOR_REAGENTS[989401] = origVendorReagP3

	-- 54(5): OnBagUpdateDelayed does NOT charge vSt.spentCopper for unstocked item without matching pendingBuy
	OF.ClearSavedState()
	local v54_5 = OF.GetState().stages.vendor
	_G.MerchantFrame = { IsShown = function() return true end }
	OF.GetState().env.atVendor = true
	mockBags54[989450] = 0
	v54_5.baselineBagQty = { [989450] = 0 }
	v54_5.items = { { itemID = 989450, name = "OtherVendorMat", needed = 5, bought = 0, remaining = 5, unitPrice = 100, inStockHere = false, status = "pending" } }
	v54_5.pendingBuy = nil
	v54_5.spentCopper = 0
	mockBags54[989450] = 3
	OF.OnBagUpdateDelayed()
	check(v54_5.items[1].bought == 3 and v54_5.items[1].remaining == 2 and v54_5.spentCopper == 0,
		"CORE-054(5): OnBagUpdateDelayed reconciles remaining without charging spentCopper for unstocked item with no pendingBuy (spent=" .. tostring(v54_5.spentCopper) .. ")")
	_G.MerchantFrame = nil
	OF.GetState().env.atVendor = false

	-- 54(6): StartDirectBuy cheap commodity (<20c) gets >= buyQty copper tolerance (not 0c)
	OF.ClearSavedState()
	local ah54_6 = OF.GetState().stages.ah
	ah54_6.items = { { itemID = 989460, name = "CheapDust", needed = 2, bought = 0, remaining = 2, liveKind = "commodity", liveUnit = 5, liveAvailQty = 10, liveTotal = 10, status = "pending" } }
	ah54_6.activeIndex = 1
	local origCTimer54 = _G.C_Timer
	_G.C_Timer = { After = function() end, NewTimer = function() return { Cancel = function() end } end }
	_G.GetMoney = function() return 100000 end
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		StartCommoditiesPurchase = function() end,
	}
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
	local okDB54, errDB54 = CB.StartDirectBuy(1)
	check(okDB54 == true and ah54_6.directBuy and ah54_6.directBuy.maxTotal == 12,
		"CORE-054(6): StartDirectBuy grants max(expected+buyQty, ceil(expected*1.05)) tolerance on cheap <20c items (ok="
			.. tostring(okDB54) .. ", err=" .. tostring(errDB54) .. ", maxTotal=" .. tostring(ah54_6.directBuy and ah54_6.directBuy.maxTotal) .. ")")
	_G.C_Timer = origCTimer54
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end

	-- 10) CORE-064: GetItemTrend24h and GetItemTrend7d resolve fallback clockHour/dow via ns.Pricing.ResolveDowHour
	ns.IsLocalSnapshotSuppressed = function() return false end
	db.ahSnapshots = { [ECON] = {} }
	db.ahHistory = { [ECON] = {} }
	db.ahDaily = { [ECON] = {} }
	ns.Pricing.GetItemSnapshotHist24 = function() return nil end
	ns.Pricing.GetItemSnapshotHist7d = function() return nil end
	ns.Pricing.HasSnapshotHist24 = function() return false end
	ns.Pricing.HasSnapshotHist7d = function() return false end
	ns.Pricing.GetSnapshotMeta = function() return { hist24Count = 0, hist7dCount = 0 } end
	-- UTC 2026-12-13 00:00:00 (Sunday, ISO dow=7, UTC hour=0) with tzOffsetMin = +720 (+12h -> hour=12) and tzOffsetMin = -720 (-12h -> Sat dow=6 at UTC noon? No, use +720 at UTC 12:00 -> next day ISO dow=1!)
	local sunNoonDay = math.floor(1797163200 / 86400) -- 2026-12-13 12:00:00 UTC (Sunday, dow=7); +720m -> Monday 00:00 (dow=1)!
	local sunMidnightTs = sunNoonDay * 86400
	local hourlyMap64 = {}
	for hr = 0, 23 do hourlyMap64[hr] = 1000 + hr * 100 end
	local dailyMap64 = {}
	for dIdx = 1, 7 do dailyMap64[dIdx] = { avgPrice = dIdx * 1000, avgQty = 5 } end
	ns.Pricing.GetItemHeatStrip24h = function(id)
		if id == 989064 then return { hourly = hourlyMap64, avgQty = 4, tzOffsetMin = 720 } end
		return nil
	end
	ns.Pricing.GetItemHeatmap = function(id)
		if id == 989064 then return { daily = dailyMap64, hourly = {}, tzOffsetMin = 720 } end
		return nil
	end
	local tr24Tz = MS.GetItemTrend24h(989064, ECON, sunMidnightTs) -- curHour = sunNoonDay * 24 (UTC 00:00 -> +12h = hour 12 -> price 2200)
	local lastPt24Tz = tr24Tz.points and tr24Tz.points[#tr24Tz.points]
	check(lastPt24Tz and lastPt24Tz.price == 2200,
		"CORE-064: GetItemTrend24h resolves fallback clockHour via ResolveDowHour(tzOffsetMin=+720 -> hour 12 -> 2200, got " .. tostring(lastPt24Tz and lastPt24Tz.price) .. ")")
	local tr7Tz = MS.GetItemTrend7d(989064, ECON, sunMidnightTs + 43200) -- last day is Sunday; +12h at noon -> Monday (dow=1 -> price 1000, not Sunday dow=7 -> 7000!)
	local lastPt7Tz = tr7Tz.points and tr7Tz.points[#tr7Tz.points]
	check(lastPt7Tz and lastPt7Tz.price == 1000,
		"CORE-064: GetItemTrend7d resolves fallback dow via ResolveDowHour(tzOffsetMin=+720 -> dow 1 -> 1000, got " .. tostring(lastPt7Tz and lastPt7Tz.price) .. ")")

	-- Restore Phase-3 test state
	OF.ClearSavedState()
	if hostEnv.mockVendorSell then hostEnv.mockVendorSell[989049] = origMockVendSellP3 end
	ns.GetVendorVsAHChoice = origVendorChoiceP3
	ns.IsLocalSnapshotSuppressed = origSnapSupP3
	ns.QueryLocalSnapshot = origQuerySnapP3
	ns.Pricing.GetItemHeatStrip24h = origGetHeatStripP3
	ns.Pricing.GetItemHeatmap = origGetHeatmapP3
	ns.Pricing.GetItemSnapshotHist24 = origGetHist24P3
	ns.Pricing.GetItemSnapshotHist7d = origGetHist7dP3
	ns.Pricing.HasSnapshotHist24 = origHasHist24P3
	ns.Pricing.HasSnapshotHist7d = origHasHist7dP3
	ns.Pricing.GetSnapshotMeta = origGetMetaP3
	app.getBagCountByID = origGetBagCountP3
	_G.C_AuctionHouse = origCAHP3
	_G.AuctionHouseFrame = origAHFP3
	_G.MerchantFrame = origMerchP3
	_G.GetMoney = origGetMoneyP3
	_G.issecretvalue = origSecP3
	_G.time = origTimeP3
	ns.snapshotParsed = origSnapParsedP3
	db.ahPrices = origAhPricesP3
	db.ahDaily = origAhDailyP3
	db.ahHistory = origAhHistoryP3
	db.ahSnapshots = origAhSnapsP3
	db.ahLots = origAhLotsP3
	db.liveVendorBuyGlobal = origLiveGlobP3
	db.liveVendorBuy = origLiveVendP3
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
