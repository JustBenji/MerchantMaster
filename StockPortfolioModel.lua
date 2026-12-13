-- MerchantMaster StockPortfolioModel.lua
-- Pure data, GAK cost basis, 5% AH fee break-even, and performance chart engine
-- for the Baron Stock Portfolio view. Pure ASCII, Lua 5.1 safe, secret-value safe.

local _, ns = ...
ns = ns or {}

local M = ns.StockPortfolioModel or {}
ns.StockPortfolioModel = M

M.AH_FEE_RATE = 0.05
M.NET_MULTIPLIER = 0.95
M._statsCache = M._statsCache or {}
M._statsCacheVer = M._statsCacheVer or {}
M._priceHistCache = M._priceHistCache or {}
M._qtyHistCache = M._qtyHistCache or {}
M._spellOutIdx = nil
M._spellOutSrc = nil
M._spellOutLen = nil
M._mutationRev = M._mutationRev or 0

M.TIMEFRAMES = {
    { key = "24h", label = "24H", days = 1 },
    { key = "7d",  label = "7D",  days = 7 },
    { key = "14d", label = "14D", days = 14 },
    { key = "30d", label = "30D", days = 30 },
    { key = "all", label = "ALL", days = 90 },
}

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local strlower = string.lower
local tsort, tconcat = table.sort, table.concat
local pcall, ipairs, pairs = pcall, ipairs, pairs

local H = {}

---------------------------------------------------------------------------------------------------
-- Safety & Primitive Helpers
---------------------------------------------------------------------------------------------------
function H.isSecret(v)
    if _G.issecretvalue then
        local ok, r = pcall(_G.issecretvalue, v)
        if ok and r then return true end
    end
    if type(v) == "table" and _G.issecrettable then
        local ok, r = pcall(_G.issecrettable, v)
        if ok and r then return true end
    end
    return false
end

function H.safeNum(v, fallback)
    if H.isSecret(v) then return fallback end
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return fallback end
    return n
end

function H.posInt(v)
    local n = H.safeNum(v, nil)
    if not n or n <= 0 then return nil end
    local r = floor(n + 0.5)
    return (r >= 1) and r or nil
end

function H.nonNegInt(v)
    local n = H.safeNum(v, nil)
    if not n or n < 0 then return nil end
    if n == 0 then return 0 end
    local r = floor(n + 0.5)
    return (r >= 1) and r or nil
end

function H.posNum(v)
    local n = H.safeNum(v, nil)
    if not n or n <= 0 then return nil end
    return n
end

function H.nonnegNum(v)
    local n = H.safeNum(v, nil)
    if not n or n < 0 then return nil end
    return n
end

function H.trim(raw)
    if H.isSecret(raw) or type(raw) ~= "string" then return "" end
    return (raw:match("^%s*(.-)%s*$")) or ""
end

function H.nowSec(override)
    local ov = H.posNum(override)
    if ov then return floor(ov) end
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.Now) == "function" then
        local ok, t = pcall(Store.Now)
        local nt = ok and H.posNum(t) or nil
        if nt then return floor(nt) end
    end
    if type(_G.time) == "function" then
        local ok, t = pcall(_G.time)
        local nt = ok and H.posNum(t) or nil
        if nt then return floor(nt) end
    end
    if os and type(os.time) == "function" then
        return floor(H.safeNum(os.time(), 0) or 0)
    end
    return 0
end

function H.fmtDate(fmt, ts)
    local fn = _G.date or (os and os.date)
    if type(fn) ~= "function" then return "" end
    local ok, s = pcall(fn, fmt, ts)
    if not ok or H.isSecret(s) or type(s) ~= "string" then return "" end
    return s
end

function H.resolveEcon(econOverride)
    if not H.isSecret(econOverride) and type(econOverride) == "string" and econOverride ~= "" and econOverride ~= "auto" then
        return econOverride
    end
    if type(ns.ResolveEconKey) == "function" then
        local ok, ek = pcall(ns.ResolveEconKey, econOverride)
        if ok and not H.isSecret(ek) and type(ek) == "string" and ek ~= "" and ek ~= "auto" then
            return ek
        end
    end
    if type(ns.CurrentEconomyInfo) == "function" then
        local ok, info = pcall(ns.CurrentEconomyInfo)
        if ok and type(info) == "table" and not H.isSecret(info) then
            local eff = info.effectiveKey
            if not H.isSecret(eff) and type(eff) == "string" and eff ~= "" and eff ~= "auto" then
                return eff
            end
        end
    end
    if type(ns.DetectActiveEconomy) == "function" then
        local ok, e = pcall(ns.DetectActiveEconomy)
        if ok and not H.isSecret(e) and type(e) == "string" and e ~= "" and e ~= "auto" then
            return e
        end
    end
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.CurrentCharAndEcon) == "function" then
        local ok, _, e = pcall(Store.CurrentCharAndEcon)
        if ok and not H.isSecret(e) and type(e) == "string" and e ~= "" and e ~= "auto" then
            return e
        end
    end
    local db = _G.MerchantMasterDB
    if type(db) == "table" and not H.isSecret(db.activeEconomy) and type(db.activeEconomy) == "string" and db.activeEconomy ~= "" and db.activeEconomy ~= "auto" then
        return db.activeEconomy
    end
    return "Normal-Horde"
end

function H.getSelectedPriceEcon()
    if type(ns.CurrentEconomyInfo) == "function" then
        local ok, info = pcall(ns.CurrentEconomyInfo)
        if ok and type(info) == "table" and not H.isSecret(info) then
            local eff = info.effectiveKey
            if not H.isSecret(eff) and type(eff) == "string" and eff ~= "" and eff ~= "auto" then
                return eff
            end
        end
    end
    return H.resolveEcon(nil)
end

function H.isNeutralEcon(econKey)
    if H.isSecret(econKey) or type(econKey) ~= "string" or econKey == "" then
        return false
    end
    local low = strlower(econKey)
    return low == "neutral" or low:sub(-8) == ":neutral" or low:sub(-8) == "-neutral"
end

function H.getAHCut(econKey)
    local econ = (not H.isSecret(econKey) and type(econKey) == "string" and econKey ~= "" and econKey ~= "auto")
        and econKey or nil
    if econ and H.isNeutralEcon(econ) then
        return 0.15
    end
    if type(ns.GetDynamicAHCut) == "function" then
        local ok, cut = pcall(ns.GetDynamicAHCut, econ)
        local n = ok and H.safeNum(cut, nil) or nil
        if n and n > 0 and n < 0.99 then
            return n
        end
    end
    local resolved = econ or H.resolveEcon(nil)
    if H.isNeutralEcon(resolved) then
        return 0.15
    end
    return M.AH_FEE_RATE
end

M.GetAHCutRate = H.getAHCut

function H.resolveStripHour(tNow, strip)
    if ns.Pricing and type(ns.Pricing.ResolveDowHour) == "function" then
        local okH, _, hr = pcall(ns.Pricing.ResolveDowHour, tNow, strip)
        local nh = okH and H.safeNum(hr, nil) or nil
        if nh ~= nil then
            return floor(nh) % 24
        end
    end
    return H.safeNum(H.fmtDate("%H", tNow), 0)
end

function H.localDayKey(Store, ts)
    if Store and type(Store.DayKey) == "function" then
        local ok, dk = pcall(Store.DayKey, ts)
        if ok and not H.isSecret(dk) and type(dk) == "string" and dk ~= "" then
            return dk
        end
    end
    local loc = H.fmtDate("%Y-%m-%d", ts)
    if loc ~= "" then return loc end
    return H.fmtDate("!%Y-%m-%d", ts)
end

function H.getEvalBank(econ)
    local app = ns.app
    if type(app) ~= "table" or type(app.getUIPriceBank) ~= "function" then
        return nil
    end
    if type(econ) ~= "string" or econ == "" then
        return nil
    end
    if type(ns.CurrentEconomyInfo) ~= "function" then
        return nil
    end
    local okI, info = pcall(ns.CurrentEconomyInfo)
    if not okI or type(info) ~= "table" or H.isSecret(info) then
        return nil
    end
    local eff = info.effectiveKey
    if H.isSecret(eff) or type(eff) ~= "string" or eff == "" or eff ~= econ then
        return nil
    end
    local okB, bank = pcall(app.getUIPriceBank)
    if okB and type(bank) == "table" and not H.isSecret(bank) then
        return bank
    end
    return nil
end

function H.withEval(econ, fn, ...)
    local didBegin = false
    if type(ns.BeginEval) == "function" then
        local okB = pcall(ns.BeginEval, H.getEvalBank(econ))
        if okB then didBegin = true end
    end
    local ok, r1, r2, r3 = pcall(fn, ...)
    if didBegin and type(ns.EndEval) == "function" then
        pcall(ns.EndEval)
    end
    if not ok then
        error(r1, 0)
    end
    return r1, r2, r3
end

function H.ensureSpellOutputIndex()
    local src = ns.RECIPES
    local n = (type(src) == "table") and #src or 0
    if M._spellOutIdx and M._spellOutSrc == src and M._spellOutLen == n then
        return M._spellOutIdx
    end
    local idx = {}
    if type(src) == "table" then
        for i = 1, n do
            local rec = src[i]
            if type(rec) == "table" and not H.isSecret(rec) then
                local sp = H.posInt(rec.spellID)
                local oid = sp and H.posInt(rec.outputItemID) or nil
                if sp and oid and not idx[sp] then
                    idx[sp] = oid
                end
            end
        end
    end
    M._spellOutSrc = src
    M._spellOutLen = n
    M._spellOutIdx = idx
    return idx
end

function H.itemMeta(itemID)
    local id = H.posInt(itemID)
    if not id then return "Item #0", nil, 1 end
    local name, icon, quality

    local d = ns.ITEMS_BY_ID and ns.ITEMS_BY_ID[id]
    if type(d) == "table" then
        if not H.isSecret(d.name) and type(d.name) == "string" and d.name ~= "" then name = d.name end
        if not H.isSecret(d.icon) and d.icon ~= nil then icon = d.icon end
        local q = H.nonnegNum(d.quality)
        if q ~= nil then quality = floor(q) end
    end
    if (not name or not icon or quality == nil) and ns.ITEMS_DATA and type(ns.ITEMS_DATA[id]) == "table" then
        local md = ns.ITEMS_DATA[id]
        if not name and not H.isSecret(md.name) and type(md.name) == "string" and md.name ~= "" then name = md.name end
        if not icon and not H.isSecret(md.icon) and md.icon ~= nil then icon = md.icon end
        if quality == nil and H.nonnegNum(md.quality) ~= nil then quality = floor(H.nonnegNum(md.quality)) end
    end
    if (not name or not icon or quality == nil) then
        local getInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
        if type(getInfo) == "function" then
            local ok, giName, _, giQ, _, _, _, _, _, _, giIcon = pcall(getInfo, id)
            if ok then
                if not name and not H.isSecret(giName) and type(giName) == "string" and giName ~= "" then name = giName end
                if not icon and not H.isSecret(giIcon) and giIcon ~= nil then icon = giIcon end
                if quality == nil and H.nonnegNum(giQ) ~= nil then quality = floor(H.nonnegNum(giQ)) end
            end
        end
    end
    if not name and type(ns.ItemName) == "function" then
        local ok, n = pcall(ns.ItemName, id)
        if ok and not H.isSecret(n) and type(n) == "string" and n ~= "" then name = n end
    end
    if not icon and type(ns.ItemIcon) == "function" then
        local ok, ic = pcall(ns.ItemIcon, id)
        if ok and not H.isSecret(ic) and ic ~= nil then icon = ic end
    end
    if not icon and ns.Analytics and ns.Analytics.Model and type(ns.Analytics.Model.ItemIcon) == "function" then
        local ok, ic = pcall(ns.Analytics.Model.ItemIcon, id)
        if ok and not H.isSecret(ic) and ic ~= nil then icon = ic end
    end
    return name or ("Item #" .. tostring(id)), icon or ns.QUESTION_ICON or 134400, quality or 1
end

function H.matchesSearch(name, query)
    if H.isSecret(query) then return false end
    local q = H.trim(query)
    if q == "" then return true end
    if H.isSecret(name) or type(name) ~= "string" then return false end
    local hay = string.lower(name)
    local qLow = string.lower(q)
    for tok in qLow:gmatch("%S+") do
        if hay:find(tok, 1, true) == nil then
            return false
        end
    end
    return true
end

M.MatchesSearch = H.matchesSearch

