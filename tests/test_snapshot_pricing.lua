local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, frames, hostEnv = dofile(S .. "host_fixture.lua")
local db = MerchantMasterDB

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

local B32_ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
local function encB32(num)
	num = math.floor(num or 0)
	if num <= 0 then return "0" end
	local digits = {}
	while num > 0 do
		local rem = num % 32
		digits[#digits + 1] = string.sub(B32_ALPHABET, rem + 1, rem + 1)
		num = math.floor(num / 32)
	end
	local out = {}
	for i = #digits, 1, -1 do
		out[#out + 1] = digits[i]
	end
	return table.concat(out)
end

-- Save globals/hooks to restore cleanly at end
local origTSM = _G.TSM_API
local origAuctionator = _G.Auctionator
local origAucAdvanced = _G.AucAdvanced
local origTime = _G.time
local origPriceSource = db.priceSource
local origEnableLegacy = db.enableLegacyPriceAddons
local origEconomy = db.economy
local origAhPrices = db.ahPrices
local origEconSnapshots = db.econSnapshots
local origAhLots = db.ahLots
local origAhSnapshots = db.ahSnapshots
local origAhDaily = db.ahDaily
local origAhHistory = db.ahHistory
local origTsmLastUpdate = db.tsmLastUpdate
local origTsmSynced = ns.tsmSyncedEconomies

local nowTs = 1795300000
_G.time = function() return nowTs end

-- Ensure active economy is Normal-Horde (default in host_fixture)
db.economy = "auto"
db.priceSource = "auto"
db.ahPrices = {}
db.econSnapshots = {}
db.ahLots = {}
db.ahSnapshots = {}
db.ahDaily = {}
db.ahHistory = {}
db.tsmLastUpdate = nil
ns.ahPrices = {}
ns.tsmRawAppHelper = {}
ns.tsmParsedEconomies = {}
ns.tsmSyncedEconomies = {}
ns.snapshotRaw = {}
ns.snapshotParsed = {}
ns.snapshotHeatmapCache = {}
ns.InvalidateEconomyDetectCache()
ns.InvalidatePriceCache()

local activeEcon = ns.CurrentEconomyInfo()
check(activeEcon.effectiveKey == "Normal-Horde" and activeEcon.isActive == true,
	"Expected active economy Normal-Horde, got " .. tostring(activeEcon.effectiveKey))

-- 1. Global entrypoint & PRICE_SOURCES registration
check(_G.MERCHANTMASTER_LOAD_SNAPSHOTS == ns.IngestSnapshotData,
	"_G.MERCHANTMASTER_LOAD_SNAPSHOTS must point to ns.IngestSnapshotData")
check(ns.Pricing.IngestSnapshotData == ns.IngestSnapshotData,
	"ns.Pricing.IngestSnapshotData must point to ns.IngestSnapshotData")

local foundSnapshotSource = nil
for _, s in ipairs(ns.PRICE_SOURCES) do
	if s.key == "snapshot" then
		foundSnapshotSource = s
		break
	end
end
check(foundSnapshotSource ~= nil, "ns.PRICE_SOURCES must include key='snapshot'")
check(foundSnapshotSource.label == "Local Snapshot" and foundSnapshotSource.short == "Snapshot",
	"Snapshot price source label/short mismatch")

-- 2. Safe META sandbox: reject global mutation / code execution / bytecode
_G._MM_SANDBOX_PROBE = nil
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Evil-Horde", [[_MM_SANDBOX_PROBE = 1; return {v=1,updatedAt=123}]])
check(_G._MM_SANDBOX_PROBE == nil, "META sandbox must not mutate globals")
check(ns.Pricing.GetSnapshotMeta("Evil-Horde") == nil, "Invalid META attempting global write must be rejected or isolated")
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Evil-Horde", "\027LuaQ\000")
check(ns.Pricing.GetSnapshotMeta("Evil-Horde") == nil, "Binary Lua bytecode META must be rejected")
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Evil-Horde", [[return os.time()]])
check(ns.Pricing.GetSnapshotMeta("Evil-Horde") == nil, "META referencing os global must fail safely")

-- 3. Valid META, multi-chunk LATEST, HEAT24, HEAT7X24 ingestion
local hordeUpdatedAt = 1795296000
local hugePrice = 2500000000 -- > 2^30 (7-char Base32 split decoder test)

_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"META",
	"Normal-Horde",
	string.format([[return {v=1,updatedAt=%d,source="tsm",windowDays=30,itemCount=4,heatmapCount=2}]], hordeUpdatedAt)
)

local metaHorde = ns.Pricing.GetSnapshotMeta()
check(metaHorde ~= nil, "GetSnapshotMeta() should return active economy metadata")
check(metaHorde.updatedAt == hordeUpdatedAt, "meta.updatedAt mismatch")
check(metaHorde.source == "tsm", "meta.source mismatch")
check(metaHorde.windowDays == 30, "meta.windowDays mismatch")
check(metaHorde.itemCount == 4, "meta.itemCount mismatch")
check(metaHorde.heatmapCount == 2, "meta.heatmapCount mismatch")
-- Returned copy must not mutate internal state
metaHorde.itemCount = 999999
check(ns.Pricing.GetSnapshotMeta().itemCount == 4, "GetSnapshotMeta must return an isolated copy")

-- LATEST chunk 1 + chunk 2
local latestChunk1 = table.concat({
	-- Black Lotus (13468): min=87694, mkt=89983, hist=81855, qty=134, num=42, tsDelta=600
	table.concat({ "13468:" .. encB32(87694), encB32(89983), encB32(81855), encB32(134), encB32(42), encB32(600) }, ","),
	-- Test item 95001: min=5400, mkt=6000, hist=5800, qty=77, num=19, tsDelta=0
	table.concat({ "95001:" .. encB32(5400), encB32(6000), encB32(5800), encB32(77), encB32(19), encB32(0) }, ","),
}, ";") .. ";"

local latestChunk2 = table.concat({
	-- Test item 95003: min=0 (absent), mkt=12345, hist=11000, qty=0, num=15, tsDelta=120
	table.concat({ "95003:0", encB32(12345), encB32(11000), "0", encB32(15), encB32(120) }, ","),
	-- Test item 95004: huge > 2^30 price
	table.concat({ "95004:" .. encB32(hugePrice), encB32(hugePrice), "0", encB32(3), encB32(3), "0" }, ","),
	-- Test item 95005: historical only (no minBuyout or marketValue)
	table.concat({ "95005:0", "0", encB32(4321), "0", "0", "0" }, ","),
}, ";")

_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "Normal-Horde", latestChunk1)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "Normal-Horde", latestChunk2)

-- Alliance economy snapshot for cross-economy tests
local allianceUpdatedAt = 1795295000
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"META",
	"Normal-Alliance",
	string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=1}]], allianceUpdatedAt)
)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"LATEST",
	"Normal-Alliance",
	table.concat({ "95001:" .. encB32(7100), encB32(7500), encB32(7000), encB32(25), encB32(11), encB32(30) }, ",")
)

-- Verify QueryLocalSnapshot & 6-char Base32 overflow decoding
local pLotus, recLotus = ns.QueryLocalSnapshot(13468)
check(pLotus == 87694, "Black Lotus snapshot minBuyout expected 87694, got " .. tostring(pLotus))
check(recLotus.minBuyout == 87694 and recLotus.marketValue == 89983 and recLotus.historical == 81855,
	"Black Lotus snapshot price fields mismatch")
check(recLotus.qty == 134 and recLotus.numAuctions == 42, "Black Lotus snapshot qty/numAuctions mismatch")
check(recLotus.updatedAt == hordeUpdatedAt - 600, "Black Lotus updatedAt delta mismatch: " .. tostring(recLotus.updatedAt))
check(recLotus.source == "tsm", "Black Lotus source mismatch")

local pNoMin, recNoMin = ns.QueryLocalSnapshot(95003)
check(pNoMin == 12345 and recNoMin.minBuyout == nil and recNoMin.marketValue == 12345,
	"minBuyout=0 must fall back to marketValue (12345), got " .. tostring(pNoMin))

local pHuge = ns.QueryLocalSnapshot(95004)
check(pHuge == hugePrice, "7-char Base32 > 2^30 price mismatch: expected " .. hugePrice .. ", got " .. tostring(pHuge))

local pMiss, recMiss = ns.QueryLocalSnapshot(999888)
check(pMiss == nil and recMiss == nil, "Missing item must return nil, nil")

-- Cross-economy QueryLocalSnapshot override
local pAlli, recAlli = ns.QueryLocalSnapshot(95001, "Normal-Alliance")
check(pAlli == 7100 and recAlli.qty == 25 and recAlli.source == "blizzard",
	"Cross-economy QueryLocalSnapshot failed: got " .. tostring(pAlli))
check(recAlli.updatedAt == allianceUpdatedAt - 30, "Alliance updatedAt delta mismatch")

-- 4. Explicit priceSource = "snapshot" (active + cross-economy)
local mockTSM = { [95001] = { dbminbuyout = 4000, dbmarket = 4500, dbnumauctions = 9 } }
_G.TSM_API = {
	GetCustomPriceValue = function(expr, itemStr)
		local id = tonumber(tostring(itemStr):match("i:(%d+)"))
		local row = id and mockTSM[id]
		return row and row[expr] or nil
	end,
}
local mockAuctionator = { [95001] = 6100, [95002] = 6200 }
_G.Auctionator = {
	API = {
		v1 = {
			GetAuctionPriceByItemID = function(_, id) return mockAuctionator[id] end,
		},
	},
}
_G.AucAdvanced = nil

db.ahPrices["Normal-Horde"] = {
	[95001] = { price = 3000, qty = 5, at = nowTs - 60 },
	[95002] = { price = 6500, qty = 4, at = nowTs - 3600 },
}
db.ahPrices["Normal-Alliance"] = {
	[95001] = { price = 8800, qty = 2, at = allianceUpdatedAt - 600 },
}

db.priceSource = "snapshot"
ns.InvalidatePriceCache()
local sp, ssrc, sstk = ns.GetItemMarketPrice(95001)
check(sp == 5400 and ssrc == "Snapshot" and sstk == 77,
	"Explicit snapshot mode active mismatch: " .. tostring(sp) .. " / " .. tostring(ssrc) .. " / " .. tostring(sstk))

local missP, missSrc, missStk = ns.GetItemMarketPrice(95002)
check(missP == nil and missSrc == nil and missStk == nil, "Explicit snapshot mode missing item must return nil")

-- Explicit snapshot mode on cross-economy
db.economy = "Normal-Alliance"
ns.InvalidatePriceCache()
local cp, csrc, cstk = ns.GetItemMarketPrice(95001)
check(cp == 7100 and csrc == "Snapshot (Normal-Alliance)" and cstk == 25,
	"Explicit snapshot mode cross-economy mismatch: " .. tostring(cp) .. " / " .. tostring(csrc) .. " / " .. tostring(cstk))

-- 5. Freshness helpers & Auto fallback priority (Pure Standalone: Live AH vs Snapshot newest-wins)
do
-- At nowTs=1795300000 and hordeUpdatedAt=1795296000, ageSec=4000 <= 5400 (90m) -> FRESH!
local isFreshH, ageH, metaFreshH = ns.Pricing.IsSnapshotFresh("Normal-Horde")
check(isFreshH == true and ageH == 4000 and metaFreshH and metaFreshH.updatedAt == hordeUpdatedAt,
	"IsSnapshotFresh should report true at 4000s age, got " .. tostring(isFreshH) .. " / " .. tostring(ageH))
local isFreshTight = ns.Pricing.IsSnapshotFresh("Normal-Horde", 1800)
check(isFreshTight == false, "IsSnapshotFresh with 1800s maxAgeSec should report false at 4000s age")
check(ns.Pricing.ShouldPreferSnapshotOverTSM == nil, "Legacy ShouldPreferSnapshotOverTSM removed in pure standalone mode")
check(ns.Pricing.IsSnapshotFresh("Unknown-Horde") == false, "Missing economy snapshot must not be fresh")

db.economy = "auto"
db.priceSource = "auto"
ns.InvalidatePriceCache()

-- 5a. Fresh Live AH (newer than Snapshot) wins #1
local p1, src1 = ns.GetItemMarketPrice(95001)
check(p1 == 3000 and src1 == "Live AH", "Auto: newer Live AH should win, got " .. tostring(p1) .. " / " .. tostring(src1))

-- 5b. Older Live AH + newer Snapshot -> Snapshot wins (TSM / Auctionator ignored!)
db.ahPrices["Normal-Horde"][95001].at = hordeUpdatedAt - 600
ns.InvalidatePriceCache()
local pFreshSnap, srcFreshSnap, stkFreshSnap = ns.GetItemMarketPrice(95001)
check(pFreshSnap == 5400 and srcFreshSnap == "Snapshot" and stkFreshSnap == 77,
	"Auto: newer Local Snapshot should beat older Live AH & ignore TSM, got " .. tostring(pFreshSnap) .. " / " .. tostring(srcFreshSnap) .. " / " .. tostring(stkFreshSnap))

-- 5b2. Legacy db.priceSource values ("tsm_min", "tsm_market", "auctionator", "auctioneer") normalize cleanly to "auto"
db.priceSource = "tsm_min"
ns.InvalidatePriceCache()
local pExpMin, srcExpMin = ns.GetItemMarketPrice(95001)
check(pExpMin == 5400 and srcExpMin == "Snapshot" and db.priceSource == "auto",
	"Legacy tsm_min normalizes to auto and resolves Snapshot, got " .. tostring(pExpMin) .. " / " .. tostring(db.priceSource))
db.priceSource = "tsm_market"
ns.InvalidatePriceCache()
local pExpMkt, srcExpMkt = ns.GetItemMarketPrice(95001)
check(pExpMkt == 5400 and srcExpMkt == "Snapshot" and db.priceSource == "auto",
	"Legacy tsm_market normalizes to auto and resolves Snapshot, got " .. tostring(pExpMkt) .. " / " .. tostring(db.priceSource))
db.priceSource = "auto"
ns.InvalidatePriceCache()

-- 5b3. Snapshot true qty (77) wins in GetNumListed (TSM ignored)
local nlFreshSnap = ns.GetNumListed(95001)
check(nlFreshSnap == 77, "GetNumListed should return Snapshot true qty (77), got " .. tostring(nlFreshSnap))

-- 5c. Item not in Snapshot -> Saved AH Scan wins (Auctionator ignored)
local origNowTs = nowTs
nowTs = hordeUpdatedAt + 7200 -- 2h old
ns.InvalidatePriceCache()
local p6, src6 = ns.GetItemMarketPrice(95002)
check(p6 == 6500 and src6 == "Saved AH Scan", "Auto: Saved AH should win when Snapshot lacks item (Auctionator ignored), got " .. tostring(p6) .. " / " .. tostring(src6))

-- Restore nowTs for remaining tests
nowTs = origNowTs

-- 5h. Cross-economy Auto fallback: Snapshot beats stale Saved AH
db.economy = "Normal-Alliance"
ns.InvalidatePriceCache()
local pCross, srcCross, stkCross = ns.GetItemMarketPrice(95001)
check(pCross == 7100 and srcCross == "Snapshot (Normal-Alliance)" and stkCross == 25,
	"Auto cross-economy: Snapshot should beat stale Saved AH, got " .. tostring(pCross) .. " / " .. tostring(srcCross))

-- 5i. GetFallbackMarketPrice & GetLastKnownAHPrice
local fbCross, fbCrossSrc = ns.GetFallbackMarketPrice(95001)
check(fbCross == 7100 and fbCrossSrc == "Snapshot (Normal-Alliance)",
	"GetFallbackMarketPrice cross-economy mismatch: " .. tostring(fbCross) .. " / " .. tostring(fbCrossSrc))

db.economy = "auto"
ns.InvalidatePriceCache()
local fbAct, fbActSrc = ns.GetFallbackMarketPrice(95001)
check(fbAct == 5400 and fbActSrc == "Snapshot",
	"GetFallbackMarketPrice active mismatch: " .. tostring(fbAct) .. " / " .. tostring(fbActSrc))

-- Remove ahPrices for 95001 and 95005 to verify GetLastKnownAHPrice falls through to Snapshot
db.ahPrices["Normal-Horde"][95001] = nil
ns.InvalidatePriceCache()
local lk1, lkSrc1 = ns.GetLastKnownAHPrice(95001)
check(lk1 == 5400 and lkSrc1 == "Snapshot",
	"GetLastKnownAHPrice active should resolve Snapshot, got " .. tostring(lk1) .. " / " .. tostring(lkSrc1))
local lkHist, lkHistSrc = ns.GetLastKnownAHPrice(95005)
check(lkHist == 4321 and lkHistSrc == "Snapshot",
	"GetLastKnownAHPrice should use historical-only snapshot record, got " .. tostring(lkHist) .. " / " .. tostring(lkHistSrc))

-- 6. GetNumListed standalone priority: Snapshot qty / numAuctions (TSM ignored)
nowTs = hordeUpdatedAt + 7200
ns.InvalidatePriceCache()
local nlSnap = ns.GetNumListed(95001)
check(nlSnap == 77, "GetNumListed should resolve snapRec.qty (77) and ignore TSM, got " .. tostring(nlSnap))

-- qty=0, numAuctions=15 -> falls back to numAuctions (15)
local nlNumA = ns.GetNumListed(95003)
check(nlNumA == 15, "GetNumListed should use numAuctions (15) when qty is 0, got " .. tostring(nlNumA))

-- Cross-economy GetNumListed falls back to Alliance snapRec.qty (25)
db.economy = "Normal-Alliance"
ns.InvalidatePriceCache()
local nlCross = ns.GetNumListed(95001)
check(nlCross == 25, "Cross-economy GetNumListed should fall back to snapRec.qty (25), got " .. tostring(nlCross))

nowTs = origNowTs
db.economy = "auto"
ns.InvalidatePriceCache()
end

-- 7. HEAT24 & GetItemHeatStrip24h
local newUpdatedAt
do
local hours24 = {}
for h = 0, 23 do
	if h == 0 then
		hours24[#hours24 + 1] = encB32(82000)
	elseif h == 12 then
		hours24[#hours24 + 1] = encB32(88000)
	elseif h == 23 then
		hours24[#hours24 + 1] = encB32(95000)
	else
		hours24[#hours24 + 1] = ""
	end
end
-- Slot 29 -> dow0 = 1 (dow=2 Tue), hour = 5; Slot 167 -> dow0 = 6 (dow=7 Sun), hour = 23
local heat24Blob = table.concat({
	"13468:" .. table.concat({
		encB32(88000), encB32(88500), encB32(120), encB32(14), encB32(48),
		"29", encB32(80000), "167", encB32(96000),
	}, ",") .. "|" .. table.concat(hours24, ","),
	-- Item 95001 with absent bestBuy/bestSell (-1)
	"95001:" .. table.concat({
		encB32(5400), encB32(5500), encB32(70), encB32(5), encB32(10),
		"-1", "0", "-1", "0",
	}, ",") .. "|" .. encB32(5400) .. ",,,,,,,,,,,,,,,,,,,,,,,",
}, ";")

_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT24", "Normal-Horde", heat24Blob)

local strip = ns.Pricing.GetItemHeatStrip24h(13468)
check(strip ~= nil, "GetItemHeatStrip24h(13468) must return table")
check(strip.medianPrice == 88000 and strip.avgPrice == 88500 and strip.avgQty == 120, "HEAT24 summary stats mismatch")
check(strip.cvPct == 14 and strip.totalSamples == 48, "HEAT24 cvPct/totalSamples mismatch")
check(strip.updatedAt == hordeUpdatedAt and strip.source == "tsm", "HEAT24 meta fields mismatch")
check(strip.hourly[0] == 82000 and strip.hourly[12] == 88000 and strip.hourly[23] == 95000, "HEAT24 hourly values mismatch")
check(strip.hourly[1] == nil and strip.hourly[22] == nil, "HEAT24 empty hour slots must be nil")
check(strip.bestBuy ~= nil and strip.bestBuy.dow == 2 and strip.bestBuy.hour == 5 and strip.bestBuy.price == 80000,
	"HEAT24 bestBuy slot 29 -> dow=2, hour=5 mismatch")
check(strip.bestSell ~= nil and strip.bestSell.dow == 7 and strip.bestSell.hour == 23 and strip.bestSell.price == 96000,
	"HEAT24 bestSell slot 167 -> dow=7, hour=23 mismatch")

local stripNoBest = ns.Pricing.GetItemHeatStrip24h(95001)
check(stripNoBest ~= nil and stripNoBest.bestBuy == nil and stripNoBest.bestSell == nil,
	"HEAT24 -1 slots must decode to nil bestBuy/bestSell")
check(stripNoBest.hourly[0] == 5400 and stripNoBest.hourly[1] == nil, "HEAT24 single-hour strip mismatch")
check(ns.Pricing.GetItemHeatStrip24h(999888) == nil, "HEAT24 missing item must return nil")

-- 8. HEAT7X24 & GetItemHeatmap (lazy indexing, 7x24 grid, daily/hourly aggregates, pctVsAvg, caching)
-- Slots for 13468:
--   slot 0   (dow=1 Mon, hour=0):  avg=80000, min=78000, qty=150, n=2
--   slot 20  (dow=1 Mon, hour=20): avg=100000, min=95000, qty=100, n=2
--   slot 164 (dow=7 Sun, hour=20): avg=120000, min=115000, qty=50, n=4
-- Sample-weighted overall avg = (80000*2 + 100000*2 + 120000*4) / 8 = 840000 / 8 = 105000
-- Sample-weighted overall qty = (150*2 + 100*2 + 50*4) / 8 = 700 / 8 = 87.5 -> 88
-- Sorted cell avgPrices = {80000, 100000, 120000} -> median = 100000
-- pctVsAvg:
--   slot 0:   (80000 - 105000) / 105000 * 100 = -23.8095... -> -23.8
--   slot 20:  (100000 - 105000) / 105000 * 100 = -4.7619... -> -4.8
--   slot 164: (120000 - 105000) / 105000 * 100 = +14.2857... -> 14.3
-- daily[1]: avg = (80000*2 + 100000*2)/4 = 90000, min = 78000, avgQty = 125, samples = 4
-- daily[7]: avg = 120000, min = 115000, avgQty = 50, samples = 4
-- daily[2..6]: nil
-- hourly[0]: avg = 80000, min = 78000, avgQty = 150, samples = 2
-- hourly[20]: avg = (100000*2 + 120000*4)/6 = 680000/6 = 113333.33 -> 113333, min = 95000, avgQty = 67, samples = 6
local heat7x24Blob = "13468:" .. table.concat({
	"0=" .. table.concat({ encB32(80000), encB32(78000), encB32(150), encB32(2) }, ","),
	"20=" .. table.concat({ encB32(100000), encB32(95000), encB32(100), encB32(2) }, ","),
	"164=" .. table.concat({ encB32(120000), encB32(115000), encB32(50), encB32(4) }, ","),
}, "|") .. ";"

_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", "Normal-Horde", heat7x24Blob)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"HEAT7X24",
	"Normal-Alliance",
	"95001:48=" .. table.concat({ encB32(7000), encB32(6800), encB32(20), encB32(3) }, ",")
)

-- Verify lazy indexing: index must not be built before first GetItemHeatmap call
check(ns.snapshotRaw["Normal-Horde"].heat7x24Index == nil, "HEAT7X24 index must stay nil until lazy GetItemHeatmap call")

local hm = ns.Pricing.GetItemHeatmap(13468)
check(hm ~= nil, "GetItemHeatmap(13468) must return decoded heatmap")
check(ns.snapshotRaw["Normal-Horde"].heat7x24Index ~= nil, "HEAT7X24 index must be built lazily on demand")
check(hm.itemID == 13468 and hm.economy == "Normal-Horde", "Heatmap identity fields mismatch")
check(hm.updatedAt == hordeUpdatedAt and hm.source == "tsm" and hm.windowDays == 30, "Heatmap meta fields mismatch")

-- Verify cells[1..7][0..23] and nil safety
check(hm.cells[1][0] ~= nil and hm.cells[1][0].avgPrice == 80000 and hm.cells[1][0].minPrice == 78000
	and hm.cells[1][0].avgQty == 150 and hm.cells[1][0].samples == 2 and hm.cells[1][0].pctVsAvg == -23.8,
	"Heatmap cell [1][0] mismatch: pct=" .. tostring(hm.cells[1][0] and hm.cells[1][0].pctVsAvg))
check(hm.cells[1][20] ~= nil and hm.cells[1][20].avgPrice == 100000 and hm.cells[1][20].pctVsAvg == -4.8,
	"Heatmap cell [1][20] mismatch: pct=" .. tostring(hm.cells[1][20] and hm.cells[1][20].pctVsAvg))
check(hm.cells[7][20] ~= nil and hm.cells[7][20].avgPrice == 120000 and hm.cells[7][20].pctVsAvg == 14.3,
	"Heatmap cell [7][20] mismatch: pct=" .. tostring(hm.cells[7][20] and hm.cells[7][20].pctVsAvg))
check(hm.cells[1][1] == nil and hm.cells[3][12] == nil and hm.cells[7][0] == nil,
	"Missing heatmap cells must be nil")

-- Verify daily[1..7]
check(hm.daily[1] ~= nil and hm.daily[1].avgPrice == 90000 and hm.daily[1].minPrice == 78000
	and hm.daily[1].avgQty == 125 and hm.daily[1].samples == 4, "Heatmap daily[1] mismatch")
check(hm.daily[7] ~= nil and hm.daily[7].avgPrice == 120000 and hm.daily[7].minPrice == 115000
	and hm.daily[7].avgQty == 50 and hm.daily[7].samples == 4, "Heatmap daily[7] mismatch")
for d = 2, 6 do
	check(hm.daily[d] == nil, "Empty day daily[" .. d .. "] must be nil")
end

-- Verify hourly[0..23]
check(hm.hourly[0] ~= nil and hm.hourly[0].avgPrice == 80000 and hm.hourly[0].samples == 2, "Heatmap hourly[0] mismatch")
check(hm.hourly[20] ~= nil and hm.hourly[20].avgPrice == 113333 and hm.hourly[20].minPrice == 95000
	and hm.hourly[20].avgQty == 67 and hm.hourly[20].samples == 6,
	"Heatmap hourly[20] mismatch: avg=" .. tostring(hm.hourly[20] and hm.hourly[20].avgPrice))
check(hm.hourly[5] == nil, "Empty hour hourly[5] must be nil")

-- Verify overall
check(hm.overall.avgPrice == 105000 and hm.overall.medianPrice == 100000
	and hm.overall.minPrice == 78000 and hm.overall.maxPrice == 120000
	and hm.overall.avgQty == 88 and hm.overall.totalSamples == 8
	and hm.overall.cvPct >= 15 and hm.overall.cvPct <= 17,
	"Heatmap overall mismatch: avg=" .. tostring(hm.overall.avgPrice) .. " cv=" .. tostring(hm.overall.cvPct))

-- Verify bestBuy / bestSell
check(hm.bestBuy ~= nil and hm.bestBuy.dow == 1 and hm.bestBuy.hour == 0
	and hm.bestBuy.avgPrice == 80000 and hm.bestBuy.minPrice == 78000 and hm.bestBuy.pctVsAvg == -23.8,
	"Heatmap bestBuy mismatch")
check(hm.bestSell ~= nil and hm.bestSell.dow == 7 and hm.bestSell.hour == 20
	and hm.bestSell.avgPrice == 120000 and hm.bestSell.minPrice == 115000 and hm.bestSell.pctVsAvg == 14.3,
	"Heatmap bestSell mismatch")

-- Verify caching identity
local hmCached = ns.Pricing.GetItemHeatmap(13468)
check(hmCached == hm, "Second GetItemHeatmap call must return cached table")
check(ns.Pricing.GetItemHeatmap(999888) == nil, "GetItemHeatmap for missing item must return nil")

-- Clear Alliance live AH override before pure-snapshot cross-economy heatmap verification
db.ahPrices["Normal-Alliance"] = {}
-- Cross-economy heatmap via econOverride (slot 48 -> dow=3 Wed, hour=0)
local hmAlli = ns.Pricing.GetItemHeatmap(95001, "Normal-Alliance")
check(hmAlli ~= nil and hmAlli.economy == "Normal-Alliance" and hmAlli.cells[3][0] ~= nil
	and hmAlli.cells[3][0].avgPrice == 7000 and hmAlli.cells[3][0].pctVsAvg == 0,
	"Cross-economy GetItemHeatmap mismatch")

-- 9. Cache invalidation on re-ingest (fresh META replaces old chunks and clears caches)
local epochBefore = ns.priceCacheEpoch
newUpdatedAt = hordeUpdatedAt + 3600
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"META",
	"Normal-Horde",
	string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=1,depthCount=3,velocityCount=2}]], newUpdatedAt)
)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"LATEST",
	"Normal-Horde",
	table.concat({ "13468:" .. encB32(99000), encB32(101000), encB32(95000), encB32(200), encB32(55), "0" }, ",")
)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"HEAT7X24",
	"Normal-Horde",
	"13468:10=" .. table.concat({ encB32(99000), encB32(98000), encB32(200), encB32(1) }, ",")
)

check(ns.priceCacheEpoch > epochBefore, "Re-ingest must bump ns.priceCacheEpoch")
check(ns.Pricing.GetSnapshotMeta("Normal-Horde").source == "blizzard", "Re-ingest must update META")
check(ns.Pricing.GetSnapshotMeta("Normal-Horde").depthCount == 3
	and ns.Pricing.GetSnapshotMeta("Normal-Horde").velocityCount == 2,
	"GetSnapshotMeta must preserve depthCount and velocityCount")
local pNew, recNew = ns.QueryLocalSnapshot(13468, "Normal-Horde")
check(pNew == 99000 and recNew.qty == 200 and recNew.updatedAt == newUpdatedAt, "Re-ingest must update LATEST")
check(ns.QueryLocalSnapshot(95001, "Normal-Horde") == nil, "Re-ingest with fresh META must drop stale items from old snapshot")
local hmNew = ns.Pricing.GetItemHeatmap(13468, "Normal-Horde")
check(hmNew ~= nil and hmNew ~= hm and hmNew.cells[1][10] ~= nil and hmNew.cells[1][10].avgPrice == 99000
	and hmNew.cells[1][0] == nil, "Re-ingest must invalidate cached heatmap and decode new cells")
end

-- 10. Conservative Anchor fallback (Snapshot marketValue / historical when TSM absent)
do
-- In section 9, 13468 has marketValue=101000, historical=95000. Add 95005 (historical-only=4321) into new snapshot.
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"LATEST",
	"Normal-Horde",
	table.concat({ "95005:0", "0", encB32(4321), "0", "0", "0" }, ",")
)
mockTSM[13468] = nil
mockTSM[95005] = nil
ns.InvalidatePriceCache()

local capP1, capped1, capSrc1 = ns.GetConservativeSaleUnitPrice(13468, 250000)
check(capP1 == 101000 and capped1 == true and capSrc1 == "Snapshot Market",
	"Conservative anchor should cap spike against Snapshot marketValue, got " .. tostring(capP1) .. " / " .. tostring(capSrc1))

local capP2, capped2, capSrc2 = ns.GetConservativeSaleUnitPrice(95005, 10000)
check(capP2 == 4321 and capped2 == true and capSrc2 == "Snapshot Historical",
	"Conservative anchor should fall back to Snapshot historical, got " .. tostring(capP2) .. " / " .. tostring(capSrc2))

-- TSM dbmarket is ignored in pure standalone mode (Snapshot Market remains sole anchor)
mockTSM[13468] = { dbmarket = 90000 }
ns.InvalidatePriceCache()
local capP3, capped3, capSrc3 = ns.GetConservativeSaleUnitPrice(13468, 250000)
check(capP3 == 101000 and capped3 == true and capSrc3 == "Snapshot Market",
	"Conservative anchor ignores TSM and uses Snapshot Market, got " .. tostring(capP3) .. " / " .. tostring(capSrc3))
mockTSM[13468] = nil
ns.InvalidatePriceCache()

-- 11. DEPTH & VELOCITY Base32 decoding, lazy parsing, cross-economy, re-ingest clear
local depthChunk1 = table.concat({
	"13468:" .. table.concat({
		encB32(80000) .. "," .. encB32(10),
		encB32(90000) .. "," .. encB32(20),
		encB32(110000) .. "," .. encB32(30),
	}, "|"),
	-- Unsorted input + >2^30 price tier test on 95004
	"95004:" .. table.concat({
		encB32(hugePrice) .. "," .. encB32(2),
		encB32(50000) .. "," .. encB32(4),
	}, "|"),
}, ";") .. ";"

local depthChunk2 = "95001:" .. encB32(5400) .. "," .. encB32(12) .. "|" .. encB32(6000) .. "," .. encB32(25)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("DEPTH", "Normal-Horde", depthChunk1)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("DEPTH", "Normal-Horde", depthChunk2)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("DEPTH", "Normal-Alliance", "95001:" .. encB32(7100) .. "," .. encB32(8))

-- Verify lazy depth indexing before first call
check(ns.snapshotRaw["Normal-Horde"].depthIndex == nil, "DEPTH index must remain nil until lazy GetItemSnapshotDepth call")

local dLotus = ns.Pricing.GetItemSnapshotDepth(13468)
check(ns.snapshotRaw["Normal-Horde"].depthIndex ~= nil, "DEPTH index must be built lazily on demand")
check(dLotus ~= nil and #dLotus == 3, "Expected 3 depth tiers for 13468, got " .. tostring(dLotus and #dLotus))
check(dLotus[1].price == 80000 and dLotus[1].qty == 10
	and dLotus[2].price == 90000 and dLotus[2].qty == 20
	and dLotus[3].price == 110000 and dLotus[3].qty == 30,
	"Depth tiers for 13468 mismatch")
-- Mutating returned copy must not corrupt cached tiers
dLotus[1].qty = 0
local dLotus2 = ns.Pricing.GetItemSnapshotDepth(13468)
check(dLotus2[1].qty == 10, "GetItemSnapshotDepth must return a mutation-safe copy")

local dHuge = ns.Pricing.GetItemSnapshotDepth(95004)
check(dHuge ~= nil and #dHuge == 2 and dHuge[1].price == 50000 and dHuge[2].price == hugePrice,
	"DEPTH must sort ascending and decode >2^30 Base32 prices")
local dChunk2 = ns.Pricing.GetItemSnapshotDepth(95001)
check(dChunk2 ~= nil and #dChunk2 == 2 and dChunk2[1].price == 5400 and dChunk2[2].qty == 25,
	"DEPTH multi-chunk decoding failed")
local dAlli = ns.Pricing.GetItemSnapshotDepth(95001, "Normal-Alliance")
check(dAlli ~= nil and #dAlli == 1 and dAlli[1].price == 7100 and dAlli[1].qty == 8,
	"Cross-economy GetItemSnapshotDepth mismatch")
check(ns.Pricing.GetItemSnapshotDepth(999888) == nil, "Missing item depth must return nil")

-- VELOCITY chunks: estDailyX1000, obsHours, confidence (1..3), raw7d
local velChunk1 = table.concat({
	-- 13468: estDailySold=24.5 (24500), obsHours=48, confidence=3, raw7d=171
	"13468:" .. table.concat({ encB32(24500), encB32(48), encB32(3), encB32(171) }, ","),
	-- 95003: noisy obsHours=2 (<3), estDailySold=12.0 (12000), confidence=1, raw7d=5
	"95003:" .. table.concat({ encB32(12000), encB32(2), encB32(1), encB32(5) }, ","),
}, ";") .. ";"
local velChunk2 = "95001:" .. table.concat({ encB32(6250), encB32(12), encB32(2), encB32(31) }, ",")
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", "Normal-Horde", velChunk1)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", "Normal-Horde", velChunk2)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", "Normal-Alliance",
	"95001:" .. table.concat({ encB32(9500), encB32(24), encB32(2), encB32(40) }, ","))

