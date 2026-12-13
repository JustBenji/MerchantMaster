-- MerchantMaster UI_StockPortfolio.lua
-- Baron-styled Stock Portfolio tracker with two-column DEGIRO split layout:
-- Left: Compact Hero Summary, Morning Brief Total Wealth-grade glowing performance chart,
--       and Secondary Insight Card (Portfolio Allocation & Movers / Selected Stock Focus + Break-Even Gauge).
-- Right: Full-height Vertical Holdings Card-List with interactive draggable Baron scrollbar.
-- Plus zero-rescan cached Select Stocks modal and Edit GAK modal.
-- Pure ASCII, Lua 5.1 safe, zero idle OnUpdate, pre-allocated pools, all 6 skins supported.

local addonName, ns = ...
ns = ns or {}

local SP = ns.StockPortfolioUI or {}
ns.StockPortfolioUI = SP
SP._instances = setmetatable({}, { __mode = "k" })

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local log10 = math.log10 or function(x) return math.log(x) / math.log(10) end
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local strlower = string.lower
local pcall, ipairs, pairs = pcall, ipairs, pairs

local LINE_SOFT_TEX = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\apple\\line_soft.tga"
local CIRCLE_FILL_TEX = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\apple\\circle_fill.tga"
local CIRCLE_STROKE_TEX = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\apple\\circle_stroke.tga"

local C = {
    SPLIT_BREAKPOINT = 700,
    COL_GAP = 10,
    CARD_GAP = 8,
    HERO_H = 84,
    INSIGHT_H = 140,
    ROW_H = 54,
    ROW_GAP = 4,
    POOL_ROWS = 20,
    PICKER_ROWS = 10,
    PICKER_ROW_H = 34,
    MAX_CURVE_PTS = 90,
    MAX_CURVE_SEGS = 220,
    MAX_AREA_STRIPS = 240,
    MAX_BARS = 90,
    MAX_HITS = 90,
    MAX_X_LABELS = 6,
    MAX_GRID_TICKS = 4,
    FOCUS_MAX_SEGS = 220,
    FOCUS_MAX_STRIPS = 160,
    FOCUS_MAX_HITS = 90,
    QUALITY_DARK = {
        [0] = { 0.62, 0.62, 0.62 },
        [1] = { 1.00, 1.00, 1.00 },
        [2] = { 0.12, 1.00, 0.00 },
        [3] = { 0.38, 0.72, 1.00 },
        [4] = { 0.82, 0.54, 1.00 },
        [5] = { 1.00, 0.50, 0.00 },
    },
    QUALITY_LIGHT = {
        [0] = { 0.38, 0.38, 0.40 },
        [1] = { 0.10, 0.12, 0.16 },
        [2] = { 0.06, 0.50, 0.12 },
        [3] = { 0.00, 0.36, 0.76 },
        [4] = { 0.50, 0.14, 0.76 },
        [5] = { 0.66, 0.28, 0.00 },
    },
    ALLOC_COLORS_DARK = {
        { 0.95, 0.78, 0.30, 0.94 },
        { 0.24, 0.86, 0.56, 0.94 },
        { 0.28, 0.74, 0.98, 0.94 },
        { 0.74, 0.46, 0.96, 0.94 },
        { 0.96, 0.56, 0.28, 0.94 },
        { 0.52, 0.58, 0.64, 0.78 },
    },
    ALLOC_COLORS_LIGHT = {
        { 0.72, 0.48, 0.06, 0.94 },
        { 0.08, 0.56, 0.30, 0.94 },
        { 0.08, 0.46, 0.84, 0.94 },
        { 0.54, 0.24, 0.78, 0.94 },
        { 0.80, 0.38, 0.08, 0.94 },
        { 0.44, 0.48, 0.54, 0.78 },
    },
    STATUS_TABS = {
        { key = "open",   label = "Open" },
        { key = "all",    label = "All" },
        { key = "closed", label = "Closed" },
    },
    SORT_OPTIONS = {
        { key = "value",  label = "Value" },
        { key = "profit", label = "Profit" },
        { key = "gak",    label = "Avg Cost" },
        { key = "name",   label = "Name" },
    },
    PICKER_TABS = {
        { key = "portfolio", label = "In Portfolio" },
        { key = "tracked",   label = "Tracked" },
        { key = "watchlist", label = "Watchlist" },
    },
    CHART_MODES = {
        { key = "return", label = "Return" },
        { key = "value",  label = "Portfolio Value" },
    },
    OVERVIEW_PERIODS = {
        { key = "24h", label = "24H" },
        { key = "all", label = "All time" },
    },
    VALUE_SCOPES = {
        { key = "total",  label = "Total" },
        { key = "stocks", label = "Stocks" },
    },
    FOCUS_TFS = {
        { key = "24h", label = "24H" },
        { key = "7d",  label = "7D" },
    },
}

local H = {}
local Builders = {}
local Render = {}

SP.LINE_SOFT_TEX = LINE_SOFT_TEX

---------------------------------------------------------------------------------------------------
-- Helpers: Palette, Theme Sig, Fonts, Currency, Secret Guards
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

function H.safeNum(v, fb)
    if H.isSecret(v) then return fb end
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return fb end
    return n
end

function H.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function H.shown(f)
    if not f or type(f.IsShown) ~= "function" then return false end
    local ok, s = pcall(f.IsShown, f)
    return ok and not H.isSecret(s) and s == true
end

function H.isShiftDown()
    if type(_G.IsShiftKeyDown) ~= "function" then return false end
    local ok, v = pcall(_G.IsShiftKeyDown)
    return ok and not H.isSecret(v) and v == true
end

function H.getPalette()
    local T = ns.Theme
    if T and type(T.GetActivePalette) == "function" then
        local p = T.GetActivePalette()
        if type(p) == "table" then return p end
    end
    return {
        mode = "dark",
        winBg = { 0.05, 0.15, 0.10, 1 },
        cardBg = { 0.05, 0.15, 0.10, 0.96 },
        cardAltBg = { 0.035, 0.11, 0.075, 0.96 },
        toolbarBg = { 0.16, 0.02, 0.05, 0.94 },
        inputBg = { 0.04, 0.10, 0.07, 0.98 },
        border = { 0.75, 0.56, 0.18, 0.35 },
        borderStrong = { 0.75, 0.56, 0.18, 0.65 },
        frameBorder = { 0.75, 0.56, 0.18, 1 },
        separator = { 0.75, 0.56, 0.18, 0.25 },
        text = { 0.96, 0.93, 0.86, 1 },
        textSecondary = { 0.83, 0.86, 0.84, 1 },
        textMuted = { 0.66, 0.72, 0.68, 1 },
        gold = { 0.97, 0.84, 0.49, 1 },
        titleCream = { 0.97, 0.91, 0.76, 1 },
        accentGreen = { 0.37, 0.98, 0.68, 1 },
        accentRed = { 1.00, 0.54, 0.60, 1 },
        accentBlue = { 0.30, 0.78, 0.97, 1 },
        accentOrange = { 0.97, 0.66, 0.24, 1 },
        glassHover = { 0.08, 0.25, 0.16, 0.55 },
    }
end

function H.isCustomSkin()
    local T = ns.Theme
    return (T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin()) and true or false
end

function H.skinKey()
    local T = ns.Theme
    return (T and type(T.GetSkin) == "function" and T.GetSkin()) or "goblin"
end

function H.themeSig()
    local T = ns.Theme
    local sk = H.skinKey()
    local mode = (T and type(T.GetMode) == "function" and T.GetMode()) or (H.getPalette().mode or "dark")
    return tostring(sk) .. ":" .. tostring(mode)
end

function H.goldInk(pal)
    if pal and pal.mode == "light" then
        return { 0.54, 0.35, 0.0, 1 }
    end
    return (pal and (pal.gold or pal.titleCream or pal.text)) or { 0.97, 0.84, 0.49, 1 }
end

function H.setTextColor(fs, col, aOverride)
    if not (fs and fs.SetTextColor and type(col) == "table") then return end
    fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, aOverride or col[4] or 1)
end

function H.applyFont(fs, size, weight)
    if not fs then return end
    local T = ns.Theme
    if T and type(T.ApplyFont) == "function" then
        T.ApplyFont(fs, size or 12, weight or "regular")
    elseif fs.SetFont then
        fs:SetFont(_G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size or 12, "")
    end
end

function H.makeFS(parent, size, weight, justifyH)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetJustifyH(justifyH or "LEFT")
    if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
    fs:SetWordWrap(false)
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    H.applyFont(fs, size or 12, weight or "regular")
    return fs
end

function H.qualityRGB(q, pal)
    if pal and pal.mode == "light" then
        if q == 1 or q == nil then return pal.text or { 0.10, 0.12, 0.16, 1 } end
        return C.QUALITY_LIGHT[q] or pal.text or { 0.10, 0.12, 0.16, 1 }
    end
    return C.QUALITY_DARK[q] or (pal and pal.text) or { 1, 1, 1, 1 }
end

function H.commaInt(n)
    local rounded = floor(abs(tonumber(n) or 0) + 0.5)
    local s = tostring(rounded)
    if #s <= 3 then return s end
    return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

function H.fmtMoneyEditable(copper)
    local n = H.safeNum(copper, nil)
    if n == nil then return "" end
    local a = floor(abs(n) + 0.5)
    if a == 0 then return "0g" end
    local g = floor(a / 10000)
    local s = floor((a % 10000) / 100)
    local c = a % 100
    if g > 0 then
        return format("%dg %02ds %02dc", g, s, c)
    elseif s > 0 then
        return format("%ds %02dc", s, c)
    end
    return format("%dc", c)
end

function H.activeCutRate(view, rowOrIns)
    local rCut = type(rowOrIns) == "table" and H.safeNum(rowOrIns.ahCutRate, nil) or nil
    if rCut and rCut > 0 and rCut < 0.99 then return rCut end
    local snapCut = (view and view._snapshot) and H.safeNum(view._snapshot.ahCutRate, nil) or nil
    if snapCut and snapCut > 0 and snapCut < 0.99 then return snapCut end
    local M = ns.StockPortfolioModel
    if M and type(M.GetAHCutRate) == "function" then
        local ok, c = pcall(M.GetAHCutRate, view and view._econ or nil)
        local nc = ok and H.safeNum(c, nil) or nil
        if nc and nc > 0 and nc < 0.99 then return nc end
    end
    return 0.05
end

function H.cutPctInt(cutRate)
    return floor((H.safeNum(cutRate, 0.05) or 0.05) * 100 + 0.5)
end

function H.fmtMoneyPlain(copper, signed)
    local n = H.safeNum(copper, nil)
    if n == nil then return "-" end
    local neg = n < 0
    local a = floor(abs(n) + 0.5)
    local g = floor(a / 10000)
    local s = floor((a % 10000) / 100)
    local c = a % 100
    local prefix = neg and "-" or ((signed and n > 0) and "+" or "")
    if g > 0 then
        return format("%s%sg %02ds %02dc", prefix, H.commaInt(g), s, c)
    elseif s > 0 then
        return format("%s%ds %02dc", prefix, s, c)
    end
    return format("%s%dc", prefix, c)
end

function H.fmtMoney(copper, signed, dir)
    local n = H.safeNum(copper, nil)
    if n == nil then return "-" end
    local T = ns.Theme
    if T and type(T.FormatCurrency) == "function" then
        local ok, s = pcall(T.FormatCurrency, n, { section = "overview_portfolio", signed = signed, marketDir = dir })
        if ok and not H.isSecret(s) and type(s) == "string" and s ~= "" then
            return s
        end
    end
    return H.fmtMoneyPlain(n, signed)
end

function H.fmtMoneyShort(copper, signed)
    local n = H.safeNum(copper, nil)
    if n == nil then return "-" end
    local neg = n < 0
    local a = floor(abs(n) + 0.5)
    local prefix = neg and "-" or ((signed and a > 0) and "+" or "")
    if a >= 1000000 then
        local g = floor((a + 5000) / 10000)
        return format("%s%sg", prefix, H.commaInt(g))
    elseif a >= 10000 then
        local totalS = floor((a + 50) / 100)
        local g = floor(totalS / 100)
        local s = totalS % 100
        if g >= 100 then
            return format("%s%sg", prefix, H.commaInt(g))
        end
        if s > 0 then
            return format("%s%dg %02ds", prefix, g, s)
        end
        return format("%s%dg", prefix, g)
    elseif a >= 1000 then
        local totalS = floor((a + 50) / 100)
        if totalS >= 100 then
            return format("%s1g", prefix)
        end
        return format("%s%ds", prefix, totalS)
    elseif a >= 100 then
        local s = floor(a / 100)
        local c = a % 100
        if c > 0 then
            return format("%s%ds %02dc", prefix, s, c)
        end
        return format("%s%ds", prefix, s)
    end
    return format("%s%dc", prefix, a)
end

-- Ceil-rounded compact format for Break-Even AH labels so displayed BE always nets >= GAK.
function H.fmtMoneyShortCeil(copper)
    local n = H.safeNum(copper, nil)
    if n == nil then return "-" end
    local a = ceil(max(0, n))
    if a >= 1000000 then
        local g = ceil(a / 10000)
        return format("%sg", H.commaInt(g))
    elseif a >= 1000 then
        local totalS = ceil(a / 100)
        local g = floor(totalS / 100)
        local s = totalS % 100
        if g >= 100 then
            return format("%sg", H.commaInt(g))
        elseif g > 0 then
            if s > 0 then
                return format("%dg %02ds", g, s)
            end
            return format("%dg", g)
        end
        return format("%ds", s)
    elseif a >= 100 then
        local s = floor(a / 100)
        local c = a % 100
        if c > 0 then
            return format("%ds %02dc", s, c)
        end
        return format("%ds", s)
    end
    return format("%dc", a)
end

function H.fmtPct(pct, signed, decimals)
    local n = H.safeNum(pct, nil)
    if n == nil then return "-" end
    local prefix = (signed and n > 0.005) and "+" or ""
    if decimals == 1 then
        return format("%s%.1f%%", prefix, n)
    end
    return format("%s%.2f%%", prefix, n)
end

function H.shortName(s, maxLen)
    local str = tostring(s or "")
    local cap = maxLen or 16
    if #str <= cap then return str end
    return str:sub(1, max(1, cap - 2)) .. ".."
end

function H.sortLabelFor(colKey, overviewPeriod)
    if colKey == "profit" then
        return (overviewPeriod == "all") and "All Profit" or "24H Profit"
    elseif colKey == "dayDelta" then
        return "24H Profit"
    elseif colKey == "totalPL" then
        return "All Profit"
    end
    for _, opt in ipairs(C.SORT_OPTIONS) do
        if opt.key == colKey then return opt.label end
    end
    return "Value"
end

function H.nextSortKey(colKey)
    local norm = (colKey == "dayDelta" or colKey == "totalPL") and "profit" or colKey
    for i, opt in ipairs(C.SORT_OPTIONS) do
        if opt.key == norm then
            local nxt = C.SORT_OPTIONS[(i % #C.SORT_OPTIONS) + 1]
            return nxt.key
        end
    end
    return "value"
end

function H.attachHoverPress(btn, hoverFrame, hoverAlpha, pressTarget)
    if not btn or btn._mmSpBound then return btn end
    btn._mmSpBound = true
    local alpha = tonumber(hoverAlpha) or 0.80
    if hoverFrame then
        if hoverFrame.SetAlpha then hoverFrame:SetAlpha(0) end
        if hoverFrame.Hide then hoverFrame:Hide() end
    end
    if ns._mmHostAnim and type(ns._mmHostAnim.AttachPressFeedback) == "function" then
        ns._mmHostAnim.AttachPressFeedback(btn, {
            target = pressTarget or btn.labelFs,
            hoverTex = hoverFrame,
            hoverAlpha = alpha,
            hoverDur = 0.08,
        })
        return btn
    end
    if hoverFrame then
        btn:HookScript("OnEnter", function() hoverFrame:SetAlpha(alpha); hoverFrame:Show() end)
        btn:HookScript("OnLeave", function() hoverFrame:SetAlpha(0); hoverFrame:Hide() end)
    end
    return btn
end

function H.makeBtn(parent, text, w, h, variant, onClick, opts)
    opts = opts or {}
    local T = ns.Theme
    local btn
    if T and type(T.CreatePlateButton) == "function" then
        btn = T.CreatePlateButton(parent, text, w, h, {
            variant = variant or "secondary",
            fontSize = opts.fontSize or 11,
            radius = opts.radius or 8,
            pill = opts.pill,
            border = opts.border ~= false,
            weight = opts.weight or "semibold",
        })
    else
        btn = _G.CreateFrame("Button", nil, parent)
        btn:SetSize(w or 80, h or 24)
        local fs = H.makeFS(btn, opts.fontSize or 11, opts.weight or "semibold", "CENTER")
        fs:SetPoint("CENTER", 0, 0)
        fs:SetText(text or "")
        if btn.SetFontString then btn:SetFontString(fs) end
        btn.fs = fs
    end
    if onClick and btn.SetScript then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

function H.makeRoundedHover(parent, radiusKey)
    local hov = _G.CreateFrame("Frame", nil, parent)
    hov:SetAllPoints(parent)
    if hov.EnableMouse then hov:EnableMouse(false) end
    local T = ns.Theme
    if T and type(T.NineApple) == "function" then
        hov.surface = T.NineApple(hov, radiusKey or "glass_r8", H.getPalette().glassHover or { 1, 1, 1, 0.08 }, false, {
            cornerSize = 6,
            noSpecular = true,
            layer = "BACKGROUND",
            sub = 1,
        })
    else
        hov.tex = hov:CreateTexture(nil, "BACKGROUND", nil, 1)
        hov.tex:SetAllPoints(hov)
        hov.tex:SetColorTexture(1, 1, 1, 0.08)
    end
    hov:Hide()
    return hov
end

function H.paintRoundedHover(hov, pal)
    if not hov then return end
    local hc = pal.glassHover or { 1, 1, 1, 0.08 }
    if hov.surface and hov.surface.UpdateTheme then
        hov.surface:UpdateTheme(hc, false)
    elseif hov.tex and hov.tex.SetColorTexture then
        hov.tex:SetColorTexture(hc[1], hc[2], hc[3], hc[4] or 0.08)
    end
end

function H.makeBaronCard(parent, radiusKey, fillKey, borderKey)
    local card = _G.CreateFrame("Frame", nil, parent)
    local T = ns.Theme
    if T and type(T.NineApple) == "function" then
        card._bgSurf = T.NineApple(card, radiusKey or "glass_r10", fillKey or "cardBg", borderKey or "border", { noSpecular = true })
    end
    local skinTile = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    skinTile:SetAllPoints(card)
    skinTile:Hide()
    card._skinTile = skinTile

    card._skinEdges = {}
    for i = 1, 4 do
        local e = card:CreateTexture(nil, "BORDER", nil, 2)
        e:SetSize(1, 1)
        e:Hide()
        card._skinEdges[i] = e
    end
    card._skinEdges[1]:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    card._skinEdges[1]:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
    card._skinEdges[1]:SetHeight(1)
    card._skinEdges[2]:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
    card._skinEdges[2]:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1)
    card._skinEdges[2]:SetHeight(1)
    card._skinEdges[3]:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    card._skinEdges[3]:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
    card._skinEdges[3]:SetWidth(1)
    card._skinEdges[4]:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
    card._skinEdges[4]:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1)
    card._skinEdges[4]:SetWidth(1)
    return card
end

function H.paintBaronCard(card, pal, opts)
    if not card then return end
    opts = opts or {}
    local T = ns.Theme
    local isCustom = H.isCustomSkin()
    local sk = H.skinKey()
    local fb = pal.frameBorder or H.goldInk(pal)
    if card._bgSurf then
        if isCustom then
            if card._bgSurf.SetAlpha then card._bgSurf:SetAlpha(0) end
        else
            if card._bgSurf.SetAlpha then card._bgSurf:SetAlpha(1) end
            card._bgSurf:UpdateTheme(opts.stdFillCol, opts.stdBorderCol)
        end
    end
    local surfTex = isCustom and T and T.GetSkinAsset and (T.GetSkinAsset(sk, "surface") or T.GetSkinAsset(sk, "kpi_bg")) or nil
    if card._skinTile then
        if isCustom and surfTex then
            card._skinTile:SetTexture(surfTex, "CLAMP", "CLAMP")
            card._skinTile:SetVertexColor(1, 1, 1, opts.skinAlpha or 0.90)
            card._skinTile:Show()
        else
            card._skinTile:Hide()
        end
    end
    for _, e in ipairs(card._skinEdges or {}) do
        if isCustom and fb then
            e:SetColorTexture(fb[1], fb[2], fb[3], opts.edgeAlpha or 0.68)
            e:Show()
        else
            e:Hide()
        end
    end
end

