local addonName, host = ...
host.Analytics = host.Analytics or {}
local ns = host.Analytics
_G.MerchantMasterAnalytics = ns
local unpack = unpack or table.unpack
local function H()
    return host
end

local Chart = {}
ns.Chart = Chart

local function tooltipSwatch(col)
    local r = math.floor(math.max(0, math.min(1, (col and col[1]) or 1)) * 255 + 0.5)
    local g = math.floor(math.max(0, math.min(1, (col and col[2]) or 1)) * 255 + 0.5)
    local b = math.floor(math.max(0, math.min(1, (col and col[3]) or 1)) * 255 + 0.5)
    return string.format("|TInterface\\Buttons\\WHITE8x8:8:8:0:0:8:8:0:8:0:8:%d:%d:%d|t ", r, g, b)
end
Chart.TooltipSwatch = tooltipSwatch

local APPLE_ASSET = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\apple\\"
local LINE_SOFT_TEX = APPLE_ASSET .. "line_soft.tga"

local function applySmoothLine(line, thickness, r, g, b, a)
    line:SetThickness(thickness)
    if line.SetTexture and line.SetVertexColor then
        if not line._mmSoftTexSet then
            line:SetTexture(LINE_SOFT_TEX)
            line._mmSoftTexSet = true
        end
        line:SetVertexColor(r, g, b, a or 1)
    else
        line:SetColorTexture(r, g, b, a or 1)
    end
end

local FALLBACK_PALETTES = {
    dark = {
        _isFull = true,
        mode = "dark",
        winBg = { 0.110, 0.110, 0.118, 1.0 },
        cardBg = { 0.173, 0.173, 0.180, 1.0 },
        cardAltBg = { 0.110, 0.110, 0.118, 1.0 },
        cardHover = { 1.0, 1.0, 1.0, 0.06 },
        pillTrack = { 1.0, 1.0, 1.0, 0.08 },
        pillThumb = { 1.0, 1.0, 1.0, 0.17 },
        navActiveBg = { 1.0, 1.0, 1.0, 0.13 },
        border = { 1.0, 1.0, 1.0, 0.14 },
        borderStrong = { 1.0, 1.0, 1.0, 0.24 },
        specular = { 1.0, 1.0, 1.0, 0.24 },
        separator = { 0.329, 0.329, 0.345, 0.48 },
        text = { 1.0, 1.0, 1.0, 1.0 },
        textSecondary = { 0.922, 0.922, 0.961, 0.62 },
        textMuted = { 0.596, 0.596, 0.616, 1.0 },
        textBlue = { 0.361, 0.722, 1.000, 1.0 },
        accentBlue = { 0.000, 0.569, 1.000, 1.0 },
        accentGreen = { 0.188, 0.820, 0.345, 1.0 },
        accentOrange = { 1.000, 0.573, 0.188, 1.0 },
        accentRed = { 1.000, 0.271, 0.227, 1.0 },
        accentPurple = { 0.749, 0.353, 0.949, 1.0 },
        gold = { 1.000, 0.820, 0.200, 1.0 },
        hexText = "ffffff",
        hexSecondary = "ebebf5",
        hexMuted = "98989d",
        hexGreen = "30d158",
        hexPositive = "30d158",
        hexRed = "ff453a",
        hexDanger = "ff4245",
        hexOrange = "ff9230",
        hexWarning = "ff9230",
        hexBlue = "5ac8fa",
    },
    light = {
        _isFull = true,
        mode = "light",
        winBg = { 0.949, 0.949, 0.969, 1.0 },
        cardBg = { 1.0, 1.0, 1.0, 1.0 },
        cardAltBg = { 0.949, 0.949, 0.969, 1.0 },
        cardHover = { 0.0, 0.0, 0.0, 0.04 },
        pillTrack = { 0.0, 0.0, 0.0, 0.06 },
        pillThumb = { 1.0, 1.0, 1.0, 1.0 },
        navActiveBg = { 0.0, 0.0, 0.0, 0.10 },
        border = { 0.0, 0.0, 0.0, 0.12 },
        borderStrong = { 0.0, 0.0, 0.0, 0.22 },
        specular = { 1.0, 1.0, 1.0, 0.75 },
        separator = { 0.235, 0.235, 0.263, 0.24 },
        text = { 0.0, 0.0, 0.0, 1.0 },
        textSecondary = { 0.235, 0.235, 0.263, 0.76 },
        textMuted = { 0.431, 0.431, 0.451, 1.0 },
        textBlue = { 0.000, 0.384, 0.800, 1.0 },
        accentBlue = { 0.000, 0.533, 1.000, 1.0 },
        accentGreen = { 0.000, 0.478, 0.169, 1.0 },
        accentOrange = { 0.702, 0.290, 0.000, 1.0 },
        accentRed = { 0.839, 0.141, 0.161, 1.0 },
        accentPurple = { 0.686, 0.322, 0.871, 1.0 },
        gold = { 0.702, 0.490, 0.000, 1.0 },
        hexText = "000000",
        hexSecondary = "3c3c43",
        hexMuted = "5e626a",
        hexGreen = "007a2b",
        hexPositive = "007a2b",
        hexRed = "d62429",
        hexDanger = "b8141a",
        hexOrange = "b34a00",
        hexWarning = "9e4b00",
        hexBlue = "0062cc",
    },
}

local cachedPalSrc, cachedPalMode, cachedPalNorm
local function getPalette(palOverride)
    if type(palOverride) == "table" and palOverride._isFull then
        return palOverride, palOverride.mode or "dark"
    end
    local h = H()
    local theme = h and h.Theme
    local activePal = theme and theme.GetActivePalette and theme.GetActivePalette()
    local basePal = type(palOverride) == "table" and palOverride or nil
    local mode
    if basePal then
        mode = (basePal.mode == "light") and "light" or "dark"
    else
        mode = (theme and theme.GetMode and theme.GetMode()) or "dark"
        if mode ~= "light" then mode = "dark" end
        basePal = activePal or (theme and theme.PALETTES and theme.PALETTES[mode])
    end
    local fb = FALLBACK_PALETTES[mode]
    if not basePal then return fb, mode end
    local isLive = (palOverride == nil) or (basePal == activePal)
    if isLive and basePal == cachedPalSrc and mode == cachedPalMode and cachedPalNorm then
        return cachedPalNorm, mode
    end
    local out = {}
    for k, v in pairs(basePal) do out[k] = v end
    for k, v in pairs(fb) do if out[k] == nil then out[k] = v end end
    out._isFull = true
    out.mode = mode
    if isLive then
        cachedPalSrc, cachedPalMode, cachedPalNorm = basePal, mode, out
    end
    return out, mode
end

function Chart.SeriesColors()
    local pal = getPalette()
    return {
        blue = pal.accentBlue,
        green = pal.accentGreen,
        orange = pal.accentOrange,
        purple = pal.accentPurple,
        red = pal.accentRed,
    }
end

local function assetPath(name)
    local h = H()
    local assets = h and h.Theme and h.Theme.ASSETS
    if assets and assets[name] then return assets[name] end
    return APPLE_ASSET .. name
end

local function applyFont(fs, size, weight, flags)
    if type(fs) ~= "table" then return end
    local h = H()
    local theme = h and h.Theme
    if theme and theme.ApplyFont then
        theme.ApplyFont(fs, size, weight, flags)
        return
    end
    if fs.SetFont then
        local fonts = theme and theme.FONTS
        local isSemi = (weight == "semibold" or weight == "bold" or weight == "heavy")
        local fallbackFont = (fonts and fonts.fallback) or _G.STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF"
        local target = (fonts and (isSemi and fonts.semibold or fonts.regular)) or fallbackFont
        local sz = tonumber(size) or 11
        local fl = flags or ""
        local ok = fs:SetFont(target, sz, fl)
        local loaded = fs.GetFont and select(1, fs:GetFont())
        if ok == false or (ok == nil and loaded ~= target) then
            fs:SetFont(fallbackFont, sz, fl)
        end
    end
    if fs.SetShadowOffset then fs:SetShadowOffset(0, 0) end
    if fs.SetShadowColor then fs:SetShadowColor(0, 0, 0, 0) end
end

local function setFontSize(fs, size, weight)
    applyFont(fs, size, weight or "regular")
end

local function setColor(fs, col, fallbackA)
    if fs and fs.SetTextColor and col then
        fs:SetTextColor(col[1], col[2], col[3], col[4] or fallbackA or 1)
    end
end

