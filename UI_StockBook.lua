-- MerchantMaster UI_StockBook.lua
-- Native AH Stock Book provider (ns.StockBookUI):
-- Keeps craftable Auction House stock topped up with adaptive 30d personal-sales targets,
-- ON AH vs bound-free STORAGE breakdown, inline target editing, Min Trigger / Batch / Skip Loss
-- guards, one-click Shopping List restock queueing, and pooled Add Recipe search modal.
-- Pure ASCII, Lua 5.1 safe (locals <= 150, upvalues <= 40), zero OnUpdate,
-- zero runtime frame/region allocations on Refresh/Layout/Sort/Hover, WCAG >= 3.0:1 across all skins.

local _, ns = ...
ns = ns or {}

local SB = ns.StockBookUI or {}
ns.StockBookUI = SB

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local lower, find = string.lower, string.find
local pcall, pairs, tsort = pcall, pairs, table.sort

local C = {
    CONTROL_H = 68,
    CONTROL_H_WRAP = 96,
    CARD_GAP = 8,
    THEAD_H = 26,
    ROW_H = 34,
    POOL_ROWS = 20,
    PICKER_ROWS = 10,
    PICKER_ROW_H = 34,
    SCROLL_W = 10,
    REMOVE_W = 20,
    STATUS_GAP = 10,
    DEFAULT_W = 860,
    DEFAULT_H = 600,
    DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark",
    EMPTY_SIDEBAR = {},
    EMPTY_TBL = {},

    PROF_SHORT = {
        alchemy = "Alch",
        blacksmithing = "BS",
        enchanting = "Ench",
        engineering = "Eng",
        leatherworking = "LW",
        tailoring = "Tailor",
        cooking = "Cook",
        firstaid = "FA",
        poisons = "Pois",
        jewelcrafting = "JC",
        inscription = "Inscr",
    },

    UPKEEP_OPTS = {
        { key = 4,  label = "4 hours (fast flip)" },
        { key = 8,  label = "8 hours (1 AH session)" },
        { key = 12, label = "12 hours (half day)" },
        { key = 24, label = "24 hours (full day)" },
    },

    TRIGGER_OPTS = {
        { key = 0,  label = "Any shortfall (1+ missing)" },
        { key = 25, label = "25%+ missing from target" },
        { key = 50, label = "50%+ missing from target" },
    },

    BATCH_OPTS = {
        { key = 1,  label = "1x (exact shortfall)" },
        { key = 5,  label = "5x (round up to 5s)" },
        { key = 10, label = "10x (round up to 10s)" },
    },

    COLUMNS = {
        { key = "name",            label = "RECIPE",     flex = true, minW = 136, align = "LEFT",   defaultAsc = true,
          tip = "Craftable item name, profession, and craft yield. Left-click for Quick Look, Right-click for Actions, Shift-click to link." },
        { key = "onAH",            label = "ON AH",      w = 50,      minW = 42,  align = "RIGHT",  defaultAsc = false,
          tip = "Units currently listed on the Auction House across your characters in this economy." },
        { key = "inStorage",       label = "STORAGE",    w = 60,      minW = 50,  align = "RIGHT",  defaultAsc = false,
          tip = "Tradable units in Bags, Bank, Mail, and In Transit (soulbound stacks excluded)." },
        { key = "targetQty",       label = "TARGET",     w = 90,      minW = 82,  align = "CENTER", defaultAsc = false,
          tip = "Desired total stock (ON AH + STORAGE). Use - / + or click the number to type a custom target." },
        { key = "suggestedTarget", label = "SUGGESTED",  w = 96,      minW = 86,  align = "CENTER", defaultAsc = false,
          tip = "Adaptive target from your 30-day personal AH sales and sell-through (or realm velocity for new items). Click Use to apply." },
        { key = "toMake",          label = "TO MAKE",    w = 76,      minW = 62,  align = "RIGHT",  defaultAsc = false,
          tip = "Units to craft after applying Min Trigger and Batch rounding. Shows craft count (Cx) when recipe yield > 1." },
        { key = "profitPerUnitG",  label = "PROFIT / U", w = 96,      minW = 80,  align = "RIGHT",  defaultAsc = false,
          tip = "Net profit per crafted unit after 5% AH fee, 8h AH deposit, and live reagent cost." },
        { key = "status",          label = "STATUS",     w = 130,     minW = 118, align = "CENTER", defaultAsc = false,
          tip = "Restock action status (+Queue, QUEUED, LOSS SKIP override, LOW GAP +Force, NO PRICE, or STOCKED) plus remove button." },
    },

    QUALITY_DARK = {
        [0] = { 0.68, 0.68, 0.72, 1 },
        [1] = { 0.96, 0.96, 0.98, 1 },
        [2] = { 0.24, 0.92, 0.36, 1 },
        [3] = { 0.38, 0.76, 1.00, 1 },
        [4] = { 0.84, 0.56, 1.00, 1 },
        [5] = { 1.00, 0.58, 0.16, 1 },
    },
    QUALITY_LIGHT = {
        [0] = { 0.36, 0.38, 0.42, 1 },
        [1] = { 0.08, 0.10, 0.14, 1 },
        [2] = { 0.04, 0.48, 0.14, 1 },
        [3] = { 0.00, 0.36, 0.76, 1 },
        [4] = { 0.48, 0.14, 0.74, 1 },
        [5] = { 0.66, 0.28, 0.00, 1 },
    },

    QUALITY_HEX = {
        [0] = "9d9d9d",
        [1] = "ffffff",
        [2] = "1eff00",
        [3] = "0070dd",
        [4] = "a335ee",
        [5] = "ff8000",
    },

    GOLD_DARK  = { 0.97, 0.84, 0.49, 1 },
    GOLD_LIGHT = { 0.54, 0.34, 0.00, 1 },

    -- High-contrast semantic badge palettes (WCAG >= 4.5:1 on both dark/custom and light surfaces)
    BADGE_DARK = {
        queueBg     = { 0.08, 0.42, 0.78, 0.30 }, queueBrd     = { 0.30, 0.72, 1.00, 0.72 }, queueTxt     = { 0.82, 0.94, 1.00, 1.00 },
        queuedBg    = { 0.08, 0.46, 0.26, 0.34 }, queuedBrd    = { 0.22, 0.88, 0.52, 0.72 }, queuedTxt    = { 0.78, 0.99, 0.88, 1.00 },
        lossBg      = { 0.62, 0.12, 0.20, 0.34 }, lossBrd      = { 1.00, 0.42, 0.48, 0.78 }, lossTxt      = { 1.00, 0.82, 0.85, 1.00 },
        gapBg       = { 0.60, 0.36, 0.06, 0.32 }, gapBrd       = { 0.98, 0.70, 0.20, 0.75 }, gapTxt       = { 1.00, 0.90, 0.68, 1.00 },
        nopriceBg   = { 0.36, 0.38, 0.44, 0.28 }, nopriceBrd   = { 0.64, 0.68, 0.74, 0.52 }, nopriceTxt   = { 0.84, 0.86, 0.90, 1.00 },
        stockedBg   = { 0.16, 0.32, 0.22, 0.22 }, stockedBrd   = { 0.34, 0.68, 0.46, 0.44 }, stockedTxt   = { 0.72, 0.90, 0.78, 1.00 },
        fbOkBg      = { 0.08, 0.42, 0.24, 0.24 }, fbOkTxt      = { 0.74, 0.98, 0.84, 1.00 },
        fbWarnBg    = { 0.56, 0.34, 0.06, 0.26 }, fbWarnTxt    = { 1.00, 0.88, 0.60, 1.00 },
        fbInfoBg    = { 0.18, 0.26, 0.36, 0.26 }, fbInfoTxt    = { 0.86, 0.90, 0.96, 1.00 },
    },
    BADGE_LIGHT = {
        queueBg     = { 0.00, 0.42, 0.86, 0.14 }, queueBrd     = { 0.00, 0.38, 0.78, 0.58 }, queueTxt     = { 0.00, 0.30, 0.66, 1.00 },
        queuedBg    = { 0.00, 0.48, 0.20, 0.14 }, queuedBrd    = { 0.00, 0.46, 0.18, 0.56 }, queuedTxt    = { 0.00, 0.40, 0.14, 1.00 },
        lossBg      = { 0.78, 0.10, 0.14, 0.14 }, lossBrd      = { 0.72, 0.08, 0.10, 0.62 }, lossTxt      = { 0.66, 0.06, 0.08, 1.00 },
        gapBg       = { 0.76, 0.38, 0.00, 0.14 }, gapBrd       = { 0.68, 0.32, 0.00, 0.58 }, gapTxt       = { 0.56, 0.25, 0.00, 1.00 },
        nopriceBg   = { 0.28, 0.30, 0.36, 0.12 }, nopriceBrd   = { 0.36, 0.38, 0.44, 0.44 }, nopriceTxt   = { 0.28, 0.30, 0.36, 1.00 },
        stockedBg   = { 0.00, 0.46, 0.18, 0.10 }, stockedBrd   = { 0.00, 0.44, 0.16, 0.38 }, stockedTxt   = { 0.00, 0.42, 0.16, 1.00 },
        fbOkBg      = { 0.00, 0.48, 0.18, 0.12 }, fbOkTxt      = { 0.00, 0.40, 0.14, 1.00 },
        fbWarnBg    = { 0.76, 0.38, 0.00, 0.12 }, fbWarnTxt    = { 0.56, 0.25, 0.00, 1.00 },
        fbInfoBg    = { 0.00, 0.38, 0.78, 0.10 }, fbInfoTxt    = { 0.16, 0.22, 0.30, 1.00 },
    },

    STRIPE_DARK  = { 1.0, 1.0, 1.0, 0.026 },
    STRIPE_LIGHT = { 0.0, 0.0, 0.0, 0.028 },
    CLEAR_COL    = { 0.0, 0.0, 0.0, 0.000 },
    HOVER_DARK   = { 1.0, 1.0, 1.0, 0.065 },
    HOVER_LIGHT  = { 0.0, 0.0, 0.0, 0.045 },
    HL_HDR_DARK  = { 1.0, 1.0, 1.0, 0.060 },
    HL_HDR_LIGHT = { 0.0, 0.0, 0.0, 0.055 },
    HL_BTN_DARK  = { 1.0, 1.0, 1.0, 0.120 },
    HL_BTN_LIGHT = { 0.0, 0.0, 0.0, 0.080 },
    INPUT_DARK   = { 1.0, 1.0, 1.0, 0.080 },
    INPUT_LIGHT  = { 0.0, 0.0, 0.0, 0.060 },
    REMOVE_HOV_D = { 0.90, 0.24, 0.30, 0.24 },
    REMOVE_HOV_L = { 0.78, 0.10, 0.14, 0.16 },

    FALLBACK_PAL = {
        mode = "dark",
        winBg = { 0.11, 0.11, 0.12, 0.99 },
        cardBg = { 0.17, 0.17, 0.18, 1.00 },
        cardAltBg = { 0.20, 0.20, 0.22, 1.00 },
        toolbarBg = { 0.15, 0.15, 0.16, 0.95 },
        inputBg = { 1.00, 1.00, 1.00, 0.08 },
        border = { 1.00, 1.00, 1.00, 0.14 },
        borderStrong = { 1.00, 1.00, 1.00, 0.24 },
        separator = { 0.33, 0.33, 0.35, 0.60 },
        text = { 1.00, 1.00, 1.00, 1.00 },
        textSecondary = { 0.86, 0.88, 0.92, 0.84 },
        textMuted = { 0.68, 0.68, 0.70, 1.00 },
        gold = { 1.00, 0.82, 0.20, 1.00 },
        accentGreen = { 0.19, 0.82, 0.35, 1.00 },
        accentRed = { 1.00, 0.38, 0.40, 1.00 },
        accentBlue = { 0.00, 0.57, 1.00, 1.00 },
        textBlue = { 0.36, 0.72, 1.00, 1.00 },
        accentOrange = { 1.00, 0.57, 0.19, 1.00 },
        glassHover = { 1.00, 1.00, 1.00, 0.06 },
    },

    STATUS_SORT_RANK = {
        RESTOCK = 7,
        QUEUED = 6,
        ON_CD = 5,
        CD_BLOCKED = 5,
        SKIP_LOSS = 4,
        BELOW_MIN = 3,
        NO_PRICE = 2,
        STOCKED = 1,
    },

    STATUS_SEARCH_LABELS = {
        RESTOCK = "restock +queue queue",
        QUEUED = "queued",
        SKIP_LOSS = "skip_loss loss skip",
        BELOW_MIN = "below_min low gap +force force",
        NO_PRICE = "no_price no price",
        STOCKED = "stocked",
    },

    ROW_MENU_OPTS = {
        { key = "queue",     label = "Queue Restock to Shopping List" },
        { key = "use_sug",   label = "Set Target to Suggested" },
        { key = "toggle_loss", label = "Toggle Allow Loss Override" },
        { key = "force",     label = "Force Restock Once (Bypass Min)" },
        { key = "ql",        label = "Open Quick Look" },
        { key = "remove",    label = "Remove from Stock Book" },
    },
}

local H = {}
local B = {}
local R = {}

---------------------------------------------------------------------------------------------------
-- 1. Core Helpers: Secret Guards, Theme Palette, Fonts, Currency & Zero-Alloc Surfaces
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

function H.cleanZero(v, eps)
    local n = H.safeNum(v, nil)
    if n == nil then return nil end
    if abs(n) < (eps or 0.0005) then return 0 end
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
    return C.FALLBACK_PAL
end

function H.isCustomSkin()
    local T = ns.Theme
    return (T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin()) and true or false
end

function H.skinKey()
    local T = ns.Theme
    return (T and type(T.GetSkin) == "function" and T.GetSkin()) or "standard"
end

function H.themeSig()
    local T = ns.Theme
    local sk = H.skinKey()
    local mode = (T and type(T.GetMode) == "function" and T.GetMode()) or (H.getPalette().mode or "dark")
    local curRev = (T and type(T.GetCurrencyRevision) == "function" and T.GetCurrencyRevision()) or 0
    return tostring(sk) .. ":" .. tostring(mode) .. ":" .. tostring(curRev)
end

function H.goldInk(pal)
    if pal and pal.mode == "light" then
        return C.GOLD_LIGHT
    end
    return (pal and (pal.gold or pal.titleCream or pal.text)) or C.GOLD_DARK
end

function H.badgePal(pal)
    if pal and pal.mode == "light" then
        return C.BADGE_LIGHT
    end
    return C.BADGE_DARK
end

function H.qualityRGB(q, pal)
    local qi = floor(H.safeNum(q, 1) or 1)
    if pal and pal.mode == "light" then
        if qi == 1 then return pal.text or C.QUALITY_LIGHT[1] end
        return C.QUALITY_LIGHT[qi] or pal.text or C.QUALITY_LIGHT[1]
    end
    return C.QUALITY_DARK[qi] or (pal and pal.text) or C.QUALITY_DARK[1]
end

function H.setTextColor(fs, col, aOverride)
    if not (fs and fs.SetTextColor and type(col) == "table") then return end
    fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, aOverride or col[4] or 1)
end

function H.setTexColor(tex, col, aOverride)
    if not (tex and type(col) == "table") then return end
    local r, g, b, a = col[1] or 1, col[2] or 1, col[3] or 1, aOverride or col[4] or 1
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a)
    elseif tex.SetVertexColor then
        tex:SetVertexColor(r, g, b, a)
    end
end

function H.applyFont(fs, size, weight)
    if not fs then return end
    local T = ns.Theme
    if T and type(T.ApplyFont) == "function" then
        T.ApplyFont(fs, size or 11.5, weight or "regular")
    elseif fs.SetFont then
        fs:SetFont(_G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size or 11.5, "")
    end
end

function H.makeFS(parent, size, weight, justifyH)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    if fs.SetJustifyH then fs:SetJustifyH(justifyH or "LEFT") end
    if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    H.applyFont(fs, size or 11.5, weight or "regular")
    return fs
end

function H.commaInt(n)
    local rounded = floor(abs(tonumber(n) or 0) + 0.5)
    local s = tostring(rounded)
    if #s <= 3 then return s end
    return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

function H.fmtGoldShort(goldVal, signed)
    local n = H.cleanZero(goldVal, 0.00005)
    if n == nil then return "NO PRICE" end
    if n == 0 then return "0g" end
    local neg = n < 0
    local a = abs(n)
    local prefix = neg and "-" or ((signed and n > 0) and "+" or "")
    if a >= 1000 then
        return format("%s%sg", prefix, H.commaInt(a))
    elseif a >= 100 then
        return format("%s%.0fg", prefix, a)
    elseif a >= 1 then
        return format("%s%.1fg", prefix, a)
    elseif a >= 0.01 then
        local silver = floor(a * 100 + 0.5)
        if silver >= 100 then
            return format("%s1.0g", prefix)
        end
        return format("%s%ds", prefix, silver)
    end
    local copper = floor(a * 10000 + 0.5)
    if copper <= 0 then
        return "0g"
    end
    if copper >= 100 then
        return format("%s1s", prefix)
    end
    return format("%s%dc", prefix, copper)
end

function H.fmtGoldDetail(goldVal, signed)
    local n = H.cleanZero(goldVal, 0.00005)
    if n == nil then return "--" end
    local copper = floor(n * 10000 + (n >= 0 and 0.5 or -0.5))
    local T = ns.Theme
    if T and type(T.FormatMoneyText) == "function" then
        local ok, txt = pcall(T.FormatMoneyText, copper, signed == true, false, nil, "table_daily_crafts")
        if ok and not H.isSecret(txt) and type(txt) == "string" and txt ~= "" then
            return txt
        end
    end
    if copper == 0 then return "0g" end
    local neg = copper < 0
    local a = abs(copper)
    local g = floor(a / 10000)
    local s = floor((a % 10000) / 100)
    local c = a % 100
    local prefix = neg and "-" or ((signed and a > 0) and "+" or "")
    if g > 0 then
        return format("%s%sg %02ds %02dc", prefix, H.commaInt(g), s, c)
    elseif s > 0 then
        return format("%s%ds %02dc", prefix, s, c)
    end
    return format("%s%dc", prefix, c)
end

function H.fmtProfitCell(profitG)
    local n = H.cleanZero(profitG, 0.00005)
    if n == nil then return "NO PRICE" end
    if n < 0 then
        return H.fmtGoldShort(n, true) .. " LOSS"
    elseif n > 0 then
        return H.fmtGoldShort(n, true)
    end
    return "0g"
end

function H.profShort(prof)
    if type(prof) ~= "string" or prof == "" then return "Craft" end
    local key = lower(prof)
    return C.PROF_SHORT[key] or prof
end

function H.resolveIcon(row)
    if type(row) ~= "table" then return C.DEFAULT_ICON end
    if row.icon and row.icon ~= "" and row.icon ~= 0 then return row.icon end
    local id = H.safeNum(row.itemID, nil)
    if id then
        local meta = ns.ITEMS and ns.ITEMS[id]
        if type(meta) == "table" and meta.icon and meta.icon ~= "" and meta.icon ~= 0 then
            return meta.icon
        end
        if _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
            local ok, ic = pcall(_G.C_Item.GetItemIconByID, id)
            if ok and not H.isSecret(ic) and ic and ic ~= 0 then return ic end
        end
    end
    return ns.QUESTION_ICON or C.DEFAULT_ICON
end

function H.makeBtn(parent, text, w, h, variant, onClick, fontSize, pill, border, weight, dropdown)
    local T = ns.Theme
    local btn
    if T and type(T.CreatePlateButton) == "function" then
        btn = T.CreatePlateButton(parent, text, w, h, {
            variant = variant or "secondary",
            fontSize = fontSize or 11,
            radius = 8,
            pill = pill,
            border = border ~= false,
            weight = weight or (variant == "primary" and "semibold" or "regular"),
            dropdown = dropdown == true,
        })
    else
        btn = _G.CreateFrame("Button", nil, parent)
        btn:SetSize(w or 80, h or 24)
        local fs = H.makeFS(btn, fontSize or 11, weight or "semibold", "CENTER")
        fs:SetPoint("CENTER", 0, 0)
        fs:SetText(text or "")
        btn.fs = fs
        function btn:SetText(t) fs:SetText(tostring(t or "")) end
        function btn:SetActive() end
        function btn:SetVariant() end
    end
    if onClick and btn.SetScript then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

function H.makeCard(parent, radiusKey, fillKey, borderKey)
    local card = _G.CreateFrame("Frame", nil, parent)
    local T = ns.Theme
    if T and type(T.NineApple) == "function" then
        card._bgSurf = T.NineApple(card, radiusKey or "glass_r10", fillKey or "cardBg", borderKey or "border", { noSpecular = true })
    else
        card._fallbackBg = card:CreateTexture(nil, "BACKGROUND", nil, 0)
        card._fallbackBg:SetAllPoints(card)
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

function H.paintCard(card, pal, skinAlpha, edgeAlpha)
    if not card then return end
    local T = ns.Theme
    local isCustom = H.isCustomSkin()
    local sk = H.skinKey()
    local fb = pal.frameBorder or H.goldInk(pal)
    if card._bgSurf then
        if isCustom then
            if card._bgSurf.SetAlpha then card._bgSurf:SetAlpha(0) end
        else
            if card._bgSurf.SetAlpha then card._bgSurf:SetAlpha(1) end
            card._bgSurf:UpdateTheme()
        end
    elseif card._fallbackBg then
        H.setTexColor(card._fallbackBg, pal.cardBg or C.FALLBACK_PAL.cardBg)
    end
    local surfTex = isCustom and T and T.GetSkinAsset and (T.GetSkinAsset(sk, "surface") or T.GetSkinAsset(sk, "kpi_bg")) or nil
    if card._skinTile then
        if isCustom and surfTex then
            card._skinTile:SetTexture(surfTex, "CLAMP", "CLAMP")
            card._skinTile:SetVertexColor(1, 1, 1, skinAlpha or 0.90)
            card._skinTile:Show()
        else
            card._skinTile:Hide()
        end
    end
    local edges = card._skinEdges
    if edges then
        for i = 1, 4 do
            local e = edges[i]
            if isCustom and fb then
                e:SetColorTexture(fb[1], fb[2], fb[3], edgeAlpha or 0.68)
                e:Show()
            else
                e:Hide()
            end
        end
    end
end

