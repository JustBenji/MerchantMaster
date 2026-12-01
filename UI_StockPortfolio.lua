-- MerchantMaster UI_StockPortfolio.lua
-- Baron-styled Stock Portfolio tracker replicating DEGIRO portfolio overview:
-- Hero Value + Day +/- badge, Value/Return% performance chart (green/red curve + delta bars),
-- Open/All/Closed holdings table (Price x Qty, GAK, 5% AH Break-Even, Value, Day +/-, Total P/L),
-- plus Select Stocks from Portfolio modal and Edit GAK modal.
-- Pure ASCII, Lua 5.1 safe, zero OnUpdate, pre-allocated pools, all 6 skins supported.

local addonName, ns = ...
ns = ns or {}

local SP = ns.StockPortfolioUI or {}
ns.StockPortfolioUI = SP
SP._instances = setmetatable({}, { __mode = "k" })

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local pcall, ipairs, pairs = pcall, ipairs, pairs

local C = {
    HERO_H = 74,
    CHART_CARD_H = 228,
    TOOLBAR_H = 30,
    HDR_H = 24,
    ROW_H = 42,
    ROW_GAP = 3,
    POOL_ROWS = 24,
    PICKER_ROWS = 10,
    PICKER_ROW_H = 34,
    MAX_CURVE_PTS = 40,
    MAX_CURVE_SEGS = 200,
    MAX_BARS = 90,
    MAX_HITS = 32,
    MAX_X_LABELS = 6,
    QUALITY_DARK = {
        [0] = { 0.62, 0.62, 0.62 },
        [1] = { 1.00, 1.00, 1.00 },
        [2] = { 0.12, 1.00, 0.00 },
        [3] = { 0.00, 0.44, 0.87 },
        [4] = { 0.64, 0.21, 0.93 },
        [5] = { 1.00, 0.50, 0.00 },
    },
    QUALITY_LIGHT = {
        [0] = { 0.38, 0.38, 0.40 },
        [1] = { 0.10, 0.12, 0.16 },
        [2] = { 0.06, 0.50, 0.12 },
        [3] = { 0.00, 0.36, 0.76 },
        [4] = { 0.50, 0.14, 0.76 },
        [5] = { 0.78, 0.36, 0.00 },
    },
    STATUS_TABS = {
        { key = "open",   label = "Open" },
        { key = "all",    label = "All" },
        { key = "closed", label = "Closed" },
    },
    PICKER_TABS = {
        { key = "portfolio", label = "In Portfolio" },
        { key = "tracked",   label = "Tracked" },
        { key = "watchlist", label = "Watchlist" },
    },
    CHART_MODES = {
        { key = "value",  label = "Value" },
        { key = "return", label = "Return %" },
    },
}

local H = {}
local Builders = {}
local Render = {}

---------------------------------------------------------------------------------------------------
-- Helpers: Palette, Fonts, Currency, Secret Guards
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

function H.stripColors(s)
    return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

-- Plain-text full coin format (or stripped FormatCurrency) so SetTextColor drives green/red/gold ink cleanly.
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

-- Formatted money supporting Theme.FormatCurrency for tooltips / hero when color tags are desired.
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

-- Guaranteed compact format (<= 11 chars): drops copper on >=1g and drops silver on >=100g so Y-axis/columns never overflow.
-- Never injects |cff codes so SetTextColor green/red/gold always renders cleanly.
function H.fmtMoneyShort(copper, signed)
    local n = H.safeNum(copper, nil)
    if n == nil then return "-" end
    local neg = n < 0
    local a = floor(abs(n) + 0.5)
    local g = floor(a / 10000)
    local s = floor((a % 10000) / 100)
    local c = a % 100
    local prefix = neg and "-" or ((signed and n > 0) and "+" or "")
    if g >= 100 then
        return format("%s%sg", prefix, H.commaInt(g))
    elseif g > 0 then
        return format("%s%dg %02ds", prefix, g, s)
    elseif s > 0 then
        return format("%s%ds %02dc", prefix, s, c)
    end
    return format("%s%dc", prefix, c)
end

function H.fmtPct(pct, signed)
    local n = H.safeNum(pct, nil)
    if n == nil then return "-" end
    local prefix = (signed and n > 0.005) and "+" or ""
    return format("%s%.2f%%", prefix, n)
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

-- Consistent with UI_DashboardBrief.createCardFrame: NineApple surface on Standard, leather surface + 4 edges on custom Warcraft/Baron skins.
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
        e:SetHeight(1)
        e:SetWidth(1)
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

function H.bindEscapeClose(modal)
    if not modal or type(modal.SetScript) ~= "function" then return end
    local function setKeyCapture(on)
        if _G.InCombatLockdown and _G.InCombatLockdown() then return end
        if modal.EnableKeyboard then pcall(modal.EnableKeyboard, modal, on) end
        if modal.SetPropagateKeyboardInput then pcall(modal.SetPropagateKeyboardInput, modal, true) end
    end
    modal:SetScript("OnShow", function() setKeyCapture(true) end)
    modal:SetScript("OnHide", function()
        setKeyCapture(false)
        if modal.input and modal.input.ClearFocus then pcall(modal.input.ClearFocus, modal.input) end
        if modal.searchBox and modal.searchBox.ClearFocus then pcall(modal.searchBox.ClearFocus, modal.searchBox) end
        modal._itemID = nil
    end)
    modal:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" then
            if not (_G.InCombatLockdown and _G.InCombatLockdown()) and self.SetPropagateKeyboardInput then
                pcall(self.SetPropagateKeyboardInput, self, false)
            end
            self:Hide()
        elseif not (_G.InCombatLockdown and _G.InCombatLockdown()) and self.SetPropagateKeyboardInput then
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

function H.subdivideCurve(points, stepsPerSeg, minY, maxY)
    local Chart = ns.Analytics and ns.Analytics.Chart
    if Chart and type(Chart.SubdivideMonotoneCubic) == "function" then
        return Chart.SubdivideMonotoneCubic(points, stepsPerSeg, minY, maxY)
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
    if seg._isLine and seg.SetStartPoint and seg.SetEndPoint then
        seg:SetThickness(thickness or 2)
        if seg.SetTexture and seg.SetVertexColor then
            local T = ns.Theme
            if T and T.ASSETS and T.ASSETS.line_soft then
                seg:SetTexture(T.ASSETS.line_soft)
                seg:SetVertexColor(r, g, b, a)
            elseif seg.SetColorTexture then
                seg:SetColorTexture(r, g, b, a)
            end
        elseif seg.SetColorTexture then
            seg:SetColorTexture(r, g, b, a)
        end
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

---------------------------------------------------------------------------------------------------
-- Builders: Hero Header, Performance Chart, Holdings Table, Picker & GAK Modals
---------------------------------------------------------------------------------------------------
function Builders.heroCard(view)
    local card = H.makeBaronCard(view, "glass_r10", "cardBg", "borderStrong")
    card:SetHeight(C.HERO_H)
    card:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    card:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)

    local eyebrow = H.makeFS(card, 10, "semibold", "LEFT")
    eyebrow:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -9)
    eyebrow:SetText("STOCK PORTFOLIO")
    card.eyebrow = eyebrow

    local selectBtn = H.makeBtn(card, "+ Select Stocks", 132, 26, "primary", function()
        view._openPicker()
    end, { fontSize = 11.5, radius = 8, weight = "semibold" })
    selectBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -12)
    selectBtn:SetScript("OnEnter", function(self)
        H.openItemTooltip(self, nil, "Select Portfolio Investments", {
            "Choose items from your bags, bank, mail, AH lots, or Watchlist to track like stocks.",
        })
    end)
    selectBtn:SetScript("OnLeave", H.hideTooltip)
    card.selectBtn = selectBtn

    local feePill = H.makeBtn(card, "5% AH Fee: ON", 104, 22, "secondary", function()
        local M = ns.StockPortfolioModel
        if not M then return end
        local st = M.GetStore(view._econ)
        st.applyAHCut = not (st.applyAHCut ~= false)
        SP.Refresh(view._ctx)
    end, { fontSize = 10, pill = true })
    feePill:SetPoint("RIGHT", selectBtn, "LEFT", -8, 0)
    feePill:SetScript("OnEnter", function(self)
        H.openItemTooltip(self, nil, "5% Auction House Cut", {
            "When ON, Stock Value, Day +/-, P/L, and Break-Even prices include the 5% AH fee (x 0.95).",
            "Break-Even AH = ceil(GAK / 0.95) so selling at Break-Even nets your full GAK.",
        })
    end)
    feePill:SetScript("OnLeave", H.hideTooltip)
    card.feePill = feePill

    local totalValFs = H.makeFS(card, 22, "bold", "LEFT")
    totalValFs:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -26)
    totalValFs:SetText("0c")
    card.totalValFs = totalValFs

    local dayBadge = (ns.Theme and ns.Theme.CreateBadgePill)
        and ns.Theme.CreateBadgePill(card, "+0c (+0.00%)", "neutral", { height = 20, fontSize = 10.5, weight = "semibold", padX = 12, minWidth = 96 })
        or nil
    if dayBadge then
        dayBadge.frame:SetPoint("LEFT", totalValFs, "RIGHT", 10, 0)
    end
    card.dayBadge = dayBadge

    local statusMetaFs = H.makeFS(card, 10, "regular", "RIGHT")
    statusMetaFs:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -14, 8)
    card.statusMetaFs = statusMetaFs

    local subLineFs = H.makeFS(card, 11, "regular", "LEFT")
    subLineFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 14, 8)
    subLineFs:SetPoint("RIGHT", statusMetaFs, "LEFT", -12, 0)
    card.subLineFs = subLineFs

    view.heroCard = card
    return card
