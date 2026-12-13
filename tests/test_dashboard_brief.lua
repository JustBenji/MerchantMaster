-- Verification suite for Feature F: Morning Brief Dashboard + Hourly Wealth + 1440p Support
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, _, hostEnv = dofile(testsDir .. "host_fixture.lua")
local check = hostEnv.check
local addonDir = hostEnv.addonDir

-- Load UI_DashboardBrief.lua cleanly whether or not TOC already includes it
if not ns.DashboardBrief then
    local chunk, err = loadfile(addonDir .. "UI_DashboardBrief.lua")
    assert(chunk, "load UI_DashboardBrief.lua failed: " .. tostring(err))
    chunk("MerchantMaster", ns)
end

local Brief = ns.DashboardBrief
local Store = ns.Analytics and ns.Analytics.Store
local Model = ns.Analytics and ns.Analytics.Model
local Theme = ns.Theme
local Window = ns.Window
check(type(Brief) == "table", "ns.DashboardBrief loaded")
check(type(Store) == "table", "Analytics.Store available")
check(type(Model) == "table", "Analytics.Model available")

local ECON = "Normal-Horde"
local CHAR_MAIN = "Normal-Horde-Forever-Thrall Ironfist"
local CHAR_ALT = "Normal-Horde-Forever-Banker Bob"
local CHAR_OTHER_ECON = "PvP-Alliance-Forever-Varian Wrynn"

-- Base timestamp: noon UTC on a deterministic day
local BASE_NOW = 1794400000
local DAY_SEC = 86400
local function dayOffset(offsetDays, hourOfDay)
    local baseDayStart = math.floor(BASE_NOW / DAY_SEC) * DAY_SEC
    return baseDayStart + offsetDays * DAY_SEC + (hourOfDay or 12) * 3600
end

local function resetLedger()
    _G.MerchantMasterLedgerDB = {}
    Store.Init()
    Brief.InvalidateCache()
    if Model and Model.Invalidate then Model.Invalidate() end
end

---------------------------------------------------------------------------------------------------
-- 1. Hourly Wealth Snapshot Recording (Store.SaveSnapshot: alt carry-forward, 7d prune, migration, bytes)
---------------------------------------------------------------------------------------------------
do
    resetLedger()
    local bytesEmpty = Store.EstimateBytes()
    local tDay0 = dayOffset(0, 8)
    local d0 = Store.DayKey(tDay0)

    -- Main logs in at 08:00 with 100g (1,000,000c)
    hostEnv.setFixtureNow(tDay0)
    Store.SaveSnapshot(CHAR_MAIN, d0, { gold = 600000, items = 250000, listed = 150000, econ = ECON, time = tDay0 })

    -- Alt logs in at 10:00 with 40g (400,000c) -> MUST carry forward Main's 100g!
    local tDay0H10 = dayOffset(0, 10)
    hostEnv.setFixtureNow(tDay0H10)
    Store.SaveSnapshot(CHAR_ALT, d0, { gold = 300000, items = 100000, listed = 0, econ = ECON, time = tDay0H10 })

    -- Another economy character logs in at 10:00 too
    Store.SaveSnapshot(CHAR_OTHER_ECON, d0, { gold = 900000, items = 0, listed = 0, econ = "PvP-Alliance", time = tDay0H10 })

    -- Main logs back in at 14:00 with 120g -> MUST carry forward Alt's 40g!
    local tDay0H14 = dayOffset(0, 14)
    hostEnv.setFixtureNow(tDay0H14)
    Store.SaveSnapshot(CHAR_MAIN, d0, { gold = 800000, items = 250000, listed = 150000, econ = ECON, time = tDay0H14 })

    local h10Key = string.format("%02d", tonumber(os.date("%H", tDay0H10)) or 10)
    local h14Key = string.format("%02d", tonumber(os.date("%H", tDay0H14)) or 14)
    local e10Key = (Store.IntradayPointKey and Store.IntradayPointKey(tDay0H10)) or tostring(math.floor(tDay0H10 / 3600) * 3600)
    local e14Key = (Store.IntradayPointKey and Store.IntradayPointKey(tDay0H14)) or tostring(math.floor(tDay0H14 / 3600) * 3600)
    local intraday = Store.IntradaySnaps()
    check(type(intraday[d0]) == "table" and type(intraday[d0].points) == "table", "intradaySnaps day bucket created")
    local pt10 = intraday[d0].points[e10Key] or intraday[d0].points[h10Key]
    check(type(pt10) == "table" and type(pt10.chars) == "table", "hour 10 intraday point recorded")
    check(pt10.chars[CHAR_ALT] and pt10.chars[CHAR_ALT].gold == 300000, "alt snapshot saved in intraday point")
    check(pt10.chars[CHAR_MAIN] and pt10.chars[CHAR_MAIN].gold == 600000, "main carried forward when alt logs in")
    local pt14 = intraday[d0].points[e14Key] or intraday[d0].points[h14Key]
    check(pt14 and pt14.chars[CHAR_MAIN] and pt14.chars[CHAR_MAIN].gold == 800000, "main updated at hour 14")
    check(pt14 and pt14.chars[CHAR_ALT] and pt14.chars[CHAR_ALT].gold == 300000, "alt carried forward at hour 14")

    -- EstimateBytes includes intradaySnaps
    local bytesWithIntraday = Store.EstimateBytes()
    check(bytesWithIntraday > bytesEmpty + 200, "EstimateBytes accounts for intradaySnaps")

    -- Hourly wealth locks past recorded hours to frozen DB.intradaySnaps when >= 2 points exist
    check(Brief.ComputeWealthSeries == Brief.BuildWealthChartSeries, "Brief.ComputeWealthSeries alias exposed")
    local wHourly = Brief.BuildWealthChartSeries("hourly", "24h", ECON, nil, tDay0H14)
    check(wHourly.mode == "hourly" and wHourly.usedFallback == false
        and wHourly.isLedgerDerived == false and wHourly.usedIntradaySnaps == true,
        "hourly series uses frozen intradaySnaps when >= 2 recorded points exist")
    check(#wHourly.points == 24, "hourly wealth always emits all 24 rolling hourly points (got " .. tostring(#wHourly.points) .. ")")
    check(wHourly.latestTotal == 1600000, "latestTotal = 160g (Main 120g + Alt 40g, excluding PvP-Alliance)")
    check(wHourly.points[24].value == 1600000, "slot 24 pinned to latestTotal (160g)")
    check(wHourly.points[1].value == 1000000, "with zero ledger deltas, slot 1 anchors back to earliest frozen snap (100g)")
    check(wHourly.change24h == 600000, "change24h reflects 160g - 100g = +60g from earliest frozen hour")
    check(wHourly.points[20].value == 1400000 and wHourly.points[20].isSnapshot == true,
        "hour 10 slot locked to 140g frozen snapshot")
    check(wHourly.points[18].value == 1000000 and wHourly.points[18].isSnapshot == true,
        "hour 08 slot locked to 100g frozen snapshot")
    check(wHourly.points[19].value == 1000000 and wHourly.points[19].isSnapshot == false,
        "quiet gap hour 09 carries forward frozen 100g")

    -- 7-day pruning: save 10 distinct days -> only newest 7 survive
    for dIdx = 1, 9 do
        local ts = dayOffset(dIdx, 12)
        local dk = Store.DayKey(ts)
        hostEnv.setFixtureNow(ts)
        Store.SaveSnapshot(CHAR_MAIN, dk, { gold = 800000 + dIdx * 10000, items = 250000, listed = 150000, econ = ECON, time = ts })
    end
    local countDays = 0
    for _ in pairs(Store.IntradaySnaps()) do countDays = countDays + 1 end
    check(countDays == 7, "intradaySnaps pruned to newest 7 days (got " .. tostring(countDays) .. ")")
    check(Store.IntradaySnaps()[d0] == nil, "oldest day pruned from intradaySnaps")

    -- MigrateForeverSurnames migrates char keys inside DB.intradaySnaps
    local singleKey = "Normal-Horde-Forever-Thrall"
    local twoWordKey = "Normal-Horde-Forever-Thrall Ironfist"
    local latestTs = dayOffset(9, 12)
    local latestDay = Store.DayKey(latestTs)
    local latestHr = string.format("%02d", tonumber(os.date("%H", latestTs)) or 12)
    local latestEpoch = (Store.IntradayPointKey and Store.IntradayPointKey(latestTs)) or tostring(math.floor(latestTs / 3600) * 3600)
    local latestPts = Store.db.intradaySnaps[latestDay].points
    local latestPt = latestPts[latestEpoch] or latestPts[latestHr]
    check(type(latestPt) == "table" and type(latestPt.chars) == "table", "latest intraday point exists for MigrateForeverSurnames")
    latestPt.chars[singleKey] = { gold = 50000, items = 0, listed = 0, econ = ECON }
    latestPt.chars[twoWordKey] = nil
    Store.MigrateForeverSurnames({ [twoWordKey] = { name = "Thrall Ironfist" } }, twoWordKey)
    check(latestPt.chars[singleKey] == nil, "old single-word key removed from intradaySnaps")
    check(latestPt.chars[twoWordKey] ~= nil
        and latestPt.chars[twoWordKey].gold == 50000,
        "intradaySnaps migrated to two-word Forever key")
end

---------------------------------------------------------------------------------------------------
-- 2. 24-Slot Ledger-Derived Hourly Wealth (Mid-Day + 00:30 Midnight + Asset Swaps) vs Daily Mode
---------------------------------------------------------------------------------------------------
do
    resetLedger()
    local function localTime(y, m, d, hr, mn)
        return os.time({ year = y, month = m, day = d, hour = hr, min = mn or 0, sec = 0 })
    end

    -- 2a. Mid-day (15:30): verify asset swaps (AH_BUY/CRAFT/DISENCHANT_BROKEN/AH_POST) = 0 delta
    -- while AH_SELL profit, AH_EXPIRE depLost, QUEST_MONEY, and POSTAGE shift hourly wealth accurately
    local tMid = localTime(2026, 11, 12, 15, 30)
    hostEnv.setFixtureNow(tMid)

    -- +12,000c (+1g 20s) quest gold at 10:10 (slot 19)
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "QUEST_MONEY", itemID = 0, qty = 1, total = 12000, time = localTime(2026, 11, 12, 10, 10) })
    -- +30,000c (+3g) AH_SELL net profit (gross 52632 - fee 2632 - cogs 20000) at 11:15 (slot 20)
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 5, total = 50000, cogs = 20000, time = localTime(2026, 11, 12, 11, 15), extra = { gross = 52632, fee = 2632, name = "Thick Leather" } })
    -- Balance-sheet asset swaps at 12:00..12:45 (slot 21) -> MUST leave wealth delta == 0!
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_BUY", itemID = 4304, qty = 20, total = -80000, time = localTime(2026, 11, 12, 12, 5), extra = { name = "Thick Leather" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "CRAFT", itemID = 10504, qty = 1, total = 0, cogs = 40000, time = localTime(2026, 11, 12, 12, 25), extra = { spellID = 12717, name = "Green Lens" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "DISENCHANT_BROKEN", itemID = 10504, qty = 1, total = 0, cogs = 10000, time = localTime(2026, 11, 12, 12, 40), extra = { estValue = 20000, nonCash = true, name = "Green Lens" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "DISENCHANT_RECEIVE", itemID = 11178, qty = 1, total = 0, time = localTime(2026, 11, 12, 12, 41), extra = { allocBasis = 10000, srcItemID = 10504, srcName = "Green Lens", nonCash = true } })
    -- AH_POST (-1500c deposit, 0 wealth delta) at 13:05, then AH_EXPIRE (-1500c depLost) at 13:30 (slot 22)
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_POST", itemID = 4304, qty = 1, unit = 10000, total = -1500, time = localTime(2026, 11, 12, 13, 5), extra = { auctionID = 7771, name = "Thick Leather" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_EXPIRE", itemID = 4304, qty = 1, unit = 10000, total = 0, time = localTime(2026, 11, 12, 13, 30), extra = { auctionID = 7771, name = "Thick Leather" } })
    -- +100,000c (+10g) AH_SELL net profit (gross 157895 - fee 7895 - cogs 50000) at 14:20 (slot 23)
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 10504, qty = 1, total = 150000, cogs = 50000, time = localTime(2026, 11, 12, 14, 20), extra = { gross = 157895, fee = 7895, name = "Green Lens" } })
    -- -500c (-5s) postage at 15:05 (slot 24)
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "POSTAGE", itemID = 0, qty = 0, total = -500, time = localTime(2026, 11, 12, 15, 5) })
    -- Different economy noise at 14:15 -> MUST be ignored!
    Store.Append({ char = CHAR_OTHER_ECON, econ = "PvP-Alliance", type = "AH_SELL", itemID = 10504, qty = 1, total = 900000, cogs = 0, time = localTime(2026, 11, 12, 14, 15), extra = { gross = 947368, fee = 47368, name = "Green Lens" } })

    local portfolio1 = { series = {}, latestTotal = 500000, latestGold = 500000, latestItems = 0, latestListed = 0 }
    local midSeries = Brief.BuildWealthChartSeries("auto", "7d", ECON, portfolio1, tMid)
    check(midSeries.mode == "hourly" and midSeries.isLedgerDerived == true, "auto selects ledger-derived hourly when < 2 daily snapshots")
    check(#midSeries.points == 24, "mid-day hourly series emits all 24 rolling hourly slots (got " .. tostring(#midSeries.points) .. ")")
    for idx = 1, 24 do
        check(midSeries.points[idx].isLedgerDerived == true, "mid-day slot " .. idx .. " marked isLedgerDerived")
        if idx > 1 then
            check(midSeries.points[idx].sortKey - midSeries.points[idx - 1].sortKey == 3600, "hourly slots step by exact 3600s")
        end
    end
    check(midSeries.points[24].label == "15:00" and midSeries.points[24].value == 500000 and midSeries.points[24].delta == -500,
        "slot 24 (15:00) pinned to 50g with -5s postage delta (got val=" .. tostring(midSeries.points[24].value) .. ", d=" .. tostring(midSeries.points[24].delta) .. ")")
    check(midSeries.points[23].label == "14:00" and midSeries.points[23].value == 500500 and midSeries.points[23].delta == 100000,
        "slot 23 (14:00) = 50g 5s with +10g AH_SELL profit delta")
    check(midSeries.points[22].label == "13:00" and midSeries.points[22].value == 400500 and midSeries.points[22].delta == -1500,
        "slot 22 (13:00) = 40g 5s with -15s AH_EXPIRE depLost delta")
    check(midSeries.points[21].label == "12:00" and midSeries.points[21].value == 402000 and midSeries.points[21].delta == 0,
        "slot 21 (12:00) has 0 delta across AH_BUY, CRAFT, DISENCHANT_BROKEN, and DISENCHANT_RECEIVE")
    check(midSeries.points[20].label == "11:00" and midSeries.points[20].value == 402000 and midSeries.points[20].delta == 30000,
        "slot 20 (11:00) records +3g AH_SELL profit delta")
    check(midSeries.points[19].label == "10:00" and midSeries.points[19].value == 372000 and midSeries.points[19].delta == 12000,
        "slot 19 (10:00) records +1g 20s QUEST_MONEY delta")
    check(midSeries.points[1].value == 360000,
        "slot 1 removes +14g net 24h deltas -> 36g start (got " .. tostring(midSeries.points[1].value) .. ")")
    check(midSeries.change24h == midSeries.points[24].value - midSeries.points[1].value and midSeries.change24h == 140000,
        "change24h equals exact wealth[24] - wealth[1] (+14g)")

    -- 2b. Right after midnight (00:30): MUST emit all 24 rolling hours spanning yesterday 01:00 .. today 00:00
    resetLedger()
    local tMidnight = localTime(2026, 11, 12, 0, 30)
    hostEnv.setFixtureNow(tMidnight)
    -- Outside 24h rolling window (yesterday 00:15 < yesterday 01:00) -> MUST be excluded!
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "QUEST_MONEY", itemID = 0, qty = 1, total = 999999, time = localTime(2026, 11, 11, 0, 15) })
    -- Yesterday 14:20 (slot 14): AH_SELL profit +60,000c
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 10504, qty = 1, total = 90000, cogs = 30000, time = localTime(2026, 11, 11, 14, 20), extra = { gross = 94737, fee = 4737, name = "Green Lens" } })
    -- Yesterday 23:15 (slot 23): REPAIR -5,000c
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "REPAIR", itemID = 0, qty = 0, total = -5000, time = localTime(2026, 11, 11, 23, 15) })
    -- Today 00:10 (slot 24): QUEST_MONEY +15,000c
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "QUEST_MONEY", itemID = 0, qty = 1, total = 15000, time = localTime(2026, 11, 12, 0, 10) })
    -- Yesterday 16:00 (slot 16): WRIT_TURNIN total 8,000c - cogs 3,000c = +5,000c
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "WRIT_TURNIN", itemID = 248701, qty = 1, total = 8000, cogs = 3000, time = localTime(2026, 11, 11, 16, 0) })
    -- Yesterday 18:00 (slot 18): AH_POST (-1,000c, 0 delta) + AH_CANCEL (-1,000c depLost)
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_POST", itemID = 4304, qty = 1, unit = 5000, total = -1000, time = localTime(2026, 11, 11, 18, 0), extra = { auctionID = 8881, name = "Thick Leather" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_CANCEL", itemID = 4304, qty = 1, unit = 5000, total = 0, time = localTime(2026, 11, 11, 18, 20), extra = { auctionID = 8881, name = "Thick Leather" } })
    -- Untimestamped (time == 0) row on todayKey -> maps into slot 24 (+2,000c ADJUST)
    local todayBucket = Store.db.days[Store.DayKey(tMidnight)]
    todayBucket.r[#todayBucket.r + 1] = { char = CHAR_MAIN, econ = ECON, type = "ADJUST", itemID = 0, qty = 1, total = 2000, time = 0, extra = {} }

    local midnightSeries = Brief.ComputeWealthSeries("hourly", "24h", ECON, portfolio1, tMidnight)
    check(midnightSeries.mode == "hourly" and midnightSeries.isLedgerDerived == true, "00:30 midnight hourly series is ledger-derived")
    check(#midnightSeries.points == 24, "00:30 right after midnight emits all 24 hourly points (no 2-point stub; got " .. tostring(#midnightSeries.points) .. ")")
    check(midnightSeries.points[1].label == "01:00" and midnightSeries.points[24].label == "00:00",
        "00:30 rolling window spans yesterday 01:00 .. today 00:00 (got " .. tostring(midnightSeries.points[1].label) .. " .. " .. tostring(midnightSeries.points[24].label) .. ")")
    check(midnightSeries.points[24].value == 500000 and midnightSeries.points[24].delta == 17000, "00:00 slot pinned to 50g with +1g 50s quest + 20s untimestamped ADJUST")
    check(midnightSeries.points[23].value == 483000 and midnightSeries.points[23].delta == -5000, "23:00 slot = 48g 30s with -50s repair delta")
    check(midnightSeries.points[22].value == 488000, "22:00 slot = 48g 80s before 23:00 repair")
    check(midnightSeries.points[18].value == 488000 and midnightSeries.points[18].delta == -1000, "18:00 slot records -10s AH_CANCEL depLost")
    check(midnightSeries.points[16].value == 489000 and midnightSeries.points[16].delta == 5000, "16:00 slot records +50s WRIT_TURNIN net (total - cogs)")
    check(midnightSeries.points[14].value == 484000 and midnightSeries.points[14].delta == 60000, "14:00 slot records +6g AH_SELL profit")
    check(midnightSeries.points[13].value == 424000 and midnightSeries.points[1].value == 424000, "pre-14:00 slots = 42g 40s (yesterday 00:15 noise excluded)")
    check(midnightSeries.change24h == midnightSeries.points[24].value - midnightSeries.points[1].value and midnightSeries.change24h == 76000,
        "00:30 change24h == wealth[24] - wealth[1] (+7g 60s)")

    -- 2c. Multi-day portfolio -> auto selects daily for 7d, hourly (24 slots) for 24h, Daily click stays daily
    local portfolioMulti = {
        series = {
            { day = "2026-11-10", total = 400000, gold = 300000, items = 50000, listed = 50000 },
            { day = "2026-11-11", total = 460000, gold = 340000, items = 60000, listed = 60000 },
            { day = "2026-11-12", total = 500000, gold = 350000, items = 80000, listed = 70000 },
        },
        latestTotal = 500000, latestGold = 350000, latestItems = 80000, latestListed = 70000,
    }
    local dailySeries = Brief.BuildWealthChartSeries("auto", "7d", ECON, portfolioMulti, tMid)
    check(dailySeries.mode == "daily", "auto selects daily when >= 2 daily snapshots and range=7d")
    check(#dailySeries.points == 3 and dailySeries.points[3].value == 500000, "daily series maps explicit .value fields")
    check(dailySeries.change24h == 40000, "daily 24h change = 50g - 46g = +4g")

    local explicitDaily = Brief.BuildWealthChartSeries("daily", "7d", ECON, portfolioMulti, tMid)
    check(explicitDaily.mode == "daily" and #explicitDaily.points == 3, "explicit daily mode stays intact when >= 2 snapshots exist")

    local auto24h = Brief.BuildWealthChartSeries("auto", "24h", ECON, portfolioMulti, tMid)
    check(auto24h.mode == "hourly" and #auto24h.points == 24 and auto24h.isLedgerDerived == true,
        "auto selects 24-slot ledger-derived hourly when range=24h even with multi-day snapshots")
end

---------------------------------------------------------------------------------------------------
-- 3. Strict AH_SELL-Only Profit (Excludes TRADE_SELL Arcanite CD, COD_SELL, VENDOR_SELL, CRAFT)
---------------------------------------------------------------------------------------------------
do
    resetLedger()
    local tNow = dayOffset(0, 16)
    hostEnv.setFixtureNow(tNow)

    -- Today AH_SELL: +30,000c (+3g) and +20,000c (+2g) => todayProfit = 50,000c (2 sales)
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 10504, qty = 1, total = 50000, cogs = 20000, time = dayOffset(0, 10), extra = { gross = 52632, fee = 2632, name = "Green Lens" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 10, total = 30000, cogs = 10000, time = dayOffset(0, 14), extra = { gross = 31579, fee = 1579, name = "Thick Leather" } })

    -- Today NON-AH noise: HUGE Arcanite CD TRADE_SELL (+500,000c!), COD_SELL (+200,000c), VENDOR_SELL (+80,000c), CRAFT
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "TRADE_SELL", itemID = 12360, qty = 1, total = 500000, cogs = 0, time = dayOffset(0, 15), extra = { name = "Arcanite Bar" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "COD_SELL", itemID = 12360, qty = 1, total = 200000, cogs = 0, time = dayOffset(0, 15), extra = { name = "Arcanite Bar" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "VENDOR_SELL", itemID = 4304, qty = 5, total = 80000, cogs = 0, time = dayOffset(0, 15), extra = { name = "Thick Leather" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "CRAFT", itemID = 10504, qty = 1, total = 0, cogs = 20000, time = dayOffset(0, 9), extra = { spellID = 12717, name = "Green Lens" } })

    -- Yesterday AH_SELL: +70,000c (+7g) plus a TRADE_SELL that must be ignored
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 10504, qty = 1, total = 100000, cogs = 30000, time = dayOffset(-1, 13), extra = { gross = 105263, fee = 5263, name = "Green Lens" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "TRADE_SELL", itemID = 12360, qty = 1, total = 900000, cogs = 0, time = dayOffset(-1, 14), extra = { name = "Arcanite Bar" } })

    -- Completed days -2..-7: put +70,000c on day -3 and +140,000c on day -5
    -- Sum across 7 completed days [-7..-1] = 70000 + 70000 + 140000 = 280000 => avg7d = 40,000c
    -- Yesterday (70,000c) vs avg7d (40,000c) = +75.0%
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 10, total = 90000, cogs = 20000, time = dayOffset(-3, 12), extra = { gross = 94737, fee = 4737, name = "Thick Leather" } })
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 10504, qty = 2, total = 200000, cogs = 60000, time = dayOffset(-5, 12), extra = { gross = 210526, fee = 10526, name = "Green Lens" } })

    local sum7 = Brief.ComputeAHSalesSummary(ECON, "7d", tNow)
    check(sum7.todayProfit == 50000, "todayProfit is strictly AH_SELL (expected 50000, got " .. tostring(sum7.todayProfit) .. ")")
    check(sum7.todaySalesCount == 2, "todaySalesCount is strictly AH_SELL (expected 2, got " .. tostring(sum7.todaySalesCount) .. ")")
    check(sum7.yesterdayProfit == 70000, "yesterdayProfit excludes Arcanite TRADE_SELL (expected 70000, got " .. tostring(sum7.yesterdayProfit) .. ")")
    check(sum7.avg7dCompleted == 40000, "7d completed-day avg excludes partial today (expected 40000, got " .. tostring(sum7.avg7dCompleted) .. ")")
    check(sum7.yesterdayDeltaPct and math.abs(sum7.yesterdayDeltaPct - 75.0) < 0.01, "yesterday vs 7d avg = +75.0%")
    check(#sum7.dailyBars == 7, "7d dailyBars has 7 zero-filled calendar days")
    check(#sum7.hourlyBars == 24, "24h hourlyBars has 24 hourly buckets")
    check(sum7.bestItem and sum7.bestItem.itemID == 10504 and sum7.bestItem.profit == 240000, "bestItem is Green Lens (+24g)")
    check(sum7.bestSingleSale and sum7.bestSingleSale.itemID == 10504 and sum7.bestSingleSale.profit == 140000, "bestSingleSale is Green Lens x2 (+14g), NOT Arcanite TRADE_SELL")

    -- Verify zero TRADE_SELL rows leak into recentSales
    for _, sale in ipairs(sum7.recentSales) do
        check(sale.itemID ~= 12360, "Arcanite Bar TRADE_SELL/COD_SELL strictly excluded from recentSales")
    end

    -- Zero-division guard when 7d completed avg == 0
    resetLedger()
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 1, total = 5000, cogs = 1000, time = dayOffset(0, 12), extra = { gross = 5263, fee = 263, name = "Thick Leather" } })
    local sumZero = Brief.ComputeAHSalesSummary(ECON, "7d", tNow)
    check(sumZero.avg7dCompleted == 0 and sumZero.yesterdayDeltaPct == nil, "zero 7d avg guards division by zero -> nil deltaPct")
