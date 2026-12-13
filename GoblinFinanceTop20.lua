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

local CACHE = {
    key = nil,
    snapshot = nil,
}

local SCRATCH = {
    med = {},
    entryPool = {},
    entries = {},
    prices = {},
    late = {},
    early = {},
}

local H = {}

---------------------------------------------------------------------------------------------------
-- 1. Safe Primitives, Helper Bridge & Formatters
---------------------------------------------------------------------------------------------------
function H.isSecret(v)
    local sv = _G.issecretvalue
    if sv and sv(v) then return true end
    if type(v) == "table" then
        local st = _G.issecrettable
        if st and st(v) then return true end
    end
    return false
end

function H.safeNum(v, fb)
    if H.isSecret(v) then return fb end
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return fb end
    return n
end

function H.posInt(v)
    local n = H.safeNum(v, nil)
    if not n or n <= 0 then return nil end
    local r = floor(n)
    if r >= 1 then return r end
    return nil
end

function H.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function H.roundClean(v, dec)
    local n = H.safeNum(v, nil)
    if not n then return 0.0 end
    local d = dec or 2
    local mult = 10 ^ d
    local r = floor(n * mult + 0.5) / mult
    if r == 0 or abs(r) < (0.5 / mult) then return 0.0 end
    return r
end

function H.roundPrice(g)
    local n = H.safeNum(g, nil)
    if not n or n <= 0 then return 0.01 end
    if n < 0.25 then return H.roundClean(n, 4) end
    return H.roundClean(n, 2)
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
        return gfm.resolveItemName(id, fallback)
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
    if av >= 10000.0 then
        return format("%s%.1fk", sign, av / 1000.0) .. "g"
    elseif av >= 1000.0 then
        return format("%s%.1fk", sign, av / 1000.0) .. "g"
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
    if n == 2 then return (vals[1] + vals[2]) * 0.5 end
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
-- 2. Cache Key, Strict Live Spot, 7D Reference, Velocity & Item Class Guards
---------------------------------------------------------------------------------------------------
function H.buildCacheKey(econKey, now, hasNowOverride, suppressed, snapUpdatedAt, parsedItems, liveBank)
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
    local ahNet = H.resolveAhNet(econKey, H.gfm())
    local ahCut = 1.0 - ahNet
    local timeBucket
    if hasNowOverride then
        timeBucket = floor(now)
    else
        timeBucket = floor(now / 300)
    end
    return format("%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%d",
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
        floor(ahCut * 1000 + 0.5))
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

function H.calcRef7d(id, econKey, rec, spotC, suppressed, apply30dCap, spotTs)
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
                        local np = H.safeNum(b.avg or b.last or b.min, nil)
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
            if spotC and spotC > 0 then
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