end

function Builders.chartCard(view)
    local card = H.makeBaronCard(view, "glass_r10", "cardBg", "border")
    card:SetHeight(C.CHART_CARD_H)
    card:SetPoint("TOPLEFT", view.heroCard, "BOTTOMLEFT", 0, -8)
    card:SetPoint("TOPRIGHT", view.heroCard, "BOTTOMRIGHT", 0, -8)

    local modeTrack = _G.CreateFrame("Frame", nil, card)
    modeTrack:SetSize(164, 24)
    modeTrack:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -9)
    if ns.Theme and ns.Theme.NineApple then
        modeTrack._bgSurf = ns.Theme.NineApple(modeTrack, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    card.modeTrack = modeTrack
    card.modeBtns = {}
    for idx, spec in ipairs(C.CHART_MODES) do
        local b = H.makeBtn(modeTrack, spec.label, 78, 20, "secondary", function()
            local M = ns.StockPortfolioModel
            if not M then return end
            M.GetStore(view._econ).chartMode = spec.key
            Render.paintAll(view)
        end, { fontSize = 10.5, radius = 6 })
        b:SetPoint("LEFT", modeTrack, "LEFT", 3 + (idx - 1) * 79, 0)
        card.modeBtns[spec.key] = b
    end

    card.tfBtns = {}
    local M = ns.StockPortfolioModel
    local tfs = (M and M.TIMEFRAMES) or {
        { key = "24h", label = "24H" }, { key = "7d", label = "7D" },
        { key = "14d", label = "14D" }, { key = "30d", label = "30D" }, { key = "all", label = "ALL" },
    }
    local rightAnchor = nil
    for i = #tfs, 1, -1 do
        local tf = tfs[i]
        local b = H.makeBtn(card, tf.label, 38, 22, "secondary", function()
            local mod = ns.StockPortfolioModel
            if not mod then return end
            mod.GetStore(view._econ).timeframe = tf.key
            SP.Refresh(view._ctx)
        end, { fontSize = 10, radius = 6 })
        if not rightAnchor then
            b:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -10)
        else
            b:SetPoint("RIGHT", rightAnchor, "LEFT", -4, 0)
        end
        rightAnchor = b
        card.tfBtns[tf.key] = b
    end

    local headlineFs = H.makeFS(card, 18, "bold", "LEFT")
    headlineFs:SetPoint("LEFT", modeTrack, "RIGHT", 14, 0)
    card.headlineFs = headlineFs

    local infoBtn = H.makeBtn(card, "?", 18, 18, "ghost", nil, { fontSize = 10, pill = true })
    infoBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -10, 0)
    infoBtn:SetScript("OnEnter", function(self)
        H.openItemTooltip(self, nil, "Performance & Break-Even Math", {
            "Value mode: Market value of held stock qty over time.",
            "Return % mode: Gain/loss % against your GAK cost basis (or period start if GAK unset).",
            "Break-Even AH = ceil(GAK / 0.95) when 5% AH fee is active.",
            "Bars along the baseline show period-over-period changes.",
        })
    end)
    infoBtn:SetScript("OnLeave", H.hideTooltip)
    card.infoBtn = infoBtn

    local periodLblFs = H.makeFS(card, 11, "regular", "LEFT")
    periodLblFs:SetPoint("LEFT", headlineFs, "RIGHT", 8, 0)
    periodLblFs:SetPoint("RIGHT", infoBtn, "LEFT", -6, 0)
    card.periodLblFs = periodLblFs

    -- Plot Area (84px right gutter fits comma-grouped g/s Y-axis labels without clipping)
    local plot = _G.CreateFrame("Frame", nil, card)
    plot:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -40)
    plot:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -84, 24)
    local plotBg = plot:CreateTexture(nil, "BACKGROUND", nil, 0)
    plotBg:SetAllPoints(plot)
    plot.bg = plotBg

    local zeroLine = plot:CreateTexture(nil, "BORDER", nil, 0)
    zeroLine:SetHeight(1)
    zeroLine:Hide()
    plot.zeroLine = zeroLine

    local midGrid = plot:CreateTexture(nil, "BORDER", nil, 0)
    midGrid:SetHeight(1)
    midGrid:Hide()
    plot.midGrid = midGrid

    -- Right Y axis labels (Top, Midpoint aligned with midGrid, Bottom), clamped inside card
    card.yTopFs = H.makeFS(card, 10, "regular", "RIGHT")
    card.yTopFs:SetPoint("TOPLEFT", plot, "TOPRIGHT", 6, 0)
    card.yTopFs:SetPoint("RIGHT", card, "RIGHT", -8, 0)
    card.yMidFs = H.makeFS(card, 10, "regular", "RIGHT")
    card.yMidFs:SetPoint("LEFT", plot, "RIGHT", 6, 0)
    card.yMidFs:SetPoint("RIGHT", card, "RIGHT", -8, 0)
    card.yBotFs = H.makeFS(card, 10, "regular", "RIGHT")
    card.yBotFs:SetPoint("BOTTOMLEFT", plot, "BOTTOMRIGHT", 6, 0)
    card.yBotFs:SetPoint("RIGHT", card, "RIGHT", -8, 0)

    plot.fillStrips = {}
    for i = 1, C.MAX_BARS do
        local f = plot:CreateTexture(nil, "BACKGROUND", nil, 2)
        f:Hide()
        plot.fillStrips[i] = f
    end

    plot.bars = {}
    for i = 1, C.MAX_BARS do
        local b = plot:CreateTexture(nil, "ARTWORK", nil, 0)
        b:Hide()
        plot.bars[i] = b
    end

    plot.curveSegs = {}
    local canLine = (type(plot.CreateLine) == "function")
    for i = 1, C.MAX_CURVE_SEGS do
        local seg = canLine and plot:CreateLine(nil, "ARTWORK", nil, 2) or plot:CreateTexture(nil, "ARTWORK", nil, 2)
        seg._isLine = canLine
        seg:Hide()
        plot.curveSegs[i] = seg
    end

    plot.xLabels = {}
    for i = 1, C.MAX_X_LABELS do
        local xfs = H.makeFS(card, 10, "regular", "CENTER")
        xfs:Hide()
        plot.xLabels[i] = xfs
    end

    local hoverLine = plot:CreateTexture(nil, "OVERLAY", nil, 1)
    hoverLine:SetWidth(1)
    hoverLine:Hide()
    plot.hoverLine = hoverLine

    local hoverDot = plot:CreateTexture(nil, "OVERLAY", nil, 2)
    hoverDot:SetSize(8, 8)
    if ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill then
        hoverDot:SetTexture(ns.Theme.ASSETS.circle_fill)
    end
    hoverDot:Hide()
    plot.hoverDot = hoverDot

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
    local emptyFs = H.makeFS(emptyBox, 12, "regular", "CENTER")
    emptyFs:SetPoint("CENTER", emptyBox, "CENTER", 0, 14)
    emptyFs:SetText("Select items from your portfolio to track performance and GAK.")
    local emptyBtn = H.makeBtn(emptyBox, "+ Select Stocks from Portfolio", 204, 26, "primary", function()
        view._openPicker()
    end, { fontSize = 11 })
    emptyBtn:SetPoint("TOP", emptyFs, "BOTTOM", 0, -8)
    emptyBox.fs = emptyFs
    emptyBox.btn = emptyBtn
    emptyBox:Hide()
    plot.emptyBox = emptyBox

    card.plot = plot
    view.chartCard = card
    return card
end