---------------------------------------------------------------------------------------------------
-- SavedVariables Persistence & Tracking CRUD
---------------------------------------------------------------------------------------------------
function M.GetStore(econKey)
    local econ = H.resolveEcon(econKey)
    if type(_G.MerchantMasterDB) ~= "table" then
        _G.MerchantMasterDB = {}
    end
    local db = _G.MerchantMasterDB
    if type(db.stockPortfolio) ~= "table" then
        db.stockPortfolio = {}
    end
    if type(db.stockPortfolio[econ]) ~= "table" then
        db.stockPortfolio[econ] = {}
    end
    local st = db.stockPortfolio[econ]
    if type(st.tracked) ~= "table" then st.tracked = {} end
    if not st._overviewDefault24hV1 then
        st._overviewDefault24hV1 = true
        st.overviewPeriod = "24h"
    elseif st.overviewPeriod ~= "all" and st.overviewPeriod ~= "24h" then
        st.overviewPeriod = "24h"
    end
    if st.chartMode ~= "value" and st.chartMode ~= "return" then st.chartMode = "return" end
    if st.valueScope ~= "total" and st.valueScope ~= "stocks" then st.valueScope = "total" end
    local validTf = false
    for _, tf in ipairs(M.TIMEFRAMES) do
        if tf.key == st.timeframe then validTf = true; break end
    end
    if not validTf then st.timeframe = "7d" end
    if st.statusFilter ~= "open" and st.statusFilter ~= "all" and st.statusFilter ~= "closed" then
        st.statusFilter = "open"
    end
    if st.applyAHCut == nil then st.applyAHCut = true end
    if type(st.sortCol) ~= "string" or st.sortCol == "" then st.sortCol = "value" end
    if st.sortAsc == nil then st.sortAsc = false end
    return st, econ
end

function M.IsTracked(itemID, econKey)
    local id = H.posInt(itemID)
    if not id then return false end
    local st = M.GetStore(econKey)
    local entry = st.tracked[id] or st.tracked[tostring(id)]
    return type(entry) == "table" and entry.enabled ~= false
end

function M.SetTracked(itemID, enabled, econKey, opts)
    local id = H.posInt(itemID)
    if not id then return false end
    local st = M.GetStore(econKey)
    local strKey = tostring(id)
    if st.tracked[strKey] ~= nil and st.tracked[id] == nil then
        st.tracked[id] = st.tracked[strKey]
        st.tracked[strKey] = nil
    end
    if enabled then
        local existing = type(st.tracked[id]) == "table" and st.tracked[id] or {}
        existing.addedAt = existing.addedAt or H.nowSec()
        existing.enabled = true
        if type(opts) == "table" and opts.manualGAK ~= nil then
            existing.manualGAK = H.nonNegInt(opts.manualGAK)
        end
        st.tracked[id] = existing
        M._mutationRev = (M._mutationRev or 0) + 1
        return true
    else
        st.tracked[id] = nil
        st.tracked[strKey] = nil
        M._mutationRev = (M._mutationRev or 0) + 1
        return false
    end
end

function M.ToggleTracked(itemID, econKey)
    if not H.posInt(itemID) then return false end
    local nextOn = not M.IsTracked(itemID, econKey)
    return M.SetTracked(itemID, nextOn, econKey)
end

function M.SetManualGAK(itemID, copperOrNil, econKey)
    local id = H.posInt(itemID)
    if not id then return nil end
    local st = M.GetStore(econKey)
    local entry = st.tracked[id] or st.tracked[tostring(id)]
    if copperOrNil == nil then
        if type(entry) == "table" then
            st.tracked[tostring(id)] = nil
            st.tracked[id] = entry
            entry.manualGAK = nil
        end
        M._mutationRev = (M._mutationRev or 0) + 1
        return nil
    end
    local clean = H.nonNegInt(copperOrNil)
    if clean == nil then
        return nil
    end
    if type(entry) ~= "table" then
        entry = { addedAt = H.nowSec(), enabled = true }
    end
    st.tracked[tostring(id)] = nil
    st.tracked[id] = entry
    entry.manualGAK = clean
    M._mutationRev = (M._mutationRev or 0) + 1
    return clean
end

function M.GetTrackedCount(econKey)
    local st = M.GetStore(econKey)
    local seen = {}
    local cnt = 0
    for k, v in pairs(st.tracked) do
        local id = H.posInt(k)
        if id and not seen[id] and type(v) == "table" and v.enabled ~= false then
            seen[id] = true
            cnt = cnt + 1
        end
    end
    return cnt
end

function M.ParseCopperInput(raw)
    if H.isSecret(raw) then return nil end
    if type(raw) == "number" then
        return H.nonNegInt(raw)
    end
    local s = H.trim(raw)
    if s == "" then return nil end
    if s:find("%-", 1, true) then return nil end
    local low = string.lower(s)
    -- Strip thousands separators (e.g. 1,500g or 1,000,000g) before decimal comma normalization
    while true do
        local next1, n1 = low:gsub("(%d),(%d%d%d)([^%d])", "%1%2%3")
        local next2, n2 = next1:gsub("(%d),(%d%d%d)$", "%1%2")
        low = next2
        if n1 == 0 and n2 == 0 then break end
    end
    low = low:gsub(",", ".")
    if low:find("[gsc]") then
        local _, gCount = low:gsub("g", "")
        local _, sCount = low:gsub("s", "")
        local _, cCount = low:gsub("c", "")
        if gCount > 1 or sCount > 1 or cCount > 1 then return nil end
        local stripped = low:gsub("[%d%.%s]", "")
        if stripped:gsub("[gsc]", "") ~= "" then return nil end
        if low:gsub("[%d%.]+%s*[gsc]", ""):match("^%s*$") == nil then return nil end
        local gStr = low:match("([%d%.]+)%s*g")
        local sStr = low:match("([%d%.]+)%s*s")
        local cStr = low:match("([%d%.]+)%s*c")
        if not (gStr or sStr or cStr) then return nil end
        local g = gStr and H.safeNum(gStr) or 0
        local sv = sStr and H.safeNum(sStr) or 0
        local c = cStr and H.safeNum(cStr) or 0
        if (gStr and not H.safeNum(gStr)) or (sStr and not H.safeNum(sStr)) or (cStr and not H.safeNum(cStr)) then
            return nil
        end
        if g < 0 or sv < 0 or c < 0 then return nil end
        if g == 0 and sv == 0 and c == 0 then return 0 end
        local total = floor(g * 10000 + sv * 100 + c + 0.5)
        return (total >= 1) and total or nil
    end
    if low:match("^[%d%.]+$") then
        local n = H.safeNum(low)
        if n == 0 then return 0 end
        if n and n > 0 then
            local total = floor(n + 0.5)
            return (total >= 1) and total or nil
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------
-- Core Financial Math: GAK, 5% AH Fee Break-Even & Unrealized P/L
---------------------------------------------------------------------------------------------------
function M.ComputeBreakEven(gak, applyAHCut, econKey)
    local clean = H.posNum(gak)
    if not clean then return nil end
    if applyAHCut ~= false then
        local cutRate = H.getAHCut(econKey)
        local mult = 1.0 - cutRate
        return max(1, ceil(clean / mult))
    end
    return max(1, floor(clean + 0.5))
end

function M.ResolveGAK(itemID, econKey, trackedEntry, itemStatsCache)
    local id = H.posInt(itemID)
    if not id then return nil, "none" end

    if type(trackedEntry) == "table" and not H.isSecret(trackedEntry) then
        local manual = H.nonNegInt(trackedEntry.manualGAK)
        if manual ~= nil then
            return manual, "manual"
        end
    end

    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.Basis) == "function" then
        local ok, bQty, basis, bSrc = pcall(Store.Basis, econKey, id)
        local qtyPos = ok and H.posNum(bQty) or nil
        local bInt = (qtyPos and H.nonNegInt(basis)) or nil
        if bInt ~= nil then
            if bInt == 0 then
                local srcLabel = (not H.isSecret(bSrc) and type(bSrc) == "string" and bSrc ~= "") and bSrc or "loot"
                return 0, srcLabel
            end
            return bInt, "ledger"
        end
    end

    local stats = (type(itemStatsCache) == "table" and not H.isSecret(itemStatsCache)) and itemStatsCache[id] or nil
    if type(stats) == "table" and not H.isSecret(stats) then
        local sb = H.posInt(stats.smartAvgBuy)
        if sb then return sb, "smart_avg" end
        local ab = H.posInt(stats.avgBuy)
        if ab then return ab, "avg_buy" end
    end

    return nil, "none"
end

function M.ResolvePriceAndTrend24h(itemID, econKey, nowOverride, skipTrend)
    local id = H.posInt(itemID)
    if not id then return nil, nil, nil end
    local tNow = H.nowSec(nowOverride)

    local unitAH = nil
    local markedAbsent = false
    if type(ns.GetCanonicalItemPrice) == "function" then
        local ok, can = pcall(ns.GetCanonicalItemPrice, id, econKey)
        if ok and type(can) == "table" and not H.isSecret(can) then
            if can.isAbsent == true then
                markedAbsent = true
            else
                local cp = H.posInt(can.price)
                if cp then unitAH = cp end
            end
        end
    end
    local selectedEcon = nil
    if not unitAH and not markedAbsent then
        selectedEcon = H.getSelectedPriceEcon()
        if (econKey == nil or selectedEcon == nil or econKey == selectedEcon) and type(ns.GetItemMarketPrice) == "function" then
            local ok, p = pcall(ns.GetItemMarketPrice, id, econKey)
            local np = ok and H.posInt(p) or nil
            if np then unitAH = np end
        end
    end
    if not unitAH and not markedAbsent and type(ns.QueryLiveAH) == "function" then
        local ok, lv = pcall(ns.QueryLiveAH, id, econKey)
        local nl = ok and H.posInt(lv) or nil
        if nl then unitAH = nl end
    end
    if not unitAH and not markedAbsent and type(ns.GetEffectivePrice) == "function" then
        if selectedEcon == nil then selectedEcon = H.getSelectedPriceEcon() end
        if econKey == nil or selectedEcon == nil or econKey == selectedEcon then
            local ok, p = pcall(ns.GetEffectivePrice, id)
            local np = ok and H.posInt(p) or nil
            if np then unitAH = np end
        end
    end
    if skipTrend then
        return unitAH, nil, nil
    end

    local startUnit24h = nil
    local source = nil
    local ms = ns.MarketScan
    if ms and type(ms.GetItemTrend24h) == "function" then
        local ok, t24 = pcall(ms.GetItemTrend24h, id, econKey, tNow)
        if ok and type(t24) == "table" and not H.isSecret(t24) then
            if not unitAH and not markedAbsent then
                local cp = H.posInt(t24.currentPrice)
                if cp then unitAH = cp end
            end
            local sp = H.posInt(t24.startPrice24h)
            local hrs = H.safeNum(t24.hoursCollected, 0)
            if sp and (hrs >= 2 or H.safeNum(t24.trendPct, nil) ~= nil or (unitAH and sp ~= unitAH)) then
                startUnit24h = sp
                source = t24.source or "trend24h"
            end
        end
    end

    if not startUnit24h and unitAH and ns.Pricing and type(ns.Pricing.GetItemHeatStrip24h) == "function" then
        local ok, strip = pcall(ns.Pricing.GetItemHeatStrip24h, id, econKey)
        if ok and type(strip) == "table" and not H.isSecret(strip) and type(strip.hourly) == "table" then
            local curH = H.resolveStripHour(tNow, strip)
            local earliestP, posCount = nil, 0
            for offset = 1, 24 do
                local h = (curH + offset) % 24
                local p = H.posInt(strip.hourly[h])
                if p then
                    posCount = posCount + 1
                    if not earliestP then earliestP = p end
                end
            end
            if earliestP and (posCount >= 2 or earliestP ~= unitAH) then
                startUnit24h = earliestP
                source = "heat24h"
            end
        end
    end

    return unitAH, startUnit24h, source
end

function M.ResolveInventoryBreakdown(itemID, econKey, counts, itemName)
    local id = H.posInt(itemID)
    if not id then return 0, { bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 0, gear = 0, guild = 0 } end

    local inv = ns.Analytics and ns.Analytics.Inventory
    local bd = nil
    if inv and type(inv.GetItemBreakdown) == "function" then
        local ok, res = pcall(inv.GetItemBreakdown, id, econKey)
        if ok and type(res) == "table" then
            bd = res
        end
    end
    local invTotal = bd and (H.nonnegNum(bd.total) or 0) or 0
    local fallbackCnt = 0
    if type(counts) == "table" then
        fallbackCnt = H.nonnegNum(counts[id])
            or H.nonnegNum(counts[tostring(id)])
            or (itemName and H.nonnegNum(counts[itemName]))
            or 0
    end
    local qty = max(floor(invTotal + 0.5), floor(fallbackCnt + 0.5))
    local details = {
        bags = bd and floor((H.nonnegNum(bd.bags) or 0) + 0.5) or fallbackCnt,
        bank = bd and floor((H.nonnegNum(bd.bank) or 0) + 0.5) or 0,
        mail = bd and floor((H.nonnegNum(bd.mail) or 0) + 0.5) or 0,
        inTransit = bd and floor((H.nonnegNum(bd.inTransit) or 0) + 0.5) or 0,
        ah = bd and floor((H.nonnegNum(bd.ah) or 0) + 0.5) or 0,
        gear = bd and floor((H.nonnegNum(bd.gear) or 0) + 0.5) or 0,
        guild = bd and floor((H.nonnegNum(bd.guild) or 0) + 0.5) or 0,
    }
    return qty, details
