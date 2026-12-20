-- MerchantMaster Goblin Finance Deep Dive View (Pure ASCII Lua 5.1)
-- Institutional multi-pane technical analysis desk:
--   Top Strip: 9 flagship ticker chips + dynamic item slot, TF pills (1H/4H/1D), Live AH / Offline clock badge
--   Center Stack (~71%): Active quote bar, OHLCV readout, 8 compact interactive indicator toggle pills,
--     and synchronized collapsible chart panes (Candles+BB+MA+Stepped Pivots, optional Volume, RSI, optional Stoch, MACD) + shared X-axis
--   Right Stack (~29%): Technical Rating gauge + 15-signal drawer, Pivot Points + NET FLIP + dynamic LAST cursor,
--     AH Ask Ladder & Reset Cost: ascending ask supply curve, up to 10 real ask tiers, and 6-tier buying reference strip.
-- Zero per-frame tick scripts, zero runtime frame allocations on Render/Layout, pure ASCII, Lua 5.1 safe.
local _, ns = ...

local M = {}
ns.GoblinFinanceDeepDive = M

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local ipairs, pairs, pcall, setmetatable = ipairs, pairs, pcall, setmetatable

local C = {
    TOPBAR_H = 38,
    CHART_HDR_H = 80,
    XAXIS_H = 20,
    AXIS_W = 74,
    RIGHT_CUSHION = 24,
    MOD_HDR_H = 26,
    PRIMARY_SYMS = { "TITAN", "LOTUS", "ARCN", "RORB", "DRMF" },
    SECONDARY_SYMS = { "EEAR", "MANA", "PLAG", "MSLV" },
    TF_ORDER = { "1H", "4H", "1D" },
    TF_LEGACY_MAP = {
        ["1H"]  = "1H",
        ["4H"]  = "4H",
        ["1D"]  = "1D",
        ["15m"] = "1H",
        ["24H"] = "1H",
        ["1W"]  = "1D",
        ["7D"]  = "1D",
        ["1M"]  = "1D",
        ["3M"]  = "1D",
        ["ALL"] = "1D",
    },
    TIME_TICK_SLOTS = 8,
    LEGEND_DEFS = {
        { key = "ema9",   label = "EMA9",   swatch = { 1.000, 0.596, 0.000, 1.00 }, tip = "Toggle EMA(9) fast trend curve" },
        { key = "ema21",  label = "EMA21",  swatch = { 0.161, 0.384, 1.000, 1.00 }, tip = "Toggle EMA(21) medium trend curve" },
        { key = "sma50",  label = "SMA50",  swatch = { 0.729, 0.408, 0.784, 1.00 }, tip = "Toggle SMA(50) baseline trend curve (requires >= 50 bars)" },
        { key = "bb",     label = "BB",     swatch = { 0.498, 0.635, 0.788, 1.00 }, tip = "Toggle Bollinger Bands envelope" },
        { key = "rsi",    label = "RSI",    swatch = { 0.847, 0.706, 0.996, 1.00 }, tip = "Show or collapse RSI(14) oscillator pane" },
        { key = "stoch",  label = "STOCH",  swatch = { 0.161, 0.714, 0.965, 1.00 }, tip = "Show or collapse Stochastic(14,3,3) pane (collapsed by default; still scored in Signals)" },
        { key = "macd",   label = "MACD",   swatch = { 0.161, 0.384, 1.000, 1.00 }, tip = "Show or collapse MACD(12,26,9) pane" },
        { key = "pivots", label = "PIVOTS", swatch = { 0.965, 0.765, 0.263, 1.00 }, tip = "Toggle stepped session pivot levels" },
    },
    BIAS_LABELS = {
        RAID_DEMAND     = "Raid Demand",
        DMF_DEMAND      = "DMF Turn-In Demand",
        SEASONAL_DEMAND = "Holiday Demand",
        WEEKEND_DEMAND  = "Weekend Demand",
    },
    GAUGE_ZONES = {
        { idx = 0, text = "Strong Sell", actCol = { 0.965, 0.427, 0.467, 1.0 }, dimCol = { 0.769, 0.439, 0.471, 1.0 } },
        { idx = 1, text = "Sell",        actCol = { 0.937, 0.514, 0.514, 1.0 }, dimCol = { 0.710, 0.478, 0.494, 1.0 } },
        { idx = 2, text = "Neutral",     actCol = { 0.800, 0.835, 0.898, 1.0 }, dimCol = { 0.541, 0.580, 0.659, 1.0 } },
        { idx = 3, text = "Buy",         actCol = { 0.345, 0.780, 0.737, 1.0 }, dimCol = { 0.310, 0.651, 0.616, 1.0 } },
        { idx = 4, text = "Strong Buy",  actCol = { 0.149, 0.890, 0.690, 1.0 }, dimCol = { 0.267, 0.722, 0.596, 1.0 } },
    },
    COL = {
        bgApp       = { 0.051, 0.063, 0.090, 1.00 }, -- #0D1017
        bgCanvas    = { 0.075, 0.090, 0.133, 1.00 }, -- #131722
        bgPanel     = { 0.086, 0.102, 0.145, 1.00 }, -- #161A25
        bgHeader    = { 0.082, 0.098, 0.141, 1.00 }, -- #151924
        bgModHdr    = { 0.102, 0.122, 0.173, 1.00 }, -- #1A1F2C
        bgElevated  = { 0.110, 0.133, 0.200, 1.00 }, -- #1C2233
        bgRecess    = { 0.067, 0.082, 0.125, 1.00 }, -- #111520
        bgSubCard   = { 0.071, 0.086, 0.133, 1.00 }, -- #121622
        bgPill      = { 0.098, 0.118, 0.169, 1.00 }, -- #191E2B
        bgPillMini  = { 0.086, 0.102, 0.149, 1.00 }, -- #161A26
        bgPillOff   = { 0.071, 0.086, 0.129, 1.00 }, -- #121621
        bgHover     = { 0.141, 0.165, 0.231, 1.00 }, -- #242A3B
        bgActive    = { 0.114, 0.176, 0.349, 1.00 }, -- #1D2D59
        bgBadge     = { 0.137, 0.161, 0.227, 1.00 }, -- #23293A
        bgLivePill    = { 0.071, 0.157, 0.161, 1.00 }, -- #122829
        bgOfflinePill = { 0.102, 0.125, 0.173, 1.00 }, -- #1A202C
        offlineBorder = { 0.341, 0.420, 0.549, 1.00 }, -- #576B8C
        offlineText   = { 0.678, 0.761, 0.886, 1.00 }, -- #ADC2E2
        offlineDot    = { 0.514, 0.616, 0.769, 1.00 }, -- #839DC4
        borderHard     = { 0.165, 0.180, 0.224, 1.00 }, -- #2A2E39
        borderSoft     = { 0.122, 0.141, 0.200, 1.00 }, -- #1F2433
        borderPill     = { 0.145, 0.169, 0.231, 1.00 }, -- #252B3B
        borderChipPrim = { 0.205, 0.240, 0.325, 1.00 }, -- #343D53
        borderChipMini = { 0.175, 0.205, 0.280, 1.00 }, -- #2D3447
        borderCtrl     = { 0.188, 0.220, 0.306, 1.00 }, -- #30384E
        textPrimary = { 0.894, 0.910, 0.941, 1.00 }, -- #E4E8F0
        textWhite   = { 1.000, 1.000, 1.000, 1.00 }, -- #FFFFFF
        textSec     = { 0.620, 0.651, 0.722, 1.00 }, -- #9EA6B8
        textMuted   = { 0.541, 0.580, 0.659, 1.00 }, -- #8A94A8
        textName    = { 0.745, 0.776, 0.839, 1.00 }, -- #BEC6D6
        bull        = { 0.149, 0.651, 0.604, 1.00 }, -- #26A69A
        bullBright  = { 0.000, 0.831, 0.612, 1.00 }, -- #00D49C
        bullDot     = { 0.000, 0.902, 0.675, 1.00 }, -- #00E6AC
        bullDark    = { 0.094, 0.482, 0.443, 1.00 }, -- #187B71
        bullBg      = { 0.086, 0.224, 0.216, 1.00 }, -- #163937
        bullText    = { 0.369, 0.941, 0.878, 1.00 }, -- #5EF0E0
        bullPx      = { 0.180, 0.769, 0.714, 1.00 }, -- #2EC4B6
        bear        = { 0.937, 0.325, 0.314, 1.00 }, -- #EF5350
        bearDark    = { 0.690, 0.180, 0.196, 1.00 }, -- #B02E32
        bearBg      = { 0.251, 0.110, 0.133, 1.00 }, -- #401C22
        bearText    = { 0.980, 0.537, 0.529, 1.00 }, -- #FA8987
        bearPx      = { 0.953, 0.424, 0.412, 1.00 }, -- #F36C69
        cobalt      = { 0.161, 0.384, 1.000, 1.00 }, -- #2962FF
        cobaltText  = { 0.608, 0.706, 1.000, 1.00 }, -- #9BB4FF
        orange      = { 1.000, 0.596, 0.000, 1.00 }, -- #FF9800
        rsiViolet   = { 0.847, 0.706, 0.996, 1.00 }, -- #D8B4FE
        rsiSmaGold  = { 0.910, 0.745, 0.353, 1.00 }, -- #E8BE5A
        stochSky    = { 0.161, 0.714, 0.965, 1.00 }, -- #29B6F6
        gold        = { 0.965, 0.765, 0.263, 1.00 }, -- #F6C343
        goldBg      = { 0.220, 0.184, 0.094, 1.00 }, -- #382F18
        goldBorder  = { 0.522, 0.416, 0.145, 1.00 }, -- #856A25
        neutBar     = { 0.396, 0.431, 0.510, 1.00 }, -- #656E82
        trackBg     = { 0.133, 0.153, 0.212, 1.00 }, -- #222736
        pivRowLift  = { 1.000, 1.000, 1.000, 0.025 },
        pivRowGold  = { 0.965, 0.765, 0.263, 0.085 },
        rowSep      = { 1.000, 1.000, 1.000, 0.040 },
        obAskCum    = { 0.937, 0.325, 0.314, 0.12 },
        obAskQty    = { 0.937, 0.325, 0.314, 0.28 },
        obAskEdge   = { 0.937, 0.325, 0.314, 0.85 },
        obFeeCum    = { 0.965, 0.765, 0.263, 0.12 },
        obFeeQty    = { 0.965, 0.765, 0.263, 0.26 },
        obFeeEdge   = { 0.965, 0.765, 0.263, 0.88 },
        obBelowCum  = { 0.149, 0.651, 0.604, 0.13 },
        obBelowQty  = { 0.149, 0.651, 0.604, 0.28 },
        obBelowEdge = { 0.149, 0.651, 0.604, 0.88 },
        crossSync   = { 0.886, 0.910, 0.941, 0.34 },
        gridV       = { 0.580, 0.639, 0.722, 0.10 },
    },
    HEX = {
        primary = "e4e8f0",
        sec     = "9ea6b8",
        muted   = "8a94a8",
        bull    = "26a69a",
        bullHi  = "00e6ac",
        cyan    = "5ef0e0",
        bear    = "f26d70",
        bearHi  = "ff8a88",
        orange  = "ff9800",
        gold    = "e8be5a",
        sky     = "29b6f6",
        cobalt  = "6b9aff",
        violet  = "d8b4fe",
    },
}

C.DEFAULT_PIV_COL_X = { 2, 180, 265, 338 }
C.FIXED_SYM_MAP = {}
for i = 1, #C.PRIMARY_SYMS do C.FIXED_SYM_MAP[C.PRIMARY_SYMS[i]] = true end
for i = 1, #C.SECONDARY_SYMS do C.FIXED_SYM_MAP[C.SECONDARY_SYMS[i]] = true end

local EMPTY_TBL = {}
local H = {}
local V = {}
V.__index = V

---------------------------------------------------------------------------------------------------
-- 1. Pure Helpers, Formatting & Pooled UI Primitives
---------------------------------------------------------------------------------------------------
local CH = ns.GoblinFinanceCharts

function H.charts()
    return ns.GoblinFinanceCharts
end

function H.model()
    return ns.GoblinFinanceModel
end

H.clamp = CH.Clamp

function H.unpackCol(col, aOv)
    return CH.UnpackCol(col, C.COL.textWhite, aOv)
end

function H.setSolid(tex, col, aOv)
    CH.SetSolid(tex, col, aOv, C.COL.textWhite)
end

function H.setTextCol(fs, col, aOv)
    CH.SetTextColor(fs, col, aOv, C.COL.textWhite)
end

H.applyFont = CH.ApplyFont
H.asset = CH.AssetPath
H.setLine = CH.SetLine

function H.createLine(parent, layer, sub)
    if type(parent.CreateLine) == "function" then
        local ln = parent:CreateLine(nil, layer or "OVERLAY", nil, sub or 2)
        ln._isLine = true
        ln:Hide()
        return ln
    end
    local tx = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 2)
    tx._isLine = false
    tx:Hide()
    return tx
end

H.mkFs = CH.MakeFS

function H.createPill(parent, kind, layer, sub)
    local f = CreateFrame(kind or "Frame", nil, parent)
    local bg, brd = CH.CreatePillTextures(f, layer or "BACKGROUND", sub or 1, layer or "BORDER", (sub or 1) + 1)
    f._bg = bg
    f._brd = brd
    return f
end

function H.stylePill(f, bgCol, brdCol)
    if not f then return end
    if f._bg then
        local r, g, b, a = H.unpackCol(bgCol or C.COL.bgPill)
        if f._bg.SetVertexColor then f._bg:SetVertexColor(r, g, b, a) end
    end
    if f._brd then
        if brdCol then
            local r, g, b, a = H.unpackCol(brdCol)
            if f._brd.SetVertexColor then f._brd:SetVertexColor(r, g, b, a) end
            f._brd:Show()
        else
            f._brd:Hide()
        end
    end
end

