-- Goblin Finance View 2: Finviz Pro Market Breadth, Treemap, RRG, Screener & 8x8 PCA Correlation
-- Pure ASCII Lua 5.1, strictly pooled frames/regions (zero allocations on Render/Layout), event-driven only.
local _, ns = ...

local M = {}
ns.GoblinFinanceView2 = M

local Proto = {}
Proto.__index = Proto

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local sqrt, sin, cos, pi, atan2 = math.sqrt, math.sin, math.cos, math.pi, math.atan2
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local ipairs, pairs, pcall, tsort = ipairs, pairs, pcall, table.sort

local C = {
    MAX_SCREENER_ROWS = 14,
    MAX_RRG_SECTORS = 8,
    MAX_RRG_TICKERS = 3,
    MAX_CORR_PAIRS = 3,
    MAX_TURN_BARS = 12,
    TURN_DASH_COUNT = 8,
    CORR_MODES = {
        { key = "sectors", label = "SECTORS" },
        { key = "items",   label = "ITEMS" },
    },
    CARD_WEIGHTS = { 0.222, 0.192, 0.198, 0.198, 0.190 },
    COLORS = {
        canvas       = { 0.027, 0.039, 0.059, 1.00 }, -- #070A0F
        panel        = { 0.055, 0.075, 0.106, 1.00 }, -- #0E131B
        panelHdr     = { 0.071, 0.102, 0.149, 1.00 }, -- #121A26
        sidebar      = { 0.047, 0.067, 0.098, 1.00 }, -- #0C1119
        inset        = { 0.063, 0.090, 0.137, 1.00 }, -- #101723
        chipIdle     = { 0.043, 0.063, 0.094, 1.00 }, -- #0B1018
        segBg        = { 0.035, 0.051, 0.078, 1.00 }, -- #090D14
        track        = { 0.098, 0.133, 0.192, 1.00 }, -- #192231
        rail         = { 0.137, 0.192, 0.275, 1.00 }, -- #233146 (high-contrast 7D range rail)
        iqr          = { 0.231, 0.322, 0.451, 1.00 }, -- #3B5273 (high-contrast 25-75% IQR band)
        border       = { 0.110, 0.149, 0.212, 1.00 }, -- #1C2636
        borderStrong = { 0.165, 0.224, 0.306, 1.00 }, -- #2A394E
        rowStripe    = { 1.000, 1.000, 1.000, 0.018 },
        rowDivider   = { 0.110, 0.149, 0.212, 0.48 },
        plotBorder   = { 0.141, 0.196, 0.275, 1.00 }, -- #243246
        tmSecFrame   = { 0.114, 0.165, 0.239, 1.00 }, -- #1D2A3D
        hoverTint    = { 0.220, 0.741, 0.973, 0.12 },
        activeSecBg  = { 0.063, 0.725, 0.506, 0.14 },
        activeSecBrd = { 0.063, 0.725, 0.506, 0.52 },
        chipActBg    = { 0.220, 0.741, 0.973, 0.18 },
        chipActBrd   = { 0.220, 0.741, 0.973, 0.52 },
        textPrimary  = { 0.922, 0.945, 0.973, 1.00 }, -- #EBF1F8
        textBright   = { 0.973, 0.980, 0.988, 1.00 }, -- #F8FAFC
        textSkyLight = { 0.878, 0.949, 0.996, 1.00 }, -- #E0F2FE
        textMint     = { 0.820, 0.980, 0.898, 1.00 }, -- #D1FAE5
        textSecondary= { 0.580, 0.651, 0.745, 1.00 }, -- #94A6BE
        textMuted    = { 0.486, 0.573, 0.678, 1.00 }, -- #7C92AD (WCAG >= 5.2:1)
        pos          = { 0.063, 0.725, 0.506, 1.00 }, -- #10B981
        tmAccent     = { 0.063, 0.788, 0.471, 1.00 }, -- vivid emerald for Treemap header bar
        posBright    = { 0.204, 0.827, 0.600, 1.00 }, -- #34D399
        posTagBg     = { 0.063, 0.725, 0.506, 0.14 },
        posTagBrd    = { 0.063, 0.725, 0.506, 0.34 },
        neg          = { 0.957, 0.247, 0.369, 1.00 }, -- #F43F5E
        negBright    = { 0.984, 0.443, 0.522, 1.00 }, -- #FB7185
        negTagBg     = { 0.957, 0.247, 0.369, 0.15 },
        negTagBrd    = { 0.957, 0.247, 0.369, 0.36 },
        warn         = { 0.961, 0.620, 0.043, 1.00 }, -- #F59E0B
        warnBright   = { 0.984, 0.749, 0.141, 1.00 }, -- #FBBF24
        warnGold     = { 0.988, 0.827, 0.302, 1.00 }, -- #FCD34D
        warnLight    = { 1.000, 0.882, 0.451, 1.00 }, -- #FFE173 (high-contrast badge >= 11:1)
        warnTagBg    = { 0.961, 0.620, 0.043, 0.15 },
        warnTagBrd   = { 0.961, 0.620, 0.043, 0.36 },
        info         = { 0.220, 0.741, 0.973, 1.00 }, -- #38BDF8
        infoBright   = { 0.490, 0.827, 0.988, 1.00 }, -- #7DD3FC
        infoTagBg    = { 0.220, 0.741, 0.973, 0.14 },
        infoTagBrd   = { 0.220, 0.741, 0.973, 0.36 },
        teal         = { 0.078, 0.722, 0.651, 1.00 }, -- #14B8A6
        slate        = { 0.580, 0.639, 0.722, 1.00 }, -- #94A3B8
        slateLight   = { 0.796, 0.835, 0.882, 1.00 }, -- #CBD5E1
        slateTagBg   = { 0.580, 0.639, 0.722, 0.13 },
        slateTagBrd  = { 0.580, 0.639, 0.722, 0.32 },
        flatBar      = { 0.392, 0.455, 0.545, 1.00 }, -- #64748B
        barHigh      = { 0.149, 0.427, 0.388, 1.00 }, -- #266D63
        barLow       = { 0.176, 0.255, 0.353, 1.00 }, -- #2D415A
        riskBg       = { 0.055, 0.106, 0.114, 1.00 }, -- #0E1B1D (opaque dark teal-slate; >6:1 red contrast)
        riskBrd      = { 0.063, 0.725, 0.506, 0.26 },
        riskText     = { 0.745, 0.812, 0.886, 1.00 }, -- #BECFDF
    },
    TM_RAMP = {
        { 0.651, 0.118, 0.212, 1.0 },
        { 0.490, 0.129, 0.204, 1.0 },
        { 0.322, 0.125, 0.180, 1.0 },
        { 0.224, 0.125, 0.169, 1.0 },
        { 0.141, 0.188, 0.251, 1.0 },
        { 0.086, 0.259, 0.212, 1.0 },
        { 0.078, 0.365, 0.275, 1.0 },
        { 0.067, 0.478, 0.345, 1.0 },
        { 0.051, 0.580, 0.408, 1.0 },
    },
    CORR_RAMP = {
        { 0.745, 0.071, 0.235, 1.0 },
        { 0.533, 0.114, 0.231, 1.0 },
        { 0.298, 0.122, 0.188, 1.0 },
        { 0.110, 0.145, 0.204, 1.0 },
        { 0.075, 0.282, 0.322, 1.0 },
        { 0.055, 0.455, 0.471, 1.0 },
        { 0.063, 0.725, 0.506, 1.0 },
    },
    FILTER_CHIPS = {
        { key = "ALL",   label = "ALL",   cntKey = "ALL",   tip = "Show all 35 tracked WoW AH leaders" },
        { key = "BUY",   label = "BUY",   cntKey = "BUY",   tip = "Chart Trend is BUY or STRONG BUY on the active timeframe" },
        { key = "NEUT",  label = "NEUT",  cntKey = "NEUT",  tip = "Chart Trend is NEUTRAL (mixed or sideways indicators)" },
        { key = "SELL",  label = "SELL",  cntKey = "SELL",  tip = "Chart Trend is SELL or STRONG SELL (weak chart - wait/trim; no shorting on WoW AH)" },
        { key = "EVENT", label = "EVENT", cntKey = "EVENT", tip = "Items with an upcoming WoW: Forever catalyst (Raid Launch, Weekly Reset, DMF, Winter Veil)" },
    },
    CORR_WINS = { "24H", "7D", "ALL" },
    SMA_ROW_Y = { -31, -48 },
    RRG_RADII = { 24, 34, 46, 60, 74, 88, 102 },
    SCREENER_COLS = {
        { key = "sym",         label = "TICKER / SECTOR", ratio = 0.146, align = "LEFT",   tip = "Item ticker and WoW market sector. Click row to open Deep Dive." },
        { key = "last",        label = "LAST",            ratio = 0.088, align = "RIGHT",  tip = "Current lowest AH buyout price (Ask #1) in gold." },
        { key = "chg1d",       label = "1D %",            ratio = 0.086, align = "RIGHT",  tip = "24-hour price change vs prior close." },
        { key = "relVol",      label = "REL VOL",         ratio = 0.078, align = "RIGHT",  tip = "Relative volume or Daily Demand / Listed Supply (Est. Daily Sold / Listed)." },
        { key = "rsi14",       label = "RSI(14)",         ratio = 0.138, align = "CENTER", tip = "14-period Wilder RSI (0-100): <=30 oversold dip (cyan), >=70 overheated (amber). Syncs with active 1H/1D window." },
        { key = "vsSma20",     label = "VS 7D AVG",       ratio = 0.088, align = "RIGHT",  tip = "Current Ask #1 price compared to the real 7-day AH Market Average." },
        { key = "rangePct",    label = "7D RANGE",        ratio = 0.142, align = "RIGHT",  tip = "Bar = Period Low..High | Band = 25-75% IQR | Tick = 7D Avg | Dot = Current Ask #1 (0%=low, 100%=high)." },
        { key = "craftArbPct", label = "CRAFT ROI",       ratio = 0.092, align = "RIGHT",  tip = "Live crafting/transmute profit after 5% AH cut (-- = no recipe). Green >=5%, amber 0-5% thin buffer, red negative. Cooldowns show net gold per CD (+Xg CD)." },
        { key = "signal",      label = "TECH (1H)",       ratio = 0.142, align = "CENTER", tip = "Pure Technical Rating synced to Deep Dive (1H when Correlation is 24H; 1D when 7D/ALL). Right badges: * Event, ^ Conflict, ! Guard." },
    },
    REGIME_ROWS = {
        { key = "LEADING",   short = "LEAD", colorKey = "posBright"  },
        { key = "IMPROVING", short = "IMPR", colorKey = "info"       },
        { key = "WEAKENING", short = "WEAK", colorKey = "warnBright" },
        { key = "LAGGING",   short = "LAGG", colorKey = "negBright"  },
    },
    EMPTY_TBL = {},
    CORR_KPI1_ROWS = {
        { "Low (<0.25)", "Markets move independently (easier to diversify)" },
        { "Moderate (0.25-0.50)", "Partial co-movement across sectors" },
        { "High (>0.50)", "Most markets move up/down together" },
    },
    CORR_KPI2_ROWS = {
        { "What it means", "How much of all price swings come from one realm-wide wave" },
        { "High (>50%)", "Macro events drive everything at once" },
        { "Low (<35%)", "Individual item picking matters most" },
    },
    CORR_KPI3_ROWS = {
        { "Above 4.0 / 8", "Well diversified across independent markets" },
        { "3.0 - 4.0 / 8", "Moderate diversification; watch linked pairs" },
        { "Below 3.0 / 8", "Concentrated risk; assets move in lockstep" },
    },
}

C.RRG_HELP_ROWS = {
    { "IMPROVING (Top-Left)",  "Below realm avg, gaining momentum (early watch)", C.COLORS.infoBright },
    { "LEADING (Top-Right)",   "Beating realm avg and speeding up (strongest)", C.COLORS.posBright },
    { "WEAKENING (Bot-Right)", "Still above avg, losing steam (trim / don't chase)", C.COLORS.warnBright },
    { "LAGGING (Bot-Left)",    "Below realm avg and falling (weakest)", C.COLORS.negBright },
    { "Center (100, 100)",     "Realm market avg (AZX-FOREVER). Dots -> arrow = now", C.COLORS.textSecondary },
}

C.CORR_HELP_ROWS = {
    { "+0.70 to +1.00",    "Move together: stocking both doubles your gold risk", C.COLORS.posBright },
    { "-0.20 to +0.20",    "Uncorrelated: independent profit streams", C.COLORS.textPrimary },
    { "-1.00 to -0.35",    "Opposite movers (hedge): when one dips, the other holds value", C.COLORS.negBright },
    { "INDEP. BETS (N/8)", "How many independent bets you hold (>=4.0 = well diversified)", C.COLORS.warnGold },
}

local H = {}

---------------------------------------------------------------------------------------------------
-- 1. Core Primitives, Styling & Safe Tooltip Helpers
---------------------------------------------------------------------------------------------------
function H.charts()
    return ns.GoblinFinanceCharts
end

function H.model()
    return ns.GoblinFinanceModel
end

function H.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function H.nowTime()
    if type(_G.GetTime) == "function" then
        local ok, t = pcall(_G.GetTime)
        if ok and tonumber(t) then return tonumber(t) end
    end
    return 0
end

function H.isShiftDown()
    if type(_G.IsShiftKeyDown) == "function" then
        local ok, down = pcall(_G.IsShiftKeyDown)
        return ok and down == true
    end
    return false
end

function H.unpackCol(col, fb)
    local c = type(col) == "table" and col or fb or C.COLORS.textPrimary
    return c[1] or 1, c[2] or 1, c[3] or 1, (c[4] ~= nil) and c[4] or 1
end

function H.setTexSolid(tex, col, alphaOv)
    if not tex then return end
    local r, g, b, a = H.unpackCol(col, C.COLORS.panel)
    local aa = alphaOv ~= nil and alphaOv or a
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, aa)
    elseif tex.SetTexture then
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        if tex.SetVertexColor then tex:SetVertexColor(r, g, b, aa) end
    end
end

function H.setTextColor(fs, col, alphaOv)
    if not fs or not fs.SetTextColor then return end
    local r, g, b, a = H.unpackCol(col, C.COLORS.textPrimary)
    fs:SetTextColor(r, g, b, alphaOv ~= nil and alphaOv or a)
end