local function formatThousandsInt(v)
    local x = tonumber(v)
    if not x or x ~= x or x == math.huge or x == -math.huge then x = 0 end
    local rounded = math.floor(x + 0.5)
    local neg = rounded < 0
    if neg then rounded = -rounded end
    local s = tostring(rounded)
    local len = #s
    if len <= 3 then return neg and ("-" .. s) or s end
    local head = len % 3
    if head == 0 then head = 3 end
    local parts = { s:sub(1, head) }
    for i = head + 1, len, 3 do
        parts[#parts + 1] = s:sub(i, i + 2)
    end
    local out = table.concat(parts, ",")
    return neg and ("-" .. out) or out
end

local function money(value, signed, sectionKey, marketDir)
    local n = tonumber(value)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "-" end
    local h = H()
    local sec = sectionKey or "overview_portfolio"
    if h and h.Theme and h.Theme.FormatMoneyFable then
        return h.Theme.FormatMoneyFable(n, signed == true, { section = sec, marketDir = marketDir })
    elseif h and h.Theme and h.Theme.FormatMoneyParts then
        local parts = h.Theme.FormatMoneyParts(n, signed == true, true, nil, sec, marketDir)
        if type(parts) == "table" and parts.text then return parts.text end
    end
    if h and h.FormatMoneyCompact then
        return h.FormatMoneyCompact(n, signed == true, sec)
    end
    local pal = getPalette()
    local rounded = math.floor(n + 0.5)
    local absN = math.abs(rounded)
    local digitHex = pal.hexText
    local prefix = ""
    if signed then
        if rounded > 0 then
            digitHex = pal.hexGreen
            prefix = "|cff" .. digitHex .. "+|r"
        elseif rounded < 0 then
            digitHex = pal.hexRed
            prefix = "|cff" .. digitHex .. "-|r"
        else
            digitHex = pal.hexMuted
        end
    elseif rounded < 0 then
        digitHex = pal.hexRed
        prefix = "|cff" .. digitHex .. "-|r"
    end
    local unitHex = pal.hexMuted
    local g = math.floor(absN / 10000)
    local sv = math.floor((absN % 10000) / 100)
    local c = absN % 100
    local chunks = {}
    if g > 0 then
        chunks[#chunks + 1] = "|cff" .. digitHex .. formatThousandsInt(g) .. "|r|cff" .. unitHex .. "g|r"
        if sv > 0 or c > 0 then
            chunks[#chunks + 1] = "|cff" .. digitHex .. string.format("%02d", sv) .. "|r|cff" .. unitHex .. "s|r"
        end
    elseif sv > 0 then
        chunks[#chunks + 1] = "|cff" .. digitHex .. tostring(sv) .. "|r|cff" .. unitHex .. "s|r"
        if c > 0 then
            chunks[#chunks + 1] = "|cff" .. digitHex .. string.format("%02d", c) .. "|r|cff" .. unitHex .. "c|r"
        end
    else
        chunks[#chunks + 1] = "|cff" .. digitHex .. tostring(c) .. "|r|cff" .. unitHex .. "c|r"
    end
    return prefix .. table.concat(chunks, " ")
end

local function ensureStudioChrome(frame, bgKey, edgesKey, topKey)
    if not (frame and frame.CreateTexture) then return end
    if not frame[bgKey] then
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
        bg:SetPoint("TOPLEFT", 1, -1)
        bg:SetPoint("BOTTOMRIGHT", -1, 1)
        bg:Hide()
        frame[bgKey] = bg
    end
    if not frame[edgesKey] then
        local edges = {}
        for _, side in ipairs({ "top", "bottom", "left", "right" }) do
            local e = frame:CreateTexture(nil, "BORDER", nil, 2)
            if side == "top" then
                e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("TOPRIGHT", 0, 0); e:SetHeight(1)
            elseif side == "bottom" then
                e:SetPoint("BOTTOMLEFT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetHeight(1)
            elseif side == "left" then
                e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("BOTTOMLEFT", 0, 0); e:SetWidth(1)
            else
                e:SetPoint("TOPRIGHT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetWidth(1)
            end
            e:Hide()
            edges[#edges + 1] = e
        end
        frame[edgesKey] = edges
    end
    if not frame[topKey] then
        local topE = frame:CreateTexture(nil, "BORDER", nil, 3)
        topE:SetPoint("TOPLEFT", 1, -1)
        topE:SetPoint("TOPRIGHT", -1, -1)
        topE:SetHeight(2)
        topE:Hide()
        frame[topKey] = topE
    end
end

local function paintStudioEdges(edges, thick, col, alpha)
    for idx, e in ipairs(edges or {}) do
        if idx <= 2 then
            e:SetHeight(thick)
        else
            e:SetWidth(thick)
        end
        e:SetColorTexture(col[1], col[2], col[3], alpha or col[4] or 1)
        e:Show()
    end
end

local uiHelpers = host._uiHelpers or {}
uiHelpers.FALLBACK_PALETTES = FALLBACK_PALETTES
uiHelpers.getPalette = getPalette
uiHelpers.assetPath = assetPath
uiHelpers.applyFont = applyFont
uiHelpers.setTextColor = setColor
uiHelpers.formatInt = formatThousandsInt
uiHelpers.formatMoney = money
uiHelpers.ensureStudioChrome = ensureStudioChrome
uiHelpers.paintStudioEdges = paintStudioEdges
host._uiHelpers = uiHelpers

local MONTH_NAMES = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local BOTTOM_AXIS_PAD = 26

local function trimCompactDecimal(val, decimals)
    local fmt = string.format("%." .. tostring(decimals or 1) .. "f", val)
    fmt = fmt:gsub("(%..-)0+$", "%1"):gsub("%.$", "")
    return fmt
end

local function formatAxisMoney(copper, step, pal)
    copper = tonumber(copper)
    if not copper or copper ~= copper or copper == math.huge or copper == -math.huge then copper = 0 end
    local neg = copper < 0
    local absV = math.abs(copper)
    local isLight = pal and pal.mode == "light"
    local gHex = isLight and "9a6700" or "ffd100"
    local sHex = isLight and "5e626a" or "c7c7cc"
    local cHex = isLight and "9c5221" or "e08a5e"
    local sign = neg and "-" or ""
    local g = absV / 10000
    if absV == 0 then
        if (step or 10000) >= 10000 then
            return "0|cff" .. gHex .. "g|r"
        elseif (step or 100) >= 100 then
            return "0|cff" .. sHex .. "s|r"
        end
        return "0|cff" .. cHex .. "c|r"
    end
    if g >= 1000000 then
        if g < 10000000 then
            return sign .. trimCompactDecimal(g / 1000000, 1) .. "M |cff" .. gHex .. "g|r"
        end
        return sign .. tostring(math.floor(g / 1000000 + 0.5)) .. "M |cff" .. gHex .. "g|r"
    elseif g >= 10000 then
        if g < 100000 then
            return sign .. trimCompactDecimal(g / 1000, 1) .. "k |cff" .. gHex .. "g|r"
        end
        return sign .. tostring(math.floor(g / 1000 + 0.5)) .. "k |cff" .. gHex .. "g|r"
    elseif g >= 1000 then
        return sign .. formatThousandsInt(g) .. "|cff" .. gHex .. "g|r"
    elseif absV >= 10000 or (step and step >= 10000) then
        local roundedG = math.floor(g + 0.5)
        return (roundedG > 0 and sign or "") .. tostring(roundedG) .. "|cff" .. gHex .. "g|r"
    elseif absV >= 100 or (step and step >= 100) then
        local roundedS = math.floor(absV / 100 + 0.5)
        return (roundedS > 0 and sign or "") .. tostring(roundedS) .. "|cff" .. sHex .. "s|r"
    end
    local roundedC = math.floor(absV + 0.5)
    return (roundedC > 0 and sign or "") .. tostring(roundedC) .. "|cff" .. cHex .. "c|r"
end
Chart.FormatAxisMoney = formatAxisMoney

-- Fritsch-Carlson (1980) monotone cubic Hermite curve subdivision with alpha/beta
-- circle clamping (alpha^2 + beta^2 <= 9) so interpolated curves never overshoot extrema.
-- Reuses module-level scratch arrays and pooled output buffers (caller-supplied outBuf/outPool,
-- or a 4-slot default ring pool to prevent aliasing when callers hold multiple curves).
do
    local mcCleanX, mcCleanY = {}, {}
    local mcH, mcDelta, mcM = {}, {}, {}
    local mcBufPools = setmetatable({}, { __mode = "k" })
    local mcDefaultOuts = { {}, {}, {}, {} }
    local mcDefaultPools = { {}, {}, {}, {} }
    local mcDefaultSlot = 0

    local function trimOut(out, n)
        for i = #out, n + 1, -1 do
            out[i] = nil
        end
    end

    local function emitPt(out, pool, idx, x, y)
        local pt = pool[idx]
        if not pt then
            local existing = out[idx]
            if type(existing) == "table" then
                pt = existing
            else
                pt = {}
            end
            pool[idx] = pt
        end
        pt.x = x
        pt.y = y
        out[idx] = pt
    end

    function Chart.SubdivideMonotoneCubic(points, stepsPerSeg, minY, maxY, outBuf, outPool)
        local out, pool
        if type(outBuf) == "table" then
            out = outBuf
            if type(outPool) == "table" then
                pool = outPool
            else
                pool = mcBufPools[out]
                if not pool then
                    pool = {}
                    mcBufPools[out] = pool
                end
            end
        else
            mcDefaultSlot = (mcDefaultSlot % 4) + 1
            out = mcDefaultOuts[mcDefaultSlot]
            pool = mcDefaultPools[mcDefaultSlot]
        end

        if type(points) ~= "table" then
            trimOut(out, 0)
            return out
        end
        if minY ~= nil and (type(minY) ~= "number" or minY ~= minY or minY == math.huge or minY == -math.huge) then minY = nil end
        if maxY ~= nil and (type(maxY) ~= "number" or maxY ~= maxY or maxY == math.huge or maxY == -math.huge) then maxY = nil end

        local n = 0
        for i = 1, #points do
            local pt = points[i]
            if type(pt) == "table" then
                local px, py = tonumber(pt.x), tonumber(pt.y)
                if px and py and px == px and py == py
                    and px ~= math.huge and px ~= -math.huge
                    and py ~= math.huge and py ~= -math.huge then
                    n = n + 1
                    mcCleanX[n] = px
                    mcCleanY[n] = py
                end
            end
        end
        if n == 0 then
            trimOut(out, 0)
            return out
        end
        if n <= 2 then
            for i = 1, n do
                local cy = mcCleanY[i]
                if minY ~= nil and cy < minY then cy = minY end
                if maxY ~= nil and cy > maxY then cy = maxY end
                emitPt(out, pool, i, mcCleanX[i], cy)
            end
            trimOut(out, n)
            return out
        end

        local steps = math.max(1, math.min(6, math.floor(tonumber(stepsPerSeg) or (n <= 24 and 4 or 3))))
        local h, delta, m = mcH, mcDelta, mcM
        for i = 1, n - 1 do
            local dx = mcCleanX[i + 1] - mcCleanX[i]
            h[i] = dx
            if dx > 1e-6 then
                delta[i] = (mcCleanY[i + 1] - mcCleanY[i]) / dx
            else
                delta[i] = 0
            end
        end
        m[1] = delta[1]
        m[n] = delta[n - 1]
        for i = 2, n - 1 do
            local dPrev, dNext = delta[i - 1], delta[i]
            if dPrev * dNext <= 0 then
                m[i] = 0
            else
                local w1 = 2 * h[i] + h[i - 1]
                local w2 = h[i] + 2 * h[i - 1]
                local denom = (w1 / dPrev) + (w2 / dNext)
                if math.abs(denom) > 1e-12 then
                    m[i] = (w1 + w2) / denom
                else
                    m[i] = 0
                end
            end
        end
        for i = 1, n - 1 do
            local d = delta[i]
            if math.abs(d) < 1e-9 then
                m[i] = 0
                m[i + 1] = 0
            else
                local alpha = m[i] / d
                local beta = m[i + 1] / d
                if alpha < 0 then alpha = 0; m[i] = 0 end
                if beta < 0 then beta = 0; m[i + 1] = 0 end
                local sq = alpha * alpha + beta * beta
                if sq > 9 then
                    local tau = 3 / math.sqrt(sq)
                    m[i] = tau * alpha * d
                    m[i + 1] = tau * beta * d
                end
            end
        end

        local yFirst = mcCleanY[1]
        if minY ~= nil and yFirst < minY then yFirst = minY end
        if maxY ~= nil and yFirst > maxY then yFirst = maxY end
        local outN = 1
        emitPt(out, pool, 1, mcCleanX[1], yFirst)

        for i = 1, n - 1 do
            local x0, x1 = mcCleanX[i], mcCleanX[i + 1]
            local y0, y1 = mcCleanY[i], mcCleanY[i + 1]
            local dx = h[i]
            local segLo, segHi = math.min(y0, y1), math.max(y0, y1)
            if dx <= 1e-6 then
                local cy = y1
                if minY ~= nil and cy < minY then cy = minY end
                if maxY ~= nil and cy > maxY then cy = maxY end
                outN = outN + 1
                emitPt(out, pool, outN, x1, cy)
            else
                local mi, mi1 = m[i], m[i + 1]
                for s = 1, steps do
                    local t = s / steps
                    local t2 = t * t
                    local t3 = t2 * t
                    local h00 = 2 * t3 - 3 * t2 + 1
                    local h10 = t3 - 2 * t2 + t
                    local h01 = -2 * t3 + 3 * t2
                    local h11 = t3 - t2
                    local sx = x0 + t * dx
                    local sy = h00 * y0 + h10 * dx * mi + h01 * y1 + h11 * dx * mi1
                    if sy < segLo then sy = segLo elseif sy > segHi then sy = segHi end
                    if minY ~= nil and sy < minY then sy = minY end
                    if maxY ~= nil and sy > maxY then sy = maxY end
                    outN = outN + 1
                    emitPt(out, pool, outN, sx, sy)
                end
            end
        end
        trimOut(out, outN)
        return out
    end
end

-- Exact crossing-point splitter for two-tone P&L / price threshold lines.
-- Returns count (1 or 2) followed by (x1, y1, x2, y2, above1) [, (x3, y3, x4, y4, above2)].
function Chart.SplitSegmentAtThreshold(x1, y1, x2, y2, thresholdY)
    local d1 = y1 - thresholdY
    local d2 = y2 - thresholdY
    if (d1 >= 0 and d2 >= 0) then
        return 1, x1, y1, x2, y2, true
    elseif (d1 < 0 and d2 < 0) then
        return 1, x1, y1, x2, y2, false
    end
    if math.abs(d1) < 1e-9 then
        return 1, x1, y1, x2, y2, (d2 >= 0)
    elseif math.abs(d2) < 1e-9 then
        return 1, x1, y1, x2, y2, (d1 >= 0)
    end
    local t = d1 / (d1 - d2)
    local xc = x1 + (x2 - x1) * t
    return 2, x1, y1, xc, thresholdY, (d1 > 0), xc, thresholdY, x2, y2, (d2 > 0)
end

-- Integer-stride X-axis tick index picker: keeps uniform integer spacing and guarantees
-- the final index `n` (e.g. Nov 08) is always included without colliding with the previous label.
function Chart.ComputeXAxisIndices(n, plotWidth, minSpacing)
    n = math.floor(tonumber(n) or 0)
    if n <= 0 then return {} end
    if n == 1 then return { 1 } end
    local spacing = math.max(40, tonumber(minSpacing) or 72)
    local pw = math.max(1, tonumber(plotWidth) or 240)
    local maxLabels = math.max(2, math.min(7, math.floor(pw / spacing) + 1))
    if n <= maxLabels then
        local all = {}
        for i = 1, n do all[i] = i end
        return all
    end
    local stride = math.max(1, math.ceil((n - 1) / (maxLabels - 1)))
    local indices = {}
    local idx = 1
    while idx < n do
        indices[#indices + 1] = idx
        idx = idx + stride
    end
    if #indices >= 2 then
        local lastIdx = indices[#indices]
        local pxGap = pw * (n - lastIdx) / math.max(1, n - 1)
        if pxGap < spacing * 0.94 then
            indices[#indices] = n
        else
            indices[#indices + 1] = n
        end
    elseif indices[#indices] ~= n then
        indices[#indices + 1] = n
    end
    return indices
end

-- Vertical gradient helper: sets white base (1,1,1,1) BEFORE SetGradient to prevent WoW double-tint darkening.
local gradColorCreator, gradBotObj, gradTopObj, gradCanReuseRGBA
local function applyVerticalGradient(tex, botCol, topCol, fallbackCol)
    if not tex then return false end
    local theme = (host and host.Theme) or (ns and ns.Theme)
    if theme and type(theme.SetGradientFill) == "function"
        and ((tex.SetGradient and _G.CreateColor) or tex.SetGradientAlpha) then
        if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        local ok, applied = pcall(theme.SetGradientFill, tex, "VERTICAL", topCol, botCol, fallbackCol)
        if ok and applied then return true end
    end
    local br, bg, bb, ba = botCol[1] or 1, botCol[2] or 1, botCol[3] or 1, (botCol[4] ~= nil) and botCol[4] or 1
    local tr, tg, tb, ta = topCol[1] or 1, topCol[2] or 1, topCol[3] or 1, (topCol[4] ~= nil) and topCol[4] or 1
    local createFn = _G.CreateColor
    if tex.SetGradient and createFn then
        tex:SetColorTexture(1, 1, 1, 1)
        if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        if createFn ~= gradColorCreator then
            gradColorCreator = createFn
            local c1, c2 = createFn(br, bg, bb, ba), createFn(tr, tg, tb, ta)
            gradCanReuseRGBA = (type(c1) == "table" and type(c1.SetRGBA) == "function")
            if gradCanReuseRGBA then
                gradBotObj, gradTopObj = c1, c2
            else
                gradBotObj, gradTopObj = nil, nil
            end
        end
        local cBot, cTop
        if gradCanReuseRGBA and gradBotObj and gradTopObj then
            gradBotObj:SetRGBA(br, bg, bb, ba)
            gradTopObj:SetRGBA(tr, tg, tb, ta)
            cBot, cTop = gradBotObj, gradTopObj
        else
            cBot = createFn(br, bg, bb, ba)
            cTop = createFn(tr, tg, tb, ta)
        end
        local ok = pcall(tex.SetGradient, tex, "VERTICAL", cBot, cTop)
        if ok then return true end
    elseif tex.SetGradientAlpha then
        tex:SetColorTexture(1, 1, 1, 1)
        if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        local ok = pcall(tex.SetGradientAlpha, tex, "VERTICAL", br, bg, bb, ba, tr, tg, tb, ta)
        if ok then return true end
    end
    local fb = fallbackCol or topCol
    tex:SetColorTexture(fb[1] or 1, fb[2] or 1, fb[3] or 1, (fb[4] ~= nil) and fb[4] or 1)
    if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
    return false
end

local areaPosBotC = { 0, 0, 0, 0.01 }
local areaPosTopC = { 0, 0, 0, 0.28 }
local areaPosFbC  = { 0, 0, 0, 0.12 }
local areaNegBotC = { 0, 0, 0, 0.28 }
local areaNegTopC = { 0, 0, 0, 0.01 }
local areaNegFbC  = { 0, 0, 0, 0.12 }

-- High-resolution pixel-snapped interpolated area fill: samples contiguous integer columns
-- [xL, xR) across [firstX, lastX] via a single O(#curvePts + numCols) monotone scan so
-- small-N curves never show chunky stepped bars or alpha seam overlaps.
local function paintSmoothAreaFill(parent, pool, curvePts, plotW, plotH, baseY, posCol, negCol, topAlpha, useSplit, startIdx, colCount)
    local areaIndex = startIdx or 0
    if not (parent and type(pool) == "table" and type(curvePts) == "table") then
        return areaIndex
    end
    local ptCount = #curvePts
    if ptCount < 2 or not plotW or plotW < 2 or not plotH or plotH < 2 then
        return areaIndex
    end

    local firstX = curvePts[1].x or 0
    local lastX = curvePts[ptCount].x or plotW
    if firstX < 0 then firstX = 0 elseif firstX > plotW then firstX = plotW end
    if lastX < 0 then lastX = 0 elseif lastX > plotW then lastX = plotW end
    local spanX = lastX - firstX
    if spanX < 1 then
        return areaIndex
    end

    local numCols = colCount or math.min(180, math.max(48, math.floor(plotW / 2)))
    if numCols < 1 then return areaIndex end

    local maxX = math.floor(plotW + 0.5)
    local maxY = math.floor(plotH + 0.5)
    local clampedBase = useSplit and math.max(0, math.min(plotH, baseY or 0)) or 0
    local baseYSnap = math.max(0, math.min(maxY, math.floor(clampedBase + 0.5)))
    local alphaTop = tonumber(topAlpha) or 0.22
    local alphaFb = alphaTop * 0.45

    local pr = (posCol and posCol[1]) or 1
    local pg = (posCol and posCol[2]) or 1
    local pb = (posCol and posCol[3]) or 1
    areaPosBotC[1], areaPosBotC[2], areaPosBotC[3], areaPosBotC[4] = pr, pg, pb, 0.01
    areaPosTopC[1], areaPosTopC[2], areaPosTopC[3], areaPosTopC[4] = pr, pg, pb, alphaTop
    areaPosFbC[1],  areaPosFbC[2],  areaPosFbC[3],  areaPosFbC[4]  = pr, pg, pb, alphaFb

    if useSplit then
        local nr = (negCol and negCol[1]) or pr
        local ng = (negCol and negCol[2]) or pg
        local nb = (negCol and negCol[3]) or pb
        areaNegBotC[1], areaNegBotC[2], areaNegBotC[3], areaNegBotC[4] = nr, ng, nb, alphaTop
        areaNegTopC[1], areaNegTopC[2], areaNegTopC[3], areaNegTopC[4] = nr, ng, nb, 0.01
        areaNegFbC[1],  areaNegFbC[2],  areaNegFbC[3],  areaNegFbC[4]  = nr, ng, nb, alphaFb
    end

    local ptIdx = 1
    local prevX = math.max(0, math.min(maxX, math.floor(firstX + 0.5)))
    local endX = math.max(0, math.min(maxX, math.floor(lastX + 0.5)))
    if endX <= prevX then return areaIndex end

    for c = 1, numCols do
        local xL = prevX
        local xR = (c == numCols) and endX or math.max(0, math.min(maxX, math.floor(firstX + (c * spanX) / numCols + 0.5)))
        if xR > xL then
            prevX = xR
            local colW = xR - xL
            local xMid = (xL + xR) * 0.5

            while ptIdx < ptCount - 1 and (curvePts[ptIdx + 1].x or 0) < xMid do
                ptIdx = ptIdx + 1
            end
            local p1 = curvePts[ptIdx]
            local p2 = curvePts[ptIdx + 1]
            local x1, y1 = p1.x or 0, p1.y or 0
            local x2, y2 = p2.x or x1, p2.y or y1
            local dx = x2 - x1
            local y
            if math.abs(dx) < 1e-6 then
                y = (y1 + y2) * 0.5
            else
                local t = (xMid - x1) / dx
                if t < 0 then t = 0 elseif t > 1 then t = 1 end
                y = y1 + (y2 - y1) * t
            end
            if y < 0 then y = 0 elseif y > plotH then y = plotH end

            local ySnap = math.max(0, math.min(maxY, math.floor(y + 0.5)))
            local isNeg = useSplit and (y < clampedBase)
            local yLo, yHi
            if isNeg then
                yLo, yHi = ySnap, baseYSnap
            else
                yLo, yHi = baseYSnap, ySnap
            end
            local sh = yHi - yLo
            if sh >= 1 then
                areaIndex = areaIndex + 1
                local strip = pool[areaIndex]
                if not strip then
                    strip = parent:CreateTexture(nil, "BACKGROUND", nil, -1)
                    pool[areaIndex] = strip
                end
                strip._xL = xL
                strip._xR = xR
                strip._yLo = yLo
                strip._yHi = yHi
                strip:ClearAllPoints()
                strip:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", xL, yLo)
                strip:SetSize(colW, sh)
                if isNeg then
                    applyVerticalGradient(strip, areaNegBotC, areaNegTopC, areaNegFbC)
                else
                    applyVerticalGradient(strip, areaPosBotC, areaPosTopC, areaPosFbC)
                end
                strip:Show()
            end
        end
    end

    return areaIndex
end

local function animationsDisabled()
    local theme = (host and host.Theme) or (ns and ns.Theme)
    if theme and type(theme.AnimationsDisabled) == "function" then
        local ok, disabled = pcall(theme.AnimationsDisabled)
        if ok and disabled == true then return true end
    end
    return false
end

-- Zero-idle, zero-OnUpdate, combat-safe alpha ease-out via native WoW AnimationGroup.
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
        an:SetDuration(durationSec or 0.09)
        an:SetFromAlpha(fromAlpha or 0.25)
        an:SetToAlpha(toAlpha or 1.0)
        if an.SetSmoothing then an:SetSmoothing("OUT") end
    end
    local ctrl = { ag = ag, an = an, region = region, toAlpha = toAlpha or 1.0 }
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

local function formatAxisX(raw, longSpan)
    local s = tostring(raw or "")
    local b1 = s:byte(1)
    if not b1 then return "" end
    -- Fast path for already-formatted Realm Market labels ("12/03 14:00", "Thu 14:00")
    if b1 > 57 or b1 < 48 or s:find("/", 1, true) then
        return s
    end
    local a, b = s:match("^(%d%d%d%d%-%d%d%-%d%d)%s*%-%s*(%d%d%d%d%-%d%d%-%d%d)$")
    if a and b then
        if a == b then return formatAxisX(a, longSpan) end
        return formatAxisX(a, longSpan) .. " - " .. formatAxisX(b, longSpan)
    end
    local y, m, d, hhmm = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)%s+(%d%d:%d%d)$")
    if y and m and d and hhmm then
        if longSpan then
            local mn = MONTH_NAMES[tonumber(m)] or m
            return mn .. " " .. d
        end
        return hhmm
    end
    local hm = s:match("^(%d%d:%d%d)$")
    if hm then
        return hm
    end
    local dy, dm, dd = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if dy and dm and dd then
        local mn = MONTH_NAMES[tonumber(dm)] or dm
        if longSpan then
            return mn .. " '" .. dy:sub(3, 4)
        end
        return mn .. " " .. dd
    end
    return s
end

local function finiteNum(v)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v == -math.huge then
        return nil
    end
    return v
end

-- TSM-inspired nice-step Y-axis calculation: chooses clean round tick intervals
-- (1, 2, 2.5, 5, 7, 10 * 10^k) so gridlines land on readable numbers like 0g, 7g, 14g, 21g, 28g, 35g.
local function computeNiceYAxis(lo, hi, plotHeight, isMoney, yOpts)
    if lo == nil or hi == nil
        or lo ~= lo or hi ~= hi
        or lo == math.huge or lo == -math.huge
        or hi == math.huge or hi == -math.huge then
        return 0, 1, { 0, 1 }, 1
    end
    local optYMin = (type(yOpts) == "table") and finiteNum(yOpts.yMin) or nil
    local optYMax = (type(yOpts) == "table") and finiteNum(yOpts.yMax) or nil
    local optMinTickStep = (type(yOpts) == "table") and finiteNum(yOpts.minTickStep) or nil
    local optFixedStep = (type(yOpts) == "table") and finiteNum(yOpts.fixedStep) or nil
    if optYMin ~= nil then lo = math.min(lo, optYMin) end
    if optYMax ~= nil then hi = math.max(hi, optYMax) end
    local maxAbs = math.max(math.abs(lo), math.abs(hi))
    if lo == hi then
        local pad = isMoney and math.max(10000, maxAbs * 0.1) or math.max(0.25, maxAbs * 0.1)
        lo = lo >= 0 and math.max(0, lo - pad) or (lo - pad)
        hi = hi + pad
        maxAbs = math.max(math.abs(lo), math.abs(hi))
    end
    local maxTicks = math.max(3, math.min(6, math.floor((plotHeight or 140) / 26) + 1))
    local targetIntervals = math.max(2, maxTicks - 1)
    local rawRange = math.max(1e-6, hi - lo)
    local rawStep = rawRange / targetIntervals
    local minUnit = isMoney and (maxAbs >= 10000 and 10000 or (maxAbs >= 100 and 100 or 1))
        or ((optMinTickStep and optMinTickStep > 0) and optMinTickStep or 0.05)
    if rawStep < minUnit then rawStep = minUnit end
    local mag = 10 ^ math.floor(math.log10(rawStep))
    local norm = rawStep / mag
    local mult
    if norm <= 1.0 then mult = 1
    elseif norm <= 2.0 then mult = 2
    elseif norm <= 5.0 then mult = 5
    elseif norm <= 7.0 then mult = 7
    else mult = 10 end
    local step = (optFixedStep and optFixedStep > 0) and optFixedStep or math.max(minUnit, mult * mag)
    local niceLo
    if optYMin ~= nil and lo >= optYMin then
        niceLo = optYMin
    elseif lo < 0 then
        niceLo = math.floor((lo - step * 0.08) / step) * step
    else
        niceLo = math.floor(lo / step) * step
        if lo < step * 1.5 then niceLo = 0 end
    end
    local niceHi
    if optYMax ~= nil and hi <= optYMax then
        niceHi = optYMax
    elseif hi <= 0 and lo < 0 then
        niceHi = 0
    else
        niceHi = math.ceil((hi + step * 0.08) / step) * step
    end
    if niceHi <= niceLo then niceHi = niceLo + step end
    local ticks = {}
    local v = niceLo
    local guard = 0
    while v <= niceHi + step * 0.001 and guard < 12 do
        ticks[#ticks + 1] = math.abs(v) < step * 1e-6 and 0 or v
        v = v + step
        guard = guard + 1
    end
    if #ticks < 2 then ticks = { niceLo, niceHi } end
    return niceLo, niceHi, ticks, step
end

local function label(parent, point, x, y, align, size, weight)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint(point, x, y)
    fs:SetJustifyH(align or "LEFT")
    fs:SetWordWrap(false)
    applyFont(fs, size or 11, weight or "regular")
    setColor(fs, getPalette().textSecondary)
    return fs
end

local function hide(pool)
    for _, widget in pairs(pool) do widget:Hide() end
end

local function texture(parent, pool, i)
    if not pool[i] then pool[i] = parent:CreateTexture(nil, "ARTWORK") end
    pool[i]:ClearAllPoints()
    pool[i]:Show()
    return pool[i]
end

local function finiteValue(point)
    return finiteNum(point and point.value)
end

local function value(point)
    return finiteNum(point and point.value) or 0
end

local function key(point, i)
    return point.day or point.label or i
end

-- Two extrema per bucket plus endpoints keep spikes without growing frame pools.
local function samplePointsBudget(points, budget)
    local cap = math.max(2, tonumber(budget) or 60)
    local n = #points
    if n <= cap then return points end
    if cap == 2 then return { points[1], points[n] } end
    local numBuckets = math.max(1, math.floor((cap - 2) / 2))
    local out = { points[1] }
    for bucket = 1, numBuckets do
        local first = 2 + math.floor((bucket - 1) * (n - 2) / numBuckets)
        local last = 1 + math.floor(bucket * (n - 2) / numBuckets)
        if first <= last then
            local lo, hi = first, first
            for i = first + 1, last do
                if value(points[i]) < value(points[lo]) then lo = i end
                if value(points[i]) > value(points[hi]) then hi = i end
            end
            if lo > hi then lo, hi = hi, lo end
            out[#out + 1] = points[lo]
            if hi ~= lo then out[#out + 1] = points[hi] end
        end
    end
    out[#out + 1] = points[n]
    return out
end

local function sample(points)
    return samplePointsBudget(points, 60)
end

local function sampleRuns(runs, maxTotal)
    local cap = math.max(4, tonumber(maxTotal) or 60)
    local nRuns = #runs
    if nRuns == 0 then return {}, {} end
    if nRuns == 1 then
        local s = samplePointsBudget(runs[1], cap)
        return { s }, s
    end
    local total = 0
    for i = 1, nRuns do total = total + #runs[i] end
    if total <= cap then
        local flat = {}
        for i = 1, nRuns do
            local r = runs[i]
            for j = 1, #r do flat[#flat + 1] = r[j] end
        end
        return runs, flat
    end
    local outRuns, flat = {}, {}
    local remainingBudget = cap
    local remainingPts = total
    for i = 1, nRuns do
        local r = runs[i]
        local rn = #r
        local minNeed = (rn == 1) and 1 or 2
        local runsAfter = nRuns - i
        local maxAllowed = math.max(minNeed, remainingBudget - runsAfter)
        local share = math.max(minNeed, math.min(maxAllowed, math.floor((rn / math.max(1, remainingPts)) * remainingBudget + 0.5)))
        local sampled = (rn <= share) and r or samplePointsBudget(r, share)
        outRuns[i] = sampled
        for j = 1, #sampled do flat[#flat + 1] = sampled[j] end
        remainingBudget = math.max(0, remainingBudget - #sampled)
        remainingPts = math.max(0, remainingPts - rn)
    end
    return outRuns, flat
end

local function sampleStepItems(items, maxPts)
    local cap = math.max(4, tonumber(maxPts) or 60)
    local n = #items
    if n <= cap then return items end
    local numBuckets = math.max(1, math.floor((cap - 2) / 2))
    local out = { items[1] }
    for bucket = 1, numBuckets do
        local first = 2 + math.floor((bucket - 1) * (n - 2) / numBuckets)
        local last = 1 + math.floor(bucket * (n - 2) / numBuckets)
        if first <= last then
            local lo, hi = first, first
            for i = first + 1, last do
                if items[i].v < items[lo].v then lo = i end
                if items[i].v > items[hi].v then hi = i end
            end
            if lo > hi then lo, hi = hi, lo end
            out[#out + 1] = items[lo]
            if hi ~= lo then out[#out + 1] = items[hi] end
        end
    end
    out[#out + 1] = items[n]
    return out
end

local function sampleHitCategories(visibleCategories, primaryMap, maxHits)
    local cap = math.max(4, tonumber(maxHits) or 60)
    local n = #visibleCategories
    if n <= cap then return visibleCategories end
    local numBuckets = math.max(1, math.floor((cap - 2) / 2))
    local out = { visibleCategories[1] }
    for bucket = 1, numBuckets do
        local first = 2 + math.floor((bucket - 1) * (n - 2) / numBuckets)
        local last = 1 + math.floor(bucket * (n - 2) / numBuckets)
        if first <= last then
            local loIdx, hiIdx = nil, nil
            local loV, hiV = nil, nil
            if primaryMap then
                for i = first, last do
                    local pt = primaryMap[visibleCategories[i]]
                    local v = pt and finiteValue(pt) or nil
                    if v ~= nil then
                        if loV == nil or v < loV then loV, loIdx = v, i end
                        if hiV == nil or v > hiV then hiV, hiIdx = v, i end
                    end
                end
            end
            if loIdx == nil then
                local mid = math.floor((first + last) * 0.5)
                out[#out + 1] = visibleCategories[mid]
            else
                if loIdx > hiIdx then loIdx, hiIdx = hiIdx, loIdx end
                out[#out + 1] = visibleCategories[loIdx]
                if hiIdx ~= loIdx then out[#out + 1] = visibleCategories[hiIdx] end
            end
        end
    end
    out[#out + 1] = visibleCategories[n]
    return out
end

local function resolveZoneX(z, positions, visibleCategories, visTs, selectedFirst, selectedLast, categories, primaryMap, pointKeys)
    local zKey = z.key
    local zTs = finiteNum(z.ts)
    if zKey ~= nil then
        if positions[zKey] ~= nil then return positions[zKey] end
        if zTs ~= nil then
            local disambig = tostring(zKey) .. "@" .. tostring(zTs)
            if positions[disambig] ~= nil then return positions[disambig] end
        end
    end
    if zTs ~= nil and visTs then
        local prevK, prevT = nil, nil
        for k = 1, #visibleCategories do
            local t = visTs[k]
            if t ~= nil then
                if t == zTs then
                    return positions[visibleCategories[k]]
                end
                if prevT ~= nil and prevT < zTs and zTs < t then
                    local x0 = positions[visibleCategories[prevK]] or 0
                    local x1 = positions[visibleCategories[k]] or 0
                    return x0 + ((zTs - prevT) / (t - prevT)) * (x1 - x0)
                end
                prevK, prevT = k, t
            end
        end
        return nil
    end
    local zi = finiteNum(z.index)
    if zi ~= nil and zi >= selectedFirst and zi <= selectedLast then
        local loI = math.floor(zi)
        local hiI = math.ceil(zi)
        local cLo = categories[loI]
        local cHi = categories[hiI]
        if cLo and positions[cLo] ~= nil then
            if hiI == loI or not cHi or positions[cHi] == nil then
                return positions[cLo]
            end
            return positions[cLo] + (zi - loI) * (positions[cHi] - positions[cLo])
        end
    end
    if zKey ~= nil and primaryMap and primaryMap[zKey] then
        local pt = primaryMap[zKey]
        return positions[pointKeys[pt] or key(pt, 1)]
    end
    return nil
end

local function applyPlotBg(plotBg, pal, studioAccent)
    if not plotBg then return end
    if studioAccent and pal and pal.mode ~= "light" then
        plotBg:SetColorTexture(0.008, 0.012, 0.020, 0.84)
        return
    end
    local alt = pal and pal.cardAltBg
    if type(alt) == "table" and alt[1] ~= nil then
        if pal.mode == "light" then
            plotBg:SetColorTexture(alt[1], alt[2], alt[3], 0.85)
        else
            plotBg:SetColorTexture(alt[1] * 0.62, alt[2] * 0.62, alt[3] * 0.65, 0.82)
        end
    elseif pal and pal.mode == "light" then
        plotBg:SetColorTexture(0.955, 0.955, 0.968, 0.85)
    else
        plotBg:SetColorTexture(0.055, 0.059, 0.067, 0.78)
    end
end

local function applySurface(chart, pal, strokeKey, studioAccent)
    local h = H()
    local theme = h and h.Theme
    if not chart._surfaceInit then
        chart._surfaceInit = true
        chart._strokeKey = strokeKey or false
        if studioAccent ~= nil then chart._studioAccent = studioAccent end
        if theme and theme.NineApple then
            chart.card = theme.NineApple(chart, "glass_r10", "cardBg", chart._strokeKey, { noSpecular = true })
        elseif theme and theme.Card then
            chart.card = theme.Card(chart, chart, 10, false, pal.cardBg)
        end
    elseif studioAccent ~= nil then
        chart._studioAccent = studioAccent
    end
    if chart.card then
        if chart.card.UpdateTheme then
            chart.card:UpdateTheme("cardBg", chart._strokeKey)
        else
            if chart.card.SetFill then chart.card:SetFill(pal.cardBg[1], pal.cardBg[2], pal.cardBg[3], pal.cardBg[4] or 1) end
            if chart.card.SetColors then chart.card:SetColors(pal.cardBg, false) end
        end
        if not chart._strokeKey and chart.card.border and chart.card.border.SetShown then
            chart.card.border:SetShown(false)
        end
    end
    local ak = chart._studioAccent
    if ak and chart.CreateTexture then
        ensureStudioChrome(chart, "_studioBg", "_studioEdges", "_studioTopEdge")
        local isLight = pal and (pal.mode == "light")
        local isGold = (ak == "gold" or ak == "amber")
        if not isLight then
            local custom = theme and theme.IsCustomSkin and theme.IsCustomSkin()
            chart._studioBg:SetColorTexture(0.010, 0.015, 0.024, custom and 0.84 or 0.64)
            chart._studioBg:Show()
            local edgeThick = isGold and 1 or 2
            local ec = isGold and { 0.95, 0.72, 0.22, 0.56 } or { 0.20, 0.74, 0.98, custom and 0.78 or 0.58 }
            paintStudioEdges(chart._studioEdges, edgeThick, ec, ec[4])
            local tc = isGold and { 0.98, 0.76, 0.24, 0.94 } or { 0.30, 0.80, 1.00, 0.95 }
            chart._studioTopEdge:SetColorTexture(tc[1], tc[2], tc[3], tc[4])
            chart._studioTopEdge:Show()
        else
            chart._studioBg:Hide()
            for _, e in ipairs(chart._studioEdges) do e:Hide() end
            local tc = isGold and { 0.82, 0.46, 0.06, 0.76 } or { 0.06, 0.48, 0.88, 0.76 }
            chart._studioTopEdge:SetColorTexture(tc[1], tc[2], tc[3], tc[4])
            chart._studioTopEdge:Show()
        end
    end
end

local function tooltipPalette()
    local pal = getPalette()
    if pal and pal.mode == "light" then
        local h = H()
        local dark = h and h.Theme and h.Theme.PALETTES and h.Theme.PALETTES.dark
        return dark or FALLBACK_PALETTES.dark
    end
    return pal
end
Chart.TooltipPalette = tooltipPalette

local function stylePillButton(btn, pal)
    local host = H()
    local theme = host and host.Theme
    local custom = theme and theme.IsCustomSkin and theme.IsCustomSkin()
    local kind = custom and "glass_r8" or "pill"
    local stroke = custom and "frameBorder" or false
    if not btn._pillInit then
        btn._pillInit = true
        if btn.SetPushedTextOffset then btn:SetPushedTextOffset(0, 0) end
        if theme and theme.NineApple then
            btn._pillSurface = theme.NineApple(btn, kind, "pillTrack", stroke, { noSpecular = true, cornerSize = 5 })
        else
            local bg = btn:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetTexture(assetPath("pill_fill"))
            btn._pillBg = bg
        end
    end
    local r, g, b, a = unpack(pal.pillTrack)
    if btn._pillSurface then
        if btn._pillSurface.UpdateTheme then
            btn._pillSurface:UpdateTheme("pillTrack", stroke)
        elseif btn._pillSurface.SetFill then
            btn._pillSurface:SetFill(r, g, b, a)
        end
    elseif btn._pillBg and btn._pillBg.SetVertexColor then
        btn._pillBg:SetVertexColor(r, g, b, a or 0.10)
    end
    setColor(btn.text, pal.text)
end

local function isAxisExpandedCurrency(theme)
    if not theme then return false end
    if theme.GetCurrencySectionState then
        local st = theme.GetCurrencySectionState("overview_portfolio")
        if type(st) == "table" then
            local fm = st.formatMode or "compact"
            if fm == "full_fixed" or fm == "fixed_4g" or fm == "zero_padded" or fm == "unpadded_all" or fm == "custom" then
                return true
            end
            if st.unitStyle == "icons" and fm ~= "compact" then
                return true
            end
            return false
        end
    end
    return theme.GetPriceDisplayMode and theme.GetPriceDisplayMode() == "full_fixed" or false
end

local function moneyAxisWidth()
    local host = H()
    local theme = host and host.Theme
    if not isAxisExpandedCurrency(theme) then
        return 64
    end
    local st = theme and theme.GetCurrencySectionState and theme.GetCurrencySectionState("overview_portfolio")
    if type(st) == "table" and (st.formatMode or "compact") == "full_fixed" and (st.unitStyle or "text") ~= "icons" then
        return 90
    end
    if theme and theme.GetCurrencyColumnWidth then
        local w = tonumber(theme.GetCurrencyColumnWidth("overview_portfolio", true))
        if w and w == w and w ~= math.huge then
            return math.max(90, math.min(112, math.floor(w + 0.5)))
        end
    end
    return 90
end

local function base(parent, width, height, opts)
    opts = opts or {}
    local pal = getPalette()
    local chart = CreateFrame("Frame", nil, parent)
    chart:SetSize(width, height)
    chart._compactOpt = (opts.compact == true)
    chart._studioAccent = opts.studioAccent
    chart._deferThemeRedraw = (opts.deferThemeRedraw == true)
    chart._defaultEmptyText = opts.emptyText or "No data for selected period"
    applySurface(chart, pal, opts.borderKey, opts.studioAccent)

    local isCompact = chart._compactOpt or ((tonumber(height) or 195) <= 165)
    local hdrH = isCompact and 34 or 48

    chart.title = label(chart, "TOPLEFT", isCompact and 12 or 16, isCompact and -9 or -15, "LEFT", isCompact and 12 or 15, "semibold")
    setColor(chart.title, pal.text)

    chart.summary = label(chart, "TOPRIGHT", isCompact and -12 or -16, isCompact and -10 or -16, "RIGHT", isCompact and 11 or 12, "regular")
    setColor(chart.summary, pal.textSecondary)
    chart.summary:SetWidth(math.max(1, width * (isCompact and 0.44 or 0.34)))
    chart.title:SetPoint("TOPRIGHT", chart.summary, "TOPLEFT", isCompact and -8 or -12, 1)

    local headerSep = chart:CreateTexture(nil, "BORDER")
    headerSep:SetPoint("TOPLEFT", 0, -hdrH)
    headerSep:SetPoint("TOPRIGHT", 0, -hdrH)
    headerSep:SetHeight(1)
    headerSep:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], (pal.separator[4] or 0.4) * 0.50)
    chart.headerSep = headerSep

    chart.empty = label(chart, "CENTER", 0, -14, "CENTER", 12, "regular")
    setColor(chart.empty, pal.textMuted)
    chart.empty:SetText(chart._defaultEmptyText)

    chart.plot = CreateFrame("Frame", nil, chart)
    chart.plot:SetPoint("TOPLEFT", 76, -(hdrH + 2))
    chart.plot:SetSize(math.max(1, width - 94), math.max(1, height - hdrH - BOTTOM_AXIS_PAD))
    chart.plotWidth, chart.plotHeight = math.max(1, width - 94), math.max(1, height - hdrH - BOTTOM_AXIS_PAD)

    -- TSM-style deep recessed plot canvas so anti-aliased curves & gridlines pop cleanly
    chart._plotBg = chart.plot:CreateTexture(nil, "BACKGROUND", nil, -2)
    chart._plotBg:SetAllPoints(chart.plot)
    applyPlotBg(chart._plotBg, pal, chart._studioAccent)

    chart.yLabels, chart.xLabels = {}, {}
    for i = 1, 3 do
        local fraction = (i - 1) / 2
        chart.yLabels[i] = label(chart.plot, "BOTTOMLEFT", -8, chart.plotHeight * fraction, "RIGHT", 10, "regular")
        chart.yLabels[i]:ClearAllPoints()
        chart.yLabels[i]:SetPoint("RIGHT", chart.plot, "BOTTOMLEFT", -8, chart.plotHeight * fraction)
        chart.yLabels[i]:SetWidth(64)
        setColor(chart.yLabels[i], pal.textSecondary)
        chart.xLabels[i] = label(chart.plot, "BOTTOMLEFT", chart.plotWidth * fraction, -14,
            i == 1 and "LEFT" or (i == 3 and "RIGHT" or "CENTER"), 10, "regular")
        chart.xLabels[i]:ClearAllPoints()
        chart.xLabels[i]:SetPoint(i == 1 and "LEFT" or (i == 3 and "RIGHT" or "CENTER"),
            chart.plot, "BOTTOMLEFT", chart.plotWidth * fraction, -13)
        chart.xLabels[i]:SetWidth(84)
        setColor(chart.xLabels[i], pal.textSecondary)
    end

    chart._lines, chart._glowLines, chart._areaStrips, chart._bandStrips, chart._dots, chart._bars, chart._hits = {}, {}, {}, {}, {}, {}, {}
    chart._yAxisLines, chart._yAxisLabels, chart._xAxisLabels, chart._rightYAxisLabels = {}, {}, {}, {}
    chart._refLines, chart._refLabels = {}, {}
    chart._hasRightAxis = false
    chart._onZoomRange = opts.onZoomRange
    chart._legendItems = nil
    chart._legendSwatches, chart._legendLabels = {}, {}
    chart._hasLegend, chart._legendHeight = false, 0
    chart._isMoneyChart = (opts.formatY == nil)

    -- TSM-style hover crosshair, snapped highlight dot, floating value readout & drag-zoom selection box
    chart._hoverLine = chart.plot:CreateTexture(nil, "OVERLAY")
    chart._hoverLine:SetWidth(1)
    chart._hoverLine:SetColorTexture(pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.85)
    chart._hoverLine:Hide()

    chart._hoverDot = chart.plot:CreateTexture(nil, "OVERLAY")
    chart._hoverDot:SetSize(8, 8)
    chart._hoverDot:SetTexture(assetPath("circle_fill"))
    chart._hoverDot:SetVertexColor(pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 1)
    chart._hoverDot:Hide()

    chart._hoverBg = chart.plot:CreateTexture(nil, "OVERLAY", nil, 0)
    chart._hoverBg:Hide()

    chart._hoverText = chart.plot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    applyFont(chart._hoverText, 10, "semibold")
    setColor(chart._hoverText, pal.accentOrange)
    chart._hoverText:SetWordWrap(false)
    chart._hoverText:Hide()

    chart._hoverBar = chart.plot:CreateTexture(nil, "BACKGROUND", nil, -1)
    chart._hoverBar:Hide()

    chart._hoverLineEase = attachAlphaEase(chart._hoverLine, 0.085, 0.25, 1.0)
    chart._hoverDotEase = attachAlphaEase(chart._hoverDot, 0.085, 0.25, 1.0)
    chart._hoverBarEase = attachAlphaEase(chart._hoverBar, 0.085, 0.25, 1.0)
    chart._isHovering = false

    chart._selectionBox = chart.plot:CreateTexture(nil, "ARTWORK")
    chart._selectionBox:SetColorTexture(pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3], 0.18)
    chart._selectionBox:Hide()

    chart.resetZoom = CreateFrame("Button", nil, chart)
    chart.resetZoom:SetSize(isCompact and 70 or 78, isCompact and 18 or 22)
    chart.resetZoom:SetPoint("TOPRIGHT", chart.plot, "TOPRIGHT", -4, -4)
    if chart.plot.GetFrameLevel and chart.resetZoom.SetFrameLevel then
        chart.resetZoom:SetFrameLevel(chart.plot:GetFrameLevel() + 5)
    end
    chart.resetZoom.text = chart.resetZoom:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    chart.resetZoom.text:SetPoint("CENTER", chart.resetZoom, "CENTER", 0, 0)
    setFontSize(chart.resetZoom.text, 10, "regular")
    chart.resetZoom.text:SetText("Reset Zoom")
    stylePillButton(chart.resetZoom, pal)
    chart.resetZoom:SetScript("OnClick", function()
        chart._zoomRange = nil
        if chart._redraw then chart._redraw() end
        if chart._onZoomRange and not chart._syncZoomActive then
            chart._onZoomRange(nil)
        end
    end)
    chart.resetZoom:Hide()

    function chart:_hideHover()
        self._isHovering = false
        self._activeHoverIdx = nil
        if self._hoverLineEase then self._hoverLineEase:Stop() end
        if self._hoverDotEase then self._hoverDotEase:Stop() end
        if self._hoverBarEase then self._hoverBarEase:Stop() end
        if self._hoverLine then self._hoverLine:Hide() end
        if self._hoverDot then self._hoverDot:Hide() end
        if self._hoverBar then self._hoverBar:Hide() end
        if self._hoverBg then self._hoverBg:Hide() end
        if self._hoverText then self._hoverText:Hide() end
        if self._onHoverIndex and not self._syncHoverActive then self._onHoverIndex(nil) end
        if self._onHoverFraction and not self._syncHoverActive then self._onHoverFraction(nil) end
    end

    function chart:SetHoverIndex(idx)
        if idx and idx == self._activeHoverIdx and self._isHovering then return end
        local hit = idx and self._hits and self._hits[idx] or nil
        self._syncHoverActive = true
        if hit and hit.hoverMeta and (not hit.IsShown or hit:IsShown()) then
            self._activeHoverIdx = idx
            local hm = hit.hoverMeta
            self:_showHover(hm.x, hm.y, hm.label, hm.color, hm.barLeft, hm.barSlotW)
        else
            self:_hideHover()
        end
        self._syncHoverActive = nil
    end

    function chart:SetHoverFraction(frac)
        if type(frac) ~= "number" or frac ~= frac or frac == math.huge or frac == -math.huge then
            self._syncHoverActive = true
            self:_hideHover()
            self._syncHoverActive = nil
            return
        end
        local n = self._hitCount or 0
        if n < 1 then
            self._syncHoverActive = true
            self:_hideHover()
            self._syncHoverActive = nil
            return
        end
        local clamped = math.max(0, math.min(1, frac))
        local targetX = clamped * math.max(1, self.plotWidth or 1)
        local bestIdx = nil
        local bestDist = nil
        for i = 1, n do
            local hit = self._hits and self._hits[i]
            if hit and hit.hoverMeta and (not hit.IsShown or hit:IsShown()) then
                local hLeft = hit._hitLeft
                local hRight = hit._hitRight
                if type(hLeft) == "number" and type(hRight) == "number" and targetX >= hLeft and targetX <= hRight then
                    bestIdx = i
                    break
                end
                local hx = tonumber(hit.hoverMeta.x)
                if hx ~= nil then
                    local d = math.abs(hx - targetX)
                    if bestDist == nil or d < bestDist then
                        bestDist = d
                        bestIdx = i
                    end
                end
            end
        end
        if not bestIdx then
            bestIdx = math.max(1, math.min(n, math.floor(clamped * n) + 1))
        end
        self:SetHoverIndex(bestIdx)
    end

    function chart:SetZoomRange(range)
        self._syncZoomActive = true
        if range == nil or range == false then
            if self._zoomRange ~= nil then
                self._zoomRange = nil
                if self._redraw then self._redraw() end
            end
            self._syncZoomActive = nil
            return
        end
        local rawN = self._rawPointCount or 0
        if type(range) ~= "table" or rawN < 2 then
            self._syncZoomActive = nil
            return
        end
        local r1 = finiteNum(range[1])
        local r2 = finiteNum(range[2])
        if r1 == nil or r2 == nil then
            self._syncZoomActive = nil
            return
        end
        if r1 > r2 then r1, r2 = r2, r1 end
        local srcN = finiteNum(range.rawCount)
        if srcN and srcN > 1 and srcN ~= rawN then
            local f1 = math.max(0, math.min(1, (r1 - 1) / (srcN - 1)))
            local f2 = math.max(0, math.min(1, (r2 - 1) / (srcN - 1)))
            r1 = 1 + math.floor(f1 * (rawN - 1))
            r2 = 1 + math.floor(f2 * (rawN - 1) + 0.5)
        else
            r1 = math.floor(r1)
            r2 = math.floor(r2 + 0.5)
        end
        r1 = math.max(1, math.min(rawN - 1, r1))
        r2 = math.max(r1 + 1, math.min(rawN, r2))
        if self._zoomRange and self._zoomRange[1] == r1 and self._zoomRange[2] == r2 then
            self._syncZoomActive = nil
            return
        end
        self._zoomRange = { r1, r2 }
        if self._redraw then self._redraw() end
        self._syncZoomActive = nil
    end

    function chart:_drawRefLines(refLines, lo, hi, pal)
        if type(refLines) ~= "table" or #refLines == 0 then return end
        local rangeY = math.max(1e-6, hi - lo)
        local textCol = pal and pal.textMuted or { 0.6, 0.64, 0.72, 1 }
        local lineIdx = 0
        for _, rl in ipairs(refLines) do
            local rv = finiteNum(rl and rl.value)
            if rv and rv >= lo - rangeY * 0.01 and rv <= hi + rangeY * 0.01 then
                lineIdx = lineIdx + 1
                local yPos = math.max(0, math.min(self.plotHeight, (rv - lo) / rangeY * self.plotHeight))
                local ln = self._refLines[lineIdx]
                if not ln then
                    ln = self.plot:CreateTexture(nil, "BACKGROUND", nil, 1)
                    self._refLines[lineIdx] = ln
                end
                local rc = rl.color or pal.separator or { 0.55, 0.62, 0.72, 0.65 }
                ln:ClearAllPoints()
                ln:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", 0, yPos)
                ln:SetSize(self.plotWidth, 1)
                ln:SetColorTexture(rc[1], rc[2], rc[3], rc[4] or 0.65)
                ln:Show()
                if rl.label and rl.label ~= "" then
                    local lb = self._refLabels[lineIdx]
                    if not lb then
                        lb = label(self.plot, "RIGHT", -4, yPos, "RIGHT", 9, "regular")
                        self._refLabels[lineIdx] = lb
                    end
                    lb:ClearAllPoints()
                    local ly = math.max(6, math.min(self.plotHeight - 6, yPos + 7))
                    lb:SetPoint("BOTTOMRIGHT", self.plot, "BOTTOMLEFT", self.plotWidth - 4, ly)
                    lb:SetWidth(90)
                    setColor(lb, rl.color or textCol)
                    lb:SetText(tostring(rl.label))
                    lb:Show()
                end
            end
        end
    end

    function chart:_showHover(x, y, hoverLabel, dotColor, barLeft, barSlotW)
        local p = getPalette()
        local accent = dotColor or p.accentOrange
        local instant = (self._isHovering == true)
        self._isHovering = true
        if barLeft ~= nil and barSlotW ~= nil and self._hoverBar then
            if self._hoverLine then self._hoverLine:Hide() end
            if self._hoverDot then self._hoverDot:Hide() end
            self._hoverBar:ClearAllPoints()
            self._hoverBar:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", barLeft, 0)
            self._hoverBar:SetSize(math.max(2, barSlotW), math.max(1, self.plotHeight))
            if p.mode == "light" then
                self._hoverBar:SetColorTexture(0, 0, 0, 0.06)
            else
                self._hoverBar:SetColorTexture(1, 1, 1, 0.07)
            end
            self._hoverBar:Show()
            if self._hoverBarEase then self._hoverBarEase:Play(instant) end
        else
            if self._hoverBar then self._hoverBar:Hide() end
            if self._hoverLine then
                self._hoverLine:ClearAllPoints()
                self._hoverLine:SetColorTexture(accent[1], accent[2], accent[3], 0.72)
                self._hoverLine:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", x, 0)
                self._hoverLine:SetSize(1, math.max(1, self.plotHeight))
                self._hoverLine:Show()
                if self._hoverLineEase then self._hoverLineEase:Play(instant) end
            end
            if self._hoverDot and y ~= nil then
                self._hoverDot:ClearAllPoints()
                self._hoverDot:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", x - 4, y - 4)
                self._hoverDot:SetVertexColor(accent[1], accent[2], accent[3], 1)
                self._hoverDot:Show()
                if self._hoverDotEase then self._hoverDotEase:Play(instant) end
            elseif self._hoverDot then
                self._hoverDot:Hide()
            end
        end
        if self._hoverText and hoverLabel and hoverLabel ~= "" then
            self._hoverText:SetText(hoverLabel)
            setColor(self._hoverText, p.text)
            local tw = (self._hoverText.GetStringWidth and self._hoverText:GetStringWidth()) or (#hoverLabel * 6)
            local rightLimit = self.plotWidth - 4
            if self.resetZoom and self.resetZoom:IsShown() then
                local rzW = (self.resetZoom.GetWidth and self.resetZoom:GetWidth()) or 78
                rightLimit = math.max(28, math.min(rightLimit, self.plotWidth - rzW - 10))
            end
            local pillW = math.min(math.max(24, tw + 10), math.max(24, rightLimit - 4))
            local pillX = math.max(4, math.min(rightLimit - pillW, x - pillW * 0.5))
            self._hoverText:ClearAllPoints()
            self._hoverText:SetPoint("TOPLEFT", self.plot, "TOPLEFT", pillX + 5, -5)
            self._hoverText:SetWidth(math.max(14, pillW - 10))
            self._hoverText:Show()
            if self._hoverBg then
                self._hoverBg:ClearAllPoints()
                self._hoverBg:SetPoint("TOPLEFT", self.plot, "TOPLEFT", pillX, -3)
                self._hoverBg:SetSize(pillW, 16)
                if p.mode == "light" then
                    self._hoverBg:SetColorTexture(1.0, 1.0, 1.0, 0.90)
                else
                    self._hoverBg:SetColorTexture(0.04, 0.05, 0.08, 0.86)
                end
                self._hoverBg:Show()
            end
        else
            if self._hoverText then self._hoverText:Hide() end
            if self._hoverBg then self._hoverBg:Hide() end
        end
    end

    function chart:ApplyTheme()
        local p = getPalette()
        applySurface(self, p)
        setColor(self.title, p.text)
        if type(self._summaryColor) == "table" then
            setColor(self.summary, self._summaryColor)
        elseif self._summaryPositive == true then
            setColor(self.summary, p.accentGreen)
        elseif self._summaryPositive == false then
            setColor(self.summary, p.accentRed)
        else
            setColor(self.summary, p.textSecondary)
        end
        setColor(self.empty, p.textMuted)
        if self.headerSep then
            self.headerSep:SetColorTexture(p.separator[1], p.separator[2], p.separator[3], (p.separator[4] or 0.4) * 0.50)
        end
        for i = 1, 3 do
            setColor(self.yLabels[i], p.textSecondary)
            setColor(self.xLabels[i], p.textSecondary)
        end
        for _, lbl in ipairs(self._yAxisLabels) do setColor(lbl, p.textSecondary) end
        for _, lbl in ipairs(self._xAxisLabels) do setColor(lbl, p.textSecondary) end
        for _, lbl in ipairs(self._rightYAxisLabels) do setColor(lbl, lbl._axisColor or p.textSecondary) end
        for _, gl in ipairs(self._yAxisLines) do
            gl:SetColorTexture(p.separator[1], p.separator[2], p.separator[3], (p.separator[4] or 0.4) * 0.42)
        end
        if self.baseline then
            self.baseline:SetColorTexture(p.separator[1], p.separator[2], p.separator[3], math.min(0.65, (p.separator[4] or 0.4) * 0.90))
        end
        if self._plotBg then
            applyPlotBg(self._plotBg, p, self._studioAccent)
        end
        if self._selectionBox then
            self._selectionBox:SetColorTexture(p.accentBlue[1], p.accentBlue[2], p.accentBlue[3], 0.18)
        end
        stylePillButton(self.resetZoom, p)
        if self._deferThemeRedraw then return end
        if self.IsVisible and not self:IsVisible() then
            self._dirtyThemeRedraw = true
            return
        end
        if self._layoutLegend then self:_layoutLegend() end
        if self._redraw then self._redraw() end
    end

    function chart:_layoutLegend(cwOverride, chOverride)
        hide(self._legendSwatches)
        hide(self._legendLabels)
        local items = self._legendItems
        if type(items) ~= "table" or #items == 0 then
            if self._legendHeight ~= 0 then
                self._legendHeight = 0
            end
            return
        end
        local pal = getPalette()
        local cw = cwOverride or (self.GetWidth and self:GetWidth()) or width or 400
        local ch = chOverride or (self.GetHeight and self:GetHeight()) or height or 200
        local isCompact = self._compactOpt or (ch <= 165)
        local hdrH = isCompact and 34 or 48
        local startX = isCompact and 12 or 16
        local x = startX
        local row = 1
        local y = -(hdrH + 10)
        local maxX = cw - 12
        for i, item in ipairs(items) do
            local col = item.color or pal.accentBlue
            local shape = item.shape or "line"
            local swW, swH = 12, 3
            if shape == "dot" then
                swW, swH = 8, 8
            elseif shape == "band" then
                swW, swH = 12, 8
            elseif shape == "bar" then
                swW, swH = 8, 10
            elseif shape == "step" then
                swW, swH = 12, 5
            end
            local txt = tostring(item.label or "")
            local lbl = self._legendLabels[i]
            if not lbl then
                lbl = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                self._legendLabels[i] = lbl
                applyFont(lbl, 10, "regular")
            end
            setColor(lbl, pal.textSecondary)
            lbl:SetWordWrap(false)
            lbl:SetText(txt)
            local tw = (lbl.GetStringWidth and lbl:GetStringWidth()) or 0
            if tw <= 1 then tw = #txt * 5.6 end
            local needW = swW + 4 + tw
            if (x > startX) and (x + needW > maxX) and row < 2 then
                row = 2
                x = startX
                y = -(hdrH + 26)
            end
            local rem = maxX - (x + swW + 4)
            if rem < 18 then
                lbl:Hide()
                break
            end
            local sw = self._legendSwatches[i]
            if not sw then
                sw = self:CreateTexture(nil, "ARTWORK", nil, 2)
                self._legendSwatches[i] = sw
            end
            if shape == "dot" then
                sw:SetTexture(assetPath("circle_fill"))
                sw:SetVertexColor(col[1], col[2], col[3], col[4] or 1)
            elseif shape == "band" then
                sw:SetColorTexture(col[1], col[2], col[3], math.max(0.32, col[4] or 0.35))
                if sw.SetVertexColor then sw:SetVertexColor(1, 1, 1, 1) end
            elseif shape == "bar" then
                sw:SetColorTexture(col[1], col[2], col[3], col[4] or 0.92)
                if sw.SetVertexColor then sw:SetVertexColor(1, 1, 1, 1) end
            elseif shape == "step" then
                sw:SetColorTexture(col[1], col[2], col[3], col[4] or 0.95)
                if sw.SetVertexColor then sw:SetVertexColor(1, 1, 1, 1) end
            else
                sw:SetColorTexture(col[1], col[2], col[3], col[4] or 1)
                if sw.SetVertexColor then sw:SetVertexColor(1, 1, 1, 1) end
            end
            sw:ClearAllPoints()
            sw:SetSize(swW, swH)
            sw:SetPoint("LEFT", self, "TOPLEFT", x, y)
            sw:Show()

            lbl:ClearAllPoints()
            lbl:SetPoint("LEFT", sw, "RIGHT", 4, 0)
            lbl:SetWidth(math.min(tw + 2, rem))
            lbl:Show()
            x = x + swW + 4 + math.min(tw, rem) + 12
        end
        local wantH = (row == 2) and 34 or 20
        if self._legendHeight ~= wantH then
            self._legendHeight = wantH
            return true
        end
        return false
    end

    function chart:_setLegend(items)
        local has = (type(items) == "table" and #items > 0) and true or false
        self._legendItems = has and items or nil
        self._hasLegend = has
        if not has then
            if self._legendHeight ~= 0 then
                self._legendHeight = 0
                self:Layout(nil, nil, true)
            end
            hide(self._legendSwatches)
            hide(self._legendLabels)
            return
        end
        local changed = self:_layoutLegend()
        if changed then
            self._skipLegendInLayout = true
            self:Layout(nil, nil, true)
            self._skipLegendInLayout = nil
        end
    end

    chart._axisWidthOverride = opts.axisWidth
    function chart:_resolveAxisWidth()
        if self._axisWidthOverride then return self._axisWidthOverride end
        if self._isMoneyChart == false then return 64 end
        return moneyAxisWidth()
    end

    function chart:Layout(chartWidth, chartHeight, skipRedraw)
        chartWidth = math.max(1, chartWidth or (self.GetWidth and self:GetWidth()) or width)
        chartHeight = math.max(1, chartHeight or (self.GetHeight and self:GetHeight()) or height)
        local isCompact = self._compactOpt or (chartHeight <= 165)
        local hdrH = isCompact and 34 or 48
        local preLegendH = self._hasLegend and (self._legendHeight or 20) or 0
        local wantAxisW = self:_resolveAxisWidth()
        local wantRightAxis = (self._hasRightAxis == true)
        if self._laidOutW == chartWidth and self._laidOutH == chartHeight and self._laidOutAxisW == wantAxisW
            and self._laidOutLegendH == preLegendH and self._laidOutRightAxis == wantRightAxis then
            return
        end
        if self.SetSize then self:SetSize(chartWidth, chartHeight) end
        if self._hasLegend and self._layoutLegend and not self._skipLegendInLayout then
            self:_layoutLegend(chartWidth, chartHeight)
        end
        local legendH = self._hasLegend and (self._legendHeight or 20) or 0
        self._laidOutW, self._laidOutH, self._laidOutAxisW, self._laidOutLegendH, self._laidOutRightAxis = chartWidth, chartHeight, wantAxisW, legendH, wantRightAxis
        self.axisWidth = wantAxisW
        local plotLeft = self.axisWidth + 12
        local plotRight = wantRightAxis and (self.axisWidth + 12) or 18
        self.plotWidth = math.max(1, chartWidth - plotLeft - plotRight)
        self.plotHeight = math.max(1, chartHeight - hdrH - legendH - BOTTOM_AXIS_PAD)
        self.summary:ClearAllPoints()
        self.summary:SetPoint("TOPRIGHT", self, "TOPRIGHT", isCompact and -12 or -16, isCompact and -10 or -16)
        self.summary:SetWidth(math.max(1, math.floor(chartWidth * (isCompact and 0.36 or 0.30))))
        self.title:ClearAllPoints()
        self.title:SetPoint("TOPLEFT", self, "TOPLEFT", isCompact and 12 or 16, isCompact and -9 or -15)
        self.title:SetPoint("TOPRIGHT", self.summary, "TOPLEFT", isCompact and -8 or -12, 1)
        if self._afterLayout then self._afterLayout(self, chartWidth, chartHeight) end
        if self.headerSep then
            self.headerSep:ClearAllPoints()
            self.headerSep:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -hdrH)
            self.headerSep:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, -hdrH)
        end
        self.plot:ClearAllPoints()
        self.plot:SetPoint("TOPLEFT", plotLeft, -(hdrH + legendH + 2))
        self.plot:SetSize(self.plotWidth, self.plotHeight)
        if self.resetZoom then
            self.resetZoom:SetSize(isCompact and 70 or 78, isCompact and 18 or 22)
            if self.resetZoom.SetPushedTextOffset then self.resetZoom:SetPushedTextOffset(0, 0) end
            self.resetZoom:ClearAllPoints()
            self.resetZoom:SetPoint("TOPRIGHT", self.plot, "TOPRIGHT", -4, -4)
        end
        for i = 1, 3 do
            local fraction = (i - 1) / 2
            self.yLabels[i]:ClearAllPoints()
            self.yLabels[i]:SetPoint("RIGHT", self.plot, "BOTTOMLEFT", -8, self.plotHeight * fraction)
            self.yLabels[i]:SetWidth(self.axisWidth)
            self.xLabels[i]:ClearAllPoints()
            self.xLabels[i]:SetPoint(i == 1 and "LEFT" or (i == 3 and "RIGHT" or "CENTER"),
                self.plot, "BOTTOMLEFT", self.plotWidth * fraction, -13)
        end
        if self._redraw and not skipRedraw then self._redraw() end
    end

    local function cursorFraction(self)
        if not GetCursorPosition or not self.plot.GetLeft then return nil end
        local x = GetCursorPosition()
        if type(x) ~= "number" then return nil end
        local scale = self.plot.GetEffectiveScale and self.plot:GetEffectiveScale() or 1
        if not scale or scale == 0 then scale = 1 end
        local left = self.plot:GetLeft()
        if type(left) ~= "number" then return nil end
        return math.max(0, math.min(1, (x / scale - left) / math.max(1, self.plotWidth)))
    end

    function chart:_beginRange()
        self._dragStart = cursorFraction(self)
    end

    function chart:_updateSelection(x)
        if not self._dragStart or not self._selectionBox then return end
        local startX = self._dragStart * self.plotWidth
        local minX = math.min(startX, x)
        local maxX = math.max(startX, x)
        if maxX - minX >= 2 then
            self._selectionBox:ClearAllPoints()
            self._selectionBox:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", minX, 0)
            self._selectionBox:SetSize(maxX - minX, math.max(1, self.plotHeight))
            self._selectionBox:Show()
        else
            self._selectionBox:Hide()
        end
    end

    function chart:_endRange()
        local start, finish = self._dragStart, cursorFraction(self)
        self._dragStart = nil
        if self._selectionBox then self._selectionBox:Hide() end
        if start == nil or finish == nil or not self._rawPointCount or self._rawPointCount < 2 then return end
        local current = self._zoomRange or { 1, self._rawPointCount }
        local span = current[2] - current[1]
        local a = current[1] + math.floor(math.min(start, finish) * span)
        local b = current[1] + math.floor(math.max(start, finish) * span + 0.5)
        if b - a < 1 then return end
        self._zoomRange = { math.max(1, a), math.min(self._rawPointCount, b) }
        if self._redraw then self._redraw() end
        if self._onZoomRange and not self._syncZoomActive then
            self._onZoomRange({ self._zoomRange[1], self._zoomRange[2], rawCount = self._rawPointCount })
        end
    end

    function chart:_cancelDrag()
        self._dragStart = nil
        if self._selectionBox then self._selectionBox:Hide() end
    end

    chart.plot:EnableMouse(true)
    chart.plot:SetScript("OnMouseDown", function(_, button) if not button or button == "LeftButton" then chart:_beginRange() end end)
    chart.plot:SetScript("OnMouseUp", function(_, button) if not button or button == "LeftButton" then chart:_endRange() end end)
    chart.plot:SetScript("OnLeave", function()
        if chart._dragStart and (not _G.IsMouseButtonDown or not _G.IsMouseButtonDown("LeftButton")) then
            chart:_cancelDrag()
        end
    end)
    chart.plot:SetScript("OnHide", function()
        chart:_cancelDrag()
        chart:_hideHover()
    end)

    function chart:SetTitle(txt) self.title:SetText(txt or "") end

    function chart:_clearRender()
        hide(self._lines); hide(self._glowLines); hide(self._areaStrips); hide(self._bandStrips); hide(self._dots); hide(self._bars); hide(self._hits)
        hide(self._yAxisLines); hide(self._yAxisLabels); hide(self._xAxisLabels); hide(self._rightYAxisLabels)
        hide(self._refLines); hide(self._refLabels)
        hide(self._legendSwatches); hide(self._legendLabels)
        self._hitCount = 0
        self._activeHoverIdx = nil
        self._dragStart = nil
        self._syncHoverActive = true
        self:_hideHover()
        self._syncHoverActive = nil
        if self._selectionBox then self._selectionBox:Hide() end
        for _, hit in pairs(self._hits) do hit.tooltip = nil; hit.hoverMeta = nil end
        if self.baseline then self.baseline:Hide() end
        self._lastSeries, self._lastBars, self._pointCount, self._barCount = {}, {}, 0, 0
        self._summaryPositive = nil
        self._summaryColor = nil
        self.resetZoom:Hide()
        self.summary:SetText("")
        for i = 1, 3 do
            self.xLabels[i]:SetText(""); self.xLabels[i]:Hide()
            self.yLabels[i]:SetText(""); self.yLabels[i]:Hide()
        end
        self.empty:Show()
        if GameTooltip and self._tooltipOwner then GameTooltip:Hide(); self._tooltipOwner = nil end
    end

    function chart:Clear()
        local hadLegend = (self._legendHeight or 0) ~= 0 or (self._laidOutLegendH or 0) ~= 0
        local hadRightAxis = (self._hasRightAxis == true) or (self._laidOutRightAxis == true)
        self._inputSeries, self._inputBars = nil, nil
        self._zoomRange, self._rawCategories, self._rawPointCount = nil, nil, 0
        self._legendItems, self._hasLegend, self._legendHeight = nil, false, 0
        self._hasRightAxis = false
        self._laidOutLegendH = hadLegend and nil or 0
        self._laidOutRightAxis = hadRightAxis and nil or false
        self:_clearRender()
        if (hadLegend or hadRightAxis) and self.Layout then
            self:Layout(nil, nil, true)
        end
    end

    function chart:_axes(lo, hi, points, formatY, ticks, step, isMoney, isBar, rawSpanCount)
        self.empty:Hide()
        local pal = getPalette()
        local h = H()
        local useCompactAxis = isMoney and not isAxisExpandedCurrency(h and h.Theme)
        local yTicks = ticks or { lo, lo + (hi - lo) * 0.5, hi }
        local range = math.max(1e-6, hi - lo)
        for i = 1, 3 do
            self.yLabels[i]:Hide()
            self.xLabels[i]:Hide()
        end
        -- Draw dynamic crisp Y-axis horizontal gridlines and nicely rounded labels (TSM style)
        for i, tv in ipairs(yTicks) do
            local frac = math.max(0, math.min(1, (tv - lo) / range))
            local yPos = frac * self.plotHeight
            local gl = self._yAxisLines[i]
            if not gl then
                gl = self.plot:CreateTexture(nil, "BACKGROUND")
                self._yAxisLines[i] = gl
            end
            gl:ClearAllPoints()
            gl:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", 0, yPos)
            gl:SetSize(self.plotWidth, 1)
            gl:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], (pal.separator[4] or 0.4) * (i == 1 and 0.65 or 0.36))
            gl:Show()

            local yl = self._yAxisLabels[i]
            if not yl then
                yl = label(self.plot, "RIGHT", -8, yPos, "RIGHT", 10, "regular")
                self._yAxisLabels[i] = yl
            end
            yl:ClearAllPoints()
            local clampedY = math.max(5, math.min(self.plotHeight - 5, yPos))
            yl:SetPoint("RIGHT", self.plot, "BOTTOMLEFT", -8, clampedY)
            yl:SetWidth(self.axisWidth or 64)
            setColor(yl, pal.textSecondary)
            local txt = useCompactAxis and formatAxisMoney(tv, step, pal) or formatY(tv)
            yl:SetText(txt)
            yl:Show()
            if i == 1 then self.yLabels[1]:SetText(txt)
            elseif i == #yTicks then self.yLabels[3]:SetText(txt) end
        end
        if #yTicks >= 2 then
            local midVal = yTicks[math.ceil(#yTicks / 2)]
            self.yLabels[2]:SetText(useCompactAxis and formatAxisMoney(midVal, step, pal) or formatY(midVal))
        end

        -- Draw integer-stride X-axis date labels (10pt, final date never skipped, edge-clamped)
        local n = #(points or {})
        if n == 0 then return end
        local spanN = tonumber(rawSpanCount) or n
        local longSpan = spanN > 180
        local indices = Chart.ComputeXAxisIndices(n, self.plotWidth, 72)
        local halfLabelW = 34
        for i, idx in ipairs(indices) do
            local p = points[idx]
            local frac = isBar and ((idx - 0.5) / n) or (n > 1 and ((idx - 1) / (n - 1)) or 0.5)
            local xPos = frac * self.plotWidth
            local xl = self._xAxisLabels[i]
            if not xl then
                xl = label(self.plot, "TOP", xPos, -7, "CENTER", 10, "regular")
                self._xAxisLabels[i] = xl
            end
            xl:ClearAllPoints()
            xl:SetWidth(76)
            if xPos < halfLabelW then
                xl:SetJustifyH("LEFT")
                xl:SetPoint("TOPLEFT", self.plot, "BOTTOMLEFT", 0, -7)
            elseif xPos + halfLabelW > self.plotWidth then
                xl:SetJustifyH("RIGHT")
                xl:SetPoint("TOPRIGHT", self.plot, "BOTTOMRIGHT", 0, -7)
            else
                xl:SetJustifyH("CENTER")
                xl:SetPoint("TOP", self.plot, "BOTTOMLEFT", xPos, -7)
            end
            setColor(xl, pal.textSecondary)
            local lblText = formatAxisX(p and (p.label or p.day) or "", longSpan)
            xl:SetText(lblText)
            xl:Show()
            if i == 1 then self.xLabels[1]:SetText(lblText) end
            if i == #indices then self.xLabels[3]:SetText(lblText) end
        end
        local midP = points[math.ceil(n / 2)]
        self.xLabels[2]:SetText(formatAxisX(midP and (midP.label or midP.day) or "", longSpan))
    end

    function chart:_hit(i, x, hitWidth, tooltip, hoverMeta)
        local hit = self._hits[i]
        if not hit then
            hit = CreateFrame("Button", nil, self.plot)
            hit._hoverMetaBuf = {}
            hit._boundTooltip = function(tip)
                if self._renderHitTooltip then self:_renderHitTooltip(hit, tip) end
            end
            hit:SetScript("OnEnter", function(button)
                if self._dragStart and _G.IsMouseButtonDown and not _G.IsMouseButtonDown("LeftButton") then
                    self:_cancelDrag()
                end
                if button.hoverMeta then
                    self._activeHoverIdx = i
                    local hm = button.hoverMeta
                    self:_showHover(hm.x, hm.y, hm.label, hm.color, hm.barLeft, hm.barSlotW)
                    if self._dragStart then
                        self:_updateSelection(hm.x)
                        if GameTooltip and self._tooltipOwner == button then GameTooltip:Hide() end
                        return
                    end
                    if self._onHoverIndex and not self._syncHoverActive then self._onHoverIndex(i) end
                    if self._onHoverFraction and not self._syncHoverActive then
                        local frac = (type(hm.x) == "number")
                            and math.max(0, math.min(1, hm.x / math.max(1, self.plotWidth or 1)))
                            or ((i - 0.5) / math.max(1, self._hitCount or 1))
                        self._onHoverFraction(frac)
                    end
                end
                if self._dragStart or not GameTooltip then return end
                self._tooltipOwner = button
                GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
                if button.tooltip then button.tooltip(GameTooltip) end
                local h = H()
                if h and h.Theme and h.Theme.LiftTooltip then h.Theme.LiftTooltip(GameTooltip) end
                GameTooltip:Show()
            end)
            hit:SetScript("OnLeave", function()
                self._tooltipOwner = nil
                self:_hideHover()
                if self._dragStart and _G.IsMouseButtonDown and not _G.IsMouseButtonDown("LeftButton") then
                    self:_cancelDrag()
                end
                if GameTooltip then GameTooltip:Hide() end
            end)
            hit:SetScript("OnMouseDown", function(_, button) if not button or button == "LeftButton" then self:_beginRange() end end)
            hit:SetScript("OnMouseUp", function(_, button) if not button or button == "LeftButton" then self:_endRange() end end)
            self._hits[i] = hit
        end
        hit:ClearAllPoints()
        local clampedHitW = math.max(1, hitWidth)
        hit:SetPoint("BOTTOMLEFT", x, 0)
        hit:SetSize(clampedHitW, self.plotHeight)
        hit._hitLeft = x
        hit._hitRight = x + clampedHitW
        hit.tooltip = (type(tooltip) == "function") and tooltip or hit._boundTooltip
        hit.hoverMeta = hoverMeta
        hit:Show()
        return hit
    end

    if chart.HookScript then
        chart:HookScript("OnShow", function()
            if chart._dirtyThemeRedraw then
                chart._dirtyThemeRedraw = nil
                if chart._layoutLegend then chart:_layoutLegend() end
                if not chart._deferThemeRedraw then
                    local newAxisW = chart:_resolveAxisWidth()
                    if newAxisW ~= chart.axisWidth then
                        chart:Layout(chart.GetWidth and chart:GetWidth() or width, chart.GetHeight and chart:GetHeight() or height)
                    elseif chart._redraw then
                        chart._redraw()
                    end
                end
            end
        end)
        chart:HookScript("OnHide", function()
            chart:_cancelDrag()
            chart:_hideHover()
        end)
    end
    local h = H()
    if h and h.Theme and h.Theme.RegisterWidget then
        h.Theme.RegisterWidget(chart, function() chart:ApplyTheme() end)
    elseif h and h.Theme and h.Theme.OnModeChanged then
        h.Theme.OnModeChanged(function() chart:ApplyTheme() end)
    end
    if h and h.Theme and h.Theme.OnCurrencyChanged then
        h.Theme.OnCurrencyChanged(function()
            if chart._deferThemeRedraw or (chart.IsVisible and not chart:IsVisible()) then
                chart._dirtyThemeRedraw = true
                return
            end
            local newAxisW = chart:_resolveAxisWidth()
            if newAxisW ~= chart.axisWidth then
                chart:Layout(chart.GetWidth and chart:GetWidth() or width, chart.GetHeight and chart:GetHeight() or height)
            elseif chart._redraw and chart._isMoneyChart ~= false then
                chart._redraw()
            end
        end)
    end

    chart:SetTitle(opts.title)
    chart:Clear()
    chart:Layout(width, height)
    return chart
end

local SERIES_COLOR_KEYS = {
    blue = "accentBlue",
    green = "accentGreen",
    orange = "accentOrange",
    purple = "accentPurple",
    red = "accentRed",
}
local SERIES_COLOR_CYCLE = { "accentBlue", "accentGreen", "accentOrange", "accentPurple" }
local function resolveSeriesColor(series, sIdx, pal)
    local keyField = series.colorKey and SERIES_COLOR_KEYS[series.colorKey]
    if keyField and pal[keyField] then return pal[keyField] end
    if series.color then return series.color end
    return pal[SERIES_COLOR_CYCLE[((sIdx - 1) % #SERIES_COLOR_CYCLE) + 1]]
end

function Chart.CreateLineChart(parent, width, height, opts)
    opts = opts or {}
    local chart = base(parent, width, height, opts)
    chart._redraw = function()
        if chart._inputSeries then chart._redrawing = true; chart:SetData(chart._inputSeries, chart._inputOpts); chart._redrawing = nil end
    end

    function chart:SetData(seriesList, callOpts)
        local settings = callOpts or opts
        local formatY = settings.formatY or opts.formatY or money
        local isMoney = (settings.formatY == nil and opts.formatY == nil)
        self._isMoneyChart = isMoney
        self._axisWidthOverride = settings.axisWidth or opts.axisWidth
        local wantAxisW = self:_resolveAxisWidth()
        if self.axisWidth ~= wantAxisW then self:Layout(nil, nil, true) end
        if not self._redrawing then self._zoomRange = nil end
        self._inputSeries, self._inputOpts = seriesList or {}, callOpts
        self:_clearRender()
        local pal = getPalette()
        self._onHoverIndex = settings.onHoverIndex or opts.onHoverIndex
        self._onHoverFraction = settings.onHoverFraction or opts.onHoverFraction
        self._onZoomRange = settings.onZoomRange or opts.onZoomRange
        if settings.title then self:SetTitle(settings.title) end
        if self.empty then
            self.empty:SetText(settings.emptyText or opts.emptyText or self._defaultEmptyText or "No data for selected period")
        end

        -- Pass 1: detect base keys that collide across distinct sortKey/ts values (DST fall-back, sub-hour polls)
        local baseFirstSk, collidingBase = {}, {}
        for _, series in ipairs(seriesList or {}) do
            for i, point in ipairs(series.points or series.data or {}) do
                local bk = key(point, i)
                local sk = finiteNum(point.sortKey) or finiteNum(point.ts)
                if sk ~= nil then
                    local prev = baseFirstSk[bk]
                    if prev == nil then
                        baseFirstSk[bk] = sk
                    elseif prev ~= sk then
                        collidingBase[bk] = true
                    end
                end
            end
        end

        -- Pass 2: collect ordered categories preserving plain day keys when non-colliding
        local maps, categories, seen, pointKeys, catMeta = {}, {}, {}, {}, {}
        local catOrder, catSortKey = {}, {}
        local preserveOrder = (settings.preserveOrder == true) or (opts.preserveOrder == true)
        local hasSortKey = false
        local catsSortedByKey, prevCatSk = true, nil
        for _, series in ipairs(seriesList or {}) do
            for i, point in ipairs(series.points or series.data or {}) do
                local bk = key(point, i)
                local sk = finiteNum(point.sortKey) or finiteNum(point.ts)
                if sk ~= nil then hasSortKey = true end
                local pointKey = (collidingBase[bk] and sk ~= nil) and (tostring(bk) .. "@" .. tostring(sk)) or bk
                pointKeys[point] = pointKey
                if not seen[pointKey] then
                    seen[pointKey] = true
                    categories[#categories + 1] = pointKey
                    catOrder[pointKey] = #categories
                    catMeta[pointKey] = point
                    if sk ~= nil then
                        catSortKey[pointKey] = sk
                        if prevCatSk ~= nil and sk < prevCatSk then catsSortedByKey = false end
                        prevCatSk = sk
                    elseif prevCatSk ~= nil then
                        catsSortedByKey = false
                    end
                elseif sk ~= nil and catSortKey[pointKey] == nil then
                    catSortKey[pointKey] = sk
                    catsSortedByKey = false
                end
            end
        end
        if hasSortKey and not catsSortedByKey then
            table.sort(categories, function(a, b)
                local sa, sb = catSortKey[a], catSortKey[b]
                if sa ~= nil and sb ~= nil and sa ~= sb then return sa < sb end
                if sa ~= nil and sb == nil then return true end
                if sa == nil and sb ~= nil then return false end
                return (catOrder[a] or 0) < (catOrder[b] or 0)
            end)
        elseif not hasSortKey and not preserveOrder then
            table.sort(categories, function(a, b)
                if type(a) == type(b) then return a < b end
                return tostring(a) < tostring(b)
            end)
        end

        local categoryIndex = {}
        for i, category in ipairs(categories) do categoryIndex[category] = i end
        self._rawCategories, self._rawPointCount = categories, #categories
        local selectedFirst = self._zoomRange and self._zoomRange[1] or 1
        local selectedLast = self._zoomRange and self._zoomRange[2] or #categories
        local preserveColor = (settings.preserveColor == true) or (opts.preserveColor == true)

        -- Collect per-series finite runs within zoom range (sorting any unsorted series regardless of hasSortKey)
        local seriesRuns, seriesFlat, seriesBounds, seriesCount = {}, {}, {}, 0
        local activeSeriesCount = 0
        local firstFiniteForCat = {}
        for s, series in ipairs(seriesList or {}) do
            seriesCount = s
            local sourcePoints = series.points or series.data or {}
            local rawInRange = {}
            local ptsSorted, prevIdx = true, 0
            for i, source in ipairs(sourcePoints) do
                local pk = pointKeys[source] or key(source, i)
                local index = categoryIndex[pk]
                if index and index >= selectedFirst and index <= selectedLast then
                    rawInRange[#rawInRange + 1] = source
                    if index < prevIdx then ptsSorted = false end
                    prevIdx = index
                end
            end
            if #rawInRange > 1 and not ptsSorted then
                table.sort(rawInRange, function(a, b)
                    return (categoryIndex[pointKeys[a]] or 0) < (categoryIndex[pointKeys[b]] or 0)
                end)
            end
            local runs, curRun = {}, nil
            local sLo, sHi, validCount = nil, nil, 0
            maps[s] = {}
            for i = 1, #rawInRange do
                local p = rawInRange[i]
                local v = finiteValue(p)
                if v ~= nil then
                    if not curRun then
                        curRun = {}
                        runs[#runs + 1] = curRun
                    end
                    curRun[#curRun + 1] = p
                    validCount = validCount + 1
                    sLo = math.min(sLo or v, v)
                    sHi = math.max(sHi or v, v)
                    local pk = pointKeys[p] or key(p, i)
                    maps[s][pk] = p
                    if not firstFiniteForCat[pk] then firstFiniteForCat[pk] = p end
                else
                    curRun = nil
                end
            end
            if validCount > 0 then activeSeriesCount = activeSeriesCount + 1 end
            local sampledRuns, sampledFlat = sampleRuns(runs, 60)
            seriesRuns[s] = sampledRuns
            seriesFlat[s] = sampledFlat
            seriesBounds[s] = (validCount > 0) and { lo = sLo, hi = sHi } or nil
        end

        for s, series in ipairs(seriesList or {}) do
            local sampled = seriesFlat[s] or {}
            local resolvedColor = resolveSeriesColor(series, s, pal)
            if not preserveColor and (activeSeriesCount == 1 or settings.trendColor) and #sampled >= 2 then
                local firstV, lastV = value(sampled[1]), value(sampled[#sampled])
                resolvedColor = (lastV >= firstV) and pal.accentGreen or pal.accentRed
            end
            self._lastSeries[s] = {
                name = series.name,
                color = resolvedColor,
                colorKey = series.colorKey,
                points = sampled,
                data = sampled,
                runs = seriesRuns[s] or {},
            }
            self._pointCount = math.max(self._pointCount, #sampled)
        end

        self.resetZoom:SetShown(self._zoomRange ~= nil)
        if activeSeriesCount == 0 or #categories == 0 then
            if self._hasRightAxis then
                self._hasRightAxis = false
                self:Layout(nil, nil, true)
            end
            self:_setLegend(nil)
            return
        end

        -- Resolve dual-axis assignment and primary non-empty series
        local dualOpt = (settings.dualAxis == true) or (opts.dualAxis == true)
        local isRightSeries = {}
        local hasExplicitRight = false
        for s, series in ipairs(seriesList or {}) do
            if seriesBounds[s] and (series.yAxis == "right" or series.independentScale == true) then
                isRightSeries[s] = true
                hasExplicitRight = true
            end
        end
        if not hasExplicitRight and dualOpt and activeSeriesCount >= 2 then
            local activeSeen = 0
            for s = 1, seriesCount do
                if seriesBounds[s] then
                    activeSeen = activeSeen + 1
                    if activeSeen >= 2 then
                        isRightSeries[s] = true
                    end
                end
            end
        end
        local primarySeriesIdx, rightSeriesIdx = nil, nil
        for s = 1, seriesCount do
            if seriesBounds[s] then
                if isRightSeries[s] then
                    if not rightSeriesIdx then rightSeriesIdx = s end
                else
                    if not primarySeriesIdx then primarySeriesIdx = s end
                end
            end
        end
        if not primarySeriesIdx then
            -- All active series were marked right-axis; promote to left axis so left grid/axis stay valid
            isRightSeries = {}
            primarySeriesIdx = rightSeriesIdx
            rightSeriesIdx = nil
        end
        local wantRightAxis = (rightSeriesIdx ~= nil)
        if (self._hasRightAxis == true) ~= wantRightAxis then
            self._hasRightAxis = wantRightAxis
            self:Layout(nil, nil, true)
        end

        self:_setLegend(settings.legend or opts.legend)

        local positions, visibleCategories, visibleCatPoints, visTs, rawIdxByCat = {}, {}, {}, {}, {}
        for i, cat in ipairs(categories) do rawIdxByCat[cat] = i end
        local primaryMap = maps[primarySeriesIdx]
        for i = selectedFirst, selectedLast do
            local cat = categories[i]
            if cat ~= nil then
                local k = #visibleCategories + 1
                visibleCategories[k] = cat
                local catPt = (primaryMap and primaryMap[cat]) or firstFiniteForCat[cat] or catMeta[cat]
                visibleCatPoints[k] = catPt
                visTs[k] = catSortKey[cat] or (catPt and (finiteNum(catPt.ts) or finiteNum(catPt.sortKey))) or nil
            end
        end
        local visN = #visibleCategories
        if visN == 0 then
            self:_setLegend(nil)
            return
        end
        for i = 1, visN do
            positions[visibleCategories[i]] = (visN > 1) and ((i - 1) / (visN - 1) * self.plotWidth) or (self.plotWidth * 0.5)
        end

        -- Compute Y-bounds for left (and optional right) axis
        local lo, hi = nil, nil
        local rLoRaw, rHiRaw = nil, nil
        for s = 1, seriesCount do
            local sb = seriesBounds[s]
            if sb then
                if isRightSeries[s] then
                    rLoRaw = math.min(rLoRaw or sb.lo, sb.lo)
                    rHiRaw = math.max(rHiRaw or sb.hi, sb.hi)
                else
                    lo = math.min(lo or sb.lo, sb.lo)
                    hi = math.max(hi or sb.hi, sb.hi)
                end
            end
        end
        if type(settings.band) == "table" and type(settings.band.upper) == "table" and type(settings.band.lower) == "table" then
            for k = 1, visN do
                local srcIdx = selectedFirst + k - 1
                local uv = finiteNum(settings.band.upper[srcIdx])
                local lv = finiteNum(settings.band.lower[srcIdx])
                if uv then lo = math.min(lo or uv, uv); hi = math.max(hi or uv, uv) end
                if lv then lo = math.min(lo or lv, lv); hi = math.max(hi or lv, lv) end
            end
        end
        if type(settings.stepSeries) == "table" and type(settings.stepSeries.points) == "table" and not settings.stepSeries.independentScale then
            for k = 1, visN do
                local srcIdx = selectedFirst + k - 1
                local sv = finiteNum(settings.stepSeries.points[srcIdx])
                if sv then lo = math.min(lo or sv, sv); hi = math.max(hi or sv, sv) end
            end
        end

        -- Resolve visible zones before computeNiceYAxis so peak dots stay inside Y-bounds
        local resolvedZones = nil
        if type(settings.zones) == "table" and #settings.zones > 0 then
            resolvedZones = {}
            for _, z in ipairs(settings.zones) do
                if type(z) == "table" then
                    local zx = resolveZoneX(z, positions, visibleCategories, visTs, selectedFirst, selectedLast, categories, primaryMap, pointKeys)
                    local zTs = finiteNum(z.ts)
                    local pt = (z.key ~= nil and primaryMap and primaryMap[z.key]) or nil
                    if not pt and z.key ~= nil and zTs ~= nil and primaryMap then
                        pt = primaryMap[tostring(z.key) .. "@" .. tostring(zTs)]
                    end
                    local zv = finiteNum(z.value)
                    if zv == nil and pt then zv = finiteValue(pt) end
                    if zx ~= nil and zv ~= nil and zx >= -1e-3 and zx <= self.plotWidth + 1e-3 then
                        lo = math.min(lo or zv, zv)
                        hi = math.max(hi or zv, zv)
                        resolvedZones[#resolvedZones + 1] = {
                            zx = math.max(0, math.min(self.plotWidth, zx)),
                            zv = zv,
                            kind = z.kind or "default",
                            size = z.size or 7,
                            color = z.color,
                        }
                    end
                end
            end
        end

        local yLo, yHi, yTicks, yStep = computeNiceYAxis(lo, hi, self.plotHeight, isMoney, settings)
        lo, hi = yLo, yHi
        self:_axes(lo, hi, visibleCatPoints, formatY, yTicks, yStep, isMoney, false, visN)
        self:_drawRefLines(settings.refLines or opts.refLines, lo, hi, pal)

        local formatRightY = settings.formatRightY or opts.formatRightY or formatY
        local rLo, rHi, rRangeY = lo, hi, math.max(1e-6, hi - lo)
        if wantRightAxis and rLoRaw ~= nil and rHiRaw ~= nil then
            local rightIsMoney = (settings.formatRightY == nil and opts.formatRightY == nil) and isMoney or false
            local rTicks, rStep
            rLo, rHi, rTicks, rStep = computeNiceYAxis(rLoRaw, rHiRaw, self.plotHeight, rightIsMoney, settings.rightAxisOpts)
            rRangeY = math.max(1e-6, rHi - rLo)
            local h = H()
            local useCompactRight = rightIsMoney and not isAxisExpandedCurrency(h and h.Theme)
            local rightCol = (self._lastSeries[rightSeriesIdx] and self._lastSeries[rightSeriesIdx].color) or pal.accentGreen
            for i, tv in ipairs(rTicks) do
                local frac = math.max(0, math.min(1, (tv - rLo) / rRangeY))
                local yPos = math.max(5, math.min(self.plotHeight - 5, frac * self.plotHeight))
                local rl = self._rightYAxisLabels[i]
                if not rl then
                    rl = label(self.plot, "LEFT", 8, yPos, "LEFT", 10, "regular")
                    self._rightYAxisLabels[i] = rl
                end
                rl:ClearAllPoints()
                rl:SetPoint("LEFT", self.plot, "BOTTOMRIGHT", 8, yPos)
                rl:SetWidth(self.axisWidth or 64)
                rl._axisColor = rightCol
                setColor(rl, rightCol)
                rl:SetText(useCompactRight and formatAxisMoney(tv, rStep, pal) or formatRightY(tv))
                rl:Show()
            end
        end

        local lineIndex, dotIndex, areaIndex, bandIndex = 0, 0, 0, 0
        local glowAlpha = (pal.mode == "light") and 0.10 or 0.15
        local areaTopAlpha = (pal.mode == "light") and 0.18 or 0.28
        local rangeY = math.max(1e-6, hi - lo)
        local refVal = (settings.refValue ~= nil) and finiteNum(settings.refValue) or finiteNum(opts.refValue)
        local wantTwoTone = (settings.twoTone == true) or (opts.twoTone == true) or (refVal ~= nil)
            or (lo < 0 and hi > 0 and not preserveColor and activeSeriesCount == 1)
        local splitY = nil
        if wantTwoTone then
            local thresh = refVal or 0
            splitY = math.max(0, math.min(self.plotHeight, (thresh - lo) / rangeY * self.plotHeight))
        end
        local wantAreaFill = (settings.areaFill ~= false and opts.areaFill ~= false)
        local function drawLinePiece(x1, y1, x2, y2, cr, cg, cb, ca, thick)
            lineIndex = lineIndex + 1
            local glow = self._glowLines[lineIndex]
            if not glow then glow = self.plot:CreateLine(nil, "ARTWORK", nil, 0); self._glowLines[lineIndex] = glow end
            applySmoothLine(glow, thick and (thick * 2.1) or 5.8, cr, cg, cb, glowAlpha)
            glow:SetStartPoint("BOTTOMLEFT", self.plot, x1, y1)
            glow:SetEndPoint("BOTTOMLEFT", self.plot, x2, y2)
            glow:Show()

            local line = self._lines[lineIndex]
            if not line then line = self.plot:CreateLine(nil, "ARTWORK", nil, 1); self._lines[lineIndex] = line end
            applySmoothLine(line, thick or 2.5, cr, cg, cb, ca)
            line:SetStartPoint("BOTTOMLEFT", self.plot, x1, y1)
            line:SetEndPoint("BOTTOMLEFT", self.plot, x2, y2)
            line:Show()
        end

        -- Render confidence/usual-range band from visibleCategories (no `or arr[k]` fallback)
        if type(settings.band) == "table" and type(settings.band.upper) == "table" and type(settings.band.lower) == "table" and visN >= 2 then
            local bc = settings.band.color or pal.accentBlue
            local function emitBandStrip(x1, x2, bBot, bTop)
                if bTop < bBot then bBot, bTop = bTop, bBot end
                bandIndex = bandIndex + 1
                local bStrip = self._bandStrips[bandIndex]
                if not bStrip then
                    bStrip = self.plot:CreateTexture(nil, "BACKGROUND", nil, 0)
                    self._bandStrips[bandIndex] = bStrip
                end
                bStrip:ClearAllPoints()
                bStrip:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", math.min(x1, x2), math.max(0, bBot))
                bStrip:SetSize(math.max(1, math.abs(x2 - x1) + 0.6), math.max(1, bTop - bBot))
                bStrip:SetColorTexture(bc[1], bc[2], bc[3], bc[4] or 0.14)
                bStrip:Show()
            end
            if visN <= 60 then
                for k = 1, visN - 1 do
                    local srcA = selectedFirst + k - 1
                    local srcB = srcA + 1
                    local u1 = finiteNum(settings.band.upper[srcA])
                    local l1 = finiteNum(settings.band.lower[srcA])
                    local u2 = finiteNum(settings.band.upper[srcB])
                    local l2 = finiteNum(settings.band.lower[srcB])
                    if u1 and l1 and u2 and l2 then
                        local yLo1 = math.max(0, math.min(self.plotHeight, (l1 - lo) / rangeY * self.plotHeight))
                        local yHi1 = math.max(0, math.min(self.plotHeight, (u1 - lo) / rangeY * self.plotHeight))
                        local yLo2 = math.max(0, math.min(self.plotHeight, (l2 - lo) / rangeY * self.plotHeight))
                        local yHi2 = math.max(0, math.min(self.plotHeight, (u2 - lo) / rangeY * self.plotHeight))
                        local x1 = positions[visibleCategories[k]] or 0
                        local x2 = positions[visibleCategories[k + 1]] or 0
                        emitBandStrip(x1, x2, (yLo1 + yLo2) * 0.5, (yHi1 + yHi2) * 0.5)
                    end
                end
            else
                local numBandBuckets = 60
                for b = 1, numBandBuckets do
                    local k1 = 1 + math.floor((b - 1) * visN / numBandBuckets)
                    local k2 = math.max(k1, math.floor(b * visN / numBandBuckets))
                    local uSum, lSum, bCnt = 0, 0, 0
                    for k = k1, k2 do
                        local srcIdx = selectedFirst + k - 1
                        local uv = finiteNum(settings.band.upper[srcIdx])
                        local lv = finiteNum(settings.band.lower[srcIdx])
                        if uv and lv then
                            uSum = uSum + uv
                            lSum = lSum + lv
                            bCnt = bCnt + 1
                        end
                    end
                    if bCnt > 0 then
                        local bBot = math.max(0, math.min(self.plotHeight, ((lSum / bCnt) - lo) / rangeY * self.plotHeight))
                        local bTop = math.max(0, math.min(self.plotHeight, ((uSum / bCnt) - lo) / rangeY * self.plotHeight))
                        local x1 = positions[visibleCategories[k1]] or 0
                        local x2 = positions[visibleCategories[math.min(visN, k2 + 1)]] or self.plotWidth
                        emitBandStrip(x1, x2, bBot, bTop)
                    end
                end
            end
        end

        -- Render each series across its contiguous finite runs (clean gap breaks on nil/NaN)
        for sIdx, series in ipairs(self._lastSeries) do
            local runs = series.runs or {}
            local color = series.color or pal.accentBlue
            local r, g, b, a = color[1], color[2], color[3], color[4] or 1
            local sUseRight = (wantRightAxis and isRightSeries[sIdx] == true)
            local sLoAxis = sUseRight and rLo or lo
            local sRangeAxis = sUseRight and rRangeY or rangeY
            local screenPts = self._mcScreenPts
            if not screenPts then screenPts = {}; self._mcScreenPts = screenPts end
            local screenPool = self._mcScreenPool
            if not screenPool then screenPool = {}; self._mcScreenPool = screenPool end
            local useSplit = (splitY ~= nil) and (sIdx == primarySeriesIdx)
            local doArea = wantAreaFill and (sIdx == primarySeriesIdx)
            local posC = pal.accentGreen
            local negC = pal.accentRed
            local multiRun = (#runs > 1)
            for _, run in ipairs(runs) do
                local nPts = #run
                for i = 1, nPts do
                    local p = run[i]
                    local x = positions[pointKeys[p] or key(p, i)] or 0
                    local y = math.max(0, math.min(self.plotHeight, (value(p) - sLoAxis) / sRangeAxis * self.plotHeight))
                    local sp = screenPool[i]
                    if not sp then sp = { x = x, y = y }; screenPool[i] = sp else sp.x = x; sp.y = y end
                    screenPts[i] = sp
                    if not self.plot.CreateLine or nPts == 1 then
                        dotIndex = dotIndex + 1
                        local dot = texture(self.plot, self._dots, dotIndex)
                        dot:SetSize(6, 6); dot:SetPoint("BOTTOMLEFT", x - 3, y - 3)
                        dot:SetTexture(assetPath("circle_fill"))
                        dot:SetVertexColor(r, g, b, a)
                    end
                end
                for i = #screenPts, nPts + 1, -1 do screenPts[i] = nil end
                if self.plot.CreateLine and nPts >= 2 then
                    local steps = (nPts <= 24) and 4 or ((nPts > 36) and 2 or 3)
                    local mcOut = self._mcCurveOut
                    if not mcOut then mcOut = {}; self._mcCurveOut = mcOut end
                    local mcPool = self._mcCurvePool
                    if not mcPool then mcPool = {}; self._mcCurvePool = mcPool end
                    local curvePts = Chart.SubdivideMonotoneCubic(screenPts, steps, 0, self.plotHeight, mcOut, mcPool)
                    if doArea and #curvePts >= 2 then
                        local numCols
                        if multiRun then
                            local spanX = math.max(0, (curvePts[#curvePts].x or 0) - (curvePts[1].x or 0))
                            numCols = math.min(180, math.max(12, math.floor(spanX / 2)))
                        else
                            numCols = math.min(180, math.max(48, math.floor(self.plotWidth / 2)))
                        end
                        areaIndex = paintSmoothAreaFill(
                            self.plot, self._areaStrips, curvePts,
                            self.plotWidth, self.plotHeight,
                            useSplit and splitY or 0,
                            useSplit and posC or color,
                            useSplit and negC or color,
                            areaTopAlpha, useSplit, areaIndex, numCols
                        )
                    end
                    for k = 2, #curvePts do
                        local p0, p1 = curvePts[k - 1], curvePts[k]
                        if useSplit then
                            local pieces, ax1, ay1, ax2, ay2, above1, bx1, by1, bx2, by2, above2 =
                                Chart.SplitSegmentAtThreshold(p0.x, p0.y, p1.x, p1.y, splitY)
                            local c1 = above1 and posC or negC
                            drawLinePiece(ax1, ay1, ax2, ay2, c1[1], c1[2], c1[3], c1[4] or 1)
                            if pieces == 2 then
                                local c2 = above2 and posC or negC
                                drawLinePiece(bx1, by1, bx2, by2, c2[1], c2[2], c2[3], c2[4] or 1)
                            end
                        else
                            drawLinePiece(p0.x, p0.y, p1.x, p1.y, r, g, b, a)
                        end
                    end
                end
            end
        end

        -- Render stepSeries from visibleCategories with independent extrema sampling
        if type(settings.stepSeries) == "table" and type(settings.stepSeries.points) == "table" and self.plot.CreateLine then
            local sc = settings.stepSeries.color or pal.accentOrange
            local indep = (settings.stepSeries.independentScale == true)
            local sLo, sHi = nil, nil
            local rawStep = {}
            for k = 1, visN do
                local srcIdx = selectedFirst + k - 1
                local sv = finiteNum(settings.stepSeries.points[srcIdx])
                if sv ~= nil then
                    rawStep[#rawStep + 1] = { x = positions[visibleCategories[k]] or 0, v = sv }
                    if indep then
                        sLo = math.min(sLo or sv, sv)
                        sHi = math.max(sHi or sv, sv)
                    end
                end
            end
            local sampledStep = sampleStepItems(rawStep, 60)
            local stepPts = {}
            local sRange = indep and math.max(1e-6, (sHi or 1) - (sLo or 0)) or rangeY
            for k, item in ipairs(sampledStep) do
                local y
                if indep then
                    if (sHi or 0) <= (sLo or 0) then
                        y = self.plotHeight * 0.50
                    else
                        y = self.plotHeight * 0.14 + ((item.v - (sLo or 0)) / sRange) * (self.plotHeight * 0.72)
                    end
                else
                    y = math.max(0, math.min(self.plotHeight, (item.v - lo) / rangeY * self.plotHeight))
                end
                stepPts[k] = { x = item.x, y = y }
            end
            for k = 2, #stepPts do
                local p0, p1 = stepPts[k - 1], stepPts[k]
                drawLinePiece(p0.x, p0.y, p1.x, p0.y, sc[1], sc[2], sc[3], sc[4] or 0.85, 1.8)
                if math.abs(p1.y - p0.y) >= 0.5 then
                    drawLinePiece(p1.x, p0.y, p1.x, p1.y, sc[1], sc[2], sc[3], sc[4] or 0.85, 1.8)
                end
            end
        end

        -- Render pre-resolved zone markers (already included in lo, hi)
        if resolvedZones and #resolvedZones > 0 then
            local lastZoneX = {}
            for _, z in ipairs(resolvedZones) do
                local prevX = lastZoneX[z.kind]
                if prevX == nil or math.abs(z.zx - prevX) >= 6 then
                    lastZoneX[z.kind] = z.zx
                    local zy = math.max(0, math.min(self.plotHeight, (z.zv - lo) / rangeY * self.plotHeight))
                    local sz = z.size
                    local zc = z.color or pal.accentGreen
                    dotIndex = dotIndex + 1
                    local dot = texture(self.plot, self._dots, dotIndex)
                    dot:SetSize(sz, sz)
                    dot:SetPoint("BOTTOMLEFT", z.zx - sz * 0.5, zy - sz * 0.5)
                    dot:SetTexture(assetPath("circle_fill"))
                    dot:SetVertexColor(zc[1], zc[2], zc[3], zc[4] or 1)
                end
            end
        end

        -- Build _hit columns from visibleCategories (<= 60 pooled frames, linear X)
        local hitCategories = sampleHitCategories(visibleCategories, primaryMap, 60)
        self._hitCount = #hitCategories
        local tpal = tooltipPalette()
        self._tipSettings = settings
        self._tipMaps = maps
        self._tipFormatY = formatY
        self._tipFormatRightY = formatRightY
        self._tipRightSeries = wantRightAxis and isRightSeries or nil
        self._tipPal = tpal
        if not self._renderHitTooltip then
            self._renderHitTooltip = function(c, hitBtn, tip)
                local st = c._tipSettings
                local pk = hitBtn._tipKey
                local idx = hitBtn._tipIdx
                local pt = hitBtn._tipPoint
                if type(st and st.formatTooltip) == "function" then
                    st.formatTooltip(tip, pk, idx, c._tipMaps, c._lastSeries, pt)
                else
                    local tp = c._tipPal or tooltipPalette()
                    local fy = c._tipFormatY or money
                    local fry = c._tipFormatRightY or fy
                    local rMap = c._tipRightSeries
                    tip:AddLine(tostring((pt and (pt.day or pt.label)) or ""), tp.accentBlue[1], tp.accentBlue[2], tp.accentBlue[3])
                    for s, series in ipairs(c._lastSeries) do
                        local found = c._tipMaps and c._tipMaps[s] and c._tipMaps[s][pk]
                        if found then
                            local sc = series.color or tp.accentBlue
                            local sFmt = (rMap and rMap[s]) and fry or fy
                            tip:AddDoubleLine(tooltipSwatch(sc) .. (series.name or "Value"), sFmt(value(found)), sc[1], sc[2], sc[3], 1, 1, 1)
                        end
                    end
                end
            end
        end
        local primarySeries = self._lastSeries[primarySeriesIdx]
        local primaryColor = (primarySeries and primarySeries.color) or pal.accentOrange
        for i, catKey in ipairs(hitCategories) do
            local x = positions[catKey] or 0
            local left = (i == 1) and 0 or (((positions[hitCategories[i - 1]] or 0) + x) * 0.5)
            local right = (i == #hitCategories) and self.plotWidth or (((positions[hitCategories[i + 1]] or 0) + x) * 0.5)
            local hitPt = primaryMap and primaryMap[catKey] or nil
            local hitSeriesIdx = hitPt and primarySeriesIdx or nil
            if not hitPt then
                for s = 1, seriesCount do
                    local fp = maps[s] and maps[s][catKey]
                    if fp then
                        hitPt = fp
                        hitSeriesIdx = s
                        break
                    end
                end
            end
            local displayPt = hitPt or catMeta[catKey]
            local hitVal = hitPt and finiteValue(hitPt) or nil
            local py = nil
            local hitColor = primaryColor
            local hitFmt = formatY
            if hitVal ~= nil then
                local useR = (wantRightAxis and hitSeriesIdx and isRightSeries[hitSeriesIdx] == true)
                local hLo = useR and rLo or lo
                local hRange = useR and rRangeY or rangeY
                py = math.max(0, math.min(self.plotHeight, (hitVal - hLo) / hRange * self.plotHeight))
                if hitSeriesIdx and self._lastSeries[hitSeriesIdx] and self._lastSeries[hitSeriesIdx].color then
                    hitColor = self._lastSeries[hitSeriesIdx].color
                end
                if useR then hitFmt = formatRightY end
            end
            local rawLabel = displayPt and (displayPt.label or displayPt.day) or ""
            local dateLbl = formatAxisX(displayPt and (displayPt.day or displayPt.label) or "", false)
            local hoverLbl
            if hitVal ~= nil then
                hoverLbl = (dateLbl ~= "" and (dateLbl .. "  ") or "") .. hitFmt(hitVal)
            else
                hoverLbl = dateLbl
            end
            local hit = self:_hit(i, left, right - left, nil, nil)
            hit._tipKey = catKey
            hit._tipIdx = rawIdxByCat[catKey] or i
            hit._tipPoint = displayPt
            local hm = hit._hoverMetaBuf
            hm.x = x
            hm.y = py
            hm.label = hoverLbl
            hm.rawDate = tostring(rawLabel)
            hm.color = hitColor
            hm.barLeft = nil
            hm.barSlotW = nil
            hit.hoverMeta = hm
        end
        local legend = {}
        for _, series in ipairs(self._lastSeries) do legend[#legend + 1] = series.name or "Value" end
        if self._hasLegend and not settings.summary then
            self.summary:SetText("")
        else
            self.summary:SetText(settings.summary or table.concat(legend, " / "))
        end
        self._summaryColor = settings.summaryColor or opts.summaryColor
        if type(self._summaryColor) == "table" then
            setColor(self.summary, self._summaryColor)
        else
            setColor(self.summary, pal.textSecondary)
        end
    end
    return chart
end

function Chart.CreateBarChart(parent, width, height, opts)
    opts = opts or {}
    local chart = base(parent, width, height, opts)
    chart._redraw = function()
        if chart._inputBars then chart._redrawing = true; chart:SetData(chart._inputBars, chart._inputOpts); chart._redrawing = nil end
    end
    chart.baseline = chart.plot:CreateTexture(nil, "BORDER")
    chart.baseline:Hide()

    function chart:SetData(bars, callOpts)
        local settings = callOpts or opts
        local formatY = settings.formatY or opts.formatY or money
        local isMoney = (settings.formatY == nil and opts.formatY == nil)
        self._isMoneyChart = isMoney
        self._axisWidthOverride = settings.axisWidth or opts.axisWidth
        local wantAxisW = self:_resolveAxisWidth()
        if self.axisWidth ~= wantAxisW then self:Layout(nil, nil, true) end
        if not self._redrawing then self._zoomRange = nil end
        self._inputBars, self._inputOpts = bars or {}, callOpts
        self:_clearRender()
        local pal = getPalette()
        self._onHoverIndex = settings.onHoverIndex or opts.onHoverIndex
        self._onHoverFraction = settings.onHoverFraction or opts.onHoverFraction
        self._onZoomRange = settings.onZoomRange or opts.onZoomRange
        if settings.title then self:SetTitle(settings.title) end
        bars = bars or {}
        self._rawPointCount = #bars
        if #bars == 0 then
            self:_setLegend(nil)
            return
        end
        self:_setLegend(settings.legend or opts.legend)
        self.resetZoom:SetShown(self._zoomRange ~= nil)
        if self._zoomRange then
            local sliced = {}
            for i = math.max(1, self._zoomRange[1]), math.min(#bars, self._zoomRange[2]) do sliced[#sliced + 1] = bars[i] end
            bars = sliced
        end
        local rendered = bars
        local aggMode = settings.aggregate or opts.aggregate or "sum"
        if #bars > 45 then
            rendered = {}
            for bucket = 1, 45 do
                local first = 1 + math.floor((bucket - 1) * #bars / 45)
                local last = math.floor(bucket * #bars / 45)
                local count = math.max(1, last - first + 1)
                local total, sNewQ, sSold, sCanc, sExp, sMood, moodN = 0, 0, 0, 0, 0, 0, 0
                for i = first, last do
                    local b = bars[i]
                    total = total + value(b)
                    sNewQ = sNewQ + (tonumber(b.newQ) or 0)
                    sSold = sSold + (tonumber(b.sold) or 0)
                    sCanc = sCanc + (tonumber(b.canc) or 0)
                    sExp = sExp + (tonumber(b.exp) or 0)
                    if b.mood ~= nil then
                        sMood = sMood + (tonumber(b.mood) or 0)
                        moodN = moodN + 1
                    end
                end
                local avgMood = (moodN > 0) and (sMood / moodN) or nil
                local avgVal = total / count
                local bVal = (aggMode == "avg" and avgVal) or (aggMode == "mood" and (avgMood or avgVal)) or total
                local isPerHour = (aggMode == "avg" or aggMode == "mood")
                local midBar = bars[math.floor((first + last) * 0.5)]
                local firstDay = tostring(bars[first].day or bars[first].label or "")
                local lastDay = tostring(bars[last].day or bars[last].label or "")
                local bucketDay = (first == last or firstDay == lastDay) and firstDay or (firstDay .. " - " .. lastDay)
                local bucketObj = {
                    day = bucketDay,
                    label = bars[first].label or bars[first].day,
                    value = bVal,
                    newQ = isPerHour and (sNewQ / count) or sNewQ,
                    sold = isPerHour and (sSold / count) or sSold,
                    canc = isPerHour and (sCanc / count) or sCanc,
                    exp = isPerHour and (sExp / count) or sExp,
                    mood = avgMood,
                    barColor = midBar and midBar.barColor or nil,
                    count = count,
                    first = bars[first],
                    last = bars[last],
                }
                if type(settings.resolveBarColor) == "function" then
                    bucketObj.barColor = settings.resolveBarColor(bucketObj, pal)
                end
                rendered[bucket] = bucketObj
            end
        end
        self._lastBars, self._barCount = rendered, #rendered
        self._hitCount = #rendered
        local lo, hi, total = 0, 0, 0
        for _, p in ipairs(rendered) do lo = math.min(lo, value(p)); hi = math.max(hi, value(p)); total = total + value(p) end
        if lo == hi then hi = lo + (isMoney and 10000 or 1) end
        local yLo, yHi, yTicks, yStep = computeNiceYAxis(lo, hi, self.plotHeight, isMoney, settings)
        lo, hi = math.min(0, yLo), math.max(0, yHi)
        self:_axes(lo, hi, rendered, formatY, yTicks, yStep, isMoney, true, #bars)
        self:_drawRefLines(settings.refLines or opts.refLines, lo, hi, pal)
        local tpal = tooltipPalette()
        local zero = -lo / (hi - lo) * self.plotHeight
        local hasNeg = lo < 0
        self.baseline:ClearAllPoints(); self.baseline:SetPoint("BOTTOMLEFT", 0, zero)
        self.baseline:SetSize(self.plotWidth, 1)
        self.baseline:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], hasNeg and 0.80 or math.min(0.65, (pal.separator[4] or 0.4) * 0.90))
        self.baseline:Show()
        local step = self.plotWidth / #rendered
        local barW = math.min(36, math.max(2, step * 0.68))
        local isLight = (pal.mode == "light")
        local posTip = isLight and pal.accentGreen or { 0.110, 0.855, 0.463, 0.96 }
        local posBase = isLight and { pal.accentGreen[1], pal.accentGreen[2], pal.accentGreen[3], 0.55 } or { 0.063, 0.520, 0.285, 0.78 }
        local negTip = isLight and pal.accentRed or { 0.961, 0.298, 0.278, 0.96 }
        local negBase = isLight and { pal.accentRed[1], pal.accentRed[2], pal.accentRed[3], 0.55 } or { 0.620, 0.165, 0.155, 0.78 }
        local posCol = isLight and { pal.accentGreen[1], pal.accentGreen[2], pal.accentGreen[3], 0.92 } or { pal.accentGreen[1], 0.80, pal.accentGreen[3], 0.92 }
        local negCol = isLight and { pal.accentRed[1], pal.accentRed[2], pal.accentRed[3], 0.92 } or { 0.88, pal.accentRed[2], pal.accentRed[3], 0.92 }
        local zeroCol = { pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 0.55 }
        local barBaseC = { 0, 0, 0, 0.9 }
        local function formatSignedVal(v)
            return isMoney and money(v, true) or formatY(v)
        end
        self._tipSettings = settings
        self._tipPal = tpal
        self._tipFormatSignedVal = formatSignedVal
        if not self._renderHitTooltip then
            self._renderHitTooltip = function(c, hitBtn, tip)
                local st = c._tipSettings
                local pt = hitBtn._tipPoint
                local idx = hitBtn._tipIdx
                if type(st and st.formatTooltip) == "function" then
                    st.formatTooltip(tip, pt, idx)
                else
                    local tp = c._tipPal or tooltipPalette()
                    local dl = hitBtn._tipDateLbl or ""
                    local vc = hitBtn._tipColor or tp.accentBlue
                    local fmt = c._tipFormatSignedVal or money
                    tip:AddLine(dl ~= "" and dl or tostring((pt and (pt.day or pt.label)) or ""), tp.accentBlue[1], tp.accentBlue[2], tp.accentBlue[3])
                    tip:AddDoubleLine(tooltipSwatch(vc) .. ((st and st.valueLabel) or "Realized Profit"), fmt(value(pt)), vc[1], vc[2], vc[3], 1, 1, 1)
                end
            end
        end
        for i, p in ipairs(rendered) do
            local v, point = value(p), p
            local y = (v - lo) / (hi - lo) * self.plotHeight
            local totalBarH = v == 0 and 1 or math.max(2, math.abs(y - zero))
            local slotLeft = (i - 1) * step
            local barX = slotLeft + (step - barW) * 0.5
            local barY = math.min(zero, y)
            local compatColor = v > 0 and posCol or (v < 0 and negCol or zeroCol)
            local barColor = type(point.barColor) == "table" and point.barColor
                or (type(settings.resolveBarColor) == "function" and settings.resolveBarColor(point, pal) or nil)
            local visualColor = barColor or (v > 0 and posTip or (v < 0 and negTip or pal.textMuted))
            local bar = texture(self.plot, self._bars, i)
            if barColor then
                barBaseC[1], barBaseC[2], barBaseC[3], barBaseC[4] = barColor[1] * 0.62, barColor[2] * 0.62, barColor[3] * 0.62, (barColor[4] or 0.9) * 0.85
                if v >= 0 then
                    applyVerticalGradient(bar, barBaseC, barColor, barColor)
                else
                    applyVerticalGradient(bar, barColor, barBaseC, barColor)
                end
            elseif v > 0 then
                applyVerticalGradient(bar, posBase, posTip, compatColor)
            elseif v < 0 then
                applyVerticalGradient(bar, negTip, negBase, compatColor)
            else
                bar:SetColorTexture(unpack(compatColor))
                if bar.SetVertexColor then bar:SetVertexColor(1, 1, 1, 1) end
            end
            bar:SetSize(barW, totalBarH)
            bar:SetPoint("BOTTOMLEFT", barX, barY)
            local barCenterX = slotLeft + step * 0.5
            local dateLbl = formatAxisX(point.day or point.label or "", false)
            local hit = self:_hit(i, slotLeft, step, nil, nil)
            hit._tipIdx = i
            hit._tipPoint = point
            hit._tipDateLbl = dateLbl
            hit._tipColor = visualColor
            local hm = hit._hoverMetaBuf
            hm.x = barCenterX
            hm.y = y
            hm.label = (dateLbl ~= "" and (dateLbl .. "  ") or "") .. formatSignedVal(v)
            hm.rawDate = tostring(point.day or point.label or "")
            hm.color = visualColor
            hm.barLeft = slotLeft
            hm.barSlotW = step
            hit.hoverMeta = hm
        end
        if total > 0 then
            self._summaryPositive = true
        elseif total < 0 then
            self._summaryPositive = false
        else
            self._summaryPositive = nil
        end
        self._summaryColor = settings.summaryColor or opts.summaryColor
        self.summary:SetText(settings.summary or formatSignedVal(total))
        if type(self._summaryColor) == "table" then
            setColor(self.summary, self._summaryColor)
        elseif self._summaryPositive == true then
            setColor(self.summary, pal.accentGreen)
        elseif self._summaryPositive == false then
            setColor(self.summary, pal.accentRed)
        else
            setColor(self.summary, pal.textSecondary)
        end
    end
    return chart
end

---------------------------------------------------------------------------------------------------
-- Concept B & Concept C Time-of-Day Heatmap Widgets
-- Pure SetColorTexture pooled quads (zero per-cell CreateFrame, zero new .tga/.blp assets).
---------------------------------------------------------------------------------------------------

local DOW_LABELS = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
local HOUR_TICKS = { 0, 3, 6, 9, 12, 15, 18, 21 }
local HOUR_TICKS_12 = { 0, 4, 8, 12, 16, 20 }
local QTY_AXIS_OPTS = { minTickStep = 1 }

local function clamp01(v)
    if v ~= v or v < 0 then return 0 end
    if v > 1 then return 1 end
    return v
end

local function lerpRGBA(c1, c2, t)
    if t ~= t or t < 0 then t = 0 elseif t > 1 then t = 1 end
    local a1 = c1[4] or 1
    local a2 = c2[4] or 1
    return c1[1] + (c2[1] - c1[1]) * t,
        c1[2] + (c2[2] - c1[2]) * t,
        c1[3] + (c2[3] - c1[3]) * t,
        a1 + (a2 - a1) * t
end

function Chart.IsoDowFromWday(wday)
    local w = tonumber(wday) or 2
    return ((w + 5) % 7) + 1 -- ISO 1=Mon..5=Fri, 6=Sat, 7=Sun
end

local function nowIsoDowAndHour(nowOverride, heatmap)
    local isUtc = false
    local offsetMin = nil
    if type(heatmap) == "table" then
        if type(heatmap.tzOffsetMin) == "number" then
            isUtc = true
            offsetMin = heatmap.tzOffsetMin
        elseif type(heatmap.tz) == "string" then
            local low = heatmap.tz:lower()
            if low == "utc" or low == "gmt" then
                isUtc = true
                offsetMin = 0
            end
        end
    end
    local fn = _G.date or (os and os.date)
    if isUtc then
        local effTs = nowOverride
        if effTs == nil then
            effTs = (type(_G.time) == "function" and _G.time()) or (os and os.time and os.time()) or nil
        end
        if type(effTs) == "number" then
            local shifted = effTs + ((offsetMin or 0) * 60)
            local t = fn and fn("!*t", shifted) or nil
            if type(t) == "table" and tonumber(t.wday) and tonumber(t.hour) then
                local dow = Chart.IsoDowFromWday(tonumber(t.wday))
                local hour = tonumber(t.hour)
                if hour < 0 then hour = 0 elseif hour > 23 then hour = 23 end
                return dow, hour, (offsetMin == 0)
            end
            local day = math.floor(shifted / 86400)
            return ((day + 3) % 7) + 1, math.floor((shifted % 86400) / 3600), (offsetMin == 0)
        end
        local t = fn and fn("!*t") or nil
        if type(t) == "table" and tonumber(t.wday) and tonumber(t.hour) then
            local dow = Chart.IsoDowFromWday(tonumber(t.wday))
            local hour = tonumber(t.hour)
            if hour < 0 then hour = 0 elseif hour > 23 then hour = 23 end
            return dow, hour, (offsetMin == 0)
        end
    end
    local t
    if fn then
        if nowOverride ~= nil then
            t = fn("*t", nowOverride)
        else
            t = fn("*t")
        end
    end
    local wday = (type(t) == "table" and tonumber(t.wday)) or 2
    local dow = Chart.IsoDowFromWday(wday)
    local hour = (type(t) == "table" and tonumber(t.hour)) or 12
    if hour < 0 then hour = 0 elseif hour > 23 then hour = 23 end
    return dow, hour, false
end

local function fullPalette(palOverride)
    return (getPalette(palOverride))
end

local function palHex(key, pal, fbHex)
    local h = H()
    local theme = h and h.Theme
    if theme and theme.PalHex then
        return theme.PalHex(key, fbHex, pal)
    end
    local hex = (pal and pal[key]) or fbHex or "ffffff"
    return "|cff" .. tostring(hex)
end

local function formatMoneyPartsText(copper, signed, pal)
    local p = pal or fullPalette()
    if type(copper) ~= "number" or copper ~= copper or copper == math.huge or copper == -math.huge then
        return palHex("hexMuted", p, "98989d") .. "—|r"
    end
    local h = H()
    local theme = h and h.Theme
    if theme and theme.FormatMoneyParts then
        local parts = theme.FormatMoneyParts(copper, signed == true, true, nil, "overview_portfolio")
        if type(parts) == "table" and parts.text then
            return parts.text
        elseif type(parts) == "string" then
            return parts
        end
    end
    return money(copper, signed == true)
end

local function formatCompactQty(qty)
    if type(qty) ~= "number" or qty ~= qty or qty == math.huge or qty == -math.huge then return "—" end
    if qty >= 10000 then
        return string.format("%.0fk", qty / 1000)
    elseif qty >= 1000 then
        return string.format("%.1fk", qty / 1000)
    end
    return tostring(math.floor(qty + 0.5))
end

local function formatSignedPct(pct)
    if type(pct) ~= "number" or pct ~= pct or pct == math.huge or pct == -math.huge then return "—" end
    if math.abs(pct) < 0.05 then return "0.0%" end
    return string.format("%+.1f%%", pct)
end

local function formatLiveUnitsPosts(units, posts, isStacked)
    local uNum = tonumber(units)
    local uTxt = formatCompactQty(uNum) .. " qty"
    local pNum = tonumber(posts)
    if pNum and (isStacked or (uNum and math.floor(pNum + 0.5) ~= math.floor(uNum + 0.5))) then
        return uTxt .. " (" .. formatCompactQty(pNum) .. " posts)"
    end
    return uTxt
end

local function formatLiveAge(ts, nowOverride)
    local t = tonumber(ts)
    if not t or t <= 0 then return nil end
    local nowTs = tonumber(nowOverride) or (type(_G.time) == "function" and _G.time()) or (os and os.time and os.time()) or 0
    if nowTs <= 0 then return nil end
    local age = math.max(0, nowTs - t)
    if age < 60 then return "just now"
    elseif age < 3600 then return string.format("%dm ago", math.floor(age / 60))
    elseif age < 86400 then return string.format("%dh ago", math.floor(age / 3600))
    end
    return string.format("%dd ago", math.floor(age / 86400))
end

local function epochHourToClockHour(epochHour, hm)
    local hNum = tonumber(epochHour)
    if not hNum then return nil end
    local isUtc = false
    local offsetMin = nil
    if type(hm) == "table" then
        if type(hm.tzOffsetMin) == "number" then
            isUtc = true
            offsetMin = hm.tzOffsetMin
        elseif type(hm.tz) == "string" then
            local low = hm.tz:lower()
            if low == "utc" or low == "gmt" then
                isUtc = true
                offsetMin = 0
            end
        end
    end
    local ts = hNum * 3600
    if isUtc then
        local shifted = ts + ((offsetMin or 0) * 60)
        return math.floor((shifted % 86400) / 3600)
    end
    local fn = _G.date or (os and os.date)
    if type(fn) == "function" then
        local t = fn("*t", ts)
        if type(t) == "table" and tonumber(t.hour) then
            local hr = tonumber(t.hour)
            if hr >= 0 and hr <= 23 then return hr end
        end
    end
    return math.floor((ts % 86400) / 3600)
end

local function epochHourToIsoDowAndHour(epochHour, hm, refEpochHour, refDow, refHour)
    local hNum = tonumber(epochHour)
    if not hNum then return nil, nil end
    local isUtc = false
    local offsetMin = nil
    if type(hm) == "table" then
        if type(hm.tzOffsetMin) == "number" then
            isUtc = true
            offsetMin = hm.tzOffsetMin
        elseif type(hm.tz) == "string" then
            local low = hm.tz:lower()
            if low == "utc" or low == "gmt" then
                isUtc = true
                offsetMin = 0
            end
        end
    end
    local ts = hNum * 3600
    if isUtc then
        local shifted = ts + ((offsetMin or 0) * 60)
        local clockHour = math.floor((shifted % 86400) / 3600)
        local epochDay = math.floor(shifted / 86400)
        local isoDow = ((epochDay + 3) % 7) + 1
        return isoDow, clockHour
    end
    local fn = _G.date or (os and os.date)
    if type(fn) == "function" then
        local t1 = fn("*t", ts)
        local t0 = fn("*t", ts - 3600)
        if type(t1) == "table" and tonumber(t1.wday) and tonumber(t1.hour) then
            local isVarying = (type(t0) ~= "table") or (t1.hour ~= t0.hour) or (t1.wday ~= t0.wday)
            if isVarying then
                local hr = tonumber(t1.hour)
                if hr >= 0 and hr <= 23 then
                    return Chart.IsoDowFromWday(tonumber(t1.wday)), hr
                end
            end
        end
    end
    if type(refEpochHour) == "number" and type(refDow) == "number" and type(refHour) == "number" then
        local deltaH = hNum - refEpochHour
        local totalH = (refDow - 1) * 24 + refHour + deltaH
        local norm = totalH % 168
        return math.floor(norm / 24) + 1, norm % 24
    end
    local epochDay = math.floor(ts / 86400)
    return ((epochDay + 3) % 7) + 1, math.floor((ts % 86400) / 3600)
end

local function heatmapBadgeStyle(variant, pal)
    local isLight = (pal.mode == "light")
    if isLight and variant == "positive" then
        return { 0.000, 0.478, 0.169, 0.12 }, { 0.000, 0.478, 0.169, 1.0 }
    elseif isLight and (variant == "hot" or variant == "warning") then
        return { 0.878, 0.420, 0.000, 0.12 }, { 0.620, 0.294, 0.000, 1.0 }
    elseif isLight and variant == "danger" then
        return { 0.839, 0.141, 0.161, 0.12 }, { 0.722, 0.078, 0.102, 1.0 }
    elseif isLight and variant == "blue" then
        return { 0.000, 0.451, 0.902, 0.12 }, { 0.000, 0.384, 0.800, 1.0 }
    elseif variant == "positive" then
        return { pal.accentGreen[1], pal.accentGreen[2], pal.accentGreen[3], 0.18 }, pal.accentGreen
    elseif variant == "hot" or variant == "warning" then
        return { pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.18 }, pal.accentOrange
    elseif variant == "danger" then
        return { pal.accentRed[1], pal.accentRed[2], pal.accentRed[3], 0.18 }, pal.accentRed
    elseif variant == "blue" then
        return { pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3], 0.18 }, pal.textBlue
    end
    if isLight then
        return { 0.463, 0.463, 0.502, 0.13 }, pal.textSecondary
    end
    return { 0.463, 0.463, 0.502, 0.26 }, pal.text
end

local function createBadge(parent, height, fontSize)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetHeight(height or 20)
    local h = H()
    local theme = h and h.Theme
    local surface, bgTex
    if theme and theme.NineApple then
        surface = theme.NineApple(frame, "pill", { 1, 1, 1, 0.14 }, false, { noSpecular = true })
    else
        bgTex = frame:CreateTexture(nil, "BACKGROUND")
        bgTex:SetAllPoints(frame)
        bgTex:SetColorTexture(0.3, 0.3, 0.34, 0.4)
    end
    local text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", frame, "CENTER", 0, 0)
    text:SetWordWrap(false)
    applyFont(text, fontSize or 10, "semibold")

    local b = { frame = frame, surface = surface, bgTex = bgTex, text = text, variant = "neutral" }
    function b:Set(variant, txt, pal, padX, minW)
        self.variant = variant or "neutral"
        if txt ~= nil then self.text:SetText(tostring(txt)) end
        local p = fullPalette(pal)
        local fill, ink = heatmapBadgeStyle(self.variant, p)
        if self.surface and self.surface.SetFill then
            self.surface:SetFill(fill[1], fill[2], fill[3], fill[4] or 0.16)
        elseif self.bgTex then
            self.bgTex:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 0.16)
        end
        setColor(self.text, ink)
        local sw = (self.text.GetStringWidth and self.text:GetStringWidth()) or (#(self.text:GetText() or "") * 6)
        self.frame:SetWidth(math.max(minW or 26, math.ceil(sw) + (padX or 14)))
    end
    return b
end

local DARK_HEAT_STOPS = {
    deepBlue    = { 0.080, 0.360, 0.780, 0.94 }, -- <= -15%
    deepBlueExt = { 0.080 * 0.82, 0.360 * 0.85, 0.780 + 0.08, 0.98 },
    cyanTeal    = { 0.100, 0.560, 0.680, 0.90 }, -- -15 .. -5%
    slate       = { 0.260, 0.280, 0.330, 0.86 }, -- -5 .. +5%
    amber       = { 0.780, 0.560, 0.140, 0.90 }, -- +5 .. +15%
    orange      = { 0.920, 0.440, 0.120, 0.94 }, -- +15 .. +30%
    coralRed    = { 0.940, 0.260, 0.240, 0.96 }, -- > +30%
    coralRedExt = { 0.940 + 0.04, 0.260 * 0.82, 0.240 * 0.82, 0.98 },
}

local LIGHT_HEAT_STOPS = {
    deepBlue    = { 0.120, 0.440, 0.880, 0.90 }, -- <= -15%
    deepBlueExt = { 0.120 * 0.82, 0.440 * 0.85, 0.880 + 0.08, 0.98 },
    cyanTeal    = { 0.140, 0.620, 0.720, 0.84 }, -- -15 .. -5%
    slate       = { 0.810, 0.830, 0.870, 0.90 }, -- -5 .. +5%
    amber       = { 0.900, 0.660, 0.180, 0.88 }, -- +5 .. +15%
    orange      = { 0.920, 0.480, 0.140, 0.92 }, -- +15 .. +30%
    coralRed    = { 0.880, 0.220, 0.220, 0.94 }, -- > +30%
    coralRedExt = { 0.880 + 0.04, 0.220 * 0.82, 0.220 * 0.82, 0.98 },
}

local FALLBACK_HEAT_ALT_BG = { 0.12, 0.12, 0.14, 1.0 }
local skinNeutralCache = setmetatable({}, { __mode = "k" })

function Chart.HeatmapCellColor(pctVsAvg, metricMode, pal, isWeekend, supplyRatio)
    local p = (type(pal) == "table" and pal._isFull) and pal or fullPalette(pal)
    local isLight = (p.mode == "light")
    local mode = (metricMode == "avg" or metricMode == "supply") and metricMode
        or ((type(metricMode) == "string") and metricMode:lower() or "avg")

    local effectivePct
    if mode == "supply" then
        if type(supplyRatio) == "number" and supplyRatio == supplyRatio then
            -- Low supply = warm sell opportunity (+%), high supply = cool abundant (-%)
            effectivePct = (1.0 - supplyRatio) * 35.0
        elseif type(pctVsAvg) == "number" and pctVsAvg == pctVsAvg then
            effectivePct = -pctVsAvg
        else
            effectivePct = nil
        end
    else
        if type(pctVsAvg) == "number" and pctVsAvg == pctVsAvg then
            effectivePct = pctVsAvg
        else
            effectivePct = nil
        end
    end

    if effectivePct == nil then
        if isLight then
            if isWeekend then
                return 0.885, 0.892, 0.922, 0.90
            end
            return 0.915, 0.918, 0.935, 0.85
        end
        local alt = p.cardAltBg or FALLBACK_HEAT_ALT_BG
        local a1, a2, a3 = alt[1] or 0.12, alt[2] or 0.12, alt[3] or 0.14
        local r = a1 + (0.10 - a1) * 0.55
        local g = a2 + (0.11 - a2) * 0.55
        local b = a3 + (0.14 - a3) * 0.55
        if isWeekend then
            r, g, b = r + 0.02, g + 0.02, b + 0.05
            if r < 0 then r = 0 elseif r > 1 then r = 1 end
            if g < 0 then g = 0 elseif g > 1 then g = 1 end
            if b < 0 then b = 0 elseif b > 1 then b = 1 end
        end
        return r, g, b, 0.62
    end

    local stops = isLight and LIGHT_HEAT_STOPS or DARK_HEAT_STOPS
    local neutral = stops.slate
    if not isLight and p.skin and p.skin ~= "standard" and p.cardAltBg then
        local alt = p.cardAltBg
        local cached = skinNeutralCache[alt]
        local a1, a2, a3 = alt[1] or 0.2, alt[2] or 0.2, alt[3] or 0.25
        if not cached or cached._a1 ~= a1 or cached._a2 ~= a2 or cached._a3 ~= a3 then
            local sl = stops.slate
            cached = {
                sl[1] + (a1 - sl[1]) * 0.35,
                sl[2] + (a2 - sl[2]) * 0.35,
                sl[3] + (a3 - sl[3]) * 0.35,
                sl[4],
                _a1 = a1, _a2 = a2, _a3 = a3,
            }
            skinNeutralCache[alt] = cached
        end
        neutral = cached
    end

    local r, g, b, a
    if effectivePct <= -15 then
        r, g, b, a = lerpRGBA(stops.deepBlue, stops.deepBlueExt, (-15 - effectivePct) / 15)
    elseif effectivePct <= -5 then
        r, g, b, a = lerpRGBA(stops.deepBlue, stops.cyanTeal, (effectivePct + 15) / 10)
    elseif effectivePct <= 0 then
        r, g, b, a = lerpRGBA(stops.cyanTeal, neutral, (effectivePct + 5) / 5)
    elseif effectivePct <= 5 then
        r, g, b, a = lerpRGBA(neutral, stops.amber, effectivePct / 5)
    elseif effectivePct <= 15 then
        r, g, b, a = lerpRGBA(stops.amber, stops.orange, (effectivePct - 5) / 10)
    elseif effectivePct <= 30 then
        r, g, b, a = lerpRGBA(stops.orange, stops.coralRed, (effectivePct - 15) / 15)
    else
        r, g, b, a = lerpRGBA(stops.coralRed, stops.coralRedExt, (effectivePct - 30) / 20)
    end

    if isWeekend then
        if isLight then
            r, g, b, a = r * 0.96, g * 0.97, b + 0.03, a + 0.03
        else
            r, g, b, a = r + 0.02, g + 0.02, b + 0.04, a + 0.02
        end
    end
    if r < 0 then r = 0 elseif r > 1 then r = 1 end
    if g < 0 then g = 0 elseif g > 1 then g = 1 end
    if b < 0 then b = 0 elseif b > 1 then b = 1 end
    if a < 0 then a = 0 elseif a > 1 then a = 1 end
    return r, g, b, a
end

local function resolveQuickLookTzSpec(ql)
    if type(ql) == "table" then
        if type(ql.tzOffsetMin) == "number" or type(ql.tz) == "string" then
            return ql
        end
        local h = H()
        local pricing = h and h.Pricing
        if pricing and type(pricing.GetSnapshotMeta) == "function" then
            local meta = pricing.GetSnapshotMeta(ql.economy)
            if type(meta) == "table" and (type(meta.tzOffsetMin) == "number" or type(meta.tz) == "string") then
                return meta
            end
        end
    end
    return nil
end

local function formatQuickLookStamp(ts, isHourly, tzSpec)
    local fn = _G.date or (os and os.date)
    local useUtc = false
    local offsetMin = nil
    if type(tzSpec) == "table" then
        if type(tzSpec.tzOffsetMin) == "number" then
            useUtc = true
            offsetMin = tzSpec.tzOffsetMin
        elseif type(tzSpec.tz) == "string" then
            local low = tzSpec.tz:lower()
            if low == "utc" or low == "gmt" then
                useUtc = true
                offsetMin = 0
            end
        end
    end
    if type(fn) == "function" then
        if useUtc then
            local shifted = ts + ((offsetMin or 0) * 60)
            if isHourly then
                return fn("!%Y-%m-%d %H:00", shifted), fn("!%H:00", shifted)
            end
            local d = fn("!%Y-%m-%d", shifted)
            return d, d
        end
        if isHourly then
            return fn("%Y-%m-%d %H:00", ts), fn("%H:00", ts)
        end
        local d = fn("%Y-%m-%d", ts)
        return d, d
    end
    if isHourly then
        local hr = math.floor((ts % 86400) / 3600)
        local s = string.format("%02d:00", hr)
        return s, s
    end
    local s = tostring(ts)
    return s, s
end

local function scaleQuickLookVal(v, div)
    if div == nil or div <= 1 then return v end
    local q = v / div
    if q >= 0 then
        return math.floor(q + 0.5)
    end
    return -math.floor((-q) + 0.5)
end

local function buildFallbackSeries(fallbackQuickLook)
    if type(fallbackQuickLook) ~= "table" then return nil end
    local tzSpec = resolveQuickLookTzSpec(fallbackQuickLook)
    local kind = type(fallbackQuickLook.kind) == "string" and fallbackQuickLook.kind:lower() or "recipe"
    local made = finiteNum(fallbackQuickLook.made) or 1
    if made <= 1 then made = 1 end
    local recipeDiv = (kind == "recipe" and made > 1) and made or 1

    local function extractSeries(entry, seriesName, colorKey, valueDiv, role, basis)
        if type(entry) ~= "table" then return nil end
        local pts = {}
        if type(entry.points) == "table" and #entry.points > 0 then
            for i, p in ipairs(entry.points) do
                if type(p) == "table" then
                    local v = finiteNum(p.value)
                    if v ~= nil then
                        pts[#pts + 1] = {
                            day = p.day or p.label or ("T" .. i),
                            label = p.label or p.day,
                            value = scaleQuickLookVal(v, valueDiv),
                            sortKey = finiteNum(p.sortKey) or finiteNum(p.ts),
                        }
                    end
                end
            end
        elseif type(entry.values) == "table" then
            local maxIdx = #entry.values
            for k in pairs(entry.values) do
                if type(k) == "number" and k > maxIdx then maxIdx = k end
            end
            local startDay = finiteNum(fallbackQuickLook.startDay)
            local startSlot = finiteNum(fallbackQuickLook.startSlot)
            local isHourly = (entry.unit == "h")
                or (fallbackQuickLook.window == "24h")
                or (fallbackQuickLook.window == nil and startDay == nil and startSlot == nil and maxIdx == 24)
            for i = 1, maxIdx do
                local v = finiteNum(entry.values[i])
                if v ~= nil then
                    local dayKey, lbl, sk
                    if isHourly and startSlot then
                        local ts = (startSlot + i - 1) * 3600
                        dayKey, lbl = formatQuickLookStamp(ts, true, tzSpec)
                        sk = ts
                    elseif isHourly then
                        dayKey = string.format("%02d:00", (i - 1) % 24)
                        lbl = dayKey
                        sk = i
                    elseif startDay then
                        local ts = (startDay + i - 1) * 86400
                        dayKey, lbl = formatQuickLookStamp(ts, false, tzSpec)
                        sk = ts
                    elseif maxIdx <= 7 then
                        dayKey = DOW_LABELS[i] or ("D" .. i)
                        lbl = dayKey
                        sk = i
                    else
                        dayKey = "D" .. i
                        lbl = dayKey
                        sk = i
                    end
                    pts[#pts + 1] = {
                        day = dayKey,
                        label = lbl,
                        value = scaleQuickLookVal(v, valueDiv),
                        sortKey = sk,
                    }
                end
            end
        end
        if #pts == 0 then return nil end
        return { name = seriesName, colorKey = colorKey, role = role, basis = basis, points = pts }
    end

    local outName, costName, netName, basis = "Sell Price", "Craft Cost", "Net Profit", "per_unit"
    if kind == "item" then
        outName, costName, netName, basis = "Market Price", "Craft Cost", "Net Value", "per_unit"
    elseif kind == "writ" then
        outName, costName, netName, basis = "Net Cost", "Turn-In Cost", "Net Cost", "turn_in"
    elseif kind == "crate" then
        outName, costName, netName, basis = "Net Cost", "Bundle Cost", "Net Cost", "turn_in"
    elseif kind == "forged" then
        outName, costName, netName, basis = "Net Cost", "Favor Cost", "Net Cost", "turn_in"
    end

    local out = {}
    local sOut = extractSeries(fallbackQuickLook.output, outName, "blue", 1, "output", basis)
    local sCost = extractSeries(fallbackQuickLook.cost, costName, "orange", recipeDiv, "cost", basis)
    local skipDupNet = (fallbackQuickLook.net ~= nil and fallbackQuickLook.net == fallbackQuickLook.output)
    local sNet = (not skipDupNet) and extractSeries(fallbackQuickLook.net, netName, "green", recipeDiv, "net", basis) or nil
    if sOut then out[#out + 1] = sOut end
    if sCost then out[#out + 1] = sCost end
    if sNet then out[#out + 1] = sNet end
    if #out == 0 then return nil end
    return out
end
Chart.BuildQuickLookSeries = buildFallbackSeries

local function mergeTwoHourCell(c0, c1, overallAvg)
    if not c0 and not c1 then return nil end
    if c0 and not c1 then return c0 end
    if c1 and not c0 then return c1 end
    local w0 = (c0.samples and c0.samples > 0) and c0.samples or 1
    local w1 = (c1.samples and c1.samples > 0) and c1.samples or 1
    local pSum, pW = 0, 0
    if c0.avgPrice and c0.avgPrice > 0 then pSum = pSum + c0.avgPrice * w0; pW = pW + w0 end
    if c1.avgPrice and c1.avgPrice > 0 then pSum = pSum + c1.avgPrice * w1; pW = pW + w1 end
    local avgP = (pW > 0) and math.floor(pSum / pW + 0.5) or nil
    local m0 = (c0.minPrice and c0.minPrice > 0 and c0.minPrice) or (c0.avgPrice and c0.avgPrice > 0 and c0.avgPrice) or nil
    local m1 = (c1.minPrice and c1.minPrice > 0 and c1.minPrice) or (c1.avgPrice and c1.avgPrice > 0 and c1.avgPrice) or nil
    local minP = (m0 and m1) and math.min(m0, m1) or (m0 or m1 or nil)
    local qSum, qW = 0, 0
    if c0.avgQty ~= nil then qSum = qSum + c0.avgQty * w0; qW = qW + w0 end
    if c1.avgQty ~= nil then qSum = qSum + c1.avgQty * w1; qW = qW + w1 end
    local avgQ = (qW > 0) and math.floor(qSum / qW + 0.5) or nil
    local a0 = (c0.avgAuctions ~= nil) and c0.avgAuctions or c0.avgQty
    local a1 = (c1.avgAuctions ~= nil) and c1.avgAuctions or c1.avgQty
    local aSum, aW = 0, 0
    if a0 ~= nil then aSum = aSum + a0 * w0; aW = aW + w0 end
    if a1 ~= nil then aSum = aSum + a1 * w1; aW = aW + w1 end
    local avgA = (aW > 0) and math.floor(aSum / aW + 0.5) or nil
    local samples = (c0.samples or 0) + (c1.samples or 0)
    local pct = (avgP and overallAvg and overallAvg > 0) and (math.floor((((avgP - overallAvg) / overallAvg) * 100) * 10 + 0.5) / 10) or nil
    return {
        avgPrice = avgP,
        minPrice = minP,
        avgQty = avgQ,
        avgAuctions = avgA,
        samples = samples,
        pctVsAvg = pct,
        isLast24 = (c0.isLast24 == true or c1.isLast24 == true) or nil,
        is24hFallback = (c0.is24hFallback == true or c1.is24hFallback == true) or nil,
    }
end

local function makeBorderRing(parent, layer, sub)
    return {
        top = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 2),
        bottom = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 2),
        left = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 2),
        right = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 2),
    }
end

local function setRingRect(ring, anchor, x, yFromTop, w, h, thick, r, g, b, a)
    thick = thick or 2
    ring.top:ClearAllPoints()
    ring.top:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, -yFromTop)
    ring.top:SetSize(math.max(1, w), thick)
    ring.top:SetColorTexture(r, g, b, a)
    ring.top:Show()

    ring.bottom:ClearAllPoints()
    ring.bottom:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, -(yFromTop + h - thick))
    ring.bottom:SetSize(math.max(1, w), thick)
    ring.bottom:SetColorTexture(r, g, b, a)
    ring.bottom:Show()

    ring.left:ClearAllPoints()
    ring.left:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, -yFromTop)
    ring.left:SetSize(thick, math.max(1, h))
    ring.left:SetColorTexture(r, g, b, a)
    ring.left:Show()

    ring.right:ClearAllPoints()
    ring.right:SetPoint("TOPLEFT", anchor, "TOPLEFT", x + w - thick, -yFromTop)
    ring.right:SetSize(thick, math.max(1, h))
    ring.right:SetColorTexture(r, g, b, a)
    ring.right:Show()
end

local function hideRing(ring)
    if not ring then return end
    ring.top:Hide()
    ring.bottom:Hide()
    ring.left:Hide()
    ring.right:Hide()
end

function Chart.CreateHeatmapTimingDrawer(parent, width, height, opts)
    opts = opts or {}
    local compact = (opts.compact == true)
    local showCurve = (opts.showCurve ~= false)
    local initW = math.max(280, tonumber(width) or (compact and 480 or 860))
    local initH = math.max(180, tonumber(height) or (compact and 240 or 415))

    local pal = fullPalette()
    local drawer = CreateFrame("Frame", nil, parent)
    drawer:SetSize(initW, initH)
    drawer._studioAccent = opts.studioAccent or "gold"
    applySurface(drawer, pal, opts.borderKey or "border", drawer._studioAccent)

    drawer._compact = compact
    drawer._showCurve = showCurve
    drawer._deferThemeRedraw = (opts.deferThemeRedraw == true)
    drawer._metric = "avg"
    drawer._resolution = "24h"
    drawer._window = "30d"
    drawer._onDeepAnalysis = opts.onDeepAnalysis
    drawer._onClose = opts.onClose
    drawer._nowOverride = opts.nowOverride
    drawer._itemID = nil
    drawer._heatmap = nil
    drawer._fallbackQuickLook = nil
    drawer._econOverride = nil
    drawer._hoverDow = nil
    drawer._hoverHour = nil
    drawer._curveHoverHour = nil

    -- 1. Action Verdict Banner (38px)
    drawer.banner = CreateFrame("Frame", nil, drawer)
    drawer.banner:SetHeight(38)
    drawer.bannerBg = drawer.banner:CreateTexture(nil, "BACKGROUND")
    drawer.bannerBg:SetAllPoints(drawer.banner)

    drawer.verdictPill = createBadge(drawer.banner, 22, 10)
    drawer.verdictPill.frame:SetPoint("LEFT", drawer.banner, "LEFT", 8, 0)

    drawer.stabilityPill = createBadge(drawer.banner, 20, 10)
    drawer.stabilityPill.frame:SetPoint("RIGHT", drawer.banner, "RIGHT", -8, 0)

    drawer.freshnessText = drawer.banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.freshnessText:SetJustifyH("RIGHT")
    drawer.freshnessText:SetWordWrap(false)
    applyFont(drawer.freshnessText, 10, "regular")
    drawer.freshnessText:SetPoint("RIGHT", drawer.stabilityPill.frame, "LEFT", -8, 0)

    drawer.verdictHeadline = drawer.banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.verdictHeadline:SetJustifyH("LEFT")
    drawer.verdictHeadline:SetWordWrap(false)
    applyFont(drawer.verdictHeadline, compact and 10 or 11, "semibold")
    drawer.verdictHeadline:SetPoint("LEFT", drawer.verdictPill.frame, "RIGHT", 8, 0)
    drawer.verdictHeadline:SetPoint("RIGHT", drawer.freshnessText, "LEFT", -8, 0)

    -- 2. Controls Row (28px)
    drawer.controls = CreateFrame("Frame", nil, drawer)
    drawer.controls:SetHeight(28)

    local function makeSegmentedGroup(ctrlParent, defs, onPick)
        local track = CreateFrame("Frame", nil, ctrlParent)
        track:SetHeight(24)
        local trackBg = track:CreateTexture(nil, "BACKGROUND")
        trackBg:SetAllPoints(track)
        local btns = {}
        local ordered = {}
        local xOff = 2
        for _, def in ipairs(defs) do
            local btn = CreateFrame("Button", nil, track)
            local bw = def.width or 48
            btn:SetSize(bw, 20)
            btn:SetPoint("LEFT", track, "LEFT", xOff, 0)
            btn:EnableMouse(true)
            btn:RegisterForClicks("LeftButtonUp")
            btn._key = def.key
            btn._activeBg = btn:CreateTexture(nil, "BACKGROUND")
            btn._activeBg:SetAllPoints(btn)
            btn._activeBg:Hide()
            btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
            btn.text:SetWordWrap(false)
            applyFont(btn.text, 10, "semibold")
            btn.text:SetText(def.label)
            btn:SetScript("OnClick", function() onPick(def.key) end)
            btns[def.key] = btn
            ordered[#ordered + 1] = btn
            xOff = xOff + bw + 2
        end
        track:SetWidth(xOff)
        return track, trackBg, btns, ordered
    end

    drawer.metricTrack, drawer.metricTrackBg, drawer.metricBtns, drawer._metricOrdered = makeSegmentedGroup(
        drawer.controls,
        compact and {
            { key = "avg", label = "Avg Price", width = 60 },
            { key = "min", label = "Min Price", width = 56 },
            { key = "supply", label = "Quantity", width = 54 },
        } or {
            { key = "avg", label = "Average Price", width = 86 },
            { key = "min", label = "Min Price", width = 64 },
            { key = "supply", label = "Quantity", width = 60 },
        },
        function(mode) drawer:SetMetric(mode) end
    )
    drawer.metricTrack:SetPoint("LEFT", drawer.controls, "LEFT", 0, 0)

    drawer.resTrack, drawer.resTrackBg, drawer.resBtns, drawer._resOrdered = makeSegmentedGroup(
        drawer.controls,
        compact and {
            { key = "24h", label = "24h", width = 30 },
            { key = "12x2h", label = "12x2h", width = 42 },
        } or {
            { key = "24h", label = "24h", width = 36 },
            { key = "12x2h", label = "12x2h", width = 48 },
        },
        function(res) drawer:SetResolution(res) end
    )
    drawer.resTrack:SetPoint("LEFT", drawer.metricTrack, "RIGHT", compact and 4 or 8, 0)

    drawer.windowTrack, drawer.windowTrackBg, drawer.windowBtns, drawer._windowOrdered = makeSegmentedGroup(
        drawer.controls,
        compact and {
            { key = "30d", label = "30d Avg", width = 50 },
            { key = "last", label = "Last 24h", width = 52 },
        } or {
            { key = "30d", label = "30 Day Avg", width = 72 },
            { key = "last", label = "Last 24h", width = 60 },
        },
        function(win) drawer:SetWindow(win) end
    )
    drawer.windowTrack:SetPoint("LEFT", drawer.resTrack, "RIGHT", compact and 4 or 8, 0)

    -- Optional compact Close + Deep Analysis > buttons on the right
    if opts.onClose then
        local closeBtn = CreateFrame("Button", nil, drawer.controls)
        closeBtn:SetSize(22, 22)
        closeBtn:SetPoint("RIGHT", drawer.controls, "RIGHT", 0, 0)
        closeBtn:EnableMouse(true)
        closeBtn:RegisterForClicks("LeftButtonUp")
        closeBtn._bg = closeBtn:CreateTexture(nil, "BACKGROUND")
        closeBtn._bg:SetAllPoints(closeBtn)
        closeBtn._icon = closeBtn:CreateTexture(nil, "ARTWORK")
        closeBtn._icon:SetSize(10, 10)
        closeBtn._icon:SetPoint("CENTER", closeBtn, "CENTER", 0, 0)
        closeBtn._icon:SetTexture(assetPath("icon_close"))
        closeBtn:SetScript("OnClick", function()
            if drawer._onClose then drawer._onClose() end
        end)
        drawer.closeBtn = closeBtn
    end

    if opts.onDeepAnalysis then
        local daBtn = CreateFrame("Button", nil, drawer.controls)
        daBtn:SetSize(112, 22)
        if drawer.closeBtn then
            daBtn:SetPoint("RIGHT", drawer.closeBtn, "LEFT", -6, 0)
        else
            daBtn:SetPoint("RIGHT", drawer.controls, "RIGHT", 0, 0)
        end
        daBtn:EnableMouse(true)
        daBtn:RegisterForClicks("LeftButtonUp")
        daBtn._bg = daBtn:CreateTexture(nil, "BACKGROUND")
        daBtn._bg:SetAllPoints(daBtn)
        daBtn.text = daBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        daBtn.text:SetPoint("CENTER", daBtn, "CENTER", 0, 0)
        daBtn.text:SetWordWrap(false)
        applyFont(daBtn.text, 10, "semibold")
        daBtn.text:SetText("Deep Analysis >")
        daBtn:SetScript("OnClick", function()
            if drawer._onDeepAnalysis then drawer._onDeepAnalysis(drawer._itemID) end
        end)
        drawer.deepAnalysisBtn = daBtn
    end

    -- Compact thermal legend
    drawer.legend = CreateFrame("Frame", nil, drawer.controls)
    drawer.legend:SetHeight(20)
    drawer.legend:SetWidth(134)
    if drawer.deepAnalysisBtn then
        drawer.legend:SetPoint("RIGHT", drawer.deepAnalysisBtn, "LEFT", -10, 0)
    elseif drawer.closeBtn then
        drawer.legend:SetPoint("RIGHT", drawer.closeBtn, "LEFT", -10, 0)
    else
        drawer.legend:SetPoint("RIGHT", drawer.controls, "RIGHT", 0, 0)
    end
    drawer.legendLow = drawer.legend:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.legendLow:SetPoint("LEFT", drawer.legend, "LEFT", 0, 0)
    drawer.legendLow:SetWordWrap(false)
    applyFont(drawer.legendLow, 10, "regular")
    drawer.legendLow:SetText("Low")

    drawer.legendSwatches = {}
    for i = 1, 6 do
        local sw = drawer.legend:CreateTexture(nil, "ARTWORK")
        sw:SetSize(11, 8)
        sw:SetPoint("LEFT", drawer.legend, "LEFT", 32 + (i - 1) * 12, 0)
        drawer.legendSwatches[i] = sw
    end

    drawer.legendHigh = drawer.legend:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.legendHigh:SetPoint("LEFT", drawer.legend, "LEFT", 106, 0)
    drawer.legendHigh:SetWordWrap(false)
    applyFont(drawer.legendHigh, 10, "regular")
    drawer.legendHigh:SetText("High")

    -- 2b. Pooled Live Listed vs 30d Avg Supply Strip (shown when not compact)
    drawer.liveStrip = CreateFrame("Frame", nil, drawer)
    drawer.liveStrip:SetHeight(22)
    drawer.liveStripBg = drawer.liveStrip:CreateTexture(nil, "BACKGROUND")
    drawer.liveStripBg:SetAllPoints(drawer.liveStrip)
    drawer.liveBadge = createBadge(drawer.liveStrip, 18, 9)
    drawer.liveBadge.frame:SetPoint("LEFT", drawer.liveStrip, "LEFT", 6, 0)
    drawer.liveMetaText = drawer.liveStrip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.liveMetaText:SetJustifyH("RIGHT")
    drawer.liveMetaText:SetWordWrap(false)
    applyFont(drawer.liveMetaText, 10, "regular")
    drawer.liveMetaText:SetPoint("RIGHT", drawer.liveStrip, "RIGHT", -6, 0)
    drawer.liveSupplyText = drawer.liveStrip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.liveSupplyText:SetJustifyH("LEFT")
    drawer.liveSupplyText:SetWordWrap(false)
    applyFont(drawer.liveSupplyText, 10, "semibold")
    drawer.liveSupplyText:SetPoint("LEFT", drawer.liveBadge.frame, "RIGHT", 8, 0)
    drawer.liveSupplyText:SetPoint("RIGHT", drawer.liveMetaText, "LEFT", -8, 0)
    drawer.liveStrip:Hide()

    -- 3. 7x24 Day x Hour Matrix
    drawer.matrixFrame = CreateFrame("Frame", nil, drawer)
    drawer.weekendBgs = {}
    for dow = 6, 7 do
        local wbg = drawer.matrixFrame:CreateTexture(nil, "BACKGROUND", nil, -1)
        drawer.weekendBgs[dow] = wbg
    end

    drawer.dayLabels = {}
    drawer.dayAvgLabels = {}
    for dow = 1, 7 do
        local dl = drawer.matrixFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        dl:SetJustifyH("RIGHT")
        dl:SetWordWrap(false)
        applyFont(dl, compact and 10 or 11, (dow >= 6) and "semibold" or "regular")
        dl:SetText(DOW_LABELS[dow])
        drawer.dayLabels[dow] = dl

        local avgLbl = drawer.matrixFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        avgLbl:SetJustifyH("RIGHT")
        avgLbl:SetWordWrap(false)
        applyFont(avgLbl, compact and 10 or 11, "regular")
        drawer.dayAvgLabels[dow] = avgLbl
    end

    drawer.dayAvgHeader = drawer.matrixFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.dayAvgHeader:SetJustifyH("RIGHT")
    drawer.dayAvgHeader:SetWordWrap(false)
    applyFont(drawer.dayAvgHeader, 10, "semibold")
    drawer.dayAvgHeader:SetText("Day Avg")

    drawer.gridArea = CreateFrame("Frame", nil, drawer.matrixFrame)
    drawer.hourHeaders = {}
    drawer._hourHeaderPool = {}
    for idx, hTick in ipairs(HOUR_TICKS) do
        local hl = drawer.matrixFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hl:SetJustifyH("CENTER")
        hl:SetWordWrap(false)
        applyFont(hl, 10, "regular")
        hl:SetText(string.format("%02d", hTick))
        drawer._hourHeaderPool[idx] = hl
        drawer.hourHeaders[hTick] = hl
    end

    drawer.nowHourPill = createBadge(drawer.matrixFrame, 16, 9)

    -- 168 pooled Texture quads (ZERO per-cell CreateFrame)
    drawer.cells = {}
    for dow = 1, 7 do
        drawer.cells[dow] = {}
        for hour = 0, 23 do
            local quad = drawer.gridArea:CreateTexture(nil, "ARTWORK", nil, 0)
            drawer.cells[dow][hour] = quad
        end
    end

    -- Hover column highlight + pooled cell-bound hover anchor/ring + 4-edge Now ring
    drawer.colHighlight = drawer.gridArea:CreateTexture(nil, "ARTWORK", nil, 2)
    drawer.colHighlight:Hide()
    drawer._colHighlightEase = attachAlphaEase(drawer.colHighlight, 0.085, 0.25, 1.0)

    drawer._hoverCellAnchor = CreateFrame("Frame", nil, drawer.gridArea)
    drawer._hoverCellAnchor:SetSize(8, 8)
    drawer._hoverCellAnchor:Hide()
    drawer._hoverRingEase = attachAlphaEase(drawer._hoverCellAnchor, 0.085, 0.25, 1.0)

    drawer.hoverRing = makeBorderRing(drawer._hoverCellAnchor, "OVERLAY", 1)
    hideRing(drawer.hoverRing)
    drawer.nowRing = makeBorderRing(drawer.gridArea, "OVERLAY", 3)
    hideRing(drawer.nowRing)

    -- Single mouse hit overlay covering the entire 7x24 grid
    drawer.hitOverlay = CreateFrame("Frame", nil, drawer.gridArea)
    drawer.hitOverlay:SetAllPoints(drawer.gridArea)
    drawer.hitOverlay:EnableMouse(true)

    local function cellFromCursor()
        if not _G.GetCursorPosition or not drawer.gridArea.GetLeft or not drawer.gridArea.GetTop then
            return nil, nil
        end
        local cx, cy = _G.GetCursorPosition()
        if type(cx) ~= "number" or type(cy) ~= "number" then return nil, nil end
        local scale = (drawer.gridArea.GetEffectiveScale and drawer.gridArea:GetEffectiveScale()) or 1
        if not scale or scale == 0 then scale = 1 end
        local left = drawer.gridArea:GetLeft()
        local top = drawer.gridArea:GetTop()
        local gw = drawer._gridW or (drawer.gridArea.GetWidth and drawer.gridArea:GetWidth()) or 0
        local gh = drawer._gridH or (drawer.gridArea.GetHeight and drawer.gridArea:GetHeight()) or 0
        if type(left) ~= "number" or type(top) ~= "number" or gw <= 0 or gh <= 0 then return nil, nil end
        local rx = (cx / scale) - left
        local ry = top - (cy / scale)
        if rx < 0 or rx > gw or ry < 0 or ry > gh then return nil, nil end
        local hour = math.max(0, math.min(23, math.floor((rx / gw) * 24)))
        if drawer._resolution == "12x2h" then
            hour = math.floor(hour / 2) * 2
        end
        local dow = math.max(1, math.min(7, math.floor((ry / gh) * 7) + 1))
        return dow, hour
    end

    -- Event/frame-safe zero-idle hover tracking via native WoW AnimationGroup OnLoop:
    -- zero C_Timer.After polling, zero OnUpdate scripts, zero idle CPU outside OnEnter..OnLeave.
    local function syncMatrixCursor()
        if not drawer.hitOverlay._hovering or not drawer:IsShown() then
            if drawer._hoverTrackerAG and drawer._hoverTrackerAG.Stop then
                drawer._hoverTrackerAG:Stop()
            end
            return
        end
        local dow, hour = cellFromCursor()
        if dow and hour ~= nil then
            if dow ~= drawer._hoverDow or hour ~= drawer._hoverHour then
                drawer:SimulateHover(dow, hour)
            end
        elseif drawer._hoverDow ~= nil or drawer._hoverHour ~= nil then
            drawer:SimulateHover(nil, nil)
        end
    end

    if drawer.hitOverlay.CreateAnimationGroup then
        local ag = drawer.hitOverlay:CreateAnimationGroup()
        local tickAnim = ag:CreateAnimation("Animation")
        if tickAnim and tickAnim.SetDuration then
            tickAnim:SetOrder(1)
            tickAnim:SetDuration(0.04)
        end
        if ag.SetLooping then ag:SetLooping("REPEAT") end
        if ag.SetScript then
            ag:SetScript("OnLoop", syncMatrixCursor)
        end
        drawer._hoverTrackerAG = ag
    end

    drawer.hitOverlay:SetScript("OnEnter", function(self)
        self._hovering = true
        syncMatrixCursor()
        if drawer._hoverTrackerAG and drawer._hoverTrackerAG.Play then
            drawer._hoverTrackerAG:Play()
        end
    end)
    drawer.hitOverlay:SetScript("OnMouseDown", function()
        syncMatrixCursor()
    end)
    drawer.hitOverlay:SetScript("OnMouseUp", function()
        syncMatrixCursor()
    end)
    drawer.hitOverlay:SetScript("OnLeave", function(self)
        self._hovering = false
        if drawer._hoverTrackerAG and drawer._hoverTrackerAG.Stop then
            drawer._hoverTrackerAG:Stop()
        end
        drawer:SimulateHover(nil, nil)
    end)
    drawer.hitOverlay:SetScript("OnHide", function(self)
        self._hovering = false
        if drawer._hoverTrackerAG and drawer._hoverTrackerAG.Stop then
            drawer._hoverTrackerAG:Stop()
        end
        if drawer._hoverDow ~= nil or drawer._hoverHour ~= nil then
            drawer:SimulateHover(nil, nil)
        end
    end)

    -- 4. Column-Aligned 24-Hour Average Curve (124px, when showCurve ~= false)
    drawer.curveFrame = CreateFrame("Frame", nil, drawer)
    drawer.curveTitle = drawer.curveFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.curveTitle:SetJustifyH("LEFT")
    drawer.curveTitle:SetWordWrap(false)
    applyFont(drawer.curveTitle, 10, "semibold")
    drawer.curveTitle:SetText("24h Average Curve")

    drawer.curveHoverReadout = drawer.curveFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.curveHoverReadout:SetJustifyH("RIGHT")
    drawer.curveHoverReadout:SetWordWrap(false)
    applyFont(drawer.curveHoverReadout, 10, "semibold")
    drawer.curveHoverReadout:Hide()

    drawer.curvePlot = CreateFrame("Frame", nil, drawer.curveFrame)
    drawer.curvePlotBg = drawer.curvePlot:CreateTexture(nil, "BACKGROUND", nil, -2)
    drawer.curvePlotBg:SetAllPoints(drawer.curvePlot)

    drawer.curveYGrids = {}
    drawer.curveYLabels = {}
    drawer._curveRightYLabels = {}
    drawer.curveGlowLines = {}
    drawer.curveLines = {}
    drawer._curveSubGlowLines = {}
    drawer._curveSubLines = {}
    drawer._curveAreaStrips = {}
    drawer._curveBars = {}
    drawer.curveDots = {}

    for i = 1, 3 do
        local rl = drawer.curveFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rl:SetJustifyH("LEFT")
        rl:SetWordWrap(false)
        applyFont(rl, 10, "regular")
        rl:Hide()
        drawer._curveRightYLabels[i] = rl
    end

    for i = 1, 23 do
        if drawer.curvePlot.CreateLine then
            local glow = drawer.curvePlot:CreateLine(nil, "ARTWORK", nil, 0)
            glow:Hide()
            drawer.curveGlowLines[i] = glow
            local line = drawer.curvePlot:CreateLine(nil, "ARTWORK", nil, 1)
            line:Hide()
            drawer.curveLines[i] = line
        end
    end

    for hIdx = 0, 23 do
        local bar = drawer.curvePlot:CreateTexture(nil, "BORDER", nil, 1)
        bar:Hide()
        drawer._curveBars[hIdx] = bar

        local dot = drawer.curvePlot:CreateTexture(nil, "ARTWORK", nil, 2)
        dot:SetSize(5, 5)
        dot:SetTexture(assetPath("circle_fill"))
        dot:Hide()
        drawer.curveDots[hIdx] = dot
    end

    -- Single mouse hit overlay across entire curvePlot (keeps total drawer frame count well under 50)
    drawer.curveHitOverlay = CreateFrame("Frame", nil, drawer.curvePlot)
    drawer.curveHitOverlay:SetAllPoints(drawer.curvePlot)
    drawer.curveHitOverlay:EnableMouse(true)

    local function curveHourFromCursor()
        if not _G.GetCursorPosition or not drawer.curvePlot.GetLeft or not drawer.curvePlot.GetTop then
            return nil
        end
        local cx, cy = _G.GetCursorPosition()
        if type(cx) ~= "number" or type(cy) ~= "number" then return nil end
        local scale = (drawer.curvePlot.GetEffectiveScale and drawer.curvePlot:GetEffectiveScale()) or 1
        if not scale or scale == 0 then scale = 1 end
        local left = drawer.curvePlot:GetLeft()
        local top = drawer.curvePlot:GetTop()
        local pw = drawer._gridW or (drawer.curvePlot.GetWidth and drawer.curvePlot:GetWidth()) or 0
        local ph = drawer._curvePlotH or (drawer.curvePlot.GetHeight and drawer.curvePlot:GetHeight()) or 0
        if type(left) ~= "number" or type(top) ~= "number" or pw <= 0 or ph <= 0 then return nil end
        local rx = (cx / scale) - left
        local ry = top - (cy / scale)
        if rx < 0 or rx > pw or ry < 0 or ry > ph then return nil end
        local hour = math.max(0, math.min(23, math.floor((rx / pw) * 24)))
        if drawer._resolution == "12x2h" then
            hour = math.floor(hour / 2) * 2
        end
        return hour
    end

    local function syncCurveCursor()
        if not drawer.curveHitOverlay._hovering or not drawer:IsShown() then
            if drawer._curveHoverTrackerAG and drawer._curveHoverTrackerAG.Stop then
                drawer._curveHoverTrackerAG:Stop()
            end
            return
        end
        local hour = curveHourFromCursor()
        if hour ~= nil then
            if hour ~= drawer._curveHoverHour then
                drawer:SimulateCurveHover(hour)
            end
        elseif drawer._curveHoverHour ~= nil then
            drawer:SimulateCurveHover(nil)
        end
    end

    if drawer.curveHitOverlay.CreateAnimationGroup then
        local cag = drawer.curveHitOverlay:CreateAnimationGroup()
        local cTick = cag:CreateAnimation("Animation")
        if cTick and cTick.SetDuration then
            cTick:SetOrder(1)
            cTick:SetDuration(0.04)
        end
        if cag.SetLooping then cag:SetLooping("REPEAT") end
        if cag.SetScript then
            cag:SetScript("OnLoop", syncCurveCursor)
        end
        drawer._curveHoverTrackerAG = cag
    end

    drawer.curveHitOverlay:SetScript("OnEnter", function(self)
        self._hovering = true
        syncCurveCursor()
        if drawer._curveHoverTrackerAG and drawer._curveHoverTrackerAG.Play then
            drawer._curveHoverTrackerAG:Play()
        end
    end)
    drawer.curveHitOverlay:SetScript("OnMouseDown", function() syncCurveCursor() end)
    drawer.curveHitOverlay:SetScript("OnMouseUp", function() syncCurveCursor() end)
    drawer.curveHitOverlay:SetScript("OnLeave", function(self)
        self._hovering = false
        if drawer._curveHoverTrackerAG and drawer._curveHoverTrackerAG.Stop then
            drawer._curveHoverTrackerAG:Stop()
        end
        drawer:SimulateCurveHover(nil)
    end)
    drawer.curveHitOverlay:SetScript("OnHide", function(self)
        self._hovering = false
        if drawer._curveHoverTrackerAG and drawer._curveHoverTrackerAG.Stop then
            drawer._curveHoverTrackerAG:Stop()
        end
        if drawer._curveHoverHour ~= nil then
            drawer:SimulateCurveHover(nil)
        end
    end)

    drawer.curveAvgLine = drawer.curvePlot:CreateTexture(nil, "BORDER")
    drawer.curveAvgLine:Hide()

    drawer.curveAvgLabel = drawer.curveFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.curveAvgLabel:SetJustifyH("LEFT")
    drawer.curveAvgLabel:SetWordWrap(false)
    applyFont(drawer.curveAvgLabel, 10, "regular")
    drawer.curveAvgLabel:Hide()

    drawer.curveHoverLine = drawer.curvePlot:CreateTexture(nil, "OVERLAY", nil, 1)
    drawer.curveHoverLine:SetWidth(1)
    drawer.curveHoverLine:Hide()
    drawer._curveHoverLineEase = attachAlphaEase(drawer.curveHoverLine, 0.085, 0.25, 1.0)

    drawer.curveHoverDot = drawer.curvePlot:CreateTexture(nil, "OVERLAY", nil, 2)
    drawer.curveHoverDot:SetSize(8, 8)
    drawer.curveHoverDot:SetTexture(assetPath("circle_fill"))
    drawer.curveHoverDot:Hide()
    drawer._curveHoverDotEase = attachAlphaEase(drawer.curveHoverDot, 0.085, 0.25, 1.0)

    drawer.curveLiveDot = drawer.curvePlot:CreateTexture(nil, "OVERLAY", nil, 3)
    drawer.curveLiveDot:SetSize(7, 7)
    drawer.curveLiveDot:SetTexture(assetPath("circle_fill"))
    drawer.curveLiveDot:Hide()

    if not showCurve then
        drawer.curveFrame:Hide()
    end

    -- 5. Graceful Empty State + Fallback Chart Container
    drawer.emptyFrame = CreateFrame("Frame", nil, drawer)
    drawer.emptyText = drawer.emptyFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    drawer.emptyText:SetJustifyH("CENTER")
    drawer.emptyText:SetWordWrap(true)
    applyFont(drawer.emptyText, compact and 11 or 12, "regular")
    drawer.emptyFrame:Hide()

    -- Internal helpers
    function drawer:_getLiveSupplyContext()
        local id = self._itemID
        local hm = self._heatmap
        local h = H()
        local pricing = h and h.Pricing
        if not id or not pricing then return nil, nil, nil, 0, nil end
        local priceRev = (h.GetPriceDataRevision and h.GetPriceDataRevision()) or h.priceCacheEpoch or 0
        local nowTs = finiteNum(self._nowOverride) or ((_G.time and finiteNum(_G.time())) or (os and os.time and os.time()) or 0)
        local nowBucket = math.floor(nowTs / 5)
        local cached = self._liveSupplyCtxCache
        if cached and cached.itemID == id and cached.econ == self._econOverride and cached.hm == hm
            and cached.priceRev == priceRev and cached.nowBucket == nowBucket then
            return cached.live, cached.qty24ByHour, cached.delta24h, cached.qty24Count, cached.last24
        end
        local live = pricing.GetItemLiveSupply and pricing.GetItemLiveSupply(id, self._econOverride) or nil
        local qty24 = pricing.GetItemSnapshotQty24 and pricing.GetItemSnapshotQty24(id, self._econOverride) or nil
        local hist24 = pricing.GetItemSnapshotHist24 and pricing.GetItemSnapshotHist24(id, self._econOverride) or nil
        local qty24ByHour = nil
        local delta24h = nil
        local qty24Count = 0

        local epochSet = {}
        local epochs = {}
        local maxEpoch = nil

        if type(qty24) == "table" and type(qty24.qtys) == "table" then
            local minH, maxH, minQ, maxQ = nil, nil, nil, nil
            local hourEpochs = {}
            qty24ByHour = {}
            for eh, qv in pairs(qty24.qtys) do
                local nEpoch = tonumber(eh)
                local nQty = finiteNum(qv)
                if nEpoch and nQty and nQty >= 0 then
                    qty24Count = qty24Count + 1
                    if not epochSet[nEpoch] then
                        epochSet[nEpoch] = true
                        epochs[#epochs + 1] = nEpoch
                    end
                    if not maxEpoch or nEpoch > maxEpoch then maxEpoch = nEpoch end
                    if not minH or nEpoch < minH then minH, minQ = nEpoch, nQty end
                    if not maxH or nEpoch > maxH then maxH, maxQ = nEpoch, nQty end
                    local clkH = epochHourToClockHour(nEpoch, hm)
                    if clkH and clkH >= 0 and clkH <= 23 then
                        if not hourEpochs[clkH] or nEpoch > hourEpochs[clkH] then
                            hourEpochs[clkH] = nEpoch
                            qty24ByHour[clkH] = nQty
                        end
                    end
                end
            end
            if minH and maxH and maxH > minH and minQ ~= nil and maxQ ~= nil then
                delta24h = maxQ - minQ
            end
        end

        local price24Count = 0
        if type(hist24) == "table" and type(hist24.prices) == "table" then
            for eh, pv in pairs(hist24.prices) do
                local nEpoch = tonumber(eh)
                local nPrice = finiteNum(pv)
                if nEpoch and nPrice and nPrice > 0 then
                    price24Count = price24Count + 1
                    if not epochSet[nEpoch] then
                        epochSet[nEpoch] = true
                        epochs[#epochs + 1] = nEpoch
                    end
                    if not maxEpoch or nEpoch > maxEpoch then maxEpoch = nEpoch end
                end
            end
        end

        local last24 = nil
        if #epochs > 0 then
            table.sort(epochs)
            local overallAvg = hm and hm.overall and finiteNum(hm.overall.avgPrice) or nil
            local nowDow, nowHour = nowIsoDowAndHour(self._nowOverride, hm)
            last24 = {
                cells = { {}, {}, {}, {}, {}, {}, {} },
                hourly = {},
                daily = {},
                priceByHour = {},
                qtyCount = qty24Count,
                priceCount = price24Count,
                pointCount = #epochs,
            }
            local hPrices = (type(hist24) == "table" and type(hist24.prices) == "table") and hist24.prices or nil
            local qQtys = (type(qty24) == "table" and type(qty24.qtys) == "table") and qty24.qtys or nil
            for i = 1, #epochs do
                local eh = epochs[i]
                local dow, clkH = epochHourToIsoDowAndHour(eh, hm, maxEpoch, nowDow, nowHour)
                if dow and dow >= 1 and dow <= 7 and clkH and clkH >= 0 and clkH <= 23 then
                    local pVal = hPrices and finiteNum(hPrices[eh]) or nil
                    if pVal and pVal <= 0 then pVal = nil end
                    local qVal = qQtys and finiteNum(qQtys[eh]) or nil
                    if qVal and qVal < 0 then qVal = nil end
                    local pct = (pVal and overallAvg and overallAvg > 0)
                        and (math.floor((((pVal - overallAvg) / overallAvg) * 100) * 10 + 0.5) / 10) or nil
                    local cell = {
                        avgPrice = pVal,
                        minPrice = pVal,
                        avgQty = qVal,
                        samples = 1,
                        pctVsAvg = pct,
                        epochHour = eh,
                        isLast24 = true,
                    }
                    local prevCell = last24.cells[dow][clkH]
                    if not prevCell or eh >= (prevCell.epochHour or 0) then
                        last24.cells[dow][clkH] = cell
                    end
                    local prevHourly = last24.hourly[clkH]
                    if not prevHourly or eh >= (prevHourly.epochHour or 0) then
                        last24.hourly[clkH] = cell
                        if pVal then last24.priceByHour[clkH] = pVal end
                    end
                end
            end
            for dow = 1, 7 do
                local pSum, pN, minP = 0, 0, nil
                local qSum, qN = 0, 0
                local sampSum = 0
                for clkH = 0, 23 do
                    local c = last24.cells[dow][clkH]
                    if c then
                        sampSum = sampSum + (c.samples or 1)
                        if c.avgPrice and c.avgPrice > 0 then
                            pSum = pSum + c.avgPrice
                            pN = pN + 1
                            minP = minP and math.min(minP, c.minPrice or c.avgPrice) or (c.minPrice or c.avgPrice)
                        end
                        if c.avgQty ~= nil then
                            qSum = qSum + c.avgQty
                            qN = qN + 1
                        end
                    end
                end
                if sampSum > 0 then
                    last24.daily[dow] = {
                        avgPrice = (pN > 0) and math.floor(pSum / pN + 0.5) or nil,
                        minPrice = minP,
                        avgQty = (qN > 0) and math.floor(qSum / qN + 0.5) or nil,
                        samples = sampSum,
                    }
                end
            end
        end
        self._liveSupplyCtxCache = {
            itemID = id,
            econ = self._econOverride,
            hm = hm,
            priceRev = priceRev,
            nowBucket = nowBucket,
            live = live,
            qty24ByHour = qty24ByHour,
            delta24h = delta24h,
            qty24Count = qty24Count,
            last24 = last24,
        }
        return live, qty24ByHour, delta24h, qty24Count, last24
    end

    function drawer:_getCellForMetric(dow, hour, last24Ctx)
        local hm = self._heatmap
        local overallAvg = hm and hm.overall and hm.overall.avgPrice or 0
        local sourceCells
        if self._window == "last" then
            local l24 = last24Ctx or select(5, self:_getLiveSupplyContext())
            sourceCells = l24 and l24.cells or nil
        else
            sourceCells = hm and hm.cells or nil
        end
        if not sourceCells or not sourceCells[dow] then return nil end
        if self._resolution == "12x2h" then
            local bStart = math.floor(hour / 2) * 2
            return mergeTwoHourCell(sourceCells[dow][bStart], sourceCells[dow][bStart + 1], overallAvg)
        end
        return sourceCells[dow][hour]
    end

    function drawer:_cellColorArgs(cell)
        if not cell then return nil, nil end
        local hm = self._heatmap
        local overall = hm and hm.overall or {}
        if self._metric == "min" then
            if self._window == "last" and cell.minPrice == nil and cell.avgPrice == nil then
                return nil, nil
            end
            local ref = (overall.avgPrice and overall.avgPrice > 0) and overall.avgPrice or overall.minPrice
            local pct = (ref and ref > 0 and cell.minPrice) and (((cell.minPrice - ref) / ref) * 100) or cell.pctVsAvg
            return pct, nil
        elseif self._metric == "supply" then
            if cell.avgQty == nil then return nil, nil end
            local overallQty = math.max(1, tonumber(overall.avgQty) or 1)
            local ratio = (tonumber(cell.avgQty) or 0) / overallQty
            return cell.pctVsAvg, ratio
        end
        if self._window == "last" and cell.avgPrice == nil then
            return nil, nil
        end
        return cell.pctVsAvg, nil
    end

    function drawer:_getCurvePointValue(hour, last24Ctx)
        local hm = self._heatmap
        if not hm then return nil, nil end
        local overall = hm.overall or {}
        local sourceHourly
        if self._window == "last" and self._metric ~= "supply" then
            local l24 = last24Ctx or select(5, self:_getLiveSupplyContext())
            sourceHourly = l24 and l24.hourly or nil
        else
            sourceHourly = hm.hourly
        end
        if not sourceHourly then return nil, nil end
        local slot
        if self._resolution == "12x2h" then
            local bStart = math.floor(hour / 2) * 2
            slot = mergeTwoHourCell(sourceHourly[bStart], sourceHourly[bStart + 1], overall.avgPrice)
        else
            slot = sourceHourly[hour]
        end
        if not slot then return nil, nil end
        if self._metric == "min" then
            return finiteNum(slot.minPrice) or finiteNum(slot.avgPrice), slot
        elseif self._metric == "supply" then
            return finiteNum(slot.avgQty), slot
        end
        return finiteNum(slot.avgPrice), slot
    end

    function drawer:_paintMatrixColumnHighlight(hour, instant)
        if hour == nil or not self._gridW or not self._gridH then
            if self._colHighlightEase then self._colHighlightEase:Stop() end
            self.colHighlight:Hide()
            return
        end
        local p = fullPalette()
        local x, w
        if self._resolution == "12x2h" then
            local bucket = math.floor(hour / 2)
            local bw = self._gridW / 12
            x = bucket * bw
            w = math.max(2, bw - 1)
        else
            local cw = self._gridW / 24
            x = hour * cw
            w = math.max(2, cw - 1)
        end
        self.colHighlight:ClearAllPoints()
        self.colHighlight:SetPoint("TOPLEFT", self.gridArea, "TOPLEFT", x, 0)
        self.colHighlight:SetSize(w, math.max(1, self._gridH))
        if p.mode == "light" then
            self.colHighlight:SetColorTexture(0, 0, 0, 0.08)
        else
            self.colHighlight:SetColorTexture(1, 1, 1, 0.14)
        end
        self.colHighlight:Show()
        if self._colHighlightEase then self._colHighlightEase:Play(instant == true) end
    end

    function drawer:_highlightCurveHour(hour, instant, last24Ctx)
        if not self._showCurve or not self._heatmap or hour == nil then
            if self._curveHoverLineEase then self._curveHoverLineEase:Stop() end
            if self._curveHoverDotEase then self._curveHoverDotEase:Stop() end
            self.curveHoverLine:Hide()
            self.curveHoverDot:Hide()
            self.curveHoverReadout:Hide()
            return
        end
        local p = fullPalette()
        local plotW = self._gridW or 1
        local plotH = self._curvePlotH or 1
        local displayHour = (self._resolution == "12x2h") and (math.floor(hour / 2) * 2) or hour
        local x
        if self._resolution == "12x2h" then
            x = (math.floor(hour / 2) + 0.5) * (plotW / 12)
        else
            x = (hour + 0.5) * (plotW / 24)
        end
        local accent = p.accentOrange
        self.curveHoverLine:ClearAllPoints()
        self.curveHoverLine:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", x, 0)
        self.curveHoverLine:SetSize(1, math.max(1, plotH))
        self.curveHoverLine:SetColorTexture(accent[1], accent[2], accent[3], 0.85)
        self.curveHoverLine:Show()
        if self._curveHoverLineEase then self._curveHoverLineEase:Play(instant == true) end

        local overall = self._heatmap.overall or {}
        local hourSpan = (self._resolution == "12x2h")
            and string.format("%02d:00-%02d:00", displayHour, displayHour + 2)
            or string.format("%02d:00", displayHour)

        if self._metric == "supply" then
            local bv = self._curveBarVals and finiteNum(self._curveBarVals[displayHour]) or nil
            local lv = self._curveLineVals and finiteNum(self._curveLineVals[displayHour]) or nil
            if lv == nil then lv = finiteNum(self:_getCurvePointValue(displayHour, last24Ctx)) end
            local barLo = self._curveBarLo or 0
            local barHi = self._curveBarHi or 1
            local lineLo = self._curveLineLo or self._curveLo or 0
            local lineHi = self._curveLineHi or self._curveHi or 1
            local dotY = nil
            if lv ~= nil and lineHi > lineLo then
                dotY = clamp01((lv - lineLo) / (lineHi - lineLo)) * plotH
            elseif bv ~= nil and barHi > barLo then
                dotY = clamp01((bv - barLo) / (barHi - barLo)) * plotH
            end
            if dotY ~= nil then
                self.curveHoverDot:ClearAllPoints()
                self.curveHoverDot:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", x - 4, dotY - 4)
                self.curveHoverDot:SetVertexColor(accent[1], accent[2], accent[3], 1)
                self.curveHoverDot:Show()
                if self._curveHoverDotEase then self._curveHoverDotEase:Play(instant == true) end
            else
                self.curveHoverDot:Hide()
            end

            if bv ~= nil and lv ~= nil and self._curveBarKind == "qty24" then
                local refQ = math.max(1, tonumber(overall.avgQty) or 1)
                local pctTxt = formatSignedPct(((lv - refQ) / refQ) * 100)
                if self._compact then
                    self.curveHoverReadout:SetText(string.format("%s | Listed %s | Avg %s", hourSpan, formatCompactQty(bv), formatCompactQty(lv)))
                else
                    self.curveHoverReadout:SetText(string.format("%s | Listed %s | 30d Avg %s (%s)", hourSpan, formatCompactQty(bv), formatCompactQty(lv), pctTxt))
                end
                setColor(self.curveHoverReadout, p.text)
                self.curveHoverReadout:Show()
            elseif bv ~= nil and lv ~= nil and self._curveLineKind == "posts" then
                self.curveHoverReadout:SetText(string.format("%s | Listed %s | Posts %s", hourSpan, formatCompactQty(bv), formatCompactQty(lv)))
                setColor(self.curveHoverReadout, p.text)
                self.curveHoverReadout:Show()
            elseif lv ~= nil or bv ~= nil then
                local showV = lv or bv
                local refQ = math.max(1, tonumber(overall.avgQty) or 1)
                local pctTxt = formatSignedPct(((showV - refQ) / refQ) * 100)
                self.curveHoverReadout:SetText(string.format("%s | %s qty (%s vs avg)", hourSpan, formatCompactQty(showV), pctTxt))
                setColor(self.curveHoverReadout, p.text)
                self.curveHoverReadout:Show()
            else
                self.curveHoverReadout:SetText(string.format("%02d:00 | No data", displayHour))
                setColor(self.curveHoverReadout, p.textMuted)
                self.curveHoverReadout:Show()
            end
            return
        end

        local val = self:_getCurvePointValue(displayHour, last24Ctx)
        local lo = self._curveLo or 0
        local hi = self._curveHi or 1
        if val ~= nil and hi > lo then
            local y = clamp01((val - lo) / (hi - lo)) * plotH
            self.curveHoverDot:ClearAllPoints()
            self.curveHoverDot:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", x - 4, y - 4)
            self.curveHoverDot:SetVertexColor(accent[1], accent[2], accent[3], 1)
            self.curveHoverDot:Show()
            if self._curveHoverDotEase then self._curveHoverDotEase:Play(instant == true) end

            local valTxt = formatMoneyPartsText(val, false, p)
            local refP = tonumber(overall.avgPrice) or 0
            local pctTxt = (refP > 0) and formatSignedPct(((val - refP) / refP) * 100) or "—"
            self.curveHoverReadout:SetText(string.format("%s · %s (%s vs avg)", hourSpan, valTxt, pctTxt))
            setColor(self.curveHoverReadout, p.text)
            self.curveHoverReadout:Show()
        else
            self.curveHoverDot:Hide()
            self.curveHoverReadout:SetText(string.format("%02d:00 · No data", displayHour))
            setColor(self.curveHoverReadout, p.textMuted)
            self.curveHoverReadout:Show()
        end
    end

    function drawer:SimulateCurveHover(hour)
        if hour == nil or not self._heatmap then
            self._curveHoverHour = nil
            self:_highlightCurveHour(nil)
            if self._hoverDow == nil then
                self:_paintMatrixColumnHighlight(nil)
            end
            if GameTooltip and self._tooltipOwner == self.curvePlot then
                GameTooltip:Hide()
                self._tooltipOwner = nil
            end
            return false
        end
        local wasHovering = (self._curveHoverHour ~= nil or self._hoverDow ~= nil)
        hour = math.max(0, math.min(23, math.floor(tonumber(hour) or 0)))
        self._curveHoverHour = hour
        self._hoverDow = nil
        self._hoverHour = nil
        if self._hoverRingEase then self._hoverRingEase:Stop() end
        hideRing(self.hoverRing)
        if self._hoverCellAnchor then self._hoverCellAnchor:Hide() end
        self:_paintMatrixColumnHighlight(hour, wasHovering)
        local live, qty24ByHour, _, _, last24
        if self._window == "last" or GameTooltip then
            live, qty24ByHour, _, _, last24 = self:_getLiveSupplyContext()
        end
        self:_highlightCurveHour(hour, wasHovering, last24)
        if GameTooltip then
            local p = fullPalette()
            local hm = self._heatmap
            local overall = hm.overall or {}
            local displayHour = (self._resolution == "12x2h") and (math.floor(hour / 2) * 2) or hour
            local endHour = (self._resolution == "12x2h") and (displayHour + 2) or (displayHour + 1)
            local _, nowHour = nowIsoDowAndHour(self._nowOverride, hm)
            local nowBucketHour = (self._resolution == "12x2h") and (math.floor(nowHour / 2) * 2) or nowHour
            local isNowHour = (displayHour == nowBucketHour)

            local q24 = nil
            if qty24ByHour then
                if self._resolution == "12x2h" then
                    local q0 = finiteNum(qty24ByHour[displayHour])
                    local q1 = finiteNum(qty24ByHour[displayHour + 1])
                    if q0 and q1 then q24 = math.floor((q0 + q1) * 0.5 + 0.5) else q24 = q0 or q1 end
                else
                    q24 = finiteNum(qty24ByHour[displayHour])
                end
            end

            local slot30
            if hm.hourly then
                if self._resolution == "12x2h" then
                    slot30 = mergeTwoHourCell(hm.hourly[displayHour], hm.hourly[displayHour + 1], overall.avgPrice)
                else
                    slot30 = hm.hourly[displayHour]
                end
            end

            local owner = self.curvePlot
            local anchorSide = (hour >= 18) and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
            self._tooltipOwner = owner
            GameTooltip:SetOwner(owner, anchorSide)
            GameTooltip:ClearLines()

            if self._window == "last" then
                GameTooltip:AddLine(string.format("Last 24h %02d:00 - %02d:00", displayHour, endHour), 0.36, 0.72, 1.0)
                local lSlot
                if last24 and last24.hourly then
                    if self._resolution == "12x2h" then
                        lSlot = mergeTwoHourCell(last24.hourly[displayHour], last24.hourly[displayHour + 1], overall.avgPrice)
                    else
                        lSlot = last24.hourly[displayHour]
                    end
                end
                local price24 = lSlot and lSlot.avgPrice or nil
                local qtyHour = (lSlot and lSlot.avgQty ~= nil) and lSlot.avgQty or q24
                if price24 or qtyHour ~= nil then
                    if price24 then
                        GameTooltip:AddDoubleLine("Price (Last 24h)", formatMoneyPartsText(price24, false, p), 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                    if qtyHour ~= nil then
                        GameTooltip:AddDoubleLine("Quantity (Last 24h)", formatCompactQty(qtyHour) .. " qty", 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                    if slot30 then
                        if slot30.avgPrice then
                            GameTooltip:AddDoubleLine("30d Avg Price", formatMoneyPartsText(slot30.avgPrice, false, p), 0.82, 0.82, 0.86, 1, 1, 1)
                        end
                        if slot30.avgQty ~= nil then
                            GameTooltip:AddDoubleLine("30d Avg Qty", formatLiveUnitsPosts(slot30.avgQty, slot30.avgAuctions, overall.isStacked), 0.82, 0.82, 0.86, 1, 1, 1)
                        end
                    end
                    if isNowHour and live then
                        local liveTxt = live.isAbsent and "Not listed" or formatLiveUnitsPosts(live.qty or 0, live.posts, overall.isStacked)
                        GameTooltip:AddDoubleLine("Live Listed (Now)", liveTxt, 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                else
                    GameTooltip:AddLine("No data recorded in Last 24h", 0.65, 0.65, 0.70)
                end
            else
                GameTooltip:AddLine(string.format("All Days %02d:00 - %02d:00", displayHour, endHour), 0.36, 0.72, 1.0)
                if slot30 then
                    GameTooltip:AddDoubleLine("Avg Price", formatMoneyPartsText(slot30.avgPrice, false, p), 0.82, 0.82, 0.86, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Min Price", formatMoneyPartsText(slot30.minPrice, false, p), 0.82, 0.82, 0.86, 1, 1, 1)
                    local pct
                    local pr, pg, pb = 0.88, 0.88, 0.92
                    if self._metric == "supply" then
                        local refQ = math.max(1, tonumber(overall.avgQty) or 1)
                        pct = (slot30.avgQty ~= nil) and (((slot30.avgQty - refQ) / refQ) * 100) or 0
                        if pct >= 10 then pr, pg, pb = 0.19, 0.82, 0.35
                        elseif pct <= -10 then pr, pg, pb = 1.00, 0.57, 0.19 end
                    elseif self._metric == "min" then
                        local ovAvg = finiteNum(overall.avgPrice)
                        local refP = (ovAvg and ovAvg > 0) and ovAvg or (finiteNum(overall.minPrice) or 0)
                        local slotP = finiteNum(slot30.minPrice) or finiteNum(slot30.avgPrice)
                        pct = (refP > 0 and slotP) and (((slotP - refP) / refP) * 100) or 0
                        if pct <= -5 then pr, pg, pb = 0.19, 0.82, 0.35
                        elseif pct >= 5 then pr, pg, pb = 1.00, 0.57, 0.19 end
                    else
                        local refP = tonumber(overall.avgPrice) or 0
                        pct = (refP > 0 and slot30.avgPrice) and (((slot30.avgPrice - refP) / refP) * 100) or 0
                        if pct <= -5 then pr, pg, pb = 0.19, 0.82, 0.35
                        elseif pct >= 5 then pr, pg, pb = 1.00, 0.57, 0.19 end
                    end
                    GameTooltip:AddDoubleLine("vs 30d Avg", formatSignedPct(pct), 0.82, 0.82, 0.86, pr, pg, pb)
                    GameTooltip:AddDoubleLine("30d Avg Qty", formatLiveUnitsPosts(slot30.avgQty, slot30.avgAuctions, overall.isStacked), 0.82, 0.82, 0.86, 1, 1, 1)
                    if q24 ~= nil then
                        local qTxt = formatCompactQty(q24) .. " qty"
                        if slot30.avgQty and slot30.avgQty > 0 then
                            qTxt = qTxt .. " (" .. formatSignedPct(((q24 - slot30.avgQty) / slot30.avgQty) * 100) .. " vs slot)"
                        end
                        GameTooltip:AddDoubleLine("Last 24h Qty", qTxt, 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                    if isNowHour and live then
                        local liveTxt = live.isAbsent and "Not listed" or formatLiveUnitsPosts(live.qty or 0, live.posts, overall.isStacked)
                        if not live.isAbsent and slot30.avgQty and slot30.avgQty > 0 and live.qty ~= nil then
                            local pctSlot = ((live.qty - slot30.avgQty) / slot30.avgQty) * 100
                            liveTxt = liveTxt .. " (" .. formatSignedPct(pctSlot) .. " vs slot)"
                        end
                        GameTooltip:AddDoubleLine("Live Listed (Now)", liveTxt, 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                    GameTooltip:AddDoubleLine("Samples", tostring(slot30.samples or 0), 0.82, 0.82, 0.86, 1, 1, 1)
                else
                    GameTooltip:AddLine("No data recorded for this hour", 0.65, 0.65, 0.70)
                end
            end
            local h = H()
            if h and h.Theme and h.Theme.LiftTooltip then h.Theme.LiftTooltip(GameTooltip) end
            GameTooltip:Show()
        end
        return true
    end

    function drawer:SimulateHover(dow, hour)
        if dow == nil or hour == nil or not self._heatmap then
            self._hoverDow = nil
            self._hoverHour = nil
            if self._hoverRingEase then self._hoverRingEase:Stop() end
            hideRing(self.hoverRing)
            if self._hoverCellAnchor then self._hoverCellAnchor:Hide() end
            self:_paintMatrixColumnHighlight(nil)
            self:_highlightCurveHour(nil)
            if GameTooltip and (self._tooltipOwner == self._hoverCellAnchor or self._tooltipOwner == self.hitOverlay) then
                GameTooltip:Hide()
                self._tooltipOwner = nil
            end
            return false
        end
        local wasHovering = (self._hoverDow ~= nil or self._curveHoverHour ~= nil)
        dow = math.max(1, math.min(7, math.floor(tonumber(dow) or 1)))
        hour = math.max(0, math.min(23, math.floor(tonumber(hour) or 0)))
        self._hoverDow = dow
        self._hoverHour = hour
        self._curveHoverHour = nil

        self:_paintMatrixColumnHighlight(hour, wasHovering)
        if self._gridW and self._gridH then
            local p = fullPalette()
            local rowH = self._gridH / 7
            local yTop = (dow - 1) * rowH
            local cellH = math.max(2, rowH - 1)
            local x, w
            if self._resolution == "12x2h" then
                local bucket = math.floor(hour / 2)
                local bw = self._gridW / 12
                x = bucket * bw
                w = math.max(2, bw - 1)
            else
                local cw = self._gridW / 24
                x = hour * cw
                w = math.max(2, cw - 1)
            end
            local ink = p.text
            self._hoverCellAnchor:ClearAllPoints()
            self._hoverCellAnchor:SetPoint("TOPLEFT", self.gridArea, "TOPLEFT", x, -yTop)
            self._hoverCellAnchor:SetSize(w, cellH)
            self._hoverCellAnchor:Show()
            setRingRect(self.hoverRing, self._hoverCellAnchor, 0, 0, w, cellH, 1, ink[1], ink[2], ink[3], 0.90)
            if self._hoverRingEase then self._hoverRingEase:Play(wasHovering) end
        end

        local live, _, _, _, last24
        if self._window == "last" or GameTooltip then
            live, _, _, _, last24 = self:_getLiveSupplyContext()
        end
        self:_highlightCurveHour(hour, wasHovering, last24)

        if GameTooltip then
            local p = fullPalette()
            local hm = self._heatmap
            local overall = hm and hm.overall or {}
            local displayHour = (self._resolution == "12x2h") and (math.floor(hour / 2) * 2) or hour
            local endHour = (self._resolution == "12x2h") and (displayHour + 2) or (displayHour + 1)
            local nowDow, nowHour = nowIsoDowAndHour(self._nowOverride, hm)
            local nowBucketHour = (self._resolution == "12x2h") and (math.floor(nowHour / 2) * 2) or nowHour
            local isNowCell = (dow == nowDow and displayHour == nowBucketHour)
            local cell = self:_getCellForMetric(dow, hour, last24)

            local cell30 = nil
            if hm and hm.cells and hm.cells[dow] then
                if self._resolution == "12x2h" then
                    cell30 = mergeTwoHourCell(hm.cells[dow][displayHour], hm.cells[dow][displayHour + 1], overall.avgPrice)
                else
                    cell30 = hm.cells[dow][displayHour]
                end
            end

            local owner = (self._hoverCellAnchor and self._hoverCellAnchor:IsShown()) and self._hoverCellAnchor or self.hitOverlay
            local anchorSide = (hour >= 18) and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
            local anchorOffX = (hour >= 18) and -4 or 4
            self._tooltipOwner = owner
            GameTooltip:SetOwner(owner, anchorSide, anchorOffX, 0)
            GameTooltip:ClearLines()

            if self._window == "last" then
                GameTooltip:AddLine(string.format("%s %02d:00 - %02d:00 (Last 24h)", DOW_LABELS[dow] or "?", displayHour, endHour), 0.36, 0.72, 1.0)
                if cell then
                    if cell.avgPrice then
                        GameTooltip:AddDoubleLine("Price (Last 24h)", formatMoneyPartsText(cell.avgPrice, false, p), 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                    if cell.avgQty ~= nil then
                        GameTooltip:AddDoubleLine("Quantity (Last 24h)", formatCompactQty(cell.avgQty) .. " qty", 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                    local cellPct, supplyRatio = self:_cellColorArgs(cell)
                    if self._metric == "supply" and supplyRatio ~= nil then
                        local pct = (supplyRatio - 1) * 100
                        local pr, pg, pb = 0.88, 0.88, 0.92
                        if pct >= 10 then pr, pg, pb = 0.19, 0.82, 0.35
                        elseif pct <= -10 then pr, pg, pb = 1.00, 0.57, 0.19 end
                        GameTooltip:AddDoubleLine("vs 30d Avg", formatSignedPct(pct), 0.82, 0.82, 0.86, pr, pg, pb)
                    elseif cellPct ~= nil then
                        local pr, pg, pb = 0.88, 0.88, 0.92
                        if cellPct <= -5 then pr, pg, pb = 0.19, 0.82, 0.35
                        elseif cellPct >= 5 then pr, pg, pb = 1.00, 0.57, 0.19 end
                        GameTooltip:AddDoubleLine("vs 30d Avg", formatSignedPct(cellPct), 0.82, 0.82, 0.86, pr, pg, pb)
                    end
                    if cell30 then
                        if cell30.avgQty ~= nil then
                            GameTooltip:AddDoubleLine("30d Avg Qty", formatLiveUnitsPosts(cell30.avgQty, cell30.avgAuctions, overall.isStacked), 0.82, 0.82, 0.86, 1, 1, 1)
                        end
                    end
                    if isNowCell and live then
                        local liveTxt = live.isAbsent and "Not listed" or formatLiveUnitsPosts(live.qty or 0, live.posts, overall.isStacked)
                        GameTooltip:AddDoubleLine("Live Listed (Now)", liveTxt, 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                else
                    GameTooltip:AddLine("Outside Last 24h window", 0.65, 0.65, 0.70)
                    if cell30 then
                        if cell30.avgPrice then
                            GameTooltip:AddDoubleLine("30d Avg Price", formatMoneyPartsText(cell30.avgPrice, false, p), 0.68, 0.68, 0.74, 0.85, 0.85, 0.90)
                        end
                        if cell30.avgQty ~= nil then
                            GameTooltip:AddDoubleLine("30d Avg Qty", formatLiveUnitsPosts(cell30.avgQty, cell30.avgAuctions, overall.isStacked), 0.68, 0.68, 0.74, 0.85, 0.85, 0.90)
                        end
                    end
                end
            else
                GameTooltip:AddLine(string.format("%s %02d:00 - %02d:00", DOW_LABELS[dow] or "?", displayHour, endHour), 0.36, 0.72, 1.0)
                if cell then
                    GameTooltip:AddDoubleLine("Avg Price", formatMoneyPartsText(cell.avgPrice, false, p), 0.82, 0.82, 0.86, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Min Price", formatMoneyPartsText(cell.minPrice, false, p), 0.82, 0.82, 0.86, 1, 1, 1)
                    local cellPct, supplyRatio = self:_cellColorArgs(cell)
                    local pct = cellPct or 0
                    if self._metric == "supply" and supplyRatio ~= nil then
                        pct = (supplyRatio - 1) * 100
                    end
                    local pr, pg, pb = 0.88, 0.88, 0.92
                    if self._metric == "supply" then
                        if pct >= 10 then pr, pg, pb = 0.19, 0.82, 0.35
                        elseif pct <= -10 then pr, pg, pb = 1.00, 0.57, 0.19 end
                    else
                        if pct <= -5 then pr, pg, pb = 0.19, 0.82, 0.35
                        elseif pct >= 5 then pr, pg, pb = 1.00, 0.57, 0.19 end
                    end
                    GameTooltip:AddDoubleLine("vs 30d Avg", formatSignedPct(pct), 0.82, 0.82, 0.86, pr, pg, pb)
                    GameTooltip:AddDoubleLine("30d Avg Qty", formatLiveUnitsPosts(cell.avgQty, cell.avgAuctions, overall.isStacked), 0.82, 0.82, 0.86, 1, 1, 1)
                    local l24Cell = nil
                    if last24 and last24.cells and last24.cells[dow] then
                        if self._resolution == "12x2h" then
                            l24Cell = mergeTwoHourCell(last24.cells[dow][displayHour], last24.cells[dow][displayHour + 1], overall.avgPrice)
                        else
                            l24Cell = last24.cells[dow][displayHour]
                        end
                    end
                    if l24Cell and l24Cell.avgQty ~= nil then
                        local q24Txt = formatCompactQty(l24Cell.avgQty) .. " qty"
                        if cell.avgQty and cell.avgQty > 0 then
                            q24Txt = q24Txt .. " (" .. formatSignedPct(((l24Cell.avgQty - cell.avgQty) / cell.avgQty) * 100) .. " vs slot)"
                        end
                        GameTooltip:AddDoubleLine("Last 24h Qty", q24Txt, 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                    if isNowCell and live then
                        local liveTxt = live.isAbsent and "Not listed" or formatLiveUnitsPosts(live.qty or 0, live.posts, overall.isStacked)
                        if not live.isAbsent and cell.avgQty and cell.avgQty > 0 and live.qty ~= nil then
                            local pctCell = ((live.qty - cell.avgQty) / cell.avgQty) * 100
                            liveTxt = liveTxt .. " (" .. formatSignedPct(pctCell) .. " vs slot)"
                        end
                        GameTooltip:AddDoubleLine("Live Listed (Now)", liveTxt, 0.82, 0.82, 0.86, 1, 1, 1)
                    end
                    GameTooltip:AddDoubleLine("Samples", tostring(cell.samples or 0), 0.82, 0.82, 0.86, 1, 1, 1)
                    if cell.is24hFallback or (self._heatmap and self._heatmap.is24hFallback) then
                        GameTooltip:AddLine("24h hourly curve fallback (day-of-week grid unavailable)", 0.65, 0.72, 0.80, true)
                    end
                else
                    GameTooltip:AddLine("No data recorded for this hour", 0.65, 0.65, 0.70)
                end
            end
            local h = H()
            if h and h.Theme and h.Theme.LiftTooltip then h.Theme.LiftTooltip(GameTooltip) end
            GameTooltip:Show()
        end
        return true
    end

    function drawer:_renderBanner(p)
        local hm = self._heatmap
        if p.mode == "light" then
            self.bannerBg:SetColorTexture(0.949, 0.949, 0.969, 0.92)
        else
            local alt = p.cardAltBg or { 0.12, 0.12, 0.14, 1.0 }
            self.bannerBg:SetColorTexture(alt[1], alt[2], alt[3], 0.75)
        end

        if not hm then
            self.verdictPill:Set("neutral", "LIMITED DATA", p, 14, 84)
            self.stabilityPill.frame:Hide()
            self.freshnessText:SetText("")
            self.verdictHeadline:SetText("No hourly auction timing data loaded")
            setColor(self.verdictHeadline, p.textSecondary)
            return
        end

        local nowDow, nowHour, isUtc = nowIsoDowAndHour(self._nowOverride, hm)
        local overall = hm.overall or {}
        local overallAvg = tonumber(overall.avgPrice) or 0
        local live, _, _, _, last24 = self:_getLiveSupplyContext()
        local curCell = (self._window == "last" and last24 and last24.cells and last24.cells[nowDow] and last24.cells[nowDow][nowHour])
            or (hm.cells and hm.cells[nowDow] and hm.cells[nowDow][nowHour])
        local curPct
        if curCell and curCell.pctVsAvg ~= nil then
            curPct = curCell.pctVsAvg
        elseif hm.hourly and hm.hourly[nowHour] and hm.hourly[nowHour].avgPrice and overallAvg > 0 then
            curPct = ((hm.hourly[nowHour].avgPrice - overallAvg) / overallAvg) * 100
        end

        local totalSamples = tonumber(overall.totalSamples) or 0
        local verdictText, verdictVar
        if totalSamples < 4 or curPct == nil then
            verdictText, verdictVar = "LIMITED DATA", "neutral"
        elseif curPct <= -5 then
            verdictText, verdictVar = "BUY WINDOW", "positive"
        elseif curPct >= 5 then
            verdictText, verdictVar = "SELL WINDOW", "hot"
        else
            verdictText, verdictVar = "FAIR PRICE", "blue"
        end
        self.verdictPill:Set(verdictVar, verdictText, p, 14, 84)

        local cvPct = tonumber(overall.cvPct) or 0
        local stabText, stabVar
        if totalSamples < 12 then
            stabText, stabVar = "Recent", "neutral"
        elseif cvPct <= 12 then
            stabText, stabVar = "Steady", "positive"
        else
            stabText, stabVar = "Volatile", "warning"
        end
        self.stabilityPill.frame:Show()
        self.stabilityPill:Set(stabVar, stabText, p, 12, 52)

        local src = tostring(hm.source or "snapshot")
        local winDays = tonumber(hm.windowDays) or 30
        if self._window == "last" then
            if last24 and (last24.pointCount or 0) > 0 then
                self.freshnessText:SetText(string.format("%s · Last 24h", src))
            else
                self.freshnessText:SetText(string.format("%s · Last 24h (no data)", src))
            end
        elseif hm.is24hFallback then
            self.freshnessText:SetText(string.format("%s · 24h avg · %dd", src, winDays))
        else
            self.freshnessText:SetText(string.format("%s · %dd", src, winDays))
        end
        setColor(self.freshnessText, p.textMuted)

        local tzTag = isUtc and " UTC" or ""
        local headlineParts = {}
        if curPct ~= nil then
            local pctHex = (curPct <= -5) and palHex("hexPositive", p, "30d158")
                or ((curPct >= 5) and palHex("hexWarning", p, "ff9230") or palHex("hexText", p, "ffffff"))
            headlineParts[#headlineParts + 1] = string.format("Now %s %02d:00%s · %s%s|r vs avg",
                DOW_LABELS[nowDow], nowHour, tzTag, pctHex, formatSignedPct(curPct))
        else
            headlineParts[#headlineParts + 1] = string.format("Now %s %02d:00%s · No sample", DOW_LABELS[nowDow], nowHour, tzTag)
        end
        if hm.bestBuy and hm.bestBuy.dow and hm.bestBuy.hour ~= nil then
            local bb = hm.bestBuy
            local bbPct = (bb.pctVsAvg ~= nil) and string.format(" (%s)", formatSignedPct(bb.pctVsAvg)) or ""
            headlineParts[#headlineParts + 1] = string.format("Best Buy %s %02d:00%s", DOW_LABELS[bb.dow] or "?", bb.hour, bbPct)
        end
        if hm.bestSell and hm.bestSell.dow and hm.bestSell.hour ~= nil then
            local bs = hm.bestSell
            local bsPct = (bs.pctVsAvg ~= nil) and string.format(" (%s)", formatSignedPct(bs.pctVsAvg)) or ""
            headlineParts[#headlineParts + 1] = string.format("Best Sell %s %02d:00%s", DOW_LABELS[bs.dow] or "?", bs.hour, bsPct)
        end
        if self._compact and self._metric == "supply" then
            if live then
                local liveBit = live.isAbsent and "Live Unlisted"
                    or ("Live " .. formatLiveUnitsPosts(live.qty or 0, live.posts, overall.isStacked))
                headlineParts[#headlineParts + 1] = liveBit
            end
        end
        self.verdictHeadline:SetText(table.concat(headlineParts, " · "))
        setColor(self.verdictHeadline, p.text)
    end

    function drawer:_renderControls(p)
        local track = p.pillTrack
        local thumb = p.pillThumb
        self.metricTrackBg:SetColorTexture(track[1], track[2], track[3], track[4] or 0.08)
        self.resTrackBg:SetColorTexture(track[1], track[2], track[3], track[4] or 0.08)
        if self.windowTrackBg then
            self.windowTrackBg:SetColorTexture(track[1], track[2], track[3], track[4] or 0.08)
        end

        for _, btn in ipairs(self._metricOrdered) do
            local on = (btn._key == self._metric)
            btn._activeBg:SetShown(on)
            if on then
                btn._activeBg:SetColorTexture(thumb[1], thumb[2], thumb[3], thumb[4] or 0.2)
            end
            setColor(btn.text, on and p.text or p.textSecondary)
        end
        for _, btn in ipairs(self._resOrdered) do
            local on = (btn._key == self._resolution)
            btn._activeBg:SetShown(on)
            if on then
                btn._activeBg:SetColorTexture(thumb[1], thumb[2], thumb[3], thumb[4] or 0.2)
            end
            setColor(btn.text, on and p.text or p.textSecondary)
        end
        if self._windowOrdered then
            for _, btn in ipairs(self._windowOrdered) do
                local on = (btn._key == self._window)
                btn._activeBg:SetShown(on)
                if on then
                    btn._activeBg:SetColorTexture(thumb[1], thumb[2], thumb[3], thumb[4] or 0.2)
                end
                setColor(btn.text, on and p.text or p.textSecondary)
            end
        end

        if self._metric == "supply" then
            self.legendLow:SetText("High")
            self.legendHigh:SetText("Low")
        else
            self.legendLow:SetText("Low")
            self.legendHigh:SetText("High")
        end
        setColor(self.legendLow, p.textMuted)
        setColor(self.legendHigh, p.textMuted)
        local samplePcts = { -20, -10, 0, 10, 22, 36 }
        local sampleRatios = { 1.6, 1.3, 1.0, 0.7, 0.4, 0.1 }
        for i = 1, 6 do
            local r, g, b, a = Chart.HeatmapCellColor(samplePcts[i], self._metric, p, false, sampleRatios[i])
            self.legendSwatches[i]:SetColorTexture(r, g, b, a)
        end

        if self.deepAnalysisBtn then
            local fill, ink = heatmapBadgeStyle("blue", p)
            self.deepAnalysisBtn._bg:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 0.16)
            setColor(self.deepAnalysisBtn.text, ink)
        end
        if self.closeBtn then
            self.closeBtn._bg:SetColorTexture(track[1], track[2], track[3], track[4] or 0.08)
            self.closeBtn._icon:SetVertexColor(p.textSecondary[1], p.textSecondary[2], p.textSecondary[3], p.textSecondary[4] or 0.85)
        end
    end

    function drawer:_renderLiveStrip(p)
        local hm = self._heatmap
        if not hm or self._compact then
            self.liveStrip:Hide()
            return
        end
        if p.mode == "light" then
            self.liveStripBg:SetColorTexture(0.949, 0.949, 0.969, 0.92)
        else
            local alt = p.cardAltBg or { 0.12, 0.12, 0.14, 1.0 }
            self.liveStripBg:SetColorTexture(alt[1], alt[2], alt[3], 0.72)
        end
        local overall = hm.overall or {}
        local avgQty = tonumber(overall.avgQty) or 0
        local avgPosts = tonumber(overall.avgAuctions)
        local isStacked = (overall.isStacked == true)
        local live, _, delta24h = self:_getLiveSupplyContext()

        local badgeVar, badgeTxt
        if not live then
            badgeVar, badgeTxt = "neutral", "LIVE N/A"
        elseif live.isAbsent or (tonumber(live.qty) or 0) <= 0 then
            badgeVar, badgeTxt = "danger", "UNLISTED"
        elseif avgQty > 0 and ((tonumber(live.qty) or 0) / avgQty) <= 0.5 then
            badgeVar, badgeTxt = "warning", "THIN"
        elseif avgQty > 0 and ((tonumber(live.qty) or 0) / avgQty) >= 1.5 then
            badgeVar, badgeTxt = "positive", "SURGE"
        else
            badgeVar, badgeTxt = "blue", "NORMAL"
        end
        self.liveBadge:Set(badgeVar, badgeTxt, p, 12, 62)

        local avgTxt = formatLiveUnitsPosts(avgQty, avgPosts, isStacked)
        if live then
            local liveQty = tonumber(live.qty) or 0
            local stackedNow = isStacked or (live.posts ~= nil and math.floor((tonumber(live.posts) or 0) + 0.5) ~= math.floor(liveQty + 0.5))
            local liveTxt = live.isAbsent and "0 qty" or formatLiveUnitsPosts(liveQty, live.posts, stackedNow)
            local pctStr = (avgQty > 0) and (" (" .. formatSignedPct(((liveQty - avgQty) / avgQty) * 100) .. ")") or ""
            self.liveSupplyText:SetText(string.format("Live Listed: %s  |  30d Avg: %s%s", liveTxt, avgTxt, pctStr))
        else
            self.liveSupplyText:SetText(string.format("Live Listed: No live scan  |  30d Avg: %s", avgTxt))
        end
        setColor(self.liveSupplyText, p.text)

        local metaParts = {}
        if delta24h ~= nil then
            local dSign = (delta24h > 0) and "+" or ((delta24h < 0) and "-" or "")
            metaParts[#metaParts + 1] = "24h Change: " .. dSign .. formatCompactQty(math.abs(delta24h))
        end
        if live then
            local ageStr = formatLiveAge(live.updatedAt, self._nowOverride)
            local srcLbl = tostring(live.source or "")
            if srcLbl ~= "" and ageStr then
                metaParts[#metaParts + 1] = srcLbl .. " (" .. ageStr .. ")"
            elseif srcLbl ~= "" then
                metaParts[#metaParts + 1] = srcLbl
            elseif ageStr then
                metaParts[#metaParts + 1] = ageStr
            end
        end
        self.liveMetaText:SetText(table.concat(metaParts, " | "))
        setColor(self.liveMetaText, p.textMuted)
        self.liveStrip:Show()
    end

    function drawer:_renderMatrix(p)
        local hm = self._heatmap
        if not hm then return end
        local nowDow, nowHour = nowIsoDowAndHour(self._nowOverride, hm)
        local is12 = (self._resolution == "12x2h")
        local gridW = self._gridW or 240
        local gridH = self._gridH or 120
        local rowH = gridH / 7
        local gap = self._compact and 1 or 2

        -- Weekend row tints (Sat = 6, Sun = 7)
        for dow = 6, 7 do
            local wbg = self.weekendBgs[dow]
            if p.mode == "light" then
                wbg:SetColorTexture(0.000, 0.384, 0.800, 0.055)
            else
                wbg:SetColorTexture(p.accentBlue[1], p.accentBlue[2], p.accentBlue[3], 0.075)
            end
            wbg:Show()
        end

        local last24 = (self._window == "last") and select(5, self:_getLiveSupplyContext()) or nil

        -- Day labels & right-hand Day Avg / Min / Avg Qty column
        if self._window == "last" then
            self.dayAvgHeader:SetText(self._metric == "supply" and "24h Qty" or "24h Avg")
        else
            self.dayAvgHeader:SetText(self._metric == "supply" and "Avg Qty" or (self._metric == "min" and "Day Min" or "Day Avg"))
        end
        setColor(self.dayAvgHeader, p.textMuted)

        local dailySource = (self._window == "last") and (last24 and last24.daily) or hm.daily
        for dow = 1, 7 do
            setColor(self.dayLabels[dow], (dow >= 6) and p.text or p.textSecondary)
            local d = dailySource and dailySource[dow]
            local avgLbl = self.dayAvgLabels[dow]
            if d then
                if self._metric == "supply" then
                    if d.avgQty ~= nil then
                        avgLbl:SetText(formatCompactQty(d.avgQty))
                        setColor(avgLbl, p.text)
                    else
                        avgLbl:SetText("—")
                        setColor(avgLbl, p.textMuted)
                    end
                elseif self._metric == "min" then
                    if d.minPrice or d.avgPrice then
                        avgLbl:SetText(formatMoneyPartsText(d.minPrice or d.avgPrice, false, p))
                        setColor(avgLbl, p.text)
                    else
                        avgLbl:SetText("—")
                        setColor(avgLbl, p.textMuted)
                    end
                else
                    if d.avgPrice then
                        avgLbl:SetText(formatMoneyPartsText(d.avgPrice, false, p))
                        setColor(avgLbl, p.text)
                    else
                        avgLbl:SetText("—")
                        setColor(avgLbl, p.textMuted)
                    end
                end
            else
                avgLbl:SetText("—")
                setColor(avgLbl, p.textMuted)
            end
        end

        -- Hour header ticks + green Now pill
        local colW24 = gridW / 24
        local nowCenterX = (is12 and (math.floor(nowHour / 2) + 0.5) * (gridW / 12) or (nowHour + 0.5) * colW24)
        local nowClampedX = math.max(12, math.min(math.max(12, gridW - 12), nowCenterX))
        self.nowHourPill:Set("positive", string.format("%02d", nowHour), p, 8, 22)
        self.nowHourPill.frame:ClearAllPoints()
        self.nowHourPill.frame:SetPoint("BOTTOM", self.gridArea, "TOPLEFT", nowClampedX, 2)
        self.nowHourPill.frame:Show()

        local activeTicks = is12 and HOUR_TICKS_12 or HOUR_TICKS
        for k in pairs(self.hourHeaders) do self.hourHeaders[k] = nil end
        for idx = 1, #self._hourHeaderPool do
            local hl = self._hourHeaderPool[idx]
            local hTick = activeTicks[idx]
            if hTick ~= nil then
                local hx = is12 and ((hTick / 2 + 0.5) * (gridW / 12)) or ((hTick + 0.5) * colW24)
                hl:SetText(string.format("%02d", hTick))
                hl:ClearAllPoints()
                hl:SetPoint("BOTTOM", self.gridArea, "TOPLEFT", hx, 3)
                setColor(hl, p.textMuted)
                hl:SetShown(math.abs(hx - nowClampedX) >= 22)
                self.hourHeaders[hTick] = hl
            else
                hl:Hide()
            end
        end

        -- Paint 168 pooled quads (hiding odd columns in 12x2h mode while widening even columns)
        local overallAvg = hm.overall and hm.overall.avgPrice or 0
        local gridCells = (self._window == "last") and (last24 and last24.cells) or hm.cells
        for dow = 1, 7 do
            local isWeekend = (dow == 6 or dow == 7)
            local yTop = (dow - 1) * rowH
            local cellH = math.max(2, rowH - gap)
            for hour = 0, 23 do
                local quad = self.cells[dow][hour]
                if is12 and (hour % 2 == 1) then
                    quad:Hide()
                else
                    local x, cellW, cell
                    if is12 then
                        local bucket = math.floor(hour / 2)
                        local bw = gridW / 12
                        x = bucket * bw
                        cellW = math.max(2, bw - gap)
                        cell = mergeTwoHourCell(gridCells and gridCells[dow] and gridCells[dow][hour],
                            gridCells and gridCells[dow] and gridCells[dow][hour + 1], overallAvg)
                    else
                        x = hour * colW24
                        cellW = math.max(2, colW24 - gap)
                        cell = gridCells and gridCells[dow] and gridCells[dow][hour]
                    end
                    local pct, ratio = self:_cellColorArgs(cell)
                    local r, g, b, a = Chart.HeatmapCellColor(pct, self._metric, p, isWeekend, ratio)
                    quad:ClearAllPoints()
                    quad:SetPoint("TOPLEFT", self.gridArea, "TOPLEFT", x, -yTop)
                    quad:SetSize(cellW, cellH)
                    quad:SetColorTexture(r, g, b, a)
                    quad:Show()
                end
            end
        end

        -- 4-edge Now ring around (nowDow, nowHour)
        local nowY = (nowDow - 1) * rowH
        local nowX, nowW
        if is12 then
            local bucket = math.floor(nowHour / 2)
            local bw = gridW / 12
            nowX = bucket * bw
            nowW = math.max(2, bw - gap)
        else
            nowX = nowHour * colW24
            nowW = math.max(2, colW24 - gap)
        end
        local gc = p.accentGreen
        setRingRect(self.nowRing, self.gridArea, nowX, nowY, nowW, math.max(2, rowH - gap), 2, gc[1], gc[2], gc[3], 1.0)
    end

    function drawer:_renderCurve(p)
        if not self._showCurve or not self._heatmap then return end
        local hm = self._heatmap
        local overall = hm.overall or {}
        local is12 = (self._resolution == "12x2h")
        local plotW = self._gridW or 240
        local plotH = self._curvePlotH or 84
        local isMoney = (self._metric ~= "supply")
        local stepHours = is12 and 2 or 1

        if p.mode == "light" then
            self.curvePlotBg:SetColorTexture(0.955, 0.955, 0.968, 0.85)
        else
            self.curvePlotBg:SetColorTexture(0.055, 0.059, 0.067, 0.78)
        end

        for i = 1, #self.curveGlowLines do self.curveGlowLines[i]:Hide() end
        for i = 1, #self.curveLines do self.curveLines[i]:Hide() end
        for i = 1, #self._curveSubGlowLines do self._curveSubGlowLines[i]:Hide() end
        for i = 1, #self._curveSubLines do self._curveSubLines[i]:Hide() end
        for i = 1, #self._curveAreaStrips do self._curveAreaStrips[i]:Hide() end
        if self._curveBars then
            for hIdx = 0, 23 do
                if self._curveBars[hIdx] then self._curveBars[hIdx]:Hide() end
            end
        end
        if self._curveRightYLabels then
            for i = 1, #self._curveRightYLabels do self._curveRightYLabels[i]:Hide() end
        end
        if self.curveLiveDot then self.curveLiveDot:Hide() end
        for hIdx = 0, 23 do self.curveDots[hIdx]:Hide() end
        for _, g in ipairs(self.curveYGrids) do g:Hide() end
        for _, l in ipairs(self.curveYLabels) do l:Hide() end
        self.curveAvgLine:Hide()
        self.curveAvgLabel:Hide()

        self._curveBarVals = nil
        self._curveLineVals = nil
        self._curveBarKind = nil
        self._curveLineKind = nil
        self._curveBarLo, self._curveBarHi = nil, nil
        self._curveLineLo, self._curveLineHi = nil, nil
        self._curveDualAxis = false

        local function getCurvePair(idx)
            if idx <= 23 then
                return self.curveGlowLines[idx], self.curveLines[idx]
            end
            local subIdx = idx - 23
            local glow = self._curveSubGlowLines[subIdx]
            if not glow and self.curvePlot.CreateLine then
                glow = self.curvePlot:CreateLine(nil, "ARTWORK", nil, 0)
                self._curveSubGlowLines[subIdx] = glow
            end
            local line = self._curveSubLines[subIdx]
            if not line and self.curvePlot.CreateLine then
                line = self.curvePlot:CreateLine(nil, "ARTWORK", nil, 1)
                self._curveSubLines[subIdx] = line
            end
            return glow, line
        end

        local function drawLeftYAxis(yTicks, yLo, range, yStep, moneyFmt)
            for i, tv in ipairs(yTicks) do
                local frac = clamp01((tv - yLo) / range)
                local yPos = frac * plotH
                local gl = self.curveYGrids[i]
                if not gl then
                    gl = self.curvePlot:CreateTexture(nil, "BACKGROUND")
                    self.curveYGrids[i] = gl
                end
                gl:ClearAllPoints()
                gl:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", 0, yPos)
                gl:SetSize(plotW, 1)
                gl:SetColorTexture(p.separator[1], p.separator[2], p.separator[3], (p.separator[4] or 0.4) * 0.36)
                gl:Show()

                local yl = self.curveYLabels[i]
                if not yl then
                    yl = self.curveFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    yl:SetJustifyH("RIGHT")
                    yl:SetWordWrap(false)
                    applyFont(yl, 10, "regular")
                    self.curveYLabels[i] = yl
                end
                yl:ClearAllPoints()
                local clampedY = math.max(5, math.min(plotH - 5, yPos))
                yl:SetPoint("RIGHT", self.curvePlot, "BOTTOMLEFT", -6, clampedY)
                yl:SetWidth(math.max(30, (self._dayColW or 48)))
                setColor(yl, p.textSecondary)
                yl:SetText(moneyFmt and formatAxisMoney(tv, yStep, p) or formatCompactQty(tv))
                yl:Show()
            end
        end

        local function drawSmoothRuns(seriesVals, yLo, range, lineCol, drawArea)
            local r, g, b, a = lineCol[1], lineCol[2], lineCol[3], lineCol[4] or 1
            local glowAlpha = (p.mode == "light") and 0.10 or 0.16
            local areaTopAlpha = (p.mode == "light") and 0.14 or 0.20
            local segIdx, areaIdx = 0, 0
            local runs = {}
            local curRun = nil
            for hIdx = 0, 23, stepHours do
                local v = seriesVals[hIdx]
                if v ~= nil and v == v and v ~= math.huge and v ~= -math.huge then
                    local x = is12 and ((math.floor(hIdx / 2) + 0.5) * (plotW / 12)) or ((hIdx + 0.5) * (plotW / 24))
                    local y = clamp01((v - yLo) / range) * plotH
                    if not curRun then
                        curRun = {}
                        runs[#runs + 1] = curRun
                    end
                    curRun[#curRun + 1] = { x = x, y = y, hIdx = hIdx }
                else
                    curRun = nil
                end
            end
            local canDrawLine = (self.curvePlot.CreateLine ~= nil)
            for _, run in ipairs(runs) do
                if (not canDrawLine) or #run == 1 then
                    for k = 1, #run do
                        local pt = run[k]
                        local dot = self.curveDots[pt.hIdx]
                        if dot then
                            dot:ClearAllPoints()
                            dot:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", pt.x - 2.5, pt.y - 2.5)
                            dot:SetVertexColor(r, g, b, a)
                            dot:Show()
                        end
                    end
                elseif #run >= 2 then
                    local mcOut = self._mcCurveOut
                    if not mcOut then mcOut = {}; self._mcCurveOut = mcOut end
                    local mcPool = self._mcCurvePool
                    if not mcPool then mcPool = {}; self._mcCurvePool = mcPool end
                    local smooth = Chart.SubdivideMonotoneCubic(run, 3, 0, plotH, mcOut, mcPool)
                    if type(smooth) == "table" and #smooth >= 2 then
                        if drawArea then
                            local runSpanX = math.max(0, (smooth[#smooth].x or 0) - (smooth[1].x or 0))
                            local runCols = math.min(180, math.max(16, math.floor(runSpanX / 2)))
                            areaIdx = paintSmoothAreaFill(
                                self.curvePlot, self._curveAreaStrips, smooth,
                                plotW, plotH, 0, lineCol, lineCol, areaTopAlpha, false, areaIdx, runCols
                            )
                        end
                        for k = 2, #smooth do
                            local p0, p1 = smooth[k - 1], smooth[k]
                            segIdx = segIdx + 1
                            local glow, line = getCurvePair(segIdx)
                            if glow and line then
                                applySmoothLine(glow, 5.2, r, g, b, glowAlpha)
                                glow:SetStartPoint("BOTTOMLEFT", self.curvePlot, p0.x, p0.y)
                                glow:SetEndPoint("BOTTOMLEFT", self.curvePlot, p1.x, p1.y)
                                glow:Show()

                                applySmoothLine(line, 2.3, r, g, b, a)
                                line:SetStartPoint("BOTTOMLEFT", self.curvePlot, p0.x, p0.y)
                                line:SetEndPoint("BOTTOMLEFT", self.curvePlot, p1.x, p1.y)
                                line:Show()
                            end
                        end
                    end
                end
            end
        end

        -- Quantity mode: Combined Overall Listed Bars (left Y-axis) + Quantity Line (dual-scaled right Y-axis when needed)
        if not isMoney then
            local liveCtx, qty24ByHour, _, qty24Count, last24 = self:_getLiveSupplyContext()
            if self._window == "last" and ((qty24Count or 0) == 0 or not qty24ByHour) then
                self._curveLo, self._curveHi = 0, 1
                self.curveTitle:SetText("Last 24h Quantity (no data)")
                setColor(self.curveTitle, p.textSecondary)
                return
            end
            local barVals = {}
            local lineVals = {}
            local barCount, lineCount = 0, 0
            local barHiRaw = nil
            local lineLoRaw, lineHiRaw = nil, nil

            local barKind = ((qty24Count or 0) >= 1 and qty24ByHour) and "qty24" or "avg30"
            local lineKind = (barKind == "qty24") and "avg30" or "avg30"
            local hasDistinctPosts = false
            if barKind == "avg30" and overall.isStacked and hm.hourly then
                for hIdx = 0, 23, stepHours do
                    local slot = is12 and mergeTwoHourCell(hm.hourly[hIdx], hm.hourly[hIdx + 1], overall.avgPrice) or hm.hourly[hIdx]
                    if slot and slot.avgAuctions ~= nil and slot.avgQty ~= nil and math.floor(slot.avgAuctions + 0.5) ~= math.floor(slot.avgQty + 0.5) then
                        hasDistinctPosts = true
                        break
                    end
                end
                if hasDistinctPosts then lineKind = "posts" end
            end

            for hIdx = 0, 23, stepHours do
                local bv = nil
                if barKind == "qty24" then
                    if is12 then
                        local q0 = finiteNum(qty24ByHour[hIdx])
                        local q1 = finiteNum(qty24ByHour[hIdx + 1])
                        if q0 and q1 then bv = (q0 + q1) * 0.5 else bv = q0 or q1 end
                    else
                        bv = finiteNum(qty24ByHour[hIdx])
                    end
                elseif hm.hourly then
                    local slot = is12 and mergeTwoHourCell(hm.hourly[hIdx], hm.hourly[hIdx + 1], overall.avgPrice) or hm.hourly[hIdx]
                    bv = slot and finiteNum(slot.avgQty) or nil
                end
                if bv ~= nil and bv >= 0 then
                    barVals[hIdx] = bv
                    barHiRaw = math.max(barHiRaw or 0, bv)
                    barCount = barCount + 1
                end

                local lv = nil
                if lineKind == "posts" and hm.hourly then
                    local slot = is12 and mergeTwoHourCell(hm.hourly[hIdx], hm.hourly[hIdx + 1], overall.avgPrice) or hm.hourly[hIdx]
                    lv = slot and finiteNum(slot.avgAuctions) or nil
                else
                    lv = finiteNum(self:_getCurvePointValue(hIdx, last24))
                end
                if lv ~= nil and lv >= 0 then
                    lineVals[hIdx] = lv
                    lineLoRaw = math.min(lineLoRaw or lv, lv)
                    lineHiRaw = math.max(lineHiRaw or lv, lv)
                    lineCount = lineCount + 1
                end
            end

            local refAvgQty = finiteNum(overall.avgQty)
            if lineKind == "avg30" and refAvgQty and refAvgQty > 0 then
                lineLoRaw = math.min(lineLoRaw or refAvgQty, refAvgQty)
                lineHiRaw = math.max(lineHiRaw or refAvgQty, refAvgQty)
            end

            if barCount == 0 and lineCount == 0 then
                self._curveLo, self._curveHi = 0, 1
                self.curveTitle:SetText((self._window == "last") and "Last 24h Quantity (no data)" or "Quantity (no data)")
                setColor(self.curveTitle, p.textSecondary)
                return
            end

            -- Include liveCtx.qty in barHiRaw whenever curveLiveDot will render (both qty24 and avg30 modes)
            if liveCtx and liveCtx.qty ~= nil then
                local lq = finiteNum(liveCtx.qty)
                if lq and lq >= 0 then
                    barHiRaw = math.max(barHiRaw or 0, lq)
                end
            end

            local isDualAxis = (barCount > 0 and lineCount > 0 and barKind ~= lineKind
                and barHiRaw and barHiRaw > 0 and lineHiRaw and lineHiRaw > 0
                and (math.max(barHiRaw, lineHiRaw) / math.min(barHiRaw, lineHiRaw) >= 2.0))

            local barYLo, barYHi, yTicks, yStep
            local lineYLo, lineYHi, lineTicks
            if isDualAxis then
                barYLo, barYHi, yTicks, yStep = computeNiceYAxis(0, barHiRaw, plotH, false, QTY_AXIS_OPTS)
                if barYLo > 0 then barYLo = 0 end
                lineYLo, lineYHi, lineTicks = computeNiceYAxis(lineLoRaw, lineHiRaw, plotH, false, QTY_AXIS_OPTS)
            else
                local combHi = math.max(barHiRaw or 0, lineHiRaw or 0, 1)
                local yLo, yHi
                yLo, yHi, yTicks, yStep = computeNiceYAxis(0, combHi, plotH, false, QTY_AXIS_OPTS)
                if yLo > 0 then yLo = 0 end
                barYLo, barYHi = yLo, yHi
                lineYLo, lineYHi, lineTicks = yLo, yHi, yTicks
            end

            local barRange = math.max(1e-6, barYHi - barYLo)
            local lineRange = math.max(1e-6, lineYHi - lineYLo)
            self._curveLo, self._curveHi = lineYLo, lineYHi
            self._curveBarLo, self._curveBarHi = barYLo, barYHi
            self._curveLineLo, self._curveLineHi = lineYLo, lineYHi
            self._curveDualAxis = isDualAxis
            self._curveBarKind = barKind
            self._curveLineKind = lineKind
            self._curveBarVals = barVals
            self._curveLineVals = lineVals

            drawLeftYAxis(yTicks, barYLo, barRange, yStep, false)

            -- Title with concise color legend
            if barKind == "qty24" then
                if self._compact then
                    self.curveTitle:SetText("Listed (24h) Bars vs 30d Avg Qty")
                else
                    self.curveTitle:SetText(string.format("%sBars:|r Listed (24h)  %sLine:|r 30d Avg Qty%s",
                        palHex("hexBlue", p, "5aa9ff"), palHex("hexWarning", p, "ff9230"),
                        isDualAxis and " (2-axis)" or ""))
                end
            elseif lineKind == "posts" then
                self.curveTitle:SetText("Bars: 30d Avg Listed | Line: Avg Posts")
            else
                self.curveTitle:SetText("24h Quantity Curve")
            end
            setColor(self.curveTitle, p.textSecondary)

            -- Right axis ticks (dual-axis mode) OR weekly avg line + label (single-axis mode)
            if isDualAxis then
                local rCol = (p.mode == "light") and { 0.620, 0.294, 0.000, 1.0 } or p.accentOrange
                local rTicks = {}
                if type(lineTicks) == "table" and #lineTicks > 0 then
                    if #lineTicks <= 3 then
                        for i = 1, #lineTicks do rTicks[i] = lineTicks[i] end
                    else
                        rTicks[1] = lineTicks[1]
                        rTicks[2] = lineTicks[math.ceil(#lineTicks / 2)]
                        rTicks[3] = lineTicks[#lineTicks]
                    end
                else
                    rTicks[1], rTicks[2] = lineYLo, lineYHi
                end
                local seenRTxt = {}
                local slotIdx = 0
                for i = 1, #rTicks do
                    local tv = rTicks[i]
                    local txt = formatCompactQty(tv)
                    if not seenRTxt[txt] then
                        seenRTxt[txt] = true
                        slotIdx = slotIdx + 1
                        local rl = self._curveRightYLabels[slotIdx]
                        if rl then
                            local frac = clamp01((tv - lineYLo) / lineRange)
                            local yPos = math.max(5, math.min(plotH - 5, frac * plotH))
                            rl:ClearAllPoints()
                            rl:SetPoint("LEFT", self.curvePlot, "BOTTOMRIGHT", 6, yPos)
                            rl:SetWidth(math.max(40, self._avgColW or 80))
                            rl:SetText(txt)
                            setColor(rl, rCol)
                            rl:Show()
                        end
                    end
                end
            elseif refAvgQty and refAvgQty >= lineYLo and refAvgQty <= lineYHi then
                local avgY = clamp01((refAvgQty - lineYLo) / lineRange) * plotH
                self.curveAvgLine:ClearAllPoints()
                self.curveAvgLine:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", 0, avgY)
                self.curveAvgLine:SetSize(plotW, 1)
                local ac = p.accentGreen
                self.curveAvgLine:SetColorTexture(ac[1], ac[2], ac[3], 0.72)
                self.curveAvgLine:Show()

                self.curveAvgLabel:ClearAllPoints()
                self.curveAvgLabel:SetPoint("LEFT", self.curvePlot, "BOTTOMRIGHT", 6, math.max(5, math.min(plotH - 5, avgY)))
                self.curveAvgLabel:SetWidth(math.max(40, self._avgColW or 80))
                self.curveAvgLabel:SetText("Avg " .. formatCompactQty(refAvgQty))
                setColor(self.curveAvgLabel, p.textSecondary)
                self.curveAvgLabel:Show()
            end

            -- 1. Render background vertical bars for Overall Listed Items
            local _, nowH = nowIsoDowAndHour(self._nowOverride, hm)
            local nowBucket = is12 and (math.floor(nowH / 2) * 2) or nowH
            local slotW = is12 and (plotW / 12) or (plotW / 24)
            local barW = math.max(2, math.floor(slotW - (is12 and 4 or 2)))
            local bc = p.accentBlue
            for hIdx = 0, 23, stepHours do
                local bv = barVals[hIdx]
                local bar = self._curveBars and self._curveBars[hIdx]
                if bar and bv ~= nil and bv >= 0 then
                    local bh = math.max(1, clamp01((bv - barYLo) / barRange) * plotH)
                    local cx = is12 and ((math.floor(hIdx / 2) + 0.5) * slotW) or ((hIdx + 0.5) * slotW)
                    bar:ClearAllPoints()
                    bar:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", cx - barW * 0.5, 0)
                    bar:SetSize(barW, bh)
                    local ba = (hIdx == nowBucket) and ((p.mode == "light") and 0.50 or 0.58) or ((p.mode == "light") and 0.28 or 0.34)
                    bar:SetColorTexture(bc[1], bc[2], bc[3], ba)
                    bar:Show()
                end
            end

            -- 2. Render crisp contrasting foreground line for Quantity (30d Avg Qty or Avg Posts)
            if lineCount > 0 then
                drawSmoothRuns(lineVals, lineYLo, lineRange, p.accentOrange, false)
            end

            -- 3. Live listed dot aligned with current hour on the Listed Bars axis
            if liveCtx and liveCtx.qty ~= nil and self.curveLiveDot then
                local lq = finiteNum(liveCtx.qty)
                if lq and lq >= 0 then
                    local lx = is12 and ((math.floor(nowH / 2) + 0.5) * (plotW / 12)) or ((nowH + 0.5) * (plotW / 24))
                    local ly = clamp01((lq - barYLo) / barRange) * plotH
                    local dc = liveCtx.isAbsent and p.accentRed or p.accentOrange
                    self.curveLiveDot:ClearAllPoints()
                    self.curveLiveDot:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", lx - 3.5, ly - 3.5)
                    self.curveLiveDot:SetVertexColor(dc[1], dc[2], dc[3], 1.0)
                    self.curveLiveDot:Show()
                end
            end
            return
        end

        -- Price modes (Average Price / Min Price): 30d Avg smooth curve or Last 24h smooth curve
        local vals = {}
        local lo, hi = nil, nil
        local count = 0
        local last24 = (self._window == "last") and select(5, self:_getLiveSupplyContext()) or nil
        for hIdx = 0, 23, stepHours do
            local v = finiteNum(self:_getCurvePointValue(hIdx, last24))
            if v ~= nil then
                vals[hIdx] = v
                lo = math.min(lo or v, v)
                hi = math.max(hi or v, v)
                count = count + 1
            end
        end

        local refAvg = finiteNum(overall.avgPrice)
        if refAvg and refAvg > 0 then
            lo = math.min(lo or refAvg, refAvg)
            hi = math.max(hi or refAvg, refAvg)
        end

        if self._window == "last" then
            self.curveTitle:SetText((count > 0) and "Last 24h Price Curve" or "Last 24h Price (no data)")
        else
            self.curveTitle:SetText((self._metric == "min") and "24h Min Price Curve" or "24h Average Price Curve")
        end
        setColor(self.curveTitle, p.textSecondary)

        if count == 0 then
            self._curveLo, self._curveHi = 0, 1
            return
        end

        local yLo, yHi, yTicks, yStep = computeNiceYAxis(lo, hi, plotH, true)
        self._curveLo, self._curveHi = yLo, yHi
        self._curveLineLo, self._curveLineHi = yLo, yHi
        local range = math.max(1e-6, yHi - yLo)

        drawLeftYAxis(yTicks, yLo, range, yStep, true)

        if refAvg and refAvg >= yLo and refAvg <= yHi then
            local avgY = clamp01((refAvg - yLo) / range) * plotH
            self.curveAvgLine:ClearAllPoints()
            self.curveAvgLine:SetPoint("BOTTOMLEFT", self.curvePlot, "BOTTOMLEFT", 0, avgY)
            self.curveAvgLine:SetSize(plotW, 1)
            local ac = p.accentGreen
            self.curveAvgLine:SetColorTexture(ac[1], ac[2], ac[3], 0.72)
            self.curveAvgLine:Show()

            self.curveAvgLabel:ClearAllPoints()
            self.curveAvgLabel:SetPoint("LEFT", self.curvePlot, "BOTTOMRIGHT", 6, math.max(5, math.min(plotH - 5, avgY)))
            self.curveAvgLabel:SetWidth(math.max(40, self._avgColW or 80))
            self.curveAvgLabel:SetText("Avg " .. formatAxisMoney(refAvg, yStep, p))
            setColor(self.curveAvgLabel, p.textSecondary)
            self.curveAvgLabel:Show()
        end

        drawSmoothRuns(vals, yLo, range, p.accentBlue, true)
    end

    function drawer:_renderEmpty(p)
        local h = H()
        local hasSnaps = (h and h.HasSnapshots and h.HasSnapshots()) or (h and h.app and h.app.snapshotExtension ~= nil)
        local meta = h and h.Pricing and h.Pricing.GetSnapshotMeta and h.Pricing.GetSnapshotMeta(self._econOverride)
        if meta ~= nil then
            self.emptyText:SetText("No hourly history recorded for this item yet")
        elseif not hasSnaps then
            self.emptyText:SetText("Live AH mode: scan the Auction House to build local price history.")
        else
            self.emptyText:SetText("No hourly snapshot data loaded for this economy yet.")
        end
        setColor(self.emptyText, p.textSecondary)

        local fbSeries = buildFallbackSeries(self._fallbackQuickLook)
        local emptyW = math.max(160, (self._innerW or 400))
        local emptyH = math.max(80, (self._emptyH or 180))
        if fbSeries and emptyH >= 130 then
            self.emptyText:ClearAllPoints()
            self.emptyText:SetPoint("TOPLEFT", self.emptyFrame, "TOPLEFT", 4, -4)
            self.emptyText:SetPoint("TOPRIGHT", self.emptyFrame, "TOPRIGHT", -4, -4)
            local fbH = math.max(100, emptyH - 28)
            if not self.fallbackChart then
                self.fallbackChart = Chart.CreateLineChart(self.emptyFrame, emptyW, fbH, {
                    title = "Recent Price History (Fallback)",
                })
            end
            self.fallbackChart:ClearAllPoints()
            self.fallbackChart:SetPoint("TOPLEFT", self.emptyFrame, "TOPLEFT", 0, -24)
            self.fallbackChart:Layout(emptyW, fbH, true)
            self.fallbackChart:SetData(fbSeries, { title = "Recent Price History (Fallback)" })
            self.fallbackChart:Show()
        else
            if self.fallbackChart then self.fallbackChart:Hide() end
            self.emptyText:ClearAllPoints()
            self.emptyText:SetPoint("CENTER", self.emptyFrame, "CENTER", 0, 0)
            self.emptyText:SetWidth(math.max(120, emptyW - 24))
        end
    end

    function drawer:_redraw()
        self._dirty = false
        self._liveSupplyCtxCache = nil
        local p = fullPalette()
        self:_renderBanner(p)
        self:_renderControls(p)
        local hasData = (self._heatmap ~= nil)
        self.controls:SetShown(hasData or (self.deepAnalysisBtn ~= nil) or (self.closeBtn ~= nil))
        self.metricTrack:SetShown(hasData)
        self.resTrack:SetShown(hasData)
        if self.windowTrack then self.windowTrack:SetShown(hasData) end
        self.legend:SetShown(hasData and not self._hideLegendNarrow)
        self.liveStrip:SetShown(hasData and not self._compact)
        self.matrixFrame:SetShown(hasData)
        self.curveFrame:SetShown(hasData and self._showCurve)
        self.emptyFrame:SetShown(not hasData)

        if hasData then
            self:_renderLiveStrip(p)
            self:_renderMatrix(p)
            if self._showCurve then
                self:_renderCurve(p)
            end
            if self._hoverDow and self._hoverHour ~= nil then
                self:SimulateHover(self._hoverDow, self._hoverHour)
            elseif self._curveHoverHour ~= nil then
                self:SimulateCurveHover(self._curveHoverHour)
            end
        else
            hideRing(self.nowRing)
            hideRing(self.hoverRing)
            if self._hoverCellAnchor then self._hoverCellAnchor:Hide() end
            self.colHighlight:Hide()
            self:_renderEmpty(p)
        end
    end

    function drawer:Layout(w, h, skipRedraw)
        w = math.max(260, tonumber(w) or (self.GetWidth and self:GetWidth()) or initW)
        h = math.max(160, tonumber(h) or (self.GetHeight and self:GetHeight()) or initH)
        local sameSize = (self._lastW == w and self._lastH == h)
        if not sameSize then
            self._lastW = w
            self._lastH = h
            self:SetSize(w, h)

            local padX = self._compact and 10 or 14
            local padTop = self._compact and 8 or 10
            local innerW = math.max(200, w - padX * 2)
            self._innerW = innerW

            -- Banner (38px)
            self.banner:ClearAllPoints()
            self.banner:SetPoint("TOPLEFT", self, "TOPLEFT", padX, -padTop)
            self.banner:SetSize(innerW, 38)

            -- Controls (28px)
            local ctrlY = padTop + 38 + 6
            self.controls:ClearAllPoints()
            self.controls:SetPoint("TOPLEFT", self, "TOPLEFT", padX, -ctrlY)
            self.controls:SetSize(innerW, 28)
            local rightBtnsW = (self.closeBtn and 22 or 0)
                + (self.deepAnalysisBtn and (112 + (self.closeBtn and 6 or 0)) or 0)
            local leftCtrlW = (self.metricTrack:GetWidth() or 180)
                + (self._compact and 4 or 8) + (self.resTrack:GetWidth() or 80)
                + (self._compact and 4 or 8) + (self.windowTrack and self.windowTrack:GetWidth() or 110)
            self._hideLegendNarrow = (innerW - leftCtrlW - rightBtnsW) < 144

            -- Live Strip (22px, shown only when not compact) & Matrix/Curve vertical budget
            local bodyTop
            if self._compact then
                self.liveStrip:Hide()
                bodyTop = ctrlY + 28 + 6
            else
                local liveY = ctrlY + 28 + 4
                self.liveStrip:ClearAllPoints()
                self.liveStrip:SetPoint("TOPLEFT", self, "TOPLEFT", padX, -liveY)
                self.liveStrip:SetSize(innerW, 22)
                bodyTop = liveY + 22 + 6
            end
            local bodyH = math.max(100, h - bodyTop - padTop)
            local curveH = self._showCurve and math.min(124, math.max(88, math.floor(bodyH * 0.38))) or 0
            local gapMC = self._showCurve and 8 or 0
            local matrixH = math.max(84, bodyH - curveH - gapMC)
            if self._showCurve and (matrixH + gapMC + curveH) > bodyH then
                local avail = math.max(100, bodyH - gapMC)
                curveH = math.max(56, math.min(curveH, math.floor(avail * 0.46)))
                matrixH = math.max(56, avail - curveH)
            end
            if not self._showCurve then
                matrixH = math.min(bodyH, self._compact and 148 or 196)
            end

            local dayColW = self._compact and 34 or 52
            local avgColW = self._compact and 72 or 90
            local gridLeft = dayColW + 6
            local gridW = math.max(96, innerW - gridLeft - avgColW - 8)
            local headerH = 18
            local gridH = math.max(56, matrixH - headerH - 2)
            self._dayColW = dayColW
            self._avgColW = avgColW
            self._gridW = gridW
            self._gridH = gridH

            self.matrixFrame:ClearAllPoints()
            self.matrixFrame:SetPoint("TOPLEFT", self, "TOPLEFT", padX, -bodyTop)
            self.matrixFrame:SetSize(innerW, matrixH)

            self.gridArea:ClearAllPoints()
            self.gridArea:SetPoint("TOPLEFT", self.matrixFrame, "TOPLEFT", gridLeft, -headerH)
            self.gridArea:SetSize(gridW, gridH)

            self.dayAvgHeader:ClearAllPoints()
            self.dayAvgHeader:SetPoint("TOPRIGHT", self.matrixFrame, "TOPRIGHT", 0, -2)
            self.dayAvgHeader:SetWidth(avgColW)

            local rowH = gridH / 7
            for dow = 1, 7 do
                local yTop = headerH + (dow - 1) * rowH
                local dl = self.dayLabels[dow]
                dl:ClearAllPoints()
                dl:SetPoint("RIGHT", self.matrixFrame, "TOPLEFT", dayColW, -(yTop + rowH * 0.5))
                dl:SetWidth(dayColW)

                local al = self.dayAvgLabels[dow]
                al:ClearAllPoints()
                al:SetPoint("RIGHT", self.matrixFrame, "TOPRIGHT", 0, -(yTop + rowH * 0.5))
                al:SetWidth(avgColW)

                if dow >= 6 and self.weekendBgs[dow] then
                    local wbg = self.weekendBgs[dow]
                    wbg:ClearAllPoints()
                    wbg:SetPoint("TOPLEFT", self.matrixFrame, "TOPLEFT", 0, -yTop)
                    wbg:SetSize(innerW, math.max(2, rowH - 1))
                end
            end

            -- Curve aligned 1:1 with matrix columns (same gridLeft & gridW)
            if self._showCurve then
                local curveTop = bodyTop + matrixH + gapMC
                local curveTitleH = 18
                local curvePlotH = math.max(56, curveH - curveTitleH - 6)
                self._curvePlotH = curvePlotH
                self.curveFrame:ClearAllPoints()
                self.curveFrame:SetPoint("TOPLEFT", self, "TOPLEFT", padX, -curveTop)
                self.curveFrame:SetSize(innerW, curveH)

                self.curveTitle:ClearAllPoints()
                self.curveTitle:SetPoint("TOPLEFT", self.curveFrame, "TOPLEFT", gridLeft, -1)
                self.curveTitle:SetWidth(math.max(60, math.floor(gridW * 0.46)))
                self.curveTitle:SetWordWrap(false)

                self.curveHoverReadout:ClearAllPoints()
                self.curveHoverReadout:SetPoint("TOPRIGHT", self.curveFrame, "TOPLEFT", gridLeft + gridW, -1)
                self.curveHoverReadout:SetWidth(math.max(60, math.floor(gridW * 0.52)))
                self.curveHoverReadout:SetWordWrap(false)

                self.curvePlot:ClearAllPoints()
                self.curvePlot:SetPoint("TOPLEFT", self.curveFrame, "TOPLEFT", gridLeft, -curveTitleH)
                self.curvePlot:SetSize(gridW, curvePlotH)
            end

            -- Empty frame occupies body space
            self._emptyH = bodyH
            self.emptyFrame:ClearAllPoints()
            self.emptyFrame:SetPoint("TOPLEFT", self, "TOPLEFT", padX, -bodyTop)
            self.emptyFrame:SetSize(innerW, bodyH)
            self._dirty = true
        end

        if not skipRedraw and (not sameSize or self._dirty) then
            self:_redraw()
        end
    end

    function drawer:SetItem(itemID, heatmap, fallbackQuickLook, econOverride)
        self._itemID = itemID
        self._heatmap = (type(heatmap) == "table" and type(heatmap.cells) == "table") and heatmap or nil
        self._fallbackQuickLook = fallbackQuickLook
        self._econOverride = econOverride
        self._liveSupplyCtxCache = nil
        self._hoverDow = nil
        self._hoverHour = nil
        self._curveHoverHour = nil
        hideRing(self.hoverRing)
        if self._hoverCellAnchor then self._hoverCellAnchor:Hide() end
        self.colHighlight:Hide()
        self:_highlightCurveHour(nil)
        self:_redraw()
    end

    function drawer:SetMetric(mode)
        local m = (type(mode) == "string") and mode:lower() or "avg"
        if m == "quantity" or m == "qty" then m = "supply" end
        if m ~= "avg" and m ~= "min" and m ~= "supply" then m = "avg" end
        self._metric = m
        self:_redraw()
    end

    function drawer:SetResolution(res)
        local r = (res == "12x2h") and "12x2h" or "24h"
        self._resolution = r
        self:_redraw()
    end

    function drawer:SetWindow(win)
        local w = (type(win) == "string") and win:lower() or "30d"
        if w == "last" or w == "last24h" or w == "24h" then
            w = "last"
        else
            w = "30d"
        end
        self._window = w
        self:_redraw()
    end

    function drawer:ApplyTheme(deferRedraw)
        local p = fullPalette()
        applySurface(self, p, self._strokeKey or "border", self._studioAccent or "gold")
        if self.fallbackChart and self.fallbackChart.ApplyTheme then
            self.fallbackChart:ApplyTheme()
        end
        if self._deferThemeRedraw or deferRedraw == true then return end
        if self.IsVisible and not self:IsVisible() then
            self._dirtyThemeRedraw = true
            return
        end
        self._dirtyThemeRedraw = nil
        self:_redraw()
    end

    function drawer:Clear()
        self._itemID = nil
        self._heatmap = nil
        self._fallbackQuickLook = nil
        self._econOverride = nil
        self._liveSupplyCtxCache = nil
        self:SimulateHover(nil, nil)
        self:SimulateCurveHover(nil)
        if self.fallbackChart then
            self.fallbackChart:Clear()
            self.fallbackChart:Hide()
        end
        self:_redraw()
    end

    if drawer.HookScript then
        drawer:HookScript("OnShow", function()
            if drawer._dirtyThemeRedraw then
                drawer._dirtyThemeRedraw = nil
                if not drawer._deferThemeRedraw then
                    drawer:ApplyTheme()
                end
            end
        end)
    end
    local h = H()
    if h and h.Theme then
        if h.Theme.RegisterWidget then
            h.Theme.RegisterWidget(drawer, function() drawer:ApplyTheme() end)
        else
            if h.Theme.OnModeChanged then
                h.Theme.OnModeChanged(function() drawer:ApplyTheme() end)
            end
            if h.Theme.OnSkinChanged then
                h.Theme.OnSkinChanged(function() drawer:ApplyTheme() end)
            end
        end
        if h.Theme.OnCurrencyChanged then
            h.Theme.OnCurrencyChanged(function()
                if drawer._deferThemeRedraw or (drawer.IsVisible and not drawer:IsVisible()) then
                    drawer._dirtyThemeRedraw = true
                    return
                end
                drawer:_redraw()
            end)
        end
    end

    drawer:Layout(initW, initH, opts.skipInitialRedraw == true)
    return drawer
end

-- Weak-keyed 24-bar RGBA cache keyed by strip24h (never mutates caller/Pricing tables).
local heatStripBarCache = setmetatable({}, { __mode = "k" })

function Chart.CreateHeatStrip24h(parent, opts)
    opts = opts or {}
    local height = math.max(2, tonumber(opts.height) or 4)
    local showNowTick = (opts.showNowTick ~= false)

    local frame = CreateFrame("Frame", nil, parent)
    frame:SetHeight(height)
    frame:Hide()

    local segments = {}
    for h = 0, 23 do
        local seg = frame:CreateTexture(nil, "ARTWORK", nil, 0)
        seg:Hide()
        segments[h] = seg
    end

    local nowTick = frame:CreateTexture(nil, "OVERLAY", nil, 2)
    nowTick:Hide()

    local strip = {
        frame = frame,
        segments = segments,
        nowTick = nowTick,
        _height = height,
        _showNowTick = showNowTick,
        _width = nil,
        _laidOutWidth = nil,
        _laidOutNowHour = nil,
        _data = nil,
        _nowHour = nil,
        _pal = nil,
        _updatedAt = nil,
        _hasLiveOverlay = nil,
        _segsShown = false,
    }

    function strip:Bind(strip24h, pal, nowHour)
        if type(strip24h) ~= "table" or type(strip24h.hourly) ~= "table" then
            self:Clear()
            return
        end
        if nowHour == nil and self._showNowTick then
            local h = H()
            local pricing = h and h.Pricing
            if pricing and type(pricing.ResolveDowHour) == "function" then
                local _, resolvedHour = pricing.ResolveDowHour(nil, strip24h)
                nowHour = resolvedHour
            else
                local _, resolvedHour = nowIsoDowAndHour(nil, strip24h)
                nowHour = resolvedHour
            end
        end
        local palKey = pal
        if palKey == nil then
            local h = H()
            local theme = h and h.Theme
            palKey = (theme and theme.GetActivePalette and theme.GetActivePalette())
                or (theme and theme.GetMode and theme.GetMode())
                or "dark"
        end
        local updatedAt = strip24h.updatedAt
        local hasLive = strip24h.hasLiveOverlay
        if self._data == strip24h and self._pal == palKey and self._nowHour == nowHour
            and self._updatedAt == updatedAt and self._hasLiveOverlay == hasLive then
            return
        end
        local hourChanged = (self._nowHour ~= nowHour)
        self._data = strip24h
        self._pal = palKey
        self._nowHour = nowHour
        self._updatedAt = updatedAt
        self._hasLiveOverlay = hasLive

        local p = (type(pal) == "table" and pal._isFull) and pal or fullPalette(pal)
        local barKey = (p.mode or "dark") .. "|" .. tostring(p.skin or "standard")
        local avgP = strip24h.avgPrice
        local medP = strip24h.medianPrice
        local hourly = strip24h.hourly
        local altBg = p.cardAltBg
        local byStrip = heatStripBarCache[strip24h]
        local cached = byStrip and byStrip[barKey]
        local rgba
        if cached
            and cached.updatedAt == updatedAt
            and cached.hasLive == hasLive
            and cached.avgPrice == avgP
            and cached.medianPrice == medP
            and cached.hourly == hourly
            and cached.altBg == altBg then
            rgba = cached.rgba
        else
            local refPrice = tonumber(avgP)
            if not refPrice or refPrice <= 0 then
                refPrice = tonumber(medP)
            end
            if not refPrice or refPrice <= 0 then
                local sum, n = 0, 0
                for h = 0, 23 do
                    local raw = hourly[h]
                    local v = (type(raw) == "table") and tonumber(raw.avgPrice) or tonumber(raw)
                    if v and v > 0 then sum, n = sum + v, n + 1 end
                end
                if n > 0 then refPrice = sum / n end
            end
            rgba = (cached and cached.rgba) or {}
            for h = 0, 23 do
                local raw = hourly[h]
                local v = (type(raw) == "table") and tonumber(raw.avgPrice) or tonumber(raw)
                local pct
                if v and v > 0 and refPrice and refPrice > 0 then
                    pct = ((v - refPrice) / refPrice) * 100
                else
                    pct = nil
                end
                local r, g, b, a = Chart.HeatmapCellColor(pct, "avg", p, false, nil)
                local idx = h * 4
                rgba[idx + 1] = r
                rgba[idx + 2] = g
                rgba[idx + 3] = b
                rgba[idx + 4] = a
            end
            if not byStrip then
                byStrip = {}
                heatStripBarCache[strip24h] = byStrip
            end
            if not cached then
                cached = {}
                byStrip[barKey] = cached
            end
            cached.rgba = rgba
            cached.updatedAt = updatedAt
            cached.hasLive = hasLive
            cached.avgPrice = avgP
            cached.medianPrice = medP
            cached.hourly = hourly
            cached.altBg = altBg
        end

        local segs = self.segments
        local showSegs = not self._segsShown
        for h = 0, 23 do
            local idx = h * 4
            local seg = segs[h]
            seg:SetColorTexture(rgba[idx + 1], rgba[idx + 2], rgba[idx + 3], rgba[idx + 4])
            if showSegs then seg:Show() end
        end
        self._segsShown = true

        if self._showNowTick and type(nowHour) == "number" and nowHour >= 0 and nowHour <= 23 then
            if p.mode == "light" then
                self.nowTick:SetColorTexture(0.000, 0.478, 0.169, 1.0)
            else
                self.nowTick:SetColorTexture(1.000, 1.000, 1.000, 0.95)
            end
            self.nowTick:Show()
        else
            self.nowTick:Hide()
        end

        self.frame:Show()
        if self._width then
            local effHour = (self._showNowTick and type(nowHour) == "number" and nowHour >= 0 and nowHour <= 23)
                and math.floor(nowHour) or nil
            if self._laidOutWidth ~= self._width or (hourChanged and self._laidOutNowHour ~= effHour) then
                self:Layout(self._width)
            end
        end
    end

    function strip:Layout(width)
        width = math.max(24, tonumber(width) or self._width or 48)
        local nowHour = (self._showNowTick and type(self._nowHour) == "number" and self._nowHour >= 0 and self._nowHour <= 23 and self._data)
            and math.floor(self._nowHour) or nil
        if self._laidOutWidth == width and self._laidOutNowHour == nowHour then
            self._width = width
            return
        end
        self._width = width
        if self._laidOutWidth ~= width then
            self.frame:SetSize(width, self._height)
            for h = 0, 23 do
                local x0 = math.floor(h * width / 24)
                local x1 = math.floor((h + 1) * width / 24)
                local segW = math.max(1, x1 - x0)
                local seg = self.segments[h]
                seg:ClearAllPoints()
                seg:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", x0, 0)
                seg:SetSize(segW, self._height)
            end
            self._laidOutWidth = width
        end
        if nowHour ~= nil then
            local x0 = math.floor(nowHour * width / 24)
            local x1 = math.floor((nowHour + 1) * width / 24)
            local tickW = math.max(1, math.min(2, x1 - x0))
            local cx = x0 + math.floor(math.max(0, (x1 - x0 - tickW)) / 2)
            self.nowTick:ClearAllPoints()
            self.nowTick:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", cx, -1)
            self.nowTick:SetSize(tickW, self._height + 2)
            self.nowTick:Show()
        else
            self.nowTick:Hide()
        end
        self._laidOutNowHour = nowHour
    end

    function strip:Clear()
        self._data = nil
        self._pal = nil
        self._nowHour = nil
        self._updatedAt = nil
        self._hasLiveOverlay = nil
        self._segsShown = false
        self._laidOutWidth = nil
        self._laidOutNowHour = nil
        for h = 0, 23 do
            self.segments[h]:Hide()
        end
        self.nowTick:Hide()
        self.frame:Hide()
    end

    return strip
end