function H.estTextW(fs, rawStr, size)
    local clean = tostring(rawStr or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local est = #clean * (size or 10) * 0.57
    local sw = (fs and fs.GetStringWidth) and tonumber(fs:GetStringWidth()) or 0
    return max(est, sw or 0)
end

function H.fmtPx(v)
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "--" end
    local an = abs(n)
    if an > 0 and an < 0.05 then
        if an < 0.00005 then n = 0 end
        return format("%.4f", n)
    elseif an > 0 and an < 0.25 then
        if an < 0.0005 then n = 0 end
        return format("%.3f", n)
    end
    if an < 0.005 then n = 0 end
    return format("%.2f", n)
end

H.fmtGold = CH.FormatAdaptiveGold
H.fmtTickerGold = CH.FormatAdaptiveGold
H.fmtSign = CH.FormatSigned

function H.fmtInt(v)
    return CH.FormatInt(v, "0", "--")
end

function H.fmtResetGold(v)
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "--" end
    local an = abs(n)
    if an >= 1000000 then
        return format("%.1fmg", n / 1000000)
    elseif an >= 1000 then
        return format("%.1fkg", n / 1000)
    elseif an > 0 and an < 0.05 then
        if an < 0.00005 then n = 0 end
        return format("%.4fg", n)
    elseif an > 0 and an < 0.25 then
        if an < 0.0005 then n = 0 end
        return format("%.3fg", n)
    elseif an > 0 and an < 1.0 then
        if an < 0.005 then n = 0 end
        return format("%.2fg", n)
    end
    if an < 0.05 then n = 0 end
    return format("%.1fg", n)
end

function H.fmtRefGold(v)
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge or n <= 0 then return "--" end
    if n < 0.01 then
        return format("%dc", max(1, floor(n * 10000 + 0.5)))
    elseif n < 0.05 then
        return format("%.4fg", n)
    elseif n < 0.25 then
        return format("%.3fg", n)
    elseif n >= 1000 then
        return format("%.1fkg", n / 1000)
    end
    return format("%.2fg", n)
end

function H.resolveAhNet(snap)
    local meta = snap and snap.meta
    local net = meta and tonumber(meta.ahNet)
    if net and net == net and net ~= math.huge and net > 0 and net <= 1.0 then
        return net
    end
    local ob = snap and snap.orderBook
    local obNet = ob and tonumber(ob.ahNet)
    if obNet and obNet == obNet and obNet ~= math.huge and obNet > 0 and obNet <= 1.0 then
        return obNet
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

function H.computeXTickIndices(view, snap)
    local out = view._xTickIndices
    if not out then out = {}; view._xTickIndices = out end
    local bars = snap and snap.bars
    local n = bars and #bars or 0
    if n < 2 then
        for i = #out, 1, -1 do out[i] = nil end
        return out, 0
    end
    local cw = view._centerW or 900
    local plotL = 8
    local plotR = max(plotL + 40, cw - C.AXIS_W)
    local startX, stepX = H.charts().ComputeBarGeometry(plotL, plotR, C.RIGHT_CUSHION, n)
    local maxSlots = C.TIME_TICK_SLOTS
    local wantTicks = min(maxSlots, n, max(2, floor((n * stepX) / 76)))
    local startIdx = (n >= 20) and max(1, floor(n * 0.06)) or 1
    local prevIdx = 0
    local prevX = -9999
    local lastBarX = startX + (n - 0.5) * stepX
    local cnt = 0
    for i = 1, wantTicks do
        local isLast = (i == wantTicks)
        local bIdx
        if isLast then
            bIdx = n
        elseif wantTicks <= 2 then
            bIdx = startIdx
        else
            bIdx = floor(startIdx + ((i - 1) * (n - startIdx)) / (wantTicks - 1) + 0.5)
        end
        bIdx = H.clamp(bIdx, 1, n)
        local cx = startX + (bIdx - 0.5) * stepX
        local tooClosePrev = (bIdx == prevIdx) or ((not isLast) and (cx - prevX) < 56)
        local tooCloseLast = (not isLast) and (lastBarX - cx) < 62
        if bars[bIdx] and (isLast or (not tooClosePrev and not tooCloseLast)) then
            prevIdx = bIdx
            prevX = cx
            cnt = cnt + 1
            out[cnt] = bIdx
        end
    end
    for i = cnt + 1, #out do out[i] = nil end
    return out, cnt
end

function H.normTfKey(tfKey)
    if type(tfKey) ~= "string" then return "1H" end
    return C.TF_LEGACY_MAP[tfKey] or "1H"
end

function H.shortVerdict(txt)
    local s = tostring(txt or "NEUTRAL"):upper()
    if s == "STRONG BUY" then return "S.BUY"
    elseif s == "STRONG SELL" then return "S.SELL"
    elseif s == "NEUTRAL" then return "NEUT"
    end
    return s
end

function H.cleanNegZeroStr(s)
    local str = tostring(s or "--")
    if str == "-0.00" then return "0.00"
    elseif str == "-0.000" then return "0.000"
    elseif str == "-0.0000" then return "0.0000"
    elseif str == "-0.0" then return "0.0"
    elseif str == "-0" then return "0"
    elseif str == "-0.00g" then return "0.00g"
    elseif str == "-0.000g" then return "0.000g"
    elseif str == "-0.0000g" then return "0.0000g"
    elseif str == "-0.0%" then return "0.0%"
    elseif str == "-0.00%" then return "0.00%"
    end
    return str
end

function H.truncText(s, maxLen)
    local str = tostring(s or "")
    if #str <= maxLen then return str end
    return string.sub(str, 1, max(1, maxLen - 2)) .. ".."
end

function H.fmtServerHHMM(ts)
    local fn = _G.date or (os and os.date)
    if type(fn) == "function" and tonumber(ts) then
        local ok, tbl = pcall(fn, "!*t", ts)
        if ok and type(tbl) == "table" and tbl.hour and tbl.min then
            return format("%02d:%02d ST", tbl.hour, tbl.min)
        end
    end
    return "--:-- ST"
end

function H.factionAhLabel(econKey)
    local s = tostring(econKey or ""):lower()
    if s:find("horde", 1, true) then return "HORDE AH"
    elseif s:find("alliance", 1, true) then return "ALLIANCE AH"
    elseif s:find("neutral", 1, true) then return "NEUTRAL AH" end
    return "FOREVER AH"
end

function H.effectiveTfKey(view, snap)
    local meta = snap and snap.meta
    local sec = snap and snap.security
    if meta then
        if type(meta.effTfKey) == "string" and meta.effTfKey ~= "" then
            return H.normTfKey(meta.effTfKey)
        end
        if type(meta.tfFallbackKey) == "string" and meta.tfFallbackKey ~= "" then
            return H.normTfKey(meta.tfFallbackKey)
        end
        if meta.tfFallbackFrom then
            if type(meta.tfKey) == "string" and meta.tfKey ~= meta.tfFallbackFrom then
                return H.normTfKey(meta.tfKey)
            end
            if type(meta.tfLabel) == "string" then
                local lblTf = meta.tfLabel:match("Real%s+(%w+)")
                if lblTf then return H.normTfKey(lblTf) end
            end
            if sec and type(sec.hourlyReal) == "table" and #sec.hourlyReal >= 2 then
                return "1H"
            end
            return "1D"
        end
        if type(meta.tfKey) == "string" and meta.tfKey ~= "" then
            return H.normTfKey(meta.tfKey)
        end
    end
    return H.normTfKey(view and view._tfKey)
end

function H.isSpotOnlySnap(snap)
    if not snap then return false end
    local sec = snap.security
    local meta = snap.meta
    if (sec and sec.dataMode == "spot_only") or (meta and meta.dataMode == "spot_only") then
        return true
    end
    return (not snap.bars) or (#snap.bars < 2)
end

function H.hasVariableVol(snap)
    if not snap or H.isSpotOnlySnap(snap) then return false end
    if snap.panes and snap.panes.hasVarVol ~= nil then
        return snap.panes.hasVarVol == true
    end
    if snap.panes and snap.panes.volume and snap.panes.volume.hasVarVol ~= nil then
        return snap.panes.volume.hasVarVol == true
    end
    if snap.security and snap.security.hasRealVarVol ~= nil then
        return snap.security.hasRealVarVol == true
    end
    local bars = snap.bars
    if type(bars) ~= "table" or #bars < 2 then return false end
    local v0 = tonumber(bars[1] and bars[1].volume)
    for i = 2, #bars do
        local vi = tonumber(bars[i] and bars[i].volume)
        if vi and v0 and abs(vi - v0) > 1e-6 then
            return true
        end
    end
    return false
end

function H.compactLiveEventTitle(ev)
    if type(ev) ~= "table" then return nil end
    local id = ev.id or ""
    local ttl = tostring(ev.title or "")
    if id == "prime_raid_night" then
        return "Prime Raid"
    elseif id == "darkmoon_faire" then
        local loc = ttl:match("%(([^%)]+)%)")
        return loc and ("DMF (" .. loc .. ")") or "DMF"
    elseif id == "winter_veil" then
        return "Winter Veil"
    elseif id == "tier1_launch" then
        return "Tier 1 Launch"
    elseif id == "weekly_reset" then
        return "Weekly Reset"
    elseif id == "stv_fishing" then
        return "STV Fishing"
    end
    return ttl
end

function H.isPivotTightSpread(snap)
    local pt = snap and snap.pivotTable
    local pPrice = snap and snap.panes and snap.panes.price
    local sp = (pt and tonumber(pt.spreadPct)) or (pPrice and tonumber(pPrice.spreadPct))
    if sp == nil then
        local pivC = (pt and pt.classic) or (pPrice and pPrice.activePivots and pPrice.activePivots.classic)
        if type(pivC) == "table" and tonumber(pivC.P) and tonumber(pivC.P) > 0 and tonumber(pivC.R1) and tonumber(pivC.S1) then
            sp = ((tonumber(pivC.R1) - tonumber(pivC.S1)) / tonumber(pivC.P)) * 100.0
        end
    end
    return (sp ~= nil) and (sp < 0.5)
end

function H.showTip(owner, title, body)
    local gt = _G.GameTooltip
    if not gt or not gt.SetOwner then return end
    H._tipOwner = owner
    gt:SetOwner(owner, "ANCHOR_RIGHT")
    if gt.ClearLines then gt:ClearLines() end
    if gt.AddLine then
        gt:AddLine(tostring(title or ""), 0.90, 0.93, 0.98)
        if body and body ~= "" then
            gt:AddLine(tostring(body), 0.65, 0.70, 0.80, true)
        end
    end
    if gt.Show then gt:Show() end
end

function H.hideTip()
    H._tipOwner = nil
    local gt = _G.GameTooltip
    if gt and gt.Hide then gt:Hide() end
end

function H.hideOwnedTip()
    local owned = H._tipOwner
    if not owned then return end
    H._tipOwner = nil
    local gt = _G.GameTooltip
    if not (gt and gt.Hide) then return end
    if type(gt.GetOwner) == "function" then
        local ok, cur = pcall(gt.GetOwner, gt)
        if ok and cur ~= nil and cur ~= owned then
            return
        end
    end
    gt:Hide()
end

function H.cleanupOnHide(view)
    if not view then return end
    H.hideOwnedTip()
    view._hoverIdx = nil
    local pp = view._pPrice
    if pp then
        if pp._crossV then pp._crossV:Hide() end
        if pp._crossH then pp._crossH:Hide() end
        if pp._crossYPill then pp._crossYPill:Hide() end
        if pp._crossXPill then pp._crossXPill:Hide() end
    end
    H.renderCrosshairSync(view, view._snap, nil)
end

function H.onRootHide(frame)
    H.cleanupOnHide(frame and frame._gfDeepDive)
end

function H.resolveSnapOpts(view)
    if type(view._snapshotOpts) == "table" then
        return view._snapshotOpts
    end
    if type(view._opts.getSnapshotOpts) == "function" then
        local ok, o = pcall(view._opts.getSnapshotOpts)
        if ok and type(o) == "table" then return o end
    end
    return nil
end

function H.ensureSnapshot(view)
    if view._snap and not view._dirty then
        return view._snap
    end
    local mdl = H.model()
    if not mdl or type(mdl.BuildDeepDiveSnapshot) ~= "function" then
        return nil
    end
    local tfKey = H.normTfKey(view._tfKey)
    view._tfKey = tfKey
    local snap = mdl.BuildDeepDiveSnapshot(view._ticker or "TITAN", tfKey, H.resolveSnapOpts(view))
    view._snap = snap
    view._dirty = false
    return snap
end

---------------------------------------------------------------------------------------------------
-- 2. Static Click / Hover Handlers (Zero Per-Render Closures)
---------------------------------------------------------------------------------------------------
function H.onTickerClick(btn)
    local view = btn._view
    local sym = btn._sym
    if not view or not sym then return end
    view._ticker = sym
    view._hoverIdx = nil
    view._dirty = true
    view:Render()
    if type(view._opts.onSelectTicker) == "function" then
        view._opts.onSelectTicker(sym)
    end
end

function H.onTickerEnter(btn)
    if not btn._active then
        H.stylePill(btn, C.COL.bgHover, C.COL.borderCtrl)
    end
    if btn._tipName then
        H.showTip(btn, btn._sym .. " - " .. btn._tipName, btn._tipBody or "1D change shown. Click to switch technical analysis chart.")
    end
end

function H.onTickerLeave(btn)
    if not btn._active then
        H.stylePill(btn, btn._isMini and C.COL.bgPillMini or C.COL.bgPill, btn._isMini and C.COL.borderChipMini or C.COL.borderChipPrim)
    end
    H.hideTip()
end

function H.onTfClick(btn)
    local view = btn._view
    local tfKey = H.normTfKey(btn._tfKey)
    if not view or not tfKey then return end
    local hasFb = view._snap and view._snap.meta and view._snap.meta.tfFallbackFrom ~= nil
    if view._tfKey == tfKey and not hasFb then return end
    view._tfKey = tfKey
    view._hoverIdx = nil
    view._dirty = true
    view:Render()
end

function H.onTfEnter(btn)
    if not btn._active then
        H.stylePill(btn, C.COL.bgHover, nil)
        H.setTextCol(btn._txt, C.COL.textPrimary)
    end
    if btn._tipTitle then
        H.showTip(btn, btn._tipTitle, btn._tipBody)
    end
end

function H.onTfLeave(btn)
    if not btn._active then
        H.stylePill(btn, C.COL.bgRecess, nil)
        H.setTextCol(btn._txt, C.COL.textSec)
    end
    H.hideTip()
end

function H.isPaneWarmed(paneData, barsHave, barsNeed)
    if paneData and paneData.isWarmed ~= nil then
        return paneData.isWarmed == true
    end
    return barsHave >= barsNeed
end

function H.isSubPaneShown(view, snap, key)
    if not view or not view._vis then return false end
    if view._vis[key] == false then return false end
    if key == "stoch" then return view._vis.stoch == true end
    if view._userVisOverride and view._userVisOverride[key] then
        return view._vis[key] == true
    end
    local compactOrWide = (view._wideShort == true) or ((view._chartStackH or 400) < 380)
    if compactOrWide and snap then
        local bars = snap.bars
        local nBars = type(bars) == "table" and #bars or 0
        if key == "macd" then
            local pMacd = snap.panes and snap.panes.macd
            local macdNeed = (pMacd and tonumber(pMacd.barsNeed)) or 34
            local macdHave = (pMacd and tonumber(pMacd.barsHave)) or nBars
            if not H.isPaneWarmed(pMacd, macdHave, macdNeed) then return false end
        elseif key == "rsi" then
            local pRsi = snap.panes and snap.panes.rsi
            local rsiHave = (pRsi and tonumber(pRsi.barsHave)) or nBars
            if not H.isPaneWarmed(pRsi, rsiHave, 15) then return false end
        end
    end
    return view._vis[key] ~= false
end

function H.onLegendClick(btn)
    local view = btn._view
    local key = btn._key
    if not view or not key then return end
    local snap = H.ensureSnapshot(view)
    if not view._userVisOverride then view._userVisOverride = {} end
    local wasShown
    if key == "rsi" or key == "stoch" or key == "macd" then
        wasShown = H.isSubPaneShown(view, snap, key)
    else
        wasShown = (view._vis[key] == true)
    end
    view._userVisOverride[key] = true
    view._vis[key] = not wasShown
    if snap then
        if key == "rsi" or key == "stoch" or key == "macd" then
            H.layoutChartPanes(view, snap)
        end
        H.renderChartHeader(view, snap, view._hoverIdx or #snap.bars)
        H.renderChartStack(view, snap)
    end
end

function H.onLegendEnter(btn)
    H.stylePill(btn, C.COL.bgHover, C.COL.borderCtrl)
    if btn._tip then H.showTip(btn, btn._label, btn._tip) end
end

function H.onLegendLeave(btn)
    local view = btn._view
    local on = false
    if view then
        if btn._key == "rsi" or btn._key == "stoch" or btn._key == "macd" then
            on = H.isSubPaneShown(view, view._snap, btn._key)
        else
            on = (view._vis[btn._key] == true)
        end
    end
    H.stylePill(btn, on and C.COL.bgPill or C.COL.bgPillOff, on and C.COL.borderPill or C.COL.borderSoft)
    H.hideTip()
end

function H.onSignalsToggleClick(btn)
    local view = btn._view
    if not view then return end
    view._signalsOpen = not view._signalsOpen
    local snap = H.ensureSnapshot(view)
    if snap then
        H.renderRatingCard(view, snap)
    end
end

function H.onSignalsToggleEnter(btn)
    local view = btn._view
    if view and not view._signalsOpen then
        H.stylePill(btn, C.COL.bgHover, C.COL.cobaltText)
    end
end

function H.onSignalsToggleLeave(btn)
    local view = btn._view
    if view then
        if view._signalsOpen then
            H.stylePill(btn, C.COL.bgActive, C.COL.cobalt)
        else
            H.stylePill(btn, C.COL.bgSubCard, C.COL.borderCtrl)
        end
    end
end

function H.onCandleHover(view, barIdx)
    local snap = view._snap
    if not snap or not snap.bars or not snap.bars[barIdx] then return end
    view._hoverIdx = barIdx
    H.renderChartHeader(view, snap, barIdx)
    H.renderCrosshairSync(view, snap, barIdx)
    H.renderSubPaneLegends(view, snap, barIdx)
end

function H.onCandleLeave(view)
    local snap = view._snap
    view._hoverIdx = nil
    H.renderCrosshairSync(view, snap, nil)
    if snap and snap.bars then
        H.renderChartHeader(view, snap, #snap.bars)
        H.renderSubPaneLegends(view, snap, #snap.bars)
    end
end

function H.onRefBoxEnter(box)
    H.stylePill(box, C.COL.bgHover, C.COL.borderCtrl)
    if box._tipTitle then
        H.showTip(box, box._tipTitle, box._tipBody)
    end
end

function H.onRefBoxLeave(box)
    H.stylePill(box, C.COL.bgRecess, C.COL.borderPill)
    H.hideTip()
end

function H.onInfoEnter(f)
    if f._hoverBg then
        H.stylePill(f, f._hoverBg, f._hoverBrd or C.COL.borderCtrl)
    end
    if f._tipTitle then
        H.showTip(f, f._tipTitle, f._tipBody)
    end
end

function H.onInfoLeave(f)
    if f._restBg then
        H.stylePill(f, f._restBg, f._restBrd)
    end
    H.hideTip()
end

function H.onAltTfClick(btn)
    local view = btn._view
    local tfKey = btn._altTfKey and H.normTfKey(btn._altTfKey) or nil
    if not view or not tfKey or view._tfKey == tfKey then return end
    view._tfKey = tfKey
    view._hoverIdx = nil
    view._dirty = true
    view:Render()
end

---------------------------------------------------------------------------------------------------
-- 3. One-Time Widget Builders (Called ONLY from M.Create)
---------------------------------------------------------------------------------------------------
function H.makeModHeader(parent, title)
    local hdr = CreateFrame("Frame", nil, parent)
    hdr:SetHeight(C.MOD_HDR_H)
    local bg = hdr:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(hdr)
    H.setSolid(bg, C.COL.bgModHdr)
    local sep = hdr:CreateTexture(nil, "ARTWORK", nil, 1)
    sep:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
    sep:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    sep:SetHeight(1)
    H.setSolid(sep, C.COL.borderSoft)
    local ttl = H.mkFs(hdr, 9.5, "semibold", "LEFT", C.COL.textPrimary)
    ttl:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    ttl:SetText(title)
    hdr._title = ttl
    return hdr
end

function H.buildTopBar(view)
    local bar = CreateFrame("Frame", nil, view.frame)
    local bg = bar:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(bar)
    H.setSolid(bg, C.COL.bgPanel)
    local sep = bar:CreateTexture(nil, "ARTWORK", nil, 1)
    sep:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
    sep:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    sep:SetHeight(1)
    H.setSolid(sep, C.COL.borderHard)
    view._topBar = bar

    -- 5 Primary Ticker Pills + 1 Dynamic Custom Item Slot
    view._primChips = {}
    for i = 1, #C.PRIMARY_SYMS + 1 do
        local btn = H.createPill(bar, "Button", "BACKGROUND", 2)
        btn._view = view
        btn._isMini = false
        btn._isDynamic = (i == #C.PRIMARY_SYMS + 1)
        btn._sym = C.PRIMARY_SYMS[i]
        H.stylePill(btn, C.COL.bgPill, C.COL.borderChipPrim)
        local symFs = H.mkFs(btn, 9.5, "semibold", "LEFT", C.COL.textPrimary)
        symFs:SetPoint("LEFT", btn, "LEFT", 6, 0)
        local pxFs = H.mkFs(btn, 9, "regular", "LEFT", C.COL.textName)
        pxFs:SetPoint("LEFT", symFs, "RIGHT", 4, 0)
        local chgPill = H.createPill(btn, "Frame", "ARTWORK", 1)
        chgPill:SetHeight(16)
        chgPill:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        local chgFs = H.mkFs(chgPill, 8.5, "semibold", "CENTER", C.COL.bull)
        chgFs:SetPoint("CENTER", chgPill, "CENTER", 0, 0)
        btn._symFs = symFs
        btn._pxFs = pxFs
        btn._chgPill = chgPill
        btn._chgFs = chgFs
        btn:SetScript("OnClick", H.onTickerClick)
        btn:SetScript("OnEnter", H.onTickerEnter)
        btn:SetScript("OnLeave", H.onTickerLeave)
        view._primChips[i] = btn
    end

    local sepM = bar:CreateTexture(nil, "ARTWORK", nil, 1)
    sepM:SetSize(1, 18)
    H.setSolid(sepM, C.COL.borderHard)
    view._topSepM = sepM

    -- 4 Secondary Mini Ticker Chips
    view._secChips = {}
    for i = 1, #C.SECONDARY_SYMS do
        local btn = H.createPill(bar, "Button", "BACKGROUND", 2)
        btn._view = view
        btn._isMini = true
        btn._sym = C.SECONDARY_SYMS[i]
        H.stylePill(btn, C.COL.bgPillMini, C.COL.borderChipMini)
        local symFs = H.mkFs(btn, 9, "semibold", "LEFT", C.COL.textName)
        symFs:SetPoint("LEFT", btn, "LEFT", 5, 0)
        local chgFs = H.mkFs(btn, 8.5, "semibold", "RIGHT", C.COL.bull)
        chgFs:SetPoint("RIGHT", btn, "RIGHT", -5, 0)
        btn._symFs = symFs
        btn._chgFs = chgFs
        btn:SetScript("OnClick", H.onTickerClick)
        btn:SetScript("OnEnter", H.onTickerEnter)
        btn:SetScript("OnLeave", H.onTickerLeave)
        view._secChips[i] = btn
    end

    -- Timeframe Segmented Group
    local tfWrap = H.createPill(bar, "Frame", "BACKGROUND", 2)
    H.stylePill(tfWrap, C.COL.bgRecess, C.COL.borderHard)
    view._tfWrap = tfWrap
    view._tfBtns = {}
    for i = 1, #C.TF_ORDER do
        local tfKey = C.TF_ORDER[i]
        local b = H.createPill(tfWrap, "Button", "ARTWORK", 1)
        b._view = view
        b._tfKey = tfKey
        local txt = H.mkFs(b, 9, "semibold", "CENTER", C.COL.textSec)
        txt:SetPoint("CENTER", b, "CENTER", 0, 0)
        txt:SetText(tfKey)
        b._txt = txt
        b:SetScript("OnClick", H.onTfClick)
        b:SetScript("OnEnter", H.onTfEnter)
        b:SetScript("OnLeave", H.onTfLeave)
        view._tfBtns[i] = b
    end

    -- Live AH / Server Clock Status Badge
    local live = H.createPill(bar, "Frame", "BACKGROUND", 2)
    H.stylePill(live, C.COL.bgLivePill, C.COL.bull)
    if live.EnableMouse then live:EnableMouse(true) end
    live._hoverBg = C.COL.bgHover
    live._restBg = C.COL.bgLivePill
    live._restBrd = C.COL.bull
    live:SetScript("OnEnter", H.onInfoEnter)
    live:SetScript("OnLeave", H.onInfoLeave)
    local dot = live:CreateTexture(nil, "ARTWORK", nil, 2)
    if dot.SetTexture then dot:SetTexture(H.asset("dot_node.tga")) end
    if dot.SetVertexColor then dot:SetVertexColor(0.0, 0.902, 0.675, 1.0) end
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", live, "LEFT", 7, 0)
    local lTxt = H.mkFs(live, 8.6, "semibold", "LEFT", C.COL.bullText)
    lTxt:SetPoint("LEFT", dot, "RIGHT", 5, 0)
    lTxt:SetText("EU --:-- ST")
    live._dot = dot
    live._txt = lTxt
    view._livePill = live
end

function H.buildChartHeader(view)
    local hdr = CreateFrame("Frame", nil, view.frame)
    local bg = hdr:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(hdr)
    H.setSolid(bg, C.COL.bgHeader)
    local sep = hdr:CreateTexture(nil, "ARTWORK", nil, 1)
    sep:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
    sep:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    sep:SetHeight(1)
    H.setSolid(sep, C.COL.borderHard)
    view._chartHdr = hdr

    -- Row 1: Quote identity + big live price + OHLCV readout
    local symFs = H.mkFs(hdr, 14.5, "semibold", "LEFT", C.COL.textWhite)
    symFs:SetPoint("TOPLEFT", hdr, "TOPLEFT", 12, -6)
    local nameFs = H.mkFs(hdr, 11, "semibold", "LEFT", C.COL.textName)
    nameFs:SetPoint("LEFT", symFs, "RIGHT", 7, -1)

    local metaPill = H.createPill(hdr, "Frame", "ARTWORK", 1)
    metaPill:SetHeight(18)
    H.stylePill(metaPill, C.COL.bgElevated, C.COL.borderCtrl)
    local metaFs = H.mkFs(metaPill, 8.5, "semibold", "CENTER", C.COL.textSec)
    metaFs:SetPoint("CENTER", metaPill, "CENTER", 0, 0)
    metaPill._txt = metaFs

    local lastFs = H.mkFs(hdr, 15.5, "semibold", "LEFT", C.COL.bull)
    local deltaFs = H.mkFs(hdr, 10.5, "semibold", "LEFT", C.COL.bull)
    local tf24Pill = H.createPill(hdr, "Frame", "ARTWORK", 1)
    tf24Pill:SetSize(26, 16)
    H.stylePill(tf24Pill, C.COL.bgElevated, C.COL.borderCtrl)
    local tf24Fs = H.mkFs(tf24Pill, 8, "semibold", "CENTER", C.COL.textSec)
    tf24Fs:SetPoint("CENTER", tf24Pill, "CENTER", 0, 0)
    tf24Fs:SetText("24H")
    tf24Pill._txt = tf24Fs

    local ohlcvPill = H.createPill(hdr, "Frame", "ARTWORK", 1)
    ohlcvPill:SetHeight(22)
    ohlcvPill:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -10, -6)
    H.stylePill(ohlcvPill, C.COL.bgRecess, C.COL.borderPill)
    local ohlcvFs = H.mkFs(ohlcvPill, 9.8, "semibold", "CENTER", C.COL.textPrimary)
    ohlcvFs:SetPoint("CENTER", ohlcvPill, "CENTER", 0, 0)
    ohlcvPill._txt = ohlcvFs

    -- Row 2: Honest real AH quote subtitle (Ask #1, 7D Avg, Listed, Est/d) + hover tooltip hit frame
    local qSubFs = H.mkFs(hdr, 8.8, "semibold", "LEFT", C.COL.textMuted)
    qSubFs:SetPoint("TOPLEFT", hdr, "TOPLEFT", 12, -32)
    local qSubHit = CreateFrame("Frame", nil, hdr)
    qSubHit:SetPoint("TOPLEFT", hdr, "TOPLEFT", 10, -29)
    qSubHit:SetSize(420, 16)
    if qSubHit.EnableMouse then qSubHit:EnableMouse(true) end
    qSubHit:SetScript("OnEnter", H.onInfoEnter)
    qSubHit:SetScript("OnLeave", H.onInfoLeave)

    view._qSymFs = symFs
    view._qNameFs = nameFs
    view._qMetaPill = metaPill
    view._qLastFs = lastFs
    view._qDeltaFs = deltaFs
    view._qTf24Pill = tf24Pill
    view._ohlcvPill = ohlcvPill
    view._qSubFs = qSubFs
    view._qSubHit = qSubHit

    -- Row 2: 8 Interactive Indicator Toggle Legend Pills + right Bar Counter badge
    view._legPills = {}
    for i = 1, #C.LEGEND_DEFS do
        local def = C.LEGEND_DEFS[i]
        local b = H.createPill(hdr, "Button", "ARTWORK", 1)
        b._view = view
        b._key = def.key
        b._label = def.label
        b._tip = def.tip
        b._swatchCol = def.swatch
        b:SetHeight(22)
        H.stylePill(b, C.COL.bgPill, C.COL.borderPill)
        local sw = b:CreateTexture(nil, "OVERLAY", nil, 2)
        sw:SetSize(6, 6)
        sw:SetPoint("LEFT", b, "LEFT", 6, 0)
        H.setSolid(sw, def.swatch)
        local txt = H.mkFs(b, 8.6, "semibold", "LEFT", C.COL.textPrimary)
        txt:SetPoint("LEFT", sw, "RIGHT", 4, 0)
        b._swatch = sw
        b._txt = txt
        b:SetScript("OnClick", H.onLegendClick)
        b:SetScript("OnEnter", H.onLegendEnter)
        b:SetScript("OnLeave", H.onLegendLeave)
        view._legPills[i] = b
    end

    local barBadge = H.createPill(hdr, "Frame", "ARTWORK", 1)
    barBadge:SetHeight(20)
    barBadge:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -10, 6)
    H.stylePill(barBadge, C.COL.bgElevated, C.COL.borderCtrl)
    if barBadge.EnableMouse then barBadge:EnableMouse(true) end
    barBadge._hoverBg = C.COL.bgHover
    barBadge._restBg = C.COL.bgElevated
    barBadge._restBrd = C.COL.borderCtrl
    barBadge:SetScript("OnEnter", H.onInfoEnter)
    barBadge:SetScript("OnLeave", H.onInfoLeave)
    local barFs = H.mkFs(barBadge, 8.5, "semibold", "CENTER", C.COL.textSec)
    barFs:SetPoint("CENTER", barBadge, "CENTER", 0, 0)
    barBadge._txt = barFs
    view._barBadge = barBadge
end

function H.buildChartStack(view)
    local ch = H.charts()
    local wrap = CreateFrame("Frame", nil, view.frame)
    local bg = wrap:CreateTexture(nil, "BACKGROUND", nil, 0)
    bg:SetAllPoints(wrap)
    H.setSolid(bg, C.COL.bgCanvas)
    view._chartWrap = wrap

    local function hoverCb(barIdx)
        H.onCandleHover(view, barIdx)
    end
    local function leaveCb()
        H.onCandleLeave(view)
    end

    view._pPrice = ch.CreateCandlestickPane(wrap, { onHover = hoverCb, onLeave = leaveCb })
    local wm = H.mkFs(view._pPrice, 46, "semibold", "CENTER", C.COL.textWhite, "BACKGROUND")
    if wm.SetDrawLayer then wm:SetDrawLayer("BACKGROUND", 1) end
    if wm.SetAlpha then wm:SetAlpha(0.048) end
    wm:SetPoint("CENTER", view._pPrice, "CENTER", -floor(C.AXIS_W * 0.5), 4)
    wm:SetText("TITAN - 1H")
    view._watermark = wm
    view._pVol   = ch.CreateVolumePane(wrap)
    view._pRsi   = ch.CreateOscillatorPane(wrap, { loBand = 30, hiBand = 70 })
    view._pStoch = ch.CreateOscillatorPane(wrap, { loBand = 20, hiBand = 80 })
    view._pMacd  = ch.CreateMacdPane(wrap)

    -- Spot-only honesty banner (shown only when sec.dataMode == "spot_only" or <2 bars)
    local spotBanner = H.createPill(wrap, "Frame", "OVERLAY", 2)
    spotBanner:SetSize(380, 64)
    H.stylePill(spotBanner, C.COL.bgPanel, C.COL.goldBorder)
    local sbTitle = H.mkFs(spotBanner, 12.0, "semibold", "CENTER", C.COL.gold)
    sbTitle:SetPoint("TOP", spotBanner, "TOP", 0, -13)
    sbTitle:SetText("Live Spot Only - No 24H/7D history")
    local sbSub = H.mkFs(spotBanner, 9.0, "regular", "CENTER", C.COL.textSec)
    sbSub:SetPoint("BOTTOM", spotBanner, "BOTTOM", 0, 12)
    sbSub:SetText("Live AH spot ask ladder and economic guard remain active on the right.")
    spotBanner._title = sbTitle
    spotBanner._sub = sbSub
    spotBanner:Hide()
    view._spotBanner = spotBanner

    -- Horizontal dividers between panes (4 dividers + 1 above X-axis)
    view._paneDivs = {}
    for i = 1, 5 do
        local d = wrap:CreateTexture(nil, "OVERLAY", nil, 3)
        d:SetHeight(1)
        H.setSolid(d, i == 3 and C.COL.borderSoft or C.COL.borderHard)
        view._paneDivs[i] = d
    end

    -- Synchronized vertical crosshair lines + vertical gridlines for Panes 2..5
    local subPanes = { view._pVol, view._pRsi, view._pStoch, view._pMacd }
    view._paneList = { view._pPrice, view._pVol, view._pRsi, view._pStoch, view._pMacd }
    view._subPaneList = subPanes
    view._syncCross = {}
    view._subVGrids = {}
    for i = 1, #subPanes do
        view._syncCross[i] = H.createLine(subPanes[i], "OVERLAY", 5)
        local vg = {}
        for g = 1, C.TIME_TICK_SLOTS do
            local tx = subPanes[i]:CreateTexture(nil, "BACKGROUND", nil, 2)
            H.setSolid(tx, C.COL.gridV)
            tx:Hide()
            vg[g] = tx
        end
        view._subVGrids[i] = vg
    end

    -- Bottom Shared Time Axis Strip
    local xAxis = CreateFrame("Frame", nil, wrap)
    local xBg = xAxis:CreateTexture(nil, "BACKGROUND", nil, 1)
    xBg:SetAllPoints(xAxis)
    H.setSolid(xBg, C.COL.bgHeader)
    local xSepV = xAxis:CreateTexture(nil, "ARTWORK", nil, 2)
    xSepV:SetWidth(1)
    H.setSolid(xSepV, C.COL.borderHard)
    xAxis._sepV = xSepV

    xAxis._ticks = {}
    xAxis._labels = {}
    for i = 1, C.TIME_TICK_SLOTS do
        local tk = xAxis:CreateTexture(nil, "ARTWORK", nil, 2)
        tk:SetSize(1, 4)
        H.setSolid(tk, C.COL.borderCtrl)
        tk:Hide()
        xAxis._ticks[i] = tk
        local lb = H.mkFs(xAxis, 8.8, "regular", "CENTER", C.COL.textMuted)
        lb:Hide()
        xAxis._labels[i] = lb
    end

    local hPill = H.createPill(xAxis, "Frame", "ARTWORK", 4)
    hPill:SetSize(74, 15)
    H.stylePill(hPill, C.COL.cobalt, nil)
    local hTxt = H.mkFs(hPill, 8.5, "semibold", "CENTER", C.COL.textWhite)
    hTxt:SetPoint("CENTER", hPill, "CENTER", 0, 0)
    hPill._txt = hTxt
    hPill:Hide()
    xAxis._hoverPill = hPill
    view._xAxis = xAxis

    -- Ensure pooled chart pill boxes draw fills below OVERLAY text labels
    local function fixPillLayers(p)
        if not p then return end
        if p._bg and p._bg.SetDrawLayer then p._bg:SetDrawLayer("ARTWORK", 4) end
        if p._brd and p._brd.SetDrawLayer then p._brd:SetDrawLayer("ARTWORK", 5) end
        if p._txt and p._txt.SetDrawLayer then p._txt:SetDrawLayer("OVERLAY", 7) end
    end
    local function fixPillList(list)
        if type(list) ~= "table" then return end
        for i = 1, #list do fixPillLayers(list[i]) end
    end
    fixPillLayers(view._pPrice._lastPill)
    if view._pPrice._lastPillPrice and view._pPrice._lastPillPrice.SetDrawLayer then
        view._pPrice._lastPillPrice:SetDrawLayer("OVERLAY", 7)
    end
    if view._pPrice._lastPillTimer and view._pPrice._lastPillTimer.SetDrawLayer then
        view._pPrice._lastPillTimer:SetDrawLayer("OVERLAY", 7)
    end
    fixPillList(view._pPrice._pivPills)
    fixPillList(view._pPrice._pivInlineTags)
    fixPillLayers(view._pPrice._swingHi and view._pPrice._swingHi.pill)
    fixPillLayers(view._pPrice._swingLo and view._pPrice._swingLo.pill)
    fixPillLayers(view._pPrice._crossYPill)
    fixPillLayers(view._pPrice._crossXPill)
    fixPillLayers(view._pVol._pill)
    fixPillLayers(view._pRsi._pill)
    fixPillList(view._pRsi._leftTags)
    fixPillLayers(view._pStoch._pill)
    fixPillList(view._pStoch._leftTags)
    fixPillLayers(view._pMacd._pill)
end

function H.buildRightRatingCard(view, rp)
    local ch = H.charts()
    local card = CreateFrame("Frame", nil, rp)
    local bg = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(card)
    H.setSolid(bg, C.COL.bgPanel)
    local botSep = card:CreateTexture(nil, "ARTWORK", nil, 1)
    botSep:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 0, 0)
    botSep:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)
    botSep:SetHeight(1)
    H.setSolid(botSep, C.COL.borderHard)
    view._ratingCard = card

    local hdr = H.makeModHeader(card, "CHART TREND (1H)")
    hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, 0)
    if hdr._title then
        hdr._title:ClearAllPoints()
        hdr._title:SetPoint("LEFT", hdr, "LEFT", 8, 0)
        H.applyFont(hdr._title, 9.0, "semibold")
    end
    view._ratingHdr = hdr

    local sigBtn = H.createPill(hdr, "Button", "ARTWORK", 2)
    sigBtn._view = view
    sigBtn:SetSize(58, 18)
    sigBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)
    H.stylePill(sigBtn, C.COL.bgSubCard, C.COL.borderCtrl)
    local sigTxt = H.mkFs(sigBtn, 8.2, "semibold", "CENTER", C.COL.cobaltText)
    sigTxt:SetPoint("CENTER", sigBtn, "CENTER", 0, 0)
    sigTxt:SetText("Signals v")
    sigBtn._txt = sigTxt
    sigBtn:SetScript("OnClick", H.onSignalsToggleClick)
    sigBtn:SetScript("OnEnter", H.onSignalsToggleEnter)
    sigBtn:SetScript("OnLeave", H.onSignalsToggleLeave)
    view._sigToggleBtn = sigBtn

    local tfBadge = H.createPill(hdr, "Frame", "ARTWORK", 1)
    tfBadge:SetSize(78, 17)
    tfBadge:SetPoint("RIGHT", sigBtn, "LEFT", -4, 0)
    H.stylePill(tfBadge, C.COL.bgBadge, C.COL.borderPill)
    local tfTxt = H.mkFs(tfBadge, 7.8, "semibold", "CENTER", C.COL.textSec)
    tfTxt:SetPoint("CENTER", tfBadge, "CENTER", 0, 0)
    tfTxt:SetText("10/15 ACTIVE")
    tfBadge._txt = tfTxt
    view._ratingTfBadge = tfBadge

    -- Compact secondary divergent timeframe pill (e.g. "1D: S.BUY" when tfDiverges)
    local altPill = H.createPill(hdr, "Button", "ARTWORK", 2)
    altPill._view = view
    altPill:SetSize(54, 17)
    altPill:SetPoint("RIGHT", tfBadge, "LEFT", -4, 0)
    H.stylePill(altPill, C.COL.bgRecess, C.COL.borderCtrl)
    altPill._hoverBg = C.COL.bgHover
    altPill._restBg = C.COL.bgRecess
    altPill._restBrd = C.COL.borderCtrl
    local altTxt = H.mkFs(altPill, 7.8, "semibold", "CENTER", C.COL.bullText)
    altTxt:SetPoint("CENTER", altPill, "CENTER", 0, 0)
    altTxt:SetText("")
    altPill._txt = altTxt
    altPill:SetScript("OnClick", H.onAltTfClick)
    altPill:SetScript("OnEnter", H.onInfoEnter)
    altPill:SetScript("OnLeave", H.onInfoLeave)
    altPill:Hide()
    view._altTfPill = altPill

    -- Mode A: Speedometer Body
    local gBody = CreateFrame("Frame", nil, card)
    gBody:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(C.MOD_HDR_H + 4))
    gBody:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 6)
    view._gaugeBody = gBody

    local gWrap = CreateFrame("Frame", nil, gBody)
    if gWrap.EnableMouse then gWrap:EnableMouse(true) end
    gWrap:SetScript("OnEnter", H.onInfoEnter)
    gWrap:SetScript("OnLeave", H.onInfoLeave)
    view._gaugeWrap = gWrap
    view._gauge = ch.CreateGauge(gWrap, "tech_dial", { labelSize = 12.5 })
    local gSubFs = H.mkFs(gWrap, 7.8, "regular", "CENTER", C.COL.textMuted)
    gSubFs:SetPoint("BOTTOM", gWrap, "BOTTOM", 0, 0)
    gSubFs:SetText("Chart Trend (Long-Only AH)")
    view._gaugeSubFs = gSubFs

    view._gaugeZoneLbls = {}
    for i = 1, #C.GAUGE_ZONES do
        local z = C.GAUGE_ZONES[i]
        local align = (z.idx <= 1) and "RIGHT" or ((z.idx >= 3) and "LEFT" or "CENTER")
        local fs = H.mkFs(gWrap, 8.8, "semibold", align, z.dimCol)
        fs:SetText(z.text)
        view._gaugeZoneLbls[i] = fs
    end

    -- 3-Segment Vote Summary Bar
    local voteWrap = CreateFrame("Frame", nil, gBody)
    view._voteWrap = voteWrap
    view._voteSellFs = H.mkFs(voteWrap, 9.6, "semibold", "LEFT", C.COL.bear)
    view._voteSellFs:SetPoint("TOPLEFT", voteWrap, "TOPLEFT", 0, 0)
    view._voteNeutFs = H.mkFs(voteWrap, 9.6, "semibold", "CENTER", C.COL.textSec)
    view._voteNeutFs:SetPoint("TOP", voteWrap, "TOP", 0, 0)
    view._voteBuyFs  = H.mkFs(voteWrap, 9.6, "semibold", "RIGHT", C.COL.bull)
    view._voteBuyFs:SetPoint("TOPRIGHT", voteWrap, "TOPRIGHT", 0, 0)

    local vTrack = CreateFrame("Frame", nil, voteWrap)
    vTrack:SetHeight(6)
    vTrack:SetPoint("TOPLEFT", voteWrap, "TOPLEFT", 0, -14)
    vTrack:SetPoint("TOPRIGHT", voteWrap, "TOPRIGHT", 0, -14)
    local vtBg = vTrack:CreateTexture(nil, "BACKGROUND", nil, 1)
    vtBg:SetAllPoints(vTrack)
    H.setSolid(vtBg, C.COL.trackBg)
    view._vTrack = vTrack
    view._vSegSell = vTrack:CreateTexture(nil, "ARTWORK", nil, 2); H.setSolid(view._vSegSell, C.COL.bear)
    view._vSegNeut = vTrack:CreateTexture(nil, "ARTWORK", nil, 2); H.setSolid(view._vSegNeut, C.COL.neutBar)
    view._vSegBuy  = vTrack:CreateTexture(nil, "ARTWORK", nil, 2); H.setSolid(view._vSegBuy,  C.COL.bull)

    -- 2 Side-by-side Sub-Rating Cards (OSCILLATORS & MOVING AVGS) with hover tooltips
    local function mkSubCard(title)
        local sc = H.createPill(gBody, "Frame", "BACKGROUND", 2)
        H.stylePill(sc, C.COL.bgSubCard, C.COL.borderPill)
        if sc.EnableMouse then sc:EnableMouse(true) end
        sc._hoverBg = C.COL.bgHover
        sc._restBg = C.COL.bgSubCard
        sc._restBrd = C.COL.borderPill
        sc:SetScript("OnEnter", H.onInfoEnter)
        sc:SetScript("OnLeave", H.onInfoLeave)
        local nm = H.mkFs(sc, 7.8, "semibold", "LEFT", C.COL.textSec)
        nm:SetPoint("TOPLEFT", sc, "TOPLEFT", 7, -5)
        nm:SetText(title)
        local vd = H.mkFs(sc, 8.2, "semibold", "RIGHT", C.COL.bull)
        vd:SetPoint("TOPRIGHT", sc, "TOPRIGHT", -7, -5)
        local sFs = H.mkFs(sc, 8.8, "semibold", "LEFT", C.COL.bear)
        sFs:SetPoint("BOTTOMLEFT", sc, "BOTTOMLEFT", 7, 4)
        local nFs = H.mkFs(sc, 8.8, "semibold", "CENTER", C.COL.textSec)
        nFs:SetPoint("BOTTOM", sc, "BOTTOM", 0, 4)
        local bFs = H.mkFs(sc, 8.8, "semibold", "RIGHT", C.COL.bull)
        bFs:SetPoint("BOTTOMRIGHT", sc, "BOTTOMRIGHT", -7, 4)
        sc._verdict = vd; sc._s = sFs; sc._n = nFs; sc._b = bFs
        return sc
    end
    view._oscCard = mkSubCard("OSCILLATORS")
    view._maCard  = mkSubCard("MOVING AVGS")

    -- Compact 20px Bottom Context Strip inside _gaugeBody (Catalyst Pill | Economic Bound Pill)
    local ctxStrip = CreateFrame("Frame", nil, gBody)
    ctxStrip:SetHeight(20)
    view._ctxStrip = ctxStrip

    local catPill = H.createPill(ctxStrip, "Frame", "BACKGROUND", 2)
    H.stylePill(catPill, C.COL.bgRecess, C.COL.borderPill)
    if catPill.EnableMouse then catPill:EnableMouse(true) end
    catPill._hoverBg = C.COL.bgHover
    catPill._restBg = C.COL.bgRecess
    catPill._restBrd = C.COL.borderPill
    catPill:SetScript("OnEnter", H.onInfoEnter)
    catPill:SetScript("OnLeave", H.onInfoLeave)
    local catTxt = H.mkFs(catPill, 7.8, "semibold", "CENTER", C.COL.textMuted)
    catTxt:SetPoint("CENTER", catPill, "CENTER", 0, 0)
    catTxt:SetText("Event: None")
    catPill._txt = catTxt
    view._ctxCatPill = catPill

    local econPill = H.createPill(ctxStrip, "Frame", "BACKGROUND", 2)
    H.stylePill(econPill, C.COL.bgRecess, C.COL.borderPill)
    if econPill.EnableMouse then econPill:EnableMouse(true) end
    econPill._hoverBg = C.COL.bgHover
    econPill._restBg = C.COL.bgRecess
    econPill._restBrd = C.COL.borderPill
    econPill:SetScript("OnEnter", H.onInfoEnter)
    econPill:SetScript("OnLeave", H.onInfoLeave)
    local econTxt = H.mkFs(econPill, 7.8, "semibold", "CENTER", C.COL.textSec)
    econTxt:SetPoint("CENTER", econPill, "CENTER", 0, 0)
    econTxt:SetText("5% AH Cut")
    econPill._txt = econTxt
    view._ctxEconPill = econPill

    -- Mode B: 15-Signal Auditable Breakdown Drawer (Pre-allocated 7 Osc + 8 MA rows w/ tooltips)
    local drawer = CreateFrame("Frame", nil, card)
    drawer:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -(C.MOD_HDR_H + 5))
    drawer:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 6)
    drawer:Hide()
    view._sigDrawer = drawer

    local function mkSigCol(title, maxRows)
        local col = H.createPill(drawer, "Frame", "BACKGROUND", 2)
        H.stylePill(col, C.COL.bgSubCard, C.COL.borderPill)
        local hL = H.mkFs(col, 8.2, "semibold", "LEFT", C.COL.textSec)
        hL:SetPoint("TOPLEFT", col, "TOPLEFT", 6, -5)
        hL:SetText(title)
        local hR = H.mkFs(col, 8.2, "semibold", "RIGHT", C.COL.textMuted)
        hR:SetPoint("TOPRIGHT", col, "TOPRIGHT", -6, -5)
        local hSep = col:CreateTexture(nil, "ARTWORK", nil, 1)
        hSep:SetPoint("TOPLEFT", col, "TOPLEFT", 5, -18)
        hSep:SetPoint("TOPRIGHT", col, "TOPRIGHT", -5, -18)
        hSep:SetHeight(1)
        H.setSolid(hSep, C.COL.borderPill)
        col._hdrL = hL
        col._hdrR = hR
        col._rows = {}
        for i = 1, maxRows do
            local r = CreateFrame("Frame", nil, col)
            if r.EnableMouse then r:EnableMouse(true) end
            r:SetScript("OnEnter", H.onInfoEnter)
            r:SetScript("OnLeave", H.onInfoLeave)
            local nm = H.mkFs(r, 8.6, "semibold", "LEFT", C.COL.textName)
            nm:SetPoint("LEFT", r, "LEFT", 0, 0)
            local vl = H.mkFs(r, 8.6, "regular", "RIGHT", C.COL.textPrimary)
            vl:SetPoint("RIGHT", r, "RIGHT", -34, 0)
            local ac = H.mkFs(r, 8.2, "semibold", "RIGHT", C.COL.bull)
            ac:SetPoint("RIGHT", r, "RIGHT", 0, 0)
            r._name = nm; r._val = vl; r._act = ac
            col._rows[i] = r
        end
        return col
    end
    view._sigOscCol = mkSigCol("OSCILLATORS", 7)
    view._sigMaCol  = mkSigCol("MOVING AVGS", 8)
