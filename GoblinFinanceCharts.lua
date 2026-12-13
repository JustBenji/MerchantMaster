-- Goblin Finance Pooled Chart & Institutional Visualization Library (Pure ASCII Lua 5.1)
-- Strictly pooled reusable WoW Frame/Texture/Line/FontString renderers.
-- No per-frame tick scripts, zero runtime frame/region allocations on Render(), pure ASCII.
local addonName, ns = ...

local Charts = {}
ns.GoblinFinanceCharts = Charts

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local sqrt, pi, sin, cos = math.sqrt, math.pi, math.sin, math.cos
local atan2 = math.atan2
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local ipairs, pairs, tsort = ipairs, pairs, table.sort
local unpack = unpack or table.unpack

local C = {
    ASSET_ROOT = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\goblin_finance\\",
    APPLE_ROOT = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\apple\\",
    MAX_BARS = 65,
    MAX_SPARK_SEGS = 128,
    MAX_CANDLE_HGRID = 8,
    MAX_CANDLE_VGRID = 10,
    MAX_PIVOT_BLOCKS = 6,
    MAX_PIVOT_LEVELS = 5,
    MAX_MACD_CROSSES = 16,
    MAX_RRG_ENTITIES = 12,
    MAX_RRG_TRAIL = 36,
    MAX_RRG_DOTS = 12,
    MAX_TM_SECTORS = 8,
    MAX_TM_TILES = 36,
    MAX_CORR_N = 8,
    MAX_DEPTH_LEVELS = 12,
    MAX_DEPTH_POOL = 64,
    COLORS = {
        bgCanvas      = { 0.039, 0.051, 0.071, 1.00 }, -- #0A0D12
        bgCard        = { 0.051, 0.067, 0.090, 1.00 }, -- #0D1117
        bgCardAlt     = { 0.075, 0.090, 0.133, 1.00 }, -- #131722
        bgAxis        = { 0.082, 0.098, 0.141, 1.00 }, -- #151924
        bgPillDark    = { 0.075, 0.090, 0.133, 0.96 },
        border        = { 0.118, 0.149, 0.204, 1.00 }, -- #1E2634
        borderStrong  = { 0.165, 0.212, 0.294, 1.00 }, -- #2A364B
        borderGold    = { 0.961, 0.620, 0.043, 0.88 }, -- #F59E0B
        up            = { 0.000, 0.753, 0.529, 1.00 }, -- #00C087
        upTv          = { 0.149, 0.651, 0.604, 1.00 }, -- #26A69A
        upDark        = { 0.106, 0.388, 0.361, 1.00 }, -- #1B635C
        down          = { 0.965, 0.275, 0.365, 1.00 }, -- #F6465D
        downTv        = { 0.937, 0.325, 0.314, 1.00 }, -- #EF5350
        downDark      = { 0.522, 0.196, 0.208, 1.00 }, -- #853235
        neutral       = { 0.580, 0.639, 0.722, 1.00 }, -- #94A3B8
        amber         = { 0.961, 0.620, 0.043, 1.00 }, -- #F59E0B
        gold          = { 0.965, 0.765, 0.263, 1.00 }, -- #F6C343
        sky           = { 0.220, 0.741, 0.973, 1.00 }, -- #38BDF8
        cobalt        = { 0.161, 0.384, 1.000, 1.00 }, -- #2962FF
        indigo        = { 0.506, 0.549, 0.973, 1.00 }, -- #818CF8
        purple        = { 0.769, 0.651, 1.000, 1.00 }, -- #C4A6FF (>= 8.9:1 on dark card)
        purpleBright  = { 0.847, 0.706, 0.996, 1.00 }, -- #D8B4FE (>= 10.8:1 on dark card)
        magenta       = { 0.910, 0.475, 0.976, 1.00 }, -- #E879F9
        orange        = { 1.000, 0.596, 0.000, 1.00 }, -- #FF9800
        bbBlue        = { 0.498, 0.635, 0.788, 1.00 }, -- #7FA2C9
        textPrimary   = { 0.945, 0.961, 0.976, 1.00 }, -- #F1F5F9
        textSecondary = { 0.580, 0.639, 0.722, 1.00 }, -- #94A3B8
        textMuted     = { 0.510, 0.569, 0.659, 1.00 }, -- #8291A8 (>= 3.37:1 even at 0.70 dimmed pane alpha)
        grid          = { 0.580, 0.639, 0.722, 0.10 },
        gridStrong    = { 0.306, 0.376, 0.471, 0.65 },
        crosshair     = { 0.886, 0.910, 0.941, 0.38 },
        white         = { 1.000, 1.000, 1.000, 1.00 },
        black         = { 0.030, 0.050, 0.070, 1.00 },
        sliderTrack   = { 0.114, 0.153, 0.220, 1.00 },
        sliderIqr     = { 0.380, 0.480, 0.620, 0.55 },
        lastUpBg      = { 0.063, 0.490, 0.427, 1.00 },
        lastDnBg      = { 0.722, 0.173, 0.212, 1.00 },
        volUpBg       = { 0.110, 0.310, 0.290, 1.00 },
        volDnBg       = { 0.350, 0.140, 0.160, 1.00 },
        oscStochBg    = { 0.080, 0.230, 0.320, 1.00 },
        oscRsiBg      = { 0.250, 0.170, 0.440, 1.00 },
        macdPillBg    = { 0.110, 0.210, 0.470, 1.00 },
        tmSecBg       = { 0.043, 0.063, 0.094, 1.00 },
        tmHdrBg       = { 0.078, 0.114, 0.169, 1.00 },
        corrDiagBg    = { 0.078, 0.153, 0.212, 1.00 },
        corrDiagTxt   = { 0.369, 0.918, 0.831, 1.00 },
        corrNegHiTxt  = { 1.000, 0.940, 0.950, 1.00 },
        corrNegMidTxt = { 0.890, 0.720, 0.760, 1.00 },
        pivR2Border   = { 1.000, 0.440, 0.260, 1.00 },
        pivR2Txt      = { 1.000, 0.700, 0.620, 1.00 },
        pivResBg      = { 0.270, 0.120, 0.150, 1.00 },
        pivR1Txt      = { 1.000, 0.620, 0.610, 1.00 },
        pivPBg        = { 0.260, 0.210, 0.100, 1.00 },
        pivPTxt       = { 1.000, 0.880, 0.510, 1.00 },
        pivSupBg      = { 0.090, 0.240, 0.220, 1.00 },
        pivSupTxt     = { 0.450, 0.930, 0.880, 1.00 },
    },
    EMPTY_TBL = {},
    DEFAULT_CANDLE_VIS = { bb = true, sma20 = true, ema50 = true, vwap = true, ema9 = true, ema21 = true, sma50 = true, pivots = true },
    RRG_RADII = { 24, 34, 46, 60, 74, 88 },
}

C.RRG_ANG = {}
C.RRG_COS = {}
C.RRG_SIN = {}
for ai = 0, 23 do
    local ang = (ai / 24.0) * pi * 2.0
    C.RRG_ANG[ai] = ang
    C.RRG_COS[ai] = cos(ang)
    C.RRG_SIN[ai] = sin(ang)
end

C.PIV_KEYS_HIST = {
    { "R1", C.COLORS.downTv },
    { "P",  C.COLORS.gold },
    { "S1", C.COLORS.upTv },
}
C.PIV_KEYS_HIST_NO_S1 = {
    { "R1", C.COLORS.downTv },
    { "P",  C.COLORS.gold },
}

Charts.COLORS = C.COLORS
Charts.ASSET_ROOT = C.ASSET_ROOT

local H = {}

do
    local p = (ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.line_soft)
        or (C.APPLE_ROOT .. "line_soft.tga")
    if type(p) == "string" and not p:lower():match("%.tga$") and not p:lower():match("%.blp$") then
        p = p .. ".tga"
    end
    C.LINE_SOFT_TEX = p
    Charts.LINE_SOFT_TEX = p
end

---------------------------------------------------------------------------------------------------
-- 1. Core Formatting, Scale, Color, Font, 9-Slice & Line Primitives
---------------------------------------------------------------------------------------------------
function Charts.AssetPath(filename)
    if type(filename) ~= "string" or filename == "" then
        return C.ASSET_ROOT .. "card_r6_fill.tga"
    end
    if filename:find("\\", 1, true) or filename:find("/", 1, true) then
        return filename
    end
    return C.ASSET_ROOT .. filename
end

function Charts.FormatGold(val, decimals, signed)
    local n = tonumber(val)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "--" end
    local d = decimals ~= nil and decimals or 2
    local prefix = (signed and n > 0.0005) and "+" or ""
    return prefix .. format("%." .. tostring(d) .. "fg", n)
end

function Charts.FormatPct(val, decimals, signed)
    local n = tonumber(val)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "--" end
    local d = decimals ~= nil and decimals or 2
    local prefix = (signed ~= false and n > 0.0005) and "+" or ""
    return prefix .. format("%." .. tostring(d) .. "f%%", n)
end

function Charts.FormatCompact(val)
    local n = tonumber(val) or 0
    local av = abs(n)
    local sign = n < 0 and "-" or ""
    if av >= 1000000 then
        return format("%s%.2fM", sign, av / 1000000)
    elseif av >= 1000 then
        return format("%s%.1fK", sign, av / 1000)
    end
    return format("%s%d", sign, floor(av + 0.5))
end

function Charts.ComputeBarGeometry(plotL, plotR, padR, n, maxStepX)
    local pad = padR or 22
    local count = max(1, tonumber(n) or 1)
    local availW = max(20, (plotR - plotL) - pad - 4)
    local cap = tonumber(maxStepX) or 40
    local rawStep = availW / count
    local stepX = min(rawStep, cap)
    local usedW = stepX * count
    local startX = (plotR - pad) - usedW
    local candleW = max(3, min(22, floor(stepX * 0.66)))
    local barW = max(3, min(20, floor(stepX * 0.62)))
    return startX, stepX, candleW, barW, usedW, availW
end

function Charts.NiceTicks(minV, maxV, count, outBuf)
    local lo = tonumber(minV) or 0
    local hi = tonumber(maxV) or 1
    local span = hi - lo
    local ticks = type(outBuf) == "table" and outBuf or {}
    if span <= 1e-9 then
        ticks[1] = lo
        for i = 2, #ticks do ticks[i] = nil end
        return ticks
    end
    local target = max(2, tonumber(count) or 5)
    local rough = span / target
    local mag = 10 ^ floor(math.log(rough) / math.log(10))
    local norm = rough / mag
    local niceNorm
    if norm <= 1.15 then niceNorm = 1
    elseif norm <= 1.75 then niceNorm = 1.5
    elseif norm <= 2.3 then niceNorm = 2
    elseif norm <= 3.5 then niceNorm = 2.5
    elseif norm <= 7.0 then niceNorm = 5
    else niceNorm = 10 end
    local step = niceNorm * mag
    local start = ceil(lo / step) * step
    local n = 0
    local v = start
    local guard = 0
    while v <= hi + step * 1e-4 and guard < 32 do
        n = n + 1
        ticks[n] = floor(v * 1000000 + 0.5) / 1000000
        v = v + step
        guard = guard + 1
    end
    for i = n + 1, #ticks do ticks[i] = nil end
    return ticks
end

function H.putPt(buf, pool, idx, x, y)
    local pt = pool[idx]
    if not pt then
        pt = { x = x, y = y }
        pool[idx] = pt
    else
        pt.x = x
        pt.y = y
    end
    buf[idx] = pt
end

function H.trimBuf(buf, len)
    for i = len + 1, #buf do
        buf[i] = nil
    end
end

function H.preallocPts(count)
    local pool = {}
    for i = 1, count do
        pool[i] = { x = 0, y = 0 }
    end
    return pool
end

function H.unpackCol(col, fb, alphaOverride)
    local c = type(col) == "table" and col or fb or C.COLORS.white
    local a = (alphaOverride ~= nil) and alphaOverride or ((c[4] ~= nil) and c[4] or 1)
    return c[1] or 1, c[2] or 1, c[3] or 1, a
end
Charts.UnpackCol = H.unpackCol

function H.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end
Charts.Clamp = H.clamp

function Charts.SetSolid(tex, col, alphaOverride, fb)
    if not tex then return end
    if col == nil and fb == nil then return end
    local r, g, b, a = H.unpackCol(col, fb, alphaOverride)
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a)
    elseif tex.SetTexture then
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        if tex.SetVertexColor then tex:SetVertexColor(r, g, b, a) end
    end
end

function Charts.SetTextColor(fs, col, alphaOverride, fb)
    if not fs or not fs.SetTextColor then return end
    if col == nil and fb == nil then return end
    local r, g, b, a = H.unpackCol(col, fb, alphaOverride)
    fs:SetTextColor(r, g, b, a)
end

function Charts.MakeFS(parent, size, weight, justifyH, col, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    Charts.ApplyFont(fs, size or 10, weight or "regular")
    if fs.SetJustifyH and justifyH then fs:SetJustifyH(justifyH) end
    if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if col then Charts.SetTextColor(fs, col) end
    return fs
end

function Charts.MakeSolid(parent, col, layer, sublevel, alphaOverride, fb)
    local tx = parent:CreateTexture(nil, layer or "ARTWORK", nil, sublevel or 1)
    Charts.SetSolid(tx, col, alphaOverride, fb)
    return tx
end

function Charts.AddCommas(intStr)
    local out = intStr
    local k
    while true do
        out, k = out:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return out
end

function Charts.FormatInt(val, nilFallback, nanFallback)
    local raw = tonumber(val)
    if raw == nil then return nilFallback or "0" end
    if raw ~= raw or raw == math.huge or raw == -math.huge then
        return nanFallback or nilFallback or "--"
    end
    local n = floor(abs(raw) + 0.5)
    if n == 0 then return "0" end
    local out = Charts.AddCommas(format("%.0f", n))
    return (raw < 0) and ("-" .. out) or out
end

function Charts.FormatAdaptiveGold(v)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return "--" end
    local an = abs(n)
    if an > 0 and an < 0.05 then
        if an < 0.00005 then n = 0 end
        return format("%.4fg", n)
    elseif an > 0 and an < 0.25 then
        if an < 0.0005 then n = 0 end
        return format("%.3fg", n)
    end
    if an < 0.005 then n = 0 end
    return format("%.2fg", n)
end

function Charts.FormatSigned(v, dec, suffix)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return "--" end
    local d = dec ~= nil and dec or 2
    if abs(n) < (0.5 * (10 ^ (-d))) then n = 0 end
    local sign = n > 0 and "+" or ""
    return sign .. format("%." .. tostring(d) .. "f", n) .. (suffix or "")
end

function Charts.CreatePillTextures(frame, bgLayer, bgSub, brdLayer, brdSub)
    local bg = frame:CreateTexture(nil, bgLayer or "BACKGROUND", nil, bgSub or 1)
    bg:SetAllPoints(frame)
    if bg.SetTexture then bg:SetTexture(Charts.AssetPath("pill_r4_fill.tga")) end
    local brd = frame:CreateTexture(nil, brdLayer or bgLayer or "BORDER", nil, brdSub or ((bgSub or 1) + 1))
    brd:SetAllPoints(frame)
    if brd.SetTexture then brd:SetTexture(Charts.AssetPath("pill_r4_stroke.tga")) end
    return bg, brd
end

function H.frameSize(frame, defW, defH)
    local w = (frame and frame.GetWidth and tonumber(frame:GetWidth())) or 0
    local h = (frame and frame.GetHeight and tonumber(frame:GetHeight())) or 0
    if w < 10 then w = defW or 320 end
    if h < 10 then h = defH or 160 end
    return w, h
end

function Charts.ApplyFont(fs, size, weight, flags)
    if not fs then return end
    local theme = ns.Theme
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(fs, size or 10, weight or "regular", flags)
        return
    end
    if fs.SetFont then
        local fontPath = _G.STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF"
        fs:SetFont(fontPath, size or 10, flags or "")
    end
    if fs.SetShadowOffset then fs:SetShadowOffset(0, 0) end
end

function H.setTextColor(fs, col, alphaOverride)
    if not fs or not fs.SetTextColor then return end
    local r, g, b, a = H.unpackCol(col, C.COLORS.textPrimary)
    fs:SetTextColor(r, g, b, alphaOverride ~= nil and alphaOverride or a)
end

function H.setTexSolid(tex, col, alphaOverride)
    if not tex then return end
    local r, g, b, a = H.unpackCol(col, C.COLORS.white)
    local aa = alphaOverride ~= nil and alphaOverride or a
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, aa)
    elseif tex.SetTexture then
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        if tex.SetVertexColor then tex:SetVertexColor(r, g, b, aa) end
    end
end

function H.placeRect(tex, parent, x, y, w, h, col, alphaOverride)
    if not tex then return end
    tex:ClearAllPoints()
    tex:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, y)
    tex:SetSize(max(1, w), max(1, h))
    if col then H.setTexSolid(tex, col, alphaOverride) end
    tex:Show()
end

function H.createLineObj(parent, layer, sublevel)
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

function H.createLinePool(parent, count, layer, sublevel)
    local pool = {}
    for i = 1, count do
        pool[i] = H.createLineObj(parent, layer, sublevel)
    end
    return pool
end

function H.createTexPool(parent, count, layer, sublevel, texPath)
    local pool = {}
    for i = 1, count do
        local tx = parent:CreateTexture(nil, layer or "ARTWORK", nil, sublevel or 1)
        if texPath and tx.SetTexture then tx:SetTexture(texPath) end
        tx:Hide()
        pool[i] = tx
    end
    return pool
end

function H.createTextPool(parent, count, size, weight, justifyH, layer)
    local pool = {}
    for i = 1, count do
        local fs = parent:CreateFontString(nil, layer or "OVERLAY")
        Charts.ApplyFont(fs, size or 9, weight or "regular")
        if fs.SetJustifyH and justifyH then fs:SetJustifyH(justifyH) end
        if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
        fs:Hide()
        pool[i] = fs
    end
    return pool
end

function H.hidePool(pool, fromIdx)
    if not pool then return end
    for i = (fromIdx or 1), #pool do
        if pool[i] and pool[i].Hide then pool[i]:Hide() end
    end
end

-- SetLine: WoW CreateLine + SetStartPoint/SetEndPoint with Texture rotation/rect fallback.
-- Axis-aligned lines stay razor-sharp with solid SetColorTexture + exact thickness;
-- diagonal data lines use bilinear-feathered line_soft.tga + SetVertexColor + 1.22x thickness.
function Charts.SetLine(lineObj, parent, x1, y1, x2, y2, thickness, r, g, b, a)
    if not lineObj or not parent then return end
    if type(r) == "table" then
        local col = r
        local aOv = g
        r, g, b, a = col[1] or 1, col[2] or 1, col[3] or 1, aOv ~= nil and aOv or (col[4] ~= nil and col[4] or 1)
    else
        r = r or 1; g = g or 1; b = b or 1; a = a ~= nil and a or 1
    end
    local thick = max(1, tonumber(thickness) or 1.5)
    local dx = (x2 or 0) - (x1 or 0)
    local dy = (y2 or 0) - (y1 or 0)
    local isAxis = (abs(dx) < 0.35 or abs(dy) < 0.35)
    local isLine = (lineObj._isLine ~= false) and (lineObj.SetStartPoint ~= nil) and (lineObj.SetEndPoint ~= nil)
        and (lineObj._isLine == true or lineObj._type == "Line"
            or (lineObj.GetObjectType ~= nil and lineObj:GetObjectType() == "Line")
            or (lineObj._isLine == nil and lineObj._id == nil))

    if isLine then
        local useSoft = (not isAxis) and (lineObj.SetTexture ~= nil) and (lineObj.SetVertexColor ~= nil)
        local effThick = useSoft and (thick * 1.22) or thick
        if lineObj._gfThick ~= effThick and lineObj.SetThickness then
            lineObj:SetThickness(effThick)
            lineObj._gfThick = effThick
        end
        if useSoft then
            if lineObj._gfLineMode ~= "soft" then
                lineObj:SetTexture(C.LINE_SOFT_TEX)
                lineObj._gfLineMode = "soft"
            end
            lineObj:SetVertexColor(r, g, b, a)
        elseif lineObj.SetColorTexture then
            if lineObj._gfLineMode == "soft" and lineObj.SetVertexColor then
                lineObj:SetVertexColor(1, 1, 1, 1)
            end
            lineObj:SetColorTexture(r, g, b, a)
            lineObj._gfLineMode = "solid"
        elseif lineObj.SetVertexColor then
            if lineObj._gfLineMode ~= "white8" and lineObj.SetTexture then
                lineObj:SetTexture("Interface\\Buttons\\WHITE8x8")
                lineObj._gfLineMode = "white8"
            end
            lineObj:SetVertexColor(r, g, b, a)
        end
        lineObj:SetStartPoint("BOTTOMLEFT", parent, x1, y1)
        lineObj:SetEndPoint("BOTTOMLEFT", parent, x2, y2)
        lineObj:Show()
    else
        local len = sqrt(dx * dx + dy * dy)
        local cx = (x1 + x2) * 0.5
        local cy = (y1 + y2) * 0.5
        local useSoft = (not isAxis) and (lineObj.SetRotation ~= nil) and (len >= 1)
            and (lineObj.SetTexture ~= nil) and (lineObj.SetVertexColor ~= nil)
        lineObj:ClearAllPoints()
        if lineObj.SetRotation and len >= 1 then
            lineObj:SetSize(max(1, len), useSoft and (thick * 1.22) or thick)
            lineObj:SetPoint("CENTER", parent, "BOTTOMLEFT", cx, cy)
            lineObj:SetRotation(atan2(dy, dx))
        else
            local w = max(thick, abs(dx))
            local h = max(thick, abs(dy))
            lineObj:SetSize(w, h)
            lineObj:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", min(x1, x2), min(y1, y2))
            if lineObj.SetRotation then lineObj:SetRotation(0) end
        end
        if useSoft then
            if lineObj._gfLineMode ~= "soft" then
                lineObj:SetTexture(C.LINE_SOFT_TEX)
                lineObj._gfLineMode = "soft"
            end
            lineObj:SetVertexColor(r, g, b, a)
        elseif lineObj.SetColorTexture then
            if lineObj._gfLineMode == "soft" and lineObj.SetVertexColor then
                lineObj:SetVertexColor(1, 1, 1, 1)
            end
            lineObj:SetColorTexture(r, g, b, a)
            lineObj._gfLineMode = "solid"
        elseif lineObj.SetTexture then
            if lineObj._gfLineMode ~= "white8" then
                lineObj:SetTexture("Interface\\Buttons\\WHITE8x8")
                lineObj._gfLineMode = "white8"
            end
            if lineObj.SetVertexColor then lineObj:SetVertexColor(r, g, b, a) end
        end
        lineObj:Show()
    end