check(ns.snapshotRaw["Normal-Horde"].velocityParsed == nil, "VELOCITY must stay lazy until first GetItemSnapshotVelocity call")
local vLotus = ns.Pricing.GetItemSnapshotVelocity(13468)
check(vLotus ~= nil and math.abs(vLotus.estDailySold - 24.5) < 1e-6
	and vLotus.obsHours == 48 and vLotus.confidence == 3 and vLotus.raw7d == 171
	and vLotus.updatedAt == newUpdatedAt and vLotus.source == "blizzard",
	"VELOCITY decoding mismatch for 13468")
local vAlli = ns.Pricing.GetItemSnapshotVelocity(95001, "Normal-Alliance")
check(vAlli ~= nil and math.abs(vAlli.estDailySold - 9.5) < 1e-6 and vAlli.obsHours == 24,
	"Cross-economy VELOCITY decoding mismatch")
check(ns.Pricing.GetItemSnapshotVelocity(999888) == nil, "Missing item velocity must return nil")

-- 12. GetMultiSourceDemand velocity integration (TSM-free + <3h Day-1 build-up + TSM isolation)
local savedMockTSM = _G.TSM_API
local savedRegionSalesCache = db.regionSalesCache
_G.TSM_API = nil
db.regionSalesCache = nil
ns.InvalidatePriceCache()

local demBlizz = ns.GetMultiSourceDemand(13468, "Normal-Horde")
check(demBlizz ~= nil and demBlizz.snapVel ~= nil and math.abs(demBlizz.snapDailySold - 24.5) < 1e-6
	and demBlizz.snapObsHours == 48 and demBlizz.snapConfidence == 3 and demBlizz.snapRaw7d == 171
	and demBlizz.snapSource == "Blizz" and demBlizz.demandSource == "Blizz" and demBlizz.liquidityScore > 50,
	"TSM-free GetMultiSourceDemand should use Blizzard velocity and produce demand heat, got score="
		.. tostring(demBlizz and demBlizz.liquidityScore) .. " src=" .. tostring(demBlizz and demBlizz.demandSource))

local demEarly = ns.GetMultiSourceDemand(95003, "Normal-Horde")
check(demEarly ~= nil and demEarly.snapVel ~= nil and math.abs(demEarly.snapDailySold - 12.0) < 1e-6
	and demEarly.snapObsHours == 2 and demEarly.snapSource == "Blizz",
	"GetMultiSourceDemand must include <3h snapshot velocity immediately (no 3h hiding)")

-- Even when _G.TSM_API is present, GetMultiSourceDemand remains 100% pure standalone Blizzard velocity
_G.TSM_API = savedMockTSM
mockTSM[13468] = {
	["dbregionsoldperday * 1000"] = 40000,
	dbregionsoldperday = 40,
	["dbregionsalerate * 1000"] = 650,
	dbregionsaleavg = 95000,
}
ns.InvalidatePriceCache()
local demStandalone = ns.GetMultiSourceDemand(13468, "Normal-Horde")
check(demStandalone ~= nil and demStandalone.tsmDailySold == nil and demStandalone.tsmRealmDailySold == nil
	and math.abs(demStandalone.snapDailySold - 24.5) < 1e-6
	and math.abs(demStandalone.effectiveDailySold - 24.5) < 1e-6
	and demStandalone.snapSource == "Blizz" and demStandalone.demandSource == "Blizz"
	and demStandalone.confidence == "High",
	"GetMultiSourceDemand ignores TSM completely and uses standalone 48h Blizzard realm velocity")
mockTSM[13468] = nil
db.regionSalesCache = savedRegionSalesCache
ns.InvalidatePriceCache()
end

-- 13. Calculators.BuildSupplyPool depth fallback (multi-tier cost, peek, consume, hitPriceJump)
do
db.ahLots = {}
local pool = ns.BuildSupplyPool({ respectStock = true })
local poolLots = pool:getLots(13468)
check(poolLots ~= nil and #poolLots == 3 and poolLots[1].source == "Snapshot Depth"
	and poolLots[1].price == 80000 and poolLots[1].qty == 10
	and poolLots[2].price == 90000 and poolLots[2].qty == 20,
	"BuildSupplyPool should fall back to Snapshot Depth tiers when fresh ahLots absent")

local peekCost = pool:peek({ [13468] = 15 })
check(peekCost == (10 * 80000 + 5 * 90000),
	"SupplyPool peek across depth tiers expected 1250000, got " .. tostring(peekCost))
check(pool:peek({ [13468] = 61 }) == nil,
	"SupplyPool peek exceeding total depth stock (60) must return nil")

local spentCost = pool:consume({ [13468] = 15 })
check(spentCost == 1250000, "SupplyPool consume across depth tiers expected 1250000, got " .. tostring(spentCost))
local spentRec = pool.spent[13468]
check(spentRec ~= nil and spentRec.qty == 15 and spentRec.firstPrice == 80000
	and spentRec.maxPrice == 90000 and spentRec.hitPriceJump == true,
	"SupplyPool consume must flag hitPriceJump across Blizzard depth tiers")

-- Fresh in-game ahLots still takes priority over Snapshot Depth
db.ahLots["Normal-Horde"] = {
	[13468] = {
		at = nowTs - 60,
		lots = { { price = 75000, qty = 5 } },
	},
}
local poolLive = ns.BuildSupplyPool({ respectStock = true })
local liveLots = poolLive:getLots(13468)
check(liveLots ~= nil and #liveLots == 1 and liveLots[1].source == "AH Lot" and liveLots[1].price == 75000,
	"Fresh in-game ahLots must still take priority over Snapshot Depth")
db.ahLots = {}

-- 14. MarketScan.GetItemTrend24h & GetItemTrend7d snapshot fallback
-- Load a 24h heat strip + full 7-day heatmap for 13468 under current newUpdatedAt snapshot
local h24List = {}
for h = 0, 23 do
	h24List[#h24List + 1] = encB32(80000 + h * 1000)
end
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"HEAT24",
	"Normal-Horde",
	"13468:" .. table.concat({ encB32(90000), encB32(91500), encB32(45), encB32(10), encB32(100), "-1", "0", "-1", "0" }, ",")
		.. "|" .. table.concat(h24List, ",")
)
local hm7Segs = {}
for dow0 = 0, 6 do
	-- Populate one slot per day (hour 12) with ascending prices across Mon..Sun
	local slot = dow0 * 24 + 12
	local dayPrice = 70000 + dow0 * 5000
	hm7Segs[#hm7Segs + 1] = tostring(slot) .. "=" .. table.concat({ encB32(dayPrice), encB32(dayPrice - 1000), encB32(50), encB32(4) }, ",")
end
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", "Normal-Horde", "13468:" .. table.concat(hm7Segs, "|"))

db.ahSnapshots = {}
db.ahDaily = {}
db.ahHistory = {}

-- Align trend24hNow to Sunday 23:30 LOCAL time so local hours 00..23 map monotonically over [startHour, curHour] in any timezone!
-- And align trend7dNow to Sunday 12:00 UTC so UTC day curDay-6..curDay maps Mon..Sun monotonically.
local sundayDay = 20779 -- 2026-11-22 (Sunday: (20779 + 3) % 7 + 1 = 7)
local trend7dNow = sundayDay * 86400 + 12 * 3600
local trendNow = os.time({ year = 2026, month = 11, day = 22, hour = 23, min = 30, sec = 0 })

local t24 = ns.MarketScan.GetItemTrend24h(13468, "Normal-Horde", trendNow)
check(t24 ~= nil and t24.source == "snapshot" and t24.hoursCollected == 24 and t24.hasFullDay == true,
	"GetItemTrend24h should fall back to HEAT24 snapshot when ahSnapshots empty, got source=" .. tostring(t24 and t24.source))
check(t24.startPrice24h == 80000 and t24.currentPrice == 103000 and t24.direction == "up"
	and t24.trendPct and math.abs(t24.trendPct - 28.75) < 0.01,
	"GetItemTrend24h snapshot fallback pricing/trend mismatch: " .. tostring(t24.startPrice24h) .. " -> " .. tostring(t24.currentPrice))

local t7 = ns.MarketScan.GetItemTrend7d(13468, "Normal-Horde", trend7dNow)
check(t7 ~= nil and t7.source == "snapshot" and t7.daysCollected == 7 and t7.hasFullWeek == true,
	"GetItemTrend7d should fall back to HEAT7X24 snapshot when ahDaily empty, got source=" .. tostring(t7 and t7.source))
check(t7.startPrice7d == 70000 and t7.currentPrice == 100000 and t7.direction == "up"
	and t7.trendPct and math.abs(t7.trendPct - ((100000 - 70000) / 70000 * 100)) < 0.01,
	"GetItemTrend7d snapshot fallback pricing/trend mismatch: " .. tostring(t7.startPrice7d) .. " -> " .. tostring(t7.currentPrice))

-- Bidirectional merge in GetItemTrend24h: live ahSnapshots wins on overlapping hours while snapshot fills gaps
db.ahSnapshots["Normal-Horde"] = {
	[13468] = { trendNow - 7200, 120000, 10, trendNow - 3600, 110000, 8 },
	[95002] = { trendNow - 7200, 120000, 10, trendNow - 3600, 110000, 8 },
}
local t24Merged = ns.MarketScan.GetItemTrend24h(13468, "Normal-Horde", trendNow)
check(t24Merged ~= nil and t24Merged.source == "merged" and t24Merged.hoursCollected == 24 and t24Merged.hasFullDay == true,
	"GetItemTrend24h with live + snapshot must return source='merged' and full 24h coverage, got "
		.. tostring(t24Merged and t24Merged.source) .. " / " .. tostring(t24Merged and t24Merged.hoursCollected))
local mergedByH = {}
for _, pt in ipairs(t24Merged.points) do mergedByH[pt.h] = pt end
local hMinus2 = math.floor((trendNow - 7200) / 3600)
local hMinus1 = math.floor((trendNow - 3600) / 3600)
check(mergedByH[hMinus2] and mergedByH[hMinus2].price == 120000
	and mergedByH[hMinus1] and mergedByH[hMinus1].price == 110000,
	"GetItemTrend24h merged mode must let live ahSnapshots win on overlapping hours")

-- Live-only item (no snapshot) stays source='ahSnapshots'
local t24LiveOnly = ns.MarketScan.GetItemTrend24h(95002, "Normal-Horde", trendNow)
check(t24LiveOnly ~= nil and t24LiveOnly.source == "ahSnapshots" and t24LiveOnly.direction == "down" and t24LiveOnly.currentPrice == 110000,
	"Live-only ahSnapshots item must return source='ahSnapshots'")

-- Bidirectional merge in GetItemTrend7d: live ahDaily wins on overlapping days while snapshot fills missing days
db.ahDaily["Normal-Horde"] = {
	[13468] = {
		{ d = sundayDay - 1, lastP = 115000, obsP = 115000, lastQ = 14, at = trend7dNow - 86400 },
		{ d = sundayDay, lastP = 125000, obsP = 125000, lastQ = 12, at = trend7dNow },
	},
}
local t7Merged = ns.MarketScan.GetItemTrend7d(13468, "Normal-Horde", trend7dNow)
check(t7Merged ~= nil and t7Merged.source == "merged" and t7Merged.daysCollected == 7 and t7Merged.hasFullWeek == true,
	"GetItemTrend7d with partial live ahDaily + snapshot must return source='merged' and 7 days, got "
		.. tostring(t7Merged and t7Merged.source) .. " / " .. tostring(t7Merged and t7Merged.daysCollected))
check(t7Merged.startPrice7d == 70000 and t7Merged.currentPrice == 125000 and t7Merged.direction == "up",
	"GetItemTrend7d merged mode must keep snapshot baseline for missing days and live price on today")
db.ahSnapshots = {}
db.ahDaily = {}

-- 15. Non-destructive live-scan overlay on GetItemHeatmap & GetItemHeatStrip24h (local time + dedup!)
local hmBaseBefore = ns.Pricing.GetItemHeatmap(13468, "Normal-Horde")
local stripBaseBefore = ns.Pricing.GetItemHeatStrip24h(13468, "Normal-Horde")
check(hmBaseBefore ~= nil and stripBaseBefore ~= nil and not hmBaseBefore.hasLiveOverlay and not stripBaseBefore.hasLiveOverlay,
	"Base heatmap and 24h strip must start without live overlay")
local baseMon12Avg = hmBaseBefore.cells[1][12].avgPrice
local baseMon12Samples = hmBaseBefore.cells[1][12].samples
local baseStripH14 = stripBaseBefore.hourly[14]
-- Use LOCAL timestamps (Monday 2026-11-23 12:05 and 14:10 local time) so tests pass in any timezone!
local mon12Ts = os.time({ year = 2026, month = 11, day = 23, hour = 12, min = 5, sec = 0 })
local mon14Ts = os.time({ year = 2026, month = 11, day = 23, hour = 14, min = 10, sec = 0 })
check(mon12Ts > newUpdatedAt, "Live overlay test timestamp must be newer than snapshot updatedAt")
-- First verify timestamp deduplication when BOTH ahSnapshots and ahPrices record the exact same mon12Ts!
db.ahSnapshots["Normal-Horde"] = {
	[13468] = { mon12Ts, 120000, 10 },
}
db.ahPrices["Normal-Horde"] = {
	[13468] = { price = 120000, qty = 10, at = mon12Ts },
}
local hmDedup = ns.Pricing.GetItemHeatmap(13468, "Normal-Horde")
check(hmDedup ~= nil and hmDedup.cells[1][12].samples == baseMon12Samples + 1
	and hmDedup.cells[1][12].avgPrice == 80000,
	"Duplicate live timestamp across ahSnapshots + ahPrices must count ONCE (samples="
		.. tostring(hmDedup and hmDedup.cells[1][12].samples) .. ")")

-- Now add distinct ahPrices at local Monday 14:10 -> populates cells[1][14] cleanly
db.ahPrices["Normal-Horde"] = {
	[13468] = { price = 140000, qty = 5, at = mon14Ts },
}
local hmOver = ns.Pricing.GetItemHeatmap(13468, "Normal-Horde")
check(hmOver ~= nil and hmOver ~= hmBaseBefore and hmOver.hasLiveOverlay == true and hmOver.updatedAt == mon14Ts,
	"GetItemHeatmap must return a non-destructive overlaid copy when live scans are newer than meta.updatedAt")
-- Monday 12:00 had avg=70000, samples=4; live added 120000 (n=1) -> weighted avg = (70000*4 + 120000)/5 = 80000
check(hmOver.cells[1][12].avgPrice == 80000 and hmOver.cells[1][12].samples == baseMon12Samples + 1
	and hmOver.cells[1][12].liveOverlay == true,
	"GetItemHeatmap live overlay must blend into matching local (dow, hour) cell, got " .. tostring(hmOver.cells[1][12].avgPrice))
-- Monday 14:00 was empty; live ahPrices populates it cleanly and updates daily[1] & hourly[14]
check(hmOver.cells[1][14] ~= nil and hmOver.cells[1][14].avgPrice == 140000 and hmOver.hourly[14] ~= nil
	and hmOver.hourly[14].avgPrice == 140000 and hmOver.daily[1].samples == baseMon12Samples + 2,
	"GetItemHeatmap live overlay must populate empty local slot and update daily/hourly aggregates")
-- Cached base snapshot MUST remain untouched
check(hmBaseBefore.cells[1][12].avgPrice == baseMon12Avg and hmBaseBefore.cells[1][14] == nil,
	"GetItemHeatmap live overlay must NOT mutate cached base snapshot")

local stripOver = ns.Pricing.GetItemHeatStrip24h(13468, "Normal-Horde")
check(stripOver ~= nil and stripOver ~= stripBaseBefore and stripOver.hasLiveOverlay == true
	and stripOver.hourly[12] == 120000 and stripOver.hourly[14] == 140000 and stripOver.updatedAt == mon14Ts,
	"GetItemHeatStrip24h must overlay fresher live scans onto matching local hour slots without mutating cache")
check(stripBaseBefore.hourly[14] == baseStripH14,
	"GetItemHeatStrip24h live overlay must NOT mutate cached base heat24 strip")
db.ahSnapshots = {}
db.ahPrices = {}

-- 16. Pure Standalone VELOCITY wire ingestion, META velocityObsHours, GetDailySold & REGSALE removal
local regMetaTs = newUpdatedAt + 120
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"META",
	"Normal-Horde",
	string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,heatmapCount=0,depthCount=0,velocityCount=1,velocityObsHours=36}]], regMetaTs)
)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"VELOCITY",
	"Normal-Horde",
	"10504:" .. table.concat({ encB32(600), encB32(6), encB32(1), encB32(4) }, ",")
)

local regMeta = ns.Pricing.GetSnapshotMeta("Normal-Horde")
check(regMeta ~= nil and regMeta.velocityObsHours == 36 and regMeta.regSaleCount == nil,
	"GetSnapshotMeta exposes velocityObsHours and omits removed regSaleCount")
check(ns.Pricing.GetItemSnapshotRegionSale == nil and ns.GetRegionSaleDetails == nil,
	"Legacy REGSALE / GetRegionSaleDetails APIs removed in pure standalone mode")

-- GetDailySold returns single-realm Blizzard Snapshot velocity directly (obsHours >= 3)
ns.InvalidatePriceCache()
local dsSnap = ns.GetDailySold(10504)
check(dsSnap ~= nil and math.abs(dsSnap - 0.6) < 1e-6,
	"GetDailySold must return standalone Blizzard Snapshot velocity (0.6/d), got " .. tostring(dsSnap))

-- 17. Standalone GetMultiSourceDemand (Blizzard Snapshot velocity + Personal ledger floor)
local savedAnalytics = ns.Analytics
local mockPersonalSold = 8 -- 8 Green Lenses / 7d = 1.142857/d
ns.Analytics = {
	Store = { version = 101 },
	Model = {
		GetItemDetail = function(id)
			if id == 10504 or id == 95011 then
				return { itemID = id, windows = { d7 = { sold = mockPersonalSold } } }
			end
			return nil
		end,
	},
}
ns.InvalidatePriceCache()
-- Green Lens 10504 has Blizz est=0.6/d, personal = 8/7 = 1.142857/d -> effectiveDailySold = max(0.6, 8/7) = 1.142857, demandSource='Blizz+You'
local mdLens = ns.GetMultiSourceDemand(10504, "Normal-Horde")
check(mdLens ~= nil and mdLens.tsmDailySold == nil and mdLens.tsmRealmDailySold == nil
	and math.abs(mdLens.personalDailySold - (8 / 7)) < 1e-6
	and math.abs(mdLens.effectiveDailySold - (8 / 7)) < 1e-5
	and mdLens.dailySold == mdLens.effectiveDailySold
	and mdLens.demandSource == "Blizz+You" and mdLens.confidence == "High"
	and mdLens.velocityObsHours == 36,
	"Standalone Green Lens 10504 demand mismatch: eff=" .. tostring(mdLens and mdLens.effectiveDailySold)
		.. " src=" .. tostring(mdLens and mdLens.demandSource))

-- Raise personal sales to 21/7d (3.0/d) -> personal floor lifts effectiveDailySold to 3.0!
mockPersonalSold = 21
ns.Analytics.Store.version = 102
local mdLensFloor = ns.GetMultiSourceDemand(10504, "Normal-Horde")
check(mdLensFloor ~= nil and math.abs(mdLensFloor.effectiveDailySold - 3.0) < 1e-6
	and mdLensFloor.demandSource == "Blizz+You" and mdLensFloor.confidence == "High",
	"Personal floor must lift effectiveDailySold to >= personalDailySold (3.0), got "
		.. tostring(mdLensFloor and mdLensFloor.effectiveDailySold))

-- Personal-only item (95011: no Blizz, no Local) -> effectiveDailySold = 3.0, demandSource='Personal'
local mdPersonalOnly = ns.GetMultiSourceDemand(95011, "Normal-Horde")
check(mdPersonalOnly ~= nil and math.abs(mdPersonalOnly.effectiveDailySold - 3.0) < 1e-6
	and mdPersonalOnly.demandSource == "Personal" and mdPersonalOnly.confidence == "High",
	"Personal-only demand must floor at personalDailySold with demandSource='Personal'")

-- 17b. Observed-zero over 48h without TSM/Local -> snapDailySold=0, effectiveDailySold=0, Blizz, Med
local obsZeroMetaTs = regMetaTs + 30
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"META",
	"Normal-Horde",
	string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,heatmapCount=0,depthCount=0,velocityCount=1,velocityObsHours=48}]], obsZeroMetaTs)
)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"LATEST",
	"Normal-Horde",
	table.concat({
		-- 95021: listed (qty=12), 0 vanishes over 48h
		table.concat({ "95021:" .. encB32(10000), encB32(10000), encB32(10000), encB32(12), encB32(4), "0" }, ","),
		-- 10504: listed (qty=10)
		table.concat({ "10504:" .. encB32(17000), encB32(17500), encB32(20000), encB32(10), encB32(4), "0" }, ","),
	}, ";")
)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"VELOCITY",
	"Normal-Horde",
	"10504:" .. table.concat({ encB32(600), encB32(6), encB32(1), encB32(4) }, ",")
)
ns.InvalidatePriceCache()

local mdZeroNoTSM = ns.GetMultiSourceDemand(95021, "Normal-Horde")
check(mdZeroNoTSM ~= nil and mdZeroNoTSM.snapDailySold == 0 and mdZeroNoTSM.snapObsHours == 48
	and mdZeroNoTSM.effectiveDailySold == 0 and mdZeroNoTSM.demandSource == "Blizz"
	and mdZeroNoTSM.confidence == "Med",
	"Observed-zero (48h) must report effectiveDailySold=0, Blizz, Med, got eff="
		.. tostring(mdZeroNoTSM and mdZeroNoTSM.effectiveDailySold) .. " src="
		.. tostring(mdZeroNoTSM and mdZeroNoTSM.demandSource) .. " conf="
		.. tostring(mdZeroNoTSM and mdZeroNoTSM.confidence))

-- 17c. Round 2 regressions: multiDemandCache + personal7dCache invalidation (midnight, Store.db swap, Model.generation, accountingVersion drift)
do
	local soldFlag = 14 -- 2.0/d
	local mockStore = {
		ahSalesVersion = 5,
		accountingVersion = 5,
		_trackedAccountingVersion = 5,
		db = { id = "db1" },
	}
	local mockModel = {
		generation = 1,
		GetItemStats = function() return nil end,
		Compute = function()
			return { byItemID = { [95011] = { itemID = 95011, ahSold = soldFlag } } }
		end,
	}
	ns.Analytics = { Store = mockStore, Model = mockModel }
	local mdA = ns.GetMultiSourceDemand(95011, "Normal-Horde")
	check(mdA ~= nil and math.abs(mdA.personalDailySold - 2.0) < 1e-6, "Cache invalidation baseline must read 2.0/d")

	-- (a) Midnight rollover (+8d) invalidates both caches without bumping versions
	soldFlag = 0
	local prevNow = nowTs
	nowTs = nowTs + 8 * 86400
	local mdDay = ns.GetMultiSourceDemand(95011, "Normal-Horde")
	check(mdDay ~= nil and mdDay.personalDailySold == 0,
		"Midnight rollover must invalidate multiDemandCache & personal7dCache, got " .. tostring(mdDay and mdDay.personalDailySold))

	-- (b) Store.Init() DB table swap invalidates both caches even with unchanged ahSalesVersion
	soldFlag = 21 -- 3.0/d
	mockStore.db = { id = "db2" }
	local mdSwap = ns.GetMultiSourceDemand(95011, "Normal-Horde")
	check(mdSwap ~= nil and math.abs(mdSwap.personalDailySold - 3.0) < 1e-6,
		"Store.db swap must invalidate multiDemandCache & personal7dCache, got " .. tostring(mdSwap and mdSwap.personalDailySold))

	-- (c) Model.Invalidate() generation bump invalidates both caches
	soldFlag = 7 -- 1.0/d
	mockModel.generation = 2
	local mdGen = ns.GetMultiSourceDemand(95011, "Normal-Horde")
	check(mdGen ~= nil and math.abs(mdGen.personalDailySold - 1.0) < 1e-6,
		"Model.generation bump must invalidate multiDemandCache & personal7dCache, got " .. tostring(mdGen and mdGen.personalDailySold))

	-- (d) Direct Store.accountingVersion drift (_trackedAccountingVersion ~= accountingVersion) invalidates both caches
	soldFlag = 28 -- 4.0/d
	mockStore.accountingVersion = 6
	local mdAcc = ns.GetMultiSourceDemand(95011, "Normal-Horde")
	check(mdAcc ~= nil and math.abs(mdAcc.personalDailySold - 4.0) < 1e-6,
		"Store.accountingVersion drift must invalidate multiDemandCache & personal7dCache, got " .. tostring(mdAcc and mdAcc.personalDailySold))

	nowTs = prevNow
end

-- 18. RecipeStats.lua BUG-3 fix: pExp > 0 with 0 sales NEVER wipes market velocity!
local lensRec = {
	idx = 99504, spellID = 12717, name = "Green Lens", prof = "engineering", skill = 245,
	outputItemID = 10504, acqType = "trainer", sellable = true, numMade = 1, reagents = {},
}
ns.Analytics = {
	Store = {
		version = 200,
		db = { stats = { firstLive = { ["Normal-Horde-Test"] = nowTs - 10 * 86400 } } },
		DeriveEcon = function(c) return c:match("^([^%-]+%-[^%-]+)") end,
	},
	Model = {
		Compute = function()
			return {
				rows = {
					{ itemID = 10504, ahSold = 0, sold = 0, expired = 3, ahVelocity = 0, velocity = 0 },
				},
			}
		end,
	},
}
ns.RecipeStats.Invalidate("bug3_test")
local bug3Ctx = {
	profMap = {}, repState = { standing = 4 }, ownedCounts = {}, trainerCosts = {},
	economy = "Normal-Horde", charKey = "Normal-Horde-Test", now = nowTs,
}
local lensStats = ns.RecipeStats.Get(lensRec, bug3Ctx)
check(lensStats ~= nil and lensStats.salesPerDay ~= nil and lensStats.salesPerDay > 0
	and math.abs(lensStats.salesPerDay - 0.6) < 1e-6 and lensStats.salesScope == "AH Snapshots (Est.)",
	"BUG-3: expired auctions (pExp=3, pSold=0) must NOT wipe market velocity to 0, got "
		.. tostring(lensStats and lensStats.salesPerDay) .. " / " .. tostring(lensStats and lensStats.salesScope))
check(lensStats.marketSalesPerDay ~= nil and math.abs(lensStats.marketSalesPerDay - 0.6) < 1e-6
	and lensStats.snapDailySold ~= nil and math.abs(lensStats.snapDailySold - 0.6) < 1e-6,
	"RecipeStats must attach marketSalesPerDay and snapDailySold for tooltips & DeepAnalysis")
ns.Analytics = savedAnalytics
ns.RecipeStats.Invalidate("bug3_cleanup")

-- Re-ingest fresh META clears DEPTH and VELOCITY caches cleanly
_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
	"META",
	"Normal-Horde",
	string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=0,heatmapCount=0}]], regMetaTs + 60)
)
check(ns.Pricing.GetItemSnapshotDepth(13468, "Normal-Horde") == nil, "Fresh META re-ingest must clear DEPTH")
check(ns.Pricing.GetItemSnapshotVelocity(13468, "Normal-Horde") == nil, "Fresh META re-ingest must clear VELOCITY")
end