function H.makeFourEdges(parent, layer, sub, thickness)
    local t = thickness or 1
    local edges = {}
    for i = 1, 4 do
        local e = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 2)
        e:SetSize(t, t)
        e:Hide()
        edges[i] = e
    end
    edges[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    edges[1]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    edges[1]:SetHeight(t)
    edges[2]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    edges[2]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    edges[2]:SetHeight(t)
    edges[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    edges[3]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    edges[3]:SetWidth(t)
    edges[4]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    edges[4]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    edges[4]:SetWidth(t)
    return edges
end

function H.paintFourEdges(edges, col, alpha, shown)
    if not edges then return end
    for i = 1, 4 do
        local e = edges[i]
        if e then
            if shown and col then
                e:SetColorTexture(col[1] or 1, col[2] or 1, col[3] or 1, alpha or col[4] or 1)
                e:Show()
            else
                e:Hide()
            end
        end
    end
end

function H.bindEscapeClose(modal)
    if not modal or type(modal.SetScript) ~= "function" then return end
    modal._pendingKeyDisable = false
    modal._escConsumed = false
    local function inCombat()
        return _G.InCombatLockdown and _G.InCombatLockdown() == true
    end
    local function regEv(ev)
        if modal.RegisterEvent then pcall(modal.RegisterEvent, modal, ev) end
    end
    local function unregEv(ev)
        if modal.UnregisterEvent then pcall(modal.UnregisterEvent, modal, ev) end
    end
    local function setKeyCapture(on, resetPropagate)
        if inCombat() then return false end
        if modal.EnableKeyboard then pcall(modal.EnableKeyboard, modal, on) end
        if resetPropagate ~= false and modal.SetPropagateKeyboardInput then
            pcall(modal.SetPropagateKeyboardInput, modal, true)
        end
        return true
    end
    modal:SetScript("OnShow", function()
        modal._pendingKeyDisable = false
        modal._escConsumed = false
        regEv("PLAYER_REGEN_DISABLED")
        if not setKeyCapture(true, true) then
            regEv("PLAYER_REGEN_ENABLED")
        else
            unregEv("PLAYER_REGEN_ENABLED")
        end
    end)
    modal:SetScript("OnHide", function()
        unregEv("PLAYER_REGEN_DISABLED")
        local escConsumed = (modal._escConsumed == true)
        modal._escConsumed = false
        if inCombat() then
            modal._pendingKeyDisable = true
            regEv("PLAYER_REGEN_ENABLED")
        else
            modal._pendingKeyDisable = false
            setKeyCapture(false, not escConsumed)
            unregEv("PLAYER_REGEN_ENABLED")
        end
        if modal.input and modal.input.ClearFocus then pcall(modal.input.ClearFocus, modal.input) end
        if modal.searchBox and modal.searchBox.ClearFocus then pcall(modal.searchBox.ClearFocus, modal.searchBox) end
        if modal.scrollbar and modal.scrollbar.StopDrag then modal.scrollbar:StopDrag() end
        modal._itemID = nil
        modal._row = nil
    end)
    modal:SetScript("OnEvent", function(self, ev)
        if ev == "PLAYER_REGEN_DISABLED" then
            setKeyCapture(false, true)
            regEv("PLAYER_REGEN_ENABLED")
        elseif ev == "PLAYER_REGEN_ENABLED" then
            if inCombat() then return end
            if self._pendingKeyDisable or not H.shown(self) then
                self._pendingKeyDisable = false
                setKeyCapture(false, true)
            else
                setKeyCapture(true, true)
            end
            unregEv("PLAYER_REGEN_ENABLED")
        end
    end)
    modal:SetScript("OnKeyDown", function(self, key)
        if H.isSecret(key) then
            if not inCombat() and self.SetPropagateKeyboardInput then
                pcall(self.SetPropagateKeyboardInput, self, true)
            end
            return
        end
        if key == "ESCAPE" then
            self._escConsumed = true
            if not inCombat() and self.SetPropagateKeyboardInput then
                pcall(self.SetPropagateKeyboardInput, self, false)
            end
            self:Hide()
            self._escConsumed = false
        elseif not inCombat() and self.SetPropagateKeyboardInput then
            self._escConsumed = false
            pcall(self.SetPropagateKeyboardInput, self, true)
        end
    end)
end

function H.openItemTooltip(widget, itemID, title, lines)
    local gt = _G.GameTooltip
    if not (gt and widget and type(gt.SetOwner) == "function") then return end
    gt:SetOwner(widget, "ANCHOR_RIGHT")
    if itemID and itemID > 0 and type(gt.SetItemByID) == "function" then
        pcall(gt.SetItemByID, gt, itemID)
        if title and title ~= "" then
            gt:AddLine(" ")
            gt:AddLine(title, 1, 0.82, 0.2)
        end
    else
        gt:AddLine(tostring(title or "Item"), 1, 0.82, 0.2)
    end
    for _, ln in ipairs(lines or {}) do
        gt:AddLine(tostring(ln), 0.90, 0.92, 0.96, true)
    end
    local T = ns.Theme
    if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
    gt:Show()
end

function H.hideTooltip()
    if type(_G.GameTooltip_Hide) == "function" then
        _G.GameTooltip_Hide()
    elseif _G.GameTooltip and type(_G.GameTooltip.Hide) == "function" then
        _G.GameTooltip:Hide()
    end
end

function H.hookTooltip(btn, onEnterFn)
    if not btn then return end
    local hook = btn.HookScript or btn.SetScript
    if type(hook) ~= "function" then return end
    if onEnterFn then hook(btn, "OnEnter", onEnterFn) end
    hook(btn, "OnLeave", H.hideTooltip)
    hook(btn, "OnHide", H.hideTooltip)
end

---------------------------------------------------------------------------------------------------
-- Morning Brief Total Wealth-Grade Smooth Curve, Gradient & Nice-Tick Primitives
---------------------------------------------------------------------------------------------------
function H.applySmoothLine(line, thickness, r, g, b, a)
    if not line then return end
    if line.SetThickness then line:SetThickness(thickness or 2.5) end
    if line.SetTexture and line.SetVertexColor then
        line:SetTexture(LINE_SOFT_TEX)
        line:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
    elseif line.SetColorTexture then
        line:SetColorTexture(r or 1, g or 1, b or 1, a or 1)
    end
end

function H.computeNiceTicks(lo, hi, maxTicks, isMoney)
    maxTicks = H.clamp(floor(tonumber(maxTicks) or 4), 3, 4)
    lo = H.safeNum(lo, 0) or 0
    hi = H.safeNum(hi, 0) or 0
    if lo > hi then lo, hi = hi, lo end
    local maxAbs = max(abs(lo), abs(hi))
    if abs(hi - lo) <= 1e-6 then
        local pad = isMoney and max(10000, maxAbs * 0.12) or max(2, maxAbs * 0.15)
        lo = isMoney and max(0, lo - pad) or (lo - pad)
        hi = hi + pad
        maxAbs = max(abs(lo), abs(hi))
    end
    local targetIntervals = max(2, maxTicks - 1)
    local rawStep = max(1e-6, hi - lo) / targetIntervals
    local minUnit = isMoney and (maxAbs >= 10000 and 10000 or (maxAbs >= 100 and 100 or 1)) or 0.5
    if rawStep < minUnit then rawStep = minUnit end
    local mag = 10 ^ floor(log10(rawStep))
    local norm = rawStep / mag
    local mult
    if norm <= 1.0 then mult = 1
    elseif norm <= 2.0 then mult = 2
    elseif norm <= 2.5 then mult = 2.5
    elseif norm <= 5.0 then mult = 5
    else mult = 10 end
    local step = max(minUnit, mult * mag)
    local niceLo, niceHi
    for _ = 1, 6 do
        if isMoney then
            niceLo = max(0, floor(lo / step) * step)
            if lo >= 0 and lo < step * 1.15 then niceLo = 0 end
            niceHi = ceil((hi + step * 0.05) / step) * step
        else
            if lo < 0 then
                niceLo = floor((lo - step * 0.05) / step) * step
            else
                niceLo = floor(lo / step) * step
            end
            if hi <= 0 and lo < 0 then
                niceHi = 0
            else
                niceHi = ceil((hi + step * 0.05) / step) * step
            end
        end
        if niceHi <= niceLo then niceHi = niceLo + step * 2 end
        local nIntervals = floor(((niceHi - niceLo) / step) + 0.5)
        if nIntervals <= targetIntervals then
            break
        end
        step = step * 2
    end
    local ticks = {}
    local count = floor(((niceHi - niceLo) / step) + 0.5)
    if count > maxTicks - 1 then
        step = (niceHi - niceLo) / (maxTicks - 1)
        count = maxTicks - 1
    end
    for i = 0, count do
        local tv = niceLo + i * step
        if abs(tv) < 1e-6 then tv = 0 end
        ticks[#ticks + 1] = tv
    end
    if #ticks < 3 then
        local mid = (niceLo + niceHi) * 0.5
        if abs(mid) < 1e-6 then mid = 0 end
        ticks = { niceLo, mid, niceHi }
    end
    return niceLo, niceHi, ticks, step
end

function H.subdivideCurve(points, stepsPerSeg, minY, maxY, outBuf)
    local Chart = ns.Analytics and ns.Analytics.Chart
    if Chart and type(Chart.SubdivideMonotoneCubic) == "function" then
        return Chart.SubdivideMonotoneCubic(points, stepsPerSeg, minY, maxY, outBuf)
    end
    return points
end

function H.splitSegmentAtZero(x1, y1, x2, y2, thresholdY)
    local Chart = ns.Analytics and ns.Analytics.Chart
    if Chart and type(Chart.SplitSegmentAtThreshold) == "function" then
        return Chart.SplitSegmentAtThreshold(x1, y1, x2, y2, thresholdY)
    end
    local d1 = y1 - thresholdY
    local d2 = y2 - thresholdY
    if d1 >= 0 and d2 >= 0 then
        return 1, x1, y1, x2, y2, true
    elseif d1 < 0 and d2 < 0 then
        return 1, x1, y1, x2, y2, false
    elseif abs(d1) < 1e-9 then
        return 1, x1, y1, x2, y2, (d2 >= 0)
    elseif abs(d2) < 1e-9 then
        return 1, x1, y1, x2, y2, (d1 >= 0)
    end
    local t = d1 / (d1 - d2)
    local xm = x1 + (x2 - x1) * t
    return 2, x1, y1, xm, thresholdY, (d1 > 0), xm, thresholdY, x2, y2, (d2 > 0)
end

function H.setSegLine(seg, parent, x1, y1, x2, y2, thickness, col, alpha)
    if not seg then return end
    local r = (col and col[1]) or 1
    local g = (col and col[2]) or 1
    local b = (col and col[3]) or 1
    local a = alpha or (col and col[4]) or 1
    seg._midX = (x1 + x2) * 0.5
    seg._baseCol = col
    seg._baseAlpha = a
    seg._thickness = thickness or 2.5
    seg._isFutureDimmed = false
    if seg._isLine and seg.SetStartPoint and seg.SetEndPoint then
        H.applySmoothLine(seg, thickness or 2.5, r, g, b, a)
        seg:SetStartPoint("BOTTOMLEFT", parent, x1, y1)
        seg:SetEndPoint("BOTTOMLEFT", parent, x2, y2)
        seg:Show()
    else
        local cx = floor((x1 + x2) * 0.5 + 0.5)
        local cy = floor((y1 + y2) * 0.5 + 0.5)
        local w = max(2, floor(abs(x2 - x1) + 0.5))
        local h = max(2, floor(thickness or 2))
        seg:ClearAllPoints()
        seg:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", cx - floor(w * 0.5), cy - floor(h * 0.5))
        seg:SetSize(w, h)
        if seg.SetColorTexture then seg:SetColorTexture(r, g, b, a) end
        seg:Show()
    end
end

function H.buildGradientPair(col, topAlpha, invertVertical, outPair)
    local cr, cg, cb = (col and col[1]) or 1, (col and col[2]) or 1, (col and col[3]) or 1
    local botA = invertVertical and topAlpha or 0.01
    local topA = invertVertical and 0.01 or topAlpha
    local pair = outPair
    if type(pair) ~= "table" then
        pair = {
            bot = { cr, cg, cb, botA },
            top = { cr, cg, cb, topA },
            fb  = { cr, cg, cb, topAlpha * 0.45 },
        }
    else
        local b, t, f = pair.bot, pair.top, pair.fb
        if not b then b = {}; pair.bot = b end
        if not t then t = {}; pair.top = t end
        if not f then f = {}; pair.fb = f end
        b[1], b[2], b[3], b[4] = cr, cg, cb, botA
        t[1], t[2], t[3], t[4] = cr, cg, cb, topA
        f[1], f[2], f[3], f[4] = cr, cg, cb, topAlpha * 0.45
    end
    local cc = _G.CreateColor
    if type(cc) == "function" then
        local sameColor = (pair._ccFn == cc and pair.botObj ~= nil and pair.topObj ~= nil
            and pair._br == cr and pair._bg == cg and pair._bb == cb
            and pair._ba == botA and pair._ta == topA)
        if not sameColor then
            if pair._ccFn == cc
                and type(pair.botObj) == "table" and type(pair.botObj.SetRGBA) == "function"
                and type(pair.topObj) == "table" and type(pair.topObj.SetRGBA) == "function" then
                pair.botObj:SetRGBA(cr, cg, cb, botA)
                pair.topObj:SetRGBA(cr, cg, cb, topA)
            else
                pair._ccFn = cc
                pair.botObj = cc(cr, cg, cb, botA)
                pair.topObj = cc(cr, cg, cb, topA)
            end
            pair._br, pair._bg, pair._bb, pair._ba, pair._ta = cr, cg, cb, botA, topA
        end
    else
        pair._ccFn = nil
        pair.botObj = nil
        pair.topObj = nil
    end
    return pair
end

function H.applyCachedGradient(tex, gPair)
    if not (tex and gPair) then return false end
    local cc = _G.CreateColor
    if tex.SetGradient and type(cc) == "function" then
        if gPair._ccFn ~= cc or not gPair.botObj or not gPair.topObj then
            gPair._ccFn = cc
            local b, t = gPair.bot, gPair.top
            gPair.botObj = cc(b[1], b[2], b[3], b[4])
            gPair.topObj = cc(t[1], t[2], t[3], t[4])
            gPair._br, gPair._bg, gPair._bb, gPair._ba, gPair._ta = b[1], b[2], b[3], b[4], t[4]
        end
        tex:SetColorTexture(1, 1, 1, 1)
        if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        local ok = pcall(tex.SetGradient, tex, "VERTICAL", gPair.botObj, gPair.topObj)
        if ok then return true end
    end
    local T = ns.Theme
    if T and type(T.SetGradientFill) == "function" then
        local ok, applied = pcall(T.SetGradientFill, tex, "VERTICAL", gPair.top, gPair.bot, gPair.fb)
        if ok and type(applied) == "boolean" then return applied end
    end
    if tex.SetGradientAlpha then
        local b, t = gPair.bot, gPair.top
        tex:SetColorTexture(1, 1, 1, 1)
        if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        local ok = pcall(tex.SetGradientAlpha, tex, "VERTICAL", b[1], b[2], b[3], b[4], t[1], t[2], t[3], t[4])
        if ok then return true end
    end
    local fb = gPair.fb or gPair.top
    tex:SetColorTexture(fb[1], fb[2], fb[3], fb[4])
    if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
    return false
end

function H.paintSmoothAreaFill(strips, maxStrips, parent, curvePts, pw, ph, baseY, posCol, negCol, topAlpha, splitAtBase, splitX, futureCol, colorSplitY)
    if type(strips) ~= "table" or not parent or type(curvePts) ~= "table" or #curvePts < 2 or pw < 4 or ph < 4 then
        for i = 1, maxStrips or 0 do
            if strips and strips[i] then
                strips[i]._isFutureDimmed = false
                strips[i]:Hide()
            end
        end
        return 0
    end
    local numCols = min(maxStrips, max(24, floor(pw / 2)))
    local ptIdx = 1
    local ptCount = #curvePts
    local used = 0
    local clampedBase = H.clamp(baseY or 0, 0, ph)
    local hasColorSplit = (splitAtBase ~= true and colorSplitY ~= nil)
    local clampedColorSplit = hasColorSplit and H.clamp(colorSplitY, 0, ph) or nil

    local grads = parent._areaGrads
    if not grads then
        grads = {}
        parent._areaGrads = grads
    end
    local posGrad, negGrad
    if splitAtBase == true then
        grads.splitPos = H.buildGradientPair(posCol, topAlpha, false, grads.splitPos)
        grads.splitNeg = H.buildGradientPair(negCol or posCol, topAlpha, true, grads.splitNeg)
        posGrad, negGrad = grads.splitPos, grads.splitNeg
    elseif hasColorSplit then
        grads.floorPos = H.buildGradientPair(posCol, topAlpha, false, grads.floorPos)
        grads.floorNeg = H.buildGradientPair(negCol or posCol, topAlpha, false, grads.floorNeg)
        posGrad, negGrad = grads.floorPos, grads.floorNeg
    else
        grads.flatPos = H.buildGradientPair(posCol, topAlpha, false, grads.flatPos)
        posGrad, negGrad = grads.flatPos, grads.flatPos
    end
    local futPosGrad, futNegGrad
    if futureCol then
        grads.futPos = H.buildGradientPair(futureCol, topAlpha * 0.45, false, grads.futPos)
        futPosGrad = grads.futPos
        if splitAtBase == true then
            grads.futNeg = H.buildGradientPair(futureCol, topAlpha * 0.45, true, grads.futNeg)
            futNegGrad = grads.futNeg
        else
            futNegGrad = futPosGrad
        end
    end

    for c = 1, numCols do
        local xL = floor((c - 1) * pw / numCols + 0.5)
        local xR = floor(c * pw / numCols + 0.5)
        local colW = xR - xL
        if colW >= 1 and xR > xL then
            local xMid = (xL + xR) * 0.5

            while ptIdx < ptCount - 1 and (curvePts[ptIdx + 1].x or 0) < xMid do
                ptIdx = ptIdx + 1
            end
            local p1 = curvePts[ptIdx]
            local p2 = curvePts[min(ptCount, ptIdx + 1)]
            local x1, y1 = p1.x or 0, p1.y or 0
            local x2, y2 = p2.x or x1, p2.y or y1
            local y
            if abs(x2 - x1) < 1e-6 then
                y = y2
            else
                local t = H.clamp((xMid - x1) / (x2 - x1), 0, 1)
                y = y1 + (y2 - y1) * t
            end
            y = H.clamp(y, 0, ph)

            local yLo = min(clampedBase, y)
            local yHi = max(clampedBase, y)
            local sh = yHi - yLo
            if sh >= 0.5 and used < maxStrips then
                local strip = strips[used + 1]
                if strip then
                    used = used + 1
                    local isPos
                    if splitAtBase == true then
                        isPos = (y >= clampedBase)
                    elseif hasColorSplit then
                        isPos = (y >= clampedColorSplit)
                    else
                        isPos = true
                    end
                    local baseGrad = isPos and posGrad or negGrad
                    local isFut = (splitX ~= nil and xMid > splitX and futureCol ~= nil)
                    local activeGrad = isFut and (isPos and futPosGrad or futNegGrad) or baseGrad
                    strip._xL = xL
                    strip._xR = xR
                    strip._midX = xMid
                    strip._y = y
                    strip._baseY = clampedBase
                    strip._isPos = isPos
                    strip._baseGrad = baseGrad
                    strip._isFutureDimmed = isFut
                    strip:ClearAllPoints()
                    strip:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", xL, yLo)
                    strip:SetSize(colW, max(1, sh))
                    H.applyCachedGradient(strip, activeGrad)
                    strip:Show()
                end
            end
        end
    end
    for i = used + 1, maxStrips do
        local strip = strips[i]
        if strip then
            strip._xL = nil
            strip._xR = nil
            strip._midX = nil
            strip._isFutureDimmed = false
            strip:Hide()
        end
    end
    return used
end

function H.updateAreaFillHoverTint(plot, splitX, futureCol)
    if not (plot and type(plot.fillStrips) == "table") then return end
    local strips = plot.fillStrips
    if splitX == nil then
        for i = 1, #strips do
            local strip = strips[i]
            if strip and strip._isFutureDimmed and strip._baseGrad then
                H.applyCachedGradient(strip, strip._baseGrad)
                strip._isFutureDimmed = false
            end
        end
        return
    end
    local areaAlpha = (plot._lastAreaAlpha or 0.22) * 0.45
    local fr = (futureCol and futureCol[1]) or 0.5
    local fg = (futureCol and futureCol[2]) or 0.54
    local fb = (futureCol and futureCol[3]) or 0.62
    local futKey = format("%.3f:%.3f:%.3f:%.3f", fr, fg, fb, areaAlpha)
    local cc = _G.CreateColor
    if plot._futGradKey ~= futKey or not plot._futPosGrad or not plot._futNegGrad or plot._futPosGrad._ccFn ~= cc then
        plot._futGradKey = futKey
        plot._futPosGrad = H.buildGradientPair(futureCol, areaAlpha, false, plot._futPosGrad)
        plot._futNegGrad = H.buildGradientPair(futureCol, areaAlpha, true, plot._futNegGrad)
    end
    local futPos = plot._futPosGrad
    local futNeg = plot._futNegGrad
    for i = 1, #strips do
        local strip = strips[i]
        if strip and H.shown(strip) and strip._baseGrad then
            local wantFut = (strip._midX ~= nil and strip._midX > splitX)
            if wantFut ~= (strip._isFutureDimmed == true) then
                if wantFut then
                    H.applyCachedGradient(strip, strip._isPos and futPos or futNeg)
                else
                    H.applyCachedGradient(strip, strip._baseGrad)
                end
                strip._isFutureDimmed = wantFut
            end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Reusable Interactive Draggable Baron Scrollbar (Zero Idle OnUpdate)
---------------------------------------------------------------------------------------------------
local function safeCursorY(frame)
    if type(_G.GetCursorPosition) ~= "function" then return nil end
    local ok, _, rawY = pcall(_G.GetCursorPosition)
    if not ok or H.isSecret(rawY) then return nil end
    local cy = H.safeNum(rawY, nil)
    if not cy then return nil end
    local scale = 1
    if frame and type(frame.GetEffectiveScale) == "function" then
        local okS, sc = pcall(frame.GetEffectiveScale, frame)
        if okS and not H.isSecret(sc) then
            scale = max(0.01, H.safeNum(sc, 1) or 1)
        end
    end
    return cy / scale
end

function H.createScrollbar(parent, opts)
    opts = opts or {}
    local rightInset = opts.rightInset or -1
    local topInset = opts.topInset or 0
    local bottomInset = opts.bottomInset or 0

    local track = _G.CreateFrame("Frame", nil, parent)
    track:SetWidth(12)
    track:SetPoint("TOPRIGHT", parent, "TOPRIGHT", rightInset, -topInset)
    track:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", rightInset, bottomInset)
    if track.EnableMouse then track:EnableMouse(true) end
    track:Hide()

    local rail = track:CreateTexture(nil, "BACKGROUND", nil, 1)
    rail:SetWidth(5)
    rail:SetPoint("TOP", track, "TOP", 0, 0)
    rail:SetPoint("BOTTOM", track, "BOTTOM", 0, 0)
    track.rail = rail

    local thumb = _G.CreateFrame("Button", nil, track)
    thumb:SetWidth(12)
    thumb:SetHeight(28)
    if thumb.EnableMouse then thumb:EnableMouse(true) end
    thumb:Hide()

    local bar = thumb:CreateTexture(nil, "ARTWORK", nil, 2)
    bar:SetWidth(5)
    bar:SetPoint("TOP", thumb, "TOP", 0, 0)
    bar:SetPoint("BOTTOM", thumb, "BOTTOM", 0, 0)
    thumb.bar = bar

    local sb = {
        track = track,
        thumb = thumb,
        rail = rail,
        bar = bar,
        _total = 0,
        _visible = 1,
        _offset = 0,
        _maxOff = 0,
        _thumbH = 28,
        _travel = 1,
        _dragging = false,
        _hovered = false,
        _dragStartY = 0,
        _dragStartOff = 0,
    }

    local function paintVisual()
        local pal = H.getPalette()
        local isCustom = H.isCustomSkin()
        local gold = H.goldInk(pal)
        local railCol = isCustom and (pal.frameBorder or gold) or (pal.textMuted or { 0.6, 0.6, 0.65, 1 })
        local thumbIdle = isCustom and (pal.frameBorder or gold) or (pal.textMuted or { 0.6, 0.6, 0.65, 1 })
        local thumbActive = isCustom and gold or (pal.accentBlue or gold)

        rail:SetColorTexture(railCol[1], railCol[2], railCol[3], sb._hovered and 0.24 or 0.14)
        if sb._dragging then
            bar:SetWidth(6)
            bar:SetColorTexture(thumbActive[1], thumbActive[2], thumbActive[3], 0.95)
        elseif sb._hovered then
            bar:SetWidth(6)
            bar:SetColorTexture(thumbActive[1], thumbActive[2], thumbActive[3], 0.80)
        else
            bar:SetWidth(5)
            bar:SetColorTexture(thumbIdle[1], thumbIdle[2], thumbIdle[3], 0.56)
        end
    end

    local function positionThumb()
        local ty = (sb._maxOff > 0) and floor(sb._travel * (sb._offset / sb._maxOff) + 0.5) or 0
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -ty)
        thumb:SetSize(12, sb._thumbH)
    end

    local function stopDrag()
        if sb._dragging then
            sb._dragging = false
        end
        if thumb.SetScript then
            thumb:SetScript("OnUpdate", nil)
        end
        paintVisual()
    end

    local function onDragUpdate()
        if not sb._dragging then
            stopDrag()
            return
        end
        if type(_G.IsMouseButtonDown) == "function" then
            local okBtn, down = pcall(_G.IsMouseButtonDown, "LeftButton")
            if okBtn and not H.isSecret(down) and down == false then
                stopDrag()
                return
            end
        end
        local cy = safeCursorY(track)
        if not cy then return end
        local dy = sb._dragStartY - cy
        local travel = max(1, sb._travel or 1)
        local maxOff = sb._maxOff or 0
        local nextOff = H.clamp(floor(sb._dragStartOff + (dy / travel) * maxOff + 0.5), 0, maxOff)
        if nextOff ~= sb._offset then
            sb._offset = nextOff
            positionThumb()
            if type(opts.onChange) == "function" then
                opts.onChange(nextOff)
            end
        end
    end

    track:SetScript("OnEnter", function()
        sb._hovered = true
        paintVisual()
    end)
    track:SetScript("OnLeave", function()
        sb._hovered = false
        paintVisual()
    end)
    track:SetScript("OnMouseDown", function(_, button)
        if button ~= nil and (H.isSecret(button) or button ~= "LeftButton") then return end
        if sb._maxOff <= 0 then return end
        local cy = safeCursorY(track)
        local okTop, rawTop = pcall(track.GetTop, track)
        local topY = (okTop and H.safeNum(rawTop, nil)) or nil
        if not (cy and topY) then return end
        local relY = (topY - cy) - (sb._thumbH * 0.5)
        local frac = H.clamp(relY / max(1, sb._travel), 0, 1)
        local nextOff = H.clamp(floor(frac * sb._maxOff + 0.5), 0, sb._maxOff)
        if nextOff ~= sb._offset then
            sb._offset = nextOff
            positionThumb()
            if type(opts.onChange) == "function" then
                opts.onChange(nextOff)
            end
        end
    end)

    thumb:SetScript("OnEnter", function()
        sb._hovered = true
        paintVisual()
    end)
    thumb:SetScript("OnLeave", function()
        sb._hovered = false
        paintVisual()
    end)
    thumb:SetScript("OnMouseDown", function(_, button)
        if button ~= nil and (H.isSecret(button) or button ~= "LeftButton") then return end
        if sb._maxOff <= 0 then return end
        local cy = safeCursorY(track)
        if not cy then return end
        sb._dragging = true
        sb._dragStartY = cy
        sb._dragStartOff = sb._offset
        paintVisual()
        thumb:SetScript("OnUpdate", onDragUpdate)
    end)
    thumb:SetScript("OnMouseUp", function()
        stopDrag()
    end)
    thumb:SetScript("OnHide", function()
        sb._hovered = false
        stopDrag()
    end)
    track:SetScript("OnHide", function()
        sb._hovered = false
        stopDrag()
    end)
    if parent and parent.HookScript then
        parent:HookScript("OnHide", function()
            sb._hovered = false
            stopDrag()
        end)
    end

    function sb:StopDrag()
        stopDrag()
    end

    function sb:IsDragging()
        return sb._dragging == true
    end

    function sb:ApplyTheme()
        paintVisual()
    end

    function sb:BindWheel(target)
        if not target then return end
        if target.EnableMouseWheel then target:EnableMouseWheel(true) end
        local hook = target.HookScript or target.SetScript
        if type(hook) ~= "function" then return end
        hook(target, "OnMouseWheel", function(_, delta)
            if sb._maxOff <= 0 then return end
            local d = H.safeNum(delta, 0) or 0
            if d == 0 then return end
            local step = H.isShiftDown() and 5 or 1
            local nextOff = H.clamp(sb._offset - d * step, 0, sb._maxOff)
            if nextOff ~= sb._offset then
                sb._offset = nextOff
                positionThumb()
                if type(opts.onChange) == "function" then
                    opts.onChange(nextOff)
                end
            end
        end)
    end

    function sb:Update(totalCount, visibleCount, offset, explicitH)
        local tot = max(0, floor(tonumber(totalCount) or 0))
        local vis = max(1, floor(tonumber(visibleCount) or 1))
        local maxOff = max(0, tot - vis)
        sb._total = tot
        sb._visible = vis
        sb._maxOff = maxOff
        sb._offset = H.clamp(floor(tonumber(offset) or 0), 0, maxOff)

        if maxOff <= 0 then
            sb._hovered = false
            stopDrag()
            track:Hide()
            thumb:Hide()
            return
        end

        local rawH = explicitH or (track.GetHeight and H.safeNum(track:GetHeight(), 0)) or 0
        if rawH <= 24 then
            rawH = (parent.GetHeight and H.safeNum(parent:GetHeight(), 0)) or 200
        end
        local trackH = max(28, rawH - topInset - bottomInset)
        if track.SetHeight and (track:GetHeight() or 0) <= 24 then
            track:SetHeight(trackH)
        end
        local thumbH = max(24, min(trackH, floor(trackH * vis / tot + 0.5)))
        sb._thumbH = thumbH
        sb._travel = max(1, trackH - thumbH)
        positionThumb()
        paintVisual()
        track:Show()
        thumb:Show()
    end

    sb:BindWheel(track)
    sb:BindWheel(thumb)
    if opts.wheelTarget then
        sb:BindWheel(opts.wheelTarget)
    end
    return sb
end

---------------------------------------------------------------------------------------------------
-- Builders: Hero Card, Primary Chart Card, Secondary Insight Card, Holdings List, Modals
---------------------------------------------------------------------------------------------------
function Builders.heroCard(view)
    local card = H.makeBaronCard(view, "glass_r10", "cardBg", "borderStrong")
    card:SetHeight(C.HERO_H)

    local periodTrack = _G.CreateFrame("Frame", nil, card)
    periodTrack:SetSize(108, 20)
    periodTrack:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
    if ns.Theme and ns.Theme.NineApple then
        periodTrack._bgSurf = ns.Theme.NineApple(periodTrack, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    card.periodTrack = periodTrack
    card.periodBtns = {}
    for idx, spec in ipairs(C.OVERVIEW_PERIODS) do
        local bw = (idx == 1) and 44 or 56
        local bx = (idx == 1) and 3 or 49
        local b = H.makeBtn(periodTrack, spec.label, bw, 16, "secondary", function()
            local M = ns.StockPortfolioModel
            if not M then return end
            M.GetStore(view._econ).overviewPeriod = spec.key
            Render.paintHero(view)
            Render.paintInsightCard(view)
            Render.paintHoldings(view)
        end, { fontSize = 9.5, radius = 6 })
        b:SetPoint("LEFT", periodTrack, "LEFT", bx, 0)
        card.periodBtns[spec.key] = b
    end

    local selectBtn = H.makeBtn(card, "+ Select Stocks", 108, 20, "primary", function()
        view._openPicker()
    end, { fontSize = 10, radius = 8, weight = "semibold" })
    selectBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
    H.hookTooltip(selectBtn, function(self)
        H.openItemTooltip(self, nil, "Select Portfolio Investments", {
            "Choose items from your bags, bank, mail, AH lots, or Watchlist to track like stocks.",
        })
    end)
    card.selectBtn = selectBtn

    local initCutPct = H.cutPctInt(H.activeCutRate(view))
    local feePill = H.makeBtn(card, format("%d%% Fee: ON", initCutPct), 84, 20, "secondary", function()
        local M = ns.StockPortfolioModel
        if not M then return end
        local st = M.GetStore(view._econ)
        st.applyAHCut = not (st.applyAHCut ~= false)
        SP.Refresh(view._ctx)
    end, { fontSize = 9.5, pill = true })
    feePill:SetPoint("RIGHT", selectBtn, "LEFT", -6, 0)
    H.hookTooltip(feePill, function(self)
        local cutRate = H.activeCutRate(view)
        local cutPct = H.cutPctInt(cutRate)
        local netMult = 1.0 - cutRate
        H.openItemTooltip(self, nil, format("%d%% Auction House Cut", cutPct), {
            format("When ON, Stock Value, 24H delta, and P/L deduct the %d%% AH sell fee on sale (x %.2f).", cutPct, netMult),
            "Avg Cost stays your exact average buy price per unit (no fee on buying).",
        })
    end)
    card.feePill = feePill

    local totalValFs = H.makeFS(card, 20, "bold", "LEFT")
    totalValFs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -31)
    totalValFs:SetText("0c")
    card.totalValFs = totalValFs

    local dayBadge = (ns.Theme and ns.Theme.CreateBadgePill)
        and ns.Theme.CreateBadgePill(card, "+0c (+0.00%)", "neutral", { height = 20, fontSize = 10, weight = "semibold", padX = 10, minWidth = 88 })
        or nil
    if dayBadge then
        dayBadge.frame:SetPoint("LEFT", totalValFs, "RIGHT", 8, 0)
    end
    card.dayBadge = dayBadge
    card.profitBadge = dayBadge

    local statusMetaFs = H.makeFS(card, 10, "regular", "RIGHT")
    statusMetaFs:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 8)
    card.statusMetaFs = statusMetaFs

    local subLineFs = H.makeFS(card, 10.5, "regular", "LEFT")
    subLineFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 8)
    subLineFs:SetPoint("RIGHT", statusMetaFs, "LEFT", -8, 0)
    card.subLineFs = subLineFs

    view.heroCard = card
    return card
