-- Goblin Finance View 1: Market Overview & Multi-Pane Technical Tearsheet (Pure ASCII Lua 5.1)
-- Strict 1:1 WoW Lua replica of the View 1 dark institutional finance terminal.
-- Pooled widgets only, zero OnUpdate, zero runtime frame allocations on redraw, pure ASCII.
local _, ns = ...

local M = {}
ns.GoblinFinanceView1 = M

local floor, ceil, max, min, abs, sqrt = math.floor, math.ceil, math.max, math.min, math.abs, math.sqrt
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local tconcat, tsort = table.concat, table.sort

local C = {
    AXIS_W = 70,
    RIGHT_CUSHION = 12,
    X_TICK_SLOTS = 9,
    TF_LIST = { "24H", "7D", "1M", "3M", "ALL" },
    TF_ALIAS = { ["1D"] = "24H", ["5D"] = "7D" },
    MOVER_TAB_WIDTHS = { 52, 46, 70 },
    SEC_SCALE_FRACS = { 0.0, 0.25, 0.50, 0.75, 1.0 },
    SEC_SCALE_PTS = { "LEFT", "CENTER", "CENTER", "CENTER", "RIGHT" },
    EMPTY_TBL = {},
    DEEP_DIVE_TIP = { "Inspect multi-timeframe technical desk, stepped pivots, 15-signal rating, and real AH ask ladder." },
    MOVER_TABS = {
        { key = "gainers", label = "Gainers" },
        { key = "losers",  label = "Losers" },
        { key = "active",  label = "Most Active" },
    },
    INDEX_SECTOR_MAP = {
        ["AZX-500"] = false,
        ["CONS-30"] = "Consumables",
        ["ALCH-30"] = "Consumables",
        ["HERB-20"] = "Herbs",
        ["ORES-40"] = "Ores",
        ["MATS-50"] = "Ores",
        ["AH-VIX"]  = false,
    },
    IND_SPECS = {
        { key = "sma20", label = "SMA(20)",  color = { 0.961, 0.620, 0.043, 1.00 }, valHex = "FDE68A" },
        { key = "ema50", label = "EMA(50)",  color = { 0.220, 0.741, 0.973, 1.00 }, valHex = "BAE6FD" },
        { key = "bb",    label = "BB(20,2)", color = { 0.506, 0.549, 0.973, 1.00 }, valHex = "C7D2FE" },
        { key = "vwap",  label = "AVWAP",    color = { 0.910, 0.475, 0.976, 1.00 }, valHex = "F5D0FE" },
    },
    STAT_LABELS_1 = { "24H Ago", "7D Market Avg", "Ask #1 / Listed", "Est. Daily Sold", "24H Est. Turnover" },
    STAT_LABELS_2 = { "30D Hist Avg", "AH Supply Value", "5% Flip Breakeven", "7D Daily Swing", "vs 7D Avg" },
    SHORT_VERDICT = {
        ["STRONG BUY"]  = "S.BUY",
        ["BUY"]         = "BUY",
        ["NEUTRAL"]     = "NEUT",
        ["NO DATA"]     = "NO DATA",
        ["SELL"]        = "SELL",
        ["STRONG SELL"] = "S.SELL",
    },
    DUP_EXCHANGE_TAGS = {
        ["Herbalism Reagent"] = true,
        ["Mining Ore"]        = true,
        ["Mining & Bars"]     = true,
        ["Skinning Mat"]      = true,
        ["Tailoring Cloth"]   = true,
        ["Enchanting Mat"]    = true,
        ["Commodity"]         = true,
        ["Realm Item"]        = true,
    },
    MONTHS_UP = { "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC" },
    MONTH_PREFIX = {
        JAN = true, FEB = true, MAR = true, APR = true, MAY = true, JUN = true,
        JUL = true, AUG = true, SEP = true, OCT = true, NOV = true, DEC = true,
    },
    REGION_OFFSETS = { EU = 3600, US = -28800, KR = 32400, TW = 28800, CN = 28800 },
    IND_TIPS = {
        sma20 = {
            title = "SMA(20) - Simple Moving Average",
            desc  = "Average closing price across the last 20 bars. Price above SMA(20) leans bullish; below leans bearish. Click to toggle overlay.",
        },
        ema50 = {
            title = "EMA(50) - Exponential Moving Average",
            desc  = "Longer-term trend line weighting recent bars more heavily. Requires 50 full bars to warm up; hidden until warmed. Click to toggle overlay.",
        },
        bb = {
            title = "BB(20,2) - Bollinger Bands",
            desc  = "Volatility bands placed 2 standard deviations around the moving average. Near upper band = stretched; near lower band = oversold dip. Click to toggle overlay.",
        },
        vwap = {
            title = "VWAP - Volume-Weighted Avg Price",
            desc  = "Average price weighted by real per-bar auction volume across the visible window, showing typical price paid by active AH buyers. Click to toggle overlay.",
        },
        typavg = {
            title = "TYP AVG - Unweighted Typical Price",
            desc  = "Unweighted average of (H+L+C)/3 across visible bars because this snapshot lacks per-bar volume. Switches to real VWAP when local scan volume varies. Click to toggle overlay.",
        },
    },
    STAT_TIPS = {
        ["24H Ago"]          = "Real AH snapshot price from 24 hours ago (baseline for Hero 24H/1D price change).",
        ["Prior Day"]        = "Previous daily AH snapshot closing price (baseline when fewer than 12 hourly bars exist).",
        ["Prev Close"]       = "Previous bar closing price from real AH snapshot history.",
        ["7D Market Avg"]    = "Real 7-day market value benchmark from AH snapshots. Useful anchor for spotting undercuts or overheated ask walls.",
        ["Ask #1 / Listed"]  = "Cheapest live buyout tier (price x stack) and total units currently listed on the Auction House.",
        ["Est. Daily Sold"]  = "Estimated realm units sold per day from hourly Blizzard AH snapshots (or local AH scans when snapshots are unavailable). Items under 7 days old use a post-launch window. Blizzard's API does not publish a sales log.",
        ["24H Est. Turnover"] = "Estimated daily gold volume (Est. Daily Sold x Last Price).",
        ["30D Hist Avg"]     = "Longer-term 30-day historical market average. Helps separate short-term raid spikes from normal realm pricing.",
        ["AH Supply Value"]  = "Total gold value of all currently listed auctions for this item on the realm AH.",
        ["5% Flip Breakeven"] = "Minimum resale price (Ask #1 / 0.95) required to clear the 5% Auction House cut without losing gold.",
        ["7D Daily Swing"]   = "Median absolute day-to-day price move across recent daily snapshots. Shows realistic daily AH volatility without 365-day annualization.",
        ["vs 7D Avg"]        = "Current Ask #1 vs 7-day market average. Green = above 7D avg; Red = below 7D avg (flips need <= -5.00% vs 7D Avg, +5.26% markup, to beat the 5% AH cut).",
    },
    COL = {
        bgCanvas      = { 0.039, 0.051, 0.071, 1.00 },
        bgCard        = { 0.067, 0.086, 0.122, 1.00 },
        bgToolbar     = { 0.059, 0.078, 0.110, 1.00 },
        bgPaneBand    = { 0.051, 0.071, 0.106, 0.78 },
        bgInput       = { 0.043, 0.059, 0.086, 1.00 },
        bgMiniBox     = { 0.055, 0.075, 0.110, 1.00 },
        bgChip        = { 0.078, 0.110, 0.157, 1.00 },
        bgChipHover   = { 0.098, 0.137, 0.204, 1.00 },
        bgChipOff     = { 0.051, 0.071, 0.102, 1.00 },
        bgTicker      = { 0.110, 0.145, 0.212, 1.00 },
        bgHover       = { 0.102, 0.137, 0.196, 1.00 },
        bgSelected    = { 0.114, 0.106, 0.212, 1.00 },
        bgSectorMatch = { 0.133, 0.122, 0.255, 1.00 },
        bgNextRow     = { 0.094, 0.102, 0.192, 1.00 },
        bgTrack       = { 0.090, 0.122, 0.180, 1.00 },
        bgBreadthBar  = { 0.051, 0.071, 0.106, 1.00 },
        bgAxis        = { 0.082, 0.098, 0.141, 1.00 },
        bgCrossPill   = { 0.118, 0.161, 0.231, 1.00 },
        borderSubtle  = { 0.114, 0.149, 0.208, 1.00 },
        borderStrong  = { 0.165, 0.212, 0.294, 1.00 },
        borderChip    = { 0.145, 0.196, 0.278, 1.00 },
        borderChipOff = { 0.102, 0.133, 0.188, 1.00 },
        borderTicker  = { 0.173, 0.227, 0.322, 1.00 },
        borderRow     = { 0.137, 0.188, 0.263, 0.65 },
        borderCol     = { 0.110, 0.145, 0.204, 1.00 },
        borderMini    = { 0.102, 0.137, 0.196, 1.00 },
        gridV         = { 0.580, 0.639, 0.722, 0.06 },
        gridQ         = { 0.580, 0.639, 0.722, 0.16 },
        zeroLine      = { 0.278, 0.333, 0.412, 1.00 },
        crosshair     = { 0.886, 0.910, 0.941, 0.34 },
        accent        = { 0.420, 0.298, 0.902, 1.00 },
        accentHover   = { 0.486, 0.361, 1.000, 1.00 },
        accentBright  = { 0.486, 0.361, 1.000, 1.00 },
        accentSoft    = { 0.165, 0.137, 0.310, 1.00 },
        accentBorder  = { 0.486, 0.361, 1.000, 0.62 },
        accentLight   = { 0.769, 0.710, 0.992, 1.00 },
        accentMid     = { 0.655, 0.545, 0.980, 1.00 },
        up            = { 0.000, 0.753, 0.529, 1.00 },
        upSoft        = { 0.035, 0.200, 0.176, 1.00 },
        upBorder      = { 0.000, 0.753, 0.529, 0.28 },
        down          = { 0.965, 0.275, 0.365, 1.00 },
        downSoft      = { 0.205, 0.078, 0.118, 1.00 },
        downBorder    = { 0.965, 0.275, 0.365, 0.28 },
        macdPillBg    = { 0.059, 0.161, 0.227, 1.00 },
        nextSoft      = { 0.059, 0.161, 0.227, 1.00 },
        nextBorder    = { 0.220, 0.741, 0.973, 0.42 },
        warnSoft      = { 0.212, 0.141, 0.039, 1.00 },
        warnBorder    = { 0.961, 0.620, 0.043, 0.48 },
        amber         = { 0.961, 0.620, 0.043, 1.00 },
        sky           = { 0.220, 0.741, 0.973, 1.00 },
        orange        = { 0.984, 0.573, 0.235, 1.00 },
        slateBar      = { 0.278, 0.333, 0.412, 1.00 },
        openTick      = { 0.796, 0.835, 0.882, 1.00 },
        impOff        = { 0.149, 0.196, 0.271, 1.00 },
        textWhite     = { 1.000, 1.000, 1.000, 1.00 },
        textPrimary   = { 0.945, 0.961, 0.976, 1.00 },
        textSecondary = { 0.580, 0.639, 0.722, 1.00 },
        textMuted     = { 0.451, 0.510, 0.600, 1.00 },
    },
    HEX = {
        up        = "00C087",
        down      = "F6465D",
        amber     = "F59E0B",
        sky       = "38BDF8",
        orange    = "FB923C",
        violet    = "A78BFA",
        primary   = "F1F5F9",
        secondary = "94A3B8",
        muted     = "738299",
    },
}

local H = {}

---------------------------------------------------------------------------------------------------
-- 1. Pure-ASCII Formatting & Widget Helpers
---------------------------------------------------------------------------------------------------
local CH = ns.GoblinFinanceCharts

function H.Charts()
    return ns.GoblinFinanceCharts
end

function H.Model()
    return ns.GoblinFinanceModel
end

H.clamp = CH.Clamp
H.setSolid = CH.SetSolid
H.setTextCol = CH.SetTextColor
H.addCommas = CH.AddCommas

function H.applyFont(fs, size, weight, justifyH)
    CH.ApplyFont(fs, size or 10, weight or "regular")
    if fs and fs.SetJustifyH and justifyH then fs:SetJustifyH(justifyH) end
    if fs and fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
    if fs and fs.SetWordWrap then fs:SetWordWrap(false) end
end

function H.makeFS(parent, size, weight, col, justifyH, layer)
    return CH.MakeFS(parent, size, weight, justifyH, col, layer)
end

function H.fmtNum(val, decimals)
    local n = tonumber(val)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "--" end
    local d = decimals ~= nil and decimals or 2
    local eps = 0.5 * (10 ^ (-d))
    if n < 0 and abs(n) < eps then n = 0 end
    local s = format("%." .. tostring(d) .. "f", n)
    local intPart, fracPart = s:match("^(-?%d+)(%.%d+)$")
    if intPart then
        return CH.AddCommas(intPart) .. fracPart
    end
    return CH.AddCommas(s)
end

function H.fmtInt(val)
    return CH.FormatInt(val, "--", "--")
end

function H.fmtSigned(val, decimals, suffix)
    local n = tonumber(val)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "--" end
    local d = decimals ~= nil and decimals or 2
    local eps = 0.5 * (10 ^ (-d))
    if abs(n) < eps then n = 0 end
    local prefix = n > 0 and "+" or ""
    return prefix .. H.fmtNum(n, d) .. (suffix or "")
end

function H.priceDecimals(px, delta)
    local ap = abs(tonumber(px) or 0)
    if ap > 0 and ap < 0.25 then
        local ad = abs(tonumber(delta) or 0)
        if ap < 0.05 or (ad > 1e-6 and abs(ad * 1000 - floor(ad * 1000 + 0.5)) > 0.05) then
            return 4
        end
        return 3
    end
    return 2
end

function H.fmtGold(val, decimals)
    local s = H.fmtNum(val, decimals ~= nil and decimals or 2)
    return s == "--" and s or (s .. "g")
end

function H.fmtCompact(val)
    local n = tonumber(val)
    if n == nil then return "0" end
    if n ~= n or n == math.huge or n == -math.huge then return "--" end
    local av = abs(n)
    if av < 0.5 then return "0" end
    local sign = n < 0 and "-" or ""
    if av >= 1000000 then
        return format("%s%.2fM", sign, av / 1000000)
    elseif av >= 1000 then
        return format("%s%.1fK", sign, av / 1000)
    end
    return format("%s%.0f", sign, floor(av + 0.5))
end

function H.resolveAhNet(snap)
    local meta = snap and snap.meta
    local net = meta and tonumber(meta.ahNet)
    if net and net == net and net ~= math.huge and net > 0 and net <= 1.0 then
        return net
    end
    local sec = snap and snap.security
    local sNet = sec and tonumber(sec.ahNet)
    if sNet and sNet == sNet and sNet ~= math.huge and sNet > 0 and sNet <= 1.0 then
        return sNet
    end
    local ek = (snap and snap.econKey) or (meta and meta.econKey)
    if type(ek) == "string" then
        local lo = ek:lower()
        if lo:find(":neutral", 1, true) or lo:find("-neutral", 1, true) or lo == "neutral" then
            return 0.85
        end
    end
    if type(ns.GetDynamicAHCut) == "function" then
        local ok, cut = pcall(ns.GetDynamicAHCut, ek)
        local nCut = ok and tonumber(cut) or nil
        if nCut and nCut == nCut and nCut ~= math.huge and nCut >= 0 and nCut < 1 then
            return 1.0 - nCut
        end
    end
    return 0.95
end

function H.ahCutInfo(snap)
    local ahNet = H.resolveAhNet(snap)
    local cutPct = floor((1.0 - ahNet) * 100.0 + 0.5)
    local netPct = floor(ahNet * 100.0 + 0.5)
    local beMarkupPct = (ahNet > 0) and ((1.0 / ahNet - 1.0) * 100.0) or 0
    return ahNet, cutPct, netPct, beMarkupPct
end

function H.resolveRangeSpan(snap, defaultDays)
    local s = snap and snap.summary
    local meta = snap and snap.meta
    local unit = (s and s.rangeUnit) or (meta and meta.rangeUnit) or "D"
    if unit == "H" then
        local raw = (s and (s.rangeCount or s.rangeHours))
            or (meta and (meta.rangeCount or meta.rangeHours))
            or (s and s.rangeDays)
            or (meta and meta.rangeDays)
            or 24
        return max(1, floor((tonumber(raw) or 24) + 0.5)), "H", "hour"
    end
    local raw = (s and s.rangeDays) or (meta and (meta.rangeDays or meta.dailyBarCount)) or defaultDays or 30
    return max(1, floor((tonumber(raw) or defaultDays or 30) + 0.5)), "D", "day"
end

function H.layoutStacked3(wrap, s1, s2, s3, bw, bh, anchor, gap, v1, v2, v3)
    local wTot = floor(tonumber(bw) or 0)
    local n1, n2, n3 = tonumber(v1), tonumber(v2), tonumber(v3)
    local a1 = (s1 ~= nil and n1 and n1 == n1 and n1 ~= math.huge and n1 > 0.001) and n1 or 0
    local a2 = (s2 ~= nil and n2 and n2 == n2 and n2 ~= math.huge and n2 > 0.001) and n2 or 0
    local a3 = (s3 ~= nil and n3 and n3 == n3 and n3 ~= math.huge and n3 > 0.001) and n3 or 0
    local visCnt = (a1 > 0 and 1 or 0) + (a2 > 0 and 1 or 0) + (a3 > 0 and 1 or 0)
    if visCnt == 0 or wTot <= 0 then
        if s1 then s1:Hide() end
        if s2 then s2:Hide() end
        if s3 then s3:Hide() end
        return
    end
    local effGap = (visCnt > 1 and wTot > (gap * (visCnt - 1) + visCnt)) and gap or 0
    local usable = max(visCnt, wTot - effGap * (visCnt - 1))
    local sumV = a1 + a2 + a3
    local curX, usedW, remVis = 0, 0, visCnt

    if a1 > 0 then
        remVis = remVis - 1
        local w = (remVis == 0) and max(1, usable - usedW) or H.clamp(floor(usable * (a1 / sumV) + 0.5), 1, max(1, usable - usedW - remVis))
        s1:ClearAllPoints(); s1:SetPoint(anchor, wrap, anchor, curX, 0); s1:SetSize(w, bh); s1:Show()
        usedW = usedW + w; curX = curX + w + effGap
    elseif s1 then
        s1:Hide()
    end

    if a2 > 0 then
        remVis = remVis - 1
        local w = (remVis == 0) and max(1, usable - usedW) or H.clamp(floor(usable * (a2 / sumV) + 0.5), 1, max(1, usable - usedW - remVis))
        s2:ClearAllPoints(); s2:SetPoint(anchor, wrap, anchor, curX, 0); s2:SetSize(w, bh); s2:Show()
        usedW = usedW + w; curX = curX + w + effGap
    elseif s2 then
        s2:Hide()
    end

    if a3 > 0 then
        local w = max(1, usable - usedW)
        s3:ClearAllPoints(); s3:SetPoint(anchor, wrap, anchor, curX, 0); s3:SetSize(w, bh); s3:Show()
    elseif s3 then
        s3:Hide()
    end
end

function H.fillXTickIndices(view, n, plotL, plotR)
    local out = view._xTickIndices
    if not out then out = {}; view._xTickIndices = out end
    local maxSlots = C.X_TICK_SLOTS
    local maxTicks = (plotR - plotL) < 620 and min(7, maxSlots) or maxSlots
    local tickCount = min(maxTicks, n)
    local cnt = 0
    local prevBi = 0
    for i = 1, tickCount do
        local bi = (tickCount <= 1) and 1 or (1 + floor(((i - 1) * (n - 1)) / (tickCount - 1) + 0.5))
        if bi ~= prevBi and bi >= 1 and bi <= n then
            cnt = cnt + 1
            out[cnt] = bi
            prevBi = bi
        end
    end
    for i = cnt + 1, #out do out[i] = nil end
    return out, cnt
end

function H.createPill(parent, textSize, weight, isButton, cornerSize)
    local ch = H.Charts()
    local f = CreateFrame(isButton and "Button" or "Frame", nil, parent)
    local fillTex = ch and ch.AssetPath("pill_r4_fill.tga") or nil
    local strokeTex = ch and ch.AssetPath("pill_r4_stroke.tga") or nil
    if ch and ch.CreateNineSlice and fillTex and strokeTex then
        f._fillSlice = ch.CreateNineSlice(f, fillTex, cornerSize or 4, "BACKGROUND", 1, C.COL.bgChip, false)
        f._strokeSlice = ch.CreateNineSlice(f, strokeTex, cornerSize or 4, "BORDER", 2, C.COL.borderChip, true)
    else
        local bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
        bg:SetAllPoints(f)
        f._bgTex = bg
    end
    f._txt = H.makeFS(f, textSize or 9.5, weight or "semibold", C.COL.textPrimary, "CENTER")
    f._txt:SetPoint("CENTER", f, "CENTER", 0, 0)
    return f
end

function H.stylePill(pill, bgCol, brdCol, txtCol, label)
    if not pill then return end
    if pill._fillSlice then
        if bgCol then
            pill._fillSlice:SetColor(bgCol)
            pill._fillSlice:SetShown(true)
        else
            pill._fillSlice:SetShown(false)
        end
    elseif pill._bgTex then
        if bgCol then H.setSolid(pill._bgTex, bgCol); pill._bgTex:Show() else pill._bgTex:Hide() end
    end
    if pill._strokeSlice then
        if brdCol then
            pill._strokeSlice:SetColor(brdCol)
            pill._strokeSlice:SetShown(true)
        else
            pill._strokeSlice:SetShown(false)
        end
    end
    if txtCol then H.setTextCol(pill._txt, txtCol) end
    if label ~= nil then pill._txt:SetText(tostring(label)) end
end

function H.createBoxBorders(parent, col, layer)
    local lyr = layer or "BORDER"
    local top = parent:CreateTexture(nil, lyr, nil, 1)
    top:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    top:SetHeight(1)
    local bot = parent:CreateTexture(nil, lyr, nil, 1)
    bot:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    bot:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    bot:SetHeight(1)
    local lef = parent:CreateTexture(nil, lyr, nil, 1)
    lef:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    lef:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    lef:SetWidth(1)
    local rig = parent:CreateTexture(nil, lyr, nil, 1)
    rig:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    rig:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    rig:SetWidth(1)
    H.setSolid(top, col)
    H.setSolid(bot, col)
    H.setSolid(lef, col)
    H.setSolid(rig, col)
    return { top, bot, lef, rig }
end