function Builders.holdingsSection(view)
    local card = H.makeBaronCard(view, "glass_r10", "cardBg", "border")
    card:SetPoint("TOPLEFT", view.chartCard, "BOTTOMLEFT", 0, -8)
    card:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

    -- Filter toolbar
    local statusTrack = _G.CreateFrame("Frame", nil, card)
    statusTrack:SetSize(184, 22)
    statusTrack:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -8)
    if ns.Theme and ns.Theme.NineApple then
        statusTrack._bgSurf = ns.Theme.NineApple(statusTrack, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    card.statusTrack = statusTrack
    card.statusBtns = {}
    for idx, spec in ipairs(C.STATUS_TABS) do
        local b = H.makeBtn(statusTrack, spec.label, 58, 18, "secondary", function()
            local M = ns.StockPortfolioModel
            if not M then return end
            M.GetStore(view._econ).statusFilter = spec.key
            view._scrollOffset = 0
            Render.paintHoldings(view)
        end, { fontSize = 10, radius = 6 })
        b:SetPoint("LEFT", statusTrack, "LEFT", 3 + (idx - 1) * 60, 0)
        card.statusBtns[spec.key] = b
    end

    local searchBox = _G.CreateFrame("EditBox", "MerchantMasterStockPortfolioSearchBox", card, "InputBoxTemplate")
    searchBox:SetSize(210, 22)
    searchBox:SetPoint("LEFT", statusTrack, "RIGHT", 10, 0)
    if searchBox.SetAutoFocus then searchBox:SetAutoFocus(false) end
    if searchBox.SetMaxLetters then searchBox:SetMaxLetters(64) end
    if ns.Theme and type(ns.Theme.StyleEditBox) == "function" then
        ns.Theme.StyleEditBox(searchBox, { pill = false, border = true, fontSize = 11, leftInset = 8, rightInset = 24 })
    end
    local searchPh = H.makeFS(searchBox, 10.5, "regular", "LEFT")
    searchPh:SetPoint("LEFT", searchBox, "LEFT", 9, 0)
    searchPh:SetPoint("RIGHT", searchBox, "RIGHT", -22, 0)
    searchPh:SetText("Filter holdings...")
    local searchClear = H.makeBtn(searchBox, "x", 18, 18, "ghost", function()
        view._searchQuery = ""
        view._suppressSearch = true
        searchBox:SetText("")
        view._suppressSearch = false
        if searchBox.ClearFocus then searchBox:ClearFocus() end
        view._scrollOffset = 0
        Render.paintHoldings(view)
    end, { fontSize = 10, radius = 6 })
    searchClear:SetPoint("RIGHT", searchBox, "RIGHT", -2, 0)
    searchClear:Hide()

    searchBox:SetScript("OnTextChanged", function(self)
        if view._suppressSearch then return end
        local ok, txt = pcall(self.GetText, self)
        if not ok or H.isSecret(txt) then return end
        local nextQ = tostring(txt or "")
        if nextQ ~= (view._searchQuery or "") then
            view._searchQuery = nextQ
            view._scrollOffset = 0
            Render.paintHoldings(view)
        end
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        if (view._searchQuery or "") ~= "" then searchClear:Click("LeftButton") end
        if self.ClearFocus then self:ClearFocus() end
    end)
    card.searchBox = searchBox
    card.searchPh = searchPh
    card.searchClear = searchClear

    local resetBtn = H.makeBtn(card, "Reset", 58, 22, "secondary", function()
        view._resetFilters()
    end, { fontSize = 10, radius = 6 })
    resetBtn:SetPoint("LEFT", searchBox, "RIGHT", 6, 0)
    resetBtn:SetScript("OnEnter", function(self)
        H.openItemTooltip(self, nil, "Reset Filters", {
            "Resets status filter (Open), sort order (Stock Value), and search query.",
        })
    end)
    resetBtn:SetScript("OnLeave", H.hideTooltip)
    card.resetBtn = resetBtn

    local hintFs = H.makeFS(card, 10.5, "regular", "RIGHT")
    hintFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -12)
    hintFs:SetPoint("LEFT", resetBtn, "RIGHT", 10, 0)
    card.hintFs = hintFs

    -- Column header bar: TOPRIGHT -20 and rightmost header -8 (= -28 from card right, matching row columns)
    local hdrBar = _G.CreateFrame("Frame", nil, card)
    hdrBar:SetHeight(C.HDR_H)
    hdrBar:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -34)
    hdrBar:SetPoint("TOPRIGHT", card, "TOPRIGHT", -20, -34)
    local hdrSep = hdrBar:CreateTexture(nil, "BORDER", nil, 1)
    hdrSep:SetPoint("BOTTOMLEFT", hdrBar, "BOTTOMLEFT", 0, 0)
    hdrSep:SetPoint("BOTTOMRIGHT", hdrBar, "BOTTOMRIGHT", 0, 0)
    hdrSep:SetHeight(1)
    hdrBar.sep = hdrSep
    card.hdrBar = hdrBar

    local colSpecs = {
        { key = "priceQty", label = "Holding / AH x Qty", width = nil, align = "LEFT" },
        { key = "gak",      label = "GAK / Break-Even",   width = 136, align = "RIGHT" },
        { key = "value",    label = "Stock Value",        width = 128, align = "RIGHT" },
        { key = "dayDelta", label = "Day +/-",            width = 124, align = "RIGHT" },
        { key = "totalPL",  label = "Total P/L",          width = 134, align = "RIGHT" },
    }
    card.hdrBtns = {}
    local colRight = nil
    for i = #colSpecs, 2, -1 do
        local cs = colSpecs[i]
        local hb = _G.CreateFrame("Button", nil, hdrBar)
        hb:SetSize(cs.width, C.HDR_H)
        if not colRight then
            hb:SetPoint("TOPRIGHT", hdrBar, "TOPRIGHT", -8, 0)
        else
            hb:SetPoint("RIGHT", colRight, "LEFT", -8, 0)
        end
        local hfs = H.makeFS(hb, 10, "semibold", cs.align)
        hfs:SetAllPoints(hb)
        hfs:SetText(cs.label)
        hb.fs = hfs
        hb._baseLabel = cs.label
        hb._colKey = cs.key
        hb:SetScript("OnClick", function() Render.toggleSort(view, cs.key) end)
        hb:SetScript("OnEnter", function(self)
            H.setTextColor(self.fs, H.getPalette().text)
            H.openItemTooltip(self, nil, "Sort by " .. cs.label, { "Click to toggle ascending/descending sort." })
        end)
        hb:SetScript("OnLeave", function()
            H.hideTooltip()
            Render.paintHeaderColors(view)
        end)
        card.hdrBtns[i] = hb
        colRight = hb
    end
    do
        local cs = colSpecs[1]
        local hb = _G.CreateFrame("Button", nil, hdrBar)
        hb:SetHeight(C.HDR_H)
        hb:SetPoint("TOPLEFT", hdrBar, "TOPLEFT", 42, 0)
        hb:SetPoint("RIGHT", colRight, "LEFT", -8, 0)
        local hfs = H.makeFS(hb, 10, "semibold", "LEFT")
        hfs:SetAllPoints(hb)
        hfs:SetText(cs.label)
        hb.fs = hfs
        hb._baseLabel = cs.label
        hb._colKey = cs.key
        hb:SetScript("OnClick", function() Render.toggleSort(view, cs.key) end)
        hb:SetScript("OnEnter", function(self)
            H.setTextColor(self.fs, H.getPalette().text)
            H.openItemTooltip(self, nil, "Sort by " .. cs.label, { "Click to toggle ascending/descending sort." })
        end)
        hb:SetScript("OnLeave", function()
            H.hideTooltip()
            Render.paintHeaderColors(view)
        end)
        card.hdrBtns[1] = hb
    end

    -- List viewport + pooled rows + slim scrollbar
    local listFrame = _G.CreateFrame("Frame", nil, card)
    listFrame:SetHeight(260)
    listFrame:SetPoint("TOPLEFT", hdrBar, "BOTTOMLEFT", 0, -4)
    listFrame:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 8)
    if listFrame.EnableMouseWheel then listFrame:EnableMouseWheel(true) end
    listFrame:SetScript("OnMouseWheel", function(_, delta)
        local filtered = view._filteredRows or {}
        local vis = max(1, view._visibleRowCap or 1)
        local maxOff = max(0, #filtered - vis)
        local nextOff = H.clamp((view._scrollOffset or 0) - (delta or 0), 0, maxOff)
        if nextOff ~= (view._scrollOffset or 0) then
            view._scrollOffset = nextOff
            Render.paintRowsOnly(view)
        end
    end)
    card.listFrame = listFrame

    local scrollTrack = listFrame:CreateTexture(nil, "BACKGROUND", nil, 1)
    scrollTrack:SetPoint("TOPRIGHT", listFrame, "TOPRIGHT", -2, 0)
    scrollTrack:SetPoint("BOTTOMRIGHT", listFrame, "BOTTOMRIGHT", -2, 0)
    scrollTrack:SetWidth(4)
    scrollTrack:Hide()
    local scrollThumb = listFrame:CreateTexture(nil, "ARTWORK", nil, 2)
    scrollThumb:SetWidth(4)
    scrollThumb:Hide()
    card.scrollTrack = scrollTrack
    card.scrollThumb = scrollThumb

    local emptyListFs = H.makeFS(listFrame, 12, "regular", "CENTER")
    emptyListFs:SetPoint("CENTER", listFrame, "CENTER", 0, 0)
    emptyListFs:SetWidth(480)
    emptyListFs:SetText("No holdings match the active filter.")
    emptyListFs:Hide()
    card.emptyListFs = emptyListFs

    card.rows = {}
    for i = 1, C.POOL_ROWS do
        local row = _G.CreateFrame("Button", nil, listFrame)
        row:SetHeight(C.ROW_H)
        row:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 0, -((i - 1) * (C.ROW_H + C.ROW_GAP)))
        row:SetPoint("TOPRIGHT", listFrame, "TOPRIGHT", -10, -((i - 1) * (C.ROW_H + C.ROW_GAP)))
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        if ns.Theme and type(ns.Theme.NineApple) == "function" then
            row._bgSurf = ns.Theme.NineApple(row, "glass_r8", "cardAltBg", "border", { noSpecular = true })
        end
        row.hoverFrame = H.makeRoundedHover(row, "glass_r8")

        local icon = row:CreateTexture(nil, "ARTWORK", nil, 1)
        icon:SetSize(26, 26)
        icon:SetPoint("LEFT", row, "LEFT", 8, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.iconTex = icon

        -- 4 right numeric columns (2 stacked lines each, aligned with hdrBar right edge)
        local plTop = H.makeFS(row, 11.5, "semibold", "RIGHT")
        plTop:SetSize(134, 15)
        plTop:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -5)
        local plBot = H.makeFS(row, 10, "regular", "RIGHT")
        plBot:SetSize(134, 14)
        plBot:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 5)
        row.plTop, row.plBot = plTop, plBot

        local dayTop = H.makeFS(row, 11.5, "semibold", "RIGHT")
        dayTop:SetSize(124, 15)
        dayTop:SetPoint("RIGHT", plTop, "LEFT", -8, 0)
        local dayBot = H.makeFS(row, 10, "regular", "RIGHT")
        dayBot:SetSize(124, 14)
        dayBot:SetPoint("RIGHT", plBot, "LEFT", -8, 0)
        row.dayTop, row.dayBot = dayTop, dayBot

        local valTop = H.makeFS(row, 11.5, "bold", "RIGHT")
        valTop:SetSize(128, 15)
        valTop:SetPoint("RIGHT", dayTop, "LEFT", -8, 0)
        local valBot = H.makeFS(row, 10, "regular", "RIGHT")
        valBot:SetSize(128, 14)
        valBot:SetPoint("RIGHT", dayBot, "LEFT", -8, 0)
        row.valTop, row.valBot = valTop, valBot

        local gakBtn = _G.CreateFrame("Button", nil, row)
        gakBtn:SetSize(136, C.ROW_H - 4)
        gakBtn:SetPoint("RIGHT", row, "RIGHT", -(8 + 134 + 8 + 124 + 8 + 128 + 8), 0)
        local gakTop = H.makeFS(gakBtn, 11, "semibold", "RIGHT")
        gakTop:SetSize(136, 15)
        gakTop:SetPoint("TOPRIGHT", gakBtn, "TOPRIGHT", 0, -3)
        local gakBot = H.makeFS(gakBtn, 10, "regular", "RIGHT")
        gakBot:SetSize(136, 14)
        gakBot:SetPoint("BOTTOMRIGHT", gakBtn, "BOTTOMRIGHT", 0, 3)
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
            H.openItemTooltip(self, nil, "GAK & 5% AH Break-Even", {
                "GAK (avg buy): " .. H.fmtMoney(r.gak),
                "Source: " .. tostring(r.gakSource or "none"),
                "Break-Even AH Price: " .. H.fmtMoney(r.breakEvenAH),
                "Click to edit manual GAK override.",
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
        row.gakBtn, row.gakTop, row.gakBot = gakBtn, gakTop, gakBot

        local nameFs = H.makeFS(row, 12, "semibold", "LEFT")
        nameFs:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 2)
        nameFs:SetPoint("RIGHT", gakBtn, "LEFT", -8, 0)
        nameFs:SetHeight(16)
        row.nameFs = nameFs

        local subFs = H.makeFS(row, 10, "regular", "LEFT")
        subFs:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, -2)
        subFs:SetPoint("RIGHT", gakBtn, "LEFT", -8, 0)
        subFs:SetHeight(14)
        row.subFs = subFs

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
            if view._ctx and type(view._ctx.openQuickLook) == "function" then
                view._ctx.openQuickLook("item", self.data or {
                    itemID = r.itemID,
                    outputItemID = r.itemID,
                    name = r.name,
                    icon = r.icon,
                    unitAH = r.ahUnit,
                }, { owner = self })
            end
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
                lines[#lines + 1] = format("Net After 5%% AH Fee: %s (-%s fee)", H.fmtMoney(r.netValue), H.fmtMoney(r.ahFeeTotal))
            end
            if r.gak then
                lines[#lines + 1] = format("GAK (%s): %s  |  Break-Even AH: %s", tostring(r.gakSource), H.fmtMoney(r.gak), H.fmtMoney(r.breakEvenAH))
                lines[#lines + 1] = format("Unrealized P/L: %s (%s)", H.fmtMoney(r.totalPL, true), H.fmtPct(r.totalPLPct, true))
            else
                lines[#lines + 1] = "GAK: Not set (click GAK column or Shift-click row to set buy cost)"
            end
            if not r.isOpen and r.realizedProfit ~= nil then
                lines[#lines + 1] = format("Ledger Realized Profit: %s", H.fmtMoney(r.realizedProfit, true))
            end
            lines[#lines + 1] = "Click: Quick Look  |  Shift-Click: Edit GAK  |  Right-Click: Options"
            H.openItemTooltip(self, r.itemID, r.name, lines)
        end)
        row:SetScript("OnLeave", H.hideTooltip)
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

    modal.scopeBtns = {}
    local sx = 16
    for _, tab in ipairs(C.PICKER_TABS) do
        local b = H.makeBtn(modal, tab.label, 90, 22, "secondary", function()
            view._pickerScope = tab.key
            view._pickerOffset = 0
            Render.paintPicker(view)
        end, { fontSize = 10.5, radius = 6 })
        b:SetPoint("TOPLEFT", modal, "TOPLEFT", sx, -48)
        modal.scopeBtns[tab.key] = b
        sx = sx + 94
    end

    local pSearch = _G.CreateFrame("EditBox", "MerchantMasterStockPickerSearchBox", modal, "InputBoxTemplate")
    pSearch:SetHeight(22)
    pSearch:SetPoint("TOPLEFT", modal, "TOPLEFT", sx + 4, -48)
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
        Render.paintPicker(view)
    end, { fontSize = 10, radius = 6 })
    pSearchClear:SetPoint("RIGHT", pSearch, "RIGHT", -2, 0)
    pSearchClear:Hide()

    pSearch:SetScript("OnTextChanged", function(self)
        if modal._suppressSearch then return end
        local ok, txt = pcall(self.GetText, self)
        if not ok or H.isSecret(txt) then return end
        view._pickerSearch = tostring(txt or "")
        view._pickerOffset = 0
        Render.paintPicker(view)
    end)
    pSearch:SetScript("OnEscapePressed", function(self)
        if (view._pickerSearch or "") ~= "" then pSearchClear:Click("LeftButton") end
        if self.ClearFocus then self:ClearFocus() end
    end)
    modal.searchBox = pSearch
    modal.searchPh = pSearchPh
    modal.searchClear = pSearchClear

    local listArea = _G.CreateFrame("Frame", nil, modal)
    listArea:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -78)
    listArea:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -16, 46)
    if listArea.EnableMouseWheel then listArea:EnableMouseWheel(true) end
    listArea:SetScript("OnMouseWheel", function(_, delta)
        local cands = view._pickerCandidates or {}
        local maxOff = max(0, #cands - C.PICKER_ROWS)
        local nxt = H.clamp((view._pickerOffset or 0) - (delta or 0), 0, maxOff)
        if nxt ~= (view._pickerOffset or 0) then
            view._pickerOffset = nxt
            Render.paintPicker(view)
        end
    end)
    modal.listArea = listArea

    local pTrack = listArea:CreateTexture(nil, "BACKGROUND", nil, 1)
    pTrack:SetPoint("TOPRIGHT", listArea, "TOPRIGHT", -1, 0)
    pTrack:SetPoint("BOTTOMRIGHT", listArea, "BOTTOMRIGHT", -1, 0)
    pTrack:SetWidth(4)
    pTrack:Hide()
    local pThumb = listArea:CreateTexture(nil, "ARTWORK", nil, 2)
    pThumb:SetWidth(4)
    pThumb:Hide()
    modal.scrollTrack, modal.scrollThumb = pTrack, pThumb

    local pEmptyFs = H.makeFS(listArea, 12, "regular", "CENTER")
    pEmptyFs:SetPoint("CENTER", listArea, "CENTER", 0, 0)
    pEmptyFs:SetWidth(420)
    pEmptyFs:SetText("No matching items found in this scope.")
    pEmptyFs:Hide()
    modal.emptyFs = pEmptyFs

    modal.rows = {}
    for i = 1, C.PICKER_ROWS do
        local r = _G.CreateFrame("Button", nil, listArea)
        r:SetHeight(C.PICKER_ROW_H)
        r:SetPoint("TOPLEFT", listArea, "TOPLEFT", 0, -((i - 1) * C.PICKER_ROW_H))
        r:SetPoint("TOPRIGHT", listArea, "TOPRIGHT", -8, -((i - 1) * C.PICKER_ROW_H))
        if ns.Theme and ns.Theme.NineApple then
            r._bgSurf = ns.Theme.NineApple(r, "glass_r8", "cardAltBg", "border", { noSpecular = true })
        end
        r.hoverFrame = H.makeRoundedHover(r, "glass_r8")

        local checkBadge = H.makeBtn(r, "[ ]", 28, 22, "secondary", function(self)
            local cand = self:GetParent() and self:GetParent()._cand
            if cand and ns.StockPortfolioModel then
                ns.StockPortfolioModel.ToggleTracked(cand.itemID, view._econ)
                Render.paintPicker(view)
                SP.Refresh(view._ctx)
            end
        end, { fontSize = 10.5, radius = 6 })
        checkBadge:SetPoint("LEFT", r, "LEFT", 6, 0)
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
            local cand = self._cand
            if not cand or not ns.StockPortfolioModel then return end
            ns.StockPortfolioModel.ToggleTracked(cand.itemID, view._econ)
            Render.paintPicker(view)
            SP.Refresh(view._ctx)
        end)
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
    modal:SetSize(360, 178)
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
    titleFs:SetText("Edit GAK (Average Buy Price)")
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
    helpFs:SetText("Enter buy cost per unit (e.g. 12g 50s, 4.5g, or 50000):")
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
        if copper then
            local be = M.ComputeBreakEven(copper, cut)
            previewFs:SetText(format("GAK: %s  |  Break-Even AH%s: %s",
                H.fmtMoneyPlain(copper), cut and " (5%)" or "", H.fmtMoneyPlain(be)))
        else
            previewFs:SetText("Enter a valid gold/silver/copper amount or click Use Auto.")
        end
    end

    input:SetScript("OnTextChanged", function()
        if not modal._suppress then syncPreview() end
    end)

    local saveBtn = H.makeBtn(modal, "Save GAK", 96, 26, "primary", function()
        local M = ns.StockPortfolioModel
        if not (M and modal._itemID) then return end
        local ok, raw = pcall(input.GetText, input)
        local copper = (ok and not H.isSecret(raw)) and M.ParseCopperInput(raw) or nil
        if copper then
            M.SetManualGAK(modal._itemID, copper, view._econ)
            modal:Hide()
            SP.Refresh(view._ctx)
        else
            previewFs:SetText("Invalid price format. Try 12g 50s or 15000.")
        end
    end, { fontSize = 11 })
    saveBtn:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 16, 12)
    input:SetScript("OnEnterPressed", function() saveBtn:Click("LeftButton") end)
    input:SetScript("OnEscapePressed", function() modal:Hide() end)

    local autoBtn = H.makeBtn(modal, "Use Auto", 86, 26, "secondary", function()
        local M = ns.StockPortfolioModel
        if not (M and modal._itemID) then return end
        M.SetManualGAK(modal._itemID, nil, view._econ)
        modal:Hide()
        SP.Refresh(view._ctx)
    end, { fontSize = 11 })
    autoBtn:SetPoint("LEFT", saveBtn, "RIGHT", 8, 0)

    local cancelBtn = H.makeBtn(modal, "Cancel", 80, 26, "secondary", function() modal:Hide() end, { fontSize = 11 })
    cancelBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -16, 12)

    modal._syncPreview = syncPreview
    modal.saveBtn, modal.autoBtn, modal.cancelBtn = saveBtn, autoBtn, cancelBtn
    modal:Hide()
    view.gakModal = modal
    return modal