end

function H.buildRightPivotsCard(view, rp)
    local card = CreateFrame("Frame", nil, rp)
    local bg = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(card)
    H.setSolid(bg, C.COL.bgPanel)
    local botSep = card:CreateTexture(nil, "ARTWORK", nil, 1)
    botSep:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 0, 0)
    botSep:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)
    botSep:SetHeight(1)
    H.setSolid(botSep, C.COL.borderHard)
    view._pivCard = card

    local hdr = H.makeModHeader(card, "PIVOT POINTS")
    hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, 0)
    local refBadge = H.createPill(hdr, "Frame", "ARTWORK", 1)
    refBadge:SetSize(96, 17)
    refBadge:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    H.stylePill(refBadge, C.COL.bgBadge, C.COL.borderPill)
    local refTxt = H.mkFs(refBadge, 8.2, "semibold", "CENTER", C.COL.textSec)
    refTxt:SetPoint("CENTER", refBadge, "CENTER", 0, 0)
    refTxt:SetText("PRIOR 24H H/L/C")
    refBadge._txt = refTxt
    view._pivRefBadge = refBadge

    local body = CreateFrame("Frame", nil, card)
    body:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(C.MOD_HDR_H + 2))
    body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 3)
    view._pivBody = body

    -- Column header row
    local thead = CreateFrame("Frame", nil, body)
    thead:SetHeight(14)
    thead:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    thead:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
    local thSep = thead:CreateTexture(nil, "ARTWORK", nil, 1)
    thSep:SetPoint("BOTTOMLEFT", thead, "BOTTOMLEFT", 0, 0)
    thSep:SetPoint("BOTTOMRIGHT", thead, "BOTTOMRIGHT", 0, 0)
    thSep:SetHeight(1)
    H.setSolid(thSep, C.COL.borderPill)
    view._pivTh = {
        H.mkFs(thead, 8.2, "semibold", "LEFT",  C.COL.textMuted),
        H.mkFs(thead, 8.2, "semibold", "RIGHT", C.COL.textMuted),
        H.mkFs(thead, 8.2, "semibold", "RIGHT", C.COL.textMuted),
        H.mkFs(thead, 8.2, "semibold", "RIGHT", C.COL.textMuted),
    }
    view._pivTh[1]:SetText("LEVEL")
    view._pivTh[2]:SetText("LEVEL (G)")
    view._pivTh[3]:SetText("NET FLIP")
    view._pivTh[4]:SetText("VS LAST")
    view._pivThead = thead

    -- 7 Fixed Pivot Rows (R3..S3) with hover tooltips
    view._pivRows = {}
    for i = 1, 7 do
        local row = CreateFrame("Frame", nil, body)
        if row.EnableMouse then row:EnableMouse(true) end
        row:SetScript("OnEnter", H.onInfoEnter)
        row:SetScript("OnLeave", H.onInfoLeave)
        local rBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        rBg:SetAllPoints(row)
        rBg:Hide()
        local rSep = row:CreateTexture(nil, "ARTWORK", nil, 1)
        rSep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        rSep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        rSep:SetHeight(1)
        H.setSolid(rSep, C.COL.rowSep)

        local tag = H.createPill(row, "Frame", "ARTWORK", 2)
        tag:SetSize(38, 14)
        tag:SetPoint("LEFT", row, "LEFT", 2, 0)
        local tagTxt = H.mkFs(tag, 8.4, "semibold", "CENTER", C.COL.textPrimary)
        tagTxt:SetPoint("CENTER", tag, "CENTER", 0, 0)
        tag._txt = tagTxt

        local dashLine = row:CreateTexture(nil, "ARTWORK", nil, 2)
        dashLine:SetSize(10, 1.5)
        dashLine:SetPoint("LEFT", tag, "RIGHT", 5, 0)
        dashLine:Hide()

        local cFs = H.mkFs(row, 9.6, "semibold", "RIGHT", C.COL.textPrimary)
        local fFs = H.mkFs(row, 9.6, "regular",  "RIGHT", C.COL.textSec)
        local dFs = H.mkFs(row, 9.6, "semibold", "RIGHT", C.COL.bull)
        row._bg = rBg; row._tag = tag; row._dashLine = dashLine
        row._classic = cFs; row._fib = fFs; row._dist = dFs
        view._pivRows[i] = row
    end

    -- Dynamic Inline > LAST <price> Cursor Row
    local cur = CreateFrame("Frame", nil, body)
    local curPill = H.createPill(cur, "Frame", "ARTWORK", 2)
    curPill:SetSize(88, 13)
    curPill:SetPoint("CENTER", cur, "CENTER", 0, 0)
    H.stylePill(curPill, C.COL.bullBg, C.COL.bull)
    local curTxt = H.mkFs(curPill, 8.2, "semibold", "CENTER", C.COL.bullText)
    curTxt:SetPoint("CENTER", curPill, "CENTER", 0, 0)
    curTxt:SetText("> LAST --")
    local ruleL = cur:CreateTexture(nil, "ARTWORK", nil, 1)
    ruleL:SetHeight(1)
    ruleL:SetPoint("LEFT", cur, "LEFT", 2, 0)
    ruleL:SetPoint("RIGHT", curPill, "LEFT", -4, 0)
    H.setSolid(ruleL, C.COL.bull, 0.72)
    local ruleR = cur:CreateTexture(nil, "ARTWORK", nil, 1)
    ruleR:SetHeight(1)
    ruleR:SetPoint("LEFT", curPill, "RIGHT", 4, 0)
    ruleR:SetPoint("RIGHT", cur, "RIGHT", -2, 0)
    H.setSolid(ruleR, C.COL.bull, 0.72)
    cur._pill = curPill; cur._txt = curTxt; cur._ruleL = ruleL; cur._ruleR = ruleR
    view._pivCursor = cur
end

function H.buildRightOrderBookCard(view, rp)
    local ch = H.charts()
    local card = CreateFrame("Frame", nil, rp)
    local bg = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(card)
    H.setSolid(bg, C.COL.bgPanel)
    view._bookCard = card

    local hdr = H.makeModHeader(card, "AH ASK LADDER & RESET COST")
    hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, 0)
    view._obHdr = hdr

    local tierBadge = H.createPill(hdr, "Frame", "ARTWORK", 1)
    tierBadge:SetSize(112, 17)
    tierBadge:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    H.stylePill(tierBadge, C.COL.bgBadge, C.COL.borderPill)
    if tierBadge.EnableMouse then tierBadge:EnableMouse(true) end
    tierBadge._hoverBg = C.COL.bgHover
    tierBadge._restBg = C.COL.bgBadge
    tierBadge._restBrd = C.COL.borderPill
    tierBadge:SetScript("OnEnter", H.onInfoEnter)
    tierBadge:SetScript("OnLeave", H.onInfoLeave)
    local tierTxt = H.mkFs(tierBadge, 8.0, "semibold", "CENTER", C.COL.textSec)
    tierTxt:SetPoint("CENTER", tierBadge, "CENTER", 0, 0)
    tierTxt:SetText("0 TIERS | 0 LISTED")
    tierBadge._txt = tierTxt
    view._obTierBadge = tierBadge

    local body = CreateFrame("Frame", nil, card)
    body:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(C.MOD_HDR_H + 5))
    body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 7)
    view._obBody = body

    -- Supply distribution bar: Below 7D Avg (teal) vs Ask Wall (coral/red)
    local imb = CreateFrame("Frame", nil, body)
    imb:SetHeight(20)
    imb:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    imb:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
    if imb.EnableMouse then imb:EnableMouse(true) end
    imb:SetScript("OnEnter", H.onInfoEnter)
    imb:SetScript("OnLeave", H.onInfoLeave)
    local belowLbl = H.mkFs(imb, 8.2, "semibold", "LEFT", C.COL.bull)
    belowLbl:SetPoint("TOPLEFT", imb, "TOPLEFT", 0, 0)
    local wallLbl = H.mkFs(imb, 8.2, "semibold", "RIGHT", C.COL.bear)
    wallLbl:SetPoint("TOPRIGHT", imb, "TOPRIGHT", 0, 0)
    local iTrack = CreateFrame("Frame", nil, imb)
    iTrack:SetHeight(5)
    iTrack:SetPoint("BOTTOMLEFT", imb, "BOTTOMLEFT", 0, 0)
    iTrack:SetPoint("BOTTOMRIGHT", imb, "BOTTOMRIGHT", 0, 0)
    local itBg = iTrack:CreateTexture(nil, "BACKGROUND", nil, 1)
    itBg:SetAllPoints(iTrack)
    H.setSolid(itBg, C.COL.trackBg)
    local iBelow = iTrack:CreateTexture(nil, "ARTWORK", nil, 2); H.setSolid(iBelow, C.COL.bull)
    local iWall  = iTrack:CreateTexture(nil, "ARTWORK", nil, 2); H.setSolid(iWall, C.COL.bear)
    view._obImb = imb
    view._obBidLbl = belowLbl
    view._obAskLbl = wallLbl
    view._obTrack = iTrack
    view._obBidFill = iBelow
    view._obAskFill = iWall

    -- Depth chart box + Charts.CreateDepthPane (real ascending Ask Supply curve + 7D AVG)
    local dBox = H.createPill(body, "Frame", "BACKGROUND", 2)
    H.stylePill(dBox, C.COL.bgRecess, C.COL.borderPill)
    if dBox.EnableMouse then dBox:EnableMouse(true) end
    dBox._restBg = C.COL.bgRecess
    dBox._restBrd = C.COL.borderPill
    dBox:SetScript("OnEnter", H.onInfoEnter)
    dBox:SetScript("OnLeave", H.onInfoLeave)
    view._obDepthBox = dBox
    view._depthPane = ch.CreateDepthPane(dBox)

    -- Ladder header (4 columns: ASK PRICE | QTY | CUM | CUM COST) + hover tooltips
    local lHead = CreateFrame("Frame", nil, body)
    lHead:SetHeight(15)
    local lhSep = lHead:CreateTexture(nil, "ARTWORK", nil, 1)
    lhSep:SetPoint("BOTTOMLEFT", lHead, "BOTTOMLEFT", 0, 0)
    lhSep:SetPoint("BOTTOMRIGHT", lHead, "BOTTOMRIGHT", 0, 0)
    lhSep:SetHeight(1)
    H.setSolid(lhSep, C.COL.borderPill)
    view._obTh = {
        H.mkFs(lHead, 8.0, "semibold", "LEFT",  C.COL.textMuted),
        H.mkFs(lHead, 8.0, "semibold", "RIGHT", C.COL.textMuted),
        H.mkFs(lHead, 8.0, "semibold", "RIGHT", C.COL.textMuted),
        H.mkFs(lHead, 8.0, "semibold", "RIGHT", C.COL.textMuted),
    }
    view._obTh[1]:SetText("ASK PRICE")
    view._obTh[2]:SetText("QTY")
    view._obTh[3]:SetText("CUM")
    view._obTh[4]:SetText("CUM COST")
    view._obLHead = lHead

    local thTips = {
        { "Ask Price Tier", "Live AH buyout tiers sorted cheapest Ask #1 at top to Ask Wall #10. Teal = clears 5% AH cut vs 7D Avg; Amber = 0-5% AH fee dead-zone; Coral = above 7D Avg." },
        { "Tier Quantity (QTY)", "Units listed at this exact AH buyout tier. Bold white highlights heavy supply walls (>=60% of peak tier)." },
        { "Cumulative Supply (CUM)", "Running total of all AH units from cheapest Ask #1 through this price tier." },
        { "Cumulative Cost (CUM COST)", "Total gold required to buy out every listing from Ask #1 through this tier. Reselling costs a 5% AH cut." },
    }
    view._obThHits = {}
    for c = 1, 4 do
        local hit = CreateFrame("Frame", nil, lHead)
        if hit.EnableMouse then hit:EnableMouse(true) end
        hit._tipTitle = thTips[c][1]
        hit._tipBody = thTips[c][2]
        hit:SetScript("OnEnter", H.onInfoEnter)
        hit:SetScript("OnLeave", H.onInfoLeave)
        view._obThHits[c] = hit
    end

    -- 10 Pre-allocated REAL ascending Ask Tier rows (Ask #1 at top -> Ask Wall #10)
    view._obAskRows = {}
    for i = 1, 10 do
        local r = CreateFrame("Frame", nil, body)
        if r.EnableMouse then r:EnableMouse(true) end
        r:SetScript("OnEnter", H.onInfoEnter)
        r:SetScript("OnLeave", H.onInfoLeave)
        local cumBar = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        H.setSolid(cumBar, C.COL.obAskCum)
        local qtyBar = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        H.setSolid(qtyBar, C.COL.obAskQty)
        local edge = r:CreateTexture(nil, "ARTWORK", nil, 1)
        edge:SetWidth(2)
        edge:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -2)
        edge:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 2)
        H.setSolid(edge, C.COL.obAskEdge)
        local pxFs  = H.mkFs(r, 9.5, "semibold", "LEFT",  C.COL.bearPx)
        local qtyFs = H.mkFs(r, 9.5, "regular",  "RIGHT", C.COL.textName)
        local cumFs = H.mkFs(r, 9.0, "regular",  "RIGHT", C.COL.textName)
        local notFs = H.mkFs(r, 9.0, "semibold", "RIGHT", C.COL.textPrimary)
        r._cumBar = cumBar; r._qtyBar = qtyBar; r._edge = edge
        r._px = pxFs; r._qty = qtyFs; r._cum = cumFs; r._not = notFs
        r._lastFont = 9.5
        r._lastWall = false
        r:Hide()
        view._obAskRows[i] = r
    end

    local emptyFs = H.mkFs(body, 9.0, "regular", "CENTER", C.COL.textMuted)
    emptyFs:SetText("No AH ask depth tiers in snapshot")
    emptyFs:Hide()
    view._obEmptyFs = emptyFs

    local truncFoot = CreateFrame("Frame", nil, body)
    if truncFoot.EnableMouse then truncFoot:EnableMouse(true) end
    truncFoot:SetScript("OnEnter", H.onInfoEnter)
    truncFoot:SetScript("OnLeave", H.onInfoLeave)
    local truncTxt = H.mkFs(truncFoot, 8.2, "regular", "CENTER", C.COL.textMuted)
    truncTxt:SetPoint("CENTER", truncFoot, "CENTER", 0, 0)
    truncFoot._txt = truncTxt
    truncFoot:Hide()
    view._obTruncFooter = truncFoot

    -- Bottom Honest Buying Reference Strip: 7D MKT AVG | 30D HIST | CRAFT COST / VENDOR FLOOR
    local refStrip = CreateFrame("Frame", nil, body)
    view._obRefStrip = refStrip
    view._obRefBoxes = {}
    local refLabels = { "7D MKT AVG", "30D HIST", "CRAFT COST" }
    for i = 1, 3 do
        local box = H.createPill(refStrip, "Frame", "BACKGROUND", 2)
        H.stylePill(box, C.COL.bgRecess, C.COL.borderPill)
        if box.EnableMouse then box:EnableMouse(true) end
        box:SetScript("OnEnter", H.onRefBoxEnter)
        box:SetScript("OnLeave", H.onRefBoxLeave)
        local lbl = H.mkFs(box, 7.6, "semibold", "CENTER", C.COL.textSec)
        lbl:SetPoint("TOP", box, "TOP", 0, -4)
        lbl:SetText(refLabels[i])
        local val = H.mkFs(box, 9.4, "semibold", "CENTER", C.COL.textPrimary)
        val:SetPoint("BOTTOM", box, "BOTTOM", 0, 4)
        val:SetText("--")
        box._lbl = lbl
        box._val = val
        view._obRefBoxes[i] = box
    end
end

---------------------------------------------------------------------------------------------------
-- 4. Deterministic Responsive Layout (Zero Allocations)
---------------------------------------------------------------------------------------------------
function H.layoutTopBar(view, w, topBarH)
    local bar = view._topBar
    local barH = topBarH or C.TOPBAR_H
    local chipH = barH < 36 and 21 or 24
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", view.frame, "TOPLEFT", 0, 0)
    bar:SetSize(w, barH)

    -- Right side: Live AH status pill + TF segmented group
    local live = view._livePill
    local liveW = max(112, floor(H.estTextW(live._txt, live._txt:GetText(), 8.6) + 26))
    live:ClearAllPoints()
    live:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
    live:SetSize(liveW, chipH)

    local tfBtnW = 30
    local tfW = #C.TF_ORDER * tfBtnW + 6
    local tfWrap = view._tfWrap
    tfWrap:ClearAllPoints()
    tfWrap:SetPoint("RIGHT", live, "LEFT", -6, 0)
    tfWrap:SetSize(tfW, chipH)
    for i = 1, #view._tfBtns do
        local b = view._tfBtns[i]
        b:ClearAllPoints()
        b:SetPoint("LEFT", tfWrap, "LEFT", 3 + (i - 1) * tfBtnW, 0)
        b:SetSize(tfBtnW, chipH - 4)
    end

    -- Available horizontal span for ticker chips
    local xCur = 8
    local xMax = w - 6 - liveW - 6 - tfW - 5
    local compactPx = (xMax - xCur) < 760

    -- Place visible primary chips (render active custom dynamic chip first so it is never hidden on narrow widths)
    local nPrim = #view._primChips
    local dynBtn = view._primChips[nPrim]
    local dynFirst = dynBtn and dynBtn._isDynamic and dynBtn._hasDynamic
    for step = 1, nPrim do
        local idx = dynFirst and ((step == 1) and nPrim or (step - 1)) or step
        local btn = view._primChips[idx]
        local wantShow = (not btn._isDynamic) or btn._hasDynamic
        if wantShow then
            local symW = H.estTextW(btn._symFs, btn._symFs:GetText(), 8.8)
            local chgW = max(34, floor(H.estTextW(btn._chgFs, btn._chgFs:GetText(), 8.1) + 4))
            local pxW = compactPx and 0 or (H.estTextW(btn._pxFs, btn._pxFs:GetText(), 8.5) + 4)
            local pillW = floor(6 + symW + pxW + 6 + chgW + 4)
            if xCur + pillW <= xMax then
                btn:ClearAllPoints()
                btn:SetPoint("LEFT", bar, "LEFT", xCur, 0)
                btn:SetSize(pillW, chipH)
                btn._chgPill:SetWidth(chgW)
                if compactPx then btn._pxFs:Hide() else btn._pxFs:Show() end
                btn:Show()
                xCur = xCur + pillW + 2
            else
                btn:Hide()
            end
        else
            btn:Hide()
        end
    end

    -- Mid separator + secondary mini chips
    local anySec = false
    local sepX = xCur + 1
    xCur = sepX + 4
    for i = 1, #view._secChips do
        local btn = view._secChips[i]
        local symW = H.estTextW(btn._symFs, btn._symFs:GetText(), 8.4)
        local chgW = H.estTextW(btn._chgFs, btn._chgFs:GetText(), 8.0)
        local pillW = floor(4 + symW + 3 + chgW + 4)
        if xCur + pillW <= xMax then
            btn:ClearAllPoints()
            btn:SetPoint("LEFT", bar, "LEFT", xCur, 0)
            btn:SetSize(pillW, 23)
            btn:Show()
            xCur = xCur + pillW + 2
            anySec = true
        else
            btn:Hide()
        end
    end
    if anySec then
        view._topSepM:ClearAllPoints()
        view._topSepM:SetPoint("LEFT", bar, "LEFT", sepX, 0)
        view._topSepM:Show()
    else
        view._topSepM:Hide()
    end
end