end

function Builders.chartCard(view)
    local card = H.makeBaronCard(view, "glass_r10", "cardBg", "border")

    -- Row 1: Return / Portfolio Value segmented pill left; ? + 24H/7D/14D/30D/ALL pills right
    local modeTrack = _G.CreateFrame("Frame", nil, card)
    modeTrack:SetSize(170, 22)
    modeTrack:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
    if ns.Theme and ns.Theme.NineApple then
        modeTrack._bgSurf = ns.Theme.NineApple(modeTrack, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    card.modeTrack = modeTrack
    card.modeBtns = {}
    for idx, spec in ipairs(C.CHART_MODES) do
        local bw = (idx == 1) and 64 or 98
        local bx = (idx == 1) and 3 or 69
        local b = H.makeBtn(modeTrack, spec.label, bw, 18, "secondary", function()
            local M = ns.StockPortfolioModel
            if not M then return end
            M.GetStore(view._econ).chartMode = spec.key
            Render.paintChart(view)
        end, { fontSize = 10, radius = 6 })
        b:SetPoint("LEFT", modeTrack, "LEFT", bx, 0)
        card.modeBtns[spec.key] = b
    end

    card.tfBtns = {}
    local M = ns.StockPortfolioModel
    local tfs = (M and M.TIMEFRAMES) or {
        { key = "24h", label = "24H" }, { key = "7d", label = "7D" },
        { key = "14d", label = "14D" }, { key = "30d", label = "30D" }, { key = "all", label = "ALL" },
    }
    local tfTrack = _G.CreateFrame("Frame", nil, card)
    tfTrack:SetSize(6 + #tfs * 33 + (#tfs - 1) * 2, 22)
    tfTrack:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
    if ns.Theme and ns.Theme.NineApple then
        tfTrack._bgSurf = ns.Theme.NineApple(tfTrack, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    card.tfTrack = tfTrack
    for i, tf in ipairs(tfs) do
        local b = H.makeBtn(tfTrack, tf.label, 33, 18, "secondary", function()
            local mod = ns.StockPortfolioModel
            if not mod then return end
            mod.GetStore(view._econ).timeframe = tf.key
            SP.Refresh(view._ctx)
        end, { fontSize = 9.5, radius = 6 })
        b:SetPoint("LEFT", tfTrack, "LEFT", 3 + (i - 1) * 35, 0)
        card.tfBtns[tf.key] = b
    end

    local infoBtn = H.makeBtn(card, "?", 18, 18, "ghost", nil, { fontSize = 10, pill = true })
    infoBtn:SetPoint("RIGHT", tfTrack, "LEFT", -4, 0)
    H.hookTooltip(infoBtn, function(self)
        H.openItemTooltip(self, nil, "Return vs Portfolio Value", {
            "Return: Pure investment profit & % return (TWR on 24H-30D, Avg Cost ROI on ALL).",
            "Deposits and new buys do not inflate Return; the green/red curve and gradient fill track cumulative return around 0%.",
            "Portfolio Value: Total account wealth (Gold + Inventory + AH) or Tracked Stocks only.",
            "Receiving gold or adding stock raises Portfolio Value cleanly.",
        })
    end)
    card.infoBtn = infoBtn

    -- Row 2: Big headline metric + period context + Total/Stocks scope toggle (Value mode only)
    local valueScopeTrack = _G.CreateFrame("Frame", nil, card)
    valueScopeTrack:SetSize(96, 18)
    valueScopeTrack:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -34)
    if ns.Theme and ns.Theme.NineApple then
        valueScopeTrack._bgSurf = ns.Theme.NineApple(valueScopeTrack, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    card.valueScopeTrack = valueScopeTrack
    card.valueScopeBtns = {}
    for idx, spec in ipairs(C.VALUE_SCOPES) do
        local b = H.makeBtn(valueScopeTrack, spec.label, 44, 14, "secondary", function()
            local mod = ns.StockPortfolioModel
            if not mod then return end
            local st = mod.GetStore(view._econ)
            st.valueScope = spec.key
            if view._snapshot then
                view._snapshot.valueScope = spec.key
                local openRows = {}
                for _, r in ipairs(view._snapshot.rows or {}) do
                    if r.isOpen then openRows[#openRows + 1] = r end
                end
                local cut = (view._snapshot.applyAHCut ~= false)
                local tf = view._snapshot.timeframe or st.timeframe or "7d"
                local valS = mod.BuildPortfolioValueSeries(openRows, tf, view._econ, spec.key, cut, view._snapshot.now)
                view._snapshot.chart = view._snapshot.chart or {}
                view._snapshot.chart.valueSeries = valS
                view._snapshot.chart.valueScope = valS.valueScope
                view._snapshot.chart.headlineValue = valS.headlineValue
                view._snapshot.chart.headlineValueDelta = valS.headlineValueDelta
                view._snapshot.chart.headlineValuePct = valS.headlineValuePct
                view._snapshot.chart.minVal = valS.minVal
                view._snapshot.chart.maxVal = valS.maxVal
            end
            Render.paintChart(view)
        end, { fontSize = 9, radius = 5 })
        b:SetPoint("LEFT", valueScopeTrack, "LEFT", 3 + (idx - 1) * 46, 0)
        card.valueScopeBtns[spec.key] = b
    end
    valueScopeTrack:Hide()

    local headlineFs = H.makeFS(card, 17, "bold", "LEFT")
    headlineFs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -34)
    card.headlineFs = headlineFs

    local periodLblFs = H.makeFS(card, 10.5, "regular", "LEFT")
    periodLblFs:SetPoint("LEFT", headlineFs, "RIGHT", 8, 0)
    periodLblFs:SetPoint("RIGHT", card, "RIGHT", -12, 0)
    card.periodLblFs = periodLblFs

    -- Plot Area (66px right gutter fits compact nice-tick labels cleanly)
    local plot = _G.CreateFrame("Frame", nil, card)
    plot:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -58)
    plot:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -66, 22)
    local plotBg = plot:CreateTexture(nil, "BACKGROUND", nil, -2)
    plotBg:SetAllPoints(plot)
    plot.bg = plotBg

    plot.gridLines = {}
    card.yTickLabels = {}
    for i = 1, C.MAX_GRID_TICKS do
        local gl = plot:CreateTexture(nil, "BORDER", nil, 0)
        gl:SetHeight(1)
        gl:Hide()
        plot.gridLines[i] = gl

        local yl = H.makeFS(card, 9.5, "regular", "RIGHT")
        yl:SetWidth(56)
        yl:Hide()
        card.yTickLabels[i] = yl
    end

    local zeroLine = plot:CreateTexture(nil, "BORDER", nil, 1)
    zeroLine:SetHeight(1)
    zeroLine:Hide()
    plot.zeroLine = zeroLine

    -- Pool 200 segment-aligned vertical gradient area strips
    plot.fillStrips = {}
    for i = 1, C.MAX_AREA_STRIPS do
        local f = plot:CreateTexture(nil, "BACKGROUND", nil, 1)
        f:Hide()
        plot.fillStrips[i] = f
    end

    -- Subtle low-alpha baseline delta bars
    plot.bars = {}
    for i = 1, C.MAX_BARS do
        local b = plot:CreateTexture(nil, "ARTWORK", nil, -1)
        b:Hide()
        plot.bars[i] = b
    end

    -- Dual-layer smooth lines: 5.8px outer glow under 2.5px crisp core
    plot.glowSegs = {}
    plot.curveSegs = {}
    local canLine = (type(plot.CreateLine) == "function")
    for i = 1, C.MAX_CURVE_SEGS do
        local gSeg = canLine and plot:CreateLine(nil, "ARTWORK", nil, 1) or plot:CreateTexture(nil, "ARTWORK", nil, 1)
        gSeg._isLine = canLine
        gSeg:Hide()
        plot.glowSegs[i] = gSeg

        local cSeg = canLine and plot:CreateLine(nil, "ARTWORK", nil, 2) or plot:CreateTexture(nil, "ARTWORK", nil, 2)
        cSeg._isLine = canLine
        cSeg:Hide()
        plot.curveSegs[i] = cSeg
    end

    -- Single-point resting indicator (reused when nPts == 1; 0 redraw allocs)
    local singleHalo = plot:CreateTexture(nil, "ARTWORK", nil, 1)
    singleHalo:SetSize(14, 14)
    singleHalo:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    singleHalo:Hide()
    plot.singleHalo = singleHalo

    local singleDot = plot:CreateTexture(nil, "ARTWORK", nil, 2)
    singleDot:SetSize(7, 7)
    singleDot:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    singleDot:Hide()
    plot.singleDot = singleDot

    plot.xLabels = {}
    for i = 1, C.MAX_X_LABELS do
        local xfs = H.makeFS(card, 9.5, "regular", "CENTER")
        xfs:Hide()
        plot.xLabels[i] = xfs
    end

    -- Haloed crosshair hover readout
    local hoverLine = plot:CreateTexture(nil, "OVERLAY", nil, 1)
    hoverLine:SetWidth(1)
    hoverLine:Hide()
    plot.hoverLine = hoverLine

    local hoverHalo = plot:CreateTexture(nil, "OVERLAY", nil, 2)
    hoverHalo:SetSize(16, 16)
    hoverHalo:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    hoverHalo:Hide()
    plot.hoverHalo = hoverHalo

    local hoverRing = plot:CreateTexture(nil, "OVERLAY", nil, 3)
    hoverRing:SetSize(10, 10)
    hoverRing:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_stroke) or CIRCLE_STROKE_TEX)
    hoverRing:Hide()
    plot.hoverRing = hoverRing

    local hoverDot = plot:CreateTexture(nil, "OVERLAY", nil, 4)
    hoverDot:SetSize(7, 7)
    hoverDot:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    hoverDot:Hide()
    plot.hoverDot = hoverDot

    local hoverPillBg = plot:CreateTexture(nil, "OVERLAY", nil, 5)
    hoverPillBg:Hide()
    plot.hoverPillBg = hoverPillBg

    local hoverPillFs = H.makeFS(plot, 9.5, "semibold", "CENTER")
    hoverPillFs:Hide()
    plot.hoverPillFs = hoverPillFs

    plot.hits = {}
    for i = 1, C.MAX_HITS do
        local h = _G.CreateFrame("Frame", nil, plot)
        h:EnableMouse(true)
        if h.SetMouseClickEnabled then h:SetMouseClickEnabled(false) end
        h:SetScript("OnEnter", function(self)
            if self._pt then Render.showChartHover(view, self._pt, self._px, self._py, self._col) end
        end)
        h:SetScript("OnLeave", function()
            Render.hideChartHover(view)
        end)
        h:Hide()
        plot.hits[i] = h
    end

    local emptyBox = _G.CreateFrame("Frame", nil, plot)
    emptyBox:SetAllPoints(plot)
    local emptyFs = H.makeFS(emptyBox, 11.5, "regular", "CENTER")
    emptyFs:SetWordWrap(true)
    if emptyFs.SetMaxLines then emptyFs:SetMaxLines(2) end
    emptyFs:SetPoint("LEFT", emptyBox, "LEFT", 8, 14)
    emptyFs:SetPoint("RIGHT", emptyBox, "RIGHT", -8, 14)
    emptyFs:SetText("Select items from your portfolio to track performance and GAK.")
    local emptyBtn = H.makeBtn(emptyBox, "+ Select Stocks from Portfolio", 196, 24, "primary", function()
        view._openPicker()
    end, { fontSize = 10.5 })
    emptyBtn:SetPoint("TOP", emptyFs, "BOTTOM", 0, -8)
    emptyBox.fs = emptyFs
    emptyBox.btn = emptyBtn
    emptyBox:Hide()
    plot.emptyBox = emptyBox

    card.plot = plot
    view.chartCard = card
    return card
end

function Builders.insightCard(view)
    local card = H.makeBaronCard(view, "glass_r10", "cardBg", "border")
    card:SetHeight(C.INSIGHT_H)

    -- Mode A: Overview Pane (Portfolio Allocation & Top Movers)
    local ov = _G.CreateFrame("Frame", nil, card)
    ov:SetAllPoints(card)
    card.overviewPane = ov

    local titleFs = H.makeFS(ov, 10, "semibold", "LEFT")
    titleFs:SetPoint("TOPLEFT", ov, "TOPLEFT", 12, -8)
    titleFs:SetText("PORTFOLIO ALLOCATION & MOVERS")
    card.titleFs = titleFs

    local badgeFs = H.makeFS(ov, 10, "semibold", "RIGHT")
    badgeFs:SetPoint("TOPRIGHT", ov, "TOPRIGHT", -12, -8)
    card.badgeFs = badgeFs

    local barTrack = _G.CreateFrame("Frame", nil, ov)
    barTrack:SetHeight(15)
    barTrack:SetPoint("TOPLEFT", ov, "TOPLEFT", 12, -25)
    barTrack:SetPoint("TOPRIGHT", ov, "TOPRIGHT", -12, -25)
    local barTrackBg = barTrack:CreateTexture(nil, "BACKGROUND", nil, 0)
    barTrackBg:SetAllPoints(barTrack)
    barTrack.bg = barTrackBg
    card.barTrack = barTrack

    card.allocSegs = {}
    for i = 1, 6 do
        local seg = _G.CreateFrame("Button", nil, barTrack)
        seg:SetHeight(15)
        local tex = seg:CreateTexture(nil, "ARTWORK", nil, 1)
        tex:SetAllPoints(seg)
        seg.tex = tex
        local hl = seg:CreateTexture(nil, "OVERLAY", nil, 1)
        hl:SetAllPoints(seg)
        hl:SetColorTexture(1, 1, 1, 0.20)
        hl:Hide()
        seg.hl = hl
        seg:SetScript("OnEnter", function(self)
            self.hl:Show()
            local sl = self._slice
            if not sl then return end
            if sl.isOther then
                H.openItemTooltip(self, nil, format("Other Holdings (%d items)", sl.count or 0), {
                    format("Allocation Share: %.1f%%", sl.pct or 0),
                    "Combined Value: " .. H.fmtMoney(sl.value),
                })
            else
                H.openItemTooltip(self, sl.itemID, sl.name, {
                    format("Allocation Share: %.1f%%", sl.pct or 0),
                    format("Stock Value: %s (Qty %d)", H.fmtMoney(sl.value), sl.qty or 0),
                    "Click to focus this stock's price & GAK curve.",
                })
            end
        end)
        seg:SetScript("OnLeave", function(self)
            self.hl:Hide()
            H.hideTooltip()
        end)
        seg:SetScript("OnClick", function(self)
            self.hl:Hide()
            H.hideTooltip()
            local sl = self._slice
            if sl and not sl.isOther and sl.itemID then
                Render.selectRow(view, sl.itemID)
            end
        end)
        seg:SetScript("OnHide", function(self)
            self.hl:Hide()
            H.hideTooltip()
        end)
        seg:Hide()
        card.allocSegs[i] = seg
    end

    card.allocLegend = {}
    for i = 1, 4 do
        local lf = _G.CreateFrame("Frame", nil, ov)
        lf:SetHeight(14)
        local dot = lf:CreateTexture(nil, "ARTWORK", nil, 1)
        dot:SetSize(7, 7)
        dot:SetPoint("LEFT", lf, "LEFT", 0, 0)
        dot:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
        local lfs = H.makeFS(lf, 9.5, "regular", "LEFT")
        lfs:SetPoint("LEFT", dot, "RIGHT", 4, 0)
        lfs:SetPoint("RIGHT", lf, "RIGHT", -2, 0)
        lf.dot = dot
        lf.fs = lfs
        lf:Hide()
        card.allocLegend[i] = lf
    end

    local function makeStatTile(isButton)
        local tile = _G.CreateFrame(isButton and "Button" or "Frame", nil, ov)
        local tbg = tile:CreateTexture(nil, "BACKGROUND", nil, 0)
        tbg:SetAllPoints(tile)
        tile.bg = tbg
        local lbl = H.makeFS(tile, 9, "semibold", "LEFT")
        lbl:SetPoint("TOPLEFT", tile, "TOPLEFT", 7, -4)
        lbl:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -6, -4)
        local line1 = H.makeFS(tile, 10.5, "semibold", "LEFT")
        line1:SetPoint("TOPLEFT", tile, "TOPLEFT", 7, -16)
        line1:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -6, -16)
        local line2 = H.makeFS(tile, 10, "semibold", "LEFT")
        line2:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 7, 4)
        line2:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -6, 4)
        tile.lbl, tile.line1, tile.line2 = lbl, line1, line2
        return tile
    end

    local gainerBox = makeStatTile(true)
    gainerBox.lbl:SetText("TOP GAINER")
    gainerBox:SetScript("OnClick", function(self)
        H.hideTooltip()
        if self._itemID then Render.selectRow(view, self._itemID) end
    end)
    gainerBox:SetScript("OnEnter", function(self)
        if self._itemID then
            H.openItemTooltip(self, self._itemID, self._tipTitle or "Top Gainer", {
                tostring(self._tipSub or ""),
                "Click to focus this stock.",
            })
        end
    end)
    gainerBox:SetScript("OnLeave", H.hideTooltip)
    gainerBox:SetScript("OnHide", H.hideTooltip)
    card.gainerBox = gainerBox

    local loserBox = makeStatTile(true)
    loserBox.lbl:SetText("TOP LOSER")
    loserBox:SetScript("OnClick", function(self)
        H.hideTooltip()
        if self._itemID then Render.selectRow(view, self._itemID) end
    end)
    loserBox:SetScript("OnEnter", function(self)
        if self._itemID then
            H.openItemTooltip(self, self._itemID, self._tipTitle or "Top Loser", {
                tostring(self._tipSub or ""),
                "Click to focus this stock.",
            })
        end
    end)
    loserBox:SetScript("OnLeave", H.hideTooltip)
    loserBox:SetScript("OnHide", H.hideTooltip)
    card.loserBox = loserBox

    local feeBox = makeStatTile(false)
    feeBox.lbl:SetText("5% AH FEE DRAG")
    card.feeBox = feeBox

    local overviewEmptyFs = H.makeFS(ov, 11, "regular", "CENTER")
    overviewEmptyFs:SetWordWrap(true)
    if overviewEmptyFs.SetMaxLines then overviewEmptyFs:SetMaxLines(2) end
    overviewEmptyFs:SetPoint("LEFT", ov, "LEFT", 12, -4)
    overviewEmptyFs:SetPoint("RIGHT", ov, "RIGHT", -12, -4)
    overviewEmptyFs:SetText("Track open holdings to see allocation & top movers.")
    overviewEmptyFs:Hide()
    card.overviewEmptyFs = overviewEmptyFs

    ov:SetScript("OnHide", function()
        for _, seg in ipairs(card.allocSegs or {}) do
            if seg.hl then seg.hl:Hide() end
        end
        H.hideTooltip()
    end)

    -- Mode B: Selected Stock Focus Pane (Smooth Glowing Price Curve + Break-Even Gauge + Quick Actions)
    local fp = _G.CreateFrame("Frame", nil, card)
    fp:SetAllPoints(card)
    fp:Hide()
    fp:SetScript("OnHide", function()
        Render.hideFocusHover(view)
    end)
    card.focusPane = fp

    local btnOverview = H.makeBtn(fp, "Overview", 56, 19, "secondary", function()
        Render.selectRow(view, nil)
    end, { fontSize = 9.5, radius = 6 })
    btnOverview:SetPoint("TOPRIGHT", fp, "TOPRIGHT", -10, -7)
    card.btnOverview = btnOverview

    local btnQL = H.makeBtn(fp, "Quick", 42, 19, "secondary", function()
        local r = Render.findSelectedRow(view)
        if r and view._ctx and type(view._ctx.openQuickLook) == "function" then
            view._ctx.openQuickLook("item", {
                itemID = r.itemID,
                outputItemID = r.itemID,
                name = r.name,
                icon = r.icon,
                unitAH = r.ahUnit,
            }, { owner = btnQL })
        end
    end, { fontSize = 9.5, radius = 6 })
    btnQL:SetPoint("RIGHT", btnOverview, "LEFT", -3, 0)
    H.hookTooltip(btnQL, function(self)
        H.openItemTooltip(self, nil, "Quick Look", { "Open item Quick Look popover." })
    end)
    card.btnQL = btnQL

    local btnDeep = H.makeBtn(fp, "Deep", 40, 19, "secondary", function()
        local r = Render.findSelectedRow(view)
        if r and ns.app and type(ns.app.openDeepAnalysis) == "function" then
            ns.app.openDeepAnalysis({ kind = "item", itemID = r.itemID, name = r.name }, { tab = "stock_portfolio" })
        end
    end, { fontSize = 9.5, radius = 6 })
    btnDeep:SetPoint("RIGHT", btnQL, "LEFT", -3, 0)
    H.hookTooltip(btnDeep, function(self)
        H.openItemTooltip(self, nil, "Deep Analysis", { "Open full price history & crafting Deep Analysis." })
    end)
    card.btnDeep = btnDeep

    local btnGak = H.makeBtn(fp, "Edit Cost", 58, 19, "primary", function()
        local r = Render.findSelectedRow(view)
        if r then view._openGakModal(r) end
    end, { fontSize = 9.5, radius = 6 })
    btnGak:SetPoint("RIGHT", btnDeep, "LEFT", -3, 0)
    card.btnGak = btnGak

    local focusIcon = fp:CreateTexture(nil, "ARTWORK", nil, 1)
    focusIcon:SetSize(18, 18)
    focusIcon:SetPoint("TOPLEFT", fp, "TOPLEFT", 12, -7)
    focusIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.focusIcon = focusIcon

    local focusTitleFs = H.makeFS(fp, 11, "bold", "LEFT")
    focusTitleFs:SetPoint("LEFT", focusIcon, "RIGHT", 6, 0)
    focusTitleFs:SetPoint("RIGHT", btnGak, "LEFT", -6, 0)
    card.focusTitleFs = focusTitleFs

    -- Right-side Break-Even Gauge & Metrics Panel
    local bePanel = _G.CreateFrame("Frame", nil, fp)
    bePanel:SetWidth(108)
    bePanel:SetPoint("TOPRIGHT", fp, "TOPRIGHT", -10, -30)
    bePanel:SetPoint("BOTTOMRIGHT", fp, "BOTTOMRIGHT", -10, 8)
    local beBg = bePanel:CreateTexture(nil, "BACKGROUND", nil, 0)
    beBg:SetAllPoints(bePanel)
    bePanel.bg = beBg
    card.bePanel = bePanel

    local liveLblFs = H.makeFS(bePanel, 9, "regular", "LEFT")
    liveLblFs:SetPoint("TOPLEFT", bePanel, "TOPLEFT", 6, -5)
    liveLblFs:SetText("AH:")
    local liveValFs = H.makeFS(bePanel, 9.5, "bold", "RIGHT")
    liveValFs:SetPoint("TOPRIGHT", bePanel, "TOPRIGHT", -6, -5)
    liveValFs:SetPoint("LEFT", liveLblFs, "RIGHT", 2, 0)
    bePanel.liveLblFs, bePanel.liveValFs = liveLblFs, liveValFs

    local gakLblFs = H.makeFS(bePanel, 9, "regular", "LEFT")
    gakLblFs:SetPoint("TOPLEFT", bePanel, "TOPLEFT", 6, -19)
    gakLblFs:SetText("Cost:")
    local gakValFs = H.makeFS(bePanel, 9.5, "semibold", "RIGHT")
    gakValFs:SetPoint("TOPRIGHT", bePanel, "TOPRIGHT", -6, -19)
    gakValFs:SetPoint("LEFT", gakLblFs, "RIGHT", 2, 0)
    bePanel.gakLblFs, bePanel.gakValFs = gakLblFs, gakValFs

    local beLblFs = H.makeFS(bePanel, 9, "regular", "LEFT")
    beLblFs:SetPoint("TOPLEFT", bePanel, "TOPLEFT", 6, -33)
    beLblFs:SetText("")
    beLblFs:Hide()
    local beValFs = H.makeFS(bePanel, 9.5, "semibold", "RIGHT")
    beValFs:SetPoint("TOPRIGHT", bePanel, "TOPRIGHT", -6, -33)
    beValFs:SetPoint("LEFT", beLblFs, "RIGHT", 2, 0)
    beValFs:SetText("")
    beValFs:Hide()
    bePanel.beLblFs, bePanel.beValFs = beLblFs, beValFs

    -- GAK net comparison visual gauge bar
    local gaugeTrack = _G.CreateFrame("Frame", nil, bePanel)
    gaugeTrack:SetSize(96, 6)
    gaugeTrack:SetPoint("TOPLEFT", bePanel, "TOPLEFT", 6, -38)
    gaugeTrack:SetPoint("TOPRIGHT", bePanel, "TOPRIGHT", -6, -38)
    local gaugeBg = gaugeTrack:CreateTexture(nil, "BACKGROUND", nil, 1)
    gaugeBg:SetAllPoints(gaugeTrack)
    gaugeTrack.bg = gaugeBg
    local gaugeFill = gaugeTrack:CreateTexture(nil, "ARTWORK", nil, 1)
    gaugeFill:SetHeight(6)
    gaugeFill:Hide()
    gaugeTrack.fill = gaugeFill
    local gaugeMidTick = gaugeTrack:CreateTexture(nil, "OVERLAY", nil, 1)
    gaugeMidTick:SetSize(2, 10)
    gaugeMidTick:SetPoint("CENTER", gaugeTrack, "CENTER", 0, 0)
    gaugeTrack.midTick = gaugeMidTick
    local gaugeDot = gaugeTrack:CreateTexture(nil, "OVERLAY", nil, 2)
    gaugeDot:SetSize(8, 8)
    gaugeDot:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    gaugeDot:Hide()
    gaugeTrack.dot = gaugeDot
    bePanel.gaugeTrack = gaugeTrack

    local gaugeDeltaFs = H.makeFS(bePanel, 9, "semibold", "CENTER")
    gaugeDeltaFs:SetPoint("TOPLEFT", bePanel, "TOPLEFT", 4, -49)
    gaugeDeltaFs:SetPoint("TOPRIGHT", bePanel, "TOPRIGHT", -4, -49)
    bePanel.gaugeDeltaFs = gaugeDeltaFs

    -- Mini 24H / 7D toggle inside Break-Even panel bottom
    card.focusTfBtns = {}
    for idx, spec in ipairs(C.FOCUS_TFS) do
        local tb = H.makeBtn(bePanel, spec.label, 44, 17, "secondary", function()
            view._focusTimeframe = spec.key
            Render.paintInsightCard(view)
        end, { fontSize = 9, radius = 5 })
        if idx == 1 then
            tb:SetPoint("BOTTOMLEFT", bePanel, "BOTTOMLEFT", 6, 4)
        else
            tb:SetPoint("BOTTOMRIGHT", bePanel, "BOTTOMRIGHT", -6, 4)
        end
        card.focusTfBtns[spec.key] = tb
    end

    -- Left/Center Mini Smooth Glowing Price Curve Plot
    local fPlot = _G.CreateFrame("Frame", nil, fp)
    fPlot:SetPoint("TOPLEFT", fp, "TOPLEFT", 12, -30)
    fPlot:SetPoint("BOTTOMRIGHT", bePanel, "BOTTOMLEFT", -8, 12)
    local fBg = fPlot:CreateTexture(nil, "BACKGROUND", nil, -2)
    fBg:SetAllPoints(fPlot)
    fPlot.bg = fBg

    fPlot.gridLines = {}
    for i = 1, 3 do
        local gl = fPlot:CreateTexture(nil, "BORDER", nil, 0)
        gl:SetHeight(1)
        gl:Hide()
        fPlot.gridLines[i] = gl
    end

    fPlot.fillStrips = {}
    for i = 1, C.FOCUS_MAX_STRIPS do
        local st = fPlot:CreateTexture(nil, "BACKGROUND", nil, 1)
        st:Hide()
        fPlot.fillStrips[i] = st
    end

    fPlot.glowSegs = {}
    fPlot.curveSegs = {}
    local canLine = (type(fPlot.CreateLine) == "function")
    for i = 1, C.FOCUS_MAX_SEGS do
        local gs = canLine and fPlot:CreateLine(nil, "ARTWORK", nil, 1) or fPlot:CreateTexture(nil, "ARTWORK", nil, 1)
        gs._isLine = canLine
        gs:Hide()
        fPlot.glowSegs[i] = gs

        local cs = canLine and fPlot:CreateLine(nil, "ARTWORK", nil, 2) or fPlot:CreateTexture(nil, "ARTWORK", nil, 2)
        cs._isLine = canLine
        cs:Hide()
        fPlot.curveSegs[i] = cs
    end

    -- Single-point resting indicator for focus plot (reused when nPts == 1; 0 redraw allocs)
    local fSingleHalo = fPlot:CreateTexture(nil, "ARTWORK", nil, 1)
    fSingleHalo:SetSize(12, 12)
    fSingleHalo:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    fSingleHalo:Hide()
    fPlot.singleHalo = fSingleHalo

    local fSingleDot = fPlot:CreateTexture(nil, "ARTWORK", nil, 2)
    fSingleDot:SetSize(6, 6)
    fSingleDot:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    fSingleDot:Hide()
    fPlot.singleDot = fSingleDot

    -- Horizontal GAK reference line + inline tag
    local beLine = fPlot:CreateTexture(nil, "OVERLAY", nil, 1)
    beLine:SetHeight(1)
    beLine:Hide()
    fPlot.beLine = beLine
    fPlot.gakLine = beLine

    local beTagFs = H.makeFS(fPlot, 8.5, "semibold", "RIGHT")
    beTagFs:Hide()
    fPlot.beTagFs = beTagFs
    fPlot.gakTagFs = beTagFs

    local fHoverLine = fPlot:CreateTexture(nil, "OVERLAY", nil, 2)
    fHoverLine:SetWidth(1)
    fHoverLine:Hide()
    fPlot.hoverLine = fHoverLine

    local fHoverHalo = fPlot:CreateTexture(nil, "OVERLAY", nil, 3)
    fHoverHalo:SetSize(14, 14)
    fHoverHalo:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    fHoverHalo:Hide()
    fPlot.hoverHalo = fHoverHalo

    local fHoverDot = fPlot:CreateTexture(nil, "OVERLAY", nil, 4)
    fHoverDot:SetSize(6, 6)
    fHoverDot:SetTexture((ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill) or CIRCLE_FILL_TEX)
    fHoverDot:Hide()
    fPlot.hoverDot = fHoverDot

    fPlot.hits = {}
    for i = 1, C.FOCUS_MAX_HITS do
        local h = _G.CreateFrame("Frame", nil, fPlot)
        h:EnableMouse(true)
        if h.SetMouseClickEnabled then h:SetMouseClickEnabled(false) end
        h:SetScript("OnEnter", function(self)
            if self._pt then Render.showFocusHover(view, self._pt, self._px, self._py, self._col) end
        end)
        h:SetScript("OnLeave", function()
            Render.hideFocusHover(view)
        end)
        h:Hide()
        fPlot.hits[i] = h
    end

    local fXStart = H.makeFS(fp, 9, "regular", "LEFT")
    fXStart:SetPoint("TOPLEFT", fPlot, "BOTTOMLEFT", 0, -2)
    local fXEnd = H.makeFS(fp, 9, "regular", "RIGHT")
    fXEnd:SetPoint("TOPRIGHT", fPlot, "BOTTOMRIGHT", 0, -2)
    fPlot.xStartFs, fPlot.xEndFs = fXStart, fXEnd

    local fEmptyFs = H.makeFS(fPlot, 10, "regular", "CENTER")
    fEmptyFs:SetPoint("CENTER", fPlot, "CENTER", 0, 0)
    fEmptyFs:SetText("No AH price history for this item yet.")
    fEmptyFs:Hide()
    fPlot.emptyFs = fEmptyFs

    card.focusPlot = fPlot
    view.insightCard = card
    return card