end

---------------------------------------------------------------------------------------------------
-- 4. Reagent Price-Drop Alerts: Green Lens + Thick Leather (800c -> 600c x8 = -1600c = -16s cost)
---------------------------------------------------------------------------------------------------
do
    resetLedger()
    local tNow = dayOffset(0, 16)
    hostEnv.setFixtureNow(tNow)

    -- Register test recipe: Green Lens (spell 12717, output 10504) using Thick Leather (4304) x8,
    -- Coarse Thread (2320, vendor) x2, and Outlier Gem (99991, >10x single-sample spike) x1.
    local greenLensRec = {
        spellID = 12717,
        outputItemID = 10504,
        name = "Green Lens",
        numMade = 1,
        reagents = {
            { itemID = 4304, qty = 8 },
            { itemID = 2320, qty = 2 },
            { itemID = 99991, qty = 1 },
        },
    }
    local origBySpell = ns.RECIPES_BY_SPELL
    local origByOutput = ns.RECIPES_BY_OUTPUT
    local origGetCanon = ns.GetCanonicalItemPrice
    local origGetVendor = ns.GetVendorBuyPrice
    local origTrend7d = ns.MarketScan and ns.MarketScan.GetItemTrend7d
    local origResolveReagents = ns.ResolveRecipeReagents

    ns.RECIPES_BY_SPELL = { [12717] = greenLensRec }
    ns.RECIPES_BY_OUTPUT = { [10504] = { greenLensRec } }
    ns.ResolveRecipeReagents = function(r) return r.reagents end
    ns.GetVendorBuyPrice = function(id)
        if id == 2320 then return 10, true end -- Coarse Thread is vendor -> MUST skip!
        return nil, false
    end
    ns.GetCanonicalItemPrice = function(id, ek)
        if ek ~= ECON then return { price = nil, listed = 0, isAbsent = true } end
        if id == 4304 then return { price = 600, source = "Live AH", listed = 25, isAbsent = false } end
        if id == 2320 then return { price = 15, source = "Live AH", listed = 10, isAbsent = false } end
        if id == 99991 then return { price = 100, source = "Live AH", listed = 25, isAbsent = false } end
        return { price = nil, listed = 0, isAbsent = true }
    end
    local curUnixDay = math.floor(tNow / 86400)
    ns.MarketScan = ns.MarketScan or {}
    ns.MarketScan.GetItemTrend7d = function(id)
        if id == 4304 then
            return {
                points = {
                    { d = curUnixDay - 3, price = 800 },
                    { d = curUnixDay - 2, price = 800 },
                    { d = curUnixDay - 1, price = 800 },
                    { d = curUnixDay,     price = 600 },
                },
            }
        elseif id == 2320 then
            return { points = { { d = curUnixDay - 1, price = 100 } } } -- fake vendor drop
        elseif id == 99991 then
            return { points = { { d = curUnixDay - 1, price = 5000 } } } -- single-sample 50x spike -> reject!
        end
        return { points = {} }
    end

    -- Record user crafting Green Lens so it enters personal top crafts
    Store.Append({ char = CHAR_MAIN, econ = ECON, type = "CRAFT", itemID = 10504, qty = 2, total = 0, cogs = 0, time = dayOffset(-1, 10), extra = { spellID = 12717, name = "Green Lens" } })

    local alerts = Brief.ComputeReagentPriceDrops(ECON, tNow)
    check(#alerts == 1, "only Thick Leather triggers alert (vendor + >10x single-sample spike skipped; got " .. tostring(#alerts) .. ")")
    local a = alerts[1]
    check(a.recipeName == "Green Lens", "alert recipe is Green Lens")
    check(a.reagentID == 4304 and a.reagentQty == 8, "alert reagent is Thick Leather x8")
    check(a.baselineUnit == 800 and a.curUnit == 600, "Thick Leather baseline 800c -> 600c")
    check(math.abs(a.dropPct - (-25.0)) < 0.01, "dropPct = -25%")
    check(a.unitSaved == 200 and a.craftSaved == 1600, "unitSaved=200c, craftSaved=1600c (-16s cost)")
    check("-" .. Brief.FormatCopper(a.craftSaved, false) .. " cost" == "-16s cost", "formats exact -16s cost label")

    -----------------------------------------------------------------------------------------------
    -- 5. Full View Rendering, Virtual Scroll (60 -> 50 cap), Interactions, Layout Non-Overlap, & Skins
    -----------------------------------------------------------------------------------------------
    -- Seed 60 AH_SELL rows (plus newest DE-origin shard sale) to test 50-row cap + virtual scroll + via DE tag
    for idx = 1, 59 do
        Store.Append({
            char = CHAR_MAIN,
            econ = ECON,
            type = "AH_SELL",
            itemID = (idx == 59) and 10504 or (10000 + idx),
            qty = (idx % 3) + 1,
            total = 20000 + idx * 1000,
            cogs = 10000,
            time = dayOffset(0, 8) + idx * 120,
            extra = { gross = 21053 + idx * 1053, fee = 1053 + idx * 53, name = "Auction Item " .. tostring(idx) },
        })
    end
    Store.Append({
        char = CHAR_MAIN,
        econ = ECON,
        type = "AH_SELL",
        itemID = 11178,
        qty = 1,
        total = 19000,
        cogs = 10000,
        time = dayOffset(0, 8) + 60 * 120,
        extra = {
            gross = 20000,
            fee = 1000,
            name = "Large Radiant Shard",
            deOrigin = { srcItemID = 10504, srcName = "Green Lens", qty = 1, srcCost = 10000, share = 1.0 },
        },
    })
    Store.SaveSnapshot(CHAR_MAIN, Store.DayKey(tNow), { gold = 700000, items = 200000, listed = 100000, econ = ECON, time = tNow })

    local modeChanges, deepOpens, cartAdds = {}, {}, {}
    local hostFrame = CreateFrame("Frame", "TestBriefHost", UIParent)
    hostFrame:SetSize(1600, 642)

    local view = Brief.Create(hostFrame, {
        getEconKey = function() return ECON end,
        getPlayerName = function() return "Grommash" end,
        getFreshnessText = function() return "Live" end,
        onModeChange = function(m) modeChanges[#modeChanges + 1] = m end,
        onOpenDeepAnalysis = function(spec) deepOpens[#deepOpens + 1] = spec end,
        onAddToCart = function(id, qty, name) cartAdds[#cartAdds + 1] = { id = id, qty = qty, name = name }; return true end,
    })

    view:Refresh(true, tNow)
    check(view.greetingFs:GetText():find("Grommash", 1, true) ~= nil, "greeting banner includes player name")
    check(Brief.GetGreeting(9, "Grommash") == "Good morning, Grommash", "morning greeting at 09:00")
    check(Brief.GetGreeting(14, "Grommash") == "Good afternoon, Grommash", "afternoon greeting at 14:00")
    check(Brief.GetGreeting(21, "Grommash") == "Good evening, Grommash", "evening greeting at 21:00")

    -- Mode switcher callback
    view.modeSeg:SetActive("classic", false)
    check(modeChanges[#modeChanges] == "classic", "mode switcher calls onModeChange('classic')")
    view.modeSeg:SetActive("brief", false)
    check(modeChanges[#modeChanges] == "brief", "mode switcher calls onModeChange('brief')")

    -- Reagent alert interactions: Left-click -> Recipe, Right-click -> Reagent, Shift-click -> Cart
    local alertRow1 = view.alertsPanel.rows[1]
    check(alertRow1:IsShown() and alertRow1.saveFs:GetText() == "-16s cost", "alert row 1 displays -16s cost")
    alertRow1:GetScript("OnClick")(alertRow1, "LeftButton")
    check(deepOpens[#deepOpens].kind == "recipe" and deepOpens[#deepOpens].spellID == 12717, "alert left-click opens Recipe Deep Analysis")
    alertRow1:GetScript("OnClick")(alertRow1, "RightButton")
    check(deepOpens[#deepOpens].kind == "item" and deepOpens[#deepOpens].itemID == 4304, "alert right-click opens Reagent Deep Analysis")
    local origShift = _G.IsShiftKeyDown
    _G.IsShiftKeyDown = function() return true end
    alertRow1:GetScript("OnClick")(alertRow1, "LeftButton")
    _G.IsShiftKeyDown = origShift
    check(#cartAdds == 1 and cartAdds[1].id == 4304 and cartAdds[1].qty == 8, "alert shift-click adds Thick Leather x8 to cart")

    -- Virtual scroll pagination on Recent AH Sales (capped at 50) + via DE origin tag & tooltip
    local st = view:GetState()
    check(#st.summary.recentSales == 50, "recentSales capped at 50 entries")
    local topSale = st.summary.recentSales[1]
    check(topSale and topSale.name == "Large Radiant Shard" and type(topSale.deOrigin) == "table" and topSale.deOrigin.srcName == "Green Lens",
        "recentSales captures extra.deOrigin on AH_SELL rows")
    local salesRow1 = view.salesPanel.rows[1]
    local row1Text = salesRow1.nameFs:GetText() or ""
    check(row1Text:find("Large Radiant Shard", 1, true) ~= nil and row1Text:find("via DE: Green Lens", 1, true) ~= nil,
        "Recent AH Sales row displays muted 'via DE: Green Lens' suffix (got " .. tostring(row1Text) .. ")")
    check(salesRow1.profitFs:GetText() == "+90s", "Recent AH Sales profit remains intact alongside via DE suffix")
    salesRow1:GetScript("OnEnter")(salesRow1)
    local foundDeTip = false
    for _, ln in ipairs((_G.GameTooltip and _G.GameTooltip._lines) or {}) do
        if tostring(ln):find("Disenchanted from Green Lens", 1, true) and tostring(ln):find("Cost 1g", 1, true) then
            foundDeTip = true
            break
        end
    end
    check(foundDeTip, "Recent AH Sales hover tooltip shows Disenchanted from Green Lens + Cost 1g carryover")
    salesRow1:GetScript("OnLeave")(salesRow1)
    local firstBeforeScroll = salesRow1._sale.name
    view.salesPanel:ScrollBy(5)
    check(view.salesPanel:GetScrollOffset() == 5, "salesPanel scrolled by 5")
    check(view.salesPanel.rows[1]._sale.name ~= firstBeforeScroll, "virtual scroll updates visible row bindings")
    view.salesPanel:SetScrollOffset(999)
    check(view.salesPanel:GetScrollOffset() == 50 - st.visibleSalesRows, "salesPanel scroll offset clamps cleanly")
    view.salesPanel.rows[1]:GetScript("OnClick")(view.salesPanel.rows[1], "LeftButton")
    check(deepOpens[#deepOpens].kind == "item", "sales log click opens Deep Analysis")

    -- Best Single Sale strip click opens Deep Analysis
    view.bestPanel.bestSaleStrip:GetScript("OnClick")(view.bestPanel.bestSaleStrip, "LeftButton")
    check(deepOpens[#deepOpens].itemID == st.summary.bestSingleSale.itemID, "best single sale click opens Deep Analysis")

    -- Layout non-overlap checks across Goblin min (1036x612), Standard default (1600x642), and 1440p (2252x1298)
    for _, dim in ipairs({
        { label = "1036x612 (Goblin Min)", w = 1036, h = 612, minVisSales = 8 },
        { label = "1600x642 (Standard Default)", w = 1600, h = 642, minVisSales = 9 },
        { label = "2252x1298 (1440p)", w = 2252, h = 1298, minVisSales = 16 },
    }) do
        view:Layout(dim.w, dim.h)
        local g = view._geometry
        check(g.bannerH == 32, dim.label .. " bannerH == 32")
        check(-g.bannerH > g.kpiY, dim.label .. " banner does not overlap KPI row")
        check(g.kpiH >= 86, dim.label .. " kpiH >= 86 (zero internal text/bar overlap)")
        check(g.kpiY - g.kpiH > g.chartY, dim.label .. " KPI row does not overlap charts row")
        check(g.chartY - g.chartH > g.bottomY, dim.label .. " charts row does not overlap bottom bento row")
        check(-(g.bottomY - g.bottomH) <= dim.h + 1, dim.label .. " bottom bento fits inside viewport height")
        check(g.col1W + g.col2W + g.col3W + 2 * g.gap == dim.w, dim.label .. " 3 bento columns fill exact width")
        check(g.col1W >= 300 and g.col2W >= 300 and g.col3W >= 290, dim.label .. " all 3 columns comfortable width")
        check(st.visibleSalesRows >= dim.minVisSales, dim.label .. " visible sales rows scaled (" .. tostring(st.visibleSalesRows) .. ")")
    end

    -- Range selector switch to 24h -> Profit chart switches to hourly bars + Wealth auto-switches to hourly
    view:SetRange("24h", false)
    check(view:GetState().rangeKey == "24h", "range switched to 24h")
    check(view:GetState().effectiveWealthMode == "hourly", "24h range auto-selects hourly wealth chart")

    -- Dark, Light, and ALL 5 Warcraft skins repaint cleanly
    if Theme and Theme.SetMode and Theme.SetSkin then
        Theme.SetSkin("standard", false)
        Theme.SetMode("dark", false)
        view:ApplyTheme()
        Theme.SetMode("light", false)
        view:ApplyTheme()
        Theme.SetMode("dark", false)
        for _, info in ipairs(Theme.UI_SKINS or {}) do
            if info and info.key then
                Theme.SetSkin(info.key, false)
                view:ApplyTheme()
            end
        end
        Theme.SetSkin("standard", false)
        view:ApplyTheme()
        check(true, "Dark, Light, and all Warcraft skins repainted cleanly")
    end

    -- Restore globals
    ns.RECIPES_BY_SPELL = origBySpell
    ns.RECIPES_BY_OUTPUT = origByOutput
    ns.GetCanonicalItemPrice = origGetCanon
    ns.GetVendorBuyPrice = origGetVendor
    if ns.MarketScan then ns.MarketScan.GetItemTrend7d = origTrend7d end
    ns.ResolveRecipeReagents = origResolveReagents
end

---------------------------------------------------------------------------------------------------
-- 6. UI_Window.lua 1440p Support (Preserves 1920x1080 Invariants!)
---------------------------------------------------------------------------------------------------
do
    local w1080, h1080 = Window.GetPreferredDefaultSize(1840, 730, 1920, 1080)
    check(w1080 == 1840 and h1080 == 730, "1920x1080 default size unchanged (1840x730)")

    local w1440, h1440 = Window.GetPreferredDefaultSize(1840, 730, 2560, 1440)
    check(w1440 == 2240 and h1440 == 1300, "2560x1440 preferred default expands to 2240x1300")

    local w2200, h2200 = Window.GetPreferredDefaultSize(1840, 730, 2200, 1200)
    check(w2200 == 2160 and h2200 == 1160, "2200x1200 caps at sw-40 x sh-40")

    local origGetW, origGetH = UIParent.GetWidth, UIParent.GetHeight
    UIParent.GetWidth = function() return 2560 end
    UIParent.GetHeight = function() return 1440 end
    local p1440 = CreateFrame("Frame", nil, UIParent)
    p1440.GetLeft = function() return 100 end
    p1440.GetTop = function() return 1380 end
    local db1440 = {}
    local ctrl1440 = Window.Attach(p1440, nil, nil, {
        defaultW = 1840, defaultH = 730,
        adaptiveLargeDefault = true,
        comfortableZoom = true,
        getWindowDB = function() return db1440 end,
    })
    ctrl1440:ApplyFull()
    check(p1440:GetWidth() == 2240 and p1440:GetHeight() == 1300, "adaptiveLargeDefault opens at 2240x1300 on 1440p")
    ctrl1440:SetSize(1600, 900)
    ctrl1440:ToggleZoom()
    check(ctrl1440:IsZoomed() and p1440:GetWidth() == 2240 and p1440:GetHeight() == 1300, "comfortableZoom caps 1440p zoom at 2240x1300")
    ctrl1440:ToggleZoom()
    check(not ctrl1440:IsZoomed() and p1440:GetWidth() == 1600 and p1440:GetHeight() == 900, "unzoom restores 1600x900")
    UIParent.GetWidth, UIParent.GetHeight = origGetW, origGetH

    -- Verify 1920x1080 invariant untouched
    local p1080 = CreateFrame("Frame", nil, UIParent)
    local db1080 = {}
    local ctrl1080 = Window.Attach(p1080, nil, nil, {
        defaultW = 1840, defaultH = 730,
        adaptiveLargeDefault = true,
        comfortableZoom = true,
        getWindowDB = function() return db1080 end,
    })
    ctrl1080:ApplyFull()
    check(p1080:GetWidth() == 1840 and p1080:GetHeight() == 730, "1920x1080 opens at exact 1840x730")
    ctrl1080:ToggleZoom()
    check(p1080:GetWidth() == 1896 and p1080:GetHeight() == 1056, "1920x1080 ToggleZoom expands to exact 1896x1056")
    ctrl1080:ToggleZoom()
    check(p1080:GetWidth() == 1840 and p1080:GetHeight() == 730, "1920x1080 unzoom restores exact 1840x730")
end

---------------------------------------------------------------------------------------------------
-- 7. WoW Forever Full Name (First Last) & Unified Dashboard Mode Switcher Symmetry / Round-Trip
---------------------------------------------------------------------------------------------------
do
    local app = ns.app
    local ui = app and app.ui
    check(type(app) == "table" and type(ui) == "table", "ns.app and app.ui loaded")

    -- 7a. Full Character Name (First Last) via ns.GetPlayerFullName and RegionalUniqueNamesEnabled fallback
    local savedUnitName = _G.UnitName
    local savedRegional = _G.RegionalUniqueNamesEnabled
    local savedConstants = _G.Constants
    local savedGetPlayerFullName = ns.GetPlayerFullName

    ns.GetPlayerFullName = function() return "Vexia Copperbolt", "Vexia" end
    check(Brief.GetGreeting(14) == "Good afternoon, Vexia Copperbolt",
        "Brief.GetGreeting uses ns.GetPlayerFullName First Last (got " .. tostring(Brief.GetGreeting(14)) .. ")")

    ns.GetPlayerFullName = nil
    _G.RegionalUniqueNamesEnabled = function() return true end
    _G.Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
    _G.UnitName = function(unit)
        if unit == "player" then return "Vexia", "Copperbolt" end
        return nil
    end
    check(Brief.GetGreeting(14) == "Good afternoon, Vexia Copperbolt",
        "Brief.GetGreeting joins two-value UnitName('player') when RegionalUniqueNamesEnabled (got " .. tostring(Brief.GetGreeting(14)) .. ")")

    -- Restore real ns.GetPlayerFullName and verify end-to-end app.ensureDashboardBrief() greeting
    ns.GetPlayerFullName = savedGetPlayerFullName
    local prevMode = _G.MerchantMasterDB and _G.MerchantMasterDB.dashboardMode
    app.panel:Show()
    app.setTab("dashboard")
    app.setDashboardMode("brief")
    local briefView = app.ensureDashboardBrief()
    check(briefView ~= nil, "app.ensureDashboardBrief returns brief view")
    briefView:Refresh(true)
    local greetText = briefView.greetingFs and briefView.greetingFs:GetText() or ""
    check(greetText:find("Vexia Copperbolt", 1, true) ~= nil,
        "end-to-end briefView greeting renders First Last 'Vexia Copperbolt' (got " .. tostring(greetText) .. ")")

    _G.UnitName = savedUnitName
    _G.RegionalUniqueNamesEnabled = savedRegional
    _G.Constants = savedConstants

    -- 7b. Unified upper-right switcher symmetry & brief -> classic -> brief round-trip
    check(ui.dashClassicBanner ~= nil and ui.dashClassicBanner:GetHeight() == 32,
        "classic dashboard exposes 32px dashClassicBanner")
    check(ui.dashClassicTitle ~= nil and ui.dashClassicTitle:GetText() == "Market Pulse",
        "dashClassicTitle displays 'Market Pulse'")
    check(ui.dashClassicBody ~= nil, "dashClassicBody container exposed")
    check(ui.dashKpis[1].frame:GetParent() == ui.dashClassicBody
        and ui.dashLeftCard:GetParent() == ui.dashClassicBody
        and ui.dashRightCard:GetParent() == ui.dashClassicBody
        and ui.dashTurninCard:GetParent() == ui.dashClassicBody
        and ui.dashBasketCard:GetParent() == ui.dashClassicBody,
        "classic KPIs and bento cards are parented inside dashClassicBody")
    check(ui.dashClassicModeSeg ~= nil and ui.dashClassicModeSeg.buttons ~= nil
        and ui.dashClassicModeSeg.buttons.brief ~= nil and ui.dashClassicModeSeg.buttons.classic ~= nil,
        "dashClassicModeSeg exposes brief and classic buttons")
    check(ui.dashBriefReturnBtn == ui.dashClassicModeSeg.buttons.brief,
        "dashBriefReturnBtn preserves backward compatibility pointing to dashClassicModeSeg.buttons.brief")

    local cPt = ui.dashClassicModeSeg.frame._points and ui.dashClassicModeSeg.frame._points[#ui.dashClassicModeSeg.frame._points]
    local bPt = briefView.modeSeg.frame._points and briefView.modeSeg.frame._points[#briefView.modeSeg.frame._points]
    check(cPt and cPt[1] == "RIGHT" and cPt[2] == ui.dashClassicBanner and cPt[3] == "RIGHT" and cPt[4] == -2 and cPt[5] == 0,
        "dashClassicModeSeg anchored RIGHT, dashClassicBanner, RIGHT, -2, 0")
    check(bPt and bPt[1] == "RIGHT" and bPt[2] == briefView.banner and bPt[3] == "RIGHT" and bPt[4] == -2 and bPt[5] == 0,
        "briefView.modeSeg anchored RIGHT, banner, RIGHT, -2, 0")
    check(ui.dashClassicModeSeg.frame:GetWidth() == briefView.modeSeg.frame:GetWidth()
        and ui.dashClassicModeSeg.frame:GetHeight() == briefView.modeSeg.frame:GetHeight(),
        "classic and brief modeSeg share identical dimensions")

    -- Round-trip: brief -> classic -> brief
    check(briefView:IsShown() and not ui.dashClassicWrap:IsShown(), "brief mode shows briefView and hides dashClassicWrap")
    briefView.modeSeg.buttons.classic:GetScript("OnClick")(briefView.modeSeg.buttons.classic, "LeftButton")
    check(_G.MerchantMasterDB.dashboardMode == "classic", "clicking Market Pulse switches DB mode to classic")
    check(not briefView:IsShown() and ui.dashClassicWrap:IsShown(), "classic mode hides briefView and shows dashClassicWrap")
    local classicThumbPt = ui.dashClassicModeSeg.thumb._points and ui.dashClassicModeSeg.thumb._points[1]
    check(classicThumbPt and classicThumbPt[2] == ui.dashClassicModeSeg.buttons.classic,
        "dashClassicModeSeg highlights classic segment in classic mode")

    ui.dashBriefReturnBtn:GetScript("OnClick")(ui.dashBriefReturnBtn, "LeftButton")
    check(_G.MerchantMasterDB.dashboardMode == "brief", "clicking dashBriefReturnBtn switches DB mode back to brief")
    check(briefView:IsShown() and not ui.dashClassicWrap:IsShown(), "brief mode restores briefView and hides dashClassicWrap")
    local briefThumbPt = briefView.modeSeg.thumb._points and briefView.modeSeg.thumb._points[1]
    check(briefThumbPt and briefThumbPt[2] == briefView.modeSeg.buttons.brief,
        "briefView.modeSeg highlights brief segment after round-trip")

    if _G.MerchantMasterDB then _G.MerchantMasterDB.dashboardMode = prevMode end
    app.syncDashboardMode()
end

---------------------------------------------------------------------------------------------------
-- 8. Net Worth History Locking (Frozen Intraday 24h Hours + Immutable Historical Daily Series)
---------------------------------------------------------------------------------------------------
do
    resetLedger()
    local function localTime(y, m, d, hr, mn)
        return os.time({ year = y, month = m, day = d, hour = hr, min = mn or 0, sec = 0 })
    end

    -- 8a. 24h hourly mode locks past hour buckets to frozen DB.intradaySnaps when >= 2 points exist,
    --     keeping slots 1..23 invariant when live market price crashes lower latestTotal!
    local tNow = localTime(2026, 11, 15, 14, 30)
    hostEnv.setFixtureNow(tNow)
    local dkToday = Store.DayKey(tNow)

    local t08 = localTime(2026, 11, 15, 8, 5)
    local t10 = localTime(2026, 11, 15, 10, 5)
    local t13 = localTime(2026, 11, 15, 13, 5)
    hostEnv.setFixtureNow(t08)
    Store.SaveSnapshot(CHAR_MAIN, dkToday, { gold = 700000, items = 300000, listed = 0, econ = ECON, time = t08 }) -- 100g
    hostEnv.setFixtureNow(t10)
    Store.SaveSnapshot(CHAR_MAIN, dkToday, { gold = 900000, items = 500000, listed = 0, econ = ECON, time = t10 }) -- 140g
    hostEnv.setFixtureNow(t13)
    Store.SaveSnapshot(CHAR_MAIN, dkToday, { gold = 1100000, items = 500000, listed = 0, econ = ECON, time = t13 }) -- 160g
    hostEnv.setFixtureNow(tNow)

    -- +20g AH_SELL profit at 06:00 (before earliest intraday snap at 08:00)
    Store.Append({
        char = CHAR_MAIN,
        econ = ECON,
        type = "AH_SELL",
        itemID = 4304,
        qty = 2,
        total = 300000,
        cogs = 100000,
        time = localTime(2026, 11, 15, 6, 15),
        extra = { gross = 315789, fee = 15789, name = "Thick Leather" },
    })

    local wBeforeCrash = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 1800000 }, tNow)
    check(wBeforeCrash.mode == "hourly" and wBeforeCrash.isLedgerDerived == false and wBeforeCrash.usedIntradaySnaps == true,
        "24h hourly series uses intraday snapshots when >= 2 points exist")
    check(wBeforeCrash.points[18].value == 1000000, "08:00 (slot 18) locked to 100g")
    check(wBeforeCrash.points[20].value == 1400000, "10:00 (slot 20) locked to 140g")
    check(wBeforeCrash.points[23].value == 1600000, "13:00 (slot 23) locked to 160g")
    check(wBeforeCrash.points[24].value == 1800000, "14:00 (slot 24) shows live 180g")
    check(wBeforeCrash.points[15].value == 800000, "pre-earliest 05:00 slot walks backwards from frozen 100g minus +20g = 80g")

    -- Simulate live market price crash: latestTotal drops 180g -> 50g
    local wAfterCrash = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 500000 }, tNow)
    check(wAfterCrash.points[24].value == 500000, "live slot 24 updates to 50g after market crash")
    for slot = 1, 23 do
        check(wAfterCrash.points[slot].value == wBeforeCrash.points[slot].value,
            "historical hour slot " .. slot .. " stays locked when latestTotal crashes (before="
            .. tostring(wBeforeCrash.points[slot].value) .. ", after=" .. tostring(wAfterCrash.points[slot].value) .. ")")
    end

    -- 8b. Analytics/Model.lua portfolio() never mutates historical days < todayKey in series
    resetLedger()
    hostEnv.setFixtureNow(tNow)
    local dMinus2 = Store.DayKey(tNow - 2 * 86400)
    local dMinus1 = Store.DayKey(tNow - 1 * 86400)
    Store.SaveSnapshot(CHAR_MAIN, dMinus2, { gold = 1000000, items = 0, listed = 0, econ = ECON, time = tNow - 2 * 86400 })
    Store.SaveSnapshot(CHAR_MAIN, dMinus1, { gold = 1200000, items = 0, listed = 0, econ = ECON, time = tNow - 1 * 86400 })
    -- Add wealth detail items on CHAR_MAIN whose live market price revalues to 200g (triggers reconciledSynthetic)
    Store.db.wealth = Store.db.wealth or {}
    Store.db.wealth[CHAR_MAIN] = {
        at = tNow - 60,
        econ = ECON,
        cats = {
            bags = { { id = 4304, qty = 10, unit = 10000, total = 100000, name = "Thick Leather" } },
            bank = {}, mail = {}, gear = {},
        },
    }
    local savedAhPrices = _G.MerchantMasterDB and _G.MerchantMasterDB.ahPrices
    _G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
    _G.MerchantMasterDB.ahPrices[ECON] = { [4304] = { price = 200000, qty = 50, at = tNow - 30 } }
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    if Model and Model.Invalidate then Model.Invalidate() end

    local histFull = Model.Compute("portfolio", { char = "all", econ = ECON, period = "30d" })
    check(#histFull.series == 3 and histFull.series[3].day == dkToday and histFull.series[3].total == 3200000,
        "AN-056: portfolio with stored wealth appends live todayKey point synced to latestTotal 320g (got n="
        .. tostring(#histFull.series) .. ", last=" .. tostring(histFull.series[#histFull.series] and histFull.series[#histFull.series].total) .. ")")
    check(histFull.series[1].day == dMinus2 and histFull.series[1].total == 1000000,
        "portfolio leaves historical day-2 snapshot at 100g")
    check(histFull.series[2].day == dMinus1 and histFull.series[2].total == 1200000 and histFull.series[2].items == 0,
        "portfolio NEVER mutates historical day-1 (< todayKey) via reconciledSynthetic, got total="
        .. tostring(histFull.series[2].total) .. " items=" .. tostring(histFull.series[2].items))
    check(histFull.latestTotal == 3200000 and histFull.latestItems == 2000000,
        "portfolio latestTotal/latestItems still return live 320g / 200g valuation")

    -- When todayKey snapshot DOES exist, today's point updates live while past days stay locked
    Store.SaveSnapshot(CHAR_MAIN, dkToday, { gold = 1200000, items = 500000, listed = 0, econ = ECON, time = tNow })
    if Model and Model.Invalidate then Model.Invalidate() end
    local withToday = Model.Compute("portfolio", { char = "all", econ = ECON, period = "30d" })
    check(#withToday.series == 3 and withToday.series[3].day == dkToday,
        "portfolio with today snapshot includes today as series[3]")
    check(withToday.series[1].total == 1000000 and withToday.series[2].total == 1200000,
        "adding today snapshot keeps historical days-2 and -1 locked")
    check(withToday.series[3].total == 3200000,
        "today's series entry updates live to 320g (got " .. tostring(withToday.series[3].total) .. ")")

    _G.MerchantMasterDB.ahPrices = savedAhPrices
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

    -- 9. Cycle 1 Polish: compact 960x540 row bounds, module Brief.Invalidate, live OnCurrencyChanged refresh & bestPanel tooltip
    local hostC1 = CreateFrame("Frame", nil, UIParent)
    hostC1:SetSize(960, 540)
    local viewC1 = Brief.Create(hostC1, {
        getEconKey = function() return ECON end,
        getFreshnessText = function() return "Live" end,
        getPlayerName = function() return "Gazlowe" end,
    })
    viewC1:Layout(960, 540)
    local stC1 = viewC1:GetState()
    check(stC1.visibleAlertRows == 4 and stC1.visibleBestRows == 4,
        "960x540 clamps alert/best visible rows to 4 to fit bodyH without overflow")
    viewC1:Show()
    viewC1:Refresh(true, tNow)
    local Theme = ns.Theme
    if Theme and Theme.SetCurrencySectionConfig and Theme.ResetAllCurrencyConfig then
        Theme.ResetAllCurrencyConfig()
        viewC1:Refresh(false)
        local revBefore = stC1.lastCurrencyRev
        Theme.SetCurrencySectionConfig("overview_today", { colorMode = "currency", unitStyle = "icons", formatMode = "fixed_4g" })
        check(stC1.lastCurrencyRev and stC1.lastCurrencyRev ~= revBefore,
            "Theme.OnCurrencyChanged live-refreshes visible Brief dashboard on currency change")
        check(type(Brief.Invalidate) == "function", "Brief.Invalidate module entrypoint exported")
        Brief.Invalidate()
        check(stC1.lastRenderSig == nil, "Brief.Invalidate clears active view renderSig")

        -- Cycle 2 UIUX-36: bestPanel wheel/offset scrolling + wide wealthChart.summary width
        local manyTop = {}
        for idx = 1, 10 do
            manyTop[idx] = {
                itemID = 9000 + idx,
                name = "Top Item " .. tostring(idx),
                profit = (11 - idx) * 50000,
                qty = idx,
                salesCount = idx,
                shareRatio = (11 - idx) / 10,
            }
        end
        stC1.summary = stC1.summary or {}
        stC1.summary.topItems = manyTop
        viewC1:Layout(960, 540)
        check(viewC1.bestPanel:GetScrollOffset() == 0 and viewC1.bestPanel.rows[1].nameFs:GetText() == "1. Top Item 1",
            "UIUX-36: bestPanel starts at offset 0 showing Top Item 1")
        check(viewC1.bestPanel.scrollThumb:IsShown(), "UIUX-36: bestPanel shows scroll thumb when #topItems > visibleBestRows")
        local _, _, _, _, trackTopY = viewC1.bestPanel.scrollTrack:GetPoint(1)
        check(trackTopY and trackTopY <= -48, "UIUX-36: bestPanel scroll track starts below bestSaleStrip (y=" .. tostring(trackTopY) .. ")")
        viewC1.bestPanel.body:GetScript("OnMouseWheel")(viewC1.bestPanel.body, -2)
        check(viewC1.bestPanel:GetScrollOffset() == 2 and viewC1.bestPanel.rows[1].nameFs:GetText() == "3. Top Item 3",
            "UIUX-36: bestPanel OnMouseWheel scrolls down to Top Item 3 (got offset=" .. tostring(viewC1.bestPanel:GetScrollOffset()) .. ")")
        viewC1.bestPanel:SetScrollOffset(99)
        check(viewC1.bestPanel:GetScrollOffset() == 6 and viewC1.bestPanel.rows[4].nameFs:GetText() == "10. Top Item 10",
            "UIUX-36: bestPanel clamps maxOffset and reaches Top Item 10")
        Theme.SetCurrencySectionConfig("overview_today", { colorMode = "currency", unitStyle = "icons", formatMode = "fixed_4g" })
        viewC1:Layout(960, 540)
        check(viewC1.wealthChart.summary:GetWidth() > 116,
            "UIUX-36: wealthChart.summary widens past 116px under fixed_4g+icons at 960px (got " .. tostring(viewC1.wealthChart.summary:GetWidth()) .. ")")
        Theme.ResetAllCurrencyConfig()
    end

    -- 10. Frozen Backfilled Hourly/Daily Wealth Immutability + bestSaleStrip Opaque Backing & Clearance
    resetLedger()
    local t10Now = localTime(2026, 11, 16, 10, 30)
    local t10_05 = localTime(2026, 11, 16, 5, 0)
    local t10_06 = localTime(2026, 11, 16, 6, 0)
    hostEnv.setFixtureNow(t10Now)
    local dk10Today = Store.DayKey(t10Now)
    local dk10M1 = Store.DayKey(t10Now - 1 * 86400)
    local dk10M2 = Store.DayKey(t10Now - 2 * 86400)
    local dk10M3 = Store.DayKey(t10Now - 3 * 86400)

    -- Backfill a single frozen 05:00 point first: even 1 frozen past point stays locked when 10:00 live doubles!
    check(Store.SaveHistoricalIntradayPoint(dk10Today, t10_05, {
        [CHAR_MAIN] = { gold = 700000, items = 1100000, listed = 300000, econ = ECON },
    }, { now = t10Now }) == true, "SaveHistoricalIntradayPoint stores frozen 05:00 point")
    local wSingleBefore = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 2500000 }, t10Now)
    local wSingleAfter = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 5000000 }, t10Now)
    check(wSingleBefore.usedIntradaySnaps == true and wSingleBefore.points[19].value == 2100000 and wSingleBefore.points[19].isFrozen == true,
        "single frozen 05:00 point anchors hourly chart at 210g with isFrozen=true")
    check(wSingleAfter.points[19].value == 2100000 and wSingleAfter.points[24].value == 5000000,
        "frozen 05:00 point NEVER shifts retroactively when 10:00 latestTotal doubles to 500g")

    -- Add frozen 06:00 point (250g) and verify multi-point frozen curve stays invariant under live price surge
    check(Store.SaveHistoricalIntradayPoint(dk10Today, t10_06, {
        [CHAR_MAIN] = { gold = 700000, items = 1500000, listed = 300000, econ = ECON },
    }, { now = t10Now }) == true, "SaveHistoricalIntradayPoint stores frozen 06:00 point")
    local wMultiAfter = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 6000000 }, t10Now)
    check(wMultiAfter.points[19].value == 2100000 and wMultiAfter.points[20].value == 2500000 and wMultiAfter.points[24].value == 6000000,
        "frozen 05:00 (210g) and 06:00 (250g) remain immutable while slot 24 updates to 600g")

    -- Backfill frozen <=7d daily snaps and verify daily series stays locked when latestTotal doubles
    check(Store.SaveHistoricalDailySnap(CHAR_MAIN, dk10M3, { gold = 500000, items = 500000, listed = 0, econ = ECON }, { now = t10Now }) == true,
        "SaveHistoricalDailySnap stores frozen day-3")
    check(Store.SaveHistoricalDailySnap(CHAR_MAIN, dk10M2, { gold = 600000, items = 700000, listed = 0, econ = ECON }, { now = t10Now }) == true,
        "SaveHistoricalDailySnap stores frozen day-2")
    check(Store.SaveHistoricalDailySnap(CHAR_MAIN, dk10M1, { gold = 700000, items = 900000, listed = 0, econ = ECON }, { now = t10Now }) == true,
        "SaveHistoricalDailySnap stores frozen day-1")
    if Model and Model.Invalidate then Model.Invalidate() end
    local port7d = Model.Compute("portfolio", { char = "all", econ = ECON, period = "7d" })
    local dailyBefore = Brief.BuildWealthChartSeries("daily", "7d", ECON, port7d, t10Now)
    local port7dSurge = { series = port7d.series, latestTotal = 9000000, latestGold = 700000, latestItems = 8300000, latestListed = 0 }
    local dailyAfter = Brief.BuildWealthChartSeries("daily", "7d", ECON, port7dSurge, t10Now)
    check(dailyBefore.mode == "daily" and #dailyBefore.points == 3, "frozen backfilled daily snaps render in 7d daily mode")
    check(dailyAfter.points[1].value == 1000000 and dailyAfter.points[2].value == 1300000 and dailyAfter.points[3].value == 1600000,
        "frozen backfilled daily points never shift retroactively when latestTotal surges")

    -- bestSaleStrip geometry: opaqueBg at BACKGROUND sub -1 (alpha=1), height=44 at y=-2 (-2..-46), row 1 at y=-50 (>=4px clearance), emptyFs y=-26
    local strip = viewC1.bestPanel.bestSaleStrip
    check(strip and strip.opaqueBg ~= nil, "bestSaleStrip creates opaqueBg backing texture")
    local opLayer, opSub = strip.opaqueBg:GetDrawLayer()
    local bgLayer, bgSub = strip.bg:GetDrawLayer()
    check(opLayer == "BACKGROUND" and opSub == -1,
        "bestSaleStrip.opaqueBg sits on BACKGROUND sublevel -1 (got " .. tostring(opLayer) .. ", " .. tostring(opSub) .. ")")
    check(bgLayer == "BACKGROUND" and bgSub >= 0 and opSub < bgSub,
        "bestSaleStrip.opaqueBg sits strictly beneath bestSaleStrip.bg")
    check(strip.opaqueBg._colorTexture and strip.opaqueBg._colorTexture[4] == 1,
        "bestSaleStrip.opaqueBg is painted opaque (alpha == 1)")
    local _, _, _, stripX, stripY = strip:GetPoint(1)
    local stripH = strip:GetHeight()
    check(stripX == 2 and stripY == -2 and stripH == 44,
        "bestSaleStrip anchored TOPLEFT (2, -2) with height 44 (got x=" .. tostring(stripX) .. " y=" .. tostring(stripY) .. " h=" .. tostring(stripH) .. ")")
    local stripBottomY = stripY - stripH -- -46
    viewC1:Layout(1080, 680)
    local _, _, _, _, row1Y = viewC1.bestPanel.rows[1]:GetPoint(1)
    check(row1Y == -50 and (stripBottomY - row1Y) >= 4,
        "bestPanel row 1 starts at y=-50 with >=4px clearance below bestSaleStrip bottom (-46) (got row1Y=" .. tostring(row1Y) .. ")")
    local _, _, _, _, emptyY = viewC1.bestPanel.emptyFs:GetPoint(1)
    check(emptyY == -26, "bestPanel.emptyFs uses y-offset -26 below strip (got " .. tostring(emptyY) .. ")")
    check(strip.kickerFs ~= nil and strip.itemFs ~= nil and strip.profitFs ~= nil,
        "bestSaleStrip single-line fontstrings present")

    -- 11. Cycle 1 Regressions: interior hourly gap stepping, usedFallback, isBackfilled, hover notes & real Pricing.GetItemHistoricalPriceAt 8d + no curDay leak
    resetLedger()
    local t11Now = localTime(2026, 11, 17, 14, 30)
    local t11_08 = localTime(2026, 11, 17, 8, 0)  -- slot 18 (live recorded snapshot)
    local t11_09 = localTime(2026, 11, 17, 9, 0)  -- slot 19 (unrecorded interior gap with +15g AH profit)
    local t11_10 = localTime(2026, 11, 17, 10, 0) -- slot 20 (backfilled snapshot)
    local t11_11 = localTime(2026, 11, 17, 11, 0) -- slot 21 (unrecorded interior gap with -5g postage)
    local t11_12 = localTime(2026, 11, 17, 12, 0) -- slot 22 (live recorded snapshot)
    local dk11Today = Store.DayKey(t11Now)

    -- (a) usedFallback == false when no intraday snaps & no deltas; true when no intraday snaps & deltas exist
    hostEnv.setFixtureNow(t11Now)
    local wEmpty = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 1000000 }, t11Now)
    check(wEmpty.usedIntradaySnaps == false and wEmpty.usedFallback == false and wEmpty.isLedgerDerived == true,
        "no intraday snaps + zero deltas sets usedFallback=false, isLedgerDerived=true")
    Store.Append({
        char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 1,
        total = 250000, cogs = 100000, time = t11_09 + 900,
        extra = { gross = 263158, fee = 13158, name = "Thick Leather" },
    }) -- +15g profit in slot 19
    Store.Append({
        char = CHAR_MAIN, econ = ECON, type = "POSTAGE", itemID = 0, qty = 1,
        total = -50000, time = t11_11 + 900,
    }) -- -5g postage in slot 21
    local wFallback = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 1000000 }, t11Now)
    check(wFallback.usedIntradaySnaps == false and wFallback.usedFallback == true and wFallback.isBackfilled == false,
        "no intraday snaps + non-zero deltas sets usedFallback=true")

    -- (b) Interior unrecorded hourly slots step cleanly with deltaBySlot instead of flat-carrying lastVal
    hostEnv.setFixtureNow(t11_08)
    Store.SaveSnapshot(CHAR_MAIN, dk11Today, { gold = 1000000, items = 0, listed = 0, econ = ECON, time = t11_08 }) -- 100g live
    hostEnv.setFixtureNow(t11_12)
    Store.SaveSnapshot(CHAR_MAIN, dk11Today, { gold = 1400000, items = 0, listed = 0, econ = ECON, time = t11_12 }) -- 140g live
    hostEnv.setFixtureNow(t11Now)
    check(Store.SaveHistoricalIntradayPoint(dk11Today, t11_10, {
        [CHAR_MAIN] = { gold = 1250000, items = 0, listed = 0, econ = ECON },
    }, { now = t11Now }) == true, "save backfilled 10:00 point (125g)")

    local wMixed = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 1600000 }, t11Now)
    check(wMixed.usedIntradaySnaps == true and wMixed.usedFallback == false and wMixed.isBackfilled == true and wMixed.hasLiveSnaps == true,
        "mixed live+backfilled hourly series sets usedFallback=false, isBackfilled=true, hasLiveSnaps=true")
    check(wMixed.points[18].value == 1000000 and wMixed.points[18].pointKind == "snapshot" and wMixed.points[18].isBackfilled == false,
        "slot 18 (08:00) is live recorded snapshot at 100g")
    check(wMixed.points[19].value == 1150000 and wMixed.points[19].pointKind == "estimated" and wMixed.points[19].isEstimated == true,
        "interior gap slot 19 (09:00) steps 100g + 15g = 115g via deltaBySlot instead of flat 100g (got " .. tostring(wMixed.points[19].value) .. ")")
    check(wMixed.points[20].value == 1250000 and wMixed.points[20].pointKind == "backfilled" and wMixed.points[20].isBackfilled == true,
        "slot 20 (10:00) is backfilled snapshot at 125g")
    check(wMixed.points[21].value == 1200000 and wMixed.points[21].pointKind == "estimated",
        "interior gap slot 21 (11:00) steps 125g - 5g = 120g via deltaBySlot instead of flat 125g (got " .. tostring(wMixed.points[21].value) .. ")")
    check(wMixed.points[22].value == 1400000 and wMixed.points[22].pointKind == "snapshot",
        "slot 22 (12:00) snaps to live recorded snapshot at 140g")
    check(wMixed.points[24].value == 1600000 and wMixed.points[24].pointKind == "live",
        "slot 24 (14:00) is live current wealth at 160g")

    -- (c) Chart hover tooltip & hoverMeta label distinguish live snapshot vs backfilled vs estimated vs live points
    viewC1:Show()
    viewC1:GetState().wealthMode = "hourly"
    viewC1:Refresh(true, t11Now)
    local wChart = viewC1.wealthChart
    local function readHitTip(slotIdx)
        local lines = {}
        local mockTip = {
            AddLine = function(_, txt) lines[#lines + 1] = tostring(txt) end,
            AddDoubleLine = function(_, l, r) lines[#lines + 1] = tostring(l) .. "=" .. tostring(r) end,
        }
        local hit = wChart._hits and wChart._hits[slotIdx]
        if hit and type(hit.tooltip) == "function" then hit.tooltip(mockTip) end
        return table.concat(lines, " | "), (hit and hit.hoverMeta and hit.hoverMeta.label) or ""
    end
    local tip18, lbl18 = readHitTip(18)
    local tip19, lbl19 = readHitTip(19)
    local tip20, lbl20 = readHitTip(20)
    local tip24, lbl24 = readHitTip(24)
    check(tip18:find("Live recorded snapshot", 1, true) ~= nil and lbl18:find("[Snapshot]", 1, true) ~= nil,
        "live snapshot hit hover clearly labels Live recorded snapshot (got " .. tip18 .. " / " .. lbl18 .. ")")
    check(tip19:find("Estimated from ledger deltas", 1, true) ~= nil and lbl19:find("[Est.]", 1, true) ~= nil,
        "estimated interior hit hover clearly labels Estimated from ledger deltas (got " .. tip19 .. " / " .. lbl19 .. ")")
    check(tip20:find("Backfilled", 1, true) ~= nil and lbl20:find("[Backfill]", 1, true) ~= nil,
        "backfilled hit hover clearly labels Backfilled (got " .. tip20 .. " / " .. lbl20 .. ")")
    check(tip24:find("Live current wealth", 1, true) ~= nil and lbl24:find("[Live]", 1, true) ~= nil,
        "live slot 24 hit hover clearly labels Live current wealth (got " .. tip24 .. " / " .. lbl24 .. ")")

    -- (d) Real Pricing.GetItemHistoricalPriceAt & 8-day GetItemSnapshotHist7d (no curDay/LATEST leak + no yesterday 23:00 leak into hist24 gap)
    if ns.Pricing and type(ns.Pricing.GetItemHistoricalPriceAt) == "function" and type(_G.MERCHANTMASTER_LOAD_SNAPSHOTS) == "function" then
        local B32 = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
        local function encB32(num)
            num = math.floor(num or 0)
            if num <= 0 then return "0" end
            local out = {}
            while num > 0 do
                local rem = num % 32
                out[#out + 1] = B32:sub(rem + 1, rem + 1)
                num = math.floor(num / 32)
            end
            for i = 1, math.floor(#out / 2) do out[i], out[#out - i + 1] = out[#out - i + 1], out[i] end
            return table.concat(out)
        end
        local savedRaw = ns.snapshotRaw
        local savedParsed = ns.snapshotParsed
        ns.snapshotRaw = {}
        ns.snapshotParsed = {}
        local refUtc = 1795341600 -- 2026-11-22 10:00:00 UTC
        local curHr = math.floor(refUtc / 3600)
        local startHr = curHr - 23 -- Nov 21 11:00 UTC
        local curDay = math.floor(refUtc / 86400)
        local startDay8 = curDay - 7 -- full 8 UTC days!
        local h24Arr = {}
        for i = 1, 24 do h24Arr[i] = "" end
        h24Arr[13] = encB32(85000) -- Nov 21 23:00 UTC
        h24Arr[24] = encB32(500000) -- Nov 22 10:00 UTC (LATEST)
        local h7dArr = {}
        for i = 1, 8 do h7dArr[i] = "" end
        h7dArr[1] = encB32(41000)  -- curDay - 7 (dOff=7!)
        h7dArr[5] = encB32(62000)  -- curDay - 3
        h7dArr[7] = encB32(85000)  -- curDay - 1 (yesterday 23:00 close)
        h7dArr[8] = encB32(500000) -- curDay (today LATEST!)
        _G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", ECON, string.format('return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,hist24Count=1,hist7dCount=1}', refUtc))
        _G.MERCHANTMASTER_LOAD_SNAPSHOTS("HIST24", ECON, "13468:" .. encB32(startHr) .. "," .. table.concat(h24Arr, ","))
        _G.MERCHANTMASTER_LOAD_SNAPSHOTS("HIST7D", ECON, "13468:" .. encB32(startDay8) .. "," .. table.concat(h7dArr, ","))

        local d7Real = ns.Pricing.GetItemSnapshotHist7d(13468, ECON)
        check(d7Real and d7Real.prices[curDay - 7] == 41000 and d7Real.prices[curDay] == 500000,
            "GetItemSnapshotHist7d decodes all 8 UTC days including curDay-7 (41000) and curDay (500000)")
        local pGapToday, srcGapToday = ns.Pricing.GetItemHistoricalPriceAt(13468, (curDay * 86400) + 5 * 3600, ECON)
        check(pGapToday == nil and srcGapToday == nil,
            "GetItemHistoricalPriceAt NEVER leaks hist7d[curDay] (LATEST=500000) into earlier gap hour today (got " .. tostring(pGapToday) .. ")")
        local pGapYest, srcGapYest = ns.Pricing.GetItemHistoricalPriceAt(13468, ((curDay - 1) * 86400) + 14 * 3600, ECON)
        check(pGapYest == nil and srcGapYest == nil,
            "GetItemHistoricalPriceAt NEVER leaks yesterday 23:00 closing price into earlier hist24 gap hour (got " .. tostring(pGapYest) .. ")")
        local pCloseYest, srcCloseYest = ns.Pricing.GetItemHistoricalPriceAt(13468, ((curDay - 1) * 86400) + 23 * 3600 + 3599, ECON)
        check(pCloseYest == 85000 and srcCloseYest == "hist24",
            "GetItemHistoricalPriceAt matches exact yesterday 23:00 hour via hist24 (got " .. tostring(pCloseYest) .. "/" .. tostring(srcCloseYest) .. ")")
        local pDay7, srcDay7 = ns.Pricing.GetItemHistoricalPriceAt(13468, (curDay - 7) * 86400 + 43200, ECON)
        check(pDay7 == 41000 and srcDay7 == "hist7d",
            "GetItemHistoricalPriceAt resolves completed curDay-7 via 8-day hist7d (got " .. tostring(pDay7) .. "/" .. tostring(srcDay7) .. ")")
        local pDay3, srcDay3 = ns.Pricing.GetItemHistoricalPriceAt(13468, (curDay - 3) * 86400 + 43200, ECON)
        check(pDay3 == 62000 and srcDay3 == "hist7d",
            "GetItemHistoricalPriceAt resolves completed curDay-3 via hist7d (got " .. tostring(pDay3) .. "/" .. tostring(srcDay3) .. ")")

        ns.snapshotRaw = savedRaw
        ns.snapshotParsed = savedParsed
    end

    -- 12. Cycle 1 UI/UX regressions: Light Mode Wealth Chart hover tooltip luminance + Light Mode row hover contrast
    do
        local origMode = ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
        local origSkin = ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
        if ns.Theme and ns.Theme.SetSkin then ns.Theme.SetSkin("standard") end
        if ns.Theme and ns.Theme.SetMode then ns.Theme.SetMode("light") end
        viewC1:Refresh(t11Now)

        -- Check Wealth Chart hover tooltip RGB luminance in Light Mode (must be luminous for Blizzard's dark GameTooltip)
        local wc = viewC1.wealthChart
        local tipCalls = {}
        local fakeTip = {
            AddLine = function(_, text, r, g, b)
                tipCalls[#tipCalls + 1] = { text = text, r = r, g = g, b = b }
            end,
            AddDoubleLine = function() end,
        }
        local checkedLive, checkedBackfilled = false, false
        for _, hit in ipairs((wc and wc._hits) or {}) do
            if type(hit) == "table" and type(hit.tooltip) == "function" then
                tipCalls = {}
                hit.tooltip(fakeTip)
                for _, line in ipairs(tipCalls) do
                    local txt = tostring(line.text or "")
                    if txt:find("Live recorded snapshot", 1, true) then
                        checkedLive = true
                        check((line.g or 0) >= 0.80,
                            "Light Mode Wealth Chart live hover note uses luminous green RGB on dark tooltip")
                    elseif txt:find("Backfilled", 1, true) then
                        checkedBackfilled = true
                        check((line.r or 0) >= 0.90 and (line.g or 0) >= 0.55,
                            "Light Mode Wealth Chart backfilled hover note uses luminous orange RGB on dark tooltip")
                    elseif txt:find("Estimated", 1, true) then
                        check((line.r or 0) >= 0.65 and (line.g or 0) >= 0.65 and (line.b or 0) >= 0.70,
                            "Light Mode Wealth Chart estimated hover note uses luminous light-gray RGB on dark tooltip")
                    end
                end
            end
        end
        check(checkedLive or checkedBackfilled,
            "Light Mode Wealth Chart hover decoration exercised at least one annotated point")

        -- Check Light Mode row hover uses non-white dark tint instead of white-on-white {1,1,1,0.07}
        local stripBtn = viewC1.bestPanel and viewC1.bestPanel.bestSaleStrip
        if stripBtn and stripBtn:GetScript("OnEnter") then
            stripBtn:GetScript("OnEnter")(stripBtn)
            local hl = stripBtn.hl
            local hr = hl and (hl._r or (hl._color and hl._color[1]))
            local hg = hl and (hl._g or (hl._color and hl._color[2]))
            local hb = hl and (hl._b or (hl._color and hl._color[3]))
            if hr ~= nil and hg ~= nil and hb ~= nil then
                check(not (hr > 0.95 and hg > 0.95 and hb > 0.95),
                    "Light Mode Brief hover highlight is not invisible white-on-white")
            end
            if stripBtn:GetScript("OnLeave") then stripBtn:GetScript("OnLeave")(stripBtn) end
        end

        if ns.Theme and ns.Theme.SetSkin then ns.Theme.SetSkin(origSkin) end
        if ns.Theme and ns.Theme.SetMode then ns.Theme.SetMode(origMode) end
        viewC1:Refresh(t11Now)
    end

    -- 13. Cycle 2 regressions: Brief row OnMouseWheel forwarding, scrollHit interactive track/drag, OnHide cleanup, and narrow wealthChart Backfill title/sumW cap
    do
        check(viewC1.alertsPanel.rows[1]:GetScript("OnMouseWheel") ~= nil,
            "alertsPanel row forwards OnMouseWheel")
        check(viewC1.salesPanel.rows[1]:GetScript("OnMouseWheel") ~= nil,
            "salesPanel row forwards OnMouseWheel")
        check(viewC1.bestPanel.rows[1]:GetScript("OnMouseWheel") ~= nil,
            "bestPanel row forwards OnMouseWheel")
        check(viewC1.bestPanel.bestSaleStrip:GetScript("OnMouseWheel") ~= nil,
            "bestSaleStrip forwards OnMouseWheel")
        check(type(viewC1.alertsPanel.GetScrollOffset) == "function",
            "alertsPanel exposes GetScrollOffset for interactive scrollHit drag")
        check(viewC1.salesPanel.scrollHit ~= nil and viewC1.salesPanel.scrollHit:GetScript("OnMouseDown") ~= nil
            and viewC1.salesPanel.scrollHit:GetScript("OnMouseWheel") ~= nil,
            "bento panels mount interactive scrollHit over scrollTrack/scrollThumb")

        -- Verify row wheel forwarding changes scroll offset when overflow exists
        viewC1.salesPanel:UpdateScrollThumb(20, 6, 0, 0)
        check(viewC1.salesPanel.scrollHit:IsShown() and viewC1.salesPanel.scrollTrack:IsShown(),
            "scrollHit and scrollTrack both show when overflow exists")
        viewC1.salesPanel.scrollHit:GetScript("OnMouseWheel")(viewC1.salesPanel.scrollHit, -1)

        -- Cycle 3 regression: scrollHit OnUpdate drag guards IsShown() and secret IsMouseButtonDown
        do
            local sh = viewC1.salesPanel.scrollHit
            local origCursor, origDown, origSec = _G.GetCursorPosition, _G.IsMouseButtonDown, _G.issecretvalue
            local origGetTop = sh.GetTop
            local origSetOff = viewC1.salesPanel.SetScrollOffset
            local secBool = {}
            _G.GetCursorPosition = function() return 100, 120 end
            _G.IsMouseButtonDown = function() return secBool end
            _G.issecretvalue = function(v) return v == secBool end
            sh.GetTop = function() return 200 end
            viewC1.salesPanel.SetScrollOffset = function() end
            viewC1.salesPanel:UpdateScrollThumb(20, 6, 0, 0)
            sh:GetScript("OnMouseDown")(sh, "LeftButton")
            local upd = sh:GetScript("OnUpdate")
            check(type(upd) == "function", "scrollHit mounts OnUpdate while dragging")
            if upd then
                local okUpd = pcall(upd, sh, 0.016)
                check(okUpd and sh:GetScript("OnUpdate") ~= nil,
                    "scrollHit OnUpdate safely ignores secret IsMouseButtonDown without stopping or crashing")
                sh:Hide()
                upd(sh, 0.016)
                check(sh:GetScript("OnUpdate") == nil,
                    "scrollHit OnUpdate stops drag when scrollHit is hidden")
                sh:Show()
            end
            viewC1.salesPanel.SetScrollOffset = origSetOff
            sh.GetTop = origGetTop
            _G.GetCursorPosition, _G.IsMouseButtonDown, _G.issecretvalue = origCursor, origDown, origSec
        end
        -- Verify OnHide cleans up tooltip & highlight cleanly
        if _G.GameTooltip then _G.GameTooltip:Show() end
        viewC1.bestPanel.bestSaleStrip.hl:Show()
        viewC1:Hide()
        check(not viewC1.bestPanel.bestSaleStrip.hl:IsShown(),
            "view OnHide clears bestSaleStrip hover highlight")
        check(not (_G.GameTooltip and _G.GameTooltip:IsShown()),
            "view OnHide hides GameTooltip")
        viewC1:Show()

        -- Narrow wealthChart (< 480px) caps sumW and shortens backfill title cleanly
        local wc = viewC1.wealthChart
        wc._backfillHourlyTitle = true
        wc:SetSize(440, 176)
        viewC1:Layout(960, 640)
        if wc.title and wc.summary then
            local sw = wc.summary:GetWidth() or 0
            local cwNow = wc:GetWidth() or 440
            local togW = (viewC1.wealthToggle and viewC1.wealthToggle.frame and viewC1.wealthToggle.frame:GetWidth()) or 98
            check(sw <= math.max(76, cwNow - togW - 210) + 1,
                "wealthChart summary width capped cleanly so title never clips (got sw=" .. tostring(sw) .. ", cw=" .. tostring(cwNow) .. ")")
            if cwNow < 480 then
                check(wc.title:GetText() == "Total Wealth (Backfill)",
                    "wealthChart shortens Hourly Backfill title to Total Wealth (Backfill) below 480px")
            end
        end
        wc._backfillHourlyTitle = false
    end
end

---------------------------------------------------------------------------------------------------
-- 10. Wave 1 Fixes: IsVisible guard, Watchlist alerts refresh, hourly rollover, range sync,
--     lastDashInsights fallback, CreateColor reuse, PaintCard custom skin, metaPill theme, tooltips
---------------------------------------------------------------------------------------------------
do
    resetLedger()
    local WL = ns.Watchlist
    if WL and WL.Clear then WL.Clear() end

    local t0 = dayOffset(0, 10)
    hostEnv.setFixtureNow(t0)

    local hostW1 = CreateFrame("Frame", "MMTestBriefWave1Host", UIParent)
    hostW1:SetSize(1080, 642)
    hostW1:Show()
    local viewW1 = Brief.Create(hostW1, {
        getEconKey = function() return ECON end,
        getPlayerName = function() return "Thrall Ironfist" end,
    })
    viewW1:Show()
    viewW1:Refresh(true)
    local stW1 = viewW1:GetState()
    check(stW1.lastRenderSig ~= nil, "Wave 1 Brief: initial Refresh sets lastRenderSig")

    -- (a) IsVisible() vs IsShown() in Watchlist listener & OnCurrencyChanged + OnShow refresh when lastRenderSig == nil
    local refreshCalls = 0
    local origRefresh = viewW1.Refresh
    viewW1.Refresh = function(self, ...)
        refreshCalls = refreshCalls + 1
        return origRefresh(self, ...)
    end
    local origIsVisible = viewW1.IsVisible
    viewW1.IsVisible = function() return false end
    check(viewW1:IsShown() == true and viewW1:IsVisible() == false,
        "Wave 1 Brief: simulated hidden parent (IsShown=true, IsVisible=false)")

    refreshCalls = 0
    if WL and WL.Add then WL.Add({ kind = "item", itemID = 4304 }) end
    check(refreshCalls == 0 and stW1.lastRenderSig == nil,
        "Wave 1 Brief: Watchlist listener clears lastRenderSig and skips Refresh while IsVisible()==false")

    -- Restore sig and test OnCurrencyChanged while IsVisible()==false
    viewW1.IsVisible = origIsVisible
    origRefresh(viewW1, false)
    check(stW1.lastRenderSig ~= nil, "Wave 1 Brief: sig restored before currency check")
    viewW1.IsVisible = function() return false end
    refreshCalls = 0
    if Theme and Theme.SetCurrencySectionConfig then
        Theme.SetCurrencySectionConfig("global", { unitStyle = "letters" })
        if Theme.ResetAllCurrencyConfig then Theme.ResetAllCurrencyConfig() end
    end
    check(refreshCalls == 0 and stW1.lastRenderSig == nil,
        "Wave 1 Brief: OnCurrencyChanged clears lastRenderSig and skips Refresh while IsVisible()==false")

    -- OnShow refreshes when lastRenderSig == nil even if priceRev & currencyRev are unchanged
    viewW1.IsVisible = origIsVisible
    viewW1:Hide()
    refreshCalls = 0
    viewW1:Show()
    check(refreshCalls == 1 and stW1.lastRenderSig ~= nil,
        "Wave 1 Brief: OnShow refreshes when lastRenderSig == nil (refreshCalls=" .. tostring(refreshCalls) .. ")")

    -- (b) Visible Watchlist listener refreshes Reagent Price-Drop Alerts immediately
    local origGetCanonW1 = ns.GetCanonicalItemPrice
    local origGetVendorW1 = ns.GetVendorBuyPrice
    local origMS = ns.MarketScan
    local testRec
    for _, r in ipairs(ns.RECIPES or {}) do
        if type(r) == "table" and r.spellID and type(r.reagents) == "table" and #r.reagents > 0 then
            local rg = r.reagents[1]
            local rgID = rg and (rg[1] or rg.itemID or rg.id)
            if rgID and rgID > 0 and not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[rgID]) then
                testRec = r
                break
            end
        end
    end
    if testRec and WL and WL.Clear then
        local rg = testRec.reagents[1]
        local rgID = rg[1] or rg.itemID or rg.id
        local db = _G.MerchantMasterDB
        db.ahDaily = db.ahDaily or {}
        db.ahDaily[ECON] = db.ahDaily[ECON] or {}
        local curDay = math.floor(t0 / DAY_SEC)
        db.ahDaily[ECON][rgID] = {
            { d = curDay - 2, lastP = 10000, lastQ = 20 },
            { d = curDay - 1, lastP = 10000, lastQ = 20 },
        }
        ns.GetVendorBuyPrice = function() return nil, false end
        ns.GetCanonicalItemPrice = function(id, ek)
            if ek == ECON and id == rgID then return { price = 6000, source = "AH Scan", listed = 25, isAbsent = false } end
            return { price = nil, listed = 0, isAbsent = true }
        end
        WL.Clear()
        origRefresh(viewW1, true)
        local sigBeforeWL = stW1.lastRenderSig
        refreshCalls = 0
        WL.Add({ kind = "recipe", spellID = testRec.spellID, itemID = testRec.outputItemID })
        check(refreshCalls >= 1 and stW1.lastRenderSig ~= sigBeforeWL,
            "Wave 1 Brief: visible Watchlist.Add refreshes Brief and updates renderSig")
        local foundAlert = false
        for _, al in ipairs(stW1.alerts or {}) do
            if al.reagentID == rgID then foundAlert = true; break end
        end
        check(foundAlert, "Wave 1 Brief: Reagent Price-Drop Alerts updated after visible Watchlist.Add")

        -- (c) lastDashInsights cold-start fallback (typo fix)
        WL.Clear()
        local savedIns = ns.app and ns.app.lastDashInsights
        if ns.app then
            ns.app.lastDashInsights = { topCrafts = { { recipe = testRec } } }
            ns.app.lastDashboardInsights = nil
        end
        Brief.InvalidateCache()
        local fbAlerts = Brief.ComputeReagentPriceDrops(ECON, t0)
        local foundFb = false
        for _, al in ipairs(fbAlerts or {}) do
            if al.reagentID == rgID and al.isSuggested == true then foundFb = true; break end
        end
        check(foundFb, "Wave 1 Brief: lastDashInsights cold-start fallback feeds ComputeReagentPriceDrops")
        if ns.app then ns.app.lastDashInsights = savedIns end

        ns.GetCanonicalItemPrice = origGetCanonW1
        ns.GetVendorBuyPrice = origGetVendorW1
        ns.MarketScan = origMS
    end

    -- (d) Hourly rollover in renderSig (floor(now / 3600))
    origRefresh(viewW1, true)
    local sigHour0 = stW1.lastRenderSig
    hostEnv.setFixtureNow(t0 + 1800)
    origRefresh(viewW1, false)
    check(stW1.lastRenderSig == sigHour0, "Wave 1 Brief: same hour keeps renderSig unchanged")
    hostEnv.setFixtureNow(t0 + 3600)
    origRefresh(viewW1, false)
    check(stW1.lastRenderSig ~= sigHour0, "Wave 1 Brief: +3600s hourly rollover busts renderSig")
    hostEnv.setFixtureNow(t0)

    -- (e) Sync MerchantMasterDB.dashboardBriefRange across Brief Refresh & OnShow
    _G.MerchantMasterDB.dashboardBriefRange = "14d"
    viewW1:Hide()
    viewW1:Show()
    check(stW1.rangeKey == "14d", "Wave 1 Brief: OnShow syncs MerchantMasterDB.dashboardBriefRange ('14d')")
    _G.MerchantMasterDB.dashboardBriefRange = "30d"
    origRefresh(viewW1, false)
    check(stW1.rangeKey == "30d", "Wave 1 Brief: Refresh syncs MerchantMasterDB.dashboardBriefRange ('30d')")
    _G.MerchantMasterDB.dashboardBriefRange = "7d"

    -- (f) Reuse 2 CreateColor objects in applyHorizontalGradient
    local origCreateColor = _G.CreateColor
    local ccCalls = 0
    _G.CreateColor = function(r, g, b, a)
        ccCalls = ccCalls + 1
        return {
            r = r, g = g, b = b, a = a,
            SetRGBA = function(self, nr, ng, nb, na)
                self.r, self.g, self.b, self.a = nr, ng, nb, na
            end,
        }
    end
    local segG = viewW1.kpiWealth and viewW1.kpiWealth.wealthBar and viewW1.kpiWealth.wealthBar.segGold
    local origSetGrad = segG and segG.SetGradient
    if segG then
        local gradCalls = 0
        segG.SetGradient = function() gradCalls = gradCalls + 1 end
        viewW1.kpiWealth.wealthBar.segItems.SetGradient = function() gradCalls = gradCalls + 1 end
        viewW1.kpiWealth.wealthBar.segListed.SetGradient = function() gradCalls = gradCalls + 1 end
        viewW1:ApplyTheme()
        viewW1:ApplyTheme()
        viewW1:ApplyTheme()
        check(gradCalls >= 9 and ccCalls == 2,
            "Wave 1 Brief: applyHorizontalGradient reuses 2 CreateColor objects (gradCalls="
            .. tostring(gradCalls) .. ", ccCalls=" .. tostring(ccCalls) .. ")")
        segG.SetGradient = origSetGrad
        viewW1.kpiWealth.wealthBar.segItems.SetGradient = nil
        viewW1.kpiWealth.wealthBar.segListed.SetGradient = nil
    end
    _G.CreateColor = origCreateColor

    -- (g) PaintCard hides _surface when custom skin active & ApplyTheme re-themes metaPill
    local metaVariantCalls = 0
    local origSetVar = viewW1.metaPill.SetVariant
    viewW1.metaPill.SetVariant = function(self, ...)
        metaVariantCalls = metaVariantCalls + 1
        return origSetVar(self, ...)
    end
    local origSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
    if Theme.SetSkin then
        Theme.SetSkin("orgrimmar")
        viewW1:ApplyTheme()
        local fPiece = viewW1.kpiToday._surface and viewW1.kpiToday._surface.fill
            and viewW1.kpiToday._surface.fill.pieces and viewW1.kpiToday._surface.fill.pieces[1]
        check(fPiece ~= nil and not fPiece:IsShown(), "Wave 1 Brief: PaintCard hides _surface on custom Warcraft skin")
        check(metaVariantCalls >= 1, "Wave 1 Brief: ApplyTheme re-themes metaPill")
        Theme.SetSkin("standard")
        viewW1:ApplyTheme()
        check(fPiece ~= nil and fPiece:IsShown(), "Wave 1 Brief: PaintCard restores _surface on standard skin")
        Theme.SetSkin(origSkin)
    end
    viewW1.metaPill.SetVariant = origSetVar

    -- (h) Missing tooltips attached on key KPI cards and toggle buttons
    local function verifyBriefTip(ctrl, label)
        check(ctrl ~= nil, "Wave 1 Brief: " .. label .. " exists")
        if not ctrl then return end
        if _G.GameTooltip then _G.GameTooltip:Hide() end
        local onEnter = ctrl:GetScript("OnEnter")
        check(type(onEnter) == "function", "Wave 1 Brief: " .. label .. " has OnEnter tooltip")
        if onEnter then
            onEnter(ctrl)
            check(_G.GameTooltip and _G.GameTooltip:IsShown() and #(_G.GameTooltip._lines or {}) > 0,
                "Wave 1 Brief: " .. label .. " shows GameTooltip on hover")
            local onLeave = ctrl:GetScript("OnLeave")
            if onLeave then onLeave(ctrl) end
        end
    end
    verifyBriefTip(viewW1.kpiToday, "kpiToday")
    verifyBriefTip(viewW1.kpiYesterday, "kpiYesterday")
    verifyBriefTip(viewW1.kpiWealth, "kpiWealth")
    if viewW1.wealthToggle and viewW1.wealthToggle.buttons then
        verifyBriefTip(viewW1.wealthToggle.buttons.hourly, "wealthToggle.hourly")
        verifyBriefTip(viewW1.wealthToggle.buttons.daily, "wealthToggle.daily")
    end
    if viewW1.modeSeg and viewW1.modeSeg.buttons then
        verifyBriefTip(viewW1.modeSeg.buttons.brief, "modeSeg.brief")
    end
    if viewW1.rangeSeg and viewW1.rangeSeg.buttons then
        verifyBriefTip(viewW1.rangeSeg.buttons["7d"], "rangeSeg.7d")
    end

    viewW1.Refresh = origRefresh
    viewW1:Hide()
    hostW1:Hide()
end

---------------------------------------------------------------------------------------------------
-- 10. R2 Fixes: SetRange same-range cache, lookupRecipeByOutput no-scan, deferred ApplyTheme
---------------------------------------------------------------------------------------------------
do
    local hostR2 = CreateFrame("Frame", "MMTestBriefR2Host", UIParent)
    hostR2:SetSize(1360, 760)
    hostR2:Show()
    local viewR2 = Brief.Create(hostR2, {
        getEconKey = function() return ECON end,
        getPlayerName = function() return "Thrall Ironfist" end,
    })
    viewR2:Layout(1360, 760)
    viewR2:Show()
    viewR2:Refresh(true)
    local stR2 = viewR2:GetState()

    -- (a) SetRange with unchanged rangeKey preserves lastRenderSig and skips redundant rebuild
    local sigBefore = stR2.lastRenderSig
    check(sigBefore ~= nil, "R2 Brief: initial Refresh sets lastRenderSig")
    local ahCalls = 0
    local origComputeAH = Brief.ComputeAHSalesSummary
    Brief.ComputeAHSalesSummary = function(...)
        ahCalls = ahCalls + 1
        return origComputeAH(...)
    end
    viewR2:SetRange(stR2.rangeKey, true)
    check(stR2.lastRenderSig == sigBefore, "R2 Brief: SetRange(sameRange, true) preserves lastRenderSig")
    viewR2:Refresh(false)
    check(ahCalls == 0, "R2 Brief: Refresh(false) after same-range SetRange skips ComputeAHSalesSummary (calls=" .. tostring(ahCalls) .. ")")
    local nextRange = (stR2.rangeKey == "7d") and "14d" or "7d"
    viewR2:SetRange(nextRange, true)
    check(stR2.rangeKey == nextRange and stR2.lastRenderSig == nil,
        "R2 Brief: SetRange(newRange, true) updates rangeKey and clears lastRenderSig")
    viewR2:Refresh(false)
    check(ahCalls == 1, "R2 Brief: Refresh(false) after changed SetRange recomputes once (calls=" .. tostring(ahCalls) .. ")")
    Brief.ComputeAHSalesSummary = origComputeAH

    -- (b) lookupRecipeByOutput does NOT linearly scan ns.RECIPES when ns.RECIPES_BY_OUTPUT is populated
    local origRecs = ns.RECIPES
    local origByOut = ns.RECIPES_BY_OUTPUT
    local recipeIndexHits = 0
    ns.RECIPES_BY_OUTPUT = {
        [999111] = { spellID = 999111, outputItemID = 999111, reagents = {} },
        [999112] = { spellID = 999112, outputItemID = 999112, reagents = {} },
        [999113] = { spellID = 999113, outputItemID = 999113, reagents = {} },
    }
    ns.RECIPES = {
        setmetatable({}, {
            __index = function()
                recipeIndexHits = recipeIndexHits + 1
                return nil
            end,
        }),
    }
    local fakeSummary = {
        craftFreq = {
            ["item:999111"] = 30,
            ["item:999112"] = 20,
            ["item:999113"] = 15,
            ["item:4304"] = 10,
            ["item:7912"] = 5,
        },
    }
    Brief.InvalidateCache()
    Brief.ComputeReagentPriceDrops(ECON, t0, fakeSummary)
    check(recipeIndexHits == 0,
        "R2 Brief: lookupRecipeByOutput skips ns.RECIPES linear scan when RECIPES_BY_OUTPUT is populated (hits=" .. tostring(recipeIndexHits) .. ")")
    ns.RECIPES = origRecs
    ns.RECIPES_BY_OUTPUT = origByOut
    Brief.InvalidateCache()

    -- (c) Defer ApplyTheme() when hidden via state.themeDirty + OnShow flush
    local applyCalls = 0
    local origApplyTheme = viewR2.ApplyTheme
    viewR2.ApplyTheme = function(self, ...)
        applyCalls = applyCalls + 1
        return origApplyTheme(self, ...)
    end
    local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
    if Theme and Theme.SetMode then
        viewR2:Hide()
        applyCalls = 0
        Theme.SetMode(origMode == "dark" and "light" or "dark")
        check(applyCalls == 0 and (stR2.themeDirty == true or viewR2.dirtyThemeSig ~= nil),
            "R2 Brief: Theme mode change while hidden defers ApplyTheme (calls=" .. tostring(applyCalls) .. ", dirty=" .. tostring(stR2.themeDirty) .. ", sig=" .. tostring(viewR2.dirtyThemeSig) .. ")")
        viewR2:Show()
        check(applyCalls == 1 and not stR2.themeDirty and viewR2.dirtyThemeSig == nil,
            "R2 Brief: OnShow flushes deferred ApplyTheme once (calls=" .. tostring(applyCalls) .. ", dirty=" .. tostring(stR2.themeDirty) .. ", sig=" .. tostring(viewR2.dirtyThemeSig) .. ")")
        Theme.SetMode(origMode)
    end
    viewR2.ApplyTheme = origApplyTheme

    -- (d) R3 #18: attachAlphaEase respects Theme.AnimationsDisabled()
    do
        local origAnimDis = Theme and Theme.AnimationsDisabled
        local animOff = true
        if Theme then Theme.AnimationsDisabled = function() return animOff end end
        local btn = viewR2.kpiBest and viewR2.kpiBest.clickBtn
        local ease = btn and btn._hlEase
        if ease and ease.ag then
            local playCalls = 0
            local origPlay = ease.ag.Play
            ease.ag.Play = function(self, ...) playCalls = playCalls + 1; if origPlay then return origPlay(self, ...) end end
            btn.hl:SetAlpha(0.1)
            animOff = true
            ease:Play(false)
            check(playCalls == 0 and math.abs((btn.hl:GetAlpha() or 0) - (ease.toAlpha or 1)) < 0.001,
                "R3 #18 Brief: attachAlphaEase jumps to final alpha with 0 ag:Play calls when AnimationsDisabled()=true")
            animOff = false
            ease:Play(false)
            check(playCalls == 1,
                "R3 #18 Brief: attachAlphaEase plays AnimationGroup when AnimationsDisabled()=false")
            ease.ag.Play = origPlay
        end
        if Theme then Theme.AnimationsDisabled = origAnimDis end
    end

    -- (e) R3 #15: minimized app defers Watchlist refresh cleanly
    if ns.app and ns.Watchlist and ns.Watchlist.Add then
        local prevMin = ns.app._minimized
        local rCalls = 0
        local origR = viewR2.Refresh
        viewR2.Refresh = function(self, ...) rCalls = rCalls + 1; return origR(self, ...) end
        ns.app._minimized = true
        ns.Watchlist.Add({ kind = "item", itemID = 987651, name = "Brief Min Test" })
        check(rCalls == 0 and stR2.dirty == true,
            "R3 #15 Brief: Watchlist update while app._minimized skips Refresh and sets dirty=true")
        ns.app._minimized = prevMin
        viewR2.Refresh = origR
    end

    -- (f) Smooth pixel-snapped continuous area fill on Brief wealthChart (sparse n=5 daily + 24h hourly, 0 bars, 0 alloc on redraw)
    do
        resetLedger()
        local tFill = dayOffset(0, 14)
        hostEnv.setFixtureNow(tFill)
        local vals = { 1000000, 1140000, 1320000, 1260000, 1580000 }
        for i = 1, 5 do
            local ts = tFill - (5 - i) * DAY_SEC
            Store.SaveSnapshot(CHAR_MAIN, Store.DayKey(ts), { gold = vals[i], items = 0, listed = 0, econ = ECON, time = ts })
        end
        if Model and Model.Invalidate then Model.Invalidate() end
        stR2.wealthMode = "daily"
        viewR2:SetRange("7d", true)
        viewR2:Refresh(true, tFill)

        local wc = viewR2.wealthChart
        local shownAreas, shownBars, maxStripW = 0, 0, 0
        local gapBad, overlapBad = false, false
        local prevXR = nil
        for _, b in ipairs((wc and wc._bars) or {}) do
            if b:IsShown() then shownBars = shownBars + 1 end
        end
        for _, st in ipairs((wc and wc._areaStrips) or {}) do
            if st:IsShown() then
                shownAreas = shownAreas + 1
                local w = st:GetWidth() or 0
                if w > maxStripW then maxStripW = w end
                if prevXR ~= nil then
                    if (st._xL or 0) < prevXR then overlapBad = true end
                    if (st._xL or 0) > prevXR then gapBad = true end
                end
                prevXR = st._xR
            end
        end
        check(shownAreas >= 48 and maxStripW <= 4 and not overlapBad and not gapBad and shownBars == 0,
            string.format("Brief wealthChart sparse n=5 daily renders >=48 contiguous pixel-snapped strips with 0 bars (shown=%d, maxW=%d, gap=%s, overlap=%s, bars=%d)",
                shownAreas, maxStripW, tostring(gapBad), tostring(overlapBad), shownBars))
        check(wc._hits and wc._hits[5] and type(wc._hits[5].tooltip) == "function",
            "Brief wealthChart hover tooltips stay intact with smooth area fill")

        -- Repeated daily/hourly redraws allocate 0 new frames, textures, or lines
        stR2.wealthMode = "hourly"
        viewR2:Refresh(true, tFill)
        local allocF, allocT, allocL = 0, 0, 0
        local origCF = _G.CreateFrame
        local origCT = wc.plot.CreateTexture
        local origCL = wc.plot.CreateLine
        _G.CreateFrame = function(...) allocF = allocF + 1; return origCF(...) end
        wc.plot.CreateTexture = function(self, ...) allocT = allocT + 1; return origCT(self, ...) end
        wc.plot.CreateLine = function(self, ...) allocL = allocL + 1; return origCL(self, ...) end
        stR2.wealthMode = "daily"
        viewR2:Refresh(true, tFill)
        stR2.wealthMode = "hourly"
        viewR2:Refresh(true, tFill)
        _G.CreateFrame = origCF
        wc.plot.CreateTexture = origCT
        wc.plot.CreateLine = origCL
        check(allocF == 0 and allocT == 0 and allocL == 0,
            string.format("Brief wealthChart repeated redraws allocate 0 frames/textures/lines (f=%d, t=%d, l=%d)",
                allocF, allocT, allocL))
    end

    viewR2:Hide()
    hostR2:Hide()
end

-- UI-010 & UI-011: Cold uncached item placeholder recovery + OnItemInfoLoaded + module-level weak listeners
do
    local Store = ns.Analytics and ns.Analytics.Store
    local Theme = ns.Theme
    local WL = ns.Watchlist
    local coldID = 998877
    local coldLoaded = false
    local reqLoads = {}

    local origReqLoad = ns.RequestItemDataLoad
    local origItemName = ns.ItemName
    local origGetItemInfo = _G.GetItemInfo
    local origGetItemIcon = _G.GetItemIcon
    local origCItem = _G.C_Item
    local origModelName = ns.Analytics and ns.Analytics.Model and ns.Analytics.Model.ItemName
    local origModelIcon = ns.Analytics and ns.Analytics.Model and ns.Analytics.Model.ItemIcon

    ns.RequestItemDataLoad = function(id) reqLoads[id] = (reqLoads[id] or 0) + 1; return true end
    ns.ItemName = function(id)
        if id == coldID then
            if coldLoaded then return "Arcanite Cold Test" end
            ns.RequestItemDataLoad(id)
            return "Item #" .. tostring(id)
        end
        return origItemName and origItemName(id) or ("Item #" .. tostring(id))
    end
    _G.GetItemInfo = function(id)
        if id == coldID then return coldLoaded and "Arcanite Cold Test" or nil end
        return origGetItemInfo and origGetItemInfo(id) or nil
    end
    _G.GetItemIcon = function(id)
        if id == coldID then return coldLoaded and 134455 or 134400 end
        return origGetItemIcon and origGetItemIcon(id) or nil
    end
    _G.C_Item = {
        GetItemNameByID = function(id)
            if id == coldID then return coldLoaded and "Arcanite Cold Test" or nil end
            return origCItem and origCItem.GetItemNameByID and origCItem.GetItemNameByID(id) or nil
        end,
        GetItemIconByID = function(id)
            if id == coldID then return coldLoaded and 134455 or 134400 end
            return origCItem and origCItem.GetItemIconByID and origCItem.GetItemIconByID(id) or nil
        end,
    }
    if ns.Analytics and ns.Analytics.Model then
        ns.Analytics.Model.ItemName = function(id)
            if id == coldID then return "Item #" .. tostring(id) end
            return origModelName and origModelName(id) or ("Item #" .. tostring(id))
        end
        ns.Analytics.Model.ItemIcon = function(id)
            if id == coldID then return 134400 end
            return origModelIcon and origModelIcon(id) or 134400
        end
    end

    local tCold = 1775600000
    Store.Append({
        char = CHAR_MAIN,
        econ = ECON,
        type = "AH_SELL",
        itemID = coldID,
        qty = 2,
        total = 45000,
        cogs = 20000,
        time = tCold - 120,
        extra = { gross = 47368, fee = 2368, name = "Item #" .. tostring(coldID) },
    })
    Brief.InvalidateCache()

    local hostU10 = CreateFrame("Frame", nil, UIParent)
    hostU10:SetSize(1120, 680)
    hostU10:Show()
    local viewU10 = Brief.Create(hostU10, { getEconKey = function() return "Normal-Horde" end })
    viewU10:Show()
    viewU10:Refresh(true, tCold)

    local stU10 = viewU10:GetState()
    check((reqLoads[coldID] or 0) >= 1, "UI-010: Cold placeholder item requests ns.RequestItemDataLoad")
    check(stU10.pendingItemIDs and stU10.pendingItemIDs[coldID] ~= nil,
        "UI-010: Cold placeholder item tracked in state.pendingItemIDs")

    -- Unrelated GET_ITEM_INFO_RECEIVED batch does 0 work
    local sumCalls = 0
    local origCompSum = Brief.ComputeAHSalesSummary
    Brief.ComputeAHSalesSummary = function(...) sumCalls = sumCalls + 1; return origCompSum(...) end
    check(viewU10:OnItemInfoLoaded({ [111111] = true }) == false and sumCalls == 0,
        "UI-010: Unrelated OnItemInfoLoaded batch returns false with 0 summary rebuilds")

    -- Pending item loads -> OnItemInfoLoaded patches name & icon in-place without full rebuild
    coldLoaded = true
    local hit = viewU10:OnItemInfoLoaded({ [coldID] = true })
    Brief.ComputeAHSalesSummary = origCompSum
    check(hit == true and sumCalls == 0,
        "UI-010: Matching OnItemInfoLoaded patches pending item in-place with 0 full ComputeAHSalesSummary rebuilds")
    local patchedRow = nil
    for _, r in ipairs((stU10.summary and stU10.summary.recentSales) or {}) do
        if r.itemID == coldID then patchedRow = r; break end
    end
    check(patchedRow and patchedRow.name == "Arcanite Cold Test" and patchedRow.icon == 134455,
        "UI-010: Patched sale row displays real name and icon (not Item #N / 134400)")
    check(not (stU10.pendingItemIDs and stU10.pendingItemIDs[coldID]),
        "UI-010: Resolved item cleared from state.pendingItemIDs")

    -- UI-011: Repeated Brief.Create registers module-level listeners once & Watchlist does not wipe ahCache
    local origOnCur = Theme and Theme.OnCurrencyChanged
    local origWLReg = WL and WL.RegisterListener
    local curRegCalls, wlRegCalls = 0, 0
    if Theme and origOnCur then
        Theme.OnCurrencyChanged = function(fn)
            local src = (debug and debug.getinfo and type(fn) == "function" and debug.getinfo(fn, "S").source) or ""
            if src:find("UI_DashboardBrief", 1, true) then
                curRegCalls = curRegCalls + 1
            end
            return origOnCur(fn)
        end
    end
    if WL and origWLReg then
        WL.RegisterListener = function(fn) wlRegCalls = wlRegCalls + 1; return origWLReg(fn) end
    end
    local vExtra1 = Brief.Create(hostU10, { getEconKey = function() return "Normal-Horde" end })
    local vExtra2 = Brief.Create(hostU10, { getEconKey = function() return "Normal-Horde" end })
    check(curRegCalls <= 1 and wlRegCalls <= 1,
        string.format("UI-011: Multiple Brief.Create calls register at most 1 Brief module-level listener (cur=%d, wl=%d)",
            curRegCalls, wlRegCalls))
    if Theme and origOnCur then Theme.OnCurrencyChanged = origOnCur end
    if WL and origWLReg then WL.RegisterListener = origWLReg end

    -- Watchlist event keeps raw-copper ahCache warm (0 Store.IterDays ledger rescans)
    vExtra1:Hide(); vExtra2:Hide()
    viewU10:Refresh(false)
    local iterCalls = 0
    local origIterDays = Store.IterDays
    Store.IterDays = function(...) iterCalls = iterCalls + 1; return origIterDays(...) end
    if WL and WL.Add then WL.Add({ kind = "item", itemID = 4304 }) end
    Store.IterDays = origIterDays
    check(iterCalls == 0, "UI-011: Watchlist event does not wipe raw-copper ahCache (IterDays=" .. tostring(iterCalls) .. ")")

    viewU10:Hide(); hostU10:Hide()
    ns.RequestItemDataLoad = origReqLoad
    ns.ItemName = origItemName
    _G.GetItemInfo = origGetItemInfo
    _G.GetItemIcon = origGetItemIcon
    _G.C_Item = origCItem
    if ns.Analytics and ns.Analytics.Model then
        ns.Analytics.Model.ItemName = origModelName
        ns.Analytics.Model.ItemIcon = origModelIcon
    end
end

---------------------------------------------------------------------------------------------------
-- 17. Phase 2 Regression Tests: UI-033 & UI-034 (Brief half)
---------------------------------------------------------------------------------------------------
do
    resetLedger()
    local tP2 = dayOffset(0, 14)
    hostEnv.setFixtureNow(tP2)
    local dP2 = Store.DayKey(tP2)
    local dP2Prev = Store.DayKey(tP2 - DAY_SEC)

    Store.SaveSnapshot(CHAR_MAIN, dP2Prev, { gold = 500000, items = 200000, listed = 100000, econ = ECON, time = tP2 - DAY_SEC })
    Store.SaveSnapshot(CHAR_MAIN, dP2, { gold = 600000, items = 250000, listed = 150000, econ = ECON, time = tP2 })
    Store.Append({
        char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 10504, qty = 2,
        total = 80000, cogs = 30000, time = tP2 - 600,
        extra = { gross = 84210, fee = 4210, name = "Green Lens" },
    })
    Store.Append({
        char = CHAR_MAIN, econ = ECON, type = "CRAFT", itemID = 10504, qty = 2,
        total = 0, cogs = 0, time = tP2 - 1200,
        extra = { spellID = 12717, name = "Green Lens" },
    })

    local recP2 = {
        key = "p2_green_lens", spellID = 12717, name = "Green Lens", outputItemID = 10504,
        reagents = { { itemID = 4304, qty = 8 } },
    }
    local origBySpell = ns.RECIPES_BY_SPELL
    local origByOutput = ns.RECIPES_BY_OUTPUT
    local origResolveRg = ns.ResolveRecipeReagents
    local origGetCanonP2 = ns.GetCanonicalItemPrice
    local origGetVendorP2 = ns.GetVendorBuyPrice
    local origTrend7d = ns.MarketScan and ns.MarketScan.GetItemTrend7d
    local origGetMoney = _G.GetMoney
    local origGetPriceRev = ns.GetPriceDataRevision
    local origIterDays = Store.IterDays
    local origPfSeries = Model and Model.PortfolioSeries
    local origModelCompute = Model and Model.Compute
    local origBriefInvCache = Brief.InvalidateCache

    local fakeGold = 600000
    local fakePriceRev = 900
    local fakeFreshness = "1m ago"
    local rgCostCalls = 0
    local iterCalls = 0
    local pfSeriesCalls = 0
    local pfLastOpts = nil
    local modelComputePfCalls = 0

    _G.GetMoney = function() return fakeGold end
    ns.GetPriceDataRevision = function() return fakePriceRev end
    ns.RECIPES_BY_SPELL = { [12717] = recP2 }
    ns.RECIPES_BY_OUTPUT = { [10504] = { recP2 } }
    ns.ResolveRecipeReagents = function(r) return r.reagents end
    ns.GetVendorBuyPrice = function() return nil, false end
    ns.GetCanonicalItemPrice = function(id, ek)
        rgCostCalls = rgCostCalls + 1
        if ek == ECON and id == 4304 then return { price = 600, source = "Live AH", listed = 20, isAbsent = false } end
        return { price = nil, listed = 0, isAbsent = true }
    end
    local curDayP2 = math.floor(tP2 / 86400)
    ns.MarketScan = ns.MarketScan or {}
    ns.MarketScan.GetItemTrend7d = function(id)
        if id == 4304 then
            return {
                points = {
                    { d = curDayP2 - 2, price = 900 },
                    { d = curDayP2 - 1, price = 900 },
                    { d = curDayP2,     price = 600 },
                },
            }
        end
        return { points = {} }
    end
    Store.IterDays = function(...)
        iterCalls = iterCalls + 1
        return origIterDays(...)
    end
    if Model then
        Model.PortfolioSeries = function(opts)
            pfSeriesCalls = pfSeriesCalls + 1
            pfLastOpts = opts
            return origPfSeries(opts)
        end
        Model.Compute = function(kind, ...)
            if kind == "portfolio" then modelComputePfCalls = modelComputePfCalls + 1 end
            return origModelCompute(kind, ...)
        end
    end

    local hostP2 = CreateFrame("Frame", nil, UIParent)
    hostP2:SetSize(1400, 760)
    hostP2:Show()
    local viewP2 = Brief.Create(hostP2, {
        getEconKey = function() return ECON end,
        getFreshnessText = function() return fakeFreshness end,
    })
    viewP2:Layout(1400, 760)
    Brief.InvalidateCache()
    iterCalls, rgCostCalls, pfSeriesCalls, modelComputePfCalls = 0, 0, 0, 0
    viewP2:Show()
    viewP2:Refresh(false)
    local stP2 = viewP2:GetState()

    -- UI-033 (3): readPortfolio uses Model.PortfolioSeries(skipIntraday=true), never Model.Compute("portfolio")
    check(pfSeriesCalls == 1 and modelComputePfCalls == 0
        and pfLastOpts and pfLastOpts.char == "all" and pfLastOpts.skipIntraday == true,
        string.format("UI-033: readPortfolio uses Model.PortfolioSeries(skipIntraday=true) (pf=%d, compute=%d)",
            pfSeriesCalls, modelComputePfCalls))
    check(iterCalls >= 1 and rgCostCalls >= 1 and #(stP2.alerts or {}) >= 1,
        string.format("UI-033: cold Brief refresh populates ledger summary & reagent drops (iter=%d, rg=%d, alerts=%d)",
            iterCalls, rgCostCalls, #(stP2.alerts or {})))

    -- UI-033 (1) & UI-034: freshness, mode, and width/height excluded from renderSig
    local sumWrapCalls, dropsWrapCalls = 0, 0
    local origCompSumP2 = Brief.ComputeAHSalesSummary
    local origCompDropsP2 = Brief.ComputeReagentPriceDrops
    Brief.ComputeAHSalesSummary = function(...) sumWrapCalls = sumWrapCalls + 1; return origCompSumP2(...) end
    Brief.ComputeReagentPriceDrops = function(...) dropsWrapCalls = dropsWrapCalls + 1; return origCompDropsP2(...) end

    -- Freshness tick updates metaPill text on fast-return with 0 rebuilds
    fakeFreshness = "2m ago"
    pfSeriesCalls, sumWrapCalls, dropsWrapCalls = 0, 0, 0
    viewP2:Refresh(false)
    local pillFs = viewP2.metaPill and (viewP2.metaPill.label or viewP2.metaPill.fs)
    local pillTxt = (pillFs and pillFs.GetText and pillFs:GetText()) or ""
    check(pillTxt == (ECON .. " | 2m ago") and sumWrapCalls == 0 and pfSeriesCalls == 0 and dropsWrapCalls == 0,
        "UI-033: freshness tick updates metaPill on fast-return with 0 rebuilds (pill=" .. tostring(pillTxt) .. ")")

    -- Mode toggle does NOT bust renderSig
    viewP2:SetMode("bloomberg", true)
    viewP2:Refresh(false)
    viewP2:SetMode("brief", true)
    viewP2:Refresh(false)
    check(sumWrapCalls == 0 and pfSeriesCalls == 0 and dropsWrapCalls == 0,
        "UI-034: SetMode does not bust Brief renderSig (sum=" .. tostring(sumWrapCalls) .. ")")

    -- Resize across compactKpi threshold (1400 -> 960 -> 1600) updates KPI labels in Layout with 0 Refresh rebuilds
    viewP2:Layout(960, 540)
    local compactWealthSub = viewP2.kpiWealth.subFs:GetText() or ""
    local compactBestSub = viewP2.kpiBest.subFs:GetText() or ""
    viewP2:Refresh(false)
    check(compactWealthSub:find("%d+/%d+/%d+%%") ~= nil and compactBestSub:find("%(Top ") ~= nil
        and sumWrapCalls == 0 and pfSeriesCalls == 0 and dropsWrapCalls == 0,
        "UI-033: compact Layout updates KPI labels without busting renderSig (" .. compactWealthSub .. " / " .. compactBestSub .. ")")

    viewP2:Layout(1600, 642)
    local wideWealthSub = viewP2.kpiWealth.subFs:GetText() or ""
    local wideBestSub = viewP2.kpiBest.subFs:GetText() or ""
    viewP2:Refresh(false)
    check(wideWealthSub:find("G %d+%% / Inv %d+%% / AH %d+%%") ~= nil and wideBestSub:find("| Top: ") ~= nil
        and sumWrapCalls == 0 and pfSeriesCalls == 0 and dropsWrapCalls == 0,
        "UI-033: wide Layout restores full KPI labels without busting renderSig (" .. wideWealthSub .. " / " .. wideBestSub .. ")")

    Brief.ComputeAHSalesSummary = origCompSumP2
    Brief.ComputeReagentPriceDrops = origCompDropsP2

    -- UI-033 (2) & (4): Snapshot Save (Store.version bump) & 1c gold change keep ahCache AND reagentDropsCache warm
    iterCalls, rgCostCalls = 0, 0
    local prevAccVer = Store.accountingVersion
    Store.SaveSnapshot(CHAR_MAIN, dP2, { gold = 600001, items = 250000, listed = 150000, econ = ECON, time = tP2 + 60 })
    fakeGold = 600001
    viewP2:Refresh(false)
    check(Store.accountingVersion == prevAccVer and iterCalls == 0 and rgCostCalls == 0,
        string.format("UI-033: SaveSnapshot + 1c gold refresh keeps ahCache and reagentDropsCache warm (iter=%d, rg=%d)",
            iterCalls, rgCostCalls))

    -- Hidden priceRev bump + OnShow preserves ahCache (0 IterDays) while re-evaluating reagentDropsCache
    viewP2:Hide()
    fakePriceRev = fakePriceRev + 1
    iterCalls, rgCostCalls = 0, 0
    viewP2:Show()
    check(iterCalls == 0 and rgCostCalls >= 1,
        string.format("UI-033: OnShow after priceRev bump preserves ahCache (iter=%d) and refreshes reagentDropsCache (rg=%d)",
            iterCalls, rgCostCalls))

    -- Store.Append(AH_SELL) bumps Store.accountingVersion and DOES rescan ahCache
    iterCalls = 0
    Store.Append({
        char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 10504, qty = 1,
        total = 42000, cogs = 15000, time = tP2 - 120,
        extra = { gross = 44210, fee = 2210, name = "Green Lens" },
    })
    viewP2:Refresh(false)
    check(iterCalls >= 1,
        "UI-033: AH_SELL accountingVersion bump invalidates ahCache and rescans ledger (iter=" .. tostring(iterCalls) .. ")")

    -- UI-033 (3) safety: readPortfolio zero-series GetMoney fallback NEVER mutates cached PortfolioSeries table
    local sharedZeroPf = { series = {}, intraday = {}, latestTotal = 0, latestGold = 0, latestItems = 0, latestListed = 0 }
    if Model then
        Model.PortfolioSeries = function() return sharedZeroPf end
    end
    fakeGold = 98765
    viewP2:Refresh(true)
    check(sharedZeroPf.latestTotal == 0 and sharedZeroPf.latestGold == 0
        and stP2.portfolio and stP2.portfolio.latestTotal == 98765 and stP2.portfolio.latestGold == 98765,
        "UI-033: readPortfolio GetMoney fallback returns fresh table without mutating cached PortfolioSeries")
    if Model then
        Model.PortfolioSeries = function(opts)
            pfSeriesCalls = pfSeriesCalls + 1
            pfLastOpts = opts
            return origPfSeries(opts)
        end
    end
    viewP2:Refresh(true)

    -- UI-034 (Brief half): Brief.Invalidate dedup across 2 views, view:Invalidate preserves caches, currency/range/wealthMode preserve ahCache
    local viewP2B = Brief.Create(hostP2, { getEconKey = function() return ECON end })
    viewP2B:Hide()
    local invCacheCalls = 0
    Brief.InvalidateCache = function(...)
        invCacheCalls = invCacheCalls + 1
        return origBriefInvCache(...)
    end

    Brief.Invalidate()
    check(invCacheCalls == 1 and stP2.lastRenderSig == nil and viewP2B:GetState().lastRenderSig == nil,
        string.format("UI-034: Brief.Invalidate() calls InvalidateCache once across 2 views (invCacheCalls=%d)", invCacheCalls))

    viewP2:Refresh(false)
    invCacheCalls = 0
    viewP2:Invalidate()
    check(invCacheCalls == 0 and stP2.lastRenderSig == nil,
        string.format("UI-034: view:Invalidate() clears renderSig with 0 module InvalidateCache calls (invCacheCalls=%d)", invCacheCalls))
    Brief.InvalidateCache = origBriefInvCache

    -- Currency invalidation preserves ahCache & reagentDropsCache AND avoids 2nd redraw when curCurRev already rendered
    viewP2:Refresh(false)
    iterCalls, rgCostCalls = 0, 0
    Brief.Invalidate("currency")
    viewP2:Invalidate("currency")
    check(stP2.lastRenderSig ~= nil,
        "UI-034: Brief.Invalidate('currency') + view:Invalidate('currency') preserve lastRenderSig when curCurRev already rendered")
    local origCompSumCur = Brief.ComputeAHSalesSummary
    local curSumCalls = 0
    Brief.ComputeAHSalesSummary = function(...) curSumCalls = curSumCalls + 1; return origCompSumCur(...) end
    viewP2:Refresh(false)
    Brief.ComputeAHSalesSummary = origCompSumCur
    check(curSumCalls == 0 and iterCalls == 0 and rgCostCalls == 0,
        string.format("UI-034: trailing Refresh(false) after currency invalidation skips duplicate rebuild (sum=%d, iter=%d, rg=%d)",
            curSumCalls, iterCalls, rgCostCalls))

    -- Actual currency revision bump + _OnCurrencyChanged keeps ahCache & reagentDropsCache warm (0 IterDays, 0 rgCost)
    iterCalls, rgCostCalls = 0, 0
    if Theme and Theme.BumpCurrencyRevision then Theme.BumpCurrencyRevision() end
    viewP2:_OnCurrencyChanged()
    Brief.Invalidate("currency")
    viewP2:Invalidate("currency")
    viewP2:Refresh(false)
    check(iterCalls == 0 and rgCostCalls == 0,
        string.format("UI-034: currency bump + _OnCurrencyChanged + Invalidate('currency') keeps ahCache & reagentDropsCache warm (iter=%d, rg=%d)",
            iterCalls, rgCostCalls))

    -- Range & wealthMode toggles keep raw-copper ahCache warm (0 InvalidateCache calls, 0 30d computeAHBase scans)
    local toggleInvCalls, toggleAhBaseIters = 0, 0
    Brief.InvalidateCache = function(...)
        toggleInvCalls = toggleInvCalls + 1
        return origBriefInvCache(...)
    end
    Store.IterDays = function(fromDay, toDay, fn, ...)
        if fromDay ~= dP2Prev then toggleAhBaseIters = toggleAhBaseIters + 1 end
        return origIterDays(fromDay, toDay, fn, ...)
    end
    viewP2:SetRange("14d", false)
    if viewP2.wealthToggle and viewP2.wealthToggle.SetActive then
        viewP2.wealthToggle:SetActive("daily", false)
        viewP2.wealthToggle:SetActive("hourly", false)
    end
    viewP2:SetRange("7d", false)
    Brief.InvalidateCache = origBriefInvCache
    Store.IterDays = origIterDays
    check(toggleInvCalls == 0 and toggleAhBaseIters == 0,
        string.format("UI-034: range & wealthMode toggles keep raw-copper ahCache warm (inv=%d, ahBaseIters=%d)",
            toggleInvCalls, toggleAhBaseIters))

    -- Cleanup
    viewP2B:Hide(); viewP2:Hide(); hostP2:Hide()
    ns.RECIPES_BY_SPELL = origBySpell
    ns.RECIPES_BY_OUTPUT = origByOutput
    ns.ResolveRecipeReagents = origResolveRg
    ns.GetCanonicalItemPrice = origGetCanonP2
    ns.GetVendorBuyPrice = origGetVendorP2
    if ns.MarketScan then ns.MarketScan.GetItemTrend7d = origTrend7d end
    _G.GetMoney = origGetMoney
    ns.GetPriceDataRevision = origGetPriceRev
    Store.IterDays = origIterDays
    if Model then
        Model.PortfolioSeries = origPfSeries
        Model.Compute = origModelCompute
    end
    Brief.InvalidateCache = origBriefInvCache
    Brief.InvalidateCache()
end

---------------------------------------------------------------------------------------------------
-- 18. Phase 3 Regression Tests: UI-047-Brief, UI-050-Brief, UI-051, UI-052, UI-053, UI-073
---------------------------------------------------------------------------------------------------
do
    local function localTime(y, m, d, hr, mn)
        return os.time({ year = y, month = m, day = d, hour = hr, min = mn or 0, sec = 0 })
    end

    -- (a) UI-047-Brief: sign suppression on rounded 0 + rounding at >=1000g & >=10s (clean carry)
    if Theme and Theme.ResetAllCurrencyConfig then Theme.ResetAllCurrencyConfig() end
    check(Brief.FormatCopper(0, true) == "0c" and Brief.FormatCopper(0, false) == "0c",
        "UI-047: FormatCopper(0) never emits +0c or -0c")
    check(Brief.FormatCopper(-0.3, false) == "0c" and Brief.FormatCopper(-0.4, true) == "0c"
        and Brief.FormatCopper(0.4, true) == "0c",
        "UI-047: FormatCopper suppresses sign when abs(v) rounds to 0c")
    check(Brief.FormatCopper(-0.6, false) == "-1c" and Brief.FormatCopper(999, false) == "9s 99c",
        "UI-047: FormatCopper preserves -1c and sub-10s copper (9s 99c)")
    check(Brief.FormatCopper(1049, false) == "10s" and Brief.FormatCopper(1050, false) == "11s"
        and Brief.FormatCopper(9949, false) == "99s" and Brief.FormatCopper(9950, false) == "1g",
        "UI-047: FormatCopper rounds hidden copper at >=10s and promotes 99s 50c -> 1g")
    check(Brief.FormatCopper(10249, false) == "1g 2s" and Brief.FormatCopper(10250, false) == "1g 3s"
        and Brief.FormatCopper(19950, false) == "2g" and Brief.FormatCopper(9999949, false) == "999g 99s"
        and Brief.FormatCopper(9999950, false) == "1,000g",
        "UI-047: FormatCopper rounds hidden copper at 1g..999g and promotes 999g 99s 50c -> 1,000g")
    check(Brief.FormatCopper(10004999, false) == "1,000g" and Brief.FormatCopper(10005000, false) == "1,001g"
        and Brief.FormatCopper(-10005000, true) == "-1,001g" and Brief.FormatCopper(10005000, true) == "+1,001g",
        "UI-047: FormatCopper rounds hidden silver at >=1000g (1000g 50s -> 1,001g)")

    -- (b) UI-050-Brief: civil-day DST safety, repeated DST fall-back hour disambiguation, epoch-hour dual-read,
    --     24h upper bound < curHourFloor + 3600, and deterministic recipe candidate tie-breaking
    resetLedger()
    do
        local origDayKey = Store.DayKey
        local origDate = _G.date
        -- Simulate a 25h DST fall-back day ("2026-11-01") at 23:30 where (now - 86400) still falls on "2026-11-01"
        -- and hour 01:00 repeats across two consecutive epoch hours!
        local tDstEnd = 1793593800 -- deterministic epoch representing 2026-11-01 23:30 local
        local curHrFloor = math.floor(tDstEnd / 3600) * 3600
        local start24 = curHrFloor - 23 * 3600
        local slotMap = {}
        -- Map 24 slots: slot 1 = 00:00, slot 2 = 01:00 (DST), slot 3 = 01:00 (STD repeat!), slots 4..24 = 02:00..22:00
        -- wait: at 23:30, 24 slots cover 01:00 (first) .. 23:00 (with 01:00 repeated at slot 1 & slot 2)
        for s = 1, 24 do
            local ts = start24 + (s - 1) * 3600
            local hr = (s <= 2) and 1 or (s - 1)
            slotMap[ts] = { day = "2026-11-01", hour = hr }
        end
        Store.DayKey = function(t)
            local f = math.floor((t or 0) / 3600) * 3600
            if slotMap[f] then return slotMap[f].day end
            if (t or 0) < start24 then return "2026-10-31" end
            return "2026-11-01"
        end
        _G.date = function(fmt, t)
            local f = math.floor((t or 0) / 3600) * 3600
            local m = slotMap[f]
            if m then
                if fmt == "%H" then return string.format("%02d", m.hour) end
                if fmt == "%Y-%m-%d" then return m.day end
                if fmt == "*t" then return { hour = m.hour, year = 2026, month = 11, day = 1 } end
            end
            return origDate and origDate(fmt, t) or os.date(fmt, t)
        end

        -- Seed epoch-hour intraday points for BOTH 01:00 DST (slot 1) and 01:00 STD (slot 2)
        Store.db.intradaySnaps = {
            ["2026-11-01"] = {
                points = {
                    [tostring(start24)] = { chars = { [CHAR_MAIN] = { gold = 100000, items = 0, listed = 0, econ = ECON } }, frozen = true },
                    [tostring(start24 + 3600)] = { chars = { [CHAR_MAIN] = { gold = 150000, items = 0, listed = 0, econ = ECON } }, frozen = true },
                },
            },
        }
        -- Seed AH_SELL on 2026-10-31 (yesterday), 2026-11-01 (today), AND a future-clock row (> curHrFloor + 3600)
        Store.db.days["2026-10-31"] = { r = {
            { char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 1, total = 30000, cogs = 10000, time = start24 - 7200, extra = { gross = 31579, fee = 1579, name = "Thick Leather" } },
        } }
        Store.db.days["2026-11-01"] = { r = {
            { char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 1, total = 50000, cogs = 10000, time = curHrFloor + 600, extra = { gross = 52632, fee = 2632, name = "Thick Leather" } },
            { char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 1, total = 900000, cogs = 0, time = curHrFloor + 7200, extra = { gross = 947368, fee = 47368, name = "Future Clock Sale" } },
        } }
        Brief.InvalidateCache()

        local sumDst = Brief.ComputeAHSalesSummary(ECON, "24h", tDstEnd)
        check(sumDst.todayKey == "2026-11-01" and sumDst.yesterdayKey == "2026-10-31",
            "UI-050: Civil-day shiftDayKey keeps yesterdayKey=2026-10-31 on 25h DST fall-back day (got " .. tostring(sumDst.yesterdayKey) .. ")")
        check(sumDst.yesterdayProfit == 20000,
            "UI-050: DST fall-back day reads 2026-10-31 yesterdayProfit=20000 (got " .. tostring(sumDst.yesterdayProfit) .. ")")
        check(sumDst.rangeSalesCount == 1 and sumDst.rangeTotalProfit == 40000,
            "UI-050: 24h range excludes future-clock row >= curHourFloor+3600 (cnt=" .. tostring(sumDst.rangeSalesCount) .. ", prof=" .. tostring(sumDst.rangeTotalProfit) .. ")")
        check(sumDst.hourlyBars[1].day == "2026-11-01 01:00" and sumDst.hourlyBars[2].day == "2026-11-01 01:00 #2",
            "UI-050: hourlyBars disambiguates repeated DST fall-back 01:00 hour (" .. tostring(sumDst.hourlyBars[1].day) .. " vs " .. tostring(sumDst.hourlyBars[2].day) .. ")")

        local wDst = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 200000 }, tDstEnd)
        check(wDst.usedIntradaySnaps == true and wDst.points[1].value == 100000 and wDst.points[2].value == 150000,
            "UI-050/AN-056: Dual-read epoch-hour keys map both repeated DST 01:00 slots independently (s1=" .. tostring(wDst.points[1].value) .. ", s2=" .. tostring(wDst.points[2].value) .. ")")
        check(wDst.points[1].day == "2026-11-01 01:00" and wDst.points[2].day == "2026-11-01 01:00 #2",
            "UI-050: Wealth hourly series disambiguates repeated DST fall-back point.day keys")

        local sum7Dst = Brief.ComputeAHSalesSummary(ECON, "7d", tDstEnd)
        check(#sum7Dst.dailyBars == 7 and sum7Dst.dailyBars[6].day == "2026-10-31" and sum7Dst.dailyBars[7].day == "2026-11-01",
            "UI-050: 7d dailyBars has distinct sequential calendar days across DST fall-back")

        Store.DayKey = origDayKey
        _G.date = origDate
        Brief.InvalidateCache()
    end

    -- (c) UI-051: Canonical character resolution via Model.ResolveCanonicalPortfolioChars (no legacy alias wealth cliff, filtered daily snaps)
    resetLedger()
    do
        local t51 = localTime(2026, 11, 18, 14, 30)
        local t51_12 = localTime(2026, 11, 18, 12, 0)
        local t51_13 = localTime(2026, 11, 18, 13, 0)
        local dk51 = Store.DayKey(t51)
        local dk51Prev = Store.DayKey(t51 - DAY_SEC)
        local canonChar = "Normal-Horde-Forever-Thrall Ironfist"
        local staleNoRealmAlias = "Normal-Horde--Thrall Ironfist"
        hostEnv.setFixtureNow(t51)

        -- Canonical char has newer wealth.at and full realm key (100g); stale "--" alias has higher stale gold (500g)
        Store.db.wealth = Store.db.wealth or {}
        Store.db.wealth[canonChar] = { at = t51 - 60, econ = ECON }
        Store.db.wealth[staleNoRealmAlias] = { at = t51 - 86400 * 10, econ = ECON }
        Store.db.intradaySnaps = {
            [dk51] = {
                points = {
                    [tostring(math.floor(t51_12 / 3600) * 3600)] = {
                        time = t51_12,
                        frozen = true,
                        chars = {
                            [canonChar] = { gold = 1000000, items = 0, listed = 0, econ = ECON },
                            [staleNoRealmAlias] = { gold = 5000000, items = 0, listed = 0, econ = ECON },
                        },
                    },
                    [tostring(math.floor(t51_13 / 3600) * 3600)] = {
                        time = t51_13,
                        frozen = true,
                        chars = {
                            [canonChar] = { gold = 1050000, items = 0, listed = 0, econ = ECON },
                            [staleNoRealmAlias] = { gold = 5000000, items = 0, listed = 0, econ = ECON },
                        },
                    },
                },
            },
        }
        local w51 = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 1100000 }, t51)
        check(w51.points[22].value == 1000000 and w51.points[23].value == 1050000 and w51.points[24].value == 1100000,
            "UI-051: Intraday series picks canonical full-realm char (100g/105g) instead of higher-gold stale '--' alias (500g), got "
            .. tostring(w51.points[22].value) .. "/" .. tostring(w51.points[23].value))

        -- Daily mode ignores backfilled ghost placeholder "Normal-Horde-Forever-Player" when real NH char has live snap
        Store.db.snaps = {
            [canonChar] = { [dk51Prev] = { gold = 900000, items = 0, listed = 0, econ = ECON, backfilled = false }, [dk51] = { gold = 1100000, items = 0, listed = 0, econ = ECON } },
            ["Normal-Horde-Forever-Player"] = { [dk51Prev] = { gold = 10000, items = 0, listed = 0, econ = ECON, backfilled = true } },
        }
        local d51 = Brief.BuildWealthChartSeries("daily", "7d", ECON, {
            series = {
                { day = dk51Prev, total = 900000, gold = 900000, items = 0, listed = 0 },
                { day = dk51, total = 1100000, gold = 1100000, items = 0, listed = 0 },
            },
            latestTotal = 1100000,
        }, t51)
        check(d51.isBackfilled == false and d51.points[1].isBackfilled == false and d51.points[1].pointKind == "snapshot",
            "UI-051: Daily mode ignores backfilled ghost placeholder when canonical char has live snapshot")
    end

    -- (d) UI-052: Cross-econ canonical pricing, hybrid vendor cap, medianPrice/totalSamples, ahItemFreq loss clamp, rounded unitSaved
    resetLedger()
    do
        local t52 = localTime(2026, 11, 18, 15, 0)
        hostEnv.setFixtureNow(t52)
        local origBySpell = ns.RECIPES_BY_SPELL
        local origByOut = ns.RECIPES_BY_OUTPUT
        local origResolveRg = ns.ResolveRecipeReagents
        local origGetCanon = ns.GetCanonicalItemPrice
        local origGetVendor = ns.GetVendorBuyPrice
        local origTrend7d = ns.MarketScan and ns.MarketScan.GetItemTrend7d
        local origHeat24 = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
        local origHeatMap = ns.Pricing and ns.Pricing.GetItemHeatmap

        local rec52 = {
            spellID = 52001, outputItemID = 52101, name = "UI052 Test Craft", numMade = 1,
            reagents = {
                { itemID = 52010, qty = 10 }, -- Hybrid vendor cap: vendor=1000, cur=800, hist=2000 -> cap=1000 (-20%, save=200*10=2000)
                { itemID = 52011, qty = 5 },  -- Hybrid vendor cap rejects small drop: vendor=1000, cur=950, hist=2000 -> -5% -> skip
                { itemID = 52012, qty = 1 },  -- Heat24h medianPrice vs bait avgPrice + totalSamples=1 >10x spike guard
                { itemID = 52013, qty = 1 },  -- Heat24h totalSamples=50 allows >10x drop, prefers medianPrice=1500 over avgPrice=9000
                { itemID = 52014, qty = 10 }, -- Rounded integer unitSaved (no float drift: base=1000.4 -> 1000, cur=800.6 -> 801 -> unitSaved=199, craftSaved=1990)
            },
        }
        ns.RECIPES_BY_SPELL = { [52001] = rec52 }
        ns.RECIPES_BY_OUTPUT = { [52101] = { rec52 } }
        ns.ResolveRecipeReagents = function(r) return r.reagents end
        ns.GetVendorBuyPrice = function(id)
            if id == 52010 or id == 52011 then return 1000, true end
            return nil, false
        end
        local seenEconByItem = {}
        ns.GetCanonicalItemPrice = function(id, ek)
            seenEconByItem[id] = ek
            if ek ~= "PvP-Alliance" then return { price = 1, listed = 99, isAbsent = false } end
            if id == 52010 then return { price = 800, source = "Live AH", listed = 20, isAbsent = false } end
            if id == 52011 then return { price = 950, source = "Live AH", listed = 20, isAbsent = false } end
            if id == 52012 then return { price = 100, source = "Live AH", listed = 20, isAbsent = false } end
            if id == 52013 then return { price = 100, source = "Live AH", listed = 20, isAbsent = false } end
            if id == 52014 then return { price = 800.6, source = "Live AH", listed = 20, isAbsent = false } end
            return { price = nil, listed = 0, isAbsent = true }
        end
        local curDay52 = math.floor(t52 / 86400)
        ns.MarketScan.GetItemTrend7d = function(id)
            if id == 52010 or id == 52011 then
                return { points = { { d = curDay52 - 2, price = 2000 }, { d = curDay52 - 1, price = 2000 } } }
            elseif id == 52014 then
                return { points = { { d = curDay52 - 2, price = 1000.4 }, { d = curDay52 - 1, price = 1000.4 } } }
            end
            return { points = {} }
        end
        ns.Pricing.GetItemHeatStrip24h = function(id)
            if id == 52012 then return { medianPrice = 5000, avgPrice = 9000, totalSamples = 1 } end
            if id == 52013 then return { medianPrice = 1500, avgPrice = 9000, totalSamples = 50 } end
            return nil
        end
        ns.Pricing.GetItemHeatmap = function() return nil end

        Store.Append({ char = CHAR_OTHER_ECON, econ = "PvP-Alliance", type = "CRAFT", itemID = 52101, qty = 3, total = 0, cogs = 0, time = t52 - 600, extra = { spellID = 52001, name = "UI052 Test Craft" } })
        -- Also record a loss AH_SELL with qty=200 -> ahItemFreq must weight by 1, NOT 200!
        Store.Append({ char = CHAR_OTHER_ECON, econ = "PvP-Alliance", type = "AH_SELL", itemID = 52101, qty = 200, total = 1000, cogs = 50000, time = t52 - 300, extra = { gross = 1053, fee = 53, name = "Loss Sale" } })
        Brief.InvalidateCache()

        local sum52 = Brief.ComputeAHSalesSummary("PvP-Alliance", "30d", t52)
        check(sum52.ahItemFreq[52101] == 1,
            "UI-052: Loss AH_SELL (profit <= 0, qty=200) weights ahItemFreq by 1 instead of qty (got " .. tostring(sum52.ahItemFreq[52101]) .. ")")

        local al52 = Brief.ComputeReagentPriceDrops("PvP-Alliance", t52)
        local byRg = {}
        for _, a in ipairs(al52) do byRg[a.reagentID] = a end
        check(seenEconByItem[52010] == "PvP-Alliance",
            "UI-052: ComputeReagentPriceDrops queries GetCanonicalItemPrice with target econKey (got " .. tostring(seenEconByItem[52010]) .. ")")
        check(byRg[52010] ~= nil and byRg[52010].baselineUnit == 1000 and byRg[52010].unitSaved == 200 and byRg[52010].craftSaved == 2000,
            "UI-052: Hybrid vendor reagent caps baselineUnit at vendorPrice=1000 (got base=" .. tostring(byRg[52010] and byRg[52010].baselineUnit) .. ")")
        check(byRg[52011] == nil,
            "UI-052: Hybrid vendor reagent rejects fake drop (-5% below vendor cap despite 2000c AH history)")
        check(byRg[52012] == nil,
            "UI-052: Heat24h totalSamples=1 enforces >10x single-sample spike guard")
        check(byRg[52013] ~= nil and byRg[52013].baselineUnit == 1500,
            "UI-052: Heat24h prefers medianPrice=1500 over bait avgPrice=9000 and honors totalSamples=50 (got " .. tostring(byRg[52013] and byRg[52013].baselineUnit) .. ")")
        check(byRg[52014] ~= nil and byRg[52014].baselineUnit == 1000 and byRg[52014].curUnit == 801
            and byRg[52014].unitSaved == 199 and byRg[52014].craftSaved == 1990,
            "UI-052: unitSaved & craftSaved computed from rounded integer copper with zero float drift (got unit="
            .. tostring(byRg[52014] and byRg[52014].unitSaved) .. ", craft=" .. tostring(byRg[52014] and byRg[52014].craftSaved) .. ")")

        ns.RECIPES_BY_SPELL = origBySpell
        ns.RECIPES_BY_OUTPUT = origByOut
        ns.ResolveRecipeReagents = origResolveRg
        ns.GetCanonicalItemPrice = origGetCanon
        ns.GetVendorBuyPrice = origGetVendor
        ns.MarketScan.GetItemTrend7d = origTrend7d
        ns.Pricing.GetItemHeatStrip24h = origHeat24
        ns.Pricing.GetItemHeatmap = origHeatMap
    end

    -- (e) UI-053: rowWealthDelta (external MONEY_TRANSFER, service CRAFT/MAIL_ITEM, no LOOT),
    --     AH_SELL e.gross==nil depositReturned subtraction, and KPI 3 wealth split (0/0/0% + largest-remainder 100%)
    resetLedger()
    do
        local t53 = localTime(2026, 11, 18, 16, 30)
        hostEnv.setFixtureNow(t53)
        -- External MONEY_TRANSFER (+5000c), internal MONEY_TRANSFER (+99999c -> ignored),
        -- service CRAFT (serviceExpensed=true, cogs=3000 -> -3000c), service MAIL_ITEM (output_out, cogs=2000 -> -2000c),
        -- LOOT (dropped from CASH_WEALTH_TYPES -> 0), AH_SELL without e.gross with depositReturned=200 & fee=500 & cogs=6000 & total=9700 -> gross=10000, profit=3500
        local dk53 = Store.DayKey(t53)
        Store.db.days[dk53] = Store.db.days[dk53] or { r = {} }
        local r53 = Store.db.days[dk53].r
        r53[#r53 + 1] = { char = CHAR_MAIN, econ = ECON, type = "MONEY_TRANSFER", itemID = 0, qty = 1, total = 5000, time = localTime(2026, 11, 18, 13, 10), extra = { internal = false } }
        r53[#r53 + 1] = { char = CHAR_MAIN, econ = ECON, type = "MONEY_TRANSFER", itemID = 0, qty = 1, total = 99999, time = localTime(2026, 11, 18, 13, 20), extra = { internal = true } }
        r53[#r53 + 1] = { char = CHAR_MAIN, econ = ECON, type = "CRAFT", itemID = 10504, qty = 1, total = 0, cogs = 3000, time = localTime(2026, 11, 18, 14, 10), extra = { serviceExpensed = true, serviceGroup = "svc1", serviceRole = "craft" } }
        r53[#r53 + 1] = { char = CHAR_MAIN, econ = ECON, type = "MAIL_ITEM", itemID = 10505, qty = 1, total = 0, cogs = 2000, time = localTime(2026, 11, 18, 14, 20), extra = { serviceGroup = "svc2", serviceRole = "output_out" } }
        r53[#r53 + 1] = { char = CHAR_MAIN, econ = ECON, type = "LOOT", itemID = 4304, qty = 1, total = 7777, time = localTime(2026, 11, 18, 14, 30), extra = {} }
        r53[#r53 + 1] = {
            char = CHAR_MAIN, econ = ECON, type = "AH_SELL", itemID = 4304, qty = 1,
            total = 9700, cogs = 6000, time = localTime(2026, 11, 18, 15, 10),
            extra = { fee = 500, depositReturned = 200, name = "Thick Leather" },
        }
        Store.accountingVersion = (Store.accountingVersion or 0) + 1
        Brief.InvalidateCache()

        local sum53 = Brief.ComputeAHSalesSummary(ECON, "24h", t53)
        check(sum53.todayProfit == 3500,
            "UI-053: AH_SELL e.gross==nil fallback subtracts e.depositReturned (expected 3500, got " .. tostring(sum53.todayProfit) .. ")")
        local w53 = Brief.BuildWealthChartSeries("hourly", "24h", ECON, { series = {}, latestTotal = 100000 }, t53)
        -- Slots for 16:30: slot 21 = 13:00 (+5000), slot 22 = 14:00 (-3000 -2000 = -5000, LOOT ignored), slot 23 = 15:00 (+3500)
        check(w53.points[21].delta == 5000,
            "UI-053: External MONEY_TRANSFER adds +5000 and internal MONEY_TRANSFER adds 0 (got " .. tostring(w53.points[21].delta) .. ")")
        check(w53.points[22].delta == -5000,
            "UI-053: serviceExpensed CRAFT (-3000) + service output_out MAIL_ITEM (-2000) and LOOT ignored (got " .. tostring(w53.points[22].delta) .. ")")
        check(w53.points[23].delta == 3500,
            "UI-053: rowWealthDelta AH_SELL fallback subtracts depositReturned (+3500, got " .. tostring(w53.points[23].delta) .. ")")
    end

    -- (f) UI-053 KPI 3 splits + UI-073 Brief Chart fixes (rangeChange/summaryColor, exact 24h KPI on multi-day gap,
    --     _afterLayout wiring, deferThemeRedraw=true, profitChart emptyText, allocation-free formatTooltip)
    resetLedger()
    do
        local t73 = localTime(2026, 11, 20, 15, 0)
        hostEnv.setFixtureNow(t73)
        local origPf73 = Model and Model.PortfolioSeries
        local origGM73 = _G.GetMoney
        local mockPort73 = { series = {}, latestTotal = 0, latestGold = 0, latestItems = 0, latestListed = 0 }
        _G.GetMoney = function() return 0 end
        if Model then Model.PortfolioSeries = function() return mockPort73 end end

        local host73 = CreateFrame("Frame", "MMTestBriefP3Host", UIParent)
        host73:SetSize(1360, 760)
        host73:Show()
        local view73 = Brief.Create(host73, { getEconKey = function() return ECON end })
        view73:Layout(1360, 760)
        view73:Show()

        -- UI-073 (3): deferThemeRedraw == true on both charts
        check(view73.profitChart._deferThemeRedraw == true and view73.wealthChart._deferThemeRedraw == true,
            "UI-073: profitChart and wealthChart enable deferThemeRedraw=true")
        -- UI-073 (2): wealthChart._afterLayout wired so internal Chart:Layout keeps summary left of wealthToggle
        check(type(view73.wealthChart._afterLayout) == "function",
            "UI-073: wealthChart._afterLayout wired to anchorWealthChartHeader")
        view73.wealthChart:Layout(540, 180)
        local sumPt = view73.wealthChart.summary._points and view73.wealthChart.summary._points[1]
        check(sumPt and sumPt[1] == "RIGHT" and sumPt[2] == view73.wealthToggle.frame and sumPt[3] == "LEFT",
            "UI-073: internal wealthChart:Layout re-anchors summary to LEFT of wealthToggle")

        -- Zero wealth -> KPI 3 split 0/0/0% AND 0 AH sales -> profitChart shows emptyText
        view73:Refresh(true, t73)
        local st73 = view73:GetState()
        check(st73._wealthSplit and st73._wealthSplit.g == 0 and st73._wealthSplit.i == 0 and st73._wealthSplit.l == 0,
            "UI-053: Zero wealth renders 0/0/0% split instead of 0/0/100%")
        check(view73.profitChart.empty and view73.profitChart.empty:IsShown() and view73.profitChart._barCount == 0,
            "UI-073: profitChart passes {} and displays emptyText when rangeSalesCount == 0")

        -- 50.5% / 49.5% / 0% split -> largest-remainder sums to exact 100% (51/49/0%, NOT 51/50/0%)
        -- Also multi-day gap (day-7 = 100g, day-0 = 150g, NO yesterdayKey!) -> rangeChange=+50g (green summaryColor), KPI 3 change24h=0 (NOT +50g!)
        local dk73Today = Store.DayKey(t73)
        local dk73Old = Store.DayKey(t73 - 7 * DAY_SEC)
        mockPort73 = {
            series = {
                { day = dk73Old,   total = 1000000, gold = 1000000, items = 0, listed = 0 },
                { day = dk73Today, total = 1500000, gold = 757500, items = 742500, listed = 0 },
            },
            latestTotal = 1500000, latestGold = 757500, latestItems = 742500, latestListed = 0,
        }
        st73.wealthMode = "daily"
        view73:SetRange("7d", true)
        view73:Refresh(true, t73)
        check(st73._wealthSplit.g + st73._wealthSplit.i + st73._wealthSplit.l == 100
            and st73._wealthSplit.g == 51 and st73._wealthSplit.i == 49 and st73._wealthSplit.l == 0,
            string.format("UI-053: Largest-remainder wealth split sums to 100%% (got %d/%d/%d%%)",
                st73._wealthSplit.g, st73._wealthSplit.i, st73._wealthSplit.l))
        check(st73.wealthSeries.rangeChange == 500000 and st73.wealthSeries.change24h == 0,
            string.format("UI-073: Multi-day gap separates rangeChange (+50g=%s) from exact 24h delta (0c=%s)",
                tostring(st73.wealthSeries.rangeChange), tostring(st73.wealthSeries.change24h)))
        check(view73.wealthChart.summary:GetText() == "+50g",
            "UI-073: Daily wealthChart.summary displays full-window rangeChange '+50g', got " .. tostring(view73.wealthChart.summary:GetText()))
        local sr, sg, sb = view73.wealthChart.summary:GetTextColor()
        local pal73 = Theme.GetActivePalette()
        check(math.abs((sg or 0) - (pal73.accentGreen[2] or 0.82)) < 0.05,
            "UI-073: Daily wealthChart.summary adopts green summaryColor matching positive curve")
        check(view73.wealthChart._lastSeries[1] and view73.wealthChart._lastSeries[1].colorKey == nil,
            "UI-073: Dead colorKey='blue' removed from wealthChart series")

        -- UI-073 (5): Allocation-free hover decoration: hit.tooltip stays hit._boundTooltip (0 per-redraw wrapper closures)
        local hit1 = view73.wealthChart._hits and view73.wealthChart._hits[1]
        check(hit1 and hit1.tooltip == hit1._boundTooltip and hit1._wealthTipFn == nil,
            "UI-073: wealthChart uses shared formatTooltip with 0 per-point tooltip wrapper closures")
        local tipLines73 = {}
        hit1.tooltip({
            AddLine = function(_, txt) tipLines73[#tipLines73 + 1] = tostring(txt) end,
            AddDoubleLine = function(_, l, r) tipLines73[#tipLines73 + 1] = tostring(l) .. "=" .. tostring(r) end,
        })
        local joinedTip73 = table.concat(tipLines73, " | ")
        check(joinedTip73:find("Total Wealth", 1, true) ~= nil and joinedTip73:find("Live recorded snapshot", 1, true) ~= nil,
            "UI-073: formatTooltip renders Total Wealth value and point hoverNote cleanly (" .. joinedTip73 .. ")")

        view73:Hide(); host73:Hide()
        if Model then Model.PortfolioSeries = origPf73 end
        _G.GetMoney = origGM73
    end
end

---------------------------------------------------------------------------------------------------
-- 19. Phase 5 Regression Tests: UI-101 & UI-102
---------------------------------------------------------------------------------------------------
do
    resetLedger()
    local t101 = os.time({ year = 2026, month = 11, day = 21, hour = 14, min = 0, sec = 0 })
    hostEnv.setFixtureNow(t101)
    local origPf = Model and Model.PortfolioSeries
    local origGM = _G.GetMoney
    local mockPort = { series = {}, latestTotal = 500000, latestGold = 500000, latestItems = 0, latestListed = 0 }
    _G.GetMoney = function() return 500000 end
    if Model then Model.PortfolioSeries = function() return mockPort end end

    local host5 = CreateFrame("Frame", "MMTestBriefP5Host", UIParent)
    host5:SetSize(1036, 612)
    host5:Show()
    local view5 = Brief.Create(host5, {
        getEconKey = function() return ECON end,
        getPlayerName = function() return "VeryLongCharacterNameForTruncationCheck" end,
    })
    view5:Layout(1036, 612)
    view5:Show()
    view5:Refresh(true, t101)
    local st5 = view5:GetState()

    -- UI-101: GetUnboundedStringWidth / SetWidth(0) in fitBannerHeader & anchorWealthChartHeader + ApplyTheme calls fitBannerHeader
    local gFs = view5.greetingFs
    local origGetStrW = gFs.GetStringWidth
    local origGetUnb = gFs.GetUnboundedStringWidth
    local origSetW = gFs.SetWidth
    local clampedW = 0
    local setWidthCalls = 0
    gFs.SetWidth = function(self, w)
        setWidthCalls = setWidthCalls + 1
        clampedW = w or 0
        return origSetW(self, w)
    end
    gFs.GetStringWidth = function(self)
        if clampedW > 0 then return math.min(600, clampedW) end
        return 600
    end
    gFs.GetUnboundedStringWidth = function() return 600 end
    view5:Layout(1036, 612)
    local wPass1 = clampedW
    view5:Layout(1036, 612)
    local wPass2 = clampedW
    check(wPass1 > 0 and wPass1 == wPass2,
        "UI-101: fitBannerHeader stays consistently clamped across consecutive passes (p1=" .. tostring(wPass1) .. ", p2=" .. tostring(wPass2) .. ")")
    setWidthCalls = 0
    view5:ApplyTheme()
    check(setWidthCalls >= 1, "UI-101: view:ApplyTheme() invokes fitBannerHeader()")
    gFs.GetStringWidth = origGetStrW
    gFs.GetUnboundedStringWidth = origGetUnb
    gFs.SetWidth = origSetW

    local sFs = view5.wealthChart.summary
    local origSSetW = sFs.SetWidth
    local origSGetW = sFs.GetStringWidth
    local origSUnb = sFs.GetUnboundedStringWidth
    local sW = 0
    sFs.SetWidth = function(self, w) sW = w or 0; return origSSetW(self, w) end
    sFs.GetStringWidth = function() return 78 end
    sFs.GetUnboundedStringWidth = function() return 100 end
    view5:Layout(1280, 720)
    local sw1 = sW
    view5:Layout(1280, 720)
    local sw2 = sW
    check(sw1 >= 100 and sw1 == sw2,
        "UI-101: anchorWealthChartHeader measures unbounded width without under-sizing (sw1=" .. tostring(sw1) .. ", sw2=" .. tostring(sw2) .. ")")
    sFs.SetWidth = origSSetW
    sFs.GetStringWidth = origSGetW
    sFs.GetUnboundedStringWidth = origSUnb

    -- UI-102 (1): view:SetRange reconciles state.wealthMode & daily toggle dimmed/explained when < 2 daily snapshots
    view5:SetRange("24h", true)
    check(st5.wealthMode == "hourly", "UI-102: SetRange('24h', true) reconciles state.wealthMode='hourly' (got " .. tostring(st5.wealthMode) .. ")")
    view5:SetRange("7d", true)
    check(st5.wealthMode == "auto", "UI-102: SetRange('7d', true) reconciles state.wealthMode='auto' (got " .. tostring(st5.wealthMode) .. ")")
    view5:Refresh(true, t101)
    local dailyBtn = view5.wealthToggle and view5.wealthToggle.buttons and view5.wealthToggle.buttons.daily
    check(dailyBtn and dailyBtn._dailyUnavailable == true and (dailyBtn:GetAlpha() or 1) < 0.8,
        "UI-102: wealthToggle.buttons.daily dimmed when < 2 daily snapshots exist")
    if view5.wealthToggle and view5.wealthToggle.SetActive then
        view5.wealthToggle:SetActive("daily", false)
    end
    check(st5.wealthMode == "hourly",
        "UI-102: clicking Daily with < 2 snapshots snaps back to hourly without leaving wealthMode='daily'")
    local origGT5 = _G.GameTooltip
    local clearLinesCount = 0
    local tipLines5 = {}
    _G.GameTooltip = {
        SetOwner = function() tipLines5 = {} end,
        ClearLines = function() clearLinesCount = clearLinesCount + 1; tipLines5 = {} end,
        AddLine = function(_, txt) tipLines5[#tipLines5 + 1] = tostring(txt) end,
        AddDoubleLine = function(_, l, r) tipLines5[#tipLines5 + 1] = tostring(l) .. "=" .. tostring(r) end,
        Show = function() end,
        Hide = function() end,
    }
    if dailyBtn and dailyBtn.GetScript and dailyBtn:GetScript("OnEnter") then
        dailyBtn:GetScript("OnEnter")(dailyBtn)
    end
    local dailyTipJoined = table.concat(tipLines5, " | ")
    check(dailyTipJoined:find("at least 2 daily snapshots", 1, true) ~= nil,
        "UI-102: daily toggle tooltip explains 2-snapshot requirement (" .. dailyTipJoined .. ")")

    -- UI-102 (2): Warcraft kpi_bg plate + tile/texCoord reset in createCardFrame:PaintCard
    local origSkin5 = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
    local origMode5 = Theme and Theme.GetMode and Theme.GetMode() or "dark"
    if Theme and Theme.SetSkin then
        Theme.SetSkin("goblin", false)
        view5:ApplyTheme()
        check(view5.kpiToday._skinBg and view5.kpiToday._skinBg:IsShown(),
            "UI-102: Warcraft skin shows kpi_bg plate on Brief cards")
        Theme.SetSkin("standard", false)
        Theme.SetMode(origMode5, false)
        view5:ApplyTheme()
        check(view5.kpiToday._skinBg and not view5.kpiToday._skinBg:IsShown(),
            "UI-102: Standard skin hides kpi_bg plate on Brief cards")
        Theme.SetSkin(origSkin5, false)
    end

    -- UI-102 (3): rangeSeg widths 36/34/38/38
    local rBtns = view5.rangeSeg and view5.rangeSeg.buttons
    check(rBtns and rBtns["24h"]:GetWidth() >= 36 and rBtns["7d"]:GetWidth() >= 34
        and rBtns["14d"]:GetWidth() >= 38 and rBtns["30d"]:GetWidth() >= 38,
        "UI-102: Brief rangeSeg buttons meet 36/34/38/38 minimum widths")

    -- UI-102 (4): empty kpiBest & bestSaleStrip suppress click highlights on OnEnter
    view5.kpiBest.clickBtn:GetScript("OnEnter")(view5.kpiBest.clickBtn)
    check(not view5.kpiBest.clickBtn.hl:IsShown(),
        "UI-102: empty kpiBest suppresses hover highlight")
    view5.bestPanel.bestSaleStrip:GetScript("OnEnter")(view5.bestPanel.bestSaleStrip)
    check(not view5.bestPanel.bestSaleStrip.hl:IsShown(),
        "UI-102: empty bestSaleStrip suppresses hover highlight")

    -- UI-102 (5) & (6): All 5 manual OnEnter handlers call GameTooltip:ClearLines() + Shift-click restores saveFs on OnLeave
    local origShift = _G.IsShiftKeyDown
    st5.summary = {
        bestItem = { itemID = 4304, name = "Thick Leather", profit = 50000, qty = 5 },
        bestSingleSale = { itemID = 4304, name = "Thick Leather", profit = 25000, qty = 2, gross = 30000, fee = 1500, cogs = 3500 },
        recentSales = { { itemID = 4304, name = "Thick Leather", profit = 25000, qty = 2, gross = 30000, fee = 1500, cogs = 3500 } },
        topItems = { { itemID = 4304, name = "Thick Leather", profit = 50000, qty = 5, salesCount = 2 } },
    }
    local alertRow = view5.alertsPanel.rows[1]
    alertRow._alert = {
        recipeName = "Craft", reagentName = "Leather", reagentID = 4304, reagentQty = 4,
        baselineUnit = 1000, curUnit = 700, dropPct = -30, craftSaved = 1200,
    }
    alertRow.saveFs:SetText("-12s cost")
    local saleRow = view5.salesPanel.rows[1]
    saleRow._sale = st5.summary.recentSales[1]
    local bestRow = view5.bestPanel.rows[1]
    bestRow._item = st5.summary.topItems[1]

    clearLinesCount = 0
    view5.kpiBest.clickBtn:GetScript("OnEnter")(view5.kpiBest.clickBtn)
    alertRow:GetScript("OnEnter")(alertRow)
    saleRow:GetScript("OnEnter")(saleRow)
    view5.bestPanel.bestSaleStrip:GetScript("OnEnter")(view5.bestPanel.bestSaleStrip)
    bestRow:GetScript("OnEnter")(bestRow)
    check(clearLinesCount == 5,
        "UI-102: all 5 manual OnEnter handlers call GameTooltip:ClearLines() (got " .. tostring(clearLinesCount) .. ")")

    _G.IsShiftKeyDown = function() return true end
    local origAddCart = ns.app and ns.app.addUnifiedShoppingItem
    ns.app = ns.app or {}
    ns.app.addUnifiedShoppingItem = function() return true end
    alertRow:GetScript("OnClick")(alertRow, "LeftButton")
    check(alertRow.saveFs:GetText() == "Added x4",
        "UI-102: Shift-click sets temporary 'Added x4' feedback on saveFs")
    alertRow:GetScript("OnLeave")(alertRow)
    check(alertRow.saveFs:GetText() ~= "Added x4" and tostring(alertRow.saveFs:GetText()):find("cost", 1, true) ~= nil,
        "UI-102: OnLeave restores saveFs savings text after Shift-click (got '" .. tostring(alertRow.saveFs:GetText()) .. "')")

    ns.app.addUnifiedShoppingItem = origAddCart
    _G.IsShiftKeyDown = origShift
    _G.GameTooltip = origGT5
    view5:Hide(); host5:Hide()
    if Model then Model.PortfolioSeries = origPf end
    _G.GetMoney = origGM
end

print("PASS dashboard_brief: " .. tostring(hostEnv.assertions()) .. " assertions, 0 failures")