function H.applyFont(fs, size, weight, flags)
    local ch = H.charts()
    if ch and type(ch.ApplyFont) == "function" then
        ch.ApplyFont(fs, size, weight, flags)
        return
    end
    if fs and fs.SetFont then
        fs:SetFont(_G.STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF", size or 9, flags or "")
    end
end

function H.assetPath(name)
    local ch = H.charts()
    if ch and type(ch.AssetPath) == "function" then
        return ch.AssetPath(name)
    end
    return "Interface\\AddOns\\MerchantMaster\\Assets\\goblin_finance\\" .. tostring(name)
end

function H.mkFS(parent, size, weight, justifyH, col, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    H.applyFont(fs, size or 9, weight or "regular")
    if fs.SetJustifyH and justifyH then fs:SetJustifyH(justifyH) end
    if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    H.setTextColor(fs, col or C.COLORS.textPrimary)
    return fs
end

function H.mkSolid(parent, col, layer, sublevel, alphaOv)
    local tx = parent:CreateTexture(nil, layer or "ARTWORK", nil, sublevel or 1)
    H.setTexSolid(tx, col, alphaOv)
    return tx
end

function H.mkBorderBox(parent, bgCol, brdCol, layer)
    local f = CreateFrame("Frame", nil, parent)
    local brd = H.mkSolid(f, brdCol or C.COLORS.border, layer or "BACKGROUND", 0)
    brd:SetAllPoints(f)
    local bg = H.mkSolid(f, bgCol or C.COLORS.inset, layer or "BACKGROUND", 1)
    bg:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f._brd = brd
    f._bg = bg
    return f
end

function H.mkPill(parent, textSize, weight, layer)
    local f = CreateFrame("Frame", nil, parent)
    local bg = f:CreateTexture(nil, layer or "ARTWORK", nil, 1)
    bg:SetAllPoints(f)
    if bg.SetTexture then bg:SetTexture(H.assetPath("pill_r4_fill.tga")) end
    local brd = f:CreateTexture(nil, layer or "ARTWORK", nil, 2)
    brd:SetAllPoints(f)
    if brd.SetTexture then brd:SetTexture(H.assetPath("pill_r4_stroke.tga")) end
    local txt = H.mkFS(f, textSize or 8, weight or "semibold", "CENTER", C.COLORS.posBright)
    txt:SetPoint("CENTER", f, "CENTER", 0, 0)
    f._bg = bg
    f._brd = brd
    f._txt = txt
    return f
end

function H.stylePill(pill, bgCol, brdCol, txtCol, label, minW)
    if not pill then return end
    local r1, g1, b1, a1 = H.unpackCol(bgCol, C.COLORS.posTagBg)
    if pill._bg.SetVertexColor then pill._bg:SetVertexColor(r1, g1, b1, a1) end
    if brdCol then
        local r2, g2, b2, a2 = H.unpackCol(brdCol, C.COLORS.posTagBrd)
        if pill._brd.SetVertexColor then pill._brd:SetVertexColor(r2, g2, b2, a2) end
        pill._brd:Show()
    else
        pill._brd:Hide()
    end
    H.setTextColor(pill._txt, txtCol or C.COLORS.posBright)
    if label ~= nil then
        local s = tostring(label)
        pill._txt:SetText(s)
        local w = max(minW or 38, floor(#s * 5.2 + 12))
        pill:SetWidth(w)
    end
end

function H.mkChipBtn(parent, textSize, weight)
    local b = CreateFrame("Button", nil, parent)
    local bg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(b)
    if bg.SetTexture then bg:SetTexture(H.assetPath("pill_r4_fill.tga")) end
    local brd = b:CreateTexture(nil, "ARTWORK", nil, 1)
    brd:SetAllPoints(b)
    if brd.SetTexture then brd:SetTexture(H.assetPath("pill_r4_stroke.tga")) end
    local txt = H.mkFS(b, textSize or 8, weight or "semibold", "CENTER", C.COLORS.textSecondary)
    txt:SetPoint("CENTER", b, "CENTER", 0, 0)
    b._bg = bg
    b._brd = brd
    b._txt = txt
    return b
end

function H.styleChipBtn(btn, active, label, fixedW)
    if not btn then return end
    local bg = active and C.COLORS.chipActBg or C.COLORS.chipIdle
    local brd = active and C.COLORS.chipActBrd or C.COLORS.border
    local tc = active and C.COLORS.textSkyLight or C.COLORS.textSecondary
    local r1, g1, b1, a1 = H.unpackCol(bg)
    local r2, g2, b2, a2 = H.unpackCol(brd)
    if btn._bg.SetVertexColor then btn._bg:SetVertexColor(r1, g1, b1, a1) end
    if btn._brd.SetVertexColor then btn._brd:SetVertexColor(r2, g2, b2, a2) end
    H.setTextColor(btn._txt, tc)
    if label ~= nil then
        local s = tostring(label)
        btn._txt:SetText(s)
        if fixedW then
            btn:SetWidth(fixedW)
        else
            btn:SetWidth(max(32, floor(#s * 5.1 + 12)))
        end
    end
end

function H.mkDotTex(parent, size, col, layer, sublevel)
    local d = parent:CreateTexture(nil, layer or "OVERLAY", nil, sublevel or 2)
    if d.SetTexture then d:SetTexture(H.assetPath("dot_node.tga")) end
    d:SetSize(size or 6, size or 6)
    if col and d.SetVertexColor then
        local r, g, b, a = H.unpackCol(col)
        d:SetVertexColor(r, g, b, a)
    end
    return d
end

function H.mkLineObj(parent, layer, sublevel)
    if type(parent.CreateLine) == "function" then
        local ln = parent:CreateLine(nil, layer or "ARTWORK", nil, sublevel or 2)
        ln._isLine = true
        ln:Hide()
        return ln
    end
    local tx = parent:CreateTexture(nil, layer or "ARTWORK", nil, sublevel or 2)
    tx._isLine = false
    tx:Hide()
    return tx
end

function H.setLine(lineObj, parent, x1, y1, x2, y2, thick, col, alphaOv)
    local ch = H.charts()
    if ch and type(ch.SetLine) == "function" then
        ch.SetLine(lineObj, parent, x1, y1, x2, y2, thick, col, alphaOv)
    end
end

function H.mkPanel(parent, accentCol, title, subtitle)
    local ch = H.charts()
    local card = ch.CreateCard(parent, {
        bgColor = C.COLORS.panel,
        borderColor = C.COLORS.border,
        cornerSize = 4,
    })
    local hdr = CreateFrame("Frame", nil, card)
    hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
    hdr:SetHeight(28)
    local hdrBg = H.mkSolid(hdr, C.COLORS.panelHdr, "BACKGROUND", 1)
    hdrBg:SetAllPoints(hdr)
    local hdrSep = H.mkSolid(hdr, C.COLORS.border, "ARTWORK", 1)
    hdrSep:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
    hdrSep:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    hdrSep:SetHeight(1)
    local acc = H.mkSolid(hdr, accentCol or C.COLORS.pos, "ARTWORK", 2)
    acc:SetPoint("LEFT", hdr, "LEFT", 9, 0)
    acc:SetSize(3, 12)
    local ttl = H.mkFS(hdr, 9.5, "bold", "LEFT", C.COLORS.textPrimary)
    ttl:SetPoint("LEFT", acc, "RIGHT", 6, 0)
    ttl:SetText(title or "")
    local sub = H.mkFS(hdr, 8.5, "regular", "LEFT", C.COLORS.textMuted)
    sub:SetPoint("LEFT", ttl, "RIGHT", 7, 0)
    sub:SetText(subtitle or "")

    local body = CreateFrame("Frame", nil, card)
    body:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -29)
    body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1)

    card._hdr = hdr
    card._titleFs = ttl
    card._subFs = sub
    card._body = body
    return card
end

function H.mkLegendRamp(parent, rampCols, leftText, rightText, leftCol, rightCol, swWOverride)
    local f = CreateFrame("Frame", nil, parent)
    local swW, swH, swGap = swWOverride or 9, 7, 1
    local n = #rampCols
    local leftFs = H.mkFS(f, 8, "semibold", "RIGHT", leftCol or C.COLORS.textSecondary)
    leftFs:SetPoint("LEFT", f, "LEFT", 0, 0)
    leftFs:SetWidth(28)
    leftFs:SetText(leftText or "")

    local x = 31
    for i = 1, n do
        local sw = H.mkSolid(f, rampCols[i], "ARTWORK", 2)
        sw:SetPoint("LEFT", f, "LEFT", x, 0)
        sw:SetSize(swW, swH)
        x = x + swW + swGap
    end

    local rightFs = H.mkFS(f, 8, "semibold", "LEFT", rightCol or C.COLORS.textSecondary)
    rightFs:SetPoint("LEFT", f, "LEFT", x + 2, 0)
    rightFs:SetWidth(28)
    rightFs:SetText(rightText or "")

    f:SetSize(x + 30, 14)
    return f
end

function H.fmtSigned(v, dec, suffix)
    local n = tonumber(v) or 0
    local d = dec ~= nil and dec or 2
    local sfx = suffix ~= nil and suffix or "%"
    local sign = n > 0.0005 and "+" or ""
    return sign .. format("%." .. tostring(d) .. "f", n) .. sfx
end

function H.fmtGold(v)
    local n = tonumber(v) or 0
    return format("%.2fg", n)
end

function H.fmtComma(v)
    local n = floor(abs(tonumber(v) or 0) + 0.5)
    local s = tostring(n)
    local out = s
    while true do
        local nextOut, k = out:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        out = nextOut
        if k == 0 then break end
    end
    return ((tonumber(v) or 0) < 0 and "-" or "") .. out
end

function H.normCorrWin(k)
    local s = tostring(k or "24H"):upper()
    if s == "24H" or s == "24" or s == "1D" then return "24H"
    elseif s == "7D" or s == "7" or s == "14D" or s == "14" then return "7D"
    elseif s == "ALL" or s == "30D" or s == "30" or s == "60D" or s == "60" then return "ALL" end
    return "24H"
end

function H.fmtTurnover(v)
    local n = tonumber(v) or 0
    if n >= 1000000 then return format("%.2fM", n / 1000000.0) end
    if n >= 1000 then return format("%.1fk", n / 1000.0) end
    return format("%.0f", n)
end

function H.fmtTickerList(arr, narrow)
    if type(arr) ~= "table" or #arr == 0 then return "NONE" end
    local n = #arr
    if n == 1 then return tostring(arr[1].sym or "") end
    if n == 2 then return format("%s, %s", arr[1].sym or "", arr[2].sym or "") end
    if n == 3 then
        if narrow then
            return format("%s, %s (+1)", arr[1].sym or "", arr[2].sym or "")
        end
        return format("%s, %s, %s", arr[1].sym or "", arr[2].sym or "", arr[3].sym or "")
    end
    if narrow then
        return format("%s, %s (+%d)", arr[1].sym or "", arr[2].sym or "", n - 2)
    end
    return format("%s, %s (+%d ldr)", arr[1].sym or "", arr[2].sym or "", n - 2)
end

function H.fmtShortPair(list)
    if type(list) ~= "table" or #list == 0 then return "-" end
    local n = #list
    if n == 1 then return tostring(list[1] or "") end
    if n == 2 then return format("%s, %s", list[1] or "", list[2] or "") end
    return format("%s, %s +%d", list[1] or "", list[2] or "", n - 2)
end

function H.medianInPlace(buf, count)
    if count <= 0 then return nil end
    if count == 1 then return buf[1] end
    for i = count + 1, #buf do buf[i] = nil end
    tsort(buf)
    local mid = floor(count * 0.5)
    if (count % 2) == 1 then
        return buf[mid + 1]
    end
    return (buf[mid] + buf[mid + 1]) * 0.5
end

function H.isCooldownRow(d)
    return type(d) == "table" and ((d.craftIsCooldown == true) or (d.isCooldown == true))
end

function H.fmtCraftCell(d)
    local isCd = H.isCooldownRow(d)
    local arb = type(d) == "table" and tonumber(d.craftArbPct) or nil
    local netG = type(d) == "table" and tonumber(d.craftNetGold or d.craftNetProfitG) or nil
    if arb ~= nil and arb ~= arb then arb = nil end
    if netG ~= nil and netG ~= netG then netG = nil end
    if isCd and netG ~= nil then
        local col = (arb ~= nil)
            and (arb >= 5.0 and C.COLORS.posBright or (arb > 0 and C.COLORS.warnBright or C.COLORS.negBright))
            or (netG > 0 and C.COLORS.posBright or C.COLORS.negBright)
        return H.fmtSigned(netG, 1, "g CD"), col
    end
    if arb == nil then
        return "--", C.COLORS.textMuted
    end
    local col = arb >= 5.0 and C.COLORS.posBright or (arb > 0 and C.COLORS.warnBright or C.COLORS.negBright)
    if isCd then
        if abs(arb) > 999 then
            return (arb >= 0 and ">999% CD" or "<-999% CD"), col
        end
        return H.fmtSigned(arb, 0, "%") .. " CD", col
    elseif abs(arb) > 999 then
        return (arb >= 0 and ">999%" or "<-999%"), col
    end
    return H.fmtSigned(arb, 1, "%"), col
end

function H.fmtCraftTip(d)
    local arb = type(d) == "table" and tonumber(d.craftArbPct) or nil
    if arb == nil or arb ~= arb then
        return "-- (No live craft recipe)", C.COLORS.textMuted
    end
    local col = arb >= 5.0 and C.COLORS.posBright or (arb > 0 and C.COLORS.warnBright or C.COLORS.negBright)
    local isCd = H.isCooldownRow(d)
    local pctStr = H.fmtSigned(arb, 1, "%")
    if isCd then
        local cdH = tonumber(d.craftCooldownHrs or d.craftCdHours)
        local netG = tonumber(d.craftNetGold or d.craftNetProfitG)
        local cdTag = (cdH and cdH > 0) and format("%dh CD", floor(cdH + 0.5)) or "CD"
        if netG ~= nil and netG == netG then
            return format("%s (%s | %s net)", pctStr, cdTag, H.fmtSigned(netG, 1, "g")), col
        end
        return format("%s (%s)", pctStr, cdTag), col
    end
    return pctStr, col
end

function H.tipSet(buf, idx, k, v, col)
    local r = buf[idx]
    r[1], r[2], r[3] = k, v, col
    return idx
end

function H.activeTechTf(view)
    local wk = view and (view.corrWindow or view.corrWinKey) or "24H"
    return (wk == "24H") and "1H" or "1D"
end

function H.rowTechObj(d, tfKey)
    if type(d) ~= "table" then return nil end
    local t = (tfKey == "1H") and (d.tech1H or d.techRating) or (d.tech1D or d.techRating)
    if type(t) == "table" then return t end
    return nil
end

function H.rowTechLabel(d, tfKey)
    local t = H.rowTechObj(d, tfKey)
    if t then
        local v = t.verdict or t.label or t.rating
        if type(v) == "string" and v ~= "" then return v:upper() end
    elseif type(d) == "table" then
        local raw = (tfKey == "1H") and d.tech1H or d.tech1D
        if type(raw) == "string" and raw ~= "" then return raw:upper() end
        local sig = tostring(d.signal or "NEUTRAL"):upper()
        if sig == "STRONG BUY" or sig == "BUY" or sig == "NEUTRAL" or sig == "SELL" or sig == "STRONG SELL" then
            return sig
        elseif sig == "MOMENTUM BUY" then return "BUY"
        elseif sig == "EXTENDED" then return "SELL"
        end
    end
    return "NEUTRAL"
end

function H.rowTechBucket(verdict)
    if verdict == "STRONG BUY" or verdict == "BUY" then return "BUY" end
    if verdict == "STRONG SELL" or verdict == "SELL" then return "SELL" end
    return "NEUT"
end

function H.rowTechRank(d, tfKey)
    local t = H.rowTechObj(d, tfKey)
    if t and tonumber(t.score) then return tonumber(t.score) end
    local v = H.rowTechLabel(d, tfKey)
    if v == "STRONG BUY" then return 1.0
    elseif v == "BUY" then return 0.5
    elseif v == "SELL" then return -0.5
    elseif v == "STRONG SELL" then return -1.0 end
    return 0.0
end

function H.rowHasEvent(d)
    local vc = type(d) == "table" and d.verdictCtx
    return type(vc) == "table" and type(vc.catalystBias) == "string" and vc.catalystBias ~= "" and vc.catalystBias ~= "NONE"
end

function H.rowCtxBadge(d)
    local vc = type(d) == "table" and d.verdictCtx
    if type(vc) ~= "table" then return nil, nil end
    local hasConflict = vc.conflictsWithTech == true
    local eg = vc.economicGuard or vc.econGuard
    local hasGuard = (type(eg) == "table" and type(eg.primary) == "string" and eg.primary ~= "" and eg.primary ~= "NONE")
        or (type(eg) == "string" and eg ~= "" and eg ~= "NONE")
    local hasCat = type(vc.catalystBias) == "string" and vc.catalystBias ~= "" and vc.catalystBias ~= "NONE"
    if hasConflict and hasGuard then return "^!", C.COLORS.warnLight end
    if hasConflict then return "^", C.COLORS.warnLight end
    if hasGuard then return "!", C.COLORS.warnGold end
    if hasCat then return "*", C.COLORS.info end
    return nil, nil
end

function H.scrSortCmp(a, b)
    local sk = H._sortKey or "chg1d"
    local sd = H._sortDir or -1
    if sk == "signal" then
        local va = H.rowTechRank(a, H._sortTf or "1H")
        local vb = H.rowTechRank(b, H._sortTf or "1H")
        if va ~= va then va = 0 end
        if vb ~= vb then vb = 0 end
        if va == vb then return (a.sym or "") < (b.sym or "") end
        if sd == 1 then return va < vb else return va > vb end
    elseif sk == "craftArbPct" then
        local va, vb = tonumber(a.craftArbPct), tonumber(b.craftArbPct)
        if va ~= va then va = nil end
        if vb ~= vb then vb = nil end
        if va == nil and vb == nil then return (a.sym or "") < (b.sym or "") end
        if va == nil then return false end
        if vb == nil then return true end
        if va == vb then return (a.sym or "") < (b.sym or "") end
        if sd == 1 then return va < vb else return va > vb end
    elseif sk == "relVol" then
        local va = (H._sortTurnStk and a.sellThrough ~= nil) and tonumber(a.sellThrough) or tonumber(a.relVol) or 0
        local vb = (H._sortTurnStk and b.sellThrough ~= nil) and tonumber(b.sellThrough) or tonumber(b.relVol) or 0
        if va ~= va then va = 0 end
        if vb ~= vb then vb = 0 end
        if va == vb then return (a.sym or "") < (b.sym or "") end
        if sd == 1 then return va < vb else return va > vb end
    elseif sk == "vsSma20" then
        local va = tonumber((a.vsMarketPct ~= nil) and a.vsMarketPct or a.vsSma20) or 0
        local vb = tonumber((b.vsMarketPct ~= nil) and b.vsMarketPct or b.vsSma20) or 0
        if va ~= va then va = 0 end
        if vb ~= vb then vb = 0 end
        if va == vb then return (a.sym or "") < (b.sym or "") end
        if sd == 1 then return va < vb else return va > vb end
    end
    local va, vb = a[sk], b[sk]
    if type(va) == "string" or type(vb) == "string" then
        va, vb = tostring(va or ""), tostring(vb or "")
        if va == vb then return (a.sym or "") < (b.sym or "") end
        if sd == 1 then return va < vb else return va > vb end
    end
    va, vb = tonumber(va) or 0, tonumber(vb) or 0
    if va ~= va then va = 0 end
    if vb ~= vb then vb = 0 end
    if va == vb then return (a.sym or "") < (b.sym or "") end
    if sd == 1 then return va < vb else return va > vb end
end

function H.showTooltip(owner, title, rightText, rightCol, rows, footer, nRows)
    local tt = _G.GameTooltip
    if not tt or type(tt.SetOwner) ~= "function" then return end
    H._tipOwner = owner
    pcall(tt.SetOwner, tt, owner, "ANCHOR_RIGHT")
    pcall(tt.ClearLines, tt)
    local rc = rightCol or C.COLORS.textPrimary
    if rightText and type(tt.AddDoubleLine) == "function" then
        pcall(tt.AddDoubleLine, tt, tostring(title or ""), tostring(rightText), 0.94, 0.96, 0.98, rc[1] or 1, rc[2] or 1, rc[3] or 1)
    elseif type(tt.AddLine) == "function" then
        pcall(tt.AddLine, tt, tostring(title or ""), 0.94, 0.96, 0.98)
    end
    local lim = nRows or (type(rows) == "table" and #rows or 0)
    if type(rows) == "table" and lim > 0 and type(tt.AddDoubleLine) == "function" then
        for i = 1, lim do
            local r = rows[i]
            local vc = r[3] or C.COLORS.textPrimary
            pcall(tt.AddDoubleLine, tt, tostring(r[1] or ""), tostring(r[2] or ""), 0.58, 0.65, 0.75, vc[1] or 1, vc[2] or 1, vc[3] or 1)
        end
    end
    if footer and footer ~= "" and type(tt.AddLine) == "function" then
        pcall(tt.AddLine, tt, " ", 0.5, 0.5, 0.5)
        pcall(tt.AddLine, tt, tostring(footer), 0.55, 0.64, 0.74, true)
    end
    if type(tt.Show) == "function" then pcall(tt.Show, tt) end
end

function H.hideTooltip()
    H._tipOwner = nil
    local tt = _G.GameTooltip
    if tt and type(tt.Hide) == "function" then
        pcall(tt.Hide, tt)
    end
end

function H.hideOwnedTooltip()
    local owned = H._tipOwner
    if not owned then return end
    H._tipOwner = nil
    local tt = _G.GameTooltip
    if not tt or type(tt.Hide) ~= "function" then return end
    if type(tt.GetOwner) == "function" then
        local ok, cur = pcall(tt.GetOwner, tt)
        if ok and cur ~= nil and cur ~= owned then
            return
        end
    end
    pcall(tt.Hide, tt)
end

function H.cleanupOnHide(view)
    if not view then return end
    H.hideOwnedTooltip()
    view._hoveredTicker = nil
    if type(view.scrRows) == "table" then
        for i = 1, #view.scrRows do
            local r = view.scrRows[i]
            if r and r._hover then r._hover:Hide() end
        end
    end
end

function H.onRootHide(frame)
    H.cleanupOnHide(frame and frame._view)
end

function H.openDeepDive(view, symOrID, tfKey)
    if not view or not symOrID then return end
    local cb = view.opts and view.opts.onOpenDeepDive
    if type(cb) == "function" then
        pcall(cb, symOrID, "view2", tfKey or H.activeTechTf(view))
    end
end

function H.toggleSectorFilter(view, secName)
    if not view or not secName then return end
    if view.activeSector == secName then
        view.activeSector = nil
    else
        view.activeSector = secName
    end
    view.screenerOffset = 0
    view:Render()
end

function H.setHoveredTicker(view, sym)
    if not view or view._hoveredTicker == sym then return end
    view._hoveredTicker = sym
    if view._snap then
        H.renderScreener(view, view._snap)
    end
end

---------------------------------------------------------------------------------------------------
-- 2. Construction: Top Market Breadth & Internals Ribbon (5 Institutional Cards)
---------------------------------------------------------------------------------------------------
function H.card1OnEnter(btn)
    local view = btn._view
    local snap = view and view._snap
    local b = snap and snap.breadth
    if not b then return end
    local advN = b.advCount or b.adv or 0
    local decN = b.decCount or b.dec or 0
    local fltN = b.flatCount or b.unch or 0
    local tot = b.totalTracked or b.totalCount or (advN + decN + fltN)
    local ratio = b.adRatio or (advN / max(1, decN))
    local buf = view._tipRows
    H.tipSet(buf, 1, "Advancing Items", format("%s (%.1f%%)", H.fmtComma(advN), b.advPct or 0), C.COLORS.posBright)
    H.tipSet(buf, 2, "Flat / Unchanged", format("%s (%.1f%%)", H.fmtComma(fltN), b.flatPct or b.unchPct or 0), C.COLORS.slateLight)
    H.tipSet(buf, 3, "Declining Items", format("%s (%.1f%%)", H.fmtComma(decN), b.decPct or 0), C.COLORS.negBright)
    H.tipSet(buf, 4, "Gold Vol (Up / Flat / Dn)", format("%.1f%% / %.1f%% / %.1f%%", b.upVolPct or 0, b.flatVolPct or 0, b.downVolPct or 0), nil)
    H.tipSet(buf, 5, "Tracked Coverage", H.fmtComma(tot) .. " realm items", nil)
    H.showTooltip(btn, "Whole-Realm Advancers / Decliners", format("A/D %.2fx", ratio), ratio >= 1 and C.COLORS.posBright or C.COLORS.negBright, buf, "Top bar = item count; bottom bar = gold volume. Measures how broadly AH prices are rising or falling across the realm.", 5)
end

function H.buildCard1AD(parent, view)
    local ch = H.charts()
    local c = ch.CreateCard(parent, { bgColor = C.COLORS.panel, borderColor = C.COLORS.border, cornerSize = 4 })
    c._title = H.mkFS(c, 8.5, "bold", "LEFT", C.COLORS.textSecondary)
    c._title:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -8)
    c._title:SetText("ADVANCERS / DECLINERS")
    c._tag = H.mkPill(c, 8, "bold")
    c._tag:SetPoint("TOPRIGHT", c, "TOPRIGHT", -9, -6)
    c._tag:SetHeight(16)

    c._big = H.mkFS(c, 15, "bold", "LEFT", C.COLORS.textBright)
    c._big:SetPoint("LEFT", c, "TOPLEFT", 10, -35)
    c._flat = H.mkFS(c, 8.5, "regular", "LEFT", C.COLORS.textMuted)
    c._flat:SetPoint("BOTTOMLEFT", c._big, "BOTTOMRIGHT", 5, 1)
    c._advPct = H.mkFS(c, 9.5, "bold", "RIGHT", C.COLORS.posBright)
    c._advPct:SetPoint("RIGHT", c, "TOPRIGHT", -10, -36)

    c._barWrap = CreateFrame("Frame", nil, c)
    c._barBg = H.mkSolid(c._barWrap, C.COLORS.track, "BACKGROUND", 1)
    c._barBg:SetAllPoints(c._barWrap)
    c._barAdv = H.mkSolid(c._barWrap, C.COLORS.pos, "ARTWORK", 1)
    c._barFlat = H.mkSolid(c._barWrap, C.COLORS.flatBar, "ARTWORK", 1)
    c._barDec = H.mkSolid(c._barWrap, C.COLORS.neg, "ARTWORK", 1)
    c._barVAdv = H.mkSolid(c._barWrap, C.COLORS.pos, "ARTWORK", 1, 0.82)
    c._barVFlat = H.mkSolid(c._barWrap, C.COLORS.flatBar, "ARTWORK", 1, 0.82)
    c._barVDec = H.mkSolid(c._barWrap, C.COLORS.neg, "ARTWORK", 1, 0.82)
    c._barDiv = H.mkSolid(c._barWrap, C.COLORS.panel, "OVERLAY", 1)
    c._barDiv:SetPoint("LEFT", c._barWrap, "LEFT", 0, 0)
    c._barDiv:SetPoint("RIGHT", c._barWrap, "RIGHT", 0, 0)
    c._barDiv:SetHeight(1)

    -- Footer aligned Left -> Center -> Right under stacked Count (top) / Gold Vol (bottom) bars
    c._subL = H.mkFS(c, 8, "regular", "LEFT", C.COLORS.textSecondary)
    c._subLVal = H.mkFS(c, 8, "bold", "LEFT", C.COLORS.posBright)
    c._subC = H.mkFS(c, 8, "regular", "RIGHT", C.COLORS.textSecondary)
    c._subCVal = H.mkFS(c, 8, "bold", "LEFT", C.COLORS.slateLight)
    c._subRVal = H.mkFS(c, 8, "bold", "RIGHT", C.COLORS.negBright)
    c._subR = H.mkFS(c, 8, "regular", "RIGHT", C.COLORS.textSecondary)
    c._subL:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, 7)
    c._subL:SetText("Gold Up")
    c._subLVal:SetPoint("LEFT", c._subL, "RIGHT", 3, 0)
    c._subC:SetPoint("BOTTOMRIGHT", c, "BOTTOM", 2, 7)
    c._subC:SetText("Flt")
    c._subCVal:SetPoint("LEFT", c._subC, "RIGHT", 3, 0)
    c._subRVal:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -10, 7)
    c._subR:SetPoint("RIGHT", c._subRVal, "LEFT", -3, 0)
    c._subR:SetText("Dn")

    local hit = CreateFrame("Button", nil, c)
    hit:SetAllPoints(c)
    hit._view = view
    hit:SetScript("OnEnter", H.card1OnEnter)
    hit:SetScript("OnLeave", H.hideTooltip)
    c._hit = hit
    return c
end

function H.card2OnEnter(btn)
    local view = btn._view
    local snap = view and view._snap
    local b = snap and snap.breadth
    if not b then return end
    local winD = b.windowDays or 7
    local hiCnt = b.newHighCount or b.highs30d or 0
    local loCnt = b.newLowCount or b.lows30d or 0
    local net = (b.netBreakouts ~= nil) and b.netBreakouts or (hiCnt - loCnt)
    local leaderN = (snap.meta and snap.meta.leaderCount) or 35
    local buf = view._tipRows
    H.tipSet(buf, 1, format("New %dD Highs", winD), H.fmtComma(hiCnt) .. " items", C.COLORS.posBright)
    H.tipSet(buf, 2, format("New %dD Lows", winD), H.fmtComma(loCnt) .. " items", C.COLORS.negBright)
    H.tipSet(buf, 3, format("Flagship Breakout Leaders (of %d)", leaderN), H.fmtTickerList(b.newHighs, false), C.COLORS.posBright)
    H.tipSet(buf, 4, format("Flagship Breakdown Leaders (of %d)", leaderN), H.fmtTickerList(b.newLows, false), C.COLORS.negBright)
    H.showTooltip(btn, format("New %dD Highs / Lows", winD), format("NET %s%s", net >= 0 and "+" or "", H.fmtComma(net)), net >= 0 and C.COLORS.posBright or C.COLORS.negBright, buf, "Top counts track whole-realm highs/lows; bottom tickers list flagship breakout leaders.", 4)
end

function H.buildCard2HL(parent, view)
    local ch = H.charts()
    local c = ch.CreateCard(parent, { bgColor = C.COLORS.panel, borderColor = C.COLORS.border, cornerSize = 4 })
    c._title = H.mkFS(c, 8.5, "bold", "LEFT", C.COLORS.textSecondary)
    c._title:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -8)
    c._title:SetText("NEW 7D HIGHS / LOWS")
    c._tag = H.mkPill(c, 8, "bold")
    c._tag:SetPoint("TOPRIGHT", c, "TOPRIGHT", -9, -6)
    c._tag:SetHeight(16)

    c._hiNum = H.mkFS(c, 15, "bold", "LEFT", C.COLORS.posBright)
    c._hiNum:SetPoint("LEFT", c, "TOPLEFT", 10, -35)
    c._hiLbl = H.mkFS(c, 8.5, "semibold", "LEFT", C.COLORS.textSecondary)
    c._hiLbl:SetPoint("BOTTOMLEFT", c._hiNum, "BOTTOMRIGHT", 3, 2)
    c._hiLbl:SetText("HI")
    c._colon = H.mkFS(c, 11, "semibold", "LEFT", C.COLORS.textMuted)
    c._colon:SetPoint("BOTTOMLEFT", c._hiLbl, "BOTTOMRIGHT", 5, 0)
    c._colon:SetText(":")
    c._loNum = H.mkFS(c, 15, "bold", "LEFT", C.COLORS.negBright)
    c._loNum:SetPoint("LEFT", c._colon, "RIGHT", 5, 1)
    c._loLbl = H.mkFS(c, 8.5, "semibold", "LEFT", C.COLORS.textSecondary)
    c._loLbl:SetPoint("BOTTOMLEFT", c._loNum, "BOTTOMRIGHT", 3, 2)
    c._loLbl:SetText("LO")
    c._subRight = H.mkFS(c, 8.5, "regular", "RIGHT", C.COLORS.textMuted)
    c._subRight:SetPoint("RIGHT", c, "TOPRIGHT", -10, -36)

    c._barWrap = CreateFrame("Frame", nil, c)
    c._barBg = H.mkSolid(c._barWrap, C.COLORS.track, "BACKGROUND", 1)
    c._barBg:SetAllPoints(c._barWrap)
    c._barHi = H.mkSolid(c._barWrap, C.COLORS.pos, "ARTWORK", 1)
    c._barLo = H.mkSolid(c._barWrap, C.COLORS.neg, "ARTWORK", 1)

    c._subL = H.mkFS(c, 8, "semibold", "LEFT", C.COLORS.posBright)
    c._subR = H.mkFS(c, 8, "semibold", "RIGHT", C.COLORS.negBright)
    c._subL:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, 7)
    c._subR:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -10, 7)

    local hit = CreateFrame("Button", nil, c)
    hit:SetAllPoints(c)
    hit._view = view
    hit:SetScript("OnEnter", H.card2OnEnter)
    hit:SetScript("OnLeave", H.hideTooltip)
    c._hit = hit
    return c
end

function H.card3OnEnter(btn)
    local view = btn._view
    local snap = view and view._snap
    local b = snap and snap.breadth
    if not b then return end
    local st = b.maTrendStatus or "MIXED"
    local stCol = st == "BULLISH" and C.COLORS.posBright or (st == "BEARISH" and C.COLORS.negBright or C.COLORS.warnBright)
    local isLiveRealm = ((b.totalTracked or b.totalCount or 0) >= 40)
    local buf = view._tipRows
    H.tipSet(buf, 1, b.maLabel1 or "> 7D Market Avg", format("%.1f%% (%s items)", b.pctAboveSma20 or 0, H.fmtComma(b.aboveSma20 or 0)), C.COLORS.textSkyLight)
    H.tipSet(buf, 2, b.maLabel2 or "> 30D Hist Avg", format("%.1f%% (%s items)", b.pctAboveSma50 or 0, H.fmtComma(b.aboveSma50 or 0)), C.COLORS.textMint)
    if isLiveRealm then
        H.tipSet(buf, 3, "Ask-Only Thresholds (> 7D Avg)", ">45% Bullish | <32% Bearish", C.COLORS.textSecondary)
    else
        H.tipSet(buf, 3, "Anchored Thresholds (7D & 30D)", ">50% Both Bullish | <50% Bearish", C.COLORS.textSecondary)
    end
    H.showTooltip(btn, "Market Breadth vs Averages", st, stCol, buf, "Status keys off > 7D MKT AVG. Share of realm items with Ask #1 above their 7-day average and 30-day history.", 3)
end

function H.buildCard3SMA(parent, view)
    local ch = H.charts()
    local c = ch.CreateCard(parent, { bgColor = C.COLORS.panel, borderColor = C.COLORS.border, cornerSize = 4 })
    c._title = H.mkFS(c, 8.5, "bold", "LEFT", C.COLORS.textSecondary)
    c._title:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -8)
    c._title:SetText("% ABOVE MARKET AVGS")
    c._tag = H.mkPill(c, 8, "bold")
    c._tag:SetPoint("TOPRIGHT", c, "TOPRIGHT", -9, -6)
    c._tag:SetHeight(16)
    H.stylePill(c._tag, C.COLORS.warnTagBg, C.COLORS.warnTagBrd, C.COLORS.warnBright, "MIXED", 54)

    c._rows = {}
    local rowSpecs = {
        { lbl = "> 7D AVG",  col = C.COLORS.info, txtCol = C.COLORS.textSkyLight },
        { lbl = "> 30D HIST", col = C.COLORS.pos,  txtCol = C.COLORS.textMint     },
    }
    for i = 1, 2 do
        local sp = rowSpecs[i]
        local rf = CreateFrame("Frame", nil, c)
        local lbl = H.mkFS(rf, 7.8, "bold", "LEFT", C.COLORS.textSecondary)
        lbl:SetPoint("LEFT", rf, "LEFT", 0, 0)
        lbl:SetWidth(58)
        lbl:SetText(sp.lbl)
        local trk = CreateFrame("Frame", nil, rf)
        local trkBg = H.mkSolid(trk, C.COLORS.track, "BACKGROUND", 1)
        trkBg:SetAllPoints(trk)
        local fill = H.mkSolid(trk, sp.col, "ARTWORK", 1)
        fill:SetPoint("TOPLEFT", trk, "TOPLEFT", 0, 0)
        fill:SetPoint("BOTTOMLEFT", trk, "BOTTOMLEFT", 0, 0)
        local mid = H.mkSolid(trk, C.COLORS.textBright, "OVERLAY", 1, 0.38)
        mid:SetWidth(1)
        local cnt = H.mkFS(rf, 7.8, "semibold", "RIGHT", C.COLORS.textSecondary)
        cnt:SetPoint("RIGHT", rf, "RIGHT", 0, 0)
        cnt:SetWidth(34)
        local val = H.mkFS(rf, 8.2, "bold", "RIGHT", sp.txtCol)
        val:SetPoint("RIGHT", cnt, "LEFT", -2, 0)
        val:SetWidth(34)
        c._rows[i] = { frame = rf, lbl = lbl, track = trk, fill = fill, mid = mid, val = val, cnt = cnt }
    end

    c._subL = H.mkFS(c, 8, "regular", "LEFT", C.COLORS.textMuted)
    c._subL:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, 7)
    c._subL:SetText("Bull > 45% | Bear < 32%")
    c._subR = H.mkFS(c, 7.8, "semibold", "RIGHT", C.COLORS.textMuted)
    c._subR:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -10, 7)
    c._subR:SetText("Ask #1 > Avg")

    local hit = CreateFrame("Button", nil, c)
    hit:SetAllPoints(c)
    hit._view = view
    hit:SetScript("OnEnter", H.card3OnEnter)
    hit:SetScript("OnLeave", H.hideTooltip)
    c._hit = hit
    return c
end