function H.measureTextWidth(fs, fallbackPx)
    if fs then
        local w = 0
        if fs.GetUnboundedStringWidth then
            w = tonumber(fs:GetUnboundedStringWidth()) or 0
        end
        if w <= 4 and fs.GetStringWidth then
            w = tonumber(fs:GetStringWidth()) or 0
        end
        if w > 4 then return ceil(w) end
    end
    local txt = fs and fs.GetText and fs:GetText() or ""
    local clean = tostring(txt):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return max(fallbackPx or 24, ceil(#clean * 6.0))
end

function H.hideTooltip()
    H._tipOwner = nil
    if _G.GameTooltip and _G.GameTooltip.Hide then
        _G.GameTooltip:Hide()
    end
end

function H.hideOwnedTooltip()
    local owned = H._tipOwner
    if not owned then return end
    H._tipOwner = nil
    local tip = _G.GameTooltip
    if not (tip and tip.Hide) then return end
    if type(tip.GetOwner) == "function" then
        local ok, cur = pcall(tip.GetOwner, tip)
        if ok and cur ~= nil and cur ~= owned then
            return
        end
    end
    tip:Hide()
end

function H.showTooltip(owner, title, lines)
    local tip = _G.GameTooltip
    if not tip or not tip.SetOwner then return end
    H._tipOwner = owner
    tip:SetOwner(owner, "ANCHOR_TOP")
    if tip.ClearLines then tip:ClearLines() end
    if title then
        tip:AddLine(tostring(title), 0.95, 0.96, 0.98)
    end
    if type(lines) == "table" then
        for i = 1, #lines do
            local ln = lines[i]
            if type(ln) == "table" then
                tip:AddDoubleLine(tostring(ln[1] or ""), tostring(ln[2] or ""), 0.60, 0.66, 0.75, ln[3] or 0.94, ln[4] or 0.96, ln[5] or 0.98)
            else
                tip:AddLine(tostring(ln), 0.72, 0.78, 0.86, true)
            end
        end
    end
    if tip.Show then tip:Show() end
end

function H.deepDiveTarget(sec)
    if type(sec) ~= "table" then return "LOTUS" end
    if sec.exchange == "AZX | Realm Item" then
        return sec.itemID or sec.sym
    end
    return sec.sym or sec.itemID or "LOTUS"
end

function H.rangeTheme(pct)
    if pct >= 60 then
        return C.COL.up, C.COL.accentBright, C.HEX.up
    elseif pct >= 35 then
        return C.COL.amber, C.COL.amber, C.HEX.amber
    end
    return C.COL.down, C.COL.down, C.HEX.down
end

function H.normalizeTfKey(tf)
    if tf == nil then return nil end
    local s = tostring(tf):upper()
    return C.TF_ALIAS[s] or s
end

function H.rsiZoneInfo(val, curClose, prevClose)
    if val >= 70 then
        if curClose ~= nil and prevClose ~= nil and curClose >= prevClose then
            return "Overbought (no turn)", C.HEX.amber
        end
        return "Overbought", C.HEX.down
    elseif val >= 55 then return "Bullish", C.HEX.up
    elseif val >= 45 then return "Neutral", C.HEX.secondary
    elseif val > 30 then return "Bearish", C.HEX.down
    end
    if curClose ~= nil and prevClose ~= nil and curClose <= prevClose then
        return "Oversold (wait turn)", C.HEX.amber
    end
    return "Oversold", C.HEX.up
end

function H.isVolIndexCard(idx)
    return type(idx) == "table" and ((idx.isVolIndex == true) or (idx.sym == "AH-VIX"))
end

function H.resolveVixRegime(idx)
    local reg = idx and idx.vixRegime
    if type(reg) ~= "string" or reg == "" then
        local v = tonumber(idx and idx.last) or 0
        if v < 16 then reg = "CALM"
        elseif v < 28 then reg = "NORMAL"
        elseif v < 40 then reg = "ELEVATED"
        else reg = "SPIKE" end
    end
    reg = reg:upper()
    if reg == "CALM" then
        return reg, C.COL.upSoft, C.COL.upBorder, C.COL.up
    elseif reg == "NORMAL" then
        return reg, C.COL.nextSoft, C.COL.nextBorder, C.COL.sky
    elseif reg == "ELEVATED" then
        return reg, C.COL.warnSoft, C.COL.warnBorder, C.COL.amber
    end
    return reg, C.COL.downSoft, C.COL.downBorder, C.COL.down
end

function H.vixPolarityColor(idx, reg)
    local dPts = (idx and idx.deltaPts ~= nil) and idx.deltaPts or (tonumber(idx and idx.change) or 0)
    if dPts <= 0 then
        return C.COL.up, dPts
    end
    local v = tonumber(idx and idx.last) or 0
    if reg == "SPIKE" or reg == "HIGH" or v >= 40 then
        return C.COL.down, dPts
    end
    return C.COL.amber, dPts
end

function H.formatHeroMeta(sec)
    if type(sec) ~= "table" then return "" end
    local ex = tostring(sec.exchange or "")
    ex = ex:gsub("^AZX%s*|%s*", ""):gsub("^AZX$", "")
    ex = ex:gsub("^%s+", ""):gsub("%s+$", "")
    local sf = tostring(sec.sectorFull or sec.sector or "")
    if ex == "" or ex == sf or C.DUP_EXCHANGE_TAGS[ex] then
        return sf
    end
    if sf == "" then return ex end
    if sf:lower():find(ex:lower(), 1, true) then
        return sf
    end
    return format("%s | %s", ex, sf)
end

function H.chartFullBars(snap)
    local ch = snap and snap.chart
    if ch and ch.panes and ch.panes.macd and ch.panes.macd.barsHave then
        return tonumber(ch.panes.macd.barsHave) or 0
    end
    if snap and snap.meta and snap.meta.fullBarCount then
        return tonumber(snap.meta.fullBarCount) or 0
    end
    if snap and snap.meta and snap.meta.barCount then
        return tonumber(snap.meta.barCount) or 0
    end
    return (ch and type(ch.bars) == "table" and #ch.bars) or 0
end

function H.hasVariableVolume(snap)
    if type(snap) ~= "table" then return false end
    local ch = snap.chart
    if ch and ch.panes and ch.panes.hasVarVol ~= nil then
        return ch.panes.hasVarVol == true
    end
    if ch and ch.overlays and ch.overlays.vwapIsReal ~= nil then
        return ch.overlays.vwapIsReal == true
    end
    if snap.security and snap.security.hasRealVarVol ~= nil then
        return snap.security.hasRealVarVol == true
    end
    local bars = ch and ch.bars
    if type(bars) ~= "table" or #bars < 2 then return false end
    local vMin, vMax = 1e18, -1e18
    for i = 1, #bars do
        local v = tonumber(bars[i] and bars[i].volume) or 0
        if v < vMin then vMin = v end
        if v > vMax then vMax = v end
    end
    return vMax > vMin + 1e-6
end

function H.macdWarmupInfo(snap)
    local ch = snap and snap.chart
    local mp = ch and ch.panes and ch.panes.macd
    local barsNeed = (mp and tonumber(mp.barsNeed)) or 34
    local barsHave = (mp and tonumber(mp.barsHave)) or H.chartFullBars(snap)
    local isWarmed
    if mp and mp.isWarmed ~= nil then
        isWarmed = (mp.isWarmed == true)
    else
        isWarmed = (barsHave >= barsNeed)
    end
    local lastCross = nil
    if isWarmed then
        lastCross = (mp and mp.lastCross) or (ch and ch.macdLastCross) or nil
    end
    return isWarmed, barsHave, barsNeed, lastCross
end

function H.tfExceedsHistory(sec, tfKey)
    if type(sec) ~= "table" then return false, 0, nil end
    if sec.dataMode == "spot_only" then
        return true, 0, "Live Spot Only - no multi-bar 24H/7D history in this snapshot."
    end
    local nDaily = type(sec.dailyReal) == "table" and #sec.dailyReal or 0
    local nHourly = type(sec.hourlyReal) == "table" and #sec.hourlyReal or 0
    local isReal = (sec.dataMode == "live") or (nDaily >= 2) or (nHourly >= 2)
    if not isReal then
        return false, nDaily, nil
    end
    if tfKey == "24H" then
        if nHourly < 2 and nDaily >= 2 then
            return true, nHourly, "No 24H hourly history in this snapshot; falls back to daily bars."
        end
        return false, nHourly, nil
    elseif tfKey == "7D" then
        if nDaily < 2 then
            return true, nDaily, "Fewer than 2 daily bars; falls back to hourly history."
        end
        return false, nDaily, nil
    elseif tfKey == "1M" then
        if nDaily <= 8 then
            return true, nDaily, format("Needs >8D AH history (%dD live - currently matches 7D).", nDaily)
        end
        return false, nDaily, nil
    elseif tfKey == "3M" then
        if nDaily <= 30 then
            return true, nDaily, format("Needs >30D AH history (%dD live - capped at available daily bars).", nDaily)
        end
        return false, nDaily, nil
    elseif tfKey == "ALL" then
        if nDaily <= 65 then
            return true, nDaily, format("Full span beyond 3M needs >65D AH history (%dD live - expands as local scans grow).", nDaily)
        end
        return false, nDaily, nil
    end
    return false, nDaily, nil
end

function H.resolveDailySwing(view, sec, s)
    if sec and sec.dailySwingPct ~= nil then
        local v = tonumber(sec.dailySwingPct)
        if v and v == v and v ~= math.huge and v ~= -math.huge then return v end
    end
    if s and s.dailySwingPct ~= nil then
        local v = tonumber(s.dailySwingPct)
        if v and v == v and v ~= math.huge and v ~= -math.huge then return v end
    end
    local dBars = sec and sec.dailyReal
    if type(dBars) == "table" and #dBars >= 2 then
        local buf = view._swingBuf
        local cnt = 0
        local startIdx = max(2, #dBars - 6)
        for i = startIdx, #dBars do
            local p0 = tonumber(dBars[i - 1] and dBars[i - 1].close) or 0
            local p1 = tonumber(dBars[i] and dBars[i].close) or 0
            if p0 > 0 and p1 > 0 then
                cnt = cnt + 1
                buf[cnt] = abs((p1 - p0) / p0) * 100.0
            end
        end
        for i = #buf, cnt + 1, -1 do buf[i] = nil end
        if cnt >= 1 then
            tsort(buf)
            local mid = floor((cnt + 1) * 0.5)
            if cnt % 2 == 1 then return buf[mid] end
            return (buf[mid] + buf[mid + 1]) * 0.5
        end
    end
    local annVol = tonumber(s and s.vol30d) or 0
    if annVol ~= annVol or annVol == math.huge or annVol == -math.huge then annVol = 0 end
    return annVol > 0 and (annVol / sqrt(365.0)) or 0
end

function H.formatCalendarDay(ev, snap)
    if type(ev) ~= "table" then return "" end
    local raw = tostring(ev.day or "")
    if ev.isLive == true or raw == "" then return raw end
    local pref = raw:sub(1, 3):upper()
    if C.MONTH_PREFIX[pref] or pref == "THR" then
        return raw
    end
    local isOneOff = (ev.id == "tier1_launch")
    local diff = tonumber(ev.diffSec) or 0
    if (not isOneOff) and diff <= 7 * 86400 then
        return raw
    end
    local ts = tonumber(ev.ts)
    local dateFn = _G.date or (os and os.date)
    if not ts or type(dateFn) ~= "function" then
        return raw
    end
    local reg = tostring(ev.region or (snap and snap.meta and snap.meta.region) or "EU"):upper()
    local evOff = tonumber(ev.utcOffset)
    local metaOff = tonumber(snap and snap.meta and snap.meta.utcOffset)
    local off = (evOff and evOff == evOff and evOff ~= math.huge and evOff ~= -math.huge) and evOff
        or ((metaOff and metaOff == metaOff and metaOff ~= math.huge and metaOff ~= -math.huge) and metaOff)
        or C.REGION_OFFSETS[reg] or 3600
    local hhStr, mmStr = raw:match("(%d%d):(%d%d)")
    local targetHr = hhStr and tonumber(hhStr) or nil
    local dt = dateFn("!*t", ts + off)
    if type(dt) == "table" and targetHr ~= nil and dt.hour ~= targetHr then
        local dtPlus = dateFn("!*t", ts + off + 3600)
        local dtMinus = dateFn("!*t", ts + off - 3600)
        if type(dtPlus) == "table" and dtPlus.hour == targetHr then
            dt = dtPlus
        elseif type(dtMinus) == "table" and dtMinus.hour == targetHr then
            dt = dtMinus
        end
    end
    if type(dt) ~= "table" or not dt.month or not dt.day then
        return raw
    end
    local monStr = C.MONTHS_UP[dt.month] or "DEC"
    local timePart = (hhStr and mmStr) and (hhStr .. ":" .. mmStr) or format("%02d:%02d", dt.hour or 0, dt.min or 0)
    return format("%s %02d %s", monStr, dt.day, timePart)
end

function H.positionMatchBorders(mb, r, leftInset)
    if not mb or not r then return end
    local l = leftInset or 2
    local rt, t, b = 2, 2, 2
    mb[1]:ClearAllPoints()
    mb[1]:SetPoint("TOPLEFT", r, "TOPLEFT", l, -t)
    mb[1]:SetPoint("TOPRIGHT", r, "TOPRIGHT", -rt, -t)
    mb[1]:SetHeight(1)
    mb[2]:ClearAllPoints()
    mb[2]:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", l, b)
    mb[2]:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -rt, b)
    mb[2]:SetHeight(1)
    mb[3]:ClearAllPoints()
    mb[3]:SetPoint("TOPLEFT", r, "TOPLEFT", l, -t)
    mb[3]:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", l, b)
    mb[3]:SetWidth(1)
    mb[4]:ClearAllPoints()
    mb[4]:SetPoint("TOPRIGHT", r, "TOPRIGHT", -rt, -t)
    mb[4]:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -rt, b)
    mb[4]:SetWidth(1)
end

---------------------------------------------------------------------------------------------------
-- 2. Section Builders (All Widgets Pre-Allocated Once in M.Create)
---------------------------------------------------------------------------------------------------
function H.onIndexClick(btn)
    local view = btn._view
    local idx = btn._idxData
    if not view or not idx then return end
    local secKey = C.INDEX_SECTOR_MAP[idx.sym]
    if secKey then
        if view.pinnedSector == secKey then
            view.pinnedSector = nil
        else
            view.pinnedSector = secKey
        end
    else
        view.pinnedSector = nil
    end
    H.renderIndices(view)
    H.renderMovers(view)
    H.renderSectors(view)
end

function H.onIndexEnter(btn)
    local view = btn._view
    local card = btn._card
    local idx = btn._idxData
    if card and card.SetBorderColor then
        card:SetBorderColor(C.COL.borderStrong)
    end
    if not idx or not view then return end
    local secKey = C.INDEX_SECTOR_MAP[idx.sym]
    local hint = secKey and ("Click to filter Movers by " .. secKey) or "Click to clear sector filter"
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    if H.isVolIndexCard(idx) then
        local reg, _, _, regCol = H.resolveVixRegime(idx)
        local dirCol, dPts = H.vixPolarityColor(idx, reg)

        local r1 = rows[1]
        r1[1] = "Volatility Level"
        r1[2] = H.fmtNum(idx.last, idx.decimals or 2)
        r1[3], r1[4], r1[5] = 1, 1, 1
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = "1D Change (pts)"
        r2[2] = format("%s pts", H.fmtSigned(dPts, 2))
        r2[3], r2[4], r2[5] = dirCol[1], dirCol[2], dirCol[3]
        lines[#lines + 1] = r2

        local r3 = rows[3]
        r3[1] = "Vol Regime"
        r3[2] = reg
        r3[3], r3[4], r3[5] = regCol[1], regCol[2], regCol[3]
        lines[#lines + 1] = r3

        lines[#lines + 1] = "Rolling AH volatility gauge (<16 CALM, 16-28 NORMAL, 28-40 ELEVATED, >=40 SPIKE). Falling VIX = calmer pricing."
        lines[#lines + 1] = hint
    else
        local spanLbl = idx.spanLabel or idx.periodLabel or "30D"
        local r1 = rows[1]
        r1[1] = "Index Level"
        r1[2] = H.fmtNum(idx.last, 0)
        r1[3], r1[4], r1[5] = 1, 1, 1
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = "1D Change"
        r2[2] = format("%s (%s)", H.fmtSigned(idx.change, 0), H.fmtSigned(idx.changePct, 2, "%"))
        r2[3] = idx.isUp and 0 or 0.96
        r2[4] = idx.isUp and 0.75 or 0.27
        r2[5] = idx.isUp and 0.53 or 0.36
        lines[#lines + 1] = r2

        local r3 = rows[3]
        r3[1] = spanLbl .. " Return"
        r3[2] = H.fmtSigned(idx.pct30, 1, "%")
        r3[3] = idx.isUp30 and 0 or 0.96
        r3[4] = idx.isUp30 and 0.75 or 0.27
        r3[5] = idx.isUp30 and 0.53 or 0.36
        lines[#lines + 1] = r3

        lines[#lines + 1] = "Base 1,000 = 10D realm baseline"
        lines[#lines + 1] = hint
    end
    H.showTooltip(btn, format("%s - %s", idx.sym, idx.name), lines)
end

function H.onIndexLeave(btn)
    local view = btn._view
    local card = btn._card
    local idx = btn._idxData
    H.hideTooltip()
    if card and card.SetBorderColor then
        local secKey = idx and C.INDEX_SECTOR_MAP[idx.sym] or nil
        local active = view and secKey and view.pinnedSector == secKey
        card:SetBorderColor(active and C.COL.accentBright or C.COL.borderSubtle)
    end
end

function H.buildIndicesStrip(view)
    local ch = H.Charts()
    view._idxCards = {}
    for i = 1, 5 do
        local card = ch.CreateCard(view.frame, {
            bgColor = C.COL.bgCard,
            borderColor = C.COL.borderSubtle,
            cornerSize = 6,
        })
        card._symFs = H.makeFS(card, 11, "semibold", C.COL.textPrimary, "LEFT")
        card._nameFs = H.makeFS(card, 9, "regular", C.COL.textMuted, "LEFT")
        card._priceFs = H.makeFS(card, 15.5, "semibold", C.COL.textWhite, "LEFT")
        card._deltaFs = H.makeFS(card, 10, "semibold", C.COL.up, "LEFT")
        card._tag30Fs = H.makeFS(card, 8.5, "semibold", C.COL.up, "RIGHT")
        card._regimePill = H.createPill(card, 7.5, "semibold", false, 3)
        card._regimePill:Hide()
        card._spark = ch.CreateSparkline(card)

        local btn = CreateFrame("Button", nil, card)
        btn:SetAllPoints(card)
        btn._view = view
        btn._card = card
        btn:SetScript("OnClick", H.onIndexClick)
        btn:SetScript("OnEnter", H.onIndexEnter)
        btn:SetScript("OnLeave", H.onIndexLeave)
        card._btn = btn

        view._idxCards[i] = card
    end
end

function H.onTfClick(btn)
    local view = btn._view
    local tf = btn._tfKey
    if not view or not tf or view.tfKey == tf then return end
    view.tfKey = tf
    view._tfUserOverride = true
    view._dirty = true
    view:Render()
end

function H.onTfEnter(btn)
    local view = btn._view
    local tf = btn._tfKey
    local sec = view and view._snapshot and view._snapshot.security
    if not view or not tf or not sec then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    local exceeds, barCnt, reason = H.tfExceedsHistory(sec, tf)
    local title
    if tf == "24H" then title = "24H - Hourly Intraday View"
    elseif tf == "7D" then title = "7D - 7-Day Daily View"
    elseif tf == "1M" then title = "1M - 30-Day Daily View"
    elseif tf == "3M" then title = "3M - 65-Day Rolling Daily View (~3 Months)"
    else title = "ALL - Full Available Daily History" end

    local r1 = rows[1]
    r1[1] = "History Available"
    r1[2] = (tf == "24H") and format("%d hourly bars", type(sec.hourlyReal) == "table" and #sec.hourlyReal or 0)
        or format("%d daily bars", type(sec.dailyReal) == "table" and #sec.dailyReal or barCnt)
    r1[3] = exceeds and 0.96 or 0.00
    r1[4] = exceeds and 0.62 or 0.75
    r1[5] = exceeds and 0.04 or 0.53
    lines[#lines + 1] = r1

    if reason then
        lines[#lines + 1] = reason
    elseif tf == "3M" then
        lines[#lines + 1] = "Shows up to the last 65 daily sessions (~3 months of AH history)."
    elseif tf == "ALL" then
        lines[#lines + 1] = "Shows the full available realm daily history beyond the 3M window."
    else
        lines[#lines + 1] = "Click to switch View 1 chart and technical trend timeframe."
    end
    H.showTooltip(btn, title, lines)
end

function H.onBarsTagEnter(btn)
    local view = btn._view
    local snap = view and view._snapshot
    local sec = snap and snap.security
    if not snap or not sec then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    local r1 = rows[1]
    r1[1] = "Data Mode"
    r1[2] = (sec.dataMode == "live") and "Live AH Snapshot"
        or ((sec.dataMode == "spot_only") and "Live Spot Only" or "Offline Anchored")
    r1[3], r1[4], r1[5] = (sec.dataMode == "live") and 0.00 or 0.96, (sec.dataMode == "live") and 0.75 or 0.62, (sec.dataMode == "live") and 0.53 or 0.04
    lines[#lines + 1] = r1

    local r2 = rows[2]
    r2[1] = "Visible Bars"
    r2[2] = format("%d (%s)", (snap.chart and snap.chart.bars and #snap.chart.bars) or 0, tostring(snap.meta and snap.meta.tfKey or ""))
    r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
    lines[#lines + 1] = r2

    lines[#lines + 1] = "Bar count reflects real snapshot/local AH history. Daily spans expand automatically as more days are scanned."
    H.showTooltip(btn, "Chart Bar Source", lines)
end

function H.onDeltaHitEnter(btn)
    local view = btn._view
    local snap = view and view._snapshot
    local sec = snap and snap.security
    local s = snap and snap.summary
    if not sec or not s then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end
    local pDec = H.priceDecimals(sec.lastPrice, sec.dayChg)
    local prevLbl = sec.prevCloseLabel or s.prevCloseLabel or ((type(sec.hourlyReal) == "table" and #sec.hourlyReal >= 12) and "24H Ago" or "Prior Day")

    local r1 = rows[1]
    r1[1] = prevLbl
    r1[2] = H.fmtGold(s.prevClose, pDec)
    r1[3], r1[4], r1[5] = 0.94, 0.96, 0.98
    lines[#lines + 1] = r1

    local r2 = rows[2]
    r2[1] = "Last / Ask #1"
    r2[2] = H.fmtGold(sec.lastPrice, pDec)
    r2[3], r2[4], r2[5] = 1, 1, 1
    lines[#lines + 1] = r2

    local r3 = rows[3]
    r3[1] = "24H Open"
    r3[2] = H.fmtGold(s.open, pDec)
    r3[3], r3[4], r3[5] = 0.80, 0.84, 0.88
    lines[#lines + 1] = r3

    lines[#lines + 1] = format("Hero delta compares current spot against %s (%s).", prevLbl, H.fmtGold(s.prevClose, pDec))
    H.showTooltip(btn, format("%s - %s Change", tostring(sec.sym or ""), prevLbl), lines)
end

function H.onIndChipClick(btn)
    local view = btn._view
    local key = btn._indKey
    if not view or not key then return end
    view.overlays[key] = not view.overlays[key]
    H.renderHeroIndicators(view)
    H.renderCandleOnly(view)
end

function H.onIndChipEnter(btn)
    local view = btn._view
    if not view then return end
    local key = btn._indKey
    if view.overlays[key] then
        H.stylePill(btn, C.COL.bgChipHover, C.COL.borderStrong, nil, nil)
    end
    local snap = view._snapshot
    local ov = snap and snap.chart and snap.chart.overlays or C.EMPTY_TBL
    local nFull = H.chartFullBars(snap)
    local vwapIsReal
    if ov.vwapIsReal ~= nil then
        vwapIsReal = (ov.vwapIsReal == true)
    else
        vwapIsReal = H.hasVariableVolume(snap)
    end
    local tipKey = (key == "vwap" and not vwapIsReal) and "typavg" or key
    local tip = C.IND_TIPS[tipKey]
    if not tip then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end
    local r1 = rows[1]
    r1[1] = "Status"
    r1[2] = view.overlays[key] and "Overlay ON" or "Overlay OFF"
    r1[3], r1[4], r1[5] = view.overlays[key] and 0.00 or 0.60, view.overlays[key] and 0.75 or 0.66, view.overlays[key] and 0.53 or 0.75
    lines[#lines + 1] = r1

    if key == "sma20" and nFull < 20 then
        local r2 = rows[2]
        r2[1] = "Warmup"
        r2[2] = format("%d / 20 bars (expanding)", nFull)
        r2[3], r2[4], r2[5] = 0.96, 0.62, 0.04
        lines[#lines + 1] = r2
    elseif key == "ema50" then
        local ema50Warmed
        if ov.ema50Warmed ~= nil then
            ema50Warmed = (ov.ema50Warmed == true)
        else
            ema50Warmed = (nFull >= 50)
        end
        if not ema50Warmed then
            local r2 = rows[2]
            r2[1] = "Warmup"
            r2[2] = format("%d / 50 bars (unwarmed - N/A)", nFull)
            r2[3], r2[4], r2[5] = 0.96, 0.62, 0.04
            lines[#lines + 1] = r2
        end
    elseif key == "bb" then
        local bbP = tonumber(ov.bbPeriod) or min(20, max(2, nFull))
        if nFull < 20 then
            local r2 = rows[2]
            r2[1] = "Warmup"
            r2[2] = format("%d / 20 bars (BB(%d,2))", nFull, bbP)
            r2[3], r2[4], r2[5] = 0.96, 0.62, 0.04
            lines[#lines + 1] = r2
        end
        local bars = snap and snap.chart and snap.chart.bars
        local nb = type(bars) == "table" and #bars or 0
        if nb > 0 and ov.bbPctB and ov.bbPctB[nb] ~= nil then
            local pbVal = tonumber(ov.bbPctB[nb]) or 0.5
            local r3 = rows[3]
            r3[1] = "%B Band Position"
            r3[2] = format("%.0f%% (%s)", pbVal * 100.0, pbVal >= 1.0 and "Stretched High" or (pbVal <= 0.0 and "Oversold Low" or "Mid-Band"))
            r3[3] = pbVal >= 1.0 and 0.96 or (pbVal <= 0.0 and 0.00 or 0.85)
            r3[4] = pbVal >= 1.0 and 0.27 or (pbVal <= 0.0 and 0.75 or 0.88)
            r3[5] = pbVal >= 1.0 and 0.36 or (pbVal <= 0.0 and 0.53 or 0.94)
            lines[#lines + 1] = r3
        end
    end

    lines[#lines + 1] = tip.desc
    H.showTooltip(btn, tip.title, lines)
end

function H.onIndChipLeave(btn)
    local view = btn._view
    H.hideTooltip()
    if not view then return end
    local on = view.overlays[btn._indKey]
    H.stylePill(btn, on and C.COL.bgChip or C.COL.bgChipOff, on and C.COL.borderChip or C.COL.borderChipOff, nil, nil)
end

function H.onTrendPillClick(btn)
    local view = btn._view
    if not view or not view._snapshot or not view._snapshot.security then return end
    local cb = view.opts and view.opts.onOpenDeepDive
    if type(cb) == "function" then
        cb(H.deepDiveTarget(view._snapshot.security), "view1", view._trendTfKey or "1H")
    end
end

function H.onTrendPillEnter(btn)
    local view = btn._view
    local tech = view and view._trendData
    local sec = view and view._snapshot and view._snapshot.security
    if not tech or not sec then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    local tf = view._trendTfKey or "1H"
    local verdict = tostring(tech.verdict or "NEUTRAL")
    local vctx = view._verdictCtx
    local scVal = tonumber(tech.score) or 0
    local isNoData = (tech.isWarmingUp == true) or (verdict == "NO DATA")
    local isBuy = (not isNoData) and ((scVal >= 0.15) or (verdict:find("BUY", 1, true) ~= nil))
    local isSell = (not isNoData) and ((scVal <= -0.15) or (verdict:find("SELL", 1, true) ~= nil))

    local r1 = rows[1]
    r1[1] = "Indicator Votes"
    r1[2] = format("%d Buy / %d Neut / %d Sell (%d active)",
        tech.totalBuy or 0, tech.totalNeut or 0, tech.totalSell or 0, tech.totalSignals or 0)
    r1[3] = isBuy and 0.00 or (isSell and 0.96 or 0.85)
    r1[4] = isBuy and 0.75 or (isSell and 0.27 or 0.88)
    r1[5] = isBuy and 0.53 or (isSell and 0.36 or 0.94)
    lines[#lines + 1] = r1

    if isNoData then
        lines[#lines + 1] = "Warming up: fewer than 3 indicators have enough bars on this timeframe. Switch timeframe or wait for more AH history."
    elseif isSell then
        lines[#lines + 1] = "Short-term chart is slipping below recent averages (no short-selling on WoW AH). If buying, wait for cheaper undercuts; check Event Outlook before selling raid stock."
    elseif isBuy then
        local ahNet, cutPct, _, beMarkupPct = H.ahCutInfo(view._snapshot)
        local rawAsk = sec.rawMinAskPx or sec.minAskPx or sec.lastPrice or 0
        local beG = (sec.flipBreakevenG and sec.flipBreakevenG > 0 and sec.flipBreakevenG)
            or (vctx and vctx.breakEvenSellG) or (rawAsk / ahNet)
        lines[#lines + 1] = format("Price is climbing above recent averages. Flipping for resale needs >= %s (+%.2f%%) to clear the %d%% AH cut.", H.fmtGold(beG, H.priceDecimals(beG)), beMarkupPct, cutPct)
    else
        lines[#lines + 1] = "Chart indicators are balanced with no strong directional edge right now."
    end

    if type(vctx) == "table" then
        if vctx.tfDiverges and vctx.altTfKey and vctx.altVerdict then
            local r2 = rows[2]
            r2[1] = format("Alt Trend (%s)", tostring(vctx.altTfKey))
            r2[2] = tostring(vctx.altVerdict)
            r2[3], r2[4], r2[5] = 0.22, 0.74, 0.97
            lines[#lines + 1] = r2
        end
        if vctx.catalystBias and vctx.catalystBias ~= "NONE" then
            local r3 = rows[3]
            r3[1] = "Event Outlook"
            r3[2] = tostring(vctx.catalystTag or vctx.catalystBiasLabel or vctx.catalystBias)
            r3[3], r3[4], r3[5] = 0.96, 0.62, 0.04
            lines[#lines + 1] = r3
        end
    end

    lines[#lines + 1] = "Click to open Deep Dive technical desk"
    H.showTooltip(btn, format("%s - %s Chart Trend: %s", tostring(sec.name or sec.sym), tf, verdict), lines)
end

function H.onCatalystPillEnter(btn)
    local view = btn._view
    local vctx = view and view._verdictCtx
    local sec = view and view._snapshot and view._snapshot.security
    if type(vctx) ~= "table" or not sec then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    local r1 = rows[1]
    r1[1] = "Event Bias"
    r1[2] = tostring(vctx.catalystTag or vctx.catalystBiasLabel or vctx.catalystBias or "NONE")
    r1[3], r1[4], r1[5] = vctx.conflictsWithTech and 0.96 or 0.22, vctx.conflictsWithTech and 0.62 or 0.74, vctx.conflictsWithTech and 0.04 or 0.97
    lines[#lines + 1] = r1

    if vctx.eventTitle and vctx.eventTitle ~= "" then
        local r2 = rows[2]
        r2[1] = tostring(vctx.eventTitle)
        r2[2] = tostring(vctx.countdown or "")
        r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
        lines[#lines + 1] = r2
    end

    if vctx.alsoActive and vctx.alsoActive ~= "" then
        local r5 = rows[5]
        r5[1] = "Also Active"
        r5[2] = tostring(vctx.alsoActive)
        r5[3], r5[4], r5[5] = 0.72, 0.78, 0.86
        lines[#lines + 1] = r5
    end

    if vctx.conflictsWithTech then
        lines[#lines + 1] = "Chart vs Event Divergence: short-term chart trend disagrees with this upcoming event catalyst. Pure chart trend stays unblended."
    end
    if vctx.caveat and vctx.caveat ~= "" then
        lines[#lines + 1] = tostring(vctx.caveat)
    end
    local eg = (type(vctx.economicGuard) == "table" and vctx.economicGuard)
        or (type(vctx.econGuard) == "table" and vctx.econGuard) or nil
    if eg and eg.primary and eg.primary ~= "" then
        local r3 = rows[3]
        r3[1] = "Economic Guard"
        r3[2] = tostring(eg.primary)
        r3[3], r3[4], r3[5] = 0.96, 0.62, 0.04
        lines[#lines + 1] = r3
    end
    local beG = (sec.flipBreakevenG and sec.flipBreakevenG > 0 and sec.flipBreakevenG) or vctx.breakEvenSellG
    if beG and beG > 0 then
        local _, cutPct = H.ahCutInfo(view._snapshot)
        local r4 = rows[4]
        r4[1] = format("%d%% Cut Breakeven", cutPct)
        r4[2] = H.fmtGold(beG, H.priceDecimals(beG))
        r4[3], r4[4], r4[5] = 0.94, 0.96, 0.98
        lines[#lines + 1] = r4
    end
    if vctx.tooltipSummary and vctx.tooltipSummary ~= "" then
        lines[#lines + 1] = tostring(vctx.tooltipSummary)
    end
    lines[#lines + 1] = "Click to open Deep Dive technical desk"

    H.showTooltip(btn, format("%s - Catalyst & Economic Outlook", tostring(sec.name or sec.sym)), lines)
end

function H.onDeepDiveClick(btn)
    local view = btn._view
    if not view or not view._snapshot or not view._snapshot.security then return end
    local cb = view.opts and view.opts.onOpenDeepDive
    if type(cb) == "function" then
        cb(H.deepDiveTarget(view._snapshot.security), "view1", view._trendTfKey)
    end
end

function H.onDeepDiveEnter(btn)
    H.stylePill(btn, C.COL.accentHover, C.COL.accentBorder, C.COL.textWhite, nil)
    H.showTooltip(btn, "Open Deep Dive", C.DEEP_DIVE_TIP)
end

function H.onDeepDiveLeave(btn)
    H.stylePill(btn, C.COL.accent, C.COL.accentBorder, C.COL.textWhite, nil)
    H.hideTooltip()
end

function H.buildHeroCard(view)
    local ch = H.Charts()
    local card = ch.CreateCard(view.frame, {
        bgColor = C.COL.bgCard,
        borderColor = C.COL.borderSubtle,
        cornerSize = 6,
    })

    card._tickerPill = H.createPill(card, 11, "semibold", false, 4)
    H.stylePill(card._tickerPill, C.COL.bgTicker, C.COL.borderTicker, C.COL.textWhite, "LOTUS")

    card._nameFs = H.makeFS(card, 14.5, "semibold", C.COL.textWhite, "LEFT")
    card._trendPill = H.createPill(card, 8.5, "semibold", true, 4)
    card._trendPill._view = view
    card._trendPill:SetScript("OnClick", H.onTrendPillClick)
    card._trendPill:SetScript("OnEnter", H.onTrendPillEnter)
    card._trendPill:SetScript("OnLeave", H.hideTooltip)
    card._trendPill:Hide()

    card._catPill = H.createPill(card, 8.5, "semibold", true, 4)
    card._catPill._view = view
    card._catPill:SetScript("OnClick", H.onTrendPillClick)
    card._catPill:SetScript("OnEnter", H.onCatalystPillEnter)
    card._catPill:SetScript("OnLeave", H.hideTooltip)
    card._catPill:Hide()

    card._metaFs = H.makeFS(card, 9, "regular", C.COL.textMuted, "LEFT")

    card._priceValFs = H.makeFS(card, 20, "semibold", C.COL.textWhite, "LEFT")
    card._deltaFs = H.makeFS(card, 11, "semibold", C.COL.up, "LEFT")
    card._pctPill = H.createPill(card, 9.5, "semibold", false, 4)
    local deltaHit = CreateFrame("Frame", nil, card)
    if deltaHit.EnableMouse then deltaHit:EnableMouse(true) end
    deltaHit._view = view
    deltaHit:SetScript("OnEnter", H.onDeltaHitEnter)
    deltaHit:SetScript("OnLeave", H.hideTooltip)
    card._deltaHit = deltaHit
    card._subFs = H.makeFS(card, 8, "regular", C.COL.textMuted, "LEFT")

    local ddBtn = H.createPill(card, 10, "semibold", true, 4)
    H.stylePill(ddBtn, C.COL.accent, C.COL.accentBorder, C.COL.textWhite, "Deep Dive >")
    ddBtn._view = view
    ddBtn:SetScript("OnClick", H.onDeepDiveClick)
    ddBtn:SetScript("OnEnter", H.onDeepDiveEnter)
    ddBtn:SetScript("OnLeave", H.onDeepDiveLeave)
    card._deepDiveBtn = ddBtn

    local tfTrack = H.createPill(card, 9, "regular", false, 4)
    H.stylePill(tfTrack, C.COL.bgInput, C.COL.borderSubtle, C.COL.textMuted, "")
    card._tfTrack = tfTrack

    card._tfBtns = {}
    for i = 1, #C.TF_LIST do
        local tf = C.TF_LIST[i]
        local b = H.createPill(tfTrack, 10, "semibold", true, 3)
        b._view = view
        b._tfKey = tf
        b:SetScript("OnClick", H.onTfClick)
        b:SetScript("OnEnter", H.onTfEnter)
        b:SetScript("OnLeave", H.hideTooltip)
        card._tfBtns[i] = b
    end

    card._barsTag = H.createPill(card, 9.5, "regular", false, 4)
    H.stylePill(card._barsTag, C.COL.bgToolbar, C.COL.borderSubtle, C.COL.textSecondary, "24H Real Hourly")
    if card._barsTag.EnableMouse then card._barsTag:EnableMouse(true) end
    card._barsTag._view = view
    card._barsTag:SetScript("OnEnter", H.onBarsTagEnter)
    card._barsTag:SetScript("OnLeave", H.hideTooltip)

    card._indChips = {}
    for i = 1, #C.IND_SPECS do
        local sp = C.IND_SPECS[i]
        local chip = H.createPill(card, 8, "regular", true, 4)
        chip._view = view
        chip._indKey = sp.key
        chip._spec = sp
        chip._txt:ClearAllPoints()
        chip._txt:SetPoint("LEFT", chip, "LEFT", 13, 0)
        chip._txt:SetJustifyH("LEFT")
        local sw = chip:CreateTexture(nil, "OVERLAY", nil, 2)
        sw:SetPoint("LEFT", chip, "LEFT", 4, 0)
        sw:SetSize(6, 2)
        H.setSolid(sw, sp.color)
        chip._swatches = { sw }
        chip:SetScript("OnClick", H.onIndChipClick)
        chip:SetScript("OnEnter", H.onIndChipEnter)
        chip:SetScript("OnLeave", H.onIndChipLeave)
        card._indChips[i] = chip
    end

    view._heroCard = card
end

function H.onVolStripEnter(btn)
    local view = btn._view
    local snap = view and view._snapshot
    local sec = snap and snap.security
    local s = snap and snap.summary
    if not snap or not sec then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    local estSold = (s and s.estDailySold) or sec.estDailySold or 0
    local r1 = rows[1]
    r1[1] = "Est. Daily Sold"
    r1[2] = ((estSold > 0 and estSold < 10) and H.fmtNum(estSold, 1) or H.fmtInt(estSold)) .. "/d"
    r1[3], r1[4], r1[5] = 0.94, 0.96, 0.98
    lines[#lines + 1] = r1

    local r2 = rows[2]
    r2[1] = "Hourly Avg Rate"
    r2[2] = format("~%s/h", (estSold / 24.0 < 10) and H.fmtNum(estSold / 24.0, 1) or H.fmtInt(estSold / 24.0))
    r2[3], r2[4], r2[5] = 0.80, 0.84, 0.88
    lines[#lines + 1] = r2

    lines[#lines + 1] = "SnapshotData stores one daily velocity rate without per-bar volume history, so flat identical bars are collapsed to save chart height. Full volume bars appear automatically when local scan volume varies."
    H.showTooltip(btn, "Volume Pane Collapsed (Flat Snapshot Rate)", lines)
end

function H.onSubPaneToggleClick(btn)
    local view = btn and btn._view
    local cc = view and view._chartCard
    if not view or not cc or view._isSpotOnly then return end
    local isCollapsed = view[btn._flagKey] == true
    view[btn._modeKey] = isCollapsed and "show" or "hide"
    if cc._chartLayoutW and cc._chartLayoutH then
        H.layoutChart(view, cc._chartLayoutX, cc._chartLayoutY, cc._chartLayoutW, cc._chartLayoutH)
    end
    if view._snapshot then
        H.renderChart(view)
    end
end

function H.onSubPaneToggleEnter(btn)
    local view = btn._view
    if not view then return end
    if not view._isSpotOnly then
        if btn._isStrip and btn._bg then
            H.setSolid(btn._bg, C.COL.bgHover)
        else
            H.stylePill(btn, C.COL.bgChipHover, C.COL.accentBorder, C.COL.textWhite)
        end
    end
    local lines = view._pillTipLines
    for i = #lines, 1, -1 do lines[i] = nil end
    local snap = view._snapshot
    if btn._kind == "rsi" then
        lines[#lines + 1] = "RSI(14) momentum oscillator (30 oversold / 70 overbought)."
        if view._isSpotOnly then
            lines[#lines + 1] = "Unavailable in Live Spot Only mode (needs >=2 historical bars)."
        else
            lines[#lines + 1] = view._rsiCollapsed and "Click to expand the RSI(14) sub-pane." or "Click to collapse the RSI(14) pane and give price candles more height."
        end
        H.showTooltip(btn, "Toggle RSI(14) Pane", lines)
    else
        local macdWarmed, bHave, bNeed = H.macdWarmupInfo(snap)
        lines[#lines + 1] = "MACD(12,26,9) trend-following momentum histogram and signal line."
        if view._isSpotOnly then
            lines[#lines + 1] = "Unavailable in Live Spot Only mode (needs >=2 historical bars)."
        else
            if not macdWarmed then
                lines[#lines + 1] = format("Currently warming up (%d/%d bars - not voting). Auto-collapsed to maximize candle height.", bHave, bNeed)
            end
            lines[#lines + 1] = view._macdCollapsed and "Click to expand the MACD(12,26,9) sub-pane." or "Click to collapse the MACD(12,26,9) pane and give price candles more height."
        end
        H.showTooltip(btn, "Toggle MACD(12,26,9) Pane", lines)
    end
end

function H.onSubPaneToggleLeave(btn)
    local view = btn and btn._view
    if view then
        local isOff = (view._isSpotOnly == true) or (view[btn._flagKey] == true)
        if btn._isStrip and btn._bg then
            H.setSolid(btn._bg, C.COL.bgPaneBand)
        else
            if not isOff then
                H.stylePill(btn, C.COL.accentSoft, C.COL.accentBorder, C.COL.textWhite)
            else
                H.stylePill(btn, C.COL.bgChipOff, C.COL.borderChipOff, C.COL.textMuted)
            end
        end
    end
    H.hideTooltip()
end

function H.updateChartReadoutsForBar(view, idx)
    local snap = view._snapshot
    if not snap or not snap.chart or not snap.chart.bars then return end
    local ch = snap.chart
    local bars = ch.bars
    local n = #bars
    local sym = snap.security and snap.security.sym or "LOTUS"
    local cc = view._chartCard
    if n == 0 then return end
    if (snap.security and snap.security.dataMode == "spot_only") or n < 2 then
        local spDec = H.priceDecimals(snap.security and snap.security.lastPrice)
        cc._ohlcLeft:SetText(format(
            "|cff%s%s|r |cff%s-|r |cff%sLive Spot Only (%s)|r   |cff%sNo 24H/7D bar history|r",
            C.HEX.primary, sym, C.HEX.muted, C.HEX.amber,
            H.fmtGold(snap.security and snap.security.lastPrice or (bars[1] and bars[1].close), spDec),
            C.HEX.muted
        ))
        cc._ohlcRight:SetText("")
        cc._ohlcRight:Hide()
        return
    end

    local i = H.clamp(idx or n, 1, n)
    local b = bars[i]
    local pb = i > 1 and bars[i - 1] or b
    local bChg = (b.close or 0) - (pb.close or 0)
    local bPct = (pb.close or 0) > 0 and ((bChg / pb.close) * 100.0) or 0
    local bHex = ((b.close or 0) >= (b.open or 0)) and C.HEX.up or C.HEX.down
    local chgHex = (bChg >= 0) and C.HEX.up or C.HEX.down
    local pDec = H.priceDecimals(b.close or (snap.security and snap.security.lastPrice), bChg)
    local bVol = b.volume or 0
    local volMa = (ch.volMa20 and ch.volMa20[i]) or bVol
    local rVol = volMa > 0 and (bVol / volMa) or 1.0
    local rVolHex = rVol >= 1.0 and C.HEX.up or C.HEX.secondary
    local bTurn = bVol * (b.close or 0)
    local hasVarVol = H.hasVariableVolume(snap)
    local activeTf = H.normalizeTfKey((snap.meta and snap.meta.tfKey) or view.tfKey or "24H")

    cc._ohlcLeft:SetText(format(
        "|cff%s%s|r |cff%s-|r |cff%s%s|r   |cff%sO|r |cff%s%s|r  |cff%sH|r |cff%s%s|r  |cff%sL|r |cff%s%s|r  |cff%sC|r |cff%s%s|r   |cff%sBar|r |cff%s%s (%s)|r",
        C.HEX.primary, sym, C.HEX.muted, C.HEX.primary, tostring(b.date or ""),
        C.HEX.muted, bHex, H.fmtNum(b.open, pDec),
        C.HEX.muted, bHex, H.fmtNum(b.high, pDec),
        C.HEX.muted, bHex, H.fmtNum(b.low, pDec),
        C.HEX.muted, bHex, H.fmtNum(b.close, pDec),
        C.HEX.muted, chgHex, H.fmtSigned(bChg, pDec), H.fmtSigned(bPct, 2, "%")
    ))
    if hasVarVol then
        cc._ohlcRight:SetText(format(
            "|cff%sVol|r |cff%s%s|r |cff%s(%.2fx MA20)|r |cff%s | |r |cff%sBar Turn|r |cff%s%sg|r",
            C.HEX.secondary, C.HEX.primary, H.fmtInt(bVol),
            rVolHex, rVol,
            C.HEX.muted,
            C.HEX.secondary, C.HEX.primary, H.fmtCompact(bTurn)
        ))
    else
        local unitLbl = (activeTf == "24H") and "/h" or "/d"
        cc._ohlcRight:SetText(format(
            "|cff%sEst.|r |cff%s%s%s|r |cff%s(flat avg)|r |cff%s | |r |cff%sEst. Turn|r |cff%s%sg|r",
            C.HEX.secondary, C.HEX.primary, H.fmtInt(bVol), unitLbl,
            C.HEX.muted, C.HEX.muted,
            C.HEX.secondary, C.HEX.primary, H.fmtCompact(bTurn)
        ))
    end
    local tbW = cc._plotInnerW or (cc._toolbar and cc._toolbar:GetWidth()) or 760
    if H.measureTextWidth(cc._ohlcLeft, 280) + H.measureTextWidth(cc._ohlcRight, 180) + 124 > tbW then
        cc._ohlcRight:Hide()
    else
        cc._ohlcRight:Show()
    end

    if cc._volPane._legend and not view._volCollapsed then
        cc._volPane._legend:SetText(format(
            "|cff%sVOLUME|r  |cff%s%s|r   |cff%sMA(20) %s|r",
            C.HEX.muted, C.HEX.primary, H.fmtInt(b.volume),
            C.HEX.amber, H.fmtInt(volMa)
        ))
    end

    local nFull = H.chartFullBars(snap)
    local rsiVal = (ch.rsi14 and ch.rsi14[i]) or 50.0
    local rsiZone, rsiZoneHex = H.rsiZoneInfo(rsiVal, b.close, i > 1 and pb.close or nil)
    if cc._rsiPane._legend then
        local rsiTag = (nFull < 15) and "RSI(14*)" or "RSI(14)"
        local rsiWarm = (nFull < 15) and format("   |cff%s(Warmup %d/15b)|r", C.HEX.muted, nFull) or ""
        cc._rsiPane._legend:SetText(format(
            "|cff%s%s|r  |cff%s%.2f|r   |cff%s30 / 70 Bands -|r |cff%s%s|r%s",
            C.HEX.muted, rsiTag, C.HEX.violet, rsiVal,
            C.HEX.muted, rsiZoneHex, rsiZone, rsiWarm
        ))
    end

    local mVal = (ch.macd and ch.macd[i]) or 0
    local sVal = (ch.macdSignal and ch.macdSignal[i]) or 0
    local hVal = (ch.macdHist and ch.macdHist[i]) or 0
    local hHex = hVal >= 0 and C.HEX.up or C.HEX.down
    local mAbs = max(abs(mVal), abs(sVal), abs(hVal))
    local mDec = (mAbs > 0 and mAbs < 0.01) and 4 or ((mAbs > 0 and mAbs < 0.10) and 3 or 2)
    local macdWarmed, barsHave, barsNeed, macdLastCross = H.macdWarmupInfo(snap)
    if cc._macdPane._legend then
        local macdTail = ""
        if not macdWarmed then
            macdTail = format("   |cff%s(Warmup %d/%db - not voting)|r", C.HEX.muted, barsHave, barsNeed)
        elseif macdLastCross then
            local lcHex = macdLastCross.isBull and C.HEX.up or C.HEX.down
            local agoStr = (macdLastCross.barsAgo == 0) and "NOW" or (tostring(macdLastCross.barsAgo) .. "b ago")
            macdTail = format("  |cff%s | |r |cff%s* %s Cross %s|r", C.HEX.muted, lcHex, macdLastCross.isBull and "Bull" or "Bear", agoStr)
        end
        cc._macdPane._legend:SetText(format(
            "|cff%sMACD(12,26,9)|r   |cff%sMACD %s|r   |cff%sSignal %s|r   |cff%sHist %s|r%s",
            C.HEX.muted,
            C.HEX.sky, H.fmtSigned(mVal, mDec),
            C.HEX.orange, H.fmtSigned(sVal, mDec),
            hHex, H.fmtSigned(hVal, mDec),
            macdTail
        ))
    end
end

function H.syncLowerCrosshair(view, idx, bar)
    local cc = view._chartCard
    local cp = cc and cc._candlePane
    local st = cp and cp._renderState
    if not st or not idx then return end
    local cx = st.barX(idx)
    local panes = cc._lowerPanes
    local lines = cc._syncCrossLines
    for p = 1, 3 do
        local ln = lines[p]
        local pn = panes[p]
        local isCollapsed = (p == 1 and view._volCollapsed) or (p == 2 and view._rsiCollapsed) or (p == 3 and view._macdCollapsed)
        if isCollapsed then
            if ln then ln:Hide() end
        elseif ln and pn then
            local ph = pn:GetHeight()
            H.Charts().SetLine(ln, pn, cx, 2, cx, max(4, ph - 14), 1, C.COL.crosshair)
        end
    end
    local xp = cc._xCrossPill
    if xp and bar then
        H.stylePill(xp, C.COL.bgCrossPill, C.COL.borderStrong, C.COL.textWhite, bar.date or "")
        local textW = H.measureTextWidth(xp._txt, 58)
        local pillW = max(70, textW + 12)
        local halfW = floor(pillW * 0.5) + 2
        local minX = (st.plotL or 8) + halfW
        local maxX = max(minX, (st.plotR or 40) - halfW)
        xp:ClearAllPoints()
        xp:SetPoint("CENTER", cc._xAxisStrip, "BOTTOMLEFT", H.clamp(cx, minX, maxX), 9)
        xp:SetSize(pillW, 14)
        xp:Show()
    end
    H.updateChartReadoutsForBar(view, idx)
end

function H.clearLowerCrosshair(view)
    local cc = view._chartCard
    if not cc then return end
    for p = 1, 3 do
        if cc._syncCrossLines[p] then cc._syncCrossLines[p]:Hide() end
    end
    if cc._xCrossPill then cc._xCrossPill:Hide() end
    local bars = view._snapshot and view._snapshot.chart and view._snapshot.chart.bars
    if bars and #bars > 0 then
        H.updateChartReadoutsForBar(view, #bars)
    end
end

function H.buildChartCard(view)
    local ch = H.Charts()
    local card = ch.CreateCard(view.frame, {
        bgColor = C.COL.bgCard,
        borderColor = C.COL.borderSubtle,
        cornerSize = 6,
    })

    local tb = CreateFrame("Frame", nil, card)
    local tbBg = tb:CreateTexture(nil, "BACKGROUND", nil, 1)
    tbBg:SetAllPoints(tb)
    H.setSolid(tbBg, C.COL.bgToolbar)
    local tbSep = tb:CreateTexture(nil, "ARTWORK", nil, 1)
    tbSep:SetPoint("BOTTOMLEFT", tb, "BOTTOMLEFT", 0, 0)
    tbSep:SetPoint("BOTTOMRIGHT", tb, "BOTTOMRIGHT", 0, 0)
    tbSep:SetHeight(1)
    H.setSolid(tbSep, C.COL.borderSubtle)
    card._toolbar = tb
    card._ohlcLeft = H.makeFS(tb, 10, "semibold", C.COL.textPrimary, "LEFT")
    card._ohlcLeft:SetPoint("LEFT", tb, "LEFT", 12, 0)

    local macdBtn = H.createPill(tb, 8.5, "semibold", true, 3)
    macdBtn:SetSize(42, 18)
    macdBtn:SetPoint("RIGHT", tb, "RIGHT", -10, 0)
    macdBtn._view = view
    macdBtn._kind = "macd"
    macdBtn._modeKey = "_userMacdMode"
    macdBtn._flagKey = "_macdCollapsed"
    H.stylePill(macdBtn, C.COL.accentSoft, C.COL.accentBorder, C.COL.textWhite, "MACD")
    macdBtn:SetScript("OnClick", H.onSubPaneToggleClick)
    macdBtn:SetScript("OnEnter", H.onSubPaneToggleEnter)
    macdBtn:SetScript("OnLeave", H.onSubPaneToggleLeave)
    card._macdToggleBtn = macdBtn

    local rsiBtn = H.createPill(tb, 8.5, "semibold", true, 3)
    rsiBtn:SetSize(34, 18)
    rsiBtn:SetPoint("RIGHT", macdBtn, "LEFT", -4, 0)
    rsiBtn._view = view
    rsiBtn._kind = "rsi"
    rsiBtn._modeKey = "_userRsiMode"
    rsiBtn._flagKey = "_rsiCollapsed"
    H.stylePill(rsiBtn, C.COL.accentSoft, C.COL.accentBorder, C.COL.textWhite, "RSI")
    rsiBtn:SetScript("OnClick", H.onSubPaneToggleClick)
    rsiBtn:SetScript("OnEnter", H.onSubPaneToggleEnter)
    rsiBtn:SetScript("OnLeave", H.onSubPaneToggleLeave)
    card._rsiToggleBtn = rsiBtn

    card._ohlcRight = H.makeFS(tb, 9.5, "regular", C.COL.textSecondary, "RIGHT")
    card._ohlcRight:SetPoint("RIGHT", rsiBtn, "LEFT", -8, 0)

    local candlePane = ch.CreateCandlestickPane(card, {
        onHover = function(idx, bar) H.syncLowerCrosshair(view, idx, bar) end,
        onLeave = function() H.clearLowerCrosshair(view) end,
    })
    local spotBanner = H.makeFS(card, 11, "semibold", C.COL.amber, "CENTER")
    spotBanner:SetPoint("CENTER", candlePane, "CENTER", -28, 0)
    spotBanner:SetText("Live Spot Only - No 24H/7D history")
    spotBanner:Hide()
    card._spotBannerFs = spotBanner

    local volPane = ch.CreateVolumePane(card)
    local volStrip = CreateFrame("Button", nil, card)
    volStrip._view = view
    volStrip:SetScript("OnEnter", H.onVolStripEnter)
    volStrip:SetScript("OnLeave", H.hideTooltip)
    local vsBg = volStrip:CreateTexture(nil, "BACKGROUND", nil, 1)
    vsBg:SetAllPoints(volStrip)
    H.setSolid(vsBg, C.COL.bgPaneBand)
    local vsFs = H.makeFS(volStrip, 8.5, "semibold", C.COL.textSecondary, "LEFT")
    vsFs:SetPoint("LEFT", volStrip, "LEFT", 10, 0)
    volStrip._txt = vsFs
    volStrip:Hide()
    card._volStrip = volStrip

    local rsiPane = ch.CreateOscillatorPane(card, { loBand = 30, hiBand = 70 })
    local rsiStrip = CreateFrame("Button", nil, card)
    rsiStrip._view = view
    rsiStrip._isStrip = true
    rsiStrip._kind = "rsi"
    rsiStrip._modeKey = "_userRsiMode"
    rsiStrip._flagKey = "_rsiCollapsed"
    rsiStrip:SetScript("OnClick", H.onSubPaneToggleClick)
    rsiStrip:SetScript("OnEnter", H.onSubPaneToggleEnter)
    rsiStrip:SetScript("OnLeave", H.onSubPaneToggleLeave)
    local rsBg = rsiStrip:CreateTexture(nil, "BACKGROUND", nil, 1)
    rsBg:SetAllPoints(rsiStrip)
    H.setSolid(rsBg, C.COL.bgPaneBand)
    rsiStrip._bg = rsBg
    local rsFs = H.makeFS(rsiStrip, 8.5, "semibold", C.COL.textSecondary, "LEFT")
    rsFs:SetPoint("LEFT", rsiStrip, "LEFT", 10, 0)
    rsiStrip._txt = rsFs
    rsiStrip:Hide()
    card._rsiStrip = rsiStrip

    local macdPane = ch.CreateMacdPane(card)
    local macdStrip = CreateFrame("Button", nil, card)
    macdStrip._view = view
    macdStrip._isStrip = true
    macdStrip._kind = "macd"
    macdStrip._modeKey = "_userMacdMode"
    macdStrip._flagKey = "_macdCollapsed"
    macdStrip:SetScript("OnClick", H.onSubPaneToggleClick)
    macdStrip:SetScript("OnEnter", H.onSubPaneToggleEnter)
    macdStrip:SetScript("OnLeave", H.onSubPaneToggleLeave)
    local msBg = macdStrip:CreateTexture(nil, "BACKGROUND", nil, 1)
    msBg:SetAllPoints(macdStrip)
    H.setSolid(msBg, C.COL.bgPaneBand)
    macdStrip._bg = msBg
    local msFs = H.makeFS(macdStrip, 8.5, "semibold", C.COL.textSecondary, "LEFT")
    msFs:SetPoint("LEFT", macdStrip, "LEFT", 10, 0)
    macdStrip._txt = msFs
    macdStrip:Hide()
    card._macdStrip = macdStrip

    card._candlePane = candlePane
    card._volPane = volPane
    card._rsiPane = rsiPane
    card._macdPane = macdPane
    card._lowerPanes = { volPane, rsiPane, macdPane }

    -- Sub-pane header bands + vertical gridlines + synchronized crosshair lines
    card._paneBands = {}
    card._lowerVGrids = {}
    card._syncCrossLines = {}
    for p = 1, 3 do
        local pn = card._lowerPanes[p]
        local band = pn:CreateTexture(nil, "BACKGROUND", nil, 0)
        band:SetPoint("TOPLEFT", pn, "TOPLEFT", 0, 0)
        band:SetPoint("TOPRIGHT", pn, "TOPRIGHT", 0, 0)
        band:SetHeight(15)
        H.setSolid(band, C.COL.bgPaneBand)
        card._paneBands[p] = band

        local vg = {}
        for g = 1, C.X_TICK_SLOTS do
            local tx = pn:CreateTexture(nil, "BACKGROUND", nil, 2)
            H.setSolid(tx, C.COL.gridV)
            tx:Hide()
            vg[g] = tx
        end
        card._lowerVGrids[p] = vg

        local ln = pn.CreateLine and pn:CreateLine(nil, "OVERLAY", nil, 5) or pn:CreateTexture(nil, "OVERLAY", nil, 5)
        if pn.CreateLine then ln._isLine = true end
        ln:Hide()
        card._syncCrossLines[p] = ln
    end

    card._paneDivs = {}
    for d = 1, 4 do
        local div = card:CreateTexture(nil, "OVERLAY", nil, 2)
        H.setSolid(div, C.COL.borderSubtle)
        card._paneDivs[d] = div
    end

    local xStrip = CreateFrame("Frame", nil, card)
    local xAxisBg = xStrip:CreateTexture(nil, "BACKGROUND", nil, 1)
    H.setSolid(xAxisBg, C.COL.bgAxis)
    xStrip._axisBg = xAxisBg
    local xAxisSep = xStrip:CreateTexture(nil, "ARTWORK", nil, 1)
    H.setSolid(xAxisSep, C.COL.borderStrong)
    xStrip._axisSep = xAxisSep
    xStrip._labels = {}
    for i = 1, C.X_TICK_SLOTS do
        local just = (i == 1) and "LEFT" or ((i == C.X_TICK_SLOTS) and "RIGHT" or "CENTER")
        local fs = H.makeFS(xStrip, 9, "regular", C.COL.textMuted, just)
        xStrip._labels[i] = fs
    end
    card._xAxisStrip = xStrip
    card._xCrossPill = H.createPill(xStrip, 8.5, "semibold", false, 3)
    card._xCrossPill:Hide()
    card._paneHeights = { 0, 0, 0 }

    view._chartCard = card
end

function H.onStatRowEnter(btn)
    if btn._hoverBg then btn._hoverBg:Show() end
    local view = btn._view
    local key = btn._statKey
    local tipDesc = key and C.STAT_TIPS[key]
    if not view or not tipDesc then return end
    local snap = view._snapshot
    local sec = snap and snap.security
    local s = snap and snap.summary
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end
    local valTxt = btn._v and btn._v.GetText and btn._v:GetText() or "--"
    local r1 = rows[1]
    r1[1] = "Current Value"
    r1[2] = tostring(valTxt):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    r1[3], r1[4], r1[5] = 0.94, 0.96, 0.98
    lines[#lines + 1] = r1

    local ahNet, cutPct, _, beMarkupPct = H.ahCutInfo(snap)
    local tipTitle = key
    if key == "Est. Daily Sold" and sec and s then
        local estSold = s.estDailySold or sec.estDailySold or s.volume or 0
        local listedQty = s.listedQty or sec.listedQty or 0
        local st = sec.sellThrough
        if st == nil and listedQty > 0 and estSold > 0 then
            st = estSold / listedQty
        end
        local stStr = (not st or st <= 0) and "--" or ((st > 10.0) and ">10x/d" or format("%.2fx/d", st))
        local r2 = rows[2]
        r2[1] = "Sell-Through (Dem/Sup)"
        r2[2] = stStr
        if st and st >= 1.4 then
            r2[3], r2[4], r2[5] = 0.22, 0.74, 0.97
        elseif st and st >= 1.0 then
            r2[3], r2[4], r2[5] = 0.00, 0.75, 0.53
        elseif st and st >= 0.3 then
            r2[3], r2[4], r2[5] = 0.96, 0.62, 0.04
        else
            r2[3], r2[4], r2[5] = 0.96, 0.27, 0.36
        end
        lines[#lines + 1] = r2
        local info = (sec.itemID and ns.GetSalesDisplayInfo)
            and ns.GetSalesDisplayInfo(sec.itemID, snap.econKey or (snap.meta and snap.meta.econKey)) or nil
        if info then
            local r3 = rows[3]
            r3[1] = "Source / Window"
            r3[2] = format("%s (%s)", tostring(info.shortScopeLabel or info.scopeLabel or "No data"), tostring(info.windowTag or "No data"))
            r3[3], r3[4], r3[5] = 0.72, 0.88, 0.98
            lines[#lines + 1] = r3
            if info.has24h and type(info.est24hSold) == "number" then
                local r4 = rows[4]
                r4[1] = "Last 24h Pace"
                r4[2] = format("%.1f/day", info.est24hSold)
                r4[3], r4[4], r4[5] = 0.50, 0.92, 0.80
                lines[#lines + 1] = r4
            end
        end
    elseif key == "5% Flip Breakeven" and sec and s then
        tipTitle = format("%d%% Flip Breakeven", cutPct)
        tipDesc = format("Minimum resale price (Ask #1 / %.2f) required to clear the %d%% Auction House cut without losing gold.", ahNet, cutPct)
        local rawAsk = s.rawMinAskPx or sec.rawMinAskPx or s.minAskPx or sec.minAskPx or sec.lastPrice or 0
        local beG = sec.flipBreakevenG or s.flipBreakevenG or (rawAsk / ahNet)
        local mkt7d = s.marketAvg7d or sec.marketAvg7d or 0
        if mkt7d > 0 and beG > 0 then
            local marginPct = ((mkt7d - beG) / beG) * 100.0
            local r2 = rows[2]
            r2[1] = "Margin to 7D Avg"
            r2[2] = format("%s (%s)", H.fmtSigned(marginPct, 1, "%"), marginPct >= 0 and "Profitable" or "Below BE")
            r2[3] = marginPct >= 0 and 0.00 or 0.96
            r2[4] = marginPct >= 0 and 0.75 or 0.62
            r2[5] = marginPct >= 0 and 0.53 or 0.04
            lines[#lines + 1] = r2
        end
        local betaVal = sec.beta65
        if betaVal == nil and s.beta65 ~= nil and type(sec.dailyReal) == "table" and #sec.dailyReal >= 14 then
            betaVal = s.beta65
        end
        if betaVal ~= nil then
            local r3 = rows[3]
            r3[1] = "Beta (vs AZX, 14D+)"
            r3[2] = format("%.2f", tonumber(betaVal) or 1.0)
            r3[3], r3[4], r3[5] = 0.77, 0.71, 0.99
            lines[#lines + 1] = r3
        end
    elseif key == "vs 7D Avg" then
        tipDesc = format("Current Ask #1 vs 7-day market average. Green = above 7D avg; Red = below 7D avg (flips need <= -%.2f%% vs 7D Avg, +%.2f%% markup, to beat the %d%% AH cut).", cutPct, beMarkupPct, cutPct)
    elseif key == "7D Daily Swing" and sec and s then
        local swingPct = H.resolveDailySwing(view, sec, s)
        local pDec = H.priceDecimals(sec.lastPrice)
        local goldSwing = (sec.lastPrice or 0) * (swingPct / 100.0)
        local r2 = rows[2]
        r2[1] = "Typical Day Move"
        r2[2] = format("+/-%s/d", H.fmtGold(goldSwing, pDec))
        r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
        lines[#lines + 1] = r2

        local spreadVal = sec.range7dSpreadPct or s.range7dSpreadPct
        local spreadLbl = "7D H/L Spread"
        if spreadVal == nil and s.range30Low and s.range30High and s.range30Low > 0 then
            spreadVal = ((s.range30High - s.range30Low) / s.range30Low) * 100.0
            spreadLbl = "30D H/L Spread"
        end
        if spreadVal ~= nil then
            local r3 = rows[3]
            r3[1] = spreadLbl
            r3[2] = format("%.1f%%", tonumber(spreadVal) or 0)
            r3[3], r3[4], r3[5] = 0.96, 0.62, 0.04
            lines[#lines + 1] = r3
        end
        if s.vol30d and s.vol30d > 0 then
            local r4 = rows[4]
            r4[1] = "Annualized Vol (365d)"
            r4[2] = format("%.1f%%", s.vol30d)
            r4[3], r4[4], r4[5] = 0.58, 0.64, 0.72
            lines[#lines + 1] = r4
        end
    end

    lines[#lines + 1] = tipDesc
    H.showTooltip(btn, tipTitle, lines)
end

function H.onStatRowLeave(btn)
    if btn._hoverBg then btn._hoverBg:Hide() end
    H.hideTooltip()
end

function H.onRangeEnter(btn)
    local view = btn._view
    local snap = view and view._snapshot
    local s = snap and snap.summary
    local sec = snap and snap.security
    if not s or not sec then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end
    local pDec = H.priceDecimals(sec.lastPrice, sec.dayChg)

    if btn._rangeKind == "day" then
        local dayPct = s.dayRangePct or 50
        local r1 = rows[1]
        r1[1] = "24H Low - High"
        r1[2] = format("%s - %s", H.fmtGold(s.dayLow, pDec), H.fmtGold(s.dayHigh, pDec))
        r1[3], r1[4], r1[5] = 1, 1, 1
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = "24H Open (White Tick)"
        r2[2] = H.fmtGold(s.open, pDec)
        r2[3], r2[4], r2[5] = 0.80, 0.84, 0.88
        lines[#lines + 1] = r2

        local r3 = rows[3]
        r3[1] = "Current Position"
        r3[2] = format("%.1f%% of 24H span", dayPct)
        r3[3], r3[4], r3[5] = dayPct >= 60 and 0.00 or (dayPct >= 35 and 0.96 or 0.96), dayPct >= 60 and 0.75 or (dayPct >= 35 and 0.62 or 0.27), dayPct >= 60 and 0.53 or (dayPct >= 35 and 0.04 or 0.36)
        lines[#lines + 1] = r3

        lines[#lines + 1] = "Position of current Ask #1 inside the rolling 24-hour low/high band. White tick marks the 24H open price."
        H.showTooltip(btn, "24H Price Range", lines)
    else
        local spanVal, spanUnit, spanWord = H.resolveRangeSpan(snap, 7)
        local mktAvg7d = s.marketAvg7d or sec.marketAvg7d or sec.lastPrice
        local r30Pct = s.range30Pct or 50
        local r1 = rows[1]
        r1[1] = format("%d%s Low - High", spanVal, spanUnit)
        r1[2] = format("%s - %s", H.fmtGold(s.range30Low, pDec), H.fmtGold(s.range30High, pDec))
        r1[3], r1[4], r1[5] = 1, 1, 1
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = "7D Avg (Amber Tick)"
        r2[2] = H.fmtGold(mktAvg7d, pDec)
        r2[3], r2[4], r2[5] = 0.96, 0.62, 0.04
        lines[#lines + 1] = r2

        local r3 = rows[3]
        r3[1] = "Current Position"
        r3[2] = format("%.1f%% of %d%s span", r30Pct, spanVal, spanUnit)
        r3[3], r3[4], r3[5] = r30Pct >= 60 and 0.00 or (r30Pct >= 35 and 0.96 or 0.96), r30Pct >= 60 and 0.75 or (r30Pct >= 35 and 0.62 or 0.27), r30Pct >= 60 and 0.53 or (r30Pct >= 35 and 0.04 or 0.36)
        lines[#lines + 1] = r3

        lines[#lines + 1] = format("Position of current Ask #1 inside the %d-%s historical range. Amber tick marks the 7D Market Avg.", spanVal, spanWord)
        H.showTooltip(btn, format("%d%s Historical Range", spanVal, spanUnit), lines)
    end
end

function H.onRoiEnter(btn)
    local view = btn._view
    local snap = view and view._snapshot
    local sum = snap and snap.summary
    local sec = snap and snap.security
    if not sum or not sec then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end
    local mode = btn._mode or "CRAFT"
    local pDec = H.priceDecimals(sec.lastPrice)
    local ahNet, cutPct, netPct = H.ahCutInfo(snap)
    local rawAsk = sum.rawMinAskPx or sec.rawMinAskPx or sum.minAskPx or sec.minAskPx or sec.lastPrice or 0

    if mode == "NPC_CAP" then
        local capG = sum.vendorCapG or sec.vendorCapG or 50.0
        local capNet = capG * ahNet
        local headPct = rawAsk > 0 and (((capNet - rawAsk) / rawAsk) * 100.0) or 0
        local r1 = rows[1]
        r1[1] = "NPC Vendor Cap"
        r1[2] = H.fmtGold(capG, 2)
        r1[3], r1[4], r1[5] = 0.22, 0.74, 0.97
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = format("Net AH Ceiling (%d%%)", netPct)
        r2[2] = format("%s (%s room)", H.fmtGold(capNet, 2), H.fmtSigned(headPct, 1, "%"))
        r2[3] = headPct > 15 and 0.00 or (headPct > 0 and 0.96 or 0.96)
        r2[4] = headPct > 15 and 0.75 or (headPct > 0 and 0.62 or 0.27)
        r2[5] = headPct > 15 and 0.53 or (headPct > 0 and 0.04 or 0.36)
        lines[#lines + 1] = r2

        lines[#lines + 1] = format("WoW: Forever caps this reagent at Mister Graphed for a fixed vendor price. AH prices above the %d%% net ceiling cannot sustainably clear.", netPct)
        H.showTooltip(btn, "NPC Price Cap (Mister Graphed)", lines)
        return
    elseif mode == "VENDOR_FLOOR" then
        local vSell = sum.vendorSellG or sec.vendorSellG or 0
        local ratioPct = rawAsk > 0 and ((vSell / rawAsk) * 100.0) or 0
        local r1 = rows[1]
        r1[1] = "NPC Vendor Sell"
        r1[2] = H.fmtGold(vSell, pDec)
        r1[3], r1[4], r1[5] = 0.00, 0.75, 0.53
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = "Floor Coverage"
        r2[2] = format("%.1f%% of current Ask #1", ratioPct)
        r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
        lines[#lines + 1] = r2

        lines[#lines + 1] = format("Guaranteed vendor liquidation floor (no AH deposit or %d%% cut risk). Closer to 100%% means minimal downside risk.", cutPct)
        H.showTooltip(btn, "NPC Vendor Floor", lines)
        return
    elseif mode == "ASK_WALL" then
        local wallPx = sum.askWallPx or sec.askWallPx or rawAsk
        local gapPct = rawAsk > 0 and (((wallPx - rawAsk) / rawAsk) * 100.0) or 0
        local r1 = rows[1]
        r1[1] = "Largest Ask Tier"
        r1[2] = H.fmtGold(wallPx, pDec)
        r1[3], r1[4], r1[5] = 0.22, 0.74, 0.97
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = "Distance Above Ask #1"
        r2[2] = H.fmtSigned(gapPct, 1, "%")
        r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
        lines[#lines + 1] = r2

        lines[#lines + 1] = "Raw reagent (no direct craft recipe). Highlights the heaviest live AH ask-book resistance tier above Ask #1."
        H.showTooltip(btn, "AH Ask Wall Resistance", lines)
        return
    elseif mode == "BREAKEVEN" then
        local beG = sec.flipBreakevenG or sum.flipBreakevenG or (rawAsk / ahNet)
        local r1 = rows[1]
        r1[1] = format("%d%% AH Cut Breakeven", cutPct)
        r1[2] = H.fmtGold(beG, pDec)
        r1[3], r1[4], r1[5] = 0.77, 0.71, 0.99
        lines[#lines + 1] = r1
        lines[#lines + 1] = format("Raw reagent without a live craft recipe or NPC cap. Shows minimum resale price needed to cover the %d%% Auction House fee.", cutPct)
        H.showTooltip(btn, format("%d%% Cut Breakeven", cutPct), lines)
        return
    end

    local roiPct = tonumber(sum.craftRoiPct) or 0
    local isCd = (sum.isCooldown == true) or (sum.craftIsCooldown == true) or (sec.isCooldown == true) or (sec.craftIsCooldown == true)
    local cdHrs = sec.craftCooldownHrs or sum.craftCooldownHrs or sum.craftCdHours or sec.craftCdHours
    local titleLbl = sec.craftDisplayLabel or sum.craftDisplayLabel or sum.craftLabel or "Craft Net ROI"

    local r1 = rows[1]
    r1[1] = "Net Profit"
    r1[2] = H.fmtSigned(sum.craftNetProfitG, 2, "g")
    r1[3], r1[4], r1[5] = 1, 1, 1
    lines[#lines + 1] = r1

    local r2 = rows[2]
    r2[1] = format("Net ROI (after %d%% AH cut)", cutPct)
    r2[2] = H.fmtSigned(roiPct, 1, "%")
    r2[3] = roiPct >= 5.0 and 0.00 or 0.96
    r2[4] = roiPct >= 5.0 and 0.75 or (roiPct >= 0 and 0.62 or 0.27)
    r2[5] = roiPct >= 5.0 and 0.53 or (roiPct >= 0 and 0.04 or 0.36)
    lines[#lines + 1] = r2

    if isCd then
        local r3 = rows[3]
        r3[1] = "Cooldown"
        r3[2] = cdHrs and format("%dh profession CD (capped output)", floor(tonumber(cdHrs) + 0.5)) or "Multi-day profession CD (capped output)"
        r3[3], r3[4], r3[5] = 0.96, 0.62, 0.04
        lines[#lines + 1] = r3
    end
    if roiPct >= 0 and roiPct < 5.0 then
        lines[#lines + 1] = "Thin margin (0-5%): relist deposit fees can erase net profit."
    end
    if sum.craftFormula and sum.craftFormula ~= "" then
        lines[#lines + 1] = tostring(sum.craftFormula)
    end
    H.showTooltip(btn, titleLbl, lines)
end

function H.buildSummaryCard(view)
    local ch = H.Charts()
    local card = ch.CreateCard(view.frame, {
        title = "Quote Summary & Key Statistics",
        subtitle = "",
        headerHeight = 28,
        titleSize = 11,
        subtitleSize = 9,
        bgColor = C.COL.bgCard,
        borderColor = C.COL.borderSubtle,
        cornerSize = 6,
    })
    if card.titleText and card.titleText.SetWordWrap then card.titleText:SetWordWrap(false) end
    if card.subtitleText then
        if card.subtitleText.SetWordWrap then card.subtitleText:SetWordWrap(false) end
        if card.subtitleText.SetJustifyH then card.subtitleText:SetJustifyH("RIGHT") end
    end

    local body = CreateFrame("Frame", nil, card)
    card._body = body
    card._colDiv1 = body:CreateTexture(nil, "ARTWORK", nil, 1)
    H.setSolid(card._colDiv1, C.COL.borderCol)
    card._colDiv2 = body:CreateTexture(nil, "ARTWORK", nil, 1)
    H.setSolid(card._colDiv2, C.COL.borderCol)

    local function makeStatRows(labels)
        local rows = {}
        for i = 1, #labels do
            local r = CreateFrame("Button", nil, body)
            r._view = view
            r._statKey = labels[i]
            r:SetScript("OnEnter", H.onStatRowEnter)
            r:SetScript("OnLeave", H.onStatRowLeave)
            local hBg = r:CreateTexture(nil, "BACKGROUND", nil, 1)
            hBg:SetAllPoints(r)
            H.setSolid(hBg, C.COL.bgHover, 0.55)
            hBg:Hide()
            r._hoverBg = hBg
            r._k = H.makeFS(r, 10, "regular", C.COL.textSecondary, "LEFT")
            r._k:SetPoint("LEFT", r, "LEFT", 0, 0)
            r._k:SetText(labels[i])
            r._v = H.makeFS(r, 10.5, "semibold", C.COL.textPrimary, "RIGHT")
            r._v:SetPoint("RIGHT", r, "RIGHT", 0, 0)
            if i < #labels then
                local sep = r:CreateTexture(nil, "ARTWORK", nil, 1)
                sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
                sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
                sep:SetHeight(1)
                H.setSolid(sep, C.COL.borderRow)
            end
            rows[i] = r
        end
        return rows
    end

    card._col1Rows = makeStatRows(C.STAT_LABELS_1)
    card._col2Rows = makeStatRows(C.STAT_LABELS_2)

    local function makeRangeBlock(titleText, refCol, rangeKind)
        local blk = CreateFrame("Button", nil, body)
        blk._view = view
        blk._rangeKind = rangeKind
        blk:SetScript("OnEnter", H.onRangeEnter)
        blk:SetScript("OnLeave", H.hideTooltip)
        blk._title = H.makeFS(blk, 10, "regular", C.COL.textSecondary, "LEFT")
        blk._title:SetText(titleText)
        blk._pctFs = H.makeFS(blk, 9.5, "semibold", C.COL.up, "RIGHT")
        blk._refFs = H.makeFS(blk, 9.5, "regular", refCol, "RIGHT")
        blk._refTick = blk:CreateTexture(nil, "ARTWORK", nil, 2)
        blk._refTick:SetSize(2, 9)
        H.setSolid(blk._refTick, refCol)
        blk._loFs = H.makeFS(blk, 9.5, "semibold", C.COL.textSecondary, "LEFT")
        blk._hiFs = H.makeFS(blk, 9.5, "semibold", C.COL.textSecondary, "RIGHT")
        blk._slider = ch.CreateRangeSlider(blk)
        local sep = blk:CreateTexture(nil, "ARTWORK", nil, 1)
        sep:SetPoint("BOTTOMLEFT", blk, "BOTTOMLEFT", 0, 0)
        sep:SetPoint("BOTTOMRIGHT", blk, "BOTTOMRIGHT", 0, 0)
        sep:SetHeight(1)
        H.setSolid(sep, C.COL.borderRow)
        return blk
    end

    card._dayRange = makeRangeBlock("24H Range", C.COL.openTick, "day")
    card._r30Range = makeRangeBlock("30D Range", C.COL.amber, "r30")

    local roiRow = CreateFrame("Button", nil, body)
    roiRow._view = view
    roiRow:SetScript("OnEnter", H.onRoiEnter)
    roiRow:SetScript("OnLeave", H.hideTooltip)
    roiRow._k = H.makeFS(roiRow, 10, "regular", C.COL.textSecondary, "LEFT")
    roiRow._k:SetPoint("LEFT", roiRow, "LEFT", 0, 0)
    roiRow._pill = H.createPill(roiRow, 10, "semibold", false, 4)
    roiRow._pill:SetPoint("RIGHT", roiRow, "RIGHT", 0, 0)
    card._roiRow = roiRow

    view._summaryCard = card
end

function H.onMoverTabClick(btn)
    local view = btn._view
    local key = btn._tabKey
    if not view or not key or view.moverTab == key then return end
    view.moverTab = key
    H.renderMovers(view)
end

function H.onMoverRowClick(btn, mouseBtn)
    local view = btn._view
    local row = btn._rowData
    if not view or not row then return end
    local openDeep = (mouseBtn == "RightButton") or (_G.IsShiftKeyDown and _G.IsShiftKeyDown())
    if openDeep then
        local cb = view.opts and view.opts.onOpenDeepDive
        if type(cb) == "function" then
            cb(row.sym or row.itemID, "view1", view._trendTfKey)
        end
        return
    end
    view.ticker = row.sym or row.itemID
    view._dirty = true
    view:Render()
    local onSel = view.opts and view.opts.onSelectTicker
    if type(onSel) == "function" then
        onSel(view.ticker)
    end
end

function H.onMoverRowDoubleClick(btn)
    local view = btn._view
    local row = btn._rowData
    if not view or not row then return end
    local cb = view.opts and view.opts.onOpenDeepDive
    if type(cb) == "function" then
        cb(row.sym or row.itemID, "view1", view._trendTfKey)
    end
end

function H.onMoverRowEnter(btn)
    local row = btn._rowData
    local view = btn._view
    if btn._hoverBg then btn._hoverBg:Show() end
    if not row or not view then return end
    local chgPct = (row.chgPct ~= nil) and row.chgPct or (row.dayPct or 0)
    local pDec = H.priceDecimals(row.lastPrice, row.dayChg)
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    local r1 = rows[1]
    r1[1] = "Sector"
    r1[2] = tostring(row.sectorFull or row.sector or "")
    r1[3], r1[4], r1[5] = 0.85, 0.88, 0.94
    lines[#lines + 1] = r1

    local r2 = rows[2]
    r2[1] = "Last Price"
    r2[2] = H.fmtGold(row.lastPrice, pDec)
    r2[3], r2[4], r2[5] = 1, 1, 1
    lines[#lines + 1] = r2

    local r3 = rows[3]
    r3[1] = "1D Change"
    r3[2] = H.fmtSigned(chgPct, 2, "%")
    r3[3] = chgPct >= 0 and 0 or 0.96
    r3[4] = chgPct >= 0 and 0.75 or 0.27
    r3[5] = chgPct >= 0 and 0.53 or 0.36
    lines[#lines + 1] = r3

    local r4 = rows[4]
    r4[1] = "24H Turnover"
    r4[2] = H.fmtCompact(row.turnoverG) .. "g"
    r4[3], r4[4], r4[5] = 0.94, 0.96, 0.98
    lines[#lines + 1] = r4

    lines[#lines + 1] = format("Sparkline tracks %s trend; pill shows 1D change.", tostring(row.sparkSource or "24H"))
    lines[#lines + 1] = "Left-click: Focus chart | Right-click / Shift-click / Double-click: Deep Dive"
    H.showTooltip(btn, format("%s - %s", row.sym, row.name), lines)
end

function H.onMoverRowLeave(btn)
    if btn._hoverBg then btn._hoverBg:Hide() end
    H.hideTooltip()
end

function H.buildMoversCard(view)
    local ch = H.Charts()
    local card = ch.CreateCard(view.frame, {
        title = "Market Movers",
        subtitle = "",
        headerHeight = 28,
        titleSize = 11,
        bgColor = C.COL.bgCard,
        borderColor = C.COL.borderSubtle,
        cornerSize = 6,
    })

    local tabTrack = H.createPill(card.header, 9, "regular", false, 4)
    H.stylePill(tabTrack, C.COL.bgInput, C.COL.borderSubtle, C.COL.textMuted, "")
    card._tabTrack = tabTrack
    card._tabBtns = {}
    for i = 1, #C.MOVER_TABS do
        local spec = C.MOVER_TABS[i]
        local b = H.createPill(tabTrack, 9.5, "semibold", true, 3)
        b._view = view
        b._tabKey = spec.key
        b._label = spec.label
        b:SetScript("OnClick", H.onMoverTabClick)
        card._tabBtns[i] = b
    end

    local colHdr = CreateFrame("Frame", nil, card)
    local colBg = colHdr:CreateTexture(nil, "BACKGROUND", nil, 1)
    colBg:SetAllPoints(colHdr)
    H.setSolid(colBg, C.COL.bgToolbar)
    local colSep = colHdr:CreateTexture(nil, "ARTWORK", nil, 1)
    colSep:SetPoint("BOTTOMLEFT", colHdr, "BOTTOMLEFT", 0, 0)
    colSep:SetPoint("BOTTOMRIGHT", colHdr, "BOTTOMRIGHT", 0, 0)
    colSep:SetHeight(1)
    H.setSolid(colSep, C.COL.borderSubtle)
    colHdr._cSym = H.makeFS(colHdr, 8.5, "semibold", C.COL.textMuted, "LEFT")
    colHdr._cSym:SetText("SYMBOL")
    colHdr._cSpark = H.makeFS(colHdr, 8.5, "semibold", C.COL.textMuted, "CENTER")
    colHdr._cSpark:SetText("24H")
    colHdr._cPx = H.makeFS(colHdr, 8.5, "semibold", C.COL.textMuted, "RIGHT")
    colHdr._cPx:SetText("LAST / VOL")
    colHdr._cChg = H.makeFS(colHdr, 8.5, "semibold", C.COL.textMuted, "RIGHT")
    colHdr._cChg:SetText("1D CHG")
    card._colHdr = colHdr

    card._rows = {}
    for i = 1, 6 do
        local r = CreateFrame("Button", nil, card)
        r._view = view
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        r:SetScript("OnClick", H.onMoverRowClick)
        r:SetScript("OnDoubleClick", H.onMoverRowDoubleClick)
        r:SetScript("OnEnter", H.onMoverRowEnter)
        r:SetScript("OnLeave", H.onMoverRowLeave)

        local selBg = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        selBg:SetAllPoints(r)
        selBg:Hide()
        r._selBg = selBg

        local hovBg = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        hovBg:SetAllPoints(r)
        H.setSolid(hovBg, C.COL.bgHover)
        hovBg:Hide()
        r._hoverBg = hovBg

        local selBar = r:CreateTexture(nil, "ARTWORK", nil, 2)
        selBar:SetPoint("TOPLEFT", r, "TOPLEFT", 1, -4)
        selBar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 1, 4)
        selBar:SetWidth(2.5)
        H.setSolid(selBar, C.COL.accentBright)
        selBar:Hide()
        r._selBar = selBar

        if i < 6 then
            local sep = r:CreateTexture(nil, "ARTWORK", nil, 1)
            sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 1, 0)
            sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -1, 0)
            sep:SetHeight(1)
            H.setSolid(sep, C.COL.borderSubtle, 0.72)
        end

        r._symFs = H.makeFS(r, 10, "semibold", C.COL.textPrimary, "LEFT")
        r._nameFs = H.makeFS(r, 8.5, "regular", C.COL.textMuted, "LEFT")
        r._spark = ch.CreateSparkline(r)
        r._priceFs = H.makeFS(r, 10, "semibold", C.COL.textPrimary, "RIGHT")
        r._volFs = H.makeFS(r, 8.5, "regular", C.COL.textMuted, "RIGHT")
        r._chgPill = H.createPill(r, 9.5, "semibold", false, 4)

        card._rows[i] = r
    end

    view._moversCard = card
end

function H.onSectorEnter(btn)
    local view = btn._view
    local sec = btn._secData
    if not view or not sec then return end
    view.hoveredSector = sec.name
    if btn._bg then
        H.setSolid(btn._bg, C.COL.bgSelected)
        btn._bg:Show()
    end
    H.renderMovers(view)

    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end
    local up = (sec.pct or 0) >= 0

    local r1 = rows[1]
    r1[1] = "1D Gold-Weighted"
    r1[2] = H.fmtSigned(sec.pct, 2, "%")
    r1[3] = up and 0.00 or 0.96
    r1[4] = up and 0.75 or 0.27
    r1[5] = up and 0.53 or 0.36
    lines[#lines + 1] = r1

    local r2 = rows[2]
    r2[1] = "Tracked Items"
    r2[2] = H.fmtInt(sec.count or 0)
    r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
    lines[#lines + 1] = r2

    local r3 = rows[3]
    r3[1] = "24H Gold Turnover"
    r3[2] = H.fmtCompact(sec.turnover or sec.curCap or 0) .. "g"
    r3[3], r3[4], r3[5] = 0.96, 0.62, 0.04
    lines[#lines + 1] = r3

    lines[#lines + 1] = (view.pinnedSector == sec.name)
        and "Click to clear Market Movers sector filter"
        or ("Click to filter Market Movers by " .. tostring(sec.name))
    H.showTooltip(btn, tostring(sec.fullName or sec.name), lines)
end

function H.onSectorLeave(btn)
    local view = btn._view
    local sec = btn._secData
    H.hideTooltip()
    if not view then return end
    view.hoveredSector = nil
    if btn._bg then
        if sec and view.pinnedSector == sec.name then
            H.setSolid(btn._bg, C.COL.bgSelected)
            btn._bg:Show()
        else
            btn._bg:Hide()
        end
    end
    H.renderMovers(view)
end

function H.onSectorClick(btn)
    local view = btn._view
    local sec = btn._secData
    if not view or not sec then return end
    if view.pinnedSector == sec.name then
        view.pinnedSector = nil
    else
        view.pinnedSector = sec.name
    end
    H.renderIndices(view)
    H.renderSectors(view)
    H.renderMovers(view)
end

function H.buildSectorCard(view)
    local ch = H.Charts()
    local card = ch.CreateCard(view.frame, {
        title = "Sector Performance",
        subtitle = "1D Gold-Weighted",
        headerHeight = 26,
        titleSize = 11,
        subtitleSize = 9.5,
        bgColor = C.COL.bgCard,
        borderColor = C.COL.borderSubtle,
        cornerSize = 6,
    })
    if card.titleText and card.titleText.SetWordWrap then card.titleText:SetWordWrap(false) end
    if card.subtitleText then
        if card.subtitleText.SetWordWrap then card.subtitleText:SetWordWrap(false) end
        if card.subtitleText.SetJustifyH then card.subtitleText:SetJustifyH("RIGHT") end
        card.subtitleText:SetWidth(120)
    end

    card._rows = {}
    for i = 1, 8 do
        local r = CreateFrame("Button", nil, card)
        r._view = view
        r:SetScript("OnEnter", H.onSectorEnter)
        r:SetScript("OnLeave", H.onSectorLeave)
        r:SetScript("OnClick", H.onSectorClick)

        local bg = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        bg:SetAllPoints(r)
        bg:Hide()
        r._bg = bg

        r._nameFs = H.makeFS(r, 9, "regular", C.COL.textPrimary, "LEFT")
        local track = CreateFrame("Frame", nil, r)
        local tBg = track:CreateTexture(nil, "BACKGROUND", nil, 1)
        tBg:SetAllPoints(track)
        H.setSolid(tBg, C.COL.bgTrack)
        local qL = track:CreateTexture(nil, "ARTWORK", nil, 1)
        H.setSolid(qL, C.COL.gridQ)
        local qR = track:CreateTexture(nil, "ARTWORK", nil, 1)
        H.setSolid(qR, C.COL.gridQ)
        local zLine = track:CreateTexture(nil, "ARTWORK", nil, 2)
        H.setSolid(zLine, C.COL.zeroLine)
        local bar = track:CreateTexture(nil, "OVERLAY", nil, 1)
        track._qL = qL
        track._qR = qR
        track._zero = zLine
        track._bar = bar
        r._track = track

        r._valFs = H.makeFS(r, 9, "semibold", C.COL.up, "RIGHT")
        card._rows[i] = r
    end

    local scaleRow = CreateFrame("Frame", nil, card)
    scaleRow._ticks = {}
    local aligns = { "LEFT", "CENTER", "CENTER", "CENTER", "RIGHT" }
    for i = 1, 5 do
        local col = (i == 3) and C.COL.textSecondary or C.COL.textMuted
        local wt = (i == 3) and "semibold" or "regular"
        scaleRow._ticks[i] = H.makeFS(scaleRow, 8.5, wt, col, aligns[i])
    end
    card._scaleRow = scaleRow

    view._sectorCard = card
end

function H.onBreadthHeaderEnter(btn)
    local view = btn._view
    local b = view and view._snapshot and view._snapshot.breadth
    if not b then return end
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    local adv = b.adv or b.advCount or 0
    local unch = b.unch or b.flatCount or 0
    local dec = b.dec or b.decCount or 0
    local totalTracked = b.totalTracked or (adv + unch + dec)
    local adRatio = b.adRatio or (adv / max(1, dec))

    local r1 = rows[1]
    r1[1] = "Whole-Realm A/D"
    r1[2] = format("%.2f (%s Adv / %s Flat / %s Dec)", adRatio, H.fmtInt(adv), H.fmtInt(unch), H.fmtInt(dec))
    r1[3] = adRatio >= 1.0 and 0.00 or 0.96
    r1[4] = adRatio >= 1.0 and 0.75 or 0.27
    r1[5] = adRatio >= 1.0 and 0.53 or 0.36
    lines[#lines + 1] = r1

    if b.coreTotal and b.coreTotal > 0 then
        local cFlat = b.coreFlat or max(0, (b.coreTotal or 0) - (b.coreAdv or 0) - (b.coreDec or 0))
        local r2 = rows[2]
        r2[1] = format("Core %d Flagships", b.coreTotal)
        r2[2] = format("%d Adv / %d Flat / %d Dec", b.coreAdv or 0, cFlat, b.coreDec or 0)
        r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
        lines[#lines + 1] = r2
    end

    lines[#lines + 1] = format("Tracks all %s real Auction House items. Whole-realm breadth can diverge from Core 35 when raid staples rally while long-tail items drift.", H.fmtInt(totalTracked))
    H.showTooltip(btn, "Realm Market Breadth", lines)
end

function H.onBreadthMiniEnter(btn)
    local view = btn._view
    local b = view and view._snapshot and view._snapshot.breadth
    if not b then return end
    local idx = btn._miniIdx
    local lines = view._pillTipLines
    local rows = view._pillTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    if idx == 1 then
        local tot = b.coreTotal or 35
        local cAdv = b.coreAdv or 0
        local cDec = b.coreDec or 0
        local cFlat = b.coreFlat or max(0, tot - cAdv - cDec)
        local r1 = rows[1]
        r1[1] = "Advancing (> +0.5%)"
        r1[2] = H.fmtInt(cAdv)
        r1[3], r1[4], r1[5] = 0.00, 0.75, 0.53
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = "Flat (-0.5% to +0.5%)"
        r2[2] = H.fmtInt(cFlat)
        r2[3], r2[4], r2[5] = 0.58, 0.64, 0.72
        lines[#lines + 1] = r2

        local r3 = rows[3]
        r3[1] = "Declining (< -0.5%)"
        r3[2] = H.fmtInt(cDec)
        r3[3], r3[4], r3[5] = 0.96, 0.27, 0.36
        lines[#lines + 1] = r3

        lines[#lines + 1] = format("1D breadth across the %d core blue-chip staples vs the whole-realm A/D ratio in the header.", tot)
        H.showTooltip(btn, format("Core %d Flagship A/D", tot), lines)
    elseif idx == 2 then
        local winD = b.windowDays or 7
        local hiCnt = b.newHighCount or b.highs30d or 0
        local loCnt = b.newLowCount or b.lows30d or 0
        local r1 = rows[1]
        r1[1] = format("At %dD High", winD)
        r1[2] = H.fmtInt(hiCnt)
        r1[3], r1[4], r1[5] = 0.00, 0.75, 0.53
        lines[#lines + 1] = r1

        local r2 = rows[2]
        r2[1] = format("At %dD Low", winD)
        r2[2] = H.fmtInt(loCnt)
        r2[3], r2[4], r2[5] = 0.96, 0.27, 0.36
        lines[#lines + 1] = r2

        lines[#lines + 1] = format("Count of tracked realm items trading at their %d-day high or low ask price.", winD)
        H.showTooltip(btn, format("%dD New Highs / Lows", winD), lines)
    elseif idx == 3 then
        local pctAbv = b.pctAboveSma20 or 0
        local r1 = rows[1]
        r1[1] = "Ask #1 > 7D Avg"
        r1[2] = format("%.1f%%", pctAbv)
        r1[3] = pctAbv >= 45 and 0.00 or (pctAbv >= 32 and 0.96 or 0.96)
        r1[4] = pctAbv >= 45 and 0.75 or (pctAbv >= 32 and 0.62 or 0.27)
        r1[5] = pctAbv >= 45 and 0.53 or (pctAbv >= 32 and 0.04 or 0.36)
        lines[#lines + 1] = r1

        if b.aboveSma20 then
            local r2 = rows[2]
            r2[1] = "Items Above Avg"
            r2[2] = H.fmtInt(b.aboveSma20)
            r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
            lines[#lines + 1] = r2
        end

        lines[#lines + 1] = "Share of tracked items whose cheapest live Ask #1 sits above its 7-day average (32-45% is typical neutral ask-floor breadth)."
        H.showTooltip(btn, "Items Above 7D Market Avg", lines)
    else
        local turn24 = b.azxTurnover24h or (type(b.turnover) == "table" and b.turnover.total24h) or 0
        local r1 = rows[1]
        r1[1] = "Realm 24H Turnover"
        r1[2] = H.fmtCompact(turn24) .. "g"
        r1[3], r1[4], r1[5] = 0.96, 0.62, 0.04
        lines[#lines + 1] = r1

        if b.coreTurnover24h and b.coreTurnover24h > 0 then
            local r2 = rows[2]
            r2[1] = "Core 35 Turnover"
            r2[2] = H.fmtCompact(b.coreTurnover24h) .. "g"
            r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
            lines[#lines + 1] = r2
        end

        lines[#lines + 1] = "Estimated 24-hour realm gold turnover (Est. Daily Sold x Price), capped at 25Kg/item to exclude gold-transfer outliers."
        H.showTooltip(btn, "24H Realm Gold Turnover", lines)
    end
end

function H.buildBreadthCard(view)
    local ch = H.Charts()
    local card = ch.CreateCard(view.frame, {
        title = "Realm Breadth",
        subtitle = "",
        headerHeight = 26,
        titleSize = 11,
        subtitleSize = 9.5,
        bgColor = C.COL.bgCard,
        borderColor = C.COL.borderSubtle,
        cornerSize = 6,
    })
    if card.titleText and card.titleText.SetWordWrap then card.titleText:SetWordWrap(false) end
    if card.subtitleText then
        if card.subtitleText.SetWordWrap then card.subtitleText:SetWordWrap(false) end
        if card.subtitleText.SetJustifyH then card.subtitleText:SetJustifyH("RIGHT") end
        card.subtitleText:SetWidth(180)
    end

    local hdrHit = CreateFrame("Button", nil, card.header)
    hdrHit:SetAllPoints(card.header)
    hdrHit._view = view
    hdrHit:SetScript("OnEnter", H.onBreadthHeaderEnter)
    hdrHit:SetScript("OnLeave", H.hideTooltip)

    local body = CreateFrame("Frame", nil, card)
    card._body = body

    card._advFs = H.makeFS(body, 9.5, "semibold", C.COL.up, "LEFT")
    card._unchFs = H.makeFS(body, 9, "semibold", C.COL.textMuted, "CENTER")
    card._decFs = H.makeFS(body, 9.5, "semibold", C.COL.down, "RIGHT")

    local bar = CreateFrame("Frame", nil, body)
    local bBg = bar:CreateTexture(nil, "BACKGROUND", nil, 1)
    bBg:SetAllPoints(bar)
    H.setSolid(bBg, C.COL.bgBreadthBar)
    bar._segAdv = bar:CreateTexture(nil, "ARTWORK", nil, 1)
    H.setSolid(bar._segAdv, C.COL.up)
    bar._segUnch = bar:CreateTexture(nil, "ARTWORK", nil, 1)
    H.setSolid(bar._segUnch, C.COL.slateBar)
    bar._segDec = bar:CreateTexture(nil, "ARTWORK", nil, 1)
    H.setSolid(bar._segDec, C.COL.down)
    card._bar = bar

    card._minis = {}
    local miniKeys = { "CORE A/D", "7D HI / LO", "> 7D AVG", "24H TURNOVER" }
    for i = 1, 4 do
        local m = CreateFrame("Button", nil, body)
        m._view = view
        m._miniIdx = i
        m:SetScript("OnEnter", H.onBreadthMiniEnter)
        m:SetScript("OnLeave", H.hideTooltip)
        local mBg = m:CreateTexture(nil, "BACKGROUND", nil, 1)
        mBg:SetAllPoints(m)
        H.setSolid(mBg, C.COL.bgMiniBox)
        H.createBoxBorders(m, C.COL.borderMini, "BORDER")
        m._k = H.makeFS(m, 7.5, "semibold", C.COL.textMuted, "LEFT")
        m._k:SetPoint("TOPLEFT", m, "TOPLEFT", 6, -4)
        m._k:SetText(miniKeys[i])
        m._v = H.makeFS(m, 10, "semibold", C.COL.textPrimary, "LEFT")
        m._v:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 6, 4)
        card._minis[i] = m
    end

    view._breadthCard = card
end

function H.eventMatchesSec(ev, sec)
    if type(ev) ~= "table" or type(sec) ~= "table" then return nil end
    local sym = sec.sym
    if sym and type(ev.tickers) == "table" then
        for j = 1, #ev.tickers do
            if ev.tickers[j] == sym then return "DIRECT" end
        end
    end
    local secName = sec.sector
    if secName then
        if type(ev.sectorList) == "table" then
            for j = 1, #ev.sectorList do
                if ev.sectorList[j] == secName then return "SECTOR" end
            end
        elseif type(ev.newsBrief) == "table" and type(ev.newsBrief.sectors) == "string" then
            if ev.newsBrief.sectors:find(secName, 1, true) then return "SECTOR" end
        end
    end
    return nil
end

function H.onCalendarClick(btn, mouseBtn)
    local view = btn._view
    local ev = btn._evData
    if not view or not ev or type(ev.tickers) ~= "table" or not ev.tickers[1] then return end
    local target = ev.tickers[1]
    local openDeep = (mouseBtn == "RightButton") or (_G.IsShiftKeyDown and _G.IsShiftKeyDown())
    if openDeep then
        local cb = view.opts and view.opts.onOpenDeepDive
        if type(cb) == "function" then
            cb(target, "view1", view._trendTfKey)
        end
        return
    end
    if view.ticker == target then return end
    view.ticker = target
    view._dirty = true
    view:Render()
    local onSel = view.opts and view.opts.onSelectTicker
    if type(onSel) == "function" then
        onSel(view.ticker)
    end
end

function H.onCalendarEnter(btn)
    if btn._hoverBg then btn._hoverBg:Show() end
    local ev = btn._evData
    local view = btn._view
    if not ev or not view then return end
    local lines = view._calTipLines
    local rows = view._calTipRows
    for i = #lines, 1, -1 do lines[i] = nil end

    local nb = type(ev.newsBrief) == "table" and ev.newsBrief or nil
    local title = (nb and nb.headline and nb.headline ~= "") and nb.headline or (ev.title or "Economic Event")
    local statusTxt = ev.isLive and "LIVE NOW" or (ev.countdown or "")

    local r1 = rows[1]
    r1[1] = H.formatCalendarDay(ev, view._snapshot)
    r1[2] = tostring(statusTxt)
    r1[3] = ev.isLive and 0.00 or 0.22
    r1[4] = ev.isLive and 0.75 or 0.74
    r1[5] = ev.isLive and 0.53 or 0.97
    lines[#lines + 1] = r1

    if btn._matchKind and view._snapshot and view._snapshot.security then
        local sec = view._snapshot.security
        local isPrimary = btn._isPrimaryMatch == true
        local r4 = rows[4]
        r4[1] = isPrimary and "Primary Catalyst" or "Secondary Match"
        r4[2] = format("%s (%s)", tostring(sec.sym or ""), btn._matchKind == "DIRECT" and "Direct ticker" or tostring(sec.sector or "Sector"))
        if isPrimary then
            r4[3], r4[4], r4[5] = 0.96, 0.62, 0.04
        else
            r4[3], r4[4], r4[5] = 0.65, 0.55, 0.98
        end
        lines[#lines + 1] = r4
    end

    if nb and nb.whyItMoves and nb.whyItMoves ~= "" then
        lines[#lines + 1] = tostring(nb.whyItMoves)
    elseif ev.note and ev.note ~= "" then
        lines[#lines + 1] = tostring(ev.note)
    end

    if nb and nb.sectors then
        local secStr = type(nb.sectors) == "table" and tconcat(nb.sectors, ", ") or tostring(nb.sectors)
        if secStr ~= "" then
            local r2 = rows[2]
            r2[1] = "Key Sectors"
            r2[2] = secStr
            r2[3], r2[4], r2[5] = 0.94, 0.96, 0.98
            lines[#lines + 1] = r2
        end
    end

    if type(ev.tickers) == "table" and #ev.tickers > 0 then
        local r3 = rows[3]
        r3[1] = "Watchlist"
        r3[2] = tconcat(ev.tickers, ", ")
        r3[3], r3[4], r3[5] = 0.96, 0.62, 0.04
        lines[#lines + 1] = r3
    end

    if nb and nb.foreverAlert and nb.foreverAlert ~= "" then
        lines[#lines + 1] = format("|cff%sWoW: Forever:|r %s", C.HEX.sky, tostring(nb.foreverAlert))
    end

    if type(ev.tickers) == "table" and ev.tickers[1] then
        lines[#lines + 1] = format("Click: Focus chart on %s | Right-click / Shift-click: Deep Dive", tostring(ev.tickers[1]))
    end

    H.showTooltip(btn, title, lines)
end

function H.onCalendarLeave(btn)
    if btn._hoverBg then btn._hoverBg:Hide() end
    H.hideTooltip()
end

function H.buildCalendarCard(view)
    local ch = H.Charts()
    local card = ch.CreateCard(view.frame, {
        title = "Forever Economic Calendar",
        subtitle = "EU Server Time",
        headerHeight = 26,
        titleSize = 11,
        subtitleSize = 9.5,
        bgColor = C.COL.bgCard,
        borderColor = C.COL.borderSubtle,
        cornerSize = 6,
    })
    if card.titleText and card.titleText.SetWordWrap then card.titleText:SetWordWrap(false) end
    if card.subtitleText then
        if card.subtitleText.SetWordWrap then card.subtitleText:SetWordWrap(false) end
        if card.subtitleText.SetJustifyH then card.subtitleText:SetJustifyH("RIGHT") end
        card.subtitleText:SetWidth(120)
    end

    card._rows = {}
    for i = 1, 4 do
        local r = CreateFrame("Button", nil, card)
        r._view = view
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        r:SetScript("OnClick", H.onCalendarClick)
        r:SetScript("OnEnter", H.onCalendarEnter)
        r:SetScript("OnLeave", H.onCalendarLeave)

        local nextBg = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        nextBg:SetAllPoints(r)
        H.setSolid(nextBg, C.COL.bgNextRow)
        nextBg:Hide()
        r._nextBg = nextBg

        local hovBg = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        hovBg:SetAllPoints(r)
        H.setSolid(hovBg, C.COL.bgHover)
        hovBg:Hide()
        r._hoverBg = hovBg

        local nextBar = r:CreateTexture(nil, "ARTWORK", nil, 2)
        nextBar:SetPoint("TOPLEFT", r, "TOPLEFT", 1, -4)
        nextBar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 1, 4)
        nextBar:SetWidth(2.5)
        H.setSolid(nextBar, C.COL.sky)
        nextBar:Hide()
        r._nextBar = nextBar

        local matchBorders = H.createBoxBorders(r, C.COL.amber, "OVERLAY")
        for mb = 1, 4 do matchBorders[mb]:Hide() end
        r._matchBorders = matchBorders

        if i < 4 then
            local sep = r:CreateTexture(nil, "ARTWORK", nil, 1)
            sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 1, 0)
            sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -1, 0)
            sep:SetHeight(1)
            H.setSolid(sep, C.COL.borderSubtle, 0.72)
        end

        r._dayFs = H.makeFS(r, 9.5, "semibold", C.COL.textPrimary, "LEFT")
        r._nextPill = H.createPill(r, 7.5, "semibold", false, 3)
        H.stylePill(r._nextPill, C.COL.nextSoft, C.COL.nextBorder, C.COL.sky, "NEXT")
        r._nextPill:SetSize(30, 12)
        r._nextPill:Hide()
        r._cdFs = H.makeFS(r, 8.5, "semibold", C.COL.accentMid, "LEFT")

        r._titleFs = H.makeFS(r, 10, "semibold", C.COL.textPrimary, "LEFT")
        r._noteFs = H.makeFS(r, 8.5, "regular", C.COL.textMuted, "LEFT")

        r._bars = {}
        local barHeights = { 4, 7, 10 }
        for b = 1, 3 do
            local bt = r:CreateTexture(nil, "ARTWORK", nil, 2)
            bt:SetSize(3.5, barHeights[b])
            r._bars[b] = bt
        end
        r._impFs = H.makeFS(r, 8, "semibold", C.COL.down, "RIGHT")

        card._rows[i] = r
    end

    view._calendarCard = card
end

---------------------------------------------------------------------------------------------------
-- 3. Responsive Pixel-Exact Layout Engine (Explicit SetSize on Every Child for Live + Dump Parity)
---------------------------------------------------------------------------------------------------
function H.layoutIndices(view, innerW, padX, padTop, indicesH, gap)
    local cardW = floor((innerW - 4 * gap) / 5)
    local extra = innerW - (cardW * 5 + 4 * gap)
    local tightIdx = (indicesH <= 58)
    local topY = tightIdx and 5 or 9
    local botY = tightIdx and 5 or 8
    local x = padX
    for i = 1, 5 do
        local cw = cardW + (i <= extra and 1 or 0)
        local card = view._idxCards[i]
        card._cardW = cw
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -padTop)
        card:SetSize(cw, indicesH)

        local sparkW = H.clamp(floor(cw * 0.30), 66, 86)
        local sparkH = max(20, indicesH - (tightIdx and 22 or 26))
        local infoW = max(84, cw - sparkW - 22)

        card._symFs:ClearAllPoints()
        card._symFs:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -topY)
        card._nameFs:ClearAllPoints()
        card._nameFs:SetPoint("LEFT", card._symFs, "RIGHT", 4, -1)
        card._nameFs:SetWidth(max(60, cw - 120))
        H.applyFont(card._priceFs, tightIdx and 13 or 15.5, "semibold", "LEFT")
        card._priceFs:ClearAllPoints()
        card._priceFs:SetPoint("LEFT", card, "LEFT", 10, -1)
        card._priceFs:SetWidth(infoW)
        card._deltaFs:ClearAllPoints()
        card._deltaFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, botY)
        card._deltaFs:SetWidth(infoW)

        card._tag30Fs:ClearAllPoints()
        card._tag30Fs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -9, -topY)
        if card._regimePill then
            card._regimePill:ClearAllPoints()
            card._regimePill:SetPoint("TOPRIGHT", card, "TOPRIGHT", -9, -(topY - 1))
        end
        card._spark:ClearAllPoints()
        card._spark:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -9, tightIdx and 4 or 6)
        card._spark:SetSize(sparkW, sparkH)

        x = x + cw + gap
    end
end

function H.layoutHero(view, x, yTop, w, h)
    local card = view._heroCard
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -yTop)
    card:SetSize(w, h)

    local ddW = 78
    local nTf = #card._tfBtns
    local tfBtnW = w < 860 and 27 or 30
    local tfTrackW = tfBtnW * nTf + (nTf + 1) * 2
    local barsTagW = w >= 880 and 130 or 0
    local rightTopW = ddW + 6 + tfTrackW + (barsTagW > 0 and (barsTagW + 6) or 0)

    card._deepDiveBtn:ClearAllPoints()
    card._deepDiveBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -8)
    card._deepDiveBtn:SetSize(ddW, 22)

    card._tfTrack:ClearAllPoints()
    card._tfTrack:SetPoint("RIGHT", card._deepDiveBtn, "LEFT", -6, 0)
    card._tfTrack:SetSize(tfTrackW, 22)
    for i = 1, nTf do
        local b = card._tfBtns[i]
        b:ClearAllPoints()
        b:SetPoint("LEFT", card._tfTrack, "LEFT", 2 + (i - 1) * (tfBtnW + 2), 0)
        b:SetSize(tfBtnW, 18)
    end

    if barsTagW > 0 then
        card._barsTag:ClearAllPoints()
        card._barsTag:SetPoint("RIGHT", card._tfTrack, "LEFT", -6, 0)
        card._barsTag:SetSize(barsTagW, 22)
        card._barsTag:Show()
    else
        card._barsTag:Hide()
    end

    card._tickerPill:ClearAllPoints()
    card._tickerPill:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -8)
    card._tickerPill:SetSize(56, 20)

    card._nameFs:ClearAllPoints()
    card._nameFs:SetPoint("LEFT", card._tickerPill, "RIGHT", 7, 0)

    card._metaFs:ClearAllPoints()
    card._metaFs:SetPoint("LEFT", card._nameFs, "RIGHT", 8, 0)
    card._metaMaxRight = w - rightTopW - 22

    card._priceValFs:ClearAllPoints()
    card._priceValFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 9)
    card._deltaFs:ClearAllPoints()
    card._deltaFs:SetPoint("BOTTOMLEFT", card._priceValFs, "BOTTOMRIGHT", 8, 2)
    card._pctPill:ClearAllPoints()
    card._pctPill:SetPoint("LEFT", card._deltaFs, "RIGHT", 4, 0)
    card._pctPill:SetSize(46, 18)
    if card._deltaHit then
        card._deltaHit:ClearAllPoints()
        card._deltaHit:SetPoint("TOPLEFT", card._deltaFs, "TOPLEFT", -2, 4)
        card._deltaHit:SetPoint("BOTTOMRIGHT", card._pctPill, "BOTTOMRIGHT", 2, -2)
    end
    card._subFs:ClearAllPoints()
    card._subFs:SetPoint("LEFT", card._pctPill, "RIGHT", 5, 0)

    card._heroW = w
    H.layoutHeroIndChips(view)
end

function H.layoutHeroIndChips(view)
    local card = view._heroCard
    if not card or not card._heroW then return end
    local rightX = 10
    for i = #card._indChips, 1, -1 do
        local chip = card._indChips[i]
        local tw = H.measureTextWidth(chip._txt, 54)
        local cw = tw + 15
        chip:ClearAllPoints()
        chip:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -rightX, 8)
        chip:SetSize(cw, 19)
        rightX = rightX + cw + 3
    end
    local pxW = H.measureTextWidth(card._priceValFs, 56)
    local dlW = H.measureTextWidth(card._deltaFs, 32)
    local pctW = card._pctPill:GetWidth()
    if pctW < 34 then pctW = 46 end
    local subLeft = 12 + pxW + 8 + dlW + 4 + pctW + 5
    local subAvail = card._heroW - rightX - subLeft - 4
    local minSub = view._wideShort and 165 or 80
    if subAvail >= minSub then
        card._subFs:SetWidth(subAvail)
        card._subFs:Show()
    else
        card._subFs:Hide()
    end
end

function H.layoutChart(view, x, yTop, w, h)
    local card = view._chartCard
    card._chartLayoutX = x
    card._chartLayoutY = yTop
    card._chartLayoutW = w
    card._chartLayoutH = h
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -yTop)
    card:SetSize(w, h)

    local tbH = 29
    local xAxisH = 18
    local innerW = max(120, w - 2)
    local stageH = max(80, h - tbH - xAxisH - 2)

    card._toolbar:ClearAllPoints()
    card._toolbar:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    card._toolbar:SetSize(innerW, tbH)

    local volCollapsed = (view._volCollapsed == true)
    local rsiCollapsed = (view._rsiCollapsed == true)
    local macdCollapsed = (view._macdCollapsed == true)
    local minPriceH = min(110, stageH)
    local subBudget = max(0, stageH - minPriceH)
    local collapsedH = (volCollapsed and 18 or 0) + (rsiCollapsed and 18 or 0) + (macdCollapsed and 18 or 0)
    local availH = max(60, stageH - collapsedH)
    local hVol = volCollapsed and 18 or H.clamp(floor(availH * 0.16), 34, 62)
    local hRsi = rsiCollapsed and 18 or H.clamp(floor(availH * 0.21), 46, 86)
    local hMacd = macdCollapsed and 18 or H.clamp(floor(availH * 0.22), 48, 92)
    local expSub = (volCollapsed and 0 or hVol) + (rsiCollapsed and 0 or hRsi) + (macdCollapsed and 0 or hMacd)
    local maxExpSub = min(floor(availH * 0.48), max(0, subBudget - collapsedH))
    if expSub > maxExpSub and expSub > 0 then
        local sc = maxExpSub / expSub
        if not volCollapsed then hVol = max(24, floor(hVol * sc)) end
        if not rsiCollapsed then hRsi = max(36, floor(hRsi * sc)) end
        if not macdCollapsed then hMacd = max(38, floor(hMacd * sc)) end
    end
    -- Budget sub-pane floors strictly inside max(0, stageH - minPriceH) by auto-collapsing lowest-priority panes
    if (hVol + hRsi + hMacd) > subBudget then
        if not macdCollapsed then
            macdCollapsed = true
            hMacd = 18
        end
        if (hVol + hRsi + hMacd) > subBudget and not rsiCollapsed then
            rsiCollapsed = true
            hRsi = 18
        end
        if (hVol + hRsi + hMacd) > subBudget and not volCollapsed then
            volCollapsed = true
            hVol = 18
        end
        local totSub = hVol + hRsi + hMacd
        if totSub > subBudget and totSub > 0 then
            local sc2 = subBudget / totSub
            hVol = floor(hVol * sc2)
            hRsi = floor(hRsi * sc2)
            hMacd = floor(hMacd * sc2)
        end
    end
    local hPrice = max(0, stageH - hVol - hRsi - hMacd)

    local curY = 1 + tbH
    card._candlePane:ClearAllPoints()
    card._candlePane:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    card._candlePane:SetSize(innerW, hPrice)
    curY = curY + hPrice

    card._paneDivs[1]:ClearAllPoints()
    card._paneDivs[1]:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    card._paneDivs[1]:SetSize(innerW, 1)

    card._volPane:ClearAllPoints()
    card._volPane:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    card._volPane:SetSize(innerW, hVol)
    if card._volStrip then
        card._volStrip:ClearAllPoints()
        card._volStrip:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
        card._volStrip:SetSize(innerW, hVol)
        if volCollapsed then
            card._volPane:Hide()
            card._volStrip:Show()
        else
            card._volStrip:Hide()
            card._volPane:Show()
        end
    end
    curY = curY + hVol

    card._paneDivs[2]:ClearAllPoints()
    card._paneDivs[2]:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    card._paneDivs[2]:SetSize(innerW, 1)

    card._rsiPane:ClearAllPoints()
    card._rsiPane:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    card._rsiPane:SetSize(innerW, hRsi)
    if card._rsiStrip then
        card._rsiStrip:ClearAllPoints()
        card._rsiStrip:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
        card._rsiStrip:SetSize(innerW, hRsi)
        if rsiCollapsed then
            card._rsiPane:Hide()
            card._rsiStrip:Show()
        else
            card._rsiStrip:Hide()
            card._rsiPane:Show()
        end
    end
    curY = curY + hRsi

    card._paneDivs[3]:ClearAllPoints()
    card._paneDivs[3]:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    card._paneDivs[3]:SetSize(innerW, 1)

    card._macdPane:ClearAllPoints()
    card._macdPane:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    card._macdPane:SetSize(innerW, hMacd)
    if card._macdStrip then
        card._macdStrip:ClearAllPoints()
        card._macdStrip:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
        card._macdStrip:SetSize(innerW, hMacd)
        if macdCollapsed then
            card._macdPane:Hide()
            card._macdStrip:Show()
        else
            card._macdStrip:Hide()
            card._macdPane:Show()
        end
    end
    curY = curY + hMacd

    local spotOff = (view._isSpotOnly == true)
    if card._rsiToggleBtn then
        local rOff = spotOff or rsiCollapsed
        H.stylePill(card._rsiToggleBtn,
            rOff and C.COL.bgChipOff or C.COL.accentSoft,
            rOff and C.COL.borderChipOff or C.COL.accentBorder,
            rOff and C.COL.textMuted or C.COL.textWhite)
        if card._rsiToggleBtn.SetAlpha then card._rsiToggleBtn:SetAlpha(spotOff and 0.45 or 1.0) end
        if spotOff then
            if card._rsiToggleBtn.Disable then card._rsiToggleBtn:Disable() end
        else
            if card._rsiToggleBtn.Enable then card._rsiToggleBtn:Enable() end
        end
    end
    if card._macdToggleBtn then
        local mOff = spotOff or macdCollapsed
        H.stylePill(card._macdToggleBtn,
            mOff and C.COL.bgChipOff or C.COL.accentSoft,
            mOff and C.COL.borderChipOff or C.COL.accentBorder,
            mOff and C.COL.textMuted or C.COL.textWhite)
        if card._macdToggleBtn.SetAlpha then card._macdToggleBtn:SetAlpha(spotOff and 0.45 or 1.0) end
        if spotOff then
            if card._macdToggleBtn.Disable then card._macdToggleBtn:Disable() end
        else
            if card._macdToggleBtn.Enable then card._macdToggleBtn:Enable() end
        end
    end

    card._paneDivs[4]:ClearAllPoints()
    card._paneDivs[4]:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    card._paneDivs[4]:SetSize(innerW, 1)

    local xs = card._xAxisStrip
    xs:ClearAllPoints()
    xs:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -curY)
    xs:SetSize(innerW, xAxisH)

    local plotR = max(60, innerW - C.AXIS_W)
    xs._axisBg:ClearAllPoints()
    xs._axisBg:SetPoint("TOPLEFT", xs, "TOPLEFT", plotR, 0)
    xs._axisBg:SetSize(C.AXIS_W, xAxisH)
    xs._axisSep:ClearAllPoints()
    xs._axisSep:SetPoint("TOPLEFT", xs, "TOPLEFT", plotR, 0)
    xs._axisSep:SetSize(1, xAxisH)

    card._plotInnerW = innerW
    card._paneHeights[1] = hVol
    card._paneHeights[2] = hRsi
    card._paneHeights[3] = hMacd
end

function H.placeRangeBlock(body, blk, c3X, yOff, col3W, rngH, boundW, sliderW)
    blk:ClearAllPoints()
    blk:SetPoint("TOPLEFT", body, "TOPLEFT", c3X, -yOff)
    blk:SetSize(col3W, rngH)
    blk._title:ClearAllPoints()
    blk._title:SetPoint("TOPLEFT", blk, "TOPLEFT", 0, -4)
    blk._pctFs:ClearAllPoints()
    blk._pctFs:SetPoint("TOPRIGHT", blk, "TOPRIGHT", 0, -4)
    blk._refFs:ClearAllPoints()
    blk._refFs:SetPoint("RIGHT", blk._pctFs, "LEFT", -6, 0)
    blk._refTick:ClearAllPoints()
    blk._refTick:SetPoint("RIGHT", blk._refFs, "LEFT", -4, 0)
    local trackY = max(11, floor(rngH * 0.36))
    blk._loFs:ClearAllPoints()
    blk._loFs:SetPoint("BOTTOMLEFT", blk, "BOTTOMLEFT", 0, trackY - 3)
    blk._loFs:SetSize(boundW, 14)
    blk._hiFs:ClearAllPoints()
    blk._hiFs:SetPoint("BOTTOMRIGHT", blk, "BOTTOMRIGHT", 0, trackY - 3)
    blk._hiFs:SetSize(boundW, 14)
    blk._slider:ClearAllPoints()
    blk._slider:SetPoint("BOTTOMLEFT", blk, "BOTTOMLEFT", boundW + 4, trackY - 3)
    blk._slider:SetSize(sliderW, 14)
end

function H.layoutSummary(view, x, yTop, w, h)
    local card = view._summaryCard
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -yTop)
    card:SetSize(w, h)

    local isVert = (w < 540)
    card._isVertical = isVert

    local body = card._body
    if isVert then
        local padX, padY = 10, 5
        local bw = max(160, w - padX * 2)
        local bh = max(200, h - 28 - padY * 2)
        body:ClearAllPoints()
        body:SetPoint("TOPLEFT", card, "TOPLEFT", padX, -(28 + padY))
        body:SetSize(bw, bh)

        card._colDiv2:Hide()
        if card.subtitleText then card.subtitleText:Hide() end

        local rngH = H.clamp(floor(bh * 0.13), 40, 48)
        local roiH = 26
        local statH = max(120, bh - rngH * 2 - roiH - 6)
        local rowH = max(14, floor(statH / 10))
        for i = 1, 5 do
            local r1 = card._col1Rows[i]
            r1:ClearAllPoints()
            r1:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -((i - 1) * rowH))
            r1:SetSize(bw, rowH)
            local r2 = card._col2Rows[i]
            r2:ClearAllPoints()
            r2:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -((4 + i) * rowH))
            r2:SetSize(bw, rowH)
        end

        card._colDiv1:ClearAllPoints()
        card._colDiv1:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(5 * rowH))
        card._colDiv1:SetSize(bw, 1)
        card._colDiv1:Show()

        local rngY = 10 * rowH + 4
        local boundW = 42
        local sliderW = max(50, bw - boundW * 2 - 8)
        H.placeRangeBlock(body, card._dayRange, 0, rngY, bw, rngH, boundW, sliderW)
        H.placeRangeBlock(body, card._r30Range, 0, rngY + rngH, bw, rngH, boundW, sliderW)

        card._roiRow:ClearAllPoints()
        card._roiRow:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(rngY + rngH * 2))
        card._roiRow:SetSize(bw, roiH)
        return
    end

    local padX, padY = 14, 6
    local bw = max(200, w - padX * 2)
    local bh = max(80, h - 28 - padY * 2)
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", card, "TOPLEFT", padX, -(28 + padY))
    body:SetSize(bw, bh)

    local colGap = bw < 780 and 18 or 28
    local col1W = floor((bw - colGap * 2) * 0.305)
    local col2W = col1W
    local col3W = max(120, bw - col1W - col2W - colGap * 2)

    local c2X = col1W + colGap
    local c3X = c2X + col2W + colGap
    card._colDiv1:ClearAllPoints()
    card._colDiv1:SetPoint("TOPLEFT", body, "TOPLEFT", col1W + floor(colGap * 0.5), -2)
    card._colDiv1:SetSize(1, bh - 4)
    card._colDiv1:Show()
    card._colDiv2:ClearAllPoints()
    card._colDiv2:SetPoint("TOPLEFT", body, "TOPLEFT", c2X + col2W + floor(colGap * 0.5), -2)
    card._colDiv2:SetSize(1, bh - 4)
    card._colDiv2:Show()
    if card.subtitleText then card.subtitleText:Show() end

    local rowH = floor(bh / 5)
    for i = 1, 5 do
        local r1 = card._col1Rows[i]
        r1:ClearAllPoints()
        r1:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -((i - 1) * rowH))
        r1:SetSize(col1W, rowH)
        local r2 = card._col2Rows[i]
        r2:ClearAllPoints()
        r2:SetPoint("TOPLEFT", body, "TOPLEFT", c2X, -((i - 1) * rowH))
        r2:SetSize(col2W, rowH)
    end

    local rngH = floor(bh * 0.37)
    local roiH = max(24, bh - rngH * 2)
    local boundW = 48
    local sliderW = max(60, col3W - boundW * 2 - 8)
    if card.subtitleText then
        card.subtitleText:SetWidth(max(200, floor(w * 0.52)))
    end

    H.placeRangeBlock(body, card._dayRange, c3X, 0, col3W, rngH, boundW, sliderW)
    H.placeRangeBlock(body, card._r30Range, c3X, rngH, col3W, rngH, boundW, sliderW)

    card._roiRow:ClearAllPoints()
    card._roiRow:SetPoint("TOPLEFT", body, "TOPLEFT", c3X, -(rngH * 2))
    card._roiRow:SetSize(col3W, roiH)
end

function H.layoutMovers(view, x, yTop, w, h)
    local card = view._moversCard
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -yTop)
    card:SetSize(w, h)

    local tabWidths = C.MOVER_TAB_WIDTHS
    local trackW = tabWidths[1] + tabWidths[2] + tabWidths[3] + 8
    card._tabTrack:ClearAllPoints()
    card._tabTrack:SetPoint("RIGHT", card.header, "RIGHT", -8, 0)
    card._tabTrack:SetSize(trackW, 20)
    local tx = 2
    for i = 1, 3 do
        local b = card._tabBtns[i]
        b:ClearAllPoints()
        b:SetPoint("LEFT", card._tabTrack, "LEFT", tx, 0)
        b:SetSize(tabWidths[i], 16)
        tx = tx + tabWidths[i] + 2
    end

    local innerW = max(200, w - 2)
    local hdrH = 20
    local colHdr = card._colHdr
    colHdr:ClearAllPoints()
    colHdr:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -29)
    colHdr:SetSize(innerW, hdrH)

    local padX = 11
    local chgW = 64
    local sparkW = 50
    local pxW = H.clamp(floor(innerW * 0.22), 68, 92)
    local symW = max(72, innerW - padX * 2 - chgW - sparkW - pxW - 14)
    local xSym = padX
    local xSpark = xSym + symW + 4
    local xPxRight = xSpark + sparkW + 4 + pxW
    local xChgRight = innerW - padX

    colHdr._cSym:ClearAllPoints(); colHdr._cSym:SetPoint("LEFT", colHdr, "LEFT", xSym, 0)
    colHdr._cSpark:ClearAllPoints(); colHdr._cSpark:SetPoint("CENTER", colHdr, "LEFT", xSpark + sparkW * 0.5, 0)
    colHdr._cPx:ClearAllPoints(); colHdr._cPx:SetPoint("RIGHT", colHdr, "LEFT", xPxRight, 0)
    colHdr._cChg:ClearAllPoints(); colHdr._cChg:SetPoint("RIGHT", colHdr, "LEFT", xChgRight, 0)

    local listTop = 29 + hdrH
    local listH = max(120, h - listTop - 1)
    local rowH = floor(listH / 6)
    local oneLine = (rowH < 25)
    for i = 1, 6 do
        local r = card._rows[i]
        local rh = (i == 6) and (listH - rowH * 5) or rowH
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -(listTop + (i - 1) * rowH))
        r:SetSize(innerW, rh)

        r._symFs:ClearAllPoints()
        r._priceFs:ClearAllPoints()
        if oneLine then
            r._symFs:SetPoint("LEFT", r, "LEFT", xSym, 0)
            r._symFs:SetWidth(symW)
            r._nameFs:Hide()
            r._priceFs:SetPoint("RIGHT", r, "LEFT", xPxRight, 0)
            r._priceFs:SetWidth(pxW)
            r._volFs:Hide()
        else
            local yRowPad = max(2, floor(rh * 0.08))
            r._symFs:SetPoint("TOPLEFT", r, "TOPLEFT", xSym, -yRowPad)
            r._symFs:SetWidth(symW)
            r._nameFs:ClearAllPoints()
            r._nameFs:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", xSym, yRowPad)
            r._nameFs:SetWidth(symW)
            r._nameFs:Show()
            r._priceFs:SetPoint("TOPRIGHT", r, "TOPLEFT", xPxRight, -yRowPad)
            r._priceFs:SetWidth(pxW)
            r._volFs:ClearAllPoints()
            r._volFs:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT", xPxRight, yRowPad)
            r._volFs:SetWidth(pxW)
            r._volFs:Show()
        end

        r._spark:ClearAllPoints()
        r._spark:SetPoint("LEFT", r, "LEFT", xSpark, 0)
        r._spark:SetSize(sparkW, min(20, max(12, rh - 8)))

        r._chgPill:ClearAllPoints()
        r._chgPill:SetPoint("RIGHT", r, "LEFT", xChgRight, 0)
        r._chgPill:SetSize(chgW, oneLine and 16 or 20)
    end
    card._chgW = chgW
end

function H.layoutSectors(view, x, yTop, w, h)
    local card = view._sectorCard
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -yTop)
    card:SetSize(w, h)

    local padX = 11
    local bodyTop = 27
    local scaleH = 12
    local padBot = 3
    local bodyH = max(80, h - bodyTop - scaleH - padBot)
    local innerW = max(180, w - padX * 2)
    local valW = 48
    local nameW = H.clamp(floor(innerW * 0.43), 118, 152)
    local trackW = max(56, innerW - nameW - valW - 12)
    local trackX = nameW + 6
    local rowH = max(10, floor(bodyH / 8))
    local tight = rowH <= 13
    local fontSz = tight and 8.5 or 9
    local trackH = tight and 6 or 7
    card._barH = tight and 4 or 5

    for i = 1, 8 do
        local r = card._rows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", card, "TOPLEFT", padX, -(bodyTop + (i - 1) * rowH))
        r:SetSize(innerW, rowH)

        H.applyFont(r._nameFs, fontSz, "regular", "LEFT")
        r._nameFs:ClearAllPoints()
        r._nameFs:SetPoint("LEFT", r, "LEFT", 2, 0)
        r._nameFs:SetWidth(nameW - 2)

        local tr = r._track
        tr:ClearAllPoints()
        tr:SetPoint("LEFT", r, "LEFT", trackX, 0)
        tr:SetSize(trackW, trackH)
        tr._qL:ClearAllPoints(); tr._qL:SetPoint("LEFT", tr, "LEFT", floor(trackW * 0.25), 0); tr._qL:SetSize(1, trackH)
        tr._qR:ClearAllPoints(); tr._qR:SetPoint("LEFT", tr, "LEFT", floor(trackW * 0.75), 0); tr._qR:SetSize(1, trackH)
        tr._zero:ClearAllPoints(); tr._zero:SetPoint("LEFT", tr, "LEFT", floor(trackW * 0.50), 0); tr._zero:SetSize(1, trackH)

        H.applyFont(r._valFs, fontSz, "semibold", "RIGHT")
        r._valFs:ClearAllPoints()
        r._valFs:SetPoint("RIGHT", r, "RIGHT", -2, 0)
        r._valFs:SetWidth(valW)
    end

    local sr = card._scaleRow
    sr:ClearAllPoints()
    sr:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", padX, padBot)
    sr:SetSize(innerW, scaleH)
    local fracs = C.SEC_SCALE_FRACS
    local pts = C.SEC_SCALE_PTS
    local showMid = trackW >= 170
    for i = 1, 5 do
        local tk = sr._ticks[i]
        tk:ClearAllPoints()
        tk:SetPoint(pts[i], sr, "LEFT", trackX + floor(trackW * fracs[i] + 0.5), 0)
        if (i == 2 or i == 4) and not showMid then
            tk:Hide()
        else
            tk:Show()
        end
    end
    card._trackW = trackW
    card._showMidTicks = showMid
end

function H.layoutBreadth(view, x, yTop, w, h)
    local card = view._breadthCard
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -yTop)
    card:SetSize(w, h)
    if card.subtitleText then
        card.subtitleText:SetWidth(max(140, w - 124))
    end

    local body = card._body
    local tight = h < 88
    local padX = 11
    local padTop = tight and 27 or 30
    local padBot = tight and 4 or 6
    local bw = max(180, w - padX * 2)
    local bh = max(48, h - padTop - padBot)
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", card, "TOPLEFT", padX, -padTop)
    body:SetSize(bw, bh)

    card._advFs:ClearAllPoints(); card._advFs:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    card._unchFs:ClearAllPoints(); card._unchFs:SetPoint("TOP", body, "TOP", 0, 0)
    card._decFs:ClearAllPoints(); card._decFs:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)

    local barY = tight and 13 or 15
    local barH = tight and 6 or 8
    card._barH = barH
    card._bar:ClearAllPoints()
    card._bar:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -barY)
    card._bar:SetSize(bw, barH)

    local mGap = 5
    local mW = floor((bw - mGap * 3) / 4)
    local mH = max(25, bh - (barY + barH + 3))
    local mPadY = mH <= 28 and 3 or 4
    local mx = 0
    for i = 1, 4 do
        local cw = (i == 4) and (bw - mx) or mW
        local m = card._minis[i]
        m:ClearAllPoints()
        m:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", mx, 0)
        m:SetSize(cw, mH)
        m._k:ClearAllPoints()
        m._k:SetPoint("TOPLEFT", m, "TOPLEFT", 5, -mPadY)
        m._v:ClearAllPoints()
        m._v:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 5, mPadY)
        mx = mx + cw + mGap
    end
    card._barW = bw
end

function H.layoutCalendar(view, x, yTop, w, h)
    local card = view._calendarCard
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -yTop)
    card:SetSize(w, h)

    local innerW = max(180, w - 2)
    local listTop = 27
    local listH = max(88, h - listTop - 1)
    local rowH = floor(listH / 4)
    local padX = 11
    local timeW = H.clamp(floor(innerW * 0.32), 104, 120)
    local impW = 36
    local evX = padX + timeW + 6
    local evW = max(60, innerW - evX - impW - padX - 6)

    local oneLine = (rowH < 25)
    for i = 1, 4 do
        local r = card._rows[i]
        local rh = (i == 4) and (listH - rowH * 3) or rowH
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -(listTop + (i - 1) * rowH))
        r:SetSize(innerW, rh)

        local rightEdge = innerW - padX
        r._dayFs:ClearAllPoints()
        r._nextPill:ClearAllPoints()
        r._titleFs:ClearAllPoints()
        r._impFs:ClearAllPoints()
        if oneLine then
            r._dayFs:SetPoint("LEFT", r, "LEFT", padX, 0)
            r._nextPill:SetPoint("LEFT", r._dayFs, "RIGHT", 4, 0)
            r._cdFs:Hide()
            r._titleFs:SetPoint("LEFT", r, "LEFT", evX, 0)
            r._titleFs:SetWidth(evW)
            r._noteFs:Hide()
            for b = 1, 3 do r._bars[b]:Hide() end
            r._impFs:SetPoint("RIGHT", r, "RIGHT", -padX, 0)
            r._impFs:SetWidth(impW)
        else
            local yPad = max(4, floor(rh * 0.11))
            local barOffY = yPad + 11
            r._dayFs:SetPoint("TOPLEFT", r, "TOPLEFT", padX, -yPad)
            r._nextPill:SetPoint("LEFT", r._dayFs, "RIGHT", 4, 0)
            r._cdFs:ClearAllPoints()
            r._cdFs:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", padX, yPad)
            r._cdFs:SetWidth(timeW)
            r._cdFs:Show()

            r._titleFs:SetPoint("TOPLEFT", r, "TOPLEFT", evX, -yPad)
            r._titleFs:SetWidth(evW)
            r._noteFs:ClearAllPoints()
            r._noteFs:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", evX, yPad)
            r._noteFs:SetWidth(evW)
            r._noteFs:Show()

            for b = 1, 3 do
                local bt = r._bars[b]
                bt:ClearAllPoints()
                bt:SetPoint("BOTTOMRIGHT", r, "TOPRIGHT", -(padX + (3 - b) * 5.5), -barOffY)
                bt:Show()
            end
            r._impFs:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -padX, yPad)
            r._impFs:SetWidth(impW)
        end
        if rightEdge < 0 then r._impFs:Hide() end
    end
end

function H.layoutAll(view, w, h)
    local W = max(640, floor(tonumber(w) or view.frame:GetWidth() or 1280))
    local Hgt = max(480, floor(tonumber(h) or view.frame:GetHeight() or 820))
    view._lastW = W
    view._lastH = Hgt
    view._laidOut = true

    local wideShort = (W >= 1120 and (Hgt < 680 or (W / Hgt) >= 1.78))
    view._wideShort = wideShort

    if wideShort then
        local padX = 10
        local padTop = 6
        local padBot = 6
        local gap = 7
        local colGap = 8
        local innerW = W - padX * 2
        local innerH = Hgt - padTop - padBot
        local indicesH = Hgt < 620 and 54 or 60
        H.layoutIndices(view, innerW, padX, padTop, indicesH, gap)

        local mainY = padTop + indicesH + gap
        local mainH = max(320, innerH - indicesH - gap)
        local netW = innerW - colGap * 2
        local rightW = H.clamp(floor(netW * 0.275), 300, 380)
        local midW = H.clamp(floor(netW * 0.215), 240, 290)
        local leftW = max(360, netW - midW - rightW)
        local midX = padX + leftW + colGap
        local rightX = midX + midW + colGap

        local heroH = Hgt < 620 and 58 or 64
        local chartH = max(220, mainH - heroH - gap)
        H.layoutHero(view, padX, mainY, leftW, heroH)
        H.layoutChart(view, padX, mainY + heroH + gap, leftW, chartH)
        H.layoutSummary(view, midX, mainY, midW, mainH)

        local railNet = max(300, mainH - gap * 3)
        local moversH = floor(railNet * 0.340)
        local sectorH = floor(railNet * 0.275)
        local breadthH = floor(railNet * 0.145)
        local calH = railNet - moversH - sectorH - breadthH
        if calH < 96 then
            local deficit = 96 - calH
            moversH = max(120, moversH - deficit)
            calH = max(88, railNet - moversH - sectorH - breadthH)
        end

        local ry = mainY
        H.layoutMovers(view, rightX, ry, rightW, moversH)
        ry = ry + moversH + gap
        H.layoutSectors(view, rightX, ry, rightW, sectorH)
        ry = ry + sectorH + gap
        H.layoutBreadth(view, rightX, ry, rightW, breadthH)
        ry = ry + breadthH + gap
        H.layoutCalendar(view, rightX, ry, rightW, calH)
        return
    end

    local compact = (Hgt < 720)
    local padX = 10
    local padTop = compact and 6 or 8
    local padBot = compact and 6 or 8
    local gap = compact and 8 or 10
    local colGap = W >= 1360 and 12 or 10
    local innerW = W - padX * 2
    local innerH = Hgt - padTop - padBot

    local indicesH = compact and 64 or 74
    H.layoutIndices(view, innerW, padX, padTop, indicesH, gap)

    local mainY = padTop + indicesH + gap
    local mainH = max(360, innerH - indicesH - gap)
    local rightW = H.clamp(floor(innerW * 0.285), 312, 442)
    local leftW = max(320, innerW - colGap - rightW)
    local rightX = padX + leftW + colGap

    local heroH = compact and 68 or 74
    local summaryH = compact and 172 or 194
    local chartH = max(210, mainH - heroH - summaryH - gap * 2)
    H.layoutHero(view, padX, mainY, leftW, heroH)
    H.layoutChart(view, padX, mainY + heroH + gap, leftW, chartH)
    H.layoutSummary(view, padX, mainY + heroH + gap + chartH + gap, leftW, summaryH)

    local railNet = max(320, mainH - gap * 3)
    local moversH = floor(railNet * (compact and 0.336 or 0.340))
    local sectorH = floor(railNet * (compact and 0.276 or 0.275))
    local breadthH = floor(railNet * (compact and 0.158 or 0.142))
    local calH = railNet - moversH - sectorH - breadthH
    if calH < 108 then
        local deficit = 108 - calH
        moversH = max(130, moversH - deficit)
        calH = max(96, railNet - moversH - sectorH - breadthH)
    end

    local ry = mainY
    H.layoutMovers(view, rightX, ry, rightW, moversH)
    ry = ry + moversH + gap
    H.layoutSectors(view, rightX, ry, rightW, sectorH)
    ry = ry + sectorH + gap
    H.layoutBreadth(view, rightX, ry, rightW, breadthH)
    ry = ry + breadthH + gap
    H.layoutCalendar(view, rightX, ry, rightW, calH)
end

---------------------------------------------------------------------------------------------------
-- 4. Data Rendering Functions (Zero Widget/Frame Allocations)
---------------------------------------------------------------------------------------------------
function H.renderIndices(view)
    local snap = view._snapshot
    if not snap or not snap.indices then return end
    local spOpts = view._sparkOpts
    for i = 1, 5 do
        local idx = snap.indices[i]
        local card = view._idxCards[i]
        if idx and card then
            card._btn._idxData = idx
            local secKey = C.INDEX_SECTOR_MAP[idx.sym]
            local isPinned = secKey and view.pinnedSector == secKey
            card:SetBorderColor(isPinned and C.COL.accentBright or C.COL.borderSubtle)

            card._symFs:SetText(idx.sym)
            card._nameFs:SetText(idx.name)
            local tagW
            if H.isVolIndexCard(idx) then
                local reg, rBg, rBrd, rFg = H.resolveVixRegime(idx)
                local dirCol, dPts = H.vixPolarityColor(idx, reg)
                card:SetAccentColor(dirCol)
                card._priceFs:SetText(H.fmtNum(idx.last, idx.decimals or 2))
                card._deltaFs:SetText(format("%s pts", H.fmtSigned(dPts, 2)))
                H.setTextCol(card._deltaFs, dirCol)

                card._tag30Fs:Hide()
                H.stylePill(card._regimePill, rBg, rBrd, rFg, reg)
                local rw = max(44, H.measureTextWidth(card._regimePill._txt, 38) + 10)
                card._regimePill:SetSize(rw, 15)
                card._regimePill:Show()
                tagW = rw

                spOpts.isUp = (dPts <= 0)
                spOpts.color = dirCol
            else
                local dirCol = idx.isUp and C.COL.up or C.COL.down
                card:SetAccentColor(dirCol)
                card._priceFs:SetText(H.fmtNum(idx.last, 0))
                card._deltaFs:SetText(format("%s (%s)", H.fmtSigned(idx.change, 0), H.fmtSigned(idx.changePct, 2, "%")))
                H.setTextCol(card._deltaFs, dirCol)

                if card._regimePill then card._regimePill:Hide() end
                card._tag30Fs:Show()
                local hex30 = idx.isUp30 and C.HEX.up or C.HEX.down
                local spanLbl = idx.spanLabel or idx.periodLabel or "30D"
                card._tag30Fs:SetText(format("|cff%s%s|r |cff%s%s|r", C.HEX.muted, spanLbl, hex30, H.fmtSigned(idx.pct30, 1, "%")))
                tagW = H.measureTextWidth(card._tag30Fs, 54)

                spOpts.isUp = idx.isUp30
                spOpts.color = nil
            end

            local cw = card._cardW or card:GetWidth() or 240
            local symW = H.measureTextWidth(card._symFs, 46)
            card._nameFs:SetWidth(max(50, cw - 10 - symW - 4 - tagW - 14))

            spOpts.showRef = true
            spOpts.showArea = true
            spOpts.showDot = true
            spOpts.thickness = 1.5
            card._spark:Render(idx.series, spOpts)
            card:Show()
        elseif card then
            card:Hide()
        end
    end
end

function H.renderHeroIndicators(view)
    local snap = view._snapshot
    if not snap or not snap.chart then return end
    local card = view._heroCard
    local ov = snap.chart.overlays or C.EMPTY_TBL
    local n = snap.chart.bars and #snap.chart.bars or 0
    if n == 0 then return end
    local nFull = H.chartFullBars(snap)
    local activeTf = H.normalizeTfKey((snap.meta and snap.meta.tfKey) or view.tfKey or "24H")
    local vwapName = (snap.meta and snap.meta.vwapName) or "AVWAP(65)"
    local vwapIsReal
    if ov.vwapIsReal ~= nil then
        vwapIsReal = (ov.vwapIsReal == true)
    else
        vwapIsReal = H.hasVariableVolume(snap)
    end
    local ema50Warmed
    if ov.ema50Warmed ~= nil then
        ema50Warmed = (ov.ema50Warmed == true)
    else
        ema50Warmed = (nFull >= 50)
    end
    local pDec = H.priceDecimals(snap.security and snap.security.lastPrice)

    for i = 1, #card._indChips do
        local chip = card._indChips[i]
        local sp = chip._spec
        local on = view.overlays[sp.key] == true
        local valStr = "--"
        local lbl = sp.label
        local dimmedVal = false
        if sp.key == "sma20" then
            lbl = (nFull < 20) and "SMA(20*)" or sp.label
            if ov.sma20 and ov.sma20[n] then valStr = H.fmtNum(ov.sma20[n], pDec) end
        elseif sp.key == "ema50" then
            if not ema50Warmed then
                valStr = "N/A"
                dimmedVal = true
            elseif ov.ema50 and ov.ema50[n] then
                valStr = H.fmtNum(ov.ema50[n], pDec)
            else
                valStr = "N/A"
                dimmedVal = true
            end
        elseif sp.key == "bb" then
            local bbP = tonumber(ov.bbPeriod) or min(20, max(2, nFull))
            lbl = format("BB(%d,2)", bbP)
            if ov.bbUpper and ov.bbLower and ov.bbUpper[n] and ov.bbLower[n] then
                local sep = (card._heroW and card._heroW < 980) and "/" or " / "
                valStr = format("%s%s%s", H.fmtNum(ov.bbUpper[n], pDec), sep, H.fmtNum(ov.bbLower[n], pDec))
            end
        elseif sp.key == "vwap" then
            if not vwapIsReal then
                if vwapName:find("VWAP", 1, true) then
                    lbl = vwapName:gsub("AVWAP", "TYP AVG"):gsub("VWAP", "TYP AVG")
                else
                    lbl = (activeTf == "24H") and "TYP AVG(24H)" or ((activeTf == "7D") and "TYP AVG(7D)" or "TYP AVG")
                end
            else
                lbl = vwapName
            end
            if ov.vwap and ov.vwap[n] then valStr = H.fmtNum(ov.vwap[n], pDec) end
        end

        local lblHex = on and C.HEX.secondary or C.HEX.muted
        local valHex = (on and not dimmedVal) and sp.valHex or C.HEX.muted
        chip._txt:SetText(format("|cff%s%s|r |cff%s%s|r", lblHex, lbl, valHex, valStr))
        H.stylePill(chip, on and C.COL.bgChip or C.COL.bgChipOff, on and C.COL.borderChip or C.COL.borderChipOff, nil, nil)
        for s = 1, #chip._swatches do
            H.setSolid(chip._swatches[s], sp.color, (on and not dimmedVal) and 1.0 or 0.35)
        end
    end
    H.layoutHeroIndChips(view)
end

function H.renderHeroHeaderPills(view, sec, snap, activeTf, tkW, nmW)
    local card = view._heroCard
    local anchorWidget = card._nameFs
    local curX = 12 + tkW + 7 + nmW

    local trendTf = (activeTf == "24H") and "1H" or "1D"
    local tech = (trendTf == "1H") and (sec.tech1H or snap.technicalRating or sec.tech1D)
        or (sec.tech1D or snap.technicalRating or sec.tech1H)
    if type(tech) == "table" and tech.verdict then
        if trendTf == "1H" and not sec.tech1H and not snap.technicalRating and sec.tech1D then
            trendTf = "1D"
        elseif trendTf == "1D" and not sec.tech1D and not snap.technicalRating and sec.tech1H then
            trendTf = "1H"
        end
        view._trendTfKey = tech.tfKey or trendTf
        view._trendData = tech
        local vStr = tostring(tech.verdict)
        local sv = C.SHORT_VERDICT[vStr] or vStr
        local lbl = format("%s: %s", view._trendTfKey, sv)
        local scVal = tonumber(tech.score) or 0
        local isNoData = (tech.isWarmingUp == true) or (vStr == "NO DATA")
        local isBuy = (not isNoData) and ((scVal >= 0.15) or (vStr:find("BUY", 1, true) ~= nil))
        local isSell = (not isNoData) and ((scVal <= -0.15) or (vStr:find("SELL", 1, true) ~= nil))
        local bg = isBuy and C.COL.upSoft or (isSell and C.COL.downSoft or C.COL.bgChip)
        local brd = isBuy and C.COL.upBorder or (isSell and C.COL.downBorder or C.COL.borderChip)
        local fg = isBuy and C.COL.up or (isSell and C.COL.down or (isNoData and C.COL.textMuted or C.COL.textSecondary))
        H.stylePill(card._trendPill, bg, brd, fg, lbl)
        local pw = max(56, H.measureTextWidth(card._trendPill._txt, 50) + 10)
        card._trendPill:ClearAllPoints()
        card._trendPill:SetPoint("LEFT", anchorWidget, "RIGHT", 6, 0)
        card._trendPill:SetSize(pw, 18)
        card._trendPill:Show()
        anchorWidget = card._trendPill
        curX = curX + 6 + pw
    else
        view._trendData = nil
        card._trendPill:Hide()
    end

    local vctx = snap.verdictCtx or sec.verdictCtx
    view._verdictCtx = vctx
    if type(vctx) == "table" and vctx.catalystBias and vctx.catalystBias ~= "NONE" then
        local catTxt = tostring(vctx.catalystBadge or vctx.catalystTag or vctx.catalystBiasLabel or vctx.catalystBias)
        if #catTxt > 18 then catTxt = catTxt:sub(1, 18) end
        local conflict = vctx.conflictsWithTech == true
        local isLiveCat = (vctx.countdown == "LIVE") or (catTxt:find("LIVE", 1, true) ~= nil)
        local bg = conflict and C.COL.warnSoft or (isLiveCat and C.COL.upSoft or C.COL.nextSoft)
        local brd = conflict and C.COL.amber or (isLiveCat and C.COL.upBorder or C.COL.nextBorder)
        local fg = conflict and C.COL.amber or (isLiveCat and C.COL.up or C.COL.sky)
        H.stylePill(card._catPill, bg, brd, fg, catTxt)
        local cw = max(56, H.measureTextWidth(card._catPill._txt, 50) + 10)
        card._catPill:ClearAllPoints()
        card._catPill:SetPoint("LEFT", anchorWidget, "RIGHT", 5, 0)
        card._catPill:SetSize(cw, 18)
        card._catPill:Show()
        anchorWidget = card._catPill
        curX = curX + 5 + cw
    else
        card._catPill:Hide()
    end

    card._metaFs:SetText(H.formatHeroMeta(sec))
    card._metaFs:ClearAllPoints()
    card._metaFs:SetPoint("LEFT", anchorWidget, "RIGHT", 8, 0)
    if card._metaMaxRight then
        local metaAvail = card._metaMaxRight - (curX + 8)
        if metaAvail >= 68 then
            card._metaFs:SetWidth(metaAvail)
            card._metaFs:Show()
        else
            card._metaFs:Hide()
        end
    else
        card._metaFs:Show()
    end
end

function H.renderHero(view)
    local snap = view._snapshot
    if not snap or not snap.security then return end
    local sec = snap.security
    local card = view._heroCard
    local isUp = (sec.dayChg or 0) >= 0
    local dirCol = isUp and C.COL.up or C.COL.down

    if not view._tfUserOverride and snap.meta and snap.meta.tfKey then
        view.tfKey = H.normalizeTfKey(snap.meta.tfKey)
    end
    local activeTf = H.normalizeTfKey((snap.meta and snap.meta.tfKey) or view.tfKey)

    H.stylePill(card._tickerPill, C.COL.bgTicker, C.COL.borderTicker, C.COL.textWhite, sec.sym)
    local tkW = max(48, H.measureTextWidth(card._tickerPill._txt, 42) + 14)
    card._tickerPill:SetWidth(tkW)

    card._nameFs:SetWidth(0)
    card._nameFs:SetText(sec.name or sec.sym)
    local rawNmW = H.measureTextWidth(card._nameFs, 80)
    local nmCap = (card._metaMaxRight and max(105, card._metaMaxRight - (12 + tkW + 7) - 148)) or 260
    if card._heroW and card._heroW < 960 then
        nmCap = min(nmCap, H.clamp(floor(card._heroW * 0.24), 105, 190))
    end
    local nmW = rawNmW
    if rawNmW > nmCap then
        card._nameFs:SetWidth(nmCap)
        nmW = nmCap
    end
    H.renderHeroHeaderPills(view, sec, snap, activeTf, tkW, nmW)

    local pDec = H.priceDecimals(sec.lastPrice, sec.dayChg)
    card._priceValFs:SetText(format("%s|cff%sg|r", H.fmtNum(sec.lastPrice, pDec), C.HEX.amber))
    card._deltaFs:SetText(H.fmtSigned(sec.dayChg, pDec, "g"))
    H.setTextCol(card._deltaFs, dirCol)

    local pctTxt = H.fmtSigned(sec.dayPct, 2, "%")
    H.stylePill(card._pctPill, isUp and C.COL.upSoft or C.COL.downSoft, isUp and C.COL.upBorder or C.COL.downBorder, dirCol, pctTxt)
    card._pctPill:SetWidth(max(44, H.measureTextWidth(card._pctPill._txt, 38) + 8))

    local ahNet, cutPct = H.ahCutInfo(snap)
    local minAskPx = sec.minAskPx or sec.lastPrice or 0
    local rawAskPx = sec.rawMinAskPx or minAskPx
    local minAskQty = floor(sec.minAskQty or 0)
    local mktAvg7d = sec.marketAvg7d or sec.lastPrice or 0
    local vsMktPct = sec.vsMarketPct or 0
    local vctx = snap.verdictCtx or sec.verdictCtx
    local eg = type(vctx) == "table" and ((type(vctx.economicGuard) == "table" and vctx.economicGuard) or (type(vctx.econGuard) == "table" and vctx.econGuard)) or nil
    local beG = (sec.flipBreakevenG and sec.flipBreakevenG > 0 and sec.flipBreakevenG) or (eg and eg.ahBreakevenPxG) or (rawAskPx / ahNet)
    local guardStr
    if eg and eg.primary and eg.primary ~= "" then
        local gHex = C.HEX.amber
        if eg.primary:find("ABOVE", 1, true) then gHex = C.HEX.down
        elseif eg.primary:find("FLOOR", 1, true) then gHex = C.HEX.up end
        guardStr = format("|cff%s%s|r", gHex, eg.primary)
    elseif (sec.vendorCapG and sec.vendorCapG > 0) or (eg and eg.vendorCapG and eg.vendorCapG > 0) then
        local capG = sec.vendorCapG or eg.vendorCapG
        guardStr = format("|cff%s%dg Cap|r", C.HEX.sky, floor(capG + 0.5))
    elseif sec.craftIsLive and (not sec.craftIsCooldown) and (sec.craftCostG or 0) > 0 then
        guardStr = format("Craft Floor %s", H.fmtGold(sec.craftCostG, pDec))
    elseif sec.craftIsCooldown and sec.craftNetProfitG and sec.craftNetProfitG > 0 then
        guardStr = format("|cff%sCD %s|r", C.HEX.up, H.fmtSigned(sec.craftNetProfitG, 1, "g"))
    elseif sec.askWallPx and sec.askWallPx > rawAskPx * 1.005 then
        guardStr = format("Ask Wall %s", H.fmtGold(sec.askWallPx, pDec))
    else
        guardStr = format("%d%% BE %s", cutPct, H.fmtGold(beG, pDec))
    end

    local askPart = (minAskQty > 0) and format("Ask #1 %s x%d", H.fmtGold(minAskPx, pDec), minAskQty)
        or format("Ask #1 %s", H.fmtGold(minAskPx, pDec))
    local fullSub = format(
        "%s | 7D Avg %s (%s) | %s",
        askPart, H.fmtGold(mktAvg7d, pDec), H.fmtSigned(vsMktPct, 1, "%"), guardStr
    )
    card._subFs:SetText(fullSub)

    local tagLabel = (sec.dataMode == "spot_only") and "Live Spot Only" or (snap.meta and snap.meta.tfLabel)
    if tagLabel then
        card._barsTag._txt:SetText(tagLabel)
        if card._barsTag:IsShown() then
            card._barsTag:SetWidth(H.clamp(H.measureTextWidth(card._barsTag._txt, 100) + 14, 104, 130))
        end
    end

    for i = 1, #card._tfBtns do
        local b = card._tfBtns[i]
        local active = (b._tfKey == activeTf)
        local exceeds = H.tfExceedsHistory(sec, b._tfKey)
        local txtCol = active and C.COL.textWhite or (exceeds and C.COL.textMuted or C.COL.textSecondary)
        H.stylePill(b, active and C.COL.accent or nil, nil, txtCol, b._tfKey)
        if b.SetAlpha then
            b:SetAlpha((exceeds and not active) and 0.78 or 1.0)
        end
    end

    H.renderHeroIndicators(view)
    if card._subFs:IsShown() and card._subFs:GetWidth() > 0 then
        local availW = card._subFs:GetWidth()
        if H.measureTextWidth(card._subFs, 200) > availW then
            card._subFs:SetText(format(
                "%s | 7D %s (%s) | %s",
                askPart, H.fmtGold(mktAvg7d, pDec), H.fmtSigned(vsMktPct, 1, "%"), guardStr
            ))
            if H.measureTextWidth(card._subFs, 140) > availW then
                card._subFs:SetText(format(
                    "Ask #1 %s | 7D %s | %s",
                    H.fmtGold(minAskPx, pDec), H.fmtGold(mktAvg7d, pDec), guardStr
                ))
            end
        end
    end
end

function H.renderCandleOnly(view)
    local snap = view._snapshot
    if not snap or not snap.chart then return end
    local cc = view._chartCard
    local bars = snap.chart.bars or C.EMPTY_TBL
    local n = #bars
    local innerW = cc._plotInnerW or cc._candlePane:GetWidth() or 700
    local plotL = 8
    local plotR = max(plotL + 40, innerW - C.AXIS_W)
    local ticks = H.fillXTickIndices(view, n, plotL, plotR)
    local co = view._candleOpts
    co.axisW = C.AXIS_W
    co.rightCushion = C.RIGHT_CUSHION
    co.showXAxis = false
    co.priceSuffix = "g"
    co.visible = view.overlays
    co.xTickIndices = ticks
    cc._candlePane:Render(snap.chart, co)
end

function H.renderChart(view)
    local snap = view._snapshot
    if not snap or not snap.chart then return end
    local ch = snap.chart
    local cc = view._chartCard
    local bars = ch.bars or C.EMPTY_TBL
    local n = #bars
    local isSpotOnly = (snap.security and snap.security.dataMode == "spot_only") or (n < 2)
    view._isSpotOnly = isSpotOnly
    local hasVarVol = (not isSpotOnly) and H.hasVariableVolume(snap)
    local wantCollapsed = not hasVarVol
    local nFull = H.chartFullBars(snap)
    local rsiWarmed
    if ch.rsiWarmed ~= nil then
        rsiWarmed = (ch.rsiWarmed == true)
    else
        rsiWarmed = (nFull >= 15)
    end
    local macdWarmed, macdHave, macdNeed = H.macdWarmupInfo(snap)
    local wantRsiCollapsed = (not isSpotOnly) and ((view._userRsiMode == "hide") or (view._userRsiMode == nil and not rsiWarmed))
    local wantMacdCollapsed = (not isSpotOnly) and ((view._userMacdMode == "hide") or (view._userMacdMode == nil and not macdWarmed))

    if (view._volCollapsed ~= wantCollapsed or view._rsiCollapsed ~= wantRsiCollapsed or view._macdCollapsed ~= wantMacdCollapsed)
        and cc._chartLayoutW and cc._chartLayoutH then
        view._volCollapsed = wantCollapsed
        view._rsiCollapsed = wantRsiCollapsed
        view._macdCollapsed = wantMacdCollapsed
        H.layoutChart(view, cc._chartLayoutX, cc._chartLayoutY, cc._chartLayoutW, cc._chartLayoutH)
    else
        view._volCollapsed = wantCollapsed
        view._rsiCollapsed = wantRsiCollapsed
        view._macdCollapsed = wantMacdCollapsed
        if cc._volStrip then
            if wantCollapsed then cc._volPane:Hide(); cc._volStrip:Show()
            else cc._volStrip:Hide(); cc._volPane:Show() end
        end
        if cc._rsiStrip then
            if wantRsiCollapsed then cc._rsiPane:Hide(); cc._rsiStrip:Show()
            else cc._rsiStrip:Hide(); cc._rsiPane:Show() end
        end
        if cc._macdStrip then
            if wantMacdCollapsed then cc._macdPane:Hide(); cc._macdStrip:Show()
            else cc._macdStrip:Hide(); cc._macdPane:Show() end
        end
        if cc._rsiToggleBtn then
            local rOff = isSpotOnly or wantRsiCollapsed
            H.stylePill(cc._rsiToggleBtn,
                rOff and C.COL.bgChipOff or C.COL.accentSoft,
                rOff and C.COL.borderChipOff or C.COL.accentBorder,
                rOff and C.COL.textMuted or C.COL.textWhite)
            if cc._rsiToggleBtn.SetAlpha then cc._rsiToggleBtn:SetAlpha(isSpotOnly and 0.45 or 1.0) end
            if isSpotOnly then
                if cc._rsiToggleBtn.Disable then cc._rsiToggleBtn:Disable() end
            else
                if cc._rsiToggleBtn.Enable then cc._rsiToggleBtn:Enable() end
            end
        end
        if cc._macdToggleBtn then
            local mOff = isSpotOnly or wantMacdCollapsed
            H.stylePill(cc._macdToggleBtn,
                mOff and C.COL.bgChipOff or C.COL.accentSoft,
                mOff and C.COL.borderChipOff or C.COL.accentBorder,
                mOff and C.COL.textMuted or C.COL.textWhite)
            if cc._macdToggleBtn.SetAlpha then cc._macdToggleBtn:SetAlpha(isSpotOnly and 0.45 or 1.0) end
            if isSpotOnly then
                if cc._macdToggleBtn.Disable then cc._macdToggleBtn:Disable() end
            else
                if cc._macdToggleBtn.Enable then cc._macdToggleBtn:Enable() end
            end
        end
    end

    if isSpotOnly then
        cc._candlePane:Hide()
        cc._rsiPane:Hide()
        cc._macdPane:Hide()
        if cc._rsiStrip then cc._rsiStrip:Hide() end
        if cc._macdStrip then cc._macdStrip:Hide() end
        if cc._spotBannerFs then cc._spotBannerFs:Show() end
        if cc._volStrip and cc._volStrip._txt then
            cc._volStrip._txt:SetText(format(
                "|cff%sVOLUME|r  |cff%sLive Spot Only -- no 24H/7D bar history in snapshot|r",
                C.HEX.muted, C.HEX.secondary
            ))
        end
    else
        cc._candlePane:Show()
        if wantRsiCollapsed then
            cc._rsiPane:Hide()
            if cc._rsiStrip then
                cc._rsiStrip:Show()
                if cc._rsiStrip._txt then
                    local lastRsi = (ch.rsi14 and n > 0 and ch.rsi14[n]) or 50.0
                    if not rsiWarmed then
                        cc._rsiStrip._txt:SetText(format(
                            "|cff%sRSI(14)|r |cff%s%.1f|r |cff%s(Warmup %d/15b - click to expand)|r",
                            C.HEX.muted, C.HEX.violet, lastRsi, C.HEX.secondary, nFull
                        ))
                    else
                        cc._rsiStrip._txt:SetText(format(
                            "|cff%sRSI(14)|r |cff%s%.1f|r |cff%s-- click to expand|r",
                            C.HEX.muted, C.HEX.violet, lastRsi, C.HEX.secondary
                        ))
                    end
                end
            end
        else
            if cc._rsiStrip then cc._rsiStrip:Hide() end
            cc._rsiPane:Show()
        end
        if wantMacdCollapsed then
            cc._macdPane:Hide()
            if cc._macdStrip then
                cc._macdStrip:Show()
                if cc._macdStrip._txt then
                    if not macdWarmed then
                        cc._macdStrip._txt:SetText(format(
                            "|cff%sMACD(12,26,9)|r |cff%sWarmup %d/%db (not voting) -- click to expand|r",
                            C.HEX.muted, C.HEX.secondary, macdHave, macdNeed
                        ))
                    else
                        local mV = (ch.macd and n > 0 and ch.macd[n]) or 0
                        local mAbs = abs(tonumber(mV) or 0)
                        local mDec = (mAbs > 0 and mAbs < 0.01) and 4 or ((mAbs > 0 and mAbs < 0.10) and 3 or 2)
                        cc._macdStrip._txt:SetText(format(
                            "|cff%sMACD(12,26,9)|r |cff%s%s|r |cff%s-- click to expand|r",
                            C.HEX.muted, C.HEX.sky, H.fmtSigned(mV, mDec), C.HEX.secondary
                        ))
                    end
                end
            end
        else
            if cc._macdStrip then cc._macdStrip:Hide() end
            cc._macdPane:Show()
        end
        if cc._spotBannerFs then cc._spotBannerFs:Hide() end
        H.renderCandleOnly(view)

        if wantCollapsed then
            if cc._volStrip and cc._volStrip._txt then
                local estSold = (snap.summary and snap.summary.estDailySold) or (snap.security and snap.security.estDailySold) or 0
                local activeTf = H.normalizeTfKey((snap.meta and snap.meta.tfKey) or view.tfKey or "24H")
                local dayStr = (estSold > 0 and estSold < 10) and H.fmtNum(estSold, 1) or H.fmtInt(estSold)
                local stripTxt
                if activeTf == "24H" then
                    local hrRate = estSold / 24.0
                    local hrStr = (hrRate > 0 and hrRate < 10) and H.fmtNum(hrRate, 1) or H.fmtInt(hrRate)
                    stripTxt = format(
                        "|cff%sVOLUME|r  |cff%sEst. ~%s/h|r |cff%s(%s/d avg) -- per-bar volume builds via local scans|r",
                        C.HEX.muted, C.HEX.primary, hrStr, C.HEX.secondary, dayStr
                    )
                else
                    stripTxt = format(
                        "|cff%sVOLUME|r  |cff%sEst. ~%s/d|r |cff%s(snapshot avg) -- per-bar volume builds via local scans|r",
                        C.HEX.muted, C.HEX.primary, dayStr, C.HEX.secondary
                    )
                end
                cc._volStrip._txt:SetText(stripTxt)
                local maxStripW = (cc._plotInnerW or 600) - 20
                if H.measureTextWidth(cc._volStrip._txt, 260) > maxStripW then
                    cc._volStrip._txt:SetText(format(
                        "|cff%sVOLUME|r  |cff%sEst. %s/d|r |cff%s-- flat snapshot rate|r",
                        C.HEX.muted, C.HEX.primary, dayStr, C.HEX.secondary
                    ))
                end
            end
        else
            local vo = view._volOpts
            vo.axisW = C.AXIS_W
            vo.rightCushion = C.RIGHT_CUSHION
            cc._volPane:Render(ch, vo)
        end

        if not wantRsiCollapsed then
            local minRsi, maxRsi = 30, 70
            if type(ch.rsi14) == "table" then
                for i = 1, #ch.rsi14 do
                    local rv = ch.rsi14[i]
                    if rv then
                        if rv < minRsi then minRsi = rv end
                        if rv > maxRsi then maxRsi = rv end
                    end
                end
            end
            local ra = view._rsiArg
            ra.primary = ch.rsi14
            ra.secondary = nil
            local ro = view._rsiOpts
            ro.axisW = C.AXIS_W
            ro.rightCushion = C.RIGHT_CUSHION
            ro.loBand = 30
            ro.hiBand = 70
            ro.minVal = H.clamp(min(15, floor(minRsi - 5)), 0, 25)
            ro.maxVal = H.clamp(max(85, ceil(maxRsi + 6)), 80, 100)
            ro.color1 = C.COL.accentMid
            ro.title = "RSI(14)"
            ro.showLeftTags = true
            cc._rsiPane:Render(ra, ro)
        end

        if not wantMacdCollapsed then
            local _, barsHave, barsNeed, macdLastCross = H.macdWarmupInfo(snap)
            local ma = view._macdArg
            ma.macd = ch.macd
            ma.signal = ch.macdSignal
            ma.hist = ch.macdHist
            ma.crosses = macdWarmed and ch.macdCrosses or nil
            ma.lastCross = macdLastCross
            ma.isWarmed = macdWarmed
            ma.barsHave = barsHave
            ma.barsNeed = barsNeed
            local mo = view._macdOpts
            mo.axisW = C.AXIS_W
            mo.rightCushion = C.RIGHT_CUSHION
            mo.macdColor = C.COL.sky
            mo.macdPillBg = C.COL.macdPillBg
            mo.isWarmed = macdWarmed
            cc._macdPane:Render(ma, mo)
        end
    end

    -- Synchronized X-axis date ticks + vertical gridlines across visible lower panes
    local innerW = cc._plotInnerW or cc._candlePane:GetWidth()
    local plotL = 8
    local plotR = max(plotL + 40, innerW - C.AXIS_W)
    local startX, stepX = H.Charts().ComputeBarGeometry(plotL, plotR, C.RIGHT_CUSHION, n)
    local xs = cc._xAxisStrip

    local maxSlots = C.X_TICK_SLOTS
    local ticks, tickCount = H.fillXTickIndices(view, n, plotL, plotR)

    for i = 1, maxSlots do
        local lbl = xs._labels[i]
        local bi = (n > 0 and i <= tickCount) and ticks[i] or nil
        if bi and bars[bi] then
            local gx = startX + (bi - 0.5) * stepX
            lbl:ClearAllPoints()
            if i == 1 and startX <= plotL + 8 then
                if lbl.SetJustifyH then lbl:SetJustifyH("LEFT") end
                lbl:SetPoint("LEFT", xs, "LEFT", plotL, 0)
            elseif i == 1 then
                if lbl.SetJustifyH then lbl:SetJustifyH("CENTER") end
                lbl:SetPoint("CENTER", xs, "LEFT", H.clamp(gx, plotL + 16, plotR - 40), 0)
            elseif i == tickCount then
                if lbl.SetJustifyH then lbl:SetJustifyH("RIGHT") end
                lbl:SetPoint("RIGHT", xs, "LEFT", plotR - 4, 0)
            else
                if lbl.SetJustifyH then lbl:SetJustifyH("CENTER") end
                lbl:SetPoint("CENTER", xs, "LEFT", gx, 0)
            end
            lbl:SetText(bars[bi].date or "")
            lbl:Show()
            for p = 1, 3 do
                local vg = cc._lowerVGrids[p][i]
                local pCollapsed = (p == 1 and wantCollapsed) or (p == 2 and wantRsiCollapsed) or (p == 3 and wantMacdCollapsed)
                if pCollapsed then
                    vg:Hide()
                else
                    local ph = (cc._paneHeights and cc._paneHeights[p]) or cc._lowerPanes[p]:GetHeight()
                    vg:ClearAllPoints()
                    vg:SetPoint("BOTTOMLEFT", cc._lowerPanes[p], "BOTTOMLEFT", gx, 2)
                    vg:SetSize(1, max(4, ph - 16))
                    vg:Show()
                end
            end
        else
            lbl:Hide()
            for p = 1, 3 do cc._lowerVGrids[p][i]:Hide() end
        end
    end

    H.clearLowerCrosshair(view)
end

function H.renderSummary(view)
    local snap = view._snapshot
    if not snap or not snap.summary or not snap.security then return end
    local sec = snap.security
    local s = snap.summary
    local card = view._summaryCard
    local pDec = H.priceDecimals(sec.lastPrice, sec.dayChg)

    local ahNet, cutPct = H.ahCutInfo(snap)
    local listedQty = s.listedQty or sec.listedQty or 0
    if card._isVertical then
        card:SetTitle(format("Quote Summary - %s", sec.sym), "")
    else
        card:SetTitle(
            format("Quote Summary & Key Statistics - %s (%s)", sec.sym, sec.name),
            format("Real AH Snapshot (%s) | %d%% AH cut net | %s listed",
                tostring(snap.meta and snap.meta.realm or "Realm"), cutPct, H.fmtInt(listedQty))
        )
    end

    local mktAvg7d = s.marketAvg7d or sec.marketAvg7d or s.sma20 or sec.lastPrice
    local minAskPx = s.minAskPx or sec.minAskPx or sec.lastPrice or 0
    local rawAskPx = s.rawMinAskPx or sec.rawMinAskPx or minAskPx
    local minAskQty = floor(s.minAskQty or sec.minAskQty or 0)
    local estSold = s.estDailySold or sec.estDailySold or s.volume or 0
    local turn24h = s.turnover24h or (estSold * (sec.lastPrice or 0))
    local listedStr = listedQty >= 10000 and H.fmtCompact(listedQty) or H.fmtInt(listedQty)
    local prevLbl = sec.prevCloseLabel or s.prevCloseLabel or ((type(sec.hourlyReal) == "table" and #sec.hourlyReal >= 12) and "24H Ago" or "Prior Day")

    local r1 = card._col1Rows
    r1[1]._k:SetText(prevLbl)
    r1[1]._statKey = prevLbl
    r1[1]._v:SetText(H.fmtGold(s.prevClose, pDec))
    r1[2]._v:SetText(H.fmtGold(mktAvg7d, pDec))
    if minAskQty > 0 then
        r1[3]._v:SetText(format("%s x%d |cff%s/|r %s",
            H.fmtGold(minAskPx, pDec), minAskQty, C.HEX.muted, listedStr))
    else
        r1[3]._v:SetText(format("%s |cff%s/|r %s",
            H.fmtGold(minAskPx, pDec), C.HEX.muted, listedStr))
    end
    local soldStr = (estSold > 0 and estSold < 10) and H.fmtNum(estSold, 1) or H.fmtInt(estSold)
    r1[4]._v:SetText(soldStr .. "/d")
    r1[5]._v:SetText(H.fmtCompact(turn24h) .. "g")

    local histAvg30d = s.histAvg30d or sec.histAvg30d
    local supplyValG = s.supplyValueG or sec.supplyValueG or s.supplyCapG or 0
    local vsMkt = s.vsMarketPct
    if vsMkt == nil then vsMkt = sec.vsMarketPct end
    if vsMkt == nil then
        if mktAvg7d and mktAvg7d > 0 and rawAskPx > 0 then
            vsMkt = ((rawAskPx - mktAvg7d) / mktAvg7d) * 100.0
        else
            vsMkt = s.vsSma20Pct or 0
        end
    end
    local flipBeG = sec.flipBreakevenG or s.flipBreakevenG or (rawAskPx / ahNet)
    local swingPct = H.resolveDailySwing(view, sec, s)

    local r2 = card._col2Rows
    r2[1]._v:SetText((histAvg30d and histAvg30d > 0) and H.fmtGold(histAvg30d, pDec) or "--")
    r2[2]._v:SetText(H.fmtCompact(supplyValG) .. "g")
    r2[3]._k:SetText(format("%d%% Flip Breakeven", cutPct))
    r2[3]._v:SetText(H.fmtGold(flipBeG, pDec))
    local beProfitable = (mktAvg7d and mktAvg7d > 0 and flipBeG <= mktAvg7d)
    H.setTextCol(r2[3]._v, beProfitable and C.COL.up or C.COL.accentLight)
    r2[4]._v:SetText(format("+/-%.1f%%/d", swingPct))
    local swingCol = (swingPct < 5.0) and C.COL.up or ((swingPct <= 12.0) and C.COL.amber or C.COL.down)
    H.setTextCol(r2[4]._v, swingCol)
    local vsUp = vsMkt >= 0
    r2[5]._v:SetText(H.fmtSigned(vsMkt, 2, "%"))
    H.setTextCol(r2[5]._v, vsUp and C.COL.up or C.COL.down)

    local ro = view._rangeOpts
    local dayPct = s.dayRangePct or 50
    local dFill, dDot, dHex = H.rangeTheme(dayPct)
    card._dayRange._title:SetText("24H Range")
    card._dayRange._refFs:SetText((card._isVertical and "Open " or "24H Open ") .. H.fmtGold(s.open, pDec))
    card._dayRange._pctFs:SetText(format("|cff%s%.1f%%|r", dHex, dayPct))
    card._dayRange._loFs:SetText(H.fmtGold(s.dayLow, pDec))
    card._dayRange._hiFs:SetText(H.fmtGold(s.dayHigh, pDec))
    ro.fillColor = dFill
    ro.dotColor = dDot
    ro.refPct = s.dayOpenPosPct
    ro.refColor = C.COL.openTick
    ro.trackHeight = 5
    card._dayRange._slider:Render(dayPct, ro)

    local spanVal, spanUnit = H.resolveRangeSpan(snap, 30)
    card._r30Range._title:SetText(format("%d%s Range", spanVal, spanUnit))
    local r30Pct = s.range30Pct or 50
    local rFill, rDot, rHex = H.rangeTheme(r30Pct)
    card._r30Range._refFs:SetText((card._isVertical and "7D " or "7D Avg ") .. H.fmtGold(mktAvg7d, pDec))
    card._r30Range._pctFs:SetText(format("|cff%s%.1f%%|r", rHex, r30Pct))
    card._r30Range._loFs:SetText(H.fmtGold(s.range30Low, pDec))
    card._r30Range._hiFs:SetText(H.fmtGold(s.range30High, pDec))
    ro.fillColor = rFill
    ro.dotColor = rDot
    local r30RefPct = s.range30MktAvgPosPct or s.range30Sma20PosPct
    if r30RefPct == nil and s.range30Low and s.range30High and (s.range30High > s.range30Low) and mktAvg7d then
        r30RefPct = H.clamp(((mktAvg7d - s.range30Low) / (s.range30High - s.range30Low)) * 100.0, 2, 98)
    end
    ro.refPct = r30RefPct
    ro.refColor = C.COL.amber
    card._r30Range._slider:Render(r30Pct, ro)

    local isCd = (s.isCooldown == true) or (s.craftIsCooldown == true) or (sec.isCooldown == true) or (sec.craftIsCooldown == true)
    local roiRow = card._roiRow
    if s.craftRoiPct ~= nil then
        roiRow._mode = "CRAFT"
        local craftTitle = sec.craftDisplayLabel or s.craftDisplayLabel or s.craftLabel or (isCd and "CD Craft Profit" or "Craft Net ROI")
        roiRow._k:SetText(craftTitle)
        local roiVal = tonumber(s.craftRoiPct) or 0
        local netProf = tonumber(s.craftNetProfitG) or 0
        local roiTxt, rBg, rBrd, rFg
        if isCd then
            roiTxt = format("%s (CD)", H.fmtSigned(netProf, 1, "g"))
            local cdPos = netProf > 0
            rBg = cdPos and C.COL.upSoft or C.COL.downSoft
            rBrd = cdPos and C.COL.upBorder or C.COL.downBorder
            rFg = cdPos and C.COL.up or C.COL.down
        else
            roiTxt = format("%s | %s net", H.fmtSigned(netProf, 1, "g"), H.fmtSigned(roiVal, 1, "%"))
            rBg = roiVal >= 5.0 and C.COL.upSoft or (roiVal >= 0.0 and C.COL.warnSoft or C.COL.downSoft)
            rBrd = roiVal >= 5.0 and C.COL.upBorder or (roiVal >= 0.0 and C.COL.warnBorder or C.COL.downBorder)
            rFg = roiVal >= 5.0 and C.COL.up or (roiVal >= 0.0 and C.COL.amber or C.COL.down)
        end
        H.stylePill(roiRow._pill, rBg, rBrd, rFg, roiTxt)
        local pw = max(92, H.measureTextWidth(roiRow._pill._txt, 88) + 16)
        roiRow._pill:SetSize(pw, 20)
    else
        local vendorCapG = s.vendorCapG or sec.vendorCapG
        local vendorSellG = s.vendorSellG or sec.vendorSellG or 0
        local askWallPx = s.askWallPx or sec.askWallPx or 0
        local lblTxt, pillTxt, pBg, pBrd, pFg
        if vendorCapG and vendorCapG > 0 then
            roiRow._mode = "NPC_CAP"
            lblTxt = "NPC Cap (Graphed)"
            local capNet = vendorCapG * ahNet
            local nearMult = max(0.5, ahNet - 0.10)
            local headPct = rawAskPx > 0 and (((capNet - rawAskPx) / rawAskPx) * 100.0) or 0
            if rawAskPx >= capNet then
                pillTxt = format("%dg | OVER CAP", floor(vendorCapG + 0.5))
                pBg, pBrd, pFg = C.COL.downSoft, C.COL.downBorder, C.COL.down
            elseif rawAskPx >= vendorCapG * nearMult then
                pillTxt = format("%dg | %s cap", floor(vendorCapG + 0.5), H.fmtSigned(headPct, 0, "%"))
                pBg, pBrd, pFg = C.COL.warnSoft, C.COL.warnBorder, C.COL.amber
            else
                pillTxt = format("%dg | +%d%% room", floor(vendorCapG + 0.5), floor(headPct + 0.5))
                pBg, pBrd, pFg = C.COL.nextSoft, C.COL.nextBorder, C.COL.sky
            end
        elseif vendorSellG > 0 and rawAskPx > 0 and (vendorSellG / rawAskPx) >= 0.05 then
            roiRow._mode = "VENDOR_FLOOR"
            lblTxt = "Vendor Floor"
            if rawAskPx <= vendorSellG * 1.08 then
                pillTxt = format("%s | AT FLOOR", H.fmtGold(vendorSellG, pDec))
                pBg, pBrd, pFg = C.COL.upSoft, C.COL.upBorder, C.COL.up
            else
                pillTxt = format("%s | %.0f%% floor", H.fmtGold(vendorSellG, pDec), (vendorSellG / rawAskPx) * 100.0)
                pBg, pBrd, pFg = C.COL.nextSoft, C.COL.nextBorder, C.COL.sky
            end
        elseif askWallPx > 0 then
            roiRow._mode = "ASK_WALL"
            lblTxt = "Ask Wall"
            local gapPct = rawAskPx > 0 and (((askWallPx - rawAskPx) / rawAskPx) * 100.0) or 0
            pillTxt = format("%s (%s)", H.fmtGold(askWallPx, pDec), H.fmtSigned(gapPct, 1, "%"))
            pBg = gapPct < 1.0 and C.COL.warnSoft or C.COL.nextSoft
            pBrd = gapPct < 1.0 and C.COL.warnBorder or C.COL.nextBorder
            pFg = gapPct < 1.0 and C.COL.amber or C.COL.sky
        elseif vendorSellG > 0 then
            roiRow._mode = "VENDOR_FLOOR"
            lblTxt = "Vendor Floor"
            pillTxt = H.fmtGold(vendorSellG, pDec)
            pBg, pBrd, pFg = C.COL.bgChip, C.COL.borderChip, C.COL.textPrimary
        else
            roiRow._mode = "BREAKEVEN"
            lblTxt = format("%d%% Cut Breakeven", cutPct)
            pillTxt = H.fmtGold(flipBeG, pDec)
            pBg, pBrd, pFg = C.COL.bgChip, C.COL.borderChip, C.COL.accentLight
        end
        roiRow._k:SetText(lblTxt)
        H.stylePill(roiRow._pill, pBg, pBrd, pFg, pillTxt)
        local pw = max(92, H.measureTextWidth(roiRow._pill._txt, 88) + 16)
        roiRow._pill:SetSize(pw, 20)
    end
end

function H.cmpMoverGainers(a, b)
    local ac = (a.chgPct ~= nil) and a.chgPct or (a.dayPct or 0)
    local bc = (b.chgPct ~= nil) and b.chgPct or (b.dayPct or 0)
    if ac ~= bc then return ac > bc end
    return tostring(a.sym or "") < tostring(b.sym or "")
end

function H.cmpMoverLosers(a, b)
    local ac = (a.chgPct ~= nil) and a.chgPct or (a.dayPct or 0)
    local bc = (b.chgPct ~= nil) and b.chgPct or (b.dayPct or 0)
    if ac ~= bc then return ac < bc end
    return tostring(a.sym or "") < tostring(b.sym or "")
end

function H.cmpMoverActive(a, b)
    local at = tonumber(a.turnoverG) or 0
    local bt = tonumber(b.turnoverG) or 0
    if at ~= bt then return at > bt end
    return tostring(a.sym or "") < tostring(b.sym or "")
end

function H.renderMovers(view)
    local snap = view._snapshot
    if not snap or not snap.movers then return end
    local card = view._moversCard
    local activeTab = view.moverTab or "gainers"
    if card._colHdr then
        if card._colHdr._cSpark then
            card._colHdr._cSpark:SetText((snap.meta and snap.meta.moverSparkLabel) or "24H")
        end
        if card._colHdr._cPx then
            card._colHdr._cPx:SetText((activeTab == "active") and "LAST / GOLD" or "LAST / VOL")
        end
        if card._colHdr._cChg then
            card._colHdr._cChg:SetText("1D CHG")
        end
    end
    for i = 1, #card._tabBtns do
        local b = card._tabBtns[i]
        local active = (b._tabKey == activeTab)
        H.stylePill(b, active and C.COL.accent or nil, nil, active and C.COL.textWhite or C.COL.textSecondary, b._label)
    end

    local list
    if view.pinnedSector then
        card:SetTitle(format("Movers: %s", tostring(view.pinnedSector)), "")
        local pool = snap.movers.all
        if type(pool) ~= "table" then
            local mdl = H.Model()
            if mdl and type(mdl.GetFlagships) == "function" then
                pool = mdl.GetFlagships(H.resolveSnapOpts(view))
            end
        end
        local buf = view._moverFilterBuf
        local cnt = 0
        if type(pool) == "table" then
            for j = 1, #pool do
                local it = pool[j]
                if it and it.sector == view.pinnedSector then
                    cnt = cnt + 1
                    buf[cnt] = it
                end
            end
        end
        for j = #buf, cnt + 1, -1 do buf[j] = nil end
        local cmp = (activeTab == "losers") and H.cmpMoverLosers
            or ((activeTab == "active") and H.cmpMoverActive or H.cmpMoverGainers)
        if cnt > 1 then tsort(buf, cmp) end
        list = buf
    else
        card:SetTitle("Market Movers", "")
        list = snap.movers[activeTab] or snap.movers.gainers or C.EMPTY_TBL
    end

    local activeSym = snap.security and snap.security.sym or ""
    local secFilter = view.hoveredSector or view.pinnedSector
    local spOpts = view._sparkOpts
    local chgMinW = max(64, card._chgW or 64)

    for i = 1, 6 do
        local r = card._rows[i]
        local item = list[i]
        if item then
            r._rowData = item
            local isSel = (item.sym == activeSym)
            local secMatch = secFilter and (item.sector == secFilter)
            local secDim = secFilter and (item.sector ~= secFilter)

            if secMatch and not view.pinnedSector then
                H.setSolid(r._selBg, C.COL.bgSectorMatch)
                r._selBg:Show()
            elseif isSel then
                H.setSolid(r._selBg, C.COL.bgSelected)
                r._selBg:Show()
            else
                r._selBg:Hide()
            end
            if isSel then r._selBar:Show() else r._selBar:Hide() end
            if r.SetAlpha then r:SetAlpha(secDim and 0.44 or 1.0) end

            local pDec = H.priceDecimals(item.lastPrice, item.dayChg)
            r._symFs:SetText(item.sym)
            r._nameFs:SetText(item.name)
            r._priceFs:SetText(H.fmtGold(item.lastPrice, pDec))
            if activeTab == "active" then
                r._volFs:SetText(H.fmtCompact(item.turnoverG) .. "g")
            else
                r._volFs:SetText("Vol " .. H.fmtCompact(item.lastVol))
            end

            local chgPct = (item.chgPct ~= nil) and item.chgPct or (item.dayPct or 0)
            local upDay = chgPct >= 0
            H.stylePill(
                r._chgPill,
                upDay and C.COL.upSoft or C.COL.downSoft,
                upDay and C.COL.upBorder or C.COL.downBorder,
                upDay and C.COL.up or C.COL.down,
                H.fmtSigned(chgPct, 2, "%")
            )
            r._chgPill:SetWidth(chgMinW)

            spOpts.isUp = upDay
            spOpts.color = nil
            spOpts.showRef = true
            spOpts.showArea = true
            spOpts.showDot = true
            spOpts.thickness = 1.4
            r._spark:Render(item.spark30, spOpts)
            r:Show()
        else
            r._rowData = nil
            r:Hide()
        end
    end
end

function H.renderSectors(view)
    local snap = view._snapshot
    if not snap or not snap.sectors then return end
    local card = view._sectorCard
    local maxSym = max(6, tonumber(snap.sectorMaxAbsPct) or 6)
    local halfStep = maxSym * 0.5
    local trackW = card._trackW or 120
    local halfW = trackW * 0.5
    local barH = card._barH or 5

    for i = 1, 8 do
        local r = card._rows[i]
        local sec = snap.sectors[i]
        if sec then
            r._secData = sec
            local pinned = (view.pinnedSector == sec.name)
            if pinned then
                H.setSolid(r._bg, C.COL.bgSelected)
                r._bg:Show()
            else
                r._bg:Hide()
            end

            r._nameFs:SetText(format("%s |cff%s(%d)|r", sec.fullName or sec.name, C.HEX.muted, sec.count or 0))
            local up = (sec.pct or 0) >= 0
            local frac = min(0.49, (abs(sec.pct or 0) / maxSym) * 0.5)
            local bw = max(2, floor(trackW * frac + 0.5))
            local bx = up and floor(halfW) or max(0, floor(halfW) - bw)
            local bar = r._track._bar
            bar:ClearAllPoints()
            bar:SetPoint("LEFT", r._track, "LEFT", bx, 0)
            bar:SetSize(bw, barH)
            H.setSolid(bar, up and C.COL.up or C.COL.down)
            bar:Show()

            r._valFs:SetText(H.fmtSigned(sec.pct, 2, "%"))
            H.setTextCol(r._valFs, up and C.COL.up or C.COL.down)
            r:Show()
        else
            r._secData = nil
            r:Hide()
        end
    end

    local showMid = card._showMidTicks
    if showMid == nil then showMid = (trackW >= 170) end
    local halfStr = (halfStep == floor(halfStep)) and format("%d", halfStep) or format("%.1f", halfStep)
    local ticks = card._scaleRow._ticks
    ticks[1]:SetText(format("-%d%%", maxSym))
    ticks[3]:SetText("0%")
    ticks[5]:SetText(format("+%d%%", maxSym))
    if showMid then
        ticks[2]:SetText("-" .. halfStr .. "%")
        ticks[2]:Show()
        ticks[4]:SetText("+" .. halfStr .. "%")
        ticks[4]:Show()
    else
        ticks[2]:Hide()
        ticks[4]:Hide()
    end
end

function H.renderBreadth(view)
    local snap = view._snapshot
    if not snap or not snap.breadth then return end
    local b = snap.breadth
    local card = view._breadthCard

    local adv = b.adv or b.advCount or 0
    local unch = b.unch or b.flatCount or 0
    local dec = b.dec or b.decCount or 0
    local totalTracked = b.totalTracked or (adv + unch + dec)
    local advPct = b.advPct or (totalTracked > 0 and (adv / totalTracked * 100.0) or 0)
    local unchPct = b.unchPct or b.flatPct or (totalTracked > 0 and (unch / totalTracked * 100.0) or 0)
    local decPct = b.decPct or max(0, 100.0 - advPct - unchPct)
    local adRatio = b.adRatio or (adv / max(1, dec))

    local badgeCol = adRatio >= 1.2 and C.COL.up or (adRatio <= 0.85 and C.COL.down or C.COL.textSecondary)
    card:SetTitle("Realm Breadth", format("A/D %.2f | %s Real Items", adRatio, H.fmtInt(totalTracked)))
    H.setTextCol(card.subtitleText, badgeCol)

    card._advFs:SetText(format("Adv %s (%.0f%%)", H.fmtInt(adv), advPct))
    card._unchFs:SetText(format("Flat %s (%.0f%%)", H.fmtInt(unch), unchPct))
    card._decFs:SetText(format("Dec %s (%.0f%%)", H.fmtInt(dec), decPct))

    local bar = card._bar
    local bw = max(40, card._barW or bar:GetWidth() or 260)
    local barH = card._barH or 8
    local useCnt = (adv + unch + dec) > 0
    H.layoutStacked3(
        bar, bar._segAdv, bar._segUnch, bar._segDec, bw, barH, "LEFT", 2,
        useCnt and adv or advPct,
        useCnt and unch or unchPct,
        useCnt and dec or decPct
    )

    local minis = card._minis
    if b.coreTotal and b.coreTotal > 0 then
        minis[1]._k:SetText(format("CORE %d A/D", b.coreTotal))
        minis[1]._v:SetText(format("|cff%s%d|r |cff%s/|r |cff%s%d|r", C.HEX.up, b.coreAdv or 0, C.HEX.muted, C.HEX.down, b.coreDec or 0))
    else
        minis[1]._k:SetText("REAL A/D")
        minis[1]._v:SetText(format("|cff%s%s|r |cff%s/|r |cff%s%s|r", C.HEX.up, H.fmtCompact(adv), C.HEX.muted, C.HEX.down, H.fmtCompact(dec)))
    end

    local hiCnt = b.newHighCount or b.highs30d or 0
    local loCnt = b.newLowCount or b.lows30d or 0
    local hiStr = hiCnt >= 1000 and H.fmtCompact(hiCnt) or format("%d", floor(hiCnt + 0.5))
    local loStr = loCnt >= 1000 and H.fmtCompact(loCnt) or format("%d", floor(loCnt + 0.5))
    minis[2]._k:SetText(format("%dD HI / LO", b.windowDays or 7))
    minis[2]._v:SetText(format("|cff%s%s|r |cff%s/|r |cff%s%s|r", C.HEX.up, hiStr, C.HEX.muted, C.HEX.down, loStr))

    minis[3]._k:SetText(b.maLabel1 or "> 7D AVG")
    minis[3]._v:SetText(format("%.1f%%", b.pctAboveSma20 or 0))

    local turn24 = b.azxTurnover24h or (type(b.turnover) == "table" and b.turnover.total24h) or 0
    minis[4]._v:SetText(H.fmtCompact(turn24) .. "g")
end

function H.renderCalendar(view)
    local snap = view._snapshot
    if not snap or not snap.calendar then return end
    local card = view._calendarCard
    local calSub = (snap.meta and snap.meta.calendarSubtitle) or "EU Server Time"
    card:SetTitle("Forever Economic Calendar", calSub)

    local activeSec = snap.security
    local vctx = view._verdictCtx or snap.verdictCtx or (activeSec and activeSec.verdictCtx)
    local primaryEvId = type(vctx) == "table" and vctx.eventId or nil
    for i = 1, 4 do
        local r = card._rows[i]
        local ev = snap.calendar[i]
        if ev then
            r._evData = ev
            local isLive = ev.isLive == true
            local isNext = (not isLive) and (ev.isNext == true)
            local matchKind = H.eventMatchesSec(ev, activeSec)
            local isPrimary = (matchKind ~= nil) and ((primaryEvId ~= nil and ev.id == primaryEvId) or (primaryEvId == nil and matchKind == "DIRECT"))
            r._matchKind = matchKind
            r._isPrimaryMatch = isPrimary
            if r._matchBorders then
                if matchKind then
                    H.positionMatchBorders(r._matchBorders, r, (isLive or isNext) and 5 or 2)
                    local mbCol = isPrimary and C.COL.amber or C.COL.accentMid
                    local mbAlpha = isPrimary and 0.78 or 0.42
                    for mb = 1, 4 do
                        H.setSolid(r._matchBorders[mb], mbCol, mbAlpha)
                        r._matchBorders[mb]:Show()
                    end
                else
                    for mb = 1, 4 do r._matchBorders[mb]:Hide() end
                end
            end

            if isLive then
                H.setSolid(r._nextBg, C.COL.upSoft, 0.55)
                H.setSolid(r._nextBar, C.COL.up)
                H.stylePill(r._nextPill, C.COL.upSoft, C.COL.upBorder, C.COL.up, "LIVE")
                H.setTextCol(r._cdFs, C.COL.up)
                r._nextBg:Show()
                r._nextBar:Show()
                r._nextPill:Show()
            elseif isNext then
                H.setSolid(r._nextBg, C.COL.bgNextRow)
                H.setSolid(r._nextBar, C.COL.sky)
                H.stylePill(r._nextPill, C.COL.nextSoft, C.COL.nextBorder, C.COL.sky, "NEXT")
                H.setTextCol(r._cdFs, C.COL.sky)
                r._nextBg:Show()
                r._nextBar:Show()
                r._nextPill:Show()
            else
                H.setTextCol(r._cdFs, C.COL.accentMid)
                r._nextBg:Hide()
                r._nextBar:Hide()
                r._nextPill:Hide()
            end
            r._dayFs:SetText(H.formatCalendarDay(ev, snap))
            r._cdFs:SetText(ev.countdown or "")
            r._titleFs:SetText(ev.title or "")
            r._noteFs:SetText(ev.note or "")

            local high = (ev.impact == "high")
            local onCol = high and C.COL.down or C.COL.amber
            H.setSolid(r._bars[1], onCol)
            H.setSolid(r._bars[2], onCol)
            H.setSolid(r._bars[3], high and onCol or C.COL.impOff)
            r._impFs:SetText(high and "HIGH" or "MED")
            H.setTextCol(r._impFs, onCol)
            r:Show()
        else
            r._evData = nil
            r._matchKind = nil
            r._isPrimaryMatch = false
            if r._matchBorders then
                for mb = 1, 4 do r._matchBorders[mb]:Hide() end
            end
            r:Hide()
        end
    end
end

---------------------------------------------------------------------------------------------------
-- 5. Public View Object Methods & M.Create(parent, opts)
---------------------------------------------------------------------------------------------------
function H.resolveSnapOpts(view)
    if type(view._snapshotOpts) == "table" then
        return view._snapshotOpts
    end
    local fn = view.opts and view.opts.getSnapshotOpts
    if type(fn) == "function" then
        local res = fn()
        if type(res) == "table" then return res end
    end
    return nil
end

function H.viewGetFrame(self)
    return self.frame
end

function H.viewShow(self)
    if self.frame then self.frame:Show() end
    if not self._laidOut then
        local w, h = self.frame:GetWidth(), self.frame:GetHeight()
        if w >= 100 and h >= 100 then
            H.layoutAll(self, w, h)
        end
    end
    if self._dirty or not self._snapshot then
        self:Render()
    end
end

function H.cleanupOnHide(view)
    if not view then return end
    H.hideOwnedTooltip()
    view.hoveredSector = nil
    local cc = view._chartCard
    if cc then
        local cp = cc._candlePane
        if cp then
            if cp._crossV then cp._crossV:Hide() end
            if cp._crossH then cp._crossH:Hide() end
            if cp._crossYPill then cp._crossYPill:Hide() end
            if cp._crossXPill then cp._crossXPill:Hide() end
        end
        H.clearLowerCrosshair(view)
    end
end

function H.onRootHide(frame)
    H.cleanupOnHide(frame and frame._gfView1)
end

function H.viewHide(self)
    H.cleanupOnHide(self)
    if self.frame then self.frame:Hide() end
end

function H.viewIsShown(self)
    return self.frame and self.frame.IsShown and self.frame:IsShown() and true or false
end

function H.viewLayout(self, w, h, skipRender)
    local nw = tonumber(w) or (self.frame and self.frame:GetWidth()) or 1280
    local nh = tonumber(h) or (self.frame and self.frame:GetHeight()) or 820
    if nw < 100 or nh < 100 then return end
    local changed = (not self._laidOut) or abs(nw - (self._lastW or 0)) >= 1 or abs(nh - (self._lastH or 0)) >= 1
    self._inLayout = true
    if self.frame and self.frame.SetSize then
        self.frame:SetSize(nw, nh)
    end
    H.layoutAll(self, nw, nh)
    self._inLayout = false
    if (not skipRender) and changed and self._snapshot then
        if self:IsShown() then
            self:Render()
        else
            self._dirty = true
        end
    end
end

function H.viewSetData(self, tickerOrItemID, tfKey, snapshotOpts)
    if type(tickerOrItemID) == "table" and tickerOrItemID.security and tickerOrItemID.chart then
        self._snapshot = tickerOrItemID
        self.ticker = tickerOrItemID.security.sym or self.ticker
        local snapTf = (tickerOrItemID.meta and tickerOrItemID.meta.tfKey) or tfKey
        if snapTf ~= nil then
            self.tfKey = H.normalizeTfKey(snapTf)
        end
        self._snapshotOpts = snapshotOpts
        self._dirty = false
    else
        if tickerOrItemID ~= nil then self.ticker = tickerOrItemID end
        if tfKey ~= nil then
            self.tfKey = H.normalizeTfKey(tfKey)
            self._tfUserOverride = true
        end
        if snapshotOpts ~= nil then self._snapshotOpts = snapshotOpts end
        self._snapshot = nil
        self._dirty = true
    end
    if self:IsShown() then
        self:Render()
    end
end

function H.viewInvalidate(self)
    self._snapshot = nil
    self._dirty = true
    local model = H.Model()
    if model and type(model.Invalidate) == "function" then
        model.Invalidate()
    end
end

function H.viewRender(self)
    if not self._laidOut then
        local w, h = self.frame:GetWidth(), self.frame:GetHeight()
        H.layoutAll(self, w >= 100 and w or 1280, h >= 100 and h or 820)
    end
    if self._dirty or not self._snapshot then
        local model = H.Model()
        if not model or type(model.BuildView1Snapshot) ~= "function" then return end
        local reqTf = self._tfUserOverride and self.tfKey or nil
        self._snapshot = model.BuildView1Snapshot(self.ticker or "LOTUS", reqTf, H.resolveSnapOpts(self))
        if self._snapshot and self._snapshot.meta and self._snapshot.meta.tfKey then
            if not self._tfUserOverride or not self.tfKey then
                self.tfKey = H.normalizeTfKey(self._snapshot.meta.tfKey)
            end
        end
        self._dirty = false
    end
    if not self._snapshot then return end

    H.renderIndices(self)
    H.renderHero(self)
    H.renderChart(self)
    H.renderSummary(self)
    H.renderMovers(self)
    H.renderSectors(self)
    H.renderBreadth(self)
    H.renderCalendar(self)
end

function H.onRootSizeChanged(frame, w, h)
    local view = frame._gfView1
    if not view or view._inLayout or not w or not h or w < 100 or h < 100 then return end
    if abs(w - (view._lastW or 0)) < 1 and abs(h - (view._lastH or 0)) < 1 then return end
    H.layoutAll(view, w, h)
    if view._snapshot and view:IsShown() then
        view:Render()
    end
end

function M.Create(parent, opts)
    local frame = CreateFrame("Frame", nil, parent)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -2)
    bg:SetAllPoints(frame)
    H.setSolid(bg, C.COL.bgCanvas)

    local view = {
        frame = frame,
        opts = type(opts) == "table" and opts or {},
        ticker = "LOTUS",
        tfKey = nil,
        _tfUserOverride = false,
        moverTab = "gainers",
        pinnedSector = nil,
        hoveredSector = nil,
        overlays = { sma20 = true, ema50 = true, bb = true, vwap = true },
        _snapshot = nil,
        _snapshotOpts = nil,
        _dirty = true,
        _laidOut = false,
        _inLayout = false,
        _lastW = 0,
        _lastH = 0,
        _candleOpts = {},
        _xTickIndices = {},
        _volOpts = {},
        _rsiArg = {},
        _rsiOpts = {},
        _macdArg = {},
        _macdOpts = {},
        _sparkOpts = {},
        _rangeOpts = {},
        _calTipLines = {},
        _calTipRows = { {}, {}, {}, {}, {} },
        _pillTipLines = {},
        _pillTipRows = { {}, {}, {}, {}, {}, {} },
        _moverFilterBuf = {},
        _swingBuf = {},
        _volCollapsed = false,
        _rsiCollapsed = false,
        _macdCollapsed = false,
        _userRsiMode = nil,
        _userMacdMode = nil,
        _wideShort = false,
        _trendTfKey = "1H",
        _trendData = nil,
        _verdictCtx = nil,
    }
    frame._gfView1 = view

    H.buildIndicesStrip(view)
    H.buildHeroCard(view)
    H.buildChartCard(view)
    H.buildSummaryCard(view)
    H.buildMoversCard(view)
    H.buildSectorCard(view)
    H.buildBreadthCard(view)
    H.buildCalendarCard(view)

    frame:SetScript("OnSizeChanged", H.onRootSizeChanged)
    frame:SetScript("OnHide", H.onRootHide)

    view._cleanupOnHide = H.cleanupOnHide
    view.GetFrame = H.viewGetFrame
    view.Show = H.viewShow
    view.Hide = H.viewHide
    view.IsShown = H.viewIsShown
    view.Layout = H.viewLayout
    view.SetData = H.viewSetData
    view.Render = H.viewRender
    view.Invalidate = H.viewInvalidate

    return view
end

return M