end

-- Zero-allocation pooled Fritsch-Carlson (1980) monotone cubic Hermite curve subdivision.
-- Module-level scratch tables and dual preallocated output pools eliminate per-redraw GC churn
-- while strictly clamping every emitted point (including n<=2, out[1], and dx<=1e-6) to [minY, maxY].
H._scClean = {}
H._scCleanPool = H.preallocPts(C.MAX_BARS + 8)
H._scH = {}
H._scD = {}
H._scM = {}
H._scOutA = {}
H._scOutPoolA = H.preallocPts(C.MAX_BARS * 4 + 4)
H._scOutB = {}
H._scOutPoolB = H.preallocPts(C.MAX_BARS * 4 + 4)
H._scBufPools = setmetatable({}, { __mode = "k" })

function H.emitCurvePt(out, pool, idx, x, y)
    if pool then
        H.putPt(out, pool, idx, x, y)
        return
    end
    local pt = out[idx]
    if type(pt) == "table" then
        pt.x = x
        pt.y = y
    else
        out[idx] = { x = x, y = y }
    end
end

function H.smoothCurvePoints(pts, steps, minY, maxY, outBuf, outPool)
    local out = type(outBuf) == "table" and outBuf or H._scOutA
    local pool = type(outPool) == "table" and outPool or nil
    if not pool then
        if out == H._scOutA then
            pool = H._scOutPoolA
        elseif out == H._scOutB then
            pool = H._scOutPoolB
        else
            pool = H._scBufPools[out]
            if not pool then
                pool = {}
                H._scBufPools[out] = pool
            end
        end
    end
    if type(pts) ~= "table" then
        H.trimBuf(out, 0)
        return out
    end
    if minY ~= nil and (type(minY) ~= "number" or minY ~= minY or minY == math.huge or minY == -math.huge) then minY = nil end
    if maxY ~= nil and (type(maxY) ~= "number" or maxY ~= maxY or maxY == math.huge or maxY == -math.huge) then maxY = nil end

    local n = #pts
    local clean = H._scClean
    local cleanPool = H._scCleanPool
    local cn = 0
    for i = 1, n do
        local pt = pts[i]
        if type(pt) == "table" then
            local px, py = tonumber(pt.x), tonumber(pt.y)
            if px and py and px == px and py == py
                and px ~= math.huge and px ~= -math.huge
                and py ~= math.huge and py ~= -math.huge then
                cn = cn + 1
                H.putPt(clean, cleanPool, cn, px, py)
            end
        end
    end
    if cn == 0 then
        H.trimBuf(out, 0)
        return out
    end
    if cn <= 2 then
        for i = 1, cn do
            local cy = clean[i].y
            if minY ~= nil and cy < minY then cy = minY end
            if maxY ~= nil and cy > maxY then cy = maxY end
            H.emitCurvePt(out, pool, i, clean[i].x, cy)
        end
        H.trimBuf(out, cn)
        return out
    end

    local st = max(1, min(6, floor(tonumber(steps) or (cn <= 24 and 4 or 3))))
    local h, d, m = H._scH, H._scD, H._scM
    for i = 1, cn - 1 do
        local dx = clean[i + 1].x - clean[i].x
        h[i] = dx
        d[i] = (dx > 1e-6) and ((clean[i + 1].y - clean[i].y) / dx) or 0
    end
    m[1] = d[1]
    m[cn] = d[cn - 1]
    for i = 2, cn - 1 do
        local dp, dn = d[i - 1], d[i]
        if dp * dn <= 0 then
            m[i] = 0
        else
            local w1 = 2 * h[i] + h[i - 1]
            local w2 = h[i] + 2 * h[i - 1]
            local denom = (w1 / dp) + (w2 / dn)
            m[i] = (abs(denom) > 1e-12) and ((w1 + w2) / denom) or 0
        end
    end
    for i = 1, cn - 1 do
        local di = d[i]
        if abs(di) < 1e-9 then
            m[i], m[i + 1] = 0, 0
        else
            local a = m[i] / di
            local b = m[i + 1] / di
            if a < 0 then a = 0; m[i] = 0 end
            if b < 0 then b = 0; m[i + 1] = 0 end
            local sq = a * a + b * b
            if sq > 9 then
                local tau = 3 / sqrt(sq)
                m[i] = tau * a * di
                m[i + 1] = tau * b * di
            end
        end
    end

    local yFirst = clean[1].y
    if minY ~= nil and yFirst < minY then yFirst = minY end
    if maxY ~= nil and yFirst > maxY then yFirst = maxY end
    local outN = 1
    H.emitCurvePt(out, pool, 1, clean[1].x, yFirst)

    for i = 1, cn - 1 do
        local p0, p1 = clean[i], clean[i + 1]
        local dx = h[i]
        local y0, y1 = p0.y, p1.y
        local segLo, segHi = min(y0, y1), max(y0, y1)
        if dx <= 1e-6 then
            local cy = y1
            if minY ~= nil and cy < minY then cy = minY end
            if maxY ~= nil and cy > maxY then cy = maxY end
            outN = outN + 1
            H.emitCurvePt(out, pool, outN, p1.x, cy)
        else
            for s = 1, st do
                local t = s / st
                local t2 = t * t
                local t3 = t2 * t
                local sy = (2 * t3 - 3 * t2 + 1) * y0 + (t3 - 2 * t2 + t) * dx * m[i]
                    + (-2 * t3 + 3 * t2) * y1 + (t3 - t2) * dx * m[i + 1]
                if sy < segLo then sy = segLo elseif sy > segHi then sy = segHi end
                if minY ~= nil and sy < minY then sy = minY end
                if maxY ~= nil and sy > maxY then sy = maxY end
                outN = outN + 1
                H.emitCurvePt(out, pool, outN, p0.x + t * dx, sy)
            end
        end
    end
    H.trimBuf(out, outN)
    return out
end

Charts.SmoothCurvePoints = H.smoothCurvePoints
Charts.SubdivideMonotoneCubic = H.smoothCurvePoints

-- Parametric 2D monotone cubic smoothing for non-monotonic XY curves (RRG comet trails).
H._s2dXs, H._s2dXsPool = {}, H.preallocPts(C.MAX_RRG_DOTS + 2)
H._s2dYs, H._s2dYsPool = {}, H.preallocPts(C.MAX_RRG_DOTS + 2)
H._s2dOut, H._s2dOutPool = {}, H.preallocPts(C.MAX_RRG_TRAIL + 4)

function H.smoothCurvePoints2D(pts, steps, minX, maxX, minY, maxY, outBuf, outPool)
    local out = type(outBuf) == "table" and outBuf or H._s2dOut
    local pool = (out == H._s2dOut) and H._s2dOutPool or outPool
    if type(pts) ~= "table" then
        H.trimBuf(out, 0)
        return out
    end
    local n = #pts
    if n == 0 then
        H.trimBuf(out, 0)
        return out
    end
    if n <= 2 then
        local cnt = 0
        for i = 1, n do
            local p = pts[i]
            if type(p) == "table" then
                local px, py = tonumber(p.x), tonumber(p.y)
                if px and py and px == px and py == py then
                    if minX ~= nil and px < minX then px = minX end
                    if maxX ~= nil and px > maxX then px = maxX end
                    if minY ~= nil and py < minY then py = minY end
                    if maxY ~= nil and py > maxY then py = maxY end
                    cnt = cnt + 1
                    H.emitCurvePt(out, pool, cnt, px, py)
                end
            end
        end
        H.trimBuf(out, cnt)
        return out
    end
    local xs, ys = H._s2dXs, H._s2dYs
    local tAcc = 0
    H.putPt(xs, H._s2dXsPool, 1, 0, pts[1].x)
    H.putPt(ys, H._s2dYsPool, 1, 0, pts[1].y)
    for i = 2, n do
        local dx = pts[i].x - pts[i - 1].x
        local dy = pts[i].y - pts[i - 1].y
        tAcc = tAcc + max(1.0, sqrt(dx * dx + dy * dy))
        H.putPt(xs, H._s2dXsPool, i, tAcc, pts[i].x)
        H.putPt(ys, H._s2dYsPool, i, tAcc, pts[i].y)
    end
    H.trimBuf(xs, n)
    H.trimBuf(ys, n)
    local sx = H.smoothCurvePoints(xs, steps, minX, maxX, H._scOutA, H._scOutPoolA)
    local sy = H.smoothCurvePoints(ys, steps, minY, maxY, H._scOutB, H._scOutPoolB)
    local m = min(#sx, #sy)
    for i = 1, m do
        H.emitCurvePt(out, pool, i, sx[i].y, sy[i].y)
    end
    H.trimBuf(out, m)
    return out
end

function H.drawPolyline(pool, parent, pts, thickness, col, alphaOverride)
    if not pool or not pts then return 0 end
    local r, g, b, a = H.unpackCol(col, C.COLORS.sky)
    local aa = alphaOverride ~= nil and alphaOverride or a
    local used = 0
    local maxSeg = #pool
    for i = 1, #pts - 1 do
        local p0, p1 = pts[i], pts[i + 1]
        if p0 and p1 and p0.x and p0.y and p1.x and p1.y and used < maxSeg then
            used = used + 1
            Charts.SetLine(pool[used], parent, p0.x, p0.y, p1.x, p1.y, thickness, r, g, b, aa)
        end
    end
    H.hidePool(pool, used + 1)
    return used
end

---------------------------------------------------------------------------------------------------
-- 2. Pooled 9-Slice Surface & CreateCard(parent, opts)
---------------------------------------------------------------------------------------------------
function Charts.CreateNineSlice(owner, texPath, cornerSize, layer, sublevel, col, isStroke)
    local c = max(2, floor(tonumber(cornerSize) or 6))
    local A, B = 0.25, 0.75
    local function mk(u0, u1, v0, v1)
        local tx = owner:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
        if tx.SetTexture then tx:SetTexture(texPath) end
        if tx.SetTexCoord then tx:SetTexCoord(u0, u1, v0, v1) end
        return tx
    end
    local tl = mk(0, A, 0, A); tl:SetSize(c, c); tl:SetPoint("TOPLEFT", owner, "TOPLEFT", 0, 0)
    local tr = mk(B, 1, 0, A); tr:SetSize(c, c); tr:SetPoint("TOPRIGHT", owner, "TOPRIGHT", 0, 0)
    local bl = mk(0, A, B, 1); bl:SetSize(c, c); bl:SetPoint("BOTTOMLEFT", owner, "BOTTOMLEFT", 0, 0)
    local br = mk(B, 1, B, 1); br:SetSize(c, c); br:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", 0, 0)
    local top = mk(A, B, 0, A); top:SetPoint("TOPLEFT", tl, "TOPRIGHT"); top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    local bot = mk(A, B, B, 1); bot:SetPoint("TOPLEFT", bl, "TOPRIGHT"); bot:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    local lef = mk(0, A, A, B); lef:SetPoint("TOPLEFT", tl, "BOTTOMLEFT"); lef:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    local rig = mk(B, 1, A, B); rig:SetPoint("TOPLEFT", tr, "BOTTOMLEFT"); rig:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    local pieces = { tl, tr, bl, br, top, bot, lef, rig }
    if not isStroke then
        local mid = mk(A, B, A, B)
        mid:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT")
        mid:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
        pieces[9] = mid
    end
    local slice = { pieces = pieces }
    slice.SetColor = H.nineSliceSetColor
    slice.SetShown = H.nineSliceSetShown
    slice:SetColor(col or C.COLORS.bgCard)
    return slice
end

function H.nineSliceSetColor(self, col, alphaOverride)
    local r, g, b, a = H.unpackCol(col, C.COLORS.white)
    local aa = alphaOverride ~= nil and alphaOverride or a
    for i = 1, #self.pieces do
        local tx = self.pieces[i]
        if tx.SetVertexColor then tx:SetVertexColor(r, g, b, aa) end
    end
end

function H.nineSliceSetShown(self, show)
    for i = 1, #self.pieces do
        local tx = self.pieces[i]
        if show then tx:Show() else tx:Hide() end
    end
end

function H.cardSetFillColor(self, col)
    if self._fill then self._fill:SetColor(col or C.COLORS.bgCard) end
end

function H.cardSetBorderColor(self, col)
    if self._stroke then self._stroke:SetColor(col or C.COLORS.border) end
end

function H.cardSetHighlight(self, mode)
    if mode == "gold" then
        self:SetBorderColor(C.COLORS.borderGold)
    elseif mode == "accent" then
        self:SetBorderColor(C.COLORS.cobalt)
    elseif mode == "up" then
        self:SetBorderColor(C.COLORS.up)
    elseif mode == "down" then
        self:SetBorderColor(C.COLORS.down)
    else
        self:SetBorderColor(self._defaultBorder or C.COLORS.border)
    end
end

function H.cardSetAccentColor(self, col)
    if not self._accentBar then return end
    if col then
        H.setTexSolid(self._accentBar, col)
        self._accentBar:Show()
    else
        self._accentBar:Hide()
    end
end

function H.cardSetTitle(self, title, subtitle)
    if self.titleText and title ~= nil then self.titleText:SetText(tostring(title)) end
    if self.subtitleText and subtitle ~= nil then self.subtitleText:SetText(tostring(subtitle)) end
end

function Charts.CreateCard(parent, opts)
    opts = type(opts) == "table" and opts or {}
    local card = CreateFrame("Frame", nil, parent)
    local bgCol = opts.bgColor or (opts.alt and C.COLORS.bgCardAlt or C.COLORS.bgCard)
    local brdCol = opts.borderColor or (opts.highlight == "gold" and C.COLORS.borderGold or C.COLORS.border)
    card._defaultBorder = opts.borderColor or C.COLORS.border
    card._fill = Charts.CreateNineSlice(card, Charts.AssetPath("card_r6_fill.tga"), opts.cornerSize or 6, "BACKGROUND", 0, bgCol, false)
    card._stroke = Charts.CreateNineSlice(card, Charts.AssetPath("card_r6_stroke.tga"), opts.cornerSize or 6, "BORDER", 1, brdCol, true)

    local acc = card:CreateTexture(nil, "ARTWORK", nil, 2)
    acc:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -8)
    acc:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 8)
    acc:SetWidth(2.5)
    acc:Hide()
    card._accentBar = acc
    if opts.accentColor then H.cardSetAccentColor(card, opts.accentColor) end

    if opts.title or opts.headerHeight then
        local hh = opts.headerHeight or 26
        local hdr = CreateFrame("Frame", nil, card)
        hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
        hdr:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
        hdr:SetHeight(hh)
        local sep = hdr:CreateTexture(nil, "ARTWORK", nil, 1)
        sep:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
        sep:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
        sep:SetHeight(1)
        H.setTexSolid(sep, C.COLORS.border)
        local tFs = hdr:CreateFontString(nil, "OVERLAY")
        Charts.ApplyFont(tFs, opts.titleSize or 11, "semibold")
        tFs:SetPoint("LEFT", hdr, "LEFT", 10, 0)
        H.setTextColor(tFs, C.COLORS.textPrimary)
        tFs:SetText(tostring(opts.title or ""))
        local sFs = hdr:CreateFontString(nil, "OVERLAY")
        Charts.ApplyFont(sFs, opts.subtitleSize or 9.5, "regular")
        sFs:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)
        H.setTextColor(sFs, C.COLORS.textMuted)
        sFs:SetText(tostring(opts.subtitle or ""))
        card.header = hdr
        card.titleText = tFs
        card.subtitleText = sFs
    end

    card.SetFillColor = H.cardSetFillColor
    card.SetBorderColor = H.cardSetBorderColor
    card.SetHighlight = H.cardSetHighlight
    card.SetAccentColor = H.cardSetAccentColor
    card.SetTitle = H.cardSetTitle
    return card
end

function H.createPillBox(parent, layer, sublevel, textSize, weight)
    local f = CreateFrame("Frame", nil, parent)
    local effLayer = layer or "ARTWORK"
    local bgSub = (effLayer == "OVERLAY") and min(5, sublevel or 4) or (sublevel or 4)
    local bg = f:CreateTexture(nil, effLayer, nil, bgSub)
    bg:SetAllPoints(f)
    if bg.SetTexture then bg:SetTexture(Charts.AssetPath("pill_r4_fill.tga")) end
    local brd = f:CreateTexture(nil, effLayer, nil, bgSub + 1)
    brd:SetAllPoints(f)
    if brd.SetTexture then brd:SetTexture(Charts.AssetPath("pill_r4_stroke.tga")) end
    local txt = f:CreateFontString(nil, "OVERLAY", nil, 7)
    if txt.SetDrawLayer then txt:SetDrawLayer("OVERLAY", 7) end
    Charts.ApplyFont(txt, textSize or 9, weight or "semibold")
    txt:SetPoint("CENTER", f, "CENTER", 0, 0)
    f._bg = bg
    f._brd = brd
    f._txt = txt
    f:Hide()
    return f
end

function H.stylePillBox(pill, bgCol, brdCol, txtCol, label)
    if not pill then return end
    local r1, g1, b1, a1 = H.unpackCol(bgCol, C.COLORS.bgPillDark)
    if pill._bg.SetVertexColor then pill._bg:SetVertexColor(r1, g1, b1, a1) end
    if brdCol then
        local r2, g2, b2, a2 = H.unpackCol(brdCol, C.COLORS.borderStrong)
        if pill._brd.SetVertexColor then pill._brd:SetVertexColor(r2, g2, b2, a2) end
        pill._brd:Show()
    else
        pill._brd:Hide()
    end
    H.setTextColor(pill._txt, txtCol or C.COLORS.textPrimary)
    if label ~= nil then pill._txt:SetText(tostring(label)) end
end