function H.makeFourEdges(parent, layer, sub)
    local edges = {}
    for i = 1, 4 do
        local e = parent:CreateTexture(nil, layer or "BORDER", nil, sub or 2)
        e:SetSize(1, 1)
        edges[i] = e
    end
    edges[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    edges[1]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    edges[1]:SetHeight(1)
    edges[2]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    edges[2]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    edges[2]:SetHeight(1)
    edges[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    edges[3]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    edges[3]:SetWidth(1)
    edges[4]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    edges[4]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    edges[4]:SetWidth(1)
    return edges
end

function H.paintFourEdges(edges, col, alpha)
    if not edges then return end
    for i = 1, 4 do
        local e = edges[i]
        if e and col then
            e:SetColorTexture(col[1] or 1, col[2] or 1, col[3] or 1, alpha or col[4] or 1)
        end
    end
end

function H.makeRoundedPill(frame, cornerSz, withStroke)
    local T = ns.Theme
    local pill = {}
    if T and type(T.RoundRect) == "function" and type(T.ASSETS) == "table" and T.ASSETS.glass_r8_fill then
        local c = cornerSz or 5
        pill.fill = T.RoundRect(frame, frame, "BACKGROUND", 1, c, 0, 1, 1, 1, 0.16, T.ASSETS.glass_r8_fill)
        if withStroke ~= false and T.ASSETS.glass_r8_stroke then
            pill.stroke = T.RoundRect(frame, frame, "BORDER", 2, c, 0, 1, 1, 1, 0.40, T.ASSETS.glass_r8_stroke)
        end
        return pill
    end
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(frame)
    pill.bg = bg
    if withStroke ~= false then
        pill.edges = H.makeFourEdges(frame, "BORDER", 2)
    end
    return pill
end

function H.paintRoundedPill(pill, bgCol, brdCol, brdAlpha)
    if not pill then return end
    if pill.fill and bgCol then
        pill.fill:SetColor(bgCol[1] or 1, bgCol[2] or 1, bgCol[3] or 1, bgCol[4] or 1)
    elseif pill.bg and bgCol then
        H.setTexColor(pill.bg, bgCol)
    end
    if pill.stroke and brdCol then
        pill.stroke:SetColor(brdCol[1] or 1, brdCol[2] or 1, brdCol[3] or 1, brdAlpha or brdCol[4] or 1)
    elseif pill.edges and brdCol then
        H.paintFourEdges(pill.edges, brdCol, brdAlpha)
    end
end

function H.syncPlateBtn(btn)
    if not (btn and btn._mmPlate and type(btn.SetVariant) == "function") then return end
    btn:SetVariant(btn._mmPlate.variant)
end

function H.syncEditBox(box, pal)
    if not (box and pal) then return end
    local card = box._mmCard
    if card then
        local ib = pal.inputBg or C.FALLBACK_PAL.inputBg
        if card.SetFill then card:SetFill(ib[1] or 1, ib[2] or 1, ib[3] or 1, ib[4] or 1) end
        if card.stroke and card.SetStroke then
            local bc = pal.border or C.FALLBACK_PAL.border
            card:SetStroke(bc[1] or 1, bc[2] or 1, bc[3] or 1, bc[4] or 1)
        end
    end
    if box.SetTextColor and pal.text then
        box:SetTextColor(pal.text[1] or 1, pal.text[2] or 1, pal.text[3] or 1, pal.text[4] or 1)
    end
end

function H.syncOwnedChrome(view, pal)
    if not view then return end
    local cc = view.controlCard
    if cc then
        H.syncPlateBtn(cc.addBtn)
        H.syncPlateBtn(cc.filterBtn)
        H.syncPlateBtn(cc.charFilterBtn)
        H.syncPlateBtn(cc.upkeepBtn)
        H.syncPlateBtn(cc.triggerBtn)
        H.syncPlateBtn(cc.batchBtn)
        H.syncPlateBtn(cc.skipLossBtn)
        H.syncPlateBtn(cc.quickRefreshBtn)
        H.syncPlateBtn(cc.useAllSugBtn)
        H.syncPlateBtn(cc.restockAllBtn)
        H.syncPlateBtn(cc.openCartBtn)
        if H.syncQuickRefreshBtn then
            H.syncQuickRefreshBtn(view)
        end
    end
    local tc = view.tableCard
    if tc then
        H.syncEditBox(tc.targetEdit, pal)
        local es = tc.emptyState
        if es then
            H.syncPlateBtn(es.addBtn)
            H.syncPlateBtn(es.seedBtn)
            H.syncPlateBtn(es.clearBtn)
        end
    end
    local modal = view.addModal
    if modal then
        H.syncPlateBtn(modal.closeBtn)
        H.syncPlateBtn(modal.searchClear)
        H.syncPlateBtn(modal.knownOnlyBtn)
        H.syncPlateBtn(modal.doneBtn)
        H.syncEditBox(modal.searchBox, pal)
    end
end

function H.hideTooltip()
    if type(_G.GameTooltip_Hide) == "function" then
        _G.GameTooltip_Hide()
    elseif _G.GameTooltip and type(_G.GameTooltip.Hide) == "function" then
        _G.GameTooltip:Hide()
    end
end

function H.beginTooltip(owner, anchor, itemID, title)
    local gt = _G.GameTooltip
    if not (gt and owner and type(gt.SetOwner) == "function") then return nil end
    gt:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if gt.ClearLines then gt:ClearLines() end
    if itemID and itemID > 0 and type(gt.SetItemByID) == "function" then
        pcall(gt.SetItemByID, gt, itemID)
        if title and title ~= "" then
            gt:AddLine(" ")
            gt:AddLine(title, 1.0, 0.84, 0.28)
        end
    elseif title and title ~= "" then
        gt:AddLine(title, 1.0, 0.84, 0.28)
    end
    return gt
end

function H.finishTooltip(gt)
    if not gt then return end
    local T = ns.Theme
    if T and type(T.LiftTooltip) == "function" then
        T.LiftTooltip(gt)
    end
    gt:Show()
end

function H.bindEscapeClose(modal, onClose)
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
        if not on then
            if modal.EnableKeyboard then pcall(modal.EnableKeyboard, modal, false) end
            if inCombat() then
                modal._pendingKeyDisable = true
                return false
            end
            modal._pendingKeyDisable = false
            if resetPropagate ~= false and modal.SetPropagateKeyboardInput then
                pcall(modal.SetPropagateKeyboardInput, modal, true)
            end
            return true
        end
        if inCombat() then return false end
        if modal.EnableKeyboard then pcall(modal.EnableKeyboard, modal, true) end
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
        if not setKeyCapture(false, not escConsumed) then
            regEv("PLAYER_REGEN_ENABLED")
        else
            unregEv("PLAYER_REGEN_ENABLED")
        end
        if modal.searchBox and modal.searchBox.ClearFocus then pcall(modal.searchBox.ClearFocus, modal.searchBox) end
        if onClose then onClose() end
    end)
    modal:SetScript("OnEvent", function(self, ev)
        if ev == "PLAYER_REGEN_DISABLED" then
            setKeyCapture(false, true)
            regEv("PLAYER_REGEN_ENABLED")
        elseif ev == "PLAYER_REGEN_ENABLED" then
            if inCombat() then return end
            if H.shown(self) then
                self._pendingKeyDisable = false
                setKeyCapture(true, true)
            else
                self._pendingKeyDisable = false
                setKeyCapture(false, true)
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

---------------------------------------------------------------------------------------------------
-- 2. Native Zero-OnUpdate Pooled Draggable Slider Scrollbar
---------------------------------------------------------------------------------------------------
function H.createSliderScrollbar(parent, topInset, bottomInset, rightInset, onChange)
    local slider = _G.CreateFrame("Slider", nil, parent)
    slider:SetWidth(C.SCROLL_W)
    slider:SetPoint("TOPRIGHT", parent, "TOPRIGHT", rightInset or -3, -(topInset or 4))
    slider:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", rightInset or -3, bottomInset or 4)
    if slider.SetOrientation then slider:SetOrientation("VERTICAL") end
    if slider.SetMinMaxValues then slider:SetMinMaxValues(0, 0) end
    if slider.SetValueStep then slider:SetValueStep(1) end
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    if slider.SetValue then slider:SetValue(0) end
    local thumb = slider:CreateTexture(nil, "ARTWORK")
    thumb:SetSize(5, 32)
    thumb:SetColorTexture(1, 1, 1, 0.35)
    if slider.SetThumbTexture then slider:SetThumbTexture(thumb) end
    if ns.Theme and type(ns.Theme.SlimScrollBar) == "function" then
        ns.Theme.SlimScrollBar(slider)
    end
    slider:Hide()

    local sb = {
        slider = slider,
        thumb = thumb,
        _total = 0,
        _visible = 1,
        _offset = 0,
        _maxOff = 0,
        _setting = false,
        _shown = false,
        _onChange = onChange,
    }

    slider:SetScript("OnValueChanged", function(_, rawVal)
        if sb._setting then return end
        local nextOff = H.clamp(floor((H.safeNum(rawVal, 0) or 0) + 0.5), 0, sb._maxOff)
        if nextOff ~= sb._offset then
            sb._offset = nextOff
            if type(sb._onChange) == "function" then
                sb._onChange(nextOff)
            end
        end
    end)

    function sb:SetOffset(off)
        local clamped = H.clamp(floor((tonumber(off) or 0) + 0.5), 0, self._maxOff)
        if clamped ~= self._offset then
            self._offset = clamped
            self._setting = true
            if self.slider.SetValue then self.slider:SetValue(clamped) end
            self._setting = false
            if type(self._onChange) == "function" then
                self._onChange(clamped)
            end
        end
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
            sb:SetOffset(sb._offset - d * step)
        end)
    end

    function sb:Update(totalCount, visibleCount, offset)
        local tot = max(0, floor(tonumber(totalCount) or 0))
        local vis = max(1, floor(tonumber(visibleCount) or 1))
        local maxOff = max(0, tot - vis)
        local clamped = H.clamp(floor(tonumber(offset) or 0), 0, maxOff)
        self._total = tot
        self._visible = vis
        self._offset = clamped
        self._setting = true
        if self._maxOff ~= maxOff then
            self._maxOff = maxOff
            if self.slider.SetMinMaxValues then
                self.slider:SetMinMaxValues(0, maxOff)
            end
        end
        if self.slider.SetValue then
            self.slider:SetValue(clamped)
        end
        self._setting = false
        local wantShow = maxOff > 0
        if self._shown ~= wantShow then
            self._shown = wantShow
            if wantShow then self.slider:Show() else self.slider:Hide() end
        end
    end

    sb:BindWheel(slider)
    return sb
end

---------------------------------------------------------------------------------------------------
-- 3. Model Bridge & Craft Queue Helpers (Zero Allocations on Hot Path)
---------------------------------------------------------------------------------------------------
function H.getModel()
    return ns.StockBookModel
end

function H.resolveEcon(ctx)
    local raw = nil
    if type(ctx) == "table" and not H.isSecret(ctx) then
        local info = (type(ctx.econInfo) == "table" and not H.isSecret(ctx.econInfo)) and ctx.econInfo or nil
        local cand = (info and (info.effectiveKey or info.key)) or ctx.econKey or ctx.economy
        if not H.isSecret(cand) and type(cand) == "string" and cand ~= "" and cand ~= "auto" then
            raw = cand
        end
    end
    local M = H.getModel()
    if M and type(M.GetStore) == "function" then
        local okM, _, resolved = pcall(M.GetStore, raw)
        if okM and not H.isSecret(resolved) and type(resolved) == "string" and resolved ~= "" and resolved ~= "auto" then
            return resolved
        end
    end
    local econ = raw
    if (type(econ) ~= "string" or econ == "" or econ == "auto") and type(ns.ResolveEconKey) == "function" then
        local ok, ek = pcall(ns.ResolveEconKey, ctx)
        if ok and not H.isSecret(ek) and type(ek) == "string" and ek ~= "" and ek ~= "auto" then econ = ek end
    end
    if type(econ) ~= "string" or econ == "" or econ == "auto" then
        if type(ns.CurrentEconomyInfo) == "function" then
            local okI, curInfo = pcall(ns.CurrentEconomyInfo)
            if okI and type(curInfo) == "table" and not H.isSecret(curInfo) then
                local ck = curInfo.effectiveKey or curInfo.key
                if not H.isSecret(ck) and type(ck) == "string" and ck ~= "" and ck ~= "auto" then
                    econ = ck
                end
            end
        end
    end
    if type(econ) ~= "string" or econ == "" or econ == "auto" then
        local db = _G.MerchantMasterDB
        local dbEcon = (type(db) == "table" and not H.isSecret(db)) and db.activeEconomy or nil
        if not H.isSecret(dbEcon) and type(dbEcon) == "string" and dbEcon ~= "" and dbEcon ~= "auto" then
            econ = dbEcon
        else
            econ = "Normal-Horde"
        end
    end
    return econ
end

function H.syncQueueLookup(view)
    local bySpell = view._queuedBySpell
    local byItem = view._queuedByItem
    local byItemAll = view._queuedByItemAll
    for k in pairs(bySpell) do bySpell[k] = nil end
    for k in pairs(byItem) do byItem[k] = nil end
    if byItemAll then
        for k in pairs(byItemAll) do byItemAll[k] = nil end
    end
    local db = _G.MerchantMasterDB
    view._queueSynced = (type(db) == "table")
    local q = type(db) == "table" and db.craftOrderQueue or nil
    if type(q) ~= "table" then return end
    local econ = view._econ or H.resolveEcon(view._ctx or view._hostCtx)
    for i = 1, #q do
        local e = q[i]
        if type(e) == "table" and not H.isSecret(e) then
            local qEcon = (not H.isSecret(e.econ) and type(e.econ) == "string" and e.econ ~= "") and e.econ or nil
            if not (type(econ) == "string" and econ ~= "" and qEcon ~= nil and qEcon ~= econ) then
                local qty = floor(H.safeNum(e.qty, 0) or 0)
                if qty > 0 then
                    local sp = H.safeNum(e.spellID, nil)
                    if sp and sp > 0 then sp = floor(sp + 0.5) else sp = nil end
                    local oid = H.safeNum(e.outputItemID or e.itemID, nil)
                    if oid and oid > 0 then oid = floor(oid + 0.5) else oid = nil end
                    if sp then
                        bySpell[sp] = (bySpell[sp] or 0) + qty
                    elseif oid then
                        byItem[oid] = (byItem[oid] or 0) + qty
                    end
                    if oid and byItemAll then
                        byItemAll[oid] = (byItemAll[oid] or 0) + qty
                    end
                end
            end
        end
    end
end

function H.getQueuedQty(view, row)
    if not (view and row) then return 0 end
    local sp = H.safeNum(row.spellID, nil)
    if sp and sp > 0 then sp = floor(sp + 0.5) else sp = nil end
    local id = H.safeNum(row.itemID, nil)
    if id and id > 0 then id = floor(id + 0.5) else id = nil end
    if view._queueSynced then
        if sp then
            return (view._queuedBySpell[sp] or 0) + (id and view._queuedByItem[id] or 0)
        elseif id then
            local tbl = view._queuedByItemAll or view._queuedByItem
            return tbl[id] or 0
        end
        return 0
    end
    return floor(H.safeNum(row.queuedQty, 0) or 0)
end

function H.effectiveStatusKey(view, row)
    if not row then return "STOCKED" end
    local q = H.getQueuedQty(view, row)
    if q > 0 then return "QUEUED" end
    local st = tostring(row.status or "STOCKED")
    return st
end

function H.statusSortRank(view, row)
    local k = H.effectiveStatusKey(view, row)
    if k == "RESTOCK" and row then
        if row.onCooldown == true then
            return C.STATUS_SORT_RANK.ON_CD or 5
        elseif row.cdBlocked == true then
            return C.STATUS_SORT_RANK.CD_BLOCKED or 5
        end
    end
    return C.STATUS_SORT_RANK[k] or 0
end

function H.notifyQueueChanged(view)
    local ctx = view and (view._ctx or view._hostCtx)
    local syncFn = (ctx and ctx.syncUnifiedShoppingList)
        or (view and view._hostCtx and view._hostCtx.syncUnifiedShoppingList)
        or (ns.app and ns.app.syncUnifiedShoppingList)
    if type(syncFn) == "function" then
        pcall(syncFn)
    end
end

function H.openShoppingList(view)
    local ctx = view and (view._ctx or view._hostCtx)
    local openFn = (ctx and ctx.openShoppingWindow)
        or (view and view._hostCtx and view._hostCtx.openShoppingWindow)
        or (ns.app and ns.app.openShoppingWindow)
    if type(openFn) == "function" then
        pcall(openFn)
    end
end

function H.setFeedback(view, msg, tone, showCartBtn)
    if not view then return end
    view._feedbackMsg = msg or ""
    view._feedbackTone = tone or "info"
    view._feedbackShowCart = (showCartBtn == true)
    R.paintFeedback(view)
end

function H.formatQueueFeedback(res, fallbackName)
    if type(res) ~= "table" then
        if fallbackName then
            return format("Updated queue for %s.", fallbackName), "ok", true
        end
        return "Restock queue updated.", "ok", true
    end
    local qCount = floor(H.safeNum(res.queued or res.added or 0, 0) or 0)
    local qUnits = floor(H.safeNum(res.totalUnits or 0, 0) or 0)
    local pruned = floor(H.safeNum(res.pruned or 0, 0) or 0)
    local skipLoss = floor(H.safeNum(res.skippedLoss or 0, 0) or 0)
    local skipGap = floor(H.safeNum(res.skippedGap or 0, 0) or 0)
    local skipNoPrice = floor(H.safeNum(res.skippedNoPrice or 0, 0) or 0)
    local skipCD = floor(H.safeNum(res.skippedCooldown or 0, 0) or 0)

    local msg
    if qCount > 0 then
        if qUnits > 0 then
            msg = format("Queued %d %s (%d units)", qCount, qCount == 1 and "recipe" or "recipes", qUnits)
        else
            msg = format("Queued %d %s", qCount, qCount == 1 and "recipe" or "recipes")
        end
        if pruned > 0 then
            msg = msg .. format(" | Pruned %d", pruned)
        end
    elseif pruned > 0 then
        msg = format("Pruned %d completed %s", pruned, pruned == 1 and "entry" or "entries")
    else
        msg = "Queued 0 recipes"
    end

    if skipLoss > 0 or skipGap > 0 or skipNoPrice > 0 or skipCD > 0 then
        local sep = " | Skipped: "
        if skipLoss > 0 then
            msg = msg .. sep .. format("%d loss", skipLoss)
            sep = ", "
        end
        if skipGap > 0 then
            msg = msg .. sep .. format("%d low gap", skipGap)
            sep = ", "
        end
        if skipNoPrice > 0 then
            msg = msg .. sep .. format("%d no price", skipNoPrice)
            sep = ", "
        end
        if skipCD > 0 then
            msg = msg .. sep .. format("%d CD", skipCD)
        end
    end

    local tone = (qCount > 0) and "ok" or ((skipLoss > 0 or skipGap > 0 or skipNoPrice > 0 or skipCD > 0) and "warn" or "info")
    return msg, tone, (qCount > 0)
end

function H.triggerDropdown(btn, optsList, currentVal, onPick, minW)
    local T = ns.Theme
    if T and type(T.OpenDropDown) == "function" then
        T.OpenDropDown(btn, optsList, currentVal, onPick, minW or 176)
        return
    end
    -- Fallback cycle when OpenDropDown is unavailable in minimal mocks
    local nextIdx = 1
    for i = 1, #optsList do
        if optsList[i].key == currentVal then
            nextIdx = (i % #optsList) + 1
            break
        end
    end
    if optsList[nextIdx] and onPick then
        onPick(optsList[nextIdx].key)
    end
end

function H.hideTargetEdit(view)
    local eb = view and view.tableCard and view.tableCard.targetEdit
    if eb then
        eb._itemID = nil
        if eb.ClearFocus then eb:ClearFocus() end
        if eb.Hide then eb:Hide() end
    end
end

function H.isTargetEditFocused(view)
    local eb = view and view.tableCard and view.tableCard.targetEdit
    if not (eb and eb._itemID ~= nil and H.shown(eb)) then return false end
    if type(eb.HasFocus) == "function" then
        local ok, focused = pcall(eb.HasFocus, eb)
        if ok then return focused == true end
    end
    return true
end

function H.syncTargetEditAnchor(view)
    local tc = view and view.tableCard
    local eb = tc and tc.targetEdit
    if not (eb and eb._itemID ~= nil and H.shown(eb)) then return end
    local targetItemID = eb._itemID
    local matchBtn = nil
    if tc.rows then
        for i = 1, C.POOL_ROWS do
            local row = tc.rows[i]
            if row and row._row and row._row.itemID == targetItemID and H.shown(row) then
                matchBtn = row.valBtn
                break
            end
        end
    end
    if matchBtn then
        if eb.SetFrameLevel then
            local baseLvl = (matchBtn.GetFrameLevel and H.safeNum(matchBtn:GetFrameLevel(), 20)) or 20
            eb:SetFrameLevel(baseLvl + 10)
        end
        eb:ClearAllPoints()
        eb:SetPoint("CENTER", matchBtn, "CENTER", 0, 0)
        eb:SetSize(max(40, (matchBtn.GetWidth and H.safeNum(matchBtn:GetWidth(), 40)) or 40), 22)
    else
        H.hideTargetEdit(view)
    end
end

function H.countPrunableQueueEntries(view, snap)
    local db = _G.MerchantMasterDB
    local q = type(db) == "table" and db.craftOrderQueue or nil
    if type(q) ~= "table" then return 0 end
    local econ = view and (view._econ or H.resolveEcon(view._ctx or view._hostCtx)) or nil
    local rows = (snap and snap.rows) or C.EMPTY_TBL
    local prunable = 0
    for i = 1, #q do
        local entry = q[i]
        if type(entry) == "table" and not H.isSecret(entry)
            and (entry.source == "stock_book" or entry.source == "stock_book_forced")
            and (entry.econ == nil or econ == nil or entry.econ == econ) then
            local isForcedQ = (entry.source == "stock_book_forced" or entry.forced == true)
            local qSp = H.safeNum(entry.spellID, nil)
            if qSp and qSp > 0 then qSp = floor(qSp + 0.5) else qSp = nil end
            local qOid = H.safeNum(entry.outputItemID or entry.itemID, nil)
            if qOid and qOid > 0 then qOid = floor(qOid + 0.5) else qOid = nil end
            local keep = false
            for j = 1, #rows do
                local sr = rows[j]
                if sr then
                    local rSp = H.safeNum(sr.spellID, nil)
                    if rSp and rSp > 0 then rSp = floor(rSp + 0.5) else rSp = nil end
                    local rId = H.safeNum(sr.itemID, nil)
                    if rId and rId > 0 then rId = floor(rId + 0.5) else rId = nil end
                    local matched = (qSp and rSp and qSp == rSp) or ((not qSp or not rSp) and qOid and rId and qOid == rId)
                    if matched then
                        if isForcedQ then
                            if (H.safeNum(sr.rawShortfall, 0) or 0) > 0 then
                                keep = true
                            end
                        else
                            if sr.status == "RESTOCK" and (H.safeNum(sr.queueQty, 0) or 0) > 0
                                and sr.onCooldown ~= true then
                                keep = true
                            end
                        end
                        break
                    end
                end
            end
            if not keep then
                prunable = prunable + 1
            end
        end
    end
    return prunable
end

function H.isBookItem(bookItems, itemID)
    if not (itemID and type(bookItems) == "table") then return false end
    return bookItems[itemID] ~= nil or bookItems[tostring(itemID)] ~= nil
end

function H.tryInsertItemLink(itemID, itemName, quality)
    local id = H.safeNum(itemID, nil)
    if not id or id <= 0 then return false end
    local link = nil
    local primary = _G.C_Item and _G.C_Item.GetItemInfo
    if type(primary) == "function" then
        local ok, _, l = pcall(primary, id)
        if ok and not H.isSecret(l) and type(l) == "string" and l ~= "" then
            link = l
        end
    end
    if not link and type(_G.GetItemInfo) == "function" and _G.GetItemInfo ~= primary then
        local ok, _, l = pcall(_G.GetItemInfo, id)
        if ok and not H.isSecret(l) and type(l) == "string" and l ~= "" then
            link = l
        end
    end
    if not link then
        local qHex = C.QUALITY_HEX[floor(H.safeNum(quality, 1) or 1)] or "ffffff"
        local nm = (not H.isSecret(itemName) and type(itemName) == "string" and itemName ~= "") and itemName or ("Item #" .. tostring(floor(id)))
        link = format("|cff%s|Hitem:%d|h[%s]|h|r", qHex, floor(id), nm)
    end
    if type(_G.ChatEdit_InsertLink) == "function" then
        local okI, accepted = pcall(_G.ChatEdit_InsertLink, link)
        if okI and accepted == true then return true end
    end
    if type(_G.HandleModifiedItemClick) == "function" then
        local okH, handled = pcall(_G.HandleModifiedItemClick, link)
        if okH and handled == true then return true end
    end
    local sb = ns.app and ns.app.ui and ns.app.ui.searchBox
    if sb and sb.HasFocus then
        local okF, focused = pcall(sb.HasFocus, sb)
        if okF and focused == true and type(ns.AllowItemInsert) == "function" then
            local okA, acc = pcall(ns.AllowItemInsert, link)
            if okA and acc == true then return true end
        end
    end
    return false
end

function H.openRowQuickLook(view, owner, r)
    if not (view and r) then return false end
    local ctx = view._ctx or view._hostCtx
    local openQL = (ctx and ctx.openQuickLook) or (view._hostCtx and view._hostCtx.openQuickLook)
    if type(openQL) ~= "function" then return false end
    local rec = r.recipe
    if not rec then
        local M = H.getModel()
        if M and type(M.ResolveRecipe) == "function" then
            rec = M.ResolveRecipe(r.itemID, r.spellID, ctx and ctx.profMap or nil)
        end
    end
    local qd
    if owner then
        local slot = (owner._qlDataSlot == 1) and 2 or 1
        owner._qlDataSlot = slot
        if slot == 1 then
            owner._qlDataA = owner._qlDataA or owner._qlData or {}
            qd = owner._qlDataA
        else
            owner._qlDataB = owner._qlDataB or {}
            qd = owner._qlDataB
        end
        owner._qlData = qd
    else
        local slot = (view._sharedQlDataSlot == 1) and 2 or 1
        view._sharedQlDataSlot = slot
        if slot == 1 then
            view._sharedQlDataA = view._sharedQlDataA or view._sharedQlData or {}
            qd = view._sharedQlDataA
        else
            view._sharedQlDataB = view._sharedQlDataB or {}
            qd = view._sharedQlDataB
        end
        view._sharedQlData = qd
    end
    qd.recipe = rec
    qd.itemID = r.itemID
    qd.outputItemID = r.itemID
    qd.spellID = r.spellID or (rec and rec.spellID) or nil
    qd.name = r.name
    qd.icon = H.resolveIcon(r)
    qd.prof = r.prof or (rec and rec.prof) or nil
    qd.numMade = max(1, floor(H.safeNum(r.recipeYield or r.numMade or (rec and rec.numMade), 1) or 1))
    qd.unitAH = r.sellPriceC or (r.sellPriceG and floor(r.sellPriceG * 10000 + 0.5)) or nil
    qd.craftCost = r.craftCostC or (r.craftCostG and floor(r.craftCostG * 10000 + 0.5)) or nil
    qd.profit = (r.profitPerUnitG ~= nil) and floor(r.profitPerUnitG * 10000 + (r.profitPerUnitG >= 0 and 0.5 or -0.5)) or nil
    qd._stockBook = true
    qd.depositG = r.depositG
    local payload = qd
    local buildRow = ns.app and ns.app.buildRecipeQuickLookRow
    if type(buildRow) == "function" then
        local okB, built = pcall(buildRow, qd)
        if okB and type(built) == "table" then
            payload = built
        end
    end
    local okO, res = pcall(openQL, "recipe", payload, { owner = owner })
    return okO and res ~= nil
end

function H.handleRowClick(view, rowFrame, btnName)
    local r = rowFrame and rowFrame._row
    if not r then return end
    if btnName == "RightButton" then
        B.openRowMenu(view, rowFrame, r)
        return
    end
    local shiftClick = H.isShiftDown()
    if not shiftClick and type(_G.IsModifiedClick) == "function" then
        local okM, mod = pcall(_G.IsModifiedClick, "CHATLINK")
        if okM and not H.isSecret(mod) and mod == true then
            shiftClick = true
        end
    end
    if shiftClick and H.tryInsertItemLink(r.itemID, r.name, r.quality) then
        return
    end
    H.openRowQuickLook(view, rowFrame, r)
end

function H.isQuickRefreshAHOpen()
    local ms = ns.MarketScan
    if ms and type(ms.IsAHOpen) == "function" then
        local ok, open, hasModern = pcall(ms.IsAHOpen)
        if not ok then return false, false, false end
        local rawOpen = (not H.isSecret(open) and open == true) and true or false
        local modern = (not H.isSecret(hasModern) and hasModern == true) and true or false
        return rawOpen and modern, rawOpen, modern
    end
    local rawCAH = _G.C_AuctionHouse
    if rawCAH ~= nil and H.isSecret(rawCAH) then return false, false, false end
    local modern = (type(rawCAH) == "table") and true or false
    local ah = _G.AuctionHouseFrame
    if ah ~= nil then
        if H.isSecret(ah) then return false, false, false end
        if (type(ah) == "table" or type(ah) == "userdata") and not H.isSecret(ah.IsShown) and type(ah.IsShown) == "function" then
            local ok, vis = pcall(ah.IsShown, ah)
            if ok and not H.isSecret(vis) and vis == true then return modern, true, modern end
        end
    end
    return false, false, modern
end

function H.notifyQuickRefresh(view, msg)
    local textMsg = tostring(msg or "")
    if textMsg == "" then return end
    local btn = view and view.quickRefreshBtn
    if btn then btn._qrLastNotice = textMsg end
    H.setFeedback(view, textMsg, "info", false)
    local toast = ns.app and ns.app.ui and ns.app.ui.toast
    if toast and type(toast.ShowToast) == "function" then
        pcall(toast.ShowToast, textMsg, "info", 2.8)
    end
    local chat = _G.DEFAULT_CHAT_FRAME
    if chat and not H.isSecret(chat) and type(chat) == "table" and not H.isSecret(chat.AddMessage) and type(chat.AddMessage) == "function" then
        pcall(chat.AddMessage, chat, "|cffffd200MerchantMaster:|r " .. textMsg)
    end
end

function H.syncQuickRefreshBtn(view)
    local btn = view and view.quickRefreshBtn
    if not btn then return nil, false, 0, false, false end
    local ms = ns.MarketScan
    local st = (ms and type(ms.GetQuickRefreshState) == "function") and ms.GetQuickRefreshState("stock_book") or nil
    local scanning = (not H.isSecret(st) and type(st) == "table" and not H.isSecret(st.active) and st.active == true)
    local ahOpen, rawOpen, hasModern = H.isQuickRefreshAHOpen()
    local M = H.getModel()
    local ids = (M and type(M.CollectQuickRefreshItems) == "function") and M.CollectQuickRefreshItems(view._econ) or C.EMPTY_TBL
    local count = type(ids) == "table" and #ids or 0
    local pal = H.getPalette()
    local ic = btn._mmIcon
    btn._qrAHOpen = ahOpen
    btn._qrItemCount = count
    if scanning then
        btn._qrState = "scanning"
        if btn.SetAlpha then btn:SetAlpha(1.0) end
        if btn.SetActive then btn:SetActive(true) end
        if ic and ic.SetDesaturated then ic:SetDesaturated(false) end
        if ic and ic.SetVertexColor then
            local ac = (pal and (pal.accentBlue or pal.gold)) or C.FALLBACK_PAL.accentBlue
            ic:SetVertexColor(ac[1], ac[2], ac[3], 1.0)
        end
    elseif ahOpen and count > 0 then
        btn._qrState = "ready"
        if btn.SetAlpha then btn:SetAlpha(1.0) end
        if btn.SetActive then btn:SetActive(false) end
        if ic and ic.SetDesaturated then ic:SetDesaturated(false) end
        if ic and ic.SetVertexColor then
            local tc = (pal and pal.text) or C.FALLBACK_PAL.text
            ic:SetVertexColor(tc[1], tc[2], tc[3], tc[4] or 1.0)
        end
    else
        btn._qrState = ahOpen and "empty" or "ah_closed"
        if btn.SetAlpha then btn:SetAlpha(0.55) end
        if btn.SetActive then btn:SetActive(false) end
        if ic and ic.SetDesaturated then ic:SetDesaturated(true) end
        if ic and ic.SetVertexColor then
            local mc = (pal and pal.textMuted) or C.FALLBACK_PAL.textMuted
            ic:SetVertexColor(mc[1], mc[2], mc[3], 1.0)
        end
    end
    return st, ahOpen, count, rawOpen, hasModern
end

function H.showQuickRefreshTooltip(self, view, st, ahOpen, count, rawOpen, hasModern)
    if not self then return end
    if ahOpen == nil then
        st, ahOpen, count, rawOpen, hasModern = H.syncQuickRefreshBtn(view)
    end
    count = floor(H.safeNum(count, 0) or 0)
    local unitWord = (count == 1) and "item" or "items"
    local scanning = (not H.isSecret(st) and type(st) == "table" and not H.isSecret(st.active) and st.active == true)
    local title
    if scanning then
        title = "Quick Refresh (Stock Book)"
    else
        title = format("Quick Refresh (%d %s)", count, unitWord)
    end
    local gt = H.beginTooltip(self, "ANCHOR_BOTTOMLEFT", nil, title)
    if not gt then return end
    if scanning then
        local done = floor(H.safeNum(st.done, 0) or 0)
        local total = floor(H.safeNum(st.total, count) or count)
        gt:AddLine(format("Scanning %d/%d... (click to cancel)", done, total), 1, 1, 1, true)
    elseif not ahOpen then
        gt:AddLine("Scans live AH prices for all Stock Book recipes and reagents.", 0.80, 0.80, 0.84, true)
        gt:AddLine((rawOpen and not hasModern) and "Quick Refresh requires the modern Auction House." or "Open the Auction House to scan these items.", 0.80, 0.80, 0.84, true)
    elseif count <= 0 then
        gt:AddLine("Add craftable recipes to your Stock Book to scan them.", 0.80, 0.80, 0.84, true)
    else
        gt:AddLine(format("Scans live AH prices for all Stock Book recipes and reagents (%d %s).", count, unitWord), 1, 1, 1, true)
    end
    H.finishTooltip(gt)
end

function H.onQuickRefreshClick(self, view)
    local ms = ns.MarketScan
    local st = (ms and type(ms.GetQuickRefreshState) == "function") and ms.GetQuickRefreshState("stock_book") or nil
    local function syncAndRefreshTip()
        local s, open, cnt, raw, modern = H.syncQuickRefreshBtn(view)
        if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
            H.showQuickRefreshTooltip(self, view, s, open, cnt, raw, modern)
        end
    end
    if not H.isSecret(st) and type(st) == "table" and not H.isSecret(st.active) and st.active == true then
        if ms and type(ms.CancelQuickRefresh) == "function" then
            ms.CancelQuickRefresh("stock_book")
        elseif ms and type(ms.StartScopedQuickRefresh) == "function" then
            ms.StartScopedQuickRefresh({}, { scopeKey = "stock_book" })
        end
        syncAndRefreshTip()
        return
    end
    local ahOpen, rawOpen, hasModern = H.isQuickRefreshAHOpen()
    if not ahOpen then
        H.notifyQuickRefresh(view, (rawOpen and not hasModern) and "Quick Refresh requires the modern Auction House." or "Open the Auction House to run Quick Refresh.")
        syncAndRefreshTip()
        return
    end
    local M = H.getModel()
    local ids = (M and type(M.CollectQuickRefreshItems) == "function") and M.CollectQuickRefreshItems(view._econ) or C.EMPTY_TBL
    if type(ids) ~= "table" or #ids == 0 then
        H.notifyQuickRefresh(view, "Add craftable recipes to your Stock Book to scan them.")
        syncAndRefreshTip()
        return
    end
    if ms and type(ms.StartScopedQuickRefresh) == "function" then
        local okStart, reason = ms.StartScopedQuickRefresh(ids, {
            scopeKey = "stock_book",
            label = "Stock Book",
            onProgress = function()
                syncAndRefreshTip()
            end,
            onComplete = function()
                local stillOpen = H.isQuickRefreshAHOpen()
                local cah = _G.C_AuctionHouse
                if stillOpen and type(cah) == "table" and type(cah.QueryOwnedAuctions) == "function" then
                    local ready = true
                    if type(cah.IsThrottledMessageSystemReady) == "function" then
                        local okR, rdy = pcall(cah.IsThrottledMessageSystemReady)
                        ready = okR and not H.isSecret(rdy) and rdy == true
                    end
                    if ready then
                        pcall(cah.QueryOwnedAuctions, {})
                    end
                end
                syncAndRefreshTip()
                SB.Invalidate("prices")
                if H.shown(view) then
                    local appRef = ns.app
                    if appRef and type(appRef.refresh) == "function"
                        and appRef.activeTab == "stock_book"
                        and not appRef._minimized
                        and appRef.panel and H.shown(appRef.panel) then
                        pcall(appRef.refresh)
                    else
                        SB.Refresh(view._ctx)
                    end
                end
            end,
        })
        if okStart == false and reason == "busy" then
            H.notifyQuickRefresh(view, "Auction House channel is busy. Try again shortly.")
        end
    end
    syncAndRefreshTip()
end

function H.makeSortComparator(view)
    return function(a, b)
        local col = view._sortCol or "default"
        local asc = (view._sortAsc == true)
        if col == "default" then
            local ra = H.statusSortRank(view, a)
            local rb = H.statusSortRank(view, b)
            if ra ~= rb then return ra > rb end
            local pa = H.safeNum(a.profitPerUnitG, -1e12) or -1e12
            local pb = H.safeNum(b.profitPerUnitG, -1e12) or -1e12
            if pa ~= pb then return pa > pb end
            local na = a.nameLow or ""
            local nb = b.nameLow or ""
            if na ~= nb then return na < nb end
            return (tonumber(a.itemID) or 0) < (tonumber(b.itemID) or 0)
        elseif col == "name" then
            local na = a.nameLow or ""
            local nb = b.nameLow or ""
            if na ~= nb then
                if asc then return na < nb else return na > nb end
            end
        elseif col == "status" then
            local ra = H.statusSortRank(view, a)
            local rb = H.statusSortRank(view, b)
            if ra ~= rb then
                if asc then return ra < rb else return ra > rb end
            end
        elseif col == "profitPerUnitG" then
            local pa = H.safeNum(a.profitPerUnitG, nil)
            local pb = H.safeNum(b.profitPerUnitG, nil)
            if (pa == nil) ~= (pb == nil) then
                return pa ~= nil
            elseif pa ~= nil and pb ~= nil and pa ~= pb then
                if asc then return pa < pb else return pa > pb end
            end
        else
            local va = H.safeNum(a[col], 0) or 0
            local vb = H.safeNum(b[col], 0) or 0
            if va ~= vb then
                if asc then return va < vb else return va > vb end
            end
        end
        local fa = a.nameLow or ""
        local fb = b.nameLow or ""
        if fa ~= fb then return fa < fb end
        return (tonumber(a.itemID) or 0) < (tonumber(b.itemID) or 0)
    end
end

function H.getCharScope(view)
    local db = _G.MerchantMasterDB
    if type(db) == "table" and not H.isSecret(db) and db.stockBookCharScope ~= nil then
        return (db.stockBookCharScope == "this") and "this" or "all"
    end
    if view and view._charScope == "this" then
        return "this"
    end
    return "all"
end

function H.setCharScope(view, scope)
    local norm = (scope == "this") and "this" or "all"
    if type(_G.MerchantMasterDB) ~= "table" then
        _G.MerchantMasterDB = {}
    end
    _G.MerchantMasterDB.stockBookCharScope = norm
    if view then
        view._charScope = norm
    end
    return norm
end

function H.filterAndSort(view)
    local dst = view._filteredRows
    local snap = view._snapshot
    local src = (snap and snap.rows) or C.EMPTY_TBL
    local rawQ = tostring(view._searchQuery or "")
    local qTrim = (rawQ:match("^%s*(.-)%s*$")) or ""
    local hasQ = (qTrim ~= "")
    local restockOnly = (view._filterMode == "restock")
    local thisCharOnly = (H.getCharScope(view) == "this")
    view._charScope = thisCharOnly and "this" or "all"
    local M = H.getModel()
    local matchFn = (M and type(M.MatchesSearch) == "function") and M.MatchesSearch or nil
    local n = 0
    for i = 1, #src do
        local r = src[i]
        if type(r) == "table" then
            local eff = H.effectiveStatusKey(view, r)
            local match = true
            if thisCharOnly and r.isThisChar ~= true then
                match = false
            end
            if match and restockOnly then
                match = (eff == "RESTOCK" or eff == "QUEUED" or r.status == "RESTOCK")
            end
            if match and hasQ then
                local hay = tostring(r.name or "")
                    .. " " .. tostring(r.prof or "")
                    .. " " .. tostring(r.profLabel or H.profShort(r.prof))
                    .. " " .. tostring(eff)
                    .. " " .. tostring(C.STATUS_SEARCH_LABELS[eff] or "")
                    .. (r.onCooldown and " on cd cooldown" or "")
                    .. " " .. tostring(r.itemID or "")
                if matchFn then
                    match = matchFn(hay, qTrim)
                else
                    match = (find(lower(hay), lower(qTrim), 1, true) ~= nil)
                end
            end
            if match then
                n = n + 1
                dst[n] = r
            end
        end
    end
    for i = #dst, n + 1, -1 do
        dst[i] = nil
    end
    if n > 1 then
        tsort(dst, view._sortFn)
    end
    return n
end

---------------------------------------------------------------------------------------------------
-- 4. Rich Plain-English Tooltips (Zero Runtime Table Allocations)
---------------------------------------------------------------------------------------------------
function H.showStockTooltip(owner, r)
    local gt = H.beginTooltip(owner, "ANCHOR_RIGHT", nil, tostring(r.name or "Item") .. " - Stock Breakdown")
    if not gt then return end
    local onAH = floor(H.safeNum(r.onAH, 0) or 0)
    local inStorage = floor(H.safeNum(r.inStorage, 0) or 0)
    local total = floor(H.safeNum(r.totalStock, onAH + inStorage) or 0)
    local target = floor(H.safeNum(r.targetQty, 0) or 0)
    local bd = type(r.breakdown) == "table" and r.breakdown or nil
    local readyBags = floor(H.safeNum(r.readyBags or (bd and bd.readyBags), 0) or 0)
    local readyBank = floor(H.safeNum(r.readyBank or (bd and bd.readyBank), 0) or 0)
    local mail = floor(H.safeNum(r.mailQty or (bd and bd.mail), 0) or 0)
    local inTransit = floor(H.safeNum(r.inTransitQty or (bd and bd.inTransit), 0) or 0)
    local ahSoldPending = floor(H.safeNum(r.ahSoldPending or (bd and bd.ahSoldPending), 0) or 0)
    local guildQty = floor(H.safeNum(r.guildQty or (bd and bd.guild), 0) or 0)
    local bound = floor(H.safeNum((r.boundBags or 0) + (r.boundBank or 0), 0) or 0)
    if bound == 0 and bd then
        bound = floor(H.safeNum((bd.boundBags or 0) + (bd.boundBank or 0), 0) or 0)
    end

    gt:AddLine(format("On Auction House: %d", onAH), 0.88, 0.94, 1.00)
    if ahSoldPending > 0 then
        gt:AddLine(format("Sold Pending (Awaiting Mail): %d (excluded from active AH)", ahSoldPending), 0.96, 0.84, 0.46)
    end
    gt:AddLine(format("In Storage (Tradable): %d", inStorage), 0.90, 0.92, 0.96)
    gt:AddLine(format("  Bags: %d  |  Bank: %d  |  Mail: %d  |  In Transit: %d", readyBags, readyBank, mail, inTransit), 0.76, 0.80, 0.86)
    if guildQty > 0 then
        gt:AddLine(format("Guild Bank: %d (separate from Storage)", guildQty), 0.74, 0.86, 0.96)
    end
    if bound > 0 then
        gt:AddLine(format("Excluded Soulbound: %d (cannot be posted on AH)", bound), 0.95, 0.72, 0.42)
    end
    gt:AddLine(format("Total Available: %d / Target: %d", total, target), 0.98, 0.88, 0.56)
    H.finishTooltip(gt)
end

function H.showTargetMakeTooltip(owner, r, settings)
    local gt = H.beginTooltip(owner, "ANCHOR_RIGHT", nil, "Target, Min Trigger & Batch Math")
    if not gt then return end
    local target = floor(H.safeNum(r.targetQty, 0) or 0)
    local total = floor(H.safeNum(r.totalStock, 0) or 0)
    local rawGap = floor(H.safeNum(r.rawShortfall, max(0, target - total)) or 0)
    local effMin = floor(H.safeNum(r.effMin, 1) or 1)
    local batchStep = floor(H.safeNum(r.batchStep, 1) or 1)
    local yld = max(1, floor(H.safeNum(r.recipeYield, 1) or 1))
    local toMake = floor(H.safeNum(r.toMake, 0) or 0)
    local crafts = floor(H.safeNum(r.craftsNeeded, 0) or 0)
    local pct = floor(H.safeNum(settings and settings.minRestockPct, 25) or 25)
    local baseMin = floor(H.safeNum(settings and settings.minRestockQty, 1) or 1)
    local triggerSource
    if r.minRestock ~= nil then
        triggerSource = "per-item override"
    elseif pct <= 0 then
        triggerSource = (baseMin <= 1) and "any shortfall" or format("min %d floor", baseMin)
    else
        local pctMin = ceil(target * (pct / 100.0) - 1e-9)
        if baseMin > pctMin then
            triggerSource = format("min %d floor", baseMin)
        else
            triggerSource = format("%d%% trigger rule", pct)
        end
    end

    gt:AddLine(format("Target: %d  |  Current Stock: %d  |  Shortfall: %d", target, total, rawGap), 0.94, 0.96, 1.00)
    gt:AddLine(format("Min Trigger: %d units (%s)", effMin, triggerSource), 0.82, 0.88, 0.94)
    gt:AddLine(format("Batch Step: %d units (recipe yields %d per craft)", batchStep, yld), 0.82, 0.88, 0.94)
    if toMake > 0 then
        gt:AddLine(format("To Make: %d units (%d %s)", toMake, crafts, crafts == 1 and "craft" or "crafts"), 0.50, 0.95, 0.68)
    elseif rawGap > 0 and rawGap < effMin then
        gt:AddLine(format("Held as LOW GAP: missing %d < Min Trigger %d.", rawGap, effMin), 1.00, 0.82, 0.36)
    else
        gt:AddLine("Fully stocked at or above target.", 0.64, 0.90, 0.72)
    end
    gt:AddLine("Click the target number to type a value, or use - / + (Shift = 5x).", 0.72, 0.76, 0.82)
    H.finishTooltip(gt)
end

function H.showSuggestedTooltip(owner, r, settings)
    local gt = H.beginTooltip(owner, "ANCHOR_RIGHT", nil, "Suggested Target Math")
    if not gt then return end
    local sug = floor(H.safeNum(r.suggestedTarget, 0) or 0)
    local sugMake = floor(H.safeNum(r.suggestedMake, 0) or 0)
    local dir = tostring(r.sugDir or "none")
    local hours = floor(H.safeNum(settings and settings.upkeepHours, 8) or 8)
    local yld = max(1, floor(H.safeNum(r.recipeYield, 1) or 1))
    local sold7 = floor(H.safeNum(r.ahSoldLast7, 0) or 0)
    local prev7 = floor(H.safeNum(r.ahSoldPrev7, 0) or 0)
    local sold30 = floor(H.safeNum(r.ahSold30d, 0) or 0)
    local exp30 = floor(H.safeNum(r.expired30d, 0) or 0)
    local st = H.safeNum(r.recentSellThrough, nil)
    local realmDaily = H.safeNum(r.realmDailySold, nil)

    gt:AddLine(format("Suggested Target: %d units (Upkeep window: %dh)", sug, hours), 0.98, 0.90, 0.56)
    if sugMake > 0 then
        gt:AddLine(format("Applying this would need %d more units to reach %d.", sugMake, sug), 0.78, 0.92, 1.00)
    else
        gt:AddLine("Your current stock already covers this suggested target.", 0.72, 0.92, 0.78)
    end
    if type(r.sugReason) == "string" and r.sugReason ~= "" then
        gt:AddLine("Reason: " .. r.sugReason, 0.92, 0.94, 0.98)
    end
    if dir == "up" or dir == "down" or dir == "steady" then
        gt:AddLine(format("Your 30d AH History: %d sold (%d last 7d, %d prev 7d), %d expired", sold30, sold7, prev7, exp30), 0.88, 0.90, 0.94)
        if st ~= nil then
            gt:AddLine(format("Sell-Through Rate: %.0f%%", st * 100.0), 0.84, 0.90, 0.96)
        end
        if dir == "up" then
            gt:AddLine("Nudged UP (+20%): strong sell-through, 0 recent expiries, and profitable.", 0.45, 0.96, 0.65)
        elseif dir == "down" then
            gt:AddLine("Shifted DOWN: slow sell-through or recent expiries detected.", 1.00, 0.76, 0.36)
        else
            gt:AddLine("Steady: matches your recent personal AH sales velocity.", 0.84, 0.88, 0.92)
        end
    elseif dir == "realm" then
        gt:AddLine("Source: Realm AH Velocity Fallback (0 personal sales in 30d).", 0.62, 0.86, 1.00)
        if realmDaily and realmDaily > 0 then
            gt:AddLine(format("Est. Realm Daily Sold: %.1f/day (targets ~15%% share for %dh).", realmDaily, hours), 0.84, 0.88, 0.94)
        end
        local realmObsH = tonumber(r.realmObsHours)
        if r.realmIsNewItem == true or (realmObsH and realmObsH < 24) then
            gt:AddLine(format("Launch window: %dh tracked so far (damped under 24h; monitor restock closely).",
                max(1, floor((realmObsH or 1) + 0.5))), 1.00, 0.78, 0.36)
        end
    else
        gt:AddLine("No personal 30d sales or realm velocity yet; keeping current target.", 0.74, 0.78, 0.84)
    end
    if yld > 1 then
        gt:AddLine(format("Aligned cleanly to recipe yield (%d per craft).", yld), 0.74, 0.78, 0.84)
    end
    gt:AddLine("Click Use to copy this suggested number into Target.", 0.72, 0.76, 0.82)
    H.finishTooltip(gt)
end

function H.showProfitTooltip(owner, r)
    local gt = H.beginTooltip(owner, "ANCHOR_RIGHT", nil, "Craft Cost, Fee & Deposit Breakdown")
    if not gt then return end
    local sellG = H.safeNum(r.sellPriceG, nil)
    local costG = H.safeNum(r.craftCostG, nil)
    local depG = H.safeNum(r.depositG, 0) or 0
    local depPct = floor((H.safeNum(r.depositRate, 0.20) or 0.20) * 100 + 0.5)
    local profG = H.safeNum(r.profitPerUnitG, nil)
    local margin = H.cleanZero(r.marginPct, 0.05)
    local cutRate = H.safeNum(r.ahCutRate, nil)
    if cutRate == nil then
        local db = _G.MerchantMasterDB
        local applyCut = (r.applyAHCut ~= nil) and (r.applyAHCut == true)
            or not (type(db) == "table" and not H.isSecret(db) and db.applyAHCut == false)
        if not applyCut then
            cutRate = 0
        else
            cutRate = (type(ns.GetDynamicAHCut) == "function" and H.safeNum(ns.GetDynamicAHCut(), 0.05)) or 0.05
        end
    end
    local cutPct = floor(cutRate * 100 + 0.5)
    local feeG = H.safeNum(r.ahFeeUnitG, nil)
    if feeG == nil and sellG then feeG = sellG * cutRate end

    if sellG then
        gt:AddLine("AH Sell Price / Unit: " .. H.fmtGoldDetail(sellG, false), 0.94, 0.96, 1.00)
        if cutRate > 0 then
            gt:AddLine(format("%d%% AH Cut: -%s", cutPct, H.fmtGoldDetail(feeG, false)), 0.86, 0.76, 0.76)
        else
            gt:AddLine("AH Cut: 0% (OFF)", 0.76, 0.80, 0.84)
        end
    else
        gt:AddLine("AH Sell Price / Unit: Missing (scan AH or load snapshots)", 1.00, 0.72, 0.36)
    end
    gt:AddLine(format("8h AH Deposit (%d%% vendor): -%s", depPct, H.fmtGoldDetail(depG, false)), 0.86, 0.78, 0.72)
    if costG then
        gt:AddLine("Live Craft Cost / Unit: -" .. H.fmtGoldDetail(costG, false), 0.90, 0.86, 0.82)
    else
        gt:AddLine("Live Craft Cost / Unit: Missing reagent price(s)", 1.00, 0.72, 0.36)
    end
    if profG ~= nil then
        local isPos = profG >= 0
        local mStr = (margin ~= nil) and format(" (%.1f%%)", margin) or ""
        gt:AddLine("Net Profit / Unit: " .. H.fmtGoldDetail(profG, true) .. mStr,
            isPos and 0.40 or 1.00, isPos and 0.96 or 0.50, isPos and 0.62 or 0.54)
    else
        gt:AddLine("Profit unknown (NO PRICE). Protected from auto-queueing.", 0.96, 0.80, 0.42)
    end
    H.finishTooltip(gt)
end

function H.showStatusTooltip(owner, view, r)
    local st = H.effectiveStatusKey(view, r)
    local gt = H.beginTooltip(owner, "ANCHOR_RIGHT", nil, "Restock Status: " .. st)
    if not gt then return end
    if st == "QUEUED" then
        local q = H.getQueuedQty(view, r)
        local yld = max(1, floor(H.safeNum(r.recipeYield, 1) or 1))
        local crafts = max(1, ceil(q / yld))
        if yld > 1 then
            gt:AddLine(format("Currently queued: %d units (%d %s) in Craft Queue / Shopping List.", q, crafts, crafts == 1 and "craft" or "crafts"), 0.56, 0.96, 0.72)
        else
            gt:AddLine(format("Currently queued: %d %s in Craft Queue / Shopping List.", q, q == 1 and "unit" or "units"), 0.56, 0.96, 0.72)
        end
        gt:AddLine("Click to open Shopping List. Shift-click to unqueue.", 0.76, 0.82, 0.88)
    elseif st == "RESTOCK" then
        if r.onCooldown == true then
            local rem = (type(r.cdRemainingLabel) == "string" and r.cdRemainingLabel ~= "") and (" (" .. r.cdRemainingLabel .. " remaining)") or ""
            gt:AddLine("On cooldown" .. rem .. "; skipped by Restock All until ready.", 1.00, 0.82, 0.42)
            gt:AddLine("Shift-click to force-queue anyway.", 0.78, 0.84, 0.90)
        elseif r.cdBlocked == true then
            gt:AddLine("Shared cooldown slot is already queued or claimed by a higher-priority recipe.", 1.00, 0.82, 0.42)
            gt:AddLine("Skipped by Restock All to avoid shared-CD conflicts.", 0.78, 0.84, 0.90)
        elseif r.isKnown == false then
            local BS = ns.BadgeSpec
            local isRepLock = (r.reqRep ~= nil and r.repMet == false)
            local rDesc = BS and BS.GetRisk(isRepLock and "REP_LOCK" or "UNOWNED") or nil
            gt:AddLine("Learn recipe first", 0.78, 0.84, 0.90)
            if rDesc and rDesc.tip and rDesc.tip ~= "" then
                gt:AddLine(rDesc.tip, 1.00, 0.88, 0.45, true)
            else
                gt:AddLine("Recipe is not known on this character or tracked alts.", 0.72, 0.78, 0.86, true)
            end
        else
            local toMake = floor(H.safeNum(r.toMake, 0) or 0)
            local crafts = floor(H.safeNum(r.craftsNeeded, 0) or 0)
            gt:AddLine(format("Ready to restock %d units (%d %s).", toMake, crafts, crafts == 1 and "craft" or "crafts"), 0.74, 0.92, 1.00)
            gt:AddLine("Click +Queue to add this recipe to your Shopping List.", 0.82, 0.86, 0.92)
        end
    elseif st == "SKIP_LOSS" then
        local BS = ns.BadgeSpec
        if r.belowMatVerified == true then
            local bmDesc = BS and BS.GetAction("BUY_MAT") or nil
            gt:AddLine((bmDesc and bmDesc.tip) or "Finished AH spot is below normalized mat cost -- buy finished instead of crafting.", 0.80, 0.98, 0.95, true)
        elseif r.isLevelingDump == true or r.riskCode == "LVL_DUMP" or r.riskCode == "LEVELING_DUMP" then
            local ldDesc = BS and BS.GetRisk("LVL_DUMP") or nil
            gt:AddLine((ldDesc and ldDesc.tip) or "Risk [LVL DUMP]: Skill-up byproduct chronically dumped below mat cost.", 1.00, 0.81, 0.85, true)
        elseif r.reagentWick == true or r.riskCode == "MAT_WICK" then
            local mwDesc = BS and BS.GetRisk("MAT_WICK") or nil
            gt:AddLine((mwDesc and mwDesc.tip) or "Wick [MAT WICK]: Key crafting reagent is spiked above its 7D body -- wait before crafting.", 1.00, 0.88, 0.45, true)
        end
        gt:AddLine("Skipped because net profit per unit is negative and Skip Loss is ON.", 1.00, 0.68, 0.72)
        gt:AddLine("Click LOSS SKIP to allow crafting this item at a loss (per-item override).", 0.92, 0.88, 0.84)
    elseif st == "BELOW_MIN" then
        local rawGap = floor(H.safeNum(r.rawShortfall, 0) or 0)
        local effMin = floor(H.safeNum(r.effMin, 1) or 1)
        gt:AddLine(format("Missing %d units, below your Min Trigger of %d units.", rawGap, effMin), 1.00, 0.84, 0.46)
        gt:AddLine("Click +Force (LOW GAP) to bypass the trigger once and restock now.", 0.88, 0.90, 0.94)
    elseif st == "NO_PRICE" then
        gt:AddLine("Missing AH sell price or reagent price; auto-queueing is paused for safety.", 0.96, 0.82, 0.48)
        gt:AddLine("Run an AH scan or click to allow queuing without price check.", 0.82, 0.86, 0.92)
    else
        gt:AddLine("Stock meets or exceeds your target quantity.", 0.68, 0.92, 0.76)
    end
    H.finishTooltip(gt)
end

function H.resolveStockBookBadges(r)
    local BS = ns.BadgeSpec
    if not (BS and type(r) == "table") then return nil, nil end
    local moatDesc = nil
    local mt = r.moatTier
    if mt == nil then mt = r.craftMoatTier end
    if mt ~= nil then
        moatDesc = BS.GetMoat(mt, r.moatMask)
    end
    local riskDesc = nil
    if r.isLevelingDump == true or r.riskCode == "LVL_DUMP" or r.riskCode == "LEVELING_DUMP" then
        riskDesc = BS.GetRisk("LVL_DUMP")
    elseif r.belowMatVerified == true or r.riskCode == "BELOW_MAT" or r.riskCode == "BUY_MAT" then
        riskDesc = BS.GetAction("BUY_MAT")
    elseif r.reagentWick == true or r.riskCode == "MAT_WICK" then
        riskDesc = BS.GetRisk("MAT_WICK")
    elseif r.reqRep ~= nil and r.repMet == false and r.isKnown == false then
        riskDesc = BS.GetRisk("REP_LOCK")
    end
    return moatDesc, riskDesc
end

function H.showRecipeTooltip(owner, r)
    local gt = H.beginTooltip(owner, "ANCHOR_RIGHT", H.safeNum(r.itemID, nil), tostring(r.name or "Recipe"))
    if not gt then return end
    local yld = max(1, floor(H.safeNum(r.recipeYield, 1) or 1))
    local knownFlag = (r.isKnown ~= false)
    local knownStr = knownFlag and "Known" or "Unlearned"
    gt:AddLine(format("Profession: %s  |  Yield: %dx  |  %s", r.profLabel or H.profShort(r.prof), yld, knownStr), 0.88, 0.92, 0.98)
    local moatDesc, riskDesc = H.resolveStockBookBadges(r)
    if moatDesc and moatDesc.tip and moatDesc.tip ~= "" then
        gt:AddLine(moatDesc.tip, 0.82, 0.88, 0.96, true)
    end
    if riskDesc and riskDesc.tip and riskDesc.tip ~= "" then
        local BS = ns.BadgeSpec
        local rp = BS and BS.GetPalette(riskDesc.tone, false) or nil
        if rp and rp.txt then
            gt:AddLine(riskDesc.tip, rp.txt[1], rp.txt[2], rp.txt[3], true)
        else
            gt:AddLine(riskDesc.tip, 1.00, 0.84, 0.46, true)
        end
    end
    if r.onCooldown == true then
        local rem = (type(r.cdRemainingLabel) == "string" and r.cdRemainingLabel ~= "") and (" (" .. r.cdRemainingLabel .. " remaining)") or ""
        gt:AddLine("On cooldown" .. rem .. ": paused until ready.", 1.00, 0.76, 0.36)
    elseif r.isLongCD then
        local lbl = (type(r.cdWindowLabel) == "string" and r.cdWindowLabel ~= "" and lower(r.cdWindowLabel) ~= "cd") and (" (" .. r.cdWindowLabel .. ")") or ""
        gt:AddLine("Cooldown recipe" .. lbl .. ": capped at 1 craft per queue sync.", 1.00, 0.80, 0.42)
    end
    if r.allowUnprofitable then
        gt:AddLine("Override active: Skip Loss bypassed for this item.", 1.00, 0.72, 0.46)
    end
    gt:AddLine("Left-click: Quick Look  |  Right-click: Actions  |  Shift-click: Link", 0.70, 0.76, 0.84)
    H.finishTooltip(gt)
end

---------------------------------------------------------------------------------------------------
-- 5. Builders: Control Bar, Main Table (20 Pooled Rows + Inline Target EditBox), Empty State, Modal
---------------------------------------------------------------------------------------------------
function B.controlBar(view)
    local card = H.makeCard(view, "glass_r10", "cardBg", "borderStrong")
    card:SetHeight(C.CONTROL_H)

    local addBtn = H.makeBtn(card, "+ Add Recipe", 106, 24, "secondary", function()
        view._openAddModal()
    end, 10.5, true, true, "semibold")
    addBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
    addBtn:HookScript("OnEnter", function(self)
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Add Craftable Recipe")
        if not gt then return end
        gt:AddLine("Open the craftables picker to add items to your AH Stock Book.", 0.90, 0.92, 0.96, true)
        gt:AddLine("The picker stays open so you can click multiple recipes rapidly.", 0.76, 0.82, 0.88, true)
        H.finishTooltip(gt)
    end)
    addBtn:HookScript("OnLeave", H.hideTooltip)
    card.addBtn = addBtn

    local filterBtn = H.makeBtn(card, "All", 88, 24, "secondary", function()
        H.hideTargetEdit(view)
        view._filterMode = (view._filterMode == "restock") and "all" or "restock"
        view._scrollOffset = 0
        H.filterAndSort(view)
        R.paintControlBar(view)
        R.paintRowsOnly(view)
    end, 10, true, true, "semibold")
    filterBtn:SetPoint("LEFT", addBtn, "RIGHT", 4, 0)
    filterBtn:HookScript("OnEnter", function(self)
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Stock Book Filter")
        if not gt then return end
        gt:AddLine("Toggle between All tracked recipes and Needs Restock (RESTOCK / QUEUED only).", 0.90, 0.92, 0.96, true)
        H.finishTooltip(gt)
    end)
    filterBtn:HookScript("OnLeave", H.hideTooltip)
    card.filterBtn = filterBtn

    local charFilterBtn = H.makeBtn(card, "All Characters", 104, 24, "secondary", function()
        H.hideTargetEdit(view)
        local nextScope = (H.getCharScope(view) == "this") and "all" or "this"
        H.setCharScope(view, nextScope)
        view._scrollOffset = 0
        H.filterAndSort(view)
        R.paintControlBar(view)
        R.paintRowsOnly(view)
    end, 10, true, true, "semibold")
    charFilterBtn:SetPoint("LEFT", filterBtn, "RIGHT", 4, 0)
    charFilterBtn:HookScript("OnEnter", function(self)
        local isThis = (H.getCharScope(view) == "this")
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Character Scope Filter")
        if not gt then return end
        if isThis then
            gt:AddLine("Showing only Stock Book recipes matching this character's live professions.", 0.90, 0.92, 0.96, true)
            gt:AddLine("Restock All only queues this character's recipes while active.", 0.76, 0.88, 1.00, true)
            gt:AddLine("Click to switch back to All Characters.", 0.72, 0.78, 0.86)
        else
            gt:AddLine("Showing tracked Stock Book recipes across all characters on this economy.", 0.90, 0.92, 0.96, true)
            gt:AddLine("Click to filter to This Character's professions (also scopes Restock All).", 0.76, 0.88, 1.00, true)
        end
        H.finishTooltip(gt)
    end)
    charFilterBtn:HookScript("OnLeave", H.hideTooltip)
    card.charFilterBtn = charFilterBtn

    local upkeepBtn = H.makeBtn(card, "Upkeep: 8h", 94, 24, "secondary", function(self)
        local M = H.getModel()
        if not M then return end
        local st = M.GetStore(view._econ)
        local cur = (st and st.settings and st.settings.upkeepHours) or 8
        H.triggerDropdown(self, C.UPKEEP_OPTS, cur, function(choice)
            M.SetSettings({ upkeepHours = choice }, view._econ)
            SB.Refresh(view._ctx)
            H.setFeedback(view, format("Upkeep window set to %dh.", choice), "info", false)
        end, 176)
    end, 10, true, true, "regular", false)
    upkeepBtn:SetPoint("LEFT", charFilterBtn, "RIGHT", 4, 0)
    upkeepBtn:HookScript("OnEnter", function(self)
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Upkeep Window (Suggested Targets)")
        if not gt then return end
        gt:AddLine("How many hours of AH sales Suggested targets should cover (4h / 8h / 12h / 24h).", 0.90, 0.92, 0.96, true)
        H.finishTooltip(gt)
    end)
    upkeepBtn:HookScript("OnLeave", H.hideTooltip)
    card.upkeepBtn = upkeepBtn

    local triggerBtn = H.makeBtn(card, "Trigger: 25%+", 106, 24, "secondary", function(self)
        local M = H.getModel()
        if not M then return end
        local st = M.GetStore(view._econ)
        local cur = (st and st.settings and st.settings.minRestockPct) or 25
        H.triggerDropdown(self, C.TRIGGER_OPTS, cur, function(choice)
            M.SetSettings({ minRestockPct = choice }, view._econ)
            SB.Refresh(view._ctx)
            H.setFeedback(view, choice == 0 and "Min Trigger set to Any shortfall." or format("Min Trigger set to %d%%+ missing.", choice), "info", false)
        end, 194)
    end, 10, true, true, "regular", false)
    triggerBtn:SetPoint("LEFT", upkeepBtn, "RIGHT", 4, 0)
    triggerBtn:HookScript("OnEnter", function(self)
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Minimum Restock Trigger")
        if not gt then return end
        gt:AddLine("Avoids crafting tiny 1-unit restocks until shortfall reaches this % of Target.", 0.90, 0.92, 0.96, true)
        gt:AddLine("Empty stock (0 on hand) always triggers restock.", 0.76, 0.84, 0.90, true)
        H.finishTooltip(gt)
    end)
    triggerBtn:HookScript("OnLeave", H.hideTooltip)
    card.triggerBtn = triggerBtn

    local batchBtn = H.makeBtn(card, "Batch: 1x", 84, 24, "secondary", function(self)
        local M = H.getModel()
        if not M then return end
        local st = M.GetStore(view._econ)
        local cur = (st and st.settings and st.settings.defaultBatch) or 1
        H.triggerDropdown(self, C.BATCH_OPTS, cur, function(choice)
            M.SetSettings({ defaultBatch = choice }, view._econ)
            SB.Refresh(view._ctx)
            H.setFeedback(view, format("Default craft batch step set to %dx.", choice), "info", false)
        end, 176)
    end, 10, true, true, "regular", false)
    batchBtn:SetPoint("LEFT", triggerBtn, "RIGHT", 4, 0)
    batchBtn:HookScript("OnEnter", function(self)
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Craft Batch Multiple")
        if not gt then return end
        gt:AddLine("Rounds To Make quantities up to neat multiples (1x / 5x / 10x), aligned to recipe yield.", 0.90, 0.92, 0.96, true)
        H.finishTooltip(gt)
    end)
    batchBtn:HookScript("OnLeave", H.hideTooltip)
    card.batchBtn = batchBtn

    local skipLossBtn = H.makeBtn(card, "Skip Loss: ON", 98, 24, "secondary", function()
        local M = H.getModel()
        if not M then return end
        local st = M.GetStore(view._econ)
        local cur = (st and st.settings and st.settings.skipUnprofitable ~= false)
        local nextVal = not cur
        M.SetSettings({ skipUnprofitable = nextVal }, view._econ)
        SB.Refresh(view._ctx)
        H.setFeedback(view, nextVal and "Skip Loss ON: unprofitable crafts are protected." or "Skip Loss OFF: unprofitable crafts can queue.", "info", false)
    end, 10, true, true, "semibold")
    skipLossBtn:SetPoint("LEFT", batchBtn, "RIGHT", 4, 0)
    skipLossBtn:HookScript("OnEnter", function(self)
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Skip Unprofitable Crafts")
        if not gt then return end
        gt:AddLine("When ON, recipes with negative net profit (after 5% AH cut and 8h deposit) are marked LOSS SKIP.", 0.90, 0.92, 0.96, true)
        gt:AddLine("You can still override any individual row by clicking its LOSS SKIP pill.", 0.76, 0.84, 0.90, true)
        H.finishTooltip(gt)
    end)
    skipLossBtn:HookScript("OnLeave", H.hideTooltip)
    card.skipLossBtn = skipLossBtn

    local restockAllBtn = H.makeBtn(card, "Restock All (0)", 126, 24, "primary", function()
        local M = H.getModel()
        if not M then return end
        local res = M.QueueRestocks(view._econ, {
            charScope = H.getCharScope(view),
            profMap = view._ctx and view._ctx.profMap or nil,
            liveProfMap = view._ctx and view._ctx.liveProfMap or nil,
            onQueueChanged = function() H.notifyQueueChanged(view) end,
        })
        SB.Refresh(view._ctx)
        local msg, tone, showCart = H.formatQueueFeedback(res)
        H.setFeedback(view, msg, tone, showCart)
    end, 10.5, true, true, "semibold")
    restockAllBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
    restockAllBtn:HookScript("OnEnter", function(self)
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Restock All Eligible Recipes")
        if not gt then return end
        gt:AddLine("Queues every RESTOCK item into your Craft Order Queue and syncs your Shopping List.", 0.90, 0.92, 0.96, true)
        gt:AddLine("Respects Skip Loss, Min Trigger, NO PRICE safety, and daily cooldown limits.", 0.76, 0.84, 0.90, true)
        H.finishTooltip(gt)
    end)
    restockAllBtn:HookScript("OnLeave", H.hideTooltip)
    card.restockAllBtn = restockAllBtn

    local useAllSugBtn = H.makeBtn(card, "Use All Sug", 90, 24, "secondary", function()
        local M = H.getModel()
        if not M then return end
        local changed = M.ApplyAllSuggestedTargets(view._econ, { snapshot = view._snapshot })
        SB.Refresh(view._ctx)
        local cnt = floor(H.safeNum(changed, 0) or 0)
        H.setFeedback(view, format("Applied suggested targets to %d %s.", cnt, cnt == 1 and "recipe" or "recipes"), "info", false)
    end, 10, true, true, "regular")
    useAllSugBtn:SetPoint("RIGHT", restockAllBtn, "LEFT", -6, 0)
    useAllSugBtn:HookScript("OnEnter", function(self)
        local gt = H.beginTooltip(self, "ANCHOR_BOTTOM", nil, "Apply All Suggested Targets")
        if not gt then return end
        gt:AddLine("Sets every Stock Book item's Target equal to its current Suggested target.", 0.90, 0.92, 0.96, true)
        H.finishTooltip(gt)
    end)
    useAllSugBtn:HookScript("OnLeave", H.hideTooltip)
    card.useAllSugBtn = useAllSugBtn

    local T = ns.Theme
    local quickRefreshBtn
    if T and type(T.CreatePlateButton) == "function" then
        quickRefreshBtn = T.CreatePlateButton(card, "", 24, 24, {
            variant = "secondary",
            pill = true,
            border = true,
            icon = (T.ASSETS and T.ASSETS.icon_refresh) or "refresh",
            iconSize = 13,
        })
    else
        quickRefreshBtn = _G.CreateFrame("Button", nil, card)
        quickRefreshBtn:SetSize(24, 24)
        local ic = quickRefreshBtn:CreateTexture(nil, "ARTWORK", nil, 1)
        ic:SetSize(13, 13)
        ic:SetPoint("CENTER", quickRefreshBtn, "CENTER", 0, 0)
        if T and T.ASSETS and T.ASSETS.icon_refresh then
            ic:SetTexture(T.ASSETS.icon_refresh)
        end
        quickRefreshBtn._mmIcon = ic
    end
    quickRefreshBtn:SetSize(24, 24)
    quickRefreshBtn:SetPoint("RIGHT", useAllSugBtn, "LEFT", -5, 0)
    quickRefreshBtn:SetScript("OnClick", function(self)
        H.onQuickRefreshClick(self, view)
    end)
    local qrHook = quickRefreshBtn.HookScript or quickRefreshBtn.SetScript
    if type(qrHook) == "function" then
        qrHook(quickRefreshBtn, "OnEnter", function(self)
            H.showQuickRefreshTooltip(self, view)
        end)
        qrHook(quickRefreshBtn, "OnLeave", H.hideTooltip)
        qrHook(quickRefreshBtn, "OnHide", H.hideTooltip)
    end
    card.quickRefreshBtn = quickRefreshBtn
    view.quickRefreshBtn = quickRefreshBtn

    -- Row 2: Summary metrics left + Compact feedback banner right
    local feedbackFrame = _G.CreateFrame("Frame", nil, card)
    feedbackFrame:SetHeight(20)
    feedbackFrame:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 8)
    feedbackFrame:Hide()
    feedbackFrame._pill = H.makeRoundedPill(feedbackFrame, 5, false)

    local openCartBtn = H.makeBtn(feedbackFrame, "Open Cart", 68, 18, "ghost", function()
        H.openShoppingList(view)
    end, 9.5, true, true, "semibold")
    openCartBtn:SetPoint("RIGHT", feedbackFrame, "RIGHT", -3, 0)
    openCartBtn:Hide()
    feedbackFrame.openCartBtn = openCartBtn

    local feedbackFs = H.makeFS(feedbackFrame, 10, "semibold", "RIGHT")
    feedbackFs:SetPoint("LEFT", feedbackFrame, "LEFT", 8, 0)
    feedbackFs:SetPoint("RIGHT", feedbackFrame, "RIGHT", -8, 0)
    feedbackFrame.fs = feedbackFs
    card.feedbackFrame = feedbackFrame
    card.feedbackFs = feedbackFs
    card.openCartBtn = openCartBtn

    local summaryFs = H.makeFS(card, 10.5, "regular", "LEFT")
    summaryFs:SetHeight(16)
    summaryFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 10)
    summaryFs:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 10)
    card.summaryFs = summaryFs

    view.controlCard = card
    return card