local function isItemTradeable(id, it)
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

    if row.isAtCap and row.vendorCapG and row.vendorCapG > 0 then
        lines[#lines + 1] = format("NPC Cap Alert: At or above %dg NPC vendor price -- strong exit window.",
            floor(row.vendorCapG + 0.5))
    elseif row.catalystBias and row.catalystBias ~= "NONE" then
        lines[#lines + 1] = format("Event Window: %s (%s)",
            tostring(row.catalystTitle or row.catalystEventId or "Event"),
            tostring(row.catalystCountdown or ""))
    end
    if addSnapNote then
        lines[#lines + 1] = "Velocity Note: Hourly Blizzard AH snapshot estimate (no official sales log; intra-hour trades unseen)."
    end
    return lines
end

---------------------------------------------------------------------------------------------------
-- 4. Buy Top 20 Pipeline (Stage 1 Fast Pre-Filter -> Stage 2 <= 80 Deep Evaluation)
---------------------------------------------------------------------------------------------------
function H.runBuyPipeline(ctx)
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
            if isInFeeTrapBand and (not isVendorFloorCand) and (not hasNonCdCraft) then
                return
            end
            if isCrashing then
                local isCraftFloorCand = false
                if (not isVendorFloorCand) and hasNonCdCraft and gfm and type(gfm.computeLiveRecipeCraft) == "function" then
                    cachedCraft = gfm.computeLiveRecipeCraft(id, spotG, econKey)
                    craftComputed = true
                    if cachedCraft and (not cachedCraft.isCooldown) and cachedCraft.costG and cachedCraft.costG > 0 and spotG < cachedCraft.costG * 0.945 then
                        isCraftFloorCand = true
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

            -- Exclude low-tier leveling rods/bombs/starter bags from positive < CRAFT FLOOR support
            local suppressCraftFloor = H.shouldSuppressCraftFloor(c.cls, name, spotG, craftCostG)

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
                hasLivePrice = (dataMode == "live"),
                vendorSellG = vendorSellG,
                vendorCapG = c.vendorCapG,
                craftIsLive = (craft ~= nil and not suppressCraftFloor),
                craftIsCooldown = craftIsCooldown,
                craftCostG = (not suppressCraftFloor) and craftCostG or 0,
                craftNetProfitG = craft and craft.netProfitG or nil,
                craftArbPct = craft and craft.roiPct or nil,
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

            -- Single-Unit Bait Check across ALL edges
            if (not reject) and hasRealDepth and ob and type(ob.asks) == "table" and ob.asks[1] and (ob.asks[1].qty or 0) < 2 then
                local ask2 = ob.asks[2]
                if (not ask2) or (ask2.rawPx or spotG) > mkt7dG * 0.99 then
                    reject = true
                end
            end

            -- Dynamic FEE TRAP guard across ALL guard.flags (prevents multi-flag bypass!)
            local belowNetQty = (ob and H.safeNum(ob.belowNetProfitQty, 0)) or 0
            if (not reject) and (guard.isFeeTrap == true or H.hasGuardFlag(guard, "FEE TRAP")) then
                local savedByFloor = (guard.atVendorFloor == true)
                    or (guard.belowCraftPct ~= nil and guard.belowCraftPct <= -5.5)
                if not savedByFloor then
                    reject = true
                end
            end

            local craftPts = 0.0
            if (not reject) and (not craftIsCooldown) and (not suppressCraftFloor)
                and guard.belowCraftPct ~= nil and guard.belowCraftPct <= -5.5 and vs7dPct <= 5.0 then
                craftPts = H.clamp(abs(guard.belowCraftPct) * 0.45, 0.0, 16.0)
            end

            -- Hard reject crashing 7D trend / day-0 crash unless vendor or non-CD craft floor
            if (not reject)
                and ((c.trend7dPct ~= nil and c.trend7dPct < -10.0) or (c.dayDropPct ~= nil and c.dayDropPct < -20.0))
                and not (guard.atVendorFloor == true or craftPts > 0) then
                reject = true
            end

            if not reject then
                -- Real-depth ascending ask sweep + post-sweep resale ceiling + exact qty-scaled deposit drag
                local flipEdgeScore = 0.0
                local effFlipNetG = 0.0
                local flipRoiPct = 0.0
                local absQty = 0
                local flipCostG = 0.0
                local isFlipTrunc = false
                local ask1Qty = (ob and ob.asks and ob.asks[1] and ob.asks[1].qty) or 0
                if hasRealDepth and belowNetQty >= 3 and ask1Qty >= 2
                    and (not guard.resetFeeTrap)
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

                -- Mandatory Buy Gate: at least one genuine edge required
                local hasFlipEdge = (flipEdgeScore > 0 and effFlipNetG >= 1.0 and flipRoiPct >= 6.0 and belowNetQty >= 3)
                local hasCraftEdge = (craftPts > 0)
                local hasVendorEdge = (guard.atVendorFloor == true)
                local hasCatalystEdge = (cat and cat.catalystBias ~= "NONE" and vs7dPct <= 5.0
                    and c.demSup >= ((dataMode == "anchored") and 0.4 or 0.7))
                local hasTechEdge = ((techVerdict == "STRONG BUY" or techVerdict == "BUY")
                    and vs7dPct <= 5.0 and (tech1H.oscRsi == nil or tech1H.oscRsi < 70))
                local hasDipEdge = (dataMode == "anchored" and vs7dPct <= (beDiscPct - 0.74) and c.demSup >= 0.4)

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
                        edgeText = format("< MATS %.0f%%", abs(guard.belowCraftPct))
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
                        craftCostG = (craftCostG > 0) and H.roundPrice(craftCostG) or nil,
                        craftNetProfitG = (craft and craft.netProfitG ~= nil) and H.roundClean(craft.netProfitG, 2) or nil,
                        craftArbPct = (craft and craft.roiPct ~= nil) and H.roundClean(craft.roiPct, 1) or nil,
                        craftIsCooldown = craftIsCooldown,
                        belowCraftPct = guard.belowCraftPct,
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
    for i = 1, limit do
        local r = buyCandidates[i]
        r.rank = i
        r.tipLines = H.buildBuyTipLines(r)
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
    local out = {}
    local invMod = ns.Analytics and ns.Analytics.Inventory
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

function H.runSellPipeline(ctx)
    local gfm = ctx.gfm
    local econKey = ctx.econKey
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
            local spotC, listed, rec = nil, 0, nil
            local anchoredSec = nil
            if dataMode == "live" then
                spotC, listed, _, rec = H.readStrictLiveSpot(id, econKey, parsedItems, liveBank, suppressed, ctx.snapUpdatedAt)
            elseif anchoredById and anchoredById[id] then
                anchoredSec = anchoredById[id]
                local lg = H.safeNum(anchoredSec.lastPrice, nil)
                if lg and lg > 0 then
                    spotC = floor(lg * 10000.0 + 0.5)
                    listed = H.posInt(anchoredSec.listedQty or anchoredSec.minAskQty) or max(5, floor((H.safeNum(anchoredSec.baseVol, 100) or 100) * 0.25 + 0.5))
                end
            end

            if spotC and spotC > 0 and listed and listed >= 1 then
                local spotG = spotC / 10000.0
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
                                spotC = spotC,
                                spotG = spotG,
                                listed = listed,
                                rec = rec,
                                anchoredSec = anchoredSec,
                                estDailySold = estDailySold,
                                velSource = velSource,
                                velObsHours = (type(velRec) == "table") and H.safeNum(velRec.obsHours or velRec.spanHours, nil) or nil,
                                velIsNew = (type(velRec) == "table" and velRec.isNewItem == true),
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

            local craft = (gfm and type(gfm.computeLiveRecipeCraft) == "function")
                and gfm.computeLiveRecipeCraft(id, spotG, econKey) or nil
            local craftIsCooldown = (craft ~= nil and craft.isCooldown == true)
            local craftCostG = (craft and not craftIsCooldown and H.safeNum(craft.costG, 0)) or 0
            local craftArbPct = (craft and not craftIsCooldown and H.safeNum(craft.roiPct, nil)) or nil
            local suppressCraftFloor = H.shouldSuppressCraftFloor(p.cls, name, spotG, craftCostG)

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
            }

            local guard = (gfm and type(gfm.buildEconomicGuard) == "function") and gfm.buildEconomicGuard(secLite, nil, econKey)
                or { flags = {}, atVendorFloor = false }
            local cat = (gfm and type(gfm.matchCalendarCatalyst) == "function") and gfm.matchCalendarCatalyst(secLite, calendar)
                or { catalystBias = "NONE", matchKind = "NONE", isLive = false }

            -- 1. strengthScore (0..36, negative allowed on dips)
            local strengthScore = 0.0
            if effVs7d > 0 then
                strengthScore = strengthScore + H.clamp(effVs7d * 0.70, 0.0, 24.0)
            elseif effVs7d < -5.0 then
                strengthScore = strengthScore + H.clamp(effVs7d * 0.50, -14.0, 0.0)
            end
            if vs30dPct ~= nil and vs30dPct > 0 then
                strengthScore = strengthScore + H.clamp(vs30dPct * 0.25, 0.0, 6.0)
            end
            if rangePct7d ~= nil then
                if rangePct7d >= 75.0 then
                    strengthScore = strengthScore + 6.0
                elseif rangePct7d <= 20.0 and effVs7d <= -4.0 then
                    strengthScore = strengthScore - 6.0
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

            -- 3. liquidityStakeScore (0..18)
            local demSup = p.estDailySold / max(1, p.listed)
            local liquidityStakeScore = H.clamp(demSup * 4.0, 0.0, 10.0)
                + H.clamp(log10(1.0 + max(0.0, netStackG)) * 3.0, 0.0, 8.0)

            -- 4. catalystScore (-28..+18)
            local catalystScore = 0.0
            local catalystHold = false
            local craftFloorHold = false
            local isDirectOrFlagshipCons = (cat and cat.matchKind == "DIRECT")
                or (flagSpec ~= nil and flagSpec.sector == "Consumables")
            if (not isAtCap) and cat and cat.catalystBias ~= "NONE" then
                if cat.isLive == true then
                    catalystScore = 18.0
                elseif isDirectOrFlagshipCons and effVs7d >= 10.0 then
                    catalystScore = 10.0
                elseif isDirectOrFlagshipCons and (effVs7d <= -3.0 or guard.belowCraftPct ~= nil) then
                    catalystHold = true
                    catalystScore = -28.0
                elseif cat.matchKind == "SECTOR" and effVs7d <= -3.0 then
                    catalystScore = -6.0
                end
            end
            if (not isAtCap) and (not catalystHold) and not (cat and cat.isLive == true)
                and guard.belowCraftPct ~= nil and guard.belowCraftPct <= -5.0 then
                craftFloorHold = true
                catalystScore = max(-28.0, catalystScore - 18.0)
            end

            -- 5. gakMod (-6..+6) fair tie-break/confirmation only
            local hasVerifiedCost = (gakSource == "manual" or gakSource == "ledger")
            local gakMod = 0.0
            if hasVerifiedCost then
                if netProfitPct ~= nil and netProfitPct >= 5.0 then
                    gakMod = H.clamp(netProfitPct * 0.12, 1.0, 6.0)
                elseif netProfitPct ~= nil and netProfitPct < 0 and (not isAtCap) and effVs7d < 5.0 then
                    gakMod = -6.0
                end
            end

            local score = H.clamp(
                H.roundClean(28.0 + strengthScore + ceilingScore + liquidityStakeScore + catalystScore + gakMod, 1),
                0.0, 100.0)

            -- Strict Actionable Filter (Zero HOLD pollution inside sellRows; AT NPC CAP never held!)
            local isUnderwaterHold = (not isAtCap) and hasVerifiedCost and (netProfitPct ~= nil) and (netProfitPct < 0) and (effVs7d < 8.0)
            if (not isAtCap) and (catalystHold or craftFloorHold or isUnderwaterHold or score < 38.0) then
                heldSellCount = heldSellCount + 1
                if catalystHold then heldCat = heldCat + 1
                elseif isUnderwaterHold then heldLoss = heldLoss + 1
                elseif craftFloorHold then heldCraft = heldCraft + 1
                else heldWeak = heldWeak + 1 end
            else
                local winText, winTone, winRank
                if isAtCap then
                    winText = "AT NPC CAP"
                    winTone = "at_cap"
                    winRank = 4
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
                    rawSpotG = H.roundClean(spotG, 4),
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
                    scoreBreakdown = {
                        base = 28.0,
                        strength = H.roundClean(strengthScore, 1),
                        ceiling = H.roundClean(ceilingScore, 1),
                        liquidityStake = H.roundClean(liquidityStakeScore, 1),
                        catalyst = H.roundClean(catalystScore, 1),
                        gakMod = H.roundClean(gakMod, 1),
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
    CACHE.key = nil
    CACHE.snapshot = nil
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

function H.buildTop20SnapshotBody(gfm, econKey, now, hasNowOverride, suppressed, parsedItems, liveBank, snapMeta, snapUpdatedAt, cacheKey)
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
    local seenCount = {}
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
    }

    local buyRows, buyMeta = H.runBuyPipeline(ctx)
    local sellRows, sellMeta = H.runSellPipeline(ctx)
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
            activeCatalyst = activeCatalystLabel,
            calendar = calendar,
        },
    }

    CACHE.key = cacheKey
    CACHE.snapshot = snapshot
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

    local cacheKey = H.buildCacheKey(econKey, now, hasNowOverride, suppressed, snapUpdatedAt, parsedItems, liveBank)
    if (opts.force ~= true) and CACHE.key == cacheKey and CACHE.snapshot ~= nil then
        return CACHE.snapshot
    end

    local didBegin = false
    if type(ns.BeginEval) == "function" then
        local evalBank = H.resolveUIPriceBank(econKey)
        ns.BeginEval(evalBank)
        didBegin = true
    end
    local ok, result = pcall(H.buildTop20SnapshotBody, gfm, econKey, now, hasNowOverride, suppressed,
        parsedItems, liveBank, snapMeta, snapUpdatedAt, cacheKey)
    if didBegin and type(ns.EndEval) == "function" then
        ns.EndEval()
    end
    if not ok then
        error(result, 0)
    end
    return result
end
M.BuildSnapshot = M.BuildTop20Snapshot

return M