end

function M.ComputePositionMetrics(args)
    args = type(args) == "table" and args or {}
    local qty = floor(H.nonnegNum(args.qty) or 0)
    local ahUnit = H.posNum(args.ahUnit)
    local gak = H.nonnegNum(args.gak)
    if gak and gak > 0 and floor(gak + 0.5) < 1 then
        gak = nil
    end
    local startUnit24h = H.posNum(args.startUnit24h)
    local applyAHCut = (args.applyAHCut ~= false)
    local cutRate = H.safeNum(args.ahCutRate, nil)
    if not (cutRate and cutRate > 0 and cutRate < 0.99) then
        cutRate = H.getAHCut(args.econKey)
    end
    local mult = applyAHCut and (1.0 - cutRate) or 1.0

    local hasPrice = (ahUnit ~= nil and ahUnit > 0)
    local grossValue = (qty > 0 and hasPrice) and floor(qty * ahUnit + 0.5) or 0
    local netValue = (qty > 0 and hasPrice) and floor(qty * ahUnit * mult + 0.5) or 0
    local ahFeeTotal = max(0, grossValue - netValue)
    local breakEvenAH = (gak ~= nil and gak > 0)
        and (applyAHCut and max(1, ceil(gak / (1.0 - cutRate))) or max(1, floor(gak + 0.5)))
        or nil
    local investedCost = (qty > 0 and gak ~= nil) and floor(qty * gak + 0.5) or nil

    local totalPL, totalPLPct = nil, nil
    if qty > 0 and hasPrice and investedCost ~= nil then
        totalPL = netValue - investedCost
        if investedCost > 0 then
            totalPLPct = (totalPL / investedCost) * 100
        end
    end

    local dayDelta, dayBase, dayDeltaPct = nil, nil, nil
    if qty > 0 and hasPrice and startUnit24h ~= nil and startUnit24h > 0 then
        local startNet = floor(qty * startUnit24h * mult + 0.5)
        dayDelta = netValue - startNet
        dayBase = startNet
        if startNet > 0 then
            dayDeltaPct = (dayDelta / startNet) * 100
        end
    end

    return {
        qty = qty,
        ahUnit = ahUnit and floor(ahUnit + 0.5) or nil,
        gak = (gak ~= nil) and floor(gak + 0.5) or nil,
        gakSource = args.gakSource or ((gak ~= nil) and "manual" or "none"),
        breakEvenAH = breakEvenAH,
        grossValue = grossValue,
        netValue = netValue,
        ahFeeTotal = ahFeeTotal,
        investedCost = investedCost,
        totalPL = totalPL,
        totalPLPct = totalPLPct,
        dayDelta = dayDelta,
        dayBase = dayBase,
        dayDeltaPct = dayDeltaPct,
        isOpen = (qty > 0),
        applyAHCut = applyAHCut,
        ahCutRate = cutRate,
    }
end

---------------------------------------------------------------------------------------------------
-- Price History & DEGIRO Performance Series Reconstruction
---------------------------------------------------------------------------------------------------
local function collectItemPriceHistory(itemID, econKey, curUnit, curDay, tNow)
    local ms = ns.MarketScan
    local db = _G.MerchantMasterDB
    local Store = ns.Analytics and ns.Analytics.Store
    local P = ns.Pricing
    local curHourAbs = floor(tNow / 3600)
    local priceRev = (type(ns.GetPriceDataRevision) == "function" and H.safeNum(ns.GetPriceDataRevision(), 0))
        or H.safeNum(ns.priceCacheEpoch, 0) or 0
    local storeVer = Store and (Store.version or Store.accountingVersion) or 0
    local hist7Fn = P and P.GetItemSnapshotHist7d or nil
    local hist24Fn = P and P.GetItemSnapshotHist24 or nil
    local heatFn = P and P.GetItemHeatStrip24h or nil
    local ahDailyRef = (type(db) == "table") and db.ahDaily or nil
    local ahHistRef = (type(db) == "table") and db.ahHistory or nil
    local ahSnapRef = (type(db) == "table") and db.ahSnapshots or nil
    local cacheKey = tostring(priceRev) .. "|" .. tostring(storeVer) .. "|" .. tostring(curHourAbs) .. "|" .. tostring(curDay)
    local bucket = M._priceHistCache[econKey]
    if type(bucket) ~= "table"
        or bucket.key ~= cacheKey
        or bucket.dbRef ~= db
        or bucket.msRef ~= ms
        or bucket.ahDailyRef ~= ahDailyRef
        or bucket.ahHistRef ~= ahHistRef
        or bucket.ahSnapRef ~= ahSnapRef
        or bucket.hist7Fn ~= hist7Fn
        or bucket.hist24Fn ~= hist24Fn
        or bucket.heatFn ~= heatFn then
        bucket = {
            key = cacheKey,
            dbRef = db,
            msRef = ms,
            ahDailyRef = ahDailyRef,
            ahHistRef = ahHistRef,
            ahSnapRef = ahSnapRef,
            hist7Fn = hist7Fn,
            hist24Fn = hist24Fn,
            heatFn = heatFn,
            items = {},
        }
        M._priceHistCache[econKey] = bucket
    end
    local hit = bucket.items[itemID]
    if hit ~= nil then
        return hit.byDay, hit.byHour, hit.earliestDay, hit.hasAnyHistory
    end

    local byDay, dayTs = {}, {}
    local byHour, hourTs = {}, {}
    local earliestDay = nil
    local hasAnyHistory = false

    local function noteDay(d, p, ts)
        local dayInt = H.safeNum(d)
        local priceInt = H.posInt(p)
        if not dayInt or not priceInt then return end
        dayInt = floor(dayInt)
        if dayInt > curDay then return end
        local stamp = H.safeNum(ts, 0)
        if byDay[dayInt] == nil or stamp >= (dayTs[dayInt] or 0) then
            byDay[dayInt] = priceInt
            dayTs[dayInt] = stamp
        end
        hasAnyHistory = true
        if not earliestDay or dayInt < earliestDay then earliestDay = dayInt end
    end

    local function noteHour(hIdx, p, ts)
        local hi = H.safeNum(hIdx)
        local priceInt = H.posInt(p)
        if not hi or not priceInt then return end
        hi = floor(hi)
        local stamp = H.safeNum(ts, 0)
        if byHour[hi] == nil or stamp >= (hourTs[hi] or 0) then
            byHour[hi] = priceInt
            hourTs[hi] = stamp
        end
        hasAnyHistory = true
    end

    -- 1. Live AH Daily Buckets
    if type(db) == "table" and type(db.ahDaily) == "table" and type(db.ahDaily[econKey]) == "table" then
        local ed = db.ahDaily[econKey]
        local raw = ed[itemID] or ed[tostring(itemID)]
        local buckets = (ms and type(ms.ReadDaily) == "function") and ms.ReadDaily(raw) or (type(raw) == "table" and raw or nil)
        for _, b in ipairs(type(buckets) == "table" and buckets or {}) do
            if type(b) == "table" then
                local bp = H.posNum(b.lastP) or H.posNum(b.obsP) or H.posNum(b.minP) or H.posNum(b.price)
                local bDay = H.safeNum(b.d)
                noteDay(bDay, bp, H.safeNum(b.at) or (bDay and (bDay * 86400 + 86399) or 0))
            end
        end
    end

    -- 2. Live AH History Ring
    if type(db) == "table" and type(db.ahHistory) == "table" and type(db.ahHistory[econKey]) == "table" then
        local eh = db.ahHistory[econKey]
        local raw = eh[itemID] or eh[tostring(itemID)]
        local ring = (ms and type(ms.ReadHistory) == "function") and ms.ReadHistory(raw) or (type(raw) == "table" and raw or nil)
        for _, e in ipairs(type(ring) == "table" and ring or {}) do
            if type(e) == "table" then
                local t = H.posNum(e.t)
                local p = H.posNum(e.p)
                if t and p then
                    noteDay(floor(t / 86400), p, t)
                    noteHour(floor(t / 3600), p, t)
                end
            end
        end
    end

    -- 3. Flat Snapshots (t, p, q triplets)
    if type(db) == "table" and type(db.ahSnapshots) == "table" and type(db.ahSnapshots[econKey]) == "table" then
        local es = db.ahSnapshots[econKey]
        local raw = es[itemID] or es[tostring(itemID)]
        local arr = (ms and type(ms.ReadSnapshots) == "function") and ms.ReadSnapshots(raw) or (type(raw) == "table" and raw or nil)
        if type(arr) == "table" then
            for i = 1, #arr - 2, 3 do
                local t = H.posNum(arr[i])
                local p = H.posNum(arr[i + 1])
                if t and p then
                    noteDay(floor(t / 86400), p, t)
                    noteHour(floor(t / 3600), p, t)
                end
            end
        end
    end

    -- 4. External Sync 7d History fallback (fill only missing prior days)
    if ns.Pricing and type(ns.Pricing.GetItemSnapshotHist7d) == "function" then
        local okH, h7 = pcall(ns.Pricing.GetItemSnapshotHist7d, itemID, econKey)
        if okH and type(h7) == "table" and type(h7.prices) == "table" then
            for d, p in pairs(h7.prices) do
                local di = H.safeNum(d)
                local dFloor = di and floor(di) or nil
                if dFloor and dFloor < curDay and byDay[dFloor] == nil then
                    noteDay(dFloor, p, dFloor * 86400)
                end
            end
        end
    end

    -- 4b. Chronological Snapshot 24h fallback before cyclical HeatStrip
    if ns.Pricing and type(ns.Pricing.GetItemSnapshotHist24) == "function" then
        local okS24, h24 = pcall(ns.Pricing.GetItemSnapshotHist24, itemID, econKey)
        if okS24 and type(h24) == "table" and type(h24.prices) == "table" then
            for hIdx, p in pairs(h24.prices) do
                local hi = H.safeNum(hIdx)
                if hi and byHour[floor(hi)] == nil then
                    noteHour(floor(hi), p, floor(hi) * 3600)
                end
            end
        end
    end

    -- 5. HeatStrip 24h fallback for remaining missing hours
    if ns.Pricing and type(ns.Pricing.GetItemHeatStrip24h) == "function" then
        local okS, strip = pcall(ns.Pricing.GetItemHeatStrip24h, itemID, econKey)
        if okS and type(strip) == "table" and not H.isSecret(strip) and type(strip.hourly) == "table" then
            local nowLocalH = H.resolveStripHour(tNow, strip)
            for offset = 0, 23 do
                local targetAbs = curHourAbs - offset
                if byHour[targetAbs] == nil then
                    local todH = (nowLocalH - offset) % 24
                    local p = H.posNum(strip.hourly[todH])
                    if p then noteHour(targetAbs, p, targetAbs * 3600) end
                end
            end
        end
    end

    bucket.items[itemID] = {
        byDay = byDay,
        byHour = byHour,
        earliestDay = earliestDay,
        hasAnyHistory = hasAnyHistory,
    }
    return byDay, byHour, earliestDay, hasAnyHistory
end