end

function B.openRowMenu(view, anchor, r)
    local T = ns.Theme
    local M = H.getModel()
    if not (T and type(T.OpenDropDown) == "function" and M and r) then return end
    local opts = view._rowMenuOpts
    local allowOn = (r.allowUnprofitable == true)
    local forceOn = (r.forceOnce == true)
    opts[3].label = allowOn and "Allow Loss Override (ON)" or "Allow Loss Override (OFF)"
    opts[3].checked = allowOn
    opts[4].checked = forceOn
    T.OpenDropDown(anchor, opts, nil, function(choice)
        if choice == "queue" then
            local res = M.QueueRestocks(view._econ, {
                itemID = r.itemID,
                onQueueChanged = function() H.notifyQueueChanged(view) end,
            })
            SB.Refresh(view._ctx)
            local msg, tone, showCart = H.formatQueueFeedback(res, r.name)
            H.setFeedback(view, msg, tone, showCart)
        elseif choice == "use_sug" then
            M.ApplySuggestedTarget(r.itemID, view._econ, { snapshot = view._snapshot })
            SB.Refresh(view._ctx)
            H.setFeedback(view, format("Set %s target to %d.", tostring(r.name or "item"), floor(H.safeNum(r.suggestedTarget, 0) or 0)), "info", false)
        elseif choice == "toggle_loss" then
            local nextAllow = not (r.allowUnprofitable == true)
            M.SetItemConfig(r.itemID, { allowUnprofitable = nextAllow }, view._econ)
            SB.Refresh(view._ctx)
            H.setFeedback(view, nextAllow and ("Allowed loss crafting for " .. tostring(r.name or "item") .. ".") or ("Restored Skip Loss protection for " .. tostring(r.name or "item") .. "."), "info", false)
        elseif choice == "force" then
            local nextForce = not (r.forceOnce == true)
            M.SetItemConfig(r.itemID, { forceOnce = nextForce }, view._econ)
            SB.Refresh(view._ctx)
            H.setFeedback(view, nextForce and ("Forced restock enabled once for " .. tostring(r.name or "item") .. ".") or ("Cleared forced restock for " .. tostring(r.name or "item") .. "."), "info", false)
        elseif choice == "ql" then
            H.openRowQuickLook(view, anchor, r)
        elseif choice == "remove" then
            M.RemoveItem(r.itemID, view._econ)
            SB.Refresh(view._ctx)
            H.setFeedback(view, "Removed " .. tostring(r.name or "item") .. " from Stock Book.", "info", false)
        end
    end, 236)