end

function Builders.holdingsSection(view)
    local card = H.makeBaronCard(view, "glass_r10", "cardBg", "border")

    -- Header Row 1: Holdings count left + Open/All/Closed pills right
    local countFs = H.makeFS(card, 11, "bold", "LEFT")
    countFs:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
    countFs:SetText("HOLDINGS (0)")
    card.countFs = countFs

    local statusTrack = _G.CreateFrame("Frame", nil, card)
    statusTrack:SetSize(156, 22)
    statusTrack:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -7)
    if ns.Theme and ns.Theme.NineApple then
        statusTrack._bgSurf = ns.Theme.NineApple(statusTrack, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    card.statusTrack = statusTrack
    card.statusBtns = {}
    for idx, spec in ipairs(C.STATUS_TABS) do
        local b = H.makeBtn(statusTrack, spec.label, 49, 18, "secondary", function()
            local M = ns.StockPortfolioModel
            if not M then return end
            M.GetStore(view._econ).statusFilter = spec.key
            view._scrollOffset = 0
            Render.paintHoldings(view)
        end, { fontSize = 9.5, radius = 6 })
        b:SetPoint("LEFT", statusTrack, "LEFT", 3 + (idx - 1) * 51, 0)
        card.statusBtns[spec.key] = b
    end
    countFs:SetPoint("RIGHT", statusTrack, "LEFT", -6, 0)

    -- Header Row 2: Active Profit Period Tag + Sort cycle + Asc/Desc + Reset
    local resetBtn = H.makeBtn(card, "Reset", 46, 22, "secondary", function()
        view._resetFilters()
    end, { fontSize = 9.5, radius = 6 })
    resetBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -33)
    H.hookTooltip(resetBtn, function(self)
        H.openItemTooltip(self, nil, "Reset Filters", {
            "Resets status filter (Open), sort order (Value Desc), and main search.",
        })
    end)
    card.resetBtn = resetBtn

    local sortDirBtn = H.makeBtn(card, "v", 24, 22, "secondary", function()
        local M = ns.StockPortfolioModel
        if not M then return end
        local st = M.GetStore(view._econ)
        st.sortAsc = not (st.sortAsc == true)
        view._scrollOffset = 0
        Render.paintHoldings(view)
    end, { fontSize = 10, radius = 6 })
    sortDirBtn:SetPoint("RIGHT", resetBtn, "LEFT", -3, 0)
    H.hookTooltip(sortDirBtn, function(self)
        H.openItemTooltip(self, nil, "Sort Direction", {
            "Toggle ascending (^) / descending (v) sort order.",
        })
    end)
    card.sortDirBtn = sortDirBtn

    local sortBtn = H.makeBtn(card, "Value", 82, 22, "secondary", function()
        local M = ns.StockPortfolioModel
        if not M then return end
        local st = M.GetStore(view._econ)
        local nxt = H.nextSortKey(st.sortCol)
        st.sortCol = nxt
        st.sortAsc = (nxt == "name")
        view._scrollOffset = 0
        Render.paintHoldings(view)
    end, { fontSize = 9.5, radius = 6 })
    sortBtn:SetPoint("RIGHT", sortDirBtn, "LEFT", -3, 0)
    H.hookTooltip(sortBtn, function(self)
        H.openItemTooltip(self, nil, "Sort Holdings", {
            "Click to cycle: Value -> Profit (24H / All time) -> Avg Cost -> Name.",
        })
    end)
    card.sortBtn = sortBtn

    local periodTagFs = H.makeFS(card, 9.5, "semibold", "LEFT")
    periodTagFs:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -37)
    periodTagFs:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
    periodTagFs:SetText("24H Profit")
    card.periodTagFs = periodTagFs

    local hdrSep = card:CreateTexture(nil, "BORDER", nil, 1)
    hdrSep:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -60)
    hdrSep:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -60)
    hdrSep:SetHeight(1)
    card.hdrSep = hdrSep

    -- List viewport + pooled vertical card rows + real interactive draggable scrollbar
    local listFrame = _G.CreateFrame("Frame", nil, card)
    listFrame:SetHeight(360)
    listFrame:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -66)
    listFrame:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 8)
    if listFrame.SetClipsChildren then listFrame:SetClipsChildren(true) end
    card.listFrame = listFrame

    local scrollbar = H.createScrollbar(listFrame, {
        rightInset = 0,
        wheelTarget = listFrame,
        onChange = function(nextOff)
            if nextOff ~= (view._scrollOffset or 0) then
                view._scrollOffset = nextOff
                Render.paintRowsOnly(view)
            end
        end,
    })
    card.scrollbar = scrollbar
    card.scrollTrack = scrollbar.track
    card.scrollThumb = scrollbar.thumb

    local emptyListFs = H.makeFS(listFrame, 11.5, "regular", "CENTER")
    emptyListFs:SetWordWrap(true)
    if emptyListFs.SetMaxLines then emptyListFs:SetMaxLines(2) end
    emptyListFs:SetPoint("LEFT", listFrame, "LEFT", 10, 0)
    emptyListFs:SetPoint("RIGHT", listFrame, "RIGHT", -14, 0)
    emptyListFs:SetText("No holdings match the active filter.")
    emptyListFs:Hide()
    card.emptyListFs = emptyListFs

    card.rows = {}
    for i = 1, C.POOL_ROWS do
        local row = _G.CreateFrame("Button", nil, listFrame)
        row:SetHeight(C.ROW_H)
        row:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 0, -((i - 1) * (C.ROW_H + C.ROW_GAP)))
        row:SetPoint("TOPRIGHT", listFrame, "TOPRIGHT", -14, -((i - 1) * (C.ROW_H + C.ROW_GAP)))
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        if ns.Theme and type(ns.Theme.NineApple) == "function" then
            row._bgSurf = ns.Theme.NineApple(row, "glass_r8", "cardAltBg", "border", { noSpecular = true })
        end
        row.hoverFrame = H.makeRoundedHover(row, "glass_r8")

        local activeBg = row:CreateTexture(nil, "BACKGROUND", nil, 2)
        activeBg:SetAllPoints(row)
        activeBg:Hide()
        row.activeBg = activeBg
        row.activeEdges = H.makeFourEdges(row, "OVERLAY", 2, 1.5)

        -- Left 30x30 Icon + Quality Border
        local iconBox = _G.CreateFrame("Frame", nil, row)
        iconBox:SetSize(32, 32)
        iconBox:SetPoint("LEFT", row, "LEFT", 7, 0)
        local icon = iconBox:CreateTexture(nil, "ARTWORK", nil, 1)
        icon:SetSize(30, 30)
        icon:SetPoint("CENTER", iconBox, "CENTER", 0, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.iconBox = iconBox
        row.iconTex = icon
        row.iconBorder = H.makeFourEdges(iconBox, "OVERLAY", 1, 1)

        -- Right column: Line 1 Bold Stock Value, Line 2 Total P/L, Line 3 Day +/-
        local valTop = H.makeFS(row, 11.5, "bold", "RIGHT")
        valTop:SetSize(112, 15)
        valTop:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -5)
        row.valTop = valTop

        local plTop = H.makeFS(row, 10, "semibold", "RIGHT")
        plTop:SetSize(132, 14)
        plTop:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -21)
        row.plTop = plTop

        local dayTop = H.makeFS(row, 9.5, "semibold", "RIGHT")
        dayTop:SetSize(120, 14)
        dayTop:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 4)
        dayTop:Hide()
        row.dayTop = dayTop

        -- Left text column: Line 1 Item Name, Line 2 AH x Qty, Line 3 Clickable Avg Cost Pill
        local nameFs = H.makeFS(row, 11.5, "semibold", "LEFT")
        nameFs:SetPoint("TOPLEFT", iconBox, "TOPRIGHT", 8, 6)
        nameFs:SetPoint("RIGHT", valTop, "LEFT", -6, 0)
        nameFs:SetHeight(15)
        row.nameFs = nameFs

        local subFs = H.makeFS(row, 9.5, "regular", "LEFT")
        subFs:SetPoint("TOPLEFT", nameFs, "BOTTOMLEFT", 0, -1)
        subFs:SetPoint("RIGHT", plTop, "LEFT", -6, 0)
        subFs:SetHeight(14)
        row.subFs = subFs

        local gakBtn = _G.CreateFrame("Button", nil, row)
        gakBtn:SetHeight(15)
        gakBtn:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 47, 4)
        gakBtn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        local gakPillBg = gakBtn:CreateTexture(nil, "BACKGROUND", nil, 1)
        gakPillBg:SetAllPoints(gakBtn)
        gakBtn.bg = gakPillBg
        local gakBot = H.makeFS(gakBtn, 9, "semibold", "LEFT")
        gakBot:SetPoint("LEFT", gakBtn, "LEFT", 4, 0)
        gakBot:SetPoint("RIGHT", gakBtn, "RIGHT", -4, 0)
        gakBtn:SetScript("OnClick", function(self)
            local r = self:GetParent() and self:GetParent()._row
            if r then view._openGakModal(r) end
        end)
        gakBtn:SetScript("OnEnter", function(self)
            local parentRow = self:GetParent()
            if parentRow and parentRow.hoverFrame then
                parentRow.hoverFrame:SetAlpha(0.80)
                parentRow.hoverFrame:Show()
            end
            local r = parentRow and parentRow._row
            if not r then return end
            local gakTxt = (r.gak ~= nil)
                and ((r.gak == 0) and "0g (Farmed / Looted)" or H.fmtMoney(r.gak))
                or "Unset"
            local cutPct = H.cutPctInt(H.activeCutRate(view, r))
            H.openItemTooltip(self, nil, "Avg Cost (Average Buy Price)", {
                "Avg Cost: " .. gakTxt,
                "Source: " .. tostring(r.gakSource or "none"),
                (r.applyAHCut ~= false)
                    and format("%d%% AH sell fee applies when selling (not added to Avg Cost).", cutPct)
                    or "AH fee deduction is OFF (gross sell comparison).",
                "Click pill or Shift-click row to edit manual Avg Cost.",
            })
        end)
        gakBtn:SetScript("OnLeave", function(self)
            local parentRow = self:GetParent()
            if parentRow and parentRow.hoverFrame then
                parentRow.hoverFrame:SetAlpha(0)
                parentRow.hoverFrame:Hide()
            end
            H.hideTooltip()
        end)
        gakBtn:SetScript("OnHide", function(self)
            local parentRow = self:GetParent()
            if parentRow and parentRow.hoverFrame then
                parentRow.hoverFrame:SetAlpha(0)
                parentRow.hoverFrame:Hide()
            end
            H.hideTooltip()
        end)
        scrollbar:BindWheel(gakBtn)
        row.gakBtn = gakBtn
        row.gakBot = gakBot

        row:SetScript("OnClick", function(self, btnName)
            local r = self._row
            if not r then return end
            if btnName == "RightButton" then
                Render.openRowMenu(view, self, r)
                return
            end
            if H.isShiftDown() then
                view._openGakModal(r)
                return
            end
            Render.selectRow(view, r.itemID)
        end)
        row:SetScript("OnEnter", function(self)
            local r = self._row
            if not r then return end
            local bd = r.breakdown or {}
            local lines = {
                format("Owned: %d (Bags %d | Bank %d | Mail %d | Transit %d | AH %d | Guild %d)",
                    r.qty or 0, bd.bags or 0, bd.bank or 0, bd.mail or 0, bd.inTransit or 0, bd.ah or 0, bd.guild or 0),
                format("Current AH Unit: %s  |  Gross Value: %s", H.fmtMoney(r.ahUnit), H.fmtMoney(r.grossValue)),
            }
            if r.applyAHCut ~= false then
                local cutPct = H.cutPctInt(H.activeCutRate(view, r))
                lines[#lines + 1] = format("Net After %d%% AH Fee: %s (-%s fee)", cutPct, H.fmtMoney(r.netValue), H.fmtMoney(r.ahFeeTotal))
            end
            if r.dayDelta ~= nil then
                lines[#lines + 1] = format("24H Profit: %s (%s)", H.fmtMoney(r.dayDelta, true), H.fmtPct(r.dayDeltaPct, true))
            end
            if r.gak ~= nil then
                if r.gak == 0 then
                    lines[#lines + 1] = format("Avg Cost (%s): 0g (Farmed / Looted)", tostring(r.gakSource))
                    if r.totalPL ~= nil then
                        lines[#lines + 1] = format("All-Time Profit: %s (Farmed)", H.fmtMoney(r.totalPL, true))
                    end
                else
                    lines[#lines + 1] = format("Avg Cost (%s): %s", tostring(r.gakSource), H.fmtMoney(r.gak))
                    lines[#lines + 1] = format("All-Time Profit: %s (%s)", H.fmtMoney(r.totalPL, true), H.fmtPct(r.totalPLPct, true))
                end
            else
                lines[#lines + 1] = "Avg Cost: Not set (click Avg Cost pill or Shift-click row to set buy cost)"
            end
            if not r.isOpen and r.realizedProfit ~= nil then
                lines[#lines + 1] = format("Ledger Realized Profit: %s", H.fmtMoney(r.realizedProfit, true))
            end
            lines[#lines + 1] = "Click: Focus Curve  |  Shift-Click: Edit Avg Cost  |  Right-Click: Actions"
            H.openItemTooltip(self, r.itemID, r.name, lines)
        end)
        row:SetScript("OnLeave", H.hideTooltip)
        row:SetScript("OnHide", function(self)
            if self.hoverFrame then
                self.hoverFrame:SetAlpha(0)
                self.hoverFrame:Hide()
            end
            H.hideTooltip()
        end)
        scrollbar:BindWheel(row)
        H.attachHoverPress(row, row.hoverFrame, 0.80, icon)
        row:Hide()
        card.rows[i] = row
    end

    view.holdingsCard = card
    return card
end

function Builders.pickerModal(view)
    local parent = view:GetParent() or view
    local modal = _G.CreateFrame("Frame", "MerchantMasterStockPickerModal", parent)
    modal:SetSize(560, 470)
    modal:SetPoint("CENTER", parent, "CENTER", 0, 0)
    modal:SetFrameStrata("DIALOG")
    modal:SetFrameLevel(80)
    modal:EnableMouse(true)
    if modal.SetClampedToScreen then modal:SetClampedToScreen(true) end
    if modal.SetMovable then modal:SetMovable(true) end
    if modal.RegisterForDrag then modal:RegisterForDrag("LeftButton") end
    if modal.SetScript then
        modal:SetScript("OnDragStart", function(self) if self.StartMoving then self:StartMoving() end end)
        modal:SetScript("OnDragStop", function(self) if self.StopMovingOrSizing then self:StopMovingOrSizing() end end)
    end
    H.bindEscapeClose(modal)

    if ns.Theme and ns.Theme.NineApple then
        modal._bgSurf = ns.Theme.NineApple(modal, "glass_r12", "cardBg", "borderStrong", { noSpecular = true })
    end
    modal._skinTile = modal:CreateTexture(nil, "BACKGROUND", nil, 1)
    modal._skinTile:SetAllPoints(modal)
    modal._skinTile:Hide()
    modal._skinEdges = {}
    for i = 1, 4 do
        local e = modal:CreateTexture(nil, "BORDER", nil, 2)
        e:SetSize(1, 1)
        e:Hide()
        modal._skinEdges[i] = e
    end
    modal._skinEdges[1]:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1); modal._skinEdges[1]:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1)
    modal._skinEdges[2]:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 1, 1); modal._skinEdges[2]:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -1, 1)
    modal._skinEdges[3]:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1); modal._skinEdges[3]:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 1, 1)
    modal._skinEdges[4]:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1); modal._skinEdges[4]:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -1, 1)

    local titleFs = H.makeFS(modal, 14, "bold", "LEFT")
    titleFs:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -12)
    titleFs:SetText("Select Investments from Portfolio")
    modal.titleFs = titleFs

    local closeBtn = H.makeBtn(modal, "x", 24, 24, "ghost", function() modal:Hide() end, { fontSize = 12, radius = 6 })
    closeBtn:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -10, -10)
    modal.closeBtn = closeBtn

    local subFs = H.makeFS(modal, 11, "regular", "LEFT")
    subFs:SetPoint("TOPLEFT", titleFs, "BOTTOMLEFT", 0, -2)
    subFs:SetText("Pick items from your bags, bank, mail, AH lots, or Watchlist to track as stocks.")
    modal.subFs = subFs

    local scopeTrack = _G.CreateFrame("Frame", nil, modal)
    scopeTrack:SetSize(6 + #C.PICKER_TABS * 88 + (#C.PICKER_TABS - 1) * 2, 24)
    scopeTrack:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -47)
    if ns.Theme and ns.Theme.NineApple then
        scopeTrack._bgSurf = ns.Theme.NineApple(scopeTrack, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    modal.scopeTrack = scopeTrack
    modal.scopeBtns = {}
    for idx, tab in ipairs(C.PICKER_TABS) do
        local b = H.makeBtn(scopeTrack, tab.label, 88, 20, "secondary", function()
            view._pickerScope = tab.key
            view._pickerOffset = 0
            Render.rebuildPickerCandidates(view, false)
            Render.paintPickerRowsOnly(view)
        end, { fontSize = 10.5, radius = 6 })
        b:SetPoint("LEFT", scopeTrack, "LEFT", 3 + (idx - 1) * 90, 0)
        modal.scopeBtns[tab.key] = b
    end

    local pSearch = _G.CreateFrame("EditBox", "MerchantMasterStockPickerSearchBox", modal, "InputBoxTemplate")
    pSearch:SetHeight(22)
    pSearch:SetPoint("TOPLEFT", scopeTrack, "TOPRIGHT", 6, -1)
    pSearch:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -16, -48)
    if pSearch.SetAutoFocus then pSearch:SetAutoFocus(false) end
    if ns.Theme and type(ns.Theme.StyleEditBox) == "function" then
        ns.Theme.StyleEditBox(pSearch, { pill = false, border = true, fontSize = 11, leftInset = 8, rightInset = 24 })
    end
    local pSearchPh = H.makeFS(pSearch, 10.5, "regular", "LEFT")
    pSearchPh:SetPoint("LEFT", pSearch, "LEFT", 9, 0)
    pSearchPh:SetPoint("RIGHT", pSearch, "RIGHT", -22, 0)
    pSearchPh:SetText("Search item name...")
    local pSearchClear = H.makeBtn(pSearch, "x", 18, 18, "ghost", function()
        view._pickerSearch = ""
        modal._suppressSearch = true
        pSearch:SetText("")
        modal._suppressSearch = false
        view._pickerOffset = 0
        if pSearch.ClearFocus then pSearch:ClearFocus() end
        Render.filterPickerCandidates(view)
        Render.paintPickerRowsOnly(view)
    end, { fontSize = 10, radius = 6 })
    pSearchClear:SetPoint("RIGHT", pSearch, "RIGHT", -2, 0)
    pSearchClear:Hide()

    pSearch:SetScript("OnTextChanged", function(self)
        if modal._suppressSearch then return end
        local ok, txt = pcall(self.GetText, self)
        if not ok or H.isSecret(txt) then return end
        local nextQ = tostring(txt or "")
        if nextQ ~= (view._pickerSearch or "") then
            view._pickerSearch = nextQ
            view._pickerOffset = 0
            Render.filterPickerCandidates(view)
            Render.paintPickerRowsOnly(view)
        end
    end)
    pSearch:SetScript("OnEscapePressed", function(self)
        if (view._pickerSearch or "") ~= "" then pSearchClear:Click("LeftButton") end
        if self.ClearFocus then self:ClearFocus() end
    end)
    modal.searchBox = pSearch
    modal.searchPh = pSearchPh
    modal.searchClear = pSearchClear

    local listArea = _G.CreateFrame("Frame", nil, modal)
    listArea:SetHeight(C.PICKER_ROWS * C.PICKER_ROW_H)
    listArea:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -78)
    listArea:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -16, 46)
    if listArea.SetClipsChildren then listArea:SetClipsChildren(true) end
    modal.listArea = listArea

    local scrollbar = H.createScrollbar(listArea, {
        rightInset = 0,
        wheelTarget = listArea,
        onChange = function(nextOff)
            if nextOff ~= (view._pickerOffset or 0) then
                view._pickerOffset = nextOff
                Render.paintPickerRowsOnly(view)
            end
        end,
    })
    modal.scrollbar = scrollbar
    modal.scrollTrack = scrollbar.track
    modal.scrollThumb = scrollbar.thumb

    local pEmptyFs = H.makeFS(listArea, 12, "regular", "CENTER")
    pEmptyFs:SetPoint("CENTER", listArea, "CENTER", 0, 0)
    pEmptyFs:SetWidth(420)
    pEmptyFs:SetText("No matching items found in this scope.")
    pEmptyFs:Hide()
    modal.emptyFs = pEmptyFs

    local function toggleCandidate(cand)
        if not (cand and ns.StockPortfolioModel) then return end
        local nextOn = ns.StockPortfolioModel.ToggleTracked(cand.itemID, view._econ)
        cand.tracked = nextOn
        -- Keep any other cached scopes in sync in O(1) without rescanning Inventory/Watchlist
        local econPrefix = tostring(view._econ or "")
        local cache = view._pickerRawCache or {}
        for _, rawList in pairs(cache) do
            for _, item in ipairs(rawList) do
                if item.itemID == cand.itemID then
                    item.tracked = nextOn
                end
            end
        end
        if nextOn then
            local portKey = econPrefix .. "|portfolio"
            local portList = cache[portKey]
            if type(portList) == "table" then
                local found = false
                for _, item in ipairs(portList) do
                    if item.itemID == cand.itemID then found = true; break end
                end
                if not found then
                    if cand.nameLower == nil then
                        cand.nameLower = strlower(tostring(cand.name or ""))
                    end
                    for pi = 1, #portList do
                        local pItem = portList[pi]
                        if pItem.nameLower == nil then
                            pItem.nameLower = strlower(tostring(pItem.name or ""))
                        end
                    end
                    portList[#portList + 1] = cand
                    table.sort(portList, function(a, b)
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
                end
            end
        end
        if (view._pickerScope or "portfolio") ~= "tracked" and view._pickerRawCache then
            view._pickerRawCache[econPrefix .. "|tracked"] = nil
        end
        Render.paintPickerRowsOnly(view)
        SP.Refresh(view._ctx, { skipPickerRepaint = true })
    end

    modal.rows = {}
    for i = 1, C.PICKER_ROWS do
        local r = _G.CreateFrame("Button", nil, listArea)
        r:SetHeight(C.PICKER_ROW_H)
        r:SetPoint("TOPLEFT", listArea, "TOPLEFT", 0, -((i - 1) * C.PICKER_ROW_H))
        r:SetPoint("TOPRIGHT", listArea, "TOPRIGHT", -14, -((i - 1) * C.PICKER_ROW_H))
        if ns.Theme and ns.Theme.NineApple then
            r._bgSurf = ns.Theme.NineApple(r, "glass_r8", "cardAltBg", "border", { noSpecular = true })
        end
        r.hoverFrame = H.makeRoundedHover(r, "glass_r8")

        local checkBadge = H.makeBtn(r, "[ ]", 28, 22, "secondary", function(self)
            toggleCandidate(self:GetParent() and self:GetParent()._cand)
        end, { fontSize = 10.5, radius = 6 })
        checkBadge:SetPoint("LEFT", r, "LEFT", 6, 0)
        scrollbar:BindWheel(checkBadge)
        r.checkBadge = checkBadge

        local ic = r:CreateTexture(nil, "ARTWORK", nil, 1)
        ic:SetSize(22, 22)
        ic:SetPoint("LEFT", checkBadge, "RIGHT", 8, 0)
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.iconTex = ic

        local valFs = H.makeFS(r, 11, "semibold", "RIGHT")
        valFs:SetSize(112, 16)
        valFs:SetPoint("RIGHT", r, "RIGHT", -8, 0)
        r.valFs = valFs

        local qtyFs = H.makeFS(r, 10.5, "regular", "RIGHT")
        qtyFs:SetSize(74, 16)
        qtyFs:SetPoint("RIGHT", valFs, "LEFT", -8, 0)
        r.qtyFs = qtyFs

        local nameFs = H.makeFS(r, 11.5, "semibold", "LEFT")
        nameFs:SetPoint("LEFT", ic, "RIGHT", 8, 0)
        nameFs:SetPoint("RIGHT", qtyFs, "LEFT", -8, 0)
        r.nameFs = nameFs

        r:SetScript("OnClick", function(self)
            toggleCandidate(self._cand)
        end)
        scrollbar:BindWheel(r)
        H.attachHoverPress(r, r.hoverFrame, 0.80, ic)
        r:Hide()
        modal.rows[i] = r
    end

    local countFs = H.makeFS(modal, 11, "semibold", "LEFT")
    countFs:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 16, 15)
    modal.countFs = countFs

    local rangeFs = H.makeFS(modal, 10.5, "regular", "RIGHT")
    rangeFs:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -122, 15)
    rangeFs:SetPoint("LEFT", countFs, "RIGHT", 10, 0)
    modal.rangeFs = rangeFs

    local doneBtn = H.makeBtn(modal, "Done", 96, 26, "primary", function()
        modal:Hide()
    end, { fontSize = 11.5, radius = 8 })
    doneBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -16, 10)
    modal.doneBtn = doneBtn

    modal:Hide()
    view.pickerModal = modal
    return modal
