-- Bloomberg TV Multi-Pane Workstation Dashboard (Pure ASCII Lua 5.1)
-- 3-column broadcast desk: Stage Canvas + Headlines | Spotlight + Most Active + Timing | Stocks Ticker Rail.
-- Zero OnUpdate scripts, zero runtime frame allocations on redraw, pure ASCII, skin & dark/light aware.
local addonName, ns = ...

local UI = {}
UI._instances = setmetatable({}, { __mode = "k" })
ns.DashboardBloomberg = UI

local registeredCurrencyReg = nil
local registeredWatchlistReg = nil

local function onBloombergCurrencyChanged()
    for v in pairs(UI._instances) do
        if v and type(v._OnCurrencyChanged) == "function" then
            v:_OnCurrencyChanged()
        end
    end
end

local function onBloombergWatchlistChanged()
    for v in pairs(UI._instances) do
        if v and type(v._OnWatchlistChanged) == "function" then
            v:_OnWatchlistChanged()
        end
    end
end

function UI.Invalidate(clearModelCache)
    if clearModelCache == true and ns.DashboardBloombergModel and type(ns.DashboardBloombergModel.InvalidateCache) == "function" then
        ns.DashboardBloombergModel.InvalidateCache()
    end
    for v in pairs(UI._instances) do
        if v and type(v.Invalidate) == "function" then
            v:Invalidate(false)
        end
    end
end

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local unpack = unpack or table.unpack

local C = {
    AUTO_ROTATE_SEC = 12,
    RAIL_ROTATE_SEC = 8,
    RAIL_STAGGER_SEC = 0.05,
    RAIL_OUT_DUR_SEC = 0.18,
    RAIL_IN_DUR_SEC = 0.22,
    MAX_STAGE_PTS = 40,
    MAX_STAGE_CURVE_SEGS = 160,
    MAX_STAGE_AREA_STRIPS = 384,
    MAX_REF_DOTS = 36,
    MAX_X_LABELS = 7,
    MAX_NEWS_ROWS = 10,
    MAX_SPOT_SEGS = 30,
    MAX_SPOT_CURVE_SEGS = 120,
    MAX_SPOT_AREA_STRIPS = 160,
    MAX_SPOT_BASE = 24,
    MAX_SPOT_X_LABELS = 5,
    MAX_ACT_ROWS = 5,
    MAX_RAIL_TILES = 5,
    RAIL_VISIBLE_TILES = 5,
    RAIL_TILE_GAP = 6,
    MAX_RAIL_SEGS = 16,
    MAX_RAIL_CURVE_SEGS = 64,
    MAX_RAIL_BASE = 12,
    MAX_RAIL_VDIV = 6,
    RAIL_FOOTER_H = 48,
    RANGE_DAYS = { ["24h"] = 1, ["7d"] = 7, ["14d"] = 14, ["30d"] = 30 },
    SLIDE_BADGES = {
        vol_price    = "PRICE & VOL",
        wealth       = "NET WORTH",
        profit       = "AH PROFIT",
        craft_spread = "CRAFT SPREAD",
    },
    NEWS_BADGES = {
        costs  = "COSTS",
        deals  = "BUY ZONE",
        sales  = "SALES",
        movers = "WATCH",
    },
    APPLE_ROOT = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\apple\\",
    BLOOMBERG_ROOT = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\bloomberg\\",
}

local STUDIO_PAL = {
    scratchBot = { 0, 0, 0, 1 },
    scratchTop = { 0, 0, 0, 1 },
    scratchFb  = { 0, 0, 0, 1 },

    defAmber       = { 1.000, 0.600, 0.180, 1.00 },
    defGreen       = { 0.190, 0.820, 0.350, 1.00 },
    defRed         = { 1.000, 0.320, 0.300, 1.00 },
    defFrameBorder = { 0.720, 0.560, 0.220, 1.00 },
    defCardAlt     = { 0.060, 0.080, 0.100, 1.00 },
    defSep         = { 1.000, 1.000, 1.000, 0.14 },

    lightAmberText   = { 0.560, 0.220, 0.000, 1.00 }, -- #8F3800
    lightGreenText   = { 0.000, 0.408, 0.141, 1.00 }, -- #006824
    lightBlueText    = { 0.000, 0.384, 0.800, 1.00 }, -- #0062CC (matches UI_Theme pal.textBlue)
    darkRedText      = { 1.000, 0.451, 0.467, 1.00 }, -- #FF7377 (WCAG AA >= 4.9:1 on 0.18a red badge over dark card)
    lightAmberDot    = { 0.560, 0.220, 0.000, 0.96 },
    darkAmberDot     = { 0.960, 0.620, 0.200, 0.96 },
    darkAmberCallout = { 0.960, 0.639, 0.259, 1.00 },
    darkHeadInk      = { 1.000, 1.000, 1.000, 0.98 },
    darkWhiteInk     = { 1.000, 1.000, 1.000, 1.00 },
    lightHeadInk     = { 0.080, 0.110, 0.160, 1.00 },
    darkBulletInk    = { 0.900, 0.920, 0.960, 0.96 },

    footerLightBot   = { 0.895, 0.920, 0.958, 0.88 },
    footerLightTop   = { 0.945, 0.962, 0.985, 0.78 },
    footerLightFb    = { 0.920, 0.941, 0.972, 0.83 },
    footerLightSep   = { 0.840, 0.410, 0.040, 0.45 },
    footerLightBrand = { 0.080, 0.110, 0.160, 1.00 },
    footerLightTime  = { 0.280, 0.340, 0.440, 0.95 },
    footerDarkBot    = { 0.015, 0.022, 0.036, 0.92 },
    footerDarkTop    = { 0.032, 0.046, 0.072, 0.80 },
    footerDarkFb     = { 0.024, 0.034, 0.054, 0.86 },
    footerDarkSep    = { 0.941, 0.518, 0.125, 0.55 },
    footerDarkBrand  = { 1.000, 1.000, 1.000, 0.98 },
    footerDarkTime   = { 0.660, 0.720, 0.800, 0.92 },
    footerBaronBrand = { 0.980, 0.950, 0.880, 0.98 },

    railGlassDarkBot  = { 0.420, 0.210, 0.040, 0.26 },
    railGlassDarkTop  = { 0.680, 0.340, 0.065, 0.36 },
    railGlassDarkFb   = { 0.550, 0.275, 0.052, 0.31 },
    railEdgeDark      = { 0.960, 0.580, 0.180, 0.38 },
    railGlassLightBot = { 0.960, 0.855, 0.720, 0.42 },
    railGlassLightTop = { 0.990, 0.905, 0.790, 0.50 },
    railGlassLightFb  = { 0.975, 0.880, 0.755, 0.46 },
    railEdgeLight     = { 0.820, 0.420, 0.060, 0.34 },
    railGlassBaronBot = { 0.380, 0.195, 0.045, 0.28 },
    railGlassBaronTop = { 0.560, 0.285, 0.065, 0.36 },
    railGlassBaronFb  = { 0.470, 0.240, 0.055, 0.32 },

    spotGlassDarkBot  = { 0.039, 0.133, 0.275, 0.68 },
    spotGlassDarkTop  = { 0.078, 0.227, 0.431, 0.76 },
    spotGlassDarkFb   = { 0.059, 0.180, 0.353, 0.72 },
    spotGlassLightBot = { 0.855, 0.918, 0.980, 0.82 },
    spotGlassLightTop = { 0.918, 0.956, 0.995, 0.88 },
    spotGlassLightFb  = { 0.886, 0.937, 0.988, 0.85 },
    spotGlassBaronBot = { 0.042, 0.135, 0.268, 0.56 },
    spotGlassBaronTop = { 0.078, 0.220, 0.410, 0.64 },
    spotGlassBaronFb  = { 0.060, 0.178, 0.339, 0.60 },
    spotStatDark      = { 0.816, 0.871, 0.937, 0.96 },

    tilePlateDark     = { 0.020, 0.024, 0.032, 0.94 },
    tilePlateDarkSel  = { 0.032, 0.038, 0.050, 0.96 },
    tilePlateLight    = { 0.985, 0.990, 0.996, 0.96 },
    tilePlateLightSel = { 1.000, 1.000, 1.000, 0.99 },
    tilePlateBaron    = { 0.022, 0.026, 0.034, 0.92 },
    tilePlateBaronSel = { 0.036, 0.042, 0.052, 0.95 },

    tileEdgeSelLight  = { 0.760, 0.360, 0.040, 0.62 },
    tileEdgeSelDark   = { 0.960, 0.720, 0.340, 0.68 },
    tileEdgeLightTop  = { 0.120, 0.180, 0.280, 0.18 },
    tileEdgeLightSide = { 0.120, 0.180, 0.280, 0.18 },
    tileEdgeDarkTop   = { 1.000, 1.000, 1.000, 0.14 },
    tileEdgeDarkSide  = { 1.000, 1.000, 1.000, 0.09 },
    tileSelBarDark    = { 1.000, 0.740, 0.300, 0.98 },
    tileSelBarLight   = { 0.840, 0.410, 0.040, 0.96 },

    wellDarkBot       = { 0.016, 0.020, 0.028, 0.96 },
    wellDarkTop       = { 0.024, 0.028, 0.038, 0.94 },
    wellDarkFb        = { 0.020, 0.024, 0.032, 0.95 },
    wellDarkEdgeTop   = { 0.720, 0.800, 0.920, 0.24 },
    wellDarkEdgeSide  = { 0.640, 0.740, 0.860, 0.18 },
    wellLightBot      = { 0.975, 0.982, 0.992, 0.92 },
    wellLightTop      = { 0.995, 0.998, 1.000, 0.95 },
    wellLightFb       = { 0.985, 0.990, 0.996, 0.94 },
    wellLightEdge     = { 0.100, 0.200, 0.360, 0.20 },
    wellBaronBot      = { 0.018, 0.022, 0.030, 0.94 },
    wellBaronTop      = { 0.028, 0.032, 0.042, 0.92 },
    wellBaronFb       = { 0.023, 0.027, 0.036, 0.93 },

    sparkVDivLight  = { 0.220, 0.300, 0.420, 0.48 },
    sparkVDivDark   = { 0.900, 0.930, 0.980, 0.68 },
    sparkBaseLight  = { 0.280, 0.340, 0.440, 0.36 },
    sparkBaseDark   = { 0.720, 0.760, 0.840, 0.42 },
    sparkPriorLight = { 0.200, 0.250, 0.340, 0.92 },
    sparkPriorDark  = { 0.960, 0.970, 0.990, 0.95 },

    tileNameLight  = { 0.080, 0.110, 0.160, 1.00 },
    tileNameDark   = { 0.957, 0.969, 0.988, 1.00 },
    tilePriceLight = { 0.051, 0.071, 0.102, 1.00 },
    tilePriceDark  = { 1.000, 1.000, 1.000, 1.00 },
    tilePctLight   = { 0.220, 0.270, 0.360, 0.95 },
    tilePctDark    = { 0.880, 0.910, 0.960, 0.95 },

    pillDarkFill  = { 0.028, 0.038, 0.058, 0.78 },
    pillDarkEdge  = { 0.720, 0.800, 0.920, 0.30 },
    pillDarkText  = { 0.880, 0.920, 0.970, 0.96 },
    pillLightFill = { 0.920, 0.942, 0.972, 0.90 },
    pillLightEdge = { 0.120, 0.200, 0.340, 0.24 },
    pillLightText = { 0.140, 0.200, 0.300, 0.96 },

    timingDivDark  = { 0.800, 0.860, 0.940, 0.42 },
    timingDivLight = { 0.120, 0.200, 0.340, 0.32 },

    chyronBarDark  = { 0.941, 0.518, 0.125, 0.96 },
    chyronBarLight = { 0.840, 0.410, 0.040, 0.92 },
    kpiDivDark     = { 0.720, 0.820, 0.950, 0.26 },
    kpiDivLight    = { 0.120, 0.200, 0.340, 0.26 },

    bannerDarkBot  = { 0.024, 0.036, 0.060, 0.58 },
    bannerDarkTop  = { 0.064, 0.096, 0.148, 0.72 },
    bannerDarkFb   = { 0.044, 0.066, 0.104, 0.65 },
    bannerDarkSep  = { 0.620, 0.760, 0.920, 0.24 },
    bannerLightBot = { 0.915, 0.938, 0.970, 0.80 },
    bannerLightTop = { 0.985, 0.992, 1.000, 0.88 },
    bannerLightFb  = { 0.950, 0.965, 0.985, 0.84 },
    bannerLightSep = { 0.100, 0.180, 0.300, 0.18 },

    stripLightBot = { 0.900, 0.930, 0.970, 0.84 },
    stripLightTop = { 0.950, 0.970, 0.990, 0.78 },
    stripLightFb  = { 0.920, 0.950, 0.980, 0.81 },
    stripDarkBot  = { 0.030, 0.040, 0.070, 0.56 },
    stripDarkTop  = { 0.070, 0.100, 0.150, 0.66 },
    stripDarkFb   = { 0.050, 0.070, 0.110, 0.61 },

    bbBgLight  = { 0.800, 0.360, 0.020, 0.95 },
    bbBgDark   = { 0.950, 0.560, 0.080, 0.95 },
    bbInkLight = { 1.000, 1.000, 1.000, 1.00 },
    bbInkDark  = { 0.050, 0.050, 0.070, 1.00 },

    btnAccBgLight      = { 0.80, 0.36, 0.02, 0.94 },
    btnAccBgDark       = { 0.95, 0.56, 0.10, 0.94 },
    btnAccBrdLight     = { 0.96, 0.62, 0.18, 0.95 },
    btnAccBrdDark      = { 1.00, 0.78, 0.34, 0.95 },
    btnBaronDefFb      = { 0.83, 0.64, 0.24, 0.88 },
    btnBaronDefAlt     = { 0.06, 0.14, 0.10, 0.92 },
    btnBaronActBgLight = { 0.14, 0.38, 0.24, 0.92 },
    btnBaronActBgDark  = { 0.09, 0.32, 0.20, 0.94 },
    btnBaronActInkDark = { 0.98, 0.96, 0.90, 1.00 },
    btnActBgLight      = { 0.12, 0.14, 0.18, 0.16 },
    btnActBgDark       = { 0.18, 0.24, 0.34, 0.92 },
    btnLightHoverBg    = { 0.88, 0.90, 0.94, 0.96 },
    btnLightBg         = { 0.94, 0.95, 0.97, 0.94 },
    btnDarkHoverBg     = { 0.14, 0.17, 0.22, 0.94 },
    btnDarkBg          = { 0.09, 0.11, 0.15, 0.90 },
    btnDefBorder       = { 1.00, 1.00, 1.00, 0.18 },
}

local H = {}
local Builders = {}
local Render = {}

---------------------------------------------------------------------------------------------------
-- Core Safe Utilities
---------------------------------------------------------------------------------------------------
function H.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function H.isSecret(v)
    return (_G.issecretvalue and _G.issecretvalue(v))
        or (type(v) == "table" and _G.issecrettable and _G.issecrettable(v))
end

function H.safeNum(v, fallback)
    if H.isSecret(v) then return fallback end
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return fallback end
    return n
end

function H.getPalette()
    local T = ns.Theme
    if T and T.GetActivePalette then
        local pal = T.GetActivePalette()
        if type(pal) == "table" then return pal end
    end
    return {
        mode = "dark",
        cardBg = { 0.14, 0.15, 0.17, 0.96 },
        cardAltBg = { 0.09, 0.10, 0.12, 0.96 },
        border = { 1, 1, 1, 0.14 },
        separator = { 1, 1, 1, 0.14 },
        glassSep = { 1, 1, 1, 0.14 },
        text = { 0.96, 0.96, 0.98, 1 },
        textSecondary = { 0.72, 0.74, 0.78, 1 },
        textMuted = { 0.56, 0.58, 0.63, 1 },
        accentBlue = { 0.20, 0.60, 1.00, 1 },
        accentGreen = { 0.19, 0.82, 0.35, 1 },
        accentOrange = { 1.00, 0.60, 0.18, 1 },
        accentRed = { 1.00, 0.32, 0.30, 1 },
        accentPurple = { 0.78, 0.42, 0.96, 1 },
        gold = { 1.00, 0.82, 0.20, 1 },
        glassHover = { 1, 1, 1, 0.07 },
        pillTrack = { 1, 1, 1, 0.09 },
        pillThumb = { 1, 1, 1, 0.18 },
    }
end

function H.setTextColor(fs, col, aOverride)
    if not (fs and fs.SetTextColor and type(col) == "table") then return end
    fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, aOverride or col[4] or 1)
end

function H.applyFont(fs, size, weight)
    if not fs then return end
    local T = ns.Theme
    if T and T.ApplyFont then
        T.ApplyFont(fs, size or 12, weight or "regular")
    elseif fs.SetFont then
        fs:SetFont(_G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size or 12, "")
    end
end

function H.makeFS(parent, size, weight, justifyH)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetJustifyH(justifyH or "LEFT")
    fs:SetWordWrap(false)
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    H.applyFont(fs, size or 12, weight or "regular")
    return fs
end

function H.asset(key, fallbackFile)
    local T = ns.Theme
    if T and T.ASSETS and T.ASSETS[key] then return T.ASSETS[key] end
    return C.APPLE_ROOT .. (fallbackFile or key)
end

function H.formatThousandsInt(n)
    local v = H.safeNum(n, 0) or 0
    local av = floor(abs(v) + 0.5)
    local s = tostring(av)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (v < 0 and av > 0) and ("-" .. out) or out
end

function H.formatCopper(copper, signed, marketDir)
    local T = ns.Theme
    if T and type(T.HasEffectiveCurrencyOverride) == "function" and T.HasEffectiveCurrencyOverride("overview_goblintv")
        and type(T.FormatCurrency) == "function" then
        return T.FormatCurrency(copper, { section = "overview_goblintv", signed = signed, marketDir = marketDir })
    end
    local v = H.safeNum(copper, 0) or 0
    local av = floor(abs(v) + 0.5)
    local neg = (v < 0 and av > 0)
    local pfx = neg and "-" or ((signed and av > 0) and "+" or "")
    if av >= 10000000 then
        local rg = floor(av / 10000 + 0.5)
        return format("%s%sg", pfx, H.formatThousandsInt(rg))
    elseif av >= 10000 then
        local totS = floor(av / 100 + 0.5)
        local rg = floor(totS / 100)
        local rs = totS % 100
        if rg >= 1000 then
            local rg2 = floor(av / 10000 + 0.5)
            return format("%s%sg", pfx, H.formatThousandsInt(rg2))
        end
        return (rs > 0) and format("%s%dg %ds", pfx, rg, rs) or format("%s%dg", pfx, rg)
    elseif av >= 1000 then
        local totS = floor(av / 100 + 0.5)
        if totS >= 100 then
            return format("%s1g", pfx)
        end
        return format("%s%ds", pfx, totS)
    elseif av >= 100 then
        local s = floor(av / 100)
        local c = av % 100
        return (c > 0) and format("%s%ds %dc", pfx, s, c) or format("%s%ds", pfx, s)
    end
    return format("%s%dc", pfx, av)
end

function H.formatAxisCopper(copper, signed)
    local v = H.safeNum(copper, 0) or 0
    local av = floor(abs(v) + 0.5)
    local neg = (v < 0 and av > 0)
    local pfx = neg and "-" or ((signed and av > 0) and "+" or "")
    local g = av / 10000
    if g >= 999500 then
        local mStr = (g < 9950000) and format("%.1f", g / 1000000):gsub("%.0$", "") or tostring(floor(g / 1000000 + 0.5))
        return pfx .. mStr .. "M g"
    elseif g >= 9999.5 then
        local kStr = (g < 99950) and format("%.1f", g / 1000):gsub("%.0$", "") or tostring(floor(g / 1000 + 0.5))
        return pfx .. kStr .. "k g"
    elseif av >= 10000000 then
        return pfx .. H.formatThousandsInt(floor(g + 0.5)) .. "g"
    elseif av >= 10000 then
        local totS = floor(av / 100 + 0.5)
        local gi = floor(totS / 100)
        local si = totS % 100
        if gi >= 1000 then
            return pfx .. H.formatThousandsInt(floor(g + 0.5)) .. "g"
        end
        return (si > 0) and format("%s%dg %ds", pfx, gi, si) or format("%s%dg", pfx, gi)
    elseif av >= 1000 then
        local totS = floor(av / 100 + 0.5)
        if totS >= 100 then return format("%s1g", pfx) end
        return format("%s%ds", pfx, totS)
    elseif av >= 100 then
        local si = floor(av / 100)
        local ci = av % 100
        return (ci > 0) and format("%s%ds %dc", pfx, si, ci) or format("%s%ds", pfx, si)
    end
    return format("%s%dc", pfx, av)
end

local gradColA, gradColB, gradColorFactory
local checkedThemeGradFn, themeGradCached
local function themeGradSupportsCache(fn)
    if type(fn) ~= "function" then return false end
    if checkedThemeGradFn ~= fn then
        checkedThemeGradFn = fn
        local ok, res = pcall(fn, { SetColorTexture = function() end }, "VERTICAL", { 1, 1, 1, 1 }, { 1, 1, 1, 1 })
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

function H.applyVerticalGradient(tex, botCol, topCol, fallbackCol)
    if not tex then return false end
    local T = ns.Theme
    local tGrad = T and T.SetGradientFill
    local useThemeGrad = themeGradSupportsCache(tGrad)
    local cc = _G.CreateColor
    local texGradFn = tex.SetGradient or tex.SetGradientAlpha or false
    local activeFn = (useThemeGrad and tGrad)
        or (tex.SetGradient and cc and tex.SetGradient)
        or tex.SetGradientAlpha
        or false
    local br, bg, bb, ba = botCol[1] or 1, botCol[2] or 1, botCol[3] or 1, (botCol[4] ~= nil) and botCol[4] or 1
    local tr, tg, tb, ta = topCol[1] or 1, topCol[2] or 1, topCol[3] or 1, (topCol[4] ~= nil) and topCol[4] or 1
    if tex._mmGradSig ~= nil and tex._mmGradFn == activeFn and tex._mmGradTexFn == texGradFn and tex._mmGradCC == cc
        and tex._mmG1 == br and tex._mmG2 == bg and tex._mmG3 == bb and tex._mmG4 == ba
        and tex._mmG5 == tr and tex._mmG6 == tg and tex._mmG7 == tb and tex._mmG8 == ta then
        return tex._mmGradOk
    end
    local applied = false
    local handled = false
    if useThemeGrad then
        -- Theme.SetGradientFill("VERTICAL", c1, c2) expects c1=TOP, c2=BOTTOM
        local ok, res = pcall(tGrad, tex, "VERTICAL", topCol, botCol, fallbackCol)
        if ok and type(res) == "boolean" then
            applied = res
            handled = true
        end
    end
    if not handled then
        if tex.SetGradient and cc then
            tex:SetColorTexture(1, 1, 1, 1)
            if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
            local c1, c2 = getGradientColors(br, bg, bb, ba, tr, tg, tb, ta)
            local ok = c1 and c2 and pcall(tex.SetGradient, tex, "VERTICAL", c1, c2)
            if ok then applied = true end
        elseif tex.SetGradientAlpha then
            tex:SetColorTexture(1, 1, 1, 1)
            if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
            local ok = pcall(tex.SetGradientAlpha, tex, "VERTICAL", br, bg, bb, ba, tr, tg, tb, ta)
            if ok then applied = true end
        end
        if not applied then
            local fb = fallbackCol or topCol
            tex:SetColorTexture(fb[1] or 1, fb[2] or 1, fb[3] or 1, (fb[4] ~= nil) and fb[4] or 1)
            if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        end
    end
    tex._mmG1, tex._mmG2, tex._mmG3, tex._mmG4 = br, bg, bb, ba
    tex._mmG5, tex._mmG6, tex._mmG7, tex._mmG8 = tr, tg, tb, ta
    tex._mmGradFn, tex._mmGradTexFn, tex._mmGradCC, tex._mmGradOk = activeFn, texGradFn, cc, applied
    tex._mmGradSig = true
    return applied
end

H._mcClean = {}
H._mcCleanPool = {}
H._mcH = {}
H._mcD = {}
H._mcM = {}
H._mcOut = {}
H._mcOutPool = {}
H._rawPts = {}
H._rawPtsPool = {}
H._rawPts2 = {}
H._rawPts2Pool = {}
H._xCoords = {}
H._tVals = {}
H._chartThemeCache = {}

function H.putScratchPt(buf, pool, idx, x, y, v)
    local pt = pool[idx]
    if not pt then
        pt = { x = x, y = y, v = v }
        pool[idx] = pt
    else
        pt.x = x
        pt.y = y
        pt.v = v
    end
    buf[idx] = pt
end

function H.trimScratchBuf(buf, len)
    for i = len + 1, #buf do
        buf[i] = nil
    end
end

function H.emitCurvePt(out, pool, idx, x, y)
    if pool then
        H.putScratchPt(out, pool, idx, x, y)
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

function H.subdivideMonotoneCubic(points, stepsPerSeg, minY, maxY, outBuf, outPool)
    local out = type(outBuf) == "table" and outBuf or H._mcOut
    local pool = outPool or ((out == H._mcOut) and H._mcOutPool or nil)
    local GFC = ns.GoblinFinanceCharts
    if GFC and type(GFC.SmoothCurvePoints) == "function" then
        return GFC.SmoothCurvePoints(points, stepsPerSeg, minY, maxY, out, pool)
    end
    if type(points) ~= "table" then
        H.trimScratchBuf(out, 0)
        return out
    end
    if minY ~= nil and (type(minY) ~= "number" or minY ~= minY or minY == math.huge or minY == -math.huge) then minY = nil end
    if maxY ~= nil and (type(maxY) ~= "number" or maxY ~= maxY or maxY == math.huge or maxY == -math.huge) then maxY = nil end
    local clean, cleanPool = H._mcClean, H._mcCleanPool
    local cn = 0
    for i = 1, #points do
        local pt = points[i]
        if type(pt) == "table" then
            local px, py = tonumber(pt.x), tonumber(pt.y)
            if px and py and px == px and py == py
                and px ~= math.huge and px ~= -math.huge
                and py ~= math.huge and py ~= -math.huge then
                cn = cn + 1
                H.putScratchPt(clean, cleanPool, cn, px, py)
            end
        end
    end
    H.trimScratchBuf(clean, cn)
    if cn == 0 then
        H.trimScratchBuf(out, 0)
        return out
    end
    if cn <= 2 then
        for i = 1, cn do
            local cy = clean[i].y
            if minY ~= nil and cy < minY then cy = minY end
            if maxY ~= nil and cy > maxY then cy = maxY end
            H.emitCurvePt(out, pool, i, clean[i].x, cy)
        end
        H.trimScratchBuf(out, cn)
        return out
    end
    local steps = max(1, min(6, floor(tonumber(stepsPerSeg) or (cn <= 24 and 4 or 3))))
    local h, delta, m = H._mcH, H._mcD, H._mcM
    for i = 1, cn - 1 do
        local dx = clean[i + 1].x - clean[i].x
        h[i] = dx
        delta[i] = (dx > 1e-6) and ((clean[i + 1].y - clean[i].y) / dx) or 0
    end
    m[1], m[cn] = delta[1], delta[cn - 1]
    for i = 2, cn - 1 do
        local dp, dn = delta[i - 1], delta[i]
        if dp * dn <= 0 then
            m[i] = 0
        else
            local w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
            local denom = (w1 / dp) + (w2 / dn)
            m[i] = (abs(denom) > 1e-12) and ((w1 + w2) / denom) or 0
        end
    end
    for i = 1, cn - 1 do
        local d = delta[i]
        if abs(d) < 1e-9 then
            m[i], m[i + 1] = 0, 0
        else
            local a, b = m[i] / d, m[i + 1] / d
            if a < 0 then a = 0; m[i] = 0 end
            if b < 0 then b = 0; m[i + 1] = 0 end
            local sq = a * a + b * b
            if sq > 9 then
                local tau = 3 / math.sqrt(sq)
                m[i], m[i + 1] = tau * a * d, tau * b * d
            end
        end
    end
    local yFirst = clean[1].y
    if minY ~= nil and yFirst < minY then yFirst = minY end
    if maxY ~= nil and yFirst > maxY then yFirst = maxY end
    local outN = 1
    H.emitCurvePt(out, pool, 1, clean[1].x, yFirst)
    for i = 1, cn - 1 do
        local p0, p1, dx = clean[i], clean[i + 1], h[i]
        local y0, y1 = p0.y, p1.y
        local segLo, segHi = min(y0, y1), max(y0, y1)
        if dx <= 1e-6 then
            local cy = y1
            if minY ~= nil and cy < minY then cy = minY end
            if maxY ~= nil and cy > maxY then cy = maxY end
            outN = outN + 1
            H.emitCurvePt(out, pool, outN, p1.x, cy)
        else
            for s = 1, steps do
                local t = s / steps
                local t2 = t * t
                local t3 = t2 * t
                local sy = (2 * t3 - 3 * t2 + 1) * y0 + (t3 - 2 * t2 + t) * dx * m[i]
                    + (-2 * t3 + 3 * t2) * y1 + (t3 - t2) * dx * m[i + 1]
                sy = H.clamp(sy, segLo, segHi)
                if minY ~= nil and sy < minY then sy = minY end
                if maxY ~= nil and sy > maxY then sy = maxY end
                outN = outN + 1
                H.emitCurvePt(out, pool, outN, p0.x + t * dx, sy)
            end
        end
    end
    H.trimScratchBuf(out, outN)
    return out
end

function H.splitSegmentAtThreshold(x1, y1, x2, y2, thresholdY)
    local Chart = ns.Analytics and ns.Analytics.Chart
    if Chart and type(Chart.SplitSegmentAtThreshold) == "function" then
        return Chart.SplitSegmentAtThreshold(x1, y1, x2, y2, thresholdY)
    end
    local d1, d2 = y1 - thresholdY, y2 - thresholdY
    if d1 >= 0 and d2 >= 0 then return 1, x1, y1, x2, y2, true end
    if d1 < 0 and d2 < 0 then return 1, x1, y1, x2, y2, false end
    if abs(d1) < 1e-9 then return 1, x1, y1, x2, y2, (d2 >= 0) end
    if abs(d2) < 1e-9 then return 1, x1, y1, x2, y2, (d1 >= 0) end
    local t = d1 / (d1 - d2)
    local xc = x1 + (x2 - x1) * t
    return 2, x1, y1, xc, thresholdY, (d1 > 0), xc, thresholdY, x2, y2, (d2 > 0)
end

function H.computeXAxisIndices(n, plotWidth, minSpacing)
    local Chart = ns.Analytics and ns.Analytics.Chart
    if Chart and type(Chart.ComputeXAxisIndices) == "function" then
        return Chart.ComputeXAxisIndices(n, plotWidth, minSpacing)
    end
    n = floor(tonumber(n) or 0)
    if n <= 0 then return {} end
    if n == 1 then return { 1 } end
    local spacing = max(40, tonumber(minSpacing) or 64)
    local pw = max(1, tonumber(plotWidth) or 240)
    local maxLabels = max(2, min(C.MAX_X_LABELS, floor(pw / spacing) + 1))
    if n <= maxLabels then
        local all = {}
        for i = 1, n do all[i] = i end
        return all
    end
    local stride = max(1, ceil((n - 1) / (maxLabels - 1)))
    local indices = {}
    local idx = 1
    while idx < n do
        indices[#indices + 1] = idx
        idx = idx + stride
    end
    if #indices >= 2 then
        local pxGap = pw * (n - indices[#indices]) / max(1, n - 1)
        if pxGap < spacing * 0.72 then
            indices[#indices] = n
        else
            indices[#indices + 1] = n
        end
    elseif indices[#indices] ~= n then
        indices[#indices + 1] = n
    end
    return indices
end

function H.animationsDisabled()
    local T = ns.Theme
    return T and type(T.AnimationsDisabled) == "function" and T.AnimationsDisabled() == true
end

function H.isViewVisible(frame)
    if not frame then return false end
    if ns.app and ns.app._minimized == true then return false end
    if frame.IsVisible then return frame:IsVisible() == true end
    if frame.IsShown then return frame:IsShown() == true end
    return true
end

function H.attachAlphaEase(region, durationSec, fromAlpha, toAlpha)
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
        an:SetFromAlpha(fromAlpha or 0.0)
        an:SetToAlpha(toAlpha or 1.0)
        if an.SetSmoothing then an:SetSmoothing("OUT") end
    end
    local ctrl = { ag = ag, region = region, toAlpha = toAlpha or 1.0 }
    function ctrl:Play(instant)
        if self.ag and self.ag.Stop then self.ag:Stop() end
        if instant or H.animationsDisabled() then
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

function H.isRailHovered(ctx)
    local s = ctx and ctx.state
    if s and s.railHovered == true then return true end
    local rp = ctx and ctx.rail and ctx.rail.panel
    if rp and type(rp.IsMouseOver) == "function" then
        local ok, over = pcall(rp.IsMouseOver, rp)
        if ok and over == true then return true end
    end
    return false
end

function H.cancelRailAnim(ctx)
    local s = ctx and ctx.state
    local rp = ctx and ctx.rail
    if s then
        s.railAnimGen = (s.railAnimGen or 0) + 1
        s.railEmptyGen = nil
    end
    if not (rp and rp.tiles) then return end
    local clip = rp.tileClip or rp.body
    for i = 1, #rp.tiles do
        local tile = rp.tiles[i]
        if tile then
            if tile._outAg and tile._outAg.Stop then tile._outAg:Stop() end
            if tile._inAg and tile._inAg.Stop then tile._inAg:Stop() end
            if tile.SetAlpha then tile:SetAlpha(1.0) end
            if tile:IsShown() and tile._animTileH and clip then
                local sy = tile._animStrideY or (tile._animTileH + C.RAIL_TILE_GAP)
                tile:ClearAllPoints()
                tile:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, -((i - 1) * sy))
            end
        end
    end
end

function H.attachRailTileAnims(tile, idx, ctx)
    if not (tile and tile.CreateAnimationGroup) then return false end
    local outAg = tile:CreateAnimationGroup()
    local inAg = tile:CreateAnimationGroup()
    if not (outAg and inAg and outAg.CreateAnimation and inAg.CreateAnimation) then return false end
    if outAg.SetToFinalAlpha then outAg:SetToFinalAlpha(true) end
    if inAg.SetToFinalAlpha then inAg:SetToFinalAlpha(true) end

    local outTr = outAg:CreateAnimation("Translation")
    local outAl = outAg:CreateAnimation("Alpha")
    local inTr = inAg:CreateAnimation("Translation")
    local inAl = inAg:CreateAnimation("Alpha")
    if not (outTr and outTr.SetOffset and inTr and inTr.SetOffset and outAg.SetScript and inAg.SetScript) then
        return false
    end

    outTr:SetOrder(1)
    outTr:SetDuration(C.RAIL_OUT_DUR_SEC)
    if outTr.SetSmoothing then outTr:SetSmoothing("IN") end
    if outAl then
        outAl:SetOrder(1)
        outAl:SetDuration(C.RAIL_OUT_DUR_SEC - 0.02)
        outAl:SetFromAlpha(1.0)
        outAl:SetToAlpha(0.0)
        if outAl.SetSmoothing then outAl:SetSmoothing("IN") end
    end

    inTr:SetOrder(1)
    inTr:SetDuration(C.RAIL_IN_DUR_SEC)
    if inTr.SetSmoothing then inTr:SetSmoothing("OUT") end
    if inAl then
        inAl:SetOrder(1)
        inAl:SetDuration(C.RAIL_IN_DUR_SEC - 0.04)
        inAl:SetFromAlpha(0.0)
        inAl:SetToAlpha(1.0)
        if inAl.SetSmoothing then inAl:SetSmoothing("OUT") end
    end

    tile._outAg, tile._outTr, tile._outAl = outAg, outTr, outAl
    tile._inAg, tile._inTr, tile._inAl = inAg, inTr, inAl
    tile._canSlide = true

    outAg:SetScript("OnFinished", function()
        local s = ctx and ctx.state
        local rp = ctx and ctx.rail
        if not (s and rp) or tile._animGen ~= s.railAnimGen then return end
        local th = tile._animTileH or 78
        local sy = tile._animStrideY or (th + C.RAIL_TILE_GAP)
        local bw = tile._animBw or 200
        local vis = tile._animVis or C.RAIL_VISIBLE_TILES
        local slideDist = tile._animSlideDist or max(140, bw)
        local clip = rp.tileClip or rp.body
        Render.bindRailTile(ctx, idx, tile._animTargetOffset or s.railOffset or 0, bw, th, vis, H.getPalette())
        if tile._stock ~= nil then
            tile:ClearAllPoints()
            if H.animationsDisabled() then
                tile:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, -((idx - 1) * sy))
                if tile.SetAlpha then tile:SetAlpha(1.0) end
            else
                tile:SetPoint("TOPLEFT", clip, "TOPLEFT", slideDist, -((idx - 1) * sy))
                if tile.SetAlpha then tile:SetAlpha(0.0) end
                inTr:SetOffset(-slideDist, 0)
                if inTr.SetStartDelay then inTr:SetStartDelay(0) end
                if inAl and inAl.SetStartDelay then inAl:SetStartDelay(0) end
                inAg:Play()
            end
        else
            tile:ClearAllPoints()
            tile:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, -((idx - 1) * sy))
            if tile.SetAlpha then tile:SetAlpha(1.0) end
            tile:Hide()
            if s.railEmptyGen == tile._animGen and tile._isLastOutTile and rp.emptyFs then
                s.railEmptyGen = nil
                rp.emptyFs:Show()
            end
        end
    end)

    inAg:SetScript("OnFinished", function()
        local s = ctx and ctx.state
        local rp = ctx and ctx.rail
        if not (s and rp) or tile._animGen ~= s.railAnimGen then return end
        local sy = tile._animStrideY or ((tile._animTileH or 78) + C.RAIL_TILE_GAP)
        local clip = rp.tileClip or rp.body
        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, -((idx - 1) * sy))
        if tile.SetAlpha then tile:SetAlpha(1.0) end
    end)

    return true
end

function H.setButtonLabelPressed(btn, down)
    if not btn or btn._labelDown == down then return end
    if btn.IsProtected and btn:IsProtected() and _G.InCombatLockdown and _G.InCombatLockdown() then
        return
    end
    btn._labelDown = down
    local lfs = btn.label
    if not lfs then return end
    lfs:ClearAllPoints()
    if down then
        lfs:SetPoint("LEFT", btn, "LEFT", 4, -1)
        lfs:SetPoint("RIGHT", btn, "RIGHT", -2, -1)
    else
        lfs:SetPoint("LEFT", btn, "LEFT", 3, 0)
        lfs:SetPoint("RIGHT", btn, "RIGHT", -3, 0)
    end
end

function H.formatNaturalItemName(st)
    if type(st) ~= "table" then return "Item" end
    local raw = (type(st.name) == "string" and st.name ~= "") and st.name or tostring(st.shortName or "Item")
    local s = raw:gsub("^%s+", ""):gsub("%s+$", "")
    s = s:gsub("^[Rr]ecipe:%s*", "")
    s = s:gsub("^[Pp]attern:%s*", "")
    s = s:gsub("^[Pp]lans:%s*", "")
    s = s:gsub("^[Ss]chematic:%s*", "")
    s = s:gsub("^[Ff]ormula:%s*", "")
    return (s ~= "") and s or "Item"
end

function H.liftTooltip()
    if ns.Theme and type(ns.Theme.LiftTooltip) == "function" and _G.GameTooltip then
        pcall(ns.Theme.LiftTooltip, _G.GameTooltip)
    end
end

function H.attachTooltip(btn, titleOrFn, bodyOrFn)
    if not btn then return end
    local function onEnter(self)
        if not _G.GameTooltip then return end
        local title = (type(titleOrFn) == "function") and titleOrFn(self) or titleOrFn
        if not title or title == "" then return end
        local body = (type(bodyOrFn) == "function") and bodyOrFn(self) or bodyOrFn
        _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
        _G.GameTooltip:ClearLines()
        _G.GameTooltip:AddLine(tostring(title), 1, 0.82, 0.2)
        if body and body ~= "" then
            _G.GameTooltip:AddLine(tostring(body), 0.88, 0.90, 0.94, true)
        end
        H.liftTooltip()
        _G.GameTooltip:Show()
    end
    local function onLeave()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end
    if btn.HookScript then
        btn:HookScript("OnEnter", onEnter)
        btn:HookScript("OnLeave", onLeave)
    else
        local prevEnter = btn.GetScript and btn:GetScript("OnEnter")
        local prevLeave = btn.GetScript and btn:GetScript("OnLeave")
        btn:SetScript("OnEnter", function(self, ...)
            if prevEnter then prevEnter(self, ...) end
            onEnter(self)
        end)
        btn:SetScript("OnLeave", function(self, ...)
            if prevLeave then prevLeave(self, ...) end
            onLeave()
        end)
    end
end

function H.currencyColW(sectionKey, signed, minW, extraW, maxW)
    local w = minW or 66
    if ns.Theme and type(ns.Theme.GetCurrencyColumnWidth) == "function" then
        local cw = H.safeNum(ns.Theme.GetCurrencyColumnWidth(sectionKey or "overview_goblintv", signed == true), nil)
        if cw and cw > 0 then
            w = max(w, cw + (extraW or 0))
        end
    end
    if maxW and w > maxW then w = maxW end
    return floor(w + 0.5)
end

function H.measureFsWidth(fs, fallbackPx)
    if not fs then return fallbackPx or 0 end
    local w = nil
    if type(fs.GetUnboundedStringWidth) == "function" then
        w = H.safeNum(fs:GetUnboundedStringWidth(), nil)
    end
    if (w == nil or w <= 0) and type(fs.GetStringWidth) == "function" then
        w = H.safeNum(fs:GetStringWidth(), nil)
    end
    if w == nil or w < 0 then return fallbackPx or 0 end
    return w
end

H._compactCurrOpts = { section = "overview_goblintv", modeOverride = "no_copper" }

function H.fitCopperToWidth(fs, copper, signed, marketDir, maxW)
    local limW = max(24, floor(maxW or 60))
    local str = H.formatCopper(copper, signed, marketDir)
    fs:SetWidth(0)
    fs:SetText(str)
    local w = H.measureFsWidth(fs, #str * 7)
    if ceil(w) <= limW then
        return str, w
    end
    local T = ns.Theme
    if T and type(T.HasEffectiveCurrencyOverride) == "function"
        and T.HasEffectiveCurrencyOverride("overview_goblintv")
        and type(T.FormatCurrency) == "function" then
        local av = floor(abs(H.safeNum(copper, 0) or 0) + 0.5)
        if av >= 10000 then
            local opts = H._compactCurrOpts
            opts.signed = signed
            opts.marketDir = marketDir
            local noCop = T.FormatCurrency(copper, opts)
            if type(noCop) == "string" and noCop ~= "" and noCop ~= str then
                fs:SetText(noCop)
                local nw = H.measureFsWidth(fs, #noCop * 7)
                if ceil(nw) <= limW then
                    return noCop, nw
                end
            end
        end
    end
    local ax = H.formatAxisCopper(copper, signed)
    fs:SetText(ax)
    local aw = H.measureFsWidth(fs, #ax * 7)
    if ceil(aw) <= limW then
        return ax, aw
    end
    fs:SetText(str)
    return str, w
end

function H.fitTextToWidth(fs, text, maxW, minChars)
    local s = tostring(text or "")
    local limW = max(16, floor(maxW or 48))
    fs:SetWidth(0)
    fs:SetText(s)
    local w = H.measureFsWidth(fs, #s * 7)
    if ceil(w) <= limW then
        return s, min(limW, ceil(w) + 2)
    end
    local lo = max(4, minChars or 4)
    local hi = max(lo, #s - 1)
    local bestStr = H.truncateSafe(s, lo)
    fs:SetText(bestStr)
    local bestW = H.measureFsWidth(fs, #bestStr * 7)
    while lo <= hi do
        local mid = floor((lo + hi) * 0.5)
        local cand = H.truncateSafe(s, mid)
        fs:SetText(cand)
        local cw = H.measureFsWidth(fs, #cand * 7)
        if ceil(cw) <= limW then
            bestStr = cand
            bestW = cw
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    fs:SetText(bestStr)
    return bestStr, min(limW, ceil(bestW) + 2)
end

function H.truncateSafe(str, maxVisible)
    local s = tostring(str or "")
    local lim = max(4, floor(maxVisible or 60))
    if not s:find("|", 1, true) then
        if #s <= lim then return s end
        local trimmed = s:sub(1, lim - 3)
        local lastSpace = trimmed:match("^.*()%s")
        if lastSpace and lastSpace >= floor(lim * 0.65) then
            trimmed = trimmed:sub(1, lastSpace - 1)
        end
        return trimmed:gsub("[%s%-%(%.,;:]+$", "") .. "..."
    end
    local tokens = {}
    local totalVis = 0
    local i, len = 1, #s
    while i <= len do
        local ch = s:sub(i, i)
        if ch == "|" and i < len then
            local nxt = s:sub(i + 1, i + 1)
            if (nxt == "c" or nxt == "C") and i + 9 <= len then
                tokens[#tokens + 1] = { text = s:sub(i, i + 9), vis = 0, kind = "color_open" }
                i = i + 10
            elseif nxt == "r" or nxt == "R" then
                tokens[#tokens + 1] = { text = s:sub(i, i + 1), vis = 0, kind = "color_close" }
                i = i + 2
            elseif nxt == "T" then
                local _, closeEnd = s:find("|t", i + 2, true)
                if closeEnd then
                    tokens[#tokens + 1] = { text = s:sub(i, closeEnd), vis = 2, kind = "icon" }
                    totalVis = totalVis + 2
                    i = closeEnd + 1
                else
                    tokens[#tokens + 1] = { text = ch, vis = 1, kind = "char" }
                    totalVis = totalVis + 1
                    i = i + 1
                end
            elseif nxt == "|" then
                tokens[#tokens + 1] = { text = "||", vis = 1, kind = "char" }
                totalVis = totalVis + 1
                i = i + 2
            else
                tokens[#tokens + 1] = { text = ch, vis = 1, kind = "char" }
                totalVis = totalVis + 1
                i = i + 1
            end
        else
            tokens[#tokens + 1] = { text = ch, vis = 1, kind = "char" }
            totalVis = totalVis + 1
            i = i + 1
        end
    end
    if totalVis <= lim then return s end
    local budget = lim - 3
    local outParts = {}
    local usedVis = 0
    local openColors = 0
    local lastSpaceIdx, lastSpaceVis, lastSpaceColors = nil, 0, 0
    for k = 1, #tokens do
        local tok = tokens[k]
        if tok.vis > 0 and usedVis + tok.vis > budget then break end
        outParts[#outParts + 1] = tok.text
        usedVis = usedVis + tok.vis
        if tok.kind == "color_open" then
            openColors = openColors + 1
        elseif tok.kind == "color_close" and openColors > 0 then
            openColors = openColors - 1
        elseif tok.kind == "char" and tok.text:match("%s") then
            lastSpaceIdx = #outParts
            lastSpaceVis = usedVis
            lastSpaceColors = openColors
        end
    end
    if lastSpaceIdx and lastSpaceVis >= floor(lim * 0.65) then
        while #outParts >= lastSpaceIdx do
            outParts[#outParts] = nil
        end
        openColors = lastSpaceColors
    end
    while #outParts > 0 do
        local tail = outParts[#outParts]
        if tail:match("^[%s%-%(%.,;:]$") then
            outParts[#outParts] = nil
        elseif tail:match("^|[cC]%x%x%x%x%x%x%x%x$") then
            outParts[#outParts] = nil
            if openColors > 0 then openColors = openColors - 1 end
        else
            break
        end
    end
    if openColors > 0 then
        outParts[#outParts + 1] = "|r"
    end
    outParts[#outParts + 1] = "..."
    return table.concat(outParts)
end

function H.formatHeadlineTitle(story, availWidthPx, charPx)
    if type(story) ~= "table" then return "" end
    local id = tostring(story.id or "")
    if id == "tip:watchlist" then return "Star Watchlist items to pin them to the right ticker rail" end
    if id == "tip:crafts" then return "Craft items to track live reagent cost spikes" end
    if id == "tip:sales" then return "Collect AH mail to stream profit bars and top sales" end
    if id == "tip:scan" then return "Scan AH or enable Snapshots for 7x24 Best Buy/Sell windows" end
    if id == "empty_1" then return "Star Watchlist items or scan AH to populate live feeds" end

    local raw = tostring(story.title or story.headline or "")
    local out = raw
    local nm, dir, pct, avgStr, _, curStr = raw:match("^(.-) craft cost (up) ([%+%-]?[%d%.]+%%) %((.-) avg across (%d+) crafts %-> (.-) now%)$")
    if not nm then
        nm, dir, pct, avgStr, _, curStr = raw:match("^(.-) craft cost (down) ([%+%-]?[%d%.]+%%) %((.-) avg across (%d+) crafts %-> (.-) now%)$")
    end
    if nm then
        out = format("%s cost %s %s (%s -> %s)", nm, dir, pct, avgStr, curStr)
    else
        local dNm, dPct, dAvg, dNow = raw:match("^(.-) dipped ([%+%-]?[%d%.]+%%) below your (.-) avg buy %(now (.-), %d+ listed[^%)]*%).*$")
        if dNm then
            out = format("%s %s vs avg buy (%s -> %s)", dNm, dPct, dAvg, dNow)
        else
            local sNm, sPct, sAvg, sNow = raw:match("^(.-) spiked ([%+%-]?[%d%.]+%%) above your (.-) avg buy %(now (.-), %d+ listed[^%)]*%).*$")
            if sNm then
                out = format("%s %s vs avg buy (%s -> %s)", sNm, sPct, sAvg, sNow)
            else
                local aNm, aPct, aBase, aNow = raw:match("^(.-) dipped ([%+%-]?[%d%.]+%%) vs avg %((.-) %-> (.-), %d+ listed[^%)]*%).*$")
                if aNm then
                    out = format("%s %s vs avg (%s -> %s)", aNm, aPct, aBase, aNow)
                else
                    local vNm, vCur, vAvg, vPrice = raw:match("^(.-) supply surged to (%d+) listed %(avg (%d+)%) at (.+)$")
                    if vNm then
                        out = format("%s supply %s (avg %s) @ %s", vNm, vCur, vAvg, vPrice)
                    else
                        local deNm, deVal, ahVal, spVal = raw:match("^(.-) DE value (.-) beats AH buyout (.-) %((.-) spread%)$")
                        if deNm then
                            out = format("%s DE %s vs AH %s (%s)", deNm, deVal, ahVal, spVal)
                        end
                    end
                end
            end
        end
    end
    local pxPerChar = (type(charPx) == "number" and charPx > 0) and charPx or 6.2
    local maxChars = availWidthPx and max(28, floor(availWidthPx / pxPerChar)) or 60
    return H.truncateSafe(out, maxChars)
end

function H.formatPct(pct)
    local n = H.safeNum(pct, nil)
    if n == nil then return "0.0%" end
    local r = floor(abs(n) * 10 + 0.5)
    if r == 0 then return "0.0%" end
    if n > 0 then return format("+%.1f%%", r / 10) end
    return format("-%.1f%%", r / 10)
end

function H.deltaColor(val, pal, neutralKey)
    local n = H.safeNum(val, 0) or 0
    if n > 0.0001 then return pal.accentGreen or { 0.19, 0.82, 0.35, 1 } end
    if n < -0.0001 then return pal.accentRed or { 1.00, 0.32, 0.30, 1 } end
    return pal[neutralKey or "textSecondary"] or pal.textSecondary or pal.text
end

function H.resolveEconKey(override)
    local Model = ns.DashboardBloombergModel
    if Model and type(Model.ResolveEconKey) == "function" then
        local ok, ek = pcall(Model.ResolveEconKey, override)
        if ok and not H.isSecret(ek) and type(ek) == "string" and ek ~= "" then return ek end
    end
    local function isPlaceholder(s)
        if H.isSecret(s) or type(s) ~= "string" or s == "" then return true end
        local lo = s:lower()
        return lo == "auto" or lo == "tsm_alt" or lo == "region"
    end
    local req = (not isPlaceholder(override)) and override or nil
    if type(ns.ResolveEconKey) == "function" then
        local ok, ek = pcall(ns.ResolveEconKey, req)
        if ok and not isPlaceholder(ek) then return ek end
    end
    if req then return req end
    if ns.DetectActiveEconomy then
        local ok, ek = pcall(ns.DetectActiveEconomy)
        if ok and not isPlaceholder(ek) then return ek end
    end
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.CurrentCharAndEcon) == "function" then
        local ok, _, ek = pcall(Store.CurrentCharAndEcon)
        if ok and not isPlaceholder(ek) then return ek end
    end
    return "Normal-Horde"
end

function H.getGreeting(playerOverride)
    local safeOverride = (not H.isSecret(playerOverride) and type(playerOverride) == "string" and playerOverride ~= "")
        and playerOverride or nil
    local Brief = ns.DashboardBrief
    if Brief and type(Brief.GetGreeting) == "function" then
        local ok, g = pcall(Brief.GetGreeting, nil, safeOverride)
        if ok and not H.isSecret(g) and type(g) == "string" and g ~= "" then
            return g
        end
    end
    local nm = safeOverride or "Merchant"
    return "Market Desk, " .. nm
end

function H.resolveIcon(stock)
    if stock and stock.icon and not H.isSecret(stock.icon) then return stock.icon end
    local id = stock and H.safeNum(stock.itemID, 0) or 0
    if id > 0 then
        local Model = ns.Analytics and ns.Analytics.Model
        if Model and Model.ItemIcon then
            local ic = Model.ItemIcon(id)
            if ic and not H.isSecret(ic) then return ic end
        end
        if _G.C_Item and _G.C_Item.GetItemIconByID then
            local ok, ic = pcall(_G.C_Item.GetItemIconByID, id)
            if ok and ic and not H.isSecret(ic) then return ic end
        end
        if _G.GetItemIcon then
            local ok, ic = pcall(_G.GetItemIcon, id)
            if ok and ic and not H.isSecret(ic) then return ic end
        end
    end
    return H.asset("icon_coins", "icon_coins")
end

function H.setSegmentLine(seg, parent, x1, y1, x2, y2, thickness, col, alpha)
    if not seg then return end
    local r = (col and col[1]) or 1
    local g = (col and col[2]) or 1
    local b = (col and col[3]) or 1
    local a = alpha or (col and col[4]) or 1
    if seg._isLine and seg.SetStartPoint and seg.SetEndPoint then
        local thick = thickness or 2
        if seg._mmThick ~= thick then
            seg:SetThickness(thick)
            seg._mmThick = thick
        end
        if seg.SetTexture and seg.SetVertexColor then
            if not seg._mmSoftTexSet then
                seg:SetTexture(H.asset("line_soft", "line_soft"))
                seg._mmSoftTexSet = true
            end
            seg:SetVertexColor(r, g, b, a)
        elseif seg.SetColorTexture then
            seg:SetColorTexture(r, g, b, a)
        end
        seg:SetStartPoint("BOTTOMLEFT", parent, x1, y1)
        seg:SetEndPoint("BOTTOMLEFT", parent, x2, y2)
        seg:Show()
    else
        -- Texture fallback when CreateLine is unavailable (e.g. minimal perf harness)
        local cx = floor((x1 + x2) * 0.5 + 0.5)
        local cy = floor((y1 + y2) * 0.5 + 0.5)
        local w = max(2, floor(abs(x2 - x1) + 0.5))
        local h = max(2, floor(thickness or 2))
        seg:ClearAllPoints()
        seg:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", cx - floor(w * 0.5), cy - floor(h * 0.5))
        seg:SetSize(w, h)
        seg:SetColorTexture(r, g, b, a)
        seg:Show()
    end
end

function H.createLinePool(parent, count, layer, sublevel)
    local pool = { _layer = layer or "ARTWORK", _sublevel = sublevel or 2 }
    local canLine = (type(parent.CreateLine) == "function")
    for i = 1, count do
        local seg
        if canLine then
            seg = parent:CreateLine(nil, pool._layer, nil, pool._sublevel)
            seg._isLine = true
        else
            seg = parent:CreateTexture(nil, pool._layer, nil, pool._sublevel)
            seg._isLine = false
        end
        seg:Hide()
        pool[i] = seg
    end
    return pool
end

function H.createTexPool(parent, count, layer, sublevel)
    local pool = { _layer = layer or "BACKGROUND", _sublevel = sublevel or 3 }
    for i = 1, count do
        local tex = parent:CreateTexture(nil, pool._layer, nil, pool._sublevel)
        tex:Hide()
        pool[i] = tex
    end
    return pool
end

function H.getHoverColor(pal)
    pal = pal or H.getPalette()
    local isLight = (pal.mode == "light")
    local hv = pal.glassHover or (isLight and { 0.0, 0.0, 0.0, 0.06 } or { 1.0, 1.0, 1.0, 0.07 })
    if isLight then
        return 0.0, 0.0, 0.0, max(hv[4] or 0.06, 0.06)
    end
    return hv[1] or 1.0, hv[2] or 1.0, hv[3] or 1.0, hv[4] or 0.07
end

function H.getChartTheme(pal)
    pal = pal or H.getPalette()
    local T = ns.Theme
    local isLight = (pal.mode == "light")
    local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
    local skinKey = (T and T.GetSkin and T.GetSkin()) or "standard"
    local modeKey = isLight and "light" or "dark"
    if H._ctLastVal and H._ctLastPal == pal and H._ctLastSkin == skinKey
        and H._ctLastMode == modeKey and H._ctLastCustom == custom then
        return H._ctLastVal
    end
    local cacheKey = skinKey .. "|" .. modeKey .. (custom and "|c" or "|s")
    local cached = H._chartThemeCache[cacheKey]
    if cached and cached._palRef == pal then
        H._ctLastPal, H._ctLastSkin, H._ctLastMode, H._ctLastCustom, H._ctLastVal = pal, skinKey, modeKey, custom, cached
        return cached
    end
    local isCoolBaron = custom and (skinKey == "night_elf" or skinKey == "undead")
    local isWarmBaron = custom and not isCoolBaron
    local fb = pal.frameBorder or { 0.72, 0.56, 0.22, 1 }
    local cb = pal.cardBg or { 0.10, 0.12, 0.16, 1 }
    local gCol = pal.accentGreen or { 0.19, 0.82, 0.35, 1 }
    local rCol = pal.accentRed or { 1.00, 0.32, 0.30, 1 }

    local ar, ag, ab, aTop, aBot, amberCore, amberGlow, refDotCol, gridCol, yPillBg, volBarCol, volBotA, volTopA, volSepCol
    local signedTopA, signedBotA, signedGlowA, craftTopA, craftBotA

    if isWarmBaron then
        ar, ag, ab, aTop, aBot = 0.820, 0.520, 0.160, 0.48, 0.04
        amberCore = { 1.000, 0.965, 0.895, 0.98 }
        amberGlow = { 0.960, 0.640, 0.220, 0.28 }
        refDotCol = { 0.970, 0.780, 0.280, 0.88 }
        gridCol   = { fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.09 }
        yPillBg   = { (cb[1] or 0.10) * 0.35, (cb[2] or 0.12) * 0.35, (cb[3] or 0.16) * 0.35, 0.72 }
        volBarCol = { 0.84, 0.62, 0.24 }
        volBotA, volTopA = 0.22, 0.54
        volSepCol = { fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.28 }
        signedTopA, signedBotA, signedGlowA = 0.42, 0.04, 0.22
        craftTopA, craftBotA = 0.36, 0.03
    elseif isCoolBaron then
        ar, ag, ab, aTop, aBot = 0.760, 0.490, 0.185, 0.46, 0.04
        amberCore = { 0.965, 0.976, 1.000, 0.98 }
        amberGlow = { 0.880, 0.620, 0.280, 0.24 }
        refDotCol = { 0.920, 0.720, 0.300, 0.84 }
        gridCol   = { fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.09 }
        yPillBg   = { (cb[1] or 0.10) * 0.35, (cb[2] or 0.12) * 0.35, (cb[3] or 0.16) * 0.35, 0.72 }
        volBarCol = { 0.42, 0.76, 0.94 }
        volBotA, volTopA = 0.22, 0.54
        volSepCol = { fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.28 }
        signedTopA, signedBotA, signedGlowA = 0.40, 0.04, 0.22
        craftTopA, craftBotA = 0.36, 0.03
    elseif isLight then
        ar, ag, ab, aTop, aBot = 0.840, 0.480, 0.080, 0.32, 0.03
        amberCore = { 0.480, 0.200, 0.000, 0.98 }
        amberGlow = { 0.860, 0.480, 0.060, 0.16 }
        refDotCol = { 0.720, 0.360, 0.020, 0.82 }
        gridCol   = { 0.12, 0.20, 0.34, 0.09 }
        yPillBg   = { 0.960, 0.975, 0.995, 0.82 }
        volBarCol = { 0.14, 0.46, 0.82 }
        volBotA, volTopA = 0.18, 0.46
        volSepCol = { 0.16, 0.26, 0.42, 0.22 }
        signedTopA, signedBotA, signedGlowA = 0.28, 0.03, 0.14
        craftTopA, craftBotA = 0.24, 0.02
    else
        ar, ag, ab, aTop, aBot = 0.784, 0.478, 0.157, 0.48, 0.04
        amberCore = { 1.000, 0.969, 0.918, 0.98 }
        amberGlow = { 0.960, 0.620, 0.220, 0.26 }
        refDotCol = { 0.960, 0.740, 0.240, 0.86 }
        gridCol   = { 0.76, 0.85, 0.96, 0.08 }
        yPillBg   = { 0.055, 0.085, 0.135, 0.72 }
        volBarCol = { 0.30, 0.68, 0.96 }
        volBotA, volTopA = 0.22, 0.56
        volSepCol = { 0.45, 0.72, 0.95, 0.26 }
        signedTopA, signedBotA, signedGlowA = 0.42, 0.04, 0.22
        craftTopA, craftBotA = 0.36, 0.03
    end

    local gr, gg, gb = gCol[1] or 0.19, gCol[2] or 0.82, gCol[3] or 0.35
    local rr, rg, rb = rCol[1] or 1.00, rCol[2] or 0.32, rCol[3] or 0.30
    local ct = {
        _palRef = pal,
        isLight = isLight,
        custom = custom,
        amberBot = { ar, ag, ab, aBot },
        amberTop = { ar, ag, ab, aTop },
        amberFb  = { ar, ag, ab, (aBot + aTop) * 0.5 },
        amberCore = amberCore,
        amberGlow = amberGlow,
        greenCol = gCol,
        redCol = rCol,
        signedStrokeA = 0.98,
        signedGlowA = signedGlowA,
        signedGreenBot = { gr, gg, gb, signedBotA },
        signedGreenTop = { gr, gg, gb, signedTopA },
        signedGreenFb  = { gr, gg, gb, (signedBotA + signedTopA) * 0.5 },
        signedRedPeakBot = { rr, rg, rb, signedTopA },
        signedRedFadeTop = { rr, rg, rb, signedBotA },
        signedRedFb      = { rr, rg, rb, (signedBotA + signedTopA) * 0.5 },
        craftBot = { gr, gg, gb, craftBotA },
        craftTop = { gr, gg, gb, craftTopA },
        craftFb  = { gr, gg, gb, (craftBotA + craftTopA) * 0.5 },
        profitPosBot = { gr * 0.72, gg * 0.72, gb * 0.72, 0.72 },
        profitPosTop = { gr, gg, gb, 0.96 },
        profitPosFb  = { gr, gg, gb, 0.86 },
        profitNegBot = { rr, rg, rb, 0.96 },
        profitNegTop = { rr * 0.72, rg * 0.72, rb * 0.72, 0.72 },
        profitNegFb  = { rr, rg, rb, 0.86 },
        refDotCol = refDotCol,
        refTextCol = isLight and { 0.560, 0.220, 0.000, 1.00 } or refDotCol,
        gridCol = gridCol,
        yPillBg = yPillBg,
        yPillText = pal.text or { 0.96, 0.96, 0.98, 1 },
        volBarBot = { volBarCol[1], volBarCol[2], volBarCol[3], volBotA },
        volBarTop = { volBarCol[1], volBarCol[2], volBarCol[3], volTopA },
        volBarFb  = { volBarCol[1], volBarCol[2], volBarCol[3], (volBotA + volTopA) * 0.5 },
        volSepCol = volSepCol,
    }
    H._chartThemeCache[cacheKey] = ct
    H._ctLastPal, H._ctLastSkin, H._ctLastMode, H._ctLastCustom, H._ctLastVal = pal, skinKey, modeKey, custom, ct
    return ct
end

function H.getPricingSigSuffix(econKey)
    local dbRef = (not H.isSecret(_G.MerchantMasterDB) and type(_G.MerchantMasterDB) == "table") and _G.MerchantMasterDB or nil
    local cutFlag = (dbRef and not H.isSecret(dbRef.applyAHCut) and dbRef.applyAHCut == false) and "0" or "1"
    local rawSub = dbRef and dbRef.subCraftMode
    local subFlag = (not H.isSecret(rawSub) and type(rawSub) == "string" and rawSub ~= "") and rawSub or "smart"
    local Model = ns.DashboardBloombergModel
    local dynCut = 0.05
    if Model and type(Model.GetAHCutSettings) == "function" then
        local _, cutRate = Model.GetAHCutSettings(econKey)
        if cutRate ~= nil then dynCut = cutRate end
    elseif type(ns.GetDynamicAHCut) == "function" then
        local okDC, dc = pcall(ns.GetDynamicAHCut, econKey)
        local ndc = okDC and H.safeNum(dc, nil) or nil
        if ndc ~= nil then dynCut = ndc end
    end
    return format("%s|%s|%.4f", cutFlag, subFlag, dynCut)
end

function H.parseDayKeyNum(dk)
    if H.isSecret(dk) or type(dk) ~= "string" then return nil end
    local Store = ns.Analytics and ns.Analytics.Store
    if Store and type(Store.DayKeyToDayNum) == "function" then
        local ok, dn = pcall(Store.DayKeyToDayNum, dk)
        local ndn = ok and H.safeNum(dn, nil) or nil
        if ndn ~= nil then return floor(ndn) end
    end
    local ys, ms, ds = dk:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    local y, m, d = tonumber(ys), tonumber(ms), tonumber(ds)
    if not (y and m and d) or m < 1 or m > 12 or d < 1 or d > 31 then return nil end
    if m <= 2 then y = y - 1 end
    local era = floor(y / 400)
    local yoe = y - era * 400
    local mp = m + (m > 2 and -3 or 9)
    local doy = floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

function H.computeTimeCoords(pts, x0, spanW, slotCentered, outBuf)
    local out = type(outBuf) == "table" and outBuf or H._xCoords
    local n = type(pts) == "table" and #pts or 0
    if n <= 0 then
        H.trimScratchBuf(out, 0)
        return out, false, nil
    end
    if n == 1 then
        out[1] = x0 + floor(spanW * 0.5 + 0.5)
        H.trimScratchBuf(out, 1)
        return out, false, spanW
    end
    local tVals = H._tVals
    local mode = nil
    local allD, allH, allTs, allDay = true, true, true, true
    for i = 1, n do
        local pt = pts[i]
        if type(pt) ~= "table" then
            allD, allH, allTs, allDay = false, false, false, false
            break
        end
        if allD and H.safeNum(pt.d, nil) == nil then allD = false end
        if allH and H.safeNum(pt.h, nil) == nil then allH = false end
        local ts = allTs and H.safeNum(pt.ts, nil) or nil
        if allTs and (not ts or ts <= 0) then allTs = false end
        if allDay and H.parseDayKeyNum(pt.day) == nil then allDay = false end
    end
    if allD then mode = "d"
    elseif allH then mode = "h"
    elseif allTs then mode = "ts"
    elseif allDay then mode = "day"
    end

    local useTime = false
    local tMin, tMax = nil, nil
    if mode then
        for i = 1, n do
            local pt = pts[i]
            local tv
            if mode == "d" then tv = H.safeNum(pt.d, 0)
            elseif mode == "h" then tv = H.safeNum(pt.h, 0)
            elseif mode == "ts" then tv = H.safeNum(pt.ts, 0)
            else tv = H.parseDayKeyNum(pt.day) or 0
            end
            tVals[i] = tv
            if tMin == nil or tv < tMin then tMin = tv end
            if tMax == nil or tv > tMax then tMax = tv end
        end
        if tMin ~= nil and tMax ~= nil and tMax > tMin then
            useTime = true
        end
    end

    local slotW = spanW / n
    local inset = slotCentered and (slotW * 0.5) or 0
    local usable = slotCentered and max(0, spanW - 2 * inset) or spanW
    local tSpan = useTime and (tMax - tMin) or 1
    local minDx = nil
    for i = 1, n do
        local frac = useTime and ((tVals[i] - tMin) / tSpan) or ((i - 1) / (n - 1))
        local cx
        if slotCentered then
            cx = x0 + floor(inset + frac * usable + 0.5)
        else
            cx = x0 + floor(frac * spanW + 0.5)
        end
        out[i] = cx
        if i > 1 then
            local dx = cx - out[i - 1]
            if dx > 0 and (minDx == nil or dx < minDx) then
                minDx = dx
            end
        end
    end
    H.trimScratchBuf(out, n)
    return out, useTime, minDx
end

function H.findIntradayMidnightSplitX(pts, st, sw)
    local pn = type(pts) == "table" and #pts or 0
    if pn < 2 then return nil end
    local isIntraday = (type(st) == "table" and st._rangeKey == "24h")
        or (type(pts[1]) == "table" and pts[1].h ~= nil and pts[1].d == nil)
    if not isIntraday then return nil end
    local pFirst, pLast = pts[1], pts[pn]
    local tFirst = H.safeNum(pFirst.ts, nil) or (H.safeNum(pFirst.h, nil) and pFirst.h * 3600) or nil
    local tLast = H.safeNum(pLast.ts, nil) or (H.safeNum(pLast.h, nil) and pLast.h * 3600) or nil
    if not (tFirst and tLast and tLast > tFirst) then return nil end
    local dateFn = (type(_G.date) == "function" and _G.date) or (os and type(os.date) == "function" and os.date) or nil
    local midTs = nil
    if dateFn then
        local ok, lt = pcall(dateFn, "*t", tLast)
        if ok and type(lt) == "table" and not H.isSecret(lt) then
            local hr = H.safeNum(lt.hour, nil)
            local mn = H.safeNum(lt.min, nil)
            local sc = H.safeNum(lt.sec, nil)
            if hr and mn and sc then
                midTs = tLast - (floor(hr) * 3600 + floor(mn) * 60 + floor(sc))
            end
        end
    end
    if not midTs then
        midTs = floor(tLast / 86400) * 86400
    end
    if not (midTs > tFirst and midTs < tLast) then return nil end
    local splitX = floor(((midTs - tFirst) / (tLast - tFirst)) * sw + 0.5)
    if splitX < 6 or splitX > sw - 6 then return nil end
    return splitX
end

function H.drawLuminousAreaSeries(opts)
    local rawPts = opts.rawPts
    local n = type(rawPts) == "table" and #rawPts or 0
    if n == 0 then return end
    local canvas = opts.canvas
    local areaPool = opts.areaPool
    local glowPool = opts.glowPool
    local linePool = opts.linePool
    local dotPool = opts.dotPool
    local padL = opts.padL
    local plotW = opts.plotW
    local minY = opts.minY
    local maxY = opts.maxY
    local areaBotY = opts.areaBotY
    local mode = opts.mode or "amber"
    local refY = opts.refBaseY or areaBotY
    local ct = opts.ct

    if n == 1 then
        local p1 = rawPts[1]
        local sx1 = max(padL, p1.x - 10)
        local sx2 = min(padL + plotW, p1.x + 10)
        local sy = H.clamp(p1.y, minY, maxY)
        local coreCol, glowCol, glowA, coreA
        if mode == "signed" then
            coreCol = (sy >= refY) and ct.greenCol or ct.redCol
            glowCol, glowA, coreA = coreCol, ct.signedGlowA, ct.signedStrokeA
        elseif mode == "craft" then
            coreCol, glowCol, glowA, coreA = ct.greenCol, ct.greenCol, ct.signedGlowA, ct.signedStrokeA
        else
            coreCol, glowCol, glowA, coreA = ct.amberCore, ct.amberGlow, ct.amberGlow[4], ct.amberCore[4]
        end
        if glowPool[1] then H.setSegmentLine(glowPool[1], canvas, sx1, sy, sx2, sy, 4.5, glowCol, glowA) end
        if linePool[1] then H.setSegmentLine(linePool[1], canvas, sx1, sy, sx2, sy, 2.0, coreCol, coreA) end
        if dotPool and dotPool[1] then
            local dt = dotPool[1]
            dt:ClearAllPoints()
            dt:SetSize(5, 5)
            dt:SetPoint("CENTER", canvas, "BOTTOMLEFT", H.clamp(p1.x, padL, padL + plotW), sy)
            dt:SetVertexColor(coreCol[1], coreCol[2], coreCol[3], 1)
            dt:Show()
        end
        return
    end

    local steps = (n <= (opts.stepsSmallMax or 16)) and 4 or 3
    local curvePts = (n >= 3) and H.subdivideMonotoneCubic(rawPts, steps, minY, maxY) or rawPts
    local numCurve = #curvePts
    local plotLeft = floor(padL + 1)
    local plotRight = floor(padL + plotW - 1)
    local segIdx, areaIdx = 0, 0
    local maxAreas = #areaPool
    local maxLines = min(#linePool, #glowPool)

    -- Pass 1: Single-pass O(numCols + #curvePts) pixel-snapped interpolated column fill (<= 3px up to 1080p)
    local firstX = H.clamp(floor((curvePts[1].x or padL) + 0.5), plotLeft, plotRight)
    local lastX = H.clamp(floor((curvePts[numCurve].x or padL) + 0.5), plotLeft, plotRight)
    local spanPx = lastX - firstX
    if spanPx > 0 and maxAreas > 0 then
        local colW = max(2, ceil(spanPx / maxAreas))
        local sx = firstX
        local cPtr = 1
        while sx < lastX and areaIdx < maxAreas do
            areaIdx = areaIdx + 1
            local colEnd = (areaIdx == maxAreas) and lastX or min(lastX, sx + colW)
            local sw = colEnd - sx
            local sampleX = sx + sw * 0.5
            while cPtr < numCurve - 1 and (curvePts[cPtr + 1].x or 0) < sampleX do
                cPtr = cPtr + 1
            end
            local pa, pb = curvePts[cPtr], curvePts[cPtr + 1]
            local ax, ay = pa.x or 0, pa.y or minY
            local bx, by = pb.x or ax, pb.y or ay
            local dx = bx - ax
            local t = (dx > 1e-6) and H.clamp((sampleX - ax) / dx, 0, 1) or 0
            local ySample = H.clamp(ay + (by - ay) * t, minY, maxY)
            local strip = areaPool[areaIdx]
            if mode == "signed" then
                if ySample >= refY then
                    local stripH = max(1, floor(ySample - refY + 0.5))
                    strip:ClearAllPoints()
                    strip:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", sx, refY)
                    strip:SetSize(sw, stripH)
                    H.applyVerticalGradient(strip, ct.signedGreenBot, ct.signedGreenTop, ct.signedGreenFb)
                else
                    local rawH = max(1, floor(refY - ySample + 0.5))
                    local stripBot = max(areaBotY, refY - rawH)
                    local stripH = max(1, refY - stripBot)
                    strip:ClearAllPoints()
                    strip:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", sx, stripBot)
                    strip:SetSize(sw, stripH)
                    H.applyVerticalGradient(strip, ct.signedRedPeakBot, ct.signedRedFadeTop, ct.signedRedFb)
                end
            elseif mode == "craft" then
                local stripH = max(1, floor(ySample - areaBotY + 0.5))
                strip:ClearAllPoints()
                strip:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", sx, areaBotY)
                strip:SetSize(sw, stripH)
                H.applyVerticalGradient(strip, ct.craftBot, ct.craftTop, ct.craftFb)
            else
                local stripH = max(1, floor(ySample - areaBotY + 0.5))
                strip:ClearAllPoints()
                strip:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", sx, areaBotY)
                strip:SetSize(sw, stripH)
                H.applyVerticalGradient(strip, ct.amberBot, ct.amberTop, ct.amberFb)
            end
            strip:Show()
            sx = colEnd
        end
    end

    -- Pass 2: Luminous 4.5px outer glow + 2.0px crisp core stroke
    for k = 1, numCurve - 1 do
        local a, b = curvePts[k], curvePts[k + 1]
        local x1 = H.clamp(a.x, padL, padL + plotW)
        local y1 = H.clamp(a.y, minY, maxY)
        local x2 = H.clamp(b.x, padL, padL + plotW)
        local y2 = H.clamp(b.y, minY, maxY)

        if mode == "signed" then
            local cnt, ax1, ay1, ax2, ay2, aAbove, bx1, by1, bx2, by2, bAbove =
                H.splitSegmentAtThreshold(x1, y1, x2, y2, refY)
            if segIdx < maxLines then
                segIdx = segIdx + 1
                local colA = aAbove and ct.greenCol or ct.redCol
                H.setSegmentLine(glowPool[segIdx], canvas, ax1, ay1, ax2, ay2, 4.5, colA, ct.signedGlowA)
                H.setSegmentLine(linePool[segIdx], canvas, ax1, ay1, ax2, ay2, 2.0, colA, ct.signedStrokeA)
            end
            if cnt == 2 and segIdx < maxLines then
                segIdx = segIdx + 1
                local colB = bAbove and ct.greenCol or ct.redCol
                H.setSegmentLine(glowPool[segIdx], canvas, bx1, by1, bx2, by2, 4.5, colB, ct.signedGlowA)
                H.setSegmentLine(linePool[segIdx], canvas, bx1, by1, bx2, by2, 2.0, colB, ct.signedStrokeA)
            end
        elseif mode == "craft" then
            if segIdx < maxLines then
                segIdx = segIdx + 1
                H.setSegmentLine(glowPool[segIdx], canvas, x1, y1, x2, y2, 4.5, ct.greenCol, ct.signedGlowA)
                H.setSegmentLine(linePool[segIdx], canvas, x1, y1, x2, y2, 2.0, ct.greenCol, ct.signedStrokeA)
            end
        else
            if segIdx < maxLines then
                segIdx = segIdx + 1
                H.setSegmentLine(glowPool[segIdx], canvas, x1, y1, x2, y2, 4.5, ct.amberGlow, ct.amberGlow[4])
                H.setSegmentLine(linePool[segIdx], canvas, x1, y1, x2, y2, 2.0, ct.amberCore, ct.amberCore[4])
            end
        end
    end

    -- Single 5px live endpoint dot at pts[n] (zero interior bead clutter)
    if dotPool and dotPool[1] then
        local lastPt = rawPts[n]
        local dt = dotPool[1]
        local lx = H.clamp(lastPt.x, padL, padL + plotW)
        local ly = H.clamp(lastPt.y, minY, maxY)
        local dtCol
        if mode == "signed" then
            dtCol = (ly >= refY) and ct.greenCol or ct.redCol
        elseif mode == "craft" then
            dtCol = ct.greenCol
        else
            dtCol = ct.amberCore
        end
        dt:ClearAllPoints()
        dt:SetSize(5, 5)
        dt:SetPoint("CENTER", canvas, "BOTTOMLEFT", lx, ly)
        dt:SetVertexColor(dtCol[1], dtCol[2], dtCol[3], 1)
        dt:Show()
    end
end

function H.formatBroadcastClock(nowOverride)
    local Store = ns.Analytics and ns.Analytics.Store
    local nowTs = H.safeNum(nowOverride, nil)
    if not nowTs and Store and type(Store.Now) == "function" then
        local ok, t = pcall(Store.Now)
        if ok then nowTs = H.safeNum(t, nil) end
    end
    if not nowTs and type(_G.time) == "function" then
        local ok, t = pcall(_G.time)
        if ok then nowTs = H.safeNum(t, nil) end
    end
    nowTs = nowTs or 0
    local dateFn = (type(_G.date) == "function" and _G.date)
        or (os and type(os.date) == "function" and os.date)
        or nil
    local timeStr = nil
    if nowOverride == nil and type(_G.GetGameTime) == "function" then
        local ok, gh, gm = pcall(_G.GetGameTime)
        if ok then
            local nh = H.safeNum(gh, nil)
            local nm = H.safeNum(gm, nil)
            if nh ~= nil and nm ~= nil then
                timeStr = format("%02d:%02d ST", floor(nh) % 24, floor(nm) % 60)
            end
        end
    end
    if not timeStr and dateFn then
        local ok, res = pcall(dateFn, "%H:%M", nowTs)
        if ok and not H.isSecret(res) and type(res) == "string" and res ~= "" then
            timeStr = res .. " ST"
        end
    end
    timeStr = timeStr or "--:-- ST"
    local dateStr = ""
    if dateFn then
        local ok, res = pcall(dateFn, "%b %d", nowTs)
        if ok and not H.isSecret(res) and type(res) == "string" and res ~= "" then
            dateStr = string.upper(res)
        end
    end
    if dateStr ~= "" then
        return timeStr .. "   " .. dateStr
    end
    return timeStr
end

function H.paintRailTileCard(tile, tileH, isSel, pal)
    local T = ns.Theme
    local isLight = (pal.mode == "light")
    local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
    local fb = pal.frameBorder or STUDIO_PAL.defFrameBorder

    if tile.plateBg then
        local pc
        if custom then
            pc = isSel and STUDIO_PAL.tilePlateBaronSel or STUDIO_PAL.tilePlateBaron
        elseif isLight then
            pc = isSel and STUDIO_PAL.tilePlateLightSel or STUDIO_PAL.tilePlateLight
        else
            pc = isSel and STUDIO_PAL.tilePlateDarkSel or STUDIO_PAL.tilePlateDark
        end
        tile.plateBg:SetColorTexture(pc[1], pc[2], pc[3], pc[4])
        tile.plateBg._mmGradSig = nil
        tile.plateBg:Show()
    end

    if tile.glowBg then
        tile.glowBg:Hide()
    end

    if tile.edges then
        if not isSel and custom then
            local fbr, fbg, fbb = fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22
            for idx = 1, #tile.edges do
                local e = tile.edges[idx]
                e:SetColorTexture(fbr, fbg, fbb, (idx == 1) and 0.28 or 0.20)
                e:Show()
            end
        else
            local eTopCol, eSideCol
            if isSel then
                eTopCol = (isLight and not custom) and STUDIO_PAL.tileEdgeSelLight or STUDIO_PAL.tileEdgeSelDark
                eSideCol = eTopCol
            elseif isLight then
                eTopCol = STUDIO_PAL.tileEdgeLightTop
                eSideCol = STUDIO_PAL.tileEdgeLightSide
            else
                eTopCol = STUDIO_PAL.tileEdgeDarkTop
                eSideCol = STUDIO_PAL.tileEdgeDarkSide
            end
            for idx = 1, #tile.edges do
                local e = tile.edges[idx]
                local ec = (idx == 1) and eTopCol or eSideCol
                e:SetColorTexture(ec[1], ec[2], ec[3], ec[4])
                e:Show()
            end
        end
    end
end

function H.drawRailSparkline(tile, st, sw, sh, pal, dCol)
    for s = 1, #tile.linePool do tile.linePool[s]:Hide() end
    for d = 1, C.MAX_RAIL_BASE do tile.baseDots[d]:Hide() end
    if tile.vDivDots then
        for d = 1, #tile.vDivDots do tile.vDivDots[d]:Hide() end
    end

    local pts = H.samplePoints(st.points or {}, C.MAX_RAIL_SEGS + 1)
    local pn = #pts
    if pn < 2 then
        if tile.linePool[1] then
            local midY = floor(sh * 0.5)
            H.setSegmentLine(tile.linePool[1], tile.spark, 0, midY, sw, midY, 1.4, dCol, 0.65)
        end
        return
    end

    local isLight = (pal.mode == "light")
    local gCol = pal.accentGreen or STUDIO_PAL.defGreen
    local rCol = pal.accentRed or STUDIO_PAL.defRed
    local lo, hi = nil, nil
    for k = 1, pn do
        local v = H.safeNum(pts[k].value, 0) or 0
        lo = (lo == nil) and v or min(lo, v)
        hi = (hi == nil) and v or max(hi, v)
    end
    local baseV = H.safeNum(st.baseline, (lo + hi) * 0.5) or lo
    lo, hi = min(lo, baseV), max(hi, baseV)
    local span = max(1, hi - lo)
    local by = H.clamp(2 + floor(((baseV - lo) / span) * (sh - 4) + 0.5), 2, sh - 2)
    local splitX = H.findIntradayMidnightSplitX(pts, st, sw)

    -- Vertical dashed session divider ONLY on 24h intraday series crossing midnight
    if splitX ~= nil and tile.vDivDots then
        local vDivCol = isLight and STUDIO_PAL.sparkVDivLight or STUDIO_PAL.sparkVDivDark
        local stepY = (sh - 4) / C.MAX_RAIL_VDIV
        local dotH = max(2, floor(stepY * 0.52))
        for d = 1, C.MAX_RAIL_VDIV do
            local dot = tile.vDivDots[d]
            if dot then
                dot:ClearAllPoints()
                dot:SetPoint("BOTTOMLEFT", tile.spark, "BOTTOMLEFT", splitX, 2 + floor((d - 1) * stepY))
                dot:SetSize(1, dotH)
                dot:SetColorTexture(vDivCol[1], vDivCol[2], vDivCol[3], vDivCol[4])
                dot:Show()
            end
        end
    end

    -- Horizontal dotted baseline: right of session divider on 24h midnight-crossing series, full width otherwise
    local baseStartX = (splitX ~= nil) and (splitX + 2) or 0
    local baseSpanW = max(16, sw - baseStartX)
    local dStep = baseSpanW / C.MAX_RAIL_BASE
    local dotW = max(1, floor(dStep * 0.45))
    local baseCol = isLight and STUDIO_PAL.sparkBaseLight or STUDIO_PAL.sparkBaseDark
    for d = 1, C.MAX_RAIL_BASE do
        local dot = tile.baseDots[d]
        dot:ClearAllPoints()
        dot:SetPoint("BOTTOMLEFT", tile.spark, "BOTTOMLEFT", baseStartX + floor((d - 1) * dStep), by)
        dot:SetSize(dotW, 1)
        dot:SetColorTexture(baseCol[1], baseCol[2], baseCol[3], baseCol[4])
        dot:Show()
    end

    -- Time-proportional X coordinates
    local xCoords = H.computeTimeCoords(pts, 0, sw, false)
    local rawPts, rawPool = H._rawPts, H._rawPtsPool
    for k = 1, pn do
        local v = H.safeNum(pts[k].value, 0) or 0
        local cx = xCoords[k]
        local cy = H.clamp(2 + floor(((v - lo) / span) * (sh - 4) + 0.5), 2, sh - 2)
        H.putScratchPt(rawPts, rawPool, k, cx, cy)
    end
    H.trimScratchBuf(rawPts, pn)
    local curvePts = (pn >= 3)
        and H.subdivideMonotoneCubic(rawPts, 3, 2, sh - 2)
        or rawPts

    local priorCol = isLight and STUDIO_PAL.sparkPriorLight or STUDIO_PAL.sparkPriorDark
    local segIdx = 0
    local maxRailSegs = #tile.linePool

    local function emitDirectional(rx1, ry1, rx2, ry2)
        local cnt, ax1, ay1, ax2, ay2, aAbove, bx1, by1, bx2, by2, bAbove =
            H.splitSegmentAtThreshold(rx1, ry1, rx2, ry2, by)
        if segIdx < maxRailSegs then
            segIdx = segIdx + 1
            H.setSegmentLine(tile.linePool[segIdx], tile.spark, ax1, ay1, ax2, ay2, 1.7, aAbove and gCol or rCol, 0.96)
        end
        if cnt == 2 and segIdx < maxRailSegs then
            segIdx = segIdx + 1
            H.setSegmentLine(tile.linePool[segIdx], tile.spark, bx1, by1, bx2, by2, 1.7, bAbove and gCol or rCol, 0.96)
        end
    end

    for k = 1, #curvePts - 1 do
        local a, b = curvePts[k], curvePts[k + 1]
        local x1 = H.clamp(a.x, 0, sw)
        local y1 = H.clamp(a.y, 2, sh - 2)
        local x2 = H.clamp(b.x, 0, sw)
        local y2 = H.clamp(b.y, 2, sh - 2)
        if splitX == nil or x1 >= splitX then
            emitDirectional(x1, y1, x2, y2)
        elseif x2 <= splitX then
            if segIdx < maxRailSegs then
                segIdx = segIdx + 1
                H.setSegmentLine(tile.linePool[segIdx], tile.spark, x1, y1, x2, y2, 1.6, priorCol, priorCol[4])
            end
        else
            local ySplit = H.clamp(y1 + (y2 - y1) * ((splitX - x1) / (x2 - x1)), 2, sh - 2)
            if segIdx < maxRailSegs then
                segIdx = segIdx + 1
                H.setSegmentLine(tile.linePool[segIdx], tile.spark, x1, y1, splitX, ySplit, 1.6, priorCol, priorCol[4])
            end
            emitDirectional(splitX, ySplit, x2, y2)
        end
    end
end

function H.createPlotWell(canvas)
    local T = ns.Theme
    local bg = canvas:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:Hide()
    local edges = {}
    for idx = 1, 4 do
        local e = canvas:CreateTexture(nil, "BORDER", nil, 1)
        e:Hide()
        edges[idx] = e
    end
    local well = { bg = bg, edges = edges }
    function well:Hide()
        self.bg:Hide()
        for _, e in ipairs(self.edges) do e:Hide() end
    end
    function well:ShowBox(left, bottom, w, h, pal)
        pal = pal or H.getPalette()
        local isLight = (pal.mode == "light")
        local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
        local bw = max(1, floor(w + 0.5))
        local bh = max(1, floor(h + 0.5))
        self.bg:ClearAllPoints()
        self.bg:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", left, bottom)
        self.bg:SetSize(bw, bh)
        local eTopCol, eSideCol
        if custom then
            H.applyVerticalGradient(self.bg, STUDIO_PAL.wellBaronBot, STUDIO_PAL.wellBaronTop, STUDIO_PAL.wellBaronFb)
            local fb = pal.frameBorder or STUDIO_PAL.defFrameBorder
            local sb, st = STUDIO_PAL.scratchBot, STUDIO_PAL.scratchTop
            sb[1], sb[2], sb[3], sb[4] = fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.34
            st[1], st[2], st[3], st[4] = fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.22
            eTopCol, eSideCol = sb, st
        elseif isLight then
            H.applyVerticalGradient(self.bg, STUDIO_PAL.wellLightBot, STUDIO_PAL.wellLightTop, STUDIO_PAL.wellLightFb)
            eTopCol = STUDIO_PAL.wellLightEdge
            eSideCol = STUDIO_PAL.wellLightEdge
        else
            H.applyVerticalGradient(self.bg, STUDIO_PAL.wellDarkBot, STUDIO_PAL.wellDarkTop, STUDIO_PAL.wellDarkFb)
            eTopCol = STUDIO_PAL.wellDarkEdgeTop
            eSideCol = STUDIO_PAL.wellDarkEdgeSide
        end
        self.bg:Show()
        local eTop, eBot, eL, eR = self.edges[1], self.edges[2], self.edges[3], self.edges[4]
        eTop:ClearAllPoints(); eTop:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", left, bottom + bh - 1); eTop:SetSize(bw, 1)
        eBot:ClearAllPoints(); eBot:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", left, bottom); eBot:SetSize(bw, 1)
        eL:ClearAllPoints();   eL:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", left, bottom); eL:SetSize(1, bh)
        eR:ClearAllPoints();   eR:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", left + bw - 1, bottom); eR:SetSize(1, bh)
        for idx = 1, #self.edges do
            local e = self.edges[idx]
            local ec = (idx == 1) and eTopCol or eSideCol
            e:SetColorTexture(ec[1], ec[2], ec[3], ec[4])
            e:Show()
        end
    end
    return well
end

function H.createCard(parent, fillKey, borderKey, accentKey, hdrTintH, glassTint)
    local T = ns.Theme
    local fk = fillKey or "cardBg"
    local bk = (borderKey == nil) and "border" or borderKey
    local accentH = (accentKey == "amber") and 3 or 2
    local frame = CreateFrame("Frame", nil, parent)
    frame._fillKey = fk
    frame._borderKey = bk
    frame._accentKey = accentKey
    frame._glassTint = glassTint
    frame._surface = nil

    local skinTile = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    skinTile:SetAllPoints()
    skinTile:Hide()
    frame._skinTile = skinTile

    -- Crisp 0px square smoked-glass broadcast plate (vertical gradient, inset 1px)
    local darkBackdrop = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    darkBackdrop:SetPoint("TOPLEFT", 1, -1)
    darkBackdrop:SetPoint("BOTTOMRIGHT", -1, 1)
    darkBackdrop:Hide()
    frame._darkBackdrop = darkBackdrop

    local studioEdges = {}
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
        studioEdges[#studioEdges + 1] = edge
    end
    frame._skinEdges = studioEdges

    local topBevel = frame:CreateTexture(nil, "BORDER", nil, 2)
    topBevel:SetPoint("TOPLEFT", 1, -(accentH + 1))
    topBevel:SetPoint("TOPRIGHT", -1, -(accentH + 1))
    topBevel:SetHeight(1)
    topBevel:Hide()
    frame._topBevel = topBevel

    local topAccent = frame:CreateTexture(nil, "BORDER", nil, 3)
    topAccent:SetPoint("TOPLEFT", 1, -1)
    topAccent:SetPoint("TOPRIGHT", -1, -1)
    topAccent:SetHeight(accentH)
    topAccent:Hide()
    frame._topAccent = topAccent

    local hdrTint = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    hdrTint:SetPoint("TOPLEFT", 1, -(accentH + 1))
    hdrTint:SetPoint("TOPRIGHT", -1, -(accentH + 1))
    hdrTint:SetHeight(hdrTintH or 30)
    hdrTint:Hide()
    frame._hdrTint = hdrTint

    function frame:PaintCard(pal)
        pal = pal or H.getPalette()
        local isLight = (pal.mode == "light")
        local isAlt = (self._fillKey == "cardAltBg")
        local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
        local ak = self._accentKey
        local fb = pal.frameBorder or { 0.72, 0.56, 0.22, 1 }

        if custom and pal.frameBorder and T.GetSkinAsset and T.GetSkin then
            local tex = T.GetSkinAsset(T.GetSkin(), "surface")
            if tex then
                self._skinTile:SetTexture(tex, "CLAMP", "CLAMP")
                self._skinTile:SetAlpha(isLight and (isAlt and 0.65 or 0.90) or (isAlt and 0.36 or 0.44))
                self._skinTile:Show()
            else
                self._skinTile:Hide()
            end
        else
            self._skinTile:Hide()
        end

        local gt = self._glassTint
        if gt == "blue" then
            if custom then
                H.applyVerticalGradient(self._darkBackdrop, STUDIO_PAL.spotGlassBaronBot, STUDIO_PAL.spotGlassBaronTop, STUDIO_PAL.spotGlassBaronFb)
            elseif isLight then
                H.applyVerticalGradient(self._darkBackdrop, STUDIO_PAL.spotGlassLightBot, STUDIO_PAL.spotGlassLightTop, STUDIO_PAL.spotGlassLightFb)
            else
                H.applyVerticalGradient(self._darkBackdrop, STUDIO_PAL.spotGlassDarkBot, STUDIO_PAL.spotGlassDarkTop, STUDIO_PAL.spotGlassDarkFb)
            end
            self._darkBackdrop:Show()
        elseif gt == "amber" then
            if custom then
                H.applyVerticalGradient(self._darkBackdrop, STUDIO_PAL.railGlassBaronBot, STUDIO_PAL.railGlassBaronTop, STUDIO_PAL.railGlassBaronFb)
            elseif isLight then
                H.applyVerticalGradient(self._darkBackdrop, STUDIO_PAL.railGlassLightBot, STUDIO_PAL.railGlassLightTop, STUDIO_PAL.railGlassLightFb)
            else
                H.applyVerticalGradient(self._darkBackdrop, STUDIO_PAL.railGlassDarkBot, STUDIO_PAL.railGlassDarkTop, STUDIO_PAL.railGlassDarkFb)
            end
            self._darkBackdrop:Show()
        elseif custom then
            local cb = (isAlt and pal.cardAltBg or pal.cardBg) or { 0.08, 0.09, 0.12, 1 }
            local cr, cg, cbl = (cb[1] or 0.08) * 0.30, (cb[2] or 0.09) * 0.30, (cb[3] or 0.12) * 0.30
            if isAlt then
                H.applyVerticalGradient(self._darkBackdrop,
                    { cr, cg, cbl, 0.42 },
                    { cr, cg, cbl, 0.52 },
                    { cr, cg, cbl, 0.47 }
                )
            else
                H.applyVerticalGradient(self._darkBackdrop,
                    { cr, cg, cbl, 0.38 },
                    { cr, cg, cbl, 0.48 },
                    { cr, cg, cbl, 0.43 }
                )
            end
            self._darkBackdrop:Show()
        elseif isLight then
            if isAlt then
                H.applyVerticalGradient(self._darkBackdrop,
                    { 0.915, 0.935, 0.968, 0.78 },
                    { 0.980, 0.988, 0.996, 0.85 },
                    { 0.948, 0.962, 0.982, 0.82 }
                )
            else
                H.applyVerticalGradient(self._darkBackdrop,
                    { 0.945, 0.960, 0.985, 0.84 },
                    { 1.000, 1.000, 1.000, 0.90 },
                    { 0.973, 0.980, 0.993, 0.87 }
                )
            end
            self._darkBackdrop:Show()
        else
            if isAlt then
                H.applyVerticalGradient(self._darkBackdrop,
                    { 0.026, 0.038, 0.062, 0.54 },
                    { 0.066, 0.094, 0.138, 0.66 },
                    { 0.046, 0.066, 0.100, 0.60 }
                )
            else
                H.applyVerticalGradient(self._darkBackdrop,
                    { 0.035, 0.052, 0.082, 0.56 },
                    { 0.082, 0.118, 0.168, 0.68 },
                    { 0.059, 0.085, 0.125, 0.62 }
                )
            end
            self._darkBackdrop:Show()
        end

        if self._topBevel then
            if custom then
                self._topBevel:SetColorTexture(1.00, 0.96, 0.88, 0.16)
            elseif isLight then
                self._topBevel:SetColorTexture(1.00, 1.00, 1.00, 0.75)
            else
                self._topBevel:SetColorTexture(0.85, 0.92, 1.00, 0.16)
            end
            self._topBevel:Show()
        end

        local edgeCol, topCol, tintTop
        local aH = (ak == "amber") and 3 or 2
        if custom then
            if ak == "cyan" then
                edgeCol = { 0.28, 0.74, 0.96, 0.55 }
                topCol  = { 0.300, 0.780, 0.980, 0.92 }
                tintTop = { 0.24, 0.64, 0.92, 0.11 }
            elseif ak == "amber" then
                edgeCol = { 0.94, 0.56, 0.16, 0.52 }
                topCol  = { 0.941, 0.518, 0.125, 0.94 }
                tintTop = { 0.88, 0.44, 0.10, 0.14 }
            else
                local fbr, fbg, fbb = fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22
                edgeCol = { fbr, fbg, fbb, 0.46 }
                topCol  = { fbr, fbg, fbb, 0.72 }
                tintTop = { fbr, fbg, fbb, 0.07 }
            end
        elseif isLight then
            if ak == "cyan" then
                edgeCol = { 0.06, 0.46, 0.86, 0.30 }
                topCol  = { 0.060, 0.480, 0.880, 0.86 }
                tintTop = { 0.06, 0.48, 0.88, 0.08 }
            elseif ak == "amber" then
                edgeCol = (gt == "amber") and STUDIO_PAL.railEdgeLight or { 0.82, 0.40, 0.04, 0.26 }
                topCol  = { 0.840, 0.410, 0.040, 0.92 }
                tintTop = { 0.84, 0.41, 0.04, 0.10 }
            else
                edgeCol = { 0.08, 0.14, 0.24, 0.14 }
                topCol  = { 0.240, 0.320, 0.440, 0.28 }
                tintTop = { 0.24, 0.32, 0.44, 0.04 }
            end
        else
            if ak == "cyan" then
                edgeCol = { 0.36, 0.72, 0.96, 0.34 }
                topCol  = { 0.320, 0.780, 0.980, 0.92 }
                tintTop = { 0.24, 0.64, 0.92, 0.13 }
            elseif ak == "amber" then
                edgeCol = (gt == "amber") and STUDIO_PAL.railEdgeDark or { 0.94, 0.55, 0.18, 0.28 }
                topCol  = { 0.941, 0.518, 0.125, 0.96 }
                tintTop = { 0.88, 0.44, 0.10, 0.16 }
            else
                edgeCol = { 0.62, 0.74, 0.88, 0.20 }
                topCol  = { 0.680, 0.780, 0.900, 0.42 }
                tintTop = { 0.72, 0.82, 0.95, 0.08 }
            end
        end

        for idx, e in ipairs(self._skinEdges) do
            if idx <= 2 then
                e:SetHeight(1)
            else
                e:SetWidth(1)
            end
            e:SetColorTexture(edgeCol[1], edgeCol[2], edgeCol[3], edgeCol[4])
            e:Show()
        end

        self._topAccent:SetHeight(aH)
        self._topAccent:SetColorTexture(topCol[1], topCol[2], topCol[3], topCol[4])
        self._topAccent:Show()

        if self._hdrTint then
            H.applyVerticalGradient(self._hdrTint,
                { tintTop[1], tintTop[2], tintTop[3], 0.00 },
                tintTop,
                { tintTop[1], tintTop[2], tintTop[3], tintTop[4] * 0.5 }
            )
            self._hdrTint:Show()
        end
    end

    return frame
end

function H.createMiniButton(parent, text, w, h, fontSize, onClick, square)
    local T = ns.Theme
    local bh = h or 20
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(w or 44, bh)
    btn._framedStyle = square and "square_0px" or "glass_r8"
    btn._enabled = true
    btn._active = false
    btn._hovered = false
    btn._pressed = false
    btn._accent = false
    btn._labelDown = false

    local cornerSz = min(6, max(4, floor(bh * 0.35)))
    if not square and T and type(T.NineApple) == "function" then
        btn.plate = T.NineApple(btn, "glass_r8",
            { 0.08, 0.12, 0.16, 0.90 },
            { 0.45, 0.56, 0.68, 0.65 },
            { layer = "BACKGROUND", sub = 0, cornerSize = cornerSz, noSpecular = true })
    else
        local bg = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
        bg:SetAllPoints()
        btn.bg = bg
        local bTop = btn:CreateTexture(nil, "BORDER", nil, 1)
        bTop:SetPoint("TOPLEFT", 0, 0); bTop:SetPoint("TOPRIGHT", 0, 0); bTop:SetHeight(1)
        local bBot = btn:CreateTexture(nil, "BORDER", nil, 1)
        bBot:SetPoint("BOTTOMLEFT", 0, 0); bBot:SetPoint("BOTTOMRIGHT", 0, 0); bBot:SetHeight(1)
        local bLeft = btn:CreateTexture(nil, "BORDER", nil, 1)
        bLeft:SetPoint("TOPLEFT", 0, 0); bLeft:SetPoint("BOTTOMLEFT", 0, 0); bLeft:SetWidth(1)
        local bRight = btn:CreateTexture(nil, "BORDER", nil, 1)
        bRight:SetPoint("TOPRIGHT", 0, 0); bRight:SetPoint("BOTTOMRIGHT", 0, 0); bRight:SetWidth(1)
        btn._borders = { bTop, bBot, bLeft, bRight }
    end

    local hoverTex = btn:CreateTexture(nil, "OVERLAY", nil, 1)
    hoverTex:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    hoverTex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    hoverTex:SetColorTexture(1.0, 0.98, 0.92, 0.12)
    hoverTex:Hide()
    btn.hoverTex = hoverTex
    btn._hoverEase = H.attachAlphaEase(hoverTex, 0.09, 0.0, 1.0)

    local pressTex = btn:CreateTexture(nil, "OVERLAY", nil, 2)
    pressTex:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    pressTex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    pressTex:SetColorTexture(0.0, 0.0, 0.0, 0.16)
    pressTex:Hide()
    btn.pressTex = pressTex

    local lbl = H.makeFS(btn, fontSize or 10, "semibold", "CENTER")
    lbl:SetPoint("LEFT", btn, "LEFT", 3, 0)
    lbl:SetPoint("RIGHT", btn, "RIGHT", -3, 0)
    lbl:SetText(text or "")
    btn.label = lbl

    function btn:Paint(pal)
        pal = pal or H.getPalette()
        local isLight = (pal.mode == "light")
        local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
        local hovered = (self._hovered == true)
        local bgR, bgG, bgB, bgA
        local brR, brG, brB, brA
        local txtCol
        if self._active then
            if self._accent then
                local bgc = isLight and STUDIO_PAL.btnAccBgLight or STUDIO_PAL.btnAccBgDark
                local brc = isLight and STUDIO_PAL.btnAccBrdLight or STUDIO_PAL.btnAccBrdDark
                bgR, bgG, bgB, bgA = bgc[1], bgc[2], bgc[3], bgc[4]
                brR, brG, brB, brA = brc[1], brc[2], brc[3], brc[4]
                txtCol = isLight and STUDIO_PAL.bbInkLight or STUDIO_PAL.bbInkDark
            elseif custom then
                local fb = pal.frameBorder or pal.accentOrange or STUDIO_PAL.btnBaronDefFb
                local bgc = isLight and STUDIO_PAL.btnBaronActBgLight or STUDIO_PAL.btnBaronActBgDark
                bgR, bgG, bgB, bgA = bgc[1], bgc[2], bgc[3], bgc[4]
                brR, brG, brB, brA = fb[1] or 0.83, fb[2] or 0.64, fb[3] or 0.24, 0.94
                txtCol = isLight and STUDIO_PAL.bbInkLight or STUDIO_PAL.btnBaronActInkDark
            else
                local bgc = isLight and STUDIO_PAL.btnActBgLight or STUDIO_PAL.btnActBgDark
                local brc = pal.accentOrange or pal.border or STUDIO_PAL.btnDefBorder
                bgR, bgG, bgB, bgA = bgc[1], bgc[2], bgc[3], bgc[4]
                brR, brG, brB, brA = brc[1] or 0.7, brc[2] or 0.7, brc[3] or 0.7, brc[4] or 0.75
                txtCol = pal.text
            end
        elseif custom then
            local alt = pal.cardAltBg or STUDIO_PAL.btnBaronDefAlt
            local fb = pal.frameBorder or pal.border or STUDIO_PAL.defFrameBorder
            if isLight then
                bgR, bgG, bgB, bgA = alt[1] or 0.92, alt[2] or 0.90, alt[3] or 0.86, 0.94
            else
                bgR, bgG, bgB, bgA = (alt[1] or 0.06) * 0.85, (alt[2] or 0.12) * 0.95, (alt[3] or 0.10) * 0.90, 0.92
            end
            brR, brG, brB, brA = fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, hovered and 0.96 or 0.68
            txtCol = hovered and pal.text or pal.textSecondary
        else
            local bgc
            if isLight then
                bgc = hovered and STUDIO_PAL.btnLightHoverBg or STUDIO_PAL.btnLightBg
            else
                bgc = hovered and STUDIO_PAL.btnDarkHoverBg or STUDIO_PAL.btnDarkBg
            end
            bgR, bgG, bgB, bgA = bgc[1], bgc[2], bgc[3], bgc[4]
            local b = pal.border or STUDIO_PAL.btnDefBorder
            brR, brG, brB, brA = b[1] or 1, b[2] or 1, b[3] or 1, hovered and 0.52 or 0.28
            txtCol = hovered and pal.text or pal.textSecondary
        end

        local strokeA = hovered and min(1.0, brA + 0.18) or brA
        local sr = hovered and min(1.0, brR + 0.12) or brR
        local sg = hovered and min(1.0, brG + 0.12) or brG
        local sb = hovered and min(1.0, brB + 0.12) or brB

        if self.plate then
            if self.plate.SetFill then
                self.plate:SetFill(bgR, bgG, bgB, bgA)
            end
            if self.plate.SetStroke then
                self.plate:SetStroke(sr, sg, sb, strokeA)
            end
        else
            if self.bg then self.bg:SetColorTexture(bgR, bgG, bgB, bgA) end
            local borders = self._borders
            if borders then
                for i = 1, #borders do
                    borders[i]:SetColorTexture(sr, sg, sb, strokeA)
                end
            end
        end
        if self.hoverTex then
            if isLight then
                self.hoverTex:SetColorTexture(0.0, 0.0, 0.0, 0.06)
            else
                self.hoverTex:SetColorTexture(1.0, 0.98, 0.92, 0.12)
            end
        end
        H.applyFont(self.label, fontSize or 10, "semibold")
        H.setTextColor(self.label, txtCol)
    end

    btn:SetScript("OnEnter", function(self)
        if self._enabled == false then return end
        self._hovered = true
        self:Paint(H.getPalette())
        if self.hoverTex then
            self.hoverTex:Show()
            if self._hoverEase then self._hoverEase:Play(false) end
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self._hovered = false
        self._pressed = false
        if self._hoverEase then self._hoverEase:Stop() end
        if self.hoverTex then self.hoverTex:Hide() end
        if self.pressTex then self.pressTex:Hide() end
        H.setButtonLabelPressed(self, false)
        self:Paint(H.getPalette())
    end)
    btn:SetScript("OnMouseDown", function(self)
        if self._enabled == false then return end
        self._pressed = true
        H.setButtonLabelPressed(self, true)
        if self.pressTex then self.pressTex:Show() end
    end)
    btn:SetScript("OnMouseUp", function(self)
        self._pressed = false
        H.setButtonLabelPressed(self, false)
        if self.pressTex then self.pressTex:Hide() end
        self:Paint(H.getPalette())
    end)
    if type(onClick) == "function" then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

function H.createSegmented(parent, items, opts)
    local T = ns.Theme
    if T and type(T.CreateSegmentedControl) == "function" then
        return T.CreateSegmentedControl(parent, items, opts)
    end
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight((opts and opts.height) or 26)
    local activeKey = (opts and opts.activeKey) or (items[1] and items[1].key)
    local buttons = {}
    local x = 2
    local ctrl = { frame = f, buttons = buttons }
    function ctrl:SetActive(k, silent)
        activeKey = k
        for bk, b in pairs(buttons) do
            b._active = (bk == activeKey)
            b:Paint(H.getPalette())
        end
        if not silent and opts and opts.onChange then opts.onChange(k) end
    end
    function ctrl:GetActive() return activeKey end
    function ctrl:UpdateTheme()
        local pal = H.getPalette()
        for _, b in pairs(buttons) do b:Paint(pal) end
    end
    for _, def in ipairs(items or {}) do
        local bw = def.width or max(36, #(def.label or "") * 7 + 14)
        local b = H.createMiniButton(f, def.label or def.key, bw, ((opts and opts.height) or 26) - 4,
            (opts and opts.fontSize) or 11, function() ctrl:SetActive(def.key, false) end)
        b:SetPoint("LEFT", f, "LEFT", x, 0)
        b._active = (def.key == activeKey)
        buttons[def.key] = b
        x = x + bw + 2
    end
    f:SetWidth(x + 2)
    return ctrl
end

function H.createBadge(parent, text, variant, opts)
    local T = ns.Theme
    if T and type(T.CreateBadgePill) == "function" then
        return T.CreateBadgePill(parent, text, variant, opts)
    end
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(80, (opts and opts.height) or 20)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    local lbl = H.makeFS(f, (opts and opts.fontSize) or 10, "semibold", "CENTER")
    lbl:SetPoint("LEFT", f, "LEFT", 4, 0)
    lbl:SetPoint("RIGHT", f, "RIGHT", -4, 0)
    lbl:SetText(text or "")
    local pill = { frame = f, label = lbl, bg = bg, variant = variant or "neutral" }
    function pill:SetVariant(newVar, newText)
        if newVar then self.variant = newVar end
        if newText ~= nil then lbl:SetText(tostring(newText)) end
        local pal = H.getPalette()
        local tr = pal.pillTrack or { 1, 1, 1, 0.10 }
        bg:SetColorTexture(tr[1], tr[2], tr[3], tr[4] or 0.12)
        H.setTextColor(lbl, pal.textSecondary)
        f:SetWidth(max(36, #(lbl:GetText() or "") * 6 + ((opts and opts.padX) or 12)))
    end
    pill:SetVariant(variant or "neutral", text or "")
    return pill
end

function H.createScrollbar(body)
    local track = body:CreateTexture(nil, "BORDER")
    track:SetPoint("TOPRIGHT", body, "TOPRIGHT", -1, -2)
    track:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -1, 2)
    track:SetWidth(3)
    track:Hide()

    local thumb = body:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(3)
    thumb:Hide()

    local sb = { track = track, thumb = thumb, body = body }
    function sb:Update(total, visible, offset)
        local maxOff = max(0, (total or 0) - (visible or 1))
        if maxOff <= 0 then
            self.track:Hide()
            self.thumb:Hide()
            return
        end
        local bh = max(24, (H.safeNum(self.body:GetHeight(), 160) or 160) - 4)
        local th = max(18, floor(bh * (visible / total) + 0.5))
        local travel = max(0, bh - th)
        local ratio = H.clamp((offset or 0) / maxOff, 0, 1)
        self.track:Show()
        self.thumb:ClearAllPoints()
        self.thumb:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -1, -2 - floor(travel * ratio + 0.5))
        self.thumb:SetSize(3, th)
        self.thumb:Show()
    end
    function sb:Paint(pal)
        pal = pal or H.getPalette()
        local sep = pal.separator or { 1, 1, 1, 0.14 }
        local tm = pal.textMuted or { 0.6, 0.6, 0.65, 0.7 }
        self.track:SetColorTexture(sep[1], sep[2], sep[3], 0.18)
        self.thumb:SetColorTexture(tm[1], tm[2], tm[3], 0.58)
    end
    return sb
end

function H.samplePoints(points, maxPts)
    local n = type(points) == "table" and #points or 0
    if n <= maxPts or maxPts < 1 then return points or {} end
    if maxPts == 1 then return { points[n] } end
    local out = {}
    for i = 1, maxPts do
        local bStart = floor(((i - 1) * n) / maxPts) + 1
        local bEnd = floor((i * n) / maxPts)
        if bStart < 1 then bStart = 1 end
        if bEnd < bStart then bEnd = bStart end
        if bEnd > n then bEnd = n end
        if bStart == bEnd then
            out[i] = points[bStart]
        else
            local firstPt = points[bStart]
            local lastPt = points[bEnd]
            local metaPt = (i == 1) and firstPt or lastPt
            local openV = H.safeNum(firstPt.open, H.safeNum(firstPt.value, 0)) or 0
            local closeV = H.safeNum(lastPt.close, H.safeNum(lastPt.value, 0)) or 0
            local loV, hiV = min(openV, closeV), max(openV, closeV)
            local maxVol = 0
            local lastV2 = nil
            local hasOhlc = (firstPt.open ~= nil or firstPt.high ~= nil or firstPt.low ~= nil or lastPt.close ~= nil)
            for k = bStart, bEnd do
                local pt = points[k]
                if type(pt) == "table" then
                    local pv = H.safeNum(pt.value, nil)
                    local plo = H.safeNum(pt.low, pv)
                    local phi = H.safeNum(pt.high, pv)
                    if plo ~= nil and plo < loV then loV = plo end
                    if phi ~= nil and phi > hiV then hiV = phi end
                    if pv ~= nil then
                        if pv < loV then loV = pv end
                        if pv > hiV then hiV = pv end
                    end
                    local pvol = H.safeNum(pt.volume, 0) or 0
                    if pvol > maxVol then maxVol = pvol end
                    local pv2 = H.safeNum(pt.value2, nil)
                    if pv2 ~= nil and pv2 > 0 then lastV2 = pv2 end
                    if pt.open ~= nil or pt.high ~= nil or pt.low ~= nil or pt.close ~= nil then
                        hasOhlc = true
                    end
                end
            end
            local agg = {
                label = metaPt.label,
                day = metaPt.day,
                d = metaPt.d,
                h = metaPt.h,
                ts = metaPt.ts,
                value = H.safeNum(lastPt.value, closeV) or closeV,
                volume = maxVol,
                value2 = lastV2,
            }
            if hasOhlc then
                agg.open = openV
                agg.high = hiV
                agg.low = loV
                agg.close = closeV
            end
            out[i] = agg
        end
    end
    return out
end

function H.findStock(snap, key)
    if type(snap) ~= "table" then return nil end
    if key then
        for _, s in ipairs(snap.allStocks or {}) do
            if s.key == key then return s end
        end
        for _, s in ipairs(snap.stocks or {}) do
            if s.key == key then return s end
        end
    end
    if type(snap.selectedStock) == "table" then return snap.selectedStock end
    if snap.stocks and snap.stocks[1] then return snap.stocks[1] end
    if snap.allStocks and snap.allStocks[1] then return snap.allStocks[1] end
    return nil
end

function H.emptySnapshot(econKey, rangeKey, filterKey, freshness)
    return {
        econKey = econKey or "Normal-Horde",
        rangeKey = rangeKey or "7d",
        filterKey = filterKey or "all",
        allStocks = {},
        stocks = {},
        mostActive = {},
        slides = {
            { id = "vol_price", kind = "vol_price", title = "Market Supply vs Min Price", points = {} },
            { id = "wealth", kind = "wealth", title = "Net Worth Trajectory", points = {} },
            { id = "profit", kind = "profit", title = "Realized AH Profit", points = {} },
            { id = "craft_spread", kind = "craft_spread", title = "Craft Cost vs Sale Spread", points = {} },
        },
        headlines = {
            {
                id = "empty_1",
                category = "sales",
                severity = "info",
                title = "Star items in Watchlist or run an AH scan to populate live GoblinTV feeds",
                detail = "Your top crafted recipes, heavily bought reagents, and Watchlist favorites appear automatically.",
            },
        },
        kpis = {
            todayProfit = 0,
            todaySalesCount = 0,
            yesterdayProfit = 0,
            netWorth = 0,
            netWorthDeltaCopper = 0,
            netWorthDeltaPct = 0,
            topMover = nil,
        },
        timing = {
            econKey = econKey or "Normal-Horde",
            freshnessText = freshness or "Live",
            bestSellText = "--",
            bestBuyText = "--",
            watchlistCount = 0,
            trackedCraftsCount = 0,
        },
    }
end

---------------------------------------------------------------------------------------------------
-- Panel Builders (Zero Allocations After Create)
---------------------------------------------------------------------------------------------------
function Builders.buildStudioBackdrop(ctx)
    local view = ctx.view
    local studioBg = view:CreateTexture(nil, "BACKGROUND", nil, -6)
    studioBg:SetAllPoints(view)

    local studioBeams = view:CreateTexture(nil, "BACKGROUND", nil, -5)
    studioBeams:SetAllPoints(view)
    studioBeams:SetTexture(C.BLOOMBERG_ROOT .. "studio_bg", "CLAMP", "CLAMP")
    studioBeams:SetTexCoord(0, 1, 1, 0)

    local studioVignette = view:CreateTexture(nil, "BACKGROUND", nil, -4)
    studioVignette:SetAllPoints(view)

    local studioFrameEdges = {}
    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        local edge = view:CreateTexture(nil, "BORDER", nil, -2)
        if side == "top" then
            edge:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
            edge:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
            edge:SetHeight(1)
        elseif side == "bottom" then
            edge:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
            edge:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
            edge:SetHeight(1)
        elseif side == "left" then
            edge:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
            edge:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
            edge:SetWidth(1)
        else
            edge:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
            edge:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
            edge:SetWidth(1)
        end
        edge:Hide()
        studioFrameEdges[#studioFrameEdges + 1] = edge
    end

    ctx.studioBg = studioBg
    ctx.studioBeams = studioBeams
    ctx.studioVignette = studioVignette
    ctx.studioFrameEdges = studioFrameEdges
    view.studioBg = studioBg
    view.studioBeams = studioBeams
    view.studioVignette = studioVignette
    view.studioFrameEdges = studioFrameEdges
end

function Builders.buildBanner(ctx)
    local banner = CreateFrame("Frame", nil, ctx.view)
    banner:SetHeight(32)
    banner.bg = banner:CreateTexture(nil, "BACKGROUND", nil, 0)
    banner.bg:SetAllPoints()
    banner.botSep = banner:CreateTexture(nil, "BORDER", nil, 1)
    banner.botSep:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", 0, 0)
    banner.botSep:SetPoint("BOTTOMRIGHT", banner, "BOTTOMRIGHT", 0, 0)
    banner.botSep:SetHeight(1)

    local bloomBadge = CreateFrame("Frame", nil, banner)
    bloomBadge:SetSize(76, 20)
    bloomBadge:SetPoint("LEFT", banner, "LEFT", 2, 0)
    bloomBadge.bg = bloomBadge:CreateTexture(nil, "BACKGROUND")
    bloomBadge.bg:SetAllPoints()
    bloomBadge.label = H.makeFS(bloomBadge, 10, "semibold", "CENTER")
    bloomBadge.label:SetPoint("CENTER", bloomBadge, "CENTER", 0, 0)
    bloomBadge.label:SetText("GOBLINTV")

    local greetingFs = H.makeFS(banner, 14, "semibold", "LEFT")
    greetingFs:SetPoint("LEFT", bloomBadge, "RIGHT", 8, 0)
    greetingFs:SetText(H.getGreeting(ctx.opts.getPlayerName and ctx.opts.getPlayerName()))

    local metaPill = H.createBadge(banner, "Normal-Horde | Live", "neutral", { height = 20, fontSize = 10, padX = 12 })
    metaPill.frame:SetPoint("LEFT", greetingFs, "RIGHT", 8, 0)

    local modeSeg = H.createSegmented(banner, {
        { key = "bloomberg", label = "GoblinTV",      width = 88 },
        { key = "brief",     label = "Morning Brief", width = 102 },
        { key = "classic",   label = "Market Pulse",  width = 96 },
    }, {
        height = 26,
        fontSize = 11,
        activeKey = "bloomberg",
        onChange = function(k)
            local m = (k == "classic" or k == "brief") and k or "bloomberg"
            ctx.state.mode = m
            if type(_G.MerchantMasterDB) == "table" then
                _G.MerchantMasterDB.dashboardMode = m
            end
            if type(ctx.opts.onModeChange) == "function" then
                ctx.opts.onModeChange(m)
            end
        end,
    })
    modeSeg.frame:SetPoint("RIGHT", banner, "RIGHT", -2, 0)
    if type(modeSeg.buttons) == "table" then
        H.attachTooltip(modeSeg.buttons.bloomberg, "GoblinTV Mode", "Multi-pane broadcast market terminal with live stage charts and ticker rail.")
        H.attachTooltip(modeSeg.buttons.brief, "Morning Brief Mode", "Executive summary of AH profit, wealth breakdown, and reagent price drops.")
        H.attachTooltip(modeSeg.buttons.classic, "Market Pulse Mode", "Classic Market Pulse overview with top crafts and outliers.")
    end

    local rangeSeg = H.createSegmented(banner, {
        { key = "24h", label = "24h", width = 34 },
        { key = "7d",  label = "7d",  width = 32 },
        { key = "14d", label = "14d", width = 36 },
        { key = "30d", label = "30d", width = 36 },
    }, {
        height = 26,
        fontSize = 11,
        activeKey = ctx.state.rangeKey,
        onChange = function(k)
            if not C.RANGE_DAYS[k] then return end
            ctx.state.rangeKey = k
            ctx.state.lastRenderSig = nil
            if type(_G.MerchantMasterDB) == "table" then
                _G.MerchantMasterDB.dashboardBriefRange = k
            end
            ctx.view:Refresh(false)
        end,
    })
    rangeSeg.frame:SetPoint("RIGHT", modeSeg.frame, "LEFT", -8, 0)
    if type(rangeSeg.buttons) == "table" then
        for rk, btn in pairs(rangeSeg.buttons) do
            H.attachTooltip(btn, "Time Range (" .. tostring(rk):upper() .. ")", "Filter charts, price moves, and sales summary to this window.")
        end
    end

    ctx.banner = banner
    ctx.bloomBadge = bloomBadge
    ctx.greetingFs = greetingFs
    ctx.metaPill = metaPill
    ctx.modeSeg = modeSeg
    ctx.rangeSeg = rangeSeg
    ctx.view.banner = banner
    ctx.view.bloomBadge = bloomBadge
    ctx.view.greetingFs = greetingFs
    ctx.view.metaPill = metaPill
    ctx.view.modeSeg = modeSeg
    ctx.view.rangeSeg = rangeSeg
end

function Builders.buildStagePanel(ctx)
    local panel = H.createCard(ctx.view, "cardBg", "border", "cyan", 31)

    -- Top broadcast bar (34px)
    local hdr = CreateFrame("Frame", nil, panel)
    hdr:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
    hdr:SetHeight(34)

    local liveDot = hdr:CreateTexture(nil, "ARTWORK")
    liveDot:SetSize(8, 8)
    liveDot:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    liveDot:SetTexture(H.asset("circle_fill", "circle_fill"))

    local slideBadge = CreateFrame("Frame", nil, hdr)
    slideBadge:SetSize(92, 18)
    slideBadge:SetPoint("LEFT", liveDot, "RIGHT", 6, 0)
    slideBadge.bg = slideBadge:CreateTexture(nil, "BACKGROUND")
    slideBadge.bg:SetAllPoints()
    slideBadge.label = H.makeFS(slideBadge, 9, "semibold", "CENTER")
    slideBadge.label:SetPoint("CENTER", slideBadge, "CENTER", 0, 0)
    slideBadge.label:SetText("PRICE & VOL")

    local autoBtn = H.createMiniButton(hdr, "Auto: On", 62, 20, 10, function()
        ctx.view:ToggleAutoRotate()
    end)
    autoBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    H.attachTooltip(autoBtn, "Auto-Rotate Broadcast Stage", "Click to pause or resume automatic slide and ticker rail rotation.")

    local nextBtn = H.createMiniButton(hdr, ">", 20, 20, 10, function()
        ctx.view:NextSlide(true)
    end)
    nextBtn:SetPoint("RIGHT", autoBtn, "LEFT", -4, 0)
    H.attachTooltip(nextBtn, "Next Slide", "Advance Broadcast Stage to the next market chart.")

    local counterFs = H.makeFS(hdr, 10, "semibold", "CENTER")
    counterFs:SetWidth(28)
    counterFs:SetPoint("RIGHT", nextBtn, "LEFT", -2, 0)
    counterFs:SetText("1/4")

    local prevBtn = H.createMiniButton(hdr, "<", 20, 20, 10, function()
        ctx.view:PrevSlide(true)
    end)
    prevBtn:SetPoint("RIGHT", counterFs, "LEFT", -2, 0)
    H.attachTooltip(prevBtn, "Previous Slide", "Go back to the previous Broadcast Stage chart.")

    local styleBtn = H.createMiniButton(hdr, "Line", 54, 20, 10, function()
        ctx.view:ToggleChartStyle()
    end)
    styleBtn:SetPoint("RIGHT", prevBtn, "LEFT", -4, 0)
    styleBtn._active = false
    H.attachTooltip(styleBtn, "Toggle Chart Style", "Switch Broadcast Stage and Spotlight between Smooth Line and Candlestick charts.")

    local unpinBtn = H.createMiniButton(hdr, "Unpin", 44, 20, 10, function()
        ctx.state.pinnedKey = nil
        ctx.view:Refresh(false)
    end)
    unpinBtn:SetPoint("RIGHT", styleBtn, "LEFT", -4, 0)
    unpinBtn._accent = true
    unpinBtn._active = true
    unpinBtn:Hide()
    H.attachTooltip(unpinBtn, "Unpin Broadcast Stage", "Resume normal Broadcast Stage slide lineup.")

    local titleFs = H.makeFS(hdr, 12, "semibold", "LEFT")
    titleFs:SetPoint("LEFT", slideBadge, "RIGHT", 8, 0)
    titleFs:SetPoint("RIGHT", styleBtn, "LEFT", -8, 0)
    titleFs:SetText("Broadcast Stage")

    local hdrSep = panel:CreateTexture(nil, "BORDER")
    hdrSep:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -34)
    hdrSep:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -34)
    hdrSep:SetHeight(1)

    -- Main chart canvas
    local canvas = CreateFrame("Frame", nil, panel)
    canvas:EnableMouse(true)
    canvas:SetScript("OnEnter", function() ctx.state.stageHovered = true end)
    canvas:SetScript("OnLeave", function() ctx.state.stageHovered = false end)

    local plotWell = H.createPlotWell(canvas)

    local legendFs = H.makeFS(canvas, 9, "semibold", "RIGHT")
    legendFs:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -68, -2)

    local volMaxFs = H.makeFS(canvas, 9, "semibold", "LEFT")
    volMaxFs:SetPoint("TOPLEFT", canvas, "TOPLEFT", 8, -2)
    volMaxFs:SetPoint("TOPRIGHT", legendFs, "TOPLEFT", -8, 0)

    local refLabelFs = H.makeFS(canvas, 10, "semibold", "LEFT")
    refLabelFs:Hide()

    local emptyFs = H.makeFS(canvas, 11, "regular", "CENTER")
    emptyFs:SetPoint("LEFT", canvas, "LEFT", 12, 4)
    emptyFs:SetPoint("RIGHT", canvas, "RIGHT", -12, 4)
    emptyFs:SetWordWrap(true)
    if emptyFs.SetMaxLines then emptyFs:SetMaxLines(2) end
    emptyFs:SetText("No chart data yet - scan the AH or record ledger activity")
    emptyFs:Hide()

    local hGrid, yLabels, yPillBgs = {}, {}, {}
    for i = 1, 3 do
        local gl = canvas:CreateTexture(nil, "BACKGROUND", nil, 2)
        gl:SetHeight(1)
        gl:Hide()
        hGrid[i] = gl
        local yp = canvas:CreateTexture(nil, "BACKGROUND", nil, 4)
        yp:SetSize(60, 14)
        yp:Hide()
        yPillBgs[i] = yp
        local yl = H.makeFS(canvas, 10, "regular", "RIGHT")
        yl:SetWidth(60)
        yl:Hide()
        yLabels[i] = yl
    end

    local vGrid = {}
    for i = 1, 4 do
        local vg = canvas:CreateTexture(nil, "BACKGROUND", nil, 2)
        vg:SetWidth(1)
        vg:Hide()
        vGrid[i] = vg
    end

    local xLabels = {}
    for i = 1, C.MAX_X_LABELS do
        local xl = H.makeFS(canvas, 10, "regular", "CENTER")
        xl:SetWidth(60)
        xl:Hide()
        xLabels[i] = xl
    end

    local volSep = canvas:CreateTexture(nil, "ARTWORK", nil, 1)
    volSep:SetHeight(1)
    volSep:Hide()

    local volPool, bodyPool, dotPool, hoverPool = {}, {}, {}, {}
    for i = 1, C.MAX_STAGE_PTS do
        local vb = canvas:CreateTexture(nil, "ARTWORK", nil, 0)
        vb:Hide()
        volPool[i] = vb

        local bd = canvas:CreateTexture(nil, "ARTWORK", nil, 3)
        bd:Hide()
        bodyPool[i] = bd

        local dt = canvas:CreateTexture(nil, "ARTWORK", nil, 4)
        dt:SetSize(5, 5)
        dt:SetTexture(H.asset("circle_fill", "circle_fill"))
        dt:Hide()
        dotPool[i] = dt

        local hb = CreateFrame("Button", nil, canvas)
        hb:Hide()
        hb:SetScript("OnEnter", function(self)
            ctx.state.stageHovered = true
            Render.showStageTooltip(ctx, self)
        end)
        hb:SetScript("OnLeave", function()
            ctx.state.stageHovered = false
            ctx.state.stageCrosshairActive = false
            if ctx.stage and ctx.stage.crosshairEase then ctx.stage.crosshairEase:Stop() end
            if canvas.crosshair then canvas.crosshair:Hide() end
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        hoverPool[i] = hb
    end

    local refDots = {}
    for i = 1, C.MAX_REF_DOTS do
        local d = canvas:CreateTexture(nil, "ARTWORK", nil, 1)
        d:SetHeight(1)
        d:Hide()
        refDots[i] = d
    end

    local zeroLine = canvas:CreateTexture(nil, "ARTWORK", nil, 1)
    zeroLine:SetHeight(1)
    zeroLine:Hide()

    local crosshair = canvas:CreateTexture(nil, "OVERLAY", nil, 1)
    crosshair:SetWidth(1)
    crosshair:Hide()
    canvas.crosshair = crosshair
    local crosshairEase = H.attachAlphaEase(crosshair, 0.085, 0.25, 1.0)

    local areaPool = H.createTexPool(canvas, C.MAX_STAGE_AREA_STRIPS, "BACKGROUND", 3)
    local wickPool = H.createLinePool(canvas, C.MAX_STAGE_PTS, "ARTWORK", 2)
    local glowPool = H.createLinePool(canvas, C.MAX_STAGE_CURVE_SEGS, "ARTWORK", 2)
    local linePool = H.createLinePool(canvas, C.MAX_STAGE_CURVE_SEGS, "ARTWORK", 3)
    local line2Pool = H.createLinePool(canvas, C.MAX_STAGE_CURVE_SEGS, "ARTWORK", 4)

    -- Bottom lower-third tickerStrip (36px)
    local tickerStrip = CreateFrame("Frame", nil, panel)
    tickerStrip:SetHeight(36)
    tickerStrip:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 1, 1)
    tickerStrip:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -1, 1)
    tickerStrip.bg = tickerStrip:CreateTexture(nil, "BACKGROUND", nil, 2)
    tickerStrip.bg:SetAllPoints()
    tickerStrip.topSep = tickerStrip:CreateTexture(nil, "BORDER", nil, 2)
    tickerStrip.topSep:SetPoint("TOPLEFT", tickerStrip, "TOPLEFT", 0, 0)
    tickerStrip.topSep:SetPoint("TOPRIGHT", tickerStrip, "TOPRIGHT", 0, 0)
    tickerStrip.topSep:SetHeight(1)
    tickerStrip.leftBar = tickerStrip:CreateTexture(nil, "ARTWORK", nil, 2)
    tickerStrip.leftBar:SetWidth(3)
    tickerStrip.leftBar:SetPoint("TOPLEFT", tickerStrip, "TOPLEFT", 0, -1)
    tickerStrip.leftBar:SetPoint("BOTTOMLEFT", tickerStrip, "BOTTOMLEFT", 0, 0)

    local kpiCells, kpiDivs = {}, {}
    local kpiTitles = { "TODAY PROFIT", "NET WORTH", "TOP MOVER" }
    for idx = 1, 3 do
        local cell = CreateFrame("Button", nil, tickerStrip)
        local leftInset = (idx == 1) and 12 or 10
        cell.kLabel = H.makeFS(cell, 9, "semibold", "LEFT")
        cell.kLabel:SetPoint("TOPLEFT", cell, "TOPLEFT", leftInset, -4)
        cell.kLabel:SetPoint("TOPRIGHT", cell, "TOPRIGHT", -6, -4)
        cell.kLabel:SetText(kpiTitles[idx])

        cell.kVal = H.makeFS(cell, 12, "bold", "LEFT")
        cell.kVal:SetPoint("BOTTOMLEFT", cell, "BOTTOMLEFT", leftInset, 3)
        cell.kVal:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -6, 3)
        cell.kVal:SetText("--")

        if idx == 3 then
            cell.hl = cell:CreateTexture(nil, "BACKGROUND", nil, 3)
            cell.hl:SetPoint("TOPLEFT", cell, "TOPLEFT", 1, -1)
            cell.hl:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -1, 1)
            cell.hl:Hide()
            cell._hlEase = H.attachAlphaEase(cell.hl, 0.085, 0.25, 1.0)
            cell:SetScript("OnEnter", function(self)
                local tm = ctx.state.snap and ctx.state.snap.kpis and ctx.state.snap.kpis.topMover
                if not (type(tm) == "table" and tm.key ~= nil) then
                    if self._hlEase then self._hlEase:Stop() end
                    self.hl:Hide()
                    return
                end
                local r, g, b, a = H.getHoverColor(H.getPalette())
                self.hl:SetColorTexture(r, g, b, a)
                self.hl:Show()
                if self._hlEase then self._hlEase:Play(false) end
            end)
            cell:SetScript("OnLeave", function(self)
                if self._hlEase then self._hlEase:Stop() end
                self.hl:Hide()
            end)
            cell:SetScript("OnClick", function()
                local tm = ctx.state.snap and ctx.state.snap.kpis and ctx.state.snap.kpis.topMover
                if type(tm) == "table" and tm.key ~= nil then
                    ctx.view:SelectStock(tm.key, false)
                end
            end)
        end
        H.attachTooltip(cell, kpiTitles[idx], function(self)
            local valTxt = self._fullTip or ((self.kVal and self.kVal.GetText) and self.kVal:GetText()) or "--"
            if idx == 3 then
                local tm = ctx.state.snap and ctx.state.snap.kpis and ctx.state.snap.kpis.topMover
                if type(tm) == "table" and tm.key ~= nil then
                    return tostring(valTxt) .. "\nClick to focus in Market Spotlight."
                end
            end
            return tostring(valTxt)
        end)
        kpiCells[idx] = cell

        if idx < 3 then
            local dv = tickerStrip:CreateTexture(nil, "BORDER", nil, 2)
            dv:SetWidth(1)
            kpiDivs[idx] = dv
        end
    end

    ctx.stage = {
        panel = panel, hdr = hdr, liveDot = liveDot, slideBadge = slideBadge,
        titleFs = titleFs, styleBtn = styleBtn, prevBtn = prevBtn, counterFs = counterFs, nextBtn = nextBtn,
        autoBtn = autoBtn, unpinBtn = unpinBtn, hdrSep = hdrSep,
        canvas = canvas, plotWell = plotWell, volSep = volSep,
        legendFs = legendFs, volMaxFs = volMaxFs, refLabelFs = refLabelFs,
        emptyFs = emptyFs, hGrid = hGrid, vGrid = vGrid, yLabels = yLabels, yPillBgs = yPillBgs, xLabels = xLabels,
        volPool = volPool, bodyPool = bodyPool, dotPool = dotPool,
        hoverPool = hoverPool, refDots = refDots, zeroLine = zeroLine,
        crosshair = crosshair, crosshairEase = crosshairEase,
        areaPool = areaPool, wickPool = wickPool, glowPool = glowPool, linePool = linePool, line2Pool = line2Pool,
        tickerStrip = tickerStrip, kpiCells = kpiCells, kpiDivs = kpiDivs,
        _lastPadT = 22,
    }
    ctx.view.stagePanel = panel
    ctx.view.stageCanvas = canvas
    ctx.view.tickerStrip = tickerStrip
    ctx.view._stage = ctx.stage
end

function Builders.buildNewsPanel(ctx)
    local panel = H.createCard(ctx.view, "cardBg", "border", "amber", 30)

    local hdr = CreateFrame("Frame", nil, panel)
    hdr:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
    hdr:SetHeight(34)

    local titleFs = H.makeFS(hdr, 14, "bold", "LEFT")
    titleFs:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    titleFs:SetText("Top News")

    local filterDefs = {
        { key = "all",   label = "All",   w = 34, tipTitle = "All Headlines", tipBody = "Show all craft cost moves, reagent deals, and sales headlines." },
        { key = "costs", label = "Costs", w = 44, tipTitle = "Craft Cost Headlines", tipBody = "Filter headlines to craft cost spikes and drops." },
        { key = "deals", label = "Deals", w = 44, tipTitle = "Reagent Deal Headlines", tipBody = "Filter headlines to reagent price-drop alerts." },
        { key = "sales", label = "Sales", w = 44, tipTitle = "Sales Headlines", tipBody = "Filter headlines to notable AH sales activity." },
    }
    local filterBtns = {}
    local rightAnchor = nil
    for i = #filterDefs, 1, -1 do
        local def = filterDefs[i]
        local b = H.createMiniButton(hdr, def.label, def.w, 18, 10, function()
            ctx.state.newsFilter = def.key
            ctx.state.newsOffset = 0
            Render.paintNewsFilters(ctx)
            Render.renderNews(ctx)
        end, true)
        H.attachTooltip(b, def.tipTitle, def.tipBody)
        if not rightAnchor then
            b:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
        else
            b:SetPoint("RIGHT", rightAnchor, "LEFT", -3, 0)
        end
        b._filterKey = def.key
        filterBtns[def.key] = b
        rightAnchor = b
    end

    local statusPill = CreateFrame("Frame", nil, hdr)
    statusPill:SetSize(78, 18)
    statusPill:SetPoint("RIGHT", rightAnchor, "LEFT", -8, 0)
    statusPill.bg = statusPill:CreateTexture(nil, "BACKGROUND", nil, 0)
    statusPill.bg:SetAllPoints()
    local spTop = statusPill:CreateTexture(nil, "BORDER", nil, 1)
    spTop:SetPoint("TOPLEFT", 0, 0); spTop:SetPoint("TOPRIGHT", 0, 0); spTop:SetHeight(1)
    local spBot = statusPill:CreateTexture(nil, "BORDER", nil, 1)
    spBot:SetPoint("BOTTOMLEFT", 0, 0); spBot:SetPoint("BOTTOMRIGHT", 0, 0); spBot:SetHeight(1)
    local spLeft = statusPill:CreateTexture(nil, "BORDER", nil, 1)
    spLeft:SetPoint("TOPLEFT", 0, 0); spLeft:SetPoint("BOTTOMLEFT", 0, 0); spLeft:SetWidth(1)
    local spRight = statusPill:CreateTexture(nil, "BORDER", nil, 1)
    spRight:SetPoint("TOPRIGHT", 0, 0); spRight:SetPoint("BOTTOMRIGHT", 0, 0); spRight:SetWidth(1)
    statusPill.edges = { spTop, spBot, spLeft, spRight }
    statusPill.label = H.makeFS(statusPill, 9, "semibold", "CENTER")
    statusPill.label:SetPoint("LEFT", statusPill, "LEFT", 4, 0)
    statusPill.label:SetPoint("RIGHT", statusPill, "RIGHT", -4, 0)
    statusPill.label:SetText("Auto | 12s")
    if statusPill.EnableMouse then statusPill:EnableMouse(true) end
    H.attachTooltip(statusPill, "Broadcast Feed Cadence", function()
        return ctx.state.autoRotate
            and "Auto-rotation active (12s stage cycle). Click Auto in Stage header to pause."
            or "Live feed mode (auto-rotation paused). Click Auto in Stage header to resume."
    end)

    titleFs:SetPoint("RIGHT", statusPill, "LEFT", -8, 0)

    local hdrSep = panel:CreateTexture(nil, "BORDER")
    hdrSep:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -34)
    hdrSep:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -34)
    hdrSep:SetHeight(1)

    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -37)
    body:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -6, 6)
    if body.EnableMouseWheel then body:EnableMouseWheel(true) end
    body:SetScript("OnMouseWheel", function(_, delta)
        local list = ctx.state.filteredNews or {}
        local maxOff = max(0, #list - ctx.state.visibleNewsRows)
        local nextOff = H.clamp(ctx.state.newsOffset - (delta > 0 and 1 or -1), 0, maxOff)
        if nextOff ~= ctx.state.newsOffset then
            ctx.state.newsOffset = nextOff
            Render.renderNews(ctx)
        end
    end)

    local sb = H.createScrollbar(body)
    local emptyFs = H.makeFS(body, 11, "regular", "CENTER")
    emptyFs:SetPoint("LEFT", body, "LEFT", 12, 0)
    emptyFs:SetPoint("RIGHT", body, "RIGHT", -12, 0)
    emptyFs:SetWordWrap(true)
    if emptyFs.SetMaxLines then emptyFs:SetMaxLines(2) end
    emptyFs:SetText("No market headlines for this filter")
    emptyFs:Hide()

    local rows = {}
    for i = 1, C.MAX_NEWS_ROWS do
        local row = CreateFrame("Button", nil, body)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints()
        row.hl:Hide()
        row._hlEase = H.attachAlphaEase(row.hl, 0.085, 0.25, 1.0)

        row.dot = row:CreateTexture(nil, "ARTWORK")
        row.dot:SetSize(10, 10)
        row.dot:SetPoint("LEFT", row, "LEFT", 7, 0)
        row.dot:SetTexture(H.asset("icon_chevron_down", "icon_chevron_down"))
        row.dot:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)

        row.badge = CreateFrame("Frame", nil, row)
        row.badge:SetSize(60, 17)
        row.badge:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        row.badge.bg = row.badge:CreateTexture(nil, "BACKGROUND")
        row.badge.bg:SetAllPoints()
        row.badge.label = H.makeFS(row.badge, 9, "semibold", "CENTER")
        row.badge.label:SetPoint("CENTER", row.badge, "CENTER", 0, 0)

        row.titleFs = H.makeFS(row, 11, "regular", "LEFT")
        row.titleFs:SetPoint("LEFT", row.dot, "RIGHT", 6, 0)
        row.titleFs:SetPoint("RIGHT", row.badge, "LEFT", -8, 0)
        row._isLead = false
        row._modeSig = nil

        row.sep = row:CreateTexture(nil, "BORDER")
        row.sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
        row.sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
        row.sep:SetHeight(1)

        row:SetScript("OnEnter", function(self)
            local r, g, b, a = H.getHoverColor(H.getPalette())
            self.hl:SetColorTexture(r, g, b, a)
            self.hl:Show()
            if self._hlEase then self._hlEase:Play(false) end
            Render.showNewsTooltip(ctx, self)
        end)
        row:SetScript("OnLeave", function(self)
            if self._hlEase then self._hlEase:Stop() end
            self.hl:Hide()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(self)
            local story = self._story
            if not story then return end
            if _G.IsShiftKeyDown and _G.IsShiftKeyDown() and story.cartItemID then
                ctx.addToCart(story.cartItemID, story.cartQty or 1, story.cartName or story.title)
                return
            end
            if story.stockKey then
                ctx.view:SelectStock(story.stockKey, false)
            end
            local id = H.safeNum(story.itemID, 0) or 0
            local sp = H.safeNum(story.spellID, 0) or 0
            if sp > 0 then
                ctx.openDeep({ kind = "recipe", spellID = sp, itemID = id > 0 and id or nil, name = story.cartName or story.title })
            elseif id > 0 then
                ctx.openDeep({ kind = "item", itemID = id, name = story.cartName or story.title })
            end
        end)
        row:Hide()
        rows[i] = row
    end

    ctx.news = {
        panel = panel, hdr = hdr, titleFs = titleFs, statusPill = statusPill, filterBtns = filterBtns,
        hdrSep = hdrSep, body = body, sb = sb, emptyFs = emptyFs, rows = rows,
    }
    ctx.view.newsPanel = panel
    ctx.view._news = ctx.news
end

function Builders.createSpotlightGraphSlot(parent, ctx, defaultTitle, withStyleChip)
    local slot = CreateFrame("Frame", nil, parent)

    local plotWell = H.createPlotWell(slot)

    local titleFs = H.makeFS(slot, 10, "bold", "RIGHT")
    titleFs:SetPoint("TOPRIGHT", slot, "TOPRIGHT", -60, -2)
    titleFs:SetText(defaultTitle or "")

    local legendFs = nil
    local styleChip = nil
    if withStyleChip then
        legendFs = H.makeFS(slot, 9, "semibold", "LEFT")
        legendFs:SetPoint("TOPLEFT", slot, "TOPLEFT", 4, -2)

        styleChip = H.createMiniButton(slot, "Line", 46, 14, 9, function()
            ctx.view:ToggleChartStyle()
        end)
        styleChip:SetPoint("TOPRIGHT", slot, "TOPRIGHT", -2, 0)
        styleChip._active = false
        H.attachTooltip(styleChip, "Toggle Chart Style", "Switch Spotlight and Broadcast Stage between Smooth Line and Candlestick charts.")
    end

    local midGrid = slot:CreateTexture(nil, "BACKGROUND", nil, 2)
    midGrid:SetHeight(1)
    midGrid:Hide()

    local vGrid = {}
    for i = 1, 3 do
        local vg = slot:CreateTexture(nil, "BACKGROUND", nil, 2)
        vg:SetWidth(1)
        vg:Hide()
        vGrid[i] = vg
    end

    local hiPillBg = slot:CreateTexture(nil, "BACKGROUND", nil, 4)
    hiPillBg:SetSize(54, 13)
    hiPillBg:Hide()
    local midPillBg = slot:CreateTexture(nil, "BACKGROUND", nil, 4)
    midPillBg:SetSize(54, 13)
    midPillBg:Hide()
    local loPillBg = slot:CreateTexture(nil, "BACKGROUND", nil, 4)
    loPillBg:SetSize(54, 13)
    loPillBg:Hide()

    local hiFs = H.makeFS(slot, 9, "regular", "RIGHT")
    hiFs:SetPoint("TOPRIGHT", slot, "TOPRIGHT", -3, -18)
    local midFs = H.makeFS(slot, 9, "regular", "RIGHT")
    midFs:Hide()
    local loFs = H.makeFS(slot, 9, "regular", "RIGHT")
    loFs:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -3, 17)

    local xLabels = {}
    for i = 1, C.MAX_SPOT_X_LABELS do
        local jh = (i == 1) and "LEFT" or ((i == 2) and "RIGHT" or "CENTER")
        local xl = H.makeFS(slot, 9, "regular", jh)
        if i == 1 then
            xl:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 4, 2)
        elseif i == 2 then
            xl:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -60, 2)
        else
            xl:SetWidth(48)
            xl:Hide()
        end
        xLabels[i] = xl
    end

    local emptyFs = H.makeFS(slot, 10, "regular", "CENTER")
    emptyFs:SetPoint("LEFT", slot, "LEFT", 10, 0)
    emptyFs:SetPoint("RIGHT", slot, "RIGHT", -10, 0)
    emptyFs:SetWordWrap(true)
    if emptyFs.SetMaxLines then emptyFs:SetMaxLines(2) end
    emptyFs:SetText(withStyleChip and "Select a stock on the right rail" or "")
    emptyFs:Hide()

    local bodyPool, dotPool = {}, {}
    for i = 1, C.MAX_SPOT_SEGS + 1 do
        local b = slot:CreateTexture(nil, "ARTWORK", nil, 3)
        b:Hide()
        bodyPool[i] = b

        local dt = slot:CreateTexture(nil, "ARTWORK", nil, 4)
        dt:SetSize(5, 5)
        dt:SetTexture(H.asset("circle_fill", "circle_fill"))
        dt:Hide()
        dotPool[i] = dt
    end
    local baseDots = {}
    for i = 1, C.MAX_SPOT_BASE do
        local d = slot:CreateTexture(nil, "ARTWORK", nil, 1)
        d:SetHeight(1)
        d:Hide()
        baseDots[i] = d
    end
    local areaPool = H.createTexPool(slot, C.MAX_SPOT_AREA_STRIPS, "BACKGROUND", 3)
    local wickPool = H.createLinePool(slot, C.MAX_SPOT_SEGS + 1, "ARTWORK", 2)
    local glowPool = H.createLinePool(slot, C.MAX_SPOT_CURVE_SEGS, "ARTWORK", 2)
    local linePool = H.createLinePool(slot, C.MAX_SPOT_CURVE_SEGS, "ARTWORK", 3)

    return {
        frame = slot,
        defaultTitle = defaultTitle,
        plotWell = plotWell,
        titleFs = titleFs,
        legendFs = legendFs,
        styleChip = styleChip,
        midGrid = midGrid,
        vGrid = vGrid,
        hiPillBg = hiPillBg,
        midPillBg = midPillBg,
        loPillBg = loPillBg,
        hiFs = hiFs,
        midFs = midFs,
        loFs = loFs,
        xLabels = xLabels,
        emptyFs = emptyFs,
        bodyPool = bodyPool,
        dotPool = dotPool,
        baseDots = baseDots,
        areaPool = areaPool,
        wickPool = wickPool,
        glowPool = glowPool,
        linePool = linePool,
    }
end

function Builders.buildSpotlightPanel(ctx)
    local panel = H.createCard(ctx.view, "cardBg", "border", "cyan", 33, "blue")

    -- Header (34px)
    local hdr = CreateFrame("Frame", nil, panel)
    hdr:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
    hdr:SetHeight(34)

    local icon = hdr:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", hdr, "LEFT", 10, 0)

    local deepBtn = H.createMiniButton(hdr, "Deep >", 46, 20, 10, function()
        local st = ctx.state.selectedStock
        if not st then return end
        if st.kind == "recipe" and st.spellID then
            ctx.openDeep({ kind = "recipe", spellID = st.spellID, itemID = st.itemID, name = st.name, icon = st.icon })
        elseif st.itemID then
            ctx.openDeep({ kind = "item", itemID = st.itemID, name = st.name, icon = st.icon })
        end
    end)
    deepBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    H.attachTooltip(deepBtn, "Open Deep Analysis", "Inspect full price history, supply trends, and crafting breakdown.")

    local pinBtn = H.createMiniButton(hdr, "Pin", 38, 20, 10, function()
        local st = ctx.state.selectedStock
        if not st then return end
        if ctx.state.pinnedKey == st.key then
            ctx.state.pinnedKey = nil
            ctx.view:Refresh(false)
        else
            ctx.view:SelectStock(st.key, true)
        end
    end)
    pinBtn:SetPoint("RIGHT", deepBtn, "LEFT", -3, 0)
    pinBtn._accent = true
    H.attachTooltip(pinBtn, function()
        local st = ctx.state.selectedStock
        return (st and ctx.state.pinnedKey == st.key) and "Unpin from Broadcast Stage" or "Pin to Broadcast Stage"
    end, "Lock or release this stock on the primary Broadcast Stage chart.")

    local starBtn = CreateFrame("Button", nil, hdr)
    starBtn:SetSize(22, 22)
    starBtn:SetPoint("RIGHT", pinBtn, "LEFT", -3, 0)
    starBtn.icon = starBtn:CreateTexture(nil, "ARTWORK")
    starBtn.icon:SetSize(14, 14)
    starBtn.icon:SetPoint("CENTER", starBtn, "CENTER", 0, 0)
    starBtn.icon:SetTexture(H.asset("icon_star", "icon_star"))
    starBtn:SetScript("OnClick", function()
        local st = ctx.state.selectedStock
        if not st then return end
        local WL = ns.Watchlist
        if WL and type(WL.Toggle) == "function" then
            WL.Toggle({
                key = st.key,
                kind = st.kind,
                itemID = st.itemID,
                spellID = st.spellID,
                name = st.name,
            })
        end
    end)
    starBtn:SetScript("OnEnter", function(self)
        local st = ctx.state.selectedStock
        if not (_G.GameTooltip and st) then return end
        _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
        _G.GameTooltip:ClearLines()
        _G.GameTooltip:AddLine(st.isWatched and "Remove from Watchlist" or "Add to Watchlist", 1, 0.82, 0.2)
        H.liftTooltip()
        _G.GameTooltip:Show()
    end)
    starBtn:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    local titleFs = H.makeFS(hdr, 15, "bold", "LEFT")
    titleFs:SetPoint("LEFT", icon, "RIGHT", 7, 0)
    titleFs:SetPoint("RIGHT", starBtn, "LEFT", -4, 0)
    titleFs:SetText("Market Spotlight")

    local hdrSep = panel:CreateTexture(nil, "BORDER")
    hdrSep:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -34)
    hdrSep:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -34)
    hdrSep:SetHeight(1)

    -- Compact Left-Clustered Price Band (y = -39)
    local priceFs = H.makeFS(panel, 14, "bold", "LEFT")
    priceFs:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -39)
    priceFs:SetText("--")

    local deltaSubFs = H.makeFS(panel, 11, "bold", "LEFT")
    deltaSubFs:SetPoint("LEFT", priceFs, "RIGHT", 8, 0)
    deltaSubFs:SetText("")

    local deltaFs = H.makeFS(panel, 11, "bold", "LEFT")
    deltaFs:SetPoint("LEFT", deltaSubFs, "RIGHT", 6, 0)
    deltaFs:SetText("")

    -- Compact 2-Row Stat Matrix (y = -61 / -76, sep at -93)
    local stat1L = H.makeFS(panel, 10, "regular", "LEFT")
    stat1L:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -61)
    stat1L:SetPoint("TOPRIGHT", panel, "TOP", -4, -61)
    local stat1R = H.makeFS(panel, 10, "regular", "RIGHT")
    stat1R:SetPoint("TOPLEFT", panel, "TOP", 4, -61)
    stat1R:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -61)

    local stat2L = H.makeFS(panel, 10, "regular", "LEFT")
    stat2L:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -76)
    stat2L:SetPoint("TOPRIGHT", panel, "TOP", -4, -76)
    local stat2R = H.makeFS(panel, 10, "regular", "RIGHT")
    stat2R:SetPoint("TOPLEFT", panel, "TOP", 4, -76)
    stat2R:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -76)

    local statSep = panel:CreateTexture(nil, "BORDER")
    statSep:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -93)
    statSep:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -93)
    statSep:SetHeight(1)

    -- Dual Stacked Spotlight Canvas (1 Month top + Intraday 24h bottom)
    local canvas = CreateFrame("Button", nil, panel)
    canvas:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -97)
    canvas:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -8, 8)
    canvas:SetScript("OnClick", function()
        local st = ctx.state.selectedStock
        if st and st.key then ctx.view:SelectStock(st.key, true) end
    end)
    canvas:SetScript("OnEnter", function(self)
        Render.showStockTooltip(ctx, self, ctx.state.selectedStock, "Click chart to pin to Broadcast Stage")
    end)
    canvas:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    local topGraph = Builders.createSpotlightGraphSlot(canvas, ctx, "1 Month", true)
    local botGraph = Builders.createSpotlightGraphSlot(canvas, ctx, "Intraday (24h)", false)

    ctx.spot = {
        panel = panel, hdr = hdr, icon = icon, titleFs = titleFs,
        starBtn = starBtn, pinBtn = pinBtn, deepBtn = deepBtn, hdrSep = hdrSep,
        priceFs = priceFs, deltaFs = deltaFs, deltaSubFs = deltaSubFs,
        stat1L = stat1L, stat1R = stat1R, stat2L = stat2L, stat2R = stat2R, statSep = statSep,
        canvas = canvas, topGraph = topGraph, botGraph = botGraph,
        -- Backwards-compatible aliases to topGraph
        plotWell = topGraph.plotWell, legendFs = topGraph.legendFs, styleChip = topGraph.styleChip,
        midGrid = topGraph.midGrid, vGrid = topGraph.vGrid,
        hiPillBg = topGraph.hiPillBg, loPillBg = topGraph.loPillBg,
        hiFs = topGraph.hiFs, loFs = topGraph.loFs,
        xStartFs = topGraph.xLabels[1], xEndFs = topGraph.xLabels[2], emptyFs = topGraph.emptyFs,
        bodyPool = topGraph.bodyPool, dotPool = topGraph.dotPool, baseDots = topGraph.baseDots,
        areaPool = topGraph.areaPool, wickPool = topGraph.wickPool,
        glowPool = topGraph.glowPool, linePool = topGraph.linePool,
    }
    ctx.view.spotlightPanel = panel
end

function Builders.buildActivePanel(ctx)
    local panel = H.createCard(ctx.view, "cardBg", "border", "neutral", 25)

    local hdr = CreateFrame("Frame", nil, panel)
    hdr:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
    hdr:SetHeight(28)

    local titleFs = H.makeFS(hdr, 11, "semibold", "LEFT")
    titleFs:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    titleFs:SetText("MOST ACTIVE")

    local subFs = H.makeFS(hdr, 9, "regular", "RIGHT")
    subFs:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)
    subFs:SetText("30D LEDGER")

    local hdrSep = panel:CreateTexture(nil, "BORDER")
    hdrSep:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -28)
    hdrSep:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -28)
    hdrSep:SetHeight(1)

    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -30)
    body:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -4, 4)

    local emptyFs = H.makeFS(body, 10, "regular", "CENTER")
    emptyFs:SetPoint("LEFT", body, "LEFT", 10, 0)
    emptyFs:SetPoint("RIGHT", body, "RIGHT", -10, 0)
    emptyFs:SetWordWrap(true)
    if emptyFs.SetMaxLines then emptyFs:SetMaxLines(2) end
    emptyFs:SetText("No ledger activity yet")
    emptyFs:Hide()

    local rows = {}
    for i = 1, C.MAX_ACT_ROWS do
        local row = CreateFrame("Button", nil, body)
        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints()
        row.hl:Hide()
        row._hlEase = H.attachAlphaEase(row.hl, 0.085, 0.25, 1.0)

        row.selBar = row:CreateTexture(nil, "ARTWORK")
        row.selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
        row.selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 2)
        row.selBar:SetWidth(2)
        row.selBar:Hide()

        row.deltaFs = H.makeFS(row, 10, "semibold", "RIGHT")
        row.deltaFs:SetWidth(58)
        row.deltaFs:SetPoint("RIGHT", row, "RIGHT", -6, 0)

        row.priceFs = H.makeFS(row, 11, "semibold", "RIGHT")
        row.priceFs:SetWidth(56)
        row.priceFs:SetPoint("RIGHT", row.deltaFs, "LEFT", -4, 0)

        row.countFs = H.makeFS(row, 10, "regular", "RIGHT")
        row.countFs:SetWidth(32)
        row.countFs:SetPoint("RIGHT", row.priceFs, "LEFT", -4, 0)

        row.nameFs = H.makeFS(row, 11, "semibold", "LEFT")
        row.nameFs:SetPoint("LEFT", row, "LEFT", 7, 0)
        row.nameFs:SetPoint("RIGHT", row.countFs, "LEFT", -4, 0)

        row.sep = row:CreateTexture(nil, "BORDER")
        row.sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
        row.sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
        row.sep:SetHeight(1)

        row:SetScript("OnEnter", function(self)
            local r, g, b, a = H.getHoverColor(H.getPalette())
            self.hl:SetColorTexture(r, g, b, a)
            self.hl:Show()
            if self._hlEase then self._hlEase:Play(false) end
            Render.showStockTooltip(ctx, self, self._stock, "Click to inspect in Market Spotlight")
        end)
        row:SetScript("OnLeave", function(self)
            if self._hlEase then self._hlEase:Stop() end
            self.hl:Hide()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(self)
            if self._stock and self._stock.key then
                ctx.view:SelectStock(self._stock.key, false)
            end
        end)
        row:Hide()
        rows[i] = row
    end

    panel:Hide()
    ctx.active = {
        panel = panel, hdr = hdr, titleFs = titleFs, subFs = subFs,
        hdrSep = hdrSep, body = body, emptyFs = emptyFs, rows = rows,
    }
    ctx.view.activePanel = panel
    ctx.view._active = ctx.active
end

function Builders.buildTimingPanel(ctx)
    local panel = H.createCard(ctx.view, "cardAltBg", "border", "amber", 24)

    local hdrLeftFs = H.makeFS(panel, 12, "bold", "LEFT")
    hdrLeftFs:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -7)
    hdrLeftFs:SetText("Peak Windows")

    local watchBtn = H.createMiniButton(panel, "Watchlist >", 72, 18, 10, function()
        if type(ctx.opts.onOpenWatchlist) == "function" then
            ctx.opts.onOpenWatchlist()
        elseif ns.app and type(ns.app.setTab) == "function" then
            ns.app.setTab("watchlist")
        end
    end)
    watchBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -7)
    H.attachTooltip(watchBtn, "Open Watchlist", "Jump to the Watchlist tab to manage favorited crafts and items.")

    local hdrDiv = panel:CreateTexture(nil, "BORDER", nil, 2)
    hdrDiv:SetSize(1, 13)
    hdrDiv:SetPoint("LEFT", hdrLeftFs, "RIGHT", 6, 0)

    local hdrRightFs = H.makeFS(panel, 12, "bold", "LEFT")
    hdrRightFs:SetPoint("LEFT", hdrDiv, "RIGHT", 6, 0)
    hdrRightFs:SetPoint("RIGHT", watchBtn, "LEFT", -6, 0)
    hdrRightFs:SetText("Best |cffFF9230Trade|r Hours")

    local hdrSep = panel:CreateTexture(nil, "BORDER", nil, 1)
    hdrSep:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -27)
    hdrSep:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -27)
    hdrSep:SetHeight(1)

    local line1 = H.makeFS(panel, 11, "bold", "LEFT")
    line1:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -34)
    line1:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -34)
    line1:SetText("Peak Sell: --  |  Best Buy: --")

    local calloutFs = H.makeFS(panel, 12, "bold", "LEFT")
    calloutFs:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -52)
    calloutFs:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -52)
    calloutFs:SetText("Scan AH for Live Trade Windows")

    local line2 = H.makeFS(panel, 10, "regular", "LEFT")
    line2:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -70)
    line2:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -70)
    line2:SetText("Normal-Horde")

    if panel.EnableMouse then panel:EnableMouse(true) end
    panel:SetScript("OnEnter", function(self)
        if not _G.GameTooltip then return end
        local tt = _G.GameTooltip
        local tm = (ctx.state.snap and ctx.state.snap.timing) or {}
        local st = ctx.state.selectedStock
        local sellTxt = (st and st.bestSellText and st.bestSellText ~= "--" and st.bestSellText)
            or (tm.bestSellText and tm.bestSellText ~= "--" and tm.bestSellText)
            or "Open AH to scan"
        local buyTxt = (st and st.bestBuyText and st.bestBuyText ~= "--" and st.bestBuyText)
            or (tm.bestBuyText and tm.bestBuyText ~= "--" and tm.bestBuyText)
            or "Open AH to scan"
        tt:SetOwner(self, "ANCHOR_TOP")
        tt:ClearLines()
        tt:AddLine("Market Windows", 1, 0.82, 0.2)
        if st and st.name then
            tt:AddDoubleLine("Selected", tostring(st.name), 0.75, 0.78, 0.84, 1, 1, 1)
        end
        tt:AddDoubleLine("Best Sell", tostring(sellTxt), 0.75, 0.78, 0.84, 0.35, 0.9, 0.5)
        tt:AddDoubleLine("Best Buy", tostring(buyTxt), 0.75, 0.78, 0.84, 0.45, 0.8, 1.0)
        tt:AddDoubleLine("Economy", tostring(tm.econKey or "Normal-Horde"), 0.75, 0.78, 0.84, 0.92, 0.94, 0.98)
        tt:AddDoubleLine("Tracked", format("%d watched | %d crafts",
            floor(H.safeNum(tm.watchlistCount, 0) or 0),
            floor(H.safeNum(tm.trackedCraftsCount, 0) or 0)), 0.75, 0.78, 0.84, 0.92, 0.94, 0.98)
        H.liftTooltip()
        tt:Show()
    end)
    panel:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    ctx.timing = {
        panel = panel, hdrLeftFs = hdrLeftFs, hdrDiv = hdrDiv, hdrRightFs = hdrRightFs, hdrSep = hdrSep,
        watchBtn = watchBtn, line1 = line1, calloutFs = calloutFs, line2 = line2,
    }
    ctx.view.timingPanel = panel
    ctx.view._timing = ctx.timing
end

function Builders.buildRailPanel(ctx)
    local panel = H.createCard(ctx.view, "cardAltBg", "border", "amber", 28, "amber")

    local filterBar = CreateFrame("Frame", nil, panel)
    filterBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6)
    filterBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -6)
    filterBar:SetHeight(22)

    local defs = {
        { key = "all",       label = "All",    tipTitle = "All Tracked Stocks", tipBody = "Show all watched items, active crafts, and traded goods." },
        { key = "watchlist", label = "Favs",   tipTitle = "Watchlist Favorites", tipBody = "Show only items and recipes starred on your Watchlist." },
        { key = "crafts",    label = "Crafts", tipTitle = "Tracked Crafts", tipBody = "Show craftable recipes with live margin and cost data." },
        { key = "reagents",  label = "Mats",   tipTitle = "Tracked Reagents & Mats", tipBody = "Show standalone reagents and trade materials." },
    }
    local function filterRailStocks(allStocks, filterKey)
        local Model = ns.DashboardBloombergModel
        if Model and type(Model.FilterStocks) == "function" then
            return Model.FilterStocks(allStocks, filterKey)
        end
        local out = {}
        for i = 1, #(allStocks or {}) do
            local st = allStocks[i]
            local keep = true
            if filterKey == "watchlist" then
                keep = (st.isWatched == true)
            elseif filterKey == "crafts" then
                keep = (st.kind == "recipe" or (st.craftCount or 0) > 0)
            elseif filterKey == "reagents" then
                local buyC = st.buyCount or 0
                local craftC = st.craftCount or 0
                keep = (st.kind == "item")
                    and ((buyC > 0 and buyC >= craftC) or (craftC == 0 and st.isReagent == true))
            end
            if keep then out[#out + 1] = st end
        end
        return out
    end

    local filterBtns = {}
    for idx, def in ipairs(defs) do
        local b = H.createMiniButton(filterBar, def.label, 42, 22, 10, function()
            ctx.state.filterKey = def.key
            ctx.state.railOffset = 0
            Render.paintRailFilters(ctx)
            local canAnim = H.isViewVisible(ctx.view) and not H.animationsDisabled()
            if ctx.state.snap and type(ctx.state.snap.allStocks) == "table" then
                ctx.state.snap.filterKey = def.key
                ctx.state.snap.stocks = filterRailStocks(ctx.state.snap.allStocks, def.key)
                if not ctx.state.selectedKey and ctx.state.snap.stocks[1] then
                    ctx.state.selectedStock = ctx.state.snap.stocks[1]
                    ctx.state.selectedKey = ctx.state.selectedStock.key
                end
                if canAnim then
                    Render.animateRailTransition(ctx, 0)
                else
                    Render.renderRail(ctx)
                end
            else
                ctx.view:Refresh(false, nil, canAnim and { animateRail = true } or nil)
            end
            if ctx.armRailTimer and ctx.state.autoRotate then ctx.armRailTimer() end
        end)
        b._filterKey = def.key
        H.attachTooltip(b, def.tipTitle, def.tipBody)
        b:HookScript("OnEnter", function() ctx.state.railHovered = true end)
        b:HookScript("OnLeave", function() ctx.state.railHovered = false end)
        filterBtns[idx] = b
    end

    local hdrSep = panel:CreateTexture(nil, "BORDER")
    hdrSep:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -32)
    hdrSep:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -32)
    hdrSep:SetHeight(1)

    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -35)
    body:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -4, C.RAIL_FOOTER_H + 5)
    if body.EnableMouseWheel then
        body:EnableMouseWheel(true)
        body:SetScript("OnMouseWheel", function(_, delta)
            local list = (ctx.state.snap and ctx.state.snap.stocks) or {}
            local maxOff = max(0, #list - ctx.state.visibleRailTiles)
            local nextOff = H.clamp(ctx.state.railOffset - (delta > 0 and 1 or -1), 0, maxOff)
            if nextOff ~= ctx.state.railOffset then
                ctx.state.railOffset = nextOff
                Render.renderRail(ctx)
                if ctx.armRailTimer and ctx.state.autoRotate then ctx.armRailTimer() end
            end
        end)
    end

    local tileClip = CreateFrame("Frame", nil, body)
    tileClip:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    tileClip:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -5, 0)
    if tileClip.SetClipsChildren then tileClip:SetClipsChildren(true) end

    local sb = H.createScrollbar(body)
    local emptyFs = H.makeFS(body, 11, "regular", "CENTER")
    emptyFs:SetPoint("LEFT", body, "LEFT", 10, 0)
    emptyFs:SetPoint("RIGHT", body, "RIGHT", -10, 0)
    emptyFs:SetWordWrap(true)
    if emptyFs.SetMaxLines then emptyFs:SetMaxLines(3) end
    emptyFs:SetText("No stocks in this filter.\nStar items in Watchlist.")
    emptyFs:Hide()

    local tiles = {}
    for i = 1, C.MAX_RAIL_TILES do
        local tile = CreateFrame("Button", nil, tileClip)
        tile:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        tile.plateBg = tile:CreateTexture(nil, "BACKGROUND", nil, 0)
        tile.plateBg:SetAllPoints(tile)
        tile.plateBg:Hide()

        tile.glowBg = tile:CreateTexture(nil, "BACKGROUND", nil, 1)
        tile.glowBg:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 1, 1)
        tile.glowBg:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
        tile.glowBg:SetHeight(24)
        tile.glowBg:Hide()

        tile.hl = tile:CreateTexture(nil, "BACKGROUND", nil, 2)
        tile.hl:SetPoint("TOPLEFT", tile, "TOPLEFT", 1, -1)
        tile.hl:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
        tile.hl:Hide()
        tile._hlEase = H.attachAlphaEase(tile.hl, 0.085, 0.25, 1.0)

        local eTop = tile:CreateTexture(nil, "BORDER", nil, 1)
        eTop:SetPoint("TOPLEFT", tile, "TOPLEFT", 0, 0)
        eTop:SetPoint("TOPRIGHT", tile, "TOPRIGHT", 0, 0)
        eTop:SetHeight(1)
        eTop:Hide()
        local eBot = tile:CreateTexture(nil, "BORDER", nil, 1)
        eBot:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 0, 0)
        eBot:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", 0, 0)
        eBot:SetHeight(1)
        eBot:Hide()
        local eLeft = tile:CreateTexture(nil, "BORDER", nil, 1)
        eLeft:SetPoint("TOPLEFT", tile, "TOPLEFT", 0, 0)
        eLeft:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 0, 0)
        eLeft:SetWidth(1)
        eLeft:Hide()
        local eRight = tile:CreateTexture(nil, "BORDER", nil, 1)
        eRight:SetPoint("TOPRIGHT", tile, "TOPRIGHT", 0, 0)
        eRight:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", 0, 0)
        eRight:SetWidth(1)
        eRight:Hide()
        tile.edges = { eTop, eBot, eLeft, eRight }

        tile.selBar = tile:CreateTexture(nil, "ARTWORK", nil, 2)
        tile.selBar:SetPoint("TOPLEFT", tile, "TOPLEFT", 1, -1)
        tile.selBar:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 1, 1)
        tile.selBar:SetWidth(3)
        tile.selBar:Hide()

        tile.nameFs = H.makeFS(tile, 12, "bold", "LEFT")
        tile.nameFs:SetPoint("TOPLEFT", tile, "TOPLEFT", 9, -7)

        tile.chgFs = H.makeFS(tile, 11, "bold", "LEFT")
        tile.chgFs:SetPoint("LEFT", tile.nameFs, "RIGHT", 6, 0)

        tile.priceFs = H.makeFS(tile, 12, "bold", "LEFT")
        tile.priceFs:SetPoint("TOPLEFT", tile, "TOPLEFT", 9, -24)

        tile.pctFs = H.makeFS(tile, 11, "bold", "LEFT")
        tile.pctFs:SetPoint("LEFT", tile.priceFs, "RIGHT", 6, 0)

        tile.spark = CreateFrame("Frame", nil, tile)
        tile.spark:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 9, 6)
        tile.spark:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -9, 6)
        tile.spark:SetHeight(24)

        tile.baseDots = {}
        for d = 1, C.MAX_RAIL_BASE do
            local dot = tile.spark:CreateTexture(nil, "ARTWORK", nil, 0)
            dot:SetHeight(1)
            dot:Hide()
            tile.baseDots[d] = dot
        end
        tile.vDivDots = {}
        for d = 1, C.MAX_RAIL_VDIV do
            local vdot = tile.spark:CreateTexture(nil, "ARTWORK", nil, 1)
            vdot:SetWidth(1)
            vdot:Hide()
            tile.vDivDots[d] = vdot
        end
        tile.linePool = H.createLinePool(tile.spark, C.MAX_RAIL_CURVE_SEGS, "ARTWORK", 2)

        tile:SetScript("OnEnter", function(self)
            ctx.state.railHovered = true
            local r, g, b, a = H.getHoverColor(H.getPalette())
            self.hl:SetColorTexture(r, g, b, a)
            self.hl:Show()
            if self._hlEase then self._hlEase:Play(false) end
            Render.showStockTooltip(ctx, self, self._stock, "Click: Spotlight | Double-click: Pin Stage | Right-click: Deep")
        end)
        tile:SetScript("OnLeave", function(self)
            ctx.state.railHovered = false
            if self._hlEase then self._hlEase:Stop() end
            self.hl:Hide()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        tile:SetScript("OnClick", function(self, button)
            local st = self._stock
            if not st then return end
            if button == "RightButton" then
                if st.kind == "recipe" and st.spellID then
                    ctx.openDeep({ kind = "recipe", spellID = st.spellID, itemID = st.itemID, name = st.name, icon = st.icon })
                elseif st.itemID then
                    ctx.openDeep({ kind = "item", itemID = st.itemID, name = st.name, icon = st.icon })
                end
            else
                ctx.view:SelectStock(st.key, false)
            end
        end)
        tile:SetScript("OnDoubleClick", function(self)
            if self._stock and self._stock.key then
                ctx.view:SelectStock(self._stock.key, true)
            end
        end)
        H.attachRailTileAnims(tile, i, ctx)
        tile:Hide()
        tiles[i] = tile
    end

    local footer = CreateFrame("Frame", nil, panel)
    footer:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 1, 1)
    footer:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -1, 1)
    footer:SetHeight(C.RAIL_FOOTER_H)
    footer.bg = footer:CreateTexture(nil, "BACKGROUND", nil, 1)
    footer.bg:SetAllPoints()
    footer.topSep = footer:CreateTexture(nil, "BORDER", nil, 2)
    footer.topSep:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
    footer.topSep:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
    footer.topSep:SetHeight(1)
    footer.brandFs = H.makeFS(footer, 18, "bold", "LEFT")
    footer.brandFs:SetPoint("TOPLEFT", footer, "TOPLEFT", 10, -7)
    footer.brandFs:SetPoint("TOPRIGHT", footer, "TOPRIGHT", -10, -7)
    footer.brandFs:SetText("GoblinTV")
    footer.timeFs = H.makeFS(footer, 9, "regular", "LEFT")
    footer.timeFs:SetPoint("BOTTOMLEFT", footer, "BOTTOMLEFT", 10, 7)
    footer.timeFs:SetPoint("BOTTOMRIGHT", footer, "BOTTOMRIGHT", -10, 7)
    footer.timeFs:SetText("--:-- ST")

    ctx.rail = {
        panel = panel, filterBar = filterBar, filterBtns = filterBtns,
        hdrSep = hdrSep, body = body, tileClip = tileClip, sb = sb, emptyFs = emptyFs, tiles = tiles,
        footer = footer,
    }
    ctx.view.railPanel = panel
    ctx.view._rail = ctx.rail
end

---------------------------------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------------------------------
function Render.showStageTooltip(ctx, hitBtn)
    local pt = hitBtn and hitBtn._pt
    local slide = ctx.state.activeSlide
    if not (_G.GameTooltip and pt and slide) then return end
    local pal = H.getPalette()
    if ctx.stage.crosshair and hitBtn._cx then
        local sep = pal.accentOrange or { 1, 0.6, 0.18, 0.7 }
        local padT = ctx.stage._lastPadT or 22
        ctx.stage.crosshair:ClearAllPoints()
        ctx.stage.crosshair:SetPoint("BOTTOMLEFT", ctx.stage.canvas, "BOTTOMLEFT", hitBtn._cx, 26)
        ctx.stage.crosshair:SetPoint("TOPLEFT", ctx.stage.canvas, "TOPLEFT", hitBtn._cx, -padT)
        ctx.stage.crosshair:SetColorTexture(sep[1], sep[2], sep[3], 0.58)
        ctx.stage.crosshair:Show()
        if ctx.stage.crosshairEase then
            ctx.stage.crosshairEase:Play(ctx.state.stageCrosshairActive == true)
        end
        ctx.state.stageCrosshairActive = true
    end

    local tt = _G.GameTooltip
    tt:SetOwner(hitBtn, "ANCHOR_TOP")
    tt:ClearLines()
    tt:AddLine(tostring(slide.title or "Broadcast Stage"), 1, 0.82, 0.2)
    if pt.label then
        tt:AddDoubleLine("Period", tostring(pt.label), 0.75, 0.78, 0.84, 1, 1, 1)
    end
    local val = H.safeNum(pt.value, 0) or 0
    local isProfit = (slide.kind == "profit" or slide.id == "profit")
    local primaryLbl = isProfit and "AH Profit"
        or ((slide.kind == "wealth" or slide.id == "wealth") and "Net Worth"
        or (slide.series1Label or "Min Price"))
    if slide.kind == "vol_price" and pt.open and pt.high and pt.low and pt.close then
        local isUp = (pt.close >= pt.open)
        local ur, ug, ub = isUp and 0.25 or 1.0, isUp and 0.90 or 0.36, isUp and 0.48 or 0.34
        local isHourly = (pt.h ~= nil and pt.d == nil)
            or (slide.rangeKey == "24h")
            or (ctx.state.snap and ctx.state.snap.rangeKey == "24h")
        tt:AddDoubleLine("Open / Close", format("%s -> %s", H.formatCopper(pt.open, false), H.formatCopper(pt.close, false)),
            0.75, 0.78, 0.84, ur, ug, ub)
        tt:AddDoubleLine(isHourly and "Hour Range (Lo - Hi)" or "Day Range (Lo - Hi)",
            format("%s - %s", H.formatCopper(pt.low, false), H.formatCopper(pt.high, false)),
            0.75, 0.78, 0.84, 0.92, 0.94, 0.98)
    else
        tt:AddDoubleLine(primaryLbl, H.formatCopper(val, isProfit), 0.75, 0.78, 0.84, 0.3, 0.9, 0.45)
    end

    local v2 = H.safeNum(pt.value2, nil)
    if v2 ~= nil and v2 > 0 then
        tt:AddDoubleLine(slide.series2Label or "Craft Cost", H.formatCopper(v2, false), 0.75, 0.78, 0.84, 1.0, 0.65, 0.25)
        local netMult = H.safeNum(slide.netMult, nil)
        if netMult == nil then
            local Model = ns.DashboardBloombergModel
            local ek = (ctx.state.snap and ctx.state.snap.econKey) or nil
            if Model and type(Model.GetAHCutSettings) == "function" then
                local _, _, _, nm = Model.GetAHCutSettings(ek)
                netMult = nm
            else
                local dbRef = (not H.isSecret(_G.MerchantMasterDB) and type(_G.MerchantMasterDB) == "table") and _G.MerchantMasterDB or nil
                local applyCut = not (dbRef and not H.isSecret(dbRef.applyAHCut) and dbRef.applyAHCut == false)
                local cutRate = 0.05
                if type(ns.GetDynamicAHCut) == "function" then
                    local okDC, dc = pcall(ns.GetDynamicAHCut, ek)
                    local ndc = okDC and H.safeNum(dc, nil) or nil
                    if ndc ~= nil and ndc >= 0 and ndc < 0.99 then cutRate = ndc end
                end
                netMult = applyCut and (1 - cutRate) or 1.0
            end
        end
        local netSale = floor(val * netMult + 0.5)
        local vSell = H.safeNum(slide.vendorSell, nil)
        if vSell and vSell > 0 and vSell > netSale then
            netSale = floor(vSell + 0.5)
        end
        local spread = netSale - v2
        local spreadLbl = (netMult < 0.9999) and "Net Spread" or "Spread"
        tt:AddDoubleLine(spreadLbl, H.formatCopper(spread, true), 0.75, 0.78, 0.84, spread >= 0 and 0.3 or 1.0, spread >= 0 and 0.9 or 0.35, 0.35)
    end

    local vol = H.safeNum(pt.volume, 0) or 0
    if vol > 0 then
        tt:AddDoubleLine("Supply Volume", format("%d listed", floor(vol + 0.5)), 0.75, 0.78, 0.84, 0.55, 0.80, 1.0)
    end

    local rv = H.safeNum(slide.refValue, nil)
    if rv and (isProfit and rv ~= 0 or (not isProfit and rv > 0)) then
        local cmpVal = (slide.refLabel == "Your Avg Craft Cost" and v2 ~= nil and v2 > 0) and v2 or val
        local diffPct = (rv ~= 0) and (((cmpVal - rv) / abs(rv)) * 100) or 0
        tt:AddDoubleLine(slide.refLabel or "Reference", format("%s (%s)", H.formatCopper(rv, isProfit), H.formatPct(diffPct)),
            0.75, 0.78, 0.84, 1, 0.82, 0.35)
    end
    H.liftTooltip()
    tt:Show()
end

function Render.showNewsTooltip(ctx, row)
    local story = row and row._story
    if not (_G.GameTooltip and story) then return end
    local tt = _G.GameTooltip
    tt:SetOwner(row, "ANCHOR_TOP")
    tt:ClearLines()
    tt:AddLine(tostring(story.title or story.headline or ""), 1, 0.82, 0.2, true)
    if story.detail and story.detail ~= "" then
        tt:AddLine(tostring(story.detail), 0.9, 0.92, 0.95, true)
    end
    local hint = story.cartItemID
        and "Left-click: Deep Analysis | Shift-click: Add to Cart"
        or "Left-click: Inspect / Deep Analysis"
    tt:AddLine(hint, 0.6, 0.7, 0.82, true)
    H.liftTooltip()
    tt:Show()
end

function Render.showStockTooltip(ctx, owner, st, hintText)
    if not (_G.GameTooltip and st) then return end
    local tt = _G.GameTooltip
    tt:SetOwner(owner, "ANCHOR_LEFT")
    tt:ClearLines()
    tt:AddLine(tostring(st.name or st.shortName or "Stock"), 1, 0.82, 0.2)
    local price = H.safeNum(st.primaryPrice, H.safeNum(st.ahPrice, 0)) or 0
    tt:AddDoubleLine("Current Price", H.formatCopper(price, false), 0.75, 0.78, 0.84, 1, 1, 1)
    if st.deltaCopper ~= nil or st.deltaPct ~= nil then
        tt:AddDoubleLine("Change", format("%s (%s)", H.formatCopper(st.deltaCopper or 0, true), H.formatPct(st.deltaPct or 0)),
            0.75, 0.78, 0.84, (st.deltaCopper or 0) >= 0 and 0.3 or 1.0, (st.deltaCopper or 0) >= 0 and 0.9 or 0.35, 0.35)
    end
    local vol = H.safeNum(st.vol, H.safeNum(st.listedQty, 0)) or 0
    if vol > 0 then
        tt:AddDoubleLine("Listed Supply", tostring(floor(vol + 0.5)), 0.75, 0.78, 0.84, 0.55, 0.80, 1.0)
    end
    if st.craftCost and st.craftCost > 0 then
        tt:AddDoubleLine("Craft Cost", H.formatCopper(st.craftCost, false), 0.75, 0.78, 0.84, 1.0, 0.72, 0.30)
    end
    if st.netProfit ~= nil then
        tt:AddDoubleLine("Est. Profit", H.formatCopper(st.netProfit, true), 0.75, 0.78, 0.84,
            st.netProfit >= 0 and 0.3 or 1.0, st.netProfit >= 0 and 0.9 or 0.35, 0.35)
    end
    if st.ledgerAvgBuyPrice and st.ledgerAvgBuyPrice > 0 then
        tt:AddDoubleLine("Your Avg Buy", H.formatCopper(st.ledgerAvgBuyPrice, false), 0.75, 0.78, 0.84, 0.9, 0.9, 0.95)
    elseif st.ledgerAvgCraftCost and st.ledgerAvgCraftCost > 0 then
        tt:AddDoubleLine("Your Avg Craft", H.formatCopper(st.ledgerAvgCraftCost, false), 0.75, 0.78, 0.84, 0.9, 0.9, 0.95)
    end
    if st.bestSellText and st.bestSellText ~= "--" then
        tt:AddDoubleLine("Best Sell", tostring(st.bestSellText), 0.75, 0.78, 0.84, 0.35, 0.9, 0.5)
    end
    if st.bestBuyText and st.bestBuyText ~= "--" then
        tt:AddDoubleLine("Best Buy", tostring(st.bestBuyText), 0.75, 0.78, 0.84, 0.45, 0.8, 1.0)
    end
    if hintText then
        tt:AddLine(hintText, 0.6, 0.7, 0.82, true)
    end
    H.liftTooltip()
    tt:Show()
end

---------------------------------------------------------------------------------------------------
-- Rendering Routines (Zero Allocations)
---------------------------------------------------------------------------------------------------
function H.placeHoverHitbox(hb, canvas, padL, padB, plotW, plotH, xCoords, i, n)
    local leftX = (i <= 1) and padL or floor((xCoords[i - 1] + xCoords[i]) * 0.5 + 0.5)
    local rightX = (i >= n) and (padL + plotW) or floor((xCoords[i] + xCoords[i + 1]) * 0.5 + 0.5)
    leftX = H.clamp(leftX, padL, padL + plotW - 1)
    rightX = H.clamp(rightX, leftX + 1, padL + plotW)
    hb:ClearAllPoints()
    hb:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", leftX, padB)
    hb:SetSize(max(1, rightX - leftX), plotH)
    hb:Show()
end

function Render.hideStagePools(s)
    if s.plotWell then s.plotWell:Hide() end
    if s.volSep then s.volSep:Hide() end
    for i = 1, #s.volPool do s.volPool[i]:Hide() end
    for i = 1, #s.bodyPool do s.bodyPool[i]:Hide() end
    for i = 1, #s.dotPool do s.dotPool[i]:Hide() end
    for i = 1, #s.wickPool do s.wickPool[i]:Hide() end
    for i = 1, #s.linePool do s.linePool[i]:Hide() end
    for i = 1, #s.line2Pool do s.line2Pool[i]:Hide() end
    if s.glowPool then
        for i = 1, #s.glowPool do s.glowPool[i]:Hide() end
    end
    if s.areaPool then
        for i = 1, #s.areaPool do s.areaPool[i]:Hide() end
    end
    for i = 1, #s.hoverPool do s.hoverPool[i]:Hide() end
    for i = 1, C.MAX_REF_DOTS do s.refDots[i]:Hide() end
    for i = 1, 3 do
        s.hGrid[i]:Hide()
        s.yLabels[i]:Hide()
        if s.yPillBgs and s.yPillBgs[i] then s.yPillBgs[i]:Hide() end
    end
    if s.vGrid then
        for i = 1, #s.vGrid do s.vGrid[i]:Hide() end
    end
    for i = 1, C.MAX_X_LABELS do s.xLabels[i]:Hide() end
    s.zeroLine:Hide()
    s.refLabelFs:Hide()
    if s.crosshairEase then s.crosshairEase:Stop() end
    s.crosshair:Hide()
end

function Render.renderStage(ctx)
    local s = ctx.stage
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local snap = ctx.state.snap
    local slides = (snap and type(snap.slides) == "table" and #snap.slides > 0) and snap.slides or {}
    local totalSlides = max(1, #slides)
    ctx.state.slideIndex = H.clamp(ctx.state.slideIndex or 1, 1, totalSlides)
    local slide = slides[ctx.state.slideIndex] or { id = "vol_price", kind = "vol_price", title = "Broadcast Stage", points = {} }
    ctx.state.activeSlide = slide

    local stageW = H.safeNum(s.panel and s.panel.GetWidth and s.panel:GetWidth(), nil)
        or floor((H.safeNum(ctx.state.width, 1080) or 1080) * 0.535)
    local compactHdr = (stageW < 580)
    local pinned = (ctx.state.pinnedKey ~= nil)
    local kind = slide.kind or slide.id or "vol_price"
    local chartStyle = (ctx.state.chartStyle == "candles") and "candles" or "line"
    local badgeTxt = slide.badge or C.SLIDE_BADGES[kind] or "MARKET"
    s.slideBadge.label:SetText(badgeTxt)
    local badgeCap = (compactHdr and pinned) and 88 or (compactHdr and 98 or 116)
    local bw = max(64, min(badgeCap, #badgeTxt * 6 + 14))
    s.slideBadge:SetWidth(bw)

    if s.styleBtn then
        s.styleBtn:SetWidth(compactHdr and 36 or 54)
        if compactHdr then
            s.styleBtn.label:SetText(chartStyle == "candles" and "Cdl" or "Ln")
        else
            s.styleBtn.label:SetText(chartStyle == "candles" and "Candles" or "Line")
        end
        s.styleBtn._active = (chartStyle == "candles")
        s.styleBtn:Paint(pal)
    end

    s.unpinBtn:SetShown(pinned)
    if compactHdr then
        s.unpinBtn:SetWidth(38)
        s.autoBtn:SetWidth(44)
        s.autoBtn.label:SetText(ctx.state.autoRotate and "Auto" or "Off")
    else
        s.unpinBtn:SetWidth(44)
        s.autoBtn:SetWidth(62)
        s.autoBtn.label:SetText(ctx.state.autoRotate and "Auto: On" or "Auto: Off")
    end
    s.titleFs:ClearAllPoints()
    s.titleFs:SetPoint("LEFT", s.slideBadge, "RIGHT", compactHdr and 6 or 8, 0)
    s.titleFs:SetPoint("RIGHT", pinned and s.unpinBtn or s.styleBtn, "LEFT", -6, 0)
    s.titleFs:SetText(tostring(slide.title or "Broadcast Stage"))
    s.counterFs:SetText(format("%d/%d", ctx.state.slideIndex, totalSlides))
    s.autoBtn._active = ctx.state.autoRotate
    s.autoBtn:Paint(pal)

    local dotCol = (pinned or not ctx.state.autoRotate) and pal.accentOrange or pal.accentGreen
    s.liveDot:SetVertexColor(dotCol[1], dotCol[2], dotCol[3], 1)

    Render.hideStagePools(s)

    local pts = H.samplePoints(slide.points or {}, C.MAX_STAGE_PTS)
    local n = #pts
    if n == 0 then
        s.legendFs:SetText("")
        s.volMaxFs:SetText("")
        s.emptyFs:SetText(tostring(slide.emptyText or "No chart data yet - scan the AH or record ledger activity"))
        s.emptyFs:Show()
        return
    end
    s.emptyFs:Hide()

    local isProfit = (kind == "profit")
    local isCraftSpread = (kind == "craft_spread")
    local isVolPrice = (kind == "vol_price")
    local useCandles = isVolPrice and (chartStyle == "candles")
    local refVal = H.safeNum(slide.refValue, nil)
    local hasRefBanner = (refVal ~= nil and (isProfit and refVal ~= 0 or (not isProfit and refVal > 0))) and true or false

    local cw = max(160, H.safeNum(s.canvas:GetWidth(), 420) or 420)
    local ch = max(90, H.safeNum(s.canvas:GetHeight(), 160) or 160)
    local padL, padR, padB = 8, 68, 26
    local padT = hasRefBanner and 34 or 22
    s._lastPadT = padT
    local plotW = max(60, cw - padL - padR)
    local plotH = max(30, ch - padB - padT)

    if s.plotWell then
        s.plotWell:ShowBox(padL, padB, plotW, plotH, pal)
    end

    local minV, maxV, maxVol, hasV2 = nil, nil, 0, false
    for i = 1, n do
        local p = pts[i]
        local v = H.safeNum(p.value, 0) or 0
        local loPt = useCandles and (H.safeNum(p.low, v) or v) or v
        local hiPt = useCandles and (H.safeNum(p.high, v) or v) or v
        minV = (minV == nil) and min(v, loPt) or min(minV, v, loPt)
        maxV = (maxV == nil) and max(v, hiPt) or max(maxV, v, hiPt)
        local v2 = H.safeNum(p.value2, nil)
        if isCraftSpread and v2 ~= nil and v2 > 0 then
            hasV2 = true
            minV = min(minV, v2)
            maxV = max(maxV, v2)
        end
        if isVolPrice then
            local vol = H.safeNum(p.volume, 0) or 0
            if vol > maxVol then maxVol = vol end
        end
    end

    if refVal and (isProfit and refVal ~= 0 or (not isProfit and refVal > 0)) then
        minV = min(minV, refVal)
        maxV = max(maxV, refVal)
    end
    if isProfit then
        minV = min(0, minV or 0)
        maxV = max(0, maxV or 0)
    end
    if maxV == minV then
        local pad = max(100, floor(abs(maxV or 0) * 0.10))
        minV = (minV or 0) - pad
        maxV = (maxV or 0) + pad
    else
        local span = maxV - minV
        if not isProfit then
            minV = max(0, minV - span * 0.08)
        elseif minV < 0 then
            minV = minV - span * 0.08
        end
        maxV = maxV + span * 0.08
    end
    local spanV = max(1, maxV - minV)

    local hasVolBand = isVolPrice and (maxVol > 0)
    local volH = hasVolBand and max(14, floor(plotH * 0.22)) or 0
    local priceB = hasVolBand and (padB + volH + 5) or padB
    local priceH = max(24, plotH - (priceB - padB))

    local function mapY(v)
        return priceB + floor(((v - minV) / spanV) * priceH + 0.5)
    end

    -- Studio gridlines (hGrid + vGrid) & right-aligned Y-axis tick pills
    local ct = H.getChartTheme(pal)
    local gridCol = ct.gridCol
    local axisCol = isLight and pal.textMuted or pal.textSecondary
    local yVals = { minV, minV + spanV * 0.5, maxV }
    for i = 1, 3 do
        local gy = mapY(yVals[i])
        local gl = s.hGrid[i]
        gl:ClearAllPoints()
        gl:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", padL, gy)
        gl:SetWidth(plotW)
        gl:SetColorTexture(gridCol[1], gridCol[2], gridCol[3], gridCol[4])
        gl:Show()

        if s.yPillBgs and s.yPillBgs[i] then
            local yp = s.yPillBgs[i]
            yp:ClearAllPoints()
            yp:SetPoint("BOTTOMRIGHT", s.canvas, "BOTTOMRIGHT", -2, gy - 7)
            yp:SetSize(60, 14)
            yp:SetColorTexture(ct.yPillBg[1], ct.yPillBg[2], ct.yPillBg[3], ct.yPillBg[4])
            yp:Show()
        end

        local yl = s.yLabels[i]
        yl:ClearAllPoints()
        yl:SetPoint("BOTTOMRIGHT", s.canvas, "BOTTOMRIGHT", -5, gy - 5)
        yl:SetText(H.formatAxisCopper(yVals[i], isProfit))
        H.setTextColor(yl, ct.yPillText)
        yl:Show()
    end

    if s.vGrid then
        local vc = #s.vGrid
        for i = 1, vc do
            local vg = s.vGrid[i]
            local vx = padL + floor((plotW * i) / (vc + 1) + 0.5)
            vg:ClearAllPoints()
            vg:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", vx, padB)
            vg:SetSize(1, plotH)
            vg:SetColorTexture(gridCol[1], gridCol[2], gridCol[3], gridCol[4])
            vg:Show()
        end
    end

    if hasVolBand and s.volSep then
        s.volSep:ClearAllPoints()
        s.volSep:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", padL, padB + volH + 2)
        s.volSep:SetWidth(plotW)
        s.volSep:SetColorTexture(ct.volSepCol[1], ct.volSepCol[2], ct.volSepCol[3], ct.volSepCol[4])
        s.volSep:Show()
    end

    local slotCentered = useCandles or (isProfit and chartStyle == "candles")
    local slotW = plotW / max(1, n)
    local xCoords, _, minDx = H.computeTimeCoords(pts, padL, plotW, slotCentered)
    local effSlotW = (minDx and minDx > 0) and min(slotW, minDx) or slotW
    local function mapX(i)
        return xCoords[i] or (padL + floor(plotW * 0.5))
    end

    -- X-axis labels (10pt, 26px bottom pad, integer index strides so final date never skips)
    local xIndices = H.computeXAxisIndices(n, plotW, 64)
    local xCount = min(C.MAX_X_LABELS, #xIndices)
    for i = 1, xCount do
        local idx = xIndices[i]
        local cx = mapX(idx)
        local xl = s.xLabels[i]
        xl:ClearAllPoints()
        xl:SetPoint("BOTTOM", s.canvas, "BOTTOMLEFT", H.clamp(cx, padL + 22, padL + plotW - 22), 6)
        xl:SetText(tostring(pts[idx].label or ""))
        H.setTextColor(xl, axisCol)
        xl:Show()
    end

    local gCol = pal.accentGreen or { 0.19, 0.82, 0.35, 1 }
    local rCol = pal.accentRed or { 1.00, 0.32, 0.30, 1 }
    local secCol = pal.accentOrange or { 1.00, 0.60, 0.18, 1 }
    local greenHex = isLight and "167a36" or "32d964"
    local redHex = isLight and "c02620" or "ff524d"
    local amberHex = isLight and "8f3800" or "ffa63d"
    local blueHex = isLight and "1862b8" or "58a6ff"

    -- Header KPI strip & Ultra-Compact Color Legend
    if isProfit then
        s.volMaxFs:SetText(tostring(slide.subtitle or ""))
        s.legendFs:SetText(format("|cff%sProfit|r   |cff%sLoss|r%s",
            greenHex, redHex, (refVal and refVal ~= 0) and format("   |cff%s-- Avg|r", amberHex) or ""))
    elseif isCraftSpread then
        s.volMaxFs:SetText(tostring(slide.subtitle or ""))
        s.legendFs:SetText(format("|cff%sSale Price|r   |cff%sCraft Cost|r", greenHex, amberHex))
    elseif isVolPrice then
        local dp = H.safeNum(slide.deltaPct, 0) or 0
        local pTxt = slide.price and H.formatCopper(slide.price, false) or H.formatCopper(pts[n].value, false)
        local dHex = (dp > 0) and greenHex or ((dp < 0) and redHex or (isLight and "444852" or "aeb4c0"))
        local volPart = (maxVol > 0) and format("  |  Vol max %d", floor(maxVol + 0.5)) or ""
        s.volMaxFs:SetText(format("Now %s |cff%s(%s)|r%s", pTxt, dHex, H.formatPct(dp), volPart))
        local refPart = (refVal and refVal > 0) and format("   |cff%s-- Avg|r", amberHex) or ""
        local volLeg = hasVolBand and format("   |cff%sBars:Vol|r", blueHex) or ""
        if useCandles then
            s.legendFs:SetText(format("|cff%s+Up|r   |cff%s-Dn|r%s%s", greenHex, redHex, volLeg, refPart))
        else
            s.legendFs:SetText(format("|cff%sPrice|r%s%s", amberHex, volLeg, refPart))
        end
    else
        s.volMaxFs:SetText(tostring(slide.subtitle or ""))
        s.legendFs:SetText(format("|cff%sAbove|r / |cff%sBelow Start|r", greenHex, redHex))
    end

    if isProfit then
        local zy = mapY(0)
        s.zeroLine:ClearAllPoints()
        s.zeroLine:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", padL, zy)
        s.zeroLine:SetWidth(plotW)
        s.zeroLine:SetColorTexture(gridCol[1], gridCol[2], gridCol[3], 0.45)
        s.zeroLine:Show()

        if chartStyle == "candles" then
            local barW = H.clamp(floor(effSlotW * 0.62), 3, 28)
            for i = 1, n do
                local v = H.safeNum(pts[i].value, 0) or 0
                local cx = mapX(i)
                local yv = mapY(v)
                local bar = s.volPool[i]
                local bh = max(2, abs(yv - zy))
                bar:ClearAllPoints()
                if v >= 0 then
                    bar:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", cx - floor(barW * 0.5), zy)
                    H.applyVerticalGradient(bar, ct.profitPosBot, ct.profitPosTop, ct.profitPosFb)
                else
                    bar:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", cx - floor(barW * 0.5), zy - bh)
                    H.applyVerticalGradient(bar, ct.profitNegBot, ct.profitNegTop, ct.profitNegFb)
                end
                bar:SetSize(barW, bh)
                bar:Show()

                local hb = s.hoverPool[i]
                hb._pt = pts[i]
                hb._cx = cx
                H.placeHoverHitbox(hb, s.canvas, padL, padB, plotW, plotH, xCoords, i, n)
            end
        else
            local profitPts, profitPool = H._rawPts, H._rawPtsPool
            for i = 1, n do
                local p = pts[i]
                local v = H.safeNum(p.value, 0) or 0
                local cx = mapX(i)
                local cy = H.clamp(mapY(v), priceB + 1, priceB + priceH - 1)
                H.putScratchPt(profitPts, profitPool, i, cx, cy, v)

                local hb = s.hoverPool[i]
                hb._pt = p
                hb._cx = cx
                H.placeHoverHitbox(hb, s.canvas, padL, padB, plotW, plotH, xCoords, i, n)
            end
            H.trimScratchBuf(profitPts, n)
            H.drawLuminousAreaSeries({
                canvas = s.canvas,
                rawPts = profitPts,
                areaPool = s.areaPool,
                glowPool = s.glowPool,
                linePool = s.linePool,
                dotPool = s.dotPool,
                padL = padL,
                plotW = plotW,
                minY = priceB + 1,
                maxY = priceB + priceH - 1,
                areaBotY = priceB + 1,
                mode = "signed",
                refBaseY = zy,
                ct = ct,
                stepsSmallMax = 16,
            })
        end
        if refVal and refVal ~= 0 then
            local ry = mapY(refVal)
            local dashCol = ct.refDotCol
            local dashStep = plotW / C.MAX_REF_DOTS
            local dashW = max(2, floor(dashStep * 0.56))
            for d = 1, C.MAX_REF_DOTS do
                local dot = s.refDots[d]
                dot:ClearAllPoints()
                dot:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", padL + floor((d - 1) * dashStep), ry)
                dot:SetSize(dashW, 1)
                dot:SetColorTexture(dashCol[1], dashCol[2], dashCol[3], dashCol[4])
                dot:Show()
            end
            s.refLabelFs:ClearAllPoints()
            s.refLabelFs:SetPoint("TOPLEFT", s.canvas, "TOPLEFT", padL, -16)
            s.refLabelFs:SetPoint("TOPRIGHT", s.canvas, "TOPRIGHT", -padR, -16)
            s.refLabelFs:SetText(format("-- %s: %s", slide.refLabel or "Avg", H.formatCopper(refVal, true)))
            H.setTextColor(s.refLabelFs, ct.refTextCol or dashCol)
            s.refLabelFs:Show()
        end
        return
    end

    -- Supply Volume Bars inside bottom dedicated 22% sub-zone (white-base vertical gradient)
    if hasVolBand then
        local barW = H.clamp(floor(effSlotW * 0.48), 3, 22)
        local maxBarH = max(6, volH - 3)
        for i = 1, n do
            local p = pts[i]
            local vol = H.safeNum(p.volume, 0) or 0
            if vol > 0 then
                local cx = mapX(i)
                local bh = max(2, floor((vol / maxVol) * maxBarH + 0.5))
                local bar = s.volPool[i]
                bar:ClearAllPoints()
                bar:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", H.clamp(cx - floor(barW * 0.5), padL, padL + plotW - barW), padB)
                bar:SetSize(barW, bh)
                H.applyVerticalGradient(bar, ct.volBarBot, ct.volBarTop, ct.volBarFb)
                bar:Show()
            end
        end
    end

    local refBase = refVal or H.safeNum(pts[1].value, 0) or 0
    local refBaseY = mapY(refBase)

    -- Dotted Intraday / Start reference baseline (Your Avg Buy / Your Avg Craft Cost / 7d Avg / Start)
    -- Label sits cleanly ABOVE the plot well so it NEVER overlaps candlestick bars or wicks
    if (refVal and refVal > 0) or (kind == "wealth") then
        local ry = (refVal and refVal > 0) and mapY(refVal) or refBaseY
        local dashCol = ct.refDotCol
        local dashStep = plotW / C.MAX_REF_DOTS
        local dashW = max(2, floor(dashStep * 0.56))
        for d = 1, C.MAX_REF_DOTS do
            local dot = s.refDots[d]
            dot:ClearAllPoints()
            dot:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", padL + floor((d - 1) * dashStep), ry)
            dot:SetSize(dashW, 1)
            dot:SetColorTexture(dashCol[1], dashCol[2], dashCol[3], dashCol[4])
            dot:Show()
        end
        if refVal and refVal > 0 then
            s.refLabelFs:ClearAllPoints()
            s.refLabelFs:SetPoint("TOPLEFT", s.canvas, "TOPLEFT", padL, -16)
            s.refLabelFs:SetPoint("TOPRIGHT", s.canvas, "TOPRIGHT", -padR, -16)
            s.refLabelFs:SetText(format("-- %s: %s", slide.refLabel or "Avg", H.formatCopper(refVal, false)))
            H.setTextColor(s.refLabelFs, ct.refTextCol or dashCol)
            s.refLabelFs:Show()
        end
    end

    -- Candlesticks (vol_price + Candles) OR Luminous Area-Fill Curve (Bloomberg mountain fill + 4.5px glow + 2.0px core)
    local bodyW = H.clamp(floor(effSlotW * 0.52), 5, 22)
    local rawPts, rawPts2 = H._rawPts, H._rawPts2
    local rawN, rawN2 = 0, 0

    for i = 1, n do
        local p = pts[i]
        local cx = mapX(i)
        local v = H.safeNum(p.value, 0) or 0
        local cy = H.clamp(mapY(v), priceB + 1, priceB + priceH - 1)

        if useCandles then
            local oV = H.safeNum(p.open, v) or v
            local cV = H.safeNum(p.close, v) or v
            local loV = min(oV, cV, H.safeNum(p.low, v) or v)
            local hiV = max(oV, cV, H.safeNum(p.high, v) or v)
            local yOpen = mapY(oV)
            local yClose = mapY(cV)
            local yLo = H.clamp(mapY(loV), priceB + 1, priceB + priceH - 3)
            local yHi = H.clamp(mapY(hiV), priceB + 3, priceB + priceH - 1)
            if yHi < yLo + 2 then yHi = min(priceB + priceH - 1, yLo + 2) end
            local cCol = (cV > oV) and gCol or ((cV < oV) and rCol or secCol)

            H.setSegmentLine(s.wickPool[i], s.canvas, cx, yLo, cx, yHi, 1.8, cCol, 0.94)

            local bBot = H.clamp(min(yOpen, yClose), priceB + 1, priceB + priceH - 3)
            local bH = max(3, min(priceB + priceH - bBot, abs(yClose - yOpen)))
            local body = s.bodyPool[i]
            body:ClearAllPoints()
            body:SetPoint("BOTTOMLEFT", s.canvas, "BOTTOMLEFT", H.clamp(cx - floor(bodyW * 0.5), padL + 1, padL + plotW - bodyW - 1), bBot)
            body:SetSize(bodyW, bH)
            body:SetColorTexture(cCol[1], cCol[2], cCol[3], 0.94)
            body:Show()
        else
            rawN = rawN + 1
            H.putScratchPt(rawPts, H._rawPtsPool, rawN, cx, cy, v)
            local v2 = H.safeNum(p.value2, nil)
            local cy2 = (isCraftSpread and hasV2 and v2 and v2 > 0)
                and H.clamp(mapY(v2), priceB + 1, priceB + priceH - 1) or nil
            if cy2 then
                rawN2 = rawN2 + 1
                H.putScratchPt(rawPts2, H._rawPts2Pool, rawN2, cx, cy2)
            end
        end

        local hb = s.hoverPool[i]
        hb._pt = p
        hb._cx = cx
        H.placeHoverHitbox(hb, s.canvas, padL, padB, plotW, plotH, xCoords, i, n)
    end
    H.trimScratchBuf(rawPts, rawN)
    H.trimScratchBuf(rawPts2, rawN2)

    if not useCandles then
        local seriesMode = isCraftSpread and "craft" or ((kind == "wealth") and "signed" or "amber")
        H.drawLuminousAreaSeries({
            canvas = s.canvas,
            rawPts = rawPts,
            areaPool = s.areaPool,
            glowPool = s.glowPool,
            linePool = s.linePool,
            dotPool = s.dotPool,
            padL = padL,
            plotW = plotW,
            minY = priceB + 1,
            maxY = priceB + priceH - 1,
            areaBotY = priceB + 1,
            mode = seriesMode,
            refBaseY = refBaseY,
            ct = ct,
            stepsSmallMax = 16,
        })

        if isCraftSpread and #rawPts2 >= 2 then
            local steps2 = (#rawPts2 <= 16) and 4 or 3
            local curve2 = (#rawPts2 >= 3)
                and H.subdivideMonotoneCubic(rawPts2, steps2, priceB + 1, priceB + priceH - 1)
                or rawPts2
            local maxL2 = min(#curve2 - 1, #s.line2Pool)
            for k = 1, maxL2 do
                local a, b = curve2[k], curve2[k + 1]
                H.setSegmentLine(s.line2Pool[k], s.canvas,
                    H.clamp(a.x, padL, padL + plotW), H.clamp(a.y, priceB + 1, priceB + priceH - 1),
                    H.clamp(b.x, padL, padL + plotW), H.clamp(b.y, priceB + 1, priceB + priceH - 1),
                    2.0, secCol, 0.92)
            end
        end
    end
end

function Render.renderTickerStrip(ctx)
    local s = ctx.stage
    local pal = H.getPalette()
    local k = (ctx.state.snap and ctx.state.snap.kpis) or {}
    local cellW = H.safeNum(s.kpiCells[1]:GetWidth(), 180) or 180
    local compactCell = (cellW < 168)

    -- Cell 1: TODAY PROFIT
    local tp = H.safeNum(k.todayProfit, 0) or 0
    local tc = floor(H.safeNum(k.todaySalesCount, 0) or 0)
    local full1 = format("%s | %d %s", H.formatCopper(tp, true), tc, tc == 1 and "sale" or "sales")
    s.kpiCells[1]._fullTip = full1
    s.kpiCells[1].kVal:SetText(compactCell and format("%s (%d)", H.formatCopper(tp, true), tc) or full1)
    H.setTextColor(s.kpiCells[1].kVal, H.deltaColor(tp, pal, "text"))

    -- Cell 2: NET WORTH
    local nw = H.safeNum(k.netWorth, 0) or 0
    local nwp = H.safeNum(k.netWorthDeltaPct, nil)
    if nwp ~= nil then
        local full2 = format("%s | %s", H.formatCopper(nw, false), H.formatPct(nwp))
        s.kpiCells[2]._fullTip = full2
        s.kpiCells[2].kVal:SetText(compactCell and format("%s %s", H.formatCopper(nw, false), H.formatPct(nwp)) or full2)
    else
        local full2 = H.formatCopper(nw, false)
        s.kpiCells[2]._fullTip = full2
        s.kpiCells[2].kVal:SetText(full2)
    end
    H.setTextColor(s.kpiCells[2].kVal, pal.text)

    -- Cell 3: TOP MOVER
    local tm = k.topMover
    if type(tm) == "table" and (tm.shortName or tm.name) then
        local rawNm = H.formatNaturalItemName(tm)
        local maxNm = compactCell and 11 or 16
        local nm = (#rawNm > maxNm) and (rawNm:sub(1, maxNm - 2):gsub("%s+$", "") .. "..") or rawNm
        local chg = (tm.deltaPct ~= nil and tm.deltaPct ~= 0)
            and H.formatPct(tm.deltaPct)
            or H.formatCopper(tm.deltaCopper or 0, true)
        s.kpiCells[3]._fullTip = rawNm .. " " .. chg
        s.kpiCells[3].kVal:SetText(nm .. " " .. chg)
        H.setTextColor(s.kpiCells[3].kVal, H.deltaColor(tm.deltaPct or tm.deltaCopper or 0, pal, "text"))
        if tm.key == nil then
            if s.kpiCells[3]._hlEase then s.kpiCells[3]._hlEase:Stop() end
            if s.kpiCells[3].hl then s.kpiCells[3].hl:Hide() end
        end
    else
        s.kpiCells[3]._fullTip = "No movers yet"
        s.kpiCells[3].kVal:SetText("No movers yet")
        H.setTextColor(s.kpiCells[3].kVal, pal.textMuted)
        if s.kpiCells[3]._hlEase then s.kpiCells[3]._hlEase:Stop() end
        if s.kpiCells[3].hl then s.kpiCells[3].hl:Hide() end
    end
end

function Render.paintNewsFilters(ctx)
    local pal = H.getPalette()
    for k, btn in pairs(ctx.news.filterBtns) do
        btn._active = (k == ctx.state.newsFilter)
        btn:Paint(pal)
    end
end

function Render.paintNewsStatusPill(ctx, pal)
    local np = ctx and ctx.news
    local sp = np and np.statusPill
    if not sp then return end
    if sp.label then
        sp.label:SetText(ctx.state.autoRotate and "Auto | 12s" or "LIVE FEED")
    end
    if not pal then return end
    local T = ns.Theme
    local isLight = (pal.mode == "light")
    local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
    if custom then
        local alt = pal.cardAltBg or STUDIO_PAL.defCardAlt
        local fb = pal.frameBorder or STUDIO_PAL.defFrameBorder
        sp.bg:SetColorTexture((alt[1] or 0.06) * 0.30, (alt[2] or 0.08) * 0.30, (alt[3] or 0.10) * 0.30, 0.72)
        local fbr, fbg, fbb = fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22
        for idx = 1, #sp.edges do
            sp.edges[idx]:SetColorTexture(fbr, fbg, fbb, 0.44)
        end
        H.applyFont(sp.label, 9, "semibold")
        H.setTextColor(sp.label, STUDIO_PAL.pillDarkText)
    elseif isLight then
        local fl, ed = STUDIO_PAL.pillLightFill, STUDIO_PAL.pillLightEdge
        sp.bg:SetColorTexture(fl[1], fl[2], fl[3], fl[4])
        for idx = 1, #sp.edges do
            sp.edges[idx]:SetColorTexture(ed[1], ed[2], ed[3], ed[4])
        end
        H.applyFont(sp.label, 9, "semibold")
        H.setTextColor(sp.label, STUDIO_PAL.pillLightText)
    else
        local fl, ed = STUDIO_PAL.pillDarkFill, STUDIO_PAL.pillDarkEdge
        sp.bg:SetColorTexture(fl[1], fl[2], fl[3], fl[4])
        for idx = 1, #sp.edges do
            sp.edges[idx]:SetColorTexture(ed[1], ed[2], ed[3], ed[4])
        end
        H.applyFont(sp.label, 9, "semibold")
        H.setTextColor(sp.label, STUDIO_PAL.pillDarkText)
    end
end

function Render.renderNews(ctx)
    local np = ctx.news
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local themeMode = isLight and "light" or "dark"
    Render.paintNewsStatusPill(ctx)
    local all = (ctx.state.snap and ctx.state.snap.headlines) or {}
    local fKey = ctx.state.newsFilter or "all"
    local filtered = {}
    for _, story in ipairs(all) do
        local cat = story.category or "sales"
        if fKey == "all" or cat == fKey or (fKey == "deals" and cat == "movers" and story.severity == "down") then
            filtered[#filtered + 1] = story
        end
    end
    ctx.state.filteredNews = filtered

    local vis = H.clamp(ctx.state.visibleNewsRows or 6, 1, C.MAX_NEWS_ROWS)
    local maxOff = max(0, #filtered - vis)
    ctx.state.newsOffset = H.clamp(ctx.state.newsOffset or 0, 0, maxOff)
    np.sb:Update(#filtered, vis, ctx.state.newsOffset)

    if #filtered == 0 then
        for i = 1, C.MAX_NEWS_ROWS do np.rows[i]:Hide() end
        np.emptyFs:Show()
        return
    end
    np.emptyFs:Hide()

    local bodyW = max(160, H.safeNum(np.body:GetWidth(), 400) or 400)
    local bodyH = max(80, H.safeNum(np.body:GetHeight(), 160) or 160)
    local leadH = (bodyH >= 240) and 48 or 42
    local hasLead = (ctx.state.newsOffset == 0 and bodyH >= 104)
    local bulletRowH = H.clamp(floor((bodyH - leadH) / max(1, vis - 1)), 24, 38)
    local uniformRowH = H.clamp(floor(bodyH / vis), 24, 34)
    local sepCol = pal.glassSep or pal.separator or STUDIO_PAL.defSep
    local availTitleW = max(140, bodyW - 102)
    local leadBoxW = max(140, bodyW - 90)
    local leadTitleW = floor(leadBoxW * 1.70)
    local arrowCol = isLight and STUDIO_PAL.lightAmberDot or STUDIO_PAL.darkAmberDot
    local leadInk = isLight and STUDIO_PAL.lightHeadInk or STUDIO_PAL.darkWhiteInk
    local bulletInk = isLight and pal.text or STUDIO_PAL.darkBulletInk

    for i = 1, C.MAX_NEWS_ROWS do
        local row = np.rows[i]
        local story = (i <= vis) and filtered[ctx.state.newsOffset + i] or nil
        if story then
            local isLead = (hasLead and i == 1)
            local rh = isLead and leadH or (hasLead and bulletRowH or uniformRowH)
            local ry = isLead and 0 or (hasLead and -(leadH + (i - 2) * bulletRowH) or -((i - 1) * uniformRowH))
            row._story = story
            row._isLead = isLead
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", np.body, "TOPLEFT", 0, ry)
            row:SetSize(bodyW - 6, rh)

            local modeSig = (isLead and "lead:" or "bullet:") .. themeMode
            if row._modeSig ~= modeSig then
                row._modeSig = modeSig
                if isLead then
                    row.dot:Hide()
                    row.badge:ClearAllPoints()
                    row.badge:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -6)
                    H.applyFont(row.titleFs, 13, "bold")
                    row.titleFs:SetWordWrap(true)
                    if row.titleFs.SetMaxLines then row.titleFs:SetMaxLines(2) end
                    if row.titleFs.SetJustifyV then row.titleFs:SetJustifyV("TOP") end
                    row.titleFs:ClearAllPoints()
                    row.titleFs:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -3)
                    row.titleFs:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -76, 3)
                    H.setTextColor(row.titleFs, leadInk)
                else
                    row.dot:SetSize(10, 10)
                    row.dot:SetTexture(H.asset("icon_chevron_down", "icon_chevron_down"))
                    row.dot:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
                    row.dot:ClearAllPoints()
                    row.dot:SetPoint("LEFT", row, "LEFT", 7, 0)
                    row.dot:SetVertexColor(arrowCol[1], arrowCol[2], arrowCol[3], arrowCol[4])
                    row.dot:Show()
                    row.badge:ClearAllPoints()
                    row.badge:SetPoint("RIGHT", row, "RIGHT", -8, 0)
                    H.applyFont(row.titleFs, 11, "regular")
                    row.titleFs:SetWordWrap(false)
                    if row.titleFs.SetMaxLines then row.titleFs:SetMaxLines(1) end
                    if row.titleFs.SetJustifyV then row.titleFs:SetJustifyV("MIDDLE") end
                    row.titleFs:ClearAllPoints()
                    row.titleFs:SetPoint("LEFT", row.dot, "RIGHT", 6, 0)
                    row.titleFs:SetPoint("RIGHT", row.badge, "LEFT", -8, 0)
                    H.setTextColor(row.titleFs, bulletInk)
                end
            end

            local cat = story.category or "sales"
            local sev = story.severity or "info"
            local tone = story.tone
            local dotCol = pal.accentBlue
            local badgeKind = "info"
            if tone == "good" then
                dotCol = pal.accentGreen
                badgeKind = "good"
            elseif tone == "bad" then
                dotCol = pal.accentRed
                badgeKind = "bad"
            elseif tone == "warn" then
                dotCol = pal.accentOrange
                badgeKind = "warn"
            elseif tone == "info" then
                dotCol = pal.accentBlue
                badgeKind = "info"
            elseif sev == "down" or sev == "positive" or cat == "deals" then
                dotCol = pal.accentGreen
                badgeKind = "good"
            elseif sev == "up" or sev == "negative" or cat == "costs" then
                dotCol = pal.accentRed
                badgeKind = "bad"
            elseif sev == "alert" or cat == "movers" then
                dotCol = pal.accentOrange
                badgeKind = "warn"
            elseif cat == "sales" then
                dotCol = pal.accentGreen
                badgeKind = "good"
            end

            row.titleFs:SetText(H.formatHeadlineTitle(story, isLead and leadTitleW or availTitleW, isLead and 7.6 or 6.2))

            local bTxt = story.badge or C.NEWS_BADGES[cat] or "INFO"
            row.badge.label:SetText(bTxt)
            row.badge.bg:SetColorTexture(dotCol[1], dotCol[2], dotCol[3], isLight and 0.10 or 0.18)
            local badgeInk = dotCol
            if badgeKind == "info" then
                badgeInk = pal.textBlue or (isLight and STUDIO_PAL.lightBlueText or dotCol)
            elseif isLight then
                if badgeKind == "warn" then
                    badgeInk = STUDIO_PAL.lightAmberText
                elseif badgeKind == "good" then
                    badgeInk = STUDIO_PAL.lightGreenText
                end
            elseif badgeKind == "bad" then
                badgeInk = STUDIO_PAL.darkRedText
            end
            H.setTextColor(row.badge.label, badgeInk)

            if isLead then
                row.sep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.34 or 0.28)
                row.sep:SetShown(#filtered > 1)
            else
                row.sep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.20 or 0.14)
                row.sep:SetShown(i < vis and (ctx.state.newsOffset + i) < #filtered)
            end
            row:Show()
        else
            row._story = nil
            row:Hide()
        end
    end
end

function Render.hideSpotlightSlotPools(slot)
    if not slot then return end
    if slot.plotWell then slot.plotWell:Hide() end
    if slot.midGrid then slot.midGrid:Hide() end
    if slot.vGrid then
        for i = 1, #slot.vGrid do slot.vGrid[i]:Hide() end
    end
    if slot.hiPillBg then slot.hiPillBg:Hide() end
    if slot.midPillBg then slot.midPillBg:Hide() end
    if slot.loPillBg then slot.loPillBg:Hide() end
    if slot.hiFs then slot.hiFs:SetText(""); slot.hiFs:Hide() end
    if slot.midFs then slot.midFs:SetText(""); slot.midFs:Hide() end
    if slot.loFs then slot.loFs:SetText(""); slot.loFs:Hide() end
    if slot.xLabels then
        for i = 1, #slot.xLabels do
            slot.xLabels[i]:SetText("")
            slot.xLabels[i]:Hide()
        end
    end
    for i = 1, #slot.bodyPool do slot.bodyPool[i]:Hide() end
    for i = 1, #slot.dotPool do slot.dotPool[i]:Hide() end
    for i = 1, #slot.wickPool do slot.wickPool[i]:Hide() end
    for i = 1, #slot.linePool do slot.linePool[i]:Hide() end
    if slot.glowPool then
        for i = 1, #slot.glowPool do slot.glowPool[i]:Hide() end
    end
    if slot.areaPool then
        for i = 1, #slot.areaPool do slot.areaPool[i]:Hide() end
    end
    for i = 1, C.MAX_SPOT_BASE do slot.baseDots[i]:Hide() end
    if slot.emptyFs then slot.emptyFs:Hide() end
end

function Render.renderSpotlightGraphSlot(slot, ptsRaw, baseVal, priceFallback, titleText, chartStyle, pal, ct, showMidY, isIntraday)
    if not slot then return end
    Render.hideSpotlightSlotPools(slot)
    local isLight = (pal.mode == "light")
    local isCandles = (chartStyle == "candles")
    local sf = slot.frame
    local cw = max(80, H.safeNum(sf:GetWidth(), 220) or 220)
    local ch = max(56, H.safeNum(sf:GetHeight(), 120) or 120)
    local padL, padB, padT = 4, 16, 17
    local plotH = max(20, ch - padB - padT)

    local pts = H.samplePoints(ptsRaw or {}, C.MAX_SPOT_SEGS + 1)
    local n = #pts
    local lo, hi, baseV, span
    local hiText, midText, loText
    local pVal = 0
    if n >= 2 then
        for i = 1, n do
            local p = pts[i]
            local v = H.safeNum(p.value, 0) or 0
            local pLo = isCandles and (H.safeNum(p.low, v) or v) or v
            local pHi = isCandles and (H.safeNum(p.high, v) or v) or v
            lo = (lo == nil) and min(v, pLo) or min(lo, v, pLo)
            hi = (hi == nil) and max(v, pHi) or max(hi, v, pHi)
        end
        baseV = H.safeNum(baseVal, (lo + hi) * 0.5) or lo
        lo = min(lo, baseV)
        hi = max(hi, baseV)
        if hi == lo then
            local pad = max(100, floor(hi * 0.05))
            lo = max(0, lo - pad)
            hi = hi + pad
        end
        span = max(1, hi - lo)
        hiText = H.formatAxisCopper(hi, false)
        loText = H.formatAxisCopper(lo, false)
        if showMidY and plotH >= 52 and slot.midFs then
            local candMid = H.formatAxisCopper((hi + lo) * 0.5, false)
            if candMid ~= hiText and candMid ~= loText then
                midText = candMid
            end
        end
    elseif n == 1 then
        pVal = H.safeNum(pts[1].value, nil) or H.safeNum(priceFallback, 0) or 0
        if pVal > 0 then
            hiText = H.formatAxisCopper(pVal, false)
        end
    end

    local maxTickW = 0
    if slot.hiFs and hiText then
        slot.hiFs:SetWidth(0)
        slot.hiFs:SetText(hiText)
        maxTickW = max(maxTickW, H.measureFsWidth(slot.hiFs, #hiText * 6))
        if loText then
            slot.hiFs:SetText(loText)
            maxTickW = max(maxTickW, H.measureFsWidth(slot.hiFs, #loText * 6))
        end
        if midText then
            slot.hiFs:SetText(midText)
            maxTickW = max(maxTickW, H.measureFsWidth(slot.hiFs, #midText * 6))
        end
        slot.hiFs:SetText("")
    end
    local padR = H.clamp(max(60, ceil(maxTickW) + 10), 60, min(72, max(60, floor(cw * 0.30))))
    local plotW = max(40, cw - padL - padR)
    local pillW = max(36, padR - 4)

    if slot.titleFs then
        local titleW = slot.legendFs and min(88, max(44, floor(plotW * 0.44))) or min(124, plotW)
        slot.titleFs:ClearAllPoints()
        slot.titleFs:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -(padR + 2), -2)
        slot.titleFs:SetWidth(titleW)
        slot.titleFs:SetText(tostring(titleText or slot.defaultTitle or ""))
        H.setTextColor(slot.titleFs, isLight and STUDIO_PAL.lightAmberText or STUDIO_PAL.darkAmberCallout)
        slot.titleFs:Show()
    end
    if slot.legendFs and slot.titleFs then
        slot.legendFs:ClearAllPoints()
        slot.legendFs:SetPoint("TOPLEFT", sf, "TOPLEFT", 4, -2)
        slot.legendFs:SetPoint("TOPRIGHT", slot.titleFs, "TOPLEFT", -4, 0)
    end

    if slot.hiFs and slot.hiFs.SetWidth then slot.hiFs:SetWidth(padR - 6) end
    if slot.midFs and slot.midFs.SetWidth then slot.midFs:SetWidth(padR - 6) end
    if slot.loFs and slot.loFs.SetWidth then slot.loFs:SetWidth(padR - 6) end
    if slot.xLabels and slot.xLabels[1] then
        slot.xLabels[1]:ClearAllPoints()
        slot.xLabels[1]:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", padL, 2)
    end
    if slot.xLabels and slot.xLabels[2] then
        slot.xLabels[2]:ClearAllPoints()
        slot.xLabels[2]:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -(padR + 2), 2)
    end

    if slot.plotWell then
        slot.plotWell:ShowBox(padL, padB, plotW, plotH, pal)
    end

    local axisCol = isLight and pal.textMuted or pal.textSecondary
    if n == 0 then
        if slot.emptyFs then
            local wellCenterY = padB + floor(plotH * 0.5)
            slot.emptyFs:ClearAllPoints()
            slot.emptyFs:SetPoint("LEFT", sf, "BOTTOMLEFT", padL + 6, wellCenterY)
            slot.emptyFs:SetPoint("RIGHT", sf, "BOTTOMLEFT", padL + plotW - 6, wellCenterY)
            slot.emptyFs:SetText(isIntraday and "No 24h feed yet" or "No 30d history yet")
            H.setTextColor(slot.emptyFs, isLight and pal.textMuted or pal.textSecondary)
            slot.emptyFs:Show()
        end
        return
    end

    local gridCol = ct.gridCol
    if slot.midGrid then
        slot.midGrid:ClearAllPoints()
        slot.midGrid:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", padL, padB + floor(plotH * 0.5))
        slot.midGrid:SetWidth(plotW)
        slot.midGrid:SetColorTexture(gridCol[1], gridCol[2], gridCol[3], gridCol[4])
        slot.midGrid:Show()
    end
    if slot.vGrid then
        local vc = #slot.vGrid
        for i = 1, vc do
            local vg = slot.vGrid[i]
            local vx = padL + floor((plotW * i) / (vc + 1) + 0.5)
            vg:ClearAllPoints()
            vg:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", vx, padB)
            vg:SetSize(1, plotH)
            vg:SetColorTexture(gridCol[1], gridCol[2], gridCol[3], gridCol[4])
            vg:Show()
        end
    end

    if n == 1 then
        if pVal > 0 then
            if slot.hiPillBg then
                slot.hiPillBg:ClearAllPoints()
                slot.hiPillBg:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -1, -(padT - 1))
                slot.hiPillBg:SetSize(pillW, 13)
                slot.hiPillBg:SetColorTexture(ct.yPillBg[1], ct.yPillBg[2], ct.yPillBg[3], ct.yPillBg[4])
                slot.hiPillBg:Show()
            end
            slot.hiFs:ClearAllPoints()
            slot.hiFs:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -3, -(padT + 1))
            slot.hiFs:SetText(hiText)
            H.setTextColor(slot.hiFs, ct.yPillText)
            slot.hiFs:Show()
            if slot.xLabels[1] and pts[1].label then
                slot.xLabels[1]:SetText(tostring(pts[1].label))
                H.setTextColor(slot.xLabels[1], axisCol)
                slot.xLabels[1]:Show()
            end
            local cy = padB + floor(plotH * 0.5)
            if slot.linePool[1] then
                H.setSegmentLine(slot.linePool[1], sf, padL + 2, cy, padL + plotW - 2, cy, 2.0, ct.amberCore, ct.amberCore[4])
            end
            if slot.dotPool and slot.dotPool[1] then
                local dt = slot.dotPool[1]
                dt:ClearAllPoints()
                dt:SetSize(5, 5)
                dt:SetPoint("CENTER", sf, "BOTTOMLEFT", padL + floor(plotW * 0.5), cy)
                dt:SetVertexColor(ct.amberCore[1], ct.amberCore[2], ct.amberCore[3], 1)
                dt:Show()
            end
        elseif slot.emptyFs then
            local wellCenterY = padB + floor(plotH * 0.5)
            slot.emptyFs:ClearAllPoints()
            slot.emptyFs:SetPoint("LEFT", sf, "BOTTOMLEFT", padL + 6, wellCenterY)
            slot.emptyFs:SetPoint("RIGHT", sf, "BOTTOMLEFT", padL + plotW - 6, wellCenterY)
            slot.emptyFs:SetText(isIntraday and "No 24h feed yet" or "No 30d history yet")
            H.setTextColor(slot.emptyFs, isLight and pal.textMuted or pal.textSecondary)
            slot.emptyFs:Show()
        end
        return
    end

    if slot.hiPillBg then
        slot.hiPillBg:ClearAllPoints()
        slot.hiPillBg:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -1, -(padT - 1))
        slot.hiPillBg:SetSize(pillW, 13)
        slot.hiPillBg:SetColorTexture(ct.yPillBg[1], ct.yPillBg[2], ct.yPillBg[3], ct.yPillBg[4])
        slot.hiPillBg:Show()
    end
    slot.hiFs:ClearAllPoints()
    slot.hiFs:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -3, -(padT + 1))
    slot.hiFs:SetText(hiText)
    H.setTextColor(slot.hiFs, ct.yPillText)
    slot.hiFs:Show()

    if slot.loPillBg then
        slot.loPillBg:ClearAllPoints()
        slot.loPillBg:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -1, padB - 1)
        slot.loPillBg:SetSize(pillW, 13)
        slot.loPillBg:SetColorTexture(ct.yPillBg[1], ct.yPillBg[2], ct.yPillBg[3], ct.yPillBg[4])
        slot.loPillBg:Show()
    end
    slot.loFs:ClearAllPoints()
    slot.loFs:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -3, padB + 1)
    slot.loFs:SetText(loText)
    H.setTextColor(slot.loFs, ct.yPillText)
    slot.loFs:Show()

    if midText and slot.midFs then
        local midY = padB + floor(plotH * 0.5)
        if slot.midPillBg then
            slot.midPillBg:ClearAllPoints()
            slot.midPillBg:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -1, midY - 6)
            slot.midPillBg:SetSize(pillW, 13)
            slot.midPillBg:SetColorTexture(ct.yPillBg[1], ct.yPillBg[2], ct.yPillBg[3], ct.yPillBg[4])
            slot.midPillBg:Show()
        end
        slot.midFs:ClearAllPoints()
        slot.midFs:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -3, midY - 5)
        slot.midFs:SetText(midText)
        H.setTextColor(slot.midFs, ct.yPillText)
        slot.midFs:Show()
    end

    local xCoords, _, minDx = H.computeTimeCoords(pts, padL, plotW, isCandles)

    local leftLblW, rightLblW = 0, 0
    if slot.xLabels[1] then
        local lbl1 = tostring(pts[1].label or "")
        slot.xLabels[1]:SetWidth(0)
        slot.xLabels[1]:SetText(lbl1)
        leftLblW = ceil(H.measureFsWidth(slot.xLabels[1], #lbl1 * 6))
        H.setTextColor(slot.xLabels[1], axisCol)
        slot.xLabels[1]:Show()
    end
    if slot.xLabels[2] then
        local lbl2 = tostring(pts[n].label or "")
        slot.xLabels[2]:SetWidth(0)
        slot.xLabels[2]:SetText(lbl2)
        rightLblW = ceil(H.measureFsWidth(slot.xLabels[2], #lbl2 * 6))
        H.setTextColor(slot.xLabels[2], axisCol)
        slot.xLabels[2]:Show()
    end
    if plotW >= 140 and n >= 3 then
        local maxSlots = max(0, #(slot.xLabels or {}) - 2)
        local numMid = min(3, maxSlots, max(0, n - 2), max(0, floor(plotW / 68) - 1))
        local lastCx = padL + plotW
        local rightEdge = lastCx - rightLblW - 4
        local prevRightEdge = padL + leftLblW + 4
        local prevIdx = 1
        local prevCx = padL
        local outSlot = 0
        for m = 1, numMid do
            local idx = H.clamp(floor(1 + ((n - 1) * m) / (numMid + 1) + 0.5), 2, n - 1)
            local lbl = tostring(pts[idx].label or "")
            if idx > prevIdx and lbl ~= "" then
                local cx = xCoords[idx]
                local xl = slot.xLabels[2 + outSlot + 1]
                if xl and cx then
                    xl:SetWidth(0)
                    xl:SetText(lbl)
                    local midW = ceil(H.measureFsWidth(xl, #lbl * 6))
                    local midHalf = ceil(midW * 0.5)
                    if (cx - prevCx) >= 50 and (lastCx - cx) >= 46
                        and (cx - midHalf) >= prevRightEdge and (cx + midHalf) <= rightEdge then
                        outSlot = outSlot + 1
                        xl:SetWidth(max(24, midW + 4))
                        xl:ClearAllPoints()
                        xl:SetPoint("BOTTOM", sf, "BOTTOMLEFT", cx, 2)
                        H.setTextColor(xl, axisCol)
                        xl:Show()
                        prevIdx = idx
                        prevCx = cx
                        prevRightEdge = cx + midHalf + 4
                    else
                        xl:SetText("")
                        xl:Hide()
                    end
                end
            end
        end
    end

    local function mapY(v)
        return padB + 2 + floor(((v - lo) / span) * max(12, plotH - 4) + 0.5)
    end

    local by = mapY(baseV)
    if isIntraday or baseVal ~= nil then
        local refCol = ct.refDotCol
        local dStep = plotW / C.MAX_SPOT_BASE
        local dotAlpha = isIntraday and (refCol[4] or 0.88) or ((refCol[4] or 0.86) * 0.65)
        for d = 1, C.MAX_SPOT_BASE do
            local dot = slot.baseDots[d]
            dot:ClearAllPoints()
            dot:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", padL + floor((d - 1) * dStep), by)
            dot:SetSize(max(2, floor(dStep * 0.5)), 1)
            dot:SetColorTexture(refCol[1], refCol[2], refCol[3], dotAlpha)
            dot:Show()
        end
    end

    local gCol = pal.accentGreen or STUDIO_PAL.defGreen
    local rCol = pal.accentRed or STUDIO_PAL.defRed
    local oCol = pal.accentOrange or STUDIO_PAL.defAmber
    local slotW = plotW / n
    local effSlotW = (minDx and minDx > 0) and min(slotW, minDx) or slotW
    local bodyW = H.clamp(floor(effSlotW * 0.56), 4, 14)

    if isCandles then
        for i = 1, n do
            local p = pts[i]
            local v = H.safeNum(p.value, 0) or 0
            local oV = H.safeNum(p.open, v) or v
            local cV = H.safeNum(p.close, v) or v
            local loV = min(oV, cV, H.safeNum(p.low, v) or v)
            local hiV = max(oV, cV, H.safeNum(p.high, v) or v)
            local cx = xCoords[i]
            local yOpen = mapY(oV)
            local yClose = mapY(cV)
            local yLo = H.clamp(mapY(loV), padB + 1, padB + plotH - 3)
            local yHi = H.clamp(mapY(hiV), padB + 3, padB + plotH - 1)
            if yHi < yLo + 2 then yHi = min(padB + plotH - 1, yLo + 2) end
            local cCol = (cV > oV) and gCol or ((cV < oV) and rCol or oCol)

            H.setSegmentLine(slot.wickPool[i], sf, cx, yLo, cx, yHi, 1.5, cCol, 0.94)

            local bBot = H.clamp(min(yOpen, yClose), padB + 1, padB + plotH - 3)
            local bH = max(3, min(padB + plotH - bBot, abs(yClose - yOpen)))
            local body = slot.bodyPool[i]
            body:ClearAllPoints()
            body:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", H.clamp(cx - floor(bodyW * 0.5), padL + 1, padL + plotW - bodyW - 1), bBot)
            body:SetSize(bodyW, bH)
            body:SetColorTexture(cCol[1], cCol[2], cCol[3], 0.94)
            body:Show()
        end
    else
        local rawPts, rawPool = H._rawPts, H._rawPtsPool
        for i = 1, n do
            local v = H.safeNum(pts[i].value, 0) or 0
            local cx = xCoords[i]
            local cy = H.clamp(mapY(v), padB + 2, padB + plotH - 2)
            H.putScratchPt(rawPts, rawPool, i, cx, cy, v)
        end
        H.trimScratchBuf(rawPts, n)
        H.drawLuminousAreaSeries({
            canvas = sf,
            rawPts = rawPts,
            areaPool = slot.areaPool,
            glowPool = slot.glowPool,
            linePool = slot.linePool,
            dotPool = slot.dotPool,
            padL = padL,
            plotW = plotW,
            minY = padB + 2,
            maxY = padB + plotH - 2,
            areaBotY = padB + 1,
            mode = "amber",
            refBaseY = by,
            ct = ct,
            stepsSmallMax = 12,
        })
    end
end

function Render.renderSpotlight(ctx)
    local sp = ctx.spot
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local snap = ctx.state.snap
    local st = H.findStock(snap, ctx.state.selectedKey)
    ctx.state.selectedStock = st
    if st and not ctx.state.selectedKey then ctx.state.selectedKey = st.key end

    local Model = ns.DashboardBloombergModel
    if st and not st._dualPopulated and Model and type(Model.PopulateSpotlightDualSeries) == "function" then
        Model.PopulateSpotlightDualSeries(st, snap and snap.econKey, snap and snap.now, snap and snap._memo)
    end

    local chartStyle = (ctx.state.chartStyle == "candles") and "candles" or "line"
    if sp.styleChip then
        sp.styleChip.label:SetText(chartStyle == "candles" and "Candles" or "Line")
        sp.styleChip._active = (chartStyle == "candles")
        sp.styleChip:Paint(pal)
    end

    if not st then
        Render.hideSpotlightSlotPools(sp.topGraph)
        Render.hideSpotlightSlotPools(sp.botGraph)
        sp.icon:SetTexture(H.asset("icon_coins", "icon_coins"))
        sp.titleFs:SetText("Market Spotlight")
        sp.priceFs:SetText("--")
        sp.deltaFs:SetText("")
        sp.deltaSubFs:SetText("")
        sp.stat1L:SetText("Vol: --")
        sp.stat1R:SetText("Activity: 0")
        sp.stat2L:SetText("Avg: --")
        sp.stat2R:SetText("Profit: --")
        if sp.legendFs then sp.legendFs:SetText("") end
        if sp.topGraph and sp.topGraph.titleFs then
            sp.topGraph.titleFs:SetText("")
            sp.topGraph.titleFs:Hide()
        end
        if sp.botGraph and sp.botGraph.titleFs then
            sp.botGraph.titleFs:SetText("")
            sp.botGraph.titleFs:Hide()
        end
        if sp.topGraph and sp.topGraph.emptyFs then
            sp.topGraph.emptyFs:ClearAllPoints()
            sp.topGraph.emptyFs:SetPoint("LEFT", sp.topGraph.frame, "LEFT", 10, 0)
            sp.topGraph.emptyFs:SetPoint("RIGHT", sp.topGraph.frame, "RIGHT", -10, 0)
            sp.topGraph.emptyFs:SetText("Select a stock on the right rail")
            H.setTextColor(sp.topGraph.emptyFs, pal.textMuted)
            sp.topGraph.emptyFs:Show()
        end
        sp.pinBtn._active = false
        sp.pinBtn.label:SetText("Pin")
        sp.pinBtn:Paint(pal)
        H.setTextColor(sp.priceFs, pal.textMuted)
        local mCol = pal.textMuted
        sp.starBtn.icon:SetVertexColor(mCol[1], mCol[2], mCol[3], 0.7)
        return
    end

    sp.icon:SetTexture(H.resolveIcon(st))
    sp.titleFs:SetText(tostring(st.name or st.shortName or "Item"))
    H.setTextColor(sp.titleFs, isLight and STUDIO_PAL.lightHeadInk or STUDIO_PAL.darkWhiteInk)

    local starCol = st.isWatched and (pal.gold or { 1, 0.82, 0.2, 1 }) or pal.textMuted
    sp.starBtn.icon:SetVertexColor(starCol[1], starCol[2], starCol[3], st.isWatched and 1 or 0.55)

    local isPinned = (ctx.state.pinnedKey == st.key)
    sp.pinBtn._active = isPinned
    sp.pinBtn.label:SetText(isPinned and "Pinned" or "Pin")
    sp.pinBtn:Paint(pal)

    local panelW = max(180, H.safeNum(sp.panel:GetWidth(), 260) or 260)
    local innerW = max(150, panelW - 20)

    local price = H.safeNum(st.primaryPrice, H.safeNum(st.ahPrice, 0)) or 0
    local dCop = H.safeNum(st.deltaCopper, 0) or 0
    local dPct = H.safeNum(st.deltaPct, 0) or 0
    local mDir = (dCop > 0 and 1) or (dCop < 0 and -1) or (dPct > 0 and 1) or (dPct < 0 and -1) or 0
    local dCol = H.deltaColor(dPct ~= 0 and dPct or dCop, pal, "textSecondary")

    local pctStr = H.formatPct(dPct)
    sp.deltaFs:SetWidth(0)
    sp.deltaFs:SetText(pctStr)
    local rawPctW = H.measureFsWidth(sp.deltaFs, #pctStr * 7)
    local pctW = min(floor(innerW * 0.28), ceil(rawPctW) + 2)

    local remPS = max(84, innerW - pctW - 14)
    local subProbe = H.formatCopper(dCop, true, mDir)
    sp.deltaSubFs:SetWidth(0)
    sp.deltaSubFs:SetText(subProbe)
    local probeSubW = H.measureFsWidth(sp.deltaSubFs, #subProbe * 7)
    local subReserve = min(ceil(probeSubW) + 2, floor(remPS * 0.45))
    local priceBudget = max(48, max(floor(remPS * 0.55), remPS - subReserve))
    local _, rawPW = H.fitCopperToWidth(sp.priceFs, price, false, nil, priceBudget)
    local priceW = min(priceBudget, ceil(rawPW) + 2)

    local subBudget = max(24, remPS - priceW)
    local _, rawSW = H.fitCopperToWidth(sp.deltaSubFs, dCop, true, mDir, subBudget)
    local subW = min(subBudget, ceil(rawSW) + 2)
    pctW = min(max(pctW, ceil(rawPctW) + 2), max(24, innerW - priceW - 8 - subW - 6))

    sp.priceFs:ClearAllPoints()
    sp.priceFs:SetPoint("TOPLEFT", sp.panel, "TOPLEFT", 10, -39)
    sp.priceFs:SetWidth(priceW)
    H.setTextColor(sp.priceFs, isLight and STUDIO_PAL.lightHeadInk or STUDIO_PAL.darkWhiteInk)

    sp.deltaSubFs:ClearAllPoints()
    sp.deltaSubFs:SetPoint("LEFT", sp.priceFs, "RIGHT", 8, 0)
    sp.deltaSubFs:SetWidth(subW)
    H.setTextColor(sp.deltaSubFs, dCol)

    sp.deltaFs:ClearAllPoints()
    sp.deltaFs:SetPoint("LEFT", sp.deltaSubFs, "RIGHT", 6, 0)
    sp.deltaFs:SetWidth(pctW)
    H.setTextColor(sp.deltaFs, dCol)

    local statCol = isLight and pal.textSecondary or STUDIO_PAL.spotStatDark
    H.setTextColor(sp.stat1L, statCol)
    H.setTextColor(sp.stat1R, statCol)
    H.setTextColor(sp.stat2L, statCol)

    local vol = floor(H.safeNum(st.vol, H.safeNum(st.listedQty, 0)) or 0)
    sp.stat1L:SetText(format("Vol: %d", vol))
    if (st.craftCount or 0) > 0 then
        sp.stat1R:SetText(format("Crafts: %d", floor(st.craftCount)))
    elseif (st.buyCount or 0) > 0 then
        sp.stat1R:SetText(format("Buys: %d", floor(st.buyCount)))
    else
        sp.stat1R:SetText(format("Sales: %d", floor(st.sellCount or 0)))
    end

    if st.craftCost and st.craftCost > 0 then
        sp.stat2L:SetText("Craft: " .. H.formatCopper(st.craftCost, false))
    elseif st.ledgerAvgBuyPrice and st.ledgerAvgBuyPrice > 0 then
        sp.stat2L:SetText("Avg Buy: " .. H.formatCopper(st.ledgerAvgBuyPrice, false))
    elseif st.baseline and st.baseline > 0 then
        sp.stat2L:SetText("Avg: " .. H.formatCopper(st.baseline, false))
    else
        sp.stat2L:SetText("Avg: --")
    end

    if st.netProfit ~= nil then
        sp.stat2R:SetText("Profit: " .. H.formatCopper(st.netProfit, true))
        H.setTextColor(sp.stat2R, H.deltaColor(st.netProfit, pal, "textSecondary"))
    elseif st.deValue and st.deValue > 0 then
        sp.stat2R:SetText("DE: " .. H.formatCopper(st.deValue, false))
        H.setTextColor(sp.stat2R, pal.accentPurple or statCol)
    else
        sp.stat2R:SetText(format("Hi %s / Lo %s", H.formatAxisCopper(st.hi or price, false), H.formatAxisCopper(st.lo or price, false)))
        H.setTextColor(sp.stat2R, statCol)
    end

    local greenHex = isLight and "167a36" or "32d964"
    local redHex = isLight and "c02620" or "ff524d"
    local amberHex = isLight and "8f3800" or "ffa63d"
    local mutHex = isLight and "525866" or "b8c4d4"
    if sp.legendFs then
        if chartStyle == "candles" then
            sp.legendFs:SetText(format("|cff%s+Up|r |cff%s-Dn|r", greenHex, redHex))
        else
            sp.legendFs:SetText(format("|cff%sPrice|r |cff%s-- Avg|r", amberHex, mutHex))
        end
    end

    local ct = H.getChartTheme(pal)
    local pts30 = (type(st.points30d) == "table" and #st.points30d > 0) and st.points30d
        or ((not st._dualPopulated and st._rangeKey ~= "24h") and st.points or {})
    local pts24 = (type(st.points24h) == "table" and #st.points24h > 0) and st.points24h
        or ((not st._dualPopulated and st._rangeKey == "24h") and st.points or {})

    Render.renderSpotlightGraphSlot(
        sp.topGraph, pts30, st.baseline30d or st.baseline,
        price, "1 Month", chartStyle, pal, ct, true, false
    )
    Render.renderSpotlightGraphSlot(
        sp.botGraph, pts24, st.baseline24h or st.baseline,
        price, "Intraday (24h)", chartStyle, pal, ct, false, true
    )
end

function Render.renderActive(ctx)
    local ap = ctx.active
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local list = (ctx.state.snap and ctx.state.snap.mostActive) or {}
    if #list == 0 then
        for i = 1, C.MAX_ACT_ROWS do ap.rows[i]:Hide() end
        ap.emptyFs:Show()
        return
    end
    ap.emptyFs:Hide()

    local bw = max(120, H.safeNum(ap.body:GetWidth(), 240) or 240)
    local bh = max(90, H.safeNum(ap.body:GetHeight(), 140) or 140)
    local rowCount = min(C.MAX_ACT_ROWS, #list)
    local rowH = H.clamp(floor(bh / C.MAX_ACT_ROWS), 22, 42)
    local deltaW = (bw < 260) and 48 or 58
    local maxPriceW = max(52, min(floor(bw * 0.34), bw - 195))
    local priceW = H.currencyColW("overview_goblintv", false, 52, 0, maxPriceW)
    local sepCol = pal.glassSep or pal.separator or { 1, 1, 1, 0.14 }
    local accCol = pal.accentOrange or { 1, 0.6, 0.18, 1 }

    for i = 1, C.MAX_ACT_ROWS do
        local row = ap.rows[i]
        local st = list[i]
        if st then
            row._stock = st
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", ap.body, "TOPLEFT", 0, -((i - 1) * rowH))
            row:SetSize(bw, rowH)
            if row.deltaFs then row.deltaFs:SetWidth(deltaW) end
            if row.priceFs then row.priceFs:SetWidth(priceW) end

            local actCount = floor(H.safeNum(st.activityScore, 0) or 0)
            row.nameFs:SetText(H.formatNaturalItemName(st))
            H.setTextColor(row.nameFs, pal.text)
            if row.countFs then
                row.countFs:SetWidth(actCount > 0 and 24 or 1)
                row.countFs:SetText(actCount > 0 and ("x" .. tostring(actCount)) or "")
                H.setTextColor(row.countFs, pal.textMuted)
            end

            local price = H.safeNum(st.primaryPrice, H.safeNum(st.ahPrice, 0)) or 0
            row.priceFs:SetText(H.formatCopper(price, false))
            H.setTextColor(row.priceFs, pal.text)

            local dPct = H.safeNum(st.deltaPct, 0) or 0
            row.deltaFs:SetText(H.formatPct(dPct))
            H.setTextColor(row.deltaFs, H.deltaColor(dPct, pal, "textSecondary"))

            local isSel = (ctx.state.selectedKey == st.key)
            row.selBar:SetColorTexture(accCol[1], accCol[2], accCol[3], 0.95)
            row.selBar:SetShown(isSel)
            row.sep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.24 or 0.16)
            row.sep:SetShown(i < rowCount)
            row:Show()
        else
            row._stock = nil
            row:Hide()
        end
    end
end

function Render.renderTiming(ctx)
    local tp = ctx.timing
    if not tp then return end
    local pal = H.getPalette()
    local T = ns.Theme
    local isLight = (pal.mode == "light")
    local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
    local col2W = max(160, H.safeNum(tp.panel:GetWidth(), 280) or 280)
    local timH = max(68, H.safeNum(tp.panel:GetHeight(), 100) or 100)
    local compactHdr = (col2W < 336)
    local hdrSize = compactHdr and 10 or 12
    local divGap = compactHdr and 5 or 6
    local skinKey = (T and T.GetSkin and T.GetSkin()) or "standard"
    local themeSig = custom and ("baron:" .. skinKey) or (isLight and "light" or "dark")
    local tier = (timH >= 130) and "spacious"
        or ((timH >= 94) and "standard"
        or ((timH >= 78) and "compact" or "floor"))
    local layoutSig = tier .. ":" .. (compactHdr and "c" or "w") .. ":" .. themeSig

    if tp._layoutSig ~= layoutSig then
        tp._layoutSig = layoutSig
        local headInk = isLight and STUDIO_PAL.lightHeadInk or STUDIO_PAL.darkWhiteInk
        H.applyFont(tp.hdrLeftFs, hdrSize, "bold")
        H.setTextColor(tp.hdrLeftFs, headInk)
        tp.hdrLeftFs:SetText("Peak Windows")

        tp.hdrDiv:ClearAllPoints()
        tp.hdrDiv:SetPoint("LEFT", tp.hdrLeftFs, "RIGHT", divGap, 0)
        tp.hdrDiv:SetSize(1, 13)
        if custom then
            local fb = pal.frameBorder or STUDIO_PAL.defFrameBorder
            tp.hdrDiv:SetColorTexture(fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.55)
        elseif isLight then
            local dc = STUDIO_PAL.timingDivLight
            tp.hdrDiv:SetColorTexture(dc[1], dc[2], dc[3], dc[4])
        else
            local dc = STUDIO_PAL.timingDivDark
            tp.hdrDiv:SetColorTexture(dc[1], dc[2], dc[3], dc[4])
        end

        local tradeHex = isLight and "8f3800" or "FF9230"
        H.applyFont(tp.hdrRightFs, hdrSize, "bold")
        H.setTextColor(tp.hdrRightFs, headInk)
        tp.hdrRightFs:ClearAllPoints()
        tp.hdrRightFs:SetPoint("LEFT", tp.hdrDiv, "RIGHT", divGap, 0)
        tp.hdrRightFs:SetPoint("RIGHT", tp.watchBtn, "LEFT", -6, 0)
        tp.hdrRightFs:SetText(compactHdr and format("|cff%sTrade|r Hours", tradeHex) or format("Best |cff%sTrade|r Hours", tradeHex))

        local sepCol = pal.glassSep or pal.separator or STUDIO_PAL.defSep
        tp.hdrSep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.24 or 0.18)
        H.setTextColor(tp.line1, pal.text)
        H.setTextColor(tp.calloutFs, isLight and STUDIO_PAL.lightAmberText or STUDIO_PAL.darkAmberCallout)
        H.setTextColor(tp.line2, isLight and pal.textMuted or pal.textSecondary)

        if tier == "spacious" then
            tp.hdrSep:Show()
            H.applyFont(tp.line1, 12, "bold")
            tp.line1:ClearAllPoints()
            tp.line1:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -38)
            tp.line1:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -38)
            H.applyFont(tp.calloutFs, 13, "bold")
            tp.calloutFs:ClearAllPoints()
            tp.calloutFs:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -62)
            tp.calloutFs:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -62)
            tp.calloutFs:Show()
            H.applyFont(tp.line2, 10, "regular")
            tp.line2:ClearAllPoints()
            tp.line2:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -86)
            tp.line2:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -86)
        elseif tier == "standard" then
            tp.hdrSep:Show()
            H.applyFont(tp.line1, 11, "bold")
            tp.line1:ClearAllPoints()
            tp.line1:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -34)
            tp.line1:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -34)
            H.applyFont(tp.calloutFs, 12, "bold")
            tp.calloutFs:ClearAllPoints()
            tp.calloutFs:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -52)
            tp.calloutFs:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -52)
            tp.calloutFs:Show()
            H.applyFont(tp.line2, 10, "regular")
            tp.line2:ClearAllPoints()
            tp.line2:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -70)
            tp.line2:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -70)
        elseif tier == "compact" then
            tp.hdrSep:Hide()
            H.applyFont(tp.line1, 10, "bold")
            tp.line1:ClearAllPoints()
            tp.line1:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -29)
            tp.line1:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -29)
            H.applyFont(tp.calloutFs, 11, "semibold")
            tp.calloutFs:ClearAllPoints()
            tp.calloutFs:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -45)
            tp.calloutFs:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -45)
            tp.calloutFs:Show()
            H.applyFont(tp.line2, 9, "regular")
            tp.line2:ClearAllPoints()
            tp.line2:SetPoint("BOTTOMLEFT", tp.panel, "BOTTOMLEFT", 10, 6)
            tp.line2:SetPoint("BOTTOMRIGHT", tp.panel, "BOTTOMRIGHT", -10, 6)
        else
            tp.hdrSep:Hide()
            H.applyFont(tp.line1, 10, "bold")
            tp.line1:ClearAllPoints()
            tp.line1:SetPoint("TOPLEFT", tp.panel, "TOPLEFT", 10, -29)
            tp.line1:SetPoint("TOPRIGHT", tp.panel, "TOPRIGHT", -10, -29)
            tp.calloutFs:Hide()
            H.applyFont(tp.line2, 9, "regular")
            tp.line2:ClearAllPoints()
            tp.line2:SetPoint("BOTTOMLEFT", tp.panel, "BOTTOMLEFT", 10, 7)
            tp.line2:SetPoint("BOTTOMRIGHT", tp.panel, "BOTTOMRIGHT", -10, 7)
        end
    end

    local tm = (ctx.state.snap and ctx.state.snap.timing) or {}
    local st = ctx.state.selectedStock
    local rawSell = (st and st.bestSellText and st.bestSellText ~= "--" and st.bestSellText ~= "" and st.bestSellText)
        or (tm.bestSellText and tm.bestSellText ~= "--" and tm.bestSellText ~= "" and tm.bestSellText)
        or nil
    local rawBuy = (st and st.bestBuyText and st.bestBuyText ~= "--" and st.bestBuyText ~= "" and st.bestBuyText)
        or (tm.bestBuyText and tm.bestBuyText ~= "--" and tm.bestBuyText ~= "" and tm.bestBuyText)
        or nil
    local bestSell = rawSell or "--"
    local bestBuy = rawBuy or "--"
    local econKey = tostring(tm.econKey or "Normal-Horde")
    local wCnt = floor(H.safeNum(tm.watchlistCount, 0) or 0)
    local cCnt = floor(H.safeNum(tm.trackedCraftsCount, 0) or 0)

    local focusSt = st or (ctx.state.snap and ctx.state.snap.kpis and ctx.state.snap.kpis.topMover)
    local focusName, calloutTxt
    if type(focusSt) == "table" and (focusSt.name or focusSt.shortName) then
        focusName = H.formatNaturalItemName(focusSt)
        local dp = H.safeNum(focusSt.deltaPct, 0) or 0
        calloutTxt = (abs(dp) >= 0.1) and format("%s (%s)", focusName, H.formatPct(dp)) or focusName
    else
        focusName = "Scan AH for Live Trade Windows"
        calloutTxt = focusName
    end

    local line1Txt = (col2W >= 300)
        and format("Peak Sell: %s  |  Best Buy: %s", tostring(bestSell), tostring(bestBuy))
        or format("Sell: %s | Buy: %s", tostring(bestSell), tostring(bestBuy))
    if tp._lastLine1 ~= line1Txt then
        tp._lastLine1 = line1Txt
        tp.line1:SetText(line1Txt)
    end
    if tier ~= "floor" and tp._lastCallout ~= calloutTxt then
        tp._lastCallout = calloutTxt
        tp.calloutFs:SetText(calloutTxt)
    end
    local line2Txt = (tier == "floor")
        and (focusName .. " | " .. econKey)
        or format("%s | %d watched | %d crafts", econKey, wCnt, cCnt)
    if tp._lastLine2 ~= line2Txt then
        tp._lastLine2 = line2Txt
        tp.line2:SetText(line2Txt)
    end
end

function Render.paintRailFilters(ctx)
    local pal = H.getPalette()
    for _, btn in ipairs(ctx.rail.filterBtns) do
        btn._active = (btn._filterKey == ctx.state.filterKey)
        btn:Paint(pal)
    end
end

function Render.renderRailFooter(ctx, pal)
    local ft = ctx and ctx.rail and ctx.rail.footer
    if not ft then return end
    pal = pal or H.getPalette()
    local T = ns.Theme
    local isLight = (pal.mode == "light")
    local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
    local skinKey = (T and T.GetSkin and T.GetSkin()) or "standard"
    local themeSig = custom and ("baron:" .. skinKey) or (isLight and "light" or "dark")

    if ft._themeSig ~= themeSig then
        ft._themeSig = themeSig
        if custom then
            local alt = pal.cardAltBg or STUDIO_PAL.defCardAlt
            local fb = pal.frameBorder or STUDIO_PAL.defFrameBorder
            local fr = (alt[1] or 0.06) * 0.24
            local fg = (alt[2] or 0.08) * 0.24
            local fbl = (alt[3] or 0.10) * 0.24
            local sb, st, sf = STUDIO_PAL.scratchBot, STUDIO_PAL.scratchTop, STUDIO_PAL.scratchFb
            sb[1], sb[2], sb[3], sb[4] = fr, fg, fbl, 0.76
            st[1], st[2], st[3], st[4] = fr, fg, fbl, 0.52
            sf[1], sf[2], sf[3], sf[4] = fr, fg, fbl, 0.64
            H.applyVerticalGradient(ft.bg, sb, st, sf)
            ft.topSep:SetColorTexture(fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.55)
            H.applyFont(ft.brandFs, 18, "bold")
            H.setTextColor(ft.brandFs, STUDIO_PAL.footerBaronBrand)
            H.applyFont(ft.timeFs, 9, "regular")
            H.setTextColor(ft.timeFs, pal.textSecondary, 0.90)
        elseif isLight then
            H.applyVerticalGradient(ft.bg, STUDIO_PAL.footerLightBot, STUDIO_PAL.footerLightTop, STUDIO_PAL.footerLightFb)
            local ts = STUDIO_PAL.footerLightSep
            ft.topSep:SetColorTexture(ts[1], ts[2], ts[3], ts[4])
            H.applyFont(ft.brandFs, 18, "bold")
            H.setTextColor(ft.brandFs, STUDIO_PAL.footerLightBrand)
            H.applyFont(ft.timeFs, 9, "regular")
            H.setTextColor(ft.timeFs, STUDIO_PAL.footerLightTime)
        else
            H.applyVerticalGradient(ft.bg, STUDIO_PAL.footerDarkBot, STUDIO_PAL.footerDarkTop, STUDIO_PAL.footerDarkFb)
            local ts = STUDIO_PAL.footerDarkSep
            ft.topSep:SetColorTexture(ts[1], ts[2], ts[3], ts[4])
            H.applyFont(ft.brandFs, 18, "bold")
            H.setTextColor(ft.brandFs, STUDIO_PAL.footerDarkBrand)
            H.applyFont(ft.timeFs, 9, "regular")
            H.setTextColor(ft.timeFs, STUDIO_PAL.footerDarkTime)
        end
        ft.brandFs:SetText("GoblinTV")
    end

    local clockTxt = H.formatBroadcastClock(ctx.state and ctx.state.lastNowOverride)
    if ft._lastClockText ~= clockTxt then
        ft._lastClockText = clockTxt
        ft.timeFs:SetText(clockTxt)
    end
end

function Render.bindRailTile(ctx, i, offset, bw, tileH, vis, pal)
    local rp = ctx.rail
    local tile = rp and rp.tiles and rp.tiles[i]
    if not tile then return end
    pal = pal or H.getPalette()
    local isLight = (pal.mode == "light")
    local list = (ctx.state.snap and ctx.state.snap.stocks) or {}
    local clip = rp.tileClip or rp.body
    local tileGap = C.RAIL_TILE_GAP
    local strideY = tileH + tileGap

    tile._animTileH = tileH
    tile._animStrideY = strideY
    local st = (i <= vis) and list[(offset or 0) + i] or nil
    if st then
        local tileW = bw - 5
        local padX = 9
        local innerW = max(110, tileW - 18)

        tile._stock = st
        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, -((i - 1) * strideY))
        tile:SetSize(tileW, tileH)

        local isSel = (ctx.state.selectedKey == st.key)
        local sbCol = isLight and STUDIO_PAL.tileSelBarLight or STUDIO_PAL.tileSelBarDark
        tile.selBar:SetColorTexture(sbCol[1], sbCol[2], sbCol[3], sbCol[4])
        tile.selBar:SetShown(isSel)
        H.paintRailTileCard(tile, tileH, isSel, pal)

        local price = H.safeNum(st.primaryPrice, H.safeNum(st.ahPrice, 0)) or 0
        local dCop = H.safeNum(st.deltaCopper, 0) or 0
        local dPct = H.safeNum(st.deltaPct, 0) or 0
        local dCol = H.deltaColor(dPct ~= 0 and dPct or dCop, pal, "textSecondary")
        local mDir = (dCop > 0 and 1) or (dCop < 0 and -1) or (dPct > 0 and 1) or (dPct < 0 and -1) or 0

        -- Row 1 (y = -7): White bold Item Name + signed Green/Red delta immediately to the right (+6px gap)
        local naturalName = H.formatNaturalItemName(st)
        tile.nameFs:SetWidth(0)
        tile.nameFs:SetText(naturalName)
        local rawNameW = H.measureFsWidth(tile.nameFs, #naturalName * 7)
        local minNameReserve = min(ceil(rawNameW) + 2, max(48, floor(innerW * 0.42)))
        local chgBudget = max(67, floor(innerW * 0.56), innerW - minNameReserve - 6)
        chgBudget = min(chgBudget, max(44, innerW - 24 - 6))
        local _, rawChgW = H.fitCopperToWidth(tile.chgFs, dCop, true, mDir, chgBudget)
        local chgW = min(chgBudget, ceil(rawChgW) + 2)
        local maxNameW = max(24, innerW - chgW - 6)
        local _, nameW = H.fitTextToWidth(tile.nameFs, naturalName, maxNameW, 4)

        tile.nameFs:ClearAllPoints()
        tile.nameFs:SetPoint("TOPLEFT", tile, "TOPLEFT", padX, -7)
        tile.nameFs:SetWidth(nameW)
        tile.chgFs:ClearAllPoints()
        tile.chgFs:SetPoint("LEFT", tile.nameFs, "RIGHT", 6, 0)
        tile.chgFs:SetWidth(min(chgW, max(24, innerW - nameW - 6)))
        H.setTextColor(tile.nameFs, isLight and STUDIO_PAL.tileNameLight or STUDIO_PAL.tileNameDark)
        H.setTextColor(tile.chgFs, dCol)

        -- Row 2 (y = -24): Big White bold Current Price + Green/Red % change immediately to the right (+6px gap)
        local pctStr = H.formatPct(dPct)
        tile.pctFs:SetWidth(0)
        tile.pctFs:SetText(pctStr)
        local rawPctW = H.measureFsWidth(tile.pctFs, #pctStr * 7)
        local pctW = min(floor(innerW * 0.38), ceil(rawPctW) + 2)
        local maxPriceW = max(44, innerW - pctW - 6)
        local _, rawPriceW = H.fitCopperToWidth(tile.priceFs, price, false, nil, maxPriceW)
        local priceW = min(maxPriceW, ceil(rawPriceW) + 2)
        local finalPctW = min(max(pctW, ceil(rawPctW) + 2), max(24, innerW - priceW - 6))

        tile.priceFs:ClearAllPoints()
        tile.priceFs:SetPoint("TOPLEFT", tile, "TOPLEFT", padX, -24)
        tile.priceFs:SetWidth(priceW)
        tile.pctFs:ClearAllPoints()
        tile.pctFs:SetPoint("LEFT", tile.priceFs, "RIGHT", 6, 0)
        tile.pctFs:SetWidth(finalPctW)
        H.setTextColor(tile.priceFs, isLight and STUDIO_PAL.tilePriceLight or STUDIO_PAL.tilePriceDark)
        H.setTextColor(tile.pctFs, dCol)

        local sw = max(60, tileW - 18)
        local sh = max(22, tileH - 48)
        tile.spark:SetHeight(sh)
        H.drawRailSparkline(tile, st, sw, sh, pal, dCol)
        tile:Show()
    else
        tile._stock = nil
        tile:Hide()
    end
end

function Render.renderRail(ctx)
    H.cancelRailAnim(ctx)
    local rp = ctx.rail
    local pal = H.getPalette()
    local list = (ctx.state.snap and ctx.state.snap.stocks) or {}

    local vis = H.clamp(ctx.state.visibleRailTiles or C.RAIL_VISIBLE_TILES, 1, C.MAX_RAIL_TILES)
    local maxOff = max(0, #list - vis)
    ctx.state.railOffset = H.clamp(ctx.state.railOffset or 0, 0, maxOff)
    rp.sb:Update(#list, vis, ctx.state.railOffset)
    Render.renderRailFooter(ctx, pal)

    if #list == 0 then
        for i = 1, C.MAX_RAIL_TILES do rp.tiles[i]:Hide() end
        rp.emptyFs:Show()
        return
    end
    rp.emptyFs:Hide()

    local bw = max(140, H.safeNum(rp.body:GetWidth(), 200) or 200)
    local bh = max(120, H.safeNum(rp.body:GetHeight(), 480) or 480)
    local tileH = max(68, floor((bh - (vis - 1) * C.RAIL_TILE_GAP) / vis))

    for i = 1, C.MAX_RAIL_TILES do
        Render.bindRailTile(ctx, i, ctx.state.railOffset, bw, tileH, vis, pal)
    end
end

function Render.animateRailTransition(ctx, targetOffset)
    local rp = ctx.rail
    local s = ctx.state
    local list = (s.snap and s.snap.stocks) or {}
    local vis = H.clamp(s.visibleRailTiles or C.RAIL_VISIBLE_TILES, 1, C.MAX_RAIL_TILES)
    local maxOff = max(0, #list - vis)
    local destOff = H.clamp(targetOffset or 0, 0, maxOff)
    s.railOffset = destOff
    rp.sb:Update(#list, vis, destOff)

    if not H.isViewVisible(ctx.view) or H.animationsDisabled() or not (rp.tiles[1] and rp.tiles[1]._canSlide) then
        H.cancelRailAnim(ctx)
        Render.renderRail(ctx)
        return true
    end

    H.cancelRailAnim(ctx)
    local gen = s.railAnimGen
    local bw = max(140, H.safeNum(rp.body:GetWidth(), 200) or 200)
    local bh = max(120, H.safeNum(rp.body:GetHeight(), 480) or 480)
    local tileH = max(68, floor((bh - (vis - 1) * C.RAIL_TILE_GAP) / vis))
    local strideY = tileH + C.RAIL_TILE_GAP
    local slideDist = max(140, bw)
    local clip = rp.tileClip or rp.body

    local lastOutIdx = 0
    for i = 1, C.MAX_RAIL_TILES do
        if rp.tiles[i] and rp.tiles[i]:IsShown() then
            lastOutIdx = i
        end
    end

    if #list == 0 and lastOutIdx == 0 then
        rp.emptyFs:Show()
        return true
    end
    rp.emptyFs:Hide()
    s.railEmptyGen = (#list == 0) and gen or nil

    local pal = H.getPalette()
    for i = 1, C.MAX_RAIL_TILES do
        local tile = rp.tiles[i]
        if tile then
            local delay = (i - 1) * C.RAIL_STAGGER_SEC
            tile._animGen = gen
            tile._animTargetOffset = destOff
            tile._animBw = bw
            tile._animTileH = tileH
            tile._animStrideY = strideY
            tile._animVis = vis
            tile._animSlideDist = slideDist
            tile._isLastOutTile = (i == lastOutIdx)
            if tile:IsShown() then
                tile:ClearAllPoints()
                tile:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, -((i - 1) * strideY))
                if tile.SetAlpha then tile:SetAlpha(1.0) end
                tile._outTr:SetOffset(slideDist, 0)
                if tile._outTr.SetStartDelay then tile._outTr:SetStartDelay(delay) end
                if tile._outAl and tile._outAl.SetStartDelay then tile._outAl:SetStartDelay(delay) end
                tile._outAg:Play()
            elseif i <= vis and list[destOff + i] ~= nil then
                Render.bindRailTile(ctx, i, destOff, bw, tileH, vis, pal)
                tile:ClearAllPoints()
                tile:SetPoint("TOPLEFT", clip, "TOPLEFT", slideDist, -((i - 1) * strideY))
                if tile.SetAlpha then tile:SetAlpha(0.0) end
                local inDelay = (lastOutIdx > 0) and (delay + C.RAIL_OUT_DUR_SEC) or delay
                tile._inTr:SetOffset(-slideDist, 0)
                if tile._inTr.SetStartDelay then tile._inTr:SetStartDelay(inDelay) end
                if tile._inAl and tile._inAl.SetStartDelay then tile._inAl:SetStartDelay(inDelay) end
                tile._inAg:Play()
            end
        end
    end
    return true
end

---------------------------------------------------------------------------------------------------
-- Layout & Theme Repaint
---------------------------------------------------------------------------------------------------
function Render.layoutBanner(ctx, W, bannerH)
    ctx.banner:ClearAllPoints()
    ctx.banner:SetPoint("TOPLEFT", ctx.view, "TOPLEFT", 0, 0)
    ctx.banner:SetSize(W, bannerH)

    local modeW = max(280, ceil(H.safeNum(ctx.modeSeg.frame:GetWidth(), 286) or 286))
    local rangeW = max(136, ceil(H.safeNum(ctx.rangeSeg.frame:GetWidth(), 148) or 148))
    local rightLimit = W - 2 - modeW - 8 - rangeW - 10
    local badgeW = 76
    local leftStart = 2 + badgeW + 8
    local availLeft = max(120, rightLimit - leftStart)

    local metaW = H.clamp(ceil(H.safeNum(ctx.metaPill.frame:GetWidth(), 130) or 130), 76, 185)
    local greetNat = max(90, ceil(H.safeNum(ctx.greetingFs:GetStringWidth(), 170) or 170) + 6)
    local maxGreetW = max(84, availLeft - metaW - 8)
    local greetW = min(greetNat, maxGreetW)
    ctx.greetingFs:SetWidth(greetW)
    if leftStart + greetW + 8 + metaW > rightLimit then
        metaW = max(60, rightLimit - (leftStart + greetW + 8))
        ctx.metaPill.frame:SetWidth(metaW)
    end

    return {
        banner     = { x = 0, y = 0, w = W, h = bannerH },
        bloomBadge = { x = 2, y = 6, w = badgeW, h = 20 },
        greeting   = { x = leftStart, y = 6, w = greetW, h = 20 },
        metaPill   = { x = leftStart + greetW + 8, y = 6, w = metaW, h = 20 },
        rangeSeg   = { x = W - 2 - modeW - 8 - rangeW, y = 3, w = rangeW, h = 26 },
        modeSeg    = { x = W - 2 - modeW, y = 3, w = modeW, h = 26 },
    }
end

function Render.layoutView(ctx, w, h)
    local st = ctx.state
    local W = max(960, floor(H.safeNum(w, H.safeNum(ctx.view:GetWidth(), st.width)) or 1080))
    local Hgt = max(540, floor(H.safeNum(h, H.safeNum(ctx.view:GetHeight(), st.height)) or 642))
    st.width, st.height = W, Hgt
    ctx.view:SetSize(W, Hgt)

    local bannerH = 32
    local bodyTop = 38
    local gap = (Hgt >= 900) and 12 or ((Hgt >= 750) and 10 or 8)
    local bodyH = max(360, Hgt - bodyTop)

    local bannerRects = Render.layoutBanner(ctx, W, bannerH)

    local availW = W - 2 * gap
    local col1W = floor(availW * 0.535)
    local col2W = floor(availW * 0.270)
    local col3W = availW - col1W - col2W
    local col1X = 0
    local col2X = col1W + gap
    local col3X = col1W + col2W + 2 * gap

    -- Column 1: Stage + News
    local stageH = floor((bodyH - gap) * 0.58)
    local newsH = bodyH - gap - stageH

    ctx.stage.panel:ClearAllPoints()
    ctx.stage.panel:SetPoint("TOPLEFT", ctx.view, "TOPLEFT", col1X, -bodyTop)
    ctx.stage.panel:SetSize(col1W, stageH)

    local canvasH = max(84, stageH - 74)
    ctx.stage.canvas:ClearAllPoints()
    ctx.stage.canvas:SetPoint("TOPLEFT", ctx.stage.panel, "TOPLEFT", 8, -36)
    ctx.stage.canvas:SetSize(max(120, col1W - 16), canvasH)

    local stripW = max(120, col1W - 2)
    local cellW = floor(stripW / 3)
    for idx = 1, 3 do
        local cw = (idx == 3) and (stripW - 2 * cellW) or cellW
        local cell = ctx.stage.kpiCells[idx]
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", ctx.stage.tickerStrip, "TOPLEFT", (idx - 1) * cellW, 0)
        cell:SetSize(cw, 36)
        if idx < 3 then
            local dv = ctx.stage.kpiDivs[idx]
            dv:ClearAllPoints()
            dv:SetPoint("TOPLEFT", ctx.stage.tickerStrip, "TOPLEFT", idx * cellW, -5)
            dv:SetPoint("BOTTOMLEFT", ctx.stage.tickerStrip, "BOTTOMLEFT", idx * cellW, 5)
        end
    end

    local newsY = bodyTop + stageH + gap
    ctx.news.panel:ClearAllPoints()
    ctx.news.panel:SetPoint("TOPLEFT", ctx.view, "TOPLEFT", col1X, -newsY)
    ctx.news.panel:SetSize(col1W, newsH)
    local newsBodyH = max(60, newsH - 43)
    ctx.news.body:SetSize(max(120, col1W - 12), newsBodyH)
    local leadH = (newsBodyH >= 240) and 48 or 42
    local bulletCount = H.clamp(floor(max(48, newsBodyH - leadH) / 28), 3, C.MAX_NEWS_ROWS - 1)
    st.visibleNewsRows = H.clamp(1 + bulletCount, 4, C.MAX_NEWS_ROWS)
    if ctx.news.statusPill then
        ctx.news.statusPill:SetWidth((col1W < 460) and 68 or 78)
    end

    -- Column 2: Full Dual-Graph Spotlight (~80-88%) + compact Coming Up / Timing (86..152px); Most Active hidden
    local col2Avail = bodyH - gap
    local timH = H.clamp(floor(col2Avail * 0.20), 86, 152)
    local spotH = col2Avail - timH
    local actH = 0

    ctx.spot.panel:ClearAllPoints()
    ctx.spot.panel:SetPoint("TOPLEFT", ctx.view, "TOPLEFT", col2X, -bodyTop)
    ctx.spot.panel:SetSize(col2W, spotH)
    local spotCanvasW = max(80, col2W - 16)
    local spotCanvasH = max(120, spotH - 105)
    ctx.spot.canvas:SetSize(spotCanvasW, spotCanvasH)

    local graphGap = 8
    local topGH = floor((spotCanvasH - graphGap) * 0.5)
    local botGH = spotCanvasH - graphGap - topGH
    if ctx.spot.topGraph and ctx.spot.topGraph.frame then
        ctx.spot.topGraph.frame:ClearAllPoints()
        ctx.spot.topGraph.frame:SetPoint("TOPLEFT", ctx.spot.canvas, "TOPLEFT", 0, 0)
        ctx.spot.topGraph.frame:SetSize(spotCanvasW, topGH)
    end
    if ctx.spot.botGraph and ctx.spot.botGraph.frame then
        ctx.spot.botGraph.frame:ClearAllPoints()
        ctx.spot.botGraph.frame:SetPoint("TOPLEFT", ctx.spot.canvas, "TOPLEFT", 0, -(topGH + graphGap))
        ctx.spot.botGraph.frame:SetSize(spotCanvasW, botGH)
    end

    ctx.active.panel:Hide()
    ctx.active.body:SetSize(max(100, col2W - 8), 110)

    local timY = bodyTop + spotH + gap
    ctx.timing.panel:ClearAllPoints()
    ctx.timing.panel:SetPoint("TOPLEFT", ctx.view, "TOPLEFT", col2X, -timY)
    ctx.timing.panel:SetSize(col2W, timH)

    -- Column 3: Locked-In 5-Card Stocks Ticker Rail
    ctx.rail.panel:ClearAllPoints()
    ctx.rail.panel:SetPoint("TOPLEFT", ctx.view, "TOPLEFT", col3X, -bodyTop)
    ctx.rail.panel:SetSize(col3W, bodyH)

    local fbW = max(120, col3W - 12)
    local btnGap = 3
    local eachW = floor((fbW - 3 * btnGap) / 4)
    for idx, b in ipairs(ctx.rail.filterBtns) do
        local bw = (idx == 4) and (fbW - 3 * (eachW + btnGap)) or eachW
        b:ClearAllPoints()
        b:SetPoint("LEFT", ctx.rail.filterBar, "LEFT", (idx - 1) * (eachW + btnGap), 0)
        b:SetSize(bw, 22)
    end

    local railFooterH = C.RAIL_FOOTER_H
    local railBodyH = max(120, bodyH - 40 - railFooterH)
    ctx.rail.body:SetSize(max(120, col3W - 8), railBodyH)
    if ctx.rail.tileClip and ctx.rail.tileClip.SetSize then
        ctx.rail.tileClip:SetSize(max(115, col3W - 13), railBodyH)
    end
    if ctx.rail.footer and ctx.rail.footer.SetSize then
        ctx.rail.footer:SetSize(max(120, col3W - 2), railFooterH)
    end
    st.visibleRailTiles = C.RAIL_VISIBLE_TILES

    ctx.view._geometry = {
        W = W, H = Hgt, gap = gap,
        bannerH = bannerH, bodyTop = bodyTop, bodyH = bodyH,
        col1W = col1W, col2W = col2W, col3W = col3W,
        stageH = stageH, newsH = newsH,
        spotH = spotH, actH = actH, timH = timH,
        banner = bannerRects.banner,
        bloomBadge = bannerRects.bloomBadge,
        greeting = bannerRects.greeting,
        metaPill = bannerRects.metaPill,
        rangeSeg = bannerRects.rangeSeg,
        modeSeg = bannerRects.modeSeg,
        stagePanel = { x = col1X, y = bodyTop, w = col1W, h = stageH },
        stageCanvas = { x = col1X + 8, y = bodyTop + 36, w = max(120, col1W - 16), h = canvasH },
        tickerStrip = { x = col1X + 1, y = bodyTop + stageH - 37, w = stripW, h = 36 },
        newsPanel = { x = col1X, y = newsY, w = col1W, h = newsH },
        spotlightPanel = { x = col2X, y = bodyTop, w = col2W, h = spotH },
        spotTopGraph = { x = col2X + 8, y = bodyTop + 97, w = spotCanvasW, h = topGH },
        spotBotGraph = { x = col2X + 8, y = bodyTop + 97 + topGH + graphGap, w = spotCanvasW, h = botGH },
        activePanel = { x = col2X, y = bodyTop + spotH, w = 0, h = 0, hidden = true },
        timingPanel = { x = col2X, y = timY, w = col2W, h = timH },
        railPanel = { x = col3X, y = bodyTop, w = col3W, h = bodyH },
        railBody = { x = col3X + 4, y = bodyTop + 35, w = max(120, col3W - 8), h = railBodyH },
        railFooter = { x = col3X + 1, y = bodyTop + bodyH - 1 - railFooterH, w = max(120, col3W - 2), h = railFooterH },
    }

    if st.snap then
        Render.renderStage(ctx)
        Render.renderTickerStrip(ctx)
        Render.renderNews(ctx)
        Render.renderSpotlight(ctx)
        Render.renderActive(ctx)
        Render.renderTiming(ctx)
        Render.renderRail(ctx)
    end
end

function Render.paintStudioBackdrop(ctx, pal)
    if not (ctx and ctx.studioBg and ctx.studioBeams and ctx.studioVignette) then return end
    pal = pal or H.getPalette()
    local T = ns.Theme
    local isLight = (pal.mode == "light")
    local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true

    ctx.studioBg:Show()
    if custom then
        local win = pal.winBg or { 0.08, 0.09, 0.11, 1 }
        local fb = pal.frameBorder or { 0.72, 0.56, 0.22, 1 }
        local wr, wg, wb = (win[1] or 0.08) * 0.40, (win[2] or 0.09) * 0.40, (win[3] or 0.11) * 0.40
        local botCol = { wr, wg, wb, 0.16 }
        local topCol = { wr, wg, wb, 0.08 }
        local fbCol  = { wr, wg, wb, 0.12 }
        H.applyVerticalGradient(ctx.studioBg, botCol, topCol, fbCol)
        ctx.studioBeams:SetVertexColor(
            (fb[1] or 0.72) * 0.45 + 0.55,
            (fb[2] or 0.56) * 0.45 + 0.55,
            (fb[3] or 0.22) * 0.45 + 0.55,
            0.14
        )
        ctx.studioBeams:Show()
        ctx.studioVignette:Hide()
        for _, e in ipairs(ctx.studioFrameEdges or {}) do
            e:Hide()
        end
    elseif isLight then
        H.applyVerticalGradient(ctx.studioBg,
            { 0.918, 0.933, 0.961, 0.98 },
            { 0.863, 0.894, 0.941, 0.96 },
            { 0.890, 0.914, 0.951, 0.97 }
        )
        ctx.studioBeams:SetVertexColor(1.00, 1.00, 1.00, 0.42)
        ctx.studioBeams:Show()
        H.applyVerticalGradient(ctx.studioVignette,
            { 0.84, 0.88, 0.94, 0.06 },
            { 0.72, 0.79, 0.90, 0.12 },
            { 0.78, 0.84, 0.92, 0.09 }
        )
        ctx.studioVignette:Show()
        for _, e in ipairs(ctx.studioFrameEdges or {}) do
            e:SetColorTexture(0.14, 0.24, 0.38, 0.16)
            e:Show()
        end
    else
        H.applyVerticalGradient(ctx.studioBg,
            { 0.039, 0.059, 0.094, 0.98 },
            { 0.086, 0.137, 0.212, 0.96 },
            { 0.063, 0.098, 0.153, 0.97 }
        )
        ctx.studioBeams:SetVertexColor(0.56, 0.72, 0.92, 0.26)
        ctx.studioBeams:Show()
        H.applyVerticalGradient(ctx.studioVignette,
            { 0.02, 0.03, 0.06, 0.34 },
            { 0.14, 0.22, 0.34, 0.10 },
            { 0.06, 0.09, 0.14, 0.22 }
        )
        ctx.studioVignette:Show()
        for _, e in ipairs(ctx.studioFrameEdges or {}) do
            e:SetColorTexture(0.48, 0.66, 0.88, 0.22)
            e:Show()
        end
    end
end

function Render.applyThemeView(ctx, chromeOnly)
    local pal = H.getPalette()
    local T = ns.Theme
    local isLight = (pal.mode == "light")
    local custom = (T and T.IsCustomSkin and T.IsCustomSkin()) == true
    local amber = pal.accentOrange or STUDIO_PAL.defAmber
    local amberText = isLight and STUDIO_PAL.lightAmberText or amber
    local sepCol = pal.glassSep or pal.separator or STUDIO_PAL.defSep

    -- Atmospheric studio backdrop
    Render.paintStudioBackdrop(ctx, pal)

    -- Row 0 Banner Studio Rail
    if ctx.banner and ctx.banner.bg and ctx.banner.botSep then
        if custom then
            local alt = pal.cardAltBg or STUDIO_PAL.defCardAlt
            local fb = pal.frameBorder or STUDIO_PAL.defFrameBorder
            local br, bg, bb = (alt[1] or 0.06) * 0.30, (alt[2] or 0.08) * 0.30, (alt[3] or 0.10) * 0.30
            local sb, st, sf = STUDIO_PAL.scratchBot, STUDIO_PAL.scratchTop, STUDIO_PAL.scratchFb
            sb[1], sb[2], sb[3], sb[4] = br, bg, bb, 0.42
            st[1], st[2], st[3], st[4] = br, bg, bb, 0.54
            sf[1], sf[2], sf[3], sf[4] = br, bg, bb, 0.48
            H.applyVerticalGradient(ctx.banner.bg, sb, st, sf)
            ctx.banner.botSep:SetColorTexture(fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.46)
        elseif isLight then
            H.applyVerticalGradient(ctx.banner.bg, STUDIO_PAL.bannerLightBot, STUDIO_PAL.bannerLightTop, STUDIO_PAL.bannerLightFb)
            local bs = STUDIO_PAL.bannerLightSep
            ctx.banner.botSep:SetColorTexture(bs[1], bs[2], bs[3], bs[4])
        else
            H.applyVerticalGradient(ctx.banner.bg, STUDIO_PAL.bannerDarkBot, STUDIO_PAL.bannerDarkTop, STUDIO_PAL.bannerDarkFb)
            local bs = STUDIO_PAL.bannerDarkSep
            ctx.banner.botSep:SetColorTexture(bs[1], bs[2], bs[3], bs[4])
        end
    end
    local bbBg = isLight and STUDIO_PAL.bbBgLight or STUDIO_PAL.bbBgDark
    local bbInk = isLight and STUDIO_PAL.bbInkLight or STUDIO_PAL.bbInkDark
    ctx.bloomBadge.bg:SetColorTexture(bbBg[1], bbBg[2], bbBg[3], bbBg[4])
    H.applyFont(ctx.bloomBadge.label, 10, "semibold")
    H.setTextColor(ctx.bloomBadge.label, bbInk)

    H.applyFont(ctx.greetingFs, 14, "semibold")
    H.setTextColor(ctx.greetingFs, pal.text)
    if ctx.metaPill and ctx.metaPill.SetVariant then ctx.metaPill:SetVariant(ctx.metaPill.variant or "neutral") end
    if ctx.modeSeg and ctx.modeSeg.UpdateTheme then ctx.modeSeg:UpdateTheme() end
    if ctx.rangeSeg and ctx.rangeSeg.UpdateTheme then ctx.rangeSeg:UpdateTheme() end

    -- Panels
    ctx.stage.panel:PaintCard(pal)
    ctx.news.panel:PaintCard(pal)
    ctx.spot.panel:PaintCard(pal)
    ctx.active.panel:PaintCard(pal)
    ctx.timing.panel:PaintCard(pal)
    ctx.rail.panel:PaintCard(pal)

    -- Stage chrome
    local s = ctx.stage
    s.slideBadge.bg:SetColorTexture(amber[1], amber[2], amber[3], isLight and 0.16 or 0.22)
    H.applyFont(s.slideBadge.label, 9, "semibold")
    H.setTextColor(s.slideBadge.label, amberText)
    H.applyFont(s.titleFs, 12, "semibold")
    H.setTextColor(s.titleFs, pal.text)
    H.applyFont(s.counterFs, 10, "semibold")
    H.setTextColor(s.counterFs, pal.textSecondary)
    H.setTextColor(s.legendFs, pal.textMuted)
    H.setTextColor(s.volMaxFs, pal.textMuted)
    H.setTextColor(s.emptyFs, pal.textMuted)
    if s.styleBtn then s.styleBtn:Paint(pal) end
    s.prevBtn:Paint(pal)
    s.nextBtn:Paint(pal)
    s.autoBtn:Paint(pal)
    s.unpinBtn:Paint(pal)
    s.hdrSep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.30 or 0.22)

    if custom then
        local alt = pal.cardAltBg or STUDIO_PAL.defCardAlt
        local fb = pal.frameBorder or STUDIO_PAL.defFrameBorder
        local tr, tg, tb = (alt[1] or 0.06) * 0.35, (alt[2] or 0.08) * 0.35, (alt[3] or 0.10) * 0.35
        local sb, st, sf = STUDIO_PAL.scratchBot, STUDIO_PAL.scratchTop, STUDIO_PAL.scratchFb
        sb[1], sb[2], sb[3], sb[4] = tr, tg, tb, 0.56
        st[1], st[2], st[3], st[4] = tr, tg, tb, 0.66
        sf[1], sf[2], sf[3], sf[4] = tr, tg, tb, 0.61
        H.applyVerticalGradient(s.tickerStrip.bg, sb, st, sf)
        s.tickerStrip.topSep:SetColorTexture(fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.72)
        if s.tickerStrip.leftBar then
            s.tickerStrip.leftBar:SetColorTexture(fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.94)
        end
    elseif isLight then
        H.applyVerticalGradient(s.tickerStrip.bg, STUDIO_PAL.stripLightBot, STUDIO_PAL.stripLightTop, STUDIO_PAL.stripLightFb)
        s.tickerStrip.topSep:SetColorTexture(0.840, 0.410, 0.040, 0.55)
        if s.tickerStrip.leftBar then
            local lb = STUDIO_PAL.chyronBarLight
            s.tickerStrip.leftBar:SetColorTexture(lb[1], lb[2], lb[3], lb[4])
        end
    else
        H.applyVerticalGradient(s.tickerStrip.bg, STUDIO_PAL.stripDarkBot, STUDIO_PAL.stripDarkTop, STUDIO_PAL.stripDarkFb)
        s.tickerStrip.topSep:SetColorTexture(0.941, 0.518, 0.125, 0.72)
        if s.tickerStrip.leftBar then
            local lb = STUDIO_PAL.chyronBarDark
            s.tickerStrip.leftBar:SetColorTexture(lb[1], lb[2], lb[3], lb[4])
        end
    end
    for idx = 1, 3 do
        H.applyFont(s.kpiCells[idx].kLabel, 9, "semibold")
        H.setTextColor(s.kpiCells[idx].kLabel, pal.textMuted)
        H.applyFont(s.kpiCells[idx].kVal, 12, "bold")
        if idx < 3 then
            if custom then
                local fb = pal.frameBorder or STUDIO_PAL.defFrameBorder
                s.kpiDivs[idx]:SetColorTexture(fb[1] or 0.72, fb[2] or 0.56, fb[3] or 0.22, 0.36)
            elseif isLight then
                local kd = STUDIO_PAL.kpiDivLight
                s.kpiDivs[idx]:SetColorTexture(kd[1], kd[2], kd[3], kd[4])
            else
                local kd = STUDIO_PAL.kpiDivDark
                s.kpiDivs[idx]:SetColorTexture(kd[1], kd[2], kd[3], kd[4])
            end
        end
    end

    -- Headlines chrome ("Top News")
    H.applyFont(ctx.news.titleFs, 14, "bold")
    H.setTextColor(ctx.news.titleFs, isLight and STUDIO_PAL.lightHeadInk or STUDIO_PAL.darkHeadInk)
    Render.paintNewsStatusPill(ctx, pal)
    ctx.news.hdrSep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.30 or 0.22)
    ctx.news.sb:Paint(pal)
    H.setTextColor(ctx.news.emptyFs, pal.textMuted)
    Render.paintNewsFilters(ctx)

    -- Spotlight chrome
    local spotStatCol = isLight and pal.textSecondary or STUDIO_PAL.spotStatDark
    local spotSlotTitleCol = isLight and STUDIO_PAL.lightAmberText or STUDIO_PAL.darkAmberCallout
    H.applyFont(ctx.spot.titleFs, 15, "bold")
    H.setTextColor(ctx.spot.titleFs, isLight and STUDIO_PAL.lightHeadInk or STUDIO_PAL.darkWhiteInk)
    H.applyFont(ctx.spot.priceFs, 14, "bold")
    H.setTextColor(ctx.spot.priceFs, isLight and STUDIO_PAL.lightHeadInk or STUDIO_PAL.darkWhiteInk)
    H.setTextColor(ctx.spot.stat1L, spotStatCol)
    H.setTextColor(ctx.spot.stat1R, spotStatCol)
    H.setTextColor(ctx.spot.stat2L, spotStatCol)
    H.setTextColor(ctx.spot.hiFs, pal.textMuted)
    H.setTextColor(ctx.spot.loFs, pal.textMuted)
    if ctx.spot.topGraph then
        H.applyFont(ctx.spot.topGraph.titleFs, 10, "bold")
        H.setTextColor(ctx.spot.topGraph.titleFs, spotSlotTitleCol)
        H.setTextColor(ctx.spot.topGraph.emptyFs, pal.textMuted)
    end
    if ctx.spot.botGraph then
        H.applyFont(ctx.spot.botGraph.titleFs, 10, "bold")
        H.setTextColor(ctx.spot.botGraph.titleFs, spotSlotTitleCol)
        H.setTextColor(ctx.spot.botGraph.emptyFs, pal.textMuted)
    end
    ctx.spot.hdrSep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.30 or 0.22)
    ctx.spot.statSep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.24 or 0.16)
    if ctx.spot.styleChip then ctx.spot.styleChip:Paint(pal) end
    ctx.spot.pinBtn:Paint(pal)
    ctx.spot.deepBtn:Paint(pal)

    -- Most Active chrome
    H.applyFont(ctx.active.titleFs, 11, "semibold")
    H.setTextColor(ctx.active.titleFs, amberText)
    H.setTextColor(ctx.active.subFs, pal.textMuted)
    H.setTextColor(ctx.active.emptyFs, pal.textMuted)
    ctx.active.hdrSep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.30 or 0.22)

    -- Timing footer chrome ("Peak Windows | Best Trade Hours")
    ctx.timing.watchBtn:Paint(pal)
    if not chromeOnly then
        Render.renderTiming(ctx)
    end

    -- Right Rail chrome
    ctx.rail.hdrSep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isLight and 0.30 or 0.22)
    ctx.rail.sb:Paint(pal)
    H.setTextColor(ctx.rail.emptyFs, pal.textMuted)
    Render.paintRailFilters(ctx)
    if not chromeOnly then
        Render.renderRailFooter(ctx, pal)
    end

    if not chromeOnly and ctx.state.snap then
        Render.renderStage(ctx)
        Render.renderTickerStrip(ctx)
        Render.renderNews(ctx)
        Render.renderSpotlight(ctx)
        Render.renderActive(ctx)
        Render.renderRail(ctx)
    end
end

---------------------------------------------------------------------------------------------------
-- Main View Factory: ns.DashboardBloomberg.Create(parent, opts)
---------------------------------------------------------------------------------------------------
function UI.Create(parent, opts)
    opts = opts or {}
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    if view.SetClipsChildren then view:SetClipsChildren(true) end

    local db = (type(_G.MerchantMasterDB) == "table") and _G.MerchantMasterDB or {}
    local savedRange = db.dashboardBriefRange
    if not C.RANGE_DAYS[savedRange] then savedRange = "7d" end
    local savedChartStyle = (db.dashboardChartStyle == "candles") and "candles" or "line"

    local state = {
        mode = "bloomberg",
        rangeKey = savedRange,
        chartStyle = savedChartStyle,
        filterKey = "all",
        newsFilter = "all",
        selectedKey = nil,
        selectedStock = nil,
        pinnedKey = nil,
        slideIndex = 1,
        activeSlide = nil,
        autoRotate = true,
        stageHovered = false,
        railHovered = false,
        railAnimGen = 0,
        newsOffset = 0,
        railOffset = 0,
        visibleNewsRows = 6,
        visibleRailTiles = C.RAIL_VISIBLE_TILES,
        filteredNews = {},
        width = max(960, H.safeNum(parent and parent.GetWidth and parent:GetWidth(), 1080) or 1080),
        height = max(540, H.safeNum(parent and parent.GetHeight and parent:GetHeight(), 642) or 642),
        snap = nil,
        lastNowOverride = nil,
        lastFreshnessText = nil,
        themeDirty = false,
    }
    view._state = state

    local ctx = {
        view = view,
        opts = opts,
        state = state,
        autoTimer = nil,
        railTimer = nil,
        inTimerSchedule = false,
        inRailTimerSchedule = false,
    }
    view._ctx = ctx

    function ctx.openDeep(targetSpec)
        if not targetSpec then return end
        local fn = opts.onOpenDeepAnalysis or (ns.app and ns.app.openDeepAnalysis)
        if type(fn) == "function" then
            fn(targetSpec, { tab = "dashboard", mode = "bloomberg" })
        end
    end

    function ctx.addToCart(itemID, qty, name)
        local id = H.safeNum(itemID, 0) or 0
        if id <= 0 then return false end
        local q = max(1, floor(H.safeNum(qty, 1) or 1))
        if type(opts.onAddToCart) == "function" then
            return opts.onAddToCart(id, q, name) ~= false
        end
        local cur = ns.app
        if cur and type(cur.addUnifiedShoppingItem) == "function" then
            cur.addUnifiedShoppingItem({
                key = "item:" .. tostring(id),
                name = name or ("Item #" .. tostring(id)),
                itemID = id,
                qty = q,
                demandList = { { itemID = id, qty = q, role = "GoblinTV Desk" } },
                sourceLabel = "GoblinTV Desk",
            })
            return true
        end
        return false
    end

    -- Auto-rotation timer management (ZERO OnUpdate, NEVER calls app.refresh!)
    ctx.autoTimerGen = 0
    ctx.autoTimerAfterPending = false
    ctx.railTimerGen = 0
    ctx.railTimerAfterPending = false

    local function cancelAutoTimer()
        ctx.autoTimerGen = (ctx.autoTimerGen or 0) + 1
        ctx.autoTimerAfterPending = false
        if ctx.autoTimer and type(ctx.autoTimer.Cancel) == "function" then
            ctx.autoTimer:Cancel()
        end
        ctx.autoTimer = nil
    end

    local function armAutoTimer(forceReset)
        if not state.autoRotate or not H.isViewVisible(view) or not _G.C_Timer then
            cancelAutoTimer()
            return
        end
        if not forceReset and (ctx.autoTimer ~= nil or ctx.autoTimerAfterPending) then
            return
        end
        cancelAutoTimer()
        if type(_G.C_Timer.NewTimer) == "function" then
            ctx.autoTimer = _G.C_Timer.NewTimer(C.AUTO_ROTATE_SEC, function()
                ctx.autoTimer = nil
                if not H.isViewVisible(view) then return end
                view:OnAutoTick()
                if state.autoRotate and H.isViewVisible(view) then
                    armAutoTimer(false)
                end
            end)
        elseif type(_G.C_Timer.After) == "function" and not ctx.inTimerSchedule then
            -- Guard against synchronous C_Timer.After mocks in headless unit harnesses
            local myGen = ctx.autoTimerGen
            ctx.inTimerSchedule = true
            ctx.autoTimerAfterPending = true
            local ranSync = false
            _G.C_Timer.After(C.AUTO_ROTATE_SEC, function()
                ranSync = true
                if ctx.inTimerSchedule then
                    ctx.autoTimerAfterPending = false
                    return
                end
                if myGen ~= ctx.autoTimerGen then return end
                ctx.autoTimerAfterPending = false
                if not H.isViewVisible(view) then return end
                view:OnAutoTick()
                if state.autoRotate and H.isViewVisible(view) then
                    armAutoTimer(false)
                end
            end)
            ctx.inTimerSchedule = false
            if ranSync then
                ctx.autoTimerAfterPending = false
                return
            end
        end
    end

    local function cancelRailTimer()
        ctx.railTimerGen = (ctx.railTimerGen or 0) + 1
        ctx.railTimerAfterPending = false
        if ctx.railTimer and type(ctx.railTimer.Cancel) == "function" then
            ctx.railTimer:Cancel()
        end
        ctx.railTimer = nil
    end

    local function armRailTimer(forceReset)
        if not state.autoRotate or not H.isViewVisible(view) or not _G.C_Timer then
            cancelRailTimer()
            return
        end
        if not forceReset and (ctx.railTimer ~= nil or ctx.railTimerAfterPending) then
            return
        end
        cancelRailTimer()
        if type(_G.C_Timer.NewTimer) == "function" then
            ctx.railTimer = _G.C_Timer.NewTimer(C.RAIL_ROTATE_SEC, function()
                ctx.railTimer = nil
                if not H.isViewVisible(view) then return end
                view:OnRailAutoTick()
                if state.autoRotate and H.isViewVisible(view) then
                    armRailTimer(false)
                end
            end)
        elseif type(_G.C_Timer.After) == "function" and not ctx.inRailTimerSchedule then
            local myGen = ctx.railTimerGen
            ctx.inRailTimerSchedule = true
            ctx.railTimerAfterPending = true
            local ranSync = false
            _G.C_Timer.After(C.RAIL_ROTATE_SEC, function()
                ranSync = true
                if ctx.inRailTimerSchedule then
                    ctx.railTimerAfterPending = false
                    return
                end
                if myGen ~= ctx.railTimerGen then return end
                ctx.railTimerAfterPending = false
                if not H.isViewVisible(view) then return end
                view:OnRailAutoTick()
                if state.autoRotate and H.isViewVisible(view) then
                    armRailTimer(false)
                end
            end)
            ctx.inRailTimerSchedule = false
            if ranSync then
                ctx.railTimerAfterPending = false
                return
            end
        end
    end
    ctx.armRailTimer = function(forceReset)
        armRailTimer(forceReset ~= false)
    end

    -- Build all UI panels once
    Builders.buildStudioBackdrop(ctx)
    Builders.buildBanner(ctx)
    Builders.buildStagePanel(ctx)
    Builders.buildNewsPanel(ctx)
    Builders.buildSpotlightPanel(ctx)
    Builders.buildActivePanel(ctx)
    Builders.buildTimingPanel(ctx)
    Builders.buildRailPanel(ctx)

    -- Public View API
    function view:Layout(w, h)
        Render.layoutView(ctx, w, h)
    end

    local function getWatchlistSig()
        local WL = ns.Watchlist
        if not WL then return "0" end
        if type(WL.GetVersion) == "function" then
            local ok, ver = pcall(WL.GetVersion)
            if ok and ver ~= nil then return tostring(ver) end
        end
        if type(WL.GetEntries) ~= "function" then return "0" end
        local ok, entries = pcall(WL.GetEntries)
        if not (ok and type(entries) == "table") then return "0" end
        return tostring(#entries)
    end

    local function syncSavedRange()
        local dbRef = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or nil
        local savedR = dbRef and dbRef.dashboardBriefRange or nil
        if C.RANGE_DAYS[savedR] and savedR ~= state.rangeKey then
            state.rangeKey = savedR
            if ctx.rangeSeg and ctx.rangeSeg.SetActive then ctx.rangeSeg:SetActive(savedR, true) end
            state.lastRenderSig = nil
        end
    end

    function view:ApplyTheme(chromeOnly)
        state.themeDirty = false
        if chromeOnly == true then
            Render.applyThemeView(ctx, true)
            return
        end
        if state.snap == nil then
            state.lastRenderSig = nil
        else
            local T = ns.Theme
            if T and type(T.GetCurrencyRevision) == "function" then
                local okC, cr = pcall(T.GetCurrencyRevision)
                if okC then state.lastCurrencyRev = H.safeNum(cr, state.lastCurrencyRev) end
            end
        end
        Render.applyThemeView(ctx, false)
    end

    function view:Refresh(force, nowOverride, refreshOpts)
        syncSavedRange()
        state.lastNowOverride = nowOverride
        local Model = ns.DashboardBloombergModel
        if force then
            state.lastRenderSig = nil
            if Model and type(Model.InvalidateCache) == "function" then Model.InvalidateCache() end
            if ns.DashboardBrief and type(ns.DashboardBrief.InvalidateCache) == "function" then
                ns.DashboardBrief.InvalidateCache()
            end
        end

        local rawEcon = nil
        if type(opts.getEconKey) == "function" then
            local okE, ek = pcall(opts.getEconKey)
            if okE and not H.isSecret(ek) then rawEcon = ek end
        end
        local econKey = H.resolveEconKey(rawEcon)
        local freshness = nil
        if type(opts.getFreshnessText) == "function" then
            local okF, fr = pcall(opts.getFreshnessText)
            if okF and not H.isSecret(fr) and type(fr) == "string" and fr ~= "" then freshness = fr end
        end
        if not freshness and ns.Pricing and type(ns.Pricing.GetSnapshotFreshnessLabel) == "function" then
            local okF, fr = pcall(ns.Pricing.GetSnapshotFreshnessLabel, econKey)
            if okF and not H.isSecret(fr) and type(fr) == "string" and fr ~= "" then freshness = fr end
        end
        freshness = freshness or "Live"
        local priceRev = nil
        if type(ns.GetPriceDataRevision) == "function" then
            local okP, pr = pcall(ns.GetPriceDataRevision)
            if okP then priceRev = H.safeNum(pr, nil) end
        end
        priceRev = priceRev or H.safeNum(ns.priceCacheEpoch, 0) or 0
        local Store = ns.Analytics and ns.Analytics.Store
        local storeVer = (Store and H.safeNum(Store.version, 0)) or 0
        local ahVer = (Store and H.safeNum(Store.ahSalesVersion, 0)) or 0
        local accVer = (Store and H.safeNum(Store.accountingVersion, 0)) or 0
        local gold = 0
        if type(_G.GetMoney) == "function" then
            local okM, mv = pcall(_G.GetMoney)
            if okM then gold = H.safeNum(mv, 0) or 0 end
        end
        local wlSig = getWatchlistSig()
        local T = ns.Theme
        local currencyRev = 0
        if T and type(T.GetCurrencyRevision) == "function" then
            local okC, cr = pcall(T.GetCurrencyRevision)
            if okC then currencyRev = H.safeNum(cr, 0) or 0 end
        end
        local nowSecVal = nil
        if Store and type(Store.Now) == "function" then
            local okN, nv = pcall(Store.Now)
            if okN then nowSecVal = H.safeNum(nv, nil) end
        end
        if nowSecVal == nil and type(_G.time) == "function" then
            local okT, tv = pcall(_G.time)
            if okT then nowSecVal = H.safeNum(tv, nil) end
        end
        nowSecVal = nowSecVal or 0
        local hourBucket = tostring(floor(nowSecVal / 3600))
        local salvageVal = false
        if type(ns.IsArcaneSalvagerActive) == "function" then
            local okS, sv = pcall(ns.IsArcaneSalvagerActive)
            if okS and not H.isSecret(sv) and sv == true then salvageVal = true end
        end
        local salvageFlag = tostring(salvageVal)
        local function buildRenderSig()
            return table.concat({
                tostring(econKey),
                tostring(priceRev),
                tostring(storeVer),
                tostring(ahVer),
                tostring(accVer),
                tostring(gold),
                wlSig,
                tostring(state.rangeKey),
                tostring(state.pinnedKey),
                hourBucket,
                salvageFlag,
                H.getPricingSigSuffix(econKey),
            }, "|")
        end
        local renderSig = buildRenderSig()
        if not force and nowOverride == nil and state.snap ~= nil
            and state.lastRenderSig == renderSig
            and (state.lastCurrencyRev == nil or state.lastCurrencyRev == currencyRev) then
            local freshStr = tostring(freshness or "Live")
            if state.lastFreshnessText ~= freshStr then
                state.lastFreshnessText = freshStr
                if state.snap and state.snap.timing then state.snap.timing.freshnessText = freshStr end
                ctx.metaPill:SetVariant("neutral", econKey .. " | " .. freshStr)
                Render.layoutBanner(ctx, state.width, 32)
            end
            if state.snap.filterKey ~= state.filterKey and type(state.snap.allStocks) == "table" then
                state.snap.filterKey = state.filterKey
                if Model and type(Model.FilterStocks) == "function" then
                    state.snap.stocks = Model.FilterStocks(state.snap.allStocks, state.filterKey)
                end
                if refreshOpts and refreshOpts.animateRail == true then
                    Render.animateRailTransition(ctx, state.railOffset)
                else
                    Render.renderRail(ctx)
                end
            end
            Render.renderRailFooter(ctx)
            if state.autoRotate and H.isViewVisible(self) then
                armAutoTimer(false)
                armRailTimer(false)
            end
            return
        end

        local playerNm = nil
        if type(opts.getPlayerName) == "function" then
            local okPN, pn = pcall(opts.getPlayerName)
            if okPN and not H.isSecret(pn) then playerNm = pn end
        end
        ctx.greetingFs:SetText(H.getGreeting(playerNm))
        ctx.metaPill:SetVariant("neutral", econKey .. " | " .. tostring(freshness))
        Render.layoutBanner(ctx, state.width, 32)

        local snap
        if Model and type(Model.BuildSnapshot) == "function" then
            local ok, res = pcall(Model.BuildSnapshot, econKey, state.rangeKey, state.filterKey,
                state.selectedKey, nowOverride, {
                    priceBank = (type(opts.getPriceBank) == "function") and opts.getPriceBank() or nil,
                    pinnedKey = state.pinnedKey,
                    freshnessText = freshness,
                })
            if ok and type(res) == "table" then snap = res end
        end
        state.snap = snap or H.emptySnapshot(econKey, state.rangeKey, state.filterKey, freshness)
        local sel = H.findStock(state.snap, state.selectedKey)
        state.selectedStock = sel
        state.selectedKey = sel and sel.key or nil
        state.pinnedKey = state.snap.pinnedKey

        local function isPlaceholderName(nm)
            if H.isSecret(nm) or type(nm) ~= "string" or nm == "" then return true end
            return nm:match("^Item #%d+$") ~= nil
        end
        local function isPlaceholderIcon(ic)
            if H.isSecret(ic) or ic == nil then return true end
            if ic == 134400 or (ns.QUESTION_ICON ~= nil and ic == ns.QUESTION_ICON) then return true end
            if type(ic) == "string" then
                if ic == "" then return true end
                if ic:lower():find("inv_misc_questionmark", 1, true) then return true end
            end
            return false
        end
        local pendingIds = nil
        for _, st in ipairs(state.snap.allStocks or {}) do
            local stId = H.safeNum(st.itemID, 0) or 0
            if stId > 0 then
                if isPlaceholderName(st.name) or isPlaceholderIcon(st.icon) then
                    pendingIds = pendingIds or {}
                    pendingIds[stId] = true
                end
            end
            local drId = H.safeNum(st.topDriverID, 0) or 0
            if drId > 0 and isPlaceholderName(st.topDriverName) then
                pendingIds = pendingIds or {}
                pendingIds[drId] = true
            end
            for _, rg in ipairs(st.reagentBreakdown or {}) do
                local rgId = H.safeNum(rg.itemID, 0) or 0
                if rgId > 0 and isPlaceholderName(rg.name) then
                    pendingIds = pendingIds or {}
                    pendingIds[rgId] = true
                end
            end
        end
        local sumRef = state.snap.summary
        if type(sumRef) == "table" then
            local bs = sumRef.bestSingleSale
            if type(bs) == "table" then
                local bsId = H.safeNum(bs.itemID, 0) or 0
                if bsId > 0 and (isPlaceholderName(bs.name) or isPlaceholderIcon(bs.icon)) then
                    pendingIds = pendingIds or {}
                    pendingIds[bsId] = true
                end
            end
            local bi = sumRef.bestItem
            if type(bi) == "table" then
                local biId = H.safeNum(bi.itemID, 0) or 0
                if biId > 0 and (isPlaceholderName(bi.name) or isPlaceholderIcon(bi.icon)) then
                    pendingIds = pendingIds or {}
                    pendingIds[biId] = true
                end
            end
        end
        state.pendingItemIDs = pendingIds

        state.dirty = false
        state.lastPriceRev = priceRev
        state.lastCurrencyRev = currencyRev
        state.lastFreshnessText = tostring(freshness or "Live")
        state.lastRenderSig = (nowOverride == nil) and buildRenderSig() or nil

        Render.renderStage(ctx)
        Render.renderTickerStrip(ctx)
        Render.renderNews(ctx)
        Render.renderSpotlight(ctx)
        Render.renderActive(ctx)
        Render.renderTiming(ctx)
        if refreshOpts and refreshOpts.animateRail == true then
            Render.animateRailTransition(ctx, state.railOffset)
            Render.renderRailFooter(ctx)
        else
            Render.renderRail(ctx)
        end

        if state.autoRotate and H.isViewVisible(self) then
            armAutoTimer(false)
            armRailTimer(false)
        end
    end

    function view:GetState()
        return state
    end

    function view:SetMode(mode, silent)
        local m = (mode == "classic" or mode == "brief") and mode or "bloomberg"
        state.mode = m
        if ctx.modeSeg and ctx.modeSeg.SetActive then
            ctx.modeSeg:SetActive(m, silent ~= false)
        end
    end

    function view:SetRange(rangeKey, silent)
        if not C.RANGE_DAYS[rangeKey] then return end
        if type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB.dashboardBriefRange ~= rangeKey then
            _G.MerchantMasterDB.dashboardBriefRange = rangeKey
        end
        if state.rangeKey == rangeKey then
            if ctx.rangeSeg and ctx.rangeSeg.SetActive then
                local curActive = (type(ctx.rangeSeg.GetActive) == "function" and ctx.rangeSeg:GetActive()) or ctx.rangeSeg.activeKey
                if curActive ~= rangeKey then
                    ctx.rangeSeg:SetActive(rangeKey, true)
                end
            end
            return
        end
        state.rangeKey = rangeKey
        state.lastRenderSig = nil
        if ctx.rangeSeg and ctx.rangeSeg.SetActive then
            ctx.rangeSeg:SetActive(rangeKey, silent == true)
        elseif not silent then
            self:Refresh(false)
        end
    end

    function view:SelectStock(key, pinToStage)
        if not key then return end
        state.selectedKey = key
        if pinToStage == true then
            state.pinnedKey = key
            state.slideIndex = 1
            self:Refresh(false)
            return
        end
        if state.snap then
            state.selectedStock = H.findStock(state.snap, key)
            state.snap.selectedKey = state.selectedStock and state.selectedStock.key or state.selectedKey
            state.snap.selectedStock = state.selectedStock
            local Model = ns.DashboardBloombergModel
            if state.selectedStock and not state.selectedStock._dualPopulated
                and Model and type(Model.PopulateSpotlightDualSeries) == "function" then
                Model.PopulateSpotlightDualSeries(state.selectedStock, state.snap.econKey, state.snap.now, state.snap._memo)
            end
            Render.renderSpotlight(ctx)
            Render.renderActive(ctx)
            Render.renderTiming(ctx)
            Render.renderRail(ctx)
        else
            self:Refresh(false)
        end
    end

    function view:NextSlide(manual)
        local slides = (state.snap and state.snap.slides) or {}
        local count = max(1, #slides)
        state.slideIndex = (state.slideIndex % count) + 1
        Render.renderStage(ctx)
        if manual and state.autoRotate then armAutoTimer(true) end
        return state.slideIndex
    end

    function view:PrevSlide(manual)
        local slides = (state.snap and state.snap.slides) or {}
        local count = max(1, #slides)
        state.slideIndex = ((state.slideIndex - 2) % count) + 1
        Render.renderStage(ctx)
        if manual and state.autoRotate then armAutoTimer(true) end
        return state.slideIndex
    end

    function view:ToggleAutoRotate()
        state.autoRotate = not state.autoRotate
        if state.autoRotate then
            armAutoTimer(true)
            armRailTimer(true)
        else
            cancelAutoTimer()
            cancelRailTimer()
        end
        Render.renderStage(ctx)
        Render.paintNewsStatusPill(ctx)
        return state.autoRotate
    end

    function view:NextRailPage(animate)
        local list = (state.snap and state.snap.stocks) or {}
        local vis = H.clamp(state.visibleRailTiles or C.RAIL_VISIBLE_TILES, 1, C.MAX_RAIL_TILES)
        local maxOff = max(0, #list - vis)
        if maxOff <= 0 then return false end
        local curOff = H.clamp(state.railOffset or 0, 0, maxOff)
        local nextOff = (curOff >= maxOff) and 0 or min(curOff + vis, maxOff)
        if animate == false then
            state.railOffset = nextOff
            Render.renderRail(ctx)
        else
            Render.animateRailTransition(ctx, nextOff)
        end
        return true, nextOff
    end

    function view:OnRailAutoTick()
        if not H.isViewVisible(self) then return false end
        Render.renderRailFooter(ctx)
        if not state.autoRotate or H.isRailHovered(ctx) then return false end
        local list = (state.snap and state.snap.stocks) or {}
        local vis = H.clamp(state.visibleRailTiles or C.RAIL_VISIBLE_TILES, 1, C.MAX_RAIL_TILES)
        if #list <= vis then return false end
        local ok = self:NextRailPage(true)
        return ok == true
    end

    function view:SetChartStyle(style)
        local st = (style == "candles") and "candles" or "line"
        state.chartStyle = st
        if type(_G.MerchantMasterDB) == "table" then
            _G.MerchantMasterDB.dashboardChartStyle = st
        end
        if state.snap then
            Render.renderStage(ctx)
            Render.renderSpotlight(ctx)
        end
        return st
    end

    function view:ToggleChartStyle()
        return self:SetChartStyle((state.chartStyle == "line") and "candles" or "line")
    end

    function view:OnAutoTick()
        if not state.autoRotate or state.stageHovered or state.pinnedKey ~= nil then return false end
        if not H.isViewVisible(self) then return false end
        if not (state.snap and type(state.snap.slides) == "table" and #state.snap.slides > 1) then
            return false
        end
        self:NextSlide(false)
        return true
    end

    function view:OnItemInfoLoaded(items)
        if type(items) ~= "table" or next(items) == nil then return false end
        if type(state.pendingItemIDs) ~= "table" or next(state.pendingItemIDs) == nil then return false end
        local matched = false
        for id in pairs(items) do
            if state.pendingItemIDs[id] then
                matched = true
                break
            end
        end
        if not matched or type(state.snap) ~= "table" then return false end

        local function isPlaceholderName(nm)
            if H.isSecret(nm) or type(nm) ~= "string" or nm == "" then return true end
            return nm:match("^Item #%d+$") ~= nil
        end
        local function isPlaceholderIcon(ic)
            if H.isSecret(ic) or ic == nil then return true end
            if ic == 134400 or (ns.QUESTION_ICON ~= nil and ic == ns.QUESTION_ICON) then return true end
            if type(ic) == "string" then
                if ic == "" then return true end
                if ic:lower():find("inv_misc_questionmark", 1, true) then return true end
            end
            return false
        end

        local Model = ns.DashboardBloombergModel
        local resolveNameFn = Model and Model.ResolveItemName
        local resolveIconFn = Model and Model.ResolveItemIcon
        local shortNameFn = Model and Model.MakeShortName
        local changed = false
        local nextPending = nil

        for _, st in ipairs(state.snap.allStocks or {}) do
            local stId = H.safeNum(st.itemID, 0) or 0
            if stId > 0 then
                local isPlaceholderNm = isPlaceholderName(st.name)
                local isPlaceholderIc = isPlaceholderIcon(st.icon)
                if items[stId] then
                    if isPlaceholderNm and type(resolveNameFn) == "function" then
                        local okN, nm = pcall(resolveNameFn, stId, nil)
                        if okN and not H.isSecret(nm) and type(nm) == "string" and nm ~= "" and nm ~= st.name then
                            st.name = nm
                            if type(shortNameFn) == "function" then
                                st.shortName = shortNameFn(nm)
                            end
                            changed = true
                            isPlaceholderNm = isPlaceholderName(nm)
                        end
                    end
                    if isPlaceholderIc and type(resolveIconFn) == "function" then
                        local okI, ic = pcall(resolveIconFn, stId)
                        if okI and not H.isSecret(ic) and ic ~= nil and ic ~= st.icon then
                            st.icon = ic
                            changed = true
                            isPlaceholderIc = isPlaceholderIcon(ic)
                        end
                    end
                end
                if isPlaceholderNm or isPlaceholderIc then
                    nextPending = nextPending or {}
                    nextPending[stId] = true
                end
            end
            local drId = H.safeNum(st.topDriverID, 0) or 0
            if drId > 0 then
                local drPlaceholder = isPlaceholderName(st.topDriverName)
                if drPlaceholder and items[drId] and type(resolveNameFn) == "function" then
                    local okD, dnm = pcall(resolveNameFn, drId, nil)
                    if okD and not H.isSecret(dnm) and type(dnm) == "string" and dnm ~= "" and dnm ~= st.topDriverName then
                        st.topDriverName = dnm
                        changed = true
                        drPlaceholder = isPlaceholderName(dnm)
                    end
                end
                if drPlaceholder then
                    nextPending = nextPending or {}
                    nextPending[drId] = true
                end
            end
            for _, rg in ipairs(st.reagentBreakdown or {}) do
                local rgId = H.safeNum(rg.itemID, 0) or 0
                if rgId > 0 then
                    local rgPlaceholder = isPlaceholderName(rg.name)
                    if rgPlaceholder and items[rgId] and type(resolveNameFn) == "function" then
                        local okR, rnm = pcall(resolveNameFn, rgId, nil)
                        if okR and not H.isSecret(rnm) and type(rnm) == "string" and rnm ~= "" and rnm ~= rg.name then
                            rg.name = rnm
                            changed = true
                            rgPlaceholder = isPlaceholderName(rnm)
                        end
                    end
                    if rgPlaceholder then
                        nextPending = nextPending or {}
                        nextPending[rgId] = true
                    end
                end
            end
        end

        local sumRef = state.snap.summary
        if type(sumRef) == "table" then
            for _, entry in ipairs({ sumRef.bestSingleSale, sumRef.bestItem }) do
                if type(entry) == "table" then
                    local eid = H.safeNum(entry.itemID, 0) or 0
                    if eid > 0 then
                        local eNmPh = isPlaceholderName(entry.name)
                        local eIcPh = isPlaceholderIcon(entry.icon)
                        if items[eid] then
                            if eNmPh and type(resolveNameFn) == "function" then
                                local okE, enm = pcall(resolveNameFn, eid, nil)
                                if okE and not H.isSecret(enm) and type(enm) == "string" and enm ~= "" and enm ~= entry.name then
                                    entry.name = enm
                                    changed = true
                                    eNmPh = isPlaceholderName(enm)
                                end
                            end
                            if eIcPh and type(resolveIconFn) == "function" then
                                local okI, eic = pcall(resolveIconFn, eid)
                                if okI and not H.isSecret(eic) and eic ~= nil and eic ~= entry.icon then
                                    entry.icon = eic
                                    changed = true
                                    eIcPh = isPlaceholderIcon(eic)
                                end
                            end
                        end
                        if eNmPh or eIcPh then
                            nextPending = nextPending or {}
                            nextPending[eid] = true
                        end
                    end
                end
            end
        end

        state.pendingItemIDs = nextPending
        if not changed then return false end

        local byKey = type(state.snap.stocksByKey) == "table" and state.snap.stocksByKey or nil
        if byKey then
            for _, sl in ipairs(state.snap.slides or {}) do
                local sk = sl and sl.stockKey
                local st = sk and byKey[sk] or nil
                if st and type(st.name) == "string" and st.name ~= "" then
                    sl.title = st.name
                end
            end
            local tm = state.snap.kpis and state.snap.kpis.topMover
            if type(tm) == "table" and tm.key and byKey[tm.key] then
                local st = byKey[tm.key]
                tm.name = st.name
                tm.shortName = st.shortName
            end
        end

        if Model and type(Model.BuildHeadlines) == "function" then
            local tmg = state.snap.timing or {}
            local okH, hl = pcall(Model.BuildHeadlines,
                state.snap.allStocks or {},
                state.snap.summary,
                state.snap.rangeKey,
                tmg.watchlistCount or 0,
                tmg.trackedCraftsCount or 0,
                tmg.snapshotActive == true,
                state.snap.econKey)
            if okH and type(hl) == "table" then
                state.snap.headlines = hl
            end
        end

        if H.isViewVisible(self) then
            Render.renderStage(ctx)
            Render.renderTickerStrip(ctx)
            Render.renderNews(ctx)
            Render.renderSpotlight(ctx)
            Render.renderActive(ctx)
            Render.renderTiming(ctx)
            Render.renderRail(ctx)
        else
            state.dirty = true
            state.lastRenderSig = nil
        end
        return true
    end

    function view:_OnCurrencyChanged()
        state.lastRenderSig = nil
        if H.isViewVisible(self) then
            state.dirty = false
            self:Refresh(false, state.lastNowOverride)
        else
            state.dirty = true
        end
    end

    function view:_OnWatchlistChanged()
        state.lastRenderSig = nil
        if H.isViewVisible(self) then
            state.dirty = false
            self:Refresh(false)
        else
            state.dirty = true
        end
    end

    function view:Invalidate(clearModelCache)
        state.lastRenderSig = nil
        if clearModelCache == true and ns.DashboardBloombergModel and type(ns.DashboardBloombergModel.InvalidateCache) == "function" then
            ns.DashboardBloombergModel.InvalidateCache()
        end
    end

    local function getCurrentPriceRev()
        local curRev = nil
        if type(ns.GetPriceDataRevision) == "function" then
            local okP, pr = pcall(ns.GetPriceDataRevision)
            if okP then curRev = H.safeNum(pr, nil) end
        end
        return curRev or H.safeNum(ns.priceCacheEpoch, 0) or 0
    end

    local function getCurrentCurrencyRev()
        if ns.Theme and type(ns.Theme.GetCurrencyRevision) == "function" then
            local okC, cr = pcall(ns.Theme.GetCurrencyRevision)
            if okC then return H.safeNum(cr, 0) or 0 end
        end
        return 0
    end

    view:HookScript("OnShow", function()
        state._inOnShow = true
    end)

    local T = ns.Theme
    if T and type(T.RegisterWidget) == "function" then
        T.RegisterWidget(view, function()
            if state._inOnShow or not H.isViewVisible(view) then
                state.themeDirty = true
                if not state._inOnShow and state.snap == nil then
                    state.dirty = true
                    state.lastRenderSig = nil
                end
                return
            end
            view:ApplyTheme(false)
        end)
    end

    view:HookScript("OnShow", function()
        state._inOnShow = false
        syncSavedRange()
        if not H.isViewVisible(view) then
            state.dirty = true
            cancelAutoTimer()
            cancelRailTimer()
            return
        end
        local curRev = getCurrentPriceRev()
        local curCurRev = getCurrentCurrencyRev()
        local needsRefresh = state.dirty or state.lastRenderSig == nil
            or (state.lastPriceRev ~= nil and state.lastPriceRev ~= curRev)
            or (not state.themeDirty and state.lastCurrencyRev ~= nil and state.lastCurrencyRev ~= curCurRev)
        if state.themeDirty then
            view:ApplyTheme(needsRefresh)
        end
        if not needsRefresh and state.lastCurrencyRev ~= nil and state.lastCurrencyRev ~= curCurRev then
            needsRefresh = true
        end
        if needsRefresh then
            state.lastRenderSig = nil
            state.dirty = false
            view:Refresh(false, state.lastNowOverride)
        end
        if state.autoRotate and H.isViewVisible(view) then
            armAutoTimer(false)
            armRailTimer(false)
        end
    end)
    view:HookScript("OnHide", function()
        cancelAutoTimer()
        cancelRailTimer()
        H.cancelRailAnim(ctx)
        state.stageHovered = false
        state.railHovered = false
        state.stageCrosshairActive = false
        if ctx.stage and ctx.stage.crosshair then ctx.stage.crosshair:Hide() end
        if ctx.stage and ctx.stage.kpiCells and ctx.stage.kpiCells[3] then
            local c3 = ctx.stage.kpiCells[3]
            if c3._hlEase then c3._hlEase:Stop() end
            if c3.hl then c3.hl:Hide() end
        end
        if ctx.news and ctx.news.rows then
            for _, r in ipairs(ctx.news.rows) do
                if r._hlEase then r._hlEase:Stop() end
                if r.hl then r.hl:Hide() end
            end
        end
        if ctx.active and ctx.active.rows then
            for _, r in ipairs(ctx.active.rows) do
                if r._hlEase then r._hlEase:Stop() end
                if r.hl then r.hl:Hide() end
            end
        end
        if ctx.rail and ctx.rail.tiles then
            for _, tile in ipairs(ctx.rail.tiles) do
                if tile._hlEase then tile._hlEase:Stop() end
                if tile.hl then tile.hl:Hide() end
            end
        end
    end)

    if T and type(T.OnCurrencyChanged) == "function" and registeredCurrencyReg ~= T.OnCurrencyChanged then
        registeredCurrencyReg = T.OnCurrencyChanged
        T.OnCurrencyChanged(onBloombergCurrencyChanged)
    end

    if ns.Watchlist and type(ns.Watchlist.RegisterListener) == "function" and registeredWatchlistReg ~= ns.Watchlist.RegisterListener then
        registeredWatchlistReg = ns.Watchlist.RegisterListener
        ns.Watchlist.RegisterListener(onBloombergWatchlistChanged)
    end

    UI._instances[view] = true
    view:Layout(state.width, state.height)
    view:ApplyTheme()
    return view
end

UI._H = H
UI._Render = Render
