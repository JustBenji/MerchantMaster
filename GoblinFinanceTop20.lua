-- Goblin Finance Top 20 Opportunities & Actionable Sell Windows Engine (Pure ASCII Lua 5.1)
-- Strict live-spot pricing (qty > 0 & minBuyout > 0), two-stage Buy pipeline (fast Stage 1 filter
-- + <= 80 Stage 2 real-depth/craft/catalyst evaluation), and player-owned Sell Windows pipeline
-- with per-character bound exclusion, fair GAK cost basis, and zero HOLD clutter.
local _, ns = ...
ns = ns or {}

local M = {}
ns.GoblinFinanceTop20 = M

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local log10 = math.log10 or function(x) return math.log(x) / math.log(10) end
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local ipairs, pairs, pcall, next = ipairs, pairs, pcall, next
local tsort, tconcat = table.sort, table.concat

local CACHE_SLOTS = {}
local SELL_CACHE = {
    key = nil,
    sellRows = nil,
    sellMeta = nil,
}

local SCRATCH = {
    med = {},
    entryPool = {},
    entries = {},
    prices = {},
    late = {},
    early = {},
    invDaily = {},
    invDailyPool = {},
    invH24 = {},
    invH24Pool = {},
    invQty7 = {},
    invQty24 = {},
    invAsc = {},
    invLate = {},
    invEarly = {},
    invSeenDays = {},
    invStage1Dips = {},
    invStage1StrictCrafts = {},
    invStage1BoeCrafts = {},
    invStage1 = {},
    invCandPool = {},
    seenCount = {},
    seenIds = {},
    famSlots = {},
    famCapG = {},
    s1Cfg = {},
    rgIds = {},
    rgQtys = {},
    rgVends = {},
    rgHasDepth = {},
    rgSpP = {},
    rgStartIdx = {},
    rgBodyP = {},
    rgSpQ = {},
    rgSafeP = {},
    rgDepths = {},
    usedRgQty = {},
    depthOpts = { listedQty = 0, maxTipQty = 5, refHistC = nil },
    normOut = {},
    evalDef = {},
    sellDef = {},
    lastRgBait = { shielded = false, rgId = nil, skipQ = 0, blendedCostC = nil },
    recMetaOut = {},
}

local H = {}
H.sqrt = math.sqrt
H._r4CacheEpoch = 1
H.R4_CRAFT_OPTS = { requireListed = true, preferNonCd = true }
H.OWNED_CACHE = {}
H.REALM_COUNT_CACHE = {}
H.DEP8_CACHE = { fn = nil, map = {} }

---------------------------------------------------------------------------------------------------
-- 1. Safe Primitives, Helper Bridge & Formatters
---------------------------------------------------------------------------------------------------
local GFM = ns.GoblinFinanceModel and ns.GoblinFinanceModel._top20Helpers or {}

H.isSecret = GFM.isSecret
H.safeNum = GFM.safeNum
H.posInt = GFM.posInt
H.clamp = GFM.clamp

function H.roundClean(v, dec)
    local n = H.safeNum(v, nil)
    if not n then return 0.0 end
    local d = dec or 2
    local r = GFM.round(n, d)
    if r == 0 or abs(r) < (0.5 / (10 ^ d)) then return 0.0 end
    return r
end

function H.roundPrice(g)
    local n = H.safeNum(g, nil)
    if not n or n <= 0 then return 0.01 end
    return GFM.roundPrice(n)
end

function H.gfm()
    local mod = ns.GoblinFinanceModel
    if type(mod) == "table" and type(mod._top20Helpers) == "table" then
        return mod._top20Helpers
    end
    return nil
end

function H.nowSec(override, gfm)
    local ov = H.safeNum(override, nil)
    if ov and ov > 0 then return floor(ov) end
    if gfm and type(gfm.nowSec) == "function" then
        return gfm.nowSec(override)
    end
    if type(_G.GetServerTime) == "function" then
        local ok, t = pcall(_G.GetServerTime)
        local nt = ok and H.safeNum(t, nil) or nil
        if nt and nt > 0 then return floor(nt) end
    end
    if type(_G.time) == "function" then
        local ok, t = pcall(_G.time)
        local nt = ok and H.safeNum(t, nil) or nil
        if nt and nt > 0 then return floor(nt) end
    end
    if os and os.time then
        return floor(H.safeNum(os.time(), 1796572800) or 1796572800)
    end
    return 1796572800
end

function H.isPlaceholderEconKey(s)
    if type(s) ~= "string" or s == "" or H.isSecret(s) then return true end
    local lo = s:lower()
    return lo == "auto" or lo == "tsm_alt" or lo == "region"
end

function H.canonicalizeEconKey(ek)
    if H.isPlaceholderEconKey(ek) then return nil end
    local parsed = type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed) and ns.snapshotParsed or nil
    if parsed and parsed[ek] ~= nil then return ek end
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    local ahPrices = db and type(db.ahPrices) == "table" and not H.isSecret(db.ahPrices) and db.ahPrices or nil
    if ahPrices and ahPrices[ek] ~= nil then return ek end
    local want = ek:lower()
    if parsed then
        for k in pairs(parsed) do
            if type(k) == "string" and not H.isSecret(k) and k:lower() == want then return k end
        end
    end
    local raw = type(ns.snapshotRaw) == "table" and not H.isSecret(ns.snapshotRaw) and ns.snapshotRaw or nil
    if raw then
        for k in pairs(raw) do
            if type(k) == "string" and not H.isSecret(k) and k:lower() == want then return k end
        end
    end
    if ahPrices then
        for k in pairs(ahPrices) do
            if type(k) == "string" and not H.isSecret(k) and k:lower() == want then return k end
        end
    end
    return ek
end

function H.resolveEconKey(override, gfm)
    if gfm and type(gfm.resolveEconKey) == "function" then
        return gfm.resolveEconKey(override)
    end
    local req = override
    if H.isSecret(req) then
        req = nil
    elseif type(req) == "string" and H.isPlaceholderEconKey(req) then
        req = nil
    end
    if type(ns.ResolveEconKey) == "function" then
        local ok, ek = pcall(ns.ResolveEconKey, req)
        if ok and not H.isPlaceholderEconKey(ek) then
            return H.canonicalizeEconKey(ek)
        end
    end
    if type(req) == "string" and not H.isPlaceholderEconKey(req) then
        return H.canonicalizeEconKey(req)
    end
    if type(ns.CurrentEconomyInfo) == "function" then
        local ok, info = pcall(ns.CurrentEconomyInfo)
        if ok and type(info) == "table" and not H.isSecret(info) and not H.isPlaceholderEconKey(info.effectiveKey) then
            return H.canonicalizeEconKey(info.effectiveKey)
        end
    end
    if type(ns.DetectActiveEconomy) == "function" then
        local ok, ek = pcall(ns.DetectActiveEconomy)
        if ok and not H.isPlaceholderEconKey(ek) then
            return H.canonicalizeEconKey(ek)
        end
    end
    return H.canonicalizeEconKey("Normal-Horde") or "Normal-Horde"
end

function H.resolveRealmName(gfm)
    if gfm and type(gfm.resolveRealmName) == "function" then
        return gfm.resolveRealmName()
    end
    if type(_G.GetRealmName) == "function" then
        local ok, r = pcall(_G.GetRealmName)
        if ok and type(r) == "string" and r ~= "" and not H.isSecret(r) then return r end
    end
    return "Azeroth"
end

function H.resolveItemName(id, fallback, gfm)
    if gfm and type(gfm.resolveItemName) == "function" then
        local nm = gfm.resolveItemName(id, fallback)
        if type(nm) == "string" and nm ~= "" and not nm:match("^Item #%d+$") then
            return nm
        end
    end
    if type(fallback) == "string" and fallback ~= "" and not H.isSecret(fallback) then
        return fallback
    end
    local it = type(ns.ITEMS) == "table" and ns.ITEMS[id] or nil
    if type(it) == "table" and type(it.name) == "string" and it.name ~= "" then
        return it.name
    end
    if type(ns.ITEM_NAMES_BY_ID) == "table" and type(ns.ITEM_NAMES_BY_ID[id]) == "string" and ns.ITEM_NAMES_BY_ID[id] ~= "" then
        return ns.ITEM_NAMES_BY_ID[id]
    end
    if type(ns.BoECatalog) == "table" and type(ns.BoECatalog.GetItemIfLoaded) == "function" then
        local okB, bRec = pcall(ns.BoECatalog.GetItemIfLoaded, id)
        if okB and type(bRec) == "table" and type(bRec.name) == "string" and bRec.name ~= "" then
            return bRec.name
        end
    end
    return "Item #" .. tostring(id)
end

function H.resolveItemIcon(id, gfm)
    if gfm and type(gfm.resolveItemIcon) == "function" then
        return gfm.resolveItemIcon(id)
    end
    return ns.QUESTION_ICON or 134400
end

function H.resolveAhNet(econKey, gfm)
    if gfm and type(gfm.resolveAhNet) == "function" then
        local v = H.safeNum(gfm.resolveAhNet(econKey), nil)
        if v and v > 0 and v <= 1 then return v end
    end
    local ekLow = type(econKey) == "string" and econKey:lower() or ""
    if ekLow:find(":neutral", 1, true) or ekLow:find("-neutral", 1, true) or ekLow == "neutral" then
        return 0.85
    end
    if type(ns.GetDynamicAHCut) == "function" then
        local okC, cutV = pcall(ns.GetDynamicAHCut, econKey)
        local nCut = okC and H.safeNum(cutV, nil) or nil
        if nCut and nCut >= 0 and nCut < 1 then
            return 1.0 - nCut
        end
    end
    return (gfm and H.safeNum(gfm.AH_NET, nil)) or 0.95
end

function H.isNeutralEcon(econKey, ahNet, gfm)
    if gfm and type(gfm.isNeutralEcon) == "function" then
        return gfm.isNeutralEcon(econKey, ahNet) == true
    end
    local ekLow = type(econKey) == "string" and econKey:lower() or ""
    if ekLow:find(":neutral", 1, true) or ekLow:find("-neutral", 1, true) or ekLow == "neutral" then
        return true
    end
    local net = H.safeNum(ahNet, nil) or H.resolveAhNet(econKey, gfm)
    if net <= 0.86 then return true end
    if type(ns.IsNeutralAHActive) == "function" then
        local okN, isN = pcall(ns.IsNeutralAHActive, econKey)
        if okN and isN == true then return true end
    end
    return false
end

function H.isActiveEcon(econKey)
    local activeEcon = nil
    if type(ns.CurrentEconomyInfo) == "function" then
        local okE, info = pcall(ns.CurrentEconomyInfo)
        if okE and type(info) == "table" and not H.isSecret(info)
            and type(info.effectiveKey) == "string" and info.effectiveKey ~= "" then
            activeEcon = info.effectiveKey
        end
    end
    if not activeEcon and type(ns.DetectActiveEconomy) == "function" then
        local okD, ek = pcall(ns.DetectActiveEconomy)
        if okD and type(ek) == "string" and ek ~= "" and not H.isSecret(ek) then
            activeEcon = ek
        end
    end
    if not activeEcon or type(econKey) ~= "string" or econKey == "" then
        return true
    end
    return activeEcon == econKey or activeEcon:lower() == econKey:lower()
end

function H.calcFlipDepositG(vendorSellG, qty, isNeutral)
    local vSellC = max(0, floor(((H.safeNum(vendorSellG, 0) or 0) * 10000.0) + 0.5))
    local q = max(1, floor((H.safeNum(qty, 1) or 1) + 0.5))
    if type(ns.GetForeverAuctionDeposit) == "function" then
        local okD, depC = pcall(ns.GetForeverAuctionDeposit, vSellC, q, 8, isNeutral == true)
        local nDep = okD and H.safeNum(depC, nil) or nil
        if nDep and nDep > 0 then
            return nDep / 10000.0
        end
    end
    local mult = (isNeutral == true) and 1.00 or 0.20
    return max(0.01, floor(vSellC * q * mult) / 10000.0)
end

function H.shouldSuppressCraftFloor(cls, name, spotG, craftCostG)
    if not craftCostG or not spotG or craftCostG <= spotG or spotG >= 1.50 then
        return false
    end
    if cls == 1 then return true end
    local lowNm = tostring(name or ""):lower()
    if lowNm:find("rod", 1, true) or lowNm:find("bomb", 1, true)
        or lowNm:find("dynamite", 1, true) or lowNm:find("pouch", 1, true)
        or lowNm:find("bag", 1, true) then
        return true
    end
    return false
end

function H.resolveVendorSellG(id, gfm)
    if gfm and type(gfm.resolveVendorSellG) == "function" then
        return gfm.resolveVendorSellG(id) or 0
    end
    if type(ns.GetVendorSellPrice) == "function" then
        local okS, vs = pcall(ns.GetVendorSellPrice, id)
        local nvs = okS and H.safeNum(vs, nil) or nil
        if nvs and nvs > 0 then
            return H.roundClean(nvs / 10000.0, 4)
        end
    end
    local vSell = (type(ns.ITEM_VENDOR_SELL) == "table" and H.safeNum(ns.ITEM_VENDOR_SELL[id], nil))
        or (type(ns.ITEMS) == "table" and type(ns.ITEMS[id]) == "table" and H.safeNum(ns.ITEMS[id].sell, nil))
        or nil
    if vSell and vSell > 0 then
        return H.roundClean(vSell / 10000.0, 4)
    end
    return 0
end

function H.fmtCompactG(g)
    local n = H.roundClean(g, 4)
    if abs(n) < 0.005 then n = 0.0 end
    local av = abs(n)
    local sign = ""
    if n < 0 then sign = "-" end
    if av >= 1000000.0 then
        return format("%s%.1fMg", sign, av / 1000000.0)
    elseif av >= 1000.0 then
        return format("%s%.1fkg", sign, av / 1000.0)
    elseif av >= 10.0 then
        return format("%s%.0fg", sign, av)
    elseif av >= 1.0 then
        return format("%s%.1fg", sign, av)
    else
        return format("%s%.2fg", sign, av)
    end
end

M.FormatCompactGold = H.fmtCompactG

function H.fmtPriceG(g)
    local n = H.roundClean(g, 4)
    if abs(n) > 0 and abs(n) < 0.25 then
        return format("%.4fg", n)
    end
    return format("%.2fg", H.roundClean(n, 2))
end

function H.friendlyEventPrefix(eventId)
    if eventId == "tier1_launch" or eventId == "prime_raid_night" then
        return "RAID"
    elseif eventId == "weekly_reset" then
        return "RESET"
    elseif eventId == "darkmoon_faire" then
        return "DMF"
    elseif eventId == "winter_veil" then
        return "W.VEIL"
    end
    return "WKND"
end

function H.friendlyBuyEventPrefix(eventId)
    if eventId == "winter_veil" then
        return "VEIL"
    end
    return H.friendlyEventPrefix(eventId)
end

function H.medianOf(vals, count)
    local n = count
    if n == nil then
        n = type(vals) == "table" and #vals or 0
    end
    if n <= 0 then return nil end
    if n == 1 then return vals[1] end
    if n == 2 then
        local a, b = vals[1], vals[2]
        if a and b and a > 0 and b > 0 then
            if a > b then a, b = b, a end
            if b > a * 2.5 then return a end
        end
        return (vals[1] + vals[2]) * 0.5
    end
    local sorted = SCRATCH.med
    for i = 1, n do
        sorted[i] = vals[i]
    end
    local trim = n + 1
    while sorted[trim] ~= nil do
        sorted[trim] = nil
        trim = trim + 1
    end
    tsort(sorted)
    local mid = floor(n / 2)
    if (n % 2) == 1 then
        return sorted[mid + 1]
    end
    return (sorted[mid] + sorted[mid + 1]) * 0.5
end

function H.cmpDayDesc(a, b)
    if a.d ~= b.d then return a.d > b.d end
    return a.p < b.p
end

function H.hasNonCdRecipe(id, recipesByOut, cdIds)
    if not recipesByOut or id == 8170 then return false end
    if cdIds and cdIds[id] == true then return false end
    local entry = recipesByOut[id]
    if type(entry) ~= "table" then return false end
    local function isNonCd(r)
        if type(r) ~= "table" or r.isEnchant then return false end
        if type(r.reagents) ~= "table" or #r.reagents == 0 then return false end
        local cdSec = H.safeNum(r.cd, 0) or 0
        if cdSec > 0 then return false end
        if r.prof == "alchemy" and tostring(r.name or ""):find("Transmute:", 1, true) == 1 then
            return false
        end
        return true
    end
    if entry.reagents then
        return isNonCd(entry)
    end
    for i = 1, #entry do
        if isNonCd(entry[i]) then return true end
    end
    return false
end

function H.hasGuardFlag(guard, needle)
    if type(guard) ~= "table" or type(needle) ~= "string" then return false end
    if type(guard.flags) == "table" then
        for i = 1, #guard.flags do
            local fl = guard.flags[i]
            if type(fl) == "string" and (fl == needle or fl:find(needle, 1, true) ~= nil) then
                return true
            end
        end
    end
    if type(guard.primary) == "string" and (guard.primary == needle or guard.primary:find(needle, 1, true) ~= nil) then
        return true
    end
    return false
end

---------------------------------------------------------------------------------------------------
-- 1b. InvAlpha (OOS-Verified >=90% WR Dip Mean-Reversion + Craft Arbitrage Engine)
---------------------------------------------------------------------------------------------------
H.INVALPHA_CD_IDS = {
    [3577] = true,   -- Gold Bar
    [6037] = true,   -- Truesilver Bar
    [7068] = true,   -- Elemental Fire
    [7076] = true,   -- Essence of Earth
    [7078] = true,   -- Essence of Fire
    [7080] = true,   -- Essence of Water
    [7082] = true,   -- Essence of Air
    [12360] = true,  -- Arcanite Bar
    [12803] = true,  -- Living Essence
    [12808] = true,  -- Essence of Undeath
    [14342] = true,  -- Mooncloth
    [15409] = true,  -- Refined Deeprock Salt
    [15872] = true,  -- Arcanite Skeleton Key
    [251290] = true, -- Legionite Bar
}

function H.isInvAlphaCooldown(id, recipesByOut, cdIds)
    if H.INVALPHA_CD_IDS[id] == true then return true end
    if cdIds and cdIds[id] == true then return true end
    local entry = recipesByOut and recipesByOut[id] or nil
    if type(entry) ~= "table" then return false end
    local function recIsCd(r)
        if type(r) ~= "table" then return false end
        local cdSec = H.safeNum(r.cd, 0) or 0
        if cdSec > 0 then return true end
        local rnm = tostring(r.name or "")
        if rnm:find("Transmute:", 1, true) == 1 then return true end
        return false
    end
    if entry.reagents then
        return recIsCd(entry)
    end
    local hasAny = false
    for i = 1, #entry do
        if type(entry[i]) == "table" and not entry[i].isEnchant then
            hasAny = true
            if not recIsCd(entry[i]) then
                return false
            end
        end
    end
    return hasAny
end

function H.isInvAlphaWrit(id, it)
    if type(ns.WRIT_BY_ITEM_ID) == "table" and ns.WRIT_BY_ITEM_ID[id] ~= nil then
        return true
    end
    if id >= 264011 and id <= 264200 then
        local nm = (type(it) == "table" and type(it.name) == "string" and it.name)
            or (type(ns.ITEM_NAMES_BY_ID) == "table" and ns.ITEM_NAMES_BY_ID[id])
            or ""
        if (type(it) == "table" and it.sell == 1) or nm:find("Writ", 1, true) ~= nil then
            return true
        end
    end
    if type(it) == "table" and it.sell == 1 then
        local hasRec = (type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT[id] ~= nil)
        if not hasRec and type(it.name) == "string" and it.name:find("Writ", 1, true) ~= nil then
            return true
        end
    end
    return false
end

function H.resolveTrueVendorSellC(id, gfm)
    local baseC = 0
    if gfm and type(gfm.resolveVendorSellG) == "function" then
        local vg = H.safeNum(gfm.resolveVendorSellG(id), 0) or 0
        if vg > 0 then baseC = floor(vg * 10000.0 + 0.5) end
    end
    if baseC <= 0 and type(ns.GetVendorSellPrice) == "function" then
        local okS, vs = pcall(ns.GetVendorSellPrice, id)
        local nvs = okS and H.safeNum(vs, nil) or nil
        if nvs and nvs > 0 then baseC = floor(nvs + 0.5) end
    end
    if baseC <= 0 then
        local raw = (type(ns.ITEM_VENDOR_SELL) == "table" and H.safeNum(ns.ITEM_VENDOR_SELL[id], nil))
            or (type(ns.ITEMS) == "table" and type(ns.ITEMS[id]) == "table" and H.safeNum(ns.ITEMS[id].sell, nil))
            or nil
        if raw and raw > 0 then baseC = floor(raw + 0.5) end
    end

    local boeRec = nil
    local hasBoeSell = false
    local boeCat = ns.BoECatalog
    if type(boeCat) == "table" and type(boeCat.GetItemIfLoaded) == "function" then
        local okB, rec = pcall(boeCat.GetItemIfLoaded, id)
        if okB and type(rec) == "table" then
            boeRec = rec
            local sp = H.safeNum(rec.sellPrice, nil)
            if sp ~= nil and sp >= 0 then
                hasBoeSell = true
                local spC = floor(sp + 0.5)
                if spC > baseC then baseC = spC end
            end
        end
    end
    return baseC, hasBoeSell, boeRec
end

function H.calcDep8C(vendorSellC, isNeutral, isCommodity, batchQty)
    local vSellC = (type(vendorSellC) == "number" and vendorSellC > 0 and vendorSellC == vendorSellC) and floor(vendorSellC + 0.5) or 0
    local stackQ = 1
    if isCommodity == true then
        local bq = (type(batchQty) == "number" and batchQty == batchQty) and batchQty or 20
        stackQ = max(1, min(20, floor(bq + 0.5)))
    end
    local depFn = type(ns.GetForeverAuctionDeposit) == "function" and ns.GetForeverAuctionDeposit or nil
    local dc = H.DEP8_CACHE
    if dc.fn ~= depFn then
        dc.fn = depFn
        dc.map = {}
    end
    local dKey = vSellC * 64 + stackQ * 2 + (isNeutral == true and 1 or 0)
    local hit = dc.map[dKey]
    if hit ~= nil then
        return hit
    end
    local stackDepC = nil
    if depFn then
        local okD, depC = pcall(depFn, vSellC, stackQ, 8, isNeutral == true)
        local nDep = okD and H.safeNum(depC, nil) or nil
        if nDep and nDep > 0 then
            stackDepC = nDep
        end
    end
    if not stackDepC then
        local mult = (isNeutral == true) and 1.00 or 0.20
        stackDepC = max(100, floor(vSellC * stackQ * mult))
    end
    local res = stackDepC / stackQ
    dc.map[dKey] = res
    return res
end

function H.calcBatchDep8C(vendorSellC, qty, isNeutral, isCommodity)
    local q = max(1, floor((H.safeNum(qty, 1) or 1) + 0.5))
    if isCommodity ~= true then
        return q * H.calcDep8C(vendorSellC, isNeutral, false, 1)
    end
    local fullStacks = floor(q / 20)
    local rem = q - fullStacks * 20
    local tot = 0.0
    if fullStacks > 0 then
        tot = tot + fullStacks * (H.calcDep8C(vendorSellC, isNeutral, true, 20) * 20)
    end
    if rem > 0 then
        tot = tot + (H.calcDep8C(vendorSellC, isNeutral, true, rem) * rem)
    end
    return tot
end

function H.isItemTradeable(id, it)
    local staticSell = not (type(it) == "table" and it.bop == true)
    if type(ns.IsItemSellable) == "function" then
        local okS, canSell = pcall(ns.IsItemSellable, id, staticSell, false)
        if okS then
            return canSell ~= false
        end
    end
    if type(ns.ITEM_BOP) == "table" and ns.ITEM_BOP[id] == true then
        return false
    end
    return staticSell
end

function H.isAllowedInvAlphaItem(id, spotC, totalRealmItems, includeBoE, gfm)
    local cls, sub, quality, it = H.resolveClassMeta(id)
    local vSellC, hasBoeSell, boeRec = H.resolveTrueVendorSellC(id, gfm)
    local isBoeItem = (boeRec ~= nil) or (cls == 2) or (cls == 4)

    -- Always exclude Recipes (9) and Quest items (12)
    if cls == 9 or cls == 12 then
        return false, cls, sub, quality, vSellC, boeRec, isBoeItem
    end
    -- Always exclude BoP / untradeable
    if not H.isItemTradeable(id, it) then
        return false, cls, sub, quality, vSellC, boeRec, isBoeItem
    end
    -- Always exclude Writs
    if H.isInvAlphaWrit(id, it) then
        return false, cls, sub, quality, vSellC, boeRec, isBoeItem
    end
    -- Always exclude NPC-sold reagents when spot >= 90% of vendor buy price
    local staticVendC = (type(ns.VENDOR_REAGENTS) == "table" and type(ns.VENDOR_REAGENTS[id]) == "number" and ns.VENDOR_REAGENTS[id])
        or (type(it) == "table" and type(it.vendorPrice) == "number" and it.vendorPrice)
        or nil
    local vendBuyC = staticVendC
    if type(ns.GetVendorBuyPrice) == "function" then
        local okV, vb = pcall(ns.GetVendorBuyPrice, id, staticVendC, false)
        local nvb = okV and H.safeNum(vb, nil) or nil
        if nvb and nvb > 0 then vendBuyC = nvb end
    end
    if vendBuyC and vendBuyC > 0 and spotC >= vendBuyC * 0.90 then
        return false, cls, sub, quality, vSellC, boeRec, isBoeItem
    end

    -- Check BoE / Equipment policy
    if isBoeItem then
        if includeBoE ~= true then
            return false, cls, sub, quality, vSellC, boeRec, true
        end
        -- Full DB2 mode: BoE allowed ONLY when BoECatalog.sellPrice is loaded for true dep_8h!
        if not hasBoeSell then
            return false, cls, sub, quality, vSellC, boeRec, true
        end
        return true, cls, sub, quality, vSellC, boeRec, true
    end

    if cls == 15 then
        if sub == 0 or quality == 0 then
            return false, cls, sub, quality, vSellC, boeRec, false
        end
        return true, cls, sub, quality, vSellC, boeRec, false
    end
    if cls == 0 or cls == 1 or cls == 5 or cls == 6 or cls == 7 then
        return true, cls, sub, quality, vSellC, boeRec, false
    end
    if cls == nil then
        if (totalRealmItems or 0) >= 60 then
            return false, cls, sub, quality, vSellC, boeRec, false
        end
        return true, cls, sub, quality, vSellC, boeRec, false
    end
    return false, cls, sub, quality, vSellC, boeRec, false
end

function H.percentileSorted(arr, count, frac)
    if count <= 0 then return nil end
    if count == 1 then return arr[1] end
    local idx = 1.0 + frac * (count - 1)
    local lo = floor(idx)
    local hi = ceil(idx)
    if lo == hi then return arr[lo] end
    return arr[lo] + (arr[hi] - arr[lo]) * (idx - lo)
end

function H.cmpHourAsc(a, b)
    if a.h ~= b.h then return a.h < b.h end
    return a.p < b.p
end

function H.getRawSnapshot(econKey)
    if not econKey then return nil end
    local rawAll = type(ns.snapshotRaw) == "table" and not H.isSecret(ns.snapshotRaw) and ns.snapshotRaw or nil
    if not rawAll then return nil end
    local raw = rawAll[econKey]
    return (type(raw) == "table" and not H.isSecret(raw)) and raw or nil
end

function H.computeInvAlphaStats(id, econKey, spotC, spotQty, suppressed, velObsHours, dailyOnly, curDayOpt)
    local daily = SCRATCH.invDaily
    local dPool = SCRATCH.invDailyPool
    local seen = SCRATCH.invSeenDays
    for k in pairs(seen) do seen[k] = nil end
    local nDays = 0
    local curDay = H.safeNum(curDayOpt, nil)

    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotHist7d) == "function" then
        local okH, h7 = pcall(ns.Pricing.GetItemSnapshotHist7d, id, econKey)
        if okH and type(h7) == "table" and type(h7.prices) == "table" then
            if curDay == nil then
                local upd = H.safeNum(h7.updatedAt, nil)
                if upd and upd > 0 then curDay = floor(upd / 86400) end
            end
            for d, p in pairs(h7.prices) do
                local nd = (type(d) == "number" and d == d and d > 0) and d or H.safeNum(d, nil)
                local np = (type(p) == "number" and p == p and p > 0) and p or H.safeNum(p, nil)
                if nd and nd > 0 and np and np > 0 then
                    local fd = floor(nd)
                    if not seen[fd] then
                        seen[fd] = true
                        nDays = nDays + 1
                        local slot = dPool[nDays]
                        if not slot then
                            slot = { d = 0, p = 0 }
                            dPool[nDays] = slot
                        end
                        slot.d = fd
                        slot.p = np
                        daily[nDays] = slot
                    end
                end
            end
        end
    end

    if (suppressed or nDays < 7) and ns.MarketScan and type(ns.MarketScan.ReadDaily) == "function" then
        local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
        local ahDaily = db and type(db.ahDaily) == "table" and not H.isSecret(db.ahDaily) and db.ahDaily or nil
        local dailyBank = (ahDaily and econKey and type(ahDaily[econKey]) == "table" and not H.isSecret(ahDaily[econKey])) and ahDaily[econKey] or nil
        local dailyRaw = dailyBank and (dailyBank[id] or dailyBank[tostring(id)]) or nil
        if dailyRaw ~= nil and not H.isSecret(dailyRaw) then
            local okD, dList = pcall(ns.MarketScan.ReadDaily, dailyRaw)
            if okD and type(dList) == "table" and #dList > 0 then
                for i = 1, #dList do
                    local b = dList[i]
                    if type(b) == "table" then
                        local nd = H.safeNum(b.d or b.day, nil)
                        local np = H.safeNum(b.lastP or b.price or b.obsP or b.minP or b.avg or b.last or b.min, nil)
                        if nd and nd > 0 and np and np > 0 then
                            local fd = floor(nd)
                            if not seen[fd] then
                                seen[fd] = true
                                nDays = nDays + 1
                                local slot = dPool[nDays]
                                if not slot then
                                    slot = { d = 0, p = 0 }
                                    dPool[nDays] = slot
                                end
                                slot.d = fd
                                slot.p = np
                                daily[nDays] = slot
                            end
                        end
                    end
                end
            end
        end
    end

    local trimD = nDays + 1
    while daily[trimD] ~= nil do
        daily[trimD] = nil
        trimD = trimD + 1
    end
    if nDays > 1 then
        tsort(daily, H.cmpDayDesc)
    end

    local take = min(7, nDays)
    local med7dC, p25_7dC, p75_7dC, med72hC, slope7d, iqrCv = nil, nil, nil, nil, nil, nil
    local dipMed72hC, dipMed7dC, dipP75_7dC = nil, nil, nil
    local priorStart = 1
    if nDays >= 2 and ((curDay ~= nil and daily[1].d >= curDay) or (curDay == nil and nDays >= 8)) then
        priorStart = 2
    end
    local nPriorDays = max(0, nDays - priorStart + 1)

    if take >= 1 then
        -- Current-inclusive daily[1..take] for med7dC, iqrCv, slope7d (instant Day-0 crash awareness)
        local asc = SCRATCH.invAsc
        for i = 1, take do
            asc[i] = daily[i].p
        end
        local trimA = take + 1
        while asc[trimA] ~= nil do
            asc[trimA] = nil
            trimA = trimA + 1
        end
        if take > 1 then tsort(asc) end
        med7dC = H.percentileSorted(asc, take, 0.50)
        p25_7dC = H.percentileSorted(asc, take, 0.25)
        p75_7dC = H.percentileSorted(asc, take, 0.75)

        if med7dC and med7dC > 0 and p25_7dC and p75_7dC and take >= 2 then
            iqrCv = max(0.0, (p75_7dC - p25_7dC) / med7dC)
        else
            iqrCv = 0.0
        end

        local n72 = min(3, nDays)
        local lateBuf = SCRATCH.invLate
        for i = 1, n72 do
            lateBuf[i] = daily[i].p
        end
        med72hC = H.medianOf(lateBuf, n72)

        if take >= 4 then
            local mid = floor(take / 2)
            for i = 1, mid do
                lateBuf[i] = daily[i].p
            end
            local earlyBuf = SCRATCH.invEarly
            local earlyN = 0
            for i = mid + 1, take do
                earlyN = earlyN + 1
                earlyBuf[earlyN] = daily[i].p
            end
            local medLate = H.medianOf(lateBuf, mid)
            local medEarly = H.medianOf(earlyBuf, earlyN)
            if medLate and medEarly and medEarly > 0 then
                slope7d = (medLate - medEarly) / medEarly
            end
        end

        -- Scoped prior-completed daily[2..8] strictly for Dip anchor (zero spot self-contamination)
        local pTake = min(7, nPriorDays)
        if pTake >= 1 then
            for i = 1, pTake do
                asc[i] = daily[priorStart + i - 1].p
            end
            local trimP = pTake + 1
            while asc[trimP] ~= nil do
                asc[trimP] = nil
                trimP = trimP + 1
            end
            if pTake > 1 then tsort(asc) end
            dipMed7dC = H.percentileSorted(asc, pTake, 0.50)
            dipP75_7dC = H.percentileSorted(asc, pTake, 0.75)
            local pn72 = min(3, pTake)
            for i = 1, pn72 do
                lateBuf[i] = daily[priorStart + i - 1].p
            end
            dipMed72hC = H.medianOf(lateBuf, pn72)
        end
    end

    -- Pure item-level history coverage (NEVER inflated by economy-wide velObsHours!)
    local histHours7d = nDays * 24
    local stats = {
        nDays = nDays,
        nPriorDays = nPriorDays,
        curDay = curDay,
        histHours7d = histHours7d,
        h24Count = nil,
        med7dC = med7dC,
        p25_7dC = p25_7dC,
        p75_7dC = p75_7dC,
        med72hC = med72hC,
        dipMed72hC = dipMed72hC or med72hC,
        dipMed7dC = dipMed7dC or med7dC,
        dipP75_7dC = dipP75_7dC or p75_7dC,
        med24hC = nil,
        slope7d = slope7d,
        slope72h = slope7d,
        iqrCv = iqrCv,
        cv7d = iqrCv,
        qtyRatio = 1.0,
        qr24 = nil,
        _hqLoaded = false,
    }
    if not dailyOnly then
        H.hydrateInvAlphaHourlyAndQty(id, econKey, spotQty, suppressed, stats)
    end
    return stats
end

function H.hydrateInvAlphaHourlyAndQty(id, econKey, spotQty, suppressed, stats)
    if not stats or (stats._hqLoaded and stats._hqSpotQty == spotQty) then return stats end
    stats._hqLoaded = true
    stats._hqSpotQty = spotQty

    local getH24 = (not suppressed and ns.Pricing and type(ns.Pricing.GetItemSnapshotHist24) == "function") and ns.Pricing.GetItemSnapshotHist24 or nil
    local getQ7 = (not suppressed and ns.Pricing and type(ns.Pricing.GetItemSnapshotQty7d) == "function") and ns.Pricing.GetItemSnapshotQty7d or nil
    local getQ24 = (not suppressed and ns.Pricing and type(ns.Pricing.GetItemSnapshotQty24) == "function") and ns.Pricing.GetItemSnapshotQty24 or nil
    local curDay = H.safeNum(stats.curDay, nil)

    local raw = (not suppressed) and H.getRawSnapshot(econKey) or nil
    local h24Cache = nil
    if raw then
        if raw._r4H24Epoch ~= H._r4CacheEpoch or raw._r4H24Fn ~= getH24 or raw._r4Q7Fn ~= getQ7 or raw._r4Q24Fn ~= getQ24 or raw._r4H24Day ~= curDay then
            raw._r4H24Cache = {}
            raw._r4H24Epoch = H._r4CacheEpoch
            raw._r4H24Fn = getH24
            raw._r4Q7Fn = getQ7
            raw._r4Q24Fn = getQ24
            raw._r4H24Day = curDay
        end
        h24Cache = raw._r4H24Cache
    end

    local cached = h24Cache and h24Cache[id] or nil
    if cached ~= nil then
        stats.med24hC = cached.med24hC
        stats.h24Count = cached.h24Count
        stats.slope72h = (cached.slope72h ~= nil) and cached.slope72h or stats.slope7d
        stats.h24Spread = cached.h24Spread or 0.0
        stats.q24Churn = cached.q24Churn or 1.0
        stats.uc24 = cached.uc24
        stats.ucValid = cached.ucValid or 0
        if cached.medQ7 and cached.medQ7 > 0 and spotQty and spotQty > 0 then
            stats.qtyRatio = spotQty / cached.medQ7
        else
            stats.qtyRatio = 1.0
        end
        if cached.medQ24 and cached.medQ24 > 0 and spotQty and spotQty > 0 then
            stats.qr24 = spotQty / cached.medQ24
        else
            stats.qr24 = nil
        end
        return stats
    end

    -- HIST24 (24 hourly bars) for med_24h, h24Count, slope_72h, h24Spread & causal uc24
    local med24hC, slope72h, h24Count = nil, nil, nil
    local h24Spread, uc24, ucValid = 0.0, nil, 0
    if getH24 then
        local ok24, h24 = pcall(getH24, id, econKey)
        if ok24 and type(h24) == "table" and type(h24.prices) == "table" then
            local hrs = SCRATCH.invH24
            local hPool = SCRATCH.invH24Pool
            local nH = 0
            local h24MinP, h24MaxP = nil, nil
            for h, p in pairs(h24.prices) do
                local nh = (type(h) == "number" and h == h and h > 0) and h or H.safeNum(h, nil)
                local np = (type(p) == "number" and p == p and p > 0) and p or H.safeNum(p, nil)
                if nh and nh > 0 and np and np > 0 then
                    nH = nH + 1
                    local slot = hPool[nH]
                    if not slot then
                        slot = { h = 0, p = 0 }
                        hPool[nH] = slot
                    end
                    slot.h = floor(nh)
                    slot.p = np
                    hrs[nH] = slot
                    if not h24MinP or np < h24MinP then h24MinP = np end
                    if not h24MaxP or np > h24MaxP then h24MaxP = np end
                end
            end
            h24Count = nH
            if h24MinP and h24MinP > 0 and h24MaxP then
                h24Spread = (h24MaxP - h24MinP) / h24MinP
            end
            local trimH = nH + 1
            while hrs[trimH] ~= nil do
                hrs[trimH] = nil
                trimH = trimH + 1
            end
            if nH >= 1 then
                if nH > 1 then tsort(hrs, H.cmpHourAsc) end
                local lateBuf = SCRATCH.invLate
                for i = 1, nH do lateBuf[i] = hrs[i].p end
                med24hC = H.medianOf(lateBuf, nH)
                if nH >= 4 then
                    local mid = floor(nH / 2)
                    local earlyBuf = SCRATCH.invEarly
                    for i = 1, mid do earlyBuf[i] = hrs[i].p end
                    local lateN = 0
                    for i = mid + 1, nH do
                        lateN = lateN + 1
                        lateBuf[lateN] = hrs[i].p
                    end
                    local medEarly = H.medianOf(earlyBuf, mid)
                    local medLate = H.medianOf(lateBuf, lateN)
                    if medEarly and medLate and medEarly > 0 then
                        slope72h = (medLate - medEarly) / medEarly
                    end
                end
                local md = ns.MarketDefense
                if md and type(md.ComputeUndercutFreq24h) == "function" then
                    local uVal, uCnt = md.ComputeUndercutFreq24h(h24, nil)
                    ucValid = uCnt or 0
                    if ucValid >= 4 then uc24 = uVal end
                elseif nH >= 5 then
                    local drops, valid = 0, 0
                    for i = 2, nH do
                        if hrs[i].h == hrs[i - 1].h + 1 then
                            valid = valid + 1
                            if hrs[i].p < hrs[i - 1].p then drops = drops + 1 end
                        end
                    end
                    ucValid = valid
                    if valid >= 4 then uc24 = drops / valid end
                end
            end
        end
    end
    stats.med24hC = med24hC
    stats.h24Count = h24Count
    stats.h24Spread = h24Spread
    stats.uc24 = uc24
    stats.ucValid = ucValid
    if slope72h ~= nil then
        stats.slope72h = slope72h
    else
        stats.slope72h = stats.slope7d
    end

    -- Scoped QTY7D (prior completed days d < curDay when available so today's supply surge never dilutes qtyRatio)
    local qtyRatio = 1.0
    local medQ7 = nil
    if getQ7 then
        local okQ, q7 = pcall(getQ7, id, econKey)
        if okQ and type(q7) == "table" and type(q7.prices) == "table" then
            local qCurDay = curDay
            if qCurDay == nil then
                local upd = H.safeNum(q7.updatedAt, nil)
                if upd and upd > 0 then qCurDay = floor(upd / 86400) end
            end
            local qb = SCRATCH.invQty7
            local nPriorQ = 0
            if qCurDay ~= nil then
                for d, qv in pairs(q7.prices) do
                    local nd = (type(d) == "number" and d == d and d > 0) and floor(d) or H.safeNum(d, nil)
                    local nqv = (type(qv) == "number" and qv == qv and qv > 0) and qv or H.safeNum(qv, nil)
                    if nqv and nqv > 0 and (nd == nil or floor(nd) < qCurDay) then
                        nPriorQ = nPriorQ + 1
                        qb[nPriorQ] = nqv
                    end
                end
            end
            local nQ = nPriorQ
            if nQ == 0 then
                for _, qv in pairs(q7.prices) do
                    local nqv = (type(qv) == "number" and qv == qv and qv > 0) and qv or H.safeNum(qv, nil)
                    if nqv and nqv > 0 then
                        nQ = nQ + 1
                        qb[nQ] = nqv
                    end
                end
            end
            if nQ >= 1 then
                medQ7 = H.medianOf(qb, nQ)
                if medQ7 and medQ7 > 0 and spotQty and spotQty > 0 then
                    qtyRatio = spotQty / medQ7
                end
            end
        end
    end
    stats.qtyRatio = qtyRatio

    -- Optional QTY24 for DrainR18 live Dip (qr24) and wash-cancel churn (q24Churn = max/min)
    local qr24 = nil
    local medQ24 = nil
    local q24Churn = 1.0
    if getQ24 then
        local okQ24, q24 = pcall(getQ24, id, econKey)
        if okQ24 and type(q24) == "table" and type(q24.prices) == "table" then
            local qb24 = SCRATCH.invQty24
            local nQ24 = 0
            local q24Min, q24Max = nil, nil
            for _, qv in pairs(q24.prices) do
                local nqv = (type(qv) == "number" and qv == qv and qv > 0) and qv or H.safeNum(qv, nil)
                if nqv and nqv > 0 then
                    nQ24 = nQ24 + 1
                    qb24[nQ24] = nqv
                    if not q24Min or nqv < q24Min then q24Min = nqv end
                    if not q24Max or nqv > q24Max then q24Max = nqv end
                end
            end
            if q24Min and q24Min > 0 and q24Max then
                q24Churn = q24Max / q24Min
            end
            if nQ24 >= 1 then
                medQ24 = H.medianOf(qb24, nQ24)
                if medQ24 and medQ24 > 0 and spotQty and spotQty > 0 then
                    qr24 = spotQty / medQ24
                end
            end
        end
    end
    stats.qr24 = qr24
    stats.q24Churn = q24Churn

    if h24Cache then
        h24Cache[id] = {
            med24hC = med24hC,
            h24Count = h24Count,
            slope72h = slope72h,
            medQ7 = medQ7,
            medQ24 = medQ24,
            h24Spread = h24Spread,
            q24Churn = q24Churn,
            uc24 = uc24,
            ucValid = ucValid,
        }
    end
    return stats
end

function H.invGradeRank(grade)
    if grade == "A+" then return 3
    elseif grade == "A" then return 2
    elseif grade == "B" then return 1
    end
    return 0
end

function H.invOddsPct(grade, kind)
    if kind == "Dip" then
        if grade == "A+" then return 78 end
        return 0
    end
    if grade == "A+" then return 88
    elseif grade == "A" then return 84
    elseif grade == "B" then return 80
    end
    return 0
end

function H.readDepthFast(id, econKey, suppressed)
    if suppressed then return nil end
    local getDepthFn = (ns.Pricing and type(ns.Pricing.GetItemSnapshotDepth) == "function") and ns.Pricing.GetItemSnapshotDepth or nil
    local raw = H.getRawSnapshot(econKey)
    local noDepth = nil
    if raw then
        if raw._r4DepthEpoch ~= H._r4CacheEpoch or raw._r4DepthFn ~= getDepthFn then
            raw._r4NoDepth = {}
            raw._r4DepthEpoch = H._r4CacheEpoch
            raw._r4DepthFn = getDepthFn
        end
        noDepth = raw._r4NoDepth
        if noDepth[id] then return nil end
        local dCache = type(raw.depthDecoded) == "table" and raw.depthDecoded or nil
        if dCache and dCache[id] ~= nil then
            local d = dCache[id]
            return (type(d) == "table" and #d > 0) and d or nil
        end
    end
    if getDepthFn then
        local okD, depth = pcall(getDepthFn, id, econKey, true)
        if okD and type(depth) == "table" and #depth > 0 then
            return depth
        end
        if noDepth then noDepth[id] = true end
    end
    return nil
end

-- Zero-alloc dust-strip / lowball body-floor detector delegating to ns.MarketDefense.EvalDepthBodyFloor.
function H.resolveDepthBodyStart(depth, listedQty, refHistC, needFullBody)
    if type(depth) ~= "table" or #depth == 0 then
        return 1, nil, 0, false, nil, false
    end
    local r1 = depth[1]
    local p1 = (type(r1) == "table") and (r1.price or r1[1]) or nil
    if #depth < 2 then
        return 1, p1, 0, false, p1, false
    end
    if not needFullBody then
        local r2 = depth[2]
        local q1 = (type(r1) == "table") and (r1.qty or r1[2]) or nil
        local p2 = (type(r2) == "table") and (r2.price or r2[1]) or nil
        local q2 = (type(r2) == "table") and (r2.qty or r2[2]) or nil
        if p1 and p1 > 0 and q1 and q1 > 0 and p2 and p2 > 0 and q2 and q2 > 0
            and (q1 > 5 or p1 > p2 * 0.80) then
            return 1, p1, 0, false, p1, false
        end
    end
    local md = ns.MarketDefense
    if md and type(md.EvalDepthBodyFloor) == "function" then
        local opts = SCRATCH.depthOpts
        opts.listedQty = H.safeNum(listedQty, 0) or 0
        opts.maxTipQty = 5
        opts.refHistC = (refHistC and refHistC > 0) and refHistC or nil
        local bodyFloor, _, isLowball, _, rStart, skippedQ = md.EvalDepthBodyFloor(depth, nil, opts)
        local sIdx = (rStart and rStart >= 1 and rStart <= #depth) and rStart or 1
        local bodyP = (type(depth[sIdx]) == "table" and (depth[sIdx].price or depth[sIdx][1])) or bodyFloor or p1
        return sIdx, bodyP, skippedQ or 0, (sIdx > 1), bodyFloor or bodyP, (isLowball == true)
    end
    local n = #depth
    local visQty = 0
    for i = 1, n do visQty = visQty + (depth[i].qty or 0) end
    local maxSkip = min(5, max(2, floor(0.05 * max(visQty, listedQty or 0))))
    local startIdx, skippedQ = 1, 0
    while startIdx < n do
        local rCur, rNxt = depth[startIdx], depth[startIdx + 1]
        local pCur, qCur = rCur.price or 0, rCur.qty or 0
        local pNxt, qNxt = rNxt.price or 0, rNxt.qty or 0
        if pCur <= 0 or pNxt <= 0 then break end
        if (skippedQ + qCur) > maxSkip then break end
        if pCur > pNxt * 0.80 then break end
        if qNxt < 2 and (startIdx + 1) >= n then break end
        if refHistC and refHistC > 0 and pNxt > refHistC * 1.35 and pCur >= refHistC * 0.70 then break end
        skippedQ = skippedQ + qCur
        startIdx = startIdx + 1
    end
    local bp = depth[startIdx].price
    return startIdx, bp, skippedQ, (startIdx > 1), bp, (startIdx > 1)
end

-- Live-scan vs snapshot depth sync (mk-16): never mix stale snapshot depth with a newer live scan.
function H.readLiveOrSnapshotDepth(id, econKey, suppressed, liveBank, snapUpdatedAt)
    if type(liveBank) == "table" and next(liveBank) ~= nil then
        local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource()) or "auto"
        if priceMode ~= "snapshot" then
            local lrec = liveBank[id] or liveBank[tostring(id)]
            if type(lrec) == "table" and not H.isSecret(lrec) and lrec.absent ~= true then
                local lts = H.safeNum(lrec.at or lrec.timestamp or lrec.updatedAt or liveBank._scannedAt, 0) or 0
                local sts = H.safeNum(snapUpdatedAt, 0) or 0
                if priceMode == "live_ah" or (lts > 0 and sts > 0 and lts > sts) then
                    if type(ns.GetSavedItemLots) == "function" then
                        local okL, lots, lotAt = pcall(ns.GetSavedItemLots, id, econKey)
                        local lotTs = H.safeNum(lotAt, 0) or 0
                        if okL and type(lots) == "table" and #lots >= 1 and (lotTs <= 0 or lts <= 0 or lotTs >= lts) then
                            return lots, true
                        end
                    end
                    return nil, true
                end
            end
        end
    end
    return H.readDepthFast(id, econKey, suppressed), false
end

function H.trimQtyByDepthVwap(id, econKey, maxQty, maxMult, suppressed, startIdxOpt, depthOpt, usedOffsetOpt)
    if maxQty < 1 then return 0, nil end
    local depth = depthOpt or H.readDepthFast(id, econKey, suppressed)
    if not depth then
        return maxQty, nil
    end
    local nDepth = #depth
    local sIdx = (startIdxOpt and startIdxOpt >= 1 and startIdxOpt <= nDepth) and startIdxOpt or 1
    local usedOff = (usedOffsetOpt and usedOffsetOpt > 0) and floor(usedOffsetOpt + 0.5) or 0
    local firstRung = depth[sIdx]
    local minP = type(firstRung) == "table" and (firstRung.price or firstRung[1]) or nil
    if type(minP) ~= "number" or minP <= 0 or minP ~= minP then
        return maxQty, nil
    end
    local r1Q = firstRung.qty or firstRung[2]
    if usedOff == 0 and type(r1Q) == "number" and r1Q >= maxQty and r1Q == r1Q then
        return maxQty, minP
    end
    local maxVwap = minP * (maxMult or 1.05)
    local okQ = 0
    local rem = maxQty
    local tot = 0.0
    for j = sIdx, nDepth do
        local rung = depth[j]
        if type(rung) == "table" then
            local p = rung.price or rung[1]
            local rqRaw = rung.qty or rung[2]
            if type(p) == "number" and p > 0 and p == p and type(rqRaw) == "number" and rqRaw > 0 and rqRaw == rqRaw then
                local rq = floor(rqRaw + 0.5)
                if usedOff > 0 then
                    if rq <= usedOff then
                        usedOff = usedOff - rq
                        rq = 0
                    else
                        rq = rq - usedOff
                        usedOff = 0
                    end
                end
                if rq > 0 then
                    local take = min(rem, rq)
                    if p <= maxVwap then
                        tot = tot + p * take
                        okQ = okQ + take
                        rem = rem - take
                    else
                        local slack = maxVwap * okQ - tot
                        local k = 0
                        if slack >= 0 then
                            k = floor(slack / (p - maxVwap))
                            if k > take then k = take end
                            while k > 0 and (tot + k * p) > (maxVwap * (okQ + k)) do
                                k = k - 1
                            end
                        end
                        okQ = okQ + k
                        tot = tot + k * p
                        break
                    end
                    if rem <= 0 then break end
                end
            end
        end
    end
    return okQ, (okQ > 0 and (tot / okQ) or nil)
end

-- Shared non-CD recipe selector matching exact recipeIdx / (recipeName + recipeProf) for multi-recipe outputs
function H.pickCraftRecipe(entry, craftOrIa)
    if type(entry) ~= "table" then return nil end
    if entry.reagents then
        local cdSec = H.safeNum(entry.cd, 0) or 0
        local rnm = tostring(entry.name or "")
        if not entry.isEnchant and type(entry.reagents) == "table" and #entry.reagents > 0 and cdSec <= 0 and rnm:find("Transmute:", 1, true) ~= 1 then
            return entry
        end
        return nil
    end
    local wantIdx = (type(craftOrIa) == "table") and craftOrIa.recipeIdx or nil
    local wantProf = (type(craftOrIa) == "table" and type(craftOrIa.recipeProf) == "string") and craftOrIa.recipeProf:lower() or nil
    local wantName = (type(craftOrIa) == "table" and type(craftOrIa.recipeName) == "string") and craftOrIa.recipeName or nil
    local bestRec, bestScore = nil, -1
    for i = 1, #entry do
        local r = entry[i]
        if type(r) == "table" and not r.isEnchant and type(r.reagents) == "table" and #r.reagents > 0 then
            local cdSec = H.safeNum(r.cd, 0) or 0
            local rnm = tostring(r.name or "")
            if cdSec <= 0 and rnm:find("Transmute:", 1, true) ~= 1 then
                local sc = 0
                if wantIdx ~= nil and (r.idx == wantIdx or i == wantIdx) then
                    return r
                end
                local rProf = type(r.prof) == "string" and r.prof:lower() or nil
                if wantName and rnm == wantName and wantProf and rProf == wantProf then
                    sc = 3
                elseif wantProf and rProf == wantProf then
                    sc = 2
                elseif wantName and rnm == wantName then
                    sc = 1
                end
                if sc > bestScore then
                    bestScore = sc
                    bestRec = r
                end
            end
        end
    end
    return bestRec
end

-- Locked C2_Vwap101_110 + Depth BodyFloor wick shield + vendor backstop + blended VWAP + depth==nil clamp + sequential usedRgQty.
-- Returns: cappedQty, depthUnitCostC, fullDepthCovered, domRgId, blendedUnitCostC
function H.clampCraftQtyByReagentDepth(id, econKey, maxQty, recipesByOut, craft, suppressed, maxMultOpt, liveBankOpt, snapUpdatedAtOpt, usedRgQtyOpt)
    local baitInfo = SCRATCH.lastRgBait
    baitInfo.shielded = false
    baitInfo.rgId = nil
    baitInfo.skipQ = 0
    baitInfo.blendedCostC = nil
    if maxQty < 1 or suppressed or not recipesByOut then return maxQty, nil, false, nil, nil end
    local entry = recipesByOut[id]
    if type(entry) ~= "table" then return maxQty, nil, false, nil, nil end
    local rec = H.pickCraftRecipe(entry, craft)
    if not rec or type(rec.reagents) ~= "table" then return maxQty, nil, false, nil, nil end
    local isMultiScoped = (not entry.reagents) and (#entry > 1) and type(craft) == "table"
        and (craft.recipeIdx ~= nil or craft.recipeProf ~= nil)
    local yields = max(1, H.safeNum(rec.yield or rec.yieldMin or rec.numMade, 1) or 1)
    local vendTbl = type(ns.VENDOR_REAGENTS) == "table" and ns.VENDOR_REAGENTS or nil
    local getVbp = type(ns.GetVendorBuyPrice) == "function" and ns.GetVendorBuyPrice or nil
    local parsed = (econKey and type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed))
        and ns.snapshotParsed[econKey] or nil
    local parsedItems = (type(parsed) == "table" and type(parsed.items) == "table") and parsed.items or nil
    local maxMult = maxMultOpt or 1.10
    local getDepthFn = (ns.Pricing and type(ns.Pricing.GetItemSnapshotDepth) == "function") and ns.Pricing.GetItemSnapshotDepth or nil
    local raw = H.getRawSnapshot(econKey)
    local liveScanAt = (type(liveBankOpt) == "table" and H.safeNum(liveBankOpt._scannedAt, 0)) or 0
    local hasUsedMap = (type(usedRgQtyOpt) == "table" and next(usedRgQtyOpt) ~= nil)
    local clampCache, clampKey = nil, nil
    if raw and maxQty <= 255 and (not hasUsedMap) and (not isMultiScoped) then
        if raw._r4ClampEpoch ~= H._r4CacheEpoch or raw._r4ClampMult ~= maxMult or raw._r4ClampFn ~= getDepthFn
            or raw._r4ClampVbpFn ~= getVbp or raw._r4ClampLiveAt ~= liveScanAt then
            raw._r4ClampCache = {}
            raw._r4ClampEpoch = H._r4CacheEpoch
            raw._r4ClampMult = maxMult
            raw._r4ClampFn = getDepthFn
            raw._r4ClampVbpFn = getVbp
            raw._r4ClampLiveAt = liveScanAt
        end
        clampCache = raw._r4ClampCache
        clampKey = id * 256 + maxQty
        local cHit = clampCache[clampKey]
        if cHit ~= nil then
            baitInfo.shielded = (cHit[6] == true)
            baitInfo.rgId = cHit[7]
            baitInfo.skipQ = cHit[8] or 0
            baitInfo.blendedCostC = cHit[5]
            return cHit[1], cHit[2], cHit[3], cHit[4], cHit[5]
        end
    end
    local rgVendCache, rgOkCache, rgBodyStartCache, rgBodyPCache, rgBodySkipCache = nil, nil, nil, nil, nil
    if raw then
        if raw._r4RgEpoch ~= H._r4CacheEpoch or raw._r4RgVbpFn ~= getVbp or raw._r4RgMult ~= maxMult or raw._r4RgLiveAt ~= liveScanAt then
            raw._r4RgVend = {}
            raw._r4RgOkAllQ = {}
            raw._r4RgBodyStart = {}
            raw._r4RgBodyP = {}
            raw._r4RgBodySkip = {}
            raw._r4RgEpoch = H._r4CacheEpoch
            raw._r4RgVbpFn = getVbp
            raw._r4RgMult = maxMult
            raw._r4RgLiveAt = liveScanAt
        end
        rgVendCache = raw._r4RgVend
        rgOkCache = raw._r4RgOkAllQ
        rgBodyStartCache = raw._r4RgBodyStart
        rgBodyPCache = raw._r4RgBodyP
        rgBodySkipCache = raw._r4RgBodySkip
    end

    local capped = maxQty
    local fullDepthCovered = true
    local hasNonNpc = false
    local rgIds = SCRATCH.rgIds
    local rgQtys = SCRATCH.rgQtys
    local rgVends = SCRATCH.rgVends
    local rgHasDepth = SCRATCH.rgHasDepth
    local rgSpP = SCRATCH.rgSpP
    local rgStartIdx = SCRATCH.rgStartIdx
    local rgBodyP = SCRATCH.rgBodyP
    local rgSpQ = SCRATCH.rgSpQ
    local rgSafeP = SCRATCH.rgSafeP
    local rgDepths = SCRATCH.rgDepths
    local nRg = 0

    -- Pass 1: EvalDepthBodyFloor dust-strip + 50% qualifying DEPTH clamp + vendor backstop + depth==nil clamp
    for i = 1, #rec.reagents do
        local rg = rec.reagents[i]
        if type(rg) == "table" then
            local rgID = rg.itemID or rg.id or rg[1]
            if type(rgID) ~= "number" or rgID <= 0 or rgID ~= floor(rgID) then rgID = H.posInt(rgID) end
            local reqQty = rg.qty or rg.count or rg[2] or 1
            if type(reqQty) ~= "number" or reqQty <= 0 then reqQty = H.safeNum(reqQty, 1) or 1 end
            if rgID and reqQty > 0 then
                local vendC = rgVendCache and rgVendCache[rgID] or nil
                if vendC == nil then
                    local staticVendC = (vendTbl and type(vendTbl[rgID]) == "number" and vendTbl[rgID] > 0) and vendTbl[rgID] or 0
                    vendC = staticVendC
                    if getVbp then
                        local okV, vb = pcall(getVbp, rgID, (staticVendC > 0) and staticVendC or nil, false)
                        if okV and type(vb) == "number" and vb > 0 and vb == vb then vendC = vb end
                    end
                    if rgVendCache then rgVendCache[rgID] = vendC end
                end
                local depth, isLiveDepth = H.readLiveOrSnapshotDepth(rgID, econKey, suppressed, liveBankOpt, snapUpdatedAtOpt)
                local spRec = parsedItems and parsedItems[rgID] or nil
                local spP = (type(spRec) == "table" and type(spRec.minBuyout) == "number" and spRec.minBuyout > 0) and spRec.minBuyout or nil
                local spQ = (type(spRec) == "table" and type(spRec.qty) == "number") and spRec.qty or nil
                if isLiveDepth and type(liveBankOpt) == "table" then
                    local lrec = liveBankOpt[rgID] or liveBankOpt[tostring(rgID)]
                    if type(lrec) == "table" and not H.isSecret(lrec) and lrec.absent ~= true then
                        local lp = H.safeNum(lrec.price or lrec.minBuyout, nil)
                        local lq = H.safeNum(lrec.listed or lrec.qty, nil)
                        if lp and lp > 0 then spP = lp end
                        if lq and lq > 0 then spQ = lq end
                    end
                end
                local refHistC = (type(spRec) == "table") and H.safeNum(spRec.historical, nil) or nil
                local sIdx, bodyP, skipQ, wasBait
                if rgBodyStartCache and (not isLiveDepth) and rgBodyStartCache[rgID] ~= nil then
                    sIdx = rgBodyStartCache[rgID]
                    bodyP = rgBodyPCache[rgID]
                    if bodyP == 0 then bodyP = nil end
                    skipQ = rgBodySkipCache[rgID] or 0
                    wasBait = (sIdx > 1)
                else
                    sIdx, bodyP, skipQ, wasBait = H.resolveDepthBodyStart(depth, spQ, refHistC, false)
                    if rgBodyStartCache and (not isLiveDepth) then
                        rgBodyStartCache[rgID] = sIdx
                        rgBodyPCache[rgID] = bodyP or 0
                        rgBodySkipCache[rgID] = skipQ or 0
                    end
                end
                if wasBait and not baitInfo.shielded then
                    baitInfo.shielded = true
                    baitInfo.rgId = rgID
                    baitInfo.skipQ = skipQ
                end
                local safeSpP = spP or 0
                if (not depth) and spP and spP > 0 and type(spRec) == "table" then
                    -- Secondary downward-lowball floor permitted by M3 ONLY when DEPTH is absent
                    local refFloor = H.safeNum(spRec.marketValue, nil) or refHistC
                    local spNumA = H.safeNum(spRec.numAuctions, 0) or 0
                    if refFloor and refFloor > 0 and spP < refFloor * 0.70 and ((spQ ~= nil and spQ <= 2) or spNumA >= 2) then
                        safeSpP = max(spP, floor(refFloor * 0.85))
                        if not baitInfo.shielded then
                            baitInfo.shielded = true
                            baitInfo.rgId = rgID
                            baitInfo.skipQ = spQ or 1
                        end
                    end
                end
                local ahRefP = bodyP or ((safeSpP > 0) and safeSpP or spP)
                local useVendor = (vendC > 0 and (ahRefP == nil or vendC <= ahRefP))
                nRg = nRg + 1
                rgIds[nRg] = rgID
                rgQtys[nRg] = reqQty
                rgVends[nRg] = vendC
                rgHasDepth[nRg] = (depth ~= nil)
                rgSpP[nRg] = spP or 0
                rgStartIdx[nRg] = sIdx
                rgBodyP[nRg] = bodyP or 0
                rgSpQ[nRg] = spQ or 0
                rgSafeP[nRg] = safeSpP
                rgDepths[nRg] = depth
                if not useVendor then
                    hasNonNpc = true
                    -- Unlimited vendor backstop: NEVER clamp capped when NPC vendor sells this reagent!
                    if vendC <= 0 then
                        local usedOff = (hasUsedMap and usedRgQtyOpt[rgID]) or 0
                        if depth then
                            local okAllQ = nil
                            if rgOkCache and (not isLiveDepth) then
                                okAllQ = rgOkCache[rgID]
                            end
                            if okAllQ == nil then
                                okAllQ = H.trimQtyByDepthVwap(rgID, econKey, 1000000, maxMult, suppressed, sIdx, depth, 0)
                                if rgOkCache and (not isLiveDepth) then rgOkCache[rgID] = okAllQ end
                            end
                            local remAvailQ = max(0, floor(okAllQ * 0.5) - usedOff)
                            if remAvailQ > 0 then
                                local availCrafts = floor(remAvailQ / reqQty) * yields
                                if availCrafts < capped then
                                    capped = availCrafts
                                end
                                if capped < 1 then return 0, nil, false, nil, nil end
                            else
                                return 0, nil, false, nil, nil
                            end
                        else
                            fullDepthCovered = false
                            if spRec ~= nil and spQ ~= nil then
                                if spQ <= 0 then
                                    return 0, nil, false, nil, nil
                                end
                                -- mk-13 fix: clamp depth==nil to floor((spQ * 0.5) / reqQty) * yields (minus sequential usedRgQty)
                                local remSpQ = max(0, floor(spQ * 0.5) - usedOff)
                                local availCrafts = floor(remSpQ / reqQty) * yields
                                if availCrafts < capped then
                                    capped = availCrafts
                                end
                                if capped < 1 then return 0, nil, false, nil, nil end
                            end
                        end
                    end
                end
            end
        end
    end

    if capped < 1 then return 0, nil, false, nil, nil end

    -- Pass 2: exact batch reagent VWAP & mixed-recipe blended VWAP at final capped batch size
    local batches = ceil(capped / yields)
    local totBatchC = 0.0
    local totBlendedC = 0.0
    local allBlendedValid = true
    local domRgId = nil
    local domRgC = -1.0
    for i = 1, nRg do
        local rgID = rgIds[i]
        local reqQty = rgQtys[i]
        local vendC = rgVends[i]
        local spP = rgSpP[i]
        local safeSpP = rgSafeP[i]
        local needRgQ = max(1, ceil(batches * reqQty))
        local usedOff = (hasUsedMap and usedRgQtyOpt[rgID]) or 0
        local ahP = nil
        local vwapC = nil
        local okQ = 0
        if rgHasDepth[i] then
            okQ, vwapC = H.trimQtyByDepthVwap(rgID, econKey, needRgQ, maxMult, suppressed, rgStartIdx[i], rgDepths[i], usedOff)
            if okQ >= needRgQ and vwapC and vwapC > 0 then
                ahP = vwapC
            end
        end
        local refP = ahP or ((safeSpP > 0) and safeSpP or ((spP > 0) and spP or nil))
        local useVendor = (vendC > 0 and (refP == nil or vendC <= refP))
        if useVendor then
            local lineC = vendC * reqQty
            totBatchC = totBatchC + lineC
            totBlendedC = totBlendedC + (lineC * 1.01)
        elseif vendC > 0 then
            -- Vendor backstop: blend cheaper AH qty with unlimited NPC vendor remainder
            local effUnitC = vendC
            if ahP and ahP > 0 and ahP < vendC then
                effUnitC = ahP
            elseif okQ > 0 and vwapC and vwapC > 0 and vwapC < vendC then
                local ahTake = min(okQ, needRgQ)
                effUnitC = (ahTake * vwapC + (needRgQ - ahTake) * vendC) / needRgQ
            end
            local lineC = effUnitC * reqQty
            totBatchC = totBatchC + lineC
            totBlendedC = totBlendedC + (lineC * 1.01)
        else
            if ahP and ahP > 0 then
                local lineC = ahP * reqQty
                totBatchC = totBatchC + lineC
                totBlendedC = totBlendedC + (lineC * 1.01)
                if lineC > domRgC then
                    domRgC = lineC
                    domRgId = rgID
                end
            else
                fullDepthCovered = false
                local estP = (vwapC and vwapC > 0) and vwapC or ((safeSpP > 0) and safeSpP or spP)
                if estP and estP > 0 then
                    local lineC = estP * reqQty
                    totBlendedC = totBlendedC + (lineC * 1.05)
                    if lineC > domRgC then
                        domRgC = lineC
                        domRgId = rgID
                    end
                else
                    allBlendedValid = false
                end
            end
        end
    end

    local depthUnitCostC = nil
    if fullDepthCovered and hasNonNpc and totBatchC > 0 then
        depthUnitCostC = totBatchC / yields
    else
        fullDepthCovered = false
    end
    local blendedUnitCostC = (allBlendedValid and totBlendedC > 0) and ceil(totBlendedC / yields) or nil
    baitInfo.blendedCostC = blendedUnitCostC
    if clampCache and clampKey then
        clampCache[clampKey] = {
            capped, depthUnitCostC, fullDepthCovered, domRgId, blendedUnitCostC,
            baitInfo.shielded, baitInfo.rgId, baitInfo.skipQ,
        }
    end
    return capped, depthUnitCostC, fullDepthCovered, domRgId, blendedUnitCostC
end

-- Patch B4: Wash-Cancel & Low-Confidence Velocity Acceleration Guard (+0 upvalues, +0 allocs)
function H.evalSafeVelAcc(dailySold, est24hSold, velConf, velSource, slope72h, stats)
    local rawAcc = (est24hSold or dailySold) / max(0.1, dailySold)
    local velAcc = H.clamp(rawAcc, 0.60, 1.60)
    local washSuspect = false
    if (velConf ~= nil and velConf <= 1) or velSource == "local_scan" or velSource == "listing_proxy" then
        velAcc = min(velAcc, 1.00)
    end
    if rawAcc >= 2.50 and slope72h ~= nil and slope72h <= -0.02 then
        washSuspect = true
        velAcc = 0.75
    elseif rawAcc >= 3.00 and (slope72h == nil or slope72h <= 0.02) then
        washSuspect = true
        velAcc = 0.85
    elseif stats and (stats.q24Churn or 1.0) >= 4.0 and (stats.h24Spread or 0.0) <= 0.05 and rawAcc >= 2.20 then
        washSuspect = true
        velAcc = min(velAcc, 0.85)
    end
    return velAcc, washSuspect, rawAcc
end

-- Patch B5: Normalize ownership scope ("known" | "myprofs" | "all", defaulting to "all")
function H.normalizeRecipeScope(scope)
    if type(scope) ~= "string" then return "all" end
    local lo = scope:lower()
    if lo == "known" then return "known"
    elseif lo == "myprofs" or lo == "my_profs" or lo == "profs" then return "myprofs"
    end
    return "all"
end

function H.resolvePlayerProfsOnce()
    if type(ns.GetPlayerProfessions) == "function" then
        local ok, pm = pcall(ns.GetPlayerProfessions)
        if ok and type(pm) == "table" and not H.isSecret(pm) then
            local hasAny = (next(pm) ~= nil)
            return pm, hasAny
        end
    end
    return nil, false
end

function H.inspectCraftRecipeMeta(id, recipesByOut, craft, recipeScope, playerProfs, hasPlayerProfs, cdIds)
    local out = SCRATCH.recMetaOut
    out.prof = nil
    out.skill = nil
    out.acqType = nil
    out.rep = nil
    out.spellFocusID = nil
    out.isKnown = nil
    out.hasProf = nil
    out.gate = nil
    out.recipeName = nil
    out.recipeIdx = nil
    out.bestRec = nil
    local scope = H.normalizeRecipeScope(recipeScope)
    if type(cdIds) == "table" and cdIds[id] then
        return false, out, nil
    end
    local entry = recipesByOut and recipesByOut[id] or nil
    if type(entry) ~= "table" then
        return (scope == "all"), out, nil
    end
    local isKnownFn = (type(ns.IsRecipeKnown) == "function") and ns.IsRecipeKnown or nil
    local wantIdx = type(craft) == "table" and craft.recipeIdx or nil
    local wantProf = (type(craft) == "table" and type(craft.recipeProf) == "string") and craft.recipeProf:lower() or nil
    local wantName = type(craft) == "table" and craft.recipeName or nil
    local bestRec, bestIdx, bestKnown, bestHasProf = nil, nil, nil, false
    local count = entry.reagents and 1 or #entry
    for i = 1, count do
        local r = entry.reagents and entry or entry[i]
        if type(r) == "table" and not r.isEnchant and type(r.reagents) == "table" and #r.reagents > 0 then
            local cdSec = H.safeNum(r.cd, 0) or 0
            local rnm = tostring(r.name or "")
            if cdSec <= 0 and rnm:find("Transmute:", 1, true) ~= 1 then
                local rk = nil
                if isKnownFn then
                    local okK, kn = pcall(isKnownFn, r)
                    if okK then rk = (kn == true) end
                end
                local rProf = type(r.prof) == "string" and r.prof:lower() or nil
                local rHasP = (rProf ~= nil and type(playerProfs) == "table" and playerProfs[rProf] ~= nil)
                local matchScope = (scope == "all")
                    or (scope == "known" and rk == true)
                    or (scope == "myprofs" and (rHasP or rk == true))
                if matchScope then
                    local rIdx = r.idx or i
                    local exactMatch = (wantIdx ~= nil and rIdx == wantIdx)
                        or (wantName and rnm == wantName and (wantProf == nil or rProf == wantProf))
                    local prevExact = (bestRec ~= nil) and (
                        (wantIdx ~= nil and bestIdx == wantIdx)
                        or (wantName and tostring(bestRec.name or "") == wantName
                            and (wantProf == nil or (type(bestRec.prof) == "string" and bestRec.prof:lower() == wantProf)))
                    )
                    local better = (bestRec == nil)
                        or (exactMatch and not prevExact)
                        or ((not prevExact) and rk == true and bestKnown ~= true)
                        or ((not prevExact) and rHasP and not bestHasProf and bestKnown ~= true)
                    if better then
                        bestRec = r
                        bestIdx = rIdx
                        bestKnown = rk
                        bestHasProf = rHasP
                    end
                elseif bestRec == nil and scope == "all" then
                    bestRec = r
                    bestIdx = r.idx or i
                    bestKnown = rk
                    bestHasProf = rHasP
                end
            end
        end
    end
    if not bestRec then
        return false, out, nil
    end
    out.prof = type(bestRec.prof) == "string" and bestRec.prof or nil
    out.skill = H.safeNum(bestRec.skill or bestRec.req, nil)
    out.acqType = type(bestRec.acqType) == "string" and bestRec.acqType or (type(bestRec.source) == "string" and bestRec.source or nil)
    out.rep = H.safeNum(bestRec.rep, nil)
    out.spellFocusID = H.safeNum(bestRec.spellFocusID or bestRec.sf, nil)
    out.recipeName = type(bestRec.name) == "string" and bestRec.name or nil
    out.recipeIdx = bestIdx
    out.bestRec = bestRec
    out.isKnown = bestKnown
    out.hasProf = bestHasProf
    if bestKnown ~= true then
        local itemBop = type(ns.ITEM_BOP) == "table" and ns.ITEM_BOP or nil
        local recItemId = bestRec.recipeItemID or bestRec.ri
        if (out.rep and out.rep >= 6) or out.acqType == "drop_bop" or out.acqType == "rep"
            or (recItemId and itemBop and itemBop[recItemId] == true) then
            out.gate = "REP LOCK"
        elseif hasPlayerProfs and bestKnown == false then
            out.gate = "UNOWNED"
        end
    end
    return true, out, bestRec
end

-- Patch B5: Calibrated mk-3 Competition + mk-4 Smart 8h vs 24h evaluation into caller scratch struct
function H.evalInvAlphaCompetition(def, id, econKey, spotC, spotQty, numA, dailySold, effIqrCv, isCommodity, dep8C, costC, stats, suppressed, liveBank, snapUpdatedAt, adapt15)
    local outDepth = H.readLiveOrSnapshotDepth(id, econKey, suppressed, liveBank, snapUpdatedAt)
    local nRungs = (type(outDepth) == "table" and #outDepth >= 1) and #outDepth or 1
    local tightRungs = 0
    if type(outDepth) == "table" and #outDepth >= 1 then
        local _, outBodyC = H.resolveDepthBodyStart(outDepth, spotQty, nil, false)
        local baseP = (outBodyC and outBodyC > 0) and outBodyC or spotC
        local capP = baseP * 1.03
        for j = 1, #outDepth do
            local rj = outDepth[j]
            local pj = (type(rj) == "table") and (rj.price or rj[1]) or nil
            if pj and pj >= baseP and pj <= capP then
                tightRungs = tightRungs + 1
            end
        end
    end
    local ds = max(0.1, dailySold or 0.1)
    local stockDays = (spotQty or 0) / ds
    local md = ns.MarketDefense
    local uc24 = (stats and (stats.ucValid or 0) >= 4 and stats.uc24 ~= nil) and stats.uc24 or nil
    if uc24 == nil then
        if md and type(md.ComputeUndercutFreq24h) == "function" then
            uc24 = md.ComputeUndercutFreq24h(nil, numA)
        else
            local na = max(0, H.safeNum(numA, 1) or 1)
            uc24 = H.clamp(0.06 + 0.085 * math.log(1.0 + na), 0.06, 0.55)
        end
    end
    local dep8Ratio = (costC and costC > 0) and (dep8C / costC) or 0.0
    local pUc8, pFill, expRelists, burnCycles, compMult, recommend8h, compTier
    if md and type(md.EvalCompetitionAndFill) == "function" then
        pUc8, pFill, expRelists, burnCycles, compMult, recommend8h, compTier =
            md.EvalCompetitionAndFill(numA, spotQty, ds, effIqrCv, nRungs, uc24, isCommodity, 8, tightRungs, dep8Ratio)
        local use24h = (adapt15 ~= false) and (not recommend8h)
        if use24h then
            pUc8, pFill, expRelists, burnCycles, compMult, recommend8h, compTier =
                md.EvalCompetitionAndFill(numA, spotQty, ds, effIqrCv, nRungs, uc24, isCommodity, 24, tightRungs, dep8Ratio)
        end
        def.use24h = use24h
    else
        pUc8 = 0.50
        pFill = 0.36
        expRelists = 2.78
        burnCycles = 1.78
        compMult = 1.0
        recommend8h = (dep8Ratio > 0.008)
        compTier = (stockDays >= 2.5) and "CRWD" or "LOW"
        def.use24h = (adapt15 ~= false) and (not recommend8h)
    end
    def.stockDays = stockDays
    def.nRungs = nRungs
    def.tightRungs = tightRungs
    def.uc24 = uc24
    def.pUc8 = pUc8
    def.pFill = pFill
    def.expRelists = expRelists
    def.burnCycles = burnCycles
    def.compMult = compMult
    def.recommend8h = recommend8h
    def.compTier = compTier
    return def
end

function H.buildInvAlphaWhyLines(ia)
    local lines = {}
    if ia.kind == "Dip" then
        lines[#lines + 1] = "Action: Buy finished item off AH during verified dip below clean 7D body."
        lines[#lines + 1] = format("Dip -%.0f%% below 72h/7d anchor (%s vs %s) | DEPTH VWAP <= 5%%",
            H.roundClean(ia.discAnchorPct or 0, 0),
            H.fmtPriceG(ia.buyAtG or 0),
            H.fmtPriceG(ia.anchorG or 0))
    else
        lines[#lines + 1] = "Action: Buy mats on AH and craft (do NOT buy finished item off AH)."
        local costLbl = (ia.usedDepthVwap == true) and "cost 1.01x DEPTH VWAP" or "cost 1.05x mats"
        lines[#lines + 1] = format("Craft +%.0f%% margin below 24h/7d floor (%s)",
            H.roundClean(ia.marginPct or 0, 0), costLbl)
    end
    if ia.kind == "Craft" and (ia.recipeProf or ia.recipeGate) then
        local pLbl = ia.recipeProf and (ia.recipeProf:sub(1, 1):upper() .. ia.recipeProf:sub(2)) or "Craft"
        local gLbl = ia.recipeGate or ((ia.recipeKnown == true) and "Known" or "All Scopes")
        lines[#lines + 1] = format("Recipe: %s | Status: %s", pLbl, gLbl)
    end
    local s7 = H.roundClean(ia.slope7dPct or 0, 0)
    local s72 = H.roundClean(ia.slope72hPct or 0, 0)
    local s7Sign = (s7 > 0) and "+" or ""
    local s72Sign = (s72 > 0) and "+" or ""
    if ia.kind == "Craft" and ia.grade == "B" then
        lines[#lines + 1] = format("Trend: %s%.0f%% (7d) | Margin >= 10%% at current floor (s7d <= +5%%)",
            s7Sign, s7)
    else
        lines[#lines + 1] = format("Trend: %s%.0f%% (7d) | %s%.0f%% (72h) -- steady, not crashing or spiking",
            s7Sign, s7, s72Sign, s72)
    end
    local stopH = ia.stopHours or ((ia.kind == "Craft") and 48 or 72)
    local showHoldH = floor((ia.blendH or ia.estHoldH or 10) + 0.5)
    local pegNote = (ia.kind == "Craft") and ", 24h SpotPeg" or ""
    local durH = ia.listDurH or 8
    local cTier = ia.compTier or "LOW"
    lines[#lines + 1] = format("Rivals: %d listings (%.1fd supply, %s) | Est. %dh fill (%dx %dh post, stop %dh%s)",
        ia.numAuctions or 1,
        H.roundClean(ia.daysOfSupply or 0.0, 1),
        cTier,
        showHoldH,
        ia.estRelists or 1,
        durH,
        stopH,
        pegNote)
    local depCapPct = (ia.kind == "Craft") and 3 or 2
    lines[#lines + 1] = format("Deposit: %.1f%% of buy per 8h (%dh post, x%d cycle, cap %d%%) | Max 50u / %dg cap",
        H.roundClean(ia.depPct or 0, 1), durH, ia.estRelists or 1, depCapPct, floor((ia.maxPosG or 400) + 0.5))
    if ia.rgWickShielded == true then
        lines[#lines + 1] = format("Wick Shield: Skipped %du lowball bait on %s -> priced at real depth wall.",
            ia.rgWickSkippedQty or 1, tostring(ia.rgWickName or "reagent"))
    end
    if ia.spikeCapped30d == true then
        lines[#lines + 1] = "Spike Guard: 7D price capped near 30D avg to avoid unbacked buyout trap."
    end
    if ia.washSuspect == true then
        lines[#lines + 1] = "Velocity Guard: 24h surge dampened -- price falling/flat (possible cancel churn)."
    end
    lines[#lines + 1] = "Tip: Craft & post 08:00-11:00 CET (+20:00 CET if 2x/d, Wed reset peak); use 8h when crowded or dep > 0.8%"
    local sentLine = H.formatSentimentTipLine(ia)
    if sentLine then
        lines[#lines + 1] = sentLine
    end
    return lines
end

H._cdOut = H._cdOut or {}
H._dipCd = H._dipCd or {}
H._s1Cd = H._s1Cd or {}
H._buyCd = H._buyCd or {}
H._cdOpts = H._cdOpts or { role = "floor", allowSubCraft = true, out = H._cdOut }
H._bmOpts = H._bmOpts or { ahCutRate = 0.05, ds7d = nil, vendorSell = nil }
H._cdMemo = H._cdMemo or {}
H._cdMemoSig = nil
H._bmOutBuf = H._bmOutBuf or {}

function H.getCraftDefenseMemoSig(econKey)
    local sp = (type(ns.snapshotParsed) == "table" and econKey) and ns.snapshotParsed[econKey] or nil
    local snapUpd = (type(sp) == "table" and type(sp.meta) == "table" and H.safeNum(sp.meta.updatedAt, 0)) or 0
    local db = _G.MerchantMasterDB
    local ahPrices = (type(db) == "table" and type(db.ahPrices) == "table") and db.ahPrices or nil
    local liveBank = (ahPrices and econKey and type(ahPrices[econKey]) == "table") and ahPrices[econKey] or nil
    local liveAt = (type(liveBank) == "table" and H.safeNum(liveBank._scannedAt, 0)) or 0
    local sentRev = (type(H.SENT_STATE) == "table" and H.SENT_STATE.rev) or 0
    local pRev = (type(ns.GetPriceDataRevision) == "function" and ns.GetPriceDataRevision())
        or (ns.priceCacheEpoch or 0)
    local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource())
        or (type(db) == "table" and db.priceSource) or "auto"
    local barterRank = (type(ns.GetBarteringRank) == "function" and ns.GetBarteringRank()) or 0
    local dbBarter = (type(db) == "table" and db.superListBartering) or "auto"
    local subMode = (type(db) == "table" and db.subCraftMode) or "smart"
    return format("%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s",
        tostring(econKey or ""), tostring(snapUpd), tostring(liveAt),
        tostring(sp or ""), tostring(liveBank or ""),
        tostring(sentRev), tostring(pRev), tostring(H._r4CacheEpoch or 0),
        tostring(priceMode), tostring(barterRank), tostring(dbBarter), tostring(subMode))
end

-- Exact O(1) lossless pre-check for IsVerifiedBelowMatBargain Gate 4a, Gate 4b, and Gate 1b (prior-day median).
-- Rejects Stage 1 candidates that cannot satisfy BUY <MAT without triggering reagent craft normalization.
function H.canPassBelowMatCheap(id, spotC, econKey, cls, estDailySold)
    if not id or not spotC or spotC < 5000 then
        return false
    end
    if cls ~= 2 and cls ~= 4 and estDailySold ~= nil and estDailySold < 5 then
        return false
    end
    if type(ns.DE_MAT_INFO) == "table" and ns.DE_MAT_INFO[id] ~= nil then
        return false
    end
    local Pricing = ns.Pricing
    if Pricing and type(Pricing.GetItemSnapshotHist7d) == "function" then
        local h7 = Pricing.GetItemSnapshotHist7d(id, econKey)
        if type(h7) == "table" and type(h7.prices) == "table" and type(h7.startDay) == "number" then
            local nowT = (_G and type(_G.time) == "function" and _G.time())
                or (_G and type(_G.os) == "table" and type(_G.os.time) == "function" and _G.os.time())
                or (type(h7.updatedAt) == "number" and h7.updatedAt)
                or 0
            local refDay = (type(nowT) == "number" and nowT > 0) and floor(nowT / 86400) or 0
            local sd = floor(h7.startDay)
            local buf = H._bmOutBuf
            local n = 0
            for d = sd, sd + 7 do
                if refDay <= 0 or d < refDay then
                    local pv = h7.prices[d]
                    if type(pv) == "number" and pv > 0 and pv == pv then
                        n = n + 1
                        buf[n] = pv
                    end
                end
            end
            if n >= 3 then
                for i = 2, n do
                    local v = buf[i]
                    local j = i - 1
                    while j >= 1 and buf[j] > v do
                        buf[j + 1] = buf[j]
                        j = j - 1
                    end
                    buf[j + 1] = v
                end
                local outMed
                if n % 2 == 1 then
                    outMed = buf[(n + 1) / 2]
                else
                    local half = n / 2
                    outMed = math.sqrt(buf[half] * buf[half + 1])
                end
                if outMed > 0 and spotC > floor(floor(outMed + 0.5) * 0.92 + 0.5) then
                    return false
                end
            end
        end
    end
    return true
end

function H.evalCraftDefense(out, id, spotC, econKey, numAuctions, ahCut, ds7d, vendorSellC, checkBM, s1Only)
    out.isCrafted = false
    out.moatTier = nil
    out.moatMask = 0
    out.moatLabel = nil
    out.isLvl = false
    out.isChronicBelow = false
    out.normCraftC = nil
    out.normCraftG = nil
    out.elasticCeilC = nil
    out.elasticCeilG = nil
    out.isCampOrFavor = false
    out.hasHighWick = false
    out.hasLowWick = false
    out.hasThinMajor = false
    out.hasCrashReagent = false
    out.singleRec = nil
    out.belowMatVerified = false
    out.belowMatReason = nil
    out.belowMatDiscPct = nil

    local cd = ns.CraftDefense
    if not cd or not id or type(cd.GetItemMoatTier) ~= "function" then
        return out
    end

    local sig = H.getCraftDefenseMemoSig(econKey)
    if H._cdMemoSig ~= sig then
        H._cdMemo = {}
        H._cdMemoSig = sig
    end
    local rbo = (type(ns.RECIPES_BY_OUTPUT) == "table") and ns.RECIPES_BY_OUTPUT or nil
    local rawRecPtr = rbo and rbo[id] or nil
    local rec = H._cdMemo[id]
    if rec ~= nil and rec.rawRecPtr ~= rawRecPtr then
        rec = nil
    end

    if rec == nil then
        -- Raw DE materials (Lesser/Greater Essences, Dusts, Shards) have 3:1 split/merge conversions
        -- but are finite raw reagents, NOT elastic crafted goods.
        if type(ns.DE_MAT_INFO) == "table" and ns.DE_MAT_INFO[id] ~= nil then
            rec = { notCrafted = true, rawRecPtr = rawRecPtr, lvlChecked = true }
        else
            local mt, mm, matchedRec = cd.GetItemMoatTier(id)
            local singleRec = nil
            if mt == nil and rawRecPtr ~= nil then
                if type(rawRecPtr) == "table" and rawRecPtr[1] == nil and (rawRecPtr.reagents ~= nil or rawRecPtr.r ~= nil) then
                    singleRec = rawRecPtr
                    matchedRec = rawRecPtr
                    if type(cd.GetRecipeMoatTier) == "function" then
                        mt, mm = cd.GetRecipeMoatTier(rawRecPtr)
                    else
                        mt, mm = 0, 0
                    end
                end
            end
            if mt == nil then
                rec = { notCrafted = true, rawRecPtr = rawRecPtr, lvlChecked = true }
            elseif mt >= 3 then
                -- M3 cooldowns are exempt from elastic ceilings, leveling dumps, and BUY <MAT floors.
                mm = mm or 0
                local hasCampFavor = (floor(mm / 8) % 2 == 1)
                local hasCampRep = (floor(mm / 64) % 2 == 1)
                local recCamp = (matchedRec ~= nil) and (((matchedRec.favorCost or 0) > 0) or (matchedRec.source == "camp"))
                rec = {
                    notCrafted = false,
                    rawRecPtr = rawRecPtr,
                    lvlChecked = true,
                    mt = mt,
                    mm = mm,
                    moatLabel = (cd.MOAT_TIER_LABELS and cd.MOAT_TIER_LABELS[mt]) or ("M" .. tostring(mt)),
                    isLvl = false,
                    isChronicBelow = false,
                    isCampOrFavor = hasCampFavor or hasCampRep or recCamp,
                    singleRec = singleRec,
                    rboLen = (type(rawRecPtr) == "table") and #rawRecPtr or 0,
                    normCraftC = nil,
                    normCraftG = nil,
                    hasHighWick = false,
                    hasLowWick = false,
                    hasThinMajor = false,
                    hasCrashReagent = false,
                    maxRgQRatio = 1.0,
                    missingCnt = 0,
                }
            else
                mm = mm or 0
                local hasCampFavor = (floor(mm / 8) % 2 == 1)
                local hasCampRep = (floor(mm / 64) % 2 == 1)
                local recCamp = (matchedRec ~= nil) and (((matchedRec.favorCost or 0) > 0) or (matchedRec.source == "camp"))
                rec = {
                    notCrafted = false,
                    rawRecPtr = rawRecPtr,
                    lvlChecked = false,
                    mt = mt,
                    mm = mm,
                    moatLabel = (cd.MOAT_TIER_LABELS and cd.MOAT_TIER_LABELS[mt]) or ("M" .. tostring(mt)),
                    isLvl = false,
                    isChronicBelow = false,
                    isCampOrFavor = hasCampFavor or hasCampRep or recCamp,
                    singleRec = singleRec,
                    rboLen = (type(rawRecPtr) == "table") and #rawRecPtr or 0,
                    normCraftC = nil,
                    normCraftG = nil,
                    hasHighWick = false,
                    hasLowWick = false,
                    hasThinMajor = false,
                    hasCrashReagent = false,
                    maxRgQRatio = 1.0,
                    missingCnt = 0,
                }
                if type(cd.GetNormalizedCraftCost) == "function" then
                    local cOut = H._cdOut
                    local cOpts = H._cdOpts
                    cOpts.out = cOut
                    cOpts.rec = singleRec
                    local ncc = cd.GetNormalizedCraftCost(id, econKey, cOpts)
                    cOpts.rec = nil
                    rec.missingCnt = cOut.missingPriceCount or 0
                    if type(ncc) == "number" and ncc > 0 then
                        rec.normCraftC = floor(ncc + 0.5)
                        rec.normCraftG = ncc / 10000.0
                        rec.hasHighWick = (cOut.hasHighWick == true)
                        rec.hasLowWick = (cOut.hasLowWick == true)
                        rec.hasThinMajor = (cOut.hasThinMajor == true)
                        rec.hasCrashReagent = (cOut.hasCrashReagent == true)
                        rec.maxRgQRatio = cOut.maxRgQRatio or 1.0
                    end
                end
            end
        end
        H._cdMemo[id] = rec
    end

    if (not rec.notCrafted) and (not rec.lvlChecked) and (s1Only ~= true) then
        rec.lvlChecked = true
        local isLvl, lvlReason = false, nil
        if type(cd.ClassifyLevelingByproduct) == "function" then
            if rec.singleRec ~= nil then
                isLvl, lvlReason = cd.ClassifyLevelingByproduct(id, rec.singleRec, econKey)
            else
                isLvl, lvlReason = cd.ClassifyLevelingByproduct(id, econKey)
            end
        end
        if lvlReason == "STRUCTURAL_RAW_UPCYCLE" then
            rec.notCrafted = true
        else
            rec.isLvl = (isLvl == true) and (lvlReason ~= "HYBRID_MOAT_OVERRIDE") and (lvlReason ~= "STRUCTURAL_XMUTE")
            rec.isChronicBelow = (isLvl == true)
        end
    end

    if rec.notCrafted then
        return out
    end

    out.isCrafted = true
    out.moatTier = rec.mt
    out.moatMask = rec.mm
    out.moatLabel = rec.moatLabel
    out.isLvl = rec.isLvl
    out.isChronicBelow = rec.isChronicBelow
    out.isCampOrFavor = rec.isCampOrFavor
    out.singleRec = rec.singleRec
    out.normCraftC = rec.normCraftC
    out.normCraftG = rec.normCraftG
    out.hasHighWick = rec.hasHighWick
    out.hasLowWick = rec.hasLowWick
    out.hasThinMajor = rec.hasThinMajor
    out.hasCrashReagent = rec.hasCrashReagent

    if rec.mt < 3 and rec.normCraftC and rec.normCraftC > 0 and type(cd.GetElasticCeilingMult) == "function" then
        local mult = cd.GetElasticCeilingMult(rec.mt, rec.mm, numAuctions)
        if mult and mult > 0 then
            out.elasticCeilC = floor(rec.normCraftC * mult + 0.5)
            out.elasticCeilG = (rec.normCraftC * mult) / 10000.0
        end
    end

    if checkBM == true and spotC and spotC > 0 and rec.mt < 3 and type(cd.IsVerifiedBelowMatBargain) == "function" then
        if rec.bmSpotC == spotC and rec.bmCut == ahCut and rec.bmDs7d == ds7d and rec.bmVSell == vendorSellC then
            out.belowMatVerified = (rec.bmOk == true)
            out.belowMatReason = rec.bmR
            out.belowMatDiscPct = rec.bmD
        else
            local ncc = rec.normCraftC
            local isNeut = (ahCut ~= nil and ahCut >= 0.149)
                or (type(ns.IsNeutralEconKey) == "function" and econKey and ns.IsNeutralEconKey(econKey) == true)
            local maxMult = isNeut and 0.70 or 0.80
            local clsId = (type(ns.ITEM_CLASS) == "table") and ns.ITEM_CLASS[id] or -1
            local isEq = (clsId == 2 or clsId == 4)
            local skipBM = (not ncc) or (ncc <= 0) or ((rec.missingCnt or 0) > 0)
                or rec.hasCrashReagent or rec.hasHighWick or rec.hasThinMajor
                or ((rec.maxRgQRatio or 1.0) > 2.50)
                or (spotC > floor(ncc * maxMult + 1e-9))
                or (spotC < 5000)
                or ((not isEq) and ds7d ~= nil and ds7d < 5)
                or (rec.lvlChecked and rec.isChronicBelow and (rec.singleRec ~= nil or (rec.rboLen or 0) <= 1))
            if skipBM then
                rec.bmSpotC, rec.bmCut, rec.bmDs7d, rec.bmVSell = spotC, ahCut, ds7d, vendorSellC
                rec.bmOk, rec.bmR, rec.bmD = false, nil, nil
            else
                local bmOpts = H._bmOpts
                bmOpts.ahCutRate = ahCut
                bmOpts.ds7d = ds7d
                bmOpts.vendorSell = vendorSellC
                bmOpts.rec = rec.singleRec
                local okBM, bmR, bmD = cd.IsVerifiedBelowMatBargain(id, spotC, econKey, bmOpts)
                bmOpts.rec = nil
                rec.bmSpotC, rec.bmCut, rec.bmDs7d, rec.bmVSell = spotC, ahCut, ds7d, vendorSellC
                rec.bmOk = (okBM == true)
                rec.bmR = bmR
                rec.bmD = bmD
            end
            out.belowMatVerified = (rec.bmOk == true)
            out.belowMatReason = rec.bmR
            out.belowMatDiscPct = rec.bmD
        end
    end

    return out
end

function H.evaluateInvAlpha(c, gfm, modeOpts)
    if type(c) ~= "table" then return nil end
    modeOpts = type(modeOpts) == "table" and modeOpts or {}
    local id = c.id
    local spotC = H.safeNum(c.spotC, 0) or 0
    local spotQty = max(0, floor((H.safeNum(c.listed, 0) or 0) + 0.5))
    if spotC <= 0 or spotQty <= 0 then return nil end
    -- Patch B4: reject listing_proxy on full realms (>= 60 items)
    if c.velSource == "listing_proxy" and (modeOpts.totalRealmItems or 60) >= 60 then
        return nil
    end

    local econKey = modeOpts.econKey
    local isNeutral = (modeOpts.isNeutral == true)
    local ahNet = H.safeNum(modeOpts.ahNet, nil) or 0.95
    local maxPosG = H.safeNum(modeOpts.maxPosG, nil) or 400.0
    local includeBoE = (modeOpts.includeBoE == true)
    local includeLiveDip = (modeOpts.includeLiveDip == true)
    local suppressed = (modeOpts.suppressed == true)
    local recipesByOut = type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT or nil
    local cdIds = (gfm and gfm.COOLDOWN_RECIPE_IDS) or {}

    -- Global exclusions (fast path when Stage 1 already validated item eligibility & cooldown)
    local allowed, cls, vSellC, isBoeItem
    if c.stage1Validated == true then
        allowed = true
        cls = c.cls
        vSellC = c.vSellC or 0
        isBoeItem = (c.isBoeItem == true)
    else
        local _, _, _
        allowed, cls, _, _, vSellC, _, isBoeItem = H.isAllowedInvAlphaItem(id, spotC, modeOpts.totalRealmItems or 60, includeBoE, gfm)
        if not allowed then return nil end
        if H.isInvAlphaCooldown(id, recipesByOut, cdIds) then return nil end
    end

    -- Resolve News & Patch Sentiment ONCE (0 allocs; mandatory not-direct exemption guard)
    local sSign, sSrc, sHop, sWNeg, sWPos, sNet, sViaId, sViaKey, sExp, sNote = H.resolveItemSentiment(id)
    local isDirectItem = (sSrc == "item")
    local isDirectBear = ((sSrc == "item" or sSrc == "category") and sSign == -1)
    local isDirectBull = ((sSrc == "item" or sSrc == "category") and sSign == 1)
    if isDirectBear then
        modeOpts.sentimentBlockedCount = (modeOpts.sentimentBlockedCount or 0) + 1
        return nil
    end

    local stats = c.invStats or H.computeInvAlphaStats(id, econKey, spotC, spotQty, suppressed, c.velObsHours, false, modeOpts.curDay)
    if (not stats._hqLoaded) or (stats._hqSpotQty ~= spotQty) then
        H.hydrateInvAlphaHourlyAndQty(id, econKey, spotQty, suppressed, stats)
    end
    local s7d = stats.slope7d
    local s72h = stats.slope72h
    local qr = stats.qtyRatio or 1.0
    local iqrCv = (stats.iqrCv ~= nil) and stats.iqrCv or stats.cv7d
    local dailySold = H.safeNum(c.estDailySold, 0) or 0
    local histH = stats.histHours7d or 0
    local spotG = spotC / 10000.0

    -- Pack all defense metrics into hoisted SCRATCH.evalDef (+1 local, +0 upvalues!)
    local def = SCRATCH.evalDef
    def.spikeCapped30d = false
    def.rgWickShielded = false
    def.rgWickRgId = nil
    def.rgWickSkipQ = 0
    def.recipeKnown = nil
    def.recipeHasProf = nil
    def.recipeProf = nil
    def.recipeGate = nil
    def.recipeAcq = nil
    def.recipeRep = nil
    def.recipeStation = nil
    def.recipeIdx = nil
    def.recipeName = nil
    def.bestRec = nil

    local isCommodity = (c.isCommodity == true)
    local est24hSold = H.safeNum(c.est24hSold, nil)
    local velConf = H.safeNum(c.velConf, nil)
    if (c.isCommodity == nil or est24hSold == nil or velConf == nil) and (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocity) == "function" then
        local okV, vRec = pcall(ns.Pricing.GetItemSnapshotVelocity, id, econKey, true)
        if okV and type(vRec) == "table" then
            if c.isCommodity == nil and vRec.isCommodity == true then isCommodity = true end
            if est24hSold == nil then est24hSold = H.safeNum(vRec.est24hSold, nil) end
            if velConf == nil then velConf = H.safeNum(vRec.confidence, nil) end
        end
    end
    local estStackQ = isCommodity and max(1, min(20, floor(0.10 * dailySold))) or 1
    local dep8C = H.calcDep8C(vSellC, isNeutral, isCommodity, estStackQ)
    local velAcc
    velAcc, def.washSuspect = H.evalSafeVelAcc(dailySold, est24hSold, velConf, c.velSource, s72h, stats)

    -- Global mania cap (relaxed 0.50 -> 0.75 on direct +1 ONLY)
    local maniaCap = isDirectBull and H.SENT_CFG.BULL_MANIA_CAP or 0.50
    if s7d ~= nil and s7d > maniaCap then
        return nil
    end

    -- Patch B5: Hard glut rejection (stockDays > 3.5d)
    if (spotQty / max(0.1, dailySold)) > 3.5 then
        return nil
    end

    -- Track 1: Strictly Opt-In Live-Scan-Only Non-BoE Dip (Dip_V4_NoBoE_DrainR18; OFF by default)
    local dipGrade = nil
    local dipAnchorC = nil
    local dipDisc = nil
    local dipBuyAtC = spotC
    local dipSellAtC = nil
    local dipMaxQty = 0
    local dipEstHoldH = 0
    local dipEstCycles = 1
    local dipUse24h = false
    local isLiveSpot = false
    if includeLiveDip and (c.spotSource == "live_scan" or c.spotSource == "live_ah") then
        local effAgeSec = H.safeNum(c.liveScanAgeSec, nil)
        if effAgeSec == nil and type(c.rec) == "table" then
            local recAt = H.safeNum(c.rec.at or c.rec.updatedAt or c.rec.timestamp, nil)
            local refNow = H.safeNum(modeOpts.now, nil)
            if recAt and recAt > 0 and refNow and refNow >= recAt then
                effAgeSec = refNow - recAt
            end
        end
        isLiveSpot = (effAgeSec ~= nil and effAgeSec >= 0 and effAgeSec <= 1800)
    end
    local dipSentBlocked = (not isDirectItem) and (sSrc == "reagent")
        and (sWNeg >= H.SENT_CFG.DIP_BLOCK_WNEG) and (sNet <= H.SENT_CFG.DIP_BLOCK_NET)
    if includeLiveDip
        and isLiveSpot
        and (not isBoeItem)
        and (not dipSentBlocked)
        and (not def.washSuspect)
        and spotC > vSellC
        and histH >= 144
        and (suppressed or stats.h24Count == nil or stats.h24Count >= 12)
        and dailySold >= 5.0
        and (spotG * dailySold) >= 10.0
        and (dep8C / spotC) <= 0.02
        and qr <= 0.60
        and (stats.qr24 == nil or stats.qr24 <= 0.85)
        and velAcc >= 0.85
        and (iqrCv == nil or iqrCv <= 0.50)
        and stats.dipMed72hC and stats.dipMed72hC > 0
        and (stats.dipMed7dC or stats.dipP75_7dC) and (stats.dipMed7dC or stats.dipP75_7dC) > 0
        and s7d ~= nil then
        dipAnchorC = min(stats.dipMed72hC, stats.dipMed7dC or stats.dipP75_7dC)
        if dipAnchorC > 0 then
            dipDisc = 1.0 - (spotC / dipAnchorC)
            local effS72 = (s72h ~= nil) and s72h or s7d
            if dipDisc >= 0.20 and s7d >= -0.05 and effS72 >= -0.05 then
                dipGrade = "A+"
            end
            local dipCd = nil
            if dipGrade then
                dipCd = H.evalCraftDefense(H._dipCd, id, spotC, econKey, c.numAuctions, 1.0 - ahNet, dailySold, vSellC, false)
                if dipCd.isCrafted then
                    if dipCd.isLvl or dipCd.isCampOrFavor then
                        dipGrade = nil
                    elseif dipCd.normCraftC and dipCd.normCraftC > 0 and ((stats.dipMed7dC or dipAnchorC) / dipCd.normCraftC) > 3.0 then
                        dipGrade = nil
                    elseif dipCd.elasticCeilC and dipCd.elasticCeilC > 0 then
                        if spotC >= dipCd.elasticCeilC then
                            dipGrade = nil
                        else
                            dipAnchorC = min(dipAnchorC, dipCd.elasticCeilC)
                            dipDisc = 1.0 - (spotC / dipAnchorC)
                            if dipDisc < 0.20 then
                                dipGrade = nil
                            end
                        end
                    end
                end
            end
            if dipGrade then
                H.evalInvAlphaCompetition(def, id, econKey, spotC, spotQty, c.numAuctions, dailySold, iqrCv or 0.0, isCommodity, dep8C, spotC, stats, suppressed, modeOpts.liveBank, modeOpts.snapUpdatedAt, modeOpts.adapt15)
                dipEstHoldH = max(6, min(40, floor(10 + max(0.0, qr - 1.0) * 10.0 + 0.5)))
                dipUse24h = (def.use24h == true)
                local dipCycleDepC = dipUse24h and (3.0 * dep8C) or dep8C
                dipEstCycles = max(1, floor(def.expRelists + 0.5))
                local dipBurnWin = def.burnCycles
                local qSpotCap = max(1, floor(0.20 * spotQty))
                local qDsCap = max(1, floor(0.15 * dailySold))
                local posCap = floor(maxPosG / max(0.0001, spotG))
                dipMaxQty = min(qSpotCap, min(qDsCap, min(posCap, 50)))
                local dipVwapC = nil
                if dipMaxQty >= 1 then
                    dipMaxQty, dipVwapC = H.trimQtyByDepthVwap(id, econKey, dipMaxQty, 1.05, suppressed)
                end
                if dipMaxQty < 1 then
                    dipGrade = nil
                else
                    dipBuyAtC = (dipVwapC and dipVwapC > spotC) and ceil(dipVwapC) or spotC
                    if dipCd and dipCd.elasticCeilC and dipCd.elasticCeilC > 0 and dipBuyAtC >= dipCd.elasticCeilC then
                        dipGrade = nil
                    else
                        dipSellAtC = min(
                            ceil((dipBuyAtC * 1.15 + dipBurnWin * dipCycleDepC) / max(0.01, ahNet)),
                            floor(dipAnchorC * 0.98))
                        local dipNetMgn = (ahNet * dipSellAtC - dipBuyAtC - dipBurnWin * dipCycleDepC) / max(1, dipBuyAtC)
                        if dipNetMgn < 0.06 or (def.pFill < 0.25 and dipNetMgn < 0.14) then
                            dipGrade = nil
                        end
                    end
                end
            end
        end
    end

    -- Track 2: R4+B1..B5 Craft Flow (Wick Shield, Unbacked 30d Cap, M1 Conditional Craft B, Calibrated Comp, Smart 8h/24h, Scope)
    local craftGrade = nil
    local craftCostC = nil
    local craftSellAtC = nil
    local craftMargin = nil
    local craftMaxQty = 0
    local craftEstCycles = 1
    local craftEstHoldH = 0
    local craftUse24h = false
    local craftUsedDepthVwap = false
    local craftDomRgId = nil
    local craftSentBlocked = (not isDirectItem) and (sSrc == "reagent")
        and (sWNeg >= H.SENT_CFG.CRAFT_FAST_BLOCK_WNEG)
        and (dailySold >= H.SENT_CFG.CRAFT_FAST_DS)
        and (sNet <= H.SENT_CFG.CRAFT_FAST_BLOCK_NET)
    if c.hasNonCdCraft or H.hasNonCdRecipe(id, recipesByOut, cdIds) then
        if craftSentBlocked then
            modeOpts.sentimentBlockedCount = (modeOpts.sentimentBlockedCount or 0) + 1
        else
            local scopeNorm = H.normalizeRecipeScope(modeOpts.recipeScope)
            if scopeNorm ~= "all" and modeOpts.hasPlayerProfs == false then
                scopeNorm = "all"
            end
            local scopeOk = true
            if scopeNorm ~= "all" then
                local rMeta, bestR
                scopeOk, rMeta, bestR = H.inspectCraftRecipeMeta(id, recipesByOut, c.craft, scopeNorm, modeOpts.playerProfs, modeOpts.hasPlayerProfs, cdIds)
                if scopeOk then
                    def.recipeKnown = rMeta.isKnown
                    def.recipeHasProf = rMeta.hasProf
                    def.recipeProf = rMeta.prof
                    def.recipeGate = rMeta.gate
                    def.recipeAcq = rMeta.acqType
                    def.recipeRep = rMeta.rep
                    def.recipeStation = rMeta.spellFocusID
                    def.recipeIdx = rMeta.recipeIdx
                    def.recipeName = rMeta.recipeName
                    def.bestRec = bestR
                end
            end
            if scopeOk then
                local craft = c.craft
                if scopeNorm ~= "all" and def.bestRec and gfm and type(gfm.evalRecipeUnitCostG) == "function" then
                    local cg = gfm.evalRecipeUnitCostG(def.bestRec, econKey, true)
                    if cg and cg > 0 then
                        craft = {
                            costG = cg,
                            isCooldown = false,
                            recipeName = def.recipeName,
                            recipeIdx = def.recipeIdx,
                            recipeProf = def.recipeProf,
                        }
                    else
                        craft = nil
                    end
                elseif not c.craftComputed and gfm and type(gfm.computeLiveRecipeCraft) == "function" then
                    local raw = (not suppressed) and H.getRawSnapshot(econKey) or nil
                    local craftFn = gfm.computeLiveRecipeCraft
                    local cCache = nil
                    if raw then
                        local liveAt = modeOpts.liveScannedAt or 0
                        if raw._r4CraftEpoch ~= H._r4CacheEpoch or raw._r4CraftFn ~= craftFn or raw._r4CraftLiveAt ~= liveAt then
                            raw._r4CraftCache = {}
                            raw._r4CraftEpoch = H._r4CacheEpoch
                            raw._r4CraftFn = craftFn
                            raw._r4CraftLiveAt = liveAt
                        end
                        cCache = raw._r4CraftCache
                    end
                    local cachedC = cCache and cCache[id] or nil
                    if cachedC ~= nil then
                        craft = (cachedC ~= false) and cachedC or nil
                    else
                        local resC = craftFn(id, spotG, econKey, H.R4_CRAFT_OPTS)
                        if type(resC) == "table" then
                            craft = {
                                costG = resC.costG,
                                isCooldown = (resC.isCooldown == true),
                                recipeName = resC.recipeName,
                            }
                            if cCache then cCache[id] = craft end
                        else
                            craft = nil
                            if cCache then cCache[id] = false end
                        end
                    end
                end
                local rawCraftG = (craft and not craft.isCooldown and H.safeNum(craft.costG, 0)) or 0
                if rawCraftG > 0 then
                    local suppressCraft = false
                    if rawCraftG > spotG and spotG < 1.50 then
                        local nm = H.resolveItemName(id, nil, gfm)
                        suppressCraft = H.shouldSuppressCraftFloor(cls, nm, spotG, rawCraftG)
                    end
                    if not suppressCraft then
                        local rawCraftC = rawCraftG * 10000.0
                        local estQ = min(50, max(1, floor(0.12 * dailySold)))
                        local preCap, preDepthUnitC, preFullDepth, preDomRgId, preBlendedC =
                            H.clampCraftQtyByReagentDepth(id, econKey, estQ, recipesByOut, craft, suppressed, 1.10, modeOpts.liveBank, modeOpts.snapUpdatedAt, nil)
                        craftDomRgId = preDomRgId
                        if SCRATCH.lastRgBait.shielded then
                            def.rgWickShielded = true
                            def.rgWickRgId = SCRATCH.lastRgBait.rgId
                            def.rgWickSkipQ = SCRATCH.lastRgBait.skipQ
                        end
                        if preCap >= 1 then
                            if preFullDepth and preDepthUnitC and preDepthUnitC > 0 then
                                craftCostC = ceil(1.01 * preDepthUnitC)
                                craftUsedDepthVwap = true
                            elseif preBlendedC and preBlendedC > 0 then
                                craftCostC = ceil(preBlendedC)
                                craftUsedDepthVwap = false
                            else
                                craftCostC = ceil(1.05 * rawCraftC)
                                craftUsedDepthVwap = false
                            end
                            local costG = craftCostC / 10000.0
                            if craftCostC >= 500
                                and histH >= 100
                                and (suppressed or stats.h24Count == nil or stats.h24Count >= 8)
                                and dailySold >= 5.0
                                and ((modeOpts.totalRealmItems or 60) < 60 or (spotG * dailySold) >= 10.0)
                                and stats.med7dC and stats.med7dC > 0
                                and spotC <= 1.25 * stats.med7dC
                                and (stats.med7dC / rawCraftC) <= 3.0
                                and (dep8C / craftCostC) <= 0.03 then
                                local floorRefC = stats.med24hC and min(spotC, min(stats.med24hC, stats.med7dC)) or min(spotC, stats.med7dC)
                                -- Patch B2 (Conflict M1 & M3): Unbacked 30d spike cap ONLY when detached from BOTH 30d history AND replacement cost
                                local hist30dC = (type(c.rec) == "table") and H.safeNum(c.rec.historical, nil) or nil
                                if hist30dC and hist30dC > 0 and (not isDirectBull) and floorRefC > 1.85 * craftCostC then
                                    local numA = H.safeNum(c.numAuctions, nil)
                                    local isThinShelf = (numA ~= nil and numA <= 5) or (numA == nil and spotQty <= 5)
                                    if stats.med7dC > 1.60 * hist30dC and isThinShelf and floorRefC > 1.30 * hist30dC then
                                        floorRefC = min(floorRefC, floor(1.30 * hist30dC))
                                        def.spikeCapped30d = true
                                    elseif floorRefC > 1.80 * hist30dC then
                                        floorRefC = floor(1.80 * hist30dC)
                                        def.spikeCapped30d = true
                                    end
                                end
                                craftSellAtC = floor(0.95 * floorRefC)
                                local effS7 = (s7d ~= nil) and s7d or 0.0
                                local effIqrCv = (iqrCv ~= nil) and iqrCv or 0.0
                                local cmGross = (ahNet * craftSellAtC - craftCostC) / craftCostC
                                if cmGross >= 0.06 then
                                -- Patch B5: Calibrated mk-3 Competition + Smart 8h vs 24h
                                H.evalInvAlphaCompetition(def, id, econKey, spotC, spotQty, c.numAuctions, dailySold, effIqrCv, isCommodity, dep8C, craftCostC, stats, suppressed, modeOpts.liveBank, modeOpts.snapUpdatedAt, modeOpts.adapt15)
                                craftUse24h = (def.use24h == true)
                                local cCycleDepC = craftUse24h and (3.0 * dep8C) or dep8C
                                local cmHonest = (ahNet * craftSellAtC - craftCostC - def.burnCycles * cCycleDepC) / craftCostC

                                if cmHonest >= 0.06 and not (def.pFill < 0.25 and cmHonest < 0.14) then
                                    local qFrac = 0.0
                                    local craftBBlocked = (effIqrCv > 0.65)
                                        or (effS7 < -0.20 and (cmHonest < 0.22 or def.stockDays > 2.5))
                                    if dailySold >= 10.0 and cmHonest >= 0.12 and effS7 >= -0.05 and qr <= 1.5 and effIqrCv <= 0.50
                                        and def.stockDays <= 2.5 and def.compTier ~= "WAR" then
                                        craftGrade = "A+"
                                        qFrac = 0.10
                                        craftEstHoldH = 6
                                        craftEstCycles = max(1, floor(def.expRelists + 0.5))
                                        craftMargin = cmHonest
                                    elseif dailySold >= 10.0 and cmHonest >= 0.10 and effS7 >= -0.05 and qr <= 1.5 and effIqrCv <= 0.50 then
                                        craftGrade = "A"
                                        qFrac = 0.12
                                        craftEstHoldH = 8
                                        craftEstCycles = max(1, floor(def.expRelists + 0.5))
                                        craftMargin = cmHonest
                                    elseif dailySold >= 5.0 and cmHonest >= 0.10 and effS7 <= 0.05 and qr <= 2.5 and (not craftBBlocked) then
                                        craftGrade = "B"
                                        qFrac = 0.12
                                        craftEstHoldH = 10
                                        craftEstCycles = max(1, floor(def.expRelists + 0.5))
                                        craftMargin = cmHonest
                                    end

                                    if craftGrade then
                                        craftMaxQty = min(floor(qFrac * dailySold), min(floor(maxPosG / max(0.0001, costG)), 50))
                                        if craftMaxQty >= 1 then
                                            local finCap, finDepthUnitC, finFullDepth, finDomRgId, finBlendedC
                                            if craftMaxQty == estQ or (craftMaxQty == preCap and preCap <= estQ) then
                                                finCap, finDepthUnitC, finFullDepth, finDomRgId, finBlendedC = preCap, preDepthUnitC, preFullDepth, preDomRgId, preBlendedC
                                            else
                                                finCap, finDepthUnitC, finFullDepth, finDomRgId, finBlendedC =
                                                    H.clampCraftQtyByReagentDepth(id, econKey, craftMaxQty, recipesByOut, craft, suppressed, 1.10, modeOpts.liveBank, modeOpts.snapUpdatedAt, nil)
                                                if SCRATCH.lastRgBait.shielded then
                                                    def.rgWickShielded = true
                                                    def.rgWickRgId = SCRATCH.lastRgBait.rgId
                                                    def.rgWickSkipQ = SCRATCH.lastRgBait.skipQ
                                                end
                                            end
                                            craftMaxQty = finCap
                                            if finDomRgId then craftDomRgId = finDomRgId end
                                            if craftMaxQty >= 1 then
                                                if finFullDepth and finDepthUnitC and finDepthUnitC > 0 then
                                                    craftCostC = ceil(1.01 * finDepthUnitC)
                                                    craftUsedDepthVwap = true
                                                elseif finBlendedC and finBlendedC > 0 then
                                                    craftCostC = ceil(finBlendedC)
                                                    craftUsedDepthVwap = false
                                                else
                                                    craftCostC = ceil(1.05 * rawCraftC)
                                                    craftUsedDepthVwap = false
                                                end
                                                craftMargin = (ahNet * craftSellAtC - craftCostC - def.burnCycles * cCycleDepC) / craftCostC
                                                local minReqM = (craftGrade == "A+") and 0.12 or 0.10
                                                if craftMargin < 0.06 or (def.pFill < 0.25 and craftMargin < 0.14) then
                                                    craftGrade = nil
                                                elseif craftGrade == "B" and effS7 < -0.20 and craftMargin < 0.22 then
                                                    craftGrade = nil
                                                elseif craftMargin < minReqM then
                                                    if craftGrade == "A+" and craftMargin >= 0.10 then
                                                        craftGrade = "A"
                                                    else
                                                        craftGrade = nil
                                                    end
                                                end
                                            else
                                                craftGrade = nil
                                            end
                                        else
                                            craftGrade = nil
                                        end
                                    end
                                    if craftGrade and scopeNorm == "all" then
                                        local _, rMeta = H.inspectCraftRecipeMeta(id, recipesByOut, craft, "all", modeOpts.playerProfs, modeOpts.hasPlayerProfs, cdIds)
                                        def.recipeKnown = rMeta.isKnown
                                        def.recipeHasProf = rMeta.hasProf
                                        def.recipeProf = rMeta.prof
                                        def.recipeGate = rMeta.gate
                                        def.recipeAcq = rMeta.acqType
                                        def.recipeRep = rMeta.rep
                                        def.recipeStation = rMeta.spellFocusID
                                        def.recipeIdx = rMeta.recipeIdx
                                        def.recipeName = rMeta.recipeName
                                    end
                                end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Craft ALWAYS takes priority over Dip
    local dRank = H.invGradeRank(dipGrade)
    local cRank = H.invGradeRank(craftGrade)
    if dRank == 0 and cRank == 0 then
        if dipSentBlocked and includeLiveDip and isLiveSpot and (not isBoeItem) then
            modeOpts.sentimentBlockedCount = (modeOpts.sentimentBlockedCount or 0) + 1
        end
        return nil
    end

    local kind, grade, gradeRank, buyAtC, sellAtC, maxQty, estHoldH, estCycles, use24h
    local discAnchorPct, marginPct, anchorG = nil, nil, nil
    if cRank > 0 then
        kind = "Craft"
        grade = craftGrade
        gradeRank = cRank
        buyAtC = craftCostC
        sellAtC = craftSellAtC
        maxQty = craftMaxQty
        estHoldH = craftEstHoldH
        estCycles = craftEstCycles
        use24h = craftUse24h
        marginPct = H.roundClean(craftMargin * 100.0, 1)
    else
        kind = "Dip"
        grade = dipGrade
        gradeRank = dRank
        buyAtC = dipBuyAtC
        sellAtC = dipSellAtC
        maxQty = dipMaxQty
        estHoldH = dipEstHoldH
        estCycles = dipEstCycles
        use24h = dipUse24h
        discAnchorPct = H.roundClean(dipDisc * 100.0, 1)
        anchorG = H.roundPrice(dipAnchorC / 10000.0)
        -- Re-sync def for Dip if Craft ran after Dip
        H.evalInvAlphaCompetition(def, id, econKey, spotC, spotQty, c.numAuctions, dailySold, iqrCv or 0.0, isCommodity, dep8C, buyAtC, stats, suppressed, modeOpts.liveBank, modeOpts.snapUpdatedAt, modeOpts.adapt15)
    end

    local buyAtG = buyAtC / 10000.0
    local sellAtG = sellAtC / 10000.0
    local listDurH = use24h and 24 or 8
    local exactUnitDep8C = H.calcBatchDep8C(vSellC, maxQty, isNeutral, isCommodity) / max(1, maxQty)
    -- Patch B5 (P1-3): Re-check Smart 8h/24h & profitability at true post-clamp exactUnitDep8C
    if use24h and (exactUnitDep8C / max(1, buyAtC)) > 0.008 then
        use24h = false
        listDurH = 8
        H.evalInvAlphaCompetition(def, id, econKey, spotC, spotQty, c.numAuctions, dailySold, iqrCv or 0.0, isCommodity, exactUnitDep8C, buyAtC, stats, suppressed, modeOpts.liveBank, modeOpts.snapUpdatedAt, false)
        estCycles = max(1, floor(def.expRelists + 0.5))
    end
    local exactCycleDepG = ((use24h and 3.0 or 1.0) * exactUnitDep8C) / 10000.0
    local totalDepWinG = (def.burnCycles or max(0, estCycles - 1)) * exactCycleDepG
    local netUnitG = (sellAtG * ahNet) - buyAtG - totalDepWinG
    local exactRoi = netUnitG / max(0.0001, buyAtG)
    if netUnitG <= 0 or exactRoi < 0.06 or ((def.pFill or 0.35) < 0.25 and exactRoi < 0.14) then
        return nil
    end
    if kind == "Craft" then
        if grade == "A+" and exactRoi < 0.12 then
            if exactRoi >= 0.10 then
                grade = "A"
                gradeRank = 2
                estHoldH = 8
            else
                return nil
            end
        elseif grade == "A" and exactRoi < 0.10 then
            return nil
        elseif grade == "B" and (exactRoi < 0.10 or (s7d ~= nil and s7d < -0.20 and exactRoi < 0.22)) then
            return nil
        end
    end
    local netProfitG = H.roundClean(netUnitG * maxQty, 2)
    local roiPct = H.roundClean(exactRoi * 100.0, 1)
    if kind == "Craft" then marginPct = roiPct end
    local depPct = H.roundClean((exactUnitDep8C / max(1, buyAtC)) * 100.0, 1)

    local compMult = def.compMult or 1.0
    local queueMult = 5.0 / max(0.35, min(1.0, compMult))
    local fillH = (queueMult * maxQty) / max(0.1, dailySold / 24.0)
    local maxBlendH = (kind == "Craft") and 48.0 or 72.0
    local adjEstHoldH = estHoldH + ((def.compTier == "WAR") and 12 or ((def.compTier == "CRWD") and 6 or 0))
    local blendH = max(3.0, min(maxBlendH, 0.5 * adjEstHoldH + 0.5 * fillH))
    local winOddsPct = H.invOddsPct(grade, kind)
    if def.compTier == "WAR" or def.compTier == "CRWD" or (def.pUc8 and def.pUc8 >= 0.70) or (def.pFill and def.pFill < 0.30) then
        local drag = floor(max(0.0, (def.pUc8 or 0.5) - 0.50) * 28.0 + max(0.0, 0.35 - (def.pFill or 0.35)) * 40.0 + 0.5)
        winOddsPct = max(55, winOddsPct - drag)
    end
    local pWin = winOddsPct / 100.0
    local stopLossFrac = (kind == "Dip") and 0.06 or 0.04
    local lossUnitG = buyAtG * stopLossFrac + (def.expRelists or estCycles) * exactCycleDepG
    local expProfitG = (pWin * netUnitG - (1.0 - pWin) * lossUnitG) * maxQty
    if expProfitG <= 0 then
        return nil
    end
    local sentRankMult = isDirectBull and H.SENT_CFG.BULL_RANK_MULT or 1.0
    local evGph = H.roundClean((expProfitG / blendH) * velAcc * sentRankMult * compMult, 4)
    local evGpdSlot = H.roundClean((expProfitG * (24.0 / blendH)) * velAcc * sentRankMult * compMult, 2)
    local capG = max(1.0, buyAtG * maxQty)
    local roicPctPerDay = H.roundClean((evGpdSlot / capG) * 100.0, 1)
    local rankGpd = H.roundClean(evGpdSlot / H.sqrt(max(25.0, capG) / 100.0), 4)
    local viaName = (sViaId and sViaId ~= id) and H.resolveItemName(sViaId, nil, gfm) or nil
    local rgWickName = (def.rgWickShielded and def.rgWickRgId) and H.resolveItemName(def.rgWickRgId, nil, gfm) or nil

    local ia = {
        grade = grade,
        gradeRank = gradeRank,
        kind = kind,
        buyAtG = H.roundPrice(buyAtG),
        sellAtG = H.roundPrice(sellAtG),
        maxQty = maxQty,
        maxPosG = maxPosG,
        estHoldH = estHoldH,
        fillH = H.roundClean(fillH, 1),
        blendH = H.roundClean(blendH, 1),
        evGph = evGph,
        evGpdSlot = evGpdSlot,
        roicPctPerDay = roicPctPerDay,
        rankGpd = rankGpd,
        capG = H.roundClean(capG, 2),
        velAcc = H.roundClean(velAcc, 2),
        listDurH = listDurH,
        stopHours = (kind == "Craft") and 48 or 72,
        spotPegHours = (kind == "Craft") and 24 or nil,
        usedDepthVwap = (kind == "Craft") and craftUsedDepthVwap or false,
        domReagentId = (kind == "Craft") and craftDomRgId or nil,
        estRelists = estCycles,
        winOddsPct = winOddsPct,
        netProfitG = netProfitG,
        roiPct = roiPct,
        iqrCv = (iqrCv ~= nil) and H.roundClean(iqrCv, 3) or 0.0,
        discAnchorPct = discAnchorPct,
        marginPct = marginPct,
        anchorG = anchorG,
        dep8G = H.roundClean(exactUnitDep8C / 10000.0, 4),
        depPct = depPct,
        slope7dPct = (s7d ~= nil) and H.roundClean(s7d * 100.0, 1) or 0.0,
        slope72hPct = (s72h ~= nil) and H.roundClean(s72h * 100.0, 1) or 0.0,
        qtyRatio = H.roundClean(qr, 2),
        dailySold = H.roundClean(dailySold, 1),
        numAuctions = c.numAuctions,
        daysOfSupply = H.roundClean(def.stockDays or 0.0, 2),
        tightRungs = def.tightRungs or 0,
        uc24 = H.roundClean(def.uc24 or 0.0, 3),
        pUc8 = H.roundClean(def.pUc8 or 0.0, 3),
        pFill = H.roundClean(def.pFill or 0.0, 3),
        expRelists = H.roundClean(def.expRelists or estCycles, 2),
        burnCycles = H.roundClean(def.burnCycles or 0.0, 2),
        compMult = H.roundClean(compMult, 3),
        compTier = def.compTier or "LOW",
        recommend8h = (def.recommend8h == true),
        washSuspect = (def.washSuspect == true),
        spikeCapped30d = (def.spikeCapped30d == true),
        rgWickShielded = (kind == "Craft") and (def.rgWickShielded == true) or false,
        rgWickName = (kind == "Craft") and rgWickName or nil,
        rgWickSkippedQty = (kind == "Craft") and (def.rgWickSkipQ or 0) or 0,
        recipeKnown = (kind == "Craft") and def.recipeKnown or nil,
        recipeHasProf = (kind == "Craft") and def.recipeHasProf or nil,
        recipeProf = (kind == "Craft") and def.recipeProf or nil,
        recipeIdx = (kind == "Craft") and def.recipeIdx or nil,
        recipeName = (kind == "Craft") and def.recipeName or nil,
        recipeGate = (kind == "Craft") and def.recipeGate or nil,
        recipeAcq = (kind == "Craft") and def.recipeAcq or nil,
        recipeRep = (kind == "Craft") and def.recipeRep or nil,
        recipeStation = (kind == "Craft") and def.recipeStation or nil,
        sentimentSign = sSign,
        sentimentSource = sSrc,
        sentimentHop = sHop,
        sentimentWNeg = H.roundClean(sWNeg, 3),
        sentimentWPos = H.roundClean(sWPos, 3),
        sentimentNet = H.roundClean(sNet, 3),
        sentimentViaId = sViaId,
        sentimentViaKey = sViaKey,
        sentimentViaName = viaName,
        sentimentExp = sExp,
        sentimentNote = sNote,
    }
    ia.whyLines = H.buildInvAlphaWhyLines(ia)
    ia.whyText = tconcat(ia.whyLines, " | ")
    return ia
end

---------------------------------------------------------------------------------------------------
-- 1c. News & Patch Sentiment Engine (+1 / 0 / -1) -- All State Mounted on H (+0 Upvalues)
---------------------------------------------------------------------------------------------------
H.SENT_CFG = {
    SCHEMA_VER = 1,
    MAX_TAGS = 50,
    DEFAULT_TTL_DAYS = 3,
    MIN_TTL_DAYS = 1,
    MAX_TTL_DAYS = 30,
    TTL_PRESETS = { 3, 7, 14, 30 },
    MAX_NOTE_LEN = 32,
    MAX_BF_PASSES = 3,
    HOP_DECAY = { 1.00, 0.85, 0.70 },
    CD_DAMP = 0.50,
    DIP_BLOCK_WNEG = 0.35,
    DIP_BLOCK_NET = -0.25,
    CRAFT_DIRECT_BLOCK = true,
    CRAFT_FAST_BLOCK_WNEG = 0.60,
    CRAFT_FAST_BLOCK_NET = -0.40,
    CRAFT_FAST_DS = 20.0,
    CRAFT_HAIRCUT_RATE = 0.00,
    SELL_DUMP_WNEG = 0.35,
    SELL_DUMP_UNDERCUT = 0.98,
    SELL_TIME_EXIT_H = 144,
    BULL_RANK_MULT = 1.25,
    BULL_SIZE_MULT = 1.00,
    BULL_MANIA_CAP = 0.75,
}

H.EXTRA_HERB_IDS = {
    [2452]   = true, -- Swiftthistle
    [8153]   = true, -- Wildvine
    [248821] = true, -- Demonsage (Forever)
    [248822] = true, -- Death Lotus (Forever)
    [248823] = true, -- Marefoil (Forever)
    [249274] = true, -- Stranglevine (Forever)
    [249399] = true, -- Frilled Lichen (Forever)
    [249424] = true, -- Rosecap (Forever)
}

H.SENT_PRESETS = {
    herbs = 2,
    ores = 2,
    skins = 2,
    cloth = 2,
    enchanting = 2,
    elementals = 2,
    flasks = 2,
    elixirs = 2,
    potions = 2,
    food = 2,
    consumables = 1,
}

H.SENT_PRESET_LIST = {
    { key = "herbs",       label = "Herbs",       spec = 2 },
    { key = "ores",        label = "Ores",        spec = 2 },
    { key = "skins",       label = "Skins",       spec = 2 },
    { key = "cloth",       label = "Cloth",       spec = 2 },
    { key = "enchanting",  label = "Ench",        spec = 2 },
    { key = "elementals",  label = "Elem",        spec = 2 },
    { key = "flasks",      label = "Flask",       spec = 2 },
    { key = "elixirs",     label = "Elix",        spec = 2 },
    { key = "potions",     label = "Pot",         spec = 2 },
    { key = "food",        label = "Food",        spec = 2 },
    { key = "consumables", label = "Consumables", spec = 1 },
}

H.SENT_STATE = {
    rev = 0,
    bucket = -1,
    lastRoot = nil,
    items = {},
    cats = {},
    catHitCache = {},
    catHitRev = -1,
    count = 0,
    revGraph = nil,
    propKey = nil,
    propMap = {},
    propCount = 0,
    lastNow = 0,
    lastSnapTs = nil,
    lastEcon = nil,
    lastLiveBank = nil,
    lastSuppressed = false,
}

H.SENT_SCRATCH_REC = {
    sign = 0,
    source = "none",
    direct = false,
    hop = 0,
    wNeg = 0.0,
    wPos = 0.0,
    netScore = 0.0,
    viaId = nil,
    viaKey = nil,
    viaName = nil,
    exp = nil,
    note = nil,
}

function H.cleanSentNote(str)
    if type(str) ~= "string" or H.isSecret(str) then return nil end
    local c = str:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[^%w%s%-%+%./%%%(%)_,!]", "")
    c = c:gsub("^%s+", ""):gsub("%s+$", "")
    if #c == 0 then return nil end
    local maxLen = H.SENT_CFG.MAX_NOTE_LEN
    if #c > maxLen then c = c:sub(1, maxLen) end
    return c
end

function H.decodeSentTag(raw)
    if type(raw) ~= "string" or H.isSecret(raw) then return nil end
    local vs, es, nsStr = raw:match("^([+-]?1):(%d+):?(.*)$")
    local v = tonumber(vs)
    local e = tonumber(es)
    if (v ~= 1 and v ~= -1) or not e or e <= 0 or e ~= e or e == 1/0 then
        return nil
    end
    local note = (nsStr and #nsStr > 0) and H.cleanSentNote(nsStr) or nil
    return v, floor(e), note
end

function H.pruneEmptySentDB()
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    if not db then return end
    local r = db.gfSentiment
    if type(r) ~= "table" or H.isSecret(r) then return end
    if type(r.i) == "table" and next(r.i) == nil then r.i = nil end
    if type(r.c) == "table" and next(r.c) == nil then r.c = nil end
    if r.i == nil and r.c == nil then
        db.gfSentiment = nil
    end
end

function H.matchSentPreset(id, ck)
    local cls, sub, _, it = H.resolveClassMeta(id)
    local g = type(ns.GATHER_BY_ITEM) == "table" and ns.GATHER_BY_ITEM[id] or nil
    local gProf = type(g) == "table" and g.prof or nil
    if ck == "herbs" then
        return (cls == 7 and sub == 9) or (gProf == "herbalism") or (H.EXTRA_HERB_IDS[id] == true)
    elseif ck == "ores" then
        if (cls == 7 and sub == 7) or (gProf == "mining") then return true end
        if cls == 7 and type(ns.RECIPES_BY_OUTPUT) == "table" then
            local recs = ns.RECIPES_BY_OUTPUT[id]
            if type(recs) == "table" then
                local r1 = recs.reagents and recs or recs[1]
                if type(r1) == "table" and r1.prof == "mining" then return true end
            end
        end
        return false
    elseif ck == "skins" then
        return (cls == 7 and sub == 6) or (gProf == "skinning")
    elseif ck == "cloth" then
        if cls == 7 and sub == 5 then return true end
        if cls == 7 and type(ns.RECIPES_BY_OUTPUT) == "table" then
            local recs = ns.RECIPES_BY_OUTPUT[id]
            if type(recs) == "table" then
                local r1 = recs.reagents and recs or recs[1]
                if type(r1) == "table" and r1.prof == "tailoring" then return true end
            end
        end
        return false
    elseif ck == "enchanting" then
        if cls == 7 and sub == 12 then return true end
        if cls == 7 and type(ns.RECIPES_BY_OUTPUT) == "table" then
            local recs = ns.RECIPES_BY_OUTPUT[id]
            if type(recs) == "table" then
                local r1 = recs.reagents and recs or recs[1]
                if type(r1) == "table" and r1.prof == "enchanting" then return true end
            end
        end
        return false
    elseif ck == "elementals" then
        if cls == 7 and sub == 10 then return true end
        local gfm = H.gfm()
        if gfm and type(gfm.inferSectorForItem) == "function" then
            return gfm.inferSectorForItem(id) == "Elementals"
        end
        return false
    elseif ck == "flasks" then
        if cls == 0 and sub == 3 then return true end
        if cls == 0 then
            local nm = (type(it) == "table" and type(it.name) == "string" and it.name)
                or (type(ns.ITEM_NAMES_BY_ID) == "table" and ns.ITEM_NAMES_BY_ID[id]) or ""
            return nm:lower():find("flask of", 1, true) ~= nil
        end
        return false
    elseif ck == "elixirs" then
        if cls == 0 and sub == 2 then return true end
        if cls == 0 then
            local nm = (type(it) == "table" and type(it.name) == "string" and it.name)
                or (type(ns.ITEM_NAMES_BY_ID) == "table" and ns.ITEM_NAMES_BY_ID[id]) or ""
            return nm:lower():find("elixir", 1, true) ~= nil
        end
        return false
    elseif ck == "potions" then
        if cls == 0 and sub == 1 then return true end
        if cls == 0 then
            local nm = (type(it) == "table" and type(it.name) == "string" and it.name)
                or (type(ns.ITEM_NAMES_BY_ID) == "table" and ns.ITEM_NAMES_BY_ID[id]) or ""
            return nm:lower():find("potion", 1, true) ~= nil
        end
        return false
    elseif ck == "food" then
        if cls == 0 and sub == 5 then return true end
        if cls == 0 and type(ns.RECIPES_BY_OUTPUT) == "table" then
            local recs = ns.RECIPES_BY_OUTPUT[id]
            if type(recs) == "table" then
                local r1 = recs.reagents and recs or recs[1]
                if type(r1) == "table" and r1.prof == "cooking" then return true end
            end
        end
        return false
    elseif ck == "consumables" then
        return cls == 0
    end
    return false
end

function H.bestSentCategory(id)
    local S = H.SENT_STATE
    if next(S.cats) == nil then return nil, nil end
    if S.catHitRev ~= S.rev then
        for k in pairs(S.catHitCache) do S.catHitCache[k] = nil end
        S.catHitRev = S.rev
    end
    local hit = S.catHitCache[id]
    if hit ~= nil then
        if hit == false then return nil, nil end
        return hit[1], hit[2]
    end
    local bestSpec, bestVal, bestKey, bestRec = 0, nil, nil, nil
    for ck, rec in pairs(S.cats) do
        if H.matchSentPreset(id, ck) then
            local sp = H.SENT_PRESETS[ck] or 1
            if sp > bestSpec or (sp == bestSpec and rec.v == -1 and bestVal ~= -1) then
                bestSpec, bestVal, bestKey, bestRec = sp, rec.v, ck, rec
            end
        end
    end
    if bestRec then
        S.catHitCache[id] = { bestRec, bestKey }
    else
        S.catHitCache[id] = false
    end
    return bestRec, bestKey
end

function H.ensureSentRevGraph()
    local S = H.SENT_STATE
    if S.revGraph then return S.revGraph end
    local rg = {}
    local byOut = type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT or nil
    local itemBop = type(ns.ITEM_BOP) == "table" and ns.ITEM_BOP or nil
    if byOut then
        for oid, entry in pairs(byOut) do
            if type(oid) == "number" and oid > 0 and oid ~= 8170 and not (itemBop and itemBop[oid] == true) and type(entry) == "table" then
                local list = entry.reagents and { entry } or entry
                for i = 1, #list do
                    local r = list[i]
                    if type(r) == "table" and not r.isEnchant and type(r.reagents) == "table" then
                        for j = 1, #r.reagents do
                            local rgt = r.reagents[j]
                            local rid = type(rgt) == "table" and H.posInt(rgt.itemID or rgt.id or rgt[1]) or nil
                            if rid and rid ~= oid then
                                local dst = rg[rid]
                                if not dst then
                                    dst = {}
                                    rg[rid] = dst
                                end
                                dst[oid] = true
                            end
                        end
                    end
                end
            end
        end
    end
    S.revGraph = rg
    return rg
end

function H.syncSentimentDB(nowSec, force)
    local S = H.SENT_STATE
    local now = H.safeNum(nowSec, nil) or H.nowSec(nil, H.gfm())
    local bucket = floor(now / 60)
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    local root = (db and type(db.gfSentiment) == "table" and not H.isSecret(db.gfSentiment)) and db.gfSentiment or nil
    if (not force) and S.bucket == bucket and S.lastRoot == root then return end
    S.bucket = bucket
    S.lastNow = now
    S.lastRoot = root

    for k in pairs(S.items) do S.items[k] = nil end
    for k in pairs(S.cats) do S.cats[k] = nil end
    S.count = 0
    if not root then return end

    local changed = false
    if type(root.i) == "table" and not H.isSecret(root.i) then
        local del = nil
        for k, raw in pairs(root.i) do
            local id = (type(k) == "number" and k > 0 and k == floor(k)) and k or nil
            local v, e, nt = H.decodeSentTag(raw)
            if not id or not v or (now >= e) then
                del = del or {}
                del[#del + 1] = k
                changed = true
            else
                S.items[id] = { v = v, exp = e, note = nt }
                S.count = S.count + 1
            end
        end
        if del then
            for i = 1, #del do root.i[del[i]] = nil end
        end
    elseif root.i ~= nil then
        root.i = nil
        changed = true
    end

    if type(root.c) == "table" and not H.isSecret(root.c) then
        local del = nil
        for k, raw in pairs(root.c) do
            local v, e, nt = H.decodeSentTag(raw)
            if type(k) ~= "string" or not H.SENT_PRESETS[k] or not v or (now >= e) then
                del = del or {}
                del[#del + 1] = k
                changed = true
            else
                S.cats[k] = { v = v, exp = e, note = nt }
                S.count = S.count + 1
            end
        end
        if del then
            for i = 1, #del do root.c[del[i]] = nil end
        end
    elseif root.c ~= nil then
        root.c = nil
        changed = true
    end

    if changed then
        H.pruneEmptySentDB()
        S.rev = S.rev + 1
        S.propKey = nil
    end
end

function H.spotCopperForSentiment(rid, econKey, parsedItems, liveBank, suppressed)
    local vendTbl = type(ns.VENDOR_REAGENTS) == "table" and ns.VENDOR_REAGENTS or nil
    local vendC = (vendTbl and type(vendTbl[rid]) == "number" and vendTbl[rid] > 0) and vendTbl[rid] or nil
    local ahC = nil
    if type(parsedItems) == "table" then
        local r = parsedItems[rid]
        if type(r) == "table" then
            local p = H.safeNum(r.minBuyout, nil)
            if p and p > 0 then ahC = p end
        end
    elseif (not suppressed) and econKey and type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed) then
        local sp = ns.snapshotParsed[econKey]
        if type(sp) == "table" and type(sp.items) == "table" then
            local r = sp.items[rid]
            if type(r) == "table" then
                local p = H.safeNum(r.minBuyout, nil)
                if p and p > 0 then ahC = p end
            end
        end
    end
    if (not ahC) and type(liveBank) == "table" then
        local lr = liveBank[rid] or liveBank[tostring(rid)]
        if type(lr) == "table" and not H.isSecret(lr) and lr.absent ~= true then
            local p = H.safeNum(lr.price, nil)
            if p and p > 0 then ahC = p end
        end
    end
    if vendC and ahC then return min(vendC, ahC) end
    return vendC or ahC
end

function H.rebuildSentimentProp(key, econKey, parsedItems, liveBank, suppressed)
    local S = H.SENT_STATE
    if S.propKey == key then return end
    for k in pairs(S.propMap) do S.propMap[k] = nil end
    S.propKey = key
    S.propCount = 0
    if S.count <= 0 then return end

    local rg = H.ensureSentRevGraph()
    local byOut = type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT or nil
    if not byOut then return end

    local base, meta, front = {}, {}, {}
    for id, rec in pairs(S.items) do
        base[id] = rec.v
        meta[id] = { viaId = id, exp = rec.exp, note = rec.note }
        front[id] = true
    end
    if next(S.cats) ~= nil then
        for rid in pairs(rg) do
            if base[rid] == nil then
                local cr, ck = H.bestSentCategory(rid)
                if cr then
                    base[rid] = cr.v
                    meta[rid] = { viaId = rid, viaKey = ck, exp = cr.exp, note = cr.note }
                    front[rid] = true
                end
            end
        end
    end
    if next(front) == nil then return end

    -- Bounded 3-hop BFS (zero recursion, cycle-safe across all 6 Data_Recipes.lua cycles)
    local reach, hopOf = {}, {}
    local cf = front
    local maxPasses = H.SENT_CFG.MAX_BF_PASSES
    for h = 1, maxPasses do
        local nf = {}
        for sid in pairs(cf) do
            local outs = rg[sid]
            if outs then
                for oid in pairs(outs) do
                    if not hopOf[oid] then
                        hopOf[oid] = h
                        reach[#reach + 1] = oid
                        nf[oid] = true
                    end
                end
            end
        end
        cf = nf
        if next(cf) == nil then break end
    end
    if #reach == 0 then return end

    local gfm = H.gfm()
    local cdIds = (gfm and gfm.COOLDOWN_RECIPE_IDS) or {}
    local rw, rcd = {}, {}
    for i = 1, #reach do
        local oid = reach[i]
        local entry = byOut[oid]
        if type(entry) == "table" then
            local list = entry.reagents and { entry } or entry
            local br, bc, bcd = nil, nil, false
            for j = 1, #list do
                local r = list[j]
                if type(r) == "table" and not r.isEnchant and type(r.reagents) == "table" and #r.reagents > 0 then
                    local tc, okA = 0.0, true
                    for k = 1, #r.reagents do
                        local rgt = r.reagents[k]
                        local rid = H.posInt(rgt.itemID or rgt.id or rgt[1])
                        local q = H.safeNum(rgt.qty or rgt.count or rgt[2], 1) or 1
                        local p = rid and H.spotCopperForSentiment(rid, econKey, parsedItems, liveBank, suppressed) or nil
                        if p and p > 0 then
                            tc = tc + p * q
                        else
                            okA = false
                        end
                    end
                    local rCd = H.safeNum(r.cd, 0) or 0
                    local rNm = tostring(r.name or "")
                    local isCd = (rCd > 0) or (H.INVALPHA_CD_IDS[oid] == true) or (cdIds[oid] == true)
                        or (rNm:find("Transmute:", 1, true) == 1)
                    if okA and ((not bc) or tc < bc) then
                        br, bc, bcd = r, tc, isCd
                    elseif not br then
                        br, bcd = r, isCd
                    end
                end
            end
            if br then
                local ws, tot = {}, 0.0
                for k = 1, #br.reagents do
                    local rgt = br.reagents[k]
                    local rid = H.posInt(rgt.itemID or rgt.id or rgt[1])
                    local q = H.safeNum(rgt.qty or rgt.count or rgt[2], 1) or 1
                    local p = rid and H.spotCopperForSentiment(rid, econKey, parsedItems, liveBank, suppressed) or nil
                    local c = (p and p > 0) and (p * q) or 0.0
                    ws[#ws + 1] = { id = rid, c = c }
                    tot = tot + c
                end
                local nw = #ws
                if nw > 0 then
                    for k = 1, nw do
                        ws[k].w = (tot > 0) and (ws[k].c / tot) or (1.0 / nw)
                    end
                    rw[oid] = ws
                    rcd[oid] = bcd
                end
            end
        end
    end

    -- Double-buffered 3-pass synchronous Bellman-Ford with step-ratio HOP_DECAY {1.0, 0.85, 0.70} & CD_DAMP 0.50
    local hd = H.SENT_CFG.HOP_DECAY
    local d1 = hd[1] or 1.0
    local d2 = hd[2] or 0.85
    local d3 = hd[3] or 0.70
    local step1 = d1
    local step2 = (d1 > 0) and (d2 / d1) or 0.85
    local step3 = (d2 > 0) and (d3 / d2) or 0.8235294117647058
    local cdDamp = H.SENT_CFG.CD_DAMP or 0.50

    local ep, mp, hp = {}, {}, {}
    for id, s in pairs(base) do
        ep[id] = s
        mp[id] = meta[id]
        hp[id] = 0
    end

    local fin = {}
    for pass = 1, maxPasses do
        local en, mn, hn = {}, {}, {}
        for id, s in pairs(base) do
            en[id] = s
            mn[id] = meta[id]
            hn[id] = 0
        end
        for i = 1, #reach do
            local oid = reach[i]
            if base[oid] == nil and rw[oid] then
                local wn, wp = 0.0, 0.0
                local tnw, tnm, tpw, tpm = 0.0, nil, 0.0, nil
                local minSrcHop = nil
                local listW = rw[oid]
                for j = 1, #listW do
                    local r = listW[j]
                    local rs = r.id and ep[r.id] or nil
                    if rs and rs ~= 0 then
                        local srcHop = hp[r.id] or 0
                        local hStep = (srcHop <= 0) and step1 or ((srcHop == 1) and step2 or step3)
                        local damp = (rcd[r.id] and base[r.id] == nil) and cdDamp or 1.0
                        local ct = r.w * abs(rs) * hStep * damp
                        if minSrcHop == nil or srcHop < minSrcHop then
                            minSrcHop = srcHop
                        end
                        if rs < 0 then
                            wn = wn + ct
                            if ct > tnw then tnw = ct; tnm = mp[r.id] end
                        else
                            wp = wp + ct
                            if ct > tpw then tpw = ct; tpm = mp[r.id] end
                        end
                    end
                end
                wn = min(1.0, wn)
                wp = min(1.0, wp)
                local net = max(-1.0, min(1.0, wp - wn))
                if abs(net) >= 0.001 or wn >= 0.001 or wp >= 0.001 then
                    en[oid] = net
                    local dom = (wn >= wp and tnm) or tpm
                    mn[oid] = dom
                    local outHop = (minSrcHop ~= nil) and min(maxPasses, minSrcHop + 1) or (hopOf[oid] or pass)
                    hn[oid] = outHop
                    fin[oid] = {
                        sign = (wn >= 0.35 and net < 0) and -1 or ((wp >= 0.35 and net > 0) and 1 or 0),
                        source = "reagent",
                        hop = outHop,
                        wNeg = wn,
                        wPos = wp,
                        netScore = net,
                        viaId = dom and dom.viaId or nil,
                        viaKey = dom and dom.viaKey or nil,
                        exp = dom and dom.exp or nil,
                        note = dom and dom.note or nil,
                    }
                end
            end
        end
        ep, mp, hp = en, mn, hn
    end

    local pc = 0
    for oid, rec in pairs(fin) do
        S.propMap[oid] = rec
        pc = pc + 1
    end
    S.propCount = pc
end

function H.prepareSentiment(nowSec, econKey, snapUpdatedAt, parsedItems, liveBank, suppressed, force)
    H.syncSentimentDB(nowSec, force == true)
    local S = H.SENT_STATE
    S.lastSnapTs = snapUpdatedAt
    S.lastEcon = econKey
    S.lastLiveBank = liveBank
    S.lastSuppressed = (suppressed == true)
    if S.count <= 0 then
        if S.propCount > 0 then
            for k in pairs(S.propMap) do S.propMap[k] = nil end
            S.propCount = 0
        end
        S.propKey = nil
        return S.rev
    end
    local pKey = format("%d|%s|%s", S.rev, tostring(econKey or ""), tostring(snapUpdatedAt or 0))
    H.rebuildSentimentProp(pKey, econKey, parsedItems, liveBank, suppressed)
    return S.rev
end

function H.resolveItemSentiment(id)
    local S = H.SENT_STATE
    if S.count <= 0 or not id then
        return 0, "none", 0, 0.0, 0.0, 0.0, nil, nil, nil, nil
    end
    local d = S.items[id]
    if d then
        return d.v, "item", 0, (d.v == -1 and 1.0 or 0.0), (d.v == 1 and 1.0 or 0.0), d.v, id, nil, d.exp, d.note
    end
    local cr, ck = H.bestSentCategory(id)
    if cr then
        return cr.v, "category", 0, (cr.v == -1 and 1.0 or 0.0), (cr.v == 1 and 1.0 or 0.0), cr.v, nil, ck, cr.exp, cr.note
    end
    local p = S.propMap[id]
    if p then
        return p.sign, "reagent", p.hop, p.wNeg, p.wPos, p.netScore, p.viaId, p.viaKey, p.exp, p.note
    end
    return 0, "none", 0, 0.0, 0.0, 0.0, nil, nil, nil, nil
end

function H.getEffectiveSentiment(id, econKey, nowSec)
    if nowSec then
        local S = H.SENT_STATE
        if S.lastNow ~= nowSec then
            H.syncSentimentDB(nowSec, false)
        end
        if S.count > 0 and (S.propKey == nil or (econKey ~= nil and S.lastEcon ~= econKey)) then
            H.prepareSentiment(nowSec, econKey, S.lastSnapTs or nowSec, nil, S.lastLiveBank, S.lastSuppressed, false)
        end
    end
    local s, src, hop, wn, wp, net, vid, vk, exp, nt = H.resolveItemSentiment(id)
    if src == "none" then return nil end
    local r = H.SENT_SCRATCH_REC
    r.sign = s
    r.source = src
    r.direct = (src == "item")
    r.hop = hop
    r.wNeg = wn
    r.wPos = wp
    r.netScore = net
    r.viaId = vid
    r.viaKey = vk
    r.viaName = (vid and vid ~= id) and H.resolveItemName(vid, nil, H.gfm()) or nil
    r.exp = exp
    r.note = nt
    return r
end

-- Patch B3: Sell Windows / DUMP (-1) / SpotPeg / Stop-Loss Lowball Shield (+0 upvalues, +0 allocs)
function H.resolveSafeSellSpot(id, econKey, spotC, listed, numA, rec, spotSrc, suppressed)
    local rawSpotC = H.safeNum(spotC, 0) or 0
    if rawSpotC <= 0 then
        return rawSpotC, 0, false, false, nil
    end
    local depth = nil
    if spotSrc == "live_scan" and type(ns.GetSavedItemLots) == "function" then
        local okL, lots, lotAt = pcall(ns.GetSavedItemLots, id, econKey)
        local lts = H.safeNum(lotAt, 0) or 0
        local recTs = (type(rec) == "table") and (H.safeNum(rec.updatedAt or rec.at or rec.timestamp, 0) or 0) or 0
        if okL and type(lots) == "table" and #lots >= 1 and (lts <= 0 or recTs <= 0 or lts >= recTs) then
            depth = lots
        end
    else
        depth = H.readDepthFast(id, econKey, suppressed)
    end
    local hist30dC = (type(rec) == "table") and H.safeNum(rec.historical, nil) or nil
    local safeSpotC = rawSpotC
    local skipQ = 0
    local shielded = false
    if depth and #depth >= 2 then
        -- Pass hist30dC (never marketValue alone per Conflict M3) as upward-spike veto
        local sIdx, bodyP, skippedTipQ, wasBait, bodyFloor, isLowball = H.resolveDepthBodyStart(depth, listed, hist30dC, true)
        if wasBait and bodyP and bodyP > rawSpotC then
            safeSpotC = bodyP
            skipQ = skippedTipQ
            shielded = true
        elseif isLowball and bodyFloor and bodyFloor > rawSpotC then
            safeSpotC = bodyFloor
            skipQ = (type(depth[1]) == "table" and (depth[1].qty or depth[1][2])) or 1
            shielded = true
        end
    elseif not depth then
        -- Absent-DEPTH secondary downward-lowball floor (allowed by M3 ONLY when DEPTH is absent)
        local refFloorC = hist30dC or ((type(rec) == "table") and H.safeNum(rec.marketValue, nil) or nil)
        if refFloorC and refFloorC > 0 and rawSpotC <= refFloorC * 0.65
            and ((listed ~= nil and listed <= 2) or (numA ~= nil and numA <= 1)) then
            safeSpotC = floor(refFloorC * 0.85)
            skipQ = listed or 1
            shielded = true
        end
    end
    local isThinUpWick = (type(depth) == "table" and #depth == 1
        and (H.safeNum(depth[1].qty or depth[1][2], 0) or 0) <= 1
        and hist30dC ~= nil and hist30dC > 0 and rawSpotC > hist30dC * 1.80)
    return safeSpotC, skipQ, shielded, isThinUpWick, depth
end

M.ResolveSafeSellSpot = H.resolveSafeSellSpot

function H.evalSellDump(id, spotG, econKey)
    local s, src, _, wn, _, net = H.resolveItemSentiment(id)
    local sg = H.safeNum(spotG, 0) or 0
    local ek = econKey
    if (type(ek) ~= "string" or ek == "") and type(ns.GetEconomyKey) == "function" then
        local okE, resolved = pcall(ns.GetEconomyKey)
        if okE and type(resolved) == "string" and resolved ~= "" then ek = resolved end
    end
    if ek and sg > 0 then
        local parsed = (type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed)) and ns.snapshotParsed[ek] or nil
        local rec = (type(parsed) == "table" and type(parsed.items) == "table") and parsed.items[id] or nil
        local listed = (type(rec) == "table") and H.safeNum(rec.qty, nil) or nil
        local numA = (type(rec) == "table") and H.safeNum(rec.numAuctions, nil) or nil
        local safeC = H.resolveSafeSellSpot(id, ek, floor(sg * 10000.0 + 0.5), listed, numA, rec, "snapshot", false)
        if safeC and safeC > 0 then sg = safeC / 10000.0 end
    end
    if src == "item" then
        if s == -1 then
            return true, "DUMP (-1)", "bear_dump", 5, 98.0, H.roundPrice(sg * H.SENT_CFG.SELL_DUMP_UNDERCUT)
        end
        return false, nil, nil, 0, 0.0, nil
    end
    if src == "category" and s == -1 then
        return true, "DUMP (-1)", "bear_dump", 5, 98.0, H.roundPrice(sg * H.SENT_CFG.SELL_DUMP_UNDERCUT)
    end
    if src == "reagent" and s <= 0 and net < 0 and wn >= H.SENT_CFG.SELL_DUMP_WNEG then
        return true, "EXIT (~-)", "bear_dump", 5, 94.0, H.roundPrice(sg * H.SENT_CFG.SELL_DUMP_UNDERCUT)
    end
    return false, nil, nil, 0, 0.0, nil
end

function H.attachRowSentiment(row, id, gfm)
    if type(row) ~= "table" then return end
    local s, src, hop, wn, wp, net, vid, vk, exp, nt = H.resolveItemSentiment(id)
    row.sentimentSign = s
    row.sentimentSource = src
    row.sentimentHop = hop
    row.sentimentWNeg = H.roundClean(wn, 3)
    row.sentimentWPos = H.roundClean(wp, 3)
    row.sentimentNet = H.roundClean(net, 3)
    row.sentimentViaId = vid
    row.sentimentViaKey = vk
    row.sentimentViaName = (vid and vid ~= id) and H.resolveItemName(vid, nil, gfm) or nil
    row.sentimentExp = exp
    row.sentimentNote = nt
end

function H.formatSentimentTipLine(rec)
    if type(rec) ~= "table" then return nil end
    local src = rec.sentimentSource
    local sign = rec.sentimentSign or 0
    if (not src or src == "none") and sign == 0 then return nil end
    local now = H.SENT_STATE.lastNow
    if not now or now <= 0 then now = H.nowSec(nil, H.gfm()) end
    local exp = rec.sentimentExp
    local remStr = ""
    if type(exp) == "number" and exp > now then
        local remH = max(1, floor((exp - now) / 3600))
        local remD = floor(remH / 24)
        local remRemH = remH - remD * 24
        if remD > 0 then
            remStr = format(", %dd %dh left", remD, remRemH)
        else
            remStr = format(", %dh left", remH)
        end
    end
    local noteStr = (type(rec.sentimentNote) == "string" and rec.sentimentNote ~= "") and (" -- " .. rec.sentimentNote) or ""
    if src == "item" then
        local lbl = (sign > 0) and "+1 Bullish" or ((sign < 0) and "-1 Bearish" or "0 Neutral")
        return format("News Tag: %s (direct%s)%s", lbl, remStr, noteStr)
    elseif src == "category" then
        local lbl = (sign > 0) and "+1 Bullish" or "-1 Bearish"
        return format("News Tag: %s via %s preset%s%s", lbl, tostring(rec.sentimentViaKey or "category"), remStr, noteStr)
    elseif src == "reagent" then
        local wn = rec.sentimentWNeg or 0
        local wp = rec.sentimentWPos or 0
        local isNeg = (sign < 0) or ((rec.sentimentNet or 0) < 0 and wn >= wp)
        local lbl = isNeg and "~- Bearish" or "~+ Bullish"
        local pct = floor(((isNeg and wn or wp) * 100.0) + 0.5)
        local via = rec.sentimentViaName or rec.sentimentViaKey or (rec.sentimentViaId and ("Item #" .. tostring(rec.sentimentViaId))) or "reagent"
        return format("News Tag: %s via %s (%d%% of craft cost%s)%s", lbl, tostring(via), pct, remStr, noteStr)
    end
    return nil
end

-- 2-hop primary reagent-family key for LiqCap400 (<= 4 slots / <= 25% equity per reagent tree)
function H.resolvePrimaryReagentFamily(itemID, domRgId, recipesByOut)
    local cur = domRgId or itemID
    if not cur or not recipesByOut then return cur or itemID end
    local entry = recipesByOut[cur]
    if type(entry) ~= "table" then return cur end
    local rec = nil
    if entry.reagents then
        local cdSec = H.safeNum(entry.cd, 0) or 0
        if not entry.isEnchant and cdSec <= 0 then rec = entry end
    else
        for i = 1, #entry do
            local r = entry[i]
            if type(r) == "table" and not r.isEnchant and type(r.reagents) == "table" and #r.reagents > 0 then
                local cdSec = H.safeNum(r.cd, 0) or 0
                local rnm = tostring(r.name or "")
                if cdSec <= 0 and rnm:find("Transmute:", 1, true) ~= 1 then
                    rec = r
                    break
                end
            end
        end
    end
    if not rec or type(rec.reagents) ~= "table" then return cur end
    local vendTbl = type(ns.VENDOR_REAGENTS) == "table" and ns.VENDOR_REAGENTS or nil
    local bestId, bestQty = nil, -1
    for i = 1, #rec.reagents do
        local rg = rec.reagents[i]
        local rid = type(rg) == "table" and H.posInt(rg.itemID or rg.id or rg[1]) or nil
        local rq = type(rg) == "table" and (H.safeNum(rg.qty or rg.count or rg[2], 1) or 1) or 0
        if rid and rid ~= cur and not (vendTbl and type(vendTbl[rid]) == "number" and vendTbl[rid] > 0) then
            if rq > bestQty then
                bestQty = rq
                bestId = rid
            end
        end
    end
    return bestId or cur
end

function M.SetItemSentiment(itemID, sign, ttlDays, note, nowSec)
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    if not db then return false, "no_db" end
    local id = H.posInt(itemID)
    if not id then return false, "invalid_item" end
    local s = tonumber(sign)
    if s ~= -1 and s ~= 0 and s ~= 1 then return false, "invalid_sign" end
    local now = H.safeNum(nowSec, nil) or H.nowSec(nil, H.gfm())
    H.syncSentimentDB(now, true)
    local S = H.SENT_STATE
    if s == 0 then
        if type(db.gfSentiment) == "table" and not H.isSecret(db.gfSentiment) and type(db.gfSentiment.i) == "table" then
            db.gfSentiment.i[id] = nil
        end
        H.pruneEmptySentDB()
        S.rev = S.rev + 1
        S.propKey = nil
        H.syncSentimentDB(now, true)
        M.Invalidate()
        return true, "cleared"
    end
    if S.items[id] == nil and S.count >= H.SENT_CFG.MAX_TAGS then
        return false, "cap_reached"
    end
    local d = max(H.SENT_CFG.MIN_TTL_DAYS, min(H.SENT_CFG.MAX_TTL_DAYS, floor(tonumber(ttlDays) or H.SENT_CFG.DEFAULT_TTL_DAYS)))
    local exp = floor(now) + d * 86400
    local root = db.gfSentiment
    if type(root) ~= "table" or H.isSecret(root) then
        root = { v = H.SENT_CFG.SCHEMA_VER }
        db.gfSentiment = root
    else
        root.v = H.SENT_CFG.SCHEMA_VER
    end
    if type(root.i) ~= "table" or H.isSecret(root.i) then root.i = {} end
    local cn = H.cleanSentNote(note)
    root.i[id] = cn and format("%d:%d:%s", s, exp, cn) or format("%d:%d", s, exp)
    S.rev = S.rev + 1
    S.propKey = nil
    H.syncSentimentDB(now, true)
    M.Invalidate()
    return true, "saved"
end

function M.SetCategorySentiment(catKey, sign, ttlDays, note, nowSec)
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    if not db then return false, "no_db" end
    if type(catKey) ~= "string" or not H.SENT_PRESETS[catKey] then return false, "invalid_cat" end
    local s = tonumber(sign)
    if s ~= -1 and s ~= 0 and s ~= 1 then return false, "invalid_sign" end
    local now = H.safeNum(nowSec, nil) or H.nowSec(nil, H.gfm())
    H.syncSentimentDB(now, true)
    local S = H.SENT_STATE
    if s == 0 then
        if type(db.gfSentiment) == "table" and not H.isSecret(db.gfSentiment) and type(db.gfSentiment.c) == "table" then
            db.gfSentiment.c[catKey] = nil
        end
        H.pruneEmptySentDB()
        S.rev = S.rev + 1
        S.propKey = nil
        H.syncSentimentDB(now, true)
        M.Invalidate()
        return true, "cleared"
    end
    if S.cats[catKey] == nil and S.count >= H.SENT_CFG.MAX_TAGS then
        return false, "cap_reached"
    end
    local d = max(H.SENT_CFG.MIN_TTL_DAYS, min(H.SENT_CFG.MAX_TTL_DAYS, floor(tonumber(ttlDays) or H.SENT_CFG.DEFAULT_TTL_DAYS)))
    local exp = floor(now) + d * 86400
    local root = db.gfSentiment
    if type(root) ~= "table" or H.isSecret(root) then
        root = { v = H.SENT_CFG.SCHEMA_VER }
        db.gfSentiment = root
    else
        root.v = H.SENT_CFG.SCHEMA_VER
    end
    if type(root.c) ~= "table" or H.isSecret(root.c) then root.c = {} end
    local cn = H.cleanSentNote(note)
    root.c[catKey] = cn and format("%d:%d:%s", s, exp, cn) or format("%d:%d", s, exp)
    S.rev = S.rev + 1
    S.propKey = nil
    H.syncSentimentDB(now, true)
    M.Invalidate()
    return true, "saved"
end

function M.SetSentimentTag(kind, key, sign, ttlDays, note, nowSec)
    if kind == "category" or kind == "cat" or (kind == nil and type(key) == "string" and H.SENT_PRESETS[key]) then
        return M.SetCategorySentiment(key, sign, ttlDays, note, nowSec)
    end
    return M.SetItemSentiment(key, sign, ttlDays, note, nowSec)
end

function M.ClearSentimentTag(kind, key, nowSec)
    if key == nil and kind ~= nil then
        if type(kind) == "string" and H.SENT_PRESETS[kind] then
            return M.SetCategorySentiment(kind, 0, nil, nil, nowSec)
        end
        return M.SetItemSentiment(kind, 0, nil, nil, nowSec)
    end
    return M.SetSentimentTag(kind, key, 0, nil, nil, nowSec)
end

function M.ClearAllSentiment(nowSec)
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    if db then db.gfSentiment = nil end
    local now = H.safeNum(nowSec, nil) or H.nowSec(nil, H.gfm())
    local S = H.SENT_STATE
    S.rev = S.rev + 1
    S.propKey = nil
    H.syncSentimentDB(now, true)
    M.Invalidate()
    return true
end

function M.GetSentimentRev()
    return H.SENT_STATE.rev
end

function M.PrepareSentiment(nowSec, econKey, snapUpdatedAt, force)
    return H.prepareSentiment(nowSec, econKey, snapUpdatedAt, nil, nil, false, force == true)
end

function M.ResolveItemSentiment(id)
    return H.resolveItemSentiment(id)
end

function M.GetEffectiveSentiment(id, econKey, nowSec)
    return H.getEffectiveSentiment(id, econKey, nowSec)
end

function M.EvalSellDump(id, spotG, econKey)
    return H.evalSellDump(id, spotG, econKey)
end

function M.GetSentimentPresets()
    return H.SENT_PRESET_LIST
end

function M.GetSentimentState(nowSec)
    local now = H.safeNum(nowSec, nil) or H.nowSec(nil, H.gfm())
    H.syncSentimentDB(now, false)
    local S = H.SENT_STATE
    local bearCount, bullCount = 0, 0
    local itemsCopy, catsCopy = {}, {}
    for id, rec in pairs(S.items) do
        itemsCopy[id] = { v = rec.v, exp = rec.exp, note = rec.note }
        if rec.v < 0 then bearCount = bearCount + 1 elseif rec.v > 0 then bullCount = bullCount + 1 end
    end
    for ck, rec in pairs(S.cats) do
        catsCopy[ck] = { v = rec.v, exp = rec.exp, note = rec.note }
        if rec.v < 0 then bearCount = bearCount + 1 elseif rec.v > 0 then bullCount = bullCount + 1 end
    end
    return {
        rev = S.rev,
        count = S.count,
        maxTags = H.SENT_CFG.MAX_TAGS,
        bearCount = bearCount,
        bullCount = bullCount,
        propCount = S.propCount,
        items = itemsCopy,
        cats = catsCopy,
        categories = catsCopy,
        defaultTtlDays = H.SENT_CFG.DEFAULT_TTL_DAYS,
        ttlPresets = H.SENT_CFG.TTL_PRESETS,
    }
end
M.GetSentimentTags = M.GetSentimentState

---------------------------------------------------------------------------------------------------
-- 2. Cache Key, Strict Live Spot, 7D Reference, Velocity & Item Class Guards
---------------------------------------------------------------------------------------------------
function H.buildCacheKey(econKey, now, hasNowOverride, suppressed, snapUpdatedAt, parsedItems, liveBank, provenOnly, includeBoE, maxPosG, includeLiveDip, bankrollG, recipeScope)
    local itemsRef = tostring(parsedItems or "")
    local bankRef = tostring(liveBank or "")
    local liveScannedAt = (type(liveBank) == "table" and H.safeNum(liveBank._scannedAt, 0)) or 0
    local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource()) or "auto"
    local priceRev = 0
    if type(ns.GetPriceDataRevision) == "function" then
        local ok, v = pcall(ns.GetPriceDataRevision)
        if ok then priceRev = H.safeNum(v, 0) or 0 end
    elseif type(ns.GetEffectivePriceVersion) == "function" then
        local ok, v = pcall(ns.GetEffectivePriceVersion)
        if ok then priceRev = H.safeNum(v, 0) or 0 end
    end
    local invVer = (ns.Analytics and ns.Analytics.Inventory and H.safeNum(ns.Analytics.Inventory.version, 0)) or 0
    local ownRev = (ns.app and H.safeNum(ns.app.ownershipRev, 0)) or 0
    local accVer = 0
    if ns.Analytics and ns.Analytics.Store then
        accVer = H.safeNum(ns.Analytics.Store.accountingVersion, nil)
            or H.safeNum(ns.Analytics.Store.version, 0) or 0
    end
    local stockMutRev = (ns.StockPortfolioModel and H.safeNum(ns.StockPortfolioModel._mutationRev, 0)) or 0
    local sentRev = H.prepareSentiment(now, econKey, snapUpdatedAt, parsedItems, liveBank, suppressed, false)
    local ahNet = H.resolveAhNet(econKey, H.gfm())
    local ahCut = 1.0 - ahNet
    local timeBucket
    if hasNowOverride then
        timeBucket = floor(now)
    else
        timeBucket = floor(now / 300)
    end
    local boeLoaded = (type(ns.BoECatalog) == "table" and type(ns.BoECatalog.IsLoaded) == "function" and ns.BoECatalog.IsLoaded() == true) and 1 or 0
    local effScope = H.normalizeRecipeScope(recipeScope)
    if effScope ~= "all" then
        local _, hasP = H.resolvePlayerProfsOnce()
        if not hasP then effScope = "all" end
    end
    local profRev = (ns.app and H.safeNum(ns.app.profRev, 0)) or 0
    local baseKey = format("%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%d|%d|%d",
        tostring(econKey),
        tostring(snapUpdatedAt or 0),
        tostring(liveScannedAt),
        tostring(priceMode),
        itemsRef,
        tostring(priceRev),
        tostring(invVer),
        tostring(ownRev),
        tostring(accVer),
        tostring(stockMutRev),
        tostring(timeBucket),
        tostring(suppressed and 1 or 0),
        bankRef,
        floor(ahCut * 1000 + 0.5),
        boeLoaded,
        sentRev)
    return format("%s|%d|%d|%d|%d|%d|%s|%d",
        baseKey,
        provenOnly and 1 or 0,
        includeBoE and 1 or 0,
        floor((H.safeNum(maxPosG, provenOnly and 400 or 1000) or (provenOnly and 400 or 1000)) + 0.5),
        includeLiveDip and 1 or 0,
        floor((H.safeNum(bankrollG, 0) or 0) + 0.5),
        effScope,
        profRev), baseKey
end

function H.readStrictLiveSpot(id, econKey, parsedItems, liveBank, suppressed, snapUpdatedAt)
    local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource()) or "auto"
    local snapRec = nil
    local hasSnapEntry = false
    if not suppressed then
        if type(parsedItems) == "table" then
            snapRec = parsedItems[id]
            if type(snapRec) == "table" then
                hasSnapEntry = true
            end
        elseif ns.Pricing and type(ns.Pricing.GetItemSnapshotLatest) == "function" then
            local ok, rec = pcall(ns.Pricing.GetItemSnapshotLatest, id, econKey)
            if ok and type(rec) == "table" then
                snapRec = rec
                hasSnapEntry = true
            end
        end
    end

    if hasSnapEntry then
        local rawSts = H.safeNum(snapRec.updatedAt, nil)
        local sts = (rawSts and rawSts > 0) and rawSts or (H.safeNum(snapUpdatedAt, 0) or 0)
        -- Check liveBank first whenever priceMode allows live data and live scan is strictly newer (or live_ah mode)
        if priceMode ~= "snapshot" and type(liveBank) == "table" then
            local lrec = liveBank[id] or liveBank[tostring(id)]
            if type(lrec) == "table" and not H.isSecret(lrec) then
                local lts = H.safeNum(lrec.at or lrec.timestamp or lrec.updatedAt or liveBank._scannedAt, 0) or 0
                if priceMode == "live_ah" or lts > sts then
                    if lrec.absent == true then
                        return nil, 0, nil, snapRec, nil
                    end
                    local lp = H.safeNum(lrec.price or lrec.minBuyout, nil)
                    local lq = H.safeNum(lrec.listed or lrec.qty, nil)
                    if lp and lp > 0 and lq and lq > 0 then
                        local numA = H.safeNum(lrec.numAuctions, nil)
                        local useRec = lrec
                        if (lrec.marketValue == nil and snapRec.marketValue ~= nil)
                            or (lrec.historical == nil and snapRec.historical ~= nil)
                            or lrec.minBuyout ~= lp then
                            useRec = {
                                minBuyout = lp,
                                qty = floor(lq + 0.5),
                                numAuctions = numA,
                                marketValue = lrec.marketValue or snapRec.marketValue,
                                historical = lrec.historical or snapRec.historical,
                                at = (lts > 0 and lts or nil),
                                updatedAt = (lts > 0 and lts or sts),
                                source = "live_scan",
                            }
                        end
                        return lp, floor(lq + 0.5), numA, useRec, "live_scan"
                    end
                    return nil, 0, nil, snapRec, nil
                end
            end
        end
        if priceMode ~= "live_ah" then
            local mb = H.safeNum(snapRec.minBuyout, nil)
            local qty = H.safeNum(snapRec.qty, nil)
            if mb and mb > 0 and qty and qty > 0 then
                local numA = H.safeNum(snapRec.numAuctions, nil)
                return mb, floor(qty + 0.5), numA, snapRec, (type(snapRec.source) == "string" and snapRec.source or "snapshot")
            end
        end
        return nil, 0, nil, snapRec, nil
    end

    if priceMode ~= "snapshot" and type(liveBank) == "table" then
        local lrec = liveBank[id] or liveBank[tostring(id)]
        if type(lrec) == "table" and not H.isSecret(lrec) and not lrec.absent then
            local lp = H.safeNum(lrec.price or lrec.minBuyout, nil)
            local lq = H.safeNum(lrec.listed or lrec.qty, nil)
            if lp and lp > 0 and lq and lq > 0 then
                return lp, floor(lq + 0.5), H.safeNum(lrec.numAuctions, nil), lrec, "live_scan"
            end
        end
    end

    return nil, 0, nil, nil, nil
end

function H.calcRef7d(id, econKey, rec, spotC, suppressed, apply30dCap, spotTs, noSpotBlend)
    local entries = SCRATCH.entries
    local pool = SCRATCH.entryPool
    local nEntries = 0
    local seenDays = nil
    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotHist7d) == "function" then
        local okH, h7 = pcall(ns.Pricing.GetItemSnapshotHist7d, id, econKey)
        if okH and type(h7) == "table" and type(h7.prices) == "table" then
            seenDays = {}
            for d, p in pairs(h7.prices) do
                local nd = (type(d) == "number" and d == d and d > 0) and d or H.safeNum(d, nil)
                local np = (type(p) == "number" and p == p and p > 0) and p or H.safeNum(p, nil)
                if nd and nd > 0 and np and np > 0 then
                    local fd = floor(nd)
                    if not seenDays[fd] then
                        seenDays[fd] = true
                        nEntries = nEntries + 1
                        local slot = pool[nEntries]
                        if not slot then
                            slot = { d = 0, p = 0 }
                            pool[nEntries] = slot
                        end
                        slot.d = fd
                        slot.p = np
                        entries[nEntries] = slot
                    end
                end
            end
        end
    end

    -- Fallback / supplement from persisted db.ahDaily via MarketScan.ReadDaily (essential when snapshots are suppressed/absent)
    if ns.MarketScan and type(ns.MarketScan.ReadDaily) == "function" then
        local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
        local ahDaily = db and type(db.ahDaily) == "table" and not H.isSecret(db.ahDaily) and db.ahDaily or nil
        local dailyBank = (ahDaily and econKey and type(ahDaily[econKey]) == "table" and not H.isSecret(ahDaily[econKey])) and ahDaily[econKey] or nil
        local dailyRaw = dailyBank and (dailyBank[id] or dailyBank[tostring(id)]) or nil
        if dailyRaw ~= nil and not H.isSecret(dailyRaw) then
            local okD, dList = pcall(ns.MarketScan.ReadDaily, dailyRaw)
            if okD and type(dList) == "table" and #dList > 0 then
                seenDays = seenDays or {}
                for i = 1, #dList do
                    local b = dList[i]
                    if type(b) == "table" then
                        local nd = H.safeNum(b.d or b.day, nil)
                        local np = H.safeNum(b.lastP or b.price or b.obsP or b.minP or b.avg or b.last or b.min, nil)
                        if nd and nd > 0 and np and np > 0 then
                            local fd = floor(nd)
                            if not seenDays[fd] then
                                seenDays[fd] = true
                                nEntries = nEntries + 1
                                local slot = pool[nEntries]
                                if not slot then
                                    slot = { d = 0, p = 0 }
                                    pool[nEntries] = slot
                                end
                                slot.d = fd
                                slot.p = np
                                entries[nEntries] = slot
                            end
                        end
                    end
                end
            end
        end
    end

    local trimE = nEntries + 1
    while entries[trimE] ~= nil do
        entries[trimE] = nil
        trimE = trimE + 1
    end
    if nEntries > 1 then
        tsort(entries, H.cmpDayDesc)
    end

    local med7RawC = nil
    local lo7C, hi7C = nil, nil
    local usedCount = 0
    local trend7dPct = nil
    local dayDropPct = 0.0
    if nEntries >= 2 then
        local take = min(7, nEntries)
        local prices = SCRATCH.prices
        local lo, hi = entries[1].p, entries[1].p
        for i = 1, take do
            local p = entries[i].p
            prices[i] = p
            if p < lo then lo = p end
            if p > hi then hi = p end
        end
        med7RawC = H.medianOf(prices, take)
        lo7C = lo
        hi7C = hi
        local md = ns.MarketDefense
        if take >= 3 and md and type(md.NormalizeSeriesInto) == "function" then
            local nOut = SCRATCH.normOut
            md.NormalizeSeriesInto(nOut, prices, take, false, false)
            if nOut.lowerFence and nOut.lowerFence > lo7C then lo7C = nOut.lowerFence end
            if nOut.upperFence and nOut.upperFence < hi7C then hi7C = nOut.upperFence end
            if lo7C > hi7C then lo7C, hi7C = lo, hi end
        end
        usedCount = take
        if usedCount >= 4 then
            local mid = floor(usedCount / 2)
            local late = SCRATCH.late
            local early = SCRATCH.early
            for i = 1, mid do
                late[i] = entries[i].p
            end
            local earlyN = 0
            for i = mid + 1, usedCount do
                earlyN = earlyN + 1
                early[earlyN] = entries[i].p
            end
            local medLate = H.medianOf(late, mid)
            local medEarly = H.medianOf(early, earlyN)
            if medLate and medEarly and medEarly > 0 then
                trend7dPct = H.roundClean(((medLate - medEarly) / max(1, medEarly)) * 100.0, 2)
            end
        end
    else
        local mv = rec and H.safeNum(rec.marketValue, nil) or nil
        if mv and mv > 0 then
            med7RawC = mv
        elseif nEntries == 1 then
            if (not noSpotBlend) and spotC and spotC > 0 then
                med7RawC = (entries[1].p + spotC) * 0.5
            else
                med7RawC = entries[1].p
            end
            usedCount = 1
        end
    end

    -- Day-over-day drop requires an actual recent prior day (entries[k].d < spotDay and gap <= 2 days)
    if spotC and spotC > 0 and nEntries >= 1 then
        local refTs = H.safeNum(spotTs, nil)
        local spotDay = (refTs and refTs > 0) and floor(refTs / 86400) or entries[1].d
        local prevDayP = nil
        for k = 1, nEntries do
            local ed = entries[k].d
            if ed < spotDay then
                if (spotDay - ed) <= 2 then
                    prevDayP = entries[k].p
                end
                break
            end
        end
        if prevDayP and prevDayP > 0 then
            dayDropPct = H.roundClean(((spotC - prevDayP) / max(1, prevDayP)) * 100.0, 2)
        end
    end

    local hist30dC = rec and H.safeNum(rec.historical, nil) or nil
    if hist30dC and hist30dC <= 0 then hist30dC = nil end

    -- Active-economy TSM market bundle fallback when 7D median or 30D historical is still missing
    if ((not med7RawC or med7RawC <= 0) or not hist30dC)
        and H.isActiveEcon(econKey)
        and type(ns.QueryTSMMarketBundle) == "function" then
        local okT, tsm = pcall(ns.QueryTSMMarketBundle, id)
        if okT and type(tsm) == "table" and not H.isSecret(tsm) then
            if not med7RawC or med7RawC <= 0 then
                local tm = H.safeNum(tsm.marketValue, nil)
                if tm and tm > 0 then med7RawC = tm end
            end
            if not hist30dC then
                local th = H.safeNum(tsm.historical, nil)
                if th and th > 0 then hist30dC = th end
            end
        end
    end

    if (not med7RawC or med7RawC <= 0) and hist30dC then
        med7RawC = hist30dC
    end

    local med7C = med7RawC
    local isCapped30d = false
    if apply30dCap ~= false and med7C and med7C > 0 and hist30dC and hist30dC > 0 then
        local capC = hist30dC * 1.30
        if med7C > capC then
            med7C = capC
            isCapped30d = true
        end
    end

    return med7C, hist30dC, lo7C, hi7C, usedCount, trend7dPct, dayDropPct, isCapped30d
end

function H.resolveVelocityReader()
    local pr = ns.Pricing
    if type(pr) ~= "table" then return nil end
    local pub = pr.GetItemSnapshotVelocity
    local def = pr._defaultGetItemSnapshotVelocity
    if type(pr.GetItemSnapshotVelocityRaw) == "function" and (pub == nil or def == nil or pub == def) then
        return pr.GetItemSnapshotVelocityRaw
    end
    if type(pub) == "function" then
        return pub
    end
    return nil
end

function H.resolveDepthReader()
    local pr = ns.Pricing
    if type(pr) ~= "table" then return nil end
    if type(pr.GetItemSnapshotDepth) == "function" then
        return pr.GetItemSnapshotDepth
    end
    if type(pr.GetItemSnapshotDepthRaw) == "function" then
        return pr.GetItemSnapshotDepthRaw
    end
    return nil
end

function H.readVelocity(id, econKey, listed, hasRealmVelocity, suppressed, ctx)
    if not suppressed then
        local velFn = (ctx ~= nil) and ctx.velFn or H.resolveVelocityReader()
        if type(velFn) == "function" then
            local okV, vel = pcall(velFn, id, econKey, true)
            if okV and type(vel) == "table" then
                local conf = H.safeNum(vel.confidence, nil)
                local obsH = H.safeNum(vel.obsHours or vel.spanHours, nil)
                if (conf ~= nil and conf <= 0) or (obsH ~= nil and obsH > 0 and obsH < 3) then
                    return 0.0, "collecting", vel
                end
                local ed = H.safeNum(vel.estDailySold, 0) or 0
                if ed < 0 then ed = 0 end
                return max(0.0, ed), "live", vel
            end
        end
    end
    local canCheckLocal = true
    if ctx ~= nil then
        if ctx.hasLocalHistory ~= true then
            canCheckLocal = false
        elseif type(ctx.localHistBank) == "table" and ctx.localHistBank[id] == nil then
            canCheckLocal = false
        end
    end
    if canCheckLocal and ns.MarketScan and type(ns.MarketScan.GetLocalVelocity) == "function" then
        local okL, lv = pcall(ns.MarketScan.GetLocalVelocity, id, econKey)
        if okL and type(lv) == "table" then
            local pairsCount = H.safeNum(lv.scanPairs, 0) or 0
            local lEst = H.safeNum(lv.clearsPerDay, nil)
            if pairsCount >= 2 and lEst ~= nil and lEst >= 0 then
                if pairsCount < 4 or lv.confidence ~= "High" then
                    lEst = min(lEst, max(5.0, (listed or 1) * 1.5))
                end
                return max(0.0, lEst), "local_scan", lv
            end
        end
    end
    if H.isActiveEcon(econKey) and type(ns.QueryTSMMarketBundle) == "function" then
        local okT, tsm = pcall(ns.QueryTSMMarketBundle, id)
        if okT and type(tsm) == "table" and not H.isSecret(tsm) then
            local rSold = H.safeNum(tsm.regionSoldPerDay, nil)
            if rSold and rSold > 0 then
                return rSold, "tsm_region", nil
            end
        end
    end
    if hasRealmVelocity then
        local truncated = false
        if ctx ~= nil and ctx.velocityTruncated ~= nil then
            truncated = (ctx.velocityTruncated == true)
        elseif (not suppressed) and ns.Pricing and type(ns.Pricing.GetSnapshotMeta) == "function" then
            local okM, sm = pcall(ns.Pricing.GetSnapshotMeta, econKey, true)
            if okM and type(sm) == "table" and sm.velocityTruncated == true then
                truncated = true
            end
        end
        return 0.0, truncated and "no_data" or "observed_zero", nil
    end
    local fb = min(10.0, max(0, listed or 0) * 0.20)
    return fb, "listing_proxy", nil
end

function H.resolveClassMeta(id)
    local dm = type(ns.DE_ITEM_META) == "table" and ns.DE_ITEM_META[id] or nil
    local it = type(ns.ITEMS) == "table" and ns.ITEMS[id] or nil
    local pk = type(ns.DE_EQUIP_PACKED) == "table" and ns.DE_EQUIP_PACKED[id] or nil

    local cls = (type(ns.ITEM_CLASS) == "table" and type(ns.ITEM_CLASS[id]) == "number") and ns.ITEM_CLASS[id] or nil
    if cls == nil then
        cls = (dm and type(dm.c) == "number" and dm.c)
            or (it and type(it.classID) == "number" and it.classID)
            or (pk and ((floor(pk / 4096) % 2 == 1) and 4 or 2))
            or nil
    end
    if cls == nil and type(ns.ResolveItemClassID) == "function" then
        local ok, c = pcall(ns.ResolveItemClassID, id)
        if ok and type(c) == "number" then cls = c end
    end

    local sub = (dm and type(dm.sc) == "number" and dm.sc)
        or (pk and (floor(pk / 8192) % 32))
        or nil
    local quality = (dm and type(dm.q) == "number" and dm.q)
        or (pk and (pk % 8))
        or nil

    if cls == 15 and (sub == nil or quality == nil) then
        local instFn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
        if sub == nil and type(instFn) == "function" then
            local okI, _, _, _, _, _, _, infoSub = pcall(instFn, id)
            if okI then sub = H.safeNum(infoSub, nil) end
        end
        local infoFn = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
        if quality == nil and type(infoFn) == "function" then
            local okG, _, _, infoQ = pcall(infoFn, id)
            if okG then quality = H.safeNum(infoQ, nil) end
        end
    end

    return cls, sub, quality, it
end

local isItemTradeable = H.isItemTradeable

function H.isAllowedBuyItem(id, spotC, totalRealmItems)
    local cls, sub, quality, it = H.resolveClassMeta(id)
    -- Strictly exclude Weapons (2), Armor (4), Recipes (9), Quest (12) early
    if cls == 2 or cls == 4 or cls == 9 or cls == 12 then
        return false, cls, sub, quality
    end
    if not isItemTradeable(id, it) then
        return false, cls, sub, quality
    end

    -- Exclude Forever Craftsman's Writs (IDs 264011..264200 with sell==1 or "Writ" name)
    if id >= 264011 and id <= 264200 then
        local nm = (type(it) == "table" and type(it.name) == "string" and it.name)
            or (type(ns.ITEM_NAMES_BY_ID) == "table" and ns.ITEM_NAMES_BY_ID[id])
            or ""
        if (type(it) == "table" and it.sell == 1) or nm:find("Writ", 1, true) ~= nil then
            return false, cls, sub, quality
        end
    end
    if type(it) == "table" and it.sell == 1 and cls == 0 then
        local hasRec = (type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT[id] ~= nil)
        if not hasRec and type(it.name) == "string" and it.name:find("Writ", 1, true) ~= nil then
            return false, cls, sub, quality
        end
    end

    -- Exclude NPC-sold items (live GetVendorBuyPrice / vendorPrice / VENDOR_REAGENTS, NEVER DB2 nominal ITEMS.buy!)
    local staticVendC = (type(ns.VENDOR_REAGENTS) == "table" and type(ns.VENDOR_REAGENTS[id]) == "number" and ns.VENDOR_REAGENTS[id])
        or (type(it) == "table" and type(it.vendorPrice) == "number" and it.vendorPrice)
        or nil
    local vendBuyC = staticVendC
    if type(ns.GetVendorBuyPrice) == "function" then
        local okV, vb = pcall(ns.GetVendorBuyPrice, id, staticVendC, false)
        local nvb = okV and H.safeNum(vb, nil) or nil
        if nvb and nvb > 0 then vendBuyC = nvb end
    end
    if vendBuyC and vendBuyC > 0 and spotC >= vendBuyC * 0.90 then
        return false, cls, sub, quality
    end

    if cls == 15 then
        if sub == 0 or quality == 0 then
            return false, cls, sub, quality
        end
        return true, cls, sub, quality
    end
    if cls == 0 or cls == 1 or cls == 5 or cls == 6 or cls == 7 then
        return true, cls, sub, quality
    end
    if cls == nil then
        if (totalRealmItems or 0) >= 60 then
            return false, cls, sub, quality
        end
        return true, cls, sub, quality
    end
    return false, cls, sub, quality
end

function H.buildActiveCalendarHints(calendar)
    local activeSectors, activeSyms = {}, {}
    local activeLabel = nil
    if type(calendar) ~= "table" then
        return activeSectors, activeSyms, nil
    end
    for i = 1, #calendar do
        local ev = calendar[i]
        if type(ev) == "table" then
            local id = ev.id or ""
            local diff = H.safeNum(ev.diffSec, 1e18) or 1e18
            local isLive = ev.isLive == true
            local active = false
            if id == "tier1_launch" and (isLive or diff <= 7 * 86400) then active = true
            elseif id == "weekly_reset" and (isLive or diff <= 72 * 3600) then active = true
            elseif id == "prime_raid_night" and (isLive or diff <= 24 * 3600) then active = true
            elseif isLive then active = true
            elseif id == "darkmoon_faire" and diff <= 48 * 3600 then active = true
            elseif id == "winter_veil" and diff <= 5 * 86400 then active = true
            elseif (id == "stv_fishing" or id == "weekend_raid_writ") and diff <= 48 * 3600 then active = true
            end
            if active then
                if not activeLabel then
                    local pfx = H.friendlyEventPrefix(id)
                    local cd = isLive and "LIVE" or tostring(ev.countdown or "")
                    if cd ~= "" then
                        activeLabel = format("%s (%s)", pfx, cd)
                    else
                        activeLabel = pfx
                    end
                end
                if type(ev.tickers) == "table" then
                    for j = 1, #ev.tickers do
                        activeSyms[ev.tickers[j]] = true
                    end
                end
                if type(ev.sectorList) == "table" then
                    for j = 1, #ev.sectorList do
                        activeSectors[ev.sectorList[j]] = true
                    end
                end
            end
        end
    end
    return activeSectors, activeSyms, activeLabel
end

---------------------------------------------------------------------------------------------------
-- 3. Plain-English Tooltip Line Builders (Zero WoW Escapes, Zero Jargon)
---------------------------------------------------------------------------------------------------
local function formatTop20VelocityTag(row)
    local vs = row.velSource
    if vs == "live" then
        local obsH = H.safeNum(row.velObsHours, nil)
        local winTag = "7d avg"
        if obsH and obsH > 0 and obsH < 24 then
            winTag = format("Day 1 (%dh)", max(1, floor(obsH + 0.5)))
        elseif row.velIsNew == true and obsH and obsH >= 24 then
            winTag = format("New %.1fd", obsH / 24.0)
        elseif obsH and obsH > 0 then
            if obsH >= 144 then
                winTag = "7d avg"
            elseif obsH >= 24 then
                winTag = format("%.1fd", obsH / 24.0)
            end
        end
        return "AH Snap Est.", winTag
    elseif vs == "observed_zero" then
        return "AH Snap 0", "7d avg"
    elseif vs == "local_scan" then
        return "Local Scan", "local scans"
    elseif vs == "tsm_region" then
        return "TSM Region", "region avg"
    end
    return nil, nil
end

function H.buildBuyTipLines(row)
    local lines = {}
    local ahNet = H.safeNum(row.ahNet, nil) or 0.95
    local cutPct = row.ahCutPct or floor((1.0 - ahNet) * 100.0 + 0.5)
    local vs1 = H.roundClean(row.vsMed7Pct ~= nil and row.vsMed7Pct or (row.vs7dPct or 0), 1)
    local vsSign = ""
    if vs1 > 0 then vsSign = "+" end
    local refLabel = row.isCapped30d and "7D Median (30D Cap)" or "7D Median"
    lines[#lines + 1] = format("Lowest Ask: %s  |  %s: %s (%s%.1f%%)",
        H.fmtPriceG(row.spotG), refLabel, H.fmtPriceG(row.med7G or row.mkt7dG), vsSign, vs1)

    local techTxt = tostring(row.tech1HVerdict or "NO DATA")
    local trendStr = "N/A"
    if row.trend7dPct ~= nil then
        local tr1 = H.roundClean(row.trend7dPct, 1)
        local trSign = ""
        if tr1 > 0 then trSign = "+" end
        trendStr = format("%s%.1f%%", trSign, tr1)
    end
    lines[#lines + 1] = format("1H Signal: %s  |  7D Trend: %s", techTxt, trendStr)

    local vs = row.velSource
    local srcShort, winTag = formatTop20VelocityTag(row)
    local addSnapNote = false
    if srcShort then
        lines[#lines + 1] = format("AH Supply: %d listed  |  Est. Demand: %.1f/day (%s, %s; %.2fx turnover)",
            row.listed or 0, row.estDailySold or 0, srcShort, winTag, row.demSup or 0)
        addSnapNote = (vs == "live" or vs == "observed_zero")
    elseif vs == "collecting" then
        local obsH = max(1, floor((H.safeNum(row.velObsHours, 1) or 1) + 0.5))
        lines[#lines + 1] = format("AH Supply: %d listed  |  Est. Demand: Building day 1 (%dh)",
            row.listed or 0, obsH)
    else
        lines[#lines + 1] = format("AH Supply: %d listed  |  Est. Demand: N/A (supply-ranked; no hourly sales feed)",
            row.listed or 0)
    end
    lines[#lines + 1] = format("Daily Market Volume: %s  |  Opportunity Score: %.1f/100",
        H.fmtCompactG(row.turnoverG or 0), H.roundClean(row.score or 0, 1))

    if row.flipNetG and row.flipNetG >= 1.0 and (row.flipQty or 0) >= 3 and (row.flipRoiPct or 0) >= 6.0 then
        local truncSuffix = ""
        if row.isResetTruncated then truncSuffix = "+" end
        lines[#lines + 1] = format("Flip Window: Buy %d%s units for %s, resell near 7D median for +%s net (%.1f%% return after %d%% fee & deposit)",
            row.flipQty, truncSuffix, H.fmtCompactG(row.flipResetCostG or 0), H.fmtCompactG(row.flipNetG), H.roundClean(row.flipRoiPct or 0, 1), cutPct)
    end
    if row.craftCostG and row.craftCostG > 0 then
        if row.craftIsCooldown then
            lines[#lines + 1] = format("Cooldown Recipe Mats: %s (cooldown-gated, excluded from craft floor)",
                H.fmtPriceG(row.craftCostG))
        elseif row.belowCraftPct ~= nil then
            lines[#lines + 1] = format("Craft Floor: Material cost is %s (lowest ask is %.1f%% below craft cost)",
                H.fmtPriceG(row.craftCostG), H.roundClean(abs(row.belowCraftPct), 1))
        else
            lines[#lines + 1] = format("Live Craft Cost: %s", H.fmtPriceG(row.craftCostG))
        end
    end
    if row.atVendorFloor and (row.vendorSellG or 0) > 0 then
        lines[#lines + 1] = format("Vendor Floor: NPC vendors pay %s (very low downside risk)",
            H.fmtPriceG(row.vendorSellG))
    end
    if row.vendorCapG and row.vendorCapG > 0 then
        lines[#lines + 1] = format("NPC Vendor Cap: %dg (net resale ceiling %s after %d%% AH fee)",
            floor(row.vendorCapG + 0.5), H.fmtPriceG(row.vendorCapG * ahNet), cutPct)
    end
    if row.catalystBias and row.catalystBias ~= "NONE" then
        lines[#lines + 1] = format("Upcoming Event: %s (%s)",
            tostring(row.catalystTitle or row.catalystEventId or "Event"),
            tostring(row.catalystCountdown or ""))
    end
    local sentLine = H.formatSentimentTipLine(row)
    if sentLine then
        lines[#lines + 1] = sentLine
    end
    if addSnapNote then
        lines[#lines + 1] = "Velocity Note: Hourly Blizzard AH snapshot estimate (no official sales log; intra-hour trades unseen)."
    end
    return lines
end

function H.buildSellTipLines(row)
    local lines = {}
    local parts = {}
    local readyBags = row.readyBags
    if readyBags == nil then readyBags = max(0, (row.bags or 0) - (row.boundBags or 0)) end
    local readyBank = row.readyBank
    if readyBank == nil then readyBank = max(0, (row.bank or 0) - (row.boundBank or 0)) end
    if readyBags > 0 then parts[#parts + 1] = format("%d bags", readyBags) end
    if readyBank > 0 then parts[#parts + 1] = format("%d bank", readyBank) end
    if (row.mail or 0) > 0 then parts[#parts + 1] = format("%d mail", row.mail) end
    if (row.inTransit or 0) > 0 then parts[#parts + 1] = format("%d in transit", row.inTransit) end
    if (row.ah or 0) > 0 then parts[#parts + 1] = format("%d listed", row.ah) end
    local locStr = (#parts > 0) and (" (" .. tconcat(parts, ", ") .. ")") or ""
    local boundTot = (row.boundBags or 0) + (row.boundBank or 0)
    local boundNote = (boundTot > 0) and format(" | %d soulbound excluded", boundTot) or ""
    lines[#lines + 1] = format("Your Stock: %d tradable%s%s", row.qty or 0, locStr, boundNote)

    local ahNet = H.safeNum(row.ahNet, nil) or 0.95
    local cutPct = row.ahCutPct or floor((1.0 - ahNet) * 100.0 + 0.5)
    lines[#lines + 1] = format("Lowest Ask: %s  |  Net After %d%% Fee: %s each (%s total)",
        H.fmtPriceG(row.spotG), cutPct, H.fmtPriceG(row.netUnitG), H.fmtCompactG(row.netStackG or 0))

    if row.mkt7dG and row.mkt7dG > 0 then
        local vs1 = H.roundClean(row.vs7dPct or 0, 1)
        local vsSign = ""
        if vs1 > 0 then vsSign = "+" end
        local rngStr = ""
        if row.rangePct7d ~= nil then
            rngStr = format("  |  %.0f%% of 7D range", H.roundClean(row.rangePct7d, 0))
        end
        lines[#lines + 1] = format("7-Day Avg: %s (%s%.1f%%)%s",
            H.fmtPriceG(row.mkt7dG), vsSign, vs1, rngStr)
    end

    local vs = row.velSource
    local srcShort, winTag = formatTop20VelocityTag(row)
    local addSnapNote = false
    if srcShort then
        lines[#lines + 1] = format("AH Supply: %d listed  |  Est. Sales: %.1f/day (%s, %s)  |  Window Score: %.1f/100",
            row.listed or 0, row.estDailySold or 0, srcShort, winTag, H.roundClean(row.score or 0, 1))
        addSnapNote = (vs == "live" or vs == "observed_zero")
    elseif vs == "collecting" then
        local obsH = max(1, floor((H.safeNum(row.velObsHours, 1) or 1) + 0.5))
        lines[#lines + 1] = format("AH Supply: %d listed  |  Est. Sales: Building day 1 (%dh)  |  Window Score: %.1f/100",
            row.listed or 0, obsH, H.roundClean(row.score or 0, 1))
    else
        lines[#lines + 1] = format("AH Supply: %d listed  |  Est. Sales: N/A (no hourly sales feed)  |  Window Score: %.1f/100",
            row.listed or 0, H.roundClean(row.score or 0, 1))
    end

    if row.isFreeManual then
        lines[#lines + 1] = format("Avg Cost: Free (0g manual)  |  Est. Net Profit: +%s",
            H.fmtCompactG(row.netStackG or 0))
    elseif row.gakG ~= nil and row.gakG > 0 then
        local srcLbl = "recorded"
        if row.gakSource == "manual" then srcLbl = "manual"
        elseif row.gakSource == "ledger" then srcLbl = "purchase ledger"
        elseif row.gakSource == "smart_avg" then srcLbl = "recent buy avg"
        elseif row.gakSource == "avg_buy" then srcLbl = "buy history"
        end
        lines[#lines + 1] = format("Avg Cost (%s): %s  |  Break-Even Sell: %s",
            srcLbl, H.fmtPriceG(row.gakG), H.fmtPriceG(row.breakEvenSellG or 0))
        if row.netProfitTotalG ~= nil and row.netProfitPct ~= nil then
            local npTot = H.roundClean(row.netProfitTotalG, 2)
            if abs(npTot) < 0.005 then npTot = 0.0 end
            local pSign = ""
            if npTot > 0 then pSign = "+"
            elseif npTot < 0 then pSign = "-" end
            local np1 = H.roundClean(row.netProfitPct, 1)
            local pctSign = ""
            if np1 > 0 then pctSign = "+" end
            lines[#lines + 1] = format("Est. Net Profit: %s%s (%s%.1f%%)",
                pSign, H.fmtCompactG(abs(npTot)), pctSign, np1)
        end
    else
        lines[#lines + 1] = "Avg Cost: Not recorded (farmed or pre-ledger stock)"
    end

    if row.isBearDump then
        local dp = row.dumpPriceG or H.roundPrice((row.spotG or 0) * 0.98)
        if row.dumpKind == "direct" then
            lines[#lines + 1] = format("Bearish News Alert: Undercut -2%% at %s (refresh every 4h) to exit before oversupply drop.",
                H.fmtPriceG(dp))
        else
            lines[#lines + 1] = format("Reagent Shock Alert: %.0f%% of craft cost tagged -1 -- undercut -2%% at %s to exit fast.",
                (row.sentimentWNeg or 0) * 100.0, H.fmtPriceG(dp))
        end
    elseif row.isTimeExit144 then
        local dp = row.dumpPriceG or H.roundPrice((row.spotG or 0) * 0.98)
        lines[#lines + 1] = format("Hold Limit (%.1fd / 7d max): Undercut -2%% at %s to free locked gold.",
            (row.holdAgeH or 144.0) / 24.0, H.fmtPriceG(dp))
    elseif row.isAgeWarn72 then
        lines[#lines + 1] = format("Hold Warning (%.1fd held, >= 72h): Prioritize selling soon to keep gold turning.",
            (row.holdAgeH or 72.0) / 24.0)
    else
        local sentLine = H.formatSentimentTipLine(row)
        if sentLine then
            lines[#lines + 1] = sentLine
        end
    end
    if row.isAtCap and row.vendorCapG and row.vendorCapG > 0 then
        lines[#lines + 1] = format("NPC Cap Alert: At or above %dg NPC vendor price -- strong exit window.",
            floor(row.vendorCapG + 0.5))
    elseif row.catalystBias and row.catalystBias ~= "NONE" then
        lines[#lines + 1] = format("Event Window: %s (%s)",
            tostring(row.catalystTitle or row.catalystEventId or "Event"),
            tostring(row.catalystCountdown or ""))
    end
    if row.wickShieldActive == true then
        lines[#lines + 1] = format("Wick Shield: Skipped %du lowball at %s -> anchored exit to %s (Ask #2).",
            row.wickSkippedQty or 1, H.fmtPriceG(row.rawAsk1G or 0), H.fmtPriceG(row.safeSpotG or row.spotG or 0))
    end
    if row.isThinUpWick == true then
        lines[#lines + 1] = format("Thin Ask Notice: Only 1 unit listed at %s -- price near body to avoid relist fees.",
            H.fmtPriceG(row.spotG or 0))
    end
    if row.compTier == "WAR" or row.compTier == "CRWD" then
        lines[#lines + 1] = format("Competition: %d active listings (%.1fd supply, %s) -- undercut pressure elevated.",
            row.numAuctions or 1, H.roundClean(row.daysOfSupply or 0.0, 1), tostring(row.compTier))
    end
    if addSnapNote then
        lines[#lines + 1] = "Velocity Note: Hourly Blizzard AH snapshot estimate (no official sales log; intra-hour trades unseen)."
    end
    return lines
end

---------------------------------------------------------------------------------------------------
-- 4. Buy Top 20 Pipeline (Stage 1 Fast Pre-Filter -> Stage 2 <= 80 Deep Evaluation)
---------------------------------------------------------------------------------------------------
-- Fast cached daily stats helper mounted on H (+0 upvalues in Stage 1, 0 GC steady hits)
function H.fastInvDailyStatsCached(id, velObsHours, cfg)
    local raw = cfg.raw
    local curDay = cfg.curDay
    local getHist7dFn = cfg.getHist7dFn
    local dailyBank = cfg.dailyBank
    local readDailyFn = cfg.readDailyFn
    local suppressed = cfg.suppressed
    local sfn = cfg.sfn

    local dCache = nil
    if raw and (not suppressed) then
        if raw._r4DailyEpoch ~= H._r4CacheEpoch or raw._r4DailyFn ~= getHist7dFn or raw._r4DailyDay ~= curDay or raw._r4DailyBank ~= dailyBank then
            raw._r4InvDailyCache = {}
            raw._r4DailyEpoch = H._r4CacheEpoch
            raw._r4DailyFn = getHist7dFn
            raw._r4DailyDay = curDay
            raw._r4DailyBank = dailyBank
        end
        dCache = raw._r4InvDailyCache
        local hit = dCache[id]
        if hit ~= nil then
            return hit
        end
    end

    local daily = SCRATCH.invDaily
    local dPool = SCRATCH.invDailyPool
    local seen = SCRATCH.invSeenDays
    for k in pairs(seen) do seen[k] = nil end
    local nDays = 0
    local effCurDay = curDay

    if getHist7dFn then
        local h7 = getHist7dFn(id, cfg.econKey)
        if type(h7) == "table" and type(h7.prices) == "table" then
            if effCurDay == nil then
                local upd = H.safeNum(h7.updatedAt, nil)
                if upd and upd > 0 then effCurDay = floor(upd / 86400) end
            end
            for d, p in pairs(h7.prices) do
                if type(d) == "number" and d > 0 and d == d and type(p) == "number" and p > 0 and p == p then
                    local fd = floor(d)
                    if not seen[fd] then
                        seen[fd] = true
                        nDays = nDays + 1
                        local slot = dPool[nDays]
                        if not slot then
                            slot = { d = 0, p = 0 }
                            dPool[nDays] = slot
                        end
                        slot.d = fd
                        slot.p = p
                        daily[nDays] = slot
                    end
                end
            end
        end
    end

    if (suppressed or nDays < 7) and dailyBank and readDailyFn then
        local dailyRaw = dailyBank[id]
        if dailyRaw == nil then dailyRaw = dailyBank[tostring(id)] end
        if dailyRaw ~= nil and not (sfn and sfn(dailyRaw)) then
            local okD, dList = pcall(readDailyFn, dailyRaw)
            if okD and type(dList) == "table" then
                for i = 1, #dList do
                    local b = dList[i]
                    if type(b) == "table" then
                        local nd = H.safeNum(b.d or b.day, nil)
                        local np = H.safeNum(b.lastP or b.price or b.obsP or b.minP or b.avg or b.last or b.min, nil)
                        if nd and nd > 0 and np and np > 0 then
                            local fd = floor(nd)
                            if not seen[fd] then
                                seen[fd] = true
                                nDays = nDays + 1
                                local slot = dPool[nDays]
                                if not slot then
                                    slot = { d = 0, p = 0 }
                                    dPool[nDays] = slot
                                end
                                slot.d = fd
                                slot.p = np
                                daily[nDays] = slot
                            end
                        end
                    end
                end
            end
        end
    end

    local trimD = nDays + 1
    while daily[trimD] ~= nil do
        daily[trimD] = nil
        trimD = trimD + 1
    end
    if nDays > 1 then
        tsort(daily, H.cmpDayDesc)
    end

    local take = min(7, nDays)
    local med7dC, p25_7dC, p75_7dC, med72hC, slope7d, iqrCv = nil, nil, nil, nil, nil, nil
    local dipMed72hC, dipMed7dC, dipP75_7dC = nil, nil, nil
    local priorStart = 1
    if nDays >= 2 and ((effCurDay ~= nil and daily[1].d >= effCurDay) or (effCurDay == nil and nDays >= 8)) then
        priorStart = 2
    end
    local nPriorDays = max(0, nDays - priorStart + 1)

    if take >= 1 then
        local asc = SCRATCH.invAsc
        for i = 1, take do asc[i] = daily[i].p end
        local trimA = take + 1
        while asc[trimA] ~= nil do asc[trimA] = nil; trimA = trimA + 1 end
        if take > 1 then tsort(asc) end
        med7dC = H.percentileSorted(asc, take, 0.50)
        p25_7dC = H.percentileSorted(asc, take, 0.25)
        p75_7dC = H.percentileSorted(asc, take, 0.75)
        if med7dC and med7dC > 0 and p25_7dC and p75_7dC and take >= 2 then
            iqrCv = max(0.0, (p75_7dC - p25_7dC) / med7dC)
        else
            iqrCv = 0.0
        end
        local n72 = min(3, nDays)
        local lateBuf = SCRATCH.invLate
        for i = 1, n72 do lateBuf[i] = daily[i].p end
        med72hC = H.medianOf(lateBuf, n72)
        if take >= 4 then
            local mid = floor(take / 2)
            for i = 1, mid do lateBuf[i] = daily[i].p end
            local earlyBuf = SCRATCH.invEarly
            local earlyN = 0
            for i = mid + 1, take do
                earlyN = earlyN + 1
                earlyBuf[earlyN] = daily[i].p
            end
            local medLate = H.medianOf(lateBuf, mid)
            local medEarly = H.medianOf(earlyBuf, earlyN)
            if medLate and medEarly and medEarly > 0 then
                slope7d = (medLate - medEarly) / medEarly
            end
        end

        local pTake = min(7, nPriorDays)
        if pTake >= 1 then
            for i = 1, pTake do asc[i] = daily[priorStart + i - 1].p end
            local trimP = pTake + 1
            while asc[trimP] ~= nil do asc[trimP] = nil; trimP = trimP + 1 end
            if pTake > 1 then tsort(asc) end
            dipMed7dC = H.percentileSorted(asc, pTake, 0.50)
            dipP75_7dC = H.percentileSorted(asc, pTake, 0.75)
            local pn72 = min(3, pTake)
            for i = 1, pn72 do lateBuf[i] = daily[priorStart + i - 1].p end
            dipMed72hC = H.medianOf(lateBuf, pn72)
        end
    end

    local res = {
        nDays = nDays,
        nPriorDays = nPriorDays,
        curDay = effCurDay,
        histHours7d = nDays * 24,
        h24Count = nil,
        med7dC = med7dC,
        p25_7dC = p25_7dC,
        p75_7dC = p75_7dC,
        med72hC = med72hC,
        dipMed72hC = dipMed72hC or med72hC,
        dipMed7dC = dipMed7dC or med7dC,
        dipP75_7dC = dipP75_7dC or p75_7dC,
        med24hC = nil,
        slope7d = slope7d,
        slope72h = slope7d,
        iqrCv = iqrCv,
        cv7d = iqrCv,
        qtyRatio = 1.0,
        qr24 = nil,
        _hqLoaded = false,
    }
    if dCache then
        dCache[id] = res
    end
    return res
end

-- Static per-snapshot Stage-1 item eligibility & vendor cache mounted on H (+0 upvalues, cold-load isolated)
function H.prepareInvMetaCache(includeBoE, totalRealmItems, raw, suppressed)
    if (not raw) or suppressed then return nil end
    local boeCat = ns.BoECatalog
    local boeLoaded = (type(boeCat) == "table" and type(boeCat.IsLoaded) == "function" and boeCat.IsLoaded() == true) and 1 or 0
    local strictRealm = (totalRealmItems >= 60) and 1 or 0
    local cKey = includeBoE and "_r4MetaBoe" or "_r4MetaStr"
    local eKey = includeBoE and "_r4MetaBoeKey" or "_r4MetaStrKey"
    local sig = H._r4CacheEpoch * 16 + boeLoaded * 4 + strictRealm
    if raw[eKey] ~= sig then
        raw[cKey] = {}
        raw[eKey] = sig
    end
    return raw[cKey]
end

function H.getInvMetaCached(id, includeBoE, totalRealmItems, raw, gfm, cfg)
    local mCache = cfg.metaCache
    if mCache then
        local hit = mCache[id]
        if hit ~= nil then
            return hit
        end
    end
    local boeCat = ns.BoECatalog

    local dm = type(ns.DE_ITEM_META) == "table" and ns.DE_ITEM_META[id] or nil
    local it = type(ns.ITEMS) == "table" and ns.ITEMS[id] or nil
    local pk = type(ns.DE_EQUIP_PACKED) == "table" and ns.DE_EQUIP_PACKED[id] or nil
    local cls = (type(ns.ITEM_CLASS) == "table" and ns.ITEM_CLASS[id]) or nil
    if type(cls) ~= "number" then
        cls = (dm and type(dm.c) == "number" and dm.c)
            or (it and type(it.classID) == "number" and it.classID)
            or (pk and ((floor(pk / 4096) % 2 == 1) and 4 or 2))
            or nil
    end
    if cls == nil and type(ns.ResolveItemClassID) == "function" then
        local okC, c = pcall(ns.ResolveItemClassID, id)
        if okC and type(c) == "number" then cls = c end
    end

    local ok = true
    local sub, quality, isBoeItem, vSellC, vendBuyC, hasNonCdCraft = nil, nil, false, 0, 0, false
    if cls == 9 or cls == 12 then
        ok = false
    elseif (not includeBoE) and (cls == 2 or cls == 4) then
        ok = false
    elseif (not includeBoE) and cls ~= nil and cls ~= 0 and cls ~= 1 and cls ~= 5 and cls ~= 6 and cls ~= 7 and cls ~= 15 then
        ok = false
    elseif (not includeBoE) and cls == nil and totalRealmItems >= 60 then
        ok = false
    end

    if ok then
        local staticSell = not (type(it) == "table" and it.bop == true)
        if type(ns.IsItemSellable) == "function" then
            local okS, canSell = pcall(ns.IsItemSellable, id, staticSell, false)
            if okS and canSell == false then ok = false end
        elseif type(ns.ITEM_BOP) == "table" and ns.ITEM_BOP[id] == true then
            ok = false
        elseif not staticSell then
            ok = false
        end
    end

    if ok and H.isInvAlphaWrit(id, it) then
        ok = false
    end

    local recipesByOut = type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT or nil
    local cdIds = (gfm and gfm.COOLDOWN_RECIPE_IDS) or {}
    if ok then
        if H.INVALPHA_CD_IDS[id] == true or cdIds[id] == true then
            ok = false
        else
            local recEntry = recipesByOut and recipesByOut[id] or nil
            if type(recEntry) == "table" then
                if recEntry.reagents then
                    local cdSec = H.safeNum(recEntry.cd, 0) or 0
                    local rnm = recEntry.name
                    if cdSec > 0 or (type(rnm) == "string" and rnm:find("Transmute:", 1, true) == 1) then
                        ok = false
                    elseif not recEntry.isEnchant then
                        hasNonCdCraft = true
                    end
                else
                    local hasAny, allCd = false, true
                    for ri = 1, #recEntry do
                        local r = recEntry[ri]
                        if type(r) == "table" and not r.isEnchant then
                            hasAny = true
                            local cdSec = H.safeNum(r.cd, 0) or 0
                            local rnm = r.name
                            if not (cdSec > 0 or (type(rnm) == "string" and rnm:find("Transmute:", 1, true) == 1)) then
                                allCd = false
                                if type(r.reagents) == "table" and #r.reagents > 0 then
                                    hasNonCdCraft = true
                                end
                            end
                        end
                    end
                    if hasAny and allCd then ok = false end
                end
            end
        end
    end

    local boeRec = nil
    local hasBoeSell = false
    if ok then
        if type(boeCat) == "table" and type(boeCat.GetItemIfLoaded) == "function" then
            local br = boeCat.GetItemIfLoaded(id)
            if type(br) == "table" then boeRec = br end
        end
        isBoeItem = (boeRec ~= nil) or (cls == 2) or (cls == 4)
        if isBoeItem then
            if not includeBoE then
                ok = false
            else
                local sp = boeRec and H.safeNum(boeRec.sellPrice, nil) or nil
                if sp == nil or sp < 0 then
                    ok = false
                else
                    hasBoeSell = true
                    sub = (dm and type(dm.sc) == "number" and dm.sc) or (pk and (floor(pk / 8192) % 32)) or nil
                    quality = (dm and type(dm.q) == "number" and dm.q) or (pk and (pk % 8)) or nil
                end
            end
        else
            sub = (dm and type(dm.sc) == "number" and dm.sc) or (pk and (floor(pk / 8192) % 32)) or nil
            quality = (dm and type(dm.q) == "number" and dm.q) or (pk and (pk % 8)) or nil
            if cls == 15 then
                local infoInstFn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
                local infoFn = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
                if sub == nil and type(infoInstFn) == "function" then
                    local okI, _, _, _, _, _, _, infoSub = pcall(infoInstFn, id)
                    if okI then sub = H.safeNum(infoSub, nil) end
                end
                if quality == nil and type(infoFn) == "function" then
                    local okG, _, _, infoQ = pcall(infoFn, id)
                    if okG then quality = H.safeNum(infoQ, nil) end
                end
                if sub == 0 or quality == 0 then ok = false end
            elseif cls ~= nil and cls ~= 0 and cls ~= 1 and cls ~= 5 and cls ~= 6 and cls ~= 7 then
                ok = false
            elseif cls == nil and totalRealmItems >= 60 then
                ok = false
            end
        end
    end

    if ok then
        local vendorReagents = type(ns.VENDOR_REAGENTS) == "table" and ns.VENDOR_REAGENTS or nil
        local staticVendC = (vendorReagents and type(vendorReagents[id]) == "number" and vendorReagents[id])
            or (type(it) == "table" and type(it.vendorPrice) == "number" and it.vendorPrice)
            or nil
        vendBuyC = staticVendC or 0
        if type(ns.GetVendorBuyPrice) == "function" then
            local okV, vb = pcall(ns.GetVendorBuyPrice, id, staticVendC, false)
            local nvb = okV and H.safeNum(vb, nil) or nil
            if nvb and nvb > 0 then vendBuyC = nvb end
        end

        if type(ns.GetVendorSellPrice) == "function" then
            local okS, vs = pcall(ns.GetVendorSellPrice, id)
            local nvs = okS and H.safeNum(vs, nil) or nil
            if nvs and nvs > 0 then vSellC = floor(nvs + 0.5) end
        end
        if vSellC <= 0 and type(ns.ITEM_VENDOR_SELL) == "table" then
            local r = H.safeNum(ns.ITEM_VENDOR_SELL[id], nil)
            if r and r > 0 then vSellC = floor(r + 0.5) end
        end
        if vSellC <= 0 and type(it) == "table" then
            local r = H.safeNum(it.sell, nil)
            if r and r > 0 then vSellC = floor(r + 0.5) end
        end
        if vSellC <= 0 and gfm and type(gfm.resolveVendorSellG) == "function" then
            local vg = H.safeNum(gfm.resolveVendorSellG(id), nil)
            if vg and vg > 0 then vSellC = floor(vg * 10000.0 + 0.5) end
        end
        if hasBoeSell then
            local spC = floor(boeRec.sellPrice + 0.5)
            if spC > vSellC then vSellC = spC end
        end
    end

    local meta = ok and {
        ok = true,
        cls = cls,
        sub = sub,
        quality = quality,
        isBoeItem = isBoeItem,
        vSellC = vSellC,
        vendBuyC = vendBuyC,
        hasNonCdCraft = hasNonCdCraft,
    } or false
    if mCache then
        mCache[id] = meta
    end
    return meta
end

function H.runInvAlphaBuyPipeline(ctx)
    local gfm = ctx.gfm
    local econKey = ctx.econKey
    local now = ctx.now
    local parsedItems = ctx.parsedItems
    local liveBank = ctx.liveBank
    local suppressed = ctx.suppressed
    local hasRealmVelocity = ctx.hasRealmVelocity
    local totalRealmItems = ctx.totalRealmItems
    local dataMode = ctx.dataMode
    local ahNet = ctx.ahNet or H.resolveAhNet(econKey, gfm)
    local ahCutPct = ctx.ahCutPct or floor((1.0 - ahNet) * 100.0 + 0.5)
    local isNeutral = (ctx.isNeutral == true) or H.isNeutralEcon(econKey, ahNet, gfm)
    local includeBoE = (ctx.includeBoE == true)
    local includeLiveDip = (ctx.includeLiveDip == true)
    local bankrollG = H.safeNum(ctx.bankrollG, nil)
    local maxPosG = H.safeNum(ctx.maxPosG, nil)
    if not maxPosG then
        if bankrollG and bankrollG > 0 then
            maxPosG = min(400.0, max(120.0, 0.32 * bankrollG))
        else
            maxPosG = 400.0
        end
    end
    local vendorCaps = (gfm and gfm.FOREVER_VENDOR_CAP_G) or {}
    local cdIds = (gfm and gfm.COOLDOWN_RECIPE_IDS) or {}
    local flagshipByID = (gfm and gfm.FLAGSHIP_BY_ID) or {}
    local recipesByOut = type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT or nil
    local refTsForDay = (ctx.snapUpdatedAt and ctx.snapUpdatedAt > 0) and ctx.snapUpdatedAt or now
    local curDay = (refTsForDay and refTsForDay > 0) and floor(refTsForDay / 86400) or nil

    local reqScope = H.normalizeRecipeScope(ctx.recipeScope)
    local playerProfs, hasPlayerProfs = H.resolvePlayerProfsOnce()
    local recipeScope = hasPlayerProfs and reqScope or "all"

    local modeOpts = {
        econKey = econKey,
        ahNet = ahNet,
        isNeutral = isNeutral,
        includeBoE = includeBoE,
        includeLiveDip = includeLiveDip,
        maxPosG = maxPosG,
        bankrollG = bankrollG,
        suppressed = suppressed,
        totalRealmItems = totalRealmItems,
        curDay = curDay,
        now = now,
        liveBank = liveBank,
        snapUpdatedAt = ctx.snapUpdatedAt or 0,
        liveScannedAt = (type(liveBank) == "table" and H.safeNum(liveBank._scannedAt, 0)) or 0,
        recipeScope = recipeScope,
        playerProfs = playerProfs,
        hasPlayerProfs = hasPlayerProfs,
        adapt15 = true,
        sentimentBlockedCount = 0,
    }

    local stage1Dips = SCRATCH.invStage1Dips
    local stage1StrictCrafts = SCRATCH.invStage1StrictCrafts
    local stage1BoeCrafts = SCRATCH.invStage1BoeCrafts
    local stage1 = SCRATCH.invStage1
    for i = #stage1Dips, 1, -1 do stage1Dips[i] = nil end
    for i = #stage1StrictCrafts, 1, -1 do stage1StrictCrafts[i] = nil end
    for i = #stage1BoeCrafts, 1, -1 do stage1BoeCrafts[i] = nil end
    for i = #stage1, 1, -1 do stage1[i] = nil end
    local totalScanned = 0

    -- Hoist hot tables/functions once per runInvAlphaBuyPipeline call (zero per-item safeNum/isSecret/pcall churn)
    local sfn = (type(_G.issecretvalue) == "function") and _G.issecretvalue or nil
    local function fastNum(v)
        if type(v) ~= "number" then return nil end
        if sfn and sfn(v) then return nil end
        if v ~= v or v == 1/0 or v == -1/0 then return nil end
        return v
    end
    local function fastPosNum(v)
        if type(v) ~= "number" then return nil end
        if sfn and sfn(v) then return nil end
        if v ~= v or v <= 0 or v == 1/0 then return nil end
        return v
    end
    local function fastPosInt(v)
        if type(v) == "number" then
            if sfn and sfn(v) then return nil end
            if v > 0 and v == floor(v) and v < 1e9 then return v end
            return nil
        end
        return H.posInt(v)
    end

    local deItemMeta = (type(ns.DE_ITEM_META) == "table") and ns.DE_ITEM_META or nil
    local itemsTbl = (type(ns.ITEMS) == "table") and ns.ITEMS or nil
    local deEquipPacked = (type(ns.DE_EQUIP_PACKED) == "table") and ns.DE_EQUIP_PACKED or nil
    local itemClassTbl = (type(ns.ITEM_CLASS) == "table") and ns.ITEM_CLASS or nil
    local resolveClassFn = (type(ns.ResolveItemClassID) == "function") and ns.ResolveItemClassID or nil
    local itemNamesById = (type(ns.ITEM_NAMES_BY_ID) == "table") and ns.ITEM_NAMES_BY_ID or nil
    local writById = (type(ns.WRIT_BY_ITEM_ID) == "table") and ns.WRIT_BY_ITEM_ID or nil
    local itemBop = (type(ns.ITEM_BOP) == "table") and ns.ITEM_BOP or nil
    local isSellableFn = (type(ns.IsItemSellable) == "function") and ns.IsItemSellable or nil
    local vendorReagents = (type(ns.VENDOR_REAGENTS) == "table") and ns.VENDOR_REAGENTS or nil
    local getVbpFn = (type(ns.GetVendorBuyPrice) == "function") and ns.GetVendorBuyPrice or nil
    local getVspFn = (type(ns.GetVendorSellPrice) == "function") and ns.GetVendorSellPrice or nil
    local itemVendorSell = (type(ns.ITEM_VENDOR_SELL) == "table") and ns.ITEM_VENDOR_SELL or nil
    local gfmVspFn = (gfm and type(gfm.resolveVendorSellG) == "function") and gfm.resolveVendorSellG or nil
    local boeCat = ns.BoECatalog
    local boeGetFn = (type(boeCat) == "table" and type(boeCat.GetItemIfLoaded) == "function") and boeCat.GetItemIfLoaded or nil

    local velFn = (not suppressed) and (ctx.velFn or H.resolveVelocityReader()) or nil
    local hasLocalHistory = (ctx.hasLocalHistory == true)
    local localHistBank = (hasLocalHistory and type(ctx.localHistBank) == "table") and ctx.localHistBank or nil
    local getLocalVelFn = (hasLocalHistory and ns.MarketScan and type(ns.MarketScan.GetLocalVelocity) == "function") and ns.MarketScan.GetLocalVelocity or nil
    local isActiveEc = H.isActiveEcon(econKey)
    local queryTsmFn = (isActiveEc and type(ns.QueryTSMMarketBundle) == "function") and ns.QueryTSMMarketBundle or nil
    local velTruncated = (ctx.velocityTruncated == true)
    local getHist7dFn = ((not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotHist7d) == "function") and ns.Pricing.GetItemSnapshotHist7d or nil
    local readDailyFn = (ns.MarketScan and type(ns.MarketScan.ReadDaily) == "function") and ns.MarketScan.ReadDaily or nil
    local dailyBank = nil
    if readDailyFn then
        local db = _G.MerchantMasterDB
        if type(db) == "table" and not (sfn and sfn(db)) then
            local ahDaily = db.ahDaily
            if type(ahDaily) == "table" and not (sfn and sfn(ahDaily)) then
                local b = econKey and ahDaily[econKey] or nil
                if type(b) == "table" and not (sfn and sfn(b)) then
                    dailyBank = b
                end
            end
        end
    end
    local infoInstFn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
    local infoFn = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo

    local rawEcon = (not suppressed) and H.getRawSnapshot(econKey) or nil
    local velParsedMap = nil
    if rawEcon and velFn then
        if type(rawEcon.velocityParsed) ~= "table" then
            pcall(velFn, 13468, econKey, true)
        end
        if type(rawEcon.velocityParsed) == "table" then
            velParsedMap = rawEcon.velocityParsed
        end
    end

    -- Store per-run Stage-1 config on SCRATCH.s1Cfg (+0 upvalues for considerInvStage1!)
    local s1Cfg = SCRATCH.s1Cfg
    s1Cfg.econKey = econKey
    s1Cfg.raw = rawEcon
    s1Cfg.metaCache = H.prepareInvMetaCache(includeBoE, totalRealmItems, rawEcon, suppressed)
    s1Cfg.dCache = nil
    if rawEcon and (not suppressed) then
        if rawEcon._r4DailyEpoch ~= H._r4CacheEpoch or rawEcon._r4DailyFn ~= getHist7dFn or rawEcon._r4DailyDay ~= curDay or rawEcon._r4DailyBank ~= dailyBank then
            rawEcon._r4InvDailyCache = {}
            rawEcon._r4DailyEpoch = H._r4CacheEpoch
            rawEcon._r4DailyFn = getHist7dFn
            rawEcon._r4DailyDay = curDay
            rawEcon._r4DailyBank = dailyBank
        end
        s1Cfg.dCache = rawEcon._r4InvDailyCache
    end
    s1Cfg.curDay = curDay
    s1Cfg.getHist7dFn = getHist7dFn
    s1Cfg.dailyBank = dailyBank
    s1Cfg.readDailyFn = readDailyFn
    s1Cfg.suppressed = suppressed
    s1Cfg.sfn = sfn
    s1Cfg.includeLiveDip = includeLiveDip
    s1Cfg.now = now
    s1Cfg.liveScannedAt = modeOpts.liveScannedAt
    s1Cfg.candN = 0
    s1Cfg.sentBlocked = 0
    s1Cfg.recipeScope = recipeScope
    s1Cfg.playerProfs = playerProfs
    s1Cfg.hasPlayerProfs = hasPlayerProfs
    s1Cfg.recipesByOut = recipesByOut
    s1Cfg.cdIds = cdIds

    local function fastReadVel(id, listed)
        if velParsedMap then
            local vel = velParsedMap[id]
            if type(vel) == "table" then
                local conf = fastNum(vel.confidence)
                local obsH = fastNum(vel.obsHours)
                if obsH == nil then obsH = fastNum(vel.spanHours) end
                if (conf ~= nil and conf <= 0) or (obsH ~= nil and obsH > 0 and obsH < 3) then
                    return 0.0, "collecting", vel, obsH
                end
                local ed = fastNum(vel.estDailySold) or 0
                if ed < 0 then ed = 0 end
                return ed, "live", vel, obsH
            end
        elseif velFn then
            local vel = velFn(id, econKey, true)
            if type(vel) == "table" then
                local conf = fastNum(vel.confidence)
                local obsH = fastNum(vel.obsHours)
                if obsH == nil then obsH = fastNum(vel.spanHours) end
                if (conf ~= nil and conf <= 0) or (obsH ~= nil and obsH > 0 and obsH < 3) then
                    return 0.0, "collecting", vel, obsH
                end
                local ed = fastNum(vel.estDailySold) or 0
                if ed < 0 then ed = 0 end
                return ed, "live", vel, obsH
            end
        end
        if getLocalVelFn and (not localHistBank or localHistBank[id] ~= nil) then
            local okL, lv = pcall(getLocalVelFn, id, econKey)
            if okL and type(lv) == "table" then
                local pairsCount = fastNum(lv.scanPairs) or 0
                local lEst = fastNum(lv.clearsPerDay)
                if pairsCount >= 2 and lEst ~= nil and lEst >= 0 then
                    if pairsCount < 4 or lv.confidence ~= "High" then
                        lEst = min(lEst, max(5.0, (listed or 1) * 1.5))
                    end
                    return lEst, "local_scan", lv, nil
                end
            end
        end
        if queryTsmFn then
            local okT, tsm = pcall(queryTsmFn, id)
            if okT and type(tsm) == "table" and not (sfn and sfn(tsm)) then
                local rSold = fastPosNum(tsm.regionSoldPerDay)
                if rSold then return rSold, "tsm_region", nil, nil end
            end
        end
        if hasRealmVelocity then
            return 0.0, velTruncated and "no_data" or "observed_zero", nil, nil
        end
        return min(10.0, max(0, listed or 0) * 0.20), "listing_proxy", nil, nil
    end

    local function considerInvStage1(id, spotC, listed, numAuctions, rec, spotSource)
        totalScanned = totalScanned + 1
        if not spotC or spotC <= 0 or not listed or listed <= 0 then return end
        local spotG = spotC / 10000.0
        if spotG < 0.05 or spotG > 25000.0 then return end

        local vendorCapG = vendorCaps[id]
        if vendorCapG and vendorCapG > 0 and spotG >= vendorCapG * ahNet then
            return
        end

        local cfg = SCRATCH.s1Cfg
        local mCache = cfg.metaCache
        local meta = (mCache and mCache[id])
        if meta == nil then
            meta = H.getInvMetaCached(id, includeBoE, totalRealmItems, cfg.raw, gfm, cfg)
        end
        if not meta then return end

        local vendBuyC = meta.vendBuyC
        if vendBuyC > 0 and spotC >= vendBuyC * 0.90 then
            return
        end

        local hasNonCdCraft = meta.hasNonCdCraft
        if hasNonCdCraft and cfg.recipeScope ~= "all" then
            local scOk = H.inspectCraftRecipeMeta(id, cfg.recipesByOut, nil, cfg.recipeScope, cfg.playerProfs, cfg.hasPlayerProfs, cfg.cdIds)
            if not scOk then
                hasNonCdCraft = false
            end
        end
        local isBoeItem = meta.isBoeItem
        local canLiveDip = (cfg.includeLiveDip == true) and (not isBoeItem)
            and (spotSource == "live_scan" or spotSource == "live_ah")
        if (not hasNonCdCraft) and (not canLiveDip) then
            return
        end

        local estDailySold, velSource, velRec, velObsHours = fastReadVel(id, listed)
        local turnoverG = spotG * estDailySold
        if totalRealmItems >= 60 then
            if estDailySold < 5.0 then return end
            if turnoverG < 10.0 then return end
        else
            if estDailySold < 1.0 then return end
        end

        -- Early direct -1 sentiment block (0 alloc)
        local sSign, sSrc = H.resolveItemSentiment(id)
        if (sSrc == "item" or sSrc == "category") and sSign == -1 then
            cfg.sentBlocked = (cfg.sentBlocked or 0) + 1
            return
        end
        local maniaCap = ((sSrc == "item" or sSrc == "category") and sSign == 1) and H.SENT_CFG.BULL_MANIA_CAP or 0.50

        local vSellC = meta.vSellC
        local cls = meta.cls
        local sub = meta.sub
        local quality = meta.quality

        local isCommodity = (type(velRec) == "table" and velRec.isCommodity == true)
        local est24hSold = (type(velRec) == "table") and fastNum(velRec.est24hSold) or nil
        local estStackQ = isCommodity and max(1, min(20, floor(0.10 * estDailySold))) or 1
        local dep8C = H.calcDep8C(vSellC, isNeutral, isCommodity, estStackQ)
        if (not hasNonCdCraft) and (dep8C / spotC) > 0.02 then
            return
        end

        -- Fast Stage 1: cached daily bars ONLY (no HIST24 / QTY7D decode until Stage 2!)
        local stats = (cfg.dCache and cfg.dCache[id]) or H.fastInvDailyStatsCached(id, velObsHours, cfg)
        if stats.slope7d ~= nil and stats.slope7d > maniaCap then
            return
        end

        local dipScore = 0.0
        local liveScanAgeSec = 1e9
        if canLiveDip then
            local recAt = (type(rec) == "table")
                and (fastPosNum(rec.at) or fastPosNum(rec.updatedAt) or fastPosNum(rec.timestamp))
                or fastPosNum(cfg.liveScannedAt)
            if recAt and cfg.now and cfg.now >= recAt then
                liveScanAgeSec = cfg.now - recAt
            end
            if liveScanAgeSec <= 1800
                and spotC > vSellC and (dep8C / spotC) <= 0.02
                and stats.dipMed72hC and (stats.dipMed7dC or stats.dipP75_7dC) then
                local anchC = min(stats.dipMed72hC, stats.dipMed7dC or stats.dipP75_7dC)
                if anchC > 0 then
                    local disc = 1.0 - (spotC / anchC)
                    if disc >= 0.15 and (stats.slope7d == nil or stats.slope7d >= -0.20) then
                        dipScore = disc * 100.0
                    end
                end
            end
        end

        local isCraftCand = (hasNonCdCraft and stats.med7dC and stats.med7dC > 0 and spotC <= 1.25 * stats.med7dC)
        if dipScore <= 0.0 and not isCraftCand then
            return
        end

        local med7G = (stats.med7dC and stats.med7dC > 0) and (stats.med7dC / 10000.0) or spotG
        local vsMed7Pct = floor((((spotG - med7G) / max(0.0001, med7G)) * 100.0) * 100.0 + 0.5) * 0.01
        local cIdx = (cfg.candN or 0) + 1
        cfg.candN = cIdx
        local cand = SCRATCH.invCandPool[cIdx]
        if not cand then
            cand = {}
            SCRATCH.invCandPool[cIdx] = cand
        end
        cand.id = id
        cand.spotC = spotC
        cand.spotG = spotG
        cand.listed = listed
        cand.numAuctions = numAuctions
        cand.rec = rec
        cand.spotSource = spotSource
        cand.liveScanAgeSec = liveScanAgeSec
        cand.cls = cls
        cand.sub = sub
        cand.quality = quality
        cand.isBoeItem = isBoeItem
        cand.isCommodity = isCommodity
        cand.est24hSold = est24hSold
        cand.vendorCapG = vendorCapG
        cand.vendorSellG = vSellC / 10000.0
        cand.vSellC = vSellC
        cand.stage1Validated = true
        cand.estDailySold = estDailySold
        cand.velSource = velSource
        cand.velObsHours = velObsHours
        cand.velConf = (type(velRec) == "table") and fastNum(velRec.confidence) or nil
        cand.velIsNew = (type(velRec) == "table" and velRec.isNewItem == true)
        cand.turnoverG = turnoverG
        cand.demSup = estDailySold / max(1, listed)
        cand.mkt7dG = med7G
        cand.med7G = med7G
        cand.vs7dPct = vsMed7Pct
        cand.vsMed7Pct = vsMed7Pct
        cand.trend7dPct = (stats.slope7d ~= nil) and (floor(stats.slope7d * 10000.0 + 0.5) * 0.01) or nil
        cand.hasNonCdCraft = hasNonCdCraft
        cand.invStats = stats
        cand.craft = nil
        cand.craftComputed = false
        cand.dipScore = dipScore
        cand.preScore = (dipScore > 0 and dipScore or 0) + H.clamp(log10(1.0 + max(0.0, turnoverG)) * 3.0, 0.0, 12.0)

        if isCraftCand then
            if isBoeItem then
                local dst = SCRATCH.invStage1BoeCrafts
                dst[#dst + 1] = cand
            else
                local dst = SCRATCH.invStage1StrictCrafts
                dst[#dst + 1] = cand
            end
        elseif dipScore > 0 then
            local dst = SCRATCH.invStage1Dips
            dst[#dst + 1] = cand
        end
    end

    if dataMode == "live" then
        local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource()) or "auto"
        local hasLiveBank = (type(liveBank) == "table" and next(liveBank) ~= nil)
        local allowLiveOverride = hasLiveBank and (priceMode ~= "snapshot")
        local useParsed = (priceMode ~= "live_ah") and (type(parsedItems) == "table") and (next(parsedItems) ~= nil)
        local snapUpdatedAt = H.safeNum(ctx.snapUpdatedAt, 0) or 0
        local liveScannedAt = (allowLiveOverride and H.safeNum(liveBank._scannedAt, 0)) or 0
        local liveHasStrKeys = false
        if allowLiveOverride then
            local rc = H.REALM_COUNT_CACHE
            if rc.strKeyBank == liveBank and rc.strKeyAt == liveScannedAt and rc.strKeyEpoch == H._r4CacheEpoch then
                liveHasStrKeys = (rc.liveHasStrKeys == true)
            else
                for lk in pairs(liveBank) do
                    if type(lk) == "string" and lk ~= "_scannedAt" then
                        liveHasStrKeys = true
                        break
                    end
                end
                rc.strKeyBank = liveBank
                rc.strKeyAt = liveScannedAt
                rc.strKeyEpoch = H._r4CacheEpoch
                rc.liveHasStrKeys = liveHasStrKeys
            end
        end
        if (not includeLiveDip) and recipesByOut then
            -- Craft-Only fast loop: iterate ONLY RECIPES_BY_OUTPUT (~2,030 items vs ~17,600 parsed+liveBank keys!)
            totalScanned = totalRealmItems
            for rawId in pairs(recipesByOut) do
                local id = (type(rawId) == "number" and rawId > 0 and rawId == floor(rawId)) and rawId or nil
                if id then
                    local rawRec = useParsed and parsedItems[id] or nil
                    local hasParsedRec = (type(rawRec) == "table")
                    local needStrictRead = false
                    if allowLiveOverride then
                        local lrec = liveBank[id]
                        if lrec == nil and liveHasStrKeys then
                            lrec = liveBank[tostring(id)]
                        end
                        if type(lrec) == "table" and not (sfn and sfn(lrec)) then
                            if priceMode == "live_ah" or not hasParsedRec then
                                if lrec.absent ~= true then
                                    local lp = fastPosNum(lrec.price) or fastPosNum(lrec.minBuyout)
                                    local lq = fastPosNum(lrec.listed) or fastPosNum(lrec.qty)
                                    if lp and lq then
                                        needStrictRead = true
                                    end
                                end
                            else
                                local lts = fastNum(lrec.at) or fastNum(lrec.timestamp) or fastNum(lrec.updatedAt) or liveScannedAt
                                local rawSts = fastPosNum(rawRec.updatedAt)
                                local sts = rawSts or snapUpdatedAt
                                if lts > sts then
                                    needStrictRead = true
                                end
                            end
                        end
                    end
                    if needStrictRead then
                        local spotC, listed, numA, rec, spotSrc = H.readStrictLiveSpot(id, econKey, useParsed and parsedItems or nil, liveBank, suppressed, snapUpdatedAt)
                        if spotC then
                            considerInvStage1(id, spotC, listed, numA, rec, spotSrc)
                        end
                    elseif hasParsedRec
                        and type(rawRec.minBuyout) == "number" and rawRec.minBuyout > 0
                        and type(rawRec.qty) == "number" and rawRec.qty > 0 then
                        considerInvStage1(id, rawRec.minBuyout, floor(rawRec.qty + 0.5), rawRec.numAuctions, rawRec, "snapshot")
                    end
                end
            end
            totalScanned = totalRealmItems
        else
            local seenIds = SCRATCH.seenIds
            for k in pairs(seenIds) do seenIds[k] = nil end
            if useParsed then
                for rawId, rawRec in pairs(parsedItems) do
                    local id = fastPosInt(rawId)
                    if id and not seenIds[id] then
                        seenIds[id] = true
                        local needStrictRead = false
                        if allowLiveOverride then
                            local lrec = liveBank[id]
                            if lrec == nil and liveHasStrKeys then
                                lrec = liveBank[tostring(id)]
                            end
                            if type(lrec) == "table" and not (sfn and sfn(lrec)) then
                                if priceMode == "live_ah" then
                                    needStrictRead = true
                                else
                                    local lts = fastNum(lrec.at) or fastNum(lrec.timestamp) or fastNum(lrec.updatedAt) or liveScannedAt
                                    local rawSts = (type(rawRec) == "table") and fastPosNum(rawRec.updatedAt) or nil
                                    local sts = rawSts or snapUpdatedAt
                                    if lts > sts then
                                        needStrictRead = true
                                    end
                                end
                            end
                        end
                        if (not needStrictRead)
                            and type(rawRec) == "table"
                            and type(rawRec.minBuyout) == "number" and rawRec.minBuyout > 0
                            and type(rawRec.qty) == "number" and rawRec.qty > 0 then
                            considerInvStage1(id, rawRec.minBuyout, floor(rawRec.qty + 0.5), rawRec.numAuctions, rawRec, "snapshot")
                        else
                            local spotC, listed, numA, rec, spotSrc = H.readStrictLiveSpot(id, econKey, parsedItems, liveBank, suppressed, snapUpdatedAt)
                            if spotC then
                                considerInvStage1(id, spotC, listed, numA, rec, spotSrc)
                            else
                                totalScanned = totalScanned + 1
                            end
                        end
                    end
                end
                if allowLiveOverride then
                    for rawId in pairs(liveBank) do
                        local id = fastPosInt(rawId)
                        if id and not seenIds[id] then
                            seenIds[id] = true
                            local spotC, listed, numA, rec, spotSrc = H.readStrictLiveSpot(id, econKey, nil, liveBank, suppressed, snapUpdatedAt)
                            if spotC then
                                considerInvStage1(id, spotC, listed, numA, rec, spotSrc)
                            else
                                totalScanned = totalScanned + 1
                            end
                        end
                    end
                end
            elseif allowLiveOverride then
                for rawId in pairs(liveBank) do
                    local id = fastPosInt(rawId)
                    if id and not seenIds[id] then
                        seenIds[id] = true
                        local spotC, listed, numA, rec, spotSrc = H.readStrictLiveSpot(id, econKey, nil, liveBank, suppressed, snapUpdatedAt)
                        if spotC then
                            considerInvStage1(id, spotC, listed, numA, rec, spotSrc)
                        else
                            totalScanned = totalScanned + 1
                        end
                    end
                end
            end
        end
    end

    local function cmpDip(a, b)
        if a.preScore ~= b.preScore then return a.preScore > b.preScore end
        if a.turnoverG ~= b.turnoverG then return a.turnoverG > b.turnoverG end
        return a.id < b.id
    end
    local function cmpCraft(a, b)
        if a.turnoverG ~= b.turnoverG then return a.turnoverG > b.turnoverG end
        return a.id < b.id
    end
    tsort(stage1Dips, cmpDip)
    tsort(stage1StrictCrafts, cmpCraft)
    tsort(stage1BoeCrafts, cmpCraft)

    -- Reserved Stage 2 shortlist lifted to R4 caps: Strict Crafts (200) + BoE Crafts (100) + Live Dips (60)
    local strictCraftCap = min(#stage1StrictCrafts, 200)
    local boeCraftCap = includeBoE and min(#stage1BoeCrafts, 100) or 0
    local dipCap = includeLiveDip and min(#stage1Dips, 60) or 0
    for i = 1, dipCap do stage1[#stage1 + 1] = stage1Dips[i] end
    for i = 1, strictCraftCap do stage1[#stage1 + 1] = stage1StrictCrafts[i] end
    for i = 1, boeCraftCap do stage1[#stage1 + 1] = stage1BoeCrafts[i] end
    local s1Total = #stage1Dips + #stage1StrictCrafts + #stage1BoeCrafts
    local shortlistCount = #stage1
    local buyCandidates = {}

    for i = 1, shortlistCount do
        local c = stage1[i]
        -- Stage 2: exact R4 InvAlpha evaluation
        local ia = H.evaluateInvAlpha(c, gfm, modeOpts)
        if ia and ia.grade ~= nil then
            local id = c.id
            local name = H.resolveItemName(id, nil, gfm)
            local icon = H.resolveItemIcon(id, gfm)
            local sector = (gfm and type(gfm.inferSectorForItem) == "function" and gfm.inferSectorForItem(id)) or "Consumables"
            local flagSpec = flagshipByID[id]
            local sym = (flagSpec and flagSpec.sym)
                or (gfm and type(gfm.makeSyntheticTicker) == "function" and gfm.makeSyntheticTicker(name, id))
                or tostring(id)
            local edgeKind = (ia.kind == "Craft") and "CRAFT" or "DIP"
            local isCraftFlag = (ia.kind == "Craft") and 1 or 0
            local edgeRank = isCraftFlag * 10 + ia.gradeRank
            local rankMetric = ia.rankGpd or ia.evGpdSlot or ia.evGph or 0.0
            local score = H.roundClean(isCraftFlag * 100.0 + ia.gradeRank * 25.0 + ((rankMetric > 0) and (24.9 * rankMetric / (rankMetric + 40.0)) or 0.0), 4)
            local row = {
                rank = 0,
                itemID = id,
                sym = sym,
                name = name,
                icon = icon,
                sector = sector,
                quality = c.quality,
                ahNet = ahNet,
                ahCutPct = ahCutPct,
                score = score,
                spotG = H.roundPrice(c.spotG),
                rawSpotG = H.roundClean(c.spotG, 4),
                mkt7dG = H.roundPrice(c.mkt7dG),
                med7G = H.roundPrice(c.med7G),
                vs7dPct = c.vs7dPct,
                vsMed7Pct = c.vsMed7Pct,
                trend7dPct = c.trend7dPct,
                listed = c.listed,
                numAuctions = c.numAuctions,
                estDailySold = H.roundClean(c.estDailySold, 2),
                velSource = c.velSource,
                velObsHours = c.velObsHours,
                velIsNew = c.velIsNew,
                demSup = H.roundClean(c.demSup, 2),
                flow = H.roundClean(c.demSup, 2),
                turnoverG = H.roundClean(c.turnoverG, 2),
                edgeKind = edgeKind,
                edgeText = format("%s %s", ia.grade, ia.kind),
                edgeTone = (ia.grade == "A+") and "flip" or ((ia.grade == "A") and "tech" or "craft"),
                edgeRank = edgeRank,
                vendorSellG = c.vendorSellG,
                vendorCapG = c.vendorCapG,
                sentimentSign = ia.sentimentSign,
                sentimentSource = ia.sentimentSource,
                sentimentHop = ia.sentimentHop,
                sentimentWNeg = ia.sentimentWNeg,
                sentimentWPos = ia.sentimentWPos,
                sentimentNet = ia.sentimentNet,
                sentimentViaId = ia.sentimentViaId,
                sentimentViaKey = ia.sentimentViaKey,
                sentimentViaName = ia.sentimentViaName,
                sentimentExp = ia.sentimentExp,
                sentimentNote = ia.sentimentNote,
                invAlpha = ia,
                tipLines = ia.whyLines,
            }
            buyCandidates[#buyCandidates + 1] = row
        end
    end

    tsort(buyCandidates, function(a, b)
        local ka = (a.invAlpha.kind == "Craft") and 1 or 0
        local kb = (b.invAlpha.kind == "Craft") and 1 or 0
        if ka ~= kb then return ka > kb end
        local ga = a.invAlpha.gradeRank or 0
        local gb = b.invAlpha.gradeRank or 0
        if ga ~= gb then return ga > gb end
        local ra = a.invAlpha.rankGpd or a.invAlpha.evGpdSlot or a.invAlpha.evGph or 0
        local rb = b.invAlpha.rankGpd or b.invAlpha.evGpdSlot or b.invAlpha.evGph or 0
        if ra ~= rb then return ra > rb end
        local ea = a.invAlpha.evGpdSlot or a.invAlpha.evGph or 0
        local eb = b.invAlpha.evGpdSlot or b.invAlpha.evGph or 0
        if ea ~= eb then return ea > eb end
        return a.itemID < b.itemID
    end)

    -- LiqCap400 Top-20 selection with 2-hop reagent-family cap + sequential shared-book usedRgQty decrement (mk-13)
    local famSlots = SCRATCH.famSlots
    local famCapG = SCRATCH.famCapG
    local usedRgQty = SCRATCH.usedRgQty
    for k in pairs(famSlots) do famSlots[k] = nil end
    for k in pairs(famCapG) do famCapG[k] = nil end
    for k in pairs(usedRgQty) do usedRgQty[k] = nil end
    local maxFamCapG = (bankrollG and bankrollG > 0) and (0.25 * bankrollG) or nil

    local buyRows = {}
    local nSel = 0
    for i = 1, #buyCandidates do
        if nSel >= 20 then break end
        local r = buyCandidates[i]
        local ia = r.invAlpha
        local allowRow = true
        if ia and ia.kind == "Craft" then
            local famKey = H.resolvePrimaryReagentFamily(r.itemID, ia.domReagentId, recipesByOut)
            local usedSlots = famSlots[famKey] or 0
            local usedCapG = famCapG[famKey] or 0.0
            local rCapG = ia.capG or 0.0
            if usedSlots >= 4 or (maxFamCapG ~= nil and usedSlots >= 1 and (usedCapG + rCapG) > maxFamCapG) then
                allowRow = false
            else
                -- Sequential shared-book decrement: prevent #1..#20 from double-claiming same reagent rungs
                local seqOk = H.applySequentialReagentCap(r, econKey, recipesByOut, suppressed, liveBank, ctx.snapUpdatedAt, usedRgQty, ahNet)
                if not seqOk then
                    allowRow = false
                else
                    famSlots[famKey] = usedSlots + 1
                    famCapG[famKey] = usedCapG + (ia.capG or rCapG)
                    ia.reagentFamilyId = famKey
                end
            end
        end
        if allowRow then
            nSel = nSel + 1
            r.rank = nSel
            buyRows[nSel] = r
        end
    end

    return buyRows, {
        totalScanned = totalScanned,
        stage1Survivors = s1Total,
        stage2Evaluated = shortlistCount,
        buyCandidateCount = #buyCandidates,
        provenOnly = true,
        includeBoE = includeBoE,
        includeLiveDip = includeLiveDip,
        recipeScope = recipeScope,
        sentimentBlockedCount = (s1Cfg.sentBlocked or 0) + (modeOpts.sentimentBlockedCount or 0),
    }
end

-- Patch B1 (mk-13): Sequential shared-book reagent cap & deduction across accepted Top 20 Craft rows (+0 upvalues)
function H.applySequentialReagentCap(row, econKey, recipesByOut, suppressed, liveBank, snapUpdatedAt, usedRgQty, ahNet)
    local ia = row and row.invAlpha
    if not ia or ia.kind ~= "Craft" or not recipesByOut then return true end
    local id = row.itemID
    local entry = recipesByOut[id]
    if type(entry) ~= "table" then return true end
    local rec = H.pickCraftRecipe(entry, ia)
    if not rec or type(rec.reagents) ~= "table" then return true end
    local yields = max(1, H.safeNum(rec.yield or rec.yieldMin or rec.numMade, 1) or 1)
    local vendTbl = type(ns.VENDOR_REAGENTS) == "table" and ns.VENDOR_REAGENTS or nil
    local parsed = (econKey and type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed))
        and ns.snapshotParsed[econKey] or nil
    local parsedItems = (type(parsed) == "table" and type(parsed.items) == "table") and parsed.items or nil
    local hasContention = false
    for i = 1, #rec.reagents do
        local rg = rec.reagents[i]
        local rid = type(rg) == "table" and (rg.itemID or rg.id or rg[1]) or nil
        if rid and (usedRgQty[rid] or 0) > 0 then
            hasContention = true
            break
        end
    end
    local finalQty = ia.maxQty or 1
    if hasContention and (not suppressed) then
        local seqCap, seqDepthC, seqFull, _, seqBlendedC =
            H.clampCraftQtyByReagentDepth(id, econKey, finalQty, recipesByOut, ia, suppressed, 1.10, liveBank, snapUpdatedAt, usedRgQty)
        if not seqCap or seqCap < 1 then
            return false
        end
        if seqCap < finalQty or (seqFull and seqDepthC and seqDepthC > 0) or (seqBlendedC and seqBlendedC > 0) then
            local oldQty = max(1, finalQty)
            local oldBuyG = ia.buyAtG or 0.01
            local oldNetProfitG = ia.netProfitG or 0.0
            finalQty = seqCap
            ia.maxQty = finalQty
            if seqFull and seqDepthC and seqDepthC > 0 then
                local newCostC = ceil(1.01 * seqDepthC)
                if newCostC > floor(oldBuyG * 10000.0 + 0.5) then
                    ia.buyAtG = H.roundPrice(newCostC / 10000.0)
                end
            elseif seqBlendedC and seqBlendedC > 0 then
                local newCostC = ceil(seqBlendedC)
                if newCostC > floor(oldBuyG * 10000.0 + 0.5) then
                    ia.buyAtG = H.roundPrice(newCostC / 10000.0)
                end
            end
            local buyG = ia.buyAtG or 0.01
            local buyChanged = (buyG ~= oldBuyG)
            local sellG = ia.sellAtG or buyG
            local depCycleG = ((ia.listDurH == 24) and 3.0 or 1.0) * (ia.dep8G or 0)
            local netUnitG = (sellG * (ahNet or 0.95)) - buyG - (ia.burnCycles or 0) * depCycleG
            local seqRoi = netUnitG / max(0.0001, buyG)
            if netUnitG <= 0 or seqRoi < 0.06 or (ia.pFill and ia.pFill < 0.25 and seqRoi < 0.14) then
                return false
            end
            local newNetProfitG = netUnitG * finalQty
            ia.netProfitG = H.roundClean(newNetProfitG, 2)
            ia.roiPct = H.roundClean(seqRoi * 100.0, 1)
            ia.marginPct = ia.roiPct
            ia.capG = H.roundClean(max(1.0, buyG * finalQty), 2)
            if finalQty ~= oldQty or buyChanged then
                local evScale = (oldNetProfitG > 0.0001) and (newNetProfitG / oldNetProfitG) or (finalQty / oldQty)
                ia.evGph = H.roundClean((ia.evGph or 0) * evScale, 4)
                ia.evGpdSlot = H.roundClean((ia.evGpdSlot or 0) * evScale, 2)
                ia.roicPctPerDay = H.roundClean(((ia.evGpdSlot or 0) / max(1.0, ia.capG)) * 100.0, 1)
                ia.rankGpd = H.roundClean((ia.evGpdSlot or 0) / H.sqrt(max(25.0, ia.capG) / 100.0), 4)
                ia.whyLines = H.buildInvAlphaWhyLines(ia)
                ia.whyText = tconcat(ia.whyLines, " | ")
                row.tipLines = ia.whyLines
            end
        end
    end
    local batches = ceil(finalQty / yields)
    for i = 1, #rec.reagents do
        local rg = rec.reagents[i]
        if type(rg) == "table" then
            local rid = rg.itemID or rg.id or rg[1]
            local rqty = H.safeNum(rg.qty or rg.count or rg[2], 1) or 1
            if rid and rqty > 0 then
                local vendC = (vendTbl and type(vendTbl[rid]) == "number" and vendTbl[rid] > 0) and vendTbl[rid] or 0
                local trackAh = (vendC <= 0)
                if not trackAh then
                    local ahP = nil
                    if type(liveBank) == "table" and next(liveBank) ~= nil then
                        local lr = liveBank[rid] or liveBank[tostring(rid)]
                        if type(lr) == "table" and lr.absent ~= true then
                            ahP = H.safeNum(lr.price or lr.minBuyout, nil)
                        end
                    end
                    if not ahP and parsedItems and type(parsedItems[rid]) == "table" then
                        ahP = H.safeNum(parsedItems[rid].minBuyout, nil)
                    end
                    if ahP and ahP > 0 and ahP < vendC then
                        trackAh = true
                    end
                end
                if trackAh then
                    usedRgQty[rid] = (usedRgQty[rid] or 0) + ceil(batches * rqty)
                end
            end
        end
    end
    return true
end

function H.runBuyPipeline(ctx)
    if ctx.provenOnly == true then
        return H.runInvAlphaBuyPipeline(ctx)
    end
    local gfm = ctx.gfm
    local econKey = ctx.econKey
    local now = ctx.now
    local parsedItems = ctx.parsedItems
    local liveBank = ctx.liveBank
    local suppressed = ctx.suppressed
    local hasRealmVelocity = ctx.hasRealmVelocity
    local totalRealmItems = ctx.totalRealmItems
    local dataMode = ctx.dataMode
    local calendar = ctx.calendar
    local activeSectors = ctx.activeSectors
    local activeSyms = ctx.activeSyms
    local ahNet = ctx.ahNet or H.resolveAhNet(econKey, gfm)
    local ahCut = 1.0 - ahNet
    local ahCutPct = ctx.ahCutPct or floor(ahCut * 100.0 + 0.5)
    local isNeutral = (ctx.isNeutral == true) or H.isNeutralEcon(econKey, ahNet, gfm)
    local feeTrapLo = -(ahCut * 100.0)
    local beDiscPct = -H.roundClean((ahCut / max(0.01, ahNet)) * 100.0, 2)
    local vendorCaps = (gfm and gfm.FOREVER_VENDOR_CAP_G) or {}
    local cdIds = (gfm and gfm.COOLDOWN_RECIPE_IDS) or {}
    local flagshipByID = (gfm and gfm.FLAGSHIP_BY_ID) or {}
    local recipesByOut = type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT or nil

    local stage1 = {}
    local totalScanned = 0

    local function considerStage1(id, spotC, listed, numAuctions, rec, anchoredMkt7dC, anchoredHist30dC, anchoredDailySold, spotSource)
        totalScanned = totalScanned + 1
        if not spotC or spotC <= 0 or not listed or listed <= 0 then return end
        local spotG = spotC / 10000.0
        if spotG > 25000.0 then return end

        -- Cheap price, supply & seller-count pre-check before class & velocity lookups
        if totalRealmItems >= 60 then
            if spotG < 0.25 then return end
            if listed < 5 then return end
            if numAuctions ~= nil and numAuctions < 2 then return end
        else
            if spotG < 0.05 then return end
            if listed < 1 then return end
        end

        -- Nil-safe dynamic NPC cap check
        local vendorCapG = vendorCaps[id]
        if vendorCapG and vendorCapG > 0 and spotG >= vendorCapG * ahNet then
            return
        end

        -- Item class, BoP, Writ, and NPC-vendor guard
        local allowed, cls, sub, quality = H.isAllowedBuyItem(id, spotC, totalRealmItems)
        if not allowed then return end

        -- Velocity & liquidity check (ZERO Hist7d / Depth calls before this!)
        local estDailySold, velSource, velRec
        if anchoredDailySold ~= nil then
            estDailySold = anchoredDailySold
            velSource = "anchored"
        else
            estDailySold, velSource, velRec = H.readVelocity(id, econKey, listed, hasRealmVelocity, suppressed, ctx)
        end
        local turnoverG = spotG * estDailySold
        if totalRealmItems >= 60 then
            if estDailySold < 5.0 then return end
            if turnoverG < 200.0 then return end
        else
            if estDailySold < 1.0 then return end
        end

        -- Now compute 7D median reference & trend ONLY for Stage 1 liquidity survivors
        local recTs = (rec and H.safeNum(rec.updatedAt or rec.at or rec.timestamp, nil))
            or ((spotSource == "live_scan" and type(liveBank) == "table") and H.safeNum(liveBank._scannedAt, nil))
            or (ctx.snapUpdatedAt and ctx.snapUpdatedAt > 0 and ctx.snapUpdatedAt)
            or now
        local med7C, hist30dC, trend7dPct, dayDropPct, isCapped30d
        if anchoredMkt7dC ~= nil then
            med7C = anchoredMkt7dC
            hist30dC = anchoredHist30dC
            trend7dPct = nil
            dayDropPct = 0.0
            isCapped30d = false
        else
            med7C, hist30dC, _, _, _, trend7dPct, dayDropPct, isCapped30d = H.calcRef7d(id, econKey, rec, spotC, suppressed, true, recTs)
        end
        local med7G = (med7C and med7C > 0) and (med7C / 10000.0) or nil
        if not med7G or med7G <= 0 then
            if totalRealmItems >= 60 then return end
            med7G = spotG
        end
        local hist30dG = (hist30dC and hist30dC > 0) and (hist30dC / 10000.0) or nil
        local vsMed7Pct = H.roundClean(((spotG - med7G) / med7G) * 100.0, 2)
        if vsMed7Pct > 20.0 then return end

        -- Lossless Stage 1 pre-filters BEFORE top-80 shortlist truncation:
        --   1. Reject vsMed7Pct > 5% unless vendor floor (cannot satisfy any Mandatory Buy Gate edge).
        --   2. Reject dynamic fee-trap band (feeTrapLo < vsMed7Pct < -0.5) unless vendor floor or non-CD craft candidate.
        --   3. Reject crashing items unless vendor floor or verified non-CD craft floor.
        local hasNonCdCraft = H.hasNonCdRecipe(id, recipesByOut, cdIds)
        local isCrashing = (trend7dPct ~= nil and trend7dPct < -10.0) or (dayDropPct ~= nil and dayDropPct < -20.0)
        local isAbove5 = (vsMed7Pct > 5.0)
        local isInFeeTrapBand = (vsMed7Pct < -0.5 and vsMed7Pct > feeTrapLo)
        local cachedCraft = nil
        local craftComputed = false
        local cachedVendorSellG = nil
        if isAbove5 or isInFeeTrapBand or isCrashing then
            local vSellG = H.resolveVendorSellG(id, gfm)
            cachedVendorSellG = vSellG
            local isVendorFloorCand = (vSellG > 0 and spotG <= vSellG * 1.08)
            if isAbove5 and (not isVendorFloorCand) then
                return
            end
            local s1Bm = nil
            if isInFeeTrapBand and (not isVendorFloorCand) then
                if hasNonCdCraft and H.canPassBelowMatCheap(id, spotC, econKey, cls, estDailySold) then
                    s1Bm = (H.evalCraftDefense(H._s1Cd, id, spotC, econKey, numAuctions, ahCut, estDailySold, floor(vSellG * 10000 + 0.5), true, true).belowMatVerified == true)
                else
                    s1Bm = false
                end
                if not s1Bm then
                    return
                end
            end
            if isCrashing then
                local isCraftFloorCand = false
                if (not isVendorFloorCand) and hasNonCdCraft then
                    if s1Bm ~= nil then
                        isCraftFloorCand = s1Bm
                    elseif H.canPassBelowMatCheap(id, spotC, econKey, cls, estDailySold) then
                        isCraftFloorCand = (H.evalCraftDefense(H._s1Cd, id, spotC, econKey, numAuctions, ahCut, estDailySold, floor(vSellG * 10000 + 0.5), true, true).belowMatVerified == true)
                    end
                end
                if (not isVendorFloorCand) and (not isCraftFloorCand) then
                    return
                end
            end
        end

        local demSup = estDailySold / max(1, listed)
        local nonCdCraftHint = hasNonCdCraft and 4.0 or 0.0
        local catHintBonus = 0.0
        local flagSpec = flagshipByID[id]
        local cachedSector = nil
        if flagSpec and activeSyms[flagSpec.sym] then
            catHintBonus = 4.0
        elseif gfm and type(gfm.inferSectorForItem) == "function" then
            local secName = gfm.inferSectorForItem(id)
            cachedSector = secName
            if secName and activeSectors[secName] then
                catHintBonus = 2.0
            end
        end
        local trendHint = H.clamp(trend7dPct and (trend7dPct * 0.4) or 0.0, -4.0, 8.0)
        local pullbackHint = (vsMed7Pct <= beDiscPct and vsMed7Pct >= -35.0) and 10.0 or 0.0
        local preScore = trendHint
            + pullbackHint
            + H.clamp(demSup * 4.0, 0.0, 12.0)
            + H.clamp(log10(1.0 + max(0.0, turnoverG)) * 2.5, 0.0, 10.0)
            + nonCdCraftHint + catHintBonus

        stage1[#stage1 + 1] = {
            id = id,
            spotC = spotC,
            spotG = spotG,
            listed = listed,
            numAuctions = numAuctions,
            rec = rec,
            recTs = recTs,
            spotSource = spotSource,
            cls = cls,
            sub = sub,
            quality = quality,
            vendorCapG = vendorCapG,
            vendorSellG = cachedVendorSellG,
            craft = cachedCraft,
            craftComputed = craftComputed,
            sector = cachedSector,
            estDailySold = estDailySold,
            velSource = velSource,
            velObsHours = (type(velRec) == "table") and H.safeNum(velRec.obsHours or velRec.spanHours, nil) or nil,
            velIsNew = (type(velRec) == "table" and velRec.isNewItem == true),
            turnoverG = turnoverG,
            demSup = demSup,
            mkt7dG = med7G,
            med7G = med7G,
            hist30dG = hist30dG,
            vs7dPct = vsMed7Pct,
            vsMed7Pct = vsMed7Pct,
            trend7dPct = trend7dPct,
            dayDropPct = dayDropPct,
            isCapped30d = isCapped30d,
            hasNonCdCraft = hasNonCdCraft,
            preScore = preScore,
        }
    end

    if dataMode == "live" then
        local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource()) or "auto"
        local hasLiveBank = (type(liveBank) == "table" and next(liveBank) ~= nil)
        local allowLiveOverride = hasLiveBank and (priceMode ~= "snapshot")
        local useParsed = (priceMode ~= "live_ah") and (type(parsedItems) == "table") and (next(parsedItems) ~= nil)
        local snapUpdatedAt = ctx.snapUpdatedAt
        local seenIds = {}
        if useParsed then
            for rawId, rawRec in pairs(parsedItems) do
                local id = (type(rawId) == "number" and rawId > 0 and rawId == floor(rawId)) and rawId or H.posInt(rawId)
                if id and not seenIds[id] then
                    seenIds[id] = true
                    local hasLiveHit = allowLiveOverride and (liveBank[id] ~= nil or liveBank[tostring(id)] ~= nil)
                    if (not hasLiveHit)
                        and type(rawRec) == "table"
                        and type(rawRec.minBuyout) == "number" and rawRec.minBuyout > 0
                        and type(rawRec.qty) == "number" and rawRec.qty > 0 then
                        considerStage1(id, rawRec.minBuyout, floor(rawRec.qty + 0.5), rawRec.numAuctions, rawRec, nil, nil, nil, "snapshot")
                    else
                        local spotC, listed, numA, rec, spotSrc = H.readStrictLiveSpot(id, econKey, parsedItems, liveBank, suppressed, snapUpdatedAt)
                        if spotC then
                            considerStage1(id, spotC, listed, numA, rec, nil, nil, nil, spotSrc)
                        else
                            totalScanned = totalScanned + 1
                        end
                    end
                end
            end
            if allowLiveOverride then
                for rawId in pairs(liveBank) do
                    local id = H.posInt(rawId)
                    if id and not seenIds[id] then
                        seenIds[id] = true
                        local spotC, listed, numA, rec, spotSrc = H.readStrictLiveSpot(id, econKey, nil, liveBank, suppressed, snapUpdatedAt)
                        if spotC then
                            considerStage1(id, spotC, listed, numA, rec, nil, nil, nil, spotSrc)
                        else
                            totalScanned = totalScanned + 1
                        end
                    end
                end
            end
        elseif allowLiveOverride then
            for rawId in pairs(liveBank) do
                local id = H.posInt(rawId)
                if id and not seenIds[id] then
                    seenIds[id] = true
                    local spotC, listed, numA, rec, spotSrc = H.readStrictLiveSpot(id, econKey, nil, liveBank, suppressed, snapUpdatedAt)
                    if spotC then
                        considerStage1(id, spotC, listed, numA, rec, nil, nil, nil, spotSrc)
                    else
                        totalScanned = totalScanned + 1
                    end
                end
            end
        end
    else
        -- Anchored offline fallback via flagships
        local flagships = ctx.anchoredFlagships or {}
        for i = 1, #flagships do
            local sec = flagships[i]
            local id = H.posInt(sec and sec.itemID)
            local spotG = H.safeNum(sec and sec.lastPrice, nil)
            if id and spotG and spotG > 0 then
                local spotC = floor(spotG * 10000.0 + 0.5)
                local listed = H.posInt(sec.listedQty or sec.minAskQty) or max(5, floor((H.safeNum(sec.baseVol, 100) or 100) * 0.25 + 0.5))
                local estDaily = max(1, floor((H.safeNum(sec.baseVol, 80) or 80) * 0.12))
                local m7G = (H.safeNum(sec.marketAvg7d, 0) or 0) > 0 and sec.marketAvg7d or spotG
                local h30G = (H.safeNum(sec.histAvg30d, 0) or 0) > 0 and sec.histAvg30d or nil
                considerStage1(id, spotC, listed, nil, nil, floor(m7G * 10000.0 + 0.5),
                    h30G and floor(h30G * 10000.0 + 0.5) or nil, estDaily)
            end
        end
    end

    tsort(stage1, function(a, b)
        if a.preScore ~= b.preScore then return a.preScore > b.preScore end
        if a.turnoverG ~= b.turnoverG then return a.turnoverG > b.turnoverG end
        return a.id < b.id
    end)

    local shortlistCount = min(80, #stage1)
    local depthFn = (not suppressed) and H.resolveDepthReader() or nil
    local buyCandidates = {}

    for i = 1, shortlistCount do
        local c = stage1[i]
        local id = c.id
        local spotG = c.spotG
        local mkt7dG = c.mkt7dG
        local vs7dPct = c.vs7dPct

        local vendorSellG = (c.vendorSellG ~= nil) and c.vendorSellG or H.resolveVendorSellG(id, gfm)
        -- Deep Dive 1H / daily-fallback technical rating parity check FIRST (fast reject SELL / STRONG SELL)
        local liveSnap = {
            priceGold = spotG,
            listed = c.listed,
            timestamp = c.recTs or (c.rec and (c.rec.updatedAt or c.rec.at or c.rec.timestamp)) or now,
            estDailyVol = c.estDailySold,
            isLiveScanOverride = (c.spotSource == "live_scan"),
        }
        local tech1H = (gfm and type(gfm.computeRealHourlyTech) == "function")
            and gfm.computeRealHourlyTech(id, econKey, now, liveSnap)
            or { verdictText = "NO DATA", score = 0, barCount = 0, isWarmingUp = true }
        local techVerdict = tech1H.verdictText or "NO DATA"

        if techVerdict ~= "STRONG SELL" and techVerdict ~= "SELL" then
            local liveDepth = nil
            if c.spotSource == "live_scan" then
                if type(ns.GetSavedItemLots) == "function" then
                    local okL, lots, lotAt = pcall(ns.GetSavedItemLots, id, econKey)
                    local lotTs = H.safeNum(lotAt, 0) or 0
                    local lRecTs = (c.rec and H.safeNum(c.rec.updatedAt or c.rec.at or c.rec.timestamp, 0))
                        or ((type(liveBank) == "table") and H.safeNum(liveBank._scannedAt, 0))
                        or 0
                    if okL and type(lots) == "table" and #lots >= 1 and (lotTs <= 0 or lRecTs <= 0 or lotTs >= lRecTs) then
                        liveDepth = lots
                    end
                end
            elseif depthFn then
                local okD, tiers = pcall(depthFn, id, econKey, true)
                if okD and type(tiers) == "table" and #tiers >= 1 then
                    liveDepth = tiers
                end
            end
            local hasRealDepth = (type(liveDepth) == "table" and #liveDepth >= 1)

            local name = H.resolveItemName(id, nil, gfm)
            local icon = H.resolveItemIcon(id, gfm)
            local sector = c.sector
                or (gfm and type(gfm.inferSectorForItem) == "function" and gfm.inferSectorForItem(id))
                or "Consumables"
            local flagSpec = flagshipByID[id]
            local sym = (flagSpec and flagSpec.sym)
                or (gfm and type(gfm.makeSyntheticTicker) == "function" and gfm.makeSyntheticTicker(name, id))
                or tostring(id)

            local craft
            if c.craftComputed then
                craft = c.craft
            elseif gfm and type(gfm.computeLiveRecipeCraft) == "function" then
                craft = gfm.computeLiveRecipeCraft(id, spotG, econKey)
            end
            local craftCostG = (craft and H.safeNum(craft.costG, 0)) or 0
            local craftIsCooldown = (craft ~= nil and craft.isCooldown == true)

            -- Track D: Normalized craft defense profile & strict 6-gate BUY <MAT evaluation
            local bcd = H.evalCraftDefense(
                H._buyCd, id, floor(spotG * 10000.0 + 0.5), econKey,
                c.numAuctions, ahCut, c.estDailySold, floor(vendorSellG * 10000.0 + 0.5), true)
            local effCraftG = (bcd.normCraftG and bcd.normCraftG > 0) and bcd.normCraftG or craftCostG

            -- Exclude leveling byproducts & low-tier leveling rods/bombs/starter bags from craft-floor support
            local suppressCraftFloor = bcd.isLvl or H.shouldSuppressCraftFloor(c.cls, name, spotG, effCraftG)

            local spotCForSec = floor(spotG * 10000.0 + 0.5)
            local secLite = {
                itemID = id,
                sym = sym,
                name = name,
                sector = sector,
                ahNet = ahNet,
                rawMinAskPx = spotG,
                minAskPx = spotG,
                lastPrice = spotG,
                marketAvg7d = mkt7dG,
                histAvg30d = c.hist30dG,
                vsMarketPct = vs7dPct,
                listedQty = c.listed,
                numAuctions = c.numAuctions,
                hasLivePrice = (dataMode == "live"),
                vendorSellG = vendorSellG,
                vendorCapG = c.vendorCapG,
                craftIsLive = (craft ~= nil and not suppressCraftFloor),
                craftIsCooldown = craftIsCooldown,
                craftCostG = (not suppressCraftFloor) and effCraftG or 0,
                craftNetProfitG = craft and craft.netProfitG or nil,
                craftArbPct = craft and craft.roiPct or nil,
                _craftDefenseResolved = true,
                _craftDefenseEcon = econKey,
                isCrafted = bcd.isCrafted,
                craftMoatTier = bcd.moatTier,
                craftMoatMask = bcd.moatMask,
                craftMoatLabel = bcd.moatLabel,
                craftIsLevelingRisk = bcd.isLvl,
                normCraftCostG = bcd.normCraftG,
                craftElasticCeilG = bcd.elasticCeilG,
                craftHasHighWick = bcd.hasHighWick,
                craftHasLowWick = bcd.hasLowWick,
                craftHasThinMajor = bcd.hasThinMajor,
                craftHasCrashReagent = bcd.hasCrashReagent,
                craftSingleRec = bcd.singleRec,
                _preBelowMatSpotC = spotCForSec,
                _preBelowMatVerified = (bcd.belowMatVerified == true),
                _preBelowMatReason = bcd.belowMatReason,
            }

            local ob = (gfm and type(gfm.buildOrderBook) == "function")
                and gfm.buildOrderBook(secLite, econKey, liveDepth or false) or nil
            local guard = (gfm and type(gfm.buildEconomicGuard) == "function") and gfm.buildEconomicGuard(secLite, ob, econKey)
                or { flags = {}, atVendorFloor = false, resetFeeTrap = false }
            local cat = (gfm and type(gfm.matchCalendarCatalyst) == "function") and gfm.matchCalendarCatalyst(secLite, calendar)
                or { catalystBias = "NONE", matchKind = "NONE", isLive = false }

            local reject = false

            -- Hard NPC cap ceiling guard
            if guard.vendorCapG and guard.capHeadroomNetPct and guard.capHeadroomNetPct <= 0 then
                reject = true
            end

            -- Single-Unit & Lowball Bait Check across ALL edges (Patch B2: EvalDepthBodyFloor re-anchor or reject)
            local isDownWick = false
            if (not reject) and hasRealDepth and ob and type(ob.asks) == "table" and ob.asks[1] then
                local refH30C = c.hist30dG and floor(c.hist30dG * 10000.0 + 0.5) or nil
                local sIdxD, bodyC, _, wasBaitD = H.resolveDepthBodyStart(liveDepth, c.listed, refH30C, true)
                if wasBaitD and bodyC and bodyC > 0 then
                    local bodyG = bodyC / 10000.0
                    isDownWick = true
                    if bodyG > mkt7dG * 0.99 then
                        reject = true
                    else
                        spotG = bodyG
                        vs7dPct = H.roundClean(((spotG - mkt7dG) / max(0.0001, mkt7dG)) * 100.0, 2)
                        secLite.rawMinAskPx = spotG
                        secLite.minAskPx = spotG
                        secLite.lastPrice = spotG
                        secLite.vsMarketPct = vs7dPct
                        spotCForSec = floor(spotG * 10000.0 + 0.5)
                        bcd = H.evalCraftDefense(
                            H._buyCd, id, spotCForSec, econKey,
                            c.numAuctions, ahCut, c.estDailySold, floor(vendorSellG * 10000.0 + 0.5), true)
                        secLite._preBelowMatSpotC = spotCForSec
                        secLite._preBelowMatVerified = (bcd.belowMatVerified == true)
                        secLite._preBelowMatReason = bcd.belowMatReason
                        if gfm and type(gfm.buildEconomicGuard) == "function" then
                            guard = gfm.buildEconomicGuard(secLite, ob, econKey)
                        end
                    end
                elseif (ob.asks[1].qty or 0) < 2 then
                    local ask2 = ob.asks[2]
                    if (not ask2) or (ask2.rawPx or spotG) > mkt7dG * 0.99 then
                        reject = true
                    end
                end
            end

            -- Dynamic FEE TRAP guard across ALL guard.flags (strictly 6-gate BUY <MAT; zero -5.5% bypass!)
            local belowNetQty = (ob and H.safeNum(ob.belowNetProfitQty, 0)) or 0
            local verifiedBelowMat = (not craftIsCooldown) and (not suppressCraftFloor) and (bcd.belowMatVerified == true)
            if (not reject) and (guard.isFeeTrap == true or H.hasGuardFlag(guard, "FEE TRAP")) then
                local savedByFloor = (guard.atVendorFloor == true) or verifiedBelowMat
                if not savedByFloor then
                    reject = true
                end
            end

            local craftPts = 0.0
            if (not reject) and verifiedBelowMat and vs7dPct <= 5.0 then
                local bmPct = bcd.belowMatDiscPct or abs(guard.belowCraftPct or 20.0)
                craftPts = H.clamp(abs(bmPct) * 0.45, 0.0, 16.0)
            end

            -- Hard reject crashing 7D trend / day-0 crash unless vendor floor or 6-gate verified BUY <MAT (already excludes reagent crash)
            if (not reject)
                and ((c.trend7dPct ~= nil and c.trend7dPct < -10.0) or (c.dayDropPct ~= nil and c.dayDropPct < -20.0))
                and not (guard.atVendorFloor == true or craftPts > 0) then
                reject = true
            end

            if not reject then
                -- Real-depth ascending ask sweep + post-sweep resale ceiling capped by elastic craft ceiling + qty-scaled deposit drag
                local flipEdgeScore = 0.0
                local effFlipNetG = 0.0
                local flipRoiPct = 0.0
                local absQty = 0
                local flipCostG = 0.0
                local isFlipTrunc = false
                local ask1Qty = (ob and ob.asks and ob.asks[1] and ob.asks[1].qty) or 0
                if hasRealDepth and belowNetQty >= 3 and ask1Qty >= 2
                    and (not guard.resetFeeTrap) and (not bcd.isLvl)
                    and (not bcd.elasticCeilG or spotG < bcd.elasticCeilG)
                    and ob and type(ob.asks) == "table" and #ob.asks >= 1 then
                    absQty = min(belowNetQty, max(3, floor(c.estDailySold * 1.0)))
                    local rem = absQty
                    local sweptCost = 0.0
                    local nextAskPx = nil
                    local asks = ob.asks
                    for ti = 1, #asks do
                        local a = asks[ti]
                        local tq = max(0, floor((a.qty or 0) + 0.5))
                        local tpx = a.rawPx or a.px or spotG
                        if bcd.elasticCeilG and bcd.elasticCeilG > 0 and tpx >= bcd.elasticCeilG then
                            nextAskPx = tpx
                            break
                        end
                        if rem > 0 and tq > 0 then
                            if tq > rem then
                                sweptCost = sweptCost + rem * tpx
                                rem = 0
                                nextAskPx = tpx
                                break
                            else
                                sweptCost = sweptCost + tq * tpx
                                rem = rem - tq
                                if rem == 0 then
                                    local nxt = asks[ti + 1]
                                    if nxt then
                                        nextAskPx = nxt.rawPx or nxt.px
                                    end
                                    break
                                end
                            end
                        end
                    end
                    local boughtQty = absQty - rem
                    if boughtQty >= 3 and sweptCost > 0 then
                        absQty = boughtQty
                        flipCostG = sweptCost
                        local resaleCeil = (nextAskPx and nextAskPx > 0) and min(mkt7dG, nextAskPx) or mkt7dG
                        if bcd.elasticCeilG and bcd.elasticCeilG > 0 then
                            resaleCeil = min(resaleCeil, bcd.elasticCeilG)
                        end
                        local rawFlipNet = (absQty * (resaleCeil * ahNet)) - flipCostG
                        local depG = H.calcFlipDepositG(vendorSellG, absQty, isNeutral)
                        effFlipNetG = max(0.0, rawFlipNet - (depG * 0.5))
                        flipRoiPct = (effFlipNetG / max(0.01, flipCostG)) * 100.0
                        if effFlipNetG >= 1.0 and flipRoiPct >= 6.0 then
                            flipEdgeScore = H.clamp(effFlipNetG / 1.8, 0.0, 22.0) + H.clamp(flipRoiPct * 0.35, 0.0, 13.0)
                            isFlipTrunc = (ob.isResetTruncated == true and absQty >= belowNetQty)
                        end
                    end
                end

                -- 1. trendTechScore (0..26)
                local techBase = 0.0
                if techVerdict == "STRONG BUY" then
                    techBase = 18.0
                elseif techVerdict == "BUY" then
                    techBase = 12.0
                elseif techVerdict == "NEUTRAL" then
                    techBase = 4.0
                end
                local trendPts = (c.trend7dPct ~= nil and c.trend7dPct >= 0) and H.clamp(c.trend7dPct * 0.4, 0.0, 8.0) or 0.0
                local trendTechScore = H.clamp(techBase + trendPts, 0.0, 26.0)

                -- 2. valueEdgeScore (0..32)
                local dipPullbackPts = (vs7dPct >= (beDiscPct - 4.74) and vs7dPct <= beDiscPct) and 10.0 or 0.0
                local vendPts = guard.atVendorFloor and 12.0 or 0.0
                local valueEdgeScore = H.clamp(max(flipEdgeScore, dipPullbackPts) + craftPts + vendPts, 0.0, 32.0)

                -- 3. liquidityScore (0..24)
                local liquidityScore = H.clamp(c.demSup * 4.0, 0.0, 12.0)
                    + H.clamp(log10(1.0 + max(0.0, c.turnoverG)) * 3.0, 0.0, 12.0)

                -- 4. catalystScore (0..18)
                local catalystScore = 0.0
                if cat and cat.catalystBias ~= "NONE" then
                    local cBase = (cat.matchKind == "DIRECT") and 12.0 or 6.0
                    local cDip = (vs7dPct <= 2.0) and 6.0 or 0.0
                    catalystScore = H.clamp(cBase + cDip, 0.0, 18.0)
                end

                -- Single nil-safe NPC cap proximity penalty
                local capPenalty = 0.0
                if (c.vendorCapG and c.vendorCapG > 0 and spotG >= c.vendorCapG * 0.85)
                    or (type(guard.primary) == "string" and guard.primary:find("NEAR", 1, true) ~= nil) then
                    capPenalty = 20.0
                end

                local totalScore = H.clamp(
                    H.roundClean(trendTechScore + valueEdgeScore + liquidityScore + catalystScore - capPenalty, 1),
                    0.0, 100.0)

                -- Mandatory Buy Gate: at least one genuine edge required (elastic craft ceiling enforced on FLIP/CATALYST/TECH/DIP)
                local elasticBuyOk = (not bcd.isLvl) and (not bcd.elasticCeilG or spotG < bcd.elasticCeilG)
                local hasFlipEdge = (flipEdgeScore > 0 and effFlipNetG >= 1.0 and flipRoiPct >= 6.0 and belowNetQty >= 3 and elasticBuyOk)
                local hasCraftEdge = (craftPts > 0 and verifiedBelowMat)
                local hasVendorEdge = (guard.atVendorFloor == true)
                local hasCatalystEdge = (elasticBuyOk and cat and cat.catalystBias ~= "NONE" and vs7dPct <= 5.0
                    and c.demSup >= ((dataMode == "anchored") and 0.4 or 0.7))
                local hasTechEdge = (elasticBuyOk and (techVerdict == "STRONG BUY" or techVerdict == "BUY")
                    and vs7dPct <= 5.0 and (tech1H.oscRsi == nil or tech1H.oscRsi < 70))
                local hasDipEdge = (elasticBuyOk and dataMode == "anchored" and vs7dPct <= (beDiscPct - 0.74) and c.demSup >= 0.4)

                if hasFlipEdge or hasCraftEdge or hasVendorEdge or hasCatalystEdge or hasTechEdge or hasDipEdge then
                    local edgeKind, edgeText, edgeTone, edgeRank
                    if hasFlipEdge then
                        edgeKind = "FLIP"
                        edgeTone = "flip"
                        edgeRank = 6
                        local tSfx = isFlipTrunc and "+" or ""
                        edgeText = format("FLIP +%s (%dx%s)", H.fmtCompactG(effFlipNetG), absQty, tSfx)
                    elseif hasCraftEdge then
                        edgeKind = "CRAFT"
                        edgeTone = "craft"
                        edgeRank = 5
                        edgeText = format("< MATS %.0f%%", abs(guard.belowCraftPct or bcd.belowMatDiscPct or 0))
                    elseif hasCatalystEdge then
                        edgeKind = "CATALYST"
                        edgeTone = "catalyst"
                        edgeRank = 4
                        edgeText = format("%s BUY", H.friendlyBuyEventPrefix(cat.eventId))
                    elseif hasTechEdge then
                        edgeKind = "TECH"
                        edgeTone = "tech"
                        edgeRank = 3
                        edgeText = (techVerdict == "STRONG BUY") and "STRONG BUY" or "BUY TREND"
                    elseif hasVendorEdge then
                        edgeKind = "VENDOR"
                        edgeTone = "vendor"
                        edgeRank = 2
                        edgeText = "AT VENDOR"
                    else
                        edgeKind = "DIP"
                        edgeTone = "dip"
                        edgeRank = 1
                        edgeText = format("DIP -%.0f%%", abs(H.roundClean(vs7dPct, 0)))
                    end

                    local row = {
                        rank = 0,
                        itemID = id,
                        sym = sym,
                        name = name,
                        icon = icon,
                        sector = sector,
                        quality = c.quality,
                        ahNet = ahNet,
                        ahCutPct = ahCutPct,
                        score = totalScore,
                        spotG = H.roundPrice(spotG),
                        rawSpotG = H.roundClean(spotG, 4),
                        mkt7dG = H.roundPrice(mkt7dG),
                        med7G = H.roundPrice(mkt7dG),
                        hist30dG = c.hist30dG and H.roundPrice(c.hist30dG) or nil,
                        vs7dPct = vs7dPct,
                        vsMed7Pct = vs7dPct,
                        trend7dPct = c.trend7dPct,
                        dayDropPct = c.dayDropPct,
                        isCapped30d = (c.isCapped30d == true),
                        tech1HVerdict = techVerdict,
                        tech1HScore = H.roundClean(tech1H.score or 0, 3),
                        tech1HBarCount = tech1H.barCount or 0,
                        tech1HOscRsi = tech1H.oscRsi,
                        tech1HIsWarmingUp = (tech1H.isWarmingUp == true),
                        listed = c.listed,
                        numAuctions = c.numAuctions,
                        estDailySold = H.roundClean(c.estDailySold, 2),
                        velSource = c.velSource,
                        velObsHours = c.velObsHours,
                        velIsNew = c.velIsNew,
                        demSup = H.roundClean(c.demSup, 2),
                        flow = H.roundClean(c.demSup, 2),
                        turnoverG = H.roundClean(c.turnoverG, 2),
                        edgeKind = edgeKind,
                        edgeText = edgeText,
                        edgeTone = edgeTone,
                        edgeRank = edgeRank,
                        hasRealDepth = hasRealDepth,
                        flipNetG = hasFlipEdge and H.roundClean(effFlipNetG, 2) or 0.0,
                        flipRoiPct = hasFlipEdge and H.roundClean(flipRoiPct, 1) or 0.0,
                        flipQty = hasFlipEdge and absQty or 0,
                        flipResetCostG = hasFlipEdge and H.roundClean(flipCostG, 2) or 0.0,
                        isResetTruncated = hasFlipEdge and isFlipTrunc or false,
                        belowNetProfitQty = belowNetQty,
                        craftCostG = (effCraftG > 0) and H.roundPrice(effCraftG) or nil,
                        craftRawCostG = (craftCostG > 0) and craftCostG or nil,
                        normCraftCostG = (bcd.normCraftG and bcd.normCraftG > 0) and H.roundPrice(bcd.normCraftG) or nil,
                        craftRecipeName = (craft and craft.recipeName) or nil,
                        craftNetProfitG = (craft and craft.netProfitG ~= nil) and H.roundClean(craft.netProfitG, 2) or nil,
                        craftArbPct = (craft and craft.roiPct ~= nil) and H.roundClean(craft.roiPct, 1) or nil,
                        craftIsCooldown = craftIsCooldown,
                        belowCraftPct = guard.belowCraftPct or (verifiedBelowMat and bcd.belowMatDiscPct and H.roundClean(-abs(bcd.belowMatDiscPct), 1) or nil),
                        isCrafted = bcd.isCrafted,
                        moatTier = bcd.moatTier,
                        moatMask = bcd.moatMask,
                        moatLabel = bcd.moatLabel,
                        isLevelingRisk = bcd.isLvl,
                        belowMatVerified = verifiedBelowMat,
                        belowMatReason = bcd.belowMatReason,
                        craftElasticCeilG = (bcd.elasticCeilG and bcd.elasticCeilG > 0) and H.roundPrice(bcd.elasticCeilG) or nil,
                        riskCode = bcd.isLvl and "LVL_DUMP" or ((bcd.isCrafted and bcd.elasticCeilG and spotG >= bcd.elasticCeilG) and "FEEDER" or nil),
                        isDownWick = isDownWick,
                        vendorSellG = vendorSellG,
                        vendorCapG = c.vendorCapG,
                        atVendorFloor = (guard.atVendorFloor == true),
                        catalystBias = (cat and cat.catalystBias) or "NONE",
                        catalystEventId = cat and cat.eventId or nil,
                        catalystTitle = cat and cat.eventTitle or nil,
                        catalystCountdown = cat and (cat.countdown or cat.shortCountdown) or nil,
                        catalystIsLive = (cat ~= nil and cat.isLive == true),
                        catalystMatchKind = (cat and cat.matchKind) or "NONE",
                        scoreBreakdown = {
                            trendTech = H.roundClean(trendTechScore, 1),
                            valueEdge = H.roundClean(valueEdgeScore, 1),
                            flip = H.roundClean(flipEdgeScore, 1),
                            discount = H.roundClean(dipPullbackPts + craftPts + vendPts, 1),
                            liquidity = H.roundClean(liquidityScore, 1),
                            catalyst = H.roundClean(catalystScore, 1),
                            capPenalty = H.roundClean(capPenalty, 1),
                        },
                    }
                    buyCandidates[#buyCandidates + 1] = row
                end
            end
        end
    end

    tsort(buyCandidates, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.turnoverG ~= b.turnoverG then return a.turnoverG > b.turnoverG end
        return a.itemID < b.itemID
    end)

    local buyRows = {}
    local limit = min(20, #buyCandidates)
    local iaModeOpts = {
        econKey = econKey,
        ahNet = ahNet,
        isNeutral = isNeutral,
        includeBoE = (ctx.includeBoE == true),
        includeLiveDip = (ctx.includeLiveDip == true),
        maxPosG = H.safeNum(ctx.maxPosG, nil) or 1000.0,
        bankrollG = H.safeNum(ctx.bankrollG, nil),
        suppressed = suppressed,
        totalRealmItems = totalRealmItems,
    }
    for i = 1, limit do
        local r = buyCandidates[i]
        r.rank = i
        H.attachRowSentiment(r, r.itemID, gfm)
        r.tipLines = H.buildBuyTipLines(r)
        r.invAlpha = H.evaluateInvAlpha({
            id = r.itemID,
            spotC = floor((r.rawSpotG or r.spotG or 0) * 10000.0 + 0.5),
            listed = r.listed,
            estDailySold = r.estDailySold,
            velObsHours = r.velObsHours,
            craft = (r.craftRawCostG ~= nil or r.craftCostG ~= nil) and {
                costG = r.craftRawCostG or r.craftCostG,
                recipeName = r.craftRecipeName,
                isCooldown = (r.craftIsCooldown == true),
            } or nil,
            craftComputed = true,
        }, gfm, iaModeOpts)
        buyRows[i] = r
    end

    return buyRows, {
        totalScanned = totalScanned,
        stage1Survivors = #stage1,
        stage2Evaluated = shortlistCount,
        buyCandidateCount = #buyCandidates,
    }
end

---------------------------------------------------------------------------------------------------
-- 5. Player-Owned Inventory Enumeration & Sell Top 20 Pipeline
---------------------------------------------------------------------------------------------------
function H.collectOwnedItems(econKey, gfm)
    local invMod = ns.Analytics and ns.Analytics.Inventory
    local invVer = (invMod and H.safeNum(invMod.version, 0)) or 0
    local ownRev = (ns.app and H.safeNum(ns.app.ownershipRev, 0)) or 0
    local ledgerInv = (type(_G.MerchantMasterLedgerDB) == "table" and not H.isSecret(_G.MerchantMasterLedgerDB))
        and _G.MerchantMasterLedgerDB.inventory or nil
    local dbChars = (type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB))
        and _G.MerchantMasterDB.chars or nil
    local oc = H.OWNED_CACHE
    if oc.out ~= nil
        and oc.econKey == econKey
        and oc.invVer == invVer
        and oc.ownRev == ownRev
        and oc.epoch == H._r4CacheEpoch
        and oc.ledgerInv == ledgerInv
        and oc.dbChars == dbChars then
        return oc.out
    end

    local out = {}
    if invMod and type(invMod.GetAllItems) == "function" then
        local ok, rows = pcall(invMod.GetAllItems, { econ = econKey })
        if ok and type(rows) == "table" then
            for i = 1, #rows do
                local r = rows[i]
                local id = H.posInt(type(r) == "table" and r.itemID or nil)
                if id then
                    local bags = max(0, floor((H.safeNum(r.bags, 0) or 0) + 0.5))
                    local bank = max(0, floor((H.safeNum(r.bank, 0) or 0) + 0.5))
                    local mail = max(0, floor((H.safeNum(r.mail, 0) or 0) + 0.5))
                    local inTransit = max(0, floor((H.safeNum(r.inTransit, 0) or 0) + 0.5))
                    local ah = max(0, floor((H.safeNum(r.ah, 0) or 0) + 0.5))
                    local bBags = max(0, floor((H.safeNum(r.boundBags, 0) or 0) + 0.5))
                    local bBank = max(0, floor((H.safeNum(r.boundBank, 0) or 0) + 0.5))
                    local rdyBags = H.safeNum(r.readyBags, nil)
                    if rdyBags == nil then rdyBags = max(0, bags - bBags) else rdyBags = max(0, floor(rdyBags + 0.5)) end
                    local rdyBank = H.safeNum(r.readyBank, nil)
                    if rdyBank == nil then rdyBank = max(0, bank - bBank) else rdyBank = max(0, floor(rdyBank + 0.5)) end
                    local readyQty = H.safeNum(r.readyQty, nil)
                    if readyQty == nil then
                        readyQty = rdyBags + rdyBank
                    else
                        readyQty = max(0, floor(readyQty + 0.5))
                    end
                    local sellable = H.safeNum(r.sellable, nil)
                    if sellable == nil then
                        sellable = readyQty + mail + inTransit + ah
                    else
                        sellable = max(0, floor(sellable + 0.5))
                    end
                    out[#out + 1] = {
                        itemID = id,
                        name = type(r.name) == "string" and r.name or nil,
                        bags = bags,
                        bank = bank,
                        mail = mail,
                        inTransit = inTransit,
                        ah = ah,
                        boundBags = bBags,
                        boundBank = bBank,
                        readyBags = rdyBags,
                        readyBank = rdyBank,
                        readyQty = readyQty,
                        sellable = sellable,
                        gear = max(0, floor((H.safeNum(r.gear, 0) or 0) + 0.5)),
                        guild = max(0, floor((H.safeNum(r.guild, 0) or 0) + 0.5)),
                    }
                end
            end
            oc.econKey = econKey
            oc.invVer = invVer
            oc.ownRev = ownRev
            oc.epoch = H._r4CacheEpoch
            oc.ledgerInv = ledgerInv
            oc.dbChars = dbChars
            oc.out = out
            return out
        end
    end

    -- Fallback 1: MerchantMasterDB.chars with per-character boundBags/boundBank subtraction
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    if db and type(db.chars) == "table" then
        local byId = {}
        local idMap = type(db.itemIDs) == "table" and db.itemIDs or nil
        local catByName = type(ns.ITEM_IDS_BY_NAME) == "table" and ns.ITEM_IDS_BY_NAME or nil
        local function resolveKey(k)
            local n = H.posInt(k)
            if n then return n end
            if type(k) == "string" then
                if catByName and catByName[k] then return H.posInt(catByName[k]) end
                if idMap and idMap[k] then return H.posInt(idMap[k]) end
                local m = k:match("^Item #(%d+)$")
                if m then return H.posInt(m) end
            end
            return nil
        end
        local function extractMap(tbl)
            local res = {}
            if type(tbl) ~= "table" then return res end
            for k, v in pairs(tbl) do
                local id = resolveKey(k)
                local q = H.safeNum(type(v) == "table" and (v.count or v.qty) or v, 0) or 0
                if id and q > 0 then
                    res[id] = (res[id] or 0) + floor(q + 0.5)
                end
            end
            return res
        end
        for cKey, c in pairs(db.chars) do
            if type(c) == "table" then
                local cEcon = c.econ or (type(cKey) == "string" and cKey:match("^[^%-]+%-[^%-]+")) or nil
                if (not econKey) or (not cEcon) or cEcon == econKey then
                    local cBags = extractMap(c.bags)
                    local cBank = extractMap(c.bank)
                    local cMail = extractMap(c.mail)
                    local cBBags = extractMap(c.boundBags)
                    local cBBank = extractMap(c.boundBank)
                    local charIds = {}
                    for id in pairs(cBags) do charIds[id] = true end
                    for id in pairs(cBank) do charIds[id] = true end
                    for id in pairs(cMail) do charIds[id] = true end
                    for id in pairs(charIds) do
                        local bq = cBags[id] or 0
                        local bkq = cBank[id] or 0
                        local mq = cMail[id] or 0
                        local bb = cBBags[id] or 0
                        local bbk = cBBank[id] or 0
                        local rdyBags = max(0, bq - bb)
                        local rdyBank = max(0, bkq - bbk)
                        local rdy = rdyBags + rdyBank
                        local sellC = rdy + mq
                        local acc = byId[id]
                        if not acc then
                            acc = {
                                itemID = id, name = H.resolveItemName(id, nil, gfm),
                                bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 0,
                                boundBags = 0, boundBank = 0, readyBags = 0, readyBank = 0, readyQty = 0, sellable = 0,
                                gear = 0, guild = 0,
                            }
                            byId[id] = acc
                        end
                        acc.bags = acc.bags + bq
                        acc.bank = acc.bank + bkq
                        acc.mail = acc.mail + mq
                        acc.boundBags = acc.boundBags + bb
                        acc.boundBank = acc.boundBank + bbk
                        acc.readyBags = acc.readyBags + rdyBags
                        acc.readyBank = acc.readyBank + rdyBank
                        acc.readyQty = acc.readyQty + rdy
                        acc.sellable = acc.sellable + sellC
                    end
                end
            end
        end
        for _, rec in pairs(byId) do
            out[#out + 1] = rec
        end
        tsort(out, function(a, b) return a.itemID < b.itemID end)
        if #out > 0 then return out end
    end

    -- Fallback 2: MerchantMasterAPI.GetOwnedCountsByID
    local api = _G.MerchantMasterAPI
    if type(api) == "table" and type(api.GetOwnedCountsByID) == "function" then
        local ok, counts = pcall(api.GetOwnedCountsByID)
        if ok and type(counts) == "table" then
            for rawId, q in pairs(counts) do
                local id = H.posInt(rawId)
                local nq = H.safeNum(q, 0) or 0
                if id and nq > 0 then
                    local iq = floor(nq + 0.5)
                    out[#out + 1] = {
                        itemID = id,
                        name = H.resolveItemName(id, nil, gfm),
                        bags = iq, bank = 0, mail = 0, inTransit = 0, ah = 0,
                        boundBags = 0, boundBank = 0, readyBags = iq, readyBank = 0, readyQty = iq, sellable = iq,
                        gear = 0, guild = 0,
                    }
                end
            end
            tsort(out, function(a, b) return a.itemID < b.itemID end)
        end
    end

    return out
end

function H.readWarmItemStatsCache(spm, econKey)
    if type(spm) ~= "table" or H.isSecret(spm) then return nil end
    local statsMap = spm._statsCache
    if type(statsMap) ~= "table" or H.isSecret(statsMap) then return nil end
    local cached = econKey and statsMap[econKey] or nil
    if type(cached) ~= "table" or H.isSecret(cached) then return nil end
    local Store = ns.Analytics and ns.Analytics.Store
    if type(Store) ~= "table" or H.isSecret(Store) then return nil end
    local verMap = spm._statsCacheVer
    if type(verMap) ~= "table" or H.isSecret(verMap) then return nil end
    local invVer = (ns.Analytics and ns.Analytics.Inventory and ns.Analytics.Inventory.version) or 0
    local dayKey = ""
    if type(Store.DayKey) == "function" then
        local okD, dk = pcall(Store.DayKey)
        if okD and not H.isSecret(dk) and dk ~= nil then
            dayKey = tostring(dk)
        end
    end
    local curVer = nil
    if Store.version ~= nil then
        curVer = tostring(Store.accountingVersion or Store.version) .. ":" .. tostring(invVer) .. ":" .. tostring(dayKey)
    elseif Store.accountingVersion ~= nil then
        curVer = "nil:" .. tostring(Store.accountingVersion) .. ":" .. tostring(invVer) .. ":" .. tostring(dayKey)
    end
    if curVer == nil or verMap[econKey] ~= curVer then
        return nil
    end
    return cached
end

function H.computeGakMetrics(gakC, gakSource, netUnitG, netStackG, sellableQty, ahNet, spm, econKey)
    local gakG, breakEvenSellG, netProfitUnitG, netProfitTotalG, netProfitPct = nil, nil, nil, nil, nil
    local isFreeManual = false
    if gakC ~= nil then
        if gakC == 0 and gakSource == "manual" then
            gakG = 0.0
            breakEvenSellG = 0.0
            netProfitUnitG = netUnitG
            netProfitTotalG = netStackG
            netProfitPct = nil
            isFreeManual = true
        elseif gakC > 0 then
            gakG = gakC / 10000.0
            if spm and type(spm.ComputeBreakEven) == "function" then
                local okBE, beC = pcall(spm.ComputeBreakEven, gakC, true, econKey)
                local nBE = okBE and H.safeNum(beC, nil) or nil
                if nBE and nBE > 0 then
                    if ahNet < 0.94 and nBE < floor(gakC / (ahNet + 0.01)) then
                        breakEvenSellG = max(1, ceil(gakC / ahNet)) / 10000.0
                    else
                        breakEvenSellG = nBE / 10000.0
                    end
                else
                    breakEvenSellG = max(1, ceil(gakC / ahNet)) / 10000.0
                end
            else
                breakEvenSellG = max(1, ceil(gakC / ahNet)) / 10000.0
            end
            netProfitUnitG = netUnitG - gakG
            netProfitTotalG = netProfitUnitG * sellableQty
            netProfitPct = H.roundClean((netProfitUnitG / gakG) * 100.0, 1)
        end
    end
    return gakG, breakEvenSellG, netProfitUnitG, netProfitTotalG, netProfitPct, isFreeManual
end

-- O(1) purchase hold age from Analytics.Store.GetLastBuyTs (nil-safe, zero ledger scan, zero alloc)
function H.readSellCraftCached(id, spotG, econKey, suppressed, liveBank, gfm)
    if not (gfm and type(gfm.computeLiveRecipeCraft) == "function") then return nil end
    local craftFn = gfm.computeLiveRecipeCraft
    local raw = (not suppressed) and H.getRawSnapshot(econKey) or nil
    if not raw then
        return craftFn(id, spotG, econKey)
    end
    local liveAt = (type(liveBank) == "table" and H.safeNum(liveBank._scannedAt, 0)) or 0
    if raw._r4SellCraftEpoch ~= H._r4CacheEpoch or raw._r4SellCraftFn ~= craftFn or raw._r4SellCraftLiveAt ~= liveAt then
        raw._r4SellCraftCache = {}
        raw._r4SellCraftEpoch = H._r4CacheEpoch
        raw._r4SellCraftFn = craftFn
        raw._r4SellCraftLiveAt = liveAt
    end
    local cCache = raw._r4SellCraftCache
    local hit = cCache[id]
    if hit ~= nil then
        if hit == false then return nil end
        if hit.spotG == spotG then return hit.rec end
    end
    local rec = craftFn(id, spotG, econKey)
    if rec == nil then
        cCache[id] = false
    else
        cCache[id] = { spotG = spotG, rec = rec }
    end
    return rec
end

function H.resolveSellHoldAgeH(id, econKey, nowSec)
    local Store = ns.Analytics and ns.Analytics.Store
    if type(Store) ~= "table" or type(Store.GetLastBuyTs) ~= "function" then
        return nil
    end
    local now = H.safeNum(nowSec, nil)
    if not now or now <= 0 then return nil end
    local ok, buyTs = pcall(Store.GetLastBuyTs, econKey, id)
    local ts = ok and H.safeNum(buyTs, nil) or nil
    if not ts or ts <= 0 or ts > now then return nil end
    return (now - ts) / 3600.0
end

-- Reconciled D1 bearish dump trigger + mandatory explicit direct-item exemption guard (zero alloc, zero GAK dependency)
function H.resolveSellSentiment(id, econKey, nowSec)
    if type(M.GetEffectiveSentiment) ~= "function" then
        return 0, 0.0, false, nil
    end
    local ok, sRec = pcall(M.GetEffectiveSentiment, id, econKey, nowSec)
    if not ok or type(sRec) ~= "table" then
        return 0, 0.0, false, nil
    end
    local sign = H.safeNum(sRec.sign, H.safeNum(sRec.base, 0)) or 0
    local src = sRec.source
    local isDirectItem = (sRec.direct == true) or (src == "item")
    if isDirectItem then
        if sign == -1 then
            return -1, 1.0, true, "direct"
        end
        return sign, 0.0, false, nil
    end
    if src == "category" and sign == -1 then
        return -1, 1.0, true, "direct"
    end
    local wNeg = H.safeNum(sRec.wNeg, 0.0) or 0.0
    local netScore = H.safeNum(sRec.netScore, H.safeNum(sRec.sEff, nil))
    local isNetBear = (netScore ~= nil) and (netScore < 0) or (sign < 0)
    if sign <= 0 and isNetBear and wNeg >= H.SENT_CFG.SELL_DUMP_WNEG then
        return -1, wNeg, true, "recipe"
    end
    return sign, wNeg, false, nil
end

-- Patch B5: Calibrated mk-3 Competition profile for Sell Windows into hoisted SCRATCH.sellDef (+0 upvalues)
function H.evalSellCompetition(sdef, id, econKey, safeSpotC, listed, numA, estDailySold, sellDepth, isCommodity, suppressed)
    local ds = max(0.1, estDailySold or 0.1)
    local stockDays = (listed or 0) / ds
    local nRungs = (type(sellDepth) == "table" and #sellDepth >= 1) and #sellDepth or 1
    local tightRungs = 0
    if type(sellDepth) == "table" and safeSpotC and safeSpotC > 0 then
        local capP = safeSpotC * 1.03
        for j = 1, #sellDepth do
            local rj = sellDepth[j]
            local pj = (type(rj) == "table") and (rj.price or rj[1]) or nil
            if pj and pj >= safeSpotC and pj <= capP then
                tightRungs = tightRungs + 1
            end
        end
    end
    local md = ns.MarketDefense
    local uc24 = nil
    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotHist24) == "function"
        and md and type(md.ComputeUndercutFreq24h) == "function" then
        local okH, h24 = pcall(ns.Pricing.GetItemSnapshotHist24, id, econKey)
        if okH and type(h24) == "table" then
            uc24 = md.ComputeUndercutFreq24h(h24, numA)
        end
    end
    if uc24 == nil then
        if md and type(md.ComputeUndercutFreq24h) == "function" then
            uc24 = md.ComputeUndercutFreq24h(nil, numA)
        else
            uc24 = 0.20
        end
    end
    local pUc8, pFill, expRelists, burnCycles, compMult, recommend8h, compTier = 0.50, 0.36, 2.78, 1.78, 1.0, false, "LOW"
    if md and type(md.EvalCompetitionAndFill) == "function" then
        pUc8, pFill, expRelists, burnCycles, compMult, recommend8h, compTier =
            md.EvalCompetitionAndFill(numA, listed, ds, 0.15, nRungs, uc24, isCommodity == true, 8, tightRungs, 0.0)
    end
    sdef.stockDays = stockDays
    sdef.tightRungs = tightRungs
    sdef.uc24 = uc24
    sdef.pUc8 = pUc8
    sdef.pFill = pFill
    sdef.expRelists = expRelists
    sdef.burnCycles = burnCycles
    sdef.compMult = compMult
    sdef.recommend8h = recommend8h
    sdef.compTier = compTier
    return sdef
end

function H.runSellPipeline(ctx)
    local gfm = ctx.gfm
    local econKey = ctx.econKey
    local now = ctx.now
    local parsedItems = ctx.parsedItems
    local liveBank = ctx.liveBank
    local suppressed = ctx.suppressed
    local hasRealmVelocity = ctx.hasRealmVelocity
    local totalRealmItems = ctx.totalRealmItems
    local dataMode = ctx.dataMode
    local calendar = ctx.calendar
    local ahNet = ctx.ahNet or H.resolveAhNet(econKey, gfm)
    local ahCutPct = ctx.ahCutPct or floor((1.0 - ahNet) * 100.0 + 0.5)
    local vendorCaps = (gfm and gfm.FOREVER_VENDOR_CAP_G) or {}
    local flagshipByID = (gfm and gfm.FLAGSHIP_BY_ID) or {}

    local anchoredById = nil
    if dataMode ~= "live" and type(ctx.anchoredFlagships) == "table" then
        anchoredById = {}
        for i = 1, #ctx.anchoredFlagships do
            local s = ctx.anchoredFlagships[i]
            if type(s) == "table" and s.itemID then
                anchoredById[s.itemID] = s
            end
        end
    end

    local ownedList = H.collectOwnedItems(econKey, gfm)
    local ownedTotalCount = #ownedList
    local ownedSellableCount = 0
    local pricedEligibleCount = 0
    local vendorLossCount = 0
    local pricedOwned = {}

    for i = 1, ownedTotalCount do
        local item = ownedList[i]
        local id = item.itemID
        local sellableQty = item.sellable or 0
        local skip = (sellableQty <= 0)
        local cls, _, quality, itMeta = nil, nil, nil, nil
        if not skip then
            cls, _, quality, itMeta = H.resolveClassMeta(id)
            if cls == 12 or not isItemTradeable(id, itMeta) then
                skip = true
            end
        end

        if not skip then
            ownedSellableCount = ownedSellableCount + 1
            local spotC, listed, numA, rec, spotSrc = nil, 0, nil, nil, "snapshot"
            local anchoredSec = nil
            if dataMode == "live" then
                spotC, listed, numA, rec, spotSrc = H.readStrictLiveSpot(id, econKey, parsedItems, liveBank, suppressed, ctx.snapUpdatedAt)
            elseif anchoredById and anchoredById[id] then
                anchoredSec = anchoredById[id]
                local lg = H.safeNum(anchoredSec.lastPrice, nil)
                if lg and lg > 0 then
                    spotC = floor(lg * 10000.0 + 0.5)
                    listed = H.posInt(anchoredSec.listedQty or anchoredSec.minAskQty) or max(5, floor((H.safeNum(anchoredSec.baseVol, 100) or 100) * 0.25 + 0.5))
                end
            end

            if spotC and spotC > 0 and listed and listed >= 1 then
                -- Patch B3: Shield Sell spot via EvalDepthBodyFloor BEFORE vendorLossCount & dustMinG gates
                local safeSpotC, wickSkipQ, wickShielded, isThinUpWick, sellDepth =
                    H.resolveSafeSellSpot(id, econKey, spotC, listed, numA, rec, spotSrc, suppressed)
                local spotG = safeSpotC / 10000.0
                if spotG > 0 and spotG <= 25000.0 then
                    local estDailySold, velSource, velRec
                    if anchoredSec then
                        estDailySold = max(1, floor((H.safeNum(anchoredSec.baseVol, 80) or 80) * 0.12))
                        velSource = "anchored"
                    else
                        estDailySold, velSource, velRec = H.readVelocity(id, econKey, listed, hasRealmVelocity, suppressed, ctx)
                    end
                    local netUnitG = spotG * ahNet
                    local netStackG = netUnitG * sellableQty

                    local passesDemand = false
                    if totalRealmItems >= 60 then
                        if estDailySold >= 1.0 or (netStackG >= 25.0 and estDailySold >= 0.15) then
                            passesDemand = true
                        end
                    else
                        if estDailySold >= 0.15 or listed >= 1 then
                            passesDemand = true
                        end
                    end

                    if passesDemand then
                        local vendorSellG = H.resolveVendorSellG(id, gfm)
                        if vendorSellG > 0 and netUnitG <= vendorSellG then
                            vendorLossCount = vendorLossCount + 1
                        else
                            pricedEligibleCount = pricedEligibleCount + 1
                            pricedOwned[#pricedOwned + 1] = {
                                item = item,
                                id = id,
                                cls = cls,
                                sellableQty = sellableQty,
                                quality = quality,
                                spotC = safeSpotC,
                                rawSpotC = spotC,
                                spotG = spotG,
                                listed = listed,
                                numA = numA,
                                rec = rec,
                                sellDepth = sellDepth,
                                wickSkipQ = wickSkipQ,
                                wickShielded = wickShielded,
                                isThinUpWick = isThinUpWick,
                                anchoredSec = anchoredSec,
                                estDailySold = estDailySold,
                                velSource = velSource,
                                velObsHours = (type(velRec) == "table") and H.safeNum(velRec.obsHours or velRec.spanHours, nil) or nil,
                                velIsNew = (type(velRec) == "table" and velRec.isNewItem == true),
                                isCommodity = (type(velRec) == "table" and velRec.isCommodity == true),
                                netUnitG = netUnitG,
                                netStackG = netStackG,
                                grossStackG = spotG * sellableQty,
                                vendorSellG = vendorSellG,
                            }
                        end
                    end
                end
            end
        end
    end

    local dustMinG = (pricedEligibleCount < 20) and 0.10 or 0.50

    -- Only initialize StockPortfolioModel store when >= 1 sellable priced item exists.
    -- Scoring uses O(1) manualGAK + Store.Basis only; never trigger synchronous all-time ledger recomputes here.
    local spm = nil
    local spStore = nil
    local spEcon = econKey
    if #pricedOwned >= 1 and type(ns.StockPortfolioModel) == "table" then
        spm = ns.StockPortfolioModel
        if type(spm.GetStore) == "function" then
            local okSt, st, resolvedE = pcall(spm.GetStore, econKey)
            if okSt and type(st) == "table" then
                spStore = st
                if type(resolvedE) == "string" and resolvedE ~= "" then
                    spEcon = resolvedE
                end
            end
        end
    end

    local sellCandidates = {}
    local heldSellCount = 0
    local heldCat, heldCraft, heldLoss, heldWeak = 0, 0, 0, 0

    for i = 1, #pricedOwned do
        local p = pricedOwned[i]
        if p.netStackG >= dustMinG then
            local id = p.id
            local item = p.item
            local spotG = p.spotG
            local netUnitG = p.netUnitG
            local netStackG = p.netStackG
            local sellableQty = p.sellableQty

            -- Resolve O(1) verified GAK cost basis (manualGAK + Store.Basis only during scoring)
            local trackedEntry = nil
            if spStore and type(spStore.tracked) == "table" then
                trackedEntry = spStore.tracked[id] or spStore.tracked[tostring(id)]
            end
            local gakC, gakSource = nil, "none"
            if spm and type(spm.ResolveGAK) == "function" then
                local okG, gC, gSrc = pcall(spm.ResolveGAK, id, econKey, trackedEntry, nil)
                if okG then
                    gakC = H.safeNum(gC, nil)
                    gakSource = type(gSrc) == "string" and gSrc or "none"
                end
            end

            local gakG, breakEvenSellG, netProfitUnitG, netProfitTotalG, netProfitPct, isFreeManual =
                H.computeGakMetrics(gakC, gakSource, netUnitG, netStackG, sellableQty, ahNet, spm, econKey)

            -- 7D / 30D reference & range (Sell pipeline skips 30D 1.30x anti-spike cap)
            local mkt7dC, hist30dC, lo7C, hi7C, h7Count
            if p.anchoredSec then
                local m7 = H.safeNum(p.anchoredSec.marketAvg7d, nil)
                local h30 = H.safeNum(p.anchoredSec.histAvg30d, nil)
                mkt7dC = (m7 and m7 > 0) and floor(m7 * 10000.0 + 0.5) or p.spotC
                hist30dC = (h30 and h30 > 0) and floor(h30 * 10000.0 + 0.5) or nil
                lo7C, hi7C, h7Count = nil, nil, 0
            else
                mkt7dC, hist30dC, lo7C, hi7C, h7Count = H.calcRef7d(id, econKey, p.rec, p.spotC, suppressed, false, nil)
            end
            local mkt7dG = (mkt7dC and mkt7dC > 0) and (mkt7dC / 10000.0) or nil
            local hist30dG = (hist30dC and hist30dC > 0) and (hist30dC / 10000.0) or nil
            local rangePct7d = nil
            if h7Count >= 2 and lo7C and hi7C and hi7C > lo7C then
                rangePct7d = H.roundClean(H.clamp(((p.spotC - lo7C) / (hi7C - lo7C)) * 100.0, 0.0, 100.0), 1)
            end
            local vs7dPct = (mkt7dG and mkt7dG > 0) and H.roundClean(((spotG - mkt7dG) / mkt7dG) * 100.0, 2) or nil
            local effVs7d = vs7dPct or 0.0
            local vs30dPct = (hist30dG and hist30dG > 0) and H.roundClean(((spotG - hist30dG) / hist30dG) * 100.0, 2) or nil

            local name = H.resolveItemName(id, item.name, gfm)
            local icon = H.resolveItemIcon(id, gfm)
            local sector = (gfm and type(gfm.inferSectorForItem) == "function" and gfm.inferSectorForItem(id)) or "Consumables"
            local flagSpec = flagshipByID[id]
            local sym = (flagSpec and flagSpec.sym)
                or (gfm and type(gfm.makeSyntheticTicker) == "function" and gfm.makeSyntheticTicker(name, id))
                or tostring(id)
            local vendorCapG = vendorCaps[id]

            local craft = H.readSellCraftCached(id, spotG, econKey, suppressed, liveBank, gfm)
            local craftIsCooldown = (craft ~= nil and craft.isCooldown == true)
            local craftCostG = (craft and not craftIsCooldown and H.safeNum(craft.costG, 0)) or 0
            local craftArbPct = (craft and not craftIsCooldown and H.safeNum(craft.roiPct, nil)) or nil
            local suppressCraftFloor = H.shouldSuppressCraftFloor(p.cls, name, spotG, craftCostG)

            local sellHasRec = (type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT[id] ~= nil)
            local scd = (sellHasRec and not craftIsCooldown)
                and H.evalCraftDefense(H._buyCd, id, floor(spotG * 10000.0 + 0.5), econKey, nil, ahCut, nil, floor((p.vendorSellG or 0) * 10000.0 + 0.5), false)
                or nil
            local secLite = {
                itemID = id,
                sym = sym,
                name = name,
                sector = sector,
                ahNet = ahNet,
                rawMinAskPx = spotG,
                minAskPx = spotG,
                lastPrice = spotG,
                marketAvg7d = mkt7dG or spotG,
                histAvg30d = hist30dG,
                vsMarketPct = effVs7d,
                listedQty = p.listed,
                hasLivePrice = (dataMode == "live"),
                vendorSellG = p.vendorSellG,
                vendorCapG = vendorCapG,
                craftIsLive = (craft ~= nil and not craftIsCooldown and not suppressCraftFloor),
                craftIsCooldown = craftIsCooldown,
                craftCostG = (not suppressCraftFloor) and craftCostG or 0,
                craftNetProfitG = (craft and not craftIsCooldown) and craft.netProfitG or nil,
                craftArbPct = craftArbPct,
                _craftDefenseResolved = true,
                _craftDefenseEcon = econKey,
                isCrafted = craftIsCooldown or (scd ~= nil and scd.isCrafted == true),
                craftMoatTier = craftIsCooldown and 3 or (scd and scd.moatTier or nil),
                craftMoatMask = craftIsCooldown and 512 or (scd and scd.moatMask or 0),
                craftMoatLabel = craftIsCooldown and "M3 CAP" or (scd and scd.moatLabel or nil),
                craftIsLevelingRisk = (not craftIsCooldown) and (scd ~= nil and scd.isLvl == true) or false,
                normCraftCostG = (not craftIsCooldown) and (scd and scd.normCraftG) or nil,
                craftElasticCeilG = (not craftIsCooldown) and (scd and scd.elasticCeilG) or nil,
                craftHasHighWick = (scd ~= nil and scd.hasHighWick == true),
                craftHasLowWick = (scd ~= nil and scd.hasLowWick == true),
                craftHasThinMajor = (scd ~= nil and scd.hasThinMajor == true),
                craftHasCrashReagent = (scd ~= nil and scd.hasCrashReagent == true),
                craftSingleRec = scd and scd.singleRec or nil,
            }

            local guard = (gfm and type(gfm.buildEconomicGuard) == "function") and gfm.buildEconomicGuard(secLite, nil, econKey)
                or { flags = {}, atVendorFloor = false }
            local cat = (gfm and type(gfm.matchCalendarCatalyst) == "function") and gfm.matchCalendarCatalyst(secLite, calendar)
                or { catalystBias = "NONE", matchKind = "NONE", isLive = false }

            -- 0. O(1) Hold-Age & Reconciled Bearish News Sentiment (D1 + explicit direct-item exemption)
            local hasVerifiedCost = (gakSource == "manual" or gakSource == "ledger")
            local holdAgeH = H.resolveSellHoldAgeH(id, econKey, now)
            local isAgeWarn72 = (holdAgeH ~= nil and holdAgeH >= 72.0)
            local isTimeExit144 = (holdAgeH ~= nil and holdAgeH >= 144.0)
            local sentSign, sentWNeg, isBearDump, dumpKind = H.resolveSellSentiment(id, econKey, now)

            -- 1. strengthScore (-18..+37): remove -5..0% dead zone & guard tight-range rangePct7d (hi7 > 1.08*lo7)
            local strengthScore = 0.0
            if effVs7d > 0 then
                strengthScore = strengthScore + H.clamp(effVs7d * 0.85, 0.0, 26.0)
            elseif effVs7d < 0 then
                strengthScore = strengthScore + H.clamp(effVs7d * 0.85, -18.0, 0.0)
            end
            if vs30dPct ~= nil and vs30dPct > 0 then
                strengthScore = strengthScore + H.clamp(vs30dPct * 0.25, 0.0, 6.0)
            end
            if rangePct7d ~= nil and lo7C and hi7C and hi7C > (lo7C * 1.08) then
                if rangePct7d >= 75.0 and effVs7d > 0 then
                    strengthScore = strengthScore + 5.0
                elseif rangePct7d <= 20.0 and effVs7d <= -4.0 then
                    strengthScore = strengthScore - 5.0
                end
            end

            -- 2. ceilingScore (0..22)
            local isAtCap = (guard.vendorCapG ~= nil and guard.capHeadroomNetPct ~= nil and guard.capHeadroomNetPct <= 0)
            local isNearCap = (not isAtCap) and (guard.vendorCapG ~= nil and type(guard.primary) == "string" and guard.primary:find("NEAR", 1, true) ~= nil)
            local ceilingScore = 0.0
            if isAtCap then
                ceilingScore = 22.0
            elseif isNearCap then
                ceilingScore = 16.0
            elseif guard.belowCraftPct == nil and effVs7d >= 15.0 then
                ceilingScore = 10.0
            end
            if craftArbPct ~= nil and craftArbPct >= 20.0 then
                ceilingScore = min(22.0, ceilingScore + 6.0)
            end

            -- 3. liquidityStakeScore (0..10 -- de-inflated from 0..18 to eliminate flat/dipped fake GOOD)
            local demSup = p.estDailySold / max(1, p.listed)
            local liquidityStakeScore = H.clamp(demSup * 2.5, 0.0, 6.0)
                + H.clamp(log10(1.0 + max(0.0, netStackG)) * 1.5, 0.0, 4.0)

            -- 4. catalystScore (-28..+18) + FIXED craftFloorHold (effVs7d <= -3.0)
            local catalystScore = 0.0
            local catalystHold = false
            local craftFloorHold = false
            local isDirectOrFlagshipCons = (cat and cat.matchKind == "DIRECT")
                or (flagSpec ~= nil and flagSpec.sector == "Consumables")
            if (not isAtCap) and (not isBearDump) and cat and cat.catalystBias ~= "NONE" then
                if cat.isLive == true then
                    catalystScore = 18.0
                elseif isDirectOrFlagshipCons and effVs7d >= 10.0 then
                    catalystScore = 10.0
                elseif isDirectOrFlagshipCons and (not isAgeWarn72)
                    and (effVs7d <= -3.0 or ((not guard.craftHasHighWick) and (not guard.craftHasThinMajor) and guard.belowCraftPct ~= nil and effVs7d <= 0.0)) then
                    catalystHold = true
                    catalystScore = -28.0
                elseif cat.matchKind == "SECTOR" and effVs7d <= -3.0 then
                    catalystScore = -6.0
                end
            end
            local sellBelowCraftPct = guard.belowCraftPct
            if sellBelowCraftPct == nil and (not craftIsCooldown) and (not suppressCraftFloor)
                and (not guard.craftHasHighWick) and (not guard.craftHasThinMajor) and (not guard.craftHasCrashReagent)
                and guard.rawBelowCraftPct ~= nil and guard.rawBelowCraftPct <= -5.0 then
                sellBelowCraftPct = guard.rawBelowCraftPct
            end
            if (not isAtCap) and (not isBearDump) and (not catalystHold) and (not isAgeWarn72)
                and not (cat and cat.isLive == true)
                and (not guard.craftHasHighWick) and (not guard.craftHasThinMajor) and (not guard.craftHasCrashReagent)
                and sellBelowCraftPct ~= nil and sellBelowCraftPct <= -5.0 and effVs7d <= -3.0 then
                craftFloorHold = true
                catalystScore = max(-28.0, catalystScore - 18.0)
            end

            -- 5. gakMod (-6..+10) + hold-age boost (10.0 @ >=72h, 12.0 @ >=144h)
            local gakMod = 0.0
            if hasVerifiedCost then
                if netProfitPct ~= nil and netProfitPct >= 5.0 then
                    gakMod = H.clamp(netProfitPct * 0.16, 1.5, 10.0)
                elseif netProfitPct ~= nil and netProfitPct < 0 and (not isAtCap) and (not isBearDump) and (not isAgeWarn72) and effVs7d < 5.0 then
                    gakMod = -6.0
                end
            end
            local ageMod = isTimeExit144 and 12.0 or (isAgeWarn72 and 10.0 or 0.0)
            local sdef = H.evalSellCompetition(SCRATCH.sellDef, id, econKey, p.spotC, p.listed, p.numA, p.estDailySold, p.sellDepth, p.isCommodity, suppressed)
            local isUnderwaterHold = (not isAtCap) and (not isBearDump) and (not isTimeExit144) and (not isAgeWarn72)
                and hasVerifiedCost and (netProfitPct ~= nil) and (netProfitPct < 0) and (effVs7d < 8.0)
            local compMod = (sdef.compTier == "WAR" and effVs7d >= 2.0 and (not isUnderwaterHold)) and 4.0 or 0.0

            -- Base lowered 28.0 -> 22.0 (uncosted flat max = 22 + 10 = 32 < 38 -> zero fake GOOD)
            local score = H.clamp(
                H.roundClean(22.0 + strengthScore + ceilingScore + liquidityStakeScore + catalystScore + gakMod + ageMod + compMod, 1),
                0.0, 100.0)
            if isBearDump then
                score = max(score, (dumpKind == "direct") and 98.0 or 94.0)
            elseif isTimeExit144 then
                score = max(score, 90.0)
            end

            -- Strict Actionable Filter (DUMP (-1), AT NPC CAP, and TIME EXIT NEVER held; holds capped <72h)
            if (not (isBearDump or isAtCap or isTimeExit144))
                and (catalystHold or craftFloorHold or isUnderwaterHold or score < 38.0) then
                heldSellCount = heldSellCount + 1
                if catalystHold then heldCat = heldCat + 1
                elseif isUnderwaterHold then heldLoss = heldLoss + 1
                elseif craftFloorHold then heldCraft = heldCraft + 1
                else heldWeak = heldWeak + 1 end
            else
                local winText, winTone, winRank, dumpPriceG
                if isBearDump then
                    winText = (dumpKind == "direct") and "DUMP (-1)" or "EXIT (~-)"
                    winTone = "bear_dump"
                    winRank = 5
                    dumpPriceG = H.roundPrice(spotG * 0.98)
                elseif isAtCap then
                    winText = "AT NPC CAP"
                    winTone = "at_cap"
                    winRank = 4
                elseif isTimeExit144 then
                    winText = "TIME EXIT"
                    winTone = "time_exit"
                    winRank = 4
                    dumpPriceG = H.roundPrice(spotG * 0.98)
                elseif score >= 72.0 then
                    winText = "PRIME SELL"
                    winTone = "prime"
                    winRank = 3
                elseif score >= 54.0 then
                    winText = "SELL NOW"
                    winTone = "sell"
                    winRank = 2
                else
                    winText = "GOOD"
                    winTone = "good"
                    winRank = 1
                end

                local row = {
                    rank = 0,
                    itemID = id,
                    sym = sym,
                    name = name,
                    icon = icon,
                    sector = sector,
                    quality = p.quality,
                    ahNet = ahNet,
                    ahCutPct = ahCutPct,
                    score = score,
                    qty = sellableQty,
                    sellableQty = sellableQty,
                    readyBags = item.readyBags or 0,
                    readyBank = item.readyBank or 0,
                    readyQty = item.readyQty or 0,
                    bags = item.bags or 0,
                    bank = item.bank or 0,
                    mail = item.mail or 0,
                    inTransit = item.inTransit or 0,
                    ah = item.ah or 0,
                    boundBags = item.boundBags or 0,
                    boundBank = item.boundBank or 0,
                    spotG = H.roundPrice(spotG),
                    safeSpotG = H.roundPrice(spotG),
                    rawSpotG = H.roundClean(spotG, 4),
                    rawAsk1G = H.roundPrice((p.rawSpotC or p.spotC or 0) / 10000.0),
                    wickShieldActive = (p.wickShielded == true),
                    wickSkippedQty = p.wickSkipQ or 0,
                    isThinUpWick = (p.isThinUpWick == true),
                    spotPegPriceG = H.roundPrice(spotG * 0.99),
                    stopExitPriceG = H.roundPrice(spotG * 0.95),
                    numAuctions = p.numA,
                    compTier = sdef.compTier or "LOW",
                    pUc8 = H.roundClean(sdef.pUc8 or 0.0, 3),
                    pFill = H.roundClean(sdef.pFill or 0.0, 3),
                    daysOfSupply = H.roundClean(sdef.stockDays or 0.0, 2),
                    tightRungs = sdef.tightRungs or 0,
                    recommend8h = (sdef.recommend8h == true),
                    netUnitG = H.roundPrice(netUnitG),
                    netStackG = H.roundClean(netStackG, 2),
                    netValG = H.roundClean(netStackG, 2),
                    grossStackG = H.roundClean(p.grossStackG, 2),
                    mkt7dG = mkt7dG and H.roundPrice(mkt7dG) or nil,
                    hist30dG = hist30dG and H.roundPrice(hist30dG) or nil,
                    rangePct7d = rangePct7d,
                    vs7dPct = vs7dPct,
                    vs30dPct = vs30dPct,
                    listed = p.listed,
                    estDailySold = H.roundClean(p.estDailySold, 2),
                    velSource = p.velSource,
                    velObsHours = p.velObsHours,
                    velIsNew = p.velIsNew,
                    demSup = H.roundClean(demSup, 2),
                    gakG = (gakG ~= nil) and ((gakG == 0) and 0.0 or H.roundPrice(gakG)) or nil,
                    gakSource = gakSource,
                    isFreeManual = isFreeManual,
                    breakEvenSellG = (breakEvenSellG ~= nil) and ((breakEvenSellG == 0) and 0.0 or H.roundPrice(breakEvenSellG)) or nil,
                    netProfitUnitG = (netProfitUnitG ~= nil) and H.roundClean(netProfitUnitG, 4) or nil,
                    netProfitTotalG = (netProfitTotalG ~= nil) and H.roundClean(netProfitTotalG, 2) or nil,
                    netProfitPct = netProfitPct,
                    vendorSellG = p.vendorSellG,
                    vendorCapG = vendorCapG,
                    isAtCap = isAtCap,
                    craftCostG = (craftCostG > 0) and H.roundPrice(craftCostG) or nil,
                    craftArbPct = (craftArbPct ~= nil) and H.roundClean(craftArbPct, 1) or nil,
                    belowCraftPct = guard.belowCraftPct,
                    catalystBias = (cat and cat.catalystBias) or "NONE",
                    catalystEventId = cat and cat.eventId or nil,
                    catalystTitle = cat and cat.eventTitle or nil,
                    catalystCountdown = cat and (cat.countdown or cat.shortCountdown) or nil,
                    catalystIsLive = (cat ~= nil and cat.isLive == true),
                    catalystMatchKind = (cat and cat.matchKind) or "NONE",
                    winText = winText,
                    winTone = winTone,
                    winRank = winRank,
                    isBearDump = isBearDump,
                    dumpKind = dumpKind,
                    dumpPriceG = dumpPriceG,
                    sentimentSign = sentSign,
                    sentimentWNeg = H.roundClean(sentWNeg, 2),
                    holdAgeH = holdAgeH and H.roundClean(holdAgeH, 1) or nil,
                    isAgeWarn72 = isAgeWarn72,
                    isTimeExit144 = isTimeExit144,
                    scoreBreakdown = {
                        base = 22.0,
                        strength = H.roundClean(strengthScore, 1),
                        ceiling = H.roundClean(ceilingScore, 1),
                        liquidityStake = H.roundClean(liquidityStakeScore, 1),
                        catalyst = H.roundClean(catalystScore, 1),
                        gakMod = H.roundClean(gakMod, 1),
                        ageMod = H.roundClean(ageMod, 1),
                    },
                }
                sellCandidates[#sellCandidates + 1] = row
            end
        end
    end

    tsort(sellCandidates, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.netStackG ~= b.netStackG then return a.netStackG > b.netStackG end
        return a.itemID < b.itemID
    end)

    local sellRows = {}
    local totalSellNetG = 0.0
    local limit = min(20, #sellCandidates)
    local needFallbackGak = false
    for i = 1, limit do
        local r = sellCandidates[i]
        r.rank = i
        sellRows[i] = r
        totalSellNetG = totalSellNetG + (r.netStackG or 0)
        if r.gakSource == "none" then
            needFallbackGak = true
        end
    end

    -- Lazily hydrate optional smart_avg/avg_buy display fields on surviving <= 20 rows from warm cache only
    if needFallbackGak and spm and type(spm.ResolveGAK) == "function" then
        local warmStats = H.readWarmItemStatsCache(spm, spEcon)
        if warmStats then
            for i = 1, limit do
                local r = sellRows[i]
                if r.gakSource == "none" and warmStats[r.itemID] ~= nil then
                    local okG, gC, gSrc = pcall(spm.ResolveGAK, r.itemID, econKey, nil, warmStats)
                    local gakC = okG and H.safeNum(gC, nil) or nil
                    local gakSource = (okG and type(gSrc) == "string") and gSrc or "none"
                    if gakC and gakC > 0 and (gakSource == "smart_avg" or gakSource == "avg_buy") then
                        local rawNetUnitG = (r.rawSpotG or r.spotG or 0) * ahNet
                        local qtyN = r.sellableQty or r.qty or 0
                        local gakG, breakEvenSellG, netProfitUnitG, netProfitTotalG, netProfitPct =
                            H.computeGakMetrics(gakC, gakSource, rawNetUnitG, rawNetUnitG * qtyN, qtyN, ahNet, spm, econKey)
                        r.gakG = (gakG ~= nil) and H.roundPrice(gakG) or nil
                        r.gakSource = gakSource
                        r.breakEvenSellG = (breakEvenSellG ~= nil) and H.roundPrice(breakEvenSellG) or nil
                        r.netProfitUnitG = (netProfitUnitG ~= nil) and H.roundClean(netProfitUnitG, 4) or nil
                        r.netProfitTotalG = (netProfitTotalG ~= nil) and H.roundClean(netProfitTotalG, 2) or nil
                        r.netProfitPct = netProfitPct
                    end
                end
            end
        end
    end

    for i = 1, limit do
        H.attachRowSentiment(sellRows[i], sellRows[i].itemID, gfm)
        sellRows[i].tipLines = H.buildSellTipLines(sellRows[i])
    end

    local heldReasonSummary = nil
    if heldSellCount > 0 then
        local reasons = {}
        if heldCat > 0 then reasons[#reasons + 1] = "event dip" end
        if heldLoss > 0 then reasons[#reasons + 1] = "below cost" end
        if heldCraft > 0 then reasons[#reasons + 1] = "below craft cost" end
        if heldWeak > 0 then reasons[#reasons + 1] = "soft price" end
        local noun = (heldSellCount == 1) and "item" or "items"
        if #reasons > 0 then
            heldReasonSummary = format("%d owned %s held (%s)", heldSellCount, noun, tconcat(reasons, " / "))
        else
            heldReasonSummary = format("%d owned %s held", heldSellCount, noun)
        end
    end

    return sellRows, {
        ownedTotalCount = ownedTotalCount,
        ownedSellableCount = ownedSellableCount,
        pricedEligibleCount = pricedEligibleCount,
        vendorLossCount = vendorLossCount,
        heldSellCount = heldSellCount,
        heldReasonSummary = heldReasonSummary,
        totalSellNetG = H.roundClean(totalSellNetG, 2),
    }
end

---------------------------------------------------------------------------------------------------
-- 6. Public Entry Point & Cache Management
---------------------------------------------------------------------------------------------------
function M.Invalidate()
    for k in pairs(CACHE_SLOTS) do CACHE_SLOTS[k] = nil end
    SELL_CACHE.key = nil
    SELL_CACHE.sellRows = nil
    SELL_CACHE.sellMeta = nil
    H._cdMemo = {}
    H._cdMemoSig = nil
    H._r4CacheEpoch = (H._r4CacheEpoch or 0) + 1
    if type(H.SENT_STATE) == "table" then
        H.SENT_STATE.propKey = nil
    end
end
M.InvalidateCache = M.Invalidate

function H.resolveUIPriceBank(econKey)
    local appObj = ns.app
    if type(appObj) ~= "table" or H.isSecret(appObj) then return nil end
    local activeEcon = nil
    if type(ns.CurrentEconomyInfo) == "function" then
        local okE, info = pcall(ns.CurrentEconomyInfo)
        if okE and type(info) == "table" and not H.isSecret(info)
            and type(info.effectiveKey) == "string" and info.effectiveKey ~= "" then
            activeEcon = info.effectiveKey
        end
    end
    if activeEcon and type(econKey) == "string" and econKey ~= ""
        and activeEcon ~= econKey and activeEcon:lower() ~= econKey:lower() then
        return nil
    end
    if type(appObj.getUIPriceBank) == "function" then
        local okB, bank = pcall(appObj.getUIPriceBank)
        if okB and type(bank) == "table" and not H.isSecret(bank) then
            return bank
        end
    end
    if type(appObj.uiPriceBank) == "table" and not H.isSecret(appObj.uiPriceBank) then
        return appObj.uiPriceBank
    end
    return nil
end

function H.buildTop20SnapshotBody(gfm, econKey, now, hasNowOverride, suppressed, parsedItems, liveBank, snapMeta, snapUpdatedAt, cacheKey, provenOnly, includeBoE, maxPosG, baseKey, force, includeLiveDip, bankrollG, recipeScope)
    local velocityCount = (snapMeta and H.safeNum(snapMeta.velocityCount, 0)) or 0
    local hasRealmVelocity = (velocityCount > 0)
    local velocityTruncated = (snapMeta ~= nil and snapMeta.velocityTruncated == true)
    local localHistBank = nil
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    local ahHist = db and type(db.ahHistory) == "table" and not H.isSecret(db.ahHistory) and db.ahHistory or nil
    if ahHist and econKey then
        local hb = ahHist[econKey]
        if type(hb) == "table" and not H.isSecret(hb) then
            localHistBank = hb
        elseif type(econKey) == "string" then
            local want = econKey:lower()
            for k, v in pairs(ahHist) do
                if type(k) == "string" and not H.isSecret(k) and k:lower() == want
                    and type(v) == "table" and not H.isSecret(v) then
                    localHistBank = v
                    break
                end
            end
        end
    end
    local hasLocalHistory = (localHistBank ~= nil and next(localHistBank) ~= nil)
    local velFn = (not suppressed) and H.resolveVelocityReader() or nil

    local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource()) or "auto"
    local useParsed = (priceMode ~= "live_ah") and (type(parsedItems) == "table") and (next(parsedItems) ~= nil)
    local useLiveBank = (priceMode ~= "snapshot") and (type(liveBank) == "table") and (next(liveBank) ~= nil)

    local totalRealmItems = 0
    local dataMode = "anchored"
    local anchoredFlagships = nil
    local liveScanAtCnt = (type(liveBank) == "table" and H.safeNum(liveBank._scannedAt, 0)) or 0
    local rc = H.REALM_COUNT_CACHE
    if rc.parsedItems == parsedItems and rc.liveBank == liveBank and rc.priceMode == priceMode
        and rc.snapUpdatedAt == snapUpdatedAt and rc.liveScanAt == liveScanAtCnt
        and rc.epoch == H._r4CacheEpoch and rc.count ~= nil then
        totalRealmItems = rc.count
    else
        local seenCount = SCRATCH.seenCount
        for k in pairs(seenCount) do seenCount[k] = nil end
        if useParsed then
            for k in pairs(parsedItems) do
                local id = (type(k) == "number" and k > 0 and k == floor(k)) and k or H.posInt(k)
                if id and not seenCount[id] then
                    seenCount[id] = true
                    totalRealmItems = totalRealmItems + 1
                end
            end
        end
        if useLiveBank then
            for k, v in pairs(liveBank) do
                local id = (type(k) == "number" and k > 0 and k == floor(k)) and k or H.posInt(k)
                if id and not seenCount[id] then
                    if not (type(v) == "table" and not H.isSecret(v) and v.absent == true) then
                        seenCount[id] = true
                        totalRealmItems = totalRealmItems + 1
                    end
                end
            end
        end
        rc.parsedItems = parsedItems
        rc.liveBank = liveBank
        rc.priceMode = priceMode
        rc.snapUpdatedAt = snapUpdatedAt
        rc.liveScanAt = liveScanAtCnt
        rc.epoch = H._r4CacheEpoch
        rc.count = totalRealmItems
    end
    if totalRealmItems > 0 then
        dataMode = "live"
    end
    if dataMode == "anchored" then
        if ns.GoblinFinanceModel and type(ns.GoblinFinanceModel.GetFlagships) == "function" then
            local okF, list = pcall(ns.GoblinFinanceModel.GetFlagships, { econKey = econKey, now = now })
            if okF and type(list) == "table" then
                anchoredFlagships = list
                totalRealmItems = #list
            end
        end
    end

    local calendar = {}
    if gfm and type(gfm.buildRaidCalendar) == "function" then
        local okC, cal = pcall(gfm.buildRaidCalendar, now, hasNowOverride)
        if okC and type(cal) == "table" then calendar = cal end
    end
    local activeSectors, activeSyms, activeCatalystLabel = H.buildActiveCalendarHints(calendar)

    local ahNet = H.resolveAhNet(econKey, gfm)
    local ahCut = 1.0 - ahNet
    local ahCutPct = floor(ahCut * 100.0 + 0.5)
    local isNeutral = H.isNeutralEcon(econKey, ahNet, gfm)
    local ctx = {
        gfm = gfm,
        econKey = econKey,
        ahNet = ahNet,
        ahCut = ahCut,
        ahCutPct = ahCutPct,
        isNeutral = isNeutral,
        now = now,
        parsedItems = parsedItems,
        liveBank = liveBank,
        snapUpdatedAt = snapUpdatedAt,
        suppressed = suppressed,
        hasRealmVelocity = hasRealmVelocity,
        velocityTruncated = velocityTruncated,
        hasLocalHistory = hasLocalHistory,
        localHistBank = localHistBank,
        velFn = velFn,
        totalRealmItems = totalRealmItems,
        dataMode = dataMode,
        anchoredFlagships = anchoredFlagships,
        calendar = calendar,
        activeSectors = activeSectors,
        activeSyms = activeSyms,
        provenOnly = (provenOnly == true),
        includeBoE = (includeBoE == true),
        includeLiveDip = (includeLiveDip == true),
        maxPosG = maxPosG,
        bankrollG = bankrollG,
        recipeScope = H.normalizeRecipeScope(recipeScope),
    }

    local buyRows, buyMeta = H.runBuyPipeline(ctx)
    local sellRows, sellMeta
    if (not force) and baseKey ~= nil and SELL_CACHE.key == baseKey and SELL_CACHE.sellRows ~= nil and SELL_CACHE.sellMeta ~= nil then
        sellRows, sellMeta = SELL_CACHE.sellRows, SELL_CACHE.sellMeta
    else
        sellRows, sellMeta = H.runSellPipeline(ctx)
        if baseKey ~= nil then
            SELL_CACHE.key = baseKey
            SELL_CACHE.sellRows = sellRows
            SELL_CACHE.sellMeta = sellMeta
        end
    end
    local realm = H.resolveRealmName(gfm)
    local effSnapAt = (priceMode ~= "live_ah") and (snapUpdatedAt or 0) or 0
    local liveScanAt = (priceMode ~= "snapshot" and type(liveBank) == "table" and H.safeNum(liveBank._scannedAt, 0)) or 0
    local effUpdatedAt = max(effSnapAt, liveScanAt)

    local snapshot = {
        viewKey = "top20",
        econKey = econKey,
        realm = realm,
        now = now,
        dataMode = dataMode,
        snapUpdatedAt = effUpdatedAt,
        buyRows = buyRows,
        sellRows = sellRows,
        meta = {
            econKey = econKey,
            realm = realm,
            ahNet = ahNet,
            ahCut = ahCut,
            ahCutPct = ahCutPct,
            isNeutral = isNeutral,
            dataMode = dataMode,
            snapUpdatedAt = effUpdatedAt,
            totalScanned = buyMeta.totalScanned,
            totalRealmItems = totalRealmItems,
            stage1Survivors = buyMeta.stage1Survivors,
            stage2Evaluated = buyMeta.stage2Evaluated,
            buyCandidateCount = buyMeta.buyCandidateCount,
            buyCount = #buyRows,
            ownedTotalCount = sellMeta.ownedTotalCount,
            ownedSellableCount = sellMeta.ownedSellableCount,
            pricedEligibleCount = sellMeta.pricedEligibleCount,
            vendorLossCount = sellMeta.vendorLossCount,
            heldSellCount = sellMeta.heldSellCount,
            heldReasonSummary = sellMeta.heldReasonSummary,
            sellCount = #sellRows,
            totalSellNetG = sellMeta.totalSellNetG,
            hasRealmVelocity = hasRealmVelocity,
            velocityCount = velocityCount,
            provenOnly = (provenOnly == true),
            includeBoE = (includeBoE == true),
            includeLiveDip = (includeLiveDip == true),
            recipeScope = buyMeta.recipeScope or H.normalizeRecipeScope(recipeScope),
            sentimentBlockedCount = buyMeta.sentimentBlockedCount or 0,
            sentimentRev = H.SENT_STATE.rev,
            activeCatalyst = activeCatalystLabel,
            calendar = calendar,
        },
    }

    local effScope = H.normalizeRecipeScope(recipeScope)
    local scopeOff = (effScope == "known") and 1 or ((effScope == "myprofs") and 2 or 0)
    local slotId = (provenOnly and 2 or 0) + (includeBoE and 1 or 0) + (includeLiveDip and 4 or 0) + scopeOff * 8
    local slot = CACHE_SLOTS[slotId]
    if not slot then
        slot = {}
        CACHE_SLOTS[slotId] = slot
    end
    slot.key = cacheKey
    slot.snapshot = snapshot
    return snapshot
end

function M.BuildTop20Snapshot(opts)
    opts = type(opts) == "table" and opts or {}
    local gfm = H.gfm()
    local econKey = H.resolveEconKey(opts.econKey or opts.econ or opts.economy, gfm)
    local hasNowOverride = (opts.now ~= nil)
    local now = H.nowSec(opts.now, gfm)
    local suppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)

    -- Hydrate parsed snapshot lazily once if available and not suppressed
    if (not suppressed) and type(ns.QueryLocalSnapshot) == "function" and econKey then
        local existingParsed = type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed) and ns.snapshotParsed[econKey] or nil
        if not existingParsed then
            pcall(ns.QueryLocalSnapshot, 13468, econKey)
            if type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed) and ns.snapshotParsed[econKey] == nil then
                econKey = H.canonicalizeEconKey(econKey) or econKey
            end
        end
    end

    local parsed = (not suppressed and type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed) and econKey)
        and ns.snapshotParsed[econKey] or nil
    local parsedItems = (type(parsed) == "table" and type(parsed.items) == "table") and parsed.items or nil
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    local ahPrices = db and type(db.ahPrices) == "table" and not H.isSecret(db.ahPrices) and db.ahPrices or nil
    local liveBank = (ahPrices and econKey and type(ahPrices[econKey]) == "table" and not H.isSecret(ahPrices[econKey]))
        and ahPrices[econKey] or nil

    local snapMeta = nil
    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetSnapshotMeta) == "function" then
        local okM, sm = pcall(ns.Pricing.GetSnapshotMeta, econKey, true)
        if okM and type(sm) == "table" then snapMeta = sm end
    end
    local snapUpdatedAt = (snapMeta and H.safeNum(snapMeta.updatedAt, 0))
        or (parsed and type(parsed.meta) == "table" and H.safeNum(parsed.meta.updatedAt, 0))
        or 0

    local provenOnly = (opts.provenOnly == true)
    local includeBoE = (opts.includeBoE == true)
    local includeLiveDip = (opts.includeLiveDip == true)
    local recipeScope = H.normalizeRecipeScope(opts.recipeScope)
    local bankrollG = H.safeNum(opts.bankrollG, nil)
    local maxPosG = H.safeNum(opts.maxPosG, nil)
    if not maxPosG then
        if provenOnly then
            if bankrollG and bankrollG > 0 then
                maxPosG = min(400.0, max(120.0, 0.32 * bankrollG))
            else
                maxPosG = 400.0
            end
        else
            maxPosG = 1000.0
        end
    end

    local cacheKey, baseKey = H.buildCacheKey(econKey, now, hasNowOverride, suppressed, snapUpdatedAt, parsedItems, liveBank, provenOnly, includeBoE, maxPosG, includeLiveDip, bankrollG, recipeScope)
    local scopeOff = (recipeScope == "known") and 1 or ((recipeScope == "myprofs") and 2 or 0)
    local slotId = (provenOnly and 2 or 0) + (includeBoE and 1 or 0) + (includeLiveDip and 4 or 0) + scopeOff * 8
    local slot = CACHE_SLOTS[slotId]
    if (opts.force ~= true) and slot and slot.key == cacheKey and slot.snapshot ~= nil then
        return slot.snapshot
    end

    local didBegin = false
    if type(ns.BeginEval) == "function" then
        local evalBank = H.resolveUIPriceBank(econKey)
        ns.BeginEval(evalBank)
        didBegin = true
    end
    local ok, result = pcall(H.buildTop20SnapshotBody, gfm, econKey, now, hasNowOverride, suppressed,
        parsedItems, liveBank, snapMeta, snapUpdatedAt, cacheKey, provenOnly, includeBoE, maxPosG, baseKey, opts.force == true, includeLiveDip, bankrollG, recipeScope)
    if didBegin and type(ns.EndEval) == "function" then
        ns.EndEval()
    end
    if not ok then
        error(result, 0)
    end
    return result
end
M.BuildSnapshot = M.BuildTop20Snapshot

function M.GetBuySnapshot(econKey, opts)
    opts = type(opts) == "table" and opts or {}
    return M.BuildTop20Snapshot({
        econKey = econKey,
        provenOnly = (opts.provenOnly == true),
        includeBoE = (opts.includeBoE == true),
        includeLiveDip = (opts.includeLiveDip == true),
        recipeScope = opts.recipeScope,
        maxPosG = opts.maxPosG,
        bankrollG = opts.bankrollG,
        now = opts.now,
        force = opts.force,
    })
end

M._helpers = H

return M
