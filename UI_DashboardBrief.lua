-- Morning Brief Executive Dashboard (Pure ASCII Lua)
-- Side-by-side Profit + Hourly/Daily Wealth charts, strict AH_SELL KPIs,
-- Reagent Price-Drop Alerts for top crafts, scrollable AH Sales log, and Best Items.
local _, ns = ...

local Brief = {}
ns.DashboardBrief = Brief

local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local tsort = table.sort

local RANGE_DAYS = { ["24h"] = 1, ["7d"] = 7, ["14d"] = 14, ["30d"] = 30 }

local MAX_POOL_ROWS = 18
local MAX_RECENT_SALES = 50
local MAX_ALERTS = 30
local REAGENT_DROP_THRESHOLD = -10.0

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function isSecret(v)
    return (_G.issecretvalue and _G.issecretvalue(v))
        or (type(v) == "table" and _G.issecrettable and _G.issecrettable(v))
end

local function safeNum(v, fallback)
    if isSecret(v) then return fallback end
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return fallback end
    return n
end

local function nowSec(override)
    local ov = safeNum(override, nil)
    if ov and ov > 0 then return ov end
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and Store.Now then
        local t = safeNum(Store.Now(), nil)
        if t and t > 0 then return t end
    end
    if _G.time then
        local t = safeNum(_G.time(), nil)
        if t and t > 0 then return t end
    end
    if os and os.time then
        return safeNum(os.time(), 0) or 0
    end
    return 0
end

local function fmtDate(fmt, t)
    local fn = _G.date or (os and os.date)
    if not fn then return "" end
    local ok, val = pcall(fn, fmt, t)
    if not ok or isSecret(val) then return "" end
    return val
end

local function dayKeyFromSec(t)
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and Store.DayKey then
        local k = Store.DayKey(t)
        if type(k) == "string" and #k == 10 then return k end
    end
    local s = fmtDate("%Y-%m-%d", t)
    return (type(s) == "string" and #s == 10) and s or "1970-01-01"
end

local function dayKeyToDayNum(dayKey)
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.DayKeyToDayNum) == "function" then
        local n = Store.DayKeyToDayNum(dayKey)
        if n ~= nil then return n end
    end
    if type(dayKey) ~= "string" then return nil end
    local y, m, d = dayKey:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if not y or not m or not d or m < 1 or m > 12 or d < 1 or d > 31 then return nil end
    if m <= 2 then y = y - 1 end
    local era = floor(y / 400)
    local yoe = y - era * 400
    local mp = m + (m > 2 and -3 or 9)
    local doy = floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

local function dayNumToDayKey(z)
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.DayNumToDayKey) == "function" then
        local k = Store.DayNumToDayKey(z)
        if type(k) == "string" and #k == 10 then return k end
    end
    local zz = floor(z) + 719468
    local era = floor(zz / 146097)
    local doe = zz - era * 146097
    local yoe = floor((doe - floor(doe / 1460) + floor(doe / 36524) - floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + floor(yoe / 4) - floor(yoe / 100))
    local mp = floor((5 * doy + 2) / 153)
    local d = doy - floor((153 * mp + 2) / 5) + 1
    local m = mp + (mp < 10 and 3 or -9)
    if m <= 2 then y = y + 1 end
    return format("%04d-%02d-%02d", y, m, d)
end

local function shiftDayKey(baseDayKey, deltaDays, fallbackNow)
    local num = dayKeyToDayNum(baseDayKey)
    if num ~= nil then
        return dayNumToDayKey(num + deltaDays)
    end
    return dayKeyFromSec((fallbackNow or 0) + deltaDays * 86400)
end

local function hourFromSec(t)
    local h = safeNum(fmtDate("%H", t), nil)
    if not h then
        local tbl = fmtDate("*t", t)
        if type(tbl) == "table" then h = safeNum(tbl.hour, 0) end
    end
    h = floor(h or 0)
    return clamp(h, 0, 23)
end

local function getPalette()
    local T = ns.Theme
    if T and T.GetActivePalette then
        local pal = T.GetActivePalette()
        if type(pal) == "table" then return pal end
    end
    return {
        mode = "dark",
        cardBg = { 0.11, 0.12, 0.14, 0.94 },
        border = { 1, 1, 1, 0.12 },
        separator = { 1, 1, 1, 0.14 },
        text = { 0.96, 0.96, 0.98, 1 },
        textSecondary = { 0.72, 0.74, 0.78, 1 },
        textMuted = { 0.55, 0.57, 0.62, 1 },
        accentBlue = { 0.20, 0.60, 1.00, 1 },
        accentGreen = { 0.19, 0.82, 0.35, 1 },
        accentOrange = { 1.00, 0.62, 0.16, 1 },
        accentRed = { 1.00, 0.27, 0.23, 1 },
    }
end

local function setTextColor(fs, col)
    if not (fs and fs.SetTextColor and type(col) == "table") then return end
    fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1)
end

local function applyFont(fs, size, weight)
    if not fs then return end
    local T = ns.Theme
    if T and T.ApplyFont then
        T.ApplyFont(fs, size or 12, weight or "regular")
    end
end

local function liftTooltip()
    if ns.Theme and type(ns.Theme.LiftTooltip) == "function" and _G.GameTooltip then
        pcall(ns.Theme.LiftTooltip, _G.GameTooltip)
    end
end

local function currencyColW(sectionKey, signed, minW, extraW, maxW)
    local w = minW or 80
    if ns.Theme and type(ns.Theme.GetCurrencyColumnWidth) == "function" then
        local cw = safeNum(ns.Theme.GetCurrencyColumnWidth(sectionKey or "overview_today", signed == true), nil)
        if cw and cw > 0 then
            w = max(w, cw + (extraW or 0))
        end
    end
    if maxW and w > maxW then w = maxW end
    return floor(w + 0.5)
end

local function formatThousandsInt(n)
    local v = safeNum(n, 0) or 0
    local rounded = (v >= 0) and floor(v + 0.5) or -floor(-v + 0.5)
    if rounded == 0 then rounded = 0 end
    local s = tostring(abs(rounded))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (rounded < 0) and ("-" .. out) or out
end

local function formatSignedPct(pct)
    local v = safeNum(pct, 0) or 0
    if abs(v) < 0.05 then return "0.0%" end
    return format("%+.1f%%", v)
end

local function formatCopper(copper, signed, sectionKey, marketDir)
    local sec = sectionKey or "overview_today"
    local T = ns.Theme
    if T and type(T.HasEffectiveCurrencyOverride) == "function" and T.HasEffectiveCurrencyOverride(sec)
        and type(T.FormatCurrency) == "function" then
        return T.FormatCurrency(copper, { section = sec, signed = signed, marketDir = marketDir })
    end
    local v = safeNum(copper, 0) or 0
    local av = floor(abs(v) + 0.5)
    if av == 0 then
        return "0c"
    end
    local prefix = (v < 0) and "-" or (signed and "+" or "")
    if av >= 10000000 then
        local g = floor((av + 5000) / 10000)
        return format("%s%sg", prefix, formatThousandsInt(g))
    elseif av >= 1000 then
        local totalS = floor((av + 50) / 100)
        local g = floor(totalS / 100)
        local s = totalS % 100
        if g >= 1000 then
            return format("%s%sg", prefix, formatThousandsInt(g))
        elseif g > 0 then
            if s > 0 then
                return format("%s%dg %ds", prefix, g, s)
            end
            return format("%s%dg", prefix, g)
        end
        return format("%s%ds", prefix, s)
    elseif av >= 100 then
        local s = floor(av / 100)
        local c = av % 100
        if c > 0 then
            return format("%s%ds %dc", prefix, s, c)
        end
        return format("%s%ds", prefix, s)
    end
    return format("%s%dc", prefix, av)
end
Brief.FormatCopper = formatCopper

local function computeWealthSplitPcts(gVal, iVal, lVal)
    local g = max(0, safeNum(gVal, 0) or 0)
    local it = max(0, safeNum(iVal, 0) or 0)
    local li = max(0, safeNum(lVal, 0) or 0)
    local tot = g + it + li
    if tot <= 0 then
        return 0, 0, 0
    end
    local exactG = (g / tot) * 100
    local exactI = (it / tot) * 100
    local exactL = (li / tot) * 100
    local fg, fi, fl = floor(exactG), floor(exactI), floor(exactL)
    local rem = 100 - (fg + fi + fl)
    if rem > 0 then
        local parts = {
            { idx = 1, frac = exactG - fg, val = g },
            { idx = 2, frac = exactI - fi, val = it },
            { idx = 3, frac = exactL - fl, val = li },
        }
        tsort(parts, function(a, b)
            if a.frac ~= b.frac then return a.frac > b.frac end
            if a.val ~= b.val then return a.val > b.val end
            return a.idx < b.idx
        end)
        local out = { fg, fi, fl }
        for k = 1, min(rem, 3) do
            out[parts[k].idx] = out[parts[k].idx] + 1
        end
        return out[1], out[2], out[3]
    end
    return fg, fi, fl
end

local gradColA, gradColB, gradColorFactory
local checkedThemeGradFn, themeGradCached
local function themeGradSupportsCache(fn)
    if type(fn) ~= "function" then return false end
    if checkedThemeGradFn ~= fn then
        checkedThemeGradFn = fn
        local ok, res = pcall(fn, { SetColorTexture = function() end }, "HORIZONTAL", { 1, 1, 1, 1 }, { 1, 1, 1, 1 })
        themeGradCached = (ok and type(res) == "boolean")
    end
    return themeGradCached == true
end

local function getGradientColors(r1, g1, b1, a1, r2, g2, b2, a2)
    local cc = _G.CreateColor
    if not cc then return nil, nil end
    if gradColorFactory == cc and gradColA and gradColA.SetRGBA and gradColB and gradColB.SetRGBA then
        gradColA:SetRGBA(r1, g1, b1, a1)
        gradColB:SetRGBA(r2, g2, b2, a2)
        return gradColA, gradColB
    end
    local c1 = cc(r1, g1, b1, a1)
    local c2 = cc(r2, g2, b2, a2)
    if c1 and c1.SetRGBA and c2 and c2.SetRGBA then
        gradColorFactory = cc
        gradColA = c1
        gradColB = c2
    end
    return c1, c2
end

local function applyHorizontalGradient(tex, leftCol, rightCol, fallbackCol)
    if not tex then return false end
    local T = ns.Theme
    local tGrad = T and T.SetGradientFill
    if themeGradSupportsCache(tGrad) then
        local ok, applied = pcall(tGrad, tex, "HORIZONTAL", leftCol, rightCol, fallbackCol)
        if ok and type(applied) == "boolean" then return applied end
    end
    local lr, lg, lb, la = leftCol[1] or 1, leftCol[2] or 1, leftCol[3] or 1, (leftCol[4] ~= nil) and leftCol[4] or 1
    local rr, rg, rb, ra = rightCol[1] or 1, rightCol[2] or 1, rightCol[3] or 1, (rightCol[4] ~= nil) and rightCol[4] or 1
    if tex.SetGradient and _G.CreateColor then
        tex:SetColorTexture(1, 1, 1, 1)
        if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        local c1, c2 = getGradientColors(lr, lg, lb, la, rr, rg, rb, ra)
        local ok = c1 and c2 and pcall(tex.SetGradient, tex, "HORIZONTAL", c1, c2)
        if ok then return true end
    elseif tex.SetGradientAlpha then
        tex:SetColorTexture(1, 1, 1, 1)
        if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        local ok = pcall(tex.SetGradientAlpha, tex, "HORIZONTAL", lr, lg, lb, la, rr, rg, rb, ra)
        if ok then return true end
    end
    local fb = fallbackCol or rightCol
    tex:SetColorTexture(fb[1] or 1, fb[2] or 1, fb[3] or 1, (fb[4] ~= nil) and fb[4] or 1)
    if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
    return false
end

local function animationsDisabled()
    local T = ns.Theme
    return T and type(T.AnimationsDisabled) == "function" and T.AnimationsDisabled() == true
end

local function isViewVisible(frame)
    if not frame then return false end
    if ns.app and ns.app._minimized == true then return false end
    if frame.IsVisible then return frame:IsVisible() == true end
    if frame.IsShown then return frame:IsShown() == true end
    return true
end

local function attachAlphaEase(region, durationSec, fromAlpha, toAlpha)
    if not (region and region.CreateAnimationGroup) then
        return {
            Play = function(_, instant)
                if region and region.SetAlpha then region:SetAlpha(toAlpha or 1) end
            end,
            Stop = function() end,
        }
    end
    local ag = region:CreateAnimationGroup()
    if ag.SetToFinalAlpha then ag:SetToFinalAlpha(true) end
    local an = ag:CreateAnimation("Alpha")
    if an then
        an:SetOrder(1)
        an:SetDuration(durationSec or 0.085)
        an:SetFromAlpha(fromAlpha or 0.25)
        an:SetToAlpha(toAlpha or 1.0)
        if an.SetSmoothing then an:SetSmoothing("OUT") end
    end
    local ctrl = { ag = ag, region = region, toAlpha = toAlpha or 1.0 }
    function ctrl:Play(instant)
        if self.ag and self.ag.Stop then self.ag:Stop() end
        if instant or animationsDisabled() then
            if self.region.SetAlpha then self.region:SetAlpha(self.toAlpha) end
            return
        end
        if self.ag and self.ag.Play then
            self.ag:Play()
        elseif self.region.SetAlpha then
            self.region:SetAlpha(self.toAlpha)
        end
    end
    function ctrl:Stop()
        if self.ag and self.ag.Stop then self.ag:Stop() end
    end
    return ctrl
end

local QUESTION_ICON_ID = 134400

local function isPlaceholderItemName(nm)
    if isSecret(nm) or type(nm) ~= "string" or nm == "" then return true end
    return nm:match("^Item #%d+$") ~= nil
end

local function isPlaceholderItemIcon(ic)
    if isSecret(ic) or ic == nil then return true end
    if ic == QUESTION_ICON_ID or (ns.QUESTION_ICON ~= nil and ic == ns.QUESTION_ICON) then return true end
    if type(ic) == "string" then
        if ic == "" then return true end
        if ic:lower():find("inv_misc_questionmark", 1, true) then return true end
    end
    return false
end

local function addPendingItem(pendingSet, id, isIcon)
    if type(pendingSet) ~= "table" or not id or id <= 0 then return end
    local cur = pendingSet[id] or 0
    if isIcon then
        if cur == 0 then cur = 2 elseif cur == 1 then cur = 3 end
    else
        if cur == 0 then cur = 1 elseif cur == 2 then cur = 3 end
    end
    pendingSet[id] = cur
end

local function mergePendingSets(a, b)
    local out = nil
    if type(a) == "table" then
        for id, mask in pairs(a) do
            if mask and mask > 0 then
                out = out or {}
                out[id] = mask
            end
        end
    end
    if type(b) == "table" then
        for id, mask in pairs(b) do
            if mask and mask > 0 then
                out = out or {}
                local cur = out[id] or 0
                if cur == 0 then
                    out[id] = mask
                elseif cur ~= mask then
                    out[id] = 3
                end
            end
        end
    end
    return out
end

local function hasAnyPendingItemResolved(pendingSet)
    if type(pendingSet) ~= "table" or next(pendingSet) == nil then return false end
    for id, mask in pairs(pendingSet) do
        local needName = (mask == 1 or mask == 3)
        local needIcon = (mask == 2 or mask == 3)
        if needName then
            if type(ns.ITEMS) == "table" and type(ns.ITEMS[id]) == "table" and not isPlaceholderItemName(ns.ITEMS[id].name) then
                return true
            end
            if type(ns.ITEM_NAMES_BY_ID) == "table" and not isPlaceholderItemName(ns.ITEM_NAMES_BY_ID[id]) then
                return true
            end
            if _G.C_Item and type(_G.C_Item.GetItemNameByID) == "function" then
                local ok, nm = pcall(_G.C_Item.GetItemNameByID, id)
                if ok and not isPlaceholderItemName(nm) then return true end
            end
            if type(_G.GetItemInfo) == "function" then
                local ok, nm = pcall(_G.GetItemInfo, id)
                if ok and not isPlaceholderItemName(nm) then return true end
            end
        end
        if needIcon then
            if _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
                local ok, ic = pcall(_G.C_Item.GetItemIconByID, id)
                if ok and not isPlaceholderItemIcon(ic) then return true end
            end
            if type(_G.GetItemIcon) == "function" then
                local ok, ic = pcall(_G.GetItemIcon, id)
                if ok and not isPlaceholderItemIcon(ic) then return true end
            end
        end
    end
    return false
end

local function resolveItemName(itemID, fallback, pendingSet)
    local id = safeNum(itemID, 0) or 0
    if not isPlaceholderItemName(fallback) then
        return fallback
    end
    if id > 0 then
        if type(ns.ItemName) == "function" then
            local ok, nm = pcall(ns.ItemName, id)
            if ok and not isPlaceholderItemName(nm) then return nm end
        end
        if ns.ITEMS and ns.ITEMS[id] and not isPlaceholderItemName(ns.ITEMS[id].name) then
            return ns.ITEMS[id].name
        end
        if type(ns.ITEM_NAMES_BY_ID) == "table" and not isPlaceholderItemName(ns.ITEM_NAMES_BY_ID[id]) then
            return ns.ITEM_NAMES_BY_ID[id]
        end
        if _G.C_Item and _G.C_Item.GetItemNameByID then
            local ok, nm = pcall(_G.C_Item.GetItemNameByID, id)
            if ok and not isPlaceholderItemName(nm) then return nm end
        end
        if _G.GetItemInfo then
            local ok, nm = pcall(_G.GetItemInfo, id)
            if ok and not isPlaceholderItemName(nm) then return nm end
        end
        local Model = ns.Analytics and ns.Analytics.Model
        if Model and Model.ItemName then
            local ok, nm = pcall(Model.ItemName, id)
            if ok and not isPlaceholderItemName(nm) then return nm end
        end
        if type(ns.RequestItemDataLoad) == "function" then
            pcall(ns.RequestItemDataLoad, id)
        end
        addPendingItem(pendingSet, id, false)
        return "Item #" .. tostring(id)
    end
    return "Unknown Item"
end

local function resolveItemIcon(itemID, pendingSet)
    local id = safeNum(itemID, 0) or 0
    if id <= 0 then return nil end
    local fallbackIcon = nil
    if _G.C_Item and _G.C_Item.GetItemIconByID then
        local ok, ic = pcall(_G.C_Item.GetItemIconByID, id)
        if ok and not isSecret(ic) and ic ~= nil then
            if not isPlaceholderItemIcon(ic) then return ic end
            fallbackIcon = fallbackIcon or ic
        end
    end
    if _G.GetItemIcon then
        local ok, ic = pcall(_G.GetItemIcon, id)
        if ok and not isSecret(ic) and ic ~= nil then
            if not isPlaceholderItemIcon(ic) then return ic end
            fallbackIcon = fallbackIcon or ic
        end
    end
    local Model = ns.Analytics and ns.Analytics.Model
    if Model and Model.ItemIcon then
        local ok, ic = pcall(Model.ItemIcon, id)
        if ok and not isSecret(ic) and ic ~= nil then
            if not isPlaceholderItemIcon(ic) then return ic end
            fallbackIcon = fallbackIcon or ic
        end
    end
    if type(ns.RequestItemDataLoad) == "function" then
        pcall(ns.RequestItemDataLoad, id)
    end
    addPendingItem(pendingSet, id, true)
    return fallbackIcon
end

local function resolveEconKey(override)
    if type(override) == "string" and override ~= "" and not isSecret(override) then return override end
    if type(ns.ResolveEconKey) == "function" then
        local ok, ek = pcall(ns.ResolveEconKey, override)
        if ok and type(ek) == "string" and ek ~= "" and not isSecret(ek) then return ek end
    end
    if ns.DetectActiveEconomy then
        local ok, ek = pcall(ns.DetectActiveEconomy)
        if ok and type(ek) == "string" and ek ~= "" and not isSecret(ek) then return ek end
    end
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and Store.CurrentCharAndEcon then
        local _, ek = Store.CurrentCharAndEcon()
        if type(ek) == "string" and ek ~= "" then return ek end
    end
    return "Normal-Horde"
end

local function resolvePlayerName(override)
    if type(override) == "string" and override ~= "" and not isSecret(override) then
        return override
    end
    if type(ns.GetPlayerFullName) == "function" then
        local ok, full = pcall(ns.GetPlayerFullName)
        if ok and type(full) == "string" and full ~= "" and not isSecret(full) then
            return full
        end
    end
    if _G.UnitName then
        local ok, first, second = pcall(_G.UnitName, "player")
        if ok and type(first) == "string" and first ~= "" and not isSecret(first) then
            if _G.RegionalUniqueNamesEnabled and _G.RegionalUniqueNamesEnabled()
                and type(second) == "string" and second ~= "" and not isSecret(second) then
                local cns = _G.Constants and _G.Constants.CharacterNameSeparatorConsts
                local sep = (cns and cns.CHARACTERNAME_SURNAME_SEPARATOR) or " "
                if isSecret(sep) or type(sep) ~= "string" then sep = " " end
                return first .. sep .. second
            end
            return first
        end
    end
    local ck = ns.app and ns.app.charKey
    if type(ck) == "string" and ck ~= "" then
        local short = ck:match("([^%-]+)$")
        if short and short ~= "" then return short end
    end
    return "Merchant"
end

function Brief.GetGreeting(hourOverride, playerNameOverride)
    local hr = safeNum(hourOverride, nil)
    if hr == nil then
        hr = hourFromSec(nowSec())
    end
    hr = clamp(floor(hr), 0, 23)
    local prefix
    if hr >= 5 and hr < 12 then
        prefix = "Good morning"
    elseif hr >= 12 and hr < 18 then
        prefix = "Good afternoon"
    else
        prefix = "Good evening"
    end
    return prefix .. ", " .. resolvePlayerName(playerNameOverride)
end

---------------------------------------------------------------------------------------------------
-- Single-Pass Cached AH_SELL Aggregator (Strict AH_SELL Only)
---------------------------------------------------------------------------------------------------
local ahCache = { sig = nil, base = nil }
local reagentDropsCache = {
    sig = nil,
    alerts = nil,
    priceBank = nil,
    getCanonFn = nil,
    getVendorFn = nil,
    getCostFn = nil,
    getListedFn = nil,
    trendFn = nil,
    bySpellRef = nil,
    byOutRef = nil,
    insightsRef = nil,
    recipesRef = nil,
    recipesCount = -1,
}
local activeBriefViews = setmetatable({}, { __mode = "k" })
local registeredCurrencyReg = nil
local registeredWatchlistReg = nil
local fallbackByOutputRef = nil
local fallbackByOutputCount = -1
local fallbackByOutputMap = nil