-- 19. L2 & L4 regressions: lazy HEAT24 indexing, IngestSnapshotData batching, heat24OverlayCache & ShouldPreferSnapshotOverTSM cache invalidation
;(function()
	local l2Econ = "PvP-Horde"
	local l2UpdatedAt = 1795400000
	local epochStart = ns.priceCacheEpoch
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"META",
		l2Econ,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,heatmapCount=2}]], l2UpdatedAt)
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"LATEST",
		l2Econ,
		table.concat({
			"13468:" .. table.concat({ encB32(91000), encB32(92000), encB32(90000), encB32(40), encB32(12), "0" }, ","),
			"95001:" .. table.concat({ encB32(6100), encB32(6200), encB32(6000), encB32(25), encB32(8), "0" }, ","),
		}, ";")
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"HEAT24",
		l2Econ,
		table.concat({
			"13468:" .. table.concat({ encB32(91000), encB32(91500), encB32(40), encB32(10), encB32(30), "-1", "0", "-1", "0" }, ",")
				.. "|" .. encB32(91000) .. ",,,,,,,,,,,,,,,,,,,,,,,",
			"95001:" .. table.concat({ encB32(6100), encB32(6200), encB32(25), encB32(5), encB32(15), "-1", "0", "-1", "0" }, ",")
				.. "|" .. encB32(6100) .. ",,,,,,,,,,,,,,,,,,,,,,,",
		}, ";")
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", l2Econ, "13468:0=" .. table.concat({ encB32(91000), encB32(90000), encB32(40), encB32(4) }, ","))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("DEPTH", l2Econ, "13468:" .. encB32(91000) .. "," .. encB32(10))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", l2Econ, "13468:" .. table.concat({ encB32(12000), encB32(24), encB32(2), encB32(50) }, ","))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("REGSALE", l2Econ, "13468:" .. table.concat({ encB32(92000), encB32(15000), encB32(400) }, ","))

	-- L2a: Fresh batch ingest bumps priceCacheEpoch once on META, not 7 times across every chunk
	check(ns.priceCacheEpoch == epochStart + 1,
		"Batch ingest of META + 6 chunk tags must bump priceCacheEpoch once, got delta=" .. tostring(ns.priceCacheEpoch - epochStart))

	-- L2b: First QueryLocalSnapshot parses LATEST only; HEAT24 index and decoded table remain nil
	local pL2 = ns.QueryLocalSnapshot(13468, l2Econ)
	check(pL2 == 91000, "QueryLocalSnapshot must return LATEST minBuyout (91000), got " .. tostring(pL2))
	local rawL2 = ns.snapshotRaw[l2Econ]
	check(rawL2 ~= nil and rawL2.heat24Index == nil and rawL2.heat24Decoded == nil,
		"QueryLocalSnapshot must NOT build heat24Index or decode HEAT24 items")

	-- L2c: Requesting one item's HEAT24 decodes only that item, leaving unrequested items undecoded
	local sL2 = ns.Pricing.GetItemHeatStrip24h(13468, l2Econ)
	check(sL2 ~= nil and sL2.medianPrice == 91000 and rawL2.heat24Index ~= nil
		and rawL2.heat24Decoded ~= nil and rawL2.heat24Decoded[13468] == sL2
		and rawL2.heat24Decoded[95001] == nil,
		"GetItemHeatStrip24h must lazily decode only requested item 13468 and leave 95001 undecoded")

	-- L4a: heat24OverlayCache caches merged overlay strip and invalidates immediately on newer ahSnapshots or ahPrices
	local ovTs1 = os.time({ year = 2026, month = 11, day = 25, hour = 10, min = 5, sec = 0 })
	local ovTs2 = os.time({ year = 2026, month = 11, day = 25, hour = 11, min = 5, sec = 0 })
	local ovTs3 = os.time({ year = 2026, month = 11, day = 25, hour = 13, min = 5, sec = 0 })
	check(ovTs1 > l2UpdatedAt, "Overlay test timestamps must be newer than snapshot updatedAt")
	db.ahSnapshots[l2Econ] = { [13468] = { ovTs1, 105000, 12 } }
	db.ahPrices[l2Econ] = {}

	local ovStrip1 = ns.Pricing.GetItemHeatStrip24h(13468, l2Econ)
	local ovStrip2 = ns.Pricing.GetItemHeatStrip24h(13468, l2Econ)
	check(ovStrip1 ~= nil and ovStrip1.hasLiveOverlay == true and ovStrip1.hourly[10] == 105000,
		"First overlaid GetItemHeatStrip24h must reflect ahSnapshots entry")
	check(ovStrip2 == ovStrip1 and rawL2.heat24OverlayCache and rawL2.heat24OverlayCache[13468] ~= nil,
		"Repeated GetItemHeatStrip24h with unchanged scans must return cached overlay strip")

	-- Append newer ahSnapshots triplet -> cache must invalidate immediately
	local arr = db.ahSnapshots[l2Econ][13468]
	arr[#arr + 1] = ovTs2
	arr[#arr + 1] = 118000
	arr[#arr + 1] = 7
	local ovStrip3 = ns.Pricing.GetItemHeatStrip24h(13468, l2Econ)
	check(ovStrip3 ~= nil and ovStrip3 ~= ovStrip1 and ovStrip3.hourly[11] == 118000 and ovStrip3.updatedAt == ovTs2,
		"Appending newer ahSnapshots triplet must immediately invalidate heat24OverlayCache")

	-- Newer ahPrices scan -> cache must invalidate immediately
	db.ahPrices[l2Econ][13468] = { price = 125000, qty = 4, at = ovTs3 }
	local ovStrip4 = ns.Pricing.GetItemHeatStrip24h(13468, l2Econ)
	check(ovStrip4 ~= nil and ovStrip4 ~= ovStrip3 and ovStrip4.hourly[13] == 125000 and ovStrip4.updatedAt == ovTs3,
		"Newer ahPrices scan must immediately invalidate heat24OverlayCache")

	-- Marking ahPrices absent -> cache must invalidate immediately
	db.ahPrices[l2Econ][13468].absent = true
	local ovStrip5 = ns.Pricing.GetItemHeatStrip24h(13468, l2Econ)
	check(ovStrip5 ~= nil and ovStrip5 ~= ovStrip4 and ovStrip5.hourly[13] == nil and ovStrip5.updatedAt == ovTs2,
		"Marking ahPrices absent must immediately invalidate heat24OverlayCache")
	db.ahSnapshots[l2Econ] = nil
	db.ahPrices[l2Econ] = nil

	ns.snapshotRaw[l2Econ] = nil
	ns.snapshotParsed[l2Econ] = nil
	ns.snapshotHeatmapCache[l2Econ] = nil
end)()

---------------------------------------------------------------------------------------------------
-- 18. Pure Standalone Pricing & SavedVariables Legacy Migration
---------------------------------------------------------------------------------------------------
;(function()
	local econKey = "Normal-Horde"
	local savedNow = nowTs
	nowTs = 1795500000
	db.economy = "auto"
	db.priceSource = "auto"
	db.ahPrices = {}
	db.ahLots = {}
	db.econSnapshots = {}
	ns.ahPrices = {}
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}

	local legacyTSM = {
		[95099] = {
			dbminbuyout = 4100,
			dbmarket = 4400,
			dbnumauctions = 14,
			vendorbuy = 1234,
			vendorsell = 567,
		},
	}
	_G.TSM_API = {
		GetCustomPriceValue = function(expr, itemStr)
			local id = tonumber(tostring(itemStr):match("i:(%d+)"))
			local row = id and legacyTSM[id]
			return row and row[expr] or nil
		end,
	}
	_G.Auctionator = {
		API = {
			v1 = {
				GetAuctionPriceByItemID = function(_, id) return id == 95099 and 5100 or nil end,
				GetAuctionAgeByItemID = function(_, id) return id == 95099 and 1 or nil end,
			},
		},
	}
	_G.AucAdvanced = {
		API = {
			GetMarketValue = function(link)
				local id = tonumber(tostring(link):match("item:(%d+)"))
				return id == 95099 and 5300 or nil
			end,
		},
	}

	local snapTs = nowTs - 600
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"META",
		econKey,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0,depthCount=0,velocityCount=1,velocityObsHours=36}]], snapTs)
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"LATEST",
		econKey,
		table.concat({ "95098:" .. encB32(8200), encB32(8500), encB32(8000), encB32(30), encB32(12), "0" }, ",")
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"VELOCITY",
		econKey,
		"95098:" .. table.concat({ encB32(14500), encB32(36), encB32(3), encB32(95) }, ",")
	)

	ns.InvalidateEconomyDetectCache()
	ns.InvalidatePriceCache()

	check(ns.UseLegacyPriceAddons == nil and ns.IsLegacyPriceSource == nil,
		"Legacy addon gate helpers removed in pure standalone mode")
	check(ns.QueryTSM == nil and ns.QueryAuctionator == nil and ns.QueryAuctioneer == nil
		and ns.GetParsedTSMEconomy == nil and ns.GetTSMConfiguredAltEconomy == nil
		and ns.GetAuctionatorMarketStats == nil,
		"All legacy third-party price/stat bridge functions removed")

	local avail = ns.GetAvailablePriceSources()
	check(type(avail) == "table" and #avail == 3,
		"GetAvailablePriceSources must return strictly 3 standalone sources, got " .. tostring(avail and #avail))
	local availKeys = {}
	for _, s in ipairs(avail) do availKeys[s.key] = true end
	check(availKeys.auto and availKeys.snapshot and availKeys.live_ah and not availKeys.tsm_min,
		"GetAvailablePriceSources exposes only auto, snapshot, live_ah")

	-- SavedVariables migration normalizes legacy priceSource keys to "auto"
	for _, legKey in ipairs({ "tsm_min", "tsm_market", "auctionator", "auctioneer" }) do
		db.priceSource = legKey
		check(ns.GetEffectivePriceSource() == "auto",
			"Legacy priceSource '" .. legKey .. "' normalizes to 'auto'")
		check(ns.CurrentSourceInfo().key == "auto",
			"CurrentSourceInfo reports 'auto' for migrated '" .. legKey .. "'")
		check(db.priceSource == "auto",
			"SavedVariables migration overwrites legacy db.priceSource '" .. legKey .. "' -> 'auto'")
	end
	db.priceSource = "auto"
	ns.InvalidatePriceCache()

	-- Auto pricing never falls back to TSM/Auctionator/Auctioneer
	check(ns.GetVendorBuyPrice(95099, nil, true, 0, false) == nil, "GetVendorBuyPrice never queries TSM vendorbuy")
	check(ns.GetVendorSellPrice(95099) == nil, "GetVendorSellPrice never queries TSM vendorsell")
	local pBlocked, srcBlocked = ns.GetItemMarketPrice(95099)
	check(pBlocked == nil and srcBlocked == nil,
		"GetItemMarketPrice returns nil when no Live AH/Snapshot exists, got " .. tostring(pBlocked) .. " / " .. tostring(srcBlocked))
	check(ns.GetNumListed(95099) == nil, "GetNumListed never reads TSM dbnumauctions")

	-- Legacy economy keys ("tsm_alt", "region") normalize cleanly to "auto"
	for _, legEcon in ipairs({ "tsm_alt", "region" }) do
		db.economy = legEcon
		ns.InvalidatePriceCache()
		local altEconInfo = ns.CurrentEconomyInfo()
		check(altEconInfo.selectedKey == "auto" and altEconInfo.effectiveKey == econKey and db.economy == "auto",
			"Legacy economy '" .. legEcon .. "' normalizes to 'auto', got " .. tostring(altEconInfo.selectedKey) .. " / " .. tostring(db.economy))
	end
	db.economy = "auto"

	-- Blizzard velocity stays preserved in GetRealmAdjustedDailySold & GetMultiSourceDemand
	ns.InvalidatePriceCache()
	local adjVel = ns.GetRealmAdjustedDailySold(95098)
	check(type(adjVel) == "number" and adjVel > 0,
		"GetRealmAdjustedDailySold preserves Blizzard velocity, got " .. tostring(adjVel))
	if ns.GetMultiSourceDemand then
		local msd = ns.GetMultiSourceDemand(95098)
		check(msd ~= nil and msd.tsmDailySold == nil and msd.tsmRealmDailySold == nil
			and msd.snapVel ~= nil and msd.snapDailySold ~= nil and msd.snapDailySold > 0,
			"GetMultiSourceDemand preserves standalone Blizzard velocity with zero TSM fields")
	end

	nowTs = savedNow
end)()

---------------------------------------------------------------------------------------------------
-- 19. Strictly Newest-Wins (Live AH vs Local Snapshot) across all pricing, listing & supply APIs
---------------------------------------------------------------------------------------------------
;(function()
	local econKey = "Normal-Horde"
	local savedNow = nowTs
	nowTs = 1795600000
	db.economy = "auto"
	db.priceSource = "auto"
	db.ahPrices = { [econKey] = {} }
	db.ahLots = { [econKey] = {} }
	db.econSnapshots = {}
	ns.ahPrices = {}
	ns.tsmSyncedEconomies = {}
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}

	local function seedSnap(snapUpdatedAt, price, qty, depthPrice)
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
			"META",
			econKey,
			string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0,depthCount=1}]], snapUpdatedAt)
		)
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
			"LATEST",
			econKey,
			table.concat({ "95111:" .. encB32(price), encB32(price + 200), encB32(price - 200), encB32(qty), encB32(9), "0" }, ",")
		)
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
			"DEPTH",
			econKey,
			"95111:" .. encB32(depthPrice or price) .. "," .. encB32(qty)
		)
	end

	-- 19a. 5m Blizzard Snapshot beats 20m Live AH (even though 20m Live AH is still <= 30m fresh!) in BOTH legacy OFF and legacy ON
	for _, legacyFlag in ipairs({ false, true }) do
		db.enableLegacyPriceAddons = legacyFlag
		seedSnap(nowTs - 300, 6200, 44, 6200)
		db.ahPrices[econKey][95111] = { price = 5000, qty = 11, at = nowTs - 1200 }
		ns.InvalidatePriceCache()

		local p, src, stk = ns.GetItemMarketPrice(95111)
		check(p == 6200 and src == "Snapshot" and stk == 44,
			string.format("5m Snapshot must beat 20m Live AH (legacy=%s), got %s / %s / %s",
				tostring(legacyFlag), tostring(p), tostring(src), tostring(stk)))

		local fp, fsrc = ns.GetFallbackMarketPrice(95111)
		check(fp == 6200 and fsrc == "Snapshot",
			string.format("GetFallbackMarketPrice: 5m Snapshot must beat 20m Live AH (legacy=%s), got %s / %s",
				tostring(legacyFlag), tostring(fp), tostring(fsrc)))

		local lp, lsrc = ns.GetLastKnownAHPrice(95111)
		check(lp == 6200 and lsrc == "Snapshot",
			string.format("GetLastKnownAHPrice: 5m Snapshot must beat 20m Live AH (legacy=%s), got %s / %s",
				tostring(legacyFlag), tostring(lp), tostring(lsrc)))

		local nl = ns.GetNumListed(95111)
		check(nl == 44,
			string.format("GetNumListed: 5m Snapshot qty (44) must beat 20m Live AH qty (11) (legacy=%s), got %s",
				tostring(legacyFlag), tostring(nl)))
	end

	-- 19b. 2m Live AH beats 10m Blizzard Snapshot (and equal timestamp favors Live AH)
	db.enableLegacyPriceAddons = false
	seedSnap(nowTs - 600, 6200, 44, 6200)
	db.ahPrices[econKey][95111] = { price = 5000, qty = 11, at = nowTs - 120 }
	ns.InvalidatePriceCache()

	local pLive, srcLive, stkLive = ns.GetItemMarketPrice(95111)
	check(pLive == 5000 and srcLive == "Live AH" and stkLive == 11,
		"2m Live AH must beat 10m Snapshot, got " .. tostring(pLive) .. " / " .. tostring(srcLive))
	local fpLive, fsrcLive = ns.GetFallbackMarketPrice(95111)
	check(fpLive == 5000 and fsrcLive == "Live AH",
		"GetFallbackMarketPrice: 2m Live AH must beat 10m Snapshot, got " .. tostring(fpLive) .. " / " .. tostring(fsrcLive))
	local lpLive, lsrcLive = ns.GetLastKnownAHPrice(95111)
	check(lpLive == 5000 and lsrcLive == "Live AH Scan",
		"GetLastKnownAHPrice: 2m Live AH must beat 10m Snapshot, got " .. tostring(lpLive) .. " / " .. tostring(lsrcLive))
	check(ns.GetNumListed(95111) == 11, "GetNumListed: 2m Live AH qty (11) must beat 10m Snapshot qty (44)")

	-- Equal timestamp tie -> Live AH wins (liveAt >= snapAt)
	db.ahPrices[econKey][95111].at = nowTs - 600
	ns.InvalidatePriceCache()
	local pTie, srcTie = ns.GetItemMarketPrice(95111)
	check(pTie == 5000 and srcTie == "Live AH", "Tie timestamp must prefer Live AH, got " .. tostring(pTie) .. " / " .. tostring(srcTie))

	-- 19c. Legacy OFF pure newest-wins beyond 90m / 6h cutoffs
	seedSnap(nowTs - 28800, 6200, 44, 6200) -- 8h old
	db.ahPrices[econKey][95111] = { price = 5000, qty = 11, at = nowTs - 36000 } -- 10h old
	ns.InvalidatePriceCache()
	local pOldSnap, srcOldSnap = ns.GetItemMarketPrice(95111)
	check(pOldSnap == 6200 and srcOldSnap == "Snapshot",
		"Legacy OFF: 8h Snapshot must beat 10h Saved AH, got " .. tostring(pOldSnap) .. " / " .. tostring(srcOldSnap))

	db.ahPrices[econKey][95111].at = nowTs - 18000 -- 5h old > 8h snapshot
	ns.InvalidatePriceCache()
	local pOldLive, srcOldLive = ns.GetItemMarketPrice(95111)
	check(pOldLive == 5000 and srcOldLive == "Saved AH Scan",
		"Legacy OFF: 5h Saved AH must beat 8h Snapshot, got " .. tostring(pOldLive) .. " / " .. tostring(srcOldLive))

	-- 19d. liveRec.absent edge cases (newer vs older vs stale)
	-- Fresh absent (2m) NEWER than 10m Snapshot -> Not listed on AH, numListed == 0
	seedSnap(nowTs - 600, 6200, 44, 6200)
	db.ahPrices[econKey][95111] = { absent = true, qty = 0, at = nowTs - 120, lastPrice = 4900 }
	ns.InvalidatePriceCache()
	local pAbsNew, srcAbsNew, stkAbsNew = ns.GetItemMarketPrice(95111)
	check(pAbsNew == nil and srcAbsNew == "Not listed (Live AH)" and stkAbsNew == 0,
		"Fresh absent scan newer than Snapshot must return Not listed (Live AH), got " .. tostring(pAbsNew) .. " / " .. tostring(srcAbsNew))
	check(ns.GetNumListed(95111) == 0, "GetNumListed: fresh absent scan newer than Snapshot must return 0")
	local fpAbs = ns.GetFallbackMarketPrice(95111)
	check(fpAbs == 6200, "GetFallbackMarketPrice must ignore absent and return Snapshot (6200), got " .. tostring(fpAbs))

	-- Fresh absent (20m) OLDER than 5m Snapshot -> Snapshot wins for price & numListed!
	seedSnap(nowTs - 300, 6200, 44, 6200)
	db.ahPrices[econKey][95111] = { absent = true, qty = 0, at = nowTs - 1200, lastPrice = 4900 }
	ns.InvalidatePriceCache()
	local pAbsOld, srcAbsOld, stkAbsOld = ns.GetItemMarketPrice(95111)
	check(pAbsOld == 6200 and srcAbsOld == "Snapshot" and stkAbsOld == 44,
		"5m Snapshot newer than 20m absent scan must win, got " .. tostring(pAbsOld) .. " / " .. tostring(srcAbsOld))
	check(ns.GetNumListed(95111) == 44,
		"GetNumListed: 5m Snapshot newer than 20m absent scan must return 44, got " .. tostring(ns.GetNumListed(95111)))

	-- Stale absent (2h) does NOT short-circuit Not listed when 4h Snapshot exists
	seedSnap(nowTs - 14400, 6200, 44, 6200)
	db.ahPrices[econKey][95111] = { absent = true, qty = 0, at = nowTs - 7200 }
	ns.InvalidatePriceCache()
	local pAbsStale, srcAbsStale = ns.GetItemMarketPrice(95111)
	check(pAbsStale == 6200 and srcAbsStale == "Snapshot",
		"Stale absent scan must not block Snapshot fallback, got " .. tostring(pAbsStale) .. " / " .. tostring(srcAbsStale))

	-- 19e. BuildSupplyPool newest-wins between ahLots (lotAt) and Snapshot Depth (snapAt)
	seedSnap(nowTs - 300, 6200, 44, 6200)
	db.ahLots[econKey] = {
		[95111] = {
			at = nowTs - 1200, -- 20m old < 5m snapshot
			lots = { { price = 5000, qty = 10 } },
		},
	}
	ns.InvalidatePriceCache()
	local poolSnapWins = ns.BuildSupplyPool({ respectStock = true })
	local lotsSnapWins = poolSnapWins:getLots(95111)
	check(lotsSnapWins ~= nil and #lotsSnapWins >= 1 and lotsSnapWins[1].source == "Snapshot Depth" and lotsSnapWins[1].price == 6200,
		"BuildSupplyPool: 5m Snapshot Depth must beat 20m ahLots, got " .. tostring(lotsSnapWins and lotsSnapWins[1] and lotsSnapWins[1].source))

	db.ahLots[econKey][95111].at = nowTs - 60 -- 1m old > 5m snapshot
	ns.InvalidatePriceCache()
	local poolLiveWins = ns.BuildSupplyPool({ respectStock = true })
	local lotsLiveWins = poolLiveWins:getLots(95111)
	check(lotsLiveWins ~= nil and #lotsLiveWins >= 1 and lotsLiveWins[1].source == "AH Lot" and lotsLiveWins[1].price == 5000,
		"BuildSupplyPool: 1m ahLots must beat 5m Snapshot Depth, got " .. tostring(lotsLiveWins and lotsLiveWins[1] and lotsLiveWins[1].source))

	nowTs = savedNow
end)()

-- 20. GetAllAuctionHousesForItem avoids unpacking non-home economies into ns.snapshotParsed
do
	local savedRaw = ns.snapshotRaw
	local savedParsed = ns.snapshotParsed
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}

	local tsBase = nowTs - 120
	local function loadHouse(ek, minB, mkt, qty, numA, delta)
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", ek,
			string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1}]], tsBase))
		local payload = "95222:" .. table.concat({
			encB32(minB), encB32(mkt), encB32(mkt), encB32(qty), encB32(numA), encB32(delta),
		}, ",")
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", ek, "13468:" .. table.concat({
			encB32(50000), encB32(50000), encB32(50000), encB32(10), encB32(2), encB32(0),
		}, ",") .. ";" .. payload)
	end

	loadHouse("Normal-Horde", 11000, 12000, 15, 3, 10)
	loadHouse("Normal-Alliance", 22000, 24000, 25, 5, 20)
	loadHouse("PvP-Horde", 33000, 35000, 7, 2, 30)
	ns.snapshotParsed = {}
	ns.InvalidatePriceCache()

	local res = ns.Pricing.GetAllAuctionHousesForItem(95222, "Normal-Horde")
	check(type(res) == "table" and res.totalHouses == 3 and type(res.rows) == "table" and #res.rows == 3,
		"GetAllAuctionHousesForItem returns all 3 seeded economies")
	check(ns.snapshotParsed["Normal-Alliance"] == nil and ns.snapshotParsed["PvP-Horde"] == nil,
		"GetAllAuctionHousesForItem leaves non-home economies unparsed in ns.snapshotParsed")

	local byEcon = {}
	for _, r in ipairs(res.rows) do byEcon[r.economy] = r end
	check(byEcon["Normal-Horde"] and byEcon["Normal-Horde"].listed == true
		and byEcon["Normal-Horde"].minBuyout == 11000 and byEcon["Normal-Horde"].marketValue == 12000
		and byEcon["Normal-Horde"].qty == 15 and byEcon["Normal-Horde"].numAuctions == 3
		and byEcon["Normal-Horde"].updatedAt == tsBase - 10,
		"GetAllAuctionHousesForItem exact values for home Normal-Horde")
	check(byEcon["Normal-Alliance"] and byEcon["Normal-Alliance"].listed == true
		and byEcon["Normal-Alliance"].minBuyout == 22000 and byEcon["Normal-Alliance"].marketValue == 24000
		and byEcon["Normal-Alliance"].qty == 25 and byEcon["Normal-Alliance"].numAuctions == 5
		and byEcon["Normal-Alliance"].updatedAt == tsBase - 20,
		"GetAllAuctionHousesForItem exact zero-unpack values for Normal-Alliance")
	check(byEcon["PvP-Horde"] and byEcon["PvP-Horde"].listed == true
		and byEcon["PvP-Horde"].minBuyout == 33000 and byEcon["PvP-Horde"].marketValue == 35000
		and byEcon["PvP-Horde"].qty == 7 and byEcon["PvP-Horde"].numAuctions == 2
		and byEcon["PvP-Horde"].updatedAt == tsBase - 30,
		"GetAllAuctionHousesForItem exact zero-unpack values for PvP-Horde")

	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	ns.InvalidatePriceCache()
end

---------------------------------------------------------------------------------------------------
-- 25. Bounded Heatmap Cache (<= 256 per economy), Cold-Economy Eviction & TrimMemory()
---------------------------------------------------------------------------------------------------
do
	local savedRaw = ns.snapshotRaw
	local savedParsed = ns.snapshotParsed
	local savedHeatmap = ns.snapshotHeatmapCache
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	ns.InvalidatePriceCache()

	local econs = { "Normal-Horde", "Normal-Alliance", "PvP-Horde" }
	local heatParts = {}
	local latestParts = {}
	for i = 1, 320 do
		local id = 96000 + i
		latestParts[i] = table.concat({
			tostring(id) .. ":" .. encB32(1000 + i),
			encB32(1100 + i),
			encB32(1050 + i),
			encB32(10 + (i % 5)),
			encB32(3),
			"0",
		}, ",")
		heatParts[i] = tostring(id) .. ":0=" .. table.concat({
			encB32(1000 + i),
			encB32(950 + i),
			encB32(10),
			"2",
		}, ",")
	end
	local latestStr = table.concat(latestParts, ";") .. ";"
	local heatStr = table.concat(heatParts, ";") .. ";"

	for _, ek in ipairs(econs) do
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", ek, string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=320,heatmapCount=320}]], nowTs - 60))
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", ek, latestStr)
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", ek, heatStr)
	end

	-- Query > 300 distinct hit items on Normal-Horde -> decoded hits capped at <= 256
	for i = 1, 320 do
		local hm = ns.Pricing.GetItemHeatmap(96000 + i, "Normal-Horde")
		check(hm ~= nil and hm.itemID == 96000 + i, "GetItemHeatmap decoded item " .. tostring(96000 + i))
	end
	-- Query > 520 distinct missing items -> misses capped at <= 512
	for i = 1, 560 do
		local miss = ns.Pricing.GetItemHeatmap(97000 + i, "Normal-Horde")
		check(miss == nil, "Missing heatmap item returns nil")
	end

	local econCache = ns.snapshotHeatmapCache["Normal-Horde"]
	check(type(econCache) == "table", "Normal-Horde heatmap cache table created")
	local hitCount, missCount = 0, 0
	for _, v in pairs(econCache) do
		if v == false then
			missCount = missCount + 1
		elseif type(v) == "table" then
			hitCount = hitCount + 1
		end
	end
	check(hitCount == 256, "snapshotHeatmapCache decoded grid entries capped at 256, got " .. tostring(hitCount))
	check(missCount == 512, "snapshotHeatmapCache miss entries capped at 512, got " .. tostring(missCount))
	check(econCache[96001] == nil and econCache[96064] == nil and econCache[96065] ~= nil and econCache[96320] ~= nil,
		"FIFO/LRU eviction drops oldest decoded items (96001..96064) and keeps newest 256 (96065..96320)")

	-- Touching oldest surviving item (96065) promotes it in LRU so adding 96001 evicts 96066 instead
	local touched = ns.Pricing.GetItemHeatmap(96065, "Normal-Horde")
	check(touched ~= nil and touched.itemID == 96065, "Touching 96065 hits LRU cache")
	local redecoded = ns.Pricing.GetItemHeatmap(96001, "Normal-Horde")
	check(redecoded ~= nil and redecoded.itemID == 96001, "Re-querying evicted 96001 re-decodes cleanly")
	check(econCache[96065] ~= nil and econCache[96066] == nil,
		"LRU touch keeps 96065 resident and evicts unreferenced 96066")

	-- Querying > 2 economies evicts cold economies while keeping active Normal-Horde intact
	ns.QueryLocalSnapshot(96001, "Normal-Horde")
	ns.QueryLocalSnapshot(96001, "Normal-Alliance")
	ns.QueryLocalSnapshot(96001, "PvP-Horde")
	local parsedEcons = 0
	for _ in pairs(ns.snapshotParsed) do parsedEcons = parsedEcons + 1 end
	check(parsedEcons <= 2 and ns.snapshotParsed["Normal-Horde"] ~= nil,
		"Cold-economy eviction caps parsed economies <= 2 while retaining active Normal-Horde (got " .. tostring(parsedEcons) .. ")")

	-- TrimMemory() clears all heatmap caches and non-active parsed economies while preserving raw on-demand re-parse
	local trimRes = ns.Pricing.TrimMemory()
	check(type(trimRes) == "table" and trimRes.clearedHeatmaps >= 1,
		"TrimMemory reports cleared heatmap economy count")
	check(next(ns.snapshotHeatmapCache) == nil, "TrimMemory clears ns.snapshotHeatmapCache completely")
	check(ns.snapshotParsed["Normal-Alliance"] == nil and ns.snapshotParsed["PvP-Horde"] == nil,
		"TrimMemory evicts cold non-active snapshotParsed entries")
	check(ns.snapshotRaw["Normal-Horde"] ~= nil and ns.snapshotRaw["PvP-Horde"] ~= nil,
		"TrimMemory preserves compact raw snapshot strings for on-demand re-parse")

	local postTrimHm = ns.Pricing.GetItemHeatmap(96320, "Normal-Horde")
	local postTrimColdPrice = ns.QueryLocalSnapshot(96010, "PvP-Horde")
	check(postTrimHm ~= nil and postTrimHm.itemID == 96320 and postTrimColdPrice == 1010,
		"After TrimMemory(), active heatmaps and cold-economy prices re-parse cleanly on demand")

	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	ns.snapshotHeatmapCache = savedHeatmap
	ns.InvalidatePriceCache()
end

-- Cycle 2 regressions: H-CORE-17, H-CORE-20, H-CORE-23, H-CORE-24
;(function()
	local nan = 0 / 0
	local inf = math.huge
	local secTbl = setmetatable({}, {
		__index = function() error("secret tbl index") end,
		__newindex = function() error("secret tbl newindex") end,
	})
	local prevSecT = _G.issecrettable
	_G.issecrettable = function(v) return v == secTbl end

	-- H-CORE-17: snapshot readers reject NaN / Inf / fractional item IDs without crashing memo tables
	for _, badID in ipairs({ nan, inf, -inf, 12.75, 0, -5, secTbl }) do
		local okA, rA = pcall(ns.Pricing.GetAllAuctionHousesForItem, badID, "Normal-Horde")
		local okD, rD = pcall(ns.Pricing.GetItemSnapshotDepth, badID, "Normal-Horde")
		local okV, rV = pcall(ns.Pricing.GetItemSnapshotVelocity, badID, "Normal-Horde")
		local okH, rH = pcall(ns.Pricing.GetItemHeatStrip24h, badID, "Normal-Horde")
		local okM, rM = pcall(ns.Pricing.GetItemHeatmap, badID, "Normal-Horde")
		check(okA and rA == nil and okD and rD == nil and okV and rV == nil and okH and rH == nil and okM and rM == nil,
			"H-CORE-17: snapshot readers return nil safely for bad itemID")
	end

	-- H-CORE-20: writ cooldown APIs reject NaN/Inf/fractional questIDs, scalar/secret opts, and Inf seconds
	check(ns.RecordWritTurnInCooldown(nan, 1794360000) == false, "H-CORE-20: RecordWritTurnInCooldown rejects NaN")
	check(ns.RecordWritTurnInCooldown(inf, 1794360000) == false, "H-CORE-20: RecordWritTurnInCooldown rejects Inf")
	check(ns.RecordWritTurnInCooldown(12.5, 1794360000) == false, "H-CORE-20: RecordWritTurnInCooldown rejects fractional ID")
	local okW1, w1 = pcall(ns.GetWritCooldownInfo, { questID = 79001 }, 123)
	local okW2, w2 = pcall(ns.GetWritCooldownInfo, { questID = 79001 }, secTbl)
	local okW3, w3 = pcall(ns.GetWritCooldownInfo, nan)
	local okW4, w4 = pcall(ns.GetWritCooldownInfo, inf)
	local okW5, w5 = pcall(ns.GetWritCooldownInfo, 12.5)
	check(okW1 and type(w1) == "table" and okW2 and type(w2) == "table", "H-CORE-20: GetWritCooldownInfo survives scalar/secret opts")
	check(okW3 and w3.hasCooldown == false and okW4 and w4.hasCooldown == false and okW5 and w5.hasCooldown == false,
		"H-CORE-20: GetWritCooldownInfo rejects NaN/Inf/fractional questIDs")
	check(ns.FormatWritCooldownShort == nil and ns.GetDailyQuestResetSeconds == nil and ns.IsWritCompletedOnChar == nil,
		"CORE-070: pre-Dec-8 daily-writ relics removed")

	-- H-CORE-23: BuildCrateRows/BuildReputationOverview sanitize opts & never leak evalDepth
	local okC1 = pcall(ns.BuildCrateRows, 123)
	local okC2 = pcall(ns.BuildCrateRows, { search = 123 })
	local okO1 = pcall(ns.BuildReputationOverview, 123)
	local okO2 = pcall(ns.BuildReputationOverview, { search = 123, simStartRep = "bad_rep" })
	check(okC1 and okC2 and okO1 and okO2, "H-CORE-23: row builders survive non-table opts and bad search/simStartRep")
	check(ns.BuildRecipeRows == nil, "CORE-070: dead ns.BuildRecipeRows removed")
	check(ns._evalCache == nil, "H-CORE-23: _evalCache is nil after builder calls (zero evalDepth leak)")

	-- H-CORE-24: SyncLiveRecipeReagents & RecordRecipeYieldRange reject secret/NaN/Inf
	local sampleSpell = ns.RECIPES and ns.RECIPES[1] and ns.RECIPES[1].spellID or 8339
	local okS1, rS1 = pcall(ns.SyncLiveRecipeReagents, sampleSpell, { secTbl })
	local okS2, rS2 = pcall(ns.SyncLiveRecipeReagents, sampleSpell, { { nan, 1 } })
	local okS3, rS3 = pcall(ns.SyncLiveRecipeReagents, sampleSpell, { { 2840, inf } })
	check(okS1 and rS1 == false and okS2 and rS2 == false and okS3 and rS3 == false,
		"H-CORE-24: SyncLiveRecipeReagents rejects secret/NaN/Inf reagents cleanly")
	local okY1, rY1 = pcall(ns.RecordRecipeYieldRange, nan, 1, 2)
	local okY2, rY2 = pcall(ns.RecordRecipeYieldRange, sampleSpell, nan, 2)
	local okY3, rY3 = pcall(ns.RecordRecipeYieldRange, sampleSpell, inf, inf)
	check(okY1 and rY1 == false and okY2 and rY2 == false and okY3 and rY3 == false,
		"H-CORE-24: RecordRecipeYieldRange rejects NaN/Inf spellID and yields")

	_G.issecrettable = prevSecT
end)()

---------------------------------------------------------------------------------------------------
-- 26. Lazy HIST24 & HIST7D Ingestion, META Counts, Exact Timestamp Lookup & Cache Clearing
---------------------------------------------------------------------------------------------------
;(function()
	local econKey = "Normal-Horde"
	local savedNow = nowTs
	local savedRaw = ns.snapshotRaw
	local savedParsed = ns.snapshotParsed
	local savedHeatmap = ns.snapshotHeatmapCache
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	db.economy = "auto"
	db.priceSource = "auto"
	db.ahPrices = { [econKey] = {} }
	db.ahSnapshots = { [econKey] = {} }
	db.ahDaily = { [econKey] = {} }
	db.ahHistory = { [econKey] = {} }

	local refTs = 1795362300 -- 2026-11-22 15:45:00 UTC
	nowTs = refTs
	local curHour = math.floor(refTs / 3600)
	local startHour = curHour - 23
	local curDay = math.floor(refTs / 86400)
	local startDay = curDay - 6
	local hugeHistPrice = 1073741824 + 55555

	local h24Slots = {}
	for i = 0, 23 do h24Slots[i + 1] = "" end
	h24Slots[1] = encB32(80000)          -- startHour (curHour - 23)
	h24Slots[6] = encB32(85000)          -- startHour + 5
	h24Slots[24] = encB32(110000)        -- curHour
	local h24Item2 = {}
	for i = 0, 23 do h24Item2[i + 1] = "" end
	h24Item2[10] = encB32(hugeHistPrice) -- startHour + 9

	local h7dSlots = {}
	for i = 0, 6 do h7dSlots[i + 1] = "" end
	h7dSlots[1] = encB32(60000)          -- startDay (curDay - 6)
	h7dSlots[4] = encB32(75000)          -- startDay + 3
	h7dSlots[7] = encB32(110000)         -- curDay
	local h7dItem2 = {}
	for i = 0, 6 do h7dItem2[i + 1] = "" end
	h7dItem2[2] = encB32(hugeHistPrice)  -- startDay + 1

	local epochBefore = ns.priceCacheEpoch
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"META",
		econKey,
		string.format(
			[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,heatmapCount=0,hist24Count=2,hist7dCount=2}]],
			refTs
		)
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"LATEST",
		econKey,
		table.concat({
			"13468:" .. table.concat({ encB32(250000), encB32(250000), encB32(250000), encB32(20), encB32(5), "0" }, ","),
			"95001:" .. table.concat({ encB32(99999), encB32(99999), encB32(99999), encB32(10), encB32(2), "0" }, ","),
		}, ";")
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"HIST24",
		econKey,
		table.concat({
			"13468:" .. encB32(startHour) .. "," .. table.concat(h24Slots, ","),
			"95001:" .. encB32(startHour) .. "," .. table.concat(h24Item2, ","),
		}, ";")
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"HIST7D",
		econKey,
		table.concat({
			"13468:" .. encB32(startDay) .. "," .. table.concat(h7dSlots, ","),
			"95001:" .. encB32(startDay) .. "," .. table.concat(h7dItem2, ","),
		}, ";")
	)

	-- Zero startup overhead: batch bumps epoch once; HIST24/HIST7D indexes stay nil until queried
	check(ns.priceCacheEpoch == epochBefore + 1,
		"Batch ingest with HIST24+HIST7D must bump priceCacheEpoch once, got delta=" .. tostring(ns.priceCacheEpoch - epochBefore))
	local raw = ns.snapshotRaw[econKey]
	check(raw ~= nil and raw.hist24Index == nil and raw.hist24Decoded == nil
		and raw.hist7dIndex == nil and raw.hist7dDecoded == nil,
		"HIST24/HIST7D indexes and decoded tables must remain nil until lazily queried")

	local meta = ns.Pricing.GetSnapshotMeta(econKey)
	check(meta ~= nil and meta.hist24Count == 2 and meta.hist7dCount == 2,
		"GetSnapshotMeta must expose hist24Count=2 and hist7dCount=2")

	-- Lazy per-item decode for HIST24
	local d24 = ns.Pricing.GetItemSnapshotHist24(13468, econKey)
	check(d24 ~= nil and d24.startHour == startHour and d24.updatedAt == refTs,
		"GetItemSnapshotHist24 returned unexpected metadata")
	check(d24.prices[startHour] == 80000 and d24.prices[startHour + 5] == 85000
		and d24.prices[curHour] == 110000 and d24.prices[startHour + 1] == nil,
		"GetItemSnapshotHist24 decoded prices mismatch")
	check(raw.hist24Decoded[95001] == nil,
		"GetItemSnapshotHist24 must lazily decode only the requested item")

	-- Lazy per-item decode for HIST7D + >2^30 price check
	local d7 = ns.Pricing.GetItemSnapshotHist7d(13468, econKey)
	check(d7 ~= nil and d7.startDay == startDay and d7.updatedAt == refTs,
		"GetItemSnapshotHist7d returned unexpected metadata")
	check(d7.prices[startDay] == 60000 and d7.prices[startDay + 3] == 75000
		and d7.prices[curDay] == 110000 and d7.prices[startDay + 1] == nil,
		"GetItemSnapshotHist7d decoded prices mismatch")
	local d24Huge = ns.Pricing.GetItemSnapshotHist24(95001, econKey)
	check(d24Huge ~= nil and d24Huge.prices[startHour + 9] == hugeHistPrice,
		"HIST24 must decode >2^30 Base32 prices accurately")

	-- Exact timestamp lookup via GetItemHistoricalPriceAt (NEVER falls back to LATEST=250000!)
	local pH, srcH = ns.Pricing.GetItemHistoricalPriceAt(13468, (startHour + 5) * 3600 + 1234, econKey)
	check(pH == 85000 and srcH == "hist24",
		"GetItemHistoricalPriceAt must match exact epochHour from hist24, got " .. tostring(pH) .. " / " .. tostring(srcH))

	local pD, srcD = ns.Pricing.GetItemHistoricalPriceAt(13468, (startDay + 3) * 86400 + 40000, econKey)
	check(pD == 75000 and srcD == "hist7d",
		"GetItemHistoricalPriceAt must match exact epochDay from hist7d when outside hist24, got " .. tostring(pD) .. " / " .. tostring(srcD))

	local pUnobsDay, srcUnobsDay = ns.Pricing.GetItemHistoricalPriceAt(13468, (startDay + 1) * 86400 + 7200, econKey)
	check(pUnobsDay == nil and srcUnobsDay == nil,
		"GetItemHistoricalPriceAt must return nil for unobserved day (NEVER LATEST), got " .. tostring(pUnobsDay))

	local pOld, srcOld = ns.Pricing.GetItemHistoricalPriceAt(13468, (startDay - 4) * 86400, econKey)
	check(pOld == nil and srcOld == nil,
		"GetItemHistoricalPriceAt must return nil for >7d past timestamp (NEVER LATEST), got " .. tostring(pOld))

	local nanVal = 0 / 0
	for _, badTs in ipairs({ nanVal, math.huge, -math.huge, 0, -100, "bad" }) do
		local okBad, rBad = pcall(ns.Pricing.GetItemHistoricalPriceAt, 13468, badTs, econKey)
		check(okBad and rBad == nil, "GetItemHistoricalPriceAt must safely reject invalid epochSec")
	end

	-- 27. MarketScan.GetItemTrend24h & GetItemTrend7d chronological HIST24/HIST7D fill + live wins
	-- Load DIFFERENT HEAT24 (999999) and HEAT7X24 (888888) values to verify HIST24/HIST7D wins cleanly
	local bogusH24 = {}
	for i = 1, 24 do bogusH24[i] = encB32(999999) end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"HEAT24",
		econKey,
		"13468:" .. table.concat({ encB32(999999), encB32(999999), encB32(50), encB32(5), encB32(10), "-1", "0", "-1", "0" }, ",")
			.. "|" .. table.concat(bogusH24, ",")
	)
	local bogusH7 = {}
	for dow0 = 0, 6 do
		bogusH7[#bogusH7 + 1] = tostring(dow0 * 24 + 12) .. "=" .. table.concat({ encB32(888888), encB32(888888), encB32(50), encB32(4) }, ",")
	end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", econKey, "13468:" .. table.concat(bogusH7, "|"))

	-- Pure snapshot chronological 24h curve: ONLY the 3 HIST24 hours appear (no bogus 999999 HEAT24 fill!)
	local t24Chron = ns.MarketScan.GetItemTrend24h(13468, econKey, refTs)
	check(t24Chron ~= nil and t24Chron.source == "snapshot" and t24Chron.hoursCollected == 3,
		"GetItemTrend24h with HIST24 must use exact chronological hours (3), got "
			.. tostring(t24Chron and t24Chron.source) .. " / " .. tostring(t24Chron and t24Chron.hoursCollected))
	check(t24Chron.startPrice24h == 80000 and t24Chron.currentPrice == 110000 and t24Chron.direction == "up",
		"GetItemTrend24h chronological HIST24 prices mismatch: " .. tostring(t24Chron.startPrice24h) .. " -> " .. tostring(t24Chron.currentPrice))
	check(t24Chron.points[1].h == startHour and t24Chron.points[1].source == "snapshot"
		and t24Chron.points[2].h == startHour + 5 and t24Chron.points[2].price == 85000
		and t24Chron.points[3].h == curHour and t24Chron.points[3].price == 110000,
		"GetItemTrend24h chronological HIST24 point hours/prices mismatch")

	-- Pure snapshot chronological 7d curve: ONLY the 3 HIST7D days appear (no bogus 888888 HEAT7X24 fill!)
	local t7Chron = ns.MarketScan.GetItemTrend7d(13468, econKey, refTs)
	check(t7Chron ~= nil and t7Chron.source == "snapshot" and t7Chron.daysCollected == 3,
		"GetItemTrend7d with HIST7D must use exact chronological days (3), got "
			.. tostring(t7Chron and t7Chron.source) .. " / " .. tostring(t7Chron and t7Chron.daysCollected))
	check(t7Chron.startPrice7d == 60000 and t7Chron.currentPrice == 110000 and t7Chron.direction == "up",
		"GetItemTrend7d chronological HIST7D prices mismatch: " .. tostring(t7Chron.startPrice7d) .. " -> " .. tostring(t7Chron.currentPrice))

	-- Live ahSnapshots & ahDaily win on overlapping hour/day while HIST24/HIST7D fills missing slots
	db.ahSnapshots[econKey][13468] = { (startHour + 5) * 3600 + 600, 92000, 7 }
	local t24LiveWins = ns.MarketScan.GetItemTrend24h(13468, econKey, refTs)
	check(t24LiveWins ~= nil and t24LiveWins.source == "merged" and t24LiveWins.hoursCollected == 3,
		"GetItemTrend24h live+HIST24 must return source='merged' with 3 hours")
	local byH = {}
	for _, pt in ipairs(t24LiveWins.points) do byH[pt.h] = pt end
	check(byH[startHour].price == 80000 and byH[startHour + 5].price == 92000 and byH[curHour].price == 110000,
		"GetItemTrend24h live ahSnapshots must override HIST24 on overlapping hour while keeping snapshot hours")

	db.ahDaily[econKey][13468] = {
		{ d = curDay, lastP = 123000, obsP = 123000, lastQ = 9, at = refTs - 60 },
	}
	local t7LiveWins = ns.MarketScan.GetItemTrend7d(13468, econKey, refTs)
	check(t7LiveWins ~= nil and t7LiveWins.source == "merged" and t7LiveWins.daysCollected == 3
		and t7LiveWins.startPrice7d == 60000 and t7LiveWins.currentPrice == 123000,
		"GetItemTrend7d live ahDaily must override HIST7D on today while keeping chronological HIST7D days")

	-- META re-ingest and CLEARED invalidate HIST24/HIST7D caches cleanly
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"META",
		econKey,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=0,hist24Count=0,hist7dCount=0}]], refTs + 60)
	)
	check(ns.Pricing.GetItemSnapshotHist24(13468, econKey) == nil
		and ns.Pricing.GetItemSnapshotHist7d(13468, econKey) == nil
		and ns.Pricing.GetItemHistoricalPriceAt(13468, (startHour + 5) * 3600, econKey) == nil,
		"Fresh META re-ingest must clear HIST24/HIST7D caches")

	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HIST24", econKey, "13468:" .. encB32(startHour) .. "," .. table.concat(h24Slots, ","))
	check(ns.Pricing.GetItemSnapshotHist24(13468, econKey) ~= nil, "HIST24 reloads cleanly after META")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "_global", "1")
	check(ns.Pricing.GetItemSnapshotHist24(13468, econKey) == nil
		and ns.Pricing.GetItemSnapshotHist7d(13468, econKey) == nil,
		"CLEARED must wipe all HIST24/HIST7D data and caches")

	db.ahSnapshots = {}
	db.ahDaily = {}
	db.ahHistory = {}
	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	ns.snapshotHeatmapCache = savedHeatmap
	nowTs = savedNow
	ns.InvalidatePriceCache()