function H.card4OnEnter(btn)
    local view = btn._view
    local snap = view and view._snap
    local fg = snap and snap.breadth and snap.breadth.fearGreed
    if not fg then return end
    local sc = fg.score or 50
    local fgTxt = sc >= 58 and C.COLORS.posBright or (sc < 42 and C.COLORS.negBright or C.COLORS.infoBright)
    local fac = fg.factors or C.EMPTY_TBL
    local buf = view._tipRows
    if fac.moodScore ~= nil or fac.demandScore ~= nil then
        H.tipSet(buf, 1, "Macro Mood (35%)", format("%.1f / 100", fac.moodScore or 50), nil)
        H.tipSet(buf, 2, "Whole-Realm Adv (30%)", format("%.1f%%", fac.advPct or 0), nil)
        H.tipSet(buf, 3, "AH Demand (15%)", format("%.1f / 100", fac.demandScore or 50), nil)
        H.tipSet(buf, 4, "Inv. AH-VIX (20%)", format("%.1f / 100", fac.vixScore or 50), nil)
    else
        H.tipSet(buf, 1, "Advancers Breadth", format("%.1f%%", fac.advPct or 0), nil)
        H.tipSet(buf, 2, "> 7D Market Avg", format("%.1f%%", fac.pctSma20 or 0), nil)
        H.tipSet(buf, 3, "Mean RSI(14)", format("%.1f", fac.avgRsi or 0), nil)
        H.tipSet(buf, 4, "Inv. AH-VIX Score", format("%.1f", fac.vixScore or 0), nil)
    end
    H.showTooltip(btn, "AH Sentiment (Macro + VIX)", format("%d / 100", sc), fgTxt, buf, "Combines real realm macro mood, breadth, demand & realized AH-VIX.", 4)
end

function H.buildCard4FG(parent, view)
    local ch = H.charts()
    local c = ch.CreateCard(parent, { bgColor = C.COLORS.panel, borderColor = C.COLORS.border, cornerSize = 4 })
    c._title = H.mkFS(c, 8.5, "bold", "LEFT", C.COLORS.textSecondary)
    c._title:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -8)
    c._title:SetText("AH SENTIMENT")
    c._tag = H.mkPill(c, 8, "bold")
    c._tag:SetPoint("TOPRIGHT", c, "TOPRIGHT", -9, -6)
    c._tag:SetHeight(16)

    c._gauge = ch.CreateGauge(c, "fear_greed", { labelSize = 8 })
    c._minLbl = H.mkFS(c._gauge, 7.5, "regular", "CENTER", C.COLORS.textMuted)
    c._minLbl:SetText("0")
    c._maxLbl = H.mkFS(c._gauge, 7.5, "regular", "CENTER", C.COLORS.textMuted)
    c._maxLbl:SetText("100")

    c._score = H.mkFS(c, 15, "bold", "LEFT", C.COLORS.textBright)
    c._denom = H.mkFS(c, 8.5, "regular", "LEFT", C.COLORS.textMuted)
    c._denom:SetPoint("LEFT", c._score, "RIGHT", 3, -2)
    c._denom:SetText("/ 100")
    c._vixLine = H.mkFS(c, 8, "semibold", "LEFT", C.COLORS.textSecondary)
    c._regLine = H.mkFS(c, 7.8, "semibold", "LEFT", C.COLORS.textMuted)

    local hit = CreateFrame("Button", nil, c)
    hit:SetAllPoints(c)
    hit._view = view
    hit:SetScript("OnEnter", H.card4OnEnter)
    hit:SetScript("OnLeave", H.hideTooltip)
    c._hit = hit
    return c
end

function H.card5OnEnter(btn)
    local view = btn._view
    local snap = view and view._snap
    local b = snap and snap.breadth
    local tv = b and b.turnover
    if not tv then return end
    local dCol = (tv.delta7dPct or 0) >= 0 and C.COLORS.posBright or C.COLORS.negBright
    local diffG = tv.diff7dGold or 0
    local listedN = tv.listedUnits or tv.totalLots24h or 0
    local trackedN = (snap.meta and snap.meta.realmItemsTracked) or (b and b.totalTracked) or 0
    local buf = view._tipRows
    H.tipSet(buf, 1, "Est. 24h Turnover", H.fmtComma(tv.total24h) .. " g", nil)
    H.tipSet(buf, 2, "7D Daily Avg", H.fmtComma(tv.avg7d) .. " g", nil)
    H.tipSet(buf, 3, "Delta vs 7D Avg", (diffG >= 0 and "+" or "") .. H.fmtComma(diffG) .. " g", dCol)
    H.tipSet(buf, 4, "Current AH Supply (units listed)", H.fmtComma(listedN) .. " listed", nil)
    local nR = 4
    if trackedN > 0 then
        nR = H.tipSet(buf, 5, "Realm Coverage", H.fmtComma(trackedN) .. " realm items", nil)
    end
    H.showTooltip(btn, "24h Gold Turnover Breakdown", H.fmtSigned(tv.delta7dPct, 1, "%"), dCol, buf, nil, nR)
end

function H.buildCard5Turn(parent, view)
    local ch = H.charts()
    local c = ch.CreateCard(parent, { bgColor = C.COLORS.panel, borderColor = C.COLORS.border, cornerSize = 4 })
    c._title = H.mkFS(c, 8.5, "bold", "LEFT", C.COLORS.textSecondary)
    c._title:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -8)
    c._title:SetText("24H TOTAL TURNOVER")
    c._tag = H.mkPill(c, 8, "bold")
    c._tag:SetPoint("TOPRIGHT", c, "TOPRIGHT", -9, -6)
    c._tag:SetHeight(16)

    c._big = H.mkFS(c, 15, "bold", "LEFT", C.COLORS.textBright)
    c._big:SetPoint("LEFT", c, "TOPLEFT", 10, -35)
    c._bigUnit = H.mkFS(c, 9.5, "bold", "LEFT", C.COLORS.warnBright)
    c._bigUnit:SetPoint("BOTTOMLEFT", c._big, "BOTTOMRIGHT", 3, 2)
    c._bigUnit:SetText("g")
    c._sub1 = H.mkFS(c, 8, "semibold", "LEFT", C.COLORS.textSecondary)
    c._sub1:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, 18)
    c._sub2 = H.mkFS(c, 7.5, "regular", "LEFT", C.COLORS.textMuted)
    c._sub2:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, 7)
    c._sub2:SetText("12D bars vs 7D avg")

    local mini = CreateFrame("Frame", nil, c)
    mini._bars = {}
    for i = 1, C.MAX_TURN_BARS do
        mini._bars[i] = H.mkSolid(mini, C.COLORS.barLow, "ARTWORK", 1)
    end
    mini._sparkLines = {}
    for i = 1, C.MAX_TURN_BARS - 1 do
        mini._sparkLines[i] = H.mkLineObj(mini, "ARTWORK", 3)
    end
    mini._dashes = {}
    for i = 1, C.TURN_DASH_COUNT do
        mini._dashes[i] = H.mkLineObj(mini, "OVERLAY", 2)
    end
    mini._lbl7d = H.mkFS(mini, 7.5, "bold", "RIGHT", C.COLORS.textSecondary)
    mini._lbl7d:SetText("7D")
    c._mini = mini

    local hit = CreateFrame("Button", nil, c)
    hit:SetAllPoints(c)
    hit._view = view
    hit:SetScript("OnEnter", H.card5OnEnter)
    hit:SetScript("OnLeave", H.hideTooltip)
    c._hit = hit
    return c
end

function H.buildBreadthRibbon(view)
    local r = CreateFrame("Frame", nil, view.frame)
    view.ribbon = r
    view.cards = {
        H.buildCard1AD(r, view),
        H.buildCard2HL(r, view),
        H.buildCard3SMA(r, view),
        H.buildCard4FG(r, view),
        H.buildCard5Turn(r, view),
    }
end

---------------------------------------------------------------------------------------------------
-- 3. Construction: Left Column (Sector Performance Treemap + Relative Rotation Graph)
---------------------------------------------------------------------------------------------------
function H.buildTreemapPanel(view)
    local ch = H.charts()
    local panel = H.mkPanel(view.frame, C.COLORS.tmAccent, "SECTOR PERFORMANCE TREEMAP", "Hdr=All Realm | Tiles=Leaders | Click=Filter")
    local ramp = H.mkLegendRamp(panel._hdr, C.TM_RAMP, "-10%", "+10%", C.COLORS.textSecondary, C.COLORS.textSecondary, 8)
    ramp:SetPoint("RIGHT", panel._hdr, "RIGHT", -8, 0)

    panel._subFs:ClearAllPoints()
    panel._subFs:SetPoint("LEFT", panel._titleFs, "RIGHT", 7, 0)
    panel._subFs:SetPoint("RIGHT", ramp, "LEFT", -6, 0)

    local paneBg = H.mkSolid(panel._body, C.COLORS.segBg, "BACKGROUND", 0)
    paneBg:SetAllPoints(panel._body)

    local pane = ch.CreateTreemapPane(panel._body, {
        onHover = function(td, btn)
            view._focusedTicker = td.sym
            H.setHoveredTicker(view, td.sym)
            local chgCol = (td.chg1d or 0) >= 0 and C.COLORS.posBright or C.COLORS.negBright
            local arbTxt, arbCol = H.fmtCraftTip(td)
            local buf = view._tipRows
            H.tipSet(buf, 1, "Sector", td.sector or "", nil)
            H.tipSet(buf, 2, "Last / 24h Vol", format("%s | %s units", H.fmtGold(td.last), H.fmtComma(td.lots24h)), nil)
            H.tipSet(buf, 3, "24h Turnover", format("%s g (%.2fx)", H.fmtComma(td.turnover24h), td.relVol or 1), nil)
            H.tipSet(buf, 4, "Craft ROI (Net 5%)", arbTxt, arbCol)
            H.showTooltip(btn, format("%s | %s", td.sym or "", td.name or ""), H.fmtSigned(td.chg1d, 2, "%"), chgCol, buf, "Hdr=All Realm | Tiles=Leaders | Click: filter | Shift/Dbl: Deep Dive", 4)
        end,
        onLeave = function()
            H.setHoveredTicker(view, nil)
            H.hideTooltip()
        end,
        onClick = function(td)
            if not td then return end
            view._focusedTicker = td.sym
            local now = H.nowTime()
            local isDbl = (view._lastTmSym == td.sym) and ((now - (view._lastTmAt or 0)) <= 0.40) and (now > 0)
            if H.isShiftDown() or isDbl then
                view._lastTmSym = nil
                view._lastTmAt = 0
                H.openDeepDive(view, td.sym or td.itemID, H.activeTechTf(view))
            else
                view._lastTmSym = td.sym
                view._lastTmAt = now
                H.toggleSectorFilter(view, td.sector)
            end
        end,
    })

    view.tmPanel = panel
    view.tmRamp = ramp
    view.tmPane = pane
end

function H.rrgModeSecClick(btn)
    local view = btn._view
    if not view or not view.showTickersInRRG then return end
    view.showTickersInRRG = false
    view:Render()
end

function H.rrgModeAllClick(btn)
    local view = btn._view
    if not view or view.showTickersInRRG then return end
    view.showTickersInRRG = true
    view:Render()
end

function H.rrgSecRowClick(btn)
    local view = btn._view
    if view and btn._sector then
        H.toggleSectorFilter(view, btn._sector)
    end
end

function H.rrgSecRowEnter(btn)
    if btn._bg then H.setTexSolid(btn._bg, C.COLORS.hoverTint) end
    local ent = btn._entity
    local view = btn._view
    if not ent or not view then return end
    local q = ent.quadrant or C.EMPTY_TBL
    local buf = view._tipRows
    H.tipSet(buf, 1, "Strength vs Market", format("%.2f (%s)", ent.rsRatio or 100, H.fmtSigned(ent.dRS, 1, "")), nil)
    H.tipSet(buf, 2, "Momentum", format("%.2f (%s)", ent.rsMom or 100, H.fmtSigned(ent.dMom, 1, "")), nil)
    H.tipSet(buf, 3, "1D Performance", H.fmtSigned(ent.dayChg, 2, "%"), (ent.dayChg or 0) >= 0 and C.COLORS.posBright or C.COLORS.negBright)
    H.showTooltip(btn, format("%s (Sector)", ent.label or ""), q.name or "", q.color or C.COLORS.textPrimary, buf, "Click to filter Screener by sector", 3)
end

function H.rrgSecRowLeave(btn)
    local view = btn._view
    local active = view and btn._sector and view.activeSector == btn._sector
    if btn._bg then H.setTexSolid(btn._bg, active and C.COLORS.activeSecBg or C.COLORS.inset) end
    H.hideTooltip()
end

function H.rrgTkrRowClick(btn)
    local view = btn._view
    if view and btn._sym then
        H.openDeepDive(view, btn._sym, H.activeTechTf(view))
    end
end

function H.rrgTkrRowEnter(btn)
    if btn._bg then H.setTexSolid(btn._bg, C.COLORS.hoverTint) end
    local ent = btn._entity
    local view = btn._view
    if not ent or not view then return end
    local q = ent.quadrant or C.EMPTY_TBL
    local buf = view._tipRows
    H.tipSet(buf, 1, "Strength vs Market", format("%.2f (%s)", ent.rsRatio or 100, H.fmtSigned(ent.dRS, 1, "")), nil)
    H.tipSet(buf, 2, "Momentum", format("%.2f (%s)", ent.rsMom or 100, H.fmtSigned(ent.dMom, 1, "")), nil)
    H.tipSet(buf, 3, "1D Performance", H.fmtSigned(ent.dayChg, 2, "%"), (ent.dayChg or 0) >= 0 and C.COLORS.posBright or C.COLORS.negBright)
    H.showTooltip(btn, format("%s (Ticker)", ent.label or ""), q.name or "", q.color or C.COLORS.textPrimary, buf, "Click to open Deep Dive", 3)
end

function H.rrgTkrRowLeave(btn)
    if btn._bg then H.setTexSolid(btn._bg, C.COLORS.inset) end
    H.hideTooltip()
end

function H.mkRRGSideRow(parent, view, isTicker)
    local b = CreateFrame("Button", nil, parent)
    local brd = H.mkSolid(b, C.COLORS.border, "BACKGROUND", 0)
    brd:SetAllPoints(b)
    local bg = H.mkSolid(b, C.COLORS.inset, "BACKGROUND", 1)
    bg:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    local dot = H.mkDotTex(b, 5, C.COLORS.pos, "ARTWORK", 2)
    local nameFs = H.mkFS(b, isTicker and 8.5 or 7.8, "bold", "LEFT", C.COLORS.textPrimary)
    local quadFs = H.mkFS(b, isTicker and 7.5 or 7.0, "bold", "RIGHT", C.COLORS.posBright)
    local rsFs = H.mkFS(b, isTicker and 7.5 or 7.0, "regular", isTicker and "LEFT" or "RIGHT", C.COLORS.textSecondary)
    local momFs = H.mkFS(b, 7.5, "regular", "RIGHT", C.COLORS.textSecondary)
    if isTicker then
        dot:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -6)
        nameFs:SetPoint("LEFT", dot, "RIGHT", 4, 0)
        quadFs:SetPoint("TOPRIGHT", b, "TOPRIGHT", -6, -4)
        rsFs:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6, 4)
        momFs:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -6, 4)
    else
        dot:SetPoint("LEFT", b, "LEFT", 5, 0)
        nameFs:SetPoint("LEFT", dot, "RIGHT", 4, 0)
        quadFs:SetPoint("RIGHT", b, "RIGHT", -5, 0)
        quadFs:SetWidth(28)
        rsFs:SetPoint("RIGHT", quadFs, "LEFT", -3, 0)
        rsFs:SetWidth(46)
        nameFs:SetPoint("RIGHT", rsFs, "LEFT", -3, 0)
        momFs:Hide()
    end

    b._view = view
    b._brd = brd
    b._bg = bg
    b._dot = dot
    b._nameFs = nameFs
    b._quadFs = quadFs
    b._rsFs = rsFs
    b._momFs = momFs
    if isTicker then
        b:SetScript("OnClick", H.rrgTkrRowClick)
        b:SetScript("OnEnter", H.rrgTkrRowEnter)
        b:SetScript("OnLeave", H.rrgTkrRowLeave)
    else
        b:SetScript("OnClick", H.rrgSecRowClick)
        b:SetScript("OnEnter", H.rrgSecRowEnter)
        b:SetScript("OnLeave", H.rrgSecRowLeave)
    end
    return b
end

function H.rrgHelpEnter(btn)
    local view = btn._view
    local rrg = view and view._snap and view._snap.rrg
    local tf = (rrg and rrg.tfLabel) or "Real Snapshot"
    H.showTooltip(btn, "How to Read Sector Rotation (RRG)", tf, C.COLORS.infoBright, C.RRG_HELP_ROWS, "Click any sector or sidebar row to filter the Screener.")
end

function H.rrgModeSecEnter(btn)
    H.showTooltip(btn, "RRG Mode: 8 Sectors", "Clean View", C.COLORS.infoBright, nil, "Plots the 8 WoW market sectors relative to the realm average (100, 100).")
end

function H.rrgModeAllEnter(btn)
    H.showTooltip(btn, "RRG Mode: Sectors + Key Tickers", "LOTUS / ARCN / PARM", C.COLORS.infoBright, nil, "Overlays key flagship raid and gear tickers alongside the 8 market sectors.")
end

function H.rrgTfPillEnter(btn)
    local view = btn._view
    local rrg = view and view._snap and view._snap.rrg
    local tf = (rrg and rrg.tfLabel) or "24H Hourly"
    H.showTooltip(btn, "RRG Lookback Window", tf, C.COLORS.textSecondary, nil, "Read-only rotation window. Auto-uses Daily snapshots once >=7 shared days exist; falls back to 24H Hourly otherwise.")
end

