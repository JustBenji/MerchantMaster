-- Goblin Finance Top 20: Buy Opportunities & Sell Windows (Your Stock)
-- Pure ASCII Lua 5.1, strictly pooled frames/regions (zero allocations on Render/Layout/Sort/Hover),
-- zero OnUpdate scripts, WCAG >= 3.0:1 contrast matching View 2 institutional dark palette.
local _, ns = ...

local M = {}
ns.GoblinFinanceTop20UI = M

local Proto = {}
Proto.__index = Proto

local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local pcall, tsort = pcall, table.sort

local C = {
    MAX_ROWS = 20,
    NARROW_BREAKPOINT = 1140,
    CARD_HDR_H = 30,
    THEAD_H = 22,
    FOOTER_H = 18,
    NARROW_BAR_H = 28,
    NARROW_BAR_W = 248,
    NEWS_BTN_W = 68,
    NEWS_BTN_H = 20,
    LEGEND_BTN_W = 22,
    LEGEND_BTN_H = 20,
    LEGEND_POP_W = 460,
    LEGEND_POP_H = 424,
    SENT_PILL_W = 26,
    SENT_PILL_H = 15,
    RISK_PILL_W = 48,
    RISK_PILL_H = 15,
    ACT_LABELS = {
        Craft = { ["A+"] = "CRAFT A+", ["A"] = "CRAFT A", ["B"] = "CRAFT B", [""] = "CRAFT" },
        Dip   = { ["A+"] = "FLIP A+",  ["A"] = "FLIP A",  ["B"] = "FLIP B",  [""] = "FLIP" },
    },
    SCOPE_LABELS = { all = "All", myprofs = "My Profs", known = "Known" },
    RANK_STRS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20" },
    SENT_POP_W = 348,
    SENT_POP_H = 352,
    SENT_MAX_ACTIVE_ROWS = 5,
    SENT_MAX_SEARCH_ROWS = 5,
    SENT_MAX_TAGS = 50,
    SENT_DEFAULT_TTL_DAYS = 3,
    SENT_TTL_DAYS = { 3, 7, 14, 30 },
    SENT_TIP_LINE = "Tag -1 within 4h of hotfix/patch notes (best <=8h; avoid DUMP past 24h bottom).",
    SENT_PRESETS = {
        { key = "herbs",      label = "Herbs" },
        { key = "ores",       label = "Ores" },
        { key = "skins",      label = "Skins" },
        { key = "cloth",      label = "Cloth" },
        { key = "enchanting", label = "Ench" },
        { key = "elementals", label = "Elem" },
        { key = "flasks",     label = "Flask" },
        { key = "elixirs",    label = "Elix" },
        { key = "potions",    label = "Pot" },
        { key = "food",       label = "Food" },
    },
    SENT_PRESET_LABELS = {
        herbs = "Herbs", ores = "Ores", skins = "Skins", cloth = "Cloth",
        enchanting = "Enchanting", elementals = "Elementals", flasks = "Flasks",
        elixirs = "Elixirs", potions = "Potions", food = "Food", consumables = "Consumables",
    },
    DEFAULT_W = 1320,
    DEFAULT_H = 740,
    EMPTY_TBL = {},
    DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark",
    COLORS = {
        canvas       = { 0.027, 0.039, 0.059, 1.00 }, -- #070A0F
        panel        = { 0.055, 0.075, 0.106, 1.00 }, -- #0E131B
        panelHdr     = { 0.071, 0.102, 0.149, 1.00 }, -- #121A26
        inset        = { 0.063, 0.090, 0.137, 1.00 }, -- #101723
        chipIdle     = { 0.043, 0.063, 0.094, 1.00 }, -- #0B1018
        segBg        = { 0.035, 0.051, 0.078, 1.00 }, -- #090D14
        border       = { 0.110, 0.149, 0.212, 1.00 }, -- #1C2636
        borderStrong = { 0.165, 0.224, 0.306, 1.00 }, -- #2A394E
        rowStripe    = { 1.000, 1.000, 1.000, 0.022 },
        rowDivider   = { 0.110, 0.149, 0.212, 0.48 },
        hoverTint    = { 0.220, 0.741, 0.973, 0.12 },
        chipHoverBg  = { 0.114, 0.145, 0.208, 0.90 },
        textPrimary  = { 0.922, 0.945, 0.973, 1.00 }, -- #EBF1F8
        textBright   = { 0.973, 0.980, 0.988, 1.00 }, -- #F8FAFC
        textSkyLight = { 0.878, 0.949, 0.996, 1.00 }, -- #E0F2FE
        textMint     = { 0.820, 0.980, 0.898, 1.00 }, -- #D1FAE5
        textRoseLight= { 1.000, 0.780, 0.820, 1.00 }, -- #FFC7D1
        textViolet   = { 0.847, 0.871, 0.996, 1.00 }, -- #D8DEFE
        textSecondary= { 0.580, 0.651, 0.745, 1.00 }, -- #94A6BE
        textMuted    = { 0.486, 0.573, 0.678, 1.00 }, -- #7C92AD (WCAG >= 5.2:1)
        pos          = { 0.063, 0.725, 0.506, 1.00 }, -- #10B981
        posBright    = { 0.204, 0.827, 0.600, 1.00 }, -- #34D399
        posTagBg     = { 0.063, 0.725, 0.506, 0.16 },
        posTagBrd    = { 0.063, 0.725, 0.506, 0.48 },
        tealTagBg    = { 0.078, 0.722, 0.651, 0.15 },
        tealTagBrd   = { 0.078, 0.722, 0.651, 0.42 },
        negBright    = { 0.984, 0.443, 0.522, 1.00 }, -- #FB7185
        negTagBg     = { 0.957, 0.247, 0.369, 0.18 },
        negTagBrd    = { 0.957, 0.247, 0.369, 0.52 },
        bearDumpBrd  = { 0.984, 0.443, 0.522, 0.85 }, -- #FB7185 @ 85% (WCAG >= 4.43:1)
        warn         = { 0.961, 0.620, 0.043, 1.00 }, -- #F59E0B
        warnBright   = { 0.984, 0.749, 0.141, 1.00 }, -- #FBBF24
        warnGold     = { 0.988, 0.827, 0.302, 1.00 }, -- #FCD34D
        warnLight    = { 1.000, 0.882, 0.451, 1.00 }, -- #FFE173
        warnTagBg    = { 0.961, 0.620, 0.043, 0.16 },
        warnTagBrd   = { 0.961, 0.620, 0.043, 0.46 },
        timeExitBrd  = { 0.984, 0.749, 0.141, 0.65 }, -- #FBBF24 @ 65% (WCAG >= 4.63:1)
        infoBright   = { 0.490, 0.827, 0.988, 1.00 }, -- #7DD3FC
        infoTagBg    = { 0.220, 0.741, 0.973, 0.15 },
        infoTagBrd   = { 0.220, 0.741, 0.973, 0.44 },
        violetTagBg  = { 0.506, 0.549, 0.973, 0.16 },
        violetTagBrd = { 0.506, 0.549, 0.973, 0.44 },
        craftActBg   = { 0.460, 0.240, 0.820, 0.24 },
        craftActBrd  = { 0.655, 0.545, 0.980, 0.62 },
        craftActTxt  = { 0.867, 0.827, 1.000, 1.00 },
        buymatBg     = { 0.078, 0.722, 0.651, 0.18 },
        buymatBrd    = { 0.220, 0.741, 0.973, 0.55 },
        buymatTxt    = { 0.800, 0.984, 0.945, 1.00 },
        sentPopover    = { 0.063, 0.086, 0.133, 0.99 }, -- #101622
        sentPosBg      = { 0.063, 0.725, 0.506, 0.18 },
        sentPosBrd     = { 0.063, 0.725, 0.506, 0.65 },
        sentNegBg      = { 0.957, 0.247, 0.369, 0.20 },
        sentNegBrd     = { 0.984, 0.443, 0.522, 0.85 }, -- #FB7185 @ 85%
        sentPropNegBg  = { 0.961, 0.620, 0.043, 0.18 },
        sentPropNegBrd = { 0.984, 0.749, 0.141, 0.65 }, -- #FBBF24 @ 65%
        sentPropPosBg  = { 0.078, 0.722, 0.651, 0.16 },
        sentPropPosBrd = { 0.078, 0.722, 0.651, 0.62 },
        sentNeuBrd     = { 0.337, 0.431, 0.557, 1.00 }, -- #566E8E (WCAG >= 3.34:1)
    },
    BUY_COLS = {
        { key = "name",     label = "#  ITEM",  flex = true, align = "LEFT",   tip = "Rank and item name. Click to sort by name; right-click any header to restore default Top 20 rank." },
        { key = "spot",     label = "LOWEST",   w = 66,      align = "RIGHT",  tip = "Current lowest live AH buyout price per unit." },
        { key = "vs7d",     label = "VS 7D",    w = 54,      align = "RIGHT",  tip = "Current lowest price compared to the 7-day AH median price (capped against 30-day history)." },
        { key = "flow",     label = "FLOW",     w = 52,      align = "RIGHT",  tip = "Daily sell-through rate (estimated daily units sold divided by listed stock)." },
        { key = "turnover", label = "24H VOL",  w = 66,      align = "RIGHT",  tip = "Estimated 24-hour AH gold volume (lowest price times estimated daily units sold)." },
        { key = "edge",     label = "BUY EDGE", w = 122,     align = "CENTER", tip = "Verified buying reason after the 5% AH cut, 1H technical trend, and NPC price caps (Flip, Below Mats, Event Buy, Tech Trend, Vendor Floor, or Dip)." },
    },
    PROVEN_BUY_COLS = {
        { key = "name",       label = "#  ITEM",    flex = true, align = "LEFT",   tip = "Rank and item name. Ranked Craft-first, then grade, then EV g/d. Hover any row for the Why it passes breakdown." },
        { key = "invGrade",   label = "ACTION",     w = 64,      align = "CENTER", tip = "Physical action and OOS tier: Violet CRAFT = buy mats & craft (do NOT buy finished item); Emerald FLIP = buy finished off AH." },
        { key = "invBuy",     label = "COST <=",    w = 60,      align = "RIGHT",  tip = "Max cost per unit (reagent craft cost for CRAFT rows; max live AH buy for FLIP rows)." },
        { key = "invSell",    label = "SELL AT",    w = 58,      align = "RIGHT",  tip = "Target exit price per unit (0.95x clean floor for CRAFT, or dynamic anchor cap for FLIP)." },
        { key = "invQtyHold", label = "QTY/HOLD",   w = 64,      align = "RIGHT",  tip = "Capped lot (max 50u / 400g default, DEPTH VWAP guard) and blended fill hours (48h Craft stop / 24h SpotPeg)." },
        { key = "invOddsNet", label = "ODDS / NET", w = 108,     align = "CENTER", tip = "Competition-calibrated win odds and net profit after AH cut and expected relist deposits." },
    },
    EMPTY_PROVEN_BUY_TEXT = "No InvAlpha setups found right now (all items failed liquidity, deposit, VWAP, mania, or edge filters).",
    SELL_COLS = {
        { key = "name",     label = "#  ITEM",  flex = true, align = "LEFT",   tip = "Rank and tradable item name from your stock. Click to sort by name; right-click any header to restore default Top 20 rank." },
        { key = "qty",      label = "QTY",      w = 48,      align = "RIGHT",  tip = "Tradable owned count across bags, bank, mail, in-transit, and active AH (excludes soulbound, equipped, and guild)." },
        { key = "spot",     label = "LOWEST",   w = 64,      align = "RIGHT",  tip = "Current lowest live AH buyout price per unit." },
        { key = "vs7d",     label = "VS 7D",    w = 54,      align = "RIGHT",  tip = "Current lowest price compared to the 7-day AH market average." },
        { key = "netVal",   label = "NET PAY",  w = 78,      align = "RIGHT",  tip = "Estimated total gold you receive after the 5% AH cut if you sell your tradable stack at the current lowest price." },
        { key = "window",   label = "WINDOW",   w = 102,     align = "CENTER", tip = "Actionable sell window strength (DUMP (-1), EXIT (~-), AT NPC CAP, TIME EXIT, PRIME SELL, SELL NOW, or GOOD). Dipped or held stock is excluded." },
    },
    EMPTY_BUY_TEXT = "No qualified buy opportunities found (all scanned items failed liquidity, fee-trap, or NPC cap filters).",
    EMPTY_SELL_NO_STOCK = "No owned tradable items with live AH prices found across this economy.",
    EMPTY_SELL_HELD_FMT = "All %d owned items are currently dipped, below cost, or ahead of an event -- holding beats dumping right now.",
}

local H = {}

---------------------------------------------------------------------------------------------------
-- 1. Core Primitives, Nine-Slice Surfaces & Formatting Helpers (Zero Allocations)
---------------------------------------------------------------------------------------------------
local CH = ns.GoblinFinanceCharts

function H.charts()
    return ns.GoblinFinanceCharts
end

function H.top20Model()
    return ns.GoblinFinanceTop20
end

H.clamp = CH.Clamp

function H.cleanZero(n, eps)
    local v = tonumber(n)
    if v == nil or v ~= v or v == math.huge or v == -math.huge then
        return nil
    end
    local e = eps or 0.00005
    if abs(v) < e then return 0 end
    return v
end

function H.unpackCol(col, fb)
    return CH.UnpackCol(col, fb or C.COLORS.textPrimary)
end

function H.setTexSolid(tex, col, alphaOv)
    CH.SetSolid(tex, col, alphaOv, C.COLORS.panel)
end

function H.setSurfaceColor(surf, col, alphaOv)
    if not surf or type(col) ~= "table" then return end
    if type(surf.SetColor) == "function" then
        surf:SetColor(col, alphaOv)
        return
    end
    if surf.SetVertexColor then
        local r, g, b, a = CH.UnpackCol(col, C.COLORS.panel, alphaOv)
        surf:SetVertexColor(r, g, b, a)
    end
end

function H.setSurfaceShown(surf, show)
    if not surf then return end
    if type(surf.SetShown) == "function" then
        surf:SetShown(show == true)
    elseif show then
        if surf.Show then surf:Show() end
    else
        if surf.Hide then surf:Hide() end
    end
end

function H.setTextColor(fs, col, alphaOv)
    CH.SetTextColor(fs, col, alphaOv, C.COLORS.textPrimary)
end

H.applyFont = CH.ApplyFont
H.assetPath = CH.AssetPath

function H.mkFS(parent, size, weight, justifyH, col, layer)
    return CH.MakeFS(parent, size or 9, weight, justifyH, col or C.COLORS.textPrimary, layer)
end

function H.mkSolid(parent, col, layer, sublevel, alphaOv)
    return CH.MakeSolid(parent, col, layer, sublevel, alphaOv, C.COLORS.panel)
end

function H.createPillSurface(frame, fillCol, borderCol, layer, sub)
    local lyr = layer or "BACKGROUND"
    local sb = sub or 0
    local bg = CH.CreateNineSlice(frame, CH.AssetPath("pill_r4_fill.tga"), 4, lyr, sb, fillCol or C.COLORS.chipIdle, false)
    local brd = CH.CreateNineSlice(frame, CH.AssetPath("pill_r4_stroke.tga"), 4, "BORDER", sb + 1, borderCol or C.COLORS.borderStrong, true)
    if not borderCol then
        H.setSurfaceShown(brd, false)
    end
    return bg, brd
end

function H.createCardFrame(parent, bgCol, brdCol, cornerSize)
    return CH.CreateCard(parent, {
        bgColor = bgCol or C.COLORS.panel,
        borderColor = brdCol or C.COLORS.border,
        cornerSize = cornerSize or 6,
    })
end

function H.fmtComma(v)
    return CH.FormatInt(v, "0", "0")
end

function H.fmtGold(v)
    local n = H.cleanZero(v, 0.00005)
    if n == nil then return "--" end
    local av = abs(n)
    local sign = (n < 0) and "-" or ""
    if av >= 10000 then
        return format("%s%.1fkg", sign, av / 1000.0)
    elseif av >= 1000 then
        return format("%s%.0fg", sign, av)
    elseif av >= 100 then
        return format("%s%.1fg", sign, av)
    elseif av >= 0.25 or av == 0 then
        return format("%s%.2fg", sign, av)
    elseif av >= 0.01 then
        return format("%s%.3fg", sign, av)
    end
    return format("%s%.4fg", sign, av)
end

function H.fmtVolGold(v)
    local n = H.cleanZero(v, 0.05)
    if n == nil or n <= 0 then return "--" end
    if n >= 1000000 then
        return format("%.1fMg", n / 1000000.0)
    elseif n >= 100000 then
        return format("%.0fkg", n / 1000.0)
    elseif n >= 10000 then
        return format("%.1fkg", n / 1000.0)
    elseif n >= 100 then
        return H.fmtComma(n) .. "g"
    end
    return format("%.1fg", n)
end

function H.fmtNetPay(v)
    local n = H.cleanZero(v, 0.005)
    if n == nil or n <= 0 then return "--" end
    if n >= 1000000 then
        return format("%.1fMg", n / 1000000.0)
    elseif n >= 100000 then
        return format("%.1fkg", n / 1000.0)
    elseif n >= 1000 then
        return H.fmtComma(n) .. "g"
    elseif n >= 100 then
        return format("%.1fg", n)
    end
    return format("%.2fg", n)
end

function H.fmtQty(v)
    local n = tonumber(v)
    if n == nil or n ~= n or n <= 0 then return "0" end
    n = floor(n + 0.5)
    if n >= 10000 then
        return format("%.1fk", n / 1000.0)
    end
    return H.fmtComma(n)
end

function H.fmtSignedPct(v, dec)
    local raw = tonumber(v)
    if raw == nil or raw ~= raw or raw == math.huge or raw == -math.huge then
        return "--"
    end
    local d = dec or 1
    if abs(raw) >= 100 then d = 0 end
    local eps = 0.5 * (10 ^ (-d))
    local n = raw
    if abs(n) < eps then n = 0 end
    if n > 0 then
        return format("+%." .. tostring(d) .. "f%%", n)
    elseif n < 0 then
        return format("%." .. tostring(d) .. "f%%", n)
    end
    return format("%." .. tostring(d) .. "f%%", 0)
end

function H.fmtFlow(v)
    local n = H.cleanZero(v, 0.005)
    if n == nil or n <= 0 then return "--" end
    if n > 10.0 then return ">10x" end
    if n >= 1.0 then return format("%.1fx", n) end
    return format("%.2fx", n)
end

---------------------------------------------------------------------------------------------------
-- 2. Row Schema Accessors, Badge Styling & Explicit If/Else Comparators
---------------------------------------------------------------------------------------------------
function H.buySpot(r)
    if type(r) ~= "table" then return 0 end
    local v = r.spotG
    if v == nil then v = r.minAskPx end
    if v == nil then v = r.lastPrice end
    if v == nil then v = r.spot end
    v = tonumber(v)
    if v == nil or v ~= v then return 0 end
    return v
end

function H.buyVs7d(r)
    if type(r) ~= "table" then return nil end
    local v = r.vsMed7Pct
    if v == nil then v = r.vs7dPct end
    if v == nil then v = r.vsMarketPct end
    v = tonumber(v)
    if v == nil or v ~= v then return nil end
    return v
end

function H.buyFlow(r)
    if type(r) ~= "table" then return nil end
    local v = r.demSup
    if v == nil then v = r.flow end
    if v == nil then v = r.sellThrough end
    v = tonumber(v)
    if v == nil or v ~= v then return nil end
    return v
end

function H.buyTurnover(r)
    if type(r) ~= "table" then return 0 end
    local v = r.turnoverG
    if v == nil then v = r.turnover24hG end
    v = tonumber(v)
    if v == nil or v ~= v then return 0 end
    return v
end

function H.buyEdgeText(r)
    if type(r) ~= "table" then return "--" end
    local t = r.edgeText or r.edgeLabel
    if type(t) == "string" and t ~= "" then return t end
    return "--"
end

function H.buyEdgeKind(r)
    if type(r) ~= "table" then return "DIP" end
    local k = r.edgeKind or r.edgeType or r.edgeTone
    if type(k) == "string" and k ~= "" then
        local up = k:upper()
        if up == "FLIP" or up == "BUY_MAT" or up == "CRAFT" or up == "CATALYST" or up == "TECH" or up == "DIP" or up == "VENDOR" then
            return up
        end
    end
    local txt = H.buyEdgeText(r):upper()
    if txt:find("FLIP", 1, true) then return "FLIP"
    elseif txt:find("BUY <MAT", 1, true) or txt:find("MATS", 1, true) or txt:find("CRAFT", 1, true) then return "BUY_MAT"
    elseif txt:find("RAID", 1, true) or txt:find("RESET", 1, true) or txt:find("DMF", 1, true)
        or txt:find("VEIL", 1, true) or txt:find("WKND", 1, true) then
        return "CATALYST"
    elseif txt:find("STRONG BUY", 1, true) or txt:find("BUY TREND", 1, true) or txt:find("TREND", 1, true) then
        return "TECH"
    elseif txt:find("VENDOR", 1, true) then return "VENDOR"
    elseif txt:find("DIP", 1, true) then return "DIP"
    end
    return "DIP"
end

function H.buyEdgeRank(r)
    if type(r) == "table" then
        local er = tonumber(r.edgeRank)
        if er ~= nil and er == er then return er end
    end
    local k = H.buyEdgeKind(r)
    if k == "FLIP" then return 6
    elseif k == "BUY_MAT" or k == "CRAFT" then return 5
    elseif k == "CATALYST" then return 4
    elseif k == "TECH" then return 3
    elseif k == "VENDOR" then return 2
    elseif k == "DIP" then return 1
    end
    return 0
end