end

function B.tableCard(view)
    local card = H.makeCard(view, "glass_r10", "cardBg", "border")
    if card.SetClipsChildren then card:SetClipsChildren(true) end

    local header = _G.CreateFrame("Frame", nil, card)
    header:SetHeight(C.THEAD_H)
    header:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -4)
    header:SetPoint("TOPRIGHT", card, "TOPRIGHT", -(C.SCROLL_W + 8), -4)
    local headerBg = card:CreateTexture(nil, "BACKGROUND", nil, 2)
    headerBg:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -4)
    headerBg:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -4)
    headerBg:SetHeight(C.THEAD_H)
    headerBg:Hide()
    header.bg = headerBg
    local headerSep = card:CreateTexture(nil, "BORDER", nil, 2)
    headerSep:SetHeight(1)
    headerSep:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -(C.THEAD_H + 4))
    headerSep:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -(C.THEAD_H + 4))
    card.header = header
    card.headerBg = headerBg
    card.headerSep = headerSep

    card.headers = {}
    for idx = 1, #C.COLUMNS do
        local col = C.COLUMNS[idx]
        local hb = _G.CreateFrame("Button", nil, header)
        hb:SetHeight(C.THEAD_H)
        if hb.RegisterForClicks then hb:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local fs = H.makeFS(hb, 10, "semibold", col.align or "LEFT")
        if col.key == "status" then
            fs:SetPoint("LEFT", hb, "LEFT", 2, 0)
            fs:SetPoint("RIGHT", hb, "RIGHT", -(C.REMOVE_W + C.STATUS_GAP + 2), 0)
        else
            fs:SetPoint("LEFT", hb, "LEFT", 4, 0)
            fs:SetPoint("RIGHT", hb, "RIGHT", -4, 0)
        end
        fs:SetText(col.label)
        hb.fs = fs
        hb._colKey = col.key
        hb._colIdx = idx

        local hl = hb:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(hb)
        hl:SetColorTexture(1, 1, 1, 0.05)
        hb.hl = hl

        hb:SetScript("OnClick", function(self, btnName)
            H.hideTargetEdit(view)
            if btnName == "RightButton" then
                view._sortCol = "default"
                view._sortAsc = false
            elseif view._sortCol == self._colKey then
                view._sortAsc = not (view._sortAsc == true)
            else
                view._sortCol = self._colKey
                view._sortAsc = (C.COLUMNS[self._colIdx].defaultAsc == true)
            end
            view._scrollOffset = 0
            H.filterAndSort(view)
            R.paintHeaders(view)
            R.paintRowsOnly(view)
        end)
        hb:SetScript("OnEnter", function(self)
            local cDef = C.COLUMNS[self._colIdx]
            local gt = H.beginTooltip(self, "ANCHOR_TOP", nil, cDef.label)
            if not gt then return end
            gt:AddLine(cDef.tip, 0.90, 0.92, 0.96, true)
            gt:AddLine("Left-click to sort. Right-click any header to restore default priority order.", 0.72, 0.78, 0.84, true)
            H.finishTooltip(gt)
        end)
        hb:SetScript("OnLeave", H.hideTooltip)
        hb:SetScript("OnHide", H.hideTooltip)
        card.headers[idx] = hb
    end

    local listFrame = _G.CreateFrame("Frame", nil, card)
    listFrame:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -(C.THEAD_H + 6))
    listFrame:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -(C.SCROLL_W + 8), 6)
    if listFrame.SetClipsChildren then listFrame:SetClipsChildren(true) end
    card.listFrame = listFrame

    local scrollbar = H.createSliderScrollbar(card, C.THEAD_H + 6, 6, -3, function(nextOff)
        if nextOff ~= (view._scrollOffset or 0) then
            view._scrollOffset = nextOff
            H.hideTargetEdit(view)
            R.paintRowsOnly(view)
        end
    end)
    scrollbar:BindWheel(listFrame)
    card.scrollbar = scrollbar

    -- Single pooled inline Target EditBox (repositioned over clicked row's target button)
    local targetEdit = _G.CreateFrame("EditBox", "MerchantMasterStockBookTargetEdit", listFrame, "InputBoxTemplate")
    targetEdit:SetSize(44, 22)
    targetEdit:SetFrameLevel(20)
    if targetEdit.SetAutoFocus then targetEdit:SetAutoFocus(false) end
    if targetEdit.SetNumeric then targetEdit:SetNumeric(true) end
    if targetEdit.SetMaxLetters then targetEdit:SetMaxLetters(4) end
    if targetEdit.SetJustifyH then targetEdit:SetJustifyH("CENTER") end
    if ns.Theme and type(ns.Theme.StyleEditBox) == "function" then
        ns.Theme.StyleEditBox(targetEdit, { pill = false, border = true, fontSize = 11, leftInset = 3, rightInset = 3 })
    end
    local function commitTargetEdit(self, skipRefresh)
        local itemID = self._itemID
        self._itemID = nil
        local ok, txt = pcall(self.GetText, self)
        if self.ClearFocus then self:ClearFocus() end
        self:Hide()
        if not (itemID and ok and not H.isSecret(txt)) then return false end
        local raw = H.safeNum(txt, nil)
        if raw ~= nil and raw >= 0 then
            local val = H.clamp(floor(raw + 0.5), 0, 9999)
            local M = H.getModel()
            if M then
                M.SetTargetQty(itemID, val, view._econ)
                if not skipRefresh then
                    SB.Refresh(view._ctx)
                end
                return true
            end
        end
        return false
    end
    targetEdit:SetScript("OnEnterPressed", commitTargetEdit)
    targetEdit:SetScript("OnEscapePressed", function(self)
        self._itemID = nil
        self:Hide()
        if self.ClearFocus then self:ClearFocus() end
    end)
    targetEdit:SetScript("OnEditFocusLost", function(self)
        if self._itemID ~= nil and H.shown(self) then
            commitTargetEdit(self)
        end
    end)
    targetEdit:Hide()
    card.targetEdit = targetEdit

    -- Pre-allocate ALL 20 pooled table rows upfront (zero runtime frame/region allocations!)
    card.rows = {}
    for i = 1, C.POOL_ROWS do
        local row = _G.CreateFrame("Button", nil, listFrame)
        row:SetHeight(C.ROW_H)
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        row._poolIndex = i
        row._qlData = {}

        local bg = row:CreateTexture(nil, "BACKGROUND", nil, 0)
        bg:SetAllPoints(row)
        row.bg = bg

        local hoverBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        hoverBg:SetAllPoints(row)
        hoverBg:Hide()
        row.hoverBg = hoverBg

        local sep = row:CreateTexture(nil, "BORDER", nil, 1)
        sep:SetHeight(1)
        sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 2, 0)
        sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 0)
        row.sep = sep

        -- Col 1: RECIPE (icon + name + prof/yield subline)
        local icon = row:CreateTexture(nil, "ARTWORK", nil, 1)
        icon:SetSize(22, 22)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.icon = icon

        local nameFs = H.makeFS(row, 11.5, "semibold", "LEFT")
        nameFs:SetHeight(14)
        row.nameFs = nameFs

        local metaFs = H.makeFS(row, 9.5, "regular", "LEFT")
        metaFs:SetHeight(12)
        row.metaFs = metaFs

        -- Col 2: ON AH (interactive hover + click forwarding to row)
        local onAHHit = _G.CreateFrame("Button", nil, row)
        onAHHit:SetHeight(C.ROW_H)
        if onAHHit.EnableMouse then onAHHit:EnableMouse(true) end
        if onAHHit.RegisterForClicks then onAHHit:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local onAHFs = H.makeFS(onAHHit, 11, "semibold", "RIGHT")
        onAHFs:SetPoint("LEFT", onAHHit, "LEFT", 2, 0)
        onAHFs:SetPoint("RIGHT", onAHHit, "RIGHT", -4, 0)
        onAHHit:SetScript("OnClick", function(self, btnName)
            H.handleRowClick(view, self:GetParent(), btnName)
        end)
        onAHHit:SetScript("OnEnter", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showStockTooltip(self, pr._row) end
        end)
        onAHHit:SetScript("OnLeave", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        onAHHit:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(onAHHit)
        row.onAHHit = onAHHit
        row.onAHFs = onAHFs

        -- Col 3: STORAGE (interactive hover + click forwarding to row)
        local storageHit = _G.CreateFrame("Button", nil, row)
        storageHit:SetHeight(C.ROW_H)
        if storageHit.EnableMouse then storageHit:EnableMouse(true) end
        if storageHit.RegisterForClicks then storageHit:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local storageFs = H.makeFS(storageHit, 11, "regular", "RIGHT")
        storageFs:SetPoint("LEFT", storageHit, "LEFT", 2, 0)
        storageFs:SetPoint("RIGHT", storageHit, "RIGHT", -4, 0)
        storageHit:SetScript("OnClick", function(self, btnName)
            H.handleRowClick(view, self:GetParent(), btnName)
        end)
        storageHit:SetScript("OnEnter", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showStockTooltip(self, pr._row) end
        end)
        storageHit:SetScript("OnLeave", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        storageHit:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(storageHit)
        row.storageHit = storageHit
        row.storageFs = storageFs

        -- Col 4: TARGET (- [N] +, click [N] for inline EditBox)
        local targetBox = _G.CreateFrame("Frame", nil, row)
        targetBox:SetHeight(24)
        local decBtn = _G.CreateFrame("Button", nil, targetBox)
        decBtn:SetSize(18, 20)
        decBtn._pill = H.makeRoundedPill(decBtn, 4, false)
        decBtn.hl = decBtn:CreateTexture(nil, "HIGHLIGHT")
        decBtn.hl:SetAllPoints(decBtn)
        decBtn.hl:SetColorTexture(1, 1, 1, 0.12)
        decBtn.fs = H.makeFS(decBtn, 12, "bold", "CENTER")
        decBtn.fs:SetAllPoints(decBtn)
        decBtn.fs:SetText("-")
        decBtn:SetScript("OnClick", function(self)
            local r = self:GetParent():GetParent()._row
            local M = H.getModel()
            if not (r and M) then return end
            local yld = max(1, floor(H.safeNum(r.recipeYield, 1) or 1))
            local step = H.isShiftDown() and (yld * 5) or yld
            local nextVal = max(0, floor(H.safeNum(r.targetQty, 0) or 0) - step)
            M.SetTargetQty(r.itemID, nextVal, view._econ)
            SB.Refresh(view._ctx)
        end)
        decBtn:SetScript("OnEnter", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showTargetMakeTooltip(self, pr._row, view._snapshot and view._snapshot.settings) end
        end)
        decBtn:SetScript("OnLeave", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        decBtn:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(decBtn)

        local valBtn = _G.CreateFrame("Button", nil, targetBox)
        valBtn:SetSize(40, 20)
        valBtn._pill = H.makeRoundedPill(valBtn, 4, true)
        valBtn.hl = valBtn:CreateTexture(nil, "HIGHLIGHT")
        valBtn.hl:SetAllPoints(valBtn)
        valBtn.hl:SetColorTexture(1, 1, 1, 0.10)
        valBtn.fs = H.makeFS(valBtn, 11, "semibold", "CENTER")
        valBtn.fs:SetAllPoints(valBtn)
        valBtn:SetScript("OnClick", function(self)
            local r = self:GetParent():GetParent()._row
            if not r then return end
            local clickedItemID = r.itemID
            local eb = card.targetEdit
            if eb._itemID ~= nil and eb._itemID ~= clickedItemID and H.shown(eb) then
                commitTargetEdit(eb, false)
                r = nil
                if card.rows then
                    for ri = 1, C.POOL_ROWS do
                        local prow = card.rows[ri]
                        if prow and prow._row and prow._row.itemID == clickedItemID and H.shown(prow) then
                            r = prow._row
                            self = prow.valBtn
                            break
                        end
                    end
                end
                if not r then return end
            end
            eb._itemID = r.itemID
            if eb.SetFrameLevel then
                local baseLvl = (self.GetFrameLevel and H.safeNum(self:GetFrameLevel(), 20)) or 20
                eb:SetFrameLevel(baseLvl + 10)
            end
            eb:ClearAllPoints()
            eb:SetPoint("CENTER", self, "CENTER", 0, 0)
            eb:SetSize(max(40, (self.GetWidth and self:GetWidth()) or 40), 22)
            eb:SetText(tostring(floor(H.safeNum(r.targetQty, 0) or 0)))
            eb:Show()
            if eb.SetFocus then eb:SetFocus() end
            if eb.HighlightText then eb:HighlightText() end
        end)
        valBtn:SetScript("OnEnter", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showTargetMakeTooltip(self, pr._row, view._snapshot and view._snapshot.settings) end
        end)
        valBtn:SetScript("OnLeave", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        valBtn:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(valBtn)

        local incBtn = _G.CreateFrame("Button", nil, targetBox)
        incBtn:SetSize(18, 20)
        incBtn._pill = H.makeRoundedPill(incBtn, 4, false)
        incBtn.hl = incBtn:CreateTexture(nil, "HIGHLIGHT")
        incBtn.hl:SetAllPoints(incBtn)
        incBtn.hl:SetColorTexture(1, 1, 1, 0.12)
        incBtn.fs = H.makeFS(incBtn, 12, "bold", "CENTER")
        incBtn.fs:SetAllPoints(incBtn)
        incBtn.fs:SetText("+")
        incBtn:SetScript("OnClick", function(self)
            local r = self:GetParent():GetParent()._row
            local M = H.getModel()
            if not (r and M) then return end
            local yld = max(1, floor(H.safeNum(r.recipeYield, 1) or 1))
            local step = H.isShiftDown() and (yld * 5) or yld
            local nextVal = min(9999, floor(H.safeNum(r.targetQty, 0) or 0) + step)
            M.SetTargetQty(r.itemID, nextVal, view._econ)
            SB.Refresh(view._ctx)
        end)
        incBtn:SetScript("OnEnter", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showTargetMakeTooltip(self, pr._row, view._snapshot and view._snapshot.settings) end
        end)
        incBtn:SetScript("OnLeave", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        incBtn:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(incBtn)

        decBtn:SetPoint("LEFT", targetBox, "LEFT", 2, 0)
        incBtn:SetPoint("RIGHT", targetBox, "RIGHT", -2, 0)
        valBtn:SetPoint("LEFT", decBtn, "RIGHT", 2, 0)
        valBtn:SetPoint("RIGHT", incBtn, "LEFT", -2, 0)
        row.targetBox = targetBox
        row.decBtn = decBtn
        row.valBtn = valBtn
        row.incBtn = incBtn

        -- Col 5: SUGGESTED (Sug: N + 1-click Use button + click forwarding to row)
        local sugBox = _G.CreateFrame("Button", nil, row)
        sugBox:SetHeight(C.ROW_H)
        if sugBox.EnableMouse then sugBox:EnableMouse(true) end
        if sugBox.RegisterForClicks then sugBox:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local useSugBtn = _G.CreateFrame("Button", nil, sugBox)
        useSugBtn:SetSize(32, 18)
        useSugBtn:SetPoint("RIGHT", sugBox, "RIGHT", -2, 0)
        useSugBtn._pill = H.makeRoundedPill(useSugBtn, 4, true)
        useSugBtn.hl = useSugBtn:CreateTexture(nil, "HIGHLIGHT")
        useSugBtn.hl:SetAllPoints(useSugBtn)
        useSugBtn.hl:SetColorTexture(1, 1, 1, 0.12)
        useSugBtn.fs = H.makeFS(useSugBtn, 9.5, "semibold", "CENTER")
        useSugBtn.fs:SetAllPoints(useSugBtn)
        useSugBtn.fs:SetText("Use")
        useSugBtn:SetScript("OnClick", function(self)
            local r = self:GetParent():GetParent()._row
            local M = H.getModel()
            if not (r and M) then return end
            M.ApplySuggestedTarget(r.itemID, view._econ, { snapshot = view._snapshot })
            SB.Refresh(view._ctx)
            H.setFeedback(view, format("Applied suggested target (%d) for %s.", floor(H.safeNum(r.suggestedTarget, 0) or 0), tostring(r.name or "item")), "info", false)
        end)
        useSugBtn:SetScript("OnEnter", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showSuggestedTooltip(self, pr._row, view._snapshot and view._snapshot.settings) end
        end)
        useSugBtn:SetScript("OnLeave", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        useSugBtn:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(useSugBtn)

        local sugFs = H.makeFS(sugBox, 10.5, "regular", "RIGHT")
        sugFs:SetPoint("LEFT", sugBox, "LEFT", 2, 0)
        sugFs:SetPoint("RIGHT", useSugBtn, "LEFT", -4, 0)
        sugBox:SetScript("OnClick", function(self, btnName)
            H.handleRowClick(view, self:GetParent(), btnName)
        end)
        sugBox:SetScript("OnEnter", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showSuggestedTooltip(self, pr._row, view._snapshot and view._snapshot.settings) end
        end)
        sugBox:SetScript("OnLeave", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        sugBox:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(sugBox)
        row.sugBox = sugBox
        row.sugFs = sugFs
        row.useSugBtn = useSugBtn

        -- Col 6: TO MAKE (Nu or Nu (Cx) + click forwarding to row)
        local makeHit = _G.CreateFrame("Button", nil, row)
        makeHit:SetHeight(C.ROW_H)
        if makeHit.EnableMouse then makeHit:EnableMouse(true) end
        if makeHit.RegisterForClicks then makeHit:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local makeFs = H.makeFS(makeHit, 11, "semibold", "RIGHT")
        makeFs:SetPoint("LEFT", makeHit, "LEFT", 2, 0)
        makeFs:SetPoint("RIGHT", makeHit, "RIGHT", -4, 0)
        makeHit:SetScript("OnClick", function(self, btnName)
            H.handleRowClick(view, self:GetParent(), btnName)
        end)
        makeHit:SetScript("OnEnter", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showTargetMakeTooltip(self, pr._row, view._snapshot and view._snapshot.settings) end
        end)
        makeHit:SetScript("OnLeave", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        makeHit:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(makeHit)
        row.makeHit = makeHit
        row.makeFs = makeFs

        -- Col 7: PROFIT / U (+ click forwarding to row)
        local profitHit = _G.CreateFrame("Button", nil, row)
        profitHit:SetHeight(C.ROW_H)
        if profitHit.EnableMouse then profitHit:EnableMouse(true) end
        if profitHit.RegisterForClicks then profitHit:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local profitFs = H.makeFS(profitHit, 10.5, "semibold", "RIGHT")
        profitFs:SetPoint("LEFT", profitHit, "LEFT", 2, 0)
        profitFs:SetPoint("RIGHT", profitHit, "RIGHT", -4, 0)
        profitHit:SetScript("OnClick", function(self, btnName)
            H.handleRowClick(view, self:GetParent(), btnName)
        end)
        profitHit:SetScript("OnEnter", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            if pr and pr._row then H.showProfitTooltip(self, pr._row) end
        end)
        profitHit:SetScript("OnLeave", function(self)
            local pr = self:GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        profitHit:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(profitHit)
        row.profitHit = profitHit
        row.profitFs = profitFs

        -- Col 8: STATUS pill + cleanly spaced separate x remove button
        local statusBox = _G.CreateFrame("Frame", nil, row)
        statusBox:SetHeight(C.ROW_H)

        local removeBtn = _G.CreateFrame("Button", nil, statusBox)
        removeBtn:SetSize(C.REMOVE_W, 20)
        removeBtn:SetPoint("RIGHT", statusBox, "RIGHT", -2, 0)
        removeBtn.bg = removeBtn:CreateTexture(nil, "BACKGROUND", nil, 1)
        removeBtn.bg:SetAllPoints(removeBtn)
        removeBtn.bg:SetColorTexture(0, 0, 0, 0)
        removeBtn.hl = removeBtn:CreateTexture(nil, "HIGHLIGHT")
        removeBtn.hl:SetAllPoints(removeBtn)
        removeBtn.fs = H.makeFS(removeBtn, 10.5, "bold", "CENTER")
        removeBtn.fs:SetAllPoints(removeBtn)
        removeBtn.fs:SetText("x")
        removeBtn:SetScript("OnClick", function(self)
            local r = self:GetParent():GetParent()._row
            local M = H.getModel()
            if not (r and M) then return end
            local nm = tostring(r.name or ("Item #" .. tostring(r.itemID)))
            M.RemoveItem(r.itemID, view._econ)
            SB.Refresh(view._ctx)
            H.setFeedback(view, "Removed " .. nm .. " from Stock Book.", "info", false)
        end)
        removeBtn:SetScript("OnEnter", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            local r = pr and pr._row
            local gt = H.beginTooltip(self, "ANCHOR_RIGHT", nil, "Remove from Stock Book")
            if not gt then return end
            gt:AddLine("Removes " .. tostring(r and r.name or "this recipe") .. " from your AH Stock Book.", 0.90, 0.92, 0.96, true)
            H.finishTooltip(gt)
        end)
        removeBtn:SetScript("OnLeave", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            H.hideTooltip()
        end)
        removeBtn:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(removeBtn)

        local statusBtn = _G.CreateFrame("Button", nil, statusBox)
        statusBtn:SetHeight(20)
        if statusBtn.SetMotionScriptsWhileDisabled then statusBtn:SetMotionScriptsWhileDisabled(true) end
        statusBtn:SetPoint("LEFT", statusBox, "LEFT", 2, 0)
        statusBtn:SetPoint("RIGHT", removeBtn, "LEFT", -C.STATUS_GAP, 0)
        statusBtn._pill = H.makeRoundedPill(statusBtn, 5, true)
        statusBtn.hl = statusBtn:CreateTexture(nil, "HIGHLIGHT")
        statusBtn.hl:SetAllPoints(statusBtn)
        statusBtn.hl:SetColorTexture(1, 1, 1, 0.12)
        statusBtn.fs = H.makeFS(statusBtn, 9.5, "semibold", "CENTER")
        statusBtn.fs:SetPoint("LEFT", statusBtn, "LEFT", 4, 0)
        statusBtn.fs:SetPoint("RIGHT", statusBtn, "RIGHT", -4, 0)
        statusBtn:SetScript("OnClick", function(self)
            local r = self:GetParent():GetParent()._row
            local M = H.getModel()
            if not (r and M) then return end
            local eff = H.effectiveStatusKey(view, r)
            if eff == "QUEUED" then
                local q = H.getQueuedQty(view, r)
                if H.isShiftDown() then
                    local adjFn = (view._ctx and view._ctx.adjustRecipeShoppingQty)
                        or (view._hostCtx and view._hostCtx.adjustRecipeShoppingQty)
                        or (ns.app and ns.app.adjustRecipeShoppingQty)
                    local removed = false
                    if type(adjFn) == "function" and q > 0 then
                        local prevSup = view._suppressRepaintShoppingQty
                        view._suppressRepaintShoppingQty = true
                        local okA = pcall(adjFn, { spellID = r.spellID, outputItemID = r.itemID, econ = view._econ }, -q, { econ = view._econ })
                        view._suppressRepaintShoppingQty = prevSup
                        local db = _G.MerchantMasterDB
                        local queue = (type(db) == "table" and type(db.craftOrderQueue) == "table") and db.craftOrderQueue or nil
                        local hadExtra = false
                        if queue then
                            local matchFn = (M and type(M.QueueEntryMatches) == "function") and M.QueueEntryMatches or nil
                            for i = #queue, 1, -1 do
                                local entry = queue[i]
                                local isMatch = false
                                if matchFn then
                                    isMatch = matchFn(entry, r.spellID, r.itemID, view._econ)
                                elseif type(entry) == "table" and not H.isSecret(entry) then
                                    local qEcon = (not H.isSecret(entry.econ) and type(entry.econ) == "string" and entry.econ ~= "") and entry.econ or nil
                                    if not (view._econ and qEcon and qEcon ~= view._econ) then
                                        local eSpell = H.safeNum(entry.spellID, nil)
                                        local eOut = H.safeNum(entry.outputItemID or entry.itemID, nil)
                                        if r.spellID and eSpell then
                                            isMatch = (floor(eSpell + 0.5) == floor(r.spellID + 0.5))
                                        elseif r.itemID and eOut then
                                            isMatch = (floor(eOut + 0.5) == floor(r.itemID + 0.5))
                                        end
                                    end
                                end
                                if isMatch then
                                    table.remove(queue, i)
                                    hadExtra = true
                                end
                            end
                        end
                        H.syncQueueLookup(view)
                        local afterQ = H.getQueuedQty(view, r)
                        removed = (okA and afterQ < q) or hadExtra
                        if hadExtra then
                            H.notifyQueueChanged(view)
                        end
                        if removed then
                            if M and type(M.Invalidate) == "function" then
                                M.Invalidate(view._econ, "queue")
                            end
                            SB.Refresh(view._ctx, { skipPickerRepaint = true })
                            H.setFeedback(view, "Removed " .. tostring(r.name or "item") .. " from Shopping List.", "info", false)
                        end
                    end
                    if not removed then
                        H.setFeedback(view, "Unable to remove " .. tostring(r.name or "item") .. " from Shopping List.", "warn", false)
                    end
                else
                    H.openShoppingList(view)
                end
            elseif eff == "RESTOCK" then
                local res = M.QueueRestocks(view._econ, {
                    itemID = r.itemID,
                    force = (r.onCooldown == true and H.isShiftDown()) or nil,
                    onQueueChanged = function() H.notifyQueueChanged(view) end,
                })
                SB.Refresh(view._ctx)
                local msg, tone, showCart = H.formatQueueFeedback(res, r.name)
                H.setFeedback(view, msg, tone, showCart)
            elseif eff == "SKIP_LOSS" then
                M.SetItemConfig(r.itemID, { allowUnprofitable = true }, view._econ)
                SB.Refresh(view._ctx)
                H.setFeedback(view, "Allowed loss crafting for " .. tostring(r.name or "item") .. ". Click +Queue to add.", "warn", false)
            elseif eff == "BELOW_MIN" then
                local res = M.QueueRestocks(view._econ, {
                    itemID = r.itemID,
                    bypassMin = true,
                    onQueueChanged = function() H.notifyQueueChanged(view) end,
                })
                SB.Refresh(view._ctx)
                local msg, tone, showCart = H.formatQueueFeedback(res, r.name)
                H.setFeedback(view, msg, tone, showCart)
            elseif eff == "NO_PRICE" then
                M.SetItemConfig(r.itemID, { allowUnprofitable = true }, view._econ)
                SB.Refresh(view._ctx)
                H.setFeedback(view, "Allowed unpriced restock for " .. tostring(r.name or "item") .. ".", "warn", false)
            end
        end)
        statusBtn:SetScript("OnEnter", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Show() end
            local r = pr and pr._row
            if r then
                if H.effectiveStatusKey(view, r) == "BELOW_MIN" then
                    self.fs:SetText("+Force")
                end
                H.showStatusTooltip(self, view, r)
            end
        end)
        statusBtn:SetScript("OnLeave", function(self)
            local pr = self:GetParent():GetParent()
            if pr and pr.hoverBg then pr.hoverBg:Hide() end
            local r = pr and pr._row
            if r and H.effectiveStatusKey(view, r) == "BELOW_MIN" then
                self.fs:SetText("LOW GAP")
            end
            H.hideTooltip()
        end)
        statusBtn:SetScript("OnHide", H.hideTooltip)
        scrollbar:BindWheel(statusBtn)

        row.statusBox = statusBox
        row.statusBtn = statusBtn
        row.removeBtn = removeBtn

        row:SetScript("OnClick", function(self, btnName)
            H.handleRowClick(view, self, btnName)
        end)
        row:SetScript("OnEnter", function(self)
            if self.hoverBg then self.hoverBg:Show() end
            if self._row then H.showRecipeTooltip(self, self._row) end
        end)
        row:SetScript("OnLeave", function(self)
            if self.hoverBg then self.hoverBg:Hide() end
            H.hideTooltip()
        end)
        row:SetScript("OnHide", function(self)
            if self.hoverBg then self.hoverBg:Hide() end
            H.hideTooltip()
        end)
        scrollbar:BindWheel(row)
        row:Hide()
        card.rows[i] = row
    end

    -- Clean Empty State (0 items in book OR 0 search matches)
    local emptyState = _G.CreateFrame("Frame", nil, listFrame)
    emptyState:SetAllPoints(listFrame)
    emptyState:Hide()

    local emptyTitle = H.makeFS(emptyState, 14, "semibold", "CENTER")
    emptyTitle:SetSize(460, 20)
    emptyTitle:SetPoint("CENTER", emptyState, "CENTER", 0, 32)
    emptyTitle:SetText("No craftable items in your AH Stock Book yet.")
    emptyState.titleFs = emptyTitle

    local emptySub = H.makeFS(emptyState, 11, "regular", "CENTER")
    emptySub:SetSize(460, 30)
    emptySub:SetPoint("TOP", emptyTitle, "BOTTOM", 0, -6)
    if emptySub.SetWordWrap then emptySub:SetWordWrap(true) end
    if emptySub.SetMaxLines then emptySub:SetMaxLines(2) end
    emptySub:SetText("Add your core AH crafts to track live stock, calculate adaptive targets from 30d sales, and queue restocks in one click.")
    emptyState.subFs = emptySub

    local emptyAddBtn = H.makeBtn(emptyState, "+ Add Recipe", 124, 28, "primary", function()
        view._openAddModal()
    end, 11, true, true, "semibold")
    emptyAddBtn:SetPoint("TOP", emptySub, "BOTTOM", -118, -16)
    emptyState.addBtn = emptyAddBtn

    local emptySeedBtn = H.makeBtn(emptyState, "Quick Seed Top 5 Profitable Crafts", 224, 28, "secondary", function()
        local M = H.getModel()
        if not (M and type(M.SeedStarterRecipes) == "function") then return end
        local added = M.SeedStarterRecipes(view._econ, {
            count = 5,
            profMap = view._ctx and view._ctx.profMap or nil,
        })
        SB.Refresh(view._ctx)
        local nAdded = floor(H.safeNum(added, 0) or 0)
        if nAdded > 0 then
            H.setFeedback(view, format("Seeded %d profitable craftable %s.", nAdded, nAdded == 1 and "recipe" or "recipes"), "ok", false)
        else
            H.setFeedback(view, "No profitable craftable recipes found to seed yet. Try + Add Recipe.", "warn", false)
        end
    end, 10.5, true, true, "semibold")
    emptySeedBtn:SetPoint("LEFT", emptyAddBtn, "RIGHT", 10, 0)
    emptyState.seedBtn = emptySeedBtn

    local emptyClearBtn = H.makeBtn(emptyState, "Clear Search", 112, 26, "secondary", function()
        view._searchQuery = ""
        view._lastHostSearch = ""
        view._filterMode = "all"
        H.setCharScope(view, "all")
        local clearFn = (view._ctx and view._ctx.clearHostSearch) or (view._hostCtx and view._hostCtx.clearHostSearch)
        if type(clearFn) == "function" then pcall(clearFn) end
        H.filterAndSort(view)
        R.paintControlBar(view)
        R.paintRowsOnly(view)
    end, 10.5, true, true, "semibold")
    emptyClearBtn:SetPoint("TOP", emptySub, "BOTTOM", 0, -14)
    emptyClearBtn:Hide()
    emptyState.clearBtn = emptyClearBtn

    card.emptyState = emptyState
    view.tableCard = card
    return card
end

function B.addModal(view)
    local parent = view:GetParent() or view
    local modalParent = _G.UIParent or parent
    -- Outside-click catcher behind modal (both parented to UIParent so panel strata changes never demote modal below catcher)
    local catcher = _G.CreateFrame("Button", "MerchantMasterStockBookAddCatcher", modalParent)
    catcher:SetAllPoints(modalParent)
    catcher:SetFrameStrata("DIALOG")
    catcher:SetFrameLevel(70)
    if catcher.RegisterForClicks then catcher:RegisterForClicks("AnyUp") end
    catcher:Hide()

    local modal = H.makeCard(modalParent, "glass_r12", "cardBg", "borderStrong")
    modal:SetSize(560, 466)
    modal:SetPoint("CENTER", parent, "CENTER", 0, 0)
    modal:SetFrameStrata("DIALOG")
    modal:SetFrameLevel(90)
    if modal.SetToplevel then modal:SetToplevel(true) end
    if modal.EnableMouse then modal:EnableMouse(true) end
    if modal.SetClampedToScreen then modal:SetClampedToScreen(true) end
    if modal.SetMovable then modal:SetMovable(true) end
    if modal.RegisterForDrag then modal:RegisterForDrag("LeftButton") end
    modal:SetScript("OnDragStart", function(self) if self.StartMoving then self:StartMoving() end end)
    modal:SetScript("OnDragStop", function(self) if self.StopMovingOrSizing then self:StopMovingOrSizing() end end)

    catcher:SetScript("OnClick", function()
        modal:Hide()
    end)

    H.bindEscapeClose(modal, function()
        modal._searchGen = (modal._searchGen or 0) + 1
        catcher:Hide()
        H.hideTooltip()
    end)

    local titleFs = H.makeFS(modal, 14, "bold", "LEFT")
    titleFs:SetHeight(18)
    titleFs:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -12)
    titleFs:SetText("Add Craftable Recipe to Stock Book")
    modal.titleFs = titleFs

    local closeBtn = H.makeBtn(modal, "x", 24, 24, "ghost", function() modal:Hide() end, 12, false, false, "bold")
    closeBtn:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -10, -10)
    modal.closeBtn = closeBtn

    local subFs = H.makeFS(modal, 10.5, "regular", "LEFT")
    subFs:SetHeight(14)
    subFs:SetPoint("TOPLEFT", titleFs, "BOTTOMLEFT", 0, -2)
    subFs:SetText("Click any craftable recipe to add or remove it. Modal stays open for fast bulk adding.")
    modal.subFs = subFs

    local searchBox = _G.CreateFrame("EditBox", "MerchantMasterStockBookAddSearchBox", modal, "InputBoxTemplate")
    searchBox:SetHeight(24)
    searchBox:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -48)
    searchBox:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -112, -48)
    if searchBox.SetAutoFocus then searchBox:SetAutoFocus(false) end
    if ns.Theme and type(ns.Theme.StyleEditBox) == "function" then
        ns.Theme.StyleEditBox(searchBox, { pill = false, border = true, fontSize = 11, leftInset = 8, rightInset = 24 })
    end

    local searchPh = H.makeFS(searchBox, 10.5, "regular", "LEFT")
    searchPh:SetPoint("LEFT", searchBox, "LEFT", 9, 0)
    searchPh:SetPoint("RIGHT", searchBox, "RIGHT", -22, 0)
    searchPh:SetText("Search craftable recipe, item, or profession...")

    local searchClear = H.makeBtn(searchBox, "x", 18, 18, "ghost", function()
        view._pickerSearch = ""
        modal._searchGen = (modal._searchGen or 0) + 1
        modal._suppressSearch = true
        searchBox:SetText("")
        modal._suppressSearch = false
        view._pickerOffset = 0
        if searchBox.ClearFocus then searchBox:ClearFocus() end
        R.refreshPickerResults(view)
    end, 10, false, false, "bold")
    searchClear:SetPoint("RIGHT", searchBox, "RIGHT", -2, 0)
    searchClear:Hide()

    searchBox:SetScript("OnTextChanged", function(self, isUserInput)
        if modal._suppressSearch then return end
        local ok, txt = pcall(self.GetText, self)
        if not ok or H.isSecret(txt) then return end
        local nextQ = tostring(txt or "")
        if nextQ ~= (view._pickerSearch or "") then
            view._pickerSearch = nextQ
            view._pickerOffset = 0
            modal.searchPh:SetShown(nextQ == "")
            modal.searchClear:SetShown(nextQ ~= "")
            modal._searchGen = (modal._searchGen or 0) + 1
            local gen = modal._searchGen
            if isUserInput and _G.C_Timer and type(_G.C_Timer.After) == "function" then
                _G.C_Timer.After(0.12, function()
                    if modal._searchGen == gen and H.shown(modal) then
                        R.refreshPickerResults(view)
                    end
                end)
            else
                R.refreshPickerResults(view)
            end
        end
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        if (view._pickerSearch or "") ~= "" then
            searchClear:Click("LeftButton")
        else
            modal:Hide()
        end
    end)
    modal.searchBox = searchBox
    modal.searchPh = searchPh
    modal.searchClear = searchClear

    local knownOnlyBtn = H.makeBtn(modal, "Known Only", 90, 24, "secondary", function()
        view._pickerKnownOnly = not (view._pickerKnownOnly == true)
        view._pickerOffset = 0
        R.refreshPickerResults(view)
    end, 10, true, true, "semibold")
    knownOnlyBtn:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -16, -48)
    modal.knownOnlyBtn = knownOnlyBtn

    local listArea = _G.CreateFrame("Frame", nil, modal)
    listArea:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -80)
    listArea:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -16, 46)
    if listArea.SetClipsChildren then listArea:SetClipsChildren(true) end
    modal.listArea = listArea

    local scrollbar = H.createSliderScrollbar(listArea, 0, 0, 0, function(nextOff)
        if nextOff ~= (view._pickerOffset or 0) then
            view._pickerOffset = nextOff
            R.paintPickerRowsOnly(view)
        end
    end)
    scrollbar:BindWheel(listArea)
    modal.scrollbar = scrollbar

    local emptyFs = H.makeFS(listArea, 11.5, "regular", "CENTER")
    emptyFs:SetPoint("CENTER", listArea, "CENTER", 0, 0)
    emptyFs:SetWidth(420)
    emptyFs:SetText("No matching craftable recipes found.")
    emptyFs:Hide()
    modal.emptyFs = emptyFs

    local function onPickRow(cand)
        local M = H.getModel()
        if not (M and cand and cand.itemID) then return end
        local st = M.GetStore(view._econ)
        local inBook = H.isBookItem(st and st.items, cand.itemID)
        if inBook then
            M.RemoveItem(cand.itemID, view._econ)
            cand.inBook = false
        else
            local target = cand.recipe or cand.itemID
            M.AddRecipe(target, view._econ, {
                spellID = cand.spellID,
                profMap = view._ctx and view._ctx.profMap or nil,
            })
            cand.inBook = true
        end
        SB.Refresh(view._ctx, { skipPickerRepaint = true })
        R.paintPickerRowsOnly(view)
    end

    modal.rows = {}
    for i = 1, C.PICKER_ROWS do
        local r = _G.CreateFrame("Button", nil, listArea)
        r:SetHeight(C.PICKER_ROW_H)
        r:SetPoint("TOPLEFT", listArea, "TOPLEFT", 0, -((i - 1) * C.PICKER_ROW_H))
        r:SetPoint("TOPRIGHT", listArea, "TOPRIGHT", -(C.SCROLL_W + 4), -((i - 1) * C.PICKER_ROW_H))
        if r.EnableMouse then r:EnableMouse(true) end
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp") end

        r.bg = r:CreateTexture(nil, "BACKGROUND", nil, 0)
        r.bg:SetAllPoints(r)
        r.hoverBg = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hoverBg:SetAllPoints(r)
        r.hoverBg:Hide()
        r.sep = r:CreateTexture(nil, "BORDER", nil, 1)
        r.sep:SetHeight(1)
        r.sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 2, 0)
        r.sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -2, 0)

        local badge = _G.CreateFrame("Frame", nil, r)
        badge:SetSize(44, 20)
        badge:SetPoint("LEFT", r, "LEFT", 6, 0)
        if badge.EnableMouse then badge:EnableMouse(false) end
        badge._pill = H.makeRoundedPill(badge, 5, true)
        badge.fs = H.makeFS(badge, 9.5, "semibold", "CENTER")
        badge.fs:SetAllPoints(badge)
        r.badge = badge

        local ic = r:CreateTexture(nil, "ARTWORK", nil, 1)
        ic:SetSize(22, 22)
        ic:SetPoint("LEFT", badge, "RIGHT", 8, 0)
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.iconTex = ic

        local profitFs = H.makeFS(r, 10.5, "semibold", "RIGHT")
        profitFs:SetSize(88, 16)
        profitFs:SetPoint("RIGHT", r, "RIGHT", -8, 0)
        r.profitFs = profitFs

        local knownFs = H.makeFS(r, 9.5, "semibold", "RIGHT")
        knownFs:SetSize(64, 16)
        knownFs:SetPoint("RIGHT", profitFs, "LEFT", -8, 0)
        r.knownFs = knownFs

        local nameFs = H.makeFS(r, 11, "semibold", "LEFT")
        nameFs:SetHeight(14)
        nameFs:SetPoint("TOPLEFT", ic, "TOPRIGHT", 8, 3)
        nameFs:SetPoint("TOPRIGHT", r, "TOPRIGHT", -176, -3)
        r.nameFs = nameFs

        local metaFs = H.makeFS(r, 9.5, "regular", "LEFT")
        metaFs:SetHeight(12)
        metaFs:SetPoint("BOTTOMLEFT", ic, "BOTTOMRIGHT", 8, -3)
        metaFs:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -176, 3)
        r.metaFs = metaFs

        r:SetScript("OnClick", function(self)
            onPickRow(self._cand)
        end)
        r:SetScript("OnEnter", function(self)
            if self.hoverBg then self.hoverBg:Show() end
            local cand = self._cand
            if not cand then return end
            local gt = H.beginTooltip(self, "ANCHOR_RIGHT", H.safeNum(cand.itemID, nil), tostring(cand.name or "Recipe"))
            if not gt then return end
            local yld = max(1, floor(H.safeNum(cand.recipeYield, 1) or 1))
            local isKnown = (cand.isKnown == true)
            gt:AddLine(format("Profession: %s  |  Yield: %dx  |  %s", cand.profLabel or H.profShort(cand.prof), yld, isKnown and "Known" or "Unlearned"), 0.88, 0.92, 0.98)
            if cand.profitPerUnitG ~= nil then
                gt:AddLine("Est. Net Profit / Unit: " .. H.fmtGoldDetail(cand.profitPerUnitG, true),
                    cand.profitPerUnitG >= 0 and 0.40 or 1.00, cand.profitPerUnitG >= 0 and 0.96 or 0.50, cand.profitPerUnitG >= 0 and 0.62 or 0.54)
            else
                gt:AddLine("Est. Net Profit / Unit: NO PRICE", 0.88, 0.84, 0.72)
            end
            gt:AddLine(cand.inBook and "Click to remove from Stock Book." or "Click to add to Stock Book (stays open).", 0.74, 0.80, 0.86)
            H.finishTooltip(gt)
        end)
        r:SetScript("OnLeave", function(self)
            if self.hoverBg then self.hoverBg:Hide() end
            H.hideTooltip()
        end)
        r:SetScript("OnHide", function(self)
            if self.hoverBg then self.hoverBg:Hide() end
            H.hideTooltip()
        end)
        scrollbar:BindWheel(r)
        r:Hide()
        modal.rows[i] = r
    end

    local countFs = H.makeFS(modal, 10.5, "semibold", "LEFT")
    countFs:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 16, 15)
    modal.countFs = countFs

    local rangeFs = H.makeFS(modal, 10, "regular", "RIGHT")
    rangeFs:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -120, 15)
    rangeFs:SetPoint("LEFT", countFs, "RIGHT", 10, 0)
    modal.rangeFs = rangeFs

    local doneBtn = H.makeBtn(modal, "Done", 94, 26, "primary", function()
        modal:Hide()
    end, 11, true, true, "semibold")
    doneBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -16, 10)
    modal.doneBtn = doneBtn

    modal:Hide()
    view.addCatcher = catcher
    view.addModal = modal
    return modal