end

---------------------------------------------------------------------------------------------------
-- Rendering & Interactions
---------------------------------------------------------------------------------------------------
function Render.toggleSort(view, colKey)
    local M = ns.StockPortfolioModel
    if not M then return end
    local st = M.GetStore(view._econ)
    if st.sortCol == colKey then
        st.sortAsc = not st.sortAsc
    else
        st.sortCol = colKey
        st.sortAsc = (colKey == "name" or colKey == "priceQty")
    end
    view._scrollOffset = 0
    Render.paintHoldings(view)
end

function Render.openRowMenu(view, anchorBtn, row)
    local T = ns.Theme
    if not (T and type(T.OpenDropDown) == "function" and ns.StockPortfolioModel) then return end
    local M = ns.StockPortfolioModel
    local opts = {
        { key = "gak",   label = "Edit GAK (Cost Basis)" },
        { key = "ql",    label = "Open Quick Look" },
        { key = "da",    label = "Open Deep Analysis" },
        { key = "untrack", label = "Remove from Stock Portfolio" },
    }
    T.OpenDropDown(anchorBtn, opts, nil, function(choice)
        if choice == "gak" then
            view._openGakModal(row)
        elseif choice == "ql" and view._ctx and type(view._ctx.openQuickLook) == "function" then
            view._ctx.openQuickLook("item", anchorBtn.data or { itemID = row.itemID, outputItemID = row.itemID, name = row.name, icon = row.icon, unitAH = row.ahUnit }, { owner = anchorBtn })
        elseif choice == "da" and ns.app and type(ns.app.openDeepAnalysis) == "function" then
            ns.app.openDeepAnalysis({ kind = "item", itemID = row.itemID, name = row.name }, { tab = "stock_portfolio" })
        elseif choice == "untrack" then
            M.SetTracked(row.itemID, false, view._econ)
            SP.Refresh(view._ctx)
        end
    end, 200)