end)()

---------------------------------------------------------------------------------------------------
-- 28. Shared Scoped Quick Refresh Engine (StartScopedQuickRefresh / CancelQuickRefresh / GetQuickRefreshState)
---------------------------------------------------------------------------------------------------
;(function()
	local savedAHFrame = _G.AuctionHouseFrame
	local savedCAH = _G.C_AuctionHouse
	local savedGetTime = _G.GetTime
	local savedTimerAfter = C_Timer and C_Timer.After
	local savedTimerNew = C_Timer and C_Timer.NewTimer
	local econKey = "Normal-Horde"
	db.ahPrices = db.ahPrices or {}
	db.ahPrices[econKey] = {}
	db.ahLots = db.ahLots or {}
	db.ahLots[econKey] = {}

	local fakeMono = 5000
	_G.GetTime = function() return fakeMono end
	local pendingTimers = {}
	C_Timer.After = function(_, fn) pendingTimers[#pendingTimers + 1] = fn end
	C_Timer.NewTimer = function(_, fn)
		local t = { cancelled = false, fn = fn }
		function t:Cancel() self.cancelled = true end
		return t
	end

	local ahShown = false
	_G.AuctionHouseFrame = { IsShown = function() return ahShown end }

	local sentQueries = {}
	local requestedMore = 0
	local mockCommResults = {
		[13468] = { { unitPrice = 84500, quantity = 12, numOwnerItems = 0, timeLeftSeconds = 43200 } },
		[14047] = { { unitPrice = 520, quantity = 40, numOwnerItems = 0, timeLeftSeconds = 43200 } },
	}
	local vendorKeepID, vendorSkipID
	for vid in pairs(ns.VENDOR_REAGENTS or {}) do
		if not vendorKeepID then vendorKeepID = vid
		elseif not vendorSkipID then vendorSkipID = vid; break end
	end
	if vendorKeepID then
		mockCommResults[vendorKeepID] = { { unitPrice = 150, quantity = 5, numOwnerItems = 0, timeLeftSeconds = 43200 } }
	end

	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		GetItemKeyInfo = function(key) return { itemID = key.itemID, itemName = "Item " .. tostring(key.itemID), isCommodity = true } end,
		HasSearchResults = function() return false end,
		SendBrowseQuery = function() end,
		SendSearchQuery = function(key)
			sentQueries[#sentQueries + 1] = key.itemID
		end,
		GetNumCommoditySearchResults = function(id)
			local rows = mockCommResults[id]
			return rows and #rows or 0
		end,
		GetCommoditySearchResultInfo = function(id, idx)
			local rows = mockCommResults[id]
			return rows and rows[idx] or nil
		end,
		-- Intentionally return false to verify 1-page Quick Refresh NEVER calls RequestMore!
		HasFullCommoditySearchResults = function() return false end,
		RequestMoreCommoditySearchResults = function() requestedMore = requestedMore + 1 end,
	}

	-- 28a. Closed AH returns false, "ah_closed"
	local okClosed, errClosed = ns.MarketScan.StartScopedQuickRefresh({ 13468 }, { scopeKey = "deep", label = "Deep Analysis" })
	check(okClosed == false and errClosed == "ah_closed",
		"StartScopedQuickRefresh with AH closed must return false, 'ah_closed', got " .. tostring(okClosed) .. " / " .. tostring(errClosed))
	check(ns.MarketScan.GetQuickRefreshState("deep") == nil, "GetQuickRefreshState must be nil when inactive")

	-- 28b. Open AH: preempts full browse, deduplicates, skips pure vendor reagent unless keepVendorTargets
	ahShown = true
	ns.app.refreshAllMarketValues()
	check(ns.MarketScan.GetState().active == true, "Expected full browse active before Quick Refresh preemption")

	local progressEvents = {}
	local completedSummary = nil
	local stateDuringComplete = "unset"
	local inputList = { 13468, 13468, -5, 0, 14047 }
	if vendorSkipID then inputList[#inputList + 1] = vendorSkipID end
	local keepMap = nil
	if vendorKeepID then
		inputList[#inputList + 1] = vendorKeepID
		keepMap = { [vendorKeepID] = true }
	end
	local expectedTotal = vendorKeepID and 3 or 2

	local okStart, startedCount = ns.MarketScan.StartScopedQuickRefresh(inputList, {
		scopeKey = "deep",
		label = "Deep Analysis",
		keepVendorTargets = keepMap,
		onProgress = function(st) progressEvents[#progressEvents + 1] = st end,
		onComplete = function(summary)
			completedSummary = summary
			stateDuringComplete = ns.MarketScan.GetQuickRefreshState("deep")
		end,
	})
	check(okStart == true and startedCount == expectedTotal,
		"StartScopedQuickRefresh must deduplicate & filter vendor reagents, expected " .. expectedTotal .. ", got " .. tostring(startedCount))
	check(ns.MarketScan.GetState().active == false,
		"StartScopedQuickRefresh must preempt active full browse scan")

	local st0 = ns.MarketScan.GetQuickRefreshState("deep")
	check(st0 ~= nil and st0.active == true and st0.scopeKey == "deep"
		and st0.done == 0 and st0.total == expectedTotal and st0.label == "Deep Analysis",
		"GetQuickRefreshState initial snapshot mismatch")
	check(#sentQueries == 1 and sentQueries[1] == 13468,
		"First queued Quick Refresh item must dispatch immediately")

	-- Complete all queued items one by one
	for step = 1, expectedTotal do
		local curID = sentQueries[step]
		ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_RECEIVED", curID)
		fakeMono = fakeMono + 1
		while #pendingTimers > 0 do
			local fn = table.remove(pendingTimers, 1)
			fn()
		end
	end

	check(requestedMore == 0, "Quick Refresh must stay strictly 1-page (RequestMore calls=" .. tostring(requestedMore) .. ")")
	check(completedSummary ~= nil and completedSummary.scopeKey == "deep"
		and completedSummary.done == expectedTotal and completedSummary.total == expectedTotal
		and completedSummary.updated == expectedTotal and completedSummary.failed == 0
		and completedSummary.cancelled == false,
		"Quick Refresh onComplete summary mismatch")
	check(stateDuringComplete == nil and ns.MarketScan.GetQuickRefreshState("deep") == nil,
		"GetQuickRefreshState must be nil before onComplete fires and after completion")
	check(db.ahPrices[econKey][13468] and db.ahPrices[econKey][13468].price == 84500
		and db.ahPrices[econKey][14047] and db.ahPrices[econKey][14047].price == 520,
		"Quick Refresh must persist live AH prices for refreshed items")
	if vendorSkipID then
		check(db.ahPrices[econKey][vendorSkipID] == nil, "Skipped pure vendor reagent must not be scanned")
	end
	if vendorKeepID then
		check(db.ahPrices[econKey][vendorKeepID] and db.ahPrices[econKey][vendorKeepID].price == 150,
			"Vendor reagent in keepVendorTargets must be scanned")
	end

	-- 28c. Re-invoking same scopeKey toggles cancel cleanly and returns true, "cancelled"
	fakeMono = fakeMono + 5
	local okQL, cntQL = ns.MarketScan.StartScopedQuickRefresh({ 13468, 14047 }, { scopeKey = "quicklook", label = "Quick Look" })
	check(okQL == true and cntQL == 2 and ns.MarketScan.GetQuickRefreshState("quicklook") ~= nil,
		"Second scope 'quicklook' must start cleanly")
	local okToggle, reasonToggle = ns.MarketScan.StartScopedQuickRefresh({ 13468, 14047 }, { scopeKey = "quicklook", label = "Quick Look" })
	check(okToggle == true and reasonToggle == "cancelled" and ns.MarketScan.GetQuickRefreshState("quicklook") == nil,
		"Calling StartScopedQuickRefresh on an active scopeKey must cancel and return true, 'cancelled'")

	-- 28d. AUCTION_HOUSE_CLOSED cancels any remaining active quick refresh scope cleanly
	fakeMono = fakeMono + 5
	local okWL = ns.MarketScan.StartScopedQuickRefresh({ 13468, 14047 }, { scopeKey = "watchlist", label = "Watchlist" })
	check(okWL == true and ns.MarketScan.GetQuickRefreshState("watchlist") ~= nil, "Watchlist scope active before AH close")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_CLOSED")
	check(ns.MarketScan.GetQuickRefreshState("watchlist") == nil, "AUCTION_HOUSE_CLOSED must cancel active quick refresh scope")

	-- 28e. Secret-value / secret-table hardening on AuctionHouseFrame & C_AuctionHouse.MakeItemKey
	local prevSecV, prevSecT = _G.issecretvalue, _G.issecrettable
	local secretVal = {}
	local secretTbl = setmetatable({}, {
		__index = function() error("secret tbl index") end,
		__call = function() error("secret fn call") end,
	})
	_G.issecretvalue = function(v) return v == secretVal or v == secretTbl end
	_G.issecrettable = function(v) return v == secretTbl end

	-- Secret AuctionHouseFrame table must return false, "ah_closed" without throwing
	local savedMockAH = _G.AuctionHouseFrame
	_G.AuctionHouseFrame = secretTbl
	local okSecAH, resSecAH, errSecAH = pcall(ns.MarketScan.StartScopedQuickRefresh, { 13468 }, { scopeKey = "sec_ah" })
	check(okSecAH and resSecAH == false and errSecAH == "ah_closed",
		"Secret AuctionHouseFrame must safely return false, 'ah_closed'")

	-- Secret IsShown() return value must be rejected as closed (not truthy)
	_G.AuctionHouseFrame = { IsShown = function() return secretVal end }
	local okSecSh, resSecSh, errSecSh = pcall(ns.MarketScan.StartScopedQuickRefresh, { 13468 }, { scopeKey = "sec_sh" })
	check(okSecSh and resSecSh == false and errSecSh == "ah_closed",
		"Secret IsShown() return value must safely return false, 'ah_closed'")
	_G.AuctionHouseFrame = savedMockAH

	-- Secret C_AuctionHouse.MakeItemKey value or secret key return must fall back to clean base key without throwing
	local savedMakeKey = _G.C_AuctionHouse.MakeItemKey
	_G.C_AuctionHouse.MakeItemKey = secretTbl
	fakeMono = fakeMono + 5
	local okSecMK, resSecMK, cntSecMK = pcall(ns.MarketScan.StartScopedQuickRefresh, { 13468 }, { scopeKey = "sec_mk1" })
	check(okSecMK and resSecMK == true and cntSecMK == 1,
		"Secret C_AuctionHouse.MakeItemKey field must fall back cleanly without throwing")
	local secJob1 = ns.MarketScan.GetBagStatus()
	check(secJob1 ~= nil and secJob1.itemKey ~= secretTbl and secJob1.itemKey.itemID == 13468,
		"Fallback base itemKey must be queued when MakeItemKey is secret")
	ns.MarketScan.CancelQuickRefresh("sec_mk1")

	_G.C_AuctionHouse.MakeItemKey = function() return secretTbl end
	fakeMono = fakeMono + 5
	local okSecMK2, resSecMK2, cntSecMK2 = pcall(ns.MarketScan.StartScopedQuickRefresh, { 13468 }, { scopeKey = "sec_mk2" })
	check(okSecMK2 and resSecMK2 == true and cntSecMK2 == 1,
		"MakeItemKey returning secret table must fall back cleanly without queuing secret key")
	local secJob2 = ns.MarketScan.GetBagStatus()
	check(secJob2 ~= nil and secJob2.itemKey ~= secretTbl and secJob2.itemKey.itemID == 13468,
		"Secret key returned by MakeItemKey must NEVER be queued on bagScan.job")
	ns.MarketScan.CancelQuickRefresh("sec_mk2")

	_G.C_AuctionHouse.MakeItemKey = savedMakeKey
	_G.issecretvalue = prevSecV
	_G.issecrettable = prevSecT

	-- Restore mocks cleanly
	_G.AuctionHouseFrame = savedAHFrame
	_G.C_AuctionHouse = savedCAH
	_G.GetTime = savedGetTime
	if C_Timer then
		C_Timer.After = savedTimerAfter
		C_Timer.NewTimer = savedTimerNew
	end
	db.ahPrices[econKey] = {}
	db.ahLots[econKey] = {}
end)()

---------------------------------------------------------------------------------------------------
-- 29. Scoped Quick Refresh Batch Fast Path (SearchForItemKeys <= 50/query), Chunking, Fallback,
--     Hook Self-Cancel Guard & Secret BrowseResult Hardening
---------------------------------------------------------------------------------------------------
;(function()
	local savedAHFrame = _G.AuctionHouseFrame
	local savedCAH = _G.C_AuctionHouse
	local savedGetTime = _G.GetTime
	local savedTimerAfter = C_Timer and C_Timer.After
	local savedTimerNew = C_Timer and C_Timer.NewTimer
	local savedAppRefresh = ns.app and ns.app.refresh
	local savedVariants = db.ahVariants
	local econKey = "Normal-Horde"

	db.ahPrices = db.ahPrices or {}
	db.ahPrices[econKey] = {}
	db.ahLots = db.ahLots or {}
	db.ahLots[econKey] = {}
	db.ahDaily = db.ahDaily or {}
	db.ahDaily[econKey] = {}
	db.ahHistory = db.ahHistory or {}
	db.ahHistory[econKey] = {}
	db.ahSnapshots = db.ahSnapshots or {}
	db.ahSnapshots[econKey] = {}
	db.ahVariants = {}

	local fakeMono = 6000
	_G.GetTime = function() return fakeMono end
	local pendingAfter = {}
	local activeTimers = {}
	local lastTimeoutWait = nil
	C_Timer.After = function(delay, fn)
		pendingAfter[#pendingAfter + 1] = { delay = delay, fn = fn }
	end
	C_Timer.NewTimer = function(wait, fn)
		lastTimeoutWait = wait
		local t = { cancelled = false, wait = wait, fn = fn }
		function t:Cancel() self.cancelled = true end
		activeTimers[#activeTimers + 1] = t
		return t
	end

	local refreshCalls = 0
	ns.app.refresh = function()
		refreshCalls = refreshCalls + 1
	end
	_G.AuctionHouseFrame = { IsShown = function() return true end }

	-- 29a. 6-item Green Lens batch fast path via C_AuctionHouse.SearchForItemKeys
	local searchKeysCalls = {}
	local sendSearchCalls = {}
	local requestMoreCalls = 0
	local mockBrowseRows = {}
	local mockBrowseFull = true
	local origSearchKeysFn = function(keys, sorts)
		searchKeysCalls[#searchKeysCalls + 1] = { keys = keys, sorts = sorts }
	end

	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		GetItemKeyInfo = function(key) return { itemID = key.itemID, itemName = "Item " .. tostring(key.itemID), isCommodity = true } end,
		HasSearchResults = function() return false end,
		SendBrowseQuery = function() end,
		SearchForItemKeys = origSearchKeysFn,
		SearchForFavorites = function() end,
		SendSearchQuery = function(key) sendSearchCalls[#sendSearchCalls + 1] = key.itemID end,
		GetBrowseResults = function() return mockBrowseRows end,
		HasFullBrowseResults = function() return mockBrowseFull end,
		RequestMoreBrowseResults = function() requestMoreCalls = requestMoreCalls + 1 end,
	}

	local greenLensIDs = { 10504, 7910, 3864, 7909, 7972, 7068 }
	for _, gid in ipairs(greenLensIDs) do
		check(not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[gid]),
			"Green Lens test item " .. tostring(gid) .. " must not be a vendor reagent")
	end
	-- Pre-seed 7972 with a prior live quote to verify lastPrice/lastAt preservation when absent
	db.ahPrices[econKey][7972] = { price = 12500, lastPrice = 12500, lastAt = nowTs - 600, qty = 4, absent = false, at = nowTs - 600 }
	-- Pre-seed stale ahLots on 7910 to verify stale lots clear on fresher browse batch
	db.ahLots[econKey][7910] = { at = nowTs - 600, lots = { { price = 99999, qty = 1 } } }

	mockBrowseRows = {
		-- Two suffix variants of Green Lens (10504): must aggregate lowest positive minPrice (42000) and summed qty (5)
		{ itemKey = { itemID = 10504, itemLevel = 49, itemSuffix = 10, battlePetSpeciesID = 0 }, minPrice = 50000, totalQuantity = 2 },
		{ itemKey = { itemID = 10504, itemLevel = 49, itemSuffix = 20, battlePetSpeciesID = 0 }, minPrice = 42000, totalQuantity = 3 },
		-- Standard commodities / reagents
		{ itemKey = { itemID = 7910, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 3400, totalQuantity = 18 },
		{ itemKey = { itemID = 3864, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 1250, totalQuantity = 44 },
		-- Bid-only listing (qty > 0, minPrice = 0): price=nil, qty=3, absent=false
		{ itemKey = { itemID = 7068, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 0, totalQuantity = 3 },
		-- Unrelated row outside batchIDSet (must be ignored)
		{ itemKey = { itemID = 999111, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 100, totalQuantity = 5 },
		-- 7909 and 7972 intentionally absent from full results!
	}
	mockBrowseFull = true

	local progressGL = {}
	local summaryGL = nil
	local okGL, cntGL = ns.MarketScan.StartScopedQuickRefresh(greenLensIDs, {
		scopeKey = "green_lens",
		label = "Green Lens",
		onProgress = function(st) progressGL[#progressGL + 1] = st end,
		onComplete = function(s) summaryGL = s end,
	})
	check(okGL == true and cntGL == 6,
		"29a: 6-item Green Lens StartScopedQuickRefresh must return true, 6, got " .. tostring(okGL) .. " / " .. tostring(cntGL))
	check(#searchKeysCalls == 1 and #searchKeysCalls[1].keys == 6,
		"29a: 6-item Green Lens refresh must dispatch 1 single SearchForItemKeys call with 6 keys (got " .. tostring(#searchKeysCalls) .. ")")
	check(#sendSearchCalls == 0,
		"29a: batch fast path must make 0 SendSearchQuery calls (got " .. tostring(#sendSearchCalls) .. ")")
	check(refreshCalls == 0,
		"29a: app.refresh() must not fire before batch results arrive (got " .. tostring(refreshCalls) .. ")")
	check(lastTimeoutWait == 2.5,
		"29a: batch quick refresh timeout must be 2.5s (got " .. tostring(lastTimeoutWait) .. ")")

	-- 29d (part 1): ensureMarketScanHooks hooked SearchForItemKeys AND internal dispatch guard preserved job.browseToken
	check(_G.C_AuctionHouse.SearchForItemKeys ~= origSearchKeysFn,
		"29d: ensureMarketScanHooks must wrap C_AuctionHouse.SearchForItemKeys via hooksecurefunc")
	local activeBatchJob = ns.MarketScan.GetBagStatus()
	check(activeBatchJob ~= nil and activeBatchJob.isQuickRefreshBatch == true and activeBatchJob.browseToken ~= nil,
		"29d: internal SearchForItemKeys dispatch guard must NOT self-cancel job.browseToken")

	-- Deliver single AUCTION_HOUSE_BROWSE_RESULTS_UPDATED event
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")

	check(db.ahPrices[econKey][10504] and db.ahPrices[econKey][10504].price == 42000
		and db.ahPrices[econKey][10504].qty == 5 and db.ahPrices[econKey][10504].absent == false,
		"29a: Green Lens must aggregate lowest minPrice (42000) and summed qty (5)")
	check(db.ahPrices[econKey][7910] and db.ahPrices[econKey][7910].price == 3400
		and db.ahPrices[econKey][7910].qty == 18 and db.ahPrices[econKey][7910].absent == false
		and db.ahPrices[econKey][7910].itemWide == true,
		"29a: Star Ruby (7910) must persist live price=3400, qty=18, itemWide=true")
	check(db.ahLots[econKey][7910] == nil,
		"29a: stale ahLots on 7910 must be cleared when fresher browse price is written")
	check(db.ahDaily[econKey][7910] ~= nil and db.ahHistory[econKey][7910] ~= nil and db.ahSnapshots[econKey][7910] ~= nil,
		"29a: itemWide batch update must record history snapshot & daily bucket for 7910")
	check(db.ahPrices[econKey][3864] and db.ahPrices[econKey][3864].price == 1250 and db.ahPrices[econKey][3864].qty == 44,
		"29a: Citrine (3864) price/qty mismatch")
	check(db.ahPrices[econKey][7068] and db.ahPrices[econKey][7068].price == nil
		and db.ahPrices[econKey][7068].qty == 3 and db.ahPrices[econKey][7068].absent == false,
		"29a: bid-only item (7068) with writeQty>0 must record price=nil, qty=3, absent=false")
	check(db.ahPrices[econKey][7972] and db.ahPrices[econKey][7972].price == nil
		and db.ahPrices[econKey][7972].qty == 0 and db.ahPrices[econKey][7972].absent == true
		and db.ahPrices[econKey][7972].lastPrice == 12500 and db.ahPrices[econKey][7972].lastAt == nowTs - 600,
		"29a: absent item 7972 must mark qty=0, absent=true while preserving lastPrice/lastAt")
	check(db.ahPrices[econKey][7909] and db.ahPrices[econKey][7909].price == nil
		and db.ahPrices[econKey][7909].qty == 0 and db.ahPrices[econKey][7909].absent == true,
		"29a: absent item 7909 must mark qty=0, absent=true")
	check(db.ahPrices[econKey][999111] == nil,
		"29a: unrelated browse row outside batchIDSet must not be written")
	check(refreshCalls == 1,
		"29a: app.refresh() must fire ONCE on batch completion (got " .. tostring(refreshCalls) .. ")")
	check(summaryGL ~= nil and summaryGL.scopeKey == "green_lens"
		and summaryGL.total == 6 and summaryGL.done == 6 and summaryGL.updated == 6
		and summaryGL.failed == 0 and summaryGL.cancelled == false,
		"29a: onComplete summary must report exact 6/6 updated count")
	check(ns.MarketScan.GetQuickRefreshState("green_lens") == nil,
		"29a: scope state must be nil after completion")

	-- 29b. 55 items chunk cleanly into 2 batches (50 + 5), with multi-page RequestMoreBrowseResults on batch 1
	searchKeysCalls = {}
	sendSearchCalls = {}
	requestMoreCalls = 0
	refreshCalls = 0
	local ids55 = {}
	for i = 1, 55 do ids55[i] = 98100 + i end

	local page1Rows, page2Rows, batch2Rows = {}, {}, {}
	for i = 1, 25 do
		page1Rows[i] = { itemKey = { itemID = 98100 + i, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 1000 + i, totalQuantity = 2 }
	end
	for i = 26, 50 do
		page2Rows[#page2Rows + 1] = { itemKey = { itemID = 98100 + i, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 1000 + i, totalQuantity = 4 }
	end
	for i = 51, 55 do
		batch2Rows[#batch2Rows + 1] = { itemKey = { itemID = 98100 + i, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 2000 + i, totalQuantity = 7 }
	end

	mockBrowseRows = page1Rows
	mockBrowseFull = false
	local progress55 = {}
	local summary55 = nil
	local ok55, cnt55 = ns.MarketScan.StartScopedQuickRefresh(ids55, {
		scopeKey = "bulk55",
		label = "Bulk 55",
		onProgress = function(st) progress55[#progress55 + 1] = st end,
		onComplete = function(s) summary55 = s end,
	})
	check(ok55 == true and cnt55 == 55, "29b: 55-item refresh must return true, 55")
	check(#searchKeysCalls == 1 and #searchKeysCalls[1].keys == 50,
		"29b: Batch 1 must dispatch first 50 itemKeys immediately (got " .. tostring(searchKeysCalls[1] and #searchKeysCalls[1].keys) .. ")")
	local _, qLeft = ns.MarketScan.GetBagStatus()
	check(qLeft == 1, "29b: exactly 1 remaining batch job (5 items) must sit in queue, got " .. tostring(qLeft))

	-- Page 1 of Batch 1 arrives with HasFullBrowseResults() == false -> must call RequestMoreBrowseResults()
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(requestMoreCalls == 1, "29b: incomplete browse results must trigger RequestMoreBrowseResults (got " .. tostring(requestMoreCalls) .. ")")
	check(refreshCalls == 0, "29b: app.refresh() must remain 0 while paginating Batch 1")
	check(#searchKeysCalls == 1, "29b: Batch 2 must wait until Batch 1 completes")

	-- Page 2 of Batch 1 arrives via AUCTION_HOUSE_BROWSE_RESULTS_ADDED with HasFullBrowseResults() == true
	mockBrowseFull = true
	mockBrowseRows = batch2Rows
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", page2Rows)

	check(refreshCalls == 0,
		"29b: app.refresh() must stay suppressed after Batch 1 while Batch 2 is still queued (got " .. tostring(refreshCalls) .. ")")
	check(#searchKeysCalls == 2 and #searchKeysCalls[2].keys == 5,
		"29b: Batch 2 must dispatch immediately with remaining 5 itemKeys (got calls=" .. tostring(#searchKeysCalls)
			.. " len=" .. tostring(searchKeysCalls[2] and #searchKeysCalls[2].keys) .. ")")
	check(summary55 == nil, "29b: onComplete must not fire before final batch finishes")
	local stMid = ns.MarketScan.GetQuickRefreshState("bulk55")
	check(stMid ~= nil and stMid.done == 50 and stMid.total == 55,
		"29b: mid-scope progress must report done=50, total=55 (got " .. tostring(stMid and stMid.done) .. ")")

	-- Deliver Batch 2 results
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(#sendSearchCalls == 0, "29b: 55-item batch refresh must make 0 SendSearchQuery calls")
	check(refreshCalls == 1, "29b: app.refresh() must fire ONCE after final batch completes (got " .. tostring(refreshCalls) .. ")")
	check(summary55 ~= nil and summary55.total == 55 and summary55.done == 55 and summary55.updated == 55 and summary55.failed == 0,
		"29b: 55-item onComplete summary mismatch")
	check(db.ahPrices[econKey][98101] and db.ahPrices[econKey][98101].price == 1001
		and db.ahPrices[econKey][98150] and db.ahPrices[econKey][98150].price == 1050
		and db.ahPrices[econKey][98155] and db.ahPrices[econKey][98155].price == 2055,
		"29b: items across both batches and pages must all persist exact prices")

	-- 29d (part 2): External SearchForItemKeys call MUST cancel active job.browseToken so foreign rows are ignored
	searchKeysCalls = {}
	db.ahPrices[econKey][98101] = { price = 1001, qty = 2, at = nowTs - 10 }
	local okExt = ns.MarketScan.StartScopedQuickRefresh({ 98101 }, { scopeKey = "ext_guard", label = "Guard" })
	check(okExt == true, "29d: ext_guard batch started")
	local jobBeforeExt = ns.MarketScan.GetBagStatus()
	check(jobBeforeExt ~= nil and jobBeforeExt.browseToken ~= nil, "29d: job.browseToken active before external call")
	-- Simulate external addon calling C_AuctionHouse.SearchForItemKeys while our batch is waiting
	_G.C_AuctionHouse.SearchForItemKeys({ { itemID = 98101, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } }, {})
	check(jobBeforeExt.browseToken == nil,
		"29d: external SearchForItemKeys call must wipe active job.browseToken")
	mockBrowseRows = { { itemKey = { itemID = 98101, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 1, totalQuantity = 999 } }
	mockBrowseFull = true
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(db.ahPrices[econKey][98101].price == 1001,
		"29d: foreign browse results after external SearchForItemKeys must NOT poison saved price")
	ns.MarketScan.CancelQuickRefresh("ext_guard")

	-- 29c. Missing SearchForItemKeys falls back cleanly to SendSearchQuery per-item, maxTries=1, 1.5s timeout, 1x app.refresh()
	local fbSendCalls = {}
	local fbCommRows = {
		[98161] = { { unitPrice = 4100, quantity = 6, numOwnerItems = 0, timeLeftSeconds = 43200 } },
		[98162] = { { unitPrice = 5200, quantity = 8, numOwnerItems = 0, timeLeftSeconds = 43200 } },
		[98163] = { { unitPrice = 6300, quantity = 10, numOwnerItems = 0, timeLeftSeconds = 43200 } },
	}
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		GetItemKeyInfo = function(key) return { itemID = key.itemID, itemName = "Item " .. tostring(key.itemID), isCommodity = true } end,
		HasSearchResults = function() return false end,
		SendBrowseQuery = function() end,
		SendSearchQuery = function(key) fbSendCalls[#fbSendCalls + 1] = key.itemID end,
		GetNumCommoditySearchResults = function(id) return fbCommRows[id] and #fbCommRows[id] or 0 end,
		GetCommoditySearchResultInfo = function(id, idx) return fbCommRows[id] and fbCommRows[id][idx] or nil end,
		HasFullCommoditySearchResults = function() return true end,
	}
	refreshCalls = 0
	pendingAfter = {}
	activeTimers = {}
	local summaryFB = nil
	local okFB, cntFB = ns.MarketScan.StartScopedQuickRefresh({ 98161, 98162, 98163 }, {
		scopeKey = "fallback3",
		label = "Fallback 3",
		onComplete = function(s) summaryFB = s end,
	})
	check(okFB == true and cntFB == 3, "29c: fallback StartScopedQuickRefresh must queue 3 items")
	check(#fbSendCalls == 1 and fbSendCalls[1] == 98161, "29c: first fallback item must dispatch immediately via SendSearchQuery")
	check(lastTimeoutWait == 1.5, "29c: per-item fallback timeout must be 1.5s (got " .. tostring(lastTimeoutWait) .. ")")
	check(refreshCalls == 0, "29c: fallback must not call app.refresh() before final item completes")

	for step = 1, 3 do
		local curID = fbSendCalls[step]
		ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_RECEIVED", curID)
		if step < 3 then
			check(refreshCalls == 0, "29c: fallback must suppress app.refresh() on item " .. tostring(step))
			check(#pendingAfter > 0 and math.abs(pendingAfter[#pendingAfter].delay - 0.05) < 1e-6,
				"29c: per-item fallback inter-item gap must be 0.05s (got " .. tostring(pendingAfter[#pendingAfter] and pendingAfter[#pendingAfter].delay) .. ")")
			fakeMono = fakeMono + 0.1
			while #pendingAfter > 0 do
				local entry = table.remove(pendingAfter, 1)
				entry.fn()
			end
		end
	end
	check(#fbSendCalls == 3 and refreshCalls == 1,
		"29c: fallback must dispatch 3 SendSearchQuery calls and fire app.refresh() ONCE (refresh=" .. tostring(refreshCalls) .. ")")
	check(summaryFB ~= nil and summaryFB.updated == 3 and summaryFB.failed == 0,
		"29c: fallback onComplete summary must report 3/3 updated")
	check(db.ahPrices[econKey][98161].price == 4100 and db.ahPrices[econKey][98163].price == 6300,
		"29c: fallback must persist live prices for all 3 items")

	-- Verify maxTries = 1 on unthrottled fallback timeout (fails cleanly on first timeout without retry)
	fbSendCalls = {}
	activeTimers = {}
	local summaryTimeout = nil
	ns.MarketScan.StartScopedQuickRefresh({ 98161 }, {
		scopeKey = "fb_timeout",
		onComplete = function(s) summaryTimeout = s end,
	})
	check(#fbSendCalls == 1 and #activeTimers == 1, "29c: timeout test dispatched 1 query and armed 1 timer")
	activeTimers[1].fn()
	check(#fbSendCalls == 1 and summaryTimeout ~= nil and summaryTimeout.failed == 1 and summaryTimeout.updated == 0,
		"29c: unthrottled per-item fallback must use maxTries=1 and fail cleanly on first timeout")

	-- 29e. Secret BrowseResult fields/tables & secret SearchForItemKeys never crash
	local prevSecV, prevSecT = _G.issecretvalue, _G.issecrettable
	local secretVal = { __secret = true }
	local secretTbl = setmetatable({}, {
		__index = function() error("secret browse table indexed") end,
		__newindex = function() error("secret browse table mutated") end,
		__call = function() error("secret browse fn called") end,
	})
	_G.issecretvalue = function(v) return v == secretVal or v == secretTbl end
	_G.issecrettable = function(v) return v == secretTbl end

	db.ahPrices[econKey][98201] = { price = 7777, lastPrice = 7777, lastAt = nowTs - 60, qty = 2, absent = false, at = nowTs - 60 }
	db.ahPrices[econKey][98202] = { price = 8888, lastPrice = 8888, lastAt = nowTs - 60, qty = 3, absent = false, at = nowTs - 60 }
	db.ahPrices[econKey][98204] = { price = 6666, lastPrice = 6666, lastAt = nowTs - 60, qty = 4, absent = false, at = nowTs - 60 }

	local secBrowseRows = {
		secretTbl,
		{ itemKey = secretTbl, minPrice = 100, totalQuantity = 5 },
		{ itemKey = { itemID = secretVal }, minPrice = 200, totalQuantity = 5 },
		{ itemKey = { itemID = 98201, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = secretVal, totalQuantity = 5 },
		{ itemKey = { itemID = 98202, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 3000, totalQuantity = secretVal },
		{ itemKey = { itemID = 98203, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 4500, totalQuantity = 9 },
	}
	local secFullReturn = true
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		SendBrowseQuery = function() end,
		SearchForItemKeys = function() end,
		GetBrowseResults = function() return secBrowseRows end,
		HasFullBrowseResults = function() return secFullReturn end,
	}

	local summarySec = nil
	local okSec1 = pcall(function()
		ns.MarketScan.StartScopedQuickRefresh({ 98201, 98202, 98203, 98204 }, {
			scopeKey = "sec_browse",
			onComplete = function(s) summarySec = s end,
		})
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	end)
	check(okSec1 == true and summarySec ~= nil,
		"29e: secret BrowseResult rows and fields must never throw")
	check(db.ahPrices[econKey][98203] and db.ahPrices[econKey][98203].price == 4500 and db.ahPrices[econKey][98203].qty == 9,
		"29e: clean row 98203 in mixed secret batch must still update cleanly")
	check(db.ahPrices[econKey][98201].price == 7777 and db.ahPrices[econKey][98202].price == 8888,
		"29e: rows with secret minPrice/totalQuantity must preserve prior saved prices")
	check(db.ahPrices[econKey][98204].price == 6666 and db.ahPrices[econKey][98204].absent == false,
		"29e: unseen item 98204 must NOT be marked absent when an unknown secret row was present")

	-- GetBrowseResults() returning a secret table directly + HasFullBrowseResults() returning secretVal must never throw
	secBrowseRows = secretTbl
	secFullReturn = secretVal
	local okSec2 = pcall(function()
		ns.MarketScan.StartScopedQuickRefresh({ 98204 }, { scopeKey = "sec_ret" })
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	end)
	check(okSec2 == true and db.ahPrices[econKey][98204].price == 6666,
		"29e: secret GetBrowseResults table and secret HasFullBrowseResults must never throw or corrupt prices")

	-- Secret C_AuctionHouse.SearchForItemKeys field must safely fall back to SendSearchQuery
	local secFallbackSent = 0
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		GetItemKeyInfo = function(key) return { itemID = key.itemID, isCommodity = true } end,
		HasSearchResults = function() return false end,
		SearchForItemKeys = secretTbl,
		SendSearchQuery = function() secFallbackSent = secFallbackSent + 1 end,
	}
	local okSec3 = pcall(function()
		ns.MarketScan.StartScopedQuickRefresh({ 98204 }, { scopeKey = "sec_fn" })
	end)
	check(okSec3 == true and secFallbackSent == 1,
		"29e: secret SearchForItemKeys field must fall back cleanly to SendSearchQuery without throwing")
	ns.MarketScan.CancelQuickRefresh("sec_fn")

	-- Restore mocks cleanly
	_G.issecretvalue = prevSecV
	_G.issecrettable = prevSecT
	_G.AuctionHouseFrame = savedAHFrame
	_G.C_AuctionHouse = savedCAH
	_G.GetTime = savedGetTime
	if ns.app then ns.app.refresh = savedAppRefresh end
	if C_Timer then
		C_Timer.After = savedTimerAfter
		C_Timer.NewTimer = savedTimerNew
	end
	db.ahVariants = savedVariants
	db.ahPrices[econKey] = {}
	db.ahLots[econKey] = {}
	db.ahDaily[econKey] = {}
	db.ahHistory[econKey] = {}
	db.ahSnapshots[econKey] = {}
end)()

---------------------------------------------------------------------------------------------------
-- 30. Cycle 1 Scoped Quick Refresh Hardening: Variant Expansion, Preserving HasKnownVariants,
--     Abort Callbacks, Immediate Throttle Reschedule, IsAHOpen(), AHChannel Priority, maxPages Fallback
---------------------------------------------------------------------------------------------------
;(function()
	local savedAHFrame = _G.AuctionHouseFrame
	local savedAF = _G.AuctionFrame
	local savedCAH = _G.C_AuctionHouse
	local savedGetTime = _G.GetTime
	local savedTimerAfter = C_Timer and C_Timer.After
	local savedTimerNew = C_Timer and C_Timer.NewTimer
	local savedAppRefresh = ns.app and ns.app.refresh
	local savedVariants = db.ahVariants
	local savedSellerStats = ns.SellerStats
	local econKey = "Normal-Horde"

	db.ahPrices = db.ahPrices or {}
	db.ahPrices[econKey] = {}
	db.ahLots = db.ahLots or {}
	db.ahLots[econKey] = {}
	db.ahDaily = db.ahDaily or {}
	db.ahDaily[econKey] = {}
	db.ahHistory = db.ahHistory or {}
	db.ahHistory[econKey] = {}
	db.ahSnapshots = db.ahSnapshots or {}
	db.ahSnapshots[econKey] = {}
	db.ahVariants = { [econKey] = {} }

	local fakeMono = 7000
	_G.GetTime = function() return fakeMono end
	local pendingAfter = {}
	local activeTimers = {}
	C_Timer.After = function(delay, fn)
		pendingAfter[#pendingAfter + 1] = { delay = delay, fn = fn }
	end
	C_Timer.NewTimer = function(wait, fn)
		local t = { cancelled = false, wait = wait, fn = fn }
		function t:Cancel() self.cancelled = true end
		activeTimers[#activeTimers + 1] = t
		return t
	end

	local refreshCalls = 0
	ns.app.refresh = function() refreshCalls = refreshCalls + 1 end
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end

	-- 30e. MarketScan.IsAHOpen() across modern, Classic, and secret frames
	local ahShown = true
	_G.AuctionHouseFrame = { IsShown = function() return ahShown end }
	_G.AuctionFrame = nil
	_G.C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end }
	local o1, m1 = ns.MarketScan.IsAHOpen()
	check(o1 == true and m1 == true, "30e: MarketScan.IsAHOpen returns true, true on open modern AH")
	ahShown = false
	local o2, m2 = ns.MarketScan.IsAHOpen()
	check(o2 == false and m2 == true, "30e: MarketScan.IsAHOpen returns false, true on closed modern AH")
	_G.AuctionHouseFrame = nil
	_G.C_AuctionHouse = nil
	_G.AuctionFrame = { IsShown = function() return true end }
	local o3, m3 = ns.MarketScan.IsAHOpen()
	check(o3 == true and m3 == false, "30e: MarketScan.IsAHOpen returns true, false on Classic AuctionFrame without C_AuctionHouse")
	local okClassic, errClassic = ns.MarketScan.StartScopedQuickRefresh({ 10504 }, { scopeKey = "classic_check" })
	check(okClassic == false and errClassic == "ah_closed",
		"30e: StartScopedQuickRefresh returns false, 'ah_closed' on Classic AH without C_AuctionHouse")
	_G.AuctionFrame = nil
	ahShown = true
	_G.AuctionHouseFrame = { IsShown = function() return ahShown end }

	-- 30a & 30b. Green Lens variant expansion via SellerStats.GetKeys + supplied key preservation + <=50 key chunking
	--            + unseen HasKnownVariants(10504) preserving prior quote instead of overwriting to absent=true
	local searchKeysCalls = {}
	local sendSearchCalls = {}
	local mockBrowseRows = {}
	local mockBrowseFull = true
	local mockReady = true
	local mockCommRows = {}
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return mockReady end,
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		GetItemKeyInfo = function(key) return { itemID = key.itemID, itemName = "Item " .. tostring(key.itemID), isCommodity = true } end,
		HasSearchResults = function() return false end,
		SendBrowseQuery = function() end,
		SearchForItemKeys = function(keys, sorts) searchKeysCalls[#searchKeysCalls + 1] = { keys = keys, sorts = sorts } end,
		SendSearchQuery = function(key) sendSearchCalls[#sendSearchCalls + 1] = key end,
		GetBrowseResults = function() return mockBrowseRows end,
		HasFullBrowseResults = function() return mockBrowseFull end,
		RequestMoreBrowseResults = function() end,
		GetNumCommoditySearchResults = function(id) return mockCommRows[id] and #mockCommRows[id] or 0 end,
		GetCommoditySearchResultInfo = function(id, idx) return mockCommRows[id] and mockCommRows[id][idx] or nil end,
		HasFullCommoditySearchResults = function() return true end,
	}

	local mockVariantKeys = {
		[10504] = {
			{ itemID = 10504, itemLevel = 49, itemSuffix = 10, battlePetSpeciesID = 0 },
			{ itemID = 10504, itemLevel = 49, itemSuffix = 20, battlePetSpeciesID = 0 },
		},
	}
	-- Also add 20 items with 3 variants each (60 total keys) + 1 item with 55 variants for <=50 chunk verification
	for i = 1, 20 do
		local vid = 99000 + i
		mockVariantKeys[vid] = {
			{ itemID = vid, itemLevel = 40, itemSuffix = 1, battlePetSpeciesID = 0 },
			{ itemID = vid, itemLevel = 40, itemSuffix = 2, battlePetSpeciesID = 0 },
		}
	end
	mockVariantKeys[99500] = {}
	for s = 1, 54 do
		mockVariantKeys[99500][s] = { itemID = 99500, itemLevel = 50, itemSuffix = s, battlePetSpeciesID = 0 }
	end

	ns.SellerStats = setmetatable({
		GetKeys = function(id)
			return mockVariantKeys[id] or {}
		end,
		HasIncompleteCoverage = function() return false end,
		Key = savedSellerStats and savedSellerStats.Key or function(k)
			if type(k) ~= "table" or not k.itemID then return nil end
			return string.format("%d:%d:%d:%d", k.itemID, k.itemLevel or 0, k.itemSuffix or 0, k.battlePetSpeciesID or 0), k
		end,
	}, { __index = savedSellerStats or {} })

	-- Seed prior live price on Green Lens (10504) and non-variant item (7909)
	db.ahPrices[econKey][10504] = { price = 42000, lastPrice = 42000, lastAt = nowTs - 120, qty = 5, absent = false, at = nowTs - 120 }
	db.ahPrices[econKey][7909] = { price = 1500, lastPrice = 1500, lastAt = nowTs - 120, qty = 2, absent = false, at = nowTs - 120 }
	local suppliedLensKey = { itemID = 10504, itemLevel = 49, itemSuffix = 15, battlePetSpeciesID = 0 }

	searchKeysCalls = {}
	mockBrowseRows = {} -- empty exact browse result
	mockBrowseFull = true
	local okLens, cntLens = ns.MarketScan.StartScopedQuickRefresh({ suppliedLensKey, 7909 }, { scopeKey = "lens_variants" })
	check(okLens == true and cntLens == 2, "30a: Green Lens + 7909 quick refresh started with 2 unique items")
	check(#searchKeysCalls == 1 and #searchKeysCalls[1].keys == 5,
		"30a: Green Lens must expand supplied(15) + SellerStats(10,20) + base(0) + 7909 base = 5 keys (got "
			.. tostring(searchKeysCalls[1] and #searchKeysCalls[1].keys) .. ")")
	local sawSuf10, sawSuf15, sawSuf20, sawBase = false, false, false, false
	for _, k in ipairs(searchKeysCalls[1].keys) do
		if k.itemID == 10504 then
			if k.itemSuffix == 10 then sawSuf10 = true
			elseif k.itemSuffix == 15 then sawSuf15 = true
			elseif k.itemSuffix == 20 then sawSuf20 = true
			elseif k.itemSuffix == 0 then sawBase = true end
		end
	end
	check(sawSuf10 and sawSuf15 and sawSuf20 and sawBase,
		"30a: SearchForItemKeys received supplied suffix 15, SellerStats suffixes 10 & 20, and base key")

	-- Empty browse arrives: 10504 has HasKnownVariants()==true -> MUST preserve prior 42000/qty 5/absent=false!
	-- 7909 has HasKnownVariants()==false -> MUST mark qty=0, absent=true!
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(db.ahPrices[econKey][10504].price == 42000 and db.ahPrices[econKey][10504].qty == 5
		and db.ahPrices[econKey][10504].absent == false,
		"30b: Unseen variant-key Green Lens (HasKnownVariants=true) must preserve prior quote, never overwrite to absent=true")
	check(db.ahPrices[econKey][7909].price == nil and db.ahPrices[econKey][7909].qty == 0
		and db.ahPrices[econKey][7909].absent == true,
		"30b: Unseen non-variant item (7909) still marks qty=0, absent=true")
	check(ns.AHChannel.GetOwner() == nil, "30f: AHChannel released cleanly after quick refresh finishes")

	-- 20 variant items x 3 keys = 60 keys must chunk strictly <= 50 keys per SearchForItemKeys call (48 + 12)
	searchKeysCalls = {}
	local ids20 = {}
	for i = 1, 20 do ids20[i] = 99000 + i end
	local ok20, cnt20 = ns.MarketScan.StartScopedQuickRefresh(ids20, { scopeKey = "chunk60" })
	check(ok20 == true and cnt20 == 20, "30a: 20 variant items queued")
	check(#searchKeysCalls == 1 and #searchKeysCalls[1].keys == 48,
		"30a: 20x3 keys chunk 1 must stay strictly <= 50 (16 items * 3 = 48 keys, got "
			.. tostring(searchKeysCalls[1] and #searchKeysCalls[1].keys) .. ")")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(#searchKeysCalls == 2 and #searchKeysCalls[2].keys == 12,
		"30a: 20x3 keys chunk 2 must dispatch remaining 12 keys (got "
			.. tostring(searchKeysCalls[2] and #searchKeysCalls[2].keys) .. ")")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")

	-- Single item with 55 keys (54 variants + base) must split <= 50 (50 + 5), merge minPrice/qty, and report done=1/1
	searchKeysCalls = {}
	local splitSummary = nil
	mockBrowseRows = {
		{ itemKey = { itemID = 99500, itemLevel = 50, itemSuffix = 1, battlePetSpeciesID = 0 }, minPrice = 50000, totalQuantity = 2 },
	}
	ns.MarketScan.StartScopedQuickRefresh({ 99500 }, { scopeKey = "split55", onComplete = function(s) splitSummary = s end })
	check(#searchKeysCalls == 1 and #searchKeysCalls[1].keys == 50,
		"30a: 55-key single item slice 1 strictly <= 50 keys")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(#searchKeysCalls == 2 and #searchKeysCalls[2].keys == 5,
		"30a: 55-key single item slice 2 dispatches remaining 5 keys")
	mockBrowseRows = {
		{ itemKey = { itemID = 99500, itemLevel = 50, itemSuffix = 52, battlePetSpeciesID = 0 }, minPrice = 38000, totalQuantity = 4 },
	}
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(splitSummary ~= nil and splitSummary.done == 1 and splitSummary.total == 1
		and db.ahPrices[econKey][99500].price == 38000 and db.ahPrices[econKey][99500].qty == 6,
		"30a: 55-key split item merges lowest minPrice (38000), summed qty (6), and counts done=1/1")

	-- 30c. app.cancelOrderBookScan() & nextBagJob() AH-closed abort fire st.onProgress(active=false, cancelled=true) + app.refresh()
	local progEvents1 = {}
	refreshCalls = 0
	ns.MarketScan.StartScopedQuickRefresh({ 7909, 7910 }, {
		scopeKey = "cancel_ob",
		label = "Cancel OB",
		onProgress = function(st) progEvents1[#progEvents1 + 1] = st end,
	})
	check(ns.AHChannel.GetOwner() == "market_scan", "30f: StartScopedQuickRefresh acquires market_scan AHChannel lease")
	ns.app.cancelOrderBookScan()
	local lastEv1 = progEvents1[#progEvents1]
	check(#progEvents1 == 2 and lastEv1.active == false and lastEv1.cancelled == true
		and lastEv1.scopeKey == "cancel_ob" and lastEv1.total == 2 and refreshCalls >= 1,
		"30c: app.cancelOrderBookScan must fire st.onProgress(active=false, cancelled=true) and app.refresh()")
	check(ns.MarketScan.GetQuickRefreshState("cancel_ob") == nil and ns.AHChannel.GetOwner() == nil,
		"30c: app.cancelOrderBookScan clears quickScopes and releases AHChannel")

	-- nextBagJob() AH-closed abort between batch 1 and batch 2
	local progEvents2 = {}
	local ids52 = {}
	for i = 1, 52 do ids52[i] = 98300 + i end
	mockBrowseRows = {}
	mockBrowseFull = true
	refreshCalls = 0
	ns.MarketScan.StartScopedQuickRefresh(ids52, {
		scopeKey = "ah_close_next",
		label = "Close Next",
		onProgress = function(st) progEvents2[#progEvents2 + 1] = st end,
	})
	ahShown = false -- AH closes right before batch 1 completes and transitions into nextBagJob() for batch 2!
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	local lastEv2 = progEvents2[#progEvents2]
	check(lastEv2 ~= nil and lastEv2.active == false and lastEv2.cancelled == true
		and lastEv2.scopeKey == "ah_close_next" and refreshCalls >= 1,
		"30c: nextBagJob() AH-closed abort must fire st.onProgress(active=false, cancelled=true) and app.refresh()")
	check(ns.MarketScan.GetQuickRefreshState("ah_close_next") == nil and ns.AHChannel.GetOwner() == nil,
		"30c: nextBagJob() AH-closed abort clears quickScopes and releases AHChannel")
	ahShown = true

	-- 30d. AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED cancels bagScan.timer immediately & reschedules via whenBagScanReady
	searchKeysCalls = {}
	activeTimers = {}
	pendingAfter = {}
	mockReady = true
	mockBrowseRows = {
		{ itemKey = { itemID = 7910, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 2900, totalQuantity = 10 },
	}
	mockBrowseFull = true
	ns.MarketScan.StartScopedQuickRefresh({ 7910 }, { scopeKey = "throttle_retry" })
	check(#searchKeysCalls == 1 and #activeTimers == 1 and activeTimers[1].cancelled == false,
		"30d: initial batch dispatched and armed 2.5s timeout")
	mockReady = false
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
	check(activeTimers[1].cancelled == true,
		"30d: AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED must cancel active 2.5s bagScan.timer immediately")
	check(#pendingAfter >= 1 and pendingAfter[#pendingAfter].delay < 1.0,
		"30d: throttled quick refresh schedules short whenBagScanReady retry (<1s) instead of waiting 2.5s")
	-- Advance mono time past short gap so whenBagScanReady registers bagScan.onReady (mockReady still false),
	-- then signal AUCTION_HOUSE_THROTTLED_SYSTEM_READY
	fakeMono = fakeMono + 0.5
	local gapCount = #pendingAfter
	for _ = 1, gapCount do
		local entry = table.remove(pendingAfter, 1)
		entry.fn()
	end
	mockReady = true
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
	check(#searchKeysCalls == 2,
		"30d: rescheduled batch dispatches immediately on AUCTION_HOUSE_THROTTLED_SYSTEM_READY (calls=" .. tostring(#searchKeysCalls) .. ")")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(db.ahPrices[econKey][7910].price == 2900 and ns.MarketScan.GetQuickRefreshState("throttle_retry") == nil,
		"30d: rescheduled batch completes and persists live price")

	-- 30f. ns.AHChannel arbitration (cart_buyer busy blocks StartScopedQuickRefresh) + priority ahead of background lot scans
	local okLease = ns.AHChannel.TryAcquire("cart_buyer", "commodity")
	check(okLease == true, "30f: cart_buyer acquired AHChannel")
	local okBusy, errBusy = ns.MarketScan.StartScopedQuickRefresh({ 7910 }, { scopeKey = "busy_test" })
	check(okBusy == false and errBusy == "busy",
		"30f: StartScopedQuickRefresh must respect cart_buyer AHChannel lease and return false, 'busy'")
	ns.AHChannel.Release("cart_buyer")

	-- Queue a background deep order-book lot scan sitting on QUERY_GAP wait (stage == nil), then start Quick Refresh
	searchKeysCalls = {}
	sendSearchCalls = {}
	pendingAfter = {}
	fakeMono = fakeMono + 0.01 -- right after lastSent so 1s QUERY_GAP holds the lot scan in stage==nil
	ns.app.scanOrderBookItems({ 98401, 98402, 98403 }, 100)
	local lotJob, lotQ = ns.MarketScan.GetBagStatus()
	check(lotJob ~= nil and lotJob.isOrderBookScan == true and lotQ == 2,
		"30f: background order-book lot scan active with 2 queued lots")
	local okPrio = ns.MarketScan.StartScopedQuickRefresh({ 7910 }, { scopeKey = "prio_over_lots" })
	local activeAfterPrio = ns.MarketScan.GetBagStatus()
	check(okPrio == true and activeAfterPrio ~= nil and activeAfterPrio.isQuickRefreshBatch == true and #searchKeysCalls == 1,
		"30f: Quick Refresh jumps ahead of idle background lot scan and dispatches immediately")
	ns.app.cancelOrderBookScan()

	-- 30g. maxPages truncation with full == false commits pages 1-4 hits AND requeues remaining unseen items cleanly
	searchKeysCalls = {}
	sendSearchCalls = {}
	pendingAfter = {}
	mockReady = true
	local reqMoreCount = 0
	_G.C_AuctionHouse.RequestMoreBrowseResults = function() reqMoreCount = reqMoreCount + 1 end
	local truncIDs = { 98501, 98502, 98503, 98504 }
	-- Pages 1..4 only return 98501 & 98502 with full == false (hits maxPages=4)
	mockBrowseRows = {
		{ itemKey = { itemID = 98501, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 1100, totalQuantity = 5 },
	}
	mockBrowseFull = false
	local truncSummary = nil
	ns.MarketScan.StartScopedQuickRefresh(truncIDs, {
		scopeKey = "trunc_requeue",
		onComplete = function(s) truncSummary = s end,
	})
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- page 1
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {
		{ itemKey = { itemID = 98502, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 2200, totalQuantity = 6 },
	}) -- page 2
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {
		{ itemKey = { itemID = 98501, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 1100, totalQuantity = 5 },
	}) -- page 3 (duplicate sig grows #results so not stalled)
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {
		{ itemKey = { itemID = 98502, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 2200, totalQuantity = 6 },
	}) -- page 4 -> hits maxPages=4 with full=false!

	check(db.ahPrices[econKey][98501] and db.ahPrices[econKey][98501].price == 1100
		and db.ahPrices[econKey][98502] and db.ahPrices[econKey][98502].price == 2200,
		"30g: pages 1-4 hits (98501, 98502) committed immediately when maxPages hit")
	check(truncSummary == nil and ns.MarketScan.GetQuickRefreshState("trunc_requeue") ~= nil
		and #searchKeysCalls == 2 and #searchKeysCalls[2].keys < 4,
		"30g: remaining unseen items (98503, 98504) requeued into smaller batch instead of silently dropped")

	-- Now simulate the smaller chunk ALSO hitting maxPages with full=false (or single item fallback) -> falls back to SendSearchQuery!
	mockBrowseRows = {}
	mockBrowseFull = false
	mockCommRows[98503] = { { unitPrice = 3300, quantity = 7, numOwnerItems = 0, timeLeftSeconds = 43200 } }
	mockCommRows[98504] = { { unitPrice = 4400, quantity = 8, numOwnerItems = 0, timeLeftSeconds = 43200 } }
	-- Finish smaller chunk #1 (98503) via 4 pages with full=false -> should fall back to SendSearchQuery for 98503!
	for p = 1, 4 do
		if p == 1 then
			ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		else
			ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {
				{ itemKey = { itemID = 999999, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 1, totalQuantity = 1 },
			})
		end
	end
	-- Complete SendSearchQuery for 98503
	fakeMono = fakeMono + 0.5
	while #pendingAfter > 0 do local e = table.remove(pendingAfter, 1); e.fn() end
	check(#sendSearchCalls >= 1 and sendSearchCalls[1].itemID == 98503,
		"30g: depth-1 truncated chunk falls back cleanly to SendSearchQuery for unseen 98503")
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_RECEIVED", 98503)
	-- Complete smaller chunk #2 (98504) cleanly with full=true
	fakeMono = fakeMono + 0.5
	while #pendingAfter > 0 do local e = table.remove(pendingAfter, 1); e.fn() end
	mockBrowseRows = {
		{ itemKey = { itemID = 98504, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 4400, totalQuantity = 8 },
	}
	mockBrowseFull = true
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(db.ahPrices[econKey][98503] and db.ahPrices[econKey][98503].price == 3300
		and db.ahPrices[econKey][98504] and db.ahPrices[econKey][98504].price == 4400,
		"30g: all requeued unseen items (98503 via SendSearchQuery, 98504 via smaller chunk) persisted exact prices")
	check(truncSummary ~= nil and truncSummary.done == 4 and truncSummary.total == 4 and truncSummary.updated == 4,
		"30g: truncated+requeued scope completes with exact done=4/4, updated=4 (got done="
			.. tostring(truncSummary and truncSummary.done) .. ", updated=" .. tostring(truncSummary and truncSummary.updated) .. ")")

	-- 30h. Cycle 2 Finding #1: Split item (>50 keys) Slice 1 failure & Slice 1 incomplete must NOT double-count done or commit partial quote
	db.ahPrices[econKey][99500] = { price = 41000, lastPrice = 41000, lastAt = nowTs - 60, qty = 3, absent = false, at = nowTs - 60 }
	searchKeysCalls = {}
	local splitFailSummary = nil
	mockBrowseRows = {
		{ itemKey = { itemID = 99500, itemLevel = 50, itemSuffix = 52, battlePetSpeciesID = 0 }, minPrice = 25000, totalQuantity = 2 },
	}
	mockBrowseFull = true
	ns.MarketScan.StartScopedQuickRefresh({ 99500 }, {
		scopeKey = "split55_fail",
		onComplete = function(s) splitFailSummary = s end,
	})
	check(#searchKeysCalls == 1 and #searchKeysCalls[1].keys == 50, "30h: Slice 1 dispatched (50 keys)")
	-- Fail Slice 1 via AUCTION_HOUSE_BROWSE_FAILURE
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_FAILURE")
	local stMidSplit = ns.MarketScan.GetQuickRefreshState("split55_fail")
	check(stMidSplit ~= nil and stMidSplit.done == 0 and stMidSplit.total == 1,
		"30h: Slice 1 failure must keep done=0/1 so Slice 2 does not double-count (got done=" .. tostring(stMidSplit and stMidSplit.done) .. ")")
	check(#searchKeysCalls == 2 and #searchKeysCalls[2].keys == 5, "30h: Slice 2 dispatched (5 keys) after Slice 1 failure")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	check(splitFailSummary ~= nil and splitFailSummary.done == 1 and splitFailSummary.total == 1
		and splitFailSummary.failed == 1 and splitFailSummary.updated == 0,
		"30h: Slice 1 failure + Slice 2 arrival must report done=1/1, failed=1, updated=0 (got done="
			.. tostring(splitFailSummary and splitFailSummary.done) .. " failed=" .. tostring(splitFailSummary and splitFailSummary.failed) .. ")")
	check(db.ahPrices[econKey][99500].price == 41000 and db.ahPrices[econKey][99500].qty == 3,
		"30h: Split Slice 1 failure must preserve prior quote on 99500 instead of writing partial Slice 2 price")

	-- Slice 1 incomplete (full=false without RequestMore) must mark acc.incomplete=true and preserve prior quote
	local savedReqMore = _G.C_AuctionHouse.RequestMoreBrowseResults
	_G.C_AuctionHouse.RequestMoreBrowseResults = nil
	searchKeysCalls = {}
	local splitIncSummary = nil
	mockBrowseRows = {
		{ itemKey = { itemID = 99500, itemLevel = 50, itemSuffix = 1, battlePetSpeciesID = 0 }, minPrice = 29000, totalQuantity = 1 },
	}
	mockBrowseFull = false
	ns.MarketScan.StartScopedQuickRefresh({ 99500 }, {
		scopeKey = "split55_inc",
		onComplete = function(s) splitIncSummary = s end,
	})
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- Slice 1 incomplete (full=false)
	mockBrowseRows = {
		{ itemKey = { itemID = 99500, itemLevel = 50, itemSuffix = 52, battlePetSpeciesID = 0 }, minPrice = 27000, totalQuantity = 2 },
	}
	mockBrowseFull = true
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- Slice 2 complete
	_G.C_AuctionHouse.RequestMoreBrowseResults = savedReqMore
	check(splitIncSummary ~= nil and splitIncSummary.done == 1 and splitIncSummary.total == 1
		and splitIncSummary.failed == 1 and db.ahPrices[econKey][99500].price == 41000,
		"30h: Incomplete Slice 1 must propagate acc.incomplete=true to Slice 2 and preserve prior quote")

	-- 30i. Cycle 2 Finding #3: Duplicate DROPPED events during RequestMoreBrowseResults pagination never double-dispatch
	local reqMoreCallsDedup = 0
	_G.C_AuctionHouse.RequestMoreBrowseResults = function() reqMoreCallsDedup = reqMoreCallsDedup + 1 end
	searchKeysCalls = {}
	pendingAfter = {}
	mockReady = true
	mockBrowseRows = {
		{ itemKey = { itemID = 7910, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 3100, totalQuantity = 5 },
	}
	mockBrowseFull = false
	ns.MarketScan.StartScopedQuickRefresh({ 7910, 3864 }, { scopeKey = "dedup_more" })
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- dispatches initial RequestMoreBrowseResults (#1)
	check(reqMoreCallsDedup == 1, "30i: initial incomplete page dispatches 1 RequestMoreBrowseResults call")
	-- Fire TWO AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED events back-to-back BEFORE timers drain!
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
	fakeMono = fakeMono + 1.0
	local drainN = #pendingAfter
	for _ = 1, drainN do
		local entry = table.remove(pendingAfter, 1)
		entry.fn()
	end
	check(reqMoreCallsDedup == 2,
		"30i: 1 initial RequestMore + 2 DROPPED events before timer drain must dispatch exactly 2 calls total (got "
			.. tostring(reqMoreCallsDedup) .. ")")
	ns.MarketScan.CancelQuickRefresh("dedup_more")

	-- Restore mocks cleanly
	ns.SellerStats = savedSellerStats
	_G.AuctionHouseFrame = savedAHFrame
	_G.AuctionFrame = savedAF
	_G.C_AuctionHouse = savedCAH
	_G.GetTime = savedGetTime
	if ns.app then ns.app.refresh = savedAppRefresh end
	if C_Timer then
		C_Timer.After = savedTimerAfter
		C_Timer.NewTimer = savedTimerNew
	end
	if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
	db.ahVariants = savedVariants
	db.ahPrices[econKey] = {}
	db.ahLots[econKey] = {}
	db.ahDaily[econKey] = {}
	db.ahHistory[econKey] = {}
	db.ahSnapshots[econKey] = {}
end)()

-- 31. Cycle 2 regressions: single-item Quick Refresh qrWrote counting & secret-safe IsAHOpen routing
;(function()
	local econKey = "Normal-Horde"
	local savedAHFrame = _G.AuctionHouseFrame
	local savedCAH = _G.C_AuctionHouse
	local savedTimerAfter = C_Timer and C_Timer.After
	local savedTimerNew = C_Timer and C_Timer.NewTimer
	local savedIsSecVal = _G.issecretvalue
	local savedIsSecTbl = _G.issecrettable
	local savedVariants = db.ahVariants

	-- (a) StartSniperQueue & CheckItemLive handle secret AuctionHouseFrame cleanly via MarketScan.IsAHOpen()
	local secretAH = setmetatable({}, { __index = function() error("secret AH indexed") end })
	_G.issecrettable = function(v) return v == secretAH end
	_G.issecretvalue = function(v) return v == secretAH end
	_G.AuctionHouseFrame = secretAH
	local okSq, rSq1, rSq2 = pcall(ns.MarketScan.StartSniperQueue, { 13468 }, function() end)
	check(okSq and rSq1 == false and rSq2 == "ah_closed",
		"31a: StartSniperQueue handles secret AuctionHouseFrame safely via MarketScan.IsAHOpen()")
	local okCl, rCl1, rCl2 = pcall(ns.MarketScan.CheckItemLive, 13468, function() end)
	check(okCl and rCl1 == false and rCl2 == "ah_closed",
		"31a: CheckItemLive handles secret AuctionHouseFrame safely via MarketScan.IsAHOpen()")
	_G.issecretvalue = savedIsSecVal
	_G.issecrettable = savedIsSecTbl

	-- (b) Non-batch Quick Refresh fallback counts unwritten/incomplete items as updated=0, failed=1 (not updated=1)
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	if C_Timer then
		C_Timer.After = function(_, fn) fn() end
		C_Timer.NewTimer = function() return { Cancel = function() end } end
	end
	local sentKey = nil
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		GetItemKeyInfo = function() return { isCommodity = false } end,
		SendSearchQuery = function(k) sentKey = k end,
		GetNumItemSearchResults = function() return 0 end,
		GetItemSearchResultInfo = function() return nil end,
		HasFullItemSearchResults = function() return false end,
	}
	local compSummary = nil
	local okStart = ns.MarketScan.StartScopedQuickRefresh({ 96101 }, {
		scopeKey = "qr_unwritten_test",
		onComplete = function(summary) compSummary = summary end,
	})
	check(okStart == true and sentKey ~= nil and sentKey.itemID == 96101,
		"31b: non-batch Quick Refresh dispatches SendSearchQuery when SearchForItemKeys is absent")
	if ns.MarketScan.HandleEvent then
		ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", sentKey)
	end
	check(compSummary ~= nil and compSummary.updated == 0 and compSummary.failed == 1,
		"31b: incomplete empty single-item Quick Refresh sets updated=0, failed=1 (got updated="
			.. tostring(compSummary and compSummary.updated) .. ", failed=" .. tostring(compSummary and compSummary.failed) .. ")")

	_G.AuctionHouseFrame = savedAHFrame
	_G.C_AuctionHouse = savedCAH
	if C_Timer then
		C_Timer.After = savedTimerAfter
		C_Timer.NewTimer = savedTimerNew
	end
	db.ahVariants = savedVariants
	db.ahPrices[econKey] = {}
	db.ahLots[econKey] = {}
end)()

-- 32. Pure-Lua snapshot META/SYSTEM parser rejects code execution & oversized payloads
do
	local savedSys = ns.snapshotSystem
	local savedRaw = ns.snapshotRaw
	local prevEvil = _G.__mmSnapEvilFlag
	_G.__mmSnapEvilFlag = nil
	ns.snapshotRaw = {}

	ns.IngestSnapshotData("SYSTEM", "Normal-Horde", "return { v = 2, exportedAt = 12345, tables = { { n = 'META', r = 10, c = 1, f = 'meta.lua' }, { n = 'LATEST', r = 20, c = 2, f = 'latest.lua' } } }")
	check(type(ns.snapshotSystem) == "table" and ns.snapshotSystem.v == 2 and ns.snapshotSystem.exportedAt == 12345
		and type(ns.snapshotSystem.tables) == "table" and #ns.snapshotSystem.tables == 2 and ns.snapshotSystem.tables[1].n == "META",
		"32a: Pure-Lua SYSTEM parser accepts valid snapshot data table")

	local prevSys = ns.snapshotSystem
	local badPayloads = {
		"while true do end",
		"return { payload = ('a'):rep(1e9) }",
		"return { schema = 1 }; _G.__mmSnapEvilFlag = true",
		"return { data = '" .. string.rep("x", 262200) .. "' }",
	}
	for idx, payload in ipairs(badPayloads) do
		local ok = pcall(ns.IngestSnapshotData, "SYSTEM", "Normal-Horde", payload)
		check(ok == true and _G.__mmSnapEvilFlag == nil and ns.snapshotSystem == prevSys,
			"32b: Malicious/oversized SYSTEM payload #" .. tostring(idx) .. " safely rejected without execution or overwrite")
	end

	local okMeta = pcall(ns.IngestSnapshotData, "META", "Normal-Horde", "return { updatedAt = 12345 }; __mmSnapEvilFlag = 1")
	check(okMeta == true and _G.__mmSnapEvilFlag == nil and (not ns.snapshotRaw["Normal-Horde"] or not ns.snapshotRaw["Normal-Horde"].meta),
		"32c: Trailing statements in META payload rejected without mutation")

	_G.__mmSnapEvilFlag = prevEvil
	ns.snapshotSystem = savedSys
	ns.snapshotRaw = savedRaw
end

-- 33. Wave 1 regressions: negative tzOffsetMin, base32 negative-sign guard, parseHeat24Entry validation,
--     out-of-order META/MACRO preservation, econKey casing normalization/dedup, heat7x24OverlayCache,
--     reverse LATEST chunk scan & GetAllAuctionHousesForItem epoch caching
;(function()
	local savedRaw = ns.snapshotRaw
	local savedParsed = ns.snapshotParsed
	local savedHeatmap = ns.snapshotHeatmapCache
	local savedAhSnaps = db.ahSnapshots
	local savedAhPrices = db.ahPrices
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	db.ahSnapshots = {}
	db.ahPrices = {}
	ns.InvalidatePriceCache()

	-- 33a. Negative tzOffsetMin (US Eastern -300, US Pacific -480) must NOT drop META packet
	local usUpdatedAt = 1795600000
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Normal-Horde",
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,heatmapCount=1,tz="america/new_york",tzOffsetMin=-300}]], usUpdatedAt))
	local rawUS = ns.snapshotRaw["Normal-Horde"]
	check(rawUS ~= nil and rawUS.meta ~= nil and rawUS.meta.updatedAt == usUpdatedAt
		and rawUS.meta.tzOffsetMin == -300 and rawUS.meta.tz == "america/new_york",
		"33a: Negative tzOffsetMin (-300) parses cleanly without dropping META packet")
	local dowUtc, hrUtc = ns.Pricing.ResolveDowHour(1795600800, { tzOffsetMin = 0 })
	local dowEst, hrEst = ns.Pricing.ResolveDowHour(1795600800, rawUS.meta)
	check(hrEst == ((hrUtc - 5) % 24),
		string.format("33a: ResolveDowHour applies negative tzOffsetMin (-300): utc=%d est=%d", hrUtc, hrEst))

	-- 33b. Base32 negative-sign guard (Windows Lua 5.1 tonumber("-1", 32) wrap) & parseHeat24Entry guards
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "Normal-Horde",
		"96101:-1,-2,-3,-1,-4,-5;96102:" .. table.concat({ encB32(4500), encB32(4600), encB32(4400), encB32(10), encB32(2), "0" }, ","))
	local negP, negRec = ns.QueryLocalSnapshot(96101, "Normal-Horde", "minBuyout")
	check(negP == nil and negRec ~= nil and negRec.minBuyout == nil and negRec.marketValue == nil
		and negRec.historical == nil and negRec.qty == 0 and negRec.numAuctions == 0 and negRec.updatedAt == usUpdatedAt,
		"33b: Negative base32 tokens in LATEST decode to 0/nil instead of wrapping to 2^32 - n")
	local okP = ns.QueryLocalSnapshot(96102, "Normal-Horde", "minBuyout")
	check(okP == 4500, "33b: Valid base32 LATEST item still decodes normally alongside guarded negative item")

	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT24", "Normal-Horde", table.concat({
		-- Zero/negative prices for bestBuy/bestSell + negative hourly token
		"96101:-1,-2,-3,-4,-5,10,0,20,-1|-1," .. encB32(5000) .. ",,,,,,,,,,,,,,,,,,,,,,",
		-- Non-integer slots for bestBuy/bestSell
		"96102:" .. table.concat({ encB32(4500), encB32(4600), encB32(10), encB32(5), encB32(20), "12.5", encB32(4000), "24.25", encB32(5000) }, ",")
			.. "|" .. encB32(4500) .. ",,,,,,,,,,,,,,,,,,,,,,,",
	}, ";"))
	local sNeg = ns.Pricing.GetItemHeatStrip24h(96101, "Normal-Horde")
	check(sNeg ~= nil and sNeg.medianPrice == 0 and sNeg.avgPrice == 0 and sNeg.bestBuy == nil and sNeg.bestSell == nil
		and sNeg.hourly[0] == nil and sNeg.hourly[1] == 5000,
		"33b: parseHeat24Entry guards negative base32 tokens and rejects bestBuy/bestSell with price <= 0")
	local sFrac = ns.Pricing.GetItemHeatStrip24h(96102, "Normal-Horde")
	check(sFrac ~= nil and sFrac.bestBuy == nil and sFrac.bestSell == nil and sFrac.hourly[0] == 4500,
		"33b: parseHeat24Entry rejects non-integer bestBuy/bestSell slots (12.5 / 24.25)")

	-- 33c. Out-of-order META after MACRO preserves macroChunks
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("MACRO", "Normal-Horde", "all|1795600000,100,10,5")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Normal-Horde",
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1}]], usUpdatedAt))
	local mChunks, mKey = ns.Pricing.GetMacroChunks("Normal-Horde")
	check(type(mChunks) == "table" and #mChunks == 1 and mChunks[1] == "all|1795600000,100,10,5" and mKey == "Normal-Horde",
		"33c: Out-of-order META arriving after MACRO preserves macroChunks")

	-- 33d. econKey casing normalization in IngestSnapshotData & dedup in GetAllAuctionHousesForItem
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	ns.InvalidatePriceCache()
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "normal-horde",
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1}]], usUpdatedAt))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "NORMAL-HORDE",
		"96201:" .. table.concat({ encB32(12000), encB32(12500), encB32(12000), encB32(15), encB32(4), "0" }, ","))
	local rawKeysCount = 0
	for _ in pairs(ns.snapshotRaw) do rawKeysCount = rawKeysCount + 1 end
	check(rawKeysCount == 1 and ns.snapshotRaw["Normal-Horde"] ~= nil,
		"33d: IngestSnapshotData canonicalizes 'normal-horde' and 'NORMAL-HORDE' into single 'Normal-Horde' bucket")
	-- Even if duplicate case-variant keys exist directly in ns.snapshotRaw, GetAllAuctionHousesForItem deduplicates
	ns.snapshotRaw["normal-horde"] = {
		meta = { v = 1, updatedAt = usUpdatedAt - 600, source = "blizzard", windowDays = 30, itemCount = 1 },
		latestChunks = { "96201:" .. table.concat({ encB32(99999), encB32(99999), encB32(99999), encB32(1), encB32(1), "0" }, ",") },
	}
	ns.InvalidatePriceCache()
	local ahDedup = ns.Pricing.GetAllAuctionHousesForItem(96201, "Normal-Horde")
	check(ahDedup ~= nil and ahDedup.totalHouses == 1 and #ahDedup.rows == 1
		and ahDedup.rows[1].minBuyout == 12000,
		"33d: GetAllAuctionHousesForItem deduplicates case-variant buckets and prefers newer canonical data")
	ns.snapshotRaw["normal-horde"] = nil

	-- 33e. Reverse LATEST chunk scan in queryRawSnapshotLatestItem + GetAllAuctionHousesForItem epoch cache
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "PvP-Horde",
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1}]], usUpdatedAt))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "PvP-Horde",
		"96201:" .. table.concat({ encB32(11111), encB32(11111), encB32(11111), encB32(5), encB32(1), "0" }, ","))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "PvP-Horde",
		"96201:" .. table.concat({ encB32(22222), encB32(22222), encB32(22222), encB32(8), encB32(2), "0" }, ",")
		.. ";96201:" .. table.concat({ encB32(33333), encB32(33333), encB32(33333), encB32(9), encB32(3), "0" }, ","))
	ns.snapshotParsed = {}
	ns.InvalidatePriceCache()
	local ahCached1 = ns.Pricing.GetAllAuctionHousesForItem(96201, "Normal-Horde")
	local ahCached2 = ns.Pricing.GetAllAuctionHousesForItem(96201, "Normal-Horde")
	local pvpRow
	for _, r in ipairs(ahCached1 and ahCached1.rows or {}) do
		if r.economy == "PvP-Horde" then pvpRow = r; break end
	end
	check(pvpRow ~= nil and pvpRow.minBuyout == 33333 and pvpRow.qty == 9 and ns.snapshotParsed["PvP-Horde"] == nil,
		"33e: Reverse latestChunks scan returns latest chunk's last occurrence (33333) without unpacking PvP-Horde")
	check(ahCached2 == ahCached1,
		"33e: GetAllAuctionHousesForItem caches result within same (priceCacheEpoch, itemID, homeEcon)")
	local ahOtherHome = ns.Pricing.GetAllAuctionHousesForItem(96201, "PvP-Horde")
	check(ahOtherHome ~= nil and ahOtherHome ~= ahCached1 and ahOtherHome.homeEcon == "PvP-Horde",
		"33e: GetAllAuctionHousesForItem cache distinguishes homeEcon")
	ns.InvalidatePriceCache()
	local ahCached3 = ns.Pricing.GetAllAuctionHousesForItem(96201, "Normal-Horde")
	check(ahCached3 ~= nil and ahCached3 ~= ahCached1,
		"33e: InvalidatePriceCache invalidates GetAllAuctionHousesForItem cache")

	-- 33f. heat7x24OverlayCache caches GetItemHeatmap live-overlay merge and invalidates on scan/ingest
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", "Normal-Horde",
		"96201:0=" .. table.concat({ encB32(10000), encB32(9500), encB32(20), encB32(4) }, ","))
	local ovT1 = usUpdatedAt + 3600
	local ovT2 = usUpdatedAt + 7200
	local ovT3 = usUpdatedAt + 10800
	db.ahSnapshots["Normal-Horde"] = { [96201] = { ovT1, 14000, 12 } }
	db.ahPrices["Normal-Horde"] = {}
	local raw7x24 = ns.snapshotRaw["Normal-Horde"]
	local hm1 = ns.Pricing.GetItemHeatmap(96201, "Normal-Horde")
	local hm2 = ns.Pricing.GetItemHeatmap(96201, "Normal-Horde")
	check(hm1 ~= nil and hm1.hasLiveOverlay == true and hm2 == hm1
		and raw7x24.heat7x24OverlayCache ~= nil and raw7x24.heat7x24OverlayCache[96201] ~= nil,
		"33f: GetItemHeatmap caches live-overlay merge in raw.heat7x24OverlayCache")
	local sArr = db.ahSnapshots["Normal-Horde"][96201]
	sArr[#sArr + 1] = ovT2; sArr[#sArr + 1] = 16000; sArr[#sArr + 1] = 6
	local hm3 = ns.Pricing.GetItemHeatmap(96201, "Normal-Horde")
	check(hm3 ~= nil and hm3 ~= hm1 and hm3.updatedAt == ovT2,
		"33f: Appending ahSnapshots triplet invalidates heat7x24OverlayCache immediately")
	db.ahPrices["Normal-Horde"][96201] = { price = 18000, qty = 5, at = ovT3 }
	local hm4 = ns.Pricing.GetItemHeatmap(96201, "Normal-Horde")
	check(hm4 ~= nil and hm4 ~= hm3 and hm4.updatedAt == ovT3,
		"33f: Newer ahPrices entry invalidates heat7x24OverlayCache immediately")
	ns.InvalidateItemPrices(96201)
	check(raw7x24.heat7x24OverlayCache[96201] == nil,
		"33f: InvalidateItemPrices clears raw.heat7x24OverlayCache[itemID]")
	local hm5 = ns.Pricing.GetItemHeatmap(96201, "Normal-Horde")
	check(hm5 ~= nil and raw7x24.heat7x24OverlayCache[96201] ~= nil,
		"33f: Re-querying GetItemHeatmap repopulates heat7x24OverlayCache")
	ns.InvalidatePriceCache()
	check(raw7x24.heat7x24OverlayCache == nil,
		"33f: InvalidatePriceCache clears raw.heat7x24OverlayCache")

	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	ns.snapshotHeatmapCache = savedHeatmap
	db.ahSnapshots = savedAhSnaps
	db.ahPrices = savedAhPrices
	ns.InvalidatePriceCache()
end)()

---------------------------------------------------------------------------------------------------
-- 34. R2 Deep Pricing regressions: overlay cache eviction at 256 cap, single ReadSnapshots decode,
--     EvaluateMarketDemand/GetMultiSourceDemand shared singletons & multiDemandCache reset,
--     queryRawSnapshotLatestItem exact boundary, 256-byte decodeBase32 & single-gmatch LATEST
---------------------------------------------------------------------------------------------------
;(function()
	local savedRaw = ns.snapshotRaw
	local savedParsed = ns.snapshotParsed
	local savedHeatmap = ns.snapshotHeatmapCache
	local savedAhSnaps = db.ahSnapshots
	local savedAhPrices = db.ahPrices
	local savedMS = ns.MarketScan

	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	db.ahSnapshots = {}
	db.ahPrices = {}
	ns.InvalidatePriceCache()

	local baseTs = 1796200000
	local econ = "Normal-Horde"
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econ,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=260,heatmapCount=260}]], baseTs))

	-- 34a. storeHeatmapHit evicts raw.heat7x24OverlayCache & raw.heat24OverlayCache at 256 cap
	local h7Parts, h24Parts = {}, {}
	local ovTs = baseTs + 3600
	db.ahSnapshots[econ] = {}
	db.ahPrices[econ] = {}
	for i = 1, 260 do
		local id = 97000 + i
		h7Parts[i] = tostring(id) .. ":0=" .. table.concat({ encB32(10000 + i), encB32(9500 + i), encB32(10), encB32(3) }, ",")
		h24Parts[i] = tostring(id) .. ":" .. table.concat({ encB32(10000 + i), encB32(10000 + i), encB32(10), encB32(5), encB32(3), "0", encB32(9500), "12", encB32(11000) }, ",") .. "|0=" .. encB32(10000 + i)
		db.ahSnapshots[econ][id] = { ovTs, 12000 + i, 5 }
	end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", econ, table.concat(h7Parts, ";"))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT24", econ, table.concat(h24Parts, ";"))

	-- Seed both overlay caches for item #1 (97001), then cycle 259 more items past the 256 cap
	local firstId = 97001
	local firstStrip = ns.Pricing.GetItemHeatStrip24h(firstId, econ)
	local firstHm = ns.Pricing.GetItemHeatmap(firstId, econ)
	local rawEv = ns.snapshotRaw[econ]
	check(firstStrip ~= nil and firstHm ~= nil
		and rawEv.heat24OverlayCache and rawEv.heat24OverlayCache[firstId] ~= nil
		and rawEv.heat7x24OverlayCache and rawEv.heat7x24OverlayCache[firstId] ~= nil,
		"34a: Both heat24OverlayCache and heat7x24OverlayCache populate for first item")

	for i = 2, 260 do
		ns.Pricing.GetItemHeatmap(97000 + i, econ)
	end
	local hmCacheCount = 0
	for _ in pairs(ns.snapshotHeatmapCache[econ]) do hmCacheCount = hmCacheCount + 1 end
	local ov7Count = 0
	for _ in pairs(rawEv.heat7x24OverlayCache) do ov7Count = ov7Count + 1 end
	check(hmCacheCount == 256 and rawEv.heat7x24OverlayCache[firstId] == nil and rawEv.heat24OverlayCache[firstId] == nil
		and ov7Count <= 256,
		"34a: Evicting old heatmap hits at 256 cap also evicts raw.heat7x24OverlayCache & raw.heat24OverlayCache")

	-- 34b. packedSnap ("v1:...") decodes via MarketScan.ReadSnapshots ONCE on cache miss and ZERO times on cache hit
	local readCalls = 0
	local fakePacked = "v1:packed_snap_97260"
	ns.MarketScan = {
		ReadSnapshots = function(v)
			if v == fakePacked then
				readCalls = readCalls + 1
				return { ovTs + 600, 15500, 9 }
			end
			return savedMS and savedMS.ReadSnapshots and savedMS.ReadSnapshots(v) or nil
		end,
		ReadHistory = savedMS and savedMS.ReadHistory or nil,
		GetLocalVelocity = savedMS and savedMS.GetLocalVelocity or nil,
	}
	db.ahSnapshots[econ][97260] = fakePacked
	rawEv.heat24OverlayCache = nil
	rawEv.heat7x24OverlayCache = nil

	readCalls = 0
	local ps24a = ns.Pricing.GetItemHeatStrip24h(97260, econ)
	check(ps24a ~= nil and ps24a.hasLiveOverlay == true and readCalls == 1,
		"34b: GetItemHeatStrip24h calls MarketScan.ReadSnapshots ONCE on packedSnap miss (got " .. tostring(readCalls) .. ")")
	local ps24b = ns.Pricing.GetItemHeatStrip24h(97260, econ)
	check(ps24b == ps24a and readCalls == 1,
		"34b: GetItemHeatStrip24h calls MarketScan.ReadSnapshots ZERO times on packedSnap hit")

	readCalls = 0
	local ps7a = ns.Pricing.GetItemHeatmap(97260, econ)
	check(ps7a ~= nil and ps7a.hasLiveOverlay == true and readCalls == 1,
		"34b: GetItemHeatmap calls MarketScan.ReadSnapshots ONCE on packedSnap miss (got " .. tostring(readCalls) .. ")")
	local ps7b = ns.Pricing.GetItemHeatmap(97260, econ)
	check(ps7b == ps7a and readCalls == 1,
		"34b: GetItemHeatmap calls MarketScan.ReadSnapshots ZERO times on packedSnap hit")
	ns.MarketScan = savedMS

	-- 34c. EvaluateMarketDemand & GetMultiSourceDemand shared singletons + multiDemandCache reset
	local bopA = ns.EvaluateMarketDemand(nil, nil, false)
	local bopB = ns.EvaluateMarketDemand(5, 10, false)
	check(bopA == bopB and bopA.tierKey == "bop",
		"34c: EvaluateMarketDemand returns shared singleton for bop")
	local unlA = ns.EvaluateMarketDemand(0, nil, true)
	local unlB = ns.EvaluateMarketDemand(0, 0, true)
	check(unlA == unlB and unlA.tierKey == "unlisted" and unlA.listedSort == 0,
		"34c: EvaluateMarketDemand returns shared singleton for unlisted-zero")
	local unkA = ns.EvaluateMarketDemand(nil, nil, true)
	local unkB = ns.EvaluateMarketDemand(nil, 0, true)
	local unkListed = ns.EvaluateMarketDemand(7, nil, true)
	check(unkA == unkB and unkA.tierKey == "unknown" and unkA.isListed == nil
		and unkListed ~= unkA and unkListed.isListed == true and unkListed.listedSort == 7,
		"34c: EvaluateMarketDemand returns shared singleton for unknown-none while preserving known listed count")

	local mdEmpty1 = ns.GetMultiSourceDemand(987651, econ)
	local mdEmpty2 = ns.GetMultiSourceDemand(987652, econ)
	check(mdEmpty1 ~= nil and mdEmpty1 == mdEmpty2 and mdEmpty1.confidence == "None" and mdEmpty1.liquidityScore == 0,
		"34c: GetMultiSourceDemand returns shared EMPTY_MULTI_DEMAND singleton when no signal exists")

	-- 34d. Exact item boundaries in queryRawSnapshotLatestItem, 256-byte decodeBase32 & single-gmatch LATEST
	local econB = "PvP-Horde"
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econB,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=4}]], baseTs))
	-- Large base32 value > 2^30 (e.g. 2500000000 copper = 250,000g)
	local bigCopper = 2500000000
	local function encBigB32(n)
		local chars = "0123456789abcdefghijklmnopqrstuv"
		local out = {}
		while n > 0 do
			local r = n % 32
			out[#out + 1] = chars:sub(r + 1, r + 1)
			n = math.floor(n / 32)
		end
		local rev = {}
		for i = #out, 1, -1 do rev[#rev + 1] = out[i] end
		return table.concat(rev)
	end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econB,
		"10025:" .. table.concat({ encB32(8800), encB32(8800), encB32(8800), encB32(4), encB32(1), "0" }, ",")
		.. ";bad25:" .. table.concat({ encB32(7700), encB32(7700), encB32(7700), encB32(3), encB32(1), "0" }, ",")
		.. ";20025:" .. table.concat({ encBigB32(bigCopper), encB32(9900), encB32(9900), encB32(2), encB32(1), "0" }, ","))
	ns.snapshotParsed = {}
	ns.InvalidatePriceCache()

	local ahFalse = ns.Pricing.GetAllAuctionHousesForItem(25, econ)
	local pvpFalse = nil
	for _, r in ipairs(ahFalse and ahFalse.rows or {}) do
		if r.economy == econB then pvpFalse = r; break end
	end
	check(pvpFalse ~= nil and pvpFalse.listed == false and pvpFalse.minBuyout == nil and pvpFalse.qty == 0
		and ns.snapshotParsed[econB] == nil,
		"34d: queryRawSnapshotLatestItem does not false-match trailing digits (25 vs 10025/20025/bad25)")

	-- Now add exact start-of-chunk + trailing duplicate in a second chunk
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econB,
		"25:" .. table.concat({ encB32(1200), encB32(1200), encB32(1200), encB32(3), encB32(1), "0" }, ",")
		.. ";25:" .. table.concat({ encB32(3400), encB32(3400), encB32(3400), encB32(6), encB32(2), "0" }, ","))
	ns.snapshotParsed = {}
	ns.InvalidatePriceCache()
	local ahHit = ns.Pricing.GetAllAuctionHousesForItem(25, econ)
	local pvpHit = nil
	for _, r in ipairs(ahHit and ahHit.rows or {}) do
		if r.economy == econB then pvpHit = r; break end
	end
	check(pvpHit ~= nil and pvpHit.minBuyout == 3400 and pvpHit.qty == 6,
		"34d: queryRawSnapshotLatestItem matches exact boundary and returns last occurrence (3400)")

	-- Single-gmatch parseSnapshotLatestChunk decodes >2^30 base32 and ignores malformed bad25 prefix
	local pBig, recBig = ns.QueryLocalSnapshot(20025, econB)
	local p25, rec25 = ns.QueryLocalSnapshot(25, econB)
	check(pBig == bigCopper and recBig and recBig.qty == 2 and p25 == 3400 and rec25 and rec25.qty == 6,
		"34d: parseSnapshotLatestChunk single-gmatch & 256-byte decodeBase32 decode >2^30 copper and exact IDs")

	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	ns.snapshotHeatmapCache = savedHeatmap
	db.ahSnapshots = savedAhSnaps
	db.ahPrices = savedAhPrices
	ns.InvalidatePriceCache()
end)()

-- 35. Cycle 3 Regressions: #11 BuildReputationOverview cross-refresh memo,
--     #12 multiDemandCache & macroItemSegCache LRU caps + ClearEquipmentPricingCaches,
--     #20 canonical ns.ResolveEconKey helper.
do
	local econ = "Normal-Horde"

	-- 35a. #20 ns.ResolveEconKey canonical resolution (string, auto, table forms, nil, secret)
	check(type(ns.ResolveEconKey) == "function" and ns.Pricing.ResolveEconKey == ns.ResolveEconKey,
		"35a (#20): ns.ResolveEconKey and ns.Pricing.ResolveEconKey are exported")
	check(ns.ResolveEconKey("PvP-Alliance") == "PvP-Alliance",
		"35a (#20): ResolveEconKey returns explicit economy string verbatim")
	check(ns.ResolveEconKey({ effectiveKey = "HC-Horde" }) == "HC-Horde",
		"35a (#20): ResolveEconKey reads .effectiveKey from table")
	check(ns.ResolveEconKey({ econKey = "PvP-Horde" }) == "PvP-Horde",
		"35a (#20): ResolveEconKey reads .econKey from context table")
	check(ns.ResolveEconKey({ econInfo = { effectiveKey = "Normal-Alliance" } }) == "Normal-Alliance",
		"35a (#20): ResolveEconKey reads .econInfo.effectiveKey from context table")
	check(ns.ResolveEconKey({ selectedKey = "Normal-Horde" }) == "Normal-Horde",
		"35a (#20): ResolveEconKey reads .selectedKey when not 'auto'")
	local resolvedAuto = ns.ResolveEconKey("auto")
	local resolvedNil = ns.ResolveEconKey(nil)
	check(type(resolvedAuto) == "string" and resolvedAuto ~= "" and resolvedAuto ~= "auto" and resolvedAuto == resolvedNil,
		"35a (#20): ResolveEconKey('auto') and ResolveEconKey(nil) resolve to active economy (" .. tostring(resolvedAuto) .. ")")

	-- 35b. #12 multiDemandCache (8192) & macroItemSegCache (4096) LRU caps + ClearEquipmentPricingCaches
	ns.ClearEquipmentPricingCaches()
	for id = 950001, 958400 do
		ns.GetMultiSourceDemand(id, econ)
	end
	local st1 = ns.Pricing.GetPricingCacheStats()
	check(st1.multiDemandCap == 8192 and st1.multiDemandCount <= 8192 and st1.multiDemandCount == st1.multiDemandCap,
		"35b (#12): multiDemandCache is LRU-capped at 8192 after 8,400 distinct items (got " .. tostring(st1.multiDemandCount) .. ")")

	for id = 960001, 964300 do
		ns.Pricing.GetItemSegmentKey(id, 4, 1)
	end
	local st2 = ns.Pricing.GetPricingCacheStats()
	check(st2.macroItemSegCount <= 4096 and st2.macroItemSegCount == st2.macroItemSegCap,
		"35b (#12): macroItemSegCache is LRU-capped at 4096 after 4,300 distinct items (got " .. tostring(st2.macroItemSegCount) .. ")")

	local eqCleared = ns.ClearEquipmentPricingCaches()
	local st3 = ns.Pricing.GetPricingCacheStats()
	check(eqCleared.clearedMultiDemand == 8192 and eqCleared.clearedMacroSeg == 4096
		and st3.multiDemandCount == 0 and st3.macroItemSegCount == 0,
		"35b (#12): ClearEquipmentPricingCaches empties both multiDemandCache and macroItemSegCache")

	-- 35c. #11 BuildReputationOverview cross-refresh memo persists across EndEval(), clones unlocks, invalidates on epoch changes
	ns.InvalidatePriceCache()
	local repOpts = {
		repState = { standing = 5, standingName = "Friendly", totalFromNeutral = 4000, playerFaction = "Horde", factionName = "Durotar Supply & Logistics" },
		profMap = { alchemy = 300 },
		profFilter = "all",
		unlockFilter = "all",
		rankFilter = 0,
	}
	local sBefore = ns.Pricing.GetPricingCacheStats()
	local ov1 = ns.BuildReputationOverview(repOpts)
	local sAfterCold = ns.Pricing.GetPricingCacheStats()
	local t0 = os.clock()
	local ov2 = ns.BuildReputationOverview(repOpts)
	local hitMs = (os.clock() - t0) * 1000
	local sAfterHit = ns.Pricing.GetPricingCacheStats()
	check(sAfterCold.repOverviewMemoMisses == sBefore.repOverviewMemoMisses + 1
		and sAfterHit.repOverviewMemoHits == sAfterCold.repOverviewMemoHits + 1
		and sAfterHit.repOverviewMemoMisses == sAfterCold.repOverviewMemoMisses,
		"35c (#11): BuildReputationOverview caches across EndEval() (1 miss then 1 warm hit)")
	check(ov1 ~= nil and ov2 ~= nil and #(ov1.unlocks or {}) == #(ov2.unlocks or {}) and hitMs < 20,
		string.format("35c (#11): BuildReputationOverview warm hit returns matching unlocks in %.3fms", hitMs))

	-- Mutating ov2.unlocks in-place must not corrupt cached unlocks
	local origLen = #(ov2.unlocks or {})
	if origLen > 0 then
		ov2.unlocks[origLen] = nil
		local ov3 = ns.BuildReputationOverview(repOpts)
		check(#(ov3.unlocks or {}) == origLen,
			"35c (#11): BuildReputationOverview memo clones unlocks array against in-place caller mutation")
	end

	-- Changing repState invalidates / misses cleanly
	local repOptsHonored = {
		repState = { standing = 6, standingName = "Honored", totalFromNeutral = 10000, playerFaction = "Horde", factionName = "Durotar Supply & Logistics" },
		profMap = { alchemy = 300 },
		profFilter = "all",
		unlockFilter = "all",
		rankFilter = 0,
	}
	local sPreRep = ns.Pricing.GetPricingCacheStats()
	local ovHon = ns.BuildReputationOverview(repOptsHonored)
	local sPostRep = ns.Pricing.GetPricingCacheStats()
	check(sPostRep.repOverviewMemoMisses == sPreRep.repOverviewMemoMisses + 1 and ovHon.currentTotalRep == 10000,
		"35c (#11): BuildReputationOverview recomputes cleanly when repState changes")

	-- Explicit epoch invalidations force recompute
	ns.InvalidateReputationCache()
	local _ = ns.BuildReputationOverview(repOpts)
	local sPostRepInv = ns.Pricing.GetPricingCacheStats()
	check(sPostRepInv.repOverviewMemoMisses == sPostRep.repOverviewMemoMisses + 1,
		"35c (#11): InvalidateReputationCache invalidates BuildReputationOverview memo")

	ns.InvalidateCraftDecisionCache()
	local _ = ns.BuildReputationOverview(repOpts)
	local sPostCraftInv = ns.Pricing.GetPricingCacheStats()
	check(sPostCraftInv.repOverviewMemoMisses == sPostRepInv.repOverviewMemoMisses + 1,
		"35c (#11): InvalidateCraftDecisionCache invalidates BuildReputationOverview memo")

	ns.InvalidatePriceCache()
end

-- 36. Regression: HIST24/HIST7D snapshot fills preserve nil qty (never fake 0), keep real local scan intact,
--     anchor LATEST snapshot qty, keep Blizzard 7d demand consistent across noisy 0-sale scan pairs,
--     cap genuine 0-listed unlisted demand at 999, and align All Items Market Demand with market velocity.
do
	local savedRaw = ns.snapshotRaw
	local savedParsed = ns.snapshotParsed
	local savedHeatmap = ns.snapshotHeatmapCache
	local savedNow = nowTs
	local econKey = "Normal-Horde"
	local refTs = 1796512778
	local curTs = refTs + 42 * 60
	nowTs = curTs

	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	db.ahSnapshots = {}
	db.ahDaily = {}
	db.ahHistory = {}
	db.ahPrices = {}

	local curHour = math.floor(curTs / 3600)
	local startHour = curHour - 23
	local curDay = math.floor(curTs / 86400)
	local startDay = curDay - 6
	local itemID = 7067

	-- Est daily sold = 2591.905/day -> 2591905 milli-units/day, obsHours = 168, conf = 3, raw7d = 25374
	local h24Slots = {}
	for i = 0, 23 do
		h24Slots[i + 1] = encB32(3400 - i * 15)
	end
	local h7dSlots = {}
	for i = 0, 7 do
		h7dSlots[i + 1] = encB32(3200 + i * 25)
	end

	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econKey, string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0,hist24Count=1,hist7dCount=1,velocityCount=1,velocityObsHours=168}]],
		refTs
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econKey, string.format(
		"%d:%s,%s,%s,%s,%s,0",
		itemID, encB32(2999), encB32(3327), encB32(2999), encB32(1534), encB32(310)
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HIST24", econKey,
		tostring(itemID) .. ":" .. encB32(startHour) .. "," .. table.concat(h24Slots, ","))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HIST7D", econKey,
		tostring(itemID) .. ":" .. encB32(startDay - 1) .. "," .. table.concat(h7dSlots, ","))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", econKey, string.format(
		"%d:%s,%s,%s,%s",
		itemID, encB32(2591905), encB32(168), encB32(3), encB32(25374)
	))
	ns.InvalidatePriceCache()

	-- Seed early ahSnapshots at startHour (qty=1242), plus mid-window local db.ahPrices (qty=675, itemWide=true)
	local earlyStamp = startHour * 3600 + 600
	local midScanStamp = (startHour + 15) * 3600 + 900
	db.ahSnapshots[econKey] = {
		[itemID] = { earlyStamp, 3484, 1242 },
	}
	db.ahPrices[econKey] = {
		[itemID] = { price = 3798, qty = 675, at = midScanStamp, itemWide = true, absent = false },
	}

	-- 36.1 GetItemTrend24h snapshot-filled points have qty == nil (never 0) and source == "snapshot"
	local t24 = ns.MarketScan.GetItemTrend24h(itemID, econKey, curTs)
	check(t24 ~= nil and t24.source == "merged", "36.1: expected merged 24h trend")
	local foundSnap24 = 0
	for _, pt in ipairs(t24.points or {}) do
		if pt.source == "snapshot" then
			foundSnap24 = foundSnap24 + 1
			check(pt.qty == nil, "36.1: HIST24 snapshot point must keep qty == nil, got " .. tostring(pt.qty))
		end
	end
	check(foundSnap24 >= 20, "36.1: expected >=20 HIST24 snapshot points, got " .. tostring(foundSnap24))

	-- 36.2 GetItemTrend7d snapshot-filled points have qty == nil (never 0) and source == "snapshot"
	db.ahDaily[econKey] = {
		[itemID] = {
			{ d = startDay, lastP = 3450, obsP = 3450, lastQ = 1706, at = startDay * 86400 + 3600, scanUnits = 0, scanSeconds = 900, scanPairs = 2 },
		},
	}
	local t7 = ns.MarketScan.GetItemTrend7d(itemID, econKey, curTs)
	check(t7 ~= nil and t7.source == "merged", "36.2: expected merged 7d trend")
	local foundSnap7 = 0
	for _, pt in ipairs(t7.points or {}) do
		if pt.source == "snapshot" then
			foundSnap7 = foundSnap7 + 1
			check(pt.qty == nil, "36.2: HIST7D snapshot point must keep qty == nil, got " .. tostring(pt.qty))
		end
	end
	check(foundSnap7 >= 5, "36.2: expected >=5 HIST7D snapshot points, got " .. tostring(foundSnap7))

	-- 36.3 BuildItemQuickLook (24h): no 0s in listed, first=1242, last=1534, scan preserved (qty=675), accurate Demand
	local ql24 = ns.RecipeStats.BuildItemQuickLook(
		{ itemID = itemID, name = "Elemental Earth", listed = 1534, salesPerDay = 2591.905 },
		{ economy = econKey, window = "24h", now = curTs },
		curTs
	)
	check(ql24 ~= nil and ql24.listed ~= nil and ql24.demand ~= nil, "36.3: BuildItemQuickLook returned nil")
	for slot = 1, 24 do
		check(ql24.listed.values[slot] ~= 0, "36.3: listed slot " .. tostring(slot) .. " must not be fake 0")
		if ql24.demand.values[slot] ~= nil then
			check(ql24.demand.values[slot] < 10,
				"36.3: demand slot " .. tostring(slot) .. " must not spike, got " .. tostring(ql24.demand.values[slot]))
		end
	end
	check(ql24.listed.first == 1242 and ql24.listed.last == 1534 and ql24.listed.change == 292
		and ql24.listed.pct and ql24.listed.pct > 23,
		string.format("36.3: listed mismatch first=%s last=%s chg=%s pct=%s",
			tostring(ql24.listed.first), tostring(ql24.listed.last), tostring(ql24.listed.change), tostring(ql24.listed.pct)))
	check(ql24.scan ~= nil and ql24.scan.qty == 675 and ql24.scan.at == midScanStamp,
		"36.3: ql24.scan must preserve real local db.ahPrices scan (qty=675), got qty=" .. tostring(ql24.scan and ql24.scan.qty))
	check(math.abs((ql24.demand.first or 0) - (2591.905 / 1242)) < 0.01
		and math.abs((ql24.demand.last or 0) - (2591.905 / 1534)) < 0.01
		and ql24.demandInfo and math.abs(ql24.demand.last - ql24.demandInfo.salesRatio) < 0.01,
		string.format("36.3: demand mismatch first=%s last=%s ratio=%s",
			tostring(ql24.demand.first), tostring(ql24.demand.last), tostring(ql24.demandInfo and ql24.demandInfo.salesRatio)))

	-- 36.4 Pure-snapshot 24h (no local ahSnapshots/ahPrices): only 1 LATEST listed point, scan==nil
	db.ahSnapshots[econKey] = {}
	db.ahPrices[econKey] = {}
	local qlPure = ns.RecipeStats.BuildItemQuickLook(
		{ itemID = itemID, name = "Elemental Earth", listed = 1534, salesPerDay = 2591.905 },
		{ economy = econKey, window = "24h", now = curTs },
		curTs
	)
	check(qlPure.listed.count == 1 and qlPure.listed.last == 1534 and qlPure.listed.change == nil
		and qlPure.demand.count == 1 and math.abs((qlPure.demand.last or 0) - (2591.905 / 1534)) < 0.01
		and qlPure.demand.change == nil and qlPure.scan == nil,
		string.format("36.4: pure-snapshot 24h mismatch count=%s last=%s scan=%s",
			tostring(qlPure.listed.count), tostring(qlPure.listed.last), tostring(qlPure.scan)))

	-- 36.5 7d BuildItemQuickLook with noisy 0/d local scan pair uses Blizzard VELOCITY consistently for demand
	local iceID = 13467
	local vel7 = 4559.12
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econKey, string.format(
		"%d:%s,%s,%s,%s,%s,0",
		iceID, encB32(1430), encB32(1600), encB32(1430), encB32(3908), encB32(400)
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", econKey, string.format(
		"%d:%s,%s,%s,%s",
		iceID, encB32(4559120), encB32(168), encB32(3), encB32(45592)
	))
	ns.InvalidatePriceCache()
	db.ahDaily[econKey][iceID] = {
		{ d = startDay, lastP = 1325, obsP = 1325, lastQ = 3504, at = startDay * 86400 + 3600, scanUnits = 0, scanSeconds = 900, scanPairs = 2 },
		{ d = curDay - 1, lastP = 2400, obsP = 2400, lastQ = 2105, at = (curDay - 1) * 86400 + 3600, scanUnits = 0, scanSeconds = 900, scanPairs = 2 },
	}
	local ql7 = ns.RecipeStats.BuildItemQuickLook(
		{ itemID = iceID, name = "Icecap", listed = 3908, salesPerDay = vel7 },
		{ economy = econKey, window = "7d", now = curTs },
		curTs
	)
	check(ql7.sales.values[1] == 0, "36.5: ql7.sales must preserve recorded local scan velocity")
	check(ql7.demand.values[1] and math.abs(ql7.demand.values[1] - (vel7 / 3504)) < 0.01
		and ql7.demand.last and math.abs(ql7.demand.last - (vel7 / 3908)) < 0.01,
		string.format("36.5: 7d demand must use Blizzard velocity across noisy 0/d local scan slots (first=%s last=%s)",
			tostring(ql7.demand.values[1]), tostring(ql7.demand.last)))

	-- 36.6 Genuine live unlisted item (absent=true, qty=0, rate=2591.905) caps demand at 999
	local unlistedID = 98762
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", econKey, string.format(
		"%d:%s,%s,%s,%s",
		unlistedID, encB32(2591905), encB32(168), encB32(3), encB32(25374)
	))
	ns.InvalidatePriceCache()
	db.ahPrices[econKey][unlistedID] = { price = 5000, qty = 0, at = curTs - 60, itemWide = true, absent = true }
	local qlUnlisted = ns.RecipeStats.BuildItemQuickLook(
		{ itemID = unlistedID, name = "Unlisted Test", listed = 0, salesPerDay = 2591.905 },
		{ economy = econKey, window = "24h", now = curTs },
		curTs
	)
	check(qlUnlisted.demand.last == 999,
		"36.6: genuine live unlisted item must cap demand at 999, got " .. tostring(qlUnlisted.demand.last))

	-- 36.7 All Items personal vs Market Demand parity + observedZero + pExp fallback
	if ns.AllItems and type(ns.AllItems.EvaluateItem) == "function" then
		local testEntry = { itemID = itemID, name = "Elemental Earth", profSet = {}, usedInCount = 0 }
		local rowParity = ns.AllItems.EvaluateItem(testEntry, { economy = econKey }, {
			econ = econKey,
			personal = {
				[itemID] = { ahSold = 1, ahVelocity = 0.14, expired = 0 },
			},
		})
		check(rowParity ~= nil and rowParity.salesPerDay == 0.14
			and rowParity.demand and rowParity.demand.tierKey == "high_turn"
			and math.abs(rowParity.demand.salesRatio - (2591.905 / 1534)) < 0.01,
			string.format("36.7: All Items Market Demand must use realm velocity even when personal sales exist (got tier=%s ratio=%s)",
				tostring(rowParity and rowParity.demand and rowParity.demand.tierKey),
				tostring(rowParity and rowParity.demand and rowParity.demand.salesRatio)))

		-- observedZero item (no VELOCITY row, snapQty > 0, velocityObsHours=168 -> marketSalesPerDay=0)
		local zeroVelID = 98763
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econKey, string.format(
			"%d:%s,%s,%s,%s,%s,0",
			zeroVelID, encB32(1000), encB32(1000), encB32(1000), encB32(50), encB32(10)
		))
		ns.InvalidatePriceCache()
		local zeroEntry = { itemID = zeroVelID, name = "Dead Market Item", profSet = {}, usedInCount = 0 }
		local rowZero = ns.AllItems.EvaluateItem(zeroEntry, { economy = econKey }, { econ = econKey })
		check(rowZero ~= nil and rowZero.marketSalesPerDay == 0
			and rowZero.demand and rowZero.demand.salesRatio == 0 and rowZero.demand.tierKey == "cold",
			"36.7b: observedZero All Items row must keep Cold 0.00x demand (ratio=" .. tostring(rowZero and rowZero.demand and rowZero.demand.salesRatio) .. ")")

		-- Expired-only personal sales when velocityObsHours==0 (market nil)
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econKey, string.format(
			[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0,hist24Count=0,hist7dCount=0,velocityCount=0,velocityObsHours=0}]],
			refTs + 1
		))
		ns.InvalidatePriceCache()
		local rowExp = ns.AllItems.EvaluateItem(zeroEntry, { economy = econKey }, {
			econ = econKey,
			personal = {
				[zeroVelID] = { ahSold = 0, sold = 0, expired = 4 },
			},
		})
		check(rowExp ~= nil and rowExp.salesPerDay == 0 and rowExp.demand and rowExp.demand.salesRatio == 0,
			"36.7c: expired-only personal item with nil market velocity preserves 0 salesRatio")
	end

	-- 36.8 Minimal BuildItemQuickLook (row.listed == nil, row.salesPerDay == nil):
	--      LATEST newer than older local db.ahPrices keeps liveListed == listed.last == snapQty,
	--      same-slot newer local scan wins over LATEST, and snapVel.estDailySold feeds demandRate.
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econKey, string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,heatmapCount=0,hist24Count=1,hist7dCount=1,velocityCount=1,velocityObsHours=168}]],
		refTs + 2
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econKey, string.format(
		"%d:%s,%s,%s,%s,%s,0;%d:%s,%s,%s,%s,%s,0",
		itemID, encB32(2999), encB32(3327), encB32(2999), encB32(1534), encB32(310),
		8925, encB32(500), encB32(500), encB32(500), encB32(42), encB32(5)
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HIST24", econKey,
		tostring(itemID) .. ":" .. encB32(startHour) .. "," .. table.concat(h24Slots, ","))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HIST7D", econKey,
		tostring(itemID) .. ":" .. encB32(startDay - 1) .. "," .. table.concat(h7dSlots, ","))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", econKey, string.format(
		"%d:%s,%s,%s,%s",
		itemID, encB32(2591905), encB32(168), encB32(3), encB32(25374)
	))
	ns.InvalidatePriceCache()
	db.ahSnapshots[econKey] = {}
	db.ahDaily[econKey] = {
		[itemID] = {
			{ d = curDay, lastP = 3798, obsP = 3798, lastQ = 675, at = midScanStamp, scanUnits = 0, scanSeconds = 900, scanPairs = 2 },
		},
	}
	db.ahPrices[econKey] = {
		[itemID] = { price = 3798, qty = 675, at = midScanStamp, itemWide = true, absent = false },
	}
	local qlMin = ns.RecipeStats.BuildItemQuickLook(
		{ itemID = itemID, name = "Elemental Earth" },
		{ economy = econKey, window = "24h", now = curTs },
		curTs
	)
	check(qlMin.liveListed == 1534 and qlMin.listed.last == 1534
		and qlMin.scan ~= nil and qlMin.scan.qty == 675
		and qlMin.demandInfo and math.abs(qlMin.demandInfo.salesRatio - (2591.905 / 1534)) < 0.01
		and math.abs((qlMin.demand.last or 0) - (2591.905 / 1534)) < 0.01,
		string.format("36.8: minimal BuildItemQuickLook must align liveListed/demandInfo with newer LATEST (liveListed=%s last=%s scan=%s ratio=%s)",
			tostring(qlMin.liveListed), tostring(qlMin.listed.last), tostring(qlMin.scan and qlMin.scan.qty),
			tostring(qlMin.demandInfo and qlMin.demandInfo.salesRatio)))

	-- Same-slot tie-break: local scan newer than refTs+2 must keep local qty=888 over LATEST qty=1534
	local newerInSlotTs = refTs + 30
	db.ahPrices[econKey][itemID] = { price = 3100, qty = 888, at = newerInSlotTs, itemWide = true, absent = false }
	local qlNewerLocal = ns.RecipeStats.BuildItemQuickLook(
		{ itemID = itemID, name = "Elemental Earth" },
		{ economy = econKey, window = "24h", now = curTs },
		curTs
	)
	check(qlNewerLocal.liveListed == 888 and qlNewerLocal.listed.last == 888,
		"36.8b: newer same-slot local scan must win over LATEST (got liveListed="
			.. tostring(qlNewerLocal.liveListed) .. " last=" .. tostring(qlNewerLocal.listed.last) .. ")")

	-- Vendor-only pureVendor preserved when LATEST carries qty>0 without AH price history
	local qlVendor = ns.RecipeStats.BuildQuickLook(
		{
			recipe = { name = "Vendor Oil", prof = "alchemy", spellID = 987640, outputItemID = 13512, numMade = 1, reagents = { { 8925, 1 } } },
			outputItemID = 13512,
			name = "Vendor Oil",
		},
		{ economy = econKey, window = "24h", now = curTs },
		curTs
	)
	check(qlVendor and qlVendor.movers and qlVendor.movers[1] and qlVendor.movers[1].pureVendor == true,
		"36.8c: pureVendor reagent must stay pureVendor even when LATEST has snapshot qty")

	-- HEAT24 / HEAT7X24 fallback when HIST24 / HIST7D absent and avgQty == 0 -> qty == nil, source == "snapshot"
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econKey, string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=1,hist24Count=0,hist7dCount=0,velocityCount=0}]],
		refTs + 3
	))
	local zeroH24 = {}
	for i = 1, 24 do zeroH24[i] = encB32(4500) end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT24", econKey,
		"13468:" .. table.concat({ encB32(4500), encB32(4500), "0", "5", "10", "-1", "0", "-1", "0" }, ",") .. "|" .. table.concat(zeroH24, ","))
	local zeroHm7 = {}
	for dow0 = 0, 6 do
		zeroHm7[#zeroHm7 + 1] = tostring(dow0 * 24 + 12) .. "=" .. table.concat({ encB32(4500), encB32(4400), "0", "5" }, ",")
	end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", econKey, "13468:" .. table.concat(zeroHm7, "|"))
	ns.InvalidatePriceCache()
	db.ahSnapshots[econKey] = {}
	db.ahDaily[econKey] = {}
	db.ahHistory[econKey] = {}
	db.ahPrices[econKey] = {}
	local tHeat24 = ns.MarketScan.GetItemTrend24h(13468, econKey, curTs)
	local tHeat7 = ns.MarketScan.GetItemTrend7d(13468, econKey, curTs)
	check(tHeat24.source == "snapshot" and #tHeat24.points > 0 and tHeat24.points[1].qty == nil and tHeat24.points[1].source == "snapshot",
		"36.9: HEAT24 fallback with avgQty=0 keeps qty=nil and source='snapshot'")
	check(tHeat7.source == "snapshot" and #tHeat7.points > 0 and tHeat7.points[1].qty == nil and tHeat7.points[1].source == "snapshot",
		"36.9b: HEAT7X24 fallback with avgQty=0 keeps qty=nil and source='snapshot'")

	db.ahSnapshots = {}
	db.ahDaily = {}
	db.ahHistory = {}
	db.ahPrices = {}
	if ns.snapshotRaw then ns.snapshotRaw = savedRaw end
	if ns.snapshotParsed then ns.snapshotParsed = savedParsed end
	if ns.snapshotHeatmapCache then ns.snapshotHeatmapCache = savedHeatmap end
	nowTs = savedNow
	ns.InvalidatePriceCache()
end

-- 37. QTY24 / QTY7D hourly/daily stock series, sparse HEAT ,avgA auctions, and GetItemLiveSupply
do
	local savedRaw37 = ns.snapshotRaw
	local savedParsed37 = ns.snapshotParsed
	local savedHeat37 = ns.snapshotHeatmapCache
	local econ37 = "Normal-Horde"
	local refTs37 = 1795300000
	local startH37 = math.floor(refTs37 / 3600) - 2
	local startD37 = math.floor(refTs37 / 86400) - 2

	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", econ37, "1")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econ37, string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,heatmapCount=2,qty24Count=1,qty7dCount=1}]],
		refTs37 - 120
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econ37, table.concat({
		"250953:" .. encB32(25000) .. "," .. encB32(26000) .. "," .. encB32(24000) .. "," .. encB32(180) .. "," .. encB32(24) .. ",0",
		"250954:" .. encB32(15000) .. "," .. encB32(16000) .. "," .. encB32(15000) .. "," .. encB32(45) .. "," .. encB32(45) .. ",0",
	}, ";"))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("QTY24", econ37,
		"250953:" .. encB32(startH37) .. "," .. encB32(120) .. ",0," .. encB32(180))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("QTY7D", econ37,
		"250953:" .. encB32(startD37) .. "," .. encB32(95) .. "," .. encB32(140) .. ",0")

	local h24Cells = {}
	for h = 0, 23 do
		h24Cells[h + 1] = (h == 14) and (encB32(24500) .. "," .. encB32(20)) or encB32(25000)
	end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT24", econ37,
		"250953:" .. table.concat({ encB32(25000), encB32(25000), encB32(100), encB32(24), encB32(120), "0", encB32(24500), "14", encB32(25500) }, ",")
		.. "|" .. table.concat(h24Cells, ","))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", econ37,
		"250953:14=" .. encB32(24500) .. "," .. encB32(24000) .. "," .. encB32(100) .. ",5," .. encB32(20)
		.. "|38=" .. encB32(25000) .. "," .. encB32(24500) .. "," .. encB32(80) .. ",4")
	ns.InvalidatePriceCache()

	check(ns.Pricing.HasSnapshotQty24 == nil and ns.Pricing.HasSnapshotQty7d == nil,
		"37.1-37.2 (CORE-070): unused HasSnapshotQty24/HasSnapshotQty7d wrappers removed")
	local q24 = ns.Pricing.GetItemSnapshotQty24(250953, econ37)
	check(q24 and q24.qtys[startH37] == 120 and q24.qtys[startH37 + 1] == 0 and q24.qtys[startH37 + 2] == 180,
		"37.3: GetItemSnapshotQty24 decodes positive and explicit-zero quantities")
	local q7 = ns.Pricing.GetItemSnapshotQty7d(250953, econ37)
	check(q7 and q7.qtys[startD37] == 95 and q7.qtys[startD37 + 1] == 140 and q7.qtys[startD37 + 2] == 0,
		"37.4: GetItemSnapshotQty7d decodes daily quantities cleanly")

	local hm7 = ns.Pricing.GetItemHeatmap(250953, econ37)
	check(hm7 and hm7.cells[1][14].avgAuctions == 20 and hm7.cells[2][14].avgAuctions == 80,
		"37.5: Sparse HEAT7X24 parses optional ,avgA when present and falls back to avgQty when omitted")
	check(hm7.overall and hm7.overall.avgAuctions == 47 and hm7.overall.isStacked == true,
		"37.6: Heatmap overall sample-weights avgAuctions (47) and marks isStacked=true")

	local lsSnap = ns.Pricing.GetItemLiveSupply(250953, econ37)
	check(lsSnap and lsSnap.qty == 180 and lsSnap.posts == 24 and lsSnap.source == "Snapshot",
		"37.7: GetItemLiveSupply returns Snapshot units + posts")

	db.ahPrices[econ37] = db.ahPrices[econ37] or {}
	db.ahPrices[econ37][250953] = { price = 24000, qty = 210, at = refTs37 - 10, itemWide = true, absent = false }
	local lsLive = ns.Pricing.GetItemLiveSupply(250953, econ37)
	check(lsLive and lsLive.qty == 210 and lsLive.source == "Live AH",
		"37.8: Newer Live AH scan beats Snapshot in GetItemLiveSupply")

	db.ahPrices[econ37][250953] = { price = 0, qty = 0, at = refTs37 - 5, itemWide = true, absent = true }
	local lsAbsent = ns.Pricing.GetItemLiveSupply(250953, econ37)
	check(lsAbsent and lsAbsent.isAbsent == true and lsAbsent.source == "Not listed",
		"37.9: Recent absent scan marks GetItemLiveSupply Not listed")

	db.ahPrices[econ37][250953] = { price = 23000, qty = 50, at = refTs37 - 500000, itemWide = true, absent = false }
	local lsOlder = ns.Pricing.GetItemLiveSupply(250953, econ37)
	check(lsOlder and lsOlder.qty == 180 and lsOlder.source == "Snapshot",
		"37.10: Newer Snapshot beats stale Live AH in GetItemLiveSupply")

	db.ahPrices[econ37] = {}
	ns.snapshotRaw = savedRaw37
	ns.snapshotParsed = savedParsed37
	ns.snapshotHeatmapCache = savedHeat37
	ns.InvalidatePriceCache()