function H.buyEdgeStyle(kind)
    local BS = ns.BadgeSpec
    if BS then
        if kind == "FLIP" or kind == "DIP" or kind == "TECH" then
            local p = BS.GetPalette("buy", false)
            return p.bg, p.brd, p.txt
        elseif kind == "BUY_MAT" or kind == "CRAFT" then
            local p = BS.GetPalette("buymat", false)
            return p.bg, p.brd, p.txt
        elseif kind == "CATALYST" then
            local p = BS.GetPalette("warn", false)
            return p.bg, p.brd, p.txt
        elseif kind == "VENDOR" then
            local p = BS.GetPalette("vend", false)
            return p.bg, p.brd, p.txt
        end
    end
    if kind == "FLIP" then
        return C.COLORS.posTagBg, C.COLORS.posTagBrd, C.COLORS.textMint
    elseif kind == "CRAFT" or kind == "BUY_MAT" then
        return C.COLORS.buymatBg, C.COLORS.buymatBrd, C.COLORS.buymatTxt
    elseif kind == "CATALYST" then
        return C.COLORS.warnTagBg, C.COLORS.warnTagBrd, C.COLORS.warnLight
    elseif kind == "TECH" then
        return C.COLORS.tealTagBg, C.COLORS.tealTagBrd, C.COLORS.textMint
    elseif kind == "VENDOR" then
        return C.COLORS.violetTagBg, C.COLORS.violetTagBrd, C.COLORS.textViolet
    end
    return C.COLORS.tealTagBg, C.COLORS.tealTagBrd, C.COLORS.posBright
end

function H.buyEdgeDisplayText(r)
    local raw = H.buyEdgeText(r)
    local k = H.buyEdgeKind(r)
    if (k == "CRAFT" or k == "BUY_MAT") and raw:sub(1, 6) == "< MATS" then
        local BS = ns.BadgeSpec
        local pfx = (BS and BS.BADGE_TEXT and BS.BADGE_TEXT.ACT_BUY_MAT) or "BUY <MAT"
        return pfx .. raw:sub(7)
    end
    return raw
end

function H.invActionStyle(kind)
    local BS = ns.BadgeSpec
    if BS then
        local p = BS.GetPalette((kind == "Craft") and "craft" or "buy", false)
        return p.bg, p.brd, p.txt
    end
    if kind == "Craft" then
        return C.COLORS.craftActBg, C.COLORS.craftActBrd, C.COLORS.craftActTxt
    end
    return C.COLORS.posTagBg, C.COLORS.posTagBrd, C.COLORS.textMint
end

function H.invGradeStyle(grade)
    if grade == "A+" then
        return C.COLORS.posTagBg, C.COLORS.posTagBrd, C.COLORS.posBright
    elseif grade == "A" then
        return C.COLORS.tealTagBg, C.COLORS.tealTagBrd, C.COLORS.textMint
    end
    return C.COLORS.infoTagBg, C.COLORS.infoTagBrd, C.COLORS.infoBright
end

-- Zero-alloc highest-priority Risk Chip selector unified on ns.BadgeSpec (M4 hierarchy)
function H.resolveRowRiskChip(d, ia)
    if type(d) ~= "table" then return nil, nil, nil, nil end
    local BS = ns.BadgeSpec
    local rKey = nil
    local ct = (ia and ia.compTier) or d.compTier
    local rk = d.riskKey
    local rc = d.riskCode
    if d.craftFeeder == true or d.isCraftFeeder == true or rk == "FEEDER" or rc == "FEEDER" or rc == "CRAFT_FEEDER" then
        rKey = "RISK_FEEDER"
    elseif d.belowBreakEven == true or rk == "BELOW_BE" or rc == "BELOW_BE" then
        rKey = "RISK_BELOW_BE"
    elseif d.isDepositTrap == true or rk == "DEP_TRAP" or rc == "DEP_TRAP" then
        rKey = "RISK_DEP_TRAP"
    elseif d.isLevelingDump == true or d.isLvlDump == true or d.isLevelingRisk == true
        or rk == "LVL_DUMP" or rc == "LVL_DUMP" or rc == "LEVELING_DUMP" then
        rKey = "RISK_LVL_DUMP"
    elseif ia and ia.recipeGate == "REP LOCK" then
        rKey = "RISK_REP_LOCK"
    elseif ia and (ia.recipeGate == "UNOWNED" or ia.recipeKnown == false) then
        rKey = "RISK_UNOWNED"
    elseif d.isBaitAsk1 == true or rk == "BAIT_1" or rc == "BAIT_1" then
        rKey = "RISK_BAIT_1"
    elseif d.wickShieldActive == true or (ia and ia.rgWickShielded == true) then
        rKey = "RISK_WICK"
    elseif d.isWickUp == true or rk == "WICK_UP" or rc == "WICK_UP" then
        rKey = "RISK_WICK_UP"
    elseif d.isDownWick == true or rk == "WICK_DN" or rc == "WICK_DN" then
        rKey = "RISK_WICK_DN"
    elseif d.isMktDrop == true or rk == "MKT_DROP" or rc == "MKT_DROP" then
        rKey = "RISK_MKT_DROP"
    elseif ct == "WAR" then
        rKey = "RISK_WAR"
    elseif ct == "CRWD" or ct == "CROWD" then
        rKey = "RISK_CRWD"
    elseif ia and ia.washSuspect == true then
        rKey = "RISK_WASH"
    elseif ia and ia.spikeCapped30d == true then
        rKey = "RISK_CAP"
    elseif d.isBaseAnchorPrior == true or rk == "NO_SUF" or rc == "NO_SUF" then
        rKey = "RISK_NO_SUF"
    end
    if not rKey then return nil, nil, nil, nil end
    if BS then
        local desc = BS.GetRisk(rKey)
        if desc then
            local pal = BS.GetPalette(desc.tone, false)
            return desc.text, pal.bg, pal.brd, pal.txt
        end
    end
    if rKey == "RISK_WICK" then return "WICK", C.COLORS.warnTagBg, C.COLORS.timeExitBrd, C.COLORS.warnLight
    elseif rKey == "RISK_WAR" or rKey == "RISK_FEEDER" or rKey == "RISK_BELOW_BE" or rKey == "RISK_DEP_TRAP" or rKey == "RISK_LVL_DUMP" then
        return (rKey == "RISK_WAR" and "WAR") or "RISK", C.COLORS.negTagBg, C.COLORS.bearDumpBrd, C.COLORS.textRoseLight
    elseif rKey == "RISK_CAP" then
        return "CAP", C.COLORS.infoTagBg, C.COLORS.infoTagBrd, C.COLORS.infoBright
    end
    return rKey, C.COLORS.warnTagBg, C.COLORS.timeExitBrd, C.COLORS.warnLight
end

function H.sellQty(r)
    if type(r) ~= "table" then return 0 end
    local v = r.sellableQty
    if v == nil then v = r.qty end
    if v == nil then v = r.ownedQty end
    v = tonumber(v)
    if v == nil or v ~= v then return 0 end
    return v
end

function H.sellSpot(r)
    return H.buySpot(r)
end

function H.sellVs7d(r)
    return H.buyVs7d(r)
end

function H.snapAhNet(snap, row)
    if type(row) == "table" then
        local rn = tonumber(row.ahNet)
        if rn and rn > 0 and rn <= 1 then return rn end
    end
    if type(snap) == "table" and type(snap.meta) == "table" then
        local mn = tonumber(snap.meta.ahNet)
        if mn and mn > 0 and mn <= 1 then return mn end
    end
    local ek = (type(snap) == "table" and (snap.econKey or (type(snap.meta) == "table" and snap.meta.econKey))) or nil
    if type(ek) == "string" then
        local lo = ek:lower()
        if lo:find(":neutral", 1, true) or lo:find("-neutral", 1, true) or lo == "neutral" then
            return 0.85
        end
    end
    if type(ns.GetDynamicAHCut) == "function" then
        local okC, cutV = pcall(ns.GetDynamicAHCut, ek)
        local nCut = okC and tonumber(cutV) or nil
        if nCut and nCut >= 0 and nCut < 1 then return 1.0 - nCut end
    end
    return 0.95
end

function H.snapCutPct(snap, row)
    if type(row) == "table" then
        local rc = tonumber(row.ahCutPct)
        if rc and rc >= 0 and rc < 100 then return floor(rc + 0.5) end
    end
    if type(snap) == "table" and type(snap.meta) == "table" then
        local mc = tonumber(snap.meta.ahCutPct)
        if mc and mc >= 0 and mc < 100 then return floor(mc + 0.5) end
    end
    return floor((1.0 - H.snapAhNet(snap, row)) * 100.0 + 0.5)
end

function H.sellNetPay(r, snap)
    if type(r) ~= "table" then return 0 end
    local v = r.netStackG
    if v == nil then v = r.netPayG end
    if v == nil then v = r.netValG end
    if v == nil then
        local q = H.sellQty(r)
        local u = tonumber(r.netUnitG) or (H.sellSpot(r) * H.snapAhNet(snap, r))
        v = q * u
    end
    v = tonumber(v)
    if v == nil or v ~= v then return 0 end
    return v
end

function H.sellWinText(r)
    if type(r) ~= "table" then return "GOOD" end
    local t = r.winText or r.windowText
    if type(t) == "string" and t ~= "" then return t end
    return "GOOD"
end

function H.sellWinTone(r)
    if type(r) ~= "table" then return "good" end
    local tone = r.winTone or r.windowTone
    if type(tone) == "string" and tone ~= "" then
        local low = tone:lower()
        if low == "bear_dump" or low == "dump" then return "bear_dump" end
        if low == "at_cap" or low == "time_exit" or low == "prime" or low == "sell" or low == "good" then
            return low
        end
    end
    local txt = H.sellWinText(r):upper()
    if txt:find("DUMP", 1, true) or txt:find("EXIT (~-", 1, true) then return "bear_dump"
    elseif txt:find("CAP", 1, true) then return "at_cap"
    elseif txt:find("TIME", 1, true) then return "time_exit"
    elseif txt:find("PRIME", 1, true) then return "prime"
    elseif txt:find("SELL", 1, true) then return "sell"
    end
    return "good"
end

function H.sellWinRank(r)
    if type(r) == "table" then
        local wr = tonumber(r.winRank)
        if wr ~= nil and wr == wr then return wr end
    end
    local t = H.sellWinTone(r)
    if t == "bear_dump" then return 5
    elseif t == "at_cap" or t == "time_exit" then return 4
    elseif t == "prime" then return 3
    elseif t == "sell" then return 2
    elseif t == "good" then return 1
    end
    return 0
end

function H.sellWinStyle(tone)
    if tone == "bear_dump" or tone == "dump" then
        return C.COLORS.negTagBg, C.COLORS.bearDumpBrd, C.COLORS.textRoseLight
    elseif tone == "at_cap" then
        return C.COLORS.negTagBg, C.COLORS.negTagBrd, C.COLORS.textRoseLight
    elseif tone == "time_exit" then
        return C.COLORS.warnTagBg, C.COLORS.timeExitBrd, C.COLORS.warnLight
    elseif tone == "prime" then
        return C.COLORS.posTagBg, C.COLORS.posTagBrd, C.COLORS.textMint
    elseif tone == "sell" then
        return C.COLORS.warnTagBg, C.COLORS.warnTagBrd, C.COLORS.warnLight
    end
    return C.COLORS.infoTagBg, C.COLORS.infoTagBrd, C.COLORS.infoBright
end

function H.zeroPush(b)
    if b and type(b.SetPushedTextOffset) == "function" then
        b:SetPushedTextOffset(0, 0)
    end
end

function H.sentNowSec()
    if type(_G.GetServerTime) == "function" then
        local ok, t = pcall(_G.GetServerTime)
        local n = ok and tonumber(t) or nil
        if n and n > 0 and n == n then return floor(n) end
    end
    if type(_G.time) == "function" then
        local ok, t = pcall(_G.time)
        local n = ok and tonumber(t) or nil
        if n and n > 0 and n == n then return floor(n) end
    end
    if os and os.time then
        local n = tonumber(os.time())
        if n and n > 0 and n == n then return floor(n) end
    end
    return 0
end

function H.fmtTtlRemaining(expSec, nowSec)
    local exp = tonumber(expSec)
    if not exp or exp <= 0 then return "--" end
    local rem = max(0, floor(exp - (tonumber(nowSec) or H.sentNowSec())))
    if rem <= 0 then return "exp" end
    if rem < 3600 then return format("%dm", max(1, floor(rem / 60))) end
    if rem < 86400 then return format("%dh", floor(rem / 3600)) end
    local d = floor(rem / 86400)
    local h = floor((rem % 86400) / 3600)
    if h > 0 then return format("%dd %dh", d, h) end
    return format("%dd", d)
end

function H.sentBadgeStyle(sign, isDirect)
    if sign == 1 then
        if isDirect then
            return C.COLORS.sentPosBg, C.COLORS.sentPosBrd, C.COLORS.textMint, "+1"
        end
        return C.COLORS.sentPropPosBg, C.COLORS.sentPropPosBrd, C.COLORS.textSkyLight, "~+"
    elseif sign == -1 then
        if isDirect then
            return C.COLORS.sentNegBg, C.COLORS.sentNegBrd, C.COLORS.textRoseLight, "-1"
        end
        return C.COLORS.sentPropNegBg, C.COLORS.sentPropNegBrd, C.COLORS.warnLight, "~-"
    end
    return nil, nil, nil, nil
end

function H.sentResolveItemName(id)
    local nid = tonumber(id)
    if not nid then return tostring(id or "") end
    local it = ns.ITEMS and ns.ITEMS[nid]
    if type(it) == "table" and type(it.name) == "string" and it.name ~= "" then return it.name end
    if ns.ITEM_NAMES_BY_ID and type(ns.ITEM_NAMES_BY_ID[nid]) == "string" and ns.ITEM_NAMES_BY_ID[nid] ~= "" then
        return ns.ITEM_NAMES_BY_ID[nid]
    end
    return "Item #" .. tostring(nid)
end

function H.sentTagCmp(a, b)
    if a.sign ~= b.sign then return a.sign < b.sign end
    if a.exp ~= b.exp then return a.exp < b.exp end
    return tostring(a.key) < tostring(b.key)
end

function H.sentPushEntry(view, st, kind, key, sign, exp, note)
    if sign ~= 1 and sign ~= -1 then return end
    if exp and exp > 0 and st.now > 0 and st.now >= exp then return end
    local n = st.n + 1
    st.n = n
    local slot = view._sentTagSlotPool[n]
    if not slot then
        slot = {}
        view._sentTagSlotPool[n] = slot
    end
    slot.kind = kind
    slot.key = key
    slot.sign = sign
    slot.exp = exp or 0
    slot.note = note
    view._sentTagListBuf[n] = slot
    if kind == "cat" then view._sentCatMapBuf[key] = sign end
    if sign == -1 then st.bearN = st.bearN + 1 else st.bullN = st.bullN + 1 end
    if exp and exp > 0 and (st.nextExp == nil or exp < st.nextExp) then st.nextExp = exp end
end