local function buildFilledPrices(mapByBucket, firstIdx, lastIdx, fallbackUnit)
    local out = {}
    local priorDay, priorPrice = nil, nil
    for b, p in pairs(mapByBucket or {}) do
        if type(b) == "number" and b <= firstIdx and p and p > 0 then
            if not priorDay or b > priorDay then
                priorDay, priorPrice = b, p
            end
        end
    end
    local carry = priorPrice
    if not carry then
        local firstKnown = nil
        for b = firstIdx, lastIdx do
            if mapByBucket[b] and mapByBucket[b] > 0 then
                firstKnown = mapByBucket[b]
                break
            end
        end
        carry = firstKnown or H.posInt(fallbackUnit) or 0
    end
    for b = firstIdx, lastIdx do
        local p = mapByBucket[b]
        if p and p > 0 then
            carry = p
        end
        if b == lastIdx and H.posInt(fallbackUnit) then
            carry = H.posInt(fallbackUnit)
        end
        out[#out + 1] = carry
    end
    return out
end

local function dayKeyToAbsDay(dayStr)
    if type(dayStr) ~= "string" then return nil end
    local y, m, d = dayStr:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if m <= 2 then y = y - 1 end
    local era = floor(y / 400)
    local yoe = y - era * 400
    local doy = floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

local QTY_BUY_TYPES = {
    AH_BUY = true, TRADE_BUY = true, VENDOR_BUY = true, COD_BUY = true, VENDOR_BUYBACK = true,
}
local QTY_SELL_TYPES = {
    AH_SELL = true, TRADE_SELL = true, VENDOR_SELL = true, COD_SELL = true,
}

local function formatBucketLabel(ts, isHourly, count, step)
    if isHourly then
        local lbl = H.fmtDate("%H:00", ts)
        return (lbl ~= "" and lbl) or format("%02dh", step - 1)
    elseif count <= 7 then
        local lbl = H.fmtDate("!%a", ts)
        return (lbl ~= "" and lbl) or H.fmtDate("!%m/%d", ts)
    end
    return H.fmtDate("!%m/%d", ts)
end

local function computeSeriesBounds(timeframeKey, isHourlyOnly, earliestDay, tNow)
    local curDay = floor(tNow / 86400)
    local curHour = floor(tNow / 3600)
    if timeframeKey == "24h" or isHourlyOnly then
        return true, 24, curHour - 23, curHour, curDay, curHour
    end
    local days = 7
    if timeframeKey == "14d" then
        days = 14
    elseif timeframeKey == "30d" then
        days = 30
    elseif timeframeKey == "all" then
        local minDay = (earliestDay and earliestDay < (curDay - 6)) and earliestDay or (curDay - 6)
        days = max(7, min(90, curDay - minDay + 1))
    end
    return false, days, curDay - days + 1, curDay, curDay, curHour
end

local function collectTrackedQtyHistory(openRows, econKey, firstIdx, lastIdx, isHourly, tNow)
    local count = max(1, (lastIdx - firstIdx + 1))
    local qtyAt = {}
    local deltaAt = nil
    local trackedMap = {}
    local idList = {}
    for _, r in ipairs(openRows or {}) do
        local id = H.posInt(r and r.itemID)
        if id then
            local q = max(0, H.safeNum(r.qty, 0) or 0)
            if trackedMap[id] == nil then
                idList[#idList + 1] = id
            end
            trackedMap[id] = q
            qtyAt[id] = {}
        end
    end

    local Store = ns.Analytics and ns.Analytics.Store
    local iterFn = (Store and type(Store.IterDays) == "function") and Store.IterDays or nil
    local rootLoot = (Store and type(Store.db) == "table" and type(Store.db.loot) == "table") and Store.db.loot or nil
    local archiveDay = (Store and Store.ARCHIVE_DAY) or "_archive"
    local startTs = isHourly and (firstIdx * 3600) or (firstIdx * 86400)
    local endTs = tNow
    local fromDayStr = H.localDayKey(Store, startTs - 86400)
    local toDayStr = H.localDayKey(Store, endTs + 86400)
    local todayLocalKey = H.localDayKey(Store, endTs)
    local canCache = false
    local econBucket, subKey = nil, nil
    if (iterFn or rootLoot) and #idList > 0 then
        if Store and (Store.version ~= nil or Store.accountingVersion ~= nil) then
            canCache = true
            local daysCount, daysLenSum = 0, 0
            local dbDays = (type(Store.db) == "table" and type(Store.db.days) == "table") and Store.db.days or nil
            if dbDays then
                for day, d in pairs(dbDays) do
                    if type(day) == "string" and day >= fromDayStr and day <= toDayStr then
                        daysCount = daysCount + 1
                        if type(d) == "table" then
                            if type(d.r) == "table" then
                                daysLenSum = daysLenSum + #d.r
                            elseif type(d.s) == "string" then
                                daysLenSum = daysLenSum + #d.s
                            end
                        end
                    end
                end
            end
            local lootSum = 0
            if rootLoot then
                for day, byChar in pairs(rootLoot) do
                    if type(day) == "string" and day ~= archiveDay and day >= fromDayStr and day <= toDayStr and type(byChar) == "table" then
                        for _, counters in pairs(byChar) do
                            if type(counters) == "table" then
                                for _, q in pairs(counters) do
                                    local nq = H.posNum(q)
                                    if nq then lootSum = lootSum + nq end
                                end
                            end
                        end
                    end
                end
            end
            local curHourAbs = floor(tNow / 3600)
            local storeVer = tostring(Store.version or "nil") .. ":" .. tostring(Store.accountingVersion or "nil") .. ":" .. tostring(curHourAbs)
            if #idList > 1 then tsort(idList) end
            local idStrs = {}
            for i = 1, #idList do idStrs[i] = tostring(idList[i]) end
            subKey = (isHourly and "H:" or "D:") .. tostring(firstIdx) .. ":" .. tostring(lastIdx)
                .. ":" .. tostring(daysCount) .. ":" .. tostring(daysLenSum) .. ":" .. tostring(lootSum) .. ":" .. tconcat(idStrs, ",")
            econBucket = M._qtyHistCache[econKey]
            if type(econBucket) ~= "table"
                or econBucket.ver ~= storeVer
                or econBucket.iterFn ~= iterFn
                or econBucket.storeRef ~= Store then
                econBucket = {
                    ver = storeVer,
                    iterFn = iterFn,
                    storeRef = Store,
                    entries = {},
                    order = {},
                }
                M._qtyHistCache[econKey] = econBucket
            end
            deltaAt = econBucket.entries[subKey]
        end
    end

    if deltaAt == nil then
        deltaAt = {}
        for i = 1, #idList do
            deltaAt[idList[i]] = {}
        end
        local function addDelta(targetID, signedQty, step)
            local tid = H.posInt(targetID)
            if tid and trackedMap[tid] ~= nil and signedQty and signedQty ~= 0 then
                deltaAt[tid][step] = (deltaAt[tid][step] or 0) + signedQty
            end
        end
        if iterFn and #idList > 0 then
            pcall(iterFn, fromDayStr, toDayStr, function(_, rows)
                for _, row in ipairs(rows or {}) do
                    if type(row) == "table" then
                        local e = type(row.extra) == "table" and row.extra or {}
                        if not (e.tsm ~= nil and e.tsm ~= false) then
                            local rowEcon = row.econ or (Store.DeriveEcon and row.char and Store.DeriveEcon(row.char))
                            if not rowEcon or rowEcon == econKey then
                                local rt = H.posNum(row.time)
                                if rt then
                                    local bucket = isHourly and floor(rt / 3600) or floor(rt / 86400)
                                    local step = bucket - firstIdx + 1
                                    if step >= 1 and step <= count then
                                        local typ = row.type
                                        local id = H.posInt(row.itemID)
                                        local rQty = H.posNum(row.qty) or 0
                                        if QTY_BUY_TYPES[typ] or (typ == "FAVOR_SPEND" and id and rQty > 0) then
                                            if id and rQty > 0 then addDelta(id, rQty, step) end
                                        elseif QTY_SELL_TYPES[typ] then
                                            if id and rQty > 0 and e.serviceRole ~= "output_out" then
                                                addDelta(id, -rQty, step)
                                            end
                                        elseif typ == "CRAFT" then
                                            if id and rQty > 0 and e.serviceExpensed ~= true then
                                                addDelta(id, rQty, step)
                                            end
                                            if type(e.reagents) == "table" then
                                                for _, rg in ipairs(e.reagents) do
                                                    if type(rg) == "table" then
                                                        local rid = H.posInt(rg.itemID or rg[1])
                                                        local rq = H.posNum(rg.qty or rg[2])
                                                        if rid and rq then addDelta(rid, -rq, step) end
                                                    end
                                                end
                                            elseif type(e.reagentInputs) == "string" and e.reagentInputs ~= "" then
                                                for ridStr, rqStr in e.reagentInputs:gmatch("(%d+):([%d%.]+)") do
                                                    local rid = H.posInt(ridStr)
                                                    local rq = H.posNum(rqStr)
                                                    if rid and rq then addDelta(rid, -rq, step) end
                                                end
                                            end
                                        elseif typ == "DISENCHANT_RECEIVE" or typ == "LOOT" or typ == "GATHER" then
                                            if id and rQty > 0 then addDelta(id, rQty, step) end
                                        elseif typ == "DISENCHANT_BROKEN" then
                                            if id and rQty > 0 then addDelta(id, -rQty, step) end
                                        elseif typ == "DESTROY" then
                                            if id and rQty > 0 then addDelta(id, -rQty, step) end
                                            if type(e.outputs) == "string" and e.outputs ~= "" then
                                                for oidStr, oqStr in e.outputs:gmatch("(%d+):([%d%.]+):%d+") do
                                                    local oid = H.posInt(oidStr)
                                                    local oq = H.posNum(oqStr)
                                                    if oid and oq then addDelta(oid, oq, step) end
                                                end
                                            elseif type(e.outputs) == "table" then
                                                for _, outRec in ipairs(e.outputs) do
                                                    if type(outRec) == "table" then
                                                        local oid = H.posInt(outRec.itemID or outRec[1])
                                                        local oq = H.posNum(outRec.qty or outRec[2])
                                                        if oid and oq then addDelta(oid, oq, step) end
                                                    end
                                                end
                                            end
                                        elseif typ == "WRIT_TURNIN" then
                                            if id then addDelta(id, -max(1, rQty), step) end
                                            local reqID = H.posInt(e.reqItemID)
                                            local reqQty = H.posNum(e.reqQty)
                                            if reqID and reqQty then addDelta(reqID, -reqQty, step) end
                                        elseif typ == "CRATE_TURNIN" then
                                            if id then addDelta(id, -max(1, rQty), step) end
                                            if type(e.bundleInputs) == "string" and e.bundleInputs ~= "" then
                                                for bidStr, bqStr in e.bundleInputs:gmatch("(%d+):([%d%.]+)") do
                                                    local bid = H.posInt(bidStr)
                                                    local bq = H.posNum(bqStr)
                                                    if bid and bq then addDelta(bid, -bq, step) end
                                                end
                                            end
                                        elseif typ == "POUCH_MONEY" then
                                            if id then addDelta(id, -max(1, rQty), step) end
                                        elseif typ == "MAIL_ITEM" then
                                            if id and rQty > 0 and e.internal ~= true and e.isInternal ~= true and e.sameAccount ~= true then
                                                if e.direction == "in" then
                                                    addDelta(id, rQty, step)
                                                elseif e.direction == "out" and e.serviceRole ~= "output_out" then
                                                    addDelta(id, -rQty, step)
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end)
        end
        if rootLoot and #idList > 0 then
            for day, byChar in pairs(rootLoot) do
                if type(day) == "string" and day ~= archiveDay and day >= fromDayStr and day <= toDayStr and type(byChar) == "table" then
                    local dAbs = dayKeyToAbsDay(day)
                    if dAbs then
                        local lootTs = (day == todayLocalKey) and endTs or min(endTs, dAbs * 86400 + 43200)
                        local bucket = isHourly and floor(lootTs / 3600) or dAbs
                        local step = bucket - firstIdx + 1
                        if step >= 1 and step <= count then
                            for char, counters in pairs(byChar) do
                                local cEcon = (Store and Store.DeriveEcon and char and Store.DeriveEcon(char)) or nil
                                if (not cEcon or cEcon == econKey) and type(counters) == "table" then
                                    for key, q in pairs(counters) do
                                        local idStr = type(key) == "string" and key:match("^(%d+)|")
                                        local iid = H.posInt(idStr or key)
                                        local nq = H.posNum(q)
                                        if iid and nq then
                                            addDelta(iid, nq, step)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        if canCache and econBucket and subKey then
            econBucket.entries[subKey] = deltaAt
            econBucket.order[#econBucket.order + 1] = subKey
            if #econBucket.order > 6 then
                local oldest = table.remove(econBucket.order, 1)
                if oldest then econBucket.entries[oldest] = nil end
            end
        end
    end

    for id, curQty in pairs(trackedMap) do
        local qArr = qtyAt[id]
        local dArr = deltaAt[id]
        local rawQty = curQty
        qArr[count] = max(0, rawQty)
        for step = count, 2, -1 do
            local d = dArr and dArr[step] or 0
            rawQty = rawQty - d
            qArr[step - 1] = max(0, rawQty)
        end
    end
    return qtyAt, deltaAt
end

local function normalizeTimeframeKey(timeframeKey)
    for _, spec in ipairs(M.TIMEFRAMES) do
        if spec.key == timeframeKey then return spec.key end
    end
    return "7d"
end

function M.BuildReturnSeries(openRows, timeframeKey, econKey, applyAHCut, nowOverride)
    local tf = normalizeTimeframeKey(timeframeKey)
    local econ = H.resolveEcon(econKey)
    local tNow = H.nowSec(nowOverride)
    local curDay = floor(tNow / 86400)
    local cutRate = H.getAHCut(econ)
    local mult = (applyAHCut ~= false) and (1.0 - cutRate) or 1.0

    local pricedRows = {}
    local totalGakCost = 0
    local hasGakCovered = false
    local totalCurrentVal = 0
    local totalCurrentGross = 0
    local totalGakCoveredCurVal = 0
    local minEarliest = nil
    for _, r in ipairs(openRows or {}) do
        if (r.qty or 0) > 0 and (r.ahUnit or 0) > 0 then
            local byDay, byHour, earliestDay, hasHist = collectItemPriceHistory(r.itemID, econ, r.ahUnit, curDay, tNow)
            if earliestDay and (not minEarliest or earliestDay < minEarliest) then
                minEarliest = earliestDay
            end
            pricedRows[#pricedRows + 1] = {
                row = r,
                byDay = byDay,
                byHour = byHour,
                earliestDay = earliestDay,
                hasHist = hasHist,
            }
            totalCurrentVal = totalCurrentVal + (r.netValue or 0)
            totalCurrentGross = totalCurrentGross + (r.grossValue or 0)
            if r.investedCost ~= nil and r.investedCost >= 0 then
                hasGakCovered = true
                totalGakCost = totalGakCost + r.investedCost
                totalGakCoveredCurVal = totalGakCoveredCurVal + (r.netValue or 0)
            end
        end
    end

    if #pricedRows == 0 then
        return {
            mode = "return",
            timeframe = tf,
            points = {},
            hasHistory = false,
            returnBasisMode = "twr",
            headlineReturnPct = 0,
            headlineProfitCopper = 0,
            minRet = 0,
            maxRet = 0,
            maxAbsBarRet = 0,
        }
    end

    local isHourly, count, firstIdx, lastIdx = computeSeriesBounds(tf, false, minEarliest, tNow)
    local anyHistory = false
    local seriesPerItem = {}
    for _, item in ipairs(pricedRows) do
        if item.hasHist then anyHistory = true end
        local mapTbl = isHourly and item.byHour or item.byDay
        seriesPerItem[#seriesPerItem + 1] = {
            row = item.row,
            prices = buildFilledPrices(mapTbl, firstIdx, lastIdx, item.row.ahUnit),
        }
    end

    local qtyAt = collectTrackedQtyHistory(openRows, econ, firstIdx, lastIdx, isHourly, tNow)

    local rawTotals, rawGross, rawGakSubset, rawGakCost = {}, {}, {}, {}
    local stepProfits, stepReturns, gakStepProfits = {}, {}, {}
    for step = 1, count do
        local netSum, grossSum, gakSubSum, gakCostSum = 0, 0, 0, 0
        local prevMkt, curMkt = 0, 0
        local gakPrevMkt, gakCurMkt = 0, 0
        for _, item in ipairs(seriesPerItem) do
            local r = item.row
            local qArr = qtyAt[r.itemID]
            local qCur = (qArr ~= nil and qArr[step] ~= nil) and qArr[step] or (r.qty or 0)
            local unitP = item.prices[step] or r.ahUnit or 0
            grossSum = grossSum + floor(qCur * unitP + 0.5)
            local nv = floor(qCur * unitP * mult + 0.5)
            netSum = netSum + nv
            local hasRowGak = (r.investedCost ~= nil and r.investedCost >= 0)
            if hasRowGak then
                gakSubSum = gakSubSum + nv
                local unitGak = (r.gak and r.gak > 0) and r.gak
                    or ((r.qty and r.qty > 0) and (r.investedCost / r.qty) or 0)
                if qCur > 0 and unitGak > 0 then
                    gakCostSum = gakCostSum + floor(qCur * unitGak + 0.5)
                end
            end
            if step >= 2 then
                local qPrev = (qArr ~= nil and qArr[step - 1] ~= nil) and qArr[step - 1] or qCur
                if qPrev > 0 then
                    local prevP = item.prices[step - 1] or unitP
                    local prevNV = floor(qPrev * prevP * mult + 0.5)
                    local curNV = floor(qPrev * unitP * mult + 0.5)
                    prevMkt = prevMkt + prevNV
                    curMkt = curMkt + curNV
                    if hasRowGak then
                        gakPrevMkt = gakPrevMkt + prevNV
                        gakCurMkt = gakCurMkt + curNV
                    end
                end
            end
        end
        rawTotals[step] = netSum
        rawGross[step] = grossSum
        rawGakSubset[step] = gakSubSum
        rawGakCost[step] = gakCostSum
        if step == 1 then
            stepProfits[step] = 0
            stepReturns[step] = 0
            gakStepProfits[step] = 0
        else
            local sp = curMkt - prevMkt
            stepProfits[step] = sp
            stepReturns[step] = (prevMkt > 0) and (sp / prevMkt * 100) or 0
            gakStepProfits[step] = gakCurMkt - gakPrevMkt
        end
    end
    rawTotals[count] = totalCurrentVal
    rawGross[count] = totalCurrentGross
    if hasGakCovered then
        rawGakSubset[count] = totalGakCoveredCurVal
        rawGakCost[count] = totalGakCost
    end

    local useGakBasis = (tf == "all" and hasGakCovered and totalGakCost > 0)
    local returnBasisMode = useGakBasis and "gak" or "twr"
    local points = {}
    local minRet, maxRet = nil, nil
    local maxAbsBarRet = 0
    local cumFactor = 1.0
    local cumProfit = 0

    for step = 1, count do
        local ts = isHourly and ((firstIdx + step - 1) * 3600) or ((firstIdx + step - 1) * 86400)
        local lbl = formatBucketLabel(ts, isHourly, count, step)
        local retPct, profitCopper, stepRetDelta, stepProfitCopper
        if useGakBasis then
            local stepGakCost = rawGakCost[step] or 0
            local stepGakSub = rawGakSubset[step] or 0
            if stepGakCost > 0 then
                profitCopper = stepGakSub - stepGakCost
                retPct = (profitCopper / stepGakCost) * 100
            elseif stepGakSub > 0 then
                profitCopper = stepGakSub
                retPct = 0
            else
                profitCopper = 0
                retPct = 0
            end
            if step == 1 then
                stepProfitCopper = 0
                stepRetDelta = 0
            else
                stepProfitCopper = gakStepProfits[step] or 0
                stepRetDelta = retPct - (points[step - 1].returnPct or 0)
            end
        else
            stepRetDelta = stepReturns[step] or 0
            stepProfitCopper = stepProfits[step] or 0
            if step > 1 then
                cumFactor = cumFactor * (1 + stepRetDelta / 100)
                cumProfit = cumProfit + stepProfitCopper
            end
            retPct = (cumFactor - 1) * 100
            profitCopper = cumProfit
        end
        if abs(stepRetDelta) > maxAbsBarRet then maxAbsBarRet = abs(stepRetDelta) end
        minRet = min(minRet or retPct, retPct)
        maxRet = max(maxRet or retPct, retPct)

        points[step] = {
            index = step,
            ts = ts,
            label = lbl,
            rangeLabel = lbl,
            returnPct = retPct,
            stepReturnDelta = stepRetDelta,
            profitCopper = profitCopper,
            stepProfitCopper = stepProfitCopper,
            stockValue = rawTotals[step] or 0,
            value = rawTotals[step] or 0,
            grossValue = rawGross[step] or 0,
        }
    end

    local lastPt = points[#points]
    return {
        mode = "return",
        timeframe = tf,
        points = points,
        hasHistory = anyHistory,
        returnBasisMode = returnBasisMode,
        headlineReturnPct = lastPt and lastPt.returnPct or 0,
        headlineProfitCopper = lastPt and lastPt.profitCopper or 0,
        minRet = minRet or 0,
        maxRet = maxRet or 0,
        maxAbsBarRet = maxAbsBarRet,
    }
end

local function buildStocksValueSeries(openRows, tf, econKey, requestedScope, usedFallback, applyAHCut, tNow)
    local curDay = floor(tNow / 86400)
    local cutRate = H.getAHCut(econKey)
    local mult = (applyAHCut ~= false) and (1.0 - cutRate) or 1.0
    local pricedRows = {}
    local totalCurrentVal = 0
    local minEarliest = nil
    for _, r in ipairs(openRows or {}) do
        if (r.qty or 0) > 0 and (r.ahUnit or 0) > 0 then
            local byDay, byHour, earliestDay, hasHist = collectItemPriceHistory(r.itemID, econKey, r.ahUnit, curDay, tNow)
            if earliestDay and (not minEarliest or earliestDay < minEarliest) then
                minEarliest = earliestDay
            end
            pricedRows[#pricedRows + 1] = {
                row = r,
                byDay = byDay,
                byHour = byHour,
                hasHist = hasHist,
            }
            totalCurrentVal = totalCurrentVal + (r.netValue or 0)
        end
    end

    if #pricedRows == 0 then
        return {
            mode = "value",
            valueScope = "stocks",
            requestedScope = requestedScope,
            usedFallback = usedFallback == true,
            timeframe = tf,
            points = {},
            hasHistory = false,
            headlineValue = 0,
            headlineValueDelta = 0,
            headlineValuePct = 0,
            minVal = 0,
            maxVal = 0,
        }
    end

    local isHourly, count, firstIdx, lastIdx = computeSeriesBounds(tf, false, minEarliest, tNow)
    local anyHistory = false
    local seriesPerItem = {}
    for _, item in ipairs(pricedRows) do
        if item.hasHist then anyHistory = true end
        local mapTbl = isHourly and item.byHour or item.byDay
        seriesPerItem[#seriesPerItem + 1] = {
            row = item.row,
            prices = buildFilledPrices(mapTbl, firstIdx, lastIdx, item.row.ahUnit),
        }
    end
    local qtyAt, deltaAt = collectTrackedQtyHistory(openRows, econKey, firstIdx, lastIdx, isHourly, tNow)

    local points = {}
    local minVal, maxVal = nil, nil
    for step = 1, count do
        local ts = isHourly and ((firstIdx + step - 1) * 3600) or ((firstIdx + step - 1) * 86400)
        local lbl = formatBucketLabel(ts, isHourly, count, step)
        local val, grossVal, flow = 0, 0, 0
        for _, item in ipairs(seriesPerItem) do
            local r = item.row
            local qArr = qtyAt[r.itemID]
            local dArr = deltaAt[r.itemID]
            local q = (qArr and qArr[step]) or (r.qty or 0)
            local p = item.prices[step] or r.ahUnit or 0
            grossVal = grossVal + floor(q * p + 0.5)
            val = val + floor(q * p * mult + 0.5)
            local dq = dArr and dArr[step] or 0
            if dq ~= 0 then
                flow = flow + floor(dq * p * mult + 0.5)
            end
        end
        if step == count then
            val = totalCurrentVal
        end
        local prevVal = (step > 1) and points[step - 1].value or val
        local stepDelta = val - prevVal
        minVal = min(minVal or val, val)
        maxVal = max(maxVal or val, val)
        points[step] = {
            index = step,
            ts = ts,
            label = lbl,
            rangeLabel = lbl,
            value = val,
            grossValue = grossVal,
            stepValueDelta = stepDelta,
            capitalFlow = flow,
        }
    end

    local startVal = points[1] and points[1].value or 0
    local endVal = points[#points] and points[#points].value or 0
    local delta = endVal - startVal
    local pct = (startVal > 0) and (delta / startVal * 100) or 0
    return {
        mode = "value",
        valueScope = "stocks",
        requestedScope = requestedScope,
        usedFallback = usedFallback == true,
        timeframe = tf,
        points = points,
        hasHistory = anyHistory,
        headlineValue = endVal,
        headlineValueDelta = delta,
        headlineValuePct = pct,
        minVal = minVal or 0,
        maxVal = maxVal or 0,
    }
end

function M.BuildPortfolioValueSeries(openRows, timeframeKey, econKey, valueScope, applyAHCut, nowOverride)
    local tf = normalizeTimeframeKey(timeframeKey)
    local econ = H.resolveEcon(econKey)
    local scope = (valueScope == "stocks") and "stocks" or "total"
    local tNow = H.nowSec(nowOverride)

    if scope == "total" then
        local AM = ns.Analytics and ns.Analytics.Model
        local p = nil
        if AM and type(AM.PortfolioSeries) == "function" then
            local ok, res = pcall(AM.PortfolioSeries, { char = "all", econ = econ, period = "all", now = tNow })
            if ok and type(res) == "table" then p = res end
        end
        local daily = p and type(p.series) == "table" and p.series or {}
        local intraday = p and type(p.intraday) == "table" and p.intraday or {}
        local hasAccountWealth = p ~= nil and ((p.latestTotal or 0) > 0 or #daily > 0 or #intraday > 0)
        if hasAccountWealth then
            local Store = ns.Analytics and ns.Analytics.Store
            local todayLocalKey = H.localDayKey(Store, tNow)
            local todayLocalAbs = dayKeyToAbsDay(todayLocalKey) or floor(tNow / 86400)
            local byDayStr, byAbsDay = {}, {}
            local minSnapDay = nil
            for _, row in ipairs(daily) do
                if type(row) == "table" and type(row.day) == "string" then
                    byDayStr[row.day] = row
                    local ad = dayKeyToAbsDay(row.day)
                    if ad then
                        byAbsDay[ad] = row
                        if not minSnapDay or ad < minSnapDay then minSnapDay = ad end
                    end
                end
            end

            local isHourly = (tf == "24h")
            local count, firstIdx, lastIdx
            if isHourly then
                local curHour = floor(tNow / 3600)
                count = 24
                lastIdx = curHour
                firstIdx = curHour - 23
            else
                local days = 7
                if tf == "14d" then
                    days = 14
                elseif tf == "30d" then
                    days = 30
                elseif tf == "all" then
                    local minDay = (minSnapDay and minSnapDay < (todayLocalAbs - 6)) and minSnapDay or (todayLocalAbs - 6)
                    days = max(7, min(90, todayLocalAbs - minDay + 1))
                end
                count = days
                lastIdx = todayLocalAbs
                firstIdx = todayLocalAbs - days + 1
            end
            local headGold = p.latestGold or 0
            local headItems = p.latestItems or 0
            local headListed = p.latestListed or 0
            local headTotal = p.latestTotal or (headGold + headItems + headListed)
            local points = {}
            local minVal, maxVal = nil, nil

            if isHourly then
                local byHour = {}
                for _, pt in ipairs(intraday) do
                    if type(pt) == "table" and (pt.time or 0) > 0 then
                        local hIdx = floor(pt.time / 3600)
                        byHour[hIdx] = pt
                    end
                end
                local carry = nil
                local firstDayStr = H.localDayKey(Store, firstIdx * 3600)
                for _, row in ipairs(daily) do
                    if row.day <= firstDayStr then
                        carry = row
                    end
                end
                if not carry then
                    for b = firstIdx, lastIdx do
                        if byHour[b] then carry = byHour[b]; break end
                    end
                end
                carry = carry or daily[1] or { gold = headGold, items = headItems, listed = headListed, total = headTotal }
                for step = 1, count do
                    local b = firstIdx + step - 1
                    local ts = b * 3600
                    local lbl = formatBucketLabel(ts, true, count, step)
                    local rec = byHour[b]
                    if rec then carry = rec end
                    local g, it, li, tot
                    if step == count then
                        g, it, li, tot = headGold, headItems, headListed, headTotal
                    else
                        g = (carry and carry.gold) or 0
                        it = (carry and carry.items) or 0
                        li = (carry and carry.listed) or 0
                        tot = (carry and carry.total) or (g + it + li)
                    end
                    local prevVal = (step > 1) and points[step - 1].value or tot
                    local stepDelta = tot - prevVal
                    minVal = min(minVal or tot, tot)
                    maxVal = max(maxVal or tot, tot)
                    points[step] = {
                        index = step,
                        ts = ts,
                        label = lbl,
                        rangeLabel = lbl,
                        value = tot,
                        gold = g,
                        items = it,
                        listed = li,
                        stepValueDelta = stepDelta,
                        capitalFlow = stepDelta,
                    }
                end
            else
                local firstDayStr = H.fmtDate("!%Y-%m-%d", firstIdx * 86400)
                local carry = nil
                for _, row in ipairs(daily) do
                    if row.day <= firstDayStr then
                        carry = row
                    end
                end
                if not carry then
                    carry = daily[1] or { gold = headGold, items = headItems, listed = headListed, total = headTotal }
                end
                for step = 1, count do
                    local dIdx = firstIdx + step - 1
                    local ts = dIdx * 86400
                    local lbl = formatBucketLabel(ts, false, count, step)
                    local dStr = H.fmtDate("!%Y-%m-%d", ts)
                    local rec = byAbsDay[dIdx] or byDayStr[dStr]
                    if step == count and not rec then
                        rec = byDayStr[todayLocalKey]
                    end
                    if rec then carry = rec end
                    local g, it, li, tot
                    if step == count then
                        g, it, li, tot = headGold, headItems, headListed, headTotal
                    else
                        g = (carry and carry.gold) or 0
                        it = (carry and carry.items) or 0
                        li = (carry and carry.listed) or 0
                        tot = (carry and carry.total) or (g + it + li)
                    end
                    local prevVal = (step > 1) and points[step - 1].value or tot
                    local stepDelta = tot - prevVal
                    minVal = min(minVal or tot, tot)
                    maxVal = max(maxVal or tot, tot)
                    points[step] = {
                        index = step,
                        ts = ts,
                        label = lbl,
                        rangeLabel = dStr,
                        value = tot,
                        gold = g,
                        items = it,
                        listed = li,
                        stepValueDelta = stepDelta,
                        capitalFlow = stepDelta,
                    }
                end
            end

            local startVal = points[1] and points[1].value or 0
            local endVal = points[#points] and points[#points].value or headTotal
            local delta = endVal - startVal
            local pct = (startVal > 0) and (delta / startVal * 100) or 0
            return {
                mode = "value",
                valueScope = "total",
                requestedScope = "total",
                usedFallback = false,
                timeframe = tf,
                points = points,
                hasHistory = (#daily > 0 or #intraday > 0),
                headlineValue = endVal,
                headlineValueDelta = delta,
                headlineValuePct = pct,
                minVal = minVal or 0,
                maxVal = maxVal or 0,
                latestGold = headGold,
                latestItems = headItems,
                latestListed = headListed,
            }
        end
        return buildStocksValueSeries(openRows, tf, econ, "total", true, applyAHCut, tNow)
    end

    return buildStocksValueSeries(openRows, tf, econ, "stocks", false, applyAHCut, tNow)
end

function M.BuildPerformanceSeries(openRows, timeframeKey, econKey, applyAHCut, nowOverride, valueScope, chartMode)
    local tf = normalizeTimeframeKey(timeframeKey)
    local tNow = H.nowSec(nowOverride)
    local activeMode = (chartMode == "value") and "value" or "return"
    local retSeries, valSeries = nil, nil
    if activeMode == "value" then
        valSeries = M.BuildPortfolioValueSeries(openRows, tf, econKey, valueScope, applyAHCut, tNow)
    else
        retSeries = M.BuildReturnSeries(openRows, tf, econKey, applyAHCut, tNow)
    end
    local lastRetPt = retSeries and retSeries.points and retSeries.points[#retSeries.points]
    local fallbackVal = lastRetPt and lastRetPt.value or 0
    return {
        timeframe = tf,
        chartMode = activeMode,
        returnSeries = retSeries,
        valueSeries = valSeries,
        points = (retSeries and retSeries.points) or (valSeries and valSeries.points) or {},
        hasHistory = ((retSeries and retSeries.hasHistory == true) or (valSeries and valSeries.hasHistory == true)) or false,
        returnBasisMode = retSeries and retSeries.returnBasisMode or "twr",
        headlineReturnPct = retSeries and retSeries.headlineReturnPct or 0,
        headlineProfitCopper = retSeries and retSeries.headlineProfitCopper or 0,
        headlineValue = valSeries and valSeries.headlineValue or fallbackVal,
        headlineValueDelta = valSeries and valSeries.headlineValueDelta or 0,
        headlineValuePct = valSeries and valSeries.headlineValuePct or 0,
        minVal = valSeries and valSeries.minVal or 0,
        maxVal = valSeries and valSeries.maxVal or 0,
        minRet = retSeries and retSeries.minRet or 0,
        maxRet = retSeries and retSeries.maxRet or 0,
        maxAbsBarRet = retSeries and retSeries.maxAbsBarRet or 0,
        valueScope = (valSeries and valSeries.valueScope) or ((valueScope == "stocks") and "stocks" or "total"),
    }
end

---------------------------------------------------------------------------------------------------
-- Selected Stock Focus Price Series & Portfolio Allocation Insights
---------------------------------------------------------------------------------------------------
function M.BuildItemFocusSeries(row, econKey, timeframeKey, applyAHCut, nowOverride)
    local tf = "7d"
    for _, spec in ipairs(M.TIMEFRAMES) do
        if spec.key == timeframeKey then tf = spec.key; break end
    end
    local econ = H.resolveEcon(econKey)
    local cut = (applyAHCut ~= false)
    local tNow = H.nowSec(nowOverride)

    local id = nil
    local rowObj = nil
    if type(row) == "table" and not H.isSecret(row) then
        id = H.posInt(row.itemID)
        rowObj = row
    elseif type(row) == "number" or type(row) == "string" then
        id = H.posInt(row)
    end
    if not id then
        return {
            itemID = nil,
            name = "",
            timeframe = tf,
            applyAHCut = cut,
            points = {},
            hasHistory = false,
            currentPrice = nil,
            startPrice = nil,
            priceDelta = 0,
            priceDeltaPct = 0,
            gak = nil,
            gakSource = "none",
            breakEvenAH = nil,
            refThreshold = nil,
            vsBreakEven = nil,
            vsBreakEvenPct = nil,
            minPrice = 0,
            maxPrice = 0,
        }
    end

    local name = (rowObj and type(rowObj.name) == "string" and rowObj.name ~= "") and rowObj.name or nil
    if not name then name = H.itemMeta(id) end
    local curUnit = rowObj and H.posInt(rowObj.ahUnit) or nil
    if not curUnit and not (rowObj and rowObj._priceResolved == true) then
        curUnit = M.ResolvePriceAndTrend24h(id, econ, tNow, true)
    end

    local cutRate = H.getAHCut(econ)
    local gak = rowObj and H.nonNegInt(rowObj.gak) or nil
    local gakSource = (rowObj and rowObj.gakSource) or ((gak ~= nil) and "manual" or "none")
    if gak == nil then
        local st = M.GetStore(econ)
        local tEntry = st.tracked[id] or st.tracked[tostring(id)]
        gak, gakSource = M.ResolveGAK(id, econ, tEntry, M.GetItemStatsCache(econ))
    end
    local breakEvenAH = (rowObj and H.posInt(rowObj.breakEvenAH)
            and (rowObj.applyAHCut == nil or rowObj.applyAHCut == cut)
            and (rowObj.ahCutRate == nil or abs(rowObj.ahCutRate - cutRate) < 1e-6))
        and H.posInt(rowObj.breakEvenAH)
        or M.ComputeBreakEven(gak, cut, econ)

    local curDay = floor(tNow / 86400)
    local byDay, byHour, earliestDay, hasHist = collectItemPriceHistory(id, econ, curUnit, curDay, tNow)
    local isHourly, count, firstIdx, lastIdx = computeSeriesBounds(tf, false, earliestDay, tNow)

    local mapTbl = isHourly and byHour or byDay
    local prices = buildFilledPrices(mapTbl, firstIdx, lastIdx, curUnit)

    local anyPos = false
    for i = 1, #prices do
        if (prices[i] or 0) > 0 then anyPos = true; break end
    end
    if not anyPos then
        return {
            itemID = id,
            name = name,
            timeframe = tf,
            applyAHCut = cut,
            ahCutRate = cutRate,
            points = {},
            hasHistory = false,
            currentPrice = curUnit,
            netCurrentPrice = nil,
            startPrice = nil,
            priceDelta = 0,
            priceDeltaPct = 0,
            gak = gak,
            gakSource = gakSource,
            breakEvenAH = breakEvenAH,
            refThreshold = breakEvenAH,
            vsBreakEven = nil,
            vsBreakEvenPct = nil,
            vsGak = nil,
            vsGakPct = nil,
            minPrice = 0,
            maxPrice = 0,
        }
    end

    local points = {}
    local minPrice, maxPrice = nil, nil
    local focusMult = cut and (1.0 - cutRate) or 1.0
    for step = 1, count do
        local p = prices[step] or curUnit or 0
        local ts = isHourly and ((firstIdx + step - 1) * 3600) or ((firstIdx + step - 1) * 86400)
        local lbl = formatBucketLabel(ts, isHourly, count, step)
        local vsBE = (breakEvenAH and breakEvenAH > 0 and p > 0) and (p - breakEvenAH) or nil
        local vsBEPct = (vsBE ~= nil and breakEvenAH > 0) and (vsBE / breakEvenAH * 100) or nil
        local netP = (p > 0) and floor(p * focusMult + 0.5) or 0
        local vsG = (gak ~= nil and netP > 0) and (netP - gak) or nil
        local vsGPct = (vsG ~= nil and gak ~= nil and gak > 0) and (vsG / gak * 100) or nil
        minPrice = min(minPrice or p, p)
        maxPrice = max(maxPrice or p, p)
        points[step] = {
            index = step,
            ts = ts,
            label = lbl,
            rangeLabel = lbl,
            price = p,
            value = p,
            aboveBE = (breakEvenAH and breakEvenAH > 0) and (p >= breakEvenAH) or nil,
            vsBreakEven = vsBE,
            vsBreakEvenPct = vsBEPct,
            aboveGak = (gak ~= nil and netP > 0) and (netP >= gak) or nil,
            vsGak = vsG,
            vsGakPct = vsGPct,
        }
    end

    local startPrice = points[1] and points[1].price or 0
    local endPrice = points[#points] and points[#points].price or (curUnit or 0)
    local hasLiveCur = (curUnit ~= nil and curUnit > 0)
    local livePrice = hasLiveCur and curUnit or nil
    local priceDelta = endPrice - startPrice
    local priceDeltaPct = (startPrice > 0) and (priceDelta / startPrice * 100) or 0
    local vsBreakEven = (hasLiveCur and breakEvenAH and breakEvenAH > 0) and (curUnit - breakEvenAH) or nil
    local vsBreakEvenPct = (vsBreakEven ~= nil and breakEvenAH > 0) and (vsBreakEven / breakEvenAH * 100) or nil
    local netCurrentPrice = hasLiveCur and floor(curUnit * focusMult + 0.5) or nil
    local vsGak = (hasLiveCur and gak ~= nil) and (netCurrentPrice - gak) or nil
    local vsGakPct = (vsGak ~= nil and gak ~= nil and gak > 0) and (vsGak / gak * 100) or nil
    local refThreshold = (gak ~= nil and gak > 0) and gak or startPrice

    return {
        itemID = id,
        name = name,
        timeframe = tf,
        applyAHCut = cut,
        ahCutRate = cutRate,
        points = points,
        hasHistory = hasHist,
        currentPrice = livePrice,
        netCurrentPrice = netCurrentPrice,
        startPrice = startPrice,
        priceDelta = priceDelta,
        priceDeltaPct = priceDeltaPct,
        gak = gak,
        gakSource = gakSource,
        breakEvenAH = breakEvenAH,
        refThreshold = refThreshold,
        vsBreakEven = vsBreakEven,
        vsBreakEvenPct = vsBreakEvenPct,
        vsGak = vsGak,
        vsGakPct = vsGakPct,
        minPrice = minPrice or 0,
        maxPrice = maxPrice or 0,
    }
end

function M.ComputePortfolioInsights(openRows, summary)
    summary = type(summary) == "table" and summary or {}
    local valued = {}
    local totalVal = 0
    for _, r in ipairs(openRows or {}) do
        local v = (r and r.netValue) or 0
        if v > 0 then
            valued[#valued + 1] = r
            totalVal = totalVal + v
        end
    end
    tsort(valued, function(a, b)
        if (a.netValue or 0) ~= (b.netValue or 0) then
            return (a.netValue or 0) > (b.netValue or 0)
        end
        return (a.itemID or 0) < (b.itemID or 0)
    end)

    local slices = {}
    if totalVal > 0 then
        local topLimit = min(5, #valued)
        local topSum = 0
        for i = 1, topLimit do
            local r = valued[i]
            local v = r.netValue or 0
            topSum = topSum + v
            slices[#slices + 1] = {
                itemID = r.itemID,
                name = r.name,
                icon = r.icon,
                quality = r.quality,
                qty = r.qty or 0,
                value = v,
                pct = (v / totalVal) * 100,
                isOther = false,
                row = r,
            }
        end
        if #valued > topLimit then
            local otherVal = max(0, totalVal - topSum)
            if otherVal > 0 then
                slices[#slices + 1] = {
                    itemID = nil,
                    name = "Other",
                    count = #valued - topLimit,
                    value = otherVal,
                    pct = (otherVal / totalVal) * 100,
                    isOther = true,
                }
            end
        end
    end

    local bestDay, worstDay = nil, nil
    local bestPL, worstPL = nil, nil
    for _, r in ipairs(openRows or {}) do
        if r.dayDeltaPct ~= nil and r.dayDelta ~= nil then
            if r.dayDelta > 0 and (not bestDay or r.dayDeltaPct > bestDay.pct or (r.dayDeltaPct == bestDay.pct and r.dayDelta > bestDay.delta)) then
                bestDay = { itemID = r.itemID, name = r.name, pct = r.dayDeltaPct, delta = r.dayDelta, metric = "24h", row = r }
            end
            if r.dayDelta < 0 and (not worstDay or r.dayDeltaPct < worstDay.pct or (r.dayDeltaPct == worstDay.pct and r.dayDelta < worstDay.delta)) then
                worstDay = { itemID = r.itemID, name = r.name, pct = r.dayDeltaPct, delta = r.dayDelta, metric = "24h", row = r }
            end
        end
        if r.totalPLPct ~= nil and r.totalPL ~= nil then
            if r.totalPL > 0 and (not bestPL or r.totalPLPct > bestPL.pct or (r.totalPLPct == bestPL.pct and r.totalPL > bestPL.delta)) then
                bestPL = { itemID = r.itemID, name = r.name, pct = r.totalPLPct, delta = r.totalPL, metric = "pl", row = r }
            end
            if r.totalPL < 0 and (not worstPL or r.totalPLPct < worstPL.pct or (r.totalPLPct == worstPL.pct and r.totalPL < worstPL.delta)) then
                worstPL = { itemID = r.itemID, name = r.name, pct = r.totalPLPct, delta = r.totalPL, metric = "pl", row = r }
            end
        end
    end

    local grossVal = summary.totalGrossValue or totalVal
    local netVal = summary.totalValue or totalVal
    local cutOn = (summary.applyAHCut ~= false)
    local cutRate = H.safeNum(summary.ahCutRate, nil)
    if not (cutRate and cutRate > 0 and cutRate < 0.99) then
        cutRate = H.getAHCut(summary.econ)
    end
    local feeDrag = cutOn and max(0, grossVal - netVal) or 0
    local potentialFeeDrag = floor(grossVal * cutRate + 0.5)

    return {
        slices = slices,
        totalValue = totalVal,
        topGainer = bestDay or bestPL,
        topLoser = worstDay or worstPL,
        topGainer24h = bestDay,
        topLoser24h = worstDay,
        topGainerAll = bestPL,
        topLoserAll = worstPL,
        ahFeeDrag = feeDrag,
        potentialFeeDrag = potentialFeeDrag,
        applyAHCut = cutOn,
        ahCutRate = cutRate,
    }
end

---------------------------------------------------------------------------------------------------
-- Snapshot Builder, Filtering, Sorting & Portfolio Candidate Picker
---------------------------------------------------------------------------------------------------
local function readItemStatsCache(econKey)
    local cache = {}
    local AM = ns.Analytics and ns.Analytics.Model
    if not (AM and type(AM.Compute) == "function") then
        return cache
    end
    local ok, res = pcall(AM.Compute, "items", { char = "all", econ = econKey, period = "all", knownCostOnly = false })
    if ok and type(res) == "table" and type(res.rows) == "table" then
        for _, r in ipairs(res.rows) do
            local id = H.posInt(r and r.itemID)
            if id then cache[id] = r end
        end
    end
    return cache
end

function M.InvalidatePriceHistory(econKey)
    if type(econKey) == "string" and econKey ~= "" then
        M._priceHistCache[econKey] = nil
    else
        for k in pairs(M._priceHistCache) do
            M._priceHistCache[k] = nil
        end
    end
end

function M.Invalidate(econKey)
    if type(econKey) == "string" and econKey ~= "" then
        M._statsCache[econKey] = nil
        M._statsCacheVer[econKey] = nil
        M._priceHistCache[econKey] = nil
        M._qtyHistCache[econKey] = nil
    else
        for k in pairs(M._statsCache) do
            M._statsCache[k] = nil
        end
        for k in pairs(M._statsCacheVer) do
            M._statsCacheVer[k] = nil
        end
        for k in pairs(M._priceHistCache) do
            M._priceHistCache[k] = nil
        end
        for k in pairs(M._qtyHistCache) do
            M._qtyHistCache[k] = nil
        end
        M._spellOutIdx = nil
        M._spellOutSrc = nil
        M._spellOutLen = nil
    end
end

function M.GetItemStatsCache(econKey, forceRefresh)
    local econ = H.resolveEcon(econKey)
    local Store = ns.Analytics and ns.Analytics.Store
    local curVer = nil
    if Store then
        local invVer = (ns.Analytics and ns.Analytics.Inventory and ns.Analytics.Inventory.version) or 0
        local dayKey = (type(Store.DayKey) == "function" and Store.DayKey()) or ""
        if Store.version ~= nil then
            curVer = tostring(Store.accountingVersion or Store.version) .. ":" .. tostring(invVer) .. ":" .. tostring(dayKey)
        elseif Store.accountingVersion ~= nil then
            curVer = "nil:" .. tostring(Store.accountingVersion) .. ":" .. tostring(invVer) .. ":" .. tostring(dayKey)
        end
    end
    local cached = M._statsCache[econ]
    if not forceRefresh and type(cached) == "table" and curVer ~= nil then
        local cachedVer = M._statsCacheVer[econ]
        if cachedVer == curVer then
            return cached
        end
    end
    local fresh = readItemStatsCache(econ)
    M._statsCache[econ] = fresh
    M._statsCacheVer[econ] = curVer
    return fresh
end

local function buildSnapshotInner(st, econ, opts)
    local tNow = H.nowSec(opts.now)
    local applyAHCut
    if opts.applyAHCut ~= nil then
        applyAHCut = (opts.applyAHCut ~= false)
    else
        applyAHCut = (st.applyAHCut ~= false)
    end
    local ahCutRate = H.getAHCut(econ)
    local timeframe = opts.timeframe or st.timeframe or "7d"
    local counts = type(opts.counts) == "table" and opts.counts or nil
    local itemStatsCache = opts.itemStatsCache or M.GetItemStatsCache(econ, opts.forceRefresh)

    local rows = {}
    local openRows = {}
    local totalValue, totalGrossValue = 0, 0
    local totalInvestedCost, pricedWithGAKValue = 0, 0
    local hasPricedWithGAK = false
    local dayDeltaSum, dayBaseSum = 0, 0
    local hasDayDelta = false
    local openCount, closedCount, missingGAKCount = 0, 0, 0

    local trackedIDs, seenTracked = {}, {}
    for rawID, entry in pairs(st.tracked or {}) do
        local id = H.posInt(rawID)
        if id and not seenTracked[id] and type(entry) == "table" and entry.enabled ~= false then
            seenTracked[id] = true
            trackedIDs[#trackedIDs + 1] = { id = id, entry = entry }
        end
    end
    tsort(trackedIDs, function(a, b) return a.id < b.id end)

    for _, spec in ipairs(trackedIDs) do
        local id, tEntry = spec.id, spec.entry
        local name, icon, quality = H.itemMeta(id)
        local qty, breakdown = M.ResolveInventoryBreakdown(id, econ, counts, name)
        local ahUnit, startUnit24h = M.ResolvePriceAndTrend24h(id, econ, tNow)
        local gak, gakSource = M.ResolveGAK(id, econ, tEntry, itemStatsCache)
        local metrics = M.ComputePositionMetrics({
            qty = qty,
            ahUnit = ahUnit,
            gak = gak,
            gakSource = gakSource,
            startUnit24h = startUnit24h,
            applyAHCut = applyAHCut,
            econKey = econ,
            ahCutRate = ahCutRate,
        })
        local itemStat = itemStatsCache[id]
        local realizedProfit = itemStat and H.safeNum(itemStat.profit, nil) or nil

        local row = {
            itemID = id,
            name = name,
            nameLower = strlower(tostring(name or "")),
            icon = icon,
            quality = quality,
            qty = metrics.qty,
            breakdown = breakdown,
            ahUnit = metrics.ahUnit,
            _priceResolved = true,
            startUnit24h = startUnit24h,
            gak = metrics.gak,
            gakSource = metrics.gakSource,
            manualGAK = H.nonNegInt(tEntry.manualGAK),
            breakEvenAH = metrics.breakEvenAH,
            grossValue = metrics.grossValue,
            netValue = metrics.netValue,
            ahFeeTotal = metrics.ahFeeTotal,
            investedCost = metrics.investedCost,
            totalPL = metrics.totalPL,
            totalPLPct = metrics.totalPLPct,
            dayDelta = metrics.dayDelta,
            dayBase = metrics.dayBase,
            dayDeltaPct = metrics.dayDeltaPct,
            isOpen = metrics.isOpen,
            applyAHCut = applyAHCut,
            ahCutRate = ahCutRate,
            realizedProfit = realizedProfit,
            addedAt = tEntry.addedAt or 0,
        }
        rows[#rows + 1] = row

        if row.isOpen then
            openCount = openCount + 1
            openRows[#openRows + 1] = row
            totalValue = totalValue + (row.netValue or 0)
            totalGrossValue = totalGrossValue + (row.grossValue or 0)
            if row.investedCost ~= nil and (row.ahUnit or 0) > 0 then
                hasPricedWithGAK = true
                totalInvestedCost = totalInvestedCost + row.investedCost
                pricedWithGAKValue = pricedWithGAKValue + (row.netValue or 0)
            elseif row.gak == nil then
                missingGAKCount = missingGAKCount + 1
            end
            if row.dayDelta ~= nil and row.dayBase ~= nil then
                dayDeltaSum = dayDeltaSum + row.dayDelta
                dayBaseSum = dayBaseSum + row.dayBase
                hasDayDelta = true
            end
        else
            closedCount = closedCount + 1
        end
    end

    local totalPL = hasPricedWithGAK and (pricedWithGAKValue - totalInvestedCost) or nil
    local totalPLPct = (totalPL ~= nil and totalInvestedCost > 0) and (totalPL / totalInvestedCost * 100) or nil
    local dayDeltaPct = (hasDayDelta and dayBaseSum > 0) and (dayDeltaSum / dayBaseSum * 100) or nil

    local summary = {
        totalValue = totalValue,
        totalGrossValue = totalGrossValue,
        totalInvestedCost = totalInvestedCost,
        pricedWithGAKValue = pricedWithGAKValue,
        totalPL = totalPL,
        totalPLPct = totalPLPct,
        dayDelta = hasDayDelta and dayDeltaSum or nil,
        dayBase = hasDayDelta and dayBaseSum or nil,
        dayDeltaPct = dayDeltaPct,
        openCount = openCount,
        closedCount = closedCount,
        trackedCount = #rows,
        missingGAKCount = missingGAKCount,
        applyAHCut = applyAHCut,
        ahCutRate = ahCutRate,
        econ = econ,
    }
    local valueScope = opts.valueScope or st.valueScope or "total"
    local chartMode = opts.chartMode or st.chartMode or "return"
    local chart = M.BuildPerformanceSeries(openRows, timeframe, econ, applyAHCut, tNow, valueScope, chartMode)
    local insights = M.ComputePortfolioInsights(openRows, summary)

    return {
        econ = econ,
        applyAHCut = applyAHCut,
        ahCutRate = ahCutRate,
        timeframe = timeframe,
        overviewPeriod = st.overviewPeriod,
        valueScope = valueScope,
        chartMode = chartMode,
        now = tNow,
        rows = rows,
        openRows = openRows,
        chart = chart,
        summary = summary,
        insights = insights,
    }
end

function M.BuildSnapshot(opts)
    opts = type(opts) == "table" and opts or {}
    local st, econ = M.GetStore(opts.econKey)
    return H.withEval(econ, buildSnapshotInner, st, econ, opts)
end

function M.FilterAndSortRows(rows, opts)
    opts = type(opts) == "table" and opts or {}
    local status = opts.statusFilter or "open"
    local search = opts.search or ""
    local col = opts.sortCol or "value"
    local asc = (opts.sortAsc == true)
    local period = (opts.overviewPeriod == "all") and "all" or "24h"

    local out = {}
    local lowByRow = {}
    for _, r in ipairs(rows or {}) do
        local statusOK = (status == "all")
            or (status == "open" and r.isOpen)
            or (status == "closed" and not r.isOpen)
        if statusOK and H.matchesSearch(r.name, search) then
            out[#out + 1] = r
            lowByRow[r] = (type(r.nameLower) == "string") and r.nameLower or strlower(tostring(r.name or ""))
        end
    end

    local function valFor(r)
        if col == "name" then return lowByRow[r] end
        if col == "qty" then return r.qty or 0 end
        if col == "priceQty" then return r.ahUnit or -1 end
        if col == "gak" then return r.gak end
        if col == "profit" then return (period == "all") and r.totalPL or r.dayDelta end
        if col == "dayDelta" then return r.dayDelta end
        if col == "totalPL" then return r.totalPL end
        return r.netValue or 0
    end

    tsort(out, function(a, b)
        local va, vb = valFor(a), valFor(b)
        if va == nil and vb == nil then
            local na, nb = lowByRow[a], lowByRow[b]
            if na ~= nb then return na < nb end
            if (a.itemID or 0) ~= (b.itemID or 0) then return (a.itemID or 0) < (b.itemID or 0) end
            return tostring(a.key or "") < tostring(b.key or "")
        elseif va == nil then
            return false
        elseif vb == nil then
            return true
        end
        if va ~= vb then
            if asc then return va < vb else return va > vb end
        end
        if (a.netValue or 0) ~= (b.netValue or 0) then
            return (a.netValue or 0) > (b.netValue or 0)
        end
        if (a.itemID or 0) ~= (b.itemID or 0) then
            return (a.itemID or 0) < (b.itemID or 0)
        end
        return tostring(a.key or "") < tostring(b.key or "")
    end)
    return out
end

local function buildRawCandidatesInner(st, econ, opts)
    local applyAHCut
    if opts.applyAHCut ~= nil then
        applyAHCut = (opts.applyAHCut ~= false)
    else
        applyAHCut = (st.applyAHCut ~= false)
    end
    local cutRate = H.getAHCut(econ)
    local mult = applyAHCut and (1.0 - cutRate) or 1.0
    local counts = type(opts.counts) == "table" and opts.counts or nil
    local scope = opts.scope -- nil/"all" | "portfolio" | "tracked" | "watchlist"
    local itemStatsCache = opts.itemStatsCache or M.GetItemStatsCache(econ, opts.forceRefresh)

    local idSet = {}
    local invQtyByID = {}
    local inWatchlist = {}

    local inv = ns.Analytics and ns.Analytics.Inventory
    if inv and type(inv.GetAllItems) == "function" then
        local ok, allInv = pcall(inv.GetAllItems, { econ = econ })
        if ok and type(allInv) == "table" then
            for _, item in ipairs(allInv) do
                local id = H.posInt(item and item.itemID)
                local q = item and (H.nonnegNum(item.total) or 0) or 0
                if id and q > 0 then
                    idSet[id] = true
                    invQtyByID[id] = max(invQtyByID[id] or 0, floor(q + 0.5))
                end
            end
        end
    end

    if counts then
        for k, q in pairs(counts) do
            if not H.isSecret(k) and not H.isSecret(q) then
                local id = H.posInt(k)
                if not id and type(k) == "string" then
                    if type(ns.ITEM_IDS_BY_NAME) == "table" then id = H.posInt(ns.ITEM_IDS_BY_NAME[k]) end
                    if not id and ns.app and type(ns.app.itemIDs) == "table" then id = H.posInt(ns.app.itemIDs[k]) end
                end
                if id and (H.nonnegNum(q) or 0) > 0 then
                    idSet[id] = true
                    invQtyByID[id] = max(invQtyByID[id] or 0, floor(q + 0.5))
                end
            end
        end
    end

    for k, entry in pairs(st.tracked or {}) do
        local id = H.posInt(k)
        if id and type(entry) == "table" and entry.enabled ~= false then
            idSet[id] = true
        end
    end

    if scope == nil or scope == "all" or scope == "watchlist" then
        local gotWatchlistEntries = false
        local wl = ns.Watchlist
        if wl and type(wl.GetEntries) == "function" then
            local okW, entries = pcall(wl.GetEntries)
            if okW and type(entries) == "table" then
                gotWatchlistEntries = true
                local bySpell = type(ns.RECIPES_BY_SPELL) == "table" and ns.RECIPES_BY_SPELL or nil
                local spellOutIdx = nil
                for _, v in ipairs(entries) do
                    if type(v) == "table" and not H.isSecret(v) then
                        local id = H.posInt(v.itemID or v.outputItemID)
                        if not id then
                            local sp = H.posInt(v.spellID)
                            if sp then
                                local rec = bySpell and bySpell[sp] or nil
                                if type(rec) == "table" then
                                    id = H.posInt(rec.outputItemID)
                                else
                                    if not spellOutIdx then spellOutIdx = H.ensureSpellOutputIndex() end
                                    id = spellOutIdx[sp]
                                end
                            end
                        end
                        if id then
                            idSet[id] = true
                            inWatchlist[id] = true
                        end
                    end
                end
            end
        end

        if not gotWatchlistEntries then
            local db = _G.MerchantMasterDB
            if type(db) == "table" and type(db.watchlist) == "table" then
                local wlTbl = (type(db.watchlist.items) == "table") and db.watchlist.items or db.watchlist
                for k, v in pairs(wlTbl) do
                    if not H.isSecret(k) and not H.isSecret(v) and k ~= "version" and k ~= "items" then
                        local id = H.posInt(k)
                        if not id and type(v) == "table" then
                            id = H.posInt(v.itemID or v.outputItemID)
                        end
                        if not id and type(k) == "string" then
                            id = H.posInt(k:match("^item:(%d+)$"))
                        end
                        if id and v then
                            idSet[id] = true
                            inWatchlist[id] = true
                        end
                    end
                end
            end
        end
    end

    local out = {}
    for id in pairs(idSet) do
        local name, icon, quality = H.itemMeta(id)
        local qty = invQtyByID[id]
        if qty == nil then
            qty = M.ResolveInventoryBreakdown(id, econ, counts, name)
        end
        local tracked = M.IsTracked(id, econ)
        local wl = (inWatchlist[id] == true)
        local keep = (scope == nil or scope == "all")
            or (scope == "portfolio" and (qty > 0 or tracked))
            or (scope == "tracked" and tracked)
            or (scope == "watchlist" and wl)
        if keep then
            local ahUnit = M.ResolvePriceAndTrend24h(id, econ, nil, true)
            local netValue = (qty > 0 and ahUnit and ahUnit > 0) and floor(qty * ahUnit * mult + 0.5) or 0
            local tEntry = st.tracked[id] or st.tracked[tostring(id)]
            local gak, gakSource = M.ResolveGAK(id, econ, tEntry, itemStatsCache)
            out[#out + 1] = {
                itemID = id,
                name = name,
                nameLower = strlower(tostring(name or "")),
                icon = icon,
                quality = quality,
                qty = qty or 0,
                ahUnit = ahUnit,
                netValue = netValue,
                gak = gak,
                gakSource = gakSource,
                tracked = tracked,
                inWatchlist = wl,
                inPortfolio = (qty or 0) > 0,
            }
        end
    end

    tsort(out, function(a, b)
        if (a.netValue or 0) ~= (b.netValue or 0) then
            return (a.netValue or 0) > (b.netValue or 0)
        end
        if (a.qty or 0) ~= (b.qty or 0) then
            return (a.qty or 0) > (b.qty or 0)
        end
        local na, nb = a.nameLower or "", b.nameLower or ""
        if na ~= nb then return na < nb end
        if (a.itemID or 0) ~= (b.itemID or 0) then return (a.itemID or 0) < (b.itemID or 0) end
        return tostring(a.key or "") < tostring(b.key or "")
    end)
    return out
end

function M.BuildRawCandidates(opts)
    opts = type(opts) == "table" and opts or {}
    local st, econ = M.GetStore(opts.econKey)
    return H.withEval(econ, buildRawCandidatesInner, st, econ, opts)
end

function M.FilterCandidates(raw, opts)
    opts = type(opts) == "table" and opts or {}
    local scope = opts.scope
    local search = opts.search or ""
    local out = {}
    for i = 1, #(raw or {}) do
        local c = raw[i]
        if type(c) == "table" then
            local scopeOK = (not scope or scope == "all")
                or (scope == "portfolio" and ((c.qty or 0) > 0 or c.inPortfolio == true or c.tracked == true))
                or (scope == "tracked" and c.tracked == true)
                or (scope == "watchlist" and c.inWatchlist == true)
            if scopeOK and H.matchesSearch(c.name, search) then
                out[#out + 1] = c
            end
        end
    end
    return out
end

function M.BuildPortfolioCandidates(opts)
    opts = type(opts) == "table" and opts or {}
    local scope = opts.scope or "portfolio"
    local raw = M.BuildRawCandidates({
        econKey = opts.econKey,
        counts = opts.counts,
        scope = scope,
        applyAHCut = opts.applyAHCut,
        itemStatsCache = opts.itemStatsCache,
        forceRefresh = opts.forceRefresh,
    })
    return M.FilterCandidates(raw, { search = opts.search })
end