function H.layoutChartPanes(view, snap)
    local wrap = view._chartWrap
    local cw = view._centerW or 900
    local stackH = view._chartStackH or 300
    local panes = view._paneList
    local heights = view._paneHeights

    if snap and H.isSpotOnlySnap(snap) then
        for i = 1, 5 do
            heights[i] = 0
            panes[i]:Hide()
            if view._paneDivs[i] then
                if i == 5 then
                    view._paneDivs[i]:ClearAllPoints()
                    view._paneDivs[i]:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -stackH)
                    view._paneDivs[i]:SetSize(cw, 1)
                    view._paneDivs[i]:Show()
                else
                    view._paneDivs[i]:Hide()
                end
            end
        end
        if view._spotBanner then
            view._spotBanner:ClearAllPoints()
            view._spotBanner:SetPoint("CENTER", wrap, "CENTER", 0, floor(C.XAXIS_H * 0.5))
            view._spotBanner:Show()
        end
        return
    end

    if view._spotBanner then view._spotBanner:Hide() end

    local showVol = snap and H.hasVariableVol(snap) or false
    local showRsi = H.isSubPaneShown(view, snap, "rsi")
    local showStoch = H.isSubPaneShown(view, snap, "stoch")
    local showMacd = H.isSubPaneShown(view, snap, "macd")

    local h2 = showVol and H.clamp(floor(stackH * 0.14), 34, 62) or 0
    local h3 = showRsi and H.clamp(floor(stackH * 0.20), 48, 92) or 0
    local h4 = showStoch and H.clamp(floor(stackH * 0.18), 44, 84) or 0
    local h5 = showMacd and H.clamp(floor(stackH * 0.21), 50, 96) or 0
    local minPriceH = min(80, stackH)
    local subBudget = max(0, stackH - minPriceH)
    local subTot = h2 + h3 + h4 + h5
    local maxSub = min(subBudget, max(0, floor(stackH * 0.46)))
    if subTot > maxSub and subTot > 0 then
        local sc = maxSub / subTot
        if h2 > 0 then h2 = max(24, floor(h2 * sc)) end
        if h3 > 0 then h3 = max(32, floor(h3 * sc)) end
        if h4 > 0 then h4 = max(30, floor(h4 * sc)) end
        if h5 > 0 then h5 = max(34, floor(h5 * sc)) end
    end
    -- Budget sub-pane floors strictly inside max(0, stackH - minPriceH) by auto-collapsing lowest-priority oscillators
    subTot = h2 + h3 + h4 + h5
    if subTot > subBudget then
        if h4 > 0 and (h2 + h3 + h4 + h5) > subBudget then h4 = 0 end
        if h5 > 0 and (h2 + h3 + h4 + h5) > subBudget then h5 = 0 end
        if h3 > 0 and (h2 + h3 + h4 + h5) > subBudget then h3 = 0 end
        if h2 > 0 and (h2 + h3 + h4 + h5) > subBudget then h2 = 0 end
        subTot = h2 + h3 + h4 + h5
        if subTot > subBudget and subTot > 0 then
            local sc2 = subBudget / subTot
            if h2 > 0 then h2 = floor(h2 * sc2) end
            if h3 > 0 then h3 = floor(h3 * sc2) end
            if h4 > 0 then h4 = floor(h4 * sc2) end
            if h5 > 0 then h5 = floor(h5 * sc2) end
        end
    end
    local h1 = max(0, stackH - h2 - h3 - h4 - h5)

    heights[1] = h1; heights[2] = h2; heights[3] = h3; heights[4] = h4; heights[5] = h5
    local cy = 0
    for i = 1, 5 do
        local p = panes[i]
        local div = view._paneDivs[i]
        if heights[i] > 0 then
            p:ClearAllPoints()
            p:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -cy)
            p:SetSize(cw, heights[i])
            p:Show()
            cy = cy + heights[i]
            if div then
                div:ClearAllPoints()
                div:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -cy)
                div:SetSize(cw, 1)
                div:Show()
            end
        else
            p:Hide()
            if div then div:Hide() end
        end
    end
end

function H.layoutChartArea(view, x, bodyY, cw, bodyH, compactH)
    local hdrH = compactH and 66 or C.CHART_HDR_H
    local hdr = view._chartHdr
    hdr:ClearAllPoints()
    hdr:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -bodyY)
    hdr:SetSize(cw, hdrH)

    if view._qSubFs then
        view._qSubFs:ClearAllPoints()
        view._qSubFs:SetPoint("TOPLEFT", hdr, "TOPLEFT", 12, compactH and -25 or -32)
    end
    if view._qSubHit then
        view._qSubHit:ClearAllPoints()
        view._qSubHit:SetPoint("TOPLEFT", hdr, "TOPLEFT", 10, compactH and -23 or -29)
    end
    if view._barBadge then
        view._barBadge:ClearAllPoints()
        view._barBadge:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -10, compactH and 4 or 6)
        view._barBadge:SetHeight(compactH and 18 or 20)
    end
    view._legYBottom = compactH and 4 or 5
    view._legH = compactH and 19 or 22

    local wrapH = max(160, bodyH - hdrH)
    local wrap = view._chartWrap
    wrap:ClearAllPoints()
    wrap:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -(bodyY + hdrH))
    wrap:SetSize(cw, wrapH)

    local xAxisH = C.XAXIS_H
    local stackH = max(140, wrapH - xAxisH)
    view._centerW = cw
    view._chartStackH = stackH

    H.layoutChartPanes(view, view._snap)

    local xa = view._xAxis
    xa:ClearAllPoints()
    xa:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -stackH)
    xa:SetSize(cw, xAxisH)
    local plotR = max(60, cw - C.AXIS_W)
    xa._sepV:ClearAllPoints()
    xa._sepV:SetPoint("TOPLEFT", xa, "TOPLEFT", plotR, 0)
    xa._sepV:SetPoint("BOTTOMLEFT", xa, "BOTTOMLEFT", plotR, 0)
end

function H.layoutSigCol(view, col, isRight, maxRows, dColW, dInnerH)
    col:ClearAllPoints()
    if isRight then
        col:SetPoint("TOPRIGHT", view._sigDrawer, "TOPRIGHT", 0, 0)
    else
        col:SetPoint("TOPLEFT", view._sigDrawer, "TOPLEFT", 0, 0)
    end
    col:SetSize(dColW, dInnerH)
    local narrow = dColW < 155
    local hdrSz = narrow and 7.4 or 8.2
    local rowSz = narrow and 8.0 or 8.6
    local actSz = narrow and 7.6 or 8.2
    local valOff = narrow and -28 or -34
    if col._hdrL then H.applyFont(col._hdrL, hdrSz, "semibold") end
    if col._hdrR then H.applyFont(col._hdrR, hdrSz, "semibold") end
    local rowArea = max(70, dInnerH - 22)
    local rowH = floor(rowArea / maxRows)
    for i = 1, maxRows do
        local r = col._rows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", col, "TOPLEFT", 6, -(20 + (i - 1) * rowH))
        r:SetSize(max(60, dColW - 12), max(12, rowH))
        H.applyFont(r._name, rowSz, "semibold")
        H.applyFont(r._val, rowSz, "regular")
        H.applyFont(r._act, actSz, "semibold")
        r._val:ClearAllPoints()
        r._val:SetPoint("RIGHT", r, "RIGHT", valOff, 0)
    end
end

function H.layoutRightPanel(view, x, bodyY, rw, bodyH, isThreeCol, midW, bookW)
    local rateW = isThreeCol and midW or rw
    local bkW = isThreeCol and bookW or rw
    local rpW = isThreeCol and (rateW + bkW) or rw

    local rp = view._rightPanel
    rp:ClearAllPoints()
    rp:SetPoint("TOPLEFT", view.frame, "TOPLEFT", x, -bodyY)
    rp:SetSize(rpW, bodyH)

    local h1, h2, h3
    if isThreeCol then
        h1 = H.clamp(floor(bodyH * 0.535), 206, 290)
        h2 = max(150, bodyH - h1)
        if h1 + h2 > bodyH then
            h1 = max(180, bodyH - h2)
        end
        h3 = bodyH
    else
        h1 = H.clamp(floor(bodyH * 0.305), 204, 286)
        h2 = H.clamp(floor(bodyH * 0.245), 174, 214)
        h3 = max(180, bodyH - h1 - h2)
        if h1 + h2 + h3 > bodyH then
            h1 = max(196, bodyH - h2 - h3)
        end
    end

    -- Card 1: Chart Trend Rating + Context Strip
    view._ratingCard:ClearAllPoints()
    view._ratingCard:SetPoint("TOPLEFT", rp, "TOPLEFT", 0, 0)
    view._ratingCard:SetSize(rateW, h1)
    local innerW = max(120, rateW - 20)
    local body1H = max(136, h1 - C.MOD_HDR_H - 10)
    local ctxH = 20
    local subH = body1H >= 200 and 36 or 32
    local voteH = body1H >= 190 and 25 or 23
    local gWrapH = max(68, body1H - ctxH - 4 - subH - 4 - voteH - 2)

    view._gaugeWrap:ClearAllPoints()
    view._gaugeWrap:SetPoint("TOPLEFT", view._gaugeBody, "TOPLEFT", 0, 0)
    view._gaugeWrap:SetSize(innerW, gWrapH)

    local gH = min(gWrapH - 18, 108)
    local gW = min(innerW - 104, floor(gH * 1.92))
    gW = max(116, gW)
    gH = max(58, min(gH, floor(gW * 0.62) + 14))
    view._gauge:ClearAllPoints()
    view._gauge:SetPoint("CENTER", view._gaugeWrap, "CENTER", 0, 5)
    view._gauge:SetSize(gW, gH)
    if view._gaugeSubFs then
        view._gaugeSubFs:ClearAllPoints()
        view._gaugeSubFs:SetPoint("BOTTOM", view._gaugeWrap, "BOTTOM", 0, 0)
    end

    -- Position 5 outer zone labels cleanly around the gauge arc
    local zl = view._gaugeZoneLbls
    zl[1]:ClearAllPoints(); zl[1]:SetPoint("RIGHT",  view._gauge, "LEFT",     -6, -16)
    zl[2]:ClearAllPoints(); zl[2]:SetPoint("RIGHT",  view._gauge, "TOPLEFT",  -1, -15)
    zl[3]:ClearAllPoints(); zl[3]:SetPoint("BOTTOM", view._gauge, "TOP",       0,  3)
    zl[4]:ClearAllPoints(); zl[4]:SetPoint("LEFT",   view._gauge, "TOPRIGHT",  1, -15)
    zl[5]:ClearAllPoints(); zl[5]:SetPoint("LEFT",   view._gauge, "RIGHT",     6, -16)

    view._voteWrap:ClearAllPoints()
    view._voteWrap:SetPoint("TOPLEFT", view._gaugeBody, "TOPLEFT", 0, -(gWrapH + 1))
    view._voteWrap:SetSize(innerW, voteH)

    local halfSub = floor((innerW - 8) * 0.5)
    local subBotOff = ctxH + 4
    view._oscCard:ClearAllPoints()
    view._oscCard:SetPoint("BOTTOMLEFT", view._gaugeBody, "BOTTOMLEFT", 0, subBotOff)
    view._oscCard:SetSize(halfSub, subH)
    view._maCard:ClearAllPoints()
    view._maCard:SetPoint("BOTTOMRIGHT", view._gaugeBody, "BOTTOMRIGHT", 0, subBotOff)
    view._maCard:SetSize(halfSub, subH)

    -- Bottom 20px Context Strip (Left = Catalyst Pill, Right = Economic Bound Pill)
    view._ctxStrip:ClearAllPoints()
    view._ctxStrip:SetPoint("BOTTOMLEFT", view._gaugeBody, "BOTTOMLEFT", 0, 0)
    view._ctxStrip:SetPoint("BOTTOMRIGHT", view._gaugeBody, "BOTTOMRIGHT", 0, 0)
    view._ctxStrip:SetHeight(ctxH)
    local catW = max(84, floor(innerW * 0.56))
    local econW = max(68, innerW - catW - 4)
    view._ctxCatPill:ClearAllPoints()
    view._ctxCatPill:SetPoint("TOPLEFT", view._ctxStrip, "TOPLEFT", 0, 0)
    view._ctxCatPill:SetSize(catW, ctxH)
    view._ctxEconPill:ClearAllPoints()
    view._ctxEconPill:SetPoint("TOPRIGHT", view._ctxStrip, "TOPRIGHT", 0, 0)
    view._ctxEconPill:SetSize(econW, ctxH)

    -- 15-Signal Drawer Columns
    local dInnerW = max(120, rateW - 16)
    local dColW = floor((dInnerW - 6) * 0.5)
    local dInnerH = max(120, h1 - C.MOD_HDR_H - 11)
    H.layoutSigCol(view, view._sigOscCol, false, 7, dColW, dInnerH)
    H.layoutSigCol(view, view._sigMaCol, true, 8, dColW, dInnerH)

    -- Card 2: Pivot Points
    view._pivCard:ClearAllPoints()
    view._pivCard:SetPoint("TOPLEFT", rp, "TOPLEFT", 0, -h1)
    view._pivCard:SetSize(rateW, h2)
    local pW1 = floor(innerW * 0.28)
    local pW2 = floor(innerW * 0.25)
    local pW3 = floor(innerW * 0.25)
    local pX = view._pivColX
    pX[1] = 2; pX[2] = pW1 + pW2; pX[3] = pW1 + pW2 + pW3; pX[4] = innerW - 2
    view._pivTh[1]:ClearAllPoints(); view._pivTh[1]:SetPoint("LEFT", view._pivThead, "LEFT", 2, 1)
    for c = 2, 4 do
        view._pivTh[c]:ClearAllPoints()
        view._pivTh[c]:SetPoint("RIGHT", view._pivThead, "LEFT", pX[c], 1)
    end
    view._pivInnerW = innerW
    view._pivBodyH = max(110, h2 - C.MOD_HDR_H - 5)

    -- Card 3: AH Ask Ladder & Reset Cost
    view._bookCard:ClearAllPoints()
    view._bookCard:SetPoint("TOPLEFT", rp, "TOPLEFT", isThreeCol and rateW or 0, isThreeCol and 0 or -(h1 + h2))
    view._bookCard:SetSize(bkW, h3)
    if view._bookLeftSep then
        if isThreeCol then
            view._bookLeftSep:ClearAllPoints()
            view._bookLeftSep:SetPoint("TOPLEFT", rp, "TOPLEFT", rateW, 0)
            view._bookLeftSep:SetSize(1, bodyH)
            view._bookLeftSep:Show()
        else
            view._bookLeftSep:Hide()
        end
    end
    local bookInnerW = max(120, bkW - 20)
    local bInnerH = max(130, h3 - C.MOD_HDR_H - 12)
    local depthH = isThreeCol and H.clamp(floor(bInnerH * 0.19), 52, 86) or H.clamp(floor(bInnerH * 0.20), 40, 68)
    local refH = bInnerH >= 240 and 32 or 26
    local refGap = 5
    local imbH = 20
    local lhH = 15

    view._obDepthBox:ClearAllPoints()
    view._obDepthBox:SetPoint("TOPLEFT", view._obBody, "TOPLEFT", 0, -(imbH + 4))
    view._obDepthBox:SetSize(bookInnerW, depthH)
    view._depthPane:ClearAllPoints()
    view._depthPane:SetPoint("TOPLEFT", view._obDepthBox, "TOPLEFT", 1, -1)
    view._depthPane:SetSize(max(60, bookInnerW - 2), max(30, depthH - 2))

    local lhY = imbH + 4 + depthH + 5
    view._obLHead:ClearAllPoints()
    view._obLHead:SetPoint("TOPLEFT", view._obBody, "TOPLEFT", 0, -lhY)
    view._obLHead:SetSize(bookInnerW, lhH)
    local ox = view._obColX
    ox[1] = 5; ox[2] = floor(bookInnerW * 0.43); ox[3] = floor(bookInnerW * 0.64); ox[4] = bookInnerW - 6
    view._obTh[1]:ClearAllPoints(); view._obTh[1]:SetPoint("LEFT", view._obLHead, "LEFT", ox[1], 1)
    for c = 2, 4 do
        view._obTh[c]:ClearAllPoints()
        view._obTh[c]:SetPoint("RIGHT", view._obLHead, "LEFT", ox[c], 1)
    end
    if view._obThHits then
        local split12 = max(44, ox[2] - 28)
        for c = 1, 4 do
            local hit = view._obThHits[c]
            local x1, x2
            if c == 1 then x1, x2 = 0, split12
            elseif c == 2 then x1, x2 = split12, ox[2] + 2
            elseif c == 3 then x1, x2 = ox[2] + 2, ox[3] + 2
            else x1, x2 = ox[3] + 2, bookInnerW end
            hit:ClearAllPoints()
            hit:SetPoint("TOPLEFT", view._obLHead, "TOPLEFT", x1, 0)
            hit:SetSize(max(20, x2 - x1), lhH)
        end
    end

    -- Bottom Honest Buying Reference Strip (anchored to bottom of _obBody)
    view._obRefStrip:ClearAllPoints()
    view._obRefStrip:SetPoint("BOTTOMLEFT", view._obBody, "BOTTOMLEFT", 0, 0)
    view._obRefStrip:SetPoint("BOTTOMRIGHT", view._obBody, "BOTTOMRIGHT", 0, 0)
    view._obRefStrip:SetHeight(refH)
    local rGap = 4
    local boxW = max(40, floor((bookInnerW - rGap * 2) / 3))
    local refPadY = refH >= 30 and 4 or 2
    for i = 1, 3 do
        local box = view._obRefBoxes[i]
        local bx = (i - 1) * (boxW + rGap)
        local bw = (i == 3) and max(40, bookInnerW - bx) or boxW
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", view._obRefStrip, "TOPLEFT", bx, 0)
        box:SetSize(bw, refH)
        box._lbl:ClearAllPoints(); box._lbl:SetPoint("TOP", box, "TOP", 0, -refPadY)
        box._val:ClearAllPoints(); box._val:SetPoint("BOTTOM", box, "BOTTOM", 0, refPadY)
    end

    -- Up to 10 REAL ascending Ask Tier rows between lHead and refStrip
    local rowStartY = lhY + lhH + 2
    local ladderAvail = max(36, bInnerH - rowStartY - refH - refGap)
    local obRowH, maxVis
    if ladderAvail >= 129 then
        maxVis = 10
        obRowH = H.clamp(floor((ladderAvail - 9) / 10), 12, 20)
    else
        obRowH = 13
        maxVis = H.clamp(floor((ladderAvail + 1) / (obRowH + 1)), 2, 10)
    end

    local rowY = rowStartY
    for i = 1, 10 do
        local r = view._obAskRows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", view._obBody, "TOPLEFT", 0, -rowY)
        r:SetSize(bookInnerW, obRowH)
        r._px:ClearAllPoints();  r._px:SetPoint("LEFT", r, "LEFT", ox[1], 0)
        r._qty:ClearAllPoints(); r._qty:SetPoint("RIGHT", r, "LEFT", ox[2], 0)
        r._cum:ClearAllPoints(); r._cum:SetPoint("RIGHT", r, "LEFT", ox[3], 0)
        r._not:ClearAllPoints(); r._not:SetPoint("RIGHT", r, "LEFT", ox[4], 0)
        rowY = rowY + obRowH + 1
    end

    view._obEmptyFs:ClearAllPoints()
    view._obEmptyFs:SetPoint("CENTER", view._obBody, "TOP", 0, -(rowStartY + floor(ladderAvail * 0.5)))

    view._rightW = rateW
    view._bookW = bkW
    view._obInnerW = bookInnerW
    view._obRowH = obRowH
    view._obRowStartY = rowStartY
    view._obMaxVisRows = maxVis
end