end

function Builders.gakModal(view)
    local parent = view:GetParent() or view
    local modal = _G.CreateFrame("Frame", "MerchantMasterStockGakModal", parent)
    modal:SetSize(412, 178)
    modal:SetPoint("CENTER", parent, "CENTER", 0, 20)
    modal:SetFrameStrata("FULLSCREEN_DIALOG")
    modal:SetFrameLevel(90)
    modal:EnableMouse(true)
    if modal.SetClampedToScreen then modal:SetClampedToScreen(true) end
    H.bindEscapeClose(modal)

    if ns.Theme and ns.Theme.NineApple then
        modal._bgSurf = ns.Theme.NineApple(modal, "glass_r12", "cardBg", "borderStrong", { noSpecular = true })
    end
    modal._skinTile = modal:CreateTexture(nil, "BACKGROUND", nil, 1)
    modal._skinTile:SetAllPoints(modal)
    modal._skinTile:Hide()
    modal._skinEdges = {}
    for i = 1, 4 do
        local e = modal:CreateTexture(nil, "BORDER", nil, 2)
        e:SetSize(1, 1)
        e:Hide()
        modal._skinEdges[i] = e
    end
    modal._skinEdges[1]:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1); modal._skinEdges[1]:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1)
    modal._skinEdges[2]:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 1, 1); modal._skinEdges[2]:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -1, 1)
    modal._skinEdges[3]:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1); modal._skinEdges[3]:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 1, 1)
    modal._skinEdges[4]:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1); modal._skinEdges[4]:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -1, 1)

    local titleFs = H.makeFS(modal, 13, "bold", "LEFT")
    titleFs:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -12)
    titleFs:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -40, -12)
    titleFs:SetText("Edit Avg Cost (Average Buy Price)")
    modal.titleFs = titleFs

    local closeBtn = H.makeBtn(modal, "x", 22, 22, "ghost", function() modal:Hide() end, { fontSize = 11, radius = 6 })
    closeBtn:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -10, -10)

    local itemFs = H.makeFS(modal, 12, "semibold", "LEFT")
    itemFs:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -34)
    itemFs:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -16, -34)
    modal.itemFs = itemFs

    local helpFs = H.makeFS(modal, 10, "regular", "LEFT")
    helpFs:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -54)
    helpFs:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -16, -54)
    helpFs:SetText("Enter buy cost per unit (e.g. 12g 50s, 4.5g, 0g, or 50000):")
    modal.helpFs = helpFs

    local input = _G.CreateFrame("EditBox", "MerchantMasterStockGakInput", modal, "InputBoxTemplate")
    input:SetHeight(24)
    input:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -74)
    input:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -16, -74)
    if input.SetAutoFocus then input:SetAutoFocus(false) end
    if ns.Theme and type(ns.Theme.StyleEditBox) == "function" then
        ns.Theme.StyleEditBox(input, { pill = false, border = true, fontSize = 11.5, leftInset = 8, rightInset = 8 })
    end
    modal.input = input

    local previewFs = H.makeFS(modal, 11, "semibold", "LEFT")
    previewFs:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -106)
    previewFs:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -16, -106)
    modal.previewFs = previewFs

    local function syncPreview()
        local M = ns.StockPortfolioModel
        if not M then return end
        local ok, raw = pcall(input.GetText, input)
        local copper = (ok and not H.isSecret(raw)) and M.ParseCopperInput(raw) or nil
        local st = M.GetStore(view._econ)
        local cut = (st.applyAHCut ~= false)
        if copper ~= nil then
            local msg = (copper == 0) and "Avg Cost: 0g (Farmed)" or format("Avg Cost: %s", H.fmtMoneyPlain(copper))
            local row = modal._row
            local ahUnit = row and row.ahUnit
            if ahUnit and ahUnit > 0 then
                local cutRate = H.activeCutRate(view, row)
                local mult = cut and (1.0 - cutRate) or 1.0
                local netUnit = floor(ahUnit * mult + 0.5)
                local diff = netUnit - copper
                if copper > 0 then
                    local pct = (diff / copper) * 100
                    msg = msg .. format("  |  Net P/L/ea: %s (%s)", H.fmtMoneyShort(diff, true), H.fmtPct(pct, true, 1))
                else
                    msg = msg .. format("  |  Net/ea: %s (100%%)", H.fmtMoneyShort(diff, true))
                end
            end
            previewFs:SetText(msg)
        else
            previewFs:SetText("Enter a valid amount (or 0g for farmed), or click Use Auto.")
        end
    end

    input:SetScript("OnTextChanged", function()
        if not modal._suppress then syncPreview() end
    end)

    local saveBtn = H.makeBtn(modal, "Save Cost", 88, 26, "primary", function()
        local M = ns.StockPortfolioModel
        if not (M and modal._itemID) then return end
        local ok, raw = pcall(input.GetText, input)
        local copper = (ok and not H.isSecret(raw)) and M.ParseCopperInput(raw) or nil
        if copper ~= nil then
            M.SetManualGAK(modal._itemID, copper, view._econ)
            modal:Hide()
            SP.Refresh(view._ctx)
        else
            previewFs:SetText("Invalid price format. Try 12g 50s, 0g, or 15000.")
        end
    end, { fontSize = 11 })
    saveBtn:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 16, 12)
    input:SetScript("OnEnterPressed", function() saveBtn:Click("LeftButton") end)
    input:SetScript("OnEscapePressed", function() modal:Hide() end)

    local zeroBtn = H.makeBtn(modal, "Farmed (0g)", 94, 26, "secondary", function()
        local M = ns.StockPortfolioModel
        if not (M and modal._itemID) then return end
        M.SetManualGAK(modal._itemID, 0, view._econ)
        modal:Hide()
        SP.Refresh(view._ctx)
    end, { fontSize = 11 })
    zeroBtn:SetPoint("LEFT", saveBtn, "RIGHT", 6, 0)

    local autoBtn = H.makeBtn(modal, "Use Auto", 78, 26, "secondary", function()
        local M = ns.StockPortfolioModel
        if not (M and modal._itemID) then return end
        M.SetManualGAK(modal._itemID, nil, view._econ)
        modal:Hide()
        SP.Refresh(view._ctx)
    end, { fontSize = 11 })
    autoBtn:SetPoint("LEFT", zeroBtn, "RIGHT", 6, 0)

    local cancelBtn = H.makeBtn(modal, "Cancel", 72, 26, "secondary", function() modal:Hide() end, { fontSize = 11 })
    cancelBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -16, 12)

    modal._syncPreview = syncPreview
    modal.saveBtn, modal.zeroBtn, modal.autoBtn, modal.cancelBtn = saveBtn, zeroBtn, autoBtn, cancelBtn
    modal:Hide()
    view.gakModal = modal
    return modal
end

---------------------------------------------------------------------------------------------------
-- Rendering & Zero-Lag Interactions
---------------------------------------------------------------------------------------------------
function Render.findSelectedRow(view)
    local selID = view and view._selectedItemID
    if not (selID and view._snapshot and view._snapshot.rows) then return nil end
    for _, r in ipairs(view._snapshot.rows) do
        if r.itemID == selID then return r end
    end
    return nil
end

function Render.paintRowFocusHighlights(view)
    local hc = view and view.holdingsCard
    if not hc then return end
    local pal = H.getPalette()
    local gold = H.goldInk(pal)
    local selID = view._selectedItemID
    for i = 1, C.POOL_ROWS do
        local rf = hc.rows[i]
        local isSel = (rf and rf._row ~= nil and selID ~= nil and rf._row.itemID == selID)
        if rf and rf.activeBg then
            if isSel then
                rf.activeBg:SetColorTexture(gold[1], gold[2], gold[3], pal.mode == "light" and 0.12 or 0.10)
                rf.activeBg:Show()
            else
                rf.activeBg:Hide()
            end
        end
        if rf and rf.activeEdges then
            H.paintFourEdges(rf.activeEdges, gold, 0.90, isSel)
        end
    end
end

function Render.selectRow(view, itemID)
    if not view then return end
    view._selectedItemID = itemID
    Render.paintRowFocusHighlights(view)
    Render.paintInsightCard(view)
end

function Render.openRowMenu(view, anchorBtn, row)
    local T = ns.Theme
    if not (T and type(T.OpenDropDown) == "function" and ns.StockPortfolioModel) then return end
    local M = ns.StockPortfolioModel
    local opts = {
        { key = "focus",   label = "Focus Stock Curve & Avg Cost" },
        { key = "gak",     label = "Edit Avg Cost (Buy Price)" },
        { key = "gak0",    label = "Set Avg Cost to 0 (Farmed)" },
        { key = "ql",      label = "Open Quick Look" },
        { key = "da",      label = "Open Deep Analysis" },
        { key = "untrack", label = "Remove from Stock Portfolio" },
    }
    T.OpenDropDown(anchorBtn, opts, nil, function(choice)
        if choice == "focus" then
            Render.selectRow(view, row.itemID)
        elseif choice == "gak" then
            view._openGakModal(row)
        elseif choice == "gak0" then
            M.SetManualGAK(row.itemID, 0, view._econ)
            SP.Refresh(view._ctx)
        elseif choice == "ql" and view._ctx and type(view._ctx.openQuickLook) == "function" then
            view._ctx.openQuickLook("item", anchorBtn.data or { itemID = row.itemID, outputItemID = row.itemID, name = row.name, icon = row.icon, unitAH = row.ahUnit }, { owner = anchorBtn })
        elseif choice == "da" and ns.app and type(ns.app.openDeepAnalysis) == "function" then
            ns.app.openDeepAnalysis({ kind = "item", itemID = row.itemID, name = row.name }, { tab = "stock_portfolio" })
        elseif choice == "untrack" then
            M.SetTracked(row.itemID, false, view._econ)
            if view._selectedItemID == row.itemID then view._selectedItemID = nil end
            SP.Refresh(view._ctx)
        end
    end, 210)
end

local function setHoverSegColor(seg, r, g, b, a)
    if not seg then return end
    if seg._isLine then
        H.applySmoothLine(seg, seg._thickness or 2.5, r, g, b, a)
    elseif seg.SetColorTexture then
        seg:SetColorTexture(r, g, b, a)
    end
end

local FUTURE_COL_LIGHT = { 0.60, 0.63, 0.68 }
local FUTURE_COL_DARK  = { 0.50, 0.54, 0.58 }