end

-- 38. Phase-2 (CORE-035): qty24/qty7d TrimMemory eviction + meta counts + bucket checks +
--     zero-alloc readOnly/Raw velocity/depth/meta + exported EvalSnapshotLuaTable
do
	local savedRaw38 = ns.snapshotRaw
	local savedParsed38 = ns.snapshotParsed
	local savedHeat38 = ns.snapshotHeatmapCache
	local econ38 = "Normal-Horde"
	local refTs38 = 1795400000
	local startH38 = math.floor(refTs38 / 3600) - 2
	local startD38 = math.floor(refTs38 / 86400) - 2

	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}

	-- 38a: qty24Count / qty7dCount preserved in parseSnapshotMeta, GetSnapshotMeta, and GetSnapshotMetaRaw
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econ38, string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0,qty24Count=7,qty7dCount=5,depthCount=1,velocityCount=1,velocityObsHours=48,velocityTotalHoursX10=485}]],
		refTs38 - 60
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("QTY24", econ38, "250953:" .. encB32(startH38) .. "," .. encB32(40) .. "," .. encB32(55))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("QTY7D", econ38, "250953:" .. encB32(startD38) .. "," .. encB32(30) .. "," .. encB32(45))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("DEPTH", econ38, "250953:" .. encB32(1000) .. "," .. encB32(5) .. "|" .. encB32(1200) .. "," .. encB32(10))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", econ38, "250953:" .. encB32(12500) .. "," .. encB32(48) .. ",3," .. encB32(90) .. "," .. encB32(14000) .. "," .. encB32(480) .. ",5")

	local metaCopy = ns.Pricing.GetSnapshotMeta(econ38)
	local metaRO = ns.Pricing.GetSnapshotMeta(econ38, true)
	local metaRaw = ns.Pricing.GetSnapshotMetaRaw(econ38)
	check(metaCopy and metaCopy.qty24Count == 7 and metaCopy.qty7dCount == 5,
		"38a (CORE-035): GetSnapshotMeta exposes qty24Count and qty7dCount")
	check(rawequal(metaRO, metaRaw) and not rawequal(metaCopy, metaRaw) and metaRaw.qty24Count == 7 and metaRaw.qty7dCount == 5,
		"38a (CORE-035): GetSnapshotMeta(econ, true) / GetSnapshotMetaRaw returns zero-alloc raw table while default clones")

	-- 38b: Zero-alloc GetItemSnapshotVelocityRaw / GetItemSnapshotDepthRaw + readOnly flag
	local velCopy = ns.Pricing.GetItemSnapshotVelocity(250953, econ38)
	local velRO = ns.Pricing.GetItemSnapshotVelocity(250953, econ38, true)
	local velRaw = ns.Pricing.GetItemSnapshotVelocityRaw(250953, econ38)
	check(rawequal(velRO, velRaw) and not rawequal(velCopy, velRaw) and math.abs(velRaw.estDailySold - 12.5) < 1e-6,
		"38b (CORE-035): GetItemSnapshotVelocity(id, econ, true) / GetItemSnapshotVelocityRaw returns raw cached table while default clones")

	local depCopy = ns.Pricing.GetItemSnapshotDepth(250953, econ38)
	local depRO = ns.Pricing.GetItemSnapshotDepth(250953, econ38, true)
	local depRaw = ns.Pricing.GetItemSnapshotDepthRaw(250953, econ38)
	check(rawequal(depRO, depRaw) and not rawequal(depCopy, depRaw) and #depRaw == 2 and depRaw[1].price == 1000,
		"38b (CORE-035): GetItemSnapshotDepth(id, econ, true) / GetItemSnapshotDepthRaw returns raw cached tiers while default clones")

	-- 38c: clearRawDerived / TrimMemory(aggressive) clears qty24Index/qty24Decoded/qty7dIndex/qty7dDecoded
	local q24Loaded = ns.Pricing.GetItemSnapshotQty24(250953, econ38)
	local q7Loaded = ns.Pricing.GetItemSnapshotQty7d(250953, econ38)
	local rawBucket = ns.snapshotRaw[econ38]
	check(q24Loaded ~= nil and q7Loaded ~= nil and rawBucket.qty24Index ~= nil and rawBucket.qty24Decoded ~= nil
		and rawBucket.qty7dIndex ~= nil and rawBucket.qty7dDecoded ~= nil,
		"38c (CORE-035): QTY24/QTY7D populate index & decoded caches on demand")
	ns.Pricing.TrimMemory({ aggressive = true })
	check(rawBucket.qty24Index == nil and rawBucket.qty24Decoded == nil
		and rawBucket.qty7dIndex == nil and rawBucket.qty7dDecoded == nil,
		"38c (CORE-035): TrimMemory(aggressive) clears qty24/qty7d derived caches cleanly")

	-- 38d: bucketHasSnapshotItems detects qty24-only, qty7d-only, and macro-only buckets
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "PvP-Alliance", "1")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("QTY24", "PvP-Alliance", "250953:" .. encB32(startH38) .. "," .. encB32(10))
	check(ns.HasRawSnapshots("PvP-Alliance") == true, "38d (CORE-035): HasRawSnapshots recognizes QTY24-only economy")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "PvP-Alliance", "1")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("MACRO", "PvP-Alliance", "return {v=3,ts={1795400000},d={all={idx10={1000}}}}")
	check(ns.HasRawSnapshots("PvP-Alliance") == true, "38d (CORE-035): HasRawSnapshots recognizes MACRO-only economy")

	-- 38e: Exported ns.Pricing.EvalSnapshotLuaTable parses plain & escaped strings, honors custom opts, rejects code/bytecode
	check(type(ns.Pricing.EvalSnapshotLuaTable) == "function",
		"38e (CORE-035): ns.Pricing.EvalSnapshotLuaTable is exported")
	local evalTbl = ns.Pricing.EvalSnapshotLuaTable(
		'return {v=3, label="Test \\"Macro\\"\\nLine", ts={100,200}, d={all={idx10={1000,1010}}}}',
		{ maxBytes = 2097152, maxEntries = 200000 }
	)
	check(type(evalTbl) == "table" and evalTbl.v == 3 and evalTbl.label == 'Test "Macro"\nLine'
		and evalTbl.d.all.idx10[2] == 1010,
		"38e (CORE-035): EvalSnapshotLuaTable parses nested tables, plain/escaped strings, and custom opts")
	check(ns.Pricing.EvalSnapshotLuaTable("__BAD_GLOBAL = true; return {v=1}") == nil
		and ns.Pricing.EvalSnapshotLuaTable("\27LuaQ") == nil,
		"38e (CORE-035): EvalSnapshotLuaTable rejects executable statements and Lua bytecode")

	ns.snapshotRaw = savedRaw38
	ns.snapshotParsed = savedParsed38
	ns.snapshotHeatmapCache = savedHeat38
	ns.InvalidatePriceCache()
