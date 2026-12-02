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

M.TIMEFRAMES = {
    { key = "24h", label = "24H", days = 1 },
    { key = "7d",  label = "7D",  days = 7 },
    { key = "14d", label = "14D", days = 14 },
    { key = "30d", label = "30D", days = 30 },
    { key = "all", label = "ALL", days = 90 },
}

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local tsort = table.sort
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
    if not H.isSecret(econOverride) and type(econOverride) == "string" and econOverride ~= "" then
        return econOverride
    end
    if type(ns.DetectActiveEconomy) == "function" then
        local ok, e = pcall(ns.DetectActiveEconomy)
        if ok and not H.isSecret(e) and type(e) == "string" and e ~= "" then
            return e
        end
    end
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.CurrentCharAndEcon) == "function" then
        local ok, _, e = pcall(Store.CurrentCharAndEcon)
        if ok and not H.isSecret(e) and type(e) == "string" and e ~= "" then
            return e
        end
    end
    local db = _G.MerchantMasterDB
    if type(db) == "table" and not H.isSecret(db.activeEconomy) and type(db.activeEconomy) == "string" and db.activeEconomy ~= "" then
        return db.activeEconomy
    end
    return "Normal-Horde"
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
    if st.chartMode ~= "value" and st.chartMode ~= "return" then st.chartMode = "return" end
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
            existing.manualGAK = H.posInt(opts.manualGAK)
        end
        st.tracked[id] = existing
        return true
    else
        st.tracked[id] = nil
        st.tracked[strKey] = nil
        return false
    end
end

function M.ToggleTracked(itemID, econKey)
    local nextOn = not M.IsTracked(itemID, econKey)
    M.SetTracked(itemID, nextOn, econKey)
    return nextOn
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
        return nil
    end
    local clean = H.posInt(copperOrNil)
    if not clean then
        return nil
    end
    if type(entry) ~= "table" then
        entry = { addedAt = H.nowSec(), enabled = true }
    end
    st.tracked[tostring(id)] = nil
    st.tracked[id] = entry
    entry.manualGAK = clean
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
        return H.posInt(raw)
    end
    local s = H.trim(raw)
    if s == "" then return nil end
    if s:find("%-", 1, true) then return nil end
    local low = string.lower(s):gsub(",", ".")
    if low:find("[gsc]") then
        local _, gCount = low:gsub("g", "")
        local _, sCount = low:gsub("s", "")
        local _, cCount = low:gsub("c", "")
        if gCount > 1 or sCount > 1 or cCount > 1 then return nil end
        local stripped = low:gsub("[%d%.%s]", "")
        if stripped:gsub("[gsc]", "") ~= "" then return nil end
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
        local total = floor(g * 10000 + sv * 100 + c + 0.5)
        return (total >= 1) and total or nil
    end
    if low:match("^[%d%.]+$") then
        local n = H.safeNum(low)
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
function M.ComputeBreakEven(gak, applyAHCut)
    local clean = H.posNum(gak)
    if not clean then return nil end
    if applyAHCut ~= false then
        return max(1, ceil(clean / M.NET_MULTIPLIER))
    end
    return max(1, floor(clean + 0.5))
end

function M.ResolveGAK(itemID, econKey, trackedEntry, itemStatsCache)
    local id = H.posInt(itemID)
    if not id then return nil, "none" end

    if type(trackedEntry) == "table" and not H.isSecret(trackedEntry) then
        local manual = H.posInt(trackedEntry.manualGAK)
        if manual then
            return manual, "manual"
        end
    end

    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.Basis) == "function" then
        local ok, bQty, basis = pcall(Store.Basis, econKey, id)
        local qtyPos = ok and H.posNum(bQty) or nil
        local bInt = (qtyPos and H.posInt(basis)) or nil
        if bInt then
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