local function onBriefCurrencyChanged()
    for v in pairs(activeBriefViews) do
        if v and type(v._OnCurrencyChanged) == "function" then
            v:_OnCurrencyChanged()
        end
    end
end

local function onBriefWatchlistChanged()
    for v in pairs(activeBriefViews) do
        if v and type(v._OnWatchlistChanged) == "function" then
            v:_OnWatchlistChanged()
        end
    end
end

local function refreshBasePendingItems(base, filterItems)
    if not (base and type(base.pendingItemIDs) == "table" and next(base.pendingItemIDs) ~= nil) then
        return false
    end
    local nextPending = {}
    local changed = false
    for _, row in ipairs(base.allAHRows or {}) do
        local id = row.itemID or 0
        if id > 0 and base.pendingItemIDs[id] then
            if filterItems == nil or filterItems[id] then
                if isPlaceholderItemName(row.name) then
                    local nm = resolveItemName(id, nil, nextPending)
                    if nm ~= row.name then
                        row.name = nm
                        changed = true
                    end
                end
                if isPlaceholderItemIcon(row.icon) then
                    local ic = resolveItemIcon(id, nextPending)
                    if ic ~= row.icon then
                        row.icon = ic
                        changed = true
                    end
                end
            else
                if isPlaceholderItemName(row.name) then addPendingItem(nextPending, id, false) end
                if isPlaceholderItemIcon(row.icon) then addPendingItem(nextPending, id, true) end
            end
        end
    end
    base.pendingItemIDs = (next(nextPending) ~= nil) and nextPending or nil
    return changed
end

function Brief.InvalidateCache(reason)
    if reason ~= "currency" and reason ~= "prices" and reason ~= "watchlist" then
        ahCache.sig = nil
        ahCache.base = nil
    end
    if reason ~= "currency" then
        reagentDropsCache.sig = nil
        reagentDropsCache.alerts = nil
        reagentDropsCache.priceBank = nil
        fallbackByOutputRef = nil
        fallbackByOutputCount = -1
        fallbackByOutputMap = nil
    end
end

function Brief.Invalidate(reason)
    Brief.InvalidateCache(reason)
    for v in pairs(activeBriefViews) do
        if v and type(v._InvalidateViewOnly) == "function" then
            v:_InvalidateViewOnly(reason)
        elseif v and type(v.Invalidate) == "function" then
            v:Invalidate(reason)
        end
    end
end

local function matchesEcon(rowEcon, rowChar, targetEcon, Store)
    if not targetEcon or targetEcon == "all" then return true end
    local eff = rowEcon or (Store and Store.DeriveEcon and Store.DeriveEcon(rowChar)) or nil
    return eff == targetEcon
end