end

-- 39. Phase-3 Pricing fixes: CORE-049, CORE-050, CORE-051, CORE-052, CORE-062, CORE-063
do
	local savedRaw39 = ns.snapshotRaw
	local savedParsed39 = ns.snapshotParsed
	local savedHeat39 = ns.snapshotHeatmapCache
	local savedNow39 = nowTs
	local savedAhPrices39 = db.ahPrices
	local savedAhSnaps39 = db.ahSnapshots
	local savedAhHist39 = db.ahHistory
	local savedAhDaily39 = db.ahDaily
	local savedNsAh39 = ns.ahPrices
	local savedLiveVendor39 = db.liveVendorBuy
	local savedLiveVendorGlob39 = db.liveVendorBuyGlobal
	local savedLiveReag39 = db.liveRecipeReagents
	local savedLearnedSch39 = db.learnedSchematics
	local savedWritOwned39 = db.writOwnedOnly
	local savedWritStatus39 = db.writStatusFilter
	local savedApplyCut39 = db.applyAHCut
	local savedHonored39 = db.vendorHonoredDiscount
	local savedBarter39 = db.barteringOverride
	local savedDynCut39 = ns.GetDynamicAuctionCut
	local savedGetVendorSell39 = ns.GetVendorSellPrice
	local savedAnalytics39 = ns.Analytics

	local refTs39 = 1795500000
	nowTs = refTs39
	db.economy = "auto"
	db.priceSource = "auto"
	db.backgroundPriceMode = "local"
	db.applyAHCut = true
	db.ahPrices = {}
	db.ahSnapshots = {}
	db.ahHistory = {}
	db.ahDaily = {}
	ns.ahPrices = {}

	-- 39a (CORE-049): Dynamic AH cut (15% Neutral vs 5% Faction) + vendorSell floor on unlisted customPrice
	local origDynAHCut = ns.GetDynamicAHCut
	ns.GetVendorSellPrice = function(id)
		if id == 259001 then return 900 end
		return savedGetVendorSell39 and savedGetVendorSell39(id) or 0
	end
	db.ahPrices["Normal-Horde"] = { [259001] = { price = 10000, qty = 5, at = refTs39 - 10, absent = false } }
	db.ahPrices["Normal-Horde:neutral"] = { [259001] = { price = 10000, qty = 5, at = refTs39 - 10, absent = false } }
	ns.InvalidatePriceCache()

	local valFac = ns.ResolveOutputSaleValuation(259001, 5, true, 5000, true, nil, "Normal-Horde")
	local valNeut = ns.ResolveOutputSaleValuation(259001, 5, true, 5000, true, nil, "Normal-Horde:neutral")
	check(valFac and valFac.profit == 4500, "39a (CORE-049): Faction AH uses 5% cut (9500 - 5000 = 4500, got " .. tostring(valFac and valFac.profit) .. ")")
	check(valNeut and valNeut.profit == 3500, "39a (CORE-049): Neutral AH override uses 15% cut (8500 - 5000 = 3500, got " .. tostring(valNeut and valNeut.profit) .. ")")

	-- Unlisted customPrice with net below vendorSell (1000 * 0.85 = 850 < 900) falls back to Vendor floor
	local valUnlFloor = ns.ResolveOutputSaleValuation(259001, 0, true, 500, true, { [259001] = 1000 }, "Normal-Horde:neutral")
	check(valUnlFloor and valUnlFloor.usedVendorFloor == true and valUnlFloor.ahSource == "Vendor"
		and valUnlFloor.ahValue == 900 and valUnlFloor.profit == 400 and valUnlFloor.isCustomPrice == false,
		"39a (CORE-049): Unlisted customPrice below vendorSell after Neutral 15% cut uses Vendor floor")
	-- Same 1000c customPrice on Faction (1000 * 0.95 = 950 >= 900) stays Custom Price
	local valUnlCust = ns.ResolveOutputSaleValuation(259001, 0, true, 500, true, { [259001] = 1000 }, "Normal-Horde")
	check(valUnlCust and valUnlCust.usedVendorFloor == false and valUnlCust.isCustomPrice == true
		and valUnlCust.ahSource == "Custom Price" and valUnlCust.profit == 450,
		"39a (CORE-049): Unlisted customPrice above vendorSell stays Custom Price with 5% cut")

	-- BuildReputationOverview honors dynamic AH cut and invalidates memo when Neutral AH cut changes
	local campRec = nil
	for _, r in ipairs(ns.RECIPES or {}) do
		if r.source == "camp" and r.outputItemID and r.reagents and #r.reagents > 0 and r.sellable ~= false then
			campRec = r
			break
		end
	end
	if campRec then
		db.ahPrices["Normal-Horde"][campRec.outputItemID] = { price = 10000, qty = 3, at = refTs39 - 5, absent = false }
		for _, pair in ipairs(campRec.reagents) do
			db.ahPrices["Normal-Horde"][pair[1]] = { price = 100, qty = 50, at = refTs39 - 5, absent = false }
		end
		ns.GetDynamicAuctionCut = function() return 0.05 end
		ns.InvalidatePriceCache()
		local repFac = ns.BuildReputationOverview({ search = campRec.name })
		local facProfit = nil
		for _, u in ipairs(repFac.unlocks or {}) do
			if not u.isRecipeItem and u.recipe == campRec then facProfit = u.craftProfit; break end
		end
		-- Switch live Neutral AH cut WITHOUT bumping priceCacheEpoch -> memo key must include dynamic cut!
		ns.GetDynamicAuctionCut = function() return 0.15 end
		local repNeut = ns.BuildReputationOverview({ search = campRec.name })
		local neutProfit = nil
		for _, u in ipairs(repNeut.unlocks or {}) do
			if not u.isRecipeItem and u.recipe == campRec then neutProfit = u.craftProfit; break end
		end
		check(facProfit ~= nil and neutProfit ~= nil and (facProfit - neutProfit) == 1000,
			"39a (CORE-049): BuildReputationOverview uses dynamic AH cut & memo key tracks cut changes (diff="
				.. tostring(facProfit and neutProfit and (facProfit - neutProfit)) .. ")")
	end
	ns.GetDynamicAuctionCut = savedDynCut39
	ns.GetDynamicAHCut = origDynAHCut
	ns.GetVendorSellPrice = savedGetVendorSell39

	-- 39b (CORE-050): Cross-economy isolation, casing canonicalization, ns.ahPrices fallback, flat-pool guard, econOverride caching
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "Normal-Horde", "1")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "Normal-Alliance", "1")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Normal-Horde", string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,velocityCount=1,velocityObsHours=48}]],
		refTs39 - 600
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "Normal-Horde", table.concat({
		"259010:" .. encB32(1000) .. "," .. encB32(900) .. "," .. encB32(900) .. "," .. encB32(10) .. "," .. encB32(5) .. ",0",
		"259011:0," .. encB32(50000) .. "," .. encB32(45000) .. ",0,0,0",
	}, ";"))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", "Normal-Horde",
		"259010:" .. table.concat({ encB32(5000), encB32(48), encB32(3), encB32(100) }, ","))

	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Normal-Alliance", string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,velocityCount=1,velocityObsHours=48}]],
		refTs39 - 600
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "Normal-Alliance", table.concat({
		"259010:" .. encB32(4000) .. "," .. encB32(3500) .. "," .. encB32(3500) .. "," .. encB32(40) .. "," .. encB32(12) .. ",0",
		"259011:" .. encB32(7500) .. "," .. encB32(7500) .. "," .. encB32(7500) .. "," .. encB32(8) .. "," .. encB32(4) .. ",0",
	}, ";"))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", "Normal-Alliance",
		"259010:" .. table.concat({ encB32(18000), encB32(48), encB32(3), encB32(360) }, ","))

	db.ahPrices = {
		["Normal-Horde"] = {
			[259010] = { price = 1200, qty = 11, at = refTs39 - 20, absent = false },
			[259012] = { price = 500, qty = 3, at = refTs39 - 20, absent = false },
		},
		["Normal-Alliance"] = {
			[259010] = { price = 4200, qty = 44, at = refTs39 - 20, absent = false },
		},
		-- Flat legacy top-level record must NEVER leak into non-active economy or when pool exists
		[259012] = { price = 99999, qty = 9, at = refTs39 - 10, absent = false },
	}
	ns.InvalidatePriceCache()

	check(ns.ResolveEconKey("normal-horde") == "Normal-Horde", "39b (CORE-050): ResolveEconKey folds casing")
	check(ns.ResolveEconKey("tsm_alt") == "Normal-Horde" and ns.ResolveEconKey("region") == "Normal-Horde",
		"39b (CORE-050): ResolveEconKey rejects tsm_alt/region placeholder literals")
	local qLow = ns.QueryLiveAH(259010, "normal-horde")
	check(qLow == 1200, "39b (CORE-050): QueryLiveAH folds economy casing (got " .. tostring(qLow) .. ")")

	-- ns.ahPrices active-economy fallback works even with explicit econOverride, and never leaks to Alliance
	local savedPoolHorde = db.ahPrices["Normal-Horde"]
	db.ahPrices["Normal-Horde"] = nil
	ns.ahPrices = { [259013] = { price = 777, qty = 2, at = refTs39 - 5, absent = false } }
	check(ns.QueryLiveAH(259013, "Normal-Horde") == 777,
		"39b (CORE-050): QueryLiveAH falls back to ns.ahPrices when econOverride is active economy")
	check(ns.QueryLiveAH(259013, "Normal-Alliance") == nil,
		"39b (CORE-050): QueryLiveAH never leaks ns.ahPrices into non-active economy")
	db.ahPrices["Normal-Horde"] = savedPoolHorde
	ns.ahPrices = {}

	-- Flat legacy db.ahPrices[259012] does NOT leak into Normal-Alliance GetLastKnownAHPrice
	check(ns.GetLastKnownAHPrice(259012, "Normal-Alliance") == nil,
		"39b (CORE-050): GetLastKnownAHPrice restricts flat legacy db.ahPrices fallback to active economy without pool")

	ns.BeginEval()
	local mpH = ns.GetItemMarketPrice(259010, "Normal-Horde")
	local mpA = ns.GetItemMarketPrice(259010, "Normal-Alliance")
	local mpALow = ns.GetItemMarketPrice(259010, "normal-alliance")
	local rgH = ns.GetReagentUnitCost(259010, "Normal-Horde")
	local rgA = ns.GetReagentUnitCost(259010, "Normal-Alliance")
	local nlH = ns.GetNumListed(259010, "Normal-Horde")
	local nlA = ns.GetNumListed(259010, "Normal-Alliance")
	local dsH = ns.GetDailySold(259010, "Normal-Horde")
	local dsA = ns.GetDailySold(259010, "Normal-Alliance")
	local rdsA = ns.GetRealmAdjustedDailySold(259010, "Normal-Alliance")
	local lkH = ns.GetLastKnownAHPrice(259010, "Normal-Horde")
	local lkA = ns.GetLastKnownAHPrice(259010, "Normal-Alliance")
	local csH, capH = ns.GetConservativeSaleUnitPrice(259010, 5000, "Normal-Horde")
	local csA, capA = ns.GetConservativeSaleUnitPrice(259010, 5000, "Normal-Alliance")
	local ccA = ns.ComputeCraftCost({ { 259010, 2 } }, 1, nil, "Normal-Alliance")
	check(mpH == 1200 and mpA == 4200 and mpALow == 4200, "39b (CORE-050): GetItemMarketPrice isolates per-economy overrides")
	check(rgH == 1200 and rgA == 4200, "39b (CORE-050): GetReagentUnitCost isolates per-economy overrides")
	check(nlH == 11 and nlA == 44, "39b (CORE-050): GetNumListed isolates per-economy overrides")
	check(dsH ~= nil and dsA ~= nil and math.abs(dsH - 5.0) < 1e-6 and math.abs(dsA - 18.0) < 1e-6 and math.abs(rdsA - 18.0) < 1e-6,
		"39b (CORE-050): GetDailySold & GetRealmAdjustedDailySold isolate per-economy overrides")
	check(lkH == 1200 and lkA == 4200, "39b (CORE-050): GetLastKnownAHPrice isolates per-economy overrides")
	check(capH == true and csH == 900 and capA == true and csA == 3500,
		"39b (CORE-050): GetConservativeSaleUnitPrice isolates per-economy snapshot anchors")
	check(ccA == 8400, "39b (CORE-050): ComputeCraftCost threads econOverride")
	-- InvalidateEvalItem clears per-economy caches too
	db.ahPrices["Normal-Alliance"][259010].price = 4900
	ns.InvalidateEvalItem(ns._evalCache, 259010)
	check(ns.GetItemMarketPrice(259010, "Normal-Alliance") == 4900,
		"39b (CORE-050): InvalidateEvalItem clears per-economy eval caches")
	ns.EndEval()

	-- Fallback market price honors econOverride when active is absent
	db.ahPrices["Normal-Alliance"][259010] = { price = 0, qty = 0, at = refTs39 - 5, absent = true }
	ns.InvalidatePriceCache()
	local fbA = ns.GetFallbackMarketPrice(259010, "Normal-Alliance")
	check(fbA == 4000, "39b (CORE-050): GetFallbackMarketPrice honors econOverride (got " .. tostring(fbA) .. ")")

	-- 39c (CORE-051): GetAllAuctionHousesForItem, CaptureMerchantVendorPrices, ResolveRecipeReagents, GetNumListed,
	--                 GetMultiSourceDemand, GetSalesDisplayInfo, EvaluateMarketDemand
	-- (1) GetAllAuctionHousesForItem: unlisted home-AH item (qty=0, marketValue=50000) stays listed=false!
	local allAH = ns.Pricing.GetAllAuctionHousesForItem(259011, "Normal-Horde")
	local homeRow39 = nil
	for _, r in ipairs(allAH and allAH.rows or {}) do
		if r.isHome then homeRow39 = r; break end
	end
	check(homeRow39 ~= nil and homeRow39.listed == false and homeRow39.minBuyout == nil and homeRow39.qty == 0
		and allAH.listedHouses == 1 and allAH.lowest and allAH.lowest.economy == "Normal-Alliance",
		"39c.1 (CORE-051): GetAllAuctionHousesForItem keeps unlisted qty=0 home AH item unlisted")

	-- (2) CaptureMerchantVendorPrices: Neutral NPC sets repEligible=false + vendorName + npcID; unrounded basePrice
	local origGetMerchNum = _G.GetMerchantNumItems
	local origGetMerchInfo = _G.GetMerchantItemInfo
	local origGetMerchLink = _G.GetMerchantItemLink
	local origCMerch = _G.C_MerchantFrame
	local origUnitReact = _G.UnitReaction
	local origUnitName39 = _G.UnitName
	local origUnitGUID39 = _G.UnitGUID
	local origGetBarter39 = ns.GetBarteringRank

	db.liveVendorBuy = {}
	db.liveVendorBuyGlobal = {}
	db.vendorHonoredDiscount = true
	db.barteringOverride = 0
	ns.GetBarteringRank = function() return 0 end
	_G.C_MerchantFrame = nil
	_G.GetMerchantNumItems = function() return 2 end
	_G.GetMerchantItemInfo = function(slot)
		if slot == 1 then return "Goblin Part", 0, 1000, 1, -1, true, false, false end
		return "Stacked Vial", 0, 38, 5, -1, true, false, false
	end
	_G.GetMerchantItemLink = function(slot)
		return slot == 1 and "|Hitem:259020|h[Goblin Part]|h" or "|Hitem:259021|h[Stacked Vial]|h"
	end
	_G.UnitReaction = function() return 4 end -- Neutral NPC
	_G.UnitName = function(u) return u == "npc" and "Krixx Neutral" or "TestChar" end
	_G.UnitGUID = function(u) return u == "npc" and "Creature-0-1-1-1-12345-000001" or nil end
	ns.InvalidateVendorDiscountCache()
	ns.CaptureMerchantVendorPrices()

	local globNeut = db.liveVendorBuyGlobal[259020]
	check(globNeut and globNeut.basePrice == 1000 and globNeut.repEligible == false
		and globNeut.vendorName == "Krixx Neutral" and globNeut.npcID == 12345,
		"39c.2 (CORE-051): Neutral vendor capture stores repEligible=false, vendorName, npcID")
	check(ns.GetVendorBuyPrice(259020, nil, false, 0, true) == 1000,
		"39c.2 (CORE-051): Capital Honored does NOT falsely discount neutral vendor item by 10%")
	check(ns.GetVendorBuyPrice(259020, nil, false, 2, true) == 900,
		"39c.2 (CORE-051): Bartering 2 still discounts neutral vendor item by 10% (without stacking Honored)")

	-- Unrounded (price/st)/combinedMult: 38/5 = 7.6; at repDisc=true (0.90), 7.6/0.9 = 8.444 -> 8 (not floor(7.6+0.5)=8 -> 8/0.9=8.89 -> 9!)
	_G.UnitReaction = function() return 6 end -- Honored vendor
	_G.GetMerchantNumItems = function() return 1 end
	_G.GetMerchantItemInfo = function() return "Stacked Vial", 0, 38, 5, -1, true, false, false end
	_G.GetMerchantItemLink = function() return "|Hitem:259021|h[Stacked Vial]|h" end
	db.liveVendorBuy = {}
	db.liveVendorBuyGlobal = {}
	ns.CaptureMerchantVendorPrices()
	check(db.liveVendorBuyGlobal[259021] and db.liveVendorBuyGlobal[259021].basePrice == 8
		and db.liveVendorBuyGlobal[259021].repEligible == true,
		"39c.2 (CORE-051): CaptureMerchantVendorPrices avoids double-rounding stacked price/combinedMult (got "
			.. tostring(db.liveVendorBuyGlobal[259021] and db.liveVendorBuyGlobal[259021].basePrice) .. ")")

	_G.GetMerchantNumItems = origGetMerchNum
	_G.GetMerchantItemInfo = origGetMerchInfo
	_G.GetMerchantItemLink = origGetMerchLink
	_G.C_MerchantFrame = origCMerch
	_G.UnitReaction = origUnitReact
	_G.UnitName = origUnitName39
	_G.UnitGUID = origUnitGUID39
	ns.GetBarteringRank = origGetBarter39
	db.vendorHonoredDiscount = savedHonored39
	db.barteringOverride = savedBarter39
	ns.InvalidateVendorDiscountCache()

	-- (3) ResolveRecipeReagents: accepts trailing (N), localized SPELL_REAGENTS, rejects profession lines, no early latch / no partial persist
	local origCTip39 = _G.C_TooltipInfo
	local origSpellReag39 = _G.SPELL_REAGENTS
	local origItemIDsByName1 = ns.ITEM_IDS_BY_NAME["Test Herb Alpha"]
	local origItemIDsByName2 = ns.ITEM_IDS_BY_NAME["Test Herb Beta"]
	ns.ITEM_IDS_BY_NAME["Test Herb Alpha"] = 259030
	ns.ITEM_IDS_BY_NAME["Test Herb Beta"] = 259031
	db.learnedSchematics = {}

	local tipData39 = nil
	_G.C_TooltipInfo = { GetItemByID = function() return tipData39 end }
	local fakeRec = { recipeItemID = 259039, spellID = 259039, reagents = {} }
	-- Uncached tooltip (nil) must NOT latch _reagentsChecked
	local rUncached = ns.ResolveRecipeReagents(fakeRec)
	check(#rUncached == 0 and not fakeRec._reagentsChecked,
		"39c.3 (CORE-051): ResolveRecipeReagents does not latch _reagentsChecked when tooltip is nil")
	-- Partial resolution must NOT persist or latch
	tipData39 = { lines = { { leftText = "Requires Alchemy (150)" }, { leftText = "Requires Test Herb Alpha (2), Uncached Herb (3)" } } }
	local rPartial = ns.ResolveRecipeReagents(fakeRec)
	check(#rPartial == 0 and not fakeRec._reagentsChecked and db.learnedSchematics[259039] == nil,
		"39c.3 (CORE-051): ResolveRecipeReagents rejects partial unresolved reagent lines without persisting")
	-- Full resolution with trailing (N) + profession skill line skipped
	tipData39 = { lines = { { leftText = "Requires Alchemy (150)" }, { leftText = "Requires Test Herb Alpha (2), Test Herb Beta (3)" } } }
	local rFull = ns.ResolveRecipeReagents(fakeRec)
	check(#rFull == 2 and rFull[1][1] == 259030 and rFull[1][2] == 2 and rFull[2][1] == 259031 and rFull[2][2] == 3
		and fakeRec._reagentsChecked == true and db.learnedSchematics[259039] ~= nil,
		"39c.3 (CORE-051): ResolveRecipeReagents parses trailing (N) reagents and skips profession skill lines")
	-- Localized SPELL_REAGENTS prefix
	_G.SPELL_REAGENTS = "Reagenzien: "
	local fakeRecDe = { recipeItemID = 259040, spellID = 259040, reagents = {} }
	tipData39 = { lines = { { leftText = "Reagenzien: Test Herb Alpha (4)" } } }
	local rDe = ns.ResolveRecipeReagents(fakeRecDe)
	check(#rDe == 1 and rDe[1][1] == 259030 and rDe[1][2] == 4,
		"39c.3 (CORE-051): ResolveRecipeReagents honors localized SPELL_REAGENTS prefix")

	_G.C_TooltipInfo = origCTip39
	_G.SPELL_REAGENTS = origSpellReag39
	ns.ITEM_IDS_BY_NAME["Test Herb Alpha"] = origItemIDsByName1
	ns.ITEM_IDS_BY_NAME["Test Herb Beta"] = origItemIDsByName2

	-- (4) GetNumListed: livePoolAt _scannedAt + TSM missing DBNumAuctions fallback
	db.ahPrices["Normal-Horde"] = {
		_scannedAt = refTs39 - 10,
		[259045] = { price = 500, qty = 7, absent = false }, -- no rec.at, relies on pool _scannedAt
	}
	local origTSM39 = _G.TSM_API
	local origBgMode39 = db.backgroundPriceMode
	local origUseTsm39 = db.useTSMPrices
	db.backgroundPriceMode = "tsm"
	db.useTSMPrices = true
	_G.TSM_API = {
		GetAuctionDBLastUpdate = function() return refTs39 - 1 end,
		GetCustomPriceValue = function(expr, itemStr)
			if itemStr == "i:259045" and expr == "DBMinBuyout" then return 600 end
			return nil -- DBNumAuctions absent
		end,
	}
	ns.InvalidatePriceCache()
	check(ns.GetNumListed(259045) == 7,
		"39c.4 (CORE-051): GetNumListed falls back to computeNumListed (with livePoolAt) when TSM omits DBNumAuctions (got "
			.. tostring(ns.GetNumListed(259045)) .. ")")
	_G.TSM_API = origTSM39
	db.backgroundPriceMode = origBgMode39
	db.useTSMPrices = origUseTsm39
	ns.InvalidatePriceCache()

	-- (5) GetMultiSourceDemand: casing canonicalization, scanQty supply fallback, supply==0 turnover bonus, 0..100 scale
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Normal-Horde", string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=2,velocityCount=2,velocityObsHours=48}]],
		refTs39 - 600
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "Normal-Horde",
		"259050:0," .. encB32(2000) .. "," .. encB32(2000) .. ",0,0,0")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", "Normal-Horde", table.concat({
		"259050:" .. table.concat({ encB32(25000), encB32(48), encB32(3), encB32(500) }, ","),
		"259051:" .. table.concat({ encB32(25000), encB32(48), encB32(3), encB32(500) }, ","),
	}, ";"))
	db.ahHistory = { ["Normal-Horde"] = { [259051] = { { t = refTs39 - 100, p = 1000, q = 10 } } } }
	ns.InvalidatePriceCache()
	local mdZeroSup = ns.GetMultiSourceDemand(259050, "normal-horde")
	check(mdZeroSup ~= nil and mdZeroSup.liquidityScore == 100,
		"39c.5 (CORE-051): GetMultiSourceDemand awards full turnover on supply=0 & rescales liquidityScore to 100 (got "
			.. tostring(mdZeroSup and mdZeroSup.liquidityScore) .. ")")
	local mdScanSup = ns.GetMultiSourceDemand(259051, "normal-horde")
	check(mdScanSup ~= nil and mdScanSup.liquidityScore == 100,
		"39c.5 (CORE-051): GetMultiSourceDemand falls back supply to scanQty and canonicalizes econKey (got "
			.. tostring(mdScanSup and mdScanSup.liquidityScore) .. ")")

	-- (6) GetSalesDisplayInfo: per-economy personal7dCache + isStale gated to snapshot-backed sources
	ns.Analytics = {
		Store = { accountingVersion = 1, ahSalesVersion = 1, db = {} },
		Model = {
			generation = 1,
			GetItemStats = function() return nil end,
			Compute = function(_, opts)
				if opts and opts.econ == "Normal-Horde" then
					return { byItemID = { [259055] = { itemID = 259055, ahSold = 14, expired = 3, ahSellThrough = 70, cancelChurn = 5 } } }
				end
				return { byItemID = { [259055] = { itemID = 259055, ahSold = 0, expired = 9, ahSellThrough = 0 } } }
			end,
		},
	}
	-- Make snapshot stale (> 48h old), so personal_floor wins on Normal-Horde
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Normal-Horde", string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,velocityCount=1,velocityObsHours=48}]],
		refTs39 - 300000
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", "Normal-Horde",
		"259055:" .. table.concat({ encB32(500), encB32(48), encB32(3), encB32(10) }, ","))
	ns.InvalidatePriceCache()
	local mdHorde55 = ns.GetMultiSourceDemand(259055, "Normal-Horde")
	-- Query Alliance in between (previously clobbered single-economy personal7dCache!)
	local _ = ns.GetMultiSourceDemand(259055, "Normal-Alliance")
	local sdiHorde = ns.GetSalesDisplayInfo(259055, "Normal-Horde", mdHorde55)
	check(sdiHorde and sdiHorde.sourceKey == "personal_floor" and sdiHorde.isStale == false
		and sdiHorde.personalExpired7d == 3 and sdiHorde.personalSellThrough == 70,
		"39c.6 (CORE-051): GetSalesDisplayInfo preserves per-economy personal7dCache & never flags fresh personal_floor stale")
	local sdiAlli = ns.GetSalesDisplayInfo(259055, "Normal-Alliance")
	check(sdiAlli and sdiAlli.personalExpired7d == 9,
		"39c.6 (CORE-051): GetSalesDisplayInfo retains expired-only personal7d metrics per economy")
	ns.Analytics = savedAnalytics39

	-- (7) EvaluateMarketDemand: sanitizes NaN / inf / negative inputs cleanly
	local nanVal = 0 / 0
	local dNan = ns.EvaluateMarketDemand(5, nanVal, true)
	check(dNan and dNan.salesRatio == nil and dNan.demandScore == dNan.demandScore
		and not tostring(dNan.ratioText):find("nan"),
		"39c.7 (CORE-051): EvaluateMarketDemand rejects NaN dailySold without NaN ratioText/demandScore")
	local dInf = ns.EvaluateMarketDemand(math.huge, math.huge, true)
	check(dInf and dInf.listedSort == nil and dInf.demandScore == -1,
		"39c.7 (CORE-051): EvaluateMarketDemand rejects math.huge listed/dailySold cleanly")

	-- 39d (CORE-052): BuildWritRows ResolveRecipeReagents + unrounded batch cost + ownedOnly=false;
	--                 BuildReputationOverview filter isolation + smart craft + mine_profs gate
	local sampleWrit = ns.WRITS and ns.WRITS[1]
	if sampleWrit then
		local origWReag = sampleWrit.reagents
		local origWNumMade = sampleWrit.numMade
		local origWQty = sampleWrit.qty
		local origWSpell = sampleWrit.spellID
		sampleWrit.spellID = sampleWrit.spellID or 259060
		sampleWrit.numMade = 200
		sampleWrit.qty = 200
		sampleWrit.reagents = { { 259061, 1 } }
		db.liveRecipeReagents = { [sampleWrit.spellID] = { { 259062, 1 } } }
		db.ahPrices["Normal-Horde"] = {
			[sampleWrit.itemID] = { price = 100, qty = 5, at = refTs39 - 5, absent = false },
			[sampleWrit.requiredItemID] = { price = 500, qty = 5, at = refTs39 - 5, absent = false },
			[259061] = { price = 9999, qty = 5, at = refTs39 - 5, absent = false },
			[259062] = { price = 90, qty = 50, at = refTs39 - 5, absent = false },
		}
		db.writOwnedOnly = true
		db.writStatusFilter = "done"
		ns.InvalidatePriceCache()

		local wRows = ns.BuildWritRows({ ownedOnly = false, statusFilter = "all", writOwnedCounts = {} })
		local foundW = nil
		for _, r in ipairs(wRows or {}) do
			if r.writ == sampleWrit then foundW = r; break end
		end
		check(foundW ~= nil and foundW.craftCost == 90,
			"39d (CORE-052): BuildWritRows honors ownedOnly=false, ResolveRecipeReagents, and unrounded batch cost (90c not 0c, got "
				.. tostring(foundW and foundW.craftCost) .. ")")

		-- BuildReputationOverview must NOT let db.writOwnedOnly / db.writStatusFilter blank bestWrit
		local repOv = ns.BuildReputationOverview({ profMap = { alchemy = 300 }, profFilter = "mine_profs" })
		check(repOv and repOv.bestWrit ~= nil,
			"39d (CORE-052): BuildReputationOverview isolates BuildWritRows from db.writOwnedOnly/writStatusFilter")
		-- Tradeable recipe scrolls under profFilter='mine_profs' must exclude non-alchemy scrolls
		local leakedScroll = false
		for _, u in ipairs(repOv.unlocks or {}) do
			if u.isRecipeItem and u.prof ~= "alchemy" then
				leakedScroll = true
				break
			end
		end
		check(not leakedScroll,
			"39d (CORE-052): BuildReputationOverview gates tradeable recipe scrolls under mine_profs to learned professions")

		sampleWrit.reagents = origWReag
		sampleWrit.numMade = origWNumMade
		sampleWrit.qty = origWQty
		sampleWrit.spellID = origWSpell
		db.liveRecipeReagents = savedLiveReag39
		db.writOwnedOnly = savedWritOwned39
		db.writStatusFilter = savedWritStatus39
	end

	-- 39e (CORE-062): GetItemLiveSupply uses extractTimestamps recency (Saved AH reachable; stale absent != live Not listed)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "Normal-Horde", "1")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Normal-Horde", string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1}]],
		refTs39 - 100000
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "Normal-Horde",
		"259070:" .. encB32(5000) .. "," .. encB32(5000) .. "," .. encB32(5000) .. "," .. encB32(25) .. "," .. encB32(10) .. ",0")
	db.ahPrices = {
		["Normal-Horde"] = {
			-- Stale (>1800s) non-absent scan without snapshot -> "Saved AH"
			[259071] = { price = 1500, qty = 12, at = refTs39 - 5000, absent = false },
			-- Stale (>1800s) absent scan newer than snapshot -> must fall back to Snapshot, NOT live "Not listed"!
			[259070] = { price = 0, qty = 0, at = refTs39 - 5000, absent = true },
			-- Stale (>1800s) absent scan without snapshot -> "Saved AH", NOT live "Not listed"
			[259072] = { price = 0, qty = 0, at = refTs39 - 5000, absent = true },
		},
	}
	ns.InvalidatePriceCache()
	local lsSaved = ns.Pricing.GetItemLiveSupply(259071, "Normal-Horde")
	check(lsSaved and lsSaved.source == "Saved AH" and lsSaved.qty == 12,
		"39e (CORE-062): Stale live scan reports 'Saved AH' instead of 'Live AH' (got " .. tostring(lsSaved and lsSaved.source) .. ")")
	local lsStaleAbsSnap = ns.Pricing.GetItemLiveSupply(259070, "Normal-Horde")
	check(lsStaleAbsSnap and lsStaleAbsSnap.source == "Snapshot" and lsStaleAbsSnap.qty == 25 and lsStaleAbsSnap.isAbsent == false,
		"39e (CORE-062): Stale absent scan falls back to Snapshot instead of false 'Not listed'")
	local lsStaleAbsNoSnap = ns.Pricing.GetItemLiveSupply(259072, "Normal-Horde")
	check(lsStaleAbsNoSnap and lsStaleAbsNoSnap.source == "Saved AH" and lsStaleAbsNoSnap.isAbsent == true,
		"39e (CORE-062): Stale absent scan without snapshot reports 'Saved AH' instead of live 'Not listed'")

	-- 39f (CORE-063): HeatStrip24h overlay (avgAuctions, cvPct, phantom bestBuy, nil init),
	--                 Heatmap overlay (avgAuctions scaling, is24hFallback totalSamples & bestBuy flags, sample-weighted cvPct)
	local baseHeatTs = refTs39 - 7200
	local liveHeatTs = refTs39 - 60 -- UTC hour/dow resolved deterministically under tz="utc"
	local liveDow, liveHr = ns.Pricing.ResolveDowHour(liveHeatTs, { tz = "utc" })
	local otherHr = (liveHr + 2) % 24
	local h24Arr1 = {}
	local h24Arr2 = {}
	for h = 0, 23 do
		if h == liveHr then
			h24Arr1[h + 1] = encB32(80000) -- former bestBuy hour -> will be overwritten to 140000!
			h24Arr2[h + 1] = encB32(90000)
		elseif h == otherHr then
			h24Arr1[h + 1] = encB32(85000)
			h24Arr2[h + 1] = encB32(90000)
		else
			h24Arr1[h + 1] = encB32(100000)
			h24Arr2[h + 1] = encB32(90000)
		end
	end
	local bbSlot1 = (liveDow - 1) * 24 + liveHr
	local bsSlot1 = ((liveDow % 7)) * 24 + ((liveHr + 4) % 24)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "Normal-Horde", "1")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", "Normal-Horde", string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=4,heatmapCount=4,tz="utc"}]],
		baseHeatTs
	))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT24", "Normal-Horde", table.concat({
		-- 259080: has header bestBuy at liveHr (80000), avgQty=100, avgAuctions=25, totalSamples=48
		"259080:" .. table.concat({ encB32(100000), encB32(98000), encB32(100), "5", encB32(48), tostring(bbSlot1), encB32(80000), tostring(bsSlot1), encB32(100000), encB32(25) }, ",")
			.. "|" .. table.concat(h24Arr1, ","),
		-- 259081: nil bestBuy/bestSell (-1) + flat 90000
		"259081:" .. table.concat({ encB32(90000), encB32(90000), encB32(50), "0", encB32(30), "-1", "0", "-1", "0", encB32(50) }, ",")
			.. "|" .. table.concat(h24Arr2, ","),
	}, ";"))
	-- 259082: unstacked 7x24 cell (avgQty=50, avgAuctions=50) + stacked 7x24 item 259083 (avgQty=100, avgAuctions=20)
	-- 259084: 30-sample cell at 100000 + 1-sample live overlay at 200000 (weighted cvPct == 17, not unweighted 66!)
	local slotLive = (liveDow - 1) * 24 + liveHr
	local slotOther = (liveDow - 1) * 24 + otherHr
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", "Normal-Horde", table.concat({
		"259082:" .. tostring(slotLive) .. "=" .. table.concat({ encB32(10000), encB32(9500), encB32(50), "2", encB32(50) }, ","),
		"259083:" .. tostring(slotLive) .. "=" .. table.concat({ encB32(10000), encB32(9500), encB32(100), "2", encB32(20) }, ","),
		"259084:" .. tostring(slotOther) .. "=" .. table.concat({ encB32(100000), encB32(100000), encB32(40), encB32(30), encB32(40) }, ","),
	}, ";"))
	db.ahPrices = {
		["Normal-Horde"] = {
			[259080] = { price = 140000, qty = 80, at = liveHeatTs, absent = false },
			[259081] = { price = 60000, qty = 30, at = liveHeatTs, absent = false },
			[259082] = { price = 12000, qty = 80, at = liveHeatTs, absent = false },
			[259083] = { price = 12000, qty = 250, at = liveHeatTs, absent = false },
			[259084] = { price = 200000, qty = 10, at = liveHeatTs, absent = false },
		},
	}
	ns.InvalidatePriceCache()

	local st80 = ns.Pricing.GetItemHeatStrip24h(259080, "Normal-Horde")
	check(st80 and st80.hasLiveOverlay == true and st80.avgAuctions == 25,
		"39f (CORE-063): GetItemHeatStrip24h preserves avgAuctions on live overlay")
	check(st80.bestBuy and st80.bestBuy.price == 85000 and st80.bestBuy.hour == otherHr,
		"39f (CORE-063): GetItemHeatStrip24h drops phantom overwritten bestBuy (80000 -> 85000, got "
			.. tostring(st80.bestBuy and st80.bestBuy.price) .. ")")
	check(st80.bestSell and st80.bestSell.price == 140000 and st80.bestSell.hour == liveHr and st80.bestSell.dow == liveDow,
		"39f (CORE-063): GetItemHeatStrip24h updates bestSell to live overlay hour")
	check(st80.cvPct ~= 5 and st80.cvPct > 5,
		"39f (CORE-063): GetItemHeatStrip24h recomputes cvPct from hourlyCopy (got " .. tostring(st80.cvPct) .. ")")

	local st81 = ns.Pricing.GetItemHeatStrip24h(259081, "Normal-Horde")
	check(st81 and st81.bestBuy ~= nil and st81.bestBuy.price == 60000 and st81.bestBuy.dow == liveDow
		and st81.bestSell ~= nil and st81.bestSell.price == 90000 and st81.bestSell.isSyntheticDow == true,
		"39f (CORE-063): GetItemHeatStrip24h initializes nil bestBuy/bestSell on live overlay")

	local hm80 = ns.Pricing.GetItemHeatmap(259080, "Normal-Horde")
	check(hm80 and hm80.is24hFallback == true and hm80.overall.totalSamples == 49,
		"39f (CORE-063): is24hFallback live overlay preserves strip.totalSamples + liveCount (49, got "
			.. tostring(hm80 and hm80.overall and hm80.overall.totalSamples) .. ")")
	check(hm80.bestBuy and hm80.bestBuy.isSyntheticDow == true and hm80.bestBuy.hasDow == false,
		"39f (CORE-063): is24hFallback synthetic bestBuy is flagged isSyntheticDow=true, hasDow=false")
	check(hm80.bestSell and hm80.bestSell.dow == liveDow and hm80.bestSell.hour == liveHr
		and hm80.bestSell.isSyntheticDow == false and hm80.bestSell.hasDow == true,
		"39f (CORE-063): is24hFallback live-winning bestSell preserves real weekday with isSyntheticDow=false")

	local hm82 = ns.Pricing.GetItemHeatmap(259082, "Normal-Horde")
	check(hm82 and hm82.overall and hm82.overall.isStacked == false
		and hm82.cells[liveDow][liveHr].avgQty == 60 and hm82.cells[liveDow][liveHr].avgAuctions == 60,
		"39f (CORE-063): Unstacked cell live overlay updates avgAuctions == avgQty without flipping isStacked")
	local hm83 = ns.Pricing.GetItemHeatmap(259083, "Normal-Horde")
	check(hm83 and hm83.overall and hm83.overall.isStacked == true
		and hm83.cells[liveDow][liveHr].avgQty == 150 and hm83.cells[liveDow][liveHr].avgAuctions == 30,
		"39f (CORE-063): Stacked cell live overlay scales avgAuctions proportionally (20 -> 30, got "
			.. tostring(hm83 and hm83.cells[liveDow][liveHr].avgAuctions) .. ")")

	local hm84 = ns.Pricing.GetItemHeatmap(259084, "Normal-Horde")
	check(hm84 and hm84.overall and hm84.overall.cvPct == 17,
		"39f (CORE-063): finalizeHeatmapGrid computes sample-weighted variance (30@100k + 1@200k -> cvPct=17, got "
			.. tostring(hm84 and hm84.overall and hm84.overall.cvPct) .. ")")

	-- 39g (CORE-080): BuildCrateRows & BuildWritRows apply needle search BEFORE bestOverallRow/bestWritRow/KPIs;
	--                 FormatMoneyCompact non-themed fallback checks rounded val > 0 for sign/color.
	do
		local cCrate = ns.CRATES and ns.CRATES[1]
		if cCrate and cCrate.bundles and #cCrate.bundles >= 2 then
			local bCheap = cCrate.bundles[1]
			local bExp = cCrate.bundles[2]
			local cheapName = ns.ItemName(bCheap.itemID, bCheap.name)
			local expName = ns.ItemName(bExp.itemID, bExp.name)
			if cheapName:lower() ~= expName:lower() then
				local savedP = db.ahPrices
				db.ahPrices = {
					["Normal-Horde"] = {
						[cCrate.itemID] = { price = 1000, qty = 5, at = nowTs },
						[bCheap.itemID] = { price = 10, qty = 20, at = nowTs },
						[bExp.itemID] = { price = 5000, qty = 20, at = nowTs },
					},
				}
				ns.InvalidatePriceCache()
				local rows80, best80, priced80, total80 = ns.BuildCrateRows({
					search = expName,
					bestOnly = true,
					crateMode = "buy",
					profFilter = "all",
					unlockFilter = "all",
				})
				check(#rows80 >= 1 and best80 ~= nil and best80.reagentID == bExp.itemID,
					"39g (CORE-080): BuildCrateRows bestOnly+search keeps matching bundle and sets bestOverallRow to matching row")
				check(total80 == #rows80 and priced80 <= total80,
					"39g (CORE-080): BuildCrateRows totalCombos/pricedCount reflect search-filtered rows only (total="
						.. tostring(total80) .. ", rows=" .. tostring(#rows80) .. ")")
				db.ahPrices = savedP
				ns.InvalidatePriceCache()
			end
		end

		local w1 = ns.WRITS and ns.WRITS[1]
		local w2 = ns.WRITS and ns.WRITS[2]
		if w1 and w2 then
			local w2Name = ns.ItemName(w2.itemID, w2.name)
			local savedP = db.ahPrices
			db.ahPrices = {
				["Normal-Horde"] = {
					[w1.itemID] = { price = 100, qty = 5, at = nowTs },
					[w1.requiredItemID] = { price = 10, qty = 50, at = nowTs },
					[w2.itemID] = { price = 9000, qty = 5, at = nowTs },
					[w2.requiredItemID] = { price = 500, qty = 50, at = nowTs },
				},
			}
			ns.InvalidatePriceCache()
			local wRows80, wBest80, wPriced80, wTotal80 = ns.BuildWritRows({
				search = w2Name,
				writMode = "buy",
				profFilter = "all",
				unlockFilter = "all",
				statusFilter = "all",
				ownedOnly = false,
			})
			check(#wRows80 == 1 and wBest80 ~= nil and wBest80.writID == w2.itemID,
				"39g (CORE-080): BuildWritRows sets bestWritRow strictly from search-matched writs")
			check(wTotal80 == 1 and wPriced80 == 1,
				"39g (CORE-080): BuildWritRows totalWrits/pricedCount reflect search-matched writs only")
			db.ahPrices = savedP
			ns.InvalidatePriceCache()
		end

		-- FormatMoneyCompact non-themed fallback sign/color after rounding val > 0
		local savedTheme80 = ns.Theme
		ns.Theme = nil
		local negZero = ns.FormatMoneyCompact(-0.4, true)
		local posZero = ns.FormatMoneyCompact(0.4, true)
		local negCostZero = ns.FormatMoneyCompact(-0.4, false)
		local negCostOne = ns.FormatMoneyCompact(-1, false)
		local negSignOne = ns.FormatMoneyCompact(-1, true)
		ns.Theme = savedTheme80
		check(negZero:sub(1, 1) ~= "-" and not negZero:find("|cff", 1, true),
			"39g (CORE-080): FormatMoneyCompact fallback formats -0.4 without minus or color tag (got " .. tostring(negZero) .. ")")
		check(posZero:sub(1, 1) ~= "+" and not posZero:find("|cff", 1, true),
			"39g (CORE-080): FormatMoneyCompact fallback formats +0.4 without plus or color tag (got " .. tostring(posZero) .. ")")
		check(negCostZero:sub(1, 1) ~= "-" and not negCostZero:find("|cff", 1, true),
			"39g (CORE-080): FormatMoneyCompact fallback formats -0.4 cost without minus or green tag")
		check(negCostOne:find("|cff33ff33-", 1, true) ~= nil,
			"39g (CORE-080): FormatMoneyCompact fallback preserves green |cff33ff33 on negative cost -1")
		check(negSignOne:find("|cffff5555-", 1, true) ~= nil,
			"39g (CORE-080): FormatMoneyCompact fallback colors signed -1 red |cffff5555")
	end

	-- Restore section 39 state
	ns.snapshotRaw = savedRaw39
	ns.snapshotParsed = savedParsed39
	ns.snapshotHeatmapCache = savedHeat39
	nowTs = savedNow39
	db.ahPrices = savedAhPrices39
	db.ahSnapshots = savedAhSnaps39
	db.ahHistory = savedAhHist39
	db.ahDaily = savedAhDaily39
	ns.ahPrices = savedNsAh39
	db.liveVendorBuy = savedLiveVendor39
	db.liveVendorBuyGlobal = savedLiveVendorGlob39
	db.liveRecipeReagents = savedLiveReag39
	db.learnedSchematics = savedLearnedSch39
	db.writOwnedOnly = savedWritOwned39
	db.writStatusFilter = savedWritStatus39
	db.applyAHCut = savedApplyCut39
	db.vendorHonoredDiscount = savedHonored39
	db.barteringOverride = savedBarter39
	ns.GetDynamicAuctionCut = savedDynCut39
	ns.GetVendorSellPrice = savedGetVendorSell39
	ns.Analytics = savedAnalytics39
	ns.InvalidatePriceCache()
end

-- Restore globals/state
_G.TSM_API = origTSM
_G.Auctionator = origAuctionator
_G.AucAdvanced = origAucAdvanced
_G.time = origTime
db.priceSource = origPriceSource
db.enableLegacyPriceAddons = origEnableLegacy
db.economy = origEconomy
db.ahPrices = origAhPrices
db.econSnapshots = origEconSnapshots
db.ahLots = origAhLots
db.ahSnapshots = origAhSnapshots
db.ahDaily = origAhDaily
db.ahHistory = origAhHistory
db.tsmLastUpdate = origTsmLastUpdate
ns.tsmSyncedEconomies = origTsmSynced
ns.InvalidateEconomyDetectCache()
ns.InvalidatePriceCache()

print("PASS: snapshot_pricing (" .. n .. " assertions)")