function H.sentScanPacked(view, st, tbl, kind)
    if type(tbl) ~= "table" then return end
    for k, rawStr in pairs(tbl) do
        if type(rawStr) == "string" then
            local vs, es, nt = rawStr:match("^([+-]?1):(%d+):?(.*)$")
            local sv, ev = tonumber(vs), tonumber(es)
            if (sv == 1 or sv == -1) and ev and ev > 0 then
                local key = (kind == "item") and (tonumber(k) and floor(tonumber(k)) or k) or tostring(k)
                H.sentPushEntry(view, st, kind, key, sv, floor(ev), (nt and #nt > 0) and nt or nil)
            end
        end
    end
end

function H.sentReadTagList(view)
    local out = view._sentTagListBuf
    local catMap = view._sentCatMapBuf
    for k in pairs(catMap) do catMap[k] = nil end
    local st = view._sentScanState
    if not st then
        st = {}
        view._sentScanState = st
    end
    st.n = 0
    st.bearN = 0
    st.bullN = 0
    st.nextExp = nil
    st.now = H.sentNowSec()

    local mdl = H.top20Model()
    local gotFromModel = false
    if mdl and type(mdl.GetSentimentTags) == "function" then
        local ok, raw = pcall(mdl.GetSentimentTags, st.now)
        if ok and type(raw) == "table" then
            gotFromModel = true
            local entries = raw.entries
            if type(entries) == "table" and #entries > 0 then
                for i = 1, #entries do
                    local e = entries[i]
                    if type(e) == "table" then
                        local k = e.key or e.itemID or e.catKey
                        local kind = e.kind or (type(k) == "number" and "item" or "cat")
                        H.sentPushEntry(view, st, kind, k, tonumber(e.sign or e.val or e.v) or 0, tonumber(e.exp or e.expiresAt) or 0, e.note)
                    end
                end
            else
                local iMap = raw.items or raw.i
                local cMap = raw.cats or raw.c
                if type(iMap) == "table" or type(cMap) == "table" then
                    if type(iMap) == "table" then
                        for k, v in pairs(iMap) do
                            if type(v) == "table" then
                                H.sentPushEntry(view, st, "item", tonumber(k) or k, tonumber(v.sign or v.val or v.v) or 0, tonumber(v.exp or v.expiresAt) or 0, v.note)
                            end
                        end
                    end
                    if type(cMap) == "table" then
                        for k, v in pairs(cMap) do
                            if type(v) == "table" then
                                H.sentPushEntry(view, st, "cat", tostring(k), tonumber(v.sign or v.val or v.v) or 0, tonumber(v.exp or v.expiresAt) or 0, v.note)
                            end
                        end
                    end
                else
                    for k, v in pairs(raw) do
                        if type(v) == "table" then
                            local s = tonumber(v.sign or v.val or v.v) or 0
                            local e = tonumber(v.exp or v.expiresAt) or 0
                            local nt = v.note
                            local nk = tonumber(k)
                            if type(k) == "string" and k:sub(1, 4) == "cat:" then
                                H.sentPushEntry(view, st, "cat", k:sub(5), s, e, nt)
                            elseif nk then
                                H.sentPushEntry(view, st, "item", floor(nk), s, e, nt)
                            elseif type(k) == "string" and C.SENT_PRESET_LABELS[k] then
                                H.sentPushEntry(view, st, "cat", k, s, e, nt)
                            end
                        end
                    end
                end
            end
        end
    end

    if not gotFromModel then
        local db = _G.MerchantMasterDB
        local root = (type(db) == "table" and type(db.gfSentiment) == "table") and db.gfSentiment or nil
        if root then
            H.sentScanPacked(view, st, root.i, "item")
            H.sentScanPacked(view, st, root.c, "cat")
        end
    end

    local n = st.n
    for i = n + 1, #out do out[i] = nil end
    if n > 1 then
        tsort(out, H.sentTagCmp)
    end
    return out, n, st.bearN, st.bullN, st.nextExp
end

function H.sentApplyMutation(view, kind, keyOrId, sign, ttlDays, note)
    local mdl = H.top20Model()
    local ok, res, reason = false, false, nil
    local days = tonumber(ttlDays) or C.SENT_DEFAULT_TTL_DAYS
    if sign == 0 then
        if kind == "cat" and mdl and type(mdl.SetCategorySentiment) == "function" then
            ok, res, reason = pcall(mdl.SetCategorySentiment, keyOrId, 0)
        elseif kind == "item" and mdl and type(mdl.SetItemSentiment) == "function" then
            ok, res, reason = pcall(mdl.SetItemSentiment, keyOrId, 0)
        elseif mdl and type(mdl.ClearSentimentTag) == "function" then
            ok, res, reason = pcall(mdl.ClearSentimentTag, kind, keyOrId)
        elseif mdl and type(mdl.SetSentimentTag) == "function" then
            ok, res, reason = pcall(mdl.SetSentimentTag, kind, keyOrId, 0, days, nil)
        end
    else
        if kind == "cat" and mdl and type(mdl.SetCategorySentiment) == "function" then
            ok, res, reason = pcall(mdl.SetCategorySentiment, keyOrId, sign, days, note)
        elseif kind == "item" and mdl and type(mdl.SetItemSentiment) == "function" then
            ok, res, reason = pcall(mdl.SetItemSentiment, keyOrId, sign, days, note)
        elseif mdl and type(mdl.SetSentimentTag) == "function" then
            ok, res, reason = pcall(mdl.SetSentimentTag, kind, keyOrId, sign, days, note)
        end
    end
    if not ok then
        view._sentStatusMsg = "Sentiment engine unavailable"
        return false
    end
    if res == false and reason == "cap_reached" then
        view._sentStatusMsg = "Cap reached (50/50) -- clear old tags"
        H.refreshSentimentPopover(view)
        return false
    end
    view._sentStatusMsg = nil
    view._sentBtnSynced = false
    view._isDirectSnap = false
    view._dirty = true
    if mdl and type(mdl.Invalidate) == "function" then pcall(mdl.Invalidate) end
    view:Render()
    H.refreshSentimentPopover(view)
    return true
end

function H.sentClearAll(view)
    local mdl = H.top20Model()
    if mdl and type(mdl.ClearAllSentiment) == "function" then
        pcall(mdl.ClearAllSentiment)
    elseif mdl and type(mdl.ClearSentimentTag) == "function" then
        pcall(mdl.ClearSentimentTag, nil)
    elseif type(_G.MerchantMasterDB) == "table" then
        _G.MerchantMasterDB.gfSentiment = nil
    end
    view._sentStatusMsg = nil
    view._sentBtnSynced = false
    view._sentScrollOff = 0
    view._isDirectSnap = false
    view._dirty = true
    if mdl and type(mdl.Invalidate) == "function" then pcall(mdl.Invalidate) end
    view:Render()
    H.refreshSentimentPopover(view)
end

function H.paintNewsBtn(view, cnt, bearN, bullN, nextExp)
    local btn = view and view._newsBtn
    if not btn then return end
    local mdl = H.top20Model()
    local curRev = (mdl and type(mdl.GetSentimentRev) == "function" and tonumber(mdl.GetSentimentRev())) or -1
    local db = _G.MerchantMasterDB
    view._sentBtnRev = curRev
    view._sentBtnDbRef = (type(db) == "table") and db.gfSentiment or nil
    view._sentBtnNextExp = nextExp
    view._sentBtnSynced = true
    view._sentActiveCount = cnt
    view._sentBearCount = bearN
    view._sentBullCount = bullN
    if cnt <= 0 then
        btn._txt:SetText("News")
        H.setSurfaceColor(btn._bg, C.COLORS.chipIdle)
        H.setSurfaceColor(btn._brd, C.COLORS.sentNeuBrd)
        H.setSurfaceShown(btn._brd, true)
        H.setTextColor(btn._txt, C.COLORS.textSecondary)
    elseif bearN > 0 then
        btn._txt:SetText(format("News (%d)", cnt))
        H.setSurfaceColor(btn._bg, C.COLORS.sentNegBg)
        H.setSurfaceColor(btn._brd, C.COLORS.sentNegBrd)
        H.setSurfaceShown(btn._brd, true)
        H.setTextColor(btn._txt, C.COLORS.textRoseLight)
    else
        btn._txt:SetText(format("News (%d)", cnt))
        H.setSurfaceColor(btn._bg, C.COLORS.sentPosBg)
        H.setSurfaceColor(btn._brd, C.COLORS.sentPosBrd)
        H.setSurfaceShown(btn._brd, true)
        H.setTextColor(btn._txt, C.COLORS.textMint)
    end
end

function H.syncNewsBtnVisuals(view, force)
    local btn = view and view._newsBtn
    if not btn then return end
    local mdl = H.top20Model()
    local curRev = (mdl and type(mdl.GetSentimentRev) == "function" and tonumber(mdl.GetSentimentRev())) or -1
    local db = _G.MerchantMasterDB
    local curDbRef = (type(db) == "table") and db.gfSentiment or nil
    local now = H.sentNowSec()
    if (not force) and view._sentBtnSynced == true
        and view._sentBtnRev == curRev
        and view._sentBtnDbRef == curDbRef
        and (view._sentBtnNextExp == nil or now < view._sentBtnNextExp) then
        return
    end
    local _, cnt, bearN, bullN, nextExp = H.sentReadTagList(view)
    H.paintNewsBtn(view, cnt, bearN, bullN, nextExp)
end

function H.renderRowSentimentBadge(r, d, card, ia)
    local sp = r and r._sentPill
    local rp = r and r._riskPill
    local fullW = (card and card._nameW) or 100
    local col1W = (card and card._col1W) or 0
    local reservedW = 0

    local sentShown = false
    if sp then
        if d and col1W >= 145 then
            local sign = tonumber(d.sentimentSign)
            local src = d.sentimentSource
            if (sign == nil or sign == 0) and d.itemID then
                local mdl = H.top20Model()
                if mdl and type(mdl.ResolveItemSentiment) == "function" then
                    local ok, s, sr = pcall(mdl.ResolveItemSentiment, d.itemID)
                    if ok and tonumber(s) and tonumber(s) ~= 0 then
                        sign = tonumber(s)
                        src = sr
                    end
                end
            end
            if sign == 1 or sign == -1 then
                local isDirect = (src == "item" or src == "category" or d.sentimentDirect == true)
                local bg, brd, tc, lbl = H.sentBadgeStyle(sign, isDirect)
                if bg and lbl then
                    if sp._lastLbl ~= lbl or sp._lastBg ~= bg then
                        sp._lastLbl = lbl
                        sp._lastBg = bg
                        H.setSurfaceColor(sp._bg, bg)
                        H.setSurfaceColor(sp._brd, brd)
                        H.setSurfaceShown(sp._brd, true)
                        H.setTextColor(sp._txt, tc)
                        sp._txt:SetText(lbl)
                    end
                    sp:Show()
                    sentShown = true
                    reservedW = reservedW + C.SENT_PILL_W + 4
                end
            end
        end
        if not sentShown then
            sp:Hide()
        end
    end

    if rp then
        local minW = sentShown and 205 or 175
        local rTxt, rBg, rBrd, rCol = nil, nil, nil, nil
        if d and col1W >= minW then
            rTxt, rBg, rBrd, rCol = H.resolveRowRiskChip(d, ia)
        end
        if rTxt and rBg then
            if rp._lastTxt ~= rTxt or rp._lastBg ~= rBg then
                rp._lastTxt = rTxt
                rp._lastBg = rBg
                H.setSurfaceColor(rp._bg, rBg)
                H.setSurfaceColor(rp._brd, rBrd)
                H.setSurfaceShown(rp._brd, true)
                H.setTextColor(rp._txt, rCol)
                rp._txt:SetText(rTxt)
            end
            local rOffX = sentShown and (-(C.SENT_PILL_W + 7)) or -4
            if rp._lastOffX ~= rOffX or rp._lastCol1W ~= col1W then
                rp:ClearAllPoints()
                rp:SetPoint("RIGHT", r, "LEFT", col1W + rOffX, 0)
                rp._lastOffX = rOffX
                rp._lastCol1W = col1W
            end
            rp:Show()
            reservedW = reservedW + C.RISK_PILL_W + 4
        else
            rp:Hide()
        end
    end

    local targetNameW = max(44, fullW - reservedW)
    if r._lastNameW ~= targetNameW then
        r._lastNameW = targetNameW
        r._nameFs:SetWidth(targetNameW)
    end
end

function H.hideSentSearchDrop(view)
    local pop = view and view._sentPopover
    if pop and pop._searchDD then pop._searchDD:Hide() end
end

function H.closeSentimentPopover(view)
    if not view then return end
    H.hideSentSearchDrop(view)
    local pop = view._sentPopover
    if pop then
        if pop._itemBox and pop._itemBox.ClearFocus then pcall(pop._itemBox.ClearFocus, pop._itemBox) end
        if pop._noteBox and pop._noteBox.ClearFocus then pcall(pop._noteBox.ClearFocus, pop._noteBox) end
        pop:Hide()
    end
    if view._sentCatcher then view._sentCatcher:Hide() end
end

function H.syncSentimentFormVisuals(view)
    local pop = view and view._sentPopover
    if not pop then return end
    local curSign = view._sentDraftSign or -1
    for i = 1, 3 do
        local b = pop._segBtns[i]
        local isAct = (b._signVal == curSign)
        if isAct and curSign == -1 then
            H.setSurfaceColor(b._bg, C.COLORS.sentNegBg)
            H.setSurfaceColor(b._brd, C.COLORS.sentNegBrd)
            H.setTextColor(b._txt, C.COLORS.textRoseLight)
        elseif isAct and curSign == 1 then
            H.setSurfaceColor(b._bg, C.COLORS.sentPosBg)
            H.setSurfaceColor(b._brd, C.COLORS.sentPosBrd)
            H.setTextColor(b._txt, C.COLORS.textMint)
        elseif isAct then
            H.setSurfaceColor(b._bg, C.COLORS.chipHoverBg)
            H.setSurfaceColor(b._brd, C.COLORS.infoBright)
            H.setTextColor(b._txt, C.COLORS.textPrimary)
        else
            H.setSurfaceColor(b._bg, C.COLORS.chipIdle)
            H.setSurfaceColor(b._brd, C.COLORS.sentNeuBrd)
            H.setTextColor(b._txt, C.COLORS.textSecondary)
        end
    end
    local curTtl = view._sentDraftTtl or C.SENT_DEFAULT_TTL_DAYS
    for i = 1, #pop._ttlBtns do
        local b = pop._ttlBtns[i]
        if b._ttlDays == curTtl then
            H.setSurfaceColor(b._bg, C.COLORS.sentPropPosBg)
            H.setSurfaceColor(b._brd, C.COLORS.sentPropPosBrd)
            H.setTextColor(b._txt, C.COLORS.textSkyLight)
        else
            H.setSurfaceColor(b._bg, C.COLORS.chipIdle)
            H.setSurfaceColor(b._brd, C.COLORS.sentNeuBrd)
            H.setTextColor(b._txt, C.COLORS.textSecondary)
        end
    end
end

function H.refreshSentimentPopover(view)
    local pop = view and view._sentPopover
    if not pop then return end
    local list, cnt, bearN, bullN, nextExp = H.sentReadTagList(view)
    local catMap = view._sentCatMapBuf
    pop._countFs:SetText(format("%d/%d", cnt, C.SENT_MAX_TAGS))
    pop._activeLbl:SetText(format("ACTIVE TAGS (%d)", cnt))

    for i = 1, #pop._presetBtns do
        local b = pop._presetBtns[i]
        local s = catMap[b._presetKey] or 0
        if s == -1 then
            H.setSurfaceColor(b._bg, C.COLORS.sentNegBg)
            H.setSurfaceColor(b._brd, C.COLORS.sentNegBrd)
            H.setTextColor(b._txt, C.COLORS.textRoseLight)
            b._txt:SetText(b._presetLabel .. " -1")
        elseif s == 1 then
            H.setSurfaceColor(b._bg, C.COLORS.sentPosBg)
            H.setSurfaceColor(b._brd, C.COLORS.sentPosBrd)
            H.setTextColor(b._txt, C.COLORS.textMint)
            b._txt:SetText(b._presetLabel .. " +1")
        else
            H.setSurfaceColor(b._bg, C.COLORS.chipIdle)
            H.setSurfaceColor(b._brd, C.COLORS.sentNeuBrd)
            H.setTextColor(b._txt, C.COLORS.textSecondary)
            b._txt:SetText(b._presetLabel)
        end
    end

    H.syncSentimentFormVisuals(view)

    local maxOff = max(0, cnt - C.SENT_MAX_ACTIVE_ROWS)
    local off = H.clamp(view._sentScrollOff or 0, 0, maxOff)
    view._sentScrollOff = off
    local now = H.sentNowSec()

    if cnt <= 0 then
        for i = 1, C.SENT_MAX_ACTIVE_ROWS do pop._activeRows[i]:Hide() end
        pop._emptyFs:Show()
    else
        pop._emptyFs:Hide()
        for i = 1, C.SENT_MAX_ACTIVE_ROWS do
            local r = pop._activeRows[i]
            local e = list[i + off]
            if e then
                r._entryKind = e.kind
                r._entryKey = e.key
                local bg, brd, tc, lbl = H.sentBadgeStyle(e.sign, true)
                H.setSurfaceColor(r._badge._bg, bg)
                H.setSurfaceColor(r._badge._brd, brd)
                H.setTextColor(r._badge._txt, tc)
                r._badge._txt:SetText(lbl)
                local dispName = (e.kind == "cat")
                    and ((C.SENT_PRESET_LABELS[e.key] or tostring(e.key)) .. " (preset)")
                    or H.sentResolveItemName(e.key)
                if type(e.note) == "string" and e.note ~= "" then
                    dispName = dispName .. " -- " .. e.note
                end
                r._nameFs:SetText(dispName)
                r._ttlFs:SetText(H.fmtTtlRemaining(e.exp, now))
                r:Show()
            else
                r._entryKind = nil
                r._entryKey = nil
                r:Hide()
            end
        end
    end

    if view._sentStatusMsg and view._sentStatusMsg ~= "" then
        pop._footerFs:SetText(view._sentStatusMsg)
        H.setTextColor(pop._footerFs, C.COLORS.warnBright)
    elseif cnt > 0 then
        pop._footerFs:SetText(format("%d bearish, %d bullish | Auto-expires at TTL", bearN, bullN))
        H.setTextColor(pop._footerFs, C.COLORS.infoBright)
    else
        pop._footerFs:SetText(C.SENT_TIP_LINE)
        H.setTextColor(pop._footerFs, C.COLORS.textMuted)
    end
    H.paintNewsBtn(view, cnt, bearN, bullN, nextExp)
end

function H.openSentimentPopover(view, anchor)
    local pop = view and view._sentPopover
    if not pop then return end
    H.hideTooltip(view)
    H.closeLegendPopover(view)
    pop:ClearAllPoints()
    if anchor then
        pop:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
    else
        pop:SetPoint("CENTER", view.frame, "CENTER", 0, 0)
    end
    if pop.SetIgnoreParentAlpha then pop:SetIgnoreParentAlpha(true) end
    pop:SetAlpha(1)
    if view._sentCatcher then view._sentCatcher:Show() end
    pop:Show()
    H.refreshSentimentPopover(view)
end

function H.openSentimentPopoverForItem(view, itemID, itemName, anchor)
    if not view or not view._sentPopover then return end
    local id = tonumber(itemID)
    if not id then return end
    view._sentTargetId = floor(id)
    local nm = (type(itemName) == "string" and itemName ~= "") and itemName or H.sentResolveItemName(id)
    local pop = view._sentPopover
    if pop._itemBox then
        pop._suppressSearch = true
        pop._itemBox:SetText(format("%s (%d)", nm, floor(id)))
        pop._suppressSearch = false
        if pop._itemPlaceholder then pop._itemPlaceholder:Hide() end
    end
    H.hideSentSearchDrop(view)
    view._sentDraftSign = -1
    H.openSentimentPopover(view, anchor or view._newsBtn)
end

function H.newsBtnClick(btn)
    local view = btn and btn._view
    if not view or not view._sentPopover then return end
    if view._sentPopover:IsShown() then
        H.closeSentimentPopover(view)
    else
        H.openSentimentPopover(view, btn)
    end
end

function H.newsBtnEnter(btn)
    local view = btn and btn._view
    if not view then return end
    local _, cnt, bearN, bullN, nextExp = H.sentReadTagList(view)
    local rightTxt = (cnt > 0) and format("%d Active (%d/50)", cnt, C.SENT_MAX_TAGS) or "0 Active"
    local rightCol = (bearN > 0) and C.COLORS.textRoseLight or ((bullN > 0) and C.COLORS.textMint or C.COLORS.infoBright)
    local summary = (cnt > 0)
        and format("Active tags: %d bearish (-1), %d bullish (+1) | Next expiry: %s.", bearN, bullN, H.fmtTtlRemaining(nextExp, H.sentNowSec()))
        or "No active news tags. Click to tag items or presets (+1 / 0 / -1), or right-click any row."
    H.showDoubleTooltip(btn, "News & Patch Sentiment", rightTxt, rightCol, nil, 0, summary .. " " .. C.SENT_TIP_LINE)
end

function H.sentPresetClick(btn, mouseBtn)
    local view = btn and btn._view
    if not view or not btn._presetKey then return end
    H.sentReadTagList(view)
    local cur = view._sentCatMapBuf[btn._presetKey] or 0
    local nxt
    if mouseBtn == "RightButton" then
        if cur == 0 then nxt = 1 elseif cur == 1 then nxt = -1 else nxt = 0 end
    else
        if cur == 0 then nxt = -1 elseif cur == -1 then nxt = 1 else nxt = 0 end
    end
    H.sentApplyMutation(view, "cat", btn._presetKey, nxt, view._sentDraftTtl or C.SENT_DEFAULT_TTL_DAYS, nil)
end

function H.sentPresetEnter(btn)
    local view = btn and btn._view
    if not view then return end
    local full = C.SENT_PRESET_LABELS[btn._presetKey] or btn._presetLabel
    H.showDoubleTooltip(btn, full .. " Preset", "Click: 0 / -1 / +1", C.COLORS.infoBright, nil, 0,
        "Left-click cycles Neutral -> Bearish (-1) -> Bullish (+1). Right-click reverses. Propagates across recipes via 3-pass cost-share.")
end

function H.sentSegClick(btn)
    local view = btn and btn._view
    if not view then return end
    view._sentDraftSign = btn._signVal
    H.syncSentimentFormVisuals(view)
end

function H.sentTtlClick(btn)
    local view = btn and btn._view
    if not view then return end
    view._sentDraftTtl = btn._ttlDays
    H.syncSentimentFormVisuals(view)
end

function H.sentSearchTextChanged(box, isUser)
    local view = box and box._view
    local pop = view and view._sentPopover
    if not pop or pop._suppressSearch then return end
    local q = tostring(box:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if pop._itemPlaceholder then pop._itemPlaceholder:SetShown(q == "") end
    local asNum = tonumber(q)
    if asNum and asNum > 0 then
        view._sentTargetId = floor(asNum)
    elseif isUser then
        view._sentTargetId = nil
    end
    if not isUser or #q < 2 then
        H.hideSentSearchDrop(view)
        return
    end
    local mdl = ns.GoblinFinanceModel
    local res = nil
    if mdl and type(mdl.SearchSecurities) == "function" then
        local ok, list = pcall(mdl.SearchSecurities, q, C.SENT_MAX_SEARCH_ROWS)
        if ok and type(list) == "table" then res = list end
    end
    local n = (type(res) == "table") and min(#res, C.SENT_MAX_SEARCH_ROWS) or 0
    if n <= 0 then
        H.hideSentSearchDrop(view)
        return
    end
    for i = 1, C.SENT_MAX_SEARCH_ROWS do
        local sr = pop._searchRows[i]
        local rec = res[i]
        if rec and rec.itemID then
            sr._itemID = rec.itemID
            sr._itemName = tostring(rec.name or rec.sym or ("Item #" .. tostring(rec.itemID)))
            sr._txt:SetText(format("%s (#%d)", sr._itemName, floor(tonumber(rec.itemID) or 0)))
            sr:Show()
        else
            sr._itemID = nil
            sr:Hide()
        end
    end
    pop._searchDD:SetHeight(6 + n * 20)
    pop._searchDD:Show()
end

function H.sentSearchRowClick(btn)
    local view = btn and btn._view
    local pop = view and view._sentPopover
    if not pop or not btn._itemID then return end
    view._sentTargetId = floor(tonumber(btn._itemID) or 0)
    pop._suppressSearch = true
    pop._itemBox:SetText(format("%s (%d)", tostring(btn._itemName or ""), view._sentTargetId))
    pop._suppressSearch = false
    if pop._itemPlaceholder then pop._itemPlaceholder:Hide() end
    H.hideSentSearchDrop(view)
end

function H.sentApplyClick(btn)
    local view = btn and btn._view
    local pop = view and view._sentPopover
    if not pop then return end
    local id = tonumber(view._sentTargetId)
    if not id or id <= 0 then
        local raw = tostring(pop._itemBox:GetText() or "")
        local parsed = tonumber(raw:match("(%d+)"))
        if parsed and parsed > 0 then id = floor(parsed) end
    end
    if not id or id <= 0 then
        view._sentStatusMsg = "Pick an item or enter an item ID first"
        H.refreshSentimentPopover(view)
        return
    end
    local note = pop._noteBox and tostring(pop._noteBox:GetText() or "") or ""
    if note == "" then note = nil end
    H.sentApplyMutation(view, "item", floor(id), view._sentDraftSign or -1, view._sentDraftTtl or C.SENT_DEFAULT_TTL_DAYS, note)
    if pop._noteBox then pop._noteBox:SetText("") end
    if pop._notePlaceholder then pop._notePlaceholder:Show() end
end

function H.sentRemoveRowClick(btn)
    local row = btn and btn._row
    local view = row and row._view
    if not view or not row._entryKind or not row._entryKey then return end
    H.sentApplyMutation(view, row._entryKind, row._entryKey, 0, C.SENT_DEFAULT_TTL_DAYS, nil)
end

function H.sentActiveWheel(wrap, delta)
    local view = wrap and wrap._view
    if not view then return end
    local step = (tonumber(delta) or 0) > 0 and -1 or 1
    view._sentScrollOff = (view._sentScrollOff or 0) + step
    H.refreshSentimentPopover(view)
end

function H.sentPopKeyDown(pop, key)
    if key == "ESCAPE" then
        if pop.SetPropagateKeyboardInput and not (_G.InCombatLockdown and _G.InCombatLockdown()) then
            pcall(pop.SetPropagateKeyboardInput, pop, false)
        end
        H.closeSentimentPopover(pop._view)
    elseif pop.SetPropagateKeyboardInput and not (_G.InCombatLockdown and _G.InCombatLockdown()) then
        pcall(pop.SetPropagateKeyboardInput, pop, true)
    end
end

function H.closeLegendPopover(view)
    if not view then return end
    if view._legendPopover then view._legendPopover:Hide() end
    if view._legendCatcher then view._legendCatcher:Hide() end
end

function H.legendPopKeyDown(self, key)
    if key == "ESCAPE" then
        if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, false) end
        H.closeLegendPopover(self._view)
    elseif self.SetPropagateKeyboardInput then
        pcall(self.SetPropagateKeyboardInput, self, true)
    end
end

function H.openLegendPopover(view, anchor)
    local pop = view and view._legendPopover
    if not pop then return end
    H.hideTooltip(view)
    H.closeSentimentPopover(view)
    pop:ClearAllPoints()
    if anchor then
        pop:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
    else
        pop:SetPoint("CENTER", view.frame, "CENTER", 0, 0)
    end
    if pop.SetIgnoreParentAlpha then pop:SetIgnoreParentAlpha(true) end
    pop:SetAlpha(1)
    if view._legendCatcher then view._legendCatcher:Show() end
    pop:Show()
end

function H.legendBtnClick(btn)
    local view = btn and btn._view
    if not view or not view._legendPopover then return end
    if view._legendPopover:IsShown() then
        H.closeLegendPopover(view)
    else
        H.openLegendPopover(view, btn)
    end
end

function H.legendBtnEnter(btn)
    H.showDoubleTooltip(btn, "Action, Moat & Risk Legend", "1-Screen Guide", C.COLORS.infoBright, nil, 0,
        "Click to open the plain-English guide to CRAFT/FLIP/BUY <MAT action chips, M0-M3 Recipe Moat tags, and priority risk warnings.")
end

function H.buildLegendPopover(view)
    local catcher = CreateFrame("Button", nil, _G.UIParent or view.frame)
    catcher:SetAllPoints(_G.UIParent or view.frame)
    if catcher.SetFrameStrata then catcher:SetFrameStrata("FULLSCREEN_DIALOG") end
    if catcher.SetFrameLevel then catcher:SetFrameLevel(1) end
    catcher._view = view
    catcher:SetScript("OnClick", function(self) H.closeLegendPopover(self._view) end)
    catcher:Hide()

    local pop = H.createCardFrame(_G.UIParent or view.frame, C.COLORS.sentPopover, C.COLORS.sentNeuBrd, 6)
    pop:SetSize(C.LEGEND_POP_W, C.LEGEND_POP_H)
    if pop.SetFrameStrata then pop:SetFrameStrata("FULLSCREEN_DIALOG") end
    if pop.SetFrameLevel then pop:SetFrameLevel(32) end
    if pop.SetClampedToScreen then pop:SetClampedToScreen(true) end
    if pop.SetIgnoreParentAlpha then pop:SetIgnoreParentAlpha(true) end
    if pop.EnableMouse then pop:EnableMouse(true) end
    if pop.EnableKeyboard then pop:EnableKeyboard(true) end
    pop._view = view
    pop:SetScript("OnKeyDown", H.legendPopKeyDown)

    local hdrSep = H.mkSolid(pop, C.COLORS.border, "ARTWORK", 1)
    hdrSep:SetPoint("TOPLEFT", pop, "TOPLEFT", 1, -26)
    hdrSep:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -1, -26)
    hdrSep:SetHeight(1)

    local ttlFs = H.mkFS(pop, 9, "bold", "LEFT", C.COLORS.textPrimary)
    ttlFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 10, -7)
    ttlFs:SetText("ACTION, MOAT & RISK LEGEND")

    local clsBtn = CreateFrame("Button", nil, pop)
    clsBtn:SetSize(22, 18)
    clsBtn:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -8, -4)
    H.zeroPush(clsBtn)
    clsBtn._bg, clsBtn._brd = H.createPillSurface(clsBtn, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
    clsBtn._txt = H.mkFS(clsBtn, 8, "bold", "CENTER", C.COLORS.textPrimary)
    clsBtn._txt:SetAllPoints(clsBtn)
    clsBtn._txt:SetText("X")
    clsBtn._view = view
    clsBtn:SetScript("OnClick", function(self) H.closeLegendPopover(self._view) end)

    local BS = ns.BadgeSpec
    local lines = (BS and type(BS.BuildLegendLines) == "function") and BS.BuildLegendLines() or C.EMPTY_TBL
    pop._lineWidgets = {}
    local yOff = 32
    for i = 1, #lines do
        local ln = lines[i]
        if ln.kind == "section" then
            if i > 1 then yOff = yOff + 4 end
            local sfs = H.mkFS(pop, 7.5, "bold", "LEFT", C.COLORS.infoBright)
            sfs:SetPoint("TOPLEFT", pop, "TOPLEFT", 10, -yOff)
            sfs:SetWidth(C.LEGEND_POP_W - 20)
            sfs:SetText(ln.text or "")
            pop._lineWidgets[#pop._lineWidgets + 1] = sfs
            yOff = yOff + 13
        elseif ln.kind == "entry" then
            local pal = BS and BS.GetPalette(ln.tone, false) or nil
            local tagCol = (pal and pal.txt) or C.COLORS.textPrimary
            local tfs = H.mkFS(pop, 7.5, "bold", "LEFT", tagCol)
            tfs:SetPoint("TOPLEFT", pop, "TOPLEFT", 12, -yOff)
            tfs:SetWidth(74)
            tfs:SetText(ln.tag or "")
            local dfs = H.mkFS(pop, 7.5, "regular", "LEFT", C.COLORS.textPrimary)
            dfs:SetPoint("TOPLEFT", pop, "TOPLEFT", 88, -yOff)
            dfs:SetWidth(C.LEGEND_POP_W - 98)
            dfs:SetText(ln.desc or "")
            pop._lineWidgets[#pop._lineWidgets + 1] = tfs
            yOff = yOff + 12
        elseif ln.kind == "note" then
            yOff = yOff + 3
            local nfs = H.mkFS(pop, 7, "regular", "LEFT", C.COLORS.textMuted)
            nfs:SetPoint("TOPLEFT", pop, "TOPLEFT", 10, -yOff)
            nfs:SetWidth(C.LEGEND_POP_W - 20)
            if nfs.SetWordWrap then nfs:SetWordWrap(true) end
            nfs:SetText(ln.text or "")
            pop._lineWidgets[#pop._lineWidgets + 1] = nfs
            yOff = yOff + 22
        end
    end
    pop:SetHeight(max(C.LEGEND_POP_H, yOff + 8))
    pop:Hide()
    view._legendCatcher = catcher
    view._legendPopover = pop
end

function H.buildSentimentPopover(view)
    local catcher = CreateFrame("Button", nil, _G.UIParent or view.frame)
    catcher:SetAllPoints(_G.UIParent or view.frame)
    if catcher.SetFrameStrata then catcher:SetFrameStrata("FULLSCREEN_DIALOG") end
    if catcher.SetFrameLevel then catcher:SetFrameLevel(1) end
    catcher._view = view
    catcher:SetScript("OnClick", function(self) H.closeSentimentPopover(self._view) end)
    catcher:Hide()

    local pop = H.createCardFrame(_G.UIParent or view.frame, C.COLORS.sentPopover, C.COLORS.sentNeuBrd, 6)
    pop:SetSize(C.SENT_POP_W, C.SENT_POP_H)
    if pop.SetFrameStrata then pop:SetFrameStrata("FULLSCREEN_DIALOG") end
    if pop.SetFrameLevel then pop:SetFrameLevel(30) end
    if pop.SetClampedToScreen then pop:SetClampedToScreen(true) end
    if pop.SetIgnoreParentAlpha then pop:SetIgnoreParentAlpha(true) end
    if pop.EnableMouse then pop:EnableMouse(true) end
    if pop.EnableKeyboard then pop:EnableKeyboard(true) end
    pop._view = view
    pop:SetScript("OnKeyDown", H.sentPopKeyDown)

    -- Header (28px)
    local hdrSep = H.mkSolid(pop, C.COLORS.border, "ARTWORK", 1)
    hdrSep:SetPoint("TOPLEFT", pop, "TOPLEFT", 1, -28)
    hdrSep:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -1, -28)
    hdrSep:SetHeight(1)

    local ttlFs = H.mkFS(pop, 9, "bold", "LEFT", C.COLORS.textPrimary)
    ttlFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -7)
    ttlFs:SetText("NEWS & PATCH SENTIMENT")

    local cntFs = H.mkFS(pop, 8, "semibold", "RIGHT", C.COLORS.textMuted)
    cntFs:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -102, -8)
    cntFs:SetText("0/50")
    pop._countFs = cntFs

    local clrBtn = CreateFrame("Button", nil, pop)
    clrBtn:SetSize(60, 18)
    clrBtn:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -34, -5)
    H.zeroPush(clrBtn)
    clrBtn._bg, clrBtn._brd = H.createPillSurface(clrBtn, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
    clrBtn._txt = H.mkFS(clrBtn, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
    clrBtn._txt:SetAllPoints(clrBtn)
    clrBtn._txt:SetText("Clear All")
    clrBtn._view = view
    clrBtn:SetScript("OnClick", function(self) H.sentClearAll(self._view) end)

    local clsBtn = CreateFrame("Button", nil, pop)
    clsBtn:SetSize(22, 18)
    clsBtn:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -8, -5)
    H.zeroPush(clsBtn)
    clsBtn._bg, clsBtn._brd = H.createPillSurface(clsBtn, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
    clsBtn._txt = H.mkFS(clsBtn, 8, "bold", "CENTER", C.COLORS.textPrimary)
    clsBtn._txt:SetAllPoints(clsBtn)
    clsBtn._txt:SetText("X")
    clsBtn._view = view
    clsBtn:SetScript("OnClick", function(self) H.closeSentimentPopover(self._view) end)

    -- Section 1: 2x5 Quick Presets (68px)
    local pLbl = H.mkFS(pop, 7.5, "bold", "LEFT", C.COLORS.textSecondary)
    pLbl:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -34)
    pLbl:SetText("QUICK PRESETS (Click: 0 -> -1 -> +1)")

    pop._presetBtns = {}
    for i = 1, #C.SENT_PRESETS do
        local pr = C.SENT_PRESETS[i]
        local col = (i - 1) % 5
        local row = floor((i - 1) / 5)
        local b = CreateFrame("Button", nil, pop)
        if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        H.zeroPush(b)
        b:SetSize(62, 22)
        b:SetPoint("TOPLEFT", pop, "TOPLEFT", 8 + col * 67, -48 - row * 26)
        b._bg, b._brd = H.createPillSurface(b, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
        b._txt = H.mkFS(b, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        b._txt:SetAllPoints(b)
        b._txt:SetText(pr.label)
        b._view = view
        b._presetKey = pr.key
        b._presetLabel = pr.label
        b:SetScript("OnClick", H.sentPresetClick)
        b:SetScript("OnEnter", H.sentPresetEnter)
        b:SetScript("OnLeave", H.hideTooltip)
        pop._presetBtns[i] = b
    end

    -- Section 2: Item Tag Editor (92px)
    local sep1 = H.mkSolid(pop, C.COLORS.border, "ARTWORK", 1)
    sep1:SetPoint("TOPLEFT", pop, "TOPLEFT", 1, -102)
    sep1:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -1, -102)
    sep1:SetHeight(1)

    local iLbl = H.mkFS(pop, 7.5, "bold", "LEFT", C.COLORS.textSecondary)
    iLbl:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -108)
    iLbl:SetText("ITEM TAG (or Right-Click any Top 20 row)")

    local itemWrap = CreateFrame("Frame", nil, pop)
    itemWrap:SetSize(332, 22)
    itemWrap:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -122)
    H.createPillSurface(itemWrap, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)

    local itemBox = CreateFrame("EditBox", nil, itemWrap)
    itemBox:SetPoint("TOPLEFT", itemWrap, "TOPLEFT", 6, -2)
    itemBox:SetPoint("BOTTOMRIGHT", itemWrap, "BOTTOMRIGHT", -6, 2)
    if itemBox.SetAutoFocus then itemBox:SetAutoFocus(false) end
    H.applyFont(itemBox, 8.5, "regular")
    H.setTextColor(itemBox, C.COLORS.textPrimary)
    itemBox._view = view
    itemBox:SetScript("OnTextChanged", H.sentSearchTextChanged)
    itemBox:SetScript("OnEscapePressed", function(self) self:ClearFocus(); H.hideSentSearchDrop(self._view) end)
    pop._itemBox = itemBox

    local itemPh = H.mkFS(itemWrap, 8, "regular", "LEFT", C.COLORS.textMuted)
    itemPh:SetPoint("LEFT", itemWrap, "LEFT", 6, 0)
    itemPh:SetText("Item name or ID (e.g. Demonsage)...")
    pop._itemPlaceholder = itemPh

    -- Segmented [-1 Bear] [0 Clear] [+1 Bull] + 4 TTL chips [3d][7d][14d][30d]
    local segSpecs = { { -1, "-1 Bear" }, { 0, "0 Clear" }, { 1, "+1 Bull" } }
    pop._segBtns = {}
    for i = 1, 3 do
        local b = CreateFrame("Button", nil, pop)
        H.zeroPush(b)
        b:SetSize(56, 20)
        b:SetPoint("TOPLEFT", pop, "TOPLEFT", 8 + (i - 1) * 60, -148)
        b._bg, b._brd = H.createPillSurface(b, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
        b._txt = H.mkFS(b, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        b._txt:SetAllPoints(b)
        b._txt:SetText(segSpecs[i][2])
        b._view = view
        b._signVal = segSpecs[i][1]
        b:SetScript("OnClick", H.sentSegClick)
        pop._segBtns[i] = b
    end

    pop._ttlBtns = {}
    for i = 1, #C.SENT_TTL_DAYS do
        local dVal = C.SENT_TTL_DAYS[i]
        local b = CreateFrame("Button", nil, pop)
        H.zeroPush(b)
        b:SetSize(34, 20)
        b:SetPoint("TOPLEFT", pop, "TOPLEFT", 194 + (i - 1) * 37, -148)
        b._bg, b._brd = H.createPillSurface(b, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
        b._txt = H.mkFS(b, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        b._txt:SetAllPoints(b)
        b._txt:SetText(format("%dd", dVal))
        b._view = view
        b._ttlDays = dVal
        b:SetScript("OnClick", H.sentTtlClick)
        pop._ttlBtns[i] = b
    end

    -- Note EditBox + Apply CTA
    local noteWrap = CreateFrame("Frame", nil, pop)
    noteWrap:SetSize(262, 20)
    noteWrap:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -172)
    H.createPillSurface(noteWrap, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)

    local noteBox = CreateFrame("EditBox", nil, noteWrap)
    noteBox:SetPoint("TOPLEFT", noteWrap, "TOPLEFT", 6, -1)
    noteBox:SetPoint("BOTTOMRIGHT", noteWrap, "BOTTOMRIGHT", -6, 1)
    if noteBox.SetAutoFocus then noteBox:SetAutoFocus(false) end
    if noteBox.SetMaxLetters then noteBox:SetMaxLetters(32) end
    H.applyFont(noteBox, 8, "regular")
    H.setTextColor(noteBox, C.COLORS.textPrimary)
    noteBox._view = view
    noteBox:SetScript("OnTextChanged", function(self)
        local p = self._view and self._view._sentPopover
        if p and p._notePlaceholder then p._notePlaceholder:SetShown((self:GetText() or "") == "") end
    end)
    noteBox:SetScript("OnEnterPressed", function(self) self:ClearFocus(); H.sentApplyClick(self) end)
    noteBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    pop._noteBox = noteBox

    local notePh = H.mkFS(noteWrap, 8, "regular", "LEFT", C.COLORS.textMuted)
    notePh:SetPoint("LEFT", noteWrap, "LEFT", 6, 0)
    notePh:SetText("Note (optional, 32c max)")
    pop._notePlaceholder = notePh

    local applyBtn = CreateFrame("Button", nil, pop)
    H.zeroPush(applyBtn)
    applyBtn:SetSize(64, 20)
    applyBtn:SetPoint("TOPLEFT", pop, "TOPLEFT", 276, -172)
    applyBtn._bg, applyBtn._brd = H.createPillSurface(applyBtn, C.COLORS.sentPosBg, C.COLORS.sentPosBrd, "BACKGROUND", 2)
    applyBtn._txt = H.mkFS(applyBtn, 8, "bold", "CENTER", C.COLORS.textMint)
    applyBtn._txt:SetAllPoints(applyBtn)
    applyBtn._txt:SetText("Apply")
    applyBtn._view = view
    applyBtn:SetScript("OnClick", H.sentApplyClick)

    -- Section 3: Pooled Active Tags List (132px)
    local sep2 = H.mkSolid(pop, C.COLORS.border, "ARTWORK", 1)
    sep2:SetPoint("TOPLEFT", pop, "TOPLEFT", 1, -198)
    sep2:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -1, -198)
    sep2:SetHeight(1)

    local aLbl = H.mkFS(pop, 7.5, "bold", "LEFT", C.COLORS.textSecondary)
    aLbl:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -203)
    aLbl:SetText("ACTIVE TAGS (0)")
    pop._activeLbl = aLbl

    local listWrap = CreateFrame("Frame", nil, pop)
    listWrap:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -216)
    listWrap:SetSize(332, 110)
    if listWrap.EnableMouseWheel then listWrap:EnableMouseWheel(true) end
    listWrap._view = view
    listWrap:SetScript("OnMouseWheel", H.sentActiveWheel)

    pop._activeRows = {}
    for i = 1, C.SENT_MAX_ACTIVE_ROWS do
        local r = CreateFrame("Frame", nil, listWrap)
        r:SetSize(332, 22)
        r:SetPoint("TOPLEFT", listWrap, "TOPLEFT", 0, -(i - 1) * 22)
        r._view = view

        local bg = CreateFrame("Frame", nil, r)
        bg:SetSize(26, 15)
        bg:SetPoint("LEFT", r, "LEFT", 0, 0)
        bg._bg, bg._brd = H.createPillSurface(bg, C.COLORS.sentNegBg, C.COLORS.sentNegBrd, "BACKGROUND", 2)
        bg._txt = H.mkFS(bg, 7.5, "bold", "CENTER", C.COLORS.textRoseLight)
        bg._txt:SetAllPoints(bg)

        local nmFs = H.mkFS(r, 8.5, "semibold", "LEFT", C.COLORS.textPrimary)
        nmFs:SetPoint("LEFT", r, "LEFT", 32, 0)
        nmFs:SetWidth(218)
        if nmFs.SetWordWrap then nmFs:SetWordWrap(false) end

        local tFs = H.mkFS(r, 8, "regular", "RIGHT", C.COLORS.textMuted)
        tFs:SetPoint("RIGHT", r, "RIGHT", -24, 0)
        tFs:SetWidth(54)

        local rmBtn = CreateFrame("Button", nil, r)
        H.zeroPush(rmBtn)
        rmBtn:SetSize(18, 16)
        rmBtn:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        rmBtn._bg, rmBtn._brd = H.createPillSurface(rmBtn, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
        rmBtn._txt = H.mkFS(rmBtn, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        rmBtn._txt:SetAllPoints(rmBtn)
        rmBtn._txt:SetText("x")
        rmBtn._row = r
        rmBtn:SetScript("OnClick", H.sentRemoveRowClick)

        r._badge = bg
        r._nameFs = nmFs
        r._ttlFs = tFs
        r:Hide()
        pop._activeRows[i] = r
    end

    local empFs = H.mkFS(listWrap, 8.5, "regular", "CENTER", C.COLORS.textMuted)
    empFs:SetAllPoints(listWrap)
    if empFs.SetWordWrap then empFs:SetWordWrap(true) end
    empFs:SetText("No active news tags. Click a preset above or right-click any Top 20 row.")
    pop._emptyFs = empFs

    -- Footer (20px)
    local ftSep = H.mkSolid(pop, C.COLORS.border, "ARTWORK", 1)
    ftSep:SetPoint("BOTTOMLEFT", pop, "BOTTOMLEFT", 1, 20)
    ftSep:SetPoint("BOTTOMRIGHT", pop, "BOTTOMRIGHT", -1, 20)
    ftSep:SetHeight(1)

    local ftFs = H.mkFS(pop, 7.5, "regular", "LEFT", C.COLORS.textMuted)
    ftFs:SetPoint("BOTTOMLEFT", pop, "BOTTOMLEFT", 8, 4)
    ftFs:SetPoint("BOTTOMRIGHT", pop, "BOTTOMRIGHT", -8, 4)
    if ftFs.SetWordWrap then ftFs:SetWordWrap(false) end
    ftFs:SetText(C.SENT_TIP_LINE)
    pop._footerFs = ftFs

    -- Pre-allocated 5-row Search Suggestion Overlay (zero OnUpdate, zero runtime alloc)
    local sdd = H.createCardFrame(pop, C.COLORS.panelHdr, C.COLORS.sentNeuBrd, 4)
    sdd:SetPoint("TOPLEFT", itemWrap, "BOTTOMLEFT", 0, -2)
    sdd:SetSize(332, 106)
    if sdd.SetFrameLevel then sdd:SetFrameLevel(40) end
    pop._searchDD = sdd
    pop._searchRows = {}
    for i = 1, C.SENT_MAX_SEARCH_ROWS do
        local sr = CreateFrame("Button", nil, sdd)
        H.zeroPush(sr)
        sr:SetSize(324, 20)
        sr:SetPoint("TOPLEFT", sdd, "TOPLEFT", 4, -3 - (i - 1) * 20)
        sr._txt = H.mkFS(sr, 8, "semibold", "LEFT", C.COLORS.textPrimary)
        sr._txt:SetAllPoints(sr)
        sr._view = view
        sr:SetScript("OnClick", H.sentSearchRowClick)
        sr:Hide()
        pop._searchRows[i] = sr
    end
    sdd:Hide()
    pop:Hide()

    view._sentCatcher = catcher
    view._sentPopover = pop
end

function H.resolveRowIcon(r)
    if type(r) ~= "table" then return C.DEFAULT_ICON end
    if r.icon and r.icon ~= "" and r.icon ~= 0 then
        return r.icon
    end
    local id = tonumber(r.itemID)
    if id then
        local meta = ns.ITEMS and ns.ITEMS[id]
        if type(meta) == "table" and meta.icon and meta.icon ~= "" and meta.icon ~= 0 then
            return meta.icon
        end
        local gf = ns.GoblinFinanceModel
        local th = gf and gf._top20Helpers
        if th and type(th.resolveItemIcon) == "function" then
            local ok, ic = pcall(th.resolveItemIcon, id)
            if ok and ic and ic ~= "" and ic ~= 0 then
                return ic
            end
        end
    end
    if ns.QUESTION_ICON and ns.QUESTION_ICON ~= "" then
        return ns.QUESTION_ICON
    end
    return C.DEFAULT_ICON
end

function H.buyTieBreak(a, b)
    local sa = tonumber(a.score) or 0
    local sb = tonumber(b.score) or 0
    if sa ~= sa then sa = 0 end
    if sb ~= sb then sb = 0 end
    if sa ~= sb then
        return sa > sb
    end
    local ta = H.buyTurnover(a)
    local tb = H.buyTurnover(b)
    if ta ~= ta then ta = 0 end
    if tb ~= tb then tb = 0 end
    if ta ~= tb then
        return ta > tb
    end
    local ida = tonumber(a.itemID) or 0
    local idb = tonumber(b.itemID) or 0
    if ida ~= ida then ida = 0 end
    if idb ~= idb then idb = 0 end
    if ida ~= idb then
        return ida < idb
    end
    return tostring(a.name or ""):lower() < tostring(b.name or ""):lower()
end

function H.sellTieBreak(a, b)
    local sa = tonumber(a.score) or 0
    local sb = tonumber(b.score) or 0
    if sa ~= sa then sa = 0 end
    if sb ~= sb then sb = 0 end
    if sa ~= sb then
        return sa > sb
    end
    local na = H.sellNetPay(a)
    local nb = H.sellNetPay(b)
    if na ~= na then na = 0 end
    if nb ~= nb then nb = 0 end
    if na ~= nb then
        return na > nb
    end
    local ida = tonumber(a.itemID) or 0
    local idb = tonumber(b.itemID) or 0
    if ida ~= ida then ida = 0 end
    if idb ~= idb then idb = 0 end
    if ida ~= idb then
        return ida < idb
    end
    return tostring(a.name or ""):lower() < tostring(b.name or ""):lower()
end

function H.cmpNullableNum(va, vb, sd, a, b, tieFn)
    if va ~= nil and va ~= va then va = nil end
    if vb ~= nil and vb ~= vb then vb = nil end
    if va == nil and vb == nil then
        return tieFn(a, b)
    elseif va == nil then
        return false
    elseif vb == nil then
        return true
    end
    if va == vb then
        return tieFn(a, b)
    end
    if sd == 1 then
        return va < vb
    else
        return va > vb
    end
end

function H.buySortCmp(a, b)
    local sk = H._sortKey or "score"
    local sd = H._sortDir or -1
    if sk == "name" then
        local va = tostring(a.name or ""):lower()
        local vb = tostring(b.name or ""):lower()
        if va == vb then
            return H.buyTieBreak(a, b)
        end
        if sd == 1 then
            return va < vb
        else
            return va > vb
        end
    elseif sk == "spot" then
        return H.cmpNullableNum(H.buySpot(a), H.buySpot(b), sd, a, b, H.buyTieBreak)
    elseif sk == "vs7d" then
        return H.cmpNullableNum(H.buyVs7d(a), H.buyVs7d(b), sd, a, b, H.buyTieBreak)
    elseif sk == "flow" then
        return H.cmpNullableNum(H.buyFlow(a), H.buyFlow(b), sd, a, b, H.buyTieBreak)
    elseif sk == "turnover" then
        return H.cmpNullableNum(H.buyTurnover(a), H.buyTurnover(b), sd, a, b, H.buyTieBreak)
    elseif sk == "edge" then
        local ra = H.buyEdgeRank(a)
        local rb = H.buyEdgeRank(b)
        if ra ~= rb then
            if sd == 1 then
                return ra < rb
            else
                return ra > rb
            end
        end
        return H.cmpNullableNum(tonumber(a.score), tonumber(b.score), sd, a, b, H.buyTieBreak)
    elseif sk == "invGrade" then
        local ga = (type(a.invAlpha) == "table" and tonumber(a.invAlpha.gradeRank)) or 0
        local gb = (type(b.invAlpha) == "table" and tonumber(b.invAlpha.gradeRank)) or 0
        if ga ~= gb then
            if sd == 1 then return ga < gb else return ga > gb end
        end
        return H.buyTieBreak(a, b)
    elseif sk == "invBuy" then
        local va = (type(a.invAlpha) == "table" and tonumber(a.invAlpha.buyAtG)) or nil
        local vb = (type(b.invAlpha) == "table" and tonumber(b.invAlpha.buyAtG)) or nil
        return H.cmpNullableNum(va, vb, sd, a, b, H.buyTieBreak)
    elseif sk == "invSell" then
        local va = (type(a.invAlpha) == "table" and tonumber(a.invAlpha.sellAtG)) or nil
        local vb = (type(b.invAlpha) == "table" and tonumber(b.invAlpha.sellAtG)) or nil
        return H.cmpNullableNum(va, vb, sd, a, b, H.buyTieBreak)
    elseif sk == "invQtyHold" then
        local va = (type(a.invAlpha) == "table" and tonumber(a.invAlpha.maxQty)) or nil
        local vb = (type(b.invAlpha) == "table" and tonumber(b.invAlpha.maxQty)) or nil
        return H.cmpNullableNum(va, vb, sd, a, b, H.buyTieBreak)
    elseif sk == "invOddsNet" then
        local va = (type(a.invAlpha) == "table" and tonumber(a.invAlpha.netProfitG)) or nil
        local vb = (type(b.invAlpha) == "table" and tonumber(b.invAlpha.netProfitG)) or nil
        return H.cmpNullableNum(va, vb, sd, a, b, H.buyTieBreak)
    elseif sk == "score" and H._provenOnly == true and type(a.invAlpha) == "table" and type(b.invAlpha) == "table" then
        local ka = (a.invAlpha.kind == "Craft") and 1 or 0
        local kb = (b.invAlpha.kind == "Craft") and 1 or 0
        if ka ~= kb then
            if sd == 1 then return ka < kb else return ka > kb end
        end
        local ga = tonumber(a.invAlpha.gradeRank) or 0
        local gb = tonumber(b.invAlpha.gradeRank) or 0
        if ga ~= gb then
            if sd == 1 then return ga < gb else return ga > gb end
        end
        local ra = tonumber(a.invAlpha.rankGpd) or tonumber(a.invAlpha.evGpdSlot) or tonumber(a.invAlpha.evGph)
        local rb = tonumber(b.invAlpha.rankGpd) or tonumber(b.invAlpha.evGpdSlot) or tonumber(b.invAlpha.evGph)
        if ra ~= rb then
            return H.cmpNullableNum(ra, rb, sd, a, b, H.buyTieBreak)
        end
        local ea = tonumber(a.invAlpha.evGpdSlot) or tonumber(a.invAlpha.evGph)
        local eb = tonumber(b.invAlpha.evGpdSlot) or tonumber(b.invAlpha.evGph)
        return H.cmpNullableNum(ea, eb, sd, a, b, H.buyTieBreak)
    end
    return H.cmpNullableNum(tonumber(a.score), tonumber(b.score), sd, a, b, H.buyTieBreak)
end

function H.sellSortCmp(a, b)
    local sk = H._sortKey or "score"
    local sd = H._sortDir or -1
    if sk == "name" then
        local va = tostring(a.name or ""):lower()
        local vb = tostring(b.name or ""):lower()
        if va == vb then
            return H.sellTieBreak(a, b)
        end
        if sd == 1 then
            return va < vb
        else
            return va > vb
        end
    elseif sk == "qty" then
        return H.cmpNullableNum(H.sellQty(a), H.sellQty(b), sd, a, b, H.sellTieBreak)
    elseif sk == "spot" then
        return H.cmpNullableNum(H.sellSpot(a), H.sellSpot(b), sd, a, b, H.sellTieBreak)
    elseif sk == "vs7d" then
        return H.cmpNullableNum(H.sellVs7d(a), H.sellVs7d(b), sd, a, b, H.sellTieBreak)
    elseif sk == "netVal" then
        return H.cmpNullableNum(H.sellNetPay(a), H.sellNetPay(b), sd, a, b, H.sellTieBreak)
    elseif sk == "window" then
        local ra = H.sellWinRank(a)
        local rb = H.sellWinRank(b)
        if ra ~= rb then
            if sd == 1 then
                return ra < rb
            else
                return ra > rb
            end
        end
        return H.cmpNullableNum(tonumber(a.score), tonumber(b.score), sd, a, b, H.sellTieBreak)
    end
    return H.cmpNullableNum(tonumber(a.score), tonumber(b.score), sd, a, b, H.sellTieBreak)
end

---------------------------------------------------------------------------------------------------
-- 3. Tooltips, Hover, Click & Interaction Handlers (Zero Allocations, Zero Jargon)
---------------------------------------------------------------------------------------------------
function H.hideTooltip(ownerOrView)
    local tt = _G.GameTooltip
    if not tt or type(tt.Hide) ~= "function" then return end
    if type(ownerOrView) == "table" then
        local view = ownerOrView._view or (ownerOrView.frame and ownerOrView) or nil
        if view then
            local owned = view._tipOwner
            if owned == nil then
                if type(tt.GetOwner) == "function" then
                    local ok, curOwner = pcall(tt.GetOwner, tt)
                    if not ok or curOwner ~= ownerOrView then
                        return
                    end
                else
                    return
                end
            else
                if type(tt.GetOwner) == "function" then
                    local ok, curOwner = pcall(tt.GetOwner, tt)
                    if ok and curOwner ~= nil and curOwner ~= owned and curOwner ~= ownerOrView then
                        view._tipOwner = nil
                        return
                    end
                end
                view._tipOwner = nil
            end
        end
    end
    pcall(tt.Hide, tt)
end

function H.showDoubleTooltip(owner, title, rightText, rightCol, rows, nRows, footer)
    local tt = _G.GameTooltip
    if not tt or type(tt.SetOwner) ~= "function" then return end
    if type(owner) == "table" and owner._view then
        owner._view._tipOwner = owner
    end
    pcall(tt.SetOwner, tt, owner, "ANCHOR_RIGHT")
    if type(tt.ClearLines) == "function" then pcall(tt.ClearLines, tt) end
    local rc = rightCol or C.COLORS.textPrimary
    if rightText and type(tt.AddDoubleLine) == "function" then
        pcall(tt.AddDoubleLine, tt, tostring(title or ""), tostring(rightText),
            0.96, 0.98, 0.99, rc[1] or 1, rc[2] or 1, rc[3] or 1)
    elseif type(tt.AddLine) == "function" then
        pcall(tt.AddLine, tt, tostring(title or ""), 0.96, 0.98, 0.99)
    end
    local lim = nRows or 0
    if type(rows) == "table" and lim > 0 and type(tt.AddDoubleLine) == "function" then
        for i = 1, lim do
            local r = rows[i]
            if r then
                local vc = r[3] or C.COLORS.textPrimary
                pcall(tt.AddDoubleLine, tt, tostring(r[1] or ""), tostring(r[2] or ""),
                    0.58, 0.65, 0.75, vc[1] or 1, vc[2] or 1, vc[3] or 1)
            end
        end
    end
    if footer and footer ~= "" and type(tt.AddLine) == "function" then
        pcall(tt.AddLine, tt, " ", 0.5, 0.5, 0.5)
        pcall(tt.AddLine, tt, tostring(footer), 0.55, 0.64, 0.74, true)
    end
    if type(tt.Show) == "function" then pcall(tt.Show, tt) end
end

function H.showLinesTooltip(owner, title, rightText, rightCol, lines, footer)
    local tt = _G.GameTooltip
    if not tt or type(tt.SetOwner) ~= "function" then return end
    if type(owner) == "table" and owner._view then
        owner._view._tipOwner = owner
    end
    pcall(tt.SetOwner, tt, owner, "ANCHOR_RIGHT")
    if type(tt.ClearLines) == "function" then pcall(tt.ClearLines, tt) end
    local rc = rightCol or C.COLORS.textPrimary
    if rightText and type(tt.AddDoubleLine) == "function" then
        pcall(tt.AddDoubleLine, tt, tostring(title or ""), tostring(rightText),
            0.96, 0.98, 0.99, rc[1] or 1, rc[2] or 1, rc[3] or 1)
    elseif type(tt.AddLine) == "function" then
        pcall(tt.AddLine, tt, tostring(title or ""), 0.96, 0.98, 0.99)
    end
    if type(lines) == "table" and type(tt.AddLine) == "function" then
        for i = 1, #lines do
            local ln = lines[i]
            if type(ln) == "string" and ln ~= "" then
                pcall(tt.AddLine, tt, ln, 0.85, 0.90, 0.95, true)
            end
        end
    end
    if footer and footer ~= "" and type(tt.AddLine) == "function" then
        pcall(tt.AddLine, tt, " ", 0.5, 0.5, 0.5)
        pcall(tt.AddLine, tt, tostring(footer), 0.55, 0.64, 0.74, true)
    end
    if type(tt.Show) == "function" then pcall(tt.Show, tt) end
end

function H.openDeepDive(view, row)
    if not view or type(row) ~= "table" then return end
    local target = row.itemID or row.sym
    if not target then return end
    local cb = view.opts and view.opts.onOpenDeepDive
    if type(cb) == "function" then
        pcall(cb, target, "top20", "1H")
    end
end

function H.cardHdrEnter(hdr)
    local card = hdr and hdr._card
    if not card or not card._hdrTipBody then return end
    H.showDoubleTooltip(hdr, card._hdrTipTitle or "Held Stock Breakdown", card._hdrTipRight or "", C.COLORS.warnBright, nil, 0, card._hdrTipBody)
end

function H.repositionCardRows(card)
    if not card or not card._rows then return end
    local rowH = card._rowH or 22
    local rowsH = card._rowsH or (C.MAX_ROWS * rowH)
    local visRows = max(1, floor(rowsH / max(1, rowH)))
    local totalRows = card._rowCount or C.MAX_ROWS
    local maxOff = max(0, totalRows - visRows)
    local off = H.clamp(card._scrollOffset or 0, 0, maxOff)
    card._scrollOffset = off
    if card._lastPosOff == off and card._lastPosRowH == rowH then
        return
    end
    card._lastPosOff = off
    card._lastPosRowH = rowH
    for i = 1, C.MAX_ROWS do
        local r = card._rows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", card._rowsWrap, "TOPLEFT", 0, -((i - 1) - off) * rowH)
    end
end

function H.rowsWrapWheel(wrap, delta)
    local card = wrap and wrap._card
    if not card then return end
    local rowH = card._rowH or 22
    local rowsH = card._rowsH or (C.MAX_ROWS * rowH)
    if rowsH >= C.MAX_ROWS * rowH then
        card._scrollOffset = 0
        return
    end
    local step = (tonumber(delta) or 0) > 0 and -2 or 2
    card._scrollOffset = (card._scrollOffset or 0) + step
    H.repositionCardRows(card)
end

function H.rowClick(btn, mouseBtn)
    local view = btn._view
    local row = btn._rowData
    if view and row then
        if mouseBtn == "RightButton" then
            H.openSentimentPopoverForItem(view, row.itemID, row.name, btn)
            return
        end
        H.openDeepDive(view, row)
    end
end

function H.buyRowEnter(btn)
    if btn._hover then btn._hover:Show() end
    local view = btn._view
    local row = btn._rowData
    if not view or type(row) ~= "table" then return end

    local name = tostring(row.name or row.sym or "Item")
    local ia = (type(row.invAlpha) == "table") and row.invAlpha or nil
    if view._provenOnly and ia then
        local _, _, gCol = H.invActionStyle(ia.kind)
        local actLbl = (ia.kind == "Craft") and "CRAFT" or "FLIP"
        local rightTitle = format("Why it passes | %s %s (%d%%)", actLbl, tostring(ia.grade or ""), tonumber(ia.winOddsPct) or 0)
        local foot = "Hold stop: 48h Craft (24h SpotPeg) / 72h Dip | Click row to open Deep Dive."
        local lines = (type(ia.whyLines) == "table" and #ia.whyLines > 0) and ia.whyLines or row.tipLines
        if type(lines) == "table" and #lines > 0 then
            H.showLinesTooltip(btn, name, rightTitle, gCol, lines, foot)
            return
        end
        H.showDoubleTooltip(btn, name, rightTitle, gCol, nil, 0, ia.whyText or foot)
        return
    end

    local score = tonumber(row.score) or 0
    local edgeText = H.buyEdgeDisplayText(row)
    local _, _, edgeCol = H.buyEdgeStyle(H.buyEdgeKind(row))
    local rightTitle = format("Score %.0f/100 | %s", score, edgeText)
    local foot = "Click row to open single-item Deep Dive."

    if type(row.tipLines) == "table" and #row.tipLines > 0 then
        H.showLinesTooltip(btn, name, rightTitle, edgeCol, row.tipLines, foot)
        return
    end
    H.showDoubleTooltip(btn, name, rightTitle, edgeCol, nil, 0, foot)
end

function H.sellRowEnter(btn)
    if btn._hover then btn._hover:Show() end
    local view = btn._view
    local row = btn._rowData
    if not view or type(row) ~= "table" then return end

    local name = tostring(row.name or row.sym or "Item")
    local score = tonumber(row.score) or 0
    local winText = H.sellWinText(row)
    local _, _, winCol = H.sellWinStyle(H.sellWinTone(row))
    local rightTitle = format("Score %.0f/100 | %s", score, winText)
    local foot = "Click row to open single-item Deep Dive."

    if type(row.tipLines) == "table" and #row.tipLines > 0 then
        H.showLinesTooltip(btn, name, rightTitle, winCol, row.tipLines, foot)
        return
    end
    H.showDoubleTooltip(btn, name, rightTitle, winCol, nil, 0, foot)
end

function H.rowLeave(btn)
    if btn._hover then btn._hover:Hide() end
    H.hideTooltip(btn)
end

function H.colHdrEnter(btn)
    local col = btn._colDef
    if not col then return end
    local lbl = tostring(col.label or ""):gsub("^#%s+", "")
    if lbl == "" then lbl = "ITEM" end
    local tip = col.tip
    local view = btn._view
    local cutPct = H.snapCutPct(view and view._snapshot or nil, nil)
    if col.key == "edge" then
        tip = format("Verified buying reason after the %d%% AH cut, 1H technical trend, and NPC price caps (Flip, Below Mats, Event Buy, Tech Trend, Vendor Floor, or Dip).", cutPct)
    elseif col.key == "netVal" then
        tip = format("Estimated total gold you receive after the %d%% AH cut if you sell your tradable stack at the current lowest price.", cutPct)
    end
    H.showDoubleTooltip(btn, lbl, "Click to sort", C.COLORS.infoBright, nil, 0, tip)
end

function H.colHdrClick(btn, mouseBtn)
    local view = btn._view
    local col = btn._colDef
    if not view or not col then return end
    local isSell = (btn._tableKind == "sell")
    if mouseBtn == "RightButton" then
        if isSell then
            view._sellSortKey = "score"
            view._sellSortDir = -1
        else
            view._buySortKey = "score"
            view._buySortDir = -1
        end
    else
        local key = col.key
        if isSell then
            if view._sellSortKey == key then
                view._sellSortDir = -view._sellSortDir
            else
                view._sellSortKey = key
                if key == "name" then
                    view._sellSortDir = 1
                else
                    view._sellSortDir = -1
                end
            end
        else
            if view._buySortKey == key then
                view._buySortDir = -view._buySortDir
            else
                view._buySortKey = key
                if key == "name" then
                    view._buySortDir = 1
                else
                    view._buySortDir = -1
                end
            end
        end
    end
    if view._snapshot then
        if isSell then
            H.renderSellCard(view, view._snapshot)
        else
            H.renderBuyCard(view, view._snapshot)
        end
    end
end

function H.resetRankClick(btn)
    local view = btn._view
    if not view then return end
    if btn._tableKind == "sell" then
        view._sellSortKey = "score"
        view._sellSortDir = -1
        if view._snapshot then H.renderSellCard(view, view._snapshot) end
    else
        view._buySortKey = "score"
        view._buySortDir = -1
        if view._snapshot then H.renderBuyCard(view, view._snapshot) end
    end
end

function H.narrowTabClick(btn)
    local view = btn._view
    local tab = btn._tabKey
    if not view or not tab or view._narrowTab == tab then return end
    view._narrowTab = tab
    H.syncNarrowVisuals(view)
    if view._isNarrow then
        H.applyNarrowVisibility(view)
    end
end

function H.narrowTabEnter(btn)
    btn._hovered = true
    H.syncNarrowVisuals(btn._view)
    local isBuy = (btn._tabKey == "buy")
    H.showDoubleTooltip(btn,
        isBuy and "Top 20 Buy Opportunities" or "Top 20 Sell Windows (Your Stock)",
        "Switch Panel",
        isBuy and C.COLORS.posBright or C.COLORS.warnBright,
        nil, 0,
        isBuy and "Show full-width Buy Opportunities table on narrow windows."
            or "Show full-width Sell Windows table for your tradable stock on narrow windows.")
end

function H.syncProvenToggleVisuals(view)
    if not view or not view._buyCard then return end
    local card = view._buyCard
    local pBtn = card._provenBtn
    local bBtn = card._boeBtn
    local sBtn = card._scopeBtn
    local nBtn = view._newsBtn
    if not pBtn or not bBtn then return end
    local isProven = (view._provenOnly == true)
    local isBoe = (view._includeBoE == true)
    local isNarrow = (view._isNarrow == true)
    local scope = view._recipeScope or "all"
    if card._titleFs then
        local wantTitle = isProven and "TOP 20 CRAFT & FLIP (PROVEN)" or "TOP 20 BUY OPPORTUNITIES"
        if card._lastTitleTxt ~= wantTitle then
            card._titleFs:SetText(wantTitle)
            card._lastTitleTxt = wantTitle
        end
    end
    local rightAnchor = pBtn
    if isProven then
        H.setSurfaceColor(pBtn._bg, C.COLORS.posTagBg)
        H.setSurfaceColor(pBtn._brd, C.COLORS.posTagBrd)
        H.setSurfaceShown(pBtn._brd, true)
        H.setTextColor(pBtn._txt, C.COLORS.posBright)
        bBtn:Show()
        if isBoe then
            H.setSurfaceColor(bBtn._bg, C.COLORS.infoTagBg)
            H.setSurfaceColor(bBtn._brd, C.COLORS.infoTagBrd)
            H.setSurfaceShown(bBtn._brd, true)
            H.setTextColor(bBtn._txt, C.COLORS.infoBright)
            bBtn._txt:SetText("+BoE")
        else
            H.setSurfaceColor(bBtn._bg, C.COLORS.chipIdle)
            H.setSurfaceColor(bBtn._brd, C.COLORS.borderStrong)
            H.setSurfaceShown(bBtn._brd, true)
            H.setTextColor(bBtn._txt, C.COLORS.textSecondary)
            bBtn._txt:SetText("Strict")
        end
        rightAnchor = bBtn
        if sBtn then
            sBtn:Show()
            sBtn._txt:SetText(C.SCOPE_LABELS[scope] or "All")
            if scope == "known" then
                H.setSurfaceColor(sBtn._bg, C.COLORS.craftActBg)
                H.setSurfaceColor(sBtn._brd, C.COLORS.craftActBrd)
                H.setSurfaceShown(sBtn._brd, true)
                H.setTextColor(sBtn._txt, C.COLORS.craftActTxt)
            elseif scope == "myprofs" then
                H.setSurfaceColor(sBtn._bg, C.COLORS.infoTagBg)
                H.setSurfaceColor(sBtn._brd, C.COLORS.infoTagBrd)
                H.setSurfaceShown(sBtn._brd, true)
                H.setTextColor(sBtn._txt, C.COLORS.infoBright)
            else
                H.setSurfaceColor(sBtn._bg, C.COLORS.chipIdle)
                H.setSurfaceColor(sBtn._brd, C.COLORS.borderStrong)
                H.setSurfaceShown(sBtn._brd, true)
                H.setTextColor(sBtn._txt, C.COLORS.textSecondary)
            end
            rightAnchor = sBtn
        end
    else
        H.setSurfaceColor(pBtn._bg, C.COLORS.chipIdle)
        H.setSurfaceColor(pBtn._brd, C.COLORS.borderStrong)
        H.setSurfaceShown(pBtn._brd, true)
        H.setTextColor(pBtn._txt, C.COLORS.textSecondary)
        bBtn:Hide()
        if sBtn then sBtn:Hide() end
    end
    if nBtn then
        nBtn:ClearAllPoints()
        if isNarrow and view._narrowBar then
            if nBtn.SetParent then nBtn:SetParent(view.frame) end
            nBtn:SetPoint("LEFT", view._narrowBar, "RIGHT", 6, 0)
        else
            if nBtn.SetParent then nBtn:SetParent(card._hdr) end
            nBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -4, 0)
            rightAnchor = nBtn
        end
        nBtn:Show()
    end
    card._subFs:ClearAllPoints()
    card._subFs:SetPoint("LEFT", card._titleFs, "RIGHT", 8, 0)
    card._subFs:SetPoint("RIGHT", rightAnchor, "LEFT", -6, 0)
end

function H.provenBtnClick(btn)
    local view = btn and btn._view
    if not view then return end
    view._provenOnly = not (view._provenOnly == true)
    view._buySortKey = "score"
    view._buySortDir = -1
    view._isDirectSnap = false
    view._dirty = true
    H.syncProvenToggleVisuals(view)
    view:Layout(view._w, view._h)
    view:Render()
end

function H.provenBtnEnter(btn)
    H.showDoubleTooltip(btn, "InvAlpha Picks (75%+)", "InvAlpha Filter", C.COLORS.posBright, nil, 0,
        "Show only InvAlpha Craft & Flip setups (48h Craft stop / 24h SpotPeg, 72h Dip stop, max 50u / 400g cap, DEPTH VWAP <= 5% guard).")
end

function H.scopeBtnClick(btn)
    local view = btn and btn._view
    if not view then return end
    local cur = view._recipeScope or "all"
    local nxt = (cur == "all") and "myprofs" or ((cur == "myprofs") and "known" or "all")
    view._recipeScope = nxt
    view._scopeTouched = true
    if type(_G.MerchantMasterDB) == "table" then
        _G.MerchantMasterDB.top20RecipeScope = nxt
    end
    view._isDirectSnap = false
    view._dirty = true
    H.syncProvenToggleVisuals(view)
    view:Render()
end

function H.scopeBtnEnter(btn)
    local view = btn and btn._view
    local scope = (view and view._recipeScope) or "all"
    local lbl = C.SCOPE_LABELS[scope] or "All"
    H.showDoubleTooltip(btn, "Recipe Scope: " .. lbl, "Cycle", C.COLORS.craftActTxt, nil, 0,
        "All = show all craftable recipes (tags UNOWNED / REP LOCK). My Profs = only recipes for your professions. Known = only learned recipes.")
end

function H.boeBtnClick(btn)
    local view = btn and btn._view
    if not view then return end
    view._includeBoE = not (view._includeBoE == true)
    if view._includeBoE == true then
        if ns.BoECatalog and type(ns.BoECatalog.EnsureLoaded) == "function" then
            pcall(ns.BoECatalog.EnsureLoaded)
        end
    end
    view._isDirectSnap = false
    view._dirty = true
    H.syncProvenToggleVisuals(view)
    view:Render()
end

function H.boeBtnEnter(btn)
    local view = btn and btn._view
    local isBoe = view and view._includeBoE == true
    H.showDoubleTooltip(btn, isBoe and "BoE Mode: +BoE" or "BoE Mode: Strict", "Toggle", C.COLORS.infoBright, nil, 0,
        isBoe and "Full DB2 mode: includes BoE gear ONLY when BoECatalog sellPrice is loaded for true 8h deposit."
            or "Strict Non-Equip mode: consumables, trade goods, bags, gems, and misc tradeables only.")
end

function H.narrowTabLeave(btn)
    btn._hovered = false
    H.syncNarrowVisuals(btn._view)
    H.hideTooltip(btn)
end

---------------------------------------------------------------------------------------------------
-- 4. One-Time Pre-Allocated Widget Construction (Called ONLY from M.Create)
---------------------------------------------------------------------------------------------------
function H.mkRowButton(parent, view, idx, isSell)
    local b = CreateFrame("Button", nil, parent)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    H.zeroPush(b)
    b._view = view
    b._idx = idx
    b._isSell = isSell
    b._rowData = nil

    local stripe = H.mkSolid(b, C.COLORS.rowStripe, "BACKGROUND", 0)
    stripe:SetAllPoints(b)
    if (idx % 2) == 1 then stripe:Hide() end

    local hover = H.mkSolid(b, C.COLORS.hoverTint, "BACKGROUND", 2)
    hover:SetAllPoints(b)
    hover:Hide()

    local sep = H.mkSolid(b, C.COLORS.rowDivider, "ARTWORK", 0)
    sep:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    sep:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    sep:SetHeight(1)

    local rankFs = H.mkFS(b, 8, "bold", "RIGHT", C.COLORS.textMuted)

    local iconBg = H.mkSolid(b, C.COLORS.border, "BACKGROUND", 1)
    iconBg:SetSize(20, 20)
    local iconTex = b:CreateTexture(nil, "ARTWORK", nil, 2)
    iconTex:SetSize(18, 18)
    if iconTex.SetTexCoord then iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

    local nameFs = H.mkFS(b, 9.5, "semibold", "LEFT", C.COLORS.textPrimary)
    if nameFs.SetWordWrap then nameFs:SetWordWrap(false) end

    local c2Fs = H.mkFS(b, 9, "semibold", "RIGHT", C.COLORS.textBright)
    local c3Fs = H.mkFS(b, 9, "bold", "RIGHT", C.COLORS.textPrimary)
    local c4Fs = H.mkFS(b, 9, "semibold", "RIGHT", C.COLORS.textSecondary)
    local c5Fs = H.mkFS(b, 9, isSell and "bold" or "semibold", "RIGHT", isSell and C.COLORS.posBright or C.COLORS.textPrimary)

    local pill = CreateFrame("Frame", nil, b)
    local pBg, pBrd = H.createPillSurface(pill, C.COLORS.posTagBg, C.COLORS.posTagBrd, "BACKGROUND", 1)
    local pTxt = H.mkFS(pill, 7.5, "bold", "CENTER", C.COLORS.textMint)
    pTxt:SetPoint("LEFT", pill, "LEFT", 3, 0)
    pTxt:SetPoint("RIGHT", pill, "RIGHT", -3, 0)
    if pTxt.SetWordWrap then pTxt:SetWordWrap(false) end
    pill._bg = pBg
    pill._brd = pBrd
    pill._txt = pTxt

    local sentPill = CreateFrame("Frame", nil, b)
    sentPill:SetSize(C.SENT_PILL_W, C.SENT_PILL_H)
    local spBg, spBrd = H.createPillSurface(sentPill, C.COLORS.sentNegBg, C.COLORS.sentNegBrd, "BACKGROUND", 1)
    local spTxt = H.mkFS(sentPill, 7.5, "bold", "CENTER", C.COLORS.textRoseLight)
    spTxt:SetAllPoints(sentPill)
    if spTxt.SetWordWrap then spTxt:SetWordWrap(false) end
    sentPill._bg = spBg
    sentPill._brd = spBrd
    sentPill._txt = spTxt
    sentPill:Hide()

    local riskPill = CreateFrame("Frame", nil, b)
    riskPill:SetSize(C.RISK_PILL_W, C.RISK_PILL_H)
    local rpBg, rpBrd = H.createPillSurface(riskPill, C.COLORS.warnTagBg, C.COLORS.timeExitBrd, "BACKGROUND", 1)
    local rpTxt = H.mkFS(riskPill, 7, "bold", "CENTER", C.COLORS.warnLight)
    rpTxt:SetAllPoints(riskPill)
    if rpTxt.SetWordWrap then rpTxt:SetWordWrap(false) end
    riskPill._bg = rpBg
    riskPill._brd = rpBrd
    riskPill._txt = rpTxt
    riskPill:Hide()

    local actPill = CreateFrame("Frame", nil, b)
    actPill:SetSize(56, 16)
    local apBg, apBrd = H.createPillSurface(actPill, C.COLORS.craftActBg, C.COLORS.craftActBrd, "BACKGROUND", 1)
    local apTxt = H.mkFS(actPill, 7.5, "bold", "CENTER", C.COLORS.craftActTxt)
    apTxt:SetPoint("LEFT", actPill, "LEFT", 2, 0)
    apTxt:SetPoint("RIGHT", actPill, "RIGHT", -2, 0)
    if apTxt.SetWordWrap then apTxt:SetWordWrap(false) end
    actPill._bg = apBg
    actPill._brd = apBrd
    actPill._txt = apTxt
    actPill:Hide()

    b._stripe = stripe
    b._hover = hover
    b._sep = sep
    b._rankFs = rankFs
    b._iconBg = iconBg
    b._iconTex = iconTex
    b._nameFs = nameFs
    b._sentPill = sentPill
    b._riskPill = riskPill
    b._actPill = actPill
    b._c2Fs = c2Fs
    b._c3Fs = c3Fs
    b._c4Fs = c4Fs
    b._c5Fs = c5Fs
    b._pill = pill

    b:SetScript("OnClick", H.rowClick)
    b:SetScript("OnEnter", isSell and H.sellRowEnter or H.buyRowEnter)
    b:SetScript("OnLeave", H.rowLeave)
    b:Hide()
    return b
end

function H.buildTableCard(view, isSell)
    local accentCol = isSell and C.COLORS.warn or C.COLORS.pos
    local titleTxt = isSell and "TOP 20 SELL WINDOWS (YOUR STOCK)" or "TOP 20 BUY OPPORTUNITIES"
    local cols = isSell and C.SELL_COLS or C.BUY_COLS
    local tableKind = isSell and "sell" or "buy"

    local card = H.createCardFrame(view.frame, C.COLORS.panel, C.COLORS.border, 6)

    local hdr = CreateFrame("Frame", nil, card)
    hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
    hdr:SetHeight(C.CARD_HDR_H)
    local hdrBg = H.mkSolid(hdr, C.COLORS.panelHdr, "BACKGROUND", 1)
    hdrBg:SetAllPoints(hdr)
    if hdr.EnableMouse then hdr:EnableMouse(true) end
    hdr._card = card
    hdr:SetScript("OnEnter", H.cardHdrEnter)
    hdr:SetScript("OnLeave", H.hideTooltip)
    local hdrSep = H.mkSolid(hdr, C.COLORS.border, "ARTWORK", 1)
    hdrSep:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
    hdrSep:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    hdrSep:SetHeight(1)

    local acc = H.mkSolid(hdr, accentCol, "ARTWORK", 2)
    acc:SetPoint("LEFT", hdr, "LEFT", 9, 0)
    acc:SetSize(3, 13)

    local ttl = H.mkFS(hdr, 9.5, "bold", "LEFT", C.COLORS.textPrimary)
    ttl:SetPoint("LEFT", acc, "RIGHT", 6, 0)
    ttl:SetText(titleTxt)

    local sub = H.mkFS(hdr, 8, "regular", "RIGHT", C.COLORS.textMuted)
    sub:SetPoint("LEFT", ttl, "RIGHT", 8, 0)
    sub:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)
    if sub.SetWordWrap then sub:SetWordWrap(false) end

    local provenBtn, boeBtn, scopeBtn, legendBtn = nil, nil, nil, nil
    if not isSell then
        legendBtn = CreateFrame("Button", nil, hdr)
        H.zeroPush(legendBtn)
        legendBtn:SetSize(C.LEGEND_BTN_W, C.LEGEND_BTN_H)
        legendBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
        legendBtn._bg, legendBtn._brd = H.createPillSurface(legendBtn, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
        legendBtn._txt = H.mkFS(legendBtn, 8, "bold", "CENTER", C.COLORS.infoBright)
        legendBtn._txt:SetAllPoints(legendBtn)
        legendBtn._txt:SetText("?")
        legendBtn._view = view
        legendBtn:SetScript("OnClick", H.legendBtnClick)
        legendBtn:SetScript("OnEnter", H.legendBtnEnter)
        legendBtn:SetScript("OnLeave", H.hideTooltip)
        view._legendBtn = legendBtn

        provenBtn = CreateFrame("Button", nil, hdr)
        H.zeroPush(provenBtn)
        provenBtn:SetSize(124, 20)
        provenBtn:SetPoint("RIGHT", legendBtn, "LEFT", -4, 0)
        provenBtn._bg, provenBtn._brd = H.createPillSurface(provenBtn, C.COLORS.chipIdle, C.COLORS.borderStrong, "BACKGROUND", 2)
        provenBtn._txt = H.mkFS(provenBtn, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        provenBtn._txt:SetAllPoints(provenBtn)
        provenBtn._txt:SetText("InvAlpha Picks (75%+)")
        provenBtn._view = view
        provenBtn:SetScript("OnClick", H.provenBtnClick)
        provenBtn:SetScript("OnEnter", H.provenBtnEnter)
        provenBtn:SetScript("OnLeave", H.hideTooltip)

        boeBtn = CreateFrame("Button", nil, hdr)
        H.zeroPush(boeBtn)
        boeBtn:SetSize(44, 20)
        boeBtn:SetPoint("RIGHT", provenBtn, "LEFT", -4, 0)
        boeBtn._bg, boeBtn._brd = H.createPillSurface(boeBtn, C.COLORS.chipIdle, C.COLORS.borderStrong, "BACKGROUND", 2)
        boeBtn._txt = H.mkFS(boeBtn, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        boeBtn._txt:SetAllPoints(boeBtn)
        boeBtn._txt:SetText("Strict")
        boeBtn._view = view
        boeBtn:SetScript("OnClick", H.boeBtnClick)
        boeBtn:SetScript("OnEnter", H.boeBtnEnter)
        boeBtn:SetScript("OnLeave", H.hideTooltip)
        boeBtn:Hide()

        scopeBtn = CreateFrame("Button", nil, hdr)
        H.zeroPush(scopeBtn)
        scopeBtn:SetSize(56, 20)
        scopeBtn:SetPoint("RIGHT", boeBtn, "LEFT", -4, 0)
        scopeBtn._bg, scopeBtn._brd = H.createPillSurface(scopeBtn, C.COLORS.chipIdle, C.COLORS.borderStrong, "BACKGROUND", 2)
        scopeBtn._txt = H.mkFS(scopeBtn, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        scopeBtn._txt:SetAllPoints(scopeBtn)
        scopeBtn._txt:SetText("All")
        scopeBtn._view = view
        scopeBtn:SetScript("OnClick", H.scopeBtnClick)
        scopeBtn:SetScript("OnEnter", H.scopeBtnEnter)
        scopeBtn:SetScript("OnLeave", H.hideTooltip)
        scopeBtn:Hide()

        local newsBtn = CreateFrame("Button", nil, hdr)
        H.zeroPush(newsBtn)
        newsBtn:SetSize(C.NEWS_BTN_W, C.NEWS_BTN_H)
        newsBtn:SetPoint("RIGHT", provenBtn, "LEFT", -4, 0)
        newsBtn._bg, newsBtn._brd = H.createPillSurface(newsBtn, C.COLORS.chipIdle, C.COLORS.sentNeuBrd, "BACKGROUND", 2)
        newsBtn._txt = H.mkFS(newsBtn, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        newsBtn._txt:SetAllPoints(newsBtn)
        newsBtn._txt:SetText("News")
        newsBtn._view = view
        newsBtn:SetScript("OnClick", H.newsBtnClick)
        newsBtn:SetScript("OnEnter", H.newsBtnEnter)
        newsBtn:SetScript("OnLeave", H.hideTooltip)
        view._newsBtn = newsBtn

        sub:ClearAllPoints()
        sub:SetPoint("LEFT", ttl, "RIGHT", 8, 0)
        sub:SetPoint("RIGHT", newsBtn, "LEFT", -6, 0)
    end

    local body = CreateFrame("Frame", nil, card)
    body:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -(C.CARD_HDR_H + 1))
    body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1)

    local thead = CreateFrame("Frame", nil, body)
    local thBg = H.mkSolid(thead, C.COLORS.inset, "BACKGROUND", 1)
    thBg:SetAllPoints(thead)
    local thSep = H.mkSolid(thead, C.COLORS.borderStrong, "ARTWORK", 1)
    thSep:SetPoint("BOTTOMLEFT", thead, "BOTTOMLEFT", 0, 0)
    thSep:SetPoint("BOTTOMRIGHT", thead, "BOTTOMRIGHT", 0, 0)
    thSep:SetHeight(1)

    local colBtns = {}
    for i = 1, #cols do
        local col = cols[i]
        local b = CreateFrame("Button", nil, thead)
        if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        b._view = view
        b._tableKind = tableKind
        b._colDef = col
        local fs = H.mkFS(b, 8, "bold", col.align, C.COLORS.textSecondary)
        local padL = (col.align == "LEFT") and 8 or 3
        local padR = (col.align == "RIGHT") and -6 or -3
        fs:SetPoint("LEFT", b, "LEFT", padL, 0)
        fs:SetPoint("RIGHT", b, "RIGHT", padR, 0)
        fs:SetText(col.label)
        b._txt = fs
        b:SetScript("OnClick", H.colHdrClick)
        b:SetScript("OnEnter", H.colHdrEnter)
        b:SetScript("OnLeave", H.hideTooltip)
        colBtns[i] = b
    end

    local rowsWrap = CreateFrame("Frame", nil, body)
    if rowsWrap.SetClipsChildren then rowsWrap:SetClipsChildren(true) end
    if rowsWrap.EnableMouseWheel then rowsWrap:EnableMouseWheel(true) end
    rowsWrap._card = card
    rowsWrap:SetScript("OnMouseWheel", H.rowsWrapWheel)
    local rows = {}
    for i = 1, C.MAX_ROWS do
        rows[i] = H.mkRowButton(rowsWrap, view, i, isSell)
    end

    local emptyFs = H.mkFS(rowsWrap, 10, "regular", "CENTER", C.COLORS.textSecondary)
    if emptyFs.SetWordWrap then emptyFs:SetWordWrap(true) end
    if emptyFs.SetJustifyV then emptyFs:SetJustifyV("MIDDLE") end
    emptyFs:SetPoint("TOPLEFT", rowsWrap, "TOPLEFT", 28, -24)
    emptyFs:SetPoint("BOTTOMRIGHT", rowsWrap, "BOTTOMRIGHT", -28, 24)
    emptyFs:Hide()

    local footer = CreateFrame("Frame", nil, body)
    local ftBg = H.mkSolid(footer, C.COLORS.chipIdle, "BACKGROUND", 1)
    ftBg:SetAllPoints(footer)
    local ftSep = H.mkSolid(footer, C.COLORS.border, "ARTWORK", 1)
    ftSep:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
    ftSep:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
    ftSep:SetHeight(1)

    local ftLeft = H.mkFS(footer, 8, "regular", "LEFT", C.COLORS.textMuted)
    ftLeft:SetPoint("LEFT", footer, "LEFT", 10, 0)
    if ftLeft.SetWordWrap then ftLeft:SetWordWrap(false) end

    local ftRight = H.mkFS(footer, 8, "semibold", "RIGHT", C.COLORS.textSecondary)
    ftRight:SetPoint("RIGHT", footer, "RIGHT", -10, 0)
    ftRight:SetWidth(124)
    if ftRight.SetWordWrap then ftRight:SetWordWrap(false) end

    local resetBtn = CreateFrame("Button", nil, footer)
    resetBtn:SetPoint("RIGHT", footer, "RIGHT", -10, 0)
    resetBtn:SetSize(74, 16)
    resetBtn._view = view
    resetBtn._tableKind = tableKind
    local resetTxt = H.mkFS(resetBtn, 8, "bold", "RIGHT", C.COLORS.infoBright)
    resetTxt:SetAllPoints(resetBtn)
    resetTxt:SetText("Reset Rank")
    resetBtn._txt = resetTxt
    resetBtn:SetScript("OnClick", H.resetRankClick)
    resetBtn:Hide()

    ftLeft:SetPoint("RIGHT", footer, "RIGHT", -140, 0)

    card._hdr = hdr
    card._titleFs = ttl
    card._subFs = sub
    card._provenBtn = provenBtn
    card._boeBtn = boeBtn
    card._scopeBtn = scopeBtn
    card._body = body
    card._thead = thead
    card._colBtns = colBtns
    card._rowsWrap = rowsWrap
    card._rows = rows
    card._emptyFs = emptyFs
    card._footer = footer
    card._ftLeft = ftLeft
    card._ftRight = ftRight
    card._resetBtn = resetBtn
    return card
end

function H.buildNarrowSwitcher(view)
    local bar = H.createCardFrame(view.frame, C.COLORS.segBg, C.COLORS.borderStrong, 6)
    bar:SetSize(C.NARROW_BAR_W, C.NARROW_BAR_H)

    local buyBtn = CreateFrame("Button", nil, bar)
    buyBtn:SetSize(118, 22)
    buyBtn:SetPoint("LEFT", bar, "LEFT", 3, 0)
    buyBtn._bg, buyBtn._brd = H.createPillSurface(buyBtn, C.COLORS.posTagBg, C.COLORS.posTagBrd, "BACKGROUND", 1)
    buyBtn._txt = H.mkFS(buyBtn, 9, "bold", "CENTER", C.COLORS.textMint)
    buyBtn._txt:SetAllPoints(buyBtn)
    buyBtn._txt:SetText("BUY (0)")
    buyBtn._view = view
    buyBtn._tabKey = "buy"
    buyBtn:SetScript("OnClick", H.narrowTabClick)
    buyBtn:SetScript("OnEnter", H.narrowTabEnter)
    buyBtn:SetScript("OnLeave", H.narrowTabLeave)

    local sellBtn = CreateFrame("Button", nil, bar)
    sellBtn:SetSize(118, 22)
    sellBtn:SetPoint("RIGHT", bar, "RIGHT", -3, 0)
    sellBtn._bg, sellBtn._brd = H.createPillSurface(sellBtn, C.COLORS.chipIdle, nil, "BACKGROUND", 1)
    sellBtn._txt = H.mkFS(sellBtn, 9, "bold", "CENTER", C.COLORS.textSecondary)
    sellBtn._txt:SetAllPoints(sellBtn)
    sellBtn._txt:SetText("SELL (0)")
    sellBtn._view = view
    sellBtn._tabKey = "sell"
    sellBtn:SetScript("OnClick", H.narrowTabClick)
    sellBtn:SetScript("OnEnter", H.narrowTabEnter)
    sellBtn:SetScript("OnLeave", H.narrowTabLeave)

    bar:Hide()
    view._narrowBar = bar
    view._narrowBuyBtn = buyBtn
    view._narrowSellBtn = sellBtn
end

---------------------------------------------------------------------------------------------------
-- 5. Responsive Layout Engine (Zero Allocations, Side-by-Side >= 1140px, Toggle < 1140px)
---------------------------------------------------------------------------------------------------
function H.syncNarrowVisuals(view)
    if not view or not view._narrowBuyBtn or not view._narrowSellBtn then return end
    local isBuyAct = (view._narrowTab ~= "sell")
    local bBtn = view._narrowBuyBtn
    local sBtn = view._narrowSellBtn

    local isProven = (view._provenOnly == true)
    local buyN = view._buyRowCount or 0
    local sellN = view._sellRowCount or 0
    if view._lastNarrowBuyN ~= buyN or view._lastNarrowProven ~= isProven then
        bBtn._txt:SetText(format(isProven and "PLAYS (%d)" or "BUY (%d)", buyN))
        view._lastNarrowBuyN = buyN
        view._lastNarrowProven = isProven
    end
    if view._lastNarrowSellN ~= sellN then
        sBtn._txt:SetText(format("SELL (%d)", sellN))
        view._lastNarrowSellN = sellN
    end

    local bHov = (bBtn._hovered == true)
    local sHov = (sBtn._hovered == true)
    if view._lastNarrowAct == isBuyAct and view._lastNarrowBHov == bHov and view._lastNarrowSHov == sHov then
        return
    end
    view._lastNarrowAct = isBuyAct
    view._lastNarrowBHov = bHov
    view._lastNarrowSHov = sHov

    if isBuyAct then
        H.setSurfaceColor(bBtn._bg, C.COLORS.posTagBg)
        H.setSurfaceShown(bBtn._bg, true)
        H.setSurfaceColor(bBtn._brd, C.COLORS.posTagBrd)
        H.setSurfaceShown(bBtn._brd, true)
        H.setTextColor(bBtn._txt, C.COLORS.textMint)
    elseif bBtn._hovered then
        H.setSurfaceColor(bBtn._bg, C.COLORS.chipHoverBg)
        H.setSurfaceShown(bBtn._bg, true)
        H.setSurfaceShown(bBtn._brd, false)
        H.setTextColor(bBtn._txt, C.COLORS.textPrimary)
    else
        H.setSurfaceShown(bBtn._bg, false)
        H.setSurfaceShown(bBtn._brd, false)
        H.setTextColor(bBtn._txt, C.COLORS.textSecondary)
    end

    if not isBuyAct then
        H.setSurfaceColor(sBtn._bg, C.COLORS.warnTagBg)
        H.setSurfaceShown(sBtn._bg, true)
        H.setSurfaceColor(sBtn._brd, C.COLORS.warnTagBrd)
        H.setSurfaceShown(sBtn._brd, true)
        H.setTextColor(sBtn._txt, C.COLORS.warnLight)
    elseif sBtn._hovered then
        H.setSurfaceColor(sBtn._bg, C.COLORS.chipHoverBg)
        H.setSurfaceShown(sBtn._bg, true)
        H.setSurfaceShown(sBtn._brd, false)
        H.setTextColor(sBtn._txt, C.COLORS.textPrimary)
    else
        H.setSurfaceShown(sBtn._bg, false)
        H.setSurfaceShown(sBtn._brd, false)
        H.setTextColor(sBtn._txt, C.COLORS.textSecondary)
    end
end

function H.applyNarrowVisibility(view)
    if not view then return end
    if view._isNarrow then
        view._narrowBar:Show()
        if view._narrowTab == "sell" then
            view._buyCard:Hide()
            view._sellCard:Show()
        else
            view._buyCard:Show()
            view._sellCard:Hide()
        end
    else
        view._narrowBar:Hide()
        view._buyCard:Show()
        view._sellCard:Show()
    end
end

function H.layoutTableCard(card, cols, colX, colW, cardW, cardH, rowH)
    local bodyW = max(320, cardW - 2)
    local bodyH = max(120, cardH - C.CARD_HDR_H - 2)
    local theadH = C.THEAD_H
    local footerH = C.FOOTER_H

    card._thead:ClearAllPoints()
    card._thead:SetPoint("TOPLEFT", card._body, "TOPLEFT", 0, 0)
    card._thead:SetSize(bodyW, theadH)

    local fixedSum = 0
    for i = 2, #cols do
        fixedSum = fixedSum + (cols[i].w or 60)
    end
    local flexW = max(120, bodyW - fixedSum)

    local cx = 0
    for i = 1, #cols do
        local cw = cols[i].flex and flexW or (cols[i].w or 60)
        if i == #cols then
            cw = max(60, bodyW - cx)
        end
        colX[i] = cx
        colW[i] = cw
        local b = card._colBtns[i]
        b._colDef = cols[i]
        if b._txt and b._txt.SetJustifyH then b._txt:SetJustifyH(cols[i].align) end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", card._thead, "TOPLEFT", cx, 0)
        b:SetSize(cw, theadH)
        cx = cx + cw
    end

    local rowsH = max(44, bodyH - theadH - footerH)
    card._rowsH = rowsH
    card._rowH = rowH
    card._rowsWrap:ClearAllPoints()
    card._rowsWrap:SetPoint("TOPLEFT", card._body, "TOPLEFT", 0, -theadH)
    card._rowsWrap:SetSize(bodyW, rowsH)

    local visRows = max(1, floor(rowsH / max(1, rowH)))
    local totalRows = card._rowCount or C.MAX_ROWS
    local maxOff = max(0, totalRows - visRows)
    local scrollOff = H.clamp(card._scrollOffset or 0, 0, maxOff)
    card._scrollOffset = scrollOff
    card._lastPosOff = scrollOff
    card._lastPosRowH = rowH

    local iconSz = (rowH >= 24) and 18 or 16
    local nameFontSz = (rowH <= 23) and 9 or 9.5
    local pillH = H.clamp(rowH - 6, 15, 19)
    local pillW = max(64, colW[6] - 8)
    local iconX = colX[1] + 25
    local nameX = iconX + (iconSz + 2) + 6
    local nameW = max(60, (colX[1] + colW[1]) - nameX - 4)
    card._col1W = colW[1]
    card._nameW = nameW

    for i = 1, C.MAX_ROWS do
        local r = card._rows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", card._rowsWrap, "TOPLEFT", 0, -((i - 1) - scrollOff) * rowH)
        r:SetSize(bodyW, rowH)

        r._rankFs:ClearAllPoints()
        r._rankFs:SetPoint("LEFT", r, "LEFT", colX[1] + 2, 0)
        r._rankFs:SetWidth(20)

        r._iconBg:ClearAllPoints()
        r._iconBg:SetPoint("LEFT", r, "LEFT", iconX, 0)
        r._iconBg:SetSize(iconSz + 2, iconSz + 2)
        r._iconTex:ClearAllPoints()
        r._iconTex:SetPoint("CENTER", r._iconBg, "CENTER", 0, 0)
        r._iconTex:SetSize(iconSz, iconSz)

        r._nameFs:ClearAllPoints()
        r._nameFs:SetPoint("LEFT", r, "LEFT", nameX, 0)
        r._nameFs:SetWidth(nameW)
        r._lastNameW = nameW
        if r._lastNameSz ~= nameFontSz then
            H.applyFont(r._nameFs, nameFontSz, "semibold")
            r._lastNameSz = nameFontSz
        end
        if r._sentPill then
            r._sentPill:ClearAllPoints()
            r._sentPill:SetPoint("RIGHT", r, "LEFT", colX[1] + colW[1] - 4, 0)
            r._sentPill:SetSize(C.SENT_PILL_W, C.SENT_PILL_H)
        end
        if r._riskPill then
            r._riskPill:SetSize(C.RISK_PILL_W, C.RISK_PILL_H)
            r._riskPill._lastCol1W = nil
        end
        if r._actPill then
            r._actPill:ClearAllPoints()
            r._actPill:SetPoint("CENTER", r, "LEFT", colX[2] + floor(colW[2] * 0.5), 0)
            r._actPill:SetSize(max(44, colW[2] - 6), pillH)
        end

        r._c2Fs:ClearAllPoints()
        r._c2Fs:SetPoint("RIGHT", r, "LEFT", colX[2] + colW[2] - 6, 0)
        r._c2Fs:SetWidth(max(24, colW[2] - 8))

        r._c3Fs:ClearAllPoints()
        r._c3Fs:SetPoint("RIGHT", r, "LEFT", colX[3] + colW[3] - 6, 0)
        r._c3Fs:SetWidth(max(24, colW[3] - 8))

        r._c4Fs:ClearAllPoints()
        r._c4Fs:SetPoint("RIGHT", r, "LEFT", colX[4] + colW[4] - 6, 0)
        r._c4Fs:SetWidth(max(24, colW[4] - 8))

        r._c5Fs:ClearAllPoints()
        r._c5Fs:SetPoint("RIGHT", r, "LEFT", colX[5] + colW[5] - 6, 0)
        r._c5Fs:SetWidth(max(24, colW[5] - 8))

        r._pill:ClearAllPoints()
        r._pill:SetPoint("CENTER", r, "LEFT", colX[6] + floor(colW[6] * 0.5), 0)
        r._pill:SetSize(pillW, pillH)
    end

    card._footer:ClearAllPoints()
    card._footer:SetPoint("BOTTOMLEFT", card._body, "BOTTOMLEFT", 0, 0)
    card._footer:SetSize(bodyW, footerH)
end

---------------------------------------------------------------------------------------------------
-- 6. Rendering (Zero Allocations on Render & Sort)
---------------------------------------------------------------------------------------------------
function H.updateHeaderArrows(card, sortKey, sortDir)
    local btns = card._colBtns
    local firstDef = btns[1] and btns[1]._colDef
    local secondDef = btns[2] and btns[2]._colDef
    if card._lastHdrKey == sortKey and card._lastHdrDir == sortDir
        and card._lastHdrDef1 == firstDef and card._lastHdrDef2 == secondDef then
        return
    end
    card._lastHdrKey = sortKey
    card._lastHdrDir = sortDir
    card._lastHdrDef1 = firstDef
    card._lastHdrDef2 = secondDef
    for i = 1, #btns do
        local b = btns[i]
        local col = b._colDef
        local lbl = col.label
        if i == 1 and sortKey == "score" then
            local ind = (sortDir == -1) and "|cff38BDF8 v|r" or "|cff38BDF8 ^|r"
            b._txt:SetText("#" .. ind .. "  ITEM")
            H.setTextColor(b._txt, C.COLORS.textSkyLight)
        elseif sortKey == col.key then
            local ind = (sortDir == -1) and "|cff38BDF8 v|r" or "|cff38BDF8 ^|r"
            b._txt:SetText(lbl .. ind)
            H.setTextColor(b._txt, C.COLORS.textSkyLight)
        else
            b._txt:SetText(lbl)
            H.setTextColor(b._txt, C.COLORS.textSecondary)
        end
    end
end

function H.renderBuyCard(view, snap)
    local card = view._buyCard
    local src = (type(snap) == "table" and type(snap.buyRows) == "table") and snap.buyRows or C.EMPTY_TBL
    local meta = (type(snap) == "table" and type(snap.meta) == "table") and snap.meta or C.EMPTY_TBL

    local buf = view._buySortBuf
    local n = 0
    for i = 1, #src do
        if type(src[i]) == "table" then
            n = n + 1
            buf[n] = src[i]
            if n >= C.MAX_ROWS then break end
        end
    end
    for i = n + 1, #buf do buf[i] = nil end
    view._buyRowCount = n

    local sk = view._buySortKey or "score"
    local sd = view._buySortDir or -1
    if n > 1 then
        H._sortKey = sk
        H._sortDir = sd
        H._provenOnly = (view._provenOnly == true)
        tsort(buf, H.buySortCmp)
    end
    H.updateHeaderArrows(card, sk, sd)

    local isProven = (view._provenOnly == true)
    local isBoe = (view._includeBoE == true)
    local scope = (isProven and (meta.recipeScope or view._recipeScope or "all")) or ""
    local scanned = tonumber(meta.totalRealmItems or meta.totalScanned or meta.scannedCount or meta.realmItemsTracked or meta.itemCount) or 0
    local dataMode = meta.dataMode or (type(snap) == "table" and snap.dataMode) or "live"
    if card._subN ~= n or card._subProven ~= isProven or card._subBoe ~= isBoe
        or card._subScope ~= scope or card._subScanned ~= scanned or card._subMode ~= dataMode then
        card._subN = n
        card._subProven = isProven
        card._subBoe = isBoe
        card._subScope = scope
        card._subScanned = scanned
        card._subMode = dataMode
        if isProven then
            local boeTag = isBoe and "+BoE" or "Strict"
            local scopeTag = C.SCOPE_LABELS[scope] or "All"
            card._subFs:SetText(format("%d InvAlpha (%s | %s)", n, boeTag, scopeTag))
        elseif dataMode == "anchored" then
            card._subFs:SetText(format("%d anchored opportunities", n))
        elseif scanned > 0 then
            card._subFs:SetText(format("%d qualified | %s AH items scanned", n, H.fmtComma(scanned)))
        else
            card._subFs:SetText(format("%d qualified", n))
        end
    end
    card._rowCount = n
    H.repositionCardRows(card)

    if n == 0 then
        for i = 1, C.MAX_ROWS do
            local r = card._rows[i]
            r._rowData = nil
            r._hover:Hide()
            if r._actPill then r._actPill:Hide() end
            if r._riskPill then r._riskPill:Hide() end
            if r._sentPill then r._sentPill:Hide() end
            r:Hide()
        end
        card._emptyFs:SetText(isProven and C.EMPTY_PROVEN_BUY_TEXT or C.EMPTY_BUY_TEXT)
        card._emptyFs:Show()
    else
        card._emptyFs:Hide()
        for i = 1, C.MAX_ROWS do
            local r = card._rows[i]
            local d = buf[i]
            if d then
                r._rowData = d
                r._hover:Hide()

                local rankNum = tonumber(d.rank) or i
                if r._lRank ~= rankNum then
                    r._lRank = rankNum
                    r._rankFs:SetText(C.RANK_STRS[rankNum] or tostring(rankNum))
                    H.setTextColor(r._rankFs, rankNum <= 3 and C.COLORS.warnGold or C.COLORS.textMuted)
                end

                local ic = H.resolveRowIcon(d)
                if r._lIcon ~= ic then
                    r._lIcon = ic
                    if r._iconTex.SetTexture then r._iconTex:SetTexture(ic) end
                end

                local nm = d.name or d.sym or ""
                if r._lName ~= nm then
                    r._lName = nm
                    r._nameFs:SetText(type(nm) == "string" and nm or tostring(nm))
                end

                local ia = (isProven and type(d.invAlpha) == "table") and d.invAlpha or nil
                H.renderRowSentimentBadge(r, d, card, ia)

                if ia then
                    local isCraft = (ia.kind == "Craft")
                    local aBg, aBrd, aTxtCol = H.invActionStyle(ia.kind)
                    if r._c2Fs then r._c2Fs:Hide() end
                    if r._actPill then
                        local lblMap = C.ACT_LABELS[ia.kind] or C.ACT_LABELS.Dip
                        local actTxt = lblMap[ia.grade or ""] or lblMap[""]
                        if r._lActTxt ~= actTxt or r._lActCraft ~= isCraft then
                            r._lActTxt = actTxt
                            r._lActCraft = isCraft
                            r._actPill._txt:SetText(actTxt)
                            H.setSurfaceColor(r._actPill._bg, aBg)
                            H.setSurfaceColor(r._actPill._brd, aBrd)
                            H.setSurfaceShown(r._actPill._brd, true)
                            H.setTextColor(r._actPill._txt, aTxtCol)
                        end
                        r._actPill:Show()
                    end

                    local buyAt = tonumber(ia.buyAtG) or 0
                    if r._lMode ~= 1 or r._lC3 ~= buyAt or r._lC3Craft ~= isCraft then
                        r._lC3 = buyAt
                        r._lC3Craft = isCraft
                        r._c3Fs:SetText(H.fmtGold(buyAt))
                        H.setTextColor(r._c3Fs, isCraft and C.COLORS.craftActTxt or C.COLORS.textBright)
                    end

                    local sellAt = tonumber(ia.sellAtG) or 0
                    if r._lMode ~= 1 or r._lC4 ~= sellAt then
                        r._lC4 = sellAt
                        r._c4Fs:SetText(H.fmtGold(sellAt))
                        H.setTextColor(r._c4Fs, C.COLORS.textPrimary)
                    end

                    local maxQ = tonumber(ia.maxQty) or 0
                    local holdH = floor((tonumber(ia.blendH) or tonumber(ia.estHoldH) or 0) + 0.5)
                    if r._lMode ~= 1 or r._lQty ~= maxQ or r._lHold ~= holdH then
                        r._lQty = maxQ
                        r._lHold = holdH
                        r._c5Fs:SetText(format("%du / %dh", maxQ, holdH))
                        H.setTextColor(r._c5Fs, C.COLORS.textSecondary)
                    end

                    local odds = tonumber(ia.winOddsPct) or 0
                    local netG = tonumber(ia.netProfitG) or 0
                    if r._lMode ~= 1 or r._lOdds ~= odds or r._lNetG ~= netG or r._lPillCraft ~= isCraft then
                        r._lOdds = odds
                        r._lNetG = netG
                        r._lPillCraft = isCraft
                        local netSign = (netG > 0) and "+" or ""
                        local magStr = H.fmtVolGold(abs(netG))
                        local netDisp = (magStr == "--") and "0g" or (netG < 0 and ("-" .. magStr) or magStr)
                        r._pill._txt:SetText(format("%d%% %s%s", odds, netSign, netDisp))
                        H.setSurfaceColor(r._pill._bg, aBg)
                        H.setSurfaceColor(r._pill._brd, aBrd)
                        H.setTextColor(r._pill._txt, aTxtCol)
                    end
                    r._lMode = 1
                else
                    if r._actPill then r._actPill:Hide() end
                    if r._c2Fs then r._c2Fs:Show() end

                    local spotV = H.buySpot(d)
                    if r._lMode ~= 0 or r._lC2 ~= spotV then
                        r._lC2 = spotV
                        r._c2Fs:SetText(H.fmtGold(spotV))
                        H.setTextColor(r._c2Fs, C.COLORS.textBright)
                    end

                    local vs7d = H.buyVs7d(d)
                    local vsKey = (vs7d ~= nil) and vs7d or false
                    if r._lMode ~= 0 or r._lC3 ~= vsKey then
                        r._lC3 = vsKey
                        r._c3Fs:SetText(H.fmtSignedPct(vs7d, 1))
                        if vs7d == nil or abs(vs7d) < 0.05 then
                            H.setTextColor(r._c3Fs, C.COLORS.textMuted)
                        elseif vs7d > 0 then
                            H.setTextColor(r._c3Fs, C.COLORS.posBright)
                        else
                            H.setTextColor(r._c3Fs, C.COLORS.negBright)
                        end
                    end

                    local flow = H.buyFlow(d)
                    local flowKey = (flow ~= nil) and flow or false
                    if r._lMode ~= 0 or r._lC4 ~= flowKey then
                        r._lC4 = flowKey
                        r._c4Fs:SetText(H.fmtFlow(flow))
                        if flow == nil or flow <= 0 then
                            H.setTextColor(r._c4Fs, C.COLORS.textMuted)
                        elseif flow >= 1.40 then
                            H.setTextColor(r._c4Fs, C.COLORS.infoBright)
                        elseif flow >= 0.70 then
                            H.setTextColor(r._c4Fs, C.COLORS.textPrimary)
                        else
                            H.setTextColor(r._c4Fs, C.COLORS.textSecondary)
                        end
                    end

                    local turnG = H.buyTurnover(d)
                    if r._lMode ~= 0 or r._lC5 ~= turnG then
                        r._lC5 = turnG
                        r._c5Fs:SetText(H.fmtVolGold(turnG))
                        H.setTextColor(r._c5Fs, turnG >= 500 and C.COLORS.textPrimary or C.COLORS.textSecondary)
                    end

                    local rawEdge = H.buyEdgeText(d)
                    local edgeKind = H.buyEdgeKind(d)
                    if r._lMode ~= 0 or r._lRawEdge ~= rawEdge or r._lEdgeKind ~= edgeKind then
                        r._lRawEdge = rawEdge
                        r._lEdgeKind = edgeKind
                        local edgeTxt = H.buyEdgeDisplayText(d)
                        local pBg, pBrd, pTxtCol = H.buyEdgeStyle(edgeKind)
                        H.setSurfaceColor(r._pill._bg, pBg)
                        H.setSurfaceColor(r._pill._brd, pBrd)
                        H.setTextColor(r._pill._txt, pTxtCol)
                        r._pill._txt:SetText(edgeTxt)
                    end
                    r._lMode = 0
                end

                r:Show()
            else
                r._rowData = nil
                r._hover:Hide()
                if r._actPill then r._actPill:Hide() end
                if r._riskPill then r._riskPill:Hide() end
                if r._sentPill then r._sentPill:Hide() end
                r:Hide()
            end
        end
    end

    local buyCutPct = H.snapCutPct(snap, nil)
    if card._ftProven ~= isProven or card._ftCut ~= buyCutPct then
        card._ftProven = isProven
        card._ftCut = buyCutPct
        if isProven then
            card._ftLeft:SetText(format("InvAlpha: 48h Craft stop | 24h SpotPeg | 72h Dip | %d%% cut | max 50u / 400g", buyCutPct))
        else
            card._ftLeft:SetText(format("%d%% AH cut & NPC caps applied | Click row for Deep Dive", buyCutPct))
        end
    end
    if sk ~= "score" or sd ~= -1 then
        card._ftRight:Hide()
        card._resetBtn:Show()
    else
        card._resetBtn:Hide()
        if card._ftRightMode ~= dataMode then
            card._ftRightMode = dataMode
            if dataMode == "anchored" then
                card._ftRight:SetText("Anchored Baseline")
                H.setTextColor(card._ftRight, C.COLORS.infoBright)
            else
                card._ftRight:SetText("Live AH Prices")
                H.setTextColor(card._ftRight, C.COLORS.posBright)
            end
        end
        card._ftRight:Show()
    end
end

function H.renderSellCard(view, snap)
    local card = view._sellCard
    local src = (type(snap) == "table" and type(snap.sellRows) == "table") and snap.sellRows or C.EMPTY_TBL
    local meta = (type(snap) == "table" and type(snap.meta) == "table") and snap.meta or C.EMPTY_TBL

    local buf = view._sellSortBuf
    local n = 0
    local totalNetG = 0
    for i = 1, #src do
        if type(src[i]) == "table" then
            n = n + 1
            buf[n] = src[i]
            totalNetG = totalNetG + H.sellNetPay(src[i], snap)
            if n >= C.MAX_ROWS then break end
        end
    end
    for i = n + 1, #buf do buf[i] = nil end
    view._sellRowCount = n

    local sk = view._sellSortKey or "score"
    local sd = view._sellSortDir or -1
    if n > 1 then
        H._sortKey = sk
        H._sortDir = sd
        tsort(buf, H.sellSortCmp)
    end
    H.updateHeaderArrows(card, sk, sd)

    local heldN = floor((tonumber(meta.heldSellCount) or 0) + 0.5)
    local heldSummary = (type(meta.heldReasonSummary) == "string" and meta.heldReasonSummary ~= "") and meta.heldReasonSummary or nil
    if card._subN ~= n or card._subHeld ~= heldN or card._subSummary ~= heldSummary or card._subNetG ~= totalNetG then
        card._subN = n
        card._subHeld = heldN
        card._subSummary = heldSummary
        card._subNetG = totalNetG
        if heldN > 0 or heldSummary then
            card._subFs:SetText(format("%d ready | %d held", n, heldN))
            card._hdrTipTitle = "Held Stock Breakdown"
            card._hdrTipRight = format("%d ready | %d held", n, heldN)
            card._hdrTipBody = heldSummary or format("%d owned tradable items are currently held rather than listed for sale.", heldN)
        elseif n > 0 then
            card._subFs:SetText(format("%d actionable | Net %s", n, H.fmtNetPay(totalNetG)))
            card._hdrTipTitle = nil
            card._hdrTipRight = nil
            card._hdrTipBody = nil
        else
            card._subFs:SetText("0 actionable windows")
            card._hdrTipTitle = nil
            card._hdrTipRight = nil
            card._hdrTipBody = nil
        end
    end
    card._rowCount = n
    H.repositionCardRows(card)

    if n == 0 then
        for i = 1, C.MAX_ROWS do
            local r = card._rows[i]
            r._rowData = nil
            r._hover:Hide()
            if r._actPill then r._actPill:Hide() end
            if r._riskPill then r._riskPill:Hide() end
            if r._sentPill then r._sentPill:Hide() end
            r:Hide()
        end
        if card._emptyHeldN ~= heldN then
            card._emptyHeldN = heldN
            if heldN > 0 then
                card._emptyFs:SetText(format(C.EMPTY_SELL_HELD_FMT, heldN))
            else
                card._emptyFs:SetText(C.EMPTY_SELL_NO_STOCK)
            end
        end
        card._emptyFs:Show()
    else
        card._emptyFs:Hide()
        for i = 1, C.MAX_ROWS do
            local r = card._rows[i]
            local d = buf[i]
            if d then
                r._rowData = d
                r._hover:Hide()
                if r._actPill then r._actPill:Hide() end

                local rankNum = tonumber(d.rank) or i
                if r._lRank ~= rankNum then
                    r._lRank = rankNum
                    r._rankFs:SetText(C.RANK_STRS[rankNum] or tostring(rankNum))
                    H.setTextColor(r._rankFs, rankNum <= 3 and C.COLORS.warnGold or C.COLORS.textMuted)
                end

                local ic = H.resolveRowIcon(d)
                if r._lIcon ~= ic then
                    r._lIcon = ic
                    if r._iconTex.SetTexture then r._iconTex:SetTexture(ic) end
                end

                local nm = d.name or d.sym or ""
                if r._lName ~= nm then
                    r._lName = nm
                    r._nameFs:SetText(type(nm) == "string" and nm or tostring(nm))
                end
                H.renderRowSentimentBadge(r, d, card, nil)

                local qtyV = H.sellQty(d)
                if r._lC2 ~= qtyV then
                    r._lC2 = qtyV
                    r._c2Fs:SetText(H.fmtQty(qtyV))
                    H.setTextColor(r._c2Fs, C.COLORS.textPrimary)
                end

                local spotV = H.sellSpot(d)
                if r._lC3 ~= spotV then
                    r._lC3 = spotV
                    r._c3Fs:SetText(H.fmtGold(spotV))
                    H.setTextColor(r._c3Fs, C.COLORS.textBright)
                end

                local vs7d = H.sellVs7d(d)
                local vsKey = (vs7d ~= nil) and vs7d or false
                if r._lC4 ~= vsKey then
                    r._lC4 = vsKey
                    r._c4Fs:SetText(H.fmtSignedPct(vs7d, 1))
                    if vs7d == nil or abs(vs7d) < 0.05 then
                        H.setTextColor(r._c4Fs, C.COLORS.textMuted)
                    elseif vs7d > 0 then
                        H.setTextColor(r._c4Fs, C.COLORS.posBright)
                    else
                        H.setTextColor(r._c4Fs, C.COLORS.negBright)
                    end
                end

                local netPayG = H.sellNetPay(d, snap)
                local profPct = tonumber(d.netProfitPct)
                local profKey = (profPct ~= nil) and profPct or false
                local atCap = (d.isAtCap == true)
                if r._lC5 ~= netPayG or r._lProfPct ~= profKey or r._lAtCap ~= atCap then
                    r._lC5 = netPayG
                    r._lProfPct = profKey
                    r._lAtCap = atCap
                    r._c5Fs:SetText(H.fmtNetPay(netPayG))
                    if atCap then
                        H.setTextColor(r._c5Fs, C.COLORS.warnBright)
                    elseif profPct ~= nil and profPct < 0 then
                        H.setTextColor(r._c5Fs, C.COLORS.textPrimary)
                    else
                        H.setTextColor(r._c5Fs, C.COLORS.posBright)
                    end
                end

                local winTxt = H.sellWinText(d)
                local winTone = H.sellWinTone(d)
                if r._lWinTxt ~= winTxt or r._lWinTone ~= winTone then
                    r._lWinTxt = winTxt
                    r._lWinTone = winTone
                    local pBg, pBrd, pTxtCol = H.sellWinStyle(winTone)
                    H.setSurfaceColor(r._pill._bg, pBg)
                    H.setSurfaceColor(r._pill._brd, pBrd)
                    H.setTextColor(r._pill._txt, pTxtCol)
                    r._pill._txt:SetText(winTxt)
                end

                r:Show()
            else
                r._rowData = nil
                r._hover:Hide()
                if r._actPill then r._actPill:Hide() end
                if r._riskPill then r._riskPill:Hide() end
                if r._sentPill then r._sentPill:Hide() end
                r:Hide()
            end
        end
    end

    local sellCutPct = H.snapCutPct(snap, nil)
    if card._ftN ~= n or card._ftNetG ~= totalNetG or card._ftCut ~= sellCutPct then
        card._ftN = n
        card._ftNetG = totalNetG
        card._ftCut = sellCutPct
        if n > 0 then
            card._ftLeft:SetText(format("Top %d Est. Net Payout: %s (after %d%% AH fee)", n, H.fmtNetPay(totalNetG), sellCutPct))
        else
            card._ftLeft:SetText("Counts bags, bank, mail, in-transit & AH only")
        end
    end

    if sk ~= "score" or sd ~= -1 then
        card._ftRight:Hide()
        card._resetBtn:Show()
    else
        card._resetBtn:Hide()
        local vLoss = floor((tonumber(meta.vendorLossCount) or 0) + 0.5)
        if card._ftVLoss ~= vLoss then
            card._ftVLoss = vLoss
            if vLoss > 0 then
                card._ftRight:SetText(format("%d vendor-loss hidden", vLoss))
            else
                card._ftRight:SetText("Excludes soulbound & gear")
            end
            H.setTextColor(card._ftRight, C.COLORS.textMuted)
        end
        card._ftRight:Show()
    end
end

---------------------------------------------------------------------------------------------------
-- 7. Public Instance Methods (Prototype) & Factory M.Create
---------------------------------------------------------------------------------------------------
function H.resolveSnapOpts(view)
    local base = nil
    if type(view._snapshotOpts) == "table" then
        base = view._snapshotOpts
    else
        local fn = view.opts and view.opts.getSnapshotOpts
        if type(fn) == "function" then
            local ok, res = pcall(fn)
            if ok and type(res) == "table" then
                base = res
            end
        end
    end
    local merged = view._mergedOpts
    if type(merged) ~= "table" then
        merged = {}
        view._mergedOpts = merged
    end
    for k in pairs(merged) do merged[k] = nil end
    if base then
        for k, v in pairs(base) do merged[k] = v end
    end
    merged.provenOnly = (view._provenOnly == true)
    merged.includeBoE = (view._includeBoE == true)
    if (not view._scopeTouched) and base and base.recipeScope ~= nil then
        merged.recipeScope = base.recipeScope
    else
        merged.recipeScope = view._recipeScope or "all"
    end
    return merged
end

function Proto:GetFrame()
    return self.frame
end

function H.cleanupOnHide(view)
    if not view then return end
    H.hideTooltip(view)
    H.closeSentimentPopover(view)
    H.closeLegendPopover(view)
    if view._buyCard and type(view._buyCard._rows) == "table" then
        local rows = view._buyCard._rows
        for i = 1, #rows do
            local r = rows[i]
            if r and r._hover then r._hover:Hide() end
        end
    end
    if view._sellCard and type(view._sellCard._rows) == "table" then
        local rows = view._sellCard._rows
        for i = 1, #rows do
            local r = rows[i]
            if r and r._hover then r._hover:Hide() end
        end
    end
    if view._narrowBuyBtn then view._narrowBuyBtn._hovered = false end
    if view._narrowSellBtn then view._narrowSellBtn._hovered = false end
end

function H.onRootHide(frame)
    H.cleanupOnHide(frame and frame._view)
end

function Proto:Show()
    if self.frame then self.frame:Show() end
    if not self._laidOut then
        local w = (self.frame and self.frame.GetWidth and tonumber(self.frame:GetWidth())) or self._w or C.DEFAULT_W
        local h = (self.frame and self.frame.GetHeight and tonumber(self.frame:GetHeight())) or self._h or C.DEFAULT_H
        self:Layout(w >= 200 and w or C.DEFAULT_W, h >= 200 and h or C.DEFAULT_H)
    end
    if self._dirty or not self._snapshot or not self._isDirectSnap then
        self:Render()
    end
end

function Proto:Hide()
    H.cleanupOnHide(self)
    if self.frame then self.frame:Hide() end
end

function Proto:IsShown()
    return self.frame and self.frame.IsShown and self.frame:IsShown() and true or false
end

function Proto:Layout(w, h)
    local fw = tonumber(w) or (self.frame and self.frame.GetWidth and tonumber(self.frame:GetWidth())) or self._w or C.DEFAULT_W
    local fh = tonumber(h) or (self.frame and self.frame.GetHeight and tonumber(self.frame:GetHeight())) or self._h or C.DEFAULT_H
    fw = max(480, floor(fw + 0.5))
    fh = max(360, floor(fh + 0.5))
    self._w, self._h = fw, fh

    self._inLayout = true
    self.frame:SetSize(fw, fh)

    local padX, padY, gapX = 10, 10, 10
    local innerW = max(360, fw - padX * 2)
    local isNarrow = (fw < C.NARROW_BREAKPOINT)
    self._isNarrow = isNarrow

    local buyCols = (self._provenOnly == true) and C.PROVEN_BUY_COLS or C.BUY_COLS
    if isNarrow then
        local topPad = 8
        local barGap = 8
        local barOffX = -floor((C.NEWS_BTN_W + 6) * 0.5)
        self._narrowBar:ClearAllPoints()
        self._narrowBar:SetPoint("TOP", self.frame, "TOP", barOffX, -topPad)
        self._narrowBar:SetSize(C.NARROW_BAR_W, C.NARROW_BAR_H)

        local cardTop = topPad + C.NARROW_BAR_H + barGap
        local cardH = max(240, fh - cardTop - padY)
        local rowH = H.clamp(floor((cardH - 72) / C.MAX_ROWS), 22, 32)
        self._rowH = rowH

        self._buyCard:ClearAllPoints()
        self._buyCard:SetPoint("TOPLEFT", self.frame, "TOPLEFT", padX, -cardTop)
        self._buyCard:SetSize(innerW, cardH)
        H.layoutTableCard(self._buyCard, buyCols, self._buyColX, self._buyColW, innerW, cardH, rowH)

        self._sellCard:ClearAllPoints()
        self._sellCard:SetPoint("TOPLEFT", self.frame, "TOPLEFT", padX, -cardTop)
        self._sellCard:SetSize(innerW, cardH)
        H.layoutTableCard(self._sellCard, C.SELL_COLS, self._sellColX, self._sellColW, innerW, cardH, rowH)
    else
        local cardH = max(240, fh - padY * 2)
        local rowH = H.clamp(floor((cardH - 72) / C.MAX_ROWS), 22, 32)
        self._rowH = rowH

        local leftW = floor((innerW - gapX) * 0.5)
        local rightW = innerW - gapX - leftW
        local rightX = padX + leftW + gapX

        self._buyCard:ClearAllPoints()
        self._buyCard:SetPoint("TOPLEFT", self.frame, "TOPLEFT", padX, -padY)
        self._buyCard:SetSize(leftW, cardH)
        H.layoutTableCard(self._buyCard, buyCols, self._buyColX, self._buyColW, leftW, cardH, rowH)

        self._sellCard:ClearAllPoints()
        self._sellCard:SetPoint("TOPLEFT", self.frame, "TOPLEFT", rightX, -padY)
        self._sellCard:SetSize(rightW, cardH)
        H.layoutTableCard(self._sellCard, C.SELL_COLS, self._sellColX, self._sellColW, rightW, cardH, rowH)
    end
    H.syncProvenToggleVisuals(self)

    H.applyNarrowVisibility(self)
    H.syncNarrowVisuals(self)

    self._laidOut = true
    self._inLayout = false
end

function Proto:SetData(snapOrOpts, snapshotOpts)
    local isDirectSnap = type(snapOrOpts) == "table"
        and (type(snapOrOpts.buyRows) == "table" or type(snapOrOpts.sellRows) == "table")
    if isDirectSnap then
        self._isDirectSnap = true
        self._snapshot = snapOrOpts
        self._snap = snapOrOpts
        if type(snapshotOpts) == "table" then
            self._snapshotOpts = snapshotOpts
        end
        self._dirty = false
    else
        self._isDirectSnap = false
        if type(snapshotOpts) == "table" then
            self._snapshotOpts = snapshotOpts
        elseif type(snapOrOpts) == "table" then
            self._snapshotOpts = snapOrOpts
        elseif snapshotOpts == nil and snapOrOpts == nil then
            self._snapshotOpts = nil
        end
        self._dirty = true
    end
    if self:IsShown() then
        self:Render()
    end
end

function Proto:Render()
    if not self._laidOut then
        local w = (self.frame and self.frame.GetWidth and tonumber(self.frame:GetWidth())) or self._w or C.DEFAULT_W
        local h = (self.frame and self.frame.GetHeight and tonumber(self.frame:GetHeight())) or self._h or C.DEFAULT_H
        self:Layout(w >= 200 and w or C.DEFAULT_W, h >= 200 and h or C.DEFAULT_H)
    end

    if (not self._isDirectSnap) or self._dirty or not self._snapshot then
        local mdl = H.top20Model()
        if mdl and type(mdl.BuildTop20Snapshot) == "function" then
            local opts = H.resolveSnapOpts(self)
            local snap = mdl.BuildTop20Snapshot(opts)
            if type(snap) == "table" then
                self._snapshot = snap
                self._snap = snap
                self._dirty = false
            end
        end
    end

    self._snap = self._snapshot
    local snap = self._snapshot
    H.renderBuyCard(self, snap)
    H.renderSellCard(self, snap)
    H.syncNewsBtnVisuals(self)
    H.syncNarrowVisuals(self)
    H.applyNarrowVisibility(self)
end

function Proto:Invalidate()
    self._snapshot = nil
    self._snap = nil
    self._snapshotOpts = nil
    self._isDirectSnap = false
    self._sentBtnSynced = false
    self._dirty = true
    local mdl = H.top20Model()
    if mdl and type(mdl.Invalidate) == "function" then
        mdl.Invalidate()
    end
end

function Proto:GetSnapshot()
    return self._snapshot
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

    local savedScope = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB.top20RecipeScope or nil
    if savedScope ~= "known" and savedScope ~= "myprofs" and savedScope ~= "all" then
        savedScope = "all"
    end

    local view = setmetatable({
        frame = f,
        opts = opts,
        _snapshot = nil,
        _snap = nil,
        _snapshotOpts = nil,
        _isDirectSnap = false,
        _tipOwner = nil,
        _dirty = true,
        _laidOut = false,
        _inLayout = false,
        _w = C.DEFAULT_W,
        _h = C.DEFAULT_H,
        _rowH = 29,
        _isNarrow = false,
        _narrowTab = "buy",
        _provenOnly = false,
        _includeBoE = false,
        _recipeScope = savedScope,
        _scopeTouched = false,
        _mergedOpts = {},
        _buySortKey = "score",
        _buySortDir = -1,
        _sellSortKey = "score",
        _sellSortDir = -1,
        _buyRowCount = 0,
        _sellRowCount = 0,
        _buyColX = { 0, 0, 0, 0, 0, 0 },
        _buyColW = { 0, 0, 0, 0, 0, 0 },
        _sellColX = { 0, 0, 0, 0, 0, 0 },
        _sellColW = { 0, 0, 0, 0, 0, 0 },
        _buySortBuf = {},
        _sellSortBuf = {},
        _sentTagListBuf = {},
        _sentTagSlotPool = {},
        _sentCatMapBuf = {},
        _sentDraftSign = -1,
        _sentDraftTtl = C.SENT_DEFAULT_TTL_DAYS,
        _sentScrollOff = 0,
        _sentTargetId = nil,
        _sentStatusMsg = nil,
    }, Proto)
    f._view = view

    H.buildNarrowSwitcher(view)
    view._buyCard = H.buildTableCard(view, false)
    view._sellCard = H.buildTableCard(view, true)
    H.buildSentimentPopover(view)
    H.buildLegendPopover(view)
    view.buyCard = view._buyCard
    view.sellCard = view._sellCard
    view.buyColBtns = view._buyCard._colBtns
    view.sellColBtns = view._sellCard._colBtns
    view.buyRows = view._buyCard._rows
    view.sellRows = view._sellCard._rows
    view.narrowBar = view._narrowBar
    view.narrowBuyBtn = view._narrowBuyBtn
    view.narrowSellBtn = view._narrowSellBtn
    view.provenBtn = view._buyCard._provenBtn
    view.boeBtn = view._buyCard._boeBtn
    view.scopeBtn = view._buyCard._scopeBtn
    view.newsBtn = view._newsBtn
    view.legendBtn = view._legendBtn
    view.legendPopover = view._legendPopover

    f:SetScript("OnSizeChanged", H.onRootSizeChanged)
    f:SetScript("OnHide", H.onRootHide)
    view._cleanupOnHide = H.cleanupOnHide

    local pw = parent and parent.GetWidth and tonumber(parent:GetWidth()) or 0
    local ph = parent and parent.GetHeight and tonumber(parent:GetHeight()) or 0
    if pw >= 480 and ph >= 360 then
        view:Layout(pw, ph)
    else
        view:Layout(C.DEFAULT_W, C.DEFAULT_H)
    end
    return view
end

return M