---------------------------------------------------------------------------------------------------
-- 3. CreateSparkline(parent, opts)
---------------------------------------------------------------------------------------------------
function H.renderSparkline(self, series, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local n = type(series) == "table" and #series or 0
    if n < 2 then
        H.hidePool(self._lines, 1)
        H.hidePool(self._refDashes, 1)
        H.hidePool(self._areas, 1)
        self._dot:Hide()
        return
    end
    local w, h = H.frameSize(self, 96, 36)
    local padX, padY = 2, 3
    local plotW = max(4, w - padX * 2)
    local plotH = max(4, h - padY * 2)

    local subSteps = 2
    local maxPts = floor(C.MAX_SPARK_SEGS / subSteps) + 1
    local sampled = self._sampledBuf
    local m
    if n <= maxPts then
        m = n
        for i = 1, n do sampled[i] = tonumber(series[i]) or 0 end
    else
        m = maxPts
        for i = 1, maxPts do
            local idx = 1 + floor(((i - 1) / (maxPts - 1)) * (n - 1) + 0.5)
            sampled[i] = tonumber(series[idx]) or 0
        end
    end
    H.trimBuf(sampled, m)
    local lo, hi = sampled[1], sampled[1]
    for i = 2, m do
        if sampled[i] < lo then lo = sampled[i] end
        if sampled[i] > hi then hi = sampled[i] end
    end
    local isFlat = (hi - lo) <= 1e-9
    local span = isFlat and 1.0 or (hi - lo)
    local isUp = opts.isUp
    if isUp == nil then isUp = sampled[m] >= sampled[1] end
    local col = opts.color or (isUp and C.COLORS.up or C.COLORS.down)

    local pts = self._ptsBuf
    local ptsPool = self._ptsPool
    for i = 1, m do
        local x = padX + ((i - 1) / (m - 1)) * plotW
        local y = isFlat and (padY + plotH * 0.5) or (padY + ((sampled[i] - lo) / span) * plotH)
        H.putPt(pts, ptsPool, i, x, y)
    end
    H.trimBuf(pts, m)
    local smoothPts = H.smoothCurvePoints(pts, subSteps, padY, padY + plotH)
    local sm = #smoothPts

    if opts.showRef ~= false then
        local refY = pts[1].y
        local dashN = #self._refDashes
        local segW = w / (dashN * 2)
        for i = 1, dashN do
            local x0 = (i - 1) * segW * 2
            Charts.SetLine(self._refDashes[i], self, x0, refY, min(w, x0 + segW), refY, 1, 0.58, 0.64, 0.72, 0.28)
        end
    else
        H.hidePool(self._refDashes, 1)
    end

    if opts.showArea ~= false then
        local areaN = min(sm - 1, #self._areas)
        for i = 1, areaN do
            local p0, p1 = smoothPts[i], smoothPts[i + 1]
            local segW = max(1, (p1.x - p0.x) + 0.6)
            local midY = (p0.y + p1.y) * 0.5
            local aH = max(1, midY - padY)
            H.placeRect(self._areas[i], self, p0.x, padY, segW, aH, col, 0.14)
        end
        H.hidePool(self._areas, areaN + 1)
    else
        H.hidePool(self._areas, 1)
    end

    H.drawPolyline(self._lines, self, smoothPts, opts.thickness or 1.6, col, 1.0)

    if opts.showDot ~= false then
        local lastP = smoothPts[sm] or pts[m]
        self._dot:ClearAllPoints()
        self._dot:SetPoint("CENTER", self, "BOTTOMLEFT", lastP.x, lastP.y)
        local r, g, b = H.unpackCol(col)
        if self._dot.SetVertexColor then self._dot:SetVertexColor(r, g, b, 1.0) end
        self._dot:Show()
    else
        self._dot:Hide()
    end
end

function Charts.CreateSparkline(parent)
    local f = CreateFrame("Frame", nil, parent)
    f._sampledBuf = {}
    f._ptsBuf = {}
    f._ptsPool = H.preallocPts(floor(C.MAX_SPARK_SEGS / 2) + 2)
    f._lines = H.createLinePool(f, C.MAX_SPARK_SEGS, "ARTWORK", 3)
    f._refDashes = H.createLinePool(f, 12, "ARTWORK", 1)
    f._areas = H.createTexPool(f, C.MAX_SPARK_SEGS, "BACKGROUND", 2)
    local dot = f:CreateTexture(nil, "OVERLAY")
    if dot.SetTexture then dot:SetTexture(Charts.AssetPath("dot_node.tga")) end
    dot:SetSize(5, 5)
    dot:Hide()
    f._dot = dot
    f.Render = H.renderSparkline
    return f
end

---------------------------------------------------------------------------------------------------
-- 4. CreateRangeSlider(parent, opts)
---------------------------------------------------------------------------------------------------
function H.renderRangeSlider(self, pct, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local w, h = H.frameSize(self, 120, 12)
    local p = H.clamp(tonumber(pct) or 50, 2, 98) / 100.0
    local trackH = opts.trackHeight or 5
    local trackY = floor((h - trackH) * 0.5)

    H.placeRect(self._track, self, 0, trackY, w, trackH, opts.trackColor or C.COLORS.sliderTrack)

    local fillCol = opts.fillColor
    if not fillCol then
        if p >= 0.60 then fillCol = C.COLORS.up
        elseif p >= 0.35 then fillCol = C.COLORS.amber
        else fillCol = C.COLORS.down end
    end
    H.placeRect(self._fill, self, 0, trackY, max(2, w * p), trackH, fillCol, 0.90)

    if opts.iqrLoPct ~= nil and opts.iqrHiPct ~= nil then
        local lo = H.clamp(tonumber(opts.iqrLoPct) or 25, 0, 100) / 100.0
        local hi = H.clamp(tonumber(opts.iqrHiPct) or 75, lo * 100, 100) / 100.0
        H.placeRect(self._iqr, self, w * lo, trackY - 1, max(3, w * (hi - lo)), trackH + 2, C.COLORS.sliderIqr)
    else
        self._iqr:Hide()
    end

    if opts.refPct ~= nil then
        local rp = H.clamp(tonumber(opts.refPct) or 50, 1, 99) / 100.0
        H.placeRect(self._refTick, self, w * rp - 1, trackY - 2, 2, trackH + 4, opts.refColor or C.COLORS.amber)
    else
        self._refTick:Hide()
    end

    local dotCol = opts.dotColor or fillCol
    local dx = H.clamp(w * p, 4, w - 4)
    local cy = floor(h * 0.5)
    self._dotRing:ClearAllPoints()
    self._dotRing:SetPoint("CENTER", self, "BOTTOMLEFT", dx, cy)
    local r, g, b = H.unpackCol(dotCol)
    if self._dotRing.SetVertexColor then self._dotRing:SetVertexColor(r, g, b, 1.0) end
    self._dotRing:Show()
    self._dotCore:ClearAllPoints()
    self._dotCore:SetPoint("CENTER", self, "BOTTOMLEFT", dx, cy)
    self._dotCore:Show()
end

function Charts.CreateRangeSlider(parent)
    local f = CreateFrame("Frame", nil, parent)
    f._track = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f._fill = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f._iqr = f:CreateTexture(nil, "ARTWORK", nil, 2)
    f._refTick = f:CreateTexture(nil, "ARTWORK", nil, 3)
    local ring = f:CreateTexture(nil, "OVERLAY", nil, 1)
    if ring.SetTexture then ring:SetTexture(Charts.AssetPath("dot_node.tga")) end
    ring:SetSize(9, 9)
    local core = f:CreateTexture(nil, "OVERLAY", nil, 2)
    if core.SetTexture then core:SetTexture(Charts.AssetPath("dot_node.tga")) end
    if core.SetVertexColor then core:SetVertexColor(0.96, 0.98, 1.0, 1.0) end
    core:SetSize(5, 5)
    f._dotRing = ring
    f._dotCore = core
    f._iqr:Hide()
    f._refTick:Hide()
    f.Render = H.renderRangeSlider
    return f
end

---------------------------------------------------------------------------------------------------
-- 5. CreateCandlestickPane(parent, opts) - Full OHLC + BB + 4-Line MAs + Stepped Pivots + H/L + Crosshair
---------------------------------------------------------------------------------------------------
function H.cmpPillYRaw(a, b)
    if a.yRaw ~= b.yRaw then return a.yRaw < b.yRaw end
    return (a.isLast and 1 or 0) < (b.isLast and 1 or 0)
end

-- Deterministic anchored two-sweep collision solver:
-- Keeps LAST fixed at its clamped yRaw, sweeps upward then downward enforcing exact minSep,
-- and resolves boundary overflow inward so right-axis pivot pills never collide.
function H.candleResolveCollision(pills, plotB, plotT, hasCd)
    local n = #pills
    if n == 0 then return end
    tsort(pills, H.cmpPillYRaw)
    local lastHalf = hasCd and 15 or 9
    local lastSep = hasCd and 26 or 18
    local pivHalf = 8
    local pivSep = 17
    local lastIdx = nil
    for i = 1, n do
        local p = pills[i]
        local half = p.isLast and lastHalf or pivHalf
        p.y = H.clamp(p.yRaw, plotB + half + 2, plotT - half - 2)
        if p.isLast then lastIdx = i end
    end
    if n == 1 then return end

    if lastIdx then
        for i = lastIdx + 1, n do
            local minSep = (pills[i - 1].isLast or pills[i].isLast) and lastSep or pivSep
            if pills[i].y < pills[i - 1].y + minSep then
                pills[i].y = pills[i - 1].y + minSep
            end
        end
        for i = lastIdx - 1, 1, -1 do
            local minSep = (pills[i].isLast or pills[i + 1].isLast) and lastSep or pivSep
            if pills[i].y > pills[i + 1].y - minSep then
                pills[i].y = pills[i + 1].y - minSep
            end
        end
    else
        for i = 2, n do
            local minSep = (pills[i - 1].isLast or pills[i].isLast) and lastSep or pivSep
            if pills[i].y < pills[i - 1].y + minSep then
                pills[i].y = pills[i - 1].y + minSep
            end
        end
    end

    local topMax = plotT - (pills[n].isLast and (lastHalf + 2) or (pivHalf + 2))
    if pills[n].y > topMax then
        pills[n].y = topMax
        for i = n - 1, 1, -1 do
            local minSep = (pills[i].isLast or pills[i + 1].isLast) and lastSep or pivSep
            if pills[i].y > pills[i + 1].y - minSep then
                pills[i].y = pills[i + 1].y - minSep
            end
        end
    end

    local botMin = plotB + (pills[1].isLast and (lastHalf + 2) or (pivHalf + 2))
    if pills[1].y < botMin then
        pills[1].y = botMin
        for i = 2, n do
            local minSep = (pills[i - 1].isLast or pills[i].isLast) and lastSep or pivSep
            if pills[i].y < pills[i - 1].y + minSep then
                pills[i].y = pills[i - 1].y + minSep
            end
        end
    end

    for i = 1, n do
        local half = pills[i].isLast and lastHalf or pivHalf
        pills[i].y = H.clamp(pills[i].y, plotB + half + 2, plotT - half - 2)
    end
end

function H.candleRenderSteppedPivots(self, data, st, shiftedMap, showR2, showS1, showS2)
    local blocks = data.sessionPivots
    local showPivots = (st.vis.pivots ~= false) and type(blocks) == "table" and #blocks > 0
    if not showPivots then
        H.hidePool(self._pivLines, 1)
        H.hidePool(self._pivConnectors, 1)
        for i = 1, #self._pivInlineTags do self._pivInlineTags[i]:Hide() end
        return
    end

    local usedLine, usedConn, usedTag = 0, 0, 0
    local nBlocks = min(#blocks, C.MAX_PIVOT_BLOCKS)
    local startB = max(1, #blocks - nBlocks + 1)
    local keysHist = showS1 and C.PIV_KEYS_HIST or C.PIV_KEYS_HIST_NO_S1
    local activeSpec = self._activePivBuf
    local tagY = self._pivTagY
    local placedTagN = 0

    for bi = startB, #blocks do
        local sess = blocks[bi]
        local x0 = (sess.startIdx <= 1) and (st.plotL + 4) or (st.barX(sess.startIdx) - st.stepX * 0.5)
        local x1 = sess.active and st.plotR or (st.barX(sess.endIdx) + st.stepX * 0.5)

        if bi > startB then
            local prev = blocks[bi - 1]
            for ki = 1, #keysHist do
                local k, col = keysHist[ki][1], keysHist[ki][2]
                local prevOk = prev.classic and prev.classic[k] and (not prev.classicValid or prev.classicValid[k] ~= false)
                local sessOk = sess.classic and sess.classic[k] and (not sess.classicValid or sess.classicValid[k] ~= false)
                if usedConn < #self._pivConnectors and prevOk and sessOk then
                    local y1, y2 = st.yOf(prev.classic[k]), st.yOf(sess.classic[k])
                    if not ((y1 < st.plotB and y2 < st.plotB) or (y1 > st.plotT and y2 > st.plotT)) then
                        y1 = H.clamp(y1, st.plotB, st.plotT)
                        y2 = H.clamp(y2, st.plotB, st.plotT)
                        usedConn = usedConn + 1
                        Charts.SetLine(self._pivConnectors[usedConn], self, x0, y1, x0, y2, 1, col, 0.18)
                    end
                end
            end
        end

        if not sess.active then
            for ki = 1, #keysHist do
                local k, col = keysHist[ki][1], keysHist[ki][2]
                local sessOk = sess.classic and sess.classic[k] and (not sess.classicValid or sess.classicValid[k] ~= false)
                if usedLine < #self._pivLines and sessOk then
                    local py = st.yOf(sess.classic[k])
                    if py >= st.plotB and py <= st.plotT then
                        usedLine = usedLine + 1
                        Charts.SetLine(self._pivLines[usedLine], self, x0, py, x1, py, 1.0, col, 0.24)
                    end
                end
            end
        else
            local spN = 0
            local sc = sess.classic or C.EMPTY_TBL
            local scv = sess.classicValid
            if showR2 and sc.R2 and (not scv or scv.R2 ~= false) then
                spN = spN + 1; local s = activeSpec[spN]; s.id = "R2"; s.val = sc.R2; s.col = C.COLORS.pivR2Border
            end
            if sc.R1 then
                spN = spN + 1; local s = activeSpec[spN]; s.id = "R1"; s.val = sc.R1; s.col = C.COLORS.downTv
            end
            if sc.P then
                spN = spN + 1; local s = activeSpec[spN]; s.id = "P"; s.val = sc.P; s.col = C.COLORS.gold
            end
            if showS1 and sc.S1 and (not scv or scv.S1 ~= false) then
                spN = spN + 1; local s = activeSpec[spN]; s.id = "S1"; s.val = sc.S1; s.col = C.COLORS.upTv
            end
            if showS2 and sc.S2 and (not scv or scv.S2 ~= false) then
                spN = spN + 1; local s = activeSpec[spN]; s.id = "S2"; s.val = sc.S2; s.col = C.COLORS.upTv
            end

            local tx = min(st.plotR - 30, st.barX(st.n) + 6)
            for ai = 1, spN do
                local sp = activeSpec[ai]
                if sp.val and usedLine < #self._pivLines then
                    local py = st.yOf(sp.val)
                    if py >= st.plotB and py <= st.plotT then
                        usedLine = usedLine + 1
                        local rayEnd = shiftedMap[sp.id] and (st.plotR - 9) or st.plotR
                        Charts.SetLine(self._pivLines[usedLine], self, x0, py, rayEnd, py, 1.25, sp.col, 0.64)
                        if usedTag < #self._pivInlineTags then
                            local ty = H.clamp(py + 2, st.plotB + 2, st.plotT - 13)
                            local clash = false
                            for ti = 1, placedTagN do
                                if abs(ty - tagY[ti]) < 12 then clash = true; break end
                            end
                            if not clash then
                                placedTagN = placedTagN + 1
                                tagY[placedTagN] = ty
                                usedTag = usedTag + 1
                                local tag = self._pivInlineTags[usedTag]
                                tag:ClearAllPoints()
                                tag:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", tx, ty)
                                tag:SetSize(#sp.id == 1 and 14 or 19, 11)
                                H.stylePillBox(tag, C.COLORS.bgPillDark, nil, sp.col, sp.id)
                                tag:Show()
                            end
                        end
                    end
                end
            end
        end
    end
    H.hidePool(self._pivLines, usedLine + 1)
    H.hidePool(self._pivConnectors, usedConn + 1)
    for i = usedTag + 1, #self._pivInlineTags do self._pivInlineTags[i]:Hide() end
end

function H.candleRenderSwingCallout(self, slot, idx, val, prefix, isHigh, st, suffix)
    if not slot or not idx or not val then
        if slot then
            slot.pill:Hide(); slot.dot:Hide(); slot.stem1:Hide(); slot.stem2:Hide()
        end
        return
    end
    local ex = st.barX(idx)
    local ey = st.yOf(val)
    local lbl = format("%s " .. (st.priceFmt or "%.2f") .. "%s", prefix, val, suffix or "")
    local pillW = max(48, #lbl * 6 + 10)
    local pillH = 14
    local goLeft = (idx > st.n - 9)
    local boxY = isHigh and min(st.plotT - 10, ey + 14) or max(st.plotB + 10, ey - 14)
    local pillX = goLeft and max(st.plotL + 4, ex - 12 - pillW) or min(st.plotR - pillW - 4, ex + 12)
    local edgeX = goLeft and (pillX + pillW) or pillX
    local midX = goLeft and (ex - 6) or (ex + 6)

    Charts.SetLine(slot.stem1, self, ex, ey, midX, boxY, 1.0, 0.55, 0.60, 0.68, 0.90)
    Charts.SetLine(slot.stem2, self, midX, boxY, edgeX, boxY, 1.0, 0.55, 0.60, 0.68, 0.90)

    slot.dot:ClearAllPoints()
    slot.dot:SetPoint("CENTER", self, "BOTTOMLEFT", ex, ey)
    local dc = isHigh and C.COLORS.upTv or C.COLORS.downTv
    if slot.dot.SetVertexColor then slot.dot:SetVertexColor(dc[1], dc[2], dc[3], 1.0) end
    slot.dot:Show()

    slot.pill:ClearAllPoints()
    slot.pill:SetPoint("LEFT", self, "BOTTOMLEFT", pillX, boxY)
    slot.pill:SetSize(pillW, pillH)
    H.stylePillBox(slot.pill, C.COLORS.bgCardAlt, C.COLORS.borderStrong, C.COLORS.textPrimary, lbl)
    slot.pill:Show()
end

function H.candleRenderRightPills(self, p1Pills, st, countdown)
    local hasCd = type(countdown) == "string" and countdown ~= ""
    local usedPiv = 0
    for i = 1, #p1Pills do
        local p = p1Pills[i]
        if p.isLast then
            local lp = self._lastPill
            lp:ClearAllPoints()
            lp:SetPoint("LEFT", self, "BOTTOMLEFT", st.plotR + 2, p.y)
            lp:SetSize(st.axisW - 4, hasCd and 28 or 16)
            local tc = p.txt or C.COLORS.white
            H.stylePillBox(lp, p.bg, p.border, tc, "")
            self._lastPillPrice:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
            self._lastPillPrice:SetText(p.label)
            if hasCd then
                self._lastPillPrice:ClearAllPoints()
                self._lastPillPrice:SetPoint("TOP", lp, "TOP", 0, -2)
                self._lastPillTimer:SetText(countdown)
                self._lastPillTimer:Show()
            else
                self._lastPillPrice:ClearAllPoints()
                self._lastPillPrice:SetPoint("CENTER", lp, "CENTER", 0, 0)
                self._lastPillTimer:Hide()
            end
            lp:Show()
        elseif usedPiv < #self._pivPills then
            usedPiv = usedPiv + 1
            local pp = self._pivPills[usedPiv]
            pp:ClearAllPoints()
            pp:SetPoint("LEFT", self, "BOTTOMLEFT", st.plotR + 2, p.y)
            pp:SetSize(st.axisW - 4, 15)
            H.stylePillBox(pp, p.bg, p.border, p.txt, p.label)
            pp:Show()

            local eb = self._pivElbows[usedPiv]
            if abs(p.y - p.yRaw) > 1.5 then
                eb.dot:ClearAllPoints()
                eb.dot:SetPoint("CENTER", self, "BOTTOMLEFT", st.plotR - 9, p.yRaw)
                if eb.dot.SetVertexColor then eb.dot:SetVertexColor(p.border[1], p.border[2], p.border[3], 1.0) end
                eb.dot:Show()
                Charts.SetLine(eb.seg1, self, st.plotR - 9, p.yRaw, st.plotR - 3, p.yRaw, 1.2, p.border, 0.95)
                Charts.SetLine(eb.seg2, self, st.plotR - 3, p.yRaw, st.plotR + 2, p.y, 1.2, p.border, 0.95)
            else
                eb.dot:Hide(); eb.seg1:Hide(); eb.seg2:Hide()
            end
        end
    end
    for i = usedPiv + 1, #self._pivPills do
        self._pivPills[i]:Hide()
        self._pivElbows[i].dot:Hide()
        self._pivElbows[i].seg1:Hide()
        self._pivElbows[i].seg2:Hide()
    end
end

function H.candleHitOnEnter(btn)
    local pane = btn._pane
    local st = pane and pane._renderState
    local idx = btn._barIdx
    if not st or not idx or not st.bars or not st.bars[idx] then return end
    local bar = st.bars[idx]
    local cx = st.barX(idx)
    local cy = st.yOf(bar.close)
    Charts.SetLine(pane._crossV, pane, cx, st.plotB, cx, st.plotT, 1, C.COLORS.crosshair)
    Charts.SetLine(pane._crossH, pane, st.plotL, cy, st.plotR, cy, 1, C.COLORS.crosshair)

    pane._crossYPill:ClearAllPoints()
    pane._crossYPill:SetPoint("LEFT", pane, "BOTTOMLEFT", st.plotR + 2, H.clamp(cy, st.plotB + 9, st.plotT - 9))
    pane._crossYPill:SetSize(st.axisW - 4, 15)
    local yFmt = (bar.close < 0.25 or st.priceDec == 4) and "%.4f%s" or "%.2f%s"
    H.stylePillBox(pane._crossYPill, C.COLORS.borderStrong, C.COLORS.sky, C.COLORS.white, format(yFmt, bar.close, st.priceSuffix or ""))
    pane._crossYPill:Show()

    if st.showXAxis == false then
        pane._crossXPill:Hide()
    else
        local dTxt = tostring(bar.date or bar.axisLabel or "")
        local xPillW = max(56, #dTxt * 5.8 + 12)
        pane._crossXPill:ClearAllPoints()
        pane._crossXPill:SetPoint("BOTTOM", pane, "BOTTOMLEFT", H.clamp(cx, st.plotL + xPillW * 0.5, st.plotR - xPillW * 0.5), 2)
        pane._crossXPill:SetSize(xPillW, 14)
        H.stylePillBox(pane._crossXPill, C.COLORS.cobalt, nil, C.COLORS.white, dTxt)
        pane._crossXPill:Show()
    end

    if type(pane._onHover) == "function" then
        pane._onHover(idx, bar, pane)
    end
end

function H.candleHitOnLeave(btn)
    local pane = btn._pane
    if not pane then return end
    pane._crossV:Hide()
    pane._crossH:Hide()
    pane._crossYPill:Hide()
    pane._crossXPill:Hide()
    if type(pane._onLeave) == "function" then
        pane._onLeave(pane)
    end
end

function H.candlePushPill(pills, pool, idx, key, yRaw, label, bg, border, txt, isLast)
    local p = pool[idx]
    p.key = key; p.yRaw = yRaw; p.y = yRaw; p.label = label
    p.bg = bg; p.border = border; p.txt = txt; p.isLast = isLast
    pills[idx] = p
end

function H.candleFillSeriesPts(arr, n, st, ptsBuf, ptsPool)
    if type(arr) ~= "table" then
        H.trimBuf(ptsBuf, 0)
        return ptsBuf
    end
    local cnt = 0
    for i = 1, n do
        if arr[i] ~= nil then
            cnt = cnt + 1
            H.putPt(ptsBuf, ptsPool, cnt, st.barX(i), st.yOf(arr[i]))
        end
    end
    H.trimBuf(ptsBuf, cnt)
    return ptsBuf
end

function H.renderCandlestickPane(self, data, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local bars = data and data.bars
    local n = type(bars) == "table" and min(#bars, C.MAX_BARS) or 0
    if n < 2 then
        local st0 = self._renderState
        if st0 then st0.n = 0; st0.bars = nil end
        self._axisBg:Hide(); self._axisSep:Hide(); self._lastRay:Hide(); self._lastPill:Hide()
        self._crossV:Hide(); self._crossH:Hide(); self._crossYPill:Hide(); self._crossXPill:Hide()
        self._titleFs:Hide()
        H.hidePool(self._vGrid, 1); H.hidePool(self._hGrid, 1)
        H.hidePool(self._xLabels, 1); H.hidePool(self._yLabels, 1)
        H.hidePool(self._bbStrips, 1); H.hidePool(self._wicks, 1); H.hidePool(self._bodies, 1)
        H.hidePool(self._hitCols, 1)
        for pi = 1, #self._overlays do H.hidePool(self._overlays[pi], 1) end
        H.hidePool(self._pivLines, 1); H.hidePool(self._pivConnectors, 1)
        for pi = 1, #self._pivInlineTags do self._pivInlineTags[pi]:Hide() end
        for pi = 1, #self._pivPills do
            self._pivPills[pi]:Hide()
            local eb = self._pivElbows[pi]
            if eb then eb.dot:Hide(); eb.seg1:Hide(); eb.seg2:Hide() end
        end
        if self._swingHi then
            self._swingHi.pill:Hide(); self._swingHi.dot:Hide(); self._swingHi.stem1:Hide(); self._swingHi.stem2:Hide()
        end
        if self._swingLo then
            self._swingLo.pill:Hide(); self._swingLo.dot:Hide(); self._swingLo.stem1:Hide(); self._swingLo.stem2:Hide()
        end
        return
    end
    if opts.onHover ~= nil then self._onHover = opts.onHover end
    if opts.onLeave ~= nil then self._onLeave = opts.onLeave end

    local ov = data.overlays or data
    local vis = opts.visible or C.DEFAULT_CANDLE_VIS
    local w, h = H.frameSize(self, 780, 260)
    local axisW = opts.axisW or 72
    local padL = 8
    local padR = opts.rightCushion or 22
    local showXAxis = (opts.showXAxis ~= false)
    local xAxisH = showXAxis and 18 or 2
    local tightH = (h < 170)
    local plotL = padL
    local plotR = max(plotL + 40, w - axisW)
    local plotB = xAxisH + (tightH and 4 or 6)
    local plotT = h - (tightH and 10 or 16)
    local startX, stepX, candleW = Charts.ComputeBarGeometry(plotL, plotR, padR, n, opts.maxStepX)

    H.placeRect(self._axisBg, self, plotR, 0, axisW, h, C.COLORS.bgAxis)
    Charts.SetLine(self._axisSep, self, plotR, 0, plotR, h, 1, C.COLORS.borderStrong)

    -- Compute Y bounds
    local pMin, pMax = 1e18, -1e18
    local hiIdx, loIdx, hiVal, loVal = 1, 1, -1e18, 1e18
    for i = 1, n do
        local b = bars[i]
        if b.low < pMin then pMin = b.low end
        if b.high > pMax then pMax = b.high end
        if b.high > hiVal then hiVal = b.high; hiIdx = i end
        if b.low < loVal then loVal = b.low; loIdx = i end
        if vis.bb and ov.bbLower and ov.bbLower[i] then pMin = min(pMin, ov.bbLower[i]) end
        if vis.bb and ov.bbUpper and ov.bbUpper[i] then pMax = max(pMax, ov.bbUpper[i]) end
        if vis.sma20 and ov.sma20 and ov.sma20[i] then pMin = min(pMin, ov.sma20[i]); pMax = max(pMax, ov.sma20[i]) end
        if vis.ema9 and ov.ema9 and ov.ema9[i] then pMin = min(pMin, ov.ema9[i]); pMax = max(pMax, ov.ema9[i]) end
        if vis.ema21 and ov.ema21 and ov.ema21[i] then pMin = min(pMin, ov.ema21[i]); pMax = max(pMax, ov.ema21[i]) end
        if vis.sma50 and ov.sma50 and ov.sma50[i] then pMin = min(pMin, ov.sma50[i]); pMax = max(pMax, ov.sma50[i]) end
        if vis.ema50 and ov.ema50 and ov.ema50[i] then pMin = min(pMin, ov.ema50[i]); pMax = max(pMax, ov.ema50[i]) end
    end
    local activePiv = data.activePivots and data.activePivots.classic
    local cValid = data.activePivots and data.activePivots.classicValid
    local showR2 = (data.showR2 == true) and (not cValid or cValid.R2 ~= false)
    local showS1 = (data.showS1 ~= false) and (not cValid or cValid.S1 ~= false)
    local showS2 = (data.showS2 == true) and (not cValid or cValid.S2 ~= false)
    if vis.pivots ~= false and activePiv then
        local loPiv = (showS2 and activePiv.S2) or (showS1 and activePiv.S1) or activePiv.P
        local hiPiv = (showR2 and activePiv.R2) or activePiv.R1 or activePiv.P
        if loPiv then pMin = min(pMin, loPiv) end
        if hiPiv then pMax = max(pMax, hiPiv) end
    end
    local allNonNeg = (pMin >= 0)
    local rawSpan = max(0, pMax - pMin)
    local span = max(max(1e-4, abs(pMax) * 0.02), rawSpan)
    pMin = pMin - span * (tightH and 0.08 or 0.10)
    pMax = pMax + span * (tightH and 0.10 or 0.14)
    if allNonNeg and pMin < 0 then pMin = 0 end

    local pfx = type(opts.priceSuffix) == "string" and opts.priceSuffix or ""
    local priceDec = (pMax < 0.25 or rawSpan < 0.05) and 4 or 2
    local priceFmt = (priceDec == 4) and "%.4f" or "%.2f"

    local st = self._renderState
    st.n = n; st.bars = bars; st.vis = vis
    st.plotL = plotL; st.plotR = plotR; st.plotB = plotB; st.plotT = plotT
    st.axisW = axisW; st.startX = startX; st.stepX = stepX; st.candleW = candleW
    st.pMin = pMin; st.pSpan = max(1e-6, pMax - pMin)
    st.showXAxis = showXAxis; st.priceDec = priceDec; st.priceFmt = priceFmt; st.priceSuffix = pfx

    -- Right-axis pills & anchored two-sweep collision resolution
    local lastB = bars[n]
    local lastUp = lastB.close >= lastB.open
    local lastCol = lastUp and C.COLORS.upTv or C.COLORS.downTv
    local lastBg = lastUp and C.COLORS.lastUpBg or C.COLORS.lastDnBg
    local p1Pills = self._pillsBuf
    local pPool = self._pillsPool
    local pCnt = 0
    if vis.pivots ~= false and activePiv then
        if showR2 and activePiv.R2 then
            pCnt = pCnt + 1
            H.candlePushPill(p1Pills, pPool, pCnt, "R2", st.yOf(activePiv.R2), format("R2 " .. priceFmt, activePiv.R2), C.COLORS.pivResBg, C.COLORS.pivR2Border, C.COLORS.pivR2Txt, false)
        end
        if activePiv.R1 then
            pCnt = pCnt + 1
            H.candlePushPill(p1Pills, pPool, pCnt, "R1", st.yOf(activePiv.R1), format("R1 " .. priceFmt, activePiv.R1), C.COLORS.pivResBg, C.COLORS.downTv, C.COLORS.pivR1Txt, false)
        end
        if activePiv.P then
            pCnt = pCnt + 1
            H.candlePushPill(p1Pills, pPool, pCnt, "P", st.yOf(activePiv.P), format("P " .. priceFmt, activePiv.P), C.COLORS.pivPBg, C.COLORS.gold, C.COLORS.pivPTxt, false)
        end
        if showS1 and activePiv.S1 then
            pCnt = pCnt + 1
            H.candlePushPill(p1Pills, pPool, pCnt, "S1", st.yOf(activePiv.S1), format("S1 " .. priceFmt, activePiv.S1), C.COLORS.pivSupBg, C.COLORS.upTv, C.COLORS.pivSupTxt, false)
        end
        if showS2 and activePiv.S2 then
            pCnt = pCnt + 1
            H.candlePushPill(p1Pills, pPool, pCnt, "S2", st.yOf(activePiv.S2), format("S2 " .. priceFmt, activePiv.S2), C.COLORS.pivSupBg, C.COLORS.upTv, C.COLORS.pivSupTxt, false)
        end
    end
    pCnt = pCnt + 1
    H.candlePushPill(p1Pills, pPool, pCnt, "LAST", st.yOf(lastB.close), format(priceFmt .. "%s", lastB.close, pfx), lastBg, lastCol, C.COLORS.white, true)
    H.trimBuf(p1Pills, pCnt)
    local rawCd = data.countdown
    if rawCd == nil then rawCd = opts.countdown end
    local hasCd = type(rawCd) == "string" and rawCd ~= ""
    H.candleResolveCollision(p1Pills, plotB, plotT, hasCd)

    local shiftedMap = self._shiftedMap
    shiftedMap.R2 = nil; shiftedMap.R1 = nil; shiftedMap.P = nil; shiftedMap.S1 = nil; shiftedMap.S2 = nil
    for i = 1, pCnt do
        if not p1Pills[i].isLast and abs(p1Pills[i].y - p1Pills[i].yRaw) > 1.5 then
            shiftedMap[p1Pills[i].key] = true
        end
    end

    -- Vertical gridlines & X-axis labels
    local vUsed = 0
    local xTicks = opts.xTickIndices
    if type(xTicks) == "table" and #xTicks > 0 then
        local prevTickIdx = -1
        for ti = 1, #xTicks do
            local idx = floor(tonumber(xTicks[ti]) or 0)
            if idx >= 1 and idx <= n and idx ~= prevTickIdx and vUsed < C.MAX_CANDLE_VGRID then
                prevTickIdx = idx
                vUsed = vUsed + 1
                local gx = st.barX(idx)
                Charts.SetLine(self._vGrid[vUsed], self, gx, plotB, gx, plotT, 1, C.COLORS.grid)
                local lbl = self._xLabels[vUsed]
                if showXAxis then
                    lbl:ClearAllPoints()
                    lbl:SetPoint("BOTTOM", self, "BOTTOMLEFT", H.clamp(gx, plotL + 18, plotR - 18), 3)
                    lbl:SetText(bars[idx].axisLabel or bars[idx].date or "")
                    H.setTextColor(lbl, C.COLORS.textMuted)
                    lbl:Show()
                else
                    lbl:Hide()
                end
            end
        end
    else
        local vStep = max(1, ceil(n / 8))
        for idx = 1, n, vStep do
            if vUsed < C.MAX_CANDLE_VGRID then
                vUsed = vUsed + 1
                local gx = st.barX(idx)
                Charts.SetLine(self._vGrid[vUsed], self, gx, plotB, gx, plotT, 1, C.COLORS.grid)
                local lbl = self._xLabels[vUsed]
                if showXAxis then
                    lbl:ClearAllPoints()
                    lbl:SetPoint("BOTTOM", self, "BOTTOMLEFT", H.clamp(gx, plotL + 18, plotR - 18), 3)
                    lbl:SetText(bars[idx].axisLabel or bars[idx].date or "")
                    H.setTextColor(lbl, C.COLORS.textMuted)
                    lbl:Show()
                else
                    lbl:Hide()
                end
            end
        end
    end
    H.hidePool(self._vGrid, vUsed + 1)
    H.hidePool(self._xLabels, vUsed + 1)

    -- Horizontal gridlines & non-overlapping right-axis ticks
    local ticks = Charts.NiceTicks(pMin, pMax, 5, self._tickBuf)
    local pSpanPlot = pMax - pMin
    local pDec = (pMax < 0.25 or pSpanPlot < 0.05) and 4 or (pSpanPlot < 0.5 and 3 or (pSpanPlot < 4 and 2 or (pSpanPlot < 25 and 1 or 0)))
    local hUsed = 0
    for i = 1, #ticks do
        local ty = st.yOf(ticks[i])
        if ty >= plotB + 4 and ty <= plotT - 4 and hUsed < C.MAX_CANDLE_HGRID then
            hUsed = hUsed + 1
            Charts.SetLine(self._hGrid[hUsed], self, plotL, ty, plotR, ty, 1, C.COLORS.grid)
            local collides = false
            for pi = 1, pCnt do
                if abs(ty - p1Pills[pi].y) < (p1Pills[pi].isLast and (hasCd and 24 or 18) or 18) then collides = true; break end
            end
            local yLbl = self._yLabels[hUsed]
            if not collides then
                yLbl:ClearAllPoints()
                yLbl:SetPoint("RIGHT", self, "BOTTOMLEFT", w - 5, ty)
                yLbl:SetText(format("%." .. tostring(pDec) .. "fg", ticks[i]))
                H.setTextColor(yLbl, C.COLORS.textMuted)
                yLbl:Show()
            else
                yLbl:Hide()
            end
        end
    end
    H.hidePool(self._hGrid, hUsed + 1)
    H.hidePool(self._yLabels, hUsed + 1)

    -- Translucent BB vertical fill strips
    if vis.bb and ov.bbUpper and ov.bbLower then
        for i = 1, n do
            local bu, bl = ov.bbUpper[i], ov.bbLower[i]
            if bu and bl then
                local y1, y2 = st.yOf(bl), st.yOf(bu)
                H.placeRect(self._bbStrips[i], self, st.barX(i) - stepX * 0.5, y1, stepX + 0.5, max(1, y2 - y1), C.COLORS.indigo, 0.08)
            else
                self._bbStrips[i]:Hide()
            end
        end
        H.hidePool(self._bbStrips, n + 1)
    else
        H.hidePool(self._bbStrips, 1)
    end

    -- Stepped Session Pivots
    H.candleRenderSteppedPivots(self, data, st, shiftedMap, showR2, showS1, showS2)

    -- Wicks & Bodies + Hit Strips
    local wickW = candleW >= 14 and 1.6 or 1.3
    for i = 1, n do
        local b = bars[i]
        local cx = st.barX(i)
        local up = b.close >= b.open
        local col = up and C.COLORS.upTv or C.COLORS.downTv
        local yH, yL = st.yOf(b.high), st.yOf(b.low)
        local yO, yC = st.yOf(b.open), st.yOf(b.close)
        local bodyLo = min(yO, yC)
        local bodyH = max(1.5, abs(yC - yO))
        H.placeRect(self._wicks[i], self, cx - wickW * 0.5, yL, wickW, max(1, yH - yL), col)
        H.placeRect(self._bodies[i], self, cx - candleW * 0.5, bodyLo, candleW, bodyH, col)

        local hit = self._hitCols[i]
        hit._barIdx = i
        hit:ClearAllPoints()
        hit:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", cx - stepX * 0.5, plotB)
        hit:SetSize(max(2, stepX), max(4, plotT - plotB))
        hit:Show()
    end
    H.hidePool(self._wicks, n + 1)
    H.hidePool(self._bodies, n + 1)
    H.hidePool(self._hitCols, n + 1)

    -- Overlay Polylines (BB Upper/Lower + up to 4 MAs / VWAP)
    local pDefs = self._polyDefs
    pDefs[1].on = vis.bb and ov.bbUpper; pDefs[1].arr = ov.bbUpper; pDefs[1].col = C.COLORS.bbBlue; pDefs[1].thick = 1.1; pDefs[1].alpha = 0.62
    pDefs[2].on = vis.bb and ov.bbLower; pDefs[2].arr = ov.bbLower; pDefs[2].col = C.COLORS.bbBlue; pDefs[2].thick = 1.1; pDefs[2].alpha = 0.62
    pDefs[3].on = (vis.ema9 and ov.ema9) or (vis.sma20 and ov.sma20); pDefs[3].arr = (vis.ema9 and ov.ema9) or ov.sma20; pDefs[3].col = C.COLORS.amber; pDefs[3].thick = 1.6; pDefs[3].alpha = 0.95
    pDefs[4].on = (vis.ema21 and ov.ema21) or (vis.ema50 and ov.ema50); pDefs[4].arr = (vis.ema21 and ov.ema21) or ov.ema50; pDefs[4].col = ((vis.ema21 and ov.ema21) and C.COLORS.cobalt or C.COLORS.sky); pDefs[4].thick = 1.7; pDefs[4].alpha = 0.95
    pDefs[5].on = vis.sma50 and ov.sma50; pDefs[5].arr = ov.sma50; pDefs[5].col = C.COLORS.purple; pDefs[5].thick = 1.6; pDefs[5].alpha = 0.92
    pDefs[6].on = vis.vwap and ov.vwap; pDefs[6].arr = ov.vwap; pDefs[6].col = C.COLORS.magenta; pDefs[6].thick = 1.35; pDefs[6].alpha = 0.85

    for pi = 1, #self._overlays do
        local pd = pDefs[pi]
        if pd and pd.on and pd.arr then
            local rawPts = H.candleFillSeriesPts(pd.arr, n, st, self._ptsBuf, self._ptsPool)
            local smoothOv = H.smoothCurvePoints(rawPts, 2, plotB, plotT)
            H.drawPolyline(self._overlays[pi], self, smoothOv, pd.thick, pd.col, pd.alpha)
        else
            H.hidePool(self._overlays[pi], 1)
        end
    end

    -- Last price ray, Swing H/L callouts, Right-axis pills
    Charts.SetLine(self._lastRay, self, plotL, st.yOf(lastB.close), plotR, st.yOf(lastB.close), 1.0, lastCol, 0.72)
    H.candleRenderSwingCallout(self, self._swingHi, hiIdx, hiVal, "H", true, st, pfx)
    H.candleRenderSwingCallout(self, self._swingLo, loIdx, loVal, "L", false, st, pfx)
    H.candleRenderRightPills(self, p1Pills, st, hasCd and rawCd or nil)

    if opts.title then
        self._titleFs:SetText(tostring(opts.title))
        self._titleFs:Show()
    else
        self._titleFs:Hide()
    end
end

function Charts.CreateCandlestickPane(parent, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local f = CreateFrame("Frame", nil, parent)
    f._onHover = opts.onHover
    f._onLeave = opts.onLeave
    local st = { plotL = 8, plotR = 708, plotB = 24, plotT = 242, startX = 12, stepX = 10, pMin = 0, pSpan = 1 }
    st.barX = function(i) return (st.startX or (st.plotL + 4)) + (i - 0.5) * st.stepX end
    st.yOf = function(v) return st.plotB + ((v - st.pMin) / st.pSpan) * (st.plotT - st.plotB) end
    f._renderState = st
    f._pillsBuf = {}
    f._pillsPool = { {}, {}, {}, {}, {}, {} }
    f._shiftedMap = {}
    f._activePivBuf = { {}, {}, {}, {}, {} }
    f._pivTagY = {}
    f._tickBuf = {}
    f._ptsBuf = {}
    f._ptsPool = H.preallocPts(C.MAX_BARS)
    f._polyDefs = { {}, {}, {}, {}, {}, {} }

    f._axisBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f._axisSep = H.createLineObj(f, "ARTWORK", 1)
    f._vGrid = H.createLinePool(f, C.MAX_CANDLE_VGRID, "BACKGROUND", 2)
    f._hGrid = H.createLinePool(f, C.MAX_CANDLE_HGRID, "BACKGROUND", 2)
    f._xLabels = H.createTextPool(f, C.MAX_CANDLE_VGRID, 8.5, "regular", "CENTER")
    f._yLabels = H.createTextPool(f, C.MAX_CANDLE_HGRID, 8.5, "regular", "RIGHT")
    f._bbStrips = H.createTexPool(f, C.MAX_BARS, "BACKGROUND", 3)
    f._wicks = H.createTexPool(f, C.MAX_BARS, "ARTWORK", 1)
    f._bodies = H.createTexPool(f, C.MAX_BARS, "ARTWORK", 2)

    f._overlays = {}
    for i = 1, 6 do
        f._overlays[i] = H.createLinePool(f, C.MAX_BARS * 2, "ARTWORK", 3)
    end

    f._pivLines = H.createLinePool(f, C.MAX_PIVOT_BLOCKS * C.MAX_PIVOT_LEVELS, "ARTWORK", 1)
    f._pivConnectors = H.createLinePool(f, C.MAX_PIVOT_BLOCKS * 3, "ARTWORK", 1)
    f._pivInlineTags = {}
    for i = 1, C.MAX_PIVOT_LEVELS do
        f._pivInlineTags[i] = H.createPillBox(f, "OVERLAY", 2, 8, "semibold")
    end

    local function makeSwingSlot()
        local d = f:CreateTexture(nil, "OVERLAY", nil, 3)
        if d.SetTexture then d:SetTexture(Charts.AssetPath("dot_node.tga")) end
        d:SetSize(5, 5); d:Hide()
        return {
            stem1 = H.createLineObj(f, "OVERLAY", 1),
            stem2 = H.createLineObj(f, "OVERLAY", 1),
            dot = d,
            pill = H.createPillBox(f, "OVERLAY", 3, 8.5, "semibold"),
        }
    end
    f._swingHi = makeSwingSlot()
    f._swingLo = makeSwingSlot()

    f._lastRay = H.createLineObj(f, "ARTWORK", 4)
    f._lastPill = H.createPillBox(f, "OVERLAY", 4, 9, "semibold")
    local lpPx = f._lastPill:CreateFontString(nil, "OVERLAY", nil, 7)
    if lpPx.SetDrawLayer then lpPx:SetDrawLayer("OVERLAY", 7) end
    Charts.ApplyFont(lpPx, 9.5, "semibold")
    H.setTextColor(lpPx, C.COLORS.white)
    local lpTm = f._lastPill:CreateFontString(nil, "OVERLAY", nil, 7)
    if lpTm.SetDrawLayer then lpTm:SetDrawLayer("OVERLAY", 7) end
    Charts.ApplyFont(lpTm, 7.5, "regular")
    lpTm:SetPoint("BOTTOM", f._lastPill, "BOTTOM", 0, 2)
    H.setTextColor(lpTm, { 1, 1, 1, 0.85 })
    f._lastPillPrice = lpPx
    f._lastPillTimer = lpTm

    f._pivPills = {}
    f._pivElbows = {}
    for i = 1, C.MAX_PIVOT_LEVELS do
        f._pivPills[i] = H.createPillBox(f, "OVERLAY", 3, 8.5, "semibold")
        local ed = f:CreateTexture(nil, "OVERLAY", nil, 3)
        if ed.SetTexture then ed:SetTexture(Charts.AssetPath("dot_node.tga")) end
        ed:SetSize(4, 4); ed:Hide()
        f._pivElbows[i] = { dot = ed, seg1 = H.createLineObj(f, "OVERLAY", 2), seg2 = H.createLineObj(f, "OVERLAY", 2) }
    end

    f._crossV = H.createLineObj(f, "OVERLAY", 5)
    f._crossH = H.createLineObj(f, "OVERLAY", 5)
    f._crossYPill = H.createPillBox(f, "OVERLAY", 6, 8.5, "semibold")
    f._crossXPill = H.createPillBox(f, "OVERLAY", 6, 8.5, "semibold")

    f._hitCols = {}
    for i = 1, C.MAX_BARS do
        local hc = CreateFrame("Frame", nil, f)
        hc._pane = f
        hc._barIdx = i
        hc:EnableMouse(true)
        hc:SetScript("OnEnter", H.candleHitOnEnter)
        hc:SetScript("OnLeave", H.candleHitOnLeave)
        hc:Hide()
        f._hitCols[i] = hc
    end

    local titleFs = f:CreateFontString(nil, "OVERLAY")
    Charts.ApplyFont(titleFs, 8.5, "semibold")
    titleFs:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -4)
    H.setTextColor(titleFs, C.COLORS.textMuted)
    titleFs:Hide()
    f._titleFs = titleFs

    f.Render = H.renderCandlestickPane
    return f
end

---------------------------------------------------------------------------------------------------
-- 6. CreateVolumePane(parent, opts)
---------------------------------------------------------------------------------------------------
function H.renderVolumePane(self, data, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local bars = data and data.bars
    local n = type(bars) == "table" and min(#bars, C.MAX_BARS) or 0
    if n < 2 then
        self._axisBg:Hide(); self._axisSep:Hide(); self._pill:Hide()
        H.hidePool(self._hGrid, 1); H.hidePool(self._yLabels, 1)
        H.hidePool(self._bars, 1); H.hidePool(self._maLines, 1)
        self._legend:SetText("")
        return
    end
    local volMa = data.volMa20 or C.EMPTY_TBL
    local w, h = H.frameSize(self, 780, 74)
    local axisW = opts.axisW or 72
    local plotL = 8
    local plotR = max(plotL + 40, w - axisW)
    local padR = opts.rightCushion or 22
    local tightH = (h <= 68)
    local plotB = tightH and 3 or 4
    local plotT = h - (tightH and 14 or 16)
    local plotH = plotT - plotB
    local startX, stepX, _, barW = Charts.ComputeBarGeometry(plotL, plotR, padR, n, opts.maxStepX)

    H.placeRect(self._axisBg, self, plotR, 0, axisW, h, C.COLORS.bgAxis)
    Charts.SetLine(self._axisSep, self, plotR, 0, plotR, h, 1, C.COLORS.borderStrong)

    local maxV = 1
    for i = 1, n do
        if bars[i].volume > maxV then maxV = bars[i].volume end
        if volMa[i] and volMa[i] > maxV then maxV = volMa[i] end
    end
    maxV = maxV * 1.18

    local lastB = bars[n]
    local lastUp = lastB.close >= lastB.open
    local yLast = H.clamp(plotB + (lastB.volume / maxV) * plotH, plotB + 8, plotT - 6)

    local ticks = Charts.NiceTicks(0, maxV, 3, self._tickBuf)
    local gUsed = 0
    for i = 1, #ticks do
        local tv = ticks[i]
        local ty = plotB + (tv / maxV) * plotH
        if tv > 0 and ty >= plotB + 4 and ty <= plotT - 4 and gUsed < 4 then
            gUsed = gUsed + 1
            Charts.SetLine(self._hGrid[gUsed], self, plotL, ty, plotR, ty, 1, C.COLORS.grid)
            local lbl = self._yLabels[gUsed]
            if abs(ty - yLast) >= 17 then
                lbl:ClearAllPoints()
                lbl:SetPoint("RIGHT", self, "BOTTOMLEFT", w - 5, ty)
                lbl:SetText(Charts.FormatCompact(tv))
                H.setTextColor(lbl, C.COLORS.textMuted)
                lbl:Show()
            else
                lbl:Hide()
            end
        end
    end
    H.hidePool(self._hGrid, gUsed + 1)
    H.hidePool(self._yLabels, gUsed + 1)

    local maPts = self._ptsBuf
    local maPool = self._ptsPool
    local maN = 0
    for i = 1, n do
        local b = bars[i]
        local cx = startX + (i - 0.5) * stepX
        local up = b.close >= b.open
        local isSurge = volMa[i] and b.volume >= volMa[i] * 1.35
        local alpha = isSurge and 0.88 or 0.42
        local col = up and C.COLORS.upTv or C.COLORS.downTv
        local bh = max(1, (b.volume / maxV) * plotH)
        H.placeRect(self._bars[i], self, cx - barW * 0.5, plotB, barW, bh, col, alpha)
        if volMa[i] then
            maN = maN + 1
            H.putPt(maPts, maPool, maN, cx, plotB + (volMa[i] / maxV) * plotH)
        end
    end
    H.trimBuf(maPts, maN)
    H.hidePool(self._bars, n + 1)
    H.drawPolyline(self._maLines, self, H.smoothCurvePoints(maPts, 2, plotB, plotT), 1.5, C.COLORS.amber, 0.92)

    self._pill:ClearAllPoints()
    self._pill:SetPoint("LEFT", self, "BOTTOMLEFT", plotR + 2, yLast)
    self._pill:SetSize(axisW - 4, 15)
    H.stylePillBox(self._pill, lastUp and C.COLORS.volUpBg or C.COLORS.volDnBg, lastUp and C.COLORS.upTv or C.COLORS.downTv, C.COLORS.textPrimary, Charts.FormatCompact(lastB.volume))
    self._pill:Show()

    local lastMa = floor((volMa[n] or lastB.volume) + 0.5)
    local rvolIn = tonumber(data.rvol)
    local rvol = (rvolIn and rvolIn == rvolIn and rvolIn >= 0 and rvolIn < 1e9) and rvolIn or (lastB.volume / max(1, lastMa))
    self._legend:SetText(format("VOL %s   MA(20) %s   RVOL %.2fx", Charts.FormatCompact(lastB.volume), Charts.FormatCompact(lastMa), rvol))
end

function Charts.CreateVolumePane(parent)
    local f = CreateFrame("Frame", nil, parent)
    f._tickBuf = {}
    f._ptsBuf = {}
    f._ptsPool = H.preallocPts(C.MAX_BARS)
    f._axisBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f._axisSep = H.createLineObj(f, "ARTWORK", 1)
    f._hGrid = H.createLinePool(f, 4, "BACKGROUND", 2)
    f._yLabels = H.createTextPool(f, 4, 8.5, "regular", "RIGHT")
    f._bars = H.createTexPool(f, C.MAX_BARS, "ARTWORK", 1)
    f._maLines = H.createLinePool(f, C.MAX_BARS * 2, "ARTWORK", 3)
    f._pill = H.createPillBox(f, "OVERLAY", 4, 8.5, "semibold")
    local leg = f:CreateFontString(nil, "OVERLAY")
    Charts.ApplyFont(leg, 8.5, "semibold")
    leg:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -2)
    H.setTextColor(leg, C.COLORS.textSecondary)
    f._legend = leg
    f.Render = H.renderVolumePane
    return f
end

---------------------------------------------------------------------------------------------------
-- 7. CreateOscillatorPane(parent, opts) - RSI(14)+SMA(14) (30/70) or Stoch %K/%D (20/80)
---------------------------------------------------------------------------------------------------
function H.renderOscillatorPane(self, data, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local primary = data and (data.primary or data.rsi14 or data.stochK)
    local secondary = data and (data.secondary or data.rsiSma14 or data.stochD)
    local n = type(primary) == "table" and min(#primary, C.MAX_BARS) or 0
    if n < 2 then
        self._axisBg:Hide(); self._axisSep:Hide(); self._bandShade:Hide(); self._pill:Hide()
        H.hidePool(self._thLines, 1); H.hidePool(self._yLabels, 1)
        H.hidePool(self._leftTags, 1); H.hidePool(self._obStrips, 1); H.hidePool(self._osStrips, 1)
        H.hidePool(self._line1, 1); H.hidePool(self._line2, 1)
        self._legend:SetText("")
        return
    end

    local loBand = opts.loBand or self._loBand or 30
    local hiBand = opts.hiBand or self._hiBand or 70
    local minV = opts.minVal or (loBand == 20 and 0 or 10)
    local maxV = opts.maxVal or (hiBand == 80 and 100 or 90)
    local spanV = max(1, maxV - minV)
    local col1 = opts.color1 or (loBand == 20 and C.COLORS.sky or C.COLORS.purple)
    local col2 = opts.color2 or C.COLORS.amber

    local w, h = H.frameSize(self, 780, 82)
    local axisW = opts.axisW or 72
    local plotL = 8
    local plotR = max(plotL + 40, w - axisW)
    local padR = opts.rightCushion or 22
    local tightH = (h <= 68)
    local plotB = tightH and 5 or 10
    local plotT = h - (tightH and 14 or 16)
    local plotH = max(8, plotT - plotB)
    local startX, stepX = Charts.ComputeBarGeometry(plotL, plotR, padR, n, opts.maxStepX)

    H.placeRect(self._axisBg, self, plotR, 0, axisW, h, C.COLORS.bgAxis)
    Charts.SetLine(self._axisSep, self, plotR, 0, plotR, h, 1, C.COLORS.borderStrong)

    local yHi = plotB + (H.clamp(hiBand, minV, maxV) - minV) / spanV * plotH
    local yMid = plotB + (H.clamp(50, minV, maxV) - minV) / spanV * plotH
    local yLo = plotB + (H.clamp(loBand, minV, maxV) - minV) / spanV * plotH
    H.placeRect(self._bandShade, self, plotL, yLo, plotR - plotL, max(1, yHi - yLo), col1, 0.06)

    Charts.SetLine(self._thLines[1], self, plotL, yHi, plotR, yHi, 1, C.COLORS.downTv, 0.48)
    Charts.SetLine(self._thLines[2], self, plotL, yMid, plotR, yMid, 1, C.COLORS.grid)
    Charts.SetLine(self._thLines[3], self, plotL, yLo, plotR, yLo, 1, C.COLORS.upTv, 0.48)

    local lastV = primary[n] or 50
    local yLastRaw = plotB + (H.clamp(lastV, minV, maxV) - minV) / spanV * plotH
    local yLast = H.clamp(yLastRaw, plotB + 8, max(plotB + 8, plotT - 8))
    local levels = self._lvlBuf
    levels[1][1], levels[1][2], levels[1][3] = hiBand, yHi, C.COLORS.downTv
    levels[2][1], levels[2][2], levels[2][3] = 50, yMid, C.COLORS.textMuted
    levels[3][1], levels[3][2], levels[3][3] = loBand, yLo, C.COLORS.upTv
    local leftUsed = 0
    for i = 1, 3 do
        local lv, ly, lc = levels[i][1], levels[i][2], levels[i][3]
        local rLbl = self._yLabels[i]
        if abs(ly - yLast) >= 17 then
            rLbl:ClearAllPoints()
            rLbl:SetPoint("RIGHT", self, "BOTTOMLEFT", w - 6, ly)
            rLbl:SetText(tostring(lv))
            H.setTextColor(rLbl, lc)
            rLbl:Show()
        else
            rLbl:Hide()
            if lv ~= 50 and leftUsed < 2 and opts.showLeftTags ~= false then
                leftUsed = leftUsed + 1
                local lt = self._leftTags[leftUsed]
                lt:ClearAllPoints()
                lt:SetPoint("LEFT", self, "BOTTOMLEFT", plotL + 4, ly)
                lt:SetSize(18, 11)
                H.stylePillBox(lt, C.COLORS.bgPillDark, lc, lc, tostring(lv))
                lt:Show()
            end
        end
    end
    for i = leftUsed + 1, 2 do self._leftTags[i]:Hide() end

    local pts1, pts2 = self._pts1Buf, self._pts2Buf
    local pool1, pool2 = self._pts1Pool, self._pts2Pool
    local n1, n2 = 0, 0
    local hasSec = type(secondary) == "table"
    for i = 1, n do
        local v1 = primary[i]
        local cx = startX + (i - 0.5) * stepX
        if v1 ~= nil then
            local py = plotB + (H.clamp(v1, minV, maxV) - minV) / spanV * plotH
            n1 = n1 + 1
            H.putPt(pts1, pool1, n1, cx, py)
            if v1 > hiBand then
                H.placeRect(self._obStrips[i], self, cx - stepX * 0.5, yHi, stepX + 0.4, max(1, py - yHi), C.COLORS.downTv, 0.25)
                self._osStrips[i]:Hide()
            elseif v1 < loBand then
                H.placeRect(self._osStrips[i], self, cx - stepX * 0.5, py, stepX + 0.4, max(1, yLo - py), C.COLORS.upTv, 0.25)
                self._obStrips[i]:Hide()
            else
                self._obStrips[i]:Hide()
                self._osStrips[i]:Hide()
            end
        else
            self._obStrips[i]:Hide()
            self._osStrips[i]:Hide()
        end
        if hasSec and secondary[i] ~= nil then
            n2 = n2 + 1
            H.putPt(pts2, pool2, n2, cx, plotB + (H.clamp(secondary[i], minV, maxV) - minV) / spanV * plotH)
        end
    end
    H.trimBuf(pts1, n1)
    H.trimBuf(pts2, n2)
    H.hidePool(self._obStrips, n + 1)
    H.hidePool(self._osStrips, n + 1)

    H.drawPolyline(self._line2, self, H.smoothCurvePoints(pts2, 2, plotB, plotT), 1.3, col2, 0.85)
    H.drawPolyline(self._line1, self, H.smoothCurvePoints(pts1, 2, plotB, plotT), 1.75, col1, 1.0)

    self._pill:ClearAllPoints()
    self._pill:SetPoint("LEFT", self, "BOTTOMLEFT", plotR + 2, yLast)
    self._pill:SetSize(axisW - 4, 15)
    H.stylePillBox(self._pill, loBand == 20 and C.COLORS.oscStochBg or C.COLORS.oscRsiBg, col1, C.COLORS.white, format("%.1f", lastV))
    self._pill:Show()

    local title = opts.title or (loBand == 20 and "STOCH(14,3,3)" or "RSI(14)")
    local valHex = (loBand == 20) and "7DD3FC" or "D8B4FE"
    local sVal = hasSec and secondary[n] or nil
    if sVal then
        self._legend:SetText(format("%s |cff%s%.1f|r   MA %.1f   Zone %d/%d", title, valHex, lastV, sVal, loBand, hiBand))
    else
        self._legend:SetText(format("%s |cff%s%.1f|r   Zone %d/%d", title, valHex, lastV, loBand, hiBand))
    end
end

function Charts.CreateOscillatorPane(parent, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local f = CreateFrame("Frame", nil, parent)
    f._loBand = opts.loBand or 30
    f._hiBand = opts.hiBand or 70
    f._lvlBuf = { { 70, 0, C.COLORS.downTv }, { 50, 0, C.COLORS.textMuted }, { 30, 0, C.COLORS.upTv } }
    f._pts1Buf = {}
    f._pts1Pool = H.preallocPts(C.MAX_BARS)
    f._pts2Buf = {}
    f._pts2Pool = H.preallocPts(C.MAX_BARS)
    f._axisBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f._axisSep = H.createLineObj(f, "ARTWORK", 1)
    f._bandShade = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f._thLines = H.createLinePool(f, 3, "BACKGROUND", 3)
    f._yLabels = H.createTextPool(f, 3, 8.5, "regular", "RIGHT")
    f._leftTags = { H.createPillBox(f, "OVERLAY", 2, 7.5, "semibold"), H.createPillBox(f, "OVERLAY", 2, 7.5, "semibold") }
    f._obStrips = H.createTexPool(f, C.MAX_BARS, "ARTWORK", 1)
    f._osStrips = H.createTexPool(f, C.MAX_BARS, "ARTWORK", 1)
    f._line2 = H.createLinePool(f, C.MAX_BARS * 2, "ARTWORK", 2)
    f._line1 = H.createLinePool(f, C.MAX_BARS * 2, "ARTWORK", 3)
    f._pill = H.createPillBox(f, "OVERLAY", 4, 8.5, "semibold")
    local leg = f:CreateFontString(nil, "OVERLAY")
    Charts.ApplyFont(leg, 8.5, "semibold")
    leg:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -2)
    H.setTextColor(leg, C.COLORS.textSecondary)
    f._legend = leg
    f.Render = H.renderOscillatorPane
    return f
end

---------------------------------------------------------------------------------------------------
-- 8. CreateMacdPane(parent, opts) - 4-Color Histogram + MACD/Signal + ring_node.tga Crosses
---------------------------------------------------------------------------------------------------
function H.renderMacdPane(self, data, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local macdArr = data and (data.macd or data.macdLine)
    local sigArr = data and (data.signal or data.macdSignal or data.macdSig)
    local histArr = data and (data.hist or data.macdHist)
    local n = type(macdArr) == "table" and min(#macdArr, C.MAX_BARS) or 0
    if n < 2 then
        self._axisBg:Hide(); self._axisSep:Hide(); self._zeroLine:Hide(); self._pill:Hide()
        H.hidePool(self._hGrid, 1); H.hidePool(self._yLabels, 1)
        H.hidePool(self._histBars, 1); H.hidePool(self._sigLines, 1); H.hidePool(self._macdLines, 1)
        H.hidePool(self._crossRings, 1)
        self._legend:SetText("")
        return
    end

    local w, h = H.frameSize(self, 780, 96)
    local axisW = opts.axisW or 72
    local plotL = 8
    local plotR = max(plotL + 40, w - axisW)
    local padR = opts.rightCushion or 22
    local tightH = (h <= 68)
    local plotB = tightH and 5 or 6
    local plotT = h - (tightH and 14 or 16)
    local plotH = plotT - plotB
    local startX, stepX, _, barW = Charts.ComputeBarGeometry(plotL, plotR, padR, n, opts.maxStepX)

    H.placeRect(self._axisBg, self, plotR, 0, axisW, h, C.COLORS.bgAxis)
    Charts.SetLine(self._axisSep, self, plotR, 0, plotR, h, 1, C.COLORS.borderStrong)

    local mAbs = 1e-4
    for i = 1, n do
        if macdArr[i] then mAbs = max(mAbs, abs(macdArr[i])) end
        if sigArr and sigArr[i] then mAbs = max(mAbs, abs(sigArr[i])) end
        if histArr and histArr[i] then mAbs = max(mAbs, abs(histArr[i])) end
    end
    mAbs = mAbs * 1.20
    local mDec = (mAbs < 0.01) and 4 or ((mAbs < 0.10) and 3 or 2)
    local mFmt = (mDec == 4 and "%+.4f") or (mDec == 3 and "%+.3f") or "%+.2f"
    local mZero = (mDec == 4 and "0.0000") or (mDec == 3 and "0.000") or "0.00"
    local mEps = max(1e-7, mAbs * 1e-4)
    local inv2M = plotH / (2.0 * mAbs)
    local y0 = plotB + mAbs * inv2M

    Charts.SetLine(self._zeroLine, self, plotL, y0, plotR, y0, 1, C.COLORS.neutral, 0.28)
    local lastM = macdArr[n] or 0
    local lastS = (sigArr and sigArr[n]) or 0
    local lastH = (histArr and histArr[n]) or 0
    local yLast = H.clamp(plotB + (lastM + mAbs) * inv2M, plotB + 8, plotT - 8)

    local ticks = Charts.NiceTicks(-mAbs * 0.9, mAbs * 0.9, 3, self._tickBuf)
    local gUsed = 0
    for i = 1, #ticks do
        local mv = ticks[i]
        local my = plotB + (mv + mAbs) * inv2M
        if my >= plotB + 4 and my <= plotT - 4 and gUsed < 4 then
            gUsed = gUsed + 1
            if abs(mv) > mEps then
                Charts.SetLine(self._hGrid[gUsed], self, plotL, my, plotR, my, 1, C.COLORS.grid)
            else
                self._hGrid[gUsed]:Hide()
            end
            local lbl = self._yLabels[gUsed]
            if abs(my - yLast) >= 17 then
                lbl:ClearAllPoints()
                lbl:SetPoint("RIGHT", self, "BOTTOMLEFT", w - 5, my)
                lbl:SetText(abs(mv) < mEps and mZero or format(mFmt, mv))
                H.setTextColor(lbl, C.COLORS.textMuted)
                lbl:Show()
            else
                lbl:Hide()
            end
        end
    end
    H.hidePool(self._hGrid, gUsed + 1)
    H.hidePool(self._yLabels, gUsed + 1)

    local mPts, sPts = self._mPtsBuf, self._sPtsBuf
    local mPool, sPool = self._mPtsPool, self._sPtsPool
    local mN, sN = 0, 0
    for i = 1, n do
        local cx = startX + (i - 0.5) * stepX
        if macdArr[i] ~= nil then
            mN = mN + 1
            H.putPt(mPts, mPool, mN, cx, plotB + (macdArr[i] + mAbs) * inv2M)
        end
        if sigArr and sigArr[i] ~= nil then
            sN = sN + 1
            H.putPt(sPts, sPool, sN, cx, plotB + (sigArr[i] + mAbs) * inv2M)
        end
        local hv = histArr and histArr[i]
        if hv ~= nil then
            local prevH = (i > 1 and histArr[i - 1]) or hv
            local col
            if hv >= 0 then col = (hv >= prevH) and C.COLORS.upTv or C.COLORS.upDark
            else col = (hv <= prevH) and C.COLORS.downTv or C.COLORS.downDark end
            local yH = plotB + (hv + mAbs) * inv2M
            H.placeRect(self._histBars[i], self, cx - barW * 0.5, min(y0, yH), barW, max(1, abs(yH - y0)), col)
        else
            self._histBars[i]:Hide()
        end
    end
    H.trimBuf(mPts, mN)
    H.trimBuf(sPts, sN)
    H.hidePool(self._histBars, n + 1)
    local mCol = opts.macdColor or C.COLORS.cobalt
    H.drawPolyline(self._sigLines, self, H.smoothCurvePoints(sPts, 2, plotB, plotT), 1.4, C.COLORS.orange, 0.92)
    H.drawPolyline(self._macdLines, self, H.smoothCurvePoints(mPts, 2, plotB, plotT), 1.7, mCol, 1.0)

    local isWarmed
    if opts.isWarmed ~= nil then
        isWarmed = (opts.isWarmed == true)
    elseif data.isWarmed ~= nil then
        isWarmed = (data.isWarmed == true)
    else
        isWarmed = true
    end

    -- Crossover callout rings (ring_node.tga) - suppressed when MACD is still warming up (<34b)
    local crosses = data.crosses
    local cUsed = 0
    if isWarmed and type(crosses) == "table" then
        for i = 1, min(#crosses, C.MAX_MACD_CROSSES) do
            local cr = crosses[i]
            if cr and cr.fracIdx and cr.value then
                cUsed = cUsed + 1
                local ring = self._crossRings[cUsed]
                local rx = startX + (cr.fracIdx - 0.5) * stepX
                local ry = plotB + (cr.value + mAbs) * inv2M
                ring:ClearAllPoints()
                ring:SetPoint("CENTER", self, "BOTTOMLEFT", rx, ry)
                local rc = cr.isBull and C.COLORS.up or C.COLORS.down
                if ring.SetVertexColor then ring:SetVertexColor(rc[1], rc[2], rc[3], 1.0) end
                ring:Show()
            end
        end
    end
    H.hidePool(self._crossRings, cUsed + 1)

    self._pill:ClearAllPoints()
    self._pill:SetPoint("LEFT", self, "BOTTOMLEFT", plotR + 2, yLast)
    self._pill:SetSize(axisW - 4, 15)
    local mPillBg = type(opts.macdPillBg) == "table" and opts.macdPillBg or C.COLORS.macdPillBg
    H.stylePillBox(self._pill, mPillBg, mCol, C.COLORS.white, format(mFmt, lastM))
    self._pill:Show()

    local crossSuffix = ""
    if isWarmed and data.lastCross then
        local lc = data.lastCross
        crossSuffix = format("  |  %s Cross %s", lc.isBull and "Bull" or "Bear", lc.barsAgo == 0 and "NOW" or (tostring(lc.barsAgo) .. "b ago"))
    elseif not isWarmed then
        local bHave = tonumber(opts.barsHave or data.barsHave)
        local bNeed = tonumber(opts.barsNeed or data.barsNeed) or 34
        if bHave then
            crossSuffix = format("  |  (Warmup %d/%db - not voting)", bHave, bNeed)
        else
            crossSuffix = "  |  (Warmup - not voting)"
        end
    end
    local legFmt = (mDec == 4 and "MACD(12,26,9)  %+.4f  Sig %+.4f  Hist %+.4f%s")
        or (mDec == 3 and "MACD(12,26,9)  %+.3f  Sig %+.3f  Hist %+.3f%s")
        or "MACD(12,26,9)  %+.2f  Sig %+.2f  Hist %+.2f%s"
    self._legend:SetText(format(legFmt, lastM, lastS, lastH, crossSuffix))
end

function Charts.CreateMacdPane(parent)
    local f = CreateFrame("Frame", nil, parent)
    f._tickBuf = {}
    f._mPtsBuf = {}
    f._mPtsPool = H.preallocPts(C.MAX_BARS)
    f._sPtsBuf = {}
    f._sPtsPool = H.preallocPts(C.MAX_BARS)
    f._axisBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f._axisSep = H.createLineObj(f, "ARTWORK", 1)
    f._zeroLine = H.createLineObj(f, "BACKGROUND", 2)
    f._hGrid = H.createLinePool(f, 4, "BACKGROUND", 2)
    f._yLabels = H.createTextPool(f, 4, 8.5, "regular", "RIGHT")
    f._histBars = H.createTexPool(f, C.MAX_BARS, "ARTWORK", 1)
    f._sigLines = H.createLinePool(f, C.MAX_BARS * 2, "ARTWORK", 2)
    f._macdLines = H.createLinePool(f, C.MAX_BARS * 2, "ARTWORK", 3)
    f._crossRings = H.createTexPool(f, C.MAX_MACD_CROSSES, "OVERLAY", 2, Charts.AssetPath("ring_node.tga"))
    for i = 1, C.MAX_MACD_CROSSES do f._crossRings[i]:SetSize(8, 8) end
    f._pill = H.createPillBox(f, "OVERLAY", 4, 8.5, "semibold")
    local leg = f:CreateFontString(nil, "OVERLAY")
    Charts.ApplyFont(leg, 8.5, "semibold")
    leg:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -2)
    H.setTextColor(leg, C.COLORS.textSecondary)
    f._legend = leg
    f.Render = H.renderMacdPane
    return f
end

---------------------------------------------------------------------------------------------------
-- 9. CreateGauge(parent, kind, opts) - Fear/Greed (0..100) or Technical Dial (-1..+1)
---------------------------------------------------------------------------------------------------
-- Piecewise-linear tech_dial angle mapping (CCW degrees from straight-up 0 deg):
-- Aligns verdict cutoffs [-1, -0.5, -0.15, +0.15, +0.5, +1] exactly to 36-deg wedge gaps
-- [+90, +54, +18, -18, -54, -90] deg (0.00 deg error at +-0.15 and +-0.50).
function H.techDialAngleDeg(score)
    local sc = H.clamp(tonumber(score) or 0, -1, 1)
    if sc <= -0.50 then
        return 54.0 + (-0.50 - sc) * 72.0
    elseif sc <= -0.15 then
        return 18.0 + ((-0.15 - sc) / 0.35) * 36.0
    elseif sc <= 0.15 then
        return -(sc / 0.15) * 18.0
    elseif sc <= 0.50 then
        return -18.0 - ((sc - 0.15) / 0.35) * 36.0
    end
    return -54.0 - (sc - 0.50) * 72.0
end

Charts.TechDialAngleDeg = H.techDialAngleDeg

function H.renderGauge(self, score, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local w, h = H.frameSize(self, 160, 96)
    local arcW = min(w - 8, (h - 14) * 2)
    local arcH = arcW * 0.5
    local cx = w * 0.5
    local arcBottomY = max(18, h - arcH - 6)
    local pivotY = arcBottomY + arcH * (6.0 / 128.0)

    self._arc:ClearAllPoints()
    self._arc:SetSize(arcW, arcH)
    self._arc:SetPoint("BOTTOM", self, "BOTTOMLEFT", cx, arcBottomY)

    local needleSize = arcH * 1.65
    self._needle:ClearAllPoints()
    self._needle:SetSize(needleSize, needleSize)
    self._needle:SetPoint("CENTER", self, "BOTTOMLEFT", cx, pivotY)

    -- WoW SetRotation is CCW-positive; gauge_needle.tga points STRAIGHT UP (0 rad)
    local rad
    if self._kind == "tech_dial" then
        rad = H.techDialAngleDeg(score) * (pi / 180.0)
    else
        local sc = H.clamp(tonumber(score) or 50, 0, 100)
        rad = (0.5 - sc / 100.0) * pi
    end
    if self._needle.SetRotation then self._needle:SetRotation(rad) end
    self._needle:Show()

    local vc = opts.color or C.COLORS.textPrimary
    if opts.label then
        self._labelFs:ClearAllPoints()
        self._labelFs:SetPoint("TOP", self, "BOTTOMLEFT", cx, pivotY - 4)
        self._labelFs:SetText(tostring(opts.label))
        H.setTextColor(self._labelFs, vc)
        self._labelFs:Show()
    else
        self._labelFs:Hide()
    end
end

function Charts.CreateGauge(parent, kind, opts)
    local f = CreateFrame("Frame", nil, parent)
    f._kind = (kind == "tech_dial") and "tech_dial" or "fear_greed"
    local arcTex = (f._kind == "tech_dial") and "gauge_tech_dial.tga" or "gauge_fear_greed.tga"
    local arc = f:CreateTexture(nil, "ARTWORK", nil, 1)
    if arc.SetTexture then arc:SetTexture(Charts.AssetPath(arcTex)) end
    local needle = f:CreateTexture(nil, "OVERLAY", nil, 2)
    if needle.SetTexture then needle:SetTexture(Charts.AssetPath("gauge_needle.tga")) end
    local lbl = f:CreateFontString(nil, "OVERLAY")
    Charts.ApplyFont(lbl, (opts and opts.labelSize) or 11, "semibold")
    f._arc = arc
    f._needle = needle
    f._labelFs = lbl
    f.Render = H.renderGauge
    return f
end

---------------------------------------------------------------------------------------------------
-- 10. CreateRRGPane(parent, opts) - 4 Quadrants + 100 Axes + Trails + Arrowheads + Collision-Free Labels
---------------------------------------------------------------------------------------------------
function H.ptSegDistSq(px, py, x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    local len2 = dx * dx + dy * dy
    if len2 < 1e-6 then
        local rx, ry = px - x1, py - y1
        return rx * rx + ry * ry
    end
    local t = ((px - x1) * dx + (py - y1) * dy) / len2
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local rx, ry = px - (x1 + t * dx), py - (y1 + t * dy)
    return rx * rx + ry * ry
end

function H.ptSegDist(px, py, x1, y1, x2, y2)
    return sqrt(H.ptSegDistSq(px, py, x1, y1, x2, y2))
end

function H.rrgPlaceLabel(headX, headY, prevX, prevY, cx, cy, lblW, lblH, padL, padB, plotW, plotH, placed, nPlaced, allSegs, nSegs, allDots, nDots, ownHeadIdx)
    local bestX, bestY, bestPen = headX + 10, headY + 10, 1e18
    local radii = C.RRG_RADII
    local rrgAng, rrgCos, rrgSin = C.RRG_ANG, C.RRG_COS, C.RRG_SIN
    local halfW, halfH = lblW * 0.5, lblH * 0.5
    local minBx, maxBx = padL + 5, padL + plotW - lblW - 5
    local minBy, maxBy = padB + 5, padB + plotH - lblH - 5
    local inAng = atan2(prevY - headY, prevX - headX)
    local outAng = atan2(headY - cy, headX - cx)
    local headLeft, headLow = (headX < cx), (headY < cy)
    local edgeTop, edgeBot = padB + plotH - 18, padB + 18

    for ri = 1, #radii do
        local rad = radii[ri]
        local baseRadPen = rad * 0.38
        if baseRadPen < bestPen then
            for ai = 0, 23 do
                local ang = rrgAng[ai]
                local bx = headX + rrgCos[ai] * rad - halfW
                if bx < minBx then bx = minBx elseif bx > maxBx then bx = maxBx end
                local by = headY + rrgSin[ai] * rad - halfH
                if by < minBy then by = minBy elseif by > maxBy then by = maxBy end
                local bx2, by2 = bx + lblW, by + lblH
                local bcx, bcy = bx + halfW, by + halfH

                local dIn = abs(ang - inAng)
                if dIn > pi then dIn = 2.0 * pi - dIn end
                local dOut = abs(ang - outAng)
                if dOut > pi then dOut = 2.0 * pi - dOut end
                local pen = baseRadPen + dOut * 2.0 + (dIn < 0.78 and 130 or 0)

                if bx <= cx + 4 and bx2 >= cx - 4 then pen = pen + 900 end
                if by <= cy + 4 and by2 >= cy - 4 then pen = pen + 900 end
                if (bcx < cx) ~= headLeft then pen = pen + 3800 end
                if (bcy < cy) ~= headLow then pen = pen + 3800 end
                if by2 > edgeTop or by < edgeBot then pen = pen + 140 end

                if pen < bestPen then
                    for piIdx = 1, nPlaced do
                        local pl = placed[piIdx]
                        local px, py, px2, py2 = pl.x, pl.y, pl.x + pl.w, pl.y + pl.h
                        if not (bx2 + 6 < px or bx > px2 + 6 or by2 + 5 < py or by > py2 + 5) then
                            pen = pen + 5000
                            if pen >= bestPen then break end
                        elseif not (bx2 + 10 < px or bx > px2 + 10 or by2 + 8 < py or by > py2 + 8) then
                            pen = pen + 350
                        end
                    end
                end

                if pen < bestPen then
                    local bxDLo, bxDHi = bx - 14, bx2 + 14
                    local byDLo, byDHi = by - 14, by2 + 14
                    for di = 1, nDots do
                        local dt = allDots[di]
                        local dtx, dty = dt.x, dt.y
                        if dtx >= bxDLo and dtx <= bxDHi and dty >= byDLo and dty <= byDHi then
                            local qx = dtx < bx and bx or (dtx > bx2 and bx2 or dtx)
                            local qy = dty < by and by or (dty > by2 and by2 or dty)
                            local dd2 = (dtx - qx) * (dtx - qx) + (dty - qy) * (dty - qy)
                            if di == ownHeadIdx then
                                if dd2 < 100 then pen = pen + 1200 elseif dd2 < 196 then pen = pen + 140 end
                            else
                                if dd2 < 64 then pen = pen + 900 elseif dd2 < 144 then pen = pen + 110 end
                            end
                            if pen >= bestPen then break end
                        end
                    end
                end

                if pen < bestPen then
                    local bxSLo, bxSHi = bx - 16, bx2 + 16
                    local bySLo, bySHi = by - 16, by2 + 16
                    local lx, rx, ty, byIn = bx + 3, bx2 - 3, by2 - 2, by + 2
                    for si = 1, nSegs do
                        local sg = allSegs[si]
                        if sg[6] >= bxSLo and sg[5] <= bxSHi and sg[8] >= bySLo and sg[7] <= bySHi then
                            local a1, b1, a2, b2 = sg[1], sg[2], sg[3], sg[4]
                            local d2 = H.ptSegDistSq(bcx, bcy, a1, b1, a2, b2)
                            if d2 >= 100 then
                                local dL = H.ptSegDistSq(lx, bcy, a1, b1, a2, b2); if dL < d2 then d2 = dL end
                                local dR = H.ptSegDistSq(rx, bcy, a1, b1, a2, b2); if dR < d2 then d2 = dR end
                                local dT = H.ptSegDistSq(bcx, ty, a1, b1, a2, b2); if dT < d2 then d2 = dT end
                                local dB = H.ptSegDistSq(bcx, byIn, a1, b1, a2, b2); if dB < d2 then d2 = dB end
                            end
                            if d2 < 100 then
                                pen = pen + 520
                            elseif d2 < 256 then
                                pen = pen + 120
                            end
                            if pen >= bestPen then break end
                        end
                    end
                end

                if pen < bestPen then
                    bestPen = pen
                    bestX, bestY = bx, by
                end
            end
        end
    end
    return bestX, bestY
end

function H.rrgBtnOnEnter(btn)
    local pane = btn._pane
    if pane and type(pane._onHover) == "function" and btn._entity then
        pane._onHover(btn._entity, btn)
    end
end

function H.rrgBtnOnLeave(btn)
    local pane = btn._pane
    if pane and type(pane._onLeave) == "function" then
        pane._onLeave(btn._entity, btn)
    end
end

function H.rrgBtnOnClick(btn)
    local pane = btn._pane
    if pane and type(pane._onClick) == "function" and btn._entity then
        pane._onClick(btn._entity, btn)
    end
end

function H.renderRRGPane(self, rrgData, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    if type(rrgData) ~= "table" or type(rrgData.entities) ~= "table" or #rrgData.entities == 0 then
        H.hidePool(self._quads, 1); H.hidePool(self._qLabels, 1)
        H.hidePool(self._vGrid, 1); H.hidePool(self._hGrid, 1)
        H.hidePool(self._xLabels, 1); H.hidePool(self._yLabels, 1)
        self._axisX:Hide(); self._axisY:Hide(); self._centerDot:Hide()
        for i = 1, C.MAX_RRG_ENTITIES do
            local sl = self._entities[i]
            H.hidePool(sl.segs, 1); H.hidePool(sl.dots, 1)
            sl.head:Hide(); sl.arrow:Hide(); sl.leader:Hide(); sl.pill:Hide(); sl.btn:Hide()
        end
        self._rrgCacheData = nil; self._rrgCacheEnts = nil; self._rrgCacheNEnt = 0
        return
    end
    if opts.onHover ~= nil then self._onHover = opts.onHover end
    if opts.onLeave ~= nil then self._onLeave = opts.onLeave end
    if opts.onClick ~= nil then self._onClick = opts.onClick end

    local w, h = H.frameSize(self, 440, 320)
    local padL, padR, padB, padT = 34, 12, 24, 12
    local plotW = max(60, w - padL - padR)
    local plotH = max(60, h - padB - padT)
    local minX, maxX = rrgData.minX or 94, rrgData.maxX or 106
    local minY, maxY = rrgData.minY or 94, rrgData.maxY or 106
    local invX = plotW / max(1e-4, maxX - minX)
    local invY = plotH / max(1e-4, maxY - minY)
    local cx = padL + (100 - minX) * invX
    local cy = padB + (100 - minY) * invY

    -- 4 Quadrant Washes (BOTTOMLEFT origin: +Y is UP!)
    H.placeRect(self._quads[1], self, padL, cy, cx - padL, (padB + plotH) - cy, C.COLORS.sky, 0.07)    -- IMPROVING (top-left)
    H.placeRect(self._quads[2], self, cx, cy, (padL + plotW) - cx, (padB + plotH) - cy, C.COLORS.up, 0.08) -- LEADING (top-right)
    H.placeRect(self._quads[3], self, padL, padB, cx - padL, cy - padB, C.COLORS.down, 0.07)           -- LAGGING (bot-left)
    H.placeRect(self._quads[4], self, cx, padB, (padL + plotW) - cx, cy - padB, C.COLORS.amber, 0.07)  -- WEAKENING (bot-right)

    self._qLabels[1]:ClearAllPoints(); self._qLabels[1]:SetPoint("TOPLEFT", self, "BOTTOMLEFT", padL + 6, padB + plotH - 5); self._qLabels[1]:Show()
    self._qLabels[2]:ClearAllPoints(); self._qLabels[2]:SetPoint("TOPRIGHT", self, "BOTTOMLEFT", padL + plotW - 6, padB + plotH - 5); self._qLabels[2]:Show()
    self._qLabels[3]:ClearAllPoints(); self._qLabels[3]:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", padL + 6, padB + 5); self._qLabels[3]:Show()
    self._qLabels[4]:ClearAllPoints(); self._qLabels[4]:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", padL + plotW - 6, padB + 5); self._qLabels[4]:Show()

    -- Gridlines & Axis Ticks (adaptive step 2 or 4 anchored on 100)
    local gxUsed, gyUsed = 0, 0
    local stepX = ((maxX - minX) >= 20) and 4 or 2
    local startX = 100 - floor((100 - minX) / stepX) * stepX
    for v = startX, maxX + 1e-6, stepX do
        if gxUsed < #self._vGrid then
            gxUsed = gxUsed + 1
            local px = padL + (v - minX) * invX
            if v ~= 100 then
                Charts.SetLine(self._vGrid[gxUsed], self, px, padB, px, padB + plotH, 1, C.COLORS.grid)
            else
                self._vGrid[gxUsed]:Hide()
            end
            local xl = self._xLabels[gxUsed]
            xl:ClearAllPoints(); xl:SetPoint("TOP", self, "BOTTOMLEFT", px, padB - 4)
            xl:SetText(tostring(v))
            H.setTextColor(xl, v == 100 and C.COLORS.textPrimary or C.COLORS.textMuted)
            xl:Show()
        end
    end
    H.hidePool(self._vGrid, gxUsed + 1); H.hidePool(self._xLabels, gxUsed + 1)

    local stepY = ((maxY - minY) >= 20) and 4 or 2
    local startY = 100 - floor((100 - minY) / stepY) * stepY
    for v = startY, maxY + 1e-6, stepY do
        if gyUsed < #self._hGrid then
            gyUsed = gyUsed + 1
            local py = padB + (v - minY) * invY
            if v ~= 100 then
                Charts.SetLine(self._hGrid[gyUsed], self, padL, py, padL + plotW, py, 1, C.COLORS.grid)
            else
                self._hGrid[gyUsed]:Hide()
            end
            local yl = self._yLabels[gyUsed]
            yl:ClearAllPoints(); yl:SetPoint("RIGHT", self, "BOTTOMLEFT", padL - 5, py)
            yl:SetText(tostring(v))
            H.setTextColor(yl, v == 100 and C.COLORS.textPrimary or C.COLORS.textMuted)
            yl:Show()
        end
    end
    H.hidePool(self._hGrid, gyUsed + 1); H.hidePool(self._yLabels, gyUsed + 1)

    Charts.SetLine(self._axisX, self, padL, cy, padL + plotW, cy, 1.25, C.COLORS.gridStrong)
    Charts.SetLine(self._axisY, self, cx, padB, cx, padB + plotH, 1.25, C.COLORS.gridStrong)
    self._centerDot:ClearAllPoints(); self._centerDot:SetPoint("CENTER", self, "BOTTOMLEFT", cx, cy); self._centerDot:Show()

    -- Pre-project entity trails, check label cache, and collect smooth AABB segments only on cache miss
    local ents = rrgData.entities
    local nEnt = min(#ents, C.MAX_RRG_ENTITIES)
    local allSegs = self._rrgAllSegs
    local allDots = self._rrgAllDots
    local headDotIdx = self._rrgHeadDotIdx
    local lblCache = self._rrgLabelCache
    local nSegs, nDots = 0, 0
    local projPts, smoothTrails = self._rrgProjPts, self._rrgSmoothPts
    local projPools, smoothPools = self._rrgProjPools, self._rrgSmoothPools

    local cacheKey = opts.cacheKey
    local cacheHit = (self._rrgCacheData == rrgData)
        and (self._rrgCacheEnts == ents)
        and (self._rrgCacheKey == cacheKey)
        and (self._rrgCacheW == w) and (self._rrgCacheH == h)
        and (self._rrgCacheMinX == minX) and (self._rrgCacheMaxX == maxX)
        and (self._rrgCacheMinY == minY) and (self._rrgCacheMaxY == maxY)
        and (self._rrgCacheNEnt == nEnt)

    for i = 1, nEnt do
        local ent = ents[i]
        local pts = ent.pts or C.EMPTY_TBL
        local pp = projPts[i]
        local pPool = projPools[i]
        local m = #pts
        headDotIdx[i] = 0
        for j = 1, m do
            local px = H.clamp(padL + (pts[j].x - minX) * invX, padL, padL + plotW)
            local py = H.clamp(padB + (pts[j].y - minY) * invY, padB, padB + plotH)
            H.putPt(pp, pPool, j, px, py)
            nDots = nDots + 1
            local ds = allDots[nDots]
            if not ds then ds = { x = px, y = py }; allDots[nDots] = ds
            else ds.x = px; ds.y = py end
            if j == m then headDotIdx[i] = nDots end
        end
        H.trimBuf(pp, m)
        local lc = lblCache[i]
        local lblTxt = tostring((nEnt > 6 and ent.short) or ent.id or ent.label or "")
        if cacheHit then
            if (not lc) or lc.m ~= m or lc.ptsRef ~= pts or lc.lblTxt ~= lblTxt
                or (m >= 1 and (lc.firstX ~= pp[1].x or lc.firstY ~= pp[1].y or lc.headX ~= pp[m].x or lc.headY ~= pp[m].y)) then
                cacheHit = false
            end
        end
    end

    if not cacheHit then
        for i = 1, nEnt do
            local pp = projPts[i]
            local m = #pp
            local rrgSteps = (m > 2) and max(1, min(3, floor(C.MAX_RRG_TRAIL / max(1, m - 1)))) or 1
            local sp
            if m >= 3 and rrgSteps > 1 then
                sp = H.smoothCurvePoints2D(pp, rrgSteps, padL, padL + plotW, padB, padB + plotH, smoothTrails[i], smoothPools[i])
            else
                sp = pp
            end
            self._rrgActiveSmooth[i] = sp
            for j = 2, #sp do
                nSegs = nSegs + 1
                local x1, y1, x2, y2 = sp[j - 1].x, sp[j - 1].y, sp[j].x, sp[j].y
                local sg = allSegs[nSegs]
                if not sg then
                    sg = { x1, y1, x2, y2, x1 < x2 and x1 or x2, x1 > x2 and x1 or x2, y1 < y2 and y1 or y2, y1 > y2 and y1 or y2 }
                    allSegs[nSegs] = sg
                else
                    sg[1], sg[2], sg[3], sg[4] = x1, y1, x2, y2
                    sg[5] = x1 < x2 and x1 or x2
                    sg[6] = x1 > x2 and x1 or x2
                    sg[7] = y1 < y2 and y1 or y2
                    sg[8] = y1 > y2 and y1 or y2
                end
            end
        end
    end

    local placed = self._rrgPlaced
    placed[1].x = padL + 2; placed[1].y = padB + plotH - 22; placed[1].w = 82; placed[1].h = 20
    placed[2].x = padL + plotW - 74; placed[2].y = padB + plotH - 22; placed[2].w = 72; placed[2].h = 20
    placed[3].x = padL + 2; placed[3].y = padB + 2; placed[3].w = 72; placed[3].h = 20
    placed[4].x = padL + plotW - 88; placed[4].y = padB + 2; placed[4].w = 86; placed[4].h = 20
    local nPlaced = 4
    local activeSec = opts.activeSector
    local pillBg = self._rrgPillBg
    local pillBrd = self._rrgPillBrd
    local pillTxt = self._rrgPillTxt

    for i = 1, nEnt do
        local ent = ents[i]
        local pp = projPts[i]
        local sp = self._rrgActiveSmooth[i] or pp
        local slot = self._entities[i]
        local isSec = ent.kind == "sector"
        local dimmed = activeSec and (isSec and ent.label ~= activeSec or (not isSec and ent.sector ~= activeSec))
        local alphaMult = dimmed and 0.22 or 1.0
        local col = ent.color or C.COLORS.sky
        local m = #pp
        local sm = #sp

        local segN = min(max(0, sm - 1), C.MAX_RRG_TRAIL)
        for s = 1, segN do
            local frac = s / max(1, segN)
            local thick = isSec and (1.2 + frac * 2.0) or (0.9 + frac * 1.0)
            Charts.SetLine(slot.segs[s], self, sp[s].x, sp[s].y, sp[s + 1].x, sp[s + 1].y, thick, col, (0.30 + frac * 0.68) * alphaMult)
        end
        H.hidePool(slot.segs, segN + 1)

        local dotN = min(max(0, m - 1), #slot.dots)
        for d = 1, dotN do
            local frac = d / max(1, m - 1)
            local dt = slot.dots[d]
            local sz = isSec and (4 + frac * 2) or 4
            dt:SetSize(sz, sz)
            dt:ClearAllPoints(); dt:SetPoint("CENTER", self, "BOTTOMLEFT", pp[d].x, pp[d].y)
            if dt.SetVertexColor then dt:SetVertexColor(col[1], col[2], col[3], (0.45 + frac * 0.5) * alphaMult) end
            dt:Show()
        end
        H.hidePool(slot.dots, dotN + 1)

        local lc = lblCache[i]
        if m >= 2 then
            local head = pp[m]
            local prev = (sm >= 2) and sp[sm - 1] or pp[m - 1]
            local adx, ady = head.x - prev.x, head.y - prev.y
            if (adx * adx + ady * ady) < 1e-4 then
                adx, ady = head.x - pp[m - 1].x, head.y - pp[m - 1].y
            end
            local ang = atan2(ady, adx)
            slot.head:ClearAllPoints(); slot.head:SetPoint("CENTER", self, "BOTTOMLEFT", head.x, head.y)
            slot.head:SetSize(isSec and 10 or 7, isSec and 10 or 7)
            if slot.head.SetVertexColor then slot.head:SetVertexColor(col[1], col[2], col[3], alphaMult) end
            slot.head:Show()

            local tipX = head.x - cos(ang) * (isSec and 6 or 4)
            local tipY = head.y - sin(ang) * (isSec and 6 or 4)
            slot.arrow:ClearAllPoints(); slot.arrow:SetPoint("CENTER", self, "BOTTOMLEFT", tipX, tipY)
            slot.arrow:SetSize(isSec and 11 or 8, isSec and 11 or 8)
            if slot.arrow.SetRotation then slot.arrow:SetRotation(ang) end
            if slot.arrow.SetVertexColor then slot.arrow:SetVertexColor(col[1], col[2], col[3], alphaMult) end
            slot.arrow:Show()

            local lblTxt = tostring((nEnt > 6 and ent.short) or ent.id or ent.label or "")
            local lblW, lblH, bx, by
            if cacheHit and lc and lc.valid then
                bx, by, lblW, lblH = lc.bx, lc.by, lc.w, lc.h
            else
                lblW = max(36, #lblTxt * 5.8 + 10)
                lblH = 15
                bx, by = H.rrgPlaceLabel(head.x, head.y, pp[m - 1].x, pp[m - 1].y, cx, cy, lblW, lblH, padL, padB, plotW, plotH, placed, nPlaced, allSegs, nSegs, allDots, nDots, headDotIdx[i])
                nPlaced = nPlaced + 1
                local pl = placed[nPlaced]
                pl.x = bx; pl.y = by; pl.w = lblW; pl.h = lblH
                if lc then
                    lc.bx, lc.by, lc.w, lc.h = bx, by, lblW, lblH
                    lc.firstX, lc.firstY = pp[1].x, pp[1].y
                    lc.headX, lc.headY = head.x, head.y
                    lc.ptsRef = ent.pts or C.EMPTY_TBL
                    lc.lblTxt = lblTxt
                    lc.m = m
                    lc.valid = true
                end
            end

            local nearX = H.clamp(head.x, bx, bx + lblW)
            local nearY = H.clamp(head.y, by, by + lblH)
            local ldx, ldy = nearX - head.x, nearY - head.y
            local ldist = sqrt(ldx * ldx + ldy * ldy)
            if ldist > 8 then
                local rim = isSec and 5.5 or 4.0
                local ux, uy = ldx / ldist, ldy / ldist
                Charts.SetLine(slot.leader, self, head.x + ux * rim, head.y + uy * rim, nearX, nearY, 1, col, 0.55 * alphaMult)
            else
                slot.leader:Hide()
            end

            slot.pill:ClearAllPoints()
            slot.pill:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", bx, by)
            slot.pill:SetSize(lblW, lblH)
            pillBg[1], pillBg[2], pillBg[3], pillBg[4] = 0.04, 0.06, 0.09, 0.94 * alphaMult
            pillBrd[1], pillBrd[2], pillBrd[3], pillBrd[4] = col[1], col[2], col[3], 0.85 * alphaMult
            if isSec then
                pillTxt[1], pillTxt[2], pillTxt[3], pillTxt[4] = 0.96, 0.98, 1.0, alphaMult
            else
                pillTxt[1], pillTxt[2], pillTxt[3], pillTxt[4] = col[1], col[2], col[3], alphaMult
            end
            H.stylePillBox(slot.pill, pillBg, pillBrd, pillTxt, lblTxt)
            slot.pill:Show()

            slot.btn._entity = ent
            slot.btn:ClearAllPoints()
            slot.btn:SetPoint("CENTER", self, "BOTTOMLEFT", head.x, head.y)
            slot.btn:SetSize(20, 20)
            slot.btn:Show()
        else
            if lc then
                lc.m = m
                lc.ptsRef = ent.pts or C.EMPTY_TBL
                lc.lblTxt = tostring((nEnt > 6 and ent.short) or ent.id or ent.label or "")
                if m >= 1 then lc.firstX, lc.firstY, lc.headX, lc.headY = pp[1].x, pp[1].y, pp[m].x, pp[m].y end
                lc.valid = false
            end
            slot.head:Hide(); slot.arrow:Hide(); slot.leader:Hide(); slot.pill:Hide(); slot.btn:Hide()
        end
    end

    if not cacheHit then
        self._rrgCacheData = rrgData
        self._rrgCacheEnts = ents
        self._rrgCacheKey = cacheKey
        self._rrgCacheW = w
        self._rrgCacheH = h
        self._rrgCacheMinX = minX
        self._rrgCacheMaxX = maxX
        self._rrgCacheMinY = minY
        self._rrgCacheMaxY = maxY
        self._rrgCacheNEnt = nEnt
        self._rrgSolveCount = (self._rrgSolveCount or 0) + 1
    end

    for i = nEnt + 1, C.MAX_RRG_ENTITIES do
        local sl = self._entities[i]
        H.hidePool(sl.segs, 1); H.hidePool(sl.dots, 1)
        sl.head:Hide(); sl.arrow:Hide(); sl.leader:Hide(); sl.pill:Hide(); sl.btn:Hide()
    end
end

function Charts.CreateRRGPane(parent, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local f = CreateFrame("Frame", nil, parent)
    f._onHover = opts.onHover
    f._onLeave = opts.onLeave
    f._onClick = opts.onClick

    f._rrgAllSegs = {}
    for i = 1, C.MAX_RRG_ENTITIES * (C.MAX_RRG_TRAIL + 2) do
        f._rrgAllSegs[i] = { 0, 0, 0, 0, 0, 0, 0, 0 }
    end
    f._rrgAllDots = H.preallocPts(C.MAX_RRG_ENTITIES * (C.MAX_RRG_DOTS + 2))
    f._rrgHeadDotIdx = {}
    f._rrgLabelCache = {}
    for i = 1, C.MAX_RRG_ENTITIES do
        f._rrgHeadDotIdx[i] = 0
        f._rrgLabelCache[i] = { bx = 0, by = 0, w = 0, h = 0, firstX = 0, firstY = 0, headX = 0, headY = 0, ptsRef = nil, lblTxt = nil, m = 0, valid = false }
    end
    f._rrgSolveCount = 0
    f._rrgPlaced = {}
    for i = 1, C.MAX_RRG_ENTITIES + 4 do
        f._rrgPlaced[i] = { x = 0, y = 0, w = 0, h = 0 }
    end
    f._rrgProjPts = {}
    f._rrgProjPools = {}
    f._rrgSmoothPts = {}
    f._rrgSmoothPools = {}
    f._rrgActiveSmooth = {}
    for i = 1, C.MAX_RRG_ENTITIES do
        f._rrgProjPts[i] = {}
        f._rrgProjPools[i] = H.preallocPts(C.MAX_RRG_DOTS + 2)
        f._rrgSmoothPts[i] = {}
        f._rrgSmoothPools[i] = H.preallocPts(C.MAX_RRG_TRAIL + 2)
    end
    f._rrgPillBg = { 0.04, 0.06, 0.09, 0.94 }
    f._rrgPillBrd = { 1, 1, 1, 0.85 }
    f._rrgPillTxt = { 0.96, 0.98, 1.0, 1.0 }

    f._quads = H.createTexPool(f, 4, "BACKGROUND", 1)
    local qNames = { { "IMPROVING", C.COLORS.sky }, { "LEADING", C.COLORS.up }, { "LAGGING", C.COLORS.down }, { "WEAKENING", C.COLORS.amber } }
    f._qLabels = {}
    for i = 1, 4 do
        local ql = f:CreateFontString(nil, "ARTWORK")
        Charts.ApplyFont(ql, 8.5, "semibold")
        H.setTextColor(ql, qNames[i][2], 0.88)
        ql:SetText(qNames[i][1])
        f._qLabels[i] = ql
    end

    f._vGrid = H.createLinePool(f, 16, "BACKGROUND", 2)
    f._hGrid = H.createLinePool(f, 16, "BACKGROUND", 2)
    f._xLabels = H.createTextPool(f, 16, 8.5, "regular", "CENTER")
    f._yLabels = H.createTextPool(f, 16, 8.5, "regular", "RIGHT")
    f._axisX = H.createLineObj(f, "ARTWORK", 1)
    f._axisY = H.createLineObj(f, "ARTWORK", 1)
    local cDot = f:CreateTexture(nil, "ARTWORK", nil, 2)
    if cDot.SetTexture then cDot:SetTexture(Charts.AssetPath("dot_node.tga")) end
    cDot:SetSize(6, 6)
    if cDot.SetVertexColor then cDot:SetVertexColor(0.4, 0.48, 0.58, 1) end
    f._centerDot = cDot

    f._entities = {}
    for i = 1, C.MAX_RRG_ENTITIES do
        local hd = f:CreateTexture(nil, "OVERLAY", nil, 3)
        if hd.SetTexture then hd:SetTexture(Charts.AssetPath("dot_node.tga")) end
        hd:Hide()
        local arr = f:CreateTexture(nil, "OVERLAY", nil, 4)
        if arr.SetTexture then arr:SetTexture(Charts.AssetPath("arrow_head.tga")) end
        arr:Hide()
        local btn = CreateFrame("Button", nil, f)
        btn._pane = f
        btn:SetScript("OnEnter", H.rrgBtnOnEnter)
        btn:SetScript("OnLeave", H.rrgBtnOnLeave)
        btn:SetScript("OnClick", H.rrgBtnOnClick)
        btn:Hide()
        f._entities[i] = {
            segs = H.createLinePool(f, C.MAX_RRG_TRAIL, "ARTWORK", 3),
            dots = H.createTexPool(f, C.MAX_RRG_DOTS, "OVERLAY", 1, Charts.AssetPath("dot_node.tga")),
            head = hd,
            arrow = arr,
            leader = H.createLineObj(f, "OVERLAY", 1),
            pill = H.createPillBox(f, "OVERLAY", 5, 8, "semibold"),
            btn = btn,
        }
    end
    f.Render = H.renderRRGPane
    return f
end

---------------------------------------------------------------------------------------------------
-- 11. CreateTreemapPane(parent, opts)
---------------------------------------------------------------------------------------------------
function H.tmTileOnEnter(btn)
    local pane = btn._pane
    if btn._border then H.setTexSolid(btn._border, C.COLORS.white, 0.95) end
    if pane and type(pane._onHover) == "function" and btn._tileData then
        pane._onHover(btn._tileData, btn)
    end
end

function H.tmTileOnLeave(btn)
    local pane = btn._pane
    if btn._border then H.setTexSolid(btn._border, C.COLORS.bgCanvas, 0.70) end
    if pane and type(pane._onLeave) == "function" then
        pane._onLeave(btn._tileData, btn)
    end
end

function H.tmTileOnClick(btn)
    local pane = btn._pane
    if pane and type(pane._onClick) == "function" and btn._tileData then
        pane._onClick(btn._tileData, btn)
    end
end

function H.renderTreemapPane(self, tmData, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    if type(tmData) ~= "table" or type(tmData.sectors) ~= "table" or #tmData.sectors == 0 then
        for i = 1, C.MAX_TM_SECTORS do self._secBoxes[i].frame:Hide() end
        for i = 1, C.MAX_TM_TILES do self._tiles[i]:Hide() end
        return
    end
    if opts.onHover ~= nil then self._onHover = opts.onHover end
    if opts.onLeave ~= nil then self._onLeave = opts.onLeave end
    if opts.onClick ~= nil then self._onClick = opts.onClick end

    local w, h = H.frameSize(self, 620, 320)
    local pad = 4
    local innerW, innerH = max(40, w - pad * 2), max(40, h - pad * 2)
    local nSec = min(#tmData.sectors, C.MAX_TM_SECTORS)
    local hdrH = nSec > 5 and 15 or 18
    local activeSec = opts.activeSector
    local tileIdx = 0

    local maxSecR = pad + innerW - 2
    local maxSecB = pad + innerH - 2
    for si = 1, nSec do
        local sec = tmData.sectors[si]
        local box = self._secBoxes[si]
        local sx = pad + sec.x * innerW + 2
        local syTop = pad + sec.y * innerH + 2
        local sw = min(max(20, sec.w * innerW - 4), max(16, maxSecR - sx))
        local sh = min(max(28, sec.h * innerH - 4), max(20, maxSecB - syTop))
        local syBot = h - (syTop + sh)
        local dimmed = activeSec and activeSec ~= sec.name

        box.frame:ClearAllPoints()
        box.frame:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", sx, syBot)
        box.frame:SetSize(sw, sh)
        if box.frame.SetAlpha then box.frame:SetAlpha(dimmed and 0.35 or 1.0) end
        H.setTexSolid(box.bg, C.COLORS.tmSecBg)
        H.setTexSolid(box.hdrBg, C.COLORS.tmHdrBg)
        box.hdrBg:SetHeight(hdrH - 1)
        box.accent:SetHeight(hdrH - 1)
        H.setTexSolid(box.accent, sec.color or C.COLORS.up)
        local showPct = (sw > 80)
        local pctStr = showPct and Charts.FormatPct(sec.wChg, 1, true) or ""
        local pctReserve = showPct and max(38, #pctStr * 5.4 + 10) or 10
        local hdrTitleW = max(12, sw - pctReserve - 4)
        if box.title.SetWidth then box.title:SetWidth(hdrTitleW) end
        local fullUpper = (sec.name or ""):upper()
        local estFullW = #fullUpper * 5.6 + 2
        box.title:SetText((estFullW <= hdrTitleW) and fullUpper or (sec.short or fullUpper))
        if showPct then
            box.pct:SetText(pctStr)
            H.setTextColor(box.pct, sec.wChg >= 0 and C.COLORS.up or C.COLORS.down)
            box.pct:Show()
        else
            box.pct:Hide()
        end
        box.frame:Show()

        local inL = sx + 2
        local inR = sx + sw - 2
        local inT = syTop + hdrH + 2
        local inB = syTop + sh - 2
        local tAreaW = max(4, inR - inL)
        local tAreaH = max(4, inB - inT)
        local tiles = sec.tiles or C.EMPTY_TBL
        for ti = 1, #tiles do
            if tileIdx < C.MAX_TM_TILES then
                tileIdx = tileIdx + 1
                local td = tiles[ti]
                local tb = self._tiles[tileIdx]
                local x0 = inL + H.clamp(td.x or 0, 0, 1) * tAreaW
                local x1 = inL + H.clamp((td.x or 0) + (td.w or 0), 0, 1) * tAreaW
                local y0 = inT + H.clamp(td.y or 0, 0, 1) * tAreaH
                local y1 = inT + H.clamp((td.y or 0) + (td.h or 0), 0, 1) * tAreaH
                local padX = ((x1 - x0) >= 18) and 1 or 0
                local padY = ((y1 - y0) >= 18) and 1 or 0
                local tx = H.clamp(x0 + padX, inL, max(inL, inR - 1))
                local tyTop = H.clamp(y0 + padY, inT, max(inT, inB - 1))
                local tw = min(max(1, (x1 - x0) - padX * 2), max(1, inR - tx))
                local th = min(max(1, (y1 - y0) - padY * 2), max(1, inB - tyTop))
                local tyBot = h - (tyTop + th)

                tb._tileData = td
                tb:ClearAllPoints()
                tb:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", tx, tyBot)
                tb:SetSize(tw, th)
                if tb.SetAlpha then tb:SetAlpha(dimmed and 0.35 or 1.0) end
                H.setTexSolid(tb._fill, td.fillRgb or C.COLORS.bgCardAlt)
                H.setTexSolid(tb._border, C.COLORS.bgCanvas, 0.70)

                local minD = min(tw, th)
                local showPctTile = (tw >= 30 and th >= 22)
                local wideThin = (not showPctTile) and (tw >= 62 and th >= 13 and th < 22)
                local showSub = (tw >= 86 and th >= 60)
                local showNm = (tw >= 106 and th >= 80)
                local symTxt = tostring(td.sym or "")
                local pctTxt = Charts.FormatPct(td.chg1d, (tw < 38 or wideThin) and 1 or 2, true)
                local primaryTxt = wideThin and (symTxt .. " " .. pctTxt) or symTxt
                local baseTSz = wideThin and min(8.2, th - 4)
                    or (minD > 100 and 13 or (minD > 68 and 11 or ((tw >= 48 and th >= 30) and 8.8 or (showPctTile and 7.6 or 7.0))))
                local basePSz = minD > 100 and 10.5 or (minD > 68 and 9.0 or ((tw >= 48 and th >= 30) and 7.6 or 6.6))
                local availW = max(10, tw - 3)
                local maxHFont = max(5.0, th - 2.0)
                local tSz = H.clamp(min(baseTSz, maxHFont, availW / max(1, #primaryTxt * (wideThin and 0.58 or 0.64))), 5.0, 13.0)
                local pSz = H.clamp(min(basePSz, availW / max(1, #pctTxt * 0.58)), 5.5, 10.5)
                Charts.ApplyFont(tb._sym, tSz, "semibold")
                Charts.ApplyFont(tb._pct, pSz, "semibold")
                tb._sym:SetText(primaryTxt)
                tb._pct:SetText(pctTxt)

                local compactTile = (not showSub and th < 32)
                local yOff = not showPctTile and 0 or (showNm and 11 or (showSub and 7 or (compactTile and 4.2 or 4.8)))
                local pctGap = compactTile and -1 or -2
                tb._sym:ClearAllPoints(); tb._sym:SetPoint("CENTER", tb, "CENTER", 0, yOff)
                if tw >= 14 and th >= 6.5 then
                    tb._sym:Show()
                else
                    tb._sym:Hide()
                end
                if showPctTile then
                    tb._pct:ClearAllPoints(); tb._pct:SetPoint("TOP", tb._sym, "BOTTOM", 0, pctGap)
                    tb._pct:Show()
                else
                    tb._pct:Hide()
                end
                if showSub then
                    tb._sub:ClearAllPoints()
                    tb._sub:SetPoint("TOP", tb._pct, "BOTTOM", 0, -2)
                    tb._sub:SetPoint("LEFT", tb, "LEFT", 3, 0)
                    tb._sub:SetPoint("RIGHT", tb, "RIGHT", -3, 0)
                    tb._sub:SetText(format("%.2fg | %sg", td.last or 0, Charts.FormatCompact(td.turnover24h or 0)))
                    tb._sub:Show()
                else
                    tb._sub:Hide()
                end
                if showNm then
                    tb._name:ClearAllPoints()
                    tb._name:SetPoint("BOTTOM", tb, "BOTTOM", 0, 5)
                    tb._name:SetPoint("LEFT", tb, "LEFT", 3, 0)
                    tb._name:SetPoint("RIGHT", tb, "RIGHT", -3, 0)
                    tb._name:SetText(td.name or "")
                    tb._name:Show()
                else
                    tb._name:Hide()
                end
                tb:Show()
            end
        end
    end

    for i = nSec + 1, C.MAX_TM_SECTORS do self._secBoxes[i].frame:Hide() end
    for i = tileIdx + 1, C.MAX_TM_TILES do self._tiles[i]:Hide() end
end

function Charts.CreateTreemapPane(parent, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local f = CreateFrame("Frame", nil, parent)
    f._onHover = opts.onHover
    f._onLeave = opts.onLeave
    f._onClick = opts.onClick

    f._secBoxes = {}
    for i = 1, C.MAX_TM_SECTORS do
        local sf = CreateFrame("Frame", nil, f)
        local bg = sf:CreateTexture(nil, "BACKGROUND", nil, 1); bg:SetAllPoints(sf)
        local hdr = sf:CreateTexture(nil, "ARTWORK", nil, 1)
        hdr:SetPoint("TOPLEFT", sf, "TOPLEFT", 1, -1); hdr:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -1, -1); hdr:SetHeight(17)
        local acc = sf:CreateTexture(nil, "ARTWORK", nil, 2)
        acc:SetPoint("TOPLEFT", sf, "TOPLEFT", 1, -1); acc:SetSize(3, 17)
        local ttl = sf:CreateFontString(nil, "OVERLAY")
        Charts.ApplyFont(ttl, 8.5, "semibold"); ttl:SetPoint("LEFT", hdr, "LEFT", 6, 0); H.setTextColor(ttl, C.COLORS.textPrimary)
        if ttl.SetWordWrap then ttl:SetWordWrap(false) end
        if ttl.SetJustifyH then ttl:SetJustifyH("LEFT") end
        local pct = sf:CreateFontString(nil, "OVERLAY")
        Charts.ApplyFont(pct, 8.5, "semibold"); pct:SetPoint("RIGHT", hdr, "RIGHT", -5, 0)
        sf:Hide()
        f._secBoxes[i] = { frame = sf, bg = bg, hdrBg = hdr, accent = acc, title = ttl, pct = pct }
    end

    f._tiles = {}
    for i = 1, C.MAX_TM_TILES do
        local tb = CreateFrame("Button", nil, f)
        tb._pane = f
        local brd = tb:CreateTexture(nil, "BACKGROUND", nil, 2); brd:SetAllPoints(tb)
        local fill = tb:CreateTexture(nil, "ARTWORK", nil, 2)
        fill:SetPoint("TOPLEFT", tb, "TOPLEFT", 1, -1); fill:SetPoint("BOTTOMRIGHT", tb, "BOTTOMRIGHT", -1, 1)
        local sym = tb:CreateFontString(nil, "OVERLAY"); Charts.ApplyFont(sym, 11, "semibold"); H.setTextColor(sym, C.COLORS.white)
        if sym.SetWordWrap then sym:SetWordWrap(false) end
        local pct = tb:CreateFontString(nil, "OVERLAY"); Charts.ApplyFont(pct, 9.5, "semibold"); H.setTextColor(pct, C.COLORS.white)
        if pct.SetWordWrap then pct:SetWordWrap(false) end
        local sub = tb:CreateFontString(nil, "OVERLAY"); Charts.ApplyFont(sub, 8, "regular"); H.setTextColor(sub, { 0.96, 0.98, 1.00, 0.96 })
        if sub.SetWordWrap then sub:SetWordWrap(false) end
        if sub.SetJustifyH then sub:SetJustifyH("CENTER") end
        local nm  = tb:CreateFontString(nil, "OVERLAY"); Charts.ApplyFont(nm, 8, "semibold"); H.setTextColor(nm, { 0.96, 0.98, 1.00, 0.96 })
        if nm.SetWordWrap then nm:SetWordWrap(false) end
        if nm.SetJustifyH then nm:SetJustifyH("CENTER") end
        tb._border = brd; tb._fill = fill; tb._sym = sym; tb._pct = pct; tb._sub = sub; tb._name = nm
        tb:SetScript("OnEnter", H.tmTileOnEnter)
        tb:SetScript("OnLeave", H.tmTileOnLeave)
        tb:SetScript("OnClick", H.tmTileOnClick)
        tb:Hide()
        f._tiles[i] = tb
    end
    f.Render = H.renderTreemapPane
    return f
end

---------------------------------------------------------------------------------------------------
-- 12. CreateCorrelationMatrix(parent, opts) - 8x8 Diverging Heatmap + Cell Values + Tooltips
---------------------------------------------------------------------------------------------------
function H.corrCellColor(r, isDiag, bgOut)
    if isDiag then
        return C.COLORS.corrDiagBg, C.COLORS.corrDiagTxt
    end
    local ar = min(1.0, abs(r or 0))
    local nr, ng, nb = 0.102, 0.137, 0.196
    local bg = bgOut or {}
    if r >= 0 then
        bg[1] = nr + (0.047 - nr) * ar
        bg[2] = ng + (0.604 - ng) * ar
        bg[3] = nb + (0.486 - nb) * ar
        bg[4] = 1.0
        local txt = ar >= 0.42 and C.COLORS.white or (ar >= 0.18 and C.COLORS.textPrimary or C.COLORS.textSecondary)
        return bg, txt
    end
    bg[1] = nr + (0.761 - nr) * ar
    bg[2] = ng + (0.102 - ng) * ar
    bg[3] = nb + (0.251 - nb) * ar
    bg[4] = 1.0
    local txt = ar >= 0.40 and C.COLORS.corrNegHiTxt or (ar >= 0.18 and C.COLORS.corrNegMidTxt or C.COLORS.textSecondary)
    return bg, txt
end

function H.corrSplitOff(splits, idx1, cGap)
    local ex = 0
    for s = 1, #splits do
        if idx1 > splits[s] then ex = ex + cGap end
    end
    return ex
end

function H.corrCellOnEnter(btn)
    local pane = btn._pane
    if btn._border then H.setTexSolid(btn._border, C.COLORS.sky, 0.95) end
    if pane and type(pane._onHover) == "function" and btn._cellInfo then
        pane._onHover(btn._cellInfo, btn)
    end
end

function H.corrCellOnLeave(btn)
    local pane = btn._pane
    if btn._border then H.setTexSolid(btn._border, C.COLORS.bgCanvas, 0.85) end
    if pane and type(pane._onLeave) == "function" then
        pane._onLeave(btn._cellInfo, btn)
    end
end

function H.clearCorrelationMatrix(self)
    H.hidePool(self._colBars, 1); H.hidePool(self._rowBars, 1)
    H.hidePool(self._colLabels, 1); H.hidePool(self._rowLabels, 1)
    H.hidePool(self._divLines, 1)
    for idx = 1, #self._cells do
        if self._cells[idx] then self._cells[idx]:Hide() end
    end
end

function H.renderCorrelationMatrix(self, corrData, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    if type(corrData) ~= "table" or type(corrData.matrix) ~= "table" then
        H.clearCorrelationMatrix(self)
        return
    end
    if opts.onHover ~= nil then self._onHover = opts.onHover end
    if opts.onLeave ~= nil then self._onLeave = opts.onLeave end

    local tickers = corrData.tickers or C.EMPTY_TBL
    local meta = corrData.tickerMeta or C.EMPTY_TBL
    local mat = corrData.matrix
    local splits = corrData.clusterSplits or C.EMPTY_TBL
    local n = min(#tickers, C.MAX_CORR_N)
    if n < 2 then
        H.clearCorrelationMatrix(self)
        return
    end

    local w, h = H.frameSize(self, 440, 230)
    local lblW, hdrH = 48, 22
    local gap, cGap = 2, 3
    local activeSplits = 0
    for s = 1, #splits do
        if splits[s] < n then activeSplits = activeSplits + 1 end
    end
    local extraTot = activeSplits * cGap
    local cellW = max(24, (w - lblW - 6 - (n - 1) * gap - extraTot) / n)
    local cellH = max(16, (h - hdrH - 6 - (n - 1) * gap - extraTot) / n)

    for j = 1, n do
        local x = lblW + (j - 1) * (cellW + gap) + H.corrSplitOff(splits, j, cGap)
        local cx = x + cellW * 0.5
        local secCol = (meta[j] and meta[j].color) or C.COLORS.sky
        H.placeRect(self._colBars[j], self, cx - 10, h - 5, 20, 2, secCol, 0.90)
        local cl = self._colLabels[j]
        cl:ClearAllPoints(); cl:SetPoint("CENTER", self, "BOTTOMLEFT", cx, h - 13)
        cl:SetText(tickers[j])
        H.setTextColor(cl, C.COLORS.textSecondary)
        cl:Show()
    end
    H.hidePool(self._colBars, n + 1); H.hidePool(self._colLabels, n + 1)

    local totalW = n * cellW + (n - 1) * gap + extraTot
    local totalH = n * cellH + (n - 1) * gap + extraTot
    local dUsed = 0
    for s = 1, min(#splits, 4) do
        local sp = splits[s]
        if sp < n then
            local spOff = H.corrSplitOff(splits, sp + 1, cGap)
            local vx = lblW + sp * (cellW + gap) + spOff - (gap + cGap) * 0.5
            local hy = h - hdrH - sp * (cellH + gap) - spOff + (gap + cGap) * 0.5
            dUsed = dUsed + 1
            Charts.SetLine(self._divLines[dUsed], self, vx, h - hdrH - totalH, vx, h - hdrH, 1, C.COLORS.borderStrong, 0.85)
            dUsed = dUsed + 1
            Charts.SetLine(self._divLines[dUsed], self, lblW, hy, lblW + totalW, hy, 1, C.COLORS.borderStrong, 0.85)
        end
    end
    H.hidePool(self._divLines, dUsed + 1)

    local bgBuf = self._corrBgBuf
    local winKey = corrData.windowKey or "30D"
    local annVols = corrData.annVols
    for i = 1, n do
        local yTop = hdrH + (i - 1) * (cellH + gap) + H.corrSplitOff(splits, i, cGap)
        local yBot = h - yTop - cellH
        local secCol = (meta[i] and meta[i].color) or C.COLORS.sky
        H.placeRect(self._rowBars[i], self, 4, yBot + 4, 2.5, max(4, cellH - 8), secCol, 0.90)
        local rl = self._rowLabels[i]
        rl:ClearAllPoints(); rl:SetPoint("RIGHT", self, "BOTTOMLEFT", lblW - 6, yBot + cellH * 0.5)
        rl:SetText(tickers[i])
        H.setTextColor(rl, C.COLORS.textSecondary)
        rl:Show()

        for j = 1, n do
            local idx = (i - 1) * C.MAX_CORR_N + j
            local btn = self._cells[idx]
            local x = lblW + (j - 1) * (cellW + gap) + H.corrSplitOff(splits, j, cGap)
            local r = (mat[i] and mat[i][j]) or 0
            local isDiag = (i == j)
            local bg, txtCol = H.corrCellColor(r, isDiag, bgBuf)
            local rClean = abs(r) < 0.005 and 0 or r
            local lbl = isDiag and "1.00" or (rClean > 0 and format("+%.2f", rClean) or (rClean == 0 and "0.00" or format("%.2f", rClean)))

            local ci = btn._cellInfo
            ci.i = i; ci.j = j; ci.a = tickers[i]; ci.b = tickers[j]
            ci.r = r; ci.isDiag = isDiag
            ci.annVol = annVols and annVols[i] or nil
            ci.windowKey = winKey

            btn:ClearAllPoints()
            btn:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, yBot)
            btn:SetSize(cellW, cellH)
            H.setTexSolid(btn._border, C.COLORS.bgCanvas, 0.85)
            H.setTexSolid(btn._fill, bg)
            btn._txt:SetText(lbl)
            H.setTextColor(btn._txt, txtCol)
            btn:Show()
        end
    end
    for i = 1, C.MAX_CORR_N do
        local jStart = (i <= n) and (n + 1) or 1
        for j = jStart, C.MAX_CORR_N do
            local cBtn = self._cells[(i - 1) * C.MAX_CORR_N + j]
            if cBtn then cBtn:Hide() end
        end
    end
    H.hidePool(self._rowBars, n + 1); H.hidePool(self._rowLabels, n + 1)
end

function Charts.CreateCorrelationMatrix(parent, opts)
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local f = CreateFrame("Frame", nil, parent)
    f._onHover = opts.onHover
    f._onLeave = opts.onLeave
    f._corrBgBuf = { 0, 0, 0, 1 }

    f._colBars = H.createTexPool(f, C.MAX_CORR_N, "ARTWORK", 1)
    f._rowBars = H.createTexPool(f, C.MAX_CORR_N, "ARTWORK", 1)
    f._colLabels = H.createTextPool(f, C.MAX_CORR_N, 8.5, "semibold", "CENTER")
    f._rowLabels = H.createTextPool(f, C.MAX_CORR_N, 8.5, "semibold", "RIGHT")
    f._divLines = H.createLinePool(f, 8, "OVERLAY", 1)

    f._cells = {}
    for idx = 1, C.MAX_CORR_N * C.MAX_CORR_N do
        local btn = CreateFrame("Button", nil, f)
        btn._pane = f
        btn._cellInfo = {}
        local brd = btn:CreateTexture(nil, "BACKGROUND", nil, 1); brd:SetAllPoints(btn)
        local fill = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        fill:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1); fill:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
        local txt = btn:CreateFontString(nil, "OVERLAY")
        Charts.ApplyFont(txt, 8.5, "semibold")
        txt:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn._border = brd; btn._fill = fill; btn._txt = txt
        btn:SetScript("OnEnter", H.corrCellOnEnter)
        btn:SetScript("OnLeave", H.corrCellOnLeave)
        btn:Hide()
        f._cells[idx] = btn
    end
    f.Render = H.renderCorrelationMatrix
    return f
end

---------------------------------------------------------------------------------------------------
-- 13. CreateDepthPane(parent, opts) - Real AH Ask-Only 3-Zone Supply Depth Curve + 7D AVG Marker
---------------------------------------------------------------------------------------------------
function H.cmpAskPx(a, b)
    return a.px < b.px
end

function H.renderDepthPane(self, ob, opts)
    ob = type(ob) == "table" and ob or C.EMPTY_TBL
    opts = type(opts) == "table" and opts or C.EMPTY_TBL
    local rawAsks = type(ob.asks) == "table" and ob.asks or nil
    local mktAvg = tonumber(ob.marketAvg7d) or 0
    local w, h = H.frameSize(self, 360, 74)
    local showTierCount = (opts.showTierCount == true) or (opts.showTierCount ~= false and w >= 280)

    local buf = self._askBuf
    local pool = self._askPool
    local cnt = 0
    local needSort = false
    local prevPx = -1e18
    local maxPool = #pool
    if rawAsks then
        for i = 1, #rawAsks do
            local t = rawAsks[i]
            local px = type(t) == "table" and tonumber(t.px) or nil
            if px and cnt < maxPool then
                cnt = cnt + 1
                if px < prevPx then needSort = true end
                prevPx = px
                local slot = pool[cnt]
                slot.px = px
                slot.qty = tonumber(t.qty) or 0
                slot.cum = tonumber(t.cum)
                slot.isBelowMkt = t.isBelowMkt
                slot.isFlipProfitable = t.isFlipProfitable
                buf[cnt] = slot
            end
        end
    end
    H.trimBuf(buf, cnt)
    if needSort and cnt > 1 then
        tsort(buf, H.cmpAskPx)
    end
    local nA = min(cnt, C.MAX_DEPTH_LEVELS)

    if nA == 0 then
        self._baseLine:Hide()
        self._halfLine:Hide()
        H.hidePool(self._avgDashes, 1)
        H.hidePool(self._askFills, 1)
        H.hidePool(self._askLines, 1)
        H.hidePool(self._tierLabels, 1)
        self._lblMidTop:ClearAllPoints()
        self._lblMidTop:SetPoint("TOP", self, "TOP", 0, -3)
        H.setTextColor(self._lblCumAsk, C.COLORS.textSecondary)
        self._lblCumAsk:SetText("CUM ASK 0")
        self._lblMidTop:SetText(format("7D AVG %.2fg", mktAvg))
        if showTierCount then
            self._lblTiers:SetText("0 TIERS")
            self._lblTiers:Show()
        else
            self._lblTiers:Hide()
        end
        self._lblMinAsk:SetText("--")
        self._lblBbo:SetText("AH ASK CURVE")
        self._lblMaxAsk:SetText("--")
        self._emptyLbl:SetText("No AH depth tiers in snapshot")
        self._emptyLbl:Show()
        return
    end

    self._emptyLbl:Hide()
    local runCum = 0
    for i = 1, nA do
        local s = buf[i]
        runCum = runCum + s.qty
        if needSort or not s.cum then
            s.cum = runCum
        end
    end

    local padL, padR = 6, 6
    local padB, padT = 15, 16
    local plotL = padL
    local plotR = max(plotL + 24, w - padR)
    local plotW = plotR - plotL
    local plotH = max(14, h - padB - padT)
    local lastCum = buf[nA].cum or 1
    local rawMaxC = max(1, tonumber(ob.maxCum) or lastCum, lastCum)
    local maxC = rawMaxC * 1.15
    local halfY = padB + H.clamp((rawMaxC * 0.5) / maxC, 0, 1) * plotH

    Charts.SetLine(self._baseLine, self, plotL, padB, plotR, padB, 1, C.COLORS.borderStrong)
    Charts.SetLine(self._halfLine, self, plotL, halfY, plotR, halfY, 1, C.COLORS.grid)

    local stepW = plotW / nA
    local isSparse = (nA <= 3)
    local prevY = padB
    local lineIdx = 0
    local belowCount = 0
    local flipCount = 0
    local ahNet = tonumber(ob.ahNet) or tonumber(opts.ahNet) or 0.95
    local netCeil = mktAvg * ahNet + 1e-6
    local yCeil = h - padT + 1
    for i = 1, nA do
        local t = buf[i]
        local y = padB + H.clamp((t.cum or 0) / maxC, 0, 1) * plotH
        local isBelow
        if t.isBelowMkt ~= nil then
            isBelow = (t.isBelowMkt == true)
        else
            isBelow = (mktAvg > 0) and (t.px <= mktAvg + 1e-6)
        end
        local isFlip = isBelow and ((t.isFlipProfitable == true) or (t.isFlipProfitable == nil and t.px <= netCeil))
        if isBelow then belowCount = belowCount + 1 end
        if isFlip then flipCount = flipCount + 1 end
        local col = isFlip and C.COLORS.upTv or (isBelow and C.COLORS.amber or C.COLORS.downTv)
        if isSparse then
            local cx = plotL + (i - 0.5) * stepW
            local barW = max(12, min(54, stepW * 0.56))
            local x1 = cx - barW * 0.5
            local x2 = cx + barW * 0.5
            H.placeRect(self._askFills[i], self, x1, padB, barW, max(2, y - padB), col, 0.30)
            lineIdx = lineIdx + 1
            Charts.SetLine(self._askLines[lineIdx], self, x1, padB, x1, y, 1.4, col, 0.95)
            lineIdx = lineIdx + 1
            Charts.SetLine(self._askLines[lineIdx], self, x1, y, x2, y, 1.5, col, 0.98)
            lineIdx = lineIdx + 1
            Charts.SetLine(self._askLines[lineIdx], self, x2, y, x2, padB, 1.4, col, 0.95)
            local tl = self._tierLabels and self._tierLabels[i]
            if tl then
                tl:ClearAllPoints()
                if y + 10 <= yCeil then
                    tl:SetPoint("BOTTOM", self, "BOTTOMLEFT", cx, y + 2)
                else
                    tl:SetPoint("TOP", self, "BOTTOMLEFT", cx, y - 2)
                end
                tl:SetText(format("x%s (%s)", Charts.FormatCompact(t.qty or 0), Charts.FormatCompact(t.cum or 0)))
                H.setTextColor(tl, C.COLORS.textPrimary)
                tl:Show()
            end
        else
            local x1 = plotL + (i - 1) * stepW
            local x2 = plotL + i * stepW
            H.placeRect(self._askFills[i], self, x1, padB, max(1, x2 - x1), max(1, y - padB), col, 0.24)
            lineIdx = lineIdx + 1
            Charts.SetLine(self._askLines[lineIdx], self, x1, prevY, x1, y, 1.5, col, 0.95)
            lineIdx = lineIdx + 1
            Charts.SetLine(self._askLines[lineIdx], self, x1, y, x2, y, 1.5, col, 0.95)
            prevY = y
        end
    end
    H.hidePool(self._askFills, nA + 1)
    H.hidePool(self._askLines, lineIdx + 1)
    H.hidePool(self._tierLabels, isSparse and (nA + 1) or 1)

    local minAsk = (not needSort and tonumber(ob.minAsk)) or buf[1].px
    local maxAsk = (not needSort and tonumber(ob.maxAsk)) or buf[nA].px
    local tierLo = buf[1].px
    local tierHi = buf[nA].px

    local midTxt = format("7D AVG %.2fg", mktAvg)
    if mktAvg > 0 then
        local mktX
        if mktAvg > tierHi then
            mktX = plotR - 2
            midTxt = format("7D AVG %.2fg >", mktAvg)
        elseif mktAvg < tierLo then
            mktX = plotL + 2
            midTxt = format("7D AVG %.2fg <", mktAvg)
        elseif belowCount >= nA then
            if nA == 1 then
                local barW1 = max(12, min(54, stepW * 0.56))
                mktX = min(plotR - 2, plotL + plotW * 0.5 + barW1 * 0.5 + 4)
            else
                mktX = plotR - 1
            end
        elseif belowCount <= 0 then
            mktX = plotL + 1
        else
            mktX = plotL + belowCount * stepW
        end
        local dashN = #self._avgDashes
        local yTop = h - padT + 2
        local spanY = max(4, yTop - padB)
        local segH = spanY / (dashN * 2 - 1)
        for di = 1, dashN do
            local dy0 = padB + (di - 1) * segH * 2
            Charts.SetLine(self._avgDashes[di], self, mktX, dy0, mktX, min(yTop, dy0 + segH), 1.2, C.COLORS.amber, 0.88)
        end
    else
        H.hidePool(self._avgDashes, 1)
    end

    self._lblMidTop:ClearAllPoints()
    self._lblMidTop:SetPoint("TOP", self, "TOP", 0, -3)

    local cumCol = flipCount > 0 and C.COLORS.upTv or (belowCount > 0 and C.COLORS.amber or C.COLORS.downTv)
    H.setTextColor(self._lblCumAsk, cumCol)
    local totalAskQty = tonumber(ob.totalAskQty) or lastCum
    self._lblCumAsk:SetText("CUM ASK " .. Charts.FormatCompact(totalAskQty))
    self._lblMidTop:SetText(midTxt)
    if showTierCount then
        self._lblTiers:SetText(format("%d TIERS", nA))
        self._lblTiers:Show()
    else
        self._lblTiers:Hide()
    end
    self._lblMinAsk:SetText(Charts.FormatGold(minAsk, 2))
    self._lblBbo:SetText("AH ASK CURVE")
    self._lblMaxAsk:SetText(Charts.FormatGold(maxAsk, 2))
end

function Charts.CreateDepthPane(parent)
    local f = CreateFrame("Frame", nil, parent)
    f._askBuf = {}
    f._askPool = {}
    for i = 1, C.MAX_DEPTH_POOL do
        f._askPool[i] = { px = 0, qty = 0, cum = 0, isBelowMkt = nil, isFlipProfitable = false }
    end
    f._baseLine = H.createLineObj(f, "BACKGROUND", 2)
    f._halfLine = H.createLineObj(f, "BACKGROUND", 2)
    f._avgDashes = H.createLinePool(f, 6, "ARTWORK", 3)
    f._askFills = H.createTexPool(f, C.MAX_DEPTH_LEVELS, "BACKGROUND", 3)
    f._askLines = H.createLinePool(f, C.MAX_DEPTH_LEVELS * 2, "ARTWORK", 2)
    f._tierLabels = H.createTextPool(f, 3, 7.5, "semibold", "CENTER", "OVERLAY")

    local function mkLbl(pt, x, y, col)
        local fs = f:CreateFontString(nil, "OVERLAY")
        Charts.ApplyFont(fs, 8, "semibold")
        fs:SetPoint(pt, f, pt, x, y)
        H.setTextColor(fs, col)
        return fs
    end
    f._lblCumAsk = mkLbl("TOPLEFT", 6, -3, C.COLORS.upTv)
    f._lblMidTop = mkLbl("TOP", 0, -3, C.COLORS.amber)
    f._lblTiers  = mkLbl("TOPRIGHT", -6, -3, C.COLORS.textSecondary)
    f._lblMinAsk = mkLbl("BOTTOMLEFT", 6, 3, C.COLORS.textMuted)
    f._lblBbo    = mkLbl("BOTTOM", 0, 3, C.COLORS.textPrimary)
    f._lblMaxAsk = mkLbl("BOTTOMRIGHT", -6, 3, C.COLORS.textMuted)

    local emptyLbl = f:CreateFontString(nil, "OVERLAY")
    Charts.ApplyFont(emptyLbl, 8.5, "regular")
    emptyLbl:SetPoint("CENTER", f, "CENTER", 0, 0)
    H.setTextColor(emptyLbl, C.COLORS.textMuted)
    emptyLbl:Hide()
    f._emptyLbl = emptyLbl

    f.Render = H.renderDepthPane
    return f
end

return Charts
