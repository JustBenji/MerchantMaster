-- Comprehensive Verification Suite for Goblin Finance Top 20 (Pure ASCII Lua 5.1)
-- Covers:
--   1. Pure ASCII, zero OnUpdate, zero '|cff...||r' escapes, and Lua 5.1 bytecode caps (locals<=150, upvalues<=40)
--   2. Buy Top 20 exclusions (Weapons/Armor/Recipes/BoP/Writs/Vendor>=90%/ABOVE 50g CAP/5% FEE TRAP + multi-flag bypass/
--      single-unit Ask #1 bait/unlisted qty==0/missing-velocity observedZero + obsHours<3/7D anti-spike 1.30x cap)
--   3. Buy Top 20 positive edges & scoring (real-depth FLIP w/ 24h cap & deposit deduction, < MATS non-CD craft floor,
--      Transmute & CD recipe exclusion, Catalyst dip, Vendor floor, deterministic sort, anchored fallback, tipLines)
--   4. Live SnapshotData.lua cold (<100ms) & warm (<2ms) benchmark (skipped gracefully if external file absent)
--   5. Sell Top 20 inventory aggregation (bags+bank+mail+inTransit+ah), per-char boundBags/boundBank subtraction
--      (ID-keyed LedgerDB & name-keyed fallback), gear/guild/BoP/Quest/unlisted/vendor-loss exclusions
--   6. Sell Top 20 GAK fairness (uncosted farmed vs verified manual/ledger, manualGAK==0 without 0/0, underwater hold,
--      AT NPC CAP override, pre-LAUNCH/DMF dipped consumable held out with zero HOLD filler in sellRows, empty states,
--      cache invalidation via StockPortfolioModel._mutationRev & Inventory.version)
--   7. UI & Shell integration (View 1 | View 2 | Top 20 switcher, db.goblinFinanceView persistence, slash /mm gf top20
--      & MerchantMasterAPI, Buy/Sell row click -> Deep Dive with '<- Top 20' back button, all 6+6 column sorts asc/desc
--      & reset without boolean and/or crashes, <1140 narrow toggle vs >=1140 dual cards fit, zero redraw/hover allocations,
--      Hide() tooltip cleanup, zero runtime OnUpdate)

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local addonDir = hostEnv.addonDir

local assertions = 0
local function check(cond, msg)
    assertions = assertions + 1
    if not cond then
        error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
    end
end

local function approxEq(a, b, tol)
    if type(a) ~= "number" or type(b) ~= "number" then return false end
    return math.abs(a - b) <= (tol or 1e-4)
end

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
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

local function findRowByID(rows, id)
    if type(rows) ~= "table" then return nil end
    for i = 1, #rows do
        if rows[i] and rows[i].itemID == id then
            return rows[i], i
        end
    end
    return nil
end

local function mkFlatSeries(startKey, count, val)
    local p = { encodeBase32(startKey) }
    for _ = 1, count do
        p[#p + 1] = encodeBase32(val)
    end
    return table.concat(p, ",")
end

local function mkDailySeries(startDay, vals)
    local p = { encodeBase32(startDay) }
    for i = 1, #vals do
        p[#p + 1] = encodeBase32(vals[i])
    end
    return table.concat(p, ",")
end

local function mkSteadyH24(spotC)
    -- Flat neutral 1H profile at spotC (NEUTRAL: never SELL and never accidental TECH BUY)
    local out = {}
    for h = 1, 24 do
        out[h] = spotC
    end
    return out
end

local function mkBullishH24(spotC)
    -- Clean constructive 1H uptrend with brief mid-pullback (BUY / STRONG BUY with RSI < 70)
    local mults = {
        0.92, 0.93, 0.92, 0.94, 0.93, 0.95, 0.94, 0.96,
        0.95, 0.96, 0.95, 0.97, 0.96, 0.98, 0.97, 0.98,
        0.97, 0.985, 0.975, 0.99, 0.985, 0.995, 0.99, 1.00,
    }
    local out = {}
    for h = 1, 24 do
        out[h] = math.max(1, math.floor(spotC * mults[h] + 0.5))
    end
    out[24] = spotC
    return out
end

local function mkBearishH24(spotC)
    -- Steady 1H downtrend into spotC (SELL / STRONG SELL)
    local out = {}
    for h = 1, 24 do
        local mult = 1.24 - (h - 1) * (0.24 / 23)
        out[h] = math.max(1, math.floor(spotC * mult + 0.5))
    end
    out[24] = spotC
    return out
end

local function mkDepthStr(tiers)
    local parts = {}
    for i = 1, #tiers do
        parts[i] = encodeBase32(tiers[i][1]) .. "," .. encodeBase32(tiers[i][2])
    end
    return table.concat(parts, "|")
end

local function verifyCleanTipLines(lines, label)
    check(type(lines) == "table" and #lines >= 3, label .. " has >= 3 plain-English tipLines")
    for i = 1, #lines do
        local ln = lines[i]
        check(type(ln) == "string" and #ln > 0, label .. " tipLine[" .. i .. "] is non-empty string")
        check(not ln:find("|n", 1, true), label .. " tipLine[" .. i .. "] has zero '|n' breaks")
        check(not ln:find("|cff", 1, true) and not ln:find("||r", 1, true),
            label .. " tipLine[" .. i .. "] has zero WoW color escapes")
        check(not ln:find("GAK", 1, true) and not ln:find("DEM/S", 1, true) and not ln:find("RSI", 1, true),
            label .. " tipLine[" .. i .. "] has zero jargon (GAK/DEM/S/RSI): " .. ln)
        check(not ln:find("-0.00", 1, true) and not ln:find("-0.0%", 1, true),
            label .. " tipLine[" .. i .. "] has zero negative-zero text: " .. ln)
    end
end

---------------------------------------------------------------------------------------------------
-- 1. Static Hygiene & Lua 5.1 Bytecode Limit Inspector (<= 150 locals, <= 40 upvalues)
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

    local maxLocals, maxUpvalues, maxStack, protoCount = 0, 0, 0, 0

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

local TOP20_FILES = {
    "GoblinFinanceTop20.lua",
    "UI_GoblinFinanceTop20.lua",
}

for _, fname in ipairs(TOP20_FILES) do
    local fullPath = addonDir .. fname
    local fh = io.open(fullPath, "rb")
    check(fh ~= nil, "Top 20 file exists: " .. fname)
    local src = fh:read("*a")
    fh:close()

    local nonAscii = 0
    for i = 1, #src do
        if src:byte(i) >= 128 then
            nonAscii = nonAscii + 1
        end
    end
    check(nonAscii == 0, fname .. " is pure ASCII (non-ASCII bytes=" .. tostring(nonAscii) .. ")")
    check(not src:match('SetScript%s*%(%s*["\']OnUpdate["\']'), fname .. " has zero SetScript OnUpdate")
    check(not src:match('HookScript%s*%(%s*["\']OnUpdate["\']'), fname .. " has zero HookScript OnUpdate")
    check(not src:find("||r", 1, true) and not src:match("|cff%x%x%x%x%x%x||"),
        fname .. " has zero '|cff...||r' double-pipe literal escapes")

    local bc = inspectLua51Bytecode(fullPath)
    check(bc.maxLocals <= 150, string.format("%s maxLocals <= 150 (got %d)", fname, bc.maxLocals))
    check(bc.maxUpvalues <= 40, string.format("%s maxUpvalues <= 40 (got %d)", fname, bc.maxUpvalues))
end

local Top20 = ns.GoblinFinanceTop20
local Top20UI = ns.GoblinFinanceTop20UI
local Model = ns.GoblinFinanceModel
local Shell = ns.GoblinFinanceUI
local Inv = ns.Analytics and ns.Analytics.Inventory
local Store = ns.Analytics and ns.Analytics.Store
local StockModel = ns.StockPortfolioModel
local app = ns.app

check(type(Top20) == "table" and type(Top20.BuildTop20Snapshot) == "function" and type(Top20.Invalidate) == "function",
    "ns.GoblinFinanceTop20 loaded with BuildTop20Snapshot and Invalidate")
check(type(Top20UI) == "table" and type(Top20UI.Create) == "function",
    "ns.GoblinFinanceTop20UI loaded with Create")
check(type(Model) == "table" and type(Model._top20Helpers) == "table",
    "ns.GoblinFinanceModel._top20Helpers bridge exported")
check(type(StockModel) == "table" and type(StockModel._mutationRev) == "number",
    "ns.StockPortfolioModel._mutationRev counter initialized")

-- Shared helper to ingest a custom synthetic snapshot cleanly
local function ingestCustomSnapshot(econKey, nowSec, opts)
    hostEnv.setFixtureNow(nowSec)
    hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = true, loaded = true, memKB = 640.0, version = "1.0.0" })
    if ns.snapshotRaw then ns.snapshotRaw[econKey] = nil end
    if ns.snapshotParsed then ns.snapshotParsed[econKey] = nil end

    local latestParts, h24Parts, h7dParts, q24Parts, q7dParts, depthParts, velParts = {}, {}, {}, {}, {}, {}, {}
    local endDay = math.floor(nowSec / 86400)
    local startDay = endDay - 7
    local endHour = math.floor(nowSec / 3600)
    local items = opts.items or {}

    for i = 1, #items do
        local s = items[i]
        latestParts[#latestParts + 1] = string.format("%d:%s,%s,%s,%s,%s,%s",
            s.id,
            encodeBase32(s.spot or 0),
            encodeBase32(s.mkt or s.spot or 0),
            encodeBase32(s.hist or 0),
            encodeBase32(s.qty or 0),
            encodeBase32(s.numA ~= nil and s.numA or 6),
            encodeBase32(0))
        if type(s.h24) == "table" and #s.h24 > 0 then
            local startHour = endHour - (#s.h24 - 1)
            h24Parts[#h24Parts + 1] = tostring(s.id) .. ":" .. mkDailySeries(startHour, s.h24)
        end
        if s.h7d then
            local h7Start = endDay - (#s.h7d - 1)
            h7dParts[#h7dParts + 1] = tostring(s.id) .. ":" .. mkDailySeries(h7Start, s.h7d)
        elseif s.mkt and s.mkt > 0 and s.noH7d ~= true then
            h7dParts[#h7dParts + 1] = tostring(s.id) .. ":" .. mkFlatSeries(startDay, 8, s.mkt)
        end
        if type(s.q24) == "table" and #s.q24 > 0 then
            local startHour = endHour - (#s.q24 - 1)
            q24Parts[#q24Parts + 1] = tostring(s.id) .. ":" .. mkDailySeries(startHour, s.q24)
        end
        if type(s.q7d) == "table" and #s.q7d > 0 then
            local q7Start = endDay - (#s.q7d - 1)
            q7dParts[#q7dParts + 1] = tostring(s.id) .. ":" .. mkDailySeries(q7Start, s.q7d)
        end
        if s.depth then
            depthParts[#depthParts + 1] = tostring(s.id) .. ":" .. mkDepthStr(s.depth)
        end
        if s.vel ~= nil then
            if s.est24hSold ~= nil or s.isCommodity ~= nil then
                local flags = (s.isCommodity and 1 or 0) + (s.est24hSold ~= nil and 4 or 0)
                local e24 = s.est24hSold ~= nil and encodeBase32(math.floor(s.est24hSold * 1000 + 0.5)) or ""
                local denom10 = encodeBase32(math.floor((s.obsHours ~= nil and s.obsHours or 24) * 10 + 0.5))
                velParts[#velParts + 1] = string.format("%d:%s,%s,%s,%s,%s,%s,%s",
                    s.id,
                    encodeBase32(math.floor(s.vel * 1000 + 0.5)),
                    encodeBase32(s.obsHours ~= nil and s.obsHours or 24),
                    encodeBase32(2),
                    encodeBase32(math.floor(s.vel * 7 + 0.5)),
                    e24,
                    denom10,
                    encodeBase32(flags))
            else
                velParts[#velParts + 1] = string.format("%d:%s,%s,%s,%s",
                    s.id,
                    encodeBase32(math.floor(s.vel * 1000 + 0.5)),
                    encodeBase32(s.obsHours ~= nil and s.obsHours or 24),
                    encodeBase32(2),
                    encodeBase32(math.floor(s.vel * 7 + 0.5)))
            end
        end
    end

    local vCount = opts.velocityCount ~= nil and opts.velocityCount or #velParts
    local metaStr = string.format(
        "return {v=1,updatedAt=%d,source=%q,windowDays=8,itemCount=%d,hist24Count=%d,hist7dCount=%d,depthCount=%d,velocityCount=%d,velocityObsHours=24}",
        nowSec, "blizzard", #latestParts, #h24Parts, #h7dParts, #depthParts, vCount
    )
    ns.IngestSnapshotData("META", econKey, metaStr)
    if #latestParts > 0 then ns.IngestSnapshotData("LATEST", econKey, table.concat(latestParts, ";")) end
    if #h24Parts > 0 then ns.IngestSnapshotData("HIST24", econKey, table.concat(h24Parts, ";")) end
    if #h7dParts > 0 then ns.IngestSnapshotData("HIST7D", econKey, table.concat(h7dParts, ";")) end
    if #q24Parts > 0 then ns.IngestSnapshotData("QTY24", econKey, table.concat(q24Parts, ";")) end
    if #q7dParts > 0 then ns.IngestSnapshotData("QTY7D", econKey, table.concat(q7dParts, ";")) end
    if #depthParts > 0 then ns.IngestSnapshotData("DEPTH", econKey, table.concat(depthParts, ";")) end
    if #velParts > 0 then ns.IngestSnapshotData("VELOCITY", econKey, table.concat(velParts, ";")) end

    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    Model.Invalidate()
    Top20.Invalidate()
end

local function resetInventoryState(econKey)
    _G.MerchantMasterDB = _G.MerchantMasterDB or {}
    _G.MerchantMasterDB.chars = {}
    _G.MerchantMasterDB.stockPortfolio = {}
    _G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
    _G.MerchantMasterDB.ahPrices[econKey] = {}
    _G.MerchantMasterLedgerDB = {
        schema = 1,
        inventory = {},
        lots = {},
        inTransitMail = {},
        guildInventory = {},
        ledger = {},
        basis = {},
    }
    if Store then
        Store.db = _G.MerchantMasterLedgerDB
        Store.accountingVersion = (Store.accountingVersion or 0) + 1
    end
    if Inv then
        Inv.version = (Inv.version or 0) + 1
    end
    Top20.Invalidate()
end

---------------------------------------------------------------------------------------------------
-- 2. Buy Top 20 Logic: Exclusions, Real-Depth FLIP, < MATS, Cooldowns, Catalyst, Vendor, Sort
---------------------------------------------------------------------------------------------------
local PRE_LAUNCH_NOW = 1796574600 -- 2026-12-06 16:30 UTC (tier1_launch imminent)
local DMF_LIVE_NOW   = 1797163200 -- 2026-12-13 12:00 UTC (Mulgore DMF LIVE)

do
    local buyEcon = "Top20-BuyExcl-Test"
    resetInventoryState(buyEcon)

    -- 2a. Build a >= 65-item realm snapshot so full-realm Stage 1 rules (totalRealmItems >= 60,
    --     listed >= 5, numAuctions >= 2, estDailySold >= 8, turnoverG >= 150, observedZero) are active!
    local items = {
        -- EXCLUSION 1: Weapon (cls == 2): #7961 Phantom Blade with huge -35% dip & depth
        { id = 7961,   spot = 650000, mkt = 1000000, hist = 1000000, qty = 30, vel = 40,
          depth = { { 650000, 10 }, { 700000, 10 }, { 1050000, 10 } } },
        -- EXCLUSION 2: Armor (cls == 4): #15062 Devilsaur Leggings with huge -35% dip & depth
        { id = 15062,  spot = 320000, mkt = 500000,  hist = 500000,  qty = 30, vel = 40,
          depth = { { 320000, 10 }, { 360000, 10 }, { 520000, 10 } } },
        -- EXCLUSION 3: Recipe (cls == 9): #728 Recipe: Westfall Stew with huge -40% dip & depth
        { id = 728,    spot = 120000, mkt = 200000,  hist = 200000,  qty = 30, vel = 40,
          depth = { { 120000, 10 }, { 130000, 10 }, { 210000, 10 } } },
        -- EXCLUSION 4: BoP (ns.ITEM_BOP[12662] == true): #12662 Demonic Rune
        { id = 12662,  spot = 100000, mkt = 160000,  hist = 160000,  qty = 40, vel = 60,
          depth = { { 100000, 15 }, { 110000, 15 }, { 170000, 10 } } },
        -- EXCLUSION 5: Forever Craftsman's Writ (#264011, sell == 1)
        { id = 264011, spot = 80000,  mkt = 140000,  hist = 140000,  qty = 40, vel = 60,
          depth = { { 80000, 15 }, { 90000, 15 }, { 150000, 10 } } },
        -- EXCLUSION 6: NPC Vendor Reagent >= 90% NPC buy (#14341 Rune Thread, vendor=5000c; spot=4600c=92%)
        { id = 14341,  spot = 4600,   mkt = 8000,    hist = 8000,    qty = 200, vel = 600,
          depth = { { 4600, 60 }, { 4800, 60 }, { 8200, 80 } } },
        -- POSITIVE (Vendor < 90%): NPC Vendor Reagent BELOW 90% NPC buy (#18256 Imbued Vial, vendor=6000c; spot=4800c=80%!)
        --   Must NOT be blocked by NPC vendor guard: turnoverG = 0.48 * 500 = 240g >= 200g, real depth + steady 1H -> FLIP!
        { id = 18256,  spot = 4800,   mkt = 6000,    hist = 6000,    qty = 100, vel = 500,
          h24 = mkSteadyH24(4800),
          depth = { { 4800, 30 }, { 4900, 30 }, { 6200, 40 } } },
        -- EXCLUSION 7: ABOVE 50g CAP (#13468 Black Lotus at 48.0g >= 47.5g net cap, even with -20% vs 60g 7D!)
        { id = 13468,  spot = 480000, mkt = 600000,  hist = 600000,  qty = 60, vel = 90,
          depth = { { 480000, 15 }, { 490000, 15 }, { 620000, 30 } } },
        -- EXCLUSION 8: Pure 5% FEE TRAP (#13466 Plaguebloom: -2.5% vs 10g 7D, belowNetProfitQty=0)
        { id = 13466,  spot = 97500,  mkt = 100000,  hist = 100000,  qty = 80, vel = 120,
          depth = { { 97500, 20 }, { 99000, 30 }, { 103000, 30 } } },
        -- EXCLUSION 9: Multi-Flag 5% FEE TRAP Bypass (#12363 Arcane Crystal at 43.0g vs 44.5g 7D ->
        --   guard.primary='NEAR 50g CAP' (>=42.5g) AND secondary flag='5% FEE TRAP' (-3.37%, belowNetProfitQty=0)!)
        { id = 12363,  spot = 430000, mkt = 445000,  hist = 445000,  qty = 40, vel = 60,
          depth = { { 430000, 10 }, { 440000, 10 }, { 460000, 20 } } },
        -- EXCLUSION 10: Single-Unit Ask #1 Bait Wall (#13463 Dreamfoil: Ask #1 qty=1 at -25%, Ask #2 at 100% 7D!)
        { id = 13463,  spot = 75000,  mkt = 100000,  hist = 100000,  qty = 80, vel = 150,
          depth = { { 75000, 1 }, { 100000, 50 }, { 105000, 29 } } },
        -- EXCLUSION 11: Unlisted qty == 0 (#8846 Gromsblood, even with marketValue & hist & velocity!)
        { id = 8846,   spot = 50000,  mkt = 90000,   hist = 90000,   qty = 0,  vel = 150 },
        -- EXCLUSION 12: Missing-velocity observedZero (#8838 Sungrass omitted from VELOCITY when velocityCount > 0)
        { id = 8838,   spot = 60000,  mkt = 100000,  hist = 100000,  qty = 60, vel = nil,
          depth = { { 60000, 15 }, { 70000, 15 }, { 105000, 30 } } },
        -- EXCLUSION 13: Unreliable velocity obsHours < 3 (#8839 Blindweed obsHours = 2, non-crashing -10% vs 7D)
        { id = 8839,   spot = 90000,  mkt = 100000,  hist = 100000,  qty = 60, vel = 150, obsHours = 2,
          h24 = mkSteadyH24(90000),
          depth = { { 90000, 15 }, { 92000, 15 }, { 105000, 30 } } },
        -- EXCLUSION 14: 7D Anti-Spike 1.30x Historical Cap (#8845 Ghost Mushroom: hist=10g, 7D=20g -> capped to 13g;
        --   spot=13.5g -> vs7dPct = +3.85% instead of fake -32.5%!)
        { id = 8845,   spot = 135000, mkt = 200000,  hist = 100000,  qty = 50, vel = 80,
          depth = { { 135000, 15 }, { 140000, 15 }, { 210000, 20 } } },
        -- EXCLUSION 15: Transmute Cooldown excluded from < MATS Craft Floor (#7082 Essence of Air crafted from 1x #7080):
        --   #7080 costs 30g, #7082 spot=20g & mkt=20g (flat vs 7D, demSup=0.4<0.7 so no catalyst/flip/dip) -> craftIsCooldown=true -> NO < MATS edge!
        { id = 7080,   spot = 300000, mkt = 300000,  hist = 300000,  qty = 40, vel = 40 },
        { id = 7082,   spot = 200000, mkt = 200000,  hist = 200000,  qty = 100, vel = 40 },

        -- EXCLUSION 16: Huge Emerald #12364 1-day 3.33g spike defeated by 7D median (above 1.00g vendor floor;
        --   demSup=250/500=0.5 < 0.7 so no sector catalyst; spot=1.15g vs 1-day 3.33g spike -> old mean 1.45g
        --   fake -21% discount; 7D median = 1.15g -> vsMed7=0% -> strictly excluded!)
        { id = 12364,  spot = 11500,  mkt = 14500,   hist = 12000,   qty = 500, vel = 250,
          h7d = { 11400, 11500, 11500, 33300, 11500, 11400, 11500, 11500 },
          h24 = mkSteadyH24(11500),
          depth = { { 11500, 15 }, { 15000, 25 } } },

        -- POSITIVE 1: Real-Depth Multi-Tier FLIP with 24h Demand Cap & Post-Sweep Ceiling (#16203 Greater Eternal Essence)
        --   7D median = 20.00g (95% ceil = 19.00g); depth has 15u at 16.00g + 15u at 18.80g + 30u at 20.50g -> belowNetProfitQty=30,
        --   estDailySold = 15.0 (turnoverG = 240g >= 200g, dayDropPct = -20.0% not < -20%) -> absQty caps to floor(15) = 15, clearing tier 1!
        --   Post-sweep nextAskPx = 18.80g -> resaleCeil = min(20.00, 18.80) = 18.80g;
        --   flipCostG = 15*16.00 = 240.00g; rawFlipNet = 15*(18.80*0.95) - 240.00 = 27.90g - 0.005g dep ~ 27.90g (11.6% ROI).
        { id = 16203,  spot = 160000, mkt = 200000,  hist = 200000,  qty = 60, vel = 15,
          h24 = mkSteadyH24(160000),
          depth = { { 160000, 15 }, { 188000, 15 }, { 205000, 30 } } },

        -- POSITIVE 2: Real-Depth FLIP with Qty-Scaled Vendor Deposit (#13512 Flask of Supreme Power,
        --   sell=5000c=0.50g, qty=10 -> 8h faction depG = 10*0.50*0.20 = 1.00g, 0.5*depG = 0.50g!)
        --   7D median = 20.00g (95% ceil = 19.00g); Ask #1 = 16.00g x 10, Ask #2 = 20.50g x 30 (net = 30.00g - 0.50g = 29.50g!)
        { id = 13512,  spot = 160000, mkt = 200000,  hist = 200000,  qty = 40, vel = 30,
          h24 = mkSteadyH24(160000),
          depth = { { 160000, 10 }, { 205000, 30 } } },

        -- POSITIVE 3: Non-CD < MATS Craft Floor (#13452 Elixir of the Mongoose: 2x #13465 + 2x #13466 + 1x #8925)
        --   #13465 = 10.00g, #13466 = 9.75g (above), #8925 vendor = 0.05g -> normCraftCostG = 39.55g!
        --   Track D strict 6-gate BUY <MAT requires clean 7D body above spot (spot <= 0.92*med7d, non-chronic prior ratio, X >= 20%):
        --   Prior 7D traded at 40.00g (ratio=1.01), fresh dip to 25.00g (-36.8% below mats, -37.5% vs 7D) -> verified edgeKind = "CRAFT"!
        { id = 13465,  spot = 100000, mkt = 100000,  hist = 100000,  qty = 90, vel = 90 },
        { id = 13452,  spot = 250000, mkt = 400000,  hist = 400000,  qty = 60, vel = 50,
          h7d = { 400000, 400000, 400000, 400000, 400000, 400000, 400000, 290000 },
          h24 = mkSteadyH24(250000) },

        -- POSITIVE 4: Pure TECH edge (no depth -> MUST NOT fake FLIP; demSup=0.6<0.7 so no sector catalyst;
        --   bullish 1H with RSI < 70 & vsMed7 = 0% <= 5% -> edgeKind = "TECH"!)
        { id = 14344,  spot = 100000, mkt = 100000,  hist = 100000,  qty = 100, vel = 60,
          h24 = mkBullishH24(100000) },

        -- POSITIVE 5: CATALYST edge (pre-launch Dec 6 -> tier1_launch DIRECT match on #13444 Major Mana Potion,
        --   no depth, no cheap craft floor [reagents not priced -> nil], vs7d = +0.5% <= 2.0%, demSup = 1.2 >= 0.7)
        { id = 13444,  spot = 200000, mkt = 199000,  hist = 199000,  qty = 50, vel = 60,
          h24 = mkSteadyH24(200000) },

        -- POSITIVE 6: VENDOR Floor (#13510 Flask of the Titans: sell=5000c=0.50g -> vendorFloor <= 0.54g;
        --   spot = 0.52g, mkt = 0.52g (flat, no flip, reagents #13468 at 48g -> craftCost >> spot? Wait: #13510 has recipe
        --   using #13468 which IS priced above! Use an uncrafted trade good with vendorSellG >= 0.06g instead:
        --   #15417 Devilsaur Leather or check a synthetic trade good with sell=5000c & no recipe!)
    }

    -- Add clean synthetic trade goods for VENDOR Floor + v2 regression exclusions (falling knife, 1H SELL, <0.25g, <200g/d)
    local VEND_FLOOR_ID = 299101
    local KNIFE_ID      = 299108
    local BEAR_1H_ID    = 299109
    local CHEAP_ID      = 299110
    local LOW_TURN_ID   = 299111
    local EXT_RALLY_ID  = 299112
    local synthSaved = {}
    local function regSynth(id, name, sell)
        synthSaved[id] = { item = ns.ITEMS[id], cls = ns.ITEM_CLASS[id], sell = ns.ITEM_VENDOR_SELL[id] }
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = 7 }
        ns.ITEM_CLASS[id] = 7
        ns.ITEM_VENDOR_SELL[id] = sell
    end
    regSynth(VEND_FLOOR_ID, "Top20 Vendor Floor Ore", 10000)
    regSynth(KNIFE_ID,      "Top20 Falling Knife Herb", 100)
    regSynth(BEAR_1H_ID,    "Top20 Bearish 1H Shard", 100)
    regSynth(CHEAP_ID,      "Top20 Sub-25s Dust", 10)
    regSynth(LOW_TURN_ID,   "Top20 Low Turnover Bar", 100)
    regSynth(EXT_RALLY_ID,  "Top20 Extended Rally Gem", 100)

    items[#items + 1] = { id = VEND_FLOOR_ID, spot = 10500, mkt = 10500, hist = 10500, qty = 500, vel = 250,
        h24 = mkSteadyH24(10500) }
    -- EXCLUSION 17: Falling-knife trend7dPct < -10% (early median ~19.5g, late median ~13.5g -> -30.8%)
    items[#items + 1] = { id = KNIFE_ID, spot = 128000, mkt = 160000, hist = 180000, qty = 40, vel = 50,
        h7d = { 200000, 195000, 190000, 180000, 150000, 140000, 130000, 128000 },
        h24 = mkSteadyH24(128000),
        depth = { { 128000, 15 }, { 190000, 25 } } }
    -- EXCLUSION 18: Real-depth FLIP with bearish 1H SELL/STRONG SELL -> MUST be hard-rejected for 1H parity!
    items[#items + 1] = { id = BEAR_1H_ID, spot = 160000, mkt = 200000, hist = 200000, qty = 40, vel = 30,
        h24 = mkBearishH24(160000),
        depth = { { 160000, 15 }, { 205000, 25 } } }
    -- EXCLUSION 19: Spot < 0.25g Stage 1 floor (0.20g even with 400g/d turnover & depth)
    items[#items + 1] = { id = CHEAP_ID, spot = 2000, mkt = 2600, hist = 2600, qty = 200, vel = 2000,
        h24 = mkSteadyH24(2000),
        depth = { { 2000, 60 }, { 2700, 140 } } }
    -- EXCLUSION 20: Turnover < 200g/d Stage 1 floor (10g * 15 = 150g/d)
    items[#items + 1] = { id = LOW_TURN_ID, spot = 100000, mkt = 130000, hist = 130000, qty = 30, vel = 15,
        h24 = mkSteadyH24(100000),
        depth = { { 100000, 10 }, { 135000, 20 } } }
    -- EXCLUSION 21: Standalone extended rally (+12% > +5% vs 7D median, no FLIP/CRAFT/VENDOR/CATALYST)
    items[#items + 1] = { id = EXT_RALLY_ID, spot = 112000, mkt = 100000, hist = 100000, qty = 40, vel = 60,
        h24 = mkBullishH24(112000) }

    -- Pad with 45 neutral flat trade-good items so totalRealmItems >= 65 (triggers strict >= 60 realm rules)
    local padSaved = {}
    for k = 1, 45 do
        local pid = 299200 + k
        padSaved[pid] = { item = ns.ITEMS[pid], cls = ns.ITEM_CLASS[pid] }
        ns.ITEMS[pid] = { id = pid, name = "Top20 Flat Pad " .. k, sell = 10, classID = 7 }
        ns.ITEM_CLASS[pid] = 7
        items[#items + 1] = { id = pid, spot = 10000, mkt = 10000, hist = 10000, qty = 100, vel = 5 }
    end

    ingestCustomSnapshot(buyEcon, PRE_LAUNCH_NOW, { items = items })

    local snap = Top20.BuildTop20Snapshot({ econKey = buyEcon, now = PRE_LAUNCH_NOW, force = true })
    check(type(snap) == "table" and snap.viewKey == "top20" and snap.dataMode == "live",
        "Buy test snapshot built in live mode")
    check(snap.meta.totalRealmItems >= 60 and snap.meta.hasRealmVelocity == true,
        "Full-realm threshold active (totalRealmItems=" .. tostring(snap.meta.totalRealmItems) .. ")")

    -- Verify ALL 15 exclusions are strictly absent from buyRows
    local mustExclude = {
        { 7961,   "Weapon (cls==2)" },
        { 15062,  "Armor (cls==4)" },
        { 728,    "Recipe (cls==9)" },
        { 12662,  "BoP (ITEM_BOP)" },
        { 264011, "Craftsman's Writ" },
        { 14341,  "NPC Vendor Reagent >= 90% NPC buy" },
        { 13468,  "ABOVE 50g CAP (Black Lotus 48g >= 47.5g)" },
        { 13466,  "Pure 5% FEE TRAP" },
        { 12363,  "Multi-flag 5% FEE TRAP bypass (NEAR 50g CAP + 5% FEE TRAP)" },
        { 13463,  "Single-unit Ask #1 bait wall" },
        { 8846,   "Unlisted qty == 0" },
        { 8838,   "Missing-velocity observedZero when velocityCount > 0" },
        { 8839,   "Unreliable velocity obsHours < 3" },
        { 8845,   "7D anti-spike 1.30x historical cap" },
        { 7082,         "Alchemy Transmute cooldown excluded from < MATS craft floor" },
        { 12364,        "Huge Emerald 1-day 3.33g spike defeated by 7D median" },
        { KNIFE_ID,     "Falling-knife trend7dPct < -10% rejected" },
        { BEAR_1H_ID,   "Bearish 1H SELL/STRONG SELL hard-rejected despite real-depth FLIP" },
        { CHEAP_ID,     "Stage 1 spotG < 0.25g floor rejected" },
        { LOW_TURN_ID,  "Stage 1 turnoverG < 200g/d floor rejected" },
        { EXT_RALLY_ID, "Standalone TECH buy extended > +5% above 7D median rejected" },
    }
    for _, ex in ipairs(mustExclude) do
        check(findRowByID(snap.buyRows, ex[1]) == nil,
            "Buy Top 20 excludes #" .. tostring(ex[1]) .. " (" .. ex[2] .. ")")
    end

    -- Verify BEAR_1H_ID really produces SELL/STRONG SELL in computeRealHourlyTech & BuildDeepDiveSnapshot("1H")
    local bearTech = Model._top20Helpers.computeRealHourlyTech(BEAR_1H_ID, buyEcon, PRE_LAUNCH_NOW,
        { priceGold = 16.0, listed = 40, timestamp = PRE_LAUNCH_NOW, estDailyVol = 30 })
    check(bearTech.verdictText == "SELL" or bearTech.verdictText == "STRONG SELL",
        "Bearish 1H fixture triggers SELL/STRONG SELL in computeRealHourlyTech (got " .. tostring(bearTech.verdictText) .. ")")

    -- Verify 0/N SELL/STRONG SELL contradictions across ALL synthetic buyRows against BuildDeepDiveSnapshot(id, "1H")!
    check(#snap.buyRows >= 6, "Synthetic buy snapshot populated >= 6 positive edges (got " .. #snap.buyRows .. ")")
    for i = 1, #snap.buyRows do
        local r = snap.buyRows[i]
        check(r.tech1HVerdict ~= "SELL" and r.tech1HVerdict ~= "STRONG SELL",
            string.format("Synthetic buyRow[%d] #%d tech1HVerdict is not SELL/STRONG SELL (got %s)",
                i, r.itemID, tostring(r.tech1HVerdict)))
        local dd = Model.BuildDeepDiveSnapshot(r.itemID, "1H", { econKey = buyEcon, now = PRE_LAUNCH_NOW })
        local ddVerdict = (dd and dd.technicalRating and dd.technicalRating.verdict and dd.technicalRating.verdict.text) or "NO DATA"
        check(ddVerdict ~= "SELL" and ddVerdict ~= "STRONG SELL",
            string.format("Synthetic buyRow[%d] #%d has 0 Deep Dive 1H contradiction (got %s)",
                i, r.itemID, tostring(ddVerdict)))
        check(ddVerdict == r.tech1HVerdict,
            string.format("Synthetic buyRow[%d] #%d exact 1H parity (top20=%s, deepDive=%s)",
                i, r.itemID, tostring(r.tech1HVerdict), tostring(ddVerdict)))
        local sawSignal, sawMed = false, false
        for _, ln in ipairs(r.tipLines or {}) do
            if ln:find("1H Signal:", 1, true) and ln:find("7D Trend:", 1, true) then sawSignal = true end
            if ln:find("7D Median", 1, true) then sawMed = true end
        end
        check(sawSignal and sawMed,
            "Buy row #" .. r.itemID .. " tipLines include '1H Signal:', '7D Trend:', and '7D Median'")
    end

    -- Verify Positive 1: Real-Depth Multi-Tier FLIP w/ 24h demand cap & post-sweep ceiling
    local rFlip1 = findRowByID(snap.buyRows, 16203)
    check(rFlip1 ~= nil, "Buy Top 20 includes real-depth FLIP #16203")
    check(rFlip1.edgeKind == "FLIP" and rFlip1.hasRealDepth == true and rFlip1.edgeText:find("^FLIP %+") ~= nil
        and rFlip1.edgeText:find("(15x)", 1, true) ~= nil,
        "Buy #16203 gets FLIP badge with exact '(15x)' suffix (got " .. tostring(rFlip1.edgeKind) .. " / " .. tostring(rFlip1.edgeText) .. ")")
    check(rFlip1.belowNetProfitQty == 30 and rFlip1.flipQty == 15,
        string.format("Buy #16203 caps flipQty to 24h demand (belowNetProfitQty=%d, flipQty=%d)",
            rFlip1.belowNetProfitQty or -1, rFlip1.flipQty or -1))
    check(approxEq(rFlip1.flipResetCostG, 240.00, 0.02) and approxEq(rFlip1.flipNetG, 27.90, 0.02),
        string.format("Buy #16203 ascending sweep flipCostG=240.00g, post-sweep ceil 18.80g -> flipNetG=27.90g (got cost=%s, net=%s)",
            tostring(rFlip1.flipResetCostG), tostring(rFlip1.flipNetG)))
    verifyCleanTipLines(rFlip1.tipLines, "Buy FLIP #16203")

    -- Verify Positive 2: Real-Depth FLIP w/ qty-scaled vendor deposit (0.50g * 10u * 20% = 1.00g -> 0.5*depG = 0.50g)
    local rFlip2 = findRowByID(snap.buyRows, 13512)
    check(rFlip2 ~= nil and rFlip2.edgeKind == "FLIP", "Buy Top 20 includes #13512 FLIP")
    check(approxEq(rFlip2.flipNetG, 29.50, 0.02),
        "Buy #13512 deducts qty-scaled 0.5*depG (0.50g) from 30.00g raw flip net -> 29.50g (got " .. tostring(rFlip2.flipNetG) .. ")")

    -- Verify Positive 3: Non-CD 6-gate verified < MATS craft floor
    local rCraft = findRowByID(snap.buyRows, 13452)
    check(rCraft ~= nil, "Buy Top 20 includes 6-gate verified non-CD craft floor #13452")
    check(rCraft.edgeKind == "CRAFT" and rCraft.craftIsCooldown == false and rCraft.belowMatVerified == true and rCraft.edgeText:find("^< MATS") ~= nil,
        "Buy #13452 gets '< MATS' 6-gate verified craft floor badge (got " .. tostring(rCraft.edgeKind) .. " / " .. tostring(rCraft.edgeText) .. ")")
    check(rCraft.belowCraftPct ~= nil and rCraft.belowCraftPct < -30.0,
        "Buy #13452 belowCraftPct reflects live mats cost (" .. tostring(rCraft.belowCraftPct) .. "%)")
    verifyCleanTipLines(rCraft.tipLines, "Buy CRAFT #13452")

    -- Verify Positive 4: Pure TECH edge (no real depth -> MUST NOT fake FLIP)
    local rTech = findRowByID(snap.buyRows, 14344)
    check(rTech ~= nil and rTech.edgeKind == "TECH" and rTech.hasRealDepth == false
        and (rTech.edgeText == "STRONG BUY" or rTech.edgeText == "BUY TREND"),
        "Buy #14344 without depth qualifies as TECH ('STRONG BUY'/'BUY TREND') and never fakes FLIP (got "
        .. tostring(rTech and rTech.edgeKind) .. " / " .. tostring(rTech and rTech.edgeText) .. ")")
    check(rTech.med7G ~= nil and rTech.vsMed7Pct ~= nil and rTech.tech1HBarCount == 24,
        "Buy #14344 exposes med7G, vsMed7Pct, and tech1HBarCount == 24")
    verifyCleanTipLines(rTech.tipLines, "Buy TECH #14344")

    -- Verify Positive 5: CATALYST edge ('RAID BUY')
    local rCat = findRowByID(snap.buyRows, 13444)
    check(rCat ~= nil and rCat.edgeKind == "CATALYST" and rCat.edgeText == "RAID BUY",
        "Buy #13444 qualifies via pre-launch 'RAID BUY' catalyst (got "
        .. tostring(rCat and rCat.edgeKind) .. " / " .. tostring(rCat and rCat.edgeText) .. ")")

    -- Verify Positive 6: VENDOR floor edge & Vendor reagent < 90% NPC buy allowed
    local rVend = findRowByID(snap.buyRows, VEND_FLOOR_ID)
    check(rVend ~= nil and rVend.edgeKind == "VENDOR" and rVend.edgeText == "AT VENDOR" and rVend.atVendorFloor == true,
        "Buy #" .. VEND_FLOOR_ID .. " qualifies via AT VENDOR floor (got "
        .. tostring(rVend and rVend.edgeKind) .. " / " .. tostring(rVend and rVend.edgeText) .. ")")
    verifyCleanTipLines(rVend.tipLines, "Buy VENDOR")
    local rSubVend = findRowByID(snap.buyRows, 18256)
    check(rSubVend ~= nil and rSubVend.edgeKind == "FLIP",
        "NPC vendor reagent #18256 priced at 80% (< 90%) of NPC buy is NOT falsely blocked by vendor guard")

    -- Verify Alchemy "^Transmute:" cooldown detection (both live #7082 and cd==0 Transmute recipe!)
    local liveXmt = Model._top20Helpers.computeLiveRecipeCraft(7082, 20.0, buyEcon)
    check(liveXmt ~= nil and liveXmt.isCooldown == true and liveXmt.costG > 20.0,
        "Live #7082 Transmute: Water to Air has craftCostG > spotG and isCooldown == true")
    local XMT_ID = 299105
    local prevXmtItem = ns.ITEMS[XMT_ID]
    local prevXmtCls = ns.ITEM_CLASS[XMT_ID]
    local prevXmtRec = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[XMT_ID]
    ns.ITEMS[XMT_ID] = { id = XMT_ID, name = "Test Transmuted Bar", sell = 100, classID = 7 }
    ns.ITEM_CLASS[XMT_ID] = 7
    ns.RECIPES_BY_OUTPUT[XMT_ID] = {
        { prof = "alchemy", name = "Transmute: Mithril to Test", outputItemID = XMT_ID, cd = 0,
          reagents = { { itemID = 7080, qty = 1 } } },
    }
    local xmtCraft = Model._top20Helpers.computeLiveRecipeCraft(XMT_ID, 15.0, buyEcon)
    check(xmtCraft ~= nil and xmtCraft.isCooldown == true,
        "Alchemy 'Transmute:' recipe with cd=0 is flagged isCooldown=true by computeLiveRecipeCraft")
    ns.ITEMS[XMT_ID] = prevXmtItem
    ns.ITEM_CLASS[XMT_ID] = prevXmtCls
    ns.RECIPES_BY_OUTPUT[XMT_ID] = prevXmtRec

    -- 2b. Deterministic Sorting Tie-Breaker Test: score desc, turnoverG desc, itemID asc
    local sortEcon = "Top20-SortTie-Test"
    local tieIDs = { 299301, 299302, 299303 }
    local tieSaved = {}
    for idx = 1, #tieIDs do
        local tid = tieIDs[idx]
        tieSaved[tid] = { item = ns.ITEMS[tid], cls = ns.ITEM_CLASS[tid] }
        ns.ITEMS[tid] = { id = tid, name = "Top20 Tie Item " .. idx, sell = 100, classID = 7 }
        ns.ITEM_CLASS[tid] = 7
    end
    -- All 3 have identical bullish 1H TECH signal, identical -8% pullback vs 7D median, identical demSup=10.0
    -- (clamped at 12.0), and high turnoverG (>= 10,000g so log10(1 + turnoverG)*3.0 clamps at 12.0 for identical score!).
    --   299303 has highest turnoverG (20,000g) -> MUST rank #1 (turnoverG desc!)
    --   299301 & 299302 have identical turnoverG (15,000g) -> 299301 MUST beat 299302 (itemID asc!)
    ingestCustomSnapshot(sortEcon, PRE_LAUNCH_NOW, {
        items = {
            { id = 299302, spot = 1500000, mkt = 1630000, hist = 1630000, qty = 10, vel = 100, h24 = mkBullishH24(1500000) },
            { id = 299303, spot = 2000000, mkt = 2173333, hist = 2173333, qty = 10, vel = 100, h24 = mkBullishH24(2000000) },
            { id = 299301, spot = 1500000, mkt = 1630000, hist = 1630000, qty = 10, vel = 100, h24 = mkBullishH24(1500000) },
        },
    })
    local sortSnap = Top20.BuildTop20Snapshot({ econKey = sortEcon, now = PRE_LAUNCH_NOW, force = true })
    check(#sortSnap.buyRows == 3, "Sort tie-breaker snapshot has 3 buyRows (got " .. #sortSnap.buyRows .. ")")
    check(sortSnap.buyRows[1].score == sortSnap.buyRows[2].score and sortSnap.buyRows[2].score == sortSnap.buyRows[3].score,
        "All 3 tie-breaker items achieve identical clamped score (" .. tostring(sortSnap.buyRows[1].score) .. ")")
    check(sortSnap.buyRows[1].itemID == 299303
        and sortSnap.buyRows[2].itemID == 299301
        and sortSnap.buyRows[3].itemID == 299302,
        string.format("Deterministic buy sort (score desc, turnoverG desc, itemID asc): got %d, %d, %d",
            sortSnap.buyRows[1].itemID, sortSnap.buyRows[2].itemID, sortSnap.buyRows[3].itemID))

    -- 2c. Anchored fallback mode (no snapshot, no ahPrices)
    hostEnv.clearSyntheticSnapshots()
    local anchEcon = "Top20-Anchored-Test"
    resetInventoryState(anchEcon)
    local anchSnap = Top20.BuildTop20Snapshot({ econKey = anchEcon, now = PRE_LAUNCH_NOW, force = true })
    check(anchSnap.dataMode == "anchored" and type(anchSnap.buyRows) == "table" and #anchSnap.buyRows >= 1,
        "Anchored fallback builds non-empty buyRows when snapshot & ahPrices are absent")
    for i = 1, #anchSnap.buyRows do
        check(isFinite(anchSnap.buyRows[i].score) and isFinite(anchSnap.buyRows[i].spotG),
            "Anchored buyRow[" .. i .. "] has finite score & spotG")
    end

    -- Cleanup synthetic catalog entries
    for sid, sv in pairs(synthSaved) do
        ns.ITEMS[sid] = sv.item
        ns.ITEM_CLASS[sid] = sv.cls
        ns.ITEM_VENDOR_SELL[sid] = sv.sell
    end
    for pid, sv in pairs(padSaved) do
        ns.ITEMS[pid] = sv.item
        ns.ITEM_CLASS[pid] = sv.cls
    end
    for tid, sv in pairs(tieSaved) do
        ns.ITEMS[tid] = sv.item
        ns.ITEM_CLASS[tid] = sv.cls
    end
end

---------------------------------------------------------------------------------------------------
-- 3. Live SnapshotData.lua Benchmark (Cold < 100ms, Warm < 2ms; Graceful Skip if Absent)
---------------------------------------------------------------------------------------------------
do
    local envSnap = os.getenv and os.getenv("MM_SNAPSHOT_FILE") or nil
    local LIVE_SNAP_PATH = (type(envSnap) == "string" and envSnap ~= "")
        and envSnap
        or (addonDir .. "../MerchantMaster_Snapshots/SnapshotData.lua")
    local fh = io.open(LIVE_SNAP_PATH, "rb")
    if fh then
        fh:close()
        local snapChunk, loadErr = loadfile(LIVE_SNAP_PATH)
        check(snapChunk ~= nil, "Live SnapshotData.lua compiles cleanly: " .. tostring(loadErr))

        hostEnv.clearSyntheticSnapshots()
        resetInventoryState("Normal-Horde")
        hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = true, loaded = true, memKB = 640.0, version = "1.0.0" })

        -- Ingest ONLY Normal-Horde and _global to keep suite fast (<2s) while testing full 7,700-item economy
        local snapNs = {
            LoadSnapshots = function(tag, econ, data, apiVersion)
                if econ == "Normal-Horde" or econ == "_global" then
                    ns.IngestSnapshotData(tag, econ, data, apiVersion)
                end
            end,
        }
        local okLoad, execErr = pcall(snapChunk, "MerchantMaster_Snapshots", snapNs)
        check(okLoad, "Live SnapshotData.lua executes cleanly: " .. tostring(execErr))

        local meta = ns.Pricing and ns.Pricing.GetSnapshotMeta and ns.Pricing.GetSnapshotMeta("Normal-Horde")
        local liveNow = (meta and tonumber(meta.updatedAt)) or PRE_LAUNCH_NOW
        hostEnv.setFixtureNow(liveNow)

        -- Pre-parse LATEST bucket once (simulating normal in-game Pricing state) and invalidate Top 20 cache
        if ns.QueryLocalSnapshot then pcall(ns.QueryLocalSnapshot, 13468, "Normal-Horde") end
        Top20.Invalidate()

        -- Seed a realistic player inventory for Normal-Horde live benchmark
        _G.MerchantMasterLedgerDB.inventory["Normal-Horde-Forever-BenchBanker"] = {
            econ = "Normal-Horde",
            updatedAt = liveNow,
            bankAt = liveNow,
            mailAt = liveNow,
            bags = { [13468] = 12, [13465] = 80, [13452] = 20, [12363] = 8, [14047] = 200, [16203] = 25, [14344] = 15, [8838] = 60 },
            bank = { [13510] = 6, [12360] = 5, [7078] = 14 },
            mail = { [13446] = 40 },
            boundBags = { [13468] = 2 },
            gear = { [12640] = 1 },
        }
        if Inv then Inv.version = (Inv.version or 0) + 1 end
        Top20.Invalidate()

        collectgarbage("collect")
        local t0 = os.clock()
        local snapCold = Top20.BuildTop20Snapshot({ econKey = "Normal-Horde", now = liveNow })
        local coldMs = (os.clock() - t0) * 1000.0

        local t1 = os.clock()
        local snapWarm = nil
        local WARM_ITERS = 20
        for _ = 1, WARM_ITERS do
            snapWarm = Top20.BuildTop20Snapshot({ econKey = "Normal-Horde", now = liveNow })
        end
        local warmMs = ((os.clock() - t1) * 1000.0) / WARM_ITERS

        check(snapCold.dataMode == "live" and snapCold.meta.totalRealmItems >= 5000,
            "Live SnapshotData benchmark scanned full Normal-Horde realm (" .. tostring(snapCold.meta.totalRealmItems) .. " items)")
        check(snapWarm == snapCold, "Warm cache hit returns exact cached snapshot table reference")
        check(coldMs < 100.0, string.format("Live cold BuildTop20Snapshot < 100ms (got %.2fms)", coldMs))
        check(warmMs < 2.0, string.format("Live warm cache hit < 2ms (got %.3fms)", warmMs))

        -- Verify zero banned item classes, NaNs, Huge Emerald #12364 contradictions, or 1H SELL/STRONG SELL contradictions
        check(#snapCold.buyRows <= 20, "Live buyRows capped at <= 20 (got " .. #snapCold.buyRows .. ")")
        local r12364 = findRowByID(snapCold.buyRows, 12364)
        if r12364 then
            check(r12364.tech1HVerdict ~= "SELL" and r12364.tech1HVerdict ~= "STRONG SELL"
                and (r12364.trend7dPct or 0) >= -10.0 and (r12364.spotG or 0) >= 0.25 and (r12364.turnoverG or 0) >= 200.0,
                string.format("Live Huge Emerald #12364 when present is non-SELL & recovered (tech=%s trend7d=%.1f%% spot=%.2fg turnover=%.1fg)",
                    tostring(r12364.tech1HVerdict), r12364.trend7dPct or 0, r12364.spotG or 0, r12364.turnoverG or 0))
        end
        local liveContradictions = 0
        for i = 1, #snapCold.buyRows do
            local r = snapCold.buyRows[i]
            local cls = ns.ResolveItemClassID and ns.ResolveItemClassID(r.itemID)
            check(cls ~= 2 and cls ~= 4 and cls ~= 9 and cls ~= 12,
                string.format("Live buyRow[%d] #%d (%s) is not weapon/armor/recipe/quest (cls=%s)",
                    i, r.itemID, tostring(r.name), tostring(cls)))
            check(not (ns.ITEM_BOP and ns.ITEM_BOP[r.itemID]),
                "Live buyRow[" .. i .. "] #" .. r.itemID .. " is not BoP")
            check(isFinite(r.score) and isFinite(r.spotG) and r.spotG >= 0.25 and r.turnoverG >= 200.0,
                string.format("Live buyRow[%d] #%d passes >=0.25g & >=200g/d (spot=%.2fg turnover=%.1fg)",
                    i, r.itemID, r.spotG or -1, r.turnoverG or -1))
            check(r.tech1HVerdict ~= "SELL" and r.tech1HVerdict ~= "STRONG SELL",
                string.format("Live buyRow[%d] #%d tech1HVerdict is not SELL/STRONG SELL (got %s)",
                    i, r.itemID, tostring(r.tech1HVerdict)))
            local dd = Model.BuildDeepDiveSnapshot(r.itemID, "1H", { econKey = "Normal-Horde", now = liveNow })
            local ddVerdict = (dd and dd.technicalRating and dd.technicalRating.verdict and dd.technicalRating.verdict.text) or "NO DATA"
            if ddVerdict == "SELL" or ddVerdict == "STRONG SELL" or ddVerdict ~= r.tech1HVerdict then
                liveContradictions = liveContradictions + 1
            end
            check(ddVerdict ~= "SELL" and ddVerdict ~= "STRONG SELL" and ddVerdict == r.tech1HVerdict,
                string.format("Live buyRow[%d] #%d (%s) Deep Dive 1H parity (top20=%s, deepDive=%s)",
                    i, r.itemID, tostring(r.name), tostring(r.tech1HVerdict), tostring(ddVerdict)))
        end
        check(liveContradictions == 0,
            "Live Normal-Horde Buy Top 20 has 0/20 Deep Dive 1H SELL contradictions (got " .. tostring(liveContradictions) .. ")")

        print(string.format("Goblin Finance Top 20 suite: LIVE_BENCH cold=%.2fms warm=%.3fms items=%d buy=%d sell=%d held=%d contradictions=%d",
            coldMs, warmMs, snapCold.meta.totalRealmItems or 0, #snapCold.buyRows, #snapCold.sellRows, snapCold.meta.heldSellCount or 0, liveContradictions))

        hostEnv.clearSyntheticSnapshots()
        resetInventoryState("Normal-Horde")
    else
        print("Goblin Finance Top 20 suite: LIVE_BENCH skipped (external SnapshotData.lua not present)")
    end
end

---------------------------------------------------------------------------------------------------
-- 4. Sell Top 20 Logic: Inventory Aggregation, Bound Subtraction, GAK Fairness, Cap Override, Holds
---------------------------------------------------------------------------------------------------
do
    local sellEcon = "Top20Sell-Horde"
    resetInventoryState(sellEcon)

    -- Seed a clean snapshot at PRE_LAUNCH_NOW (tier1_launch active for raid consumables/herbs):
    --   #14047 Runecloth (Cloth, no raid catalyst): spot=1.20g, mkt=1.00g (+20%) -> aggregates bags+bank+mail+inTransit+ah - boundBags/boundBank!
    --   #8838  Sungrass (legacy name-keyed boundBags/boundBank fallback): spot=1.20g, mkt=1.00g (+20%)
    --   #13468 Black Lotus (AT NPC CAP override!): spot=51.00g, mkt=55.00g (-7.3% dip, pre-launch, AND underwater vs 55g GAK -> MUST STILL SELL as AT NPC CAP!)
    --   #13510 Flask of the Titans (dipped pre-LAUNCH raid consumable): spot=28.00g, mkt=32.00g (-12.5%) -> MUST BE HELD!
    --   #16203 Greater Eternal Essence (manualGAK == 0 free manual!): spot=4.50g, mkt=4.00g (+12.5%) -> isFreeManual=true, no 0/0!
    --   #14344 Large Brilliant Shard (profitable manual GAK = 3.00g vs 6.50g spot): positive profit & confirmation bonus!
    --   #7078  Essence of Fire (underwater manual GAK = 25.00g vs 18.00g spot, flat vs7d=0%): MUST BE HELD (below cost)!
    --   #12359 Thorium Bar (vendor-loss: sell=600c=0.06g, spot=620c -> netUnit=0.0589g <= 0.06g): EXCLUDED (vendorLossCount >= 1)!
    --   #12803 Essence of Life (unlisted qty==0): EXCLUDED!
    --   #12662 Demonic Rune (ITEM_BOP): EXCLUDED!
    --   #12640 Lionheart Helm (ONLY in gear): EXCLUDED!
    --   #15407 Cured Rugged Hide (ONLY in guild): EXCLUDED!
    --   #7080  Essence of Water (uncosted farmed stock, no GAK, +15% vs 7D): MUST qualify fairly!
    ingestCustomSnapshot(sellEcon, PRE_LAUNCH_NOW, {
        items = {
            { id = 14047, spot = 12000,  mkt = 10000,  hist = 9500,   qty = 200, vel = 300,
              h7d = { 9500, 9600, 9800, 9900, 10000, 10200, 11000, 12000 } },
            { id = 8838,  spot = 12000,  mkt = 10000,  hist = 9500,   qty = 150, vel = 200 },
            { id = 13468, spot = 510000, mkt = 550000, hist = 540000, qty = 40,  vel = 80 },
            { id = 13510, spot = 280000, mkt = 320000, hist = 310000, qty = 60,  vel = 90 },
            { id = 16203, spot = 45000,  mkt = 40000,  hist = 39000,  qty = 100, vel = 140 },
            { id = 14344, spot = 65000,  mkt = 58000,  hist = 56000,  qty = 80,  vel = 110 },
            { id = 7078,  spot = 180000, mkt = 180000, hist = 180000, qty = 60,  vel = 80 },
            { id = 12359, spot = 620,    mkt = 600,    hist = 600,    qty = 200, vel = 300 },
            { id = 12803, spot = 35000,  mkt = 32000,  hist = 30000,  qty = 0,   vel = 80 },
            { id = 12662, spot = 40000,  mkt = 35000,  hist = 35000,  qty = 50,  vel = 80 },
            { id = 12640, spot = 900000, mkt = 800000, hist = 800000, qty = 10,  vel = 20 },
            { id = 15407, spot = 250000, mkt = 220000, hist = 210000, qty = 40,  vel = 50 },
            { id = 7080,  spot = 115000, mkt = 100000, hist = 98000,  qty = 60,  vel = 90 },
        },
    })

    -- Multi-char inventory with ID-keyed boundBags/boundBank + name-keyed legacy fallback + lots + inTransit + gear + guild
    _G.MerchantMasterLedgerDB.inventory["Top20Sell-Horde-Forever-CharA"] = {
        econ = sellEcon,
        updatedAt = PRE_LAUNCH_NOW,
        bankAt = PRE_LAUNCH_NOW,
        mailAt = PRE_LAUNCH_NOW,
        -- #14047 CharA: bags=20 (boundBags=5 -> 15 ready), bank=30 (boundBank=10 -> 20 ready), mail=7 -> 42 + inTransit(8) + ah(10) = 60
        bags = { [14047] = 20, [13468] = 5, [13510] = 4, [16203] = 10, [14344] = 8, [7078] = 6, [12359] = 50, [12803] = 10, [12662] = 5, [7080] = 10 },
        bank = { [14047] = 30 },
        mail = { [14047] = 7 },
        boundBags = { [14047] = 5 },
        boundBank = { [14047] = 10 },
        gear = { [12640] = 1 },
    }
    -- CharB: #14047 bags=4, boundBags=10 -> clamped to 0 ready (MUST NOT subtract 6 from CharA!)
    -- Plus #8838 Sungrass in legacy MerchantMasterDB.chars with name-keyed boundBags/boundBank!
    _G.MerchantMasterLedgerDB.inventory["Top20Sell-Horde-Forever-CharB"] = {
        econ = sellEcon,
        updatedAt = PRE_LAUNCH_NOW,
        bankAt = PRE_LAUNCH_NOW,
        bags = { [14047] = 4 },
        boundBags = { [14047] = 10 },
    }
    _G.MerchantMasterDB.chars["Top20Sell-Horde-Forever-CharLegacy"] = {
        name = "CharLegacy",
        econ = sellEcon,
        bags = { ["Sungrass"] = 25 },
        bank = { ["Sungrass"] = 15 },
        boundBags = { ["Sungrass"] = 10 },
        boundBank = { ["Sungrass"] = 5 },
    }
    _G.MerchantMasterLedgerDB.lots["Top20Sell-Horde-Forever-CharA"] = {
        [14047] = { { qty = 10, buyout = 12000 } },
    }
    _G.MerchantMasterLedgerDB.inTransitMail = {
        { econ = sellEcon, toChar = "Top20Sell-Horde-Forever-CharA", expiresAt = PRE_LAUNCH_NOW + 3600, items = { [14047] = 8 } },
    }
    _G.MerchantMasterLedgerDB.guildInventory = {
        ["TestGuild"] = { econ = sellEcon, updatedAt = PRE_LAUNCH_NOW, tabItems = { [15407] = 12 } },
    }
    if Inv then Inv.version = (Inv.version or 0) + 1 end

    -- Seed GAKs via StockPortfolioModel:
    --   #16203 -> manualGAK = 0 (free manual)
    --   #14344 -> manualGAK = 30000c (3.00g -> profitable!)
    --   #7078  -> manualGAK = 250000c (25.00g -> underwater vs 18.00g spot -> held!)
    --   #13468 -> manualGAK = 550000c (55.00g -> underwater, BUT AT NPC CAP overrides hold!)
    local revBefore = StockModel._mutationRev
    StockModel.SetManualGAK(16203, 0, sellEcon)
    StockModel.SetManualGAK(14344, 30000, sellEcon)
    StockModel.SetManualGAK(7078, 250000, sellEcon)
    StockModel.SetManualGAK(13468, 550000, sellEcon)
    check(StockModel._mutationRev == revBefore + 4,
        "StockPortfolioModel._mutationRev incremented on each SetManualGAK")

    -- Verify Analytics.Inventory breakdown directly for per-char bound subtraction + legacy name-keyed fallback
    local bd14047 = Inv.GetItemBreakdown(14047, sellEcon)
    check(bd14047.bags == 24 and bd14047.bank == 30 and bd14047.mail == 7 and bd14047.inTransit == 8 and bd14047.ah == 10,
        "Inventory breakdown preserves raw bags/bank/mail/inTransit/ah totals")
    check(bd14047.boundBags == 15 and bd14047.boundBank == 10 and bd14047.readyBags == 15 and bd14047.readyBank == 20
        and bd14047.sellable == 60 and bd14047.total == 79,
        string.format("Inventory per-char bound clamp exact (readyBags=%s readyBank=%s sellable=%d total=%d)",
            tostring(bd14047.readyBags), tostring(bd14047.readyBank), bd14047.sellable or -1, bd14047.total or -1))
    local bd8838 = Inv.GetItemBreakdown(8838, sellEcon)
    check(bd8838.bags == 25 and bd8838.bank == 15 and bd8838.boundBags == 10 and bd8838.boundBank == 5
        and bd8838.readyBags == 15 and bd8838.readyBank == 10 and bd8838.sellable == 25,
        string.format("Inventory name-keyed legacy boundBags/boundBank fallback exact (sellable=%d expected 25)",
            bd8838.sellable or -1))

    local sellSnap = Top20.BuildTop20Snapshot({ econKey = sellEcon, now = PRE_LAUNCH_NOW })

    -- Verify inventory aggregation & P1-4 tooltip per-char bucket sum parity on #14047 and #8838
    local sRune = findRowByID(sellSnap.sellRows, 14047)
    check(sRune ~= nil and sRune.qty == 60 and sRune.sellableQty == 60
        and sRune.readyBags == 15 and sRune.readyBank == 20
        and sRune.boundBags == 15 and sRune.boundBank == 10 and sRune.mail == 7 and sRune.inTransit == 8 and sRune.ah == 10,
        "Sell Top 20 aggregates bags+bank+mail+inTransit+ah minus per-char boundBags/boundBank (#14047 qty=60, readyBags=15, readyBank=20)")
    check(approxEq(sRune.netStackG, 60 * 1.20 * 0.95, 0.02),
        "Sell #14047 netStackG = 60 * 1.20 * 0.95 = 68.40g (got " .. tostring(sRune.netStackG) .. ")")
    verifyCleanTipLines(sRune.tipLines, "Sell #14047")
    check(type(sRune.tipLines[1]) == "string"
        and sRune.tipLines[1]:find("60 tradable (15 bags, 20 bank, 7 mail, 8 in transit, 10 listed)", 1, true) ~= nil,
        "P1-4: Sell #14047 tooltip bucket sum matches per-char readyBags/readyBank == 60 (got '"
        .. tostring(sRune.tipLines[1]) .. "')")

    local sSun = findRowByID(sellSnap.sellRows, 8838)
    check(sSun ~= nil and sSun.qty == 25 and sSun.boundBags == 10 and sSun.boundBank == 5,
        "Sell Top 20 applies name-keyed legacy boundBags/boundBank fallback (#8838 qty=25)")

    -- Verify exclusions: gear (#12640), guild (#15407), BoP (#12662), unlisted (#12803), vendor-loss (#12359)
    check(findRowByID(sellSnap.sellRows, 12640) == nil, "Sell Top 20 excludes equipped gear-only item #12640")
    check(findRowByID(sellSnap.sellRows, 15407) == nil, "Sell Top 20 excludes guild-bank-only item #15407")
    check(findRowByID(sellSnap.sellRows, 12662) == nil, "Sell Top 20 excludes ITEM_BOP #12662")
    check(findRowByID(sellSnap.sellRows, 12803) == nil, "Sell Top 20 excludes unlisted qty==0 #12803")
    check(findRowByID(sellSnap.sellRows, 12359) == nil and sellSnap.meta.vendorLossCount >= 1,
        "Sell Top 20 excludes vendor-loss item #12359 and increments meta.vendorLossCount ("
        .. tostring(sellSnap.meta.vendorLossCount) .. ")")

    -- Verify AT NPC CAP overrides pre-LAUNCH dip AND underwater GAK!
    local sLotus = findRowByID(sellSnap.sellRows, 13468)
    check(sLotus ~= nil and sLotus.isAtCap == true and sLotus.winText == "AT NPC CAP" and sLotus.winTone == "at_cap",
        "Sell #13468 AT NPC CAP overrides pre-event dip & underwater GAK (got "
        .. tostring(sLotus and sLotus.winText) .. ")")

    -- Verify dipped pre-LAUNCH consumable (#13510) AND underwater item (#7078) are HELD (zero HOLD filler in sellRows!)
    check(findRowByID(sellSnap.sellRows, 13510) == nil,
        "Dipped pre-LAUNCH consumable #13510 excluded from sellRows")
    check(findRowByID(sellSnap.sellRows, 7078) == nil,
        "Underwater manual-GAK item #7078 excluded from sellRows")
    check(sellSnap.meta.heldSellCount == 2 and type(sellSnap.meta.heldReasonSummary) == "string",
        "meta.heldSellCount == 2 with heldReasonSummary (got count=" .. tostring(sellSnap.meta.heldSellCount)
        .. ", summary=" .. tostring(sellSnap.meta.heldReasonSummary) .. ")")
    for i = 1, #sellSnap.sellRows do
        local wt = tostring(sellSnap.sellRows[i].winText or ""):upper()
        check(not wt:find("HOLD", 1, true), "Zero HOLD filler inside sellRows[" .. i .. "] (got " .. wt .. ")")
    end

    -- Verify manualGAK == 0 handling without 0/0 NaN/Inf
    local sFree = findRowByID(sellSnap.sellRows, 16203)
    check(sFree ~= nil and sFree.isFreeManual == true and sFree.gakG == 0 and sFree.breakEvenSellG == 0
        and sFree.netProfitPct == nil and approxEq(sFree.netProfitTotalG, sFree.netStackG, 0.02),
        "manualGAK == 0 sets isFreeManual=true, gakG=0, breakEvenSellG=0, netProfitPct=nil (no 0/0)")
    local foundFreeTip = false
    for _, ln in ipairs(sFree.tipLines or {}) do
        if ln:find("Avg Cost: Free (0g manual)", 1, true) then foundFreeTip = true end
    end
    check(foundFreeTip, "manualGAK == 0 tooltip renders 'Avg Cost: Free (0g manual)'")

    -- Verify profitable verified manual GAK vs fair uncosted farmed stock
    local sProfit = findRowByID(sellSnap.sellRows, 14344)
    check(sProfit ~= nil and sProfit.gakSource == "manual" and approxEq(sProfit.gakG, 3.00, 0.01)
        and sProfit.netProfitPct ~= nil and sProfit.netProfitPct > 100.0
        and sProfit.scoreBreakdown and sProfit.scoreBreakdown.gakMod > 0,
        "Profitable manual GAK computes positive netProfitPct and +gakMod bonus")
    local sFarmed = findRowByID(sellSnap.sellRows, 7080)
    check(sFarmed ~= nil and sFarmed.gakSource == "none" and sFarmed.gakG == nil
        and sFarmed.scoreBreakdown and sFarmed.scoreBreakdown.gakMod == 0,
        "Uncosted farmed stock #7080 scores fairly (gakMod=0) and ranks in sellRows")
    verifyCleanTipLines(sFarmed.tipLines, "Sell farmed #7080")

    -- Verify cache auto-invalidates when StockPortfolioModel._mutationRev changes (SetManualGAK)
    local snapCached = Top20.BuildTop20Snapshot({ econKey = sellEcon, now = PRE_LAUNCH_NOW })
    check(snapCached == sellSnap, "Second BuildTop20Snapshot hits cache")
    StockModel.SetManualGAK(7078, 100000, sellEcon) -- lower #7078 GAK from 25g -> 10g (now profitable!)
    local snapAfterGak = Top20.BuildTop20Snapshot({ econKey = sellEcon, now = PRE_LAUNCH_NOW })
    check(snapAfterGak ~= sellSnap, "SetManualGAK bumps _mutationRev and invalidates Top 20 cache automatically")
    check(findRowByID(snapAfterGak.sellRows, 7078) ~= nil,
        "Lowering #7078 manual GAK from underwater to profitable promotes it into sellRows")

    -- Verify pre-DMF dipped direct turn-in mat (#14047 Runecloth) is held 15h before Mulgore DMF opens,
    -- whereas during LIVE DMF it gets the +18 live-event catalyst boost!
    local preDmfNow = DMF_LIVE_NOW - 7 * 86400 -- 2026-12-06 12:00 UTC (T-15h before Mulgore DMF)
    local dmfEcon = "Top20Dmf-Horde"
    resetInventoryState(dmfEcon)
    ingestCustomSnapshot(dmfEcon, preDmfNow, {
        items = {
            { id = 14047, spot = 8000, mkt = 10000, hist = 10000, qty = 200, vel = 300 }, -- -20% pre-DMF dip!
        },
    })
    _G.MerchantMasterLedgerDB.inventory["Top20Dmf-Horde-Forever-Banker"] = {
        econ = dmfEcon, updatedAt = preDmfNow, bags = { [14047] = 100 },
    }
    if Inv then Inv.version = (Inv.version or 0) + 1 end
    local dmfSnap = Top20.BuildTop20Snapshot({ econKey = dmfEcon, now = preDmfNow, force = true })
    check(#dmfSnap.sellRows == 0 and dmfSnap.meta.heldSellCount == 1,
        string.format("Dipped pre-DMF direct item #14047 is held out of sellRows (sell=%d, held=%d)",
            #dmfSnap.sellRows, dmfSnap.meta.heldSellCount or -1))

    -- During LIVE DMF (Dec 13 2026 12:00 UTC), #14047 at fair price gets live-event +18 boost and qualifies
    ingestCustomSnapshot(dmfEcon, DMF_LIVE_NOW, {
        items = {
            { id = 14047, spot = 10500, mkt = 10000, hist = 10000, qty = 200, vel = 300 },
        },
    })
    local dmfLiveSnap = Top20.BuildTop20Snapshot({ econKey = dmfEcon, now = DMF_LIVE_NOW, force = true })
    local rDmfLive = findRowByID(dmfLiveSnap.sellRows, 14047)
    check(rDmfLive ~= nil and rDmfLive.catalystIsLive == true and rDmfLive.scoreBreakdown.catalyst == 18.0,
        "During LIVE DMF, #14047 receives +18 live-event catalyst score and ranks in sellRows")

    -- Empty inventory state test
    resetInventoryState(dmfEcon)
    local emptyInvSnap = Top20.BuildTop20Snapshot({ econKey = dmfEcon, now = preDmfNow, force = true })
    check(#emptyInvSnap.sellRows == 0 and emptyInvSnap.meta.heldSellCount == 0 and emptyInvSnap.meta.ownedTotalCount == 0,
        "Empty inventory returns 0 sellRows and heldSellCount == 0")

    -- 4b. Code-Review P1 Regressions: P1-1 (-0.0%/-0.00g), P1-2 (AT NPC CAP when score<38), P1-3 (liveBank lrec.at override)
    -- P1-1a: fmtCompactG must never output "-0.00g" on tiny negative floats
    check(Top20.FormatCompactGold(-0.001) == "0.00g" and Top20.FormatCompactGold(-0.0049) == "0.00g",
        "P1-1: FormatCompactGold clamps tiny negatives to '0.00g' (got '"
        .. tostring(Top20.FormatCompactGold(-0.001)) .. "', '" .. tostring(Top20.FormatCompactGold(-0.0049)) .. "')")

    -- P1-1b: Near-zero vs7dPct (-0.02%) must format as '(0.0%)' (never '(-0.0%)') in both Buy & Sell tipLines
    local nzEcon = "Top20Nz-Horde"
    resetInventoryState(nzEcon)
    -- #13465 = 10g, #13466 = 10g -> #13452 craftCost = 40.05g >> 9.998g spot so #13452 qualifies as Buy CRAFT at -0.02% vs 10.000g 7D!
    -- #14047 at 99980c vs 100000c 7D (-0.02%) with profitable manual GAK (50000c) qualifies as Sell window!
    ingestCustomSnapshot(nzEcon, PRE_LAUNCH_NOW, {
        items = {
            { id = 13465, spot = 100000, mkt = 100000, hist = 100000, qty = 80, vel = 80 },
            { id = 13466, spot = 100000, mkt = 100000, hist = 100000, qty = 80, vel = 80 },
            { id = 13452, spot = 99980,  mkt = 100000, hist = 100000, qty = 40, vel = 60 },
            { id = 14047, spot = 99980,  mkt = 100000, hist = 100000, qty = 40, vel = 80 },
            -- P1-2: #13468 Black Lotus at 49.0g (>=47.5g net cap, isAtCap=true) after a 68.0g 7D spike (-27.94%,
            --   rangePct7d=0%, qty=1, low demSup -> raw score < 38.0!) MUST NOT be held out!
            { id = 13468, spot = 490000, mkt = 680000, hist = 680000, qty = 500, vel = 1,
              h7d = { 680000, 680000, 680000, 680000, 680000, 680000, 700000, 490000 } },
            -- P1-3: Unlisted qty==0 snapshot items (#16203 fresh liveBank lrec.at override; #14344 stale lrec.at must NOT override)
            { id = 16203, spot = 100000, mkt = 120000, hist = 120000, qty = 0,  vel = 80 },
            { id = 14344, spot = 100000, mkt = 120000, hist = 120000, qty = 0,  vel = 80 },
        },
    })
    _G.MerchantMasterDB.ahPrices[nzEcon] = {
        _scannedAt = PRE_LAUNCH_NOW + 120,
        [16203] = { price = 140000, listed = 25, at = PRE_LAUNCH_NOW + 120 }, -- strictly newer live scan!
        [14344] = { price = 140000, listed = 25, at = PRE_LAUNCH_NOW - 600 }, -- stale live scan!
    }
    _G.MerchantMasterLedgerDB.inventory["Top20Nz-Horde-Forever-Banker"] = {
        econ = nzEcon,
        updatedAt = PRE_LAUNCH_NOW,
        bags = { [14047] = 20, [13468] = 1, [16203] = 10, [14344] = 10 },
    }
    StockModel.SetManualGAK(14047, 50000, nzEcon)
    if Inv then Inv.version = (Inv.version or 0) + 1 end

    local nzSnap = Top20.BuildTop20Snapshot({ econKey = nzEcon, now = PRE_LAUNCH_NOW, force = true })
    local bNz = findRowByID(nzSnap.buyRows, 13452)
    check(bNz ~= nil and bNz.vs7dPct == -0.02 and bNz.belowMatVerified == false and bNz.edgeKind ~= "CRAFT",
        "P1-1 + Track D: flat-7D #13452 has vs7dPct=-0.02 via CATALYST and is rejected from 6-gate CRAFT <MATS")
    verifyCleanTipLines(bNz.tipLines, "P1-1 Buy near-zero")
    check(bNz.tipLines[1]:find("(0.0%)", 1, true) ~= nil,
        "P1-1: Buy tipLines[1] formats -0.02% as '(0.0%)' (got '" .. tostring(bNz.tipLines[1]) .. "')")

    local sNz = findRowByID(nzSnap.sellRows, 14047)
    check(sNz ~= nil and sNz.vs7dPct == -0.02, "P1-1: Sell #14047 has near-zero vs7dPct=-0.02")
    verifyCleanTipLines(sNz.tipLines, "P1-1 Sell near-zero")
    local sawZeroSellTip = false
    for _, ln in ipairs(sNz.tipLines or {}) do
        if ln:find("(0.0%)", 1, true) then sawZeroSellTip = true end
    end
    check(sawZeroSellTip, "P1-1: Sell tipLines formats -0.02% as '(0.0%)' with zero '(-0.0%)'")

    -- P1-2 assertion
    local sCapLow = findRowByID(nzSnap.sellRows, 13468)
    check(sCapLow ~= nil and sCapLow.isAtCap == true and sCapLow.winText == "AT NPC CAP" and sCapLow.score < 38.0,
        string.format("P1-2: AT NPC CAP #13468 surfaces in sellRows even when score < 38.0 (row=%s, score=%s)",
            tostring(sCapLow ~= nil), tostring(sCapLow and sCapLow.score)))

    -- P1-3 assertion
    local sLiveOv = findRowByID(nzSnap.sellRows, 16203)
    check(sLiveOv ~= nil and approxEq(sLiveOv.spotG, 14.0, 0.01),
        "P1-3: Newer liveBank lrec.at overrides unlisted qty==0 snapshot item #16203 (got "
        .. tostring(sLiveOv and sLiveOv.spotG) .. ")")
    check(findRowByID(nzSnap.sellRows, 14344) == nil,
        "P1-3: Stale liveBank lrec.at (< snapshot updatedAt) does NOT override unlisted #14344")
end

---------------------------------------------------------------------------------------------------
-- 5. UI & Shell Integration: Switcher, Persistence, Slash/API, Deep Dive Return, Sorts,
--    Responsive <1140 vs >=1140, Empty States, Zero Redraw/Hover Allocations, Hide() Tooltip
---------------------------------------------------------------------------------------------------
do
    local uiEcon = "Normal-Horde"
    resetInventoryState(uiEcon)

    -- Seed a clean snapshot producing multiple Buy & Sell rows (with steady 1H history for Buy rows)
    local uiItems = {
        { id = 13468, spot = 120000, mkt = 150000, hist = 150000, qty = 60,  vel = 120, h24 = mkSteadyH24(120000), depth = { { 120000, 12 }, { 155000, 48 } } },
        { id = 16203, spot = 32000,  mkt = 40000,  hist = 40000,  qty = 80,  vel = 160, h24 = mkSteadyH24(32000),  depth = { { 32000, 20 }, { 42000, 60 } } },
        { id = 14344, spot = 52000,  mkt = 65000,  hist = 65000,  qty = 60,  vel = 110, h24 = mkSteadyH24(52000),  depth = { { 52000, 15 }, { 68000, 45 } } },
        { id = 13444, spot = 20000,  mkt = 25000,  hist = 25000,  qty = 90,  vel = 180, h24 = mkSteadyH24(20000),  depth = { { 20000, 25 }, { 26000, 65 } } },
        { id = 14047, spot = 12000,  mkt = 10000,  hist = 9500,   qty = 200, vel = 300 },
        { id = 8838,  spot = 14000,  mkt = 11000,  hist = 10500,  qty = 140, vel = 210 },
        { id = 7080,  spot = 160000, mkt = 130000, hist = 125000, qty = 50,  vel = 90  },
        { id = 7078,  spot = 190000, mkt = 160000, hist = 155000, qty = 45,  vel = 75  },
        { id = 12363, spot = 510000, mkt = 480000, hist = 470000, qty = 35,  vel = 65  },
    }
    ingestCustomSnapshot(uiEcon, PRE_LAUNCH_NOW, { items = uiItems })

    _G.MerchantMasterLedgerDB.inventory["Normal-Horde-Forever-UITest"] = {
        econ = uiEcon,
        updatedAt = PRE_LAUNCH_NOW,
        bankAt = PRE_LAUNCH_NOW,
        bags = { [14047] = 80, [8838] = 50, [7080] = 12, [7078] = 8, [12363] = 4 },
    }
    if Inv then Inv.version = (Inv.version or 0) + 1 end
    Top20.Invalidate()

    -- Open Goblin Finance via host & verify 3-button switcher View 1 | View 2 | Top 20
    app.setTab("goblin_finance")
    local gfView = app.ensureGoblinFinanceView()
    check(gfView ~= nil, "app.ensureGoblinFinanceView creates Goblin Finance shell")
    check(gfView._segBtns and gfView._segBtns.view1 and gfView._segBtns.view2 and gfView._segBtns.top20,
        "Shell switcher exposes View 1, View 2, and Top 20 buttons")
    check(gfView._segTrack and gfView._segTrack:GetWidth() == 184,
        "Shell switcher track width expanded to 184px (got " .. tostring(gfView._segTrack and gfView._segTrack:GetWidth()) .. ")")

    -- Switch to Top 20 via switcher click & verify db.goblinFinanceView persistence
    gfView._segBtns.top20:GetScript("OnClick")(gfView._segBtns.top20)
    check(gfView._activeView == "top20" and gfView._mode == "main",
        "Clicking Top 20 switcher activates top20 view")
    check(_G.MerchantMasterDB.goblinFinanceView == "top20",
        "db.goblinFinanceView persists 'top20'")

    -- Verify a fresh shell instance restores saved 'top20' view from MerchantMasterDB
    local tmpParent = CreateFrame("Frame", nil, _G.UIParent)
    tmpParent:SetSize(1320, 780)
    local restoredShell = Shell.Create(tmpParent, {
        getSnapshotOpts = function() return { econKey = uiEcon, now = PRE_LAUNCH_NOW } end,
    })
    check(restoredShell._activeView == "top20",
        "New GoblinFinanceUI instance restores persisted db.goblinFinanceView == 'top20'")
    restoredShell:Hide()
    tmpParent:Hide()

    -- Verify slash command `/mm gf top20`, aliases (`top`, `3`, `opportunities`), and MerchantMasterAPI
    if app.panel and app.panel.Show then
        app.panel:Show()
    end
    gfView:Hide()
    gfView:SetView("view1")
    check(gfView._activeView == "view1", "Reset shell to view1 before slash test")
    _G.SlashCmdList.MERCHANTMASTER("gf top20")
    check(app.activeTab == "goblin_finance" and gfView._activeView == "top20",
        "Slash '/mm gf top20' opens Goblin Finance on Top 20")

    for _, alias in ipairs({ "top", "3", "opportunities" }) do
        gfView:Hide()
        gfView:SetView("view1")
        app.openGoblinFinance(alias)
        check(gfView._activeView == "top20", "app.openGoblinFinance('" .. alias .. "') routes to top20")
    end
    gfView:Show()

    check(type(_G.MerchantMasterAPI) == "table"
        and type(_G.MerchantMasterAPI.SetTab) == "function"
        and type(_G.MerchantMasterAPI.GetOwnedCountsByID) == "function",
        "MerchantMasterAPI exposes SetTab and GetOwnedCountsByID")
    _G.MerchantMasterAPI.SetTab("goblin_finance")
    check(app.activeTab == "goblin_finance", "MerchantMasterAPI.SetTab('goblin_finance') activates Goblin Finance")

    local t20 = gfView._views.top20
    check(t20 ~= nil and t20._snapshot ~= nil and t20._snap == t20._snapshot and t20:GetSnapshot() == t20._snapshot,
        "Top 20 child view created and keeps _snapshot/_snap/GetSnapshot() synced")
    check(#t20._snapshot.buyRows >= 3 and #t20._snapshot.sellRows >= 3,
        string.format("UI fixture rendered >=3 buy (%d) and >=3 sell (%d) rows",
            #t20._snapshot.buyRows, #t20._snapshot.sellRows))

    -- Verify clicking a Buy row opens Deep Dive with '<- Top 20' back button and returns cleanly
    local buyRow1 = t20.buyRows[1]
    local buyRow1ID = buyRow1._rowData and buyRow1._rowData.itemID
    check(buyRow1:IsShown() and buyRow1ID ~= nil, "Buy row #1 is shown with bound _rowData")
    buyRow1:GetScript("OnClick")(buyRow1)
    check(gfView._mode == "deepdive" and gfView._deepReturnView == "top20" and gfView._deepTarget == buyRow1ID,
        "Clicking Buy row #1 opens Deep Dive for itemID=" .. tostring(buyRow1ID) .. " with returnView='top20'")
    check(gfView._backBtn:IsShown() and gfView._backBtn._txt:GetText() == "<- Top 20",
        "Deep Dive back button shows '<- Top 20' (got '" .. tostring(gfView._backBtn._txt:GetText()) .. "')")
    gfView._backBtn:GetScript("OnClick")(gfView._backBtn)
    check(gfView._mode == "main" and gfView._activeView == "top20",
        "Clicking '<- Top 20' returns cleanly to Top 20 view")

    -- Verify clicking a Sell row opens Deep Dive with '<- Top 20' back button and returns cleanly
    local sellRow1 = t20.sellRows[1]
    local sellRow1ID = sellRow1._rowData and sellRow1._rowData.itemID
    check(sellRow1:IsShown() and sellRow1ID ~= nil, "Sell row #1 is shown with bound _rowData")
    sellRow1:GetScript("OnClick")(sellRow1)
    check(gfView._mode == "deepdive" and gfView._deepReturnView == "top20" and gfView._deepTarget == sellRow1ID,
        "Clicking Sell row #1 opens Deep Dive for itemID=" .. tostring(sellRow1ID) .. " with returnView='top20'")
    check(gfView._backBtn._txt:GetText() == "<- Top 20",
        "Sell row Deep Dive back button shows '<- Top 20'")
    gfView:BackFromDeepDive()
    check(gfView._mode == "main" and gfView._activeView == "top20",
        "BackFromDeepDive returns cleanly to Top 20 view")

    -- Verify responsive >= 1140px dual cards fit all 20 rows without scroll
    for _, dims in ipairs({ { 1140, 686 }, { 1320, 740 }, { 1600, 916 } }) do
        local w, h = dims[1], dims[2]
        t20:Layout(w, h)
        check(not t20._isNarrow and not t20.narrowBar:IsShown(),
            string.format("%dx%d (>=1140) hides narrow BUY|SELL bar", w, h))
        check(t20.buyCard:IsShown() and t20.sellCard:IsShown(),
            string.format("%dx%d (>=1140) displays both Buy and Sell cards side-by-side", w, h))
        check(t20._rowH >= 22 and t20._rowH <= 32,
            string.format("%dx%d rowH clamped in [22,32] (got %d)", w, h, t20._rowH or -1))
        local wrapH = t20.buyCard._rowsWrap:GetHeight()
        check(20 * t20._rowH <= wrapH + 2,
            string.format("%dx%d fits all 20 rows inside rowsWrap (20*%d=%d <= %d)", w, h, t20._rowH, 20 * t20._rowH, wrapH))
    end

    -- Verify responsive < 1140px narrow toggle BUY | SELL
    t20:Layout(1020, 686)
    check(t20._isNarrow == true and t20.narrowBar:IsShown(),
        "1020x686 (<1140) activates narrow BUY | SELL switcher bar")
    check(t20.buyCard:IsShown() and not t20.sellCard:IsShown(),
        "Narrow mode defaults to Buy card shown & Sell card hidden")
    t20.narrowSellBtn:GetScript("OnClick")(t20.narrowSellBtn)
    check(not t20.buyCard:IsShown() and t20.sellCard:IsShown() and t20._narrowTab == "sell",
        "Clicking narrow SELL button swaps to Sell card")
    t20.narrowBuyBtn:GetScript("OnClick")(t20.narrowBuyBtn)
    check(t20.buyCard:IsShown() and not t20.sellCard:IsShown() and t20._narrowTab == "buy",
        "Clicking narrow BUY button swaps back to Buy card")

    -- Restore wide layout
    t20:Layout(1320, 740)

    -- Verify ALL 6 Buy + ALL 6 Sell column sorts asc/desc + nil-field edge cases + right-click reset
    -- Inject a nil vs7dPct/demSup row in a direct-snap test first to stress-test comparator nil safety
    local savedSnap = t20:GetSnapshot()
    local sortStressSnap = {
        viewKey = "top20",
        dataMode = "live",
        buyRows = {
            { rank = 1, itemID = 101, name = "Alpha Herb",  score = 80, spotG = 5.0,  vs7dPct = nil,   demSup = nil, turnoverG = 400, edgeKind = "DIP",      edgeText = "DIP -10%",   edgeRank = 1 },
            { rank = 2, itemID = 102, name = "Beta Flask",  score = 90, spotG = 20.0, vs7dPct = -15.0, demSup = 2.5, turnoverG = 900, edgeKind = "FLIP",     edgeText = "FLIP +5g",   edgeRank = 6 },
            { rank = 3, itemID = 103, name = "Gamma Cloth", score = 70, spotG = 1.0,  vs7dPct = 0.0,   demSup = 0.8, turnoverG = 200, edgeKind = "CATALYST", edgeText = "RAID BUY",   edgeRank = 4 },
            { rank = 4, itemID = 104, name = "Delta Shard", score = 75, spotG = 9.8,  vs7dPct = -2.0,  demSup = 1.5, turnoverG = 550, edgeKind = "TECH",     edgeText = "BUY TREND",  edgeRank = 3, tech1HVerdict = "BUY", trend7dPct = 4.2 },
        },
        sellRows = {
            { rank = 1, itemID = 201, name = "Alpha Stock", score = 85, qty = 20, spotG = 5.0,  vs7dPct = nil,  netStackG = 95.0,  winText = "AT NPC CAP", winTone = "at_cap", winRank = 4, isAtCap = true },
            { rank = 2, itemID = 202, name = "Beta Stock",  score = 75, qty = 50, spotG = 12.0, vs7dPct = 18.0, netStackG = 570.0, winText = "PRIME SELL", winTone = "prime",  winRank = 3 },
            { rank = 3, itemID = 203, name = "Gamma Stock", score = 55, qty = 10, spotG = 3.0,  vs7dPct = 4.0,  netStackG = 28.5,  winText = "SELL NOW",   winTone = "sell",   winRank = 2 },
        },
        meta = { totalRealmItems = 100, heldSellCount = 0 },
    }
    t20:SetData(sortStressSnap)

    for _, group in ipairs({ { "buy", t20.buyColBtns, t20.buyCard }, { "sell", t20.sellColBtns, t20.sellCard } }) do
        local kind, btns, card = group[1], group[2], group[3]
        for i = 1, #btns do
            local btn = btns[i]
            local colKey = btn._colDef and btn._colDef.key or ("col" .. i)
            for pass = 1, 3 do
                local okS, errS = pcall(btn:GetScript("OnClick"), btn, "LeftButton")
                check(okS, string.format("Top 20 %s sort %s pass %d succeeds without Lua error: %s",
                    kind, colKey, pass, tostring(errS)))
                local txt = stripWoWColors(btn._txt:GetText())
                check(txt:find(" v", 1, true) ~= nil or txt:find(" ^", 1, true) ~= nil,
                    string.format("Top 20 %s sorted header %s renders ASCII ' v'/' ^' arrow (got '%s')", kind, colKey, txt))
            end
        end
        -- Right-click resets sort to default rank ('score' desc)
        local okR, errR = pcall(btns[1]:GetScript("OnClick"), btns[1], "RightButton")
        check(okR, "Top 20 " .. kind .. " right-click header reset succeeds: " .. tostring(errR))
        if kind == "buy" then
            check(t20._buySortKey == "score" and t20._buySortDir == -1, "Buy sort reset to score desc")
        else
            check(t20._sellSortKey == "score" and t20._sellSortDir == -1, "Sell sort reset to score desc")
        end
        -- Also verify Reset Rank button when sorted by another column
        btns[2]:GetScript("OnClick")(btns[2], "LeftButton")
        check(card._resetBtn:IsShown(), "Top 20 " .. kind .. " shows Reset Rank button on custom sort")
        card._resetBtn:GetScript("OnClick")(card._resetBtn)
        check(not card._resetBtn:IsShown(), "Top 20 " .. kind .. " Reset Rank restores default rank sort")
    end

    -- Verify exact Empty-State Strings in UI (Buy empty, Sell all-held, Sell zero-stock)
    t20:SetData({
        viewKey = "top20",
        dataMode = "live",
        buyRows = {},
        sellRows = {},
        meta = { totalRealmItems = 50, heldSellCount = 4 },
    })
    check(t20.buyCard._emptyFs:IsShown()
        and t20.buyCard._emptyFs:GetText() == "No qualified buy opportunities found (all scanned items failed liquidity, fee-trap, or NPC cap filters).",
        "Buy empty state renders exact spec string (got '" .. tostring(t20.buyCard._emptyFs:GetText()) .. "')")
    check(t20.sellCard._emptyFs:IsShown()
        and t20.sellCard._emptyFs:GetText() == "All 4 owned items are currently dipped, below cost, or ahead of an event -- holding beats dumping right now.",
        "Sell all-held empty state renders exact spec string (got '" .. tostring(t20.sellCard._emptyFs:GetText()) .. "')")

    t20:SetData({
        viewKey = "top20",
        dataMode = "live",
        buyRows = {},
        sellRows = {},
        meta = { totalRealmItems = 50, heldSellCount = 0 },
    })
    check(t20.sellCard._emptyFs:IsShown()
        and t20.sellCard._emptyFs:GetText() == "No owned tradable items with live AH prices found across this economy.",
        "Sell zero-stock empty state renders exact spec string (got '" .. tostring(t20.sellCard._emptyFs:GetText()) .. "')")

    -- P2-3 UI regression: footer 'Top 20 Est. Net Payout' sums ONLY displayed rows 1..20 (never row 21+)
    local sell25 = {}
    for k = 1, 25 do
        sell25[k] = {
            rank = k, itemID = 5000 + k, name = "Stock Item " .. k,
            score = 90 - k, qty = 1, spotG = 10.0, vs7dPct = 10.0,
            netStackG = (k <= 20) and 10.0 or 1000.0,
            winText = "SELL NOW", winTone = "sell", winRank = 2,
        }
    end
    t20:SetData({ viewKey = "top20", dataMode = "live", buyRows = {}, sellRows = sell25, meta = { heldSellCount = 0 } })
    local ft20 = tostring(t20.sellCard._ftLeft:GetText() or "")
    check(ft20:find("Top 20 Est. Net Payout: 200.0g", 1, true) ~= nil,
        "P2-3: Sell footer sums only displayed rows 1..20 (200.0g, excluding row 21..25; got '" .. ft20 .. "')")

    -- Restore real snapshot for zero-allocation & Hide() tooltip checks
    t20:SetData(savedSnap)
    t20:Render()

    -- Verify ZERO frame or region allocations across repeated Render, Layout, Sort, Narrow Toggle, and Row Hovers
    local framesBefore = #createdFrames
    local regionsBefore = countAllRegions()
    for _ = 1, 2 do
        t20:Layout(1320, 740)
        t20:Render()
        t20:Layout(1020, 686)
        t20.narrowSellBtn:GetScript("OnClick")(t20.narrowSellBtn)
        t20.narrowBuyBtn:GetScript("OnClick")(t20.narrowBuyBtn)
        t20:Layout(1320, 740)
        for i = 1, 6 do
            t20.buyColBtns[i]:GetScript("OnClick")(t20.buyColBtns[i], "LeftButton")
            t20.sellColBtns[i]:GetScript("OnClick")(t20.sellColBtns[i], "LeftButton")
        end
        t20.buyColBtns[1]:GetScript("OnClick")(t20.buyColBtns[1], "RightButton")
        t20.sellColBtns[1]:GetScript("OnClick")(t20.sellColBtns[1], "RightButton")
        for _, r in ipairs({ t20.buyRows[1], t20.buyRows[2], t20.sellRows[1], t20.sellRows[2] }) do
            if r:IsShown() then
                r:GetScript("OnEnter")(r)
                r:GetScript("OnLeave")(r)
            end
        end
    end
    local framesAfter = #createdFrames
    local regionsAfter = countAllRegions()
    check(framesAfter == framesBefore,
        string.format("Zero frame allocations on Top 20 redraw/layout/sort/hover (before=%d, after=%d)", framesBefore, framesAfter))
    check(regionsAfter == regionsBefore,
        string.format("Zero region allocations on Top 20 redraw/layout/sort/hover (before=%d, after=%d)", regionsBefore, regionsAfter))

    -- Verify Hide() hides GameTooltip (both directly on Top20 view and via Shell)
    t20.buyRows[1]:GetScript("OnEnter")(t20.buyRows[1])
    check(_G.GameTooltip:IsShown(), "GameTooltip shown on Buy row hover before Top20:Hide()")
    t20:Hide()
    check(not _G.GameTooltip:IsShown(), "Top20:Hide() hides GameTooltip cleanly")
    t20:Show()

    t20.sellRows[1]:GetScript("OnEnter")(t20.sellRows[1])
    check(_G.GameTooltip:IsShown(), "GameTooltip shown on Sell row hover before Shell:Hide()")
    gfView:Hide()
    check(not _G.GameTooltip:IsShown(), "Shell:Hide() hides GameTooltip cleanly while on Top 20")
    gfView:Show()

    -- Verify zero runtime OnUpdate scripts across entire Top 20 subtree
    local onUpdateCount = 0
    local t20Root = t20:GetFrame()
    for i = 1, #createdFrames do
        local f = createdFrames[i]
        if f and isDescendantOf(f, t20Root) then
            if f.GetScript and f:GetScript("OnUpdate") ~= nil then
                onUpdateCount = onUpdateCount + 1
            end
        end
    end
    check(onUpdateCount == 0, "Zero runtime OnUpdate scripts across Top 20 widget subtree")

    -- Clean up state cleanly (hide panel first so snapshot clear skips hidden-tab UI recompute)
    gfView:Hide()
    if app.panel and app.panel.Hide then
        app.panel:Hide()
    end
    hostEnv.clearSyntheticSnapshots()
    resetInventoryState(uiEcon)
    gfView:SetView("view1")
end

---------------------------------------------------------------------------------------------------
-- 6. Live AH Refresh vs Hourly Snapshot Precedence & Open-Tab InvalidateItemPrices Sync (v3.7.7)
---------------------------------------------------------------------------------------------------
do
    local syncEcon = "Normal-Horde"
    resetInventoryState(syncEcon)
    local T = PRE_LAUNCH_NOW
    -- Seed 65 realm items:
    --   #12808 (Essence of Undeath) at 47s in snapshot (40s 7D) -> 75s (+87.5% vs 40s 7D) in liveBank qualifies cleanly for Sell Top 20!
    --   #13463 (Dreamfoil) at 47s in snapshot (1.00g 7D, stale 47s depth) -> 75s (-25% vs 1.00g 7D) in liveBank enters Buy Top 20 with hasRealDepth=false!
    --   #13465 (Mountain Silversage) at 90s in snapshot (1.00g 7D) -> 1.30g (+30% vs 1g 7D) in liveBank drops out of Buy Top 20!
    --   #13468 (Black Lotus) at 12.00g in snapshot (15.00g 7D) with STALE liveBank (at = T - 600) keeps 12.00g snapshot!
    local syncItems = {
        { id = 12808, spot = 4700,   mkt = 4000,   hist = 4000,   qty = 40, vel = 400, h24 = mkSteadyH24(4700),
          depth = { { 4700, 10 }, { 5000, 15 }, { 7500, 20 } } },
        { id = 13463, spot = 4700,   mkt = 8800,   hist = 8800,   qty = 40, vel = 300, h24 = mkSteadyH24(4700),
          depth = { { 4700, 10 }, { 5000, 15 }, { 9200, 15 } } },
        { id = 13465, spot = 9000,   mkt = 10000,  hist = 10000,  qty = 50, vel = 300, h24 = mkSteadyH24(9000),
          depth = { { 9000, 25 }, { 10500, 25 } } },
        { id = 13468, spot = 120000, mkt = 150000, hist = 150000, qty = 40, vel = 120, h24 = mkSteadyH24(120000),
          depth = { { 120000, 12 }, { 155000, 48 } } },
    }
    for extraId = 17000, 17064 do
        syncItems[#syncItems + 1] = { id = extraId, spot = 10000, mkt = 10000, hist = 10000, qty = 20, vel = 4 }
    end
    ingestCustomSnapshot(syncEcon, T, { items = syncItems })

    _G.MerchantMasterDB.ahPrices[syncEcon] = {
        _scannedAt = T + 180,
        [12808] = { price = 7500,  qty = 25, at = T + 180, absent = false }, -- 75s overrides 47s snapshot!
        [13463] = { price = 7500,  qty = 25, at = T + 180, absent = false }, -- 75s overrides 47s snapshot + skips stale 47s depth!
        [13465] = { price = 13000, qty = 30, at = T + 180, absent = false }, -- 1.30g (+30% vs 1g 7D) -> exits Buy
        [13468] = { price = 99000, qty = 15, at = T - 600, absent = false }, -- Stale live AH must NOT override newer snapshot
        [14344] = { price = 8000,  qty = 40, at = T + 180, absent = false }, -- Live-AH-only item not in parsedItems
    }
    _G.MerchantMasterLedgerDB.inventory["Normal-Horde-Forever-SyncTester"] = {
        econ = syncEcon,
        updatedAt = T,
        bags = { [12808] = 40, [13468] = 5 },
    }
    if Inv then Inv.version = (Inv.version or 0) + 1 end
    Top20.Invalidate()

    local syncSnap = Top20.BuildTop20Snapshot({ econKey = syncEcon, now = T + 180, force = true })
    local sellUndeath = findRowByID(syncSnap.sellRows, 12808)
    check(sellUndeath ~= nil and approxEq(sellUndeath.spotG, 0.75, 0.001) and approxEq(sellUndeath.mkt7dG, 0.40, 0.01),
        "Live AH refresh overrides 47s snapshot spot with 75s on #12808 while keeping 7D ref (got spot="
        .. tostring(sellUndeath and sellUndeath.spotG) .. ", mkt7d=" .. tostring(sellUndeath and sellUndeath.mkt7dG) .. ")")

    local buyDreamfoil = findRowByID(syncSnap.buyRows, 13463)
    check(buyDreamfoil ~= nil and approxEq(buyDreamfoil.spotG, 0.75, 0.001) and buyDreamfoil.hasRealDepth == false,
        "Buy pipeline uses 75s live AH price (never 47s) and skips stale snapshot depth when overridden by live AH (got spot="
        .. tostring(buyDreamfoil and buyDreamfoil.spotG) .. ", hasRealDepth=" .. tostring(buyDreamfoil and buyDreamfoil.hasRealDepth) .. ")")
    check(findRowByID(syncSnap.buyRows, 13465) == nil,
        "Buy pipeline excludes #13465 once live AH jumps from 90s to 1.30g (+30% vs 1g 7D)")

    local buyLotus = findRowByID(syncSnap.buyRows, 13468)
    check(buyLotus ~= nil and approxEq(buyLotus.spotG, 12.0, 0.01),
        "Stale live AH entry (at < snapshot updatedAt) does NOT override newer 12g snapshot on #13468 (got "
        .. tostring(buyLotus and buyLotus.spotG) .. ")")

    -- Verify live-AH-only item (14344 not in parsedItems) is still scanned by runBuyPipeline when parsedItems is non-empty
    check(syncSnap.meta.totalScanned == #syncItems + 1,
        string.format("runBuyPipeline scans live-AH-only #14344 alongside non-empty parsedItems (totalScanned=%d, expected=%d)",
            tonumber(syncSnap.meta.totalScanned) or -1, #syncItems + 1))

    -- Verify newer live AH absent=true hides #12808 from both Buy and Sell rows
    _G.MerchantMasterDB.ahPrices[syncEcon][12808] = { price = nil, qty = 0, absent = true, at = T + 240 }
    if ns.InvalidateItemPrices then ns.InvalidateItemPrices({ [12808] = true }) end
    Top20.Invalidate()
    local absentSnap = Top20.BuildTop20Snapshot({ econKey = syncEcon, now = T + 240, force = true })
    check(findRowByID(absentSnap.buyRows, 12808) == nil and findRowByID(absentSnap.sellRows, 12808) == nil,
        "Newer live AH absent=true hides #12808 from both Buy and Sell rows despite 47s snapshot entry")

    -- Verify open Goblin Finance Top 20 tab automatically re-renders on single-item InvalidateItemPrices without clearing uiPriceBank
    _G.MerchantMasterDB.ahPrices[syncEcon][12808] = { price = 4700, qty = 40, absent = false, at = T + 300 }
    if app.panel and app.panel.Show then app.panel:Show() end
    local gfView = app.ensureGoblinFinanceView()
    app.setTab("goblin_finance")
    gfView:SetView("top20")
    gfView:Render(true)
    local t20 = gfView._views.top20
    local beforeRow = findRowByID(t20:GetSnapshot().sellRows, 12808)
    check(beforeRow ~= nil and approxEq(beforeRow.spotG, 0.47, 0.001),
        "Open Top 20 renders initial 47s price on #12808 before single-item AH refresh")

    local bloomWipes = 0
    local origBloomInv = ns.DashboardBloombergModel and ns.DashboardBloombergModel.InvalidateCache
    if ns.DashboardBloombergModel then
        ns.DashboardBloombergModel.InvalidateCache = function(...)
            bloomWipes = bloomWipes + 1
            if origBloomInv then return origBloomInv(...) end
        end
    end
    local origTimerAfter = _G.C_Timer and _G.C_Timer.After
    if _G.C_Timer then
        _G.C_Timer.After = function(_, fn) fn() end
    end
    app.refreshScheduled = false
    _G.MerchantMasterDB.ahPrices[syncEcon][12808] = { price = 7500, qty = 25, absent = false, at = T + 360 }
    if ns.InvalidateItemPrices then ns.InvalidateItemPrices({ [12808] = true }) end
    if _G.C_Timer then
        _G.C_Timer.After = origTimerAfter
    end
    if ns.DashboardBloombergModel then ns.DashboardBloombergModel.InvalidateCache = origBloomInv end
    local afterRow = findRowByID(t20:GetSnapshot().sellRows, 12808)
    check(afterRow ~= nil and approxEq(afterRow.spotG, 0.75, 0.001),
        "Open Top 20 updates live to 75s on #12808 after InvalidateItemPrices (got "
        .. tostring(afterRow and afterRow.spotG) .. ")")
    check(bloomWipes == 0,
        "Single-item InvalidateItemPrices with open Top 20 does NOT broadcast-wipe unrelated DashboardBloombergModel (wipes="
        .. tostring(bloomWipes) .. ")")

    gfView:Hide()
    if app.panel and app.panel.Hide then app.panel:Hide() end
    app.uiPriceBank = nil
    hostEnv.clearSyntheticSnapshots()
    resetInventoryState(syncEcon)
    gfView:SetView("view1")
    app.setTab("dashboard")
end

-- =================================================================================================
-- 7. Phase 1 Audit Regressions: UI-015, UI-017, UI-018, UI-020, UI-021
-- =================================================================================================
do
    local T = PRE_LAUNCH_NOW

    -- UI-015: econ/economy aliases + reject "auto"/"tsm_alt"/"region" + case canonicalization
    local origResEcon = ns.ResolveEconKey
    local firstReq = "UNSET"
    local sawPlaceholder = false
    ns.ResolveEconKey = function(req)
        if firstReq == "UNSET" then firstReq = req end
        if type(req) == "string" then
            local lo = req:lower()
            if lo == "auto" or lo == "tsm_alt" or lo == "region" then
                sawPlaceholder = true
            end
        end
        if type(req) == "string" and req ~= "" then return req end
        return "Normal-Horde"
    end
    Top20.Invalidate()
    firstReq = "UNSET"
    sawPlaceholder = false
    local sAuto = Top20.BuildTop20Snapshot({ econ = "auto", now = T, force = true })
    check(sAuto.econKey == "Normal-Horde" and firstReq == nil and not sawPlaceholder,
        "UI-015: Top20 accepts opts.econ and rejects raw 'auto'")
    firstReq = "UNSET"
    sawPlaceholder = false
    local sReg = Top20.BuildTop20Snapshot({ economy = "region", now = T, force = true })
    check(sReg.econKey == "Normal-Horde" and firstReq == nil and not sawPlaceholder,
        "UI-015: Top20 accepts opts.economy and rejects raw 'region'")
    ns.ResolveEconKey = origResEcon

    -- UI-017: Live Top20 cache rolls over across 5-minute (300s) GetServerTime advance
    local origSrv = _G.GetServerTime
    local fakeSrv = T
    _G.GetServerTime = function() return fakeSrv end
    Top20.Invalidate()
    local tSnap1 = Top20.BuildTop20Snapshot({ econKey = "Normal-Horde" })
    fakeSrv = fakeSrv + 310
    local tSnap2 = Top20.BuildTop20Snapshot({ econKey = "Normal-Horde" })
    check(tSnap1 ~= tSnap2 and tSnap2.now == fakeSrv,
        "UI-017: Live Top20 cache invalidates across 5-minute clock rollover")
    _G.GetServerTime = origSrv

    -- UI-018: Live Show/Render refreshes on Inventory.version change without explicit SetData;
    --         Invalidate clears _snapshotOpts & invalidates model; Hide preserves other owners' tooltips
    local t20Parent = CreateFrame("Frame", nil, UIParent)
    t20Parent:SetSize(1200, 700)
    local t20View = Top20UI.Create(t20Parent, {
        getSnapshotOpts = function() return { econKey = "Normal-Horde", now = T } end,
    })
    t20View:Show()
    local snapBeforeInv = t20View:GetSnapshot()
    check(snapBeforeInv ~= nil and t20View._isDirectSnap == false,
        "UI-018: Live Top20 Show builds live snapshot with _isDirectSnap=false")
    if ns.Analytics and ns.Analytics.Inventory then
        ns.Analytics.Inventory.version = (ns.Analytics.Inventory.version or 0) + 1
    end
    t20View:Render()
    local snapAfterInv = t20View:GetSnapshot()
    check(snapAfterInv ~= nil and snapAfterInv ~= snapBeforeInv,
        "UI-018: Live Top20 Render refreshes stale snapshot when Inventory.version bumps")

    -- Direct snapshot stays preserved across Render() until invalidated
    local directSnap = { buyRows = {}, sellRows = {}, meta = { totalRealmItems = 10 } }
    t20View:SetData(directSnap, { econKey = "Normal-Horde", now = T })
    t20View:Render()
    check(t20View:GetSnapshot() == directSnap and t20View._isDirectSnap == true,
        "UI-018: Direct snapshot passed to SetData is preserved across Render()")
    local origT20Inv = Top20.Invalidate
    local t20InvCalls = 0
    Top20.Invalidate = function(...) t20InvCalls = t20InvCalls + 1; return origT20Inv(...) end
    t20View:Invalidate()
    Top20.Invalidate = origT20Inv
    check(t20InvCalls == 1 and t20View._snapshotOpts == nil and t20View._isDirectSnap == false,
        "UI-018: Top20:Invalidate() clears _snapshotOpts/_isDirectSnap and calls Top20.Invalidate()")

    -- Hide() does not dismiss another widget's GameTooltip when Top20 does not own it
    local otherOwner = CreateFrame("Button", nil, UIParent)
    _G.GameTooltip:SetOwner(otherOwner, "ANCHOR_RIGHT")
    _G.GameTooltip:SetText("Other View Tooltip")
    _G.GameTooltip:Show()
    t20View:Hide()
    check(_G.GameTooltip:IsShown(),
        "UI-018: Top20:Hide() preserves GameTooltip owned by another view")
    _G.GameTooltip:Hide()

    -- UI-020: priceMode gating ("snapshot" vs "live_ah") + liveBank mixed numeric/string key dedup
    local pmEcon = "PriceModeTest-Horde"
    local origSrcFn = ns.GetEffectivePriceSource
    _G.MerchantMasterDB = _G.MerchantMasterDB or {}
    _G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
    local prevPmBank = _G.MerchantMasterDB.ahPrices[pmEcon]

    -- Case 1: priceMode == "snapshot" with nil parsedItems and non-empty liveBank -> anchored mode, effUpdatedAt == 0
    hostEnv.clearSyntheticSnapshots()
    _G.MerchantMasterDB.ahPrices[pmEcon] = {
        _scannedAt = T + 500,
        [13468] = { price = 100000, qty = 20, marketValue = 150000, at = T + 500 },
    }
    ns.GetEffectivePriceSource = function() return "snapshot" end
    Top20.Invalidate()
    local snapOnly = Top20.BuildTop20Snapshot({ econKey = pmEcon, now = T + 600, force = true })
    check(snapOnly.dataMode == "anchored" and snapOnly.snapUpdatedAt == 0,
        "UI-020: priceMode='snapshot' with nil parsedItems ignores liveBank (dataMode="
        .. tostring(snapOnly.dataMode) .. ", updatedAt=" .. tostring(snapOnly.snapUpdatedAt) .. ")")

    -- Case 2: priceMode == "live_ah" with 65-item parsedItems and 2-item liveBank (plus duplicate string key!) -> totalRealmItems==2, 0 dup buyRows
    local pmItems = {}
    for i = 1, 65 do
        pmItems[i] = { id = 80000 + i, spotC = 10000, qty = 10, mktC = 10000, dailySold = 5 }
    end
    ingestCustomSnapshot(pmEcon, T, { items = pmItems })
    _G.MerchantMasterDB.ahPrices[pmEcon] = {
        _scannedAt = T + 700,
        [13468] = { price = 80000, qty = 25, marketValue = 150000, at = T + 700 },
        ["13468"] = { price = 80000, qty = 25, marketValue = 150000, at = T + 700 },
        [13463] = { price = 7000, qty = 30, marketValue = 12000, at = T + 700 },
    }
    ns.GetEffectivePriceSource = function() return "live_ah" end
    Top20.Invalidate()
    local liveOnly = Top20.BuildTop20Snapshot({ econKey = pmEcon, now = T + 750, force = true })
    check(liveOnly.dataMode == "live" and liveOnly.meta.totalRealmItems == 2 and liveOnly.snapUpdatedAt == (T + 700),
        "UI-020: priceMode='live_ah' counts only deduplicated liveBank items (totalRealmItems="
        .. tostring(liveOnly.meta.totalRealmItems) .. ", updatedAt=" .. tostring(liveOnly.snapUpdatedAt) .. ")")
    local seenBuy = {}
    local dupBuy = 0
    for i = 1, #(liveOnly.buyRows or {}) do
        local bid = liveOnly.buyRows[i].itemID
        if seenBuy[bid] then dupBuy = dupBuy + 1 end
        seenBuy[bid] = true
    end
    check(dupBuy == 0,
        "UI-020: Mixed numeric/string liveBank keys emit 0 duplicate buyRows (dups=" .. tostring(dupBuy) .. ")")

    ns.GetEffectivePriceSource = origSrcFn
    _G.MerchantMasterDB.ahPrices[pmEcon] = prevPmBank
    hostEnv.clearSyntheticSnapshots()

    -- UI-021: NaN score rows sort cleanly in Buy "edge" and Sell "window" columns without strict-weak-ordering error
    local nanVal = 0 / 0
    local nanSnap = {
        buyRows = {
            { itemID = 101, name = "Alpha", score = nanVal, edgeKind = "UNDERVALUED", spotG = 10, vs7dPct = -10 },
            { itemID = 102, name = "Beta",  score = 80,     edgeKind = "UNDERVALUED", spotG = 10, vs7dPct = -12 },
            { itemID = 103, name = "Gamma", score = nanVal, edgeKind = "UNDERVALUED", spotG = 10, vs7dPct = -15 },
            { itemID = 104, name = "Delta", score = 60,     edgeKind = "UNDERVALUED", spotG = 10, vs7dPct = -8  },
        },
        sellRows = {
            { itemID = 201, name = "SellA", score = nanVal, winTone = "prime", spotG = 20, qty = 5, netStackG = 95 },
            { itemID = 202, name = "SellB", score = 85,     winTone = "prime", spotG = 20, qty = 5, netStackG = 95 },
            { itemID = 203, name = "SellC", score = nanVal, winTone = "prime", spotG = 20, qty = 5, netStackG = 95 },
            { itemID = 204, name = "SellD", score = 55,     winTone = "prime", spotG = 20, qty = 5, netStackG = 95 },
        },
        meta = { totalRealmItems = 100 },
    }
    t20View:SetData(nanSnap)
    t20View:Show()
    local okSort, errSort = pcall(function()
        -- Column 6 is BUY EDGE / SELL WINDOW; click twice to test both desc and asc
        t20View.buyColBtns[6]:GetScript("OnClick")(t20View.buyColBtns[6], "LeftButton")
        t20View.buyColBtns[6]:GetScript("OnClick")(t20View.buyColBtns[6], "LeftButton")
        t20View.sellColBtns[6]:GetScript("OnClick")(t20View.sellColBtns[6], "LeftButton")
        t20View.sellColBtns[6]:GetScript("OnClick")(t20View.sellColBtns[6], "LeftButton")
    end)
    check(okSort, "UI-021: NaN scores sort safely in Buy 'edge' and Sell 'window' modes (err=" .. tostring(errSort) .. ")")
    t20View:Hide()
end

-- =================================================================================================
-- 8. Phase 2 Performance Regressions: UI-042 & UI-043
-- =================================================================================================
do
    local T = PRE_LAUNCH_NOW

    -- UI-042: H.runSellPipeline never eagerly calls StockPortfolioModel.GetItemStatsCache or Analytics.Model.Compute("items"),
    --         and lazily hydrates smart_avg/avg_buy on surviving <=20 sellRows ONLY from warm version-matched _statsCache.
    local p2SellEcon = "Top20P2Sell-Horde"
    resetInventoryState(p2SellEcon)
    ingestCustomSnapshot(p2SellEcon, T, {
        items = {
            { id = 14047, spot = 12000, mkt = 10000, hist = 9500, qty = 200, vel = 300 },
            { id = 7080,  spot = 115000, mkt = 100000, hist = 98000, qty = 60, vel = 90 },
        },
    })
    _G.MerchantMasterLedgerDB.inventory["Top20P2Sell-Horde-Forever-Char1"] = {
        econ = p2SellEcon,
        updatedAt = T,
        bags = { [14047] = 50, [7080] = 10 },
    }
    if Inv then Inv.version = (Inv.version or 0) + 1 end
    StockModel.Invalidate(p2SellEcon)

    local origGetStats = StockModel.GetItemStatsCache
    local getStatsCalls = 0
    StockModel.GetItemStatsCache = function(...)
        getStatsCalls = getStatsCalls + 1
        return origGetStats(...)
    end
    local AM = ns.Analytics and ns.Analytics.Model
    local origAMCompute = AM and AM.Compute
    local itemsComputeCalls = 0
    if AM and origAMCompute then
        AM.Compute = function(kind, ...)
            if kind == "items" then itemsComputeCalls = itemsComputeCalls + 1 end
            return origAMCompute(kind, ...)
        end
    end

    -- Case A: Cold _statsCache with uncosted farmed items -> 0 GetItemStatsCache / 0 Compute("items") calls
    if Store then Store.accountingVersion = (Store.accountingVersion or 0) + 1 end
    Top20.Invalidate()
    local coldSellSnap = Top20.BuildTop20Snapshot({ econKey = p2SellEcon, now = T, force = true })
    local rCold7080 = findRowByID(coldSellSnap.sellRows, 7080)
    check(rCold7080 ~= nil and rCold7080.gakSource == "none",
        "UI-042: Cold sell build keeps uncosted #7080 in sellRows with gakSource='none'")
    check(getStatsCalls == 0 and itemsComputeCalls == 0,
        string.format("UI-042: Cold sell build makes 0 GetItemStatsCache (%d) and 0 Compute('items') (%d) calls",
            getStatsCalls, itemsComputeCalls))

    -- Case B: Warm version-matched _statsCache hydrates smart_avg on surviving top-20 row with 0 GetItemStatsCache calls
    if Store then
        local invV = (Inv and Inv.version) or 0
        local dk = (type(Store.DayKey) == "function" and Store.DayKey()) or ""
        local curVer
        if Store.version ~= nil then
            curVer = tostring(Store.accountingVersion or Store.version) .. ":" .. tostring(invV) .. ":" .. tostring(dk)
        else
            curVer = "nil:" .. tostring(Store.accountingVersion) .. ":" .. tostring(invV) .. ":" .. tostring(dk)
        end
        StockModel._statsCache[p2SellEcon] = {
            [7080] = { smartAvgBuy = 80000, avgBuy = 75000 },
        }
        StockModel._statsCacheVer[p2SellEcon] = curVer
        Top20.Invalidate()
        local warmSellSnap = Top20.BuildTop20Snapshot({ econKey = p2SellEcon, now = T, force = true })
        local rWarm7080 = findRowByID(warmSellSnap.sellRows, 7080)
        check(getStatsCalls == 0 and itemsComputeCalls == 0,
            "UI-042: Warm _statsCache hydration makes 0 GetItemStatsCache/Compute('items') calls")
        check(rWarm7080 ~= nil and rWarm7080.gakSource == "smart_avg" and approxEq(rWarm7080.gakG, 8.0, 0.01)
            and rWarm7080.scoreBreakdown and rWarm7080.scoreBreakdown.gakMod == 0
            and rWarm7080.score == rCold7080.score,
            "UI-042: Warm _statsCache lazily hydrates smart_avg display fields without changing score or gakMod")
        local sawSmartTip = false
        for _, ln in ipairs(rWarm7080.tipLines or {}) do
            if ln:find("Avg Cost (recent buy avg):", 1, true) then sawSmartTip = true end
        end
        check(sawSmartTip, "UI-042: Hydrated smart_avg updates sell row tipLines cleanly")

        -- Case C: Stale _statsCacheVer after accountingVersion bump is ignored without triggering cold recompute
        Store.accountingVersion = (Store.accountingVersion or 0) + 1
        Top20.Invalidate()
        local staleSellSnap = Top20.BuildTop20Snapshot({ econKey = p2SellEcon, now = T, force = true })
        local rStale7080 = findRowByID(staleSellSnap.sellRows, 7080)
        check(getStatsCalls == 0 and itemsComputeCalls == 0,
            "UI-042: Stale _statsCacheVer after accountingVersion bump triggers 0 Compute('items') calls")
        check(rStale7080 ~= nil and rStale7080.gakSource == "none",
            "UI-042: Stale _statsCache is ignored instead of showing outdated smart_avg")
    end

    StockModel.GetItemStatsCache = origGetStats
    if AM and origAMCompute then AM.Compute = origAMCompute end
    StockModel.Invalidate(p2SellEcon)

    -- UI-043(a): BeginEval receives app.getUIPriceBank() for active economy and nil for foreign economy
    local origBegin = ns.BeginEval
    local seenEvalBanks = {}
    ns.BeginEval = function(bank)
        seenEvalBanks[#seenEvalBanks + 1] = bank or false
        return origBegin(bank)
    end
    local activeEcon = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey) or "Normal-Horde"
    Top20.Invalidate()
    Top20.BuildTop20Snapshot({ econKey = activeEcon, now = T, force = true })
    local firstActiveBank = seenEvalBanks[1]
    seenEvalBanks = {}
    Top20.Invalidate()
    Top20.BuildTop20Snapshot({ econKey = "ForeignOther-Alliance", now = T, force = true })
    local firstForeignBank = seenEvalBanks[1]
    ns.BeginEval = origBegin
    check(type(firstActiveBank) == "table" and firstActiveBank == app.uiPriceBank,
        "UI-043a: BuildTop20Snapshot passes app.getUIPriceBank() to ns.BeginEval for active economy")
    check(firstForeignBank == false,
        "UI-043a: BuildTop20Snapshot passes nil to ns.BeginEval for foreign economy (no cross-econ pollution)")

    -- UI-043(b,c,d): Velocity raw reader, hoisted GetSnapshotMeta (1x), skipped GetLocalVelocity on empty ahHistory,
    --                Stage 1 -> Stage 2 craft/sector caching, and scratch buffer reuse across varying Hist7d lengths.
    local p2Econ = "Top20P2Perf-Horde"
    resetInventoryState(p2Econ)
    _G.MerchantMasterDB.ahHistory = _G.MerchantMasterDB.ahHistory or {}
    local prevHistP2 = _G.MerchantMasterDB.ahHistory[p2Econ]
    _G.MerchantMasterDB.ahHistory[p2Econ] = nil

    -- Seed:
    --   #13465/#13466 reagents (10g each) -> #13452 craftCost = 40.05g
    --   #13452 crashing dayDropPct < -20% (prev day 35g, spot 25g -> -28.6%) saved by non-CD craft floor -> Stage 1 computes craft & sector!
    --   Items with varying Hist7d lengths (8 days -> 3 days -> 5 days) + velocity misses to test scratch buffers & meta/local-vel hoisting!
    ingestCustomSnapshot(p2Econ, T, {
        items = {
            { id = 13465, spot = 100000, mkt = 100000, hist = 100000, qty = 90, vel = 90,
              h7d = { 98000, 99000, 100000, 101000, 102000, 103000, 104000, 105000 } },
            { id = 13466, spot = 100000, mkt = 100000, hist = 100000, qty = 90, vel = 90,
              h7d = { 99000, 100000, 101000 } },
            { id = 13452, spot = 250000, mkt = 350000, hist = 350000, qty = 60, vel = 50,
              h7d = { 350000, 350000, 350000, 350000, 350000, 350000, 350000, 250000 },
              h24 = mkSteadyH24(250000) },
            { id = 8838,  spot = 60000, mkt = 100000, hist = 100000, qty = 60, vel = nil },
            { id = 8839,  spot = 60000, mkt = 100000, hist = 100000, qty = 60, vel = nil },
            { id = 8845,  spot = 60000, mkt = 100000, hist = 100000, qty = 60, vel = nil },
            { id = 16203, spot = 160000, mkt = 200000, hist = 200000, qty = 60, vel = 25,
              h7d = { 200000, 220000, 210000, 190000, 230000 },
              h24 = mkSteadyH24(160000), depth = { { 160000, 15 }, { 205000, 45 } } },
        },
    })

    local pr = ns.Pricing
    local ms = ns.MarketScan
    local origMeta = pr.GetSnapshotMeta
    local origVelPub = pr.GetItemSnapshotVelocity
    local origVelRaw = pr.GetItemSnapshotVelocityRaw
    local origLocalVel = ms and ms.GetLocalVelocity
    local gfmH = Model._top20Helpers
    local origCraftFn = gfmH.computeLiveRecipeCraft
    local origSectorFn = gfmH.inferSectorForItem

    local metaCalls, metaReadOnly = 0, 0
    local velPubCallsById, velRawCalls = {}, 0
    local localVelCalls, localVelCallsById = 0, {}
    local craftCallsById, sectorCallsById = {}, {}

    pr.GetSnapshotMeta = function(ek, ro)
        metaCalls = metaCalls + 1
        if ro == true then metaReadOnly = metaReadOnly + 1 end
        return origMeta(ek, ro)
    end
    if type(origVelRaw) == "function" then
        pr.GetItemSnapshotVelocityRaw = function(id, ek)
            velRawCalls = velRawCalls + 1
            return origVelRaw(id, ek)
        end
    end
    local origDefVel = pr._defaultGetItemSnapshotVelocity
    pr.GetItemSnapshotVelocity = function(id, ek, ro)
        velPubCallsById[id] = (velPubCallsById[id] or 0) + 1
        return origVelPub(id, ek, ro)
    end
    -- Keep _defaultGetItemSnapshotVelocity pointing to our spy so resolveVelocityReader treats it as unpatched
    if type(origVelRaw) == "function" then
        pr._defaultGetItemSnapshotVelocity = pr.GetItemSnapshotVelocity
    end
    if ms and origLocalVel then
        ms.GetLocalVelocity = function(id, ek)
            localVelCalls = localVelCalls + 1
            localVelCallsById[id] = (localVelCallsById[id] or 0) + 1
            return origLocalVel(id, ek)
        end
    end
    gfmH.computeLiveRecipeCraft = function(id, sg, ek)
        craftCallsById[id] = (craftCallsById[id] or 0) + 1
        return origCraftFn(id, sg, ek)
    end
    gfmH.inferSectorForItem = function(id)
        sectorCallsById[id] = (sectorCallsById[id] or 0) + 1
        return origSectorFn(id)
    end

    Top20.Invalidate()
    local p2Snap = Top20.BuildTop20Snapshot({ econKey = p2Econ, now = T, force = true })

    check(metaCalls == 1 and metaReadOnly == 1,
        string.format("UI-043b: GetSnapshotMeta hoisted to 1 readOnly call per snapshot (calls=%d, ro=%d)", metaCalls, metaReadOnly))
    if type(origVelRaw) == "function" then
        check(velRawCalls == 7
            and (velPubCallsById[8838] or 0) == 0
            and (velPubCallsById[8839] or 0) == 0
            and (velPubCallsById[8845] or 0) == 0,
            string.format("UI-043b: Stage 1 uses zero-alloc GetItemSnapshotVelocityRaw across all 7 items (raw=%d, stage1-only pub=%d/%d/%d)",
                velRawCalls, velPubCallsById[8838] or 0, velPubCallsById[8839] or 0, velPubCallsById[8845] or 0))
    end
    check((localVelCallsById[8838] or 0) == 0
        and (localVelCallsById[8839] or 0) == 0
        and (localVelCallsById[8845] or 0) == 0,
        string.format("UI-043b: Empty db.ahHistory skips MarketScan.GetLocalVelocity for all Stage-1 misses (8838=%d, 8839=%d, 8845=%d)",
            localVelCallsById[8838] or 0, localVelCallsById[8839] or 0, localVelCallsById[8845] or 0))

    -- Partial db.ahHistory[p2Econ]: GetLocalVelocity called ONLY for #8838 (never for #8839/#8845)
    _G.MerchantMasterDB.ahHistory[p2Econ] = { [8838] = "v1:1:100,1" }
    localVelCalls, localVelCallsById = 0, {}
    Top20.Invalidate()
    Top20.BuildTop20Snapshot({ econKey = p2Econ, now = T, force = true })
    check((localVelCallsById[8838] or 0) == 1
        and (localVelCallsById[8839] or 0) == 0 and (localVelCallsById[8845] or 0) == 0,
        string.format("UI-043b: Partial db.ahHistory calls GetLocalVelocity only for present item #8838 (8838=%d, 8839=%d, 8845=%d)",
            localVelCallsById[8838] or 0, localVelCallsById[8839] or 0, localVelCallsById[8845] or 0))

    pr.GetSnapshotMeta = origMeta
    pr.GetItemSnapshotVelocity = origVelPub
    pr._defaultGetItemSnapshotVelocity = origDefVel
    if origVelRaw then pr.GetItemSnapshotVelocityRaw = origVelRaw end
    if ms and origLocalVel then ms.GetLocalVelocity = origLocalVel end
    gfmH.computeLiveRecipeCraft = origCraftFn
    gfmH.inferSectorForItem = origSectorFn
    _G.MerchantMasterDB.ahHistory[p2Econ] = prevHistP2

    local rCraftP2 = findRowByID(p2Snap.buyRows, 13452)
    check(rCraftP2 ~= nil and rCraftP2.edgeKind == "CRAFT",
        "UI-043c: Crashing craft-floor item #13452 still qualifies in Buy Top 20")
    check((craftCallsById[13452] or 0) == 2,
        "UI-043c: Stage 1 computeLiveRecipeCraft result is cached onto stage1 (1x per snapshot across 2 runs, got "
        .. tostring(craftCallsById[13452] or 0) .. ")")
    check((sectorCallsById[13452] or 0) == 2 and (sectorCallsById[16203] or 0) == 2,
        string.format("UI-043c: Stage 1 inferSectorForItem result is cached onto stage1 (1x per snapshot across 2 runs; #13452=%d, #16203=%d)",
            sectorCallsById[13452] or 0, sectorCallsById[16203] or 0))
    local rMed16203 = findRowByID(p2Snap.buyRows, 16203)
    check(rMed16203 ~= nil and approxEq(rMed16203.med7G, 21.0, 0.01),
        "UI-043d: Reusable Hist7d/median scratch buffers produce exact 5-day median 21.00g without stale tail leak (got "
        .. tostring(rMed16203 and rMed16203.med7G) .. ")")

    hostEnv.clearSyntheticSnapshots()
    resetInventoryState(p2Econ)
end

-- =================================================================================================
-- 8. Phase 3 Audit Regressions: UI-059-CoreTop20, UI-066, UI-067, UI-068
-- =================================================================================================
do
    local T = PRE_LAUNCH_NOW

    -- 8a. UI-059-CoreTop20: 15% Neutral AH cut, 5x Blackwater deposit drag, dynamic Buy/Sell/UI copy, GetVendorBuyPrice
    local neutEcon = "Normal-Neutral"
    resetInventoryState(neutEcon)
    local neutItems = {
        -- -10% vs 7D: profitable on 5% faction AH, MUST be rejected as 15% FEE TRAP on Neutral AH!
        { id = 13466, spot = 90000,  mkt = 100000, hist = 100000, qty = 80, vel = 120,
          h24 = mkSteadyH24(90000),
          depth = { { 90000, 20 }, { 103000, 60 } } },
        -- #13512 (vendorSell=0.50g): 20g 7D median -> 85% net ceil = 17.00g; Ask #1 = 14.00g x 10, Ask #2 = 20.50g x 30
        --   rawFlipNet = 10*(17.00 - 14.00) = 30.00g; Blackwater 8h dep = 10*0.50*1.00 = 5.00g -> 0.5*dep = 2.50g -> 27.50g!
        --   Yesterday = 17.4g so dayDropPct = -19.54% (not < -20% crash), while 7-day median stays 20.00g & trend7d = 0.0%.
        { id = 13512, spot = 140000, mkt = 200000, hist = 200000, qty = 40, vel = 30,
          h7d = { 200000, 200000, 200000, 200000, 200000, 200000, 174000, 200000 },
          h24 = mkSteadyH24(140000),
          depth = { { 140000, 10 }, { 205000, 30 } } },
        -- Sell item on Neutral AH: #16203 at 20.00g (mkt=16.00g, +25%) with GAK = 17.00g (170000c)
        --   netUnitG = 20 * 0.85 = 17.00g, breakEvenSellG = ceil(170000 / 0.85)/10000 = 20.00g!
        { id = 16203, spot = 200000, mkt = 160000, hist = 160000, qty = 30, vel = 20,
          h24 = mkSteadyH24(200000) },
    }
    for k = 1, 60 do
        local pid = 299700 + k
        ns.ITEMS[pid] = { id = pid, name = "Neut Pad " .. k, sell = 10, classID = 7 }
        ns.ITEM_CLASS[pid] = 7
        neutItems[#neutItems + 1] = { id = pid, spot = 10000, mkt = 10000, hist = 10000, qty = 100, vel = 5 }
    end
    ingestCustomSnapshot(neutEcon, T, { items = neutItems })
    _G.MerchantMasterLedgerDB.inventory["Normal-Neutral-Forever-NeutTester"] = {
        econ = neutEcon,
        updatedAt = T,
        bags = { [16203] = 10 },
    }
    local spmNeut = ns.StockPortfolioModel
    if spmNeut and spmNeut.GetStore then
        local stN = spmNeut.GetStore(neutEcon)
        if stN then
            stN.tracked = stN.tracked or {}
            stN.tracked[16203] = { manualGAK = 170000 }
        end
    end
    if Inv then Inv.version = (Inv.version or 0) + 1 end
    Top20.Invalidate()
    local nSnap = Top20.BuildTop20Snapshot({ econKey = neutEcon, now = T, force = true })
    check(nSnap.meta.ahNet == 0.85 and nSnap.meta.ahCutPct == 15 and nSnap.meta.isNeutral == true,
        string.format("UI-059: Neutral Top20 meta exports ahNet=0.85, ahCutPct=15, isNeutral=true (got %s/%s/%s)",
            tostring(nSnap.meta.ahNet), tostring(nSnap.meta.ahCutPct), tostring(nSnap.meta.isNeutral)))
    check(findRowByID(nSnap.buyRows, 13466) == nil,
        "UI-059: Neutral AH rejects -10% item #13466 as 15% FEE TRAP")
    local nFlip = findRowByID(nSnap.buyRows, 13512)
    check(nFlip ~= nil and nFlip.edgeKind == "FLIP" and approxEq(nFlip.flipNetG, 27.50, 0.02),
        "UI-059: Neutral AH #13512 deducts 15% cut + 5x Blackwater deposit (2.50g) -> 27.50g (got "
        .. tostring(nFlip and nFlip.flipNetG) .. ")")
    local sawBuy15 = false
    for _, ln in ipairs((nFlip and nFlip.tipLines) or {}) do
        if ln:find("after 15% fee", 1, true) then sawBuy15 = true end
    end
    check(sawBuy15, "UI-059: Neutral AH Buy tooltip shows 'after 15% fee'")

    local nSell = findRowByID(nSnap.sellRows, 16203)
    check(nSell ~= nil and approxEq(nSell.netUnitG, 17.00, 0.01) and approxEq(nSell.netStackG, 170.00, 0.05)
        and approxEq(nSell.breakEvenSellG, 20.00, 0.01),
        string.format("UI-059: Neutral AH Sell #16203 uses 0.85 netUnitG=17.00g & 15%% breakEven=20.00g (got net=%s, stack=%s, be=%s)",
            tostring(nSell and nSell.netUnitG), tostring(nSell and nSell.netStackG), tostring(nSell and nSell.breakEvenSellG)))
    local sawSell15 = false
    for _, ln in ipairs((nSell and nSell.tipLines) or {}) do
        if ln:find("Net After 15% Fee", 1, true) then sawSell15 = true end
    end
    check(sawSell15, "UI-059: Neutral AH Sell tooltip shows 'Net After 15% Fee'")

    -- Verify UI_GoblinFinanceTop20 renders dynamic 15% AH cut in footers & column header tooltips
    local nParent = CreateFrame("Frame", nil, UIParent)
    nParent:SetSize(1320, 740)
    local nUI = Top20UI.Create(nParent, {})
    nUI:Show()
    nUI:SetData(nSnap)
    local buyFtN = tostring(nUI.buyCard._ftLeft:GetText() or "")
    local sellFtN = tostring(nUI.sellCard._ftLeft:GetText() or "")
    check(buyFtN:find("15% AH cut", 1, true) ~= nil,
        "UI-059: UI_GoblinFinanceTop20 Buy footer shows '15% AH cut' on Neutral AH (got '" .. buyFtN .. "')")
    check(sellFtN:find("after 15% AH fee", 1, true) ~= nil,
        "UI-059: UI_GoblinFinanceTop20 Sell footer shows 'after 15% AH fee' on Neutral AH (got '" .. sellFtN .. "')")
    nUI.buyColBtns[6]:GetScript("OnEnter")(nUI.buyColBtns[6])
    local sawEdge15 = false
    for _, ln in ipairs(_G.GameTooltip._lines or {}) do
        if tostring(ln or ""):find("15% AH cut", 1, true) then sawEdge15 = true end
    end
    check(sawEdge15, "UI-059: BUY EDGE column header tooltip formats dynamic '15% AH cut'")
    nUI.sellColBtns[5]:GetScript("OnEnter")(nUI.sellColBtns[5])
    local sawNet15 = false
    for _, ln in ipairs(_G.GameTooltip._lines or {}) do
        if tostring(ln or ""):find("15% AH cut", 1, true) then sawNet15 = true end
    end
    check(sawNet15, "UI-059: NET PAY column header tooltip formats dynamic '15% AH cut'")
    nUI:Hide()
    hostEnv.clearSyntheticSnapshots()
    resetInventoryState(neutEcon)

    -- 8b. UI-066 & UI-067 & UI-068: partial single-tier wall, truncated '+' gating, low-ROI tooltip, Stage 1 early filter,
    --     Sell no-30D-cap, Sell vs7dPct==nil, Sell suppressCraftFloor, live_scan GetSavedItemLots, suppressed ReadDaily/TSM
    local p3Econ = "P3Top20-Horde"
    resetInventoryState(p3Econ)
    local WALL_ID     = 299780
    local TRUNC_PART  = 299781
    local TRUNC_FULL  = 299782
    local LOW_ROI_ID  = 299783
    local DEEP_FLIP   = 299784
    local STALE_DROP  = 299785
    local JUNK_BAG_ID = 299786
    local RALLY_SELL  = 299787
    local NO7D_SELL   = 299788
    local LIVE_BAIT   = 299789
    local LIVE_FLIP   = 299790
    local p3Saved = {}
    local function regP3(id, name, sell, cls)
        p3Saved[id] = { item = ns.ITEMS[id], cls = ns.ITEM_CLASS[id], sell = ns.ITEM_VENDOR_SELL[id] }
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls or 7 }
        ns.ITEM_CLASS[id] = cls or 7
        ns.ITEM_VENDOR_SELL[id] = sell
    end
    regP3(WALL_ID,     "P3 Partial Wall Herb",     100, 7)
    regP3(TRUNC_PART,  "P3 Trunc Partial Shard",   100, 7)
    regP3(TRUNC_FULL,  "P3 Trunc Full Shard",      100, 7)
    regP3(LOW_ROI_ID,  "P3 Low ROI Craft Elixir",  100, 0)
    regP3(DEEP_FLIP,   "P3 Survivor Flip Essence", 100, 7)
    regP3(STALE_DROP,  "P3 Stale Gap Gem",         100, 7)
    regP3(JUNK_BAG_ID, "P3 Small Starter Bag",     100, 1)
    regP3(RALLY_SELL,  "P3 Uncapped Rally Ore",    100, 7)
    regP3(NO7D_SELL,   "P3 No7D Stock Herb",       100, 7)
    regP3(LIVE_BAIT,   "P3 Live Scan Bait Dust",   100, 7)
    regP3(LIVE_FLIP,   "P3 Live Scan Flip Dust",   100, 7)

    -- Add non-CD recipe for LOW_ROI_ID and JUNK_BAG_ID so LOW_ROI_ID qualifies via CRAFT while flip ROI < 6%,
    -- and JUNK_BAG_ID (<1.50g bag with craftCost > spot) tests Sell suppressCraftFloor!
    local prevRecLow = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[LOW_ROI_ID]
    local prevRecBag = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[JUNK_BAG_ID]
    local prevRecsLen = ns.RECIPES and #ns.RECIPES or 0
    if type(ns.RECIPES_BY_OUTPUT) == "table" then
        ns.RECIPES_BY_OUTPUT[LOW_ROI_ID] = { name = "Craft P3 Low ROI", outputItemID = LOW_ROI_ID, reagents = { { 13465, 2 } }, yield = 1 }
        ns.RECIPES_BY_OUTPUT[JUNK_BAG_ID] = { name = "Craft P3 Starter Bag", outputItemID = JUNK_BAG_ID, reagents = { { 13465, 1 } }, yield = 1 }
    end

    local p3Items = {
        { id = 13465, spot = 100000, mkt = 100000, hist = 100000, qty = 90, vel = 90, h24 = mkSteadyH24(100000) },
        -- UI-067: Single-tier 30u wall at 16g with vel=15 -> buying 15u leaves 15u at 16g -> NOT a FLIP!
        { id = WALL_ID, spot = 160000, mkt = 200000, hist = 200000, qty = 60, vel = 15,
          h24 = mkSteadyH24(160000),
          depth = { { 160000, 30 }, { 205000, 30 } } },
        -- UI-067: Truncated depth (qty=100, asks sum=30 all below mkt -> isResetTruncated=true):
        --   TRUNC_PART: vel=15 < belowNetQty=30 (clears tier1 15u at 16g, nextAsk=18.8g) -> NO '+' suffix & isResetTruncated==false!
        { id = TRUNC_PART, spot = 160000, mkt = 200000, hist = 200000, qty = 100, vel = 15,
          h24 = mkSteadyH24(160000),
          depth = { { 160000, 15 }, { 188000, 15 } } },
        --   TRUNC_FULL: vel=40 >= belowNetQty=30 (sweeps all 30u across truncated book) -> '+' suffix & isResetTruncated==true!
        { id = TRUNC_FULL, spot = 160000, mkt = 200000, hist = 200000, qty = 100, vel = 40,
          h24 = mkSteadyH24(160000),
          depth = { { 160000, 15 }, { 170000, 15 } } },
        -- UI-067: LOW_ROI_ID spot=15.9g, mkt=17.3g (95% ceil=16.435g -> raw flip ROI = +3.4% < 6%; 15.9/17.3=0.919<=0.92 & 17.3/20=0.865>=0.85 passes 6-gate BUY <MAT), craftCost=20g -> CRAFT edge, flipNetG=0 & no Flip Window tip!
        { id = LOW_ROI_ID, spot = 159000, mkt = 173000, hist = 173000, qty = 40, vel = 20,
          h24 = mkSteadyH24(159000),
          depth = { { 159000, 10 }, { 180000, 30 } } },
        -- UI-068: Lower-turnover valid FLIP survivor (turnoverG=224g/d) that must NOT be evicted by 85 doomed +12% rally / -2% fee-trap items!
        { id = DEEP_FLIP, spot = 160000, mkt = 200000, hist = 200000, qty = 40, vel = 14,
          h24 = mkSteadyH24(160000),
          depth = { { 160000, 10 }, { 205000, 30 } } },
        -- UI-066: Stale >2-day gap in h7d (day-5 = 25g, today = 15g = -40% drop, but gap=5d > 2d -> dayDropPct == 0 -> NOT falsely crashing!)
        --   (Seeded via direct hist7d override after ingest below)
        { id = STALE_DROP, spot = 150000, mkt = 200000, hist = 200000, qty = 40, vel = 20,
          h24 = mkSteadyH24(150000),
          depth = { { 150000, 10 }, { 205000, 30 } } },
        -- UI-068 Sell: JUNK_BAG_ID (<1.50g bag, craftCost=10g >> spot=1.00g) must NOT be held out of Sell Windows!
        { id = JUNK_BAG_ID, spot = 10000, mkt = 8000, hist = 8000, qty = 30, vel = 25, h24 = mkSteadyH24(10000) },
        -- UI-068 Sell: RALLY_SELL (hist=10g, 7D=18g, spot=18g) -> Sell must NOT apply 1.30x 30D cap (mkt7dG == 18g, vs7dPct == 0%)!
        { id = RALLY_SELL, spot = 180000, mkt = 180000, hist = 100000, qty = 30, vel = 20, h24 = mkSteadyH24(180000) },
        -- UI-068 Sell: NO7D_SELL (mkt=0, hist=0, no h7d) -> Sell row must have vs7dPct == nil!
        { id = NO7D_SELL, spot = 100000, mkt = 0, hist = 0, qty = 10, vel = 30, h24 = mkSteadyH24(100000) },
        -- UI-066 live_scan GetSavedItemLots targets (snapshot has 100g, overridden by newer liveBank + savedLots!)
        { id = LIVE_BAIT, spot = 100000, mkt = 100000, hist = 100000, qty = 40, vel = 30, h24 = mkSteadyH24(100000) },
        { id = LIVE_FLIP, spot = 100000, mkt = 200000, hist = 200000, qty = 40, vel = 30, h24 = mkSteadyH24(100000) },
    }
    -- Add 85 high-turnover doomed items (+12% extended rally and -2% fee trap) to try to evict DEEP_FLIP from top-80 Stage 1!
    for k = 1, 85 do
        local did = 299800 + k
        ns.ITEMS[did] = { id = did, name = "Doomed Crowd " .. k, sell = 10, classID = 7 }
        ns.ITEM_CLASS[did] = 7
        local spC = (k <= 45) and 112000 or 98000
        p3Items[#p3Items + 1] = { id = did, spot = spC, mkt = 100000, hist = 100000, qty = 20, vel = 500 }
    end

    ingestCustomSnapshot(p3Econ, T, { items = p3Items })
    -- Override NO7D_SELL h7d to empty and STALE_DROP h7d to a 5-day gap (curDay - 5 and curDay)
    local curD = math.floor(T / 86400)
    local origHist7dFn = ns.Pricing.GetItemSnapshotHist7d
    ns.Pricing.GetItemSnapshotHist7d = function(id, ek, ...)
        if ek == p3Econ and id == NO7D_SELL then return nil end
        if ek == p3Econ and id == STALE_DROP then
            return { startDay = curD - 5, prices = { [curD - 5] = 250000, [curD] = 150000 } }
        end
        return origHist7dFn(id, ek, ...)
    end
    -- Seed liveBank + fresh GetSavedItemLots for LIVE_BAIT (1u bait at 7.5g, ask#2 at 10g -> reject!)
    -- and LIVE_FLIP (10u at 15g, ask#2 at 20.5g -> real-depth FLIP!)
    _G.MerchantMasterDB.ahPrices[p3Econ] = {
        _scannedAt = T + 120,
        [LIVE_BAIT] = { price = 75000,  qty = 30, at = T + 120, absent = false },
        [LIVE_FLIP] = { price = 160000, qty = 40, at = T + 120, absent = false },
    }
    local origSavedLots = ns.GetSavedItemLots
    ns.GetSavedItemLots = function(id, ek)
        if ek == p3Econ and id == LIVE_BAIT then
            return { { price = 75000, qty = 1 }, { price = 100000, qty = 29 } }, T + 120
        elseif ek == p3Econ and id == LIVE_FLIP then
            return { { price = 160000, qty = 10 }, { price = 205000, qty = 30 } }, T + 120
        end
        if origSavedLots then return origSavedLots(id, ek) end
        return nil, nil
    end
    _G.MerchantMasterLedgerDB.inventory["P3Top20-Horde-Forever-Tester"] = {
        econ = p3Econ,
        updatedAt = T,
        bags = { [JUNK_BAG_ID] = 5, [RALLY_SELL] = 10, [NO7D_SELL] = 10 },
    }
    if Inv then Inv.version = (Inv.version or 0) + 1 end
    Top20.Invalidate()

    local p3Snap = Top20.BuildTop20Snapshot({ econKey = p3Econ, now = T + 120, force = true })
    ns.Pricing.GetItemSnapshotHist7d = origHist7dFn
    ns.GetSavedItemLots = origSavedLots

    -- UI-067 checks
    check(findRowByID(p3Snap.buyRows, WALL_ID) == nil,
        "UI-067: Partial single-tier wall (16g x 30, vel=15) is NOT falsely promoted as a FLIP")
    local rTPart = findRowByID(p3Snap.buyRows, TRUNC_PART)
    check(rTPart ~= nil and rTPart.edgeKind == "FLIP" and rTPart.isResetTruncated == false
        and not rTPart.edgeText:find("+", 10, true),
        "UI-067: Truncated book with absQty(15) < belowNetQty(30) omits '+' suffix (got '"
        .. tostring(rTPart and rTPart.edgeText) .. "', trunc=" .. tostring(rTPart and rTPart.isResetTruncated) .. ")")
    local rTFull = findRowByID(p3Snap.buyRows, TRUNC_FULL)
    check(rTFull ~= nil and rTFull.edgeKind == "FLIP" and rTFull.isResetTruncated == true
        and rTFull.edgeText:find("(30x+)", 1, true) ~= nil,
        "UI-067: Truncated book with absQty(30) >= belowNetQty(30) shows '(30x+)' suffix (got '"
        .. tostring(rTFull and rTFull.edgeText) .. "')")
    local rLowRoi = findRowByID(p3Snap.buyRows, LOW_ROI_ID)
    check(rLowRoi ~= nil and rLowRoi.edgeKind == "CRAFT" and rLowRoi.flipNetG == 0 and rLowRoi.flipQty == 0,
        "UI-067: Sub-6% ROI flip on CRAFT row clears flipNetG/flipQty to 0")
    local hasLowFlipTip = false
    for _, ln in ipairs((rLowRoi and rLowRoi.tipLines) or {}) do
        if ln:find("Flip Window:", 1, true) then hasLowFlipTip = true end
    end
    check(not hasLowFlipTip, "UI-067: Sub-6% ROI flip suppresses 'Flip Window:' tooltip line")

    -- UI-068 Stage 1 early filter check
    check(findRowByID(p3Snap.buyRows, DEEP_FLIP) ~= nil,
        "UI-068: 85 high-turnover doomed +12%/fee-trap items do NOT evict valid FLIP #DEEP_FLIP from top-80 shortlist")

    -- UI-066 stale gap & fresh GetSavedItemLots on live_scan checks
    local rStale = findRowByID(p3Snap.buyRows, STALE_DROP)
    check(rStale ~= nil and approxEq(rStale.dayDropPct, 0.0, 0.01),
        "UI-066: Stale 5-day gap in h7d yields dayDropPct=0.0 instead of false crash rejection (got "
        .. tostring(rStale and rStale.dayDropPct) .. ")")
    check(findRowByID(p3Snap.buyRows, LIVE_BAIT) == nil,
        "UI-066: live_scan loads fresh GetSavedItemLots and rejects single-unit Ask #1 bait wall")
    local rLiveFlip = findRowByID(p3Snap.buyRows, LIVE_FLIP)
    check(rLiveFlip ~= nil and rLiveFlip.edgeKind == "FLIP" and rLiveFlip.hasRealDepth == true,
        "UI-066: live_scan loads fresh GetSavedItemLots to qualify real-depth FLIP")

    -- UI-068 Sell checks: R4 GOOD de-inflation holds uncosted flat rows, while verified profitable rows
    -- preserve no-30D-cap (mkt7dG=18.00g, vs7dPct=0%), vs7dPct==nil on no-7D, and suppressCraftFloor on <1.50g bag
    check(findRowByID(p3Snap.sellRows, RALLY_SELL) == nil and findRowByID(p3Snap.sellRows, NO7D_SELL) == nil
        and (p3Snap.meta.heldSellCount or 0) >= 2,
        "UI-068 / R4 GOOD de-inflation: uncosted flat RALLY_SELL & NO7D_SELL are held (< 38 score)")
    local rJunkBag = findRowByID(p3Snap.sellRows, JUNK_BAG_ID)
    check(rJunkBag ~= nil,
        "UI-068: Sell pipeline applies suppressCraftFloor so <1.50g starter bag is not falsely held")
    -- Seed verified profitable manual GAK so RALLY_SELL & NO7D_SELL surface and verify exact UI-068 contracts
    StockModel.SetManualGAK(RALLY_SELL, 100000, p3Econ)
    StockModel.SetManualGAK(NO7D_SELL, 50000, p3Econ)
    local origHist7dCosted = ns.Pricing.GetItemSnapshotHist7d
    ns.Pricing.GetItemSnapshotHist7d = function(id, ek, ...)
        if ek == p3Econ and id == NO7D_SELL then return nil end
        return origHist7dCosted(id, ek, ...)
    end
    Top20.Invalidate()
    local p3SnapCosted = Top20.BuildTop20Snapshot({ econKey = p3Econ, now = T + 120, force = true })
    ns.Pricing.GetItemSnapshotHist7d = origHist7dCosted
    local rRallySell = findRowByID(p3SnapCosted.sellRows, RALLY_SELL)
    check(rRallySell ~= nil and approxEq(rRallySell.mkt7dG, 18.00, 0.01) and approxEq(rRallySell.vs7dPct, 0.0, 0.01),
        string.format("UI-068: Sell pipeline skips 30D 1.30x cap on RALLY_SELL (mkt7dG=18.00g, vs7dPct=0%%; got %s / %s)",
            tostring(rRallySell and rRallySell.mkt7dG), tostring(rRallySell and rRallySell.vs7dPct)))
    local rNo7dSell = findRowByID(p3SnapCosted.sellRows, NO7D_SELL)
    check(rNo7dSell ~= nil and rNo7dSell.mkt7dG == nil and rNo7dSell.vs7dPct == nil,
        "UI-068: Sell row sets vs7dPct=nil when no 7D reference exists (got " .. tostring(rNo7dSell and rNo7dSell.vs7dPct) .. ")")
    StockModel.SetManualGAK(RALLY_SELL, nil, p3Econ)
    StockModel.SetManualGAK(NO7D_SELL, nil, p3Econ)

    -- UI-066 suppressed snapshot fallback: MarketScan.ReadDaily + active-econ QueryTSMMarketBundle
    local supEcon = "Normal-Horde"
    local origSupFn = ns.IsLocalSnapshotSuppressed
    local origTsmFn = ns.QueryTSMMarketBundle
    local origCurEcon = ns.CurrentEconomyInfo
    local origReadDaily = ns.MarketScan and ns.MarketScan.ReadDaily
    ns.IsLocalSnapshotSuppressed = function() return true end
    ns.CurrentEconomyInfo = function() return { effectiveKey = supEcon } end
    ns.QueryTSMMarketBundle = function(id)
        if id == 16203 then
            return { minBuyout = 160000, marketValue = 200000, historical = 200000, regionSoldPerDay = 25 }
        end
        return nil
    end
    _G.MerchantMasterDB.ahPrices[supEcon] = {
        _scannedAt = T + 200,
        [16203] = { price = 160000, qty = 30, at = T + 200, absent = false },
    }
    _G.MerchantMasterDB.ahDaily = _G.MerchantMasterDB.ahDaily or {}
    local prevDailySup = _G.MerchantMasterDB.ahDaily[supEcon]
    _G.MerchantMasterDB.ahDaily[supEcon] = {
        [16203] = { { d = curD - 2, avg = 200000 }, { d = curD - 1, avg = 200000 } },
    }
    if ns.MarketScan then
        ns.MarketScan.ReadDaily = function(raw)
            if type(raw) == "table" then return raw end
            return origReadDaily and origReadDaily(raw) or {}
        end
    end
    local origLotsSup = ns.GetSavedItemLots
    ns.GetSavedItemLots = function(id, ek)
        if id == 16203 and ek == supEcon then
            return { { price = 160000, qty = 10 }, { price = 205000, qty = 20 } }, T + 200
        end
        return nil, nil
    end
    Top20.Invalidate()
    local supSnap = Top20.BuildTop20Snapshot({ econKey = supEcon, now = T + 200, force = true })
    local rSup = findRowByID(supSnap.buyRows, 16203)
    check(rSup ~= nil and rSup.velSource == "tsm_region" and approxEq(rSup.med7G, 20.00, 0.01) and rSup.edgeKind == "FLIP",
        string.format("UI-066: Suppressed snapshot uses ReadDaily + active-econ QueryTSMMarketBundle + GetSavedItemLots (velSrc=%s, med7=%s, edge=%s)",
            tostring(rSup and rSup.velSource), tostring(rSup and rSup.med7G), tostring(rSup and rSup.edgeKind)))

    -- Cross-economy guard: non-active econKey MUST NOT inherit active-economy QueryTSMMarketBundle
    _G.MerchantMasterDB.ahPrices["OtherRealm-Alliance"] = {
        _scannedAt = T + 200,
        [16203] = { price = 140000, qty = 30, at = T + 200, absent = false },
    }
    Top20.Invalidate()
    local crossSnap = Top20.BuildTop20Snapshot({ econKey = "OtherRealm-Alliance", now = T + 200, force = true })
    local rCross = findRowByID(crossSnap.buyRows, 16203)
    check(rCross == nil or rCross.velSource ~= "tsm_region",
        "UI-066: Non-active econKey does NOT leak active-economy QueryTSMMarketBundle")

    -- Restore suppressed mocks & synthetic items
    ns.IsLocalSnapshotSuppressed = origSupFn
    ns.QueryTSMMarketBundle = origTsmFn
    ns.CurrentEconomyInfo = origCurEcon
    ns.GetSavedItemLots = origLotsSup
    if ns.MarketScan then ns.MarketScan.ReadDaily = origReadDaily end
    _G.MerchantMasterDB.ahDaily[supEcon] = prevDailySup
    _G.MerchantMasterDB.ahPrices["OtherRealm-Alliance"] = nil
    if type(ns.RECIPES_BY_OUTPUT) == "table" then
        ns.RECIPES_BY_OUTPUT[LOW_ROI_ID] = prevRecLow
        ns.RECIPES_BY_OUTPUT[JUNK_BAG_ID] = prevRecBag
    end
    for id, sv in pairs(p3Saved) do
        ns.ITEMS[id] = sv.item
        ns.ITEM_CLASS[id] = sv.cls
        ns.ITEM_VENDOR_SELL[id] = sv.sell
    end
    for k = 1, 85 do
        ns.ITEMS[299800 + k] = nil
        ns.ITEM_CLASS[299800 + k] = nil
    end
    for k = 1, 60 do
        ns.ITEMS[299700 + k] = nil
        ns.ITEM_CLASS[299700 + k] = nil
    end
    hostEnv.clearSyntheticSnapshots()
    resetInventoryState(p3Econ)
    resetInventoryState(supEcon)
end

-- Phase 5 Regression Suite: UI-108
do
    local uiT20 = ns.GoblinFinanceTop20UI
    check(uiT20 ~= nil and type(uiT20.Create) == "function", "UI-108: GoblinFinanceTop20UI.Create available")
    local capturedTarget, capturedFrom, capturedTf
    local host108 = CreateFrame("Frame", nil, _G.UIParent)
    host108:SetSize(1200, 720)
    local t20v = uiT20.Create(host108, {
        onOpenDeepDive = function(target, fromView, tf)
            capturedTarget, capturedFrom, capturedTf = target, fromView, tf
        end,
    })
    t20v:Layout(1200, 720)

    -- Build a synthetic 20-row Buy + Sell snapshot with heldReasonSummary
    local buyRows108, sellRows108 = {}, {}
    for i = 1, 20 do
        buyRows108[i] = {
            rank = i, itemID = 10000 + i, sym = "B" .. i, name = "Buy Item " .. i,
            spotG = 1.0 + i, med7G = 2.0 + i, vs7dPct = -10.0 - i, flow = 0.5 + i * 0.1,
            turnover24hG = 100 * i, edgeKind = "FLIP", edgeLabel = "FLIP +15%", score = 100 - i,
        }
        sellRows108[i] = {
            rank = i, itemID = 20000 + i, sym = "S" .. i, name = "Sell Item " .. i,
            qty = i * 5, spotG = 2.0 + i, med7G = 1.5 + i, vs7dPct = 15.0 + i,
            netValG = 50 * i, windowKind = "SELL_NOW", windowLabel = "SELL NOW", score = 100 - i,
        }
    end
    t20v:SetData({
        buyRows = buyRows108,
        sellRows = sellRows108,
        meta = {
            dataMode = "live",
            totalScanned = 500,
            heldSellCount = 7,
            heldReasonSummary = "4 dipped below 7D, 2 below cost basis, 1 pre-event hold",
        },
    })
    t20v:Render()

    -- 1. H.openDeepDive passes "1H" as 3rd arg
    local clickFn = t20v._buyCard._rows[1]:GetScript("OnClick")
    clickFn(t20v._buyCard._rows[1])
    check(capturedTarget == 10001 and capturedFrom == "top20" and capturedTf == "1H",
        string.format("UI-108: openDeepDive passes '1H' as 3rd arg (got target=%s, from=%s, tf=%s)",
            tostring(capturedTarget), tostring(capturedFrom), tostring(capturedTf)))

    -- 2. Sell header renders concise "%d ready | %d held" and attaches heldReasonSummary tooltip
    local sellSub = t20v._sellCard._subFs:GetText() or ""
    check(sellSub == "20 ready | 7 held",
        "UI-108: Sell header renders concise '%d ready | %d held' (got '" .. sellSub .. "')")
    check(t20v._sellCard._hdrTipBody == "4 dipped below 7D, 2 below cost basis, 1 pre-event hold",
        "UI-108: Sell header stores heldReasonSummary for tooltip")
    local hdrEnter = t20v._sellCard._hdr:GetScript("OnEnter")
    check(type(hdrEnter) == "function", "UI-108: Sell card header has OnEnter tooltip handler")
    if hdrEnter then hdrEnter(t20v._sellCard._hdr) end

    -- 3. FLOW >= 52 and BUY EDGE >= 122
    check((t20v._buyColW[4] or 0) >= 52 and (t20v._buyColW[6] or 0) >= 122,
        string.format("UI-108: FLOW widened to >=52 (%d) and BUY EDGE >=122 (%d)",
            t20v._buyColW[4] or 0, t20v._buyColW[6] or 0))

    -- 4. Sorting preserves true Top-20 d.rank in r._rankFs instead of overwriting with row index i
    t20v._buySortKey = "spot"
    t20v._buySortDir = -1 -- highest spot (rank 20) sorts to row 1
    t20v:Render()
    check(t20v._buyCard._rows[1]._rankFs:GetText() == "20",
        "UI-108: Buy sort preserves true d.rank='20' in row 1 _rankFs (got '" .. tostring(t20v._buyCard._rows[1]._rankFs:GetText()) .. "')")
    t20v._sellSortKey = "spot"
    t20v._sellSortDir = -1
    t20v:Render()
    check(t20v._sellCard._rows[1]._rankFs:GetText() == "20",
        "UI-108: Sell sort preserves true d.rank='20' in row 1 _rankFs (got '" .. tostring(t20v._sellCard._rows[1]._rankFs:GetText()) .. "')")

    -- 5. Mouse-wheel scrolling on rowsWrap when rowsH < 20 * rowH
    t20v:Layout(1040, 420)
    local wheelFn = t20v._buyCard._rowsWrap:GetScript("OnMouseWheel")
    check(type(wheelFn) == "function", "UI-108: rowsWrap registers OnMouseWheel handler")
    check((t20v._buyCard._scrollOffset or 0) == 0, "UI-108: initial scroll offset is 0")
    wheelFn(t20v._buyCard._rowsWrap, -1)
    check((t20v._buyCard._scrollOffset or 0) == 2,
        "UI-108: scrolling down increments _scrollOffset to 2 when rowsH < 20 * rowH (got " .. tostring(t20v._buyCard._scrollOffset) .. ")")
    local r1Pt = t20v._buyCard._rows[1]._points and t20v._buyCard._rows[1]._points[1]
    check(r1Pt ~= nil and r1Pt[5] > 0,
        "UI-108: scrolled row 1 shifts upward by offset * rowH (y=" .. tostring(r1Pt and r1Pt[5]) .. ")")
end

---------------------------------------------------------------------------------------------------
-- 8. InvAlpha (Group 2 Phase 4): Exclusions, A+ Dip & Craft, BoE Toggle, UI & Tooltip
---------------------------------------------------------------------------------------------------
do
    local invEcon = "Top20-InvAlpha-Test"
    resetInventoryState(invEcon)
    local INV_NOW = 1797163200 -- 2026-12-13 12:00 UTC

    local DIP_APLUS_ID   = 299401
    local CRAFT_APLUS_ID = 299402
    local REAGENT_ID     = 299403
    local MANIA_ID       = 299404
    local DEP_TRAP_ID    = 299405 -- Bottled Screams style: dep_8h > 2% of spot
    local PRISTINE_ID    = 249427
    local BOTTLED_ID     = 273131
    local ESS_AIR_ID     = 7082

    local savedItems, savedCls, savedSell, savedRec = {}, {}, {}, {}
    local function regInv(id, name, sell, cls)
        savedItems[id] = ns.ITEMS[id]
        savedCls[id] = ns.ITEM_CLASS[id]
        savedSell[id] = ns.ITEM_VENDOR_SELL[id]
        savedRec[id] = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[id]
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls or 7 }
        ns.ITEM_CLASS[id] = cls or 7
        ns.ITEM_VENDOR_SELL[id] = sell
    end
    regInv(DIP_APLUS_ID,   "InvAlpha A+ Dip Herb",   100,   7) -- 1s vendor sell -> 100c min dep (0.67% of 1.50g)
    regInv(CRAFT_APLUS_ID, "InvAlpha A+ Craft Elix", 100,   0) -- 1s vendor sell
    regInv(REAGENT_ID,     "InvAlpha Cheap Reagent", 50,    7)
    regInv(MANIA_ID,       "InvAlpha Mania Spike",   100,   7)
    regInv(DEP_TRAP_ID,    "InvAlpha Dep Trap",      50000, 7) -- 5g vendor sell -> 1g dep_8h (> 2% of 2g spot!)
    regInv(PRISTINE_ID,    "Pristine Leather",       50000, 7)
    regInv(BOTTLED_ID,     "Bottled Screams",        50000, 0)

    ns.RECIPES_BY_OUTPUT[CRAFT_APLUS_ID] = {
        { prof = "alchemy", name = "InvAlpha Craft Elix", outputItemID = CRAFT_APLUS_ID, cd = 0,
          reagents = { { itemID = REAGENT_ID, qty = 2 } } },
    }

    -- Build 65+ realm items so full-realm rules apply
    local items = {
        -- A+ Dip fixture: spot=1.50g (15000c), 8 daily bars = ~2.00g -> anchor=2.00g, disc=25% (>=20%), slope_7d=0%, dailySold=40, qr=0.40<=0.60
        { id = DIP_APLUS_ID, spot = 15000, mkt = 20000, hist = 20000, qty = 20, vel = 40, est24hSold = 40, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 20000 },
          q7d = { 50, 50, 50, 50, 50, 50, 50, 50 },
          q24 = { 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50, 50 },
          h24 = mkBearishH24(15000) },
        -- A+ Craft fixture: reagent spot=0.50g (5000c) * 2 = 1.00g craft cost; *1.05 = 1.05g (10500c).
        --   output spot=1.40g (14000c), med_24h=1.40g, med_7d=1.40g -> R4 sellAt=floor(0.95*14000)=13300c;
        --   margin=(0.95*13300 - 10500)/10500 = 2135/10500 = 20.3% >= 12%, dailySold=50 >= 10, cv_7d=0 <= 0.50!
        { id = REAGENT_ID, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 },
          h24 = mkSteadyH24(5000) },
        { id = CRAFT_APLUS_ID, spot = 14000, mkt = 14000, hist = 14000, qty = 20, vel = 50, obsHours = 168,
          h7d = { 14000, 14000, 14000, 14000, 14000, 14000, 14000, 14000 },
          h24 = mkSteadyH24(14000) },
        -- Mania spike fixture: early median=1.00g, late median=1.80g -> slope_7d = +80% > +50% cap!
        { id = MANIA_ID, spot = 12000, mkt = 18000, hist = 18000, qty = 20, vel = 40, obsHours = 168,
          h7d = { 10000, 10000, 10000, 10000, 18000, 18000, 18000, 18000 },
          h24 = mkSteadyH24(12000) },
        -- Real ledger traps: Pristine Leather (249427), Bottled Screams (273131), Essence of Air (7082), Dep Trap
        { id = DEP_TRAP_ID, spot = 20000, mkt = 30000, hist = 30000, qty = 20, vel = 40, obsHours = 168,
          h7d = { 30000, 30000, 30000, 30000, 30000, 30000, 30000, 30000 },
          h24 = mkSteadyH24(20000) },
        { id = PRISTINE_ID, spot = 20000, mkt = 30000, hist = 30000, qty = 20, vel = 40, obsHours = 168,
          h7d = { 30000, 30000, 30000, 30000, 30000, 30000, 30000, 30000 },
          h24 = mkSteadyH24(20000) },
        { id = BOTTLED_ID, spot = 10000, mkt = 20000, hist = 20000, qty = 20, vel = 40, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 20000 },
          h24 = mkSteadyH24(10000) },
        { id = ESS_AIR_ID, spot = 150000, mkt = 220000, hist = 220000, qty = 20, vel = 40, obsHours = 168,
          h7d = { 220000, 220000, 220000, 220000, 220000, 220000, 220000, 220000 },
          h24 = mkSteadyH24(150000) },
        -- Excluded Writ (264011), BoP (12662), NPC reagent (14341)
        { id = 264011, spot = 80000, mkt = 140000, hist = 140000, qty = 20, vel = 40, obsHours = 168,
          h7d = { 140000, 140000, 140000, 140000, 140000, 140000, 140000, 140000 }, h24 = mkSteadyH24(80000) },
        { id = 12662, spot = 100000, mkt = 160000, hist = 160000, qty = 20, vel = 40, obsHours = 168,
          h7d = { 160000, 160000, 160000, 160000, 160000, 160000, 160000, 160000 }, h24 = mkSteadyH24(100000) },
        { id = 14341, spot = 4600, mkt = 8000, hist = 8000, qty = 200, vel = 600, obsHours = 168,
          h7d = { 8000, 8000, 8000, 8000, 8000, 8000, 8000, 8000 }, h24 = mkSteadyH24(4600) },
    }
    -- Switch DIP_APLUS_ID to steady h24 for clean A+ assertion (slope_72h = 0%)
    items[1].h24 = mkSteadyH24(15000)

    -- Also add a Grade B dip with bearish h24 to verify NO tech1H veto blocks InvAlpha Dip!
    local DIP_BEAR_ID = 299406
    regInv(DIP_BEAR_ID, "InvAlpha BearH24 Dip", 100, 7)
    items[#items + 1] = { id = DIP_BEAR_ID, spot = 15000, mkt = 20000, hist = 20000, qty = 20, vel = 40, obsHours = 168,
        h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 20000 },
        h24 = mkBearishH24(15000) }

    -- Pad to 65+ items
    for k = 1, 55 do
        local pid = 299500 + k
        savedItems[pid] = ns.ITEMS[pid]
        savedCls[pid] = ns.ITEM_CLASS[pid]
        ns.ITEMS[pid] = { id = pid, name = "InvAlpha Pad " .. k, sell = 10, classID = 7 }
        ns.ITEM_CLASS[pid] = 7
        items[#items + 1] = { id = pid, spot = 10000, mkt = 10000, hist = 10000, qty = 50, vel = 5, obsHours = 168 }
    end

    ingestCustomSnapshot(invEcon, INV_NOW, { items = items })

    local iaSnap = Top20.GetBuySnapshot(invEcon, { provenOnly = true, includeBoE = false, now = INV_NOW, force = true })
    check(type(iaSnap) == "table" and iaSnap.meta.provenOnly == true and iaSnap.meta.includeBoE == false,
        "InvAlpha: GetBuySnapshot returns provenOnly=true, includeBoE=false metadata")

    -- Verify ALL ledger traps & exclusions are strictly rejected
    local iaExcluded = {
        { PRISTINE_ID, "Pristine Leather dep_8h > 2%" },
        { BOTTLED_ID,  "Bottled Screams dep_8h > 2%" },
        { ESS_AIR_ID,  "Essence of Air cooldown/transmute" },
        { DEP_TRAP_ID, "Generic high vendorSell dep trap" },
        { MANIA_ID,    "Mania spike slope_7d > +0.50" },
        { 264011,      "Writ" },
        { 12662,       "BoP" },
        { 14341,       "NPC reagent >= 90% buy" },
    }
    for _, ex in ipairs(iaExcluded) do
        check(findRowByID(iaSnap.buyRows, ex[1]) == nil,
            "InvAlpha rejects #" .. tostring(ex[1]) .. " (" .. ex[2] .. ")")
    end

    -- Verify R4 Craft-Only default: snapshot-only Dip excluded unless includeLiveDip=true + live_scan!
    check(iaSnap.meta.includeLiveDip == false and findRowByID(iaSnap.buyRows, DIP_APLUS_ID) == nil,
        "InvAlpha R4 default is Craft-Only (excludes Dip when includeLiveDip=false)")

    -- Verify A+ Craft fixture (R4: 0.95*floorRefC=1.33g, 88% monotone odds, Adapt15 24h, 48h stop, estHoldH=6)
    local rCft = findRowByID(iaSnap.buyRows, CRAFT_APLUS_ID)
    check(rCft ~= nil and type(rCft.invAlpha) == "table", "InvAlpha includes A+ Craft fixture")
    check(rCft.invAlpha.grade == "A+" and rCft.invAlpha.kind == "Craft",
        "InvAlpha Craft fixture graded A+ Craft (got " .. tostring(rCft.invAlpha.grade) .. " " .. tostring(rCft.invAlpha.kind) .. ")")
    check(approxEq(rCft.invAlpha.buyAtG, 1.05, 0.01) and approxEq(rCft.invAlpha.sellAtG, 1.33, 0.01) and rCft.invAlpha.maxQty == 5,
        string.format("InvAlpha R4 A+ Craft buyAtG/sellAtG/maxQty (got buy=%s sell=%s qty=%s)",
            tostring(rCft.invAlpha.buyAtG), tostring(rCft.invAlpha.sellAtG), tostring(rCft.invAlpha.maxQty)))
    check(rCft.invAlpha.winOddsPct <= 88 and rCft.invAlpha.winOddsPct >= 75 and rCft.invAlpha.estHoldH == 6 and rCft.invAlpha.listDurH == 8 and rCft.invAlpha.stopHours == 48,
        string.format("InvAlpha B5 A+ Craft has calibrated odds, estHoldH=6, Smart 8h (dep8/cost=0.95%%>0.8%%), 48h stop (got odds=%s hold=%s dur=%s stop=%s)",
            tostring(rCft.invAlpha.winOddsPct), tostring(rCft.invAlpha.estHoldH), tostring(rCft.invAlpha.listDurH), tostring(rCft.invAlpha.stopHours)))
    verifyCleanTipLines(rCft.invAlpha.whyLines, "InvAlpha A+ Craft whyLines")

    -- Verify opt-in Live Dip (includeLiveDip=true + fresh live_scan <= 30m + DrainR18 qr<=0.60, velAcc>=0.85)
    local snapDipNoLive = Top20.GetBuySnapshot(invEcon, { provenOnly = true, includeBoE = false, includeLiveDip = true, now = INV_NOW, force = true })
    check(findRowByID(snapDipNoLive.buyRows, DIP_APLUS_ID) == nil,
        "InvAlpha R4: even with includeLiveDip=true, snapshot-only Dip is rejected without fresh live_scan")
    _G.MerchantMasterDB.ahPrices[invEcon] = {
        _scannedAt = INV_NOW + 60,
        [DIP_APLUS_ID] = { price = 15000, qty = 20, at = INV_NOW + 60, absent = false },
        [DIP_BEAR_ID]  = { price = 15000, qty = 20, at = INV_NOW + 60, absent = false },
    }
    local iaLiveDipSnap = Top20.GetBuySnapshot(invEcon, { provenOnly = true, includeBoE = false, includeLiveDip = true, now = INV_NOW + 60, force = true })
    local rDip = findRowByID(iaLiveDipSnap.buyRows, DIP_APLUS_ID)
    check(rDip ~= nil and type(rDip.invAlpha) == "table", "InvAlpha R4 includes opt-in live-scan A+ Dip fixture")
    check(rDip.invAlpha.grade == "A+" and rDip.invAlpha.kind == "Dip",
        "InvAlpha Dip fixture graded A+ Dip (got " .. tostring(rDip.invAlpha.grade) .. " " .. tostring(rDip.invAlpha.kind) .. ")")
    check(approxEq(rDip.invAlpha.buyAtG, 1.50, 0.01) and rDip.invAlpha.sellAtG >= 1.81 and rDip.invAlpha.sellAtG <= 1.92 and rDip.invAlpha.maxQty == 4,
        string.format("InvAlpha B5 A+ Dip buyAtG/sellAtG/maxQty with real burnCycles deposit (got buy=%s sell=%s qty=%s)",
            tostring(rDip.invAlpha.buyAtG), tostring(rDip.invAlpha.sellAtG), tostring(rDip.invAlpha.maxQty)))
    check(rDip.invAlpha.winOddsPct <= 78 and rDip.invAlpha.winOddsPct >= 60 and rDip.invAlpha.estRelists >= 1 and type(rDip.invAlpha.whyText) == "string" and rDip.invAlpha.whyText:find("Dip %-25%%", 1, false) ~= nil,
        "InvAlpha B5 A+ Dip has calibrated odds, real burnCycles relists, and plain-English whyText (got odds=" .. tostring(rDip.invAlpha.winOddsPct) .. ", rel=" .. tostring(rDip.invAlpha.estRelists) .. ")")
    check(iaLiveDipSnap.buyRows[1].itemID == CRAFT_APLUS_ID,
        "InvAlpha ranks A+ Craft ahead of A+ Dip on grade tie")
    verifyCleanTipLines(rDip.invAlpha.whyLines, "InvAlpha A+ Dip whyLines")

    -- Verify bearish h24 dip is still excluded even under includeLiveDip=true + live_scan
    local rBearDip = findRowByID(iaLiveDipSnap.buyRows, DIP_BEAR_ID)
    check(rBearDip == nil,
        "InvAlpha R4 excludes bearish 1H h24 dip (HIST24 effS72 < -0.05 guard; got "
        .. tostring(rBearDip and rBearDip.invAlpha and rBearDip.invAlpha.grade) .. ")")
    _G.MerchantMasterDB.ahPrices[invEcon] = {}

    -- Verify UI toggle: InvAlpha Picks (75%+) + Strict/+BoE + Why it passes tooltip + zero frame leaks
    local uiHost = CreateFrame("Frame", nil, _G.UIParent)
    uiHost:SetSize(1320, 740)
    local iaView = Top20UI.Create(uiHost, {})
    iaView:SetData({ econKey = invEcon, now = INV_NOW })
    iaView:Show()
    local framesBefore = #createdFrames
    local regionsBefore = countAllRegions()
    check(iaView.provenBtn ~= nil and iaView.boeBtn ~= nil, "InvAlpha UI exposes provenBtn and boeBtn")
    check(iaView.provenBtn._txt:GetText() == "InvAlpha Picks (75%+)",
        "InvAlpha R3 UI button label updated to 'InvAlpha Picks (75%+)' (got '" .. tostring(iaView.provenBtn._txt:GetText()) .. "')")
    check(iaView._provenOnly == false, "InvAlpha UI defaults to legacy mode (_provenOnly == false)")
    iaView.provenBtn:GetScript("OnClick")(iaView.provenBtn)
    check(iaView._provenOnly == true, "InvAlpha UI clicking InvAlpha Picks toggles _provenOnly == true")
    check(iaView._buyCard._colBtns[2]._txt:GetText():find("ACTION", 1, true) ~= nil,
        "InvAlpha B6 UI swaps Buy column 2 header to ACTION")
    check(iaView._buyCard._colBtns[3]._txt:GetText():find("COST <=", 1, true) ~= nil,
        "InvAlpha B6 UI swaps Buy column 3 header to COST <=")
    check(tostring(iaView._buyCard._titleFs:GetText() or "") == "TOP 20 CRAFT & FLIP (PROVEN)",
        "InvAlpha B6 UI updates card title to TOP 20 CRAFT & FLIP (PROVEN)")
    check(iaView.boeBtn:IsShown() and iaView.boeBtn._txt:GetText() == "Strict",
        "InvAlpha UI shows Strict/BoE chip when InvAlpha Picks is ON")
    local ftTxtR3 = tostring(iaView._buyCard._ftLeft:GetText() or "")
    check(ftTxtR3:find("48h Craft stop | 24h SpotPeg", 1, true) ~= nil and ftTxtR3:find("max 50u / 400g", 1, true) ~= nil,
        "InvAlpha B6 UI footer shows '48h Craft stop | 24h SpotPeg' and 'max 50u / 400g' (got '" .. ftTxtR3 .. "')")
    iaView._buyCard._rows[1]:GetScript("OnEnter")(iaView._buyCard._rows[1])
    local sawStopFoot = false
    for _, ln in ipairs(_G.GameTooltip._lines or {}) do
        if tostring(ln or ""):find("48h Craft (24h SpotPeg)", 1, true) then sawStopFoot = true end
    end
    check(sawStopFoot, "InvAlpha B6 row tooltip footer shows '48h Craft (24h SpotPeg)'")
    iaView.provenBtn:GetScript("OnEnter")(iaView.provenBtn)
    local sawVwapTip = false
    for _, ln in ipairs(_G.GameTooltip._lines or {}) do
        if tostring(ln or ""):find("DEPTH VWAP <= 5%", 1, true) then sawVwapTip = true end
    end
    check(sawVwapTip, "InvAlpha R3 button tooltip mentions 'DEPTH VWAP <= 5%'")
    iaView.boeBtn:GetScript("OnClick")(iaView.boeBtn)
    check(iaView._includeBoE == true and iaView.boeBtn._txt:GetText() == "+BoE",
        "InvAlpha UI clicking Strict chip switches to +BoE")
    -- Toggle back to legacy and verify zero frame/region leaks
    iaView.provenBtn:GetScript("OnClick")(iaView.provenBtn)
    check(iaView._provenOnly == false and not iaView.boeBtn:IsShown(),
        "InvAlpha UI toggles cleanly back to legacy mode")
    check(#createdFrames == framesBefore and countAllRegions() == regionsBefore,
        string.format("InvAlpha UI zero frame/region leaks on toggle/hover (frames %d->%d, regions %d->%d)",
            framesBefore, #createdFrames, regionsBefore, countAllRegions()))

    -- Verify P1-1 (boeLoaded invalidates cacheKey) and P1-2 (boeBtnClick lazy-loads BoECatalog on ON only)
    local savedBoECat = ns.BoECatalog
    local mockLoaded = false
    local ensureCalls = 0
    ns.BoECatalog = {
        IsLoaded = function() return mockLoaded end,
        EnsureLoaded = function()
            ensureCalls = ensureCalls + 1
            mockLoaded = true
        end,
        GetItemIfLoaded = function() return nil end,
    }
    Top20.Invalidate()
    local boeSnap1 = Top20.GetBuySnapshot(invEcon, { provenOnly = true, includeBoE = true, now = INV_NOW })
    local boeSnap1Warm = Top20.GetBuySnapshot(invEcon, { provenOnly = true, includeBoE = true, now = INV_NOW })
    check(boeSnap1 == boeSnap1Warm, "P1-1: Top20 caches +BoE snapshot while BoECatalog IsLoaded stays false")
    mockLoaded = true
    local boeSnap2 = Top20.GetBuySnapshot(invEcon, { provenOnly = true, includeBoE = true, now = INV_NOW })
    check(boeSnap2 ~= boeSnap1, "P1-1: BoECatalog IsLoaded false->true invalidates stale Top20 cache immediately")
    -- Reset mockLoaded to false and test H.boeBtnClick
    mockLoaded = false
    ensureCalls = 0
    iaView._provenOnly = true
    iaView._includeBoE = false
    iaView.boeBtn:GetScript("OnClick")(iaView.boeBtn)
    check(iaView._includeBoE == true and ensureCalls == 1 and mockLoaded == true,
        "P1-2: Clicking +BoE ON calls BoECatalog.EnsureLoaded exactly once")
    iaView.boeBtn:GetScript("OnClick")(iaView.boeBtn)
    check(iaView._includeBoE == false and ensureCalls == 1,
        "P1-2: Clicking +BoE OFF does not call BoECatalog.EnsureLoaded")
    ns.BoECatalog = savedBoECat

    -- Cleanup synthetic catalog entries
    for id, v in pairs(savedItems) do ns.ITEMS[id] = v end
    for id, v in pairs(savedCls) do ns.ITEM_CLASS[id] = v end
    for id, v in pairs(savedSell) do ns.ITEM_VENDOR_SELL[id] = v end
    for id, v in pairs(savedRec) do ns.RECIPES_BY_OUTPUT[id] = v end
end

---------------------------------------------------------------------------------------------------
-- 9. InvAlpha R3 Tournament-Winning Rules (BoE Reserve, Dip A+ Only/VWAP, Craft B, 50u/400g, Odds)
---------------------------------------------------------------------------------------------------
do
    local r3Econ = "Top20-InvAlpha-R3-Test"
    resetInventoryState(r3Econ)
    local R3_NOW = 1797163200
    local savedItems, savedCls, savedSell, savedRec = {}, {}, {}, {}
    local function regR3(id, name, sell, cls)
        savedItems[id] = ns.ITEMS[id]
        savedCls[id] = ns.ITEM_CLASS[id]
        savedSell[id] = ns.ITEM_VENDOR_SELL[id]
        savedRec[id] = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[id]
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls or 7 }
        ns.ITEM_CLASS[id] = cls or 7
        ns.ITEM_VENDOR_SELL[id] = sell
    end

    local RG_LOW_ID      = 298001 -- 0.50g reagent
    local RG_HIGH_ID     = 298002 -- 50.00g reagent
    local RG_LOW_ID2     = 298003 -- distinct 0.50g reagent so R4 <=4 family cap does not conflate IQR/A tests
    local RG_BOE_ID      = 298004 -- distinct 0.50g reagent for BoE crowd reserve check
    local STRICT_LOW_ID  = 298010 -- Strict A+ craft w/ low turnover (~100g/d)
    local DIP_A_ID       = 298011 -- disc = 16% (old Dip A -> MUST exclude)
    local DIP_B_ID       = 298012 -- disc = 13% (old Dip B -> MUST exclude)
    local DIP_VWAP_ID    = 298013 -- Dip A+ w/ steep depth book -> trims to 3u
    local DIP_THIN_MGN   = 298014 -- Dip A+ eaten by high multi-relist dep -> < 6% net -> reject
    local CRAFT_B_PASS   = 298015 -- s7d = -0.25, cm >= 0.10 -> PASSES as B Craft
    local CRAFT_B_RISE   = 298016 -- s7d = +0.20, cm >= 0.10, ds = 8 -> REJECTED
    local CRAFT_B_LOWM   = 298017 -- s7d = -0.25, cm ~ 0.08 (<0.10) -> REJECTED
    local CRAFT_CAP_50U  = 298018 -- ds = 2000, cost = 1.05g -> maxQty == 50
    local CRAFT_CAP_400G = 298019 -- ds = 200, cost = 105g -> maxQty == 3 at 400g, 9 at 1000g
    local CRAFT_IQR_BAD  = 298020 -- high IQR (p25=10000, p75=20000, med=14000 -> iqrCv=0.71 > 0.50) -> drops from A+/A to B
    local CRAFT_A_ID     = 298021 -- Craft A (10% <= cm < 12%) -> odds == 80

    regR3(RG_LOW_ID,      "R3 Low Reagent",      50,    7)
    regR3(RG_HIGH_ID,     "R3 High Reagent",     100,   7)
    regR3(RG_LOW_ID2,     "R3 Low Reagent B",    50,    7)
    regR3(RG_BOE_ID,      "R3 BoE Reagent",      50,    7)
    regR3(STRICT_LOW_ID,  "R3 Strict A+ Craft",  100,   0)
    regR3(DIP_A_ID,       "R3 Old Dip A",        100,   7)
    regR3(DIP_B_ID,       "R3 Old Dip B",        100,   7)
    regR3(DIP_VWAP_ID,    "R3 Dip A+ VWAP",      100,   7)
    regR3(DIP_THIN_MGN,   "R3 Dip Thin Margin",  28000, 7) -- 2.8g sell -> 5600c/8h dep (1.87% of 30g); 2 relists = 11200c
    regR3(CRAFT_B_PASS,   "R3 Craft B Declining",100,   0)
    regR3(CRAFT_B_RISE,   "R3 Craft B Rising",   100,   0)
    regR3(CRAFT_B_LOWM,   "R3 Craft B LowMgn",   100,   0)
    regR3(CRAFT_CAP_50U,  "R3 Craft 50u Cap",    100,   0)
    regR3(CRAFT_CAP_400G, "R3 Craft 400g Cap",   100,   0)
    regR3(CRAFT_IQR_BAD,  "R3 Craft High IQR",   100,   0)
    regR3(CRAFT_A_ID,     "R3 Craft A",          100,   0)

    local function setRec(outId, rgId, qty)
        ns.RECIPES_BY_OUTPUT[outId] = {
            { prof = "alchemy", name = "R3 Craft " .. outId, outputItemID = outId, cd = 0,
              reagents = { { itemID = rgId, qty = qty } } },
        }
    end
    setRec(STRICT_LOW_ID,  RG_LOW_ID,  2) -- raw=1.00g, cost=1.05g
    setRec(CRAFT_B_PASS,   RG_LOW_ID,  2) -- raw=1.00g, cost=1.05g
    setRec(CRAFT_B_RISE,   RG_LOW_ID,  2) -- raw=1.00g, cost=1.05g
    setRec(CRAFT_B_LOWM,   RG_LOW_ID,  2) -- raw=1.00g, cost=1.05g
    setRec(CRAFT_CAP_50U,  RG_LOW_ID,  2) -- raw=1.00g, cost=1.05g
    setRec(CRAFT_CAP_400G, RG_HIGH_ID, 2) -- raw=100.00g, cost=105.00g
    setRec(CRAFT_IQR_BAD,  RG_LOW_ID2, 2) -- raw=1.00g, cost=1.05g
    setRec(CRAFT_A_ID,     RG_LOW_ID2, 2) -- raw=1.00g, cost=1.05g

    local items = {
        { id = RG_LOW_ID,  spot = 5000,   mkt = 5000,   hist = 5000,   qty = 5000, vel = 500, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_LOW_ID2, spot = 5000,   mkt = 5000,   hist = 5000,   qty = 5000, vel = 500, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_BOE_ID,  spot = 5000,   mkt = 5000,   hist = 5000,   qty = 5000, vel = 500, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_HIGH_ID, spot = 500000, mkt = 500000, hist = 500000, qty = 500,  vel = 200, obsHours = 168,
          h7d = { 500000, 500000, 500000, 500000, 500000, 500000, 500000, 500000 }, h24 = mkSteadyH24(500000) },

        -- (a) Low-turnover Strict A+ craft (turnover = 1.40g * 20 = 28g/d, far below 60 BoE crafts!)
        { id = STRICT_LOW_ID, spot = 14000, mkt = 14000, hist = 14000, qty = 20, vel = 20, obsHours = 168,
          h7d = { 14000, 14000, 14000, 14000, 14000, 14000, 14000, 14000 }, h24 = mkSteadyH24(14000) },

        -- (b) Dip A (16%) & Dip B (13%) MUST be dropped; Dip A+ w/ steep VWAP trims to 3u (when includeLiveDip=true + live_scan)
        { id = DIP_A_ID, spot = 16800, mkt = 20000, hist = 20000, qty = 40, vel = 40, est24hSold = 40, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 20000 },
          q7d = { 100, 100, 100, 100, 100, 100, 100, 100 },
          q24 = { 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100 },
          h24 = mkSteadyH24(16800) },
        { id = DIP_B_ID, spot = 17400, mkt = 20000, hist = 20000, qty = 40, vel = 40, est24hSold = 40, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 20000 },
          q7d = { 100, 100, 100, 100, 100, 100, 100, 100 },
          q24 = { 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100 },
          h24 = mkSteadyH24(17400) },
        { id = DIP_VWAP_ID, spot = 15000, mkt = 20000, hist = 20000, qty = 100, vel = 100, est24hSold = 100, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 20000 },
          q7d = { 200, 200, 200, 200, 200, 200, 200, 200 },
          q24 = { 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200 },
          h24 = mkSteadyH24(15000),
          depth = { { 15000, 3 }, { 25000, 20 } } },
        -- DIP_THIN_MGN: spot=30g, anchor=38g (disc=21%), qr=1.0 -> hold=10h -> 2 relists*0.56g=1.12g;
        --   sellAt = min(ceil((300000*1.12+11200)/0.95), floor(380000*0.96)=364800) = 364800
        --   wait: (0.95*364800 - 300000 - 11200) = 35360 (~11.8%). Use anchor=34g? Wait: 1-30/34=11% (<20%).
        --   To test <6% net after multi-relist: make qr=1.4 -> hold=14h -> 2 relists, ahNet=0.95, spot=300000, anchor=376000 (disc=20.2%), dep=5800 (1.93%<=2%):
        --   wait floor(376000*0.96)=360960; (0.95*360960 - 300000 - 2*5800)=31312 (10.4%). With neutral AH (15% cut) or qr=1.5?
        --   Wait: 0.95 * 0.96 * 1.25 - 1 - 2*0.02 = 1.14 - 1 - 0.04 = 0.10. At anchor=375000 (disc=20%), 0.95*360000-300000-11600=30400 (10.1%).
        --   With neutral? No, keep non-neutral: at qr=1.5, hold=15h -> 2 relists; what if spot=100g, anchor=126g, qty=30, med7=30 -> qr=1? Test with mock dep via neutral or evaluateInvAlpha directly below!

        -- (c) Craft B: s7d = -0.25 (early 20000, late 15000 -> -25%), M1 conditional guard requires cm >= 22% & stockDays <= 2.5
        { id = CRAFT_B_PASS, spot = 15000, mkt = 15000, hist = 15000, qty = 20, vel = 20, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 15000, 15000, 15000, 15000 }, h24 = mkSteadyH24(15000) },
        -- CRAFT_B_RISE: s7d = +0.20 (early 12500, late 15000 -> +20%), ds = 8 (< 10 so only eligible for B -> rejected because s7d > +0.05!)
        { id = CRAFT_B_RISE, spot = 14000, mkt = 14000, hist = 14000, qty = 20, vel = 8, obsHours = 168,
          h7d = { 12500, 12500, 12500, 12500, 15000, 15000, 15000, 15000 }, h24 = mkSteadyH24(14000) },
        -- CRAFT_B_LOWM: s7d = -0.25, spot=12500 -> sellAt=floor(0.97*12500)=12125 -> (0.95*12125-10500-100)/10500 = +8.75% < 10% -> REJECTED!
        { id = CRAFT_B_LOWM, spot = 12500, mkt = 12500, hist = 12500, qty = 20, vel = 20, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 15000, 15000, 15000, 15000 }, h24 = mkSteadyH24(12500) },

        -- (d) 50u cap (ds=2000 -> 0.10*2000=200 -> clamped to 50) & 400g cap (cost=105g -> 3u @ 400g, 9u @ 1000g)
        { id = CRAFT_CAP_50U,  spot = 14000,   mkt = 14000,   hist = 14000,   qty = 500, vel = 2000, obsHours = 168,
          h7d = { 14000, 14000, 14000, 14000, 14000, 14000, 14000, 14000 }, h24 = mkSteadyH24(14000) },
        { id = CRAFT_CAP_400G, spot = 1400000, mkt = 1400000, hist = 1400000, qty = 200, vel = 200,  obsHours = 168,
          h7d = { 1400000, 1400000, 1400000, 1400000, 1400000, 1400000, 1400000, 1400000 }, h24 = mkSteadyH24(1400000) },

        -- (e) IQR volatility gate: sorted 7 bars = {14800x4, 23000x3} -> p25=14800, med=14800, p75=23000 -> iqrCv=0.554 (0.50 < iqrCv <= 0.65)!
        --   With M1 conditional guard, 0.50 < iqrCv <= 0.65 & high cm >= 22% lands in Craft B (while iqrCv > 0.65 is rejected in Section 11).
        { id = CRAFT_IQR_BAD, spot = 14800, mkt = 14800, hist = 14800, qty = 20, vel = 20, obsHours = 168,
          h7d = { 23000, 23000, 23000, 23000, 14800, 14800, 14800, 14800 }, h24 = mkSteadyH24(14800) },
        -- CRAFT_A_ID: R4 sellAt=floor(0.95*12950)=12302 -> (0.95*12302-10500)/10500 = 11.30% (10% <= cm < 12%!) -> Grade A Craft, odds=84!
        { id = CRAFT_A_ID, spot = 12950, mkt = 12950, hist = 12950, qty = 20, vel = 20, obsHours = 168,
          h7d = { 12950, 12950, 12950, 12950, 12950, 12950, 12950, 12950 }, h24 = mkSteadyH24(12950) },
    }

    -- Add 60 high-turnover BoE crafts (5,000g/day each) to verify +BoE reserve NEVER evicts STRICT_LOW_ID (28g/day)!
    local boeMock = {}
    for k = 1, 60 do
        local bid = 298100 + k
        savedItems[bid] = ns.ITEMS[bid]
        savedCls[bid] = ns.ITEM_CLASS[bid]
        savedSell[bid] = ns.ITEM_VENDOR_SELL[bid]
        savedRec[bid] = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[bid]
        ns.ITEMS[bid] = { id = bid, name = "R3 BoE Craft " .. k, sell = 1000, classID = 4 }
        ns.ITEM_CLASS[bid] = 4
        ns.ITEM_VENDOR_SELL[bid] = 1000
        boeMock[bid] = { name = "R3 BoE Craft " .. k, sellPrice = 1000 }
        setRec(bid, RG_BOE_ID, 2)
        items[#items + 1] = { id = bid, spot = 500000, mkt = 500000, hist = 500000, qty = 20, vel = 100, obsHours = 168,
            h7d = { 500000, 500000, 500000, 500000, 500000, 500000, 500000, 500000 }, h24 = mkSteadyH24(500000) }
    end

    local savedBoE = ns.BoECatalog
    ns.BoECatalog = {
        IsLoaded = function() return true end,
        EnsureLoaded = function() end,
        GetItemIfLoaded = function(id) return boeMock[id] end,
    }
    ingestCustomSnapshot(r3Econ, R3_NOW, { items = items })

    local snapDef = Top20.GetBuySnapshot(r3Econ, { provenOnly = true, includeBoE = true, now = R3_NOW, force = true })
    local rStrict = findRowByID(snapDef.buyRows, STRICT_LOW_ID)
    check(rStrict ~= nil and rStrict.invAlpha.grade == "A+" and rStrict.invAlpha.kind == "Craft" and rStrict.invAlpha.winOddsPct == 88,
        "R4 (a): 60 high-turnover BoE crafts do NOT evict low-turnover Strict A+ craft #" .. STRICT_LOW_ID)

    check(findRowByID(snapDef.buyRows, DIP_A_ID) == nil, "R4 (b): Dip A (16% disc) excluded")
    check(findRowByID(snapDef.buyRows, DIP_B_ID) == nil, "R4 (b): Dip B (13% disc) excluded")
    check(findRowByID(snapDef.buyRows, DIP_VWAP_ID) == nil, "R4 (b): Default Craft-Only excludes snapshot Dip A+ when includeLiveDip=false")

    local rBPass = findRowByID(snapDef.buyRows, CRAFT_B_PASS)
    check(rBPass ~= nil and rBPass.invAlpha.kind == "Craft" and rBPass.invAlpha.grade == "B",
        "R4 (c): Craft B passes with s7d=-25% and margin>=10% (got " .. tostring(rBPass and rBPass.invAlpha.grade) .. ")")
    check(rBPass.invAlpha.winOddsPct == 80
        and rBPass.invAlpha.whyText:find("Margin >= 10% at current floor (s7d <= +5%)", 1, true) ~= nil
        and rBPass.invAlpha.whyText:find("Steady, not crashing", 1, true) == nil,
        "R4 (c): Craft B has 80% odds and updated s7d<=+5% whyText (got odds=" .. tostring(rBPass.invAlpha.winOddsPct) .. " '" .. tostring(rBPass.invAlpha.whyText) .. "')")
    check(findRowByID(snapDef.buyRows, CRAFT_B_RISE) == nil,
        "R4 (c): Craft B rejects rising whipsaw s7d=+20%")
    check(findRowByID(snapDef.buyRows, CRAFT_B_LOWM) == nil,
        "R4 (c): Craft B rejects margin < 10% even with s7d=-25%")

    local rCap50 = findRowByID(snapDef.buyRows, CRAFT_CAP_50U)
    check(rCap50 ~= nil and rCap50.invAlpha.maxQty == 50,
        "R4 (d): Cheap high-velocity Craft A+ clamped to max 50u (got " .. tostring(rCap50 and rCap50.invAlpha.maxQty) .. ")")
    local rCap400 = findRowByID(snapDef.buyRows, CRAFT_CAP_400G)
    check(rCap400 ~= nil and rCap400.invAlpha.maxQty == 3,
        "R4 (d): Default 400g cap limits 105g Craft A+ to 3u (got " .. tostring(rCap400 and rCap400.invAlpha.maxQty) .. ")")
    local snap1000 = Top20.GetBuySnapshot(r3Econ, { provenOnly = true, includeBoE = true, maxPosG = 1000, now = R3_NOW, force = true })
    local rCap1000 = findRowByID(snap1000.buyRows, CRAFT_CAP_400G)
    check(rCap1000 ~= nil and rCap1000.invAlpha.maxQty == 9,
        "R4 (d): Caller override maxPosG=1000 lifts 105g Craft A+ to 9u (got " .. tostring(rCap1000 and rCap1000.invAlpha.maxQty) .. ")")

    -- (e) Honest monotone odds (88 / 84 / 80 / 78) + Craft-first ordering + IQR gate + opt-in Live Dip VWAP
    local rCraftA = findRowByID(snapDef.buyRows, CRAFT_A_ID)
    check(rCraftA ~= nil and rCraftA.invAlpha.grade == "A" and rCraftA.invAlpha.winOddsPct == 84,
        "R4 (e): Craft A graded A with 84% odds (got " .. tostring(rCraftA and rCraftA.invAlpha.grade) .. "/" .. tostring(rCraftA and rCraftA.invAlpha.winOddsPct) .. ")")
    local rIqr = findRowByID(snapDef.buyRows, CRAFT_IQR_BAD)
    check(rIqr ~= nil and rIqr.invAlpha.grade == "B" and rIqr.invAlpha.winOddsPct == 80 and rIqr.invAlpha.iqrCv > 0.50,
        "R4 (e): High iqrCv (>0.50) blocks A+/A and lands in Craft B with 80% odds (got grade=" .. tostring(rIqr and rIqr.invAlpha.grade) .. ", iqrCv=" .. tostring(rIqr and rIqr.invAlpha.iqrCv) .. ")")

    -- Opt-in Live Dip verification (requires includeLiveDip=true + fresh live_scan <= 30m + non-BoE)
    _G.MerchantMasterDB.ahPrices[r3Econ] = {
        _scannedAt = R3_NOW + 60,
        [DIP_A_ID]    = { price = 16800, qty = 40,  at = R3_NOW + 60, absent = false },
        [DIP_B_ID]    = { price = 17400, qty = 40,  at = R3_NOW + 60, absent = false },
        [DIP_VWAP_ID] = { price = 15000, qty = 100, at = R3_NOW + 60, absent = false },
    }
    local snapLiveDip = Top20.GetBuySnapshot(r3Econ, { provenOnly = true, includeBoE = true, includeLiveDip = true, now = R3_NOW + 60, force = true })
    check(findRowByID(snapLiveDip.buyRows, DIP_A_ID) == nil, "R4 (b): Live Dip A (16% disc) excluded")
    check(findRowByID(snapLiveDip.buyRows, DIP_B_ID) == nil, "R4 (b): Live Dip B (13% disc) excluded")
    local rVwap = findRowByID(snapLiveDip.buyRows, DIP_VWAP_ID)
    check(rVwap ~= nil and rVwap.invAlpha.kind == "Dip" and rVwap.invAlpha.grade == "A+",
        "R4 (b): Opt-in live-scan Dip A+ VWAP fixture qualifies as A+ Dip")
    check(rVwap.invAlpha.maxQty == 3,
        "R4 (b): Dip A+ DEPTH VWAP <= 5% guard trims qty 15 -> 3 (got " .. tostring(rVwap.invAlpha.maxQty) .. ")")
    check(rVwap.invAlpha.winOddsPct <= 78 and rVwap.invAlpha.winOddsPct >= 60 and rVwap.invAlpha.estRelists >= 1,
        "R4/B5 (b): Live Dip A+ has calibrated odds and real burnCycles relists (got odds=" .. tostring(rVwap.invAlpha.winOddsPct) .. ", rel=" .. tostring(rVwap.invAlpha.estRelists) .. ")")
    local _, idxB = findRowByID(snapLiveDip.buyRows, CRAFT_B_PASS)
    local _, idxDip = findRowByID(snapLiveDip.buyRows, DIP_VWAP_ID)
    check(idxB ~= nil and idxDip ~= nil and idxB < idxDip,
        string.format("R4 (e): Craft B ranks strictly ahead of Dip A+ (CraftB=%s, DipA+=%s)", tostring(idxB), tostring(idxDip)))

    local snapStrictLive = Top20.GetBuySnapshot(r3Econ, { provenOnly = true, includeBoE = false, includeLiveDip = true, now = R3_NOW + 60, force = true })
    local rDipCheck = findRowByID(snapStrictLive.buyRows, DIP_VWAP_ID)
    check(rDipCheck ~= nil and rDipCheck.invAlpha.grade == "A+", "R4 (b): Opt-in Live Dip A+ present in Strict mode too")
    _G.MerchantMasterDB.ahPrices[r3Econ] = {}

    -- Restore
    ns.BoECatalog = savedBoE
    for id, v in pairs(savedItems) do ns.ITEMS[id] = v end
    for id, v in pairs(savedCls) do ns.ITEM_CLASS[id] = v end
    for id, v in pairs(savedSell) do ns.ITEM_VENDOR_SELL[id] = v end
    for id, v in pairs(savedRec) do ns.RECIPES_BY_OUTPUT[id] = v end
end

---------------------------------------------------------------------------------------------------
-- 10. R4 Locked Spec Unit Tests: P0 Math, CraftFlow v4, Sentiment (+1/0/-1) & Sell Windows T1..T7
---------------------------------------------------------------------------------------------------
do
    local H = Top20._helpers
    check(type(H) == "table", "R4 Section 10: Top20._helpers exposed")

    -- ---------------------------------------------------------------------------------------------
    -- 10A. P0 Math Fixes & CraftFlow v4 (ahDaily, daily[1..7] vs [2..8], isCommodity, Adapt15,
    --      C2_Vwap101_110 + 1.05x fallback, LiqCap400 + 2-hop FamCap, velAcc, Craft B qr<=2.5, Tip)
    -- ---------------------------------------------------------------------------------------------
    local r4Econ = "Top20-R4-Core-Test"
    resetInventoryState(r4Econ)
    local R4_NOW = 1797600000
    local savedItems, savedCls, savedSell, savedRec = {}, {}, {}, {}
    local function regR4(id, name, sell, cls)
        savedItems[id] = ns.ITEMS[id]
        savedCls[id] = ns.ITEM_CLASS[id]
        savedSell[id] = ns.ITEM_VENDOR_SELL[id]
        savedRec[id] = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[id]
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls or 7 }
        ns.ITEM_CLASS[id] = cls or 7
        ns.ITEM_VENDOR_SELL[id] = sell
    end

    -- 10A.1 isCommodity stack deposit vs non-commodity per-unit deposit
    local depCommSingle = H.calcDep8C(20, false, true, 1)
    local depCommBatch  = H.calcBatchDep8C(20, 49, false, true) -- 20c * 49 * 0.15 = 147c -> 3 stacks * 100c floor = 300c (vs 4900c per-unit!)
    local depNonComm    = H.calcBatchDep8C(20, 49, false, false)
    check(depCommSingle == 100 and depCommBatch == 300 and depNonComm == 4900,
        string.format("R4 10A: isCommodity stack deposit (single=%s, batch49=%s, nonComm49=%s)",
            tostring(depCommSingle), tostring(depCommBatch), tostring(depNonComm)))

    -- 10A.2 ahDaily lastP/price/obsP/minP fallback + daily[1..7] Craft vs scoped daily[2..8] Dip
    local curDayR4 = math.floor(R4_NOW / 86400)
    local AHD_ID = 297001
    regR4(AHD_ID, "R4 ahDaily Item", 50, 7)
    _G.MerchantMasterDB.ahDaily = _G.MerchantMasterDB.ahDaily or {}
    local prevAhDaily = _G.MerchantMasterDB.ahDaily[r4Econ]
    _G.MerchantMasterDB.ahDaily[r4Econ] = {
        [AHD_ID] = {
            { d = curDayR4 - 6, lastP = 20000 },
            { d = curDayR4 - 5, price = 20000 },
            { d = curDayR4 - 4, obsP  = 20000 },
            { d = curDayR4 - 3, minP  = 20000 },
            { d = curDayR4 - 2, lastP = 20000 },
            { d = curDayR4 - 1, lastP = 20000 },
            { d = curDayR4,     lastP = 10000 }, -- Day-0 crash bar!
        },
    }
    local stAhd = H.computeInvAlphaStats(AHD_ID, r4Econ, 10000, 10, true, 168, true, curDayR4)
    check(stAhd ~= nil and stAhd.histHours7d >= 144 and approxEq(stAhd.dipMed72hC, 20000, 1) and approxEq(stAhd.dipMed7dC, 20000, 1),
        string.format("R4 10A: ahDaily reads lastP/price/obsP/minP and scopes Dip anchor to prior daily[2..8] (dipMed72h=%s, dipMed7d=%s)",
            tostring(stAhd and stAhd.dipMed72hC), tostring(stAhd and stAhd.dipMed7dC)))
    _G.MerchantMasterDB.ahDaily[r4Econ] = prevAhDaily

    -- 10A.3 Full CraftFlow v4 scenario: C2_Vwap101_110 + fallback, numMade batching, Adapt15 24h vs 8h,
    --       LiqCap400 adaptive bankroll + 2-hop FamCap (<=4 slots), velAcc ranking, Craft B qr<=2.5, UI Tip
    local RG_DEPTH_OK  = 297010 -- full DEPTH coverage -> 1.01x depth VWAP
    local RG_NO_DEPTH  = 297011 -- no DEPTH -> mandatory 1.05x fallback
    local RG_FAM_ROOT  = 297012 -- shared root reagent for 6 crafts -> FamCap caps at <=4!
    local RG_VEL_A     = 297013 -- reagent for velAcc low
    local RG_VEL_B     = 297014 -- reagent for velAcc high
    local RG_ADAPT_HI  = 297015 -- reagent for Adapt15 8h (dep8 > 1.5%)
    local RG_QR_B      = 297016 -- reagent for Craft B qr test
    local CFT_VWAP_OK  = 297020 -- yields=2, full DEPTH -> usedDepthVwap=true, 1.01x
    local CFT_FALLBACK = 297021 -- no DEPTH -> usedDepthVwap=false, 1.05x
    local CFT_ADAPT_8H = 297022 -- dep8 = 2.0% > 1.5% -> Adapt15 picks 8h (listDurH==8)
    local CFT_VEL_LOW  = 297023 -- est24hSold/ds = 0.50 -> velAcc=0.60
    local CFT_VEL_HIGH = 297024 -- est24hSold/ds = 2.00 -> velAcc=1.60
    local CFT_B_QR_OK  = 297025 -- Craft B qr=2.2 <= 2.5 -> PASS
    local CFT_B_QR_BAD = 297026 -- Craft B qr=3.0 > 2.5 -> REJECT
    local CFT_BANK_CAP = 297027 -- expensive craft (50g cost) to test LiqCap400 bankrollG=500 -> maxPosG=160 (3u)
    local RG_EXP_50G   = 297028

    regR4(RG_DEPTH_OK,  "R4 Depth Reagent",    50, 7)
    regR4(RG_NO_DEPTH,  "R4 NoDepth Reagent",  50, 7)
    regR4(RG_FAM_ROOT,  "R4 Family Root Mat",  50, 7)
    regR4(RG_VEL_A,     "R4 Vel Mat A",        50, 7)
    regR4(RG_VEL_B,     "R4 Vel Mat B",        50, 7)
    regR4(RG_ADAPT_HI,  "R4 Adapt Mat",        50, 7)
    regR4(RG_QR_B,      "R4 QR Mat",           50, 7)
    regR4(RG_EXP_50G,   "R4 Exp Mat",         100, 7)
    regR4(CFT_VWAP_OK,  "R4 Craft VWAP Yield2", 50, 0)
    regR4(CFT_FALLBACK, "R4 Craft Fallback",    50, 0)
    regR4(CFT_ADAPT_8H, "R4 Craft Adapt8h",  1400, 0) -- 1400c sell -> 15% = 210c dep8; cost=10500c -> 2.0% (>1.5% <=3% -> 8h!)
    regR4(CFT_VEL_LOW,  "R4 Craft VelLow",     50, 0)
    regR4(CFT_VEL_HIGH, "R4 Craft VelHigh",    50, 0)
    regR4(CFT_B_QR_OK,  "R4 Craft B QR 2.2",   50, 0)
    regR4(CFT_B_QR_BAD, "R4 Craft B QR 3.0",   50, 0)
    regR4(CFT_BANK_CAP, "R4 Craft BankCap",   100, 0)

    local function setRecR4(outId, rgId, qty, numMade)
        ns.RECIPES_BY_OUTPUT[outId] = {
            { prof = "alchemy", name = "R4 Recipe " .. outId, outputItemID = outId, cd = 0,
              numMade = numMade or 1,
              reagents = { { itemID = rgId, qty = qty } } },
        }
    end
    setRecR4(CFT_VWAP_OK,  RG_DEPTH_OK, 4, 2) -- 4 mats / yield 2 = 2 mats/unit -> 10000c raw; 1.01x depth = 10100c!
    setRecR4(CFT_FALLBACK, RG_NO_DEPTH, 2, 1) -- 10000c raw -> 1.05x fallback = 10500c!
    setRecR4(CFT_ADAPT_8H, RG_ADAPT_HI, 2, 1)
    setRecR4(CFT_VEL_LOW,  RG_VEL_A,    2, 1)
    setRecR4(CFT_VEL_HIGH, RG_VEL_B,    2, 1)
    setRecR4(CFT_B_QR_OK,  RG_QR_B,     2, 1)
    setRecR4(CFT_B_QR_BAD, RG_QR_B,     2, 1)
    setRecR4(CFT_BANK_CAP, RG_EXP_50G,  2, 1) -- 50g raw -> 52.5g cost -> @160g cap = 3u, @400g = 7u

    local r4Items = {
        { id = RG_DEPTH_OK, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000),
          depth = { { 5000, 50 }, { 5200, 50 } } },
        { id = RG_NO_DEPTH, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_FAM_ROOT, spot = 5000, mkt = 5000, hist = 5000, qty = 500, vel = 500, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_VEL_A, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_VEL_B, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_ADAPT_HI, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_QR_B, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
          h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) },
        { id = RG_EXP_50G, spot = 250000, mkt = 250000, hist = 250000, qty = 200, vel = 200, obsHours = 168,
          h7d = { 250000, 250000, 250000, 250000, 250000, 250000, 250000, 250000 }, h24 = mkSteadyH24(250000) },

        { id = CFT_VWAP_OK, spot = 14000, mkt = 14000, hist = 14000, qty = 20, vel = 50, obsHours = 168, isCommodity = true,
          h7d = { 14000, 14000, 14000, 14000, 14000, 14000, 14000, 14000 }, h24 = mkSteadyH24(14000) },
        { id = CFT_FALLBACK, spot = 14000, mkt = 14000, hist = 14000, qty = 20, vel = 50, obsHours = 168, isCommodity = true,
          h7d = { 14000, 14000, 14000, 14000, 14000, 14000, 14000, 14000 }, h24 = mkSteadyH24(14000) },
        { id = CFT_ADAPT_8H, spot = 14500, mkt = 14500, hist = 14500, qty = 20, vel = 40, obsHours = 168, isCommodity = false,
          h7d = { 14500, 14500, 14500, 14500, 14500, 14500, 14500, 14500 }, h24 = mkSteadyH24(14500) },
        { id = CFT_VEL_LOW, spot = 14000, mkt = 14000, hist = 14000, qty = 20, vel = 40, est24hSold = 20, obsHours = 168,
          h7d = { 14000, 14000, 14000, 14000, 14000, 14000, 14000, 14000 }, h24 = mkSteadyH24(14000) },
        { id = CFT_VEL_HIGH, spot = 14000, mkt = 14000, hist = 14000, qty = 20, vel = 40, est24hSold = 80, obsHours = 168,
          h7d = { 14000, 14000, 14000, 14000, 14000, 14000, 14000, 14000 }, h24 = mkSteadyH24(14000) },
        { id = CFT_B_QR_OK, spot = 15000, mkt = 15000, hist = 15000, qty = 44, vel = 20, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 15000, 15000, 15000, 15000 },
          q7d = { 20, 20, 20, 20, 20, 20, 20, 20 }, h24 = mkSteadyH24(15000) },
        { id = CFT_B_QR_BAD, spot = 15000, mkt = 15000, hist = 15000, qty = 60, vel = 20, obsHours = 168,
          h7d = { 20000, 20000, 20000, 20000, 15000, 15000, 15000, 15000 },
          q7d = { 20, 20, 20, 20, 20, 20, 20, 20 }, h24 = mkSteadyH24(15000) },
        { id = CFT_BANK_CAP, spot = 750000, mkt = 750000, hist = 750000, qty = 20, vel = 100, obsHours = 168,
          h7d = { 750000, 750000, 750000, 750000, 750000, 750000, 750000, 750000 }, h24 = mkSteadyH24(750000) },
    }
    -- 6 crafts all sharing RG_FAM_ROOT to verify 2-hop FamCap <= 4 slots
    local famIds = {}
    for k = 1, 6 do
        local fid = 297040 + k
        famIds[k] = fid
        regR4(fid, "R4 Fam Craft " .. k, 50, 0)
        setRecR4(fid, RG_FAM_ROOT, 2, 1)
        r4Items[#r4Items + 1] = {
            id = fid, spot = 15000 + k * 200, mkt = 15000 + k * 200, hist = 15000 + k * 200,
            qty = 20, vel = 40, obsHours = 168,
            h7d = { 15000, 15000, 15000, 15000, 15000, 15000, 15000, 15000 }, h24 = mkSteadyH24(15000 + k * 200),
        }
    end
    for k = 1, 45 do
        local pid = 297100 + k
        regR4(pid, "R4 Pad " .. k, 10, 7)
        r4Items[#r4Items + 1] = { id = pid, spot = 10000, mkt = 10000, hist = 10000, qty = 50, vel = 5, obsHours = 168 }
    end

    ingestCustomSnapshot(r4Econ, R4_NOW, { items = r4Items })
    local r4Snap = Top20.GetBuySnapshot(r4Econ, { provenOnly = true, includeBoE = false, now = R4_NOW, force = true })

    local rVwapOk = findRowByID(r4Snap.buyRows, CFT_VWAP_OK)
    local rFallbk = findRowByID(r4Snap.buyRows, CFT_FALLBACK)
    check(rVwapOk ~= nil and rVwapOk.invAlpha.usedDepthVwap == true and approxEq(rVwapOk.invAlpha.buyAtG, 1.01, 0.01),
        string.format("R4 10A: C2_Vwap101_110 uses 1.01x DEPTH VWAP on 100%% coverage w/ yield=2 (used=%s buy=%s)",
            tostring(rVwapOk and rVwapOk.invAlpha.usedDepthVwap), tostring(rVwapOk and rVwapOk.invAlpha.buyAtG)))
    check(rFallbk ~= nil and rFallbk.invAlpha.usedDepthVwap == false and approxEq(rFallbk.invAlpha.buyAtG, 1.05, 0.01),
        string.format("R4 10A: Absent DEPTH falls back to mandatory 1.05x raw craft (used=%s buy=%s)",
            tostring(rFallbk and rFallbk.invAlpha.usedDepthVwap), tostring(rFallbk and rFallbk.invAlpha.buyAtG)))
    check(rVwapOk.invAlpha.listDurH == 24, "R4 10A: Adapt15 selects 24h when dep8 <= 1.5%")
    local rAd8 = findRowByID(r4Snap.buyRows, CFT_ADAPT_8H)
    check(rAd8 ~= nil and rAd8.invAlpha.listDurH == 8,
        "R4 10A: Adapt15 selects 8h when dep8 > 1.5% (got " .. tostring(rAd8 and rAd8.invAlpha.listDurH) .. ")")

    local rVL, idxVL = findRowByID(r4Snap.buyRows, CFT_VEL_LOW)
    local rVH, idxVH = findRowByID(r4Snap.buyRows, CFT_VEL_HIGH)
    check(rVL ~= nil and rVH ~= nil and approxEq(rVL.invAlpha.velAcc, 0.60, 0.01) and approxEq(rVH.invAlpha.velAcc, 1.60, 0.01)
        and rVH.invAlpha.evGpdSlot > rVL.invAlpha.evGpdSlot * 2.0 and idxVH < idxVL,
        string.format("R4 10A: velAcc clamps [0.60..1.60] and ranks accelerating craft ahead (velL=%s velH=%s idxH=%s idxL=%s)",
            tostring(rVL and rVL.invAlpha.velAcc), tostring(rVH and rVH.invAlpha.velAcc), tostring(idxVH), tostring(idxVL)))

    check(findRowByID(r4Snap.buyRows, CFT_B_QR_OK) ~= nil, "R4 10A: Craft B accepts qr=2.2 <= 2.5")
    check(findRowByID(r4Snap.buyRows, CFT_B_QR_BAD) == nil, "R4 10A: Craft B rejects qr=3.0 > 2.5")

    local famCount = 0
    for k = 1, 6 do
        if findRowByID(r4Snap.buyRows, famIds[k]) ~= nil then famCount = famCount + 1 end
    end
    check(famCount <= 4 and famCount >= 1,
        "R4 10A: 2-hop reagent family cap limits shared-reagent crafts to <= 4 slots (got " .. tostring(famCount) .. ")")

    -- LiqCap400 adaptive bankroll cap (bankrollG=500 -> maxPosG=160 -> 3u at 52.5g; bankrollG=2000 -> 400 -> 7u)
    local r4Bank500 = Top20.GetBuySnapshot(r4Econ, { provenOnly = true, includeBoE = false, bankrollG = 500, now = R4_NOW, force = true })
    local rB500 = findRowByID(r4Bank500.buyRows, CFT_BANK_CAP)
    local rBDef = findRowByID(r4Snap.buyRows, CFT_BANK_CAP)
    check(rB500 ~= nil and approxEq(rB500.invAlpha.maxPosG, 160.0, 0.1) and rB500.invAlpha.maxQty == 3
        and rBDef ~= nil and approxEq(rBDef.invAlpha.maxPosG, 400.0, 0.1) and rBDef.invAlpha.maxQty == 7,
        string.format("R4 10A: LiqCap400 adaptive bankrollG=500 -> 160g/3u vs default 400g/7u (got %s/%s vs %s/%s)",
            tostring(rB500 and rB500.invAlpha.maxPosG), tostring(rB500 and rB500.invAlpha.maxQty),
            tostring(rBDef and rBDef.invAlpha.maxPosG), tostring(rBDef and rBDef.invAlpha.maxQty)))

    -- Pure-ASCII UI Tip line on InvAlpha rows
    check(type(rVwapOk.invAlpha.whyText) == "string"
        and rVwapOk.invAlpha.whyText:find("Tip: Craft & post 08:00-11:00 CET (+20:00 CET if 2x/d, Wed reset peak); use 8h when crowded or dep > 0.8%", 1, true) ~= nil,
        "R4 10A: InvAlpha whyLines includes pure-ASCII session timing & Smart 8h/24h tip")

    -- ---------------------------------------------------------------------------------------------
    -- 10B. News & Patch Sentiment (+1 / 0 / -1): DB Schema, 0B Prune, 50-Tag Cap, 3d Default TTL,
    --      36/36 Herbs, 12-Vector Fuzz, 6-Cycle BF Convergence, not direct Guard & NewsP4 Buy Rules
    -- ---------------------------------------------------------------------------------------------
    Top20.ClearAllSentiment(R4_NOW)
    check(_G.MerchantMasterDB.gfSentiment == nil, "R4 10B: ClearAllSentiment leaves MerchantMasterDB.gfSentiment == nil (0 B)")
    check(#(Top20.GetSentimentPresets() or {}) == 11, "R4 10B: 11 sentiment category presets exposed")

    -- Verify 3d default TTL, TTL clamp [1..30d], lazy expiry prune, and 36/36 Herbs (incl. 8 EXTRA_HERB_IDS)
    local okHerbs = Top20.SetSentimentTag("cat", "herbs", -1, nil, "herb yield doubled", R4_NOW)
    check(okHerbs == true, "R4 10B: SetSentimentTag('cat', 'herbs', -1) succeeds")
    local stTags = Top20.GetSentimentTags(R4_NOW)
    check(stTags.count == 1 and stTags.defaultTtlDays == 3 and stTags.cats.herbs ~= nil
        and (stTags.cats.herbs.exp - R4_NOW) == 3 * 86400,
        "R4 10B: Default TTL is 3d (259200s) and stored cleanly in gfSentiment")
    local extraHerbs = { 2452, 8153, 248821, 248822, 248823, 249274, 249399, 249424, 13468 }
    for _, hid in ipairs(extraHerbs) do
        local hs, hsrc = Top20.ResolveItemSentiment(hid)
        check(hs == -1 and hsrc == "category", "R4 10B: Herbs=-1 covers herb #" .. tostring(hid))
    end
    -- Expiry prune after 3d + 10s
    local stExp = Top20.GetSentimentTags(R4_NOW + 3 * 86400 + 10)
    check(stExp.count == 0 and _G.MerchantMasterDB.gfSentiment == nil,
        "R4 10B: Expired tag auto-prunes and resets gfSentiment to nil (0 B)")

    -- 50-tag cap enforcement
    Top20.ClearAllSentiment(R4_NOW)
    for k = 1, 50 do
        local okK = Top20.SetSentimentTag("item", 296000 + k, -1, 7, "t" .. k, R4_NOW)
        check(okK == true, "R4 10B: Tag #" .. k .. "/50 accepted")
    end
    local ok51, reason51 = Top20.SetSentimentTag("item", 296099, -1, 7, "overflow", R4_NOW)
    check(ok51 == false and reason51 == "cap_reached", "R4 10B: 51st tag rejected with cap_reached")
    Top20.ClearAllSentiment(R4_NOW)

    -- 12-vector DB corruption fuzz (must never error and must prune invalid entries cleanly)
    local fuzzVectors = {
        "not_a_table",
        12345,
        { v = 999, i = "bad", c = 42 },
        { v = 1, i = { [13468] = "2:1800000000:bad_sign" } },
        { v = 1, i = { [13468] = "-1:notanumber:bad_exp" } },
        { v = 1, i = { [13468] = "-1:0:zero_exp" } },
        { v = 1, i = { [13468] = "-1:100:already_expired" } },
        { v = 1, i = { [13468] = "missing_colon" } },
        { v = 1, i = { [13468] = "" } },
        { v = 1, i = { ["badkey"] = "-1:1899999999:bad_id" } },
        { v = 1, c = { unknown_cat = "-1:1899999999:bad_cat" } },
        { v = 1, i = { [13468] = "-1:" .. tostring(R4_NOW + 86400) .. ":|cffff0000very_long_note_exceeding_32_characters_limit|r" } },
    }
    for vi = 1, #fuzzVectors do
        _G.MerchantMasterDB.gfSentiment = fuzzVectors[vi]
        H.SENT_STATE.rev = H.SENT_STATE.rev + 1
        local okFuzz, stFuzz = pcall(Top20.GetSentimentTags, R4_NOW)
        check(okFuzz == true and type(stFuzz) == "table", "R4 10B: DB fuzz vector #" .. vi .. " handled without error")
        if vi == 12 then
            local rec12 = stFuzz.items[13468]
            check(rec12 ~= nil and rec12.v == -1 and type(rec12.note) == "string" and #rec12.note <= 32
                and not rec12.note:find("|c", 1, true),
                "R4 10B: Fuzz vector #12 strips WoW color codes and caps note <= 32 chars")
        end
    end
    Top20.ClearAllSentiment(R4_NOW)

    -- 6-cycle & 2-hop Bellman-Ford convergence (HOP_DECAY={1.0, 0.85, 0.70} + CD_DAMP=0.50)
    local CYC_A, CYC_B, HOP1_ID, HOP2_ID = 297201, 297202, 297203, 297204
    local HOP0_MAT, HOP2_SIDE = 297205, 297206
    regR4(CYC_A,     "R4 Cycle A",     50, 7)
    regR4(CYC_B,     "R4 Cycle B",     50, 7)
    regR4(HOP0_MAT,  "R4 Hop0 Mat",    50, 7)
    regR4(HOP1_ID,   "R4 Hop1 Inter",  50, 7)
    regR4(HOP2_SIDE, "R4 Hop2 Side",   50, 7)
    regR4(HOP2_ID,   "R4 Hop2 Out",    50, 7)
    ns.RECIPES_BY_OUTPUT[CYC_A] = { { prof = "alchemy", name = "CycA", outputItemID = CYC_A, cd = 0, reagents = { { itemID = CYC_B, qty = 1 }, { itemID = HOP0_MAT, qty = 1 } } } }
    ns.RECIPES_BY_OUTPUT[CYC_B] = { { prof = "alchemy", name = "CycB", outputItemID = CYC_B, cd = 0, reagents = { { itemID = CYC_A, qty = 1 } } } }
    ns.RECIPES_BY_OUTPUT[HOP1_ID] = { { prof = "alchemy", name = "Hop1", outputItemID = HOP1_ID, cd = 0, reagents = { { itemID = HOP0_MAT, qty = 1 } } } }
    -- HOP2_ID: 90% cost from HOP1_ID (hop 1 -> hop 2 step2=0.85) + 10% untagged HOP2_SIDE -> wNeg = 0.90 * 0.85 = 0.765 (~0.77!)
    ns.RECIPES_BY_OUTPUT[HOP2_ID] = { { prof = "alchemy", name = "Hop2", outputItemID = HOP2_ID, cd = 0, reagents = { { itemID = HOP1_ID, qty = 9 }, { itemID = HOP2_SIDE, qty = 1 } } } }
    r4Items[#r4Items + 1] = { id = HOP0_MAT,  spot = 10000, mkt = 10000, hist = 10000, qty = 50, vel = 50, obsHours = 168 }
    r4Items[#r4Items + 1] = { id = CYC_A,     spot = 10000, mkt = 10000, hist = 10000, qty = 50, vel = 50, obsHours = 168 }
    r4Items[#r4Items + 1] = { id = CYC_B,     spot = 10000, mkt = 10000, hist = 10000, qty = 50, vel = 50, obsHours = 168 }
    r4Items[#r4Items + 1] = { id = HOP1_ID,   spot = 10000, mkt = 10000, hist = 10000, qty = 50, vel = 50, obsHours = 168 }
    r4Items[#r4Items + 1] = { id = HOP2_SIDE, spot = 10000, mkt = 10000, hist = 10000, qty = 50, vel = 50, obsHours = 168 }
    r4Items[#r4Items + 1] = { id = HOP2_ID,   spot = 100000, mkt = 100000, hist = 100000, qty = 50, vel = 50, obsHours = 168 }

    -- NewsP4 Buy test items: fast craft (ds=40) vs slow craft (ds=10) from RG_NEWS_MAT, plus direct +1 item
    local RG_NEWS_MAT = 297210
    local CFT_FAST_N  = 297211 -- ds=40 >= 20 -> blocked when RG_NEWS_MAT=-1
    local CFT_SLOW_N  = 297212 -- ds=10 < 20  -> NOT blocked by prop -1!
    local CFT_BULL_N  = 297213 -- direct +1 -> 1.25x evGph/evGpdSlot, ZERO maxQty inflation!
    local RG_BULL_MAT = 297214
    regR4(RG_NEWS_MAT, "R4 News Mat", 50, 7)
    regR4(RG_BULL_MAT, "R4 Bull Mat", 50, 7)
    regR4(CFT_FAST_N,  "R4 Fast News Craft", 50, 0)
    regR4(CFT_SLOW_N,  "R4 Slow News Craft", 50, 0)
    regR4(CFT_BULL_N,  "R4 Bull Craft",      50, 0)
    setRecR4(CFT_FAST_N, RG_NEWS_MAT, 2, 1)
    setRecR4(CFT_SLOW_N, RG_NEWS_MAT, 2, 1)
    setRecR4(CFT_BULL_N, RG_BULL_MAT, 2, 1)
    r4Items[#r4Items + 1] = { id = RG_NEWS_MAT, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
        h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) }
    r4Items[#r4Items + 1] = { id = RG_BULL_MAT, spot = 5000, mkt = 5000, hist = 5000, qty = 200, vel = 200, obsHours = 168,
        h7d = { 5000, 5000, 5000, 5000, 5000, 5000, 5000, 5000 }, h24 = mkSteadyH24(5000) }
    r4Items[#r4Items + 1] = { id = CFT_FAST_N, spot = 15500, mkt = 15500, hist = 15500, qty = 20, vel = 40, obsHours = 168,
        h7d = { 15500, 15500, 15500, 15500, 15500, 15500, 15500, 15500 }, h24 = mkSteadyH24(15500) }
    r4Items[#r4Items + 1] = { id = CFT_SLOW_N, spot = 15500, mkt = 15500, hist = 15500, qty = 10, vel = 12, obsHours = 168,
        h7d = { 15500, 15500, 15500, 15500, 15500, 15500, 15500, 15500 }, h24 = mkSteadyH24(15500) }
    r4Items[#r4Items + 1] = { id = CFT_BULL_N, spot = 15500, mkt = 15500, hist = 15500, qty = 20, vel = 40, obsHours = 168,
        h7d = { 15500, 15500, 15500, 15500, 15500, 15500, 15500, 15500 }, h24 = mkSteadyH24(15500) }

    -- Re-ingest & reset revGraph so synthetic cycle/hop/news recipes are included cleanly
    H.SENT_STATE.revGraph = nil
    ingestCustomSnapshot(r4Econ, R4_NOW, { items = r4Items })

    local snapPreSent = Top20.GetBuySnapshot(r4Econ, { provenOnly = true, includeBoE = false, now = R4_NOW, force = true })
    local rBullBase = findRowByID(snapPreSent.buyRows, CFT_BULL_N)
    local rFastBase = findRowByID(snapPreSent.buyRows, CFT_FAST_N)
    local rSlowBase = findRowByID(snapPreSent.buyRows, CFT_SLOW_N)
    check(rBullBase ~= nil and rFastBase ~= nil and rSlowBase ~= nil,
        "R4 10B: Baseline NewsP4 fixtures all qualify before sentiment tags")

    Top20.SetSentimentTag("item", HOP0_MAT, -1, 3, "hop0 shock", R4_NOW)
    Top20.SetSentimentTag("item", RG_NEWS_MAT, -1, 3, "reagent shock", R4_NOW)
    Top20.SetSentimentTag("item", CFT_BULL_N, 1, 3, "raid buff", R4_NOW)
    Top20.PrepareSentiment(R4_NOW, r4Econ, R4_NOW, true)

    local sCyc, srcCyc = Top20.ResolveItemSentiment(CYC_A)
    local sHop2, srcHop2, hopHop2, wnHop2 = Top20.ResolveItemSentiment(HOP2_ID)
    check(sCyc == -1 and srcCyc == "reagent", "R4 10B: Cycle A<->B converges cleanly in 3-pass BF without infinite loop")
    check(srcHop2 == "reagent" and hopHop2 == 2 and approxEq(wnHop2, 0.765, 0.02),
        string.format("R4 10B: 2-hop BF with HOP_DECAY={1.0,0.85,0.70} yields hop=2, wNeg~=0.765 (got hop=%s wNeg=%s)",
            tostring(hopHop2), tostring(wnHop2)))

    local snapPostSent = Top20.GetBuySnapshot(r4Econ, { provenOnly = true, includeBoE = false, now = R4_NOW, force = true })
    check(findRowByID(snapPostSent.buyRows, CFT_FAST_N) == nil,
        "R4 10B: NewsP4 propagated -1 blocks fast Craft (wNeg>=0.60, ds>=20, net<=-0.40)")
    check(findRowByID(snapPostSent.buyRows, CFT_SLOW_N) ~= nil,
        "R4 10B: NewsP4 propagated -1 keeps slow Craft (ds=12 < 20)")
    local rBullPost = findRowByID(snapPostSent.buyRows, CFT_BULL_N)
    check(rBullPost ~= nil and rBullPost.invAlpha.maxQty == rBullBase.invAlpha.maxQty
        and approxEq(rBullPost.invAlpha.evGph / rBullBase.invAlpha.evGph, 1.25, 0.03),
        string.format("R4 10B: Direct +1 boosts evGph by 1.25x with ZERO maxQty inflation (qty %s->%s, ratio=%.3f)",
            tostring(rBullBase.invAlpha.maxQty), tostring(rBullPost and rBullPost.invAlpha.maxQty),
            rBullPost and (rBullPost.invAlpha.evGph / rBullBase.invAlpha.evGph) or -1))

    -- Explicit direct item +1 override protects CFT_FAST_N against RG_NEWS_MAT=-1 (not direct guard!)
    Top20.SetSentimentTag("item", CFT_FAST_N, 1, 3, "explicit bull override", R4_NOW)
    local snapOverride = Top20.GetBuySnapshot(r4Econ, { provenOnly = true, includeBoE = false, now = R4_NOW, force = true })
    check(findRowByID(snapOverride.buyRows, CFT_FAST_N) ~= nil,
        "R4 10B: Explicit direct item +1 override short-circuits propagated reagent -1 block")
    -- Direct -1 on CFT_SLOW_N hard-blocks even slow Craft
    Top20.SetSentimentTag("item", CFT_SLOW_N, -1, 3, "direct nerf", R4_NOW)
    local snapDirectBlk = Top20.GetBuySnapshot(r4Econ, { provenOnly = true, includeBoE = false, now = R4_NOW, force = true })
    check(findRowByID(snapDirectBlk.buyRows, CFT_SLOW_N) == nil,
        "R4 10B: Direct -1 hard-blocks Craft regardless of dailySold")
    Top20.ClearAllSentiment(R4_NOW)

    -- ---------------------------------------------------------------------------------------------
    -- 10C. Actionable Sell Windows (T1..T7) & UI Pills (bear_dump / time_exit WCAG >= 3.0:1)
    -- ---------------------------------------------------------------------------------------------
    local sEcon = "Top20-R4-Sell-Test"
    resetInventoryState(sEcon)
    local SELL_NOW = 1797600000
    local S_DIRECT   = 297301 -- underwater held normally -> DUMP (-1) overrides ALL holds!
    local S_PROP_OK  = 297302 -- uncosted craft from RG_NEWS_MAT (wNeg=1.0>=0.35) -> EXIT (~-)!
    local S_CRAFT_UP = 297303 -- belowCraftPct<=-5% at effVs7d=+20% -> NOT held!
    local S_CRAFT_DN = 297304 -- belowCraftPct<=-5% at effVs7d=-10% -> HELD (<72h), lifted at >=72h!
    local S_FLAT_UNC = 297305 -- uncosted flat (vs7d=0%) -> score<=32 < 38 -> HELD (GOOD de-inflation)!
    local S_TIGHT_R  = 297306 -- hi7/lo7 = 1.05 <= 1.08, rangePct7d=100% -> NO +5 range bonus!
    local S_AGE_72   = 297307 -- uncosted flat held at 71.9h -> ageMod=10.0 lifts hold at 72.0h!
    local S_AGE_144  = 297308 -- underwater held -> forced TIME EXIT at 144.0h!
    local RG_EXP_CF  = 297309 -- expensive mat (30g) so craftCost > spot (belowCraftPct <= -5%)

    regR4(RG_EXP_CF,  "R4 Expensive Craft Mat", 50, 7)
    regR4(S_DIRECT,   "R4 Sell Direct Dump",    50, 7)
    regR4(S_PROP_OK,  "R4 Sell Prop Exit",      50, 0)
    regR4(S_CRAFT_UP, "R4 Sell CraftFloor Up",  50, 0)
    regR4(S_CRAFT_DN, "R4 Sell CraftFloor Dn",  50, 0)
    regR4(S_FLAT_UNC, "R4 Sell Flat Uncosted",  50, 7)
    regR4(S_TIGHT_R,  "R4 Sell Tight Range",    50, 7)
    regR4(S_AGE_72,   "R4 Sell Age 72h",        50, 7)
    regR4(S_AGE_144,  "R4 Sell Age 144h",       50, 7)
    setRecR4(S_PROP_OK,  RG_NEWS_MAT, 2, 1)
    setRecR4(S_CRAFT_UP, RG_EXP_CF,   1, 1) -- craft=30g vs spot=12g (-60% belowCraftPct) while vs7d=+20%!
    setRecR4(S_CRAFT_DN, RG_EXP_CF,   1, 1) -- craft=30g vs spot=9g  (-70% belowCraftPct) while vs7d=-10%!

    H.SENT_STATE.revGraph = nil
    ingestCustomSnapshot(sEcon, SELL_NOW, {
        items = {
            { id = RG_NEWS_MAT, spot = 50000,  mkt = 50000,  hist = 50000,  qty = 50, vel = 50, obsHours = 168 },
            { id = RG_EXP_CF,   spot = 300000, mkt = 300000, hist = 300000, qty = 50, vel = 50, obsHours = 168 },
            { id = S_DIRECT,    spot = 100000, mkt = 100000, hist = 100000, qty = 20, vel = 30, obsHours = 168 },
            { id = S_PROP_OK,   spot = 100000, mkt = 100000, hist = 100000, qty = 20, vel = 30, obsHours = 168 },
            { id = S_CRAFT_UP,  spot = 120000, mkt = 100000, hist = 100000, qty = 20, vel = 30, obsHours = 168,
              h7d = { 100000, 100000, 100000, 100000, 100000, 100000, 100000, 100000 } },
            { id = S_CRAFT_DN,  spot = 90000,  mkt = 100000, hist = 100000, qty = 20, vel = 30, obsHours = 168,
              h7d = { 100000, 100000, 100000, 100000, 100000, 100000, 100000, 100000 } },
            { id = S_FLAT_UNC,  spot = 100000, mkt = 100000, hist = 100000, qty = 10, vel = 50, obsHours = 168,
              h7d = { 100000, 100000, 100000, 100000, 100000, 100000, 100000, 100000 } },
            { id = S_TIGHT_R,   spot = 105000, mkt = 102000, hist = 102000, qty = 10, vel = 50, obsHours = 168,
              h7d = { 100000, 101000, 102000, 102000, 102000, 103000, 104000, 105000 } }, -- hi7=105k <= 1.08*100k
            { id = S_AGE_72,    spot = 100000, mkt = 100000, hist = 100000, qty = 10, vel = 50, obsHours = 168,
              h7d = { 100000, 100000, 100000, 100000, 100000, 100000, 100000, 100000 } },
            { id = S_AGE_144,   spot = 100000, mkt = 100000, hist = 100000, qty = 10, vel = 50, obsHours = 168,
              h7d = { 100000, 100000, 100000, 100000, 100000, 100000, 100000, 100000 } },
        },
    })
    _G.MerchantMasterLedgerDB.inventory["R4Sell-Tester"] = {
        econ = sEcon, updatedAt = SELL_NOW,
        bags = {
            [S_DIRECT] = 5, [S_PROP_OK] = 5, [S_CRAFT_UP] = 5, [S_CRAFT_DN] = 5,
            [S_FLAT_UNC] = 20, [S_TIGHT_R] = 10, [S_AGE_72] = 20, [S_AGE_144] = 5,
        },
    }
    StockModel.SetManualGAK(S_DIRECT, 200000, sEcon)  -- deeply underwater (cost 20g vs spot 10g)
    StockModel.SetManualGAK(S_AGE_144, 200000, sEcon) -- deeply underwater (cost 20g vs spot 10g)
    if Inv then Inv.version = (Inv.version or 0) + 1 end

    -- Mock O(1) Analytics.Store.GetLastBuyTs for hold-age tests
    local origGetLastBuy = Store and Store.GetLastBuyTs
    local buyAgeTs = {
        [S_AGE_72]  = SELL_NOW - 71.9 * 3600,
        [S_AGE_144] = SELL_NOW - 144.0 * 3600,
    }
    if Store then
        Store.GetLastBuyTs = function(ek, id)
            if ek == sEcon then return buyAgeTs[id] end
            return origGetLastBuy and origGetLastBuy(ek, id) or nil
        end
    end

    -- T3/T4/T5/T6 baseline (before sentiment tags)
    Top20.Invalidate()
    local sellBase = Top20.BuildTop20Snapshot({ econKey = sEcon, now = SELL_NOW, force = true })
    check(findRowByID(sellBase.sellRows, S_DIRECT) == nil, "R4 Sell T1 pre: underwater S_DIRECT is held before -1 tag")
    check(findRowByID(sellBase.sellRows, S_CRAFT_UP) ~= nil, "R4 Sell T3: HELD_CRAFT_FLOOR does NOT hold +20% above-7D item")
    check(findRowByID(sellBase.sellRows, S_CRAFT_DN) == nil, "R4 Sell T3: HELD_CRAFT_FLOOR holds -10% dipped item (<72h)")
    check(findRowByID(sellBase.sellRows, S_FLAT_UNC) == nil, "R4 Sell T4: GOOD de-inflation holds uncosted flat liquid item (score<=32<38)")
    check(findRowByID(sellBase.sellRows, S_TIGHT_R) == nil, "R4 Sell T5: 1.08x tight-range guard suppresses spurious +5 range bonus")
    check(findRowByID(sellBase.sellRows, S_AGE_72) == nil, "R4 Sell T6: 71.9h flat uncosted item remains held")
    local rT144 = findRowByID(sellBase.sellRows, S_AGE_144)
    check(rT144 ~= nil and rT144.winText == "TIME EXIT" and rT144.winTone == "time_exit" and rT144.winRank == 4
        and rT144.score >= 90.0 and approxEq(rT144.dumpPriceG, 9.80, 0.01) and rT144.isTimeExit144 == true,
        string.format("R4 Sell T6: >=144h forces TIME EXIT overriding underwater hold (txt=%s tone=%s score=%s dp=%s)",
            tostring(rT144 and rT144.winText), tostring(rT144 and rT144.winTone), tostring(rT144 and rT144.score), tostring(rT144 and rT144.dumpPriceG)))

    -- Lift S_AGE_72 & S_CRAFT_DN to 72.0h -> holds lift and ageMod=10.0 promotes flat liquid stock!
    buyAgeTs[S_AGE_72] = SELL_NOW - 72.0 * 3600
    buyAgeTs[S_CRAFT_DN] = SELL_NOW - 72.0 * 3600
    Top20.Invalidate()
    local sell72 = Top20.BuildTop20Snapshot({ econKey = sEcon, now = SELL_NOW, force = true })
    local rA72 = findRowByID(sell72.sellRows, S_AGE_72)
    check(rA72 ~= nil and rA72.isAgeWarn72 == true and rA72.scoreBreakdown and approxEq(rA72.scoreBreakdown.ageMod, 10.0, 0.01),
        "R4 Sell T6: >=72h applies ageMod=10.0 and promotes flat liquid stock out of hold")
    -- Nil/future/0 safety on H.resolveSellHoldAgeH
    buyAgeTs[S_FLAT_UNC] = SELL_NOW + 600
    check(H.resolveSellHoldAgeH(S_FLAT_UNC, sEcon, SELL_NOW) == nil and H.resolveSellHoldAgeH(999999, sEcon, SELL_NOW) == nil,
        "R4 Sell T6: resolveSellHoldAgeH returns nil safely for future or missing timestamps")

    -- T1 & T2: Direct -1 -> DUMP (-1) + sentRev cache bust; Propagated D1 -> EXIT (~-) on uncosted farmed stock
    local sellWarm = Top20.BuildTop20Snapshot({ econKey = sEcon, now = SELL_NOW })
    check(sellWarm == sell72, "R4 Sell T1: Sell snapshot cached before sentiment change")
    Top20.SetSentimentTag("item", S_DIRECT, -1, 3, "patch dump", SELL_NOW)
    Top20.SetSentimentTag("item", RG_NEWS_MAT, -1, 3, "mat oversupply", SELL_NOW)
    local sellDump = Top20.BuildTop20Snapshot({ econKey = sEcon, now = SELL_NOW })
    check(sellDump ~= sell72, "R4 Sell T1: SetSentimentTag bumps sentRev and busts Top20 cache automatically")
    local rDump = findRowByID(sellDump.sellRows, S_DIRECT)
    check(rDump ~= nil and rDump.winText == "DUMP (-1)" and rDump.winTone == "bear_dump" and rDump.winRank == 5
        and rDump.score >= 98.0 and approxEq(rDump.dumpPriceG, 9.80, 0.01) and rDump.isBearDump == true and rDump.dumpKind == "direct",
        string.format("R4 Sell T1: Direct -1 overrides underwater hold -> DUMP (-1) rank=5 score>=98 (got %s/%s/%s)",
            tostring(rDump and rDump.winText), tostring(rDump and rDump.winRank), tostring(rDump and rDump.score)))
    local rExit = findRowByID(sellDump.sellRows, S_PROP_OK)
    check(rExit ~= nil and rExit.winText == "EXIT (~-)" and rExit.winTone == "bear_dump" and rExit.winRank == 5
        and rExit.score >= 94.0 and approxEq(rExit.dumpPriceG, 9.80, 0.01) and rExit.dumpKind == "recipe",
        string.format("R4 Sell T2: Unified D1 propagated -1 exits uncosted farmed stock -> EXIT (~-) rank=5 score>=94 (got %s/%s/%s)",
            tostring(rExit and rExit.winText), tostring(rExit and rExit.winRank), tostring(rExit and rExit.score)))

    -- T2b: H.resolveSellSentiment explicit direct=true exemption/override & below-threshold/mixed-bullish guards
    local origGetEffSell = Top20.GetEffectiveSentiment
    local mockSRec = nil
    Top20.GetEffectiveSentiment = function() return mockSRec end
    mockSRec = { sign = 0, source = "item", direct = true, wNeg = 0.99, netScore = -0.99 }
    local _, _, bdEx0 = H.resolveSellSentiment(S_PROP_OK, sEcon, SELL_NOW)
    check(bdEx0 == false, "R4 Sell T2: Explicit direct=true sign=0 exemption short-circuits propagated wNeg dump")
    mockSRec = { sign = 1, source = "item", direct = true, wNeg = 0.99, netScore = -0.99 }
    local _, _, bdEx1 = H.resolveSellSentiment(S_PROP_OK, sEcon, SELL_NOW)
    check(bdEx1 == false, "R4 Sell T2: Explicit direct=true sign=+1 override short-circuits propagated wNeg dump")
    mockSRec = { sign = 0, source = "reagent", direct = false, wNeg = 0.30, netScore = -0.30 }
    local _, _, bdLow = H.resolveSellSentiment(S_PROP_OK, sEcon, SELL_NOW)
    check(bdLow == false, "R4 Sell T2: Propagated wNeg=0.30 < 0.35 does NOT trigger EXIT (~-)")
    mockSRec = { sign = 0, source = "reagent", direct = false, wNeg = 0.45, netScore = 0.20 }
    local _, _, bdMix = H.resolveSellSentiment(S_PROP_OK, sEcon, SELL_NOW)
    check(bdMix == false, "R4 Sell T2: Net-bullish mixed sentiment (netScore=+0.20) does NOT trigger EXIT (~-)")
    Top20.GetEffectiveSentiment = origGetEffSell

    -- T7: LIVE UI_GoblinFinanceTop20 render of DUMP (-1), EXIT (~-), TIME EXIT, dump alias,
    --     WINDOW rank sort (bear_dump=5 > time_exit=4 > good=1), WCAG >= 3.0:1 borders & 0 leaks
    local uiT7Host = CreateFrame("Frame", nil, _G.UIParent)
    uiT7Host:SetSize(1320, 740)
    local uiT7View = Top20UI.Create(uiT7Host, {})
    uiT7View:SetData(sellDump)
    uiT7View:Show()
    local t7FramesBefore = #createdFrames
    local t7RegionsBefore = countAllRegions()
    -- Click Sell WINDOW column header (col 6) to sort by sellWinRank descending
    uiT7View._sellCard._colBtns[6]:GetScript("OnClick")(uiT7View._sellCard._colBtns[6])
    local function toLin(c) return (c <= 0.03928) and (c / 12.92) or (((c + 0.055) / 1.055) ^ 2.4) end
    local function lum(r, g, b) return 0.2126 * toLin(r) + 0.7152 * toLin(g) + 0.0722 * toLin(b) end
    local function minBorderCR(fg)
        local m = 99
        for _, bg in ipairs({ { 0.055, 0.075, 0.110 }, { 0.071, 0.094, 0.137 }, { 0.098, 0.125, 0.180 } }) do
            local a = fg[4] or 1.0
            local l1 = lum(fg[1]*a + bg[1]*(1-a), fg[2]*a + bg[2]*(1-a), fg[3]*a + bg[3]*(1-a))
            local l2 = lum(bg[1], bg[2], bg[3])
            if l1 < l2 then l1, l2 = l2, l1 end
            local ratio = (l1 + 0.05) / (l2 + 0.05)
            if ratio < m then m = ratio end
        end
        return m
    end
    local function getSurfRGBA(tex, depth)
        if type(tex) ~= "table" or (depth or 0) > 2 then return nil end
        if type(tex._colorTexture) == "table" then return tex._colorTexture end
        if type(tex._vertexColor) == "table" then return tex._vertexColor end
        if type(tex._color) == "table" then return tex._color end
        for _, v in pairs(tex) do
            if type(v) == "table" then
                local got = getSurfRGBA(v, (depth or 0) + 1)
                if got then return got end
            end
        end
        return nil
    end
    local sawDumpPill, sawExitPill, sawTimePill = false, false, false
    local dumpIdx, timeIdx, goodIdx = nil, nil, nil
    local bdMinCR, teMinCR = 0, 0
    for ri = 1, #(uiT7View._sellCard._rows or {}) do
        local rw = uiT7View._sellCard._rows[ri]
        if rw and rw:IsShown() and rw._rowData then
            local pt = tostring(rw._pill and rw._pill._txt and rw._pill._txt:GetText() or "")
            local brdRGBA = getSurfRGBA(rw._pill and rw._pill._brd)
            if pt == "DUMP (-1)" then
                sawDumpPill = true
                if not dumpIdx then dumpIdx = ri end
                if brdRGBA then bdMinCR = minBorderCR(brdRGBA) end
            elseif pt == "EXIT (~-)" then
                sawExitPill = true
                if not dumpIdx then dumpIdx = ri end
            elseif pt == "TIME EXIT" then
                sawTimePill = true
                if not timeIdx then timeIdx = ri end
                if brdRGBA then teMinCR = minBorderCR(brdRGBA) end
            elseif pt == "GOOD" or pt == "SELL NOW" or pt == "PRIME SELL" then
                if not goodIdx then goodIdx = ri end
            end
        end
    end
    check(sawDumpPill and sawExitPill and sawTimePill,
        string.format("R4 Sell T7: UI renders DUMP (-1), EXIT (~-), and TIME EXIT pills (dump=%s exit=%s time=%s)",
            tostring(sawDumpPill), tostring(sawExitPill), tostring(sawTimePill)))
    check(dumpIdx ~= nil and timeIdx ~= nil and dumpIdx < timeIdx and (goodIdx == nil or timeIdx < goodIdx),
        string.format("R4 Sell T7: UI WINDOW rank sort places bear_dump (%s) < time_exit (%s) < regular (%s)",
            tostring(dumpIdx), tostring(timeIdx), tostring(goodIdx)))
    check(bdMinCR >= 3.0 and teMinCR >= 3.0,
        string.format("R4 Sell T7: Rendered bearDumpBrd (minCR=%.2f) & timeExitBrd (minCR=%.2f) pass WCAG >= 3.0:1",
            bdMinCR, teMinCR))
    -- Verify "dump" tone alias renders identical bearDumpBrd RGBA without leaks
    local aliasSnap = {
        econKey = sEcon, now = SELL_NOW, dataMode = "snapshot", buyRows = {}, meta = { ahCutPct = 5 },
        sellRows = {
            { itemID = 297399, name = "Dump Alias Row", qty = 2, spotG = 10, netStackG = 19,
              winText = "DUMP (-1)", winTone = "dump", winRank = 5, score = 98.0 },
        },
    }
    uiT7View:SetData(aliasSnap)
    local aliasRow = uiT7View._sellCard._rows[1]
    local aliasBrd = getSurfRGBA(aliasRow and aliasRow._pill and aliasRow._pill._brd)
    check(aliasRow and aliasRow:IsShown() and aliasRow._pill._txt:GetText() == "DUMP (-1)"
        and aliasBrd ~= nil and minBorderCR(aliasBrd) >= 3.0,
        "R4 Sell T7: UI winTone='dump' alias resolves to lifted bearDumpBrd WCAG >= 3.0:1")
    uiT7View:Hide()
    check(#createdFrames == t7FramesBefore and countAllRegions() == t7RegionsBefore,
        string.format("R4 Sell T7: UI Sell pill sort/render has zero frame/region leaks (%d->%d, %d->%d)",
            t7FramesBefore, #createdFrames, t7RegionsBefore, countAllRegions()))

    -- Cleanup Section 10
    if Store then Store.GetLastBuyTs = origGetLastBuy end
    Top20.ClearAllSentiment(SELL_NOW)
    StockModel.SetManualGAK(S_DIRECT, nil, sEcon)
    StockModel.SetManualGAK(S_AGE_144, nil, sEcon)
    H.SENT_STATE.revGraph = nil
    for id, v in pairs(savedItems) do ns.ITEMS[id] = v end
    for id, v in pairs(savedCls) do ns.ITEM_CLASS[id] = v end
    for id, v in pairs(savedSell) do ns.ITEM_VENDOR_SELL[id] = v end
    for id, v in pairs(savedRec) do ns.RECIPES_BY_OUTPUT[id] = v end
end

---------------------------------------------------------------------------------------------------
-- 11. Track B Market Defense & Competition Calibration (B1..B6, Conflicts M1..M4, +0.00 KB/render)
---------------------------------------------------------------------------------------------------
do
    local H = Top20._helpers
    local bEcon = "Top20-TrackB-Defense-Test"
    resetInventoryState(bEcon)
    local B_NOW = 1797724967
    local savedItems, savedCls, savedSell, savedRec = {}, {}, {}, {}
    local savedVend = {}
    ns.VENDOR_REAGENTS = ns.VENDOR_REAGENTS or {}
    local function regB(id, name, sell, cls, vendBuy)
        savedItems[id] = ns.ITEMS[id]
        savedCls[id] = ns.ITEM_CLASS[id]
        savedSell[id] = ns.ITEM_VENDOR_SELL[id]
        savedRec[id] = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[id]
        savedVend[id] = ns.VENDOR_REAGENTS[id]
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls or 7 }
        ns.ITEM_CLASS[id] = cls or 7
        ns.ITEM_VENDOR_SELL[id] = sell
        if vendBuy ~= nil then ns.VENDOR_REAGENTS[id] = vendBuy end
    end
    local function setRecB(outId, rgList, meta)
        local r = {
            prof = (meta and meta.prof) or "alchemy",
            name = (meta and meta.name) or ("TrackB Recipe " .. outId),
            outputItemID = outId,
            cd = 0,
            numMade = (meta and meta.numMade) or 1,
            acqType = meta and meta.acqType or nil,
            rep = meta and meta.rep or nil,
            reagents = rgList,
        }
        ns.RECIPES_BY_OUTPUT[outId] = { r }
        return r
    end
    local function flatB(n, p)
        local t = {}
        for i = 1, n do t[i] = p end
        return t
    end

    -- B1 Fixtures
    local RG_BAIT2     = 296001 -- 2u @ 4g bait + 500u @ 10g real
    local OUT_BAIT2    = 296002 -- output 9g (real ROI -14.5% -> MUST REJECT)
    local RG_DOS1      = 296003 -- 1u @ 2g bait + 500u @ 5g real (Dec 19 Rugged Leather scenario)
    local OUT_DOS1     = 296004 -- output 10g (real ROI +78% -> MUST PASS with rgWickShielded=true)
    local RG_BULK10    = 296005 -- 10u @ 2g real bulk dump + 500u @ 5g (NOT skipped!)
    local OUT_BULK10   = 296006
    local RG_NODEP     = 296007 -- NO DEPTH, 1u @ 4g bait vs mkt 10g, output 9g -> MUST REJECT
    local OUT_NODEP    = 296008
    local RG_VEND      = 296009 -- NPC vendor backstop (1g vendor, 1u @ 0.20g AH bait)
    local OUT_VEND     = 296010
    local RG_MIX_DEP   = 296011 -- Mixed recipe: has depth @ 5000c
    local RG_MIX_NO    = 296012 -- Mixed recipe: NO depth, spQ=20 @ 5000c
    local OUT_MIX      = 296013
    local RG_SEQ_CAP   = 296014 -- Shared reagent: 12u total -> 50%=6u qualifying (need 2u/craft = 3 crafts total)
    local OUT_SEQ_1    = 296015
    local OUT_SEQ_2    = 296016

    -- B2 Fixtures (M1 + M3)
    local RG_B2        = 296020 -- 5g reagent
    local OUT_SPIKE30  = 296021 -- 4d thin shelf spike 28g vs hist30d=10g (craft 10.10g -> capped to 1.30x*10g -> sellAt=12.35g)
    local RG_INFLAT    = 296022 -- 20g reagent (reagent-backed inflation rally -> NOT capped!)
    local OUT_BACKED   = 296023 -- output 28g vs hist30d=10g, craft=20.2g (28 <= 1.85*20.2 -> NOT capped!)
    local OUT_M3_LOWMV = 296024 -- stale low marketValue=8g, clean hist30d=28g, spot=28g -> M3 NEVER caps on marketValue!
    local OUT_WILD_KIT = 296025 -- M1: Wild Leather Armor Kit (s7=-0.40, +45% margin, 0.8d supply -> PASS Craft B!)
    local OUT_FIREPOW  = 296026 -- M1: Elixir of Greater Firepower (s7=-0.52, thin 14% margin & 3.0d supply -> FAIL!)
    local OUT_IQR_HIGH = 296027 -- M1: iqrCv=0.72 > 0.65 -> FAIL even with high margin!

    -- B3 Fixtures (Sell Windows)
    local S_BAIT_DUMP  = 296030 -- 1u @ 3g bait + 12u @ 29.80g + 25u @ 30g (-1 DUMP -> safeSpot=29.80, dump=29.20, peg=29.50, stop=28.31)
    local S_BAIT_PRIME = 296031 -- 1u @ 25g bait + 20u @ 36g, GAK 28g -> rescued into PRIME SELL (not held!)
    local S_BAIT_VLOSS = 296032 -- vendorSell=0.50g, 1u @ 0.40g bait + 20u @ 20g -> rescued from vendorLossCount!

    -- B4 Fixtures (Wash-Cancel)
    local OUT_WASH     = 296035 -- vel=10, vel24=50 (5x surge) + falling slope72h -> velAcc=0.75, washSuspect=true

    -- B5 Fixtures (Competition + Smart 8h/24h + Ownership Scope)
    local RG_COMP      = 296040
    local OUT_LOWCOMP  = 296041 -- numA=2, 0.5d supply, low dep8 -> 24h, high odds, high evGpdSlot
    local OUT_MIDCOMP  = 296042 -- numA=45, 2.8d supply, 5 tight rungs -> 8h, WAR/CRWD, lower odds & evGpdSlot
    local OUT_GLUT     = 296043 -- stockDays=4.0d > 3.5d -> REJECTED!
    local RG_SCOPE     = 296047 -- separate reagent for scope tests (avoids 4-slot FamCap collision w/ RG_COMP)
    local OUT_SC_KNOWN = 296044 -- alchemy, known=true
    local OUT_SC_PROF  = 296045 -- alchemy, known=false (My Profs includes, Known excludes; UNOWNED chip)
    local OUT_SC_REP   = 296046 -- leatherworking, known=false, rep=7, acqType="rep" (REP LOCK chip)

    regB(RG_BAIT2,    "B1 Bait2 Mat",       50, 7)
    regB(OUT_BAIT2,   "B1 Fake A+ Craft",   50, 0)
    regB(RG_DOS1,     "B1 Rugged Leather",  50, 7)
    regB(OUT_DOS1,    "B1 Rugged Craft",    50, 0)
    regB(RG_BULK10,   "B1 Bulk Dump Mat",   50, 7)
    regB(OUT_BULK10,  "B1 Bulk Craft",      50, 0)
    regB(RG_NODEP,    "B1 NoDepth Mat",     50, 7)
    regB(OUT_NODEP,   "B1 NoDepth Craft",   50, 0)
    regB(RG_VEND,     "B1 Vendor Backstop", 25, 7, 10000) -- 1.00g NPC vendor buy!
    regB(OUT_VEND,    "B1 Vendor Craft",    50, 0)
    regB(RG_MIX_DEP,  "B1 Mix Depth Mat",   50, 7)
    regB(RG_MIX_NO,   "B1 Mix NoDep Mat",   50, 7)
    regB(OUT_MIX,     "B1 Mixed Craft",     50, 0)
    regB(RG_SEQ_CAP,  "B1 Shared Mat",      50, 7)
    regB(OUT_SEQ_1,   "B1 Shared Craft #1", 50, 0)
    regB(OUT_SEQ_2,   "B1 Shared Craft #2", 50, 0)

    regB(RG_B2,        "B2 Base Mat",                  50, 7)
    regB(OUT_SPIKE30,  "B2 Unbacked 30d Spike",        50, 0)
    regB(RG_INFLAT,    "B2 Inflated Mat",              50, 7)
    regB(OUT_BACKED,   "B2 Reagent-Backed Rally",      50, 0)
    regB(OUT_M3_LOWMV, "B2 M3 Stale Low MV Craft",     50, 0)
    regB(OUT_WILD_KIT, "Wild Leather Armor Kit (M1)",  50, 0)
    regB(OUT_FIREPOW,  "Elixir of Greater Firepower",  50, 0)
    regB(OUT_IQR_HIGH, "B2 High IQR Craft",            50, 0)

    regB(S_BAIT_DUMP,  "B3 Sell Bait Dump",  50,   7)
    regB(S_BAIT_PRIME, "B3 Sell Bait Prime", 50,   7)
    regB(S_BAIT_VLOSS, "B3 Sell Bait VLoss", 5000, 7) -- 50s vendor sell!

    regB(OUT_WASH,     "B4 Wash Cancel Craft", 50, 0)

    regB(RG_COMP,      "B5 Comp Mat",         50, 7)
    regB(RG_SCOPE,     "B5 Scope Mat",        50, 7)
    regB(OUT_LOWCOMP,  "B5 Low Comp Craft",   50, 0)
    regB(OUT_MIDCOMP,  "B5 High Comp Craft",  50, 0)
    regB(OUT_GLUT,     "B5 Glut 4d Craft",    50, 0)
    regB(OUT_SC_KNOWN, "B5 Known Alch Craft", 50, 0)
    regB(OUT_SC_PROF,  "B5 Unowned Alch",     50, 0)
    regB(OUT_SC_REP,   "B5 Rep Lock LW",      50, 0)

    setRecB(OUT_BAIT2,    { { itemID = RG_BAIT2,   qty = 1 } })
    setRecB(OUT_DOS1,     { { itemID = RG_DOS1,    qty = 1 } })
    setRecB(OUT_BULK10,   { { itemID = RG_BULK10,  qty = 1 } })
    setRecB(OUT_NODEP,    { { itemID = RG_NODEP,   qty = 1 } })
    setRecB(OUT_VEND,     { { itemID = RG_VEND,    qty = 1 } })
    setRecB(OUT_MIX,      { { itemID = RG_MIX_DEP, qty = 1 }, { itemID = RG_MIX_NO, qty = 1 } })
    setRecB(OUT_SEQ_1,    { { itemID = RG_SEQ_CAP, qty = 2 } })
    setRecB(OUT_SEQ_2,    { { itemID = RG_SEQ_CAP, qty = 2 } })
    setRecB(OUT_SPIKE30,  { { itemID = RG_B2,      qty = 2 } }) -- 10g raw -> 10.10g depth
    setRecB(OUT_BACKED,   { { itemID = RG_INFLAT,  qty = 1 } }) -- 20g raw -> 20.20g depth
    setRecB(OUT_M3_LOWMV, { { itemID = RG_INFLAT,  qty = 1 } }) -- 20g raw -> 20.20g depth
    setRecB(OUT_WILD_KIT, { { itemID = RG_B2,      qty = 1 } }) -- 5g raw -> 5.05g depth, sell 8.0g (+45% margin!)
    setRecB(OUT_FIREPOW,  { { itemID = RG_B2,      qty = 1 } }) -- 5g raw -> 5.05g depth, sell 6.5g (~14% margin!)
    setRecB(OUT_IQR_HIGH, { { itemID = RG_B2,      qty = 1 } })
    setRecB(OUT_WASH,     { { itemID = RG_B2,      qty = 1 } })
    setRecB(OUT_LOWCOMP,  { { itemID = RG_COMP,    qty = 1 } })
    setRecB(OUT_MIDCOMP,  { { itemID = RG_COMP,    qty = 1 } })
    setRecB(OUT_GLUT,     { { itemID = RG_COMP,    qty = 1 } })
    local recKnown = setRecB(OUT_SC_KNOWN, { { itemID = RG_SCOPE, qty = 1 } }, { prof = "alchemy", name = "Known Alch Recipe" })
    local recProf  = setRecB(OUT_SC_PROF,  { { itemID = RG_SCOPE, qty = 1 } }, { prof = "alchemy", name = "Unowned Alch Recipe" })
    local recRep   = setRecB(OUT_SC_REP,   { { itemID = RG_SCOPE, qty = 1 } }, { prof = "leatherworking", name = "Timbermaw Rep Recipe", acqType = "rep", rep = 7 })

    local bItems = {
        -- B1 reagents & crafts
        { id = RG_BAIT2, spot = 40000, mkt = 100000, hist = 100000, qty = 502, numA = 20, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 100000), h7d = flatB(8, 100000), depth = { { 40000, 2 }, { 100000, 500 } } },
        { id = OUT_BAIT2, spot = 90000, mkt = 90000, hist = 90000, qty = 20, numA = 5, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 90000), h7d = flatB(8, 90000), q7d = flatB(8, 20), depth = { { 90000, 20 } } },
        { id = RG_DOS1, spot = 20000, mkt = 50000, hist = 50000, qty = 501, numA = 20, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 50000), h7d = flatB(8, 50000), depth = { { 20000, 1 }, { 50000, 500 } } },
        { id = OUT_DOS1, spot = 100000, mkt = 100000, hist = 100000, qty = 20, numA = 5, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 100000), h7d = flatB(8, 100000), q7d = flatB(8, 20), depth = { { 100000, 20 } } },
        { id = RG_BULK10, spot = 20000, mkt = 50000, hist = 50000, qty = 510, numA = 20, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 50000), h7d = flatB(8, 50000), depth = { { 20000, 10 }, { 50000, 500 } } },
        { id = OUT_BULK10, spot = 50000, mkt = 50000, hist = 50000, qty = 20, numA = 5, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 50000), h7d = flatB(8, 50000), q7d = flatB(8, 20), depth = { { 50000, 20 } } },
        { id = RG_NODEP, spot = 40000, mkt = 100000, hist = 100000, qty = 2, numA = 2, vel = 30, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 100000), h7d = flatB(8, 100000) },
        { id = OUT_NODEP, spot = 90000, mkt = 90000, hist = 90000, qty = 20, numA = 5, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 90000), h7d = flatB(8, 90000), q7d = flatB(8, 20), depth = { { 90000, 20 } } },
        { id = RG_VEND, spot = 2000, mkt = 10000, hist = 10000, qty = 1, numA = 1, vel = 50, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 10000), h7d = flatB(8, 10000), depth = { { 2000, 1 } } },
        { id = OUT_VEND, spot = 20000, mkt = 20000, hist = 20000, qty = 10, numA = 3, vel = 50, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 20000), h7d = flatB(8, 20000), q7d = flatB(8, 10), depth = { { 20000, 10 } } },
        { id = RG_MIX_DEP, spot = 5000, mkt = 5000, hist = 5000, qty = 200, numA = 10, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 5000), h7d = flatB(8, 5000), depth = { { 5000, 200 } } },
        { id = RG_MIX_NO, spot = 5000, mkt = 5000, hist = 5000, qty = 20, numA = 5, vel = 50, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 5000), h7d = flatB(8, 5000) }, -- NO depth! 0.5*20 = 10u clamp!
        { id = OUT_MIX, spot = 20000, mkt = 20000, hist = 20000, qty = 20, numA = 4, vel = 200, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 20000), h7d = flatB(8, 20000), q7d = flatB(8, 20), depth = { { 20000, 20 } } },
        { id = RG_SEQ_CAP, spot = 5000, mkt = 5000, hist = 5000, qty = 12, numA = 4, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 5000), h7d = flatB(8, 5000), depth = { { 5000, 12 } } }, -- 50% = 6u -> max 3 crafts across BOTH!
        { id = OUT_SEQ_1, spot = 30000, mkt = 30000, hist = 30000, qty = 10, numA = 2, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 30000), h7d = flatB(8, 30000), q7d = flatB(8, 10), depth = { { 30000, 10 } } }, -- 0.10*20 = 2 crafts (consumes 4u)
        { id = OUT_SEQ_2, spot = 26000, mkt = 26000, hist = 26000, qty = 10, numA = 2, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 26000), h7d = flatB(8, 26000), q7d = flatB(8, 10), depth = { { 26000, 10 } } }, -- wants 2 crafts, clamped to 1 (2u left)!

        -- B2 reagents & crafts
        { id = RG_B2, spot = 50000, mkt = 50000, hist = 50000, qty = 500, numA = 10, vel = 200, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 50000), h7d = flatB(8, 50000), depth = { { 50000, 500 } } },
        { id = RG_INFLAT, spot = 200000, mkt = 200000, hist = 100000, qty = 500, numA = 10, vel = 200, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 200000), h7d = flatB(8, 200000), depth = { { 200000, 500 } } },
        { id = OUT_SPIKE30, spot = 280000, mkt = 280000, hist = 100000, qty = 10, numA = 3, vel = 12, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 280000), h7d = { 100000, 100000, 100000, 280000, 280000, 280000, 280000, 280000 }, q7d = flatB(8, 10),
          depth = { { 280000, 10 } } },
        { id = OUT_BACKED, spot = 280000, mkt = 280000, hist = 100000, qty = 10, numA = 3, vel = 12, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 280000), h7d = flatB(8, 280000), q7d = flatB(8, 10), depth = { { 280000, 10 } } },
        { id = OUT_M3_LOWMV, spot = 280000, mkt = 80000, hist = 280000, qty = 10, numA = 3, vel = 12, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 280000), h7d = flatB(8, 280000), q7d = flatB(8, 10), depth = { { 280000, 10 } } },
        -- Wild Leather Armor Kit (M1): smooth s7=-40% (early 135k -> late 81k), iqrCv=0.49<=0.65, spot=81k, cost=50.5k -> cm~+45% >= 22%, stockDays=0.8 <= 2.5
        { id = OUT_WILD_KIT, spot = 81000, mkt = 81000, hist = 90000, qty = 16, numA = 4, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 81000), h7d = { 140000, 140000, 135000, 130000, 110000, 85000, 81000, 81000 }, q7d = flatB(8, 16),
          depth = { { 81000, 16 } } },
        -- Elixir of Greater Firepower (M1): smooth s7=-52% (early 135k -> late 65k), spot=65k -> cm~15% < 22%, stockDays=3.0 > 2.5 -> MUST FAIL!
        { id = OUT_FIREPOW, spot = 65000, mkt = 65000, hist = 90000, qty = 60, numA = 12, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 65000), h7d = { 140000, 140000, 135000, 130000, 100000, 70000, 65000, 65000 }, q7d = flatB(8, 40),
          depth = { { 65000, 60 } } },
        -- High IQR (M1): iqrCv = (172000-100000)/100000 = 0.72 > 0.65 -> MUST FAIL!
        { id = OUT_IQR_HIGH, spot = 100000, mkt = 100000, hist = 100000, qty = 10, numA = 4, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 100000), h7d = { 172000, 172000, 172000, 172000, 100000, 100000, 100000, 100000 }, q7d = flatB(8, 10),
          depth = { { 100000, 10 } } },

        -- B3 Sell Window bait fixtures
        { id = S_BAIT_DUMP, spot = 30000, mkt = 300000, hist = 300000, qty = 38, numA = 10, vel = 25, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 300000), h7d = flatB(8, 300000), q7d = flatB(8, 38),
          depth = { { 30000, 1 }, { 298000, 12 }, { 300000, 25 } } },
        { id = S_BAIT_PRIME, spot = 250000, mkt = 300000, hist = 300000, qty = 21, numA = 8, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 360000), h7d = flatB(8, 300000), q7d = flatB(8, 20),
          depth = { { 250000, 1 }, { 360000, 20 } } },
        { id = S_BAIT_VLOSS, spot = 4000, mkt = 200000, hist = 200000, qty = 21, numA = 8, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 200000), h7d = flatB(8, 200000), q7d = flatB(8, 20),
          depth = { { 4000, 1 }, { 200000, 20 } } },

        -- B4 Wash-cancel fixture
        { id = OUT_WASH, spot = 100000, mkt = 100000, hist = 100000, qty = 15, numA = 5, vel = 10, est24hSold = 50, isCommodity = true, obsHours = 168,
          h24 = { 105000,105000,105000,105000,105000,105000,105000,105000,105000,105000,105000,105000,
                  100000,100000,100000,100000,100000,100000,100000,100000,100000,100000,100000,100000 },
          h7d = flatB(8, 100000), q7d = flatB(8, 15), depth = { { 100000, 15 } } },

        -- B5 Competition & Scope fixtures
        { id = RG_COMP, spot = 50000, mkt = 50000, hist = 50000, qty = 500, numA = 10, vel = 200, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 50000), h7d = flatB(8, 50000), depth = { { 50000, 500 } } },
        { id = RG_SCOPE, spot = 50000, mkt = 50000, hist = 50000, qty = 500, numA = 10, vel = 200, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 50000), h7d = flatB(8, 50000), depth = { { 50000, 500 } } },
        { id = OUT_LOWCOMP, spot = 100000, mkt = 100000, hist = 100000, qty = 10, numA = 2, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 100000), h7d = flatB(8, 100000), q7d = flatB(8, 10),
          depth = { { 100000, 4 }, { 112000, 6 } } },
        { id = OUT_MIDCOMP, spot = 100000, mkt = 100000, hist = 100000, qty = 56, numA = 45, vel = 20, isCommodity = true, obsHours = 168,
          h24 = { 101000,100000,101000,100000,101000,100000,101000,100000,101000,100000,101000,100000,
                  101000,100000,101000,100000,101000,100000,101000,100000,101000,100000,101000,100000 },
          h7d = flatB(8, 100000), q7d = flatB(8, 45),
          depth = { { 100000, 10 }, { 100100, 10 }, { 100200, 12 }, { 100300, 12 }, { 100400, 12 } } },
        { id = OUT_GLUT, spot = 100000, mkt = 100000, hist = 100000, qty = 80, numA = 30, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 100000), h7d = flatB(8, 100000), q7d = flatB(8, 80), depth = { { 100000, 80 } } },
        { id = OUT_SC_KNOWN, spot = 95000, mkt = 95000, hist = 95000, qty = 10, numA = 3, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 95000), h7d = flatB(8, 95000), q7d = flatB(8, 10), depth = { { 95000, 10 } } },
        { id = OUT_SC_PROF, spot = 94000, mkt = 94000, hist = 94000, qty = 10, numA = 3, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 94000), h7d = flatB(8, 94000), q7d = flatB(8, 10), depth = { { 94000, 10 } } },
        { id = OUT_SC_REP, spot = 93000, mkt = 93000, hist = 93000, qty = 10, numA = 3, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 93000), h7d = flatB(8, 93000), q7d = flatB(8, 10), depth = { { 93000, 10 } } },
    }
    -- Pad to >= 65 items
    for k = 1, 50 do
        local pid = 296200 + k
        regB(pid, "TrackB Pad " .. k, 10, 7)
        bItems[#bItems + 1] = { id = pid, spot = 10000, mkt = 10000, hist = 10000, qty = 50, vel = 1, obsHours = 168 }
    end
    ingestCustomSnapshot(bEcon, B_NOW, { items = bItems })

    -- Seed inventory & sentiment for B3 Sell Window tests
    _G.MerchantMasterLedgerDB.inventory["TrackB-Tester"] = {
        econ = bEcon, updatedAt = B_NOW,
        bags = { [S_BAIT_DUMP] = 40, [S_BAIT_PRIME] = 20, [S_BAIT_VLOSS] = 10 },
    }
    StockModel.SetManualGAK(S_BAIT_PRIME, 280000, bEcon)
    if Inv then Inv.version = (Inv.version or 0) + 1 end
    Top20.ClearAllSentiment(B_NOW)
    Top20.SetSentimentTag("item", S_BAIT_DUMP,  -1, 3, "b3 dump bait", B_NOW)
    Top20.SetSentimentTag("item", S_BAIT_VLOSS, -1, 3, "b3 vloss bait", B_NOW)

    -- Mock player professions & recipe ownership for B5 scope tests (restore at end!)
    local origGetProfs = ns.GetPlayerProfessions
    local origIsKnown  = ns.IsRecipeKnown
    ns.GetPlayerProfessions = function() return { alchemy = 300 } end
    ns.IsRecipeKnown = function(r)
        if type(r) == "table" and r.outputItemID == OUT_SC_KNOWN then return true end
        if type(r) == "table" and (r.outputItemID == OUT_SC_PROF or r.outputItemID == OUT_SC_REP) then return false end
        return true
    end

    local snapAll = Top20.BuildTop20Snapshot({ econKey = bEcon, provenOnly = true, includeBoE = false, now = B_NOW, force = true })
    check(snapAll.meta.recipeScope == "all", "B5: omitted recipeScope defaults safely to 'all'")

    -- T-B1a..d: Reagent Depth Wick Shield
    check(findRowByID(snapAll.buyRows, OUT_BAIT2) == nil,
        "T-B1a: 2u reagent lowball bait on -14.5% craft is BLOCKED (no fake A+)")
    local rDos1 = findRowByID(snapAll.buyRows, OUT_DOS1)
    check(rDos1 ~= nil and rDos1.invAlpha.grade == "A+" and approxEq(rDos1.invAlpha.buyAtG, 5.05, 0.01)
        and rDos1.invAlpha.usedDepthVwap == true and rDos1.invAlpha.rgWickShielded == true and rDos1.invAlpha.rgWickSkippedQty == 1,
        string.format("T-B1b: 1u Rugged Leather bait stripped -> A+ buyAt=5.05g, rgWickShielded=true (got %s buy=%s shield=%s skip=%s)",
            tostring(rDos1 and rDos1.invAlpha.grade), tostring(rDos1 and rDos1.invAlpha.buyAtG),
            tostring(rDos1 and rDos1.invAlpha.rgWickShielded), tostring(rDos1 and rDos1.invAlpha.rgWickSkippedQty)))
    local rBulk10 = findRowByID(snapAll.buyRows, OUT_BULK10)
    check(rBulk10 ~= nil and rBulk10.invAlpha.rgWickShielded == false and rBulk10.invAlpha.buyAtG < 3.0,
        string.format("T-B1c: 10u real bulk dump NOT skipped as dust (buy=%s shield=%s)",
            tostring(rBulk10 and rBulk10.invAlpha.buyAtG), tostring(rBulk10 and rBulk10.invAlpha.rgWickShielded)))
    check(findRowByID(snapAll.buyRows, OUT_NODEP) == nil,
        "T-B1d: Absent-DEPTH 1u reagent lowball floored at 85% -> unprofitable craft REJECTED")

    -- T-B1e: Vendor backstop, mixed blended VWAP, depth==nil 0.5*spQ clamp, sequential usedRgQty, live-scan sync
    local capVend = H.clampCraftQtyByReagentDepth(OUT_VEND, bEcon, 20, ns.RECIPES_BY_OUTPUT, nil, false, 1.10)
    check(capVend == 20, "T-B1e: Unlimited NPC vendor backstop never clamps on 1u AH bait (got cap=" .. tostring(capVend) .. ")")
    local capMix, _, fullMix, _, blendMixC = H.clampCraftQtyByReagentDepth(OUT_MIX, bEcon, 50, ns.RECIPES_BY_OUTPUT, nil, false, 1.10)
    check(capMix == 10 and fullMix == false and blendMixC == 10300,
        string.format("T-B1e: Mixed-recipe clamps depth==nil to floor(0.5*20)=10 and blends 1.01x+1.05x=10300c (got cap=%s full=%s blend=%s)",
            tostring(capMix), tostring(fullMix), tostring(blendMixC)))
    local rSeq1 = findRowByID(snapAll.buyRows, OUT_SEQ_1)
    local rSeq2 = findRowByID(snapAll.buyRows, OUT_SEQ_2)
    check(rSeq1 ~= nil and rSeq2 ~= nil and (rSeq1.invAlpha.maxQty + rSeq2.invAlpha.maxQty) <= 3,
        string.format("T-B1e: Sequential usedRgQty caps shared-book crafts across #1..#20 to <=3u total (got %s + %s)",
            tostring(rSeq1 and rSeq1.invAlpha.maxQty), tostring(rSeq2 and rSeq2.invAlpha.maxQty)))
    local origLotsFn = ns.GetSavedItemLots
    ns.GetSavedItemLots = nil
    local liveDNil, isLiveNil = H.readLiveOrSnapshotDepth(RG_DOS1, bEcon, false, { [RG_DOS1] = { price = 50000, at = B_NOW + 300 } }, B_NOW)
    check(liveDNil == nil and isLiveNil == true, "T-B1e: Live scan newer than snapshot without live lots invalidates stale snapshot depth")
    ns.GetSavedItemLots = function() return { { price = 48000, qty = 20 } }, B_NOW + 300 end
    local liveDOk, isLiveOk = H.readLiveOrSnapshotDepth(RG_DOS1, bEcon, false, { [RG_DOS1] = { price = 48000, at = B_NOW + 300 } }, B_NOW)
    check(type(liveDOk) == "table" and liveDOk[1].price == 48000 and isLiveOk == true,
        "T-B1e: Newer live scan uses matching live lots when available")
    ns.GetSavedItemLots = origLotsFn

    -- T-B2a: Unbacked 30d spike cap vs reagent-backed inflation rally & Conflict M3
    local rSpike30 = findRowByID(snapAll.buyRows, OUT_SPIKE30)
    check(rSpike30 ~= nil and rSpike30.invAlpha.spikeCapped30d == true and approxEq(rSpike30.invAlpha.sellAtG, 12.35, 0.02),
        string.format("T-B2a: Thin-shelf unbacked 30d spike capped to 0.95*1.30*10g=12.35g (got cap=%s sell=%s)",
            tostring(rSpike30 and rSpike30.invAlpha.spikeCapped30d), tostring(rSpike30 and rSpike30.invAlpha.sellAtG)))
    local rBacked = findRowByID(snapAll.buyRows, OUT_BACKED)
    check(rBacked ~= nil and rBacked.invAlpha.spikeCapped30d == false and approxEq(rBacked.invAlpha.sellAtG, 26.60, 0.02),
        string.format("T-B2a: Reagent-backed inflation rally NOT capped by hist30d (got cap=%s sell=%s)",
            tostring(rBacked and rBacked.invAlpha.spikeCapped30d), tostring(rBacked and rBacked.invAlpha.sellAtG)))
    local rM3 = findRowByID(snapAll.buyRows, OUT_M3_LOWMV)
    check(rM3 ~= nil and rM3.invAlpha.spikeCapped30d == false and approxEq(rM3.invAlpha.sellAtG, 26.60, 0.02),
        "T-B2a (M3): Stale low snapRec.marketValue NEVER acts as an upward spike cap")

    -- T-B2b: Conflict M1 conditional Craft B regression + GoblinFinanceModel B2 checks
    local rWildKit = findRowByID(snapAll.buyRows, OUT_WILD_KIT)
    check(rWildKit ~= nil and rWildKit.invAlpha.grade == "B" and rWildKit.invAlpha.marginPct >= 22.0,
        string.format("T-B2b (M1): Wild Leather Armor Kit (s7=-40%%, +45%% margin, 0.8d supply) PASSES Craft B (got %s mgn=%s)",
            tostring(rWildKit and rWildKit.invAlpha.grade), tostring(rWildKit and rWildKit.invAlpha.marginPct)))
    check(findRowByID(snapAll.buyRows, OUT_FIREPOW) == nil,
        "T-B2b (M1): Elixir of Greater Firepower (s7=-52%, thin margin & 3.0d supply) FAILS Craft B")
    check(findRowByID(snapAll.buyRows, OUT_IQR_HIGH) == nil,
        "T-B2b (M1): Extreme volatility iqrCv=0.72 > 0.65 FAILS Craft B")
    -- GoblinFinanceModel B2 checks: wick-immune 7D center, 3x askWallPx cap, 3-bar Hampel clamp
    local gfmH = Model and Model._top20Helpers
    check(type(gfmH) == "table" and type(gfmH.robustMean7d) == "function", "T-B2b: GoblinFinanceModel exposes robustMean7d")
    local medSpike = gfmH.robustMean7d({ 10, 10, 10, 10, 10, 10, 100 }, 7, true)
    check(approxEq(medSpike, 10.0, 0.01), "T-B2b: GoblinFinanceModel robustMean7d returns 10.00g median on {10x6, 100} spike (got " .. tostring(medSpike) .. ")")
    local hampelIn = {
        { open = 10, high = 10, low = 10, close = 10, volume = 5, ts = 1 },
        { open = 100, high = 100, low = 100, close = 100, volume = 1, ts = 2 },
        { open = 10, high = 10, low = 10, close = 10, volume = 5, ts = 3 },
    }
    local hampelOut, hOff = gfmH.clampHourlyBarsHampel(hampelIn, 0, 3)
    check(approxEq(hampelOut[hOff + 2].close, 10.0, 0.01), "T-B2b: 3-bar Hampel clamp suppresses 100g single-bar spike to 10g (got " .. tostring(hampelOut[hOff + 2].close) .. ")")
    local origGetDep = ns.Pricing and ns.Pricing.GetItemSnapshotDepth
    if ns.Pricing then
        ns.Pricing.GetItemSnapshotDepth = function(id)
            if id == 296999 then return { { price = 100000, qty = 5 }, { price = 9990000, qty = 100 } } end
            return origGetDep and origGetDep(id) or nil
        end
        local dMinAsk, _, dAskWall = gfmH.readDepthSummary(296999, bEcon, 10.0, 105)
        ns.Pricing.GetItemSnapshotDepth = origGetDep
        check(approxEq(dMinAsk, 10.0, 0.05) and dAskWall <= 30.01,
            string.format("T-B2b: GoblinFinanceModel readDepthSummary caps askWallPx <= 3.0x minAskPx (min=%.2f wall=%.2f)", dMinAsk or -1, dAskWall or -1))
    end

    -- T-B3a & T-B3b: Sell Windows Lowball Shield
    local rSDump = findRowByID(snapAll.sellRows, S_BAIT_DUMP)
    check(rSDump ~= nil and rSDump.winText == "DUMP (-1)" and approxEq(rSDump.safeSpotG, 29.80, 0.01)
        and approxEq(rSDump.dumpPriceG, 29.20, 0.02) and approxEq(rSDump.spotPegPriceG, 29.50, 0.02)
        and approxEq(rSDump.stopExitPriceG, 28.31, 0.02) and rSDump.wickShieldActive == true and rSDump.wickSkippedQty == 1,
        string.format("T-B3a: Sell DUMP (-1) strips 1u@3g bait -> safe=29.80 dump=29.20 peg=29.50 stop=28.31 (got safe=%s dump=%s peg=%s stop=%s)",
            tostring(rSDump and rSDump.safeSpotG), tostring(rSDump and rSDump.dumpPriceG),
            tostring(rSDump and rSDump.spotPegPriceG), tostring(rSDump and rSDump.stopExitPriceG)))
    local rSPrime = findRowByID(snapAll.sellRows, S_BAIT_PRIME)
    local rSVLoss = findRowByID(snapAll.sellRows, S_BAIT_VLOSS)
    check(rSPrime ~= nil and rSPrime.wickShieldActive == true and approxEq(rSPrime.safeSpotG, 36.0, 0.02)
        and rSVLoss ~= nil and rSVLoss.wickShieldActive == true and (snapAll.meta.vendorLossCount or 0) == 0,
        string.format("T-B3b: Sell Shield rescues PRIME SELL (safe=%s) and vendor-loss DUMP (vLoss=%s)",
            tostring(rSPrime and rSPrime.safeSpotG), tostring(snapAll.meta.vendorLossCount)))

    -- T-B4a: Wash-Cancel velAcc Guard, short-window <4 pair cap & full-realm listing_proxy rejection
    local rWash = findRowByID(snapAll.buyRows, OUT_WASH)
    check(rWash ~= nil and approxEq(rWash.invAlpha.velAcc, 0.75, 0.01) and rWash.invAlpha.washSuspect == true,
        string.format("T-B4a: 5x surge w/ falling slope72h dampens velAcc=0.75 & washSuspect=true (got velAcc=%s wash=%s)",
            tostring(rWash and rWash.invAlpha.velAcc), tostring(rWash and rWash.invAlpha.washSuspect)))
    local vConf1, wConf1 = H.evalSafeVelAcc(10, 40, 1, "live", 0.0, nil)
    local vLoc, _        = H.evalSafeVelAcc(10, 40, 3, "local_scan", 0.0, nil)
    local vChurn, wChurn = H.evalSafeVelAcc(10, 25, 3, "live", 0.0, { q24Churn = 4.5, h24Spread = 0.02 })
    check(vConf1 <= 1.00 and vLoc <= 1.00 and wChurn == true and vChurn <= 0.85,
        string.format("T-B4a: conf<=1/local_scan capped <=1.00 & q24Churn>=4.0 dampened (c1=%s loc=%s churn=%s/%s)",
            tostring(vConf1), tostring(vLoc), tostring(vChurn), tostring(wChurn)))
    -- Short-window local_scan <4 pairs cap & full-realm listing_proxy rejection
    local origGetLocVel = ns.MarketScan and ns.MarketScan.GetLocalVelocity
    if ns.MarketScan then
        ns.MarketScan.GetLocalVelocity = function() return { scanPairs = 3, clearsPerDay = 392.0, confidence = "Med" } end
        local capLocVel, capLocSrc = H.readVelocity(999888, bEcon, 10, false, true, { hasLocalHistory = true, now = B_NOW })
        check(capLocSrc == "local_scan" and capLocVel <= 15.0,
            string.format("T-B4a: local_scan <4 pairs capped to max(5, listed*1.5)=15 (got %.1f)", capLocVel or -1))
        ns.MarketScan.GetLocalVelocity = origGetLocVel
    end
    local rejProxy = H.evaluateInvAlpha({
        id = OUT_DOS1, spotC = 100000, listed = 20, estDailySold = 20, velSource = "listing_proxy",
    }, Model, { econKey = bEcon, totalRealmItems = 100, now = B_NOW })
    check(rejProxy == nil, "T-B4a: listing_proxy velocity REJECTED on full realm (>= 60 items)")

    -- T-B5a: Calibrated Competition + Smart 8h vs 24h + Ownership Scope (Known | My Profs | All)
    check(findRowByID(snapAll.buyRows, OUT_GLUT) == nil,
        "T-B5a: stockDays=4.0d > 3.5d glut is REJECTED")
    local rLowC, idxLowC = findRowByID(snapAll.buyRows, OUT_LOWCOMP)
    local rMidC, idxMidC = findRowByID(snapAll.buyRows, OUT_MIDCOMP)
    check(rLowC ~= nil and rMidC ~= nil and rLowC.invAlpha.listDurH == 24 and rMidC.invAlpha.listDurH == 8
        and rLowC.invAlpha.winOddsPct > rMidC.invAlpha.winOddsPct
        and rLowC.invAlpha.estRelists < rMidC.invAlpha.estRelists
        and rLowC.invAlpha.evGpdSlot > rMidC.invAlpha.evGpdSlot
        and idxLowC < idxMidC,
        string.format("T-B5a: LowComp(24h odds=%s rel=%s ev=%.1f idx=%s) outranks MidComp(8h odds=%s rel=%s ev=%.1f idx=%s)",
            tostring(rLowC and rLowC.invAlpha.winOddsPct), tostring(rLowC and rLowC.invAlpha.estRelists),
            rLowC and rLowC.invAlpha.evGpdSlot or -1, tostring(idxLowC),
            tostring(rMidC and rMidC.invAlpha.winOddsPct), tostring(rMidC and rMidC.invAlpha.estRelists),
            rMidC and rMidC.invAlpha.evGpdSlot or -1, tostring(idxMidC)))

    -- Ownership Scope tests: All vs My Profs vs Known (using dedicated scope snapshot so Top-20 cap never hides them)
    local scKnownAll = findRowByID(snapAll.buyRows, OUT_SC_KNOWN)
    local scProfAll  = findRowByID(snapAll.buyRows, OUT_SC_PROF)
    local scRepAll   = findRowByID(snapAll.buyRows, OUT_SC_REP)
    check(scKnownAll ~= nil and scProfAll ~= nil and scRepAll ~= nil
        and scProfAll.invAlpha.recipeGate == "UNOWNED" and scRepAll.invAlpha.recipeGate == "REP LOCK",
        string.format("T-B5a Scope 'all': includes all 3 & tags UNOWNED/REP LOCK (profGate=%s repGate=%s)",
            tostring(scProfAll and scProfAll.invAlpha.recipeGate), tostring(scRepAll and scRepAll.invAlpha.recipeGate)))
    local snapProfs = Top20.GetBuySnapshot(bEcon, { provenOnly = true, includeBoE = false, recipeScope = "myprofs", now = B_NOW, force = true })
    check(findRowByID(snapProfs.buyRows, OUT_SC_KNOWN) ~= nil
        and findRowByID(snapProfs.buyRows, OUT_SC_PROF) ~= nil
        and findRowByID(snapProfs.buyRows, OUT_SC_REP) == nil,
        "T-B5a Scope 'myprofs': includes Alchemy (known + unowned), excludes Leatherworking Rep recipe")
    local snapKnown = Top20.GetBuySnapshot(bEcon, { provenOnly = true, includeBoE = false, recipeScope = "known", now = B_NOW, force = true })
    check(findRowByID(snapKnown.buyRows, OUT_SC_KNOWN) ~= nil
        and findRowByID(snapKnown.buyRows, OUT_SC_PROF) == nil
        and findRowByID(snapKnown.buyRows, OUT_SC_REP) == nil,
        "T-B5a Scope 'known': includes ONLY learned Alchemy recipe")
    check(recKnown ~= nil and recProf ~= nil and recRep ~= nil, "T-B5a: scope recipes created cleanly")

    -- T-B6: UI Sort Parity (rankGpd -> evGpdSlot), blendH Col 5, Action & Risk Chips, Scope Button, +0.00 KB/render GC
    local uiB6Host = CreateFrame("Frame", nil, _G.UIParent)
    uiB6Host:SetSize(1320, 740)
    local uiB6 = Top20UI.Create(uiB6Host, {})
    uiB6._provenOnly = true
    local b6Snap = {
        econKey = bEcon, now = B_NOW, dataMode = "live",
        meta = { ahCutPct = 5, provenOnly = true, recipeScope = "all" },
        buyRows = {
            -- Row 1 has HIGHER evGph (99) but LOWER rankGpd (20) -> MUST sort AFTER Row 2 (rankGpd=50, evGph=10)!
            {
                rank = 1, itemID = 296901, name = "Lower RankGpd Craft", spotG = 10, score = 150,
                invAlpha = {
                    kind = "Craft", grade = "A+", gradeRank = 3, buyAtG = 5.05, sellAtG = 9.50,
                    maxQty = 4, estHoldH = 6, blendH = 14.4, winOddsPct = 88, netProfitG = 16.0,
                    evGph = 99.0, evGpdSlot = 20.0, rankGpd = 20.0, rgWickShielded = true,
                },
            },
            {
                rank = 2, itemID = 296902, name = "Higher RankGpd Craft", spotG = 10, score = 140,
                invAlpha = {
                    kind = "Craft", grade = "A+", gradeRank = 3, buyAtG = 5.05, sellAtG = 9.50,
                    maxQty = 6, estHoldH = 6, blendH = 19.2, winOddsPct = 86, netProfitG = 24.0,
                    evGph = 10.0, evGpdSlot = 50.0, rankGpd = 50.0, recipeGate = "REP LOCK",
                },
            },
            {
                rank = 3, itemID = 296903, name = "Verified Flip Row", spotG = 15, score = 100,
                invAlpha = {
                    kind = "Dip", grade = "A+", gradeRank = 3, buyAtG = 15.0, sellAtG = 19.0,
                    maxQty = 3, estHoldH = 10, blendH = 12.0, winOddsPct = 76, netProfitG = 9.0,
                    evGph = 5.0, evGpdSlot = 12.0, rankGpd = 12.0, compTier = "WAR",
                },
            },
        },
        sellRows = {
            {
                rank = 1, itemID = S_BAIT_DUMP, name = "B3 Sell Bait Dump", qty = 40, spotG = 29.80,
                netStackG = 1132.4, winText = "DUMP (-1)", winTone = "bear_dump", winRank = 5, score = 99,
                wickShieldActive = true, compTier = "LOW",
            },
        },
    }
    uiB6:Layout(1320, 740)
    uiB6:SetData(b6Snap)
    uiB6:Show()
    local r1 = uiB6._buyCard._rows[1]
    local r2 = uiB6._buyCard._rows[2]
    local r3 = uiB6._buyCard._rows[3]
    check(r1._rowData.itemID == 296902 and r2._rowData.itemID == 296901,
        string.format("T-B6: buySortCmp sorts by rankGpd -> evGpdSlot (row1=%s row2=%s)",
            tostring(r1._rowData.itemID), tostring(r2._rowData.itemID)))
    check(r1._actPill:IsShown() and r1._actPill._txt:GetText() == "CRAFT A+"
        and r3._actPill:IsShown() and r3._actPill._txt:GetText() == "FLIP A+",
        string.format("T-B6: Pre-allocated Action Chips render CRAFT A+ and FLIP A+ (got '%s', '%s')",
            tostring(r1._actPill._txt:GetText()), tostring(r3._actPill._txt:GetText())))
    check(r1._c5Fs:GetText() == "6u / 19h" and r2._c5Fs:GetText() == "4u / 14h",
        string.format("T-B6: Col 5 shows blendH without tilde (got '%s', '%s')",
            tostring(r1._c5Fs:GetText()), tostring(r2._c5Fs:GetText())))
    check(r1._riskPill:IsShown() and r1._riskPill._txt:GetText() == "REP LOCK"
        and r2._riskPill:IsShown() and r2._riskPill._txt:GetText() == "WICK"
        and r3._riskPill:IsShown() and r3._riskPill._txt:GetText() == "WAR"
        and uiB6._sellCard._rows[1]._riskPill:IsShown() and uiB6._sellCard._rows[1]._riskPill._txt:GetText() == "WICK",
        string.format("T-B6: Priority Risk Chips render REP LOCK / WICK / WAR on Buy & Sell rows (got '%s','%s','%s','%s')",
            tostring(r1._riskPill._txt:GetText()), tostring(r2._riskPill._txt:GetText()),
            tostring(r3._riskPill._txt:GetText()), tostring(uiB6._sellCard._rows[1]._riskPill._txt:GetText())))

    -- Standard mode BUY <MAT display pill check
    uiB6._provenOnly = false
    uiB6:Layout(1320, 740)
    uiB6:SetData({
        econKey = bEcon, now = B_NOW, dataMode = "live", meta = { ahCutPct = 5 },
        buyRows = { { rank = 1, itemID = 296904, name = "Below Mats Item", spotG = 8.0, vs7dPct = -10, flow = 1.2, turnoverG = 400, edgeKind = "CRAFT", edgeText = "< MATS 18%", score = 70 } },
        sellRows = {},
    })
    check(uiB6._buyCard._rows[1]._pill._txt:GetText() == "BUY <MAT 18%" and not uiB6._buyCard._rows[1]._actPill:IsShown(),
        "T-B6: Standard mode re-labels '< MATS' edge pill to Teal 'BUY <MAT 18%' and hides _actPill (got '" .. tostring(uiB6._buyCard._rows[1]._pill._txt:GetText()) .. "')")

    -- Scope button cycle check
    uiB6._provenOnly = true
    uiB6:Layout(1320, 740)
    uiB6:SetData(b6Snap)
    check(uiB6.scopeBtn ~= nil and uiB6.scopeBtn:IsShown() and uiB6.scopeBtn._txt:GetText() == "All",
        "T-B6: scopeBtn visible in InvAlpha mode and defaults to 'All'")
    uiB6.scopeBtn:GetScript("OnClick")(uiB6.scopeBtn)
    check(uiB6._recipeScope == "myprofs" and uiB6.scopeBtn._txt:GetText() == "My Profs" and _G.MerchantMasterDB.top20RecipeScope == "myprofs",
        "T-B6: scopeBtn click 1 switches All -> My Profs and persists to DB")
    uiB6.scopeBtn:GetScript("OnClick")(uiB6.scopeBtn)
    check(uiB6._recipeScope == "known" and uiB6.scopeBtn._txt:GetText() == "Known",
        "T-B6: scopeBtn click 2 switches My Profs -> Known")
    uiB6.scopeBtn:GetScript("OnClick")(uiB6.scopeBtn)
    check(uiB6._recipeScope == "all" and uiB6.scopeBtn._txt:GetText() == "All",
        "T-B6: scopeBtn click 3 wraps Known -> All")

    -- Steady-state +0.00 KB/render UI GC check (both uncollected live delta & post-GC retained delta!)
    uiB6:SetData(b6Snap)
    uiB6:Render()
    local b6FramesBefore = #createdFrames
    local b6RegionsBefore = countAllRegions()
    collectgarbage("collect"); collectgarbage("collect")
    local gcBefore = collectgarbage("count")
    for _ = 1, 20 do
        uiB6:Render()
    end
    local gcUncollected = collectgarbage("count")
    collectgarbage("collect"); collectgarbage("collect")
    local gcAfter = collectgarbage("count")
    local kbPerRenderLive = (gcUncollected - gcBefore) / 20.0
    local kbPerRenderRetained = (gcAfter - gcBefore) / 20.0
    check(#createdFrames == b6FramesBefore and countAllRegions() == b6RegionsBefore,
        "T-B6: 20 steady renders allocate 0 frames and 0 regions")
    check(kbPerRenderRetained <= 0.01 and kbPerRenderLive <= 0.05,
        string.format("T-B6: Steady UI Render achieves +0.00 KB/render GC (live=%.3f KB/render, retained=%.3f KB/render)",
            kbPerRenderLive, kbPerRenderRetained))
    print(string.format("Goblin Finance Top 20 suite: UI_STEADY_GC live=%.3fKB/render retained=%.3fKB/render",
        kbPerRenderLive, kbPerRenderRetained))
    uiB6:Hide()

    -- ---------------------------------------------------------------------------------------------
    -- 11R. Targeted rev-2 Regression Suite (P1-1a/b/c, P1-2, P1-3, P2-1, P2-2a/b, P2-3, P3-1)
    -- ---------------------------------------------------------------------------------------------
    local function runSection11R()
    -- P1-2: Public M.EvalSellDump(id, spotG, econKey) & active-econ fallback shield 1u lowball bait
    local dOk1, dTxt1, _, _, _, dPx1 = Top20.EvalSellDump(S_BAIT_DUMP, 3.00, bEcon)
    check(dOk1 == true and dTxt1 == "DUMP (-1)" and approxEq(dPx1, 29.20, 0.02),
        string.format("P1-2: M.EvalSellDump(id, spotG, econKey) shields 1u@3g bait -> 29.20g (got %s/%s)", tostring(dTxt1), tostring(dPx1)))
    local origGetEcon = ns.GetEconomyKey
    ns.GetEconomyKey = function() return bEcon end
    local dOk2, _, _, _, _, dPx2 = Top20.EvalSellDump(S_BAIT_DUMP, 3.00)
    ns.GetEconomyKey = origGetEcon
    check(dOk2 == true and approxEq(dPx2, 29.20, 0.02),
        string.format("P1-2: M.EvalSellDump(id, spotG) resolves active econKey -> 29.20g (got %s)", tostring(dPx2)))

    -- P2-1: H.renderSellCard shows "--" (not blank "") when vs7dPct == nil on fresh pooled row
    local uiNilHost = CreateFrame("Frame", nil, _G.UIParent)
    uiNilHost:SetSize(1320, 740)
    local uiNil = Top20UI.Create(uiNilHost, {})
    uiNil:Layout(1320, 740)
    uiNil:SetData({
        econKey = bEcon, now = B_NOW, dataMode = "live", meta = { ahCutPct = 5 }, buyRows = {},
        sellRows = { { rank = 1, itemID = 296910, name = "No-7D Owned Item", qty = 5, spotG = 10.0, vs7dPct = nil, netStackG = 47.5, winText = "GOOD", winTone = "good", winRank = 1, score = 50 } },
    })
    uiNil:Show()
    check(uiNil._sellCard._rows[1]._c4Fs:GetText() == "--",
        "P2-1: Fresh pooled Sell row renders '--' when vs7dPct == nil (got '" .. tostring(uiNil._sellCard._rows[1]._c4Fs:GetText()) .. "')")
    uiNil:Hide()

    -- P2-2: robustMean7d 2-day & 2-of-4 wicks + clampHourlyBarsHampel live endpoint i=vis & i=1
    local med2Day = gfmH.robustMean7d({ 10, 10, 10, 10, 10, 100, 100 }, 7, true)
    local med2of4 = gfmH.robustMean7d({ 10, 10, 60, 60 }, 4, true)
    check(approxEq(med2Day, 10.0, 0.01) and approxEq(med2of4, 10.0, 0.01),
        string.format("P2-2a: robustMean7d rejects 2-day ({10x5,100x2}->%.2f) and 2-of-4 ({10x2,60x2}->%.2f) wicks", med2Day or -1, med2of4 or -1))
    local endBars = {}
    for bi = 1, 24 do
        local p = (bi == 24) and 100 or 10
        endBars[bi] = { open = p, high = p, low = p, close = p, volume = 5, ts = bi }
    end
    local endOut, endOff = gfmH.clampHourlyBarsHampel(endBars, 0, 24)
    check(approxEq(endOut[endOff + 24].close, 10.0, 0.01),
        "P2-2b: clampHourlyBarsHampel clamps live latest bar i=vis from 100g -> 10g (got " .. tostring(endOut[endOff + 24].close) .. ")")
    local firstBars = {
        { open = 100, high = 100, low = 100, close = 100, volume = 1, ts = 1 },
        { open = 10, high = 10, low = 10, close = 10, volume = 5, ts = 2 },
        { open = 10, high = 10, low = 10, close = 10, volume = 5, ts = 3 },
        { open = 10, high = 10, low = 10, close = 10, volume = 5, ts = 4 },
    }
    local firstOut, firstOff = gfmH.clampHourlyBarsHampel(firstBars, 0, 4)
    check(approxEq(firstOut[firstOff + 1].close, 10.0, 0.01),
        "P2-2b: clampHourlyBarsHampel clamps first bar i=1 from 100g -> 10g (got " .. tostring(firstOut[firstOff + 1].close) .. ")")

    -- P3-1: BoP recipe scroll (ns.ITEM_BOP[ri] == true) tagged REP LOCK + cdIds guard in inspectCraftRecipeMeta
    local origItemBop = ns.ITEM_BOP
    ns.ITEM_BOP = type(ns.ITEM_BOP) == "table" and ns.ITEM_BOP or {}
    local prevBopFlag = ns.ITEM_BOP[296888]
    ns.ITEM_BOP[296888] = true
    local BOP_OUT = 296889
    savedRec[BOP_OUT] = ns.RECIPES_BY_OUTPUT[BOP_OUT]
    ns.RECIPES_BY_OUTPUT[BOP_OUT] = {
        { prof = "blacksmithing", name = "BoP Pattern Craft", outputItemID = BOP_OUT, cd = 0, acqType = "ah", recipeItemID = 296888,
          reagents = { { itemID = RG_COMP, qty = 1 } } },
    }
    local prevIsK = ns.IsRecipeKnown
    ns.IsRecipeKnown = function() return false end
    local okBop, metaBop = H.inspectCraftRecipeMeta(BOP_OUT, ns.RECIPES_BY_OUTPUT, nil, "all", { blacksmithing = 300 }, true, {})
    local bopGate = metaBop and metaBop.gate or nil
    local okCd = H.inspectCraftRecipeMeta(BOP_OUT, ns.RECIPES_BY_OUTPUT, nil, "all", { blacksmithing = 300 }, true, { [BOP_OUT] = true })
    check(okBop == true and bopGate == "REP LOCK" and okCd == false,
        string.format("P3-1: BoP recipe scroll tagged REP LOCK (got %s) and cdIds[id] blocked (okCd=%s)", tostring(bopGate), tostring(okCd)))
    ns.ITEM_BOP[296888] = prevBopFlag
    if origItemBop == nil then ns.ITEM_BOP = nil end
    ns.IsRecipeKnown = prevIsK

    -- P1-1b: 0-prof / headless bank alt gracefully falls back to "all" instead of returning 0 rows
    ns.GetPlayerProfessions = function() return {} end
    local snapZeroProf = Top20.GetBuySnapshot(bEcon, { provenOnly = true, includeBoE = false, recipeScope = "known", now = B_NOW, force = true })
    local snapZeroMyP  = Top20.GetBuySnapshot(bEcon, { provenOnly = true, includeBoE = false, recipeScope = "myprofs", now = B_NOW, force = true })
    check(snapZeroProf.meta.recipeScope == "all" and #snapZeroProf.buyRows >= 5
        and snapZeroMyP.meta.recipeScope == "all" and #snapZeroMyP.buyRows >= 5,
        string.format("P1-1b: 0-prof/headless falls back cleanly from known/myprofs to 'all' (rows=%d/%d)", #snapZeroProf.buyRows, #snapZeroMyP.buyRows))

    -- P1-1a (Stage 1 200-cap starvation), P1-1c (Multi-recipe Alch vs First Aid), P1-3 (post-clamp exactUnitDep8C), P2-3 (mixed seq repricing & discounted vendor)
    local r2Econ = "Top20-Rev2-Repro-Test"
    resetInventoryState(r2Econ)
    local RG_STARVE   = 296501
    local RG_COOK     = 296502
    local OUT_COOK    = 296503 -- Known 60g/d Cooking craft (vel=6, spot=10g) behind 205 unowned 150g/d Alchemy crafts!
    local RG_ALCH_EXP = 296504 -- Expensive 10g Alchemy mat (unprofitable for multi-recipe output)
    local RG_FA_CHEAP = 296505 -- Cheap 2g First Aid mat (profitable for multi-recipe output)
    local OUT_MULTI   = 296506 -- Shared output w/ identical recipe name in alchemy (rec[1]) & firstaid (rec[2])
    local RG_DEP_TINY = 296507 -- Thin reagent (qty=3 @ 600c -> maxQty=1 -> exactUnitDep8C jumps 5c->100c -> negative ROI!)
    local OUT_DEP_NEG = 296508 -- Commodity craft w/ dailySold=200 -> estStackQ=20 (5c/u), post-clamp 1u (100c/u -> MUST REJECT!)
    local RG_MIX_SEQ  = 296509 -- Depth {{5000,4},{7000,20}}: #1 consumes 4u, #2 stays qty=2 at higher rung 7000c!
    local RG_MIX_ND2  = 296510 -- No depth (spQ=50 @ 5000c)
    local OUT_MSEQ_1  = 296511
    local OUT_MSEQ_2  = 296512
    local RG_VEND_DSC = 296513 -- Vendor reagent (1.00g vendor) discounted on AH @ 0.40g -> usedRgQty MUST increment!
    local OUT_VDSC    = 296514

    regB(RG_STARVE,   "R2 Starve Mat",        50, 7)
    regB(RG_COOK,     "R2 Cook Mat",          50, 7)
    regB(OUT_COOK,    "R2 Known Cook Dish",   50, 0)
    regB(RG_ALCH_EXP, "R2 Alch Exp Mat",      50, 7)
    regB(RG_FA_CHEAP, "R2 FirstAid Cheap",    50, 7)
    regB(OUT_MULTI,   "Major Healing Clone",  50, 0)
    regB(RG_DEP_TINY, "R2 Tiny Dep Mat",      50, 7)
    regB(OUT_DEP_NEG, "R2 NegROI Dep Craft",  50, 0)
    regB(RG_MIX_SEQ,  "R2 Mix Seq Mat",       50, 7)
    regB(RG_MIX_ND2,  "R2 Mix NoDep Mat",     50, 7)
    regB(OUT_MSEQ_1,  "R2 Mix Seq Craft #1",  50, 0)
    regB(OUT_MSEQ_2,  "R2 Mix Seq Craft #2",  50, 0)
    regB(RG_VEND_DSC, "R2 Disc Vendor Mat",   25, 7, 10000) -- 1g vendor
    regB(OUT_VDSC,    "R2 Disc Vendor Craft", 50, 0)

    setRecB(OUT_COOK,    { { itemID = RG_COOK,     qty = 1 } }, { prof = "cooking", name = "Known Cook Dish" })
    setRecB(OUT_DEP_NEG, { { itemID = RG_DEP_TINY, qty = 1 } }, { prof = "cooking", name = "NegROI Dep Craft" })
    setRecB(OUT_MSEQ_1,  { { itemID = RG_MIX_SEQ,  qty = 2 }, { itemID = RG_MIX_ND2, qty = 1 } }, { prof = "cooking", name = "Mix Seq #1" })
    setRecB(OUT_MSEQ_2,  { { itemID = RG_MIX_SEQ,  qty = 2 }, { itemID = RG_MIX_ND2, qty = 1 } }, { prof = "cooking", name = "Mix Seq #2" })
    setRecB(OUT_VDSC,    { { itemID = RG_VEND_DSC, qty = 2 } }, { prof = "cooking", name = "Disc Vendor Craft" })
    savedRec[OUT_MULTI] = ns.RECIPES_BY_OUTPUT[OUT_MULTI]
    ns.RECIPES_BY_OUTPUT[OUT_MULTI] = {
        { idx = 101, prof = "alchemy",  name = "Major Healing Clone", outputItemID = OUT_MULTI, cd = 0, reagents = { { itemID = RG_ALCH_EXP, qty = 1 } } },
        { idx = 102, prof = "firstaid", name = "Major Healing Clone", outputItemID = OUT_MULTI, cd = 0, reagents = { { itemID = RG_FA_CHEAP, qty = 1 } } },
    }

    local r2Items = {
        { id = RG_STARVE, spot = 50000, mkt = 50000, hist = 50000, qty = 5000, numA = 20, vel = 500, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 50000), h7d = flatB(8, 50000), depth = { { 50000, 5000 } } },
        { id = RG_COOK, spot = 30000, mkt = 30000, hist = 30000, qty = 500, numA = 10, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 30000), h7d = flatB(8, 30000), depth = { { 30000, 500 } } },
        { id = OUT_COOK, spot = 60000, mkt = 60000, hist = 60000, qty = 10, numA = 2, vel = 10, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 60000), h7d = flatB(8, 60000), q7d = flatB(8, 10), depth = { { 60000, 10 } } },
        { id = RG_ALCH_EXP, spot = 100000, mkt = 100000, hist = 100000, qty = 200, numA = 10, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 100000), h7d = flatB(8, 100000), depth = { { 100000, 200 } } },
        { id = RG_FA_CHEAP, spot = 20000, mkt = 20000, hist = 20000, qty = 200, numA = 10, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 20000), h7d = flatB(8, 20000), depth = { { 20000, 200 } } },
        { id = OUT_MULTI, spot = 50000, mkt = 50000, hist = 50000, qty = 15, numA = 3, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 50000), h7d = flatB(8, 50000), q7d = flatB(8, 15), depth = { { 50000, 15 } } },
        -- P1-3 exact repro: 600c mat qty=3 -> 50%=1u -> 100c exactUnitDep8C (16.5% of 606c!) on 760c output -> negative ROI!
        { id = RG_DEP_TINY, spot = 600, mkt = 600, hist = 600, qty = 3, numA = 2, vel = 200, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 600), h7d = flatB(8, 600), depth = { { 600, 3 } } },
        { id = OUT_DEP_NEG, spot = 760, mkt = 760, hist = 760, qty = 50, numA = 3, vel = 200, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 760), h7d = flatB(8, 760), q7d = flatB(8, 50), depth = { { 760, 50 } } },
        -- P2-3 mixed-recipe constant-qty rung jump (+9% <= 1.10 VWAP: 5000->5450) + discounted vendor reagent
        { id = RG_MIX_SEQ, spot = 5000, mkt = 5000, hist = 5000, qty = 24, numA = 4, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 5000), h7d = flatB(8, 5000), depth = { { 5000, 4 }, { 5450, 20 } } },
        { id = RG_MIX_ND2, spot = 5000, mkt = 5000, hist = 5000, qty = 50, numA = 4, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 5000), h7d = flatB(8, 5000) },
        { id = OUT_MSEQ_1, spot = 25000, mkt = 25000, hist = 25000, qty = 10, numA = 2, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 25000), h7d = flatB(8, 25000), q7d = flatB(8, 10), depth = { { 25000, 10 } } },
        { id = OUT_MSEQ_2, spot = 24000, mkt = 24000, hist = 24000, qty = 10, numA = 2, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 24000), h7d = flatB(8, 24000), q7d = flatB(8, 10), depth = { { 24000, 10 } } },
        { id = RG_VEND_DSC, spot = 4000, mkt = 4000, hist = 4000, qty = 20, numA = 4, vel = 100, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 4000), h7d = flatB(8, 4000), depth = { { 4000, 20 } } },
        { id = OUT_VDSC, spot = 20000, mkt = 20000, hist = 20000, qty = 10, numA = 2, vel = 20, isCommodity = true, obsHours = 168,
          h24 = flatB(24, 20000), h7d = flatB(8, 20000), q7d = flatB(8, 10), depth = { { 20000, 10 } } },
    }
    -- 205 higher-turnover (150g/d) unowned Alchemy crafts to test Stage 1 200-cap starvation!
    for k = 1, 205 do
        local sid = 296600 + k
        regB(sid, "R2 Unowned Alch " .. k, 50, 0)
        setRecB(sid, { { itemID = RG_STARVE, qty = 1 } }, { prof = "alchemy", name = "Unowned Alch " .. k })
        r2Items[#r2Items + 1] = {
            id = sid, spot = 100000, mkt = 100000, hist = 100000, qty = 10, numA = 3, vel = 15, isCommodity = true, obsHours = 168,
            h24 = flatB(24, 100000), h7d = flatB(8, 100000), q7d = flatB(8, 10), depth = { { 100000, 10 } },
        }
    end
    ingestCustomSnapshot(r2Econ, B_NOW, { items = r2Items })

    -- Character knows Cooking + First Aid ONLY (not Alchemy)
    ns.GetPlayerProfessions = function() return { cooking = 300, firstaid = 300 } end
    ns.IsRecipeKnown = function(r)
        if type(r) ~= "table" then return false end
        return r.prof == "cooking" or r.prof == "firstaid"
    end

    local snapStarveKnown = Top20.GetBuySnapshot(r2Econ, { provenOnly = true, includeBoE = false, recipeScope = "known", now = B_NOW, force = true })
    local snapStarveProfs = Top20.GetBuySnapshot(r2Econ, { provenOnly = true, includeBoE = false, recipeScope = "myprofs", now = B_NOW, force = true })
    check(findRowByID(snapStarveKnown.buyRows, OUT_COOK) ~= nil and findRowByID(snapStarveProfs.buyRows, OUT_COOK) ~= nil,
        "P1-1a: 205 unowned high-turnover crafts do NOT starve known 60g/d Cooking craft out of Stage 1 200-cap")

    local rMulti = findRowByID(snapStarveKnown.buyRows, OUT_MULTI)
    check(rMulti ~= nil and rMulti.invAlpha.recipeProf == "firstaid" and rMulti.invAlpha.recipeIdx == 102
        and approxEq(rMulti.invAlpha.buyAtG, 2.02, 0.02),
        string.format("P1-1c: Multi-recipe output matches First Aid rec[2] (prof=%s idx=%s buy=%.2fg)",
            tostring(rMulti and rMulti.invAlpha.recipeProf), tostring(rMulti and rMulti.invAlpha.recipeIdx),
            rMulti and rMulti.invAlpha.buyAtG or -1))

    check(findRowByID(snapStarveKnown.buyRows, OUT_DEP_NEG) == nil,
        "P1-3: Post-clamp exactUnitDep8C jump (5c->100c, negative ROI) is REJECTED instead of emitting negative-EV A+ Craft")

    -- P2-3 direct checks: constant-qty mixed-recipe rung jump repricing + EV refresh + discounted vendor usedRgQty tracking
    local seqUsed = { [RG_MIX_SEQ] = 4 }
    local mockSeqRow = {
        itemID = OUT_MSEQ_2,
        invAlpha = {
            kind = "Craft", grade = "A+", maxQty = 2, buyAtG = 1.54, sellAtG = 2.28,
            dep8G = 0.005, listDurH = 24, burnCycles = 0.8, pFill = 0.55,
            netProfitG = 1.24, roiPct = 40.3, marginPct = 40.3, capG = 3.08,
            evGph = 2.00, evGpdSlot = 48.00, rankGpd = 96.00, roicPctPerDay = 1558.4,
            recipeProf = "cooking", recipeName = "Mix Seq #2",
        },
    }
    local seqKeep = H.applySequentialReagentCap(mockSeqRow, r2Econ, ns.RECIPES_BY_OUTPUT, false, nil, B_NOW, seqUsed, 0.95)
    check(seqKeep == true and mockSeqRow.invAlpha.maxQty == 2 and mockSeqRow.invAlpha.buyAtG >= 1.62
        and mockSeqRow.invAlpha.evGpdSlot < 48.0 and type(mockSeqRow.tipLines) == "table" and #mockSeqRow.tipLines >= 4,
        string.format("P2-3: Mixed-recipe constant-qty rung jump updates buyAtG (%.2fg>=1.62), scales evGpdSlot (%.2f<48), refreshes tipLines (keep=%s)",
            mockSeqRow.invAlpha.buyAtG or -1, mockSeqRow.invAlpha.evGpdSlot or -1, tostring(seqKeep)))
    local vUsed = {}
    local mockVRow = {
        itemID = OUT_VDSC,
        invAlpha = { kind = "Craft", grade = "A+", maxQty = 3, buyAtG = 0.81, sellAtG = 1.90, dep8G = 0.005, listDurH = 24, burnCycles = 0.5, netProfitG = 2.9, recipeProf = "cooking" },
    }
    H.applySequentialReagentCap(mockVRow, r2Econ, ns.RECIPES_BY_OUTPUT, false, nil, B_NOW, vUsed, 0.95)
    check((vUsed[RG_VEND_DSC] or 0) == 6,
        "P2-3: Discounted AH vendor reagent (0.40g < 1.00g vendor) tracks usedRgQty=6 (got " .. tostring(vUsed[RG_VEND_DSC]) .. ")")
    end
    runSection11R()

    -- Cleanup Section 11
    ns.GetPlayerProfessions = origGetProfs
    ns.IsRecipeKnown = origIsKnown
    _G.MerchantMasterDB.top20RecipeScope = nil
    Top20.ClearAllSentiment(B_NOW)
    StockModel.SetManualGAK(S_BAIT_PRIME, nil, bEcon)
    for id, v in pairs(savedItems) do ns.ITEMS[id] = v end
    for id, v in pairs(savedCls) do ns.ITEM_CLASS[id] = v end
    for id, v in pairs(savedSell) do ns.ITEM_VENDOR_SELL[id] = v end
    for id, v in pairs(savedRec) do ns.RECIPES_BY_OUTPUT[id] = v end
    for id, v in pairs(savedVend) do ns.VENDOR_REAGENTS[id] = v end
end

print(string.format("Goblin Finance Top 20 suite: PASSED (%d assertions)", assertions))