end

function Render.showChartHover(view, pt, px, py, col)
    local plot = view.chartCard and view.chartCard.plot
    if not (plot and pt) then return end
    local pal = H.getPalette()
    if plot.hoverLine then
        local hc = H.goldInk(pal)
        plot.hoverLine:SetColorTexture(hc[1], hc[2], hc[3], 0.55)
        plot.hoverLine:ClearAllPoints()
        plot.hoverLine:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", floor(px + 0.5), 0)
        plot.hoverLine:SetPoint("TOPLEFT", plot, "TOPLEFT", floor(px + 0.5), 0)
        plot.hoverLine:Show()
    end
    if plot.hoverDot and col then
        plot.hoverDot:SetVertexColor(col[1], col[2], col[3], 1)
        plot.hoverDot:ClearAllPoints()
        plot.hoverDot:SetPoint("CENTER", plot, "BOTTOMLEFT", px, py)
        plot.hoverDot:Show()
    end
    H.openItemTooltip(plot, nil, tostring(pt.label or ""), {
        "Portfolio Value: " .. H.fmtMoney(pt.value),
        "Return: " .. H.fmtPct(pt.returnPct, true),
        "Period Change: " .. H.fmtMoney(pt.stepValueDelta, true) .. " (" .. H.fmtPct(pt.stepReturnDelta, true) .. ")",
    })
end

function Render.hideChartHover(view)
    local plot = view.chartCard and view.chartCard.plot
    if not plot then return end
    if plot.hoverLine then plot.hoverLine:Hide() end
    if plot.hoverDot then plot.hoverDot:Hide() end
    H.hideTooltip()
end

function Render.paintHero(view)
    local snap = view._snapshot
    local hero = view.heroCard
    if not (snap and hero) then return end
    local pal = H.getPalette()
    local sum = snap.summary
    local cut = (sum.applyAHCut ~= false)

    H.setTextColor(hero.eyebrow, pal.textMuted)
    hero.totalValFs:SetText(H.fmtMoneyPlain(sum.totalValue))
    H.setTextColor(hero.totalValFs, H.goldInk(pal))

    if hero.feePill then
        if hero.feePill.SetText then hero.feePill:SetText(cut and "5% AH Fee: ON" or "5% AH Fee: OFF") end
        if hero.feePill.SetActive then hero.feePill:SetActive(cut) end
    end

    if hero.dayBadge then
        if sum.dayDelta ~= nil then
            local badgeText = H.fmtMoneyShort(sum.dayDelta, true)
            if sum.dayDeltaPct ~= nil then
                badgeText = badgeText .. " (" .. H.fmtPct(sum.dayDeltaPct, true) .. ")"
            end
            local variant = (sum.dayDelta > 0 and "positive") or (sum.dayDelta < 0 and "danger") or "neutral"
            hero.dayBadge:SetVariant(variant, badgeText)
        else
            hero.dayBadge:SetVariant("neutral", "24h --")
        end
    end

    local plText = (sum.totalPL ~= nil)
        and (H.fmtMoneyShort(sum.totalPL, true) .. " (" .. H.fmtPct(sum.totalPLPct, true) .. ")")
        or "-"
    local costText = (sum.totalInvestedCost > 0) and H.fmtMoneyShort(sum.totalInvestedCost) or "-"
    hero.subLineFs:SetText(format("%d Open  |  %d Closed  |  Total P/L: %s  |  Cost Basis: %s",
        sum.openCount or 0, sum.closedCount or 0, plText, costText))
    H.setTextColor(hero.subLineFs, pal.textSecondary or pal.textMuted)

    if hero.statusMetaFs then
        hero.statusMetaFs:SetText(format("%s  |  %d tracked", tostring(snap.econ or ""), sum.trackedCount or 0))
        H.setTextColor(hero.statusMetaFs, pal.textMuted)
    end
end