end

---------------------------------------------------------------------------------------------------
-- 6. Rendering Pipeline (Zero Allocations on Refresh / Layout / Sort / Hover / RepaintShoppingQty)
---------------------------------------------------------------------------------------------------
function R.paintFeedback(view)
    local cc = view and view.controlCard
    if not cc then return end
    local fb = cc.feedbackFrame
    local msg = view._feedbackMsg or ""
    local row2Char = (view._charBtnOnRow2 == true and cc.charFilterBtn ~= nil)
    if msg == "" then
        fb:Hide()
        cc.summaryFs:ClearAllPoints()
        if row2Char then
            cc.summaryFs:SetPoint("LEFT", cc.charFilterBtn, "RIGHT", 8, 0)
            cc.summaryFs:SetPoint("RIGHT", cc, "RIGHT", -12, 0)
        else
            cc.summaryFs:SetPoint("BOTTOMLEFT", cc, "BOTTOMLEFT", 12, 10)
            cc.summaryFs:SetPoint("BOTTOMRIGHT", cc, "BOTTOMRIGHT", -12, 10)
        end
        return
    end
    local pal = H.getPalette()
    local bp = H.badgePal(pal)
    local tone = view._feedbackTone or "info"
    local bgCol, txtCol
    if tone == "ok" then
        bgCol, txtCol = bp.fbOkBg, bp.fbOkTxt
    elseif tone == "warn" then
        bgCol, txtCol = bp.fbWarnBg, bp.fbWarnTxt
    else
        bgCol, txtCol = bp.fbInfoBg, bp.fbInfoTxt
    end
    H.paintRoundedPill(fb._pill, bgCol, nil, nil)
    H.setTextColor(fb.fs, txtCol)
    fb.fs:SetText(msg)

    local showCart = (view._feedbackShowCart == true)
    fb.openCartBtn:SetShown(showCart)
    fb.fs:ClearAllPoints()
    fb.fs:SetPoint("LEFT", fb, "LEFT", 8, 0)
    if showCart then
        fb.fs:SetPoint("RIGHT", fb.openCartBtn, "LEFT", -6, 0)
    else
        fb.fs:SetPoint("RIGHT", fb, "RIGHT", -8, 0)
    end
    local strW = (fb.fs.GetStringWidth and H.safeNum(fb.fs:GetStringWidth(), 0)) or (#msg * 5.8)
    local needW = H.clamp(ceil(strW) + (showCart and 86 or 18), 110, max(160, floor((view._layoutW or C.DEFAULT_W) * 0.56)))
    fb:SetWidth(needW)
    fb:Show()

    cc.summaryFs:ClearAllPoints()
    if row2Char then
        cc.summaryFs:SetPoint("LEFT", cc.charFilterBtn, "RIGHT", 8, 0)
        cc.summaryFs:SetPoint("RIGHT", fb, "LEFT", -8, 0)
    else
        cc.summaryFs:SetPoint("BOTTOMLEFT", cc, "BOTTOMLEFT", 12, 10)
        cc.summaryFs:SetPoint("BOTTOMRIGHT", fb, "BOTTOMLEFT", -8, 2)
    end
end

function R.paintControlBar(view)
    local cc = view and view.controlCard
    local snap = view and view._snapshot
    if not cc then return end
    local pal = H.getPalette()
    local settings = (snap and snap.settings) or C.EMPTY_TBL
    local sum = (snap and snap.summary) or C.EMPTY_TBL

    local hours = floor(H.safeNum(settings.upkeepHours, 8) or 8)
    local trigPct = floor(H.safeNum(settings.minRestockPct, 25) or 25)
    local batch = floor(H.safeNum(settings.defaultBatch, 1) or 1)
    local skipLoss = (settings.skipUnprofitable ~= false)
    local restockOnly = (view._filterMode == "restock")
    local thisCharOnly = (H.getCharScope(view) == "this")
    view._charScope = thisCharOnly and "this" or "all"

    if cc.filterBtn then
        cc.filterBtn:SetText(restockOnly and "Needs Restock" or "All")
        if cc.filterBtn.SetActive then cc.filterBtn:SetActive(restockOnly) end
    end
    if cc.charFilterBtn then
        cc.charFilterBtn:SetText(thisCharOnly and "This Character" or "All Characters")
        if cc.charFilterBtn.SetActive then cc.charFilterBtn:SetActive(thisCharOnly) end
    end
    cc.upkeepBtn:SetText(format("Upkeep: %dh", hours))
    cc.triggerBtn:SetText(trigPct <= 0 and "Trigger: Any" or format("Trigger: %d%%+", trigPct))
    cc.batchBtn:SetText(format("Batch: %dx", batch))
    cc.skipLossBtn:SetText(skipLoss and "Skip Loss: ON" or "Skip Loss: OFF")
    if cc.skipLossBtn.SetActive then cc.skipLossBtn:SetActive(skipLoss) end

    local restockN = floor(H.safeNum(sum.restockCount, 0) or 0)
    local totalUnits = floor(H.safeNum(sum.restockUnits, 0) or 0)
    local totalItems = floor(H.safeNum(sum.totalItems, snap and snap.rows and #snap.rows or 0) or 0)
    local totalOnAH = floor(H.safeNum(sum.totalOnAH, 0) or 0)
    local totalInStorage = floor(H.safeNum(sum.totalInStorage, 0) or 0)
    local skipLossN = floor(H.safeNum(sum.skipLossCount, 0) or 0)
    local belowMinN = floor(H.safeNum(sum.belowMinCount, 0) or 0)
    local noPriceN = floor(H.safeNum(sum.noPriceCount, 0) or 0)
    local hasSug = floor(H.safeNum(sum.hasSuggestions, 0) or 0)
    local estProfitG = H.cleanZero(sum.estProfitG, 0.00005)

    local restockActionN = 0
    local rows = (snap and snap.rows) or C.EMPTY_TBL
    for i = 1, #rows do
        local r = rows[i]
        if r and (not thisCharOnly or r.isThisChar == true)
            and r.status == "RESTOCK" and r.onCooldown ~= true and r.cdBlocked ~= true then
            local desired = floor(H.safeNum(r.queueQty, 0) or 0)
            if r.isLongCD then
                local cdCap = max(1, floor(H.safeNum(r.recipeYield, 1) or 1))
                if desired > cdCap then desired = cdCap end
            end
            if desired > 0 and H.getQueuedQty(view, r) ~= desired then
                restockActionN = restockActionN + 1
            end
        end
    end
    restockActionN = restockActionN + H.countPrunableQueueEntries(view, snap)

    cc.restockAllBtn:SetText(format("Restock All (%d)", restockActionN))
    if cc.restockAllBtn.SetEnabled then cc.restockAllBtn:SetEnabled(restockActionN > 0) end
    if cc.useAllSugBtn.SetEnabled then cc.useAllSugBtn:SetEnabled(hasSug > 0) end
    H.syncQuickRefreshBtn(view)

    local summaryStr
    if totalItems == 0 then
        summaryStr = "0 recipes tracked  |  Add craftable items to automate your AH restock queue."
    else
        summaryStr = format("%d %s  |  On AH %s / Storage %s  |  %d to restock (%d u)",
            totalItems, totalItems == 1 and "recipe" or "recipes",
            H.commaInt(totalOnAH), H.commaInt(totalInStorage),
            restockN, totalUnits)
        if estProfitG ~= nil and restockN > 0 then
            summaryStr = summaryStr .. "  |  Est. " .. H.fmtGoldShort(estProfitG, true)
        end
        if skipLossN > 0 then
            summaryStr = summaryStr .. format("  |  %d loss skip", skipLossN)
        end
        if belowMinN > 0 then
            summaryStr = summaryStr .. format("  |  %d low gap", belowMinN)
        end
        if noPriceN > 0 then
            summaryStr = summaryStr .. format("  |  %d no price", noPriceN)
        end
        local q = view._searchQuery or ""
        if q ~= "" or restockOnly or thisCharOnly then
            summaryStr = summaryStr .. format("  |  Showing %d", #view._filteredRows)
        end
    end
    cc.summaryFs:SetText(summaryStr)
    H.setTextColor(cc.summaryFs, pal.textSecondary or pal.textMuted)
    R.paintFeedback(view)
end

function R.paintHeaders(view)
    local tc = view and view.tableCard
    if not tc then return end
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local hlCol = isLight and C.HL_HDR_LIGHT or C.HL_HDR_DARK
    local sortCol = view._sortCol or "default"
    local asc = (view._sortAsc == true)
    local activeCol = H.goldInk(pal)
    local idleCol = pal.textSecondary or pal.textMuted
    for idx = 1, #C.COLUMNS do
        local hb = tc.headers[idx]
        local col = C.COLUMNS[idx]
        H.setTexColor(hb.hl, hlCol)
        if sortCol == col.key then
            hb.fs:SetText(col.label .. (asc and " ^" or " v"))
            H.setTextColor(hb.fs, activeCol)
        else
            hb.fs:SetText(col.label)
            H.setTextColor(hb.fs, idleCol)
        end
    end
end

function R.paintStatusPill(view, row, r, pal)
    local bp = H.badgePal(pal)
    local BS = ns.BadgeSpec
    local isLight = (pal.mode == "light")
    local st = H.effectiveStatusKey(view, r)
    local btn = row.statusBtn
    local bg, brd, txt, label
    local clickable = true
    btn._unlearnedDisabled = false

    if st == "QUEUED" then
        local q = H.getQueuedQty(view, r)
        bg, brd, txt = bp.queuedBg, bp.queuedBrd, bp.queuedTxt
        label = (q > 0) and format("QUEUED (%d)", q) or "QUEUED"
    elseif st == "RESTOCK" then
        if r.onCooldown == true then
            local wp = BS and BS.GetPalette("warn", isLight) or nil
            bg = wp and wp.bg or bp.gapBg
            brd = wp and wp.brd or bp.gapBrd
            txt = wp and wp.txt or bp.gapTxt
            label = "ON CD"
        elseif r.cdBlocked == true then
            local wp = BS and BS.GetPalette("warn", isLight) or nil
            bg = wp and wp.bg or bp.gapBg
            brd = wp and wp.brd or bp.gapBrd
            txt = wp and wp.txt or bp.gapTxt
            label = "CD SHARED"
        elseif r.isKnown == false then
            local mp = BS and BS.GetPalette("muted", isLight) or nil
            bg = mp and mp.bg or bp.nopriceBg
            brd = mp and mp.brd or bp.nopriceBrd
            txt = mp and mp.txt or bp.nopriceTxt
            label = "+Queue"
            clickable = false
            btn._unlearnedDisabled = true
        else
            bg, brd, txt = bp.queueBg, bp.queueBrd, bp.queueTxt
            label = "+Queue"
        end
    elseif st == "SKIP_LOSS" then
        if r.belowMatVerified == true and BS then
            local bmPal = BS.GetPalette("buymat", isLight)
            local bmDesc = BS.GetAction("BUY_MAT")
            bg, brd, txt = bmPal.bg, bmPal.brd, bmPal.txt
            label = (bmDesc and bmDesc.text) or "BUY <MAT"
        elseif (r.reagentWick == true or r.riskCode == "MAT_WICK") and BS then
            local wPal = BS.GetPalette("warn", isLight)
            bg, brd, txt = wPal.bg, wPal.brd, wPal.txt
            label = "MAT WICK"
        else
            local dp = BS and BS.GetPalette("danger", isLight) or nil
            bg = dp and dp.bg or bp.lossBg
            brd = dp and dp.brd or bp.lossBrd
            txt = dp and dp.txt or bp.lossTxt
            label = "LOSS SKIP"
        end
    elseif st == "BELOW_MIN" then
        local wp = BS and BS.GetPalette("warn", isLight) or nil
        bg = wp and wp.bg or bp.gapBg
        brd = wp and wp.brd or bp.gapBrd
        txt = wp and wp.txt or bp.gapTxt
        label = "LOW GAP"
    elseif st == "NO_PRICE" then
        local mp = BS and BS.GetPalette("muted", isLight) or nil
        bg = mp and mp.bg or bp.nopriceBg
        brd = mp and mp.brd or bp.nopriceBrd
        txt = mp and mp.txt or bp.nopriceTxt
        label = "NO PRICE"
    else
        bg, brd, txt = bp.stockedBg, bp.stockedBrd, bp.stockedTxt
        label = "STOCKED"
        clickable = false
    end

    if btn.SetEnabled then btn:SetEnabled(clickable) end
    H.paintRoundedPill(btn._pill, bg, brd, nil)
    H.setTexColor(btn.hl, clickable and (isLight and C.HL_BTN_LIGHT or C.HL_BTN_DARK) or C.CLEAR_COL)
    H.setTextColor(btn.fs, txt)
    btn.fs:SetText(label)
end

function R.paintSingleRow(view, row, r, dataIdx, pal)
    local isLight = (pal.mode == "light")
    local bp = H.badgePal(pal)
    local btnHl = isLight and C.HL_BTN_LIGHT or C.HL_BTN_DARK
    row._row = r

    local stripeCol = ((dataIdx % 2) == 0) and (isLight and C.STRIPE_LIGHT or C.STRIPE_DARK) or C.CLEAR_COL
    H.setTexColor(row.bg, stripeCol)
    H.setTexColor(row.hoverBg, isLight and C.HOVER_LIGHT or C.HOVER_DARK)
    local sepCol = pal.separator or pal.border or C.FALLBACK_PAL.separator
    row.sep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], (sepCol[4] or 0.4) * 0.42)

    -- Col 1: RECIPE
    row.icon:SetTexture(H.resolveIcon(r))
    row.nameFs:SetText(tostring(r.name or ("Item #" .. tostring(r.itemID or 0))))
    H.setTextColor(row.nameFs, H.qualityRGB(r.quality, pal))

    local yld = max(1, floor(H.safeNum(r.recipeYield, 1) or 1))
    local sub = r.profLabel or H.profShort(r.prof)
    if yld > 1 then sub = sub .. format("  |  x%d yield", yld) end
    local moatDesc, riskDesc = H.resolveStockBookBadges(r)
    local BS = ns.BadgeSpec
    if moatDesc and BS then
        local mp = BS.GetPalette(moatDesc.tone, isLight)
        sub = sub .. "  |  " .. mp.cff .. moatDesc.bracket .. "|r"
    end
    if riskDesc and BS then
        local rp = BS.GetPalette(riskDesc.tone, isLight)
        sub = sub .. "  |  " .. rp.cff .. riskDesc.bracket .. "|r"
    end
    local isKnown = (r.isKnown ~= false)
    if not isKnown then sub = sub .. "  |  Unlearned" end
    if r.onCooldown == true then
        local rem = (type(r.cdRemainingLabel) == "string" and r.cdRemainingLabel ~= "") and (" (" .. r.cdRemainingLabel .. ")") or ""
        sub = sub .. "  |  On CD" .. rem
    elseif r.isLongCD then
        local cdLbl = (type(r.cdWindowLabel) == "string" and r.cdWindowLabel ~= "") and r.cdWindowLabel or nil
        if cdLbl then
            if find(lower(cdLbl), "cd", 1, true) then
                sub = sub .. "  |  " .. cdLbl
            else
                sub = sub .. "  |  " .. cdLbl .. " CD"
            end
        else
            sub = sub .. "  |  Cooldown"
        end
    end
    row.metaFs:SetText(sub)
    H.setTextColor(row.metaFs, pal.textMuted)

    -- Col 2: ON AH
    local onAH = floor(H.safeNum(r.onAH, 0) or 0)
    row.onAHFs:SetText(H.commaInt(onAH))
    H.setTextColor(row.onAHFs, onAH > 0 and (pal.textBlue or pal.accentBlue or pal.text) or pal.textMuted)

    -- Col 3: STORAGE
    local inStorage = floor(H.safeNum(r.inStorage, 0) or 0)
    row.storageFs:SetText(H.commaInt(inStorage))
    H.setTextColor(row.storageFs, inStorage > 0 and pal.text or pal.textMuted)

    -- Col 4: TARGET (- [N] +)
    local target = floor(H.safeNum(r.targetQty, 0) or 0)
    local inpBg = isLight and C.INPUT_LIGHT or C.INPUT_DARK
    local brd = pal.borderStrong or pal.border or C.FALLBACK_PAL.border
    H.paintRoundedPill(row.decBtn._pill, inpBg, nil, nil)
    H.paintRoundedPill(row.incBtn._pill, inpBg, nil, nil)
    H.paintRoundedPill(row.valBtn._pill, inpBg, brd, 0.55)
    H.setTexColor(row.decBtn.hl, btnHl)
    H.setTexColor(row.valBtn.hl, btnHl)
    H.setTexColor(row.incBtn.hl, btnHl)
    H.setTextColor(row.decBtn.fs, pal.textSecondary or pal.text)
    H.setTextColor(row.incBtn.fs, pal.textSecondary or pal.text)
    H.setTextColor(row.valBtn.fs, pal.text)
    row.valBtn.fs:SetText(tostring(target))

    -- Col 5: SUGGESTED (Sug: N + Use) - semantic high-contrast badge pill (>= 4.5:1 across all skins)
    local sug = floor(H.safeNum(r.suggestedTarget, target) or target)
    local dir = tostring(r.sugDir or "none")
    local sameTarget = (sug == target)
    row.sugFs:SetText(format("Sug: %d", sug))
    if sameTarget then
        H.setTextColor(row.sugFs, pal.textSecondary or pal.textMuted)
    elseif dir == "up" then
        H.setTextColor(row.sugFs, pal.accentGreen)
    elseif dir == "down" then
        H.setTextColor(row.sugFs, pal.accentOrange)
    elseif dir == "realm" then
        H.setTextColor(row.sugFs, pal.textBlue or pal.accentBlue)
    else
        H.setTextColor(row.sugFs, pal.textMuted)
    end
    if sameTarget then
        H.paintRoundedPill(row.useSugBtn._pill, inpBg, brd, 0.25)
        H.setTexColor(row.useSugBtn.hl, C.CLEAR_COL)
        row.useSugBtn.fs:SetText("OK")
        H.setTextColor(row.useSugBtn.fs, pal.textMuted)
    else
        H.paintRoundedPill(row.useSugBtn._pill, bp.queueBg, bp.queueBrd, nil)
        H.setTexColor(row.useSugBtn.hl, btnHl)
        row.useSugBtn.fs:SetText("Use")
        H.setTextColor(row.useSugBtn.fs, bp.queueTxt)
    end
    if row.useSugBtn.SetEnabled then row.useSugBtn:SetEnabled(not sameTarget) end

    -- Col 6: TO MAKE
    local toMake = floor(H.safeNum(r.toMake, 0) or 0)
    local crafts = floor(H.safeNum(r.craftsNeeded, 0) or 0)
    if toMake > 0 then
        if yld > 1 then
            row.makeFs:SetText(format("%du (%dx)", toMake, crafts))
        else
            row.makeFs:SetText(format("%du", toMake))
        end
        H.setTextColor(row.makeFs, pal.text)
    else
        row.makeFs:SetText("-")
        H.setTextColor(row.makeFs, pal.textMuted)
    end

    -- Col 7: PROFIT / U
    local profG = H.cleanZero(r.profitPerUnitG, 0.00005)
    row.profitFs:SetText(H.fmtProfitCell(profG))
    if profG == nil then
        H.setTextColor(row.profitFs, pal.accentOrange or pal.textMuted)
    elseif profG > 0 then
        H.setTextColor(row.profitFs, pal.accentGreen)
    elseif profG < 0 then
        H.setTextColor(row.profitFs, pal.accentRed)
    else
        H.setTextColor(row.profitFs, pal.textMuted)
    end

    -- Col 8: STATUS + x remove
    R.paintStatusPill(view, row, r, pal)
    H.setTextColor(row.removeBtn.fs, pal.textMuted)
    H.setTexColor(row.removeBtn.hl, isLight and C.REMOVE_HOV_L or C.REMOVE_HOV_D)
end

function R.paintRowsOnly(view)
    local tc = view and view.tableCard
    if not tc then return end
    local pal = H.getPalette()
    local filtered = view._filteredRows
    local totalFiltered = #filtered
    local totalBook = (view._snapshot and view._snapshot.rows and #view._snapshot.rows) or 0
    local vis = view._visibleRows or 12
    local maxOff = max(0, totalFiltered - vis)
    local off = H.clamp(view._scrollOffset or 0, 0, maxOff)
    view._scrollOffset = off

    for i = 1, C.POOL_ROWS do
        local row = tc.rows[i]
        local dataIdx = off + i
        local r = (i <= vis) and filtered[dataIdx] or nil
        if r then
            R.paintSingleRow(view, row, r, dataIdx, pal)
            row:Show()
        else
            row._row = nil
            row:Hide()
        end
    end

    tc.scrollbar:Update(totalFiltered, vis, off)

    local es = tc.emptyState
    if totalFiltered == 0 then
        if totalBook == 0 then
            es.titleFs:SetText("No craftable items in your AH Stock Book yet.")
            es.subFs:SetText("Add your core AH crafts to track live stock, calculate adaptive targets from 30d sales, and queue restocks in one click.")
            es.addBtn:Show()
            es.seedBtn:Show()
            es.clearBtn:Hide()
        elseif view._charScope == "this" and (view._searchQuery or "") == "" then
            if view._filterMode == "restock" then
                es.titleFs:SetText("No recipes for this character currently need restocking.")
                es.subFs:SetText("Switch to All Characters or All recipes to see all " .. tostring(totalBook) .. " tracked recipes.")
                es.clearBtn:SetText("Show All")
            else
                es.titleFs:SetText("No Stock Book recipes match this character's professions.")
                es.subFs:SetText("Switch to All Characters to view all " .. tostring(totalBook) .. " tracked recipes across your characters.")
                es.clearBtn:SetText("All Characters")
            end
            es.addBtn:Hide()
            es.seedBtn:Hide()
            es.clearBtn:Show()
        elseif view._filterMode == "restock" and (view._searchQuery or "") == "" then
            es.titleFs:SetText("No recipes currently need restocking.")
            es.subFs:SetText("Switch filter back to All to see all " .. tostring(totalBook) .. " tracked recipes.")
            es.clearBtn:SetText("Show All")
            es.addBtn:Hide()
            es.seedBtn:Hide()
            es.clearBtn:Show()
        else
            es.titleFs:SetText("No Stock Book recipes match your search.")
            es.subFs:SetText("Clear the search box to see all " .. tostring(totalBook) .. " tracked recipes.")
            es.clearBtn:SetText("Clear Search")
            es.addBtn:Hide()
            es.seedBtn:Hide()
            es.clearBtn:Show()
        end
        H.setTextColor(es.titleFs, pal.text)
        H.setTextColor(es.subFs, pal.textMuted)
        es:Show()
    else
        es:Hide()
    end
end

function R.refreshPickerResults(view)
    local M = H.getModel()
    if not (view and M and type(M.SearchCraftables) == "function") then
        view._pickerCandidates = C.EMPTY_TBL
        view._pickerTotalMatches = 0
        R.paintPickerRowsOnly(view)
        return
    end
    local q = view._pickerSearch or ""
    local po = view._pickerOpts
    po.econKey = view._econ
    po.knownOnly = (view._pickerKnownOnly == true)
    po.limit = 2500
    po.profMap = view._ctx and view._ctx.profMap or nil
    local ok, list, totalMatches = pcall(M.SearchCraftables, q, po)
    if ok and type(list) == "table" then
        view._pickerCandidates = list
        view._pickerTotalMatches = floor(H.safeNum(totalMatches, #list) or #list)
    else
        view._pickerCandidates = C.EMPTY_TBL
        view._pickerTotalMatches = 0
    end
    R.paintPickerRowsOnly(view)
end

function R.paintPickerChrome(view, forceTheme)
    local modal = view and view.addModal
    if not modal then return end
    local pal = H.getPalette()
    local sig = H.themeSig()
    if forceTheme or modal._lastThemeSig ~= sig then
        modal._lastThemeSig = sig
        H.paintCard(modal, pal, 0.94, 0.85)
        H.setTextColor(modal.titleFs, H.goldInk(pal))
        H.setTextColor(modal.subFs, pal.textSecondary or pal.textMuted)
        H.setTextColor(modal.searchPh, pal.textMuted)
        H.syncPlateBtn(modal.closeBtn)
        H.syncPlateBtn(modal.searchClear)
        H.syncPlateBtn(modal.knownOnlyBtn)
        H.syncPlateBtn(modal.doneBtn)
        H.syncEditBox(modal.searchBox, pal)
    end
end

function R.paintPickerRowsOnly(view)
    local modal = view and view.addModal
    local M = H.getModel()
    if not modal then return end
    local pal = H.getPalette()
    local isLight = (pal.mode == "light")
    local bp = H.badgePal(pal)
    R.paintPickerChrome(view, false)

    local pSearch = view._pickerSearch or ""
    modal.searchPh:SetShown(pSearch == "")
    modal.searchClear:SetShown(pSearch ~= "")
    if modal.knownOnlyBtn.SetActive then
        modal.knownOnlyBtn:SetActive(view._pickerKnownOnly == true)
    end

    local st = M and M.GetStore(view._econ) or nil
    local bookItems = (st and st.items) or C.EMPTY_TBL
    local cands = view._pickerCandidates or C.EMPTY_TBL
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
            local inBook = H.isBookItem(bookItems, cand.itemID)
            cand.inBook = inBook

            local stripe = ((off + i) % 2 == 0) and (isLight and C.STRIPE_LIGHT or C.STRIPE_DARK) or C.CLEAR_COL
            H.setTexColor(r.bg, stripe)
            H.setTexColor(r.hoverBg, isLight and C.HOVER_LIGHT or C.HOVER_DARK)
            local sepCol = pal.separator or pal.border or C.FALLBACK_PAL.separator
            r.sep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], (sepCol[4] or 0.4) * 0.40)

            if inBook then
                H.paintRoundedPill(r.badge._pill, bp.queuedBg, bp.queuedBrd, nil)
                H.setTextColor(r.badge.fs, bp.queuedTxt)
                r.badge.fs:SetText("Added")
            else
                H.paintRoundedPill(r.badge._pill, bp.queueBg, bp.queueBrd, nil)
                H.setTextColor(r.badge.fs, bp.queueTxt)
                r.badge.fs:SetText("+ Add")
            end

            r.iconTex:SetTexture(H.resolveIcon(cand))
            r.nameFs:SetText(tostring(cand.name or ("Item #" .. tostring(cand.itemID or 0))))
            H.setTextColor(r.nameFs, H.qualityRGB(cand.quality, pal))

            local yld = max(1, floor(H.safeNum(cand.recipeYield, 1) or 1))
            local meta = cand.profLabel or H.profShort(cand.prof)
            if yld > 1 then meta = meta .. format("  |  x%d yield", yld) end
            local cMoat, cRisk = H.resolveStockBookBadges(cand)
            local BS = ns.BadgeSpec
            if cMoat and BS then
                local mp = BS.GetPalette(cMoat.tone, isLight)
                meta = meta .. "  |  " .. mp.cff .. cMoat.bracket .. "|r"
            end
            if cRisk and BS then
                local rp = BS.GetPalette(cRisk.tone, isLight)
                meta = meta .. "  |  " .. rp.cff .. cRisk.bracket .. "|r"
            end
            r.metaFs:SetText(meta)
            H.setTextColor(r.metaFs, pal.textMuted)

            local isKnown = (cand.isKnown == true)
            if isKnown then
                r.knownFs:SetText("Known")
                H.setTextColor(r.knownFs, pal.accentGreen)
            else
                r.knownFs:SetText("Unlearned")
                H.setTextColor(r.knownFs, pal.textMuted)
            end

            local pg = H.cleanZero(cand.profitPerUnitG, 0.00005)
            r.profitFs:SetText(H.fmtProfitCell(pg))
            if pg == nil then
                H.setTextColor(r.profitFs, pal.textMuted)
            elseif pg > 0 then
                H.setTextColor(r.profitFs, pal.accentGreen)
            elseif pg < 0 then
                H.setTextColor(r.profitFs, pal.accentRed)
            else
                H.setTextColor(r.profitFs, pal.textMuted)
            end
            r:Show()
        else
            r:Hide()
        end
    end

    modal.scrollbar:Update(#cands, C.PICKER_ROWS, off)
    modal.emptyFs:SetShown(#cands == 0)
    H.setTextColor(modal.emptyFs, pal.textMuted)

    local snapRows = view._snapshot and view._snapshot.rows
    local bookCount = (type(snapRows) == "table") and #snapRows or 0
    modal.countFs:SetText(format("%d %s in Stock Book", bookCount, bookCount == 1 and "recipe" or "recipes"))
    H.setTextColor(modal.countFs, H.goldInk(pal))
    local totalM = view._pickerTotalMatches or #cands
    local capStr = (totalM > #cands) and format("%d+", #cands) or tostring(#cands)
    modal.rangeFs:SetText(#cands > 0 and format("Showing %d-%d of %s craftables", off + 1, off + visCount, capStr) or "0 craftables")
    H.setTextColor(modal.rangeFs, pal.textMuted)
end

function R.paintAll(view, forceTheme, skipPickerRepaint)
    if not view then return end
    local pal = H.getPalette()
    local sig = H.themeSig()
    local isCustom = H.isCustomSkin()
    if forceTheme or view._lastThemeSig ~= sig then
        view._lastThemeSig = sig
        H.paintCard(view.controlCard, pal, 0.90, 0.68)
        H.paintCard(view.tableCard, pal, 0.88, 0.68)
        H.syncOwnedChrome(view, pal)

        local tc = view.tableCard
        local sep = pal.separator or pal.border or C.FALLBACK_PAL.separator
        tc.headerSep:SetColorTexture(sep[1], sep[2], sep[3], 0.45)
        local T = ns.Theme
        if isCustom and T and T.GetSkinAsset then
            local hdrTex = T.GetSkinAsset(H.skinKey(), "header_bg") or T.GetSkinAsset(H.skinKey(), "panel_hdr")
            if hdrTex then
                tc.headerBg:SetTexture(hdrTex)
                tc.headerBg:SetVertexColor(1, 1, 1, 0.92)
                tc.headerBg:Show()
            else
                tc.headerBg:Hide()
            end
        else
            tc.headerBg:Hide()
        end
    end

    R.paintControlBar(view)
    R.paintHeaders(view)
    R.paintRowsOnly(view)
    if not skipPickerRepaint and H.shown(view.addModal) then
        R.paintPickerChrome(view, forceTheme)
        R.paintPickerRowsOnly(view)
    end
end

function R.layoutRow(tc, row, idx)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", tc.listFrame, "TOPLEFT", 0, -((idx - 1) * C.ROW_H))
    row:SetPoint("TOPRIGHT", tc.listFrame, "TOPRIGHT", 0, -((idx - 1) * C.ROW_H))

    local colX = tc._colX
    local colW = tc._colW
    if colX[1] == nil then return end

    -- Col 1: RECIPE
    local c1x, c1w = colX[1], colW[1]
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT", row, "LEFT", c1x + 4, 0)
    local textW = max(36, c1w - 34)
    row.nameFs:ClearAllPoints()
    row.nameFs:SetPoint("TOPLEFT", row, "TOPLEFT", c1x + 32, -3)
    row.nameFs:SetSize(textW, 14)
    row.metaFs:ClearAllPoints()
    row.metaFs:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", c1x + 32, 3)
    row.metaFs:SetSize(textW, 12)

    -- Col 2: ON AH
    row.onAHHit:ClearAllPoints()
    row.onAHHit:SetPoint("LEFT", row, "LEFT", colX[2], 0)
    row.onAHHit:SetWidth(colW[2])

    -- Col 3: STORAGE
    row.storageHit:ClearAllPoints()
    row.storageHit:SetPoint("LEFT", row, "LEFT", colX[3], 0)
    row.storageHit:SetWidth(colW[3])

    -- Col 4: TARGET
    row.targetBox:ClearAllPoints()
    row.targetBox:SetPoint("LEFT", row, "LEFT", colX[4], 0)
    row.targetBox:SetWidth(colW[4])
    local stepBtnW = (colW[4] < 78) and 15 or 18
    row.decBtn:SetWidth(stepBtnW)
    row.incBtn:SetWidth(stepBtnW)

    -- Col 5: SUGGESTED
    row.sugBox:ClearAllPoints()
    row.sugBox:SetPoint("LEFT", row, "LEFT", colX[5], 0)
    row.sugBox:SetWidth(colW[5])
    row.useSugBtn:SetWidth((colW[5] < 80) and 28 or 32)

    -- Col 6: TO MAKE
    row.makeHit:ClearAllPoints()
    row.makeHit:SetPoint("LEFT", row, "LEFT", colX[6], 0)
    row.makeHit:SetWidth(colW[6])

    -- Col 7: PROFIT / U
    row.profitHit:ClearAllPoints()
    row.profitHit:SetPoint("LEFT", row, "LEFT", colX[7], 0)
    row.profitHit:SetWidth(colW[7])

    -- Col 8: STATUS + x
    row.statusBox:ClearAllPoints()
    row.statusBox:SetPoint("LEFT", row, "LEFT", colX[8], 0)
    row.statusBox:SetWidth(colW[8])
    local stGap = (colW[8] < 112) and 6 or C.STATUS_GAP
    row.statusBtn:ClearAllPoints()
    row.statusBtn:SetPoint("LEFT", row.statusBox, "LEFT", 2, 0)
    row.statusBtn:SetPoint("RIGHT", row.removeBtn, "LEFT", -stGap, 0)
end

---------------------------------------------------------------------------------------------------
-- 7. Public Provider Contract: Create, Refresh, Layout, GetSidebarControls, CloseModals, Invalidate, RepaintShoppingQty
---------------------------------------------------------------------------------------------------
function SB.Create(parent, ctx)
    if SB._view then
        if type(ctx) == "table" then
            SB._view._ctx = ctx
            SB._view._hostCtx = SB._view._hostCtx or ctx
            if ctx.clearHostSearch then SB._view._hostCtx.clearHostSearch = ctx.clearHostSearch end
            if ctx.openQuickLook then SB._view._hostCtx.openQuickLook = ctx.openQuickLook end
            if ctx.openShoppingWindow then SB._view._hostCtx.openShoppingWindow = ctx.openShoppingWindow end
            if ctx.syncUnifiedShoppingList then SB._view._hostCtx.syncUnifiedShoppingList = ctx.syncUnifiedShoppingList end
            if ctx.adjustRecipeShoppingQty then SB._view._hostCtx.adjustRecipeShoppingQty = ctx.adjustRecipeShoppingQty end
        end
        return SB._view
    end

    local view = _G.CreateFrame("Frame", "MerchantMasterStockBookView", parent)
    view:SetAllPoints(parent)
    view:Hide()

    view._ctx = ctx
    view._hostCtx = ctx
    view._econ = nil
    view._snapshot = nil
    view._filteredRows = {}
    view._queuedBySpell = {}
    view._queuedByItem = {}
    view._queuedByItemAll = {}
    view._sharedQlData = {}
    view._scrollOffset = 0
    view._visibleRows = 12
    view._searchQuery = ""
    view._lastHostSearch = ""
    view._filterMode = "all"
    view._charScope = H.getCharScope()
    view._charBtnOnRow2 = false
    view._sortCol = "default"
    view._sortAsc = false
    view._feedbackMsg = ""
    view._feedbackTone = "info"
    view._feedbackShowCart = false
    view._pickerSearch = ""
    view._pickerKnownOnly = false
    view._pickerOffset = 0
    view._pickerTotalMatches = 0
    view._pickerCandidates = C.EMPTY_TBL
    view._pickerOpts = {}
    view._rowMenuOpts = {}
    for i = 1, #C.ROW_MENU_OPTS do
        view._rowMenuOpts[i] = { key = C.ROW_MENU_OPTS[i].key, label = C.ROW_MENU_OPTS[i].label }
    end
    view._lastThemeSig = nil
    view._dirty = true
    view._sortFn = H.makeSortComparator(view)

    B.controlBar(view)
    B.tableCard(view)
    B.addModal(view)

    view.tableCard._colX = {}
    view.tableCard._colW = {}

    view._openAddModal = function()
        view._pickerOffset = 0
        H.hideTargetEdit(view)
        R.refreshPickerResults(view)
        if view.addCatcher then
            if view.addCatcher.SetFrameStrata then view.addCatcher:SetFrameStrata("DIALOG") end
            if view.addCatcher.SetFrameLevel then view.addCatcher:SetFrameLevel(70) end
            view.addCatcher:Show()
        end
        if view.addModal then
            if view.addModal.SetFrameStrata then view.addModal:SetFrameStrata("DIALOG") end
            if view.addModal.SetFrameLevel then view.addModal:SetFrameLevel(90) end
            view.addModal:Show()
            if view.addModal.Raise then view.addModal:Raise() end
            if view.addModal.searchBox and view.addModal.searchBox.SetFocus then
                view.addModal.searchBox:SetFocus()
            end
        end
    end

    if view.HookScript then
        view:HookScript("OnShow", function()
            if view._dirty then
                SB.Refresh(view._ctx)
            end
        end)
        view:HookScript("OnHide", function()
            SB.CloseModals()
        end)
        view:HookScript("OnSizeChanged", function(self, w, h)
            local nw = H.safeNum(w, 0) or 0
            local nh = H.safeNum(h, 0) or 0
            if nw >= 200 and nh >= 200 and (abs(nw - (self._layoutW or 0)) >= 2 or abs(nh - (self._layoutH or 0)) >= 2) then
                SB.Layout(nw, nh)
            end
        end)
    end

    if ns.Theme and type(ns.Theme.RegisterWidget) == "function" then
        ns.Theme.RegisterWidget(view, function()
            view._lastThemeSig = nil
            if view.addModal then view.addModal._lastThemeSig = nil end
            R.paintAll(view, true, false)
        end)
    end
    if ns.Theme and type(ns.Theme.OnCurrencyChanged) == "function" then
        ns.Theme.OnCurrencyChanged(function()
            if H.shown(view) then
                view._lastThemeSig = nil
                R.paintAll(view, false, false)
            end
        end)
    end

    SB._view = view

    local initW = (parent and parent.GetWidth and H.safeNum(parent:GetWidth(), 0)) or 0
    local initH = (parent and parent.GetHeight and H.safeNum(parent:GetHeight(), 0)) or 0
    if initW < 300 then initW = C.DEFAULT_W end
    if initH < 300 then initH = C.DEFAULT_H end
    SB.Layout(initW, initH)
    return view
end

function SB.GetSidebarControls()
    return C.EMPTY_SIDEBAR
end

function SB.CloseModals()
    local view = SB._view
    if not view then return end
    H.hideTargetEdit(view)
    if view.addModal and view.addModal.Hide then view.addModal:Hide() end
    if view.addCatcher and view.addCatcher.Hide then view.addCatcher:Hide() end
    H.hideTooltip()
end

function SB.Invalidate(reason)
    if reason == "items" or reason == "currency" or reason == "equipment" or reason == "sellers" or reason == "de_obs" then
        return
    end
    local M = H.getModel()
    if M and type(M.Invalidate) == "function" then
        M.Invalidate(nil, reason)
    end
    local view = SB._view
    if view then
        view._dirty = true
    end
end

function SB.RepaintShoppingQty()
    local view = SB._view
    if not view or view._suppressRepaintShoppingQty then return end
    if not H.shown(view) then
        view._dirty = true
        return
    end
    H.syncQueueLookup(view)
    local tc = view.tableCard
    if not tc then return end
    local sortCol = view._sortCol or "default"
    local hasSearch = (type(view._searchQuery) == "string" and view._searchQuery:match("%S") ~= nil)
    if view._filterMode == "restock" or H.getCharScope(view) == "this" or sortCol == "default" or sortCol == "status" or hasSearch then
        H.filterAndSort(view)
        R.paintRowsOnly(view)
    else
        local pal = H.getPalette()
        for i = 1, C.POOL_ROWS do
            local row = tc.rows[i]
            if row and row._row and H.shown(row) then
                R.paintStatusPill(view, row, row._row, pal)
            end
        end
    end
    R.paintControlBar(view)
end

function SB.SyncQuickRefresh()
    local view = SB._view
    if not view then return nil, false, 0, false, false end
    if not H.shown(view) then
        view._dirty = true
        return nil, false, 0, false, false
    end
    local st, ahOpen, count, rawOpen, hasModern = H.syncQuickRefreshBtn(view)
    local btn = view.quickRefreshBtn
    if btn and _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(btn) then
        H.showQuickRefreshTooltip(btn, view, st, ahOpen, count, rawOpen, hasModern)
    end
    return st, ahOpen, count, rawOpen, hasModern
end

function SB.Refresh(ctx, opts)
    local view = SB._view
    local M = H.getModel()
    if not (view and M) then return end
    local keepTargetEdit = H.isTargetEditFocused(view)
    if not keepTargetEdit then
        H.hideTargetEdit(view)
    end
    local skipPicker = (type(opts) == "table" and opts.skipPickerRepaint == true)
    if type(ctx) == "table" then
        if view._hostCtx then
            if ctx.clearHostSearch == nil then ctx.clearHostSearch = view._hostCtx.clearHostSearch end
            if ctx.openQuickLook == nil then ctx.openQuickLook = view._hostCtx.openQuickLook end
            if ctx.openShoppingWindow == nil then ctx.openShoppingWindow = view._hostCtx.openShoppingWindow end
            if ctx.syncUnifiedShoppingList == nil then ctx.syncUnifiedShoppingList = view._hostCtx.syncUnifiedShoppingList end
            if ctx.adjustRecipeShoppingQty == nil then ctx.adjustRecipeShoppingQty = view._hostCtx.adjustRecipeShoppingQty end
        end
        view._ctx = ctx
    end
    if type(ctx) == "table" and type(ctx.search) == "string" and ctx.search ~= view._lastHostSearch then
        view._lastHostSearch = ctx.search
        view._searchQuery = ctx.search
        view._scrollOffset = 0
    end

    local econ = H.resolveEcon(view._ctx)
    view._econ = econ
    if type(M.BuildSnapshot) == "function" then
        view._snapshot = M.BuildSnapshot(econ, view._ctx)
    end
    view._dirty = false
    H.syncQueueLookup(view)
    H.filterAndSort(view)
    R.paintAll(view, false, skipPicker)
    if keepTargetEdit then
        H.syncTargetEditAnchor(view)
    end
end

function SB.Layout(width, height)
    local view = SB._view
    if not view then return end
    local w = H.safeNum(width, 0) or 0
    local h = H.safeNum(height, 0) or 0
    if w <= 120 then
        local vw = (view.GetWidth and H.safeNum(view:GetWidth(), 0)) or 0
        w = (vw > 120) and vw or C.DEFAULT_W
    end
    if h <= 40 then
        local vh = (view.GetHeight and H.safeNum(view:GetHeight(), 0)) or 0
        h = (vh > 40) and vh or C.DEFAULT_H
    end
    w = max(560, floor(w + 0.5))
    h = max(320, floor(h + 0.5))
    view._layoutW = w
    view._layoutH = h

    local cc = view.controlCard
    local tc = view.tableCard
    local wrapBar = (w < 740)
    local compact = (not wrapBar and w < 860)
    local wideRow1 = (not wrapBar and w >= 940)
    local controlH = wrapBar and C.CONTROL_H_WRAP or C.CONTROL_H

    cc:ClearAllPoints()
    cc:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    cc:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    cc:SetSize(w, controlH)

    cc.addBtn:ClearAllPoints()
    cc.filterBtn:ClearAllPoints()
    if cc.charFilterBtn then cc.charFilterBtn:ClearAllPoints() end
    cc.upkeepBtn:ClearAllPoints()
    cc.triggerBtn:ClearAllPoints()
    cc.batchBtn:ClearAllPoints()
    cc.skipLossBtn:ClearAllPoints()
    cc.restockAllBtn:ClearAllPoints()
    cc.useAllSugBtn:ClearAllPoints()
    cc.quickRefreshBtn:ClearAllPoints()

    local prevRow2Char = (view._charBtnOnRow2 == true)
    if wrapBar then
        -- 2 clean button rows below 740px: zero overlap even at 560px
        view._charBtnOnRow2 = false
        cc.addBtn:SetWidth(90)
        cc.filterBtn:SetWidth(92)
        cc.skipLossBtn:SetWidth(88)
        cc.upkeepBtn:SetWidth(84)
        cc.triggerBtn:SetWidth(94)
        cc.batchBtn:SetWidth(76)
        if cc.charFilterBtn then cc.charFilterBtn:SetSize(100, 24) end
        cc.useAllSugBtn:SetWidth(78)
        cc.restockAllBtn:SetWidth(112)

        cc.addBtn:SetPoint("TOPLEFT", cc, "TOPLEFT", 10, -8)
        cc.filterBtn:SetPoint("LEFT", cc.addBtn, "RIGHT", 4, 0)
        cc.skipLossBtn:SetPoint("LEFT", cc.filterBtn, "RIGHT", 4, 0)

        cc.restockAllBtn:SetPoint("TOPRIGHT", cc, "TOPRIGHT", -10, -8)
        cc.useAllSugBtn:SetPoint("RIGHT", cc.restockAllBtn, "LEFT", -5, 0)
        cc.quickRefreshBtn:SetPoint("RIGHT", cc.useAllSugBtn, "LEFT", -5, 0)

        cc.upkeepBtn:SetPoint("TOPLEFT", cc, "TOPLEFT", 10, -36)
        cc.triggerBtn:SetPoint("LEFT", cc.upkeepBtn, "RIGHT", 4, 0)
        cc.batchBtn:SetPoint("LEFT", cc.triggerBtn, "RIGHT", 4, 0)
        if cc.charFilterBtn then
            cc.charFilterBtn:SetPoint("LEFT", cc.batchBtn, "RIGHT", 4, 0)
        end
    elseif wideRow1 then
        -- Wide single button row (>= 940px): charFilterBtn sits directly next to filterBtn with >= 32px clearance
        view._charBtnOnRow2 = false
        local gap = 4
        cc.addBtn:SetWidth(96)
        cc.filterBtn:SetWidth(90)
        if cc.charFilterBtn then cc.charFilterBtn:SetSize(102, 24) end
        cc.upkeepBtn:SetWidth(84)
        cc.triggerBtn:SetWidth(94)
        cc.batchBtn:SetWidth(74)
        cc.skipLossBtn:SetWidth(88)
        cc.useAllSugBtn:SetWidth(84)
        cc.restockAllBtn:SetWidth(118)

        cc.addBtn:SetPoint("TOPLEFT", cc, "TOPLEFT", 10, -8)
        cc.filterBtn:SetPoint("LEFT", cc.addBtn, "RIGHT", gap, 0)
        if cc.charFilterBtn then
            cc.charFilterBtn:SetPoint("LEFT", cc.filterBtn, "RIGHT", gap, 0)
            cc.upkeepBtn:SetPoint("LEFT", cc.charFilterBtn, "RIGHT", gap, 0)
        else
            cc.upkeepBtn:SetPoint("LEFT", cc.filterBtn, "RIGHT", gap, 0)
        end
        cc.triggerBtn:SetPoint("LEFT", cc.upkeepBtn, "RIGHT", gap, 0)
        cc.batchBtn:SetPoint("LEFT", cc.triggerBtn, "RIGHT", gap, 0)
        cc.skipLossBtn:SetPoint("LEFT", cc.batchBtn, "RIGHT", gap, 0)

        cc.restockAllBtn:SetPoint("TOPRIGHT", cc, "TOPRIGHT", -10, -8)
        cc.useAllSugBtn:SetPoint("RIGHT", cc.restockAllBtn, "LEFT", -5, 0)
        cc.quickRefreshBtn:SetPoint("RIGHT", cc.useAllSugBtn, "LEFT", -5, 0)
    else
        -- Medium/compact (740..939px): preserves Row 1 clearance and docks charFilterBtn cleanly on Row 2 left
        view._charBtnOnRow2 = (cc.charFilterBtn ~= nil)
        local gap = compact and 3 or 4
        cc.addBtn:SetWidth(compact and 86 or 100)
        cc.filterBtn:SetWidth(compact and 90 or 94)
        cc.upkeepBtn:SetWidth(compact and 75 or 86)
        cc.triggerBtn:SetWidth(compact and 85 or 96)
        cc.batchBtn:SetWidth(compact and 66 or 76)
        cc.skipLossBtn:SetWidth(compact and 86 or 90)
        cc.useAllSugBtn:SetWidth(compact and 73 or 84)
        cc.restockAllBtn:SetWidth(compact and 104 or 118)

        cc.addBtn:SetPoint("TOPLEFT", cc, "TOPLEFT", 10, -8)
        cc.filterBtn:SetPoint("LEFT", cc.addBtn, "RIGHT", gap, 0)
        cc.upkeepBtn:SetPoint("LEFT", cc.filterBtn, "RIGHT", gap, 0)
        cc.triggerBtn:SetPoint("LEFT", cc.upkeepBtn, "RIGHT", gap, 0)
        cc.batchBtn:SetPoint("LEFT", cc.triggerBtn, "RIGHT", gap, 0)
        cc.skipLossBtn:SetPoint("LEFT", cc.batchBtn, "RIGHT", gap, 0)

        cc.restockAllBtn:SetPoint("TOPRIGHT", cc, "TOPRIGHT", -10, -8)
        cc.useAllSugBtn:SetPoint("RIGHT", cc.restockAllBtn, "LEFT", compact and -4 or -5, 0)
        cc.quickRefreshBtn:SetPoint("RIGHT", cc.useAllSugBtn, "LEFT", compact and -4 or -5, 0)

        if cc.charFilterBtn then
            cc.charFilterBtn:SetSize(98, 20)
            cc.charFilterBtn:SetPoint("BOTTOMLEFT", cc, "BOTTOMLEFT", 10, 7)
        end
    end
    if prevRow2Char ~= (view._charBtnOnRow2 == true) then
        R.paintFeedback(view)
    end

    local tableH = max(180, h - controlH - C.CARD_GAP)
    tc:ClearAllPoints()
    tc:SetPoint("TOPLEFT", cc, "BOTTOMLEFT", 0, -C.CARD_GAP)
    tc:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
    tc:SetSize(w, tableH)

    local bodyW = max(480, w - 14 - C.SCROLL_W)
    local bodyH = max(C.ROW_H, tableH - C.THEAD_H - 12)
    tc.listFrame:SetSize(bodyW, bodyH)
    view._visibleRows = H.clamp(floor(bodyH / C.ROW_H), 1, C.POOL_ROWS)

    -- Compute column widths into pre-allocated tc._colX / tc._colW (zero allocations & zero overflow at 560..660px!)
    local colX = tc._colX
    local colW = tc._colW
    local fixedSum = 0
    local minFixedSum = 0
    for idx = 1, #C.COLUMNS do
        local col = C.COLUMNS[idx]
        if not col.flex then
            fixedSum = fixedSum + col.w
            minFixedSum = minFixedSum + col.minW
        end
    end

    local flexFloor = min(100, floor(bodyW * 0.20))
    local usedFixed = 0
    if bodyW >= (minFixedSum + flexFloor) then
        local flexMin = C.COLUMNS[1].minW
        local deficit = max(0, (fixedSum + flexMin) - bodyW)
        local slack = max(1, fixedSum - minFixedSum)
        local shrinkFrac = (deficit > 0) and H.clamp(deficit / slack, 0, 1) or 0
        for idx = 1, #C.COLUMNS do
            local col = C.COLUMNS[idx]
            if not col.flex then
                local cw = floor(col.w - (col.w - col.minW) * shrinkFrac + 0.5)
                colW[idx] = max(col.minW, cw)
                usedFixed = usedFixed + colW[idx]
            end
        end
        colW[1] = max(flexFloor, bodyW - usedFixed)
    else
        -- Proportionally scale fixed columns below 644px so total width == bodyW (zero right-edge clipping!)
        local targetFixed = max(240, bodyW - flexFloor)
        local scale = targetFixed / max(1, minFixedSum)
        for idx = 1, #C.COLUMNS do
            local col = C.COLUMNS[idx]
            if not col.flex then
                local cw = max(34, floor(col.minW * scale + 0.5))
                colW[idx] = cw
                usedFixed = usedFixed + cw
            end
        end
        while (usedFixed + flexFloor) > bodyW do
            local widestIdx, widestW = nil, 34
            for idx = 2, #C.COLUMNS do
                if colW[idx] > widestW then
                    widestW = colW[idx]
                    widestIdx = idx
                end
            end
            if not widestIdx then break end
            colW[widestIdx] = colW[widestIdx] - 1
            usedFixed = usedFixed - 1
        end
        colW[1] = max(60, bodyW - usedFixed)
    end

    local x = 0
    for idx = 1, #C.COLUMNS do
        colX[idx] = x
        local hb = tc.headers[idx]
        hb:ClearAllPoints()
        hb:SetPoint("TOPLEFT", tc.header, "TOPLEFT", x, 0)
        hb:SetWidth(colW[idx])
        x = x + colW[idx]
    end

    for i = 1, C.POOL_ROWS do
        R.layoutRow(tc, tc.rows[i], i)
    end

    if view._snapshot then
        R.paintFeedback(view)
        R.paintRowsOnly(view)
    end
    H.syncTargetEditAnchor(view)
end

-- Expose internal helpers for unit verification without polluting globals
SB._C = C
SB._H = H
SB._R = R

if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterStockBook) == "function" then
    _G.MerchantMasterAPI.RegisterStockBook(SB)
end