function Render.showChartHover(view, pt, px, py, col)
    local plot = view.chartCard and view.chartCard.plot
    if not (plot and pt) then return end
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local c = col or H.goldInk(pal)
    local pw = max(120, (plot.GetWidth and plot:GetWidth()) or 400)
    local ph = max(20, (plot.GetHeight and plot:GetHeight()) or 180)
    local M = ns.StockPortfolioModel
    local st = M and M.GetStore(view._econ) or { chartMode = "return" }
    local isRet = (st.chartMode ~= "value")
    local futureCol = isLight and FUTURE_COL_LIGHT or FUTURE_COL_DARK

    if plot.hoverLine then
        plot.hoverLine:SetColorTexture(c[1], c[2], c[3], 0.65)
        plot.hoverLine:ClearAllPoints()
        plot.hoverLine:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", floor(px + 0.5), 0)
        plot.hoverLine:SetPoint("TOPLEFT", plot, "TOPLEFT", floor(px + 0.5), 0)
        plot.hoverLine:Show()
    end
    if plot.hoverHalo then
        plot.hoverHalo:SetVertexColor(c[1], c[2], c[3], 0.28)
        plot.hoverHalo:ClearAllPoints()
        plot.hoverHalo:SetPoint("CENTER", plot, "BOTTOMLEFT", px, py)
        plot.hoverHalo:Show()
    end
    if plot.hoverRing then
        plot.hoverRing:SetVertexColor(1, 1, 1, 0.85)
        plot.hoverRing:ClearAllPoints()
        plot.hoverRing:SetPoint("CENTER", plot, "BOTTOMLEFT", px, py)
        plot.hoverRing:Show()
    end
    if plot.hoverDot then
        plot.hoverDot:SetVertexColor(c[1], c[2], c[3], 1)
        plot.hoverDot:ClearAllPoints()
        plot.hoverDot:SetPoint("CENTER", plot, "BOTTOMLEFT", px, py)
        plot.hoverDot:Show()
    end

    if isRet then
        plot._isFutureDimmed = true
        for _, seg in ipairs(plot.glowSegs or {}) do
            if seg and H.shown(seg) and seg._baseCol then
                local isFut = (seg._midX ~= nil and seg._midX > px)
                if isFut ~= (seg._isFutureDimmed == true) then
                    local sc = isFut and futureCol or seg._baseCol
                    local sa = isFut and 0.06 or (seg._baseAlpha or 0.14)
                    setHoverSegColor(seg, sc[1], sc[2], sc[3], sa)
                    seg._isFutureDimmed = isFut
                end
            end
        end
        for _, seg in ipairs(plot.curveSegs or {}) do
            if seg and H.shown(seg) and seg._baseCol then
                local isFut = (seg._midX ~= nil and seg._midX > px)
                if isFut ~= (seg._isFutureDimmed == true) then
                    local sc = isFut and futureCol or seg._baseCol
                    local sa = isFut and 0.72 or (seg._baseAlpha or 0.98)
                    setHoverSegColor(seg, sc[1], sc[2], sc[3], sa)
                    seg._isFutureDimmed = isFut
                end
            end
        end
        if plot._lastSmoothPts then
            H.updateAreaFillHoverTint(plot, px, futureCol)
        end
    end

    if plot.hoverPillFs and plot.hoverPillBg then
        local pillTxt
        if isRet then
            pillTxt = format("%s  |  Period %s  |  Cum %s",
                tostring(pt.label or ""),
                H.fmtPct(pt.stepReturnDelta or 0, true),
                H.fmtPct(pt.returnPct or 0, true))
        else
            pillTxt = format("%s  %s", tostring(pt.label or ""), H.fmtMoneyShort(pt.value))
        end
        plot.hoverPillFs:SetText(pillTxt)
        H.setTextColor(plot.hoverPillFs, pal.text)
        local tw = (plot.hoverPillFs.GetStringWidth and plot.hoverPillFs:GetStringWidth()) or (#pillTxt * 6)
        local pillW = H.clamp(tw + 10, 40, max(40, pw - 8))
        local pillX = H.clamp(px - pillW * 0.5, 4, max(4, pw - pillW - 4))
        plot.hoverPillBg:ClearAllPoints()
        plot.hoverPillBg:SetPoint("TOPLEFT", plot, "TOPLEFT", pillX, -3)
        plot.hoverPillBg:SetSize(pillW, 16)
        if isLight then
            plot.hoverPillBg:SetColorTexture(0.89, 0.90, 0.94, 0.96)
        else
            plot.hoverPillBg:SetColorTexture(0.03, 0.06, 0.05, 0.88)
        end
        plot.hoverPillBg:Show()
        plot.hoverPillFs:ClearAllPoints()
        plot.hoverPillFs:SetPoint("CENTER", plot.hoverPillBg, "CENTER", 0, 0)
        plot.hoverPillFs:Show()
    end

    local lines
    if isRet then
        lines = {
            "Period Return: " .. H.fmtPct(pt.stepReturnDelta or 0, true) .. " (" .. H.fmtMoney(pt.stepProfitCopper or 0, true) .. ")",
            "Cumulative Return: " .. H.fmtPct(pt.returnPct or 0, true) .. " (" .. H.fmtMoney(pt.profitCopper or 0, true) .. ")",
            "Tracked Stock Value: " .. H.fmtMoney(pt.stockValue or pt.value or 0),
        }
    else
        lines = {
            "Portfolio Value: " .. H.fmtMoney(pt.value or 0),
            "Period Change: " .. H.fmtMoney(pt.stepValueDelta or 0, true),
        }
        if pt.gold ~= nil then
            lines[#lines + 1] = "Cash (Gold): " .. H.fmtMoney(pt.gold or 0)
            lines[#lines + 1] = "Inventory & Stocks: " .. H.fmtMoney(pt.items or 0)
            lines[#lines + 1] = "AH Listed: " .. H.fmtMoney(pt.listed or 0)
        elseif (pt.capitalFlow or 0) ~= 0 then
            lines[#lines + 1] = "Net Capital Added: " .. H.fmtMoney(pt.capitalFlow, true)
        end
    end
    H.openItemTooltip(plot, nil, tostring(pt.rangeLabel or pt.label or ""), lines)
end

function Render.hideChartHover(view)
    local plot = view.chartCard and view.chartCard.plot
    if not plot then return end
    if plot.hoverLine then plot.hoverLine:Hide() end
    if plot.hoverHalo then plot.hoverHalo:Hide() end
    if plot.hoverRing then plot.hoverRing:Hide() end
    if plot.hoverDot then plot.hoverDot:Hide() end
    if plot.hoverPillBg then plot.hoverPillBg:Hide() end
    if plot.hoverPillFs then plot.hoverPillFs:Hide() end
    if plot._isFutureDimmed then
        plot._isFutureDimmed = false
        for _, seg in ipairs(plot.glowSegs or {}) do
            if seg and seg._isFutureDimmed and seg._baseCol then
                local sc = seg._baseCol
                setHoverSegColor(seg, sc[1], sc[2], sc[3], seg._baseAlpha or 0.14)
                seg._isFutureDimmed = false
            end
        end
        for _, seg in ipairs(plot.curveSegs or {}) do
            if seg and seg._isFutureDimmed and seg._baseCol then
                local sc = seg._baseCol
                setHoverSegColor(seg, sc[1], sc[2], sc[3], seg._baseAlpha or 0.98)
                seg._isFutureDimmed = false
            end
        end
        if plot._lastRenderMode == "return" then
            H.updateAreaFillHoverTint(plot, nil, nil)
        end
    end
    H.hideTooltip()
end

function Render.showFocusHover(view, pt, px, py, col)
    local fPlot = view.insightCard and view.insightCard.focusPlot
    if not (fPlot and pt) then return end
    local pal = H.getPalette()
    local c = col or H.goldInk(pal)
    if fPlot.hoverLine then
        fPlot.hoverLine:SetColorTexture(c[1], c[2], c[3], 0.65)
        fPlot.hoverLine:ClearAllPoints()
        fPlot.hoverLine:SetPoint("BOTTOMLEFT", fPlot, "BOTTOMLEFT", floor(px + 0.5), 0)
        fPlot.hoverLine:SetPoint("TOPLEFT", fPlot, "TOPLEFT", floor(px + 0.5), 0)
        fPlot.hoverLine:Show()
    end
    if fPlot.hoverHalo then
        fPlot.hoverHalo:SetVertexColor(c[1], c[2], c[3], 0.30)
        fPlot.hoverHalo:ClearAllPoints()
        fPlot.hoverHalo:SetPoint("CENTER", fPlot, "BOTTOMLEFT", px, py)
        fPlot.hoverHalo:Show()
    end
    if fPlot.hoverDot then
        fPlot.hoverDot:SetVertexColor(c[1], c[2], c[3], 1)
        fPlot.hoverDot:ClearAllPoints()
        fPlot.hoverDot:SetPoint("CENTER", fPlot, "BOTTOMLEFT", px, py)
        fPlot.hoverDot:Show()
    end
    local series = view._focusSeries
    local lines = {
        "AH Unit Price: " .. H.fmtMoney(pt.price),
    }
    if series and series.gak ~= nil then
        lines[#lines + 1] = "Avg Cost: " .. ((series.gak == 0) and "0g (Farmed)" or H.fmtMoney(series.gak))
        if pt.vsGak ~= nil then
            if pt.vsGakPct ~= nil then
                lines[#lines + 1] = "Net vs Cost: " .. H.fmtMoney(pt.vsGak, true) .. " (" .. H.fmtPct(pt.vsGakPct, true) .. ")"
            else
                lines[#lines + 1] = "Net vs Cost: " .. H.fmtMoney(pt.vsGak, true) .. " (Farmed)"
            end
        end
    end
    H.openItemTooltip(fPlot, series and series.itemID, tostring(pt.label or ""), lines)
end

function Render.hideFocusHover(view)
    local fPlot = view.insightCard and view.insightCard.focusPlot
    if not fPlot then return end
    if fPlot.hoverLine then fPlot.hoverLine:Hide() end
    if fPlot.hoverHalo then fPlot.hoverHalo:Hide() end
    if fPlot.hoverDot then fPlot.hoverDot:Hide() end
    H.hideTooltip()
end

function Render.paintHero(view)
    local snap = view._snapshot
    local hero = view.heroCard
    if not (snap and hero) then return end
    local pal = H.getPalette()
    local sum = snap.summary
    local cut = (sum.applyAHCut ~= false)
    local M = ns.StockPortfolioModel
    local st = M and M.GetStore(view._econ) or { overviewPeriod = "24h" }
    local period = (st.overviewPeriod == "all") and "all" or "24h"

    for k, btn in pairs(hero.periodBtns or {}) do
        if btn.SetActive then btn:SetActive(period == k) end
    end

    local valTxt = H.fmtMoneyPlain(sum.totalValue)
    H.applyFont(hero.totalValFs, 20, "bold")
    hero.totalValFs:SetText(valTxt)
    H.setTextColor(hero.totalValFs, H.goldInk(pal))

    if hero.feePill then
        local cutPct = H.cutPctInt(H.activeCutRate(view, sum))
        if hero.feePill.SetText then hero.feePill:SetText(format("%d%% Fee: %s", cutPct, cut and "ON" or "OFF")) end
        if hero.feePill.SetActive then hero.feePill:SetActive(cut) end
    end

    if hero.dayBadge then
        if period == "all" then
            if sum.totalPL ~= nil then
                local badgeText = H.fmtMoneyShort(sum.totalPL, true)
                if sum.totalPLPct ~= nil then
                    badgeText = badgeText .. " (" .. H.fmtPct(sum.totalPLPct, true, 1) .. ")"
                elseif (sum.totalInvestedCost or 0) == 0 then
                    badgeText = badgeText .. " (Farmed)"
                end
                local variant = (sum.totalPL > 0 and "positive") or (sum.totalPL < 0 and "danger") or "neutral"
                hero.dayBadge:SetVariant(variant, badgeText)
            else
                hero.dayBadge:SetVariant("neutral", "Set Avg Cost")
            end
        else
            if sum.dayDelta ~= nil then
                local badgeText = H.fmtMoneyShort(sum.dayDelta, true)
                if sum.dayDeltaPct ~= nil then
                    badgeText = badgeText .. " (" .. H.fmtPct(sum.dayDeltaPct, true, 1) .. ")"
                end
                local variant = (sum.dayDelta > 0 and "positive") or (sum.dayDelta < 0 and "danger") or "neutral"
                hero.dayBadge:SetVariant(variant, badgeText)
            else
                hero.dayBadge:SetVariant("neutral", "24H --")
            end
        end
    end

    -- Prevent totalValFs + badge overflow on huge gold values (999,999g+) at narrow widths
    local cardW = max(320, (hero.GetWidth and H.safeNum(hero:GetWidth(), 0)) or (view._leftColW or 460))
    local badgeW = (hero.dayBadge and hero.dayBadge.frame and H.safeNum(hero.dayBadge.frame:GetWidth(), 96)) or 0
    local strW = (hero.totalValFs.GetStringWidth and H.safeNum(hero.totalValFs:GetStringWidth(), 0)) or (#valTxt * 10)
    local availValW = max(120, cardW - badgeW - 34)
    if strW > availValW or (#valTxt >= 15 and cardW < 430) then
        H.applyFont(hero.totalValFs, 17, "bold")
        local shrunkW = (hero.totalValFs.GetStringWidth and H.safeNum(hero.totalValFs:GetStringWidth(), 0)) or (#valTxt * 8.5)
        if shrunkW > availValW then
            hero.totalValFs:SetWidth(availValW)
        elseif hero.totalValFs.SetWidth then
            hero.totalValFs:SetWidth(0)
        end
    elseif hero.totalValFs.SetWidth then
        hero.totalValFs:SetWidth(0)
    end

    if period == "all" then
        if sum.totalPL ~= nil and (sum.totalInvestedCost or 0) > 0 then
            hero.subLineFs:SetText("All-time profit  |  Cost: " .. H.fmtMoneyShort(sum.totalInvestedCost))
        elseif sum.totalPL ~= nil and (sum.totalInvestedCost or 0) == 0 then
            hero.subLineFs:SetText("All-time profit  |  Cost: 0g (Farmed)")
        else
            hero.subLineFs:SetText("All-time profit")
        end
    else
        hero.subLineFs:SetText("24H profit")
    end
    H.setTextColor(hero.subLineFs, pal.textSecondary or pal.textMuted)

    if hero.statusMetaFs then
        local cc = sum.closedCount or 0
        hero.statusMetaFs:SetText((cc > 0)
            and format("%d Open  |  %d Closed", sum.openCount or 0, cc)
            or format("%d Open", sum.openCount or 0))
        H.setTextColor(hero.statusMetaFs, pal.textMuted)
    end
end

function Render.paintChart(view)
    local snap = view._snapshot
    local card = view.chartCard
    if not (snap and card) then return end
    local pal = H.getPalette()
    local chart = snap.chart or {}
    local M = ns.StockPortfolioModel
    local st = M and M.GetStore(view._econ) or { chartMode = "return", timeframe = "7d", valueScope = "total" }
    local isRet = (st.chartMode ~= "value")
    local isLight = (pal.mode == "light")
    if isRet and not chart.returnSeries and M and type(M.BuildReturnSeries) == "function" then
        local openRows = snap.openRows
        if type(openRows) ~= "table" then
            openRows = {}
            for _, r in ipairs(snap.rows or {}) do
                if r.isOpen then openRows[#openRows + 1] = r end
            end
        end
        local cut = (snap.applyAHCut ~= false)
        local tf = snap.timeframe or st.timeframe or "7d"
        local retSBuilt = M.BuildReturnSeries(openRows, tf, view._econ, cut, snap.now)
        chart.returnSeries = retSBuilt
        chart.returnBasisMode = retSBuilt.returnBasisMode
        chart.headlineReturnPct = retSBuilt.headlineReturnPct
        chart.headlineProfitCopper = retSBuilt.headlineProfitCopper
        chart.minRet = retSBuilt.minRet
        chart.maxRet = retSBuilt.maxRet
        chart.maxAbsBarRet = retSBuilt.maxAbsBarRet
        if retSBuilt.hasHistory then chart.hasHistory = true end
    elseif (not isRet) and not chart.valueSeries and M and type(M.BuildPortfolioValueSeries) == "function" then
        local openRows = snap.openRows
        if type(openRows) ~= "table" then
            openRows = {}
            for _, r in ipairs(snap.rows or {}) do
                if r.isOpen then openRows[#openRows + 1] = r end
            end
        end
        local cut = (snap.applyAHCut ~= false)
        local tf = snap.timeframe or st.timeframe or "7d"
        local scope = snap.valueScope or st.valueScope or "total"
        local valSBuilt = M.BuildPortfolioValueSeries(openRows, tf, view._econ, scope, cut, snap.now)
        chart.valueSeries = valSBuilt
        chart.valueScope = valSBuilt.valueScope
        chart.headlineValue = valSBuilt.headlineValue
        chart.headlineValueDelta = valSBuilt.headlineValueDelta
        chart.headlineValuePct = valSBuilt.headlineValuePct
        chart.minVal = valSBuilt.minVal
        chart.maxVal = valSBuilt.maxVal
        if valSBuilt.hasHistory then chart.hasHistory = true end
    end
    local retS = chart.returnSeries or chart
    local valS = chart.valueSeries or chart
    local activeS = isRet and retS or valS
    local pts = activeS.points or {}

    for k, btn in pairs(card.modeBtns or {}) do
        if btn.SetActive then btn:SetActive(st.chartMode == k) end
    end
    for k, btn in pairs(card.tfBtns or {}) do
        if btn.SetActive then btn:SetActive(st.timeframe == k) end
    end
    local activeScope = valS.valueScope or st.valueScope or "total"
    for k, btn in pairs(card.valueScopeBtns or {}) do
        if btn.SetActive then btn:SetActive(activeScope == k) end
    end
    if card.valueScopeTrack then
        if isRet then
            card.valueScopeTrack:Hide()
        else
            card.valueScopeTrack:Show()
        end
    end
    if card.periodLblFs then
        card.periodLblFs:ClearAllPoints()
        card.periodLblFs:SetPoint("LEFT", card.headlineFs, "RIGHT", 8, 0)
        if not isRet and card.valueScopeTrack then
            card.periodLblFs:SetPoint("RIGHT", card.valueScopeTrack, "LEFT", -6, 0)
        else
            card.periodLblFs:SetPoint("RIGHT", card, "RIGHT", -12, 0)
        end
    end

    local gainCol = pal.accentGreen or { 0.25, 0.85, 0.45, 1 }
    local lossCol = pal.accentRed or { 0.95, 0.35, 0.35, 1 }
    local valCol = isLight and { 0.04, 0.52, 0.80, 1 } or (pal.accentBlue or { 0.16, 0.70, 0.96, 1 })
    local plot = card.plot
    Render.hideChartHover(view)
    plot._isFutureDimmed = false
    plot._lastSmoothPts = nil
    plot._lastRenderMode = isRet and "return" or "value"

    if #pts == 0 then
        local sum = snap.summary or {}
        local hasClosedOnly = ((sum.openCount or 0) == 0 and (sum.closedCount or 0) > 0)
        card.headlineFs:SetText(isRet and "0.00%" or "0c")
        H.setTextColor(card.headlineFs, pal.textMuted)
        if hasClosedOnly then
            card.periodLblFs:SetText(format("%d closed position%s (0 open)", sum.closedCount, sum.closedCount == 1 and "" or "s"))
        else
            card.periodLblFs:SetText("No open tracked stocks")
        end
        H.setTextColor(card.periodLblFs, pal.textMuted)
        for _, gl in ipairs(plot.gridLines or {}) do gl:Hide() end
        for _, yl in ipairs(card.yTickLabels or {}) do yl:Hide() end
        for _, seg in ipairs(plot.glowSegs or {}) do seg:Hide() end
        for _, seg in ipairs(plot.curveSegs or {}) do seg:Hide() end
        for _, b in ipairs(plot.bars or {}) do b:Hide() end
        for _, f in ipairs(plot.fillStrips or {}) do f:Hide() end
        for _, xfs in ipairs(plot.xLabels or {}) do xfs:Hide() end
        for _, h in ipairs(plot.hits or {}) do h:Hide() end
        if plot.zeroLine then plot.zeroLine:Hide() end
        if plot.singleHalo then plot.singleHalo:Hide() end
        if plot.singleDot then plot.singleDot:Hide() end
        if plot.emptyBox then
            if plot.emptyBox.fs then
                plot.emptyBox.fs:SetText(hasClosedOnly
                    and "All tracked stocks are closed (0 held). Switch to Closed or All to review realized P/L."
                    or "Select items from your portfolio to track performance and Avg Cost.")
                H.setTextColor(plot.emptyBox.fs, pal.textSecondary or pal.textMuted)
            end
            plot.emptyBox:Show()
        end
        return
    end

    if plot.emptyBox then plot.emptyBox:Hide() end

    local tfLbl = string.upper(tostring(st.timeframe or "7d"))
    if M and type(M.TIMEFRAMES) == "table" then
        for _, spec in ipairs(M.TIMEFRAMES) do
            if spec.key == st.timeframe then tfLbl = spec.label; break end
        end
    end

    local headCol
    if isRet then
        local rPct = retS.headlineReturnPct or 0
        card.headlineFs:SetText(H.fmtPct(rPct, true))
        headCol = (rPct > 0.005 and gainCol) or (rPct < -0.005 and lossCol) or (pal.text or gainCol)
        local basisTag = (retS.returnBasisMode == "gak") and "Total Return" or "Return"
        card.periodLblFs:SetText(format("%s  |  %s %s", H.fmtMoneyShort(retS.headlineProfitCopper or 0, true), tfLbl, basisTag))
    else
        local dv = valS.headlineValueDelta or 0
        card.headlineFs:SetText(H.fmtMoneyPlain(valS.headlineValue))
        headCol = pal.text or H.goldInk(pal)
        local scopeTag = (valS.valueScope == "total") and "  |  Account" or "  |  Stocks"
        card.periodLblFs:SetText(format("%s: %s (%s)%s",
            tfLbl,
            H.fmtMoneyShort(dv, true),
            H.fmtPct(valS.headlineValuePct or 0, true, 1),
            scopeTag))
    end
    H.setTextColor(card.headlineFs, headCol)
    H.setTextColor(card.periodLblFs, pal.textSecondary or pal.textMuted)

    local pw = max(140, (plot.GetWidth and plot:GetWidth()) or 420)
    local ph = max(20, (plot.GetHeight and plot:GetHeight()) or 180)

    local vals = {}
    for i, p in ipairs(pts) do
        vals[i] = isRet and (p.returnPct or 0) or (p.value or 0)
    end
    local rawLo, rawHi
    if isRet then
        rawLo, rawHi = min(0, retS.minRet or 0), max(0, retS.maxRet or 0)
    else
        rawLo, rawHi = (valS.minVal or 0), (valS.maxVal or 0)
    end

    local lo, hi, yTicks = H.computeNiceTicks(rawLo, rawHi, C.MAX_GRID_TICKS, not isRet)
    local fullSpan = max(0.0001, hi - lo)
    local thresholdVal = isRet and 0 or 0
    local thresholdY = H.clamp(((thresholdVal - lo) / fullSpan) * ph, 0, ph)

    -- Crisp nice-tick horizontal gridlines (3-4 ticks) + right Y-axis labels
    local sepCol = pal.separator or pal.border or { 1, 1, 1, 0.2 }
    local thresholdMatchesTick = false
    for i = 1, C.MAX_GRID_TICKS do
        local gl = plot.gridLines[i]
        local yl = card.yTickLabels[i]
        local tv = yTicks[i]
        if tv ~= nil then
            local yPos = H.clamp(((tv - lo) / fullSpan) * ph, 0, ph)
            local isThreshTick = isRet and (abs(yPos - thresholdY) <= 1.5) or false
            if isThreshTick then thresholdMatchesTick = true end
            if gl then
                gl:ClearAllPoints()
                gl:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, yPos)
                gl:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", 0, yPos)
                gl:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], isThreshTick and 0.48 or ((i == 1) and 0.36 or 0.20))
                gl:Show()
            end
            local txt = isRet and H.fmtPct(tv, true, 1) or H.fmtMoneyShort(tv)
            if yl then
                yl:ClearAllPoints()
                yl:SetPoint("LEFT", plot, "BOTTOMRIGHT", 4, H.clamp(yPos, 6, ph - 6))
                yl:SetText(txt)
                H.setTextColor(yl, pal.textMuted)
                yl:Show()
            end
        else
            if gl then gl:Hide() end
            if yl then yl:Hide() end
        end
    end

    if plot.zeroLine then
        if (not isRet) or thresholdMatchesTick then
            plot.zeroLine:Hide()
        else
            plot.zeroLine:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], 0.52)
            plot.zeroLine:ClearAllPoints()
            plot.zeroLine:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, thresholdY)
            plot.zeroLine:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", 0, thresholdY)
            plot.zeroLine:Show()
        end
    end

    local nPts = #pts
    local rawScrX = plot._rawScrX
    if not rawScrX then rawScrX = {}; plot._rawScrX = rawScrX end
    local rawScrY = plot._rawScrY
    if not rawScrY then rawScrY = {}; plot._rawScrY = rawScrY end
    for i = 1, nPts do
        local x = (nPts == 1) and (pw * 0.5) or (((i - 1) / (nPts - 1)) * pw)
        local y = H.clamp(((vals[i] - lo) / fullSpan) * ph, 2, ph - 2)
        rawScrX[i], rawScrY[i] = x, y
    end

    local screenPts = plot._screenPts
    if not screenPts then screenPts = {}; plot._screenPts = screenPts end
    local ptPool = plot._screenPtPool
    if not ptPool then ptPool = {}; plot._screenPtPool = ptPool end
    local spCount = 0
    if nPts <= C.MAX_CURVE_PTS then
        for i = 1, nPts do
            spCount = spCount + 1
            local pt = ptPool[spCount]
            if not pt then pt = { x = 0, y = 0 }; ptPool[spCount] = pt end
            pt.x, pt.y = rawScrX[i], rawScrY[i]
            screenPts[spCount] = pt
        end
    else
        local stepSample = (nPts - 1) / (C.MAX_CURVE_PTS - 1)
        for s = 0, C.MAX_CURVE_PTS - 1 do
            local idx = min(nPts, max(1, floor(1 + s * stepSample + 0.5)))
            spCount = spCount + 1
            local pt = ptPool[spCount]
            if not pt then pt = { x = 0, y = 0 }; ptPool[spCount] = pt end
            pt.x, pt.y = rawScrX[idx], rawScrY[idx]
            screenPts[spCount] = pt
        end
    end
    for k = spCount + 1, #screenPts do
        screenPts[k] = nil
    end

    -- Always hide legacy bars so both Return and Portfolio Value render as clean curves with smooth gradient area fill
    for i = 1, C.MAX_BARS do
        local bTex = plot.bars[i]
        if bTex then
            bTex._ptIdx = nil
            bTex:Hide()
        end
    end

    -- Dual-layer smooth monotone cubic curve + pixel-snapped smooth area fill
    local glowAlpha = isLight and 0.10 or 0.15
    local areaTopAlpha = isLight and 0.15 or 0.22
    local segIdx = 0

    local function emitSubPiece(x1, y1, x2, y2, col)
        if segIdx < C.MAX_CURVE_SEGS then
            segIdx = segIdx + 1
            H.setSegLine(plot.glowSegs[segIdx], plot, x1, y1, x2, y2, 5.8, col, glowAlpha)
            H.setSegLine(plot.curveSegs[segIdx], plot, x1, y1, x2, y2, 2.5, col, 0.98)
        end
    end

    local smooth = nil
    if #screenPts >= 2 then
        if plot.singleHalo then plot.singleHalo:Hide() end
        if plot.singleDot then plot.singleDot:Hide() end
        local stepsPerSeg = (#screenPts > 45) and 1 or ((#screenPts <= 24) and 4 or 3)
        if not plot._smoothOut then plot._smoothOut = {} end
        smooth = H.subdivideCurve(screenPts, stepsPerSeg, 2, ph - 2, plot._smoothOut)
        if isRet then
            for i = 1, #smooth - 1 do
                local cnt, ax1, ay1, ax2, ay2, aAbove, bx1, by1, bx2, by2, bAbove =
                    H.splitSegmentAtZero(smooth[i].x, smooth[i].y, smooth[i + 1].x, smooth[i + 1].y, thresholdY)
                if cnt >= 1 then
                    emitSubPiece(ax1, ay1, ax2, ay2, aAbove and gainCol or lossCol)
                end
                if cnt >= 2 then
                    emitSubPiece(bx1, by1, bx2, by2, bAbove and gainCol or lossCol)
                end
                if segIdx >= C.MAX_CURVE_SEGS then break end
            end
            H.paintSmoothAreaFill(plot.fillStrips, C.MAX_AREA_STRIPS, plot, smooth, pw, ph,
                thresholdY, gainCol, lossCol, areaTopAlpha, true)
        else
            for i = 1, #smooth - 1 do
                emitSubPiece(smooth[i].x, smooth[i].y, smooth[i + 1].x, smooth[i + 1].y, valCol)
                if segIdx >= C.MAX_CURVE_SEGS then break end
            end
            H.paintSmoothAreaFill(plot.fillStrips, C.MAX_AREA_STRIPS, plot, smooth, pw, ph,
                0, valCol, valCol, areaTopAlpha, false)
        end
    else
        for i = 1, C.MAX_AREA_STRIPS do
            if plot.fillStrips[i] then plot.fillStrips[i]:Hide() end
        end
        local pt1 = screenPts[1]
        if pt1 then
            local dotCol = isRet and ((pt1.y >= thresholdY) and gainCol or lossCol) or valCol
            if plot.singleHalo then
                plot.singleHalo:ClearAllPoints()
                plot.singleHalo:SetPoint("CENTER", plot, "BOTTOMLEFT", pt1.x, pt1.y)
                plot.singleHalo:SetVertexColor(dotCol[1], dotCol[2], dotCol[3], glowAlpha * 1.8)
                plot.singleHalo:Show()
            end
            if plot.singleDot then
                plot.singleDot:ClearAllPoints()
                plot.singleDot:SetPoint("CENTER", plot, "BOTTOMLEFT", pt1.x, pt1.y)
                plot.singleDot:SetVertexColor(dotCol[1], dotCol[2], dotCol[3], 0.98)
                plot.singleDot:Show()
            end
        else
            if plot.singleHalo then plot.singleHalo:Hide() end
            if plot.singleDot then plot.singleDot:Hide() end
        end
    end
    for i = segIdx + 1, C.MAX_CURVE_SEGS do
        if plot.glowSegs[i] then plot.glowSegs[i]:Hide() end
        if plot.curveSegs[i] then plot.curveSegs[i]:Hide() end
    end

    plot._lastSmoothPts = smooth
    plot._lastThresholdY = thresholdY
    plot._lastAreaAlpha = areaTopAlpha
    plot._lastPosCol = gainCol
    plot._lastNegCol = lossCol
    plot._lastValCol = valCol

    -- Edge-clamped X-axis labels
    local lblSlots = min(C.MAX_X_LABELS, max(2, floor(pw / 68) + 1), nPts)
    for s = 1, C.MAX_X_LABELS do
        local xfs = plot.xLabels[s]
        if s <= lblSlots then
            local idx = (lblSlots == 1) and 1 or floor(1 + (s - 1) * (nPts - 1) / (lblSlots - 1) + 0.5)
            local pt = pts[idx]
            xfs:ClearAllPoints()
            if lblSlots > 1 and s == 1 then
                xfs:SetJustifyH("LEFT")
                xfs:SetPoint("TOPLEFT", plot, "BOTTOMLEFT", 0, -4)
            elseif lblSlots > 1 and s == lblSlots then
                xfs:SetJustifyH("RIGHT")
                xfs:SetPoint("TOPRIGHT", plot, "BOTTOMRIGHT", 0, -4)
            else
                local cx = H.clamp(rawScrX[idx], 26, max(26, pw - 26))
                xfs:SetJustifyH("CENTER")
                xfs:SetPoint("TOP", plot, "BOTTOMLEFT", cx, -4)
            end
            xfs:SetSize(48, 12)
            xfs:SetText(pt and pt.label or "")
            H.setTextColor(xfs, pal.textMuted)
            xfs:Show()
        else
            xfs:Hide()
        end
    end

    -- Interactive hover strips covering first..last points
    local hitCount = min(nPts, C.MAX_HITS)
    local hitW = pw / max(1, hitCount)
    for s = 1, C.MAX_HITS do
        local h = plot.hits[s]
        if s <= hitCount then
            local idx
            if hitCount == 1 or s == 1 then
                idx = 1
            elseif s == hitCount then
                idx = nPts
            else
                idx = max(1, min(nPts, floor(1 + (s - 1) / (hitCount - 1) * (nPts - 1) + 0.5)))
            end
            h._pt = pts[idx]
            h._px = rawScrX[idx]
            h._py = rawScrY[idx]
            if isRet then
                h._col = (rawScrY[idx] >= thresholdY) and gainCol or lossCol
            else
                h._col = valCol
            end
            h:ClearAllPoints()
            h:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", (s - 1) * hitW, 0)
            h:SetSize(max(4, hitW), ph)
            h:Show()
        else
            h._pt = nil
            h:Hide()
        end
    end
end

function Render.paintInsightOverview(view)
    local card = view.insightCard
    local snap = view._snapshot
    if not (card and snap) then return end
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local gold = H.goldInk(pal)
    local gainCol = pal.accentGreen or { 0.25, 0.85, 0.45, 1 }
    local lossCol = pal.accentRed or { 0.95, 0.35, 0.35, 1 }
    local warnCol = pal.accentOrange or gold
    local altCol = pal.cardAltBg or { 0.04, 0.11, 0.07, 0.85 }
    local ins = snap.insights or (ns.StockPortfolioModel and ns.StockPortfolioModel.ComputePortfolioInsights(snap.rows, snap.summary)) or {}
    local slices = ins.slices or {}
    local palette = isLight and C.ALLOC_COLORS_LIGHT or C.ALLOC_COLORS_DARK

    card.overviewPane:Show()
    card.focusPane:Hide()
    H.setTextColor(card.titleFs, pal.textMuted)
    if card.barTrack and card.barTrack.bg then
        card.barTrack.bg:SetColorTexture(altCol[1], altCol[2], altCol[3], isLight and 0.85 or 0.72)
    end

    local insCutPct = H.cutPctInt(H.activeCutRate(view, ins))
    if card.feeBox and card.feeBox.lbl then
        card.feeBox.lbl:SetText(format("%d%% AH FEE DRAG", insCutPct))
    end
    if ins.applyAHCut then
        card.badgeFs:SetText(format("%d%% AH Drag: %s", insCutPct, H.fmtMoneyShort(ins.ahFeeDrag or 0)))
        H.setTextColor(card.badgeFs, warnCol)
    else
        card.badgeFs:SetText(format("%d%% AH Fee: OFF", insCutPct))
        H.setTextColor(card.badgeFs, pal.textMuted)
    end

    local cardW = max(240, (card.GetWidth and card:GetWidth()) or (view._leftColW or 460))
    local barW = max(120, cardW - 24)
    local cardH = max(96, (card.GetHeight and card:GetHeight()) or (view._insightH or C.INSIGHT_H))

    if #slices == 0 then
        for i = 1, 6 do card.allocSegs[i]:Hide() end
        for i = 1, 4 do card.allocLegend[i]:Hide() end
        card.gainerBox:Hide()
        card.loserBox:Hide()
        card.feeBox:Hide()
        card.overviewEmptyFs:Show()
        H.setTextColor(card.overviewEmptyFs, pal.textMuted)
        return
    end

    card.overviewEmptyFs:Hide()

    -- Stacked horizontal allocation bar
    local curX = 0
    for i = 1, 6 do
        local seg = card.allocSegs[i]
        local sl = slices[i]
        seg._slice = sl
        if sl and (sl.pct or 0) > 0 then
            local isLast = (i == #slices)
            local sw = isLast and max(2, barW - curX) or max(2, floor(barW * (sl.pct / 100) + 0.5))
            if curX + sw > barW then sw = max(1, barW - curX) end
            local col = sl.isOther and palette[6] or (palette[i] or palette[6])
            seg:ClearAllPoints()
            seg:SetPoint("TOPLEFT", card.barTrack, "TOPLEFT", curX, 0)
            seg:SetSize(max(1, sw - (isLast and 0 or 1)), 15)
            seg.tex:SetColorTexture(col[1], col[2], col[3], col[4] or 0.92)
            seg:Show()
            curX = curX + sw
        else
            seg:Hide()
        end
    end

    -- Compact 4-slot allocation legend
    local legCount = min(4, #slices)
    local legW = floor(barW / max(1, legCount))
    local legNameCap = (legW < 100) and 8 or 11
    for i = 1, 4 do
        local lf = card.allocLegend[i]
        local sl = slices[i]
        if sl and i <= legCount then
            local col = sl.isOther and palette[6] or (palette[i] or palette[6])
            lf:ClearAllPoints()
            lf:SetPoint("TOPLEFT", card.overviewPane, "TOPLEFT", 12 + (i - 1) * legW, -44)
            lf:SetSize(max(40, legW - 4), 14)
            lf.dot:SetVertexColor(col[1], col[2], col[3], 1)
            lf.fs:SetText(format("%s %.0f%%", H.shortName(sl.name, legNameCap), sl.pct or 0))
            H.setTextColor(lf.fs, pal.textSecondary or pal.textMuted)
            lf:Show()
        else
            lf:Hide()
        end
    end

    -- Bottom 3 Mini-Metric Tiles
    local tileGap = 6
    local tileW = floor((barW - tileGap * 2) / 3)
    local tileTopY = (cardH < 108) and -58 or -62
    local tileH = (cardH < 108) and max(38, cardH - 62) or max(40, cardH - 68)
    local tileNameCap = (tileW < 126) and 11 or 15
    local tiles = { card.gainerBox, card.loserBox, card.feeBox }
    for idx, tile in ipairs(tiles) do
        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", card.overviewPane, "TOPLEFT", 12 + (idx - 1) * (tileW + tileGap), tileTopY)
        tile:SetSize(max(60, tileW), tileH)
        tile.bg:SetColorTexture(altCol[1], altCol[2], altCol[3], isLight and 0.80 or 0.66)
        H.setTextColor(tile.lbl, pal.textMuted)
        tile:Show()
    end

    local M = ns.StockPortfolioModel
    local st = M and M.GetStore(view._econ) or { overviewPeriod = "24h" }
    local period = (st.overviewPeriod == "all") and "all" or "24h"
    local tg = (period == "all") and (ins.topGainerAll or ins.topGainer) or (ins.topGainer24h or ins.topGainer)
    if tg then
        card.gainerBox._itemID = tg.itemID
        card.gainerBox._tipTitle = "Top Gainer: " .. tostring(tg.name)
        card.gainerBox._tipSub = format("%s (%s)", H.fmtMoney(tg.delta, true), H.fmtPct(tg.pct, true))
        card.gainerBox.line1:SetText(H.shortName(tg.name, tileNameCap))
        H.setTextColor(card.gainerBox.line1, pal.text)
        card.gainerBox.line2:SetText((tileW < 126)
            and H.fmtPct(tg.pct, true, 1)
            or format("%s (%s)", H.fmtPct(tg.pct, true, 1), H.fmtMoneyShort(tg.delta, true)))
        H.setTextColor(card.gainerBox.line2, gainCol)
    else
        card.gainerBox._itemID = nil
        card.gainerBox.line1:SetText("None")
        H.setTextColor(card.gainerBox.line1, pal.textMuted)
        card.gainerBox.line2:SetText("Flat / no gains")
        H.setTextColor(card.gainerBox.line2, pal.textMuted)
    end

    local tl = (period == "all") and (ins.topLoserAll or ins.topLoser) or (ins.topLoser24h or ins.topLoser)
    if tl then
        card.loserBox._itemID = tl.itemID
        card.loserBox._tipTitle = "Top Loser: " .. tostring(tl.name)
        card.loserBox._tipSub = format("%s (%s)", H.fmtMoney(tl.delta, true), H.fmtPct(tl.pct, true))
        card.loserBox.line1:SetText(H.shortName(tl.name, tileNameCap))
        H.setTextColor(card.loserBox.line1, pal.text)
        card.loserBox.line2:SetText((tileW < 126)
            and H.fmtPct(tl.pct, true, 1)
            or format("%s (%s)", H.fmtPct(tl.pct, true, 1), H.fmtMoneyShort(tl.delta, true)))
        H.setTextColor(card.loserBox.line2, lossCol)
    else
        card.loserBox._itemID = nil
        card.loserBox.line1:SetText("None")
        H.setTextColor(card.loserBox.line1, pal.textMuted)
        card.loserBox.line2:SetText("No losers")
        H.setTextColor(card.loserBox.line2, gainCol)
    end

    if ins.applyAHCut then
        card.feeBox.line1:SetText("-" .. H.fmtMoneyShort(ins.ahFeeDrag or 0))
        H.setTextColor(card.feeBox.line1, warnCol)
        card.feeBox.line2:SetText(format("%d%% net cut active", insCutPct))
        H.setTextColor(card.feeBox.line2, pal.textMuted)
    else
        card.feeBox.line1:SetText("Gross Mode")
        H.setTextColor(card.feeBox.line1, pal.text)
        card.feeBox.line2:SetText("-" .. H.fmtMoneyShort(ins.potentialFeeDrag or 0) .. " if ON")
        H.setTextColor(card.feeBox.line2, pal.textMuted)
    end
end

function Render.paintInsightFocus(view, row)
    local card = view.insightCard
    local M = ns.StockPortfolioModel
    if not (card and row and M) then return end
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local gold = H.goldInk(pal)
    local gainCol = pal.accentGreen or { 0.25, 0.85, 0.45, 1 }
    local lossCol = pal.accentRed or { 0.95, 0.35, 0.35, 1 }
    local altCol = pal.cardAltBg or { 0.04, 0.11, 0.07, 0.85 }
    local sepCol = pal.separator or pal.border or { 1, 1, 1, 0.2 }

    card.overviewPane:Hide()
    card.focusPane:Show()

    local tf = view._focusTimeframe or "7d"
    for k, tb in pairs(card.focusTfBtns or {}) do
        if tb.SetActive then tb:SetActive(tf == k) end
    end

    local snap = view._snapshot
    local cut = (snap and snap.applyAHCut ~= false)
    local focusCacheKey = tostring(row.itemID)
        .. "|" .. tostring(view._econ or "")
        .. "|" .. tostring(tf)
        .. "|" .. (cut and "1" or "0")
        .. "|" .. tostring(snap and snap.ahCutRate or "")
        .. "|" .. tostring(row.gak or "")
        .. "|" .. tostring(row.ahUnit or "")
    local series
    if view._focusSeries and view._focusSeriesSnap == snap and view._focusSeriesKey == focusCacheKey then
        series = view._focusSeries
    else
        series = M.BuildItemFocusSeries(row, view._econ, tf, cut, snap and snap.now)
        view._focusSeries = series
        view._focusSeriesSnap = snap
        view._focusSeriesKey = focusCacheKey
    end

    card.focusIcon:SetTexture(row.icon or ns.QUESTION_ICON or 134400)
    card.focusTitleFs:SetText(tostring(row.name or ("Item #" .. tostring(row.itemID))))
    H.setTextColor(card.focusTitleFs, H.qualityRGB(row.quality, pal))

    -- Paint GAK Comparison Panel (no BE UI)
    local bp = card.bePanel
    bp.bg:SetColorTexture(altCol[1], altCol[2], altCol[3], isLight and 0.82 or 0.68)
    H.setTextColor(bp.liveLblFs, pal.textMuted)
    H.setTextColor(bp.gakLblFs, pal.textMuted)
    if bp.beLblFs then bp.beLblFs:SetText(""); bp.beLblFs:Hide() end
    if bp.beValFs then bp.beValFs:SetText(""); bp.beValFs:Hide() end

    bp.liveValFs:SetText(H.fmtMoneyShort(series.currentPrice))
    H.setTextColor(bp.liveValFs, gold)
    if series.gak ~= nil then
        bp.gakValFs:SetText((series.gak == 0) and "0g (Farmed)" or H.fmtMoneyShort(series.gak))
        H.setTextColor(bp.gakValFs, (series.gak == 0) and gainCol or (pal.text or gold))
    else
        bp.gakValFs:SetText("Unset")
        H.setTextColor(bp.gakValFs, pal.accentOrange or gold)
    end

    local gt = bp.gaugeTrack
    local compactBe = ((view._insightH or C.INSIGHT_H) < 130)
    if compactBe then
        gt:Hide()
        gt.fill:Hide()
        gt.dot:Hide()
        bp.gaugeDeltaFs:Hide()
    else
        gt:Show()
        bp.gaugeDeltaFs:Show()
        gt.bg:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], 0.30)
        gt.midTick:SetColorTexture(gold[1], gold[2], gold[3], 0.90)
        local trackW = max(60, (gt.GetWidth and gt:GetWidth()) or 96)
        if series.vsGakPct ~= nil then
            local clampedPct = H.clamp(series.vsGakPct, -50, 50)
            local frac = 0.5 + (clampedPct / 100)
            local col = (series.vsGak >= 0) and gainCol or lossCol
            gt.fill:ClearAllPoints()
            if series.vsGak >= 0 then
                local fw = max(2, floor((frac - 0.5) * trackW + 0.5))
                gt.fill:SetPoint("LEFT", gt, "CENTER", 0, 0)
                gt.fill:SetSize(fw, 6)
            else
                local fw = max(2, floor((0.5 - frac) * trackW + 0.5))
                gt.fill:SetPoint("RIGHT", gt, "CENTER", 0, 0)
                gt.fill:SetSize(fw, 6)
            end
            gt.fill:SetColorTexture(col[1], col[2], col[3], 0.85)
            gt.fill:Show()
            gt.dot:ClearAllPoints()
            gt.dot:SetPoint("CENTER", gt, "LEFT", H.clamp(frac * trackW, 4, trackW - 4), 0)
            gt.dot:SetVertexColor(col[1], col[2], col[3], 1)
            gt.dot:Show()
            bp.gaugeDeltaFs:SetText(H.fmtPct(series.vsGakPct, true, 1) .. " vs Cost")
            H.setTextColor(bp.gaugeDeltaFs, col)
        elseif series.gak == 0 and series.vsGak ~= nil then
            local fw = max(2, floor(0.5 * trackW + 0.5))
            gt.fill:ClearAllPoints()
            gt.fill:SetPoint("LEFT", gt, "CENTER", 0, 0)
            gt.fill:SetSize(fw, 6)
            gt.fill:SetColorTexture(gainCol[1], gainCol[2], gainCol[3], 0.85)
            gt.fill:Show()
            gt.dot:ClearAllPoints()
            gt.dot:SetPoint("CENTER", gt, "LEFT", H.clamp(trackW - 4, 4, trackW - 4), 0)
            gt.dot:SetVertexColor(gainCol[1], gainCol[2], gainCol[3], 1)
            gt.dot:Show()
            bp.gaugeDeltaFs:SetText("Farmed (100%)")
            H.setTextColor(bp.gaugeDeltaFs, gainCol)
        elseif series.gak == 0 then
            gt.fill:Hide()
            gt.dot:Hide()
            bp.gaugeDeltaFs:SetText("No AH Price")
            H.setTextColor(bp.gaugeDeltaFs, pal.textMuted)
        else
            gt.fill:Hide()
            gt.dot:Hide()
            bp.gaugeDeltaFs:SetText("Set Cost")
            H.setTextColor(bp.gaugeDeltaFs, pal.textMuted)
        end
    end

    -- Paint Focus Smooth Glowing Curve + GAK Reference Line
    local fPlot = card.focusPlot
    fPlot.bg:SetColorTexture(altCol[1], altCol[2], altCol[3], isLight and 0.65 or 0.72)
    local pts = series.points or {}
    if #pts == 0 then
        for _, gl in ipairs(fPlot.gridLines) do gl:Hide() end
        for _, st in ipairs(fPlot.fillStrips) do st:Hide() end
        for _, gs in ipairs(fPlot.glowSegs) do gs:Hide() end
        for _, cs in ipairs(fPlot.curveSegs) do cs:Hide() end
        for _, h in ipairs(fPlot.hits) do h:Hide() end
        fPlot.beLine:Hide(); fPlot.beTagFs:Hide()
        if fPlot.singleHalo then fPlot.singleHalo:Hide() end
        if fPlot.singleDot then fPlot.singleDot:Hide() end
        fPlot.xStartFs:SetText(""); fPlot.xEndFs:SetText("")
        fPlot.emptyFs:Show(); H.setTextColor(fPlot.emptyFs, pal.textMuted)
        Render.hideFocusHover(view)
        return
    end
    fPlot.emptyFs:Hide()

    local pw = max(120, (fPlot.GetWidth and fPlot:GetWidth()) or 280)
    local ph = max(54, (fPlot.GetHeight and fPlot:GetHeight()) or 84)
    local splitTarget = (cut and series.breakEvenAH and series.breakEvenAH > 0) and series.breakEvenAH
        or ((series.gak and series.gak > 0) and series.gak or nil)
    local loVal = series.minPrice or 0
    local hiVal = series.maxPrice or 0
    if series.gak and series.gak > 0 then
        loVal = min(loVal, series.gak)
        hiVal = max(hiVal, series.gak)
    end
    if splitTarget and splitTarget > 0 then
        loVal = min(loVal, splitTarget)
        hiVal = max(hiVal, splitTarget)
    end
    local span = hiVal - loVal
    if span <= 0.0001 then
        local pad = max(100, hiVal * 0.12)
        loVal, hiVal = max(0, loVal - pad), hiVal + pad
    else
        local pad = span * 0.16
        loVal, hiVal = max(0, loVal - pad), hiVal + pad
    end
    local fullSpan = max(1, hiVal - loVal)
    local refVal
    if splitTarget and splitTarget > 0 then
        refVal = splitTarget
    elseif series.gak == 0 then
        refVal = 0
    else
        refVal = pts[1].price or 0
    end
    local refY = H.clamp(((refVal - loVal) / fullSpan) * ph, 2, ph - 2)

    for i = 1, 3 do
        local gl = fPlot.gridLines[i]
        local gy = (i - 1) * 0.5 * ph
        gl:ClearAllPoints()
        gl:SetPoint("BOTTOMLEFT", fPlot, "BOTTOMLEFT", 0, gy)
        gl:SetPoint("BOTTOMRIGHT", fPlot, "BOTTOMRIGHT", 0, gy)
        gl:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], 0.18)
        gl:Show()
    end

    if series.gak and series.gak > 0 then
        local gakY = H.clamp(((series.gak - loVal) / fullSpan) * ph, 2, ph - 2)
        fPlot.beLine:ClearAllPoints()
        fPlot.beLine:SetPoint("BOTTOMLEFT", fPlot, "BOTTOMLEFT", 0, gakY)
        fPlot.beLine:SetPoint("BOTTOMRIGHT", fPlot, "BOTTOMRIGHT", 0, gakY)
        fPlot.beLine:SetColorTexture(gold[1], gold[2], gold[3], 0.85)
        fPlot.beLine:Show()
        fPlot.beTagFs:ClearAllPoints()
        fPlot.beTagFs:SetPoint("BOTTOMRIGHT", fPlot, "BOTTOMRIGHT", -3, min(ph - 12, gakY + 2))
        fPlot.beTagFs:SetText("Cost " .. H.fmtMoneyShort(series.gak))
        H.setTextColor(fPlot.beTagFs, gold)
        fPlot.beTagFs:Show()
    else
        fPlot.beLine:Hide()
        fPlot.beTagFs:Hide()
    end

    local nPts = #pts
    local rawScrX = fPlot._rawScrX
    if not rawScrX then rawScrX = {}; fPlot._rawScrX = rawScrX end
    local rawScrY = fPlot._rawScrY
    if not rawScrY then rawScrY = {}; fPlot._rawScrY = rawScrY end
    for i = 1, nPts do
        local x = (nPts == 1) and (pw * 0.5) or (((i - 1) / (nPts - 1)) * pw)
        local y = H.clamp((((pts[i].price or 0) - loVal) / fullSpan) * ph, 2, ph - 2)
        rawScrX[i], rawScrY[i] = x, y
    end

    local screenPts = fPlot._screenPts
    if not screenPts then screenPts = {}; fPlot._screenPts = screenPts end
    local ptPool = fPlot._screenPtPool
    if not ptPool then ptPool = {}; fPlot._screenPtPool = ptPool end
    local spCount = 0
    if nPts <= C.MAX_CURVE_PTS then
        for i = 1, nPts do
            spCount = spCount + 1
            local pt = ptPool[spCount]
            if not pt then pt = { x = 0, y = 0 }; ptPool[spCount] = pt end
            pt.x, pt.y = rawScrX[i], rawScrY[i]
            screenPts[spCount] = pt
        end
    else
        local stepSample = (nPts - 1) / (C.MAX_CURVE_PTS - 1)
        for s = 0, C.MAX_CURVE_PTS - 1 do
            local idx = min(nPts, max(1, floor(1 + s * stepSample + 0.5)))
            spCount = spCount + 1
            local pt = ptPool[spCount]
            if not pt then pt = { x = 0, y = 0 }; ptPool[spCount] = pt end
            pt.x, pt.y = rawScrX[idx], rawScrY[idx]
            screenPts[spCount] = pt
        end
    end
    for k = spCount + 1, #screenPts do
        screenPts[k] = nil
    end

    local glowAlpha = isLight and 0.10 or 0.15
    local areaTopAlpha = isLight and 0.15 or 0.22
    local segIdx = 0
    local function emitFocusPiece(x1, y1, x2, y2, above)
        local col = above and gainCol or lossCol
        if segIdx < C.FOCUS_MAX_SEGS then
            segIdx = segIdx + 1
            H.setSegLine(fPlot.glowSegs[segIdx], fPlot, x1, y1, x2, y2, 5.8, col, glowAlpha)
            H.setSegLine(fPlot.curveSegs[segIdx], fPlot, x1, y1, x2, y2, 2.5, col, 0.96)
        end
    end

    if #screenPts >= 2 then
        if fPlot.singleHalo then fPlot.singleHalo:Hide() end
        if fPlot.singleDot then fPlot.singleDot:Hide() end
        local stepsPerSeg = (#screenPts > 45) and 1 or ((#screenPts <= 24) and 4 or 3)
        if not fPlot._smoothOut then fPlot._smoothOut = {} end
        local smooth = H.subdivideCurve(screenPts, stepsPerSeg, 2, ph - 2, fPlot._smoothOut)
        for i = 1, #smooth - 1 do
            local cnt, ax1, ay1, ax2, ay2, aAbove, bx1, by1, bx2, by2, bAbove =
                H.splitSegmentAtZero(smooth[i].x, smooth[i].y, smooth[i + 1].x, smooth[i + 1].y, refY)
            if cnt >= 1 then emitFocusPiece(ax1, ay1, ax2, ay2, aAbove) end
            if cnt >= 2 then emitFocusPiece(bx1, by1, bx2, by2, bAbove) end
            if segIdx >= C.FOCUS_MAX_SEGS then break end
        end
        H.paintSmoothAreaFill(fPlot.fillStrips, C.FOCUS_MAX_STRIPS, fPlot, smooth, pw, ph,
            0, gainCol, lossCol, areaTopAlpha, false, nil, nil, refY)
    else
        for i = 1, C.FOCUS_MAX_STRIPS do
            if fPlot.fillStrips[i] then fPlot.fillStrips[i]:Hide() end
        end
        local pt1 = screenPts[1]
        if pt1 then
            local dotCol = (pt1.y >= refY) and gainCol or lossCol
            if fPlot.singleHalo then
                fPlot.singleHalo:ClearAllPoints()
                fPlot.singleHalo:SetPoint("CENTER", fPlot, "BOTTOMLEFT", pt1.x, pt1.y)
                fPlot.singleHalo:SetVertexColor(dotCol[1], dotCol[2], dotCol[3], glowAlpha * 1.8)
                fPlot.singleHalo:Show()
            end
            if fPlot.singleDot then
                fPlot.singleDot:ClearAllPoints()
                fPlot.singleDot:SetPoint("CENTER", fPlot, "BOTTOMLEFT", pt1.x, pt1.y)
                fPlot.singleDot:SetVertexColor(dotCol[1], dotCol[2], dotCol[3], 0.98)
                fPlot.singleDot:Show()
            end
        else
            if fPlot.singleHalo then fPlot.singleHalo:Hide() end
            if fPlot.singleDot then fPlot.singleDot:Hide() end
        end
    end
    for i = segIdx + 1, C.FOCUS_MAX_SEGS do
        if fPlot.glowSegs[i] then fPlot.glowSegs[i]:Hide() end
        if fPlot.curveSegs[i] then fPlot.curveSegs[i]:Hide() end
    end

    fPlot.xStartFs:SetText(pts[1] and pts[1].label or "")
    fPlot.xEndFs:SetText(pts[nPts] and pts[nPts].label or "")
    H.setTextColor(fPlot.xStartFs, pal.textMuted)
    H.setTextColor(fPlot.xEndFs, pal.textMuted)

    local hitCount = min(nPts, C.FOCUS_MAX_HITS)
    local hitW = pw / max(1, hitCount)
    for s = 1, C.FOCUS_MAX_HITS do
        local h = fPlot.hits[s]
        if s <= hitCount then
            local idx = (hitCount == 1 or s == 1) and 1
                or (s == hitCount and nPts or max(1, min(nPts, floor(1 + (s - 1) / (hitCount - 1) * (nPts - 1) + 0.5))))
            h._pt = pts[idx]
            h._px = rawScrX[idx]
            h._py = rawScrY[idx]
            h._col = (rawScrY[idx] >= refY) and gainCol or lossCol
            h:ClearAllPoints()
            h:SetPoint("BOTTOMLEFT", fPlot, "BOTTOMLEFT", (s - 1) * hitW, 0)
            h:SetSize(max(4, hitW), ph)
            h:Show()
        else
            h._pt = nil
            h:Hide()
        end
    end
end

function Render.paintInsightCard(view)
    if not (view and view.insightCard and view._snapshot) then return end
    local selRow = Render.findSelectedRow(view)
    if selRow then
        Render.paintInsightFocus(view, selRow)
    else
        view._selectedItemID = nil
        Render.paintInsightOverview(view)
    end
end

function Render.paintRowsOnly(view)
    local hc = view.holdingsCard
    if not (hc and hc.listFrame) then return end
    local pal = H.getPalette()
    local sig = H.themeSig()
    local filtered = view._filteredRows or {}
    local rawH = (hc.listFrame.GetHeight and hc.listFrame:GetHeight()) or 0
    local listH = (rawH > 40) and rawH or (view._layoutListH or 360)
    local cap = max(1, min(C.POOL_ROWS, floor((listH + C.ROW_GAP) / (C.ROW_H + C.ROW_GAP))))
    view._visibleRowCap = cap

    local maxOff = max(0, #filtered - cap)
    local off = H.clamp(view._scrollOffset or 0, 0, maxOff)
    view._scrollOffset = off

    local gainCol = pal.accentGreen or { 0.25, 0.85, 0.45, 1 }
    local lossCol = pal.accentRed or { 0.95, 0.35, 0.35, 1 }
    local warnCol = pal.accentOrange or H.goldInk(pal)
    local gold = H.goldInk(pal)
    local fb = pal.frameBorder or pal.border
    local isCustom = H.isCustomSkin()
    local isLight = (pal.mode == "light")
    local selID = view._selectedItemID

    local rawW = (hc.listFrame.GetWidth and H.safeNum(hc.listFrame:GetWidth(), 0)) or 0
    local listW = (rawW > 120) and rawW or ((view._rightColW and (view._rightColW - 16)) or 360)
    local rowW = max(240, listW - 14)
    local valW = H.clamp(floor(rowW * 0.36), 96, 140)
    local plW = H.clamp(floor(rowW * 0.44), 120, 176)
    local M = ns.StockPortfolioModel
    local st = M and M.GetStore(view._econ) or nil
    local period = (st and st.overviewPeriod == "all") and "all" or "24h"

    for i = 1, C.POOL_ROWS do
        local rf = hc.rows[i]
        local row = (i <= cap) and filtered[off + i] or nil
        rf._row = row
        if row then
            local qd = rf._quickLookData
            if not qd then
                qd = {}
                rf._quickLookData = qd
            end
            qd.itemID = row.itemID
            qd.outputItemID = row.itemID
            qd.name = row.name
            qd.icon = row.icon
            qd.unitAH = row.ahUnit
            rf.data = qd
        else
            rf.data = nil
        end
        if row then
            rf:Show()
            if rf.valTop then rf.valTop:SetWidth(valW) end
            if rf.plTop then rf.plTop:SetWidth(plW) end
            if rf._lastThemeSig ~= sig then
                rf._lastThemeSig = sig
                if rf._bgSurf then
                    rf._bgSurf:UpdateTheme(pal.cardAltBg or pal.cardBg, isCustom and fb or pal.border)
                end
                H.paintRoundedHover(rf.hoverFrame, pal)
                if rf.gakBtn and rf.gakBtn.bg then
                    local sep = pal.separator or pal.border or { 1, 1, 1, 0.2 }
                    rf.gakBtn.bg:SetColorTexture(sep[1], sep[2], sep[3], isLight and 0.16 or 0.14)
                end
            end

            local isSel = (selID ~= nil and row.itemID == selID)
            if rf.activeBg then
                if isSel then
                    rf.activeBg:SetColorTexture(gold[1], gold[2], gold[3], isLight and 0.12 or 0.10)
                    rf.activeBg:Show()
                else
                    rf.activeBg:Hide()
                end
            end
            H.paintFourEdges(rf.activeEdges, gold, 0.90, isSel)

            local qCol = H.qualityRGB(row.quality, pal)
            rf.iconTex:SetTexture(row.icon or ns.QUESTION_ICON or 134400)
            H.paintFourEdges(rf.iconBorder, qCol, 0.80, true)

            rf.nameFs:SetText(row.name or ("Item #" .. tostring(row.itemID)))
            H.setTextColor(rf.nameFs, qCol)

            local ahTag = (row.breakdown and (row.breakdown.ah or 0) > 0) and format(" [AH:%d]", row.breakdown.ah) or ""
            rf.subFs:SetText(format("%s x %d%s", H.fmtMoneyShort(row.ahUnit), row.qty or 0, ahTag))
            H.setTextColor(rf.subFs, pal.textMuted)

            if row.gak ~= nil then
                local srcTag = (row.gakSource == "manual") and "[M] " or ""
                if row.gak == 0 then
                    rf.gakBot:SetText(format("%sAvg Cost: 0g (Farmed)", srcTag))
                    H.setTextColor(rf.gakBot, gainCol)
                else
                    rf.gakBot:SetText(format("%sAvg Cost: %s", srcTag, H.fmtMoneyShort(row.gak)))
                    H.setTextColor(rf.gakBot, pal.textSecondary or pal.text)
                end
            else
                rf.gakBot:SetText("Set Avg Cost")
                H.setTextColor(rf.gakBot, warnCol)
            end

            if row.isOpen then
                if row.ahUnit and row.ahUnit > 0 then
                    rf.valTop:SetText(H.fmtMoneyShort(row.netValue))
                    H.setTextColor(rf.valTop, gold)
                else
                    rf.valTop:SetText("-")
                    H.setTextColor(rf.valTop, pal.textMuted)
                end
            else
                rf.valTop:SetText("Closed")
                H.setTextColor(rf.valTop, pal.textMuted)
            end

            if period == "24h" then
                if row.dayDelta ~= nil then
                    local dc = (row.dayDelta > 0 and gainCol) or (row.dayDelta < 0 and lossCol) or pal.textMuted
                    rf.plTop:SetText(format("%s (%s)", H.fmtMoneyShort(row.dayDelta, true), H.fmtPct(row.dayDeltaPct, true, 1)))
                    H.setTextColor(rf.plTop, dc)
                elseif not row.isOpen then
                    rf.plTop:SetText("0 held")
                    H.setTextColor(rf.plTop, pal.textMuted)
                else
                    rf.plTop:SetText("24H -")
                    H.setTextColor(rf.plTop, pal.textMuted)
                end
            else
                if row.totalPL ~= nil then
                    local pc = (row.totalPL > 0 and gainCol) or (row.totalPL < 0 and lossCol) or pal.textMuted
                    if row.totalPLPct ~= nil then
                        rf.plTop:SetText(format("%s (%s)", H.fmtMoneyShort(row.totalPL, true), H.fmtPct(row.totalPLPct, true, 1)))
                    elseif row.gak == 0 then
                        rf.plTop:SetText(format("%s (Farmed)", H.fmtMoneyShort(row.totalPL, true)))
                    else
                        rf.plTop:SetText(H.fmtMoneyShort(row.totalPL, true))
                    end
                    H.setTextColor(rf.plTop, pc)
                elseif not row.isOpen and row.realizedProfit ~= nil then
                    local pc = (row.realizedProfit > 0 and gainCol) or (row.realizedProfit < 0 and lossCol) or pal.textMuted
                    rf.plTop:SetText("Realized " .. H.fmtMoneyShort(row.realizedProfit, true))
                    H.setTextColor(rf.plTop, pc)
                elseif not row.isOpen then
                    rf.plTop:SetText("0 held")
                    H.setTextColor(rf.plTop, pal.textMuted)
                else
                    rf.plTop:SetText("Profit -")
                    H.setTextColor(rf.plTop, pal.textMuted)
                end
            end

            if rf.dayTop then
                rf.dayTop:SetText("")
                rf.dayTop:Hide()
            end
        else
            rf:Hide()
        end
    end

    if hc.emptyListFs then
        if #filtered == 0 then
            local sum = view._snapshot and view._snapshot.summary
            local hasClosedOnly = (sum and (sum.openCount or 0) == 0 and (sum.closedCount or 0) > 0)
            local M = ns.StockPortfolioModel
            local st = M and M.GetStore(view._econ) or nil
            local msg
            if view._snapshot and #(view._snapshot.rows or {}) == 0 then
                msg = "Click '+ Select Stocks' to choose portfolio items."
            elseif hasClosedOnly and (not st or st.statusFilter == "open") and (view._searchQuery or "") == "" then
                msg = "0 open holdings. Switch to Closed or All above to view closed positions."
            else
                msg = "No holdings match the active filter."
            end
            hc.emptyListFs:SetText(msg)
            H.setTextColor(hc.emptyListFs, pal.textMuted)
            hc.emptyListFs:Show()
        else
            hc.emptyListFs:Hide()
        end
    end

    if hc.scrollbar then
        hc.scrollbar:Update(#filtered, cap, off, listH)
    end
end

function Render.paintHoldings(view)
    local M = ns.StockPortfolioModel
    local snap = view._snapshot
    local hc = view.holdingsCard
    if not (M and snap and hc) then return end
    local pal = H.getPalette()
    local st = M.GetStore(view._econ)
    local period = (st.overviewPeriod == "all") and "all" or "24h"

    for k, b in pairs(hc.statusBtns or {}) do
        if b.SetActive then b:SetActive(st.statusFilter == k) end
    end
    local q = view._searchQuery or ""
    if hc.periodTagFs then
        hc.periodTagFs:SetText((period == "all") and "All-Time Profit" or "24H Profit")
        H.setTextColor(hc.periodTagFs, pal.textMuted)
    end

    if hc.sortBtn and hc.sortBtn.SetText then
        hc.sortBtn:SetText(H.sortLabelFor(st.sortCol, period))
    end
    if hc.sortDirBtn and hc.sortDirBtn.SetText then
        hc.sortDirBtn:SetText(st.sortAsc and "^" or "v")
    end

    if hc.hdrSep then
        local sc = pal.separator or pal.border or { 1, 1, 1, 0.16 }
        hc.hdrSep:SetColorTexture(sc[1], sc[2], sc[3], 0.42)
    end

    view._filteredRows = M.FilterAndSortRows(snap.rows, {
        statusFilter = st.statusFilter,
        search = q,
        sortCol = st.sortCol,
        sortAsc = st.sortAsc,
        overviewPeriod = period,
    })

    if hc.countFs then
        hc.countFs:SetText(format("HOLDINGS (%d)", #view._filteredRows))
        H.setTextColor(hc.countFs, H.goldInk(pal))
    end

    Render.paintRowsOnly(view)
end

---------------------------------------------------------------------------------------------------
-- Zero-Rescan Picker Pipeline: rebuildPickerCandidates -> filterPickerCandidates -> paintPickerRowsOnly
---------------------------------------------------------------------------------------------------
function Render.rebuildPickerCandidates(view, forceRescan)
    local M = ns.StockPortfolioModel
    if not (view and M) then return end
    local scope = view._pickerScope or "portfolio"
    local cacheKey = tostring(view._econ or "") .. "|" .. tostring(scope)
    view._pickerRawCache = view._pickerRawCache or {}
    if forceRescan or not view._pickerRawCache[cacheKey] then
        view._pickerRawCache[cacheKey] = M.BuildRawCandidates({
            econKey = view._econ,
            counts = view._ctx and view._ctx.counts,
            scope = scope,
        })
    end
    Render.filterPickerCandidates(view)
end

function Render.filterPickerCandidates(view)
    local M = ns.StockPortfolioModel
    if not (view and M) then return end
    local scope = view._pickerScope or "portfolio"
    local cacheKey = tostring(view._econ or "") .. "|" .. tostring(scope)
    local raw = (view._pickerRawCache and view._pickerRawCache[cacheKey]) or {}
    view._pickerCandidates = M.FilterCandidates(raw, {
        scope = scope,
        search = view._pickerSearch or "",
    })
end

function Render.paintPickerChrome(view, forceTheme)
    local modal = view and view.pickerModal
    if not modal then return end
    local pal = H.getPalette()
    local sig = H.themeSig()
    if forceTheme or modal._lastThemeSig ~= sig then
        modal._lastThemeSig = sig
        H.paintBaronCard(modal, pal, { skinAlpha = 0.94, edgeAlpha = 0.85 })
        if modal.scopeTrack and modal.scopeTrack._bgSurf then
            modal.scopeTrack._bgSurf:UpdateTheme(pal.cardAltBg, pal.frameBorder or pal.border)
        end
        H.setTextColor(modal.titleFs, H.goldInk(pal))
        H.setTextColor(modal.subFs, pal.textSecondary or pal.textMuted)
        H.setTextColor(modal.searchPh, pal.textMuted)
    end
end

function Render.paintPickerRowsOnly(view)
    local modal = view.pickerModal
    local M = ns.StockPortfolioModel
    if not (modal and M) then return end
    local pal = H.getPalette()
    local sig = H.themeSig()
    Render.paintPickerChrome(view, false)

    local pSearch = view._pickerSearch or ""
    if modal.searchPh then modal.searchPh:SetShown(pSearch == "") end
    if modal.searchClear then modal.searchClear:SetShown(pSearch ~= "") end

    local scope = view._pickerScope or "portfolio"
    for k, b in pairs(modal.scopeBtns or {}) do
        if b.SetActive then b:SetActive(scope == k) end
    end

    local cands = view._pickerCandidates or {}
    local maxOff = max(0, #cands - C.PICKER_ROWS)
    local off = H.clamp(view._pickerOffset or 0, 0, maxOff)
    view._pickerOffset = off

    local visCount = 0
    for i = 1, C.PICKER_ROWS do
        local r = modal.rows[i]
        local cand = cands[off + i]
        r._cand = cand
        if cand then
            visCount = visCount + 1
            r:Show()
            if r._lastThemeSig ~= sig then
                r._lastThemeSig = sig
                if r._bgSurf then r._bgSurf:UpdateTheme(pal.cardAltBg or pal.cardBg, pal.frameBorder or pal.border) end
                H.paintRoundedHover(r.hoverFrame, pal)
            end
            r.checkBadge:SetText(cand.tracked and "[x]" or "[ ]")
            if r.checkBadge.SetActive then r.checkBadge:SetActive(cand.tracked) end
            r.iconTex:SetTexture(cand.icon or ns.QUESTION_ICON or 134400)
            r.nameFs:SetText(cand.name or "")
            H.setTextColor(r.nameFs, H.qualityRGB(cand.quality, pal))
            r.qtyFs:SetText(cand.qty > 0 and ("Qty " .. tostring(cand.qty)) or "0 held")
            H.setTextColor(r.qtyFs, cand.qty > 0 and (pal.textSecondary or pal.text) or pal.textMuted)
            r.valFs:SetText(cand.netValue > 0 and H.fmtMoneyShort(cand.netValue) or H.fmtMoneyShort(cand.ahUnit))
            H.setTextColor(r.valFs, H.goldInk(pal))
        else
            r:Hide()
        end
    end

    if modal.scrollbar then
        local areaH = (modal.listArea and modal.listArea.GetHeight and modal.listArea:GetHeight()) or (C.PICKER_ROWS * C.PICKER_ROW_H)
        if areaH <= 40 then areaH = C.PICKER_ROWS * C.PICKER_ROW_H end
        modal.scrollbar:Update(#cands, C.PICKER_ROWS, off, areaH)
    end

    modal.emptyFs:SetShown(#cands == 0)
    H.setTextColor(modal.emptyFs, pal.textMuted)
    local tc = M.GetTrackedCount(view._econ)
    modal.countFs:SetText(format("Tracking %d investment%s", tc, tc == 1 and "" or "s"))
    H.setTextColor(modal.countFs, H.goldInk(pal))
    if modal.rangeFs then
        modal.rangeFs:SetText(#cands > 0 and format("Showing %d-%d of %d", off + 1, off + visCount, #cands) or "0 items")
        H.setTextColor(modal.rangeFs, pal.textMuted)
    end
end

function Render.paintAll(view, forceTheme, opts)
    if not view then return end
    opts = opts or {}
    local pal = H.getPalette()
    local isCustom = H.isCustomSkin()
    local sig = H.themeSig()

    if forceTheme or view._lastThemeSig ~= sig then
        view._lastThemeSig = sig
        H.paintBaronCard(view.heroCard, pal, { skinAlpha = 0.90 })
        H.paintBaronCard(view.chartCard, pal, { skinAlpha = 0.88 })
        H.paintBaronCard(view.insightCard, pal, { skinAlpha = 0.88 })
        H.paintBaronCard(view.holdingsCard, pal, { skinAlpha = 0.86 })

        local pBg = view.chartCard and view.chartCard.plot and view.chartCard.plot.bg
        if pBg then
            local alt = pal.cardAltBg or { 0.04, 0.11, 0.07, 0.85 }
            pBg:SetColorTexture(alt[1], alt[2], alt[3], isCustom and 0.72 or 0.55)
        end
        if view.heroCard and view.heroCard.periodTrack and view.heroCard.periodTrack._bgSurf then
            view.heroCard.periodTrack._bgSurf:UpdateTheme(pal.cardAltBg, pal.frameBorder or pal.border)
        end
        if view.chartCard and view.chartCard.modeTrack and view.chartCard.modeTrack._bgSurf then
            view.chartCard.modeTrack._bgSurf:UpdateTheme(pal.cardAltBg, pal.frameBorder or pal.border)
        end
        if view.chartCard and view.chartCard.tfTrack and view.chartCard.tfTrack._bgSurf then
            view.chartCard.tfTrack._bgSurf:UpdateTheme(pal.cardAltBg, pal.frameBorder or pal.border)
        end
        if view.chartCard and view.chartCard.valueScopeTrack and view.chartCard.valueScopeTrack._bgSurf then
            view.chartCard.valueScopeTrack._bgSurf:UpdateTheme(pal.cardAltBg, pal.frameBorder or pal.border)
        end
        if view.holdingsCard and view.holdingsCard.statusTrack and view.holdingsCard.statusTrack._bgSurf then
            view.holdingsCard.statusTrack._bgSurf:UpdateTheme(pal.cardAltBg, pal.frameBorder or pal.border)
        end
        if view.holdingsCard and view.holdingsCard.scrollbar then
            view.holdingsCard.scrollbar:ApplyTheme()
        end
    end

    Render.paintHero(view)
    Render.paintChart(view)
    Render.paintInsightCard(view)
    Render.paintHoldings(view)
    if not opts.skipPickerRepaint and H.shown(view.pickerModal) then
        Render.paintPickerChrome(view, forceTheme)
        Render.paintPickerRowsOnly(view)
    end
    if H.shown(view.gakModal) then
        if forceTheme or view.gakModal._lastThemeSig ~= sig then
            view.gakModal._lastThemeSig = sig
            H.paintBaronCard(view.gakModal, pal, { skinAlpha = 0.94, edgeAlpha = 0.85 })
        end
        H.setTextColor(view.gakModal.titleFs, H.goldInk(pal))
        if view.gakModal._quality ~= nil then
            H.setTextColor(view.gakModal.itemFs, H.qualityRGB(view.gakModal._quality, pal))
        end
        H.setTextColor(view.gakModal.helpFs, pal.textMuted)
        H.setTextColor(view.gakModal.previewFs, pal.accentGreen or H.goldInk(pal))
    end
end

---------------------------------------------------------------------------------------------------
-- Public Provider Contract: Create, Refresh, Layout, GetSidebarControls, Invalidate, CloseModals
---------------------------------------------------------------------------------------------------
function SP.Create(parent, ctx)
    if SP._view then
        if type(ctx) == "table" then
            SP._view._ctx = ctx
            SP._view._hostCtx = SP._view._hostCtx or ctx
            if ctx.clearHostSearch then SP._view._hostCtx.clearHostSearch = ctx.clearHostSearch end
            if ctx.openQuickLook then SP._view._hostCtx.openQuickLook = ctx.openQuickLook end
        end
        return SP._view
    end
    local view = _G.CreateFrame("Frame", "MerchantMasterStockPortfolioView", parent)
    view:SetAllPoints(parent)
    view:Hide()

    view._ctx = ctx
    view._hostCtx = ctx
    view._econ = nil
    view._snapshot = nil
    view._filteredRows = {}
    view._scrollOffset = 0
    view._searchQuery = ""
    view._lastHostSearch = ""
    view._selectedItemID = nil
    view._focusTimeframe = "7d"
    view._focusSeries = nil
    view._focusSeriesSnap = nil
    view._focusSeriesKey = nil
    view._pickerScope = "portfolio"
    view._pickerSearch = ""
    view._pickerOffset = 0
    view._pickerRawCache = {}
    view._pickerCandidates = {}
    view._pickerCacheEcon = nil
    view._pickerCacheCut = nil
    view._lastThemeSig = nil
    view._layoutMode = "split"
    view._dirty = false
    view._layoutDirty = false
    view._themeDirty = false
    view._pendingLayoutW = nil
    view._pendingLayoutH = nil
    view._resizePaintTimer = nil

    Builders.heroCard(view)
    Builders.chartCard(view)
    Builders.insightCard(view)
    Builders.holdingsSection(view)
    Builders.pickerModal(view)
    Builders.gakModal(view)

    view._resetFilters = function()
        local M = ns.StockPortfolioModel
        if M then
            local st = M.GetStore(view._econ)
            st.statusFilter = "open"
            st.sortCol = "value"
            st.sortAsc = false
        end
        local hadHostSearch = (view._lastHostSearch or "") ~= "" or (view._searchQuery or "") ~= ""
        view._searchQuery = ""
        view._lastHostSearch = ""
        view._scrollOffset = 0
        local clearFn = (view._ctx and view._ctx.clearHostSearch) or (view._hostCtx and view._hostCtx.clearHostSearch)
        if hadHostSearch and type(clearFn) == "function" then
            pcall(clearFn)
        end
        Render.paintHoldings(view)
    end

    view._openPicker = function()
        view._pickerOffset = 0
        view._pickerRawCache = {}
        Render.rebuildPickerCandidates(view, true)
        Render.paintPickerChrome(view, false)
        Render.paintPickerRowsOnly(view)
        view.pickerModal:Show()
    end

    view._openGakModal = function(row)
        local modal = view.gakModal
        local M = ns.StockPortfolioModel
        if not (modal and row and M) then return end
        local pal = H.getPalette()
        modal._row = row
        modal._itemID = row.itemID
        modal._quality = row.quality or 1
        modal.itemFs:SetText(tostring(row.name or ("Item #" .. tostring(row.itemID))))
        H.setTextColor(modal.itemFs, H.qualityRGB(modal._quality, pal))
        modal._suppress = true
        local curGak = (row.manualGAK ~= nil) and row.manualGAK or row.gak
        modal.input:SetText((curGak ~= nil) and H.fmtMoneyEditable(curGak) or "")
        modal._suppress = false
        local sig = H.themeSig()
        if modal._lastThemeSig ~= sig then
            modal._lastThemeSig = sig
            H.paintBaronCard(modal, pal, { skinAlpha = 0.94, edgeAlpha = 0.85 })
        end
        H.setTextColor(modal.titleFs, H.goldInk(pal))
        H.setTextColor(modal.helpFs, pal.textMuted)
        H.setTextColor(modal.previewFs, pal.accentGreen or H.goldInk(pal))
        modal._syncPreview()
        modal:Show()
        if modal.input.SetFocus then modal.input:SetFocus() end
        if modal.input.HighlightText then modal.input:HighlightText() end
    end

    if view.HookScript then
        view:HookScript("OnShow", function()
            local needLayout = (view._layoutDirty == true)
            local needRefresh = (view._dirty == true)
            local needTheme = (view._themeDirty == true)
            if needLayout then
                view._layoutDirty = false
                SP.Layout(view._pendingLayoutW or view._layoutW, view._pendingLayoutH or view._layoutH, {
                    deferPaint = (needRefresh or needTheme),
                })
            end
            if needRefresh then
                view._themeDirty = false
                SP.Refresh(view._ctx, needTheme and { forceTheme = true } or nil)
            elseif needTheme then
                view._themeDirty = false
                Render.paintAll(view, true)
            end
        end)
        view:HookScript("OnHide", function()
            if view._resizePaintTimer then
                if type(view._resizePaintTimer.Cancel) == "function" then
                    pcall(view._resizePaintTimer.Cancel, view._resizePaintTimer)
                end
                view._resizePaintTimer = nil
                view._layoutDirty = true
            end
            if view.holdingsCard and view.holdingsCard.scrollbar then
                view.holdingsCard.scrollbar:StopDrag()
            end
            SP.CloseModals()
        end)
        view:HookScript("OnSizeChanged", function(self, w, h)
            local nw = H.safeNum(w, 0) or 0
            local nh = H.safeNum(h, 0) or 0
            if nw >= 200 and nh >= 200 and (abs(nw - (self._layoutW or 0)) >= 2 or abs(nh - (self._layoutH or 0)) >= 2) then
                if not H.shown(self) then
                    self._pendingLayoutW = nw
                    self._pendingLayoutH = nh
                    self._layoutDirty = true
                    return
                end
                SP.Layout(nw, nh, { fromResize = true })
            end
        end)
    end

    if ns.Theme and type(ns.Theme.RegisterWidget) == "function" then
        ns.Theme.RegisterWidget(view, function()
            view._lastThemeSig = nil
            if view.pickerModal then view.pickerModal._lastThemeSig = nil end
            if view.gakModal then view.gakModal._lastThemeSig = nil end
            if not H.shown(view) then
                view._themeDirty = true
                return
            end
            view._themeDirty = false
            Render.paintAll(view, true)
        end)
    end
    if ns.Theme and type(ns.Theme.OnCurrencyChanged) == "function" then
        ns.Theme.OnCurrencyChanged(function()
            if H.shown(view) then
                Render.paintAll(view, false)
            else
                view._themeDirty = true
            end
        end)
    end

    SP._view = view
    SP._instances[view] = true

    local initW = (parent and parent.GetWidth and H.safeNum(parent:GetWidth(), 0)) or 0
    local initH = (parent and parent.GetHeight and H.safeNum(parent:GetHeight(), 0)) or 0
    if initW < 300 then initW = 860 end
    if initH < 300 then initH = 620 end
    SP.Layout(initW, initH)
    return view
end

function SP.GetSidebarControls()
    return {}
end

function SP.CloseModals()
    local view = SP._view
    if not view then return end
    if view.pickerModal and view.pickerModal.scrollbar then view.pickerModal.scrollbar:StopDrag() end
    if view.pickerModal and view.pickerModal.Hide then view.pickerModal:Hide() end
    if view.gakModal and view.gakModal.Hide then view.gakModal:Hide() end
    H.hideTooltip()
end

function H.isTrackedRelevant(view, itemIDs)
    if type(itemIDs) ~= "table" then return true end
    if view and H.shown(view.pickerModal) then return true end
    local M = ns.StockPortfolioModel
    local changedIDs, changedNames = {}, {}
    local hasID, hasName = false, false
    local function addID(v)
        local n = H.safeNum(v, nil)
        if n and n > 0 then
            local f = floor(n + 0.5)
            if f >= 1 then changedIDs[f] = true; hasID = true end
        end
    end
    local function addName(v)
        if not H.isSecret(v) and type(v) == "string" and v ~= "" then
            changedNames[v] = true
            hasName = true
        end
    end
    if itemIDs.ids ~= nil or itemIDs.names ~= nil then
        if type(itemIDs.ids) == "table" then
            for k, v in pairs(itemIDs.ids) do
                if v ~= false then
                    if type(v) == "number" then addID(v) else addID(k) end
                end
            end
        end
        if type(itemIDs.names) == "table" then
            for k, v in pairs(itemIDs.names) do
                if v ~= false then
                    if type(v) == "string" then addName(v) else addName(k) end
                end
            end
        end
    else
        for k, v in pairs(itemIDs) do
            if v ~= false then
                if type(v) == "number" then addID(v)
                elseif type(k) == "number" then addID(k)
                elseif type(v) == "string" then addName(v)
                elseif type(k) == "string" then addName(k) end
            end
        end
    end
    if not hasID and not hasName then return false end

    local trackedIDs, trackedNames = {}, {}
    local function markTracked(rawID, optName)
        local n = H.safeNum(rawID, nil)
        local id = (n and n > 0) and floor(n + 0.5) or nil
        if id and id >= 1 then
            trackedIDs[id] = true
            if hasName then
                if type(optName) == "string" and optName ~= "" then
                    trackedNames[optName] = true
                elseif type(ns.ItemName) == "function" then
                    local okN, nm = pcall(ns.ItemName, id)
                    if okN and not H.isSecret(nm) and type(nm) == "string" and nm ~= "" then
                        trackedNames[nm] = true
                    end
                end
            end
        end
    end
    if M and type(M.GetStore) == "function" then
        local st = M.GetStore(view and view._econ or nil)
        if type(st) == "table" and type(st.tracked) == "table" then
            for rawID, entry in pairs(st.tracked) do
                if type(entry) == "table" and entry.enabled ~= false then
                    markTracked(rawID)
                end
            end
        end
    end
    local rows = view and view._snapshot and view._snapshot.rows
    if type(rows) == "table" then
        for i = 1, #rows do
            local r = rows[i]
            if type(r) == "table" then
                markTracked(r.itemID, r.name)
            end
        end
    end
    if hasID then
        for id in pairs(changedIDs) do
            if trackedIDs[id] then return true end
        end
    end
    if hasName then
        for nm in pairs(changedNames) do
            if trackedNames[nm] then return true end
        end
    end
    return false
end

function SP.Invalidate(reason, itemIDs)
    if reason == "items" or reason == "currency" or reason == "equipment"
        or reason == "sellers" or reason == "de_obs" or reason == "cooldown"
        or reason == "skills" or reason == "professions" or reason == "known" or reason == "rep" then
        return
    end
    local view = SP._view
    if type(itemIDs) == "table" and (reason == "ownership" or reason == "item_prices" or reason == "bags") then
        if not H.isTrackedRelevant(view, itemIDs) then
            return
        end
    end
    local M = ns.StockPortfolioModel
    if M then
        if reason == nil or reason == "all" or reason == "economy" or reason == "accounting" then
            if type(M.Invalidate) == "function" then M.Invalidate() end
        elseif reason == "prices" or reason == "item_prices" or reason == "snapshot" or reason == "tsm" or reason == "ah_scan" then
            if type(M.InvalidatePriceHistory) == "function" then M.InvalidatePriceHistory() end
        end
    end
    if view then
        view._dirty = true
        view._pickerRawCache = {}
        view._focusSeries = nil
        view._focusSeriesSnap = nil
        view._focusSeriesKey = nil
    end
end

function SP.Refresh(ctx, opts)
    local view = SP._view
    local M = ns.StockPortfolioModel
    if not (view and M) then return end
    opts = type(opts) == "table" and opts or {}
    if type(ctx) == "table" then
        if view._hostCtx then
            if ctx.clearHostSearch == nil then ctx.clearHostSearch = view._hostCtx.clearHostSearch end
            if ctx.openQuickLook == nil then ctx.openQuickLook = view._hostCtx.openQuickLook end
        end
        view._ctx = ctx
    end
    if type(ctx) == "table" and type(ctx.search) == "string" and ctx.search ~= view._lastHostSearch then
        view._lastHostSearch = ctx.search
        view._searchQuery = ctx.search
        view._scrollOffset = 0
    end
    if not H.shown(view) and opts.forceWhileHidden ~= true then
        view._dirty = true
        return
    end
    if view._resizePaintTimer then
        if type(view._resizePaintTimer.Cancel) == "function" then
            pcall(view._resizePaintTimer.Cancel, view._resizePaintTimer)
        end
        view._resizePaintTimer = nil
    end
    local econ = (type(ctx) == "table" and type(ctx.econInfo) == "table" and (ctx.econInfo.effectiveKey or ctx.econInfo.key)) or nil
    if (type(econ) ~= "string" or econ == "") and type(ns.ResolveEconKey) == "function" then
        local ok, ek = pcall(ns.ResolveEconKey, ctx)
        if ok and type(ek) == "string" and ek ~= "" and not H.isSecret(ek) then econ = ek end
    end
    if type(econ) ~= "string" or econ == "" then
        local curInfo = (type(ns.CurrentEconomyInfo) == "function") and ns.CurrentEconomyInfo() or nil
        econ = (type(curInfo) == "table" and curInfo.effectiveKey) or nil
    end
    local st, resolvedEcon = M.GetStore(econ)
    local nextCut = (st.applyAHCut ~= false)
    local cacheReset = (view._pickerCacheEcon ~= resolvedEcon or view._pickerCacheCut ~= nextCut)
    if cacheReset then
        view._pickerRawCache = {}
        view._pickerCacheEcon = resolvedEcon
        view._pickerCacheCut = nextCut
    end
    view._econ = resolvedEcon
    view._snapshot = M.BuildSnapshot({
        econKey = resolvedEcon,
        counts = type(view._ctx) == "table" and view._ctx.counts or nil,
        timeframe = st.timeframe,
        applyAHCut = nextCut,
    })
    view._dirty = false
    if cacheReset and not opts.skipPickerRepaint and H.shown(view.pickerModal) then
        Render.rebuildPickerCandidates(view, false)
    end
    local forceTheme = (opts.forceTheme == true) or (view._themeDirty == true)
    view._themeDirty = false
    Render.paintAll(view, forceTheme, opts)
end

function SP.Layout(width, height, opts)
    local view = SP._view
    if not view then return end
    opts = type(opts) == "table" and opts or nil
    local w = H.safeNum(width, 0) or 0
    local h = H.safeNum(height, 0) or 0
    if w <= 120 then
        local vw = (view.GetWidth and H.safeNum(view:GetWidth(), 0)) or 0
        if vw > 120 then
            w = vw
        else
            local p = view.GetParent and view:GetParent()
            local gp = p and p.GetParent and p:GetParent()
            local gw = gp and gp.GetWidth and H.safeNum(gp:GetWidth(), 0) or 0
            w = (gw > 360) and max(400, gw - 220) or 860
        end
    end
    if h <= 40 then
        local vh = (view.GetHeight and H.safeNum(view:GetHeight(), 0)) or 0
        if vh > 40 then
            h = vh
        else
            local p = view.GetParent and view:GetParent()
            local gp = p and p.GetParent and p:GetParent()
            local gh = gp and gp.GetHeight and H.safeNum(gp:GetHeight(), 0) or 0
            h = (gh > 300) and max(420, gh - 90) or 620
        end
    end
    w = max(360, floor(w + 0.5))
    h = max(420, floor(h + 0.5))
    if not H.shown(view) and not (opts and opts.forceWhileHidden == true) then
        view._pendingLayoutW = w
        view._pendingLayoutH = h
        view._layoutDirty = true
        return
    end
    view._layoutDirty = false
    view._pendingLayoutW = nil
    view._pendingLayoutH = nil
    view._layoutW = w
    view._layoutH = h

    local hero = view.heroCard
    local chart = view.chartCard
    local insight = view.insightCard
    local hold = view.holdingsCard

    if w >= C.SPLIT_BREAKPOINT then
        view._layoutMode = "split"
        local gap = (w >= 720) and C.COL_GAP or 8
        local leftW
        if w >= 720 then
            leftW = H.clamp(floor((w - gap) * 0.55), 392, max(392, w - gap - 320))
        else
            leftW = max(392, floor((w - gap) * 0.55))
        end
        local rightW = w - gap - leftW
        view._leftColW = leftW
        view._rightColW = rightW

        local heroH = C.HERO_H
        local insightH = (h >= 600) and 144 or 136
        view._insightH = insightH
        local chartH = max(180, h - heroH - insightH - C.CARD_GAP * 2)

        hero:ClearAllPoints()
        hero:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
        hero:SetSize(leftW, heroH)

        insight:ClearAllPoints()
        insight:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
        insight:SetSize(leftW, insightH)

        chart:ClearAllPoints()
        chart:SetPoint("TOPLEFT", hero, "BOTTOMLEFT", 0, -C.CARD_GAP)
        chart:SetPoint("BOTTOMLEFT", insight, "TOPLEFT", 0, C.CARD_GAP)
        chart:SetSize(leftW, chartH)

        hold:ClearAllPoints()
        hold:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
        hold:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
        hold:SetSize(rightW, h)

        if chart.plot then
            chart.plot:SetSize(max(140, leftW - 78), max(80, chartH - 80))
        end
        if insight.focusPlot then
            insight.focusPlot:SetSize(max(120, leftW - 138), max(54, insightH - 48))
        end
        if insight.bePanel then
            insight.bePanel:SetHeight(max(60, insightH - 38))
        end
        if insight.barTrack then
            insight.barTrack:SetSize(max(120, leftW - 24), 15)
        end

        local listH = max(120, h - 74)
        view._layoutListH = listH
        if hold.listFrame then
            hold.listFrame:SetSize(max(120, rightW - 16), listH)
        end
        if hold.scrollbar and hold.scrollbar.track then
            hold.scrollbar.track:SetHeight(listH)
        end
    else
        view._layoutMode = "stacked"
        view._leftColW = w
        view._rightColW = w

        local heroH = (h < 480) and 78 or ((h < 560) and 84 or C.HERO_H)
        local insightH = (h < 480) and 102 or ((h < 580) and 112 or 136)
        view._insightH = insightH
        local minChartH = (h < 480) and 88 or 124
        local chartH = H.clamp(h - heroH - insightH - 188 - C.CARD_GAP * 3, minChartH, 212)
        local holdTop = heroH + C.CARD_GAP + chartH + C.CARD_GAP + insightH + C.CARD_GAP
        local realHoldH = max(96, h - holdTop)

        hero:ClearAllPoints()
        hero:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
        hero:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
        hero:SetSize(w, heroH)

        chart:ClearAllPoints()
        chart:SetPoint("TOPLEFT", hero, "BOTTOMLEFT", 0, -C.CARD_GAP)
        chart:SetPoint("TOPRIGHT", hero, "BOTTOMRIGHT", 0, -C.CARD_GAP)
        chart:SetSize(w, chartH)

        insight:ClearAllPoints()
        insight:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -C.CARD_GAP)
        insight:SetPoint("TOPRIGHT", chart, "BOTTOMRIGHT", 0, -C.CARD_GAP)
        insight:SetSize(w, insightH)

        hold:ClearAllPoints()
        hold:SetPoint("TOPLEFT", insight, "BOTTOMLEFT", 0, -C.CARD_GAP)
        hold:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
        hold:SetSize(w, realHoldH)

        if chart.plot then
            chart.plot:SetSize(max(140, w - 78), max(20, chartH - 80))
        end
        if insight.focusPlot then
            insight.focusPlot:SetSize(max(120, w - 138), max(46, insightH - 48))
        end
        if insight.bePanel then
            insight.bePanel:SetHeight(max(60, insightH - 38))
        end
        if insight.barTrack then
            insight.barTrack:SetSize(max(120, w - 24), 15)
        end

        local listH = max(54, realHoldH - 74)
        view._layoutListH = listH
        if hold.listFrame then
            hold.listFrame:SetSize(max(120, w - 16), listH)
        end
        if hold.scrollbar and hold.scrollbar.track then
            hold.scrollbar.track:SetHeight(listH)
        end
    end

    if view._snapshot and not (opts and opts.deferPaint == true) then
        if opts and opts.fromResize == true and _G.C_Timer and type(_G.C_Timer.NewTimer) == "function" then
            if view._resizePaintTimer and type(view._resizePaintTimer.Cancel) == "function" then
                pcall(view._resizePaintTimer.Cancel, view._resizePaintTimer)
            end
            view._resizePaintTimer = _G.C_Timer.NewTimer(0.05, function()
                view._resizePaintTimer = nil
                if H.shown(view) and view._snapshot then
                    Render.paintHero(view)
                    Render.paintChart(view)
                    Render.paintInsightCard(view)
                    Render.paintRowsOnly(view)
                end
            end)
        else
            if view._resizePaintTimer then
                if type(view._resizePaintTimer.Cancel) == "function" then
                    pcall(view._resizePaintTimer.Cancel, view._resizePaintTimer)
                end
                view._resizePaintTimer = nil
            end
            Render.paintHero(view)
            Render.paintChart(view)
            Render.paintInsightCard(view)
            Render.paintRowsOnly(view)
        end
    end
end

-- Expose targeted internal helpers for unit testing without polluting globals
SP._H = H
SP._Render = Render

if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterStockPortfolio) == "function" then
    _G.MerchantMasterAPI.RegisterStockPortfolio(SP)
end