function H.rrgRegimeEnter(btn)
    local view = btn._view
    local rrg = view and view._snap and view._snap.rrg
    local rmap = rrg and rrg.regimeMap
    if not rmap or not view then return end
    local buf = view._tipRows
    for i = 1, #C.REGIME_ROWS do
        local rr = C.REGIME_ROWS[i]
        local list = rmap[rr.key]
        local txt = (type(list) == "table" and #list > 0) and table.concat(list, ", ") or "None"
        H.tipSet(buf, i, rr.key, txt, C.COLORS[rr.colorKey])
    end
    H.showTooltip(btn, "Rotation Quadrant Breakdown", "All 8 Markets", C.COLORS.infoBright, buf, "Full untruncated sector list by rotation quadrant.", #C.REGIME_ROWS)
end

function H.buildRRGPanel(view)
    local ch = H.charts()
    local panel = H.mkPanel(view.frame, C.COLORS.info, "RELATIVE ROTATION GRAPH (RRG)", "Sector Strength vs Market (AZX=100)")

    local helpBtn = H.mkChipBtn(panel._hdr, 8, "bold")
    helpBtn:SetSize(18, 17)
    helpBtn:SetPoint("RIGHT", panel._hdr, "RIGHT", -8, 0)
    H.styleChipBtn(helpBtn, false, "?", 18)
    helpBtn._view = view
    helpBtn:SetScript("OnEnter", H.rrgHelpEnter)
    helpBtn:SetScript("OnLeave", H.hideTooltip)

    local tfPill = H.mkPill(panel._hdr, 7.5, "semibold")
    tfPill:SetHeight(16)
    tfPill:SetPoint("RIGHT", helpBtn, "LEFT", -4, 0)
    H.stylePill(tfPill, C.COLORS.chipIdle, C.COLORS.border, C.COLORS.textSecondary, "24H", 30)
    tfPill._view = view
    if tfPill.EnableMouse then tfPill:EnableMouse(true) end
    tfPill:SetScript("OnEnter", H.rrgTfPillEnter)
    tfPill:SetScript("OnLeave", H.hideTooltip)

    local btnAll = H.mkChipBtn(panel._hdr, 8, "bold")
    btnAll:SetHeight(17)
    btnAll:SetPoint("RIGHT", tfPill, "LEFT", -4, 0)
    H.styleChipBtn(btnAll, false, "+TICKERS", 58)
    btnAll._view = view
    btnAll:SetScript("OnClick", H.rrgModeAllClick)
    btnAll:SetScript("OnEnter", H.rrgModeAllEnter)
    btnAll:SetScript("OnLeave", H.hideTooltip)

    local btnSec = H.mkChipBtn(panel._hdr, 8, "bold")
    btnSec:SetHeight(17)
    btnSec:SetPoint("RIGHT", btnAll, "LEFT", -4, 0)
    H.styleChipBtn(btnSec, true, "8 SECTORS", 62)
    btnSec._view = view
    btnSec:SetScript("OnClick", H.rrgModeSecClick)
    btnSec:SetScript("OnEnter", H.rrgModeSecEnter)
    btnSec:SetScript("OnLeave", H.hideTooltip)

    panel._subFs:ClearAllPoints()
    panel._subFs:SetPoint("LEFT", panel._titleFs, "RIGHT", 7, 0)
    panel._subFs:SetPoint("RIGHT", btnSec, "LEFT", -6, 0)

    local bodyBg = H.mkSolid(panel._body, C.COLORS.canvas, "BACKGROUND", 0)
    bodyBg:SetAllPoints(panel._body)

    local chartWrap = CreateFrame("Frame", nil, panel._body)
    local rrgPane = ch.CreateRRGPane(chartWrap, {
        onHover = function(ent, btn)
            local q = ent.quadrant or C.EMPTY_TBL
            local buf = view._tipRows
            H.tipSet(buf, 1, "Strength vs Market", format("%.2f (%s)", ent.rsRatio or 100, H.fmtSigned(ent.dRS, 1, "")), nil)
            H.tipSet(buf, 2, "Momentum", format("%.2f (%s)", ent.rsMom or 100, H.fmtSigned(ent.dMom, 1, "")), nil)
            H.tipSet(buf, 3, "1D Performance", H.fmtSigned(ent.dayChg, 2, "%"), (ent.dayChg or 0) >= 0 and C.COLORS.posBright or C.COLORS.negBright)
            H.showTooltip(btn, format("%s (%s)", ent.label or "", ent.kind == "sector" and "Sector" or "Ticker"), q.name or "", q.color or C.COLORS.textPrimary, buf, ent.kind == "ticker" and "Click: filter sector | Shift-click: Deep Dive" or "Click: filter sector", 3)
        end,
        onLeave = H.hideTooltip,
        onClick = function(ent)
            if not ent then return end
            if ent.kind == "ticker" and H.isShiftDown() then
                H.openDeepDive(view, ent.id, H.activeTechTf(view))
            else
                H.toggleSectorFilter(view, ent.kind == "sector" and ent.label or ent.sector)
            end
        end,
    })

    local xAxisLbl = H.mkFS(chartWrap, 7.5, "bold", "CENTER", C.COLORS.textMuted)
    xAxisLbl:SetText("STRENGTH VS MARKET (100 = AVG)")
    local yAxisLbl = H.mkFS(chartWrap, 7.5, "bold", "LEFT", C.COLORS.textMuted)
    yAxisLbl:SetText("MOMENTUM")

    local plotBrdTop = H.mkSolid(rrgPane, C.COLORS.plotBorder, "ARTWORK", 1)
    local plotBrdBot = H.mkSolid(rrgPane, C.COLORS.plotBorder, "ARTWORK", 1)
    local plotBrdLef = H.mkSolid(rrgPane, C.COLORS.plotBorder, "ARTWORK", 1)
    local plotBrdRig = H.mkSolid(rrgPane, C.COLORS.plotBorder, "ARTWORK", 1)

    local side = CreateFrame("Frame", nil, panel._body)
    local sideBg = H.mkSolid(side, C.COLORS.sidebar, "BACKGROUND", 1)
    sideBg:SetAllPoints(side)
    local sideDiv = H.mkSolid(side, C.COLORS.border, "ARTWORK", 1)
    sideDiv:SetPoint("TOPLEFT", side, "TOPLEFT", 0, 0)
    sideDiv:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 0, 0)
    sideDiv:SetWidth(1)

    local sideHdrL = H.mkFS(side, 7.5, "bold", "LEFT", C.COLORS.textMuted)
    sideHdrL:SetPoint("TOPLEFT", side, "TOPLEFT", 8, -7)
    sideHdrL:SetText("8 SECTORS")
    local sideHdrR = H.mkFS(side, 7.5, "regular", "RIGHT", C.COLORS.textMuted)
    sideHdrR:SetPoint("TOPRIGHT", side, "TOPRIGHT", -8, -7)
    sideHdrR:SetText("RS/M  QUAD")

    local secRows = {}
    for i = 1, C.MAX_RRG_SECTORS do
        secRows[i] = H.mkRRGSideRow(side, view, false)
    end

    local regimeBox = H.mkBorderBox(side, C.COLORS.inset, C.COLORS.border, "BACKGROUND")
    local regTitle = H.mkFS(regimeBox, 7.2, "bold", "LEFT", C.COLORS.textMuted)
    regTitle:SetPoint("TOPLEFT", regimeBox, "TOPLEFT", 6, -4)
    regTitle:SetText("ROTATION SUMMARY")
    local sumCounts = H.mkFS(regimeBox, 6.8, "bold", "LEFT", C.COLORS.textSecondary)
    sumCounts:SetPoint("TOPLEFT", regimeBox, "TOPLEFT", 6, -15)
    sumCounts:SetPoint("TOPRIGHT", regimeBox, "TOPRIGHT", -5, -15)
    local sumCue = H.mkFS(regimeBox, 7.0, "semibold", "LEFT", C.COLORS.textPrimary)
    if sumCue.SetWordWrap then sumCue:SetWordWrap(true) end
    if sumCue.SetJustifyV then sumCue:SetJustifyV("TOP") end
    sumCue:SetPoint("TOPLEFT", regimeBox, "TOPLEFT", 6, -27)
    sumCue:SetPoint("BOTTOMRIGHT", regimeBox, "BOTTOMRIGHT", -5, 4)
    local regHit = CreateFrame("Button", nil, regimeBox)
    regHit:SetAllPoints(regimeBox)
    regHit._view = view
    regHit:SetScript("OnEnter", H.rrgRegimeEnter)
    regHit:SetScript("OnLeave", H.hideTooltip)
    regimeBox._hit = regHit

    local tkrBox = CreateFrame("Frame", nil, side)
    local tkrHdr = H.mkFS(tkrBox, 7.5, "bold", "LEFT", C.COLORS.textMuted)
    tkrHdr:SetPoint("TOPLEFT", tkrBox, "TOPLEFT", 0, 0)
    tkrHdr:SetText("KEY TICKERS")
    local tkrRows = {}
    for i = 1, C.MAX_RRG_TICKERS do
        tkrRows[i] = H.mkRRGSideRow(tkrBox, view, true)
    end
    tkrBox:Hide()

    local noteSep = H.mkSolid(side, C.COLORS.plotBorder, "ARTWORK", 2)
    noteSep:SetHeight(1)
    local note1 = H.mkFS(side, 7.5, "regular", "LEFT", C.COLORS.textMuted)
    note1:SetText("100 = Realm Avg")
    local note2 = H.mkFS(side, 7.2, "regular", "LEFT", C.COLORS.textMuted)
    note2:SetText("Dots -> Arrow = Now")

    view.rrgPanel = panel
    view.rrgHelpBtn = helpBtn
    view.rrgTfPill = tfPill
    view.rrgBtnSec = btnSec
    view.rrgBtnAll = btnAll
    view.rrgChartWrap = chartWrap
    view.rrgPane = rrgPane
    view.rrgXAxisLbl = xAxisLbl
    view.rrgYAxisLbl = yAxisLbl
    view.rrgPlotBrds = { plotBrdTop, plotBrdBot, plotBrdLef, plotBrdRig }
    view.rrgSide = side
    view.rrgSecRows = secRows
    view.rrgRegimeBox = regimeBox
    view.rrgSumCounts = sumCounts
    view.rrgSumCue = sumCue
    view.rrgTkrBox = tkrBox
    view.rrgTkrRows = tkrRows
    view.rrgNoteSep = noteSep
    view.rrgNote1 = note1
    view.rrgNote2 = note2
end

---------------------------------------------------------------------------------------------------
-- 4. Construction: Right Top - Quantitative Market Screener (14 Pooled Rows)
---------------------------------------------------------------------------------------------------
function H.filterChipClick(btn)
    local view = btn._view
    if not view or not btn._filterKey then return end
    view.activeFilter = btn._filterKey
    view.screenerOffset = 0
    view:Render()
end

function H.filterChipEnter(btn)
    local def = btn._def
    if not def then return end
    H.showTooltip(btn, "Screener Filter: " .. tostring(def.label or ""), btn._txt and btn._txt:GetText() or "", C.COLORS.infoBright, nil, def.tip or "Click to filter Screener rows.")
end

function H.sortColEnter(btn)
    local col = btn._colDef
    local view = btn._view
    if not col then return end
    local lbl = (btn._txt and btn._txt:GetText()) or col.label or ""
    lbl = lbl:gsub("%s*|cff%x%x%x%x%x%x[%^v]|r", "")
    local tip = col.tip or ""
    if col.key == "relVol" and view and view._isTurnStkMode then
        tip = "Daily Demand / Listed Supply (Est. Daily Sold / Listed Qty). Higher = faster AH sell-through; cyan >= 1.40x, capped at >10x, -- when 0."
    elseif col.key == "rsi14" and view then
        tip = format("14-period Wilder RSI on active %s timeframe (0-100): <=30 oversold dip (cyan), >=70 overheated (amber). Syncs with Correlation 24H/7D/ALL toggle (24H->1H, 7D/ALL->1D).", H.activeTechTf(view))
    elseif col.key == "signal" and view then
        tip = format("Pure Technical Rating synced to Deep Dive (currently %s via Correlation %s toggle: 24H->1H, 7D/ALL->1D). Right badges: * Event, ^ Conflict, ! Guard.", H.activeTechTf(view), view.corrWinKey or "24H")
    end
    H.showTooltip(btn, lbl, "Click to sort", C.COLORS.infoBright, nil, tip)
end

function H.scrFooterLeftEnter(btn)
    local view = btn._view
    if not view or not view._snap then return end
    local n = view._scrFilteredCount or 0
    local scope = (view.activeSector and (view.activeSector .. " ") or "") .. tostring(view.activeFilter or "ALL")
    local buf = view._tipRows
    local medC, meanC = view._scrMedChg, view._scrMeanChg
    local medR, meanR = view._scrMedRsi, view._scrMeanRsi
    local medA, meanA = view._scrMedRoi, view._scrMeanRoi
    local roiN = view._scrRoiCount or 0
    H.tipSet(buf, 1, "1D % (Median / Mean)",
        medC ~= nil and format("%s / %s", H.fmtSigned(medC, 2, "%"), H.fmtSigned(meanC or 0, 2, "%")) or "--",
        (medC or 0) >= 0 and C.COLORS.posBright or C.COLORS.negBright)
    H.tipSet(buf, 2, format("RSI(14) %s (Med / Mean)", H.activeTechTf(view)),
        medR ~= nil and format("%.1f / %.1f", medR, meanR or 0) or "--",
        C.COLORS.textPrimary)
    H.tipSet(buf, 3, format("Craft ROI (Med / Mean, %d live)", roiN),
        medA ~= nil and format("%s / %s", H.fmtSigned(medA, 1, "%"), H.fmtSigned(meanA or 0, 1, "%")) or "--",
        medA ~= nil and (medA >= 5.0 and C.COLORS.posBright or (medA > 0 and C.COLORS.warnBright or C.COLORS.negBright)) or C.COLORS.textMuted)
    H.showTooltip(btn, "Filtered Screener Summary", format("%d rows (%s)", n, scope), C.COLORS.infoBright, buf, "Medians resist single-item outliers; updates live with sector and filter chips.", 3)
end

function H.sortColClick(btn)
    local view = btn._view
    if not view or not btn._sortKey then return end
    if view.sortKey == btn._sortKey then
        view.sortDir = -view.sortDir
    else
        view.sortKey = btn._sortKey
        view.sortDir = (btn._sortKey == "sym") and 1 or -1
    end
    view.screenerOffset = 0
    if view._snap then
        H.renderScreener(view, view._snap)
    end
end

function H.scrPageStep(view, delta)
    if not view or not view._snap then return end
    local tot = view._scrFilteredCount or (view._snap.screener and #view._snap.screener.rows or 0)
    local maxOff = max(0, tot - C.MAX_SCREENER_ROWS)
    local nextOff = H.clamp((view.screenerOffset or 0) + delta, 0, maxOff)
    if nextOff ~= (view.screenerOffset or 0) then
        view.screenerOffset = nextOff
        H.renderScreener(view, view._snap)
    end
end

function H.scrPrevPageClick(btn)
    H.scrPageStep(btn._view, -C.MAX_SCREENER_ROWS)
end

function H.scrNextPageClick(btn)
    H.scrPageStep(btn._view, C.MAX_SCREENER_ROWS)
end

function H.scrRowsWheel(frame, delta)
    local view = frame and frame._view
    if not view or not delta then return end
    H.scrPageStep(view, (delta < 0) and 3 or -3)
end

function H.scrRowClick(btn)
    local view = btn._view
    local row = btn._rowData
    if view and row then
        H.openDeepDive(view, row.sym or row.itemID, H.activeTechTf(view))
    end
end

function H.scrRowEnter(btn)
    local view = btn._view
    local row = btn._rowData
    if btn._hover then btn._hover:Show() end
    if not view or not row then return end
    view._focusedTicker = row.sym
    local tfKey = H.activeTechTf(view)
    local t1h = H.rowTechLabel(row, "1H")
    local t1d = H.rowTechLabel(row, "1D")
    local actV = (tfKey == "1H") and t1h or t1d
    local _, _, _, actCol = H.sigStyle(actV)
    local winDays = (view._snap and view._snap.meta and view._snap.meta.windowDays) or (view._snap and view._snap.breadth and view._snap.breadth.windowDays) or 7
    local mkt7 = row.marketAvg7d or row.sma20 or row.last or 0
    local hist30 = row.histAvg30d or row.sma50
    local vs7 = (row.vsMarketPct ~= nil) and row.vsMarketPct or (row.vsSma20 or 0)
    local vsCol = vs7 >= 0 and C.COLORS.posBright or C.COLORS.negBright
    local craftTxt, craftCol = H.fmtCraftTip(row)
    local zone = tostring(row.setupTag or "NORMAL")
    local buf = view._tipRows
    H.tipSet(buf, 1, format("Chart Trend (%s active)", tfKey), format("1H: %s | 1D: %s", t1h, t1d), actCol)
    H.tipSet(buf, 2, "7D Avg / 30D Hist", format("%s / %s (%s)", H.fmtGold(mkt7), hist30 and H.fmtGold(hist30) or "--", H.fmtSigned(vs7, 1, "%")), vsCol)
    H.tipSet(buf, 3, format("%dD Range / Zone", winDays), format("%s - %s (%d%% | %s)", H.fmtGold(row.lowW), H.fmtGold(row.highW), floor((row.rangePct or 0) + 0.5), zone), nil)
    local nR = H.tipSet(buf, 4, "Craft ROI (Net 5%)", craftTxt, craftCol)
    local vc = type(row.verdictCtx) == "table" and row.verdictCtx or nil
    if vc then
        local evTxt = vc.catalystTag or (vc.eventTitle and (vc.eventTitle .. (vc.countdown and (" (" .. vc.countdown .. ")") or ""))) or "None"
        if vc.catalystBias == "NONE" or vc.catalystBias == nil then evTxt = "None" end
        if evTxt ~= "None" and type(vc.alsoActive) == "string" and vc.alsoActive ~= "" then
            evTxt = evTxt .. " + " .. vc.alsoActive
        end
        local evCol = vc.conflictsWithTech and C.COLORS.warnLight or (evTxt ~= "None" and C.COLORS.textSkyLight or C.COLORS.textMuted)
        nR = H.tipSet(buf, nR + 1, vc.conflictsWithTech and "Event Outlook (^ Conflict)" or "Event Outlook", evTxt, evCol)
        local eg = vc.economicGuard or vc.econGuard
        local egPrimary = (type(eg) == "table" and eg.primary) or (type(eg) == "string" and eg or nil)
        if egPrimary and egPrimary ~= "" and egPrimary ~= "NONE" then
            local gTxt = (vc.caveat and vc.caveat ~= "") and vc.caveat or tostring(egPrimary)
            nR = H.tipSet(buf, nR + 1, "Econ Guard (!)", gTxt, C.COLORS.warnGold)
        elseif vc.breakEvenSellG and vc.breakEvenSellG > 0 then
            nR = H.tipSet(buf, nR + 1, "Flip Break-Even (5% AH)", H.fmtGold(vc.breakEvenSellG), C.COLORS.textSecondary)
        end
    end
    local foot = (vc and vc.tooltipSummary and vc.tooltipSummary ~= "") and vc.tooltipSummary or (row.craftFormula and row.craftFormula ~= "" and row.craftFormula) or "Pure Technical Rating (SELL = weak chart, wait/trim)."
    H.showTooltip(btn, format("%s | %s", row.sym or "", row.name or ""), H.fmtGold(row.last), C.COLORS.textBright, buf, foot .. " | Click: Deep Dive (" .. tfKey .. ")", nR)
end

function H.scrRowLeave(btn)
    if btn._hover then btn._hover:Hide() end
    H.hideTooltip()
end

function H.clearSecBtnClick(btn)
    local view = btn._view
    if view then
        view.activeSector = nil
        view.screenerOffset = 0
        view:Render()
    end
end

function H.mkScreenerRow(parent, view, idx)
    local b = CreateFrame("Button", nil, parent)
    b._view = view

    local bg = H.mkSolid(b, C.COLORS.rowStripe, "BACKGROUND", 0)
    bg:SetAllPoints(b)
    if idx % 2 == 1 then bg:Hide() end
    local hover = H.mkSolid(b, C.COLORS.hoverTint, "BACKGROUND", 2)
    hover:SetAllPoints(b)
    hover:Hide()
    local sep = H.mkSolid(b, C.COLORS.rowDivider, "ARTWORK", 0)
    sep:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    sep:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    sep:SetHeight(1)

    local secBar = H.mkSolid(b, C.COLORS.pos, "ARTWORK", 2)
    secBar:SetSize(3, 13)
    local symFs = H.mkFS(b, 9.5, "bold", "LEFT", C.COLORS.textBright)
    local secFs = H.mkFS(b, 8, "semibold", "LEFT", C.COLORS.textMuted)
    local lastFs = H.mkFS(b, 9.5, "semibold", "RIGHT", C.COLORS.textPrimary)
    local chgFs = H.mkFS(b, 9.5, "bold", "RIGHT", C.COLORS.posBright)

    local rvolBg = b:CreateTexture(nil, "ARTWORK", nil, 1)
    if rvolBg.SetTexture then rvolBg:SetTexture(H.assetPath("pill_r4_fill.tga")) end
    if rvolBg.SetVertexColor then rvolBg:SetVertexColor(0.220, 0.741, 0.973, 0.16) end
    rvolBg:Hide()
    local rvolFs = H.mkFS(b, 9, "semibold", "RIGHT", C.COLORS.textSecondary)

    local rsiBox = H.mkBorderBox(b, { 0.078, 0.110, 0.157, 1.0 }, { 0.133, 0.188, 0.267, 1.0 }, "ARTWORK")
    local rsiOs = H.mkSolid(rsiBox, C.COLORS.info, "ARTWORK", 2, 0.14)
    local rsiOb = H.mkSolid(rsiBox, C.COLORS.warn, "ARTWORK", 2, 0.14)
    local rsiFill = H.mkSolid(rsiBox, C.COLORS.pos, "ARTWORK", 3)
    local rsiT30 = H.mkSolid(rsiBox, C.COLORS.slate, "OVERLAY", 1, 0.42)
    rsiT30:SetWidth(1)
    local rsiT70 = H.mkSolid(rsiBox, C.COLORS.slate, "OVERLAY", 1, 0.42)
    rsiT70:SetWidth(1)
    local rsiFs = H.mkFS(b, 9, "bold", "RIGHT", C.COLORS.pos)

    local smaFs = H.mkFS(b, 9, "semibold", "RIGHT", C.COLORS.posBright)

    local rngWrap = CreateFrame("Frame", nil, b)
    local rngRail = H.mkSolid(rngWrap, C.COLORS.rail, "BACKGROUND", 1)
    local rngIqr = H.mkSolid(rngWrap, C.COLORS.iqr, "ARTWORK", 1)
    local rngSma = H.mkSolid(rngWrap, C.COLORS.slateLight, "ARTWORK", 2, 0.85)
    local rngRing = H.mkDotTex(rngWrap, 9, C.COLORS.canvas, "OVERLAY", 1)
    local rngDot = H.mkDotTex(rngWrap, 6.5, C.COLORS.pos, "OVERLAY", 2)
    local rngFs = H.mkFS(b, 8.5, "semibold", "RIGHT", C.COLORS.textSecondary)

    local arbFs = H.mkFS(b, 9, "bold", "RIGHT", C.COLORS.posBright)

    local sigPill = CreateFrame("Frame", nil, b)
    local sigBg = sigPill:CreateTexture(nil, "ARTWORK", nil, 1)
    sigBg:SetAllPoints(sigPill)
    if sigBg.SetTexture then sigBg:SetTexture(H.assetPath("pill_r4_fill.tga")) end
    local sigBrd = sigPill:CreateTexture(nil, "ARTWORK", nil, 2)
    sigBrd:SetAllPoints(sigPill)
    if sigBrd.SetTexture then sigBrd:SetTexture(H.assetPath("pill_r4_stroke.tga")) end
    local sigDot = H.mkDotTex(sigPill, 4.5, C.COLORS.pos, "OVERLAY", 2)
    local sigFs = H.mkFS(sigPill, 7.2, "bold", "LEFT", C.COLORS.posBright)
    local sigFlag = H.mkFS(sigPill, 7.8, "bold", "RIGHT", C.COLORS.warnBright)
    sigFlag:SetPoint("RIGHT", sigPill, "RIGHT", -3, 0)
    sigFlag:SetWidth(14)
    sigFlag:Hide()

    b._bg = bg
    b._hover = hover
    b._secBar = secBar
    b._symFs = symFs
    b._secFs = secFs
    b._lastFs = lastFs
    b._chgFs = chgFs
    b._rvolBg = rvolBg
    b._rvolFs = rvolFs
    b._rsiBox = rsiBox
    b._rsiOs = rsiOs
    b._rsiOb = rsiOb
    b._rsiFill = rsiFill
    b._rsiT30 = rsiT30
    b._rsiT70 = rsiT70
    b._rsiFs = rsiFs
    b._smaFs = smaFs
    b._rngWrap = rngWrap
    b._rngRail = rngRail
    b._rngIqr = rngIqr
    b._rngSma = rngSma
    b._rngRing = rngRing
    b._rngDot = rngDot
    b._rngFs = rngFs
    b._arbFs = arbFs
    b._sigPill = sigPill
    b._sigBg = sigBg
    b._sigBrd = sigBrd
    b._sigDot = sigDot
    b._sigFs = sigFs
    b._sigFlag = sigFlag

    b:SetScript("OnClick", H.scrRowClick)
    b:SetScript("OnEnter", H.scrRowEnter)
    b:SetScript("OnLeave", H.scrRowLeave)
    return b
end

function H.buildScreenerPanel(view)
    local panel = H.mkPanel(view.frame, C.COLORS.warn, "QUANTITATIVE MARKET SCREENER", "35 WoW AH Leaders | 8 Markets | Net-5% Craft Arb")

    local chips = {}
    for i = #C.FILTER_CHIPS, 1, -1 do
        local def = C.FILTER_CHIPS[i]
        local b = H.mkChipBtn(panel._hdr, 8, "bold")
        b:SetHeight(17)
        b._view = view
        b._filterKey = def.key
        b._def = def
        b:SetScript("OnClick", H.filterChipClick)
        b:SetScript("OnEnter", H.filterChipEnter)
        b:SetScript("OnLeave", H.hideTooltip)
        chips[i] = b
    end

    local thead = CreateFrame("Frame", nil, panel._body)
    local thBg = H.mkSolid(thead, C.COLORS.inset, "BACKGROUND", 1)
    thBg:SetAllPoints(thead)
    local thSep = H.mkSolid(thead, C.COLORS.borderStrong, "ARTWORK", 1)
    thSep:SetPoint("BOTTOMLEFT", thead, "BOTTOMLEFT", 0, 0)
    thSep:SetPoint("BOTTOMRIGHT", thead, "BOTTOMRIGHT", 0, 0)
    thSep:SetHeight(1)

    local colBtns = {}
    for i = 1, #C.SCREENER_COLS do
        local col = C.SCREENER_COLS[i]
        local b = CreateFrame("Button", nil, thead)
        b._view = view
        b._sortKey = col.key
        b._colDef = col
        local fs = H.mkFS(b, 8, "bold", col.align, C.COLORS.textSecondary)
        local padR = (col.key == "relVol") and -8 or ((col.align == "RIGHT" or col.key == "rsi14") and -5 or -4)
        local padL = (col.key == "rsi14") and 14 or ((col.align == "LEFT") and 9 or 4)
        fs:SetPoint("LEFT", b, "LEFT", padL, 0)
        fs:SetPoint("RIGHT", b, "RIGHT", padR, 0)
        fs:SetText(col.label)
        b._txt = fs
        b:SetScript("OnClick", H.sortColClick)
        b:SetScript("OnEnter", H.sortColEnter)
        b:SetScript("OnLeave", H.hideTooltip)
        colBtns[i] = b
    end

    local rowsWrap = CreateFrame("Frame", nil, panel._body)
    rowsWrap._view = view
    if rowsWrap.EnableMouseWheel then rowsWrap:EnableMouseWheel(true) end
    rowsWrap:SetScript("OnMouseWheel", H.scrRowsWheel)
    local rows = {}
    for i = 1, C.MAX_SCREENER_ROWS do
        rows[i] = H.mkScreenerRow(rowsWrap, view, i)
    end

    local footer = CreateFrame("Frame", nil, panel._body)
    local ftBg = H.mkSolid(footer, C.COLORS.chipIdle, "BACKGROUND", 1)
    ftBg:SetAllPoints(footer)
    local ftSep = H.mkSolid(footer, C.COLORS.border, "ARTWORK", 1)
    ftSep:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
    ftSep:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
    ftSep:SetHeight(1)
    local ftLeft = H.mkFS(footer, 8, "semibold", "LEFT", C.COLORS.textSecondary)
    ftLeft:SetPoint("LEFT", footer, "LEFT", 10, 0)
    local ftLeftHit = CreateFrame("Button", nil, footer)
    ftLeftHit:SetPoint("TOPLEFT", footer, "TOPLEFT", 6, 0)
    ftLeftHit:SetPoint("BOTTOMLEFT", footer, "BOTTOMLEFT", 6, 0)
    ftLeftHit:SetWidth(240)
    ftLeftHit._view = view
    ftLeftHit:SetScript("OnEnter", H.scrFooterLeftEnter)
    ftLeftHit:SetScript("OnLeave", H.hideTooltip)
    local ftRight = H.mkFS(footer, 8, "semibold", "RIGHT", C.COLORS.textSecondary)
    ftRight:SetPoint("RIGHT", footer, "RIGHT", -10, 0)

    local pagerPrev = H.mkChipBtn(footer, 8, "bold")
    pagerPrev:SetSize(18, 15)
    H.styleChipBtn(pagerPrev, false, "<", 18)
    pagerPrev._view = view
    pagerPrev:SetScript("OnClick", H.scrPrevPageClick)

    local pagerLbl = H.mkFS(footer, 7.5, "bold", "CENTER", C.COLORS.textSkyLight)
    pagerLbl:SetWidth(52)

    local pagerNext = H.mkChipBtn(footer, 8, "bold")
    pagerNext:SetSize(18, 15)
    H.styleChipBtn(pagerNext, false, ">", 18)
    pagerNext._view = view
    pagerNext:SetScript("OnClick", H.scrNextPageClick)

    local clearBtn = CreateFrame("Button", nil, footer)
    clearBtn:SetPoint("RIGHT", footer, "RIGHT", -10, 0)
    clearBtn:SetHeight(16)
    clearBtn._view = view
    clearBtn._txt = H.mkFS(clearBtn, 8, "bold", "RIGHT", C.COLORS.info)
    clearBtn._txt:SetAllPoints(clearBtn)
    clearBtn:SetScript("OnClick", H.clearSecBtnClick)
    clearBtn:Hide()

    view.scrPanel = panel
    view.scrChips = chips
    view.scrThead = thead
    view.scrColBtns = colBtns
    view.scrRowsWrap = rowsWrap
    view.scrRows = rows
    view.scrFooter = footer
    view.scrFtLeft = ftLeft
    view.scrFtLeftHit = ftLeftHit
    view.scrFtRight = ftRight
    view.scrPagerPrev = pagerPrev
    view.scrPagerLbl = pagerLbl
    view.scrPagerNext = pagerNext
    view.scrClearBtn = clearBtn
end

---------------------------------------------------------------------------------------------------
-- 5. Construction: Right Bottom - 8x8 Cross-Asset Pearson Correlation Matrix + PCA Sidebar
---------------------------------------------------------------------------------------------------
function H.corrWinClick(btn)
    local view = btn._view
    if not view or not btn._winKey then return end
    local wk = H.normCorrWin(btn._winKey)
    if view.corrWinKey == wk and view.corrWindow == wk then return end
    view.corrWinKey = wk
    view.corrWindow = wk
    view._lastCorrWin = wk
    view:Render()
end

function H.corrModeClick(btn)
    local view = btn._view
    if not view or not btn._modeKey then return end
    if view.corrMode == btn._modeKey then return end
    view.corrMode = btn._modeKey
    view:Render()
end

function H.corrKpiColor(idx, val)
    local v = tonumber(val) or 0
    if idx == 1 then
        if v < 0.25 then return C.COLORS.posBright end
        if v <= 0.50 then return C.COLORS.warnBright end
        return C.COLORS.negBright
    elseif idx == 2 then
        if v < 35.0 then return C.COLORS.posBright end
        if v <= 50.0 then return C.COLORS.warnBright end
        return C.COLORS.negBright
    end
    if v >= 4.0 then return C.COLORS.posBright end
    if v >= 3.0 then return C.COLORS.warnBright end
    return C.COLORS.negBright
end

function H.corrModeBtnEnter(btn)
    if btn._modeKey == "sectors" then
        H.showTooltip(btn, "Correlation Mode: 8 Sectors", "Macro View", C.COLORS.infoBright, nil, "Compares return co-movement across all 8 WoW AH sectors (CONS, EQUP, ORES, SKIN, HERB, CLTH, ENCH, ELEM).")
    else
        H.showTooltip(btn, "Correlation Mode: 8 Flagship Items", "Item View", C.COLORS.infoBright, nil, "Compares return co-movement across 8 core flagship raid and crafting items.")
    end
end

function H.corrWinBtnEnter(btn)
    local view = btn._view
    local corr = view and view._snap and view._snap.correlation
    local wk = btn._winKey or "24H"
    if wk == "24H" then
        H.showTooltip(btn, "Window: 24H (Hourly Returns)", "Syncs Screener -> 1H", C.COLORS.infoBright, nil, "Computes correlation on hourly returns over the last 24H. Also switches Screener TECH and RSI columns to 1H.")
    elseif wk == "7D" then
        H.showTooltip(btn, "Window: 7D (Daily Returns)", "Syncs Screener -> 1D", C.COLORS.infoBright, nil, "Computes correlation on daily returns over the last 7D (falls back to hourly if <4 daily bars). Also switches Screener TECH and RSI to 1D.")
    else
        local dup = corr and corr.allDupOf7d == true
        if dup then
            H.showTooltip(btn, "Window: ALL (Matches 7D Today)", "Syncs Screener -> 1D", C.COLORS.warnBright, nil, "Currently identical to 7D (<=8 shared daily bars exist on common date grid). Auto-expands as more daily snapshots build. Switches Screener TECH and RSI to 1D.")
        else
            H.showTooltip(btn, "Window: ALL (Full Common History)", "Syncs Screener -> 1D", C.COLORS.infoBright, nil, "Uses all shared daily return periods across all 8 series (no zero-padding). Also switches Screener TECH and RSI to 1D.")
        end
    end
end

function H.corrHelpEnter(btn)
    H.showTooltip(btn, "How to Read the Market Correlation Matrix", "-1.0 to +1.0", C.COLORS.infoBright, C.CORR_HELP_ROWS, "Click SECTORS vs ITEMS or 24H / 7D / ALL windows (24H->1H, 7D/ALL->1D in Screener).")
end

function H.corrKpiEnter(btn)
    local view = btn._view
    local corr = view and view._snap and view._snap.correlation
    if not corr then return end
    local idx = btn._kpiIdx or 1
    local samp = corr.sampleReturns
    local sampNote = samp and format("Based on %d real return periods%s.", samp, corr.rankDeficient and " (shrinkage applied)" or "") or "Computed from real log-returns."
    if idx == 1 then
        H.showTooltip(btn, "AVG CO-MOVE (Mean Pairwise Correlation)", H.fmtSigned(corr.avgRho or 0, 2, ""), H.corrKpiColor(1, corr.avgRho), C.CORR_KPI1_ROWS, sampNote)
    elseif idx == 2 then
        H.showTooltip(btn, "MARKET SYNC (PC1 Variance Share)", format("%.1f%%", corr.pc1VarPct or 0), H.corrKpiColor(2, corr.pc1VarPct), C.CORR_KPI2_ROWS, sampNote)
    else
        H.showTooltip(btn, "INDEP. BETS (Effective Diversified Markets)", format("%.1f / 8", corr.effBets or 0), H.corrKpiColor(3, corr.effBets), C.CORR_KPI3_ROWS, sampNote)
    end
end

function H.mkCorrPairRow(parent, fillCol, valCol)
    local f = CreateFrame("Frame", nil, parent)
    local names = H.mkFS(f, 8.5, "bold", "LEFT", C.COLORS.textPrimary)
    names:SetPoint("LEFT", f, "LEFT", 0, 0)
    names:SetWidth(76)
    local trk = CreateFrame("Frame", nil, f)
    local trkBg = H.mkSolid(trk, C.COLORS.track, "BACKGROUND", 1)
    trkBg:SetAllPoints(trk)
    local fill = H.mkSolid(trk, fillCol, "ARTWORK", 1)
    fill:SetPoint("TOPLEFT", trk, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMLEFT", trk, "BOTTOMLEFT", 0, 0)
    local val = H.mkFS(f, 8.5, "bold", "RIGHT", valCol)
    val:SetPoint("RIGHT", f, "RIGHT", 0, 0)
    val:SetWidth(36)
    f._names = names
    f._track = trk
    f._fill = fill
    f._val = val
    return f
end

function H.buildCorrPanel(view)
    local ch = H.charts()
    local panel = H.mkPanel(view.frame, C.COLORS.teal, "MARKET CORRELATION (8x8)", "24H Hourly | 8 Sectors")

    local ramp = H.mkLegendRamp(panel._hdr, C.CORR_RAMP, "-1.0", "+1.0", C.COLORS.negBright, C.COLORS.posBright)
    ramp:SetPoint("RIGHT", panel._hdr, "RIGHT", -9, 0)

    local helpBtn = H.mkChipBtn(panel._hdr, 8, "bold")
    helpBtn:SetSize(18, 17)
    helpBtn:SetPoint("RIGHT", ramp, "LEFT", -6, 0)
    H.styleChipBtn(helpBtn, false, "?", 18)
    helpBtn:SetScript("OnEnter", H.corrHelpEnter)
    helpBtn:SetScript("OnLeave", H.hideTooltip)

    local winSeg = H.mkBorderBox(panel._hdr, C.COLORS.segBg, C.COLORS.border, "BACKGROUND")
    winSeg:SetHeight(18)
    winSeg:SetWidth(94)
    winSeg:SetPoint("RIGHT", helpBtn, "LEFT", -6, 0)
    local winBtns = {}
    for i = 1, #C.CORR_WINS do
        local wk = C.CORR_WINS[i]
        local b = H.mkChipBtn(winSeg, 7.5, "bold")
        b:SetSize(29, 14)
        b:SetPoint("LEFT", winSeg, "LEFT", 2 + (i - 1) * 30, 0)
        b._view = view
        b._winKey = wk
        b:SetScript("OnClick", H.corrWinClick)
        b:SetScript("OnEnter", H.corrWinBtnEnter)
        b:SetScript("OnLeave", H.hideTooltip)
        winBtns[i] = b
    end

    local modeSeg = H.mkBorderBox(panel._hdr, C.COLORS.segBg, C.COLORS.border, "BACKGROUND")
    modeSeg:SetHeight(18)
    modeSeg:SetWidth(96)
    modeSeg:SetPoint("RIGHT", winSeg, "LEFT", -6, 0)
    local modeBtns = {}
    for i = 1, #C.CORR_MODES do
        local md = C.CORR_MODES[i]
        local b = H.mkChipBtn(modeSeg, 7.2, "bold")
        b:SetSize(45, 14)
        b:SetPoint("LEFT", modeSeg, "LEFT", 2 + (i - 1) * 46, 0)
        b._view = view
        b._modeKey = md.key
        b:SetScript("OnClick", H.corrModeClick)
        b:SetScript("OnEnter", H.corrModeBtnEnter)
        b:SetScript("OnLeave", H.hideTooltip)
        modeBtns[i] = b
    end

    panel._subFs:ClearAllPoints()
    panel._subFs:SetPoint("LEFT", panel._titleFs, "RIGHT", 7, 0)
    panel._subFs:SetPoint("RIGHT", modeSeg, "LEFT", -6, 0)

    local bodyBg = H.mkSolid(panel._body, C.COLORS.canvas, "BACKGROUND", 0)
    bodyBg:SetAllPoints(panel._body)

    local matWrap = CreateFrame("Frame", nil, panel._body)
    local corrPane = ch.CreateCorrelationMatrix(matWrap, {
        onHover = function(info, btn)
            if not info then return end
            local corr = view._snap and view._snap.correlation
            local wk = H.normCorrWin(info.windowKey or (corr and corr.windowKey) or view.corrWinKey or "24H")
            local buf = view._tipRows
            if info.isDiag then
                local av = info.annVol or 0
                local isHr
                if corr and corr.isHourly ~= nil then
                    isHr = (corr.isHourly == true)
                else
                    isHr = (wk == "24H")
                end
                local perStd = av / sqrt(isHr and 8760.0 or 365.0)
                local sampN = corr and tonumber(corr.sampleReturns) or 0
                H.tipSet(buf, 1, isHr and "Hourly Swing (Std)" or "Daily Swing (Std)", format("%.2f%s", perStd, isHr and "%/h" or "%/d"), C.COLORS.warnBright)
                H.tipSet(buf, 2, "Sample Returns", sampN > 0 and format("%d %s", sampN, isHr and "hours" or "days") or (isHr and "Hourly" or "Daily"), C.COLORS.textSecondary)
                H.showTooltip(btn, format("%s | Self Variance", info.a or ""), "1.000", C.COLORS.infoBright, buf, "1-period log-return standard deviation (no annualization distortion).", 2)
            else
                local r = info.r or 0
                local rCol = r >= 0 and C.COLORS.posBright or C.COLORS.negBright
                local str = abs(r) >= 0.65 and "Strong" or (abs(r) >= 0.35 and "Moderate" or "Low / Uncorrelated")
                H.tipSet(buf, 1, format("%s Log-Ret p", wk), format("%.3f", r), nil)
                H.tipSet(buf, 2, "R^2 Explained", format("%.1f%%", r * r * 100.0), nil)
                H.tipSet(buf, 3, "Regime", str, nil)
                H.showTooltip(btn, format("%s x %s", info.a or "", info.b or ""), format("%+.3f", r), rCol, buf, nil, 3)
            end
        end,
        onLeave = H.hideTooltip,
    })

    local side = CreateFrame("Frame", nil, panel._body)
    local sideBg = H.mkSolid(side, C.COLORS.sidebar, "BACKGROUND", 1)
    sideBg:SetAllPoints(side)
    local sideDiv = H.mkSolid(side, C.COLORS.border, "ARTWORK", 1)
    sideDiv:SetPoint("TOPLEFT", side, "TOPLEFT", 0, 0)
    sideDiv:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 0, 0)
    sideDiv:SetWidth(1)

    local kpis = {}
    local kpiDefs = {
        { lbl = "AVG CO-MOVE", col = C.COLORS.textPrimary },
        { lbl = "MARKET SYNC", col = C.COLORS.textPrimary },
        { lbl = "INDEP. BETS", col = C.COLORS.textPrimary },
    }
    for i = 1, 3 do
        local box = H.mkBorderBox(side, C.COLORS.inset, C.COLORS.border, "BACKGROUND")
        local lFs = H.mkFS(box, 7.0, "bold", "LEFT", C.COLORS.textMuted)
        lFs:SetPoint("TOPLEFT", box, "TOPLEFT", 5, -5)
        lFs:SetText(kpiDefs[i].lbl)
        local vFs = H.mkFS(box, 12, "bold", "LEFT", kpiDefs[i].col)
        vFs:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 5, 5)
        local hit = CreateFrame("Button", nil, box)
        hit:SetAllPoints(box)
        hit._view = view
        hit._kpiIdx = i
        hit:SetScript("OnEnter", H.corrKpiEnter)
        hit:SetScript("OnLeave", H.hideTooltip)
        box._lbl = lFs
        box._val = vFs
        box._hit = hit
        if i == 3 then
            local sfx = H.mkFS(box, 8.5, "regular", "LEFT", C.COLORS.textMuted)
            sfx:SetPoint("BOTTOMLEFT", vFs, "BOTTOMRIGHT", 1, 1)
            sfx:SetText("/8")
            box._sfx = sfx
        end
        kpis[i] = box
    end

    local posHdr = H.mkFS(side, 7.5, "bold", "LEFT", C.COLORS.textMuted)
    posHdr:SetText("MOVE TOGETHER (LINKED)")
    local posRows = {}
    for i = 1, C.MAX_CORR_PAIRS do
        posRows[i] = H.mkCorrPairRow(side, C.COLORS.pos, C.COLORS.posBright)
    end

    local negHdr = H.mkFS(side, 7.5, "bold", "LEFT", C.COLORS.textMuted)
    negHdr:SetText("OPPOSITE MOVERS (HEDGES)")
    local negRows = {}
    for i = 1, C.MAX_CORR_PAIRS do
        negRows[i] = H.mkCorrPairRow(side, C.COLORS.neg, C.COLORS.negBright)
    end

    local riskBox = H.mkBorderBox(side, C.COLORS.riskBg, C.COLORS.riskBrd, "BACKGROUND")
    local riskFs = H.mkFS(riskBox, 8, "regular", "LEFT", C.COLORS.riskText)
    if riskFs.SetWordWrap then riskFs:SetWordWrap(true) end
    if riskFs.SetJustifyV then riskFs:SetJustifyV("TOP") end
    riskFs:SetPoint("TOPLEFT", riskBox, "TOPLEFT", 7, -6)
    riskFs:SetPoint("BOTTOMRIGHT", riskBox, "BOTTOMRIGHT", -7, 5)

    view.corrPanel = panel
    view.corrRamp = ramp
    view.corrHelpBtn = helpBtn
    view.corrWinSeg = winSeg
    view.corrWinBtns = winBtns
    view.corrModeSeg = modeSeg
    view.corrModeBtns = modeBtns
    view.corrMatWrap = matWrap
    view.corrPane = corrPane
    view.corrSide = side
    view.corrKpis = kpis
    view.corrPosHdr = posHdr
    view.corrPosRows = posRows
    view.corrNegHdr = negHdr
    view.corrNegRows = negRows
    view.corrRiskBox = riskBox
    view.corrRiskFs = riskFs
end

---------------------------------------------------------------------------------------------------
-- 6. Render Subsystems (Strictly Zero Allocations)
---------------------------------------------------------------------------------------------------
function H.layoutTriBar(wrap, bL, bC, bR, bw, bh, anchor, pL, pC, pR, hasC)
    local tot = (pL or 0) + (pC or 0) + (pR or 0)
    if tot <= 0.001 then
        bL:Hide(); bC:Hide(); bR:Hide()
        return
    end
    if hasC then
        local wL = max(1, floor(bw * H.clamp((pL or 0) / 100.0, 0, 1) + 0.5))
        local wC = max(2, floor(bw * H.clamp((pC or 0) / 100.0, 0, 1) + 0.5))
        if wL + wC + 3 > bw then
            wL = max(1, bw - wC - 3)
        end
        local wR = max(1, bw - wL - wC - 2)
        bL:ClearAllPoints(); bL:SetPoint(anchor, wrap, anchor, 0, 0); bL:SetSize(wL, bh); bL:Show()
        bC:ClearAllPoints(); bC:SetPoint(anchor, wrap, anchor, wL + 1, 0); bC:SetSize(wC, bh); bC:Show()
        bR:ClearAllPoints(); bR:SetPoint(anchor, wrap, anchor, wL + wC + 2, 0); bR:SetSize(wR, bh); bR:Show()
    else
        local wL = max(1, floor(bw * H.clamp((pL or 0) / 100.0, 0, 1) + 0.5))
        if wL + 2 > bw then wL = max(1, bw - 2) end
        local wR = max(1, bw - wL - 1)
        bL:ClearAllPoints(); bL:SetPoint(anchor, wrap, anchor, 0, 0); bL:SetSize(wL, bh); bL:Show()
        bC:Hide()
        bR:ClearAllPoints(); bR:SetPoint(anchor, wrap, anchor, wL + 1, 0); bR:SetSize(wR, bh); bR:Show()
    end
end

function H.renderBreadthCard5(c5, snap, b)
    local tv = b.turnover or C.EMPTY_TBL
    local dPct = tv.delta7dPct or 0
    H.stylePill(c5._tag, dPct >= 0 and C.COLORS.posTagBg or C.COLORS.negTagBg, dPct >= 0 and C.COLORS.posTagBrd or C.COLORS.negTagBrd, dPct >= 0 and C.COLORS.posBright or C.COLORS.negBright, H.fmtSigned(dPct, 1, "%") .. " vs 7D", 68)
    c5._big:SetText(H.fmtTurnover(tv.total24h or 0))
    local bars = tv.bars12 or tv.daily or tv.bars
    local nBars = type(bars) == "table" and min(#bars, C.MAX_TURN_BARS) or 0
    local trackedN = (snap.meta and snap.meta.realmItemsTracked) or b.totalTracked or 0
    local listedN = tv.listedUnits or tv.totalLots24h or 0
    local sub1W = c5._sub1:GetWidth() or 130
    if trackedN > 40 then
        if sub1W < 118 then
            c5._sub1:SetText(format("%s | %s listed", H.fmtComma(trackedN), H.fmtTurnover(listedN)))
        else
            c5._sub1:SetText(format("%s items | %s listed", H.fmtComma(trackedN), H.fmtTurnover(listedN)))
        end
    else
        c5._sub1:SetText(format("%d items | %s listed", b.totalCount or 35, H.fmtTurnover(listedN)))
    end
    c5._sub2:SetText(nBars > 1 and format("%dD bars vs 7D avg", nBars) or "Daily bars vs 7D avg")

    local mini = c5._mini
    local mw = max(64, mini:GetWidth() or 96)
    local mh = max(24, mini:GetHeight() or 38)
    local maxV = max(1, tv.avg7d or 1)
    for i = 1, nBars do
        if (bars[i] or 0) > maxV then maxV = bars[i] end
    end
    local gutter = 15
    local plotW = max(30, mw - gutter - 2)
    local plotH = max(14, mh - 4)
    local step = plotW / max(1, nBars)
    local barW = H.clamp(floor(step - 2), 2, 12)
    local prevCx, prevCy
    for i = 1, C.MAX_TURN_BARS do
        local barTex = mini._bars[i]
        if i <= nBars then
            local v = bars[i] or 0
            local bh = max(3, floor((v / maxV) * plotH + 0.5))
            local bx = gutter + (i - 1) * step
            local col = (i == nBars) and C.COLORS.pos or (v >= (tv.avg7d or 0) and C.COLORS.barHigh or C.COLORS.barLow)
            barTex:ClearAllPoints()
            barTex:SetPoint("BOTTOMLEFT", mini, "BOTTOMLEFT", bx, 2)
            barTex:SetSize(barW, bh)
            H.setTexSolid(barTex, col)
            barTex:Show()
            local cx = bx + barW * 0.5
            local cy = 2 + bh
            if i > 1 and mini._sparkLines[i - 1] then
                H.setLine(mini._sparkLines[i - 1], mini, prevCx, prevCy, cx, cy, 1.0, C.COLORS.infoBright, 0.42)
            end
            prevCx, prevCy = cx, cy
        else
            barTex:Hide()
            if i > 1 and mini._sparkLines[i - 1] then mini._sparkLines[i - 1]:Hide() end
        end
    end
    local avgY = H.clamp(2 + ((tv.avg7d or 0) / maxV) * plotH, 5, mh - 5)
    mini._lbl7d:ClearAllPoints()
    mini._lbl7d:SetPoint("RIGHT", mini, "BOTTOMLEFT", gutter - 2, avgY)
    local dashSpan = plotW / C.TURN_DASH_COUNT
    for i = 1, C.TURN_DASH_COUNT do
        local x0 = gutter + (i - 1) * dashSpan
        local x1 = min(mw - 1, x0 + dashSpan * 0.58)
        H.setLine(mini._dashes[i], mini, x0, avgY, x1, avgY, 1.0, C.COLORS.slate, 0.78)
    end
end

function H.renderBreadth(view, snap)
    local b = snap.breadth
    if not b then return end
    local cards = view.cards

    -- Card 1: Advancers / Decliners (supports whole-realm 7,294+ counts without overlap)
    local c1 = cards[1]
    local advN = b.advCount or b.adv or 0
    local decN = b.decCount or b.dec or 0
    local fltN = b.flatCount or b.unch or 0
    local advPct = b.advPct or 0
    local fltPct = b.flatPct or b.unchPct or 0
    local adRatio = b.adRatio or (advN / max(1, decN))
    local adBull = adRatio >= 1.0
    local cw1 = c1:GetWidth() or 280
    local bigCounts = (advN >= 1000 or decN >= 1000 or fltN >= 1000)
    H.stylePill(c1._tag, adBull and C.COLORS.posTagBg or C.COLORS.negTagBg, adBull and C.COLORS.posTagBrd or C.COLORS.negTagBrd, adBull and C.COLORS.posBright or C.COLORS.negBright, format("A/D %.2fx", adRatio), 54)
    H.applyFont(c1._big, (bigCounts or cw1 < 252) and 12.5 or 15, "bold")
    c1._big:SetText(format("|cff34D399%s|r |cff7C92AD/|r |cffFB7185%s|r", H.fmtComma(advN), H.fmtComma(decN)))
    c1._flat:SetText(bigCounts and format("(%s flt)", H.fmtComma(fltN)) or format("(%s flat)", H.fmtComma(fltN)))
    c1._advPct:SetText(format("%.1f%% Adv", advPct))
    H.setTextColor(c1._advPct, adBull and C.COLORS.posBright or C.COLORS.negBright)

    local bw1 = max(20, c1._barWrap:GetWidth() or 180)
    local upVPct = b.upVolPct or 0
    local fltVPct = b.flatVolPct or 0
    local dnVPct = b.downVolPct or 0
    H.layoutTriBar(c1._barWrap, c1._barAdv, c1._barFlat, c1._barDec, bw1, 3.5, "TOPLEFT", advPct, fltPct, b.decPct or max(0, 100 - advPct - fltPct), fltN > 0)
    H.layoutTriBar(c1._barWrap, c1._barVAdv, c1._barVFlat, c1._barVDec, bw1, 3.5, "BOTTOMLEFT", upVPct, fltVPct, dnVPct, fltVPct > 0.05)
    c1._subLVal:SetText(format("%.1f%%", upVPct))
    c1._subCVal:SetText(format("%.1f%%", fltVPct))
    c1._subRVal:SetText(format("%.1f%%", dnVPct))

    -- Card 2: New ND Highs / Lows (real snapshot windowDays, default 7D)
    local c2 = cards[2]
    local winD = b.windowDays or 7
    local hiCnt = b.newHighCount or b.highs30d or 0
    local loCnt = b.newLowCount or b.lows30d or 0
    local net = b.netBreakouts ~= nil and b.netBreakouts or (hiCnt - loCnt)
    local cw2 = c2:GetWidth() or 250
    c2._title:SetText(format("NEW %dD HIGHS / LOWS", winD))
    H.stylePill(c2._tag, net >= 0 and C.COLORS.posTagBg or C.COLORS.negTagBg, net >= 0 and C.COLORS.posTagBrd or C.COLORS.negTagBrd, net >= 0 and C.COLORS.posBright or C.COLORS.negBright, format("NET %s%s", net >= 0 and "+" or "", H.fmtComma(net)), 46)
    local hlSz = (hiCnt >= 100 or loCnt >= 100 or cw2 < 230) and 12.5 or 15
    H.applyFont(c2._hiNum, hlSz, "bold")
    H.applyFont(c2._loNum, hlSz, "bold")
    c2._hiNum:SetText(H.fmtComma(hiCnt))
    c2._loNum:SetText(H.fmtComma(loCnt))
    local hiTot = hiCnt + loCnt
    local hiPct = hiTot > 0 and floor((hiCnt / hiTot) * 100.0 + 0.5) or 0
    c2._subRight:SetText(hiTot > 0 and format("%d%% Hi", hiPct) or "--")
    H.setTextColor(c2._subRight, hiTot > 0 and (hiCnt >= loCnt and C.COLORS.posBright or C.COLORS.negBright) or C.COLORS.textMuted)
    local bw2 = max(20, c2._barWrap:GetWidth() or 160)
    local bh2 = max(5, c2._barWrap:GetHeight() or 6)
    if hiTot <= 0 then
        c2._barHi:Hide()
        c2._barLo:Hide()
    elseif loCnt <= 0 then
        c2._barHi:ClearAllPoints(); c2._barHi:SetPoint("TOPLEFT", c2._barWrap, "TOPLEFT", 0, 0); c2._barHi:SetSize(bw2, bh2); c2._barHi:Show()
        c2._barLo:Hide()
    elseif hiCnt <= 0 then
        c2._barHi:Hide()
        c2._barLo:ClearAllPoints(); c2._barLo:SetPoint("TOPLEFT", c2._barWrap, "TOPLEFT", 0, 0); c2._barLo:SetSize(bw2, bh2); c2._barLo:Show()
    else
        local hiW = max(1, floor(bw2 * (hiCnt / hiTot) + 0.5))
        local loW = max(1, bw2 - hiW - 1)
        c2._barHi:ClearAllPoints(); c2._barHi:SetPoint("TOPLEFT", c2._barWrap, "TOPLEFT", 0, 0); c2._barHi:SetSize(hiW, bh2); c2._barHi:Show()
        c2._barLo:ClearAllPoints(); c2._barLo:SetPoint("TOPLEFT", c2._barWrap, "TOPLEFT", hiW + 1, 0); c2._barLo:SetSize(loW, bh2); c2._barLo:Show()
    end
    local narrow2 = cw2 < 235
    c2._subL:SetText(H.fmtTickerList(b.newHighs, narrow2))
    c2._subR:SetText(H.fmtTickerList(b.newLows, narrow2))

    -- Card 3: % Above Market Avgs (> 7D MKT AVG / > 30D HIST, zero allocations)
    local c3 = cards[3]
    local cw3 = c3:GetWidth() or 250
    local isLiveRealm = ((b.totalTracked or b.totalCount or 0) >= 40)
    local midFrac = isLiveRealm and 0.45 or 0.50
    local rowW3 = max(60, cw3 - 20)
    local lbl1 = (type(b.maLabel1) == "string" and b.maLabel1 ~= "") and b.maLabel1 or (cw3 >= 244 and "> 7D MKT AVG" or "> 7D AVG")
    local lbl2 = (type(b.maLabel2) == "string" and b.maLabel2 ~= "") and b.maLabel2 or "> 30D HIST"
    local lblW3 = H.clamp(ceil(max(#lbl1, #lbl2) * 4.7 + 4), 50, 66)
    local cStr1 = format("(%s)", H.fmtComma(b.aboveSma20 or 0))
    local cStr2 = format("(%s)", H.fmtComma(b.aboveSma50 or 0))
    local cntW3 = H.clamp(ceil(max(#cStr1, #cStr2) * 4.7 + 3), 22, 42)
    local tw3 = max(22, rowW3 - lblW3 - cntW3 - 44)
    for i = 1, 2 do
        local rw = c3._rows[i]
        local pct = (i == 1) and (b.pctAboveSma20 or 0) or (b.pctAboveSma50 or 0)
        rw.lbl:SetWidth(lblW3)
        rw.lbl:SetText(i == 1 and lbl1 or lbl2)
        rw.cnt:SetWidth(cntW3)
        rw.cnt:SetText(i == 1 and cStr1 or cStr2)
        rw.track:ClearAllPoints()
        rw.track:SetPoint("LEFT", rw.frame, "LEFT", lblW3 + 4, 0)
        rw.track:SetSize(tw3, 7)
        rw.fill:SetWidth(max(2, floor(tw3 * H.clamp(pct / 100.0, 0, 1) + 0.5)))
        rw.mid:ClearAllPoints()
        rw.mid:SetPoint("TOPLEFT", rw.track, "TOPLEFT", floor(tw3 * midFrac), 0)
        rw.mid:SetPoint("BOTTOMLEFT", rw.track, "BOTTOMLEFT", floor(tw3 * midFrac), 0)
        rw.val:SetText(format("%.1f%%", pct))
    end
    local st = b.maTrendStatus or "MIXED"
    local stBg = st == "BULLISH" and C.COLORS.posTagBg or (st == "BEARISH" and C.COLORS.negTagBg or C.COLORS.warnTagBg)
    local stBrd = st == "BULLISH" and C.COLORS.posTagBrd or (st == "BEARISH" and C.COLORS.negTagBrd or C.COLORS.warnTagBrd)
    local stTxt = st == "BULLISH" and C.COLORS.posBright or (st == "BEARISH" and C.COLORS.negBright or C.COLORS.warnBright)
    H.stylePill(c3._tag, stBg, stBrd, stTxt, st, 54)
    c3._subL:SetText(isLiveRealm and "Bull > 45% | Bear < 32%" or "Bull > 50% | Bear < 50%")
    c3._subR:SetText("Ask #1 > Avg")
    H.setTextColor(c3._subR, C.COLORS.textMuted)

    -- Card 4: AH Sentiment (Macro Mood + AH-VIX)
    local c4 = cards[4]
    local fg = b.fearGreed or C.EMPTY_TBL
    local sc = fg.score or 50
    local cw4 = c4:GetWidth() or 250
    local fgBg = sc >= 58 and C.COLORS.posTagBg or (sc < 42 and C.COLORS.negTagBg or C.COLORS.infoTagBg)
    local fgBrd = sc >= 58 and C.COLORS.posTagBrd or (sc < 42 and C.COLORS.negTagBrd or C.COLORS.infoTagBrd)
    local fgTxt = sc >= 58 and C.COLORS.posBright or (sc < 42 and C.COLORS.negBright or C.COLORS.infoBright)
    H.stylePill(c4._tag, fgBg, fgBrd, fgTxt, fg.label or "NEUTRAL", 46)
    view._gaugeOpts.color = fgTxt
    c4._gauge:Render(sc, view._gaugeOpts)
    c4._score:SetText(tostring(sc))
    local reg = fg.volRegime or "NORMAL"
    local regHex = fg.vixRegHex
        or (reg == "CALM" and "34D399"
        or (reg == "NORMAL" and "38BDF8"
        or (reg == "SPIKE" and "FB7185" or "FBBF24")))
    local moodVal = fg.moodScore or (fg.factors and fg.factors.moodScore)
    if moodVal ~= nil then
        c4._vixLine:SetText(format("Macro |cffEBF1F8%d|r | VIX |cff%s%.1f|r", floor(moodVal + 0.5), regHex, fg.ahVix or 0))
    else
        c4._vixLine:SetText(format("VIX |cff%s%.1f|r |cff%s(%s)|r", regHex, fg.ahVix or 0, regHex, reg))
    end
    local advP = (fg.factors and fg.factors.advPct) or b.advPct or 0
    local rMaxW4 = c4._regLine:GetWidth() or 120
    local regDisp = (rMaxW4 < 112 and reg == "ELEVATED") and "ELEV" or reg
    if cw4 >= 210 then
        c4._regLine:SetText(format("Vol: |cff%s%s|r | Adv |cffEBF1F8%d%%|r", regHex, regDisp, floor(advP + 0.5)))
    else
        c4._regLine:SetText(format("Vol: |cff%s%s|r", regHex, regDisp))
    end

    -- Card 5: 24H Total Turnover + Real Daily Bars/Sparkline + 7D Dashed Baseline
    H.renderBreadthCard5(cards[5], snap, b)
end

function H.renderTreemap(view, snap)
    if not snap or not snap.treemap then return end
    view._tmOpts.activeSector = view.activeSector
    view.tmPane:Render(snap.treemap, view._tmOpts)
    -- Polish sector frames and compact tile centering (<42px tall tiles such as DRMF/MSLV/EFIR/EEAR)
    local secBoxes = view.tmPane._secBoxes
    if type(secBoxes) == "table" then
        for i = 1, #secBoxes do
            local sb = secBoxes[i]
            if sb and sb.bg and sb.frame and sb.frame:IsShown() then
                H.setTexSolid(sb.bg, C.COLORS.tmSecFrame)
            end
        end
    end
    local tiles = view.tmPane._tiles
    if type(tiles) == "table" then
        -- Restack skinny horizontal sibling pairs (e.g. SKINS RUGL + DEVL) top/bottom so zero tiles clip to "D..." (0 allocs)
        local nTiles = #tiles
        for i = 1, nTiles do
            local tb = tiles[i]
            if tb then tb._vfW, tb._vfH = nil, nil end
        end
        for i = 1, nTiles - 1 do
            local tbA = tiles[i]
            local tdA = tbA and tbA:IsShown() and (not tbA._vfW) and tbA._tileData
            if tdA then
                local wA, hA = tbA:GetWidth() or 0, tbA:GetHeight() or 0
                if hA >= 18 and wA > 0 then
                    local _, _, _, xA, yA = tbA:GetPoint(1)
                    xA, yA = xA or 0, yA or 0
                    for j = i + 1, nTiles do
                        local tbB = tiles[j]
                        local tdB = tbB and tbB:IsShown() and (not tbB._vfW) and tbB._tileData
                        if tdB and tdB.sector == tdA.sector then
                            local wB, hB = tbB:GetWidth() or 0, tbB:GetHeight() or 0
                            if min(wA, wB) < 28 and abs(hA - hB) < 2.5 then
                                local _, _, _, xB, yB = tbB:GetPoint(1)
                                xB, yB = xB or 0, yB or 0
                                if abs(yA - yB) < 2.5 then
                                    local leftX = min(xA, xB)
                                    local rightX = max(xA + wA, xB + wB)
                                    local fullW = rightX - leftX
                                    local gapX = fullW - wA - wB
                                    if fullW >= 34 and gapX >= -1 and gapX <= 6 then
                                        local gapY = 1
                                        local hTop = floor((hA - gapY) * 0.5 + 0.5)
                                        local hBot = max(8, hA - gapY - hTop)
                                        local topTb, botTb = tbA, tbB
                                        if wB > wA then topTb, botTb = tbB, tbA end
                                        topTb:ClearAllPoints()
                                        topTb:SetPoint("BOTTOMLEFT", view.tmPane, "BOTTOMLEFT", leftX, yA + hBot + gapY)
                                        topTb:SetSize(fullW, hTop)
                                        topTb._vfW, topTb._vfH = fullW, hTop
                                        botTb:ClearAllPoints()
                                        botTb:SetPoint("BOTTOMLEFT", view.tmPane, "BOTTOMLEFT", leftX, yA)
                                        botTb:SetSize(fullW, hBot)
                                        botTb._vfW, botTb._vfH = fullW, hBot
                                        if hTop < 22 then
                                            if topTb._pct then topTb._pct:Hide() end
                                            if topTb._sub then topTb._sub:Hide() end
                                            if topTb._name then topTb._name:Hide() end
                                        end
                                        if hBot < 22 then
                                            if botTb._pct then botTb._pct:Hide() end
                                            if botTb._sub then botTb._sub:Hide() end
                                            if botTb._name then botTb._name:Hide() end
                                        end
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        for i = 1, nTiles do
            local tb = tiles[i]
            if tb and tb:IsShown() and tb._sym then
                local tw = tb._vfW or tb:GetWidth() or 0
                local th = tb._vfH or tb:GetHeight() or 0
                tb._vfW, tb._vfH = nil, nil
                local td = tb._tileData
                local symTxt = (td and td.sym) or (tb._sym.GetText and tb._sym:GetText()) or ""
                local pctShown = tb._pct and (tb._pct.IsShown and tb._pct:IsShown())
                local wideThin = (not pctShown) and (td ~= nil) and tw >= 62 and th >= 13 and th < 22
                local txtStr = wideThin and format("%s %s", symTxt, H.fmtSigned(td.chg1d, 1, "%")) or symTxt
                tb._sym:SetText(txtStr)
                local nCh = max(1, #txtStr)
                local innerW = max(10, tw - (tw < 34 and 2 or 4))
                if tw > 8 then
                    if tb._sym.SetWidth then tb._sym:SetWidth(innerW) end
                    if tb._sym.SetWordWrap then tb._sym:SetWordWrap(false) end
                    if tb._pct and tb._pct.SetWidth then tb._pct:SetWidth(innerW) end
                    if tb._pct and tb._pct.SetWordWrap then tb._pct:SetWordWrap(false) end
                end
                local maxFitSym = H.clamp(innerW / (nCh * (wideThin and 0.62 or 0.68)), 5.6, 11.0)
                if tw > 0 and tw < 34 then
                    H.applyFont(tb._sym, min(7.2, maxFitSym), "semibold")
                    if pctShown then
                        H.applyFont(tb._pct, min(6.4, maxFitSym), "semibold")
                        tb._sym:ClearAllPoints(); tb._sym:SetPoint("CENTER", tb, "CENTER", 0, 4.2)
                        tb._pct:ClearAllPoints(); tb._pct:SetPoint("CENTER", tb, "CENTER", 0, -3.4)
                    else
                        tb._sym:ClearAllPoints(); tb._sym:SetPoint("CENTER", tb, "CENTER", 0, 0)
                    end
                elseif (not pctShown) and th > 0 and th < 22 then
                    local maxFitH = H.clamp(th - 2.2, 5.8, 8.0)
                    H.applyFont(tb._sym, min(wideThin and 7.6 or 7.4, min(maxFitSym, maxFitH)), "semibold")
                    tb._sym:ClearAllPoints(); tb._sym:SetPoint("CENTER", tb, "CENTER", 0, 0)
                elseif pctShown and th > 0 and th < 44 then
                    if th < 26 and tw < 62 then
                        H.applyFont(tb._sym, min(7.6, maxFitSym), "semibold")
                        H.applyFont(tb._pct, min(6.8, maxFitSym), "semibold")
                        tb._sym:ClearAllPoints(); tb._sym:SetPoint("CENTER", tb, "CENTER", 0, 4.6)
                        tb._pct:ClearAllPoints(); tb._pct:SetPoint("CENTER", tb, "CENTER", 0, -3.4)
                    elseif th < 34 then
                        H.applyFont(tb._sym, min(8.4, maxFitSym), "semibold")
                        H.applyFont(tb._pct, min(7.4, maxFitSym), "semibold")
                        tb._sym:ClearAllPoints(); tb._sym:SetPoint("CENTER", tb, "CENTER", 0, 5.0)
                        tb._pct:ClearAllPoints(); tb._pct:SetPoint("CENTER", tb, "CENTER", 0, -3.8)
                    else
                        H.applyFont(tb._sym, min(9.2, maxFitSym), "semibold")
                        H.applyFont(tb._pct, min(8.0, maxFitSym), "semibold")
                        tb._sym:ClearAllPoints(); tb._sym:SetPoint("CENTER", tb, "CENTER", 0, 5.5)
                        tb._pct:ClearAllPoints(); tb._pct:SetPoint("CENTER", tb, "CENTER", 0, -4.4)
                    end
                end
            end
        end
    end
    local pw = view.tmPanel:GetWidth() or 550
    if pw < 430 then
        view.tmPanel._subFs:Hide()
    elseif view.activeSector then
        view.tmPanel._subFs:SetText("Filter: " .. view.activeSector .. " (click to clear)")
        view.tmPanel._subFs:Show()
    elseif pw < 575 then
        view.tmPanel._subFs:SetText("Hdr=All Realm | Tiles=Leaders")
        view.tmPanel._subFs:Show()
    else
        view.tmPanel._subFs:SetText("Hdr=All Realm | Tiles=Leaders | Click=Filter")
        view.tmPanel._subFs:Show()
    end
end

function H.ptSegDist(px, py, x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    local len2 = dx * dx + dy * dy
    if len2 < 1e-6 then return sqrt((px - x1) * (px - x1) + (py - y1) * (py - y1)) end
    local t = H.clamp(((px - x1) * dx + (py - y1) * dy) / len2, 0, 1)
    local rx, ry = px - (x1 + t * dx), py - (y1 + t * dy)
    return sqrt(rx * rx + ry * ry)
end

function H.rrgBoxPenalty(bx, by, lblW, lblH, headX, headY, cx, cy, sc, nPl, nSeg, nDot, ownHeadIdx)
    local bx2, by2 = bx + lblW, by + lblH
    local bcx, bcy = bx + lblW * 0.5, by + lblH * 0.5
    local pen = 0
    local plX, plY, plW, plH = sc.plX, sc.plY, sc.plW, sc.plH
    for i = 1, nPl do
        local px, py, pw, ph = plX[i], plY[i], plW[i], plH[i]
        if not (bx2 + 6 < px or bx > px + pw + 6 or by2 + 5 < py or by > py + ph + 5) then
            pen = pen + 5000
        elseif not (bx2 + 10 < px or bx > px + pw + 10 or by2 + 8 < py or by > py + ph + 8) then
            pen = pen + 350
        end
    end
    if bx <= cx + 4 and bx2 >= cx - 4 then pen = pen + 900 end
    if by <= cy + 4 and by2 >= cy - 4 then pen = pen + 900 end
    if (bcx < cx) ~= (headX < cx) then pen = pen + 3800 end
    if (bcy < cy) ~= (headY < cy) then pen = pen + 3800 end

    -- Strict 9-point box perimeter & center clearance against all comet tail segments (zero allocs)
    local sx1, sy1, sx2, sy2 = sc.sx1, sc.sy1, sc.sx2, sc.sy2
    for si = 1, nSeg do
        local a1, b1, a2, b2 = sx1[si], sy1[si], sx2[si], sy2[si]
        local d
        d = H.ptSegDist(bx,  by,  a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
        d = H.ptSegDist(bcx, by,  a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
        d = H.ptSegDist(bx2, by,  a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
        d = H.ptSegDist(bx,  bcy, a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
        d = H.ptSegDist(bcx, bcy, a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
        d = H.ptSegDist(bx2, bcy, a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
        d = H.ptSegDist(bx,  by2, a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
        d = H.ptSegDist(bcx, by2, a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
        d = H.ptSegDist(bx2, by2, a1, b1, a2, b2); if d < 9 then pen = pen + 400 elseif d < 15 then pen = pen + 85 end
    end

    -- Strict clearance from every head & trail dot
    local dxs, dys = sc.dx, sc.dy
    for di = 1, nDot do
        local dtx, dty = dxs[di], dys[di]
        local qx = H.clamp(dtx, bx, bx2)
        local qy = H.clamp(dty, by, by2)
        local dd = sqrt((dtx - qx) * (dtx - qx) + (dty - qy) * (dty - qy))
        if di == ownHeadIdx then
            if dd < 10 then pen = pen + 1200
            elseif dd < 14 then pen = pen + 140 end
        else
            if dd < 8 then pen = pen + 900
            elseif dd < 12 then pen = pen + 110 end
        end
    end
    return pen
end

function H.polishRRGLabels(view, rrg)
    local pane = view.rrgPane
    if not pane or type(pane._entities) ~= "table" or type(rrg.entities) ~= "table" then return end
    local w = pane:GetWidth() or 0
    local h = pane:GetHeight() or 0
    if w < 100 or h < 80 then return end

    local padL, padR, padB, padT = 34, 12, 24, 12
    local plotW = max(60, w - padL - padR)
    local plotH = max(60, h - padB - padT)
    local minX, maxX = rrg.minX or 94, rrg.maxX or 106
    local minY, maxY = rrg.minY or 94, rrg.maxY or 106
    local spanX = max(1e-4, maxX - minX)
    local spanY = max(1e-4, maxY - minY)
    local cx = padL + ((100 - minX) / spanX) * plotW
    local cy = padB + ((100 - minY) / spanY) * plotH

    local sc = view._rrgScratch
    local ents = rrg.entities
    local nEnt = min(#ents, #pane._entities)
    local nDot, nSeg = 0, 0
    for i = 1, nEnt do
        local pts = ents[i].pts
        local m = type(pts) == "table" and #pts or 0
        sc.pLen[i] = m
        sc.headIdx[i] = 0
        for j = 1, m do
            local px = H.clamp(padL + ((pts[j].x - minX) / spanX) * plotW, padL, padL + plotW)
            local py = H.clamp(padB + ((pts[j].y - minY) / spanY) * plotH, padB, padB + plotH)
            nDot = nDot + 1
            sc.dx[nDot] = px
            sc.dy[nDot] = py
            if j == m then sc.headIdx[i] = nDot end
            if j > 1 then
                nSeg = nSeg + 1
                sc.sx1[nSeg] = sc.dx[nDot - 1]
                sc.sy1[nSeg] = sc.dy[nDot - 1]
                sc.sx2[nSeg] = px
                sc.sy2[nSeg] = py
            end
        end
    end

    sc.plX[1], sc.plY[1], sc.plW[1], sc.plH[1] = padL + 2,          padB + plotH - 22, 82, 20
    sc.plX[2], sc.plY[2], sc.plW[2], sc.plH[2] = padL + plotW - 74, padB + plotH - 22, 72, 20
    sc.plX[3], sc.plY[3], sc.plW[3], sc.plH[3] = padL + 2,          padB + 2,          72, 20
    sc.plX[4], sc.plY[4], sc.plW[4], sc.plH[4] = padL + plotW - 88, padB + 2,          86, 20
    local nPl = 4
    local activeSec = view.activeSector

    for i = 1, nEnt do
        local ent = ents[i]
        local slot = pane._entities[i]
        local m = sc.pLen[i]
        if slot and slot.pill and slot.pill:IsShown() and m >= 2 then
            local hi = sc.headIdx[i]
            local headX, headY = sc.dx[hi], sc.dy[hi]
            local prevX, prevY = sc.dx[hi - 1], sc.dy[hi - 1]
            local lblW = slot.pill:GetWidth() or 54
            local lblH = slot.pill:GetHeight() or 15
            local inAng = atan2(prevY - headY, prevX - headX)
            local outAng = atan2(headY - cy, headX - cx)
            local bestX, bestY, bestPen = headX + 12, headY + 12, 1e18

            for ri = 1, #C.RRG_RADII do
                local rad = C.RRG_RADII[ri]
                for ai = 0, 23 do
                    local ang = (ai / 24.0) * pi * 2.0
                    local bx = H.clamp(headX + cos(ang) * rad - lblW * 0.5, padL + 5, padL + plotW - lblW - 5)
                    local by = H.clamp(headY + sin(ang) * rad - lblH * 0.5, padB + 5, padB + plotH - lblH - 5)
                    local dIn = abs(atan2(sin(ang - inAng), cos(ang - inAng)))
                    local dOut = abs(atan2(sin(ang - outAng), cos(ang - outAng)))
                    local pen = rad * 0.35 + dOut * 2.0 + (dIn < 0.78 and 130 or 0)
                        + H.rrgBoxPenalty(bx, by, lblW, lblH, headX, headY, cx, cy, sc, nPl, nSeg, nDot, hi)
                    if pen < bestPen then
                        bestPen = pen
                        bestX, bestY = bx, by
                    end
                end
            end

            nPl = nPl + 1
            sc.plX[nPl], sc.plY[nPl], sc.plW[nPl], sc.plH[nPl] = bestX, bestY, lblW, lblH
            slot.pill:ClearAllPoints()
            slot.pill:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", bestX, bestY)

            local isSec = ent.kind == "sector"
            local dimmed = activeSec and (isSec and ent.label ~= activeSec or (not isSec and ent.sector ~= activeSec))
            local alphaMult = dimmed and 0.22 or 1.0
            local col = ent.color or C.COLORS.info
            local nearX = H.clamp(headX, bestX, bestX + lblW)
            local nearY = H.clamp(headY, bestY, bestY + lblH)
            local dx, dy = nearX - headX, nearY - headY
            local dist = sqrt(dx * dx + dy * dy)
            if dist > 8 and slot.leader then
                local ux, uy = dx / dist, dy / dist
                local rim = isSec and 5.5 or 4.0
                H.setLine(slot.leader, pane, headX + ux * rim, headY + uy * rim, nearX, nearY, 1.0, col, 0.55 * alphaMult)
            elseif slot.leader then
                slot.leader:Hide()
            end
        end
    end
end

function H.renderRRG(view, snap)
    local rrg = snap and snap.rrg
    if not rrg then return end
    H.styleChipBtn(view.rrgBtnSec, not view.showTickersInRRG, "8 SECTORS", 62)
    H.styleChipBtn(view.rrgBtnAll, view.showTickersInRRG, "+TICKERS", 58)
    local rrgTf = tostring(rrg.tfLabel or (snap.meta and snap.meta.windowKey) or "24H")
    if view.rrgTfPill then
        H.stylePill(view.rrgTfPill, C.COLORS.chipIdle, C.COLORS.border, C.COLORS.textSecondary, rrgTf, 28)
    end
    local rpw = view.rrgPanel:GetWidth() or 540
    local tfW = (view.rrgTfPill and view.rrgTfPill:GetWidth()) or 40
    if rpw < 600 or (rpw - 185 - tfW - 160) < 155 then
        view.rrgPanel._subFs:Hide()
    else
        view.rrgPanel._subFs:SetText("Sector Strength vs Market (AZX=100)")
        view.rrgPanel._subFs:Show()
    end

    view._rrgOpts.activeSector = view.activeSector
    view.rrgPane:Render(rrg, view._rrgOpts)
    H.polishRRGLabels(view, rrg)

    local sectors = rrg.sectors or C.EMPTY_TBL
    for i = 1, C.MAX_RRG_SECTORS do
        local row = view.rrgSecRows[i]
        local ent = sectors[i]
        if ent then
            local q = ent.quadrant or C.EMPTY_TBL
            local isAct = view.activeSector == ent.label
            row._sector = ent.label
            row._entity = ent
            H.setTexSolid(row._bg, isAct and C.COLORS.activeSecBg or C.COLORS.inset)
            H.setTexSolid(row._brd, isAct and C.COLORS.activeSecBrd or C.COLORS.border)
            local ec = ent.color or C.COLORS.pos
            if row._dot.SetVertexColor then row._dot:SetVertexColor(ec[1], ec[2], ec[3], 1.0) end
            row._nameFs:SetText(ent.short or ent.label or "")
            row._quadFs:SetText(q.short or "")
            H.setTextColor(row._quadFs, q.color or C.COLORS.textSecondary)
            row._rsFs:SetText(format("%.1f/%.1f", ent.rsRatio or 100, ent.rsMom or 100))
            row:Show()
        else
            row:Hide()
        end
    end

    if view.showTickersInRRG then
        view.rrgRegimeBox:Hide()
        view.rrgTkrBox:Show()
        local tkrs = rrg.tickers or C.EMPTY_TBL
        for i = 1, C.MAX_RRG_TICKERS do
            local row = view.rrgTkrRows[i]
            local ent = tkrs[i]
            if ent then
                local q = ent.quadrant or C.EMPTY_TBL
                row._sym = ent.id
                row._entity = ent
                H.setTexSolid(row._bg, C.COLORS.inset)
                H.setTexSolid(row._brd, C.COLORS.border)
                local ec = ent.color or C.COLORS.info
                if row._dot.SetVertexColor then row._dot:SetVertexColor(ec[1], ec[2], ec[3], 1.0) end
                row._nameFs:SetText(ent.id or "")
                row._quadFs:SetText(q.short or "")
                H.setTextColor(row._quadFs, q.color or C.COLORS.textSecondary)
                row._rsFs:SetText(format("RS %.1f", ent.rsRatio or 100))
                row._momFs:SetText(format("M %.1f", ent.rsMom or 100))
                row:Show()
            else
                row:Hide()
            end
        end
    else
        view.rrgTkrBox:Hide()
        view.rrgRegimeBox:Show()
        local rmap = rrg.regimeMap or C.EMPTY_TBL
        local lead = rmap.LEADING or C.EMPTY_TBL
        local impr = rmap.IMPROVING or C.EMPTY_TBL
        local weak = rmap.WEAKENING or C.EMPTY_TBL
        local lagg = rmap.LAGGING or C.EMPTY_TBL
        local sideInW = view.rrgRegimeBox:GetWidth() or 126
        if sideInW >= 126 then
            view.rrgSumCounts:SetText(format("|cff34D399%d LEAD|r |cff7DD3FC%d IMP|r |cffFBBF24%d WK|r |cffFB7185%d LAG|r", #lead, #impr, #weak, #lagg))
        else
            view.rrgSumCounts:SetText(format("|cff34D399%dL|r | |cff7DD3FC%dI|r | |cffFBBF24%dW|r | |cffFB7185%dD|r", #lead, #impr, #weak, #lagg))
        end
        local cueA, cueB
        if #impr > 0 then
            cueA = format("|cff7DD3FCWatch:|r %s", H.fmtShortPair(impr))
        elseif #lead > 0 then
            cueA = format("|cff34D399Lead:|r %s", H.fmtShortPair(lead))
        else
            cueA = "|cff7C92ADNo upside leaders|r"
        end
        if #weak > 0 then
            cueB = format("|cffFBBF24Trim:|r %s", H.fmtShortPair(weak))
        elseif #lagg > 0 then
            cueB = format("|cffFB7185Avoid:|r %s", H.fmtShortPair(lagg))
        else
            cueB = "|cff34D399Broad strength|r"
        end
        view.rrgSumCue:SetText(cueA .. "|n" .. cueB)
    end
end

function H.sigStyle(sig)
    if sig == "STRONG BUY" then
        return C.COLORS.posTagBg, C.COLORS.activeSecBrd, C.COLORS.pos, C.COLORS.textMint
    elseif sig == "BUY" or sig == "MOMENTUM BUY" then
        return C.COLORS.posTagBg, C.COLORS.posTagBrd, C.COLORS.pos, C.COLORS.posBright
    elseif sig == "STRONG SELL" then
        return C.COLORS.negTagBg, C.COLORS.negTagBrd, C.COLORS.neg, C.COLORS.negBright
    elseif sig == "SELL" then
        return C.COLORS.negTagBg, C.COLORS.negTagBrd, C.COLORS.neg, C.COLORS.negBright
    elseif sig == "OVERSOLD DIP" then
        return C.COLORS.infoTagBg, C.COLORS.infoTagBrd, C.COLORS.info, C.COLORS.info
    elseif sig == "EXTENDED" then
        return C.COLORS.warnTagBg, C.COLORS.warnTagBrd, C.COLORS.warn, C.COLORS.warnBright
    end
    return C.COLORS.slateTagBg, C.COLORS.slateTagBrd, C.COLORS.slate, C.COLORS.slateLight
end

function H.renderScreener(view, snap)
    local scr = snap and snap.screener
    if not scr or not scr.rows then return end
    local src = scr.rows
    local tfKey = H.activeTechTf(view)
    local winDays = (snap.meta and snap.meta.windowDays) or (snap.breadth and snap.breadth.windowDays) or 7

    -- Detect turnover-ratio mode & compute exact chip counts for active TECH timeframe (zero allocs)
    local turnStk = (scr.relVolMode == "turnover_ratio")
    local counts = view._chipCounts
    counts.ALL, counts.BUY, counts.NEUT, counts.SELL, counts.EVENT = #src, 0, 0, 0, 0
    for i = 1, #src do
        local d = src[i]
        if not turnStk and d.relVolMode == "turnover_ratio" then turnStk = true end
        local bkt = H.rowTechBucket(H.rowTechLabel(d, tfKey))
        if bkt == "BUY" then counts.BUY = counts.BUY + 1
        elseif bkt == "SELL" then counts.SELL = counts.SELL + 1
        else counts.NEUT = counts.NEUT + 1 end
        if H.rowHasEvent(d) then counts.EVENT = counts.EVENT + 1 end
    end
    view._isTurnStkMode = turnStk

    -- Filter chips: ALL | BUY | NEUT | SELL | EVENT
    local prevRight = nil
    for i = #C.FILTER_CHIPS, 1, -1 do
        local def = C.FILTER_CHIPS[i]
        local b = view.scrChips[i]
        local cnt = counts[def.cntKey] or 0
        H.styleChipBtn(b, view.activeFilter == def.key, format("%s %d", def.label, cnt))
        b:ClearAllPoints()
        if prevRight then
            b:SetPoint("RIGHT", prevRight, "LEFT", -4, 0)
        else
            b:SetPoint("RIGHT", view.scrPanel._hdr, "RIGHT", -9, 0)
        end
        prevRight = b
    end
    if prevRight then
        view.scrPanel._subFs:ClearAllPoints()
        view.scrPanel._subFs:SetPoint("LEFT", view.scrPanel._titleFs, "RIGHT", 7, 0)
        view.scrPanel._subFs:SetPoint("RIGHT", prevRight, "LEFT", -6, 0)
    end

    -- Sortable column header labels
    for i = 1, #view.scrColBtns do
        local b = view.scrColBtns[i]
        local col = b._colDef
        local lbl = col.label
        if col.key == "rangePct" then
            lbl = format("%dD RANGE", winDays)
        elseif col.key == "relVol" then
            lbl = turnStk and "DEM/SUP" or "REL VOL"
        elseif col.key == "signal" then
            lbl = format("TECH (%s)", tfKey)
        end
        local isSorted = (view.sortKey == col.key)
        if isSorted then
            local arrow = (view.sortDir == -1) and " |cff38BDF8v|r" or " |cff38BDF8^|r"
            b._txt:SetText(lbl .. arrow)
            H.setTextColor(b._txt, C.COLORS.textSkyLight)
        else
            b._txt:SetText(lbl)
            H.setTextColor(b._txt, C.COLORS.textSecondary)
        end
    end

    local trackedN = (snap.meta and snap.meta.realmItemsTracked) or (snap.breadth and snap.breadth.totalTracked) or 0
    if trackedN > 40 then
        view.scrPanel._subFs:SetText(format("8 Markets | %d Leaders (%s AH Items)", #src, H.fmtComma(trackedN)))
    else
        view.scrPanel._subFs:SetText(format("%d WoW AH Leaders | 8 Markets | Net-5%% Craft ROI", #src))
    end

    -- Shallow copy filtered rows & sort cleanly without mutating cached snapshot (zero allocs)
    local sorted = view._sortBuf
    local af = view.activeFilter or "ALL"
    local n = 0
    for i = 1, #src do
        local d = src[i]
        local okSig
        if af == "ALL" then
            okSig = true
        elseif af == "EVENT" then
            okSig = H.rowHasEvent(d)
        elseif af == "BUY" or af == "NEUT" or af == "SELL" then
            okSig = (H.rowTechBucket(H.rowTechLabel(d, tfKey)) == af)
        else
            okSig = (d.signal == af)
        end
        local okSec = (view.activeSector == nil) or (d.sector == view.activeSector)
        if okSig and okSec then
            n = n + 1
            sorted[n] = d
        end
    end
    for i = n + 1, #sorted do sorted[i] = nil end
    view._scrFilteredCount = n

    H._sortKey = view.sortKey or "chg1d"
    H._sortDir = view.sortDir or -1
    H._sortTf = tfKey
    H._sortTurnStk = turnStk
    tsort(sorted, H.scrSortCmp)

    local maxOff = max(0, n - C.MAX_SCREENER_ROWS)
    local off = H.clamp(view.screenerOffset or 0, 0, maxOff)
    view.screenerOffset = off

    -- Populate 14 visible pooled rows from current scroll offset
    for i = 1, C.MAX_SCREENER_ROWS do
        local r = view.scrRows[i]
        local d = sorted[off + i]
        if d then
            r._rowData = d
            if r.SetAlpha then r:SetAlpha(1.0) end
            if view._hoveredTicker == d.sym then r._hover:Show() else r._hover:Hide() end

            H.setTexSolid(r._secBar, d.sectorColor or C.COLORS.pos)
            r._symFs:SetText(d.sym or "")
            r._secFs:SetText(d.sectorShort or "")
            r._lastFs:SetText(H.fmtGold(d.last))

            local chg = d.chg1d or 0
            local chgCol = chg > 0.05 and C.COLORS.posBright or (chg < -0.05 and C.COLORS.negBright or C.COLORS.textMuted)
            r._chgFs:SetText(H.fmtSigned(chg, 2, "%"))
            H.setTextColor(r._chgFs, chgCol)

            local rvol = (turnStk and d.sellThrough ~= nil) and tonumber(d.sellThrough) or tonumber(d.relVol)
            if rvol == nil or rvol ~= rvol or rvol <= 0 then
                r._rvolFs:SetText("--")
                r._rvolBg:Hide()
                H.setTextColor(r._rvolFs, C.COLORS.textMuted)
            else
                if turnStk and rvol > 10.0 then
                    r._rvolFs:SetText(">10x")
                else
                    r._rvolFs:SetText(format("%.2fx", rvol))
                end
                if rvol >= 1.40 then
                    r._rvolBg:Show()
                    H.setTextColor(r._rvolFs, C.COLORS.infoBright)
                else
                    r._rvolBg:Hide()
                    H.setTextColor(r._rvolFs, C.COLORS.textSecondary)
                end
            end

            -- RSI(14) gauge (<=30 cyan, >=70 amber, >=50 emerald, else slate)
            local rsi = d.rsi14 or 50.0
            local rsiDisp = floor(rsi * 10 + 0.5) / 10.0
            local rsiCol = (rsiDisp >= 70.0) and C.COLORS.warn or ((rsiDisp <= 30.0) and C.COLORS.info or (rsiDisp >= 50.0 and C.COLORS.pos or C.COLORS.slate))
            local rsiW = max(12, (r._rsiBox:GetWidth() or 56) - 2)
            local rsiFillW = max(1, floor(rsiW * H.clamp(rsi / 100.0, 0, 1) + 0.5))
            r._rsiFill:SetWidth(rsiFillW)
            H.setTexSolid(r._rsiFill, rsiCol)
            r._rsiFs:SetText(format("%.1f", rsi))
            H.setTextColor(r._rsiFs, rsiCol)

            -- VS 7D AVG
            local vs7d = (d.vsMarketPct ~= nil) and d.vsMarketPct or (d.vsSma20 or 0)
            r._smaFs:SetText(H.fmtSigned(vs7d, 1, "%"))
            H.setTextColor(r._smaFs, vs7d >= 0 and C.COLORS.posBright or C.COLORS.negBright)

            -- ND Range Bullet Track (higher-contrast rail, 5px IQR band, crisp 7D Avg tick)
            local rngPct = d.rangePct or 50
            local trkW = max(20, r._rngWrap:GetWidth() or 60)
            local trkH = max(8, r._rngWrap:GetHeight() or 10)
            local midY = floor(trkH * 0.5)
            local q25X = floor(trkW * H.clamp((d.q25Pct or 25) / 100.0, 0, 1) + 0.5)
            local q75X = floor(trkW * H.clamp((d.q75Pct or 75) / 100.0, 0, 1) + 0.5)
            r._rngIqr:ClearAllPoints()
            r._rngIqr:SetPoint("LEFT", r._rngWrap, "LEFT", q25X, 0)
            r._rngIqr:SetSize(max(3, q75X - q25X), 5)
            if d.sma20InRange then
                local sx = floor(trkW * H.clamp((d.sma20PosPct or 50) / 100.0, 0.02, 0.98) + 0.5)
                r._rngSma:ClearAllPoints()
                r._rngSma:SetPoint("CENTER", r._rngWrap, "LEFT", sx, 0)
                r._rngSma:SetSize(1.5, 9)
                r._rngSma:Show()
            else
                r._rngSma:Hide()
            end
            local dotX = floor(trkW * H.clamp(rngPct / 100.0, 0.04, 0.96) + 0.5)
            local dotCol = rngPct >= 82 and C.COLORS.pos or (rngPct <= 18 and C.COLORS.neg or C.COLORS.info)
            r._rngRing:ClearAllPoints(); r._rngRing:SetPoint("CENTER", r._rngWrap, "BOTTOMLEFT", dotX, midY)
            r._rngDot:ClearAllPoints(); r._rngDot:SetPoint("CENTER", r._rngWrap, "BOTTOMLEFT", dotX, midY)
            if r._rngDot.SetVertexColor then r._rngDot:SetVertexColor(dotCol[1], dotCol[2], dotCol[3], 1.0) end
            r._rngFs:SetText(format("%d%%", floor(rngPct + 0.5)))

            -- Craft ROI (nil-safe; all cooldowns formatted as +Xg CD; amber 0..5% fee zone; green >=5%)
            local craftTxt, craftCol = H.fmtCraftCell(d)
            r._arbFs:SetText(craftTxt)
            H.setTextColor(r._arbFs, craftCol)

            -- Pure Technical Rating Pill synced to Deep Dive + compact right-edge context badge (* / ^ / !)
            local verdict = H.rowTechLabel(d, tfKey)
            local sBg, sBrd, sDot, sTxt = H.sigStyle(verdict)
            if r._sigBg.SetVertexColor then r._sigBg:SetVertexColor(sBg[1], sBg[2], sBg[3], sBg[4]) end
            if r._sigBrd.SetVertexColor then r._sigBrd:SetVertexColor(sBrd[1], sBrd[2], sBrd[3], sBrd[4]) end
            if r._sigDot.SetVertexColor then r._sigDot:SetVertexColor(sDot[1], sDot[2], sDot[3], 1.0) end
            H.setTextColor(r._sigFs, sTxt)
            local flagStr, flagCol = H.rowCtxBadge(d)
            local pW = r._sigPill:GetWidth() or 96
            local dispVerdict = verdict
            if flagStr and pW < 98 then
                if verdict == "STRONG BUY" then dispVerdict = "S.BUY"
                elseif verdict == "STRONG SELL" then dispVerdict = "S.SELL" end
            end
            r._sigFs:SetText(dispVerdict)
            local estTxtW = #dispVerdict * 4.45
            if flagStr then
                r._sigFlag:SetText(flagStr)
                H.setTextColor(r._sigFlag, flagCol)
                r._sigFlag:Show()
                local availW = max(54, pW - (#flagStr > 1 and 16 or 12))
                local startX = max(5, floor((availW - (4.5 + 3.5 + estTxtW)) * 0.5))
                r._sigDot:ClearAllPoints(); r._sigDot:SetPoint("LEFT", r._sigPill, "LEFT", startX, 0)
                r._sigFs:ClearAllPoints(); r._sigFs:SetPoint("LEFT", r._sigDot, "RIGHT", 3.5, 0); r._sigFs:SetPoint("RIGHT", r._sigFlag, "LEFT", -1, 0)
            else
                r._sigFlag:Hide()
                local startX = max(5, floor((pW - (4.5 + 4 + estTxtW)) * 0.5))
                r._sigDot:ClearAllPoints(); r._sigDot:SetPoint("LEFT", r._sigPill, "LEFT", startX, 0)
                r._sigFs:ClearAllPoints(); r._sigFs:SetPoint("LEFT", r._sigDot, "RIGHT", 4, 0); r._sigFs:SetPoint("RIGHT", r._sigPill, "RIGHT", -4, 0)
            end
            r:Show()
        else
            r:Hide()
        end
    end

    -- Screener Footer (zero-alloc dynamic filtered medians + micro-legend) & Pager
    local chgBuf, rsiBuf, roiBuf = view._medChgBuf, view._medRsiBuf, view._medRoiBuf
    local nChg, nRsi, nRoi = 0, 0, 0
    local sumChg, sumRsi, sumRoi = 0, 0, 0
    for i = 1, n do
        local d = sorted[i]
        local cv = tonumber(d.chg1d)
        if cv ~= nil and cv == cv then
            nChg = nChg + 1
            chgBuf[nChg] = cv
            sumChg = sumChg + cv
        end
        local rv = tonumber(d.rsi14)
        if rv ~= nil and rv == rv then
            nRsi = nRsi + 1
            rsiBuf[nRsi] = rv
            sumRsi = sumRsi + rv
        end
        if d.craftIsLive and (not H.isCooldownRow(d)) and d.craftArbPct ~= nil then
            local av = tonumber(d.craftArbPct)
            if av ~= nil and av == av then
                nRoi = nRoi + 1
                roiBuf[nRoi] = av
                sumRoi = sumRoi + av
            end
        end
    end
    local medChg = H.medianInPlace(chgBuf, nChg)
    local medRsi = H.medianInPlace(rsiBuf, nRsi)
    local medRoi = H.medianInPlace(roiBuf, nRoi)
    if medChg == nil and n == #src and scr.medianChg1d ~= nil then medChg = scr.medianChg1d end
    if medRoi == nil and n == #src and scr.medianRoi ~= nil then medRoi = scr.medianRoi end
    view._scrMedChg = medChg
    view._scrMeanChg = nChg > 0 and (sumChg / nChg) or nil
    view._scrMedRsi = medRsi
    view._scrMeanRsi = nRsi > 0 and (sumRsi / nRsi) or nil
    view._scrMedRoi = medRoi
    view._scrMeanRoi = nRoi > 0 and (sumRoi / nRoi) or nil
    view._scrRoiCount = nRoi

    local cHex = medChg ~= nil and (medChg >= 0 and "34D399" or "FB7185") or "7C92AD"
    local cTxt = medChg ~= nil and H.fmtSigned(medChg, 2, "%") or "--"
    local rTxt = medRsi ~= nil and format("%.1f", medRsi) or "--"
    local arbTxt, aHex
    if medRoi == nil then
        arbTxt, aHex = "--", "7C92AD"
    else
        arbTxt = H.fmtSigned(medRoi, 1, "%")
        aHex = medRoi >= 5.0 and "34D399" or (medRoi > 0 and "FBBF24" or "FB7185")
    end
    view.scrFtLeft:SetText(format(
        "MED 1D: |cff%s%s|r | RSI: |cffEBF1F8%s|r | MED ROI: |cff%s%s|r",
        cHex, cTxt, rTxt, aHex, arbTxt
    ))
    local endIdx = min(n, off + C.MAX_SCREENER_ROWS)
    local startIdx = n > 0 and (off + 1) or 0
    view.scrPagerLbl:SetText(format("%d-%d/%d", startIdx, endIdx, n))
    local showPager = (n > C.MAX_SCREENER_ROWS)
    view.scrPagerPrev:SetShown(showPager)
    view.scrPagerLbl:SetShown(showPager)
    view.scrPagerNext:SetShown(showPager)
    H.styleChipBtn(view.scrPagerPrev, false, "<", 18)
    H.styleChipBtn(view.scrPagerNext, false, ">", 18)
    if view.scrPagerPrev.SetAlpha then view.scrPagerPrev:SetAlpha(off > 0 and 1.0 or 0.40) end
    if view.scrPagerNext.SetAlpha then view.scrPagerNext:SetAlpha(off < maxOff and 1.0 or 0.40) end
    if view.activeSector then
        view.scrFtRight:Hide()
        local txt = format("FILTER: %s (clear)", view.activeSector:upper())
        view.scrClearBtn._txt:SetText(txt)
        view.scrClearBtn:SetWidth(max(115, floor(#txt * 5.2)))
        view.scrClearBtn:Show()
        view.scrPagerNext:ClearAllPoints()
        view.scrPagerNext:SetPoint("RIGHT", view.scrClearBtn, "LEFT", -8, 0)
    else
        view.scrClearBtn:Hide()
        view.scrFtRight:SetText("|cff38BDF8*|r Event | |cffFFE173^|r Conflict | |cffFCD34D!|r Guard")
        view.scrFtRight:Show()
        view.scrPagerNext:ClearAllPoints()
        view.scrPagerNext:SetPoint("RIGHT", view.scrFtRight, "LEFT", -8, 0)
    end
end

function H.renderCorrelation(view, snap)
    local corr = snap and snap.correlation
    if not corr then return end

    local activeWk = H.normCorrWin(corr.windowKey or view.corrWinKey or "24H")
    local activeMode = corr.mode or view.corrMode or "sectors"
    local isHr
    if corr.isHourly ~= nil then
        isHr = (corr.isHourly == true)
    else
        isHr = (activeWk == "24H")
    end
    local freqStr = isHr and "Hourly" or "Daily"
    local modeStr = activeMode == "sectors" and "8 Sectors" or "8 Items"
    local sampN = tonumber(corr.sampleReturns) or 0
    local cpw = view.corrPanel:GetWidth() or 780
    local shrinkTag = (corr.rankDeficient and cpw >= 720) and " | Low-N Shrink" or ""
    if sampN > 0 then
        view.corrPanel._subFs:SetText(format("%s %s | %s | n=%d%s", activeWk, freqStr, modeStr, sampN, shrinkTag))
    else
        view.corrPanel._subFs:SetText(format("%s %s | %s", activeWk, freqStr, modeStr))
    end
    local allDup = (corr.allDupOf7d == true)
    for i = 1, #view.corrWinBtns do
        local b = view.corrWinBtns[i]
        local isAct = (b._winKey == activeWk)
        H.styleChipBtn(b, isAct, b._winKey, 29)
        if b.SetAlpha then
            b:SetAlpha((b._winKey == "ALL" and allDup and not isAct) and 0.62 or 1.0)
        end
    end
    for i = 1, #view.corrModeBtns do
        local b = view.corrModeBtns[i]
        H.styleChipBtn(b, b._modeKey == activeMode, (b._modeKey == "sectors") and "SECTORS" or "ITEMS", 45)
    end

    view.corrPane:Render(corr, view._corrOpts)

    -- 3 KPI Boxes (colored by diversification thresholds)
    local avgRho = corr.avgRho or 0
    local pc1 = corr.pc1VarPct or 0
    local effBets = corr.effBets or 0
    view.corrKpis[1]._val:SetText(H.fmtSigned(avgRho, 2, ""))
    H.setTextColor(view.corrKpis[1]._val, H.corrKpiColor(1, avgRho))
    view.corrKpis[2]._val:SetText(format("%.1f%%", pc1))
    H.setTextColor(view.corrKpis[2]._val, H.corrKpiColor(2, pc1))
    view.corrKpis[3]._val:SetText(format("%.1f", effBets))
    H.setTextColor(view.corrKpis[3]._val, H.corrKpiColor(3, effBets))

    -- Top 3 Positive Co-Movement
    local tPos = corr.topPos or C.EMPTY_TBL
    for i = 1, C.MAX_CORR_PAIRS do
        local rw = view.corrPosRows[i]
        local p = tPos[i]
        if p then
            local rv = p.r or 0
            rw._names:SetText(format("%s / %s", p.a or "", p.b or ""))
            local tw = max(16, rw._track:GetWidth() or 80)
            rw._fill:SetWidth(max(2, floor(tw * H.clamp(abs(rv), 0, 1) + 0.5)))
            H.setTexSolid(rw._fill, rv >= 0 and C.COLORS.pos or C.COLORS.neg)
            H.setTextColor(rw._val, rv >= 0 and C.COLORS.posBright or C.COLORS.negBright)
            rw._val:SetText(H.fmtSigned(rv, 2, ""))
            rw:Show()
        else
            rw:Hide()
        end
    end

    -- Top 3 Opposite Movers / Least Linked
    local tNeg = corr.topNeg or C.EMPTY_TBL
    local n1r = (tNeg[1] and tNeg[1].r) or 0
    view.corrNegHdr:SetText(n1r >= -0.10 and "LEAST LINKED" or "OPPOSITE MOVERS (HEDGES)")
    for i = 1, C.MAX_CORR_PAIRS do
        local rw = view.corrNegRows[i]
        local p = tNeg[i]
        if p then
            local rv = p.r or 0
            rw._names:SetText(format("%s / %s", p.a or "", p.b or ""))
            local tw = max(16, rw._track:GetWidth() or 80)
            rw._fill:SetWidth(max(2, floor(tw * H.clamp(abs(rv), 0, 1) + 0.5)))
            H.setTexSolid(rw._fill, rv < 0 and C.COLORS.neg or C.COLORS.slate)
            H.setTextColor(rw._val, rv < 0 and C.COLORS.negBright or C.COLORS.slateLight)
            rw._val:SetText(H.fmtSigned(rv, 2, ""))
            rw:Show()
        else
            rw:Hide()
        end
    end

    -- Plain-English Gold Split action cue (regime-aware, replaces PCA jargon)
    local p1 = tPos[1]
    local n1 = tNeg[1]
    local p1a, p1b, p1r = (p1 and p1.a) or "CONS", (p1 and p1.b) or "HERB", (p1 and p1.r) or 0
    local n1a, n1b = (n1 and n1.a) or "HERB", (n1 and n1.b) or "ELEM"
    local pHex = p1r >= 0.50 and "FB7185" or (p1r >= 0.25 and "FBBF24" or "34D399")
    local nHex = n1r < -0.10 and "34D399" or "7DD3FC"
    local intro
    if pc1 > 50.0 or effBets < 3.0 then
        intro = format("Realm-wide wave (%.0f%% sync, %.1f/8 bets).", pc1, effBets)
        H.setTexSolid(view.corrRiskBox._brd, C.COLORS.warnTagBrd)
    elseif effBets >= 4.0 then
        intro = format("Well spread (%.1f/8 bets).", effBets)
        H.setTexSolid(view.corrRiskBox._brd, C.COLORS.riskBrd)
    else
        intro = format("Moderate link (%.1f/8 bets).", effBets)
        H.setTexSolid(view.corrRiskBox._brd, C.COLORS.infoTagBrd)
    end
    local pairCue
    if n1r < -0.10 then
        pairCue = format("; pair |cffEBF1F8%s|r with |cffEBF1F8%s|r (|cff%s%s|r) to smooth dips.", n1a, n1b, nHex, H.fmtSigned(n1r, 2, ""))
    else
        pairCue = format("; |cffEBF1F8%s+%s|r (|cff%s%s|r) is the least linked pair.", n1a, n1b, nHex, H.fmtSigned(n1r, 2, ""))
    end
    if p1r < 0.25 then
        if n1r < -0.10 then
            view.corrRiskFs:SetText(format(
                "|cffEBF1F8Gold Split:|r %s No tight pairs (max |cffEBF1F8%s+%s|r |cff%s%s|r)%s",
                intro, p1a, p1b, pHex, H.fmtSigned(p1r, 2, ""), pairCue
            ))
        else
            view.corrRiskFs:SetText(format(
                "|cffEBF1F8Gold Split:|r %s No tight pairs (max |cffEBF1F8%s+%s|r |cff%s%s|r); gold spreads cleanly across all 8 markets.",
                intro, p1a, p1b, pHex, H.fmtSigned(p1r, 2, "")
            ))
        end
    else
        view.corrRiskFs:SetText(format(
            "|cffEBF1F8Gold Split:|r %s Don't double-bet |cffEBF1F8%s+%s|r (|cff%s%s|r)%s",
            intro, p1a, p1b, pHex, H.fmtSigned(p1r, 2, ""), pairCue
        ))
    end
end

---------------------------------------------------------------------------------------------------
-- 7. Responsive Layout Engine (Works Cleanly from 1020x560 to 1600x960+)
---------------------------------------------------------------------------------------------------
function H.layoutBreadthCards(view, innerW, ribbonH, gapX)
    local availW = innerW - gapX * 4
    local x = 0
    for i = 1, 5 do
        local cw = (i == 5) and (innerW - x) or floor(availW * C.CARD_WEIGHTS[i] + 0.5)
        local c = view.cards[i]
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", view.ribbon, "TOPLEFT", x, 0)
        c:SetSize(cw, ribbonH)
        x = x + cw + gapX

        if i == 1 or i == 2 then
            c._barWrap:ClearAllPoints()
            c._barWrap:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, i == 1 and 21 or 22)
            c._barWrap:SetSize(max(40, cw - 20), i == 1 and 8 or 6)
            if i == 2 then
                local halfW = max(40, floor((cw - 24) * 0.49))
                c._subL:SetWidth(halfW)
                c._subR:SetWidth(halfW)
            end
        elseif i == 3 then
            local rowY = C.SMA_ROW_Y
            for ri = 1, 2 do
                local rw = c._rows[ri]
                rw.frame:ClearAllPoints()
                rw.frame:SetPoint("TOPLEFT", c, "TOPLEFT", 10, rowY[ri])
                rw.frame:SetSize(max(60, cw - 20), 14)
                local tw = max(24, cw - 20 - 62 - 74 - 8)
                rw.track:ClearAllPoints()
                rw.track:SetPoint("LEFT", rw.frame, "LEFT", 62, 0)
                rw.track:SetSize(tw, 7)
            end
        elseif i == 4 then
            local gH = min(56, ribbonH - 22)
            local gW = H.clamp(floor(cw * 0.34), 68, 82)
            c._gauge:ClearAllPoints()
            c._gauge:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 8, 4)
            c._gauge:SetSize(gW, gH)
            c._minLbl:ClearAllPoints()
            c._minLbl:SetPoint("CENTER", c._gauge, "BOTTOMLEFT", 8, 10)
            c._maxLbl:ClearAllPoints()
            c._maxLbl:SetPoint("CENTER", c._gauge, "BOTTOMRIGHT", -8, 10)

            local tx = 12 + gW
            local rMaxW = max(60, cw - tx - 8)
            c._score:ClearAllPoints(); c._score:SetPoint("TOPLEFT", c, "TOPLEFT", tx, -24)
            c._vixLine:ClearAllPoints(); c._vixLine:SetPoint("TOPLEFT", c, "TOPLEFT", tx, -45); c._vixLine:SetWidth(rMaxW)
            c._regLine:ClearAllPoints(); c._regLine:SetPoint("TOPLEFT", c, "TOPLEFT", tx, -59); c._regLine:SetWidth(rMaxW)
        elseif i == 5 then
            local mW = H.clamp(floor(cw * 0.38), 72, 96)
            local mH = min(40, ribbonH - 34)
            c._mini:ClearAllPoints()
            c._mini:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -9, 7)
            c._mini:SetSize(mW, mH)
            local leftMaxW = max(80, cw - mW - 22)
            c._sub1:SetWidth(leftMaxW)
            c._sub2:SetWidth(leftMaxW)
        end
    end
end

function H.layoutLeftColumn(view, padX, wsTop, leftW, wsH, gapY)
    local tmH = floor((wsH - gapY) * 0.455)
    local rrgH = wsH - gapY - tmH

    -- Sector Performance Treemap
    view.tmPanel:ClearAllPoints()
    view.tmPanel:SetPoint("TOPLEFT", view.frame, "TOPLEFT", padX, -wsTop)
    view.tmPanel:SetSize(leftW, tmH)
    local tmBodyW = max(80, leftW - 2)
    local tmBodyH = max(80, tmH - 30)
    view.tmPane:ClearAllPoints()
    view.tmPane:SetPoint("TOPLEFT", view.tmPanel._body, "TOPLEFT", 0, 0)
    view.tmPane:SetSize(tmBodyW, tmBodyH)

    -- Relative Rotation Graph (RRG)
    view.rrgPanel:ClearAllPoints()
    view.rrgPanel:SetPoint("TOPLEFT", view.frame, "TOPLEFT", padX, -(wsTop + tmH + gapY))
    view.rrgPanel:SetSize(leftW, rrgH)
    view.rrgPanel._titleFs:SetText(leftW < 450 and "ROTATION GRAPH (RRG)" or "RELATIVE ROTATION GRAPH (RRG)")
    if leftW < 600 then view.rrgPanel._subFs:Hide() else view.rrgPanel._subFs:Show() end

    local rrgBodyW = max(120, leftW - 2)
    local rrgBodyH = max(120, rrgH - 30)
    local sideW = H.clamp(floor(rrgBodyW * 0.275), 136, 160)
    local chartW = max(120, rrgBodyW - sideW)

    view.rrgChartWrap:ClearAllPoints()
    view.rrgChartWrap:SetPoint("TOPLEFT", view.rrgPanel._body, "TOPLEFT", 0, 0)
    view.rrgChartWrap:SetSize(chartW, rrgBodyH)

    local rrgPaneH = max(80, rrgBodyH - 26)
    view.rrgPane:ClearAllPoints()
    view.rrgPane:SetPoint("TOPLEFT", view.rrgChartWrap, "TOPLEFT", 0, -12)
    view.rrgPane:SetSize(chartW, rrgPaneH)
    view.rrgXAxisLbl:ClearAllPoints()
    view.rrgXAxisLbl:SetPoint("BOTTOM", view.rrgChartWrap, "BOTTOM", 10, 3)
    view.rrgYAxisLbl:ClearAllPoints()
    view.rrgYAxisLbl:SetPoint("TOPLEFT", view.rrgChartWrap, "TOPLEFT", 8, -3)

    -- Crisp 1px institutional frame around the 4 RRG quadrants (matches CreateRRGPane padL=34,padR=12,padB=24,padT=12)
    local bTop, bBot, bLef, bRig = view.rrgPlotBrds[1], view.rrgPlotBrds[2], view.rrgPlotBrds[3], view.rrgPlotBrds[4]
    local pL, pR, pB, pT = 34, 12, 24, 12
    local pW = max(60, chartW - pL - pR)
    local pH = max(60, rrgPaneH - pB - pT)
    bTop:ClearAllPoints(); bTop:SetPoint("BOTTOMLEFT", view.rrgPane, "BOTTOMLEFT", pL, pB + pH); bTop:SetSize(pW, 1)
    bBot:ClearAllPoints(); bBot:SetPoint("BOTTOMLEFT", view.rrgPane, "BOTTOMLEFT", pL, pB);      bBot:SetSize(pW, 1)
    bLef:ClearAllPoints(); bLef:SetPoint("BOTTOMLEFT", view.rrgPane, "BOTTOMLEFT", pL, pB);      bLef:SetSize(1, pH)
    bRig:ClearAllPoints(); bRig:SetPoint("BOTTOMLEFT", view.rrgPane, "BOTTOMLEFT", pL + pW, pB); bRig:SetSize(1, pH + 1)

    view.rrgSide:ClearAllPoints()
    view.rrgSide:SetPoint("TOPRIGHT", view.rrgPanel._body, "TOPRIGHT", 0, 0)
    view.rrgSide:SetSize(sideW, rrgBodyH)

    local noteH = 26
    local padS = 7
    local innerSW = sideW - padS * 2
    local secTopY = 20
    local availMid = max(140, rrgBodyH - secTopY - noteH - 8)
    local secGap = 2
    local nRegReserve = availMid > 215 and 58 or 50
    local secRowH = H.clamp(floor((availMid - nRegReserve - secGap * (C.MAX_RRG_SECTORS - 1)) / C.MAX_RRG_SECTORS), 13, 22)
    for i = 1, C.MAX_RRG_SECTORS do
        local row = view.rrgSecRows[i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", view.rrgSide, "TOPLEFT", padS, -(secTopY + (i - 1) * (secRowH + secGap)))
        row:SetSize(innerSW, secRowH)
    end

    local afterSecY = secTopY + C.MAX_RRG_SECTORS * secRowH + (C.MAX_RRG_SECTORS - 1) * secGap + 5
    local midBoxH = max(48, rrgBodyH - afterSecY - noteH - 6)
    local regH = H.clamp(midBoxH, 48, 62)
    view.rrgRegimeBox:ClearAllPoints()
    view.rrgRegimeBox:SetPoint("TOPLEFT", view.rrgSide, "TOPLEFT", padS, -afterSecY)
    view.rrgRegimeBox:SetSize(innerSW, regH)

    view.rrgTkrBox:ClearAllPoints()
    view.rrgTkrBox:SetPoint("TOPLEFT", view.rrgSide, "TOPLEFT", padS, -afterSecY)
    view.rrgTkrBox:SetSize(innerSW, midBoxH)
    local tRowH = H.clamp(floor((midBoxH - 18) / 3) - 2, 20, 29)
    for i = 1, C.MAX_RRG_TICKERS do
        local row = view.rrgTkrRows[i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", view.rrgTkrBox, "TOPLEFT", 0, -(14 + (i - 1) * (tRowH + 2)))
        row:SetSize(innerSW, tRowH)
    end

    view.rrgNoteSep:ClearAllPoints()
    view.rrgNoteSep:SetPoint("BOTTOMLEFT", view.rrgSide, "BOTTOMLEFT", padS, noteH + 3)
    view.rrgNoteSep:SetSize(innerSW, 1)
    view.rrgNote1:ClearAllPoints(); view.rrgNote1:SetPoint("BOTTOMLEFT", view.rrgSide, "BOTTOMLEFT", padS, 15)
    view.rrgNote2:ClearAllPoints(); view.rrgNote2:SetPoint("BOTTOMLEFT", view.rrgSide, "BOTTOMLEFT", padS, 5)
end

function H.layoutRightColumn(view, rightX, wsTop, rightW, wsH, gapY)
    local scrH = floor((wsH - gapY) * 0.575)
    local corrH = wsH - gapY - scrH

    -- Quantitative Market Screener
    view.scrPanel:ClearAllPoints()
    view.scrPanel:SetPoint("TOPLEFT", view.frame, "TOPLEFT", rightX, -wsTop)
    view.scrPanel:SetSize(rightW, scrH)
    if rightW < 645 then view.scrPanel._subFs:Hide() else view.scrPanel._subFs:Show() end

    local scrBodyW = max(300, rightW - 2)
    local scrBodyH = max(200, scrH - 30)
    local theadH, footerH = 22, 20

    view.scrThead:ClearAllPoints()
    view.scrThead:SetPoint("TOPLEFT", view.scrPanel._body, "TOPLEFT", 0, 0)
    view.scrThead:SetSize(scrBodyW, theadH)

    local colX, colW = view._colX, view._colW
    local cx = 0
    for i = 1, #C.SCREENER_COLS do
        local w = (i == #C.SCREENER_COLS) and (scrBodyW - cx) or floor(scrBodyW * C.SCREENER_COLS[i].ratio + 0.5)
        colX[i] = cx
        colW[i] = w
        local b = view.scrColBtns[i]
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", view.scrThead, "TOPLEFT", cx, 0)
        b:SetSize(w, theadH)
        cx = cx + w
    end

    local rowsH = max(140, scrBodyH - theadH - footerH)
    local rowH = max(15, floor(rowsH / C.MAX_SCREENER_ROWS))
    view.scrRowsWrap:ClearAllPoints()
    view.scrRowsWrap:SetPoint("TOPLEFT", view.scrPanel._body, "TOPLEFT", 0, -theadH)
    view.scrRowsWrap:SetSize(scrBodyW, rowsH)

    local pillH = min(16, max(12, rowH - 5))
    for i = 1, C.MAX_SCREENER_ROWS do
        local r = view.scrRows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", view.scrRowsWrap, "TOPLEFT", 0, -(i - 1) * rowH)
        r:SetSize(scrBodyW, rowH)

        r._secBar:ClearAllPoints(); r._secBar:SetPoint("LEFT", r, "LEFT", colX[1] + 9, 0)
        r._symFs:ClearAllPoints(); r._symFs:SetPoint("LEFT", r, "LEFT", colX[1] + 17, 0); r._symFs:SetWidth(42)
        r._secFs:ClearAllPoints(); r._secFs:SetPoint("LEFT", r, "LEFT", colX[1] + 60, 0); r._secFs:SetWidth(max(24, colW[1] - 64))

        r._lastFs:ClearAllPoints(); r._lastFs:SetPoint("RIGHT", r, "LEFT", colX[2] + colW[2] - 5, 0); r._lastFs:SetWidth(colW[2] - 8)
        r._chgFs:ClearAllPoints(); r._chgFs:SetPoint("RIGHT", r, "LEFT", colX[3] + colW[3] - 5, 0); r._chgFs:SetWidth(colW[3] - 8)

        r._rvolFs:ClearAllPoints(); r._rvolFs:SetPoint("RIGHT", r, "LEFT", colX[4] + colW[4] - 8, 0); r._rvolFs:SetWidth(colW[4] - 10)
        r._rvolBg:ClearAllPoints(); r._rvolBg:SetPoint("RIGHT", r, "LEFT", colX[4] + colW[4] - 4, 0); r._rvolBg:SetSize(min(38, colW[4] - 6), min(15, rowH - 4))

        -- RSI(14) bar + value (generous gutter after REL VOL, crisp ~6px gap before value)
        local rsiValW = 24
        local rsiBarW = max(24, colW[5] - rsiValW - 24)
        r._rsiFs:ClearAllPoints(); r._rsiFs:SetPoint("RIGHT", r, "LEFT", colX[5] + colW[5] - 5, 0); r._rsiFs:SetWidth(rsiValW)
        r._rsiBox:ClearAllPoints(); r._rsiBox:SetPoint("RIGHT", r._rsiFs, "LEFT", -6, 0); r._rsiBox:SetSize(rsiBarW, 9)
        local innerRsiW = max(10, rsiBarW - 2)
        r._rsiOs:ClearAllPoints(); r._rsiOs:SetPoint("TOPLEFT", r._rsiBox, "TOPLEFT", 1, -1); r._rsiOs:SetSize(floor(innerRsiW * 0.30), 7)
        r._rsiOb:ClearAllPoints(); r._rsiOb:SetPoint("TOPRIGHT", r._rsiBox, "TOPRIGHT", -1, -1); r._rsiOb:SetSize(floor(innerRsiW * 0.30), 7)
        r._rsiFill:ClearAllPoints(); r._rsiFill:SetPoint("TOPLEFT", r._rsiBox, "TOPLEFT", 1, -1); r._rsiFill:SetHeight(7)
        r._rsiT30:ClearAllPoints(); r._rsiT30:SetPoint("TOPLEFT", r._rsiBox, "TOPLEFT", 1 + floor(innerRsiW * 0.30), -1); r._rsiT30:SetHeight(7)
        r._rsiT70:ClearAllPoints(); r._rsiT70:SetPoint("TOPLEFT", r._rsiBox, "TOPLEFT", 1 + floor(innerRsiW * 0.70), -1); r._rsiT70:SetHeight(7)

        r._smaFs:ClearAllPoints(); r._smaFs:SetPoint("RIGHT", r, "LEFT", colX[6] + colW[6] - 5, 0); r._smaFs:SetWidth(colW[6] - 8)

        -- ND Range bullet slider + pct
        local rngValW = 28
        local rngBarW = max(26, colW[7] - rngValW - 14)
        r._rngFs:ClearAllPoints(); r._rngFs:SetPoint("RIGHT", r, "LEFT", colX[7] + colW[7] - 5, 0); r._rngFs:SetWidth(rngValW)
        r._rngWrap:ClearAllPoints(); r._rngWrap:SetPoint("RIGHT", r._rngFs, "LEFT", -5, 0); r._rngWrap:SetSize(rngBarW, 10)
        r._rngRail:ClearAllPoints(); r._rngRail:SetPoint("LEFT", r._rngWrap, "LEFT", 0, 0); r._rngRail:SetSize(rngBarW, 4)

        r._arbFs:ClearAllPoints(); r._arbFs:SetPoint("RIGHT", r, "LEFT", colX[8] + colW[8] - 5, 0); r._arbFs:SetWidth(colW[8] - 8)

        -- Quant Signal Pill
        local pillW = min(106, max(82, colW[9] - 8))
        r._sigPill:ClearAllPoints()
        r._sigPill:SetPoint("CENTER", r, "LEFT", colX[9] + floor(colW[9] * 0.5), 0)
        r._sigPill:SetSize(pillW, pillH)
        r._sigDot:ClearAllPoints(); r._sigDot:SetPoint("LEFT", r._sigPill, "LEFT", 7, 0)
        r._sigFs:ClearAllPoints(); r._sigFs:SetPoint("LEFT", r._sigDot, "RIGHT", 4, 0)
        r._sigFs:SetPoint("RIGHT", r._sigPill, "RIGHT", -4, 0)
    end

    view.scrFooter:ClearAllPoints()
    view.scrFooter:SetPoint("BOTTOMLEFT", view.scrPanel._body, "BOTTOMLEFT", 0, 0)
    view.scrFooter:SetSize(scrBodyW, footerH)
    if view.scrFtLeftHit then
        view.scrFtLeftHit:SetWidth(min(240, max(120, scrBodyW - 250)))
    end
    view.scrPagerNext:ClearAllPoints()
    view.scrPagerNext:SetPoint("RIGHT", view.scrFtRight, "LEFT", -8, 0)
    view.scrPagerLbl:ClearAllPoints()
    view.scrPagerLbl:SetPoint("RIGHT", view.scrPagerNext, "LEFT", -2, 0)
    view.scrPagerPrev:ClearAllPoints()
    view.scrPagerPrev:SetPoint("RIGHT", view.scrPagerLbl, "LEFT", -2, 0)

    -- 8x8 Market Correlation Matrix
    view.corrPanel:ClearAllPoints()
    view.corrPanel:SetPoint("TOPLEFT", view.frame, "TOPLEFT", rightX, -(wsTop + scrH + gapY))
    view.corrPanel:SetSize(rightW, corrH)
    view.corrPanel._titleFs:SetText(rightW < 580 and "CORRELATION (8x8)" or "MARKET CORRELATION (8x8)")
    if rightW < 635 then view.corrPanel._subFs:Hide() else view.corrPanel._subFs:Show() end

    local cBodyW = max(300, rightW - 2)
    local cBodyH = max(140, corrH - 30)
    local cSideW = H.clamp(floor(cBodyW * 0.345), 216, 286)
    local cMatW = max(180, cBodyW - cSideW)

    view.corrMatWrap:ClearAllPoints()
    view.corrMatWrap:SetPoint("TOPLEFT", view.corrPanel._body, "TOPLEFT", 0, 0)
    view.corrMatWrap:SetSize(cMatW, cBodyH)
    view.corrPane:ClearAllPoints()
    view.corrPane:SetPoint("TOPLEFT", view.corrMatWrap, "TOPLEFT", 6, -4)
    view.corrPane:SetSize(max(160, cMatW - 12), max(120, cBodyH - 8))

    view.corrSide:ClearAllPoints()
    view.corrSide:SetPoint("TOPRIGHT", view.corrPanel._body, "TOPRIGHT", 0, 0)
    view.corrSide:SetSize(cSideW, cBodyH)

    local sPad = 10
    local sInW = cSideW - sPad * 2
    local kpiGap = 5
    local kpiW = floor((sInW - kpiGap * 2) / 3)
    local kpiH = H.clamp(floor(cBodyH * 0.165), 32, 42)
    for i = 1, 3 do
        local box = view.corrKpis[i]
        local bw = (i == 3) and (sInW - (kpiW + kpiGap) * 2) or kpiW
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", view.corrSide, "TOPLEFT", sPad + (i - 1) * (kpiW + kpiGap), -8)
        box:SetSize(bw, kpiH)
        if box._lbl and box._lbl.SetWidth then box._lbl:SetWidth(max(30, bw - 8)) end
    end

    local y = 8 + kpiH + 9
    local pairRowH = H.clamp(floor((cBodyH - kpiH - 86) / 6), 12, 17)
    local trkW = max(24, sInW - 76 - 36 - 10)

    view.corrPosHdr:ClearAllPoints()
    view.corrPosHdr:SetPoint("TOPLEFT", view.corrSide, "TOPLEFT", sPad, -y)
    y = y + 13
    for i = 1, C.MAX_CORR_PAIRS do
        local rw = view.corrPosRows[i]
        rw:ClearAllPoints(); rw:SetPoint("TOPLEFT", view.corrSide, "TOPLEFT", sPad, -y); rw:SetSize(sInW, pairRowH)
        rw._track:ClearAllPoints(); rw._track:SetPoint("LEFT", rw, "LEFT", 80, 0); rw._track:SetSize(trkW, 5)
        y = y + pairRowH
    end

    y = y + 7
    view.corrNegHdr:ClearAllPoints()
    view.corrNegHdr:SetPoint("TOPLEFT", view.corrSide, "TOPLEFT", sPad, -y)
    y = y + 13
    for i = 1, C.MAX_CORR_PAIRS do
        local rw = view.corrNegRows[i]
        rw:ClearAllPoints(); rw:SetPoint("TOPLEFT", view.corrSide, "TOPLEFT", sPad, -y); rw:SetSize(sInW, pairRowH)
        rw._track:ClearAllPoints(); rw._track:SetPoint("LEFT", rw, "LEFT", 80, 0); rw._track:SetSize(trkW, 5)
        y = y + pairRowH
    end

    y = y + 7
    local riskH = max(34, cBodyH - y - 8)
    view.corrRiskBox:ClearAllPoints()
    view.corrRiskBox:SetPoint("TOPLEFT", view.corrSide, "TOPLEFT", sPad, -y)
    view.corrRiskBox:SetSize(sInW, riskH)
    H.applyFont(view.corrRiskFs, riskH < 44 and 7.5 or 8.0, "regular")
end

---------------------------------------------------------------------------------------------------
-- 8. Public Contract Methods (Prototype) & Factory M.Create
---------------------------------------------------------------------------------------------------
function Proto:GetFrame()
    return self.frame
end

function Proto:Show()
    if self.frame then self.frame:Show() end
    if self._dirty or not self._snap then
        self:Render()
    end
end

function Proto:Hide()
    H.cleanupOnHide(self)
    if self.frame then self.frame:Hide() end
end

function Proto:IsShown()
    return self.frame and self.frame:IsShown() or false
end

function Proto:Layout(w, h)
    local fw = tonumber(w) or (self.frame and self.frame.GetWidth and tonumber(self.frame:GetWidth())) or self._w or 1360
    local fh = tonumber(h) or (self.frame and self.frame.GetHeight and tonumber(self.frame:GetHeight())) or self._h or 780
    fw = max(760, floor(fw + 0.5))
    fh = max(460, floor(fh + 0.5))
    self._w, self._h = fw, fh

    self._inLayout = true
    self.frame:SetSize(fw, fh)

    local padX, padY, gapX, gapY = 8, 6, 8, 8
    local innerW = fw - padX * 2
    local ribbonH = H.clamp(floor(fh * 0.108), 78, 88)

    self.ribbon:ClearAllPoints()
    self.ribbon:SetPoint("TOPLEFT", self.frame, "TOPLEFT", padX, -padY)
    self.ribbon:SetSize(innerW, ribbonH)
    H.layoutBreadthCards(self, innerW, ribbonH, gapX)

    local wsTop = padY + ribbonH + gapY
    local wsH = max(320, fh - wsTop - padY)
    local leftW = floor((innerW - gapX) * 0.415)
    local rightW = innerW - gapX - leftW
    local rightX = padX + leftW + gapX

    H.layoutLeftColumn(self, padX, wsTop, leftW, wsH, gapY)
    H.layoutRightColumn(self, rightX, wsTop, rightW, wsH, gapY)

    self._inLayout = false
    if self._snap then
        self:Render()
    end
end

function Proto:SetData(corrWinKey, showTickersInRRG, snapshotOpts)
    if corrWinKey ~= nil then
        local norm = H.normCorrWin(corrWinKey)
        self.corrWinKey = norm
        self.corrWindow = norm
        self._lastCorrWin = norm
    end
    if showTickersInRRG ~= nil then
        self.showTickersInRRG = (showTickersInRRG == true)
    end
    if snapshotOpts ~= nil then
        self.snapshotOpts = snapshotOpts
    end
    self._dirty = true
    if self.frame and self.frame:IsShown() then
        self:Render()
    end
end

function Proto:Render()
    local mdl = H.model()
    if not mdl or type(mdl.BuildView2Snapshot) ~= "function" then return end
    local winKey = self.corrWinKey
    if self.corrWindow and self.corrWindow ~= self._lastCorrWin then
        winKey = self.corrWindow
    elseif self.corrWinKey and self.corrWinKey ~= self._lastCorrWin then
        winKey = self.corrWinKey
    end
    winKey = H.normCorrWin(winKey)
    self.corrWinKey = winKey
    self.corrWindow = winKey
    self._lastCorrWin = winKey

    local baseOpts = self.snapshotOpts
    if not baseOpts and self.opts and type(self.opts.getSnapshotOpts) == "function" then
        local ok, res = pcall(self.opts.getSnapshotOpts)
        if ok and type(res) == "table" then baseOpts = res end
    end
    local snapOpts = self._callOpts
    snapOpts.econKey = baseOpts and (baseOpts.econKey or baseOpts.econ or baseOpts.economy) or nil
    snapOpts.now = baseOpts and baseOpts.now or nil
    snapOpts.corrMode = self.corrMode or "sectors"
    snapOpts.corrWindow = winKey
    local snap = mdl.BuildView2Snapshot(winKey, self.showTickersInRRG, snapOpts)
    if not snap then return end
    self._snap = snap
    self._dirty = false

    H.renderBreadth(self, snap)
    H.renderTreemap(self, snap)
    H.renderRRG(self, snap)
    H.renderScreener(self, snap)
    H.renderCorrelation(self, snap)
end

function Proto:Invalidate()
    self._snap = nil
    self.snapshotOpts = nil
    self._dirty = true
    local mdl = H.model()
    if mdl and type(mdl.Invalidate) == "function" then
        mdl.Invalidate()
    end
end

function Proto:GetSnapshot()
    return self._snap
end

function H.onRootSizeChanged(frame, w, h)
    local view = frame._view
    if not view or view._inLayout then return end
    local nw, nh = tonumber(w) or 0, tonumber(h) or 0
    if nw >= 200 and nh >= 200 and (abs(nw - (view._w or 0)) > 1 or abs(nh - (view._h or 0)) > 1) then
        view:Layout(nw, nh)
    end
end

function M.Create(parent, opts)
    opts = type(opts) == "table" and opts or {}
    local f = CreateFrame("Frame", nil, parent)
    local bg = H.mkSolid(f, C.COLORS.canvas, "BACKGROUND", 0)
    bg:SetAllPoints(f)

    local view = setmetatable({
        frame = f,
        opts = opts,
        corrWinKey = "24H",
        corrWindow = "24H",
        _lastCorrWin = "24H",
        corrMode = "sectors",
        showTickersInRRG = false,
        snapshotOpts = nil,
        activeFilter = "ALL",
        activeSector = nil,
        screenerOffset = 0,
        _scrFilteredCount = 0,
        _callOpts = {},
        _tmOpts = {},
        _rrgOpts = {},
        _gaugeOpts = {},
        _corrOpts = {},
        _colX = {},
        _colW = {},
        _rrgScratch = { pLen = {}, headIdx = {}, dx = {}, dy = {}, sx1 = {}, sy1 = {}, sx2 = {}, sy2 = {}, plX = {}, plY = {}, plW = {}, plH = {} },
        sortKey = "chg1d",
        sortDir = -1,
        _focusedTicker = "TITAN",
        _hoveredTicker = nil,
        _lastTmSym = nil,
        _lastTmAt = 0,
        _sortBuf = {},
        _medChgBuf = {},
        _medRsiBuf = {},
        _medRoiBuf = {},
        _chipCounts = {},
        _tipRows = { { "", "", nil }, { "", "", nil }, { "", "", nil }, { "", "", nil }, { "", "", nil }, { "", "", nil } },
        _isTurnStkMode = false,
        _snap = nil,
        _dirty = true,
        _inLayout = false,
        _w = 1360,
        _h = 780,
    }, Proto)
    f._view = view

    H.buildBreadthRibbon(view)
    H.buildTreemapPanel(view)
    H.buildRRGPanel(view)
    H.buildScreenerPanel(view)
    H.buildCorrPanel(view)

    f:SetScript("OnSizeChanged", H.onRootSizeChanged)
    f:SetScript("OnHide", H.onRootHide)
    view._cleanupOnHide = H.cleanupOnHide

    local pw = parent and parent.GetWidth and tonumber(parent:GetWidth()) or 0
    local ph = parent and parent.GetHeight and tonumber(parent:GetHeight()) or 0
    if pw >= 760 and ph >= 460 then
        view:Layout(pw, ph)
    else
        view:Layout(1360, 780)
    end
    return view
end

return M