local function computeAHBase(econKey, now)
    local Store = ns.Analytics and ns.Analytics.Store
    local todayKey = dayKeyFromSec(now)
    local accVer = Store and (Store.accountingVersion or Store.version or 0) or 0
    local ahVer = Store and (Store.ahSalesVersion or 0) or 0
    local sig = format("%s|%s|%s|%s|%d", tostring(accVer), tostring(ahVer), todayKey, tostring(econKey or "all"), floor(now / 3600))
    if ahCache.sig == sig and ahCache.base then
        if hasAnyPendingItemResolved(ahCache.base.pendingItemIDs) then
            refreshBasePendingItems(ahCache.base, nil)
        end
        return ahCache.base
    end

    local fromDay30 = shiftDayKey(todayKey, -29, now)
    local yesterdayKey = shiftDayKey(todayKey, -1, now)
    local curHourFloor = floor(now / 3600) * 3600
    local start24h = curHourFloor - 23 * 3600

    local dailyProfit = {}
    local dailyCount = {}
    local hourlyProfit = {}
    for i = 1, 24 do hourlyProfit[i] = 0 end

    local allAHRows = {}
    local pendingItemIDs = {}
    local craftFreq = {}
    local ahItemFreq = {}

    if Store and Store.IterDays then
        Store.IterDays(fromDay30, todayKey, function(day, rows)
            for i = 1, #(rows or {}) do
                local r = rows[i]
                if type(r) == "table" and matchesEcon(r.econ, r.char, econKey, Store) then
                    local rType = r.type
                    if rType == "CRAFT" then
                        local e = type(r.extra) == "table" and r.extra or nil
                        local sp = e and safeNum(e.spellID, nil)
                        local oid = safeNum(r.itemID, 0) or 0
                        local q = max(1, safeNum(r.qty, 1) or 1)
                        if sp and sp > 0 then
                            local key = "spell:" .. tostring(sp)
                            craftFreq[key] = (craftFreq[key] or 0) + q
                        elseif oid > 0 then
                            local key = "item:" .. tostring(oid)
                            craftFreq[key] = (craftFreq[key] or 0) + q
                        end
                    elseif rType == "AH_SELL" then
                        local e = type(r.extra) == "table" and r.extra or nil
                        local qty = max(1, safeNum(r.qty, 1) or 1)
                        local fee = (e and safeNum(e.fee, 0)) or 0
                        local depRet = (e and safeNum(e.depositReturned, 0)) or 0
                        local net = safeNum(r.total, 0) or 0
                        local gross = (e and safeNum(e.gross, nil)) or max(0, net - depRet + fee)
                        local cogs = safeNum(r.cogs, 0) or 0
                        local depLost = max(0, safeNum(r.depLost, 0) or 0)
                        local profit = (gross - fee) - cogs - depLost
                        local ts = safeNum(r.time, 0) or 0
                        local itemID = safeNum(r.itemID, 0) or 0
                        local replayOrder = (e and safeNum(e.replayOrder, 0)) or 0

                        dailyProfit[day] = (dailyProfit[day] or 0) + profit
                        dailyCount[day] = (dailyCount[day] or 0) + 1

                        if ts >= start24h and ts < curHourFloor + 3600 then
                            local slot = floor((ts - start24h) / 3600) + 1
                            if slot >= 1 and slot <= 24 then
                                hourlyProfit[slot] = hourlyProfit[slot] + profit
                            end
                        elseif day == todayKey and ts == 0 then
                            hourlyProfit[24] = hourlyProfit[24] + profit
                        end

                        if itemID > 0 then
                            ahItemFreq[itemID] = (ahItemFreq[itemID] or 0) + (profit > 0 and max(1, floor(profit / 100)) or 1)
                        end

                        local deOrigin = (e and type(e.deOrigin) == "table") and e.deOrigin or nil
                        local deOrigins = (e and type(e.deOrigins) == "table") and e.deOrigins or nil

                        allAHRows[#allAHRows + 1] = {
                            itemID = itemID,
                            name = resolveItemName(itemID, e and e.name, pendingItemIDs),
                            icon = resolveItemIcon(itemID, pendingItemIDs),
                            qty = qty,
                            profit = profit,
                            net = net,
                            gross = gross,
                            fee = fee,
                            cogs = cogs,
                            time = ts,
                            day = day,
                            char = r.char,
                            replayOrder = replayOrder,
                            deOrigin = deOrigin,
                            deOrigins = deOrigins,
                        }
                    end
                end
            end
        end, { desc = true })
    end

    tsort(allAHRows, function(a, b)
        if a.time ~= b.time then return a.time > b.time end
        if a.replayOrder ~= b.replayOrder then return a.replayOrder > b.replayOrder end
        return (a.itemID or 0) < (b.itemID or 0)
    end)

    local recentSales = {}
    for i = 1, min(#allAHRows, MAX_RECENT_SALES) do
        recentSales[i] = allAHRows[i]
    end

    -- 7 completed calendar days [today - 7d .. yesterday] excluding partial today
    local sum7Completed = 0
    for dOff = 1, 7 do
        local dk = shiftDayKey(todayKey, -dOff, now)
        sum7Completed = sum7Completed + (dailyProfit[dk] or 0)
    end
    local avg7dCompleted = floor(sum7Completed / 7 + 0.5)
    local todayProfit = dailyProfit[todayKey] or 0
    local todaySalesCount = dailyCount[todayKey] or 0
    local yesterdayProfit = dailyProfit[yesterdayKey] or 0
    local yesterdaySalesCount = dailyCount[yesterdayKey] or 0
    local yesterdayDeltaPct = nil
    if avg7dCompleted ~= 0 then
        yesterdayDeltaPct = ((yesterdayProfit - avg7dCompleted) / abs(avg7dCompleted)) * 100
    end

    local hourlyBars = {}
    local seenHourlyDay = {}
    for i = 1, 24 do
        local slotTs = start24h + (i - 1) * 3600
        local hrStr = format("%02d:00", hourFromSec(slotTs))
        local dk = dayKeyFromSec(slotTs)
        local dayBase = dk .. " " .. hrStr
        local occ = (seenHourlyDay[dayBase] or 0) + 1
        seenHourlyDay[dayBase] = occ
        local dayVal = (occ > 1) and (dayBase .. " #" .. tostring(occ)) or dayBase
        local labelVal = (occ > 1) and (hrStr .. " #" .. tostring(occ)) or hrStr
        hourlyBars[i] = {
            day = dayVal,
            label = labelVal,
            value = hourlyProfit[i] or 0,
            sortKey = slotTs,
        }
    end

    local base = {
        now = now,
        todayKey = todayKey,
        yesterdayKey = yesterdayKey,
        start24h = start24h,
        curHourFloor = curHourFloor,
        dailyProfit = dailyProfit,
        dailyCount = dailyCount,
        hourlyBars = hourlyBars,
        allAHRows = allAHRows,
        recentSales = recentSales,
        craftFreq = craftFreq,
        ahItemFreq = ahItemFreq,
        todayProfit = todayProfit,
        todaySalesCount = todaySalesCount,
        yesterdayProfit = yesterdayProfit,
        yesterdaySalesCount = yesterdaySalesCount,
        avg7dCompleted = avg7dCompleted,
        yesterdayDeltaPct = yesterdayDeltaPct,
        pendingItemIDs = (next(pendingItemIDs) ~= nil) and pendingItemIDs or nil,
    }
    ahCache.sig = sig
    ahCache.base = base
    return base
end

function Brief.ComputeAHSalesSummary(econKey, rangeKey, nowOverride)
    local now = nowSec(nowOverride)
    local rKey = RANGE_DAYS[rangeKey] and rangeKey or "7d"
    local base = computeAHBase(econKey, now)
    local numDays = RANGE_DAYS[rKey] or 7
    local fromDay = shiftDayKey(base.todayKey, -(numDays - 1), now)

    local dailyBars = {}
    for dOff = numDays - 1, 0, -1 do
        local dk = shiftDayKey(base.todayKey, -dOff, now)
        dailyBars[#dailyBars + 1] = {
            day = dk,
            label = dk:sub(6),
            value = base.dailyProfit[dk] or 0,
        }
    end

    local byItem = {}
    local bestSingleSale = nil
    local rangeTotalProfit = 0
    local rangeSalesCount = 0

    for _, row in ipairs(base.allAHRows) do
        local inRange
        if rKey == "24h" then
            inRange = (row.time >= base.start24h and row.time < base.curHourFloor + 3600)
                or (row.day == base.todayKey and row.time == 0)
        else
            inRange = (row.day >= fromDay and row.day <= base.todayKey)
        end
        if inRange then
            rangeTotalProfit = rangeTotalProfit + (row.profit or 0)
            rangeSalesCount = rangeSalesCount + 1
            if not bestSingleSale
                or (row.profit or 0) > (bestSingleSale.profit or 0)
                or ((row.profit or 0) == (bestSingleSale.profit or 0) and (row.net or 0) > (bestSingleSale.net or 0)) then
                bestSingleSale = row
            end
            local id = row.itemID or 0
            if id > 0 then
                local agg = byItem[id]
                if not agg then
                    agg = {
                        itemID = id,
                        name = row.name,
                        icon = row.icon,
                        profit = 0,
                        net = 0,
                        qty = 0,
                        salesCount = 0,
                    }
                    byItem[id] = agg
                end
                agg.profit = agg.profit + (row.profit or 0)
                agg.net = agg.net + (row.net or 0)
                agg.qty = agg.qty + (row.qty or 1)
                agg.salesCount = agg.salesCount + 1
            end
        end
    end

    local topItems = {}
    for _, agg in pairs(byItem) do
        topItems[#topItems + 1] = agg
    end
    tsort(topItems, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        if a.net ~= b.net then return a.net > b.net end
        local an, bn = tostring(a.name or ""), tostring(b.name or "")
        if an ~= bn then return an < bn end
        return (a.itemID or 0) < (b.itemID or 0)
    end)

    local maxProfit = (topItems[1] and topItems[1].profit) or 0
    for i = 1, #topItems do
        local it = topItems[i]
        if maxProfit > 0 and it.profit > 0 then
            it.shareRatio = clamp(it.profit / maxProfit, 0.06, 1.0)
        else
            it.shareRatio = 0.08
        end
    end

    return {
        rangeKey = rKey,
        todayKey = base.todayKey,
        yesterdayKey = base.yesterdayKey,
        todayProfit = base.todayProfit,
        todaySalesCount = base.todaySalesCount,
        yesterdayProfit = base.yesterdayProfit,
        yesterdaySalesCount = base.yesterdaySalesCount,
        avg7dCompleted = base.avg7dCompleted,
        yesterdayDeltaPct = base.yesterdayDeltaPct,
        rangeTotalProfit = rangeTotalProfit,
        rangeSalesCount = rangeSalesCount,
        dailyBars = dailyBars,
        hourlyBars = base.hourlyBars,
        profitBars = (rKey == "24h") and base.hourlyBars or dailyBars,
        recentSales = base.recentSales,
        topItems = topItems,
        bestItem = topItems[1],
        bestSingleSale = bestSingleSale,
        craftFreq = base.craftFreq,
        ahItemFreq = base.ahItemFreq,
        pendingItemIDs = base.pendingItemIDs,
    }
end

---------------------------------------------------------------------------------------------------
-- Hourly & Daily Wealth Series Builder (24-Slot Ledger Cashflow Math + Daily Snapshots)
---------------------------------------------------------------------------------------------------
local SELL_WEALTH_TYPES = {
    AH_SELL = true,
    VENDOR_SELL = true,
    COD_SELL = true,
    TRADE_SELL = true,
}

local DEPOSIT_LOSS_TYPES = {
    AH_CANCEL = true,
    AH_EXPIRE = true,
}

local TURNIN_WEALTH_TYPES = {
    WRIT_TURNIN = true,
    CRATE_TURNIN = true,
}

local CASH_WEALTH_TYPES = {
    MONEY_LOOT = true,
    QUEST_MONEY = true,
    POUCH_MONEY = true,
    GUILD_WITHDRAW = true,
    REPAIR = true,
    POSTAGE = true,
    TRAINER_FEE = true,
    GUILD_DEPOSIT = true,
    ADJUST = true,
    OTHER_INCOME = true,
    OTHER_EXPENSE = true,
}

local function rowWealthDelta(r)
    local rType = r and r.type
    if not rType then return 0 end
    local e = type(r.extra) == "table" and r.extra or nil
    if SELL_WEALTH_TYPES[rType] then
        local fee = (e and safeNum(e.fee, 0)) or 0
        local depRet = (e and safeNum(e.depositReturned, 0)) or 0
        local net = safeNum(r.total, 0) or 0
        local gross = (e and safeNum(e.gross, nil)) or max(0, net - depRet + fee)
        local cogs = safeNum(r.cogs, 0) or 0
        local depLost = max(0, safeNum(r.depLost, 0) or 0)
        return (gross - fee) - cogs - depLost
    elseif DEPOSIT_LOSS_TYPES[rType] then
        local depLost = e and safeNum(e.depLost, nil) or nil
        if (depLost == nil or depLost == 0) and safeNum(r.depLost, nil) then
            depLost = safeNum(r.depLost, 0) or 0
        end
        return -max(0, depLost or 0)
    elseif TURNIN_WEALTH_TYPES[rType] then
        return (safeNum(r.total, 0) or 0) - (safeNum(r.cogs, 0) or 0)
    elseif rType == "MONEY_TRANSFER" then
        if not (e and e.internal == true) then
            return safeNum(r.total, 0) or 0
        end
        return 0
    elseif rType == "CRAFT" then
        if e and e.serviceExpensed == true then
            local cogs = safeNum(r.cogs, 0) or 0
            if cogs > 0 then return -cogs end
        end
        return 0
    elseif rType == "MAIL_ITEM" then
        if e and e.serviceRole == "output_out" then
            local cogs = safeNum(r.cogs, 0) or 0
            if cogs > 0 then return -cogs end
        end
        return 0
    elseif CASH_WEALTH_TYPES[rType] then
        return safeNum(r.total, 0) or 0
    end
    -- Balance-sheet asset swaps (AH_BUY, VENDOR_BUY, COD_BUY, TRADE_BUY, VENDOR_BUYBACK,
    -- personal CRAFT, DESTROY, DISENCHANT_BROKEN, DISENCHANT_RECEIVE, internal MONEY_TRANSFER,
    -- AH_POST, AH_BID, AH_OUTBID) do not change total net wealth.
    return 0
end

local function readPortfolio(econKey, rangeKey)
    local Model = ns.Analytics and ns.Analytics.Model
    local p = nil
    local period = (rangeKey == "24h") and "7d" or (RANGE_DAYS[rangeKey] and rangeKey or "7d")
    if Model and type(Model.PortfolioSeries) == "function" then
        local ok, res = pcall(Model.PortfolioSeries, { char = "all", econ = econKey, period = period, skipIntraday = true })
        if ok and type(res) == "table" then p = res end
    elseif Model and type(Model.Compute) == "function" then
        local ok, res = pcall(Model.Compute, "portfolio", { char = "all", econ = econKey, period = period })
        if ok and type(res) == "table" then p = res end
    end
    if not p then
        p = { series = {}, latestTotal = 0, latestGold = 0, latestItems = 0, latestListed = 0, firstTotal = 0 }
    end
    if #(p.series or {}) == 0 and (p.latestTotal or 0) == 0 then
        local liveGold = (_G.GetMoney and safeNum(_G.GetMoney(), 0)) or 0
        return {
            series = p.series or {},
            latestTotal = liveGold,
            latestGold = liveGold,
            latestItems = 0,
            latestListed = 0,
            firstTotal = 0,
        }
    end
    return p
end

local function sumIntradayPointTotal(pt, econKey, Store, allowed, aliasToCanon)
    if type(pt) ~= "table" then return nil end
    local charsTbl = type(pt.chars) == "table" and pt.chars or nil
    if not charsTbl then
        if econKey and econKey ~= "all" and not matchesEcon(pt.econ, pt.char, econKey, Store) then
            return nil
        end
        local ptBf = (pt.backfilled == true)
        local ptFr = (pt.frozen == true)
        local explicit = safeNum(pt.total, nil) or safeNum(pt.wealth, nil)
        if explicit ~= nil then
            return max(0, floor(explicit + 0.5)), ptBf, ptFr
        end
        local g = safeNum(pt.gold, nil)
        local it = safeNum(pt.items, nil)
        local l = safeNum(pt.listed, nil)
        if g == nil and it == nil and l == nil then return nil end
        return max(0, floor((g or 0) + (it or 0) + (l or 0) + 0.5)), ptBf, ptFr
    end

    local byCanon = {}
    for charKey, snap in pairs(charsTbl) do
        if type(charKey) == "string" and type(snap) == "table" and matchesEcon(snap.econ, charKey, econKey, Store) then
            local canon = (aliasToCanon and aliasToCanon[charKey]) or charKey
            if not allowed or allowed[canon] then
                local isExact = (charKey == canon)
                local isFull = (charKey:find("--", 1, true) == nil)
                local cur = byCanon[canon]
                local take = (cur == nil)
                    or (isExact and not cur.isExact)
                    or (isExact == cur.isExact and isFull and not cur.isFull)
                    or (isExact == cur.isExact and isFull == cur.isFull and charKey < cur.char)
                if take then
                    byCanon[canon] = { char = charKey, snap = snap, isExact = isExact, isFull = isFull }
                end
            end
        end
    end

    local total = 0
    local countedGroups = 0
    local anyBackfilled = false
    local anyFrozen = (pt.frozen == true)
    for _, pick in pairs(byCanon) do
        local ws = pick.snap
        local explicit = safeNum(ws.total, nil) or safeNum(ws.wealth, nil)
        local val = explicit and max(0, floor(explicit + 0.5))
            or max(0, floor((safeNum(ws.gold, 0) or 0) + (safeNum(ws.items, 0) or 0) + (safeNum(ws.listed, 0) or 0) + 0.5))
        total = total + val
        if ws.backfilled == true or (ws.backfilled == nil and pt.backfilled == true) then
            anyBackfilled = true
        end
        if ws.frozen == true then
            anyFrozen = true
        end
        countedGroups = countedGroups + 1
    end
    if countedGroups == 0 then return nil end
    return total, anyBackfilled, anyFrozen
end

function Brief.BuildWealthChartSeries(wealthMode, rangeKey, econKey, portfolioData, nowOverride)
    local now = nowSec(nowOverride)
    local Store = ns.Analytics and ns.Analytics.Store
    local Model = ns.Analytics and ns.Analytics.Model
    local p = portfolioData or readPortfolio(econKey, rangeKey)
    local dailySeries = type(p.series) == "table" and p.series or {}
    local latestTotal = safeNum(p.latestTotal, 0) or 0
    if latestTotal == 0 and #dailySeries == 0 and _G.GetMoney then
        latestTotal = safeNum(_G.GetMoney(), 0) or 0
    end

    local effectiveMode = wealthMode
    if effectiveMode ~= "hourly" and effectiveMode ~= "daily" then
        if rangeKey == "24h" or #dailySeries < 2 then
            effectiveMode = "hourly"
        else
            effectiveMode = "daily"
        end
    end

    if effectiveMode == "daily" and #dailySeries >= 2 then
        local todayKey = dayKeyFromSec(now)
        local yesterdayKey = shiftDayKey(todayKey, -1, now)
        local snapsRoot = Store and Store.db and type(Store.db.snaps) == "table" and Store.db.snaps or nil
        local canonChars, canonSnaps = nil, nil
        if snapsRoot and Model and type(Model.ResolveCanonicalPortfolioChars) == "function" then
            local charSet = {}
            for ck, byDay in pairs(snapsRoot) do
                if type(ck) == "string" and type(byDay) == "table" then
                    for _, s in pairs(byDay) do
                        if type(s) == "table" and matchesEcon(s.econ, ck, econKey, Store) then
                            charSet[ck] = true
                            break
                        end
                    end
                end
            end
            if next(charSet) ~= nil then
                local okC, cList, cSnaps = pcall(Model.ResolveCanonicalPortfolioChars, charSet, { char = "all", econ = econKey })
                if okC and type(cList) == "table" and type(cSnaps) == "table" then
                    canonChars, canonSnaps = cList, cSnaps
                end
            end
        end
        local anyDailyBackfilled = false
        local yesterdayVal = nil
        local pts = {}
        for i, pt in ipairs(dailySeries) do
            local dayStr = pt.day or tostring(i)
            local isToday = (dayStr == todayKey)
            local dayBackfilled, dayFrozen, dayHasLive = false, false, false
            if snapsRoot and not isToday then
                if canonChars and canonSnaps then
                    for _, canon in ipairs(canonChars) do
                        local byDay = canonSnaps[canon]
                        local s = type(byDay) == "table" and byDay[dayStr] or nil
                        if type(s) == "table" and matchesEcon(s.econ, canon, econKey, Store) then
                            if s.backfilled == true then dayBackfilled = true else dayHasLive = true end
                            if s.frozen == true then dayFrozen = true end
                        end
                    end
                else
                    for ck, byDay in pairs(snapsRoot) do
                        if type(byDay) == "table" then
                            local s = byDay[dayStr]
                            if type(s) == "table" and matchesEcon(s.econ, ck, econKey, Store) then
                                if s.backfilled == true then dayBackfilled = true else dayHasLive = true end
                                if s.frozen == true then dayFrozen = true end
                            end
                        end
                    end
                end
            end
            if dayBackfilled then anyDailyBackfilled = true end
            local kind = isToday and "live" or (dayBackfilled and "backfilled" or "snapshot")
            local note = (kind == "live" and "Live current wealth")
                or (kind == "backfilled" and (dayHasLive and "Mixed live + backfilled snapshot" or "Backfilled (historical AH + ledger)"))
                or "Live recorded snapshot"
            local tag = (kind == "live" and "Live")
                or (kind == "backfilled" and "Backfill")
                or "Snapshot"
            local ptVal = safeNum(pt.total, 0) or 0
            if dayStr == yesterdayKey then
                yesterdayVal = ptVal
            end
            pts[#pts + 1] = {
                day = dayStr,
                label = (type(pt.day) == "string" and #pt.day >= 10) and pt.day:sub(6) or (pt.label or tostring(i)),
                value = ptVal,
                gold = safeNum(pt.gold, 0) or 0,
                items = safeNum(pt.items, 0) or 0,
                listed = safeNum(pt.listed, 0) or 0,
                sortKey = i,
                isReconstructed = false,
                isSnapshot = (kind == "snapshot"),
                isFrozen = dayFrozen,
                isBackfilled = dayBackfilled,
                pointKind = kind,
                hoverNote = note,
                hoverTag = tag,
            }
        end
        local firstVal = pts[1] and pts[1].value or latestTotal
        local lastVal = pts[#pts] and pts[#pts].value or latestTotal
        local rangeChange = lastVal - firstVal
        local change24h
        if yesterdayVal ~= nil then
            local currentVal = (pts[#pts] and pts[#pts].day == todayKey) and lastVal or latestTotal
            change24h = currentVal - yesterdayVal
        else
            local hourly24 = Brief.BuildWealthChartSeries("hourly", "24h", econKey, p, now)
            change24h = (type(hourly24) == "table" and safeNum(hourly24.change24h, 0)) or 0
        end
        return {
            mode = "daily",
            points = pts,
            usedFallback = false,
            isLedgerDerived = false,
            usedIntradaySnaps = false,
            isBackfilled = anyDailyBackfilled,
            latestTotal = latestTotal,
            change24h = change24h,
            rangeChange = rangeChange,
            dailyCount = #dailySeries,
        }
    end

    -- Hourly Wealth mode: lock recorded past hours to frozen DB.intradaySnaps when >= 2 points exist,
    -- otherwise fall back to 24-slot ledger net-wealth delta reconstruction.
    local todayKey = dayKeyFromSec(now)
    local yesterdayKey = shiftDayKey(todayKey, -1, now)
    local curHourFloor = floor(now / 3600) * 3600
    local start24h = curHourFloor - 23 * 3600
    local startDayKey = dayKeyFromSec(start24h)
    local iterFromDay = (startDayKey < yesterdayKey) and startDayKey or yesterdayKey

    local deltaBySlot = {}
    for slot = 1, 24 do
        deltaBySlot[slot] = 0
    end
    local hasDeltas = false

    if Store and Store.IterDays then
        Store.IterDays(iterFromDay, todayKey, function(day, rows)
            for i = 1, #(rows or {}) do
                local r = rows[i]
                if type(r) == "table" and matchesEcon(r.econ, r.char, econKey, Store) then
                    local d = rowWealthDelta(r)
                    if d ~= 0 then
                        local ts = safeNum(r.time, 0) or 0
                        if ts >= start24h and ts < curHourFloor + 3600 then
                            local slot = floor((ts - start24h) / 3600) + 1
                            if slot >= 1 and slot <= 24 then
                                deltaBySlot[slot] = deltaBySlot[slot] + d
                                hasDeltas = true
                            end
                        elseif day == todayKey and ts == 0 then
                            deltaBySlot[24] = deltaBySlot[24] + d
                            hasDeltas = true
                        end
                    end
                end
            end
        end)
    end

    local recordedSlot = {}
    local recordedTime = {}
    local recordedFrozen = {}
    local recordedBackfilled = {}
    local recordedCount = 0
    local hasFrozenPast = false
    local earliestSlot = nil
    local intraday = Store and Store.IntradaySnaps and Store.IntradaySnaps() or nil
    if type(intraday) == "table" then
        local slotLookup = {}
        local scanDays = {}
        local scanDaySeen = {}
        for slot = 1, 24 do
            local slotTs = start24h + (slot - 1) * 3600
            local dk = dayKeyFromSec(slotTs)
            local hk = format("%02d", hourFromSec(slotTs))
            local lk = dk .. "|" .. hk
            local list = slotLookup[lk]
            if not list then
                list = {}
                slotLookup[lk] = list
            end
            list[#list + 1] = slot
            if not scanDaySeen[dk] then
                scanDaySeen[dk] = true
                scanDays[#scanDays + 1] = dk
            end
        end
        if not scanDaySeen[yesterdayKey] then
            scanDaySeen[yesterdayKey] = true
            scanDays[#scanDays + 1] = yesterdayKey
        end
        if not scanDaySeen[todayKey] then
            scanDaySeen[todayKey] = true
            scanDays[#scanDays + 1] = todayKey
        end
        local matchedPoints = {}
        local unionSet = {}
        local legacySlotUsed = {}
        for dIdx = 1, #scanDays do
            local dk = scanDays[dIdx]
            local dayRec = intraday[dk]
            local ptsMap = type(dayRec) == "table" and (type(dayRec.points) == "table" and dayRec.points or dayRec) or nil
            if type(ptsMap) == "table" then
                for k, pt in pairs(ptsMap) do
                    if type(pt) == "table" then
                        local slot = nil
                        local ptTime = safeNum(pt.time, nil) or safeNum(pt.at, nil)
                        local kNum = safeNum(k, nil)
                        if (not ptTime or ptTime <= 0) and kNum and kNum >= 86400 then
                            ptTime = kNum
                        end
                        if ptTime and ptTime > 0 then
                            if ptTime >= start24h and ptTime < curHourFloor + 3600 then
                                local s = floor((ptTime - start24h) / 3600) + 1
                                if s >= 1 and s <= 24 then slot = s end
                            end
                        else
                            local hrNum = safeNum(pt.hour, nil)
                            if hrNum == nil then
                                if kNum and kNum >= 0 and kNum <= 23 then
                                    hrNum = kNum
                                elseif type(k) == "string" then
                                    hrNum = safeNum(k:match("^h(%d+)$"), nil)
                                end
                            end
                            if hrNum ~= nil and hrNum >= 0 and hrNum <= 23 then
                                local lk = dk .. "|" .. format("%02d", floor(hrNum))
                                local cands = slotLookup[lk]
                                if cands then
                                    for cIdx = 1, #cands do
                                        local cs = cands[cIdx]
                                        if not legacySlotUsed[cs] then
                                            slot = cs
                                            legacySlotUsed[cs] = true
                                            break
                                        end
                                    end
                                    if not slot then slot = cands[#cands] end
                                end
                            end
                        end
                        if slot then
                            matchedPoints[#matchedPoints + 1] = { slot = slot, pt = pt, curTime = ptTime or 0 }
                            if type(pt.chars) == "table" then
                                for ck, snap in pairs(pt.chars) do
                                    if type(ck) == "string" and type(snap) == "table" and matchesEcon(snap.econ, ck, econKey, Store) then
                                        unionSet[ck] = true
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        local allowed, aliasToCanon = nil, nil
        if next(unionSet) ~= nil and Model and type(Model.ResolveCanonicalPortfolioChars) == "function" then
            local okR, canons, _, aMap = pcall(Model.ResolveCanonicalPortfolioChars, unionSet, { char = "all", econ = econKey })
            if okR and type(canons) == "table" then
                allowed = {}
                for cIdx = 1, #canons do allowed[canons[cIdx]] = true end
                aliasToCanon = type(aMap) == "table" and aMap or nil
            end
        end

        for mIdx = 1, #matchedPoints do
            local mp = matchedPoints[mIdx]
            local slot = mp.slot
            local pt = mp.pt
            local curTime = mp.curTime
            local val, ptBackfilled, ptFrozen = sumIntradayPointTotal(pt, econKey, Store, allowed, aliasToCanon)
            if val ~= nil then
                local prevTime = recordedTime[slot]
                local isFrozenPt = (pt.frozen == true or ptFrozen == true)
                local isBfPt = (ptBackfilled == true)
                if recordedSlot[slot] == nil then
                    recordedCount = recordedCount + 1
                    recordedSlot[slot] = val
                    recordedTime[slot] = curTime
                    recordedFrozen[slot] = isFrozenPt
                    recordedBackfilled[slot] = isBfPt
                    if isFrozenPt and slot < 24 then hasFrozenPast = true end
                    if not earliestSlot or slot < earliestSlot then
                        earliestSlot = slot
                    end
                elseif prevTime == nil or curTime >= prevTime then
                    recordedSlot[slot] = val
                    recordedTime[slot] = curTime
                    recordedFrozen[slot] = isFrozenPt
                    recordedBackfilled[slot] = isBfPt
                    if isFrozenPt and slot < 24 then hasFrozenPast = true end
                end
            end
        end
    end

    local usedIntradaySnaps = ((recordedCount >= 2 or hasFrozenPast) and earliestSlot ~= nil)
    local wealth = {}
    if usedIntradaySnaps then
        wealth[earliestSlot] = max(0, recordedSlot[earliestSlot])
        for slot = earliestSlot - 1, 1, -1 do
            wealth[slot] = max(0, wealth[slot + 1] - deltaBySlot[slot + 1])
        end
        local lastVal = wealth[earliestSlot]
        for slot = earliestSlot, 23 do
            if recordedSlot[slot] ~= nil then
                lastVal = max(0, recordedSlot[slot])
            elseif slot > earliestSlot then
                lastVal = max(0, lastVal + deltaBySlot[slot])
            end
            wealth[slot] = lastVal
        end
        wealth[24] = max(0, latestTotal)
    else
        wealth[24] = max(0, latestTotal)
        for slot = 23, 1, -1 do
            wealth[slot] = max(0, wealth[slot + 1] - deltaBySlot[slot + 1])
        end
    end

    local pts = {}
    local seenHourlyDay = {}
    local anyBackfilled = false
    local hasLiveSnaps = false
    for slot = 1, 24 do
        local slotTs = start24h + (slot - 1) * 3600
        local hrStr = format("%02d:00", hourFromSec(slotTs))
        local dayBase = dayKeyFromSec(slotTs) .. " " .. hrStr
        local occ = (seenHourlyDay[dayBase] or 0) + 1
        seenHourlyDay[dayBase] = occ
        local label = (occ > 1) and (hrStr .. " #" .. tostring(occ)) or hrStr
        local dayVal = (occ > 1) and (dayBase .. " #" .. tostring(occ)) or dayBase
        local isSnap = (usedIntradaySnaps and slot < 24 and recordedSlot[slot] ~= nil) and true or false
        local isPtBackfilled = (isSnap and recordedBackfilled[slot] == true) and true or false
        local isPtFrozen = (isSnap and recordedFrozen[slot] == true) and true or false
        local isPtEstimated = (slot < 24 and not isSnap) and true or false
        if isPtBackfilled then anyBackfilled = true end
        if isSnap and not isPtBackfilled then hasLiveSnaps = true end
        local kind = (slot == 24 and "live")
            or (isPtBackfilled and "backfilled")
            or (isSnap and "snapshot")
            or "estimated"
        local note = (kind == "live" and "Live current wealth")
            or (kind == "backfilled" and "Backfilled (historical AH + ledger)")
            or (kind == "snapshot" and "Live recorded snapshot")
            or "Estimated from ledger deltas"
        local tag = (kind == "live" and "Live")
            or (kind == "backfilled" and "Backfill")
            or (kind == "snapshot" and "Snapshot")
            or "Est."
        pts[slot] = {
            day = dayVal,
            label = label,
            value = wealth[slot],
            delta = deltaBySlot[slot],
            sortKey = slotTs,
            isLedgerDerived = not usedIntradaySnaps,
            isSnapshot = isSnap,
            isFrozen = isPtFrozen,
            isBackfilled = isPtBackfilled,
            isEstimated = isPtEstimated,
            pointKind = kind,
            hoverNote = note,
            hoverTag = tag,
        }
    end

    local usedFallback = (not usedIntradaySnaps and hasDeltas)
    local delta24 = wealth[24] - wealth[1]
    return {
        mode = "hourly",
        points = pts,
        usedFallback = usedFallback,
        isLedgerDerived = not usedIntradaySnaps,
        usedIntradaySnaps = usedIntradaySnaps,
        isBackfilled = anyBackfilled,
        hasLiveSnaps = hasLiveSnaps,
        latestTotal = latestTotal,
        change24h = delta24,
        rangeChange = delta24,
        dailyCount = #dailySeries,
    }
end
Brief.ComputeWealthSeries = Brief.BuildWealthChartSeries

---------------------------------------------------------------------------------------------------
-- Reagent Price-Drop Impact Alerts (Your Top Crafts)
---------------------------------------------------------------------------------------------------
local function computeReagentBaseline(rgID, econKey, now)
    local curDay = floor(now / 86400)
    local db = _G.MerchantMasterDB

    -- (a) MarketScan.GetItemTrend7d: mean of prior days (pt.d < curDay)
    local MS = ns.MarketScan
    if MS and type(MS.GetItemTrend7d) == "function" then
        local ok, trend = pcall(MS.GetItemTrend7d, rgID, econKey, now)
        if ok and type(trend) == "table" and type(trend.points) == "table" then
            local sum, count = 0, 0
            local allSum, allCount = 0, 0
            for _, pt in ipairs(trend.points) do
                local p = type(pt) == "table" and safeNum(pt.price, nil)
                local d = type(pt) == "table" and safeNum(pt.d, nil)
                if p and p > 0 then
                    allSum = allSum + p
                    allCount = allCount + 1
                    if d and d < curDay then
                        sum = sum + p
                        count = count + 1
                    end
                end
            end
            if count > 0 then
                return sum / count, count, "trend7d"
            elseif allCount >= 2 then
                -- Exclude the newest point if all points share curDay
                local lastPt = trend.points[#trend.points]
                local lastP = type(lastPt) == "table" and safeNum(lastPt.price, 0) or 0
                if allCount > 1 and allSum > lastP then
                    return (allSum - lastP) / (allCount - 1), allCount - 1, "trend7d"
                end
            end
        end
    end

    -- (b) Pricing.GetItemHeatStrip24h.medianPrice/avgPrice or GetItemHeatmap.overall.medianPrice/avgPrice
    if ns.Pricing then
        if type(ns.Pricing.GetItemHeatStrip24h) == "function" then
            local ok, hs = pcall(ns.Pricing.GetItemHeatStrip24h, rgID, econKey)
            if ok and type(hs) == "table" then
                local medP = safeNum(hs.medianPrice, nil)
                local avgP = safeNum(hs.avgPrice, nil)
                local baseP = (medP and medP > 0) and medP or ((avgP and avgP > 0) and avgP or nil)
                if baseP then
                    local sc = safeNum(hs.totalSamples, nil)
                    if sc == nil then sc = safeNum(hs.sampleCount, nil) end
                    if sc == nil then sc = 1 end
                    return baseP, sc, "heat24h"
                end
            end
        end
        if type(ns.Pricing.GetItemHeatmap) == "function" then
            local ok, hm = pcall(ns.Pricing.GetItemHeatmap, rgID, econKey)
            if ok and type(hm) == "table" and type(hm.overall) == "table" then
                local medP = safeNum(hm.overall.medianPrice, nil)
                local avgP = safeNum(hm.overall.avgPrice, nil)
                local baseP = (medP and medP > 0) and medP or ((avgP and avgP > 0) and avgP or nil)
                if baseP then
                    local sc = safeNum(hm.overall.totalSamples, nil)
                    if sc == nil then sc = safeNum(hm.totalSamples, nil) end
                    if sc == nil then sc = safeNum(hm.overall.sampleCount, nil) end
                    if sc == nil then sc = 1 end
                    return baseP, sc, "heatmap"
                end
            end
        end
    end

    -- (c) QueryLocalSnapshot .historical or .marketValue
    if type(ns.QueryLocalSnapshot) == "function" then
        local ok, _, snapRec = pcall(ns.QueryLocalSnapshot, rgID, econKey)
        if ok and type(snapRec) == "table" then
            local baseP = safeNum(snapRec.historical, nil)
            if not baseP or baseP <= 0 then baseP = safeNum(snapRec.marketValue, nil) end
            if baseP and baseP > 0 then
                return baseP, 2, "snapshot"
            end
        end
    end

    -- (d) MarketScan.ReadHistory(db.ahHistory[econKey][rgID]) mean of prior samples s.t < latestAt
    if MS and type(MS.ReadHistory) == "function" and type(db) == "table"
        and type(db.ahHistory) == "table" and type(db.ahHistory[econKey]) == "table" then
        local raw = db.ahHistory[econKey][rgID]
        if raw then
            local ok, ring = pcall(MS.ReadHistory, raw)
            if ok and type(ring) == "table" and #ring >= 2 then
                local latestAt = 0
                for _, s in ipairs(ring) do
                    local st = type(s) == "table" and safeNum(s.t, 0) or 0
                    if st > latestAt then latestAt = st end
                end
                local sum, count = 0, 0
                for _, s in ipairs(ring) do
                    local st = type(s) == "table" and safeNum(s.t, 0) or 0
                    local sp = type(s) == "table" and safeNum(s.p, nil)
                    if sp and sp > 0 and st < latestAt then
                        sum = sum + sp
                        count = count + 1
                    end
                end
                if count > 0 then
                    return sum / count, count, "history"
                end
            end
        end
    end

    return nil, 0, nil
end

local function lookupRecipeBySpell(spellID)
    local id = safeNum(spellID, 0) or 0
    if id <= 0 then return nil end
    if ns.RECIPES_BY_SPELL and ns.RECIPES_BY_SPELL[id] then
        return ns.RECIPES_BY_SPELL[id]
    end
    local Model = ns.Analytics and ns.Analytics.Model
    if Model and Model.GetIndexes then
        local ok, idx = pcall(Model.GetIndexes)
        if ok and type(idx) == "table" and type(idx.RECIPE_BY_SPELL) == "table" then
            return idx.RECIPE_BY_SPELL[id]
        end
    end
    if type(ns.RECIPES) == "table" then
        for _, r in ipairs(ns.RECIPES) do
            if r and safeNum(r.spellID, 0) == id then return r end
        end
    end
    return nil
end

local function getFallbackRecipesByOutput()
    local recs = ns.RECIPES
    if type(recs) ~= "table" then return nil end
    local n = #recs
    if fallbackByOutputMap and fallbackByOutputRef == recs and fallbackByOutputCount == n then
        return fallbackByOutputMap
    end
    local map = {}
    for i = 1, n do
        local r = recs[i]
        if type(r) == "table" then
            local oid = safeNum(r.outputItemID, 0) or 0
            if oid > 0 and not map[oid] then
                map[oid] = r
            end
        end
    end
    fallbackByOutputRef = recs
    fallbackByOutputCount = n
    fallbackByOutputMap = map
    return map
end

local function lookupRecipeByOutput(itemID)
    local id = safeNum(itemID, 0) or 0
    if id <= 0 then return nil end
    local byOut = ns.RECIPES_BY_OUTPUT
    if type(byOut) == "table" and next(byOut) ~= nil then
        local list = byOut[id]
        if type(list) == "table" then
            if list.reagents then return list end
            if list[1] then return list[1] end
        end
        return nil
    end
    local map = getFallbackRecipesByOutput()
    return map and map[id] or nil
end

local function gatherCandidateRecipes(summary)
    local candidates = {}
    local seen = {}
    local function addRec(rec, isSuggested)
        if type(rec) ~= "table" then return end
        local key = rec.spellID and ("s:" .. tostring(rec.spellID))
            or (rec.outputItemID and ("i:" .. tostring(rec.outputItemID)))
            or rec.name
        if not key or seen[key] then return end
        seen[key] = true
        candidates[#candidates + 1] = {
            recipe = rec,
            isSuggested = isSuggested == true,
        }
    end

    -- 1. Ledger CRAFT history
    local craftRanked = {}
    for k, w in pairs((summary and summary.craftFreq) or {}) do
        craftRanked[#craftRanked + 1] = { key = k, weight = w }
    end
    tsort(craftRanked, function(a, b)
        if a.weight ~= b.weight then return a.weight > b.weight end
        return tostring(a.key or "") < tostring(b.key or "")
    end)
    for _, entry in ipairs(craftRanked) do
        if #candidates >= 25 then break end
        local sp = entry.key:match("^spell:(%d+)$")
        local oid = entry.key:match("^item:(%d+)$")
        local rec = sp and lookupRecipeBySpell(tonumber(sp)) or (oid and lookupRecipeByOutput(tonumber(oid)))
        if rec then addRec(rec, false) end
    end

    -- 2. Ledger AH_SELL output items that are craftable
    local ahRanked = {}
    for id, w in pairs((summary and summary.ahItemFreq) or {}) do
        ahRanked[#ahRanked + 1] = { itemID = id, weight = w }
    end
    tsort(ahRanked, function(a, b)
        if a.weight ~= b.weight then return a.weight > b.weight end
        return (a.itemID or 0) < (b.itemID or 0)
    end)
    for _, entry in ipairs(ahRanked) do
        if #candidates >= 28 then break end
        local rec = lookupRecipeByOutput(entry.itemID)
        if rec then addRec(rec, false) end
    end

    -- 3. Watchlist favorited recipes
    local WL = ns.Watchlist
    if WL and type(WL.GetEntries) == "function" then
        local ok, entries = pcall(WL.GetEntries)
        if ok and type(entries) == "table" then
            for _, ent in ipairs(entries) do
                if #candidates >= 30 then break end
                if type(ent) == "table" then
                    local rec = (ent.spellID and lookupRecipeBySpell(ent.spellID))
                        or (ent.itemID and lookupRecipeByOutput(ent.itemID))
                    if rec then addRec(rec, false) end
                end
            end
        end
    end

    -- 4. Cold-start fallback ("Suggested")
    if #candidates < 3 then
        local topCrafts = ns.app and ns.app.lastDashInsights and ns.app.lastDashInsights.topCrafts
        if type(topCrafts) == "table" then
            for _, row in ipairs(topCrafts) do
                if #candidates >= 25 then break end
                local rec = type(row) == "table" and (row.recipe or (row.spellID and lookupRecipeBySpell(row.spellID))
                    or (row.outputItemID and lookupRecipeByOutput(row.outputItemID)))
                if rec then addRec(rec, true) end
            end
        end
    end
    if #candidates < 3 and type(ns.RECIPES) == "table" then
        for i = 1, min(#ns.RECIPES, 25) do
            if #candidates >= 25 then break end
            local rec = ns.RECIPES[i]
            if type(rec) == "table" and rec.reagents then
                addRec(rec, true)
            end
        end
    end

    return candidates
end

function Brief.ComputeReagentPriceDrops(econKey, nowOverride, summaryOverride, priceBankOverride)
    local now = nowSec(nowOverride)
    local ek = resolveEconKey(econKey)
    local bank = priceBankOverride or (ns.app and ns.app.getUIPriceBank and ns.app.getUIPriceBank()) or nil
    local canCache = (summaryOverride == nil)
        or (ahCache.base ~= nil and summaryOverride.craftFreq == ahCache.base.craftFreq and summaryOverride.ahItemFreq == ahCache.base.ahItemFreq)

    local Store = ns.Analytics and ns.Analytics.Store
    local priceRev = (type(ns.GetPriceDataRevision) == "function" and ns.GetPriceDataRevision()) or ns.priceCacheEpoch or 0
    local accVer = Store and (Store.accountingVersion or Store.version or 0) or 0
    local ahVer = Store and (Store.ahSalesVersion or 0) or 0
    local wlVer = (ns.Watchlist and type(ns.Watchlist.GetVersion) == "function" and ns.Watchlist.GetVersion()) or 0
    local hourBucket = floor(now / 3600)
    local dropsSig = format("%s|%s|%s|%s|%s|%d", tostring(ek), tostring(priceRev), tostring(accVer), tostring(ahVer), tostring(wlVer), hourBucket)

    local getCanonFn = ns.GetCanonicalItemPrice
    local getVendorFn = ns.GetVendorBuyPrice
    local getCostFn = ns.GetReagentUnitCost
    local getListedFn = ns.GetNumListed
    local trendFn = ns.MarketScan and ns.MarketScan.GetItemTrend7d or nil
    local bySpellRef = ns.RECIPES_BY_SPELL
    local byOutRef = ns.RECIPES_BY_OUTPUT
    local insightsRef = ns.app and ns.app.lastDashInsights or nil
    local recipesRef = ns.RECIPES
    local recipesCount = type(recipesRef) == "table" and #recipesRef or 0

    if canCache and reagentDropsCache.sig == dropsSig and reagentDropsCache.alerts ~= nil
        and reagentDropsCache.priceBank == bank
        and reagentDropsCache.getCanonFn == getCanonFn
        and reagentDropsCache.getVendorFn == getVendorFn
        and reagentDropsCache.getCostFn == getCostFn
        and reagentDropsCache.getListedFn == getListedFn
        and reagentDropsCache.trendFn == trendFn
        and reagentDropsCache.bySpellRef == bySpellRef
        and reagentDropsCache.byOutRef == byOutRef
        and reagentDropsCache.insightsRef == insightsRef
        and reagentDropsCache.recipesRef == recipesRef
        and reagentDropsCache.recipesCount == recipesCount
        and not hasAnyPendingItemResolved(reagentDropsCache.alerts._pendingItemIDs) then
        return reagentDropsCache.alerts
    end

    local function storeDropsCache(res)
        if canCache then
            reagentDropsCache.sig = dropsSig
            reagentDropsCache.alerts = res
            reagentDropsCache.priceBank = bank
            reagentDropsCache.getCanonFn = getCanonFn
            reagentDropsCache.getVendorFn = getVendorFn
            reagentDropsCache.getCostFn = getCostFn
            reagentDropsCache.getListedFn = getListedFn
            reagentDropsCache.trendFn = trendFn
            reagentDropsCache.bySpellRef = bySpellRef
            reagentDropsCache.byOutRef = byOutRef
            reagentDropsCache.insightsRef = insightsRef
            reagentDropsCache.recipesRef = recipesRef
            reagentDropsCache.recipesCount = recipesCount
        end
        return res
    end

    local summary = summaryOverride or Brief.ComputeAHSalesSummary(ek, "30d", now)
    local candidates = gatherCandidateRecipes(summary)
    if #candidates == 0 then return storeDropsCache({}) end

    local beganEval = false
    if type(ns.BeginEval) == "function" then
        pcall(ns.BeginEval, bank)
        beganEval = true
    end

    local alerts = {}
    local alertPending = {}
    local okRun = pcall(function()
        local activeEconInfo = (type(ns.CurrentEconomyInfo) == "function") and ns.CurrentEconomyInfo() or nil
        local isActiveEcon = (type(activeEconInfo) == "table" and activeEconInfo.effectiveKey == ek)
        local reagentEval = {}
        local function evalReagent(rgID)
            local cached = reagentEval[rgID]
            if cached ~= nil then
                return cached ~= false and cached or nil
            end
            local vendorPrice = nil
            if type(getVendorFn) == "function" then
                local okV, vp = pcall(getVendorFn, rgID, ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[rgID], false)
                if okV then
                    vendorPrice = safeNum(vp, nil)
                    if vendorPrice and vendorPrice <= 0 then vendorPrice = nil end
                end
            elseif type(ns.VENDOR_REAGENTS) == "table" then
                vendorPrice = safeNum(ns.VENDOR_REAGENTS[rgID], nil)
                if vendorPrice and vendorPrice <= 0 then vendorPrice = nil end
            end

            local curUnit, listedQty
            if type(getCanonFn) == "function" then
                local okC, can = pcall(getCanonFn, rgID, ek)
                if okC and type(can) == "table" then
                    if can.isAbsent == true then
                        reagentEval[rgID] = false
                        return nil
                    end
                    curUnit = safeNum(can.price, nil)
                    listedQty = safeNum(can.listed, nil)
                end
            elseif isActiveEcon then
                local isVendor = false
                if type(getCostFn) == "function" then
                    curUnit, _, isVendor = getCostFn(rgID)
                elseif type(ns.GetItemMarketPrice) == "function" then
                    curUnit = ns.GetItemMarketPrice(rgID)
                end
                if isVendor == true then
                    reagentEval[rgID] = false
                    return nil
                end
                curUnit = safeNum(curUnit, nil)
                if type(getListedFn) == "function" then
                    listedQty = safeNum(getListedFn(rgID), nil)
                end
            end

            if not curUnit or curUnit <= 0 then
                reagentEval[rgID] = false
                return nil
            end
            if vendorPrice and vendorPrice <= curUnit then
                reagentEval[rgID] = false
                return nil
            end
            if listedQty ~= nil and listedQty <= 0 then
                reagentEval[rgID] = false
                return nil
            end
            local baselineUnit, sampleCount, baseSrc = computeReagentBaseline(rgID, ek, now)
            baselineUnit = safeNum(baselineUnit, nil)
            if not baselineUnit or baselineUnit <= 0 then
                reagentEval[rgID] = false
                return nil
            end
            if vendorPrice and baselineUnit > vendorPrice then
                baselineUnit = vendorPrice
            end
            if curUnit >= baselineUnit then
                reagentEval[rgID] = false
                return nil
            end
            -- Guard single-sample >10x spikes
            if baselineUnit > curUnit * 10 and (sampleCount or 0) <= 1 then
                reagentEval[rgID] = false
                return nil
            end
            local roundedCur = floor(curUnit + 0.5)
            local roundedBase = floor(baselineUnit + 0.5)
            if roundedCur <= 0 or roundedBase <= roundedCur then
                reagentEval[rgID] = false
                return nil
            end
            local unitSaved = roundedBase - roundedCur
            local dropPct = ((roundedCur - roundedBase) / roundedBase) * 100
            if dropPct > REAGENT_DROP_THRESHOLD then
                reagentEval[rgID] = false
                return nil
            end
            local rec = {
                reagentID = rgID,
                reagentName = resolveItemName(rgID, nil, alertPending),
                reagentIcon = resolveItemIcon(rgID, alertPending),
                curUnit = roundedCur,
                baselineUnit = roundedBase,
                unitSaved = unitSaved,
                dropPct = dropPct,
                baseSrc = baseSrc,
            }
            reagentEval[rgID] = rec
            return rec
        end

        local seenPair = {}
        for _, cand in ipairs(candidates) do
            local rec = cand.recipe
            local reagents = (type(ns.ResolveRecipeReagents) == "function" and ns.ResolveRecipeReagents(rec))
                or rec.reagents
            if type(reagents) == "table" then
                local numMade = max(1, safeNum(rec.numMade, 1) or 1)
                local recName = resolveItemName(rec.outputItemID, rec.name, alertPending)
                for _, rg in ipairs(reagents) do
                    local rgID = type(rg) == "table" and safeNum(rg.itemID or rg[1], 0) or 0
                    local rgQty = type(rg) == "table" and safeNum(rg.qty or rg[2], 0) or 0
                    if rgID > 0 and rgQty > 0 then
                        local pairKey = tostring(rec.spellID or rec.outputItemID or recName) .. ":" .. tostring(rgID)
                        if not seenPair[pairKey] then
                            seenPair[pairKey] = true
                            local ev = evalReagent(rgID)
                            if ev then
                                local craftSaved = floor(ev.unitSaved * rgQty + 0.5)
                                local perItemSaved = floor((ev.unitSaved * rgQty) / numMade + 0.5)
                                alerts[#alerts + 1] = {
                                    recipe = rec,
                                    recipeName = recName,
                                    spellID = safeNum(rec.spellID, nil),
                                    outputItemID = safeNum(rec.outputItemID, nil),
                                    numMade = numMade,
                                    isSuggested = cand.isSuggested,
                                    reagentID = ev.reagentID,
                                    reagentName = ev.reagentName,
                                    reagentIcon = ev.reagentIcon,
                                    reagentQty = rgQty,
                                    curUnit = ev.curUnit,
                                    baselineUnit = ev.baselineUnit,
                                    unitSaved = ev.unitSaved,
                                    craftSaved = craftSaved,
                                    perItemSaved = perItemSaved,
                                    dropPct = ev.dropPct,
                                    baseSrc = ev.baseSrc,
                                }
                            end
                        end
                    end
                end
            end
        end
    end)

    if beganEval and type(ns.EndEval) == "function" then
        pcall(ns.EndEval)
    end
    if not okRun then
        return {}
    end

    tsort(alerts, function(a, b)
        if a.isSuggested ~= b.isSuggested then return not a.isSuggested end
        if a.craftSaved ~= b.craftSaved then return a.craftSaved > b.craftSaved end
        if a.dropPct ~= b.dropPct then return a.dropPct < b.dropPct end
        local an, bn = tostring(a.recipeName or ""), tostring(b.recipeName or "")
        if an ~= bn then return an < bn end
        return (a.reagentID or 0) < (b.reagentID or 0)
    end)

    if #alerts > MAX_ALERTS then
        local capped = {}
        for i = 1, MAX_ALERTS do capped[i] = alerts[i] end
        capped._pendingItemIDs = (next(alertPending) ~= nil) and alertPending or nil
        return storeDropsCache(capped)
    end
    alerts._pendingItemIDs = (next(alertPending) ~= nil) and alertPending or nil
    return storeDropsCache(alerts)
end

---------------------------------------------------------------------------------------------------
-- UI Construction Helpers (Zero Unicode, Skin-Aware, host_fixture-Safe)
---------------------------------------------------------------------------------------------------
local function createCardFrame(parent, borderKey)
    local T = ns.Theme
    local frame = CreateFrame("Frame", nil, parent)
    frame._surface = T.NineApple(frame, "glass_r10", "cardBg", borderKey or false, { noSpecular = true })

    -- Custom Warcraft skin surface, kpi_bg plate & edges (matches UI_Theme CreateKpiCard)
    local skinTile = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    skinTile:SetAllPoints()
    skinTile:Hide()
    frame._skinTile = skinTile

    local skinBg = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    skinBg:SetAllPoints()
    skinBg:Hide()
    frame._skinBg = skinBg

    local function syncSkinTile()
        if not (T and T.IsCustomSkin and T.IsCustomSkin()) then return end
        if skinTile.SetHorizTile then skinTile:SetHorizTile(false) end
        if skinTile.SetVertTile then skinTile:SetVertTile(false) end
        if skinTile.SetTexCoord then skinTile:SetTexCoord(0, 1, 0, 1) end
    end
    frame._syncSkinTile = syncSkinTile
    if frame.HookScript then
        frame:HookScript("OnSizeChanged", syncSkinTile)
        frame:HookScript("OnShow", syncSkinTile)
    end

    local skinEdges = {}
    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        local edge = frame:CreateTexture(nil, "BORDER", nil, 2)
        if side == "top" then
            edge:SetPoint("TOPLEFT", 0, 0); edge:SetPoint("TOPRIGHT", 0, 0); edge:SetHeight(1)
        elseif side == "bottom" then
            edge:SetPoint("BOTTOMLEFT", 0, 0); edge:SetPoint("BOTTOMRIGHT", 0, 0); edge:SetHeight(1)
        elseif side == "left" then
            edge:SetPoint("TOPLEFT", 0, 0); edge:SetPoint("BOTTOMLEFT", 0, 0); edge:SetWidth(1)
        else
            edge:SetPoint("TOPRIGHT", 0, 0); edge:SetPoint("BOTTOMRIGHT", 0, 0); edge:SetWidth(1)
        end
        edge:Hide()
        skinEdges[#skinEdges + 1] = edge
    end
    frame._skinEdges = skinEdges

    function frame:PaintCard(pal)
        pal = pal or getPalette()
        local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
        if self._surface then
            if self._surface.UpdateTheme then
                self._surface:UpdateTheme("cardBg", borderKey or false)
            end
            if self._surface.SetShown then
                self._surface:SetShown(not custom)
            elseif custom and self._surface.Hide then
                self._surface:Hide()
            elseif not custom and self._surface.Show then
                self._surface:Show()
            end
        end
        if custom and pal.frameBorder and T.GetSkinAsset and T.GetSkin then
            local skinName = T.GetSkin()
            local tex = T.GetSkinAsset(skinName, "surface")
            if tex then
                self._skinTile:SetTexture(tex, "CLAMP", "CLAMP")
                syncSkinTile()
                self._skinTile:Show()
            else
                self._skinTile:Hide()
            end
            local kpiTex = T.GetSkinAsset(skinName, "kpi_bg")
            if kpiTex and self._skinBg then
                self._skinBg:SetTexture(kpiTex)
                self._skinBg:Show()
            elseif self._skinBg then
                self._skinBg:Hide()
            end
            local fb = pal.frameBorder
            for _, e in ipairs(self._skinEdges) do
                e:SetColorTexture(fb[1], fb[2], fb[3], 0.85)
                e:Show()
            end
        else
            self._skinTile:Hide()
            if self._skinBg then self._skinBg:Hide() end
            for _, e in ipairs(self._skinEdges) do e:Hide() end
        end
    end

    return frame
end

local function makeFS(parent, size, weight, justifyH)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetJustifyH(justifyH or "LEFT")
    fs:SetWordWrap(false)
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    applyFont(fs, size or 12, weight or "regular")
    return fs
end

local function createCompactKpi(parent, hasWealthBar)
    local card = createCardFrame(parent, false)
    card.titleFs = makeFS(card, 11, "semibold", "LEFT")
    card.titleFs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
    card.titleFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -10)

    card.valueFs = makeFS(card, 20, "semibold", "LEFT")
    card.valueFs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -26)
    card.valueFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -26)

    if hasWealthBar then
        local barWrap = CreateFrame("Frame", nil, card)
        barWrap:SetHeight(5)
        barWrap:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 26)
        barWrap:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 26)

        local track = barWrap:CreateTexture(nil, "BACKGROUND")
        track:SetAllPoints()
        barWrap.track = track

        barWrap.segGold = barWrap:CreateTexture(nil, "ARTWORK")
        barWrap.segItems = barWrap:CreateTexture(nil, "ARTWORK")
        barWrap.segListed = barWrap:CreateTexture(nil, "ARTWORK")
        card.wealthBar = barWrap
    end

    card.subFs = makeFS(card, 11, "regular", "LEFT")
    card.subFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 9)
    card.subFs:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 9)

    card._valueColorKey = "text"
    card._subColorKey = "textSecondary"

    function card:PaintKpi(pal)
        pal = pal or getPalette()
        self:PaintCard(pal)
        applyFont(self.titleFs, 11, "semibold")
        applyFont(self.valueFs, 20, "semibold")
        applyFont(self.subFs, 11, "regular")
        setTextColor(self.titleFs, pal.textSecondary)
        setTextColor(self.valueFs, pal[self._valueColorKey] or pal.text)
        setTextColor(self.subFs, pal[self._subColorKey] or pal.textSecondary)
        if self.wealthBar then
            local sep = pal.separator or { 1, 1, 1, 0.14 }
            self.wealthBar.track:SetColorTexture(sep[1], sep[2], sep[3], 0.25)
            local cGold = pal.accentOrange or { 1.0, 0.72, 0.18, 1 }
            local cItems = pal.accentBlue or { 0.20, 0.60, 1.0, 1 }
            local cListed = pal.accentGreen or { 0.19, 0.82, 0.35, 1 }
            applyHorizontalGradient(self.wealthBar.segGold,
                { cGold[1] * 0.82, cGold[2] * 0.82, cGold[3] * 0.82, 0.90 },
                { cGold[1], cGold[2], cGold[3], 0.98 },
                { cGold[1], cGold[2], cGold[3], 0.95 })
            applyHorizontalGradient(self.wealthBar.segItems,
                { cItems[1] * 0.82, cItems[2] * 0.82, cItems[3] * 0.82, 0.90 },
                { cItems[1], cItems[2], cItems[3], 0.98 },
                { cItems[1], cItems[2], cItems[3], 0.95 })
            applyHorizontalGradient(self.wealthBar.segListed,
                { cListed[1] * 0.82, cListed[2] * 0.82, cListed[3] * 0.82, 0.90 },
                { cListed[1], cListed[2], cListed[3], 0.98 },
                { cListed[1], cListed[2], cListed[3], 0.95 })
        end
    end

    function card:SetWealthRatios(goldVal, itemsVal, listedVal)
        local wb = self.wealthBar
        if not wb then return end
        local g = max(0, safeNum(goldVal, 0) or 0)
        local it = max(0, safeNum(itemsVal, 0) or 0)
        local li = max(0, safeNum(listedVal, 0) or 0)
        local tot = g + it + li
        wb._ratios = { g = g, it = it, li = li, tot = tot }
        local w = max(1, (safeNum(self:GetWidth(), 240) or 240) - 24)
        if tot <= 0 then
            wb.segGold:Hide(); wb.segItems:Hide(); wb.segListed:Hide()
            return
        end
        local wG = floor(w * (g / tot) + 0.5)
        local wI = floor(w * (it / tot) + 0.5)
        local wL = max(0, w - wG - wI)
        if g > 0 and wG < 2 then wG = 2 end
        if it > 0 and wI < 2 then wI = 2 end
        if li > 0 and wL < 2 then wL = 2 end
        local sumW = wG + wI + wL
        if sumW > w then
            local over = sumW - w
            if wG >= wI and wG >= wL then wG = max(0, wG - over)
            elseif wI >= wL then wI = max(0, wI - over)
            else wL = max(0, wL - over) end
        end
        local x = 0
        if wG > 0 then
            wb.segGold:ClearAllPoints()
            wb.segGold:SetPoint("TOPLEFT", wb, "TOPLEFT", x, 0)
            wb.segGold:SetSize(wG, 5)
            wb.segGold:Show()
            x = x + wG
        else
            wb.segGold:Hide()
        end
        if wI > 0 then
            wb.segItems:ClearAllPoints()
            wb.segItems:SetPoint("TOPLEFT", wb, "TOPLEFT", x, 0)
            wb.segItems:SetSize(wI, 5)
            wb.segItems:Show()
            x = x + wI
        else
            wb.segItems:Hide()
        end
        if wL > 0 then
            wb.segListed:ClearAllPoints()
            wb.segListed:SetPoint("TOPLEFT", wb, "TOPLEFT", x, 0)
            wb.segListed:SetSize(wL, 5)
            wb.segListed:Show()
        else
            wb.segListed:Hide()
        end
    end

    return card
end

local function createSegmentedFallback(parent, items, opts)
    return ns.Theme.CreateSegmentedControl(parent, items, opts)
end

local function createBadgeFallback(parent, text, variant, opts)
    return ns.Theme.CreateBadgePill(parent, text, variant, opts)
end

local function attachTooltip(ctrl, titleOrFn, bodyOrFn, anchor)
    if not ctrl then return end
    if ctrl.EnableMouse then ctrl:EnableMouse(true) end
    local function onEnter(self)
        if not _G.GameTooltip then return end
        local title = (type(titleOrFn) == "function") and titleOrFn(self) or titleOrFn
        if not title or title == "" then return end
        local body = (type(bodyOrFn) == "function") and bodyOrFn(self) or bodyOrFn
        _G.GameTooltip:SetOwner(self, anchor or "ANCHOR_BOTTOM")
        _G.GameTooltip:ClearLines()
        _G.GameTooltip:AddLine(tostring(title), 1, 0.82, 0.2)
        if type(body) == "table" then
            for i = 1, #body do
                local line = body[i]
                if type(line) == "table" then
                    _G.GameTooltip:AddDoubleLine(tostring(line[1] or ""), tostring(line[2] or ""), 0.78, 0.82, 0.88, 1, 1, 1)
                elseif line ~= nil and line ~= "" then
                    _G.GameTooltip:AddLine(tostring(line), 0.85, 0.88, 0.92, true)
                end
            end
        elseif body and body ~= "" then
            _G.GameTooltip:AddLine(tostring(body), 0.85, 0.88, 0.92, true)
        end
        liftTooltip()
        _G.GameTooltip:Show()
    end
    local function onLeave()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end
    if ctrl.HookScript then
        ctrl:HookScript("OnEnter", onEnter)
        ctrl:HookScript("OnLeave", onLeave)
    elseif ctrl.SetScript then
        local prevEnter = ctrl.GetScript and ctrl:GetScript("OnEnter")
        local prevLeave = ctrl.GetScript and ctrl:GetScript("OnLeave")
        ctrl:SetScript("OnEnter", function(self, ...)
            if prevEnter then prevEnter(self, ...) end
            onEnter(self)
        end)
        ctrl:SetScript("OnLeave", function(self, ...)
            if prevLeave then prevLeave(self, ...) end
            onLeave()
        end)
    end
end

local function createBentoPanel(parent, titleText)
    local card = createCardFrame(parent, false)
    local hdr = CreateFrame("Frame", nil, card)
    hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, 0)
    hdr:SetHeight(32)
    card.header = hdr

    local titleFs = makeFS(hdr, 12, "semibold", "LEFT")
    titleFs:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    titleFs:SetText(titleText or "")
    card.titleFs = titleFs

    local badge = createBadgeFallback(hdr, "", "neutral", { height = 18, fontSize = 10, padX = 10 })
    badge.frame:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)
    card.badge = badge

    titleFs:SetPoint("RIGHT", badge.frame, "LEFT", -8, 0)

    local sep = card:CreateTexture(nil, "BORDER")
    sep:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -32)
    sep:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, -32)
    sep:SetHeight(1)
    card.headerSep = sep

    local body = CreateFrame("Frame", nil, card)
    body:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -35)
    body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -6, 6)
    card.body = body

    local emptyFs = makeFS(body, 11, "regular", "CENTER")
    emptyFs:SetPoint("LEFT", body, "LEFT", 12, 0)
    emptyFs:SetPoint("RIGHT", body, "RIGHT", -12, 0)
    emptyFs:SetWordWrap(true)
    if emptyFs.SetMaxLines then emptyFs:SetMaxLines(3) end
    emptyFs:Hide()
    card.emptyFs = emptyFs

    -- Lightweight pure-texture scroll track + thumb (works in both WoW 16001 and host_fixture)
    local scrollTrack = body:CreateTexture(nil, "BORDER")
    scrollTrack:SetPoint("TOPRIGHT", body, "TOPRIGHT", -1, -2)
    scrollTrack:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -1, 2)
    scrollTrack:SetWidth(4)
    scrollTrack:Hide()
    card.scrollTrack = scrollTrack

    local scrollThumb = body:CreateTexture(nil, "ARTWORK")
    scrollThumb:SetWidth(4)
    scrollThumb:Hide()
    card.scrollThumb = scrollThumb

    local scrollHit = CreateFrame("Frame", nil, body)
    scrollHit:SetWidth(12)
    scrollHit:EnableMouse(true)
    if scrollHit.EnableMouseWheel then scrollHit:EnableMouseWheel(true) end
    if body.GetFrameLevel and scrollHit.SetFrameLevel then
        scrollHit:SetFrameLevel((body:GetFrameLevel() or 1) + 4)
    end
    scrollHit:Hide()
    card.scrollHit = scrollHit

    local sbState = { maxOff = 0, thumbH = 24, travel = 0, thumbTopY = 0, dragging = false, dragStartY = 0, dragStartOff = 0 }
    local function stopScrollDrag()
        sbState.dragging = false
        if scrollHit.SetScript then scrollHit:SetScript("OnUpdate", nil) end
    end
    scrollHit._stopDrag = stopScrollDrag

    local function readSafeCursorY()
        if type(_G.GetCursorPosition) ~= "function" then return nil end
        local okC, _, cy = pcall(_G.GetCursorPosition)
        if not okC then return nil end
        local ncy = safeNum(cy, nil)
        if not ncy then return nil end
        local sc = 1
        if scrollHit.GetEffectiveScale then
            local okS, s = pcall(scrollHit.GetEffectiveScale, scrollHit)
            local nsVal = okS and safeNum(s, nil) or nil
            if nsVal and nsVal > 0 then sc = nsVal end
        end
        return ncy / sc
    end

    scrollHit:SetScript("OnMouseWheel", function(_, delta)
        if card.ScrollBy then card:ScrollBy(-(delta or 0)) end
    end)
    scrollHit:SetScript("OnMouseDown", function(_, button)
        local okBtn, isLeft = pcall(function() return button == "LeftButton" end)
        if not (okBtn and isLeft) then return end
        if sbState.maxOff <= 0 then return end
        local cy = readSafeCursorY()
        local okT, rawTop = pcall(scrollHit.GetTop, scrollHit)
        local topY = okT and safeNum(rawTop, nil) or nil
        if not (cy and topY) then return end
        local localY = topY - cy
        if localY < sbState.thumbTopY or localY > (sbState.thumbTopY + sbState.thumbH) then
            local targetTop = clamp(localY - sbState.thumbH * 0.5, 0, max(1, sbState.travel))
            local frac = (sbState.travel > 0) and clamp(targetTop / sbState.travel, 0, 1) or 0
            if card.SetScrollOffset then
                card:SetScrollOffset(floor(frac * sbState.maxOff + 0.5))
            end
        end
        sbState.dragging = true
        sbState.dragStartY = cy
        sbState.dragStartOff = (card.GetScrollOffset and safeNum(card:GetScrollOffset(), 0)) or 0
        scrollHit:SetScript("OnUpdate", function()
            if not sbState.dragging or not isViewVisible(scrollHit) then stopScrollDrag(); return end
            if type(_G.IsMouseButtonDown) == "function" then
                local okD, down = pcall(_G.IsMouseButtonDown, "LeftButton")
                if okD and not (_G.issecretvalue and _G.issecretvalue(down)) and down == false then stopScrollDrag(); return end
            end
            local curY = readSafeCursorY()
            if not curY then stopScrollDrag(); return end
            if sbState.travel > 0 and sbState.maxOff > 0 then
                local dy = sbState.dragStartY - curY
                local newOff = clamp(floor(sbState.dragStartOff + (dy / sbState.travel) * sbState.maxOff + 0.5), 0, sbState.maxOff)
                if card.SetScrollOffset then card:SetScrollOffset(newOff) end
            end
        end)
    end)
    scrollHit:SetScript("OnMouseUp", stopScrollDrag)
    scrollHit:SetScript("OnHide", stopScrollDrag)

    function card:UpdateScrollThumb(totalCount, visibleCount, offset, topInset)
        local maxOff = max(0, (totalCount or 0) - (visibleCount or 1))
        sbState.maxOff = maxOff
        if maxOff <= 0 then
            stopScrollDrag()
            self.scrollTrack:Hide()
            self.scrollThumb:Hide()
            self.scrollHit:Hide()
            return
        end
        local insetTop = max(0, safeNum(topInset, 0) or 0)
        local bodyH = max(24, (safeNum(self.body:GetHeight(), 200) or 200) - 4 - insetTop)
        local thumbH = max(18, floor(bodyH * (visibleCount / totalCount) + 0.5))
        if thumbH > bodyH then thumbH = bodyH end
        local travel = max(0, bodyH - thumbH)
        local ratio = clamp((offset or 0) / maxOff, 0, 1)
        local thumbTopRel = floor(travel * ratio + 0.5)
        local yOff = -(2 + insetTop) - thumbTopRel
        sbState.thumbH = thumbH
        sbState.travel = travel
        sbState.thumbTopY = thumbTopRel
        self.scrollTrack:ClearAllPoints()
        self.scrollTrack:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -1, -(2 + insetTop))
        self.scrollTrack:SetPoint("BOTTOMRIGHT", self.body, "BOTTOMRIGHT", -1, 2)
        self.scrollTrack:SetWidth(4)
        self.scrollTrack:Show()
        self.scrollThumb:ClearAllPoints()
        self.scrollThumb:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -1, yOff)
        self.scrollThumb:SetSize(4, thumbH)
        self.scrollThumb:Show()
        self.scrollHit:ClearAllPoints()
        self.scrollHit:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", 0, -(2 + insetTop))
        self.scrollHit:SetPoint("BOTTOMRIGHT", self.body, "BOTTOMRIGHT", 0, 2)
        self.scrollHit:SetWidth(12)
        self.scrollHit:Show()
    end

    function card:PaintPanel(pal)
        pal = pal or getPalette()
        self:PaintCard(pal)
        applyFont(self.titleFs, 12, "semibold")
        setTextColor(self.titleFs, pal.text)
        setTextColor(self.emptyFs, pal.textMuted)
        local s = pal.separator or { 1, 1, 1, 0.14 }
        self.headerSep:SetColorTexture(s[1], s[2], s[3], (s[4] or 0.4) * 0.50)
        self.scrollTrack:SetColorTexture(s[1], s[2], s[3], 0.18)
        local tm = pal.textMuted or { 0.6, 0.6, 0.65, 0.65 }
        self.scrollThumb:SetColorTexture(tm[1], tm[2], tm[3], 0.60)
    end

    return card
end

---------------------------------------------------------------------------------------------------
-- Main View Factory: ns.DashboardBrief.Create(parent, opts)
---------------------------------------------------------------------------------------------------
function Brief.Create(parent, opts)
    opts = opts or {}
    local T = ns.Theme
    local Chart = ns.Analytics and ns.Analytics.Chart

    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)

    local db = function() return type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or {} end
    local savedRange = db().dashboardBriefRange
    if not RANGE_DAYS[savedRange] then savedRange = "7d" end

    local state = {
        rangeKey = savedRange,
        mode = (db().dashboardMode == "classic" or db().dashboardMode == "bloomberg") and db().dashboardMode or "brief",
        wealthMode = "auto", -- "auto" | "hourly" | "daily"
        effectiveWealthMode = "hourly",
        width = max(960, safeNum(parent and parent.GetWidth and parent:GetWidth(), 1080) or 1080),
        height = max(540, safeNum(parent and parent.GetHeight and parent:GetHeight(), 642) or 642),
        salesOffset = 0,
        alertsOffset = 0,
        bestOffset = 0,
        visibleSalesRows = 8,
        visibleAlertRows = 6,
        visibleBestRows = 6,
        summary = nil,
        portfolio = nil,
        wealthSeries = nil,
        alerts = {},
        lastNowOverride = nil,
    }
    view._state = state

    local function openDeep(targetSpec)
        if not targetSpec then return end
        local fn = opts.onOpenDeepAnalysis or (ns.app and ns.app.openDeepAnalysis)
        if type(fn) == "function" then
            fn(targetSpec, { tab = "dashboard", mode = "brief" })
        end
    end

    local function addReagentToCart(itemID, qty, name)
        local id = safeNum(itemID, 0) or 0
        if id <= 0 then return false end
        local q = max(1, floor(safeNum(qty, 1) or 1))
        if type(opts.onAddToCart) == "function" then
            return opts.onAddToCart(id, q, name) ~= false
        end
        local cur = ns.app
        if cur and type(cur.addUnifiedShoppingItem) == "function" then
            cur.addUnifiedShoppingItem({
                key = "item:" .. tostring(id),
                name = name or resolveItemName(id),
                itemID = id,
                qty = q,
                demandList = { { itemID = id, qty = q, role = "Reagent Deal" } },
                sourceLabel = "Morning Brief",
            })
            return true
        end
        return false
    end

    -----------------------------------------------------------------------------------------------
    -- Row 0: Greeting Banner (height = 32)
    -----------------------------------------------------------------------------------------------
    local banner = CreateFrame("Frame", nil, view)
    banner:SetHeight(32)
    view.banner = banner

    local greetingFs = makeFS(banner, 15, "semibold", "LEFT")
    greetingFs:SetPoint("LEFT", banner, "LEFT", 2, 0)
    greetingFs:SetText(Brief.GetGreeting(nil, opts.getPlayerName and opts.getPlayerName()))
    view.greetingFs = greetingFs

    local metaPill = createBadgeFallback(banner, "Normal-Horde", "neutral", { height = 20, fontSize = 10, padX = 12 })
    metaPill.frame:SetPoint("LEFT", greetingFs, "RIGHT", 10, 0)
    view.metaPill = metaPill

    local modeSeg = createSegmentedFallback(banner, {
        { key = "bloomberg", label = "GoblinTV",      width = 88 },
        { key = "brief",     label = "Morning Brief", width = 102 },
        { key = "classic",   label = "Market Pulse",  width = 96 },
    }, {
        height = 26,
        fontSize = 11,
        activeKey = state.mode,
        onChange = function(k)
            local m = (k == "classic" or k == "bloomberg") and k or "brief"
            state.mode = m
            if type(_G.MerchantMasterDB) == "table" then
                _G.MerchantMasterDB.dashboardMode = m
            end
            if type(opts.onModeChange) == "function" then
                opts.onModeChange(m)
            end
        end,
    })
    modeSeg.frame:SetPoint("RIGHT", banner, "RIGHT", -2, 0)
    view.modeSeg = modeSeg
    if type(modeSeg.buttons) == "table" then
        attachTooltip(modeSeg.buttons.bloomberg, "GoblinTV Mode", "Multi-pane broadcast market terminal with live stage charts and ticker rail.")
        attachTooltip(modeSeg.buttons.brief, "Morning Brief Mode", "Executive summary of AH profit, wealth breakdown, and reagent price drops.")
        attachTooltip(modeSeg.buttons.classic, "Market Pulse Mode", "Classic Market Pulse overview with top crafts and outliers.")
    end

    local rangeSeg = createSegmentedFallback(banner, {
        { key = "24h", label = "24h", width = 36 },
        { key = "7d",  label = "7d",  width = 34 },
        { key = "14d", label = "14d", width = 38 },
        { key = "30d", label = "30d", width = 38 },
    }, {
        height = 26,
        fontSize = 11,
        activeKey = state.rangeKey,
        onChange = function(k)
            if not RANGE_DAYS[k] then return end
            state.rangeKey = k
            if type(_G.MerchantMasterDB) == "table" then
                _G.MerchantMasterDB.dashboardBriefRange = k
            end
            if k == "24h" then
                state.wealthMode = "hourly"
            elseif state.wealthMode ~= "daily" then
                state.wealthMode = "auto"
            end
            state.lastRenderSig = nil
            view:Refresh(false)
        end,
    })
    rangeSeg.frame:SetPoint("RIGHT", modeSeg.frame, "LEFT", -8, 0)
    view.rangeSeg = rangeSeg
    if type(rangeSeg.buttons) == "table" then
        for rk, btn in pairs(rangeSeg.buttons) do
            attachTooltip(btn, "Time Range (" .. tostring(rk):upper() .. ")", "Filter AH profit chart, best item KPI, and sales summary to this window.")
        end
    end

    local function fitBannerHeader()
        local w = safeNum(state.width, safeNum(banner and banner.GetWidth and banner:GetWidth(), 1036)) or 1036
        local modeW = safeNum(modeSeg.frame and modeSeg.frame.GetWidth and modeSeg.frame:GetWidth(), 286) or 286
        local rangeW = safeNum(rangeSeg.frame and rangeSeg.frame.GetWidth and rangeSeg.frame:GetWidth(), 146) or 146
        local pillW = safeNum(metaPill.frame and metaPill.frame.GetWidth and metaPill.frame:GetWidth(), 160) or 160
        local maxGreetW = max(160, w - modeW - rangeW - pillW - 32)
        local strW = greetingFs.GetUnboundedStringWidth and safeNum(greetingFs:GetUnboundedStringWidth(), nil) or nil
        if not strW or strW <= 0 then
            if greetingFs.SetWidth then greetingFs:SetWidth(0) end
            strW = greetingFs.GetStringWidth and safeNum(greetingFs:GetStringWidth(), 0) or 0
        end
        if strW > maxGreetW then
            greetingFs:SetWidth(maxGreetW)
        elseif greetingFs.SetWidth then
            greetingFs:SetWidth(0)
        end
    end

    -----------------------------------------------------------------------------------------------
    -- Row 1: 4 Executive KPI Cards (kpiH = 86..92, zero internal overlap)
    -----------------------------------------------------------------------------------------------
    local kpiToday = createCompactKpi(view, false)
    local kpiYesterday = createCompactKpi(view, false)
    local kpiWealth = createCompactKpi(view, true)
    local kpiBest = createCompactKpi(view, false)
    view.kpis = { kpiToday, kpiYesterday, kpiWealth, kpiBest }
    view.kpiToday = kpiToday
    view.kpiYesterday = kpiYesterday
    view.kpiWealth = kpiWealth
    view.kpiBest = kpiBest

    kpiToday.titleFs:SetText("TODAY'S PROFIT (AH)")
    kpiYesterday.titleFs:SetText("YESTERDAY'S PROFIT (AH)")
    kpiWealth.titleFs:SetText("TOTAL WEALTH")
    kpiBest.titleFs:SetText("BEST AH ITEM (7D)")

    attachTooltip(kpiToday, "Today's AH Profit", function()
        local sum = state.summary
        if not sum then return "Tracks net AH sales profit recorded today." end
        return {
            { "Net AH Profit", formatCopper(sum.todayProfit or 0, true) },
            { "AH Sales Today", tostring(sum.todaySalesCount or 0) },
            "Includes AH sales only (excludes vendor, trade, and COD).",
        }
    end)
    attachTooltip(kpiYesterday, "Yesterday's AH Profit", function()
        local sum = state.summary
        if not sum then return "Completed AH profit from yesterday vs 7-day average." end
        local lines = {
            { "Yesterday Profit", formatCopper(sum.yesterdayProfit or 0, true) },
        }
        if sum.yesterdayDeltaPct ~= nil then
            lines[#lines + 1] = { "7d Completed Avg", formatCopper(sum.avg7dCompleted or 0, false) }
            lines[#lines + 1] = { "Delta vs 7d Avg", formatSignedPct(sum.yesterdayDeltaPct) }
        else
            lines[#lines + 1] = "No 7-day completed baseline yet."
        end
        return lines
    end)
    attachTooltip(kpiWealth, "Total Wealth Breakdown", function()
        local port = state.portfolio or {}
        local ws = state.wealthSeries or {}
        local tot = ws.latestTotal or port.latestTotal or 0
        local g = safeNum(port.latestGold, 0) or 0
        local it = safeNum(port.latestItems, 0) or 0
        local li = safeNum(port.latestListed, 0) or 0
        if g == 0 and it == 0 and li == 0 and tot > 0 then g = tot end
        return {
            { "Total Wealth", formatCopper(tot, false) },
            { "Liquid Gold", formatCopper(g, false) },
            { "Inventory Value", formatCopper(it, false) },
            { "Listed on AH", formatCopper(li, false) },
            { "24h Change", formatCopper(ws.change24h or 0, true) },
        }
    end)

    -- Clickable KPI 4 -> Deep Analysis for #1 item
    local bestClickBtn = CreateFrame("Button", nil, kpiBest)
    bestClickBtn:SetAllPoints(kpiBest)
    bestClickBtn.hl = bestClickBtn:CreateTexture(nil, "OVERLAY", nil, 1)
    bestClickBtn.hl:SetPoint("TOPLEFT", bestClickBtn, "TOPLEFT", 2, -2)
    bestClickBtn.hl:SetPoint("BOTTOMRIGHT", bestClickBtn, "BOTTOMRIGHT", -2, 2)
    bestClickBtn.hl:Hide()
    bestClickBtn._hlEase = attachAlphaEase(bestClickBtn.hl, 0.085, 0.25, 1.0)
    bestClickBtn:SetScript("OnClick", function(self)
        if self._hlEase then self._hlEase:Stop() end
        if self.hl then self.hl:Hide() end
        if _G.GameTooltip then _G.GameTooltip:Hide() end
        local bi = state.summary and state.summary.bestItem
        if bi and bi.itemID and bi.itemID > 0 then
            openDeep({ kind = "item", itemID = bi.itemID, name = bi.name, icon = bi.icon })
        end
    end)
    bestClickBtn:SetScript("OnEnter", function(self)
        local bi = state.summary and state.summary.bestItem
        local bs = state.summary and state.summary.bestSingleSale
        if not (bi or bs) then return end
        local pal = getPalette()
        local hv = pal.glassHover or ((pal.mode == "light") and { 0, 0, 0, 0.05 } or { 1, 1, 1, 0.07 })
        self.hl:SetColorTexture(hv[1], hv[2], hv[3], hv[4] or 0.07)
        self.hl:Show()
        self._hlEase:Play(false)
        if not _G.GameTooltip then return end
        _G.GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        if _G.GameTooltip.ClearLines then _G.GameTooltip:ClearLines() end
        _G.GameTooltip:AddLine("Best AH Performance (" .. tostring(state.rangeKey) .. ")", 1, 1, 1)
        if bi then
            _G.GameTooltip:AddDoubleLine("Top Earning Item", tostring(bi.name))
            _G.GameTooltip:AddDoubleLine("Net AH Profit", formatCopper(bi.profit, true))
            _G.GameTooltip:AddDoubleLine("Units Sold", tostring(bi.qty or 0))
        end
        if bs then
            _G.GameTooltip:AddDoubleLine("Best Single Sale", format("%s x%d (%s)", tostring(bs.name), bs.qty or 1, formatCopper(bs.profit, true)))
        end
        _G.GameTooltip:AddLine("Click to open Deep Analysis.", 0.65, 0.72, 0.80)
        liftTooltip()
        _G.GameTooltip:Show()
    end)
    bestClickBtn:SetScript("OnLeave", function(self)
        self._hlEase:Stop()
        self.hl:Hide()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    kpiBest.clickBtn = bestClickBtn

    -----------------------------------------------------------------------------------------------
    -- Row 2: Side-by-Side Financial Charts (50/50)
    -----------------------------------------------------------------------------------------------
    local TIP_COL_HDR = { 0.35, 0.72, 1.0 }
    local TIP_COL_BACKFILL = { 1.0, 0.62, 0.24 }
    local TIP_COL_LIVE = { 0.30, 0.92, 0.56 }
    local TIP_COL_EST = { 0.72, 0.75, 0.80 }
    local TIP_COL_SNAP = { 0.86, 0.88, 0.92 }

    local function formatWealthChartTooltip(tip, pk, _idx, tipMaps, lastSeries, pt)
        if not tip then return end
        local curPal = getPalette()
        local isLight = (curPal and curPal.mode == "light")
        local hdrCol = isLight and TIP_COL_HDR or (curPal.accentBlue or TIP_COL_HDR)
        if tip.AddLine then
            tip:AddLine(tostring((pt and (pt.day or pt.label)) or ""), hdrCol[1], hdrCol[2], hdrCol[3])
        end
        if tip.AddDoubleLine and type(lastSeries) == "table" then
            for sIdx = 1, #lastSeries do
                local series = lastSeries[sIdx]
                local found = tipMaps and tipMaps[sIdx] and pk ~= nil and tipMaps[sIdx][pk]
                if found then
                    local sc = (not isLight and type(series.color) == "table" and series.color) or hdrCol
                    tip:AddDoubleLine(tostring(series.name or "Total Wealth"), formatCopper(found.value, false), sc[1], sc[2], sc[3], 1, 1, 1)
                end
            end
        end
        local notePt = (tipMaps and tipMaps[1] and pk ~= nil and tipMaps[1][pk]) or pt
        if type(notePt) == "table" and type(notePt.hoverNote) == "string" and notePt.hoverNote ~= "" and tip.AddLine then
            local kind = notePt.pointKind
            local col
            if isLight then
                col = (kind == "backfilled" and TIP_COL_BACKFILL)
                    or (kind == "live" and TIP_COL_LIVE)
                    or (kind == "estimated" and TIP_COL_EST)
                    or TIP_COL_SNAP
            else
                col = (kind == "backfilled" and (curPal.accentOrange or TIP_COL_BACKFILL))
                    or (kind == "live" and (curPal.accentGreen or TIP_COL_LIVE))
                    or (kind == "estimated" and (curPal.textMuted or TIP_COL_EST))
                    or (curPal.textSecondary or TIP_COL_SNAP)
            end
            tip:AddLine(notePt.hoverNote, col[1], col[2], col[3])
        end
    end

    local profitChart, wealthChart
    if Chart and type(Chart.CreateBarChart) == "function" then
        profitChart = Chart.CreateBarChart(view, 500, 176, {
            title = "Daily AH Profit (7d)",
            compact = true,
            emptyText = "No AH sales recorded in this period",
            preserveOrder = true,
            deferThemeRedraw = true,
        })
    else
        profitChart = createCardFrame(view, false)
        function profitChart:SetData() end
        function profitChart:Layout(w, h) self:SetSize(w, h) end
        function profitChart:ApplyTheme() self:PaintCard() end
    end
    view.profitChart = profitChart

    local function decorateWealthChartHover(chart)
        if type(chart) ~= "table" or type(chart._hits) ~= "table" then return end
        local primary = chart._lastSeries and chart._lastSeries[1]
        local renderedPts = primary and primary.points
        if type(renderedPts) ~= "table" then return end
        for i = 1, #renderedPts do
            local pt = renderedPts[i]
            local hit = chart._hits[i]
            if type(pt) == "table" and type(hit) == "table"
                and type(hit.hoverMeta) == "table"
                and type(pt.hoverTag) == "string" and pt.hoverTag ~= "" then
                local baseLbl = tostring(hit.hoverMeta.label or "")
                local suffix = "  [" .. pt.hoverTag .. "]"
                if baseLbl ~= "" and baseLbl:sub(-#suffix) ~= suffix then
                    hit.hoverMeta.label = baseLbl .. suffix
                end
            end
        end
    end

    if Chart and type(Chart.CreateLineChart) == "function" then
        wealthChart = Chart.CreateLineChart(view, 500, 176, {
            title = "Total Wealth (Hourly)",
            compact = true,
            emptyText = "No wealth snapshots yet",
            preserveOrder = true,
            deferThemeRedraw = true,
        })
        if type(wealthChart._redraw) == "function" then
            local origRedraw = wealthChart._redraw
            wealthChart._redraw = function(...)
                origRedraw(...)
                if type(wealthChart._summaryColor) == "table" and wealthChart.summary then
                    setTextColor(wealthChart.summary, wealthChart._summaryColor)
                end
                decorateWealthChartHover(wealthChart)
            end
        end
    else
        wealthChart = createCardFrame(view, false)
        function wealthChart:SetData() end
        function wealthChart:Layout(w, h) self:SetSize(w, h) end
        function wealthChart:ApplyTheme() self:PaintCard() end
    end
    view.wealthChart = wealthChart

    -- Inline Hourly | Daily toggle placed cleanly on the top-right of Wealth Chart header
    local wealthToggle
    wealthToggle = createSegmentedFallback(wealthChart, {
        { key = "hourly", label = "Hourly", width = 48 },
        { key = "daily",  label = "Daily",  width = 44 },
    }, {
        height = 20,
        fontSize = 10,
        activeKey = "hourly",
        onChange = function(k)
            if k == "daily" and ((state.wealthSeries and state.wealthSeries.dailyCount) or 0) < 2 then
                state.wealthMode = "hourly"
                if wealthToggle and wealthToggle.SetActive then
                    wealthToggle:SetActive("hourly", true)
                end
                return
            end
            state.wealthMode = (k == "daily") and "daily" or "hourly"
            state.lastRenderSig = nil
            view:Refresh(false)
        end,
    })
    wealthToggle.frame:ClearAllPoints()
    wealthToggle.frame:SetPoint("TOPRIGHT", wealthChart, "TOPRIGHT", -10, -7)
    if wealthChart.GetFrameLevel and wealthToggle.frame.SetFrameLevel then
        wealthToggle.frame:SetFrameLevel(wealthChart:GetFrameLevel() + 4)
    end
    view.wealthToggle = wealthToggle
    local function syncWealthToggleDailyState()
        local btn = wealthToggle and type(wealthToggle.buttons) == "table" and wealthToggle.buttons.daily or nil
        if not btn then return end
        local avail = ((state.wealthSeries and state.wealthSeries.dailyCount) or 0) >= 2
        btn._dailyUnavailable = not avail
        if btn.SetAlpha then btn:SetAlpha(avail and 1.0 or 0.45) end
    end
    if type(wealthToggle.buttons) == "table" then
        attachTooltip(wealthToggle.buttons.hourly, "Hourly Wealth Curve", "Display rolling 24-hour wealth points from hourly snapshots or ledger deltas.", "ANCHOR_TOP")
        attachTooltip(wealthToggle.buttons.daily, "Daily Wealth Curve", function()
            local cnt = (state.wealthSeries and state.wealthSeries.dailyCount) or 0
            if cnt < 2 then
                return {
                    "Display end-of-day wealth snapshots across the selected time range.",
                    format("Requires at least 2 daily snapshots (%d recorded so far).", cnt),
                }
            end
            return "Display end-of-day wealth snapshots across the selected time range."
        end, "ANCHOR_TOP")
    end

    local function anchorWealthChartHeader()
        if not (wealthChart and wealthChart.summary and wealthToggle and wealthToggle.frame) then return end
        local cw = max(240, safeNum(wealthChart:GetWidth(), 500) or 500)
        local togW = max(92, safeNum(wealthToggle.frame:GetWidth(), 98) or 98)
        local sumW = currencyColW("overview_today", true, 76, 0, max(116, cw - togW - 168))
        local curCurRev = (T and type(T.GetCurrencyRevision) == "function" and T.GetCurrencyRevision()) or 0
        if state.lastCurrencyRev == nil or state.lastCurrencyRev == curCurRev then
            local measuredSummaryW = (wealthChart.summary.GetUnboundedStringWidth
                and safeNum(wealthChart.summary:GetUnboundedStringWidth(), nil)) or nil
            if not measuredSummaryW or measuredSummaryW <= 0 then
                if wealthChart.summary.SetWidth then wealthChart.summary:SetWidth(0) end
                measuredSummaryW = (wealthChart.summary.GetStringWidth and safeNum(wealthChart.summary:GetStringWidth(), nil)) or nil
            end
            if measuredSummaryW and measuredSummaryW > 0 then
                local sumTxt = (wealthChart.summary.GetText and tostring(wealthChart.summary:GetText() or "")) or ""
                local iconCount = 0
                sumTxt:gsub("|T.-|t", function() iconCount = iconCount + 1 end)
                local minWithIcons = iconCount * 14 + 60
                local effMeasured = (iconCount > 0 and measuredSummaryW < minWithIcons)
                    and (measuredSummaryW + iconCount * 14) or measuredSummaryW
                sumW = max(76, min(sumW, math.ceil(effMeasured) + 8))
            end
        end
        sumW = min(sumW, max(76, cw - togW - 210))
        wealthChart.summary:ClearAllPoints()
        wealthChart.summary:SetPoint("RIGHT", wealthToggle.frame, "LEFT", -8, 0)
        wealthChart.summary:SetWidth(sumW)
        if wealthChart.title then
            if wealthChart._backfillHourlyTitle then
                wealthChart.title:SetText((cw < 480) and "Total Wealth (Backfill)" or "Total Wealth (Hourly Backfill)")
            end
            wealthChart.title:ClearAllPoints()
            wealthChart.title:SetPoint("TOPLEFT", wealthChart, "TOPLEFT", 12, -9)
            wealthChart.title:SetPoint("TOPRIGHT", wealthChart.summary, "TOPLEFT", -8, 1)
        end
    end
    wealthChart._afterLayout = anchorWealthChartHeader

    -----------------------------------------------------------------------------------------------
    -- Row 3: 3-Column Bottom Actionable Bento (36% / 34% / 30%)
    -----------------------------------------------------------------------------------------------
    -- Panel 1: Reagent Price-Drop Alerts (Your Top Crafts)
    local alertsPanel = createBentoPanel(view, "Reagent Price Drops")
    alertsPanel.emptyFs:SetText("No >=10% reagent price drops for your top crafts right now.")
    alertsPanel.rows = {}
    view.alertsPanel = alertsPanel

    local function paintAlertsRows()
        local pal = getPalette()
        local list = state.alerts or {}
        local vis = state.visibleAlertRows or 6
        local maxOff = max(0, #list - vis)
        state.alertsOffset = clamp(state.alertsOffset or 0, 0, maxOff)
        local bodyW = max(180, (safeNum(alertsPanel.body:GetWidth(), 340) or 340) - (maxOff > 0 and 8 or 0))
        local rowH = 38
        local saveW = currencyColW("overview_today", false, 92, 28, max(92, floor(bodyW * 0.44)))

        alertsPanel.emptyFs:SetShown(#list == 0)
        alertsPanel.badge:SetVariant(#list > 0 and "positive" or "neutral",
            #list > 0 and (tostring(#list) .. " deals") or "0 deals")
        alertsPanel:UpdateScrollThumb(#list, vis, state.alertsOffset)

        for i = 1, MAX_POOL_ROWS do
            local r = alertsPanel.rows[i]
            local item = (i <= vis) and list[state.alertsOffset + i] or nil
            if item then
                r._alert = item
                r._addedFeedback = nil
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", alertsPanel.body, "TOPLEFT", 0, -(i - 1) * rowH)
                r:SetSize(bodyW, rowH - 2)
                if r.saveFs then r.saveFs:SetWidth(saveW) end
                if item.reagentIcon and r.icon then
                    r.icon:SetTexture(item.reagentIcon)
                    r.icon:Show()
                elseif r.icon then
                    r.icon:Hide()
                end
                local tag = item.isSuggested and " [Suggested]" or ""
                r.topFs:SetText(format("%s <- %s%s", tostring(item.recipeName or "Craft"), tostring(item.reagentName or "Reagent"), tag))
                r.subFs:SetText(format("%s -> %s (%.0f%%) x%d",
                    formatCopper(item.baselineUnit, false),
                    formatCopper(item.curUnit, false),
                    item.dropPct or 0,
                    item.reagentQty or 1))
                r.saveFs:SetText("-" .. formatCopper(item.craftSaved, false, nil, 1) .. " cost")
                setTextColor(r.topFs, pal.text)
                setTextColor(r.subFs, pal.textSecondary)
                setTextColor(r.saveFs, pal.accentGreen)
                local s = pal.separator or { 1, 1, 1, 0.12 }
                r.sep:SetColorTexture(s[1], s[2], s[3], (s[4] or 0.4) * 0.35)
                r:Show()
            else
                r._alert = nil
                r:Hide()
            end
        end
    end

    for i = 1, MAX_POOL_ROWS do
        local row = CreateFrame("Button", nil, alertsPanel.body)
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local hl = row:CreateTexture(nil, "BACKGROUND")
        hl:SetAllPoints()
        hl:Hide()
        row.hl = hl
        row._hlEase = attachAlphaEase(hl, 0.085, 0.25, 1.0)

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(20, 20)
        icon:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.icon = icon

        local saveFs = makeFS(row, 11, "semibold", "RIGHT")
        saveFs:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -4)
        saveFs:SetWidth(92)
        row.saveFs = saveFs

        local topFs = makeFS(row, 11, "semibold", "LEFT")
        topFs:SetPoint("TOPLEFT", row, "TOPLEFT", 32, -3)
        topFs:SetPoint("TOPRIGHT", saveFs, "TOPLEFT", -6, 1)
        row.topFs = topFs

        local subFs = makeFS(row, 10, "regular", "LEFT")
        subFs:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 32, 4)
        subFs:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 4)
        row.subFs = subFs

        local sep = row:CreateTexture(nil, "BORDER")
        sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
        sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
        sep:SetHeight(1)
        row.sep = sep

        row:SetScript("OnEnter", function(self)
            local pal = getPalette()
            local hv = pal.glassHover or ((pal.mode == "light") and { 0, 0, 0, 0.05 } or { 1, 1, 1, 0.07 })
            self.hl:SetColorTexture(hv[1], hv[2], hv[3], hv[4] or 0.07)
            self.hl:Show()
            if self._hlEase then self._hlEase:Play(false) end
            local a = self._alert
            if not (_G.GameTooltip and a) then return end
            _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if _G.GameTooltip.ClearLines then _G.GameTooltip:ClearLines() end
            _G.GameTooltip:AddLine(tostring(a.recipeName) .. " <- " .. tostring(a.reagentName), 1, 1, 1)
            _G.GameTooltip:AddDoubleLine("Baseline -> Now", format("%s -> %s (%.1f%%)",
                formatCopper(a.baselineUnit, false), formatCopper(a.curUnit, false), a.dropPct or 0))
            local craftTip = "-" .. formatCopper(a.craftSaved, false) .. "/craft"
            if (a.numMade or 1) > 1 and a.perItemSaved then
                craftTip = craftTip .. " (-" .. formatCopper(a.perItemSaved, false) .. "/item)"
            end
            _G.GameTooltip:AddDoubleLine("Craft Savings (x" .. tostring(a.reagentQty) .. ")", craftTip)
            _G.GameTooltip:AddLine("Left-Click: Recipe Deep Analysis", 0.65, 0.78, 0.95)
            _G.GameTooltip:AddLine("Right-Click: Reagent Deep Analysis", 0.65, 0.78, 0.95)
            _G.GameTooltip:AddLine("Shift-Click: Add Reagent to Cart", 0.45, 0.90, 0.55)
            liftTooltip()
            _G.GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self)
            if self._hlEase then self._hlEase:Stop() end
            self.hl:Hide()
            if self._addedFeedback and self._alert and self.saveFs then
                self._addedFeedback = nil
                self.saveFs:SetText("-" .. formatCopper(self._alert.craftSaved, false, nil, 1) .. " cost")
            end
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(self, button)
            local a = self._alert
            if not a then return end
            if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
                if addReagentToCart(a.reagentID, a.reagentQty, a.reagentName) then
                    self._addedFeedback = true
                    self.saveFs:SetText("Added x" .. tostring(a.reagentQty))
                end
                return
            end
            if self._hlEase then self._hlEase:Stop() end
            if self.hl then self.hl:Hide() end
            if _G.GameTooltip then _G.GameTooltip:Hide() end
            if button == "RightButton" then
                openDeep({ kind = "item", itemID = a.reagentID, name = a.reagentName, icon = a.reagentIcon })
            else
                openDeep({
                    kind = "recipe",
                    recipe = a.recipe,
                    spellID = a.spellID,
                    itemID = a.outputItemID,
                    name = a.recipeName,
                })
            end
        end)
        if row.EnableMouseWheel then row:EnableMouseWheel(true) end
        row:SetScript("OnMouseWheel", function(_, delta)
            alertsPanel:ScrollBy(-(delta or 0))
        end)
        row:Hide()
        alertsPanel.rows[i] = row
    end

    if alertsPanel.body.EnableMouseWheel then alertsPanel.body:EnableMouseWheel(true) end
    alertsPanel.body:SetScript("OnMouseWheel", function(_, delta)
        alertsPanel:ScrollBy(-(delta or 0))
    end)
    function alertsPanel:ScrollBy(delta)
        state.alertsOffset = (state.alertsOffset or 0) + (delta or 0)
        paintAlertsRows()
    end
    function alertsPanel:SetScrollOffset(off)
        state.alertsOffset = floor(safeNum(off, 0) or 0)
        paintAlertsRows()
    end
    function alertsPanel:GetScrollOffset()
        return state.alertsOffset or 0
    end

    -- Panel 2: Scrollable Recent AH Sales Log (Strict AH_SELL ONLY, <= 50 rows)
    local salesPanel = createBentoPanel(view, "Recent AH Sales")
    salesPanel.emptyFs:SetText("No AH sales recorded in the last 30 days.")
    salesPanel.rows = {}
    view.salesPanel = salesPanel

    local function paintSalesRows()
        local pal = getPalette()
        local list = (state.summary and state.summary.recentSales) or {}
        local vis = state.visibleSalesRows or 8
        local maxOff = max(0, #list - vis)
        state.salesOffset = clamp(state.salesOffset or 0, 0, maxOff)
        local bodyW = max(180, (safeNum(salesPanel.body:GetWidth(), 320) or 320) - (maxOff > 0 and 8 or 0))
        local rowH = 28
        local profitW = currencyColW("overview_today", true, 74, 0, max(74, floor((bodyW - 90) * 0.45)))
        local todayKey = state.summary and state.summary.todayKey or dayKeyFromSec(nowSec(state.lastNowOverride))

        salesPanel.emptyFs:SetShown(#list == 0)
        if #list == 0 then
            salesPanel.badge:SetVariant("neutral", "0 sales")
        elseif maxOff > 0 then
            local lo = state.salesOffset + 1
            local hi = min(#list, state.salesOffset + vis)
            salesPanel.badge:SetVariant("neutral", format("%d-%d / %d", lo, hi, #list))
        else
            salesPanel.badge:SetVariant("neutral", format("%d sales", #list))
        end
        salesPanel:UpdateScrollThumb(#list, vis, state.salesOffset)

        for i = 1, MAX_POOL_ROWS do
            local r = salesPanel.rows[i]
            local sale = (i <= vis) and list[state.salesOffset + i] or nil
            if sale then
                r._sale = sale
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", salesPanel.body, "TOPLEFT", 0, -(i - 1) * rowH)
                r:SetSize(bodyW, rowH - 1)
                if r.profitFs then r.profitFs:SetWidth(profitW) end
                if sale.icon and r.icon then
                    r.icon:SetTexture(sale.icon)
                    r.icon:Show()
                elseif r.icon then
                    r.icon:Hide()
                end
                local qtySuffix = (sale.qty and sale.qty > 1) and (" x" .. tostring(sale.qty)) or ""
                local deSrc = (type(sale.deOrigin) == "table" and type(sale.deOrigin.srcName) == "string" and sale.deOrigin.srcName ~= "")
                    and sale.deOrigin.srcName or nil
                local mutedHex = (ns.Theme and type(ns.Theme.ColorHex) == "function" and ns.Theme.ColorHex(pal.textMuted, "8c919e")) or "8c919e"
                local deSuffix = deSrc and ("  |cff" .. mutedHex .. "via DE: " .. deSrc .. "|r") or ""
                r.nameFs:SetText(tostring(sale.name or "Item") .. qtySuffix .. deSuffix)
                local whenText
                if sale.day == todayKey and (sale.time or 0) > 0 then
                    whenText = fmtDate("%H:%M", sale.time)
                elseif type(sale.day) == "string" and #sale.day >= 10 then
                    whenText = sale.day:sub(6)
                else
                    whenText = "-"
                end
                r.whenFs:SetText(whenText)
                r.profitFs:SetText(formatCopper(sale.profit, true))
                setTextColor(r.nameFs, pal.text)
                setTextColor(r.whenFs, pal.textMuted)
                setTextColor(r.profitFs, (sale.profit or 0) > 0 and pal.accentGreen
                    or ((sale.profit or 0) < 0 and pal.accentRed or pal.textSecondary))
                local s = pal.separator or { 1, 1, 1, 0.12 }
                r.sep:SetColorTexture(s[1], s[2], s[3], (s[4] or 0.4) * 0.30)
                r:Show()
            else
                r._sale = nil
                r:Hide()
            end
        end
    end

    for i = 1, MAX_POOL_ROWS do
        local row = CreateFrame("Button", nil, salesPanel.body)
        local hl = row:CreateTexture(nil, "BACKGROUND")
        hl:SetAllPoints()
        hl:Hide()
        row.hl = hl
        row._hlEase = attachAlphaEase(hl, 0.085, 0.25, 1.0)

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.icon = icon

        local profitFs = makeFS(row, 11, "semibold", "RIGHT")
        profitFs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        profitFs:SetWidth(74)
        row.profitFs = profitFs

        local whenFs = makeFS(row, 10, "regular", "RIGHT")
        whenFs:SetPoint("RIGHT", profitFs, "LEFT", -6, 0)
        whenFs:SetWidth(40)
        row.whenFs = whenFs

        local nameFs = makeFS(row, 11, "regular", "LEFT")
        nameFs:SetPoint("LEFT", row, "LEFT", 26, 0)
        nameFs:SetPoint("RIGHT", whenFs, "LEFT", -6, 0)
        row.nameFs = nameFs

        local sep = row:CreateTexture(nil, "BORDER")
        sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
        sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
        sep:SetHeight(1)
        row.sep = sep

        row:SetScript("OnEnter", function(self)
            local pal = getPalette()
            local hv = pal.glassHover or ((pal.mode == "light") and { 0, 0, 0, 0.05 } or { 1, 1, 1, 0.07 })
            self.hl:SetColorTexture(hv[1], hv[2], hv[3], hv[4] or 0.07)
            self.hl:Show()
            if self._hlEase then self._hlEase:Play(false) end
            local s = self._sale
            if not (_G.GameTooltip and s) then return end
            _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if _G.GameTooltip.ClearLines then _G.GameTooltip:ClearLines() end
            _G.GameTooltip:AddLine(format("%s x%d", tostring(s.name), s.qty or 1), 1, 1, 1)
            local de = type(s.deOrigin) == "table" and s.deOrigin or nil
            if de and type(de.srcName) == "string" and de.srcName ~= "" then
                local srcCost = safeNum(de.srcCost, nil)
                local costAmt = (srcCost ~= nil) and srcCost or (safeNum(s.cogs, 0) or 0)
                local deLine = format("Disenchanted from %s | Cost %s", de.srcName, formatCopper(costAmt, false))
                if type(s.deOrigins) == "table" and #s.deOrigins > 1 then
                    deLine = deLine .. format(" (+%d more)", #s.deOrigins - 1)
                end
                _G.GameTooltip:AddLine(deLine, 0.72, 0.78, 0.90)
                if type(s.deOrigins) == "table" and #s.deOrigins > 1 then
                    for _, src in ipairs(s.deOrigins) do
                        if type(src) == "table" and type(src.srcName) == "string" and src.srcName ~= "" then
                            local qPart = (safeNum(src.qty, 0) or 0) > 0 and (" x" .. tostring(src.qty)) or ""
                            _G.GameTooltip:AddDoubleLine("  " .. src.srcName .. qPart,
                                "Cost " .. formatCopper(safeNum(src.srcCost, 0) or 0, false), 0.70, 0.74, 0.80, 0.85, 0.88, 0.92)
                        end
                    end
                end
            end
            _G.GameTooltip:AddDoubleLine("Gross", formatCopper(s.gross, false))
            _G.GameTooltip:AddDoubleLine("AH Cut", "-" .. formatCopper(s.fee, false))
            _G.GameTooltip:AddDoubleLine("COGS", "-" .. formatCopper(s.cogs, false))
            _G.GameTooltip:AddDoubleLine("Net Profit", formatCopper(s.profit, true))
            _G.GameTooltip:AddLine("Click to open Deep Analysis.", 0.65, 0.78, 0.95)
            liftTooltip()
            _G.GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self)
            if self._hlEase then self._hlEase:Stop() end
            self.hl:Hide()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(self)
            local s = self._sale
            if s and s.itemID and s.itemID > 0 then
                if self._hlEase then self._hlEase:Stop() end
                if self.hl then self.hl:Hide() end
                if _G.GameTooltip then _G.GameTooltip:Hide() end
                openDeep({ kind = "item", itemID = s.itemID, name = s.name, icon = s.icon })
            end
        end)
        if row.EnableMouseWheel then row:EnableMouseWheel(true) end
        row:SetScript("OnMouseWheel", function(_, delta)
            salesPanel:ScrollBy(-(delta or 0))
        end)
        row:Hide()
        salesPanel.rows[i] = row
    end

    if salesPanel.body.EnableMouseWheel then salesPanel.body:EnableMouseWheel(true) end
    salesPanel.body:SetScript("OnMouseWheel", function(_, delta)
        salesPanel:ScrollBy(-(delta or 0))
    end)
    function salesPanel:ScrollBy(delta)
        state.salesOffset = (state.salesOffset or 0) + (delta or 0)
        paintSalesRows()
    end
    function salesPanel:SetScrollOffset(off)
        state.salesOffset = floor(safeNum(off, 0) or 0)
        paintSalesRows()
    end
    function salesPanel:GetScrollOffset()
        return state.salesOffset or 0
    end

    -- Panel 3: Best Items & Best Single Sale
    local bestPanel = createBentoPanel(view, "Best AH Items")
    bestPanel.emptyFs:SetText("No AH sales in this period.")
    bestPanel.emptyFs:ClearAllPoints()
    bestPanel.emptyFs:SetPoint("LEFT", bestPanel.body, "LEFT", 12, -26)
    bestPanel.emptyFs:SetPoint("RIGHT", bestPanel.body, "RIGHT", -12, -26)
    bestPanel.rows = {}
    view.bestPanel = bestPanel

    local bestSaleStrip = CreateFrame("Button", nil, bestPanel.body)
    bestSaleStrip:SetPoint("TOPLEFT", bestPanel.body, "TOPLEFT", 2, -2)
    bestSaleStrip:SetPoint("TOPRIGHT", bestPanel.body, "TOPRIGHT", -2, -2)
    bestSaleStrip:SetHeight(44)
    if bestSaleStrip.SetClipsChildren then bestSaleStrip:SetClipsChildren(true) end
    bestSaleStrip.opaqueBg = bestSaleStrip:CreateTexture(nil, "BACKGROUND", nil, -1)
    bestSaleStrip.opaqueBg:SetAllPoints()
    bestSaleStrip.bg = bestSaleStrip:CreateTexture(nil, "BACKGROUND", nil, 0)
    bestSaleStrip.bg:SetAllPoints()
    bestSaleStrip.hl = bestSaleStrip:CreateTexture(nil, "OVERLAY", nil, 1)
    bestSaleStrip.hl:SetAllPoints()
    bestSaleStrip.hl:Hide()
    bestSaleStrip._hlEase = attachAlphaEase(bestSaleStrip.hl, 0.085, 0.25, 1.0)
    bestSaleStrip:SetScript("OnEnter", function(self)
        local bs = state.summary and state.summary.bestSingleSale
        if not bs then return end
        local pal = getPalette()
        local hv = pal.glassHover or ((pal.mode == "light") and { 0, 0, 0, 0.05 } or { 1, 1, 1, 0.07 })
        self.hl:SetColorTexture(hv[1], hv[2], hv[3], hv[4] or 0.07)
        self.hl:Show()
        self._hlEase:Play(false)
        if not _G.GameTooltip then return end
        _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if _G.GameTooltip.ClearLines then _G.GameTooltip:ClearLines() end
        _G.GameTooltip:AddLine(format("%s x%d", tostring(bs.name or "Item"), bs.qty or 1), 1, 1, 1)
        if bs.gross ~= nil then _G.GameTooltip:AddDoubleLine("Gross", formatCopper(bs.gross, false)) end
        if bs.fee ~= nil then _G.GameTooltip:AddDoubleLine("AH Cut", "-" .. formatCopper(bs.fee, false)) end
        if bs.cogs ~= nil then _G.GameTooltip:AddDoubleLine("COGS", "-" .. formatCopper(bs.cogs, false)) end
        _G.GameTooltip:AddDoubleLine("Net Profit", formatCopper(bs.profit, true))
        _G.GameTooltip:AddLine("Click to open Deep Analysis.", 0.65, 0.78, 0.95)
        liftTooltip()
        _G.GameTooltip:Show()
    end)
    bestSaleStrip:SetScript("OnLeave", function(self)
        self._hlEase:Stop()
        self.hl:Hide()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    bestSaleStrip.kickerFs = makeFS(bestSaleStrip, 9, "semibold", "LEFT")
    bestSaleStrip.kickerFs:SetPoint("TOPLEFT", bestSaleStrip, "TOPLEFT", 8, -5)
    bestSaleStrip.kickerFs:SetPoint("TOPRIGHT", bestSaleStrip, "TOPRIGHT", -8, -5)
    if bestSaleStrip.kickerFs.SetWordWrap then bestSaleStrip.kickerFs:SetWordWrap(false) end
    if bestSaleStrip.kickerFs.SetMaxLines then bestSaleStrip.kickerFs:SetMaxLines(1) end
    bestSaleStrip.kickerFs:SetText("BEST SINGLE AH SALE")
    bestSaleStrip.profitFs = makeFS(bestSaleStrip, 12, "semibold", "RIGHT")
    bestSaleStrip.profitFs:SetPoint("BOTTOMRIGHT", bestSaleStrip, "BOTTOMRIGHT", -8, 6)
    bestSaleStrip.profitFs:SetWidth(84)
    if bestSaleStrip.profitFs.SetWordWrap then bestSaleStrip.profitFs:SetWordWrap(false) end
    if bestSaleStrip.profitFs.SetMaxLines then bestSaleStrip.profitFs:SetMaxLines(1) end
    bestSaleStrip.itemFs = makeFS(bestSaleStrip, 11, "semibold", "LEFT")
    bestSaleStrip.itemFs:SetPoint("BOTTOMLEFT", bestSaleStrip, "BOTTOMLEFT", 8, 6)
    bestSaleStrip.itemFs:SetPoint("BOTTOMRIGHT", bestSaleStrip.profitFs, "BOTTOMLEFT", -6, 0)
    if bestSaleStrip.itemFs.SetWordWrap then bestSaleStrip.itemFs:SetWordWrap(false) end
    if bestSaleStrip.itemFs.SetMaxLines then bestSaleStrip.itemFs:SetMaxLines(1) end
    bestSaleStrip:SetScript("OnClick", function(self)
        local bs = state.summary and state.summary.bestSingleSale
        if bs and bs.itemID and bs.itemID > 0 then
            if self._hlEase then self._hlEase:Stop() end
            if self.hl then self.hl:Hide() end
            if _G.GameTooltip then _G.GameTooltip:Hide() end
            openDeep({ kind = "item", itemID = bs.itemID, name = bs.name, icon = bs.icon })
        end
    end)
    if bestSaleStrip.EnableMouseWheel then bestSaleStrip:EnableMouseWheel(true) end
    bestSaleStrip:SetScript("OnMouseWheel", function(_, delta)
        bestPanel:ScrollBy(-(delta or 0))
    end)
    bestPanel.bestSaleStrip = bestSaleStrip

    local function paintBestRows()
        local pal = getPalette()
        local sum = state.summary
        local list = (sum and sum.topItems) or {}
        local bs = sum and sum.bestSingleSale
        local vis = state.visibleBestRows or 6
        local maxOff = max(0, #list - vis)
        state.bestOffset = clamp(state.bestOffset or 0, 0, maxOff)
        local fullBodyW = max(160, safeNum(bestPanel.body:GetWidth(), 290) or 290)
        local bodyW = max(160, fullBodyW - (maxOff > 0 and 8 or 0))
        local rowH = 30
        local listTop = 50
        local stripProfitW = currencyColW("overview_today", true, 84, 0, max(84, floor((fullBodyW - 60) * 0.48)))
        local bestValW = currencyColW("overview_today", true, 94, 24, max(94, floor((bodyW - 44) * 0.50)))
        if bestSaleStrip.profitFs then bestSaleStrip.profitFs:SetWidth(stripProfitW) end

        bestPanel.badge:SetVariant("neutral", tostring(state.rangeKey))

        local cardBg = pal.cardBg or { 0.11, 0.12, 0.14, 1 }
        bestSaleStrip.opaqueBg:SetColorTexture(cardBg[1] or 0.11, cardBg[2] or 0.12, cardBg[3] or 0.14, 1)
        local accG = pal.accentGreen or { 0.19, 0.82, 0.35, 1 }
        bestSaleStrip.bg:SetColorTexture(accG[1], accG[2], accG[3], pal.mode == "light" and 0.12 or 0.14)
        setTextColor(bestSaleStrip.kickerFs, pal.textSecondary)
        if bs then
            bestSaleStrip.itemFs:SetText(format("%s x%d", tostring(bs.name or "Item"), bs.qty or 1))
            bestSaleStrip.profitFs:SetText(formatCopper(bs.profit, true))
            setTextColor(bestSaleStrip.itemFs, pal.text)
            setTextColor(bestSaleStrip.profitFs, (bs.profit or 0) >= 0 and pal.accentGreen or pal.accentRed)
            bestSaleStrip:Show()
        else
            bestSaleStrip.itemFs:SetText("No single AH sale yet")
            bestSaleStrip.profitFs:SetText("-")
            setTextColor(bestSaleStrip.itemFs, pal.textMuted)
            setTextColor(bestSaleStrip.profitFs, pal.textMuted)
            bestSaleStrip:Show()
        end

        bestPanel.emptyFs:SetShown(#list == 0)
        bestPanel:UpdateScrollThumb(#list, vis, state.bestOffset, listTop)
        for i = 1, MAX_POOL_ROWS do
            local r = bestPanel.rows[i]
            local idx = state.bestOffset + i
            local it = (i <= vis) and list[idx] or nil
            if it then
                r._item = it
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", bestPanel.body, "TOPLEFT", 0, -listTop - (i - 1) * rowH)
                r:SetSize(bodyW, rowH - 2)
                if r.valFs then r.valFs:SetWidth(bestValW) end
                if it.icon and r.icon then
                    r.icon:SetTexture(it.icon)
                    r.icon:Show()
                elseif r.icon then
                    r.icon:Hide()
                end
                r.nameFs:SetText(format("%d. %s", idx, tostring(it.name or "Item")))
                r.valFs:SetText(format("%s (%d)", formatCopper(it.profit, true), it.qty or 0))
                setTextColor(r.nameFs, pal.text)
                setTextColor(r.valFs, (it.profit or 0) >= 0 and pal.accentGreen or pal.accentRed)
                local barTrackW = max(24, bodyW - 32)
                local fillW = max(4, floor(barTrackW * (it.shareRatio or 0.1) + 0.5))
                local s = pal.separator or { 1, 1, 1, 0.14 }
                r.barTrack:SetColorTexture(s[1], s[2], s[3], 0.22)
                local barCol = (it.profit or 0) >= 0 and (pal.accentGreen or accG) or (pal.accentRed or { 1, 0.27, 0.23, 1 })
                applyHorizontalGradient(r.barFill,
                    { barCol[1] * 0.75, barCol[2] * 0.75, barCol[3] * 0.75, 0.68 },
                    { barCol[1], barCol[2], barCol[3], 0.96 },
                    { barCol[1], barCol[2], barCol[3], 0.85 })
                r.barFill:SetSize(fillW, 3)
                r:Show()
            else
                r._item = nil
                r:Hide()
            end
        end
    end

    for i = 1, MAX_POOL_ROWS do
        local row = CreateFrame("Button", nil, bestPanel.body)
        local hl = row:CreateTexture(nil, "BACKGROUND")
        hl:SetAllPoints()
        hl:Hide()
        row.hl = hl
        row._hlEase = attachAlphaEase(hl, 0.085, 0.25, 1.0)

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -4)
        row.icon = icon

        local valFs = makeFS(row, 11, "semibold", "RIGHT")
        valFs:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -4)
        valFs:SetWidth(94)
        row.valFs = valFs

        local nameFs = makeFS(row, 11, "regular", "LEFT")
        nameFs:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -4)
        nameFs:SetPoint("TOPRIGHT", valFs, "TOPLEFT", -6, 0)
        row.nameFs = nameFs

        local barTrack = row:CreateTexture(nil, "BORDER")
        barTrack:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 26, 3)
        barTrack:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 3)
        barTrack:SetHeight(3)
        row.barTrack = barTrack

        local barFill = row:CreateTexture(nil, "ARTWORK")
        barFill:SetPoint("BOTTOMLEFT", barTrack, "BOTTOMLEFT", 0, 0)
        barFill:SetSize(20, 3)
        row.barFill = barFill

        row:SetScript("OnEnter", function(self)
            local pal = getPalette()
            local hv = pal.glassHover or ((pal.mode == "light") and { 0, 0, 0, 0.05 } or { 1, 1, 1, 0.07 })
            self.hl:SetColorTexture(hv[1], hv[2], hv[3], hv[4] or 0.07)
            self.hl:Show()
            if self._hlEase then self._hlEase:Play(false) end
            local it = self._item
            if not (_G.GameTooltip and it) then return end
            _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if _G.GameTooltip.ClearLines then _G.GameTooltip:ClearLines() end
            _G.GameTooltip:AddLine(tostring(it.name or "Item"), 1, 1, 1)
            _G.GameTooltip:AddDoubleLine("Net Profit", formatCopper(it.profit, true))
            _G.GameTooltip:AddDoubleLine("Units Sold", tostring(it.qty or 0))
            if it.salesCount and it.salesCount > 0 then
                _G.GameTooltip:AddDoubleLine("AH Sales", tostring(it.salesCount))
            end
            _G.GameTooltip:AddLine("Click to open Deep Analysis.", 0.65, 0.78, 0.95)
            liftTooltip()
            _G.GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self)
            if self._hlEase then self._hlEase:Stop() end
            self.hl:Hide()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(self)
            local it = self._item
            if it and it.itemID and it.itemID > 0 then
                if self._hlEase then self._hlEase:Stop() end
                if self.hl then self.hl:Hide() end
                if _G.GameTooltip then _G.GameTooltip:Hide() end
                openDeep({ kind = "item", itemID = it.itemID, name = it.name, icon = it.icon })
            end
        end)
        if row.EnableMouseWheel then row:EnableMouseWheel(true) end
        row:SetScript("OnMouseWheel", function(_, delta)
            bestPanel:ScrollBy(-(delta or 0))
        end)
        row:Hide()
        bestPanel.rows[i] = row
    end

    if bestPanel.body.EnableMouseWheel then bestPanel.body:EnableMouseWheel(true) end
    bestPanel.body:SetScript("OnMouseWheel", function(_, delta)
        bestPanel:ScrollBy(-(delta or 0))
    end)
    function bestPanel:ScrollBy(delta)
        state.bestOffset = (state.bestOffset or 0) + (delta or 0)
        paintBestRows()
    end
    function bestPanel:SetScrollOffset(off)
        state.bestOffset = floor(safeNum(off, 0) or 0)
        paintBestRows()
    end
    function bestPanel:GetScrollOffset()
        return state.bestOffset or 0
    end

    local function isCompactKpiWidth()
        local gap = (state.height >= 900) and 12 or ((state.height >= 750) and 10 or 8)
        local kpiW = floor((state.width - 3 * gap) / 4)
        return (kpiW < 250)
    end

    local function updateCompactKpiLabels()
        local summary = state.summary
        local wealthSeries = state.wealthSeries
        local split = state._wealthSplit
        local compactKpi = isCompactKpiWidth()
        state._lastCompactKpi = compactKpi
        if wealthSeries and split then
            kpiWealth.subFs:SetText(compactKpi
                and format("24h %s | %d/%d/%d%%", formatCopper(wealthSeries.change24h or 0, true), split.g, split.i, split.l)
                or format("24h %s | G %d%% / Inv %d%% / AH %d%%", formatCopper(wealthSeries.change24h or 0, true), split.g, split.i, split.l))
        end
        if summary and summary.bestItem then
            local bsPart = summary.bestSingleSale
                and ((compactKpi and " (Top " or " | Top: ") .. formatCopper(summary.bestSingleSale.profit, true) .. (compactKpi and ")" or ""))
                or ""
            kpiBest.subFs:SetText(formatCopper(summary.bestItem.profit, true) .. bsPart)
        end
    end

    -----------------------------------------------------------------------------------------------
    -- Responsive Layout Engine (1036x612 Goblin Min .. 1600x642 .. 2296x1328 1440p)
    -----------------------------------------------------------------------------------------------
    function view:Layout(w, h)
        local W = max(960, floor(safeNum(w, safeNum(self:GetWidth(), state.width)) or 1080))
        local H = max(540, floor(safeNum(h, safeNum(self:GetHeight(), state.height)) or 642))
        state.width, state.height = W, H
        self:SetSize(W, H)

        local gap = (H >= 900) and 12 or ((H >= 750) and 10 or 8)
        local bannerH = 32
        local kpiH = (H >= 1000) and 92 or 86
        local chartH = clamp(floor(H * 0.27), 168, 320)
        local bottomH = max(180, H - bannerH - kpiH - chartH - 3 * gap)

        -- Row 0: Greeting Banner
        banner:ClearAllPoints()
        banner:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
        banner:SetSize(W, bannerH)
        fitBannerHeader()

        -- Row 1: 4 Equal Executive KPI Cards
        local kpiY = -(bannerH + gap)
        local baseKpiW = floor((W - 3 * gap) / 4)
        for idx = 1, 4 do
            local card = view.kpis[idx]
            local cw = (idx == 4) and (W - 3 * (baseKpiW + gap)) or baseKpiW
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", self, "TOPLEFT", (idx - 1) * (baseKpiW + gap), kpiY)
            card:SetSize(cw, kpiH)
        end
        if kpiWealth.wealthBar and kpiWealth.wealthBar._ratios then
            local r = kpiWealth.wealthBar._ratios
            kpiWealth:SetWealthRatios(r.g, r.it, r.li)
        end
        local compactKpi = (baseKpiW < 250)
        if state.summary ~= nil and state._lastCompactKpi ~= compactKpi then
            updateCompactKpiLabels()
        end

        -- Row 2: Side-by-Side Charts (50/50)
        local chartY = kpiY - kpiH - gap
        local leftChartW = floor((W - gap) / 2)
        local rightChartW = W - gap - leftChartW

        profitChart:ClearAllPoints()
        profitChart:SetPoint("TOPLEFT", self, "TOPLEFT", 0, chartY)
        profitChart:SetSize(leftChartW, chartH)
        if profitChart.Layout then profitChart:Layout(leftChartW, chartH) end

        wealthChart:ClearAllPoints()
        wealthChart:SetPoint("TOPLEFT", self, "TOPLEFT", leftChartW + gap, chartY)
        wealthChart:SetSize(rightChartW, chartH)
        if wealthChart.Layout then wealthChart:Layout(rightChartW, chartH) end
        anchorWealthChartHeader()

        -- Row 3: 3-Column Bottom Actionable Bento (36% / 34% / 30%)
        local bottomY = chartY - chartH - gap
        local availW = W - 2 * gap
        local col1W = floor(availW * 0.36)
        local col2W = floor(availW * 0.34)
        local col3W = availW - col1W - col2W

        alertsPanel:ClearAllPoints()
        alertsPanel:SetPoint("TOPLEFT", self, "TOPLEFT", 0, bottomY)
        alertsPanel:SetSize(col1W, bottomH)
        alertsPanel.body:SetSize(max(120, col1W - 12), max(100, bottomH - 41))

        salesPanel:ClearAllPoints()
        salesPanel:SetPoint("TOPLEFT", self, "TOPLEFT", col1W + gap, bottomY)
        salesPanel:SetSize(col2W, bottomH)
        salesPanel.body:SetSize(max(120, col2W - 12), max(100, bottomH - 41))

        bestPanel:ClearAllPoints()
        bestPanel:SetPoint("TOPLEFT", self, "TOPLEFT", col1W + col2W + 2 * gap, bottomY)
        bestPanel:SetSize(col3W, bottomH)
        bestPanel.body:SetSize(max(120, col3W - 12), max(100, bottomH - 41))

        local bodyH = max(100, bottomH - 41)
        state.visibleAlertRows = clamp(floor(bodyH / 38), 4, MAX_POOL_ROWS)
        state.visibleSalesRows = clamp(floor(bodyH / 28), 4, MAX_POOL_ROWS)
        state.visibleBestRows = clamp(floor(max(60, bodyH - 50) / 30), 4, MAX_POOL_ROWS)

        view._geometry = {
            W = W, H = H, gap = gap,
            bannerH = bannerH,
            kpiY = kpiY, kpiH = kpiH,
            chartY = chartY, chartH = chartH, leftChartW = leftChartW, rightChartW = rightChartW,
            bottomY = bottomY, bottomH = bottomH, col1W = col1W, col2W = col2W, col3W = col3W,
        }

        paintAlertsRows()
        paintSalesRows()
        paintBestRows()
    end

    -----------------------------------------------------------------------------------------------
    -- Theme & Skin Repaint (Dark, Light, and all 5 Warcraft Skins)
    -----------------------------------------------------------------------------------------------
    local function resolveWealthSummaryColor(ws, pal)
        pal = pal or getPalette()
        local chg = (type(ws) == "table")
            and ((ws.mode == "daily") and (ws.rangeChange or 0) or (ws.change24h or 0))
            or 0
        if chg > 0 then return pal.accentGreen end
        if chg < 0 then return pal.accentRed end
        return pal.textSecondary
    end

    function view:ApplyTheme(skipChartRedraw)
        state.themeDirty = false
        state.lastRenderSig = nil
        local pal = getPalette()
        applyFont(greetingFs, 15, "semibold")
        setTextColor(greetingFs, pal.text)
        if metaPill and metaPill.SetVariant then metaPill:SetVariant(metaPill.variant or "neutral") end
        if modeSeg and modeSeg.UpdateTheme then modeSeg:UpdateTheme() end
        if rangeSeg and rangeSeg.UpdateTheme then rangeSeg:UpdateTheme() end
        if wealthToggle and wealthToggle.UpdateTheme then wealthToggle:UpdateTheme() end
        syncWealthToggleDailyState()
        fitBannerHeader()
        for _, card in ipairs(view.kpis) do
            card:PaintKpi(pal)
        end
        local wSumCol = resolveWealthSummaryColor(state.wealthSeries, pal)
        if wealthChart then
            wealthChart._summaryColor = wSumCol
            if type(wealthChart._inputOpts) == "table" then
                wealthChart._inputOpts.summaryColor = wSumCol
            end
        end
        if profitChart and profitChart.ApplyTheme then profitChart:ApplyTheme() end
        if wealthChart and wealthChart.ApplyTheme then wealthChart:ApplyTheme() end
        if not skipChartRedraw and isViewVisible(view) and state.summary ~= nil then
            if profitChart and type(profitChart._redraw) == "function" then profitChart:_redraw() end
            if wealthChart and type(wealthChart._redraw) == "function" then wealthChart:_redraw() end
        end
        if wealthChart and wealthChart.summary then
            setTextColor(wealthChart.summary, wSumCol)
        end
        anchorWealthChartHeader()
        alertsPanel:PaintPanel(pal)
        salesPanel:PaintPanel(pal)
        bestPanel:PaintPanel(pal)
        paintAlertsRows()
        paintSalesRows()
        paintBestRows()
    end

    local function syncSavedRange()
        local savedR = db().dashboardBriefRange
        if RANGE_DAYS[savedR] and savedR ~= state.rangeKey then
            state.rangeKey = savedR
            if savedR == "24h" then
                state.wealthMode = "hourly"
            elseif state.wealthMode ~= "daily" then
                state.wealthMode = "auto"
            end
            if rangeSeg and rangeSeg.SetActive then rangeSeg:SetActive(savedR, true) end
            state.lastRenderSig = nil
        end
    end

    -----------------------------------------------------------------------------------------------
    -- Full Data Refresh
    -----------------------------------------------------------------------------------------------
    function view:Refresh(force, nowOverride)
        syncSavedRange()
        if force then
            state.lastRenderSig = nil
            Brief.InvalidateCache()
        end
        state.lastNowOverride = nowOverride
        local now = nowSec(nowOverride)
        local econKey = resolveEconKey(opts.getEconKey and opts.getEconKey())
        local freshness = (type(opts.getFreshnessText) == "function" and opts.getFreshnessText())
            or ((ns.Pricing and ns.Pricing.GetSnapshotFreshnessLabel and ns.Pricing.GetSnapshotFreshnessLabel(econKey)) or "Live")
        local priceRev = (type(ns.GetPriceDataRevision) == "function" and ns.GetPriceDataRevision()) or ns.priceCacheEpoch or 0
        local Store = ns.Analytics and ns.Analytics.Store
        local storeVer = (Store and Store.version) or 0
        local ahVer = (Store and Store.ahSalesVersion) or 0
        local accVer = (Store and Store.accountingVersion) or 0
        local wlVer = (ns.Watchlist and type(ns.Watchlist.GetVersion) == "function" and ns.Watchlist.GetVersion()) or 0
        local gold = (_G.GetMoney and safeNum(_G.GetMoney(), 0)) or 0
        local dbRef = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or nil
        local themeMode = (T and type(T.GetMode) == "function" and tostring(T.GetMode()))
            or (dbRef and tostring(dbRef.theme or "")) or ""
        local themeSkin = (T and type(T.GetSkin) == "function" and tostring(T.GetSkin()))
            or (dbRef and tostring(dbRef.uiSkin or "")) or ""
        local themeKey = themeMode .. ":" .. themeSkin
        local currencyRev = (T and type(T.GetCurrencyRevision) == "function" and T.GetCurrencyRevision()) or 0
        local renderSig = table.concat({
            tostring(econKey),
            tostring(priceRev),
            tostring(storeVer),
            tostring(ahVer),
            tostring(accVer),
            tostring(wlVer),
            tostring(gold),
            tostring(state.rangeKey),
            tostring(state.wealthMode),
            tostring(floor(now / 3600)),
            themeKey,
            tostring(currencyRev),
        }, "|")
        local metaText = econKey .. " | " .. tostring(freshness)
        if not force and nowOverride == nil and state.summary ~= nil and state.lastRenderSig == renderSig
            and not hasAnyPendingItemResolved(state.pendingItemIDs) then
            if state._lastMetaText ~= metaText then
                state._lastMetaText = metaText
                metaPill:SetVariant("neutral", metaText)
                fitBannerHeader()
            end
            return
        end
        local pal = getPalette()

        greetingFs:SetText(Brief.GetGreeting(nil, opts.getPlayerName and opts.getPlayerName()))
        state._lastMetaText = metaText
        metaPill:SetVariant("neutral", metaText)
        fitBannerHeader()

        local function hydrateBriefNow()
            local curPal = getPalette()
            local summary = Brief.ComputeAHSalesSummary(econKey, state.rangeKey, now)
            local portfolio = readPortfolio(econKey, state.rangeKey)
            local wealthSeries = Brief.BuildWealthChartSeries(state.wealthMode, state.rangeKey, econKey, portfolio, now)
            local alerts = Brief.ComputeReagentPriceDrops(econKey, now, summary, opts.getPriceBank and opts.getPriceBank())

            state.summary = summary
            state.portfolio = portfolio
            state.wealthSeries = wealthSeries
            state.effectiveWealthMode = wealthSeries.mode
            state.alerts = alerts
            state.pendingItemIDs = mergePendingSets(summary.pendingItemIDs, alerts and alerts._pendingItemIDs)
            state.dirty = false
            state.lastPriceRev = priceRev
            state.lastCurrencyRev = currencyRev
            state.lastRenderSig = (nowOverride == nil) and renderSig or nil

            -- Sync wealth toggle silently & dim Daily when < 2 daily snapshots exist
            if state.wealthMode == "daily" and ((wealthSeries.dailyCount or 0) < 2) then
                state.wealthMode = "hourly"
            end
            if wealthToggle and wealthToggle.SetActive then
                wealthToggle:SetActive(wealthSeries.mode, true)
            end
            syncWealthToggleDailyState()

            -- KPI 1: Today's Profit (Running, AH_SELL only)
            kpiToday.valueFs:SetText(formatCopper(summary.todayProfit, true))
            kpiToday._valueColorKey = summary.todayProfit > 0 and "accentGreen"
                or (summary.todayProfit < 0 and "accentRed" or "text")
            kpiToday.subFs:SetText(summary.todaySalesCount > 0
                and format("%d AH %s today", summary.todaySalesCount, summary.todaySalesCount == 1 and "sale" or "sales")
                or "No AH sales yet today")

            -- KPI 2: Yesterday's Profit (AH_SELL only + % vs 7d completed-day avg)
            kpiYesterday.valueFs:SetText(formatCopper(summary.yesterdayProfit, true))
            kpiYesterday._valueColorKey = summary.yesterdayProfit > 0 and "accentGreen"
                or (summary.yesterdayProfit < 0 and "accentRed" or "text")
            if summary.yesterdayDeltaPct ~= nil then
                kpiYesterday.subFs:SetText(format("%s vs 7d avg (%s)",
                    formatSignedPct(summary.yesterdayDeltaPct), formatCopper(summary.avg7dCompleted, false)))
                kpiYesterday._subColorKey = (abs(summary.yesterdayDeltaPct) < 0.05) and "textSecondary"
                    or (summary.yesterdayDeltaPct > 0 and "accentGreen" or "accentRed")
            else
                kpiYesterday.subFs:SetText("No 7d avg")
                kpiYesterday._subColorKey = "textMuted"
            end

            -- KPI 3: Total Wealth + 3-segment breakdown bar + 24h delta
            local latestTotal = wealthSeries.latestTotal or portfolio.latestTotal or 0
            local latestGold = safeNum(portfolio.latestGold, 0) or 0
            local latestItems = safeNum(portfolio.latestItems, 0) or 0
            local latestListed = safeNum(portfolio.latestListed, 0) or 0
            if latestGold == 0 and latestItems == 0 and latestListed == 0 and latestTotal > 0 then
                latestGold = latestTotal
            end
            kpiWealth.valueFs:SetText(formatCopper(latestTotal, false))
            kpiWealth._valueColorKey = "text"
            kpiWealth:SetWealthRatios(latestGold, latestItems, latestListed)
            local gPct, iPct, lPct = computeWealthSplitPcts(latestGold, latestItems, latestListed)
            state._wealthSplit = { g = gPct, i = iPct, l = lPct }
            kpiWealth._subColorKey = (wealthSeries.change24h or 0) > 0 and "accentGreen"
                or ((wealthSeries.change24h or 0) < 0 and "accentRed" or "textSecondary")

            -- KPI 4: Best Item / Best Sale
            kpiBest.titleFs:SetText("BEST AH ITEM (" .. tostring(state.rangeKey):upper() .. ")")
            if summary.bestItem then
                kpiBest.valueFs:SetText(tostring(summary.bestItem.name))
                kpiBest._valueColorKey = "text"
                kpiBest._subColorKey = (summary.bestItem.profit or 0) >= 0 and "accentGreen" or "accentRed"
            else
                kpiBest.valueFs:SetText("No AH sales")
                kpiBest._valueColorKey = "textMuted"
                kpiBest.subFs:SetText("Post & sell on AH to track")
                kpiBest._subColorKey = "textMuted"
            end
            updateCompactKpiLabels()

            for _, card in ipairs(view.kpis) do
                card:PaintKpi(curPal)
            end

            -- Left Chart: Profit Bar Chart
            local profitTitle = (state.rangeKey == "24h")
                and "AH Profit (Hourly)"
                or ("Daily AH Profit (" .. tostring(state.rangeKey) .. ")")
            local profitBarsInput = ((summary.rangeSalesCount or 0) > 0) and summary.profitBars or {}
            profitChart:SetData(profitBarsInput, {
                title = profitTitle,
                preserveOrder = true,
                summary = formatCopper(summary.rangeTotalProfit, true),
            })

            -- Right Chart: Wealth Line Chart (Hourly or Daily)
            local wealthTitle
            local isBackfillHourly = false
            if wealthSeries.mode == "hourly" then
                if wealthSeries.usedFallback then
                    wealthTitle = "Total Wealth (Hourly Est.)"
                elseif wealthSeries.isBackfilled and not wealthSeries.hasLiveSnaps then
                    isBackfillHourly = true
                    local cwNow = safeNum(wealthChart and wealthChart.GetWidth and wealthChart:GetWidth(), 500) or 500
                    wealthTitle = (cwNow < 480) and "Total Wealth (Backfill)" or "Total Wealth (Hourly Backfill)"
                else
                    wealthTitle = "Total Wealth (Hourly)"
                end
            else
                wealthTitle = "Total Wealth (" .. tostring(state.rangeKey) .. ")"
            end
            wealthChart._backfillHourlyTitle = isBackfillHourly
            local wealthChartChange = (wealthSeries.mode == "daily")
                and (wealthSeries.rangeChange or 0)
                or (wealthSeries.change24h or 0)
            local wealthSumCol = resolveWealthSummaryColor(wealthSeries, curPal)
            wealthChart:SetData({
                {
                    name = "Total Wealth",
                    points = wealthSeries.points,
                },
            }, {
                title = wealthTitle,
                preserveOrder = true,
                summary = formatCopper(wealthChartChange, true),
                summaryColor = wealthSumCol,
                formatTooltip = formatWealthChartTooltip,
            })
            wealthChart._summaryColor = wealthSumCol
            if wealthChart.summary then
                setTextColor(wealthChart.summary, wealthSumCol)
            end
            decorateWealthChartHover(wealthChart)
            anchorWealthChartHeader()

            paintAlertsRows()
            paintSalesRows()
            paintBestRows()
        end

        local deferHydrate = (not force) and (nowOverride == nil)
            and (ns.app and ns.app._deferOpenHydration == true)
            and (_G.C_Timer and type(_G.C_Timer.After) == "function")
            and isViewVisible(view)
        if deferHydrate then
            if state._hydratePending and state._hydratePendingSig == renderSig then
                return
            end
            if state.summary == nil and kpiToday and kpiToday.subFs then
                kpiToday.subFs:SetText("Updating market data...")
            end
            state._hydrateGen = (state._hydrateGen or 0) + 1
            local myGen = state._hydrateGen
            state._hydratePending = true
            state._hydratePendingSig = renderSig
            _G.C_Timer.After(0, function()
                if state._hydrateGen ~= myGen or not isViewVisible(view) or (ns.app and ns.app._minimized) then
                    return
                end
                state._hydratePending = false
                state._hydratePendingSig = nil
                hydrateBriefNow()
                if ns.app and ns.app.activeTab == "dashboard" and ns.app._computeViewStamp then
                    ns.app._renderedViewStamp = ns.app._computeViewStamp("dashboard")
                    ns.app._renderedViewTab = "dashboard"
                end
            end)
            return
        end

        state._hydrateGen = (state._hydrateGen or 0) + 1
        state._hydratePending = false
        state._hydratePendingSig = nil
        hydrateBriefNow()
    end

    function view:SetMode(mode, silent)
        local m = (mode == "classic" or mode == "bloomberg") and mode or "brief"
        state.mode = m
        if modeSeg and modeSeg.SetActive then
            modeSeg:SetActive(state.mode, silent ~= false)
        end
    end

    function view:SetRange(rangeKey, silent)
        if not RANGE_DAYS[rangeKey] then return end
        if type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB.dashboardBriefRange ~= rangeKey then
            _G.MerchantMasterDB.dashboardBriefRange = rangeKey
        end
        if state.rangeKey == rangeKey then
            if rangeSeg and rangeSeg.SetActive then
                local curActive = (type(rangeSeg.GetActive) == "function" and rangeSeg:GetActive()) or rangeSeg.activeKey
                if curActive ~= rangeKey then
                    rangeSeg:SetActive(rangeKey, true)
                end
            end
            return
        end
        state.rangeKey = rangeKey
        if rangeKey == "24h" then
            state.wealthMode = "hourly"
        elseif state.wealthMode ~= "daily" then
            state.wealthMode = "auto"
        end
        state.lastRenderSig = nil
        if rangeSeg and rangeSeg.SetActive then
            rangeSeg:SetActive(rangeKey, silent == true)
        elseif not silent then
            self:Refresh(false)
        end
    end

    function view:_InvalidateViewOnly(reason)
        if reason == "currency" then
            local curCurRev = (T and type(T.GetCurrencyRevision) == "function" and T.GetCurrencyRevision()) or 0
            if state.lastCurrencyRev == curCurRev and state.lastRenderSig ~= nil then
                return
            end
        end
        state.lastRenderSig = nil
        state.dirty = true
    end

    function view:Invalidate(reason)
        self:_InvalidateViewOnly(reason)
    end

    view:HookScript("OnShow", function()
        syncSavedRange()
        if not isViewVisible(view) then
            state.dirty = true
            return
        end
        local curRev = (type(ns.GetPriceDataRevision) == "function" and ns.GetPriceDataRevision()) or ns.priceCacheEpoch or 0
        local curCurRev = (T and type(T.GetCurrencyRevision) == "function" and T.GetCurrencyRevision()) or 0
        local willRefresh = state.themeDirty or state.dirty or state.lastRenderSig == nil
            or (state.lastPriceRev ~= nil and state.lastPriceRev ~= curRev)
            or (state.lastCurrencyRev ~= nil and state.lastCurrencyRev ~= curCurRev)
        if state.themeDirty then
            view:ApplyTheme(willRefresh)
        end
        if willRefresh then
            state.dirty = false
            state.lastRenderSig = nil
            view:Refresh(false, state.lastNowOverride)
        end
    end)

    function view:CancelPendingHydration()
        if state._hydratePending then
            state._hydrateGen = (state._hydrateGen or 0) + 1
            state._hydratePending = false
            state._hydratePendingSig = nil
            state.dirty = true
            state.lastRenderSig = nil
        end
    end

    local function cleanupHoverAndDrag()
        view:CancelPendingHydration()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
        if bestClickBtn then
            if bestClickBtn._hlEase then bestClickBtn._hlEase:Stop() end
            if bestClickBtn.hl then bestClickBtn.hl:Hide() end
        end
        if bestSaleStrip then
            if bestSaleStrip._hlEase then bestSaleStrip._hlEase:Stop() end
            if bestSaleStrip.hl then bestSaleStrip.hl:Hide() end
        end
        for _, panel in ipairs({ alertsPanel, salesPanel, bestPanel }) do
            if panel then
                if panel.scrollHit and panel.scrollHit._stopDrag then panel.scrollHit._stopDrag() end
                for _, r in ipairs(panel.rows or {}) do
                    if r._hlEase then r._hlEase:Stop() end
                    if r.hl then r.hl:Hide() end
                end
            end
        end
    end
    if view.HookScript then
        view:HookScript("OnHide", cleanupHoverAndDrag)
    elseif view.SetScript then
        view:SetScript("OnHide", cleanupHoverAndDrag)
    end

    function view:GetState()
        return state
    end

    function view:OnItemInfoLoaded(items)
        if type(items) ~= "table" or next(items) == nil then return false end
        local matched = false
        if type(state.pendingItemIDs) == "table" then
            for id in pairs(items) do
                if state.pendingItemIDs[id] then
                    matched = true
                    break
                end
            end
        end
        if not matched and ahCache.base and type(ahCache.base.pendingItemIDs) == "table" then
            for id in pairs(items) do
                if ahCache.base.pendingItemIDs[id] then
                    matched = true
                    break
                end
            end
        end
        if not matched then return false end

        local salesChanged = false
        local alertsChanged = false
        local nextAlertPending = {}

        if ahCache.base and type(ahCache.base.pendingItemIDs) == "table" then
            if refreshBasePendingItems(ahCache.base, items) then
                salesChanged = true
            end
        end

        if state.summary then
            state.summary.pendingItemIDs = ahCache.base and ahCache.base.pendingItemIDs or nil
            for _, it in ipairs(state.summary.topItems or {}) do
                local id = it.itemID or 0
                if id > 0 and items[id] then
                    if isPlaceholderItemName(it.name) then
                        local nm = resolveItemName(id, nil, nil)
                        if nm ~= it.name then
                            it.name = nm
                            salesChanged = true
                        end
                    end
                    if isPlaceholderItemIcon(it.icon) then
                        local ic = resolveItemIcon(id, nil)
                        if ic ~= it.icon then
                            it.icon = ic
                            salesChanged = true
                        end
                    end
                end
            end
        end

        if type(state.alerts) == "table" then
            for _, al in ipairs(state.alerts) do
                local rgID = al.reagentID or 0
                local outID = al.outputItemID or 0
                if rgID > 0 then
                    if items[rgID] then
                        if isPlaceholderItemName(al.reagentName) then
                            local nm = resolveItemName(rgID, nil, nextAlertPending)
                            if nm ~= al.reagentName then
                                al.reagentName = nm
                                alertsChanged = true
                            end
                        end
                        if isPlaceholderItemIcon(al.reagentIcon) then
                            local ic = resolveItemIcon(rgID, nextAlertPending)
                            if ic ~= al.reagentIcon then
                                al.reagentIcon = ic
                                alertsChanged = true
                            end
                        end
                    else
                        if isPlaceholderItemName(al.reagentName) then addPendingItem(nextAlertPending, rgID, false) end
                        if isPlaceholderItemIcon(al.reagentIcon) then addPendingItem(nextAlertPending, rgID, true) end
                    end
                end
                if outID > 0 and isPlaceholderItemName(al.recipeName) then
                    if items[outID] then
                        local nm = resolveItemName(outID, nil, nextAlertPending)
                        if nm ~= al.recipeName then
                            al.recipeName = nm
                            alertsChanged = true
                        end
                    else
                        addPendingItem(nextAlertPending, outID, false)
                    end
                end
            end
            state.alerts._pendingItemIDs = (next(nextAlertPending) ~= nil) and nextAlertPending or nil
        end

        state.pendingItemIDs = mergePendingSets(
            ahCache.base and ahCache.base.pendingItemIDs or nil,
            state.alerts and state.alerts._pendingItemIDs or nil
        )

        if not (salesChanged or alertsChanged) then
            return false
        end

        if isViewVisible(self) then
            if salesChanged then
                if state.summary and state.summary.bestItem and kpiBest and kpiBest.valueFs then
                    kpiBest.valueFs:SetText(tostring(state.summary.bestItem.name))
                end
                paintSalesRows()
                paintBestRows()
            end
            if alertsChanged then
                paintAlertsRows()
            end
        else
            state.lastRenderSig = nil
            state.dirty = true
        end
        return true
    end

    function view:_OnCurrencyChanged()
        state.lastRenderSig = nil
        if isViewVisible(self) then
            state.dirty = false
            self:Refresh(false, state.lastNowOverride)
        else
            state.dirty = true
        end
    end

    function view:_OnWatchlistChanged()
        state.lastRenderSig = nil
        if isViewVisible(self) then
            state.dirty = false
            self:Refresh(false)
        else
            state.dirty = true
        end
    end

    if T and type(T.RegisterWidget) == "function" then
        T.RegisterWidget(view, function()
            if not isViewVisible(view) then
                state.themeDirty = true
                state.dirty = true
                state.lastRenderSig = nil
                return
            end
            view:ApplyTheme()
        end)
    end

    if T and type(T.OnCurrencyChanged) == "function" and registeredCurrencyReg ~= T.OnCurrencyChanged then
        registeredCurrencyReg = T.OnCurrencyChanged
        T.OnCurrencyChanged(onBriefCurrencyChanged)
    end

    if ns.Watchlist and type(ns.Watchlist.RegisterListener) == "function" and registeredWatchlistReg ~= ns.Watchlist.RegisterListener then
        registeredWatchlistReg = ns.Watchlist.RegisterListener
        ns.Watchlist.RegisterListener(onBriefWatchlistChanged)
    end

    activeBriefViews[view] = true
    view:Layout(state.width, state.height)
    view:ApplyTheme()
    return view
end