function M.ResolvePriceAndTrend24h(itemID, econKey, nowOverride)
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
    if not unitAH and not markedAbsent then
        local activeEcon = H.resolveEcon(nil)
        if (econKey == nil or activeEcon == nil or econKey == activeEcon) and type(ns.GetItemMarketPrice) == "function" then
            local ok, p = pcall(ns.GetItemMarketPrice, id)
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
        local ok, p = pcall(ns.GetEffectivePrice, id)
        local np = ok and H.posInt(p) or nil
        if np then unitAH = np end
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
            local curH = H.safeNum(H.fmtDate("%H", tNow), 0)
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
    local gak = H.posNum(args.gak)
    local startUnit24h = H.posNum(args.startUnit24h)
    local applyAHCut = (args.applyAHCut ~= false)
    local mult = applyAHCut and M.NET_MULTIPLIER or 1.0

    local hasPrice = (ahUnit ~= nil and ahUnit > 0)
    local grossValue = (qty > 0 and hasPrice) and floor(qty * ahUnit + 0.5) or 0
    local netValue = (qty > 0 and hasPrice) and floor(qty * ahUnit * mult + 0.5) or 0
    local ahFeeTotal = max(0, grossValue - netValue)
    local breakEvenAH = M.ComputeBreakEven(gak, applyAHCut)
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
        gak = gak and floor(gak + 0.5) or nil,
        gakSource = args.gakSource or (gak and "manual" or "none"),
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
    }
end

---------------------------------------------------------------------------------------------------
-- Price History & DEGIRO Performance Series Reconstruction
---------------------------------------------------------------------------------------------------
local function collectItemPriceHistory(itemID, econKey, curUnit, curDay, tNow)
    local byDay, dayTs = {}, {}
    local byHour, hourTs = {}, {}
    local earliestDay = nil
    local hasAnyHistory = false
    local ms = ns.MarketScan
    local db = _G.MerchantMasterDB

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

    -- 4. External Sync 7d History fallback (fill only missing days)
    if ns.Pricing and type(ns.Pricing.GetItemSnapshotHist7d) == "function" then
        local okH, h7 = pcall(ns.Pricing.GetItemSnapshotHist7d, itemID, econKey)
        if okH and type(h7) == "table" and type(h7.prices) == "table" then
            for d, p in pairs(h7.prices) do
                local di = H.safeNum(d)
                if di and byDay[floor(di)] == nil then
                    noteDay(floor(di), p, floor(di) * 86400)
                end
            end
        end
    end

    -- 4b. Chronological Snapshot 24h fallback before cyclical HeatStrip
    local curHourAbs = floor(tNow / 3600)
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
            local nowLocalH = H.safeNum(H.fmtDate("%H", tNow), 0)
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