---------------------------------------------------------------------------------------------------
-- 5. Data-Driven Section Renderers (Zero Runtime Allocations)
---------------------------------------------------------------------------------------------------
function H.renderTopBar(view, snap)
    local sec = snap.security
    local activeSym = sec and sec.sym or view._ticker
    local bySym = view._bySym
    for k in pairs(bySym) do bySym[k] = nil end
    if type(snap.watchlist) == "table" then
        for i = 1, #snap.watchlist do
            bySym[snap.watchlist[i].sym] = snap.watchlist[i]
        end
    end

    local isDynamic = not C.FIXED_SYM_MAP[activeSym]
    for i = 1, #view._primChips do
        local btn = view._primChips[i]
        if btn._isDynamic then
            btn._hasDynamic = isDynamic
            if isDynamic and sec then
                btn._sym = sec.sym
                btn._tipName = sec.name
                btn._active = true
                local hasPct = (sec.dayPct ~= nil) and (sec.dataMode ~= "spot_only")
                local pct = hasPct and sec.dayPct or 0
                local up = pct >= 0
                local pxStr = H.fmtTickerGold(sec.lastPrice)
                local pctStr = hasPct and (H.fmtSign(pct, 2) .. "%") or "--"
                btn._symFs:SetText(sec.sym)
                btn._pxFs:SetText(pxStr)
                btn._chgFs:SetText(pctStr)
                btn._tipBody = format("Spot %s | 1D: %s. Click to view technical chart.", pxStr, pctStr)
                H.stylePill(btn, C.COL.bgActive, C.COL.cobalt)
                H.setTextCol(btn._symFs, C.COL.textWhite)
                if hasPct then
                    H.stylePill(btn._chgPill, up and C.COL.bullBg or C.COL.bearBg, nil)
                    H.setTextCol(btn._chgFs, up and C.COL.bullText or C.COL.bearText)
                else
                    H.stylePill(btn._chgPill, C.COL.bgRecess, nil)
                    H.setTextCol(btn._chgFs, C.COL.textMuted)
                end
            end
        else
            local sym = C.PRIMARY_SYMS[i]
            local w = bySym[sym]
            local isAct = (sym == activeSym)
            btn._sym = sym
            btn._active = isAct
            btn._tipName = w and w.name or sym
            local hasPx = (w ~= nil) and (tonumber(w.lastPrice) ~= nil)
            local px = hasPx and w.lastPrice or nil
            local hasPct = (w ~= nil) and (w.dayPct ~= nil) and (w.dataMode ~= "spot_only")
            local pct = hasPct and w.dayPct or 0
            local up = pct >= 0
            local pxStr = hasPx and H.fmtTickerGold(px) or "--"
            local pctStr = hasPct and (H.fmtSign(pct, 2) .. "%") or "--"
            btn._symFs:SetText(sym)
            btn._pxFs:SetText(pxStr)
            btn._chgFs:SetText(pctStr)
            btn._tipBody = format("Spot %s | 1D: %s. Click to switch technical chart.", pxStr, pctStr)
            H.stylePill(btn, isAct and C.COL.bgActive or C.COL.bgPill, isAct and C.COL.cobalt or C.COL.borderChipPrim)
            H.setTextCol(btn._symFs, isAct and C.COL.textWhite or C.COL.textPrimary)
            if hasPct then
                H.stylePill(btn._chgPill, up and C.COL.bullBg or C.COL.bearBg, nil)
                H.setTextCol(btn._chgFs, up and C.COL.bullText or C.COL.bearText)
            else
                H.stylePill(btn._chgPill, C.COL.bgRecess, nil)
                H.setTextCol(btn._chgFs, C.COL.textMuted)
            end
        end
    end

    for i = 1, #view._secChips do
        local btn = view._secChips[i]
        local sym = C.SECONDARY_SYMS[i]
        local w = bySym[sym]
        local isAct = (sym == activeSym)
        btn._sym = sym
        btn._active = isAct
        btn._tipName = w and w.name or sym
        local hasPx = (w ~= nil) and (tonumber(w.lastPrice) ~= nil)
        local px = hasPx and w.lastPrice or nil
        local hasPct = (w ~= nil) and (w.dayPct ~= nil) and (w.dataMode ~= "spot_only")
        local pct = hasPct and w.dayPct or 0
        local up = pct >= 0
        local pxStr = hasPx and H.fmtTickerGold(px) or "--"
        local pctStr = hasPct and (H.fmtSign(pct, 1) .. "%") or "--"
        btn._symFs:SetText(sym)
        btn._chgFs:SetText(pctStr)
        btn._tipBody = format("Spot %s | 1D: %s. Click to switch technical chart.", pxStr, pctStr)
        H.stylePill(btn, isAct and C.COL.bgActive or C.COL.bgPillMini, isAct and C.COL.cobalt or C.COL.borderChipMini)
        H.setTextCol(btn._symFs, isAct and C.COL.textWhite or C.COL.textName)
        H.setTextCol(btn._chgFs, hasPct and (up and C.COL.bull or C.COL.bear) or C.COL.textMuted)
    end

    local effTf = H.effectiveTfKey(view, snap)
    local fbFrom = snap.meta and snap.meta.tfFallbackFrom
    local nBars = snap.bars and #snap.bars or 0
    for i = 1, #view._tfBtns do
        local b = view._tfBtns[i]
        local isAct = (b._tfKey == effTf)
        b._active = isAct
        H.stylePill(b, isAct and C.COL.cobalt or C.COL.bgRecess, nil)
        H.setTextCol(b._txt, isAct and C.COL.textWhite or C.COL.textSec)
        b._tipTitle = format("Timeframe: %s", tostring(b._tfKey))
        if fbFrom and fbFrom == b._tfKey then
            b._tipBody = format("Requested %s had <2 real buckets; displaying %s (%d bars) instead.", tostring(fbFrom), tostring(effTf), nBars)
        elseif isAct then
            b._tipBody = format("Active chart timeframe (%d bars shown).", nBars)
        else
            b._tipBody = format("Switch chart candles and technical signals to %s.", tostring(b._tfKey))
        end
    end

    local lastBar = snap.bars and snap.bars[#snap.bars]
    local meta = snap.meta
    local dataMode = (meta and meta.dataMode) or (sec and sec.dataMode) or "live"
    local isAnchored = (dataMode == "anchored")
    local reg = (meta and meta.region) or "EU"
    local stStr = (meta and type(meta.serverTimeStr) == "string" and meta.serverTimeStr ~= "")
        and meta.serverTimeStr
        or H.fmtServerHHMM(lastBar and lastBar.ts)
    local hhmm = stStr:match("(%d%d:%d%d)%s*ST") or "--:--"

    local liveEv = nil
    if not isAnchored and type(snap.calendar) == "table" then
        for i = 1, #snap.calendar do
            local ev = snap.calendar[i]
            if ev and ev.isLive then
                if ev.id == "prime_raid_night" then
                    liveEv = ev
                    break
                elseif not liveEv then
                    liveEv = ev
                end
            end
        end
    end

    local liveText
    local isLiveEv = false
    if isAnchored then
        liveText = format("%s %s | OFFLINE", tostring(reg), tostring(stStr))
    elseif liveEv then
        isLiveEv = true
        local shortT = H.compactLiveEventTitle(liveEv) or tostring(liveEv.title or "Event")
        local suffix = format(" | %s ST", hhmm)
        local maxT = max(6, 30 - 6 - #suffix)
        liveText = "LIVE: " .. H.truncText(shortT, maxT) .. suffix
    elseif meta and type(meta.statusBadge) == "string" and meta.statusBadge ~= "" then
        local rawB = meta.statusBadge:gsub("%s*|%s*LIVE AH$", "")
        if string.find(rawB, "^LIVE:") then
            isLiveEv = true
            if #rawB > 30 then
                local suffix = format(" | %s ST", hhmm)
                local body = rawB:gsub("^LIVE:%s*", ""):gsub("%s*|.*$", ""):gsub("Darkmoon Faire", "DMF")
                local maxT = max(6, 30 - 6 - #suffix)
                liveText = "LIVE: " .. H.truncText(body, maxT) .. suffix
            else
                liveText = rawB
            end
        else
            liveText = H.truncText(rawB, 30)
        end
    else
        liveText = format("%s %s", tostring(reg), tostring(stStr))
    end

    local liveBg, liveBrd, liveTxtCol, dotCol
    if isAnchored then
        liveBg, liveBrd, liveTxtCol, dotCol = C.COL.bgOfflinePill, C.COL.offlineBorder, C.COL.offlineText, C.COL.offlineDot
    elseif isLiveEv then
        liveBg, liveBrd, liveTxtCol, dotCol = C.COL.goldBg, C.COL.gold, C.COL.gold, C.COL.gold
    else
        liveBg, liveBrd, liveTxtCol, dotCol = C.COL.bgLivePill, C.COL.bull, C.COL.bullText, C.COL.bullDot
    end
    view._livePill._restBg = liveBg
    view._livePill._restBrd = liveBrd
    H.stylePill(view._livePill, liveBg, liveBrd)
    H.setTextCol(view._livePill._txt, liveTxtCol)
    if view._livePill._dot and view._livePill._dot.SetVertexColor then
        view._livePill._dot:SetVertexColor(dotCol[1], dotCol[2], dotCol[3], 1.0)
    end
    view._livePill._txt:SetText(liveText)
    view._livePill._tipTitle = liveText
    local modeDesc = isAnchored and "Offline Anchored Baseline (no live snapshot loaded)"
        or (dataMode == "spot_only" and "Live Spot Only (no 24H/7D history)" or "Live Realm Snapshot")
    view._livePill._tipBody = format(
        "Region: %s | Server clock: %s | Mode: %s.%s",
        tostring(reg), tostring(stStr), modeDesc,
        liveEv and format(" Active event: %s.", tostring(liveEv.title or "")) or ""
    )
    H.layoutTopBar(view, view._w or 1440, view._compactH and 32 or C.TOPBAR_H)
end

function H.renderChartHeader(view, snap, barIdx)
    local sec = snap.security
    local bars = snap.bars
    local ind = snap.ind or EMPTY_TBL
    if not sec or not bars or #bars == 0 then return end
    local idx = H.clamp(barIdx or #bars, 1, #bars)
    local b = bars[idx]
    local pb = (idx > 1) and bars[idx - 1] or b
    local isSpotOnly = H.isSpotOnlySnap(snap)
    local hasVarVol = H.hasVariableVol(snap)
    local hasDayPct = (not isSpotOnly) and (sec.dayPct ~= nil)
    local isUp24 = (sec.dayChg or 0) >= 0
    local isBarUp = (b.close or 0) >= (b.open or 0)
    local barChg = (b.close or 0) - (pb.close or 0)
    local barPct = (pb.close and pb.close > 0) and ((barChg / pb.close) * 100.0) or 0
    local effTf = H.effectiveTfKey(view, snap)
    local cw = view._centerW or 900

    -- Row 1: Identity + Price + OHLCV
    view._qSymFs:SetText(sec.sym or "TITAN")
    view._qNameFs:SetText(sec.name or "")
    local secTag = format("%s | %s", tostring(sec.sector or "COMMODITY"):upper(), H.factionAhLabel(snap.meta and snap.meta.econKey))
    view._qMetaPill._txt:SetText(secTag)
    local metaW = max(96, floor(H.estTextW(view._qMetaPill._txt, secTag, 8.5) + 14))
    view._qMetaPill:SetWidth(metaW)
    view._qMetaPill:ClearAllPoints()
    view._qMetaPill:SetPoint("LEFT", view._qNameFs, "RIGHT", 7, 0)

    local lastStr = H.fmtTickerGold(sec.lastPrice)
    view._qLastFs:SetText(lastStr)
    H.setTextCol(view._qLastFs, hasDayPct and (isUp24 and C.COL.bull or C.COL.bear) or C.COL.textWhite)
    view._qLastFs:ClearAllPoints()
    view._qLastFs:SetPoint("LEFT", view._qMetaPill, "RIGHT", 8, 0)

    local deltaStr
    local tfBadgeTxt
    if hasDayPct then
        local apx = abs(tonumber(sec.lastPrice) or 0)
        local cDec = (apx > 0 and apx < 0.05) and 4 or ((apx > 0 and apx < 0.25) and 3 or 2)
        deltaStr = format("%sg (%s%%)", H.fmtSign(sec.dayChg or 0, cDec), H.fmtSign(sec.dayPct or 0, 2))
        H.setTextCol(view._qDeltaFs, isUp24 and C.COL.bull or C.COL.bear)
        tfBadgeTxt = (effTf == "1D" or sec.prevCloseLabel == "Prior Day") and "1D" or "24H"
    else
        deltaStr = "-- (--)"
        H.setTextCol(view._qDeltaFs, C.COL.textMuted)
        tfBadgeTxt = "SPOT"
    end
    view._qDeltaFs:SetText(deltaStr)
    view._qDeltaFs:ClearAllPoints()
    view._qDeltaFs:SetPoint("LEFT", view._qLastFs, "RIGHT", 6, -1)

    if view._qTf24Pill._txt then
        view._qTf24Pill._txt:SetText(tfBadgeTxt)
    end
    local tf24W = max(26, floor(H.estTextW(view._qTf24Pill._txt, tfBadgeTxt, 8) + 10))
    view._qTf24Pill:SetWidth(tf24W)
    view._qTf24Pill:ClearAllPoints()
    view._qTf24Pill:SetPoint("LEFT", view._qDeltaFs, "RIGHT", 5, 0)

    local cHex = isBarUp and C.HEX.bull or C.HEX.bear
    local barChgHex = (barChg >= 0) and C.HEX.bull or C.HEX.bear
    local ohlcvStr
    if isSpotOnly then
        ohlcvStr = format("|cff%sSpot|r %s  |cff%sNo 24H/7D history|r", C.HEX.muted, lastStr, C.HEX.muted)
    elseif hasVarVol then
        ohlcvStr = format(
            "|cff%sO|r %s  |cff%sH|r %s  |cff%sL|r %s  |cff%sC|r |cff%s%s|r  |cff%sVol|r %s  |cff%sBar|r |cff%s%s%%|r",
            C.HEX.muted, H.fmtPx(b.open),
            C.HEX.muted, H.fmtPx(b.high),
            C.HEX.muted, H.fmtPx(b.low),
            C.HEX.muted, cHex, H.fmtPx(b.close),
            C.HEX.muted, H.fmtInt(b.volume),
            C.HEX.muted, barChgHex, H.fmtSign(barPct, 2)
        )
    else
        ohlcvStr = format(
            "|cff%sO|r %s  |cff%sH|r %s  |cff%sL|r %s  |cff%sC|r |cff%s%s|r  |cff%sBar|r |cff%s%s%%|r",
            C.HEX.muted, H.fmtPx(b.open),
            C.HEX.muted, H.fmtPx(b.high),
            C.HEX.muted, H.fmtPx(b.low),
            C.HEX.muted, cHex, H.fmtPx(b.close),
            C.HEX.muted, barChgHex, H.fmtSign(barPct, 2)
        )
    end
    view._ohlcvPill._txt:SetText(ohlcvStr)
    local ohlcvW = max(hasVarVol and 240 or 190, floor(H.estTextW(view._ohlcvPill._txt, ohlcvStr, 9.6) + 12))
    view._ohlcvPill:SetWidth(ohlcvW)

    -- Hide secondary 24H/1D pill only if viewport is tight so OHLCV never overlaps Quote
    local leftUsed = 12 + H.estTextW(view._qSymFs, sec.sym, 14.5) + 7 + H.estTextW(view._qNameFs, sec.name, 11) + 7 + metaW + 8
        + H.estTextW(view._qLastFs, lastStr, 15.5) + 6 + H.estTextW(view._qDeltaFs, deltaStr, 10.5)
    if leftUsed + tf24W + 6 > cw - ohlcvW - 12 then
        view._qTf24Pill:Hide()
    else
        view._qTf24Pill:Show()
    end

    -- Row 2: Honest real AH quote subtitle (Ask #1 | 7D Avg | Listed | Est/d)
    if view._qSubFs then
        local _, cutPct, _, beMarkupPct = H.ahCutInfo(snap)
        local ob = snap.orderBook
        local ask1 = ob and ob.asks and ob.asks[1]
        local minAskPx = (sec.minAskPx and sec.minAskPx > 0 and sec.minAskPx)
            or (ob and ob.minAsk and ob.minAsk > 0 and ob.minAsk)
            or (ask1 and tonumber(ask1.px) and tonumber(ask1.px) > 0 and tonumber(ask1.px))
            or sec.lastPrice or 0
        local rawAskPx = (sec.rawMinAskPx and sec.rawMinAskPx > 0 and sec.rawMinAskPx)
            or (ob and ob.rawMinAsk and ob.rawMinAsk > 0 and ob.rawMinAsk)
            or minAskPx
        local minAskQty
        if ask1 and tonumber(ask1.px) and abs(tonumber(ask1.px) - minAskPx) <= 0.005 then
            minAskQty = floor((tonumber(ask1.qty) or 0) + 0.5)
        else
            minAskQty = floor((tonumber(sec.minAskQty) or (ask1 and tonumber(ask1.qty)) or 0) + 0.5)
        end
        local rawMkt7d = (sec.marketAvg7d and sec.marketAvg7d > 0 and sec.marketAvg7d)
            or (ob and ob.marketAvg7d and ob.marketAvg7d > 0 and ob.marketAvg7d)
            or 0
        local hasMkt7d = rawMkt7d > 0 and (not isSpotOnly)
        local mkt7d = hasMkt7d and rawMkt7d or (isSpotOnly and 0 or (sec.lastPrice or 0))
        local vsPct = tonumber(sec.vsMarketPct)
        if vsPct == nil and mkt7d > 0 then
            vsPct = ((rawAskPx - mkt7d) / mkt7d) * 100.0
        end
        -- Unified color semantics: >= 0 green (above 7D Avg), < 0 red (below 7D Avg)
        local vsHex = (vsPct or 0) >= 0 and C.HEX.bull or C.HEX.bear
        local listedQty = tonumber(sec.listedQty) or (ob and (ob.totalListed or ob.totalAskQty)) or 0
        local salesInfo = (sec.itemID and ns.GetSalesDisplayInfo)
            and ns.GetSalesDisplayInfo(sec.itemID, snap.econKey or (snap.meta and snap.meta.econKey)) or nil
        local sRate = salesInfo and tonumber(salesInfo.salesPerDay) or nil
        local estDaily = (sRate and sRate == sRate and sRate ~= math.huge and sRate ~= -math.huge) and sRate or nil
        local fromSecFallback = false
        if estDaily == nil then
            local secEst = tonumber(sec.estDailySold)
            if secEst and secEst == secEst and secEst ~= math.huge and secEst ~= -math.huge and secEst > 0 then
                estDaily = secEst
                fromSecFallback = true
            end
        end
        local estDailyStr
        if estDaily == nil then
            estDailyStr = "--"
        elseif estDaily > 0 and estDaily < 0.05 then
            estDailyStr = "<0.1"
        elseif estDaily > 0 and estDaily < 10 then
            estDailyStr = format("%.1f", estDaily)
        else
            estDailyStr = H.fmtInt(estDaily)
        end
        local estVelNote
        if salesInfo and estDaily ~= nil and not fromSecFallback then
            estVelNote = format(" (%s, %s; hourly snapshot est.)",
                tostring(salesInfo.shortScopeLabel or salesInfo.scopeLabel or "AH Snap Est."),
                tostring(salesInfo.windowTag or "7d avg"))
        elseif fromSecFallback then
            estVelNote = " (snapshot velocity est.)"
        else
            estVelNote = " (unmeasured; no hourly sales feed)"
        end
        local askQtyTxt = minAskQty > 0 and format(" x%s", H.fmtInt(minAskQty)) or ""
        local mkt7dStr = mkt7d > 0 and H.fmtTickerGold(mkt7d) or "--"
        local askStr = H.fmtTickerGold(minAskPx)
        local subStr
        if cw < 760 or not hasMkt7d then
            subStr = format(
                "|cff%sAsk #1|r |cff%s%s%s|r | |cff%s7D Avg|r |cff%s%s|r | |cff%sListed|r |cff%s%s|r | |cff%sEst/d|r |cff%s%s|r",
                C.HEX.muted, C.HEX.primary, askStr, cw < 760 and "" or askQtyTxt,
                C.HEX.muted, C.HEX.gold, mkt7dStr,
                C.HEX.muted, C.HEX.primary, H.fmtInt(listedQty),
                C.HEX.muted, C.HEX.cyan, estDailyStr
            )
        else
            subStr = format(
                "|cff%sAsk #1|r |cff%s%s%s|r | |cff%s7D Avg|r |cff%s%s|r |cff%s(%s%%)|r | |cff%sListed|r |cff%s%s|r | |cff%sEst/d|r |cff%s%s|r",
                C.HEX.muted, C.HEX.primary, askStr, askQtyTxt,
                C.HEX.muted, C.HEX.gold, mkt7dStr, vsHex, H.cleanNegZeroStr(H.fmtSign(vsPct or 0, 1)),
                C.HEX.muted, C.HEX.primary, H.fmtInt(listedQty),
                C.HEX.muted, C.HEX.cyan, estDailyStr
            )
        end
        view._qSubFs:SetText(subStr)
        if view._qSubHit then
            view._qSubHit:SetWidth(max(180, min(cw - 24, floor(H.estTextW(view._qSubFs, subStr, 8.8) + 12))))
            view._qSubHit._tipTitle = "Real AH Quote Context (vs 7D Avg)"
            if hasMkt7d then
                view._qSubHit._tipBody = format(
                    "Ask #1 (%s) is %s%% vs 7D Market Avg (%s). Green = above 7D avg; Red = below 7D avg (flipping back to 7D avg needs <= -%.2f%% vs 7D Avg, i.e. +%.2f%% markup, to clear the %d%% AH cut). Listed: %s | Est/d sold: %s%s.",
                    askStr, H.cleanNegZeroStr(H.fmtSign(vsPct or 0, 1)), mkt7dStr,
                    cutPct, beMarkupPct, cutPct,
                    H.fmtInt(listedQty), estDailyStr, estVelNote
                )
            else
                view._qSubHit._tipBody = format(
                    "Live spot Ask #1 is %s with %s units listed (no 24H/7D history available yet). Est/d sold: %s%s.",
                    askStr, H.fmtInt(listedQty), estDailyStr, estVelNote
                )
            end
        end
    end

    -- Row 3: 8 Compact Interactive Indicator Toggle Pills + Bar Counter Badge
    local fbFrom = snap.meta and snap.meta.tfFallbackFrom
    local dataMode = (snap.meta and snap.meta.dataMode) or sec.dataMode or "live"
    local barCntStr
    if isSpotOnly then
        barCntStr = "1 SPOT BAR"
    elseif dataMode == "anchored" then
        barCntStr = format("%d BASELINE BARS", #bars)
    elseif fbFrom then
        barCntStr = format("%d REAL BARS (%s)", #bars, tostring(effTf))
    else
        barCntStr = format("%d REAL BARS", #bars)
    end
    view._barBadge._txt:SetText(barCntStr)
    local badgeW = max(86, floor(H.estTextW(view._barBadge._txt, barCntStr, 8.3) + 12))
    view._barBadge:SetWidth(badgeW)
    view._barBadge._tipTitle = barCntStr
    view._barBadge._tipBody = format(
        "Timeframe: %s (%d bars%s). Warmup gates: RSI 15b, STOCH 18b, MACD 34b, SMA50 50b.",
        tostring(effTf), #bars,
        fbFrom and format(", fallback from %s", tostring(fbFrom)) or ""
    )

    local ov = (snap.panes and snap.panes.price and snap.panes.price.overlays)
        or snap.overlays
        or (snap.panes and snap.panes.price)
        or EMPTY_TBL
    local ema9Val = ind.ema9 and ind.ema9[idx]
    local ema21Val = ind.ema21 and ind.ema21[idx]
    local sma50Val = ind.sma50 and ind.sma50[idx]
    local sma50Warmed
    if ov.sma50Warmed ~= nil then
        sma50Warmed = (ov.sma50Warmed == true)
    elseif ind.sma50Warmed ~= nil then
        sma50Warmed = (ind.sma50Warmed == true)
    else
        sma50Warmed = (not isSpotOnly) and (sma50Val ~= nil) and (#bars >= 50)
    end
    local bbUp = ind.bbUpper and ind.bbUpper[idx]
    local bbLo = ind.bbLower and ind.bbLower[idx]
    local bbPeriod = tonumber(ov.bbPeriod) or tonumber(ind.bbPeriod) or min(20, max(1, #bars))
    local pctB = ind.bbPctB and ind.bbPctB[idx] or 0.5
    local rsiV = ind.rsi14 and ind.rsi14[idx]
    local skV = ind.stochK and ind.stochK[idx]
    local sdV = ind.stochD and ind.stochD[idx]
    local pMacd = snap.panes and snap.panes.macd
    local macdNeed = (pMacd and tonumber(pMacd.barsNeed)) or 34
    local macdHave = (pMacd and tonumber(pMacd.barsHave)) or #bars
    local macdWarmed
    if pMacd and pMacd.isWarmed ~= nil then
        macdWarmed = (pMacd.isWarmed == true)
    else
        macdWarmed = (macdHave >= macdNeed)
    end

    local texts = view._legTexts
    texts[1] = (not isSpotOnly and ema9Val ~= nil)
        and format("|cff%sEMA9|r %s", C.HEX.sec, H.fmtPx(ema9Val))
        or format("|cff%sEMA9|r |cff%sN/A|r", C.HEX.muted, C.HEX.muted)
    texts[2] = (not isSpotOnly and ema21Val ~= nil)
        and format("|cff%sEMA21|r %s", C.HEX.sec, H.fmtPx(ema21Val))
        or format("|cff%sEMA21|r |cff%sN/A|r", C.HEX.muted, C.HEX.muted)
    texts[3] = (sma50Warmed and sma50Val ~= nil)
        and format("|cff%sSMA50|r %s", C.HEX.sec, H.fmtPx(sma50Val))
        or format("|cff%sSMA50|r |cff%sN/A|r", C.HEX.muted, C.HEX.muted)
    texts[4] = (not isSpotOnly and bbUp ~= nil and bbLo ~= nil)
        and format("|cff%sBB|r %s/%s", C.HEX.sec, H.fmtPx(bbUp), H.fmtPx(bbLo))
        or format("|cff%sBB|r |cff%sN/A|r", C.HEX.muted, C.HEX.muted)
    texts[5] = format("|cff%sRSI|r", C.HEX.violet)
    texts[6] = format("|cff%sSTOCH|r", C.HEX.sky)
    texts[7] = format("|cff%sMACD|r", C.HEX.cobalt)
    texts[8] = format("|cff%sPIVOTS|r", C.HEX.gold)

    -- Update dynamic tooltips on Row 3 pills (zero closures)
    if view._legPills[3] then
        view._legPills[3]._tip = sma50Warmed
            and format("Toggle SMA(50) baseline trend curve (%s).", H.fmtPx(sma50Val))
            or format("SMA(50) requires 50 bars to warm up (%d/50 bars available; hidden until warmed).", #bars)
    end
    if view._legPills[4] then
        view._legPills[4]._tip = (bbUp and bbLo)
            and format("Toggle Bollinger Bands (%d, 2): %s / %s | %%B: %.2f.", bbPeriod, H.fmtPx(bbUp), H.fmtPx(bbLo), pctB)
            or "Bollinger Bands unavailable without multi-bar history."
    end
    local rsiShown = H.isSubPaneShown(view, snap, "rsi")
    local stochShown = H.isSubPaneShown(view, snap, "stoch")
    local macdShown = H.isSubPaneShown(view, snap, "macd")
    if view._legPills[5] then
        if (not rsiShown) and view._vis.rsi ~= false then
            view._legPills[5]._tip = format("Auto-collapsed during warmup (%d/15b). Click to expand.", #bars)
        else
            view._legPills[5]._tip = format(
                "Click to %s RSI(14) pane.%s",
                rsiShown and "collapse" or "expand",
                rsiV and format(" Current RSI: %.2f%s.", rsiV, (#bars < 15) and format(" (warmup %d/15b)", #bars) or "") or ""
            )
        end
    end
    if view._legPills[6] then
        view._legPills[6]._tip = format(
            "Click to %s Stochastic(14,3,3) pane (collapsed by default; always scored in Signals Drawer).%s",
            stochShown and "collapse" or "expand",
            (skV and sdV) and format(" Current %%K/%%D: %.1f / %.1f.", skV, sdV) or ""
        )
    end
    if view._legPills[7] then
        if (not macdShown) and view._vis.macd ~= false then
            view._legPills[7]._tip = format("Auto-collapsed during warmup (%d/%db). Click to expand.", macdHave, macdNeed)
        else
            view._legPills[7]._tip = format(
                "Click to %s MACD(12,26,9) pane.%s",
                macdShown and "collapse" or "expand",
                macdWarmed and "" or format(" Warmup %d/%db - not voting.", macdHave, macdNeed)
            )
        end
    end

    local xCur = 10
    local xLim = cw - badgeW - 14
    local legY = view._legYBottom or 5
    local legH = view._legH or 22
    for i = 1, #view._legPills do
        local b = view._legPills[i]
        local on
        if b._key == "rsi" or b._key == "stoch" or b._key == "macd" then
            on = H.isSubPaneShown(view, snap, b._key)
        else
            on = view._vis[b._key]
        end
        local isUnwarmedSma = (b._key == "sma50" and not sma50Warmed)
        local txt = texts[i]
        if (not on) or isUnwarmedSma then
            local plain = txt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            b._txt:SetText(plain)
            H.setTextCol(b._txt, C.COL.textMuted)
            H.stylePill(b, C.COL.bgPillOff, C.COL.borderSoft)
            H.setSolid(b._swatch, C.COL.textMuted, 0.55)
        else
            b._txt:SetText(txt)
            H.setTextCol(b._txt, C.COL.textPrimary)
            H.stylePill(b, C.COL.bgPill, C.COL.borderPill)
            H.setSolid(b._swatch, b._swatchCol, 1.0)
        end
        local pw = max(38, floor(H.estTextW(b._txt, txt, 8.6) + 17))
        if xCur + pw <= xLim then
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", view._chartHdr, "BOTTOMLEFT", xCur, legY)
            b:SetSize(pw, legH)
            b:Show()
            xCur = xCur + pw + 3
        else
            b:Hide()
        end
    end
end

function H.renderSubPaneLegends(view, snap, barIdx)
    if not snap or not snap.bars or #snap.bars < 2 then return end
    local bars = snap.bars
    local nBars = #bars
    local idx = H.clamp(barIdx or nBars, 1, nBars)
    local isLast = (idx == nBars)
    local b = bars[idx]
    local prevB = (idx > 1) and bars[idx - 1] or nil
    local barUp = (b.close or 0) >= (b.open or 0)
    local ind = snap.ind or EMPTY_TBL
    local pVol   = snap.panes and snap.panes.volume
    local pRsi   = snap.panes and snap.panes.rsi
    local pStoch = snap.panes and snap.panes.stoch
    local pMacd  = snap.panes and snap.panes.macd
    local hasVarVol = H.hasVariableVol(snap)
    local showRsi = H.isSubPaneShown(view, snap, "rsi")
    local showStoch = H.isSubPaneShown(view, snap, "stoch")
    local showMacd = H.isSubPaneShown(view, snap, "macd")

    if pVol and hasVarVol and (view._paneHeights[2] or 0) > 0 and view._pVol._legend then
        local vHex = barUp and C.HEX.bull or C.HEX.bear
        local volVal, volMa, rvol, pctVs
        if isLast then
            volVal = pVol.lastVol
            volMa = pVol.lastVolMa
            rvol = pVol.rvol or 1.0
            pctVs = pVol.volPctVsMa or 0
        else
            volVal = tonumber(b.volume) or 0
            volMa = (pVol.volMa20 and tonumber(pVol.volMa20[idx])) or (ind.volMa20 and tonumber(ind.volMa20[idx])) or max(1, volVal)
            rvol = volMa > 0 and (volVal / volMa) or 1.0
            pctVs = volMa > 0 and (((volVal - volMa) / volMa) * 100.0) or 0
        end
        local rvHex = rvol >= 1.5 and C.HEX.cyan or C.HEX.sec
        local vpHex = pctVs >= 0 and C.HEX.bull or C.HEX.bear
        view._pVol._legend:SetText(format(
            "|cff%sVOL|r |cff%s%s|r  |cff%sVol MA(20) %s|r  |cff%sRVOL %.2fx|r |cff%s(%s%%)|r",
            C.HEX.sec, vHex, H.fmtInt(volVal),
            C.HEX.orange, H.fmtInt(volMa),
            rvHex, rvol, vpHex, H.fmtSign(pctVs, 1)
        ))
    end

    if pRsi and showRsi and (view._paneHeights[3] or 0) > 0 and view._pRsi._legend then
        local rsiHave = tonumber(pRsi.barsHave) or nBars
        local rsiWarmed = H.isPaneWarmed(pRsi, rsiHave, 15)
        local curRsi = (pRsi.rsi14 and tonumber(pRsi.rsi14[idx])) or (ind.rsi14 and tonumber(ind.rsi14[idx])) or (isLast and tonumber(pRsi.lastRsi)) or 50
        local curRsiSma = (pRsi.rsiSma14 and tonumber(pRsi.rsiSma14[idx])) or (ind.rsiSma14 and tonumber(ind.rsiSma14[idx])) or (isLast and tonumber(pRsi.lastRsiSma)) or 50
        local priceTurnUp = prevB and ((b.close or 0) > (prevB.close or 0))
        if not rsiWarmed then
            view._pRsi._legend:SetText(format(
                "|cff%sRSI(14)|r |cff%s%.2f|r  |cff%s(Warmup %d/15b - not voting)|r",
                C.HEX.sec, C.HEX.muted, curRsi, C.HEX.muted, rsiHave
            ))
        elseif curRsi <= 30 and not priceTurnUp then
            view._pRsi._legend:SetText(format(
                "|cff%sRSI(14)|r |cff%s%.2f Oversold (wait turn)|r  |cff%sSMA(14) %.2f|r  |cff%sZone 30 / 70|r",
                C.HEX.sec, C.HEX.gold, curRsi,
                C.HEX.gold, curRsiSma, C.HEX.muted
            ))
        else
            local rsiValHex = (curRsi <= 30 and priceTurnUp) and C.HEX.bull
                or (curRsi >= 70 and C.HEX.bear or C.HEX.violet)
            view._pRsi._legend:SetText(format(
                "|cff%sRSI(14)|r |cff%s%.2f|r  |cff%sSMA(14) %.2f|r  |cff%sZone 30 / 70|r",
                C.HEX.sec, rsiValHex, curRsi,
                C.HEX.gold, curRsiSma, C.HEX.muted
            ))
        end
    end

    if pStoch and showStoch and (view._paneHeights[4] or 0) > 0 and view._pStoch._legend then
        local stochHave = tonumber(pStoch.barsHave) or nBars
        local stochWarmed = H.isPaneWarmed(pStoch, stochHave, 18)
        if not stochWarmed then
            view._pStoch._legend:SetText(format(
                "|cff%sSTOCH(14,3,3)|r |cff%s(Warmup %d/18b - not voting)|r",
                C.HEX.sec, C.HEX.muted, stochHave
            ))
        else
            local kVal = (pStoch.stochK and tonumber(pStoch.stochK[idx])) or (ind.stochK and tonumber(ind.stochK[idx])) or (isLast and tonumber(pStoch.lastK)) or 50
            local dVal = (pStoch.stochD and tonumber(pStoch.stochD[idx])) or (ind.stochD and tonumber(ind.stochD[idx])) or (isLast and tonumber(pStoch.lastD)) or 50
            view._pStoch._legend:SetText(format(
                "|cff%sSTOCH(14,3,3)|r |cff%s%%K %.1f|r  |cff%s%%D %.1f|r  |cff%sZone 20 / 80|r",
                C.HEX.sec, C.HEX.sky, kVal,
                C.HEX.orange, dVal, C.HEX.muted
            ))
        end
    end

    if pMacd and showMacd and (view._paneHeights[5] or 0) > 0 and view._pMacd._legend then
        local macdNeed = tonumber(pMacd.barsNeed) or 34
        local macdHave = tonumber(pMacd.barsHave) or nBars
        local macdWarmed = H.isPaneWarmed(pMacd, macdHave, macdNeed)
        if not macdWarmed then
            view._pMacd._legend:SetText(format(
                "|cff%sMACD(12,26,9)|r |cff%s(Warmup %d/%db - not voting)|r",
                C.HEX.sec, C.HEX.muted, macdHave, macdNeed
            ))
        else
            local mVal = (pMacd.macd and tonumber(pMacd.macd[idx])) or (ind.macd and tonumber(ind.macd[idx])) or (isLast and tonumber(pMacd.lastMacd)) or 0
            local sVal = (pMacd.signal and tonumber(pMacd.signal[idx])) or (ind.macdSig and tonumber(ind.macdSig[idx])) or (isLast and tonumber(pMacd.lastSignal)) or 0
            local hVal = (pMacd.hist and tonumber(pMacd.hist[idx])) or (ind.macdHist and tonumber(ind.macdHist[idx])) or (isLast and tonumber(pMacd.lastHist)) or 0
            local mAbs = max(abs(mVal), abs(sVal), abs(hVal))
            local mDec = (mAbs > 0 and mAbs < 0.01) and 4 or ((mAbs > 0 and mAbs < 0.10) and 3 or 2)
            local hHex = hVal >= 0 and C.HEX.bull or C.HEX.bear
            local crossTxt = ""
            if isLast and pMacd.lastCross then
                local lc = pMacd.lastCross
                local cHex = lc.isBull and C.HEX.bullHi or C.HEX.bearHi
                local ago = lc.barsAgo == 0 and "NOW" or (tostring(lc.barsAgo) .. "b ago")
                crossTxt = format("  |cff%s* %s Cross %s|r", cHex, lc.isBull and "Bull" or "Bear", ago)
            end
            view._pMacd._legend:SetText(format(
                "|cff%sMACD(12,26,9)|r |cff%sMACD %s|r  |cff%sSig %s|r  |cff%sHist %s|r%s",
                C.HEX.sec, C.HEX.cobalt, H.fmtSign(mVal, mDec),
                C.HEX.orange, H.fmtSign(sVal, mDec),
                hHex, H.fmtSign(hVal, mDec), crossTxt
            ))
        end
    end
end

function H.renderChartStack(view, snap)
    if H.isSpotOnlySnap(snap) then
        local sec = snap and snap.security
        local ob = snap and snap.orderBook
        if view._spotBanner and view._spotBanner._sub then
            local pxStr = sec and H.fmtTickerGold(sec.lastPrice) or "--"
            local listed = (sec and tonumber(sec.listedQty)) or (ob and tonumber(ob.totalListed)) or 0
            view._spotBanner._sub:SetText(format(
                "Live spot %s (%s listed). Ask Ladder and Economic Guard remain active on the right.",
                pxStr, H.fmtInt(listed)
            ))
        end
        H.renderCrosshairSync(view, nil, nil)
        H.renderBottomXAxis(view, nil)
        return
    end

    local v = view._vis
    local pPrice = snap.panes and snap.panes.price
    local pVol   = snap.panes and snap.panes.volume
    local pRsi   = snap.panes and snap.panes.rsi
    local pStoch = snap.panes and snap.panes.stoch
    local pMacd  = snap.panes and snap.panes.macd
    if not pPrice or not snap.bars or #snap.bars < 2 then return end

    local nBars = #snap.bars
    local effTf = H.effectiveTfKey(view, snap)
    local hasVarVol = H.hasVariableVol(snap)
    local tightSpread = H.isPivotTightSpread(snap)

    local showS1 = pPrice.showS1
    if showS1 == nil and snap.pivotTable and type(snap.pivotTable.rows) == "table" then
        local pRows = snap.pivotTable.rows
        for i = 1, #pRows do
            local pr = pRows[i]
            if pr and pr.key == "S1" then
                showS1 = (pr.classicValid ~= false)
                break
            end
        end
    end
    if showS1 == nil then showS1 = true end

    local ov = pPrice.overlays or snap.overlays or pPrice
    local ind = snap.ind or EMPTY_TBL
    local sma50Warmed
    if ov.sma50Warmed ~= nil then
        sma50Warmed = (ov.sma50Warmed == true)
    elseif ind.sma50Warmed ~= nil then
        sma50Warmed = (ind.sma50Warmed == true)
    else
        sma50Warmed = (ind.sma50 ~= nil and ind.sma50[nBars] ~= nil and nBars >= 50)
    end

    -- Pane 1: Candlesticks + EMA9/21 + warmed SMA50 + BB + Stepped Pivots + H/L Callouts
    if view._watermark then
        local wmSym = (snap.security and snap.security.sym) or view._ticker or "TITAN"
        view._watermark:SetText(format("%s - %s", tostring(wmSym), tostring(effTf)))
    end

    -- Reuse pooled shallow wrapper so we never mutate Model's cached pPrice
    local pd = view._priceData
    for k in pairs(pd) do pd[k] = nil end
    for k, val in pairs(pPrice) do pd[k] = val end
    pd.showS1 = showS1
    pd.showR2 = (not tightSpread) and (pPrice.showR2 == true)
    pd.showS2 = (not tightSpread) and (pPrice.showS2 == true)
    pd.countdown = nil

    local xTicks = H.computeXTickIndices(view, snap)
    local pVis = view._priceVis
    pVis.ema9 = v.ema9; pVis.ema21 = v.ema21; pVis.sma50 = v.sma50 and sma50Warmed
    pVis.bb = v.bb; pVis.pivots = v.pivots; pVis.vwap = false
    local pOpts = view._priceOpts
    pOpts.showS1 = showS1
    pOpts.countdown = nil
    pOpts.title = nil
    pOpts.visible = pVis
    pOpts.priceSuffix = "g"
    pOpts.xTickIndices = xTicks
    view._pPrice:Render(pd, pOpts)

    -- Ensure Last price pill uses dark-green/dark-red backing for crisp >= 4.8:1 contrast w/ white text
    local lastB = snap.bars[nBars]
    local lastUp = (lastB.close or 0) >= (lastB.open or 0)
    if view._pPrice._lastPill and view._pPrice._lastPill._bg then
        local lc = lastUp and C.COL.bullDark or C.COL.bearDark
        if view._pPrice._lastPill._bg.SetVertexColor then
            view._pPrice._lastPill._bg:SetVertexColor(lc[1], lc[2], lc[3], 1.0)
        end
    end
    if view._pPrice._lastPillTimer then
        view._pPrice._lastPillTimer:Hide()
    end

    -- Pane 2: Volume (collapsed when not hasVarVol)
    if pVol and hasVarVol and (view._paneHeights[2] or 0) > 0 then
        view._pVol:Render(pVol, view._volOpts)
    end

    local showRsi = H.isSubPaneShown(view, snap, "rsi")
    local showStoch = H.isSubPaneShown(view, snap, "stoch")
    local showMacd = H.isSubPaneShown(view, snap, "macd")

    -- Pane 3: RSI(14) + SMA(14) + 0..100 Y-axis + #D8B4FE + dim <15b + amber unconfirmed <=30
    if pRsi and showRsi and (view._paneHeights[3] or 0) > 0 then
        view._pRsi:Render(pRsi, view._rsiOpts)
        local rsiHave = tonumber(pRsi.barsHave) or nBars
        local rsiWarmed = H.isPaneWarmed(pRsi, rsiHave, 15)
        if view._pRsi.SetAlpha then view._pRsi:SetAlpha(rsiWarmed and 1.0 or 0.45) end
    end

    -- Pane 4: STOCH(14,3,3) (collapsed by default; toggleable via chip)
    if pStoch and showStoch and (view._paneHeights[4] or 0) > 0 then
        view._pStoch:Render(pStoch, view._stochOpts)
        local stochHave = tonumber(pStoch.barsHave) or nBars
        local stochWarmed = H.isPaneWarmed(pStoch, stochHave, 18)
        if view._pStoch.SetAlpha then view._pStoch:SetAlpha(stochWarmed and 1.0 or 0.45) end
    end

    -- Pane 5: MACD(12,26,9) (suppress unwarmed <34b cross banner & rings)
    if pMacd and showMacd and (view._paneHeights[5] or 0) > 0 then
        local macdNeed = tonumber(pMacd.barsNeed) or 34
        local macdHave = tonumber(pMacd.barsHave) or nBars
        local macdWarmed = H.isPaneWarmed(pMacd, macdHave, macdNeed)
        view._macdOpts.isWarmed = macdWarmed
        view._pMacd:Render(pMacd, view._macdOpts)
        if not macdWarmed and view._pMacd._crossRings then
            for ri = 1, #view._pMacd._crossRings do
                view._pMacd._crossRings[ri]:Hide()
            end
        end
        if view._pMacd.SetAlpha then view._pMacd:SetAlpha(macdWarmed and 1.0 or 0.70) end
    end

    H.renderSubPaneLegends(view, snap, view._hoverIdx or nBars)
    H.renderBottomXAxis(view, snap)
end

function H.renderBottomXAxis(view, snap)
    local xa = view._xAxis
    local bars = snap and snap.bars
    local n = bars and #bars or 0
    local subPanes = view._subPaneList
    local subVGrids = view._subVGrids
    if n < 2 then
        for i = 1, #xa._ticks do
            xa._ticks[i]:Hide()
            xa._labels[i]:Hide()
            if subVGrids then
                for p = 1, #subVGrids do
                    if subVGrids[p][i] then subVGrids[p][i]:Hide() end
                end
            end
        end
        return
    end
    local cw = view._centerW or 900
    local plotL = 8
    local plotR = max(plotL + 40, cw - C.AXIS_W)
    local startX, stepX = H.charts().ComputeBarGeometry(plotL, plotR, C.RIGHT_CUSHION, n)
    local xTicks, nTicks = H.computeXTickIndices(view, snap)
    local maxSlots = #xa._ticks

    for i = 1, maxSlots do
        local tk = xa._ticks[i]
        local lb = xa._labels[i]
        local bIdx = (i <= nTicks) and xTicks[i] or nil
        local bar = bIdx and bars[bIdx] or nil
        if bar then
            local isLast = (i == nTicks)
            local cx = startX + (bIdx - 0.5) * stepX
            tk:ClearAllPoints()
            tk:SetPoint("TOP", xa, "TOPLEFT", cx, 0)
            tk:Show()
            lb:ClearAllPoints()
            if isLast then
                lb:SetPoint("RIGHT", xa, "LEFT", plotR - 4, -1)
                if lb.SetJustifyH then lb:SetJustifyH("RIGHT") end
                H.setTextCol(lb, C.COL.textName)
            else
                lb:SetPoint("CENTER", xa, "LEFT", H.clamp(cx, plotL + 22, plotR - 58), -1)
                if lb.SetJustifyH then lb:SetJustifyH("CENTER") end
                H.setTextCol(lb, C.COL.textMuted)
            end
            lb:SetText(bar.axisLabel or bar.date or "")
            lb:Show()
            if subVGrids and subPanes then
                for p = 1, #subPanes do
                    local vg = subVGrids[p] and subVGrids[p][i]
                    if vg then
                        local pane = subPanes[p]
                        local ph = (view._paneHeights and view._paneHeights[p + 1]) or 0
                        if pane and pane:IsShown() and ph > 18 then
                            vg:ClearAllPoints()
                            vg:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", cx, 2)
                            vg:SetSize(1, max(4, ph - 16))
                            vg:Show()
                        else
                            vg:Hide()
                        end
                    end
                end
            end
        else
            tk:Hide()
            lb:Hide()
            if subVGrids then
                for p = 1, #subVGrids do
                    if subVGrids[p][i] then subVGrids[p][i]:Hide() end
                end
            end
        end
    end
end

function H.renderCrosshairSync(view, snap, barIdx)
    local subPanes = view._subPaneList
    local xa = view._xAxis
    if not snap or not barIdx or not snap.bars or not snap.bars[barIdx] then
        for i = 1, #view._syncCross do view._syncCross[i]:Hide() end
        if xa and xa._hoverPill then xa._hoverPill:Hide() end
        return
    end
    local n = #snap.bars
    local cw = view._centerW or 900
    local plotL = 8
    local plotR = max(plotL + 40, cw - C.AXIS_W)
    local startX, stepX = H.charts().ComputeBarGeometry(plotL, plotR, C.RIGHT_CUSHION, n)
    local cx = startX + (barIdx - 0.5) * stepX

    for i = 1, #subPanes do
        local p = subPanes[i]
        local ph = (view._paneHeights and view._paneHeights[i + 1]) or 0
        if p and p:IsShown() and ph > 0 then
            H.setLine(view._syncCross[i], p, cx, 2, cx, max(4, ph - 2), 1, C.COL.crossSync)
        else
            view._syncCross[i]:Hide()
        end
    end

    local bar = snap.bars[barIdx]
    local hp = xa._hoverPill
    local hTxt = bar.date or bar.axisLabel or ""
    hp._txt:SetText(hTxt)
    local pillW = max(74, floor(H.estTextW(hp._txt, hTxt, 8.5) + 12))
    local halfW = floor(pillW * 0.5) + 2
    hp:SetSize(pillW, 15)
    hp:ClearAllPoints()
    hp:SetPoint("CENTER", xa, "LEFT", H.clamp(cx, plotL + halfW, max(plotL + halfW, plotR - halfW)), 0)
    hp:Show()
end

function H.renderRatingContext(view, snap, r, tfKey)
    local sec = snap.security
    local ob = snap.orderBook
    local vc = snap.verdictCtx or (sec and sec.verdictCtx) or nil
    local rw = view._bookW or view._rightW or 360

    -- Secondary divergent timeframe pill in Card 1 header (e.g. "1D: S.BUY")
    local altPill = view._altTfPill
    if altPill then
        if vc and vc.tfDiverges and vc.altTfKey and vc.altVerdict then
            local altTf = tostring(vc.altTfKey)
            local altRaw = (type(vc.altVerdict) == "table") and (vc.altVerdict.text or "NEUTRAL") or tostring(vc.altVerdict)
            local altShort = H.shortVerdict(altRaw)
            local altStr = format("%s: %s", altTf, altShort)
            local isAltBuy = string.find(tostring(altRaw):upper(), "BUY", 1, true) ~= nil
            local isAltSell = string.find(tostring(altRaw):upper(), "SELL", 1, true) ~= nil
            local bg = isAltBuy and C.COL.bullBg or (isAltSell and C.COL.bearBg or C.COL.bgRecess)
            local brd = isAltBuy and C.COL.bull or (isAltSell and C.COL.bear or C.COL.borderCtrl)
            local tc = isAltBuy and C.COL.bullText or (isAltSell and C.COL.bearText or C.COL.textSec)
            altPill._altTfKey = altTf
            altPill._restBg = bg
            altPill._restBrd = brd
            H.stylePill(altPill, bg, brd)
            H.setTextCol(altPill._txt, tc)
            altPill._txt:SetText(altStr)
            local pw = max(44, min(floor(rw * 0.24), floor(H.estTextW(altPill._txt, altStr, 7.8) + 10)))
            altPill:SetWidth(pw)
            altPill._tipTitle = format("Timeframe Divergence (%s vs %s)", tostring(tfKey), altTf)
            altPill._tipBody = format(
                "Current %s chart reads %s, while %s reads %s. Click to switch to %s chart.",
                tostring(tfKey), tostring((r.verdict and r.verdict.text) or "NEUTRAL"),
                altTf, tostring(altRaw), altTf
            )
            altPill:Show()
        else
            altPill:Hide()
        end
    end

    -- Bottom 20px Context Strip: Left = Catalyst pill, Right = Economic Bound pill
    local catPill = view._ctxCatPill
    local econPill = view._ctxEconPill
    local hasCat = vc and vc.catalystBias and vc.catalystBias ~= "NONE" and vc.catalystBias ~= ""
    if catPill then
        if hasCat then
            local rawTag = tostring(vc.catalystTag or vc.catalystBadge or "Event Active"):gsub("HOLD/ACCUM", "HOLD STOCK")
            local cStr = H.truncText(rawTag, rw < 335 and 22 or 27)
            local conflict = (vc.conflictsWithTech == true)
            local bg = conflict and C.COL.goldBg or C.COL.bgLivePill
            local brd = conflict and C.COL.goldBorder or C.COL.bull
            local tc = conflict and C.COL.gold or C.COL.bullText
            catPill._restBg = bg
            catPill._restBrd = brd
            H.stylePill(catPill, bg, brd)
            H.setTextCol(catPill._txt, tc)
            catPill._txt:SetText(cStr)
            local biasLbl = (type(vc.catalystBiasLabel) == "string" and vc.catalystBiasLabel ~= "")
                and vc.catalystBiasLabel
                or C.BIAS_LABELS[vc.catalystBias]
                or "Market Demand"
            local cav = (type(vc.caveat) == "string" and vc.caveat ~= "") and vc.caveat or nil
            local tSum = (type(vc.tooltipSummary) == "string" and vc.tooltipSummary ~= "") and vc.tooltipSummary or nil
            local alsoTxt = (type(vc.alsoActive) == "string" and vc.alsoActive ~= "") and (" Also active: " .. vc.alsoActive .. ".") or ""
            catPill._tipTitle = format("Event Catalyst: %s (%s)", tostring(vc.eventTitle or cStr), tostring(vc.countdown or "Upcoming"))
            catPill._tipBody = format(
                "Bias: %s. %s%s%s",
                biasLbl,
                conflict and "Conflicts with short-term chart trend: do not blindly dump before catalyst demand. " or "",
                cav or tSum or "Derived deterministically from the WoW: Forever calendar.",
                alsoTxt
            )
        else
            catPill._restBg = C.COL.bgRecess
            catPill._restBrd = C.COL.borderPill
            H.stylePill(catPill, C.COL.bgRecess, C.COL.borderPill)
            H.setTextCol(catPill._txt, C.COL.textMuted)
            catPill._txt:SetText("Event: None")
            catPill._tipTitle = "Event Catalyst: None"
            catPill._tipBody = "No high-impact WoW: Forever raid, DMF, or holiday catalyst is directly active for this item."
        end
    end

    if econPill then
        local ahNet, cutPct = H.ahCutInfo(snap)
        local nearMult = max(0.5, ahNet - 0.10)
        local eg = vc and (vc.econGuard or vc.economicGuard) or nil
        local minAsk = (sec and tonumber(sec.minAskPx)) or (ob and tonumber(ob.minAsk)) or (sec and tonumber(sec.lastPrice)) or 0
        local rawAsk = (sec and tonumber(sec.rawMinAskPx)) or (ob and tonumber(ob.rawMinAsk)) or minAsk
        local isCraftCd = (sec and sec.craftIsCooldown == true) or (ob and ob.craftIsCooldown == true) or false
        local craftG = (not isCraftCd) and ((ob and tonumber(ob.craftCostG)) or (sec and tonumber(sec.craftCostG)) or 0) or 0
        local capG = (eg and tonumber(eg.vendorCapG)) or (sec and tonumber(sec.vendorCapG)) or (ob and tonumber(ob.vendorCapG)) or 0
        local beG = (vc and tonumber(vc.breakEvenSellG)) or (rawAsk > 0 and (rawAsk / ahNet) or 0)

        local eText, eBg, eBrd, eCol
        local prim = eg and type(eg.primary) == "string" and eg.primary ~= "" and eg.primary or nil
        if prim then
            local pu = prim:upper()
            eText = H.truncText(prim, rw < 335 and 16 or 20)
            if string.find(pu, "ABOVE", 1, true) or (eg.capHeadroomNetPct and eg.capHeadroomNetPct <= 0) then
                eBg, eBrd, eCol = C.COL.bearBg, C.COL.bear, C.COL.bearText
            elseif string.find(pu, "CAP", 1, true) or string.find(pu, "TRAP", 1, true) or string.find(pu, "FEE", 1, true) then
                eBg, eBrd, eCol = C.COL.goldBg, C.COL.goldBorder, C.COL.gold
            elseif string.find(pu, "CRAFT", 1, true) or string.find(pu, "FLOOR", 1, true) then
                eBg, eBrd, eCol = C.COL.bullBg, C.COL.bull, C.COL.bullText
            else
                eBg, eBrd, eCol = C.COL.bgRecess, C.COL.borderPill, C.COL.textSec
            end
        elseif capG > 0 and rawAsk >= capG * ahNet then
            eText = format("ABOVE %dg CAP", floor(capG + 0.5))
            eBg, eBrd, eCol = C.COL.bearBg, C.COL.bear, C.COL.bearText
        elseif capG > 0 and rawAsk >= capG * nearMult then
            eText = format("NEAR %dg CAP", floor(capG + 0.5))
            eBg, eBrd, eCol = C.COL.goldBg, C.COL.goldBorder, C.COL.gold
        elseif craftG > 0 and rawAsk > 0 and rawAsk < craftG then
            eText = "< CRAFT"
            eBg, eBrd, eCol = C.COL.bullBg, C.COL.bull, C.COL.bullText
        elseif beG > 0 then
            eText = format("BE %s", H.fmtTickerGold(beG))
            eBg, eBrd, eCol = C.COL.bgRecess, C.COL.borderPill, C.COL.textSec
        else
            eText = format("%d%% AH CUT", cutPct)
            eBg, eBrd, eCol = C.COL.bgRecess, C.COL.borderPill, C.COL.textMuted
        end

        econPill._restBg = eBg
        econPill._restBrd = eBrd
        H.stylePill(econPill, eBg, eBrd)
        H.setTextCol(econPill._txt, eCol)
        econPill._txt:SetText(eText)
        econPill._tipTitle = format("Economic Guardrail (%d%% AH Cut & Bounds)", cutPct)
        econPill._tipBody = (vc and type(vc.tooltipSummary) == "string" and vc.tooltipSummary ~= "")
            and vc.tooltipSummary
            or format(
                "Break-even resale after %d%% AH cut: %s (from %s ask).%s%s",
                cutPct, H.fmtTickerGold(beG), H.fmtTickerGold(minAsk),
                capG > 0 and format(" Mister Graphed NPC cap: %s (%s net).", H.fmtGold(capG), H.fmtGold(capG * ahNet)) or "",
                craftG > 0 and format(" Craft cost floor: %s.", H.fmtTickerGold(craftG)) or ""
            )
    end
end

function H.fillRatingSubCard(sc, grp, tfKey, labelName, descText, activeCnt, maxCnt)
    if not grp then return end
    local act = tonumber(activeCnt) or ((grp.buy or 0) + (grp.neut or 0) + (grp.sell or 0))
    local totSlots = tonumber(maxCnt) or 7
    local gVer = (act == 0) and "N/A" or ((grp.verdict and grp.verdict.text) or "NEUTRAL")
    sc._verdict:SetText(gVer)
    H.setTextCol(sc._verdict, (act == 0) and C.COL.textMuted or ((grp.verdict and grp.verdict.color) or C.COL.textSec))
    sc._s:SetText("S:" .. tostring(grp.sell or 0))
    sc._n:SetText("N:" .. tostring(grp.neut or 0))
    sc._b:SetText("B:" .. tostring(grp.buy or 0))
    sc._tipTitle = format("%s (%s): %s", labelName, tostring(tfKey), tostring(gVer))
    sc._tipBody = format(
        "%d/%d active (%d Buy / %d Neutral / %d Sell). %s On WoW AH, SELL means weak chart (wait/trim; no shorting).",
        act, totSlots, grp.buy or 0, grp.neut or 0, grp.sell or 0, descText
    )
end

function H.fillSignalColumn(col, grp, maxSlots)
    if not grp then return end
    local act = (grp.buy or 0) + (grp.neut or 0) + (grp.sell or 0)
    local tot = tonumber(maxSlots) or #col._rows
    col._hdrR:SetText(format("%d/%d: %dB %dN %dS", act, tot, grp.buy or 0, grp.neut or 0, grp.sell or 0))
    local dets = grp.details or EMPTY_TBL
    for i = 1, #col._rows do
        local row = col._rows[i]
        local it = dets[i]
        if it then
            local cleanVal = H.cleanNegZeroStr(it.valStr or (it.vote == nil and "N/A" or "--"))
            row._name:SetText(it.name or "")
            row._val:SetText(cleanVal)
            local actTxt, actCol
            if it.vote == nil then
                actTxt = "N/A"
                actCol = C.COL.textMuted
                H.setTextCol(row._name, C.COL.textMuted)
                H.setTextCol(row._val, C.COL.textMuted)
            else
                actTxt = it.vote > 0 and "BUY" or (it.vote < 0 and "SELL" or "NEUT")
                actCol = it.vote > 0 and C.COL.bull or (it.vote < 0 and C.COL.bear or C.COL.textMuted)
                H.setTextCol(row._name, C.COL.textName)
                H.setTextCol(row._val, C.COL.textPrimary)
            end
            row._act:SetText(actTxt)
            H.setTextCol(row._act, actCol)
            row._tipTitle = format("%s: %s (%s)", tostring(it.name or "Indicator"), cleanVal, actTxt)
            row._tipBody = (it.reason and it.reason ~= "")
                and tostring(it.reason)
                or (it.vote == nil and "Insufficient bar history or flat volume; excluded from active signal count."
                    or "Pure technical indicator vote on current timeframe (SELL = weak chart, wait/trim).")
            row:Show()
        else
            row:Hide()
        end
    end
end

function H.renderRatingCard(view, snap)
    local r = snap.technicalRating
    if not r then return end
    local tfKey = H.effectiveTfKey(view, snap)
    local sigCnt = tonumber(r.totalSignals) or 0
    local maxSig = tonumber(r.maxSignals) or 15
    local isNoData = (r.isWarmingUp == true) or (sigCnt < 3)
    local rw = view._bookW or view._rightW or 360
    local vc = snap.verdictCtx or (snap.security and snap.security.verdictCtx)
    local isDiverge = vc and vc.tfDiverges and vc.altTfKey and vc.altVerdict

    if view._ratingHdr and view._ratingHdr._title then
        local hdrFmt = (isDiverge and rw <= 320) and "TREND (%s)" or "CHART TREND (%s)"
        view._ratingHdr._title:SetText(format(hdrFmt, tostring(tfKey)))
    end
    local badgeStr = format("%d/%d ACTIVE", sigCnt, maxSig)
    view._ratingTfBadge._txt:SetText(badgeStr)
    local badgeW = max(68, min(floor(rw * 0.30), floor(H.estTextW(view._ratingTfBadge._txt, badgeStr, 7.8) + 10)))
    view._ratingTfBadge:SetWidth(badgeW)

    if view._signalsOpen then
        view._gaugeBody:Hide()
        view._sigDrawer:Show()
        view._sigToggleBtn._txt:SetText("Gauge ^")
        H.stylePill(view._sigToggleBtn, C.COL.bgActive, C.COL.cobalt)
        H.setTextCol(view._sigToggleBtn._txt, C.COL.textWhite)
    else
        view._sigDrawer:Hide()
        view._gaugeBody:Show()
        view._sigToggleBtn._txt:SetText("Signals v")
        H.stylePill(view._sigToggleBtn, C.COL.bgSubCard, C.COL.borderCtrl)
        H.setTextCol(view._sigToggleBtn._txt, C.COL.cobaltText)
    end

    -- Speedometer Gauge + Active Zone Highlight (NO DATA when <3 signals)
    local vCol = isNoData and C.COL.textMuted or ((r.verdict and r.verdict.color) or C.COL.bullBright)
    local vText = isNoData and "NO DATA" or ((r.verdict and r.verdict.text) or "NEUTRAL")
    local gOpts = view._gaugeOpts
    gOpts.label = vText
    gOpts.color = vCol
    view._gauge:Render(isNoData and 0 or (r.score or 0), gOpts)

    if view._gaugeSubFs then
        view._gaugeSubFs:SetText(isNoData and "Chart Trend (Long-Only AH) - Warming Up" or "Chart Trend (Long-Only AH)")
    end

    local actZone = isNoData and -1 or ((r.verdict and r.verdict.zoneIdx) or 2)
    for i = 1, #C.GAUGE_ZONES do
        local z = C.GAUGE_ZONES[i]
        local fs = view._gaugeZoneLbls[i]
        local isAct = (z.idx == actZone)
        H.applyFont(fs, isAct and 9.4 or 8.4, isAct and "semibold" or "regular")
        H.setTextCol(fs, isAct and z.actCol or z.dimCol)
    end

    -- Plain-English Gauge hover tooltip (explains WoW long-only SELL meaning)
    view._gaugeWrap._tipTitle = format("Chart Trend (%s): %s (%d/%d active)", tostring(tfKey), tostring(vText), sigCnt, maxSig)
    if isNoData then
        view._gaugeWrap._tipBody = format(
            "Insufficient history (%d/%d active signals; needs >= 3 warmed indicators for a chart verdict). Live Ask Ladder and Economic Guard remain active.",
            sigCnt, maxSig
        )
    else
        view._gaugeWrap._tipBody = format(
            "Pure technical score from warmed chart indicators only (events do not alter this dial). On WoW AH there is no short-selling: SELL = weak/falling chart (wait for dips or trim excess, not panic-dump); BUY = rising trend.%s",
            (vc and type(vc.caveat) == "string" and vc.caveat ~= "") and (" Note: " .. tostring(vc.caveat)) or ""
        )
    end

    -- 3-Segment Vote Bar
    local sCnt = max(0, tonumber(r.totalSell) or 0)
    local nCnt = max(0, tonumber(r.totalNeut) or 0)
    local bCnt = max(0, tonumber(r.totalBuy) or 0)
    view._voteSellFs:SetText("Sell: " .. tostring(sCnt))
    view._voteNeutFs:SetText("Neutral: " .. tostring(nCnt))
    view._voteBuyFs:SetText("Buy: " .. tostring(bCnt))
    H.setTextCol(view._voteSellFs, isNoData and C.COL.textMuted or C.COL.bear)
    H.setTextCol(view._voteNeutFs, isNoData and C.COL.textMuted or C.COL.textSec)
    H.setTextCol(view._voteBuyFs,  isNoData and C.COL.textMuted or C.COL.bull)

    local tw = max(60, rw - 20)
    if sigCnt <= 0 then
        view._vSegSell:Hide()
        view._vSegNeut:Hide()
        view._vSegBuy:Hide()
    else
        H.layoutStacked3(view._vTrack, view._vSegSell, view._vSegNeut, view._vSegBuy, tw, 6, "TOPLEFT", 1, sCnt, nCnt, bCnt)
    end

    -- Sub-Rating Cards (Oscillators & Moving Avgs) with plain-English tooltips
    H.fillRatingSubCard(view._oscCard, r.osc, tfKey, "Oscillators", "Tracks momentum & stretch (RSI, Stoch, CCI, Will %R, Mom, MACD).", r.oscActive, 7)
    H.fillRatingSubCard(view._maCard, r.ma, tfKey, "Moving Averages", "Compares live price vs warmed EMA/SMA/VWMA trend lines (+/-0.65% deadband).", r.maActive, 8)

    -- Divergent TF pill + bottom Catalyst / Economic Guard strip
    H.renderRatingContext(view, snap, r, tfKey)

    -- Populate 15-Signal Drawer Columns (handles vote == nil -> N/A muted + suppresses -0.00 + row reasons)
    H.fillSignalColumn(view._sigOscCol, r.osc, 7)
    H.fillSignalColumn(view._sigMaCol, r.ma, 8)
end

function H.placePivotCursor(view, y, innerW, curH)
    view._pivCursor:ClearAllPoints()
    view._pivCursor:SetPoint("TOPLEFT", view._pivBody, "TOPLEFT", 0, -y)
    view._pivCursor:SetSize(innerW, curH)
    view._pivCursor:Show()
    return y + curH + 1
end

function H.renderPivotsCard(view, snap)
    local pt = snap.pivotTable
    if not pt or type(pt.rows) ~= "table" then return end
    local effTf = H.effectiveTfKey(view, snap)
    local refStr = pt.refLbl or (effTf == "1D" and "PRIOR 7D H/L/C" or "PRIOR 24H H/L/C")
    view._pivRefBadge._txt:SetText(refStr)
    local refW = max(96, floor(H.estTextW(view._pivRefBadge._txt, refStr, 8.2) + 12))
    view._pivRefBadge:SetWidth(refW)

    local lastPx = pt.lastPrice or (snap.security and snap.security.lastPrice) or 0
    local innerW = view._pivInnerW or 340
    local bodyH = view._pivBodyH or 175
    local pX = view._pivColX or C.DEFAULT_PIV_COL_X
    local tightSpread = H.isPivotTightSpread(snap)

    local curH = 13
    local rowsAvail = max(98, bodyH - 15 - curH - 3)
    local rowH = H.clamp(floor(rowsAvail / 7), 15, 22)
    local tagH = min(14, max(11, rowH - 4))

    -- Dynamic > LAST <price>g cursor colored by pivot position (<S1 coral, >R1 teal, near P gold)
    local pR1 = pt.classic and tonumber(pt.classic.R1) or nil
    local pS1 = pt.classic and tonumber(pt.classic.S1) or nil
    if not pR1 or not pS1 then
        for i = 1, #pt.rows do
            local pr = pt.rows[i]
            if pr and pr.key == "R1" and pr.classicValid ~= false then pR1 = tonumber(pr.classic) end
            if pr and pr.key == "S1" and pr.classicValid ~= false then pS1 = tonumber(pr.classic) end
        end
    end
    local curBg, curBrd, curTxtCol, curRuleCol
    if pS1 and lastPx < pS1 then
        curBg, curBrd, curTxtCol, curRuleCol = C.COL.bearBg, C.COL.bear, C.COL.bearText, C.COL.bear
    elseif pR1 and lastPx > pR1 then
        curBg, curBrd, curTxtCol, curRuleCol = C.COL.bullBg, C.COL.bull, C.COL.bullText, C.COL.bull
    else
        curBg, curBrd, curTxtCol, curRuleCol = C.COL.goldBg, C.COL.gold, C.COL.gold, C.COL.gold
    end
    local curStr = "> LAST " .. H.fmtTickerGold(lastPx)
    view._pivCursor._txt:SetText(curStr)
    H.stylePill(view._pivCursor._pill, curBg, curBrd)
    H.setTextCol(view._pivCursor._txt, curTxtCol)
    if view._pivCursor._ruleL then H.setSolid(view._pivCursor._ruleL, curRuleCol, 0.72) end
    if view._pivCursor._ruleR then H.setSolid(view._pivCursor._ruleR, curRuleCol, 0.72) end
    local curW = max(80, floor(H.estTextW(view._pivCursor._txt, curStr, 8.2) + 14))
    view._pivCursor._pill:SetWidth(curW)

    local y = 15
    local inserted = false

    for i = 1, 7 do
        local spec = pt.rows[i]
        local row = view._pivRows[i]
        if spec then
            if (not inserted) and lastPx >= (spec.classic or 0) then
                y = H.placePivotCursor(view, y, innerW, curH)
                inserted = true
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", view._pivBody, "TOPLEFT", 0, -y)
            row:SetSize(innerW, rowH)

            local isClamped = (spec.classicValid == false) or (spec.floorClamped == true)
            local isSuppressedRay = tightSpread and (spec.key == "R2" or spec.key == "S2")
            local isPlotted = spec.plotted and (not isClamped) and (not isSuppressedRay)
            if isClamped then
                row._bg:Hide()
            elseif spec.key == "P" then
                H.setSolid(row._bg, C.COL.pivRowGold); row._bg:Show()
            elseif isPlotted then
                H.setSolid(row._bg, C.COL.pivRowLift); row._bg:Show()
            else
                row._bg:Hide()
            end

            local tBg, tTxt
            if isClamped then
                tBg, tTxt = C.COL.bgRecess, C.COL.textMuted
            elseif spec.kind == "R" then tBg, tTxt = C.COL.bearBg, C.COL.bearText
            elseif spec.kind == "P" then tBg, tTxt = C.COL.goldBg, C.COL.gold
            else tBg, tTxt = C.COL.bullBg, C.COL.bullText end
            row._tag:SetSize(38, tagH)
            H.stylePill(row._tag, tBg, nil)
            row._tag._txt:SetText(spec.label or spec.key)
            H.setTextCol(row._tag._txt, tTxt)

            if row._dashLine then
                if isPlotted then
                    H.setSolid(row._dashLine, spec.color or tTxt)
                    row._dashLine:Show()
                else
                    row._dashLine:Hide()
                end
            end

            row._classic:ClearAllPoints(); row._classic:SetPoint("RIGHT", row, "LEFT", pX[2], 0)
            row._fib:ClearAllPoints();     row._fib:SetPoint("RIGHT", row, "LEFT", pX[3], 0)
            row._dist:ClearAllPoints();    row._dist:SetPoint("RIGHT", row, "LEFT", pX[4], 0)

            local ahNet, cutPct = H.ahCutInfo(snap)
            local dp = spec.distPct or 0
            local dpStr = H.cleanNegZeroStr(H.fmtSign(dp, 2) .. "%")
            local netFlip = tonumber(spec.netFlipPct)
            if netFlip == nil and (not isClamped) and lastPx > 0 and spec.classic and spec.classic > 0 then
                netFlip = (((spec.classic * ahNet) - lastPx) / lastPx) * 100.0
            end
            local nfStr = (netFlip ~= nil and not isClamped) and H.cleanNegZeroStr(H.fmtSign(netFlip, 1) .. "%") or "--"

            if isClamped then
                row._classic:SetText("FLOOR")
                row._fib:SetText("--")
                row._dist:SetText("--")
                H.setTextCol(row._classic, C.COL.textMuted)
                H.setTextCol(row._fib, C.COL.textMuted)
                H.setTextCol(row._dist, C.COL.textMuted)
            else
                row._classic:SetText(H.fmtPx(spec.classic))
                row._fib:SetText(nfStr)
                row._dist:SetText(dpStr)
                H.setTextCol(row._classic, C.COL.textPrimary)
                local nfCol = (netFlip and netFlip > 0.05) and C.COL.bullPx
                    or ((netFlip and abs(netFlip) <= 0.05) and C.COL.gold or C.COL.textMuted)
                H.setTextCol(row._fib, nfCol)
                local dCol = abs(dp) <= 1.2 and C.COL.gold or (dp > 0 and C.COL.bearText or C.COL.bullPx)
                H.setTextCol(row._dist, dCol)
            end

            local lblStr = tostring(spec.label or spec.key or "")
            local plotSuffix = isPlotted and " Plotted on chart." or (isSuppressedRay and " Chart ray hidden (tight <0.5% spread)." or "")
            if spec.kind == "R" then
                row._tipTitle = format("%s Resistance Ceiling (%s)", lblStr, H.fmtTickerGold(spec.classic))
                row._tipBody = format("Prior-session resistance ceiling (%s vs Last). Net flip after %d%% AH cut: %s. Rallies often meet seller walls near R1-R3.%s", dpStr, cutPct, nfStr, plotSuffix)
            elseif spec.kind == "P" then
                row._tipTitle = format("Session Pivot Balance (%s)", H.fmtTickerGold(spec.classic))
                row._tipBody = format("Midpoint balance line from %s (%s vs Last | Net flip after %d%% AH cut: %s). Price above Pivot favors buyers; below favors sellers.%s", tostring(refStr), dpStr, cutPct, nfStr, plotSuffix)
            elseif isClamped then
                row._tipTitle = format("%s Support Floor [Floor Clamped]", lblStr)
                row._tipBody = format("Raw classic support dropped below the item's minimum/vendor floor and was clamped to %s.", H.fmtRefGold(spec.classic))
            else
                row._tipTitle = format("%s Support Floor (%s)", lblStr, H.fmtTickerGold(spec.classic))
                row._tipBody = format("Prior-session support floor (%s vs Last). Net flip after %d%% AH cut: %s. Pullbacks often attract dip buyers near S1-S3.%s", dpStr, cutPct, nfStr, plotSuffix)
            end
            row:Show()
            y = y + rowH
        else
            row:Hide()
        end
    end
    if not inserted then H.placePivotCursor(view, y, innerW, curH) end
end

function H.renderOrderBookCard(view, snap)
    local ob = snap.orderBook
    if not ob then return end
    local asks = type(ob.asks) == "table" and ob.asks or EMPTY_TBL
    local nAsks = #asks
    local sec = snap.security
    local isSpotOnly = H.isSpotOnlySnap(snap)
    local innerW = view._obInnerW or 340
    local rw = view._bookW or view._rightW or 360
    local rowH = view._obRowH or 16
    local rowStartY = view._obRowStartY or 96
    local maxVis = view._obMaxVisRows or 10

    -- Top badge: "TOP <N> TIERS (<shown> / <listed>)" when partial snapshot, else "<N> TIERS | <listed> LISTED"
    local totalAskQty = floor((tonumber(ob.totalAskQty) or 0) + 0.5)
    local totalListed = floor((tonumber(ob.totalListed) or (sec and (tonumber(sec.listedQty) or tonumber(sec.listed))) or totalAskQty) + 0.5)
    local unseenQty = max(0, totalListed - totalAskQty)
    local maxAskPx = tonumber(ob.maxAsk) or (nAsks > 0 and tonumber(asks[nAsks].px)) or 0
    local isPartial = (ob.isTopTiersOnly == true) and totalListed > 0 and totalAskQty > 0 and unseenQty > 0

    local badgeStr
    if isPartial then
        badgeStr = format("TOP %d TIERS (%s / %s)", nAsks, H.fmtInt(totalAskQty), H.fmtInt(totalListed))
    else
        badgeStr = format("%d TIERS | %s LISTED", nAsks, H.fmtInt(totalListed))
    end
    view._obTierBadge._txt:SetText(badgeStr)
    local badgeW = max(92, min(floor(rw * 0.54), floor(H.estTextW(view._obTierBadge._txt, badgeStr, 8.0) + 12)))
    view._obTierBadge:SetWidth(badgeW)
    if isPartial then
        view._obTierBadge._tipTitle = format("Partial Depth Snapshot (%s / %s listed)", H.fmtInt(totalAskQty), H.fmtInt(totalListed))
        view._obTierBadge._tipBody = format(
            "Showing cheapest %d buyout tiers (%s units up to %s). %s additional units are listed above %s outside the snapshot depth tiers.",
            nAsks, H.fmtInt(totalAskQty), H.fmtTickerGold(maxAskPx), H.fmtInt(unseenQty), H.fmtTickerGold(maxAskPx)
        )
    else
        view._obTierBadge._tipTitle = format("Full AH Ask Depth (%d tiers | %s listed)", nAsks, H.fmtInt(totalListed))
        view._obTierBadge._tipBody = "All listed buyout tiers in the realm snapshot are displayed below."
    end
    if view._obHdr and view._obHdr._title then
        local fullHdr = "AH ASK LADDER & RESET COST"
        local needW = 10 + H.estTextW(view._obHdr._title, fullHdr, 9.5) + 10 + badgeW + 8
        view._obHdr._title:SetText(needW > rw and "AH ASK LADDER" or fullHdr)
    end

    local ahNet, cutPct, netPct = H.ahCutInfo(snap)
    if view._obThHits then
        if view._obThHits[1] then
            view._obThHits[1]._tipBody = format("Live AH buyout tiers sorted cheapest Ask #1 at top to Ask Wall #10. Teal = clears %d%% AH cut vs 7D Avg; Amber = 0-%d%% AH fee dead-zone; Coral = above 7D Avg.", cutPct, cutPct)
        end
        if view._obThHits[4] then
            view._obThHits[4]._tipBody = format("Total gold required to buy out every listing from Ask #1 through this tier. Reselling costs a %d%% AH cut.", cutPct)
        end
    end

    -- Supply distribution bar: Below 7D Avg (teal) / AH Fee Zone (amber) vs Ask Wall or Unseen Higher Supply
    local rawMkt7d = tonumber(ob.marketAvg7d) or (sec and tonumber(sec.marketAvg7d)) or 0
    local hasMkt7d = (rawMkt7d > 0) and (not isSpotOnly)
    local mkt7d = hasMkt7d and rawMkt7d or (isSpotOnly and 0 or (sec and tonumber(sec.lastPrice) or 0))
    local belowPct = tonumber(ob.belowMktPct)
    local abovePct = tonumber(ob.aboveMktPct)
    if not hasMkt7d then
        belowPct = 0
        abovePct = nAsks > 0 and 100 or 0
    else
        if belowPct == nil then
            local bq = tonumber(ob.belowMktQty) or 0
            local aq = tonumber(ob.aboveMktQty) or 0
            local tq = bq + aq
            belowPct = tq > 0 and ((bq / tq) * 100.0) or 0
        end
        belowPct = H.clamp(belowPct, 0, 100)
        if abovePct == nil then
            abovePct = nAsks > 0 and (100.0 - belowPct) or 0
        else
            abovePct = H.clamp(abovePct, 0, 100)
        end
    end
    local belowNot = hasMkt7d and (tonumber(ob.belowMktNotional) or 0) or 0
    local aboveNot = tonumber(ob.aboveMktNotional) or 0
    if not hasMkt7d then
        aboveNot = tonumber(ob.totalAskNotional) or 0
    elseif belowNot == 0 and aboveNot == 0 and nAsks > 0 then
        local totNot = tonumber(ob.totalAskNotional) or 0
        belowNot = totNot * (belowPct / 100.0)
        aboveNot = totNot * (abovePct / 100.0)
    end

    local belowQty = hasMkt7d and (tonumber(ob.belowMktQty) or 0) or 0
    local aboveQty = tonumber(ob.aboveMktQty) or 0
    local isTruncated = (ob.isResetTruncated == true)
        or (isPartial and (aboveQty <= 0 or (hasMkt7d and maxAskPx > 0 and maxAskPx < mkt7d)))

    local belowNetProfQty = tonumber(ob.belowNetProfitQty)
    if belowNetProfQty == nil then
        belowNetProfQty = 0
        if hasMkt7d then
            for i = 1, nAsks do
                local lv = asks[i]
                if lv then
                    local px = tonumber(lv.rawPx) or tonumber(lv.px) or 0
                    local isFP
                    if lv.isFlipProfitable ~= nil then
                        isFP = (lv.isFlipProfitable == true)
                    elseif lv.isFlipBelowMkt ~= nil then
                        isFP = (lv.isFlipBelowMkt == true)
                    else
                        isFP = (px <= mkt7d * ahNet + 1e-6)
                    end
                    if isFP then
                        belowNetProfQty = belowNetProfQty + (tonumber(lv.qty) or 0)
                    end
                end
            end
        end
    end
    local allFeeDeadZone = hasMkt7d and (belowQty > 0) and (belowNetProfQty <= 0)
    if allFeeDeadZone then
        H.setSolid(view._obBidFill, C.COL.gold)
        H.setTextCol(view._obBidLbl, C.COL.gold)
        view._obBidLbl:SetText(format("%d%% FEE ZONE %.0f%% - %s", cutPct, belowPct, H.fmtResetGold(belowNot)))
    else
        H.setSolid(view._obBidFill, C.COL.bull)
        H.setTextCol(view._obBidLbl, C.COL.bull)
        view._obBidLbl:SetText(format("BELOW 7D AVG %.0f%% - %s", belowPct, H.fmtResetGold(belowNot)))
    end

    if isTruncated and unseenQty > 0 then
        H.setTextCol(view._obAskLbl, C.COL.textSec)
        view._obAskLbl:SetText(format("+%s ABOVE %s", H.fmtInt(unseenQty), H.fmtTickerGold(maxAskPx)))
    else
        H.setTextCol(view._obAskLbl, C.COL.bear)
        view._obAskLbl:SetText(format("%.0f%% - %s ASK WALL", abovePct, H.fmtResetGold(aboveNot)))
    end

    if view._obImb then
        view._obImb._tipTitle = "AH Ask Supply Balance (vs 7D Market Avg)"
        if isTruncated and unseenQty > 0 then
            view._obImb._tipBody = format(
                "Visible %d tiers (%s units, %s) sit below 7D Avg (%s). %s additional unseen units are listed above %s, so actual ask wall sits higher.",
                nAsks, H.fmtInt(totalAskQty), H.fmtResetGold(belowNot), hasMkt7d and H.fmtTickerGold(mkt7d) or "--",
                H.fmtInt(unseenQty), H.fmtTickerGold(maxAskPx)
            )
        elseif allFeeDeadZone then
            view._obImb._tipBody = format(
                "Amber %d%% Fee Zone: %s below 7D Avg (%s) is discounted by <%d%%, so reselling at 7D Avg loses gold after the %d%% AH cut. Ask wall above 7D Avg: %s.",
                cutPct, H.fmtResetGold(belowNot), hasMkt7d and H.fmtTickerGold(mkt7d) or "--", cutPct, cutPct, H.fmtResetGold(aboveNot)
            )
        else
            view._obImb._tipBody = format(
                "Left: %s listed below 7D Avg (%s; teal clears %d%% AH cut). Right: %s listed above 7D Avg (ask wall).",
                H.fmtResetGold(belowNot), hasMkt7d and H.fmtTickerGold(mkt7d) or "--", cutPct, H.fmtResetGold(aboveNot)
            )
        end
    end

    -- Scale _obBidFill / _obAskFill cleanly without collapsing on 0% or 100%
    if nAsks == 0 or (belowPct <= 0 and abovePct <= 0) then
        view._obBidFill:Hide()
        view._obAskFill:Hide()
    elseif belowPct <= 0.001 then
        view._obBidFill:Hide()
        view._obAskFill:ClearAllPoints()
        view._obAskFill:SetPoint("TOPLEFT", view._obTrack, "TOPLEFT", 0, 0)
        view._obAskFill:SetSize(innerW, 5)
        view._obAskFill:Show()
    elseif abovePct <= 0.001 or belowPct >= 99.999 then
        view._obAskFill:Hide()
        view._obBidFill:ClearAllPoints()
        view._obBidFill:SetPoint("TOPLEFT", view._obTrack, "TOPLEFT", 0, 0)
        view._obBidFill:SetSize(innerW, 5)
        view._obBidFill:Show()
    else
        local bW = H.clamp(floor(innerW * (belowPct / 100.0) + 0.5), 4, max(4, innerW - 6))
        local aW = max(4, innerW - bW - 2)
        view._obBidFill:ClearAllPoints()
        view._obBidFill:SetPoint("TOPLEFT", view._obTrack, "TOPLEFT", 0, 0)
        view._obBidFill:SetSize(bW, 5)
        view._obBidFill:Show()
        view._obAskFill:ClearAllPoints()
        view._obAskFill:SetPoint("TOPRIGHT", view._obTrack, "TOPRIGHT", 0, 0)
        view._obAskFill:SetSize(aW, 5)
        view._obAskFill:Show()
    end

    -- Real Ascending Ask Supply Curve + 7D AVG marker (honest CLEAR TOP N when truncated, TO not ->)
    local rst = hasMkt7d and (tonumber(ob.resetToMktCostG) or 0) or 0
    local flipRst = hasMkt7d and (tonumber(ob.flipResetCostG) or 0) or 0
    local netProf = tonumber(ob.resetNetProfitG)
    if netProf == nil and hasMkt7d and belowQty > 0 and belowNot > 0 then
        netProf = (belowQty * mkt7d * ahNet) - belowNot
    end
    local resetUnprof = hasMkt7d and (belowQty > 0) and (netProf ~= nil) and (netProf <= 0)

    view._depthPane:Render(ob)
    if view._depthPane._lblTiers then
        view._depthPane._lblTiers:Hide()
    end
    if view._depthPane._lblCumAsk and nAsks > 0 and isPartial then
        view._depthPane._lblCumAsk:SetText("SHOWN " .. H.fmtInt(totalAskQty))
    end
    if view._depthPane._lblMidTop and nAsks > 0 then
        if not hasMkt7d then
            view._depthPane._lblMidTop:SetText("7D AVG --")
        elseif maxAskPx > 0 and mkt7d > maxAskPx then
            view._depthPane._lblMidTop:SetText(format("7D AVG %s >>", H.fmtTickerGold(mkt7d)))
        end
    end
    local minFullEstG = (isTruncated and unseenQty > 0 and maxAskPx > 0) and (rst + unseenQty * maxAskPx) or nil
    local BS = ns.BadgeSpec
    local eg = snap and snap.verdictCtx and (snap.verdictCtx.economicGuard or snap.verdictCtx.econGuard) or nil
    local rawCraftResetG = tonumber(ob.normCraftCostG) or 0
    if rawCraftResetG <= 0 and eg then rawCraftResetG = tonumber(eg.normCraftCostG) or 0 end
    if rawCraftResetG <= 0 and sec and not sec.craftIsCooldown then rawCraftResetG = tonumber(sec.normCraftCostG) or 0 end
    if rawCraftResetG <= 0 then
        rawCraftResetG = tonumber(ob.craftCostG) or 0
        if rawCraftResetG <= 0 and ob.craftCostG == nil and sec and not sec.craftIsCooldown then
            rawCraftResetG = tonumber(sec.craftCostG) or 0
        end
    end
    local craftCeilG = tonumber(ob.craftElasticCeilG) or tonumber(ob.elasticCeilG) or tonumber(ob.resetElasticCeilG) or tonumber(ob.craftCeilG) or 0
    if craftCeilG <= 0 and eg then craftCeilG = tonumber(eg.craftElasticCeilG) or 0 end
    if craftCeilG <= 0 and sec and not sec.craftIsCooldown then craftCeilG = tonumber(sec.craftElasticCeilG) or 0 end
    if craftCeilG <= 0 then craftCeilG = rawCraftResetG end
    local isCraftTrap = (ob.resetCraftTrap == true) or (ob.craftFeederTrap == true) or (eg and eg.resetCraftTrap == true)
    local isLvlDump = (ob.craftIsLevelingRisk == true) or (ob.isLevelingDump == true) or (ob.isLvlDump == true)
        or (eg and eg.isLevelingDump == true) or (sec and sec.craftIsLevelingRisk == true and not sec.craftIsCooldown)
        or (ob.riskCode == "LEVELING_DUMP") or (ob.riskCode == "LVL_DUMP")
    local isBelowMat = (ob.belowMatVerified == true) or (ob.isBelowMat == true) or (eg and eg.belowMatVerified == true)
    local moatTier = (ob.moatTier ~= nil and ob.moatTier) or (ob.craftMoatTier ~= nil and ob.craftMoatTier)
        or (sec and ((sec.craftMoatTier ~= nil and sec.craftMoatTier) or sec.moatTier))
        or (eg and eg.craftMoatTier) or nil
    local moatMask = ob.moatMask or ob.craftMoatMask or (sec and sec.craftMoatMask) or nil
    local moatDesc = (BS and moatTier ~= nil) and BS.GetMoat(moatTier, moatMask) or nil
    local trapDesc = (BS and isCraftTrap) and BS.GetRisk(isLvlDump and "LVL_DUMP" or "FEEDER") or nil
    local trapLbl = (trapDesc and trapDesc.text) or (isLvlDump and "LVL DUMP" or "FEEDER")
    local trapPal = (BS and isCraftTrap) and BS.GetPalette((trapDesc and trapDesc.tone) or "danger", false) or nil
    local trapHex = (trapPal and trapPal.hex) or C.HEX.gold
    local buyMatDesc = (BS and isBelowMat) and BS.GetAction("BUY_MAT") or nil
    local buyMatLbl = (buyMatDesc and buyMatDesc.text) or "BUY <MAT"
    local baitDesc = (BS and ob.isBaitAsk1 == true) and BS.GetRisk("BAIT_1") or nil
    local wickUpDesc = (BS and ob.isWickUp == true) and BS.GetRisk("WICK_UP") or nil

    if view._depthPane._lblBbo then
        if nAsks > 0 then
            if isCraftTrap then
                if craftCeilG > 0 then
                    view._depthPane._lblBbo:SetText(format("|cff%sCRAFT COST CEIL: %s [%s]|r", trapHex, H.fmtResetGold(craftCeilG), trapLbl))
                else
                    view._depthPane._lblBbo:SetText(format("|cff%sCRAFT COST TRAP [%s]|r", trapHex, trapLbl))
                end
            elseif rst > 0 then
                local rHex = resetUnprof and C.HEX.gold or C.HEX.cyan
                local extraTag = ""
                if isBelowMat then
                    local bmPal = BS and BS.GetPalette("buymat", false)
                    extraTag = format(" |cff%s[%s]|r", (bmPal and bmPal.hex) or C.HEX.cyan, buyMatLbl)
                elseif baitDesc then
                    local wPal = BS and BS.GetPalette(baitDesc.tone, false)
                    extraTag = format(" |cff%s%s|r", (wPal and wPal.hex) or C.HEX.gold, baitDesc.bracket)
                elseif wickUpDesc then
                    local wPal = BS and BS.GetPalette(wickUpDesc.tone, false)
                    extraTag = format(" |cff%s%s|r", (wPal and wPal.hex) or C.HEX.gold, wickUpDesc.bracket)
                end
                if isTruncated then
                    local clrStr = (rst >= 1000) and format(">%sg+", H.fmtInt(floor(rst + 0.5))) or H.fmtResetGold(rst)
                    view._depthPane._lblBbo:SetText(format("|cff%sCLEAR TOP %d: %s|r%s", rHex, nAsks, clrStr, extraTag))
                else
                    view._depthPane._lblBbo:SetText(format("|cff%sRESET TO 7D: %s|r%s", rHex, H.fmtResetGold(rst), extraTag))
                end
            else
                view._depthPane._lblBbo:SetText("AH ASK CURVE")
            end
        else
            view._depthPane._lblBbo:SetText("No AH depth tiers in snapshot")
        end
    end
    if view._obDepthBox then
        view._obDepthBox._tipTitle = "AH Ask Supply Curve & Reset Cost"
        local craftNote = ""
        if isCraftTrap then
            local mStr = moatDesc and (" [" .. moatDesc.text .. "]") or ""
            local cStr = craftCeilG > 0 and (" " .. H.fmtResetGold(craftCeilG)) or ""
            local tTip = (trapDesc and trapDesc.tip ~= "" and (" " .. trapDesc.tip)) or " Sweeping above CRAFT COST feeds rival crafters."
            craftNote = format(" CRAFT COST ceiling%s:%s.%s", mStr, cStr, tTip)
        elseif isBelowMat and rawCraftResetG > 0 then
            craftNote = format(" [%s] Spot sits below normalized CRAFT COST (%s).", buyMatLbl, H.fmtResetGold(rawCraftResetG))
        elseif moatDesc and craftCeilG > 0 then
            craftNote = format(" CRAFT COST (%s): %s.", moatDesc.text, H.fmtResetGold(craftCeilG))
        end
        if isTruncated and unseenQty > 0 then
            view._obDepthBox._tipBody = format(
                "Partial snapshot: clearing the visible top %d tiers (%s units up to %s) costs %s. +%s unseen units sit above %s (full clear floor >%sg+).%s%s",
                nAsks, H.fmtInt(totalAskQty), H.fmtTickerGold(maxAskPx), H.fmtResetGold(rst),
                H.fmtInt(unseenQty), H.fmtTickerGold(maxAskPx), H.fmtInt(floor((minFullEstG or rst) + 0.5)),
                resetUnprof and format(" Amber warning: clearing visible tiers does NOT profit at 7D Avg after the %d%% AH cut!", cutPct) or "",
                craftNote
            )
        else
            view._obDepthBox._tipBody = format(
                "Cumulative ask units from cheapest Ask #1 across price tiers. Reset to 7D Avg: %s (%s units).%s%s%s",
                H.fmtResetGold(rst), H.fmtInt(belowQty),
                resetUnprof and format(" Amber warning: sweeping to 7D Avg does NOT profit after the %d%% AH cut!", cutPct) or "",
                flipRst > 0 and format(" Net-profitable flip reset (<=%d%% 7D Avg): %s.", netPct, H.fmtResetGold(flipRst)) or "",
                craftNote
            )
        end
    end

    -- Up to 10 REAL ascending Ask Tier rows (cheapest Ask #1 at top -> Ask Wall #10)
    -- 3 honest zones: Teal (<= 7D Avg * ahNet flip-profitable), Amber (AH fee dead-zone), Coral (> 7D Avg)
    local maxCum = max(1, tonumber(ob.maxCum) or tonumber(ob.totalAskQty) or 1)
    local maxQty = max(1, tonumber(ob.maxQty) or 1)
    if nAsks > 0 then
        for i = 1, min(10, nAsks) do
            local lv = asks[i]
            if lv then
                if (lv.cum or 0) > maxCum then maxCum = lv.cum end
                if (lv.qty or 0) > maxQty then maxQty = lv.qty end
            end
        end
    end

    local capRows = min(10, maxVis)
    local hasClippedRows = (nAsks > capRows)
    local showTruncFoot = nAsks > 0 and (isPartial or hasClippedRows)
    local effMaxVis = (showTruncFoot and nAsks >= capRows and capRows > 1) and (capRows - 1) or capRows
    local shownRows = 0
    local rowFont = rowH <= 14 and 8.5 or 9.5
    local runCumQty = 0
    local runCumNot = 0
    for i = 1, 10 do
        local r = view._obAskRows[i]
        local lv = (i <= effMaxVis) and asks[i] or nil
        if lv then
            shownRows = shownRows + 1
            local px = tonumber(lv.px) or 0
            local rawLvPx = tonumber(lv.rawPx) or px
            local qty = tonumber(lv.qty) or 0
            runCumQty = runCumQty + qty
            local cum = tonumber(lv.cum) or runCumQty
            local notVal = tonumber(lv.notional) or (px * qty)
            runCumNot = runCumNot + notVal
            local cumNot = tonumber(lv.cumNotional) or runCumNot
            local isBelowMkt = false
            local isFlipProf = false
            if hasMkt7d then
                if lv.isBelowMkt ~= nil then
                    isBelowMkt = (lv.isBelowMkt == true)
                else
                    isBelowMkt = (rawLvPx <= mkt7d + 1e-6)
                end
                if lv.isFlipProfitable ~= nil then
                    isFlipProf = (lv.isFlipProfitable == true)
                elseif lv.isFlipBelowMkt ~= nil then
                    isFlipProf = (lv.isFlipBelowMkt == true)
                else
                    isFlipProf = (rawLvPx <= mkt7d * ahNet + 1e-6)
                end
            end
            local isAboveCraftCeil = isCraftTrap and (craftCeilG > 0) and (rawLvPx > craftCeilG + 1e-6)
            if isAboveCraftCeil then
                isFlipProf = false
            end
            local isFeeDead = (not isAboveCraftCeil) and isBelowMkt and (not isFlipProf)

            local cCum = isFlipProf and C.COL.obBelowCum or (isFeeDead and C.COL.obFeeCum or C.COL.obAskCum)
            local cQty = isFlipProf and C.COL.obBelowQty or (isFeeDead and C.COL.obFeeQty or C.COL.obAskQty)
            local cEdg = isFlipProf and C.COL.obBelowEdge or (isFeeDead and C.COL.obFeeEdge or C.COL.obAskEdge)
            local cPx  = isFlipProf and C.COL.bullPx or (isFeeDead and C.COL.gold or C.COL.bearPx)
            local cNot = isFlipProf and C.COL.bullText or (isFeeDead and C.COL.gold or C.COL.textPrimary)

            H.setSolid(r._cumBar, cCum)
            H.setSolid(r._qtyBar, cQty)
            H.setSolid(r._edge,   cEdg)
            H.setTextCol(r._px,   cPx)

            local cumW = max(8, floor(innerW * H.clamp(cum / maxCum, 0.05, 1.0)))
            local qtyW = max(5, floor(innerW * H.clamp((qty / maxQty) * 0.62, 0.04, 0.65)))
            r._cumBar:ClearAllPoints()
            r._cumBar:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -1)
            r._cumBar:SetSize(cumW, max(4, rowH - 2))
            r._qtyBar:ClearAllPoints()
            r._qtyBar:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -2)
            r._qtyBar:SetSize(qtyW, max(4, rowH - 4))

            local isWall = qty >= maxQty * 0.60
            if r._lastFont ~= rowFont then
                local subFont = rowFont - 0.5
                H.applyFont(r._px,  rowFont, "semibold")
                H.applyFont(r._qty, rowFont, isWall and "semibold" or "regular")
                H.applyFont(r._cum, subFont, "regular")
                H.applyFont(r._not, subFont, "semibold")
                r._lastFont = rowFont
                r._lastWall = isWall
            elseif r._lastWall ~= isWall then
                H.applyFont(r._qty, rowFont, isWall and "semibold" or "regular")
                r._lastWall = isWall
            end
            H.setTextCol(r._qty, isWall and C.COL.textWhite or C.COL.textName)
            H.setTextCol(r._not, cNot)

            r._px:SetText(H.fmtTickerGold(px))
            r._qty:SetText(H.fmtInt(qty))
            r._cum:SetText(H.fmtInt(cum))
            r._not:SetText(H.fmtResetGold(cumNot))
            local tierStatus
            if isAboveCraftCeil then
                tierStatus = format("[%s] Above CRAFT COST ceiling (%s) -- feeds crafters", trapLbl, H.fmtTickerGold(craftCeilG))
            elseif isBelowMat and rawCraftResetG > 0 and rawLvPx <= rawCraftResetG * 0.80 + 1e-6 then
                tierStatus = format("[%s] Below normalized CRAFT COST (%s)", buyMatLbl, H.fmtTickerGold(rawCraftResetG))
            else
                tierStatus = isFlipProf and "Flip-profitable below 7D net" or (isFeeDead and "Below 7D raw (fee-dead)" or "Above 7D market")
            end
            r._tipTitle = format("Ask Tier #%d - %s", i, H.fmtTickerGold(px))
            r._tipBody = format("Tier Qty: %s | Cumulative: %s | Reset Cost: %s | %s",
                H.fmtInt(qty), H.fmtInt(cum), H.fmtResetGold(cumNot), tierStatus)
            r:Show()
        else
            r._tipTitle = nil
            r._tipBody = nil
            r:Hide()
        end
    end

    if view._obTruncFooter then
        local lastShown = (shownRows > 0) and asks[shownRows] or nil
        local shownCum = (lastShown and tonumber(lastShown.cum)) or runCumQty
        local totalAll = max(totalListed, totalAskQty)
        local overflowQty = max(0, floor(totalAll - shownCum + 0.5))
        local cutoffPx = (lastShown and tonumber(lastShown.px)) or maxAskPx
        local clippedTiers = max(0, nAsks - shownRows)
        if showTruncFoot and (overflowQty > 0 or clippedTiers > 0) then
            local footY = rowStartY + shownRows * (rowH + 1) + 2
            local footStr = (overflowQty > 0)
                and format("+%s more listed above %s", H.fmtInt(overflowQty), H.fmtTickerGold(cutoffPx))
                or format("+%d more tiers above %s", clippedTiers, H.fmtTickerGold(cutoffPx))
            view._obTruncFooter:ClearAllPoints()
            view._obTruncFooter:SetPoint("TOPLEFT", view._obBody, "TOPLEFT", 0, -footY)
            view._obTruncFooter:SetSize(innerW, max(12, rowH))
            view._obTruncFooter._txt:SetText(footStr)
            if isPartial and clippedTiers > 0 then
                view._obTruncFooter._tipTitle = "Truncated Depth & Viewport"
                view._obTruncFooter._tipBody = format(
                    "Showing %d cheapest tiers (%s units up to %s). %d more snapshot tiers plus %s unseen units (%s total) sit above %s.",
                    shownRows, H.fmtInt(shownCum), H.fmtTickerGold(cutoffPx),
                    clippedTiers, H.fmtInt(unseenQty), H.fmtInt(overflowQty), H.fmtTickerGold(cutoffPx)
                )
            elseif clippedTiers > 0 then
                view._obTruncFooter._tipTitle = "Additional Ask Tiers"
                view._obTruncFooter._tipBody = format(
                    "Showing %d of %d ask tiers (%s units up to %s) at current panel height. %s additional units in %d higher tiers sit above %s.",
                    shownRows, nAsks, H.fmtInt(shownCum), H.fmtTickerGold(cutoffPx),
                    H.fmtInt(overflowQty), clippedTiers, H.fmtTickerGold(cutoffPx)
                )
            else
                view._obTruncFooter._tipTitle = "Truncated Snapshot Depth"
                view._obTruncFooter._tipBody = format(
                    "Only the cheapest %d tiers (%s units) are stored in the realm snapshot. %s more units are listed on the AH above %s.",
                    nAsks, H.fmtInt(totalAskQty), H.fmtInt(overflowQty), H.fmtTickerGold(cutoffPx)
                )
            end
            view._obTruncFooter:Show()
        else
            view._obTruncFooter:Hide()
        end
    end

    if nAsks == 0 then
        view._obEmptyFs:Show()
    else
        view._obEmptyFs:Hide()
    end

    H.renderOrderBookRefStrip(view, snap, ob, sec, asks, hasMkt7d, mkt7d)
end

function H.renderOrderBookRefStrip(view, snap, ob, sec, asks, hasMkt7d, mkt7d)
    -- Bottom Honest Buying Reference Strip: 7D MKT AVG | 30D HIST | 6-Tier Box 3
    local ahNet, cutPct, netPct = H.ahCutInfo(snap)
    local nearMult = max(0.5, ahNet - 0.10)
    local b1, b2, b3 = view._obRefBoxes[1], view._obRefBoxes[2], view._obRefBoxes[3]
    local vc = snap.verdictCtx or (sec and sec.verdictCtx)
    local eg = vc and (vc.econGuard or vc.economicGuard) or nil
    local hist30d
    if ob.histAvg30d ~= nil then
        hist30d = tonumber(ob.histAvg30d) or 0
    elseif ob.box3Mode ~= nil then
        hist30d = 0
    else
        hist30d = (sec and tonumber(sec.histAvg30d)) or 0
    end
    local isCraftCd = (sec and sec.craftIsCooldown == true) or (ob.craftIsCooldown == true) or false
    local rawCraftG = tonumber(ob.craftCostG) or (sec and tonumber(sec.craftCostG)) or 0
    local vendorG = tonumber(ob.vendorSellG) or (sec and tonumber(sec.vendorSellG)) or 0
    local vendorCapG = tonumber(ob.vendorCapG)
        or (sec and tonumber(sec.vendorCapG))
        or (eg and tonumber(eg.vendorCapG))
        or 0
    local minAsk = tonumber(ob.minAsk) or (asks[1] and tonumber(asks[1].px)) or (sec and tonumber(sec.lastPrice)) or 0
    local rawAsk = tonumber(ob.rawMinAsk) or (sec and tonumber(sec.rawMinAskPx)) or minAsk
    local beResaleG = (rawAsk > 0) and (rawAsk / ahNet) or 0

    b1._lbl:SetText("7D MKT AVG")
    b1._val:SetText(hasMkt7d and H.fmtRefGold(mkt7d) or "--")
    H.setTextCol(b1._val, hasMkt7d and C.COL.gold or C.COL.textMuted)
    b1._tipTitle = "7-Day Market Average"
    b1._tipBody = hasMkt7d
        and format("Real 7D AH market average. Tiers <=%d%% highlight teal (beats %d%% AH cut); %d-100%% highlight amber (fee dead-zone).", netPct, cutPct, netPct)
        or "No 7-day market average available in this live spot-only snapshot."

    b2._lbl:SetText("30D HIST")
    b2._val:SetText(hist30d > 0 and H.fmtRefGold(hist30d) or "--")
    H.setTextCol(b2._val, hist30d > 0 and C.COL.textPrimary or C.COL.textMuted)
    b2._tipTitle = "30-Day Historical Average"
    b2._tipBody = hist30d > 0
        and "Longer-term 30-day historical AH reference price from realm history."
        or "No 30-day historical AH average available in this snapshot."

    -- Box 3: 6-tier priority (Near Cap >=70% > Craft non-CD > CD Mats > Vendor Cap > Vendor Floor >=5% > BE Resale)
    local b3Mode = (type(ob.box3Mode) == "string" and ob.box3Mode ~= "") and ob.box3Mode or nil
    local b3Label = (type(ob.box3Label) == "string" and ob.box3Label ~= "") and ob.box3Label or nil
    local b3ValG = tonumber(ob.box3ValueG) or 0
    local b3Sub = (type(ob.box3Sub) == "string" and ob.box3Sub ~= "") and ob.box3Sub or nil
    if not b3Mode then
        if vendorCapG > 0 and rawAsk > 0 and rawAsk >= vendorCapG * 0.70 then
            b3Mode, b3Label, b3ValG = "VENDOR_CAP", "VENDOR CAP", vendorCapG
        elseif (not isCraftCd) and rawCraftG > 0 then
            b3Mode, b3Label, b3ValG = "CRAFT_COST", "CRAFT COST", rawCraftG
        elseif isCraftCd and rawCraftG > 0 then
            b3Mode, b3Label, b3ValG = "CD_MATS", "MATS (CD)", rawCraftG
        elseif vendorCapG > 0 then
            b3Mode, b3Label, b3ValG = "VENDOR_CAP", "VENDOR CAP", vendorCapG
        elseif vendorG > 0 and (rawAsk <= 0 or vendorG >= rawAsk * 0.05) then
            b3Mode, b3Label, b3ValG = "VENDOR_FLOOR", "VENDOR FLOOR", vendorG
        else
            b3Mode, b3Label, b3ValG = "BE_RESALE", format("%d%% BE RESALE", cutPct), beResaleG
        end
    end

    local effCraftG = rawCraftG > 0 and rawCraftG or ((b3Mode == "CRAFT_COST" or b3Mode == "CD_MATS") and b3ValG or 0)
    local craftNetProfG = (sec and tonumber(sec.craftNetProfitG))
        or (ob and tonumber(ob.craftNetProfitG))
        or ((effCraftG > 0 and rawAsk > 0) and (rawAsk * ahNet - effCraftG) or nil)
    local craftNetPct = (effCraftG > 0 and craftNetProfG ~= nil) and ((craftNetProfG / effCraftG) * 100.0) or nil
    local craftRecipe = (sec and (sec.craftDisplayLabel or sec.craftFormula)) or ob.craftDisplayLabel or nil
    local subSuffix = b3Sub and (" " .. b3Sub) or ""

    if b3Mode == "CRAFT_COST" then
        local cVal = b3ValG > 0 and b3ValG or rawCraftG
        b3._lbl:SetText(b3Label or "CRAFT COST")
        b3._val:SetText(H.fmtRefGold(cVal))
        local craftProfit
        if craftNetProfG ~= nil then
            craftProfit = (craftNetProfG > 0)
        else
            craftProfit = (rawAsk > 0 and cVal < rawAsk * ahNet)
        end
        H.setTextCol(b3._val, craftProfit and C.COL.bullPx or C.COL.textPrimary)
        b3._tipTitle = "Real Craft Cost Floor"
        local profTxt = (craftNetProfG ~= nil and craftNetPct ~= nil)
            and format(" Net craft profit after %d%% AH cut: %sg (%s%%).", cutPct, H.fmtSign(craftNetProfG, 2), H.fmtSign(craftNetPct, 1))
            or ""
        local recTxt = (craftRecipe and craftRecipe ~= "") and (" Recipe: " .. tostring(craftRecipe) .. ".") or ""
        b3._tipBody = format("Live AH reagent cost: %s vs %s Ask #1.%s%s%s", H.fmtTickerGold(cVal), H.fmtTickerGold(minAsk), profTxt, recTxt, subSuffix)
    elseif b3Mode == "CD_MATS" then
        local cVal = b3ValG > 0 and b3ValG or rawCraftG
        b3._lbl:SetText(b3Label or "MATS (CD)")
        b3._val:SetText(H.fmtRefGold(cVal))
        H.setTextCol(b3._val, (craftNetProfG and craftNetProfG > 0) and C.COL.gold or C.COL.textSec)
        b3._tipTitle = "Cooldown Craft Mats Cost"
        local cdHrs = (sec and tonumber(sec.craftCooldownHrs)) or 0
        local cdTxt = cdHrs > 0 and format(" (%dh cooldown)", floor(cdHrs + 0.5)) or " (cooldown gated)"
        local profTxt = (craftNetProfG ~= nil and craftNetPct ~= nil)
            and format(" Net CD craft profit after %d%% AH cut: %sg (%s%%).", cutPct, H.fmtSign(craftNetProfG, 2), H.fmtSign(craftNetPct, 1))
            or ""
        b3._tipBody = format("Reagent cost %s%s -- NOT a free repeatable craft floor.%s%s", H.fmtTickerGold(cVal), cdTxt, profTxt, subSuffix)
    elseif b3Mode == "VENDOR_CAP" then
        local capVal = b3ValG > 0 and b3ValG or vendorCapG
        b3._lbl:SetText(b3Label or "VENDOR CAP")
        b3._val:SetText(H.fmtRefGold(capVal))
        local nearCap = (rawAsk > 0) and (rawAsk >= capVal * nearMult)
        H.setTextCol(b3._val, nearCap and C.COL.bearText or C.COL.gold)
        b3._tipTitle = format("NPC Vendor Cap (%s)", H.fmtGold(capVal))
        b3._tipBody = format("WoW: Forever Mister Graphed hard vendor ceiling (%s gross / %s net after %d%% AH cut).%s", H.fmtGold(capVal), H.fmtGold(capVal * ahNet), cutPct, subSuffix)
    elseif b3Mode == "VENDOR_FLOOR" then
        local vVal = b3ValG > 0 and b3ValG or vendorG
        b3._lbl:SetText(b3Label or "VENDOR FLOOR")
        b3._val:SetText(H.fmtRefGold(vVal))
        H.setTextCol(b3._val, vVal > 0 and C.COL.textName or C.COL.textMuted)
        b3._tipTitle = "NPC Vendor Floor"
        b3._tipBody = format("Guaranteed NPC vendor sell price floor (%s).%s", H.fmtRefGold(vVal), subSuffix)
    else
        local beVal = b3ValG > 0 and b3ValG or beResaleG
        b3._lbl:SetText(b3Label or format("%d%% BE RESALE", cutPct))
        b3._val:SetText(H.fmtRefGold(beVal))
        H.setTextCol(b3._val, beVal > 0 and C.COL.cobaltText or C.COL.textMuted)
        b3._tipTitle = format("%d%% AH Break-Even Resale", cutPct)
        b3._tipBody = format("Minimum AH resale price (%s) required to clear the %d%% AH cut when buying at Ask #1 (%s).%s", H.fmtTickerGold(beVal), cutPct, H.fmtTickerGold(minAsk), subSuffix)
    end
end

---------------------------------------------------------------------------------------------------
-- 6. Public View Contract Methods
---------------------------------------------------------------------------------------------------
function V:GetFrame()
    return self.frame
end

function V:Show()
    if self.frame and self.frame.Show then self.frame:Show() end
    if self._dirty or not self._renderedOnce then
        self:Render()
    end
end

function V:Hide()
    H.cleanupOnHide(self)
    if self.frame and self.frame.Hide then self.frame:Hide() end
end

function V:IsShown()
    return self.frame and self.frame.IsShown and self.frame:IsShown() or false
end

function V:Layout(w, h, skipRender)
    local fw = max(680, floor(tonumber(w) or (self.frame:GetWidth() or 1440)))
    local fh = max(460, floor(tonumber(h) or (self.frame:GetHeight() or 860)))
    local changed = (not self._laidOut) or self._w ~= fw or self._h ~= fh
    self._w = fw
    self._h = fh
    self._inLayout = true
    self.frame:SetSize(fw, fh)

    local wideShort = (fw >= 1120 and (fh < 680 or (fw / fh) >= 1.78))
    local compactH = (fh < 640)
    self._wideShort = wideShort
    self._compactH = compactH

    local topBarH = compactH and 32 or C.TOPBAR_H
    local bodyY = topBarH
    local bodyH = max(220, fh - bodyY)

    H.layoutTopBar(self, fw, topBarH)
    if wideShort then
        local midW = H.clamp(floor(fw * 0.23), 272, 326)
        local bookW = H.clamp(floor(fw * 0.23), 272, 326)
        local centerW = max(360, fw - midW - bookW)
        H.layoutChartArea(self, 0, bodyY, centerW, bodyH, compactH)
        H.layoutRightPanel(self, centerW, bodyY, midW + bookW, bodyH, true, midW, bookW)
    else
        local availW = max(320, fw)
        local rightW = H.clamp(floor(availW * 0.285), 308, 400)
        local centerW = max(240, availW - rightW)
        H.layoutChartArea(self, 0, bodyY, centerW, bodyH, compactH)
        H.layoutRightPanel(self, centerW, bodyY, rightW, bodyH, false)
    end

    self._laidOut = true
    self._inLayout = false
    if (not skipRender) and changed and self._snap then
        if self:IsShown() then
            self:Render()
        else
            self._dirty = true
        end
    end
end

function V:SetData(tickerOrItemID, tfKey, returnLabel, snapshotOpts)
    local prebuilt = nil
    if type(tickerOrItemID) == "table" and tickerOrItemID.security then
        prebuilt = tickerOrItemID
        self._ticker = prebuilt.security.sym or prebuilt.security.itemID or self._ticker
        if prebuilt.meta and prebuilt.meta.tfKey then
            self._tfKey = H.normTfKey(prebuilt.meta.tfKey)
        end
    elseif tickerOrItemID ~= nil then
        self._ticker = tickerOrItemID
    end

    if type(tfKey) == "string" and tfKey ~= "" then
        self._tfKey = H.normTfKey(tfKey)
    end
    if snapshotOpts ~= nil then
        self._snapshotOpts = snapshotOpts
    end

    self._hoverIdx = nil
    if prebuilt then
        self._snap = prebuilt
        self._dirty = false
    else
        self._dirty = true
    end

    if self:IsShown() then
        self:Render()
    end
end

function V:Render()
    if not self._w or self._w < 100 then
        local w = self.frame:GetWidth()
        local h = self.frame:GetHeight()
        if w and w >= 200 and h and h >= 200 then
            self:Layout(w, h, true)
        end
    end
    local snap = H.ensureSnapshot(self)
    if not snap then return end

    H.renderTopBar(self, snap)
    H.layoutChartPanes(self, snap)
    H.renderChartHeader(self, snap, self._hoverIdx or (snap.bars and #snap.bars or 1))
    H.renderChartStack(self, snap)
    H.renderRatingCard(self, snap)
    H.renderPivotsCard(self, snap)
    H.renderOrderBookCard(self, snap)
    self._renderedOnce = true
end

function V:Invalidate()
    self._snap = nil
    self._dirty = true
    local mdl = H.model()
    if mdl and type(mdl.Invalidate) == "function" then
        mdl.Invalidate()
    end
end

function H.onRootSizeChanged(frame, w, h)
    local view = frame and frame._gfDeepDive
    if not view or view._inLayout or not w or not h or w < 100 or h < 100 then return end
    if abs(w - (view._w or 0)) < 1 and abs(h - (view._h or 0)) < 1 then return end
    view:Layout(w, h)
end

---------------------------------------------------------------------------------------------------
-- 7. Public Constructor: M.Create(parent, opts)
---------------------------------------------------------------------------------------------------
function M.Create(parent, opts)
    opts = type(opts) == "table" and opts or {}
    local root = CreateFrame("Frame", nil, parent)
    if root.SetClipsChildren then root:SetClipsChildren(true) end
    local bg = root:CreateTexture(nil, "BACKGROUND", nil, 0)
    bg:SetAllPoints(root)
    H.setSolid(bg, C.COL.bgApp)

    local view = setmetatable({
        frame = root,
        _opts = opts,
        _ticker = "TITAN",
        _tfKey = "1H",
        _snapshotOpts = nil,
        _hoverIdx = nil,
        _signalsOpen = false,
        _dirty = true,
        _laidOut = false,
        _inLayout = false,
        _renderedOnce = false,
        _snap = nil,
        _w = 0,
        _h = 0,
        _vis = {
            ema9 = true, ema21 = true, sma50 = true, bb = true,
            pivots = true, rsi = true, stoch = false, macd = true,
        },
        _userVisOverride = {},
        _wideShort = false,
        _compactH = false,
        _bySym = {},
        _paneHeights = { 0, 0, 0, 0, 0 },
        _pivColX = { 2, 180, 265, 338 },
        _obColX = { 5, 146, 217, 334 },
        _legTexts = { "", "", "", "", "", "", "", "" },
        _priceData = {},
        _xTickIndices = {},
        _priceVis = {
            ema9 = true, ema21 = true, sma50 = true, bb = true, pivots = true, vwap = false,
        },
        _priceOpts = {
            axisW = C.AXIS_W, rightCushion = C.RIGHT_CUSHION,
            showXAxis = false, showS1 = true, countdown = nil, title = nil, visible = nil,
            priceSuffix = "g",
        },
        _volOpts = { axisW = C.AXIS_W, rightCushion = C.RIGHT_CUSHION },
        _rsiOpts = {
            axisW = C.AXIS_W, rightCushion = C.RIGHT_CUSHION,
            loBand = 30, hiBand = 70, minVal = 0, maxVal = 100,
            color1 = C.COL.rsiViolet, color2 = C.COL.rsiSmaGold, title = "RSI(14)",
        },
        _stochOpts = {
            axisW = C.AXIS_W, rightCushion = C.RIGHT_CUSHION,
            loBand = 20, hiBand = 80, minVal = 0, maxVal = 100,
            color1 = C.COL.stochSky, color2 = C.COL.orange, title = "STOCH(14,3,3)",
        },
        _macdOpts = { axisW = C.AXIS_W, rightCushion = C.RIGHT_CUSHION, isWarmed = true },
        _gaugeOpts = { label = "NEUTRAL", color = C.COL.bullBright },
    }, V)
    root._gfDeepDive = view
    root:SetScript("OnHide", H.onRootHide)
    root:SetScript("OnSizeChanged", H.onRootSizeChanged)
    view._cleanupOnHide = H.cleanupOnHide

    H.buildTopBar(view)
    H.buildChartHeader(view)
    H.buildChartStack(view)

    local rp = CreateFrame("Frame", nil, root)
    local rpBg = rp:CreateTexture(nil, "BACKGROUND", nil, 0)
    rpBg:SetAllPoints(rp)
    H.setSolid(rpBg, C.COL.bgPanel)
    local rpSep = rp:CreateTexture(nil, "OVERLAY", nil, 4)
    rpSep:SetPoint("TOPLEFT", rp, "TOPLEFT", 0, 0)
    rpSep:SetPoint("BOTTOMLEFT", rp, "BOTTOMLEFT", 0, 0)
    rpSep:SetWidth(1)
    H.setSolid(rpSep, C.COL.borderHard)
    view._rightPanel = rp

    local bookSep = rp:CreateTexture(nil, "OVERLAY", nil, 4)
    bookSep:SetWidth(1)
    H.setSolid(bookSep, C.COL.borderHard)
    bookSep:Hide()
    view._bookLeftSep = bookSep

    H.buildRightRatingCard(view, rp)
    H.buildRightPivotsCard(view, rp)
    H.buildRightOrderBookCard(view, rp)

    local pw = (parent and parent.GetWidth and tonumber(parent:GetWidth())) or 0
    local ph = (parent and parent.GetHeight and tonumber(parent:GetHeight())) or 0
    if pw >= 680 and ph >= 460 then
        view:Layout(pw, ph, true)
    end
    return view
end

return M