function Render.paintChart(view)
    local snap = view._snapshot
    local card = view.chartCard
    if not (snap and card) then return end
    local pal = H.getPalette()
    local chart = snap.chart or {}
    local pts = chart.points or {}
    local M = ns.StockPortfolioModel
    local st = M and M.GetStore(view._econ) or { chartMode = "return", timeframe = "7d" }
    local isRet = (st.chartMode ~= "value")

    for k, btn in pairs(card.modeBtns or {}) do
        if btn.SetActive then btn:SetActive(st.chartMode == k) end
    end
    for k, btn in pairs(card.tfBtns or {}) do
        if btn.SetActive then btn:SetActive(st.timeframe == k) end
    end

    local gainCol = pal.accentGreen or { 0.25, 0.85, 0.45, 1 }
    local lossCol = pal.accentRed or { 0.95, 0.35, 0.35, 1 }

    if #pts == 0 then
        card.headlineFs:SetText("0.00%")
        H.setTextColor(card.headlineFs, pal.textMuted)
        card.periodLblFs:SetText("No open tracked stocks")
        H.setTextColor(card.periodLblFs, pal.textMuted)
        card.yTopFs:SetText("")
        card.yMidFs:SetText("")
        card.yBotFs:SetText("")
        local plot = card.plot
        for _, seg in ipairs(plot.curveSegs or {}) do seg:Hide() end
        for _, b in ipairs(plot.bars or {}) do b:Hide() end
        for _, f in ipairs(plot.fillStrips or {}) do f:Hide() end
        for _, xfs in ipairs(plot.xLabels or {}) do xfs:Hide() end
        for _, h in ipairs(plot.hits or {}) do h:Hide() end
        if plot.zeroLine then plot.zeroLine:Hide() end
        if plot.midGrid then plot.midGrid:Hide() end
        if plot.emptyBox then
            if plot.emptyBox.fs then H.setTextColor(plot.emptyBox.fs, pal.textSecondary or pal.textMuted) end
            plot.emptyBox:Show()
        end
        return
    end

    if card.plot.emptyBox then card.plot.emptyBox:Hide() end

    -- Headline metric uses plain copper string so green/red gain/loss ink applies accurately
    local headCol
    if isRet then
        local rPct = chart.headlineReturnPct or 0
        card.headlineFs:SetText(H.fmtPct(rPct, true))
        headCol = (rPct > 0.005 and gainCol) or (rPct < -0.005 and lossCol) or (pal.text or gainCol)
        local basisTag = (chart.returnBasisMode == "gak") and "GAK cost basis" or "Period change"
        card.periodLblFs:SetText(format("%s  |  %s", string.upper(tostring(st.timeframe or "7d")), basisTag))
    else
        local dv = chart.headlineValueDelta or 0
        card.headlineFs:SetText(H.fmtMoneyPlain(chart.headlineValue))
        headCol = (dv > 0 and gainCol) or (dv < 0 and lossCol) or H.goldInk(pal)
        card.periodLblFs:SetText(format("%s: %s (%s)",
            string.upper(tostring(st.timeframe or "7d")),
            H.fmtMoneyShort(dv, true),
            H.fmtPct(chart.headlineValuePct or 0, true)))
    end
    H.setTextColor(card.headlineFs, headCol)
    H.setTextColor(card.periodLblFs, pal.textSecondary or pal.textMuted)

    local plot = card.plot
    local pw = max(200, (plot.GetWidth and plot:GetWidth()) or 760)
    local ph = max(80, (plot.GetHeight and plot:GetHeight()) or 154)

    local vals = {}
    for i, p in ipairs(pts) do
        vals[i] = isRet and (p.returnPct or 0) or (p.value or 0)
    end
    local lo, hi
    if isRet then
        lo, hi = min(0, chart.minRet or 0), max(0, chart.maxRet or 0)
    else
        lo, hi = (chart.minVal or 0), (chart.maxVal or 0)
    end
    local span = hi - lo
    if span <= 0.0001 then
        local pad = isRet and 5 or max(100, abs(hi) * 0.12)
        lo, hi = lo - pad, hi + pad
    else
        local pad = span * 0.14
        lo, hi = lo - pad, hi + pad
    end
    if not isRet and lo < 0 then lo = 0 end
    local fullSpan = max(0.0001, hi - lo)
    local midVal = (lo + hi) * 0.5
    local thresholdVal = isRet and 0 or vals[1]
    local thresholdY = H.clamp(((thresholdVal - lo) / fullSpan) * ph, 2, ph - 2)

    card.yTopFs:SetText(isRet and H.fmtPct(hi, true) or H.fmtMoneyShort(hi))
    card.yMidFs:SetText(isRet and H.fmtPct(midVal, true) or H.fmtMoneyShort(midVal))
    card.yBotFs:SetText(isRet and H.fmtPct(lo, true) or H.fmtMoneyShort(lo))
    H.setTextColor(card.yTopFs, pal.textMuted)
    H.setTextColor(card.yMidFs, pal.textMuted)
    H.setTextColor(card.yBotFs, pal.textMuted)

    if plot.zeroLine then
        local zc = pal.separator or pal.border or { 1, 1, 1, 0.2 }
        plot.zeroLine:SetColorTexture(zc[1], zc[2], zc[3], 0.45)
        plot.zeroLine:ClearAllPoints()
        plot.zeroLine:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, thresholdY)
        plot.zeroLine:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", 0, thresholdY)
        plot.zeroLine:Show()
    end
    if plot.midGrid then
        local zc = pal.separator or pal.border or { 1, 1, 1, 0.12 }
        plot.midGrid:SetColorTexture(zc[1], zc[2], zc[3], 0.22)
        plot.midGrid:ClearAllPoints()
        plot.midGrid:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, ph * 0.5)
        plot.midGrid:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", 0, ph * 0.5)
        plot.midGrid:Show()
    end

    local nPts = #pts
    local screenPts = {}
    local stepSample = (nPts > C.MAX_CURVE_PTS) and ((nPts - 1) / (C.MAX_CURVE_PTS - 1)) or 1
    local rawScrX, rawScrY = {}, {}
    for i = 1, nPts do
        local x = (nPts == 1) and (pw * 0.5) or (((i - 1) / (nPts - 1)) * pw)
        local y = H.clamp(((vals[i] - lo) / fullSpan) * ph, 2, ph - 2)
        rawScrX[i], rawScrY[i] = x, y
    end
    if nPts <= C.MAX_CURVE_PTS then
        for i = 1, nPts do
            screenPts[i] = { x = rawScrX[i], y = rawScrY[i] }
        end
    else
        for s = 0, C.MAX_CURVE_PTS - 1 do
            local idx = min(nPts, max(1, floor(1 + s * stepSample + 0.5)))
            screenPts[#screenPts + 1] = { x = rawScrX[idx], y = rawScrY[idx] }
        end
    end

    -- Contiguous area fill strips + step delta bars
    local barCount = min(nPts, C.MAX_BARS)
    local barStride = max(1, floor(nPts / barCount))
    local barW = max(2, min(10, floor(pw / max(1, barCount) * 0.52)))
    local maxDelta = isRet and (chart.maxAbsBarRet or 0) or (chart.maxAbsBarVal or 0)
    local barMaxH = max(10, ph * 0.34)
    local bIdx = 0
    for i = 1, nPts, barStride do
        bIdx = bIdx + 1
        if bIdx > C.MAX_BARS then break end
        local p = pts[i]
        local sx, sy = rawScrX[i], rawScrY[i]
        local nextI = min(nPts, i + barStride)
        local stripW = max(2, abs((rawScrX[nextI] or sx) - sx) + 1)
        local fTex = plot.fillStrips[bIdx]
        if fTex then
            local above = (sy >= thresholdY)
            local fc = above and gainCol or lossCol
            local fyLo = min(thresholdY, sy)
            local fh = max(1, abs(sy - thresholdY))
            fTex:ClearAllPoints()
            fTex:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", sx, fyLo)
            fTex:SetSize(stripW, fh)
            fTex:SetColorTexture(fc[1], fc[2], fc[3], 0.09)
            fTex:Show()
        end
        local bTex = plot.bars[bIdx]
        if bTex then
            local d = isRet and (p.stepReturnDelta or 0) or (p.stepValueDelta or 0)
            if maxDelta > 0.0001 and abs(d) > 0.0001 then
                local bh = max(2, min(barMaxH, (abs(d) / maxDelta) * barMaxH))
                local bc = (d >= 0) and gainCol or lossCol
                bTex:ClearAllPoints()
                if d >= 0 then
                    bTex:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", sx - barW * 0.5, thresholdY)
                else
                    bTex:SetPoint("TOPLEFT", plot, "BOTTOMLEFT", sx - barW * 0.5, thresholdY)
                end
                bTex:SetSize(barW, bh)
                bTex:SetColorTexture(bc[1], bc[2], bc[3], 0.36)
                bTex:Show()
            else
                bTex:Hide()
            end
        end
    end
    for i = bIdx + 1, C.MAX_BARS do
        if plot.fillStrips[i] then plot.fillStrips[i]:Hide() end
        if plot.bars[i] then plot.bars[i]:Hide() end
    end

    -- Smooth monotone curve split at thresholdY (green above / red below)
    local segIdx = 0
    if #screenPts >= 2 then
        local stepsPerSeg = (#screenPts <= 10) and 4 or ((#screenPts <= 24) and 3 or 2)
        local smooth = H.subdivideCurve(screenPts, stepsPerSeg, 2, ph - 2)
        for i = 1, #smooth - 1 do
            local cnt, ax1, ay1, ax2, ay2, aAbove, bx1, by1, bx2, by2, bAbove =
                H.splitSegmentAtZero(smooth[i].x, smooth[i].y, smooth[i + 1].x, smooth[i + 1].y, thresholdY)
            if cnt >= 1 and segIdx < C.MAX_CURVE_SEGS then
                segIdx = segIdx + 1
                H.setSegLine(plot.curveSegs[segIdx], plot, ax1, ay1, ax2, ay2, 2.4, aAbove and gainCol or lossCol, 0.96)
            end
            if cnt >= 2 and segIdx < C.MAX_CURVE_SEGS then
                segIdx = segIdx + 1
                H.setSegLine(plot.curveSegs[segIdx], plot, bx1, by1, bx2, by2, 2.4, bAbove and gainCol or lossCol, 0.96)
            end
            if segIdx >= C.MAX_CURVE_SEGS then break end
        end
    end
    for i = segIdx + 1, C.MAX_CURVE_SEGS do
        if plot.curveSegs[i] then plot.curveSegs[i]:Hide() end
    end

    -- Clamped X-axis labels (first TOPLEFT at 0, last TOPRIGHT at pw, intermediates inside [26, pw-26])
    local lblSlots = min(C.MAX_X_LABELS, nPts)
    for s = 1, C.MAX_X_LABELS do
        local xfs = plot.xLabels[s]
        if s <= lblSlots then
            local idx = (lblSlots == 1) and 1 or floor(1 + (s - 1) * (nPts - 1) / (lblSlots - 1) + 0.5)
            local pt = pts[idx]
            xfs:ClearAllPoints()
            if lblSlots > 1 and s == 1 then
                xfs:SetJustifyH("LEFT")
                xfs:SetPoint("TOPLEFT", plot, "BOTTOMLEFT", 0, -5)
            elseif lblSlots > 1 and s == lblSlots then
                xfs:SetJustifyH("RIGHT")
                xfs:SetPoint("TOPRIGHT", plot, "BOTTOMRIGHT", 0, -5)
            else
                local cx = H.clamp(rawScrX[idx], 26, max(26, pw - 26))
                xfs:SetJustifyH("CENTER")
                xfs:SetPoint("TOP", plot, "BOTTOMLEFT", cx, -5)
            end
            xfs:SetSize(48, 13)
            xfs:SetText(pt and pt.label or "")
            H.setTextColor(xfs, pal.textMuted)
            xfs:Show()
        else
            xfs:Hide()
        end
    end

    -- Hover strips guarantee endpoint 1 and nPts reachability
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
            h._col = (rawScrY[idx] >= thresholdY) and gainCol or lossCol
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

function Render.paintHeaderColors(view)
    local hc = view.holdingsCard
    local M = ns.StockPortfolioModel
    if not (hc and M) then return end
    local pal = H.getPalette()
    local st = M.GetStore(view._econ)
    for _, hb in ipairs(hc.hdrBtns or {}) do
        local arrow = (st.sortCol == hb._colKey) and (st.sortAsc and " ^" or " v") or ""
        hb.fs:SetText(hb._baseLabel .. arrow)
        H.setTextColor(hb.fs, (st.sortCol == hb._colKey) and H.goldInk(pal) or (pal.textMuted or pal.textSecondary))
    end
end

function Render.paintRowsOnly(view)
    local hc = view.holdingsCard
    if not (hc and hc.listFrame) then return end
    local pal = H.getPalette()
    local filtered = view._filteredRows or {}
    local rawH = (hc.listFrame.GetHeight and hc.listFrame:GetHeight()) or 0
    local listH = (rawH > 40) and rawH or (view._layoutListH or 260)
    local cap = max(1, min(C.POOL_ROWS, floor((listH + C.ROW_GAP) / (C.ROW_H + C.ROW_GAP))))
    view._visibleRowCap = cap

    local maxOff = max(0, #filtered - cap)
    local off = H.clamp(view._scrollOffset or 0, 0, maxOff)
    view._scrollOffset = off

    local gainCol = pal.accentGreen or { 0.25, 0.85, 0.45, 1 }
    local lossCol = pal.accentRed or { 0.95, 0.35, 0.35, 1 }
    local warnCol = pal.accentOrange or H.goldInk(pal)
    local fb = pal.frameBorder or pal.border
    local isCustom = H.isCustomSkin()

    for i = 1, C.POOL_ROWS do
        local rf = hc.rows[i]
        local row = (i <= cap) and filtered[off + i] or nil
        rf._row = row
        rf.data = row and {
            itemID = row.itemID,
            outputItemID = row.itemID,
            name = row.name,
            icon = row.icon,
            unitAH = row.ahUnit,
        } or nil
        if row then
            rf:Show()
            if rf._bgSurf then
                rf._bgSurf:UpdateTheme(pal.cardAltBg or pal.cardBg, isCustom and fb or pal.border)
            end
            H.paintRoundedHover(rf.hoverFrame, pal)
            rf.iconTex:SetTexture(row.icon or ns.QUESTION_ICON or 134400)
            rf.nameFs:SetText(row.name or ("Item #" .. tostring(row.itemID)))
            H.setTextColor(rf.nameFs, H.qualityRGB(row.quality, pal))

            local ahTag = (row.breakdown and (row.breakdown.ah or 0) > 0) and format("  [AH: %d]", row.breakdown.ah) or ""
            rf.subFs:SetText(format("%s x %d%s", H.fmtMoneyShort(row.ahUnit), row.qty or 0, ahTag))
            H.setTextColor(rf.subFs, pal.textMuted)

            if row.gak then
                local srcTag = (row.gakSource == "manual") and " [M]" or ""
                rf.gakTop:SetText(H.fmtMoneyPlain(row.gak) .. srcTag)
                H.setTextColor(rf.gakTop, pal.text or pal.titleCream)
                rf.gakBot:SetText("BE: " .. H.fmtMoneyPlain(row.breakEvenAH))
                H.setTextColor(rf.gakBot, pal.textSecondary or pal.textMuted)
            else
                rf.gakTop:SetText("Set GAK")
                H.setTextColor(rf.gakTop, warnCol)
                rf.gakBot:SetText("BE: -")
                H.setTextColor(rf.gakBot, pal.textMuted)
            end

            rf.valTop:SetText(H.fmtMoneyShort(row.netValue))
            H.setTextColor(rf.valTop, H.goldInk(pal))
            rf.valBot:SetText(row.investedCost and ("Cost: " .. H.fmtMoneyShort(row.investedCost))
                or ("Gross: " .. H.fmtMoneyShort(row.grossValue)))
            H.setTextColor(rf.valBot, pal.textMuted)

            if row.dayDelta ~= nil then
                local dc = (row.dayDelta > 0 and gainCol) or (row.dayDelta < 0 and lossCol) or pal.textMuted
                rf.dayTop:SetText(H.fmtMoneyShort(row.dayDelta, true))
                rf.dayBot:SetText(H.fmtPct(row.dayDeltaPct, true))
                H.setTextColor(rf.dayTop, dc)
                H.setTextColor(rf.dayBot, dc)
            else
                rf.dayTop:SetText("-")
                rf.dayBot:SetText("-")
                H.setTextColor(rf.dayTop, pal.textMuted)
                H.setTextColor(rf.dayBot, pal.textMuted)
            end

            if row.totalPL ~= nil then
                local pc = (row.totalPL > 0 and gainCol) or (row.totalPL < 0 and lossCol) or pal.textMuted
                rf.plTop:SetText(H.fmtMoneyShort(row.totalPL, true))
                rf.plBot:SetText(H.fmtPct(row.totalPLPct, true))
                H.setTextColor(rf.plTop, pc)
                H.setTextColor(rf.plBot, pc)
            elseif not row.isOpen and row.realizedProfit ~= nil then
                local pc = (row.realizedProfit > 0 and gainCol) or (row.realizedProfit < 0 and lossCol) or pal.textMuted
                rf.plTop:SetText(H.fmtMoneyShort(row.realizedProfit, true))
                rf.plBot:SetText("Realized")
                H.setTextColor(rf.plTop, pc)
                H.setTextColor(rf.plBot, pal.textMuted)
            else
                rf.plTop:SetText("-")
                rf.plBot:SetText("-")
                H.setTextColor(rf.plTop, pal.textMuted)
                H.setTextColor(rf.plBot, pal.textMuted)
            end
        else
            rf:Hide()
        end
    end

    if hc.emptyListFs then
        if #filtered == 0 then
            hc.emptyListFs:SetText((view._snapshot and #(view._snapshot.rows or {}) == 0)
                and "Click '+ Select Stocks' above to choose portfolio items to track."
                or "No holdings match the active filter.")
            H.setTextColor(hc.emptyListFs, pal.textMuted)
            hc.emptyListFs:Show()
        else
            hc.emptyListFs:Hide()
        end
    end

    if hc.scrollTrack and hc.scrollThumb then
        if #filtered > cap and listH > 20 then
            local tc = isCustom and (pal.frameBorder or { 0.8, 0.6, 0.2, 0.4 }) or (pal.textMuted or { 0.6, 0.6, 0.6, 0.4 })
            hc.scrollTrack:SetColorTexture(tc[1], tc[2], tc[3], 0.14)
            hc.scrollTrack:Show()
            local th = max(24, floor(listH * cap / #filtered + 0.5))
            local ty = (maxOff > 0) and floor((listH - th) * (off / maxOff) + 0.5) or 0
            hc.scrollThumb:ClearAllPoints()
            hc.scrollThumb:SetPoint("TOPRIGHT", hc.listFrame, "TOPRIGHT", -2, -ty)
            hc.scrollThumb:SetSize(4, th)
            hc.scrollThumb:SetColorTexture(tc[1], tc[2], tc[3], 0.55)
            hc.scrollThumb:Show()
        else
            hc.scrollTrack:Hide()
            hc.scrollThumb:Hide()
        end
    end
end

function Render.paintHoldings(view)
    local M = ns.StockPortfolioModel
    local snap = view._snapshot
    local hc = view.holdingsCard
    if not (M and snap and hc) then return end
    local pal = H.getPalette()
    local st = M.GetStore(view._econ)

    for k, b in pairs(hc.statusBtns or {}) do
        if b.SetActive then b:SetActive(st.statusFilter == k) end
    end
    local q = view._searchQuery or ""
    if hc.searchPh then hc.searchPh:SetShown(q == ""); H.setTextColor(hc.searchPh, pal.textMuted) end
    if hc.searchClear then hc.searchClear:SetShown(q ~= "") end

    if hc.hintFs then
        local miss = snap.summary and snap.summary.missingGAKCount or 0
        if miss > 0 then
            hc.hintFs:SetText(format("%d holding%s need GAK (click GAK to set)", miss, miss == 1 and "" or "s"))
            H.setTextColor(hc.hintFs, pal.accentOrange or H.goldInk(pal))
        else
            hc.hintFs:SetText("Click row: Quick Look  |  Right-click: Actions")
            H.setTextColor(hc.hintFs, pal.textMuted)
        end
    end

    Render.paintHeaderColors(view)
    if hc.hdrBar and hc.hdrBar.sep then
        local sc = pal.separator or pal.border or { 1, 1, 1, 0.16 }
        hc.hdrBar.sep:SetColorTexture(sc[1], sc[2], sc[3], 0.45)
    end

    view._filteredRows = M.FilterAndSortRows(snap.rows, {
        statusFilter = st.statusFilter,
        search = q,
        sortCol = st.sortCol,
        sortAsc = st.sortAsc,
    })
    Render.paintRowsOnly(view)
end

function Render.paintPicker(view)
    local modal = view.pickerModal
    local M = ns.StockPortfolioModel
    if not (modal and M) then return end
    local pal = H.getPalette()
    H.paintBaronCard(modal, pal, { skinAlpha = 0.94, edgeAlpha = 0.85 })
    H.setTextColor(modal.titleFs, H.goldInk(pal))
    H.setTextColor(modal.subFs, pal.textSecondary or pal.textMuted)
    H.setTextColor(modal.searchPh, pal.textMuted)

    local pSearch = view._pickerSearch or ""
    if modal.searchPh then modal.searchPh:SetShown(pSearch == "") end
    if modal.searchClear then modal.searchClear:SetShown(pSearch ~= "") end

    local scope = view._pickerScope or "portfolio"
    for k, b in pairs(modal.scopeBtns or {}) do
        if b.SetActive then b:SetActive(scope == k) end
    end

    local cands = M.BuildPortfolioCandidates({
        econKey = view._econ,
        counts = view._ctx and view._ctx.counts,
        scope = scope,
        search = pSearch,
    })
    view._pickerCandidates = cands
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
            if r._bgSurf then r._bgSurf:UpdateTheme(pal.cardAltBg or pal.cardBg, pal.frameBorder or pal.border) end
            H.paintRoundedHover(r.hoverFrame, pal)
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

    if modal.scrollTrack and modal.scrollThumb then
        local areaH = (modal.listArea and modal.listArea.GetHeight and modal.listArea:GetHeight()) or 340
        if areaH <= 40 then areaH = C.PICKER_ROWS * C.PICKER_ROW_H end
        if #cands > C.PICKER_ROWS then
            local tc = H.isCustomSkin() and (pal.frameBorder or { 0.8, 0.6, 0.2, 0.4 }) or (pal.textMuted or { 0.6, 0.6, 0.6, 0.4 })
            modal.scrollTrack:SetColorTexture(tc[1], tc[2], tc[3], 0.14)
            modal.scrollTrack:Show()
            local th = max(24, floor(areaH * C.PICKER_ROWS / #cands + 0.5))
            local ty = (maxOff > 0) and floor((areaH - th) * (off / maxOff) + 0.5) or 0
            modal.scrollThumb:ClearAllPoints()
            modal.scrollThumb:SetPoint("TOPRIGHT", modal.listArea, "TOPRIGHT", -1, -ty)
            modal.scrollThumb:SetSize(4, th)
            modal.scrollThumb:SetColorTexture(tc[1], tc[2], tc[3], 0.55)
            modal.scrollThumb:Show()
        else
            modal.scrollTrack:Hide()
            modal.scrollThumb:Hide()
        end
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

function Render.paintAll(view)
    if not view then return end
    local pal = H.getPalette()
    local isCustom = H.isCustomSkin()
    H.paintBaronCard(view.heroCard, pal, { skinAlpha = 0.90 })
    H.paintBaronCard(view.chartCard, pal, { skinAlpha = 0.88 })
    H.paintBaronCard(view.holdingsCard, pal, { skinAlpha = 0.86 })

    local pBg = view.chartCard and view.chartCard.plot and view.chartCard.plot.bg
    if pBg then
        local alt = pal.cardAltBg or { 0.04, 0.11, 0.07, 0.85 }
        pBg:SetColorTexture(alt[1], alt[2], alt[3], isCustom and 0.72 or 0.55)
    end
    if view.chartCard and view.chartCard.modeTrack and view.chartCard.modeTrack._bgSurf then
        view.chartCard.modeTrack._bgSurf:UpdateTheme(pal.cardAltBg, pal.frameBorder or pal.border)
    end
    if view.holdingsCard and view.holdingsCard.statusTrack and view.holdingsCard.statusTrack._bgSurf then
        view.holdingsCard.statusTrack._bgSurf:UpdateTheme(pal.cardAltBg, pal.frameBorder or pal.border)
    end
    Render.paintHero(view)
    Render.paintChart(view)
    Render.paintHoldings(view)
    if H.shown(view.pickerModal) then Render.paintPicker(view) end
    if H.shown(view.gakModal) then
        H.paintBaronCard(view.gakModal, pal, { skinAlpha = 0.94, edgeAlpha = 0.85 })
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
        if type(ctx) == "table" then SP._view._ctx = ctx end
        return SP._view
    end
    local view = _G.CreateFrame("Frame", "MerchantMasterStockPortfolioView", parent)
    view:SetAllPoints(parent)
    view:Hide()

    view._ctx = ctx
    view._econ = nil
    view._snapshot = nil
    view._filteredRows = {}
    view._scrollOffset = 0
    view._searchQuery = ""
    view._lastHostSearch = ""
    view._pickerScope = "portfolio"
    view._pickerSearch = ""
    view._pickerOffset = 0

    Builders.heroCard(view)
    Builders.chartCard(view)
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
        view._searchQuery = ""
        view._scrollOffset = 0
        local sb = view.holdingsCard and view.holdingsCard.searchBox
        if sb then
            view._suppressSearch = true
            sb:SetText("")
            view._suppressSearch = false
        end
        Render.paintHoldings(view)
    end

    view._openPicker = function()
        view._pickerOffset = 0
        Render.paintPicker(view)
        view.pickerModal:Show()
    end

    view._openGakModal = function(row)
        local modal = view.gakModal
        local M = ns.StockPortfolioModel
        if not (modal and row and M) then return end
        local pal = H.getPalette()
        modal._itemID = row.itemID
        modal._quality = row.quality or 1
        modal.itemFs:SetText(tostring(row.name or ("Item #" .. tostring(row.itemID))))
        H.setTextColor(modal.itemFs, H.qualityRGB(modal._quality, pal))
        modal._suppress = true
        modal.input:SetText(row.manualGAK and tostring(row.manualGAK) or (row.gak and tostring(row.gak) or ""))
        modal._suppress = false
        H.paintBaronCard(modal, pal, { skinAlpha = 0.94, edgeAlpha = 0.85 })
        H.setTextColor(modal.titleFs, H.goldInk(pal))
        H.setTextColor(modal.helpFs, pal.textMuted)
        H.setTextColor(modal.previewFs, pal.accentGreen or H.goldInk(pal))
        modal._syncPreview()
        modal:Show()
    end

    if view.HookScript then
        view:HookScript("OnShow", function()
            if view._dirty then
                SP.Refresh(view._ctx)
            end
        end)
        view:HookScript("OnHide", function()
            SP.CloseModals()
        end)
    end

    if ns.Theme and type(ns.Theme.RegisterWidget) == "function" then
        ns.Theme.RegisterWidget(view, function()
            Render.paintAll(view)
        end)
    end
    if ns.Theme and type(ns.Theme.OnCurrencyChanged) == "function" then
        ns.Theme.OnCurrencyChanged(function()
            if H.shown(view) then
                Render.paintAll(view)
            end
        end)
    end

    SP._view = view
    SP._instances[view] = true
    return view
end

function SP.GetSidebarControls()
    return {}
end

function SP.CloseModals()
    local view = SP._view
    if not view then return end
    if view.pickerModal and view.pickerModal.Hide then view.pickerModal:Hide() end
    if view.gakModal and view.gakModal.Hide then view.gakModal:Hide() end
    H.hideTooltip()
end

function SP.OpenPicker()
    local view = SP._view
    if view and view._openPicker then
        view._openPicker()
    end
end

function SP.Invalidate()
    local view = SP._view
    if view then
        view._dirty = true
    end
end

function SP.Refresh(ctx)
    local view = SP._view
    local M = ns.StockPortfolioModel
    if not (view and M) then return end
    if type(ctx) == "table" then view._ctx = ctx end
    if type(ctx) == "table" and type(ctx.search) == "string" and ctx.search ~= view._lastHostSearch then
        view._lastHostSearch = ctx.search
        view._searchQuery = ctx.search
        view._scrollOffset = 0
        local sb = view.holdingsCard and view.holdingsCard.searchBox
        if sb then
            view._suppressSearch = true
            sb:SetText(ctx.search)
            view._suppressSearch = false
        end
    end
    local econ = (type(ctx) == "table" and type(ctx.econInfo) == "table" and (ctx.econInfo.effectiveKey or ctx.econInfo.key))
        or (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey)
        or nil
    local st, resolvedEcon = M.GetStore(econ)
    view._econ = resolvedEcon
    view._snapshot = M.BuildSnapshot({
        econKey = resolvedEcon,
        counts = type(view._ctx) == "table" and view._ctx.counts or nil,
        timeframe = st.timeframe,
        applyAHCut = st.applyAHCut,
    })
    view._dirty = false
    Render.paintAll(view)
end

function SP.Layout(width, height)
    local view = SP._view
    if not view then return end
    if height and height > 0 then
        local computedListH = max(120, floor(height - C.HERO_H - C.CHART_CARD_H - C.TOOLBAR_H - C.HDR_H - 36))
        view._layoutListH = computedListH
        if view.holdingsCard and view.holdingsCard.listFrame and view.holdingsCard.listFrame.SetHeight then
            view.holdingsCard.listFrame:SetHeight(computedListH)
        end
    end
    if width and width > 0 and view.holdingsCard and view.holdingsCard.searchBox then
        local boxW = max(140, min(250, floor(width * 0.20)))
        view.holdingsCard.searchBox:SetWidth(boxW)
    end
    if view._snapshot then
        Render.paintChart(view)
        Render.paintRowsOnly(view)
    end
end

if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterStockPortfolio) == "function" then
    _G.MerchantMasterAPI.RegisterStockPortfolio(SP)
end