function M.BuildPerformanceSeries(openRows, timeframeKey, econKey, applyAHCut, nowOverride)
    local tf = "7d"
    for _, spec in ipairs(M.TIMEFRAMES) do
        if spec.key == timeframeKey then tf = spec.key; break end
    end
    local tNow = H.nowSec(nowOverride)
    local curDay = floor(tNow / 86400)
    local curHour = floor(tNow / 3600)
    local mult = (applyAHCut ~= false) and M.NET_MULTIPLIER or 1.0

    local pricedRows = {}
    local totalGakCost = 0
    local totalCurrentVal = 0
    local totalCurrentGross = 0
    local totalGakCoveredCurVal = 0
    for _, r in ipairs(openRows or {}) do
        if (r.qty or 0) > 0 and (r.ahUnit or 0) > 0 then
            local byDay, byHour, earliestDay, hasHist = collectItemPriceHistory(r.itemID, econKey, r.ahUnit, curDay, tNow)
            pricedRows[#pricedRows + 1] = {
                row = r,
                byDay = byDay,
                byHour = byHour,
                earliestDay = earliestDay,
                hasHist = hasHist,
            }
            totalCurrentVal = totalCurrentVal + (r.netValue or 0)
            totalCurrentGross = totalCurrentGross + (r.grossValue or 0)
            if r.investedCost ~= nil and r.investedCost > 0 then
                totalGakCost = totalGakCost + r.investedCost
                totalGakCoveredCurVal = totalGakCoveredCurVal + (r.netValue or 0)
            end
        end
    end

    if #pricedRows == 0 then
        return {
            timeframe = tf,
            points = {},
            hasHistory = false,
            returnBasisMode = "period",
            headlineValue = 0,
            headlineValueDelta = 0,
            headlineValuePct = 0,
            headlineReturnPct = 0,
            minVal = 0, maxVal = 0, minRet = 0, maxRet = 0,
            maxAbsBarVal = 0, maxAbsBarRet = 0,
        }
    end

    local isHourly = (tf == "24h")
    local count, firstIdx, lastIdx
    if isHourly then
        count = 24
        lastIdx = curHour
        firstIdx = curHour - count + 1
    else
        local days = 7
        if tf == "14d" then
            days = 14
        elseif tf == "30d" then
            days = 30
        elseif tf == "all" then
            local minDay = curDay - 6
            for _, item in ipairs(pricedRows) do
                if item.earliestDay and item.earliestDay < minDay then
                    minDay = item.earliestDay
                end
            end
            days = max(7, min(90, curDay - minDay + 1))
        end
        count = days
        lastIdx = curDay
        firstIdx = curDay - count + 1
    end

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

    local rawTotals = {}
    local rawGross = {}
    local rawGakSubset = {}
    for step = 1, count do
        local netSum, grossSum, gakSubSum = 0, 0, 0
        for _, item in ipairs(seriesPerItem) do
            local qty = item.row.qty or 0
            local unitP = item.prices[step] or item.row.ahUnit or 0
            local g = floor(qty * unitP + 0.5)
            local nv = floor(qty * unitP * mult + 0.5)
            grossSum = grossSum + g
            netSum = netSum + nv
            if item.row.investedCost ~= nil and item.row.investedCost > 0 then
                gakSubSum = gakSubSum + nv
            end
        end
        rawTotals[step] = netSum
        rawGross[step] = grossSum
        rawGakSubset[step] = gakSubSum
    end
    -- Pin the final bucket exactly to current live total
    rawTotals[count] = totalCurrentVal
    rawGross[count] = totalCurrentGross
    if totalGakCost > 0 then
        rawGakSubset[count] = totalGakCoveredCurVal
    end

    local useGakBasis = (totalGakCost > 0)
    local returnBasisMode = useGakBasis and "gak" or "period"
    local baseStartVal = rawTotals[1] or 0

    local points = {}
    local minVal, maxVal = nil, nil
    local minRet, maxRet = nil, nil
    local maxAbsBarVal, maxAbsBarRet = 0, 0
    for step = 1, count do
        local val = rawTotals[step]
        local ts = isHourly and ((firstIdx + step - 1) * 3600) or ((firstIdx + step - 1) * 86400)
        local lbl
        if isHourly then
            lbl = H.fmtDate("%H:00", ts)
            if lbl == "" then lbl = format("%02dh", step - 1) end
        elseif count <= 7 then
            lbl = H.fmtDate("!%a", ts)
            if lbl == "" then lbl = H.fmtDate("!%m/%d", ts) end
        else
            lbl = H.fmtDate("!%m/%d", ts)
        end

        local retPct = 0
        if useGakBasis then
            retPct = (rawGakSubset[step] - totalGakCost) / totalGakCost * 100
        elseif baseStartVal > 0 then
            retPct = (val - baseStartVal) / baseStartVal * 100
        end

        local prevVal = (step > 1) and rawTotals[step - 1] or val
        local prevRet = (step > 1) and points[step - 1].returnPct or retPct
        local stepValDelta = val - prevVal
        local stepRetDelta = retPct - prevRet
        if abs(stepValDelta) > maxAbsBarVal then maxAbsBarVal = abs(stepValDelta) end
        if abs(stepRetDelta) > maxAbsBarRet then maxAbsBarRet = abs(stepRetDelta) end

        minVal = min(minVal or val, val)
        maxVal = max(maxVal or val, val)
        minRet = min(minRet or retPct, retPct)
        maxRet = max(maxRet or retPct, retPct)

        points[step] = {
            index = step,
            ts = ts,
            label = lbl,
            value = val,
            grossValue = rawGross[step],
            returnPct = retPct,
            stepValueDelta = stepValDelta,
            stepReturnDelta = stepRetDelta,
        }
    end

    local endVal = points[#points] and points[#points].value or 0
    local headlineValDelta = endVal - baseStartVal
    local headlineValPct = (baseStartVal > 0) and (headlineValDelta / baseStartVal * 100) or 0
    local headlineReturnPct = points[#points] and points[#points].returnPct or 0

    return {
        timeframe = tf,
        points = points,
        hasHistory = anyHistory,
        returnBasisMode = returnBasisMode,
        headlineValue = endVal,
        headlineValueDelta = headlineValDelta,
        headlineValuePct = headlineValPct,
        headlineReturnPct = headlineReturnPct,
        minVal = minVal or 0,
        maxVal = maxVal or 0,
        minRet = minRet or 0,
        maxRet = maxRet or 0,
        maxAbsBarVal = maxAbsBarVal,
        maxAbsBarRet = maxAbsBarRet,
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
    if not curUnit then
        curUnit = M.ResolvePriceAndTrend24h(id, econ, tNow)
    end

    local gak = rowObj and H.posInt(rowObj.gak) or nil
    local gakSource = (rowObj and rowObj.gakSource) or (gak and "manual" or "none")
    if not gak then
        local st = M.GetStore(econ)
        local tEntry = st.tracked[id] or st.tracked[tostring(id)]
        gak, gakSource = M.ResolveGAK(id, econ, tEntry, M.GetItemStatsCache(econ))
    end
    local breakEvenAH = (rowObj and H.posInt(rowObj.breakEvenAH) and (rowObj.applyAHCut == nil or rowObj.applyAHCut == cut))
        and H.posInt(rowObj.breakEvenAH)
        or M.ComputeBreakEven(gak, cut)

    local curDay = floor(tNow / 86400)
    local curHour = floor(tNow / 3600)
    local byDay, byHour, earliestDay, hasHist = collectItemPriceHistory(id, econ, curUnit, curDay, tNow)

    local isHourly = (tf == "24h")
    local count, firstIdx, lastIdx
    if isHourly then
        count = 24
        lastIdx = curHour
        firstIdx = curHour - count + 1
    else
        local days = 7
        if tf == "14d" then
            days = 14
        elseif tf == "30d" then
            days = 30
        elseif tf == "all" then
            local minDay = (earliestDay and earliestDay < curDay - 6) and earliestDay or (curDay - 6)
            days = max(7, min(90, curDay - minDay + 1))
        end
        count = days
        lastIdx = curDay
        firstIdx = curDay - count + 1
    end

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
            points = {},
            hasHistory = false,
            currentPrice = curUnit,
            startPrice = nil,
            priceDelta = 0,
            priceDeltaPct = 0,
            gak = gak,
            gakSource = gakSource,
            breakEvenAH = breakEvenAH,
            refThreshold = breakEvenAH,
            vsBreakEven = nil,
            vsBreakEvenPct = nil,
            minPrice = 0,
            maxPrice = 0,
        }
    end

    local points = {}
    local minPrice, maxPrice = nil, nil
    for step = 1, count do
        local p = prices[step] or curUnit or 0
        local ts = isHourly and ((firstIdx + step - 1) * 3600) or ((firstIdx + step - 1) * 86400)
        local lbl
        if isHourly then
            lbl = H.fmtDate("%H:00", ts)
            if lbl == "" then lbl = format("%02dh", step - 1) end
        elseif count <= 7 then
            lbl = H.fmtDate("!%a", ts)
            if lbl == "" then lbl = H.fmtDate("!%m/%d", ts) end
        else
            lbl = H.fmtDate("!%m/%d", ts)
        end
        local vsBE = (breakEvenAH and breakEvenAH > 0 and p > 0) and (p - breakEvenAH) or nil
        local vsBEPct = (vsBE ~= nil and breakEvenAH > 0) and (vsBE / breakEvenAH * 100) or nil
        minPrice = min(minPrice or p, p)
        maxPrice = max(maxPrice or p, p)
        points[step] = {
            index = step,
            ts = ts,
            label = lbl,
            price = p,
            value = p,
            aboveBE = (breakEvenAH and breakEvenAH > 0) and (p >= breakEvenAH) or nil,
            vsBreakEven = vsBE,
            vsBreakEvenPct = vsBEPct,
        }
    end

    local startPrice = points[1] and points[1].price or 0
    local endPrice = points[#points] and points[#points].price or (curUnit or 0)
    local priceDelta = endPrice - startPrice
    local priceDeltaPct = (startPrice > 0) and (priceDelta / startPrice * 100) or 0
    local vsBreakEven = (breakEvenAH and breakEvenAH > 0 and endPrice > 0) and (endPrice - breakEvenAH) or nil
    local vsBreakEvenPct = (vsBreakEven ~= nil and breakEvenAH > 0) and (vsBreakEven / breakEvenAH * 100) or nil
    local refThreshold = (breakEvenAH and breakEvenAH > 0) and breakEvenAH or startPrice

    return {
        itemID = id,
        name = name,
        timeframe = tf,
        applyAHCut = cut,
        points = points,
        hasHistory = hasHist,
        currentPrice = endPrice,
        startPrice = startPrice,
        priceDelta = priceDelta,
        priceDeltaPct = priceDeltaPct,
        gak = gak,
        gakSource = gakSource,
        breakEvenAH = breakEvenAH,
        refThreshold = refThreshold,
        vsBreakEven = vsBreakEven,
        vsBreakEvenPct = vsBreakEvenPct,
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
    local feeDrag = cutOn and max(0, grossVal - netVal) or 0
    local potentialFeeDrag = floor(grossVal * M.AH_FEE_RATE + 0.5)

    return {
        slices = slices,
        totalValue = totalVal,
        topGainer = bestDay or bestPL,
        topLoser = worstDay or worstPL,
        ahFeeDrag = feeDrag,
        potentialFeeDrag = potentialFeeDrag,
        applyAHCut = cutOn,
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

function M.Invalidate(econKey)
    if type(econKey) == "string" and econKey ~= "" then
        M._statsCache[econKey] = nil
        M._statsCacheVer[econKey] = nil
    else
        for k in pairs(M._statsCache) do
            M._statsCache[k] = nil
        end
        for k in pairs(M._statsCacheVer) do
            M._statsCacheVer[k] = nil
        end
    end
end

function M.GetItemStatsCache(econKey, forceRefresh)
    local econ = H.resolveEcon(econKey)
    local Store = ns.Analytics and ns.Analytics.Store
    local curVer = (Store and ((Store.version ~= nil and Store.accountingVersion) or Store.version)) or nil
    local cached = M._statsCache[econ]
    if not forceRefresh and type(cached) == "table" then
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

function M.BuildSnapshot(opts)
    opts = type(opts) == "table" and opts or {}
    local st, econ = M.GetStore(opts.econKey)
    local tNow = H.nowSec(opts.now)
    local applyAHCut
    if opts.applyAHCut ~= nil then
        applyAHCut = (opts.applyAHCut ~= false)
    else
        applyAHCut = (st.applyAHCut ~= false)
    end
    local timeframe = opts.timeframe or st.timeframe or "7d"
    local counts = type(opts.counts) == "table" and opts.counts or nil
    local itemStatsCache = opts.itemStatsCache or M.GetItemStatsCache(econ, opts.forceRefresh)

    local rows = {}
    local openRows = {}
    local totalValue, totalGrossValue = 0, 0
    local totalInvestedCost, pricedWithGAKValue = 0, 0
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
        })
        local itemStat = itemStatsCache[id]
        local realizedProfit = itemStat and H.safeNum(itemStat.profit, nil) or nil

        local row = {
            itemID = id,
            name = name,
            icon = icon,
            quality = quality,
            qty = metrics.qty,
            breakdown = breakdown,
            ahUnit = metrics.ahUnit,
            startUnit24h = startUnit24h,
            gak = metrics.gak,
            gakSource = metrics.gakSource,
            manualGAK = H.posInt(tEntry.manualGAK),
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

    local totalPL = (totalInvestedCost > 0) and (pricedWithGAKValue - totalInvestedCost) or nil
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
    }
    local chart = M.BuildPerformanceSeries(openRows, timeframe, econ, applyAHCut, tNow)
    local insights = M.ComputePortfolioInsights(openRows, summary)

    return {
        econ = econ,
        applyAHCut = applyAHCut,
        timeframe = timeframe,
        rows = rows,
        chart = chart,
        summary = summary,
        insights = insights,
    }
end

function M.FilterAndSortRows(rows, opts)
    opts = type(opts) == "table" and opts or {}
    local status = opts.statusFilter or "open"
    local search = opts.search or ""
    local col = opts.sortCol or "value"
    local asc = (opts.sortAsc == true)

    local out = {}
    for _, r in ipairs(rows or {}) do
        local statusOK = (status == "all")
            or (status == "open" and r.isOpen)
            or (status == "closed" and not r.isOpen)
        if statusOK and H.matchesSearch(r.name, search) then
            out[#out + 1] = r
        end
    end

    local function valFor(r)
        if col == "name" then return string.lower(tostring(r.name or "")) end
        if col == "qty" then return r.qty or 0 end
        if col == "priceQty" then return r.ahUnit or -1 end
        if col == "gak" then return r.gak or -1 end
        if col == "dayDelta" then return r.dayDelta end
        if col == "totalPL" then return r.totalPL end
        return r.netValue or 0
    end

    tsort(out, function(a, b)
        local va, vb = valFor(a), valFor(b)
        if va == nil and vb == nil then
            return tostring(a.name or "") < tostring(b.name or "")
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
        return (a.itemID or 0) < (b.itemID or 0)
    end)
    return out
end

function M.BuildRawCandidates(opts)
    opts = type(opts) == "table" and opts or {}
    local st, econ = M.GetStore(opts.econKey)
    local applyAHCut
    if opts.applyAHCut ~= nil then
        applyAHCut = (opts.applyAHCut ~= false)
    else
        applyAHCut = (st.applyAHCut ~= false)
    end
    local mult = applyAHCut and M.NET_MULTIPLIER or 1.0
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
        local wl = ns.Watchlist
        if wl and type(wl.GetEntries) == "function" then
            local okW, entries = pcall(wl.GetEntries)
            if okW and type(entries) == "table" then
                for _, v in ipairs(entries) do
                    if type(v) == "table" and not H.isSecret(v) then
                        local id = H.posInt(v.itemID or v.outputItemID)
                        if not id and H.posInt(v.spellID) and type(ns.RECIPES) == "table" then
                            for _, rec in ipairs(ns.RECIPES) do
                                if rec and rec.spellID == H.posInt(v.spellID) then
                                    id = H.posInt(rec.outputItemID)
                                    break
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
            local ahUnit = M.ResolvePriceAndTrend24h(id, econ)
            local netValue = (qty > 0 and ahUnit and ahUnit > 0) and floor(qty * ahUnit * mult + 0.5) or 0
            local tEntry = st.tracked[id] or st.tracked[tostring(id)]
            local gak, gakSource = M.ResolveGAK(id, econ, tEntry, itemStatsCache)
            out[#out + 1] = {
                itemID = id,
                name = name,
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
        return tostring(a.name or "") < tostring(b.name or "")
    end)
    return out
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
