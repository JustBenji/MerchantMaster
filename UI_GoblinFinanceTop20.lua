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
        warn         = { 0.961, 0.620, 0.043, 1.00 }, -- #F59E0B
        warnBright   = { 0.984, 0.749, 0.141, 1.00 }, -- #FBBF24
        warnGold     = { 0.988, 0.827, 0.302, 1.00 }, -- #FCD34D
        warnLight    = { 1.000, 0.882, 0.451, 1.00 }, -- #FFE173
        warnTagBg    = { 0.961, 0.620, 0.043, 0.16 },
        warnTagBrd   = { 0.961, 0.620, 0.043, 0.46 },
        infoBright   = { 0.490, 0.827, 0.988, 1.00 }, -- #7DD3FC
        infoTagBg    = { 0.220, 0.741, 0.973, 0.15 },
        infoTagBrd   = { 0.220, 0.741, 0.973, 0.44 },
        violetTagBg  = { 0.506, 0.549, 0.973, 0.16 },
        violetTagBrd = { 0.506, 0.549, 0.973, 0.44 },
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
        { key = "name",       label = "#  ITEM",    flex = true, align = "LEFT",   tip = "Rank and item name. Ranked Craft-first, then grade, then EV g/hr. Hover any row for the Why it passes breakdown." },
        { key = "invGrade",   label = "GRADE",      w = 58,      align = "CENTER", tip = "OOS-calibrated InvAlpha tier (Craft priority over Dip): Craft A+ (85%), A (80%), B (78%), Dip A+ (75%)." },
        { key = "invBuy",     label = "BUY <=",     w = 60,      align = "RIGHT",  tip = "Max buy price per unit (live spot with DEPTH VWAP <= 5% guard for Dip, or 1.05x mats for Craft)." },
        { key = "invSell",    label = "SELL AT",    w = 60,      align = "RIGHT",  tip = "Target exit price per unit (dynamic multi-relist +12% capped at 0.96x anchor for Dip, or 0.97x floor for Craft)." },
        { key = "invQtyHold", label = "QTY/HOLD",   w = 68,      align = "RIGHT",  tip = "Capped lot (max 50u / 400g default, DEPTH VWAP <= 5% guard) and est. hold hours (72h exit stop)." },
        { key = "invOddsNet", label = "ODDS / NET", w = 108,     align = "CENTER", tip = "Calibrated OOS win odds (75%-85%) and net profit after AH cut and multi-relist deposits (Craft-first EV g/hr)." },
    },
    EMPTY_PROVEN_BUY_TEXT = "No InvAlpha setups found right now (all items failed liquidity, deposit, VWAP, mania, or edge filters).",
    SELL_COLS = {
        { key = "name",     label = "#  ITEM",  flex = true, align = "LEFT",   tip = "Rank and tradable item name from your stock. Click to sort by name; right-click any header to restore default Top 20 rank." },
        { key = "qty",      label = "QTY",      w = 48,      align = "RIGHT",  tip = "Tradable owned count across bags, bank, mail, in-transit, and active AH (excludes soulbound, equipped, and guild)." },
        { key = "spot",     label = "LOWEST",   w = 64,      align = "RIGHT",  tip = "Current lowest live AH buyout price per unit." },
        { key = "vs7d",     label = "VS 7D",    w = 54,      align = "RIGHT",  tip = "Current lowest price compared to the 7-day AH market average." },
        { key = "netVal",   label = "NET PAY",  w = 78,      align = "RIGHT",  tip = "Estimated total gold you receive after the 5% AH cut if you sell your tradable stack at the current lowest price." },
        { key = "window",   label = "WINDOW",   w = 102,     align = "CENTER", tip = "Actionable sell window strength (AT NPC CAP, PRIME SELL, SELL NOW, or GOOD). Dipped or held stock is excluded." },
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
        if up == "FLIP" or up == "CRAFT" or up == "CATALYST" or up == "TECH" or up == "DIP" or up == "VENDOR" then
            return up
        end
    end
    local txt = H.buyEdgeText(r):upper()
    if txt:find("FLIP", 1, true) then return "FLIP"
    elseif txt:find("MATS", 1, true) or txt:find("CRAFT", 1, true) then return "CRAFT"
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
    elseif k == "CRAFT" then return 5
    elseif k == "CATALYST" then return 4
    elseif k == "TECH" then return 3
    elseif k == "VENDOR" then return 2
    elseif k == "DIP" then return 1
    end
    return 0
end

function H.buyEdgeStyle(kind)
    if kind == "FLIP" then
        return C.COLORS.posTagBg, C.COLORS.posTagBrd, C.COLORS.textMint
    elseif kind == "CRAFT" then
        return C.COLORS.infoTagBg, C.COLORS.infoTagBrd, C.COLORS.textSkyLight
    elseif kind == "CATALYST" then
        return C.COLORS.warnTagBg, C.COLORS.warnTagBrd, C.COLORS.warnLight
    elseif kind == "TECH" then
        return C.COLORS.tealTagBg, C.COLORS.tealTagBrd, C.COLORS.textMint
    elseif kind == "VENDOR" then
        return C.COLORS.violetTagBg, C.COLORS.violetTagBrd, C.COLORS.textViolet
    end
    return C.COLORS.tealTagBg, C.COLORS.tealTagBrd, C.COLORS.posBright
end

function H.invGradeStyle(grade)
    if grade == "A+" then
        return C.COLORS.posTagBg, C.COLORS.posTagBrd, C.COLORS.posBright
    elseif grade == "A" then
        return C.COLORS.tealTagBg, C.COLORS.tealTagBrd, C.COLORS.textMint
    end
    return C.COLORS.infoTagBg, C.COLORS.infoTagBrd, C.COLORS.infoBright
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
        if low == "at_cap" or low == "prime" or low == "sell" or low == "good" then
            return low
        end
    end
    local txt = H.sellWinText(r):upper()
    if txt:find("CAP", 1, true) then return "at_cap"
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
    if t == "at_cap" then return 4
    elseif t == "prime" then return 3
    elseif t == "sell" then return 2
    elseif t == "good" then return 1
    end
    return 0
end

function H.sellWinStyle(tone)
    if tone == "at_cap" then
        return C.COLORS.negTagBg, C.COLORS.negTagBrd, C.COLORS.textRoseLight
    elseif tone == "prime" then
        return C.COLORS.posTagBg, C.COLORS.posTagBrd, C.COLORS.textMint
    elseif tone == "sell" then
        return C.COLORS.warnTagBg, C.COLORS.warnTagBrd, C.COLORS.warnLight
    end
    return C.COLORS.infoTagBg, C.COLORS.infoTagBrd, C.COLORS.infoBright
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
        return H.cmpNullableNum(tonumber(a.invAlpha.evGph), tonumber(b.invAlpha.evGph), sd, a, b, H.buyTieBreak)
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

function H.rowClick(btn)
    local view = btn._view
    local row = btn._rowData
    if view and row then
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
        local _, _, gCol = H.invGradeStyle(ia.grade)
        local rightTitle = format("Why it passes | %s %s (%d%%)", tostring(ia.grade or ""), tostring(ia.kind or ""), tonumber(ia.winOddsPct) or 0)
        local foot = "Hold stop: 72h (3d) max | Click row to open Deep Dive."
        local lines = (type(ia.whyLines) == "table" and #ia.whyLines > 0) and ia.whyLines or row.tipLines
        if type(lines) == "table" and #lines > 0 then
            H.showLinesTooltip(btn, name, rightTitle, gCol, lines, foot)
            return
        end
        H.showDoubleTooltip(btn, name, rightTitle, gCol, nil, 0, ia.whyText or foot)
        return
    end

    local score = tonumber(row.score) or 0
    local edgeText = H.buyEdgeText(row)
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
    if not pBtn or not bBtn then return end
    local isProven = (view._provenOnly == true)
    local isBoe = (view._includeBoE == true)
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
        card._subFs:ClearAllPoints()
        card._subFs:SetPoint("LEFT", card._titleFs, "RIGHT", 8, 0)
        card._subFs:SetPoint("RIGHT", bBtn, "LEFT", -6, 0)
    else
        H.setSurfaceColor(pBtn._bg, C.COLORS.chipIdle)
        H.setSurfaceColor(pBtn._brd, C.COLORS.borderStrong)
        H.setSurfaceShown(pBtn._brd, true)
        H.setTextColor(pBtn._txt, C.COLORS.textSecondary)
        bBtn:Hide()
        card._subFs:ClearAllPoints()
        card._subFs:SetPoint("LEFT", card._titleFs, "RIGHT", 8, 0)
        card._subFs:SetPoint("RIGHT", pBtn, "LEFT", -6, 0)
    end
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
        "Show only InvAlpha setups (Craft A+/A/B priority, Dip A+ only; max 50u / 400g cap, 72h stop, DEPTH VWAP <= 5% guard).")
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

    b._stripe = stripe
    b._hover = hover
    b._sep = sep
    b._rankFs = rankFs
    b._iconBg = iconBg
    b._iconTex = iconTex
    b._nameFs = nameFs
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

    local provenBtn, boeBtn = nil, nil
    if not isSell then
        provenBtn = CreateFrame("Button", nil, hdr)
        provenBtn:SetSize(124, 20)
        provenBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
        provenBtn._bg, provenBtn._brd = H.createPillSurface(provenBtn, C.COLORS.chipIdle, C.COLORS.borderStrong, "BACKGROUND", 2)
        provenBtn._txt = H.mkFS(provenBtn, 7.5, "bold", "CENTER", C.COLORS.textSecondary)
        provenBtn._txt:SetAllPoints(provenBtn)
        provenBtn._txt:SetText("InvAlpha Picks (75%+)")
        provenBtn._view = view
        provenBtn:SetScript("OnClick", H.provenBtnClick)
        provenBtn:SetScript("OnEnter", H.provenBtnEnter)
        provenBtn:SetScript("OnLeave", H.hideTooltip)

        boeBtn = CreateFrame("Button", nil, hdr)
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

        sub:ClearAllPoints()
        sub:SetPoint("LEFT", ttl, "RIGHT", 8, 0)
        sub:SetPoint("RIGHT", provenBtn, "LEFT", -6, 0)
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

    bBtn._txt:SetText(format("BUY (%d)", view._buyRowCount or 0))
    sBtn._txt:SetText(format("SELL (%d)", view._sellRowCount or 0))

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

    local iconSz = (rowH >= 24) and 18 or 16
    local nameFontSz = (rowH <= 23) and 9 or 9.5
    local pillH = H.clamp(rowH - 6, 15, 19)
    local pillW = max(64, colW[6] - 8)
    local iconX = colX[1] + 25
    local nameX = iconX + (iconSz + 2) + 6
    local nameW = max(60, (colX[1] + colW[1]) - nameX - 4)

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
        if r._lastNameSz ~= nameFontSz then
            H.applyFont(r._nameFs, nameFontSz, "semibold")
            r._lastNameSz = nameFontSz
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
    local scanned = tonumber(meta.totalRealmItems or meta.totalScanned or meta.scannedCount or meta.realmItemsTracked or meta.itemCount) or 0
    local dataMode = meta.dataMode or (type(snap) == "table" and snap.dataMode) or "live"
    if isProven then
        local boeTag = (view._includeBoE == true) and "+BoE" or "Strict"
        card._subFs:SetText(format("%d InvAlpha (%s)", n, boeTag))
    elseif dataMode == "anchored" then
        card._subFs:SetText(format("%d anchored opportunities", n))
    elseif scanned > 0 then
        card._subFs:SetText(format("%d qualified | %s AH items scanned", n, H.fmtComma(scanned)))
    else
        card._subFs:SetText(format("%d qualified", n))
    end
    card._rowCount = n
    H.repositionCardRows(card)

    if n == 0 then
        for i = 1, C.MAX_ROWS do
            local r = card._rows[i]
            r._rowData = nil
            r._hover:Hide()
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
                r._rankFs:SetText(tostring(rankNum))
                if rankNum <= 3 then
                    H.setTextColor(r._rankFs, C.COLORS.warnGold)
                else
                    H.setTextColor(r._rankFs, C.COLORS.textMuted)
                end

                if r._iconTex.SetTexture then
                    r._iconTex:SetTexture(H.resolveRowIcon(d))
                end

                r._nameFs:SetText(tostring(d.name or d.sym or ""))

                local ia = (isProven and type(d.invAlpha) == "table") and d.invAlpha or nil
                if ia then
                    local gBg, gBrd, gTxtCol = H.invGradeStyle(ia.grade)
                    r._c2Fs:SetText(format("%s %s", tostring(ia.grade or ""), tostring(ia.kind or "")))
                    H.setTextColor(r._c2Fs, gTxtCol)

                    r._c3Fs:SetText(H.fmtGold(ia.buyAtG or 0))
                    H.setTextColor(r._c3Fs, C.COLORS.textBright)

                    r._c4Fs:SetText(H.fmtGold(ia.sellAtG or 0))
                    H.setTextColor(r._c4Fs, C.COLORS.textPrimary)

                    r._c5Fs:SetText(format("%d / ~%dh", tonumber(ia.maxQty) or 0, tonumber(ia.estHoldH) or 0))
                    H.setTextColor(r._c5Fs, C.COLORS.textSecondary)

                    local netG = tonumber(ia.netProfitG) or 0
                    local netSign = (netG > 0) and "+" or ""
                    r._pill._txt:SetText(format("%d%% %s%s", tonumber(ia.winOddsPct) or 0, netSign, H.fmtVolGold(abs(netG)) == "--" and "0g" or (netG < 0 and ("-" .. H.fmtVolGold(abs(netG))) or H.fmtVolGold(netG))))
                    H.setSurfaceColor(r._pill._bg, gBg)
                    H.setSurfaceColor(r._pill._brd, gBrd)
                    H.setTextColor(r._pill._txt, gTxtCol)
                else
                    r._c2Fs:SetText(H.fmtGold(H.buySpot(d)))
                    H.setTextColor(r._c2Fs, C.COLORS.textBright)

                    local vs7d = H.buyVs7d(d)
                    r._c3Fs:SetText(H.fmtSignedPct(vs7d, 1))
                    if vs7d == nil or abs(vs7d) < 0.05 then
                        H.setTextColor(r._c3Fs, C.COLORS.textMuted)
                    elseif vs7d > 0 then
                        H.setTextColor(r._c3Fs, C.COLORS.posBright)
                    else
                        H.setTextColor(r._c3Fs, C.COLORS.negBright)
                    end

                    local flow = H.buyFlow(d)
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

                    local turnG = H.buyTurnover(d)
                    r._c5Fs:SetText(H.fmtVolGold(turnG))
                    H.setTextColor(r._c5Fs, turnG >= 500 and C.COLORS.textPrimary or C.COLORS.textSecondary)

                    local edgeTxt = H.buyEdgeText(d)
                    local pBg, pBrd, pTxtCol = H.buyEdgeStyle(H.buyEdgeKind(d))
                    H.setSurfaceColor(r._pill._bg, pBg)
                    H.setSurfaceColor(r._pill._brd, pBrd)
                    H.setTextColor(r._pill._txt, pTxtCol)
                    r._pill._txt:SetText(edgeTxt)
                end

                r:Show()
            else
                r._rowData = nil
                r._hover:Hide()
                r:Hide()
            end
        end
    end

    local buyCutPct = H.snapCutPct(snap, nil)
    if isProven then
        card._ftLeft:SetText(format("InvAlpha: Craft-first | %d%% cut | 72h stop | max 50u / 400g", buyCutPct))
    else
        card._ftLeft:SetText(format("%d%% AH cut & NPC caps applied | Click row for Deep Dive", buyCutPct))
    end
    if sk ~= "score" or sd ~= -1 then
        card._ftRight:Hide()
        card._resetBtn:Show()
    else
        card._resetBtn:Hide()
        if dataMode == "anchored" then
            card._ftRight:SetText("Anchored Baseline")
            H.setTextColor(card._ftRight, C.COLORS.infoBright)
        else
            card._ftRight:SetText("Live AH Prices")
            H.setTextColor(card._ftRight, C.COLORS.posBright)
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
    card._rowCount = n
    H.repositionCardRows(card)

    if n == 0 then
        for i = 1, C.MAX_ROWS do
            local r = card._rows[i]
            r._rowData = nil
            r._hover:Hide()
            r:Hide()
        end
        if heldN > 0 then
            card._emptyFs:SetText(format(C.EMPTY_SELL_HELD_FMT, heldN))
        else
            card._emptyFs:SetText(C.EMPTY_SELL_NO_STOCK)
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

                local rankNum = tonumber(d.rank) or i
                r._rankFs:SetText(tostring(rankNum))
                if rankNum <= 3 then
                    H.setTextColor(r._rankFs, C.COLORS.warnGold)
                else
                    H.setTextColor(r._rankFs, C.COLORS.textMuted)
                end

                if r._iconTex.SetTexture then
                    r._iconTex:SetTexture(H.resolveRowIcon(d))
                end

                r._nameFs:SetText(tostring(d.name or d.sym or ""))

                r._c2Fs:SetText(H.fmtQty(H.sellQty(d)))
                H.setTextColor(r._c2Fs, C.COLORS.textPrimary)

                r._c3Fs:SetText(H.fmtGold(H.sellSpot(d)))
                H.setTextColor(r._c3Fs, C.COLORS.textBright)

                local vs7d = H.sellVs7d(d)
                r._c4Fs:SetText(H.fmtSignedPct(vs7d, 1))
                if vs7d == nil or abs(vs7d) < 0.05 then
                    H.setTextColor(r._c4Fs, C.COLORS.textMuted)
                elseif vs7d > 0 then
                    H.setTextColor(r._c4Fs, C.COLORS.posBright)
                else
                    H.setTextColor(r._c4Fs, C.COLORS.negBright)
                end

                local netPayG = H.sellNetPay(d, snap)
                r._c5Fs:SetText(H.fmtNetPay(netPayG))
                local profPct = tonumber(d.netProfitPct)
                if d.isAtCap == true then
                    H.setTextColor(r._c5Fs, C.COLORS.warnBright)
                elseif profPct ~= nil and profPct < 0 then
                    H.setTextColor(r._c5Fs, C.COLORS.textPrimary)
                else
                    H.setTextColor(r._c5Fs, C.COLORS.posBright)
                end

                local winTxt = H.sellWinText(d)
                local pBg, pBrd, pTxtCol = H.sellWinStyle(H.sellWinTone(d))
                H.setSurfaceColor(r._pill._bg, pBg)
                H.setSurfaceColor(r._pill._brd, pBrd)
                H.setTextColor(r._pill._txt, pTxtCol)
                r._pill._txt:SetText(winTxt)

                r:Show()
            else
                r._rowData = nil
                r._hover:Hide()
                r:Hide()
            end
        end
    end

    local sellCutPct = H.snapCutPct(snap, nil)
    if n > 0 then
        card._ftLeft:SetText(format("Top %d Est. Net Payout: %s (after %d%% AH fee)", n, H.fmtNetPay(totalNetG), sellCutPct))
    else
        card._ftLeft:SetText("Counts bags, bank, mail, in-transit & AH only")
    end

    if sk ~= "score" or sd ~= -1 then
        card._ftRight:Hide()
        card._resetBtn:Show()
    else
        card._resetBtn:Hide()
        local vLoss = floor((tonumber(meta.vendorLossCount) or 0) + 0.5)
        if vLoss > 0 then
            card._ftRight:SetText(format("%d vendor-loss hidden", vLoss))
            H.setTextColor(card._ftRight, C.COLORS.textMuted)
        else
            card._ftRight:SetText("Excludes soulbound & gear")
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
    return merged
end

function Proto:GetFrame()
    return self.frame
end

function H.cleanupOnHide(view)
    if not view then return end
    H.hideTooltip(view)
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
        self._narrowBar:ClearAllPoints()
        self._narrowBar:SetPoint("TOP", self.frame, "TOP", 0, -topPad)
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
    H.syncNarrowVisuals(self)
    H.applyNarrowVisibility(self)
end

function Proto:Invalidate()
    self._snapshot = nil
    self._snap = nil
    self._snapshotOpts = nil
    self._isDirectSnap = false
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
    }, Proto)
    f._view = view

    H.buildNarrowSwitcher(view)
    view._buyCard = H.buildTableCard(view, false)
    view._sellCard = H.buildTableCard(view, true)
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
