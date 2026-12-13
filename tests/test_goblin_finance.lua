-- Comprehensive Verification Suite for Goblin Finance (Pure ASCII Lua 5.1)
-- Verifies:
--   1. Lua 5.1 bytecode caps (locals <= 150, upvalues <= 40), pure ASCII, and zero OnUpdate across all 6 files
--   2. Indicator math parity (SMA, EMA, BB, VWAP, Wilder RSI incl. flat=50, sparse #t guards, Stochastic, MACD + crosses, Correlation, PCA, RRG, Squarify, floor-clamped Pivots)
--   3. 100% real-data pipeline seeded with h24 (24 hourly pts), h7d (8 daily pts), depth (6 Ask tiers + dup-tier merge), vel, and 16-day RealmMarketModel macro
--      - 35 flagships across 8 sectors including WEAP #7961 Phantom Blade (zero #22383 Sageblade)
--      - Zero fake bids: orderBook.isAskOnly == true, #bids == 0, #asks >= 3, resetToMktCostG, flipResetCostG, isFlipProfitable, marketAvg7d
--      - Uniform 4H aggregation (zero daily-bar splicing, normalized partial-bucket rvol), lookback abstention (vote=nil/N/A), zero -0.00, positive pivots
--      - Honest Craft Arb (zero fake hardcoded gold outputs, live recipes + cooldown tagging), Dual-Layer Catalyst + Economic Guardrail (verdictCtx, 50g cap, 5% AH cut)
--      - Zero NaN/Inf across all indicators, 8-sector JdK RRG (no hardcoded phase circle), 8x8 Pearson correlation (24H | 7D | ALL with 16D macro grid != 7D, SECTORS | ITEMS)
--   4. Verified WoW: Forever Economic Calendar (chronological LIVE-first/diffSec sort, zero AQ40/BWL/Molten Core, pre/post Dec 9/10 launch, EU/US reset, Questie DMF, Winter Veil thru Jan 2 23:59:59, sectorList, newsBrief)
--   5. Charts anti-aliasing (diagonal line_soft.tga + _vertexColor vs axis-aligned solid _colorTexture), showS1 suppression, 3-zone DepthPane + right-edge 7D AVG anchor, Treemap dynamic headers, Corr hidden unused cells
--   6. Host integration, header (_brandTitle == nil, GOBLIN FINANCE pill, "No matching items or tickers found", 3-arg OpenDeepDive tfKey forwarding, Hide() tooltip cleanup)
--   7. View 1 UI (Black Lotus 12.51g inline price, 8 sector rows + responsive ticks, Realm Breadth, Hero dual pills, Movers chgPct polarity & 64px pill, SALT compact CD ROI, chronological Calendar)
--   8. View 2 UI (synced TECH 1H/1D with 0/35 Deep Dive clashes, SALT compact g CD, TURN/STK sellThrough sort, KPI Card 1 Up/Flat/Dn footer parity, RRG _subFs hide & 3+N regime cap, Treemap CLOTH header, screener paging)
--   9. Deep Dive UI (CHART TREND header, _ctxStrip, live _livePill, hidden duplicate _backBtn, Ask #1 merged qty parity, TOP N TIERS badge, amber 5% FEE ZONE bar, continuous _dashLine pivot swatch & FLOOR clamping, Box 3)
--  10. View persistence, Deep Dive return flow, search autocomplete, zero redraw & hover allocations, zero runtime OnUpdate, and Stage 4 regressions

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local check = hostEnv.check
local addonDir = hostEnv.addonDir

local GF_FILES = {
    "GoblinFinanceModel.lua",
    "GoblinFinanceCharts.lua",
    "GoblinFinanceTop20.lua",
    "UI_GoblinFinanceView1.lua",
    "UI_GoblinFinanceView2.lua",
    "UI_GoblinFinanceDeepDive.lua",
    "UI_GoblinFinanceTop20.lua",
    "UI_GoblinFinance.lua",
}

local function approxEq(a, b, tol)
    if type(a) ~= "number" or type(b) ~= "number" then return false end
    return math.abs(a - b) <= (tol or 1e-4)
end

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function checkFiniteArray(arr, expectedLen, label)
    check(type(arr) == "table", label .. " is a table")
    if expectedLen then
        check(#arr == expectedLen, string.format("%s length == %d (got %d)", label, expectedLen, #arr))
    end
    for i = 1, #arr do
        check(isFinite(arr[i]), string.format("%s[%d] is finite (got %s)", label, i, tostring(arr[i])))
    end
end

local function checkFiniteWarmupArray(arr, nBars, period, isGated, label)
    check(type(arr) == "table", label .. " is a table")
    if isGated and nBars < period then
        check(next(arr) == nil, string.format("%s is empty {} when nBars=%d < %d", label, nBars, period))
        return
    end
    if nBars >= period then
        for i = 1, period - 1 do
            check(arr[i] == nil, string.format("%s[%d] is nil during warmup (period=%d)", label, i, period))
        end
        for i = period, nBars do
            check(isFinite(arr[i]), string.format("%s[%d] is finite after warmup (got %s)", label, i, tostring(arr[i])))
        end
    else
        for i = 1, nBars do
            check(isFinite(arr[i]), string.format("%s[%d] is finite (unseeded < %d, got %s)", label, i, period, tostring(arr[i])))
        end
    end
end

local function stripWoWColors(s)
    return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function countAllRegions()
    local total = 0
    for i = 1, #createdFrames do
        local f = createdFrames[i]
        if f and type(f._regions) == "table" then
            total = total + #f._regions
        end
    end
    return total
end

local function isDescendantOf(frame, ancestor)
    local cur = frame
    local guard = 0
    while cur and guard < 32 do
        if cur == ancestor then return true end
        cur = (cur.GetParent and cur:GetParent()) or cur._parent
        guard = guard + 1
    end
    return false
end

local B32_DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
local function encodeBase32(n)
    n = math.floor(tonumber(n) or 0)
    if n <= 0 then return "0" end
    local out = {}
    while n > 0 do
        local rem = n % 32
        out[#out + 1] = B32_DIGITS:sub(rem + 1, rem + 1)
        n = math.floor(n / 32)
    end
    for i = 1, math.floor(#out / 2) do
        out[i], out[#out - i + 1] = out[#out - i + 1], out[i]
    end
    return table.concat(out)
end

---------------------------------------------------------------------------------------------------
-- 1. Lua 5.1 Bytecode Limit Inspector (<= 150 locals, <= 40 upvalues), Pure ASCII & Zero OnUpdate
---------------------------------------------------------------------------------------------------
local function inspectLua51Bytecode(filePath)
    local fn, err = loadfile(filePath)
    check(fn ~= nil, "compile " .. filePath .. ": " .. tostring(err))
    local dump = string.dump(fn)
    check(dump:sub(1, 4) == "\27Lua" and dump:byte(5) == 0x51, "Lua 5.1 bytecode header for " .. filePath)
    local intSize = dump:byte(8)
    local sizeT = dump:byte(9)
    local instSize = dump:byte(10)
    local numSize = dump:byte(11)
    local pos = 13

    local function readU8()
        local b = dump:byte(pos)
        pos = pos + 1
        return b
    end
    local function readInt(sz)
        local v = 0
        for i = 0, sz - 1 do
            v = v + dump:byte(pos + i) * (256 ^ i)
        end
        pos = pos + sz
        return v
    end
    local function skipStr()
        local len = readInt(sizeT)
        pos = pos + len
    end

    local maxLocals = 0
    local maxUpvalues = 0
    local maxStack = 0
    local protoCount = 0

    local function readProto()
        protoCount = protoCount + 1
        skipStr()
        readInt(intSize)
        readInt(intSize)
        local nups = readU8()
        local numparams = readU8()
        readU8()
        local stackSize = readU8()
        if nups > maxUpvalues then maxUpvalues = nups end
        if stackSize > maxStack then maxStack = stackSize end

        local codeN = readInt(intSize)
        pos = pos + codeN * instSize
        local constN = readInt(intSize)
        for _ = 1, constN do
            local t = readU8()
            if t == 1 then
                pos = pos + 1
            elseif t == 3 then
                pos = pos + numSize
            elseif t == 4 then
                skipStr()
            end
        end
        local subN = readInt(intSize)
        for _ = 1, subN do
            readProto()
        end
        local lineN = readInt(intSize)
        pos = pos + lineN * intSize
        local locN = readInt(intSize)
        local events = {}
        for _ = 1, locN do
            skipStr()
            local spc = readInt(intSize)
            local epc = readInt(intSize)
            events[#events + 1] = { pc = spc, d = 1 }
            events[#events + 1] = { pc = epc + 1, d = -1 }
        end
        table.sort(events, function(a, b)
            if a.pc ~= b.pc then return a.pc < b.pc end
            return a.d < b.d
        end)
        local cur = numparams
        if cur > maxLocals then maxLocals = cur end
        for i = 1, #events do
            cur = cur + events[i].d
            if cur > maxLocals then maxLocals = cur end
        end
        local upNameN = readInt(intSize)
        for _ = 1, upNameN do
            skipStr()
        end
    end

    readProto()
    return {
        protos = protoCount,
        maxLocals = maxLocals,
        maxUpvalues = maxUpvalues,
        maxStack = maxStack,
    }
end

local bcSummary = {}
local modelSource = ""
local deepSource = ""
for _, fname in ipairs(GF_FILES) do
    local fullPath = addonDir .. fname
    local fh = io.open(fullPath, "rb")
    check(fh ~= nil, "Goblin Finance file exists: " .. fname)
    local src = fh:read("*a")
    fh:close()
    if fname == "GoblinFinanceModel.lua" then
        modelSource = src
    elseif fname == "UI_GoblinFinanceDeepDive.lua" then
        deepSource = src
    end

    local nonAscii = 0
    for i = 1, #src do
        if src:byte(i) >= 128 then
            nonAscii = nonAscii + 1
        end
    end
    check(nonAscii == 0, fname .. " is pure ASCII (non-ASCII bytes=" .. tostring(nonAscii) .. ")")
    check(not src:match('SetScript%s*%(%s*["\']OnUpdate["\']'), fname .. " has zero SetScript OnUpdate")
    check(not src:match('HookScript%s*%(%s*["\']OnUpdate["\']'), fname .. " has zero HookScript OnUpdate")

    local bc = inspectLua51Bytecode(fullPath)
    check(bc.maxLocals <= 150, string.format("%s maxLocals <= 150 (got %d)", fname, bc.maxLocals))
    check(bc.maxUpvalues <= 40, string.format("%s maxUpvalues <= 40 (got %d)", fname, bc.maxUpvalues))
    bcSummary[#bcSummary + 1] = string.format("%s=%d/%d", fname:gsub("%.lua$", ""), bc.maxLocals, bc.maxUpvalues)
end

-- Source hygiene checks: zero hardcoded RRG phase circle, zero legacy raids, zero hardcoded RAID PEAK
check(not modelSource:match("phase%s*="), "GoblinFinanceModel.lua contains zero hardcoded RRG phase circle angles")
check(not modelSource:find("AQ40", 1, true), "GoblinFinanceModel.lua contains zero AQ40 references")
check(not modelSource:find("BWL", 1, true), "GoblinFinanceModel.lua contains zero BWL references")
check(not modelSource:find("Molten Core", 1, true), "GoblinFinanceModel.lua contains zero Molten Core references")
check(not deepSource:find("RAID PEAK", 1, true), "UI_GoblinFinanceDeepDive.lua contains zero hardcoded 'RAID PEAK' string")

-- Ensure all modules are loaded in ns (host_fixture loads TOC order automatically)
local Model = ns.GoblinFinanceModel
local Charts = ns.GoblinFinanceCharts
local View1 = ns.GoblinFinanceView1
local View2 = ns.GoblinFinanceView2
local DeepDive = ns.GoblinFinanceDeepDive
local Shell = ns.GoblinFinanceUI
local app = ns.app

check(type(Model) == "table", "ns.GoblinFinanceModel loaded")
check(type(Charts) == "table", "ns.GoblinFinanceCharts loaded")
check(type(View1) == "table" and type(View1.Create) == "function", "ns.GoblinFinanceView1 loaded")
check(type(View2) == "table" and type(View2.Create) == "function", "ns.GoblinFinanceView2 loaded")
check(type(DeepDive) == "table" and type(DeepDive.Create) == "function", "ns.GoblinFinanceDeepDive loaded")
check(type(Shell) == "table" and type(Shell.Create) == "function", "ns.GoblinFinanceUI loaded")

---------------------------------------------------------------------------------------------------
-- 2. Indicator Math Parity + Step 1C EGM Math Fixes (Flat WilderRSI=50, Sparse #t, Floor-Clamped Pivots)
---------------------------------------------------------------------------------------------------
local Ind = Model.Indicators
check(type(Ind) == "table", "GoblinFinanceModel.Indicators exported")

do
    local sma = Ind.SMA({ 10, 20, 30, 40, 50 }, 3)
    check(sma[1] == nil and sma[2] == nil, "SMA warmup indices are nil")
    check(approxEq(sma[3], 20.0, 1e-6) and approxEq(sma[4], 30.0, 1e-6) and approxEq(sma[5], 40.0, 1e-6), "SMA exact arithmetic mean parity")

    local emaLin = Ind.EMA({ 10, 20, 30, 40, 50 }, 3)
    check(emaLin[1] == nil and emaLin[2] == nil, "EMA warmup indices are nil")
    check(approxEq(emaLin[3], 20.0, 1e-6) and approxEq(emaLin[4], 30.0, 1e-6) and approxEq(emaLin[5], 40.0, 1e-6), "EMA linear series exact parity")
    local emaStep = Ind.EMA({ 10, 10, 10, 22 }, 3)
    check(approxEq(emaStep[3], 10.0, 1e-6) and approxEq(emaStep[4], 16.0, 1e-6), "EMA step update k=2/(n+1)=0.5 exact parity")

    local bb = Ind.BollingerBands({ 10, 14, 10, 14 }, 4, 2.0)
    check(approxEq(bb.mid[4], 12.0, 1e-6), "BB mid equals SMA")
    check(approxEq(bb.upper[4], 16.0, 1e-6), "BB upper equals mid + 2*sigma")
    check(approxEq(bb.lower[4], 8.0, 1e-6), "BB lower equals mid - 2*sigma")
    check(approxEq(bb.pctB[4], 0.75, 1e-6), "BB %B equals (close-lower)/(upper-lower)")

    local vwap = Ind.VWAP({
        { high = 12, low = 6, close = 9, volume = 100 },
        { high = 18, low = 12, close = 15, volume = 300 },
    })
    check(approxEq(vwap[1], 9.0, 1e-6), "VWAP bar 1 equals typical price")
    check(approxEq(vwap[2], 13.5, 1e-6), "VWAP bar 2 equals cumulative (TP*V)/sum(V)")

    local up, dn, alt, flatR = {}, {}, {}, {}
    for i = 1, 30 do
        up[i] = 100 + i * 2
        dn[i] = 200 - i * 2
        alt[i] = 100 + ((i % 2 == 0) and 2 or 0)
        flatR[i] = 42.0
    end
    local rsiUp = Ind.WilderRSI(up, 14)
    local rsiDn = Ind.WilderRSI(dn, 14)
    local rsiAlt = Ind.WilderRSI(alt, 14)
    local rsiFlat = Ind.WilderRSI(flatR, 14)
    check(approxEq(rsiUp[15], 100.0, 1e-6) and approxEq(rsiUp[30], 100.0, 1e-6), "Wilder RSI = 100 on monotonic uptrend")
    check(approxEq(rsiDn[15], 0.0, 1e-6) and approxEq(rsiDn[30], 0.0, 1e-6), "Wilder RSI = 0 on monotonic downtrend")
    check(rsiAlt[15] ~= nil and math.abs(rsiAlt[15] - 50.0) < 0.01 and math.abs(rsiAlt[30] - 50.0) < 2.5,
        "Wilder RSI stays centered near 50 on symmetric alternation")
    -- Step 1C EGM fix: completely flat prices must return 50.0 (both seed & loop), NEVER 100.0!
    check(approxEq(rsiFlat[15], 50.0, 1e-6) and approxEq(rsiFlat[30], 50.0, 1e-6),
        "Wilder RSI returns exact 50.0 (never 100.0) on flat prices (got seed="
        .. tostring(rsiFlat[15]) .. ", end=" .. tostring(rsiFlat[30]) .. ")")

    -- Step 1C EGM fix: sparse leading-nil #t safety across BB, VWMA, Stoch, CCI, WillR
    local spClose = { [10] = 10, [11] = 14, [12] = 10, [13] = 14 }
    local spBB = Ind.BollingerBands(spClose, 4, 2.0)
    check(approxEq(spBB.mid[13], 12.0, 1e-6), "BollingerBands handles leading-nil sparse arrays via maxIndex")
    local spBars = {}
    for i = 10, 29 do
        spBars[i] = { high = 100 + i, low = 90 + i, close = 95 + i, volume = 100 }
    end
    local spVwma = Ind.VWMA(spBars, 5)
    local spSt = Ind.Stochastic(spBars, 14, 3, 3)
    local spCci = Ind.CCI(spBars, 20)
    local spWr = Ind.WilliamsR(spBars, 14)
    check(spVwma[29] ~= nil and spSt.k[29] ~= nil and spCci[29] ~= nil and spWr[29] ~= nil,
        "VWMA, Stochastic, CCI, and WilliamsR handle leading-nil sparse arrays without #t truncation")

    local hiBars, midBars = {}, {}
    for i = 1, 25 do
        hiBars[i] = { high = 100 + i, low = 90 + i, close = 100 + i }
        midBars[i] = { high = 110, low = 90, close = 100 }
    end
    local stHi = Ind.Stochastic(hiBars, 14, 3, 3)
    local stMid = Ind.Stochastic(midBars, 14, 3, 3)
    check(approxEq(stHi.k[25], 100.0, 1e-6) and approxEq(stHi.d[25], 100.0, 1e-6), "Stoch %K/%D = 100 when closing at period high")
    check(approxEq(stMid.k[25], 50.0, 1e-6) and approxEq(stMid.d[25], 50.0, 1e-6), "Stoch %K/%D = 50 at range midpoint")

    local series = {}
    for i = 1, 80 do
        series[i] = 100 + 10 * math.sin(i * 0.22) + i * 0.15
    end
    local macd = Ind.MACD(series, 12, 26, 9)
    check(macd.macd[26] ~= nil and macd.signal[34] ~= nil and macd.hist[34] ~= nil, "MACD warmup timing matches 26 / 26+9-1")
    check(approxEq(macd.hist[80], macd.macd[80] - macd.signal[80], 1e-6), "MACD histogram equals macd - signal")
    local crosses, lastC = Ind.FindMacdCrosses({ 1.0, 5.0, 4.0, 1.0 }, { 2.0, 2.0, 3.0, 3.0 })
    check(#crosses == 2, "FindMacdCrosses detects exact bull and bear crosses")
    check(crosses[1].isBull == true and crosses[1].idx == 2 and approxEq(crosses[1].fracIdx, 1.25, 1e-6) and approxEq(crosses[1].value, 2.0, 1e-6),
        "Bullish MACD cross linear interpolation exact (t=0.25)")
    check(lastC ~= nil and lastC.isBull == false and lastC.idx == 4 and lastC.barsAgo == 0,
        "Bearish MACD cross recency exact")

    local a = { 1, 2, 3, 4, 5, 6 }
    local b = { 2, 4, 6, 8, 10, 12 }
    local c = { -1, -2, -3, -4, -5, -6 }
    local d = { 1, -1, 1, -1, 1, -1 }
    local flat = { 5, 5, 5, 5, 5, 5 }
    check(approxEq(Ind.Pearson(a, b), 1.0, 1e-6), "Pearson perfect positive correlation = +1.0")
    check(approxEq(Ind.Pearson(a, c), -1.0, 1e-6), "Pearson perfect negative correlation = -1.0")
    check(math.abs(Ind.Pearson({ -2, -1, 0, 1, 2 }, { 2, -1, -2, -1, 2 })) < 1e-6, "Pearson orthogonal vectors = 0.0")
    check(isFinite(Ind.Pearson(a, d)), "Pearson finite on alternating series")
    check(Ind.Pearson(a, flat) == 0 and Ind.Pearson(flat, flat) == 0, "Pearson returns 0 (never NaN) on zero-variance series")

    -- Step 1C EGM fix: tail-aligned Beta with zero-price skip
    local betaClean = Ind.Beta({ 0, 100, 105, 110, 115, 120 }, { 100, 102, 104, 106, 108 })
    check(isFinite(betaClean) and math.abs(betaClean) < 20, "Tail-aligned Beta skips zero prices safely (got " .. tostring(betaClean) .. ")")

    local eigs = Ind.JacobiEigenvalues({ { 1.0, 0.6 }, { 0.6, 1.0 } })
    check(approxEq(eigs[1], 1.6, 1e-5) and approxEq(eigs[2], 0.4, 1e-5), "Jacobi PCA exact 2x2 eigenvalues (1.6, 0.4)")

    local bench, leader, laggard = {}, {}, {}
    for i = 1, 65 do
        bench[i] = 100.0 * (1.0 + 0.001 * i)
        leader[i] = 100.0 * (1.0 + 0.004 * i + 0.02 * math.sin(i * 0.2))
        laggard[i] = 100.0 * (1.0 - 0.003 * i)
    end
    local trLead = Ind.RRGTrail(leader, bench, 6, 2)
    local trLag = Ind.RRGTrail(laggard, bench, 6, 2)
    check(#trLead == 6 and #trLag == 6, "RRGTrail returns 6 trail points")
    check(trLead[6].x > 100.0, "Outperformer RS-Ratio > 100 (got " .. tostring(trLead[6].x) .. ")")
    check(trLag[6].x < 100.0, "Underperformer RS-Ratio < 100 (got " .. tostring(trLag[6].x) .. ")")

    local sq = Ind.Squarify({ { name = "A", value = 50 }, { name = "B", value = 30 }, { name = "C", value = 20 } }, 0, 0, 1, 1)
    check(#sq == 3, "Squarify outputs one rect per item")
    local area = 0
    for i = 1, #sq do
        check(sq[i].w > 0 and sq[i].h > 0, "Squarify rect positive dimensions")
        area = area + sq[i].w * sq[i].h
    end
    check(approxEq(area, 1.0, 1e-5), "Squarify preserves exact unit area")

    local pset = Ind.PivotSet({ { high = 120, low = 90, close = 105 } }, 1, 1)
    check(approxEq(pset.classic.P, 105.0, 1e-6), "Classic Pivot P = (H+L+C)/3")
    check(approxEq(pset.classic.R1, 120.0, 1e-6) and approxEq(pset.classic.S1, 90.0, 1e-6), "Classic R1/S1 exact")
    check(approxEq(pset.classic.R2, 135.0, 1e-6) and approxEq(pset.classic.S2, 75.0, 1e-6), "Classic R2/S2 exact")
    check(approxEq(pset.fib.R1, 105.0 + 0.382 * 30.0, 1e-6) and approxEq(pset.fib.S1, 105.0 - 0.382 * 30.0, 1e-6), "Fibonacci R1/S1 exact")

    -- Step 1C + Wave 2: positive floor-clamped pivots (never negative gold, never S1 > P when floorG > refL!)
    local pClamp = Ind.PivotSet({ { high = 10.0, low = 1.0, close = 2.0 }, { high = 10.0, low = 1.0, close = 2.0 } }, 1, 2, 0.25)
    check(pClamp.classic.S1 >= 0.25 and pClamp.classic.S2 >= 0.25 and pClamp.classic.S3 >= 0.25,
        "PivotSet floors S1/S2/S3 at >= vendorSellG (0.25g), zero negative gold pivots")
    check(pClamp.classicValid and pClamp.classicValid.S2 == false and pClamp.classicValid.S3 == false,
        "PivotSet marks floor-clamped support levels with classicValid == false")
    local pLowPx = Ind.PivotSet({ { high = 1.8, low = 1.0, close = 1.2 }, { high = 1.8, low = 1.0, close = 1.2 } }, 1, 2, 5.0)
    check(pLowPx.classic.S1 <= pLowPx.classic.P and pLowPx.classic.S1 >= 1.0 and pLowPx.classicValid.S1 == false,
        "PivotSet caps floorG at refL when price < vendorFloor (prevents S1 > P inversion)")
end

---------------------------------------------------------------------------------------------------
-- 3. Realistic 100% Real-Data Fixture Seeder (h24=24 pts, h7d=8 pts, depth=6 tiers, vel, 16D MACRO)
---------------------------------------------------------------------------------------------------
local SEED_ECON = "Normal-Horde"
local SEED_NOW = 1796574600 -- 2026-12-06 16:30:00 UTC (pre-launch WoW: Forever)
local LOTUS_ID = 13468
local LOTUS_SPOT_C = 125100 -- exact 12.51g
-- Last 7 daily closes (indices 2..8) average to exact 132000c (13.20g)!
local LOTUS_H7D_C = { 135000, 138500, 137000, 134000, 131500, 130000, 127900, 125100 }
-- 6 Ask tiers spanning all 3 economic zones vs 13.20g 7D avg (95% net ceiling = 12.54g):
--   Tier 1 (12.51g <= 12.54g): teal flip-profitable (75.06g)
--   Tiers 2-3 (12.75g, 13.05g in (12.54, 13.20]): amber 5% AH fee dead-zone
--   Tiers 4-6 (> 13.20g): coral Ask Wall
local LOTUS_DEPTH_TIERS = {
    { p = 125100, q = 6 },   -- 75.06g  (<= 12.54g flip-profitable!)
    { p = 127500, q = 12 },  -- 153.00g (<= 13.20g, 5% dead-zone)
    { p = 130500, q = 18 },  -- 234.90g (<= 13.20g, 5% dead-zone) -> resetToMktCostG = 462.96g
    { p = 134000, q = 25 },  -- 335.00g (> 13.20g)
    { p = 139500, q = 40 },  -- 558.00g (> 13.20g)
    { p = 148000, q = 60 },  -- 888.00g (> 13.20g)
}
local LOTUS_EXPECTED_RESET_G = 462.96
local LOTUS_EXPECTED_FLIP_G = 75.06
-- MSLV deterministic 5% AH fee dead-zone fixture: 7D avg = 0.49g (95% net ceiling = 0.4655g);
-- Tiers 1-2 (0.48g, 0.488g) sit strictly in (0.4655g, 0.49g] -> belowMktQty=40, belowNetProfitQty=0!
local MSLV_ID = 13465
local MSLV_H7D_C = { 4950, 4940, 4920, 4900, 4910, 4930, 4900, 4800 } -- last 7 average = 4900c (0.49g)
local MSLV_DEPTH_TIERS = {
    { 4800, 15 }, { 4880, 25 }, -- both below 0.49g 7D avg, both > 0.4655g (5% AH fee dead-zone!)
    { 5050, 40 }, { 5250, 55 }, { 5550, 70 }, { 5950, 85 }, -- sum = 290 < listed 480 (isTopTiersOnly=true)
}
local VALID_SEED_COUNT = 58 -- 35 flagships + 23 extra realm items (plus 1 troll 10,000,000g outlier excluded)

local function seedRealSnapshot(econKey, nowSec)
    hostEnv.setFixtureNow(nowSec)
    hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = true, loaded = true, memKB = 640.0, version = "1.0.0" })

    local flagSeeds = {
        -- Herbs (5)
        { id = 13468, spot = 125100, mkt = 132000, hist = 140000, qty = 161, vel = 215.5, ph = 0.2, slope = -0.012, amp = 0.045 }, -- LOTUS
        { id = 13463, spot = 4200,   mkt = 4000,   hist = 3900,   qty = 640, vel = 420.0, ph = 0.4, slope =  0.008, amp = 0.038 }, -- DRMF
        { id = 8846,  spot = 3800,   mkt = 3600,   hist = 3500,   qty = 520, vel = 380.0, ph = 0.5, slope =  0.011, amp = 0.040 }, -- GROM
        { id = 13466, spot = 6200,   mkt = 5900,   hist = 5700,   qty = 410, vel = 310.0, ph = 0.7, slope =  0.014, amp = 0.042 }, -- PLAG
        { id = 13465, spot = 4800,   mkt = 4900,   hist = 4700,   qty = 480, vel = 340.0, ph = 0.8, slope = -0.004, amp = 0.036 }, -- MSLV
        -- Consumables (5)
        { id = 13510, spot = 310000, mkt = 298000, hist = 285000, qty = 84,  vel = 68.0,  ph = 0.3, slope =  0.016, amp = 0.044 }, -- TITAN
        { id = 13512, spot = 305000, mkt = 294000, hist = 280000, qty = 72,  vel = 56.0,  ph = 0.6, slope =  0.015, amp = 0.041 }, -- SUPRM
        { id = 13444, spot = 23500,  mkt = 22800,  hist = 21900,  qty = 320, vel = 240.0, ph = 0.9, slope =  0.009, amp = 0.035 }, -- MANA
        { id = 13452, spot = 24500,  mkt = 23600,  hist = 22500,  qty = 390, vel = 295.0, ph = 1.0, slope =  0.012, amp = 0.039 }, -- MONG
        { id = 12217, spot = 3500,   mkt = 3400,   hist = 3300,   qty = 780, vel = 510.0, ph = 1.2, slope =  0.005, amp = 0.030 }, -- FOOD
        -- Ores (4)
        { id = 12360, spot = 375100, mkt = 368000, hist = 355000, qty = 92,  vel = 74.0,  ph = 2.0, slope =  0.007, amp = 0.036 }, -- ARCN
        { id = 12363, spot = 146600, mkt = 141000, hist = 136000, qty = 135, vel = 112.0, ph = 2.2, slope =  0.010, amp = 0.040 }, -- ACRY
        { id = 10620, spot = 2400,   mkt = 2500,   hist = 2450,   qty = 950, vel = 620.0, ph = 2.4, slope = -0.006, amp = 0.032 }, -- THOR
        { id = 11371, spot = 32500,  mkt = 31500,  hist = 30500,  qty = 180, vel = 95.0,  ph = 2.6, slope =  0.006, amp = 0.034 }, -- DIBR
        -- Skins (4)
        { id = 15409, spot = 215000, mkt = 210000, hist = 202000, qty = 64,  vel = 48.0,  ph = 3.1, slope =  0.004, amp = 0.033 }, -- SALT
        { id = 15407, spot = 229000, mkt = 235000, hist = 240000, qty = 112, vel = 52.0,  ph = 3.3, slope = -0.009, amp = 0.037 }, -- HIDE
        { id = 8170,  spot = 1800,   mkt = 1850,   hist = 1900,   qty = 1200,vel = 840.0, ph = 3.5, slope = -0.005, amp = 0.028 }, -- RUGL
        { id = 15417, spot = 7500,   mkt = 7300,   hist = 7100,   qty = 240, vel = 135.0, ph = 3.7, slope =  0.006, amp = 0.035 }, -- DEVL
        -- Cloth (4)
        { id = 14342, spot = 218000, mkt = 214000, hist = 210000, qty = 76,  vel = 54.0,  ph = 4.1, slope =  0.003, amp = 0.031 }, -- MOON
        { id = 14155, spot = 289000, mkt = 282000, hist = 276000, qty = 42,  vel = 28.0,  ph = 4.3, slope =  0.005, amp = 0.032 }, -- MBAG
        { id = 14047, spot = 800,    mkt = 820,    hist = 850,    qty = 2400,vel = 1600.0,ph = 4.5, slope = -0.007, amp = 0.026 }, -- RUNE
        { id = 14256, spot = 9200,   mkt = 9100,   hist = 9000,   qty = 310, vel = 165.0, ph = 4.7, slope =  0.002, amp = 0.034 }, -- FELC
        -- Equipment (5: WEAP=#7961 Phantom Blade, CARM, LARM, MARM, PARM)
        { id = 7961,  spot = 89100,  mkt = 86500,  hist = 84000,  qty = 28,  vel = 18.5,  ph = 5.0, slope =  0.011, amp = 0.043 }, -- WEAP Phantom Blade
        { id = 18510, spot = 1958000,mkt = 1910000,hist = 1860000,qty = 14,  vel = 8.0,   ph = 5.2, slope =  0.008, amp = 0.038 }, -- CARM
        { id = 15062, spot = 425000, mkt = 432000, hist = 440000, qty = 22,  vel = 15.0,  ph = 5.4, slope = -0.006, amp = 0.036 }, -- LARM
        { id = 15052, spot = 850000, mkt = 870000, hist = 890000, qty = 16,  vel = 9.5,   ph = 5.6, slope = -0.008, amp = 0.039 }, -- MARM
        { id = 12640, spot = 5500000,mkt = 5320000,hist = 5150000,qty = 9,   vel = 4.5,   ph = 5.8, slope =  0.013, amp = 0.041 }, -- PARM
        -- Enchanting (4)
        { id = 16203, spot = 39600,  mkt = 38400,  hist = 37200,  qty = 260, vel = 185.0, ph = 1.6, slope =  0.010, amp = 0.037 }, -- GEE
        { id = 20725, spot = 630000, mkt = 615000, hist = 600000, qty = 36,  vel = 22.0,  ph = 1.8, slope =  0.009, amp = 0.040 }, -- NEXU
        { id = 14344, spot = 65500,  mkt = 64000,  hist = 62500,  qty = 195, vel = 128.0, ph = 1.9, slope =  0.006, amp = 0.033 }, -- LBRD
        { id = 12811, spot = 474000, mkt = 460000, hist = 445000, qty = 54,  vel = 38.0,  ph = 2.1, slope =  0.012, amp = 0.042 }, -- RORB
        -- Elementals (4)
        { id = 7080,  spot = 139000, mkt = 144000, hist = 149000, qty = 125, vel = 82.0,  ph = 3.4, slope = -0.011, amp = 0.041 }, -- EWAT
        { id = 12803, spot = 33200,  mkt = 34200,  hist = 35000,  qty = 210, vel = 118.0, ph = 3.6, slope = -0.008, amp = 0.038 }, -- LIVE
        { id = 7067,  spot = 84500,  mkt = 81000,  hist = 78000,  qty = 175, vel = 124.0, ph = 3.8, slope =  0.013, amp = 0.044 }, -- EEAR
        { id = 7078,  spot = 168000, mkt = 173000, hist = 179000, qty = 96,  vel = 66.0,  ph = 4.0, slope = -0.010, amp = 0.040 }, -- EFIR
    }

    local extraSeeds = {
        { id = 13423, spot = 4500,   mkt = 4400,   hist = 4300,   qty = 320, vel = 190.0, slope =  0.009 }, -- Stonescale Oil
        { id = 13467, spot = 5200,   mkt = 5000,   hist = 4900,   qty = 280, vel = 175.0, slope =  0.012 }, -- Icecap
        { id = 13464, spot = 2900,   mkt = 3000,   hist = 3100,   qty = 450, vel = 260.0, slope = -0.008 }, -- Golden Sansam
        { id = 7068,  spot = 42000,  mkt = 40000,  hist = 38500,  qty = 140, vel = 90.0,  slope =  0.014 }, -- Elemental Fire
        { id = 7070,  spot = 19500,  mkt = 20500,  hist = 21000,  qty = 165, vel = 85.0,  slope = -0.011 }, -- Elemental Water
        { id = 3820,  spot = 1600,   mkt = 1580,   hist = 1550,   qty = 620, vel = 310.0, slope =  0.001 }, -- Stranglekelp
        { id = 12359, spot = 6200,   mkt = 6000,   hist = 5800,   qty = 480, vel = 290.0, slope =  0.008 }, -- Thorium Bar
        { id = 8171,  spot = 2400,   mkt = 2480,   hist = 2520,   qty = 340, vel = 140.0, slope = -0.007 }, -- Rugged Hide
        { id = 14048, spot = 4600,   mkt = 4550,   hist = 4500,   qty = 290, vel = 150.0, slope =  0.002 }, -- Bolt of Runecloth
        { id = 16204, spot = 11500,  mkt = 11000,  hist = 10500,  qty = 380, vel = 210.0, slope =  0.011 }, -- Illusion Dust
        { id = 11176, spot = 5400,   mkt = 5600,   hist = 5800,   qty = 410, vel = 180.0, slope = -0.009 }, -- Dream Dust
        { id = 12644, spot = 8200,   mkt = 8000,   hist = 7800,   qty = 220, vel = 110.0, slope =  0.006 }, -- Dense Grinding Stone
        { id = 4338,  spot = 520,    mkt = 520,    hist = 540,    qty = 1500,vel = 720.0, slope =  0.000 }, -- Mageweave Cloth
        { id = 3860,  spot = 3100,   mkt = 2950,   hist = 2850,   qty = 510, vel = 240.0, slope =  0.010 }, -- Mithril Bar
        { id = 8838,  spot = 3400,   mkt = 3300,   hist = 3200,   qty = 370, vel = 195.0, slope =  0.007 }, -- Sungrass
        { id = 8839,  spot = 3900,   mkt = 4050,   hist = 4150,   qty = 310, vel = 160.0, slope = -0.009 }, -- Blindweed
        { id = 8845,  spot = 7600,   mkt = 7300,   hist = 7000,   qty = 190, vel = 95.0,  slope =  0.012 }, -- Ghost Mushroom
        { id = 13446, spot = 12800,  mkt = 12400,  hist = 12000,  qty = 260, vel = 170.0, slope =  0.008 }, -- Major Healing Potion
        { id = 13454, spot = 21000,  mkt = 21800,  hist = 22400,  qty = 145, vel = 88.0,  slope = -0.010 }, -- Greater Arcane Elixir
        { id = 7076,  spot = 98000,  mkt = 96000,  hist = 94000,  qty = 88,  vel = 55.0,  slope =  0.005 }, -- Essence of Earth
        { id = 8150,  spot = 500,    mkt = 520,    hist = 550,    qty = 420, vel = 150.0, slope =  0.002 }, -- Deeprock Salt (enables SALT 71h CD >999% ROI)
        { id = 12808, spot = 31000,  mkt = 32000,  hist = 33000,  qty = 140, vel = 75.0,  slope = -0.004 }, -- Essence of Undeath (cheaper EWAT transmute reagent vs 7076)
        { id = 7082,  spot = 110000, mkt = 108000, hist = 105000, qty = 80,  vel = 48.0,  slope =  0.006 }, -- Essence of Air (enables EFIR 23h CD)
    }

    local endHour = math.floor(nowSec / 3600)
    local startHour = endHour - 23
    local endDay = math.floor(nowSec / 86400)
    local startDay = endDay - 7

    local latestParts, velParts, h24Parts, h7dParts, depthParts = {}, {}, {}, {}, {}

    for i = 1, #flagSeeds do
        local s = flagSeeds[i]
        latestParts[#latestParts + 1] = string.format("%d:%s,%s,%s,%s,%s,%s",
            s.id, encodeBase32(s.spot), encodeBase32(s.mkt), encodeBase32(s.hist),
            encodeBase32(s.qty), encodeBase32(12), encodeBase32(0))
        velParts[#velParts + 1] = string.format("%d:%s,%s,%s,%s",
            s.id, encodeBase32(math.floor(s.vel * 1000 + 0.5)), encodeBase32(24), encodeBase32(3), encodeBase32(math.floor(s.vel * 7 + 0.5)))

        -- 24 real hourly prices ending at s.spot
        local hp = { encodeBase32(startHour) }
        for h = 0, 23 do
            local px
            if h == 23 then
                px = s.spot
            else
                local frac = (h - 23) / 23.0
                local wave = math.sin(h * 0.42 + s.ph) * s.amp + math.cos(h * 0.19 - s.ph * 0.7) * (s.amp * 0.55)
                px = math.max(100, math.floor(s.spot * (1.0 + s.slope * frac * 2.4 + wave) + 0.5))
            end
            hp[#hp + 1] = encodeBase32(px)
        end
        h24Parts[#h24Parts + 1] = tostring(s.id) .. ":" .. table.concat(hp, ",")

        -- 8 real daily prices ending at s.spot
        local dp = { encodeBase32(startDay) }
        if s.id == LOTUS_ID then
            for d = 1, 8 do dp[#dp + 1] = encodeBase32(LOTUS_H7D_C[d]) end
        elseif s.id == MSLV_ID then
            for d = 1, 8 do dp[#dp + 1] = encodeBase32(MSLV_H7D_C[d]) end
        else
            for d = 0, 7 do
                local px
                if d == 7 then
                    px = s.spot
                else
                    local back = 7 - d
                    local wave = math.sin(d * 0.85 + s.ph) * s.amp + math.cos(d * 0.48 + s.ph * 1.3) * (s.amp * 0.45)
                    px = math.max(100, math.floor(s.mkt * (1.0 - s.slope * back * 0.9 + wave) + 0.5))
                end
                dp[#dp + 1] = encodeBase32(px)
            end
        end
        h7dParts[#h7dParts + 1] = tostring(s.id) .. ":" .. table.concat(dp, ",")

        -- 6 real ascending Ask tiers (DRMF includes 2 copper-adjacent tiers 4198c & 4201c that both round to 0.42g -> merge test!)
        local tiers = {}
        if s.id == LOTUS_ID then
            for ti = 1, #LOTUS_DEPTH_TIERS do
                local t = LOTUS_DEPTH_TIERS[ti]
                tiers[ti] = encodeBase32(t.p) .. "," .. encodeBase32(t.q)
            end
        elseif s.id == MSLV_ID then
            for ti = 1, #MSLV_DEPTH_TIERS do
                tiers[ti] = encodeBase32(MSLV_DEPTH_TIERS[ti][1]) .. "," .. encodeBase32(MSLV_DEPTH_TIERS[ti][2])
            end
        elseif s.id == 13463 then
            local drmfTiers = {
                { 4198, 20 }, { 4201, 30 }, -- both round to 0.42g -> must merge into 1 row with qty=50!
                { 4400, 45 }, { 4600, 60 }, { 4900, 80 }, { 5200, 100 }, { 5600, 120 },
            }
            for ti = 1, #drmfTiers do
                tiers[ti] = encodeBase32(drmfTiers[ti][1]) .. "," .. encodeBase32(drmfTiers[ti][2])
            end
        else
            local baseP = s.spot
            local baseQ = math.max(2, math.floor(s.qty / 14))
            for ti = 1, 6 do
                local tp = math.floor(baseP * (1.0 + (ti - 1) * 0.025) + 0.5)
                local tq = math.max(1, math.floor(baseQ * (0.7 + ti * 0.45) + 0.5))
                tiers[ti] = encodeBase32(tp) .. "," .. encodeBase32(tq)
            end
        end
        depthParts[#depthParts + 1] = tostring(s.id) .. ":" .. table.concat(tiers, "|")
    end

    for i = 1, #extraSeeds do
        local s = extraSeeds[i]
        latestParts[#latestParts + 1] = string.format("%d:%s,%s,%s,%s,%s,%s",
            s.id, encodeBase32(s.spot), encodeBase32(s.mkt), encodeBase32(s.hist),
            encodeBase32(s.qty), encodeBase32(8), encodeBase32(0))
        velParts[#velParts + 1] = string.format("%d:%s,%s,%s,%s",
            s.id, encodeBase32(math.floor(s.vel * 1000 + 0.5)), encodeBase32(24), encodeBase32(2), encodeBase32(math.floor(s.vel * 7 + 0.5)))
        local dp = { encodeBase32(startDay) }
        for d = 0, 7 do
            local px = (d == 7) and s.spot or math.max(100, math.floor(s.mkt * (1.0 - s.slope * (7 - d)) + 0.5))
            dp[#dp + 1] = encodeBase32(px)
        end
        h7dParts[#h7dParts + 1] = tostring(s.id) .. ":" .. table.concat(dp, ",")
    end

    -- Add 10,000,000g troll transfer outlier (must be filtered out by pxG > 25000 guard!)
    latestParts[#latestParts + 1] = string.format("9484:%s,%s,%s,%s,%s,%s",
        encodeBase32(100000000000), encodeBase32(100000000000), encodeBase32(100000000000),
        encodeBase32(1), encodeBase32(1), encodeBase32(0))

    -- Build 384 hourly timestamps (16 full days) for RealmMarketModel MACRO so sectors ALL (15 returns) != 7D (7 returns)!
    local tsStrs = {}
    local segSpecs = {
        { key = "all",         base = 1000, drift =  0.04, amp = 11.0, ph = 0.1, mood = 160 },
        { key = "consumables", base = 1012, drift =  0.06, amp = 14.0, ph = 0.3, mood = 210 },
        { key = "herbs",       base = 1008, drift =  0.05, amp = 15.0, ph = 0.6, mood = 140 },
        { key = "ores",        base = 1020, drift =  0.05, amp = 12.0, ph = 2.0, mood = 180 },
        { key = "equipment",   base = 996,  drift =  0.02, amp = 10.0, ph = 5.0, mood = 90  },
        { key = "enchanting",  base = 1015, drift =  0.04, amp = 13.0, ph = 1.7, mood = 175 },
        { key = "bags",        base = 992,  drift = -0.01, amp =  9.0, ph = 4.2, mood = 60  },
    }
    local segIdx, segSold, segNewQ = {}, {}, {}
    for si = 1, #segSpecs do
        segIdx[si], segSold[si], segNewQ[si] = {}, {}, {}
    end
    local nPts = 384
    for k = 1, nPts do
        local hr = endHour - (nPts - k)
        tsStrs[k] = tostring(hr * 3600)
        for si = 1, #segSpecs do
            local sp = segSpecs[si]
            local val = sp.base + sp.drift * (k - 1) + math.sin(k * 0.14 + sp.ph) * sp.amp + math.cos(k * 0.043 - sp.ph) * (sp.amp * 0.55)
            segIdx[si][k] = string.format("%.2f", val)
            segSold[si][k] = tostring(math.floor(420 + 95 * math.sin(k * 0.25 + sp.ph) + 0.5))
            segNewQ[si][k] = tostring(math.floor(1450 + 180 * math.cos(k * 0.22 + sp.ph) + 0.5))
        end
    end
    local dChunks = {}
    for si = 1, #segSpecs do
        local sp = segSpecs[si]
        dChunks[si] = string.format(
            "%s={idx10={%s},sold={%s},newQ={%s},cur={idx10=%s,mood1000=%d}}",
            sp.key,
            table.concat(segIdx[si], ","),
            table.concat(segSold[si], ","),
            table.concat(segNewQ[si], ","),
            segIdx[si][nPts],
            sp.mood
        )
    end
    local macroChunk = string.format(
        "return {v=3,updatedAt=%d,latestTs=%d,windowDays=16,ts={%s},segs={'all','consumables','herbs','ores','equipment','enchanting','bags'},d={%s}}",
        nowSec, endHour * 3600, table.concat(tsStrs, ","), table.concat(dChunks, ",")
    )

    local metaStr = string.format(
        "return {v=1,updatedAt=%d,source=%q,windowDays=8,itemCount=%d,hist24Count=%d,hist7dCount=%d,depthCount=%d,velocityCount=%d,velocityObsHours=24}",
        nowSec, "blizzard", #latestParts, #h24Parts, #h7dParts, #depthParts, #velParts
    )

    ns.IngestSnapshotData("META", econKey, metaStr)
    ns.IngestSnapshotData("LATEST", econKey, table.concat(latestParts, ";"))
    ns.IngestSnapshotData("HIST24", econKey, table.concat(h24Parts, ";"))
    ns.IngestSnapshotData("HIST7D", econKey, table.concat(h7dParts, ";"))
    ns.IngestSnapshotData("DEPTH", econKey, table.concat(depthParts, ";"))
    ns.IngestSnapshotData("VELOCITY", econKey, table.concat(velParts, ";"))
    ns.IngestSnapshotData("MACRO", econKey, macroChunk)

    if ns.RealmMarketModel and ns.RealmMarketModel.InvalidateCache then
        ns.RealmMarketModel.InvalidateCache()
    end
    if ns.InvalidatePriceCache then
        ns.InvalidatePriceCache()
    end
    Model.Invalidate()
end

seedRealSnapshot(SEED_ECON, SEED_NOW)

-- Confirm Pricing + RealmMarketModel decoded the seeded real data cleanly
do
    local lRec = ns.Pricing.GetItemSnapshotLatest(LOTUS_ID, SEED_ECON)
    check(lRec ~= nil and lRec.minBuyout == LOTUS_SPOT_C, "Seeded LATEST decoded Black Lotus at 125100c (12.51g)")
    local h24 = ns.Pricing.GetItemSnapshotHist24(LOTUS_ID, SEED_ECON)
    local h24Cnt = 0
    if h24 and h24.prices then for _ in pairs(h24.prices) do h24Cnt = h24Cnt + 1 end end
    check(h24Cnt == 24, "Seeded HIST24 decoded 24 hourly points for Black Lotus")
    local h7d = ns.Pricing.GetItemSnapshotHist7d(LOTUS_ID, SEED_ECON)
    local h7dCnt = 0
    if h7d and h7d.prices then for _ in pairs(h7d.prices) do h7dCnt = h7dCnt + 1 end end
    check(h7dCnt == 8, "Seeded HIST7D decoded 8 daily points for Black Lotus")
    local dep = ns.Pricing.GetItemSnapshotDepth(LOTUS_ID, SEED_ECON)
    check(type(dep) == "table" and #dep == 6, "Seeded DEPTH decoded 6 Ask tiers for Black Lotus")
    local vel = ns.Pricing.GetItemSnapshotVelocity(LOTUS_ID, SEED_ECON)
    check(vel ~= nil and approxEq(vel.estDailySold, 215.5, 0.01), "Seeded VELOCITY decoded estDailySold=215.5")
    local macro = ns.RealmMarketModel and ns.RealmMarketModel.GetData and ns.RealmMarketModel.GetData(SEED_ECON)
    check(type(macro) == "table" and type(macro.ts) == "table" and #macro.ts == 384 and type(macro.d) == "table" and macro.d.all ~= nil,
        "Seeded RealmMarketModel.GetData returns 384-point (16D) real macro series")
end

---------------------------------------------------------------------------------------------------
-- 4. 100% Real-Data Pipeline + Step 1C EGM Fixes (Flagships, 4H, Abstention, Honest Arb, Catalyst/Guards, RRG, Corr)
---------------------------------------------------------------------------------------------------
do
    -- 4a. 35 Flagships across 8 sectors, WEAP #7961 Phantom Blade, EWAT/EFIR craftLabel, Honest Craft Arb
    local flags = Model.GetFlagships({ econKey = SEED_ECON, now = SEED_NOW })
    check(#flags == 35, "Universe has exactly 35 flagship securities")
    local foundWeap, foundSage, sectorSet, liveFlagCount = nil, false, {}, 0
    local bySym = {}
    for i = 1, #flags do
        local s = flags[i]
        bySym[s.sym] = s
        sectorSet[s.sector] = true
        if s.dataMode == "live" then liveFlagCount = liveFlagCount + 1 end
        if s.sym == "WEAP" then foundWeap = s end
        if s.itemID == 22383 then foundSage = true end
        if s.sym == "EWAT" or s.sym == "EFIR" then
            check(s.craftLabel == "Essence Craft ROI", s.sym .. " craftLabel is 'Essence Craft ROI'")
        end
        check(#s.hourlyReal == 24, s.sym .. " has 24 real hourly bars")
        check(#s.dailyReal == 8, s.sym .. " has 8 real daily bars")
        check(isFinite(s.minAskPx) and s.minAskPx > 0 and isFinite(s.marketAvg7d) and s.marketAvg7d > 0,
            s.sym .. " has finite live minAskPx & marketAvg7d")
        check(type(s.verdictCtx) == "table" and type(s.verdictCtx.economicGuard) == "table",
            s.sym .. " carries structured Dual-Layer verdictCtx & economicGuard")
    end
    check(liveFlagCount == 35, "35/35 flagships run in 100% live mode")
    check(foundWeap ~= nil and foundWeap.itemID == 7961 and foundWeap.name == "Phantom Blade"
        and foundWeap.sector == "Equipment" and foundWeap.equipSub == "weapon" and foundWeap.displayLabel == "Weapons",
        "WEAP flagship is #7961 Phantom Blade (Equipment/weapon/Weapons)")
    check(not foundSage, "Missing #22383 Sageblade is completely absent from flagships")
    local secCount = 0
    for _ in pairs(sectorSet) do secCount = secCount + 1 end
    check(secCount == 8, "35 flagships span all 8 consensus WoW market sectors")

    -- Step 1C Honest Craft Arb: ZERO fake hardcoded gold outputs or RUGL upcycle; live cooldown MOON preserved!
    for _, noRecipeSym in ipairs({ "LOTUS", "DRMF", "EEAR", "THOR", "RORB", "LBRD", "RUGL" }) do
        local s = bySym[noRecipeSym]
        check(s and s.craftIsLive == false and s.craftArbPct == nil and s.craftCostG == 0,
            noRecipeSym .. " returns honest nil craftArbPct (zero fake hardcoded Classic ROI)")
    end
    check(bySym.MONG.craftIsLive == true and isFinite(bySym.MONG.craftArbPct) and bySym.MONG.craftCostG > 0,
        "MONG computes real live Alchemy craftArbPct and craftCostG > 0")
    check(bySym.TITAN.craftIsLive == true and isFinite(bySym.TITAN.craftArbPct) and bySym.TITAN.craftCostG > 0,
        "TITAN computes real live Flask craftArbPct and craftCostG > 0")
    -- Wave 2: real rec.cd cooldown detection, cheapest recipe selection, craftNetGold/craftCdHours, and cooldown floor skip
    check(bySym.HIDE.craftIsLive == true and bySym.HIDE.isCooldown == false and bySym.HIDE.craftIsCooldown == false and bySym.HIDE.craftCdHours == nil,
        "HIDE (#15407) is live non-cooldown recipe (bogus cooldown flag removed)")
    check(bySym.SALT.craftIsLive == true and bySym.SALT.isCooldown == true and approxEq(bySym.SALT.craftCdHours, 71.0, 0.2)
        and isFinite(bySym.SALT.craftNetGold) and bySym.SALT.craftNetGold > 15.0 and bySym.SALT.craftArbPct > 999,
        "SALT (#15409) exposes real 71h CD, craftNetGold > 15g, and >999% ROI")
    check(bySym.MOON.craftIsLive == true and bySym.MOON.isCooldown == true and approxEq(bySym.MOON.craftCdHours, 95.0, 0.2),
        "MOON (#14342) preserves real 95h cooldown craftArbPct with isCooldown=true")
    check(bySym.ARCN.craftIsLive == true and bySym.ARCN.isCooldown == true and approxEq(bySym.ARCN.craftCdHours, 47.0, 0.2),
        "ARCN (#12360) exposes real 47h cooldown craftArbPct with isCooldown=true")
    check(bySym.EWAT.craftIsLive == true and bySym.EWAT.isCooldown == true and approxEq(bySym.EWAT.craftCdHours, 23.0, 0.2)
        and approxEq(bySym.EWAT.craftCostG, 3.10, 0.01),
        "EWAT (#7080) selects cheapest transmute recipe (12808 Undeath 3.10g < 7076 Earth 9.80g) with 23h CD")
    check(bySym.EFIR.craftIsLive == true and bySym.EFIR.isCooldown == true and approxEq(bySym.EFIR.craftCdHours, 23.0, 0.2),
        "EFIR (#7078) exposes real 23h cooldown craftArbPct with isCooldown=true")
    check(bySym.LIVE.craftIsLive == true and bySym.LIVE.isCooldown == true and approxEq(bySym.LIVE.craftCdHours, 23.0, 0.2),
        "LIVE (#12803) exposes real 23h cooldown craftArbPct with isCooldown=true")
    check(not tostring(bySym.LIVE.verdictCtx.economicGuard.primary or ""):find("CRAFT", 1, true),
        "Cooldown recipe LIVE skips misleading '< CRAFT FLOOR' economic guardrail")

    -- 4b. View 1 Real History, Auto-Default 24H TF, Macro Indices, Whole-Realm Breadth, Zero NaN/Inf
    local snap1Def = Model.BuildView1Snapshot("LOTUS", nil, { econKey = SEED_ECON, now = SEED_NOW })
    check(snap1Def.meta.tfKey == "24H" and #snap1Def.chart.bars == 24,
        "View 1 auto-defaults to 24H (24 real hourly bars) when <14 daily & >=12 hourly real bars exist")
    check(snap1Def.meta.tfLabel == "24H Real Hourly", "View 1 default tfLabel is honest '24H Real Hourly'")
    check(approxEq(snap1Def.security.lastPrice, 12.51, 1e-4), "View 1 Black Lotus lastPrice is 12.51g")
    check(type(snap1Def.verdictCtx) == "table" and snap1Def.verdictCtx.catalystBias == "RAID_DEMAND"
        and snap1Def.verdictCtx.matchKind == "DIRECT" and snap1Def.verdictCtx.economicGuard.vendorCapG == 50,
        "View 1 Black Lotus exposes Dual-Layer RAID_DEMAND catalyst + 50g vendorCapG guard")
    check(not (snap1Def.verdictCtx.caveat or ""):find("Near Mister Graphed", 1, true),
        "LOTUS at 12.51g (+279% headroom) never triggers false 'Near Mister Graphed' caveat (#1751 regression)")
    for i = 1, #snap1Def.chart.bars do
        check(snap1Def.chart.bars[i].isReal == true, "View 1 24H bar[" .. i .. "] is real (zero PRNG)")
    end

    local snap1Day = Model.BuildView1Snapshot("LOTUS", "7D", { econKey = SEED_ECON, now = SEED_NOW })
    check(#snap1Day.chart.bars == 8 and snap1Day.meta.tfLabel == "8D Real Daily",
        "View 1 7D returns 8 real daily bars with honest '8D Real Daily' label")
    for i = 1, #snap1Day.chart.bars do
        check(snap1Day.chart.bars[i].isReal == true, "View 1 7D bar[" .. i .. "] is real (zero PRNG)")
    end

    for _, pair in ipairs({ { snap1Def, 24, "View1-24H" }, { snap1Day, 8, "View1-7D" } }) do
        local sn, nExp, tag = pair[1], pair[2], pair[3]
        local ch = sn.chart
        checkFiniteArray(ch.overlays.sma20, nExp, tag .. ".sma20")
        check(ch.overlays.ema50Warmed == false and type(ch.overlays.ema50) == "table" and next(ch.overlays.ema50) == nil,
            tag .. ".ema50 is empty {} with ema50Warmed==false when <50b")
        checkFiniteArray(ch.overlays.bbUpper, nExp, tag .. ".bbUpper")
        checkFiniteArray(ch.overlays.bbMid, nExp, tag .. ".bbMid")
        checkFiniteArray(ch.overlays.bbLower, nExp, tag .. ".bbLower")
        checkFiniteArray(ch.overlays.bbPctB, nExp, tag .. ".bbPctB")
        checkFiniteArray(ch.overlays.vwap, nExp, tag .. ".vwap")
        checkFiniteArray(ch.volMa20, nExp, tag .. ".volMa20")
        checkFiniteArray(ch.rsi14, nExp, tag .. ".rsi14")
        checkFiniteArray(ch.rsiSma14, nExp, tag .. ".rsiSma14")
        checkFiniteArray(ch.macd, nExp, tag .. ".macd")
        checkFiniteArray(ch.macdSignal, nExp, tag .. ".macdSignal")
        checkFiniteArray(ch.macdHist, nExp, tag .. ".macdHist")
    end

    check(#snap1Def.indices == 5, "View 1 snapshot has 5 macro index cards")
    local reqIdxSyms = { "AZX-500", "CONS-30", "HERB-20", "ORES-40", "AH-VIX" }
    for i = 1, 5 do
        local idx = snap1Def.indices[i]
        check(idx.sym == reqIdxSyms[i], "Index #" .. i .. " is " .. reqIdxSyms[i])
        check(isFinite(idx.last) and idx.last > 0 and isFinite(idx.changePct), idx.sym .. " has finite positive value")
        checkFiniteArray(idx.series, nil, idx.sym .. ".series")
    end
    check(snap1Def.indices[1].name == "Azeroth Market Index" and snap1Def.indices[1].last > 900,
        "AZX-500 Azeroth Market Index reads real RealmMarketModel idx10 series")

    local b1 = snap1Def.breadth
    check(b1.totalTracked == VALID_SEED_COUNT, "View 1 breadth tracks exact " .. VALID_SEED_COUNT .. " valid realm items")
    check(b1.adv + b1.unch + b1.dec == VALID_SEED_COUNT, "View 1 breadth adv+unch+dec equals totalTracked")
    check(approxEq(b1.advPct + b1.unchPct + b1.decPct, 100.0, 0.5), "View 1 breadth Adv+Unch+Dec sums to 100%")
    check((b1.azxTurnover24h or 0) < 1000000, "View 1 realm turnover filters out 10,000,000g buyout outlier")
    check(#snap1Def.sectors == 8, "View 1 snapshot includes all 8 WoW market sectors")
    -- Wave 2: Movers chgPct == dayPct and up30 == (chgPct >= 0)
    for _, tabK in ipairs({ "gainers", "losers", "active" }) do
        local mList = snap1Def.movers and snap1Def.movers[tabK] or {}
        for mi = 1, #mList do
            local mv = mList[mi]
            check(approxEq(mv.chgPct, mv.dayPct, 1e-4) and mv.up30 == (mv.chgPct >= 0),
                "View 1 mover " .. tabK .. "[" .. mi .. "] (" .. tostring(mv.sym) .. ") syncs chgPct/dayPct & up30 polarity")
        end
    end

    -- 4c. View 2 Real Breadth, Treemap, RRG, 8x8 Pearson Corr (24H|7D|ALL x SECTORS|ITEMS), & 0/35 Screener/DeepDive Clashes
    local snap2 = Model.BuildView2Snapshot("24H", true, { econKey = SEED_ECON, now = SEED_NOW })
    local b2 = snap2.breadth
    check(b2.totalTracked == VALID_SEED_COUNT, "View 2 breadth tracks exact " .. VALID_SEED_COUNT .. " valid realm items")
    check(approxEq(b2.upVolPct + b2.downVolPct + b2.flatVolPct, 100.0, 0.5), "View 2 Up/Dn/Flat Vol sums to 100%")
    check(b2.maLabel1 == "> 7D MKT AVG" and b2.maLabel2 == "> 30D HIST", "View 2 breadth uses honest 7D/30D MA labels")
    check(b2.fearGreed and isFinite(b2.fearGreed.score) and b2.fearGreed.score >= 5 and b2.fearGreed.score <= 95,
        "View 2 real Fear & Greed score finite in [5, 95] (includes 20% vixScore)")
    check((snap2.meta.realmTurnover24h or 0) < 1000000, "View 2 whole-AH scanner filters out 10,000,000g buyout outlier")
    check(snap2.screener.summary.avgCraftArb == nil or isFinite(snap2.screener.summary.avgCraftArb),
        "View 2 screener avgCraftArb averages strictly over non-nil live recipes")

    check(type(snap2.treemap) == "table" and #snap2.treemap.sectors == 8, "View 2 treemap has 8 consensus WoW markets")
    local seenSec, hasFood, eqSubs = {}, false, {}
    for si = 1, #snap2.treemap.sectors do
        local sec = snap2.treemap.sectors[si]
        seenSec[sec.name] = true
        for ti = 1, #(sec.tiles or {}) do
            local tl = sec.tiles[ti]
            if tl.subCategory == "Cooking" then hasFood = true end
            if tl.equipSub then eqSubs[tl.equipSub] = true end
        end
    end
    for _, reqSec in ipairs({ "Consumables", "Equipment", "Ores", "Skins", "Herbs", "Cloth", "Enchanting", "Elementals" }) do
        check(seenSec[reqSec] == true, "Treemap includes WoW market sector: " .. reqSec)
    end
    check(hasFood, "Consumables sector includes Cooking sub-market (FOOD)")
    for _, reqSub in ipairs({ "weapon", "cloth", "leather", "mail", "plate" }) do
        check(eqSubs[reqSub] == true, "Equipment sector includes armor/weapon sub-market: " .. reqSub)
    end
    check(type(snap2.screener) == "table" and #snap2.screener.rows == 35, "View 2 screener has 35 multi-market rows")

    -- Step 1C + Wave 2: 0/35 Screener vs Deep Dive verdict clashes AND 35/35 Ask #1 minAskPx/minAskQty == ob.asks[1] parity!
    check(snap2.screener.activeTechTf == "1H", "View 2 24H window syncs Screener TECH column to 1H")
    for i = 1, #snap2.screener.rows do
        local row = snap2.screener.rows[i]
        local dd1H = Model.BuildDeepDiveSnapshot(row.sym, "1H", { econKey = SEED_ECON, now = SEED_NOW })
        check(row.signal == dd1H.technicalRating.verdict.text,
            string.format("View 2 Screener row %s (%s) matches Deep Dive 1H (%s) with 0 clashes",
                row.sym, tostring(row.signal), tostring(dd1H.technicalRating.verdict.text)))
        local sec = bySym[row.sym]
        local a1 = dd1H.orderBook and dd1H.orderBook.asks and dd1H.orderBook.asks[1]
        check(sec ~= nil and a1 ~= nil and approxEq(sec.minAskPx, a1.px, 1e-4) and sec.minAskQty == a1.qty,
            string.format("35/35 Ask #1 parity on %s (sec=%.4fg x%s == ob.asks[1]=%.4fg x%s)",
                row.sym, tonumber(sec and sec.minAskPx) or 0, tostring(sec and sec.minAskQty),
                tonumber(a1 and a1.px) or 0, tostring(a1 and a1.qty)))
    end
    local snap2_7d = Model.BuildView2Snapshot("7D", false, { econKey = SEED_ECON, now = SEED_NOW })
    check(snap2_7d.screener.activeTechTf == "1D", "View 2 7D window syncs Screener TECH column to 1D")
    for i = 1, #snap2_7d.screener.rows do
        local row = snap2_7d.screener.rows[i]
        local dd1D = Model.BuildDeepDiveSnapshot(row.sym, "1D", { econKey = SEED_ECON, now = SEED_NOW })
        check(row.signal == dd1D.technicalRating.verdict.text,
            string.format("View 2 Screener 7D row %s (%s) matches Deep Dive 1D (%s) with 0 clashes",
                row.sym, tostring(row.signal), tostring(dd1D.technicalRating.verdict.text)))
    end

    -- 8-Sector JdK RRG (zero NaN/Inf, real dispersion, tfLabel exposed)
    local rrg = snap2.rrg
    check(type(rrg) == "table" and #rrg.sectors == 8 and #rrg.tickers == 3 and #rrg.entities == 11,
        "View 2 RRG has 8 real sectors + 3 key tickers when showTickers=true")
    check(type(rrg.tfLabel) == "string" and #rrg.tfLabel > 0, "View 2 RRG exposes honest tfLabel (" .. tostring(rrg.tfLabel) .. ")")
    local minRsX, maxRsX = 1e9, -1e9
    for i = 1, #rrg.sectors do
        local ent = rrg.sectors[i]
        check(isFinite(ent.rsRatio) and isFinite(ent.rsMom), "RRG sector " .. ent.label .. " has finite rsRatio/rsMom")
        check(type(ent.pts) == "table" and #ent.pts >= 2, "RRG sector " .. ent.label .. " has trail points")
        for j = 1, #ent.pts do
            check(isFinite(ent.pts[j].x) and isFinite(ent.pts[j].y), "RRG trail pt finite for " .. ent.label)
        end
        if ent.rsRatio < minRsX then minRsX = ent.rsRatio end
        if ent.rsRatio > maxRsX then maxRsX = ent.rsRatio end
    end
    check((maxRsX - minRsX) > 0.1, "Real JdK RRG sectors have non-degenerate RS-Ratio spread")

    -- 8x8 Pearson Correlation across 24H | 7D | ALL and SECTORS | ITEMS (plus legacy 30D/60D -> ALL)
    local corrSec7D, corrSecALL = nil, nil
    for _, wSpec in ipairs({ { "24H", "24H" }, { "7D", "7D" }, { "ALL", "ALL" }, { "30D", "ALL" }, { "60D", "ALL" } }) do
        local reqW, expW = wSpec[1], wSpec[2]
        for _, cmode in ipairs({ "sectors", "items" }) do
            local sn = Model.BuildView2Snapshot(reqW, false, { econKey = SEED_ECON, now = SEED_NOW, corrMode = cmode })
            local corr = sn.correlation
            if reqW == "7D" and cmode == "sectors" then corrSec7D = corr end
            if reqW == "ALL" and cmode == "sectors" then corrSecALL = corr end
            check(corr ~= nil and corr.windowKey == expW and corr.mode == cmode and #corr.tickers == 8 and #corr.matrix == 8,
                string.format("View 2 correlation (%s->%s, %s) is 8x8", reqW, expW, cmode))
            local eigSum = 0
            local hasNonZeroOffDiag = false
            for i = 1, 8 do
                check(approxEq(corr.matrix[i][i], 1.0, 1e-6), "Correlation diagonal is 1.0")
                check(isFinite(corr.eigenvalues[i]), "Correlation eigenvalue finite")
                check(isFinite(corr.annVols[i]) and corr.annVols[i] >= 0, "Correlation annVol finite >= 0")
                eigSum = eigSum + corr.eigenvalues[i]
                for j = i + 1, 8 do
                    local rij = corr.matrix[i][j]
                    check(isFinite(rij) and rij >= -1.0001 and rij <= 1.0001, "Correlation off-diag finite in [-1, 1]")
                    check(approxEq(rij, corr.matrix[j][i], 1e-6), "Correlation matrix is symmetric")
                    if math.abs(rij) > 0.02 then hasNonZeroOffDiag = true end
                end
            end
            check(hasNonZeroOffDiag, string.format("Correlation (%s, %s) has real non-zero cross-asset dispersion", expW, cmode))
            check(approxEq(eigSum, 8.0, 1e-3), string.format("8x8 (%s, %s) eigenvalue trace equals 8.0", expW, cmode))
            check(isFinite(corr.pc1VarPct) and corr.pc1VarPct > 0 and corr.pc1VarPct <= 100.01, "PCA PC1 variance in (0, 100]")
            check(isFinite(corr.effBets) and corr.effBets >= 1.0 and corr.effBets <= 8.01, "Meucci Eff. Bets in [1, 8]")
        end
    end
    check(corrSecALL and corrSec7D and corrSecALL.allDupOf7d == true and corrSecALL.sampleReturns == corrSec7D.sampleReturns,
        string.format("Sectors ALL eliminates zero-padding on 8D flagship grid (allDupOf7d=true, %s == %s returns)",
            tostring(corrSecALL and corrSecALL.sampleReturns), tostring(corrSec7D and corrSec7D.sampleReturns)))

    -- 4d. Deep Dive Uniform 4H, Lookback Abstention, Zero -0.00, Positive Pivots, Zero Fake Bids & Copper Merging
    local ddDef = Model.BuildDeepDiveSnapshot("LOTUS", nil, { econKey = SEED_ECON, now = SEED_NOW })
    check(ddDef.meta.tfKey == "1H" and #ddDef.bars == 24, "Deep Dive defaults to 1H with 24 real hourly bars")
    check(type(ddDef.calendar) == "table" and #ddDef.calendar == 4, "Deep Dive exposes calendar events for Dual-Layer context")
    check(type(ddDef.meta.statusBadge) == "string" and not ddDef.meta.statusBadge:find("RAID PEAK", 1, true),
        "Deep Dive meta.statusBadge uses honest live session status (got " .. tostring(ddDef.meta.statusBadge) .. ")")

    for _, tf in ipairs({ "1H", "4H", "1D" }) do
        local dd = Model.BuildDeepDiveSnapshot("LOTUS", tf, { econKey = SEED_ECON, now = SEED_NOW })
        local nBars = #dd.bars
        if tf == "1H" then
            check(nBars == 24, "Deep Dive 1H has 24 real hourly bars")
            check(dd.technicalRating.totalSignals == 10,
                "Deep Dive 1H (24 flat-vol bars) gates unwarmed EMA26/SMA50/VWMA20/MACD/Hist -> 10 active signals (got "
                .. tostring(dd.technicalRating.totalSignals) .. ")")
            local naCount = 0
            for _, det in ipairs(dd.technicalRating.ma.details) do
                if det.vote == nil then
                    naCount = naCount + 1
                    check(det.valStr == "N/A" and type(det.reason) == "string" and #det.reason > 0, "Abstained MA " .. det.name .. " reports N/A + reason")
                end
                check(det.valStr ~= "-0.00" and det.valStr ~= "-0.0000", "MA valStr suppresses -0.00")
            end
            for _, det in ipairs(dd.technicalRating.osc.details) do
                if det.vote == nil then
                    naCount = naCount + 1
                    check(det.valStr == "N/A" and type(det.reason) == "string" and #det.reason > 0, "Abstained Osc " .. det.name .. " reports N/A + reason")
                end
                check(det.valStr ~= "-0.00" and det.valStr ~= "-0.0000", "Osc valStr suppresses -0.00")
            end
            check(naCount == 5, "Deep Dive 1H abstains exactly 5 unwarmed/flat-vol indicators (got " .. tostring(naCount) .. ")")
        elseif tf == "4H" then
            -- Uniform 4H: strictly aggregated from 24 hourly bars -> 6..7 buckets, zero 24h daily bars spliced in!
            check(nBars >= 6 and nBars <= 7, "Deep Dive 4H has 6..7 uniform 4H buckets from 24h data (got " .. tostring(nBars) .. ")")
            for k = 2, nBars do
                check((dd.bars[k].ts - dd.bars[k - 1].ts) <= 14400,
                    "Deep Dive 4H bar[" .. k .. "] has uniform <=4H spacing (zero daily-bar splicing)")
            end
            check(isFinite(dd.panes.volume.rvol) and dd.panes.volume.rvol >= 0.5 and dd.panes.volume.rvol <= 2.0,
                "Deep Dive 4H normalizes partial-bucket rvol near 1.0x (got " .. tostring(dd.panes.volume.rvol) .. ")")
            check(dd.meta.refLbl == "PRIOR 24H H/L/C", "Deep Dive 4H refLbl reflects PRIOR 24H H/L/C (" .. tostring(dd.meta.refLbl) .. ")")
        else
            check(nBars == 8, "Deep Dive 1D has 8 real daily bars")
            check(dd.technicalRating.totalSignals == 0 and dd.technicalRating.verdict.text == "NO DATA"
                and dd.technicalRating.isWarmingUp == true,
                "Deep Dive 1D (8 real days < min 9-bar EMA) abstains cleanly with 0 signals / NO DATA (isWarmingUp=true)")
        end

        for k = 1, nBars do
            check(dd.bars[k].isReal == true, "Deep Dive " .. tf .. " bar[" .. k .. "] is real")
        end
        local ind = dd.ind
        checkFiniteWarmupArray(ind.ema9,  nBars, 9,  false, "DeepDive-" .. tf .. ".ema9")
        checkFiniteWarmupArray(ind.ema12, nBars, 12, false, "DeepDive-" .. tf .. ".ema12")
        checkFiniteWarmupArray(ind.ema21, nBars, 21, false, "DeepDive-" .. tf .. ".ema21")
        checkFiniteWarmupArray(ind.ema26, nBars, 26, false, "DeepDive-" .. tf .. ".ema26")
        checkFiniteWarmupArray(ind.sma50, nBars, 50, true,  "DeepDive-" .. tf .. ".sma50")
        for _, kName in ipairs({
            "sma10", "sma20", "vwma20",
            "bbUpper", "bbMid", "bbLower", "bbPctB", "vwap", "volMa20",
            "rsi14", "rsiSma14", "stochK", "stochD", "macd", "macdSig", "macdHist", "cci20", "willR",
        }) do
            checkFiniteArray(ind[kName], nBars, "DeepDive-" .. tf .. "." .. kName)
        end
        check(dd.pivotTable and #dd.pivotTable.rows == 7, "Deep Dive " .. tf .. " has 7 pivot levels (R3..S3)")
        for pi = 1, 7 do
            local pr = dd.pivotTable.rows[pi]
            check(isFinite(pr.classic) and pr.classic > 0 and isFinite(pr.fib) and pr.fib > 0,
                "Deep Dive " .. tf .. " pivot " .. pr.key .. " is strictly positive (never negative gold)")
        end

        -- ZERO FAKE BIDS + Step 1C Copper & 5% AH Fee OrderBook checks
        local ob = dd.orderBook
        check(type(ob) == "table" and ob.isAskOnly == true and #ob.bids == 0 and #ob.asks == 6,
            "Deep Dive " .. tf .. " orderBook is Ask-Only with 0 fake bids and 6 real Ask tiers")
        for ai = 2, #ob.asks do
            check(ob.asks[ai].px > ob.asks[ai - 1].px, "Ask ladder display prices strictly ascend with zero duplicate 2-dec rows")
            check(ob.asks[ai].cum > ob.asks[ai - 1].cum, "Ask ladder cumulative qty strictly increases")
            check(ob.asks[ai].cumNotional > ob.asks[ai - 1].cumNotional, "Ask ladder cumulative reset cost strictly increases")
        end
        check(approxEq(ob.minAsk, 12.51, 1e-4), "LOTUS minAsk == 12.51g")
        check(approxEq(ob.marketAvg7d, 13.20, 0.01), "LOTUS exact 7D marketAvg7d == 13.20g (got " .. tostring(ob.marketAvg7d) .. ")")
        check(approxEq(ob.histAvg30d, 14.00, 0.02), "LOTUS histAvg30d == 14.00g")
        check(approxEq(ob.resetToMktCostG, LOTUS_EXPECTED_RESET_G, 0.05),
            string.format("LOTUS resetToMktCostG == %.2fg (got %s)", LOTUS_EXPECTED_RESET_G, tostring(ob.resetToMktCostG)))
        check(approxEq(ob.flipResetCostG, LOTUS_EXPECTED_FLIP_G, 0.05),
            string.format("LOTUS flipResetCostG (5%% AH net profitable) == %.2fg (got %s)", LOTUS_EXPECTED_FLIP_G, tostring(ob.flipResetCostG)))
        check(ob.asks[1].isFlipProfitable == true and ob.asks[2].isBelowMkt == true and ob.asks[2].isFlipProfitable == false and ob.asks[4].isBelowMkt == false,
            "LOTUS 6 Ask tiers classify accurately into flip-profitable (teal), 5% dead-zone (amber), and Ask Wall (coral)")
        check(ob.vendorCapG == 50, "LOTUS exposes Mister Graphed 50g vendorCapG")
        check(ob.isTopTiersOnly == false, "LOTUS 6 tiers cover all 161 listed units (isTopTiersOnly == false)")
        check(type(dd.panes.price.showS1) == "boolean" and dd.pivotTable.showS1 == dd.panes.price.showS1,
            "Deep Dive " .. tf .. " exposes synchronized showS1 on panes.price and pivotTable")
        check(approxEq((ob.belowMktPct or 0) + (ob.aboveMktPct or 0), 100.0, 0.2), "LOTUS belowMktPct + aboveMktPct == 100%")
        check(ob.craftCostG == 0, "LOTUS (raw herb) has craftCostG == 0")
    end

    -- Verify shared copper bucketing: DRMF >= 0.25g merges 4198c+4201c -> 0.42g qty=50 (and isTopTiersOnly=true 455/640),
    -- while sub-0.25g RUNE (0.08g) & RUGL (0.18g) keep 4-decimal precision without collapsing distinct tiers!
    local ddDrmf = Model.BuildDeepDiveSnapshot("DRMF", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    check(#ddDrmf.orderBook.asks == 6 and ddDrmf.orderBook.asks[1].qty == 50 and approxEq(ddDrmf.orderBook.asks[1].px, 0.42, 1e-4),
        "buildOrderBook merges copper-adjacent duplicate 2-decimal tiers cleanly (DRMF 4198c+4201c -> 1 row qty=50)")
    check(ddDrmf.orderBook.isTopTiersOnly == true and ddDrmf.orderBook.totalAskQty == 455 and ddDrmf.orderBook.totalListed == 640,
        "DRMF flags isTopTiersOnly=true with exact 455 / 640 supply honesty")
    check(ddDrmf.orderBook.vendorCapG == nil and ddDrmf.orderBook.craftCostG == 0,
        "DRMF has neither vendorCapG nor craftCostG (triggers VENDOR FLOOR)")

    local ddRune = Model.BuildDeepDiveSnapshot("RUNE", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    local ddRugl = Model.BuildDeepDiveSnapshot("RUGL", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    check(#ddRune.orderBook.asks == 6 and #ddRugl.orderBook.asks == 6,
        "Sub-0.25g items (RUNE 0.08g, RUGL 0.18g) use 4-decimal bucketing preserving all 6 distinct tiers")

    local ddMslv = Model.BuildDeepDiveSnapshot("MSLV", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    check(ddMslv.orderBook.belowMktQty == 40 and ddMslv.orderBook.belowNetProfitQty == 0 and ddMslv.orderBook.isTopTiersOnly == true,
        "MSLV deterministic 5% AH fee dead-zone: belowMktQty=40, belowNetProfitQty=0, isTopTiersOnly=true (290/480)")

    local ddMong = Model.BuildDeepDiveSnapshot("MONG", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    check(ddMong.orderBook.craftCostG > 0, "MONG computes real live recipe craftCostG > 0")
end

---------------------------------------------------------------------------------------------------
-- 5. Verified WoW: Forever Economic Calendar Matrix (Chronological Sort, Pre/Post Launch, EU/US, DMF, WV)
---------------------------------------------------------------------------------------------------
do
    local FORBIDDEN_TERMS = { "AQ40", "BWL", "Molten Core", "Azuregos", "Kazzak" }
    local function findEventById(cal, id)
        for i = 1, #(cal or {}) do
            if cal[i] and cal[i].id == id then return cal[i], i end
        end
        return nil, nil
    end

    local function verifyCalendarCommon(snap, label)
        check(type(snap.calendar) == "table" and #snap.calendar == 4, label .. " has exactly 4 calendar events")
        local seenUpcoming = false
        local nextCount = 0
        for i = 1, 4 do
            local ev = snap.calendar[i]
            check(type(ev.title) == "string" and #ev.title > 0 and #ev.title <= 34,
                string.format("%s ev[%d] title len <= 34 (%s)", label, i, tostring(ev.title)))
            check(type(ev.note) == "string" and #ev.note > 0 and #ev.note <= 40,
                string.format("%s ev[%d] note len <= 40 (%s)", label, i, tostring(ev.note)))
            check(type(ev.sectorList) == "table" and #ev.sectorList >= 1,
                string.format("%s ev[%d] carries structured sectorList array", label, i))
            check(isFinite(ev.diffSec) and ev.diffSec >= 0,
                string.format("%s ev[%d] exposes finite non-negative diffSec", label, i))
            -- Wave 2 chronological sort invariant: LIVE events first, then ascending diffSec; first non-live isNext=true
            if ev.isLive then
                check(not seenUpcoming, string.format("%s LIVE event[%d] (%s) sorts before all upcoming events", label, i, tostring(ev.id)))
                check(ev.isNext == false, string.format("%s LIVE event[%d] has isNext == false", label, i))
            else
                if not seenUpcoming then
                    check(ev.isNext == true, string.format("%s first non-live event[%d] (%s) is marked isNext == true", label, i, tostring(ev.id)))
                    seenUpcoming = true
                else
                    check(ev.isNext == false, string.format("%s later upcoming event[%d] (%s) has isNext == false", label, i, tostring(ev.id)))
                end
            end
            if ev.isNext then nextCount = nextCount + 1 end
            if i > 1 then
                local prev = snap.calendar[i - 1]
                if (prev.isLive == true) == (ev.isLive == true) then
                    check(ev.diffSec >= prev.diffSec,
                        string.format("%s chronological order: ev[%d].diffSec (%d) >= ev[%d].diffSec (%d)",
                            label, i, ev.diffSec, i - 1, prev.diffSec))
                end
            end
            local nb = ev.newsBrief
            check(type(nb) == "table"
                and type(nb.headline) == "string" and #nb.headline > 0
                and type(nb.whyItMoves) == "string" and #nb.whyItMoves > 0
                and type(nb.sectors) == "string" and #nb.sectors > 0
                and type(nb.foreverAlert) == "string" and #nb.foreverAlert > 0,
                string.format("%s ev[%d] has complete structured newsBrief tooltip data", label, i))
            local joined = table.concat({ ev.title, ev.note, nb.headline, nb.whyItMoves, nb.sectors, nb.foreverAlert }, " ")
            for _, bad in ipairs(FORBIDDEN_TERMS) do
                check(not joined:find(bad, 1, true), string.format("%s ev[%d] contains zero '%s'", label, i, bad))
            end
        end
        check(nextCount == 1 or (not seenUpcoming and nextCount == 0),
            label .. " flags exactly one upcoming NEXT event")
    end

    local prevPortal = _G.GetCVar("Portal")

    -- 5a. Pre-launch Dec 6 2026 16:30 UTC (EU) -> chronological: Row 1 DMF (DEC 07 NEXT), Row 2 Tier 1 Launch, Row 3 WV, Row 4 Prime Raid
    _G.SetCVar("Portal", "EU")
    Model.Invalidate()
    local calPre = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1796574600 })
    verifyCalendarCommon(calPre, "PreLaunch-Dec6-EU")
    check(calPre.meta.region == "EU" and calPre.meta.calendarSubtitle == "EU Server Time", "Pre-launch EU region/subtitle exact")
    check(calPre.calendar[1].id == "darkmoon_faire" and calPre.calendar[1].isNext == true and calPre.calendar[1].isLive == false
        and calPre.calendar[1].title == "Darkmoon Faire (Mulgore)",
        "Pre-launch Dec 6 2026 Row 1 chronologically sorts nearest Mulgore DMF (DEC 07) as NEXT")
    local evLaunchPre, idxLaunch = findEventById(calPre.calendar, "tier1_launch")
    check(evLaunchPre ~= nil and idxLaunch == 2
        and evLaunchPre.note:find("Barrow Deeps", 1, true) ~= nil
        and evLaunchPre.note:find("Hyjal", 1, true) ~= nil
        and evLaunchPre.note:find("Onyxia", 1, true) ~= nil,
        "Pre-launch Dec 6 2026 Row 2 shows Barrow Deeps / Hyjal / Onyxia Tier 1 launch")
    local evWvPre = findEventById(calPre.calendar, "winter_veil")
    check(evWvPre ~= nil and evWvPre.title == "Feast of Winter Veil" and evWvPre.isLive == false,
        "Pre-launch Dec 6 2026 includes upcoming Feast of Winter Veil")

    -- 5b. Post-launch Dec 10 2026 12:00 UTC (EU) -> Row 1 Mulgore DMF LIVE, plus EU WED 05:00 weekly reset
    local calPostEU = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1796904000 })
    verifyCalendarCommon(calPostEU, "PostLaunch-Dec10-EU")
    check(calPostEU.calendar[1].id == "darkmoon_faire" and calPostEU.calendar[1].title == "Darkmoon Faire (Mulgore)"
        and calPostEU.calendar[1].isLive == true,
        "Post-launch Dec 10 2026 sorts LIVE Mulgore DMF (Mon Dec 7 - Mon Dec 14) to Row 1")
    local evResetEU = findEventById(calPostEU.calendar, "weekly_reset")
    check(evResetEU ~= nil and evResetEU.title == "EU Weekly Raid & Quest Reset" and evResetEU.day == "WED 05:00",
        "Post-launch Dec 10 2026 EU repeats weekly reset at WED 05:00")

    -- 5c. Post-launch Dec 10 2026 12:00 UTC (US) -> Row 1 Mulgore DMF LIVE, plus US TUE 07:00 weekly reset
    _G.SetCVar("Portal", "US")
    Model.Invalidate()
    local calPostUS = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1796904000 })
    verifyCalendarCommon(calPostUS, "PostLaunch-Dec10-US")
    check(calPostUS.meta.region == "US" and calPostUS.meta.calendarSubtitle == "US Server Time", "Post-launch US region/subtitle exact")
    local evResetUS = findEventById(calPostUS.calendar, "weekly_reset")
    check(evResetUS ~= nil and evResetUS.title == "US Weekly Raid & Quest Reset" and evResetUS.day == "TUE 07:00",
        "Post-launch Dec 10 2026 US repeats weekly reset at TUE 07:00")

    -- 5d. Winter Veil LIVE Dec 16 2026 + P2 boundary fix Jan 2 23:59:30 ST (both sort LIVE Winter Veil to Row 1!)
    _G.SetCVar("Portal", "EU")
    Model.Invalidate()
    local calWV = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1797422400 })
    verifyCalendarCommon(calWV, "WinterVeil-Dec16-EU")
    check(calWV.calendar[1].id == "winter_veil" and calWV.calendar[1].isLive == true,
        "Winter Veil is LIVE on Dec 16 2026 and sorts to Row 1")
    local calWVEnd = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1798930770 })
    verifyCalendarCommon(calWVEnd, "WinterVeil-Jan2End-EU")
    check(calWVEnd.calendar[1].id == "winter_veil" and calWVEnd.calendar[1].isLive == true,
        "Winter Veil stays LIVE through Jan 2 23:59:59 ST (P2 59s boundary fix)")

    -- 5e. Odd-month DMF Questie rule: Jan 5 2027 12:00 UTC -> Elwynn DMF LIVE at Row 1
    local calJan = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1799150400 })
    verifyCalendarCommon(calJan, "DMF-Jan5-2027-EU")
    check(calJan.calendar[1].id == "darkmoon_faire" and calJan.calendar[1].title == "Darkmoon Faire (Elwynn)"
        and calJan.calendar[1].isLive == true,
        "Odd-month Jan 5 2027 sorts LIVE Elwynn Darkmoon Faire to Row 1 per Questie firstWeekday rule")

    -- 5f. Spring off-holiday Mar 10 2027 12:00 UTC -> rotates off Winter Veil to STV Fishing / Weekend Raid
    local calMar = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1804680000 })
    verifyCalendarCommon(calMar, "Spring-Mar10-2027-EU")
    check(findEventById(calMar.calendar, "winter_veil") == nil
        and (findEventById(calMar.calendar, "stv_fishing") ~= nil or findEventById(calMar.calendar, "weekend_raid_writ") ~= nil),
        "Spring Mar 10 2027 rotates off Winter Veil cleanly to STV Fishing / Weekend Raid")

    _G.SetCVar("Portal", prevPortal ~= "" and prevPortal or "EU")
    Model.Invalidate()
end

---------------------------------------------------------------------------------------------------
-- 6. Charts Anti-Aliased Diagonal Lines & Real Ask-Only DepthPane (GoblinFinanceCharts.lua)
---------------------------------------------------------------------------------------------------
do
    local testCanvas = CreateFrame("Frame", nil, _G.UIParent)
    testCanvas:SetSize(360, 120)

    local diagLine = testCanvas:CreateLine(nil, "ARTWORK")
    Charts.SetLine(diagLine, testCanvas, 10, 15, 95, 70, 2.0, 0.20, 0.75, 0.95, 0.90)
    check(type(diagLine._texture) == "string" and diagLine._texture:lower():match("line_soft%.tga$") ~= nil,
        "Diagonal Charts.SetLine applies line_soft.tga texture")
    check(type(diagLine._vertexColor) == "table" and approxEq(diagLine._vertexColor[1], 0.20, 1e-4)
        and approxEq(diagLine._vertexColor[2], 0.75, 1e-4) and approxEq(diagLine._vertexColor[4], 0.90, 1e-4),
        "Diagonal Charts.SetLine sets _vertexColor RGBA")
    check(diagLine._colorTexture == nil, "Diagonal Charts.SetLine does NOT call SetColorTexture")
    check(approxEq(diagLine._thickness, 2.0 * 1.22, 1e-4), "Diagonal Charts.SetLine applies 1.22x anti-aliased thickness")

    local hLine = testCanvas:CreateLine(nil, "ARTWORK")
    Charts.SetLine(hLine, testCanvas, 10, 40, 120, 40, 1.5, 0.50, 0.60, 0.70, 0.80)
    check(type(hLine._colorTexture) == "table" and approxEq(hLine._colorTexture[1], 0.50, 1e-4)
        and approxEq(hLine._colorTexture[4], 0.80, 1e-4),
        "Horizontal Charts.SetLine keeps solid crisp _colorTexture")
    check(hLine._texture == nil, "Horizontal Charts.SetLine does NOT apply soft texture")
    check(approxEq(hLine._thickness, 1.5, 1e-4), "Horizontal Charts.SetLine keeps exact thickness")

    local vLine = testCanvas:CreateLine(nil, "ARTWORK")
    Charts.SetLine(vLine, testCanvas, 45, 10, 45, 90, 1.5, 0.90, 0.30, 0.40, 1.0)
    check(type(vLine._colorTexture) == "table" and approxEq(vLine._colorTexture[1], 0.90, 1e-4),
        "Vertical Charts.SetLine keeps solid crisp _colorTexture")
    check(vLine._texture == nil, "Vertical Charts.SetLine does NOT apply soft texture")

    -- Wave 2: Charts.SetLine texture fallback resets SetRotation(0) when len < 1
    local texLine = testCanvas:CreateTexture(nil, "ARTWORK")
    local lastRot = 1.23
    texLine.SetRotation = function(_, r) lastRot = r end
    Charts.SetLine(texLine, testCanvas, 20, 20, 20.2, 20.2, 1.5, 1, 1, 1, 1)
    check(lastRot == 0, "Charts.SetLine texture fallback calls SetRotation(0) when len < 1")

    local dp = Charts.CreateDepthPane(testCanvas)
    dp:SetSize(340, 72)
    local ddSnap = Model.BuildDeepDiveSnapshot("LOTUS", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    dp:Render(ddSnap.orderBook)
    check(dp._lblTiers:GetText() == "6 TIERS", "DepthPane renders '6 TIERS'")
    check(dp._lblMidTop:GetText() == "7D AVG 13.20g", "DepthPane renders '7D AVG 13.20g'")
    check(dp._lblBbo:GetText() == "AH ASK CURVE", "DepthPane renders 'AH ASK CURVE'")
    check(dp._avgDashes[1]:IsShown(), "DepthPane draws vertical 7D AVG dashed marker when inside tier range")
    check(not dp._emptyLbl:IsShown(), "DepthPane hides empty label when Ask tiers exist")
    -- Wave 2: 3-zone DepthPane fill colors on LOTUS (tier 1 teal upTv, tier 2 amber dead-zone, tier 4 coral downTv)
    local c1 = dp._askFills[1]._colorTexture
    local c2 = dp._askFills[2]._colorTexture
    local c4 = dp._askFills[4]._colorTexture
    check(type(c1) == "table" and c1[2] > c1[1] and type(c2) == "table" and c2[1] > 0.8 and c2[2] > 0.5
        and type(c4) == "table" and c4[1] > 0.8 and c4[2] < 0.5,
        "DepthPane shades 3 economic zones cleanly (teal flip-profit, amber 5% dead-zone, coral Ask Wall)")

    -- Round 3: DepthPane 7D AVG centered TOP, 0 + visible edge dashed marker + '7D AVG 20.00g >' when mktAvg > maxAskPx
    dp:Render({
        isAskOnly = true,
        marketAvg7d = 20.00,
        asks = { { px = 10.0, qty = 5, cum = 5, isFlipProfitable = true }, { px = 11.0, qty = 10, cum = 15, isFlipProfitable = true } },
    })
    local midPt, _, _, midOffX = dp._lblMidTop:GetPoint(1)
    check(midPt == "TOP" and midOffX == 0 and dp._avgDashes[1]:IsShown() and dp._lblMidTop:GetText() == "7D AVG 20.00g >",
        "DepthPane centers '7D AVG 20.00g >' at TOP (0) and shows edge marker when mktAvg > maxAskPx (got pt="
        .. tostring(midPt) .. ", x=" .. tostring(midOffX) .. ", txt=" .. tostring(dp._lblMidTop:GetText()) .. ")")

    dp:Render({ isAskOnly = true, asks = {}, bids = {}, marketAvg7d = 13.20 })
    check(dp._emptyLbl:IsShown() and dp._emptyLbl:GetText() == "No AH depth tiers in snapshot",
        "DepthPane shows honest empty state when zero Ask tiers exist")
    check(not dp._askLines[1]:IsShown() and not dp._askFills[1]:IsShown(), "DepthPane hides all step lines/fills on empty book")

    -- Wave 2: CreateCandlestickPane respects showS1 == false (omits floor-clamped S1 pill & inline tag)
    local cp = Charts.CreateCandlestickPane(testCanvas)
    cp:SetSize(520, 200)
    local priceDataNoS1 = {}
    for k, v in pairs(ddSnap.panes.price) do priceDataNoS1[k] = v end
    priceDataNoS1.showS1 = false
    cp:Render(priceDataNoS1, { visibility = { pivots = true } })
    local foundS1Pill, foundS1Tag = false, false
    for i = 1, #cp._pivPills do
        local pp = cp._pivPills[i]
        if pp:IsShown() and tostring(pp._txt:GetText() or ""):sub(1, 3) == "S1 " then foundS1Pill = true end
    end
    for i = 1, #cp._pivInlineTags do
        local tg = cp._pivInlineTags[i]
        if tg:IsShown() and tg._txt:GetText() == "S1" then foundS1Tag = true end
    end
    check(not foundS1Pill and not foundS1Tag, "CandlestickPane omits floor-clamped S1 right pill and inline tag when showS1 == false")

    -- Wave 2: CreateCorrelationMatrix hides unused cells when shrinking n < MAX_CORR_N (8 -> 4)
    local cm = Charts.CreateCorrelationMatrix(testCanvas)
    cm:SetSize(380, 220)
    local sn2Corr = Model.BuildView2Snapshot("24H", false, { econKey = SEED_ECON, now = SEED_NOW })
    cm:Render(sn2Corr.correlation)
    check(cm._cells[64]:IsShown(), "CorrelationMatrix shows cell (8,8) on 8x8 render")
    cm:Render({
        tickers = { "A", "B", "C", "D" },
        matrix = {
            { 1.0, 0.4, 0.2, -0.1 },
            { 0.4, 1.0, 0.3, 0.0 },
            { 0.2, 0.3, 1.0, 0.5 },
            { -0.1, 0.0, 0.5, 1.0 },
        },
        windowKey = "24H",
    })
    check(cm._cells[1]:IsShown() and cm._cells[28]:IsShown()
        and not cm._cells[5]:IsShown() and not cm._cells[33]:IsShown() and not cm._cells[64]:IsShown(),
        "CorrelationMatrix hides unused cells beyond n x n when rendering smaller matrix")

    testCanvas:Hide()
end

---------------------------------------------------------------------------------------------------
-- 7. Host Integration (MerchantMaster.lua) & Header Verification (UI_GoblinFinance.lua)
---------------------------------------------------------------------------------------------------
do
    local ui = app.ui
    check(ui.navOrder and ui.navOrder[1] and ui.navOrder[1].key == "goblin_finance",
        "Goblin Finance is the #1 first nav item under OVERVIEW")
    check(ui.navOrder[1].labelFs and ui.navOrder[1].labelFs:GetText() == "Goblin Finance",
        "Goblin Finance nav label matches 'Goblin Finance'")
    check(ui.navOrder[2] and ui.navOrder[2].key == "dashboard",
        "Today's Overview sits immediately below Goblin Finance")
    check(ui.goblinFinanceContainer ~= nil, "app.ui.goblinFinanceContainer created")
    check(type(app.ensureGoblinFinanceView) == "function", "app.ensureGoblinFinanceView exported")

    local lastNav = ui.navOrder[#ui.navOrder]
    local stdBottomY = lastNav._points[1][5] - lastNav:GetHeight()
    local stdWalletTopY = -(730 - 12 - ui.walletCard:GetHeight())
    check(stdBottomY > stdWalletTopY, "Standard skin sidebar nav clears walletCard")

    if ns.Theme and ns.Theme.SetSkin then
        local priorSkin = ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
        ns.Theme.SetSkin("goblin", true)
        if app.refreshSkinLayout then app.refreshSkinLayout(true) end
        local _, _, _, _, custLastY = lastNav:GetPoint(1)
        local custBottomY = custLastY - lastNav:GetHeight()
        local gobWalletTopY = -((730 - 20 - 20 - 54) - 24 - ui.walletCard:GetHeight())
        check(custBottomY > gobWalletTopY, "Goblin custom skin sidebar nav clears walletCard")
        ns.Theme.SetSkin(priorSkin, true)
        if app.refreshSkinLayout then app.refreshSkinLayout(true) end
    end

    app.panel:Show()
    _G.MerchantMasterDB.goblinFinanceView = nil
    app.setTab("goblin_finance")
    check(app.activeTab == "goblin_finance", "app.setTab('goblin_finance') activates tab")
    check(ui.goblinFinanceContainer:IsShown(), "goblinFinanceContainer shown on goblin_finance tab")
    local gfView = ui.goblinFinanceView
    check(gfView ~= nil and gfView:IsShown(), "ensureGoblinFinanceView lazily creates and shows UI_GoblinFinance")

    -- Header verification: _brandTitle == nil, zero 'MerchantMaster' text, GOBLIN FINANCE pill present
    check(gfView._brandTitle == nil, "Header removes redundant _brandTitle (self._brandTitle == nil)")
    check(gfView._brandBadge ~= nil and gfView._brandBadge:IsShown(), "Header keeps GOBLIN FINANCE _brandBadge pill")
    local foundBadgeText, foundMerchantMaster = false, false
    for i = 1, #createdFrames do
        local f = createdFrames[i]
        if f and isDescendantOf(f, gfView._header) and type(f._regions) == "table" then
            for ri = 1, #f._regions do
                local reg = f._regions[ri]
                if reg and reg._type == "FontString" then
                    local txt = stripWoWColors(reg:GetText())
                    if txt == "GOBLIN FINANCE" then foundBadgeText = true end
                    if txt:find("MerchantMaster", 1, true) then foundMerchantMaster = true end
                end
            end
        end
    end
    check(foundBadgeText, "Header displays 'GOBLIN FINANCE' pill text")
    check(not foundMerchantMaster, "Header contains ZERO 'MerchantMaster' text")
    local pt, rel = gfView._brandBadge:GetPoint(1)
    check(pt == "LEFT" and rel == gfView._brandLogo, "GOBLIN FINANCE pill anchors directly to logo_gf")

    -- Step 1C: Plain-English empty search copy ("No matching items or tickers found")
    gfView:ApplyExternalSearch("zzz_nonexistent_item_99999", false)
    check(gfView._searchEmpty and gfView._searchEmpty:IsShown()
        and gfView._searchEmpty:GetText() == "No matching items or tickers found",
        "Search empty state reads 'No matching items or tickers found' (got "
        .. tostring(gfView._searchEmpty and gfView._searchEmpty:GetText()) .. ")")
    gfView:CloseDropdown()

    -- /mm finance slash command
    local slashFn = _G.SlashCmdList and _G.SlashCmdList.MERCHANTMASTER
    check(type(slashFn) == "function", "MERCHANTMASTER slash command handler registered")
    if slashFn then
        app.setTab("dashboard")
        slashFn("finance")
        check(app.activeTab == "goblin_finance", "/mm finance routes directly to goblin_finance tab")
        slashFn("finance view2")
        check(app.activeTab == "goblin_finance" and gfView:GetState().activeView == "view2",
            "/mm finance view2 switches to View 2")
        slashFn("finance view1")
        check(gfView:GetState().activeView == "view1", "/mm finance view1 switches back to View 1")
    end
end

local gfView = app.ui.goblinFinanceView
gfView:Layout(1320, 812)
gfView:SetView("view1")

---------------------------------------------------------------------------------------------------
-- 8. View 1 UI Verification (Black Lotus 12.51g Inline, Hero Dual Pills, 8 Sector Rows, Calendar Tooltips)
---------------------------------------------------------------------------------------------------
do
    local v1 = gfView._views.view1
    check(v1 ~= nil and v1:IsShown(), "View 1 is created and shown")
    v1:SetData("LOTUS", nil, { econKey = SEED_ECON, now = SEED_NOW })

    local hero = v1._heroCard
    local rawPxTxt = hero._priceValFs:GetText()
    local cleanPxTxt = stripWoWColors(rawPxTxt)
    check(rawPxTxt:find("12.51", 1, true) ~= nil and rawPxTxt:find("g|r", 1, true) ~= nil and cleanPxTxt == "12.51g",
        "View 1 Black Lotus _priceValFs renders '12.51' + amber 'g' inline")
    check(hero._priceUnitFs == nil,
        "View 1 _priceUnitFs removed (no separate colliding unit FontString)")
    local dPt, dRel, dRelPt, dOffX = hero._deltaFs:GetPoint(1)
    check(dPt == "BOTTOMLEFT" and dRel == hero._priceValFs and dRelPt == "BOTTOMRIGHT" and dOffX > 0,
        "View 1 _deltaFs anchors cleanly to _priceValFs with positive offset (zero -5 overlap)")

    -- Step 1C: Hero Dual Pills (Chart Trend + Catalyst) & trimmed _metaFs
    check(hero._trendPill ~= nil and hero._trendPill:IsShown(), "View 1 Hero displays Chart Trend pill")
    check(hero._catPill ~= nil and hero._catPill:IsShown() and hero._catPill._txt:GetText():find("LAUNCH", 1, true) ~= nil,
        "View 1 Hero displays distinct LAUNCH Catalyst pill on LOTUS pre-launch (" .. tostring(hero._catPill and hero._catPill._txt:GetText()) .. ")")
    check(not (hero._metaFs:GetText() or ""):find("Currency in Gold", 1, true),
        "View 1 Hero _metaFs trims redundant 'Currency in Gold (g)' boilerplate")

    local subTxt = stripWoWColors(hero._subFs:GetText())
    check(subTxt:find("Ask #1 12.51g", 1, true) ~= nil and subTxt:find("7D", 1, true) ~= nil
        and subTxt:find("50g Cap", 1, true) ~= nil and not subTxt:find("Listed", 1, true),
        "View 1 hero subtitle shows real Ask #1, 7D Avg, and 50g Cap without redundant Listed spam (got '" .. subTxt .. "')")
    check(not subTxt:find("Bid", 1, true) and not subTxt:find("Float", 1, true),
        "View 1 hero subtitle contains zero fake Bid/Float strings")

    -- Round 3: Sector subtitle "1D Gold-Weighted", "Realm Breadth", responsive Sector ticks, Movers polarity/64px pill, LOTUS NPC Cap
    check(v1._sectorCard.subtitleText:GetText() == "1D Gold-Weighted",
        "View 1 Sector card subtitle reads '1D Gold-Weighted'")
    check(v1._breadthCard.titleText:GetText() == "Realm Breadth",
        "View 1 Breadth card title renamed to honest 'Realm Breadth'")
    check(v1._moversCard._colHdr._cSpark:GetText() == "24H",
        "View 1 Movers sparkline column header shows dynamic '24H'")
    local lotusBotTxt = stripWoWColors(v1._summaryCard._roiRow._pill._txt:GetText())
    check(v1._summaryCard._roiRow._mode == "NPC_CAP" and lotusBotTxt:match("^50g | %+%d+%%") ~= nil,
        "View 1 Quote Summary shows dynamic NPC Cap ('50g | +...') for Mister Graphed capped LOTUS (got '" .. lotusBotTxt .. "')")

    -- Wave 2: Sector responsive ticks hide ticks[2] & ticks[4] when trackW < 170 (1320x812)
    local secTicks = v1._sectorCard._scaleRow._ticks
    check(v1._sectorCard._trackW < 170 and secTicks[1]:IsShown() and secTicks[3]:IsShown() and secTicks[5]:IsShown()
        and (not secTicks[2]:IsShown()) and (not secTicks[4]:IsShown()),
        "View 1 Sector hides intermediate ticks[2]/ticks[4] when trackW < 170 to prevent collision")

    -- Wave 2: Movers uniform >= 64px change pill width, no stray space before 'g', sparkline polarity matches chgPct
    for i = 1, 6 do
        local mr = v1._moversCard._rows[i]
        if mr:IsShown() and mr._rowData then
            check((mr._chgPill:GetWidth() or 0) >= 64, "View 1 Mover row #" .. i .. " change pill width >= 64px")
            local pTxt = stripWoWColors(mr._priceFs:GetText())
            check(not pTxt:find(" g", 1, true), "View 1 Mover row #" .. i .. " price has zero stray space before 'g'")
            local chg = mr._rowData.chgPct or 0
            local pillTxt = stripWoWColors(mr._chgPill._txt:GetText())
            check((chg >= 0 and pillTxt:sub(1, 1) == "+") or (chg < 0 and pillTxt:sub(1, 1) == "-"),
                "View 1 Mover row #" .. i .. " pill polarity matches chgPct")
        end
    end

    -- Wave 2: SALT (>999% CD) renders compact "+Xg (CD)" in View 1 Quote Summary
    v1:SetData("SALT", "24H", { econKey = SEED_ECON, now = SEED_NOW })
    local saltRoiV1 = stripWoWColors(v1._summaryCard._roiRow._pill._txt:GetText())
    check(saltRoiV1:match("^%+%d+%.%dg %(CD%)$") ~= nil,
        "View 1 SALT renders compact cooldown ROI '+Xg (CD)' (got " .. tostring(saltRoiV1) .. ")")
    v1:SetData("LOTUS", nil, { econKey = SEED_ECON, now = SEED_NOW })
    v1._tfUserOverride = false

    -- 8 Sector Performance rows
    check(type(v1._sectorCard._rows) == "table" and #v1._sectorCard._rows == 8, "View 1 Sector card has 8 rows")
    for i = 1, 8 do
        local sr = v1._sectorCard._rows[i]
        check(sr:IsShown() and sr._secData ~= nil and #stripWoWColors(sr._nameFs:GetText()) > 0,
            "View 1 sector row #" .. i .. " is shown and populated")
    end

    -- Calendar interactive rows & newsBrief hover tooltip
    local calCard = v1._calendarCard
    check(calCard.subtitleText:GetText() == "EU Server Time", "View 1 Calendar subtitle shows 'EU Server Time'")
    for i = 1, 4 do
        local cr = calCard._rows[i]
        check(cr:GetObjectType() == "Button", "View 1 calendar row #" .. i .. " is an interactive Button")
        local onEnter = cr:GetScript("OnEnter")
        local onLeave = cr:GetScript("OnLeave")
        check(type(onEnter) == "function" and type(onLeave) == "function", "Calendar row #" .. i .. " has OnEnter/OnLeave")
        _G.GameTooltip:Hide()
        onEnter(cr)
        check(_G.GameTooltip:IsShown() and _G.GameTooltip:NumLines() >= 4,
            "Hovering calendar row #" .. i .. " populates structured newsBrief GameTooltip")
        local tipBlob = table.concat(_G.GameTooltip._lines or {}, "\n")
        check(tipBlob:find(cr._evData.newsBrief.headline, 1, true) ~= nil
            and tipBlob:find("WoW: Forever:", 1, true) ~= nil,
            "Calendar row #" .. i .. " tooltip displays newsBrief headline and Forever alert")
        onLeave(cr)
        check(not _G.GameTooltip:IsShown(), "Leaving calendar row #" .. i .. " hides GameTooltip")
    end

    -- Verify LIVE pill styling & chronological Row 1 promotion on Dec 10 2026 (Mulgore DMF live)
    v1:SetData("LOTUS", "24H", { econKey = SEED_ECON, now = 1796904000 })
    local dmfRow = calCard._rows[1]
    check(dmfRow._evData and dmfRow._evData.id == "darkmoon_faire"
        and dmfRow._nextPill:IsShown() and dmfRow._nextPill._txt:GetText() == "LIVE",
        "View 1 Calendar sorts LIVE Mulgore DMF to Row 1 with emerald 'LIVE' pill")
    v1:SetData("LOTUS", nil, { econKey = SEED_ECON, now = SEED_NOW })
    v1._tfUserOverride = false
end

---------------------------------------------------------------------------------------------------
-- 9. View 2 UI Verification (Synced TECH Column, ALL|BUY|NEUT|SELL|EVENT, Plain-English RRG/Corr, Paging)
---------------------------------------------------------------------------------------------------
do
    gfView:SetView("view2")
    local v2 = gfView._views.view2
    check(v2 ~= nil and v2:IsShown(), "View 2 is created and shown")
    check(v2.corrWinKey == "24H" and v2.corrWindow == "24H", "View 2 defaults correlation window to '24H'")
    check(v2.corrMode == "sectors", "View 2 defaults Correlation Matrix to SECTORS mode")
    check(#v2.corrWinBtns == 3
        and v2.corrWinBtns[1]._winKey == "24H"
        and v2.corrWinBtns[2]._winKey == "7D"
        and v2.corrWinBtns[3]._winKey == "ALL",
        "View 2 correlation window toggle buttons are 24H | 7D | ALL")

    -- Step 1C: Filter chips (ALL | BUY | NEUT | SELL | EVENT), Screener headers, RRG & Corr plain-English labels
    check(#v2.scrChips == 5 and v2.scrChips[1]._filterKey == "ALL" and v2.scrChips[2]._filterKey == "BUY"
        and v2.scrChips[3]._filterKey == "NEUT" and v2.scrChips[4]._filterKey == "SELL" and v2.scrChips[5]._filterKey == "EVENT",
        "View 2 Screener filter chips are ALL | BUY | NEUT | SELL | EVENT")
    check(v2.scrColBtns[6]._txt:GetText():find("VS 7D AVG", 1, true) ~= nil, "Screener col 6 header is VS 7D AVG")
    check(v2.scrColBtns[8]._txt:GetText():find("CRAFT ROI", 1, true) ~= nil, "Screener col 8 header is CRAFT ROI")
    check(v2.scrColBtns[9]._txt:GetText():find("TECH (1H)", 1, true) ~= nil, "Screener col 9 header is TECH (1H) on 24H window")
    check(v2.rrgHelpBtn ~= nil and v2.rrgTfPill ~= nil, "View 2 RRG includes ? cheat-sheet button and TF pill")
    check(v2.corrKpis[1]._lbl:GetText() == "AVG CO-MOVE"
        and v2.corrKpis[2]._lbl:GetText() == "MARKET SYNC"
        and v2.corrKpis[3]._lbl:GetText() == "INDEP. BETS",
        "View 2 Correlation KPIs use plain-English AVG CO-MOVE / MARKET SYNC / INDEP. BETS")
    local topNegR = v2._snap and v2._snap.correlation and v2._snap.correlation.topNeg and v2._snap.correlation.topNeg[1] and v2._snap.correlation.topNeg[1].r or 0
    local expNegHdr = (topNegR >= -0.10) and "LEAST LINKED" or "OPPOSITE MOVERS (HEDGES)"
    check(v2.corrNegHdr:GetText() == expNegHdr,
        "View 2 Correlation hedge header reads '" .. expNegHdr .. "' (got '" .. tostring(v2.corrNegHdr:GetText()) .. "')")

    -- Round 3: KPI Card 1 footer Left -> Center -> Right parity (Gold Up | Flt | Dn)
    local kpi1 = v2.cards and v2.cards[1]
    check(kpi1 ~= nil and kpi1._subL:GetText() == "Gold Up"
        and kpi1._subC:GetText() == "Flt" and kpi1._subR:GetText() == "Dn",
        "View 2 KPI Card 1 footer aligns Gold Up | Flt | Dn under dual stacked Count/Gold bars")

    -- Round 3: RRG header _subFs hidden when rpw < 600, compact 2-line ROTATION SUMMARY (rrgSumCounts + rrgSumCue + rrgRegimeBox._hit)
    check((v2.rrgPanel:GetWidth() or 0) < 600 and not v2.rrgPanel._subFs:IsShown(),
        "View 2 RRG hides _subFs when panel width < 600px (zero truncation)")
    check(v2.rrgSumCounts ~= nil and #(stripWoWColors(v2.rrgSumCounts:GetText())) > 0
        and v2.rrgSumCue ~= nil and #(stripWoWColors(v2.rrgSumCue:GetText())) > 0,
        "View 2 RRG renders compact ROTATION SUMMARY with populated rrgSumCounts and rrgSumCue")
    check(v2.rrgRegimeBox and v2.rrgRegimeBox._hit ~= nil, "View 2 ROTATION SUMMARY exposes hover _hit tooltip frame")
    if v2.rrgRegimeBox and v2.rrgRegimeBox._hit then
        local onEnt = v2.rrgRegimeBox._hit:GetScript("OnEnter")
        local onLve = v2.rrgRegimeBox._hit:GetScript("OnLeave")
        if onEnt then onEnt(v2.rrgRegimeBox._hit) end
        check(_G.GameTooltip:IsShown(), "Hovering View 2 ROTATION SUMMARY opens full regime tooltip")
        if onLve then onLve(v2.rrgRegimeBox._hit) end
    end

    -- Wave 2: Treemap dynamic header renders full 'CLOTH' when width fits
    local clothHdrTxt = nil
    local tmSecs = v2._snap and v2._snap.treemap and v2._snap.treemap.sectors or {}
    for si = 1, #tmSecs do
        if tmSecs[si].name == "Cloth" and v2.tmPane._secBoxes[si] then
            clothHdrTxt = v2.tmPane._secBoxes[si].title:GetText()
        end
    end
    check(clothHdrTxt == "CLOTH", "View 2 Treemap dynamic header renders full 'CLOTH' (got " .. tostring(clothHdrTxt) .. ")")

    -- Wave 2: Screener SALT compact '+Xg CD' formatting & TURN/STK sorting by unclamped sellThrough
    local arbColBtn, relColBtn = nil, nil
    for i = 1, #v2.scrColBtns do
        local k = v2.scrColBtns[i]._colDef and v2.scrColBtns[i]._colDef.key
        if k == "craftArbPct" then arbColBtn = v2.scrColBtns[i]
        elseif k == "relVol" then relColBtn = v2.scrColBtns[i] end
    end
    check(arbColBtn ~= nil and relColBtn ~= nil, "View 2 Screener exposes craftArbPct and relVol sortable column buttons")
    arbColBtn:GetScript("OnClick")(arbColBtn)
    check(v2.scrRows[1]._rowData and v2.scrRows[1]._rowData.sym == "SALT",
        "Sorting Screener by CRAFT ROI descending puts SALT (>999% CD) at Row 1")
    local saltScrTxt = stripWoWColors(v2.scrRows[1]._arbFs:GetText())
    check(saltScrTxt:match("^%+%d+%.%dg CD$") ~= nil,
        "View 2 Screener renders SALT extreme cooldown ROI as compact '+Xg CD' (got " .. tostring(saltScrTxt) .. ")")

    relColBtn:GetScript("OnClick")(relColBtn)
    if v2._isTurnStkMode then
        local prevST = 1e18
        for i = 1, 10 do
            local rd = v2.scrRows[i] and v2.scrRows[i]._rowData
            if rd and rd.sellThrough ~= nil then
                check(rd.sellThrough <= prevST + 1e-6,
                    "Screener TURN/STK sorts strictly descending by sellThrough at row #" .. i)
                prevST = rd.sellThrough
            end
        end
    end
    -- Restore default sort (chg1d desc)
    v2.scrColBtns[3]:GetScript("OnClick")(v2.scrColBtns[3])

    -- Click 7D -> verifies Screener Col 9 switches to TECH (1D) AND row click forwards tfKey="1D" into Deep Dive!
    v2.corrWinBtns[2]:Click("LeftButton")
    check(v2.corrWinKey == "7D" and v2._snap.correlation.windowKey == "7D", "Clicking 7D switches Correlation Matrix to 7D")
    check(v2.scrColBtns[9]._txt:GetText():find("TECH (1D)", 1, true) ~= nil, "Screener col 9 updates to TECH (1D) on 7D window")
    local firstRow = v2.scrRows[1]
    check(firstRow and firstRow:IsShown() and firstRow._rowData ~= nil, "Screener row 1 is shown")
    local expectedVerdict1D = firstRow._rowData.signal
    firstRow:Click("LeftButton")
    local ddSync = gfView._views.deepdive
    check(gfView:GetState().mode == "deepdive" and ddSync._tfKey == "1D"
        and ddSync._snap.technicalRating.verdict.text == expectedVerdict1D,
        "Clicking Screener row on 7D opens Deep Dive on 1D with identical verdict (0 click-through contradictions)")
    gfView:BackFromDeepDive()

    v2.corrWinBtns[3]:Click("LeftButton")
    check(v2.corrWinKey == "ALL" and v2._snap.correlation.windowKey == "ALL", "Clicking ALL switches Correlation Matrix to ALL")
    v2.corrWinBtns[1]:Click("LeftButton")
    check(v2.corrWinKey == "24H" and v2._snap.correlation.windowKey == "24H", "Clicking 24H switches Correlation Matrix back to 24H")

    v2.corrModeBtns[2]:GetScript("OnClick")(v2.corrModeBtns[2])
    check(v2.corrMode == "items" and v2._snap.correlation.mode == "items", "Clicking ITEMS toggles 8x8 Correlation Matrix to items mode")
    v2.corrModeBtns[1]:GetScript("OnClick")(v2.corrModeBtns[1])
    check(v2.corrMode == "sectors" and v2._snap.correlation.mode == "sectors", "Clicking SECTORS toggles 8x8 Correlation Matrix back to sectors mode")

    -- Screener paging & mouse wheel (zero allocations)
    local fBeforePg, rBeforePg = #createdFrames, countAllRegions()
    v2.scrPagerNext:GetScript("OnClick")(v2.scrPagerNext)
    check(v2.screenerOffset == 14 and v2.scrPagerLbl:GetText() == "15-28/35",
        "Screener Next page advances to rows 15-28/35")
    v2.scrPagerNext:GetScript("OnClick")(v2.scrPagerNext)
    check(v2.screenerOffset == 21 and v2.scrPagerLbl:GetText() == "22-35/35",
        "Screener final page clamps cleanly to rows 22-35/35")
    v2.scrRowsWrap:GetScript("OnMouseWheel")(v2.scrRowsWrap, 1)
    check(v2.screenerOffset == 18, "Screener mouse wheel scrolls smoothly upward by 3 rows")
    v2.scrPagerPrev:GetScript("OnClick")(v2.scrPagerPrev)
    v2.scrPagerPrev:GetScript("OnClick")(v2.scrPagerPrev)
    check(v2.screenerOffset == 0 and #createdFrames == fBeforePg and countAllRegions() == rBeforePg,
        "Screener paging & wheel scrolling allocate 0 frames and 0 regions")
end

---------------------------------------------------------------------------------------------------
-- 10. Deep Dive UI Verification (CHART TREND, _ctxStrip, Live Pill, Ask Ladder, Box 3 Cap/Craft/Vendor)
---------------------------------------------------------------------------------------------------
do
    gfView:OpenDeepDive("LOTUS", "view1", "1H")
    gfView:Layout(1320, 812)
    gfView:Render(false)
    local dd = gfView._views.deepdive
    check(dd ~= nil and dd:IsShown(), "Deep Dive view shown")
    check(dd._tfKey == "1H", "Deep Dive renders 1H timeframe")
    check(#dd._tfBtns == 3 and dd._tfBtns[1]._tfKey == "1H" and dd._tfBtns[2]._tfKey == "4H" and dd._tfBtns[3]._tfKey == "1D",
        "Deep Dive timeframe buttons are 1H | 4H | 1D")

    -- Step 1C Card 1: CHART TREND (1H), active signal count badge, _ctxStrip (Catalyst + Econ pills), live _livePill
    check(dd._ratingHdr and dd._ratingHdr._title:GetText() == "CHART TREND (1H)",
        "Deep Dive Card 1 header renders 'CHART TREND (1H)'")
    check(dd._ratingTfBadge._txt:GetText() == "10/15 ACTIVE",
        "Deep Dive Card 1 badge renders honest '10/15 ACTIVE' (got " .. tostring(dd._ratingTfBadge._txt:GetText()) .. ")")
    check(dd._ctxStrip ~= nil and dd._ctxStrip:IsShown() and dd._ctxCatPill ~= nil and dd._ctxEconPill ~= nil,
        "Deep Dive Card 1 renders bottom Dual-Layer _ctxStrip with Catalyst + Economic Bound pills")
    check(dd._ctxCatPill._txt:GetText():find("LAUNCH", 1, true) ~= nil or dd._ctxCatPill._txt:GetText():find("PRIME", 1, true) ~= nil or dd._ctxCatPill._txt:GetText():find("RAID", 1, true) ~= nil,
        "Deep Dive LOTUS Catalyst pill surfaces raid catalyst (" .. tostring(dd._ctxCatPill._txt:GetText()) .. ")")
    check(dd._livePill ~= nil and not dd._livePill._txt:GetText():find("RAID PEAK", 1, true),
        "Deep Dive topbar _livePill shows honest server status instead of hardcoded RAID PEAK ("
        .. tostring(dd._livePill._txt:GetText()) .. ")")
    -- Round 3: Dead inner _backBtn and dead Left Tool Rail completely removed
    check(dd._backBtn == nil and dd._toolRail == nil and dd._railBtns == nil,
        "Deep Dive removes dead inner _backBtn and Left Tool Rail completely")

    -- Wave 2: Pivot card continuous _dashLine swatch (shown on plotted R1/P, hidden on unplotted R3/S3)
    check(dd._pivRows[3]._dashLine ~= nil and dd._pivRows[3]._dashLine:IsShown()
        and dd._pivRows[4]._dashLine ~= nil and dd._pivRows[4]._dashLine:IsShown()
        and not dd._pivRows[1]._dashLine:IsShown() and not dd._pivRows[7]._dashLine:IsShown(),
        "Deep Dive Pivot card renders continuous _dashLine swatch on plotted levels and hides on unplotted")

    -- Card 3: Header, column headers, <= 10 ascending Ask rows, bottom buying reference strip
    check(dd._obHdr and dd._obHdr._title and dd._obHdr._title:GetText() == "AH ASK LADDER & RESET COST",
        "Deep Dive Card 3 header renders 'AH ASK LADDER & RESET COST'")
    check(dd._obTh[1]:GetText() == "ASK PRICE" and dd._obTh[2]:GetText() == "QTY"
        and dd._obTh[3]:GetText() == "CUM" and dd._obTh[4]:GetText() == "CUM COST",
        "Deep Dive Card 3 columns are ASK PRICE | QTY | CUM | CUM COST")
    check(dd._obTierBadge._txt:GetText() == "6 TIERS | 161 LISTED",
        "Deep Dive Card 3 badge shows '6 TIERS | 161 LISTED' when all listed supply is covered")
    check(dd._obBidLbl:GetText():find("BELOW 7D AVG", 1, true) ~= nil,
        "Deep Dive Card 3 shows teal 'BELOW 7D AVG' bar when flip-profitable supply exists (LOTUS)")
    check(type(dd._obAskRows) == "table" and #dd._obAskRows == 10, "Deep Dive pre-allocates 10 Ask rows")
    local shownRows, prevPx = 0, -1
    for i = 1, 10 do
        local r = dd._obAskRows[i]
        if r:IsShown() then
            shownRows = shownRows + 1
            local pxNum = tonumber((r._px:GetText() or ""):match("([%d%.]+)")) or 0
            check(pxNum > prevPx, "Deep Dive Ask row #" .. i .. " price is strictly ascending")
            prevPx = pxNum
        end
    end
    check(shownRows == 6 and shownRows <= 10, "Deep Dive renders 6 shown ascending Ask rows (<= 10)")

    -- Step 1C Bottom Buying Reference Strip:
    --   1) LOTUS (vendorCapG=50, craftCostG=0) -> Box 3 renders VENDOR CAP 50.00g
    check(type(dd._obRefBoxes) == "table" and #dd._obRefBoxes == 3, "Deep Dive has 3 bottom buying reference boxes")
    check(dd._obRefBoxes[1]._lbl:GetText() == "7D MKT AVG" and dd._obRefBoxes[1]._val:GetText() == "13.20g",
        "Reference box 1 renders 7D MKT AVG = 13.20g")
    check(dd._obRefBoxes[2]._lbl:GetText() == "30D HIST" and dd._obRefBoxes[2]._val:GetText() == "14.00g",
        "Reference box 2 renders 30D HIST = 14.00g")
    check(dd._obRefBoxes[3]._lbl:GetText() == "NPC CAP" and dd._obRefBoxes[3]._val:GetText() == "50.00g",
        "Reference box 3 renders 'NPC CAP' = '50.00g' for Mister Graphed capped LOTUS (got "
        .. tostring(dd._obRefBoxes[3]._lbl:GetText()) .. "=" .. tostring(dd._obRefBoxes[3]._val:GetText()) .. ")")

    --   2) MONG (live Alchemy recipe) -> Box 3 switches to CRAFT COST
    dd:SetData("MONG", "1H")
    check(dd._obRefBoxes[3]._lbl:GetText() == "CRAFT COST" and dd._obRefBoxes[3]._val:GetText() ~= "--",
        "Reference box 3 switches to 'CRAFT COST' with live recipe floor on MONG")

    --   3) DRMF (merged Ask #1 qty=50, isTopTiersOnly 455/640, uncapped raw herb -> 6-tier box3: VENDOR FLOOR if >=5% spot else 5% BE RESALE)
    dd:SetData("DRMF", "1H")
    local drmfOb = dd._snap and dd._snap.orderBook
    local expDrmfBox3 = (drmfOb and drmfOb.vendorSellG and drmfOb.vendorSellG >= 0.05 * (drmfOb.rawMinAsk or 0.42))
        and "VENDOR FLOOR" or "5% BE RESALE"
    check(dd._obRefBoxes[3]._lbl:GetText() == expDrmfBox3,
        "Reference box 3 applies 6-tier priority on DRMF -> '" .. expDrmfBox3 .. "' (got '" .. tostring(dd._obRefBoxes[3]._lbl:GetText()) .. "')")
    check(stripWoWColors(dd._qSubFs:GetText()):find("Ask #1 0.42g x50", 1, true) ~= nil,
        "Deep Dive DRMF hero subtitle displays merged Ask #1 qty x50 matching ob.asks[1].qty (got "
        .. stripWoWColors(dd._qSubFs:GetText()) .. ")")
    check(dd._obTierBadge._txt:GetText() == "TOP 6 TIERS (455 / 640)",
        "Deep Dive DRMF Card 3 badge shows honest 'TOP 6 TIERS (455 / 640)' subset ratio (got "
        .. tostring(dd._obTierBadge._txt:GetText()) .. ")")

    --   4) MSLV (all below-7D tiers in 5% AH fee dead-zone -> amber '5% FEE ZONE' bar + 'TOP 6 TIERS (290 / 480)')
    dd:SetData("MSLV", "1H")
    check(dd._obTierBadge._txt:GetText() == "TOP 6 TIERS (290 / 480)",
        "Deep Dive MSLV Card 3 badge shows 'TOP 6 TIERS (290 / 480)'")
    check(dd._obBidLbl:GetText():find("5% FEE ZONE", 1, true) ~= nil,
        "Deep Dive MSLV Card 3 switches supply bar to amber '5% FEE ZONE' when belowNetProfitQty == 0 (got "
        .. tostring(dd._obBidLbl:GetText()) .. ")")

    gfView:BackFromDeepDive()
end

---------------------------------------------------------------------------------------------------
-- 11. View 1 <-> View 2 Persistence, Deep Dive Return Flow, Quick Chips & Search Autocomplete
---------------------------------------------------------------------------------------------------
do
    gfView:SetView("view1")
    local st = gfView:GetState()
    check(st.mode == "main" and st.activeView == "view1", "Default view is view1 in main mode")
    check(_G.MerchantMasterDB.goblinFinanceView == "view1", "MerchantMasterDB.goblinFinanceView persists 'view1'")
    check(gfView._backBtn and not gfView._backBtn:IsShown(), "Back button hidden in main view")
    check(gfView._deepPill == nil, "Redundant Deep Dive header pill removed (_deepPill == nil)")

    gfView._segBtns.view2:Click("LeftButton")
    st = gfView:GetState()
    check(st.mode == "main" and st.activeView == "view2", "Clicking View 2 switches to view2")
    check(_G.MerchantMasterDB.goblinFinanceView == "view2", "MerchantMasterDB.goblinFinanceView persists 'view2'")
    check(gfView._views.view2:IsShown() and not gfView._views.view1:IsShown(), "View 2 shown and View 1 hidden")

    local testHost = CreateFrame("Frame", nil, _G.UIParent)
    testHost:SetSize(1280, 760)
    local restored = Shell.Create(testHost, {})
    check(restored:GetState().activeView == "view2", "New shell restores persisted goblinFinanceView='view2'")
    restored:Hide()
    Shell._primary = gfView

    gfView._segBtns.view1:Click("LeftButton")
    check(gfView:GetState().activeView == "view1" and _G.MerchantMasterDB.goblinFinanceView == "view1",
        "Clicking View 1 switches back and persists 'view1'")

    gfView:OpenDeepDive("LOTUS", "view1")
    st = gfView:GetState()
    check(st.mode == "deepdive" and st.deepReturnView == "view1", "OpenDeepDive from view1 tracks return view1")
    check(gfView._backBtn:IsShown() and gfView._backBtn._txt:GetText() == "<- View 1",
        "Header Back button shows compact '<- View 1'")
    check(gfView._deepPill == nil, "Header Deep Dive pill remains removed (_deepPill == nil)")
    gfView._backBtn:Click("LeftButton")
    st = gfView:GetState()
    check(st.mode == "main" and st.activeView == "view1" and gfView._views.view1:IsShown(),
        "Clicking Back restores View 1 cleanly")

    gfView:SetView("view2")
    local rorbChip = gfView._chips[5]
    check(rorbChip and rorbChip._sym == "RORB", "5th quick ticker chip is RORB")
    rorbChip:Click("LeftButton")
    st = gfView:GetState()
    check(st.mode == "deepdive" and st.deepReturnView == "view2" and st.deepTarget == "RORB",
        "Clicking quick ticker chip from View 2 opens Deep Dive on RORB returning to View 2")
    check(gfView._backBtn._txt:GetText() == "<- View 2", "Header Back button shows compact '<- View 2'")
    gfView:BackFromDeepDive()
    check(gfView:GetState().activeView == "view2" and gfView._views.view2:IsShown(),
        "BackFromDeepDive restores View 2 cleanly")

    -- Search Autocomplete -> Deep Dive on arbitrary non-flagship catalog item (65-bar offline fallback = 15 active signals!)
    ns.ITEMS = ns.ITEMS or {}
    local arbID = 13445
    local prevRec = ns.ITEMS[arbID]
    ns.ITEMS[arbID] = { name = "Elixir of Superior Defense", sell = 2500 }
    Model.Invalidate()

    gfView:SetView("view1")
    local box = gfView._searchBox
    check(box ~= nil, "Shell exposes _searchBox EditBox")
    box:SetText("Superior Defense")
    local onTextChanged = box:GetScript("OnTextChanged")
    if onTextChanged then onTextChanged(box, true) end
    check(gfView._searchDD and gfView._searchDD:IsShown(), "Typing query opens autocomplete dropdown")

    local matchedRow = nil
    for i = 1, #gfView._searchRows do
        local r = gfView._searchRows[i]
        if r and r:IsShown() and r._item and r._item.itemID == arbID then
            matchedRow = r
            break
        end
    end
    check(matchedRow ~= nil, "Autocomplete finds arbitrary catalog item 'Elixir of Superior Defense' (13445)")
    if matchedRow then matchedRow:Click("LeftButton") end
    st = gfView:GetState()
    check(st.mode == "deepdive" and st.deepTarget == arbID, "Selecting autocomplete row opens Deep Dive on itemID 13445")
    check(not gfView._searchDD:IsShown(), "Selecting autocomplete row closes dropdown")
    local arbSnap = Model.BuildDeepDiveSnapshot(arbID, "4H")
    check(arbSnap and arbSnap.security and arbSnap.security.itemID == arbID and #arbSnap.bars == 65
        and arbSnap.technicalRating.totalSignals == 15
        and arbSnap.orderBook and arbSnap.orderBook.isAskOnly == true and #arbSnap.orderBook.bids == 0,
        "Deep Dive builds 65-bar / 15-signal fallback technical snapshot with ask-only orderBook for unseeded item 13445")

    gfView:BackFromDeepDive()
    gfView:ApplyExternalSearch("Black Lotus", true)
    st = gfView:GetState()
    check(st.mode == "deepdive" and st.deepTarget == LOTUS_ID, "ApplyExternalSearch('Black Lotus', true) opens Deep Dive on Black Lotus (13468)")
    gfView:BackFromDeepDive()

    ns.ITEMS[arbID] = prevRec
    Model.Invalidate()
end

---------------------------------------------------------------------------------------------------
-- 12. Zero Runtime Frame/Region Allocations, Zero OnUpdate & Stage 4 Regressions
---------------------------------------------------------------------------------------------------
do
    gfView:SetView("view1")
    gfView:Layout(1320, 812)
    gfView:Render(false)
    gfView:SetView("view2")
    gfView:Layout(1320, 812)
    gfView:Render(false)
    gfView:OpenDeepDive("TITAN", "view1")
    gfView:Layout(1320, 812)
    gfView:Render(false)
    gfView:BackFromDeepDive()

    local framesBefore = #createdFrames
    local regionsBefore = countAllRegions()

    local function exerciseHover(btn)
        if not btn then return end
        local ent = btn.GetScript and btn:GetScript("OnEnter")
        local lve = btn.GetScript and btn:GetScript("OnLeave")
        if ent then ent(btn) end
        if lve then lve(btn) end
    end

    for pass = 1, 3 do
        local w = (pass == 2) and 1100 or 1560
        local h = (pass == 2) and 620 or 860
        gfView:SetView("view1")
        gfView:Layout(w, h)
        gfView:Render(false)
        local v1h = gfView._views.view1
        exerciseHover(v1h._sectorCard._rows[1])
        exerciseHover(v1h._moversCard._rows[1])
        exerciseHover(v1h._calendarCard._rows[1])

        gfView:SetView("view2")
        gfView:Layout(w, h)
        gfView:Render(false)
        local v2h = gfView._views.view2
        exerciseHover(v2h.cards[1]._hit)
        exerciseHover(v2h.rrgSecRows[1])
        exerciseHover(v2h.rrgRegimeBox._hit)
        exerciseHover(v2h.scrRows[1])
        exerciseHover(v2h.corrPane._cells[2])

        gfView:OpenDeepDive("LOTUS", "view2")
        gfView:Layout(w, h)
        gfView:Render(false)
        local ddh = gfView._views.deepdive
        exerciseHover(ddh._gaugeWrap)
        exerciseHover(ddh._ctxCatPill)
        exerciseHover(ddh._ctxEconPill)
        exerciseHover(ddh._pivRows[3])
        exerciseHover(ddh._obAskRows[1])

        gfView:BackFromDeepDive()
        exerciseHover(gfView._chips[1])
        gfView:ApplyExternalSearch("Dreamfoil", false)
        gfView:CloseDropdown()
        gfView:Refresh(true)
    end

    local framesAfter = #createdFrames
    local regionsAfter = countAllRegions()
    check(framesAfter == framesBefore,
        string.format("Zero frame allocations on repeated redraws & hovers (before=%d, after=%d)", framesBefore, framesAfter))
    check(regionsAfter == regionsBefore,
        string.format("Zero region allocations on repeated redraws & hovers (before=%d, after=%d)", regionsBefore, regionsAfter))

    -- Wave 2: Shell Hide() clears any active GameTooltip cleanly
    gfView:SetView("view1")
    local calRow1 = gfView._views.view1._calendarCard._rows[1]
    calRow1:GetScript("OnEnter")(calRow1)
    check(_G.GameTooltip:IsShown(), "GameTooltip shown before Shell Hide()")
    gfView:Hide()
    check(not _G.GameTooltip:IsShown(), "Shell Hide() clears GameTooltip cleanly")
    gfView:Show()

    local onUpdateCount = 0
    for i = 1, #createdFrames do
        local f = createdFrames[i]
        if f and isDescendantOf(f, app.ui.goblinFinanceContainer) then
            if f.GetScript and f:GetScript("OnUpdate") ~= nil then
                onUpdateCount = onUpdateCount + 1
            end
        end
    end
    check(onUpdateCount == 0, "Zero runtime OnUpdate scripts across Goblin Finance subtree")

    -- Sparse leading-nil indicator parity & empty PivotSet guard
    local sparseCloses = {}
    for i = 1, 40 do sparseCloses[i] = 100 + i * 0.5 end
    local macdSp = Ind.MACD(sparseCloses, 12, 26, 9)
    check(type(macdSp) == "table" and macdSp.signal[34] ~= nil and macdSp.hist[40] ~= nil,
        "Indicators.MACD produces signal/hist values on len=40 without Lua #t truncation")
    local rsiSp = { [15] = 48, [16] = 52, [17] = 55, [18] = 60, [19] = 64 }
    local smaSp = Ind.SMA(rsiSp, 3)
    check(smaSp[17] ~= nil and smaSp[19] ~= nil, "Indicators.SMA handles leading-nil sparse series")
    local crs = Ind.FindMacdCrosses({ [10] = -0.2, [11] = -0.1, [12] = 0.25 }, { [10] = 0.0, [11] = 0.0, [12] = 0.05 })
    check(#crs == 1 and crs[1].idx == 12, "Indicators.FindMacdCrosses handles sparse arrays cleanly")
    check(Ind.PivotSet({}, 1, 1) == nil, "Indicators.PivotSet returns nil on empty bars without error")

    -- Preserve View 2 (corrWin="ALL", showTickers=true) & View 1 TF ("7D") across Back & Refresh
    gfView:SetView("view2")
    local v2 = gfView._views.view2
    v2:SetData("ALL", true)
    gfView:OpenDeepDive("TITAN", "view2")
    gfView:BackFromDeepDive()
    check(v2.corrWinKey == "ALL" and v2.showTickersInRRG == true,
        "BackFromDeepDive preserves View 2 corrWinKey=ALL and showTickersInRRG=true")
    gfView:Refresh(true)
    check(v2.corrWinKey == "ALL" and v2.showTickersInRRG == true,
        "Refresh preserves View 2 corrWinKey=ALL and showTickersInRRG=true")

    gfView:SetView("view1")
    local v1 = gfView._views.view1
    v1:SetData("LOTUS", "7D")
    gfView:Refresh(true)
    check(v1.tfKey == "7D", "Refresh preserves View 1 tfKey=7D")
    v1:SetData("LOTUS", "24H")
    v2:SetData("24H", false)

    -- Deep Dive onSelectTicker updates _deepTarget (with _deepPill removed) and survives Refresh(true)
    gfView:OpenDeepDive("TITAN", "view1", "1D")
    local dd = gfView._views.deepdive
    check(dd._tfKey == "1D", "3-arg OpenDeepDive forwards one-shot tfKey='1D' into Deep Dive")
    gfView._childOpts.onSelectTicker("LOTUS")
    check(gfView._deepTarget == "LOTUS" and gfView._deepPill == nil,
        "onSelectTicker in Deep Dive updates _deepTarget cleanly (_deepPill == nil)")
    gfView:Refresh(true)
    check(dd._ticker == "LOTUS" and dd._tfKey == "1D",
        "Deep Dive preserves switched ticker LOTUS and tfKey=1D across Refresh(true)")
    dd:SetData("TITAN", "1H")
    gfView:BackFromDeepDive()

    -- Hidden panel Invalidate performs 0 child renders; open single price Refresh performs 1 render
    local panel = ns.ui and ns.ui.panel
    if panel and panel.Hide then
        local origV1Render = v1.Render
        local v1RenderCalls = 0
        v1.Render = function(s, ...)
            v1RenderCalls = v1RenderCalls + 1
            return origV1Render(s, ...)
        end
        gfView:SetView("view1")
        v1RenderCalls = 0
        panel:Hide()
        gfView:Invalidate()
        if v1.Invalidate then v1:Invalidate() end
        check(v1RenderCalls == 0, "Hidden MerchantMaster panel triggers 0 Goblin Finance renders on Invalidate")
        panel:Show()
        app.setTab("goblin_finance")
        v1RenderCalls = 0
        gfView:Refresh(true)
        check(v1RenderCalls == 1, "Single price Refresh renders active Goblin Finance child exactly 1 time")
        v1.Render = origV1Render
    end

    -- Secret realm name guard in shell
    local prevGetRealm = _G.GetRealmName
    local prevIsSecret = _G.issecretvalue
    _G.issecretvalue = function(v) return v == "SECRET_REALM" end
    _G.GetRealmName = function() return "SECRET_REALM" end
    local okSec = pcall(function() gfView._statusPill:Hide(); gfView._statusPill:Show(); gfView:Refresh(false) end)
    check(okSec, "Goblin Finance shell safely ignores secret GetRealmName() values")
    _G.GetRealmName = prevGetRealm
    _G.issecretvalue = prevIsSecret
end

---------------------------------------------------------------------------------------------------
-- 13. Round 3 Regression Contracts (Model, Charts, Shell, View 1, View 2, Deep Dive)
---------------------------------------------------------------------------------------------------
do
    -- 13a. MACD <34b warmup & strict sign flip
    local noPhantom = Ind.FindMacdCrosses({ 2.0, 2.5, 2.2 }, { 2.0, 2.0, 2.0 })
    check(#noPhantom == 0, "R3-MACD: FindMacdCrosses suppresses phantom bar-2 cross when d0 == 0")
    local strictCrs, strictLast = Ind.FindMacdCrosses({ 2.0, 2.5, 2.5, 1.5 }, { 2.0, 2.0, 2.5, 2.0 })
    check(#strictCrs == 1 and strictLast and strictLast.idx == 4 and strictLast.isBull == false,
        "R3-MACD: FindMacdCrosses detects strict +1 -> 0 -> -1 sign flip cleanly")

    local dd24 = Model.BuildDeepDiveSnapshot("LOTUS", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    check(dd24.panes.macd.isWarmed == false and dd24.panes.macd.barsHave == 24 and dd24.panes.macd.barsNeed == 34
        and dd24.panes.macd.lastCross == nil and #(dd24.panes.macd.crosses or {}) == 0,
        "R3-MACD: Deep Dive 24h (<34b) exports isWarmed=false, barsHave=24, barsNeed=34, lastCross=nil, 0 crosses")
    local v1_24 = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = SEED_NOW })
    check(v1_24.chart.panes.macd.isWarmed == false and v1_24.chart.panes.macd.barsHave == 24
        and v1_24.chart.panes.macd.lastCross == nil,
        "R3-MACD: View 1 24h (<34b) exports panes.macd.isWarmed=false and lastCross=nil")
    local sawMacdAbstain, sawHistAbstain = false, false
    for _, det in ipairs(dd24.technicalRating.osc.details) do
        if det.name == "MACD" then
            sawMacdAbstain = (det.vote == nil and det.valStr == "N/A" and tostring(det.reason):find("34", 1, true) ~= nil)
        elseif det.name == "MACD Hist" then
            sawHistAbstain = (det.vote == nil and det.valStr == "N/A" and tostring(det.reason):find("34", 1, true) ~= nil)
        end
    end
    check(sawMacdAbstain and sawHistAbstain, "R3-MACD: MACD & MACD Hist abstain with N/A and 34-bar reason on 24b")

    local mCanvas = CreateFrame("Frame", nil, _G.UIParent)
    mCanvas:SetSize(360, 100)
    local mp = Charts.CreateMacdPane(mCanvas)
    mp:SetSize(340, 90)
    local mData = {
        macd = { -0.02, -0.01, 0.01, 0.02 },
        sig = { 0.0, 0.0, 0.0, 0.0 },
        hist = { -0.02, -0.01, 0.01, 0.02 },
        crosses = { { idx = 3, fracIdx = 2.5, value = 0.0, isBull = true, barsAgo = 1 } },
        lastCross = { idx = 3, fracIdx = 2.5, value = 0.0, isBull = true, barsAgo = 1 },
        isWarmed = false, barsHave = 24, barsNeed = 34,
    }
    mp:Render(mData, { isWarmed = false, barsHave = 24, barsNeed = 34 })
    local anyRingUnwarmed = false
    for i = 1, #mp._crossRings do if mp._crossRings[i]:IsShown() then anyRingUnwarmed = true end end
    check(not anyRingUnwarmed and mp._legend:GetText():find("Warmup 24/34b", 1, true) ~= nil,
        "R3-MACD: CreateMacdPane suppresses cross rings and shows Warmup 24/34b when isWarmed=false")
    mp:Render(mData, { isWarmed = true })
    check(mp._crossRings[1]:IsShown() and mp._legend:GetText():find("Bull Cross", 1, true) ~= nil,
        "R3-MACD: CreateMacdPane shows cross ring and Bull Cross banner when isWarmed=true")
    mCanvas:Hide()
end

do
    -- 13b. RSI/Stoch/CCI/Will%R price-turn confirmation, STOCH n<18, and <3-signal NO DATA gate
    local b17, b18 = {}, {}
    for i = 1, 18 do
        local bar = { open = 100 + i, high = 104 + i, low = 96 + i, close = 101 + i, volume = 50 + i }
        b18[i] = bar
        if i <= 17 then b17[i] = bar end
    end
    local st17 = Ind.Stochastic(b17, 14, 3, 3)
    local st18 = Ind.Stochastic(b18, 14, 3, 3)
    check(st17.d[17] == nil and st18.d[18] ~= nil, "R3-STOCH: calcStochastic requires n>=18 for %D (nil at 17, valid at 18)")

    local function findOscVote(rating, name)
        for _, d in ipairs(rating.osc.details) do
            if d.name == name then return d.vote, d.valStr, d.reason end
        end
        return nil, nil, nil
    end

    local ind17 = {
        ema9 = { [17] = 100 }, ema12 = { [17] = 100 }, sma10 = { [17] = 100 },
        rsi14 = { [16] = 50, [17] = 50 }, stochK = { [16] = 50, [17] = 50 }, stochD = { [16] = 50, [17] = 50 },
        willR = { [16] = -50, [17] = -50 },
    }
    local r17 = Ind.TechnicalRating(b17, ind17, 17)
    local vSt17, strSt17, rsnSt17 = findOscVote(r17, "Stoch %K")
    check(vSt17 == nil and strSt17 == "N/A" and tostring(rsnSt17):find("18", 1, true) ~= nil,
        "R3-STOCH: TechnicalRating abstains Stoch %K when n=17 < 18")

    -- <3 signals -> NO DATA (isWarmingUp == true)
    local b10 = {}
    for i = 1, 10 do b10[i] = { open = 100, high = 102, low = 98, close = 101, volume = 10 } end
    local r10 = Ind.TechnicalRating(b10, { ema9 = { [10] = 95 }, sma10 = { [10] = 95 } }, 10)
    check(r10.totalSignals == 2 and r10.isWarmingUp == true and r10.verdict.text == "NO DATA",
        "R3-NODATA: TechnicalRating returns NO DATA (isWarmingUp=true) when totalSignals=2 < 3")

    -- Price-turn confirmation on oversold & overbought extremes across RSI, Stoch, CCI, Will%R
    local function mkBars(prevClose, lastClose)
        local arr = {}
        for i = 1, 24 do arr[i] = { open = 100, high = 105, low = 95, close = 100, volume = 100 } end
        arr[23].close = prevClose
        arr[24].close = lastClose
        return arr
    end
    local rFallOS = Ind.TechnicalRating(mkBars(100, 96), {
        ema9 = { [24] = 100 }, ema12 = { [24] = 100 }, sma10 = { [24] = 100 },
        rsi14 = { [23] = 28, [24] = 22 },
        stochK = { [23] = 18, [24] = 12 }, stochD = { [23] = 20, [24] = 15 },
        cci20 = { [23] = -120, [24] = -140 },
        willR = { [23] = -86, [24] = -92 },
    }, 24)
    check(findOscVote(rFallOS, "RSI(14)") == 0 and findOscVote(rFallOS, "Stoch %K") == 0
        and findOscVote(rFallOS, "CCI(20)") == 0 and findOscVote(rFallOS, "Will %R") == 0,
        "R3-TURN: Falling oversold RSI/Stoch/CCI/Will%R all hold neutral (0) without price-turn confirmation")

    local rBounceOS = Ind.TechnicalRating(mkBars(96, 101), {
        ema9 = { [24] = 100 }, ema12 = { [24] = 100 }, sma10 = { [24] = 100 },
        rsi14 = { [23] = 21, [24] = 26 },
        stochK = { [23] = 11, [24] = 16 }, stochD = { [23] = 14, [24] = 15 },
        cci20 = { [23] = -145, [24] = -115 },
        willR = { [23] = -94, [24] = -82 },
    }, 24)
    check(findOscVote(rBounceOS, "RSI(14)") == 1 and findOscVote(rBounceOS, "Stoch %K") == 1
        and findOscVote(rBounceOS, "CCI(20)") == 1 and findOscVote(rBounceOS, "Will %R") == 1,
        "R3-TURN: Confirmed oversold bounce (lastC > prevC & osc rising) votes +1 across RSI/Stoch/CCI/Will%R")

    local rRiseOB = Ind.TechnicalRating(mkBars(100, 105), {
        ema9 = { [24] = 100 }, ema12 = { [24] = 100 }, sma10 = { [24] = 100 },
        rsi14 = { [23] = 72, [24] = 78 },
        stochK = { [23] = 82, [24] = 88 }, stochD = { [23] = 80, [24] = 85 },
        cci20 = { [23] = 120, [24] = 145 },
        willR = { [23] = -15, [24] = -8 },
    }, 24)
    check(findOscVote(rRiseOB, "RSI(14)") == 0 and findOscVote(rRiseOB, "Stoch %K") == 0
        and findOscVote(rRiseOB, "CCI(20)") == 0 and findOscVote(rRiseOB, "Will %R") == 0,
        "R3-TURN: Rising overbought RSI/Stoch/CCI/Will%R all hold neutral (0) without downward turn")

    local rRejectOB = Ind.TechnicalRating(mkBars(105, 100), {
        ema9 = { [24] = 100 }, ema12 = { [24] = 100 }, sma10 = { [24] = 100 },
        rsi14 = { [23] = 79, [24] = 73 },
        stochK = { [23] = 89, [24] = 83 }, stochD = { [23] = 86, [24] = 85 },
        cci20 = { [23] = 145, [24] = 115 },
        willR = { [23] = -8, [24] = -16 },
    }, 24)
    check(findOscVote(rRejectOB, "RSI(14)") == -1 and findOscVote(rRejectOB, "Stoch %K") == -1
        and findOscVote(rRejectOB, "CCI(20)") == -1 and findOscVote(rRejectOB, "Will %R") == -1,
        "R3-TURN: Confirmed overbought rejection (lastC < prevC & osc falling) votes -1 across RSI/Stoch/CCI/Will%R")
end

do
    -- 13c. spot_only zero-PRNG (live spot without 24H/7D history) + V1/DD spot banner render
    local spotID = 99101
    ns.ITEMS = ns.ITEMS or {}
    local prevItem = ns.ITEMS[spotID]
    ns.ITEMS[spotID] = { name = "Spot Only Essence", sell = 5000 }
    local spotEcon = "SpotOnly-Test"
    ns.IngestSnapshotData("META", spotEcon, string.format("return {v=1,updatedAt=%d,source='blizzard',itemCount=1}", SEED_NOW))
    ns.IngestSnapshotData("LATEST", spotEcon, string.format("%d:%s,%s,%s,%s,%s,%s",
        spotID, encodeBase32(85000), encodeBase32(90000), encodeBase32(0), encodeBase32(45), encodeBase32(4), encodeBase32(0)))
    ns.IngestSnapshotData("DEPTH", spotEcon, string.format("%d:%s,%s|%s,%s",
        spotID, encodeBase32(85000), encodeBase32(15), encodeBase32(92000), encodeBase32(30)))
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    Model.Invalidate()

    local ddSpot = Model.BuildDeepDiveSnapshot(spotID, "1H", { econKey = spotEcon, now = SEED_NOW })
    check(ddSpot.security.dataMode == "spot_only" and #ddSpot.bars == 1 and ddSpot.bars[1].isReal == true,
        "R3-SPOT: spot_only builds exactly 1 real spot bar with ZERO PRNG synthetic bars")
    check(ddSpot.technicalRating.totalSignals == 0 and ddSpot.technicalRating.isWarmingUp == true
        and ddSpot.technicalRating.verdict.text == "NO DATA",
        "R3-SPOT: spot_only reports 0/15 NO DATA (isWarmingUp=true)")
    check(ddSpot.orderBook and ddSpot.orderBook.isAskOnly == true and #ddSpot.orderBook.asks == 2
        and type(ddSpot.verdictCtx) == "table" and type(ddSpot.verdictCtx.economicGuard) == "table",
        "R3-SPOT: spot_only preserves live Ask Ladder and Economic Guard intact")
    check(ddSpot.orderBook.histAvg30d == nil, "R3-SPOT: missing 30D historical avg returns honest nil")

    local v1Spot = Model.BuildView1Snapshot(spotID, "24H", { econKey = spotEcon, now = SEED_NOW })
    check(v1Spot.security.dataMode == "spot_only" and #v1Spot.chart.bars == 1 and v1Spot.chart.bars[1].isReal == true,
        "R3-SPOT: View 1 spot_only builds 1 real bar with zero PRNG")

    local v1 = gfView._views.view1
    gfView:SetView("view1")
    v1:SetData(spotID, "24H", { econKey = spotEcon, now = SEED_NOW })
    check(v1._chartCard._spotBannerFs and v1._chartCard._spotBannerFs:IsShown(),
        "R3-SPOT: View 1 displays _spotBannerFs for spot_only item")
    gfView:OpenDeepDive(spotID, "view1", "1H")
    local dd = gfView._views.deepdive
    dd:SetData(spotID, "1H", nil, { econKey = spotEcon, now = SEED_NOW })
    check(dd._spotBanner and dd._spotBanner:IsShown(), "R3-SPOT: Deep Dive displays _spotBanner for spot_only item")
    gfView:BackFromDeepDive()

    -- Restore seeded snapshot & item table
    ns.ITEMS[spotID] = prevItem
    seedRealSnapshot(SEED_ECON, SEED_NOW)
    v1:SetData("LOTUS", nil, { econKey = SEED_ECON, now = SEED_NOW })
end

do
    -- 13d. gauge_tech_dial piecewise calibration & gauge_fear_greed 180 deg sweep
    local dialPts = {
        { -1.00,  90.0 },
        { -0.60,  61.2 },
        { -0.50,  54.0 },
        { -0.15,  18.0 },
        {  0.00,   0.0 },
        {  0.15, -18.0 },
        {  0.50, -54.0 },
        {  0.70, -68.4 },
        {  1.00, -90.0 },
    }
    for _, pt in ipairs(dialPts) do
        local got = Charts.TechDialAngleDeg(pt[1])
        check(approxEq(got, pt[2], 1e-4),
            string.format("R3-GAUGE: TechDialAngleDeg(%.2f) == %.2f deg (got %.4f)", pt[1], pt[2], tostring(got)))
    end

    local gHost = CreateFrame("Frame", nil, _G.UIParent)
    gHost:SetSize(200, 120)
    local td = Charts.CreateGauge(gHost, "tech_dial")
    td:SetSize(180, 100)
    check(td._hub == nil, "R3-GAUGE: tech_dial removes redundant _hub texture")
    local tdRot = nil
    td._needle.SetRotation = function(_, r) tdRot = r end
    td:Render(-0.60, { label = "STRONG SELL" })
    check(approxEq(tdRot, 61.2 * math.pi / 180.0, 1e-4), "R3-GAUGE: tech_dial needle rotates to +61.2 deg at -0.60")
    td:Render(0.70, { label = "STRONG BUY" })
    check(approxEq(tdRot, -68.4 * math.pi / 180.0, 1e-4), "R3-GAUGE: tech_dial needle rotates to -68.4 deg at +0.70")

    local fg = Charts.CreateGauge(gHost, "fear_greed")
    fg:SetSize(180, 100)
    check(fg._hub == nil, "R3-GAUGE: fear_greed removes redundant _hub texture")
    local fgRot = nil
    fg._needle.SetRotation = function(_, r) fgRot = r end
    fg:Render(0, { label = "EXTREME FEAR" })
    check(approxEq(fgRot, math.pi * 0.5, 1e-4), "R3-GAUGE: fear_greed score=0 sweeps to +90 deg (+pi/2)")
    fg:Render(50, { label = "NEUTRAL" })
    check(approxEq(fgRot, 0.0, 1e-4), "R3-GAUGE: fear_greed score=50 centers at 0 deg")
    fg:Render(100, { label = "EXTREME GREED" })
    check(approxEq(fgRot, -math.pi * 0.5, 1e-4), "R3-GAUGE: fear_greed score=100 sweeps to -90 deg (-pi/2, full 180 deg)")
    gHost:Hide()
end

do
    -- 13e. Zero-alloc curve pooling & OOB clamps (GoblinFinanceCharts + Analytics/Chart + RRG)
    local function verifyClampedY(pts, minY, maxY, label)
        check(type(pts) == "table" and #pts >= 1, label .. " returns points")
        for i = 1, #pts do
            check(pts[i].y >= minY - 1e-6 and pts[i].y <= maxY + 1e-6,
                string.format("%s pt[%d].y=%.4f clamped in [%.1f, %.1f]", label, i, pts[i].y, minY, maxY))
        end
    end

    local twoPts = { { x = 0, y = -20 }, { x = 10, y = 200 } }
    local dupXPts = { { x = 5, y = -15 }, { x = 5, y = 120 }, { x = 15, y = 30 }, { x = 25, y = 180 } }
    verifyClampedY(Charts.SmoothCurvePoints(twoPts, 3, 10, 50), 10, 50, "R3-CLAMP: SmoothCurvePoints n<=2")
    verifyClampedY(Charts.SmoothCurvePoints(dupXPts, 3, 10, 50), 10, 50, "R3-CLAMP: SmoothCurvePoints out[1] & dx<=1e-6")

    if ns.Analytics and ns.Analytics.Chart and ns.Analytics.Chart.SubdivideMonotoneCubic then
        local subFn = ns.Analytics.Chart.SubdivideMonotoneCubic
        verifyClampedY(subFn(twoPts, 3, 10, 50), 10, 50, "R3-CLAMP: Analytics/Chart SubdivideMonotoneCubic n<=2")
        verifyClampedY(subFn(dupXPts, 3, 10, 50), 10, 50, "R3-CLAMP: Analytics/Chart SubdivideMonotoneCubic out[1] & dx<=1e-6")
    end

    -- Zero-alloc curve pooling check (200x 65-pt calls)
    local curve65 = {}
    for i = 1, 65 do curve65[i] = { x = i * 4.0, y = 30 + 25 * math.sin(i * 0.25) } end
    local bufRef1 = Charts.SmoothCurvePoints(curve65, 2, 10, 50)
    local bufRef2 = Charts.SmoothCurvePoints(curve65, 2, 10, 50)
    check(bufRef1 == bufRef2, "R3-POOL: Charts.SmoothCurvePoints reuses pooled output buffer across calls")
    collectgarbage("collect")
    local memBefore = collectgarbage("count")
    for _ = 1, 200 do
        Charts.SmoothCurvePoints(curve65, 2, 10, 50)
    end
    local memDelta = collectgarbage("count") - memBefore
    check(memDelta < 2.0, string.format("R3-POOL: 200x 65-pt SmoothCurvePoints stays zero-alloc (delta=%.3f KB)", memDelta))

    -- RRG OOB coordinate clamping
    local rrgHost = CreateFrame("Frame", nil, _G.UIParent)
    rrgHost:SetSize(320, 220)
    local rp = Charts.CreateRRGPane(rrgHost)
    rp:SetSize(300, 200)
    rp:Render({
        minX = 95, maxX = 105, minY = 95, maxY = 105,
        entities = {
            {
                label = "OOB", short = "OOB", color = { 0.2, 0.8, 0.6, 1 },
                rsRatio = 250, rsMom = -80,
                pts = { { x = 40, y = 200 }, { x = 100, y = 100 }, { x = 250, y = -80 } },
            },
        },
    })
    local slot1 = rp._entities and rp._entities[1]
    local dot = slot1 and slot1.dots and slot1.dots[1]
    local head = slot1 and slot1.head
    check(dot ~= nil and dot:IsShown() and head ~= nil and head:IsShown(), "R3-CLAMP: RRG pane renders OOB entity without error")
    local _, _, _, dx, dy = dot:GetPoint(1)
    local _, _, _, hx, hy = head:GetPoint(1)
    check(dx ~= nil and dy ~= nil and dx >= 0 and dx <= 300 and dy >= 0 and dy <= 200
        and hx ~= nil and hy ~= nil and hx >= 0 and hx <= 300 and hy >= 0 and hy <= 200,
        string.format("R3-CLAMP: RRG OOB dots/head clamped inside plot bounds (dot=%.1f,%.1f head=%.1f,%.1f)",
            dx or -1, dy or -1, hx or -1, hy or -1))
    rrgHost:Hide()
end

do
    -- 13f. DST EU/US/Oceanic weekly reset & primeWday
    local function findCal(cal, id)
        for i = 1, #(cal or {}) do if cal[i] and cal[i].id == id then return cal[i] end end
        return nil
    end
    local prevPortal = _G.GetCVar("Portal")
    local prevRegionFn = _G.GetCurrentRegion
    local prevCalApi = _G.C_DateAndTime

    -- Winter vs Summer DST for EU (CET +1 -> WED 05:00 vs CEST +2 -> WED 06:00)
    _G.GetCurrentRegion = function() return 3 end -- EU
    _G.SetCVar("Portal", "EU")
    _G.C_DateAndTime = nil
    Model.Invalidate()
    local calEuWin = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1796904000 }) -- 2026-12-10 12:00 UTC
    local calEuSum = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1784116800 }) -- 2026-07-15 12:00 UTC
    local rEuW = findCal(calEuWin.calendar, "weekly_reset")
    local pEuW = findCal(calEuWin.calendar, "prime_raid_night")
    check(rEuW and rEuW.day == "WED 05:00" and pEuW and pEuW.day == "WED 19:30",
        "R3-DST: EU winter reset is WED 05:00 and primeWday is WED 19:30 (got " .. tostring(rEuW and rEuW.day) .. ")")
    -- Note: Jul 15 2026 is pre-Dec-10 launch; test EU Summer 2027 (2027-07-15 12:00 UTC = 1815652800) post-launch!
    local calEuSum27 = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1815652800 })
    local rEuS = findCal(calEuSum27.calendar, "weekly_reset")
    check(rEuS and rEuS.day == "WED 06:00",
        "R3-DST: EU summer (CEST UTC+2) shifts fixed 04:00 UTC reset to WED 06:00 (got " .. tostring(rEuS and rEuS.day) .. ")")

    -- Winter vs Summer DST for US (PST -8 -> TUE 07:00 vs PDT -7 -> TUE 08:00)
    _G.GetCurrentRegion = function() return 1 end -- US
    _G.SetCVar("Portal", "US")
    Model.Invalidate()
    local calUsWin = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1796904000 })
    local calUsSum27 = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = 1815652800 })
    local rUsW = findCal(calUsWin.calendar, "weekly_reset")
    local pUsW = findCal(calUsWin.calendar, "prime_raid_night")
    local rUsS = findCal(calUsSum27.calendar, "weekly_reset")
    check(rUsW and rUsW.day == "TUE 07:00" and pUsW and pUsW.day == "TUE 19:30",
        "R3-DST: US winter (PST) reset is TUE 07:00 and primeWday is TUE 19:30 (got " .. tostring(rUsW and rUsW.day) .. ")")
    check(rUsS and rUsS.day == "TUE 08:00",
        "R3-DST: US summer (PDT UTC-7) shifts fixed 15:00 UTC reset to TUE 08:00 (got " .. tostring(rUsS and rUsS.day) .. ")")

    -- Oceanic (US region=1 with live AEST UTC+10 calendar clock): TUE 15:00 UTC -> WED 01:00 AEST, primeWday = WED!
    local oceNow = 1796904000 -- 2026-12-10 12:00 UTC => 2026-12-10 22:00 AEST (UTC+10)
    hostEnv.setFixtureNow(oceNow)
    _G.C_DateAndTime = {
        GetCurrentCalendarTime = function()
            return { year = 2026, month = 12, monthDay = 10, hour = 22, minute = 0 }
        end,
    }
    Model.Invalidate()
    local calOce = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = oceNow })
    local rOce = findCal(calOce.calendar, "weekly_reset")
    local pOce = findCal(calOce.calendar, "prime_raid_night")
    check(rOce and rOce.day == "WED 01:00" and pOce and pOce.day == "WED 19:30",
        "R3-OCEANIC: US-region AEST (UTC+10) derives WED 01:00 reset and WED 19:30 primeWday (got reset="
        .. tostring(rOce and rOce.day) .. ", prime=" .. tostring(pOce and pOce.day) .. ")")

    _G.C_DateAndTime = prevCalApi
    _G.GetCurrentRegion = prevRegionFn
    _G.SetCVar("Portal", prevPortal ~= "" and prevPortal or "EU")
    hostEnv.setFixtureNow(SEED_NOW)
    Model.Invalidate()
end

do
    -- 13g. matchCalendarCatalyst severity priority, alsoActive, darkmoon_faire non-raid mats, verdictCtx cooldown gate & caveat
    -- Dec 13 2026 12:00 UTC (EU): Mulgore DMF LIVE (Tier 2), EU weekly_reset <=72h (Tier 3), Winter Veil <=5d (Tier 1)
    local dec13 = 1797163200
    local snapDec13Lotus = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = dec13 })
    local dmfEv = nil
    for _, ev in ipairs(snapDec13Lotus.calendar) do
        if ev.id == "darkmoon_faire" then dmfEv = ev end
    end
    check(dmfEv ~= nil and dmfEv.isLive == true, "R3-DMF: Mulgore DMF is LIVE on Dec 13 2026")
    local dmfTkrJoined = table.concat(dmfEv.tickers or {}, ",")
    local dmfSecJoined = table.concat(dmfEv.sectorList or {}, ",")
    check(dmfTkrJoined == "RUGL,THOR,RUNE,MBAG" and dmfSecJoined == "Skins,Ores,Cloth"
        and not dmfTkrJoined:find("LOTUS", 1, true) and not dmfTkrJoined:find("TITAN", 1, true)
        and dmfEv.newsBrief.whyItMoves:find("disabled in raids", 1, true) ~= nil,
        "R3-DMF: darkmoon_faire targets non-raid turn-in mats (RUGL/THOR/RUNE/MBAG; Skins/Ores/Cloth; no raid Sayge buffs)")

    -- Severity priority & alsoActive: RUNE (Cloth) matches LIVE DMF (Tier 2) + upcoming Winter Veil (Tier 1)
    local snapDec13Rune = Model.BuildView1Snapshot("RUNE", "24H", { econKey = SEED_ECON, now = dec13 })
    check(snapDec13Rune.verdictCtx.eventId == "darkmoon_faire"
        and type(snapDec13Rune.verdictCtx.alsoActive) == "string"
        and snapDec13Rune.verdictCtx.alsoActive:find("Winter Veil", 1, true) ~= nil,
        "R3-CATALYST: Tier 2 LIVE DMF beats Tier 1 upcoming Winter Veil on RUNE and surfaces alsoActive ("
        .. tostring(snapDec13Rune.verdictCtx.alsoActive) .. ")")

    -- Tier 3 (HIGH imminent weekly_reset) on LOTUS beats Tier 2/1; pre-launch Dec 6 LOTUS surfaces tier1_launch + alsoActive
    check(snapDec13Lotus.verdictCtx.eventId == "weekly_reset" and snapDec13Lotus.verdictCtx.catalystBias == "RAID_DEMAND",
        "R3-CATALYST: Tier 3 imminent weekly_reset takes priority on LOTUS (got " .. tostring(snapDec13Lotus.verdictCtx.eventId) .. ")")

    -- verdictCtx cooldown gate & non-empty caveat across all 35 flagships
    local flags35 = Model.GetFlagships({ econKey = SEED_ECON, now = SEED_NOW })
    local bySym35 = {}
    for _, s in ipairs(flags35) do
        bySym35[s.sym] = s
        local cav = s.verdictCtx and s.verdictCtx.caveat
        check(cav == nil or (type(cav) == "string" and #cav > 0),
            "R3-VCTX: " .. s.sym .. " caveat is nil or non-empty (never '')")
    end
    for _, cdSym in ipairs({ "SALT", "MOON", "ARCN", "EWAT", "LIVE" }) do
        local sCd = bySym35[cdSym]
        local ts = tostring(sCd.verdictCtx.tooltipSummary or "")
        check(not ts:find("Live craft floor:", 1, true),
            "R3-VCTX: Cooldown item " .. cdSym .. " gates out 'Live craft floor' (" .. ts .. ")")
        if (sCd.craftNetProfitG or 0) > 0 then
            check(ts:find("not a price floor", 1, true) ~= nil,
                "R3-VCTX: Profitable CD item " .. cdSym .. " labels 'not a price floor' (" .. ts .. ")")
        end
    end
    check((bySym35.SALT.craftNetProfitG or 0) > 0 and (bySym35.MOON.craftNetProfitG or 0) > 0 and (bySym35.ARCN.craftNetProfitG or 0) > 0,
        "R3-VCTX: SALT, MOON, and ARCN are profitable cooldown items exercising the CD tooltip branch")
    check(tostring(bySym35.MONG.verdictCtx.tooltipSummary or ""):find("Live craft floor:", 1, true) ~= nil,
        "R3-VCTX: Repeatable recipe MONG preserves 'Live craft floor' in tooltipSummary")
end

do
    -- 13h. isResetTruncated & 5% FEE TRAP on RORB/PLAG + SECTORS ALL zero-padding elimination & PSD check
    local trapEcon = "TrapTrunc-Test"
    local endH = math.floor(SEED_NOW / 3600)
    local startH = endH - 23
    local endD = math.floor(SEED_NOW / 86400)
    local startD = endD - 7
    local function mkFlatSeries(startKey, count, val)
        local p = { encodeBase32(startKey) }
        for _ = 1, count do p[#p + 1] = encodeBase32(val) end
        return table.concat(p, ",")
    end
    -- RORB (#12811): spot 97500c (9.75g), 7D avg 100000c (10.00g) -> -2.5% (strictly in (-5%, -0.5%)),
    -- depth tiers 97500x10 + 99000x15 = 25 units < 90 listed, ALL <= 10.00g and > 9.50g (belowNetProfitQty=0, aboveMktQty=0 -> isResetTruncated=true!)
    -- PLAG (#13466): spot 9700c (0.97g), 7D avg 10000c (1.00g) -> -3.0%, depth tiers 9700x20 + 9900x30 = 50 < 200 listed -> isResetTruncated=true!
    ns.IngestSnapshotData("META", trapEcon, string.format("return {v=1,updatedAt=%d,source='blizzard',itemCount=2}", SEED_NOW))
    ns.IngestSnapshotData("LATEST", trapEcon, table.concat({
        string.format("12811:%s,%s,%s,%s,%s,%s", encodeBase32(97500), encodeBase32(100000), encodeBase32(102000), encodeBase32(90), encodeBase32(5), encodeBase32(0)),
        string.format("13466:%s,%s,%s,%s,%s,%s", encodeBase32(9700),  encodeBase32(10000),  encodeBase32(10200),  encodeBase32(200), encodeBase32(8), encodeBase32(0)),
    }, ";"))
    ns.IngestSnapshotData("HIST24", trapEcon, table.concat({
        "12811:" .. mkFlatSeries(startH, 24, 97500),
        "13466:" .. mkFlatSeries(startH, 24, 9700),
    }, ";"))
    ns.IngestSnapshotData("HIST7D", trapEcon, table.concat({
        "12811:" .. mkFlatSeries(startD, 8, 100000),
        "13466:" .. mkFlatSeries(startD, 8, 10000),
    }, ";"))
    ns.IngestSnapshotData("DEPTH", trapEcon, table.concat({
        string.format("12811:%s,%s|%s,%s", encodeBase32(97500), encodeBase32(10), encodeBase32(99000), encodeBase32(15)),
        string.format("13466:%s,%s|%s,%s", encodeBase32(9700),  encodeBase32(20), encodeBase32(9900),  encodeBase32(30)),
    }, ";"))
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    Model.Invalidate()

    for _, sym in ipairs({ "RORB", "PLAG" }) do
        local ddT = Model.BuildDeepDiveSnapshot(sym, "1H", { econKey = trapEcon, now = SEED_NOW })
        check(ddT.orderBook.isResetTruncated == true and ddT.orderBook.belowNetProfitQty == 0 and ddT.orderBook.aboveMktQty == 0,
            "R3-TRUNC: " .. sym .. " flags isResetTruncated=true when top tiers stop below 7D Avg")
        check(ddT.verdictCtx.economicGuard.primary == "5% FEE TRAP",
            "R3-FEETRAP: " .. sym .. " triggers unified '5% FEE TRAP' when vsMkt in (-5%, -0.5%) & belowNetProfitQty==0 (got "
            .. tostring(ddT.verdictCtx.economicGuard.primary) .. ")")
    end

    -- Restore seeded snapshot & verify SECTORS ALL / ITEMS ALL exact PSD & zero-padding elimination
    seedRealSnapshot(SEED_ECON, SEED_NOW)
    for _, cmode in ipairs({ "sectors", "items" }) do
        local snAll = Model.BuildView2Snapshot("ALL", false, { econKey = SEED_ECON, now = SEED_NOW, corrMode = cmode })
        local corr = snAll.correlation
        check(corr.allDupOf7d == true and corr.sampleReturns == 7,
            "R3-CORR: " .. cmode .. " ALL eliminates zero-padding on 8D flagship grid (allDupOf7d=true, sampleReturns=7)")
        for i = 1, #corr.eigenvalues do
            check(corr.eigenvalues[i] >= -1e-6,
                string.format("R3-CORR: %s ALL eigenvalue[%d]=%.6f >= 0 (exact PSD)", cmode, i, corr.eigenvalues[i]))
        end
    end
end

do
    -- 13i. dailySwingPct, flipBreakevenG, PRIOR 24H pivots, MED 1D, DEM/SUP, Shell freshness & hidden DD chips
    local snap1 = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = SEED_ECON, now = SEED_NOW })
    local sec = snap1.security
    check(isFinite(sec.dailySwingPct) and sec.dailySwingPct >= 0,
        "R3-V1: security exposes finite dailySwingPct (" .. tostring(sec.dailySwingPct) .. ")")
    check(approxEq(sec.flipBreakevenG, math.floor(((sec.rawMinAskPx / 0.95) * 100) + 0.5) / 100, 0.02),
        "R3-V1: security exposes flipBreakevenG == rawMinAskPx/0.95 (" .. tostring(sec.flipBreakevenG) .. ")")

    local dd1H = Model.BuildDeepDiveSnapshot("LOTUS", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    local dd4H = Model.BuildDeepDiveSnapshot("LOTUS", "4H", { econKey = SEED_ECON, now = SEED_NOW })
    local dd1D = Model.BuildDeepDiveSnapshot("LOTUS", "1D", { econKey = SEED_ECON, now = SEED_NOW })
    check(dd1H.meta.refLbl == "PRIOR 24H H/L/C" and dd4H.meta.refLbl == "PRIOR 24H H/L/C" and dd1D.meta.refLbl == "PRIOR 7D H/L/C",
        "R3-PIVOT: 1H/4H use PRIOR 24H H/L/C and 1D uses PRIOR 7D H/L/C")
    for _, pr in ipairs(dd1H.pivotTable.rows) do
        check(isFinite(pr.netFlipPct), "R3-PIVOT: pivot row " .. tostring(pr.key) .. " exports finite netFlipPct")
    end

    -- View 2 Screener DEM/SUP header and MED 1D footer
    gfView:SetView("view2")
    local v2 = gfView._views.view2
    local foundDemSup = false
    for i = 1, #v2.scrColBtns do
        if stripWoWColors(v2.scrColBtns[i]._txt:GetText()):find("DEM/SUP", 1, true) then
            foundDemSup = true
            break
        end
    end
    check(foundDemSup, "R3-V2: Screener renders 'DEM/SUP' header in live turnover/stock mode")
    local ftTxt = stripWoWColors(v2.scrFtLeft:GetText())
    check(ftTxt:find("MED 1D:", 1, true) ~= nil and ftTxt:find("RSI:", 1, true) ~= nil and ftTxt:find("MED ROI:", 1, true) ~= nil,
        "R3-V2: Screener footer renders 'MED 1D | RSI | MED ROI' (got '" .. ftTxt .. "')")

    -- Shell hides all quick chips in Deep Dive & lightweight GetSnapshotFreshnessMeta works
    local fm = Model.GetSnapshotFreshnessMeta({ econKey = SEED_ECON, now = SEED_NOW })
    check(type(fm) == "table" and fm.dataMode == "live" and fm.ageSec == 0 and fm.econKey == SEED_ECON,
        "R3-SHELL: Model.GetSnapshotFreshnessMeta returns lightweight live metadata")
    gfView:OpenDeepDive("LOTUS", "view2")
    for i = 1, #gfView._chips do
        check(not gfView._chips[i]:IsShown(), "R3-SHELL: Quick chip #" .. i .. " hidden while in Deep Dive")
    end
    gfView:BackFromDeepDive()
end

---------------------------------------------------------------------------------------------------
-- 14. Round 3 Phase C Regression Contracts (#1877-#1884)
---------------------------------------------------------------------------------------------------
do
    -- 14a. View 2 Screener ascending (sortDir=1) & descending sort across ALL columns, corr.isHourly=false on 24H, |n RRG cue, opaque riskBg
    gfView:SetView("view2")
    local v2 = gfView._views.view2
    for i = 1, #v2.scrColBtns do
        local btn = v2.scrColBtns[i]
        local colKey = btn._colDef and btn._colDef.key or ("col" .. i)
        for clickPass = 1, 3 do
            local okSort, errSort = pcall(btn:GetScript("OnClick"), btn)
            check(okSort, string.format("R3-PhC-V2: Screener sort %s pass %d (dir=%s) succeeds without Lua error: %s",
                tostring(colKey), clickPass, tostring(v2.sortDir), tostring(errSort)))
        end
    end
    -- Restore default chg1d descending sort
    v2.sortCol = "chg1d"; v2.sortDir = -1
    v2:Render()

    local cueTxt = tostring(v2.rrgSumCue and v2.rrgSumCue:GetText() or "")
    check(cueTxt:find("|n", 1, true) ~= nil and not cueTxt:find("\n", 1, true),
        "R3-PhC-V2: RRG ROTATION SUMMARY cue uses WoW '|n' line break (never raw '\\n')")
    local riskCol = v2.corrRiskBox and v2.corrRiskBox._bg and v2.corrRiskBox._bg._colorTexture
    check(type(riskCol) == "table" and approxEq(riskCol[4], 1.0, 1e-4),
        "R3-PhC-V2: Gold Split box uses opaque riskBg (alpha=1.0, got " .. tostring(riskCol and riskCol[4]) .. ")")

    -- Explicit corr.isHourly == false on 24H offline MUST render '24H Daily' (not overridden to Hourly)
    v2:SetData("24H", false, { econKey = "Offline-Anch-Test", now = SEED_NOW })
    check(v2._snap and v2._snap.correlation and v2._snap.correlation.windowKey == "24H"
        and v2._snap.correlation.isHourly == false,
        "R3-PhC-V2: Offline 24H correlation snapshot sets corr.isHourly == false")
    local subCorrTxt = stripWoWColors(v2.corrPanel._subFs:GetText())
    check(subCorrTxt:find("24H Daily", 1, true) ~= nil,
        "R3-PhC-V2: Explicit corr.isHourly=false on 24H renders '24H Daily' (got '" .. subCorrTxt .. "')")
    v2:SetData("24H", false, { econKey = SEED_ECON, now = SEED_NOW })
end

do
    -- 14b. View 1 + Deep Dive explicit false overrides & zero '|cff...||r' double-pipe escapes
    for _, fname in ipairs(GF_FILES) do
        local fh = io.open(addonDir .. fname, "rb")
        local src = fh and fh:read("*a") or ""
        if fh then fh:close() end
        check(not src:find("||r", 1, true) and not src:match("|cff%x%x%x%x%x%x||"),
            "R3-PhC-MARKUP: " .. fname .. " contains zero '|cff...||r' double-pipe escapes")
    end

    -- View 1 explicit ov.vwapIsReal=false & ov.ema50Warmed=false on a 65-bar variable-volume snapshot (unseeded 13445)
    local prevArb14 = ns.ITEMS and ns.ITEMS[13445]
    ns.ITEMS = ns.ITEMS or {}
    ns.ITEMS[13445] = { name = "Elixir of Superior Defense", sell = 2500 }
    Model.Invalidate()
    gfView:SetView("view1")
    local v1 = gfView._views.view1
    local snap65 = Model.BuildView1Snapshot(13445, "3M", { econKey = SEED_ECON, now = SEED_NOW })
    check(#snap65.chart.bars >= 50, "R3-PhC-V1: Anchored 3M snapshot has >=50 bars (got " .. tostring(#snap65.chart.bars) .. ")")
    snap65.chart.overlays.vwapIsReal = false
    snap65.chart.overlays.ema50Warmed = false
    local origBuildV1 = Model.BuildView1Snapshot
    Model.BuildView1Snapshot = function() return snap65 end
    v1:Render()
    Model.BuildView1Snapshot = origBuildV1
    local vwapChipTxt, ema50ChipTxt = nil, nil
    for i = 1, #v1._heroCard._indChips do
        local ch = v1._heroCard._indChips[i]
        local k = ch._spec and ch._spec.key
        local t = stripWoWColors(ch._txt:GetText())
        if k == "vwap" then
            vwapChipTxt = t
            local onE, onL = ch:GetScript("OnEnter"), ch:GetScript("OnLeave")
            if onE then onE(ch) end
            if onL then onL(ch) end
        elseif k == "ema50" then
            ema50ChipTxt = t
            local onE, onL = ch:GetScript("OnEnter"), ch:GetScript("OnLeave")
            if onE then onE(ch) end
            if onL then onL(ch) end
        end
    end
    check(vwapChipTxt ~= nil and vwapChipTxt:find("TYP AVG", 1, true) ~= nil,
        "R3-PhC-V1: Explicit ov.vwapIsReal=false renders 'TYP AVG' even on variable-vol bars (got '" .. tostring(vwapChipTxt) .. "')")
    check(ema50ChipTxt ~= nil and ema50ChipTxt:find("N/A", 1, true) ~= nil,
        "R3-PhC-V1: Explicit ov.ema50Warmed=false renders 'N/A' even on >=50 bars (got '" .. tostring(ema50ChipTxt) .. "')")
    local ohlcRTxt = tostring(v1._chartCard._ohlcRight:GetText() or "")
    local macdLegV1 = tostring(v1._chartCard._macdPane._legend:GetText() or "")
    check(not ohlcRTxt:find("||", 1, true) and not macdLegV1:find("||", 1, true),
        "R3-PhC-V1: Rendered OHLC right & MACD legend contain zero '||' double-pipe escapes")
    v1:SetData("LOTUS", nil, { econKey = SEED_ECON, now = SEED_NOW })

    -- Deep Dive explicit panes.{macd,rsi,stoch}.isWarmed=false + negative craftNetProfitG override in box3
    gfView:OpenDeepDive(13445, "view1", "1H")
    local dd = gfView._views.deepdive
    local dd65 = Model.BuildDeepDiveSnapshot(13445, "1H", { econKey = SEED_ECON, now = SEED_NOW })
    check(#dd65.bars >= 50, "R3-PhC-DD: Anchored 13445 snapshot has >=50 bars (got " .. tostring(#dd65.bars) .. ")")
    dd65.panes.rsi.isWarmed = false
    dd65.panes.stoch.isWarmed = false
    dd65.panes.stoch.barsHave = 12
    dd65.panes.macd.isWarmed = false
    dd65.orderBook.box3Mode = "CRAFT_COST"
    dd65.orderBook.box3Label = "CRAFT COST"
    dd65.orderBook.box3ValueG = 10.0
    dd65.orderBook.minAsk = 20.0
    dd65.security.craftNetProfitG = -2.50
    local prevStochVis = dd._vis.stoch
    dd._vis.stoch = true
    local origBuildDD = Model.BuildDeepDiveSnapshot
    Model.BuildDeepDiveSnapshot = function() return dd65 end
    dd:SetData("MONG", "1H")
    dd:Layout(1320, 812)
    dd:Render(false)
    Model.BuildDeepDiveSnapshot = origBuildDD
    local ddRsiLeg = stripWoWColors(dd._pRsi._legend:GetText())
    local ddStochLeg = stripWoWColors(dd._pStoch._legend:GetText())
    local ddMacdLeg = stripWoWColors(dd._pMacd._legend:GetText())
    local ddSubRaw = tostring(dd._qSubFs:GetText() or "")
    check(ddRsiLeg:find("Warmup", 1, true) ~= nil,
        "R3-PhC-DD: Explicit panes.rsi.isWarmed=false shows Warmup on >=50b (got '" .. ddRsiLeg .. "')")
    check(ddStochLeg:find("Warmup 12/18b", 1, true) ~= nil,
        "R3-PhC-DD: Explicit panes.stoch.isWarmed=false respects barsHave=12 (got '" .. ddStochLeg .. "')")
    check(ddMacdLeg:find("Warmup", 1, true) ~= nil,
        "R3-PhC-DD: Explicit panes.macd.isWarmed=false shows Warmup on >=50b (got '" .. ddMacdLeg .. "')")
    check(not ddSubRaw:find("||", 1, true),
        "R3-PhC-DD: Rendered _qSubFs contains zero '||' double-pipe escapes (got '" .. ddSubRaw .. "')")
    local b3Col = dd._obRefBoxes[3]._val._textColor
    check(type(b3Col) == "table" and b3Col[1] > 0.80,
        "R3-PhC-DD: Explicit negative craftNetProfitG (-2.50g) suppresses green bullPx even when craftCost < 0.95*minAsk")
    dd._vis.stoch = prevStochVis
    gfView:BackFromDeepDive()
    ns.ITEMS[13445] = prevArb14
    Model.Invalidate()
end

do
    -- 14c. Charts Treemap strict interior containment on tight 2-row sectors (ELEMENTALS)
    local snap2Tm = Model.BuildView2Snapshot("24H", false, { econKey = SEED_ECON, now = SEED_NOW })
    local tmHost = CreateFrame("Frame", nil, _G.UIParent)
    tmHost:SetSize(460, 220)
    local tm = Charts.CreateTreemapPane(tmHost)
    for _, dims in ipairs({ { 420, 200 }, { 560, 240 } }) do
        local twW, twH = dims[1], dims[2]
        tm:SetSize(twW, twH)
        tm:Render(snap2Tm.treemap)
        local secBounds = {}
        local tmSecs = snap2Tm.treemap.sectors or {}
        for si = 1, #tmSecs do
            local sb = tm._secBoxes[si]
            check(sb and sb.frame and sb.frame:IsShown(), "R3-PhC-TM: Sector box " .. tostring(tmSecs[si].name) .. " shown")
            local _, _, _, sx, syBot = sb.frame:GetPoint(1)
            local sw, sh = sb.frame:GetWidth(), sb.frame:GetHeight()
            local syTop = twH - (syBot + sh)
            secBounds[tmSecs[si].name] = { sx = sx, syTop = syTop, sw = sw, sh = sh }
        end
        local elemChecked = 0
        for ti = 1, #tm._tiles do
            local tb = tm._tiles[ti]
            if tb:IsShown() and tb._tileData then
                local bnd = secBounds[tb._tileData.sector]
                check(bnd ~= nil, "R3-PhC-TM: Tile " .. tostring(tb._tileData.sym) .. " maps to rendered sector box")
                local _, _, _, tx, tyBot = tb:GetPoint(1)
                local wT, hT = tb:GetWidth(), tb:GetHeight()
                local tyTop = twH - (tyBot + hT)
                check(tx >= bnd.sx + 2 - 1e-4 and (tx + wT) <= (bnd.sx + bnd.sw - 2 + 1e-4)
                    and tyTop >= bnd.syTop + 2 - 1e-4 and (tyTop + hT) <= (bnd.syTop + bnd.sh - 2 + 1e-4),
                    string.format("R3-PhC-TM (%dx%d): Tile %s (%s) strictly inside sector bounds (tx=%.1f..%.1f in %.1f..%.1f, ty=%.1f..%.1f in %.1f..%.1f)",
                        twW, twH, tostring(tb._tileData.sym), tostring(tb._tileData.sector),
                        tx, tx + wT, bnd.sx + 2, bnd.sx + bnd.sw - 2,
                        tyTop, tyTop + hT, bnd.syTop + 2, bnd.syTop + bnd.sh - 2))
                if tb._tileData.sector == "Elementals" then elemChecked = elemChecked + 1 end
            end
        end
        check(elemChecked == 4, string.format("R3-PhC-TM (%dx%d): Verified all 4 ELEMENTALS tiles inside sector box", twW, twH))
    end
    tmHost:Hide()
end

do
    -- 14d. Model Phase C fixes: Oceanic 4H/1H parity, h7d-only fallback, 40b MACD pre-seed alignment, negative 5% FEE TRAP on deep dips
    -- 1) Oceanic (region=1, AEST UTC+10) 4H vs 1H bar date parity (0h drift)
    local prevRegionFn = _G.GetCurrentRegion
    local prevPortal = _G.GetCVar("Portal")
    local prevCalApi = _G.C_DateAndTime
    _G.GetCurrentRegion = function() return 1 end
    _G.SetCVar("Portal", "US")
    hostEnv.setFixtureNow(SEED_NOW) -- 2026-12-06 16:30 UTC -> 2026-12-07 02:30 AEST (UTC+10)
    _G.C_DateAndTime = {
        GetCurrentCalendarTime = function()
            return { year = 2026, month = 12, monthDay = 7, hour = 2, minute = 30 }
        end,
    }
    Model.Invalidate()
    local ddOce1H = Model.BuildDeepDiveSnapshot("LOTUS", "1H", { econKey = SEED_ECON, now = SEED_NOW })
    local ddOce4H = Model.BuildDeepDiveSnapshot("LOTUS", "4H", { econKey = SEED_ECON, now = SEED_NOW })
    local last1HDate = ddOce1H.bars[#ddOce1H.bars].date
    local last4HDate = ddOce4H.bars[#ddOce4H.bars].date
    check(last1HDate == last4HDate and tostring(last4HDate):find("Dec 07 02h", 1, true) ~= nil,
        string.format("R3-PhC-OCE: Oceanic AEST 4H date (%s) matches 1H date (%s) with 0h drift",
            tostring(last4HDate), tostring(last1HDate)))
    _G.C_DateAndTime = prevCalApi
    _G.GetCurrentRegion = prevRegionFn
    _G.SetCVar("Portal", prevPortal ~= "" and prevPortal or "EU")
    Model.Invalidate()

    -- 2) h7d-only live item fallback (#282097: 5 daily points, 0 hourly points)
    local h7dID = 282097
    local prevH7dRec = ns.ITEMS and ns.ITEMS[h7dID]
    ns.ITEMS = ns.ITEMS or {}
    ns.ITEMS[h7dID] = { name = "PhaseC Daily Only Relic", sell = 2500 }
    local h7dEcon = "PhC-H7DOnly-Test"
    local endD = math.floor(SEED_NOW / 86400)
    local startD5 = endD - 4
    local dp5 = { encodeBase32(startD5), encodeBase32(41000), encodeBase32(42000), encodeBase32(43000), encodeBase32(44000), encodeBase32(45000) }
    ns.IngestSnapshotData("META", h7dEcon, string.format("return {v=1,updatedAt=%d,source='blizzard',itemCount=1}", SEED_NOW))
    ns.IngestSnapshotData("LATEST", h7dEcon, string.format("%d:%s,%s,%s,%s,%s,%s",
        h7dID, encodeBase32(45000), encodeBase32(43000), encodeBase32(42000), encodeBase32(25), encodeBase32(3), encodeBase32(0)))
    ns.IngestSnapshotData("HIST7D", h7dEcon, tostring(h7dID) .. ":" .. table.concat(dp5, ","))
    ns.IngestSnapshotData("DEPTH", h7dEcon, string.format("%d:%s,%s|%s,%s",
        h7dID, encodeBase32(45000), encodeBase32(10), encodeBase32(47000), encodeBase32(15)))
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    Model.Invalidate()
    local ddH7d = Model.BuildDeepDiveSnapshot(h7dID, "1H", { econKey = h7dEcon, now = SEED_NOW })
    check(ddH7d.meta.tfFallbackFrom == "1H" and ddH7d.meta.tfFallbackKey == "1D"
        and ddH7d.meta.refLbl == "PRIOR 7D H/L/C" and ddH7d.pivotTable.refLbl == "PRIOR 7D H/L/C"
        and ddH7d.technicalRating.tfKey == "1D" and #ddH7d.bars == 5,
        string.format("R3-PhC-H7D: h7d-only fallback sets tfFallbackFrom=%s, tfFallbackKey=%s, refLbl=%s, rating.tfKey=%s, bars=%d",
            tostring(ddH7d.meta.tfFallbackFrom), tostring(ddH7d.meta.tfFallbackKey),
            tostring(ddH7d.meta.refLbl), tostring(ddH7d.technicalRating.tfKey), #ddH7d.bars))
    ns.ITEMS[h7dID] = prevH7dRec

    -- 3) 40-bar MACD pre-seed zero alignment (hist == macd - signal across all 40 bars) & minIdx >= 35 no bar-33 sign leak
    local m40ID = 282098
    local prevM40Rec = ns.ITEMS[m40ID]
    ns.ITEMS[m40ID] = { name = "PhaseC 40Bar Herb", sell = 1000 }
    local m40Econ = "PhC-MACD40-Test"
    local map40, lastPx40 = {}, 50000
    for k = 1, 40 do
        local px = math.floor(50000 + 4000 * math.sin(k * 0.35) + k * 150 + 0.5)
        map40[endD - (40 - k)] = px
        lastPx40 = px
    end
    ns.IngestSnapshotData("META", m40Econ, string.format("return {v=1,updatedAt=%d,source='blizzard',itemCount=1}", SEED_NOW))
    ns.IngestSnapshotData("LATEST", m40Econ, string.format("%d:%s,%s,%s,%s,%s,%s",
        m40ID, encodeBase32(lastPx40), encodeBase32(52000), encodeBase32(51000), encodeBase32(40), encodeBase32(4), encodeBase32(0)))
    local origGetHist7d = ns.Pricing.GetItemSnapshotHist7d
    ns.Pricing.GetItemSnapshotHist7d = function(id, ek)
        if id == m40ID and ek == m40Econ then return { prices = map40 } end
        return origGetHist7d(id, ek)
    end
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    Model.Invalidate()
    local dd40 = Model.BuildDeepDiveSnapshot(m40ID, "1D", { econKey = m40Econ, now = SEED_NOW })
    ns.Pricing.GetItemSnapshotHist7d = origGetHist7d
    check(#dd40.bars == 40 and dd40.panes.macd.isWarmed == true,
        "R3-PhC-MACD40: 40-bar item warms MACD cleanly (got bars=" .. tostring(#dd40.bars) .. ")")
    for k = 1, 40 do
        if k < 34 then
            check(dd40.ind.macd[k] == 0 and dd40.ind.macdSig[k] == 0 and dd40.ind.macdHist[k] == 0,
                "R3-PhC-MACD40: Pre-seed bar " .. k .. " zero-aligned (macd=sig=hist=0)")
        end
        check(approxEq(dd40.ind.macdHist[k], dd40.ind.macd[k] - dd40.ind.macdSig[k], 1e-6),
            "R3-PhC-MACD40: Bar " .. k .. " satisfies hist == macd - signal")
    end
    -- minIdx = 35: bar 33 negative (-1), bar 34 flat (0), bar 35 positive (+1) MUST NOT leak bar 33 sign into false bar-35 cross!
    local mLeak, sLeak = {}, {}
    for k = 1, 35 do mLeak[k] = 0; sLeak[k] = 0 end
    mLeak[33] = -1.0; sLeak[33] = 0.0
    mLeak[34] =  0.0; sLeak[34] = 0.0
    mLeak[35] =  1.0; sLeak[35] = 0.0
    local leakCrs = Ind.FindMacdCrosses(mLeak, sLeak, 35)
    check(#leakCrs == 0, "R3-PhC-MACD40: FindMacdCrosses(minIdx=35) initializes lastSign at bar 34 (no bar-33 sign leak)")
    ns.ITEMS[m40ID] = prevM40Rec

    -- 4) Negative 5% FEE TRAP assertion: deep dip (-6.18% < -5.00%) with resetNetProfitG <= 0 MUST NOT fire '5% FEE TRAP'
    local dipID = 282099
    local prevDipRec = ns.ITEMS[dipID]
    ns.ITEMS[dipID] = { name = "PhaseC Deep Dip Mat", sell = 100 }
    local dipEcon = "PhC-DeepDip-Test"
    local dpDip = { encodeBase32(endD - 7) }
    for d = 1, 7 do dpDip[#dpDip + 1] = encodeBase32(101030) end
    dpDip[#dpDip + 1] = encodeBase32(93820) -- (6*101030 + 93820)/7 == exact 100000c (10.00g 7D avg; 95% net ceil = 9.50g)
    ns.IngestSnapshotData("META", dipEcon, string.format("return {v=1,updatedAt=%d,source='blizzard',itemCount=1}", SEED_NOW))
    -- Spot = 93820c (9.382g -> -6.18% vs 10.00g 7D avg); Tier 1 (9.382g x 1) profitable, Tier 2 (9.95g x 50) drags resetNetProfitG < 0!
    ns.IngestSnapshotData("LATEST", dipEcon, string.format("%d:%s,%s,%s,%s,%s,%s",
        dipID, encodeBase32(93820), encodeBase32(100000), encodeBase32(100000), encodeBase32(60), encodeBase32(5), encodeBase32(0)))
    ns.IngestSnapshotData("HIST7D", dipEcon, tostring(dipID) .. ":" .. table.concat(dpDip, ","))
    ns.IngestSnapshotData("DEPTH", dipEcon, string.format("%d:%s,%s|%s,%s|%s,%s",
        dipID, encodeBase32(93820), encodeBase32(1), encodeBase32(99500), encodeBase32(50), encodeBase32(105000), encodeBase32(9)))
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    Model.Invalidate()
    local ddDip = Model.BuildDeepDiveSnapshot(dipID, "1D", { econKey = dipEcon, now = SEED_NOW })
    check(ddDip.security.vsMarketPct < -5.00 and ddDip.orderBook.belowNetProfitQty == 1 and ddDip.orderBook.resetNetProfitG <= 0,
        string.format("R3-PhC-DIP: Deep dip setup exact (vsMkt=%.2f%%, belowNetProfitQty=%d, resetNetProfitG=%.2f)",
            ddDip.security.vsMarketPct or 0, ddDip.orderBook.belowNetProfitQty or -1, ddDip.orderBook.resetNetProfitG or 0))
    check(ddDip.verdictCtx.economicGuard.primary ~= "5% FEE TRAP",
        "R3-PhC-DIP: Deep dip (-6.18% < -5.00%) does NOT fire '5% FEE TRAP' even when resetNetProfitG <= 0 (got "
        .. tostring(ddDip.verdictCtx.economicGuard.primary) .. ")")
    local hasTrapFlag = false
    for _, fl in ipairs(ddDip.verdictCtx.economicGuard.flags or {}) do
        if fl == "5% FEE TRAP" then hasTrapFlag = true end
    end
    check(not hasTrapFlag, "R3-PhC-DIP: '5% FEE TRAP' absent from economicGuard.flags on deep -6.18% dip")
    ns.ITEMS[dipID] = prevDipRec

    -- Restore seeded snapshot cleanly
    seedRealSnapshot(SEED_ECON, SEED_NOW)
end

do
    -- 15. Widescreen-Short Optimization & Smart Bar Geometry (1360x560 vs 1320x812)
    local start65, step65, cw65, bw65 = Charts.ComputeBarGeometry(8, 820, 22, 65)
    check(start65 == 12 and step65 < 13 and cw65 >= 6 and bw65 >= 6,
        string.format("Charts.ComputeBarGeometry(65) fills left-to-right (start=%.1f, step=%.2f, cw=%d)", start65, step65, cw65))
    local start8, step8, cw8, bw8 = Charts.ComputeBarGeometry(8, 820, 22, 8)
    check(step8 == 40 and cw8 == 22 and bw8 == 20 and start8 > 400 and math.abs((start8 + 8 * step8) - (820 - 22)) < 0.01,
        string.format("Charts.ComputeBarGeometry(8) caps stride at 40px, builds 22px candles, and right-anchors (start=%.1f, step=%.1f, cw=%d)",
            start8, step8, cw8))

    -- View 1 at wide-short 1360x560 (vertical summary in Col 2, tall candle pane, unwarmed MACD auto-collapsed)
    local prevContW, prevContH = app.ui.goblinFinanceContainer:GetWidth(), app.ui.goblinFinanceContainer:GetHeight()
    app.ui.goblinFinanceContainer:SetSize(1360, 560)
    gfView.frame:SetSize(1360, 560)
    gfView:SetView("view1")
    local v1 = gfView._views.view1
    v1._userRsiMode = nil
    v1._userMacdMode = nil
    v1:SetData("LOTUS", "24H", { econKey = SEED_ECON, now = SEED_NOW })
    gfView:Layout(1360, 560)
    gfView:Render(false)
    local v1cc = v1._chartCard
    check(v1._wideShort == true and v1._summaryCard._isVertical == true,
        "View 1 at 1360x560 switches to 3-column wide-short layout with vertical Quote Summary")
    check(v1cc:GetHeight() >= 300 and v1cc._candlePane:GetHeight() >= 180,
        string.format("View 1 at 1360x560 expands chartH (%d >= 300) and candlePane (%d >= 180)",
            v1cc:GetHeight(), v1cc._candlePane:GetHeight()))
    check(v1._macdCollapsed == true and v1cc._macdStrip:IsShown() and not v1cc._macdPane:IsShown(),
        "View 1 auto-collapses unwarmed 24H MACD into 18px _macdStrip")

    local fBeforeV1Tgl, rBeforeV1Tgl = #createdFrames, countAllRegions()
    v1cc._macdToggleBtn:GetScript("OnClick")(v1cc._macdToggleBtn)
    check(v1._macdCollapsed == false and v1cc._macdPane:IsShown() and not v1cc._macdStrip:IsShown()
        and #createdFrames == fBeforeV1Tgl and countAllRegions() == rBeforeV1Tgl,
        "View 1 _macdToggleBtn expands MACD pane with 0 frame/region allocations")
    v1cc._macdToggleBtn:GetScript("OnClick")(v1cc._macdToggleBtn)
    check(v1._macdCollapsed == true and v1cc._macdStrip:IsShown() and not v1cc._macdPane:IsShown(),
        "View 1 _macdToggleBtn collapses MACD pane cleanly on second click")

    -- Deep Dive at wide-short 1360x560 (3-col full-height Order Book + tall candles + unwarmed MACD auto-collapsed)
    gfView:OpenDeepDive("LOTUS", "view1", "1H")
    local dd = gfView._views.deepdive
    dd._userVisOverride = {}
    dd._vis.rsi = true
    dd._vis.macd = true
    gfView:Layout(1360, 560)
    gfView:Render(false)
    check(dd._wideShort == true and dd._bookLeftSep:IsShown() and dd._bookCard:GetHeight() >= 480,
        string.format("Deep Dive at 1360x560 switches to 3-column trading desk with full-height Ask Book (%d >= 480)",
            dd._bookCard:GetHeight()))
    check((dd._paneHeights[5] or -1) == 0 and (dd._paneHeights[1] or 0) >= 220 and (dd._paneHeights[3] or 0) >= 50,
        string.format("Deep Dive at 1360x560 auto-collapses unwarmed MACD, giving Candles=%dpx (>=220) and RSI=%dpx (>=50)",
            dd._paneHeights[1] or 0, dd._paneHeights[3] or 0))

    local macdPill = dd._legPills[7]
    local fBeforeDdTgl, rBeforeDdTgl = #createdFrames, countAllRegions()
    macdPill:GetScript("OnClick")(macdPill)
    check((dd._paneHeights[5] or 0) > 0 and dd._pMacd:IsShown()
        and #createdFrames == fBeforeDdTgl and countAllRegions() == rBeforeDdTgl,
        string.format("Deep Dive clicking auto-collapsed MACD pill expands MACD pane with 0 frame/region allocations (h5=%s shown=%s f=%d->%d r=%d->%d ov=%s vis=%s)",
            tostring(dd._paneHeights[5]), tostring(dd._pMacd:IsShown()), fBeforeDdTgl, #createdFrames, rBeforeDdTgl, countAllRegions(),
            tostring(dd._userVisOverride and dd._userVisOverride.macd), tostring(dd._vis and dd._vis.macd)))
    macdPill:GetScript("OnClick")(macdPill)
    check((dd._paneHeights[5] or -1) == 0 and not dd._pMacd:IsShown(),
        "Deep Dive clicking MACD pill again collapses MACD pane cleanly")

    -- Restore classic tall 1320x812 state cleanly
    dd._userVisOverride = {}
    dd._vis.rsi = true
    dd._vis.macd = true
    app.ui.goblinFinanceContainer:SetSize(prevContW, prevContH)
    gfView.frame:SetSize(prevContW, prevContH)
    gfView:Layout(1320, 812)
    gfView:Render(false)
    check(dd._wideShort == false and not dd._bookLeftSep:IsShown(),
        "Restoring 1320x812 returns Deep Dive cleanly to classic 2-column layout")
    gfView:BackFromDeepDive()
    v1._userRsiMode = nil
    v1._userMacdMode = nil
    gfView:Layout(1320, 812)
    gfView:Render(false)
    check(v1._wideShort == false and v1._summaryCard._isVertical == false,
        "Restoring 1320x812 returns View 1 cleanly to classic 2-column layout")
end

-- 15. Live AH Refresh Overrides Stale Hourly Snapshot in SecurityQuote, Deep Dive OrderBook & FreshnessMeta
do
    local liveNow = SEED_NOW + 300
    local liveOvEcon = "LiveOverride-Test"
    ns.ITEMS = ns.ITEMS or {}
    local prev12808 = ns.ITEMS[12808]
    ns.ITEMS[12808] = ns.ITEMS[12808] or { name = "Essence of Undeath", sell = 2000 }
    _G.MerchantMasterDB = _G.MerchantMasterDB or {}
    _G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
    local prevLivePool = _G.MerchantMasterDB.ahPrices[liveOvEcon]

    ns.IngestSnapshotData("META", liveOvEcon, string.format("return {v=1,updatedAt=%d,source='blizzard',itemCount=1}", SEED_NOW))
    ns.IngestSnapshotData("LATEST", liveOvEcon, string.format("12808:%s,%s,%s,%s,%s,%s",
        encodeBase32(4700), encodeBase32(10000), encodeBase32(10000), encodeBase32(40), encodeBase32(5), encodeBase32(0)))
    ns.IngestSnapshotData("DEPTH", liveOvEcon, string.format("12808:%s,%s|%s,%s|%s,%s",
        encodeBase32(4700), encodeBase32(10), encodeBase32(5000), encodeBase32(15), encodeBase32(7500), encodeBase32(20)))

    _G.MerchantMasterDB.ahPrices[liveOvEcon] = {
        _scannedAt = liveNow,
        [12808] = { price = 7500, qty = 25, at = liveNow, absent = false },
    }
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    Model.Invalidate()

    local fmLive = Model.GetSnapshotFreshnessMeta({ econKey = liveOvEcon, now = liveNow })
    check(fmLive.ageStr == "Live" and fmLive.updatedAt == liveNow and fmLive.ageSec == 0,
        "GetSnapshotFreshnessMeta adopts fresher ahPrices._scannedAt ('Live', got ageStr="
        .. tostring(fmLive.ageStr) .. ", updatedAt=" .. tostring(fmLive.updatedAt) .. ")")

    local q12808 = Model.GetSecurityQuote(12808, { econKey = liveOvEcon, now = liveNow })
    check(q12808 ~= nil and q12808.isLiveScanOverride == true
        and approxEq(q12808.rawMinAskPx, 0.75, 0.001) and approxEq(q12808.minAskPx, 0.75, 0.001),
        "Model.GetSecurityQuote(12808) reflects 75s live AH override over 47s snapshot + stale depth (got raw="
        .. tostring(q12808 and q12808.rawMinAskPx) .. ")")

    local ddUndeath = Model.BuildDeepDiveSnapshot(12808, "1H", { econKey = liveOvEcon, now = liveNow })
    check(ddUndeath ~= nil and ddUndeath.orderBook ~= nil
        and approxEq(ddUndeath.orderBook.minAsk, 0.75, 0.001)
        and approxEq(ddUndeath.orderBook.rawMinAsk, 0.75, 0.001)
        and ddUndeath.orderBook.asks and ddUndeath.orderBook.asks[1]
        and approxEq(ddUndeath.orderBook.asks[1].rawPx, 0.75, 0.001),
        "Deep Dive OrderBook uses 75s live AH ask instead of stale 47s snapshot depth (got ask1="
        .. tostring(ddUndeath and ddUndeath.orderBook and ddUndeath.orderBook.minAsk) .. ")")

    _G.MerchantMasterDB.ahPrices[liveOvEcon] = prevLivePool
    ns.ITEMS[12808] = prev12808
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
end

-- =================================================================================================
-- Phase 1 Audit Regressions: UI-015, UI-016, UI-017, UI-018, UI-019
-- =================================================================================================
do
    -- UI-015: Economy-key resolution rejects "auto"/"tsm_alt"/"region", accepts econ/economy aliases,
    --         and canonicalizes casing against snapshotParsed / ahPrices
    local origResEcon = ns.ResolveEconKey
    local resCalledNil = false
    local resSawPlaceholder = false
    ns.ResolveEconKey = function(req)
        if req == nil then
            resCalledNil = true
        elseif req == "auto" or req == "tsm_alt" or req == "region" then
            resSawPlaceholder = true
        end
        if type(req) == "string" and req ~= "" then return req end
        return "Normal-Horde"
    end
    Model.Invalidate()
    local sAuto = Model.BuildView1Snapshot("LOTUS", "3M", { econKey = "auto", now = 1796572800 })
    check(sAuto.econKey == "Normal-Horde" and resCalledNil and not resSawPlaceholder,
        "UI-015: BuildView1Snapshot rejects raw 'auto' and delegates to ns.ResolveEconKey")
    resCalledNil = false
    local sAlias = Model.BuildView2Snapshot("7D", false, { econ = "tsm_alt", now = 1796572800 })
    check(sAlias.econKey == "Normal-Horde" and resCalledNil and not resSawPlaceholder,
        "UI-015: BuildView2Snapshot accepts opts.econ and rejects 'tsm_alt'")
    resCalledNil = false
    local sEcon2 = Model.BuildDeepDiveSnapshot("TITAN", "1H", { economy = "region", now = 1796572800 })
    check(sEcon2.econKey == "Normal-Horde" and resCalledNil and not resSawPlaceholder,
        "UI-015: BuildDeepDiveSnapshot accepts opts.economy and rejects 'region'")

    _G.MerchantMasterDB = _G.MerchantMasterDB or {}
    _G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
    local prevCaseBank = _G.MerchantMasterDB.ahPrices["CaseTest-Horde"]
    _G.MerchantMasterDB.ahPrices["CaseTest-Horde"] = { _scannedAt = 1796572700, [13468] = { price = 420000, qty = 10, at = 1796572700 } }
    Model.Invalidate()
    local sCase = Model.BuildView1Snapshot("LOTUS", "3M", { econ = "casetest-horde", now = 1796572800 })
    check(sCase.econKey == "CaseTest-Horde",
        "UI-015: Case-insensitive canonicalization maps 'casetest-horde' -> 'CaseTest-Horde' (got " .. tostring(sCase.econKey) .. ")")
    local fmCase = Model.GetSnapshotFreshnessMeta({ economy = "casetest-horde", now = 1796572800 })
    check(fmCase.econKey == "CaseTest-Horde",
        "UI-015: GetSnapshotFreshnessMeta accepts opts.economy and canonicalizes casing")
    _G.MerchantMasterDB.ahPrices["CaseTest-Horde"] = prevCaseBank
    ns.ResolveEconKey = origResEcon

    -- UI-016: Snapshot contract fields (top-level econKey, meta.utcOffset, calendar[i].utcOffset,
    --         meta.effTfKey, meta.ahNet including Neutral AH 0.85)
    Model.Invalidate()
    local v1c = Model.BuildView1Snapshot("LOTUS", "3M", { econKey = "Normal-Horde", now = 1796572800 })
    local v2c = Model.BuildView2Snapshot("7D", false, { econKey = "Normal-Horde", now = 1796572800 })
    local ddc = Model.BuildDeepDiveSnapshot("TITAN", "1H", { econKey = "Normal-Horde", now = 1796572800 })
    check(v1c.econKey == v1c.meta.econKey and type(v1c.meta.utcOffset) == "number" and approxEq(v1c.meta.ahNet, 0.95, 0.001),
        "UI-016: View1 exports top-level econKey, meta.utcOffset, and meta.ahNet=0.95")
    check(v2c.econKey == v2c.meta.econKey and type(v2c.meta.utcOffset) == "number" and approxEq(v2c.meta.ahNet, 0.95, 0.001),
        "UI-016: View2 exports top-level econKey, meta.utcOffset, and meta.ahNet=0.95")
    check(ddc.econKey == ddc.meta.econKey and type(ddc.meta.utcOffset) == "number"
        and type(ddc.meta.effTfKey) == "string" and ddc.meta.effTfKey ~= "" and approxEq(ddc.meta.ahNet, 0.95, 0.001),
        "UI-016: DeepDive exports top-level econKey, meta.utcOffset, meta.effTfKey, and meta.ahNet=0.95")
    local allCalUtc = (type(v1c.calendar) == "table" and #v1c.calendar == 4)
    for i = 1, #(v1c.calendar or {}) do
        if type(v1c.calendar[i].utcOffset) ~= "number" then allCalUtc = false end
    end
    check(allCalUtc, "UI-016: Every calendar[i] event exports numeric utcOffset")
    local neutSnap = Model.BuildView1Snapshot("LOTUS", "3M", { econKey = "Normal-Horde:neutral", now = 1796572800 })
    check(approxEq(neutSnap.meta.ahNet, 0.85, 0.001),
        "UI-016: Neutral economy key exports meta.ahNet=0.85 (got " .. tostring(neutSnap.meta.ahNet) .. ")")

    -- UI-017: 60-second live clock bucketing in Model & Shell while realmStats stays memoized independently
    local origServerTime = _G.GetServerTime
    local mockSrvT = 1796572800
    _G.GetServerTime = function() return mockSrvT end
    Model.Invalidate()
    local u1 = Model.BuildView1Snapshot("LOTUS", "3M", { econKey = "Normal-Horde" })
    local rs1 = Model._top20Helpers.getUniverse("Normal-Horde", nil).realmStats
    mockSrvT = mockSrvT + 65
    local u2 = Model.BuildView1Snapshot("LOTUS", "3M", { econKey = "Normal-Horde" })
    local rs2 = Model._top20Helpers.getUniverse("Normal-Horde", nil).realmStats
    check(u1 ~= u2 and u2.meta.updatedAt == mockSrvT and u1.meta.serverTimeStr ~= u2.meta.serverTimeStr,
        "UI-017: Live Model cache advances across 60s minute rollover without nowOverride")
    check(rs1 == rs2,
        "UI-017: Heavy realmStats stays independently memoized across 60s minute rollover")
    _G.GetServerTime = origServerTime

    -- UI-018: Shell avoids hiding already-hidden views, View2:Invalidate calls Model.Invalidate & clears opts,
    --         and Shell/View1/View2/DeepDive OnHide clears _searchDD, hover state, crosshairs, and owned tooltips
    app.panel:Show()
    app.setTab("goblin_finance")
    gfView:SetView("view2")
    gfView:Render(true)
    local v2Inst = gfView._views.view2
    v2Inst.snapshotOpts = { econKey = "Normal-Horde", now = 1796572800 }
    local origModelInv = Model.Invalidate
    local modelInvCalls = 0
    Model.Invalidate = function(...) modelInvCalls = modelInvCalls + 1; return origModelInv(...) end
    v2Inst:Invalidate()
    Model.Invalidate = origModelInv
    check(modelInvCalls == 1 and v2Inst.snapshotOpts == nil and v2Inst._snap == nil,
        "UI-018: View2:Invalidate() clears _snap & snapshotOpts and calls Model.Invalidate()")

    -- Shell does NOT dismiss View1's tooltip when Top20 is already hidden
    gfView:SetView("top20")
    gfView:Render(true)
    gfView:SetView("view1")
    gfView:Render(true)
    local v1Inst = gfView._views.view1
    local externalOwner = CreateFrame("Button", nil, UIParent)
    _G.GameTooltip:SetOwner(externalOwner, "ANCHOR_TOP")
    _G.GameTooltip:SetText("View1 Active Tooltip")
    _G.GameTooltip:Show()
    gfView:Render(true)
    check(_G.GameTooltip:IsShown(),
        "UI-018: Shell Render on View1 skips already-hidden Top20:Hide() and preserves active GameTooltip")

    -- Root OnHide (ESC/X close) dismisses _searchDD and clears View1 crosshair/hover state
    if gfView._searchDD then gfView._searchDD:Show() end
    v1Inst.hoveredSector = "Herbs"
    if v1Inst._chartCard and v1Inst._chartCard._candlePane then
        v1Inst._chartCard._candlePane._crossV:Show()
        v1Inst._chartCard._candlePane._crossH:Show()
    end
    gfView.frame:Hide()
    check((not gfView._searchDD) or (not gfView._searchDD:IsShown()),
        "UI-018: Shell root OnHide dismisses open _searchDD")
    check(v1Inst.hoveredSector == nil,
        "UI-018: View1 OnHide resets hoveredSector")
    if v1Inst._chartCard and v1Inst._chartCard._candlePane then
        check(not v1Inst._chartCard._candlePane._crossV:IsShown() and not v1Inst._chartCard._candlePane._crossH:IsShown(),
            "UI-018: View1 OnHide hides candle crosshair lines")
    end
    _G.GameTooltip:Hide()

    -- UI-019: UI_GoblinFinance handles issecrettable and prefers GetServerTime() over time() in freshness fallback
    local origIsSecTbl = _G.issecrettable
    local origTimeFn = _G.time
    local origSrvFn = _G.GetServerTime
    local origFreshFn = Model.GetSnapshotFreshnessMeta
    _G.issecrettable = function(t) return t == _G.MerchantMasterDB end
    _G.GetServerTime = function() return 1796572800 end
    _G.time = function() return 1796572800 + 7200 end
    Model.GetSnapshotFreshnessMeta = nil
    local okSec, errSec = pcall(function()
        gfView:Show()
        gfView:Render(true)
    end)
    Model.GetSnapshotFreshnessMeta = origFreshFn
    _G.issecrettable = origIsSecTbl
    _G.GetServerTime = origSrvFn
    _G.time = origTimeFn
    check(okSec, "UI-019: UI_GoblinFinance guards MerchantMasterDB with issecrettable (err=" .. tostring(errSec) .. ")")

    gfView:Hide()
end

-- =================================================================================================
-- Phase 2 Audit Regressions: UI-036 (GFCharts), UI-037, UI-038, UI-039, UI-040, UI-041
-- =================================================================================================
do
    -- UI-036 (GFCharts): SmoothCurvePoints alias + explicit (outBuf, outPool) + auto-pooled custom outBuf
    check(Charts.SubdivideMonotoneCubic == Charts.SmoothCurvePoints,
        "UI-036: Charts.SubdivideMonotoneCubic aliases Charts.SmoothCurvePoints")
    local p65, p6 = {}, {}
    for i = 1, 65 do p65[i] = { x = i * 2, y = 25 + 15 * math.cos(i * 0.2) } end
    for i = 1, 6 do p6[i] = { x = i * 8, y = 20 + i * 3 } end
    local cOut, cPool = {}, {}
    Charts.SubdivideMonotoneCubic(p65, 3, 0, 100, cOut, cPool)
    local pt90 = cOut[90]
    Charts.SubdivideMonotoneCubic(p6, 3, 0, 100, cOut, cPool)
    Charts.SubdivideMonotoneCubic(p65, 3, 0, 100, cOut, cPool)
    check(pt90 ~= nil and cOut[90] == pt90 and cPool[90] == pt90,
        "UI-036: Explicit (outBuf, outPool) reuses lazy-populated points across shrink/regrow")
    local autoBuf = {}
    Charts.SmoothCurvePoints(p65, 3, 0, 100, autoBuf)
    local autoPt50 = autoBuf[50]
    Charts.SmoothCurvePoints(p6, 3, 0, 100, autoBuf)
    Charts.SmoothCurvePoints(p65, 3, 0, 100, autoBuf)
    check(autoPt50 ~= nil and autoBuf[50] == autoPt50,
        "UI-036: Custom outBuf without outPool auto-pools point tables across shrink/regrow")

    -- UI-037: BeginEval/EndEval wrapping on universe & search, realmStats memoization across priceItemRevision
    --         bumps, and computeRatingOnlyIndicators parity with full DeepDive rating
    local origBeginEval = ns.BeginEval
    local origEndEval = ns.EndEval
    local beginCalls, endCalls, evalBal = 0, 0, 0
    ns.BeginEval = function(bank)
        beginCalls = beginCalls + 1
        evalBal = evalBal + 1
        if origBeginEval then return origBeginEval(bank) end
    end
    ns.EndEval = function()
        endCalls = endCalls + 1
        evalBal = evalBal - 1
        if origEndEval then return origEndEval() end
    end
    Model.Invalidate()
    local uEval = Model._top20Helpers.getUniverse(SEED_ECON, SEED_NOW)
    check(beginCalls >= 1 and endCalls == beginCalls and evalBal == 0,
        string.format("UI-037: getUniverse wraps build in balanced BeginEval/EndEval (begin=%d, end=%d, bal=%d)",
            beginCalls, endCalls, evalBal))

    -- Bump price revision without changing snapshot updatedAt / liveBank._scannedAt -> realmStats hits cache (0 h7 scans)
    local origH7 = ns.Pricing and ns.Pricing.GetItemSnapshotHist7d
    local h7ScanCalls = 0
    if origH7 then
        ns.Pricing.GetItemSnapshotHist7d = function(...)
            h7ScanCalls = h7ScanCalls + 1
            return origH7(...)
        end
    end
    local prevPRev = ns.priceCacheEpoch
    ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
    local uEval2 = Model._top20Helpers.getUniverse(SEED_ECON, SEED_NOW)
    if origH7 then ns.Pricing.GetItemSnapshotHist7d = origH7 end
    ns.priceCacheEpoch = prevPRev
    check(uEval.realmStats == uEval2.realmStats,
        "UI-037: realmStats stays memoized across single-item price revision universe rebuild")
    -- Only flagship history reads (<= 35 flagships) may touch Hist7d, never a full realm scan repeat
    check(uEval2.realmStats.totalTracked == uEval.realmStats.totalTracked and h7ScanCalls <= 35,
        string.format("UI-037: realmStats cache hit avoids full realm Hist7d rescan (h7Calls=%d)", h7ScanCalls))

    -- Balanced BeginEval/EndEval on SearchSecurities
    local bPre, ePre = beginCalls, endCalls
    local sRes = Model.SearchSecurities("Lotus", 8, { econKey = SEED_ECON, now = SEED_NOW })
    check(type(sRes) == "table" and #sRes >= 1 and beginCalls > bPre and endCalls == beginCalls and evalBal == 0,
        "UI-037: SearchSecurities wraps lookup in balanced BeginEval/EndEval")
    ns.BeginEval = origBeginEval
    ns.EndEval = origEndEval

    -- Parity between rating-only computeSecurityTechForTF (1H/1D) and full computeChartIndicators DeepDive rating
    local parityMismatches = 0
    local sampleSyms = { "LOTUS", "TITAN", "ARCN", "DRMF", "RORB", "SALT" }
    for si = 1, #sampleSyms do
        local sym = sampleSyms[si]
        local sec = uEval.bySym[sym]
        if sec then
            for _, tfk in ipairs({ "1H", "1D" }) do
                local tech = (tfk == "1H") and sec.tech1H or sec.tech1D
                local ddS = Model.BuildDeepDiveSnapshot(sym, tfk, { econKey = SEED_ECON, now = SEED_NOW })
                local ddR = ddS and ddS.technicalRating
                if not (tech and ddR and tech.verdict == ddR.verdict.text
                    and approxEq(tech.score, ddR.score, 1e-6)
                    and tech.totalBuy == ddR.totalBuy
                    and tech.totalNeut == ddR.totalNeut
                    and tech.totalSell == ddR.totalSell
                    and tech.totalSignals == ddR.totalSignals) then
                    parityMismatches = parityMismatches + 1
                end
            end
        end
    end
    check(parityMismatches == 0,
        "UI-037: computeRatingOnlyIndicators tech1H/tech1D matches full DeepDive rating 100% (mismatches=" .. tostring(parityMismatches) .. ")")

    -- UI-038: Pre-lowercased CACHE.searchCatalog in SearchSecurities + 0.14s debounced _searchBox OnTextChanged
    ns.ITEMS = ns.ITEMS or {}
    local catTestId = 999812
    local prevCatItem = ns.ITEMS[catTestId]
    ns.ITEMS[catTestId] = { name = "Zzyzx Arcane Widget", sell = 5000 }
    Model.Invalidate()
    local rCat1 = Model.SearchSecurities("zzyzx arcane", 8, { econKey = SEED_ECON, now = SEED_NOW })
    check(#rCat1 >= 1 and rCat1[1].itemID == catTestId,
        "UI-038: SearchSecurities populates CACHE.searchCatalog and finds pre-lowercased item")
    -- Mutate entry in place without Invalidate -> cache hit returns prior indexed name without re-scanning ns.ITEMS
    ns.ITEMS[catTestId].name = "Qqqwq Renamed Widget"
    local rCatCached = Model.SearchSecurities("zzyzx arcane", 8, { econKey = SEED_ECON, now = SEED_NOW })
    check(#rCatCached >= 1 and rCatCached[1].itemID == catTestId,
        "UI-038: Repeated SearchSecurities hits CACHE.searchCatalog without re-scanning ns.ITEMS")
    Model.Invalidate()
    local rCatRebuilt = Model.SearchSecurities("qqqwq renamed", 8, { econKey = SEED_ECON, now = SEED_NOW })
    check(#rCatRebuilt >= 1 and rCatRebuilt[1].itemID == catTestId,
        "UI-038: Model.Invalidate() clears CACHE.searchCatalog and picks up updated catalog")
    ns.ITEMS[catTestId] = prevCatItem
    Model.Invalidate()

    -- Debounce verification on Shell _searchBox OnTextChanged
    app.panel:Show()
    app.setTab("goblin_finance")
    gfView:SetView("view1")
    gfView:Show()
    local origCTimerAfter = _G.C_Timer and _G.C_Timer.After
    local queuedTimers = {}
    if _G.C_Timer then
        _G.C_Timer.After = function(delay, fn)
            queuedTimers[#queuedTimers + 1] = { delay = delay, fn = fn }
        end
    end
    local origSearchFn = Model.SearchSecurities
    local searchCalls, lastQuery = 0, nil
    Model.SearchSecurities = function(q, ...)
        searchCalls = searchCalls + 1
        lastQuery = q
        return origSearchFn(q, ...)
    end
    local sBox = gfView._searchBox
    sBox:SetText("l")
    sBox:SetText("lo")
    sBox:SetText("lot")
    check(searchCalls == 0 and #queuedTimers == 3,
        string.format("UI-038: Rapid typing debounces SearchSecurities (syncCalls=%d, queued=%d)", searchCalls, #queuedTimers))
    check(queuedTimers[1].delay >= 0.12 and queuedTimers[1].delay <= 0.15,
        string.format("UI-038: Debounce delay is 0.12-0.15s (got %.3f)", queuedTimers[1].delay or -1))
    for qi = 1, #queuedTimers do queuedTimers[qi].fn() end
    check(searchCalls == 1 and lastQuery == "lot",
        string.format("UI-038: Draining 3 debounced timers executes only final query once (calls=%d, q=%s)",
            searchCalls, tostring(lastQuery)))
    -- Escape cancels pending debounced timer
    queuedTimers = {}
    searchCalls = 0
    sBox:SetText("titan")
    local onEsc = sBox:GetScript("OnEscapePressed")
    if onEsc then onEsc(sBox) end
    for qi = 1, #queuedTimers do queuedTimers[qi].fn() end
    check(searchCalls == 0 and not gfView._searchDD:IsShown(),
        "UI-038: Escape cancels pending debounced search timer (calls=" .. tostring(searchCalls) .. ")")
    gfView._suppressSearch = true; sBox:SetText(""); gfView._suppressSearch = false
    Model.SearchSecurities = origSearchFn
    if _G.C_Timer then _G.C_Timer.After = origCTimerAfter end

    -- UI-039: Hidden UI.Create = 0 GetSecurityQuote; DeepDive.Create = 0 eager TITAN build;
    --         Shell Render Layout(skipRender=true)+SetData = 1 render; View1 _inLayout prevents re-entrant render;
    --         refBtn:OnClick deduplicates Model.Invalidate & Render
    local origQuoteFn = Model.GetSecurityQuote
    local quoteCalls = 0
    Model.GetSecurityQuote = function(...)
        quoteCalls = quoteCalls + 1
        return origQuoteFn(...)
    end
    local isoHost = CreateFrame("Frame", nil, UIParent)
    isoHost:SetSize(1320, 812)
    local isoShell = Shell.Create(isoHost, { getSnapshotOpts = function() return { econKey = SEED_ECON, now = SEED_NOW } end })
    Model.GetSecurityQuote = origQuoteFn
    check(quoteCalls == 0,
        "UI-039(a): Hidden Shell UI.Create resolves flagship chip statically with 0 GetSecurityQuote calls (got " .. tostring(quoteCalls) .. ")")
    Shell._primary = gfView

    local origBuildDD = Model.BuildDeepDiveSnapshot
    local ddBuildTargets = {}
    Model.BuildDeepDiveSnapshot = function(tgt, ...)
        ddBuildTargets[#ddBuildTargets + 1] = tgt
        return origBuildDD(tgt, ...)
    end
    local ddIsoHost = CreateFrame("Frame", nil, UIParent)
    ddIsoHost:SetSize(1320, 768)
    local ddIso = DeepDive.Create(ddIsoHost, { getSnapshotOpts = function() return { econKey = SEED_ECON, now = SEED_NOW } end })
    check(#ddBuildTargets == 0 and ddIso._snap == nil and ddIso._renderedOnce == false,
        "UI-039(b): DeepDive.Create on sized parent does 0 eager snapshot builds (got " .. tostring(#ddBuildTargets) .. ")")
    ddIso:Hide()

    -- Shell OpenDeepDive("LOTUS") on fresh shell builds ONLY "LOTUS" once (never throwaway "TITAN")
    ddBuildTargets = {}
    isoShell:OpenDeepDive("LOTUS", "view1", "1H")
    isoShell:Show()
    Model.BuildDeepDiveSnapshot = origBuildDD
    check(#ddBuildTargets == 1 and ddBuildTargets[1] == "LOTUS",
        string.format("UI-039(c): Shell OpenDeepDive('LOTUS') renders exactly once with zero throwaway TITAN (count=%d, first=%s)",
            #ddBuildTargets, tostring(ddBuildTargets[1])))

    -- View 1 _inLayout guard blocks synchronous OnSizeChanged re-entry during Layout + skipRender suppresses Layout render
    isoShell:SetView("view1")
    local v1Iso = isoShell._views.view1
    local v1RC = 0
    local origV1IsoRender = v1Iso.Render
    v1Iso.Render = function(s, ...)
        v1RC = v1RC + 1
        return origV1IsoRender(s, ...)
    end
    local origSetSize = v1Iso.frame.SetSize
    v1Iso.frame.SetSize = function(fr, nw, nh)
        origSetSize(fr, nw, nh)
        local szCb = fr:GetScript("OnSizeChanged")
        if szCb then szCb(fr, nw, nh) end
    end
    v1RC = 0
    v1Iso:Layout(1240, 720, true)
    check(v1RC == 0, "UI-039(c/d): View1 Layout(skipRender=true) with synchronous OnSizeChanged triggers 0 renders (got " .. tostring(v1RC) .. ")")
    v1RC = 0
    v1Iso:Layout(1280, 740, false)
    check(v1RC == 1, "UI-039(d): View1 Layout with synchronous OnSizeChanged triggers exactly 1 render (got " .. tostring(v1RC) .. ")")
    v1Iso.frame.SetSize = origSetSize
    v1Iso.Render = origV1IsoRender

    -- refBtn:OnClick deduplicates Model.Invalidate and Shell Render alongside host opts.onRefresh
    local refInvalCalls, refRenderCalls = 0, 0
    local origMInv = Model.Invalidate
    Model.Invalidate = function(...)
        refInvalCalls = refInvalCalls + 1
        return origMInv(...)
    end
    local origIsoRender = isoShell.Render
    isoShell.Render = function(s, ...)
        refRenderCalls = refRenderCalls + 1
        return origIsoRender(s, ...)
    end
    isoShell._opts.onRefresh = function()
        Model.Invalidate()
        isoShell:Render(false)
    end
    isoShell._refreshBtn:GetScript("OnClick")(isoShell._refreshBtn)
    Model.Invalidate = origMInv
    isoShell.Render = origIsoRender
    check(refInvalCalls == 1 and refRenderCalls == 1,
        string.format("UI-039(e): refBtn:OnClick deduplicates Invalidate & Render with opts.onRefresh (inval=%d, render=%d)",
            refInvalCalls, refRenderCalls))
    isoShell:Hide()
    Shell._primary = gfView

    -- UI-040: Consolidated cached AABB RRG solver (0 re-solve on activeSector dimming), scoped View2 clicks,
    --         and lightweight updateScreenerHover (0 sorts on Treemap hover)
    gfView:SetView("view2")
    gfView:Show()
    gfView:Layout(1320, 812)
    gfView:Render(true)
    local v2p = gfView._views.view2
    local rrgPane = v2p.rrgPane
    check(type(rrgPane._rrgSolveCount) == "number" and rrgPane._rrgSolveCount >= 1,
        "UI-040: Consolidated RRG label solver ran and populated cache")
    local solvesBeforeDim = rrgPane._rrgSolveCount
    -- Sector filter click updates Treemap/RRG/Screener without re-solving RRG label coords or redrawing Corr
    local tmRenders, rrgRenders, corrRenders = 0, 0, 0
    local origTmR = v2p.tmPane.Render
    local origRrgR = rrgPane.Render
    local origCorrR = v2p.corrPane.Render
    v2p.tmPane.Render = function(s, ...) tmRenders = tmRenders + 1; return origTmR(s, ...) end
    rrgPane.Render = function(s, ...) rrgRenders = rrgRenders + 1; return origRrgR(s, ...) end
    v2p.corrPane.Render = function(s, ...) corrRenders = corrRenders + 1; return origCorrR(s, ...) end

    v2p.rrgSecRows[1]:GetScript("OnClick")(v2p.rrgSecRows[1])
    check(v2p.activeSector ~= nil and rrgPane._rrgSolveCount == solvesBeforeDim and corrRenders == 0 and tmRenders == 1 and rrgRenders == 1,
        string.format("UI-040: Sector filter hits RRG label cache (solves=%d==%d) and skips Correlation (corr=%d, tm=%d, rrg=%d)",
            rrgPane._rrgSolveCount, solvesBeforeDim, corrRenders, tmRenders, rrgRenders))

    -- Clear sector filter also preserves RRG cache and skips Correlation
    tmRenders, rrgRenders, corrRenders = 0, 0, 0
    v2p.scrClearBtn:GetScript("OnClick")(v2p.scrClearBtn)
    check(v2p.activeSector == nil and rrgPane._rrgSolveCount == solvesBeforeDim and corrRenders == 0,
        "UI-040: Clearing sector filter hits RRG label cache and skips Correlation")

    -- Screener filter chip click routes directly to renderScreener (0 Treemap / 0 RRG / 0 Corr)
    tmRenders, rrgRenders, corrRenders = 0, 0, 0
    v2p.scrChips[2]:GetScript("OnClick")(v2p.scrChips[2])
    check(v2p.activeFilter == "BUY" and tmRenders == 0 and rrgRenders == 0 and corrRenders == 0,
        string.format("UI-040: filterChipClick skips Treemap/RRG/Corr (tm=%d, rrg=%d, corr=%d)", tmRenders, rrgRenders, corrRenders))
    v2p.scrChips[1]:GetScript("OnClick")(v2p.scrChips[1])

    -- corrModeClick rebuilds snapshot for items mode (with corr.tickers) and calls ONLY renderCorrelation
    tmRenders, rrgRenders, corrRenders = 0, 0, 0
    v2p.corrModeBtns[2]:GetScript("OnClick")(v2p.corrModeBtns[2])
    check(v2p.corrMode == "items" and v2p._snap.correlation.mode == "items"
        and type(v2p._snap.correlation.tickers) == "table" and #v2p._snap.correlation.tickers >= 2
        and corrRenders == 1 and tmRenders == 0 and rrgRenders == 0,
        string.format("UI-040: corrModeClick rebuilds items snapshot with corr.tickers and renders ONLY Correlation (corr=%d, tm=%d, rrg=%d)",
            corrRenders, tmRenders, rrgRenders))
    v2p.corrModeBtns[1]:GetScript("OnClick")(v2p.corrModeBtns[1])
    check(v2p.corrMode == "sectors" and v2p._snap.correlation.mode == "sectors",
        "UI-040: corrModeClick restores sectors mode cleanly")

    -- RRG mode click (+TICKERS / 8 SECTORS) scopes to RRG only (0 Treemap / 0 Corr) and solves new layout
    tmRenders, rrgRenders, corrRenders = 0, 0, 0
    local solvesBeforeMode = rrgPane._rrgSolveCount
    v2p.rrgBtnAll:GetScript("OnClick")(v2p.rrgBtnAll)
    check(v2p.showTickersInRRG == true and rrgRenders == 1 and rrgPane._rrgSolveCount == solvesBeforeMode + 1
        and tmRenders == 0 and corrRenders == 0,
        string.format("UI-040: RRG +TICKERS scopes to RRG only and re-solves (rrg=%d, tm=%d, corr=%d)", rrgRenders, tmRenders, corrRenders))
    v2p.rrgBtnSec:GetScript("OnClick")(v2p.rrgBtnSec)
    check(v2p.showTickersInRRG == false, "UI-040: RRG 8 SECTORS restores cleanly")

    v2p.tmPane.Render = origTmR
    rrgPane.Render = origRrgR
    v2p.corrPane.Render = origCorrR

    -- Treemap tile hover toggles Screener row _hover via updateScreenerHover with 0 table.sort calls
    local tmTileBtn, matchedScrRow = nil, nil
    for ri = 1, #v2p.scrRows do
        local sr = v2p.scrRows[ri]
        local sym = sr and sr:IsShown() and sr._rowData and sr._rowData.sym
        if sym then
            for ti = 1, #(v2p.tmPane._tiles or {}) do
                local tb = v2p.tmPane._tiles[ti]
                if tb and tb:IsShown() and tb._tileData and tb._tileData.sym == sym then
                    tmTileBtn = tb
                    matchedScrRow = sr
                    break
                end
            end
        end
        if tmTileBtn then break end
    end
    check(tmTileBtn ~= nil and matchedScrRow ~= nil,
        "UI-040: Found shown Treemap tile matching a visible Screener row")
    if tmTileBtn and matchedScrRow then
        local origTSort = table.sort
        local hoverSortCalls = 0
        table.sort = function(...) hoverSortCalls = hoverSortCalls + 1; return origTSort(...) end
        tmTileBtn:GetScript("OnEnter")(tmTileBtn)
        local hovOn = matchedScrRow._hover:IsShown()
        tmTileBtn:GetScript("OnLeave")(tmTileBtn)
        local hovOff = not matchedScrRow._hover:IsShown()
        table.sort = origTSort
        check(hovOn and hovOff and hoverSortCalls == 0,
            string.format("UI-040: Treemap hover toggles Screener _hover with 0 sorts (on=%s, off=%s, sorts=%d)",
                tostring(hovOn), tostring(hovOff), hoverSortCalls))
    end

    -- UI-041: DeepDive Order Book ask rows cache _lastFont/_lastWall with half-step sizes (0 SetFont on repeat render)
    gfView:OpenDeepDive("LOTUS", "view1", "1H")
    gfView:Layout(1320, 812)
    gfView:Render(false)
    local ddp = gfView._views.deepdive
    ddp:Layout(1440, 680)
    local obFontCalls = 0
    local origObSetFonts = {}
    for i = 1, 10 do
        local r = ddp._obAskRows[i]
        origObSetFonts[i] = {}
        for _, fk in ipairs({ "_px", "_qty", "_cum", "_not" }) do
            local fs = r[fk]
            if fs and fs.SetFont then
                local origSF = fs.SetFont
                origObSetFonts[i][fk] = origSF
                fs.SetFont = function(s, ...)
                    obFontCalls = obFontCalls + 1
                    return origSF(s, ...)
                end
            end
        end
    end
    ddp:Render()
    check(obFontCalls == 0,
        "UI-041: Repeat DeepDive Render incurs 0 SetFont calls across _obAskRows[1..10] (got " .. tostring(obFontCalls) .. ")")
    local wideFont = ddp._obAskRows[1]._lastFont
    check(wideFont == 9.5,
        "UI-041: Full-height Order Book ask row caches half-step font size 9.5 (got " .. tostring(wideFont) .. ")")
    -- Resize to compact height (triggers half-step 9.5 -> 8.5 change once), then verify 0 SetFont on repeat compact render
    obFontCalls = 0
    ddp:Layout(1000, 520)
    local compactChangeCalls = obFontCalls
    obFontCalls = 0
    ddp:Render()
    for i = 1, 10 do
        local r = ddp._obAskRows[i]
        for fk, origSF in pairs(origObSetFonts[i]) do
            r[fk].SetFont = origSF
        end
    end
    check(compactChangeCalls > 0 and ddp._obAskRows[1]._lastFont == 8.5 and obFontCalls == 0,
        string.format("UI-041: Compact resize updates 9.5->8.5 once (%d calls) then repeat render incurs 0 SetFont calls (got %d)",
            compactChangeCalls, obFontCalls))

    gfView:BackFromDeepDive()
    gfView:Hide()
end

---------------------------------------------------------------------------------------------------
-- 11. Phase 3 Audit Regressions: UI-059, UI-060, UI-061, UI-062, UI-063, UI-064-Model,
--     UI-077, UI-078, UI-079-Charts, UI-080
---------------------------------------------------------------------------------------------------
do
    local gfm = Model._top20Helpers
    local P3_NOW = 1794345600 + 20 * 3600 -- 20:00 UTC on a fixed day (allows 18 same-day hourly bars!)
    local P3_DAY = math.floor(P3_NOW / 86400)
    local P3_HR  = math.floor(P3_NOW / 3600)

    local function encodeSeriesB32(startKey, vals)
        local parts = {}
        for i = 1, #vals do
            parts[i] = encodeBase32(vals[i])
        end
        return encodeBase32(startKey) .. "," .. table.concat(parts, ",")
    end

    local function encodeDepthB32(tiers)
        local parts = {}
        for i = 1, #tiers do
            parts[i] = encodeBase32(tiers[i][1]) .. "," .. encodeBase32(tiers[i][2])
        end
        return table.concat(parts, "|")
    end

    -- 11a. UI-059: 15% Neutral AH cut across Model (View1, View2, DeepDive, OrderBook, Guard, Verdict, Pivots, DepthPane),
    --      GetVendorBuyPrice / GetVendorSellPrice routing, and zero active-economy cross-leak in getLivePriceSnapshot
    do
        local neutEcon = "Normal-Neutral"
        hostEnv.setFixtureNow(P3_NOW)
        hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = true, loaded = true, memKB = 640.0, version = "1.0.0" })
        if ns.snapshotRaw then ns.snapshotRaw[neutEcon] = nil end
        if ns.snapshotParsed then ns.snapshotParsed[neutEcon] = nil end

        local h24Vals, h7Vals = {}, {}
        for i = 1, 18 do h24Vals[i] = 180000 end
        for i = 1, 8 do h7Vals[i] = 200000 end
        ns.IngestSnapshotData("META", neutEcon, string.format(
            "return {v=1,updatedAt=%d,source='blizzard',windowDays=8,itemCount=1,hist24Count=1,hist7dCount=1,depthCount=1,velocityCount=1,velocityObsHours=24}",
            P3_NOW))
        ns.IngestSnapshotData("LATEST", neutEcon, string.format(
            "%d:%s,%s,%s,%s,%s,%s",
            LOTUS_ID, encodeBase32(180000), encodeBase32(200000), encodeBase32(200000),
            encodeBase32(30), encodeBase32(5), encodeBase32(0)))
        ns.IngestSnapshotData("HIST24", neutEcon, tostring(LOTUS_ID) .. ":" .. encodeSeriesB32(P3_HR - 17, h24Vals))
        ns.IngestSnapshotData("HIST7D", neutEcon, tostring(LOTUS_ID) .. ":" .. encodeSeriesB32(P3_DAY - 7, h7Vals))
        ns.IngestSnapshotData("DEPTH", neutEcon, tostring(LOTUS_ID) .. ":" .. encodeDepthB32({ { 180000, 10 }, { 205000, 20 } }))
        ns.IngestSnapshotData("VELOCITY", neutEcon, string.format(
            "%d:%s,%s,%s,%s", LOTUS_ID, encodeBase32(25000), encodeBase32(24), encodeBase32(2), encodeBase32(175)))
        if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
        Model.Invalidate()

        local v1N = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = neutEcon, now = P3_NOW })
        local v2N = Model.BuildView2Snapshot("24H", false, { econKey = neutEcon, now = P3_NOW })
        local ddN = Model.BuildDeepDiveSnapshot("LOTUS", "1H", { econKey = neutEcon, now = P3_NOW })

        check(approxEq(v1N.meta.ahNet, 0.85, 1e-4) and approxEq(v1N.meta.ahCut, 0.15, 1e-4),
            "UI-059: View1 Neutral meta exports ahNet=0.85, ahCut=0.15")
        check(approxEq(v2N.meta.ahNet, 0.85, 1e-4) and approxEq(v2N.meta.ahCut, 0.15, 1e-4),
            "UI-059: View2 Neutral meta exports ahNet=0.85, ahCut=0.15")
        check(approxEq(ddN.meta.ahNet, 0.85, 1e-4) and approxEq(ddN.meta.ahCut, 0.15, 1e-4),
            "UI-059: DeepDive Neutral meta exports ahNet=0.85, ahCut=0.15")
        check(approxEq(ddN.security.ahNet, 0.85, 1e-4) and approxEq(ddN.security.flipBreakevenG, 18.00 / 0.85, 0.02),
            "UI-059: Neutral security flipBreakevenG divides by 0.85 (got " .. tostring(ddN.security.flipBreakevenG) .. ")")
        check(approxEq(ddN.orderBook.ahNet, 0.85, 1e-4)
            and ddN.orderBook.box3Sub == "42.50g net ceil"
            and ddN.orderBook.asks[1].isBelowMkt == true
            and ddN.orderBook.asks[1].isFlipProfitable == false,
            "UI-059: Neutral OrderBook uses 0.85 (50g cap -> 42.50g net ceil; -10% ask is NOT flip-profitable; got "
            .. tostring(ddN.orderBook.box3Sub) .. ")")
        local obBeN = gfm.buildOrderBook({
            itemID = 13466, rawMinAskPx = 18.0, minAskPx = 18.0, marketAvg7d = 20.0, listedQty = 30, ahNet = 0.85,
        }, neutEcon, { { 180000, 10 }, { 205000, 20 } })
        check(obBeN.box3Mode == "BE_RESALE" and obBeN.box3Label == "15% BE RESALE"
            and obBeN.box3Sub == "Min resale vs 15% cut",
            "UI-059: Neutral OrderBook BE_RESALE box uses dynamic '15% BE RESALE' / 'Min resale vs 15% cut'")
        local egN = ddN.verdictCtx and ddN.verdictCtx.economicGuard
        check(egN ~= nil and egN.isFeeTrap == true and egN.ahCutPct == 15
            and tostring(egN.primary or ""):find("15% FEE TRAP", 1, true) ~= nil,
            "UI-059: Neutral EconomicGuard flags -10% dip as 15% FEE TRAP (got " .. tostring(egN and egN.primary) .. ")")
        check(tostring(ddN.verdictCtx.tooltipSummary or ""):find("15% AH cut", 1, true) ~= nil,
            "UI-059: Neutral verdict tooltipSummary uses dynamic '15% AH cut'")
        local pivR1 = ddN.pivotTable and ddN.pivotTable.rows and ddN.pivotTable.rows[1]
        local expFlipPct = ((pivR1.classic * 0.85 - 18.00) / 18.00) * 100.0
        check(pivR1 ~= nil and approxEq(pivR1.netFlipPct, expFlipPct, 0.15),
            string.format("UI-059: Neutral DeepDive pivot netFlipPct uses 0.85 (got %s, exp %.2f)",
                tostring(pivR1 and pivR1.netFlipPct), expFlipPct))

        -- DepthPane honors ob.ahNet = 0.85 when t.isFlipProfitable == nil (18g vs 20g mkt is amber, not teal)
        local dpHost = CreateFrame("Frame", nil, UIParent)
        dpHost:SetSize(320, 80)
        local dpN = Charts.CreateDepthPane(dpHost)
        dpN:SetSize(320, 80)
        dpN:Render({
            ahNet = 0.85,
            marketAvg7d = 20.0,
            asks = { { px = 18.0, qty = 10 }, { px = 20.5, qty = 20 } },
        })
        local cr, cg, cb = dpN._lblCumAsk._textColor and dpN._lblCumAsk._textColor[1],
            dpN._lblCumAsk._textColor and dpN._lblCumAsk._textColor[2],
            dpN._lblCumAsk._textColor and dpN._lblCumAsk._textColor[3]
        -- Amber is high-red (~0.96), whereas upTv teal has low-red (~0.08)
        check(cr ~= nil and cr > 0.70,
            string.format("UI-059: DepthPane uses ob.ahNet=0.85 so -10%% ask renders amber dead-zone, not teal (rgb=%.2f,%.2f,%.2f)",
                cr or -1, cg or -1, cb or -1))

        -- GetVendorSellPrice & GetVendorBuyPrice routing + zero active-econ cross-leak in getLivePriceSnapshot
        local origVSP = ns.GetVendorSellPrice
        local origVBP = ns.GetVendorBuyPrice
        local origMktP = ns.GetItemMarketPrice
        local origNumL = ns.GetNumListed
        ns.GetVendorSellPrice = function(id)
            if id == LOTUS_ID then return 12345 end
            return origVSP and origVSP(id) or nil
        end
        check(approxEq(gfm.resolveVendorSellG(LOTUS_ID), 1.2345, 1e-4),
            "UI-059: resolveVendorSellG routes through ns.GetVendorSellPrice")
        ns.GetVendorSellPrice = origVSP

        local vbpHits = 0
        ns.GetVendorBuyPrice = function(id, fallbackC, includeRep)
            vbpHits = vbpHits + 1
            if id == 8925 then return 2500 end -- override Crystal Vial to 0.25g
            return origVBP and origVBP(id, fallbackC, includeRep) or fallbackC
        end
        local craftTest = gfm.computeLiveRecipeCraft(13452, 25.0, SEED_ECON)
        ns.GetVendorBuyPrice = origVBP
        check(vbpHits > 0 and craftTest ~= nil,
            "UI-059: evalRecipeUnitCostG routes vendor reagents through ns.GetVendorBuyPrice (hits=" .. tostring(vbpHits) .. ")")

        ns.GetItemMarketPrice = function() return 777777 end
        ns.GetNumListed = function() return 99 end
        local leakSnap = gfm.getLivePriceSnapshot(LOTUS_ID, "UnseededForeign-Alliance")
        ns.GetItemMarketPrice = origMktP
        ns.GetNumListed = origNumL
        check(leakSnap == nil,
            "UI-059: getLivePriceSnapshot does NOT leak active-economy GetItemMarketPrice/GetNumListed onto foreign economy")
    end

    -- 11b. UI-060 + UI-061 + UI-064-Model: Qty24/Qty7d hydration, single uniform volUnit, hourly->daily close fold,
    --      ahDaily newer-lastTs preservation, live-spot merge guards, and hourly-only rangeUnit="H" + 24x avgVol30
    do
        local u60Econ = "P3Qty-Horde"
        hostEnv.setFixtureNow(P3_NOW)
        if ns.snapshotRaw then ns.snapshotRaw[u60Econ] = nil end
        if ns.snapshotParsed then ns.snapshotParsed[u60Econ] = nil end

        local origH24 = ns.Pricing.GetItemSnapshotHist24
        local origQ24 = ns.Pricing.GetItemSnapshotQty24
        local origH7d = ns.Pricing.GetItemSnapshotHist7d
        local origQ7d = ns.Pricing.GetItemSnapshotQty7d

        -- Case 1: 30 hours spanning yesterday (10 hours: first=12g, last=15.5g) + today (20 hours: 16g)
        --         with partial QTY24 so uniform volUnit="listed" is verified (no mixing scanUnits & listed!)
        local mockH24Prices = {}
        local mockQ24Qtys = {}
        local yestStartH = (P3_DAY - 1) * 24 + 14 -- 14:00..23:00 yesterday (10 hrs)
        for h = yestStartH, (P3_DAY - 1) * 24 + 23 do
            mockH24Prices[h] = (h == (P3_DAY - 1) * 24 + 23) and 155000 or 120000
            mockQ24Qtys[h] = (h % 2 == 0) and 40 or nil
        end
        for h = P3_DAY * 24 + 1, P3_DAY * 24 + 20 do
            mockH24Prices[h] = 160000
            mockQ24Qtys[h] = 50
        end
        ns.Pricing.GetItemSnapshotHist24 = function(id, ek)
            if ek == u60Econ and id == LOTUS_ID then return { startHour = yestStartH, prices = mockH24Prices } end
            return origH24 and origH24(id, ek) or nil
        end
        ns.Pricing.GetItemSnapshotQty24 = function(id, ek)
            if ek == u60Econ and id == LOTUS_ID then return { startHour = yestStartH, qtys = mockQ24Qtys } end
            return origQ24 and origQ24(id, ek) or nil
        end
        ns.Pricing.GetItemSnapshotHist7d = function(id, ek)
            if ek == u60Econ and id == LOTUS_ID then return nil end
            return origH7d and origH7d(id, ek) or nil
        end
        ns.Pricing.GetItemSnapshotQty7d = function(id, ek)
            if ek == u60Econ and id == LOTUS_ID then return nil end
            return origQ7d and origQ7d(id, ek) or nil
        end

        local hBars = gfm.readRealHourlyHistory(LOTUS_ID, u60Econ, P3_NOW, { estDailyVol = 24000 }, false)
        check(#hBars == 30, "UI-060: readRealHourlyHistory returns all 30 real hourly bars (got " .. #hBars .. ")")
        local allListedUnit, sawRealQty, sawFilledMean = true, false, false
        for i = 1, #hBars do
            if hBars[i].volUnit ~= "listed" then allListedUnit = false end
            if hBars[i].hasRealVol == true and (hBars[i].volume == 40 or hBars[i].volume == 50) then
                sawRealQty = true
            elseif hBars[i].hasRealVol == false and hBars[i].volume == 48 then
                sawFilledMean = true
            end
        end
        check(allListedUnit and sawRealQty and sawFilledMean,
            "UI-060/061: Hourly bars enforce single uniform volUnit='listed' (missing qty24 uses listed mean 48, never estDailyVol=1000)")

        -- Fold hourly -> daily with NO HIST7D: yesterday's close MUST equal last hour (15.50g), NOT first hour (12.00g)!
        local dBars = gfm.readRealDailyHistory(LOTUS_ID, u60Econ, P3_NOW, nil, hBars, false)
        check(#dBars == 2, "UI-060: Hourly-to-daily fold creates 2 daily bars (got " .. #dBars .. ")")
        check(approxEq(dBars[1].open, 12.00, 1e-4) and approxEq(dBars[1].close, 15.50, 1e-4),
            string.format("UI-060: Prior hourly-synthesized daily bar updates close to last hour (open=%.2f, close=%.2f)",
                dBars[1].open, dBars[1].close))
        check(dBars[1].hasRealVol == true and dBars[1].volUnit == "listed" and dBars[1].volume > 0,
            "UI-061: Prior hourly-synthesized daily bar aggregates uniform listed hourly volumes (vol=" .. tostring(dBars[1].volume) .. ")")

        -- Live-spot merge guards: stale spotDay < lastDay skipped; spotDay > lastDay with ts=0 skipped, ts>0 appended
        local dStale = gfm.readRealDailyHistory(LOTUS_ID, u60Econ, P3_NOW,
            { priceGold = 9.99, listed = 10, timestamp = (P3_DAY - 2) * 86400 + 3600 }, hBars, false)
        check(#dStale == 2 and approxEq(dStale[2].close, 16.00, 1e-4),
            "UI-060: Stale live spot (spotDay < lastDay) does NOT corrupt today's daily close")

        local dNoTs = gfm.readRealDailyHistory(LOTUS_ID, u60Econ, P3_NOW + 86400,
            { priceGold = 19.00, listed = 10, timestamp = 0 }, hBars, false)
        check(#dNoTs == 2,
            "UI-060: Future live spot with timestamp=0 does NOT append phantom daily bar (got #" .. #dNoTs .. ")")

        local dWithTs = gfm.readRealDailyHistory(LOTUS_ID, u60Econ, P3_NOW + 86400,
            { priceGold = 19.00, listed = 10, timestamp = P3_NOW + 86400 }, hBars, false)
        check(#dWithTs == 3 and approxEq(dWithTs[3].close, 19.00, 1e-4),
            "UI-060: Live spot with valid timestamp > 0 appends next-day bar cleanly")

        -- ahDaily newer-at preservation over older HIST24 hour on same day
        _G.MerchantMasterDB.ahDaily = _G.MerchantMasterDB.ahDaily or {}
        local prevAhD = _G.MerchantMasterDB.ahDaily[u60Econ]
        local origReadD = ns.MarketScan and ns.MarketScan.ReadDaily
        _G.MerchantMasterDB.ahDaily[u60Econ] = {
            [LOTUS_ID] = {
                { d = P3_DAY - 1, openP = 120000, minP = 120000, maxP = 175000, lastP = 175000, at = (P3_DAY - 1) * 86400 + 86390 },
            },
        }
        if ns.MarketScan then
            ns.MarketScan.ReadDaily = function(raw)
                if type(raw) == "table" then return raw end
                return origReadD and origReadD(raw) or {}
            end
        end
        local dPres = gfm.readRealDailyHistory(LOTUS_ID, u60Econ, P3_NOW, nil, hBars, false)
        if ns.MarketScan then ns.MarketScan.ReadDaily = origReadD end
        check(approxEq(dPres[1].close, 17.50, 1e-4),
            "UI-060: Newer ahDaily timestamp preserves authoritative close over earlier hourly fold (got " .. tostring(dPres[1].close) .. ")")
        _G.MerchantMasterDB.ahDaily[u60Econ] = prevAhD

        -- Qty7d hydration on real HIST7D bars
        ns.Pricing.GetItemSnapshotHist7d = function(id, ek)
            if ek == u60Econ and id == LOTUS_ID then
                return { startDay = P3_DAY - 3, prices = { [P3_DAY - 3] = 150000, [P3_DAY - 2] = 155000, [P3_DAY - 1] = 160000 } }
            end
            return origH7d and origH7d(id, ek) or nil
        end
        ns.Pricing.GetItemSnapshotQty7d = function(id, ek)
            if ek == u60Econ and id == LOTUS_ID then
                return { startDay = P3_DAY - 3, qtys = { [P3_DAY - 3] = 75, [P3_DAY - 2] = 85, [P3_DAY - 1] = 95 } }
            end
            return origQ7d and origQ7d(id, ek) or nil
        end
        local dQ7 = gfm.readRealDailyHistory(LOTUS_ID, u60Econ, P3_NOW, nil, nil, false)
        check(#dQ7 == 3 and dQ7[1].hasRealVol == true and dQ7[1].volUnit == "listed"
            and dQ7[1].volume == 75 and dQ7[2].volume == 85 and dQ7[3].volume == 95,
            "UI-061: Daily bars hydrate real listed volumes from GetItemSnapshotQty7d")

        -- UI-064-Model: Hourly-only item (18 hours all on P3_DAY, 0 HIST7D) -> rangeUnit="H", rangeCount=18, rangeHours=18, rangeDays=1, avgVol30=240
        local sameDayH24, sameDayQ24 = {}, {}
        for h = P3_DAY * 24 + 2, P3_DAY * 24 + 19 do
            sameDayH24[h] = 150000 + (h - P3_DAY * 24) * 500
            sameDayQ24[h] = 10
        end
        ns.Pricing.GetItemSnapshotHist24 = function(id, ek)
            if ek == u60Econ and id == LOTUS_ID then return { startHour = P3_DAY * 24 + 2, prices = sameDayH24 } end
            return nil
        end
        ns.Pricing.GetItemSnapshotQty24 = function(id, ek)
            if ek == u60Econ and id == LOTUS_ID then return { startHour = P3_DAY * 24 + 2, qtys = sameDayQ24 } end
            return nil
        end
        ns.Pricing.GetItemSnapshotHist7d = function() return nil end
        ns.Pricing.GetItemSnapshotQty7d = function() return nil end
        ns.IngestSnapshotData("META", u60Econ, string.format(
            "return {v=1,updatedAt=%d,source='blizzard',windowDays=1,itemCount=1,hist24Count=1,hist7dCount=0,depthCount=0,velocityCount=0}",
            P3_NOW))
        ns.IngestSnapshotData("LATEST", u60Econ, string.format(
            "%d:%s,%s,%s,%s,%s,%s", LOTUS_ID, encodeBase32(159500), encodeBase32(155000), encodeBase32(0),
            encodeBase32(10), encodeBase32(3), encodeBase32(0)))
        if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
        Model.Invalidate()
        local v1H = Model.BuildView1Snapshot("LOTUS", "24H", { econKey = u60Econ, now = P3_NOW })
        check(v1H.meta.rangeUnit == "H" and v1H.meta.rangeCount == 18 and v1H.meta.rangeHours == 18 and v1H.meta.rangeDays == 1,
            string.format("UI-064-Model: Hourly-only View1 meta exports rangeUnit=H, rangeCount=18, rangeHours=18, rangeDays=1 (got %s/%s/%s/%s)",
                tostring(v1H.meta.rangeUnit), tostring(v1H.meta.rangeCount), tostring(v1H.meta.rangeHours), tostring(v1H.meta.rangeDays)))
        check(v1H.summary.rangeUnit == "H" and v1H.summary.rangeCount == 18 and v1H.summary.rangeHours == 18 and v1H.summary.rangeDays == 1,
            "UI-064-Model: Hourly-only View1 summary mirrors rangeUnit/rangeCount/rangeHours/rangeDays")
        check(v1H.summary.avgVol30 == 240,
            "UI-064-Model: Hourly-only View1 scales avgVol30 by 24x (10/hr -> 240/day; got " .. tostring(v1H.summary.avgVol30) .. ")")

        ns.Pricing.GetItemSnapshotHist24 = origH24
        ns.Pricing.GetItemSnapshotQty24 = origQ24
        ns.Pricing.GetItemSnapshotHist7d = origH7d
        ns.Pricing.GetItemSnapshotQty7d = origQ7d
    end

    -- 11c. UI-062: No double-count in scanRealmSnapshotSectors when liveAt <= snapAt or mixed keys,
    --      priceMode=="live_ah" snapshot bypass, and <40-item live realm dataMode=="live" + liveFlagshipCount
    do
        local u62Econ = "P3Small-Alliance"
        hostEnv.setFixtureNow(P3_NOW)
        if ns.snapshotRaw then ns.snapshotRaw[u62Econ] = nil end
        if ns.snapshotParsed then ns.snapshotParsed[u62Econ] = nil end

        local latestP = {}
        local smallIds = { LOTUS_ID, 13463, 13464, 13465, 13466, 13467, 14344, 16203, 12359, 14047 }
        for _, id in ipairs(smallIds) do
            latestP[#latestP + 1] = string.format("%d:%s,%s,%s,%s,%s,%s",
                id, encodeBase32(100000), encodeBase32(100000), encodeBase32(100000),
                encodeBase32(25), encodeBase32(4), encodeBase32(0))
        end
        ns.IngestSnapshotData("META", u62Econ, string.format(
            "return {v=1,updatedAt=%d,source='blizzard',windowDays=1,itemCount=%d,hist24Count=0,hist7dCount=0,depthCount=0,velocityCount=0}",
            P3_NOW, #smallIds))
        ns.IngestSnapshotData("LATEST", u62Econ, table.concat(latestP, ";"))

        local prevLive62 = _G.MerchantMasterDB.ahPrices[u62Econ]
        -- Older liveBank (liveAt < snapAt) containing overlapping numeric + string keys -> MUST NOT double-count!
        _G.MerchantMasterDB.ahPrices[u62Econ] = {
            _scannedAt = P3_NOW - 600,
            [LOTUS_ID] = { price = 100000, qty = 25, at = P3_NOW - 600 },
            [tostring(LOTUS_ID)] = { price = 100000, qty = 25, at = P3_NOW - 600 },
            ["13463"] = { price = 100000, qty = 25, at = P3_NOW - 600 },
            [13464] = { price = 100000, qty = 25, at = P3_NOW - 600 },
        }
        if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
        Model.Invalidate()

        local u62 = gfm.getUniverse(u62Econ, P3_NOW)
        check(u62.realmStats.totalTracked == 10,
            "UI-062: scanRealmSnapshotSectors deduplicates overlapping snapshot + liveBank numeric/string keys (got "
            .. tostring(u62.realmStats.totalTracked) .. ", expected 10)")
        check(u62.dataMode == "live" and u62.liveFlagshipCount >= 1 and u62.liveFlagshipCount <= 10,
            string.format("UI-062: <40-item live realm keeps dataMode='live' and exports liveFlagshipCount=%s",
                tostring(u62.liveFlagshipCount)))

        -- priceMode == "live_ah" bypasses snapshot items completely
        local origModeFn = ns.GetEffectivePriceSource
        ns.GetEffectivePriceSource = function() return "live_ah" end
        Model.Invalidate()
        local u62LiveOnly = gfm.getUniverse(u62Econ, P3_NOW)
        ns.GetEffectivePriceSource = origModeFn
        check(u62LiveOnly.realmStats.totalTracked == 3,
            "UI-062: priceMode=='live_ah' bypasses snapshot items and counts only deduplicated liveBank items (got "
            .. tostring(u62LiveOnly.realmStats.totalTracked) .. ", expected 3)")

        _G.MerchantMasterDB.ahPrices[u62Econ] = prevLive62
    end

    -- 11d. UI-063: Winsorized basket/sector returns, RRG real-grid missing-ticker omission,
    --      Correlation active-series filtering & corr.tickers preservation (Guardrail #5)
    do
        local u63Econ = "P3Math-Horde"
        hostEnv.setFixtureNow(P3_NOW)
        if ns.snapshotRaw then ns.snapshotRaw[u63Econ] = nil end
        if ns.snapshotParsed then ns.snapshotParsed[u63Econ] = nil end

        -- Seed 22+ flagships with 8-day HIST7D so buildSharedTimeGrid activates useReal=true (>=17),
        -- give LOTUS (#13468) a +500% single-day spike (10g -> 60g) while DRMF stays flat at 10g,
        -- and deliberately OMIT PARM (present in BOTH RRG_KEY_TICKERS and CORR_TICKERS!) from history.
        local allFlags = Model.GetFlagships({ econKey = SEED_ECON, now = SEED_NOW })
        local l63, h763 = {}, {}
        local seededCount = 0
        for idx, fl in ipairs(allFlags) do
            if fl.sym ~= "PARM" and seededCount < 24 then
                seededCount = seededCount + 1
                local h7
                if fl.itemID == LOTUS_ID then
                    h7 = { 100000, 100000, 100000, 100000, 100000, 100000, 100000, 600000 }
                elseif fl.sym == "DRMF" then
                    h7 = { 100000, 100000, 100000, 100000, 100000, 100000, 100000, 100000 }
                else
                    local base = 50000 + (idx % 7) * 10000
                    h7 = {}
                    for d = 1, 8 do
                        h7[d] = base + d * (400 + (idx % 5) * 150) * (((d + idx) % 2 == 0) and 1 or -1)
                    end
                end
                local lastC = h7[8]
                l63[#l63 + 1] = string.format("%d:%s,%s,%s,%s,%s,%s",
                    fl.itemID, encodeBase32(lastC), encodeBase32(h7[4]), encodeBase32(h7[4]),
                    encodeBase32(30), encodeBase32(5), encodeBase32(0))
                h763[#h763 + 1] = tostring(fl.itemID) .. ":" .. encodeSeriesB32(P3_DAY - 7, h7)
            end
        end
        ns.IngestSnapshotData("META", u63Econ, string.format(
            "return {v=1,updatedAt=%d,source='blizzard',windowDays=8,itemCount=%d,hist24Count=0,hist7dCount=%d,depthCount=0,velocityCount=0}",
            P3_NOW, #l63, #h763))
        ns.IngestSnapshotData("LATEST", u63Econ, table.concat(l63, ";"))
        ns.IngestSnapshotData("HIST7D", u63Econ, table.concat(h763, ";"))
        if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
        Model.Invalidate()

        local v1M = Model.BuildView1Snapshot("LOTUS", "7D", { econKey = u63Econ, now = P3_NOW })
        local herbIdx = nil
        for _, ic in ipairs(v1M.indices or {}) do
            if ic.sym == "HERB-20" then herbIdx = ic; break end
        end
        check(herbIdx ~= nil and herbIdx.changePct <= 35.1,
            "UI-063: HERB-20 basket winsorizes +500% single-constituent daily spike to <= 35% (got "
            .. tostring(herbIdx and herbIdx.changePct) .. "%)")

        local v2M = Model.BuildView2Snapshot("7D", true, { econKey = u63Econ, now = P3_NOW, corrMode = "items" })
        -- RRG with showTickers=true on real grid MUST omit unseeded PARM (while keeping seeded LOTUS)
        local sawParmRRG, sawLotusRRG = false, false
        for _, ent in ipairs((v2M.rrg and v2M.rrg.entities) or {}) do
            if ent.kind == "ticker" and ent.id == "PARM" then sawParmRRG = true end
            if ent.kind == "ticker" and ent.id == "LOTUS" then sawLotusRRG = true end
        end
        check(sawLotusRRG and (not sawParmRRG),
            "UI-063: RRG keeps seeded LOTUS and omits unseeded PARM when useReal==true (never falls back to prices65)")

        -- Correlation items mode preserves corr.tickers (Guardrail #5) and excludes unseeded PARM
        local cItems = v2M.correlation
        check(type(cItems) == "table" and type(cItems.tickers) == "table" and #cItems.tickers >= 2 and #cItems.tickers <= 7,
            "UI-063 / Guardrail #5: Correlation items mode preserves corr.tickers with active-history tickers only (got #"
            .. tostring(cItems and cItems.tickers and #cItems.tickers) .. ")")
        for _, tk in ipairs(cItems.tickers or {}) do
            check(tk ~= "PARM", "UI-063: Unseeded ticker PARM excluded from real-grid items correlation matrix")
        end
        for _, sp in ipairs(cItems.clusterSplits or {}) do
            check(sp >= 1 and sp < #cItems.tickers,
                "UI-063: Remapped clusterSplits stay strictly within 1..(#tickers-1)")
        end
    end

    -- 11e. UI-077: Empty / short-series stale-element clearing across all 7 chart panes
    do
        local host77 = CreateFrame("Frame", nil, UIParent)
        host77:SetSize(780, 320)

        local sampleBars = {}
        local sampleRsi, sampleSig, sampleMacd, sampleHist = {}, {}, {}, {}
        for i = 1, 15 do
            local base = 10.0 + i * 0.1
            sampleBars[i] = {
                open = base, high = base + 0.2, low = base - 0.15, close = base + 0.08,
                volume = 50 + i * 3, date = string.format("D%02d", i), axisLabel = string.format("D%02d", i),
            }
            sampleRsi[i] = 45 + i
            sampleSig[i] = 0.05 * i
            sampleMacd[i] = 0.06 * i
            sampleHist[i] = 0.01 * i
        end

        -- 1. CandlestickPane
        local cPane = Charts.CreateCandlestickPane(host77)
        cPane:SetSize(780, 260)
        cPane:Render({ bars = sampleBars, overlays = {}, activePivots = { classic = { P = 10.8, R1 = 11.4, S1 = 10.2 } } }, { showXAxis = true })
        check(cPane._bodies[1]:IsShown() and cPane._hitCols[1]:IsShown() and cPane._lastPill:IsShown(),
            "UI-077: CandlestickPane populates bodies, hitCols, and lastPill on n=15")
        cPane:Render({ bars = { sampleBars[1] } })
        check(not cPane._bodies[1]:IsShown() and not cPane._hitCols[1]:IsShown()
            and not cPane._lastPill:IsShown() and not cPane._axisBg:IsShown() and not cPane._xLabels[1]:IsShown(),
            "UI-077: CandlestickPane hides all stale bodies, hitCols, pills, axis, and labels on n<2")

        -- 2. VolumePane
        local vPane = Charts.CreateVolumePane(host77)
        vPane:SetSize(780, 74)
        vPane:Render({ bars = sampleBars, volMa20 = { 50, 52, 54, 56, 58, 60, 62, 64, 66, 68, 70, 72, 74, 76, 78 }, rvol = 2.75 })
        check(vPane._bars[1]:IsShown() and vPane._pill:IsShown(), "UI-077: VolumePane populates bars and pill")
        check(tostring(vPane._legend:GetText() or ""):find("RVOL 2.75x", 1, true) ~= nil,
            "UI-080: VolumePane renders caller-supplied finite data.rvol (got '" .. tostring(vPane._legend:GetText()) .. "')")
        vPane:Render({ bars = {} })
        check(not vPane._bars[1]:IsShown() and not vPane._pill:IsShown() and vPane._legend:GetText() == "",
            "UI-077: VolumePane clears stale bars, pill, and legend on empty bars")

        -- 3. OscillatorPane
        local oPane = Charts.CreateOscillatorPane(host77, { loBand = 30, hiBand = 70 })
        oPane:SetSize(780, 50)
        local lowRsi = {}
        for i = 1, 15 do lowRsi[i] = (i == 15) and 0 or 50 end
        oPane:Render({ primary = lowRsi, secondary = sampleRsi })
        check(oPane._pill:IsShown() and oPane._line1[1]:IsShown(), "UI-077: OscillatorPane populates line and pill")
        local oPillPt = oPane._pill._points and oPane._pill._points[1]
        check(oPillPt ~= nil and (oPillPt[5] or 0) >= 13,
            "UI-080: OscillatorPane clamps extreme low yLast pill to >= plotB + 8 (got y=" .. tostring(oPillPt and oPillPt[5]) .. ")")
        oPane:Render({ primary = { 50 } })
        check(not oPane._pill:IsShown() and not oPane._line1[1]:IsShown() and not oPane._bandShade:IsShown(),
            "UI-077: OscillatorPane clears stale lines, band shade, and pill on n<2")

        -- 4. MacdPane
        local mPane = Charts.CreateMacdPane(host77)
        mPane:SetSize(780, 90)
        mPane:Render({ macd = sampleMacd, signal = sampleSig, hist = sampleHist })
        check(mPane._histBars[1]:IsShown() and mPane._pill:IsShown(), "UI-077: MacdPane populates histBars and pill")
        mPane:Render({ macd = {} })
        check(not mPane._histBars[1]:IsShown() and not mPane._pill:IsShown() and not mPane._zeroLine:IsShown(),
            "UI-077: MacdPane clears stale bars, zero line, and pill on empty data")

        -- 5. RRGPane
        local rPane = Charts.CreateRRGPane(host77)
        rPane:SetSize(460, 320)
        rPane:Render({
            minX = 88, maxX = 112, minY = 88, maxY = 112,
            entities = {
                { id = "HERB", label = "Herbs", kind = "sector", pts = { { x = 96, y = 98 }, { x = 104, y = 106 } } },
            },
        })
        check(rPane._axisX:IsShown() and rPane._qLabels[1]:IsShown() and rPane._entities[1].head:IsShown(),
            "UI-077: RRGPane populates axis, quadrant labels, and entity head")
        -- UI-080: Wide RRG span (88..112) uses step 4 anchored on 100 and displays all 7 ticks (88..112) without truncation!
        local rrgXTicks = {}
        for i = 1, #rPane._xLabels do
            if rPane._xLabels[i]:IsShown() then rrgXTicks[#rrgXTicks + 1] = rPane._xLabels[i]:GetText() end
        end
        check(#rrgXTicks == 7 and rrgXTicks[1] == "88" and rrgXTicks[4] == "100" and rrgXTicks[7] == "112",
            "UI-080: RRGPane wide span 88..112 renders 7 ticks step=4 anchored on 100 (got " .. table.concat(rrgXTicks, ",") .. ")")
        rPane:Render({ entities = {} })
        check(not rPane._axisX:IsShown() and not rPane._qLabels[1]:IsShown() and not rPane._entities[1].head:IsShown(),
            "UI-077: RRGPane clears stale axes, quadrant labels, and entities on empty data")

        -- 6. TreemapPane
        local tPane = Charts.CreateTreemapPane(host77)
        tPane:SetSize(520, 260)
        tPane:Render({
            sectors = {
                { name = "Herbs", short = "HERB", x = 0, y = 0, w = 1, h = 1, wChg = 2.5,
                  tiles = { { sym = "LOTUS", name = "Black Lotus", x = 0, y = 0, w = 1, h = 1, chg1d = 2.5, last = 12.5, turnover24h = 2000 } } },
            },
        })
        check(tPane._secBoxes[1].frame:IsShown() and tPane._tiles[1]:IsShown(), "UI-077: TreemapPane populates secBox and tile")
        tPane:Render({ sectors = {} })
        check(not tPane._secBoxes[1].frame:IsShown() and not tPane._tiles[1]:IsShown(),
            "UI-077: TreemapPane clears stale sector boxes and tiles on empty sectors")

        -- 7. CorrelationMatrix + UI-080 4 dividers (8 lines) & >= n split guard
        local cmPane = Charts.CreateCorrelationMatrix(host77)
        cmPane:SetSize(460, 240)
        local t8, m8 = {}, {}
        for i = 1, 8 do
            t8[i] = "T" .. i
            m8[i] = {}
            for j = 1, 8 do m8[i][j] = (i == j) and 1.0 or 0.25 end
        end
        cmPane:Render({ tickers = t8, matrix = m8, clusterSplits = { 2, 4, 6, 7, 8 } })
        check(cmPane._cells[1]:IsShown() and cmPane._divLines[8]:IsShown(),
            "UI-080: CorrelationMatrix renders all 4 cluster dividers (8 lines) and ignores split >= n")
        cmPane:Render({ tickers = { "T1" }, matrix = { { 1 } } })
        check(not cmPane._cells[1]:IsShown() and not cmPane._divLines[1]:IsShown() and not cmPane._colLabels[1]:IsShown(),
            "UI-077: CorrelationMatrix clears stale cells, dividers, and labels on n<2")
    end

    -- 11f. UI-078 + UI-079-Charts + UI-080 (Candlestick sub-0.25g 4-dec, pivot clipping, sma20 Y-bounds,
    --      ema50 sky color, xTickIndices, n=15 vStep, crosshair Y/X pills, Sparkline flat center, DepthPane single-tier & narrow)
    do
        local host78 = CreateFrame("Frame", nil, UIParent)
        host78:SetSize(780, 260)
        local cp = Charts.CreateCandlestickPane(host78)
        cp:SetSize(780, 260)

        -- Sub-0.25g bars (0.0080g..0.0120g) + out-of-range stepped pivot + sma20/ema50 check
        local microBars, microSma20, microEma50 = {}, {}, {}
        for i = 1, 15 do
            local px = 0.0080 + (i - 1) * (0.0040 / 14)
            microBars[i] = {
                open = px, high = px + 0.0004, low = px - 0.0003, close = px + 0.0002,
                volume = 100, date = string.format("H%02d", i), axisLabel = string.format("H%02d", i),
            }
            microSma20[i] = (i == 10) and 0.0180 or px -- pushes upper bound above bar highs!
            microEma50[i] = px + 0.0001
        end
        cp:Render({
            bars = microBars,
            overlays = { sma20 = microSma20, ema50 = microEma50 },
            visible = { sma20 = true, ema9 = false, ema21 = false, ema50 = true, bb = false, pivots = true },
            activePivots = { classic = { P = 0.0100, R1 = 0.0115, S1 = 0.0085 } },
            steppedPivots = {
                { startIdx = 1, endIdx = 7, active = false, classic = { P = 999.0, R1 = 1000.0, S1 = -50.0 } },
                { startIdx = 8, endIdx = 15, active = true, classic = { P = 0.0100, R1 = 0.0115, S1 = 0.0085 } },
            },
        }, { showXAxis = false, priceSuffix = "g" })

        local st = cp._renderState
        check(st.pMin >= 0, "UI-078: Sub-0.25g CandlestickPane clamps pMin >= 0 (got " .. tostring(st.pMin) .. ")")
        check(st.pMin + st.pSpan >= 0.0180,
            "UI-078: CandlestickPane includes enabled sma20 overlay in Y-axis bounds (max=" .. tostring(st.pMin + st.pSpan) .. ")")
        check(st.priceDec == 4 and tostring(cp._lastPillPrice:GetText() or ""):match("^0%.0122g$") ~= nil,
            "UI-078: Sub-0.25g LAST pill uses 4-decimal formatting (got '" .. tostring(cp._lastPillPrice:GetText()) .. "')")
        check(tostring(cp._swingHi.pill._txt:GetText() or ""):match("^H 0%.0124g$") ~= nil,
            "UI-078: Sub-0.25g swing callout uses 4-decimal formatting (got '" .. tostring(cp._swingHi.pill._txt:GetText()) .. "')")
        -- Check that out-of-range historical stepped pivot rays (999g / -50g) did NOT plot outside [plotB, plotT]
        for li = 1, #cp._pivLines do
            local ln = cp._pivLines[li]
            if ln:IsShown() and ln._startPoint and ln._endPoint then
                local sy = ln._startPoint[4] or 0
                local ey = ln._endPoint[4] or 0
                check(sy >= st.plotB - 0.5 and sy <= st.plotT + 0.5 and ey >= st.plotB - 0.5 and ey <= st.plotT + 0.5,
                    "UI-078: Stepped pivot ray stays clipped inside [plotB, plotT]")
            end
        end
        -- Check pDefs[4] uses sky color (not cobalt) when ema21==false & ema50==true
        local ov4Col = cp._polyDefs and cp._polyDefs[4] and cp._polyDefs[4].col
        check(ov4Col ~= nil and ov4Col[1] > 0.20 and ov4Col[2] > 0.70,
            "UI-078: CandlestickPane pDefs[4] uses sky color when ema21=false and ema50=true")

        -- UI-079-Charts: Crosshair Y pill uses 4 decimals + priceSuffix, and X pill hides when showXAxis == false
        cp._hitCols[1]:GetScript("OnEnter")(cp._hitCols[1])
        check(cp._crossYPill:IsShown() and cp._crossYPill._txt:GetText() == "0.0082g",
            "UI-079-Charts: Crosshair Y pill formats sub-0.25g with 4 decimals + priceSuffix (got '"
            .. tostring(cp._crossYPill._txt:GetText()) .. "')")
        check(not cp._crossXPill:IsShown(),
            "UI-079-Charts: Crosshair X pill stays hidden when opts.showXAxis == false")
        cp._hitCols[1]:GetScript("OnLeave")(cp._hitCols[1])

        -- UI-079-Charts: n=15 fallback uses ceil(15/8)=2 (8 ticks spanning 1..15) AND explicit opts.xTickIndices
        cp:Render({ bars = microBars, overlays = {} }, { showXAxis = true })
        local autoLbls = {}
        for i = 1, #cp._xLabels do
            if cp._xLabels[i]:IsShown() then autoLbls[#autoLbls + 1] = cp._xLabels[i]:GetText() end
        end
        check(#autoLbls == 8 and autoLbls[1] == "H01" and autoLbls[8] == "H15",
            "UI-079-Charts: n=15 default X-ticks use ceil(15/8)=2 -> 8 labels H01..H15 (got " .. table.concat(autoLbls, ",") .. ")")

        cp:Render({ bars = microBars, overlays = {} }, { showXAxis = true, xTickIndices = { 1, 5, 10, 15 } })
        local customLbls = {}
        for i = 1, #cp._xLabels do
            if cp._xLabels[i]:IsShown() then customLbls[#customLbls + 1] = cp._xLabels[i]:GetText() end
        end
        check(#customLbls == 4 and customLbls[1] == "H01" and customLbls[2] == "H05"
            and customLbls[3] == "H10" and customLbls[4] == "H15",
            "UI-079-Charts: Explicit opts.xTickIndices renders exact requested ticks (got " .. table.concat(customLbls, ",") .. ")")

        -- UI-080: Flat sparkline centers vertically at padY + plotH * 0.5
        local sp = Charts.CreateSparkline(host78)
        sp:SetSize(100, 40)
        sp:Render({ 10, 10, 10, 10 })
        local dotPt = sp._dot._points and sp._dot._points[1]
        check(dotPt ~= nil and approxEq(dotPt[5], 20.0, 0.5),
            "UI-080: Flat Sparkline centers vertically at padY + plotH*0.5 = 20.0 (got " .. tostring(dotPt and dotPt[5]) .. ")")

        -- UI-080: DepthPane single-tier mktX offset, narrow _lblTiers auto-hide, and explicit t.isBelowMkt==false
        local dp1 = Charts.CreateDepthPane(host78)
        dp1:SetSize(320, 74)
        dp1:Render({ marketAvg7d = 10.0, asks = { { px = 10.0, qty = 20 } } })
        local d1Pt = dp1._avgDashes[1]._startPoint
        local d1X = d1Pt and d1Pt[3] or 0
        -- plotL=6, plotW=308 -> bar center = 160, barW1 = 54 -> bar right edge = 187 -> mktX = 191!
        check(d1X >= 189 and dp1._lblTiers:IsShown(),
            "UI-080: Single-tier DepthPane offsets 7D AVG line past bar 1 right edge and shows _lblTiers at 320px (x=" .. tostring(d1X) .. ")")
        dp1:SetSize(240, 74)
        dp1:Render({ marketAvg7d = 10.0, asks = { { px = 10.0, qty = 20 } } })
        check(not dp1._lblTiers:IsShown(),
            "UI-080: Narrow DepthPane (240px < 280px) auto-hides _lblTiers to prevent overlap")
        dp1:SetSize(320, 74)
        dp1:Render({ marketAvg7d = 20.0, asks = { { px = 15.0, qty = 20, isBelowMkt = false } } })
        local rCol = dp1._lblCumAsk._textColor
        check(rCol ~= nil and rCol[1] > 0.80 and (rCol[2] or 1) < 0.45,
            "UI-080: DepthPane preserves explicit t.isBelowMkt=false (renders downTv coral, not amber/teal)")
    end

    -- Phase 5 Regression Suite: UI-105, UI-106, UI-107
    do
        -- UI-105: _searchBox OnEditFocusLost dismisses _searchDD
        gfView:SetView("view1")
        gfView:Layout(1180, 740)
        gfView:Render(false)
        local focusGained = gfView._searchBox:GetScript("OnEditFocusGained")
        local focusLost = gfView._searchBox:GetScript("OnEditFocusLost")
        check(type(focusLost) == "function", "UI-105: _searchBox registers OnEditFocusLost script")
        if focusGained then focusGained(gfView._searchBox) end
        check(gfView._searchDD:IsShown(), "UI-105: _searchDD opens on OnEditFocusGained")
        local origAfter = _G.C_Timer and _G.C_Timer.After
        if _G.C_Timer then _G.C_Timer.After = function(_, fn) fn() end end
        focusLost(gfView._searchBox)
        if _G.C_Timer then _G.C_Timer.After = origAfter end
        check(not gfView._searchDD:IsShown(), "UI-105: OnEditFocusLost hides _searchDD when not moused over")

        -- UI-105: Compact header below w=718 in Deep Dive prevents _searchWrap overlap onto _statusPill
        gfView:OpenDeepDive("TITAN", "view1")
        gfView:Layout(660, 560)
        local swPt = gfView._searchWrap._points and gfView._searchWrap._points[1]
        local swLeft = (swPt and swPt[4]) or 0
        local swRight = swLeft + (gfView._searchWrap:GetWidth() or 0)
        local statusLeft = 660 - (10 + 64 + 6 + (gfView._statusPill:GetWidth() or 132) + 10)
        check(gfView._brandBadge:GetWidth() <= 60 and gfView._segTrack:GetWidth() <= 160 and swRight <= statusLeft + 1,
            string.format("UI-105: Deep Dive w=660 compacts header without overlap (badge=%d, seg=%d, swRight=%d, statusLeft=%d)",
                gfView._brandBadge:GetWidth() or 0, gfView._segTrack:GetWidth() or 0, swRight, statusLeft))

        -- UI-105: Clearing search syncs app.ui.searchBox
        if app.ui and app.ui.searchBox and app.ui.searchBox.SetText then
            app.ui.searchBox:SetText("Black Lotus")
            gfView:ApplyExternalSearch("", false)
            check((app.ui.searchBox:GetText() or "") == "", "UI-105: ApplyExternalSearch('') clears app.ui.searchBox")
        end

        -- UI-105: Treemap tile _sub/_name SetWordWrap(false) and LEFT(+3)/RIGHT(-3) anchors
        local tmHost = CreateFrame("Frame", nil, _G.UIParent)
        tmHost:SetSize(480, 320)
        local tm = Charts.CreateTreemapPane(tmHost)
        tm:SetSize(480, 320)
        tm:Render({
            sectors = {
                { id = "CONS", name = "Consumables", x = 0, y = 0, w = 1, h = 1, wChg = 2.5, tiles = {
                    { sym = "LOTUS", name = "Black Lotus", x = 0, y = 0, w = 1, h = 1, chg = 3.2, pct = 3.2, last = 120, turnover24h = 54000 },
                } },
            },
        })
        local tile1 = tm._tiles[1]
        local subHasL, subHasR, nmHasL, nmHasR = false, false, false, false
        for _, p in ipairs(tile1._sub._points or {}) do
            if p[1] == "LEFT" and p[4] == 3 then subHasL = true end
            if p[1] == "RIGHT" and p[4] == -3 then subHasR = true end
        end
        for _, p in ipairs(tile1._name._points or {}) do
            if p[1] == "LEFT" and p[4] == 3 then nmHasL = true end
            if p[1] == "RIGHT" and p[4] == -3 then nmHasR = true end
        end
        check(subHasL and subHasR and nmHasL and nmHasR,
            "UI-105: Treemap tile _sub and _name have LEFT (+3) and RIGHT (-3) horizontal clamp anchors")

        -- UI-106: View 1 compact chart height never overflows card stageH
        gfView:BackFromDeepDive()
        gfView:SetView("view1")
        local v1 = gfView._views.view1
        v1._volCollapsed = false; v1._rsiCollapsed = false; v1._macdCollapsed = false
        v1:Layout(1020, 480)
        local cc1 = v1._chartCard
        local cCardH = cc1:GetHeight() or 0
        local stageBudget = math.max(80, cCardH - 29 - 18 - 2)
        local sumPaneH = (cc1._candlePane:GetHeight() or 0) + (cc1._volPane:GetHeight() or 0)
            + (cc1._rsiPane:GetHeight() or 0) + (cc1._macdPane:GetHeight() or 0)
        check(sumPaneH <= stageBudget + 1,
            string.format("UI-106: View1 compact chart panes fit within stageH (sum=%d <= stage=%d)", sumPaneH, stageBudget))

        -- UI-106: Deep Dive compact stackH budgets sub-panes strictly within stackH
        gfView:OpenDeepDive("TITAN", "view1")
        local dd = gfView._views.deepdive
        dd._vis.rsi = true; dd._vis.stoch = true; dd._vis.macd = true
        dd:Layout(920, 460)
        dd:Render()
        local ddStackH = dd._chartStackH or 0
        local ddSum = (dd._paneHeights[1] or 0) + (dd._paneHeights[2] or 0) + (dd._paneHeights[3] or 0)
            + (dd._paneHeights[4] or 0) + (dd._paneHeights[5] or 0)
        check(ddSum <= ddStackH + 1,
            string.format("UI-106: DeepDive compact chart panes fit within stackH (sum=%d <= stackH=%d)", ddSum, ddStackH))

        -- UI-107: Deep Dive root has OnSizeChanged handler
        local ddOnSize = dd.frame:GetScript("OnSizeChanged")
        check(type(ddOnSize) == "function", "UI-107: DeepDive root registers OnSizeChanged")
        ddOnSize(dd.frame, 1080, 620)
        check(dd._w == 1080 and dd._h == 620, "UI-107: DeepDive OnSizeChanged triggers Layout on >=1px resize")

        -- UI-107: Deep Dive _obAskRows[1..10] have OnEnter/OnLeave tier tooltips
        local obRow1 = dd._obAskRows[1]
        check(type(obRow1:GetScript("OnEnter")) == "function" and type(obRow1:GetScript("OnLeave")) == "function",
            "UI-107: DeepDive _obAskRows[1] has pooled OnEnter/OnLeave handlers")
        if obRow1:IsShown() then
            check(type(obRow1._tipTitle) == "string" and obRow1._tipTitle:find("Ask Tier #1", 1, true) ~= nil,
                "UI-107: DeepDive _obAskRows[1] populates tier tooltip title on render")
        end

        -- UI-107: Deep Dive active custom chip _primChips[6] renders first and stays visible at narrow width
        local prevDdSnap = dd._snap
        if prevDdSnap and prevDdSnap.security then
            local origSym = prevDdSnap.security.sym
            local origName = prevDdSnap.security.name
            prevDdSnap.security.sym = "MONG"
            prevDdSnap.security.name = "Elixir of the Mongoose"
            dd:Layout(700, 560)
            dd:Render(prevDdSnap)
            local dynChip = dd._primChips[6]
            local dynPt = dynChip and dynChip._points and dynChip._points[1]
            check(dynChip ~= nil and dynChip._hasDynamic and dynChip:IsShown() and (dynPt and dynPt[4] == 8),
                string.format("UI-107: DeepDive active custom _primChips[6] renders first at x=8 and stays visible at w=700 (hasDyn=%s, shown=%s, x=%s)",
                    tostring(dynChip and dynChip._hasDynamic), tostring(dynChip and dynChip:IsShown()), tostring(dynPt and dynPt[4])))
            prevDdSnap.security.sym = origSym
            prevDdSnap.security.name = origName
            dd:Render(prevDdSnap)
        end

        -- UI-107: View 1 spot_only disables/dims RSI & MACD toggle buttons
        gfView:BackFromDeepDive()
        gfView:SetView("view1")
        local v1Spot = gfView._views.view1
        local prevSnap = v1Spot._snapshot
        v1Spot._snapshot = {
            security = { sym = "SPOT", name = "Spot Item", dataMode = "spot_only", last = 10 },
            chart = { bars = { { o = 10, h = 10, l = 10, c = 10, v = 0 } } },
            meta = { tf = "1H", tfLabel = "1H" },
        }
        v1Spot:Layout(1180, 740)
        v1Spot._isSpotOnly = true
        -- Trigger renderChart via spot_only button state check
        local rsiBtn1 = v1Spot._chartCard._rsiToggleBtn
        local macdBtn1 = v1Spot._chartCard._macdToggleBtn
        v1Spot:Layout(1180, 740)
        check((rsiBtn1:GetAlpha() or 1) < 0.6 and (macdBtn1:GetAlpha() or 1) < 0.6,
            "UI-107: View1 spot_only dims/disables _rsiToggleBtn and _macdToggleBtn")
        v1Spot._isSpotOnly = false
        v1Spot._snapshot = prevSnap

        -- UI-107: View 2 sortColEnter notes daily RSI fallback & correlation count derives from #corr.tickers
        gfView:SetView("view2")
        gfView:Layout(1240, 740)
        gfView:Render(false)
        local v2 = gfView._views.view2
        local v2Corr = v2._snap and v2._snap.correlation
        if v2Corr then
            local origTickers = v2Corr.tickers
            v2Corr.tickers = { "CONS", "HERB", "ORES", "ENCH", "ELEM" }
            v2:Render()
            local ttlTxt = v2.corrPanel._titleFs:GetText() or ""
            local subTxt = v2.corrPanel._subFs:GetText() or ""
            check(ttlTxt:find("5x5", 1, true) ~= nil and subTxt:find("5 Sectors", 1, true) ~= nil,
                string.format("UI-107: View2 correlation title/subtitle derives count from #corr.tickers (ttl='%s', sub='%s')", ttlTxt, subTxt))
            v2Corr.tickers = origTickers
            v2:Render()
        end
    end
end

-- Clean up snapshots and leave host in clean default View 1 state
hostEnv.clearSyntheticSnapshots()
Model.Invalidate()
gfView:SetView("view1")
app.setTab("dashboard")

print(string.format("Goblin Finance suite: PASS (%d assertions | bytecode locals/upvalues: %s)",
    hostEnv.assertions(), table.concat(bcSummary, ", ")))
